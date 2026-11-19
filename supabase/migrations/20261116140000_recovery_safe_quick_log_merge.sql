-- Merge recoverable device-only quick-log details without overwriting newer server edits.
begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

alter table public.quick_logs add column hits_updated_at timestamptz;
alter table public.log_matches add column hits_updated_at timestamptz;

-- Protect every detail write already accepted by the first rollout. An empty saved list is
-- intentional too, so receipt history—not only non-empty JSON—marks it as server-owned.
with writes as (
 select actor,(request->>'id')::uuid id,max(created_at) written_at
 from public.command_receipts
 where operation in ('create_quick_log','save_quick_log_hits')
   and request ? 'hits'
   and request->>'id' ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
 group by actor,(request->>'id')::uuid
), migrated as (
 select receipts.actor,(entry->>'id')::uuid id,max(receipts.created_at) written_at
 from public.command_receipts receipts
 cross join lateral jsonb_array_elements(coalesce(receipts.request->'logs','[]'::jsonb)) entry
 where receipts.operation='migrate_quick_log_details'
   and entry->>'id' ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
 group by receipts.actor,(entry->>'id')::uuid
), protected as (
 select actor,id,max(written_at) written_at from (
  select * from writes union all select * from migrated
 ) accepted group by actor,id
)
update public.quick_logs logs set hits_updated_at=protected.written_at
from protected where logs.id=protected.id and logs.user_id=protected.actor;

update public.quick_logs set hits_updated_at=now()
where hits_updated_at is null and hits<>'[]'::jsonb;
update public.log_matches set hits_updated_at=now()
where hits_updated_at is null and hits<>'[]'::jsonb;

do $migration$
declare definition text:=pg_get_functiondef('private.training_command(text,jsonb)'::regprocedure);
begin
 definition:=replace(definition,
 $a$insert into public.quick_logs(id,user_id,logged_on,timezone,hits)
 values((payload->>'id')::uuid,actor,(payload->>'logged_on')::date,zone,details) returning * into q;$a$,
 $a$insert into public.quick_logs(id,user_id,logged_on,timezone,hits,hits_updated_at)
 values((payload->>'id')::uuid,actor,(payload->>'logged_on')::date,zone,details,
        case when payload ? 'hits' then now() end) returning * into q;$a$);
 definition:=replace(definition,
 $a$update public.quick_logs set hits=details where id=(payload->>'id')::uuid and user_id=actor returning * into q;$a$,
 $a$update public.quick_logs set hits=details,hits_updated_at=now()
 where id=(payload->>'id')::uuid and user_id=actor returning * into q;$a$);
 definition:=replace(definition,
 $a$elsif operation='migrate_quick_log_details' then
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
 return jsonb_build_object('migrated',coalesce(inserted_settings,false));$a$,
 $a$elsif operation='migrate_quick_log_details' then
 technique_list:=payload->'techniques'; details:=coalesce(payload->'logs','[]'::jsonb);
 if not private.valid_quick_log_techniques(technique_list)
 or jsonb_typeof(details)<>'array' or jsonb_array_length(details)>1000 then raise exception 'Invalid quick log migration'; end if;
 insert into public.quick_log_settings(user_id,techniques) values(actor,technique_list)
 on conflict(user_id) do nothing;
 -- Recovery is additive. Existing server techniques win; missing device-only items append.
 for entry in select value from jsonb_array_elements(technique_list) loop
  update public.quick_log_settings settings
  set techniques=settings.techniques||jsonb_build_array(entry),updated_at=now()
  where settings.user_id=actor and not exists(
   select 1 from jsonb_array_elements(settings.techniques) saved
   where saved->>'id'=entry->>'id' or lower(saved->>'name')=lower(entry->>'name')
  );
 end loop;
 for entry in select value from jsonb_array_elements(details) loop
  if jsonb_typeof(entry)<>'object' or jsonb_typeof(entry->'id') is distinct from 'string'
  or not private.valid_quick_log_hits(coalesce(entry->'hits','[]'::jsonb)) then raise exception 'Invalid quick log migration'; end if;
  -- A prior create/edit/clear owns the server value. Only untouched rollout rows recover.
  update public.quick_logs set hits=coalesce(entry->'hits','[]'::jsonb),hits_updated_at=now()
  where id=(entry->>'id')::uuid and user_id=actor and hits_updated_at is null;
 end loop;
 return jsonb_build_object('merged',true);$a$);
 definition:=replace(definition,
 $a$insert into public.log_matches(id,user_id,session_id,action_id,logged_on,logged_at,timezone,seen,restored,hits)
 values(q.id,q.user_id,s.id,entity,q.logged_on,q.logged_at,q.timezone,false,false,q.hits)
 on conflict(id) do update set action_id=excluded.action_id,seen=false,restored=false,hits=excluded.hits;$a$,
 $a$insert into public.log_matches(id,user_id,session_id,action_id,logged_on,logged_at,timezone,seen,restored,hits,hits_updated_at)
 values(q.id,q.user_id,s.id,entity,q.logged_on,q.logged_at,q.timezone,false,false,q.hits,q.hits_updated_at)
 on conflict(id) do update set action_id=excluded.action_id,seen=false,restored=false,
 hits=excluded.hits,hits_updated_at=excluded.hits_updated_at;$a$);
 definition:=replace(definition,
 $a$insert into public.quick_logs(id,user_id,logged_on,logged_at,timezone,hits)
 select id,user_id,logged_on,logged_at,timezone,hits from public.log_matches where action_id=a.id and not restored on conflict(id) do nothing;$a$,
 $a$insert into public.quick_logs(id,user_id,logged_on,logged_at,timezone,hits,hits_updated_at)
 select id,user_id,logged_on,logged_at,timezone,hits,hits_updated_at from public.log_matches
 where action_id=a.id and not restored on conflict(id) do nothing;$a$);
 definition:=replace(definition,
 $a$insert into public.quick_logs(id,user_id,logged_on,logged_at,timezone,hits)
 values(m.id,actor,m.logged_on,m.logged_at,m.timezone,m.hits) on conflict(id) do nothing;$a$,
 $a$insert into public.quick_logs(id,user_id,logged_on,logged_at,timezone,hits,hits_updated_at)
 values(m.id,actor,m.logged_on,m.logged_at,m.timezone,m.hits,m.hits_updated_at) on conflict(id) do nothing;$a$);
 if strpos(definition,$a$hits_updated_at=now()$a$)=0
 or strpos(definition,$a$and hits_updated_at is null$a$)=0
 or strpos(definition,$a$q.hits_updated_at$a$)=0
 or strpos(definition,$a$m.hits_updated_at$a$)=0 then
  raise exception 'Recovery-safe quick log dispatcher compatibility checks failed';
 end if;
 execute definition;
end $migration$;
revoke all on function private.training_command(text,jsonb) from public,anon,authenticated;

commit;
