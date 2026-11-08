-- Free open mats waitlist: members who tapped "Notify me when it's live" on the
-- Activity teaser. Kept in the private schema so no client can read or list it;
-- only the set_open_mat_waitlist command writes it, and the launch push reads it
-- with the service role. Deleting the profile removes the row.
create schema if not exists private;

create table private.open_mat_waitlist(
 user_id uuid primary key references public.profiles(id) on delete cascade,
 joined_at timestamptz not null default now()
);
revoke all on private.open_mat_waitlist from public,anon,authenticated;

-- Add only the set_open_mat_waitlist branch, keeping every other operation exactly
-- as deployed, with the same actor lock, rate limit, grants and retry receipts.
do $migration$
declare
 definition text := pg_get_functiondef('public.command(text,jsonb,uuid)'::regprocedure);
 anchor text := $a$ elsif operation='create_session' then$a$;
 branch text := $b$ elsif operation='set_open_mat_waitlist' then
 -- Join (default) or leave the free open mats waitlist. Joining twice keeps the first date.
 if payload ? 'joined' and jsonb_typeof(payload->'joined')<>'boolean' then raise exception 'Invalid waitlist choice'; end if;
 if coalesce((payload->>'joined')::boolean,true) then
  insert into private.open_mat_waitlist(user_id) values(actor) on conflict(user_id) do nothing;
 else
  delete from private.open_mat_waitlist where user_id=actor;
 end if;
 result:=jsonb_build_object('joined',exists(select 1 from private.open_mat_waitlist where user_id=actor));
$b$;
begin
 if strpos(definition,anchor)=0 or strpos(substr(definition,strpos(definition,anchor)+1),anchor)>0 then
  raise exception 'Session command changed; review open mat waitlist migration';
 end if;
 if strpos(definition,'operation=''set_open_mat_waitlist''')>0 then
  raise exception 'set_open_mat_waitlist already exists; review open mat waitlist migration';
 end if;
 execute replace(definition,anchor,branch||anchor);
end $migration$;
