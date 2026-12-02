begin;
insert into auth.users(id) values
 ('81000000-0000-0000-0000-000000000001'),
 ('81000000-0000-0000-0000-000000000002');
insert into public.profiles(id,name) values
 ('81000000-0000-0000-0000-000000000001','Reflector'),
 ('81000000-0000-0000-0000-000000000002','Partner');
insert into public.account_settings(user_id,timezone) values
 ('81000000-0000-0000-0000-000000000001','UTC'),
 ('81000000-0000-0000-0000-000000000002','UTC');
insert into public.sessions(id,organizer,title,starts_at,timezone,venue,status) values
 ('82000000-0000-0000-0000-000000000001','81000000-0000-0000-0000-000000000001','Half guard',now()-interval '1 hour','UTC','Gym','completed');
insert into public.session_participants(session_id,user_id,rsvp,attended) values
 ('82000000-0000-0000-0000-000000000001','81000000-0000-0000-0000-000000000001','going',true),
 ('82000000-0000-0000-0000-000000000001','81000000-0000-0000-0000-000000000002','going',true);

select set_config('request.jwt.claim.sub','81000000-0000-0000-0000-000000000001',true);
set local role authenticated;
do $$begin
 if has_table_privilege('authenticated','public.private_reflections','INSERT')
 or has_table_privilege('authenticated','public.bad_habits','UPDATE')
 or has_table_privilege('authenticated','public.bad_habit_check_ins','DELETE')
 or has_function_privilege('authenticated','private.reflection_command(text,jsonb)','EXECUTE') then
  raise exception 'Private reflection writes bypass the command envelope';
 end if;
end$$;

select public.command('save_private_reflection',jsonb_build_object(
 'session_id','82000000-0000-0000-0000-000000000001',
 'note','Keep my elbow close',
 'new_habits',jsonb_build_array(jsonb_build_object(
  'id','83000000-0000-0000-0000-000000000001','title','Posting my hand in closed guard')),
 'check_ins',jsonb_build_array(jsonb_build_object(
  'habit_id','83000000-0000-0000-0000-000000000001','outcome','caught_myself'))
),gen_random_uuid());

do $$declare snap jsonb:=public.snapshot(); begin
 if snap->>'private_reflections_available'<>'true' then raise exception 'Reflection capability missing'; end if;
 if snap#>>'{private_reflections,0,note}'<>'Keep my elbow close' then raise exception 'Private note missing'; end if;
 if snap#>>'{bad_habits,0,title}'<>'Posting my hand in closed guard' then raise exception 'Habit missing'; end if;
 if snap#>>'{bad_habit_check_ins,0,outcome}'<>'caught_myself' then raise exception 'Check-in missing'; end if;
 if exists(
  select 1 from public.posts
  where session_id='82000000-0000-0000-0000-000000000001'
 ) then raise exception 'Private reflection created a public post'; end if;
end$$;

-- The training partner sees none of the owner's private rows.
select set_config('request.jwt.claim.sub','81000000-0000-0000-0000-000000000002',true);
do $$declare snap jsonb:=public.snapshot(); begin
 if jsonb_array_length(snap->'private_reflections')<>0
 or jsonb_array_length(snap->'bad_habits')<>0
 or jsonb_array_length(snap->'bad_habit_check_ins')<>0 then
  raise exception 'Private reflection leaked to a training partner';
 end if;
end$$;

-- Emptying the reflection removes its note/check-in but keeps the tracked habit.
select set_config('request.jwt.claim.sub','81000000-0000-0000-0000-000000000001',true);
select public.command('save_private_reflection',jsonb_build_object(
 'session_id','82000000-0000-0000-0000-000000000001','note','',
 'new_habits','[]'::jsonb,'check_ins','[]'::jsonb
),gen_random_uuid());
do $$begin
 if exists(select 1 from public.private_reflections) then raise exception 'Cleared reflection remains'; end if;
 if exists(select 1 from public.bad_habit_check_ins) then raise exception 'Cleared check-in remains'; end if;
 if (select count(*) from public.bad_habits)<>1 then raise exception 'Clearing reflection removed tracked habit'; end if;
end$$;

rollback;
