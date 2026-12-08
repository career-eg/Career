-- =============================================================
-- CareerK v85 — Community ("المجتمع"): posts by pharmacists
--   * Kinds: question (سؤال) / shortage (نواقص) / diary (يوميات), optional photos (max 4)
--   * Everyone (visitors too) can READ. Only trusted members (verified pharmacist,
--     pharmacy account, admin) can POST, LIKE and COMMENT — same rule as chat/comments.
--   * Comments reuse listing_comments with target_type = 'post'.
--   * Owner gets a bell (+ phone push) on comments and likes; can mark a question solved.
--   * Anti-spam: max 10 posts an hour per member.
-- Safe to run more than once.
-- =============================================================

create table if not exists public.community_posts (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null default auth.uid() references auth.users(id) on delete cascade,
  kind        text not null check (kind in ('question','shortage','diary')),
  body        text not null check (char_length(btrim(body)) between 1 and 3000),
  images      text[] not null default '{}' check (coalesce(array_length(images, 1), 0) <= 4),
  governorate text,
  is_solved   boolean not null default false,
  is_hidden   boolean not null default false,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
create index if not exists idx_cp_created on public.community_posts (created_at desc);
create index if not exists idx_cp_user    on public.community_posts (user_id, created_at desc);

create table if not exists public.community_likes (
  post_id    uuid not null references public.community_posts(id) on delete cascade,
  user_id    uuid not null default auth.uid() references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (post_id, user_id)
);

alter table public.community_posts enable row level security;
alter table public.community_likes enable row level security;

drop policy if exists cp_select_anon on public.community_posts;
drop policy if exists cp_select_auth on public.community_posts;
drop policy if exists cp_insert      on public.community_posts;
drop policy if exists cp_update      on public.community_posts;
drop policy if exists cp_delete      on public.community_posts;
create policy cp_select_anon on public.community_posts for select to anon using (is_hidden = false);
create policy cp_select_auth on public.community_posts for select to authenticated
  using (is_hidden = false or user_id = auth.uid() or public.is_real_admin());
create policy cp_insert on public.community_posts for insert to authenticated
  with check (user_id = auth.uid() and public.chat_is_trusted(auth.uid()));
create policy cp_update on public.community_posts for update to authenticated
  using (user_id = auth.uid() or public.is_real_admin())
  with check (user_id = auth.uid() or public.is_real_admin());
create policy cp_delete on public.community_posts for delete to authenticated
  using (user_id = auth.uid() or public.is_real_admin());
revoke all on public.community_posts from anon, authenticated;
grant select on public.community_posts to anon, authenticated;
grant insert (kind, body, images, governorate, user_id) on public.community_posts to authenticated;
grant update (body, is_solved, is_hidden, updated_at) on public.community_posts to authenticated;
grant delete on public.community_posts to authenticated;

drop policy if exists cl_select on public.community_likes;
drop policy if exists cl_insert on public.community_likes;
drop policy if exists cl_delete on public.community_likes;
create policy cl_select on public.community_likes for select to authenticated using (user_id = auth.uid());
create policy cl_insert on public.community_likes for insert to authenticated
  with check (user_id = auth.uid() and public.chat_is_trusted(auth.uid()));
create policy cl_delete on public.community_likes for delete to authenticated using (user_id = auth.uid());
grant select, insert, delete on public.community_likes to authenticated;

-- Before insert/update: rate limit, only admins may hide, owner can't touch is_hidden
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
    if new.is_hidden is distinct from old.is_hidden and not public.is_real_admin() then
      new.is_hidden := old.is_hidden;
    end if;
    new.updated_at := now();
  end if;
  return new;
end $$;
drop trigger if exists cp_before on public.community_posts;
create trigger cp_before before insert or update on public.community_posts
  for each row execute function public.trg_cp_before();

-- Feed (public). p_kind null = all; p_before = paging cursor.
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
   where (p.is_hidden = false or p.user_id = auth.uid() or public.is_real_admin())
     and (p_id is null or p.id = p_id)
     and (p_kind is null or p.kind = p_kind)
     and (p_before is null or p.created_at < p_before)
   order by p.created_at desc
   limit least(greatest(coalesce(p_limit, 20), 1), 50);
$$;
grant execute on function public.community_feed(text, timestamptz, int, uuid) to anon, authenticated;

-- Like / unlike (returns new state + count). Owner gets ONE unread bell per post.
create or replace function public.community_like(p_post uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_owner uuid; v_liked boolean; v_n int; v_name text; v_body text;
begin
  if v_uid is null then return jsonb_build_object('ok', false, 'error', 'not_signed_in'); end if;
  if not public.chat_is_trusted(v_uid) then return jsonb_build_object('ok', false, 'error', 'not_verified'); end if;
  select user_id, body into v_owner, v_body from public.community_posts where id = p_post and is_hidden = false;
  if v_owner is null then return jsonb_build_object('ok', false, 'error', 'no_post'); end if;
  if exists(select 1 from public.community_likes where post_id = p_post and user_id = v_uid) then
    delete from public.community_likes where post_id = p_post and user_id = v_uid; v_liked := false;
  else
    insert into public.community_likes(post_id, user_id) values (p_post, v_uid); v_liked := true;
    if v_owner <> v_uid and not exists(select 1 from public.user_blocks where blocker_id = v_owner and blocked_id = v_uid) then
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
grant execute on function public.community_like(uuid) to authenticated;

-- ---- Comments: allow target_type 'post' ----
alter table public.listing_comments drop constraint if exists listing_comments_target_type_check;
alter table public.listing_comments add constraint listing_comments_target_type_check
  check (target_type in ('job','sale','post'));

create or replace function public.listing_owner(p_type text, p_id uuid)
returns uuid language plpgsql stable security definer set search_path = public as $$
declare v uuid;
begin
  if p_type = 'job' then
    select ph.user_id into v from public.jobs j join public.pharmacies ph on ph.id = j.pharmacy_id where j.id = p_id;
  elsif p_type = 'sale' then
    select coalesce(nullif(to_jsonb(s)->>'seller_user_id','')::uuid, ph.user_id) into v
      from public.pharmacy_sales s left join public.pharmacies ph on ph.id = s.pharmacy_id where s.id = p_id;
  elsif p_type = 'post' then
    select user_id into v from public.community_posts where id = p_id and is_hidden = false;
  end if;
  return v;
end $$;

create or replace function public.trg_lc_notify()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v_owner uuid := public.listing_owner(new.target_type, new.target_id);
  v_name  text := coalesce(public.chat_member_card(new.user_id)->>'name', 'عضو CareerK');
  v_title text;
  v_link  text := new.target_type || ':' || new.target_id::text;
  v_ref   text := 'comment:' || new.target_type || ':' || new.target_id::text;
  v_what  text := case when new.target_type = 'post' then 'بوست' else 'إعلان' end;
  r record;
begin
  if new.target_type = 'job' then select title into v_title from public.jobs where id = new.target_id;
  elsif new.target_type = 'sale' then select title into v_title from public.pharmacy_sales where id = new.target_id;
  else select left(body, 60) into v_title from public.community_posts where id = new.target_id; end if;
  for r in
    select distinct u as uid from (
      select v_owner as u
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
            '💬 ' || v_name || (case when r.uid = v_owner
                                     then (case when new.target_type = 'post' then ' علّق على بوستك' else ' علّق على إعلانك' end)
                                     else ' علّق على ' || v_what || ' انت علّقت عليه' end),
            left(coalesce(v_title || ' — ', '') || new.body, 160),
            'comment', v_link, v_ref);
  end loop;
  return new;
exception when others then
  return new;
end $$;

-- Admin: hide / show a post
create or replace function public.community_admin_hide(p_post uuid, p_hidden boolean)
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  if not public.is_real_admin() then return jsonb_build_object('ok', false); end if;
  update public.community_posts set is_hidden = p_hidden where id = p_post;
  return jsonb_build_object('ok', true);
end $$;
grant execute on function public.community_admin_hide(uuid, boolean) to authenticated;

-- ---- Reports can point at a post ----
alter table public.content_reports drop constraint if exists content_reports_target_type_check;
alter table public.content_reports add constraint content_reports_target_type_check
  check (target_type in ('job','sale','pharmacist','chat','user','comment','post'));

create or replace function public.notify_admins_new_report()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v_label text := case new.target_type
    when 'job' then 'وظيفة' when 'sale' then 'إعلان صيدلية' when 'pharmacist' then 'بروفايل صيدلي'
    when 'chat' then 'محادثة' when 'comment' then 'تعليق' when 'post' then 'بوست في المجتمع' else 'عضو' end;
  v_reason text := case new.reason
    when 'spam' then 'سبام / إعلان مكرر' when 'fake' then 'بيانات مزيفة أو احتيال'
    when 'abuse' then 'إساءة أو تحرش' when 'inappropriate' then 'محتوى غير لائق'
    when 'illegal' then 'مخالف للقانون' else 'سبب آخر' end;
begin
  insert into public.notifications (user_id, title, body, kind, link)
  select m.user_id, '🚩 [ADMIN] بلاغ جديد',
         'بلاغ على ' || v_label || ' — ' || v_reason || coalesce(' — ' || left(new.details, 120), ''),
         'admin', 'reports'
    from public.managers m where m.is_active = true;
  return new;
exception when others then
  return new;
end $$;

select 'done' as status, to_regclass('public.community_posts') is not null as posts_table,
       to_regclass('public.community_likes') is not null as likes_table;
