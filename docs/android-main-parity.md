# Android synchronization with main

## Plan a training form

The Android planner follows the production SwiftUI form at `501551cee2b4ff89392c305ce8ea205cab7955d4`. Location and Description use white rounded inputs on the paper canvas. Description has a three-line editing area, an inline placeholder, a coral focus border and a persistent accessibility label. The form uses a centered title, compact calendar, time and goal chips, a rounded focus checkbox, photo or initial invite tiles with streak badges, and a 56 dp sticky action. An empty friend list still shows the invitation hint. The client uses the existing session, goal and avatar data.

[Build and device verification](android-sync-verification.md#training-planner-form)

## December 5 — Find me by number settings

Compared production iOS at `34df1237f63db76db91f2950e085973ce51687aa`; Android implementation `120865fcc4b79af042f37a63b2b24b4a7dfc91cb`. Account now opens the same separate two-step number-confirmation sheet, uses the coral/warm 52×32 switch, privacy sheet, helper and confirmed-number row, and enables the switch only after verified server opt-in. Cancel, changing numbers, inline errors and retry after an accepted OTP preserve the correct state. ViewModel-owned saves survive closing Account or rotation; reopening refreshes server state and older loads cannot overwrite a successful save. No backend deployment or contract change.

Generated-token/whitespace checks, 178 JVM tests, staging lint (0 errors, 25 existing warnings), both APK builds, signature and 16 KB ZIP/native-library alignment pass. Five focused API 29 UI tests pass through direct ADB execution, including actual 1.3× settings and 1.5× introduction text. Live SMS and Google sign-in remain device acceptance checks; this artifact uses a new debug certificate because the previous key was unavailable. [Report, screenshots, signing and artifact details](android-phone-settings-verification.md).


## Share a memory from past training

At iOS main revision `06d3b236`, the completed-session composer in `CompleteScreen.swift` presents a centered title, a session summary, a striped optional media panel, a public caption, and a host-controlled audience menu. Android now uses the same layout in the composer reached from Training → Past. An empty memory offers Skip sharing. A caption or media enables sharing and moves Skip to the header. The selected-media view provides a preview, thumbnail selection, and removal of draft media.

[Verification and emulator screenshot](android-sync-verification.md#past-training-memory-composer)

December 5 integration: PR #245 was still unmerged when the reported old screen was traced to main. The redesign now incorporates main `83afc4c1`, preserving small Past-card actions and the Quick Log day toggle. Both sharing entry points target this composer; the direct-card regression and a relative-date fixture guard against the new retention rule. All 168 JVM tests, staging lint and both APK builds pass; current device verification is blocked by ADB’s read-only home directory. [Diagnosis, artifact and verification](android-sync-verification.md#december-5--unmerged-memory-redesign-diagnosis-and-integration).
## December 5 Quick Log day toggle

Implemented for both native clients and integrated with main `321409d4`, preserving yellow monkey stamps, confirmed-attendance history and private habit check-ins. Activity's current and older week dates now toggle a private tracked day instead of adding another session. Day count/removal badges are gone; accessibility describes tracked state and the matching action. Untracking clears historical duplicate quick logs on that date while preserving plans, attendance and posts. Per-day removal guards, pending-create ordering, optimistic rollback and deletion tombstones protect persistence. Existing create/delete contracts are reused; no backend change or deployment is needed.

The isolated Android runtime regression now covers track/untrack/retrack and Undo in current and older weeks. Generated-token and whitespace checks pass. Native verification is incomplete: this workspace has JDK 21 but no Android SDK/emulator or Xcode; Gradle cannot bootstrap because `services.gradle.org` fails DNS resolution, including with network access requested. No new APK, signature/hash or runtime result is claimed for this change.


## Your rhythm calendar annotations

Stats → Progress now uses the 17-week, Monday-first heatmap from the production iOS `TrainingRhythm` and `ProfileTrainingHeatmap` views at `6d4ec114`. The header shows the first Monday as a localized date. The first visible week and each change of month are labeled above their columns. A fixed weekday axis, compact cells, future-day outlines and a legend keep the chart readable. Quick-log availability controls the explanatory copy. The chart uses existing private training history and remains read-only.

[Android verification and emulator screenshot](android-sync-verification.md#your-rhythm-calendar-verification)

## Retire the monkey extras announcement

Source cutoff `2537d9a059537e03b89a0fdc32d5414b8afa87ed`; Android implementation `1b4fd34bff619ef45ab1781e9d4b241d6c7667c8`. The iOS parity audit traced `MatMindRoot` → production `MMAppShell` → `shouldAnnounceExtras` / `MonkeyExtrasSheet`. The Xcode production target includes these shared files. That source still schedules the promotion for a monkey with no accessories and has no release-expiry gate; this change intentionally retires the Android promotion under the owner's explicit instruction, rather than claiming that iOS already removed it.

Android no longer selects the extras announcement, reads or writes its obsolete dismissal preference, or renders its title/body/action. Stale or unknown announcement kinds cannot open a fallback sheet. Existing stored preference entries are harmless and do not need migration. Account isolation, stamps/monkey/widget ordering and phone discovery remain intact. Permanent Extras selection, rendering and the `set_monkey` payload are unchanged; no iOS or backend changes.

Validation: generated tokens and whitespace pass; the full Android baseline plus instrumentation APK build passes. Actual reports contain 152 passing JVM tests (106 model, 29 network, 17 data), zero failures/errors/skips; app JVM is `NO-SOURCE`. Lint has zero errors and 24 existing warnings. Signing, 16 KB ZIP alignment and both 64-bit native ELF alignments pass. Runtime evidence and artifact details are recorded in [verification](android-sync-verification.md).

The separate monkey-editor redesign from main `f64045c3` was integrated before delivery. Its tabbed editor, account navigation and save behavior are preserved; its old extras-announcement route and answer write are removed. The existing iOS CI failure is documented separately in the verification report.

Runtime: both the stale-announcement regression and the existing editor cancel/save/reopen regression passed on API 29. The screenshot confirms the new Extras editor remains usable without a promotional overlay.

## Edit my monkey

At iOS revision `2537d9a059537e03b89a0fdc32d5414b8afa87ed`, Account, Stats and the new-gear invitation use the illustrated builder in edit mode. Android previously opened a chip-based form or the profile editor. These entry points now use the shared onboarding builder with a centered title, cancel control, live face and name preview, four category tabs and a fixed **Save my monkey** button. The gear invitation initially opened Extras; that invitation is now retired as described above. Removing every accessory sends an empty extras value through the existing authenticated `set_monkey` command.

API 29 emulator checks covered editing a saved look, canceling, removing individual accessories, clearing all gear, saving and reopening. The existing four-step onboarding regression also passed. The runtime fixtures use local state for persistence. See [the verification report](android-sync-verification.md).
## December 3 — private bad-habit check-ins and optional session sharing

The iOS production audit is pinned to main `2537d9a059537e03b89a0fdc32d5414b8afa87ed`, with the three-day window from November 30 at 5:01 PM through December 3 at 5:01 PM Pacific. The new production behavior comes from `PrivateReflectionScreen`, `ProfileScreen`, `QuickLogSheet`, `ActivityScreen`, `TrainingScreen`, `CompleteScreen`, `AppModel` and `Models`, plus the five private-reflection and quick-log migrations already on main.

Android now records attendance before presenting the private **Bad habits** check-in and the optional public memory composer. The reflection screen, outcome tags, peek-a-boo artwork, add-habit editor and copy follow iOS. Completed sessions expose the owner-only reflection, omit empty focus and media sections, and offer **Skip sharing**; incomplete composer flows offer **Save session without sharing**. Past-session creation saves and completes the session before reflection. Host-only completion eligibility matches iOS.

Stats → Progress replaces the retired technique charts with the iOS chronological habit pattern, legend, untracked sessions, detail history and permanent deletion confirmation. Quick logs show the private follow-up, summary/edit state and full habit sheet, including atomic habit creation. Capability gates keep older snapshots safe. Android main already contained the new monkey date stamps and widget refresh, so those were verified rather than reimplemented.

This is an Android client implementation of backend contracts already present on the pinned main. It adds no migration, schema change, command change or backend deployment.

Validation: generated tokens and whitespace pass. Model, network and data JVM suites pass 111 / 29 / 18 tests (**158 total**) with zero failures, errors or skips; the app JVM target is `NO-SOURCE`. Lint reports zero errors and 25 warnings. The staging app and instrumentation APKs assemble, APK Signature Scheme v2 verifies, 16 KB ZIP alignment passes, and both packaged 64-bit native libraries have 16 KB `PT_LOAD` alignment. Three focused runtime tests cover the private reflection, chronological Progress history/deletion affordance and optional sharing exit; they compile into the instrumentation APK but could not execute because managed ADB insists on creating `/home/agent/.android` on this host's read-only filesystem.

Artifact after integration with main `ae0d2c8f`: `android/app/build/outputs/apk/staging/debug/app-staging-debug.apk`, 62,835,101 bytes, package `com.tienmai.matmonkey.staging.debug`, SHA-256 `62e1f68116e8e37309f89a602028cdbcaebc84bd538964d1e67c3f45b6bc3f7e`. See [verification](android-sync-verification.md) for the source map, test evidence and remaining device acceptance.

## Let your crew find you — phone discovery introduction

Source cutoff `76c44d27c56bbb51bc22a0c2efe3807413770eb5`; Android implementation `6f21755cde1151b475501f615e228dda2da74079`. Production `AppShell` presents `PhoneDiscoveryPromptSheet` from `Prototypes/MatMind/Features/Friends/RollCallScreen.swift`, which is included in the production Xcode target. Android had reused the Account discovery settings form inside the announcement, producing the switch, white card, international-number placeholder and outlined buttons shown in the report.

The announcement now presents a dedicated expanded paper sheet: the original Silverback with five animated crew bubbles, centered **One quick thing** / **Let your crew find you.** copy, a combined country picker and mobile-number field, privacy hint, fixed 56dp primary action and ghost secondary action. SMS entry switches to **Check your texts.**, a masked destination, focused six-digit code field and **Use a different number**. Country coverage, regional number normalization, spacing, typography, colors, radii and animation timing follow the iOS source. Disabled system animations show the final illustration immediately.

Errors stay inline and scroll into view above the keyboard and fixed actions; pending requests disable editing and dismissal. State is scoped to the account. Successful confirmation enables discovery and dismisses the one-time announcement. If SMS confirmation succeeds but enabling discovery fails, retry checks the confirmed number and avoids reusing the consumed code. Existing Account settings and backend contracts are retained; no backend deployment.

Validation: generated tokens and whitespace pass; 152 JVM tests pass (106 model, 29 network, 17 data), zero failures/errors/skips; app JVM is `NO-SOURCE`. Lint has zero errors and 24 existing warnings. Staging app and instrumentation APKs assemble; signing, 16 KB ZIP alignment and both 64-bit native ELF alignments pass. Both targeted runtime tests pass on Android 10/API 29 at 392×820: keyboard entry, visible input/verification errors, retry, changing numbers, success and postponement at 1.5× system text size. The introduction, code-error and enlarged-text screenshots were inspected. Android CI also passes; its setup now requests supported `platform-tools` instead of the retired `tools` package. Live SMS delivery and a recent-API device still need acceptance; the API 35 software image did not finish startup. See [verification](android-sync-verification.md) for the artifact, screenshots and remaining checks.

## December 2 — Add a goal from the Goals tab

At iOS source `6ca58f3fd14ce00738eae1484d40f7ad7ff3fe3a`, the production Goals tab presents `MatGoalEditorSheet` from both the empty state and **Working on**. Android previously embedded a navigation header in a sheet that could open halfway, and adding a part left keyboard focus behind.

Both Android entry points now open the expanded paper-colored sheet with a close control, focused goal name, scrollable parts and a pinned **Add goal** action. Adding a part focuses its objective and offers a numbered note. **Done** commits a pending valid reference link and keeps an invalid link editable. Empty parts can be removed immediately. Closing drops the draft, while saving a named goal returns to **Mine**. The existing account-local goal store and sharing contracts are reused.

On an Android 10 emulator at 392 × 820, the production tab and editor passed the empty-list, populated-list, keyboard focus, objective, numbered note, cancel and save scenarios with an isolated in-memory goal list. Staging lint reported zero errors and 24 warnings. Gradle retained passing results for 144 JVM tests. A subsequent iOS change at `aa99d675` moved habit patterns out of Goals and preserved the creation sheet and both entry points.

## Session photo reminder parity

Source cutoff `d41c0e58e03543c441eca2ebe877f72083422005`. Production SwiftUI's `SessionPhotoReminderArtwork` appears under **Photos & videos** whenever the session has no media, including before training starts; pending invitees do not see it. Android previously gated the whole photo section on the session being past and had no empty artwork.

Android now shows **Photos & videos**, **None yet** and **Post-roll photos land here.** between focus and the crew, using the existing Silverback asset in the 104×112 reminder scene with a camera-card peek, flash and nod loop. Disabled system animations use a still peeking pose. The placeholder disappears when either selected organizer media or a ready participant photo exists. The count uses those same displayed sources. Organizer editing stays gated until training starts; participant upload permissions remain attendance-gated. The iOS parity skill guided placement, copy, visibility and reduced-motion behavior.

Generated tokens and whitespace pass. The baseline passes with 144 JVM tests (101 model, 26 network, 17 data), no failures/errors/skips; app JVM is `NO-SOURCE`. Lint has zero errors and 24 existing warnings. Staging app and instrumentation APKs assemble; v2 signing and 16 KB ZIP alignment pass. The large-text empty-to-populated fixture compiled but was not run: this host lacks KVM and ADB cannot create `/home/agent/.android` on the read-only filesystem. On-device animation/layout acceptance remains pending. No backend changes.

## December 2 — Coming up → Add a focus

Production iOS at `8c573b411fc80878c96a678d7173638e9b91ccf3` opens a focus-only sheet from the session detail. Android previously sent both **Add a focus** and the pencil next to **What we're working on** to the full training editor.

Both controls now open a draft over the current session. Organizers can enter a focus, add descriptions or details, or select a local goal. **Save focus plan** submits the existing versioned focus command and returns to the checklist. Dismissing discards the draft. A failed save leaves the entries available for retry. The top **Edit session** action still opens the scheduling form.

## December 2 — training time, single-session editing and private stamps

Source cutoff: `436601df57c7085eb7db54a1395c6d0478a406cf`. The production Xcode target includes `Features/Create/CreateScreen.swift`, `Features/Training/TrainingScreen.swift` and `Features/Profile/ProfileScreen.swift` under `Prototypes/MatMind`.

- **Other time:** Android's system analog clock dialog is replaced by the shared white sheet with **Choose a time**, a native spinner/wheel and **Use this time**. Changes remain staged until confirmation; closing cancels them. Logging today caps the committed time at now. Planning, editing and open-mat forms share this control.
- **Edit training:** removed **Add another time**, extra calendars and explanatory copy. The saver only updates the original session and guests. Legacy drafts discard unsubmitted additional times while retaining original edit receipts, frozen payloads and already-created session IDs, so retries cannot create hidden extra sessions. This is the user's explicit Android product requirement: the pinned iOS source still contains the additional-time feature.
- **Stats → Activity:** Android previously supplied published memories only. Personal history now combines confirmed training with private quick logs, uses each log's `logged_on` civil day, counts separate same-day logs and decorates a confirmed session with its memory only once. Quick-log tickets open the existing technique logger; unshared training opens session details. Partner profiles and galleries retain their published-memory source.

The iOS parity skill guided source tracing, draft compatibility and private/public history separation. Generated tokens and whitespace pass; 143 JVM tests pass (100 model, 26 network, 17 data), with no failures/errors/skips. App JVM is `NO-SOURCE`. Lint has zero errors and 24 warnings, including an `InflateParams` warning for the parentless wheel hosted by Compose. App and instrumentation APKs assemble; v2 signing and 16 KB ZIP alignment pass. Runtime fixtures compiled but were not executed: no KVM, and ADB cannot create `/home/agent/.android` on this read-only host. No backend change is needed. See `android-sync-verification.md` for the artifact and device checklist.

## December 2 — Stats → Account

Source cutoff `216abd25023c19910a444d44851e896f077819a5`. The production iOS target compiles `Prototypes/MatMind/Features/Profile/ProfileScreen.swift`. The previous Android Stats update changed the header and tabs while its gear still navigated to the legacy Settings form.

The gear now presents a scrollable white Account sheet over Stats. From the same sheet members can build or edit their monkey, change their photo, edit their name and gym, save their username independently, see their private email, and choose belt and stripes. Closing saves changed profile fields. The sheet also exposes number discovery, admin review with the waiting count, calendar sync, local export, notifications, delete confirmation and sign-out. More settings holds the Android blocked list, configured policy links and diagnostic copy.

Android uses the native Calendar Provider and lets members select a writable device calendar, including a configured Google calendar. Sync follows future hosted or accepted sessions, preserves past entries, and updates or removes account-tagged events. Android push availability follows the build configuration. The signed-in photo, SMS, push and destructive account flows still require acceptance with a configured staging account.

![Android Account sheet on API 29 with isolated fixture data](images/android-account/stats-account-sheet.png)

## December 2 pop-up and destructive-confirmation parity

Android's production pop-ups were audited against SwiftUI and the Mat Monkey `Dialog` / `mmSheet` patterns at pinned main `e56b755099ab1376995451f9523a41513c9d08ce`. Raw Material alerts had been supplying the lavender surface, platform typography, oversized center frame and loose text actions visible in the reported session-deletion screenshot. The change was then rebased over Android main `8c573b411fc80878c96a678d7173638e9b91ccf3`; the newly landed Account and number-privacy presentations were included in the inventory. Production Android now has no raw `AlertDialog` call sites.

| iOS presentation or behavior | Android implementation |
| --- | --- |
| Destructive choices use a compact confirmation sheet with a clear safe choice | Session/memory/goal/focus deletion, repeat cancellation, block/unfollow, open-mat unpublishing and discard confirmations now share the white 28 dp sheet, 48% ink overlay, danger-tint pill and secondary safe action. Series deletion also offers **Stop all future repeats**. |
| Shared sheets are white with the display/body hierarchy, 28 dp top radius and one drag handle | Account, number privacy, add people, decline note, technique log, invite/repeat, goal editor/sharing, announcements, caption/report, account deletion, open-mat attendees/feedback and admin review now use the same sheet surface instead of individually colored Material sheets. |
| Centered modals are compact white cards, max 340 dp, with float shadow and close control | Global errors and open-mat review confirmation use the shared modal rather than Material's default alert chrome. |
| Joining an open mat updates the detail state inline | Android no longer adds a second **You're going** alert after the attendance action. |
| A destructive request cannot disappear before its result is known | Actions disable repeat taps and swipe dismissal while saving. Session detail/list and other network-backed confirmations close only after success; failures leave the confirmation available to retry. Completed session deletion returns only after success and reports **Session deleted**. |

Generated-token and whitespace checks pass. The Gradle baseline passes with **141 JVM tests** (98 model, 26 network, 17 data), zero failures/errors/skips; app JVM is `NO-SOURCE`. Staging lint has zero errors and 23 warnings. The staging app and isolated runtime-test APK assemble, and the app APK verifies with APK Signature Scheme v2 and 16 KB ZIP alignment. Its SHA-256 is `193814d9afb299502c21b3c90284f82eecf3beff51318662f02c863536c3055a`.

Deterministic large-text fixtures cover the session-delete confirmation and the centered review modal, including bottom anchoring, action order, modal width, edge clearance and dismissal. They compiled but could not execute on this host: `/dev/kvm` is unavailable and ADB cannot create its required `/home/agent/.android` directory on the managed read-only filesystem.

## December 2 follow-suggestion regression guard

The reported Android screenshot was compared with active main `216abd25023c19910a444d44851e896f077819a5`. Its vertically stretched profile layout and exact `A familiar face makes a good training partner.` / `Trains at …` copy are not present in active source or the clean staging APK. The production card has now been extracted as one independently renderable composable shared by Activity and a deterministic fixture. A runtime regression enforces the current gym-based copy, rejects the retired copy, bounds the card height and locks compact tiles to the iOS 148 dp width.

Generated-token and whitespace checks pass. The Gradle baseline passes with **140 JVM tests** (97 model, 26 network, 17 data), zero failures/errors/skips; app JVM remains `NO-SOURCE`. Staging lint has zero errors and 24 warnings, both app and runtime-test APKs assemble, and the staging APK verifies with APK Signature Scheme v2 and 16 KB ZIP alignment. Its SHA-256 is `13235cf75660c5390485f85c8f8bb645c443bc34d100470f3e3fffe366e43d18`. The compiled runtime regression could not execute on this host because KVM is unavailable, ADB's managed home is read-only, and the software-emulated API 35 guest did not reach a usable Activity service.

The test artifact is **Mat Monkey Staging** (`com.tienmai.matmonkey.staging.debug`). It coexists with production (`com.tienmai.matmonkey`), so testing the production launcher would continue to show an independently installed older binary.

## December 1 open-mat and training-session parity

The production SwiftUI Activity suggestions, `SessionTicket`, training composer/detail, completion composer and open-mat editor were audited against pinned main `6bc76c8ddc199513b9550b03b80b6e0dab956b35`. This is an Android client correction; it reuses the existing follow, session, media and open-mat review contracts and requires no schema, migration, RPC, Storage policy, Auth setting or Edge Function change.

| Current iOS behavior | Android implementation |
| --- | --- |
| **Train with people you know** is a compact sideways rail, not a vertically stretched profile card | Android now uses the 148 dp paper tiles, belt-ring avatars, source chips, inverse Follow state, timed Following removal, See all search tile, persistent dismiss and five-second Undo behavior. The contact, shared-partner and gym explanations use the same copy as iOS. |
| Upcoming and past sessions share the perforated ticket visual language | Activity, Training and session detail now use the colored date stub, month label, dashed tear line, punched notches, friend/self hue, avatar stack, host/status treatment and contextual **Complete & Share** action. |
| Creating an elapsed session continues into **Share the session** | Android routes a successfully created past session directly to the completion composer, removes the future-only join-mode control from past creation and retains focus, attendee, media/caption and audience context. Upcoming creation continues to session detail. |
| Session detail uses one contextual sticky action area | The retired generic card/outline-button presentation is replaced by the iOS hierarchy: large ticket, metadata, note/focus, past media, crew/RVSP rows, organizer controls and completion/share state. |
| Add/Fix open mat uses weekly/one-off tabs, weekday dots, current presets, compact amenities and review status | Android now follows the iOS editor hierarchy, resolves the gym city, validates in the sticky review footer, presents sent-back notes and uses the current review confirmation copy. |

Generated-token and whitespace checks pass. The full Gradle baseline passes with **137 JVM tests** (95 model, 25 network, 17 data), zero failures/errors/skips; app JVM remains `NO-SOURCE`. Staging lint has zero errors and 24 warnings. Both the staging app and isolated UI-test APK assemble, the app APK verifies with APK Signature Scheme v2 and 16 KB ZIP alignment, and its SHA-256 is `aceeb5cb49cd46be8b3e362279617af3ef4334a0298eef4739c4a4c3408d3e81`. No Android device is attached to this Cloud workspace, so signed-in visual and interaction acceptance remains a device check.

## December 1 training workflow and dark-surface parity

The production SwiftUI month review, training planner, session detail, invitation RSVP and **Share the session** composer were audited against pinned main `7b2013011e140799d5214b82c45a1d6232c39a6d`. This is an Android client correction; it consumes the decline-note snapshot contract already present on main and requires no schema, migration, RPC, Storage policy, Auth setting or Edge Function change.

| Current iOS behavior | Android implementation |
| --- | --- |
| Dark month-review pages keep secondary labels and outlined actions readable | The Silverback label and secondary Back action now take their foreground/border from the active story palette instead of a light-surface default. |
| Overflow and picker menus use the paper/ink hierarchy, compact rows and semantic destructive color | A shared white, non-tonal rounded menu now owns typography, spacing, icons, border and destructive treatment. Every production Android `DropdownMenu` call site—training focus, training cards, goals, profile country and open-mat day—uses it. |
| A created plan opens the full ticket, metadata, focus, media and attendee detail with contextual sticky actions | Android now mirrors the iOS detail hierarchy, organizer edit/share/delete actions, add-people and copy-link controls, RSVP states, completed state, destructive confirmation and private decline-note presentation. Pending private previews retain embedded organizer and attendee data without accepting the invitation. |
| Completing a session preserves the plan while composing a memory | Android now uses **Share the session**, session/focus context, the photo/video empty state and gallery, caption mentions, audience control, removable attendee chips, eligibility hint and sticky **Complete & Share** / **Share a memory** action. Media or real caption words are required; mention-only captions do not qualify. |
| Declining may include an organizer-only note | Android includes the 200-character optional note sheet and starter chips, omits the field when blank, decodes organizer-visible notes and labels their privacy. |

Generated-token and whitespace checks pass. The full Gradle baseline passes with **136 JVM tests** (94 model, 25 network, 17 data), zero failures/errors/skips; app JVM remains `NO-SOURCE`. Staging lint has zero errors and 23 warnings. Both the staging app and isolated UI-test APK assemble, the app APK verifies with APK Signature Scheme v2 and 16 KB ZIP alignment, and its SHA-256 is `92973e2498501c2f02cc589b6caa42f5a7e4dbc86fb583bef735ef4a18e4e557`. No Android device is attached to this Cloud workspace, so the final signed-in visual comparison remains a device acceptance check.

## November 27 Plan a training and Add a goal parity

The production SwiftUI planning and goal workflows were audited against pinned main `097be1078087fea5e835c9968f31e35ee590b632`. Android now requires an explicit upcoming day, uses the iOS 10:00 AM / 6:00 PM defaults, preserves upcoming multi-selection when switching through the past-log mode, clamps today's past time, and matches the compact calendar, repeat sheet, ranked invite rail/search, location suggestions, join-mode tabs, focus-removal confirmation, and sticky contextual action. Repeat changes are staged until **Done**.

Goals now add in the large rounded sheet, open from full-card targets into a dedicated detail route, protect unsaved changes, normalize reference links, confirm destructive note/part removal, and keep imported media private and durable. Planning from a goal stores a backward-compatible private local session-to-goal association so goal cards and detail can show the next relevant training. Sharing and deletion remain on the goal menu.

This is an Android-only client change. Existing session, sharing, snapshot, and media contracts are reused; no schema, migration, RPC/command, Storage policy, Auth setting, or Edge Function deployment is required. Generated-token and whitespace checks pass. The full Gradle baseline passes with **135 JVM tests** (93 model, 25 network, 17 data), zero failures/errors/skips; app JVM remains `NO-SOURCE`. Staging lint has zero errors and 25 warnings. The staging APK assembles, verifies with APK Signature Scheme v2 and 16 KB ZIP alignment, and has SHA-256 `41f76ca25aa526966f8acad85f09319e8634ae728986c2fa220beb8326a49914`. Runtime acceptance remains incomplete because this managed host could not provide a usable ADB/device environment.

## November 23 quick-log offline and retry correction

The Activity quick-log failure boundary was compared with production SwiftUI at Android base `d8f4e3021ce286dadeeae8c542851941d145dfdd`. iOS keeps the optimistic day entry while its idempotent save runs, does not force a full snapshot reload after each create/delete, and reports an actual save failure with the compact **Couldn't save training. Try again.** feedback. Android had been forcing a snapshot refresh after the command and promoting any transient refresh failure to the blocking **Couldn't finish that** dialog, even though cached Activity remained usable.

Android now retries an idempotent command twice with bounded backoff for network failures and transient 408/409/503/504 responses, preserving the exact idempotency payload. Quick-log create/delete and Stats log saves no longer depend on an immediate full refresh. Failed quick-log saves roll back only that optimistic entry and use compact feedback; failed background refreshes keep the saved snapshot and the existing **Showing saved training · Retry** banner without a modal. Technique drafts and counts remain account-scoped on device when their background sync fails, matching iOS's local-first behavior. A just-migrated technique cache cannot be replaced by the pre-migration snapshot.

The Mat Monkey staging project reported `ACTIVE_HEALTHY` during diagnosis; no schema, migration, RLS policy, Auth setting or Edge Function changed. Generated-token and whitespace checks pass. The full Gradle baseline passes with **130 JVM tests**, zero failures/errors; staging lint passes with zero errors and 29 warnings, and both app and runtime-test APKs assemble. The staging APK verifies with APK Signature Scheme v2 and 16 KB ZIP alignment; its SHA-256 is `1cb569588b6380ff52b7964b2b7a0e50301b0f1fa26d61dad1d309dfa890366c`. No device is attached to this workspace, so the final authenticated offline/online transition remains a Pixel device check.

## November 23 quick-log, technique, goal and calendar correction

The production SwiftUI quick-log week, `QuickLogSheet`, `MatGoalEditorSheet` and planning calendar were audited against pinned main `44c1934e3195c8ff06e1ab80c41ead56a3c570c9` and the Mat Monkey design-system specification. This is a client-only Android correction: no schema, RPC, Storage policy, Auth setting, migration or Edge Function changed.

| Current iOS behavior | Android implementation |
| --- | --- |
| Every Activity day tap creates another private log; removal is a separate badge action | Android keeps the 44 dp remove affordance away from the day target's center, so physical repeat taps create unique optimistic logs instead of being intercepted as removals. Same-day logs remain separate through refresh and Undo still walks them back one at a time. |
| Existing-log technique counts save on every −/+ tap | The sheet now uses the date-specific **What landed on {weekday}?** title, actual filled minus/plus controls, Edit-only removal with Undo, conditional add form, mint **Saved to Stats** feedback and an ink **Done** action. Count and list writes are immediate, account-guarded and serialized. Stats' **Log hits** keeps a draft until a positive count is saved. |
| Add/Edit Goal uses compact part cards and plain numbered note rows | Goal title input, Objective typography, collapse/menu controls, numbered entry dots, compact Link and Photo/video actions, attachment thumbnails, Add note/Done actions, confirmation copy and padded sticky footer now match SwiftUI. The always-visible oversized attachment count and Remove note text action are gone. |
| An unfinished plan refreshes its calendar when the civil day changes | Restored creation drafts now discard expired/out-of-range picks and rebase to tomorrow (or yesterday for past logs) before rendering. Midnight refresh removes newly invalid picks. Locked partial-save retries and edits keep their original dates. |

Pure regressions cover multiple optimistic logs on one date and stale draft rebasing. Debug/runtime coverage checks repeated Activity taps, non-overlapping day/remove centers, the technique sheet hierarchy, immediate counters and Edit-only removal. The full Gradle baseline passes with **127 JVM tests**, zero failures/errors; staging lint passes with zero errors and 29 warnings, and both app and runtime-test APKs assemble. The staging APK verifies with APK Signature Scheme v2 and 16 KB ZIP alignment; its SHA-256 is `3b8c808f3b9deae0ef83c165c7cbb4745c165485fee56d0ea03f579f55b50db5`. Final authenticated Pixel visual acceptance remains a device check because no emulator is attached to this workspace.

The viewport follow-up makes the technique logger skip Material's half-height detent and open fully expanded, while retaining its scroll container for short screens, large text and longer custom lists. The debug fixture now presents the real modal wrapper and asserts that **Done** is visible and within the window when the sheet opens. Generated-token and whitespace checks pass. A fresh Gradle compile and device run remain pending because this workspace has neither the Gradle distribution cached nor working DNS for `services.gradle.org`; the earlier baseline results above predate this follow-up.

## November 23 full-flow design parity correction

The production Activity open-mat section, Friends/Search/Add Friends flows, training composer and goal editor were audited against pinned iOS main `8e7223287c5b553671d4b877754749bcb08efb96` and the Mat Monkey design-system specification. This is a client-only Compose/navigation correction: no schema, RPC, Storage policy, Auth setting, migration or Edge Function changed.

| Current iOS behavior | Android implementation |
| --- | --- |
| Open mats uses compact schedule rows and a paper-map empty invitation | Activity now shows the matching date tile, time/style, recurring/one-off metadata, Going state, checked-add footer and map invitation. **See all** has a real board route. |
| Friends, People Search and Add Friends are separate flows | The retired all-in-one partners page is removed. Friends shows weekly streak groups; Search stays within the training circle unless an explicit valid username is entered; Add Friends has dedicated My code and Scan tabs with link fallback. |
| Plan a training uses the current repeat row and compact focus composer | Repeat is an unboxed design-system row. Focus uses one checklist card with borderless title/description, menu-based details and a compact **Add focus** action. The obsolete visible **Break it down…** field is absent from training. Invitation/privacy labels and submission copy follow iOS state. |
| Goal creation is a dedicated editor | Add/Edit Goal opens above the tab shell, uses current Goal and Objective hierarchy, plain inline note fields, part cards, **Add a part** treatment and sticky Add/Save action. **Break it down** remains only as the empty goal-parts prompt. |

Generated-token and whitespace checks pass. The full Gradle baseline passes with **125 JVM tests** (87 model, 23 network, 15 data), zero failures/errors/skips; app JVM remains `NO-SOURCE`. Staging-debug lint passes with zero errors and 29 warnings, and both the staging app and isolated UI-test APK assemble. The staging APK verifies with APK Signature Scheme v2 and 16 KB ZIP alignment; its SHA-256 is `60d2af6d22d6a15656192d1e96abfe92462a2704e85daf7f4dbdad63b1d97a8c`, signed by the local debug certificate SHA-256 `836cb638828ac397dd81ee7f2f3b77c2073fd1cfe61f5d9d9b3362c16b6348e7`.

Debug fixtures cover the open-mat empty state and training focus composer and reject retired focus copy. No device is attached to this workspace, so final authenticated Pixel visual acceptance remains a separate device check.

## November 22 cross-platform design-system parity audit

The production SwiftUI shell, `TrainingScreen`, `GoalsScreen`, `ProfileScreen`, `MMEmptyState`, `MMTabs` and `MMTabBar` were audited against pinned main `2606309a150b875002c7ae34d3fae958cc429f93`. This was a client-only presentation and navigation pass: no schema, RPC, Storage policy, Auth setting, migration or Edge Function changed.

| iOS production design | Android implementation |
| --- | --- |
| Paper-canvas Training empty states with an undated ticket and two supplied Silverbacks | Upcoming now uses **Summon your crew** and the exact primary/secondary actions; Past uses **Your past training** and opens the composer directly in past mode. The ticket, head-bump/tie loop, sun knot and disabled-animation still state are native Compose. The retired yellow **Make room for a roll** block is no longer wired. |
| Athletic-tape Goals invitation and technique index-card invitation | Goals uses the three falling/swaying tape strips with iOS copy. Empty technique stats use the shared peek-and-nod Silverback behind the ruled card; no fabricated chart or generic yellow card appears. |
| Custom segmented tabs, profile section tabs and 86 pt tab bar | Material `FilterChip`, `NavigationBar` and `NavigationBarItem` are removed from production Android. Shared ink/paper pills, icon-and-underline Profile tabs and the raised coral plan action now drive all primary navigation; choice chips across forms use the same design-system treatment. |
| Stats is the personal profile, with no header mark or white wrapper card | Stats hides the Silverback header mark, shows the settings-only header, belt-ring avatar, name/monkey, username, gym, belt strip, streak/session line and training-partner row directly on paper. Progress, Activity and Gallery use the current iOS icon tabs; the obsolete yellow friendship block and **Edit your profile** card treatment are gone. |
| Tab headers expose Search, Notifications and My code; elapsed hosted plans use the ink post-roll prompt | Activity, Training and Goals share 44 dp header actions and unread count treatment. Activity's eligible hosted plan now uses the 24 dp ink **How was …?** card with tilted camera tile and compact **Complete & share** action. |
| Generic empty/error content does not substitute a yellow friend-hue card | `MMEmpty` is now a neutral paper-canvas pattern. Sun tint remains only on deliberate status/warning surfaces, rather than serving as the app-wide empty-state container. |

Debug-only fixtures cover Training, Goals and Stats alongside the existing Activity fixture. Runtime regressions assert the current copy/actions and reject retired yellow-card copy. Generated-token and whitespace checks pass. The full Gradle baseline passes with **125 JVM tests** (87 model, 23 network, 15 data), zero failures/errors/skips; the app unit-test target remains `NO-SOURCE`. Staging-debug lint passes with zero errors and 29 warnings, and both the staging app and isolated UI-test APK assemble. The staging APK verifies with APK Signature Scheme v2 and 16 KB ZIP alignment; its SHA-256 is `6b10d9582b261bc8dba70137bc9b7f0eefac8a510010440f0b7cf8c5b727d9fd`, signed by the local debug certificate SHA-256 `836cb638828ac397dd81ee7f2f3b77c2073fd1cfe61f5d9d9b3362c16b6348e7`.

No emulator or device is attached to this workspace, and the bundled SDK has no system image, so the new fixtures could be compiled but not executed here. Final acceptance still requires running `ParityRuntimeTests` on the user's Pixel emulator/device and visually comparing the animation timing at normal and disabled animator scales.

## November 20 Activity empty-state parity correction

The production iOS `ActivityScreen` and shared `MMEmptyState(.memory)` were audited at pinned main `e888a7e3f2888aac57ac397932da08e8955ac550`. Android no longer renders the retired yellow **Your crew's story starts here** card when Activity has no memories. It now uses the same paper-canvas invitation, copy and actions as iOS: the supplied Silverback mark peeks from behind a tilted photo-memory frame, the camera flashes, the mark nods, and the sequence hides and repeats on an approximately five-second loop. The mark is moved as one original asset and is not redrawn or recolored. Android's disabled animator-duration setting holds the accessible still peeking pose, matching iOS Reduce Motion.

The empty-state gate now also matches the iOS feed rule: it appears only when completed posts, upcoming plans and open crew sessions are all absent, so it cannot sit below a valid session ticket. A debug-only fixture and device regression assert the new title, message and actions and reject the retired copy. This client-only correction changes no schema, RPC, Storage policy, Auth setting or Edge Function.

Generated-token and whitespace checks pass. The full Gradle baseline passes with **125 JVM tests** (87 model, 23 network, 15 data), zero failures/errors/skips; the app unit-test target remains `NO-SOURCE`. Staging-debug lint passes with zero errors and 29 warnings, and both the staging app and isolated UI-test APK assemble. No usable emulator is attached to this workspace, so the new motion fixture still needs the final Pixel device check. The staging APK verifies with APK Signature Scheme v2 and 16 KB ZIP alignment; its SHA-256 is `8ca77cf60b313994ad6a687fb995a00a18f7dc68159db9853d1f0073bc5ab85e`, signed by the local debug certificate SHA-256 `836cb638828ac397dd81ee7f2f3b77c2073fd1cfe61f5d9d9b3362c16b6348e7`.

## November 19 profile-setup parity correction

The current production `MatMindRoot.LiveProfileSetup`, shared `WelcomeScreen` and monkey screens were audited against Android before merging this correction. Android now keeps the newer Google Places integration while matching the iOS first-run structure, validation and presentation. No backend schema, RPC, Storage policy, Auth setting or Edge Function changed.

| iOS production behavior | Android mapping |
| --- | --- |
| Silverback welcome with tape confetti, the current promise and provider actions | Android now uses the same supplied mark, wordmark, friend-hue tape art, **Make plans. Meet on the mat.** copy and primary Google action. Google remains native Credential Manager; Apple's native authorization control is platform-only. |
| Four-step setup: Details → Meet → Build → Reveal | Compose has four separate production screens with matching progress, Back/Skip behavior, a random waiting monkey, fixed option previews, extras, the reveal card and **Complete my profile**. The retired **Meet your crew** layout is not wired. |
| Details gate and final-save timing | Name, home gym and adult belt are required before **Next**. Phone is temporarily optional on Android; an entered number must still be SMS-confirmed. Stripes are omitted and saved as zero; photo remains optional. Profile, discovery default and monkey save only from Reveal, preserving the retry boundary. |
| Details presentation and gym search | The circular dashed photo control, external 50 dp fields, country selector, inline verification states, adult belt tiles, typography, spacing and sticky CTA follow iOS. Home gym retains Android's Google Places autocomplete with geocoder fallback and Google attribution. |
| Accessibility and regression coverage | The flow exposes progress labels, 44 dp controls and semantic belt choices. Pure model tests cover E.164 bounds, longest-prefix restoration, optional-phone continuation and exact-number confirmation when entered; one stateful debug fixture exercises all four production steps without creating account data. |

The correction reuses the deployed profile, Auth phone and monkey contracts. Authenticated device verification remains separate from compilation; Google Credential Manager requires a Google-enabled emulator/device with an enrolled account.

Generated-token and whitespace checks pass. The integrated Gradle baseline passes with **125 JVM tests** (87 model, 23 network, 15 data), zero failures/errors/skips; the app unit-test target is `NO-SOURCE`. Staging-debug lint has zero errors and 24 existing warnings. Both the staging app and runtime fixture APK compile and assemble, but the fixture could not execute here without a device. The staging APK verifies with APK Signature Scheme v2 and passes 16 KB ZIP alignment; its SHA-256 is `2c5e0b7a2c065999d86e52035ea5f3265b93e25b8b6b63bf0ad1ffde685b1bba`. This workspace generated an ephemeral Android debug certificate with SHA-256 `3892279f1cf746435d7dcab83f7000b9e25fc1a9b4339bea2f243e3b7a0174bd`, so its fingerprint differs from prior preserved artifacts and Google OAuth registration may need updating before sign-in testing.

## November 16 follow-up (implemented and deployed to staging; production unchanged)

Android is now mapped through main `858c7a098b818c84dd516e11f388c49ae45663ac`, starting from the prior pinned source `5b6542e6619eed623dc36c649bbeaf9e00c3c0a5`.

| Main change after the prior cutoff | Android mapping |
| --- | --- |
| Goal-note deletion sheet (`38be29d4`) | Already equivalent: Android uses its native Material bottom sheet with destructive **Delete note** and **Keep note** actions, so no source change was needed. |
| A month in review (`5653b49e`, `5a24ae0a`) | Activity shows last month's entry during the first two local days. The native eight-card Compose story derives sessions, private logged days, partner, technique hits, session photos and new topics locally; it caches one account/month topic answer, falls back locally when the service is unavailable, handles the push deep link, and renders a 1080×1920 PNG for Android's share sheet. The matching authenticated Edge Function, push migration and SQL regression are included. |
| Quick-log removal locking (`39c52696`) | Removal is optimistic and serialized per day. Repeated taps on that day's 44 dp count target are disabled while its request is open, failure restores the log, and other Activity days remain usable without entering the global busy state. |
| Rhythm widgets show trained days (`858c7a09`) | The Android home/Lock Screen-compatible rhythm provider counts distinct quick-log dates in the current month and says **day(s) trained this month**. Multiple logs on one date count once; sessions still do not contribute. |

Staging project `kwqqglnpoqresgqttkbr` received the migration as remote `20261116184118_month_in_review` and `month-review-topic` version 1. The hosted rollback regression passed for local-time timing, deduplication, the December/January boundary, device-token filtering and notification privacy; all synthetic users and rows were absent afterward. The five-minute cron job is active with a succeeded run, app roles cannot invoke its queue function, and advisor categories match the pre-deployment baseline. Production was not modified during this deployment; its separate project already had `month_in_review` and an active function with the same deployed bundle hash. Generated topic names require `OPENROUTER_API_KEY`; the management connection used here cannot reveal whether that secret already exists, while the Android client retains its on-device fallback.

The Android model, network and data suites pass with **122 unit tests** (84 model, 23 network, 15 data), zero failures or skips. Staging-debug Kotlin compilation, lint and APK assembly also pass with no errors. The full isolated PostgreSQL regression chain passes, including the new Month Review timing, timezone, deduplication, year-boundary, device-token and notification-privacy checks.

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
| Home gym search (#167) | Shared setup/settings field uses Google Places autocomplete and known gym names, debounces queries and cancels stale results. It retains the Android geocoder as a no-key/service fallback, and typed names remain valid when search is unavailable. |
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
| Home-screen widgets | Native Your rhythm and Next session providers; account-bound taps, Log training, accepted/organized next plan; the Activity announcement previews Your rhythm, then progressively reveals three Android setup steps without changing account-scoped dismissal |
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
