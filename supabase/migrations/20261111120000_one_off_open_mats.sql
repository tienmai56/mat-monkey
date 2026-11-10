-- Open mats can be one-offs as well as weekly, and Parking joins what's available.
--
-- A one-off has occurs_on (its local date); its weekday follows from that date. Weekly
-- open mats keep occurs_on null. A one-off leaves the map once it has ended: its next
-- date is null from then on, so it no longer lists as live and can't be joined.
alter table public.open_mats add column occurs_on date;

alter table public.open_mats drop constraint open_mats_amenities_check;
alter table public.open_mats add constraint open_mats_amenities_check
 check(amenities <@ array['showers','gi_loan','nogi_loan','sandals','nail_clippers','towels','parking']::text[]);

-- Weekly: today until it ends, else next week. One-off: its date until it ends, then null.
create or replace function private.open_mat_next_on(m public.open_mats, at timestamptz default now()) returns date
language sql stable set search_path='' as $$
 with local as (select (at at time zone m.timezone) as now_local),
 clock as (select now_local, (now_local)::date as today,
  (extract(hour from now_local)*60+extract(minute from now_local))::int as minute from local)
 select case
  when m.occurs_on is not null then
   case when m.occurs_on>today or (m.occurs_on=today and minute<m.ends_minute) then m.occurs_on end
  else
   d + case when d=today and minute>=m.ends_minute then 7 else 0 end
 end
 from clock, lateral (select today + ((m.weekday-extract(isodow from now_local)::int+7)%7) as d) x
$$;
revoke all on function private.open_mat_next_on(public.open_mats,timestamptz) from public,anon,authenticated;

create or replace function private.open_mat_json(m public.open_mats, viewer uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare next_on date := private.open_mat_next_on(m); going uuid[]; known uuid[];
begin
 select coalesce(array_agg(a.user_id),'{}') into going from public.open_mat_attendees a
 where a.open_mat_id=m.id and a.occurs_on=next_on and not public.blocked(viewer,a.user_id);
 select coalesce(array_agg(g),'{}') into known from unnest(going) g
 where g=viewer or public.are_friends(viewer,g);
 return jsonb_build_object(
  'id',m.id,'created_by',m.created_by,'title',m.title,'venue',m.venue,'city',m.city,
  'weekday',m.weekday,'occurs_on',m.occurs_on,'starts_minute',m.starts_minute,'ends_minute',m.ends_minute,'timezone',m.timezone,
  'style',m.style,'amenities',to_jsonb(m.amenities),'note',m.note,'status',m.status,
  'review_note',case when viewer=m.created_by or private.is_app_admin(viewer) then m.review_note else '' end,
  'reviewed_at',m.reviewed_at,'created_at',m.created_at,'updated_at',m.updated_at,
  'creator_name',(select p.name from public.profiles p where p.id=m.created_by),
  'creator_username',(select p.username from public.profiles p where p.id=m.created_by),
  'next_on',next_on,'going_count',cardinality(going),'going_ids',to_jsonb(known),
  'me_going',viewer=any(going));
end $$;
revoke all on function private.open_mat_json(public.open_mats,uuid) from public,anon,authenticated;

-- Same board, but finished one-offs drop off the live list.
create or replace function private.open_mat_board(city text) returns jsonb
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
   and private.open_mat_next_on(m) is not null and not public.blocked(actor,m.created_by)),'[]'::jsonb),
  'review',case when admin then coalesce((select jsonb_agg(private.open_mat_json(m,actor) order by m.updated_at,m.id)
   from public.open_mats m where m.status in ('in_review','sent_back','live')),'[]'::jsonb) else '[]'::jsonb end);
end $$;
revoke all on function private.open_mat_board(text) from public,anon,authenticated;
grant execute on function private.open_mat_board(text) to authenticated;

-- Adds occurs_on (one-off) and parking. A one-off's date must be today or later, within a year.
create or replace function private.submit_open_mat(actor uuid, payload jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare m public.open_mats; target uuid := nullif(payload->>'id','')::uuid; zone text := payload->>'timezone';
 picked text[]; admin uuid; creator text; once date; day int; today date;
begin
 if not exists(select 1 from pg_timezone_names where name=zone) then raise exception 'Invalid timezone'; end if;
 if jsonb_typeof(payload->'amenities') is distinct from 'array' then raise exception 'Invalid amenities'; end if;
 select coalesce(array_agg(distinct v order by v),'{}') into picked from jsonb_array_elements_text(payload->'amenities') v;
 if not picked <@ array['showers','gi_loan','nogi_loan','sandals','nail_clippers','towels','parking']::text[] then raise exception 'Invalid amenities'; end if;
 if coalesce(payload->>'style','') not in ('gi','nogi','both') then raise exception 'Pick gi, no-gi or both'; end if;
 if (payload->>'ends_minute')::int<=(payload->>'starts_minute')::int then raise exception 'The open mat has to end after it starts'; end if;
 once := nullif(payload->>'occurs_on','')::date;
 if once is not null then
  today := (now() at time zone zone)::date;
  if once<today then raise exception 'Pick a date that hasn''t happened yet'; end if;
  if once>today+366 then raise exception 'Pick a date within the next year'; end if;
  day := extract(isodow from once)::int;
 else
  day := (payload->>'weekday')::int;
 end if;
 if target is null then
  if (select count(*) from public.open_mats o where o.created_by=actor and o.status='in_review')>=5 then
   raise exception 'You have 5 open mats waiting for review. Try again once they''re checked';
  end if;
  insert into public.open_mats(created_by,title,venue,city,weekday,occurs_on,starts_minute,ends_minute,timezone,style,amenities,note)
  values(actor,btrim(payload->>'title'),btrim(payload->>'venue'),btrim(payload->>'city'),day,once,
   (payload->>'starts_minute')::int,(payload->>'ends_minute')::int,zone,payload->>'style',picked,btrim(coalesce(payload->>'note','')))
  returning * into m;
 else
  -- Only the creator fixes their own submission, and only before it's live.
  update public.open_mats o set title=btrim(payload->>'title'),venue=btrim(payload->>'venue'),city=btrim(payload->>'city'),
   weekday=day,occurs_on=once,starts_minute=(payload->>'starts_minute')::int,ends_minute=(payload->>'ends_minute')::int,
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

-- A one-off that already ended can't be joined.
create or replace function private.set_open_mat_attendance(actor uuid, payload jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare m public.open_mats; going boolean; next_on date;
begin
 if payload ? 'going' and jsonb_typeof(payload->'going')<>'boolean' then raise exception 'Invalid choice'; end if;
 going := coalesce((payload->>'going')::boolean,true);
 select * into m from public.open_mats o where o.id=(payload->>'id')::uuid and o.status='live';
 if not found or public.blocked(actor,m.created_by) then raise exception 'That open mat isn''t on the map anymore'; end if;
 next_on := private.open_mat_next_on(m);
 if next_on is null then raise exception 'That open mat already happened'; end if;
 if going then
  insert into public.open_mat_attendees(open_mat_id,user_id,occurs_on) values(m.id,actor,next_on) on conflict do nothing;
 else
  delete from public.open_mat_attendees a where a.open_mat_id=m.id and a.user_id=actor and a.occurs_on=next_on;
 end if;
 return private.open_mat_json(m,actor);
end $$;
revoke all on function private.set_open_mat_attendance(uuid,jsonb) from public,anon,authenticated;
