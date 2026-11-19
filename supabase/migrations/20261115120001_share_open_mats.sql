-- Open mats use /session/<token>, the existing preview site and join_link entrypoint.
-- Redeeming grants access to one date's details, never attendance or a friendship.
-- Generated with `supabase migration new share_open_mats`; ordered after the existing
-- future-dated open mat migrations so later board definitions cannot replace this one.
begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

alter table public.capabilities add column open_mat_id uuid references public.open_mats(id) on delete cascade;
alter table public.capabilities add column open_mat_occurs_on date;
alter table public.capabilities add constraint capability_open_mat_target check (
 (open_mat_id is null and open_mat_occurs_on is null) or
 (open_mat_id is not null and open_mat_occurs_on is not null and kind='session' and session_id is null)
);
create index capabilities_open_mat on public.capabilities(open_mat_id) where open_mat_id is not null;

create table private.open_mat_link_access (
 user_id uuid not null references public.profiles(id) on delete cascade,
 open_mat_id uuid not null references public.open_mats(id) on delete cascade,
 occurs_on date not null,
 primary key(user_id,open_mat_id,occurs_on)
);
create index open_mat_link_access_mat on private.open_mat_link_access(open_mat_id);
alter table private.open_mat_link_access enable row level security;
revoke all on private.open_mat_link_access from public,anon,authenticated;

-- Any member who can join a live open mat can share it. New copies don't invalidate
-- earlier invitations. Repeated copies by the same person reuse their active token.
create function private.open_mat_token(actor uuid, payload jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare m public.open_mats; day date; token text; expiry timestamptz;
begin
 select * into m from public.open_mats where id=(payload->>'id')::uuid and status='live';
 if not found or public.blocked(actor,m.created_by) then raise exception 'That open mat isn''t on the map anymore'; end if;
 day := private.open_mat_next_on(m);
 if day is null then raise exception 'That open mat already happened'; end if;
 if payload ? 'occurs_on' and (payload->>'occurs_on')::date is distinct from day then
  raise exception 'That open mat date already happened. Open the latest details to share again';
 end if;
 select r.result->>'token' into token from public.command_receipts r
 join public.capabilities c on c.token_hash=extensions.digest(r.result->>'token','sha256')
 where r.actor=open_mat_token.actor and r.operation='open_mat_token' and c.open_mat_id=m.id
 and c.open_mat_occurs_on=day and not c.revoked and c.expires_at>now()
 order by r.created_at desc limit 1;
 if token is null then
  token := encode(extensions.gen_random_bytes(32),'hex');
  expiry := (day::timestamp+make_interval(mins=>m.ends_minute)) at time zone m.timezone;
  insert into public.capabilities(owner,kind,token_hash,expires_at,open_mat_id,open_mat_occurs_on)
  values(m.created_by,'session',extensions.digest(token,'sha256'),expiry,m.id,day);
 end if;
 return jsonb_build_object('token',token);
end $$;
revoke all on function private.open_mat_token(uuid,jsonb) from public,anon,authenticated;

-- Called only after command() validates the active bearer capability and blocks.
create function private.redeem_open_mat_link(actor uuid, cap public.capabilities) returns jsonb
language plpgsql security definer set search_path='' as $$
declare m public.open_mats;
begin
 select * into m from public.open_mats where id=cap.open_mat_id and status='live';
 if not found or cap.kind<>'session' or cap.owner<>m.created_by
    or public.blocked(actor,m.created_by)
    or private.open_mat_next_on(m) is distinct from cap.open_mat_occurs_on then
  raise exception 'Link expired or unavailable';
 end if;
 insert into private.open_mat_link_access(user_id,open_mat_id,occurs_on)
 values(actor,m.id,cap.open_mat_occurs_on) on conflict do nothing;
 return jsonb_build_object('open_mat_id',m.id);
end $$;
revoke all on function private.redeem_open_mat_link(uuid,public.capabilities) from public,anon,authenticated;

-- Linked open mats remain available even when the recipient lives in another city.
-- The existing JSON helper retains attendee visibility and hides admin review notes.
alter function private.open_mat_board(text) rename to open_mat_board_before_sharing;
revoke all on function private.open_mat_board_before_sharing(text) from public,anon,authenticated;
create function private.open_mat_board(city text) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare actor uuid := auth.uid(); board jsonb; linked jsonb;
begin
 board := private.open_mat_board_before_sharing(city);
 if actor is null then return board; end if;
 select coalesce(jsonb_agg(private.open_mat_json(m,actor) order by private.open_mat_next_on(m),m.starts_minute,m.id),'[]'::jsonb)
 into linked from public.open_mats m
 where m.status='live' and not public.blocked(actor,m.created_by)
 and exists(select 1 from private.open_mat_link_access a where a.user_id=actor
  and a.open_mat_id=m.id and a.occurs_on=private.open_mat_next_on(m))
 and not exists(select 1 from jsonb_array_elements(board->'live') existing where existing->>'id'=m.id::text);
 return jsonb_set(board,'{live}',coalesce((select jsonb_agg(item order by item->>'next_on',
  (item->>'starts_minute')::int,item->>'id') from jsonb_array_elements((board->'live')||linked) item),'[]'::jsonb));
end $$;
revoke all on function private.open_mat_board(text) from public,anon,authenticated;
grant execute on function private.open_mat_board(text) to authenticated;

-- Keep the website's session preview contract. No attendee identities, full notes,
-- review feedback or IDs are exposed, and preview reads never redeem the link.
alter function public.invitation_preview(text,text) set schema private;
alter function private.invitation_preview(text,text) rename to invitation_preview_before_open_mats;
revoke all on function private.invitation_preview_before_open_mats(text,text) from public,anon,authenticated,service_role;
create function public.invitation_preview(link_kind text, token text) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare cap public.capabilities; m public.open_mats;
begin
 if link_kind='session' and token ~ '^[a-fA-F0-9]{64}$' then
  select * into cap from public.capabilities c where c.kind='session'
   and c.token_hash=extensions.digest(lower(token),'sha256') and c.open_mat_id is not null;
  if found then
   if cap.revoked or cap.expires_at<=now() then return null; end if;
   select * into m from public.open_mats where id=cap.open_mat_id and created_by=cap.owner and status='live';
   if not found or private.open_mat_next_on(m) is distinct from cap.open_mat_occurs_on then return null; end if;
   return jsonb_build_object('kind','session','title',m.title,'venue',m.venue,'timezone',m.timezone,
    'starts_at',(cap.open_mat_occurs_on::timestamp+make_interval(mins=>m.starts_minute)) at time zone m.timezone,
    'focus','[]'::jsonb,'participants','[]'::jsonb,
    'participant_count',(select count(*) from public.open_mat_attendees a
     where a.open_mat_id=m.id and a.occurs_on=cap.open_mat_occurs_on and not public.blocked(m.created_by,a.user_id)));
  end if;
 end if;
 return private.invitation_preview_before_open_mats(link_kind,token);
end $$;
revoke all on function public.invitation_preview(text,text) from public,anon,authenticated;
grant execute on function public.invitation_preview(text,text) to anon,authenticated,service_role;

-- Preserve all existing invitation behavior, actor serialization, receipts and grants.
do $migration$
declare definition text := pg_get_functiondef('public.command(text,jsonb,uuid)'::regprocedure);
 anchor text := $a$ elsif operation='create_session' then$a$;
 join_start text := $a$ if cap.kind<>'session' then raise exception 'Invalid session link'; end if;$a$;
 join_end text := $a$ result:=jsonb_build_object('id',s.id);
 end if;
 elsif operation='edit_session_focus' then$a$;
begin
 if strpos(definition,anchor)=0 or strpos(definition,join_start)=0 or strpos(definition,join_end)=0 then
  raise exception 'Invitation command changed; review open mat sharing migration';
 end if;
 definition := replace(definition,anchor,$b$ elsif operation='open_mat_token' then
 result:=private.open_mat_token(actor,payload);
$b$||anchor);
 definition := replace(definition,join_start,$b$ if cap.open_mat_id is not null then
 result:=private.redeem_open_mat_link(actor,cap);
 else
$b$||join_start);
 definition := replace(definition,join_end,$b$ result:=jsonb_build_object('id',s.id);
 end if;
 end if;
 elsif operation='edit_session_focus' then$b$);
 execute definition;
end $migration$;

-- A screen opened for last week's date must not silently RSVP to the next week.
do $migration$
declare definition text := pg_get_functiondef('private.set_open_mat_attendance(uuid,jsonb)'::regprocedure);
 anchor text := $a$ if next_on is null then raise exception 'That open mat already happened'; end if;$a$;
begin
 if strpos(definition,anchor)=0 then raise exception 'Open mat attendance changed; review sharing migration'; end if;
 execute replace(definition,anchor,anchor||$b$
 if payload ? 'occurs_on' and (payload->>'occurs_on')::date is distinct from next_on then
  raise exception 'That open mat date already happened. Open the latest details to join again';
 end if;$b$);
end $migration$;

commit;
