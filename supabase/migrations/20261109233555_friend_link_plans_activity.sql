begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

-- Discovery grants read access to upcoming plans only. Keep can_session unchanged:
-- photo, storage and discussion permissions must still require accepted access.
create function private.can_discover_session(session uuid) returns boolean
language sql stable security definer set search_path='' as $$
 select auth.uid() is not null and exists (
  select 1 from public.sessions s where s.id=session
   and s.status='planned' and s.join_mode='link' and s.starts_at>now()
   and s.organizer<>auth.uid() and public.are_friends(auth.uid(),s.organizer)
   and not public.blocked(auth.uid(),s.organizer)
   and not exists(select 1 from public.session_participants p
    where p.session_id=s.id and p.user_id=auth.uid())
 );
$$;
revoke all on function private.can_discover_session(uuid) from public,anon,authenticated,service_role;
grant execute on function private.can_discover_session(uuid) to authenticated;
create policy friend_link_plan_read on public.sessions for select to authenticated
 using(private.can_discover_session(id));

-- Preserve every snapshot extension, including invitation previews and telemetry.
alter function public.snapshot() rename to snapshot_before_link_plans;
revoke all on function public.snapshot_before_link_plans() from public,anon;
grant execute on function public.snapshot_before_link_plans() to authenticated;
create function public.snapshot() returns jsonb
language sql stable security invoker set search_path='' as $$
 select public.snapshot_before_link_plans() || jsonb_build_object(
 'activity_sessions',coalesce((select jsonb_agg(t order by t.starts_at,t.id)
  from (select s.* from public.sessions s where private.can_discover_session(s.id)
   order by s.starts_at,s.id limit 100) t),'[]'::jsonb));
$$;
revoke all on function public.snapshot() from public,anon;
grant execute on function public.snapshot() to authenticated;

-- Only extend first-time RSVP handling; retain host restrictions, locks, receipts,
-- notifications and attendance/credit corrections in the existing dispatcher.
do $migration$
declare
 definition text:=pg_get_functiondef('public.command(text,jsonb,uuid)'::regprocedure);
 old_branch text:=$old$ if not exists(select 1 from public.session_participants where session_id=s.id and user_id=actor) then raise exception 'Invitation required'; end if;$old$;
 new_branch text:=$new$ if not exists(select 1 from public.session_participants where session_id=s.id and user_id=actor) then
 if payload->>'rsvp'<>'going' or not private.can_discover_session(s.id) then raise exception 'Invitation required'; end if;
 insert into public.session_participants values(s.id,actor,'going',false);
 end if;$new$;
begin
 if strpos(definition,old_branch)>0 then
  execute replace(definition,old_branch,new_branch);
 elsif strpos(definition,'-- Feed discovery permits friends to join an upcoming link-visible plan only.')=0 then
  raise exception 'Session RSVP command changed; review Activity discovery migration';
 end if;
end $migration$;
commit;
