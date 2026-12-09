-- =============================================================
-- CareerK v88 — admin sees everything
--   * admin_overview(): one call with every number on the platform
--   * admin_activity(): latest events from every section, newest first
--   * admin_user_blocks(): who blocked whom (with names)
-- Admin only (is_real_admin). Safe to run more than once.
-- =============================================================

create or replace function public.admin_overview()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare r jsonb := '{}'::jsonb; v bigint;
begin
  if not public.is_real_admin() then raise exception 'not_admin'; end if;
  r := jsonb_build_object(
    'pharmacists',        (select count(*) from public.pharmacists),
    'pharmacists_verified',(select count(*) from public.pharmacists where is_verified),
    'pharmacists_pending',(select count(*) from public.pharmacists where verification_status = 'pending' and not coalesce(is_verified,false)),
    'pharmacists_7d',     (select count(*) from public.pharmacists where created_at > now() - interval '7 days'),
    'pharmacies',         (select count(*) from public.pharmacies),
    'pharmacies_7d',      (select count(*) from public.pharmacies where created_at > now() - interval '7 days'),
    'jobs',               (select count(*) from public.jobs),
    'jobs_active',        (select count(*) from public.jobs where is_active),
    'jobs_7d',            (select count(*) from public.jobs where created_at > now() - interval '7 days'),
    'sales',              (select count(*) from public.pharmacy_sales),
    'posts',              (select count(*) from public.community_posts),
    'posts_7d',           (select count(*) from public.community_posts where created_at > now() - interval '7 days'),
    'comments',           (select count(*) from public.listing_comments),
    'comments_7d',        (select count(*) from public.listing_comments where created_at > now() - interval '7 days'),
    'reports_open',       (select count(*) from public.content_reports where status = 'open'),
    'blocks',             (select count(*) from public.user_blocks)
  );
  begin select count(*) into v from public.chat_messages where created_at > now() - interval '24 hours'; r := r || jsonb_build_object('chat_24h', v);
        select count(*) into v from public.chat_messages; r := r || jsonb_build_object('chat_total', v); exception when others then null; end;
  begin select count(distinct user_id) into v from public.push_subscriptions; r := r || jsonb_build_object('push_users', v); exception when others then null; end;
  begin select count(*) into v from public.recovery_emails where verified; r := r || jsonb_build_object('recovery_emails', v); exception when others then null; end;
  begin select count(*) into v from public.relief_shifts where status = 'open'; r := r || jsonb_build_object('relief_open', v); exception when others then null; end;
  begin select count(*) into v from public.medicine_swaps; r := r || jsonb_build_object('swaps', v); exception when others then null; end;
  begin select count(*) into v from auth.users where last_sign_in_at > now() - interval '24 hours'; r := r || jsonb_build_object('active_24h', v);
        select count(*) into v from auth.users where last_sign_in_at > now() - interval '7 days'; r := r || jsonb_build_object('active_7d', v); exception when others then null; end;
  return r;
end $$;
revoke all on function public.admin_overview() from public, anon;
grant execute on function public.admin_overview() to authenticated;

create or replace function public.admin_activity(p_limit int default 80)
returns table (kind text, title text, sub text, at timestamptz, link text)
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_real_admin() then raise exception 'not_admin'; end if;
  return query
  select * from (
    select 'pharmacist'::text, '💊 صيدلي جديد: ' || coalesce(p.full_name,''), coalesce(p.governorate,'') || case when p.verification_card_url is not null then ' · رفع إثبات' else '' end, p.created_at, 'pharmacist:' || p.id
      from public.pharmacists p order by p.created_at desc limit 25) a
  union all select * from (
    select 'pharmacy', '🏥 صيدلية جديدة: ' || coalesce(ph.name,''), coalesce(ph.governorate,''), ph.created_at, 'pharmacy:' || ph.id
      from public.pharmacies ph order by ph.created_at desc limit 15) b
  union all select * from (
    select 'job', '💼 وظيفة: ' || coalesce(j.title,''), coalesce(j.governorate,''), j.created_at, 'job:' || j.id
      from public.jobs j order by j.created_at desc limit 20) c
  union all select * from (
    select 'sale', '🏪 إعلان بيع/إيجار: ' || coalesce(s.title,''), coalesce(s.governorate,''), s.created_at, 'sale:' || s.id
      from public.pharmacy_sales s order by s.created_at desc limit 15) d
  union all select * from (
    select 'post', '👥 بوست في المجتمع', left(cp.body, 90), cp.created_at, 'post:' || cp.id
      from public.community_posts cp order by cp.created_at desc limit 20) e
  union all select * from (
    select 'comment', '🗨️ تعليق من ' || coalesce(public.chat_member_card(lc.user_id)->>'name','عضو'), left(lc.body, 90), lc.created_at, lc.target_type || ':' || lc.target_id
      from public.listing_comments lc order by lc.created_at desc limit 20) f
  union all select * from (
    select 'report', '🚩 بلاغ جديد (' || cr.target_type || ')', coalesce(left(cr.details, 90), cr.reason), cr.created_at, 'reports'
      from public.content_reports cr order by cr.created_at desc limit 15) g
  order by 4 desc
  limit least(greatest(coalesce(p_limit, 80), 1), 200);
end $$;
revoke all on function public.admin_activity(int) from public, anon;
grant execute on function public.admin_activity(int) to authenticated;

create or replace function public.admin_user_blocks()
returns table (blocker uuid, blocked uuid, blocker_name text, blocked_name text, created_at timestamptz)
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_real_admin() then raise exception 'not_admin'; end if;
  return query
  select b.blocker_id, b.blocked_id,
         coalesce(public.chat_member_card(b.blocker_id)->>'name','عضو'),
         coalesce(public.chat_member_card(b.blocked_id)->>'name','عضو'),
         b.created_at
    from public.user_blocks b order by b.created_at desc limit 300;
end $$;
revoke all on function public.admin_user_blocks() from public, anon;
grant execute on function public.admin_user_blocks() to authenticated;

select 'done' as status, public.is_real_admin() as runner_is_admin;
