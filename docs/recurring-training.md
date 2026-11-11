# Recurring training

Plan a training keeps its calendar, time chips, Location and Description inputs.
A plain **Repeat** row beneath the time chips opens **Doesn't repeat**, **Every
week**, and **Every 2 weeks**, with an optional inclusive end date. Repeating
training uses one starting day; returning to Doesn't repeat restores multi-select.
Past training cannot repeat. The main action explicitly says recurring when enabled.

Each occurrence is a normal session with its own invitation, RSVP, edits, focus
checks and completion. The saved rule keeps the original local time and timezone
across daylight saving changes. Editing one occurrence changes only that occurrence.
Deleting one occurrence leaves the schedule running; Training's delete menu also
offers **Stop all future repeats**. Stopping keeps past sessions and completed
memories and cancels every future planned occurrence in that series.

## Rollout

Apply `supabase/migrations/20261111051307_recurring_training.sql` before shipping
the updated iOS app. This change includes the migration; merging does not deploy
it. With `pg_cron` enabled, the migration installs the hourly `recurring-training`
job. Check that job exists and succeeds before shipping. If pg_cron is not yet
enabled, enable it and register the job:

```sql
select cron.schedule('recurring-training', '7 * * * *',
 'select public.materialize_recurring_training()');
```

The server materializes a rolling four-week window and replenishes it hourly,
including when the organizer hasn't reopened the app. A start further ahead
creates the first four weeks from that date. Weekly rules initially create five
dates, including both ends of the window; fortnightly rules create three.
Unfollowing, blocking or deleting a partner prevents invitations to newly generated
dates. Existing occurrences keep their independent RSVPs. Rule locks, occurrence
uniqueness and command receipts protect simultaneous workers and request retries.
Only the host can stop their series. Templates stay in the private schema, and
members cannot invoke the materialization worker. The app supports up to 20
ongoing repeat rules per host.

## Validation

`supabase/tests/recurring_training.sql` covers repeat/end-date validation,
weekly/fortnightly generation, DST, retry and notification deduplication,
independent RSVPs, deleting one occurrence, unfollowing, host-only cancellation
and worker/template access. It is included in `scripts/test-database.sh`.
`MultiDayScheduleTests` covers the calendar model, local-date encoding,
multi-select restoration and preview creation/retry/stop behavior.

Device checks: confirm the Repeat row has no enclosing card; the original field
boxes remain. Select a day/time, enable a repeat, try an end date and submit.
Confirm the generated dates in Training. RSVP on one date, delete another, then
stop all future repeats and confirm past history remains. Also verify a one-off
multi-date plan and Already happened retain their existing behavior.
