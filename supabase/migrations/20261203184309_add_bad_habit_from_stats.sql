begin;
set local lock_timeout = '5s';

-- Use the same authenticated, per-owner serialized command as session check-ins.
do $migration$
declare
 definition text := pg_get_functiondef('public.command(text,jsonb,uuid)'::regprocedure);
 anchor text := $a$ elsif operation='save_private_reflection' then$a$;
 branch text := $b$ elsif operation='add_bad_habit' then
 declare habit_title text := btrim(coalesce(payload->>'title',''));
 begin
  if length(habit_title) not between 1 and 80 then raise exception 'Name the habit in 80 characters or fewer'; end if;
  select h.id into entity from public.bad_habits h
   where h.user_id=actor and h.archived_at is null and lower(h.title)=lower(habit_title);
  if not found then
   if (select count(*) from public.bad_habits h where h.user_id=actor and h.archived_at is null)>=100 then
    raise exception 'Too many habits';
   end if;
   insert into public.bad_habits(id,user_id,title) values(gen_random_uuid(),actor,habit_title) returning id into entity;
  end if;
  result := jsonb_build_object('id',entity);
 end;
$b$;
begin
 if strpos(definition,anchor)=0 then raise exception 'Reflection command branch missing'; end if;
 execute replace(definition,anchor,branch || anchor);
end $migration$;
commit;
