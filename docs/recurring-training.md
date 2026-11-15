# Recurring training

Plan a training keeps its calendar, time chips, Location and Description inputs.
A plain **Repeat** row beneath the time chips opens **Doesn't repeat**, **Every
week**, and **Every 2 weeks**, with an optional inclusive end date. Repeating
training uses one starting day; returning to Doesn't repeat restores multi-select.
Past training cannot repeat. The main action explicitly says recurring when enabled.

Each occurrence is a normal session with its own attendance, per-date decline,
edits, focus checks and completion. Invitees receive one in-app invitation for the
series. Accepting any invited occurrence accepts every existing and future date;
an individual date can still be declined afterward. The saved rule keeps the
original local time and timezone across daylight saving changes. Editing one
occurrence changes only that occurrence.
Session details show a **Recurring training** row beneath the date and time for
hosts, accepted guests and pending invitees. One-off sessions omit the row.
Pending invites use `20261112032511_recurring_invitation_details.sql` to expose
the series marker; the repeat template stays private. That migration was deployed
on November 11, 2026 (Pacific). The label requires a new iOS build.
Deleting one occurrence leaves the schedule running; Training's delete menu also
offers **Stop all future repeats**. Stopping keeps past sessions and completed
memories and cancels every future planned occurrence in that series.

## Rollout

Apply `supabase/migrations/20261111051307_recurring_training.sql` and
`supabase/migrations/20261116120001_recurring_training_invitations.sql`, then
`supabase/migrations/20261116120002_recurring_training_invite_projection.sql` and
`supabase/migrations/20261116120003_hide_accepted_recurring_invites.sql` before
shipping the updated iOS app. These changes include the migrations; merging does
not deploy them. With `pg_cron` enabled, the first migration installs the hourly
`recurring-training` job. Check that job exists and succeeds before shipping. If
pg_cron is not yet enabled, enable it and register the job:

```sql
select cron.schedule('recurring-training', '7 * * * *',
 'select public.materialize_recurring_training()');
```

The server materializes a rolling four-week window and replenishes it hourly,
including when the organizer hasn't reopened the app. A start further ahead
creates the first four weeks from that date. Weekly rules initially create five
dates, including both ends of the window; fortnightly rules create three.
Unfollowing, blocking or deleting a partner prevents invitations to newly generated
dates. Existing occurrences keep their own attendance rows, while a series
acceptance is durable and inherited by later dates. Rule locks, occurrence
uniqueness and command receipts protect simultaneous workers and request retries.
Only the host can stop their series. Templates stay in the private schema, and
members cannot invoke the materialization worker. The app supports up to 20
ongoing repeat rules per host.

## Validation

`supabase/tests/recurring_training.sql` covers repeat/end-date validation,
weekly/fortnightly generation, DST, retry, one notification and one invite card per series, acceptance
inheritance, per-date declines, deleting one occurrence, unfollowing, host-only
cancellation and worker/template access. It is included in `scripts/test-database.sh`.
`MultiDayScheduleTests` covers the calendar model, local-date encoding,
multi-select restoration and preview creation/retry/stop behavior.

The recurring-details update passed the disposable PostgreSQL regression suite.
A hosted transaction verified pending-invite series markers, creation, retries,
RSVPs, cancellation and DST, then rolled back all test data. Invitation-helper
permissions and security advisories are unchanged. Native XCTest coverage includes
pending-invitation series mapping; running it requires Xcode on macOS.

Device checks: confirm the Repeat row has no enclosing card; the original field
boxes remain. Select a day/time, enable a repeat, try an end date and submit.
Confirm the generated dates in Training and that the guest receives one in-app
invitation. Accept one date and confirm every future date is joined; decline one
later date and confirm the rest stay joined. Delete another, then stop all future
repeats and confirm past history remains. Also verify a one-off multi-date plan and
Already happened retain their existing behavior.
