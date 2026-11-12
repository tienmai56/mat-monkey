\set ON_ERROR_STOP on
begin;
create function pg_temp.assert_true(value boolean,message text) returns void language plpgsql as $$ begin if value is distinct from true then raise exception 'Assertion failed: %',message; end if; end $$;
create function pg_temp.refused(operation text,payload jsonb) returns boolean language plpgsql as $$ begin perform public.command(operation,payload,gen_random_uuid()); return false; exception when others then return true; end $$;

insert into auth.users(id) values
 ('00000000-0000-0000-0000-000000000751'),('00000000-0000-0000-0000-000000000752'),('00000000-0000-0000-0000-000000000753');
insert into public.profiles(id,name) values
 ('00000000-0000-0000-0000-000000000751','Creator'),('00000000-0000-0000-0000-000000000752','Recipient'),('00000000-0000-0000-0000-000000000753','Private attendee');
insert into public.open_mats(created_by,title,venue,city,weekday,occurs_on,starts_minute,ends_minute,timezone,style,status,note,review_note)
values('00000000-0000-0000-0000-000000000751','Holiday open mat','Gym','San Francisco',extract(isodow from current_date+3),current_date+3,
 660,780,'America/Los_Angeles','both','live','Inside the app only','Admin feedback') returning id as mid \gset
insert into public.open_mat_attendees values(:'mid','00000000-0000-0000-0000-000000000753',current_date+3,now());

set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000751',true);
select public.command('open_mat_token',jsonb_build_object('id',:'mid'),gen_random_uuid())->>'token' as token \gset
select pg_temp.assert_true(public.command('open_mat_token',jsonb_build_object('id',:'mid'),gen_random_uuid())->>'token'=:'token','repeated copies reuse an active token');
select pg_temp.assert_true(length(:'token')=64,'uses existing invitation token format');

-- Public web/social previews use the existing session contract without identifying attendees.
set local role anon;
select public.invitation_preview('session',:'token') as preview \gset
select pg_temp.assert_true(:'preview'::jsonb @> '{"kind":"session","title":"Holiday open mat","venue":"Gym","timezone":"America/Los_Angeles","focus":[],"participants":[],"participant_count":1}', 'website summary contract');
select pg_temp.assert_true((:'preview'::jsonb->>'starts_at')::timestamptz=((current_date+3+time '11:00') at time zone 'America/Los_Angeles'),'preview uses the open mat civil date and timezone');
select pg_temp.assert_true(not (:'preview'::jsonb ?| array['id','note','review_note','created_by','going_ids']),'preview excludes private details');
select pg_temp.assert_true(public.invitation_preview('goal',:'token') is null,'wrong preview route unavailable');
select pg_temp.assert_true(public.invitation_preview('session','not-a-token') is null,'invalid token unavailable');

-- Recipients outside the city use the very same join_link command as training links.
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000752',true);
select pg_temp.assert_true(jsonb_array_length(public.open_mat_board('Austin')->'live')=0,'out-of-city recipient has no access before opening link');
select gen_random_uuid() as redeem_key \gset
select pg_temp.assert_true(public.command('join_link',jsonb_build_object('token',:'token'),:'redeem_key')->>'open_mat_id'=:'mid','existing invitation handler returns open mat destination');
select pg_temp.assert_true((select count(*)=1 from jsonb_array_elements(public.open_mat_board('Austin')->'live') m where m->>'id'=:'mid'),'shared open mat is available outside its city');
select pg_temp.assert_true((select count(*)=1 from jsonb_array_elements(public.open_mat_board('San Francisco')->'live') m where m->>'id'=:'mid'),'city and link access do not duplicate the mat');
select pg_temp.assert_true((select m->>'review_note'='' and not (m->>'me_going')::boolean
 from jsonb_array_elements(public.open_mat_board('Austin')->'live') m where m->>'id'=:'mid'),'opening does not join or expose admin feedback');
select public.command('join_link',jsonb_build_object('token',:'token'),:'redeem_key');
select public.command('join_link',jsonb_build_object('token',:'token'),gen_random_uuid());
select pg_temp.assert_true((select not (m->>'me_going')::boolean from jsonb_array_elements(public.open_mat_board('Austin')->'live') m where m->>'id'=:'mid'),'replays and fresh opens never RSVP');

-- Explicit join and leave retain the usual open mat semantics after repeated opens.
select public.command('set_open_mat_attendance',jsonb_build_object('id',:'mid','going',true,'occurs_on',current_date+3),gen_random_uuid());
select public.command('join_link',jsonb_build_object('token',:'token'),gen_random_uuid());
select pg_temp.assert_true((select (m->>'me_going')::boolean and (m->>'going_count')::int=2 from jsonb_array_elements(public.open_mat_board('Austin')->'live') m where m->>'id'=:'mid'),'existing going response is preserved');
select public.command('set_open_mat_attendance',jsonb_build_object('id',:'mid','going',false,'occurs_on',current_date+3),gen_random_uuid());
select public.command('join_link',jsonb_build_object('token',:'token'),gen_random_uuid());
select pg_temp.assert_true((select not (m->>'me_going')::boolean from jsonb_array_elements(public.open_mat_board('Austin')->'live') m where m->>'id'=:'mid'),'reopening after leaving does not rejoin');
select pg_temp.assert_true(pg_temp.refused('set_open_mat_attendance',jsonb_build_object('id',:'mid','going',true,'occurs_on',current_date+10)),'stale screen cannot RSVP to another date');
select pg_temp.assert_true(pg_temp.refused('open_mat_token',jsonb_build_object('id',:'mid','occurs_on',current_date+10)),'stale screen cannot share another date');
select public.command('open_mat_token',jsonb_build_object('id',:'mid'),gen_random_uuid())->>'token' as forwarded \gset
select pg_temp.assert_true(public.invitation_preview('session',:'token') is not null and public.invitation_preview('session',:'forwarded') is not null,'non-organizer can share without revoking earlier links');

reset role;
select pg_temp.assert_true((select count(*)=1 from private.open_mat_link_access where user_id='00000000-0000-0000-0000-000000000752' and open_mat_id=:'mid'),'repeated redemptions produce one access grant');
select pg_temp.assert_true((select count(*)=1 from public.open_mat_attendees where open_mat_id=:'mid'),'previews, copying and redemption leave other attendance unchanged');
select pg_temp.assert_true(not exists(select 1 from public.sessions where title='Holiday open mat'),'sharing creates no shadow training session');
select pg_temp.assert_true(not has_table_privilege('authenticated','private.open_mat_link_access','SELECT'),'link grants are private');
select pg_temp.assert_true(not has_function_privilege('authenticated','private.open_mat_token(uuid,jsonb)','EXECUTE'),'cannot bypass command authentication/receipts');
select pg_temp.assert_true(not has_function_privilege('anon','public.command(text,jsonb,uuid)','EXECUTE'),'anonymous writes remain denied');
select pg_temp.assert_true(not has_function_privilege('anon','private.invitation_preview_before_open_mats(text,text)','EXECUTE'),'old preview implementation is not another exposed endpoint');

-- Revocation and expiration apply to existing recipients too.
update public.capabilities set revoked=true where token_hash=extensions.digest(:'token','sha256');
set local role authenticated;
select pg_temp.assert_true(public.invitation_preview('session',:'token') is null and pg_temp.refused('join_link',jsonb_build_object('token',:'token')),'revoked link rejected');
reset role;
update public.capabilities set revoked=false,expires_at=now()-interval '1 second' where token_hash=extensions.digest(:'token','sha256');
set local role authenticated;
select pg_temp.assert_true(public.invitation_preview('session',:'token') is null and pg_temp.refused('join_link',jsonb_build_object('token',:'token')),'expired link rejected');
reset role;
update public.capabilities set expires_at=now()+interval '10 days' where token_hash=extensions.digest(:'token','sha256');
insert into public.blocks(actor,target) values('00000000-0000-0000-0000-000000000751','00000000-0000-0000-0000-000000000752');
set local role authenticated;
select pg_temp.assert_true(pg_temp.refused('join_link',jsonb_build_object('token',:'token')) and pg_temp.refused('open_mat_token',jsonb_build_object('id',:'mid')),'blocked recipient cannot open or share');
select pg_temp.assert_true(jsonb_array_length(public.open_mat_board('Austin')->'live')=0,'blocking removes previously granted board access');
reset role;
delete from public.blocks where actor='00000000-0000-0000-0000-000000000751';

-- A changed date, moderation or unpublishing invalidates links and existing grants.
update public.open_mats set occurs_on=current_date+10 where id=:'mid';
set local role authenticated;
select pg_temp.assert_true(public.invitation_preview('session',:'token') is null and pg_temp.refused('join_link',jsonb_build_object('token',:'token')),'old date cannot silently open the following occurrence');
select pg_temp.assert_true(jsonb_array_length(public.open_mat_board('Austin')->'live')=0,'old date grant does not reveal another occurrence');
reset role;
update public.open_mats set occurs_on=current_date+3,status='sent_back' where id=:'mid';
set local role authenticated;
select pg_temp.assert_true(public.invitation_preview('session',:'token') is null and pg_temp.refused('join_link',jsonb_build_object('token',:'token')) and pg_temp.refused('open_mat_token',jsonb_build_object('id',:'mid')),'sent-back mat cannot be shared or opened');
reset role;
update public.open_mats set status='live' where id=:'mid';
set local role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000751',true);
select public.command('unpublish_open_mat',jsonb_build_object('id',:'mid'),gen_random_uuid());
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000752',true);
select pg_temp.assert_true(public.invitation_preview('session',:'token') is null and pg_temp.refused('join_link',jsonb_build_object('token',:'token')),'unpublished link rejected');
select pg_temp.assert_true(jsonb_array_length(public.open_mat_board('Austin')->'live')=0,'unpublished mat leaves recipient board');

-- Weekly copies bind to the next date, not the whole series, and expire at its end.
reset role;
insert into public.open_mats(created_by,title,venue,city,weekday,starts_minute,ends_minute,timezone,style,status)
values('00000000-0000-0000-0000-000000000751','Weekly open mat','Gym','San Francisco',extract(isodow from current_date+2),660,780,'UTC','gi','live') returning id as weekly \gset
set local role authenticated;
select public.command('open_mat_token',jsonb_build_object('id',:'weekly'),gen_random_uuid())->>'token' as weekly_token \gset
reset role;
select pg_temp.assert_true((select c.open_mat_occurs_on=private.open_mat_next_on(m)
 and c.expires_at=(c.open_mat_occurs_on+time '13:00') at time zone 'UTC'
 from public.capabilities c join public.open_mats m on m.id=c.open_mat_id where c.token_hash=extensions.digest(:'weekly_token','sha256')),'weekly token date and expiry match its occurrence');
rollback;
