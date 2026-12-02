begin;
set local lock_timeout = '5s';
set local statement_timeout = '60s';

create index bad_habit_check_ins_habit_id
 on public.bad_habit_check_ins(habit_id);
create index bad_habit_check_ins_session_id
 on public.bad_habit_check_ins(session_id);
create index private_reflections_session_id
 on public.private_reflections(session_id);

commit;
