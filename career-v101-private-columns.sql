-- CareerK v101 — Private member data (security)
-- Before: anyone with the public site key (even not signed in) could download the whole
-- pharmacists table: WhatsApp numbers, license numbers, verification-card links, hidden CVs,
-- meal plans, habits, helper settings; and every pharmacy's license link.
-- After:
--   * Tables only expose "card" columns (name, governorate, photo, experience, verified, availability).
--   * Own full row        -> my_pharmacist() / my_pharmacy()
--   * Pharmacist WhatsApp -> pharmacist_whatsapp(id): only verified members (pharmacist or pharmacy),
--                            admins, helpers with member tasks, or the owner. Max 60 numbers a day each.
--   * Profile page        -> pharmacist_profile(id): CV only when the owner made it visible;
--                            license number only for the owner / admins.
--   * Admin panel         -> admin_pharmacists(helpers_only) / admin_pharmacies() / admin_user_by_phone(phone)
-- Pharmacy WhatsApp stays public on purpose (it is the contact on job and sale ads).
-- Security-definer functions and triggers are not affected by column grants.
--
-- ROLLBACK (puts the old behaviour back in one line):
--   grant select on public.pharmacists, public.pharmacies to anon, authenticated;
-- Safe to re-run.

-- =============================================================
-- 1) Column grants
-- =============================================================
revoke select on public.pharmacists from anon, authenticated;
grant select (id, user_id, full_name, governorate, city, years_experience, bio, available_shifts,
  looking_for_work, avatar_url, is_verified, created_at, updated_at, available_manager_registration,
  verification_status, available_work, available_owner_registration, available_training,
  available_for_training, cv_visible, cv_updated_at, is_helper, available_relief)
  on public.pharmacists to anon, authenticated;

revoke select on public.pharmacies from anon, authenticated;
grant select (id, user_id, name, governorate, city, address, whatsapp, description, logo_url,
  is_verified, created_at, updated_at, is_active, avatar_url)
  on public.pharmacies to anon, authenticated;

-- Nobody outside should ever empty a table (TRUNCATE ignores row security).
do $$ declare t record; begin
  for t in select tablename from pg_tables where schemaname = 'public' loop
    execute format('revoke truncate on public.%I from anon, authenticated', t.tablename);
  end loop;
end $$;

-- =============================================================
-- 2) Who may see private member data
-- =============================================================
create or replace function public.ck_staff_can_see_members()
returns boolean language sql stable security definer set search_path = public as $$
  select public.is_current_user_admin_base()
      or public.is_real_admin()
      or public.helper_can('verify') or public.helper_can('members') or public.helper_can('contacts')
      or public.helper_can('moderation') or public.helper_can('delete_accounts');
$$;

create or replace function public.ck_is_verified_member()
returns boolean language sql stable security definer set search_path = public as $$
  select exists(select 1 from public.pharmacists where user_id = auth.uid() and is_verified = true)
      or exists(select 1 from public.pharmacies  where user_id = auth.uid() and is_verified = true);
$$;

-- =============================================================
-- 3) Own rows
-- =============================================================
create or replace function public.my_pharmacist()
returns jsonb language sql stable security definer set search_path = public as $$
  select to_jsonb(p) from public.pharmacists p where p.user_id = auth.uid() limit 1;
$$;

create or replace function public.my_pharmacy()
returns jsonb language sql stable security definer set search_path = public as $$
  select to_jsonb(p) from public.pharmacies p where p.user_id = auth.uid()
  order by p.created_at limit 1;
$$;

-- =============================================================
-- 4) Profile page (no WhatsApp here; that is a separate, counted call)
-- =============================================================
create or replace function public.pharmacist_profile(p_id uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare p public.pharmacists; v jsonb; mine boolean; staff boolean;
begin
  select * into p from public.pharmacists where id = p_id;
  if not found then return null; end if;
  mine  := auth.uid() is not null and p.user_id = auth.uid();
  staff := public.ck_staff_can_see_members();
  v := to_jsonb(p) - 'whatsapp' - 'license_number' - 'verification_card_url' - 'cv_data' - 'cv_link'
       - 'meal_plan' - 'meal_plan_updated_at' - 'habits_data' - 'habits_updated_at'
       - 'helper_note' - 'helper_permissions' - 'job_alerts' - 'alert_govs' - 'alert_shifts';
  if p.cv_visible or mine or staff then
    v := v || jsonb_build_object('cv_data', p.cv_data);
  end if;
  if mine or staff then
    v := v || jsonb_build_object('license_number', p.license_number);
  end if;
  return v;
end $$;

-- =============================================================
-- 5) Pharmacist WhatsApp — verified members only, 60 a day
-- =============================================================
create schema if not exists private;
create table if not exists private.contact_reveals (
  id bigserial primary key,
  viewer uuid not null,
  pharmacist_id uuid not null,
  created_at timestamptz not null default now()
);
create index if not exists contact_reveals_viewer_time on private.contact_reveals(viewer, created_at desc);

create or replace function public.pharmacist_whatsapp(p_id uuid)
returns jsonb language plpgsql volatile security definer set search_path = public as $$
declare p public.pharmacists; staff boolean; n int;
begin
  if auth.uid() is null then
    return jsonb_build_object('ok', false, 'error', 'login_required');
  end if;
  select * into p from public.pharmacists where id = p_id;
  if not found then return jsonb_build_object('ok', false, 'error', 'not_found'); end if;
  if p.user_id = auth.uid() then
    return jsonb_build_object('ok', true, 'whatsapp', p.whatsapp);
  end if;
  staff := public.ck_staff_can_see_members();
  if not staff and not public.ck_is_verified_member() then
    return jsonb_build_object('ok', false, 'error', 'verify_required');
  end if;
  if not staff then
    select count(distinct pharmacist_id) into n from private.contact_reveals
      where viewer = auth.uid() and created_at > now() - interval '24 hours' and pharmacist_id <> p_id;
    if n >= 60 then
      return jsonb_build_object('ok', false, 'error', 'daily_limit');
    end if;
    insert into private.contact_reveals(viewer, pharmacist_id) values (auth.uid(), p_id);
  end if;
  return jsonb_build_object('ok', true, 'whatsapp', p.whatsapp);
end $$;

-- =============================================================
-- 6) Admin panel
-- =============================================================
create or replace function public.admin_pharmacists(p_helpers_only boolean default false)
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not public.ck_staff_can_see_members() and not (p_helpers_only and public.is_real_admin()) then
    raise exception 'not allowed';
  end if;
  return coalesce((
    select jsonb_agg(to_jsonb(p) - 'cv_data' - 'meal_plan' - 'habits_data' order by p.created_at desc)
    from (select * from public.pharmacists
          where (not p_helpers_only or is_helper = true)
          order by created_at desc limit case when p_helpers_only then 200 else 2000 end) p
  ), '[]'::jsonb);
end $$;

create or replace function public.admin_pharmacies()
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not public.ck_staff_can_see_members() then raise exception 'not allowed'; end if;
  return coalesce((select jsonb_agg(to_jsonb(p) order by p.created_at desc)
                   from (select * from public.pharmacies order by created_at desc limit 2000) p), '[]'::jsonb);
end $$;

create or replace function public.admin_user_by_phone(p_whatsapp text)
returns uuid language plpgsql stable security definer set search_path = public as $$
declare v uuid;
begin
  if not public.ck_staff_can_see_members() then raise exception 'not allowed'; end if;
  select user_id into v from public.pharmacists where whatsapp = p_whatsapp limit 1;
  if v is null then select user_id into v from public.pharmacies where whatsapp = p_whatsapp limit 1; end if;
  return v;
end $$;

-- =============================================================
-- 7) Grants
-- =============================================================
revoke all on function public.ck_staff_can_see_members(), public.ck_is_verified_member(),
  public.my_pharmacist(), public.my_pharmacy(), public.pharmacist_profile(uuid),
  public.pharmacist_whatsapp(uuid), public.admin_pharmacists(boolean), public.admin_pharmacies(),
  public.admin_user_by_phone(text) from public, anon;
grant execute on function public.pharmacist_profile(uuid) to anon, authenticated;
grant execute on function public.ck_staff_can_see_members(), public.ck_is_verified_member(),
  public.my_pharmacist(), public.my_pharmacy(), public.pharmacist_whatsapp(uuid),
  public.admin_pharmacists(boolean), public.admin_pharmacies(), public.admin_user_by_phone(text)
  to authenticated;
