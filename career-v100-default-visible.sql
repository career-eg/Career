-- CareerK v100 — new pharmacists are visible in the pharmacists list by default.
-- The list only shows pharmacists with at least one availability switched on.
-- Signup never asked, so everyone started hidden. Now: looking_for_work defaults to true,
-- and existing pharmacists with every availability off are switched to "looking for work".
-- They can still turn it off from their profile. Safe to re-run.
alter table public.pharmacists alter column looking_for_work set default true;

update public.pharmacists set looking_for_work = true
where not coalesce(looking_for_work,false)
  and not coalesce(available_manager_registration,false)
  and not coalesce(available_owner_registration,false)
  and not coalesce(available_for_training,false);

select count(*) total,
       count(*) filter (where looking_for_work) looking_for_work
from public.pharmacists;
