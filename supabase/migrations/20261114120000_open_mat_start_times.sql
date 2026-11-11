-- Open mats no longer ask for an end time: the app shows only when they start, and keeps
-- each one for two hours (ends_minute) so today's stays joinable while it's on. The
-- "New open mat near you" wording follows: "Every Saturday, 11:00 AM" or "Sat, Nov 14, 10:00 AM".
create or replace function private.open_mat_when(m public.open_mats) returns text
language sql immutable set search_path='' as $$
 select case when m.occurs_on is null
   then 'Every '||btrim(to_char(date '2024-01-01'+(m.weekday-1),'Day'))
   else to_char(m.occurs_on,'Dy, Mon FMDD') end
  ||', '||to_char(time '00:00'+make_interval(mins=>m.starts_minute),'FMHH12:MI AM')
$$;
revoke all on function private.open_mat_when(public.open_mats) from public,anon,authenticated;
