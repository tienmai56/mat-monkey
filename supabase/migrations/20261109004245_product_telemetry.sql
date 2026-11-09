-- First-party, opt-in product telemetry. Raw data is never exposed through tables.
create schema if not exists private;
create table private.telemetry_settings (
 singleton boolean primary key default true check(singleton), timezone text not null default 'America/Los_Angeles',
 retention_days int not null default 180 check(retention_days between 7 and 730), environment text not null default 'production'
);
insert into private.telemetry_settings default values;
create table private.telemetry_admins(user_id uuid primary key references auth.users on delete cascade);
create table private.telemetry_exclusions(user_id uuid primary key references auth.users on delete cascade, reason text not null check(reason in ('internal','test','automation')));
create table private.telemetry_identities(anonymous_id uuid primary key, user_id uuid not null references auth.users on delete cascade, linked_at timestamptz not null default now());
create index telemetry_identities_user on private.telemetry_identities(user_id);
create table private.telemetry_events (
 seq bigint generated always as identity primary key, event_id uuid not null unique, name text not null,
 schema_version int not null default 1 check(schema_version=1), occurred_at timestamptz not null, received_at timestamptz not null default now(),
 anonymous_id uuid, user_id uuid references auth.users on delete cascade, session_id uuid,
 app_version text not null, platform text not null check(platform in ('ios','android','web','backend')), environment text not null,
 screen text not null, source text not null check(source in ('frontend','auth','backend')), properties jsonb not null default '{}'
);
create index telemetry_events_time on private.telemetry_events(environment,occurred_at);
create index telemetry_events_user on private.telemetry_events(user_id,occurred_at);
create index telemetry_events_anon on private.telemetry_events(anonymous_id);
create unique index telemetry_saved_session on private.telemetry_events((properties->>'training_session_id')) where name='training_session_created';
create unique index telemetry_saved_quick_log on private.telemetry_events((properties->>'quick_log_id')) where name='quick_log_created';
-- Minimal lifetime markers prevent repeat activation after raw retention expiry.
create table private.telemetry_outbox(
 actor uuid not null references auth.users on delete cascade, operation text not null, key uuid not null,
 context jsonb not null, result jsonb not null, created_at timestamptz not null default now(),
 primary key(actor,operation,key)
);
alter table private.telemetry_outbox enable row level security;
create table private.telemetry_firsts(person text not null, name text not null, at timestamptz not null, session_id uuid, primary key(person,name));
create table private.telemetry_optouts(user_id uuid primary key references auth.users on delete cascade);
alter table private.telemetry_events enable row level security;
alter table private.telemetry_settings enable row level security;
alter table private.telemetry_admins enable row level security;
alter table private.telemetry_exclusions enable row level security;
alter table private.telemetry_identities enable row level security;
alter table private.telemetry_firsts enable row level security;
alter table private.telemetry_optouts enable row level security;
revoke all on private.telemetry_settings,private.telemetry_admins,private.telemetry_exclusions,private.telemetry_identities,private.telemetry_events,private.telemetry_firsts,private.telemetry_optouts,private.telemetry_outbox from public,anon,authenticated;

create function private.telemetry_store(e jsonb, actor uuid, origin text) returns void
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

create function private.telemetry_ingest(batch jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare e jsonb; n text; actor uuid:=auth.uid(); accepted jsonb:='[]'; a uuid; linked uuid;
begin
 if jsonb_typeof(batch)<>'array' or jsonb_array_length(batch)>50 or octet_length(batch::text)>65536 then raise exception 'Invalid batch'; end if;
 for e in select value from jsonb_array_elements(batch) loop
  n:=e->>'name';
  if coalesce((e->>'schema_version')::int,0)<>1 then continue; end if;
  if n not in ('app_opened','google_auth_clicked','auth_succeeded','auth_failed','navigation_clicked','training_session_creation_started','training_session_creation_failed','quick_log_tapped','quick_log_failed','onboarding_step_viewed','onboarding_step_completed') then continue; end if;
  -- An authenticated session is required for successful authentication events.
  if n='auth_succeeded' and actor is null then continue; end if;
  a:=(e->>'anonymous_id')::uuid;
  select user_id into linked from private.telemetry_identities where anonymous_id=a;
  -- A queue from another signed-in account must never be assigned to this account.
  if linked is not null and actor is distinct from linked then continue; end if;
  if (select count(*) from private.telemetry_events where anonymous_id=a and received_at>now()-interval '1 minute')>=240 then continue; end if;
  if exists(select 1 from private.telemetry_exclusions where user_id=actor) then
   accepted:=accepted||jsonb_build_array(e->>'event_id'); continue;
  end if;
  -- Known automated SDK clients are excluded. Public endpoints still require gateway rate limiting.
  if coalesce(current_setting('request.headers',true),'') ~* '(bot|crawler|spider|headless|playwright)' then continue; end if;
  perform private.telemetry_store(e,actor,case when n='auth_succeeded' then 'auth' else 'frontend' end);
  accepted:=accepted||jsonb_build_array(e->>'event_id');
 end loop;
 return jsonb_build_object('accepted',accepted);
end $$;
create function public.telemetry_ingest(batch jsonb) returns jsonb language sql security invoker set search_path='' as $$ select private.telemetry_ingest(batch) $$;

-- A receipt is inserted only after the command has saved its entities. This row and
-- the event commit atomically; both disappear on rollback. Existing retries reuse receipts.
create function private.telemetry_receipt() returns trigger language plpgsql security definer set search_path='' as $$
declare c jsonb:=new.context; n text; p jsonb; e jsonb;
begin
 if new.operation not in ('create_session','create_quick_log','save_profile') or coalesce(c->>'consent','false')<>'true' then return new; end if;
 if new.operation='save_profile' and exists(select 1 from private.telemetry_events where user_id=new.actor and name='onboarding_step_completed' and properties->>'step_id'='profile_setup') then return new; end if;
 n:=case new.operation when 'create_session' then 'training_session_created' when 'create_quick_log' then 'quick_log_created' else 'onboarding_step_completed' end;
 p:=jsonb_build_object('creation_attempt_id',new.key::text);
 if new.operation='save_profile' then p:=p||'{"step_id":"profile_setup"}';
 else p:=p||jsonb_build_object(case when new.operation='create_session' then 'training_session_id' else 'quick_log_id' end,new.result->>'id'); end if;
 e:=c||jsonb_build_object('event_id',gen_random_uuid(),'name',n,'occurred_at',new.created_at,'properties',p);
 perform private.telemetry_store(e,new.actor,'backend');
 return new;
exception when others then
 raise warning 'Telemetry receipt pending reconciliation';
 return new;
end $$;
create trigger telemetry_committed_command after insert on private.telemetry_outbox for each row execute function private.telemetry_receipt();

-- Preserve the existing command payload and idempotency comparison unchanged.
create function private.telemetry_command(operation text,payload jsonb,idempotency_key uuid,context jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare result jsonb; actor uuid:=auth.uid();
begin
 if actor is null then raise exception 'Authentication required'; end if;
 result:=public.command(operation,payload,idempotency_key);
 if operation in ('create_session','create_quick_log','save_profile') and context->>'consent'='true'
 and not exists(select 1 from private.telemetry_optouts where user_id=actor) then
  insert into private.telemetry_outbox(actor,operation,key,context,result)
  values(actor,operation,idempotency_key,context,result) on conflict do nothing;
 end if;
 return result;
end $$;
create function public.telemetry_command(operation text,payload jsonb,idempotency_key uuid,context jsonb) returns jsonb
language sql security invoker set search_path='' as $$ select private.telemetry_command(operation,payload,idempotency_key,context) $$;

create function private.telemetry_access() returns void language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is null or not exists(select 1 from private.telemetry_admins where user_id=auth.uid()) then raise insufficient_privilege using message='Analytics administrator access required'; end if;
end $$;
create function private.telemetry_report_page(after_seq bigint default 0) returns jsonb language plpgsql security definer set search_path='' as $$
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
 select coalesce(jsonb_agg(to_jsonb(f)),'[]') into firsts from private.telemetry_firsts f
 where not exists(select 1 from private.telemetry_exclusions x where f.person='u:'||x.user_id);
 end if;
 return jsonb_build_object('events',rows,'firsts',firsts,'settings',(select to_jsonb(s)-'singleton' from private.telemetry_settings s),'server_time',now());
end $$;
create function public.telemetry_report_page(after_seq bigint default 0) returns jsonb language sql security invoker set search_path='' as $$ select private.telemetry_report_page(after_seq) $$;

create function private.telemetry_erase(target uuid) returns void language plpgsql security definer set search_path='' as $$
begin
 delete from private.telemetry_outbox where actor=target;
 delete from private.telemetry_events where user_id=target or anonymous_id in(select anonymous_id from private.telemetry_identities where user_id=target);
 delete from private.telemetry_firsts where person='u:'||target or person in(select 'a:'||anonymous_id from private.telemetry_identities where user_id=target);
 delete from private.telemetry_identities where user_id=target;
end $$;
create function private.telemetry_delete_user() returns trigger language plpgsql security definer set search_path='' as $$
begin perform private.telemetry_erase(old.id); return old; end $$;
create trigger telemetry_delete_account before delete on auth.users for each row execute function private.telemetry_delete_user();
create function private.telemetry_consent(enabled boolean, anonymous uuid) returns void language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is not null then
  perform pg_advisory_xact_lock(hashtextextended(auth.uid()::text,0));
  if enabled then delete from private.telemetry_optouts where user_id=auth.uid();
  else perform private.telemetry_erase(auth.uid()); insert into private.telemetry_optouts values(auth.uid()) on conflict do nothing; end if;
 elsif not enabled then
  -- Only unclaimed anonymous history may be deleted without authentication.
  delete from private.telemetry_events where anonymous_id=anonymous and user_id is null and not exists(select 1 from private.telemetry_identities where anonymous_id=anonymous);
  delete from private.telemetry_firsts where person='a:'||anonymous and not exists(select 1 from private.telemetry_identities where anonymous_id=anonymous);
 end if;
end $$;
create function public.telemetry_consent(enabled boolean, anonymous uuid) returns void language sql security invoker set search_path='' as $$ select private.telemetry_consent(enabled,anonymous) $$;
create function private.telemetry_purge() returns void language sql security definer set search_path='' as $$
 delete from private.telemetry_outbox where created_at<now()-make_interval(days=>(select retention_days from private.telemetry_settings));
 delete from private.telemetry_events where received_at<now()-make_interval(days=>(select retention_days from private.telemetry_settings));
 delete from private.telemetry_firsts f where person like 'a:%' and at<now()-make_interval(days=>(select retention_days from private.telemetry_settings)) and not exists(select 1 from private.telemetry_events e where 'a:'||e.anonymous_id=f.person);
$$;
create function private.telemetry_reconcile() returns void language plpgsql security definer set search_path='' as $$
declare r record; c jsonb; n text; p jsonb;
begin
 for r in select * from private.telemetry_outbox o where operation in ('create_session','create_quick_log')
 and context->>'consent'='true'
 and created_at>=now()-make_interval(days=>(select retention_days from private.telemetry_settings))
 and not exists(select 1 from private.telemetry_events e where e.properties->>case when operation='create_session' then 'training_session_id' else 'quick_log_id' end=o.result->>'id') loop
  begin
   c:=r.context;
   n:=case r.operation when 'create_session' then 'training_session_created' else 'quick_log_created' end;
   p:=jsonb_build_object('creation_attempt_id',r.key::text,case when r.operation='create_session' then 'training_session_id' else 'quick_log_id' end,r.result->>'id');
   perform private.telemetry_store(c||jsonb_build_object('event_id',gen_random_uuid(),'name',n,'occurred_at',r.created_at,'properties',p),r.actor,'backend');
  exception when others then raise warning 'Telemetry receipt still pending'; end;
 end loop;
end $$;
-- Enable daily retention when pg_cron is installed (Supabase production supports it).
do $$ begin
 if exists(select 1 from pg_extension where extname='pg_cron') then
  perform cron.schedule('telemetry-reconcile','*/15 * * * *','select private.telemetry_reconcile()');
  perform cron.schedule('telemetry-retention','17 8 * * *','select private.telemetry_purge()');
 end if;
end $$;
revoke all on function private.telemetry_store(jsonb,uuid,text),private.telemetry_ingest(jsonb),private.telemetry_receipt(),private.telemetry_access(),private.telemetry_report_page(bigint),private.telemetry_erase(uuid),private.telemetry_delete_user(),private.telemetry_consent(boolean,uuid),private.telemetry_purge(),private.telemetry_reconcile(),private.telemetry_command(text,jsonb,uuid,jsonb) from public,anon,authenticated;
revoke all on function public.telemetry_ingest(jsonb),public.telemetry_report_page(bigint),public.telemetry_consent(boolean,uuid) from public,anon,authenticated;
grant usage on schema private to anon,authenticated;
grant execute on function private.telemetry_ingest(jsonb),private.telemetry_consent(boolean,uuid) to anon,authenticated;
grant execute on function private.telemetry_report_page(bigint) to authenticated;
grant execute on function public.telemetry_ingest(jsonb),public.telemetry_consent(boolean,uuid) to anon,authenticated;
grant execute on function public.telemetry_report_page(bigint) to authenticated;

revoke all on function public.telemetry_command(text,jsonb,uuid,jsonb) from public,anon,authenticated;
grant execute on function public.telemetry_command(text,jsonb,uuid,jsonb),private.telemetry_command(text,jsonb,uuid,jsonb) to authenticated;
