\set ON_ERROR_STOP on
begin;
create function pg_temp.assert_true(value boolean,message text) returns void language plpgsql as $$ begin if value is distinct from true then raise exception 'Contact matching assertion failed: %',message; end if; end $$;
create function pg_temp.fails(statement text) returns boolean language plpgsql as $$ begin execute statement; return false; exception when others then return true; end $$;

-- 1101 checks contacts. 1102 is findable by default. 1103 opted back out.
-- 1104 turned it on, then changed number. 1105 blocked 1101. 1106 never confirmed.
-- 1107 has no profile yet.
insert into auth.users(id,phone,phone_confirmed_at) values
('00000000-0000-0000-0000-000000001101','15550001101',now()),
('00000000-0000-0000-0000-000000001102','15550001102',now()),
('00000000-0000-0000-0000-000000001103','15550001103',now()),
('00000000-0000-0000-0000-000000001104','15550001104',now()),
('00000000-0000-0000-0000-000000001105','447700901105',now()),
('00000000-0000-0000-0000-000000001106','15550001106',null),
('00000000-0000-0000-0000-000000001107','15550001107',now());
insert into public.profiles(id,name,username,belt,gym) values
('00000000-0000-0000-0000-000000001101','Sam Roll','roll_sam','blue','Northside BJJ'),
('00000000-0000-0000-0000-000000001102','Dani Roll','roll_dani','purple','Atlas Grappling'),
('00000000-0000-0000-0000-000000001103','Hidden Roll','roll_hidden','white',''),
('00000000-0000-0000-0000-000000001104','Moved Roll','roll_moved','white',''),
('00000000-0000-0000-0000-000000001105','Blocking Roll','roll_blocks','brown',''),
('00000000-0000-0000-0000-000000001106','Unconfirmed Roll','roll_unconfirmed','white','');
-- Preserve explicit opt-out and changed-number fixtures; 1102 remains the default-on case.
delete from private.phone_discovery where user_id in
 ('00000000-0000-0000-0000-000000001101','00000000-0000-0000-0000-000000001103',
  '00000000-0000-0000-0000-000000001104','00000000-0000-0000-0000-000000001105');
insert into public.blocks values('00000000-0000-0000-0000-000000001105','00000000-0000-0000-0000-000000001101');

select pg_temp.assert_true(not has_function_privilege('anon','public.match_contacts(text[])','EXECUTE')
 and not has_function_privilege('anon','public.set_contact_discovery(boolean)','EXECUTE')
 and not has_function_privilege('anon','public.contact_discovery()','EXECUTE'),'anonymous callers cannot use contact matching');
select pg_temp.assert_true(not has_function_privilege('authenticated','private.phone_digest(text)','EXECUTE')
 and not has_function_privilege('authenticated','private.confirmed_phone(uuid)','EXECUTE')
 and not has_function_privilege('authenticated','private.enable_contact_discovery_for_new_profile()','EXECUTE'),
 'hashing, phone lookup and the profile trigger stay internal');
select pg_temp.assert_true(not (select prosecdef from pg_proc where oid='public.match_contacts(text[])'::regprocedure),'public RPC runs as invoker');
select pg_temp.assert_true(not has_table_privilege('authenticated','private.phone_discovery','SELECT')
 and not has_table_privilege('authenticated','private.contact_key','SELECT'),'hashes and key are unreadable');

set local role authenticated;
select set_config('request.jwt.claim.sub','',true);
select pg_temp.assert_true(pg_temp.fails($q$select public.match_contacts(array['+15550001102'])$q$),'missing identity is rejected');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000001107',true);
select pg_temp.assert_true(pg_temp.fails($q$select public.set_contact_discovery(true)$q$),'a profile is required');

-- Everyone gets the setting; it needs a confirmed number before it can turn on.
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000001106',true);
select pg_temp.assert_true(public.contact_discovery()='{"phone_confirmed":false,"phone_hint":null,"discoverable":false}','unconfirmed status');
select pg_temp.assert_true(pg_temp.fails($q$select public.set_contact_discovery(true)$q$),'an unconfirmed number cannot be found');

select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000001103',true);
select pg_temp.assert_true(public.contact_discovery()='{"phone_confirmed":true,"phone_hint":"1103","discoverable":false}','members can opt back out');

select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000001102',true);
select pg_temp.assert_true(public.contact_discovery()='{"phone_confirmed":true,"phone_hint":"1102","discoverable":true}','a new profile with a confirmed number starts findable');
select pg_temp.assert_true(public.set_contact_discovery(true)->>'discoverable'='true','switching on twice is harmless');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000001104',true);
select public.set_contact_discovery(true);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000001105',true);
select public.set_contact_discovery(true);
reset role;
update auth.users set phone='15550009104' where id='00000000-0000-0000-0000-000000001104';
select pg_temp.assert_true((select count(*)=3 and bool_and(length(phone_hash)=32) and bool_and(position(convert_to('15550001102','UTF8') in phone_hash)=0)
 from private.phone_discovery),'only keyed hashes are stored');
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000001104',true);
select pg_temp.assert_true(public.contact_discovery()->>'discoverable'='false','a changed number needs switching on again');

select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000001101',true);
select pg_temp.assert_true(public.match_contacts(null)='[]' and public.match_contacts('{}')='[]','nothing to check');
select pg_temp.assert_true(public.match_contacts(array['+15550001102',' +15550001102 ','15550001102','+1555','not a number','+15550001101',
 '+15550001103','+15550001104','+447700901105','+15550001106',null]) =
 '[{"id":"00000000-0000-0000-0000-000000001102","gym":"Atlas Grappling","belt":"purple","name":"Dani Roll","phone":"+15550001102","monkey":null,"stripes":0,"username":"roll_dani","monkey_extras":null}]',
 'only findable, confirmed, unblocked members match, once each, with minimal fields');
select pg_temp.assert_true(public.match_contacts(array['+15550009104'])='[]','a member’s new number is not findable until they switch on again');
select pg_temp.assert_true((select jsonb_array_length(public.snapshot()->'follows'))=0,'matching creates no connection');
reset role;
select pg_temp.assert_true(not exists(select 1 from public.friendships where '00000000-0000-0000-0000-000000001101' in (a,b))
 and not exists(select 1 from public.notifications where actor='00000000-0000-0000-0000-000000001101'),'matching is silent');
select pg_temp.assert_true((select sum(numbers)=12 from private.contact_match_log where user_id='00000000-0000-0000-0000-000000001101'),'checks log counts, not numbers');
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000001101',true);

-- A match is outside the circle, so Activity follows it by its username: the same
-- explicit, instant and mutual connection as scanning a code.
select pg_temp.assert_true(pg_temp.fails($q$select public.command('set_follow','{"user_id":"00000000-0000-0000-0000-000000001102","follow":true}',gen_random_uuid())$q$),'matches do not widen circle follows');
select public.command('follow_username','{"username":"roll_dani","user_id":"00000000-0000-0000-0000-000000001102"}',gen_random_uuid());
select pg_temp.assert_true((select jsonb_array_length(public.snapshot()->'follows'))=1,'follow from Activity persists');

-- Switching off removes you from matches straight away.
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000001102',true);
select pg_temp.assert_true(public.set_contact_discovery(false)='{"phone_confirmed":true,"phone_hint":"1102","discoverable":false}','switching off reports hidden');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000001101',true);
select pg_temp.assert_true(public.match_contacts(array['+15550001102'])='[]','switched-off members are not found');

-- Limits bound how many numbers anyone can test.
select pg_temp.assert_true(pg_temp.fails($q$select public.match_contacts(array(select '+1555'||lpad(i::text,7,'0') from generate_series(1,1001) i))$q$),'one check holds at most 1000 numbers');
select public.match_contacts(array(select '+1666'||lpad(i::text,7,'0') from generate_series(1,1000) i)) from generate_series(1,4);
select pg_temp.assert_true(pg_temp.fails($q$select public.match_contacts(array(select '+1777'||lpad(i::text,7,'0') from generate_series(1,1000) i))$q$),'at most 5000 numbers a day');
select pg_temp.assert_true(public.match_contacts(array(select '+1888'||lpad(i::text,7,'0') from generate_series(1,987) i))='[]','the day''s remainder still works');
rollback;
