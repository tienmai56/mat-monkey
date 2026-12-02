-- A member who joins after a new local month starts has no previous month in
-- Mat Monkey to review. Do not queue that account's first month-review push.
create or replace function public.queue_month_reviews(at timestamptz default now()) returns int
language plpgsql security definer set search_path='' as $$
 declare queued int:=0; r record; n uuid;
 begin
 for r in
  select p.id as user_id, d.day
  from public.profiles p
  join auth.users u on u.id=p.id
  left join public.account_settings a on a.user_id=p.id
  cross join lateral (select (at at time zone coalesce(a.timezone,'UTC')) as local) z
  cross join lateral (select z.local::date as day) d
  where extract(day from z.local)=1 and z.local::time>='10:00' and z.local::time<'11:00'
   and u.created_at < (d.day::timestamp at time zone coalesce(a.timezone,'UTC'))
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
