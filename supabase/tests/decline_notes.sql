\set ON_ERROR_STOP on
begin;
create function pg_temp.assert_true(value boolean,message text) returns void language plpgsql as $$
begin if value is distinct from true then raise exception 'Decline note assertion failed: %',message; end if; end $$;
create function pg_temp.refused(operation text,payload jsonb) returns boolean language plpgsql as $$
begin perform public.command(operation,payload,gen_random_uuid()); return false;
exception when others then return true; end $$;

-- Host invites a decliner and a second guest who must never see the note.
insert into auth.users(id) values
 ('00000000-0000-0000-0000-000000009101'),
 ('00000000-0000-0000-0000-000000009102'),
 ('00000000-0000-0000-0000-000000009103');
insert into public.profiles(id,name) values
 ('00000000-0000-0000-0000-000000009101','Jamie Cole'),
 ('00000000-0000-0000-0000-000000009102','Lena Park'),
 ('00000000-0000-0000-0000-000000009103','Marco Silva');
insert into public.friendships(a,b,timezone) values
 ('00000000-0000-0000-0000-000000009101','00000000-0000-0000-0000-000000009102','UTC'),
 ('00000000-0000-0000-0000-000000009101','00000000-0000-0000-0000-000000009103','UTC');

set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000009101',true);
select public.command('create_session',jsonb_build_object('title','Leg-lock study group','venue','North Shore','timezone','UTC',
 'starts_at',now()+interval '2 days','join_mode','friends',
 'invited',jsonb_build_array('00000000-0000-0000-0000-000000009102','00000000-0000-0000-0000-000000009103')),gen_random_uuid())->>'id' as sid \gset

-- Lena declines with a note (whitespace is trimmed).
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000009102',true);
select pg_temp.assert_true(pg_temp.refused('set_rsvp',jsonb_build_object('session_id',:'sid','rsvp','declined','note',repeat('x',201))),'a note over 200 characters is refused');
select pg_temp.assert_true((select rsvp='invited' from public.session_participants where session_id=:'sid' and user_id=auth.uid()),'a refused note leaves the RSVP unchanged');
select public.command('set_rsvp',jsonb_build_object('session_id',:'sid','rsvp','declined','note','  Nursing an injury.  '),gen_random_uuid());
select pg_temp.assert_true((select rsvp='declined' from public.session_participants where session_id=:'sid' and user_id=auth.uid()),'decline is saved');
select pg_temp.assert_true(public.snapshot()->'decline_notes' @> jsonb_build_array(jsonb_build_object('session_id',:'sid','note','Nursing an injury.')),'the author sees their own trimmed note');

-- The other guest sees the decline but not the note.
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000009103',true);
select pg_temp.assert_true(public.snapshot()->'participants' @> jsonb_build_array(jsonb_build_object('session_id',:'sid','user_id','00000000-0000-0000-0000-000000009102','rsvp','declined')),'other guests still see Declined');
select pg_temp.assert_true(jsonb_array_length(public.snapshot()->'decline_notes')=0,'other guests never receive the note');
select pg_temp.assert_true(not exists(select 1 from public.session_decline_notes),'other guests cannot read the note table');
select pg_temp.assert_true(not exists(select 1 from public.notifications where kind='declined'),'other guests are not notified');

-- The organizer gets the note on the guest list and in a "declined" notification.
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000009101',true);
select pg_temp.assert_true(public.snapshot()->'decline_notes' @> jsonb_build_array(jsonb_build_object('session_id',:'sid','user_id','00000000-0000-0000-0000-000000009102','note','Nursing an injury.')),'the organizer sees the note');
select pg_temp.assert_true((select count(*)=1 from public.notifications where kind='declined' and entity_id=:'sid'
 and actor='00000000-0000-0000-0000-000000009102' and message='can''t make Leg-lock study group' and quote='Nursing an injury.'),'the organizer is notified with the note as its quote');
select pg_temp.assert_true(not exists(select 1 from public.notifications where kind='joined' and entity_id=:'sid'),'a decline no longer sends the generic "responded" row');
reset role;
select pg_temp.assert_true(exists(select 1 from public.notification_outbox o join public.notifications n on n.id=o.id where n.kind='declined'),'the decline is queued for push');
select pg_temp.assert_true(not has_table_privilege('authenticated','public.session_decline_notes','insert,update,delete'),'notes are written only through set_rsvp');
set local role authenticated;

-- Accepting retires the note; declining again without one keeps it cleared.
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000009102',true);
select public.command('set_rsvp',jsonb_build_object('session_id',:'sid','rsvp','going'),gen_random_uuid());
select pg_temp.assert_true(jsonb_array_length(public.snapshot()->'decline_notes')=0,'accepting clears the note');
select public.command('set_rsvp',jsonb_build_object('session_id',:'sid','rsvp','declined','note','   '),gen_random_uuid());
select pg_temp.assert_true(jsonb_array_length(public.snapshot()->'decline_notes')=0,'a blank note is not saved');
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000009101',true);
select pg_temp.assert_true((select count(*)=1 from public.notifications where kind='declined' and entity_id=:'sid' and quote is null),'a decline without a note still notifies, with no quote');

-- Removing the guest takes a note along.
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000009103',true);
select public.command('set_rsvp',jsonb_build_object('session_id',:'sid','rsvp','declined','note','Out of town'),gen_random_uuid());
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000009101',true);
select public.command('manage_participant',jsonb_build_object('session_id',:'sid','user_id','00000000-0000-0000-0000-000000009103','remove',true),gen_random_uuid());
reset role;
select pg_temp.assert_true(not exists(select 1 from public.session_decline_notes where user_id='00000000-0000-0000-0000-000000009103'),'removing a guest deletes their note');
rollback;
