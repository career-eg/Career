-- v92: block spam/bot sign-ups (random names + fake phone numbers)
-- 1) phone must be a real Egyptian mobile (or a Gulf mobile for pharmacists working abroad)
-- 2) name can't be a single random Latin string with no spaces
-- 3) max 15 new accounts per table in 10 minutes (bot bursts)

create schema if not exists private;

create or replace function public.ck_valid_whatsapp(p text)
returns boolean language sql immutable as $$
  select coalesce(p,'') ~ '^(201[0125][0-9]{8}|9665[0-9]{8}|9715[0-9]{8}|965[569][0-9]{7}|974[3567][0-9]{7}|968[79][0-9]{7}|973[36][0-9]{7})$'
$$;

create or replace function public.ck_gibberish_name(n text)
returns boolean language sql immutable as $$
  -- no Arabic letters, no spaces, 10+ chars  =>  looks like "rjVewUyDgmqnEbdEvwkfG"
  select btrim(coalesce(n,'')) !~ '[ء-ي]'
     and btrim(coalesce(n,'')) !~ '\s'
     and length(btrim(coalesce(n,''))) >= 12
     and length(regexp_replace(coalesce(n,''), '[^A-Z]', '', 'g')) >= 4
     and length(regexp_replace(coalesce(n,''), '[^a-z]', '', 'g')) >= 3
$$;

create or replace function private.ck_guard_signup()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v_name text := coalesce(to_jsonb(new)->>'full_name', to_jsonb(new)->>'name');
  v_recent int;
begin
  -- admins/helpers editing rows are not blocked
  if tg_op = 'UPDATE' and coalesce(public.is_real_admin(), false) then
    return new;
  end if;

  if tg_op = 'INSERT' or new.whatsapp is distinct from old.whatsapp then
    if not public.ck_valid_whatsapp(new.whatsapp) then
      raise exception 'رقم الواتساب لازم يكون رقم موبايل صحيح (مثال: 01012345678)' using errcode = '22023';
    end if;
  end if;

  if tg_op = 'INSERT' or v_name is distinct from coalesce(to_jsonb(old)->>'full_name', to_jsonb(old)->>'name') then
    if public.ck_gibberish_name(v_name) or length(btrim(coalesce(v_name,''))) < 3 then
      raise exception 'اكتب اسمك الحقيقي (مثال: د. أحمد محمد)' using errcode = '22023';
    end if;
  end if;

  if tg_op = 'INSERT' then
    execute format('select count(*) from %I.%I where created_at > now() - interval ''10 minutes''', tg_table_schema, tg_table_name)
      into v_recent;
    if v_recent >= 15 then
      raise exception 'في ضغط تسجيل دلوقتي، جرّب كمان شوية' using errcode = '53400';
    end if;
  end if;

  return new;
end $$;

drop trigger if exists trg_ck_guard_signup on public.pharmacists;
create trigger trg_ck_guard_signup before insert or update of whatsapp, full_name
  on public.pharmacists for each row execute function private.ck_guard_signup();

drop trigger if exists trg_ck_guard_signup on public.pharmacies;
create trigger trg_ck_guard_signup before insert or update of whatsapp, name
  on public.pharmacies for each row execute function private.ck_guard_signup();

-- preview: accounts that would NOT pass the new rules (nothing is deleted here)
select 'pharmacist' as kind, user_id, full_name as name, whatsapp, governorate, is_verified, created_at
from public.pharmacists
where not public.ck_valid_whatsapp(whatsapp) or public.ck_gibberish_name(full_name)
union all
select 'pharmacy', user_id, name, whatsapp, governorate, null, created_at
from public.pharmacies
where not public.ck_valid_whatsapp(whatsapp) or public.ck_gibberish_name(name)
order by created_at desc;
