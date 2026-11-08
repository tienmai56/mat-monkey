\set ON_ERROR_STOP on
begin;
create function pg_temp.assert_true(value boolean,message text) returns void language plpgsql as $$ begin if value is distinct from true then raise exception 'Gym mates assertion failed: %',message; end if; end $$;

-- 1201 asks. 1202 and 1203 train at the same gym, typed differently. 1204 is already
-- 1201's training partner there. 1205 blocked 1201. 1207 trains elsewhere.
-- 1208 has no gym, and neither does 1209.
insert into auth.users(id) select ('00000000-0000-0000-0000-'||lpad(i::text,12,'0'))::uuid from generate_series(1201,1209) i where i<>1206;
insert into public.profiles(id,name,username,belt,gym) values
('00000000-0000-0000-0000-000000001201','Ana Asks','gym_ana','blue','Ralph Gracie'),
('00000000-0000-0000-0000-000000001202','Bea Mate','gym_bea','white','  ralph   GRACIE '),
('00000000-0000-0000-0000-000000001203','Cam Mate','gym_cam','purple','Ralph Gracie'),
('00000000-0000-0000-0000-000000001204','Dee Partner','gym_dee','blue','Ralph Gracie'),
('00000000-0000-0000-0000-000000001205','Eli Blocks','gym_eli','brown','Ralph Gracie'),
('00000000-0000-0000-0000-000000001207','Gus Elsewhere','gym_gus','white','Atlas Grappling'),
('00000000-0000-0000-0000-000000001208','Hal Nogym','gym_hal','white',''),
('00000000-0000-0000-0000-000000001209','Ivy Nogym','gym_ivy','white','   ');
insert into public.friendships(a,b,timezone) values('00000000-0000-0000-0000-000000001201','00000000-0000-0000-0000-000000001204','UTC');
insert into public.blocks values('00000000-0000-0000-0000-000000001205','00000000-0000-0000-0000-000000001201');

select pg_temp.assert_true(not has_function_privilege('anon','public.gym_mates()','EXECUTE'),'anonymous callers cannot list gym mates');
select pg_temp.assert_true(not (select prosecdef from pg_proc where oid='public.gym_mates()'::regprocedure),'public RPC runs as invoker');

set local role authenticated;
select set_config('request.jwt.claim.sub','',true);
select pg_temp.assert_true(public.gym_mates()='[]'::jsonb,'no identity, no gym mates');

select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000001201',true);
select pg_temp.assert_true((select jsonb_agg(x->>'username') from jsonb_array_elements(public.gym_mates()) x)='["gym_bea","gym_cam"]'::jsonb,
 'same gym regardless of case and spacing; never partners, blocks or other gyms');
select pg_temp.assert_true((select array_agg(k order by k) from jsonb_object_keys(public.gym_mates()->0) k)
 =array['belt','gym','id','monkey','monkey_extras','name','stripes','username'],'only the public profile card is returned');
select pg_temp.assert_true(not exists(select 1 from public.profiles where id='00000000-0000-0000-0000-000000001202'),'gym mates stay outside profile RLS');

-- Following someone takes them out of the list.
select public.command('follow_username','{"username":"gym_bea","user_id":"00000000-0000-0000-0000-000000001202"}',gen_random_uuid());
select pg_temp.assert_true((select jsonb_agg(x->>'username') from jsonb_array_elements(public.gym_mates()) x)='["gym_cam"]'::jsonb,'followed people drop out');

-- The blocker doesn't see the person they blocked either.
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000001205',true);
select pg_temp.assert_true(not exists(select 1 from jsonb_array_elements(public.gym_mates()) x where x->>'username'='gym_ana'),'blocks apply both ways');

-- No gym, no suggestions; a blank gym never matches other blank gyms.
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000001208',true);
select pg_temp.assert_true(public.gym_mates()='[]'::jsonb,'an empty gym matches nobody');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000001209',true);
select pg_temp.assert_true(public.gym_mates()='[]'::jsonb,'a blank gym matches nobody');
reset role;
rollback;
