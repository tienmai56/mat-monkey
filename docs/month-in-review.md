# A month in review: rollout

On the 1st of each month, members get a look back at the month that just ended:
a card at the top of Activity for two days, a push at 10:00 AM local time, and an
eight-card story that ends in a shareable image. Design details live in
`DESIGN.md` › A month in review.

## How it works

1. **The review is built on the device.** `MonthReview.make` reads what the app
   already has: sessions you host or are going to, quick logs, technique hits
   (stored on the device), session photos, goals (stored on the device) and
   session goals. Nothing new is written to the database.
2. **The entry shows by the calendar.** `MonthReviewPeriod.current` returns last
   month's review from 00:00 on the 1st until 00:00 on the 3rd, in the device's
   timezone. The authenticated account creation time must be before that local
   month boundary, so someone who joins during the new month never sees the
   previous month's card or opens it from a push. No flag is stored, so an
   eligible card is always there on those two days and always gone after.
3. **The push is queued by the server.** `public.queue_month_reviews()` runs
   every five minutes (pg_cron job `month-reviews`). For members whose local
   time (`account_settings.timezone`) is between 10:00 and 11:00 AM on the 1st
   and who have a device token, it inserts a `month_review` notification and
   queues it in the outbox. Accounts created during that new local month are
   excluded. The dedupe key (member + reviewed month) makes reruns no-ops. The
   existing `notification-worker` delivers it unchanged. RLS hides these rows
   from the in-app Notifications list.
4. **The Silverback's lines are a fixed library.** `MonthReviewQuotes` picks a
   line by how much data a card has and fills in numbers and names. To add or
   change a line, edit the arrays there; `MonthReviewTests` checks every line
   fills in cleanly.
5. **One model call names the new topic.** The app posts that month's goal and
   session-goal text to the `month-review-topic` edge function, which asks
   Claude Haiku through OpenRouter for a two-to-four-word topic (or null) and
   returns it. The app asks once per account and month and keeps the answer in
   `UserDefaults`. If the call fails, the card uses an on-device guess.

## Deploy

1. Apply `supabase/migrations/20261116120000_month_in_review.sql`, then
   `supabase/migrations/20261202120000_skip_new_member_month_reviews.sql`.
2. Check the job exists:
   `select jobname, schedule from cron.job where jobname='month-reviews';`
3. Set the function's secret, then deploy it:
   `supabase secrets set OPENROUTER_API_KEY=...` and
   `supabase functions deploy month-review-topic`.
4. Ship the app build. Older builds receive the push and open the app normally,
   without the card.

The feature works without step 3: the topic card falls back to its on-device
guess until the function is live.

## Privacy

- Goal titles, goal notes and session goals leave the device only for the
  topic call, are sent through OpenRouter to Anthropic by the function, and
  are not stored by the function. Entries are capped at 40 lines of 400
  characters. Review both providers' data-handling terms before wide release.
- The function requires a signed-in member but has no per-member rate limit.
  Add one before a wide release if abuse is a concern.

## Tests

- `supabase/tests/month_in_review.sql`: 10 AM timing, timezones, the one-hour
  window, dedupe, the December/January boundary, new-member and device-token
  filters, privacy.
- `IntentionalTrainingNotesTests/MonthReviewTests.swift`: the two-day window,
  each card's counts, the topic guess, and every line in the quote library.
- Prototype: **MatMindPrototype** scheme › long-press the Silverback on
  Activity › States › **A month in review · entry on Activity**. That
  preset now loads a date-relative sample month with seven sessions, twelve
  training days, technique hits, four photographed sessions, a top partner,
  and a new half-guard goal. It is preview-only and never writes to Supabase.
