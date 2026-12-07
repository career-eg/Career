-- =============================================================
-- CareerK v80 — password reset by e-mail (free, automatic)
--   * A member can add a recovery e-mail in their account and confirm it
--     with a 6-digit code sent to that e-mail.
--   * "Forgot password": if the account has a recovery e-mail (T, 7 Dec: even
--     if not confirmed yet), the reset code goes to it automatically (no admin step).
--     Accounts without one keep the old manual WhatsApp flow.
--   * Mail is sent by the Edge Function `send-reset-email` (Gmail SMTP).
--     The database only queues {to, code}; the function picks the row up
--     with the service-role key, so nobody can use the function to send
--     arbitrary mail.
--   * Nothing changes until private.app_config has 'email_edge_function_url'.
-- Safe to run more than once.
-- =============================================================

create table if not exists public.recovery_emails (
  user_id      uuid primary key references auth.users(id) on delete cascade,
  email        text not null check (char_length(email) <= 200 and email ~* '^[^@\s]+@[^@\s]+\.[^@\s]+$'),
  verified     boolean not null default false,
  code_hash    text,
  code_expires timestamptz,
  attempts     int not null default 0,
  last_sent    timestamptz,
  updated_at   timestamptz not null default now()
);
alter table public.recovery_emails enable row level security;
drop policy if exists re_select_own on public.recovery_emails;
create policy re_select_own on public.recovery_emails for select to authenticated using (user_id = auth.uid());
revoke all on public.recovery_emails from anon, authenticated;
grant select (user_id, email, verified, updated_at) on public.recovery_emails to authenticated;

create table if not exists private.email_outbox (
  id         uuid primary key default gen_random_uuid(),
  to_email   text not null,
  kind       text not null check (kind in ('verify','reset')),
  code       text not null,
  name       text,
  created_at timestamptz not null default now()
);

-- Queue one mail and ping the Edge Function (only the row id travels)
create or replace function private.queue_email(p_to text, p_kind text, p_code text, p_name text)
returns void language plpgsql security definer set search_path = public, extensions as $$
declare v_url text; v_id uuid;
begin
  select value into v_url from private.app_config where key = 'email_edge_function_url';
  if nullif(v_url, '') is null then raise exception 'email_not_ready'; end if;
  delete from private.email_outbox where created_at < now() - interval '1 day';
  insert into private.email_outbox (to_email, kind, code, name) values (p_to, p_kind, p_code, p_name) returning id into v_id;
  perform net.http_post(url := v_url, body := jsonb_build_object('id', v_id),
                        headers := jsonb_build_object('Content-Type', 'application/json'),
                        timeout_milliseconds := 20000);
end $$;

-- Edge Function only: take (and delete) one queued mail
create or replace function public.email_outbox_take(p_id uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare r record;
begin
  delete from private.email_outbox where id = p_id and created_at > now() - interval '20 minutes' returning * into r;
  if not found then return null; end if;
  return jsonb_build_object('to', r.to_email, 'kind', r.kind, 'code', r.code, 'name', r.name);
end $$;
revoke all on function public.email_outbox_take(uuid) from public, anon, authenticated;
grant execute on function public.email_outbox_take(uuid) to service_role;

create or replace function private.member_name(p_uid uuid)
returns text language sql stable security definer set search_path = public as $$
  select coalesce(
    (select nullif(trim(full_name), '') from public.pharmacists where user_id = p_uid limit 1),
    (select nullif(trim(name), '') from public.pharmacies where user_id = p_uid limit 1));
$$;

create or replace function public.email_reset_ready()
returns boolean language sql stable security definer set search_path = public as $$
  select exists(select 1 from private.app_config where key = 'email_edge_function_url' and nullif(value, '') is not null);
$$;
grant execute on function public.email_reset_ready() to anon, authenticated;

-- Member: save e-mail and send a confirmation code to it
create or replace function public.set_recovery_email(p_email text)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare v_uid uuid := auth.uid(); v_email text := lower(btrim(coalesce(p_email, ''))); v_code text; r record;
begin
  if v_uid is null then return jsonb_build_object('ok', false, 'error', 'not_signed_in'); end if;
  if v_email !~* '^[^@\s]+@[^@\s]+\.[^@\s]+$' or char_length(v_email) > 200 then
    return jsonb_build_object('ok', false, 'error', 'bad_email'); end if;
  if not public.email_reset_ready() then return jsonb_build_object('ok', false, 'error', 'email_not_ready'); end if;
  select * into r from public.recovery_emails where user_id = v_uid;
  if found and r.last_sent > now() - interval '60 seconds' then
    return jsonb_build_object('ok', false, 'error', 'rate_limited'); end if;
  v_code := public.generate_otp_code();
  insert into public.recovery_emails (user_id, email, verified, code_hash, code_expires, attempts, last_sent, updated_at)
  values (v_uid, v_email, false, encode(extensions.digest(v_code, 'sha256'), 'hex'), now() + interval '15 minutes', 0, now(), now())
  on conflict (user_id) do update set email = excluded.email, verified = false, code_hash = excluded.code_hash,
    code_expires = excluded.code_expires, attempts = 0, last_sent = now(), updated_at = now();
  perform private.queue_email(v_email, 'verify', v_code, private.member_name(v_uid));
  return jsonb_build_object('ok', true);
end $$;
grant execute on function public.set_recovery_email(text) to authenticated;

create or replace function public.confirm_recovery_email(p_code text)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare v_uid uuid := auth.uid(); r record;
begin
  if v_uid is null then return jsonb_build_object('ok', false, 'error', 'not_signed_in'); end if;
  select * into r from public.recovery_emails where user_id = v_uid;
  if not found or r.code_hash is null then return jsonb_build_object('ok', false, 'error', 'expired'); end if;
  if r.code_expires < now() then return jsonb_build_object('ok', false, 'error', 'expired'); end if;
  if r.attempts >= 5 then return jsonb_build_object('ok', false, 'error', 'too_many_attempts'); end if;
  if encode(extensions.digest(coalesce(p_code, ''), 'sha256'), 'hex') <> r.code_hash then
    update public.recovery_emails set attempts = attempts + 1 where user_id = v_uid;
    return jsonb_build_object('ok', false, 'error', 'invalid_code');
  end if;
  update public.recovery_emails set verified = true, code_hash = null, code_expires = null, attempts = 0, updated_at = now() where user_id = v_uid;
  return jsonb_build_object('ok', true);
end $$;
grant execute on function public.confirm_recovery_email(text) to authenticated;

create or replace function public.remove_recovery_email()
returns jsonb language sql security definer set search_path = public as $$
  delete from public.recovery_emails where user_id = auth.uid();
  select jsonb_build_object('ok', true);
$$;
grant execute on function public.remove_recovery_email() to authenticated;

-- Forgot password: e-mail first (if confirmed), otherwise the old manual WhatsApp flow
create or replace function public.request_password_reset_otp(p_whatsapp text)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare
  v_phone text := (private.careerk_phone_variants(p_whatsapp))[1];
  v_uid uuid; v_name text; v_recent int; v_code text; v_url text; v_key text; v_delivery text; v_otp_id uuid;
  v_email text;
begin
  if v_phone is null or length(v_phone) < 10 then return jsonb_build_object('ok', false, 'error', 'phone_not_found'); end if;
  v_uid := private.careerk_user_for_phone(v_phone);
  if v_uid is null then
    insert into public.otp_send_log(whatsapp, succeeded, error_reason) values (v_phone, false, 'phone_not_found');
    return jsonb_build_object('ok', false, 'error', 'phone_not_found');
  end if;
  v_name := private.member_name(v_uid);

  -- 1) Recovery e-mail (typed at sign-up or in the account — confirmed or not) → automatic, no admin.
  --    The mail carries no phone number, so a mistyped address can't be used to take the account.
  select email into v_email from public.recovery_emails where user_id = v_uid;
  if v_email is not null and public.email_reset_ready() then
    select count(*) into v_recent from public.otp_codes where whatsapp = v_phone and created_at > now() - interval '10 minutes';
    if v_recent >= 3 then return jsonb_build_object('ok', false, 'error', 'rate_limited'); end if;
    update public.otp_codes set used = true where whatsapp = v_phone and used = false;
    v_code := public.generate_otp_code();
    insert into public.otp_codes(whatsapp, code_hash, user_id, full_name, delivery, expires_at, issued_at)
    values (v_phone, encode(extensions.digest(v_code, 'sha256'), 'hex'), v_uid, v_name, 'email', now() + interval '15 minutes', now());
    begin
      perform private.queue_email(v_email, 'reset', v_code, v_name);
      insert into public.otp_send_log(whatsapp, succeeded, error_reason) values (v_phone, true, 'email');
      return jsonb_build_object('ok', true, 'delivery', 'email',
        'email_hint', left(split_part(v_email, '@', 1), 2) || '•••@' || split_part(v_email, '@', 2));
    exception when others then
      insert into public.otp_send_log(whatsapp, succeeded, error_reason) values (v_phone, false, 'email: ' || sqlerrm);
      update public.otp_codes set used = true where whatsapp = v_phone and used = false;
      -- fall through to the manual flow below
    end;
  end if;

  -- 2) WhatsApp API (if ever configured) or manual admin flow — unchanged
  select value into v_url from private.app_config where key = 'whatsapp_edge_function_url';
  select value into v_key from private.app_config where key = 'whatsapp_edge_function_key';
  v_delivery := case when nullif(v_url,'') is not null then 'whatsapp' else 'manual' end;
  if v_delivery = 'manual' then
    select id into v_otp_id from public.otp_codes where whatsapp = v_phone and used = false and expires_at > now() and delivery = 'manual' order by created_at desc limit 1;
    if v_otp_id is not null then return jsonb_build_object('ok', true, 'delivery', 'manual', 'already_pending', true); end if;
  end if;
  select count(*) into v_recent from public.otp_codes where whatsapp = v_phone and created_at > now() - interval '10 minutes';
  if v_recent >= 3 then return jsonb_build_object('ok', false, 'error', 'rate_limited'); end if;
  update public.otp_codes set used = true where whatsapp = v_phone and used = false;
  v_code := public.generate_otp_code();
  insert into public.otp_codes(whatsapp, code_hash, user_id, full_name, delivery, expires_at, issued_at)
  values (v_phone, encode(extensions.digest(v_code, 'sha256'), 'hex'), v_uid, v_name, v_delivery,
          now() + case when v_delivery = 'manual' then interval '24 hours' else interval '10 minutes' end,
          case when v_delivery = 'whatsapp' then now() end)
  returning id into v_otp_id;
  if v_delivery = 'whatsapp' then
    begin
      perform net.http_post(url := v_url, body := jsonb_build_object('phone', v_phone, 'code', v_code, 'template', 'careerk_otp'),
        headers := jsonb_build_object('Content-Type','application/json','Authorization','Bearer ' || coalesce(v_key,'')));
      insert into public.otp_send_log(whatsapp, succeeded) values (v_phone, true);
    exception when others then
      insert into public.otp_send_log(whatsapp, succeeded, error_reason) values (v_phone, false, sqlerrm);
    end;
  else
    insert into public.otp_send_log(whatsapp, succeeded, error_reason) values (v_phone, false, 'manual_admin');
    begin
      insert into public.notifications(user_id, title, body)
      select m.user_id, '[ADMIN] 🔑 طلب استعادة باسورد',
             coalesce(v_name, 'عضو') || ' · ' || v_phone || ' — افتح تبويب "استعادة الباسورد" واضغط "اعمل كود وابعته".'
        from public.managers m where m.user_id is not null and coalesce(m.is_active, true);
    exception when others then null; end;
  end if;
  return jsonb_build_object('ok', true, 'delivery', v_delivery);
end $$;
