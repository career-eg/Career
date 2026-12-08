-- =============================================================
-- CareerK v83 — chat: edit a message within 1 minute + emoji reactions
-- Safe to run more than once.
-- =============================================================
alter table public.chat_messages add column if not exists edited_at timestamptz;

-- Sender can change the text of their own message during the first minute (75 s server-side grace)
create or replace function public.chat_edit_message(p_id uuid, p_body text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_body text := btrim(coalesce(p_body, '')); r record;
begin
  if auth.uid() is null then return jsonb_build_object('ok', false, 'error', 'not_signed_in'); end if;
  if char_length(v_body) < 1 or char_length(v_body) > 2000 then return jsonb_build_object('ok', false, 'error', 'bad_body'); end if;
  update public.chat_messages set body = v_body, edited_at = now()
   where id = p_id and sender_id = auth.uid() and created_at > now() - interval '75 seconds'
   returning * into r;
  if not found then return jsonb_build_object('ok', false, 'error', 'too_late'); end if;
  -- keep the unread bell notification in step with the new text
  update public.notifications set body = left(v_body, 140)
   where user_id = r.receiver_id and ref_key = 'chat:' || r.sender_id::text and read_at is null;
  return jsonb_build_object('ok', true, 'body', r.body, 'edited_at', r.edited_at);
end $$;
grant execute on function public.chat_edit_message(uuid, text) to authenticated;

-- Reactions: one emoji per person per message (like WhatsApp)
create table if not exists public.chat_reactions (
  message_id uuid not null references public.chat_messages(id) on delete cascade,
  user_id    uuid not null default auth.uid(),
  emoji      text not null check (emoji in ('👍','❤️','😂','😮','😢','🙏')),
  created_at timestamptz not null default now(),
  primary key (message_id, user_id)
);
alter table public.chat_reactions enable row level security;
drop policy if exists cr_select on public.chat_reactions;
create policy cr_select on public.chat_reactions for select to authenticated using (
  exists (select 1 from public.chat_messages m where m.id = message_id
          and (m.sender_id = auth.uid() or m.receiver_id = auth.uid()))
  or public.is_real_admin());
revoke all on public.chat_reactions from anon, authenticated;
grant select on public.chat_reactions to authenticated;

-- Toggle: same emoji again (or null) removes it
create or replace function public.chat_react(p_msg uuid, p_emoji text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_old text;
begin
  if auth.uid() is null then return jsonb_build_object('ok', false); end if;
  if not exists (select 1 from public.chat_messages where id = p_msg
                 and (sender_id = auth.uid() or receiver_id = auth.uid())) then
    return jsonb_build_object('ok', false, 'error', 'not_allowed');
  end if;
  select emoji into v_old from public.chat_reactions where message_id = p_msg and user_id = auth.uid();
  if p_emoji is null or p_emoji = v_old then
    delete from public.chat_reactions where message_id = p_msg and user_id = auth.uid();
    return jsonb_build_object('ok', true, 'emoji', null);
  end if;
  insert into public.chat_reactions (message_id, user_id, emoji) values (p_msg, auth.uid(), p_emoji)
  on conflict (message_id, user_id) do update set emoji = excluded.emoji, created_at = now();
  return jsonb_build_object('ok', true, 'emoji', p_emoji);
end $$;
grant execute on function public.chat_react(uuid, text) to authenticated;

select 'v83 ok' as status;
