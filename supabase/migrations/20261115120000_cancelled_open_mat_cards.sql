-- Retain non-interactive cancelled cards for notified participants.
-- No description, review feedback, amenities or attendee data is exposed.

create or replace function private.open_mat_board(city text) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare actor uuid := auth.uid(); admin boolean; key text := private.city_key(city); s public.account_settings;
begin
 if actor is null then return jsonb_build_object('admin',false,'mine','[]'::jsonb,'live','[]'::jsonb,'review','[]'::jsonb,'cancelled','[]'::jsonb); end if;
 admin := private.is_app_admin(actor);
 select * into s from public.account_settings a where a.user_id=actor;
 return jsonb_build_object(
  'admin',admin,
  'home_city',s.home_city,
  'alerts',coalesce(s.open_mat_alerts,true),
  -- Only cancellation recipients can retrieve these cards, independently of city.
  -- Keep the original occurrence date rather than advancing a weekly mat forever.
  'cancelled',coalesce((select jsonb_agg(jsonb_build_object(
    'id',m.id,'created_by',m.created_by,'creator_name',(select p.name from public.profiles p where p.id=m.created_by),
    'title',m.title,'venue',m.venue,'city',m.city,'weekday',m.weekday,'occurs_on',m.occurs_on,
    'starts_minute',m.starts_minute,'ends_minute',m.ends_minute,'timezone',m.timezone,
    'style',m.style,'status',m.status,
    'next_on',coalesce((select min(a.occurs_on) from public.open_mat_attendees a
      where a.open_mat_id=m.id and a.user_id=actor and a.occurs_on>=(m.updated_at at time zone m.timezone)::date),
      private.open_mat_next_on(m,m.updated_at))) order by m.updated_at desc,m.id)
   from public.open_mats m where m.status='archived' and not public.blocked(actor,m.created_by)
    and exists(select 1 from public.notifications n where n.recipient=auth.uid()
      and n.kind='open_mat_cancelled' and n.entity_id=m.id)),'[]'::jsonb),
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

