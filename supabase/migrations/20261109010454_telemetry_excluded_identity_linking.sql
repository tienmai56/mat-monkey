-- Exclude authenticated internal accounts and their linked anonymous history.
create or replace function private.telemetry_ingest(batch jsonb) returns jsonb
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
   -- Link this installation even though its authenticated events are discarded.
   -- Otherwise its earlier anonymous opens remain visible in production reports.
   -- A withdrawn consent must never be revived by a delayed batch.
   if a is not null and not exists(select 1 from private.telemetry_optouts where user_id=actor) then
    perform pg_advisory_xact_lock(hashtextextended(actor::text,0));
    if exists(select 1 from private.telemetry_optouts where user_id=actor) then
     accepted:=accepted||jsonb_build_array(e->>'event_id'); continue;
    end if;
    insert into private.telemetry_identities(anonymous_id,user_id) values(a,actor) on conflict do nothing;
    if exists(select 1 from private.telemetry_identities where anonymous_id=a and user_id=actor) then
     insert into private.telemetry_firsts(person,name,at,session_id)
     select 'u:'||actor,f.name,f.at,f.session_id from private.telemetry_firsts f where f.person='a:'||a
     on conflict(person,name) do update set at=least(telemetry_firsts.at,excluded.at),session_id=case when excluded.at<telemetry_firsts.at then excluded.session_id else telemetry_firsts.session_id end;
     delete from private.telemetry_firsts where person='a:'||a;
    end if;
   end if;
   accepted:=accepted||jsonb_build_array(e->>'event_id'); continue;
  end if;
  -- Known automated SDK clients are excluded. Public endpoints still require gateway rate limiting.
  if coalesce(current_setting('request.headers',true),'') ~* '(bot|crawler|spider|headless|playwright)' then continue; end if;
  perform private.telemetry_store(e,actor,case when n='auth_succeeded' then 'auth' else 'frontend' end);
  accepted:=accepted||jsonb_build_array(e->>'event_id');
 end loop;
 return jsonb_build_object('accepted',accepted);
end $$;
