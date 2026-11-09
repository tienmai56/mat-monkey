# Product telemetry and dashboard

Implemented November 8, 2026 (Pacific). Production project: Mat Mind. Dashboard: https://mat-monkey-insights.maiphuongthuytien98.chatgpt.site/

## What is deployed and what must ship

The `product_telemetry`, `telemetry_existing_user_cohorts`, and `telemetry_backend_failures` migrations are deployed to production and staging. Production retains the same versions as the local filenames. Staging's native migration timestamps differ because it was used to check deployment first. The dashboard is a private Site. One requested app account is an analytics administrator and is excluded from reports as an internal account. No sample data was inserted in either database.

The iOS changes must be compiled, signed, and shipped. This Linux executor has no Xcode, so native XCTest and device sign-in remain release checks; the existing macOS workflow now includes the native telemetry tests. Users must opt in via **Settings → Share usage data**, available on Welcome and in Stats → Account. Consent is off initially and resets when a different person uses the device. The user requested 180-day retention and confirmed the production Site URL was added to Supabase Auth's Redirect URLs.

## Architecture and source of truth

The existing SwiftUI UI calls the live `AppRuntime`. `ProductTelemetry` persists identifiers, queued events, consent changes, and retry contexts in a separate UserDefaults record. Auth credentials remain in the existing Keychain-backed `BackendClient`; no token is copied into telemetry. Delivery runs in background tasks; delivery failure never opens an app error or holds up logout.

The original `public.command` business payload and its idempotency checks remain unchanged. Opted-in saves use `public.telemetry_command`, an invoker facade over a private, authenticated dispatcher. It calls the existing command, then inserts a private outbox row in the **same transaction**. An outbox trigger inserts the saved-record event. Business rows and the success outbox disappear together when a save rolls back. Unchanged business retries reuse their original receipt and outbox primary key. A unique saved-record index provides a second layer of deduplication.

A telemetry trigger error leaves the durable outbox committed and raises only a controlled warning. A 15-minute cron job reconciles saved-record outbox entries; a daily job purges raw history. Outbox data contains only the minimal analytics context and saved IDs. It does not copy command request notes. Collection for old clients remains off; the command dispatcher works as before. Business save errors are caught inside a database subtransaction: the failed save rolls back, a controlled failure event commits, and the wrapper returns the original caller error in an envelope that BackendClient converts to the existing app error. Failed-attempt events have deterministic IDs, so retries count once. Native network error responses are observable client events with `failure_stage=server_request`, rather than claims that a database transaction definitely failed. A lost response can coexist with an actual committed success; the outbox is authoritative.

## Identity rules

- Generate one random anonymous UUID on the installation before authentication, but do not transmit events before consent.
- A fresh process launch creates a new analytics session. Returning after at least 30 minutes in the background creates another. UI rerenders and brief foreground transitions do not produce new opens.
- The collector derives authenticated `user_id` from `auth.uid()`; it never accepts a claimed user ID from an event. The first verified authenticated delivery binds the anonymous segment to that account. Queries resolve old anonymous events to the account retroactively.
- A claimed segment cannot be rebound to another account. Logout or account switching rotates the anonymous/session IDs, resets consent, and keeps previously queued signed-in events scoped to their original owner. Queued anonymous history from an old segment is never assigned to the next account.
- Signed-in activity across devices resolves to the same account. Anonymous activity across devices, reinstalls, and cleared storage cannot be reliably deduplicated. Different accounts belonging to one human remain separate.
- The backend retains minimal first-open, first-session and first-quick-log timestamps so raw retention does not create repeat first activations. For an opted-in existing member, first-action markers use earlier **committed command timestamps**, without copying notes or fabricating old events. Account creation time distinguishes existing accounts from new signup cohorts.

## Consent, deletion and exclusion

The owner’s account is permanently excluded as internal traffic using its immutable authenticated account ID, across devices and reporting windows. On November 8 (Pacific), `telemetry_excluded_identity_linking` was deployed to production and staging: excluded accounts still link their pre-sign-in anonymous segment, so their earlier anonymous activity and first-use markers are also removed from report populations. Regression checks cover this case and ensure a delayed excluded batch cannot recreate a withdrawn identity.

Collection is opt-in because no existing consent policy was found and the user specified retention only. Local queues clear immediately on withdrawal. The server deletes linked events, outbox entries, identity links and first-use markers; it blocks in-flight events after withdrawal. If offline, withdrawal stays queued and retries when the same account reconnects. Anonymous unclaimed history can be erased using the installation's random ID. A before-delete trigger on `auth.users` erases linked pre-auth history and markers in the existing account-deletion flow.

Raw events and outbox rows expire after 180 days of server receipt / commit time. Reports also filter event-time history to 180 days. Minimal lifetime first-use timestamps remain until consent withdrawal or account deletion. This exception is disclosed in the dashboard and should be included in the app privacy policy and App Store privacy details before release. Expired anonymous first markers without remaining events are purged. Infrastructure backups and Supabase operational logs retain their existing platform policies.

Development builds send `environment=development`; production ingestion accepts only the server's configured environment. Staging can be configured to `development` in `private.telemetry_settings`. Production exclusions are server-owned `private.telemetry_exclusions` rows with `internal`, `test`, or `automation` reasons, applied retroactively after identity resolution. Known bot/crawler/headless user agents are rejected. Native clients are not browser automation. Unknown bots and a malicious modified client remain a collection limit; anonymous intake should also have gateway rate limiting at larger volumes. Payloads are bounded to 50 events / 64 KiB and 240 events per anonymous ID per minute.

## Event dictionary

All events use schema version 1, a random unique `event_id`, UTC `occurred_at` and server `received_at`, anonymous/account identity, analytics `session_id`, app version, platform, environment, screen, source and controlled properties. Properties have a fixed allowlist. Unexpected properties are dropped. Only fixed error codes are accepted: `cancelled`, `provider_unavailable`, `invalid_callback`, `auth_rejected`, `network`, `save_rejected`, `validation`, `unknown`.

| Event | Source | Trigger and correlation |
|---|---|---|
| app_opened | Frontend | First usable launch or return after 30 minutes inactive; not rerenders. |
| google_auth_clicked | Frontend | Explicit Google button action, before provider presentation; fresh auth_attempt_id. Native web authentication remains within the app process, so the enclosing async attempt survives the provider redirect. Process-killed attempts have no invented failure or completion. |
| auth_succeeded | Auth | Recorded only after the existing Auth backend verifies the session. `interactive` includes provider and auth_attempt_id; restored sessions use `restored` and are excluded from sign-in counts. |
| auth_failed | Frontend/auth | Observable provider cancellation, verification rejection or network failure; same auth_attempt_id. |
| navigation_clicked | Frontend | Explicit tab-bar binding setter only. Activity, Training, Goals, Stats. Programmatic `setTab`, initial render, and redirects do not count. |
| training_session_creation_started | Frontend | Entering an editor (`attempt_stage=editor`) and submitting a save (`attempt_stage=save`). Editor intent and save attempts are separate stages; only save-stage attempt IDs reconcile to record IDs. Batch-date creation has a stable save key for each date. |
| training_session_created | Backend | Committed create_session outbox; creation_attempt_id is the original command key; training_session_id is the actual saved ID. |
| training_session_creation_failed | Backend/frontend | Backend rejects use `failure_stage=backend`; local validation uses `frontend_validation`; a real request error uses `server_request`. Same save attempt ID. No raw error text. |
| quick_log_tapped | Frontend | Immediate Activity logging or opening the new-log sheet in Stats. Sheet appearance and save reuse the same event/attempt ID, preventing duplicate intent on a rerender. |
| quick_log_created | Backend | Committed create_quick_log outbox; actual quick_log_id and creation_attempt_id. Optimistic UI is not a success. |
| quick_log_failed | Backend/frontend | Backend save rejection or observable network failure; same attempt ID. Disabled invalid controls do not fabricate submissions. |
| onboarding_step_viewed | Frontend | Profile setup, Roll call, widgets, stamps; deduplicated within a session. |
| onboarding_step_completed | Backend/frontend | Saved profile through the outbox; completing/dismissing optional introductions. Skipping an optional introduction counts as finishing it, not granting OS permission. |

The Google OAuth flow uses ASWebAuthenticationSession and returns its code through the existing PKCE callback. The analytics attempt lives in the enclosing authenticate task. It is independent from the Google PKCE verifier; the verifier and tokens never enter telemetry. A process kill is an unobserved abandonment; the next fresh attempt has its own ID.

## Metrics and denominators

All report populations use the same timezone, platform filter and production exclusions. The shared `metrics.mjs` engine deduplicates again by event ID and successful record ID. All raw pages are loaded before totals are replaced; a failed page never renders partial totals. At 500,000 events it refuses a partial report and directs the operator to SQL aggregation. This first version is intended for current app volume; a materialized aggregate API is the next scale step.

| Metric | Numerator / counting unit | Denominator / window |
|---|---|---|
| Unique openers | Distinct resolved people with app_opened | Calendar day, calendar week or trailing seven local calendar days; no action-count denominator. |
| Google starters | Distinct resolved people with google_auth_clicked | Selected period. Distinct auth_attempt_id count shown separately. |
| Interactive sign-ins | Distinct people with auth_succeeded, auth_mode=interactive | Selected period, with Google-provider breakdown. Restoration/refresh excluded. |
| Weekly active users | Distinct people with navigation_clicked | Monday–Sunday week or report date plus six prior local calendar dates. |
| Session creators | Distinct people with training_session_created | Daily/weekly/date-range population. |
| Sessions created | Distinct persisted training_session_id | Daily/weekly/date-range actions. |
| Quick-log users / logs | Distinct people / distinct quick_log_id with quick_log_created | Daily/weekly/date-range population. |
| Quick-log user conversion | Unique tappers who also saved in the period | All unique tappers in the same period. A descriptive overlap, not an ordered cohort funnel. |
| Quick-log attempt conversion | Distinct matching creation_attempt_id with a successful save | Distinct quick-log tap attempt IDs in the same period. Outcomes outside the selected period are not included. |
| Navigation clicks | Total deduplicated navigation_clicked events | Daily/weekly and tab breakdown; unique people are separate. |
| Frequency | Total feature usage | Unique users of that feature in the selected period. |
| Weekly adoption | Feature users who are also navigation-active | All navigation-active people in that same calendar week and platform population. Saved-action-only users remain in total feature users but not the weekly adoption numerator. |
| Repeat use | Users with use in a later observed calendar week | Feature users first observed in an earlier selected week; those first seen this week are not eligible yet. This is observed repeat, not a full retention survival estimate. |

The trend selector supports all daily/weekly required counts. Daily unique totals are never added to get weekly users. Calendar-week edges may be partial. The current-week comparison uses the same weekday span from the prior week; the current day is still incomplete. Rolling seven-day windows use calendar dates in the configured zone, so their duration can differ from 168 hours at DST boundaries.

The ordered onboarding funnel starts from each person's first selected open: app_opened → google_auth_clicked → interactive Google auth_succeeded → first training session **or** first quick log. Successful retries can convert after cancellation. Each transition gives entering/completing people, conversion, drop-off, median time and observed failure/cancellation users. Activation branches each use verified sign-ins as their denominator. Users may complete both branches. Missing completions are never automatically errors.

The seven-day window begins at cohort entry and spans seven elapsed days. Same-session additionally requires the same analytics session. New users have a first tracked open in the period and no older authenticated account; existing accounts are returning even on their first instrumented launch. Recent seven-day cohorts are shown as pending and excluded by default until mature; the user can include provisional cohorts. Historical command markers prevent existing users from reactivating through a feature they already used. Previously deleted records/receipts cannot reconstruct earlier history. Median times use completed journeys only.

## Queries, maintenance and access

The dashboard calls only `telemetry_report_page` using the signed-in account's access token and a publishable key. The server checks a private administrator table, applies exclusions and resolves identities. Neither ordinary users nor anonymous visitors can select raw tables or call reports. Security-definer code lives in the unexposed private schema; public facades are security invoker with explicit grants and empty search paths.

To add an administrator, use a trusted SQL console and insert the **verified account UUID** in `private.telemetry_admins`. Use `private.telemetry_exclusions` for known internal/test/automated accounts. Never make either table client-writable, and never authorize on user-editable user_metadata. The dashboard's browser stores its own session in sessionStorage; it never logs its authentication data into analytics. The Google callback clears the code from the URL.

`cron.job` should contain `telemetry-reconcile` every 15 minutes and `telemetry-retention` daily at 08:17 UTC. Failures are visible in `cron.job_run_details`. Reconciliation replays only missing committed saved records. A deliberately malformed optional context can remain pending without breaking business saves and should be investigated if warnings appear outside validation.

See `supabase/telemetry-reporting.sql` for trusted-console aggregates. Do not grant raw schema access to the dashboard.

## Validation performed and remaining checks

Passed locally against PostgreSQL 17 with every current app migration: anonymous → authenticated linking, server-derived user identity, claimed-segment account separation, event/record dedupe, successful training and quick-log commands, stable retry keys, failed-save rollback with a durable backend failure event, malformed-context nonblocking outbox, reconciliation, admin-only reporting, retroactive internal/test exclusion, development exclusion, withdrawal erasure, late delivery after opt-out, re-opt-in, account deletion and retention. All SQL fixtures roll back. A remote staging write-test transaction was not run after its native confirmation expired; staging deployment and read-only access/job checks passed.

Passed **16 Node metric tests**: local midnight, Monday/week and year boundaries, DST fallback, weekly deduplication, attempt vs people counts, restoration exclusion, ordered/attempt-correlated funnels, both activation branches, recent-cohort maturity, cancellation and retry, prior activation, existing-account returning cohorts, native/Postgres UUID case reconciliation, consistent weekly adoption and later-week repeat.

Passed Chromium browser checks: all report tabs, date/platform filters, empty platform population, daily/calendar/rolling modes, funnel windows/cohorts/maturity, timezone preference, connection dialog, CSV download, 390/768/1440 layouts, asset loading, no horizontal page overflow and no browser exceptions. Private publication is verified through Sites. No real Google sign-in was performed as the user; they must authenticate themselves.

Added four native XCTest cases for initial consent, lifecycle dedupe/inactivity, disk persistence and anonymous linking, account separation, stable retry context and pending offline withdrawal. **Not executed here:** iOS compilation, simulator XCTest, real Google cancellation/redirect on-device, signed release/TestFlight and physical-device offline recovery. Run the existing macOS CI and exercise the opt-in anonymous → Google → create session → quick-log path before releasing.
