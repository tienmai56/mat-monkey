begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

alter table public.media_assets add column comment text not null default '' check (length(comment)<=2000);

-- Save text and image selection in the same command transaction. Existing clients
-- omit comment and retain the photo-only behavior, receipts and stale-write guard.
do $migration$
declare definition text:=pg_get_functiondef('private.participant_photo_command(text,jsonb)'::regprocedure);
 anchor text:='update public.media_assets set state=''ready'' where id=media;';
begin
 if strpos(definition,anchor)=0 then raise exception 'Review participant photo finalization'; end if;
 execute replace(definition,anchor,
 'update public.media_assets set state=''ready'', comment=trim(coalesce(payload->>''comment'','''')) where id=media;');
end $migration$;

-- Link access follows the parent session. The native app requires sign-in;
-- friends-only posts retain their existing participant/friend audience.
create or replace function public.can_post(p uuid) returns boolean language sql stable security definer set search_path='' as $$
 select auth.uid() is not null and exists(select 1 from public.posts t where t.id=p and t.deleted_at is null
 and not public.blocked(auth.uid(),t.author) and (t.author=auth.uid()
 or exists(select 1 from public.sessions s where s.id=t.session_id and s.join_mode='link')
 or exists(select 1 from public.post_participants pp where pp.post_id=p and pp.visible
 and not public.blocked(auth.uid(),pp.user_id) and (pp.user_id=auth.uid() or public.are_friends(auth.uid(),pp.user_id)))))
$$;

-- A single authorization decision protects both metadata (including comment)
-- and private bytes. Only active guest slots inherit the parent post audience.
-- Unpublished photos and unshared host drafts keep accepted-session access.
create function private.can_read_session_media(asset uuid) returns boolean
language sql stable security definer set search_path='' as $$
 select auth.uid() is not null and exists (
 select 1 from public.media_assets m where m.id=asset and (
 m.owner=auth.uid()
 or exists(select 1 from public.posts p where (p.media_id=m.id or m.id=any(p.media_ids)) and public.can_post(p.id))
 or (m.state='ready' and not public.blocked(auth.uid(),m.owner) and exists(
  select 1 from public.sessions s where s.id=m.session_id and s.status<>'cancelled'
   and not public.blocked(auth.uid(),s.organizer) and (m.session_photo or m.id=any(s.media_ids))
   and case when m.owner<>s.organizer and m.session_photo and exists(select 1 from public.posts p where p.session_id=s.id)
    then exists(select 1 from public.posts p where p.session_id=s.id and public.can_post(p.id))
    else s.organizer=auth.uid() or exists(select 1 from public.session_participants sp where sp.session_id=s.id and sp.user_id=auth.uid() and sp.rsvp='going')
   end
  ))
 ))
$$;
revoke all on function private.can_read_session_media(uuid) from public,anon,authenticated;
grant execute on function private.can_read_session_media(uuid) to authenticated;
alter policy media_read on public.media_assets using (private.can_read_session_media(id));
alter policy photo_read on storage.objects using (
 bucket_id='session-photos' and exists(select 1 from public.media_assets m where m.object_key=name and private.can_read_session_media(m.id))
);

-- Detail hydration includes attributed guest contributions, but never drafts.
do $migration$
declare definition text:=pg_get_functiondef('public.post_details(uuid)'::regprocedure);
 anchor text:='exists(select 1 from public.posts p where p.id=post_id and (p.media_id=m.id or m.id=any(p.media_ids)))';
begin
 if strpos(definition,anchor)=0 then raise exception 'Review participant photo detail hydration'; end if;
 execute replace(definition,anchor,
 'exists(select 1 from public.posts p where p.id=post_id and public.can_post(p.id) and (p.media_id=m.id or m.id=any(p.media_ids) or (m.session_id=p.session_id and m.session_photo and m.state=''ready'' and m.owner<>p.author)))');
end $migration$;

-- Contribution attribution must be readable even when the author was not tagged
-- in the host's original post (for example, attendance confirmed later).
do $migration$
declare predicate text;
begin
 select pg_get_expr(polqual,polrelid) into predicate from pg_policy
 where polrelid='public.profiles'::regclass and polname='profile_read';
 execute 'alter policy profile_read on public.profiles using (('||predicate||') or exists('
  ||'select 1 from public.media_assets m where m.owner=profiles.id and m.session_photo and m.state=''ready'' and private.can_read_session_media(m.id)))';
end $migration$;
do $migration$
declare definition text:=pg_get_functiondef('public.post_details(uuid)'::regprocedure);
 anchor text:='p.id in(select user_id from public.post_participants t where t.post_id=post_details.post_id)';
begin
 if strpos(definition,anchor)=0 then raise exception 'Review contribution author hydration'; end if;
 execute replace(definition,anchor,
 '(p.id in(select user_id from public.post_participants t where t.post_id=post_details.post_id) or exists(select 1 from public.media_assets m join public.posts parent on parent.session_id=m.session_id where parent.id=post_details.post_id and public.can_post(parent.id) and m.owner=p.id and m.session_photo and m.state=''ready''))');
end $migration$;

alter function public.snapshot() rename to snapshot_before_photo_comments;
create function public.snapshot() returns jsonb language sql stable security invoker set search_path='' as $$
 select public.snapshot_before_photo_comments() || jsonb_build_object('participant_photo_comments_available',true);
$$;
revoke all on function public.snapshot() from public,anon;
grant execute on function public.snapshot() to authenticated;
commit;
