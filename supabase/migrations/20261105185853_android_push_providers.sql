-- Add provider routing without changing the register_device contract used by shipped iOS builds.
alter table public.device_tokens
 add column provider text not null default 'apns' check(provider in ('apns','fcm')),
 add column created_at timestamptz not null default now(),
 add column last_seen_at timestamptz not null default now(),
 add column app_version text;
alter table public.device_tokens drop constraint device_tokens_environment_check;
alter table public.device_tokens add constraint device_tokens_environment_check check(
 (provider='apns' and environment in ('sandbox','production')) or (provider='fcm' and environment='production'));
create table public.notification_deliveries (
 notification_id uuid not null references public.notifications(id) on delete cascade,
 token text not null,
 delivered_at timestamptz not null default now(),
 primary key(notification_id,token)
);
alter table public.notification_deliveries enable row level security;
revoke all on public.notification_deliveries from public,anon,authenticated;
grant select,insert,delete on public.notification_deliveries to service_role;

do $migration$
declare
 definition text := pg_get_functiondef('public.command(text,jsonb,uuid)'::regprocedure);
 anchor text := $a$ elsif operation='block_user' then$a$;
 branch text := $b$ elsif operation='register_push_device' then
 if coalesce(payload->>'provider','') not in ('apns','fcm') then raise exception 'Invalid push provider'; end if;
 if coalesce(length(payload->>'token'),0) not between 1 and 4096 then raise exception 'Invalid push token'; end if;
 if not ((payload->>'provider'='apns' and payload->>'environment' in ('sandbox','production')) or (payload->>'provider'='fcm' and payload->>'environment'='production')) then raise exception 'Invalid push environment'; end if;
 insert into public.device_tokens(user_id,token,environment,provider,app_version)
 values(actor,payload->>'token',payload->>'environment',payload->>'provider',left(payload->>'app_version',80))
 on conflict on constraint device_tokens_pkey do update
 set user_id=actor,provider=excluded.provider,environment=excluded.environment,last_seen_at=now(),app_version=excluded.app_version;
$b$;
begin
 if strpos(definition,anchor)=0 or strpos(substr(definition,strpos(definition,anchor)+1),anchor)>0 or strpos(definition,'operation=''register_push_device''')>0 then
  raise exception 'Device command changed; review Android push migration';
 end if;
 execute replace(definition,anchor,branch||anchor);
end $migration$;
