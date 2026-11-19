\set ON_ERROR_STOP on
begin;
create function pg_temp.assert_true(value boolean,message text) returns void language plpgsql as $$ begin if value is distinct from true then raise exception 'Assertion failed: %',message; end if; end $$;
create function pg_temp.fails(statement text) returns boolean language plpgsql as $$ begin execute statement; return false; exception when others then return true; end $$;
-- 51 creator, 52 admin, 53 a training partner of 51 in the same city, 54 a stranger in the same city, 55 elsewhere.
insert into auth.users values('00000000-0000-0000-0000-000000000051'),('00000000-0000-0000-0000-000000000052'),
 ('00000000-0000-0000-0000-000000000053'),('00000000-0000-0000-0000-000000000054'),('00000000-0000-0000-0000-000000000055');
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000051',true);
select public.command('save_profile','{"name":"Natalie","gym":"Ralph Gracie SF","belt":"blue","timezone":"UTC"}',gen_random_uuid());
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000052',true);
select public.command('save_profile','{"name":"Tien","gym":"Atos SF","belt":"purple","timezone":"UTC"}',gen_random_uuid());
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000053',true);
select public.command('save_profile','{"name":"Jamie","gym":"Atos SF","belt":"white","timezone":"UTC"}',gen_random_uuid());
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000054',true);
select public.command('save_profile','{"name":"Stranger","gym":"10th Planet SF","belt":"white","timezone":"UTC"}',gen_random_uuid());
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000055',true);
select public.command('save_profile','{"name":"Far","gym":"Gracie Barra Austin","belt":"white","timezone":"UTC"}',gen_random_uuid());
reset role;
insert into private.app_admins(user_id) values('00000000-0000-0000-0000-000000000052');
-- 51 and 53 are training partners.
insert into public.friendships(a,b,timezone) values('00000000-0000-0000-0000-000000000051','00000000-0000-0000-0000-000000000053','UTC');
set local role authenticated;

-- Nobody reads the tables directly.
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000051',true);
select pg_temp.assert_true(pg_temp.fails($q$select count(*) from public.open_mats$q$),'open mats are not readable directly');
select pg_temp.assert_true(pg_temp.fails($q$select count(*) from private.app_admins$q$),'admins are not readable');

-- Validation.
select pg_temp.assert_true(pg_temp.fails($q$select public.command('submit_open_mat','{"title":"Sat open mat","venue":"Ralph Gracie SF","city":"San Francisco","weekday":6,"starts_minute":660,"ends_minute":600,"timezone":"UTC","style":"both","amenities":[]}',gen_random_uuid())$q$),'ends after it starts');
select pg_temp.assert_true(pg_temp.fails($q$select public.command('submit_open_mat','{"title":"Sat open mat","venue":"Ralph Gracie SF","city":"San Francisco","weekday":6,"starts_minute":660,"ends_minute":780,"timezone":"UTC","style":"both","amenities":["sauna"]}',gen_random_uuid())$q$),'unknown amenity');
select pg_temp.assert_true(pg_temp.fails($q$select public.command('submit_open_mat','{"title":"Sat open mat","venue":"Ralph Gracie SF","city":"San Francisco","weekday":8,"starts_minute":660,"ends_minute":780,"timezone":"UTC","style":"both","amenities":[]}',gen_random_uuid())$q$),'weekday in range');
select pg_temp.assert_true(pg_temp.fails($q$select public.command('submit_open_mat','{"title":"Sat open mat","venue":"Ralph Gracie SF","city":"","weekday":6,"starts_minute":660,"ends_minute":780,"timezone":"UTC","style":"both","amenities":[]}',gen_random_uuid())$q$),'city required');

-- Submit.
create temp table ids(name text primary key, id uuid);
grant all on ids to authenticated;
insert into ids select 'sat',(public.command('submit_open_mat','{"title":"Saturday open mat","venue":"Ralph Gracie SF","city":"San Francisco","weekday":6,"starts_minute":660,"ends_minute":780,"timezone":"America/Los_Angeles","style":"both","amenities":["showers","nogi_loan","nail_clippers","showers"]}',gen_random_uuid())->>'id')::uuid;
select pg_temp.assert_true((select (public.open_mat_board('San Francisco')->'mine'->0->>'status')='in_review'),'creator sees it in review');
select pg_temp.assert_true((select jsonb_array_length(public.open_mat_board('San Francisco')->'live')=0),'not live yet');
select pg_temp.assert_true((select jsonb_array_length(public.open_mat_board('San Francisco')->'mine'->0->'amenities')=3),'amenities are de-duplicated');
select pg_temp.assert_true((select not (public.open_mat_board('San Francisco')->>'admin')::boolean),'creator is not an admin');

-- Admins hear about it; the creator can't review.
reset role;
select pg_temp.assert_true((select count(*)=1 from public.notifications where recipient='00000000-0000-0000-0000-000000000052' and kind='open_mat_review'),'admin notified');
set local role authenticated;
select pg_temp.assert_true(pg_temp.fails($q$select public.command('review_open_mat',jsonb_build_object('id',(select id from ids where name='sat'),'decision','approve'),gen_random_uuid())$q$),'only admins review');

-- Others in the city don't see submissions waiting for review.
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000054',true);
select pg_temp.assert_true((select jsonb_array_length(public.open_mat_board('San Francisco')->'review')=0),'non-admins get no review list');
select pg_temp.assert_true((select jsonb_array_length(public.open_mat_board('san  francisco')->'live')=0),'still not live');

-- The admin sends it back; a note is required.
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000052',true);
select pg_temp.assert_true((select (public.open_mat_board('Austin')->>'admin')::boolean),'admin flag');
select pg_temp.assert_true((select jsonb_array_length(public.open_mat_board('Austin')->'review')=1),'admin sees every submission');
select pg_temp.assert_true(pg_temp.fails($q$select public.command('review_open_mat',jsonb_build_object('id',(select id from ids where name='sat'),'decision','send_back','note','  '),gen_random_uuid())$q$),'note required to send back');
select public.command('review_open_mat',jsonb_build_object('id',(select id from ids where name='sat'),'decision','send_back','note','Saturdays are no-gi only. Can you switch it?'),gen_random_uuid());

select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000051',true);
select pg_temp.assert_true((select (public.open_mat_board('San Francisco')->'mine'->0->>'status')='sent_back'),'sent back');
select pg_temp.assert_true((select (public.open_mat_board('San Francisco')->'mine'->0->>'review_note')='Saturdays are no-gi only. Can you switch it?'),'creator reads the note');
reset role;
select pg_temp.assert_true((select count(*)=1 from public.notifications where recipient='00000000-0000-0000-0000-000000000051' and kind='open_mat_sent_back' and actor is null and title='Your Saturday open mat needs a tweak'),'creator notified with the note');
set local role authenticated;

-- Someone else can't change it; the creator fixes and resends.
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000054',true);
select pg_temp.assert_true(pg_temp.fails($q$select public.command('submit_open_mat',jsonb_build_object('id',(select id from ids where name='sat'),'title','Mine now','venue','X','city','San Francisco','weekday',6,'starts_minute',660,'ends_minute',780,'timezone','UTC','style','nogi','amenities','[]'::jsonb),gen_random_uuid())$q$),'only the creator edits');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000051',true);
select public.command('submit_open_mat',jsonb_build_object('id',(select id from ids where name='sat'),'title','Saturday open mat','venue','Ralph Gracie SF','city','San Francisco','weekday',6,'starts_minute',660,'ends_minute',780,'timezone','America/Los_Angeles','style','nogi','amenities','["showers"]'::jsonb),gen_random_uuid());
select pg_temp.assert_true((select (public.open_mat_board('San Francisco')->'mine'->0->>'status')='in_review'),'back in review');
select pg_temp.assert_true((select (public.open_mat_board('San Francisco')->'mine'->0->>'style')='nogi'),'fix saved');

-- Approve with a note: live for the city, not elsewhere.
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000052',true);
select public.command('review_open_mat',jsonb_build_object('id',(select id from ids where name='sat'),'decision','approve','note','Thanks for adding it!'),gen_random_uuid());
reset role;
select pg_temp.assert_true((select count(*)=1 from public.notifications where recipient='00000000-0000-0000-0000-000000000051' and kind='open_mat_live' and message='Thanks for adding it!'),'approval note reaches the creator');
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000054',true);
select pg_temp.assert_true((select jsonb_array_length(public.open_mat_board(' San  Francisco ')->'live')=1),'live in the same city');
select pg_temp.assert_true((select (public.open_mat_board('San Francisco')->'live'->0->>'review_note')=''),'review notes stay private');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000055',true);
select pg_temp.assert_true((select jsonb_array_length(public.open_mat_board('Austin')->'live')=0),'not in another city');
select pg_temp.assert_true((select jsonb_array_length(public.open_mat_board('')->'live')=0),'no city, no list');

-- Joining: all unblocked attendees are named, including non-partners.
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000054',true);
select public.command('set_open_mat_attendance',jsonb_build_object('id',(select id from ids where name='sat')),gen_random_uuid());
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000053',true);
select public.command('set_open_mat_attendance',jsonb_build_object('id',(select id from ids where name='sat'),'going',true),gen_random_uuid());
select pg_temp.assert_true((select (public.open_mat_board('San Francisco')->'live'->0->>'me_going')::boolean),'going');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000051',true);
select pg_temp.assert_true((select (public.open_mat_board('San Francisco')->'live'->0->>'going_count')::int=2),'two going');
select pg_temp.assert_true((select jsonb_array_length(public.open_mat_board('San Francisco')->'live'->0->'going_ids')=2),'all attendees are named');
select pg_temp.assert_true((select jsonb_array_length(public.open_mat_board('San Francisco')->'live'->0->'going_people')=2),'all attendee profiles included');
select pg_temp.assert_true((select not exists(select 1 from jsonb_array_elements(public.open_mat_board('San Francisco')->'live'->0->'going_people') p where p ? 'phone' or p ? 'email' or p ? 'gym')),'attendee profiles omit private details');
-- Non-partner photos load, while blocking removes both the identity and photo access.
reset role;
insert into storage.objects(bucket_id,name) values('avatars','00000000-0000-0000-0000-000000000054/00000000-0000-0000-0000-000000000054.jpg');
update public.profiles set avatar_key='00000000-0000-0000-0000-000000000054/00000000-0000-0000-0000-000000000054.jpg' where id='00000000-0000-0000-0000-000000000054';
set local role authenticated;
select pg_temp.assert_true((select count(*)=1 from storage.objects where bucket_id='avatars'),'non-partner attendee photo readable');
select pg_temp.assert_true((select (public.open_mat_board('San Francisco')->'live'->0->'going_people') @> '[{"name":"Stranger"}]'::jsonb),'non-partner name is returned');
reset role;
insert into public.blocks(actor,target) values('00000000-0000-0000-0000-000000000051','00000000-0000-0000-0000-000000000054');
set local role authenticated;
select pg_temp.assert_true((select jsonb_array_length(public.open_mat_board('San Francisco')->'live'->0->'going_people')=1),'blocked attendee omitted');
select pg_temp.assert_true((select (public.open_mat_board('San Francisco')->'live'->0->>'going_count')::int=1),'blocked attendee not counted');
select pg_temp.assert_true((select count(*)=0 from storage.objects where bucket_id='avatars'),'blocked attendee photo hidden');
reset role;
delete from public.blocks where actor='00000000-0000-0000-0000-000000000051' and target='00000000-0000-0000-0000-000000000054';
set local role authenticated;

select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000053',true);
select public.command('set_open_mat_attendance',jsonb_build_object('id',(select id from ids where name='sat'),'going',false),gen_random_uuid());
select pg_temp.assert_true((select not (public.open_mat_board('San Francisco')->'live'->0->>'me_going')::boolean),'left');
select pg_temp.assert_true(pg_temp.fails($q$select public.command('set_open_mat_attendance',jsonb_build_object('id',(select id from ids where name='sat'),'going','yes'),gen_random_uuid())$q$),'boolean choice');

-- A live open mat can't be edited by its creator.
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000051',true);
select pg_temp.assert_true(pg_temp.fails($q$select public.command('submit_open_mat',jsonb_build_object('id',(select id from ids where name='sat'),'title','Saturday open mat','venue','Ralph Gracie SF','city','San Francisco','weekday',6,'starts_minute',660,'ends_minute',780,'timezone','UTC','style','both','amenities','[]'::jsonb),gen_random_uuid())$q$),'live ones are locked');

-- Next date: later today until it ends, then next week.
reset role;
select pg_temp.assert_true((select private.open_mat_next_on(m,'2026-11-14 18:00:00+00') from public.open_mats m where id=(select id from ids where name='sat'))='2026-11-14','Saturday 10 AM Pacific is today');
select pg_temp.assert_true((select private.open_mat_next_on(m,'2026-11-14 22:00:00+00') from public.open_mats m where id=(select id from ids where name='sat'))='2026-11-21','after it ends, next week');
select pg_temp.assert_true((select private.open_mat_next_on(m,'2026-11-10 18:00:00+00') from public.open_mats m where id=(select id from ids where name='sat'))='2026-11-14','Tuesday points to Saturday');

-- One-offs: a single date, weekday from that date, parking allowed, gone once it ends.
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000051',true);
select pg_temp.assert_true(pg_temp.fails($q$select public.command('submit_open_mat',jsonb_build_object('title','Holiday open mat','venue','Ralph Gracie SF','city','San Francisco','occurs_on',(current_date-2)::text,'starts_minute',600,'ends_minute',720,'timezone','UTC','style','both','amenities','[]'::jsonb),gen_random_uuid())$q$),'no dates in the past');
select pg_temp.assert_true(pg_temp.fails($q$select public.command('submit_open_mat',jsonb_build_object('title','Holiday open mat','venue','Ralph Gracie SF','city','San Francisco','occurs_on',(current_date+400)::text,'starts_minute',600,'ends_minute',720,'timezone','UTC','style','both','amenities','[]'::jsonb),gen_random_uuid())$q$),'within a year');
insert into ids select 'once',(public.command('submit_open_mat',jsonb_build_object('title','Holiday open mat','venue','Ralph Gracie SF','city','San Francisco','weekday',1,'occurs_on',(current_date+3)::text,'starts_minute',600,'ends_minute',720,'timezone','UTC','style','both','amenities','["parking","showers"]'::jsonb),gen_random_uuid())->>'id')::uuid;
select pg_temp.assert_true((select (b->>'occurs_on')=(current_date+3)::text and (b->>'weekday')::int=extract(isodow from current_date+3)::int and b->'amenities' ? 'parking'
 from jsonb_array_elements(public.open_mat_board('San Francisco')->'mine') b where (b->>'id')::uuid=(select id from ids where name='once')),'one-off saved with its own weekday and parking');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000052',true);
select public.command('review_open_mat',jsonb_build_object('id',(select id from ids where name='once'),'decision','approve'),gen_random_uuid());
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000054',true);
select pg_temp.assert_true((select (b->>'next_on')=(current_date+3)::text from jsonb_array_elements(public.open_mat_board('San Francisco')->'live') b
 where (b->>'id')::uuid=(select id from ids where name='once')),'one-off is live on its date');
select public.command('set_open_mat_attendance',jsonb_build_object('id',(select id from ids where name='once')),gen_random_uuid());
reset role;
select pg_temp.assert_true((select private.open_mat_next_on(m,(current_date+3)::timestamp at time zone 'UTC' + interval '11 hours') from public.open_mats m where id=(select id from ids where name='once'))=current_date+3,'still on during it');
select pg_temp.assert_true((select private.open_mat_next_on(m,(current_date+3)::timestamp at time zone 'UTC' + interval '13 hours') from public.open_mats m where id=(select id from ids where name='once')) is null,'gone once it ends');

-- Organizers see their own live open mats wherever their city lookup lands.
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000051',true);
select pg_temp.assert_true((select exists(select 1 from jsonb_array_elements(public.open_mat_board('Austin')->'live') b where (b->>'id')::uuid=(select id from ids where name='sat'))),'own live open mat shows in any city');

-- Unpublishing: only the organizer; joiners hear about it; it leaves public view.
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000054',true);
select public.command('set_open_mat_attendance',jsonb_build_object('id',(select id from ids where name='sat')),gen_random_uuid());
select pg_temp.assert_true(pg_temp.fails($q$select public.command('unpublish_open_mat',jsonb_build_object('id',(select id from ids where name='sat')),gen_random_uuid())$q$),'only the organizer unpublishes');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000051',true);
select public.command('unpublish_open_mat',jsonb_build_object('id',(select id from ids where name='sat')),gen_random_uuid());
select pg_temp.assert_true((select not exists(select 1 from jsonb_array_elements(public.open_mat_board('San Francisco')->'mine') b where (b->>'id')::uuid=(select id from ids where name='sat'))),'gone from the organizer''s list');
select pg_temp.assert_true(pg_temp.fails($q$select public.command('unpublish_open_mat',jsonb_build_object('id',(select id from ids where name='sat')),gen_random_uuid())$q$),'already unpublished');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000054',true);
select pg_temp.assert_true((select not exists(select 1 from jsonb_array_elements(public.open_mat_board('San Francisco')->'live') b where (b->>'id')::uuid=(select id from ids where name='sat'))),'gone from the city');
select pg_temp.assert_true(pg_temp.fails($q$select public.command('set_open_mat_attendance',jsonb_build_object('id',(select id from ids where name='sat')),gen_random_uuid())$q$),'can''t join an unpublished open mat');
select pg_temp.assert_true((select count(*)=1 from jsonb_array_elements(public.open_mat_board('Austin')->'cancelled') b
 where (b->>'id')::uuid=(select id from ids where name='sat') and b->>'status'='archived'
 and b->>'title'='Saturday open mat' and b->>'next_on' is not null),'recipient sees a cancelled card even after changing city');
select pg_temp.assert_true((select not (b ? 'note' or b ? 'review_note' or b ? 'going_ids' or b ? 'amenities')
 from jsonb_array_elements(public.open_mat_board('')->'cancelled') b where (b->>'id')::uuid=(select id from ids where name='sat')),'cancelled cards expose no details or attendee data');
savepoint cancellation_block;
select public.command('block_user','{"user_id":"00000000-0000-0000-0000-000000000051"}',gen_random_uuid());
select pg_temp.assert_true(jsonb_array_length(public.open_mat_board('San Francisco')->'cancelled')=0,'blocking the organizer hides cancelled cards');
rollback to savepoint cancellation_block;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000053',true);
select pg_temp.assert_true(jsonb_array_length(public.open_mat_board('San Francisco')->'cancelled')=0,'someone who left cannot see the cancelled card');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000055',true);
select pg_temp.assert_true(jsonb_array_length(public.open_mat_board('San Francisco')->'cancelled')=0,'unrelated members cannot see the cancelled card');

select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000052',true);
select pg_temp.assert_true((select not exists(select 1 from jsonb_array_elements(public.open_mat_board('San Francisco')->'review') b where (b->>'id')::uuid=(select id from ids where name='sat'))),'gone from review');
reset role;
select pg_temp.assert_true((select count(*)=1 from public.notifications where recipient='00000000-0000-0000-0000-000000000054' and kind='open_mat_cancelled' and actor='00000000-0000-0000-0000-000000000051'),'the joiner is notified by the organizer');
select pg_temp.assert_true((select count(*)=0 from public.notifications where recipient='00000000-0000-0000-0000-000000000053' and kind='open_mat_cancelled'),'someone who left isn''t');

-- City alerts: one notification per open mat for people whose home gym is in that city.
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000053',true);
select public.command('set_home_city','{"city":"San Francisco"}',gen_random_uuid());
select pg_temp.assert_true((select not (public.command('set_open_mat_alerts','{"enabled":false}',gen_random_uuid())->>'enabled')::boolean),'53 turns alerts off');
select pg_temp.assert_true(pg_temp.fails($q$select public.command('set_open_mat_alerts','{"enabled":"no"}',gen_random_uuid())$q$),'boolean setting');
select pg_temp.assert_true((select not (public.open_mat_board('San Francisco')->>'alerts')::boolean),'the board reports the setting');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000054',true);
select public.command('set_home_city','{"city":" san  francisco "}',gen_random_uuid());
select pg_temp.assert_true((select (public.open_mat_board('San Francisco')->>'home_city')='san  francisco' and (public.open_mat_board('San Francisco')->>'alerts')::boolean),'54 saved a city with alerts on by default');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000055',true);
select public.command('set_home_city','{"city":"Austin"}',gen_random_uuid());
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000051',true);
select public.command('set_home_city','{"city":"San Francisco"}',gen_random_uuid());
insert into ids select 'alert',(public.command('submit_open_mat','{"title":"Friday open mat","venue":"Ralph Gracie SF","city":"San Francisco","weekday":5,"starts_minute":1080,"ends_minute":1200,"timezone":"UTC","style":"nogi","amenities":[]}',gen_random_uuid())->>'id')::uuid;
reset role;
select pg_temp.assert_true((select count(*)=0 from public.notifications where kind='open_mat_nearby'),'nothing before approval');
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000052',true);
select public.command('review_open_mat',jsonb_build_object('id',(select id from ids where name='alert'),'decision','approve'),gen_random_uuid());
select public.command('review_open_mat',jsonb_build_object('id',(select id from ids where name='alert'),'decision','approve','note','Updated note'),gen_random_uuid());
reset role;
select pg_temp.assert_true((select count(*)=1 from public.notifications where kind='open_mat_nearby'),'only 54 hears about it, once');
select pg_temp.assert_true((select recipient='00000000-0000-0000-0000-000000000054' and actor is null and title='New open mat near you'
 and message='Friday open mat at Ralph Gracie SF · Every Friday, 6:00 PM' and entity_id=(select id from ids where name='alert')
 from public.notifications where kind='open_mat_nearby'),'the alert reads well and opens the open mat');
select pg_temp.assert_true((select o.next_attempt=private.daytime_send_at('UTC',n.created_at) from public.notification_outbox o join public.notifications n using(id) where n.kind='open_mat_nearby'),'held to daytime');
select pg_temp.assert_true(private.daytime_send_at('UTC','2026-11-11 21:30+00')='2026-11-12 09:00+00','late evening waits for 9 AM');
select pg_temp.assert_true(private.daytime_send_at('UTC','2026-11-11 06:00+00')='2026-11-11 09:00+00','early morning waits for 9 AM');
select pg_temp.assert_true(private.daytime_send_at('UTC','2026-11-11 14:00+00')='2026-11-11 14:00+00','daytime sends now');
select pg_temp.assert_true(private.daytime_send_at('America/Los_Angeles','2026-11-12 05:00+00')='2026-11-12 17:00+00','9 PM in Los Angeles waits for 9 AM there');
select pg_temp.assert_true((select private.open_mat_when(m) from public.open_mats m where id=(select id from ids where name='once')) like '___, ___ %, 10:00 AM','one-off wording');
rollback;
