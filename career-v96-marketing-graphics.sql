-- CareerK v96 — «تسويق صيدليتك»: new graphics (1080×1080) and the titles that came with them.
-- Updates every lesson in the queue and the lessons already posted in the community.
update private.marketing_queue m set body = v.body, image = v.image
from (values
  (1, 'ابدأ بالسؤال اللي بيتكرر

الدرس 1 من 64 · افهم أهل المنطقة', 'https://careerk.net/marketing/v2/CareerK-01.png'),
  (2, 'سجّل الدوا اللي الناس سألت عليه وملقتوش

الدرس 2 من 64 · افهم أهل المنطقة', 'https://careerk.net/marketing/v2/CareerK-02.png'),
  (3, 'شوف الصيدلية بعين اللي داخلها لأول مرة

الدرس 3 من 64 · افهم أهل المنطقة', 'https://careerk.net/marketing/v2/CareerK-03.png'),
  (4, 'افهم السؤال اللي ورا طلب المنتج

الدرس 4 من 64 · افهم أهل المنطقة', 'https://careerk.net/marketing/v2/CareerK-04.png'),
  (5, 'اسمع المريض اللي متمسّك بصنف بعينه

الدرس 5 من 64 · افهم أهل المنطقة', 'https://careerk.net/marketing/v2/CareerK-05.png'),
  (6, 'راقب الناس بتستنى فين وليه

الدرس 6 من 64 · افهم أهل المنطقة', 'https://careerk.net/marketing/v2/CareerK-06.png'),
  (7, 'اسأل عن تعديل محدد

الدرس 7 من 64 · افهم أهل المنطقة', 'https://careerk.net/marketing/v2/CareerK-07.png'),
  (8, 'وفّر مشوار على اللي بيدوّر على دوا ناقص

الدرس 8 من 64 · افهم أهل المنطقة', 'https://careerk.net/marketing/v2/CareerK-08.png'),
  (9, 'ابدأ بناس تعرف توصل لهم

الدرس 9 من 64 · اختار مين هتخدم', 'https://careerk.net/marketing/v2/CareerK-09.png'),
  (10, 'ظبّط الشرح على وقت اللي قدامك

الدرس 10 من 64 · اختار مين هتخدم', 'https://careerk.net/marketing/v2/CareerK-10.png'),
  (11, 'سهّل المهمة على اللي بيجيب علاج لحد من أهله

الدرس 11 من 64 · اختار مين هتخدم', 'https://careerk.net/marketing/v2/CareerK-11.png'),
  (12, 'سهّل الزيارة على الكبير في السن

الدرس 12 من 64 · اختار مين هتخدم', 'https://careerk.net/marketing/v2/CareerK-12.png'),
  (13, 'سهّل شرح علاج الطفل وسط الزحمة

الدرس 13 من 64 · اختار مين هتخدم', 'https://careerk.net/marketing/v2/CareerK-13.png'),
  (14, 'اعرف الساعة اللي تفرق مع أهل المنطقة

الدرس 14 من 64 · اختار مين هتخدم', 'https://careerk.net/marketing/v2/CareerK-14.png'),
  (15, 'احترم ميزانية البيت

الدرس 15 من 64 · اختار مين هتخدم', 'https://careerk.net/marketing/v2/CareerK-15.png'),
  (16, 'اختبر خدمة تهم ناس علاج الشهر

الدرس 16 من 64 · اختار مين هتخدم', 'https://careerk.net/marketing/v2/CareerK-16.png'),
  (17, 'اكتب وعد تقدر تنفّذه

الدرس 17 من 64 · خلّي وعدك واضح', 'https://careerk.net/marketing/v2/CareerK-17.png'),
  (18, 'خلّي شرح الروشتة ثابت بين الشفتات

الدرس 18 من 64 · خلّي وعدك واضح', 'https://careerk.net/marketing/v2/CareerK-18.png'),
  (19, 'اشرح فرق السعر على أساس واضح

الدرس 19 من 64 · خلّي وعدك واضح', 'https://careerk.net/marketing/v2/CareerK-19.png'),
  (20, 'خلّي إجابة السؤال قدام الناس

الدرس 20 من 64 · خلّي وعدك واضح', 'https://careerk.net/marketing/v2/CareerK-20.png'),
  (21, 'خلّي الوصول لصيدليتك أسهل

الدرس 21 من 64 · خلّي وعدك واضح', 'https://careerk.net/marketing/v2/CareerK-21.png'),
  (22, 'اعرف الناس بتختار الصيدليات التانية ليه

الدرس 22 من 64 · خلّي وعدك واضح', 'https://careerk.net/marketing/v2/CareerK-22.png'),
  (23, 'عرّف الناس بخدمة يقدروا يستخدموها

الدرس 23 من 64 · خلّي وعدك واضح', 'https://careerk.net/marketing/v2/CareerK-23.png'),
  (24, 'خلّي الكاونتر يساعدك تشرح

الدرس 24 من 64 · خلّي وعدك واضح', 'https://careerk.net/marketing/v2/CareerK-24.png'),
  (25, 'ابدأ الزيارة باستقبال واضح

الدرس 25 من 64 · سهّل تجربة الزيارة', 'https://careerk.net/marketing/v2/CareerK-25.png'),
  (26, 'سلّم المتابعات مع الشفت

الدرس 26 من 64 · سهّل تجربة الزيارة', 'https://careerk.net/marketing/v2/CareerK-26.png'),
  (27, 'خُد دقيقة قبل تسليم طلب التوصيل

الدرس 27 من 64 · سهّل تجربة الزيارة', 'https://careerk.net/marketing/v2/CareerK-27.png'),
  (28, 'اتأكد إن شرحك اتفهم

الدرس 28 من 64 · سهّل تجربة الزيارة', 'https://careerk.net/marketing/v2/CareerK-28.png'),
  (29, 'احمِ خصوصية السؤال

الدرس 29 من 64 · سهّل تجربة الزيارة', 'https://careerk.net/marketing/v2/CareerK-29.png'),
  (30, 'بلّغ عن التأخير بدري

الدرس 30 من 64 · سهّل تجربة الزيارة', 'https://careerk.net/marketing/v2/CareerK-30.png'),
  (31, 'اقفل الشكوى بخطوة واضحة

الدرس 31 من 64 · سهّل تجربة الزيارة', 'https://careerk.net/marketing/v2/CareerK-31.png'),
  (32, 'اعمل خدمة تستاهل إن حد يحكي عنها

الدرس 32 من 64 · سهّل تجربة الزيارة', 'https://careerk.net/marketing/v2/CareerK-32.png'),
  (33, 'قول الصنف موجود ولا لسه بتراجع

الدرس 33 من 64 · ابني الثقة', 'https://careerk.net/marketing/v2/CareerK-33.png'),
  (34, 'اسأل قبل ما ترشّح صنف من غير روشتة

الدرس 34 من 64 · ابني الثقة', 'https://careerk.net/marketing/v2/CareerK-34.png'),
  (35, 'راجع الاحتياج قبل ما تضيف حاجة للفاتورة

الدرس 35 من 64 · ابني الثقة', 'https://careerk.net/marketing/v2/CareerK-35.png'),
  (36, 'اتكلم في السعر من غير إحراج

الدرس 36 من 64 · ابني الثقة', 'https://careerk.net/marketing/v2/CareerK-36.png'),
  (37, 'انشر معلومة تقدر تراجعها

الدرس 37 من 64 · ابني الثقة', 'https://careerk.net/marketing/v2/CareerK-37.png'),
  (38, 'خلّي تفاصيل العرض واضحة

الدرس 38 من 64 · ابني الثقة', 'https://careerk.net/marketing/v2/CareerK-38.png'),
  (39, 'حافظ على هدوء التعامل وقت الضغط

الدرس 39 من 64 · ابني الثقة', 'https://careerk.net/marketing/v2/CareerK-39.png'),
  (40, 'خلّي كلام الصفحة شبه اللي بيحصل في الصيدلية

الدرس 40 من 64 · ابني الثقة', 'https://careerk.net/marketing/v2/CareerK-40.png'),
  (41, 'خُد إذن قبل ما تتابع على الواتساب

الدرس 41 من 64 · تواصل بإذن', 'https://careerk.net/marketing/v2/CareerK-41.png'),
  (42, 'ابعت المعلومة اللي الشخص مستنيها

الدرس 42 من 64 · تواصل بإذن', 'https://careerk.net/marketing/v2/CareerK-42.png'),
  (43, 'اشرح أسلوب الخدمة في بوست

الدرس 43 من 64 · تواصل بإذن', 'https://careerk.net/marketing/v2/CareerK-43.png'),
  (44, 'خلّي مواعيد الرد ظاهرة

الدرس 44 من 64 · تواصل بإذن', 'https://careerk.net/marketing/v2/CareerK-44.png'),
  (45, 'اشرح بالكلام اللي الناس بتستخدمه

الدرس 45 من 64 · تواصل بإذن', 'https://careerk.net/marketing/v2/CareerK-45.png'),
  (46, 'انشر في الموعد اللي المعلومة فيه مفيدة

الدرس 46 من 64 · تواصل بإذن', 'https://careerk.net/marketing/v2/CareerK-46.png'),
  (47, 'سهّل على الناس مشاركة معلومة الخدمة

الدرس 47 من 64 · تواصل بإذن', 'https://careerk.net/marketing/v2/CareerK-47.png'),
  (48, 'طلّع فكرة المحتوى من الكاونتر

الدرس 48 من 64 · تواصل بإذن', 'https://careerk.net/marketing/v2/CareerK-48.png'),
  (49, 'حط خطوة واحدة واضحة في آخر البوست

الدرس 49 من 64 · سهّل الخطوة الجاية', 'https://careerk.net/marketing/v2/CareerK-49.png'),
  (50, 'اختبر تجربة التوصيل من أول المكالمة لحد الاستلام

الدرس 50 من 64 · سهّل الخطوة الجاية', 'https://careerk.net/marketing/v2/CareerK-50.png'),
  (51, 'خلّي الاستلام أسرع للحاجات المجهّزة

الدرس 51 من 64 · سهّل الخطوة الجاية', 'https://careerk.net/marketing/v2/CareerK-51.png'),
  (52, 'ارجع للي طلب منك تبلّغه

الدرس 52 من 64 · سهّل الخطوة الجاية', 'https://careerk.net/marketing/v2/CareerK-52.png'),
  (53, 'اشرح الخدمة بمثال من المنطقة

الدرس 53 من 64 · سهّل الخطوة الجاية', 'https://careerk.net/marketing/v2/CareerK-53.png'),
  (54, 'اطلب رأي يساعد في تحسين خطوة

الدرس 54 من 64 · سهّل الخطوة الجاية', 'https://careerk.net/marketing/v2/CareerK-54.png'),
  (55, 'خلّي التوصية تطلع من التجربة

الدرس 55 من 64 · سهّل الخطوة الجاية', 'https://careerk.net/marketing/v2/CareerK-55.png'),
  (56, 'شارك معلومة تفيد أهل المنطقة

الدرس 56 من 64 · سهّل الخطوة الجاية', 'https://careerk.net/marketing/v2/CareerK-56.png'),
  (57, 'قِس الوعد اللي أعلنته

الدرس 57 من 64 · قِس وحسّن', 'https://careerk.net/marketing/v2/CareerK-57.png'),
  (58, 'اعرف مين هيتابع لما الشفت يتغيّر

الدرس 58 من 64 · قِس وحسّن', 'https://careerk.net/marketing/v2/CareerK-58.png'),
  (59, 'جرّب تغيير واحد في المرة

الدرس 59 من 64 · قِس وحسّن', 'https://careerk.net/marketing/v2/CareerK-59.png'),
  (60, 'اعرف الخدمة بتتكلف إيه على الفريق

الدرس 60 من 64 · قِس وحسّن', 'https://careerk.net/marketing/v2/CareerK-60.png'),
  (61, 'قِس كام حد استخدم الخدمة

الدرس 61 من 64 · قِس وحسّن', 'https://careerk.net/marketing/v2/CareerK-61.png'),
  (62, 'ابدأ بالشكوى اللي بتتكرر

الدرس 62 من 64 · قِس وحسّن', 'https://careerk.net/marketing/v2/CareerK-62.png'),
  (63, 'راجع الشغل مع الفريق بانتظام

الدرس 63 من 64 · قِس وحسّن', 'https://careerk.net/marketing/v2/CareerK-63.png'),
  (64, 'لخّص خطة التسويق في ورقة واحدة

الدرس 64 من 64 · قِس وحسّن', 'https://careerk.net/marketing/v2/CareerK-64.png')
) v(seq, body, image)
where m.seq = v.seq;

update public.community_posts p set body = m.body, images = array[m.image]
from private.marketing_queue m
where m.post_id = p.id;

select count(*) filter (where image like '%/v2/%') as updated, count(post_id) as posted from private.marketing_queue;
