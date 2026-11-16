-- Hosted staging only. Uses the managed auth.users schema and rolls back every test row.
-- Do not include in the local bootstrap suite, whose auth fixture has fewer columns.
begin;
select set_config('test.android_host',gen_random_uuid()::text,true);
select set_config('test.android_guest',gen_random_uuid()::text,true);
insert into auth.users(id,email,aud,role)
select current_setting('test.android_host')::uuid,'android-smoke-host-'||current_setting('test.android_host')||'@example.invalid','authenticated','authenticated'
union all
select current_setting('test.android_guest')::uuid,'android-smoke-guest-'||current_setting('test.android_guest')||'@example.invalid','authenticated','authenticated';
set local role authenticated;
do $smoke$
declare
 host uuid:=current_setting('test.android_host')::uuid;
 guest uuid:=current_setting('test.android_guest')::uuid;
 token text;
 session_id uuid;
 post_id uuid;
 result jsonb;
 key uuid:=gen_random_uuid();
 request jsonb;
begin
 perform set_config('request.jwt.claim.sub',host::text,true);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',host,'role','authenticated')::text,true);
 if auth.uid() is distinct from host then raise exception 'Smoke: caller identity is not active'; end if;
 perform public.command('save_profile','{"name":"Android staging smoke host","gym":"Staging only","timezone":"UTC"}',gen_random_uuid());
 perform public.command('set_monkey','{"monkey":"happy.ink-900.tuft"}',gen_random_uuid());
 token:=public.command('friend_token','{}',gen_random_uuid())->>'token';
 if length(token)<>64 then raise exception 'Smoke: invalid invitation token'; end if;
 perform public.command('register_push_device',jsonb_build_object('provider','fcm','token','staging-smoke-'||host,'environment','production','app_version','smoke'),gen_random_uuid());
 perform public.command('register_device',jsonb_build_object('token','staging-smoke-ios-'||host,'environment','sandbox'),gen_random_uuid());
 perform set_config('request.jwt.claim.sub',guest::text,true);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',guest,'role','authenticated')::text,true);
 perform public.command('save_profile','{"name":"Android staging smoke guest","timezone":"UTC"}',gen_random_uuid());
 perform public.command('redeem_friend',jsonb_build_object('token',token),gen_random_uuid());
 if not public.are_friends(host,guest) then raise exception 'Smoke: invitation did not connect partners'; end if;
 perform public.command('unregister_device',jsonb_build_object('token','staging-smoke-'||host),gen_random_uuid());
 perform set_config('request.jwt.claim.sub',host::text,true);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',host,'role','authenticated')::text,true);
 request:=jsonb_build_object('title','Android staging smoke training','venue','Staging only','timezone','UTC','starts_at',now(),'invited',jsonb_build_array(guest),'note','No production data');
 result:=public.command('create_session',request,key);
 session_id:=(result->>'id')::uuid;
 if public.command('create_session',request,key) is distinct from result then raise exception 'Smoke: idempotent create returned a different result'; end if;
 perform set_config('request.jwt.claim.sub',guest::text,true);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',guest,'role','authenticated')::text,true);
 perform public.command('set_rsvp',jsonb_build_object('session_id',session_id,'rsvp','going'),gen_random_uuid());
 perform set_config('request.jwt.claim.sub',host::text,true);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',host,'role','authenticated')::text,true);
 post_id:=(public.command('complete_and_publish',jsonb_build_object('session_id',session_id,'caption','Staging smoke test only','attendees',jsonb_build_array(host,guest)),gen_random_uuid())->>'id')::uuid;
 if not public.can_post(post_id) then raise exception 'Smoke: organizer cannot read the published memory'; end if;
 result:=public.snapshot();
 if jsonb_array_length(result->'posts')<>1 then raise exception 'Smoke: snapshot does not contain exactly one memory'; end if;
 if jsonb_array_length(result->'credits')<>1 then raise exception 'Smoke: attendance did not create exactly one friendship credit'; end if;
 perform set_config('request.jwt.claim.sub',guest::text,true);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',guest,'role','authenticated')::text,true);
 if not public.can_post(post_id) then raise exception 'Smoke: accepted guest cannot read the memory'; end if;
 perform public.command('set_like',jsonb_build_object('post_id',post_id,'liked',true),gen_random_uuid());
 perform public.command('add_comment',jsonb_build_object('post_id',post_id,'body','Staging smoke comment'),gen_random_uuid());
 perform public.command('report_post',jsonb_build_object('post_id',post_id,'reason','Synthetic staging smoke report'),gen_random_uuid());
 result:=public.snapshot();
 if jsonb_array_length(result->'likes')<>1 or jsonb_array_length(result->'comments')<>1 then raise exception 'Smoke: social mutations are missing'; end if;
 perform public.command('block_user',jsonb_build_object('user_id',host),gen_random_uuid());
 if jsonb_array_length(public.blocked_people())<>1 then raise exception 'Smoke: block list did not update'; end if;
 if public.can_post(post_id) then raise exception 'Smoke: blocked content is still visible'; end if;
 perform public.command('unblock_user',jsonb_build_object('user_id',host),gen_random_uuid());
 if jsonb_array_length(public.blocked_people())<>0 then raise exception 'Smoke: unblock did not remove the caller block'; end if;
end $smoke$;
reset role;
do $verify$
begin
 if (select count(*) from public.device_tokens where user_id=current_setting('test.android_host')::uuid and provider='fcm')<>1 then raise exception 'Smoke: another account removed the host push token'; end if;
 if (select count(*) from public.device_tokens where user_id=current_setting('test.android_host')::uuid and provider='apns')<>1 then raise exception 'Smoke: legacy iOS registration failed'; end if;
 if has_table_privilege('authenticated','public.notification_deliveries','SELECT') then raise exception 'Smoke: app role can inspect private delivery receipts'; end if;
 if has_function_privilege('anon','public.command(text,jsonb,uuid)','EXECUTE') then raise exception 'Smoke: anonymous users can execute app commands'; end if;
 if has_function_privilege('authenticated','public.erase_social_account(uuid)','EXECUTE') then raise exception 'Smoke: app role can erase arbitrary social accounts'; end if;
end $verify$;
rollback;
select 'passed' as android_staging_smoke, 'all synthetic rows rolled back' as cleanup;
