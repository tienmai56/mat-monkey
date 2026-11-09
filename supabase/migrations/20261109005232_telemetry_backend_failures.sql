-- Catch business errors inside a subtransaction, so an observable backend failure
-- can commit independently of the failed save. Raw error text is returned only to
-- the caller, as before; analytics receive a fixed code and stable attempt ID.
create or replace function private.telemetry_command(operation text,payload jsonb,idempotency_key uuid,context jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare result jsonb; actor uuid:=auth.uid(); failure_message text; failure_state text;
begin
 if actor is null then raise exception 'Authentication required'; end if;
 begin
  result:=public.command(operation,payload,idempotency_key);
 exception when others then
  get stacked diagnostics failure_message=message_text,failure_state=returned_sqlstate;
  if operation in ('create_session','create_quick_log') and context->>'consent'='true' then
   begin
    perform private.telemetry_store(context||jsonb_build_object(
     'event_id',md5(idempotency_key::text||':failure')::uuid,
     'name',case operation when 'create_session' then 'training_session_creation_failed' else 'quick_log_failed' end,
     'occurred_at',clock_timestamp(),
     'properties',jsonb_build_object('creation_attempt_id',idempotency_key::text,'error_code','save_rejected','failure_stage','backend')),
     actor,'backend');
   exception when others then raise warning 'Telemetry failure event unavailable'; end;
  end if;
  return jsonb_build_object('_telemetry_error',jsonb_build_object('message',failure_message,'code',failure_state));
 end;
 if operation in ('create_session','create_quick_log','save_profile') and context->>'consent'='true'
 and not exists(select 1 from private.telemetry_optouts where user_id=actor) then
  insert into private.telemetry_outbox(actor,operation,key,context,result)
  values(actor,operation,idempotency_key,context,result) on conflict do nothing;
 end if;
 return result;
end $$;
