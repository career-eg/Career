-- =============================================================
-- CareerK v81 — real phone notifications (Web Push), even when the app is closed
--   * Members' devices register a push subscription (push_subscriptions).
--   * Every new row in public.notifications for a member with a device
--     is queued in private.push_queue and the Edge Function `send-push`
--     is pinged with the queue id only; it reads the notification with the
--     service-role key and sends it with VAPID (keys created by the function
--     itself and kept in private.app_config — never typed by anyone).
--   * Nothing is sent until private.app_config has 'push_edge_function_url'.
-- Safe to run more than once.
-- =============================================================

create table if not exists public.push_subscriptions (
  id         uuid primary key default gen_random_uuid(),
  user_id    uuid not null default auth.uid() references auth.users(id) on delete cascade,
  endpoint   text not null unique,
  p256dh     text not null,
  auth       text not null,
  ua         text,
  created_at timestamptz not null default now(),
  last_ok    timestamptz
);
create index if not exists idx_push_subs_user on public.push_subscriptions (user_id);
alter table public.push_subscriptions enable row level security;
drop policy if exists ps_select_own on public.push_subscriptions;
create policy ps_select_own on public.push_subscriptions for select to authenticated using (user_id = auth.uid());
revoke all on public.push_subscriptions from anon, authenticated;
grant select on public.push_subscriptions to authenticated;

-- Device registers itself (a device that was used by another account is moved to this one)
create or replace function public.save_push_subscription(p_endpoint text, p_p256dh text, p_auth text, p_ua text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then return jsonb_build_object('ok', false, 'error', 'not_signed_in'); end if;
  if coalesce(p_endpoint, '') !~ '^https://' or char_length(p_endpoint) > 1000
     or coalesce(p_p256dh, '') = '' or coalesce(p_auth, '') = '' then
    return jsonb_build_object('ok', false, 'error', 'bad_subscription');
  end if;
  insert into public.push_subscriptions (user_id, endpoint, p256dh, auth, ua)
  values (auth.uid(), p_endpoint, p_p256dh, p_auth, left(p_ua, 200))
  on conflict (endpoint) do update set user_id = auth.uid(), p256dh = excluded.p256dh,
    auth = excluded.auth, ua = excluded.ua, created_at = now();
  -- keep at most 5 devices per member
  delete from public.push_subscriptions where user_id = auth.uid() and id not in (
    select id from public.push_subscriptions where user_id = auth.uid() order by created_at desc limit 5);
  return jsonb_build_object('ok', true);
end $$;
grant execute on function public.save_push_subscription(text, text, text, text) to authenticated;

create or replace function public.remove_push_subscription(p_endpoint text)
returns void language sql security definer set search_path = public as $$
  delete from public.push_subscriptions where endpoint = p_endpoint and user_id = auth.uid();
$$;
grant execute on function public.remove_push_subscription(text) to authenticated;

-- Public VAPID key for the browser
create or replace function public.push_public_key()
returns text language sql stable security definer set search_path = public as $$
  select value from private.app_config where key = 'vapid_public';
$$;
grant execute on function public.push_public_key() to anon, authenticated;

-- Edge Function only (service_role)
create or replace function public.push_vapid()
returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'public',  (select value from private.app_config where key = 'vapid_public'),
    'private', (select value from private.app_config where key = 'vapid_private'));
$$;
create or replace function public.push_vapid_set(p_public text, p_private text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if exists(select 1 from private.app_config where key = 'vapid_public') then return; end if;
  insert into private.app_config(key, value) values ('vapid_public', p_public), ('vapid_private', p_private)
  on conflict (key) do nothing;
end $$;

create table if not exists private.push_queue (
  id         uuid primary key default gen_random_uuid(),
  notif_id   uuid not null,
  created_at timestamptz not null default now()
);
alter table private.push_queue enable row level security;

create or replace function public.push_take(p_id uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_nid uuid; n record; v_subs jsonb;
begin
  delete from private.push_queue where id = p_id and created_at > now() - interval '15 minutes' returning notif_id into v_nid;
  if v_nid is null then return null; end if;
  select * into n from public.notifications where id = v_nid;
  if not found then return null; end if;
  select coalesce(jsonb_agg(jsonb_build_object('endpoint', endpoint, 'p256dh', p256dh, 'auth', auth)), '[]'::jsonb)
    into v_subs from public.push_subscriptions where user_id = n.user_id;
  return jsonb_build_object('title', n.title, 'body', n.body, 'link', n.link,
                            'tag', coalesce(n.ref_key, n.id::text), 'subs', v_subs);
end $$;

create or replace function public.push_drop(p_endpoint text)
returns void language sql security definer set search_path = public as $$
  delete from public.push_subscriptions where endpoint = p_endpoint;
$$;

create or replace function public.push_ok(p_endpoints text[])
returns void language sql security definer set search_path = public as $$
  update public.push_subscriptions set last_ok = now() where endpoint = any(p_endpoints);
$$;

revoke all on function public.push_vapid() from public, anon, authenticated;
revoke all on function public.push_vapid_set(text, text) from public, anon, authenticated;
revoke all on function public.push_take(uuid) from public, anon, authenticated;
revoke all on function public.push_drop(text) from public, anon, authenticated;
revoke all on function public.push_ok(text[]) from public, anon, authenticated;
grant execute on function public.push_vapid() to service_role;
grant execute on function public.push_vapid_set(text, text) to service_role;
grant execute on function public.push_take(uuid) to service_role;
grant execute on function public.push_drop(text) to service_role;
grant execute on function public.push_ok(text[]) to service_role;

-- New notification → push (only if the member has a device and push is switched on)
create or replace function public.trg_notif_push()
returns trigger language plpgsql security definer set search_path = public, extensions as $$
declare v_url text; v_id uuid;
begin
  if not exists(select 1 from public.push_subscriptions where user_id = new.user_id) then return new; end if;
  select value into v_url from private.app_config where key = 'push_edge_function_url';
  if nullif(v_url, '') is null then return new; end if;
  delete from private.push_queue where created_at < now() - interval '1 day';
  insert into private.push_queue (notif_id) values (new.id) returning id into v_id;
  perform net.http_post(url := v_url, body := jsonb_build_object('id', v_id),
                        headers := jsonb_build_object('Content-Type', 'application/json'),
                        timeout_milliseconds := 20000);
  return new;
exception when others then
  return new; -- a push problem must never block the notification itself
end $$;
drop trigger if exists notif_push on public.notifications;
create trigger notif_push after insert on public.notifications
  for each row execute function public.trg_notif_push();
