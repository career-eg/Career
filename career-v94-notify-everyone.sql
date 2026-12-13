-- =============================================================
-- CareerK v94 — notifications for everything, to everyone
--   * New job      → every pharmacist with job alerts on, in ANY governorate
--                    (if a member picked specific governorates, only those).
--   * New relief   → every pharmacist in the same governorate.
--   * New post in the community (incl. the daily tip) → every member
--                    (pharmacists + pharmacies) except the author / people who blocked them.
--   * New pharmacy for sale → every pharmacist.
--   Each notification row already turns into a phone push (v81 trigger notif_push).
-- Safe to run more than once.
-- =============================================================

-- 1) Jobs: all governorates unless the member chose some
create or replace function public.notify_job_alerts()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v_poster  uuid;
  v_ph_name text;
  v_shift   text;
  v_where   text;
begin
  if new.is_active is not true then return new; end if;
  select user_id, name into v_poster, v_ph_name from pharmacies where id = new.pharmacy_id;
  v_shift := case new.shift_type when 'morning' then 'صباحي' when 'evening' then 'مسائي' when 'night' then 'ليلي'
                                 when 'fulltime' then 'دوام كامل' when 'rotational' then 'شيفتات' else null end;
  v_where := coalesce(nullif(new.city, '') || ' · ', '') || gov_ar(new.governorate);

  insert into notifications (user_id, title, body, kind, link, ref_key)
  select p.user_id,
         '💼 وظيفة جديدة في ' || v_where,
         coalesce(nullif(new.title, ''), 'وظيفة صيدلي') ||
           coalesce(' · ' || v_shift, '') ||
           case when new.salary_min is not null then ' · من ' || new.salary_min || ' ج' else '' end ||
           coalesce(' — ' || v_ph_name, ''),
         'job', 'job:' || new.id, 'job:' || new.id
  from pharmacists p
  where p.job_alerts
    and p.user_id is not null
    and p.user_id is distinct from v_poster
    and (coalesce(cardinality(p.alert_govs), 0) = 0 or new.governorate = any(p.alert_govs))
    and (coalesce(cardinality(p.alert_shifts), 0) = 0 or new.shift_type = any(p.alert_shifts))
  on conflict (user_id, ref_key) where ref_key is not null do nothing;
  return new;
end $$;

-- 2) Relief shifts: every pharmacist in that governorate
create or replace function public.notify_relief_shift()
returns trigger language plpgsql security definer set search_path = public as $$
declare v_when text;
begin
  v_when := case when new.shift_date = (now() at time zone 'Africa/Cairo')::date then 'النهارده'
                 when new.shift_date = (now() at time zone 'Africa/Cairo')::date + 1 then 'بكرة'
                 else to_char(new.shift_date, 'DD/MM') end
            || ' من ' || time_ar(new.start_time) || ' لـ ' || time_ar(new.end_time);
  insert into notifications (user_id, title, body, kind, link, ref_key)
  select p.user_id,
         '🚨 مطلوب صيدلي بديل ' || v_when,
         new.pharmacy_name || ' · ' || coalesce(nullif(new.city, '') || ' · ', '') || gov_ar(new.governorate) ||
           case when new.pay is not null then ' · ' || new.pay || ' ج' else '' end,
         'relief', 'relief:' || new.id, 'relief:' || new.id
  from pharmacists p
  where p.user_id is not null
    and p.user_id <> new.poster_user_id
    and p.governorate = new.governorate
  on conflict (user_id, ref_key) where ref_key is not null do nothing;
  return new;
end $$;

-- 3) Community posts (and the daily tip) → every member
create or replace function public.notify_community_post()
returns trigger language plpgsql security definer set search_path = public as $$
declare v_name text; v_title text;
begin
  if new.is_hidden then return new; end if;
  v_name := case when new.user_id is null then 'CareerK'
                 else coalesce(public.chat_member_card(new.user_id)->>'name', 'عضو CareerK') end;
  v_title := case new.kind
               when 'tip'      then '💡 معلومة النهارده من CareerK'
               when 'question' then '❓ ' || v_name || ' سأل في المجتمع'
               when 'shortage' then '💊 ' || v_name || ' بيدوّر على صنف ناقص'
               when 'diary'    then '📝 ' || v_name || ' كتب في المجتمع'
               else '🗨️ بوست جديد في المجتمع' end;
  insert into notifications (user_id, title, body, kind, link, ref_key)
  select u.uid, v_title, left(regexp_replace(new.body, '\s+', ' ', 'g'), 140), 'post', 'post:' || new.id, 'post:' || new.id
  from (select user_id as uid from pharmacists where user_id is not null
        union select user_id from pharmacies where user_id is not null) u
  where u.uid is distinct from new.user_id
    and (new.user_id is null or not exists(select 1 from user_blocks b where b.blocker_id = u.uid and b.blocked_id = new.user_id))
  on conflict (user_id, ref_key) where ref_key is not null do nothing;
  return new;
exception when others then
  return new; -- notifications must never block a post
end $$;
drop trigger if exists trg_notify_community_post on public.community_posts;
create trigger trg_notify_community_post after insert on public.community_posts
  for each row execute function public.notify_community_post();

-- 4) Pharmacy for sale → every pharmacist
create or replace function public.notify_pharmacy_sale()
returns trigger language plpgsql security definer set search_path = public as $$
declare v_seller uuid;
begin
  if new.is_active is not true then return new; end if;
  select coalesce(new.seller_user_id, ph.user_id) into v_seller from (select 1) x left join pharmacies ph on ph.id = new.pharmacy_id;
  insert into notifications (user_id, title, body, kind, link, ref_key)
  select p.user_id,
         '🏪 صيدلية للبيع في ' || coalesce(nullif(new.city, '') || ' · ', '') || gov_ar(new.governorate),
         coalesce(nullif(new.title, ''), 'صيدلية للبيع') ||
           case when new.asking_price is not null then ' · ' || to_char(new.asking_price, 'FM999,999,999') || ' ج' else '' end,
         'sale', 'sale:' || new.id, 'sale:' || new.id
  from pharmacists p
  where p.user_id is not null and p.user_id is distinct from v_seller
  on conflict (user_id, ref_key) where ref_key is not null do nothing;
  return new;
exception when others then
  return new;
end $$;
drop trigger if exists trg_notify_pharmacy_sale on public.pharmacy_sales;
create trigger trg_notify_pharmacy_sale after insert on public.pharmacy_sales
  for each row execute function public.notify_pharmacy_sale();

-- check
select (select count(*) from information_schema.triggers where trigger_name in ('trg_notify_community_post','trg_notify_pharmacy_sale')) as new_triggers;
