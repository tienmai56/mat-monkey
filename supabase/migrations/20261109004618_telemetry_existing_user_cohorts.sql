-- Preserve true returning-user and first-activation semantics for existing members.
create or replace function private.telemetry_store(e jsonb, actor uuid, origin text) returns void
language plpgsql security definer set search_path='' as $$
declare a uuid:=(e->>'anonymous_id')::uuid; n text:=e->>'name'; t timestamptz:=(e->>'occurred_at')::timestamptz;
 p jsonb:='{}'; k text; v text; v_person text; inserted boolean; zone text;
begin
 if e->>'environment' is distinct from (select environment from private.telemetry_settings) then return; end if;
 if actor is not null then perform pg_advisory_xact_lock(hashtextextended(actor::text,0)); end if;
 if actor is not null and exists(select 1 from private.telemetry_optouts where user_id=actor) then return; end if;
 if t>now()+interval '5 minutes' or t<now()-make_interval(days=>(select retention_days from private.telemetry_settings)) then return; end if;
 if actor is not null and a is not null then
  insert into private.telemetry_identities(anonymous_id,user_id) values(a,actor) on conflict do nothing;
  if not exists(select 1 from private.telemetry_identities where anonymous_id=a and user_id=actor) then a:=null; end if;
 end if;
 -- Fixed property allowlist. Never copy notes, error messages, tokens or account metadata.
 foreach k in array array['tab_id','auth_provider','auth_attempt_id','auth_mode','creation_attempt_id','training_session_id','quick_log_id','error_code','step_id','failure_stage','attempt_stage'] loop
  v:=e->'properties'->>k;
  if v is not null and length(v)<=80 and v ~ '^[a-zA-Z0-9_.:-]+$' then p:=p||jsonb_build_object(k,v); end if;
 end loop;
 if p ? 'error_code' and p->>'error_code' not in ('cancelled','provider_unavailable','invalid_callback','auth_rejected','network','save_rejected','validation','unknown') then p:=p||'{"error_code":"unknown"}'; end if;
 if p ? 'tab_id' and p->>'tab_id' not in ('activity','training','goals','stats') then return; end if;
 if actor is null and a is null then return; end if;
 insert into private.telemetry_events(event_id,name,occurred_at,anonymous_id,user_id,session_id,app_version,platform,environment,screen,source,properties)
 values((e->>'event_id')::uuid,n,t,a,actor,(e->>'session_id')::uuid,left(coalesce(e->>'app_version','unknown'),32),
 coalesce(e->>'platform','ios'),(select environment from private.telemetry_settings),
 case when e->>'screen' in ('welcome','activity','training','goals','stats','create','quick_log','profile_setup','roll_call','widgets','stamps') then e->>'screen' else 'unknown' end,origin,p)
 on conflict do nothing returning true into inserted;
 v_person:=case when actor is not null then 'u:'||actor else 'a:'||a end;
 -- Existing app members may already have used these features before instrumentation.
 -- Read only saved-operation timestamps after this member opts in; do not backfill events.
 if actor is not null then
  insert into private.telemetry_firsts(person,name,at,session_id)
  select v_person,case r.operation when 'create_session' then 'training_session_created' else 'quick_log_created' end,min(r.created_at),null
  from public.command_receipts r where r.actor=telemetry_store.actor and r.operation in ('create_session','create_quick_log')
  group by r.operation
  on conflict(person,name) do update set at=least(telemetry_firsts.at,excluded.at);
 end if;
 if a is not null and actor is not null then
  insert into private.telemetry_firsts(person,name,at,session_id)
  select v_person,f.name,f.at,f.session_id from private.telemetry_firsts f where f.person='a:'||a
  on conflict(person,name) do update set at=least(telemetry_firsts.at,excluded.at),session_id=case when excluded.at<telemetry_firsts.at then excluded.session_id else telemetry_firsts.session_id end;
  delete from private.telemetry_firsts where telemetry_firsts.person='a:'||a;
 end if;
 if inserted and n in ('app_opened','training_session_created','quick_log_created') then
  insert into private.telemetry_firsts values(v_person,n,t,(e->>'session_id')::uuid)
  on conflict(person,name) do update set at=least(telemetry_firsts.at,excluded.at),session_id=case when excluded.at<telemetry_firsts.at then excluded.session_id else telemetry_firsts.session_id end;
 end if;
end $$;

create or replace function private.telemetry_report_page(after_seq bigint default 0) returns jsonb language plpgsql security definer set search_path='' as $$
declare rows jsonb; firsts jsonb;
begin
 perform private.telemetry_access();
 select coalesce(jsonb_agg(to_jsonb(r) order by r.seq),'[]') into rows from (
  select e.seq,e.event_id,e.name,e.occurred_at,e.received_at,e.session_id,e.platform,e.source,e.screen,e.properties,
   coalesce('u:'||e.user_id,'u:'||i.user_id,'a:'||e.anonymous_id) person
  from private.telemetry_events e left join private.telemetry_identities i using(anonymous_id)
  where e.seq>after_seq and e.environment=(select environment from private.telemetry_settings)
   and e.occurred_at>=now()-make_interval(days=>(select retention_days from private.telemetry_settings))
   and not exists(select 1 from private.telemetry_exclusions x where x.user_id=coalesce(e.user_id,i.user_id))
  order by e.seq limit 5000
 ) r;
 if after_seq=0 then
 select coalesce(jsonb_agg(to_jsonb(f)),'[]') into firsts from (
  select person,name,at,session_id from private.telemetry_firsts
  union all
  select 'u:'||u.id,'account_created',u.created_at,null::uuid from auth.users u
  where exists(select 1 from private.telemetry_firsts f where f.person='u:'||u.id)
 ) f where not exists(select 1 from private.telemetry_exclusions x where f.person='u:'||x.user_id);
 end if;
 return jsonb_build_object('events',rows,'firsts',firsts,'settings',(select to_jsonb(s)-'singleton' from private.telemetry_settings s),'server_time',now());
end $$;
