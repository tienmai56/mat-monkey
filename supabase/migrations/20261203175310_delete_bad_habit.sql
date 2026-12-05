begin;
set local lock_timeout = '5s';

-- The command envelope authenticates and serializes writes for the same owner.
-- Remove an empty reflection only if this habit supplied its last check-in.
do $migration$
declare
 definition text := pg_get_functiondef('public.command(text,jsonb,uuid)'::regprocedure);
 anchor text := $a$ elsif operation='save_private_reflection' then$a$;
 branch text := $b$ elsif operation='delete_bad_habit' then
 entity := (payload->>'habit_id')::uuid;
 if entity is null then raise exception 'Habit required'; end if;
 delete from public.private_reflections as reflection_row
 where reflection_row.user_id=actor and reflection_row.note=''
 and exists (select 1 from public.bad_habit_check_ins as check_row
             where check_row.user_id=actor and check_row.session_id=reflection_row.session_id and check_row.habit_id=entity)
 and not exists (select 1 from public.bad_habit_check_ins as check_row
                 where check_row.user_id=actor and check_row.session_id=reflection_row.session_id and check_row.habit_id<>entity);
 -- The foreign key cascades to this habit's entire check-in history.
 delete from public.bad_habits h where h.user_id=actor and h.id=entity;
$b$;
begin
 if strpos(definition,anchor)=0 then raise exception 'Reflection command branch missing'; end if;
 execute replace(definition,anchor,branch || anchor);
end $migration$;

do $migration$
declare
 definition text := pg_get_functiondef('public.snapshot()'::regprocedure);
 anchor text := $a$'private_reflections_available',true$a$;
begin
 if strpos(definition,anchor)=0 then raise exception 'Reflection capability missing'; end if;
 execute replace(definition,anchor,anchor || $a$, 'bad_habit_removal_available',true$a$);
end $migration$;
commit;
