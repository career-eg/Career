-- =============================================================
-- CareerK v93 — chat with the official CareerK account (الدعم)
--   * Any signed-in member (verified or not) can message "CareerK".
--   * CareerK has no login; it is a fixed id (ck_support_id()).
--   * Admins (and helpers with the 'support' task) read & answer from the admin dashboard.
--   * Support email shown on the CareerK card: careerk.support@gmail.com
-- Safe to run more than once.
-- =============================================================

create or replace function public.ck_support_id()
returns uuid language sql immutable as $$ select '00000000-0000-0000-0000-00000000c4c4'::uuid $$;
grant execute on function public.ck_support_id() to anon, authenticated;

create or replace function public.platform_card()
returns jsonb language sql immutable as $$
  select jsonb_build_object('name', 'CareerK', 'avatar', 'https://careerk.net/icon-512.png',
                            'verified', true, 'role', 'platform',
                            'support_id', '00000000-0000-0000-0000-00000000c4c4',
                            'email', 'careerk.support@gmail.com');
$$;
grant execute on function public.platform_card() to anon, authenticated;

-- Member card: the support id shows as the official CareerK account
create or replace function public.chat_member_card(p_uid uuid)
returns jsonb language sql stable security definer set search_path = public as $$
  select case when p_uid = public.ck_support_id() then public.platform_card() else
  coalesce(
    (select jsonb_build_object('name', full_name, 'avatar', avatar_url, 'role', 'pharmacist', 'verified', is_verified, 'profile_id', id)
       from public.pharmacists where user_id = p_uid limit 1),
    (select jsonb_build_object('name', name, 'avatar', avatar_url, 'role', 'pharmacy', 'verified', true, 'profile_id', id)
       from public.pharmacies where user_id = p_uid limit 1),
    jsonb_build_object('name', 'عضو CareerK', 'avatar', null, 'role', null, 'verified', false, 'profile_id', null)
  ) || jsonb_build_object('team', public.careerk_team_role(p_uid)) end;
$$;
grant execute on function public.chat_member_card(uuid) to authenticated;

-- Anyone signed in may write to CareerK
create or replace function public.chat_can_send(p_to uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select auth.uid() is not null and p_to is not null and p_to <> auth.uid()
     and (p_to = public.ck_support_id() or (
         not exists(select 1 from public.user_blocks b
                     where (b.blocker_id = p_to and b.blocked_id = auth.uid())
                        or (b.blocker_id = auth.uid() and b.blocked_id = p_to))
     and (public.chat_is_trusted(auth.uid())
          or exists(select 1 from public.chat_messages where sender_id = p_to and receiver_id = auth.uid()))));
$$;
grant execute on function public.chat_can_send(uuid) to authenticated;

-- Bell notification: none for the CareerK id itself (it isn't a real user)
create or replace function public.trg_chat_notify()
returns trigger language plpgsql security definer set search_path = public as $$
declare who jsonb;
begin
  if new.receiver_id = public.ck_support_id() then return new; end if;
  who := public.chat_member_card(new.sender_id);
  delete from public.notifications where user_id = new.receiver_id and ref_key = 'chat:' || new.sender_id::text;
  insert into public.notifications (user_id, title, body, kind, link, ref_key)
  values (new.receiver_id,
          '💬 رسالة جديدة من ' || coalesce(who->>'name', 'عضو CareerK'),
          left(new.body, 140), 'chat', 'chat:' || new.sender_id::text, 'chat:' || new.sender_id::text);
  return new;
end $$;

-- Rate limit: CareerK's own replies are never limited; messages TO CareerK don't count as "new chats"
create or replace function public.trg_chat_rate()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.sender_id = public.ck_support_id() then return new; end if;
  if (select count(*) from public.chat_messages where sender_id = new.sender_id and created_at > now() - interval '1 minute') >= 30 then
    raise exception 'chat_rate_limit';
  end if;
  if new.receiver_id <> public.ck_support_id()
     and not exists(select 1 from public.chat_messages
                 where (sender_id = new.sender_id and receiver_id = new.receiver_id)
                    or (sender_id = new.receiver_id and receiver_id = new.sender_id))
     and not public.is_real_admin()
     and (select count(distinct receiver_id) from public.chat_messages c
           where c.sender_id = new.sender_id and c.created_at > now() - interval '1 day'
             and not exists(select 1 from public.chat_messages o where o.sender_id = c.receiver_id and o.receiver_id = c.sender_id and o.created_at < c.created_at)) >= 15 then
    raise exception 'chat_new_limit';
  end if;
  return new;
end $$;

-- ---------- admin / helper side ----------
create or replace function public.support_allowed()
returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(public.is_real_admin(), false) or coalesce(public.helper_can('support'), false);
$$;
grant execute on function public.support_allowed() to authenticated;

-- One row per member who talked to CareerK
create or replace function public.support_inbox()
returns table (user_id uuid, card jsonb, last_body text, last_at timestamptz, last_from_member boolean, unread int, total int)
language plpgsql stable security definer set search_path = public as $$
declare s uuid := public.ck_support_id();
begin
  if not public.support_allowed() then raise exception 'not allowed'; end if;
  return query
  with m as (
    select case when sender_id = s then receiver_id else sender_id end as uid, *
    from public.chat_messages where sender_id = s or receiver_id = s
  ), last as (
    select distinct on (m.uid) m.uid, m.body, m.created_at, m.sender_id <> s as from_member from m order by m.uid, m.created_at desc
  )
  select l.uid, public.chat_member_card(l.uid), l.body, l.created_at, l.from_member,
         (select count(*)::int from m where m.uid = l.uid and m.receiver_id = s and m.read_at is null),
         (select count(*)::int from m where m.uid = l.uid)
  from last l order by l.created_at desc limit 300;
end $$;
grant execute on function public.support_inbox() to authenticated;

create or replace function public.support_thread(p_user uuid)
returns table (id uuid, from_member boolean, body text, created_at timestamptz, read_at timestamptz)
language plpgsql stable security definer set search_path = public as $$
declare s uuid := public.ck_support_id();
begin
  if not public.support_allowed() then raise exception 'not allowed'; end if;
  return query
  select c.id, c.sender_id = p_user, c.body, c.created_at, c.read_at
  from public.chat_messages c
  where (c.sender_id = p_user and c.receiver_id = s) or (c.sender_id = s and c.receiver_id = p_user)
  order by c.created_at asc limit 500;
end $$;
grant execute on function public.support_thread(uuid) to authenticated;

create or replace function public.support_mark_read(p_user uuid)
returns int language plpgsql security definer set search_path = public as $$
declare n int;
begin
  if not public.support_allowed() then raise exception 'not allowed'; end if;
  update public.chat_messages set read_at = now()
   where sender_id = p_user and receiver_id = public.ck_support_id() and read_at is null;
  get diagnostics n = row_count;
  return n;
end $$;
grant execute on function public.support_mark_read(uuid) to authenticated;

create or replace function public.support_reply(p_user uuid, p_body text)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_id uuid;
begin
  if not public.support_allowed() then raise exception 'not allowed'; end if;
  if p_user is null or p_user = public.ck_support_id() then raise exception 'bad user'; end if;
  insert into public.chat_messages (sender_id, receiver_id, body, context)
  values (public.ck_support_id(), p_user, btrim(p_body), 'support')
  returning id into v_id;
  update public.chat_messages set read_at = now()
   where sender_id = p_user and receiver_id = public.ck_support_id() and read_at is null;
  return v_id;
end $$;
grant execute on function public.support_reply(uuid, text) to authenticated;

create or replace function public.support_unread_count()
returns int language plpgsql stable security definer set search_path = public as $$
begin
  if not public.support_allowed() then return 0; end if;
  return (select count(*)::int from public.chat_messages where receiver_id = public.ck_support_id() and read_at is null);
end $$;
grant execute on function public.support_unread_count() to authenticated;

-- the "CareerK team" helper already has every task → give it the new one too
update public.pharmacists
   set helper_permissions = array_append(helper_permissions, 'support')
 where is_helper = true and whatsapp = '201205409238' and not ('support' = any(helper_permissions));

-- check
select public.chat_member_card(public.ck_support_id()) as careerk_card,
       (select count(*) from public.pharmacists where 'support' = any(helper_permissions)) as helpers_with_support;
