\set ON_ERROR_STOP on
begin;
create function pg_temp.assert_true(value boolean,message text) returns void language plpgsql as $$ begin if value is distinct from true then raise exception 'Assertion failed: %',message; end if; end $$;
create function pg_temp.fails(statement text) returns boolean language plpgsql as $$ begin execute statement; return false; exception when others then return true; end $$;
create function pg_temp.reviews(who uuid) returns bigint language sql as $$ select count(*) from public.notifications n join public.notification_outbox o on o.id=n.id where n.recipient=who and n.kind='month_review' $$;
-- 71 Los Angeles, 72 Tokyo, 73 Los Angeles without a device, 74 joined this new month.
insert into auth.users(id,created_at) values
 ('00000000-0000-0000-0000-000000000071','2030-09-01T00:00:00Z'),
 ('00000000-0000-0000-0000-000000000072','2030-09-01T00:00:00Z'),
 ('00000000-0000-0000-0000-000000000073','2030-09-01T00:00:00Z'),
 ('00000000-0000-0000-0000-000000000074','2030-11-01T07:00:00Z');
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000071',true);
select public.command('save_profile','{"name":"Local","timezone":"America/Los_Angeles"}',gen_random_uuid());
select public.command('register_device','{"token":"month-review-la","environment":"sandbox"}',gen_random_uuid());
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000072',true);
select public.command('save_profile','{"name":"Traveler","timezone":"Asia/Tokyo"}',gen_random_uuid());
select public.command('register_device','{"token":"month-review-tokyo","environment":"sandbox"}',gen_random_uuid());
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000073',true);
select public.command('save_profile','{"name":"No phone","timezone":"America/Los_Angeles"}',gen_random_uuid());
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000074',true);
select public.command('save_profile','{"name":"Brand new","timezone":"America/Los_Angeles"}',gen_random_uuid());
select public.command('register_device','{"token":"month-review-new","environment":"sandbox"}',gen_random_uuid());

-- Clients can't queue the announcement themselves.
select pg_temp.assert_true(pg_temp.fails($q$select public.queue_month_reviews()$q$),'members cannot run the month review job');
reset role;

-- Friday November 1 2030. 9:59 AM in LA is too early; 10:00 AM queues the member with a device.
select pg_temp.assert_true(public.queue_month_reviews('2030-11-01T16:59:00Z')=0,'nothing before 10 AM on the 1st');
select pg_temp.assert_true(public.queue_month_reviews('2030-11-01T17:00:00Z')=1,'10 AM in LA queues one announcement');
select pg_temp.assert_true(pg_temp.reviews('00000000-0000-0000-0000-000000000071')=1,'the member with a device is told');
select pg_temp.assert_true(pg_temp.reviews('00000000-0000-0000-0000-000000000073')=0,'a member without a device gets no row');
select pg_temp.assert_true(pg_temp.reviews('00000000-0000-0000-0000-000000000074')=0,'a member who joined this month is not told about last month');
select pg_temp.assert_true(pg_temp.reviews('00000000-0000-0000-0000-000000000072')=0,'Tokyo is already past its window');

-- Reruns inside the hour are no-ops, and the window closes at 11 AM.
select pg_temp.assert_true(public.queue_month_reviews('2030-11-01T17:05:00Z')=0,'reruns do not repeat the announcement');
delete from public.notifications where kind='month_review';
select pg_temp.assert_true(public.queue_month_reviews('2030-11-01T18:00:00Z')=0,'nothing at 11 AM or later');
select pg_temp.assert_true(public.queue_month_reviews('2030-11-02T17:00:00Z')=0,'nothing on the 2nd');

-- The push names last month and the day the review leaves Activity (the 3rd).
select pg_temp.assert_true(public.queue_month_reviews('2030-11-01T17:30:00Z')=1,'a late run inside the hour still queues it');
select pg_temp.assert_true((select title='Your October, rolled up.' and message='The Silverback kept notes all month. Take a look before it''s gone on Sunday.'
 and entity_id is null and actor is null and read_at is not null from public.notifications
 where recipient='00000000-0000-0000-0000-000000000071' and kind='month_review'),'the push names the month and the last day');

-- Tokyo gets its own at 10 AM Tokyo time (01:00 UTC on the 1st).
select pg_temp.assert_true(public.queue_month_reviews('2030-11-01T01:00:00Z')=1,'10 AM in Tokyo queues one announcement');
select pg_temp.assert_true(pg_temp.reviews('00000000-0000-0000-0000-000000000072')=1,'Tokyo is told in its own morning');

-- January reviews December of the year before, and gets its own dedupe key.
select pg_temp.assert_true(public.queue_month_reviews('2031-01-01T18:10:00Z')=2,'the next month queues eligible members, including November sign-ups');
select pg_temp.assert_true((select count(*)=1 from public.notifications where recipient='00000000-0000-0000-0000-000000000071'
 and kind='month_review' and title='Your December, rolled up.'),'January announces December');
select pg_temp.assert_true((select count(*)=1 from public.notifications where recipient='00000000-0000-0000-0000-000000000074'
 and kind='month_review' and title='Your December, rolled up.'),'the new member gets their first review after a full eligible month');

-- Push only: members never see these rows in the in-app list.
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000071',true);
select pg_temp.assert_true((select count(*)=0 from public.notifications where kind in ('month_review','session_today')),'month review rows are hidden from members');
reset role;
rollback;
