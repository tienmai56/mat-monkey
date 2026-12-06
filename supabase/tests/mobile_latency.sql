\set ON_ERROR_STOP on
begin;
insert into auth.users(id) values ('10000000-0000-0000-0000-000000009901'),('10000000-0000-0000-0000-000000009902');
insert into public.profiles(id,name) select id,'Latency '||right(id::text,1) from auth.users where right(id::text,4) in ('9901','9902');
set local role authenticated;
select set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000009901',true);
do $$
declare payload jsonb := jsonb_build_object('title','Past','venue','Gym','timezone','UTC','starts_at',now()-interval '1 day','attendees','[]'::jsonb);
 k uuid := gen_random_uuid(); first jsonb; replay jsonb; published jsonb; cards jsonb; core jsonb; delta jsonb; sid uuid; pid uuid;
begin
 first:=public.training_write('create_past_session',payload,k);
 replay:=public.training_write('create_past_session',payload,k);
 sid:=(first->>'id')::uuid;
 if first is distinct from replay or first#>>'{session,status}' is distinct from 'completed' or jsonb_array_length(first->'participants')<>1
 then raise exception 'Past training must replay its completed receipt'; end if;
 published:=public.training_write('complete_and_publish',jsonb_build_object('session_id',sid,'caption','Rounds',
   'attendees',jsonb_build_array(auth.uid())),gen_random_uuid());
 pid:=(published->>'id')::uuid;
 if published#>>'{post_details,posts,0,id}' is distinct from pid::text then raise exception 'Missing published card'; end if;
 perform public.command('add_comment',jsonb_build_object('post_id',pid,'body','First'),gen_random_uuid());
 perform public.command('add_comment',jsonb_build_object('post_id',pid,'body','Second'),gen_random_uuid());
 perform public.command('set_like',jsonb_build_object('post_id',pid,'liked',true),gen_random_uuid());
 cards:=public.feed_cards(null,null);
 if cards#>>'{posts,0,id}' is distinct from pid::text or cards#>>'{posts,0,extra_comments}' is distinct from '1'
 or jsonb_array_length(cards->'likes')<>1 or jsonb_array_length(cards->'comments')<>1 then raise exception 'Wrong preview or totals'; end if;
 perform set_config('request.headers','{"x-matmonkey-feed":"cards-v1"}',true);
 core:=public.snapshot();
 if core->>'training_history_deferred' is distinct from 'true' or jsonb_array_length(core->'training_days') > 16
 or not exists(select 1 from jsonb_array_elements(public.mobile_training_history()->'training_days') d cross join lateral jsonb_array_elements(d->'sessions') event where event->>'id'=sid::text)
 then raise exception 'Bounded week and full history disagree'; end if;
 if core->>'private_history_deferred' is distinct from 'true' or core ? 'private_reflections'
 or not (public.mobile_private_history() ? 'private_reflections') then raise exception 'History must be separately readable'; end if;
 if core->'posts' is distinct from cards->'posts' then raise exception 'Bootstrap must use cards'; end if;
 delta:=public.mobile_sync(core->'mobile_versions','{}');
 if (delta->'changed')-'server_time'<>'{}'::jsonb or delta->'dropped'<>'[]'::jsonb then raise exception 'Unchanged sync sent duplicate sections'; end if;
 perform public.command('set_like',jsonb_build_object('post_id',pid,'liked',false),gen_random_uuid());
 delta:=public.mobile_sync(core->'mobile_versions',jsonb_build_object('posts',jsonb_build_array(pid)));
 if not ((delta->'changed') ? 'likes') or delta->'changed' ? 'profiles' then raise exception 'Incremental like projected unrelated rows'; end if;
 perform set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000009902',true);
 delta:=public.mobile_sync(core->'mobile_versions',jsonb_build_object('posts',jsonb_build_array(pid)));
 if not ((delta#>'{removed,posts}') ? pid::text) then raise exception 'Missing inaccessible post tombstone'; end if;
 perform set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000009901',true);
 perform set_config('request.headers','{}',true);
 if public.snapshot()#>'{posts,0,extra_comments}' is not null then raise exception 'Legacy snapshot changed'; end if;
 perform set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000009902',true);
 if exists(select 1 from jsonb_array_elements(public.feed_cards(null,null)->'posts') p where p->>'id'=pid::text)
 then raise exception 'Unrelated private memory returned'; end if;
 if public.read_inbox(array[]::uuid[])<>0 then raise exception 'Empty acknowledgement'; end if;
end $$;
select set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000009901',true);
do $$
declare items jsonb; first jsonb; second jsonb; count_sessions int;
begin
 select jsonb_build_object('items',jsonb_agg(jsonb_build_object('key',gen_random_uuid(),'payload',jsonb_build_object(
 'starts_at',now()+n*interval '1 day','title','Batch training','venue','Gym','timezone','UTC','invited','[]'::jsonb)) order by n))
 into items from generate_series(1,2) n;
 first:=public.training_write('create_session_batch',items,gen_random_uuid());
 second:=public.training_write('create_session_batch',items,gen_random_uuid());
 select count(*) into count_sessions from public.sessions where title='Batch training';
 if count_sessions<>2 or first is distinct from second or first#>>'{items,0,session,title}' is distinct from 'Batch training'
 then raise exception 'Batch retry did not return authoritative occurrences'; end if;
end $$;
reset role;
select id as sid from public.sessions where organizer='10000000-0000-0000-0000-000000009901' and title='Past' limit 1 \gset
set local role authenticated;
select set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000009901',true);
select public.command('prepare_session_media',jsonb_build_object('session_id',:'sid','content_type','image/jpeg'),gen_random_uuid())->>'object_key' as object_key \gset
do $$
declare items jsonb; reserved jsonb;
begin
 select jsonb_agg(jsonb_build_object('key',gen_random_uuid(),'payload',jsonb_build_object('session_id',id,'content_type','image/jpeg')))
 into items from public.sessions cross join generate_series(1,2) n where title='Past';
 reserved:=public.reserve_media_batch(items);
 if jsonb_array_length(reserved)<>2 or reserved is distinct from public.reserve_media_batch(items)
 then raise exception 'Attachment reservations must replay in gallery order'; end if;
end $$;
insert into storage.objects(bucket_id,name,user_metadata) values('session-photos',:'object_key'||'.preview.jpg','{"width":1920,"height":1080,"duration_ms":2000,"bytes":12456}');
select set_config('test.preview',:'object_key'||'.preview.jpg',true);
do $$begin
 if not exists(select 1 from public.media_assets where object_key||'.preview.jpg'=current_setting('test.preview')
    and pixel_width=1920 and pixel_height=1080 and byte_size=12456 and duration_ms=2000) then raise exception 'Missing media dimensions'; end if;
 if not exists(select 1 from storage.objects where name=current_setting('test.preview')) then raise exception 'Missing authorized preview'; end if;
 if has_function_privilege('authenticated','public.claim_notification_inputs(int)','execute') then raise exception 'Delivery inputs must be worker-only'; end if;
 perform set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000009902',true);
 if exists(select 1 from storage.objects where name=current_setting('test.preview')) then raise exception 'Private preview visible to unrelated user'; end if;
end $$;
reset role;
-- Verify joined claim inputs and per-device receipt projection without contacting a provider.
insert into public.notifications(id,recipient,kind,message,dedupe_key) values
 ('10000000-0000-0000-0000-000000009908','10000000-0000-0000-0000-000000009901','like','Liked','latency-claim');
insert into public.notification_outbox(id) values('10000000-0000-0000-0000-000000009908') on conflict do nothing;
insert into public.device_tokens(user_id,token,environment) values('10000000-0000-0000-0000-000000009901','fixture-token','sandbox');
-- Claim eligibility is resolved inside the leased transaction.
insert into public.notifications(id,recipient,kind,entity_id,message,dedupe_key)
select gen_random_uuid(), '10000000-0000-0000-0000-000000009901','session_today',s.id,'Today','check-'||s.id
from public.sessions s where organizer='10000000-0000-0000-0000-000000009901';
insert into public.notification_outbox(id) select id from public.notifications where dedupe_key like 'check-%' on conflict do nothing;
set local role authenticated;
select set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000009902',true);
do $$begin
 if public.read_inbox(array['10000000-0000-0000-0000-000000009908'::uuid])<>0 then raise exception 'Marked another inbox'; end if;
 perform set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000009901',true);
 if public.read_inbox(array['10000000-0000-0000-0000-000000009908'::uuid])<>1
 or public.read_inbox(array['10000000-0000-0000-0000-000000009908'::uuid])<>0 then raise exception 'Unstable receipt'; end if;
end $$;
set local role service_role;
create temporary table claimed as select j from public.claim_notification_inputs(25) j;
do $$begin
 if not exists(select 1 from claimed where j->>'id'='10000000-0000-0000-0000-000000009908' and j#>>'{devices,0,token}'='fixture-token')
 then raise exception 'Claim omitted notification delivery inputs'; end if;
 if (select count(*) from claimed where j#>>'{note,kind}'='session_today' and (j->>'actionable')::boolean)<>2
 or (select count(*) from claimed where j#>>'{note,kind}'='session_today' and not (j->>'actionable')::boolean)<>1
 then raise exception 'Only upcoming sessions with a going RSVP should send'; end if;
end $$;
rollback;
