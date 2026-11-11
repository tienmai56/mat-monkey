-- "New open mat near you": when an admin first approves an open mat, everyone whose home
-- gym is in the same city hears about it, once per open mat.
--
-- The app works out your city from your home gym (Apple Maps) and saves it privately with
-- set_home_city; it's never shown to anyone. Profile › Account › "Open mats near me"
-- (set_open_mat_alerts, on by default) turns these off. The creator, people blocking or
-- blocked by the creator and one-offs that already ended are skipped. Approvals in a
-- member's late evening or night (8 PM–9 AM local) wait in the outbox until 9 AM, and the
-- worker delivers them as quiet pushes; an open mat unpublished meanwhile isn't pushed.
alter table public.account_settings add column home_city text check(home_city is null or length(home_city)<=120);
alter table public.account_settings add column open_mat_alerts boolean not null default true;
create index account_settings_home_city on public.account_settings(private.city_key(home_city))
 where private.city_key(home_city) is not null;

-- The worker checks an open mat is still live before pushing.
grant select on public.open_mats to service_role;

-- 9 AM local when it's 8 PM or later, or before 9 AM; otherwise now.
create function private.daytime_send_at(zone text, at timestamptz default now()) returns timestamptz
language sql stable set search_path='' as $$
 with local as (select (at at time zone coalesce(zone,'UTC')) as t)
 select case
  when extract(hour from t)>=20 then ((t::date+1)+time '09:00') at time zone coalesce(zone,'UTC')
  when extract(hour from t)<9 then (t::date+time '09:00') at time zone coalesce(zone,'UTC')
  else at end
 from local
$$;
revoke all on function private.daytime_send_at(text,timestamptz) from public,anon,authenticated;

-- "Every Saturday, 11:00 AM–1:00 PM" or "Sat, Nov 14, 10:00 AM–12:00 PM".
create function private.open_mat_when(m public.open_mats) returns text
language sql immutable set search_path='' as $$
 select case when m.occurs_on is null
   then 'Every '||btrim(to_char(date '2024-01-01'+(m.weekday-1),'Day'))
   else to_char(m.occurs_on,'Dy, Mon FMDD') end
  ||', '||to_char(time '00:00'+make_interval(mins=>m.starts_minute),'FMHH12:MI AM')
  ||'–'||to_char(time '00:00'+make_interval(mins=>least(m.ends_minute,1439)),'FMHH12:MI AM')
$$;
revoke all on function private.open_mat_when(public.open_mats) from public,anon,authenticated;

create function private.announce_open_mat(m public.open_mats) returns void
language plpgsql security definer set search_path='' as $$
begin
 if m.status<>'live' or private.open_mat_next_on(m) is null or private.city_key(m.city) is null then return; end if;
 with recipients as (
  select s.user_id,s.timezone from public.account_settings s join public.profiles p on p.id=s.user_id
  where s.open_mat_alerts and private.city_key(s.home_city)=private.city_key(m.city)
  and s.user_id<>m.created_by and not public.blocked(s.user_id,m.created_by) and not public.blocked(m.created_by,s.user_id)
 ), sent as (
  insert into public.notifications(recipient,actor,kind,entity_id,title,message,dedupe_key)
  select r.user_id,null,'open_mat_nearby',m.id,'New open mat near you',
   m.title||' at '||m.venue||' · '||private.open_mat_when(m),m.id::text||':nearby:'||r.user_id::text
  from recipients r
  on conflict(dedupe_key) do nothing returning id,recipient
 )
 insert into public.notification_outbox(id,next_attempt)
 select sent.id,private.daytime_send_at(r.timezone) from sent join recipients r on r.user_id=sent.recipient;
end $$;
revoke all on function private.announce_open_mat(public.open_mats) from public,anon,authenticated;

-- Same review as before, plus the city announcement the first time one goes live.
create or replace function private.review_open_mat(actor uuid, payload jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare m public.open_mats; decision text := payload->>'decision'; remark text := btrim(coalesce(payload->>'note','')); was text;
begin
 if not private.is_app_admin(actor) then raise exception 'Only Mat Monkey admins can review open mats'; end if;
 if decision not in ('approve','send_back') then raise exception 'Approve or send back'; end if;
 if decision='send_back' and remark='' then raise exception 'Add a note so they know what to fix'; end if;
 if length(remark)>1000 then raise exception 'Keep the note under 1,000 characters'; end if;
 select o.status into was from public.open_mats o where o.id=(payload->>'id')::uuid for update;
 update public.open_mats o set status=case when decision='approve' then 'live' else 'sent_back' end,
  review_note=remark,reviewed_by=actor,reviewed_at=now(),updated_at=now()
 where o.id=(payload->>'id')::uuid and o.status in ('in_review','sent_back','live') returning * into m;
 if not found then raise exception 'That open mat isn''t waiting for review'; end if;
 if decision='approve' then
  perform private.notify_open_mat(m.created_by,'open_mat_live',m,'Your '||m.title||' is live',
   case when remark='' then 'Anyone in '||m.city||' can join it now.' else remark end,
   m.id::text||':live:'||extract(epoch from m.reviewed_at)::text);
  if was<>'live' then perform private.announce_open_mat(m); end if;
 else
  perform private.notify_open_mat(m.created_by,'open_mat_sent_back',m,'Your '||m.title||' needs a tweak',remark,
   m.id::text||':sent_back:'||extract(epoch from m.reviewed_at)::text);
 end if;
 return private.open_mat_json(m,actor);
end $$;
revoke all on function private.review_open_mat(uuid,jsonb) from public,anon,authenticated;

-- The board also tells the app the saved city and the setting, so it only saves changes.
create or replace function private.open_mat_board(city text) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare actor uuid := auth.uid(); admin boolean; key text := private.city_key(city); s public.account_settings;
begin
 if actor is null then return jsonb_build_object('admin',false,'mine','[]'::jsonb,'live','[]'::jsonb,'review','[]'::jsonb); end if;
 admin := private.is_app_admin(actor);
 select * into s from public.account_settings a where a.user_id=actor;
 return jsonb_build_object(
  'admin',admin,
  'home_city',s.home_city,
  'alerts',coalesce(s.open_mat_alerts,true),
  'mine',coalesce((select jsonb_agg(private.open_mat_json(m,actor) order by m.updated_at desc,m.id)
   from public.open_mats m where m.created_by=actor and m.status<>'archived'),'[]'::jsonb),
  'live',coalesce((select jsonb_agg(private.open_mat_json(m,actor) order by private.open_mat_next_on(m),m.starts_minute,m.id)
   from public.open_mats m where m.status='live'
   and (m.created_by=actor or (key is not null and private.city_key(m.city)=key))
   and private.open_mat_next_on(m) is not null and not public.blocked(actor,m.created_by)),'[]'::jsonb),
  'review',case when admin then coalesce((select jsonb_agg(private.open_mat_json(m,actor) order by m.updated_at,m.id)
   from public.open_mats m where m.status in ('in_review','sent_back','live')),'[]'::jsonb) else '[]'::jsonb end);
end $$;
revoke all on function private.open_mat_board(text) from public,anon,authenticated;
grant execute on function private.open_mat_board(text) to authenticated;

do $migration$
declare
 definition text := pg_get_functiondef('public.command(text,jsonb,uuid)'::regprocedure);
 anchor text := $a$ elsif operation='create_session' then$a$;
 branch text := $b$ elsif operation='set_home_city' then
 -- The city found for your home gym, kept private. Empty clears it.
 if length(btrim(coalesce(payload->>'city','')))>120 then raise exception 'Invalid city'; end if;
 insert into public.account_settings(user_id) values(actor) on conflict(user_id) do nothing;
 update public.account_settings set home_city=nullif(btrim(coalesce(payload->>'city','')),'') where user_id=actor;
 result:=jsonb_build_object('home_city',(select home_city from public.account_settings where user_id=actor));
 elsif operation='set_open_mat_alerts' then
 if jsonb_typeof(payload->'enabled') is distinct from 'boolean' then raise exception 'Invalid choice'; end if;
 insert into public.account_settings(user_id) values(actor) on conflict(user_id) do nothing;
 update public.account_settings set open_mat_alerts=(payload->>'enabled')::boolean where user_id=actor;
 result:=jsonb_build_object('enabled',(payload->>'enabled')::boolean);
$b$;
begin
 if strpos(definition,anchor)=0 or strpos(substr(definition,strpos(definition,anchor)+1),anchor)>0 then
  raise exception 'Session command changed; review open mat city alerts migration';
 end if;
 if strpos(definition,'operation=''set_home_city''')>0 then
  raise exception 'set_home_city already exists; review open mat city alerts migration';
 end if;
 execute replace(definition,anchor,branch||anchor);
end $migration$;
