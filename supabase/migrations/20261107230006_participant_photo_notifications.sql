begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

-- Finalizing a photo selects its session slot in the existing BEFORE trigger.
-- Preparation, failed uploads and removal never activate a slot. One notification
-- per media asset also keeps retries and reselecting the same image quiet.
create function private.notify_participant_session_photo() returns trigger
language plpgsql security definer set search_path='' as $$
declare s public.sessions;
begin
 if new.owner is distinct from auth.uid() then return null; end if;
 select * into s from public.sessions where id=new.session_id;
 if not found or s.status not in ('planned','completed') or s.starts_at>now()
  or new.owner=s.organizer then return null; end if;
 if not exists(select 1 from public.session_participants
  where session_id=s.id and user_id=new.owner and rsvp='going' and attended)
 then return null; end if;
 -- emit_notification suppresses blocked/self notifications and atomically
 -- writes both the in-app row and the existing APNs delivery outbox.
 perform public.emit_notification(s.organizer,new.owner,'session_photo',s.id,
  'posted a photo in '||s.title,'session_photo:'||new.id::text);
 return null;
end $$;
revoke all on function private.notify_participant_session_photo() from public,anon,authenticated;
create trigger notify_participant_session_photo
after update of state,session_photo on public.media_assets
for each row when (new.session_photo and not old.session_photo)
execute function private.notify_participant_session_photo();
commit;
