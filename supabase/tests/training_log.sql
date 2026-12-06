begin;
insert into auth.users(id) values ('10000000-0000-0000-0000-000000000001'),('10000000-0000-0000-0000-000000000002'),('10000000-0000-0000-0000-000000000003');
insert into public.profiles(id,name) select id,'Training test' from auth.users where id::text like '10000000%';
insert into public.account_settings(user_id,timezone) select id,'UTC' from public.profiles where id::text like '10000000%';
-- The assertions below query today; keep this started session on today's date near midnight.
insert into public.sessions(id,organizer,title,starts_at,timezone,venue) values
 ('20000000-0000-0000-0000-000000000001','10000000-0000-0000-0000-000000000001','No-gi',greatest(date_trunc('day',now()),now()-interval '30 minutes'),'UTC','Gym');
insert into public.session_participants select '20000000-0000-0000-0000-000000000001',id,'going',false from public.profiles where id::text like '10000000%';
select set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000000002',true);
set local role authenticated;
do $$begin
 if has_table_privilege('authenticated','public.quick_logs','INSERT')
 or has_table_privilege('authenticated','public.quick_log_settings','INSERT')
 or has_table_privilege('authenticated','public.training_actions','SELECT')
 or has_function_privilege('authenticated','private.training_command(text,jsonb)','EXECUTE')
 or has_table_privilege('anon','public.quick_logs','SELECT') then
 raise exception 'Training data exposed outside the authorized dispatcher';
 end if;
end$$;
-- Queued taps use receipts so replaying a lost track response cannot undo a later untrack.
do $$
declare
 day date:=current_date-3;
 id1 uuid:=gen_random_uuid();
 id2 uuid:=gen_random_uuid();
 other_id uuid:=gen_random_uuid();
 request_key uuid:=gen_random_uuid();
 payload jsonb:=jsonb_build_object('tracked',true,'logged_on',day,'timezone','UTC','id',id1,'removed','[]'::jsonb);
 result jsonb;
begin
 if (public.snapshot()->>'quick_log_day_available')::boolean is distinct from true then raise exception 'Missing day capability'; end if;
 result:=public.command('set_quick_log_day',payload,request_key);
 if (result->'log'->>'id')::uuid is distinct from id1 then raise exception 'Missing tracked log'; end if;
 result:=public.command('set_quick_log_day',payload || jsonb_build_object('id',other_id),gen_random_uuid());
 if (result->'log'->>'id')::uuid is distinct from id1 then raise exception 'Concurrent track created a duplicate'; end if;
 perform public.command('create_quick_log',jsonb_build_object('id',id2,'logged_on',day,'timezone','UTC'),gen_random_uuid());
 result:=public.command('set_quick_log_day',payload || jsonb_build_object('tracked',false,'only_removed',true,'removed',jsonb_build_array(id2)),gen_random_uuid());
 if (result->'log'->>'id')::uuid is distinct from id1 then raise exception 'Undo cleared an independent log'; end if;
 perform public.command('create_quick_log',jsonb_build_object('id',id2,'logged_on',day,'timezone','UTC'),gen_random_uuid());
 result:=public.command('set_quick_log_day',payload || '{"tracked":false}',gen_random_uuid());
 if jsonb_array_length(result->'removed')<>2 or result->'log' is distinct from 'null'::jsonb then raise exception 'Failed to clear duplicate logs'; end if;
 perform public.command('set_quick_log_day',payload,request_key);
 if exists(select 1 from public.quick_logs where logged_on=day) then raise exception 'Replay revived a deleted day'; end if;
 perform public.command('set_quick_log_day',payload || jsonb_build_object('id',other_id),gen_random_uuid());
 result:=public.command('set_quick_log_day',payload || jsonb_build_object('removed',jsonb_build_array(other_id)),gen_random_uuid());
 if (result->'log'->>'id')::uuid is distinct from id1 or not (result->'removed' ? other_id::text) then raise exception 'Failed to apply coalesced off/on'; end if;
 perform public.command('set_quick_log_day',payload || '{"tracked":false}',gen_random_uuid());
end $$;
select public.command('create_quick_log',jsonb_build_object('id','30000000-0000-0000-0000-000000000001','logged_on',current_date,'timezone','UTC'),gen_random_uuid());
do $$begin
 if exists(select 1 from public.quick_log_settings) then raise exception 'Legacy quick log blocked device-cache migration'; end if;
end$$;
-- A private follow-up is optional, and creating a habit and its first mark is atomic.
do $$
declare
 log_id uuid:='30000000-0000-0000-0000-000000000001';
 habit uuid:=gen_random_uuid();
 request jsonb:=jsonb_build_object('id',log_id,'new_habit',jsonb_build_object('id',habit,'title','Late frames'),
                                   'changes',jsonb_build_object(habit,'caught_myself'));
begin
 if public.snapshot()->'quick_log_habit_check_ins' is distinct from '[]'::jsonb then raise exception 'Quick tap recorded a habit'; end if;
 begin
  perform public.command('save_quick_log_habits',request || jsonb_build_object('changes',jsonb_build_object(habit,'didnt_come_up')),gen_random_uuid());
  raise exception 'Untracked outcome accepted';
 exception when check_violation then null;
 end;
 if exists(select 1 from public.bad_habits where id=habit) then raise exception 'Failed check-in left a habit'; end if;
 perform public.command('save_quick_log_habits',request,gen_random_uuid());
 perform public.command('save_quick_log_habits',request,gen_random_uuid());
 if public.snapshot()#>>'{quick_log_habit_check_ins,0,outcome}' is distinct from 'caught_myself' then raise exception 'Check-in missing from snapshot'; end if;
 perform public.command('save_quick_log_habits',jsonb_build_object('id',log_id,'changes',jsonb_build_object(habit,null)),gen_random_uuid());
 if exists(select 1 from public.quick_log_habit_check_ins) then raise exception 'Clearing a choice persisted a mark'; end if;
 perform public.command('save_quick_log_habits',request,gen_random_uuid());
end $$;
select public.command('save_quick_log_techniques','{"techniques":[{"id":"guillotine","name":"Guillotine"}]}',gen_random_uuid());
select public.command('save_quick_log_hits','{"id":"30000000-0000-0000-0000-000000000001","hits":[{"id":"guillotine","name":"Guillotine","count":2}]}',gen_random_uuid());
do $$declare snap jsonb:=public.snapshot(); begin
 if snap->'quick_log_techniques' <> '[{"id":"guillotine","name":"Guillotine"}]'::jsonb then raise exception 'Technique list did not reach snapshot'; end if;
 if snap#>>'{quick_logs,0,hits,0,count}' <> '2' then raise exception 'Quick log hits did not reach snapshot'; end if;
 begin
  perform public.command('save_quick_log_hits','{"id":"30000000-0000-0000-0000-000000000001","hits":[{"id":"guillotine","name":"Guillotine","count":-1}]}',gen_random_uuid());
  raise exception 'Invalid hit count accepted';
 exception when others then
  if sqlerrm='Invalid hit count accepted' then raise; end if;
 end;
end$$;
-- A second device may still hold legacy details after settings exist. Add them only to an
-- untouched server log; once the server owns a value, stale recovery cannot overwrite it.
select public.command('create_quick_log',jsonb_build_object('id','30000000-0000-0000-0000-000000000004','logged_on',current_date-30,'timezone','UTC'),gen_random_uuid());
select public.command('migrate_quick_log_details','{"techniques":[{"id":"guillotine","name":"Guillotine"},{"id":"triangle","name":"Triangle"}],"logs":[{"id":"30000000-0000-0000-0000-000000000004","hits":[{"id":"triangle","name":"Triangle","count":5}]}]}',gen_random_uuid());
do $$begin
 if not (select techniques @> '[{"id":"triangle","name":"Triangle"}]'::jsonb from public.quick_log_settings) then raise exception 'Recovery did not append device-only technique'; end if;
 if (select hits#>>'{0,count}' from public.quick_logs where id='30000000-0000-0000-0000-000000000004')<>'5' then raise exception 'Recovery did not fill untouched log'; end if;
 if (select hits_updated_at from public.quick_logs where id='30000000-0000-0000-0000-000000000004') is null then raise exception 'Recovered log was not protected'; end if;
end$$;
select public.command('migrate_quick_log_details','{"techniques":[{"id":"triangle","name":"Triangle"}],"logs":[{"id":"30000000-0000-0000-0000-000000000004","hits":[{"id":"triangle","name":"Triangle","count":9}]}]}',gen_random_uuid());
do $$begin
 if (select hits#>>'{0,count}' from public.quick_logs where id='30000000-0000-0000-0000-000000000004')<>'5' then raise exception 'Stale recovery overwrote server count'; end if;
end$$;
select public.command('save_quick_log_hits','{"id":"30000000-0000-0000-0000-000000000004","hits":[]}',gen_random_uuid());
select public.command('migrate_quick_log_details','{"techniques":[{"id":"triangle","name":"Triangle"}],"logs":[{"id":"30000000-0000-0000-0000-000000000004","hits":[{"id":"triangle","name":"Triangle","count":7}]}]}',gen_random_uuid());
do $$begin
 if (select hits from public.quick_logs where id='30000000-0000-0000-0000-000000000004')<>'[]'::jsonb then raise exception 'Recovery resurrected a cleared server count'; end if;
end$$;
select public.command('delete_quick_log','{"id":"30000000-0000-0000-0000-000000000004"}',gen_random_uuid());
-- A same-day plan must have started; timezone cannot bypass the timestamp guard.
reset role;
insert into public.sessions(id,organizer,title,starts_at,timezone,venue) values
 ('20000000-0000-0000-0000-000000000002','10000000-0000-0000-0000-000000000001','Later today',now()+interval '1 minute','UTC','Gym');
insert into public.session_participants values
 ('20000000-0000-0000-0000-000000000002','10000000-0000-0000-0000-000000000001','going',false);
select set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000000001',true);
set local role authenticated;
do $$declare refused boolean:=false; begin
 begin
 perform public.command('mark_training_done','{"session_id":"20000000-0000-0000-0000-000000000002","action_id":"40000000-0000-0000-0000-000000000099","timezone":"Pacific/Honolulu"}',gen_random_uuid());
 exception when others then refused:=true; end;
 if not refused then raise exception 'Unstarted plan accepted'; end if;
 refused:=false;
 begin
 perform public.command('complete_and_publish','{"session_id":"20000000-0000-0000-0000-000000000002","caption":"Too early","attendees":["10000000-0000-0000-0000-000000000001"]}',gen_random_uuid());
 exception when others then refused:=true; end;
 if not refused then raise exception 'Unstarted plan published'; end if;
 if exists(select 1 from public.session_participants where session_id='20000000-0000-0000-0000-000000000002' and attended) then raise exception 'Failed completion changed attendance'; end if;
end$$;
select set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000000002',true);
select public.command('mark_training_done','{"session_id":"20000000-0000-0000-0000-000000000001","action_id":"40000000-0000-0000-0000-000000000001"}',gen_random_uuid());
do $$begin
 if (select status from public.sessions where id='20000000-0000-0000-0000-000000000001')<>'planned' then raise exception 'Guest completed host plan'; end if;
 if (select count(*) from public.session_participants where attended)<>1 then raise exception 'Guest affected other attendance'; end if;
 if (select quick_log_count from public.training_days(current_date,current_date,'UTC'))<>1 then raise exception 'Quick log missing'; end if;
end$$;
do $$declare refused boolean:=false; begin
 begin
 perform public.command('complete_and_publish','{"session_id":"20000000-0000-0000-0000-000000000001","caption":"Guest cannot post","attendees":["10000000-0000-0000-0000-000000000002"]}',gen_random_uuid());
 exception when others then refused:=true; end;
 if not refused then raise exception 'Guest published'; end if;
 refused:=false;
 begin
 perform public.command('create_quick_log',jsonb_build_object('id',gen_random_uuid(),'logged_on',current_date+1,'timezone','UTC'),gen_random_uuid());
 exception when others then refused:=true; end;
 if not refused then raise exception 'Future quick log accepted'; end if;
 if (select count(*) from public.training_days(current_date,current_date,'UTC') where quick_log_count=1 and jsonb_array_length(sessions)=1)<>1 then raise exception 'Day query lost guest attendance'; end if;
end$$;
select public.command('undo_training_done','{"action_id":"40000000-0000-0000-0000-000000000001"}',gen_random_uuid());
reset role;
-- A distant quick log remains separate; the three-hour boundary is inclusive.
insert into public.quick_logs(id,user_id,logged_on,logged_at,timezone) values
 ('30000000-0000-0000-0000-000000000002','10000000-0000-0000-0000-000000000003',current_date,now()-interval '5 hours','UTC');
select set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000000001',true);
set local role authenticated;
do $$begin
 if public.snapshot()->'quick_log_habit_check_ins' is distinct from '[]'::jsonb then raise exception 'Another account can read check-ins'; end if;
 begin
  perform public.command('save_quick_log_habits','{"id":"30000000-0000-0000-0000-000000000001","changes":{}}',gen_random_uuid());
  raise exception 'Another account can edit this log';
 exception when others then if sqlerrm<>'Quick log unavailable' then raise; end if; end;
 if exists(select 1 from public.quick_logs) then raise exception 'Quick logs leaked to host'; end if;
 if exists(select 1 from public.quick_log_settings) then raise exception 'Quick log settings leaked to host'; end if;
end$$;
select public.command('mark_training_done','{"session_id":"20000000-0000-0000-0000-000000000001","action_id":"40000000-0000-0000-0000-000000000002"}',gen_random_uuid());
do $$begin
 if (select count(*) from public.session_participants where attended)<>3 then raise exception 'Host did not fill joined days'; end if;
 if exists(select 1 from public.posts) then raise exception 'Mark done published'; end if;
 if exists(select 1 from public.notifications) then raise exception 'Mark done created a notification'; end if;
end$$;
reset role;
do $$begin
 if exists(select 1 from public.quick_logs where id='30000000-0000-0000-0000-000000000001') then raise exception 'Near log not merged'; end if;
 if not exists(select 1 from public.quick_log_habit_check_ins where match_id='30000000-0000-0000-0000-000000000001' and outcome='caught_myself') then raise exception 'Matching lost habit outcome'; end if;
 if not exists(select 1 from public.quick_logs where id='30000000-0000-0000-0000-000000000002') then raise exception 'Distant log merged'; end if;
end$$;
set local role authenticated;
select public.command('undo_training_done','{"action_id":"40000000-0000-0000-0000-000000000002"}',gen_random_uuid());
reset role;
do $$begin
 if (select count(*) from public.quick_logs)<>2 then raise exception 'Undo lost merged log'; end if;
 if not exists(select 1 from public.quick_log_habit_check_ins where quick_log_id='30000000-0000-0000-0000-000000000001' and outcome='caught_myself') then raise exception 'Undo lost habit outcome'; end if;
 if (select hits#>>'{0,count}' from public.quick_logs where id='30000000-0000-0000-0000-000000000001')<>'2' then raise exception 'Undo lost quick log hits'; end if;
 if (select hits_updated_at from public.quick_logs where id='30000000-0000-0000-0000-000000000001') is null then raise exception 'Undo lost quick log detail ownership'; end if;
 if exists(select 1 from public.session_participants where attended) then raise exception 'Undo retained attendance'; end if;
end$$;
select set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000000001',true);
set local role authenticated;
select public.command('mark_training_done','{"session_id":"20000000-0000-0000-0000-000000000001","action_id":"40000000-0000-0000-0000-000000000003"}',gen_random_uuid());
-- Photo preparation must also work after separate completion.
select public.command('prepare_media','{"session_id":"20000000-0000-0000-0000-000000000001"}',gen_random_uuid())->>'id' as completed_media \gset
insert into storage.objects(bucket_id,name) select 'session-photos',object_key from public.media_assets where id=:'completed_media';
select public.command('save_session_photo',jsonb_build_object('session_id','20000000-0000-0000-0000-000000000001','media_id',:'completed_media'),gen_random_uuid());
do $$declare snap jsonb:=public.snapshot(); begin
 if not (snap ?& array['quick_logs','quick_log_details_available','quick_log_techniques','training_days','log_matches','shared_session_ids']) then raise exception 'Live feature snapshot fields missing'; end if;
 if not exists(select 1 from public.media_assets where state='ready') then raise exception 'Completed session photo was not saved'; end if;
end$$;
select public.command('complete_and_publish','{"session_id":"20000000-0000-0000-0000-000000000001","caption":"Good rolls","attendees":["10000000-0000-0000-0000-000000000001","10000000-0000-0000-0000-000000000002"]}',gen_random_uuid());
do $$begin
 if (select count(*) from public.posts)<>1 then raise exception 'Completed session cannot publish'; end if;
 begin
 perform public.command('undo_training_done','{"action_id":"40000000-0000-0000-0000-000000000003"}',gen_random_uuid());
 raise exception 'Published completion was undone';
 exception when others then
 if sqlerrm='Published completion was undone' then raise; end if;
 end;
end$$;
-- Guests also need publication state to hide their completion Undo.
select set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000000002',true);
do $$begin
 if not public.shared_training_sessions() @> '["20000000-0000-0000-0000-000000000001"]'::jsonb then raise exception 'Guest publication state missing'; end if;
end$$;
select set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000000001',true);
select public.command('manage_participant','{"session_id":"20000000-0000-0000-0000-000000000001","user_id":"10000000-0000-0000-0000-000000000002","remove":true}',gen_random_uuid());
reset role;
do $$begin
 if exists(select 1 from public.session_participants where user_id='10000000-0000-0000-0000-000000000002') then raise exception 'Removal retained attendance'; end if;
end$$;
rollback;
