-- Session-day reminder: at 12:01 AM in each member's timezone, one push per planned
-- session they're going to that day, with the session name, time, gym and one quip.
-- Push only: the in-app Notifications list stays about people, so these rows are
-- hidden from members (the outbox needs a notifications row to deliver).

-- The worker uses this as the push title when present ("Today: Open mat").
alter table public.notifications add column title text check(length(title)<=200);

drop policy notifications_read on public.notifications;
create policy notifications_read on public.notifications for select to authenticated
 using(recipient=auth.uid() and kind<>'session_today');

create index sessions_planned_start on public.sessions(starts_at) where status='planned';

-- Moderately sassy, mat-literate, never guilt, body talk or gear/attire jokes. One per session per day,
-- the same for everyone going, so the crew gets the same line.
create function public.session_day_quip(seed text) returns text language sql immutable set search_path='' as $$
 select (array[
  'Your guard isn''t going to retain itself.',
  'Today''s forecast: 100% chance of getting stuck under someone.',
  'Somebody''s getting swept today. Make sure it''s not you.',
  'You RSVP''d. The mat took that personally.',
  'Hydrate now. Future you, stuck in side control, says thanks.',
  'That sweep you''ve been drilling in your head? Today it fails beautifully.',
  'Leave the ego in the car. Bring the water bottle in.',
  'Pack your bag before "something comes up."',
  'Bring your A-game. Or at least your mouthguard.',
  'Stretch your hips. They have opinions and none of them are good.',
  'Tap early, tap often, show up anyway.',
  'Show up curious. Leave humbled. Repeat.',
  'Cancel plans, not training.',
  'Big day for your cardio. Warn it.',
  'Someone''s going to try a flying armbar. Act surprised.',
  'Eat something. Rolling on an empty stomach is a choice.',
  'Your training partners are counting on you. And on your deodorant.',
  'Fewer bad habits, more good frames. No pressure.'
 ])[1+((hashtext(seed)::bigint%18)+18)%18] $$;

-- Queues reminders for members whose local time is 12:01 AM or a little after
-- (the hour gives cron room to catch up). The dedupe key makes reruns harmless:
-- each member gets one push per session per day. Sessions added or accepted after
-- 1 AM don't send one; you already know about those.
create function public.queue_session_day_reminders(at timestamptz default now()) returns int
language plpgsql security definer set search_path='' as $$
 declare queued int:=0; r record; n uuid;
 begin
 for r in
  select p.user_id, s.id, s.title, s.venue, s.starts_at, z.zone, (at at time zone z.zone)::date as day,
   (s.starts_at at time zone s.timezone)::date as session_day
  from public.sessions s
  join public.session_participants p on p.session_id=s.id and p.rsvp='going'
  left join public.account_settings a on a.user_id=p.user_id
  cross join lateral (select coalesce(a.timezone,s.timezone) as zone) z
  where s.status='planned' and s.starts_at>at and s.starts_at<at+interval '25 hours'
   and (s.starts_at at time zone z.zone)::date=(at at time zone z.zone)::date
   and (at at time zone z.zone)::time>='00:01' and (at at time zone z.zone)::time<'01:00'
   and not public.blocked(p.user_id,s.organizer)
 loop
  insert into public.notifications(recipient,actor,kind,entity_id,title,message,read_at,dedupe_key)
  values(r.user_id,null,'session_today',r.id,'Today: '||r.title,
   to_char(r.starts_at at time zone r.zone,'FMHH12:MI AM')||' at '||r.venue||'. '||public.session_day_quip(r.id::text||r.session_day::text),
   now(),r.id::text||r.user_id::text||r.day::text||'session_today')
  on conflict(dedupe_key) do nothing returning id into n;
  if n is not null then insert into public.notification_outbox(id) values(n); queued:=queued+1; end if;
 end loop;
 return queued;
 end $$;
revoke all on function public.queue_session_day_reminders(timestamptz),public.session_day_quip(text) from public,anon,authenticated;

-- Every minute, so 12:01 lands on time in every timezone (including :30 and :45 offsets).
-- The notification worker's own minute schedule then delivers what's queued.
do $$ begin
 if exists(select 1 from pg_extension where extname='pg_cron') then
  perform cron.schedule('session-day-reminders','* * * * *','select public.queue_session_day_reminders()');
 end if;
end $$;
