-- Trusted console only. The dashboard uses the admin-checked report RPC.
-- Change timezone in private.telemetry_settings; weeks are always Monday-start.
with settings as (select timezone,retention_days,environment from private.telemetry_settings),
resolved as (
 select e.*,coalesce('u:'||e.user_id,'u:'||i.user_id,'a:'||e.anonymous_id) person,
 (e.occurred_at at time zone s.timezone)::date local_day
 from private.telemetry_events e cross join settings s
 left join private.telemetry_identities i using(anonymous_id)
 where e.environment=s.environment and e.occurred_at>=now()-make_interval(days=>s.retention_days)
 and not exists(select 1 from private.telemetry_exclusions x where x.user_id=coalesce(e.user_id,i.user_id))
), periods as (
 select 'day' grain,local_day period_start,e.* from resolved e
 union all
 select 'calendar_week',date_trunc('week',local_day)::date,e.* from resolved e
 union all
 select 'rolling_7_days',(now() at time zone s.timezone)::date-6,e.*
 from resolved e cross join settings s where local_day between (now() at time zone s.timezone)::date-6 and (now() at time zone s.timezone)::date
)
select grain,period_start,
 count(distinct person) filter(where name='app_opened') app_openers,
 count(distinct person) filter(where name='google_auth_clicked') google_starters,
 count(distinct properties->>'auth_attempt_id') filter(where name='google_auth_clicked') google_attempts,
 count(distinct person) filter(where name='auth_succeeded' and properties->>'auth_mode'='interactive') interactive_signins,
 count(distinct person) filter(where name='auth_succeeded' and properties->>'auth_mode'='interactive' and properties->>'auth_provider'='google') google_signins,
 count(distinct person) filter(where name='navigation_clicked') navigation_active_users,
 count(*) filter(where name='navigation_clicked') navigation_clicks,
 count(distinct person) filter(where name='training_session_created') session_creators,
 count(distinct properties->>'training_session_id') filter(where name='training_session_created') sessions_created,
 count(distinct person) filter(where name='quick_log_tapped') quick_log_tappers,
 count(distinct person) filter(where name='quick_log_created') quick_log_users,
 count(distinct properties->>'quick_log_id') filter(where name='quick_log_created') quick_logs_created
from periods group by grain,period_start order by grain,period_start;

-- Daily/weekly per-tab action and people counts, same resolved production population.
with resolved as (
 select e.*,coalesce('u:'||e.user_id,'u:'||i.user_id,'a:'||e.anonymous_id) person,
 (e.occurred_at at time zone s.timezone)::date local_day
 from private.telemetry_events e cross join private.telemetry_settings s
 left join private.telemetry_identities i using(anonymous_id)
 where e.environment=s.environment and e.name='navigation_clicked'
 and not exists(select 1 from private.telemetry_exclusions x where x.user_id=coalesce(e.user_id,i.user_id))
), periods as (
 select 'day' grain,local_day period_start,e.* from resolved e
 union all select 'calendar_week',date_trunc('week',local_day)::date,e.* from resolved e
)
select grain,period_start,properties->>'tab_id' tab_id,count(*) clicks,count(distinct person) users,
 round(count(*)::numeric/nullif(count(distinct person),0),2) clicks_per_user
from periods group by grain,period_start,properties->>'tab_id' order by grain,period_start,tab_id;
