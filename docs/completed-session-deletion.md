# Delete completed training

Completed session details now offers the host a trash icon beside Share. Confirmation explains that deletion is permanent and affects everyone's contributions, training history and streak credit. Guests have no session-delete action. The screen closes only after a successful save; a failure stays on the session with the existing error alert.

`delete_completed_session` uses the existing authenticated, idempotent command dispatcher. Its private helper locks the session, checks the caller is the host and the session is completed, and removes its memory, comments, likes, tags, reports, media records (including participant and pending uploads), invitation capabilities, streak credits, notifications/outbox, training actions and matches. Prior command payloads attached to this session are removed too. Independent quick logs, goals and other recurring dates remain.

Storage keys are queued transactionally in an RLS-enabled table accessible only to the service role. The scheduled notification worker removes these objects through the Storage API and acknowledges only successful removals. Failures leave keys queued for retry, including when an acknowledgement fails after deleting a file. No storage metadata is deleted directly. Existing signed URLs can remain usable until file cleanup; clients can retain copies already downloaded.

The successful client command persists cache cleanup before refreshing, including historical session rows, so a failed refresh cannot restore the deleted session.

## Rollout

This change is implemented locally; it has not been deployed. Apply `20261117082748_delete_completed_session.sql`, then deploy the updated `notification-worker` before distributing the iOS build. Keep its existing scheduled invocation and `NOTIFICATION_WORKER_SECRET`; no new secrets are required. Monitor `session_media_deletions` for keys that remain queued. Deleting a session does not stop its recurring rule.

## Validation

- `supabase/tests/delete_completed_session.sql`: host/guest/authentication boundaries, planned-session rejection, idempotent retries, atomic rollback after a late failure, linked-record cleanup, storage queue privacy and preservation of independent sessions/logs.
- `node scripts/test-notification-worker.mjs`: 27 tests, including media cleanup success, storage/network/acknowledgement failures and a notification removed after being claimed.
- Native regression added for server failure, successful deletion, host-only access and preview behavior. Run the app's Xcode tests on macOS; this Linux workspace cannot build SwiftUI.
- The broader database runner passes through telemetry, then fails at the existing recurring assertion **future dates respect unfollowing**. The same failure reproduces on a fresh database excluding the new deletion migration. The following month-review suite passes independently.

On device, open a host's completed session with multiple contributors, cancel the confirmation once, then confirm deletion. Check Training, Activity, Stats and streaks after refresh/relaunch for both host and guest. Test offline failure and retry, private completion without a published memory, a recurring date, large Dynamic Type and VoiceOver.
