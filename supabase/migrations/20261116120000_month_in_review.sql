-- A month in review: on the 1st, at 10:00 AM in each member's timezone, one push says
-- last month's review is ready. The review itself is built on the device (technique
-- hits and goals never leave it), so the server only announces it.
-- Push only, like session-day reminders: these rows stay out of the in-app list.

drop policy notifications_read on public.notifications;
create policy notifications_read on public.notifications for select to authenticated
 using(recipient=auth.uid() and kind not in ('session_today','month_review'));

-- Queues the announcement for members whose local time is 10:00 AM or a little after on
-- the 1st (the hour gives cron room to catch up). Everyone with a device gets one, quiet
-- month or not: the review always exists. The dedupe key (member + reviewed month) makes
-- reruns harmless. The app keeps the review on Activity through the 2nd, so the body
-- names the day it leaves (the 3rd).
create function public.queue_month_reviews(at timestamptz default now()) returns int
language plpgsql security definer set search_path='' as $$
 declare queued int:=0; r record; n uuid;
 begin
 for r in
  select p.id as user_id, d.day
  from public.profiles p
  left join public.account_settings a on a.user_id=p.id
  cross join lateral (select (at at time zone coalesce(a.timezone,'UTC')) as local) z
  cross join lateral (select z.local::date as day) d
  where extract(day from z.local)=1 and z.local::time>='10:00' and z.local::time<'11:00'
   and exists(select 1 from public.device_tokens t where t.user_id=p.id)
 loop
  insert into public.notifications(recipient,actor,kind,entity_id,title,message,read_at,dedupe_key)
  values(r.user_id,null,'month_review',null,
   'Your '||to_char(r.day-1,'FMMonth')||', rolled up.',
   'The Silverback kept notes all month. Take a look before it''s gone on '||to_char(r.day+2,'FMDay')||'.',
   now(),r.user_id::text||to_char(r.day-1,'YYYY-MM')||'month_review')
  on conflict(dedupe_key) do nothing returning id into n;
  if n is not null then insert into public.notification_outbox(id) values(n); queued:=queued+1; end if;
 end loop;
 return queued;
 end $$;
revoke all on function public.queue_month_reviews(timestamptz) from public,anon,authenticated;

-- Every five minutes covers :30 and :45 offsets inside the one-hour window.
-- The notification worker's own minute schedule then delivers what's queued.
do $$ begin
 if exists(select 1 from pg_extension where extname='pg_cron') then
  perform cron.schedule('month-reviews','*/5 * * * *','select public.queue_month_reviews()');
 end if;
end $$;
