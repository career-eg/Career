-- CareerK v97 — «تسويق صيدليتك»: no word «الدرس» (T: «خليها أشيك»)
--   body second line: "افهم أهل المنطقة · 1/64"   ·   notification: «📈 تسويق صيدليتك — فكرة النهارده»
update private.marketing_queue
   set body = regexp_replace(body, E'الدرس (\\d+) من (\\d+) · ([^\\n]+)', E'\\3 · \\1/\\2');
update public.community_posts p set body = m.body from private.marketing_queue m where m.post_id = p.id;

create or replace function public.notify_community_post()
returns trigger language plpgsql security definer set search_path = public as $$
declare v_name text; v_title text; v_body text;
begin
  if new.is_hidden then return new; end if;
  v_name := case when new.user_id is null then 'CareerK'
                 else coalesce(public.chat_member_card(new.user_id)->>'name', 'عضو CareerK') end;
  v_title := case new.kind
               when 'tip'       then '💡 معلومة النهارده من CareerK'
               when 'marketing' then '📈 تسويق صيدليتك — فكرة النهارده'
               when 'question'  then '❓ ' || v_name || ' سأل في المجتمع'
               when 'shortage'  then '💊 ' || v_name || ' بيدوّر على صنف ناقص'
               when 'diary'     then '📝 ' || v_name || ' كتب في المجتمع'
               else '🗨️ بوست جديد في المجتمع' end;
  v_body := case when new.kind = 'marketing' then split_part(new.body, E'\n', 1)
                 else left(regexp_replace(new.body, '\s+', ' ', 'g'), 140) end;
  insert into notifications (user_id, title, body, kind, link, ref_key)
  select u.uid, v_title, v_body, 'post', 'post:' || new.id, 'post:' || new.id
  from (select user_id as uid from pharmacists where user_id is not null
        union select user_id from pharmacies where user_id is not null) u
  where u.uid is distinct from new.user_id
    and (new.user_id is null or not exists(select 1 from user_blocks b where b.blocker_id = u.uid and b.blocked_id = new.user_id))
  on conflict (user_id, ref_key) where ref_key is not null do nothing;
  return new;
exception when others then
  return new;
end $$;
update notifications set title = '📈 تسويق صيدليتك — فكرة النهارده' where title = '📈 تسويق صيدليتك — درس النهارده';

select (select replace(body, chr(10), ' / ') from private.marketing_queue where seq = 1) as first,
       (select replace(body, chr(10), ' / ') from private.marketing_queue where seq = 64) as last;
