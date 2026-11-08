begin;
set local lock_timeout='5s';
set local statement_timeout='60s';

-- Joining a session and viewing its published memory are separate permissions.
-- Existing sessions and posts retain their friends audience until a host changes it.
alter table public.sessions add column post_audience text not null default 'friends'
 check(post_audience in ('friends','everyone'));
alter table public.posts add column audience text not null default 'friends'
 check(audience in ('friends','everyone'));
-- Preserve the audience of existing link memories, without coupling future
-- invitation changes to the host's explicit post setting.
update public.sessions set post_audience='everyone' where join_mode='link';
update public.posts p set audience=s.post_audience from public.sessions s where s.id=p.session_id;

create table public.session_photo_comments (
 id uuid primary key default gen_random_uuid(),
 media_id uuid not null references public.media_assets on delete cascade,
 author uuid not null references public.profiles on delete cascade,
 body text not null check(length(trim(body)) between 1 and 2000 and body ~ '[^[:space:]]'),
 is_caption boolean not null default false,
 created_at timestamptz not null default now()
);
create index session_photo_comments_page on public.session_photo_comments(media_id,created_at,id);
create index session_photo_comments_author on public.session_photo_comments(author);
create unique index session_photo_caption on public.session_photo_comments(media_id) where is_caption;
alter table public.session_photo_comments enable row level security;
revoke all on public.session_photo_comments from public,anon,authenticated;
grant select on public.session_photo_comments to authenticated;
-- Keep comments already posted through the earlier single-comment composer.
insert into public.session_photo_comments(media_id,author,body,created_at,is_caption)
 select id,owner,comment,created_at,true from public.media_assets where comment ~ '[^[:space:]]';

create or replace function public.mention_can_view(post uuid,viewer uuid) returns boolean
language sql stable security definer set search_path='' as $$
 select viewer is not null and exists(select 1 from public.posts p
 where p.id=post and p.deleted_at is null and not public.blocked(viewer,p.author)
 and (p.audience='everyone' or p.author=viewer or exists(
  select 1 from public.post_participants pp where pp.post_id=p.id and pp.visible
  and not public.blocked(viewer,pp.user_id)
  and (pp.user_id=viewer or public.are_friends(viewer,pp.user_id)))))
$$;
revoke all on function public.mention_can_view(uuid,uuid) from public,anon,authenticated;
create or replace function public.can_post(p uuid) returns boolean
language sql stable security definer set search_path='' as $$
 select public.mention_can_view(p,auth.uid())
$$;
revoke all on function public.can_post(uuid) from public,anon;
grant execute on function public.can_post(uuid) to authenticated;

create function private.can_session_photo(media uuid) returns boolean
language sql stable security definer set search_path='' as $$
 select auth.uid() is not null and exists(
 select 1 from public.media_assets m join public.sessions s on s.id=m.session_id
 where m.id=media and m.state='ready'
 and s.status in ('planned','completed') and s.starts_at<=now()
 and not public.blocked(auth.uid(),m.owner) and not public.blocked(auth.uid(),s.organizer)
 and case when m.session_photo and m.owner<>s.organizer
  and exists(select 1 from public.posts parent where parent.session_id=s.id)
 then exists(select 1 from public.posts parent where parent.session_id=s.id and public.can_post(parent.id))
 else (((m.session_photo or m.id=any(s.media_ids)) and (s.organizer=auth.uid()
  or exists(select 1 from public.session_participants sp
   where sp.session_id=s.id and sp.user_id=auth.uid() and sp.rsvp='going')))
  or exists(select 1 from public.posts p where p.session_id=s.id and public.can_post(p.id)
   and (m.id=p.media_id or m.id=any(p.media_ids) or (m.session_photo and m.owner<>s.organizer)))) end)
$$;
revoke all on function private.can_session_photo(uuid) from public,anon;
grant execute on function private.can_session_photo(uuid) to authenticated;
create policy session_photo_comments_read on public.session_photo_comments for select to authenticated
 using(private.can_session_photo(media_id));

-- The same decision protects metadata, image bytes and comments. A saved draft
-- never becomes public solely because the host selected Everyone before publishing.
alter policy media_read on public.media_assets using (
 owner=(select auth.uid()) or private.can_session_photo(id)
 or exists(select 1 from public.posts p where (p.media_id=media_assets.id or media_assets.id=any(p.media_ids))
  and public.can_post(p.id))
);
alter policy photo_read on storage.objects using (
 bucket_id='session-photos' and exists(select 1 from public.media_assets m where m.object_key=name and (
 m.owner=(select auth.uid()) or private.can_session_photo(m.id)
 or exists(select 1 from public.posts p where (p.media_id=m.id or m.id=any(p.media_ids)) and public.can_post(p.id))))
);
do $migration$
declare predicate text;
begin
 select pg_get_expr(polqual,polrelid) into predicate from pg_policy
 where polrelid='public.profiles'::regclass and polname='profile_read';
 execute 'alter policy profile_read on public.profiles using (('||predicate||') or '
  ||'exists(select 1 from public.session_photo_comments c where c.author=profiles.id and private.can_session_photo(c.media_id)) or '
  ||'exists(select 1 from public.media_assets m where m.owner=profiles.id and private.can_session_photo(m.id)) or '
  ||'exists(select 1 from public.comments c where c.author=profiles.id and public.can_post(c.post_id)))';
end $migration$;

create function private.inherit_post_audience() returns trigger
language plpgsql security definer set search_path='' as $$
begin
 select s.post_audience into new.audience from public.sessions s where s.id=new.session_id;
 return new;
end $$;
revoke all on function private.inherit_post_audience() from public,anon,authenticated;
create trigger inherit_post_audience before insert on public.posts
 for each row execute function private.inherit_post_audience();

create function private.session_photo_discussion_command(operation text,payload jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
#variable_conflict use_variable
declare actor uuid:=auth.uid(); s public.sessions; m public.media_assets; c public.session_photo_comments;
 audience text; recipient uuid;
begin
 if actor is null then raise exception 'Authentication required'; end if;
 if operation='set_session_post_audience' then
  select * into s from public.sessions where id=(payload->>'session_id')::uuid for update;
  if not found or s.organizer<>actor or s.status not in ('planned','completed')
  then raise exception 'Organizer required'; end if;
  audience:=payload->>'audience';
  if audience is null or audience not in ('friends','everyone') then raise exception 'Invalid audience'; end if;
  if s.post_audience is distinct from payload->>'expected_audience' then raise exception 'Audience changed. Reopen the session'; end if;
  if audience<>s.post_audience then
   update public.sessions set post_audience=audience,version=version+1 where id=s.id;
   update public.posts set audience=audience,version=version+1 where session_id=s.id;
  end if;
  return jsonb_build_object('audience',audience);
 end if;
 if operation='delete_session_photo_comment' then
  select * into c from public.session_photo_comments where id=(payload->>'comment_id')::uuid;
  if not found then raise exception 'Comment unavailable'; end if;
  select * into m from public.media_assets where id=c.media_id for update;
 else
  select * into m from public.media_assets where id=(payload->>'media_id')::uuid for update;
 end if;
 if not found or not private.can_session_photo(m.id) then raise exception 'Photo unavailable'; end if;
 select * into s from public.sessions where id=m.session_id;
 if operation='delete_session_photo_comment' then
  if c.author<>actor and s.organizer<>actor then raise exception 'Only the author or host can delete this comment'; end if;
  if c.is_caption then update public.media_assets set comment='' where id=m.id; end if;
  delete from public.session_photo_comments where id=c.id;
  return jsonb_build_object('id',c.id);
 end if;
 if operation<>'add_session_photo_comment' then raise exception 'Unknown photo discussion command'; end if;
 if (select count(*) from public.command_receipts r where r.actor=actor
  and r.operation in ('add_session_photo_comment','post_participant_photo')
  and r.created_at>now()-interval '1 minute')>=20 then raise exception 'Please wait before commenting again'; end if;
 insert into public.session_photo_comments(media_id,author,body)
 values(m.id,actor,trim(payload->>'body')) returning * into c;
 -- Only attendees get session destinations. Everyone else can join the thread
 -- from the published memory without receiving a link to private session details.
 for recipient in select distinct person from unnest(array[s.organizer,m.owner]) person
 where person<>actor and not public.blocked(actor,person)
 loop
  perform public.emit_notification(recipient,actor,'session_photo',s.id,
   'commented on a session photo','photo_comment:'||c.id::text||':'||recipient::text);
 end loop;
 return to_jsonb(c);
end $$;
revoke all on function private.session_photo_discussion_command(text,jsonb) from public,anon,authenticated;

-- Keep existing upload checks, version checks, receipts and notification behavior.
do $migration$
declare definition text:=pg_get_functiondef('private.participant_photo_command(text,jsonb)'::regprocedure);
 anchor text:=$a$update public.media_assets set state='ready', comment=trim(coalesce(payload->>'comment','')) where id=media;$a$;
begin
 if strpos(definition,anchor)=0 then raise exception 'Review participant photo comment anchor'; end if;
 execute replace(definition,anchor,$a$
  if coalesce(payload->>'comment','') ~ '[^[:space:]]' and (select count(*) from public.command_receipts r
   where r.actor=actor and r.operation in ('add_session_photo_comment','post_participant_photo')
   and r.created_at>now()-interval '1 minute')>=20 then raise exception 'Please wait before commenting again'; end if;
  $a$||anchor||$a$
  if coalesce(payload->>'comment','') ~ '[^[:space:]]' then
   insert into public.session_photo_comments(media_id,author,body,is_caption)
   values(media,actor,trim(payload->>'comment'),true)
   on conflict(media_id) where is_caption do update set body=excluded.body;
  else
   delete from public.session_photo_comments where media_id=media and is_caption;
  end if;$a$);
end $migration$;
do $migration$
declare definition text:=pg_get_functiondef('public.command(text,jsonb,uuid)'::regprocedure);
 anchor text:=$a$ elsif operation='create_session' then$a$;
begin
 if strpos(definition,anchor)=0 then raise exception 'Review photo discussion dispatcher anchor'; end if;
 execute replace(definition,anchor,$a$ elsif operation in ('set_session_post_audience','add_session_photo_comment','delete_session_photo_comment') then
 result:=private.session_photo_discussion_command(operation,payload);
$a$||anchor);
end $migration$;

create function public.session_photo_comment_page(target_media uuid,before_time timestamptz default null,before_id uuid default null)
returns setof public.session_photo_comments language sql stable security invoker set search_path='' as $$
 select * from public.session_photo_comments where media_id=target_media
 and (before_id is null or (created_at,id)<(select previous.created_at,previous.id
  from public.session_photo_comments previous where previous.id=before_id and previous.media_id=target_media))
 order by created_at desc,id desc limit 50
$$;
revoke all on function public.session_photo_comment_page(uuid,timestamptz,uuid) from public,anon;
grant execute on function public.session_photo_comment_page(uuid,timestamptz,uuid) to authenticated;

create or replace function public.post_details(post_id uuid) returns jsonb
language sql stable security invoker set search_path='' as $$
 select jsonb_build_object(
 'posts',coalesce((select jsonb_agg(p) from public.posts p where p.id=$1),'[]'::jsonb),
 'profiles',coalesce((select jsonb_agg(profile) from public.profiles profile where
  profile.id in(select user_id from public.post_participants where post_participants.post_id=$1)
  or profile.id in(select m.owner from public.media_assets m join public.posts p on p.session_id=m.session_id where p.id=$1)
  or profile.id in(select c.author from public.session_photo_comments c join public.media_assets m on m.id=c.media_id
   join public.posts p on p.session_id=m.session_id where p.id=$1)
  or profile.id in(select c.author from public.comments c where c.post_id=$1)),'[]'::jsonb),
 'comments',coalesce((select jsonb_agg(c) from (select * from public.comments c where c.post_id=$1
  order by created_at desc,id desc limit 100) c),'[]'::jsonb),
 'likes',coalesce((select jsonb_agg(l) from public.post_likes l where l.post_id=$1),'[]'::jsonb),
 'participants',coalesce((select jsonb_agg(t) from public.post_participants t where t.post_id=$1 and visible),'[]'::jsonb),
 'media',coalesce((select jsonb_agg(m) from public.media_assets m where exists(
  select 1 from public.posts p where p.id=post_id and (
   m.id=p.media_id or m.id=any(p.media_ids) or (m.session_id=p.session_id and m.session_photo)))),'[]'::jsonb),
 'photo_comments',coalesce((select jsonb_agg(c) from public.media_assets m
 cross join lateral public.session_photo_comment_page(m.id) c
 where exists(select 1 from public.posts p where p.id=post_id and m.session_id=p.session_id)),'[]'::jsonb))
$$;
revoke all on function public.post_details(uuid) from public,anon;
grant execute on function public.post_details(uuid) to authenticated;
alter function public.snapshot() rename to snapshot_before_photo_discussions;
create function public.snapshot() returns jsonb language sql stable security invoker set search_path='' as $$
 select public.snapshot_before_photo_discussions() || jsonb_build_object('session_photo_comments_available',true,
 'photo_comments',coalesce((select jsonb_agg(c) from public.media_assets m
 cross join lateral public.session_photo_comment_page(m.id) c where private.can_session_photo(m.id)),'[]'::jsonb))
$$;
revoke all on function public.snapshot() from public,anon;
grant execute on function public.snapshot() to authenticated;
commit;
