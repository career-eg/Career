-- CareerK v102 — Verification cards (ID / syndicate cards) are private.
-- 1) Nobody can list the files of the public photos bucket any more (profile photos, sale and
--    post photos still open by their link as before).
-- 2) New verification cards go to a private bucket "career-private": only the owner and the
--    admin team (admins + helpers with member tasks) can open them, through 1-hour signed links.
-- 3) Old cards are moved there from the admin panel (ckMoveCards) — the admin team may read the
--    old files, write to the private bucket and delete the old copies.
-- ROLLBACK:
--   create policy career_avatars_public_read on storage.objects for select to public using (bucket_id = 'career-avatars');
-- Safe to re-run.

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('career-private', 'career-private', false, 5242880, array['image/jpeg','image/png','image/webp'])
on conflict (id) do update set public = false;

drop policy if exists career_avatars_public_read on storage.objects;
drop policy if exists career_avatars_owner_read on storage.objects;
create policy career_avatars_owner_read on storage.objects for select to authenticated
  using (bucket_id = 'career-avatars' and (name like auth.uid()::text || '/%' or public.ck_staff_can_see_members()));

drop policy if exists career_avatars_staff_delete on storage.objects;
create policy career_avatars_staff_delete on storage.objects for delete to authenticated
  using (bucket_id = 'career-avatars' and name like '%/verification-card%' and public.ck_staff_can_see_members());

drop policy if exists career_private_insert on storage.objects;
create policy career_private_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'career-private' and (name like auth.uid()::text || '/%' or public.ck_staff_can_see_members()));

drop policy if exists career_private_read on storage.objects;
create policy career_private_read on storage.objects for select to authenticated
  using (bucket_id = 'career-private' and (name like auth.uid()::text || '/%' or public.ck_staff_can_see_members()));

drop policy if exists career_private_delete on storage.objects;
create policy career_private_delete on storage.objects for delete to authenticated
  using (bucket_id = 'career-private' and (name like auth.uid()::text || '/%' or public.ck_staff_can_see_members()));

-- Admin team: point a member's card at its new private copy.
create or replace function public.admin_set_card_url(p_kind text, p_id uuid, p_url text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.ck_staff_can_see_members() then raise exception 'not allowed'; end if;
  if p_url not like 'ckpriv://career-private/%' then raise exception 'bad url'; end if;
  if p_kind = 'pharmacist' then
    update public.pharmacists set verification_card_url = p_url where id = p_id;
  end if;
end $$;
revoke all on function public.admin_set_card_url(text, uuid, text) from public, anon;
grant execute on function public.admin_set_card_url(text, uuid, text) to authenticated;
