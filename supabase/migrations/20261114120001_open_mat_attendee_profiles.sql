-- Attendee names and photos are visible with open mats; other profile fields stay private.
create or replace function private.open_mat_json(m public.open_mats, viewer uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare next_on date := private.open_mat_next_on(m); going uuid[];
begin
 select coalesce(array_agg(a.user_id order by a.user_id),'{}') into going from public.open_mat_attendees a
 where a.open_mat_id=m.id and a.occurs_on=next_on and not public.blocked(viewer,a.user_id);
 return jsonb_build_object(
  'id',m.id,'created_by',m.created_by,'title',m.title,'venue',m.venue,'city',m.city,
  'weekday',m.weekday,'occurs_on',m.occurs_on,'starts_minute',m.starts_minute,'ends_minute',m.ends_minute,'timezone',m.timezone,
  'style',m.style,'amenities',to_jsonb(m.amenities),'note',m.note,'status',m.status,
  'review_note',case when viewer=m.created_by or private.is_app_admin(viewer) then m.review_note else '' end,
  'reviewed_at',m.reviewed_at,'created_at',m.created_at,'updated_at',m.updated_at,
  'creator_name',(select p.name from public.profiles p where p.id=m.created_by),
  'creator_username',(select p.username from public.profiles p where p.id=m.created_by),
  'next_on',next_on,'going_count',cardinality(going),'going_ids',to_jsonb(going),
  'going_people',coalesce((select jsonb_agg(jsonb_build_object('id',p.id,'name',p.name,'avatar_key',p.avatar_key) order by p.id)
    from public.profiles p where p.id=any(going)),'[]'::jsonb),
  'me_going',viewer=any(going));
end $$;
revoke all on function private.open_mat_json(public.open_mats,uuid) from public,anon,authenticated;


-- Limit the additional avatar access to current attendees of visible, live open mats.
create function private.open_mat_attendee_avatar(photo text) returns boolean
language sql stable security definer set search_path='' as $$
 select auth.uid() is not null and exists(
  select 1 from public.profiles p
  join public.open_mat_attendees a on a.user_id=p.id
  join public.open_mats m on m.id=a.open_mat_id
  where p.avatar_key=photo and m.status='live'
   and a.occurs_on=private.open_mat_next_on(m)
   and not public.blocked(auth.uid(),p.id)
   and not public.blocked(auth.uid(),m.created_by))
$$;
revoke all on function private.open_mat_attendee_avatar(text) from public,anon,authenticated;
grant execute on function private.open_mat_attendee_avatar(text) to authenticated;
create policy open_mat_attendee_avatar_read on storage.objects for select to authenticated
 using(bucket_id='avatars' and private.open_mat_attendee_avatar(name));
