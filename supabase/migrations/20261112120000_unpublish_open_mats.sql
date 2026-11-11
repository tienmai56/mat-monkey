-- Organizers can unpublish their open mat, and always see their own live ones.
--
-- unpublish_open_mat (creator only) archives the open mat: it leaves the map, Free open
-- mats and the review list, and can't be joined. Everyone going to an upcoming date gets
-- an open_mat_cancelled notification from the organizer.
--
-- open_mat_board's live list now also includes the caller's own live open mats, so an
-- organizer finds theirs even when their home gym's city reads differently.

create function private.unpublish_open_mat(actor uuid, payload jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare m public.open_mats; person uuid; today date;
begin
 update public.open_mats o set status='archived',updated_at=now()
 where o.id=(payload->>'id')::uuid and o.created_by=actor and o.status<>'archived' returning * into m;
 if not found then raise exception 'That open mat isn''t yours to unpublish, or it''s already off the map'; end if;
 today := (now() at time zone m.timezone)::date;
 for person in select distinct a.user_id from public.open_mat_attendees a
  where a.open_mat_id=m.id and a.occurs_on>=today and a.user_id<>actor loop
  perform public.emit_notification(person,actor,'open_mat_cancelled',m.id,
   'unpublished '||m.title||' at '||m.venue||'. It''s off the map.',m.id::text||':cancelled:'||person::text);
 end loop;
 return jsonb_build_object('id',m.id,'status',m.status);
end $$;
revoke all on function private.unpublish_open_mat(uuid,jsonb) from public,anon,authenticated;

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
 branch text := $b$ elsif operation='unpublish_open_mat' then
 result:=private.unpublish_open_mat(actor,payload);
$b$;
begin
 if strpos(definition,anchor)=0 or strpos(substr(definition,strpos(definition,anchor)+1),anchor)>0 then
  raise exception 'Session command changed; review unpublish open mats migration';
 end if;
 if strpos(definition,'operation=''unpublish_open_mat''')>0 then
  raise exception 'unpublish_open_mat already exists; review unpublish open mats migration';
 end if;
 execute replace(definition,anchor,branch||anchor);
end $migration$;
