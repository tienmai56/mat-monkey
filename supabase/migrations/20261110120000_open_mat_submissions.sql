-- Free open mats: members add their gym's weekly open mat, a Mat Monkey admin reviews it,
-- and once it's live everyone whose home gym is in the same city can see it and join.
--
-- Lifecycle: in_review → live, or in_review → sent_back → (creator fixes it) → in_review.
-- A note is required to send one back and optional on approval; both reach the creator
-- as a notification and stay on the open mat as review_note.
--
-- Tables are read only through open_mat_board(); every write goes through command()
-- (submit_open_mat, review_open_mat, set_open_mat_attendance), so the actor lock, rate
-- limit and idempotency receipts are the same as every other operation.
--
-- Joiners you aren't connected to are returned as a count only, never by id or name.
create schema if not exists private;
revoke all on schema private from public,anon;
grant usage on schema private to authenticated;

-- Who can review submissions. Only the service role (SQL editor) adds or removes rows.
create table private.app_admins(
 user_id uuid primary key references public.profiles(id) on delete cascade,
 added_at timestamptz not null default now()
);
revoke all on private.app_admins from public,anon,authenticated;

create function private.is_app_admin(person uuid) returns boolean
language sql stable security definer set search_path='' as $$
 select exists(select 1 from private.app_admins a where a.user_id=person)
$$;
revoke all on function private.is_app_admin(uuid) from public,anon,authenticated;

-- Cities are free text from Apple Maps, matched case-insensitively with spaces collapsed.
create function private.city_key(city text) returns text
language sql immutable parallel safe set search_path='' as $$
 select nullif(lower(regexp_replace(btrim(coalesce(city,'')),'\s+',' ','g')),'')
$$;
revoke all on function private.city_key(text) from public,anon,authenticated;

create table public.open_mats(
 id uuid primary key default gen_random_uuid(),
 created_by uuid not null references public.profiles(id) on delete cascade,
 title text not null check(length(btrim(title)) between 1 and 160),
 venue text not null check(length(btrim(venue)) between 1 and 240),
 city text not null check(length(btrim(city)) between 1 and 120),
 -- ISO weekday: 1 is Monday, 7 is Sunday. Times are minutes after local midnight.
 weekday int not null check(weekday between 1 and 7),
 starts_minute int not null check(starts_minute between 0 and 1439),
 ends_minute int not null check(ends_minute between 1 and 1440),
 timezone text not null,
 style text not null check(style in ('gi','nogi','both')),
 amenities text[] not null default '{}'
  check(amenities <@ array['showers','gi_loan','nogi_loan','sandals','nail_clippers','towels']::text[]),
 note text not null default '' check(length(note)<=1000),
 status text not null default 'in_review' check(status in ('in_review','sent_back','live','archived')),
 review_note text not null default '' check(length(review_note)<=1000),
 reviewed_by uuid references public.profiles(id) on delete set null,
 reviewed_at timestamptz,
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now(),
 check(ends_minute>starts_minute)
);
create index open_mats_live_city on public.open_mats(private.city_key(city)) where status='live';
create index open_mats_creator on public.open_mats(created_by,updated_at desc);
create index open_mats_review on public.open_mats(status,updated_at) where status in ('in_review','sent_back');

-- One row per person per date they're going.
create table public.open_mat_attendees(
 open_mat_id uuid not null references public.open_mats(id) on delete cascade,
 user_id uuid not null references public.profiles(id) on delete cascade,
 occurs_on date not null,
 joined_at timestamptz not null default now(),
 primary key(open_mat_id,user_id,occurs_on)
);
create index open_mat_attendees_user on public.open_mat_attendees(user_id);

alter table public.open_mats enable row level security;
alter table public.open_mat_attendees enable row level security;
revoke all on public.open_mats,public.open_mat_attendees from public,anon,authenticated;

-- The next date this open mat happens in its own timezone: today until it ends, else next week.
create function private.open_mat_next_on(m public.open_mats, at timestamptz default now()) returns date
language sql stable set search_path='' as $$
 with local as (select (at at time zone m.timezone) as now_local)
 select d + case when d=(now_local)::date
   and extract(hour from now_local)*60+extract(minute from now_local)>=m.ends_minute then 7 else 0 end
 from local, lateral (select (now_local)::date + ((m.weekday-extract(isodow from now_local)::int+7)%7) as d) x
$$;
revoke all on function private.open_mat_next_on(public.open_mats,timestamptz) from public,anon,authenticated;

-- What the client shows for one open mat. Going people are named only when the viewer is
-- connected to them (or is them); everyone else counts.
create function private.open_mat_json(m public.open_mats, viewer uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare next_on date := private.open_mat_next_on(m); going uuid[]; known uuid[];
begin
 select coalesce(array_agg(a.user_id),'{}') into going from public.open_mat_attendees a
 where a.open_mat_id=m.id and a.occurs_on=next_on and not public.blocked(viewer,a.user_id);
 select coalesce(array_agg(g),'{}') into known from unnest(going) g
 where g=viewer or public.are_friends(viewer,g);
 return jsonb_build_object(
  'id',m.id,'created_by',m.created_by,'title',m.title,'venue',m.venue,'city',m.city,
  'weekday',m.weekday,'starts_minute',m.starts_minute,'ends_minute',m.ends_minute,'timezone',m.timezone,
  'style',m.style,'amenities',to_jsonb(m.amenities),'note',m.note,'status',m.status,
  -- Review details belong to the creator and admins.
  'review_note',case when viewer=m.created_by or private.is_app_admin(viewer) then m.review_note else '' end,
  'reviewed_at',m.reviewed_at,'created_at',m.created_at,'updated_at',m.updated_at,
  'creator_name',(select p.name from public.profiles p where p.id=m.created_by),
  'creator_username',(select p.username from public.profiles p where p.id=m.created_by),
  'next_on',next_on,'going_count',cardinality(going),'going_ids',to_jsonb(known),
  'me_going',viewer=any(going));
end $$;
revoke all on function private.open_mat_json(public.open_mats,uuid) from public,anon,authenticated;

-- Everything Activity and the review screen need in one call:
--   admin  whether the caller reviews submissions
--   mine   the caller's own open mats (any status but archived), newest first
--   live   live open mats in `city`, soonest first
--   review every submission waiting for review or sent back (admins only)
create function private.open_mat_board(city text) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare actor uuid := auth.uid(); admin boolean; key text := private.city_key(city);
begin
 if actor is null then return jsonb_build_object('admin',false,'mine','[]'::jsonb,'live','[]'::jsonb,'review','[]'::jsonb); end if;
 admin := private.is_app_admin(actor);
 return jsonb_build_object(
  'admin',admin,
  'mine',coalesce((select jsonb_agg(private.open_mat_json(m,actor) order by m.updated_at desc,m.id)
   from public.open_mats m where m.created_by=actor and m.status<>'archived'),'[]'::jsonb),
  'live',coalesce((select jsonb_agg(private.open_mat_json(m,actor) order by private.open_mat_next_on(m),m.starts_minute,m.id)
   from public.open_mats m where m.status='live' and key is not null and private.city_key(m.city)=key
   and not public.blocked(actor,m.created_by)),'[]'::jsonb),
  'review',case when admin then coalesce((select jsonb_agg(private.open_mat_json(m,actor) order by m.updated_at,m.id)
   from public.open_mats m where m.status in ('in_review','sent_back','live')),'[]'::jsonb) else '[]'::jsonb end);
end $$;
revoke all on function private.open_mat_board(text) from public,anon,authenticated;
grant execute on function private.open_mat_board(text) to authenticated;

create function public.open_mat_board(city text) returns jsonb
language sql stable security invoker set search_path='' as $$ select private.open_mat_board(city) $$;
revoke all on function public.open_mat_board(text) from public,anon,authenticated;
grant execute on function public.open_mat_board(text) to authenticated;

-- Notifications from the Mat Monkey team have no actor, so the push reads as the app.
create function private.notify_open_mat(recipient uuid, kind text, m public.open_mats, heading text, body text, dedupe text)
returns void language plpgsql security definer set search_path='' as $$
declare n uuid;
begin
 insert into public.notifications(recipient,actor,kind,entity_id,title,message,dedupe_key)
 values(recipient,null,kind,m.id,left(heading,200),body,dedupe)
 on conflict(dedupe_key) do nothing returning id into n;
 if n is not null then insert into public.notification_outbox(id) values(n); end if;
end $$;
revoke all on function private.notify_open_mat(uuid,text,public.open_mats,text,text,text) from public,anon,authenticated;

-- New or fixed: validate, save as in_review, and let admins know.
create function private.submit_open_mat(actor uuid, payload jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare m public.open_mats; target uuid := nullif(payload->>'id','')::uuid; zone text := payload->>'timezone';
 picked text[]; admin uuid; creator text;
begin
 if not exists(select 1 from pg_timezone_names where name=zone) then raise exception 'Invalid timezone'; end if;
 if jsonb_typeof(payload->'amenities') is distinct from 'array' then raise exception 'Invalid amenities'; end if;
 select coalesce(array_agg(distinct v order by v),'{}') into picked from jsonb_array_elements_text(payload->'amenities') v;
 if not picked <@ array['showers','gi_loan','nogi_loan','sandals','nail_clippers','towels']::text[] then raise exception 'Invalid amenities'; end if;
 if coalesce(payload->>'style','') not in ('gi','nogi','both') then raise exception 'Pick gi, no-gi or both'; end if;
 if (payload->>'ends_minute')::int<=(payload->>'starts_minute')::int then raise exception 'The open mat has to end after it starts'; end if;
 if target is null then
  if (select count(*) from public.open_mats o where o.created_by=actor and o.status='in_review')>=5 then
   raise exception 'You have 5 open mats waiting for review. Try again once they''re checked';
  end if;
  insert into public.open_mats(created_by,title,venue,city,weekday,starts_minute,ends_minute,timezone,style,amenities,note)
  values(actor,btrim(payload->>'title'),btrim(payload->>'venue'),btrim(payload->>'city'),(payload->>'weekday')::int,
   (payload->>'starts_minute')::int,(payload->>'ends_minute')::int,zone,payload->>'style',picked,btrim(coalesce(payload->>'note','')))
  returning * into m;
 else
  -- Only the creator fixes their own submission, and only before it's live.
  update public.open_mats o set title=btrim(payload->>'title'),venue=btrim(payload->>'venue'),city=btrim(payload->>'city'),
   weekday=(payload->>'weekday')::int,starts_minute=(payload->>'starts_minute')::int,ends_minute=(payload->>'ends_minute')::int,
   timezone=zone,style=payload->>'style',amenities=picked,note=btrim(coalesce(payload->>'note','')),
   status='in_review',updated_at=now()
  where o.id=target and o.created_by=actor and o.status in ('in_review','sent_back') returning * into m;
  if not found then raise exception 'That open mat can''t be changed anymore'; end if;
 end if;
 select p.name into creator from public.profiles p where p.id=actor;
 for admin in select a.user_id from private.app_admins a where a.user_id<>actor loop
  perform private.notify_open_mat(admin,'open_mat_review',m,'Open mat to review',
   creator||' added '||m.title||' at '||m.venue||'.',m.id::text||':review:'||extract(epoch from m.updated_at)::text||':'||admin::text);
 end loop;
 return private.open_mat_json(m,actor);
end $$;
revoke all on function private.submit_open_mat(uuid,jsonb) from public,anon,authenticated;

-- Admins approve (note optional) or send back (note required). Approving a live one again
-- only updates the note; sending a live one back takes it off the map.
create function private.review_open_mat(actor uuid, payload jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare m public.open_mats; decision text := payload->>'decision'; remark text := btrim(coalesce(payload->>'note',''));
begin
 if not private.is_app_admin(actor) then raise exception 'Only Mat Monkey admins can review open mats'; end if;
 if decision not in ('approve','send_back') then raise exception 'Approve or send back'; end if;
 if decision='send_back' and remark='' then raise exception 'Add a note so they know what to fix'; end if;
 if length(remark)>1000 then raise exception 'Keep the note under 1,000 characters'; end if;
 update public.open_mats o set status=case when decision='approve' then 'live' else 'sent_back' end,
  review_note=remark,reviewed_by=actor,reviewed_at=now(),updated_at=now()
 where o.id=(payload->>'id')::uuid and o.status in ('in_review','sent_back','live') returning * into m;
 if not found then raise exception 'That open mat isn''t waiting for review'; end if;
 if decision='approve' then
  perform private.notify_open_mat(m.created_by,'open_mat_live',m,'Your '||m.title||' is live',
   case when remark='' then 'Anyone in '||m.city||' can join it now.' else remark end,
   m.id::text||':live:'||extract(epoch from m.reviewed_at)::text);
 else
  perform private.notify_open_mat(m.created_by,'open_mat_sent_back',m,'Your '||m.title||' needs a tweak',remark,
   m.id::text||':sent_back:'||extract(epoch from m.reviewed_at)::text);
 end if;
 return private.open_mat_json(m,actor);
end $$;
revoke all on function private.review_open_mat(uuid,jsonb) from public,anon,authenticated;

-- Going (default) or not going to the next date of a live open mat.
create function private.set_open_mat_attendance(actor uuid, payload jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare m public.open_mats; going boolean;
begin
 if payload ? 'going' and jsonb_typeof(payload->'going')<>'boolean' then raise exception 'Invalid choice'; end if;
 going := coalesce((payload->>'going')::boolean,true);
 select * into m from public.open_mats o where o.id=(payload->>'id')::uuid and o.status='live';
 if not found or public.blocked(actor,m.created_by) then raise exception 'That open mat isn''t on the map anymore'; end if;
 if going then
  insert into public.open_mat_attendees(open_mat_id,user_id,occurs_on) values(m.id,actor,private.open_mat_next_on(m))
  on conflict do nothing;
 else
  delete from public.open_mat_attendees a where a.open_mat_id=m.id and a.user_id=actor and a.occurs_on=private.open_mat_next_on(m);
 end if;
 return private.open_mat_json(m,actor);
end $$;
revoke all on function private.set_open_mat_attendance(uuid,jsonb) from public,anon,authenticated;

-- Add the three operations to command(), keeping every other operation exactly as deployed.
do $migration$
declare
 definition text := pg_get_functiondef('public.command(text,jsonb,uuid)'::regprocedure);
 anchor text := $a$ elsif operation='create_session' then$a$;
 branch text := $b$ elsif operation='submit_open_mat' then
 result:=private.submit_open_mat(actor,payload);
 elsif operation='review_open_mat' then
 result:=private.review_open_mat(actor,payload);
 elsif operation='set_open_mat_attendance' then
 result:=private.set_open_mat_attendance(actor,payload);
$b$;
begin
 if strpos(definition,anchor)=0 or strpos(substr(definition,strpos(definition,anchor)+1),anchor)>0 then
  raise exception 'Session command changed; review open mat submissions migration';
 end if;
 if strpos(definition,'operation=''submit_open_mat''')>0 then
  raise exception 'submit_open_mat already exists; review open mat submissions migration';
 end if;
 execute replace(definition,anchor,branch||anchor);
end $migration$;
