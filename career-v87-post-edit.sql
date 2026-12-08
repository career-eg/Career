-- CareerK v87 — let the author edit a community post (kind, text, photos, governorate)
grant update (body, kind, images, governorate, is_solved, is_hidden, updated_at) on public.community_posts to authenticated;
select 'done' as status;
