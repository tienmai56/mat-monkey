\set ON_ERROR_STOP on
begin;
create function pg_temp.assert_retained(value boolean,message text) returns void language plpgsql as $$
begin if value is distinct from true then raise exception 'Retirement assertion failed: %',message; end if; end $$;

insert into auth.users(id) values ('00000000-0000-0000-0000-000000009101');
insert into public.profiles(id,name) values ('00000000-0000-0000-0000-000000009101','Retirement test');
insert into public.sessions(id,organizer,title,starts_at,timezone,venue,status) values
 ('10000000-0000-0000-0000-000000009101','00000000-0000-0000-0000-000000009101','Old planned training',now()-interval '4 days','UTC','Gym','planned'),
 ('10000000-0000-0000-0000-000000009102','00000000-0000-0000-0000-000000009101','Old completed training',now()-interval '4 days','UTC','Gym','completed');
insert into public.session_participants(session_id,user_id,rsvp,attended)
select id,organizer,'going',true from public.sessions where organizer='00000000-0000-0000-0000-000000009101';
insert into public.media_assets(id,owner,session_id,object_key,state) values
 ('20000000-0000-0000-0000-000000009101','00000000-0000-0000-0000-000000009101','10000000-0000-0000-0000-000000009101','retirement/saved-photo','ready');

select pg_temp.assert_retained(private.purge_expired_unshared_training(now())=0,'legacy cleanup must be a no-op');
select pg_temp.assert_retained(private.purge_expired_unshared_training(now()+interval '1 year')=0,'future invocations cannot purge history');
select pg_temp.assert_retained((select count(*)=2 from public.sessions where organizer='00000000-0000-0000-0000-000000009101'),'planned and completed history survives');
select pg_temp.assert_retained((select count(*)=2 from public.session_participants where user_id='00000000-0000-0000-0000-000000009101' and attended),'rhythm attendance survives');
select pg_temp.assert_retained(exists(select 1 from public.media_assets where object_key='retirement/saved-photo'),'unpublished saved media survives');
select pg_temp.assert_retained(not exists(select 1 from public.session_media_deletions where object_key='retirement/saved-photo'),'retirement never queues storage deletion');
select pg_temp.assert_retained(not has_function_privilege('anon','private.purge_expired_unshared_training(timestamptz)','EXECUTE'),'anonymous access stays revoked');
select pg_temp.assert_retained(not has_function_privilege('authenticated','private.purge_expired_unshared_training(timestamptz)','EXECUTE'),'member access stays revoked');
rollback;
