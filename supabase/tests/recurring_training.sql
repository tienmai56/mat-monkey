\set ON_ERROR_STOP on
begin;
create function pg_temp.assert_true(value boolean,message text) returns void language plpgsql as $$ begin if value is distinct from true then raise exception 'Assertion failed: %',message; end if; end $$;
create function pg_temp.fails(statement text) returns boolean language plpgsql as $$ begin execute statement; return false; exception when others then return true; end $$;
insert into auth.users(id) values
 ('00000000-0000-0000-0000-000000000091'),('00000000-0000-0000-0000-000000000092');
insert into public.profiles(id,name) select id,'Repeating partner' from auth.users where right(id::text,2) in ('91','92');
insert into public.friendships(a,b,timezone) values
 ('00000000-0000-0000-0000-000000000091','00000000-0000-0000-0000-000000000092','America/Los_Angeles');
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000091',true);
select set_config('test.repeat_payload',jsonb_build_object('title','Saturday rolls','venue','Home gym','note','Same focus',
 'timezone','America/Los_Angeles','starts_at',((now() at time zone 'America/Los_Angeles')::date+1+time '10:00') at time zone 'America/Los_Angeles','interval_weeks',1,
 'invited',jsonb_build_array('00000000-0000-0000-0000-000000000092'))::text,true);
select gen_random_uuid() as attempt \gset
select public.command('create_recurring_session',current_setting('test.repeat_payload')::jsonb,:'attempt')->>'series_id' as series \gset
select public.command('create_recurring_session',current_setting('test.repeat_payload')::jsonb,:'attempt');
select pg_temp.assert_true((select count(*)=5 from public.sessions where series_id=:'series'),'one month of weekly occurrences; retry creates no duplicates');
select pg_temp.assert_true((select bool_and((starts_at at time zone timezone)::time='10:00'::time) from public.sessions where series_id=:'series'),'10 AM survives spring daylight saving');
select pg_temp.assert_true((select count(*)=5 from public.session_participants p join public.sessions s on s.id=p.session_id where s.series_id=:'series' and p.user_id='00000000-0000-0000-0000-000000000092' and rsvp='invited'),'each occurrence starts with a pending RSVP');
select public.command('create_recurring_session',current_setting('test.repeat_payload')::jsonb||jsonb_build_object('interval_weeks',2,'ends_on',((now() at time zone 'America/Los_Angeles')::date+15)::text),gen_random_uuid())->>'series_id' as bounded \gset
select pg_temp.assert_true((select count(*)=2 from public.sessions where series_id=:'bounded'),'fortnightly end date is inclusive');
select set_config('test.series',:'series',true);
select pg_temp.assert_true(pg_temp.fails($q$select public.command('create_recurring_session',current_setting('test.repeat_payload')::jsonb||jsonb_build_object('ends_on',current_date-1),gen_random_uuid())$q$),'end before start rejected');
select pg_temp.assert_true(pg_temp.fails($q$select public.command('create_recurring_session',current_setting('test.repeat_payload')::jsonb||jsonb_build_object('starts_at',now()-interval '1 hour'),gen_random_uuid())$q$),'past repeat rejected');
select pg_temp.assert_true(pg_temp.fails($q$select public.command('create_recurring_session',current_setting('test.repeat_payload')::jsonb||'{"interval_weeks":0}',gen_random_uuid())$q$),'zero interval rejected');
select pg_temp.assert_true(pg_temp.fails($q$select public.materialize_recurring_training()$q$),'members cannot invoke privileged worker');
select pg_temp.assert_true(pg_temp.fails($q$select * from private.training_series$q$),'repeat templates stay private');
select pg_temp.assert_true(pg_temp.fails($q$select * from private.training_series_acceptances$q$),'series acceptances stay private');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000092',true);
select pg_temp.assert_true((select count(*)=1 from jsonb_array_elements(private.invitation_previews()) preview
 where preview->>'series_id'=current_setting('test.series')),'one pending invitation preview represents a recurring series');
select pg_temp.assert_true((select preview->>'id'=(select id::text from public.sessions where series_id=:'series' order by starts_at,id limit 1)
 from jsonb_array_elements(private.invitation_previews()) preview
 where preview->>'series_id'=current_setting('test.series')),'the series invitation opens its earliest occurrence');
select pg_temp.assert_true(pg_temp.fails($q$select public.command('stop_recurring_session',jsonb_build_object('series_id',current_setting('test.series')),gen_random_uuid())$q$),'a guest cannot stop the series');
select public.command('set_rsvp',jsonb_build_object('session_id',(select id from public.sessions where series_id=:'series' order by starts_at limit 1),'rsvp','going'),gen_random_uuid());
select pg_temp.assert_true((select count(*)=0 from jsonb_array_elements(private.invitation_previews()) preview
 where preview->>'series_id'=current_setting('test.series')),'an accepted recurring series has no pending invitation card');
reset role;
select pg_temp.assert_true((select count(*)=1 from public.notifications n join public.sessions s on s.id=n.entity_id where s.series_id=:'series' and kind='invite' and recipient='00000000-0000-0000-0000-000000000092'),'one series creates one in-app invitation');
select pg_temp.assert_true(not exists(select 1 from public.session_participants p join public.sessions s on s.id=p.session_id where s.series_id=:'series' and p.user_id='00000000-0000-0000-0000-000000000092' and p.rsvp<>'going'),'accepting one occurrence accepts every materialized date');
-- A cron retry replenishes once; cancellations remain cancelled and RSVPs stay put.
select public.materialize_recurring_training(now()+interval '22 days');
select count(*) as before_retry from public.sessions where series_id=:'series' \gset
select public.materialize_recurring_training(now()+interval '22 days');
select pg_temp.assert_true((select count(*)=:before_retry from public.sessions where series_id=:'series'),'worker retries do not duplicate occurrences');
select pg_temp.assert_true(not exists(select 1 from public.sessions s left join public.session_participants p on p.session_id=s.id and p.user_id='00000000-0000-0000-0000-000000000092' where s.series_id=:'series' and (p.user_id is null or p.rsvp<>'going')),'new occurrences inherit the series acceptance');
select pg_temp.assert_true((select count(*)=1 from public.notifications n join public.sessions s on s.id=n.entity_id where s.series_id=:'series' and kind='invite' and recipient='00000000-0000-0000-0000-000000000092'),'replenishing the series sends no new invitation');
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000091',true);
select public.command('cancel_session',jsonb_build_object('session_id',(select id from public.sessions where series_id=:'series' order by starts_at desc limit 1)),gen_random_uuid());
reset role;
select public.materialize_recurring_training(now()+interval '22 days');
select pg_temp.assert_true((select count(*)=1 from public.sessions where series_id=:'series' and status='cancelled'),'worker does not resurrect a deleted occurrence');
-- Compare against the actual materialization boundary. The last existing class
-- can be at 10 AM on the horizon date, several hours after the worker's test clock.
select max(starts_at) as before_unfollow from public.sessions where series_id=:'series' \gset
-- Unfollowing removes the invitee from later occurrences, without changing history.
update public.friendships set active=false where a='00000000-0000-0000-0000-000000000091';
select public.materialize_recurring_training(now()+interval '50 days');
select pg_temp.assert_true(exists(select 1 from public.sessions where series_id=:'series' and starts_at>:'before_unfollow'::timestamptz),'worker creates new occurrences after unfollow');
select pg_temp.assert_true(not exists(select 1 from public.session_participants p join public.sessions s on s.id=p.session_id
 where s.series_id=:'series' and s.starts_at>:'before_unfollow'::timestamptz and p.user_id='00000000-0000-0000-0000-000000000092'),'future dates respect unfollowing');
update public.sessions set starts_at=now()-interval '1 hour' where id=(select id from public.sessions where series_id=:'series' order by starts_at limit 1);
set local role authenticated;
select public.command('stop_recurring_session',jsonb_build_object('series_id',:'series'),gen_random_uuid());
select pg_temp.assert_true(not exists(select 1 from public.sessions where series_id=:'series' and status='planned' and starts_at>now()),'stopping cancels all future occurrences');
select pg_temp.assert_true(exists(select 1 from public.sessions where series_id=:'series' and status='planned' and starts_at<now()),'stopping preserves past training');
reset role;
select count(*) as after_stop from public.sessions where series_id=:'series' \gset
select public.materialize_recurring_training(now()+interval '85 days');
select pg_temp.assert_true((select count(*)=:after_stop from public.sessions where series_id=:'series'),'stopped rule never replenishes');
-- Fixed historic fixtures test both clock changes independently of the test date.
insert into private.training_series(organizer,template,timezone,local_time,starts_on,next_on,interval_weeks)
values('00000000-0000-0000-0000-000000000091',current_setting('test.repeat_payload')::jsonb||'{"starts_at":"2027-03-07T18:00:00Z"}',
 'America/Los_Angeles','10:00','2027-03-07','2027-03-07',1) returning id as spring \gset
select private.extend_training_series(:'spring','2027-03-06T00:00:00Z');
select pg_temp.assert_true((select starts_at='2027-03-14T17:00:00Z' from public.sessions where series_id=:'spring' and series_occurs_on='2027-03-14'),'spring DST keeps 10 AM');
insert into private.training_series(organizer,template,timezone,local_time,starts_on,next_on,interval_weeks)
values('00000000-0000-0000-0000-000000000091',current_setting('test.repeat_payload')::jsonb||'{"starts_at":"2027-10-31T17:00:00Z"}',
 'America/Los_Angeles','10:00','2027-10-31','2027-10-31',1) returning id as fall \gset
select private.extend_training_series(:'fall','2027-10-30T00:00:00Z');
select pg_temp.assert_true((select starts_at='2027-11-07T18:00:00Z' from public.sessions where series_id=:'fall' and series_occurs_on='2027-11-07'),'fall DST keeps 10 AM');
set local role anon;
select pg_temp.assert_true(pg_temp.fails($q$select public.command('create_recurring_session',current_setting('test.repeat_payload')::jsonb,gen_random_uuid())$q$),'anonymous calls rejected');
rollback;
