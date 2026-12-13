-- =============================================================
-- CareerK v98 — chat: delete your own message + no double messages on a weak network
--   * chat_delete_message(id): the sender removes a message for both sides
--     (it shows «🚫 الرسالة دي اتمسحت»). The original text is kept privately
--     for the admins in case of a report (private.chat_deleted).
--   * client_id: the app sends the same id when it retries a message, so a slow
--     network can't create the same message twice.
-- Safe to run more than once.
-- =============================================================
alter table public.chat_messages add column if not exists deleted_at timestamptz;
alter table public.chat_messages add column if not exists client_id uuid;
create unique index if not exists chat_messages_sender_client_uq
  on public.chat_messages (sender_id, client_id) where client_id is not null;

create table if not exists private.chat_deleted (
  message_id uuid primary key,
  sender_id  uuid,
  receiver_id uuid,
  body       text,
  sent_at    timestamptz,
  deleted_at timestamptz default now()
);
alter table private.chat_deleted enable row level security;

create or replace function public.chat_delete_message(p_id uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare r record;
begin
  if auth.uid() is null then return jsonb_build_object('ok', false, 'error', 'not_signed_in'); end if;
  select * into r from public.chat_messages where id = p_id and sender_id = auth.uid() and deleted_at is null;
  if not found then return jsonb_build_object('ok', false, 'error', 'not_found'); end if;
  insert into private.chat_deleted (message_id, sender_id, receiver_id, body, sent_at)
  values (r.id, r.sender_id, r.receiver_id, r.body, r.created_at) on conflict (message_id) do nothing;
  update public.chat_messages set body = '🚫 الرسالة دي اتمسحت', deleted_at = now(), edited_at = now()
   where id = p_id;
  delete from public.chat_reactions where message_id = p_id;
  update public.notifications set body = '🚫 الرسالة اتمسحت'
   where user_id = r.receiver_id and ref_key = 'chat:' || r.sender_id::text and read_at is null
     and body = left(r.body, 140);
  return jsonb_build_object('ok', true, 'deleted_at', now());
end $$;
revoke all on function public.chat_delete_message(uuid) from public, anon;
grant execute on function public.chat_delete_message(uuid) to authenticated;

select 'v98 ok' as status,
       (select count(*) from information_schema.columns where table_name = 'chat_messages' and column_name in ('deleted_at','client_id')) as new_cols;
