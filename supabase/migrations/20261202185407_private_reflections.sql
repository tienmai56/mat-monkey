-- Owner-only post-training reflections and optional bad-habit pattern tracking.
-- This data is deliberately separate from posts and public captions.
begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

create table public.bad_habits (
 id uuid primary key,
 user_id uuid not null references public.profiles on delete cascade,
 title text not null constraint bad_habits_title_length check(length(btrim(title)) between 1 and 80),
 created_at timestamptz not null default now(),
 archived_at timestamptz
);
create unique index bad_habits_active_title on public.bad_habits(user_id,lower(title)) where archived_at is null;

create table public.private_reflections (
 id uuid primary key default gen_random_uuid(),
 user_id uuid not null references public.profiles on delete cascade,
 session_id uuid not null references public.sessions on delete cascade,
 note text not null default '' constraint private_reflections_note_length check(length(note)<=4000),
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now(),
 unique(user_id,session_id)
);

create table public.bad_habit_check_ins (
 id uuid primary key default gen_random_uuid(),
 user_id uuid not null references public.profiles on delete cascade,
 habit_id uuid not null references public.bad_habits on delete cascade,
 session_id uuid not null references public.sessions on delete cascade,
 outcome text not null constraint bad_habit_check_ins_outcome
  check(outcome in ('did_again','caught_myself','didnt_come_up')),
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now(),
 unique(user_id,session_id,habit_id)
);
create index bad_habit_check_ins_history on public.bad_habit_check_ins(user_id,habit_id,created_at desc);

alter table public.bad_habits enable row level security;
alter table public.private_reflections enable row level security;
alter table public.bad_habit_check_ins enable row level security;
create policy bad_habits_owner_read on public.bad_habits for select to authenticated
 using(user_id=(select auth.uid()));
create policy private_reflections_owner_read on public.private_reflections for select to authenticated
 using(user_id=(select auth.uid()));
create policy bad_habit_check_ins_owner_read on public.bad_habit_check_ins for select to authenticated
 using(user_id=(select auth.uid()));
grant select on public.bad_habits,public.private_reflections,public.bad_habit_check_ins to authenticated;
revoke all on public.bad_habits,public.private_reflections,public.bad_habit_check_ins from anon;
revoke insert,update,delete,truncate,references,trigger on public.bad_habits,public.private_reflections,public.bad_habit_check_ins from authenticated;

create function private.reflection_command(operation text,payload jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
 actor uuid:=auth.uid();
 target_session uuid;
 session_row public.sessions;
 new_habits jsonb:=coalesce(payload->'new_habits','[]'::jsonb);
 checks jsonb:=coalesce(payload->'check_ins','[]'::jsonb);
 item jsonb;
 habit uuid;
 habit_title text;
 reflection_note text:=btrim(coalesce(payload->>'note',''));
 reflection_id uuid;
begin
 if actor is null then raise exception 'Authentication required'; end if;
 if operation<>'save_private_reflection' then raise exception 'Unknown reflection command'; end if;
 begin target_session:=(payload->>'session_id')::uuid;
 exception when others then raise exception 'Session unavailable'; end;
 select * into session_row from public.sessions where id=target_session for update;
 if not found or not exists(
  select 1 from public.session_participants sp
  where sp.session_id=target_session and sp.user_id=actor and sp.rsvp='going' and sp.attended
 ) then raise exception 'Completed attendance required'; end if;
 if length(reflection_note)>4000 then raise exception 'Reflection is too long'; end if;
 if jsonb_typeof(new_habits)<>'array' or jsonb_array_length(new_habits)>20 then raise exception 'Invalid habits'; end if;
 if jsonb_typeof(checks)<>'array' or jsonb_array_length(checks)>100 then raise exception 'Invalid check-ins'; end if;
 if (select count(*) from public.bad_habits where user_id=actor and archived_at is null)+jsonb_array_length(new_habits)>100 then
  raise exception 'Too many habits';
 end if;

 for item in select value from jsonb_array_elements(new_habits) loop
  begin habit:=(item->>'id')::uuid;
  exception when others then raise exception 'Invalid habit'; end;
  habit_title:=btrim(coalesce(item->>'title',''));
  if length(habit_title) not between 1 and 80 then raise exception 'Name the habit in 80 characters or fewer'; end if;
  if exists(select 1 from public.bad_habits where id=habit and user_id<>actor) then raise exception 'Invalid habit'; end if;
  if exists(select 1 from public.bad_habits where user_id=actor and lower(title)=lower(habit_title) and archived_at is null and id<>habit) then
   raise exception 'Already tracking that habit';
  end if;
  insert into public.bad_habits(id,user_id,title) values(habit,actor,habit_title)
  on conflict(id) do update set title=excluded.title,archived_at=null
   where public.bad_habits.user_id=actor;
 end loop;

 -- Validate the full replacement before changing an existing reflection.
 for item in select value from jsonb_array_elements(checks) loop
  begin habit:=(item->>'habit_id')::uuid;
  exception when others then raise exception 'Invalid habit'; end;
  if coalesce(item->>'outcome','') not in ('did_again','caught_myself','didnt_come_up') then raise exception 'Invalid outcome'; end if;
  if not exists(select 1 from public.bad_habits where id=habit and user_id=actor and archived_at is null) then raise exception 'Invalid habit'; end if;
 end loop;

 delete from public.bad_habit_check_ins where user_id=actor and session_id=target_session;
 for item in select value from jsonb_array_elements(checks) loop
  insert into public.bad_habit_check_ins(user_id,habit_id,session_id,outcome)
  values(actor,(item->>'habit_id')::uuid,target_session,item->>'outcome');
 end loop;

 if reflection_note<>'' or jsonb_array_length(checks)>0 then
  insert into public.private_reflections(user_id,session_id,note) values(actor,target_session,reflection_note)
  on conflict(user_id,session_id) do update set note=excluded.note,updated_at=now()
  returning id into reflection_id;
 else
  delete from public.private_reflections where user_id=actor and session_id=target_session;
 end if;
 return jsonb_build_object('id',reflection_id,'session_id',target_session);
end $$;
revoke all on function private.reflection_command(text,jsonb) from public,anon,authenticated;

-- Keep the existing authenticated/idempotent command envelope and add one dispatcher branch.
do $migration$
declare
 definition text:=pg_get_functiondef('public.command(text,jsonb,uuid)'::regprocedure);
 anchor text:=$a$ else raise exception 'Unknown command';$a$;
 branch text:=$a$ elsif operation='save_private_reflection' then
 result:=private.reflection_command(operation,payload);
 else raise exception 'Unknown command';$a$;
begin
 if strpos(definition,$a$operation='save_private_reflection'$a$)>0 then
  null;
 elsif strpos(definition,anchor)=0 or strpos(substr(definition,strpos(definition,anchor)+1),anchor)>0 then
  raise exception 'Command dispatcher changed; review private reflection migration';
 else
  execute replace(definition,anchor,branch);
 end if;
end $migration$;
revoke all on function public.command(text,jsonb,uuid) from public,anon;
grant execute on function public.command(text,jsonb,uuid) to authenticated;

-- The caller sees only its own rows because snapshot remains a security-invoker function.
alter function public.snapshot() rename to snapshot_before_private_reflections;
revoke all on function public.snapshot_before_private_reflections() from public,anon;
grant execute on function public.snapshot_before_private_reflections() to authenticated;
create function public.snapshot() returns jsonb
language sql stable security invoker set search_path='' as $$
 select public.snapshot_before_private_reflections() || jsonb_build_object(
  'private_reflections_available',true,
  'bad_habits',coalesce((select jsonb_agg(t order by t.created_at) from (
   select id,title,created_at from public.bad_habits where archived_at is null
  ) t),'[]'::jsonb),
  'private_reflections',coalesce((select jsonb_agg(t order by t.updated_at desc) from (
   select id,session_id,note,created_at,updated_at from public.private_reflections
  ) t),'[]'::jsonb),
  'bad_habit_check_ins',coalesce((select jsonb_agg(t order by t.created_at desc) from (
   select id,habit_id,session_id,outcome,created_at,updated_at from public.bad_habit_check_ins
  ) t),'[]'::jsonb)
 );
$$;
revoke all on function public.snapshot() from public,anon;
grant execute on function public.snapshot() to authenticated;

commit;
