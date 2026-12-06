begin;
-- The selected IDs and all child rows are evaluated with the reader's RLS policies.
create function public.feed_cards(before_time timestamptz, before_id uuid) returns jsonb
language sql stable security invoker set search_path='' as $$
 with page as materialized (select * from public.feed_page(before_time,before_id)),
 tags as materialized (select t.* from public.post_participants t join page on page.id=t.post_id where t.visible),
 comments as materialized (select c.* from page cross join lateral (
   select * from public.comments c where c.post_id=page.id order by created_at desc,id desc limit 1
 ) c),
 media as materialized (select m.* from public.media_assets m join page on m.session_id=page.session_id
   where m.state='ready' and (m.id=page.media_id or m.id=any(page.media_ids) or m.session_photo))
 select jsonb_build_object(
 'posts',coalesce((select jsonb_agg(to_jsonb(p) || jsonb_build_object(
     'other_likes',(select count(*) from public.post_likes l where l.post_id=p.id and l.user_id<>(select auth.uid())),
     'extra_comments',greatest(0,(select count(*) from public.comments c where c.post_id=p.id)-1)
   ) order by published_at desc,id desc) from page p),'[]'),
 'participants',coalesce((select jsonb_agg(t) from tags t),'[]'),
 'likes',coalesce((select jsonb_agg(l) from public.post_likes l where user_id=(select auth.uid()) and post_id in(select id from page)),'[]'),
 'comments',coalesce((select jsonb_agg(c order by created_at,id) from comments c),'[]'),
 'media',coalesce((select jsonb_agg(m) from media m),'[]'),
 'profiles',coalesce((select jsonb_agg(p) from public.profiles p where p.id in (
   select author from page union select user_id from tags union select author from comments union select owner from media
 )),'[]'))
$$;
-- Preserve existing command validation, advisory locks and retry receipts. Readers
-- receive the current RLS-filtered session even when replaying an older receipt.
create function public.training_write(operation text,payload jsonb,idempotency_key uuid,context jsonb default null) returns jsonb
language plpgsql security invoker set search_path='' as $$
declare result jsonb; target uuid; person uuid; item jsonb; items jsonb := '[]';
begin
 if operation='create_session_batch' then
   if jsonb_typeof(payload->'items') is distinct from 'array' or jsonb_array_length(payload->'items') not between 1 and 16
   then raise exception 'Choose between one and sixteen dates'; end if;
   for item in select value from jsonb_array_elements(payload->'items') loop
     items:=items||jsonb_build_array(public.training_write('create_session',item->'payload',(item->>'key')::uuid,item->'context'));
   end loop;
   return jsonb_build_object('items',items);
 elsif operation='create_past_session' then
   if (payload->>'starts_at')::timestamptz > now() then raise exception 'Past training must have started'; end if;
   payload:=payload || jsonb_build_object('invited','[]'::jsonb);
   result:=case when context is null then public.command('create_session',payload,idempotency_key) else public.telemetry_command('create_session',payload,idempotency_key,context) end;
   target:=(result->>'id')::uuid;
   for person in select jsonb_array_elements_text(payload->'attendees') loop
     perform public.command('manage_participant',jsonb_build_object('session_id',target,'user_id',person,'remove',false),
       md5(target::text||person::text)::uuid);
   end loop;
   perform public.command('mark_training_done',jsonb_build_object('session_id',target,'action_id',target,'timezone',payload->>'timezone'),target);
 elsif operation in ('create_session','create_recurring_session','edit_session_details','edit_session_focus','mark_training_done','complete_and_publish','save_session_media','save_session_photo','post_participant_photo','remove_participant_photo') then
   result:=case when operation='create_session' and context is not null then public.telemetry_command(operation,payload,idempotency_key,context)
     else public.command(operation,payload,idempotency_key) end;
   target:=coalesce(payload->>'session_id', result->>'id')::uuid;
 else raise exception 'Unsupported training operation'; end if;
 if operation='create_recurring_session' and result->>'series_id' is not null then
   result:=result || jsonb_build_object('occurrences',coalesce((select jsonb_agg(s order by starts_at,id) from public.sessions s
     where s.series_id=(result->>'series_id')::uuid),'[]'),
     'occurrence_participants',coalesce((select jsonb_agg(p) from public.session_participants p join public.sessions s on s.id=p.session_id
     where s.series_id=(result->>'series_id')::uuid),'[]'));
 end if;
 if operation='complete_and_publish' then
   result:=result || jsonb_build_object('post_details',public.post_details((result->>'id')::uuid),
     'credits',coalesce((select jsonb_agg(c) from public.friendship_session_credits c where c.session_id=target),'[]'));
 end if;
 if operation in ('save_session_media','save_session_photo','post_participant_photo','remove_participant_photo') then
   result:=result || jsonb_build_object('media',coalesce((select jsonb_agg(m) from public.media_assets m
     where m.session_id=target and m.state='ready'),'[]'));
 end if;
 return result || jsonb_build_object('session',(select to_jsonb(s) from public.sessions s where s.id=target),
   'participants',coalesce((select jsonb_agg(p) from public.session_participants p where p.session_id=target),'[]'));
end $$;

create function public.read_inbox(ids uuid[]) returns int
language sql security definer set search_path='' as $$
 with changed as (update public.notifications set read_at=now()
 where recipient=(select auth.uid()) and id=any(ids) and read_at is null returning id) select count(*)::int from changed
$$;

revoke all on function public.feed_cards(timestamptz,uuid),public.training_write(text,jsonb,uuid,jsonb),public.read_inbox(uuid[]) from public,anon;
grant execute on function public.feed_cards(timestamptz,uuid),public.training_write(text,jsonb,uuid,jsonb),public.read_inbox(uuid[]) to authenticated;

alter function public.snapshot() rename to snapshot_before_mobile_latency;
create function public.snapshot() returns jsonb language sql stable security invoker set search_path='' as $$
 select public.snapshot_before_mobile_latency() || jsonb_build_object('mobile_latency_v1',true)
$$;
revoke all on function public.snapshot() from public,anon;
grant execute on function public.snapshot() to authenticated;

-- Only the outbox consumer can claim jobs or acknowledge storage maintenance.
create function public.claim_notification_inputs(batch_size int) returns setof jsonb
language sql volatile security definer set search_path='' as $$
 select jsonb_build_object('id',j.id,'attempts',j.attempts,'note',to_jsonb(n),'actor_name',a.name,
   'devices',case when settings.push_enabled is false then '[]'::jsonb else coalesce((
     select jsonb_agg(d) from public.device_tokens d where d.user_id=n.recipient),'[]') end,
   'previous',coalesce((select jsonb_agg(d.token) from public.notification_deliveries d where d.notification_id=n.id),'[]'),
   'actionable',case n.kind when 'open_mat_nearby' then exists(select 1 from public.open_mats m where m.id=n.entity_id and m.status='live')
     when 'session_today' then exists(select 1 from public.sessions s join public.session_participants p on p.session_id=s.id
       where s.id=n.entity_id and s.status='planned' and s.starts_at>now() and p.user_id=n.recipient and p.rsvp='going')
     else true end)
 from public.claim_notifications(least(greatest(batch_size,0),25)) j join public.notifications n on n.id=j.id
 left join public.profiles a on a.id=n.actor left join public.account_settings settings on settings.user_id=n.recipient
$$;
create function public.ack_media_deletions(keys text[]) returns void language sql security definer set search_path='' as $$
 delete from public.session_media_deletions where object_key=any(keys)
$$;
revoke all on function public.claim_notification_inputs(int), public.ack_media_deletions(text[]) from public,anon,authenticated;
grant execute on function public.claim_notification_inputs(int), public.ack_media_deletions(text[]) to service_role;

-- Keep older clients on their original snapshot, including installations with
-- additional hosted projections. Specialize only the known social sections.
create function private.mobile_cards_requested() returns boolean
language sql stable set search_path='' as $$
 select coalesce(nullif(current_setting('request.headers',true),'')::jsonb->>'x-matmonkey-feed','')='cards-v1'
$$;
revoke all on function private.mobile_cards_requested() from public, anon;
grant execute on function private.mobile_cards_requested() to authenticated;

do $migration$
declare
 original text := (select prosrc from pg_proc where oid='public.snapshot_before_training()'::regprocedure);
 compact text := original;
 section text[];
begin
 foreach section slice 1 in array array[
  array['(select jsonb_agg(t) from (select * from public.posts where deleted_at is null order by published_at desc,id desc limit 30) t)','posts'],
  array['(select jsonb_agg(t) from public.post_participants t where visible)','participants'],
  array['(select jsonb_agg(t) from public.post_likes t)','likes'],
  array['(select jsonb_agg(t) from (select * from public.comments order by created_at desc limit 300) t)','comments']
 ] loop
  if strpos(compact,section[1])=0 then
   raise notice 'Existing social projection differs, retaining the existing bootstrap';
   return;
  end if;
  compact:=replace(compact,section[1],format('(select value->%L from first_cards)',section[2]));
 end loop;
 compact:=replace(compact,'(select jsonb_agg(t) from public.session_participants t)',
   '(select jsonb_agg(t) from public.session_participants t where session_id in (select id from visible_sessions))');
 compact:=replace(compact,'(select jsonb_agg(t) from public.media_assets t where state=''ready'')',
   '(select jsonb_agg(t) from public.media_assets t where state=''ready'' and (session_id in (select id from visible_sessions) or id in (select (m->>''id'')::uuid from first_cards cross join lateral jsonb_array_elements(value->''media'') m)))');
 compact:=$scope$with first_cards as materialized (select public.feed_cards(null,null) as value),
   visible_sessions as materialized (
    (select id from public.sessions s where status<>'cancelled' and (organizer=(select auth.uid())
      or exists(select 1 from public.session_participants p where p.session_id=s.id and p.user_id=(select auth.uid())))
      order by starts_at desc,id desc limit 100)
    union (select id from public.sessions s where s.status='planned' and s.starts_at>now() and private.can_discover_session(s.id) order by starts_at,id limit 100)
    union select (p->>'session_id')::uuid from first_cards cross join lateral jsonb_array_elements(value->'posts') p
   ) $scope$ || compact;
 execute format('create function private.mobile_social_base() returns jsonb language sql stable security invoker set search_path='''' as %L',compact);
 execute 'revoke all on function private.mobile_social_base() from public,anon';
 execute 'grant execute on function private.mobile_social_base() to authenticated';
 alter function public.snapshot_before_training() rename to snapshot_social_legacy;
 create function public.snapshot_before_training() returns jsonb language sql stable security invoker set search_path='' as $$
  select case when private.mobile_cards_requested() then private.mobile_social_base() else public.snapshot_social_legacy() end
 $$;
 revoke all on function public.snapshot_before_training() from public,anon;
 grant execute on function public.snapshot_before_training() to authenticated;
end $migration$;

create function public.training_destination(target uuid) returns jsonb language sql stable security invoker set search_path='' as $$
 with preview as materialized (select value p from jsonb_array_elements(private.invitation_previews()) where value->>'id'=target::text)
 select jsonb_build_object(
 'sessions',coalesce((select jsonb_agg(s) from public.sessions s where id=target and status<>'cancelled'),'[]'),
 'participants',coalesce((select jsonb_agg(p) from public.session_participants p where session_id=target),'[]'),
 'invitation_previews',coalesce((select jsonb_agg(p) from preview),'[]'),
 'training_invitations',coalesce((select jsonb_agg(jsonb_build_object('id',p->'id','organizer',p#>'{participants,0,user_id}',
   'organizer_name',p#>'{participants,0,name}','series_id',p->'series_id')) from preview),'[]'),
 'media',coalesce((select jsonb_agg(m) from public.media_assets m where m.session_id=target and m.state='ready'),'[]'))
$$;
revoke all on function public.training_destination(uuid) from public,anon;
grant execute on function public.training_destination(uuid) to authenticated;

alter table public.media_assets add column preview_ready boolean not null default false,
 add column pixel_width integer, add column pixel_height integer,
 add column duration_ms integer, add column byte_size bigint;
-- The media SELECT policy controls the preview's audience, including later revocation.
create policy session_preview_read on storage.objects for select to authenticated using (
 bucket_id='session-photos' and right(name,12)='.preview.jpg' and exists(select 1 from public.media_assets m
 where m.object_key=left(name,-12) and m.preview_ready));
create policy session_preview_insert on storage.objects for insert to authenticated with check (
 bucket_id='session-photos' and right(name,12)='.preview.jpg' and exists(select 1 from public.media_assets m
 where m.object_key=left(name,-12) and m.owner=(select auth.uid())));
create function private.session_preview_uploaded() returns trigger language plpgsql security definer set search_path='' as $$
begin
 update public.media_assets set preview_ready=true,
  pixel_width=case when new.user_metadata->>'width' ~ '^[1-9][0-9]{0,4}$' then (new.user_metadata->>'width')::integer end,
  pixel_height=case when new.user_metadata->>'height' ~ '^[1-9][0-9]{0,4}$' then (new.user_metadata->>'height')::integer end,
  duration_ms=case when new.user_metadata->>'duration_ms' ~ '^[0-9]{1,9}$' then (new.user_metadata->>'duration_ms')::integer end,
  byte_size=case when new.user_metadata->>'bytes' ~ '^[1-9][0-9]{0,9}$' then (new.user_metadata->>'bytes')::bigint end
  where object_key=left(new.name,-12);
 return new;
end $$;
create trigger session_preview_uploaded after insert on storage.objects for each row
 when (new.bucket_id='session-photos' and right(new.name,12)='.preview.jpg') execute function private.session_preview_uploaded();
create function private.remove_session_preview() returns trigger language plpgsql security definer set search_path='' as $$
begin
 insert into public.session_media_deletions(object_key) values(old.object_key||'.preview.jpg') on conflict do nothing;
 return old;
end $$;
create trigger remove_session_preview after delete on public.media_assets for each row
 when (old.preview_ready) execute function private.remove_session_preview();
revoke all on function private.remove_session_preview(),private.session_preview_uploaded() from public,anon,authenticated;

-- Preserve all installed reflection/check-in keys in a separately callable projection.
-- Only split wrappers with the expected contract. Legacy callers keep their original shape.
do $migration$
declare r text; h text;
begin
 select prosrc into r from pg_proc where oid='public.snapshot_before_quick_log_habits()'::regprocedure;
 select prosrc into h from pg_proc where oid='public.snapshot_before_mobile_latency()'::regprocedure;
 if position('public.snapshot_before_private_reflections() || ' in r)=0 or position('public.snapshot_before_quick_log_habits() || ' in h)=0 then return; end if;
 execute format('create function private.mobile_reflections() returns jsonb language sql stable security invoker set search_path='''' as %L',
   replace(r,'public.snapshot_before_private_reflections() || ',''));
 execute format('create function private.mobile_habit_checks() returns jsonb language sql stable security invoker set search_path='''' as %L',
   replace(h,'public.snapshot_before_quick_log_habits() || ',''));
 create function public.mobile_private_history() returns jsonb language sql stable security invoker set search_path='' as $$
  select private.mobile_reflections() || private.mobile_habit_checks()
 $$;
 create or replace function public.snapshot_before_mobile_latency() returns jsonb language sql stable security invoker set search_path='' as $$
  select public.snapshot_before_private_reflections() || case when private.mobile_cards_requested()
    then '{"private_history_deferred":true}'::jsonb else public.mobile_private_history() end
 $$;
 revoke all on function private.mobile_reflections(),private.mobile_habit_checks(),public.mobile_private_history() from public,anon;
 grant execute on function private.mobile_reflections(),private.mobile_habit_checks(),public.mobile_private_history() to authenticated;
end $migration$;
-- Compilation dominated a short authenticated page plan on the local 300-post fixture.
alter function public.feed_cards(timestamptz,uuid) set jit=off;

create function public.reserve_media_batch(items jsonb) returns jsonb
language plpgsql security invoker set search_path='' as $$
declare item jsonb; reservations jsonb:='[]'::jsonb;
begin
 if jsonb_typeof(items) is distinct from 'array' or jsonb_array_length(items) not between 1 and 5
 then raise exception 'Choose up to five attachments'; end if;
 for item in select value from jsonb_array_elements(items) loop
   reservations:=reservations || jsonb_build_array(public.command('prepare_session_media',item->'payload',(item->>'key')::uuid));
 end loop;
 return reservations;
end $$;
revoke all on function public.reserve_media_batch(jsonb) from public,anon;
grant execute on function public.reserve_media_batch(jsonb) to authenticated;

-- Full day history is selected once per date range, independently of the feed.
create function public.mobile_training_history() returns jsonb language sql stable security invoker set search_path='' set jit=off as $$
 with bounds as (select (date_trunc('week',now())-interval '17 weeks')::date as first_day,current_date+1 as last_day,
   coalesce((select timezone from public.account_settings where user_id=(select auth.uid())),'UTC') as zone),
 events as materialized (select (s.starts_at at time zone b.zone)::date as day,to_jsonb(s) as session
   from bounds b join public.session_participants p on p.user_id=(select auth.uid()) and p.attended
   join public.sessions s on s.id=p.session_id where s.status in ('planned','completed')
   and s.starts_at >= (b.first_day::timestamp at time zone b.zone)
   and s.starts_at < ((b.last_day+1)::timestamp at time zone b.zone)),
 days as (select d::date as day from bounds b cross join lateral generate_series(b.first_day::timestamp,b.last_day::timestamp,interval '1 day') d),
 counts as (select l.logged_on as day,count(*) as total from public.quick_logs l,bounds b
   where l.user_id=(select auth.uid()) and l.logged_on between b.first_day and b.last_day group by l.logged_on),
 sessions as (select day,jsonb_agg(session order by session->>'starts_at',session->>'id') as items from events group by day)
 select jsonb_build_object('training_days',(select jsonb_agg(jsonb_build_object('day',d.day,'quick_log_count',coalesce(c.total,0),
   'sessions',coalesce(s.items,'[]')) order by d.day) from days d left join counts c using(day) left join sessions s using(day)),
   'shared_session_ids',public.shared_training_sessions())
$$;
revoke all on function public.mobile_training_history() from public,anon;
grant execute on function public.mobile_training_history() to authenticated;

-- All calendar rows in the bootstrap refer to sessions already present in its bounded schedule.
create function private.shared_training_subset(ids uuid[]) returns jsonb
language sql stable security definer set search_path='' as $$
 select coalesce(jsonb_agg(p.session_id),'[]') from public.posts p join public.sessions s on s.id=p.session_id
 where p.session_id=any(ids) and (s.organizer=(select auth.uid()) or exists(
   select 1 from public.session_participants sp where sp.session_id=s.id and sp.user_id=(select auth.uid()) and sp.rsvp='going'))
$$;
revoke all on function private.shared_training_subset(uuid[]) from public,anon;
grant execute on function private.shared_training_subset(uuid[]) to authenticated;
create function private.mobile_week(core jsonb) returns jsonb language sql stable security invoker set search_path='' as $$
 with bounds as (select (date_trunc('week',now())-interval '1 week')::date as first_day,current_date+1 as last_day,
   coalesce((select timezone from public.account_settings where user_id=(select auth.uid())),'UTC') as zone),
 sessions as (select (s->>'starts_at')::timestamptz at time zone b.zone as local_start,s from bounds b,
   jsonb_array_elements(core->'sessions') s where s->>'status' in ('planned','completed') and exists(
    select 1 from jsonb_array_elements(core->'participants') p where p->>'session_id'=s->>'id'
     and p->>'user_id'=(select auth.uid())::text and (p->>'attended')::boolean))
 select jsonb_build_object('training_history_deferred',true,'training_days',(select jsonb_agg(jsonb_build_object(
   'day',d::date, 'quick_log_count',(select count(*) from public.quick_logs l where l.user_id=(select auth.uid()) and l.logged_on=d::date),
   'sessions',coalesce((select jsonb_agg(s) from sessions where local_start::date=d::date),'[]')) order by d)
   from bounds b cross join lateral generate_series(b.first_day::timestamp,b.last_day::timestamp,interval '1 day') d),
   'shared_session_ids',private.shared_training_subset(array(select (s->>'id')::uuid from jsonb_array_elements(core->'sessions') s)))
$$;
revoke all on function private.mobile_week(jsonb) from public,anon;
grant execute on function private.mobile_week(jsonb) to authenticated;
do $migration$
declare original text:=(select prosrc from pg_proc where oid='public.snapshot_before_participant_photos()'::regprocedure);
begin
 -- Leave installations with custom additions to this historical wrapper untouched.
 if md5(original) <> '9b7ea30ee1c1b90d96e18f0b4df328bf' then return; end if;
 alter function public.snapshot_before_participant_photos() rename to snapshot_training_legacy;
 create function public.snapshot_before_participant_photos() returns jsonb language plpgsql stable security invoker set search_path='' as $$
 declare core jsonb;
 begin
  if not private.mobile_cards_requested() then return public.snapshot_training_legacy(); end if;
  core:=public.snapshot_before_training();
  return core || private.mobile_week(core) || jsonb_build_object(
    'quick_logs',coalesce((select jsonb_agg(l) from public.quick_logs l),'[]'),
    'log_matches',coalesce((select jsonb_agg(m) from public.log_matches m where not seen and not restored),'[]'));
 end $$;
 revoke all on function public.snapshot_before_participant_photos() from public,anon;
 grant execute on function public.snapshot_before_participant_photos() to authenticated;
end $migration$;

create function private.mobile_core() returns jsonb language sql stable security invoker set search_path='' set jit=off as $$
 select public.snapshot_before_mobile_latency()
$$;
revoke all on function private.mobile_core() from public,anon;
grant execute on function private.mobile_core() to authenticated;
create or replace function public.snapshot() returns jsonb language sql stable security invoker set search_path='' as $$
 select (case when private.mobile_cards_requested() then private.mobile_core() else public.snapshot_before_mobile_latency() end)
  || jsonb_build_object('mobile_latency_v1',true)
$$;

alter function public.post_details(uuid) rename to post_details_before_cards;
create function public.post_details(post_id uuid) returns jsonb language sql stable security invoker set search_path='' as $$
 with details as materialized (select public.post_details_before_cards($1) as body)
 select case when jsonb_array_length(body->'comments') >= 100 then
  jsonb_set(body,'{posts}',coalesce((select jsonb_agg(p||jsonb_build_object('extra_comments',
   greatest(0,(select count(*) from public.comments c where c.post_id=$1)-jsonb_array_length(body->'comments'))))
   from jsonb_array_elements(body->'posts') p),'[]')) else body end from details
$$;
revoke all on function public.post_details(uuid) from public,anon;
grant execute on function public.post_details(uuid) to authenticated;

-- Opaque content revisions are computed from the reader's authorized projection.
-- No change log exposes identifiers that the device has never seen.
create function private.mobile_versions(core jsonb) returns jsonb
language sql immutable strict set search_path='' as $$
 select coalesce(jsonb_object_agg(key,encode(sha256(convert_to(value::text,'UTF8')),'hex')),'{}')
 from jsonb_each(core) where key<>'server_time'
$$;
revoke all on function private.mobile_versions(jsonb) from public,anon;
grant execute on function private.mobile_versions(jsonb) to authenticated;

create or replace function public.snapshot() returns jsonb language plpgsql stable security invoker set search_path='' as $$
declare core jsonb;
begin
 if private.mobile_cards_requested() then
  core:=private.mobile_core() || '{"mobile_latency_v1":true}';
  return core || jsonb_build_object('mobile_versions',private.mobile_versions(core));
 end if;
 return public.snapshot_before_mobile_latency() || '{"mobile_latency_v1":true}';
end $$;

create function public.mobile_sync(known jsonb,known_rows jsonb) returns jsonb
language plpgsql stable security invoker set search_path='' set jit=off as $$
declare core jsonb; versions jsonb; changed jsonb; dropped jsonb; tombstones jsonb:='{}'; section text; removed jsonb;
begin
 if jsonb_typeof(known) is distinct from 'object' or jsonb_typeof(known_rows) is distinct from 'object'
   or octet_length(known::text)>16384 or octet_length(known_rows::text)>65536 then raise exception 'Invalid sync baseline'; end if;
 core:=private.mobile_core() || '{"mobile_latency_v1":true}';
 versions:=private.mobile_versions(core);
 select coalesce(jsonb_object_agg(key,value),'{}') into changed from jsonb_each(core)
  where key='server_time' or (versions->key) is distinct from (known->key);
 select coalesce(jsonb_agg(key),'[]') into dropped from jsonb_object_keys(known) key where not (core ? key);
 foreach section in array array['posts','sessions','media','profiles'] loop
  if changed ? section and jsonb_typeof(known_rows->section)='array' then
   select coalesce(jsonb_agg(id),'[]') into removed from (
    select value as id from jsonb_array_elements_text(known_rows->section)
    except select row->>'id' from jsonb_array_elements(core->section) row
   ) prior;
   tombstones:=tombstones || jsonb_build_object(section,removed);
  end if;
 end loop;
 return jsonb_build_object('changed',changed,'dropped',dropped,'removed',tombstones,'versions',versions);
end $$;
revoke all on function public.mobile_sync(jsonb,jsonb) from public,anon;
grant execute on function public.mobile_sync(jsonb,jsonb) to authenticated;
commit;
