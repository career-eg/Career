-- =============================================================
-- CareerK v95 — «تسويق صيدليتك»: 64 lessons, one a day at 7:00 AM Cairo, in order
--   * New community kind 'marketing' (own filter chip on the site), posted by the
--     official CareerK account (user_id null, like the daily tip).
--   * private.marketing_queue holds the 64 lessons (text + image on careerk.net/marketing/).
--   * pg_cron runs every hour; the function posts the next lesson once a day when it is
--     7 AM or later in Cairo (so it stays at 7 AM even when Egypt changes its clock).
--   * Every new post already notifies all members (v94) — title adjusted for this kind.
-- Safe to run more than once (the queue is only filled if empty).
-- =============================================================

do $$ declare c text; begin
  for c in select conname from pg_constraint where conrelid = 'public.community_posts'::regclass and contype = 'c'
            and (pg_get_constraintdef(oid) like '%user_id IS NOT NULL%' or pg_get_constraintdef(oid) like '%''diary''%') loop
    execute format('alter table public.community_posts drop constraint %I', c);
  end loop;
end $$;
alter table public.community_posts add constraint community_posts_kind_check
  check (kind in ('question','shortage','diary','tip','marketing'));
alter table public.community_posts add constraint community_posts_author_check
  check (user_id is not null or kind in ('tip','marketing'));

create table if not exists private.marketing_queue (
  seq        int primary key,
  body       text not null,
  image      text not null,
  post_id    uuid,
  posted_at  timestamptz
);
alter table private.marketing_queue enable row level security;

insert into private.marketing_queue (seq, body, image)
select * from (values

  (1, 'ابدأ بالسؤال اللي بيتكرر

الدرس 1 من 64 · افهم أهل المنطقة', 'https://careerk.net/marketing/CareerK-01.png'),
  (2, 'سجّل الدوا اللي الناس سألت عليه وملقتوش

الدرس 2 من 64 · افهم أهل المنطقة', 'https://careerk.net/marketing/CareerK-02.png'),
  (3, 'شوف الصيدلية بعين اللي داخلها لأول مرة

الدرس 3 من 64 · افهم أهل المنطقة', 'https://careerk.net/marketing/CareerK-03.png'),
  (4, 'افهم السؤال اللي ورا طلب المنتج

الدرس 4 من 64 · افهم أهل المنطقة', 'https://careerk.net/marketing/CareerK-04.png'),
  (5, 'اسمع المريض اللي متمسّك بصنف بعينه

الدرس 5 من 64 · افهم أهل المنطقة', 'https://careerk.net/marketing/CareerK-05.png'),
  (6, 'راقب الناس بتستنى فين وليه

الدرس 6 من 64 · افهم أهل المنطقة', 'https://careerk.net/marketing/CareerK-06.png'),
  (7, 'اسأل عن تعديل محدد

الدرس 7 من 64 · افهم أهل المنطقة', 'https://careerk.net/marketing/CareerK-07.png'),
  (8, 'وفّر مشوار على اللي بيدوّر على دوا ناقص

الدرس 8 من 64 · افهم أهل المنطقة', 'https://careerk.net/marketing/CareerK-08.png'),
  (9, 'ابدأ بناس تعرف توصل لهم

الدرس 9 من 64 · اختار مين هتخدم', 'https://careerk.net/marketing/CareerK-09.png'),
  (10, 'خصّص طريقة الخدمة حسب الاحتياج

الدرس 10 من 64 · اختار مين هتخدم', 'https://careerk.net/marketing/CareerK-10.png'),
  (11, 'سهّل المهمة على اللي بيجيب علاج لحد من أهله

الدرس 11 من 64 · اختار مين هتخدم', 'https://careerk.net/marketing/CareerK-11.png'),
  (12, 'سهّل الزيارة على الكبير في السن

الدرس 12 من 64 · اختار مين هتخدم', 'https://careerk.net/marketing/CareerK-12.png'),
  (13, 'خفّف الكلام اللي الأم لازم تفتكره وسط الزحمة

الدرس 13 من 64 · اختار مين هتخدم', 'https://careerk.net/marketing/CareerK-13.png'),
  (14, 'اعرف الساعة اللي تفرق مع أهل المنطقة

الدرس 14 من 64 · اختار مين هتخدم', 'https://careerk.net/marketing/CareerK-14.png'),
  (15, 'احترم ميزانية البيت

الدرس 15 من 64 · اختار مين هتخدم', 'https://careerk.net/marketing/CareerK-15.png'),
  (16, 'اختبر خدمة تهم ناس علاج الشهر

الدرس 16 من 64 · اختار مين هتخدم', 'https://careerk.net/marketing/CareerK-16.png'),
  (17, 'اكتب وعد تقدر تنفّذه

الدرس 17 من 64 · خلّي وعدك واضح', 'https://careerk.net/marketing/CareerK-17.png'),
  (18, 'خلّي شرح الروشتة ثابت بين الورديات

الدرس 18 من 64 · خلّي وعدك واضح', 'https://careerk.net/marketing/CareerK-18.png'),
  (19, 'اشرح فرق السعر على أساس واضح

الدرس 19 من 64 · خلّي وعدك واضح', 'https://careerk.net/marketing/CareerK-19.png'),
  (20, 'سهّل العثور على المعلومة

الدرس 20 من 64 · خلّي وعدك واضح', 'https://careerk.net/marketing/CareerK-20.png'),
  (21, 'خلّي اسمك سهل يتوصل له

الدرس 21 من 64 · خلّي وعدك واضح', 'https://careerk.net/marketing/CareerK-21.png'),
  (22, 'اعرف الناس بتختار الصيدليات التانية ليه

الدرس 22 من 64 · خلّي وعدك واضح', 'https://careerk.net/marketing/CareerK-22.png'),
  (23, 'عرّف الناس بخدمة يقدروا يستخدموها

الدرس 23 من 64 · خلّي وعدك واضح', 'https://careerk.net/marketing/CareerK-23.png'),
  (24, 'خلّي الإشارة الأولى شبه الخدمة

الدرس 24 من 64 · خلّي وعدك واضح', 'https://careerk.net/marketing/CareerK-24.png'),
  (25, 'ابدأ الزيارة باستقبال واضح

الدرس 25 من 64 · سهّل تجربة الزيارة', 'https://careerk.net/marketing/CareerK-25.png'),
  (26, 'حافظ على وعدك لما الوردية تتغيّر

الدرس 26 من 64 · سهّل تجربة الزيارة', 'https://careerk.net/marketing/CareerK-26.png'),
  (27, 'خُد دقيقة قبل تسليم طلب التوصيل

الدرس 27 من 64 · سهّل تجربة الزيارة', 'https://careerk.net/marketing/CareerK-27.png'),
  (28, 'اتأكد إن شرحك اتفهم

الدرس 28 من 64 · سهّل تجربة الزيارة', 'https://careerk.net/marketing/CareerK-28.png'),
  (29, 'احمِ خصوصية السؤال

الدرس 29 من 64 · سهّل تجربة الزيارة', 'https://careerk.net/marketing/CareerK-29.png'),
  (30, 'بلّغ عن التأخير بدري

الدرس 30 من 64 · سهّل تجربة الزيارة', 'https://careerk.net/marketing/CareerK-30.png'),
  (31, 'اقفل الشكوى بخطوة واضحة

الدرس 31 من 64 · سهّل تجربة الزيارة', 'https://careerk.net/marketing/CareerK-31.png'),
  (32, 'اعمل خدمة تستاهل إن حد يحكي عنها

الدرس 32 من 64 · سهّل تجربة الزيارة', 'https://careerk.net/marketing/CareerK-32.png'),
  (33, 'فرّق بين التوافر المؤكد والطلب المتوقع

الدرس 33 من 64 · ابني الثقة', 'https://careerk.net/marketing/CareerK-33.png'),
  (34, 'اسأل قبل ما ترشّح صنف من غير روشتة

الدرس 34 من 64 · ابني الثقة', 'https://careerk.net/marketing/CareerK-34.png'),
  (35, 'راجع الاحتياج قبل ما تضيف حاجة للفاتورة

الدرس 35 من 64 · ابني الثقة', 'https://careerk.net/marketing/CareerK-35.png'),
  (36, 'اتكلم في السعر من غير إحراج

الدرس 36 من 64 · ابني الثقة', 'https://careerk.net/marketing/CareerK-36.png'),
  (37, 'اعمل محتوى تثقيفي تقدر تقف وراه

الدرس 37 من 64 · ابني الثقة', 'https://careerk.net/marketing/CareerK-37.png'),
  (38, 'ادي مساحة للقرار الهادي

الدرس 38 من 64 · ابني الثقة', 'https://careerk.net/marketing/CareerK-38.png'),
  (39, 'حافظ على هدوء التعامل وقت الضغط

الدرس 39 من 64 · ابني الثقة', 'https://careerk.net/marketing/CareerK-39.png'),
  (40, 'خلّي الحكاية عن شغلك قابلة للتصديق

الدرس 40 من 64 · ابني الثقة', 'https://careerk.net/marketing/CareerK-40.png'),
  (41, 'خُد إذن قبل ما تتابع على الواتساب

الدرس 41 من 64 · تواصل بإذن', 'https://careerk.net/marketing/CareerK-41.png'),
  (42, 'ابعت المعلومة اللي الشخص مستنيها

الدرس 42 من 64 · تواصل بإذن', 'https://careerk.net/marketing/CareerK-42.png'),
  (43, 'اشرح أسلوب الخدمة في بوست

الدرس 43 من 64 · تواصل بإذن', 'https://careerk.net/marketing/CareerK-43.png'),
  (44, 'خلّي مواعيد الرد ظاهرة

الدرس 44 من 64 · تواصل بإذن', 'https://careerk.net/marketing/CareerK-44.png'),
  (45, 'اتكلم بلغة الشخص

الدرس 45 من 64 · تواصل بإذن', 'https://careerk.net/marketing/CareerK-45.png'),
  (46, 'انشر في الموعد اللي المعلومة فيه مفيدة

الدرس 46 من 64 · تواصل بإذن', 'https://careerk.net/marketing/CareerK-46.png'),
  (47, 'سهّل على الناس مشاركة معلومة الخدمة

الدرس 47 من 64 · تواصل بإذن', 'https://careerk.net/marketing/CareerK-47.png'),
  (48, 'طلّع فكرة المحتوى من الكاونتر

الدرس 48 من 64 · تواصل بإذن', 'https://careerk.net/marketing/CareerK-48.png'),
  (49, 'حط خطوة واحدة واضحة في آخر البوست

الدرس 49 من 64 · سهّل الخطوة الجاية', 'https://careerk.net/marketing/CareerK-49.png'),
  (50, 'اختبر تجربة التوصيل من أول المكالمة لحد الاستلام

الدرس 50 من 64 · سهّل الخطوة الجاية', 'https://careerk.net/marketing/CareerK-50.png'),
  (51, 'خلّي الاستلام أسرع للحاجات المجهّزة

الدرس 51 من 64 · سهّل الخطوة الجاية', 'https://careerk.net/marketing/CareerK-51.png'),
  (52, 'ارجع للأشخاص اللي طلبوا تحديث

الدرس 52 من 64 · سهّل الخطوة الجاية', 'https://careerk.net/marketing/CareerK-52.png'),
  (53, 'استخدم موقف افتراضي يشرح الخدمة

الدرس 53 من 64 · سهّل الخطوة الجاية', 'https://careerk.net/marketing/CareerK-53.png'),
  (54, 'اطلب رأي يساعد في تحسين خطوة

الدرس 54 من 64 · سهّل الخطوة الجاية', 'https://careerk.net/marketing/CareerK-54.png'),
  (55, 'خلّي التوصية تطلع من التجربة

الدرس 55 من 64 · سهّل الخطوة الجاية', 'https://careerk.net/marketing/CareerK-55.png'),
  (56, 'اربط الحضور المحلي بمعلومة عملية

الدرس 56 من 64 · سهّل الخطوة الجاية', 'https://careerk.net/marketing/CareerK-56.png'),
  (57, 'قِس الوعد اللي أعلنته

الدرس 57 من 64 · قِس وحسّن', 'https://careerk.net/marketing/CareerK-57.png'),
  (58, 'اعرف الاستفسارات اللي بتضيع وقت التسليم

الدرس 58 من 64 · قِس وحسّن', 'https://careerk.net/marketing/CareerK-58.png'),
  (59, 'جرّب تغيير واحد في المرة

الدرس 59 من 64 · قِس وحسّن', 'https://careerk.net/marketing/CareerK-59.png'),
  (60, 'اعرف الخدمة بتتكلف إيه على الفريق

الدرس 60 من 64 · قِس وحسّن', 'https://careerk.net/marketing/CareerK-60.png'),
  (61, 'فرّق في القياس بين الانتشار والاستخدام

الدرس 61 من 64 · قِس وحسّن', 'https://careerk.net/marketing/CareerK-61.png'),
  (62, 'استخدم الشكوى المتكررة لاختيار الأولوية

الدرس 62 من 64 · قِس وحسّن', 'https://careerk.net/marketing/CareerK-62.png'),
  (63, 'راجع الشغل مع الفريق بانتظام

الدرس 63 من 64 · قِس وحسّن', 'https://careerk.net/marketing/CareerK-63.png'),
  (64, 'لخّص خطة التسويق في ورقة واحدة

الدرس 64 من 64 · قِس وحسّن', 'https://careerk.net/marketing/CareerK-64.png')
) v(seq, body, image)
where not exists (select 1 from private.marketing_queue);

create or replace function private.post_marketing_lesson()
returns void language plpgsql security definer set search_path = public as $$
declare q record; v_id uuid; v_now timestamp := now() at time zone 'Africa/Cairo';
begin
  if extract(hour from v_now) < 7 then return; end if;
  if exists(select 1 from private.marketing_queue
             where (posted_at at time zone 'Africa/Cairo')::date = v_now::date) then return; end if;
  select * into q from private.marketing_queue where posted_at is null order by seq limit 1 for update skip locked;
  if not found then return; end if;
  insert into public.community_posts (user_id, kind, body, images)
  values (null, 'marketing', q.body, array[q.image]) returning id into v_id;
  update private.marketing_queue set post_id = v_id, posted_at = now() where seq = q.seq;
end $$;
revoke all on function private.post_marketing_lesson() from public, anon, authenticated;

select cron.unschedule(jobid) from cron.job where jobname = 'careerk_marketing_daily';
select cron.schedule('careerk_marketing_daily', '0 * * * *', $cron$select private.post_marketing_lesson()$cron$);

-- notification title for the new kind
create or replace function public.notify_community_post()
returns trigger language plpgsql security definer set search_path = public as $$
declare v_name text; v_title text; v_body text;
begin
  if new.is_hidden then return new; end if;
  v_name := case when new.user_id is null then 'CareerK'
                 else coalesce(public.chat_member_card(new.user_id)->>'name', 'عضو CareerK') end;
  v_title := case new.kind
               when 'tip'       then '💡 معلومة النهارده من CareerK'
               when 'marketing' then '📈 تسويق صيدليتك — درس النهارده'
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

select (select count(*) from private.marketing_queue) as lessons,
       (select schedule from cron.job where jobname = 'careerk_marketing_daily') as cron;
