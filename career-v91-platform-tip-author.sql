-- =============================================================
-- CareerK v91 — the daily tip is posted by the platform itself ("CareerK"),
-- not by any member's account. Platform posts have user_id = null.
-- Safe to run more than once.
-- =============================================================

alter table public.community_posts alter column user_id drop not null;
alter table public.community_posts drop constraint if exists community_posts_author_check;
alter table public.community_posts add constraint community_posts_author_check
  check (user_id is not null or kind = 'tip');

-- existing tip posts → platform
update public.community_posts set user_id = null where kind = 'tip';
delete from private.app_config where key = 'tips_author_user_id';

-- Platform name card
create or replace function public.platform_card()
returns jsonb language sql immutable as $$
  select jsonb_build_object('name', 'CareerK', 'avatar', 'https://careerk.net/icon-512.png',
                            'verified', true, 'role', 'platform');
$$;

-- Feed: platform card for platform posts
create or replace function public.community_feed(p_kind text default null, p_before timestamptz default null, p_limit int default 20, p_id uuid default null)
returns table (id uuid, user_id uuid, kind text, body text, images text[], governorate text,
               is_solved boolean, is_hidden boolean, created_at timestamptz, author jsonb,
               likes int, comments int, liked boolean)
language sql stable security definer set search_path = public as $$
  select p.id, p.user_id, p.kind, p.body, p.images, p.governorate, p.is_solved, p.is_hidden, p.created_at,
         case when p.user_id is null then public.platform_card() else public.chat_member_card(p.user_id) end,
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

-- Likes: a platform post has no owner to notify, but can still be liked
create or replace function public.community_like(p_post uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_owner uuid; v_liked boolean; v_n int; v_name text; v_body text; v_exists boolean;
begin
  if v_uid is null then return jsonb_build_object('ok', false, 'error', 'not_signed_in'); end if;
  if not public.chat_is_trusted(v_uid) then return jsonb_build_object('ok', false, 'error', 'not_verified'); end if;
  select true, user_id, body into v_exists, v_owner, v_body from public.community_posts where id = p_post and is_hidden = false;
  if not coalesce(v_exists, false) then return jsonb_build_object('ok', false, 'error', 'no_post'); end if;
  if exists(select 1 from public.community_likes where post_id = p_post and user_id = v_uid) then
    delete from public.community_likes where post_id = p_post and user_id = v_uid; v_liked := false;
  else
    insert into public.community_likes(post_id, user_id) values (p_post, v_uid); v_liked := true;
    if v_owner is not null and v_owner <> v_uid and not exists(select 1 from public.user_blocks where blocker_id = v_owner and blocked_id = v_uid) then
      begin
        v_name := coalesce(public.chat_member_card(v_uid)->>'name', 'عضو CareerK');
        delete from public.notifications where user_id = v_owner and ref_key = 'like:post:' || p_post and read_at is null;
        insert into public.notifications (user_id, title, body, kind, link, ref_key)
        values (v_owner, '👍 ' || v_name || ' عجبه بوستك', left(v_body, 140), 'comment', 'post:' || p_post, 'like:post:' || p_post);
      exception when others then null; end;
    end if;
  end if;
  select count(*)::int into v_n from public.community_likes where post_id = p_post;
  return jsonb_build_object('ok', true, 'liked', v_liked, 'likes', v_n);
end $$;

-- Comments: allowed on platform posts too (no owner)
create or replace function public.trg_lc_before()
returns trigger language plpgsql security definer set search_path = public as $$
declare v_owner uuid; p record;
begin
  v_owner := public.listing_owner(new.target_type, new.target_id);
  if v_owner is null and not (new.target_type = 'post'
       and exists(select 1 from public.community_posts where id = new.target_id and is_hidden = false)) then
    raise exception 'comment_no_listing';
  end if;
  if v_owner is not null and exists(select 1 from public.user_blocks where blocker_id = v_owner and blocked_id = new.user_id) then
    raise exception 'comment_blocked';
  end if;
  if (select count(*) from public.listing_comments
       where user_id = new.user_id and created_at > now() - interval '1 hour') >= 20 then
    raise exception 'comment_rate_limit';
  end if;
  if new.parent_id is not null then
    select id, parent_id, target_type, target_id into p from public.listing_comments where id = new.parent_id;
    if not found or p.target_type <> new.target_type or p.target_id <> new.target_id then
      new.parent_id := null;
    elsif p.parent_id is not null then
      new.parent_id := p.parent_id;
    end if;
  end if;
  new.body := btrim(new.body);
  return new;
end $$;

-- Daily tip job: post as the platform
create or replace function private.post_daily_tip()
returns text language plpgsql security definer set search_path = public, extensions as $$
declare
  v_day date := (now() at time zone 'Africa/Cairo')::date;
  v_req bigint; v_body text; v_list jsonb; v_tip jsonb; v_first date; v_n int; v_len int;
  o record; v_text text; v_src text;
begin
  if exists (select 1 from public.community_posts where tip_date = v_day) then return 'already_posted'; end if;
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
  values (null, 'tip', left(v_text, 3000), v_day)
  on conflict do nothing;
  return 'posted';
end $$;

select 'done' as status, (select count(*) from public.community_posts where kind = 'tip' and user_id is null) as platform_tips;
