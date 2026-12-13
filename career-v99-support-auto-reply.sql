-- =============================================================
-- CareerK v99 — support chat: instant welcome reply
--   When a member writes to the official CareerK account and CareerK didn't
--   write to them in the last 12 hours, an automatic reply goes back at once
--   (context 'support_auto'), so nobody is left talking to silence.
-- Safe to run more than once.
-- =============================================================
create or replace function private.support_auto_reply()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.receiver_id <> public.ck_support_id() then return new; end if;
  if exists (select 1 from public.chat_messages
              where sender_id = public.ck_support_id() and receiver_id = new.sender_id
                and created_at > now() - interval '12 hours') then return new; end if;
  insert into public.chat_messages (sender_id, receiver_id, body, context)
  values (public.ck_support_id(), new.sender_id,
          'أهلاً بيك 👋 وصلتنا رسالتك، وفريق CareerK هيرد عليك هنا في أقرب وقت (غالبًا خلال ساعات).' || E'\n' ||
          'لو الموضوع عن حسابك أو التوثيق، ابعت التفاصيل كلها في رسالة واحدة عشان نخلّصه أسرع 🙏',
          'support_auto');
  return new;
exception when others then
  return new; -- never block the member's message
end $$;
drop trigger if exists trg_support_auto_reply on public.chat_messages;
create trigger trg_support_auto_reply after insert on public.chat_messages
  for each row execute function private.support_auto_reply();

select 'v99 ok' as status;
