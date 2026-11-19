-- Preparation keeps existing invitations valid. The explicit legacy session_token
-- command retains its rotation behavior for older clients.
begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';
do $migration$
declare
 definition text := pg_get_functiondef('public.command(text,jsonb,uuid)'::regprocedure);
 anchor text := $anchor$ elsif operation='session_token' then$anchor$;
 addition text := $branch$ elsif operation='prepare_session_token' then
 entity:=nullif(payload->>'session_id','')::uuid;
 if not exists(select 1 from public.sessions where id=entity and organizer=actor and status='planned') then raise exception 'Organizer required'; end if;
 -- command already serializes requests per actor, including across devices.
 select jsonb_build_object('token',r.result->>'token','expires_at',issued_capability.expires_at)
 into result from public.command_receipts r
 join public.capabilities issued_capability
 on issued_capability.token_hash=extensions.digest(r.result->>'token','sha256')
 where r.actor=actor and r.operation in ('session_token','prepare_session_token')
 and issued_capability.owner=actor and issued_capability.kind='session'
 and issued_capability.session_id=entity and not issued_capability.revoked
 and issued_capability.expires_at>now()+interval '1 minute'
 order by r.created_at desc,r.key limit 1;
 if result is null then
 token:=encode(extensions.gen_random_bytes(32),'hex');
 insert into public.capabilities(owner,kind,session_id,token_hash,expires_at)
 values(actor,'session',entity,extensions.digest(token,'sha256'),now()+interval '1 day')
 returning * into cap;
 result:=jsonb_build_object('token',token,'expires_at',cap.expires_at);
 end if;
 elsif operation='session_token' then$branch$;
begin
 if strpos(definition,anchor)=0 then
  raise exception 'Session command changed; review invitation preparation migration';
 end if;
 execute replace(definition,anchor,addition);
end $migration$;
commit;
