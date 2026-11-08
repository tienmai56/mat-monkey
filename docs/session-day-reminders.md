# Session-day push: rollout

At 12:01 AM in each member's timezone, members get one push per planned session
they're going to that day: "Today: {name}" / "{time} at {gym}. {quip}". Design
details live in `DESIGN.md` › Session-day push.

## How it works

1. `public.queue_session_day_reminders()` runs every minute (pg_cron job
   `session-day-reminders`, created by the migration when pg_cron is installed).
   For members whose local time (`account_settings.timezone`, falling back to the
   session's timezone) is between 12:01 and 1:00 AM, it inserts a
   `session_today` notification and queues it in the outbox. The dedupe key
   (session + member + local date) makes the rest of the hour's runs no-ops and
   lets the job catch up if a run is missed. Quips use the session's date in its
   own timezone, so attendees receive the same quip across local date boundaries.
2. The existing `notification-worker` (also every minute) delivers it, using the
   new `notifications.title` column as the push title, with `interruption-level:
   passive` and no sound. Before each delivery attempt, it checks that the session
   is still planned and has not started, and that the recipient is still going.
   Ineligible reminders are completed without sending; failed eligibility reads
   are retried. Members with push turned off are skipped as usual.
3. RLS hides `session_today` rows from members, so they never show in
   Notifications or the unread count. Tapping the push opens the session.

## Deploy

1. Apply `supabase/migrations/20261108200000_session_day_reminders.sql`.
2. Check the job exists: `select jobname, schedule from cron.job where jobname='session-day-reminders';`
3. Deploy `notification-worker`. Until it's deployed, the old worker still
   delivers these pushes, but titled "Mat Monkey" and with sound.
4. Ship the app build that knows the `session_today` kind (older builds ignore
   the tap and open the app normally).

## Tests

- `supabase/tests/session_day_reminders.sql`: 12:01 timing, timezones,
  RSVP states, cancellation, dedupe, the 1 AM cutoff and privacy.
- `scripts/test-notification-worker.mjs`: title, quiet delivery and routing.
