# Android synchronization with main

## November 18 profile-setup parity follow-up

The pinned iOS source for this pass is main `858c7a098b818c84dd516e11f388c49ae45663ac` (2026-11-15 08:50:31 UTC, `Show days trained in rhythm widgets`). Android continues from `7c9ba6c37cc9c271053518fca026427bcf4d90e6` on `codex/android-main-parity`; the source cutoff did not move during implementation. No backend schema, RPC, Storage policy, Auth setting or Edge Function changed in this UI follow-up.

The reported Android screen was the post-Google first-run profile setup, not the iOS-equivalent welcome screen. The Android implementation had remained on an older monolithic profile editor. The audited gaps and their resolutions are:

| Latest iOS behavior | Previous Android gap | Android implementation in this follow-up |
| --- | --- | --- |
| Dedicated four-step Details → Meet → Build → Reveal setup | One details step and one generic monkey editor; different copy and no reveal | Added a dedicated, state-restorable setup flow with matching progress dots, headers, copy, back/skip actions, CTA labels and sticky footers. Account profile editing remains separate. |
| External labels, 50 dp inputs, 16 dp gutters, Bricolage/Archivo typography and paper/coral/ink surfaces | Large floating-label Material fields and mismatched hierarchy | Added setup-specific design-system surfaces using the generated Mat Monkey tokens, exact field/button dimensions, 3 dp button edges, focus/error states and iOS wordmark treatment. |
| Optional circular photo with dashed placeholder, square JPEG processing and retry-safe avatar upload | Generic full-width photo preview/button and no setup-specific presentation | Added the circular photo row, camera affordance, remove action, bounded square import, stale-request/account guards and existing-object verification after a dropped upload response. |
| Required private phone split into country menu and local number, phone keyboard, inline SMS states and restored confirmed number | One international text field using a generic keyboard and global errors | Added the same ten country codes, E.164 rules, longest-prefix restoration, phone/OTP keyboards, inline send/confirm/errors, and exact-number invalidation when the member edits either part. |
| Name, confirmed phone, home gym and an adult belt are all required before Next | Home gym and belt did not gate progress; belt defaulted to white | Centralized the iOS validation policy and kept Next disabled until all required values are present and the current E.164 number is confirmed. |
| Adult belts only; stripes are edited later | Youth belts and Stripes appeared during setup | Setup now offers only White, Blue, Purple, Brown and Black belt tiles and always saves `stripes: 0`. |
| Random waiting monkey; Meet crew; full Mood/Fur/Haircut/Extras builder; final polaroid/name preview | No Meet or Reveal screen and generic horizontal chips | Added the current iOS option titles/codes, fixed option thumbnails, three-column tiles, worn-extra removal, one extra per slot, crew row, profile preview and reveal card. Empty extras save as the same empty string iOS sends. |
| Fixed header/scrolling body/sticky CTA that remains usable with the keyboard | Form and CTA could be obscured by the IME | The setup shell independently scrolls its body and applies IME padding only to the sticky footer; phone and verification inputs use their native numeric keyboards. |

`ProfileSetupPolicyTests` cover formatted-number normalization, iOS E.164 bounds, longest country-prefix restoration, adult-belt enforcement, exact verified-number matching and all required Details fields. A deterministic debug fixture and instrumentation test cover the four iOS steps, reject the retired copy/Stripes field, and compile into the staging Android-test APK.

Generated-token and whitespace checks pass. The required Gradle baseline passes with **119 unit tests** (82 model, 22 network, 15 data), zero failures/skips; the app unit-test target remains `NO-SOURCE`. Staging-debug lint passes with 0 errors and 26 warnings. Both the staging-debug app and Android-test APKs compile. Staging-debug assembly, APK v2 signature verification and 16 KB ZIP alignment pass. The locally built staging APK has SHA-256 `711356b8d167f104c759f8c6c996d835a8359f195000cd0dedfa0a48e2e7dd22` and an ephemeral host debug certificate SHA-256 `cff2385f15a4acc90ace0d99e553c1d546295c23d4c3d58c9dcd77ef73755a4b`; it is build evidence, not a distribution artifact.

Runtime instrumentation remains unexecuted in this worker. There was no connected device or preinstalled emulator, and a provisioned software-only API 35 emulator had no KVM. Its first boot never completed package/storage initialization; APK installation failed inside Android's `StorageManagerService` before application code launched. Run the compiled focused fixture on a hardware-accelerated emulator/device before release. Google Credential Manager's reported “Add a Google account to your device” path is already mapped intentionally and requires a Google-enabled image/device with an enrolled account; an AOSP-only emulator cannot complete that sign-in path.

## November 15 follow-up (implementation and staging deployment complete; production release blocked)

The pinned iOS source is main `5b6542e6619eed623dc36c649bbeaf9e00c3c0a5`. The audited two-day window is **2026-11-13 05:44:27 UTC through 2026-11-15 05:44:27 UTC** (November 12, 9:44 p.m. through November 14, 9:44 p.m. Pacific). Android work continues from `f3c59f43` on `codex/android-main-parity`; the source cutoff will not move during this run.

| Main behavior in the pinned window | Android implementation in this follow-up |
| --- | --- |
| One actionable card per recurring invitation; stale cards disappear after accepting the series | Invitation rows are enriched from previews/cached sessions, grouped by series while retaining the earliest occurrence, and filtered when any occurrence is already accepted. |
| Immediate, stable comments without unrelated command latency | Comments are inserted optimistically with a client identity, retain that identity when the server ID/hydration arrives, roll back on failure, and use per-intent command serialization instead of one app-wide command mutex. Draft text clears immediately and is restored when a send fails. |
| Reusable invitation links and background preparation | Hosted upcoming training links are prefetched without a global spinner. Concurrent requests share a single account-bound in-memory fetch; links are revalidated within five minutes and never beyond server expiry. Explicit sharing retains a legacy-server fallback without rotating links during prefetch. |
| Verified phone setup and automatic private contact suggestions | New setup requires Auth SMS confirmation, enables discovery after profile creation, and skips the removed Roll call onboarding screen. Existing members get the phone prompt before older announcements. Contacts permission is requested once after onboarding/announcements; already-authorized address books refresh privately at most daily and remain account-bound. Manual Roll call entry points are removed while the account discovery setting remains. |
| Recovery-safe, server-backed private quick-log techniques and hits | Capability-gated server techniques/hits become authoritative. Existing local details merge once with a durable per-account checkpoint; creates wait for recovery and explicitly own an empty hit list. Edits save both technique definitions and per-log counts, refresh from the server, and retain the private local fallback for legacy backends. |
| Saved goal-note content, card-level editing, compact attachment actions, spacing/default expansion cleanup | Existing goal parts show numbered text, links, photos and videos read-only until Edit. Blank untouched entries stay hidden, part-level Edit/Delete actions replace always-on controls, all parts remain expanded by default, and Link plus Photo / video use compact text actions. |
| Recurring detail labeling | Pending and accepted/hosted recurring training details show the recurring marker. |

Platform-only changes in the window require no Android source change: the Apple Settings round trip, Xcode target/conflict repairs, and iOS Month Review fixes for a feature not present in the Android product. The open-mat empty map was already non-interactive on Android. Production deployment documentation does not change client behavior.

Generated-token and whitespace checks pass. The full Gradle baseline passes with **116 unit tests** (79 model, 22 network, 15 data), zero failures/skips; the app unit-test target is `NO-SOURCE`. New coverage exercises recurring invite projection, authoritative quick-log details, invitation-link concurrency/account switching/expiry, optimistic comment identity across refresh, and authenticated confirmed-phone reads. Staging-debug lint passes with 0 errors and 24 warnings, and staging-debug assembly/signature/16 KB ZIP alignment pass. The locally built APK has SHA-256 `c373ed6f7bf3c88964044e41c000898c18590ce216191b4380c5bfc55b68add9`; it uses an ephemeral host debug certificate and is build evidence, not the preserved distribution artifact.

Staging project `kwqqglnpoqresgqttkbr` already had the recurring-invitation and recovery-safe quick-log migrations, so they were not replayed. The two missing source migrations were applied as remote `20261115074034_contact_discovery_default` and `20261115074041_prepare_session_invitations`. Hosted rollback smoke tests passed for confirmed/unconfirmed contact defaults, opt-out, invitation reuse, organizer authorization, revocation, expiry, unchanged privacy/participants and cancellation; all synthetic Auth/profile rows were confirmed absent afterward. Security, performance and health advisor counts match the pre-deployment baseline, with no health findings and no new security findings.

The Android production client is not deployed. This environment has no production config, upload keystore, Play publishing credential or usable GitHub credential, and authenticated device/emulator acceptance remains incomplete. A signed production AAB, source push/PR and Play release therefore remain blocked; the ephemeral debug APK must not be promoted.

## November 10 follow-up

The two-day iOS window is **2026-11-09 06:40:32 UTC through pinned main `d489277d5b21df8f418079eedebb083a368ed261`** (November 8, 10:40 p.m. through November 10, 10:33 p.m. Pacific). The Android implementation, staging actions, current checks and remaining acceptance are recorded in [the follow-up report](android-sync-nov10.md). The historical checks and hashes below belong to the earlier run.

This is a bounded follow-up to the `44249eaa` baseline. Features introduced between that older baseline and the start of this two-day window (including Apple sign-in, calendar-provider sync, telemetry and animated story video export) are not established as Android parity by this audit.

## Earlier synchronization


Source cutoff: `44249eaafab7b8847f3b981e8f215a6b5d105e42` (pinned at the start of this run). The uploaded native Android client is restored into `android/` and updated against main. Kotlin and Swift have separate UIs; this is an explicit port of the changes below.

| Main behavior | Android implementation |
| --- | --- |
| Latest Activity suggestions (#158) | Contact matches first, then mutual training partners by shared count, then same-gym members returned by the restricted gym_mates RPC. Compact scrolling tiles, profile links, Follow/Following, See all, per-account dismissal/Undo, and reappearance for new candidates. Cached contacts persist per account across sign-out and are removed on deletion; gym responses are account guarded. |
| Photo discussions and shared post audience (#161, #164) | Atomic optional photo caption, durable upload/reply drafts and receipts, Unicode scalar limit, expected-photo replacement guards, author/host moderation, paginated threads, and separate Friends/Everyone post audience. Session and published-post details show comments above photos. Authoritative hydration removes replaced photos and revoked threads from memory and the restart cache. All new writes require backend capability flags. |
| Monthly stamps introduction (#156, #163, #165) | Production Compose Activity announcement has priority over older announcements. Interactive example month; See my stamps routes to Stats → Activity. Stats separates Progress and Activity. |
| Your rhythm (#160) | Read-only chart; day editing, quick logging, technique actions and deletion remain outside the chart. |
| Goal video thumbnails (#157) | Native metadata thumbnails for local/imported and downloaded private goal videos, playback handoff and retryable private loading. Existing size preparation remains in place. |
| Home gym search (#167) | Shared setup/settings field uses optional Android geocoder suggestions and known gym names, debounces queries and cancels stale results. Typed names remain valid when search is unavailable. |
| Caption editor | Taller multiline creation and editing fields. |
| Session-day reminders (#153) | session_today routes to training details. Worker rechecks cancellations/RSVP changes, uses a quiet Android channel and normal FCM priority; Android foreground delivery is silent. |
| Lock Screen widgets (#169) | Both native providers advertise eligible keyguard hosts; account content is always redacted there and taps use existing app destinations behind unlock. Home widgets show monthly counts, ongoing sessions and stale captions. iOS accessory families have no direct Android equivalent; actual eligible Lock Screen-host acceptance remains pending. |
| Branded iOS sign-in prompt (#166) | iOS browser-auth prompt only. Android continues to use native Google Credential Manager and the supplied Web client ID. |
| Session editing from training details | Creation and editing share native calendar, preset/custom times and guest search. Saved dates are revealed, one date stays selected, privacy and retained RSVPs are preserved, blank titles use Jiu-Jitsu training, and added times create independent sessions with durable partial-save retries. |
| Profile Activity stamp calendar (#152) | Published history on own/partner profiles, Monday-first monthly pages, owner monkey stamps, latest trained day selection, session tickets and the softened Silverback commentary. Private quick logs remain outside published history. |
| Free open mats (#155) | Static Coming soon map for every account. The earlier waitlist CTA and notification request are removed from Android. Existing backend consent records are preserved. |
| Onboarding introductions (#168) | Roll call completion, Skip and Back lead to widgets, then monthly stamps. Answers persist per account; See my stamps opens Stats → Activity. Interrupted setup retains unanswered announcements as a later-launch fallback. |
| Oversized goal video preparation (#144) | Private streamed import; 1080p/720p AVC/AAC attempts with a 45 MB target and 50 MB acceptance limit; aspect ratio/rotation, SDR tone mapping, explicit 30 fps frame dropping, full-duration checks and cancellation cleanup. Failed items stay inline while successful imports remain. Inputs above 2 GB require trimming. |
| Private one-tap logs and immediate Undo | Activity week card; optimistic changes survive stale refreshes; deletion waits for a pending create |
| Optional technique counts and trends | Account-local counters, editable usual techniques, this-week/last-week charts in Stats → Progress |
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
| What's-new timing and recovery (`#140`, `#141`) | Account-owned snapshot first; one sheet per launch; stamps before monkey/extras before widgets; unknown widget state shows nothing; extras recovery uses a v2 key |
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

## Current staging changes

Reused the already-deployed gym suggestions and initial photo-caption migrations after exact source MD5 reconciliation. Applied only `android_sync_session_photo_comments_and_audience` (remote `20261109002008`) and deployed notification-worker version 3 to `kwqqglnpoqresgqttkbr`. The full photo discussion/RLS/Storage regression passed live in a rollback transaction, with zero synthetic users or sessions remaining. Four affected SQL suites passed on isolated PostgreSQL 17; 28 notification worker tests passed. Security advisories were unchanged: zero errors, 11 warning findings and eight informational findings. Production was not modified. Exact mappings are in [the staging record](android-staging-deployment.json).

## Verification and testing

Current Android checks, runtime evidence, source revision, signing fingerprints, APK checksum and remaining device checks are recorded in [the verification report](android-sync-verification.md). App NO-SOURCE tasks are excluded from executed test totals. The PR stays a draft until full signed-in acceptance and applicable device-host checks are completed.

[Android emulator instructions](android-emulator-testing.md) cover installing the APK on a Mac and building the Android branch separately from an iOS checkout with local changes.

This pass preserves the a42637ed build's debug key. Google OAuth registration must match package `com.tienmai.matmonkey.staging.debug` and SHA-1 `86:EB:3F:E4:55:7A:C1:49:47:D0:63:CD:66:CC:82:95:6C:F0:69:E7`. A configured Web client ID does not prove device sign-in. Firebase, SMS discovery, policy URL configuration and website App Links retain their documented setup needs.

Goals, their media and technique details persist per account across sign-out; deletion removes them. Local iPhone notes do not automatically migrate. Future Swift changes require an Android port; this record identifies the synchronized revision.
