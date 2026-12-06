-- =============================================================
-- CareerK v78 — public "CareerK team" badge
--   Members can see who is the admin (managers table) and who is a helper
--   (pharmacists.is_helper), so a message from the team is recognisable.
--   Only the role is exposed — never the helper's permissions.
-- Safe to run more than once.
-- =============================================================
create or replace function public.careerk_team_role(p_uid uuid)
returns text language sql stable security definer set search_path = public as $$
  select case
    when exists(select 1 from public.managers where user_id = p_uid and is_active = true) then 'admin'
    when exists(select 1 from public.pharmacists where user_id = p_uid and is_helper = true) then 'helper'
    else null end;
$$;

create or replace function public.careerk_team()
returns table (user_id uuid, role text)
language sql stable security definer set search_path = public as $$
  select m.user_id, 'admin'::text from public.managers m where m.is_active = true and m.user_id is not null
  union
  select p.user_id, 'helper'::text from public.pharmacists p
   where p.is_helper = true and p.user_id is not null
     and not exists(select 1 from public.managers m where m.user_id = p.user_id and m.is_active = true);
$$;
grant execute on function public.careerk_team_role(uuid) to anon, authenticated;
grant execute on function public.careerk_team() to anon, authenticated;

-- Chat name card now carries the team role too.
create or replace function public.chat_member_card(p_uid uuid)
returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(
    (select jsonb_build_object('name', full_name, 'avatar', avatar_url, 'role', 'pharmacist', 'verified', is_verified, 'profile_id', id)
       from public.pharmacists where user_id = p_uid limit 1),
    (select jsonb_build_object('name', name, 'avatar', avatar_url, 'role', 'pharmacy', 'verified', true, 'profile_id', id)
       from public.pharmacies where user_id = p_uid limit 1),
    jsonb_build_object('name', 'عضو CareerK', 'avatar', null, 'role', null, 'verified', false, 'profile_id', null)
  ) || jsonb_build_object('team', public.careerk_team_role(p_uid));
$$;
grant execute on function public.chat_member_card(uuid) to authenticated;
