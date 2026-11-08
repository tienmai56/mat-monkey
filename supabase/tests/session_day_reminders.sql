\set ON_ERROR_STOP on
begin;
create function pg_temp.assert_true(value boolean,message text) returns void language plpgsql as $$ begin if value is distinct from true then raise exception 'Assertion failed: %',message; end if; end $$;
create function pg_temp.fails(statement text) returns boolean language plpgsql as $$ begin execute statement; return false; exception when others then return true; end $$;
create function pg_temp.reminders(who uuid) returns bigint language sql as $$ select count(*) from public.notifications n join public.notification_outbox o on o.id=n.id where n.recipient=who and n.kind='session_today' $$;
-- 51 host (LA), 52 going (LA), 53 going (Tokyo), 54 invited only, 55 declined.
insert into auth.users values('00000000-0000-0000-0000-000000000051'),('00000000-0000-0000-0000-000000000052'),('00000000-0000-0000-0000-000000000053'),('00000000-0000-0000-0000-000000000054'),('00000000-0000-0000-0000-000000000055');
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000051',true);
select public.command('save_profile','{"name":"Host","timezone":"America/Los_Angeles"}',gen_random_uuid());
select public.command('friend_token','{}',gen_random_uuid())->>'token' as token \gset
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000052',true);
select public.command('save_profile','{"name":"Local","timezone":"America/Los_Angeles"}',gen_random_uuid());
select public.command('redeem_friend',jsonb_build_object('token',:'token'),gen_random_uuid());
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000053',true);
select public.command('save_profile','{"name":"Traveler","timezone":"Asia/Tokyo"}',gen_random_uuid());
select public.command('redeem_friend',jsonb_build_object('token',:'token'),gen_random_uuid());
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000054',true);
select public.command('save_profile','{"name":"Maybe","timezone":"America/Los_Angeles"}',gen_random_uuid());
select public.command('redeem_friend',jsonb_build_object('token',:'token'),gen_random_uuid());
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000055',true);
select public.command('save_profile','{"name":"Nope","timezone":"America/Los_Angeles"}',gen_random_uuid());
select public.command('redeem_friend',jsonb_build_object('token',:'token'),gen_random_uuid());

-- Open mat, Thursday March 14 2030 at 6:30 PM in Los Angeles (01:30 UTC Friday).
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000051',true);
select public.command('create_session',jsonb_build_object('title','Open mat','venue','Atos SF','timezone','America/Los_Angeles','starts_at','2030-03-15T01:30:00Z','invited',jsonb_build_array('00000000-0000-0000-0000-000000000052','00000000-0000-0000-0000-000000000053','00000000-0000-0000-0000-000000000054','00000000-0000-0000-0000-000000000055')),gen_random_uuid())->>'id' as sid \gset
-- A cancelled session the same evening never reminds anyone.
select public.command('create_session',jsonb_build_object('title','Cancelled roll','venue','Atos SF','timezone','America/Los_Angeles','starts_at','2030-03-15T02:30:00Z'),gen_random_uuid())->>'id' as cancelled \gset
select public.command('cancel_session',jsonb_build_object('session_id',:'cancelled'),gen_random_uuid());
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000052',true);
select public.command('set_rsvp',jsonb_build_object('session_id',:'sid','rsvp','going'),gen_random_uuid());
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000053',true);
select public.command('set_rsvp',jsonb_build_object('session_id',:'sid','rsvp','going'),gen_random_uuid());
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000055',true);
select public.command('set_rsvp',jsonb_build_object('session_id',:'sid','rsvp','declined'),gen_random_uuid());

-- Clients can't queue reminders themselves.
select pg_temp.assert_true(pg_temp.fails($q$select public.queue_session_day_reminders()$q$),'members cannot run the reminder job');
reset role;

-- Midnight in LA is too early; 12:01 AM queues for the host and the local guest only.
select pg_temp.assert_true(public.queue_session_day_reminders('2030-03-14T07:00:59Z')=0,'nothing before 12:01 AM');
select pg_temp.assert_true(public.queue_session_day_reminders('2030-03-14T07:01:00Z')=2,'12:01 AM in LA queues two reminders');
select pg_temp.assert_true(pg_temp.reminders('00000000-0000-0000-0000-000000000051')=1,'the host is reminded');
select pg_temp.assert_true(pg_temp.reminders('00000000-0000-0000-0000-000000000052')=1,'a guest who is going is reminded');
select pg_temp.assert_true(pg_temp.reminders('00000000-0000-0000-0000-000000000054')=0,'an unanswered invitation is not');
select pg_temp.assert_true(pg_temp.reminders('00000000-0000-0000-0000-000000000055')=0,'a declined guest is not');
select pg_temp.assert_true(pg_temp.reminders('00000000-0000-0000-0000-000000000053')=0,'Tokyo is still on the day before the session');

-- Every minute after is a no-op: one push per session per day.
select pg_temp.assert_true(public.queue_session_day_reminders('2030-03-14T07:02:00Z')=0,'reruns do not repeat a reminder');
select pg_temp.assert_true(public.queue_session_day_reminders('2030-03-14T07:45:00Z')=0,'catch-up runs do not repeat a reminder');

-- The push carries the name, time in the member's timezone, the gym and a quip.
select pg_temp.assert_true((select title='Today: Open mat' and message like '6:30 PM at Atos SF. %' and length(message)>length('6:30 PM at Atos SF. ')
 and entity_id=:'sid'::uuid and actor is null from public.notifications where recipient='00000000-0000-0000-0000-000000000052' and kind='session_today'),'reminder shows name, time, gym and a quip');
select pg_temp.assert_true((select count(distinct message)=1 from public.notifications where kind='session_today' and entity_id=:'sid'::uuid),'everyone going gets the same quip');

-- Tokyo gets theirs at 12:01 AM Tokyo time on Friday, with the Tokyo clock time.
select pg_temp.assert_true(public.queue_session_day_reminders('2030-03-14T15:01:00Z')=1,'12:01 AM in Tokyo queues the traveler');
select pg_temp.assert_true((select message like '10:30 AM at Atos SF. %' from public.notifications where recipient='00000000-0000-0000-0000-000000000053' and kind='session_today'),'time is shown in the member''s timezone');

-- A session added after the window doesn't send a late reminder.
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000051',true);
select public.command('create_session',jsonb_build_object('title','Late add','venue','Atos SF','timezone','America/Los_Angeles','starts_at','2030-03-15T03:00:00Z'),gen_random_uuid());
reset role;
select pg_temp.assert_true(public.queue_session_day_reminders('2030-03-14T09:00:00Z')=0,'no reminder after 1 AM');

-- Push-only: members never see them in the list or the snapshot.
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000052',true);
select pg_temp.assert_true((select count(*)=0 from public.notifications where kind='session_today'),'reminders are hidden from members');
select pg_temp.assert_true((select not exists(select 1 from jsonb_array_elements(public.snapshot()->'notifications') e where e->>'kind'='session_today')),'snapshot leaves them out');
select pg_temp.assert_true((select count(*)>0 from public.notifications),'other notifications still show');
reset role;
-- Fixed ID: the LA and Tokyo local dates hash to different quips before the fix.
insert into public.sessions(id,organizer,title,starts_at,timezone,venue)
 select '10000000-0000-0000-0000-000000008001',organizer,title,starts_at,timezone,venue
 from public.sessions where id=:'sid'::uuid;
insert into public.session_participants(session_id,user_id,rsvp)
 select '10000000-0000-0000-0000-000000008001',user_id,rsvp
 from public.session_participants where session_id=:'sid'::uuid;
select public.queue_session_day_reminders('2030-03-14T07:01:00Z');
select public.queue_session_day_reminders('2030-03-14T15:01:00Z');
select pg_temp.assert_true((select count(*)=3 and count(distinct split_part(message,'Atos SF. ',2))=1
 from public.notifications where kind='session_today' and entity_id='10000000-0000-0000-0000-000000008001'),
 'LA and Tokyo receive the same quip despite different local session dates');
rollback;
