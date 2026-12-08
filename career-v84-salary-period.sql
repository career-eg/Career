-- CareerK v84 — job pay type: monthly salary / hourly / daily / per shift
-- Null = old ad (the site guesses: small numbers = per hour). Safe to run more than once.
alter table public.jobs add column if not exists salary_period text;
alter table public.jobs drop constraint if exists jobs_salary_period_check;
alter table public.jobs add constraint jobs_salary_period_check
  check (salary_period is null or salary_period in ('month','hour','day','shift'));
select 'done' as status, count(*) filter (where salary_period is null) as old_ads from public.jobs;
