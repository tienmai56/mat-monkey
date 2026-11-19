# Open mat sharing

Live open mat details offer **… → Copy link** to any member, including the organizer.
The copied URL uses the existing `/session/<64 hex characters>` route. The website's
session summary, App Store fallback, universal links, native `InvitationLinks`
parser and pending-link sign-in continuation are reused. A recipient returns to
the original link after installing; deferred linking across installation is not
provided by the existing invitation flow.

`open_mat_token` creates a session-kind capability targeting an open mat and its
displayed date. `join_link` validates the same capability expiry, revocation and
block rules, then returns `open_mat_id` for navigation. Redeeming records private
access to that date so `open_mat_board` can return it outside the recipient's city.
It does not join, send invitations, connect people or create a training session.
Recipients use the existing **Join open mat** action to attend; reopening after
leaving preserves that choice. Ordinary training links retain their behavior.

The read-only preview keeps the existing website session JSON contract, including
the correct timezone and date. It returns an attendance count with an empty names
list; no attendee IDs, full notes or admin feedback. Native details retain the existing attendee names and photos. Private access grants are unavailable through the Data
API; all writes use `command()` with its actor lock, rate limit and receipts.

Each link targets one occurrence, including for weekly open mats, and expires at
the end of that date. Copying again does not invalidate earlier copies. The same
member reuses their active token. Unpublishing, moderation back to review, blocking
the recipient, or moving to another occurrence prevents redemption and removes
the mat from linked board access. Revoking an individual token stops further
redemption; access already granted for that date behaves like an already-opened
training invitation. Attendance saves include the displayed `occurs_on` so a stale
screen cannot silently join the next week's date.

## Rollout and validation

Apply `20261115120001_share_open_mats.sql` after the existing open mat migrations,
then ship an updated signed iOS build. This source change does not deploy it.
The shared-link website requires no new route: it uses the existing session
preview contract. Older iOS builds cannot navigate the new open mat result.

Run `sh scripts/test-database.sh` for the full local database suite, including
`supabase/tests/open_mat_sharing.sql`. CI runs the new suite too. It covers preview
privacy, out-of-city access, duplicate opens and receipts, join/leave preservation,
forwarded links, date/expiry rules, blocks, moderation, unpublishing and grants.
`BackendSessionTests.testOpenMatLinksUseTrainingInvitationContinuationAndOpenMatDetails`
checks native routing, pending-link retention, the copy URL and no implicit RSVP.
Native XCTest and simulator checks require macOS/Xcode.

On a device:

1. Open live open mat details as the organizer, then as a visitor. Tap **… → Copy
   link** and paste it into Messages. Check the date and gym in the preview.
2. Open as another member outside the mat's city: details open and attendance
   stays unchanged. Join, leave, reopen; leaving is preserved.
3. Open while signed out, sign in or finish profile setup, and verify the same mat
   opens. With no app installed, verify the existing invitation website and install
   action, then return to the original link after installing.
4. Unpublish or send the mat back for review, then reopen the link: unavailable.
   Expired links and last week's links must not open a different occurrence.
