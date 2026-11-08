# Android staging device acceptance

Use staging accounts and `com.tienmai.matmonkey.staging.debug`, or the signed staging release. Do not send production invitations into a staging build. The current APK opens Welcome; real sign-in requires staging/OAuth setup.

Test on an Android 10 phone, a current Pixel, and a mid-range Samsung. Include 200% font size and TalkBack. Record app version, device/Android version, expected result and actual result; avoid including invitation capabilities or tokens in logs.

1. Sign in with Google, cancel and retry, create a profile/monkey. Kill and relaunch; verify session restoration. Confirm the same Google account resolves to the same user ID on iOS **staging**.
2. Connect via QR camera, QR image and pasted/shared links. Kill during sign-in with a pending link. Confirm the invitation opens after profile setup. Reject wrong hosts, malformed paths and expired links.
3. Plan a future training with focus details and invited partners. Confirm iOS reads the outline. Pending invitations should show the host only on the current backend; accept before viewing details. Decline, reopen a link, and verify RSVP is preserved.
4. Edit guests/details from the organizer account; verify stale-version errors. Cancel a training and confirm it disappears for partners.
5. After a training begins, select attendees and a camera/library photo, or write a caption. Accept terms. Publish, kill mid-upload, reopen, and verify one memory and one set of credits. Retry a failed upload. Check portrait rotation and GPS removal.
6. Read iOS memories/photos; like, comment, mention an emoji-prefixed handle, edit your caption, report content and delete authorized comments. Check reports with the staging moderator account. Test offline cache and draft restoration.
7. Check friendship weeks across Sunday/Monday, a timezone boundary and DST. Inspect another partner's permitted/private partner list.
8. Receive an iOS shared goal, accept/decline, view notes/parts/links/photos, then revoke it from iOS. Create a local goal with two notes and separate links/photos/videos; verify references stay on their own note, sign-out keeps local notes, and edits to a shared copy reach its recipients.
9. Enable Firebase only after the migration/worker/service account are configured. Deny and allow notification permission. Test iOS → Android and Android → iOS, foreground/background/killed app, notification taps, invalid device cleanup and APNs failure isolation.
10. Sign out, then sign into a different account. Confirm no prior cache/drafts/photos or notification routing appears. Retry while a publish is in flight. Block/unblock; confirm unblocking does not recreate a friendship.
11. Delete a staging account and confirm Auth identity, media and social records are removed. Test the deployed web deletion route separately before Play submission.
12. Install the Play-signed internal build, verify HTTPS App Links with `adb shell pm verify-app-links --re-verify com.tienmai.matmonkey` and `adb shell pm get-app-links com.tienmai.matmonkey`. Confirm permission, startup, scrolling, predictive back and crash/ANR behavior on physical devices.

A debug APK install or passing unit tests does not satisfy this acceptance checklist. Complete the plan's closed-testing and store-policy steps before a public release.

For the current main synchronization, also review recovered extras introductions, inline goal-media errors, quick-log Undo while a request is pending, the compact future/past calendar, mixed five-item galleries, both native widgets, optional Roll call, and private technique trends. See `android-main-parity.md`.
