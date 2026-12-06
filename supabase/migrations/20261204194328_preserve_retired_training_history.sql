-- Past-list retirement is presentation only. Keep session/attendance rows for rhythm.
-- The earlier expire_unshared_training migration was deployed remotely but absent
-- from this checkout. Replace its entry point as well as removing its cron job.
begin;
set local lock_timeout='5s';
set local statement_timeout='60s';

create or replace function private.purge_expired_unshared_training(at_time timestamptz default now())
returns integer
language sql
security invoker
set search_path=''
as $$ select 0 $$;
revoke all on function private.purge_expired_unshared_training(timestamptz)
 from public,anon,authenticated;
comment on function private.purge_expired_unshared_training(timestamptz) is
 'Compatibility no-op: retired training cards keep their underlying history and rhythm data.';

do $$
begin
 if exists(select 1 from pg_extension where extname='pg_cron') then
  perform cron.unschedule(j.jobid) from cron.job j where j.jobname='expired-unshared-training';
 end if;
end $$;
commit;
