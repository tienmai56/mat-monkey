begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

-- The dispatcher supplies authenticated ownership and an idempotency receipt.
create function private.set_quick_log_day(payload jsonb) returns jsonb
language plpgsql security invoker set search_path='' as $$
declare
 actor uuid := auth.uid();
 day date := (payload->>'logged_on')::date;
 zone text := payload->>'timezone';
 desired uuid := (payload->>'id')::uuid;
 tracked boolean := (payload->>'tracked')::boolean;
 removed uuid[];
 existing public.quick_logs;
begin
 if actor is null or day is null or tracked is null or (tracked and desired is null)
    or zone is null
    or day > (now() at time zone zone)::date then raise exception 'Invalid quick log day'; end if;
 -- public.command already serializes writes for this actor.
 -- A rapid off/on clears the details of the logs the member explicitly untracked.
 with cleared as (
  delete from public.quick_logs where user_id=actor and logged_on=day and
   ((not tracked and not coalesce((payload->>'only_removed')::boolean,false)) or id in (select value::uuid from jsonb_array_elements_text(payload->'removed'))) returning id
 ) select coalesce(array_agg(id),'{}') into removed from cleared;
 select * into existing from public.quick_logs where user_id=actor and logged_on=day order by logged_at,id limit 1;
 if tracked and not found then
   perform private.training_command('create_quick_log',jsonb_build_object('id',desired,'logged_on',day,'timezone',zone,'hits','[]'::jsonb));
   select * into strict existing from public.quick_logs where user_id=actor and id=desired;
 end if;
 return jsonb_build_object('log',case when existing.id is not null then to_jsonb(existing) else 'null'::jsonb end,'removed',removed);
end $$;
revoke all on function private.set_quick_log_day(jsonb) from public,anon,authenticated;

do $$
declare definition text:=pg_get_functiondef('public.command(text,jsonb,uuid)'::regprocedure);
 anchor text:=' elsif operation=''save_quick_log_habits'' then';
begin
 if strpos(definition,anchor)=0 then raise exception 'Missing quick log dispatcher'; end if;
 execute replace(definition,anchor,' elsif operation=''set_quick_log_day'' then
  result:=private.set_quick_log_day(payload);' || anchor);
end $$;

-- Keep opted-in day creation on the existing receipt-based telemetry path.
do $$
declare definition text:=pg_get_functiondef('private.telemetry_command(text,jsonb,uuid,jsonb)'::regprocedure);
 anchor text:=' return result;';
begin
 if strpos(definition,anchor)=0 then raise exception 'Missing telemetry dispatcher'; end if;
 execute replace(definition,anchor,$body$
 if operation='set_quick_log_day' and result->'log'->>'id'=payload->>'id'
 and context->>'consent'='true' and not exists(select 1 from private.telemetry_optouts where user_id=actor) then
  insert into private.telemetry_outbox(actor,operation,key,context,result)
  values(actor,'create_quick_log',idempotency_key,context,jsonb_build_object('id',payload->>'id')) on conflict do nothing;
 end if;
 return result;$body$);
end $$;

-- Include the capability in incremental sync as well as the full snapshot.
do $$
begin
 if to_regprocedure('private.mobile_core()') is not null then
  alter function private.mobile_core() rename to mobile_core_before_quick_log_day;
  execute $body$create function private.mobile_core() returns jsonb
   language sql stable security invoker set search_path='' set jit=off as $fn$
    select private.mobile_core_before_quick_log_day() || '{"quick_log_day_available":true}'::jsonb;
   $fn$; $body$;
  revoke all on function private.mobile_core() from public,anon;
  grant execute on function private.mobile_core() to authenticated;
 end if;
end $$;

alter function public.snapshot() rename to snapshot_before_quick_log_day;
create function public.snapshot() returns jsonb language sql stable security invoker set search_path='' as $$
 select public.snapshot_before_quick_log_day() || '{"quick_log_day_available":true}'::jsonb;
$$;
revoke all on function public.snapshot() from public,anon;
grant execute on function public.snapshot() to authenticated;
commit;
