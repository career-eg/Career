-- =============================================================
-- CareerK v89 — two new helper tasks
--   * 'community' : hide / delete community posts and any comment (+ see hidden ones)
--   * 'reports'   : see all reports, close them, see who blocked whom
-- Helper actions are written to helper_activity like the other tasks.
-- Safe to run more than once.
-- =============================================================

-- Community posts
drop policy if exists cp_select_auth on public.community_posts;
drop policy if exists cp_update      on public.community_posts;
drop policy if exists cp_delete      on public.community_posts;
create policy cp_select_auth on public.community_posts for select to authenticated
  using (is_hidden = false or user_id = auth.uid() or public.is_real_admin() or public.helper_can('community'));
create policy cp_update on public.community_posts for update to authenticated
  using (user_id = auth.uid() or public.is_real_admin() or public.helper_can('community'))
  with check (user_id = auth.uid() or public.is_real_admin() or public.helper_can('community'));
create policy cp_delete on public.community_posts for delete to authenticated
  using (user_id = auth.uid() or public.is_real_admin() or public.helper_can('community'));

create or replace function public.trg_cp_before()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'INSERT' then
    if (select count(*) from public.community_posts
         where user_id = new.user_id and created_at > now() - interval '1 hour') >= 10 then
      raise exception 'post_rate_limit';
    end if;
    new.body := btrim(new.body);
    new.is_hidden := false; new.is_solved := false;
  else
    if new.is_hidden is distinct from old.is_hidden
       and not (public.is_real_admin() or public.helper_can('community')) then
      new.is_hidden := old.is_hidden;
    end if;
    new.updated_at := now();
  end if;
  return new;
end $$;

create or replace function public.community_admin_hide(p_post uuid, p_hidden boolean)
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  if not (public.is_real_admin() or public.helper_can('community')) then return jsonb_build_object('ok', false); end if;
  update public.community_posts set is_hidden = p_hidden where id = p_post;
  perform public.log_helper(case when p_hidden then 'hide_post' else 'show_post' end, 'community_posts', p_post::text, null);
  return jsonb_build_object('ok', true);
end $$;

-- Feed: helpers with 'community' also see hidden posts
create or replace function public.community_feed(p_kind text default null, p_before timestamptz default null, p_limit int default 20, p_id uuid default null)
returns table (id uuid, user_id uuid, kind text, body text, images text[], governorate text,
               is_solved boolean, is_hidden boolean, created_at timestamptz, author jsonb,
               likes int, comments int, liked boolean)
language sql stable security definer set search_path = public as $$
  select p.id, p.user_id, p.kind, p.body, p.images, p.governorate, p.is_solved, p.is_hidden, p.created_at,
         public.chat_member_card(p.user_id),
         (select count(*)::int from public.community_likes l where l.post_id = p.id),
         (select count(*)::int from public.listing_comments c where c.target_type = 'post' and c.target_id = p.id and c.is_hidden = false),
         exists(select 1 from public.community_likes l where l.post_id = p.id and l.user_id = auth.uid())
    from public.community_posts p
   where (p.is_hidden = false or p.user_id = auth.uid() or public.is_real_admin() or public.helper_can('community'))
     and (p_id is null or p.id = p_id)
     and (p_kind is null or p.kind = p_kind)
     and (p_before is null or p.created_at < p_before)
   order by p.created_at desc
   limit least(greatest(coalesce(p_limit, 20), 1), 50);
$$;

-- Comments (jobs, sales, posts)
drop policy if exists lc_select_auth  on public.listing_comments;
drop policy if exists lc_delete       on public.listing_comments;
drop policy if exists lc_admin_update on public.listing_comments;
create policy lc_select_auth on public.listing_comments for select to authenticated
  using (is_hidden = false or user_id = auth.uid() or public.is_real_admin() or public.helper_can('community'));
create policy lc_delete on public.listing_comments for delete to authenticated
  using (user_id = auth.uid() or public.is_real_admin() or public.helper_can('community'));
create policy lc_admin_update on public.listing_comments for update to authenticated
  using (public.is_real_admin() or public.helper_can('community'))
  with check (public.is_real_admin() or public.helper_can('community'));

-- Reports
drop policy if exists reports_admin_select on public.content_reports;
drop policy if exists reports_admin_update on public.content_reports;
create policy reports_admin_select on public.content_reports for select to authenticated
  using (public.is_real_admin() or public.helper_can('reports'));
create policy reports_admin_update on public.content_reports for update to authenticated
  using (public.is_real_admin() or public.helper_can('reports'))
  with check (public.is_real_admin() or public.helper_can('reports'));

create or replace function public.admin_user_blocks()
returns table (blocker uuid, blocked uuid, blocker_name text, blocked_name text, created_at timestamptz)
language plpgsql stable security definer set search_path = public as $$
begin
  if not (public.is_real_admin() or public.helper_can('reports')) then raise exception 'not_admin'; end if;
  return query
  select b.blocker_id, b.blocked_id,
         coalesce(public.chat_member_card(b.blocker_id)->>'name','عضو'),
         coalesce(public.chat_member_card(b.blocked_id)->>'name','عضو'),
         b.created_at
    from public.user_blocks b order by b.created_at desc limit 300;
end $$;

-- Log helper changes on these tables
drop trigger if exists log_helper_cp on public.community_posts;
create trigger log_helper_cp after update or delete on public.community_posts
  for each row execute function public.trg_log_helper_change();
drop trigger if exists log_helper_lc on public.listing_comments;
create trigger log_helper_lc after update or delete on public.listing_comments
  for each row execute function public.trg_log_helper_change();
drop trigger if exists log_helper_cr on public.content_reports;
create trigger log_helper_cr after update on public.content_reports
  for each row execute function public.trg_log_helper_change();

select 'done' as status;
