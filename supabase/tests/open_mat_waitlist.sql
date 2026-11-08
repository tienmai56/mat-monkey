\set ON_ERROR_STOP on
begin;
create function pg_temp.assert_true(value boolean,message text) returns void language plpgsql as $$ begin if value is distinct from true then raise exception 'Assertion failed: %',message; end if; end $$;
create function pg_temp.fails(statement text) returns boolean language plpgsql as $$ begin execute statement; return false; exception when others then return true; end $$;
insert into auth.users values('00000000-0000-0000-0000-000000000041'),('00000000-0000-0000-0000-000000000042');
set local role authenticated;

-- Joining needs a profile first.
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000041',true);
select pg_temp.assert_true(pg_temp.fails($q$select public.command('set_open_mat_waitlist','{"joined":true}',gen_random_uuid())$q$),'no waitlist before the profile exists');

-- A member joins; joining again is harmless.
select public.command('save_profile','{"name":"Sam","gym":"Atos SF","belt":"blue","timezone":"UTC"}',gen_random_uuid());
select pg_temp.assert_true((select (public.command('set_open_mat_waitlist','{"joined":true}',gen_random_uuid())->>'joined')::boolean),'join echoes joined');
select pg_temp.assert_true((select (public.command('set_open_mat_waitlist','{}',gen_random_uuid())->>'joined')::boolean),'joined is the default and repeats are fine');
select pg_temp.assert_true(pg_temp.fails($q$select public.command('set_open_mat_waitlist','{"joined":"yes"}',gen_random_uuid())$q$),'non-boolean choice rejected');

-- Nobody can read or write the list directly, including the member on it.
select pg_temp.assert_true(pg_temp.fails($q$select count(*) from private.open_mat_waitlist$q$),'waitlist is not readable by clients');
select pg_temp.assert_true(pg_temp.fails($q$insert into private.open_mat_waitlist(user_id) values('00000000-0000-0000-0000-000000000042')$q$),'waitlist is not writable by clients');

-- A second member leaves without having joined: still not on the list.
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000042',true);
select public.command('save_profile','{"name":"Lena","gym":"Atos SF","belt":"purple","timezone":"UTC"}',gen_random_uuid());
select pg_temp.assert_true((select not (public.command('set_open_mat_waitlist','{"joined":false}',gen_random_uuid())->>'joined')::boolean),'leaving when not joined is fine');

-- The first member leaves.
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000041',true);
select pg_temp.assert_true((select not (public.command('set_open_mat_waitlist','{"joined":false}',gen_random_uuid())->>'joined')::boolean),'leave echoes not joined');

reset role;
select pg_temp.assert_true((select count(*)=0 from private.open_mat_waitlist),'both members are off the list');
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000041',true);
select public.command('set_open_mat_waitlist','{"joined":true}',gen_random_uuid());
reset role;
select pg_temp.assert_true((select count(*)=1 from private.open_mat_waitlist where user_id='00000000-0000-0000-0000-000000000041'),'rejoined');
rollback;
