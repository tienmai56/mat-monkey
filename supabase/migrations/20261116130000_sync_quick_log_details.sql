-- Keep private quick-log technique presets and hit counts with the account.
begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

create function private.valid_quick_log_techniques(value jsonb) returns boolean
language sql immutable security invoker set search_path='' as $$
 select case when jsonb_typeof(value) is distinct from 'array' or jsonb_array_length(value)>100 then false else
  not exists(
   select 1 from jsonb_array_elements(value) item
   where jsonb_typeof(item)<>'object'
      or jsonb_typeof(item->'id') is distinct from 'string'
      or btrim(item->>'id')<>item->>'id'
      or length(item->>'id') not between 1 and 120
      or jsonb_typeof(item->'name') is distinct from 'string'
      or btrim(item->>'name')<>item->>'name'
      or length(item->>'name') not between 1 and 120
  )
  and (select count(*)=count(distinct item->>'id') from jsonb_array_elements(value) item)
  and (select count(*)=count(distinct lower(item->>'name')) from jsonb_array_elements(value) item)
 end;
$$;

create function private.valid_quick_log_hits(value jsonb) returns boolean
language sql immutable security invoker set search_path='' as $$
 select case when jsonb_typeof(value) is distinct from 'array' or jsonb_array_length(value)>100 then false else
  not exists(
   select 1 from jsonb_array_elements(value) item
   where jsonb_typeof(item)<>'object'
      or jsonb_typeof(item->'id') is distinct from 'string'
      or btrim(item->>'id')<>item->>'id'
      or length(item->>'id') not between 1 and 120
      or jsonb_typeof(item->'name') is distinct from 'string'
      or btrim(item->>'name')<>item->>'name'
      or length(item->>'name') not between 1 and 120
      or jsonb_typeof(item->'count') is distinct from 'number'
      or (item->>'count') !~ '^[1-9][0-9]{0,8}$'
  )
  and (select count(*)=count(distinct item->>'id') from jsonb_array_elements(value) item)
 end;
$$;
revoke all on function private.valid_quick_log_techniques(jsonb),private.valid_quick_log_hits(jsonb) from public,anon,authenticated;

alter table public.quick_logs add column hits jsonb not null default '[]'::jsonb
 constraint quick_logs_valid_hits check(private.valid_quick_log_hits(hits));
alter table public.log_matches add column hits jsonb not null default '[]'::jsonb
 constraint log_matches_valid_hits check(private.valid_quick_log_hits(hits));

create table public.quick_log_settings (
 user_id uuid primary key references public.profiles on delete cascade,
 techniques jsonb not null constraint quick_log_settings_valid_techniques check(private.valid_quick_log_techniques(techniques)),
 updated_at timestamptz not null default now()
);
alter table public.quick_log_settings enable row level security;
create policy owner_read on public.quick_log_settings for select to authenticated
 using(user_id=(select auth.uid()));
grant select on public.quick_log_settings to authenticated;
revoke all on public.quick_log_settings from anon;
revoke insert,update,delete,truncate,references,trigger on public.quick_log_settings from authenticated;

-- Extend the existing private training dispatcher without replacing later training behavior.
do $migration$
declare definition text:=pg_get_functiondef('private.training_command(text,jsonb)'::regprocedure);
begin
 definition:=replace(definition,
 $a$zone text; entity uuid; changed uuid[]; q public.quick_logs;$a$,
 $a$zone text; entity uuid; changed uuid[]; q public.quick_logs;
 details jsonb; technique_list jsonb; entry jsonb; inserted_settings boolean:=false;$a$);
 definition:=replace(definition,
 $a$if operation='create_quick_log' then
 zone:=payload->>'timezone';
 if not exists(select 1 from pg_timezone_names where name=zone) then raise exception 'Invalid timezone'; end if;
 if (payload->>'logged_on')::date > (now() at time zone zone)::date then raise exception 'Future day'; end if;
 insert into public.quick_logs(id,user_id,logged_on,timezone)
 values((payload->>'id')::uuid,actor,(payload->>'logged_on')::date,zone) returning * into q;
 return jsonb_build_object('id',q.id);
 elsif operation='delete_quick_log' then$a$,
 $a$if operation='create_quick_log' then
 zone:=payload->>'timezone';
 if not exists(select 1 from pg_timezone_names where name=zone) then raise exception 'Invalid timezone'; end if;
 if (payload->>'logged_on')::date > (now() at time zone zone)::date then raise exception 'Future day'; end if;
 details:=coalesce(payload->'hits','[]'::jsonb);
 if not private.valid_quick_log_hits(details) then raise exception 'Invalid quick log details'; end if;
 -- Older clients omit techniques. Do not create a default settings row for them: a
 -- missing row is the new client's signal to migrate its device cache atomically.
 if payload ? 'techniques' then
  technique_list:=payload->'techniques';
  if not private.valid_quick_log_techniques(technique_list) then raise exception 'Invalid technique list'; end if;
  insert into public.quick_log_settings(user_id,techniques) values(actor,technique_list) on conflict(user_id) do nothing;
 end if;
 insert into public.quick_logs(id,user_id,logged_on,timezone,hits)
 values((payload->>'id')::uuid,actor,(payload->>'logged_on')::date,zone,details) returning * into q;
 return jsonb_build_object('id',q.id);
 elsif operation='save_quick_log_hits' then
 details:=coalesce(payload->'hits','[]'::jsonb);
 if not private.valid_quick_log_hits(details) then raise exception 'Invalid quick log details'; end if;
 update public.quick_logs set hits=details where id=(payload->>'id')::uuid and user_id=actor returning * into q;
 if not found then raise exception 'Quick log unavailable'; end if;
 return jsonb_build_object('id',q.id);
 elsif operation='save_quick_log_techniques' then
 technique_list:=payload->'techniques';
 if not private.valid_quick_log_techniques(technique_list) then raise exception 'Invalid technique list'; end if;
 insert into public.quick_log_settings(user_id,techniques) values(actor,technique_list)
 on conflict(user_id) do update set techniques=excluded.techniques,updated_at=now();
 elsif operation='migrate_quick_log_details' then
 technique_list:=payload->'techniques'; details:=coalesce(payload->'logs','[]'::jsonb);
 if not private.valid_quick_log_techniques(technique_list)
 or jsonb_typeof(details)<>'array' or jsonb_array_length(details)>1000 then raise exception 'Invalid quick log migration'; end if;
 insert into public.quick_log_settings(user_id,techniques) values(actor,technique_list)
 on conflict(user_id) do nothing returning true into inserted_settings;
 if coalesce(inserted_settings,false) then
  for entry in select value from jsonb_array_elements(details) loop
   if jsonb_typeof(entry)<>'object' or jsonb_typeof(entry->'id') is distinct from 'string'
   or not private.valid_quick_log_hits(coalesce(entry->'hits','[]'::jsonb)) then raise exception 'Invalid quick log migration'; end if;
   update public.quick_logs set hits=coalesce(entry->'hits','[]'::jsonb)
   where id=(entry->>'id')::uuid and user_id=actor;
  end loop;
 end if;
 return jsonb_build_object('migrated',coalesce(inserted_settings,false));
 elsif operation='delete_quick_log' then$a$);
 definition:=replace(definition,
 $a$insert into public.log_matches values(q.id,q.user_id,s.id,entity,q.logged_on,q.logged_at,q.timezone,false,false)
 on conflict(id) do update set action_id=excluded.action_id,seen=false,restored=false;$a$,
 $a$insert into public.log_matches(id,user_id,session_id,action_id,logged_on,logged_at,timezone,seen,restored,hits)
 values(q.id,q.user_id,s.id,entity,q.logged_on,q.logged_at,q.timezone,false,false,q.hits)
 on conflict(id) do update set action_id=excluded.action_id,seen=false,restored=false,hits=excluded.hits;$a$);
 definition:=replace(definition,
 $a$insert into public.quick_logs select id,user_id,logged_on,logged_at,timezone from public.log_matches where action_id=a.id and not restored on conflict(id) do nothing;$a$,
 $a$insert into public.quick_logs(id,user_id,logged_on,logged_at,timezone,hits)
 select id,user_id,logged_on,logged_at,timezone,hits from public.log_matches where action_id=a.id and not restored on conflict(id) do nothing;$a$);
 definition:=replace(definition,
 $a$insert into public.quick_logs values(m.id,actor,m.logged_on,m.logged_at,m.timezone) on conflict(id) do nothing;$a$,
 $a$insert into public.quick_logs(id,user_id,logged_on,logged_at,timezone,hits)
 values(m.id,actor,m.logged_on,m.logged_at,m.timezone,m.hits) on conflict(id) do nothing;$a$);
 if strpos(definition,$a$operation='save_quick_log_hits'$a$)=0
 or strpos(definition,$a$operation='migrate_quick_log_details'$a$)=0
 or strpos(definition,$a$q.hits$a$)=0
 or strpos(definition,$a$m.hits$a$)=0 then raise exception 'Training dispatcher compatibility checks failed'; end if;
 execute definition;
end $migration$;
revoke all on function private.training_command(text,jsonb) from public,anon,authenticated;

-- Route the new writes through the existing authenticated/idempotent command function.
do $migration$
declare definition text:=pg_get_functiondef('public.command(text,jsonb,uuid)'::regprocedure);
begin
 definition:=replace(definition,
 $a$elsif operation in ('create_quick_log','delete_quick_log','mark_training_done','undo_training_done','restore_matched_log','acknowledge_log_match') then$a$,
 $a$elsif operation in ('create_quick_log','delete_quick_log','save_quick_log_hits','save_quick_log_techniques','migrate_quick_log_details','mark_training_done','undo_training_done','restore_matched_log','acknowledge_log_match') then$a$);
 if strpos(definition,$a$'save_quick_log_hits'$a$)=0
 or strpos(definition,$a$'migrate_quick_log_details'$a$)=0 then raise exception 'Command dispatcher compatibility check failed'; end if;
 execute definition;
end $migration$;
revoke all on function public.command(text,jsonb,uuid) from public,anon;
grant execute on function public.command(text,jsonb,uuid) to authenticated;

-- Publish private details only inside the caller's RLS-scoped snapshot.
alter function public.snapshot() rename to snapshot_before_quick_log_details;
revoke all on function public.snapshot_before_quick_log_details() from public,anon;
grant execute on function public.snapshot_before_quick_log_details() to authenticated;
create function public.snapshot() returns jsonb
language sql stable security invoker set search_path='' as $$
 select public.snapshot_before_quick_log_details() || jsonb_build_object(
  'quick_log_details_available',true,
  'quick_log_techniques',(select settings.techniques from public.quick_log_settings settings where settings.user_id=auth.uid())
 );
$$;
revoke all on function public.snapshot() from public,anon;
grant execute on function public.snapshot() to authenticated;

commit;
