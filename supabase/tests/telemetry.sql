begin;
create function pg_temp.assert(ok boolean,msg text) returns void language plpgsql as $$ begin if ok is distinct from true then raise exception 'ASSERT: %',msg; end if; end $$;
create function pg_temp.event(n text,eid uuid default gen_random_uuid(),props jsonb default '{}',a uuid default '99990000-0000-0000-0000-000000000001') returns jsonb language sql as $$
select jsonb_build_object('name',n,'event_id',eid,'anonymous_id',a,'session_id','99990000-0000-0000-0000-000000000002','schema_version',1,'occurred_at',now(),'app_version','test','environment','production','platform','ios','screen','welcome','properties',props) $$;
insert into auth.users(id) values('99990000-0000-0000-0000-00000000000a'),('99990000-0000-0000-0000-00000000000b');
select public.telemetry_ingest(jsonb_build_array(pg_temp.event('app_opened','99990000-0000-0000-0000-000000000010', '{"email":"do-not-store","note":"private","error_code":"raw_secret"}')));
select public.telemetry_ingest(jsonb_build_array(pg_temp.event('app_opened','99990000-0000-0000-0000-000000000010')));
select pg_temp.assert((select count(*)=1 from private.telemetry_events),'event_id dedupe');
select pg_temp.assert((select properties='{"error_code":"unknown"}'::jsonb from private.telemetry_events limit 1),'privacy property allowlist');
select public.telemetry_ingest(jsonb_build_array(pg_temp.event('auth_succeeded')));
select pg_temp.assert((select count(*)=0 from private.telemetry_events where name='auth_succeeded'),'anonymous cannot emit auth success');
select set_config('request.jwt.claim.sub','99990000-0000-0000-0000-00000000000a',true);
select public.telemetry_ingest(jsonb_build_array(pg_temp.event('auth_succeeded',props:='{"auth_mode":"interactive","auth_provider":"google"}')));
select pg_temp.assert((select count(*)=1 from private.telemetry_identities),'identity linked once');
select pg_temp.assert((select count(*)=1 from private.telemetry_firsts where person='u:99990000-0000-0000-0000-00000000000a' and name='app_opened'),'anonymous first open migrated');
select set_config('request.jwt.claim.sub','99990000-0000-0000-0000-00000000000b',true);
select public.telemetry_ingest(jsonb_build_array(pg_temp.event('navigation_clicked',props:='{"tab_id":"training"}')));
select pg_temp.assert((select count(*)=0 from private.telemetry_events where name='navigation_clicked'),'different account cannot claim old segment');
-- Caller must not be able to fabricate committed successes.
select public.telemetry_ingest(jsonb_build_array(pg_temp.event('training_session_created',props:='{"training_session_id":"fake"}',a:='99990000-0000-0000-0000-000000000003')));
select pg_temp.assert((select count(*)=0 from private.telemetry_events where name='training_session_created'),'frontend cannot fabricate saved records');
select set_config('request.jwt.claim.sub','99990000-0000-0000-0000-00000000000a',true);
select public.command('save_profile','{"name":"Telemetry test","belt":"white"}','99990000-0000-0000-0000-000000000020');
create temporary table saved_result(result jsonb);
insert into saved_result select public.telemetry_command('create_session',jsonb_build_object('title','Test training','starts_at',now()+interval '1 day','timezone','UTC','venue','test'), '99990000-0000-0000-0000-000000000021',pg_temp.event('context')||'{"consent":true}');
select public.telemetry_command('create_session',jsonb_build_object('title','Test training','starts_at',now()+interval '1 day','timezone','UTC','venue','test'), '99990000-0000-0000-0000-000000000021',pg_temp.event('context')||'{"consent":true}');
select pg_temp.assert((select count(*)=1 from private.telemetry_events where name='training_session_created'),'saved session retry counted once');
select pg_temp.assert((select count(*)=1 from private.telemetry_events e join saved_result s on e.properties->>'training_session_id'=s.result->>'id' where properties->>'creation_attempt_id'='99990000-0000-0000-0000-000000000021'),'attempt correlated to record');
select public.telemetry_command('create_quick_log',jsonb_build_object('id','99990000-0000-0000-0000-000000000022','logged_on',current_date,'timezone','UTC'), '99990000-0000-0000-0000-000000000023',pg_temp.event('context')||'{"consent":true}');
select public.telemetry_command('create_quick_log',jsonb_build_object('id','99990000-0000-0000-0000-000000000022','logged_on',current_date,'timezone','UTC'), '99990000-0000-0000-0000-000000000023',pg_temp.event('context')||'{"consent":true}');
select pg_temp.assert((select count(*)=1 from private.telemetry_events where name='quick_log_created'),'quick log retry counted once');
select pg_temp.assert(public.telemetry_command('create_quick_log','{"id":"99990000-0000-0000-0000-000000000024","logged_on":"2999-01-01","timezone":"UTC"}','99990000-0000-0000-0000-000000000025',pg_temp.event('context')||'{"consent":true}') ? '_telemetry_error','backend save failure returns original caller error');
select public.telemetry_command('create_quick_log','{"id":"99990000-0000-0000-0000-000000000024","logged_on":"2999-01-01","timezone":"UTC"}','99990000-0000-0000-0000-000000000025',pg_temp.event('context')||'{"consent":true}');
select pg_temp.assert((select count(*)=1 from private.telemetry_events where name='quick_log_failed' and source='backend'),'backend failures persist and retry-deduplicate');
select pg_temp.assert((select count(*)=1 from private.telemetry_events where name='quick_log_created'),'failed save has no success event');
-- A malformed optional event does not block the business save; outbox is durable.
select public.telemetry_command('create_session',jsonb_build_object('title','Bad telemetry context','starts_at',now()+interval '1 day','timezone','UTC','venue','test'),gen_random_uuid(),'{"consent":true,"anonymous_id":"bad-uuid","environment":"production"}');
select pg_temp.assert((select count(*)=3 from private.telemetry_outbox),'outbox survives telemetry failure');
select private.telemetry_reconcile();
-- Reporting requires server-owned admin membership.
do $$begin
 begin perform public.telemetry_report_page(); raise exception 'Expected access denial';
 exception when insufficient_privilege then null; end;
end $$;
insert into private.telemetry_admins values('99990000-0000-0000-0000-00000000000a');
select pg_temp.assert(jsonb_array_length(public.telemetry_report_page()->'events')>0,'admin report works');
select pg_temp.assert((select count(distinct e->>'person')=1 from jsonb_array_elements(public.telemetry_report_page()->'events')e),'anonymous and authenticated resolve to one person');
insert into private.telemetry_exclusions values('99990000-0000-0000-0000-00000000000a','test');
select pg_temp.assert(jsonb_array_length(public.telemetry_report_page()->'events')=0,'test account excluded retroactively');
delete from private.telemetry_exclusions;
-- Developer traffic must not enter production.
select public.telemetry_ingest(jsonb_build_array(pg_temp.event('navigation_clicked',props:='{"tab_id":"stats"}')||'{"environment":"development"}'));
select pg_temp.assert((select count(*)=0 from private.telemetry_events where name='navigation_clicked'),'development excluded');
-- Withdrawal erases linked anonymous history, markers and the durable outbox.
select public.telemetry_consent(false,'99990000-0000-0000-0000-000000000001');
select pg_temp.assert((select count(*)=0 from private.telemetry_events),'withdrawal erases events');
select pg_temp.assert((select count(*)=0 from private.telemetry_firsts),'withdrawal erases firsts');
select pg_temp.assert((select count(*)=0 from private.telemetry_outbox),'withdrawal erases outbox');
select public.telemetry_ingest(jsonb_build_array(pg_temp.event('app_opened')));
select pg_temp.assert((select count(*)=0 from private.telemetry_events),'in-flight events respect opt-out');
select public.telemetry_consent(true,'99990000-0000-0000-0000-000000000001');
select public.telemetry_ingest(jsonb_build_array(pg_temp.event('app_opened')));
select pg_temp.assert((select count(*)=1 from private.telemetry_events),'can opt in again');
-- Deleting auth identity also deletes pre-auth activity and lifetime markers.
select public.erase_social_account('99990000-0000-0000-0000-00000000000a');
delete from auth.users where id='99990000-0000-0000-0000-00000000000a';
select pg_temp.assert((select count(*)=0 from private.telemetry_events),'account deletion erases linked anonymous events');
select pg_temp.assert((select count(*)=0 from private.telemetry_firsts),'account deletion erases markers');
-- Retention uses server receipt time, and does not erase lifetime activation markers.
insert into private.telemetry_events(event_id,name,occurred_at,received_at,anonymous_id,app_version,platform,environment,screen,source)
values(gen_random_uuid(),'app_opened',now()-interval '181 days',now()-interval '181 days',gen_random_uuid(),'test','ios','production','welcome','frontend');
select private.telemetry_purge();
select pg_temp.assert((select count(*)=0 from private.telemetry_events),'180-day retention cleanup');
set local role authenticated;
do $$begin
 begin perform count(*) from private.telemetry_events; raise exception 'Expected raw access denial';
 exception when insufficient_privilege then null; end;
end $$;
reset role;
-- An already-excluded member must still resolve their pre-sign-in history.
select set_config('request.jwt.claim.sub','',true);
select public.telemetry_ingest(jsonb_build_array(pg_temp.event('app_opened',a:='99990000-0000-0000-0000-000000000030')));
insert into private.telemetry_exclusions values('99990000-0000-0000-0000-00000000000b','internal');
insert into private.telemetry_admins values('99990000-0000-0000-0000-00000000000b');
select set_config('request.jwt.claim.sub','99990000-0000-0000-0000-00000000000b',true);
select public.telemetry_ingest(jsonb_build_array(pg_temp.event('auth_succeeded',props:='{"auth_mode":"interactive"}',a:='99990000-0000-0000-0000-000000000030')));
select pg_temp.assert(exists(select 1 from private.telemetry_identities where anonymous_id='99990000-0000-0000-0000-000000000030' and user_id='99990000-0000-0000-0000-00000000000b'),'excluded member still links anonymous segment');
select pg_temp.assert((select count(*)=1 from private.telemetry_events),'excluded auth event is not recorded');
select pg_temp.assert(jsonb_array_length(public.telemetry_report_page()->'events')=0,'pre-sign-in activity excluded from reports');
select pg_temp.assert(not exists(select 1 from jsonb_array_elements(public.telemetry_report_page()->'firsts') f where f->>'person'='a:99990000-0000-0000-0000-000000000030'),'anonymous first-use marker excluded too');
select public.telemetry_consent(false,'99990000-0000-0000-0000-000000000030');
select public.telemetry_ingest(jsonb_build_array(pg_temp.event('app_opened',a:='99990000-0000-0000-0000-000000000030')));
select pg_temp.assert(not exists(select 1 from private.telemetry_identities where user_id='99990000-0000-0000-0000-00000000000b'),'late excluded batch cannot revive withdrawn identity');
rollback;
