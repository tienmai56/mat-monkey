\set ON_ERROR_STOP on
begin;
create function pg_temp.assert_discussion(value boolean,message text) returns void language plpgsql as $$
begin if value is distinct from true then raise exception 'Photo discussion assertion failed: %',message; end if; end $$;
create function pg_temp.discussion_refused(operation text,payload jsonb) returns boolean language plpgsql as $$
begin perform public.command(operation,payload,gen_random_uuid()); return false; exception when others then return true; end $$;
create function pg_temp.discussion_sql_refused(statement text) returns boolean language plpgsql as $$
begin execute statement; return false; exception when others then return true; end $$;
insert into auth.users(id) select ('00000000-0000-0000-0000-'||lpad(n::text,12,'0'))::uuid from generate_series(1201,1207) n;
insert into public.profiles(id,name) select id,'Photo discussion member' from auth.users where id::text like '00000000-0000-0000-0000-00000000120_';
insert into public.sessions(id,organizer,title,starts_at,timezone,venue,note,join_mode) values
 ('10000000-0000-0000-0000-000000001201','00000000-0000-0000-0000-000000001201','Photo discussion',now()-interval '1 hour','UTC','Gym','Private plan notes','friends');
insert into public.session_participants(session_id,user_id,rsvp,attended) select
 '10000000-0000-0000-0000-000000001201',('00000000-0000-0000-0000-'||lpad(n::text,12,'0'))::uuid,
 case when n=1205 then 'invited' else 'going' end,n<>1205 from unnest(array[1201,1202,1205,1206]) n;
insert into public.friendships(a,b,timezone) values
 ('00000000-0000-0000-0000-000000001201','00000000-0000-0000-0000-000000001203','UTC');

set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000001202',true);
select public.command('prepare_participant_photo','{"session_id":"10000000-0000-0000-0000-000000001201"}',gen_random_uuid())->>'id' as media \gset
select object_key as photo_key from public.media_assets where id=:'media' \gset
insert into storage.objects(bucket_id,name) values('session-photos',:'photo_key');
select pg_temp.assert_discussion(pg_temp.discussion_refused('post_participant_photo',jsonb_build_object(
 'session_id','10000000-0000-0000-0000-000000001201','media_id',:'media','comment',repeat('x',2001))),
 'oversized comment rolls back photo finalization');
select pg_temp.assert_discussion((select state='pending' and not session_photo from public.media_assets where id=:'media'),
 'failed text validation leaves the upload pending');
select gen_random_uuid() as post_key \gset
select public.command('post_participant_photo',jsonb_build_object('session_id','10000000-0000-0000-0000-000000001201',
 'media_id',:'media','comment',' Great rounds! '),:'post_key');
select public.command('post_participant_photo',jsonb_build_object('session_id','10000000-0000-0000-0000-000000001201',
 'media_id',:'media','comment',' Great rounds! '),:'post_key');
select pg_temp.assert_discussion((select count(*)=1 and min(body)='Great rounds!' from public.session_photo_comments where media_id=:'media'),
 'upload and initial comment save atomically and retries create one comment');
select id as initial_comment from public.session_photo_comments where media_id=:'media' \gset
select public.command('post_participant_photo',jsonb_build_object('session_id','10000000-0000-0000-0000-000000001201',
 'media_id',:'media','expected_media_id',:'media','comment','Great rounds again'),gen_random_uuid());
select pg_temp.assert_discussion((select count(*)=1 and min(body)='Great rounds again' from public.session_photo_comments where media_id=:'media'),
 'reselecting an existing upload updates its initial comment without duplicating the thread');
select pg_temp.assert_discussion((public.snapshot()->>'session_photo_comments_available')::boolean,'snapshot advertises compatibility flag');
select pg_temp.assert_discussion(jsonb_array_length(public.snapshot()->'photo_comments')=1,'snapshot includes attendee photo comments');
select pg_temp.assert_discussion(pg_temp.discussion_refused('set_session_post_audience',jsonb_build_object(
 'session_id','10000000-0000-0000-0000-000000001201','audience','everyone','expected_audience','friends')),'guest cannot change shared audience');
select pg_temp.assert_discussion(pg_temp.discussion_sql_refused(
 'insert into public.session_photo_comments(media_id,author,body) values('''||:'media'||''',auth.uid(),''bypass'')'),
 'direct writes cannot bypass dispatcher');

select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000001205',true);
select pg_temp.assert_discussion(not exists(select 1 from public.session_photo_comments),'pending invitation has no draft comment access');
select pg_temp.assert_discussion(pg_temp.discussion_refused('add_session_photo_comment',jsonb_build_object('media_id',:'media','body','No')),
 'pending invitation cannot comment on unpublished photo');

select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000001206',true);
select public.command('add_session_photo_comment',jsonb_build_object('media_id',:'media','body','Thanks for the rounds'),gen_random_uuid())->>'id' as attendee_comment \gset
select pg_temp.assert_discussion(pg_temp.discussion_refused('delete_session_photo_comment',jsonb_build_object('comment_id',:'initial_comment')),
 'another attendee cannot delete someone else comment');
select public.command('delete_session_photo_comment',jsonb_build_object('comment_id',:'attendee_comment'),gen_random_uuid());

select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000001201',true);
select public.command('set_session_post_audience','{"session_id":"10000000-0000-0000-0000-000000001201","audience":"everyone","expected_audience":"friends"}',gen_random_uuid());
select pg_temp.assert_discussion(pg_temp.discussion_refused('set_session_post_audience',
 '{"session_id":"10000000-0000-0000-0000-000000001201","audience":"friends","expected_audience":"friends"}'),'stale audience update refused');
select pg_temp.assert_discussion(pg_temp.discussion_refused('set_session_post_audience',
 '{"session_id":"10000000-0000-0000-0000-000000001201","audience":"invalid","expected_audience":"everyone"}'),'invalid audience refused');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000001204',true);
select pg_temp.assert_discussion(not exists(select 1 from public.session_photo_comments) and not exists(select 1 from storage.objects where name=:'photo_key'),
 'selecting Everyone does not publish a draft');

select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000001201',true);
select public.command('complete_and_publish','{"session_id":"10000000-0000-0000-0000-000000001201","caption":"Good training","attendees":["00000000-0000-0000-0000-000000001201","00000000-0000-0000-0000-000000001202","00000000-0000-0000-0000-000000001206"]}',gen_random_uuid())->>'id' as post \gset
select pg_temp.assert_discussion((select audience='everyone' from public.posts where id=:'post'),'new post inherits shared audience');
select public.command('prepare_session_media','{"session_id":"10000000-0000-0000-0000-000000001201"}',gen_random_uuid())->>'id' as host_draft \gset
select object_key as host_draft_key from public.media_assets where id=:'host_draft' \gset
insert into storage.objects(bucket_id,name) values('session-photos',:'host_draft_key');
select public.command('save_session_media',jsonb_build_object('session_id','10000000-0000-0000-0000-000000001201',
 'media_ids',jsonb_build_array(:'host_draft')),gen_random_uuid());
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000001204',true);
select pg_temp.assert_discussion(public.can_post(:'post'),'Everyone includes unrelated signed-in members');
select pg_temp.assert_discussion(not exists(select 1 from public.media_assets where id=:'host_draft')
 and not exists(select 1 from storage.objects where name=:'host_draft_key'),
 'new unpublished host gallery selections stay private after publishing');
select pg_temp.assert_discussion(exists(select 1 from public.media_assets where id=:'media') and exists(select 1 from storage.objects where name=:'photo_key'),
 'published audience can read photo metadata and bytes');
select pg_temp.assert_discussion((select count(*)=1 from public.session_photo_comment_page(:'media')),'same audience can read photo comment page');
select pg_temp.assert_discussion(not exists(select 1 from public.sessions where id='10000000-0000-0000-0000-000000001201'),
 'public memory does not expose private session notes and invitations');
select pg_temp.assert_discussion(jsonb_array_length(public.post_details(:'post')->'media')=1
 and jsonb_array_length(public.post_details(:'post')->'photo_comments')=1,'direct post hydration includes guest photos and comments');
select pg_temp.assert_discussion(jsonb_array_length(public.post_details(:'post')->'profiles')>=3,'hydration includes authors and attendees');
select gen_random_uuid() as comment_key \gset
select public.command('add_session_photo_comment',jsonb_build_object('media_id',:'media','body','Looks fun'),:'comment_key')->>'id' as stranger_comment \gset
select public.command('add_session_photo_comment',jsonb_build_object('media_id',:'media','body','Looks fun'),:'comment_key');
select pg_temp.assert_discussion((select count(*)=1 from public.session_photo_comments where id=:'stranger_comment'),'comment retry is idempotent');
select pg_temp.assert_discussion(pg_temp.discussion_refused('add_session_photo_comment',jsonb_build_object('media_id',:'media','body','   ')),'blank comment refused');
select pg_temp.assert_discussion(pg_temp.discussion_refused('add_session_photo_comment',jsonb_build_object('media_id',:'media','body',E'\n\t')),'whitespace-only reply refused');
select pg_temp.assert_discussion(pg_temp.discussion_refused('add_session_photo_comment',jsonb_build_object('media_id',:'media','body',repeat('x',2001))),'oversized reply refused');

select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000001201',true);
select public.command('set_session_post_audience','{"session_id":"10000000-0000-0000-0000-000000001201","audience":"friends","expected_audience":"everyone"}',gen_random_uuid());
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000001204',true);
select pg_temp.assert_discussion(not public.can_post(:'post') and not exists(select 1 from public.media_assets where id=:'media')
 and not exists(select 1 from storage.objects where name=:'photo_key') and not exists(select 1 from public.session_photo_comments),
 'Friends immediately removes outsider access to post, photos and comments');
select pg_temp.assert_discussion(pg_temp.discussion_refused('add_session_photo_comment',jsonb_build_object('media_id',:'media','body','Cannot reply')),
 'losing the audience also removes comment permission');
select pg_temp.assert_discussion(jsonb_array_length(public.post_details(:'post')->'media')=0
 and jsonb_array_length(public.post_details(:'post')->'photo_comments')=0,'hydration cannot bypass a privacy change');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000001203',true);
select pg_temp.assert_discussion(public.can_post(:'post') and exists(select 1 from public.session_photo_comments),'Friends retains host friend access');
select public.command('add_session_photo_comment',jsonb_build_object('media_id',:'media','body','Nice work'),gen_random_uuid());
reset role;
update public.post_participants set visible=false where post_id=:'post' and user_id='00000000-0000-0000-0000-000000001206';
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000001206',true);
select pg_temp.assert_discussion(not public.can_post(:'post') and not exists(select 1 from public.session_photo_comments)
 and not exists(select 1 from public.media_assets where id=:'media'),
 'accepted session membership cannot bypass the published audience after a tag is removed');
reset role;
update public.post_participants set visible=true where post_id=:'post' and user_id='00000000-0000-0000-0000-000000001206';
set local role authenticated;

reset role;
-- Equal timestamps exercise stable pagination without relying on client clock precision.
insert into public.session_photo_comments(media_id,author,body)
 select :'media','00000000-0000-0000-0000-000000001202','Page '||n from generate_series(1,120) n;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000001202',true);
select pg_temp.assert_discussion((select count(*)=50 from public.session_photo_comment_page(:'media')),'first page is bounded');
select id as cursor from public.session_photo_comment_page(:'media') order by created_at,id limit 1 \gset
select pg_temp.assert_discussion((select count(*)=50 from public.session_photo_comment_page(:'media',now()-interval '1 year',:'cursor')),
 'next page uses exact server cursor even when supplied time has less precision');
select pg_temp.assert_discussion(jsonb_array_length(public.snapshot()->'photo_comments')=50,'snapshot bounds each photo thread');

reset role;
insert into public.blocks(actor,target) values('00000000-0000-0000-0000-000000001202','00000000-0000-0000-0000-000000001203');
-- Storage must independently enforce access, even if metadata RLS is removed.
alter table public.media_assets disable row level security;
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000001203',true);
select pg_temp.assert_discussion(not exists(select 1 from storage.objects where name=:'photo_key')
 and not exists(select 1 from public.session_photo_comments),'photo author block hides bytes and comments from a post viewer');
reset role;
alter table public.media_assets enable row level security;
delete from public.blocks where actor='00000000-0000-0000-0000-000000001202';
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000001201',true);
select public.command('delete_session_photo_comment',jsonb_build_object('comment_id',:'stranger_comment'),gen_random_uuid());
select pg_temp.assert_discussion(not exists(select 1 from public.session_photo_comments where id=:'stranger_comment'),'host can moderate a photo comment');
select public.command('delete_session_photo_comment',jsonb_build_object('comment_id',:'initial_comment'),gen_random_uuid());
select pg_temp.assert_discussion((select comment='' from public.media_assets where id=:'media'),
 'deleting the initial comment also removes the caption displayed by older clients');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000001202',true);
select public.command('prepare_participant_photo','{"session_id":"10000000-0000-0000-0000-000000001201"}',gen_random_uuid())->>'id' as replacement \gset
insert into storage.objects(bucket_id,name) select 'session-photos',object_key from public.media_assets where id=:'replacement';
select public.command('post_participant_photo',jsonb_build_object('session_id','10000000-0000-0000-0000-000000001201',
 'media_id',:'replacement','expected_media_id',:'media','comment','New photo'),gen_random_uuid());
select pg_temp.assert_discussion(not exists(select 1 from public.session_photo_comments where media_id=:'media'),'replacing a photo hides its old thread');
select pg_temp.assert_discussion((select count(*)=1 from public.session_photo_comments where media_id=:'replacement'),'replacement starts its own photo discussion');
reset role;
insert into public.session_photo_comments(media_id,author,body) values(:'replacement','00000000-0000-0000-0000-000000001204','Erase my account');
select public.erase_social_account('00000000-0000-0000-0000-000000001204');
select pg_temp.assert_discussion(not exists(select 1 from public.session_photo_comments where author='00000000-0000-0000-0000-000000001204'),
 'account deletion removes comments from other people photos');
insert into public.command_receipts(actor,operation,key,request,result)
 select '00000000-0000-0000-0000-000000001202','add_session_photo_comment',gen_random_uuid(),'{}','{}' from generate_series(1,20);
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000001202',true);
select pg_temp.assert_discussion(pg_temp.discussion_refused('add_session_photo_comment',jsonb_build_object('media_id',:'replacement','body','Too many')),
 'photo discussion retains per-minute rate limiting');
select public.command('prepare_participant_photo','{"session_id":"10000000-0000-0000-0000-000000001201"}',gen_random_uuid())->>'id' as rate_limited_media \gset
insert into storage.objects(bucket_id,name) select 'session-photos',object_key from public.media_assets where id=:'rate_limited_media';
select pg_temp.assert_discussion(pg_temp.discussion_refused('post_participant_photo',jsonb_build_object(
 'session_id','10000000-0000-0000-0000-000000001201','media_id',:'rate_limited_media','expected_media_id',:'replacement','comment','Too many uploads')),
 'photo captions cannot bypass the discussion rate limit');
select pg_temp.assert_discussion((select state='pending' and not session_photo from public.media_assets where id=:'rate_limited_media'),
 'rate-limited caption leaves the previous photo intact');
select public.command('remove_participant_photo',jsonb_build_object('session_id','10000000-0000-0000-0000-000000001201','expected_media_id',:'replacement'),gen_random_uuid());
select pg_temp.assert_discussion(not exists(select 1 from public.session_photo_comments),'removed photo thread is inaccessible');
select pg_temp.assert_discussion(pg_temp.discussion_refused('add_session_photo_comment',jsonb_build_object('media_id',:'replacement','body','Removed')),
 'removed media cannot receive new comments');
reset role;
select pg_temp.assert_discussion(not has_function_privilege('anon','public.session_photo_comment_page(uuid,timestamptz,uuid)','execute')
 and not has_function_privilege('authenticated','private.session_photo_discussion_command(text,jsonb)','execute'),
 'anonymous reads and direct privileged writes are denied');
select pg_temp.assert_discussion((select relrowsecurity from pg_class where oid='public.session_photo_comments'::regclass), 'comment table has RLS enabled');
rollback;
