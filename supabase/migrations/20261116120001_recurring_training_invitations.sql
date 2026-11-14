-- A recurring training is one invitation, even though each occurrence keeps its
-- own participant row for attendance and per-date declines.
create table private.training_series_acceptances (
 series_id uuid not null references private.training_series(id) on delete cascade,
 user_id uuid not null references public.profiles(id) on delete cascade,
 accepted_at timestamptz not null default now(),
 primary key(series_id,user_id)
);
alter table private.training_series_acceptances enable row level security;
revoke all on private.training_series_acceptances from public,anon,authenticated;

-- Preserve the intent of people who accepted an occurrence before this behavior
-- shipped, then make the still-upcoming occurrences reflect that acceptance.
insert into private.training_series_acceptances(series_id,user_id)
select distinct s.series_id,p.user_id
from public.sessions s
join public.session_participants p on p.session_id=s.id and p.rsvp='going'
join private.training_series r on r.id=s.series_id and r.organizer<>p.user_id
where s.series_id is not null and (r.template->'invited') ? p.user_id::text
on conflict do nothing;

update public.session_participants p set rsvp='going'
from public.sessions s
join private.training_series_acceptances a on a.series_id=s.series_id
where p.session_id=s.id and p.user_id=a.user_id and p.rsvp='invited'
 and s.status='planned' and s.starts_at>now();

-- Keep the earliest invitation as the series invitation and remove the redundant
-- in-app rows (their undelivered outbox rows cascade with them).
with ranked as (
 select n.id,row_number() over(partition by s.series_id,n.recipient order by n.created_at,n.id) as position
 from public.notifications n
 join public.sessions s on s.id=n.entity_id
 where n.kind='invite' and s.series_id is not null
)
delete from public.notifications n using ranked r where n.id=r.id and r.position>1;

update public.notifications n
set dedupe_key=s.series_id::text||n.recipient::text||'series_invite'
from public.sessions s
where n.entity_id=s.id and n.kind='invite' and s.series_id is not null;

-- Newly materialized dates inherit a saved series acceptance. Pending invitees
-- still receive participant rows, but emit_notification uses one series-level key.
create or replace function private.extend_training_series(target uuid, at timestamptz) returns int
language plpgsql security definer set search_path='' as $$
declare rule private.training_series; local_day date; horizon date; occurrence uuid;
 person uuid; start_at timestamptz; made int:=0; accepted boolean;
begin
 select * into rule from private.training_series where id=target for update;
 if not found or rule.stopped then return 0; end if;
 -- Serialize materialization with an RSVP without changing the series/session lock order.
 perform pg_advisory_xact_lock(hashtextextended(rule.id::text,0));
 local_day := (at at time zone rule.timezone)::date;
 horizon := greatest(local_day,rule.starts_on)+28;
 if rule.next_on<local_day then
  rule.next_on := rule.next_on + ((local_day-rule.next_on)/(7*rule.interval_weeks))*(7*rule.interval_weeks);
 end if;
 while rule.next_on<=horizon and (rule.ends_on is null or rule.next_on<=rule.ends_on) loop
  start_at := (rule.next_on+rule.local_time) at time zone rule.timezone;
  if rule.next_on=rule.starts_on then start_at:=(rule.template->>'starts_at')::timestamptz; end if;
  if start_at>at then
   occurrence := null;
   insert into public.sessions(organizer,title,starts_at,timezone,venue,note,join_mode,series_id,series_occurs_on)
   values(rule.organizer,rule.template->>'title',start_at,rule.timezone,rule.template->>'venue',
    coalesce(rule.template->>'note',''),coalesce(rule.template->>'join_mode','friends'),rule.id,rule.next_on)
   on conflict(series_id,series_occurs_on) where series_id is not null do nothing returning id into occurrence;
   if occurrence is not null then
    insert into public.session_participants values(occurrence,rule.organizer,'going',false);
    for person in select distinct value::uuid from jsonb_array_elements_text(rule.template->'invited') loop
     if public.are_friends(rule.organizer,person) and not public.blocked(rule.organizer,person) then
      accepted := exists(select 1 from private.training_series_acceptances a
                         where a.series_id=rule.id and a.user_id=person);
      insert into public.session_participants values(occurrence,person,case when accepted then 'going' else 'invited' end,false);
      if not accepted then
       perform public.emit_notification(person,rule.organizer,'invite',occurrence,
        'invited you to '||(rule.template->>'title'),rule.id::text||person::text||'series_invite');
      end if;
     end if;
    end loop;
    made := made+1;
   end if;
  end if;
  rule.next_on := rule.next_on+7*rule.interval_weeks;
 end loop;
 update private.training_series set next_on=rule.next_on,
  stopped=(rule.ends_on is not null and rule.next_on>rule.ends_on) where id=rule.id;
 return made;
end $$;
revoke all on function private.extend_training_series(uuid,timestamptz) from public,anon,authenticated;

-- Extend the existing RSVP branch without replacing the command's other operations.
do $migration$
declare definition text:=pg_get_functiondef('public.command(text,jsonb,uuid)'::regprocedure);
 old_branch text:=$old$ if operation='set_rsvp' then
 if s.status<>'planned' or public.blocked(actor,s.organizer) then raise exception 'Session unavailable'; end if;
 if coalesce(payload->>'rsvp','') not in ('going','declined') then raise exception 'Invalid RSVP'; end if;
 if not exists(select 1 from public.session_participants where session_id=s.id and user_id=actor) then
 -- Feed discovery permits friends to join an upcoming link-visible plan only.
 if payload->>'rsvp'<>'going' or s.join_mode<>'link' or s.starts_at<=now() or not public.are_friends(actor,s.organizer) then raise exception 'Invitation required'; end if;
 insert into public.session_participants values(s.id,actor,'going',false);
 else
 if payload->>'rsvp'='declined' and exists(select 1 from public.session_participants where session_id=s.id and user_id=actor and attended) then
 update public.sessions set version=version+1 where id=s.id;
 end if;
 update public.session_participants set rsvp=payload->>'rsvp',attended=case when payload->>'rsvp'='declined' then false else attended end where session_id=s.id and user_id=actor;
 perform public.rebuild_credits(s.id);
 end if;
 perform public.emit_notification(s.organizer,actor,'joined',s.id,'responded to '||s.title,idempotency_key::text);
$old$;
 new_branch text:=$new$ if operation='set_rsvp' then
 if s.status<>'planned' or public.blocked(actor,s.organizer) then raise exception 'Session unavailable'; end if;
 if coalesce(payload->>'rsvp','') not in ('going','declined') then raise exception 'Invalid RSVP'; end if;
 if not exists(select 1 from public.session_participants where session_id=s.id and user_id=actor) then
 -- Feed discovery permits friends to join an upcoming link-visible plan only.
 if payload->>'rsvp'<>'going' or s.join_mode<>'link' or s.starts_at<=now() or not public.are_friends(actor,s.organizer) then raise exception 'Invitation required'; end if;
 insert into public.session_participants values(s.id,actor,'going',false);
 else
 if payload->>'rsvp'='declined' and exists(select 1 from public.session_participants where session_id=s.id and user_id=actor and attended) then
 update public.sessions set version=version+1 where id=s.id;
 end if;
 if payload->>'rsvp'='going' and s.series_id is not null and exists(
  select 1 from private.training_series r where r.id=s.series_id and (r.template->'invited') ? actor::text
 ) then
 perform pg_advisory_xact_lock(hashtextextended(s.series_id::text,0));
 insert into private.training_series_acceptances(series_id,user_id) values(s.series_id,actor) on conflict do nothing;
 update public.session_participants series_participant set rsvp='going'
 from public.sessions occurrence
 where series_participant.session_id=occurrence.id and series_participant.user_id=actor and occurrence.series_id=s.series_id
  and (occurrence.id=s.id or (occurrence.status='planned' and occurrence.starts_at>now()));
 else
 update public.session_participants set rsvp=payload->>'rsvp',attended=case when payload->>'rsvp'='declined' then false else attended end where session_id=s.id and user_id=actor;
 end if;
 perform public.rebuild_credits(s.id);
 end if;
 perform public.emit_notification(s.organizer,actor,'joined',s.id,'responded to '||s.title,idempotency_key::text);
$new$;
begin
 if strpos(definition,old_branch)=0 or strpos(substr(definition,strpos(definition,old_branch)+1),old_branch)>0 then
  raise exception 'RSVP command changed; review recurring invitation migration';
 end if;
 execute replace(definition,old_branch,new_branch);
end $migration$;
