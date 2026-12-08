-- =============================================================
-- CareerK v86 — comments: reply to a specific comment + like a comment
--   * listing_comments.parent_id (one level: a reply to a reply hangs on the same root)
--   * comment_likes + comment_like() toggle; author gets one bell per comment
--   * The replied-to member gets "ردّ على تعليقك"
-- Safe to run more than once.
-- =============================================================

alter table public.listing_comments add column if not exists parent_id uuid references public.listing_comments(id) on delete cascade;
create index if not exists idx_lc_parent on public.listing_comments (parent_id);

create table if not exists public.comment_likes (
  comment_id uuid not null references public.listing_comments(id) on delete cascade,
  user_id    uuid not null default auth.uid() references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (comment_id, user_id)
);
alter table public.comment_likes enable row level security;
drop policy if exists cml_select on public.comment_likes;
create policy cml_select on public.comment_likes for select to authenticated using (user_id = auth.uid());
grant select on public.comment_likes to authenticated;

-- Before insert: same checks as before + keep replies one level deep and on the same listing
create or replace function public.trg_lc_before()
returns trigger language plpgsql security definer set search_path = public as $$
declare v_owner uuid; p record;
begin
  v_owner := public.listing_owner(new.target_type, new.target_id);
  if v_owner is null then raise exception 'comment_no_listing'; end if;
  if exists(select 1 from public.user_blocks where blocker_id = v_owner and blocked_id = new.user_id) then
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

-- Read: comments + parent + likes
drop function if exists public.listing_comments_for(text, uuid);
create function public.listing_comments_for(p_type text, p_id uuid)
returns table (id uuid, user_id uuid, body text, created_at timestamptz, is_hidden boolean, author jsonb,
               parent_id uuid, likes int, liked boolean)
language sql stable security definer set search_path = public as $$
  select c.id, c.user_id, c.body, c.created_at, c.is_hidden, public.chat_member_card(c.user_id), c.parent_id,
         (select count(*)::int from public.comment_likes l where l.comment_id = c.id),
         exists(select 1 from public.comment_likes l where l.comment_id = c.id and l.user_id = auth.uid())
    from public.listing_comments c
   where c.target_type = p_type and c.target_id = p_id
     and (c.is_hidden = false or c.user_id = auth.uid())
   order by c.created_at asc
   limit 300;
$$;
grant execute on function public.listing_comments_for(text, uuid) to anon, authenticated;

-- Like / unlike a comment
create or replace function public.comment_like(p_comment uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); c record; v_liked boolean; v_n int; v_name text;
begin
  if v_uid is null then return jsonb_build_object('ok', false, 'error', 'not_signed_in'); end if;
  if not public.chat_is_trusted(v_uid) then return jsonb_build_object('ok', false, 'error', 'not_verified'); end if;
  select id, user_id, body, target_type, target_id into c from public.listing_comments where id = p_comment and is_hidden = false;
  if not found then return jsonb_build_object('ok', false, 'error', 'no_comment'); end if;
  if exists(select 1 from public.comment_likes where comment_id = p_comment and user_id = v_uid) then
    delete from public.comment_likes where comment_id = p_comment and user_id = v_uid; v_liked := false;
  else
    insert into public.comment_likes(comment_id, user_id) values (p_comment, v_uid); v_liked := true;
    if c.user_id <> v_uid and not exists(select 1 from public.user_blocks where blocker_id = c.user_id and blocked_id = v_uid) then
      begin
        v_name := coalesce(public.chat_member_card(v_uid)->>'name', 'عضو CareerK');
        delete from public.notifications where user_id = c.user_id and ref_key = 'like:comment:' || p_comment and read_at is null;
        insert into public.notifications (user_id, title, body, kind, link, ref_key)
        values (c.user_id, '👍 ' || v_name || ' عجبه تعليقك', left(c.body, 140), 'comment',
                c.target_type || ':' || c.target_id, 'like:comment:' || p_comment);
      exception when others then null; end;
    end if;
  end if;
  select count(*)::int into v_n from public.comment_likes where comment_id = p_comment;
  return jsonb_build_object('ok', true, 'liked', v_liked, 'likes', v_n);
end $$;
grant execute on function public.comment_like(uuid) to authenticated;

-- Notify: the replied-to member gets "ردّ على تعليقك"
create or replace function public.trg_lc_notify()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v_owner uuid := public.listing_owner(new.target_type, new.target_id);
  v_name  text := coalesce(public.chat_member_card(new.user_id)->>'name', 'عضو CareerK');
  v_title text;
  v_link  text := new.target_type || ':' || new.target_id::text;
  v_ref   text := 'comment:' || new.target_type || ':' || new.target_id::text;
  v_what  text := case when new.target_type = 'post' then 'بوست' else 'إعلان' end;
  v_parent_author uuid;
  r record;
begin
  if new.parent_id is not null then
    select user_id into v_parent_author from public.listing_comments where id = new.parent_id;
  end if;
  if new.target_type = 'job' then select title into v_title from public.jobs where id = new.target_id;
  elsif new.target_type = 'sale' then select title into v_title from public.pharmacy_sales where id = new.target_id;
  else select left(body, 60) into v_title from public.community_posts where id = new.target_id; end if;
  for r in
    select distinct u as uid from (
      select v_owner as u
      union all select v_parent_author
      union all
      select c.user_id from public.listing_comments c
       where c.target_type = new.target_type and c.target_id = new.target_id and c.is_hidden = false
    ) x
    where u is not null and u <> new.user_id
      and not exists(select 1 from public.user_blocks b where b.blocker_id = x.u and b.blocked_id = new.user_id)
  loop
    delete from public.notifications where user_id = r.uid and ref_key = v_ref and read_at is null;
    insert into public.notifications (user_id, title, body, kind, link, ref_key)
    values (r.uid,
            '💬 ' || v_name || (case
               when r.uid = v_parent_author then ' ردّ على تعليقك'
               when r.uid = v_owner then (case when new.target_type = 'post' then ' علّق على بوستك' else ' علّق على إعلانك' end)
               else ' علّق على ' || v_what || ' انت علّقت عليه' end),
            left(coalesce(v_title || ' — ', '') || new.body, 160),
            'comment', v_link, v_ref);
  end loop;
  return new;
exception when others then
  return new;
end $$;

select 'done' as status,
  (select count(*) from information_schema.columns where table_name = 'listing_comments' and column_name = 'parent_id') as parent_col,
  to_regclass('public.comment_likes') is not null as likes_table;
