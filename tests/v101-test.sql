-- TEST ONLY: runs v101 and checks it, then throws so nothing is saved.
do $t$
declare
  out text := '';
  v_ver uuid; v_unv uuid; v_admin uuid; v_target uuid; v_target_cv_hidden uuid;
  r jsonb; n int; t text;
begin
  select user_id into v_ver from public.pharmacists where is_verified and not is_helper limit 1;
  select user_id into v_unv from public.pharmacists p where not is_verified and not is_helper
    and not exists(select 1 from public.pharmacies ph where ph.user_id=p.user_id and ph.is_verified) limit 1;
  select user_id into v_admin from public.managers where is_active limit 1;
  select id into v_target from public.pharmacists where user_id <> v_ver and user_id <> v_unv limit 1;
  select id into v_target_cv_hidden from public.pharmacists where not coalesce(cv_visible,false) and cv_data is not null limit 1;

  -- ===== anon =====
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  set local role anon;
  begin perform whatsapp from public.pharmacists limit 1; out := out || ' A1:FAIL-anon-reads-whatsapp';
  exception when insufficient_privilege then out := out || ' A1:ok'; end;
  begin select count(*) into n from (select id, full_name, governorate, avatar_url, is_verified from public.pharmacists) z; out := out || ' A2:ok(' || n || ')';
  exception when others then out := out || ' A2:FAIL ' || sqlerrm; end;
  begin perform license_url from public.pharmacies limit 1; out := out || ' A3:FAIL';
  exception when insufficient_privilege then out := out || ' A3:ok'; end;
  begin perform whatsapp, name from public.pharmacies limit 1; out := out || ' A4:ok';
  exception when others then out := out || ' A4:FAIL ' || sqlerrm; end;
  begin perform public.pharmacist_whatsapp(v_target); out := out || ' A5:FAIL';
  exception when insufficient_privilege then out := out || ' A5:ok'; end;
  r := public.pharmacist_profile(v_target);
  out := out || ' A6:' || case when r ? 'whatsapp' or r ? 'license_number' then 'FAIL' else 'ok' end;
  begin perform 1 from public.jobs j join public.pharmacies ph on ph.id=j.pharmacy_id limit 1; out := out || ' A7:ok';
  exception when others then out := out || ' A7:FAIL ' || sqlerrm; end;
  reset role;

  -- ===== unverified member =====
  perform set_config('request.jwt.claims', json_build_object('sub', v_unv, 'role','authenticated')::text, true);
  set local role authenticated;
  begin perform * from public.pharmacists limit 1; out := out || ' U1:FAIL-star';
  exception when insufficient_privilege then out := out || ' U1:ok'; end;
  r := public.pharmacist_whatsapp(v_target);
  out := out || ' U2:' || coalesce(r->>'error','FAIL-got-number');
  r := public.my_pharmacist();
  out := out || ' U3:' || case when r ? 'whatsapp' and (r->>'user_id')::uuid = v_unv then 'ok' else 'FAIL' end;
  begin update public.pharmacists set bio = bio where user_id = v_unv; get diagnostics n = row_count; out := out || ' U4:ok(' || n || ')';
  exception when others then out := out || ' U4:FAIL ' || sqlerrm; end;
  begin perform public.admin_pharmacists(false); out := out || ' U5:FAIL';
  exception when others then out := out || ' U5:ok'; end;
  if v_target_cv_hidden is not null then
    r := public.pharmacist_profile(v_target_cv_hidden);
    out := out || ' U6:' || case when r ? 'cv_data' then 'FAIL' else 'ok' end;
  end if;
  begin perform id, user_id, cv_visible from public.pharmacists where user_id = v_unv; out := out || ' U7:ok';
  exception when others then out := out || ' U7:FAIL ' || sqlerrm; end;
  reset role;

  -- ===== verified member =====
  perform set_config('request.jwt.claims', json_build_object('sub', v_ver, 'role','authenticated')::text, true);
  set local role authenticated;
  r := public.pharmacist_whatsapp(v_target);
  out := out || ' V1:' || case when (r->>'ok')::boolean and length(r->>'whatsapp')>5 then 'ok' else 'FAIL ' || r::text end;
  reset role;

  -- ===== admin =====
  perform set_config('request.jwt.claims', json_build_object('sub', v_admin, 'role','authenticated')::text, true);
  set local role authenticated;
  r := public.admin_pharmacists(false);
  out := out || ' M1:' || case when jsonb_array_length(r) > 50 and r->0 ? 'whatsapp' then 'ok(' || jsonb_array_length(r) || ')' else 'FAIL' end;
  r := public.admin_pharmacies();
  out := out || ' M2:ok(' || jsonb_array_length(r) || ')';
  reset role;

  raise exception 'TEST RESULT:%', out;
end $t$;
