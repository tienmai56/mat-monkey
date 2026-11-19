\set ON_ERROR_STOP on
begin;
create function pg_temp.assert_true(value boolean,message text) returns void language plpgsql as $$ begin if value is distinct from true then raise exception 'Assertion failed: %',message; end if; end $$;
create function pg_temp.refused(operation text,payload jsonb) returns boolean language plpgsql as $$ begin perform public.command(operation,payload,gen_random_uuid()); return false; exception when others then return true; end $$;
insert into auth.users(id) values ('00000000-0000-0000-0000-000000009501'),('00000000-0000-0000-0000-000000009502');
insert into public.profiles(id,name) values ('00000000-0000-0000-0000-000000009501','Share host'),('00000000-0000-0000-0000-000000009502','Other member');
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000009501',true);
select public.command('create_session',jsonb_build_object('title','Private rounds','venue','Gym','timezone','UTC','starts_at',now()+interval '1 day','join_mode','friends','invited','[]'::jsonb),gen_random_uuid())->>'id' as sid \gset
select public.command('session_token',jsonb_build_object('session_id',:'sid'),gen_random_uuid())->>'token' as original \gset
select public.command('prepare_session_token',jsonb_build_object('session_id',:'sid'),gen_random_uuid()) as prepared \gset
select pg_temp.assert_true(:'prepared'::jsonb->>'token'=:'original','preparation reuses an already sent invitation');
select pg_temp.assert_true((:'prepared'::jsonb->>'expires_at')::timestamptz>now(),'returns real server expiry');
select pg_temp.assert_true(public.command('prepare_session_token',jsonb_build_object('session_id',:'sid'),gen_random_uuid())->>'token'=:'original','fresh request keys reuse the active token');
select pg_temp.assert_true((select join_mode='friends' and status='planned' from public.sessions where id=:'sid'),'preparation preserves privacy and session state');
select pg_temp.assert_true((select count(*)=1 from public.session_participants where session_id=:'sid'),'preparation sends no invitations and adds no attendees');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000009502',true);
select pg_temp.assert_true(pg_temp.refused('prepare_session_token',jsonb_build_object('session_id',:'sid')),'non-host cannot obtain an invitation');
reset role;
update public.capabilities set revoked=true where session_id=:'sid';
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000009501',true);
select public.command('prepare_session_token',jsonb_build_object('session_id',:'sid'),gen_random_uuid())->>'token' as replacement \gset
select pg_temp.assert_true(:'replacement'<>:'original','explicitly revoked tokens stay revoked');
reset role;
update public.capabilities set expires_at=now()-interval '1 second' where session_id=:'sid';
set local role authenticated;
select public.command('prepare_session_token',jsonb_build_object('session_id',:'sid'),gen_random_uuid())->>'token' as renewed \gset
select pg_temp.assert_true(:'renewed'<>:'replacement','expired tokens are replaced');
select pg_temp.assert_true(public.command('prepare_session_token',jsonb_build_object('session_id',:'sid'),gen_random_uuid())->>'token'=:'renewed','a newly created token is reusable too');
reset role;
update public.sessions set status='cancelled' where id=:'sid';
set local role authenticated;
select pg_temp.assert_true(pg_temp.refused('prepare_session_token',jsonb_build_object('session_id',:'sid')),'cancelled sessions cannot prepare a link');
reset role;
update public.sessions set status='completed' where id=:'sid';
set local role authenticated;
select pg_temp.assert_true(pg_temp.refused('prepare_session_token',jsonb_build_object('session_id',:'sid')),'completed sessions cannot prepare a link');
rollback;
