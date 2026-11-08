# Android synchronization with main

Source: `666687ef` (7 November 2026, America/Los_Angeles). The uploaded native Android client is restored into `android/` and updated against main. Kotlin and Swift have separate UIs; this is an explicit port of the changes below.

| Main behavior | Android implementation |
| --- | --- |
| Private one-tap logs and immediate Undo | Activity week card; optimistic changes survive stale refreshes; deletion waits for a pending create |
| Optional technique counts and trends | Account-local counters, editable usual techniques, this-week/last-week charts in Profile |
| Confirm past plans and match private logs | Attendance commands, Activity prompt, undo, match acknowledgment/restoration |
| Compact future and past calendars | Monday-first two-week/month view; multi-day plans a year ahead; single past-day selection; prominent weekdays and date-range heading |
| Retry multi-day creation without duplicate sessions | Durable per-day command keys and persisted creation progress |
| All upcoming accepted/organized sessions | Deduplicated, chronological plans; swipeable ticket roll with peeking sheets, stable IDs, Next session and accessibility actions; started sessions and pending invites stay out |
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

## Backend verification

The existing staging project `kwqqglnpoqresgqttkbr` received the 12 missing authenticated main migrations individually. Source checksums and remote migration history are in `android-staging-deployment.json`. Both the original staging baseline plus these migrations and the full repository migration chain passed local PostgreSQL 17 feature checks. The live staging smoke test passed with every synthetic row rolled back; profiles, sessions, posts and outbox remained empty. Production was not modified. Security advisors reported zero ERROR-level findings; current notices and their remediation links are preserved in the deployment record.

The website-only anonymous invitation preview remains omitted, as in the original deployment. Authenticated previews are available. Staging's historical versions differ from source filenames; consult the deployment record before using `supabase db push`.

## Validation and remaining setup

Final artifact `VALIDATION.json` records tests, lint, alignment and signing. Regression cases cover launch/account ownership, recovered prompt keys, leap days and calendar bounds, pending invitations, gallery order/limits, focus decoding, Auth phone changes, note references, optimistic refresh races, action keys, private technique counts and sign-out/deletion boundaries.

Emulator/device acceptance is pending. This workspace has no `/dev/kvm` and lacked space for the emulator plus system image; its partial installer was removed. Successful Google sign-in is not claimed. The debug build uses a new signing certificate; register the SHA-1 from `APK-SIGNING.txt` for `com.tienmai.matmonkey.staging.debug` before checking Google login.

The source ZIP excludes actual config and signing keys. This workspace's APK includes the existing staging URL, publishable key and supplied Google Web client ID. Firebase delivery, SMS-provider availability, policy URLs, verified website App Links and Play distribution still need account/website setup. Posting stays gated on configured policies and acceptance.

Goals, their media and technique details persist per account across sign-out; deletion removes them. Local iPhone notes do not automatically migrate. Future Swift changes require an Android port; this record identifies the synchronized revision.
