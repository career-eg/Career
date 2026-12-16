-- TEST ONLY: runs after v102 in the same script, then throws so nothing is saved.
do $t$
declare out text := ''; v_user uuid; v_other uuid; v_admin uuid; n int;
begin
  select user_id into v_user from public.pharmacists where not is_helper and exists(select 1 from storage.objects o where o.bucket_id='career-avatars' and o.name like user_id::text||'/%') limit 1;
  select user_id into v_other from public.pharmacists where not is_helper and user_id <> v_user and not exists(select 1 from public.managers m where m.user_id=pharmacists.user_id) limit 1;
  select user_id into v_admin from public.managers where is_active limit 1;
  perform set_config('request.jwt.claims','{"role":"anon"}',true); set local role anon;
  select count(*) into n from storage.objects where bucket_id='career-avatars'; out := out||' anon_list:'||n; reset role;
  perform set_config('request.jwt.claims',json_build_object('sub',v_other,'role','authenticated')::text,true); set local role authenticated;
  select count(*) into n from storage.objects where bucket_id='career-avatars' and name like v_user::text||'/%'; out := out||' other_sees_user_files:'||n; reset role;
  perform set_config('request.jwt.claims',json_build_object('sub',v_user,'role','authenticated')::text,true); set local role authenticated;
  select count(*) into n from storage.objects where bucket_id='career-avatars' and name like v_user::text||'/%'; out := out||' owner_sees_own:'||n; reset role;
  perform set_config('request.jwt.claims',json_build_object('sub',v_admin,'role','authenticated')::text,true); set local role authenticated;
  select count(*) into n from storage.objects where bucket_id='career-avatars'; out := out||' admin_sees:'||n; reset role;
  select count(*) into n from storage.buckets where id='career-private' and not public; out := out||' private_bucket:'||n;
  raise exception 'TEST RESULT:%', out;
end $t$;
