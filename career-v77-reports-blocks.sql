-- =============================================================
-- CareerK v77 — Report & Block (إبلاغ وحظر) — required by Google Play UGC policy
--   * content_reports: any signed-in member can report a job, sale listing,
--     pharmacist profile, chat or user. Only the reporter and admins can read it.
--     Every new report sends a bell notification to all active admins (managers).
--   * user_blocks: a member can block another member. Blocked members can't
--     chat with them (enforced in chat_can_send) and their posts are hidden
--     for the blocker in the site.
-- Safe to run more than once.
-- =============================================================

-- ---------- Reports ----------
create table if not exists public.content_reports (
  id             uuid primary key default gen_random_uuid(),
  reporter_id    uuid not null default auth.uid(),
  target_type    text not null check (target_type in ('job','sale','pharmacist','chat','user')),
  target_id      text check (target_id is null or char_length(target_id) <= 100),
  target_user_id uuid,
  reason         text not null check (reason in ('spam','fake','abuse','inappropriate','illegal','other')),
  details        text check (details is null or char_length(details) <= 1000),
  status         text not null default 'open' check (status in ('open','resolved','dismissed')),
  created_at     timestamptz not null default now(),
  resolved_at    timestamptz
);
create index if not exists idx_reports_status_created on public.content_reports (status, created_at desc);
create index if not exists idx_reports_reporter on public.content_reports (reporter_id, created_at desc);

alter table public.content_reports enable row level security;

drop policy if exists reports_insert_own   on public.content_reports;
drop policy if exists reports_select_own   on public.content_reports;
drop policy if exists reports_admin_select on public.content_reports;
drop policy if exists reports_admin_update on public.content_reports;

create policy reports_insert_own on public.content_reports for insert to authenticated
  with check (
    reporter_id = auth.uid()
    and (target_user_id is null or target_user_id <> auth.uid())
    -- simple anti-spam: max 20 reports per member per day
    and (select count(*) from public.content_reports r
          where r.reporter_id = auth.uid() and r.created_at > now() - interval '1 day') < 20
  );
create policy reports_select_own on public.content_reports for select to authenticated
  using (reporter_id = auth.uid());
create policy reports_admin_select on public.content_reports for select to authenticated
  using (public.is_real_admin());
create policy reports_admin_update on public.content_reports for update to authenticated
  using (public.is_real_admin()) with check (public.is_real_admin());

-- Notify every active admin about a new report.
create or replace function public.notify_admins_new_report()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v_label text := case new.target_type
    when 'job' then 'وظيفة' when 'sale' then 'إعلان صيدلية' when 'pharmacist' then 'بروفايل صيدلي'
    when 'chat' then 'محادثة' else 'عضو' end;
  v_reason text := case new.reason
    when 'spam' then 'سبام / إعلان مكرر' when 'fake' then 'بيانات مزيفة أو احتيال'
    when 'abuse' then 'إساءة أو تحرش' when 'inappropriate' then 'محتوى غير لائق'
    when 'illegal' then 'مخالف للقانون' else 'سبب آخر' end;
begin
  insert into public.notifications (user_id, title, body, kind, link)
  select m.user_id,
         '🚩 [ADMIN] بلاغ جديد',
         'بلاغ على ' || v_label || ' — ' || v_reason || coalesce(' — ' || left(new.details, 120), ''),
         'admin',
         'reports'
    from public.managers m
   where m.is_active = true;
  return new;
exception when others then
  return new; -- never block a report because of a notification problem
end $$;

drop trigger if exists trg_notify_admins_new_report on public.content_reports;
create trigger trg_notify_admins_new_report after insert on public.content_reports
  for each row execute function public.notify_admins_new_report();

-- ---------- Blocks ----------
create table if not exists public.user_blocks (
  blocker_id uuid not null default auth.uid(),
  blocked_id uuid not null,
  created_at timestamptz not null default now(),
  primary key (blocker_id, blocked_id),
  check (blocker_id <> blocked_id)
);
alter table public.user_blocks enable row level security;

drop policy if exists blocks_select_own on public.user_blocks;
drop policy if exists blocks_insert_own on public.user_blocks;
drop policy if exists blocks_delete_own on public.user_blocks;
create policy blocks_select_own on public.user_blocks for select to authenticated
  using (blocker_id = auth.uid());
create policy blocks_insert_own on public.user_blocks for insert to authenticated
  with check (blocker_id = auth.uid());
create policy blocks_delete_own on public.user_blocks for delete to authenticated
  using (blocker_id = auth.uid());

-- Blocking works both ways in chat: nobody can message across a block.
create or replace function public.chat_can_send(p_to uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select auth.uid() is not null and p_to is not null and p_to <> auth.uid()
     and not exists(select 1 from public.user_blocks b
                     where (b.blocker_id = p_to and b.blocked_id = auth.uid())
                        or (b.blocker_id = auth.uid() and b.blocked_id = p_to))
     and (public.chat_is_trusted(auth.uid())
          or exists(select 1 from public.chat_messages where sender_id = p_to and receiver_id = auth.uid()));
$$;
grant execute on function public.chat_can_send(uuid) to authenticated;

-- Names for the "blocked members" list (only for people I blocked).
create or replace function public.my_blocked_members()
returns table (blocked_id uuid, name text, created_at timestamptz)
language sql stable security definer set search_path = public as $$
  select b.blocked_id,
         coalesce((select p.full_name from public.pharmacists p where p.user_id = b.blocked_id limit 1),
                  (select ph.name from public.pharmacies ph where ph.user_id = b.blocked_id limit 1),
                  'عضو') as name,
         b.created_at
    from public.user_blocks b
   where b.blocker_id = auth.uid()
   order by b.created_at desc;
$$;
grant execute on function public.my_blocked_members() to authenticated;
