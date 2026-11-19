\set ON_ERROR_STOP on
begin;
create function pg_temp.assert_deleted(value boolean,message text) returns void language plpgsql as $$
begin if value is distinct from true then raise exception 'Deletion assertion failed: %',message; end if; end $$;
create function pg_temp.delete_refused(target uuid) returns boolean language plpgsql as $$
begin perform public.command('delete_completed_session',jsonb_build_object('session_id',target),gen_random_uuid()); return false;
exception when others then return true; end $$;
insert into auth.users(id) values ('00000000-0000-0000-0000-000000009001'),('00000000-0000-0000-0000-000000009002');
insert into public.profiles(id,name) select id,'Deletion test' from auth.users where id::text like '%00900_';
insert into public.sessions(id,organizer,title,starts_at,timezone,venue,status) select
 ('10000000-0000-0000-0000-'||lpad(n::text,12,'0'))::uuid,'00000000-0000-0000-0000-000000009001','Delete test',now()-interval '1 hour','UTC','Gym',
 case when n=9003 then 'planned' else 'completed' end from generate_series(9001,9003) n;
insert into public.session_participants(session_id,user_id,rsvp,attended) select s.id,p.id,'going',true from public.sessions s cross join public.profiles p where s.title='Delete test' and p.name='Deletion test';
insert into public.posts(id,session_id,author,title,venue,occurred_at,caption) select id,id,organizer,title,venue,starts_at,'Good rolls' from public.sessions where title='Delete test' and status='completed';
insert into public.media_assets(id,owner,session_id,object_key,state) select
 ('20000000-0000-0000-0000-'||lpad(n::text,12,'0'))::uuid,
 case when n=9001 then '00000000-0000-0000-0000-000000009001'::uuid else '00000000-0000-0000-0000-000000009002'::uuid end,
 '10000000-0000-0000-0000-000000009001','deletion/'||n,case when n=9003 then 'pending' else 'ready' end from generate_series(9001,9003) n;
insert into storage.objects(bucket_id,name) select 'session-photos',object_key from public.media_assets where object_key like 'deletion/%';
insert into public.comments(post_id,author,body) values ('10000000-0000-0000-0000-000000009001','00000000-0000-0000-0000-000000009002','Post reply');
insert into public.session_photo_comments(media_id,author,body) values ('20000000-0000-0000-0000-000000009002','00000000-0000-0000-0000-000000009001','Photo reply');
insert into public.post_likes(post_id,user_id) values ('10000000-0000-0000-0000-000000009001','00000000-0000-0000-0000-000000009002');
insert into public.reports(post_id,reporter,reason) values ('10000000-0000-0000-0000-000000009001','00000000-0000-0000-0000-000000009002','Test report');
insert into public.capabilities(owner,kind,session_id,token_hash,expires_at) values ('00000000-0000-0000-0000-000000009001','session','10000000-0000-0000-0000-000000009001',decode('1234','hex'),now()+interval '1 day');
insert into public.notifications(recipient,actor,kind,entity_id,message,dedupe_key) values ('00000000-0000-0000-0000-000000009002','00000000-0000-0000-0000-000000009001','session_photo','10000000-0000-0000-0000-000000009001','Photo','deletion-test');
insert into public.notification_outbox(id) select id from public.notifications where dedupe_key='deletion-test';
insert into public.quick_logs(user_id,logged_on,timezone) values ('00000000-0000-0000-0000-000000009001',current_date,'UTC');
insert into public.post_participants(post_id,user_id) values ('10000000-0000-0000-0000-000000009001','00000000-0000-0000-0000-000000009002');
insert into public.friendships(id,a,b,timezone) values ('30000000-0000-0000-0000-000000009001','00000000-0000-0000-0000-000000009001','00000000-0000-0000-0000-000000009002','UTC');
insert into public.friendship_session_credits(friendship_id,session_id,week_start) values ('30000000-0000-0000-0000-000000009001','10000000-0000-0000-0000-000000009001',current_date);
insert into public.training_actions(id,actor,session_id,old_status,applied_version,changed_users) values ('40000000-0000-0000-0000-000000009001','00000000-0000-0000-0000-000000009001','10000000-0000-0000-0000-000000009001','planned',1,'{}');
insert into public.log_matches(id,user_id,session_id,action_id,logged_on,logged_at,timezone) values ('50000000-0000-0000-0000-000000009001','00000000-0000-0000-0000-000000009002','10000000-0000-0000-0000-000000009001','40000000-0000-0000-0000-000000009001',current_date,now(),'UTC');
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000009002',true);
select pg_temp.assert_deleted(pg_temp.delete_refused('10000000-0000-0000-0000-000000009001'),'guest cannot delete');
select set_config('request.jwt.claim.sub','',true);
select pg_temp.assert_deleted(pg_temp.delete_refused('10000000-0000-0000-0000-000000009001'),'anonymous cannot delete');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000009001',true);
select pg_temp.assert_deleted(pg_temp.delete_refused('10000000-0000-0000-0000-000000009003'),'planned session cannot use permanent deletion');
select pg_temp.assert_deleted(not has_table_privilege('authenticated','public.session_media_deletions','SELECT'),'storage keys are private');
-- Force a late failure to verify all preceding cleanup rolls back atomically.
reset role;
create function pg_temp.prevent_deletion() returns trigger language plpgsql as $$ begin raise exception 'Test failure'; end $$;
create trigger deletion_test_failure before delete on public.sessions for each row execute function pg_temp.prevent_deletion();
set local role authenticated;
select pg_temp.assert_deleted(pg_temp.delete_refused('10000000-0000-0000-0000-000000009001'),'late failure rejected');
reset role;
select pg_temp.assert_deleted((select count(*)=3 from public.media_assets where object_key like 'deletion/%'),'failure restores media');
select pg_temp.assert_deleted(not exists(select 1 from public.session_media_deletions where object_key like 'deletion/%'),'failure rolls back storage queue');
drop trigger deletion_test_failure on public.sessions;
set local role authenticated;
select gen_random_uuid() as retry_key \gset
select public.command('delete_completed_session','{"session_id":"10000000-0000-0000-0000-000000009001"}',:'retry_key');
select public.command('delete_completed_session','{"session_id":"10000000-0000-0000-0000-000000009001"}',:'retry_key');
reset role;
select pg_temp.assert_deleted(not exists(select 1 from public.sessions where id='10000000-0000-0000-0000-000000009001'),'session hard deleted');
select pg_temp.assert_deleted(not exists(select 1 from public.posts where id='10000000-0000-0000-0000-000000009001'),'memory hard deleted');
select pg_temp.assert_deleted(not exists(select 1 from public.media_assets where object_key like 'deletion/%'),'host, guest and pending media deleted');
select pg_temp.assert_deleted(not exists(select 1 from public.session_photo_comments where body='Photo reply'),'photo replies deleted');
select pg_temp.assert_deleted(not exists(select 1 from public.comments where body='Post reply'),'post replies deleted');
select pg_temp.assert_deleted(not exists(select 1 from public.capabilities where session_id='10000000-0000-0000-0000-000000009001'),'invitation links deleted');
select pg_temp.assert_deleted(not exists(select 1 from public.notifications where dedupe_key='deletion-test'),'notifications deleted');
select pg_temp.assert_deleted(not exists(select 1 from public.friendship_session_credits where session_id='10000000-0000-0000-0000-000000009001'),'streak credits deleted');
select pg_temp.assert_deleted(not exists(select 1 from public.training_actions where session_id='10000000-0000-0000-0000-000000009001'),'training undo deleted');
select pg_temp.assert_deleted(not exists(select 1 from public.log_matches where session_id='10000000-0000-0000-0000-000000009001'),'matched attendance deleted');
select pg_temp.assert_deleted(not exists(select 1 from public.post_participants where post_id='10000000-0000-0000-0000-000000009001'),'post tags deleted');
select pg_temp.assert_deleted(not exists(select 1 from public.post_likes where post_id='10000000-0000-0000-0000-000000009001'),'likes deleted');
select pg_temp.assert_deleted((select count(*)=3 from public.session_media_deletions where object_key like 'deletion/%'),'all objects queued for storage cleanup');
select pg_temp.assert_deleted((select count(*)=2 from public.sessions where title='Delete test'),'other sessions preserved');
select pg_temp.assert_deleted(exists(select 1 from public.quick_logs where user_id='00000000-0000-0000-0000-000000009001'),'independent quick log preserved');
select public.command('delete_completed_session','{"session_id":"10000000-0000-0000-0000-000000009002"}',gen_random_uuid());
select pg_temp.assert_deleted(not exists(select 1 from public.sessions where id='10000000-0000-0000-0000-000000009002'),'session without media can be deleted');
rollback;
