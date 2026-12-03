begin;
set local lock_timeout = '5s';

create table public.quick_log_habit_check_ins (
 id uuid primary key default gen_random_uuid(),
 user_id uuid not null references public.profiles on delete cascade,
 habit_id uuid not null references public.bad_habits on delete cascade,
 quick_log_id uuid references public.quick_logs on delete cascade,
 match_id uuid references public.log_matches on delete cascade,
 outcome text not null check (outcome in ('did_again','caught_myself')),
 check (num_nonnulls(quick_log_id,match_id)=1),
 unique(quick_log_id,habit_id),
 unique(match_id,habit_id)
);
create index quick_log_habits_owner on public.quick_log_habit_check_ins(user_id);
create index quick_log_habits_habit on public.quick_log_habit_check_ins(habit_id);
alter table public.quick_log_habit_check_ins enable row level security;
create policy owner_read on public.quick_log_habit_check_ins for select to authenticated
 using (user_id=(select auth.uid()));
revoke all on public.quick_log_habit_check_ins from public,anon,authenticated;
grant select on public.quick_log_habit_check_ins to authenticated;

-- Attendance moves a quick log into log_matches before deleting the original.
-- Undo restores the quick log before marking the match restored.
create function private.move_quick_log_check_ins() returns trigger
language plpgsql security invoker set search_path='' as $$
begin
 if new.restored then
  update public.quick_log_habit_check_ins set quick_log_id=new.id,match_id=null where match_id=new.id;
 else
  update public.quick_log_habit_check_ins set match_id=new.id,quick_log_id=null where quick_log_id=new.id;
 end if;
 return new;
end $$;
revoke all on function private.move_quick_log_check_ins() from public,anon,authenticated;
create trigger move_habit_check_ins after insert or update of restored on public.log_matches
 for each row execute function private.move_quick_log_check_ins();

create function private.save_quick_log_habits(payload jsonb) returns jsonb
language plpgsql security invoker set search_path='' as $$
declare
 actor uuid:=auth.uid();
 log_id uuid:=(payload->>'id')::uuid;
 changes jsonb:=payload->'changes';
 new_habit jsonb:=payload->'new_habit';
 habit_title text:=btrim(coalesce(new_habit->>'title',''));
 entry record;
begin
 if not exists(select 1 from public.quick_logs where id=log_id and user_id=actor for update) then
  raise exception 'Quick log unavailable';
 end if;
 if jsonb_typeof(changes) is distinct from 'object' then raise exception 'Invalid check-ins'; end if;
 if new_habit is not null then
  if length(habit_title) not between 1 and 80 then raise exception 'Name the habit in 80 characters or fewer'; end if;
  -- Accept retries of the same client-generated habit after a lost response.
  if not exists(select 1 from public.bad_habits where id=(new_habit->>'id')::uuid
                and user_id=actor and archived_at is null and bad_habits.title=habit_title) then
   if (select count(*) from public.bad_habits where user_id=actor and archived_at is null)>=100 then
    raise exception 'Too many habits';
   end if;
   insert into public.bad_habits(id,user_id,title) values((new_habit->>'id')::uuid,actor,habit_title);
  end if;
 end if;
 -- Only apply edited choices so independent edits on two devices can coexist.
 for entry in select * from jsonb_each_text(changes) loop
  if not exists(select 1 from public.bad_habits where id=entry.key::uuid and user_id=actor and archived_at is null) then
   raise exception 'Habit unavailable';
  end if;
  if entry.value is null then
   delete from public.quick_log_habit_check_ins where quick_log_id=log_id and habit_id=entry.key::uuid;
  else
   insert into public.quick_log_habit_check_ins(user_id,quick_log_id,habit_id,outcome)
    values(actor,log_id,entry.key::uuid,entry.value)
    on conflict(quick_log_id,habit_id) do update set outcome=excluded.outcome;
  end if;
 end loop;
 return jsonb_build_object('id',log_id,
  'log',(select to_jsonb(q) from public.quick_logs q where q.id=log_id),
  'outcomes',(select coalesce(jsonb_object_agg(c.habit_id,c.outcome),'{}'::jsonb)
              from public.quick_log_habit_check_ins c where c.quick_log_id=log_id));
end $$;
revoke all on function private.save_quick_log_habits(jsonb) from public,anon,authenticated;

do $$
declare definition text:=pg_get_functiondef('public.command(text,jsonb,uuid)'::regprocedure);
 anchor text:=' elsif operation=''save_private_reflection'' then';
begin
 if strpos(definition,anchor)=0 then raise exception 'Missing reflection command'; end if;
 execute replace(definition,anchor,' elsif operation=''save_quick_log_habits'' then
  result:=private.save_quick_log_habits(payload);' || anchor);
end $$;

alter function public.snapshot() rename to snapshot_before_quick_log_habits;
create function public.snapshot() returns jsonb language sql stable security invoker set search_path='' as $$
 select public.snapshot_before_quick_log_habits() || jsonb_build_object('quick_log_habit_check_ins',
  coalesce((select jsonb_agg(jsonb_build_object('quick_log_id',c.quick_log_id,'session_id',m.session_id,
    'habit_id',c.habit_id,'outcome',c.outcome) order by m.logged_at,m.id)
   from public.quick_log_habit_check_ins c left join public.log_matches m on m.id=c.match_id
   where c.user_id=(select auth.uid())),'[]'::jsonb));
$$;
revoke all on function public.snapshot() from public,anon;
grant execute on function public.snapshot() to authenticated;
commit;
