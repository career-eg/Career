-- =============================================================
-- CareerK v76 — simple in-site chat (شات بسيط)
--   * 1:1 text messages between members (user_id ↔ user_id)
--   * Only VERIFIED members (verified pharmacist, pharmacy account, or admin)
--     can START a conversation. Anyone can REPLY to someone who wrote to them.
--   * Admin (managers table) can read every conversation (T's choice, 5 Dec 2026);
--     the site tells members this in the chat screen.
--   * A new message creates ONE bell notification per unread conversation.
-- Safe to run more than once.
-- =============================================================

create table if not exists public.chat_messages (
  id          uuid primary key default gen_random_uuid(),
  sender_id   uuid not null default auth.uid(),
  receiver_id uuid not null,
  body        text not null check (char_length(btrim(body)) between 1 and 2000),
  context     text check (context is null or char_length(context) <= 200),
  created_at  timestamptz not null default now(),
  read_at     timestamptz,
  check (sender_id <> receiver_id)
);
create index if not exists idx_chat_pair on public.chat_messages (least(sender_id, receiver_id), greatest(sender_id, receiver_id), created_at desc);
create index if not exists idx_chat_receiver_unread on public.chat_messages (receiver_id, created_at desc) where read_at is null;
create index if not exists idx_chat_sender on public.chat_messages (sender_id, created_at desc);

alter table public.chat_messages enable row level security;

-- Is this user allowed to START chats? (verified pharmacist, any pharmacy account, or admin)
create or replace function public.chat_is_trusted(p_uid uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists(select 1 from public.pharmacists where user_id = p_uid and is_verified = true)
      -- legacy pharmacy-owner accounts only (pharmacists get a pharmacies row when they post a sale/job)
      or (exists(select 1 from public.pharmacies where user_id = p_uid)
          and not exists(select 1 from public.pharmacists where user_id = p_uid))
      or exists(select 1 from public.managers    where user_id = p_uid and is_active = true);
$$;

create or replace function public.chat_can_send(p_to uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select auth.uid() is not null and p_to is not null and p_to <> auth.uid()
     and (public.chat_is_trusted(auth.uid())
          or exists(select 1 from public.chat_messages where sender_id = p_to and receiver_id = auth.uid()));
$$;
grant execute on function public.chat_is_trusted(uuid) to authenticated;
grant execute on function public.chat_can_send(uuid)   to authenticated;

drop policy if exists chat_select_own   on public.chat_messages;
drop policy if exists chat_insert_own   on public.chat_messages;
drop policy if exists chat_admin_select on public.chat_messages;
drop policy if exists chat_admin_delete on public.chat_messages;

create policy chat_select_own on public.chat_messages for select to authenticated
  using (sender_id = auth.uid() or receiver_id = auth.uid());
create policy chat_insert_own on public.chat_messages for insert to authenticated
  with check (sender_id = auth.uid() and public.chat_can_send(receiver_id));
create policy chat_admin_select on public.chat_messages for select to authenticated
  using (public.is_real_admin());
create policy chat_admin_delete on public.chat_messages for delete to authenticated
  using (public.is_real_admin());
-- No UPDATE policy on purpose: messages can't be edited; read receipts go through chat_mark_read().

-- Display name / avatar for any member (pharmacist first, then pharmacy)
create or replace function public.chat_member_card(p_uid uuid)
returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(
    (select jsonb_build_object('name', full_name, 'avatar', avatar_url, 'role', 'pharmacist', 'verified', is_verified, 'profile_id', id)
       from public.pharmacists where user_id = p_uid limit 1),
    (select jsonb_build_object('name', name, 'avatar', avatar_url, 'role', 'pharmacy', 'verified', true, 'profile_id', id)
       from public.pharmacies where user_id = p_uid limit 1),
    jsonb_build_object('name', 'عضو CareerK', 'avatar', null, 'role', null, 'verified', false, 'profile_id', null)
  );
$$;
grant execute on function public.chat_member_card(uuid) to authenticated;

-- My conversations, newest first
create or replace function public.chat_inbox()
returns table (other_id uuid, other jsonb, last_body text, last_at timestamptz, last_from_me boolean, unread int)
language sql stable security definer set search_path = public as $$
  with mine as (
    select case when sender_id = auth.uid() then receiver_id else sender_id end as other_id, *
    from public.chat_messages
    where sender_id = auth.uid() or receiver_id = auth.uid()
  ), last as (
    select distinct on (other_id) other_id, body, created_at, sender_id = auth.uid() as from_me
    from mine order by other_id, created_at desc
  )
  select l.other_id, public.chat_member_card(l.other_id), l.body, l.created_at, l.from_me,
         (select count(*)::int from mine m where m.other_id = l.other_id and m.receiver_id = auth.uid() and m.read_at is null)
  from last l order by l.created_at desc limit 200;
$$;
grant execute on function public.chat_inbox() to authenticated;

create or replace function public.chat_unread_count()
returns int language sql stable security definer set search_path = public as $$
  select count(*)::int from public.chat_messages where receiver_id = auth.uid() and read_at is null;
$$;
grant execute on function public.chat_unread_count() to authenticated;

create or replace function public.chat_mark_read(p_other uuid)
returns int language plpgsql security definer set search_path = public as $$
declare n int;
begin
  update public.chat_messages set read_at = now()
   where receiver_id = auth.uid() and sender_id = p_other and read_at is null;
  get diagnostics n = row_count;
  update public.notifications set read_at = now()
   where user_id = auth.uid() and ref_key = 'chat:' || p_other::text and read_at is null;
  return n;
end $$;
grant execute on function public.chat_mark_read(uuid) to authenticated;

-- Admin: every conversation pair
create or replace function public.chat_admin_threads()
returns table (a uuid, b uuid, a_card jsonb, b_card jsonb, last_body text, last_at timestamptz, total int)
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_real_admin() then raise exception 'not allowed'; end if;
  return query
  with p as (
    select least(sender_id, receiver_id) as a, greatest(sender_id, receiver_id) as b, body, created_at
    from public.chat_messages
  ), last as (
    select distinct on (p.a, p.b) p.a, p.b, p.body, p.created_at from p order by p.a, p.b, p.created_at desc
  )
  select l.a, l.b, public.chat_member_card(l.a), public.chat_member_card(l.b), l.body, l.created_at,
         (select count(*)::int from p where p.a = l.a and p.b = l.b)
  from last l order by l.created_at desc limit 300;
end $$;
grant execute on function public.chat_admin_threads() to authenticated;

-- Bell notification: one per unread conversation (ref_key chat:<sender>)
create or replace function public.trg_chat_notify()
returns trigger language plpgsql security definer set search_path = public as $$
declare who jsonb;
begin
  who := public.chat_member_card(new.sender_id);
  delete from public.notifications where user_id = new.receiver_id and ref_key = 'chat:' || new.sender_id::text;
  insert into public.notifications (user_id, title, body, kind, link, ref_key)
  values (new.receiver_id,
          '💬 رسالة جديدة من ' || coalesce(who->>'name', 'عضو CareerK'),
          left(new.body, 140), 'chat', 'chat:' || new.sender_id::text, 'chat:' || new.sender_id::text);
  return new;
end $$;
drop trigger if exists chat_notify on public.chat_messages;
create trigger chat_notify after insert on public.chat_messages
  for each row execute function public.trg_chat_notify();

-- Light anti-spam: max 30 messages a minute and 15 NEW conversations a day per sender
create or replace function public.trg_chat_rate()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if (select count(*) from public.chat_messages where sender_id = new.sender_id and created_at > now() - interval '1 minute') >= 30 then
    raise exception 'chat_rate_limit';
  end if;
  if not exists(select 1 from public.chat_messages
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
drop trigger if exists chat_rate on public.chat_messages;
create trigger chat_rate before insert on public.chat_messages
  for each row execute function public.trg_chat_rate();

do $$
begin
  if not exists (select 1 from pg_publication_tables
                 where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'chat_messages') then
    execute 'alter publication supabase_realtime add table public.chat_messages';
  end if;
end $$;

grant select, insert, delete on public.chat_messages to authenticated;
