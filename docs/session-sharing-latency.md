# Faster training invitation sharing

The Training list prepares invitation URLs for its first four eligible hosted
sessions; opening another session's menu or session details prepares that session.
Preparation stays in memory, never copies to the clipboard or publishes a session,
and does not change its privacy, attendees, RSVP or notification state.

Both native Share actions immediately show **Preparing share…** and suppress repeat
taps until the sheet appears. The sheet receives just the URL, as before. Leaving
the screen cancels presentation; a failed preparation can be retried with Share.

The runtime shares in-flight preparation with taps, avoids the global loading state
and skips the full snapshot refresh previously performed before presentation.
Prepared URLs expire according to the server, with a one-minute safety margin and
at most five minutes of local reuse. Sign-out and account changes clear this cache
and discard pending results. Redemption always checks current server permissions;
revocation from another device may leave a locally cached URL visible until the
next validation, but does not let recipients bypass revocation.

`prepare_session_token` reuses active tokens, including invitations made by older
clients, without renewing their expiry or revoking previously sent links. If none
exists it privately creates a one-day capability. The existing `session_token`
command retains its explicit rotation behavior for older clients.

## Rollout and validation

`20261115013510_prepare_session_invitations.sql` was deployed to production
(Mat Mind, `cmiqavyrazypmulrfezj`) on November 14, 2026 (Pacific), recorded as
`20261115054138_prepare_session_invitations`. The production smoke test passed
with temporary fixtures rolled back: active-link reuse, expiry, revocation, host
authorization, cancelled sessions and unchanged privacy/attendance. A new iOS
build is still required to deliver early preparation and loading feedback.

The SQL regression is included in the database CI and local test script. Native
cache tests are in `SessionInvitationLinkCacheTests` in the existing app test target.
Run the IntentionalTrainingNotes scheme's tests in Xcode on macOS.

On an iPhone, test Share from Upcoming and details on a slow connection: immediately
after opening the screen, after preparation, after dismissing the sheet, and after
leaving the screen during preparation. Verify that repeat taps open one sheet,
failed requests allow retry, and sign-out never presents an old account's link.
Use two accounts to confirm that preparing repeatedly preserves an already sent
invitation and doesn't expose a friends-only session to followers.

For profiling, measure tap → URL ready separately from URL ready → native sheet
visible. The second interval belongs largely to iOS; system share suggestions,
installed extensions and device load can still affect it.
