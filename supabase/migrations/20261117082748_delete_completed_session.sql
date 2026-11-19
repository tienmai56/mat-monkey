begin;
set local lock_timeout='5s';
set local statement_timeout='60s';

-- Only the trusted worker can access these keys. Storage must be deleted through
-- its API, never by deleting storage.objects metadata directly.
create table public.session_media_deletions (
 object_key text primary key,
 created_at timestamptz not null default now()
);
create index session_media_deletions_created on public.session_media_deletions(created_at);
alter table public.session_media_deletions enable row level security;
revoke all on public.session_media_deletions from public,anon,authenticated;
grant select,delete on public.session_media_deletions to service_role;

create function private.delete_completed_session(target uuid) returns jsonb
language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid(); s public.sessions; post_ids uuid[]; media_ids uuid[];
begin
 if actor is null then raise exception 'Authentication required'; end if;
 select * into s from public.sessions where id=target for update;
 if not found or s.organizer<>actor then raise exception 'Session unavailable or not the host'; end if;
 if s.status<>'completed' then raise exception 'Completed session required'; end if;
 select coalesce(array_agg(id),'{}') into post_ids from public.posts where session_id=target;
 select coalesce(array_agg(id),'{}') into media_ids from public.media_assets where session_id=target;
 insert into public.session_media_deletions(object_key)
 select object_key from public.media_assets where session_id=target on conflict do nothing;
 -- Notifications use polymorphic IDs; outbox rows cascade from notifications.
 delete from public.notifications where entity_id=target or entity_id=any(post_ids) or entity_id=any(media_ids)
  or entity_id in(select id from public.comments where post_id=any(post_ids))
  or entity_id in(select id from public.session_photo_comments where media_id=any(media_ids));
 -- Prior command payloads can contain captions, plan notes and comment bodies.
 delete from public.command_receipts where request->>'session_id'=target::text or result->>'id'=target::text
  or request->>'post_id' in(select unnest(post_ids)::text)
  or request->>'media_id' in(select unnest(media_ids)::text)
  or request->>'comment_id' in(select id::text from public.comments where post_id=any(post_ids))
  or request->>'comment_id' in(select id::text from public.session_photo_comments where media_id=any(media_ids));
 delete from public.reports where post_id=any(post_ids);
 -- Post participants, likes and comments cascade when the post is removed.
 delete from public.posts where session_id=target;
 -- Includes pending/replaced uploads and every participant's contributions.
 delete from public.media_assets where session_id=target;
 delete from public.capabilities where session_id=target;
 delete from public.friendship_session_credits where session_id=target;
 -- Participants, training actions and matched logs cascade. Independent quick
 -- logs and the recurring rule/other dates remain unchanged.
 delete from public.sessions where id=target;
 return jsonb_build_object('id',target);
end $$;
revoke all on function private.delete_completed_session(uuid) from public,anon,authenticated;

do $migration$
declare definition text:=pg_get_functiondef('public.command(text,jsonb,uuid)'::regprocedure);
 anchor text:=$a$ elsif operation='create_session' then$a$;
begin
 if strpos(definition,anchor)=0 then raise exception 'Session command changed; review deletion migration'; end if;
 execute replace(definition,anchor,$b$ elsif operation='delete_completed_session' then
 result:=private.delete_completed_session((payload->>'session_id')::uuid);
$b$||anchor);
end $migration$;
commit;
