-- Transactional regression: synthetic accounts and all writes roll back.
begin;
create function pg_temp.assert_activity(ok boolean, message text) returns void
language plpgsql as $$ begin if ok is distinct from true then raise exception '%',message; end if; end $$;
create function pg_temp.refuse_activity(payload jsonb) returns boolean
language plpgsql as $$ begin perform public.command('set_rsvp',payload,gen_random_uuid()); return false; exception when others then return true; end $$;
create temp table activity_fixture(name text primary key,id uuid default gen_random_uuid());
insert into activity_fixture(name) values ('host'),('friend'),('stranger'),('invited'),('declined'),('blocked'),('open'),('private'),('past'),('completed'),('cancelled');
grant select on activity_fixture to authenticated;
insert into auth.users(id) select id from activity_fixture where name in ('host','friend','stranger','invited','declined','blocked');
insert into public.profiles(id,name) select id,'Activity regression '||name from activity_fixture where name in ('host','friend','stranger','invited','declined','blocked');
insert into public.friendships(a,b,timezone)
select least(h.id,f.id),greatest(h.id,f.id),'UTC' from activity_fixture h cross join activity_fixture f
where h.name='host' and f.name in ('friend','invited','declined','blocked');
insert into public.blocks(actor,target) select h.id,f.id from activity_fixture h cross join activity_fixture f where h.name='host' and f.name='blocked';
insert into public.sessions(id,organizer,title,starts_at,timezone,venue,join_mode,status)
select s.id,h.id,'Activity regression '||s.name,now()+case when s.name='past' then interval '-1 day' else interval '1 day' end,'UTC','Test gym',
case when s.name='private' then 'friends' else 'link' end,
case when s.name in ('completed','cancelled') then s.name else 'planned' end
from activity_fixture h cross join activity_fixture s where h.name='host' and s.name in ('open','private','past','completed','cancelled');
insert into public.session_participants(session_id,user_id,rsvp)
select s.id,h.id,'going' from activity_fixture s cross join activity_fixture h where h.name='host' and s.name in ('open','private','past','completed','cancelled');
insert into public.session_participants(session_id,user_id,rsvp)
select s.id,f.id,f.name from activity_fixture s cross join activity_fixture f where s.name='open' and f.name in ('invited','declined');
set local role authenticated;
select set_config('request.jwt.claim.sub',(select id::text from activity_fixture where name='friend'),true);
select pg_temp.assert_activity((select count(*)=1 from public.sessions where id in (select id from activity_fixture where name in ('open','private','past','completed','cancelled'))),'Only future link plan is readable');
select pg_temp.assert_activity((select public.snapshot()->'activity_sessions' @> jsonb_build_array(jsonb_build_object('id',id)) from activity_fixture where name='open'),'Friend discovers plan in snapshot');
select pg_temp.assert_activity(not has_function_privilege('anon','private.can_discover_session(uuid)','execute'),'Anonymous discovery is forbidden');
select pg_temp.assert_activity(not exists(select 1 from public.session_participants where user_id=auth.uid()),'Discovery does not RSVP');
select pg_temp.assert_activity(pg_temp.refuse_activity(jsonb_build_object('session_id',(select id from activity_fixture where name='private'),'rsvp','going')),'Private plans require an invitation');
select pg_temp.assert_activity(pg_temp.refuse_activity(jsonb_build_object('session_id',(select id from activity_fixture where name='past'),'rsvp','going')),'Past plans cannot be joined from discovery');
select pg_temp.assert_activity(public.snapshot() ?& array['session_photo_comments_available','quick_logs','invitation_previews'],'Snapshot preserves existing extensions');
select set_config('request.jwt.claim.sub',(select id::text from activity_fixture where name='stranger'),true);
select pg_temp.assert_activity(pg_temp.refuse_activity(jsonb_build_object('session_id',(select id from activity_fixture where name='open'),'rsvp','going')),'stranger cannot join by session ID');
select pg_temp.assert_activity(not exists(select 1 from jsonb_array_elements(public.snapshot()->'activity_sessions') s where s->>'id'=(select id::text from activity_fixture where name='open')),'stranger cannot discover plan');
select set_config('request.jwt.claim.sub',(select id::text from activity_fixture where name='blocked'),true);
select pg_temp.assert_activity(pg_temp.refuse_activity(jsonb_build_object('session_id',(select id from activity_fixture where name='open'),'rsvp','going')),'blocked cannot join by session ID');
select pg_temp.assert_activity(not exists(select 1 from jsonb_array_elements(public.snapshot()->'activity_sessions') s where s->>'id'=(select id::text from activity_fixture where name='open')),'blocked cannot discover plan');
select set_config('request.jwt.claim.sub',(select id::text from activity_fixture where name='invited'),true);
select pg_temp.assert_activity(not exists(select 1 from jsonb_array_elements(public.snapshot()->'activity_sessions') s where s->>'id'=(select id::text from activity_fixture where name='open')),'invited cannot discover plan');
select set_config('request.jwt.claim.sub',(select id::text from activity_fixture where name='declined'),true);
select pg_temp.assert_activity(not exists(select 1 from jsonb_array_elements(public.snapshot()->'activity_sessions') s where s->>'id'=(select id::text from activity_fixture where name='open')),'declined cannot discover plan');
select set_config('request.jwt.claim.sub',(select id::text from activity_fixture where name='friend'),true);
select public.command('set_rsvp',jsonb_build_object('session_id',(select id from activity_fixture where name='open'),'rsvp','going'),gen_random_uuid());
select pg_temp.assert_activity((select public.snapshot()->'sessions' @> jsonb_build_array(jsonb_build_object('id',id)) from activity_fixture where name='open'),'Joined plan enters personal schedule');
select pg_temp.assert_activity(not exists(select 1 from jsonb_array_elements(public.snapshot()->'activity_sessions') s where s->>'id'=(select id::text from activity_fixture where name='open')),'Joined plan is not duplicated');
select pg_temp.assert_activity((select not attended from public.session_participants where session_id=(select id from activity_fixture where name='open') and user_id=auth.uid()),'Joining grants no training credit');
reset role;
select 'Activity regression passed' as result;
rollback;
