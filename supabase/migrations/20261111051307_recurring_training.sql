-- Saved repeat rules; only ordinary session occurrences are exposed to clients.
-- A rolling four-week window avoids creating an unbounded set of invitations.
create table private.training_series (
 id uuid primary key default gen_random_uuid(),
 organizer uuid not null references public.profiles(id) on delete cascade,
 template jsonb not null,
 timezone text not null,
 local_time time not null,
 starts_on date not null check(isfinite(starts_on)),
 next_on date not null check(isfinite(next_on)),
 interval_weeks int not null check(interval_weeks in (1,2)),
 ends_on date check(isfinite(ends_on) and ends_on>=starts_on),
 stopped boolean not null default false
);
alter table private.training_series enable row level security;
revoke all on private.training_series from public,anon,authenticated;
create index training_series_organizer on private.training_series(organizer);
create index training_series_due on private.training_series(next_on) where not stopped;

alter table public.sessions add column series_id uuid references private.training_series(id) on delete set null;
alter table public.sessions add column series_occurs_on date;
create unique index sessions_series_occurrence on public.sessions(series_id,series_occurs_on) where series_id is not null;

-- Internal worker: lock the rule and advance its civil-date cursor. Individual
-- edits/cancellations never move the cursor back, so a deleted date stays deleted.
create function private.extend_training_series(target uuid, at timestamptz) returns int
language plpgsql security definer set search_path='' as $$
declare rule private.training_series; local_day date; horizon date; occurrence uuid;
 person uuid; start_at timestamptz; made int:=0;
begin
 select * into rule from private.training_series where id=target for update;
 if not found or rule.stopped then return 0; end if;
 local_day := (at at time zone rule.timezone)::date;
 horizon := greatest(local_day,rule.starts_on)+28;
 -- Catch up after downtime without inviting anyone to a past occurrence.
 if rule.next_on<local_day then
  rule.next_on := rule.next_on + ((local_day-rule.next_on)/(7*rule.interval_weeks))*(7*rule.interval_weeks);
 end if;
 while rule.next_on<=horizon and (rule.ends_on is null or rule.next_on<=rule.ends_on) loop
  start_at := (rule.next_on+rule.local_time) at time zone rule.timezone;
  -- Keep the user's exact first instant even in an ambiguous autumn hour.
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
     -- Unfollowing, blocking or deleting a partner prevents new invitations.
     if public.are_friends(rule.organizer,person) and not public.blocked(rule.organizer,person) then
      insert into public.session_participants values(occurrence,person,'invited',false);
      perform public.emit_notification(person,rule.organizer,'invite',occurrence,
       'invited you to '||(rule.template->>'title'),occurrence::text||person::text||'invite');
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

create function private.create_training_series(actor uuid,payload jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare zone text:=payload->>'timezone'; first_at timestamptz:=(payload->>'starts_at')::timestamptz;
 first_on date; last_on date:=nullif(payload->>'ends_on','')::date;
 weeks int:=(payload->>'interval_weeks')::int; person uuid; series uuid; first_id uuid;
begin
 if actor is null or actor is distinct from auth.uid() then raise exception 'Authentication required'; end if;
 if not exists(select 1 from pg_timezone_names where name=zone) then raise exception 'Invalid timezone'; end if;
 if weeks is null or weeks not in (1,2) then raise exception 'Choose weekly or every 2 weeks'; end if;
 if first_at is null or not isfinite(first_at) or first_at<=now() or first_at>now()+interval '1 year' then
  raise exception 'Choose a future date and time within the next year';
 end if;
 first_on := (first_at at time zone zone)::date;
 if last_on is not null and (not isfinite(last_on) or last_on<first_on) then raise exception 'End date must follow the first training'; end if;
 if jsonb_typeof(payload->'invited') is distinct from 'array' then raise exception 'Invalid invitation list'; end if;
 if (select count(*) from private.training_series where organizer=actor and not stopped)>=20 then
  raise exception 'You have 20 repeating trainings. Stop one before adding another';
 end if;
 for person in select distinct value::uuid from jsonb_array_elements_text(payload->'invited') loop
  if not public.are_friends(actor,person) or public.blocked(actor,person) then raise exception 'Invite friends only'; end if;
 end loop;
 insert into private.training_series(organizer,template,timezone,local_time,starts_on,next_on,interval_weeks,ends_on)
 values(actor,payload||jsonb_build_object('title',btrim(payload->>'title'),'venue',btrim(payload->>'venue')),
  zone,(first_at at time zone zone)::time,first_on,first_on,weeks,last_on) returning id into series;
 perform private.extend_training_series(series,now());
 select id into first_id from public.sessions where series_id=series order by series_occurs_on limit 1;
 return jsonb_build_object('id',first_id,'series_id',series);
end $$;
revoke all on function private.create_training_series(uuid,jsonb) from public,anon,authenticated;

create function private.stop_training_series(actor uuid,target uuid) returns jsonb
language plpgsql security definer set search_path='' as $$
declare session public.sessions;
begin
 if actor is null or actor is distinct from auth.uid() then raise exception 'Authentication required'; end if;
 -- Use the same rule lock as the worker, so cancellation cannot race new dates.
 perform 1 from private.training_series where id=target and organizer=actor for update;
 if not found then raise exception 'Organizer required'; end if;
 update private.training_series set stopped=true where id=target;
 for session in select * from public.sessions where series_id=target and status='planned' and starts_at>now() for update loop
  update public.sessions set status='cancelled',version=version+1 where id=session.id;
  perform public.emit_notification(p.user_id,actor,'session_cancelled',session.id,'cancelled '||session.title,
   session.id::text||p.user_id::text||'series_cancelled')
   from public.session_participants p where p.session_id=session.id and p.user_id<>actor;
 end loop;
 return jsonb_build_object('series_id',target);
end $$;
revoke all on function private.stop_training_series(uuid,uuid) from public,anon,authenticated;

create function public.materialize_recurring_training(at timestamptz default now()) returns int
language plpgsql security definer set search_path='' as $$
declare rule private.training_series; made int:=0;
begin
 for rule in select * from private.training_series
  where not stopped and next_on<=greatest((at at time zone timezone)::date,starts_on)+28
  order by next_on for update skip locked limit 200 loop
  made := made+private.extend_training_series(rule.id,at);
 end loop;
 return made;
end $$;
revoke all on function public.materialize_recurring_training(timestamptz) from public,anon,authenticated;
grant execute on function public.materialize_recurring_training(timestamptz) to service_role;

-- Preserve every existing command, its authorization and idempotency receipts.
do $migration$
declare definition text:=pg_get_functiondef('public.command(text,jsonb,uuid)'::regprocedure);
 anchor text:=$a$ elsif operation='create_session' then$a$;
 branch text:=$b$ elsif operation='create_recurring_session' then
 result:=private.create_training_series(actor,payload);
 elsif operation='stop_recurring_session' then
 result:=private.stop_training_series(actor,(payload->>'series_id')::uuid);
$b$;
begin
 if strpos(definition,anchor)=0 or strpos(substr(definition,strpos(definition,anchor)+1),anchor)>0 then
  raise exception 'Session command changed; review recurring training migration';
 end if;
 execute replace(definition,anchor,branch||anchor);
end $migration$;

-- The existing hosted notification setup already enables pg_cron. Environments
-- without it must enable pg_cron and run this same job before shipping the client.
do $$ begin
 if exists(select 1 from pg_extension where extname='pg_cron') then
  perform cron.schedule('recurring-training','7 * * * *','select public.materialize_recurring_training()');
 end if;
end $$;
