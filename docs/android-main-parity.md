# Android synchronization with main

Source cutoff: `a42637ed36a7359d7d71ee855d38dd7d730329a3` (pinned at the start of this run). The uploaded native Android client is restored into `android/` and updated against main. Kotlin and Swift have separate UIs; this is an explicit port of the changes below.

| Main behavior | Android implementation |
| --- | --- |
| Session editing from training details | Creation and editing share native calendar, preset/custom times and guest search. Saved dates are revealed, one date stays selected, privacy and retained RSVPs are preserved, blank titles use Jiu-Jitsu training, and added times create independent sessions with durable partial-save retries. |
| Profile Activity stamp calendar (#152) | Published history on own/partner profiles, Monday-first monthly pages, owner monkey stamps, latest trained day selection, session tickets and the softened Silverback commentary. Private quick logs remain outside published history. |
| Free open mats teaser (#146, #150, #151) | Account-owned waitlist, nonblocking server command, notification setup/denial handling, confirmation in the joining visit and a map-only card after backgrounding. No Undo control. |
| Onboarding widgets | Roll call completion, Skip and Back continue to widget guidance; the shared answered key prevents the later introduction from repeating. |
| Oversized goal video preparation (#144) | Private streamed import; 1080p/720p AVC/AAC attempts with a 45 MB target and 50 MB acceptance limit; aspect ratio/rotation, SDR tone mapping, explicit 30 fps frame dropping, full-duration checks and cancellation cleanup. Failed items stay inline while successful imports remain. Inputs above 2 GB require trimming. |
| Private one-tap logs and immediate Undo | Activity week card; optimistic changes survive stale refreshes; deletion waits for a pending create |
| Optional technique counts and trends | Account-local counters, editable usual techniques, this-week/last-week charts in Profile |
| Confirm past plans and match private logs | Attendance commands, Activity prompt, undo, match acknowledgment/restoration |
| Compact future and past calendars | Monday-first two-week/month view; multi-day plans a year ahead; single past-day selection; prominent weekdays and date-range heading |
| Retry multi-day creation without duplicate sessions | Durable per-day command keys and persisted creation progress |
| All upcoming accepted/organized sessions | Deduplicated, chronological plans; 90%-width snapping carousel with a visible next card, stable IDs, position dots and accessibility actions; started sessions and pending invites stay out |
| Profile monkey shortcut | The monkey beside your own name opens its editor directly |
| Saved-session restoration | Loading gate prevents sign-up flashes; an account-owned cached snapshot can reveal saved content before the network finishes |
| Details before accepting invitations | Summary opens date, time, note, focus and crew; answering is confined to detail; no participant media for pending invitees |
| Five photos/videos per session post | Ordered gallery, camera/photo picker, bounded video remux, durable jobs and idempotent upload retry |
| Participant photos and host notifications | Take/choose, replace/remove own photo after attendance; expected-media guards; main notification migration |
| Immediate likes and focus checks | Per-entity serialized commands and optimistic state; completion survives codec round trips; numbered Worked on list |
| Goals with per-note references | Local goals, notes with links/photos/videos, shared goals, republishing edited shared copies, animated note insertion/deferred focus, removal confirmation sheet |
| Inline goal-media errors (`c6a0dec9`) | Errors beside the affected note; successful imports retained when another item fails |
| Static customization choices | Native choice chips stay still while the main preview changes |
| Monkey extras | Three spots: head, eyes and mouth; shared fields and renderer |
| What's-new timing and recovery (`#140`, `#141`) | Account-owned snapshot first; one sheet per launch; monkey/extras before widgets; unknown widget state shows nothing; extras recovery uses a v2 key |
| Home-screen widgets | Native Your rhythm and Next session providers; account-bound taps, Log training, accepted/organized next plan |
| Private rhythm history | Paginated RLS-filtered 17-week query; completed sessions require attendance; started accepted plans count |
| Contact search and existing partners (#145) | Search loaded results locally by saved/profile names, username or formatted phone fragment; retain existing partners in their own section; selection changes affect visible new partners only; bulk-follow and invite steps retain all picks |
| Roll call and optional number discovery | Permission-gated contacts, normalized phone numbers, bounded matching batches, SMS confirmation, member-bound Follow, compact account setting |
| Read-only account email | Auth user email; legacy-token fallback used only for display |
| Notification layout and routing | All/Invites tabs, wrapped copy, whole-card destinations, recipient-aware FCM |
| Current invitation host | Generate mymatmonkey.com links when enabled; accept older Lovable QR/custom-scheme links; Android-aware website reference |

## Earlier backend verification

The existing staging project `kwqqglnpoqresgqttkbr` received the 12 missing authenticated main migrations individually. Source checksums and remote migration history are in `android-staging-deployment.json`. Both the original staging baseline plus these migrations and the full repository migration chain passed local PostgreSQL 17 feature checks. The live staging smoke test passed with every synthetic row rolled back; profiles, sessions, posts and outbox remained empty. Production was not modified. Security advisors reported zero ERROR-level findings; current notices and their remediation links are preserved in the deployment record.

The website-only anonymous invitation preview remains omitted, as in the original deployment. Authenticated previews are available. Staging's historical versions differ from source filenames; consult the deployment record before using `supabase db push`.

## Current staging change

This run applied only `android_sync_open_mat_waitlist` (remote version `20261108084926`) to the existing staging project, after explicit owner approval. The waitlist regression passed locally and live with rollback; deployed client read privileges remain denied, and no synthetic users or waitlist rows remained. Security advisories were unchanged: zero errors, 11 warning findings and eight informational findings. Source checksums and mappings are in `android-staging-deployment.json`.

## Validation and remaining setup

This run passed 75 JVM tests (47 model, 19 network, nine data), the generated-token check, whitespace check, staging lint and APK assembly under strict dependency verification. App unit tests report NO-SOURCE and are not included in the count. Lint has zero errors and 20 warnings. All 28 added verification artifacts were checked against official Maven repositories; previous checksum entries were preserved.

The API 29 x86_64 software emulator now runs in this environment. Current component scenarios, screenshots, exact commands, artifact/signing details, platform exceptions and remaining acceptance work are recorded in [the verification report](android-sync-verification.md). Full signed-in acceptance remains incomplete, and the PR remains a draft.

The APK contains the staging URL, publishable key and owner-supplied Google Web client ID. The previous debug signing key was unavailable, so this run uses a new certificate. Register SHA-1 `86:EB:3F:E4:55:7A:C1:49:47:D0:63:CD:66:CC:82:95:6C:F0:69:E7` for `com.tienmai.matmonkey.staging.debug` before testing Google sign-in. A different certificate prevents updating an older debug APK in place; uninstalling clears account-local notes, so preserve needed notes first. Firebase delivery, SMS availability, hosted policy URLs and verified website App Links retain their documented setup needs. Posting stays gated on configured policies and acceptance.

Main advanced after the cutoff to `e457071503790d3ffa1c99c80b5805490efdf51a`. The session-day reminders (#153), open-mats coming-soon change (#155) and calendar introduction (#156) remain outside Android coverage and are listed separately in the report. Their iOS source is merged into this branch for integration; the shared worker conflict was resolved with 27 mocked tests passing, without another deployment.

Goals, their media and technique details persist per account across sign-out; deletion removes them. Local iPhone notes do not automatically migrate. Future Swift changes require an Android port; this record identifies the synchronized revision.
