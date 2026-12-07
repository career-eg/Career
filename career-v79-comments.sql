-- =============================================================
-- CareerK v79 — comments under listings (jobs + pharmacy sales)
--   * Everyone (visitors too) can READ comments.
--   * Only trusted members (verified pharmacist, pharmacy account, admin)
--     can WRITE — same rule as starting a chat.
--   * Author can delete own comment; admin can hide / delete any.
--   * Listing owner + earlier commenters get ONE bell notification per listing.
--   * If the listing owner blocked you, you can't comment on their listing.
--   * Anti-spam: max 20 comments an hour per member.
-- Safe to run more than once.
-- =============================================================

create table if not exists public.listing_comments (
  id          uuid primary key default gen_random_uuid(),
  target_type text not null check (target_type in ('job','sale')),
  target_id   uuid not null,
  user_id     uuid not null default auth.uid(),
  body        text not null check (char_length(btrim(body)) between 1 and 1000),
  is_hidden   boolean not null default false,
  created_at  timestamptz not null default now()
);
create index if not exists idx_lc_target on public.listing_comments (target_type, target_id, created_at);
create index if not exists idx_lc_user   on public.listing_comments (user_id, created_at desc);

alter table public.listing_comments enable row level security;

-- Owner (user id) of a job / sale listing
create or replace function public.listing_owner(p_type text, p_id uuid)
returns uuid language plpgsql stable security definer set search_path = public as $$
declare v uuid;
begin
  if p_type = 'job' then
    select ph.user_id into v from public.jobs j join public.pharmacies ph on ph.id = j.pharmacy_id where j.id = p_id;
  elsif p_type = 'sale' then
    select coalesce(nullif(to_jsonb(s)->>'seller_user_id','')::uuid, ph.user_id) into v
      from public.pharmacy_sales s left join public.pharmacies ph on ph.id = s.pharmacy_id where s.id = p_id;
  end if;
  return v;
end $$;

drop policy if exists lc_select_anon  on public.listing_comments;
drop policy if exists lc_select_auth  on public.listing_comments;
drop policy if exists lc_insert       on public.listing_comments;
drop policy if exists lc_delete       on public.listing_comments;
drop policy if exists lc_admin_update on public.listing_comments;

create policy lc_select_anon on public.listing_comments for select to anon
  using (is_hidden = false);
create policy lc_select_auth on public.listing_comments for select to authenticated
  using (is_hidden = false or user_id = auth.uid() or public.is_real_admin());
create policy lc_insert on public.listing_comments for insert to authenticated
  with check (user_id = auth.uid() and public.chat_is_trusted(auth.uid()));
create policy lc_delete on public.listing_comments for delete to authenticated
  using (user_id = auth.uid() or public.is_real_admin());
create policy lc_admin_update on public.listing_comments for update to authenticated
  using (public.is_real_admin()) with check (public.is_real_admin());

grant select on public.listing_comments to anon, authenticated;
grant insert, delete, update on public.listing_comments to authenticated;

-- Comments of one listing with the author's name card (public)
create or replace function public.listing_comments_for(p_type text, p_id uuid)
returns table (id uuid, user_id uuid, body text, created_at timestamptz, is_hidden boolean, author jsonb)
language sql stable security definer set search_path = public as $$
  select c.id, c.user_id, c.body, c.created_at, c.is_hidden, public.chat_member_card(c.user_id)
    from public.listing_comments c
   where c.target_type = p_type and c.target_id = p_id
     and (c.is_hidden = false or c.user_id = auth.uid())
   order by c.created_at asc
   limit 300;
$$;
grant execute on function public.listing_comments_for(text, uuid) to anon, authenticated;

-- Before insert: listing must exist, owner must not have blocked you, rate limit
create or replace function public.trg_lc_before()
returns trigger language plpgsql security definer set search_path = public as $$
declare v_owner uuid;
begin
  v_owner := public.listing_owner(new.target_type, new.target_id);
  if v_owner is null then raise exception 'comment_no_listing'; end if;
  if exists(select 1 from public.user_blocks where blocker_id = v_owner and blocked_id = new.user_id) then
    raise exception 'comment_blocked';
  end if;
  if (select count(*) from public.listing_comments
       where user_id = new.user_id and created_at > now() - interval '1 hour') >= 20 then
    raise exception 'comment_rate_limit';
  end if;
  new.body := btrim(new.body);
  return new;
end $$;
drop trigger if exists lc_before on public.listing_comments;
create trigger lc_before before insert on public.listing_comments
  for each row execute function public.trg_lc_before();

-- After insert: notify owner + earlier commenters (one notification per listing per person)
create or replace function public.trg_lc_notify()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v_owner uuid := public.listing_owner(new.target_type, new.target_id);
  v_name  text := coalesce(public.chat_member_card(new.user_id)->>'name', 'عضو CareerK');
  v_title text;
  v_link  text := new.target_type || ':' || new.target_id::text;
  v_ref   text := 'comment:' || new.target_type || ':' || new.target_id::text;
  r record;
begin
  if new.target_type = 'job' then select title into v_title from public.jobs where id = new.target_id;
  else select title into v_title from public.pharmacy_sales where id = new.target_id; end if;
  for r in
    select distinct u as uid from (
      select v_owner as u
      union all
      select c.user_id from public.listing_comments c
       where c.target_type = new.target_type and c.target_id = new.target_id and c.is_hidden = false
    ) x
    where u is not null and u <> new.user_id
      and not exists(select 1 from public.user_blocks b where b.blocker_id = x.u and b.blocked_id = new.user_id)
  loop
    delete from public.notifications where user_id = r.uid and ref_key = v_ref and read_at is null;
    insert into public.notifications (user_id, title, body, kind, link, ref_key)
    values (r.uid,
            '💬 ' || v_name || (case when r.uid = v_owner then ' علّق على إعلانك' else ' علّق على إعلان انت علّقت عليه' end),
            left(coalesce(v_title || ' — ', '') || new.body, 160),
            'comment', v_link, v_ref);
  end loop;
  return new;
exception when others then
  return new; -- never block a comment because of a notification problem
end $$;
drop trigger if exists lc_notify on public.listing_comments;
create trigger lc_notify after insert on public.listing_comments
  for each row execute function public.trg_lc_notify();

-- Reports can now point at a comment
alter table public.content_reports drop constraint if exists content_reports_target_type_check;
alter table public.content_reports add constraint content_reports_target_type_check
  check (target_type in ('job','sale','pharmacist','chat','user','comment'));

create or replace function public.notify_admins_new_report()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v_label text := case new.target_type
    when 'job' then 'وظيفة' when 'sale' then 'إعلان صيدلية' when 'pharmacist' then 'بروفايل صيدلي'
    when 'chat' then 'محادثة' when 'comment' then 'تعليق' else 'عضو' end;
  v_reason text := case new.reason
    when 'spam' then 'سبام / إعلان مكرر' when 'fake' then 'بيانات مزيفة أو احتيال'
    when 'abuse' then 'إساءة أو تحرش' when 'inappropriate' then 'محتوى غير لائق'
    when 'illegal' then 'مخالف للقانون' else 'سبب آخر' end;
begin
  insert into public.notifications (user_id, title, body, kind, link)
  select m.user_id, '🚩 [ADMIN] بلاغ جديد',
         'بلاغ على ' || v_label || ' — ' || v_reason || coalesce(' — ' || left(new.details, 120), ''),
         'admin', 'reports'
    from public.managers m where m.is_active = true;
  return new;
exception when others then
  return new;
end $$;
