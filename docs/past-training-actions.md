# Past training actions and retirement

Completed cards retain two independent actions using the shared small Button component (36pt visible height, 14pt display text and 14pt horizontal padding):

- **Post proof** uses primary coral for an unpublished session. Once published, it becomes secondary **View training proof**, opening the published post even when it has left the loaded Activity feed. The clients resolve the post ID with an authenticated, session-filtered read of the existing posts table; normal row-level visibility rules still apply.
- **Check in** opens the private habit editor. A saved habit outcome changes it to **[check] Checked in** with mint-100/mint-700 styling. It stays enabled for review and editing. A private note or legacy untracked habit is not a recorded outcome.

Existing contribution, attendance and backend capability checks still apply. A guest’s unpublished contribution can be reopened for replacement. Sharing and check-in status remain independent. Buttons always share one horizontal row below the avatars. **Post proof** stays the same at every width. When full labels do not fit, shorten the published-state label to **View proof** and omit the redundant check icon while retaining the mint **Checked in** state. Compact buttons share the available width, keep single-line labels and full accessibility descriptions; the rest of the card opens session details. No backend migration or deployment is required.


After 72 hours from the session start, a card with neither a published memory nor the current attendee's recorded habit outcome leaves Past. A memory or habit outcome keeps it visible. Filtering happens only in the Training list: session, attendance, media, rhythm and Stats history remain available.

## Deployed cleanup investigation

Production (`cmiqavyrazypmulrfezj`) deployed `expire_unshared_training` as `20261202191131`; staging (`kwqqglnpoqresgqttkbr`) deployed it as `20261202190948`. Neither source migration was present in this checkout. Both enabled `expired-unshared-training` at `23 * * * *` and invoked `private.purge_expired_unshared_training()` immediately on deployment.

The deployed routine deleted sessions still marked **planned**, at least three days old, with no post. It also removed related media, invitations, notifications and friendship credits. It did not check habit outcomes. Its deletion could remove a started plan's contribution to rhythm; completed-status sessions were excluded. Successful cron run records do not establish how many sessions were deleted.

`preserve_retired_training_history` removes that named cron job and replaces the old function with a revoked, invoker-security compatibility no-op. No rows are deleted or rewritten by this migration. It also works on clean databases where the earlier remote-only migration is absent. Previously deleted rows are not restored by this change.

Applied December 4, 2026: staging migration `20261204194604`, production migration `20261204194628`. Both verified zero remaining jobs with that name, a zero-result compatibility function even at a future timestamp, invoker security, and revoked member execution. Production security-advisor categories/counts were unchanged.

## Verification

- `TrainingMemoryTests` and `TrainingCalendarTests` cover independent action resolution, current attendance, publication pagination, the exact 72-hour boundary, and retained rhythm/session history.
- `supabase/tests/retired_training_history.sql` invokes the compatibility function at current and future times, retaining old planned/completed sessions, attendance and saved media, without queued storage deletion. Anonymous/member execution remains revoked.
- The database regression script and CI include the new SQL test. Native acceptance checks are in [the quick-log guide](quick-training-log-regression.md#past-training-memory-cta-checks).
- The full disposable-database regression suite passed, including the new retirement test. All 121 Android model tests passed. iOS tests require macOS/Xcode.

New iOS and Android builds are required for card presentation and filtering.

## Persistent-action verification

Regression coverage now includes same-row bounds for the shared/checked-in combinations at normal width and 320dp with 1.5x text, revisiting a guest contribution, published-post lookup outside the feed, account clearing during lookup, and an isolated Android card flow that reopens Checked in and View memory. Source whitespace and generated-token checks pass. Native suites were not executed in this Cloud workspace: Xcode is unavailable and the Gradle bootstrap fails with `UnknownHostException: services.gradle.org`.
