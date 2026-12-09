-- =============================================================
-- CareerK v90 — "معلومة اليوم" becomes a daily community post by CareerK
--   * Every day at 08:00 Cairo the database reads https://careerk.net/tips.json,
--     picks today's tip (same rule as the site), applies the admin's edits/hiding
--     (tip_overrides) and posts it in the community as the "CareerK team" account.
--   * One post per day (tip_date is unique). Members can like / comment like any post.
-- Needs the pg_cron and pg_net extensions (both available on Supabase).
-- Safe to run more than once.
-- =============================================================
create extension if not exists pg_net;
create extension if not exists pg_cron;

alter table public.community_posts add column if not exists tip_date date;
create unique index if not exists uq_cp_tip_date on public.community_posts (tip_date) where tip_date is not null;
alter table public.community_posts drop constraint if exists community_posts_kind_check;
alter table public.community_posts add constraint community_posts_kind_check
  check (kind in ('question','shortage','diary','tip'));

-- Who posts the tips: the "CareerK team" pharmacist account
insert into private.app_config (key, value)
select 'tips_author_user_id', p.user_id::text
  from public.pharmacists p where p.full_name = 'CareerK team' and p.user_id is not null
 order by p.created_at limit 1
on conflict (key) do update set value = excluded.value;

create table if not exists private.tip_fetch (
  id          bigserial primary key,
  request_id  bigint not null,
  for_date    date not null,
  created_at  timestamptz not null default now()
);

-- Step 1: ask for tips.json (pg_net is async — the answer lands in net._http_response)
create or replace function private.tip_fetch_start()
returns bigint language plpgsql security definer set search_path = public, extensions as $$
declare v_id bigint; v_day date := (now() at time zone 'Africa/Cairo')::date;
begin
  v_id := net.http_get(url := 'https://careerk.net/tips.json?d=' || to_char(v_day, 'YYYYMMDD'),
                       timeout_milliseconds := 20000);
  insert into private.tip_fetch (request_id, for_date) values (v_id, v_day);
  delete from private.tip_fetch where created_at < now() - interval '7 days';
  return v_id;
end $$;

-- Step 2: read the answer and post today's tip (once)
create or replace function private.post_daily_tip()
returns text language plpgsql security definer set search_path = public, extensions as $$
declare
  v_day date := (now() at time zone 'Africa/Cairo')::date;
  v_req bigint; v_body text; v_list jsonb; v_tip jsonb; v_first date; v_n int; v_len int;
  o record; v_author uuid; v_text text; v_src text;
begin
  if exists (select 1 from public.community_posts where tip_date = v_day) then return 'already_posted'; end if;
  select nullif(value, '')::uuid into v_author from private.app_config where key = 'tips_author_user_id';
  if v_author is null then return 'no_author'; end if;

  select request_id into v_req from private.tip_fetch where for_date = v_day order by id desc limit 1;
  if v_req is null then return 'not_fetched'; end if;
  select content into v_body from net._http_response where id = v_req and status_code = 200;
  if v_body is null then return 'no_response'; end if;
  v_list := v_body::jsonb;
  v_len := jsonb_array_length(v_list);
  if v_len = 0 then return 'empty'; end if;

  select e into v_tip from jsonb_array_elements(v_list) e where e->>'date' = v_day::text limit 1;
  if v_tip is null then
    v_first := (v_list->0->>'date')::date;
    v_n := greatest(0, v_day - v_first);
    v_tip := v_list->(v_n % v_len);
  end if;

  -- admin edits / hiding from admin.careerk.net
  begin
    select * into o from public.tip_overrides where tip_date = v_day;
    if found then
      if coalesce(o.is_hidden, false) then return 'hidden_by_admin'; end if;
      v_tip := v_tip || jsonb_strip_nulls(jsonb_build_object('title', nullif(o.title,''), 'body', nullif(o.body,''),
                 'source', nullif(o.source,''), 'url', nullif(o.url,'')));
    end if;
  exception when others then null; end;

  if coalesce(v_tip->>'title', '') = '' then return 'no_tip'; end if;
  v_src := nullif(trim(coalesce(v_tip->>'source', '') || ' ' || coalesce(v_tip->>'url', '')), '');
  v_text := '**💡 معلومة اليوم: ' || (v_tip->>'title') || '**' || E'\n\n' || coalesce(v_tip->>'body', '')
            || case when v_src is not null then E'\n\n📚 المصدر: ' || v_src else '' end
            || E'\n\nللتوعية، والقرار النهائي للطبيب المعالج.';
  insert into public.community_posts (user_id, kind, body, tip_date)
  values (v_author, 'tip', left(v_text, 3000), v_day)
  on conflict do nothing;
  return 'posted';
end $$;

-- Schedule (UTC): 05:55 fetch, 06:00 post  →  07:55 / 08:00 Cairo
select cron.unschedule(jobid) from cron.job where jobname in ('careerk_tip_fetch', 'careerk_tip_post');
select cron.schedule('careerk_tip_fetch', '55 5 * * *', $$select private.tip_fetch_start()$$);
select cron.schedule('careerk_tip_post',  '0 6 * * *',  $$select private.post_daily_tip()$$);
-- second chance an hour later in case the first fetch failed
select cron.unschedule(jobid) from cron.job where jobname in ('careerk_tip_fetch2', 'careerk_tip_post2');
select cron.schedule('careerk_tip_fetch2', '55 6 * * *', $$select private.tip_fetch_start()$$);
select cron.schedule('careerk_tip_post2',  '0 7 * * *',  $$select private.post_daily_tip()$$);

-- Kick off today's fetch now (run private.post_daily_tip() a few seconds later)
select private.tip_fetch_start() as request_id,
       (select value from private.app_config where key = 'tips_author_user_id') as author;
