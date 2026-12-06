# Android sync verification

## Training planner form

The comparison uses production SwiftUI on `501551cee2b4ff89392c305ce8ea205cab7955d4` and Android implementation `2bba2c3f402103501f0d16aacb2a0c4f132036ab`. All changes are client-side.

| Check | Result |
| --- | --- |
| Generated tokens and whitespace | Passed |
| JVM tests | 122 model, 30 network and 18 data tests passed. No failures, errors or skips. The app unit-test task reported NO-SOURCE. |
| Staging lint | Zero errors and 26 warnings |
| Staging debug artifacts | App APK and instrumentation APK assembled |
| Signing and alignment | APK Signature Scheme v2 verified. ZIP alignment passed at 16 KB. Every LOAD segment of the arm64-v8a and x86_64 libraries is aligned to 16 KB. |
| APK SHA-256 | `574096d4356d451ebae61c00bce9af1fd38969ba2aa7b727eebdebf0633ea578` |
| Debug certificate SHA-1 | `1283056e7a202620bcd6c6cfe42156404ee48e09` |
| Debug certificate SHA-256 | `f78538d13bef9fd0d0d2d0274544ca707c58e9e6b88f2d72b510e08d5912d50b` |

On a 720 × 1600 Android 11 (API 30) emulator, the real planner opened with an empty selection, a prefilled gym and no friends. Scrolling kept the centered header and disabled send action visible. The description surface measured `#FFFFFF` and the surrounding canvas measured `#FAF6EF`. Focusing the description showed a coral border, entered text occupied two lines, and selecting **Anyone with link** moved the selected tab and showed the link-sharing explanation. [Android capture](images/android-training-planner-fields.png)

The standalone fixture rendered successfully. On two automated runs the software emulator timed out dispatching input to the fixture, first on focus and then on scroll. The pixel values above come from the manually captured image. The manual keyboard run displayed two lines but did not reproduce the entire injected string, so the automated multiline round-trip remains unverified. The empty invitation state was exercised. Populated goal and friend lists and larger system font settings remain unverified on-device.

The previous signing key was unavailable in this checkout. The staging APK uses a new debug certificate. Installing an update over a differently signed build requires rebuilding with its original key. Google sign-in requires a matching OAuth certificate registration and was outside the planner fixture.

## December 5 — Unmerged memory redesign diagnosis and integration

The reported old composer matches `main` at `321409d4ee89af2b465b1bf2d2642209496b443b`: the old media invitation and caption input remained in `CompleteScreen`. The completed redesign was already in unmerged [PR #245](https://github.com/tienmai56/mat-monkey/pull/245), branch `android/share-memory-composer`, original head `49661ccbb9559a0dc0b906f34125d89a8240b223`. Updating an installation built from main could not include that unmerged layout.

Integrated the original PR with pinned main, then incorporated main `83afc4c1b5a939c2407269330b1152c3ebac8d48` after its Quick Log toggle and small training-action buttons landed during validation. Both versions of the parity ledger were retained. The new direct Past-card Share a memory action and the session-detail action both use the redesigned composer. The fixture now dates its completed session relative to the test run, preventing the 72-hour retention rule from hiding it; an added regression covers the direct card route and absence of the old media/caption copy.

Verified Android source: `d9f14c908673a1c39f554a2aa6ed03d1b35e02f4`.

- Generated tokens and whitespace checks pass. Actual JVM XML reports contain **168 passing tests**: 121 model, 29 network and 18 data; zero failures/errors/skips. The unchanged JVM checks remain UP-TO-DATE in the final integration build. App JVM tests are NO-SOURCE.
- Both staging app and instrumentation APKs assemble, including the new direct-card regression. The four existing instrumentation deprecation warnings remain. Staging lint passes with zero errors and 25 warnings (15 UseKtx, 3 HardcodedText, 2 ModifierParameter, and one each UnusedAttribute, InflateParams, GradleDependency, ObsoleteSdkInt and IconLauncherShape).
- Android CI passed for this exact source: [PR run](https://github.com/tienmai56/mat-monkey/actions/runs/47589573648/job/145892511404) and [branch run](https://github.com/tienmai56/mat-monkey/actions/runs/47589570569/job/145892593179). Database and Edge Function CI passed; iOS checks were still running at delivery.
- Staging app: `android/app/build/outputs/apk/staging/debug/app-staging-debug.apk`, **58,659,195 bytes**, SHA-256 `a9a567dbf76455d99d5f372c901966ba1d12be9a90acbb99e5685985725c0489`. Package `com.tienmai.matmonkey.staging.debug`.
- Instrumentation APK SHA-256: `22d628accede542cab62b4afdc1a5003b9be66222a84240950a62377b28d0f6f`.
- APK v2 signature and 16 KB ZIP alignment pass. Every packaged native library (arm64-v8a, armeabi-v7a, x86 and x86_64) has `0x4000` alignment on every ELF LOAD segment.
- This environment had no previous debug keystore. The diagnostic APK uses a new certificate: SHA-1 `ab429c66542bf2a83084ebdf34b1762a60957cd5`, SHA-256 `9f65c29a3d41f30a8fa51dfeccf8434874f46be04efd7bc2a9a8269747736832`. Rebuild with the original key for an in-place update to a differently signed existing debug install; do not uninstall to work around a signature mismatch without preserving local data. Google OAuth registration for this new key and real sign-in were not verified. The new key is retained outside source at `/workspace/android-tooling/debug.keystore`.
- Local evidence: `/workspace/android-tooling/memory-final-build.log`, `memory-signing.txt`, `memory-alignment.txt`, JVM XML reports and the app lint report. The earlier validation against main `321409d4` was interrupted after unit tests and app compilation so that the newer main revision could be integrated; it is not claimed as a completed baseline.

Runtime acceptance is incomplete for this integration. There is no KVM device; ADB fails with `Cannot mkdir '/home/agent/.android': Read-only file system`, including with an explicit additional write grant. Changing Android user-home settings did not resolve ADB's hard-coded directory. The earlier API 29 screenshot/test under **Past training memory composer** predates this integration. The updated instrumentation must still run from both Past-card and session-detail entry points. No new authenticated camera/upload/publish/audience-write checks, backend deployments or production writes were performed. The PR remains a draft under the repository sync skill's runtime-verification rule.

## Past training memory composer

Production iOS source `06d3b2365ea2764dd5667960341716175558aa26`. Android implementation `e40e2104817a5c328833e2e42893b4992372e0a1`.

- The instrumentation test ran on an Android 10/API 29 emulator at 392 × 820. It opened a completed training through Training → Past, selected Share a memory, checked the empty media actions and public caption, opened and dismissed the audience menu, entered a caption, and returned to the same session using Skip. The screenshot shows the empty composer before editing.
- Unit reports cover 111 model, 29 network, and 18 data tests with zero failures, errors or skips. App JVM tests had no sources. Staging lint reported zero errors and 25 warnings. Generated tokens and whitespace checks passed.
- Staging APK SHA-256 `0f710eb00c31b439eb19396434bb435f894ee8c66e21f07545fcda2c2919a60c`. APK v2 signing, 16 KB ZIP alignment, and both packaged 64-bit ELF libraries passed. Certificate SHA-256 `9e8ab06ea8215f902837eabeeee8d5a7f13396424f895cef6be52ef57749a6f4`, Certificate SHA-1 `ca538a8b2b3eddf77770f1acbef2f0c43b1efcc6`.
- Verification used an isolated completed-session fixture. Live camera capture, media upload, publishing, and server-side audience changes were untested. Android uses the existing publishing worker and its saved-gallery replacement behavior. No database or deployment changes were needed.

[Emulator screenshot](images/android-share-memory/share-a-memory.png)

## Your rhythm calendar verification

Production iOS reference `6d4ec1146d614dc23602223f3599e61b3ead03c9`. Android source `5b8df4fce8afdcf0f894ac81079b672bd2310f60`.

- The read-only chart regression passed on an Android 10/API 29 emulator at 392 × 820. With the chart date fixed to December 3, 2026, it verified the August 10 start date, August through November headings, weekday axis, trained/no-entry legend and 28 trained days. December starts midweek in this fixture. Future cells, spacing and month alignment were reviewed in the emulator capture.
- Generated tokens, whitespace, staging APK assembly and instrumentation APK assembly passed. The reports cover 111 model, 29 network and 18 data tests, all passing with zero skips. App JVM tests had no sources. Staging lint reported zero errors and 25 warnings.
- Staging APK SHA-256 `1b6c1e98c16312d84565fc39d32ee42f551d258c86c7f9504e533a7280dc3921`. APK v2 signing, 16 KB ZIP alignment and both packaged 64-bit ELF libraries passed. Certificate SHA-256 `9e8ab06ea8215f902837eabeeee8d5a7f13396424f895cef6be52ef57749a6f4`, Certificate SHA-1 `ca538a8b2b3eddf77770f1acbef2f0c43b1efcc6`.
- This display change uses the existing Android history model. Verification used synthetic training dates and the production Swift source. There was no backend change or deployment.

[Emulator screenshot](images/android-rhythm-annotations/your-rhythm.png)

## Monkey extras announcement retirement

- iOS/main cutoff: `2537d9a059537e03b89a0fdc32d5414b8afa87ed`.
- Android source: `1b4fd34bff619ef45ab1781e9d4b241d6c7667c8`; [PR #240](https://github.com/tienmai56/mat-monkey/pull/240).
- Production source audit: `MatMindRoot` instantiates `MMAppShell`; the production Xcode target includes `Prototypes/MatMind/App/AppShell.swift` and `AppModel.swift`. `shouldAnnounceExtras` still gates on absent accessories and a per-account v2 dismissal flag, with no expiry. Android deliberately retires this promotion per the owner's instruction. This is source inspection, not verification of an installed App Store binary.
- Removed Android scheduling, obsolete preference reads/writes and promotional presentation. The sheet rejects stale retired kinds. Existing preference entries need no migration. The permanent editor and accessory command payload remain available.
- Generated-token and whitespace checks passed. Full baseline and instrumentation APK build passed: 106 model + 29 network + 17 data = **152 passing JVM tests**, zero failures/errors/skips. App JVM: `NO-SOURCE`. Gradle: 18 executed and 152 up-to-date tasks.
- The updated regression covers missing/empty/default/chosen accessories, both legacy dismissal flags, widget eligibility and existing account/launch guards. Existing accessory validation tests still pass.
- Lint: zero errors, 24 existing warnings (15 UseKtx, 3 HardcodedText; one each UnusedAttribute, InflateParams, GradleDependency, ModifierParameter, ObsoleteSdkInt, IconLauncherShape). Four existing instrumentation deprecation warnings remain.
- No backend deployment, schema/API change, production data write or iOS source modification.

Artifact: `android/app/build/outputs/apk/staging/debug/app-staging-debug.apk`, **61,847,821 bytes**; package `com.tienmai.matmonkey.staging.debug`.

- APK SHA-256: `2feedcd295a3f241fc80a3278f75e2924fb872aed97fb89f18b475ef99a09ad7`.
- Signature verification and 16 KB ZIP alignment passed. Both arm64-v8a and x86_64 ELF libraries have all `PT_LOAD` alignments at 16,384 bytes.
- Preserved signing certificate SHA-1: `1c6856c931c66711f4df1fec3ce03ad41162a55e`; SHA-256: `a5f323f866ff53fa4d8a3d740ee21fb2af3302e91fcff345b66c70990665a587`.
- Local evidence: `/tmp/retire-extras-integrated-build.log`, `/tmp/retire-extras-integrated-signing.txt`, module XML results and `android/app/build/reports/lint-results-stagingDebug.xml`.
- Android CI passed: [branch](https://github.com/tienmai56/mat-monkey/actions/runs/47281783229/job/144868904402), [pull request](https://github.com/tienmai56/mat-monkey/actions/runs/47281792571/job/144868930120).

Integration: the monkey-editor redesign landed separately as [PR #241](https://github.com/tienmai56/mat-monkey/pull/241), main `f64045c37d6ccdfa8b54b50c69c3828d0b26e3b6`, during validation. This branch incorporates it, preserves the new editor and removes its obsolete extras-announcement navigation and answer write. The integrated baseline retained passing JVM results and rebuilt/linted both APKs.

CI exception: the iOS test job on the earlier implementation failed at `BackendSessionTests.testPastSessionAddsPartnersWithoutReloadingBetweenCommands` (session versus reflection route), with unowned-reference crashes. The [pinned main job](https://github.com/tienmai56/mat-monkey/actions/runs/47241960186/job/144735384224) has the same assertion and crashes, establishing that this failure predates the Android-only change. The iOS release archive passed; no iOS fix is claimed here.

Runtime: **2 targeted instrumentation tests passed** on Android 10/API 29 x86_64, 392×820 at density 160. The retirement fixture injects a stale `extras` announcement into the production sheet, confirms the editor remains visible without the promotion, selects a headband and saves its payload in memory. The existing editor regression covers profile entry, cancel, saved accessory restoration, adding/removing gear, mood/fur/haircut changes, save/reopen and clearing all accessories. These isolated fixtures do not bypass authentication or write to a server. The [retirement screenshot](images/android-extras-retirement/extras-editor-without-announcement.png) was inspected; the selected headband and fixed save action are visible, with no nudge overlay. Runtime log: `/tmp/retire-extras-integrated-runtime.log` (`OK (2 tests)`).

Earlier attempts encountered emulator system-service restarts, a sleeping screen/System UI dialog, and an unsuitable scroll locator in the now-replaced legacy-editor fixture. The final run uses the integrated tabbed editor and passes after the emulator recovered. Signed-in server persistence and a recent-API device were not exercised; account/network contracts are unchanged. Pull main, run the Android app, reopen Activity with a monkey that has no extras, and confirm the old promotion stays absent; Extras remain available through the monkey editor.

## Member monkey editor

The iOS source cutoff was `2537d9a059537e03b89a0fdc32d5414b8afa87ed`. The Android implementation and tested APK came from `b97671a12d1018bb9f9cdfeefc05a14f3919eb18`.

- Generated design tokens, whitespace checks, staging APK assembly and test APK assembly passed. All 152 JVM tests passed (106 model, 29 network, 17 data), with zero failures, errors or skips. App JVM tests had no sources. Staging lint reported zero errors and 24 warnings.
- Two targeted instrumentation tests passed on Android 10 (API 29) at 392 × 820. The member test opened the editor from the profile monkey, canceled a mood change, entered on Extras, checked the saved eyewear, added a headband, removed eyewear, changed the mood, fur and haircut, saved, reopened, and cleared all gear. The onboarding test reached the profile reveal through the shared builder. Mood and Extras screenshots were inspected with the fixed footer visible.
- The device fixture captured the existing command payload in memory. Signed-in server persistence and side-by-side iPhone rendering were not exercised. The change requires no database migration or deployment.
- Staging APK SHA-256 `059d7e862c2ce6f031d4c76784be00ce1b17b5d1d3aa62ba309cf3f883dee978`. APK v2 signing, 16 KB ZIP alignment and both packaged 64-bit ELF libraries passed. Certificate SHA-1 `ca538a8b2b3eddf77770f1acbef2f0c43b1efcc6`, SHA-256 `9e8ab06ea8215f902837eabeeee8d5a7f13396424f895cef6be52ef57749a6f4`.
## December 3 — iOS three-day parity audit

- Pinned production main: `2537d9a059537e03b89a0fdc32d5414b8afa87ed` at December 3, 2026 5:01 PM Pacific. Audit cutoff: November 30, 2026 5:01 PM Pacific. The ref was fetched and pinned once before implementation.
- Production source map: iOS `PrivateReflectionScreen` / `AppModel` / `Models` → Android `BadHabitScreens` / `BadHabits` / `MatMonkeyViewModel`; iOS `ProfileScreen.PatternStatsSection` → Android `BadHabitStatsSection`; iOS `QuickLogHabitSheet` and `QuickLogFollowUpRow` → Android `QuickLogHabitSheet` and `QuickLogWeek`; iOS `TrainingScreen` / `CompleteScreen` → Android `TrainingScreens` and the new reflection route.
- New behavior implemented: private post-training outcomes and atomic habit creation; chronological Progress history with untracked sessions and deletion; quick-log check-ins with matched-session reconciliation; attendance-first completion; optional private reflection and public share; **Save session without sharing** / **Skip sharing**; hidden empty completed focus/media; removal of technique charts from Progress.
- Already matched on Android main: quick-log date monkey stamps and widget refresh. No duplicate implementation was added.
- Backend: consumes `20261202185407_private_reflections.sql`, `20261202185908_index_private_reflection_foreign_keys.sql`, `20261203175310_delete_bad_habit.sql`, `20261203184309_add_bad_habit_from_stats.sql` and `20261203232839_quick_log_habit_check_ins.sql`, all already on pinned main. No backend deployment or live write was performed.

Verification:

- `python3 scripts/gen-android-tokens.py --check` and `git diff --check`: passed.
- JVM XML totals: model 111, network 29 and data 18 = **158 passed**, zero failures/errors/skips. App JVM: `NO-SOURCE`.
- Staging lint: zero errors, 25 warnings. App and instrumentation Kotlin compilation passed; the four legacy `InstrumentationTestCase` deprecation warnings remain.
- `:app:assembleStagingDebug` and `:app:assembleStagingDebugAndroidTest`: passed.
- Focused instrumentation coverage compiles for the exact iOS copy and outcome controls, chronological private pattern/detail/delete UI, and completed composer **Skip sharing** state. Execution is pending because ADB hard-codes `/home/agent/.android` and cannot create it on this managed read-only host; no device screenshots or runtime result are claimed.

Staging app artifact after integration with main `ae0d2c8f`: `android/app/build/outputs/apk/staging/debug/app-staging-debug.apk`, 62,835,101 bytes, application ID `com.tienmai.matmonkey.staging.debug`.

- App SHA-256: `62e1f68116e8e37309f89a602028cdbcaebc84bd538964d1e67c3f45b6bc3f7e`.
- Instrumentation APK SHA-256: `0d929641b467e9fd60eef1291e717c155a9ce71939696856e897f2835a807422`.
- APK Signature Scheme v2: passed. Debug signing certificate SHA-256: `a105680937ae8ab3c96a1bb399eb1f801cb5c40af0f74f576219f064cbe782a4`.
- 16 KB ZIP alignment: passed. `libandroidx.graphics.path.so` for arm64-v8a and x86_64 has `0x4000` alignment on every `PT_LOAD` segment.

Device acceptance: complete a hosted past session on staging and verify attendance appears before the optional private reflection; check both outcome toggles, add/duplicate/long habit names and offline retry; skip and publish the public memory separately. Repeat from a quick log and edit its check-in. In Stats, check empty/populated artwork, chronological untracked blocks, permanent deletion, normal/large text, TalkBack, reduced motion and process recreation. Confirm completed sessions with no focus/media omit those sections and sessions with content retain them.

## Phone discovery introduction parity

- iOS/main cutoff: `76c44d27c56bbb51bc22a0c2efe3807413770eb5`.
- Android source: `6f21755cde1151b475501f615e228dda2da74079`.
- Production mapping: `AppShell` → `PhoneDiscoveryPromptSheet` / `FindYourCrewArt` → Android `AnnouncementSheet` → `PhoneDiscoveryIntroduction` / `PhoneDiscoverySheet`. `PhoneDiscoveryPolicy` mirrors iOS `PhoneNumbers`; the network confirmation operation preserves account boundaries and resumes after partial success.
- Generated-token and whitespace checks passed. Full Gradle baseline plus `:app:assembleStagingDebugAndroidTest` passed. Actual XML totals: 106 model + 29 network + 17 data = **152 passed**, zero failures/errors/skips. App JVM tests: `NO-SOURCE`.
- Added five dialing/masking tests and three network regressions covering consumed-code retry, account mismatch, unsuccessful discovery enablement and sign-out during lookup.
- Lint: zero errors, 24 existing warnings (15 UseKtx, 3 HardcodedText; one each UnusedAttribute, InflateParams, GradleDependency, ModifierParameter, ObsoleteSdkInt, IconLauncherShape). Four existing instrumentation deprecation warnings remain.
- Staging app and instrumentation APKs assembled. No backend deployment or schema change.

Runtime: **2 targeted instrumentation tests passed** on Android 10/API 29 x86_64, software emulation, 392×820 at density 160. The tests exercise keyboard entry, an invalid number with its error visible above the keyboard/actions, the masked code screen, rejected-code retry, switching numbers, confirmation success, and postponement at a verified 1.5× system font scale. The debug-only fixtures reuse the production sheet with isolated SMS callbacks; they do not send texts or bypass production authentication. Normal introduction, code-error and enlarged-text screenshots were inspected. A real keyboard run exposed a clipped validation message; the field now requests scrolling to reveal the complete error.

Screenshots: [introduction](images/android-phone-discovery/phone-discovery-intro.png), [verification error](images/android-phone-discovery/phone-discovery-code-error.png), [1.5× text form](images/android-phone-discovery/phone-discovery-large-text.png).

Android GitHub CI passed for the verified implementation: [PR staging job](https://github.com/tienmai56/mat-monkey/actions/runs/47013510878/job/143937226526) and [branch staging job](https://github.com/tienmai56/mat-monkey/actions/runs/47013504413/job/143937249157). The workflow now explicitly installs `platform-tools`; setup previously failed requesting Google's retired `tools` package before any project checks ran.

Remaining device acceptance: real staging SMS delivery, country-menu selection, busy back/swipe dismissal, recreation and reduced-motion behavior. Recent-API coverage remains unavailable here: there is no `/dev/kvm`, and the software API 35 image did not finish startup. The API 29 image recovered from an initial system permission-controller timeout and completed the tests; this was a host/emulator startup issue.

Artifact: `android/app/build/outputs/apk/staging/debug/app-staging-debug.apk`, **61,835,145 bytes**, package `com.tienmai.matmonkey.staging.debug`.

- APK SHA-256: `4ece951e484ca41d5b97b0f4ddc009649c7436ad82bf4d549d9cd09c039d8a37`.
- APK signature verification and 16 KB ZIP alignment passed; arm64-v8a and x86_64 ELF `PT_LOAD` segments are all aligned to 16,384 bytes.
- Preserved signing certificate SHA-1: `1c6856c931c66711f4df1fec3ce03ad41162a55e`; SHA-256: `a5f323f866ff53fa4d8a3d740ee21fb2af3302e91fcff345b66c70990665a587`.
- Local evidence: `/tmp/phone-discovery-build.log`, `/tmp/phone-discovery-runtime-tests.log`, `/tmp/phone-discovery-signing.txt`; module XML test results and `android/app/build/reports/lint-results-stagingDebug.xml`.

## Session photo reminder

Source iOS/main: `d41c0e58e03543c441eca2ebe877f72083422005`. Upcoming and past session details now show the iOS photo-section heading, count and animated Silverback empty state; pending invitations remain excluded, and media mutation stays protected by existing time/attendance rules.

- Generated-token check and whitespace: passed.
- JVM: 101 model + 26 network + 17 data = **144 passed**, zero failures/errors/skips. App JVM: `NO-SOURCE`.
- Staging lint: zero errors, 24 existing warnings (15 UseKtx, 3 HardcodedText, and one each UnusedAttribute, InflateParams, GradleDependency, ModifierParameter, ObsoleteSdkInt, IconLauncherShape).
- Staging app and instrumentation APKs assembled; four existing instrumentation deprecation warnings.
- Runtime not executed: `/dev/kvm` absent; ADB fails with `Cannot mkdir '/home/agent/.android': Read-only file system`. Fixture covers large-text caption visibility, removal after first media and singular/plural counts. No device screenshot or animation validation is claimed.
- No backend deployment needed.

Artifact: `android/app/build/outputs/apk/staging/debug/app-staging-debug.apk`, 61,656,761 bytes, package `com.tienmai.matmonkey.staging.debug`.

- APK SHA-256: `ea278528e591cfabbaf2dea9051d53fcaa3b767fa6b07eb758e0872c87d672a4`.
- APK Signature Scheme v2 and 16 KB ZIP alignment passed.
- Existing signing certificate SHA-1: `1c6856c931c66711f4df1fec3ce03ad41162a55e`; SHA-256: `a5f323f866ff53fa4d8a3d740ee21fb2af3302e91fcff345b66c70990665a587`.

Device acceptance: open an upcoming hosted or joined session with no photos, confirm the reminder sits between focus and crew and photo upload remains disabled. Observe peek/flash/nod, repeat with animations disabled and large text, then verify the reminder disappears for organizer or participant media. Check pending invitations do not expose the section.

## December 2 — Upcoming session focus editor

Production iOS source `8c573b411fc80878c96a678d7173638e9b91ccf3` and Android source `e19dfe7a7066bd8614c87be5e8d767d7e19e0774`, including the shared sheet from main `8833918f`. The production Xcode target compiles `TrainingScreen.swift` and `TrainingFocusEditor.swift`. The Android organizer now opens the focus composer from the corresponding session-detail controls.

- The model regression checks the versioned command payload, stable focus IDs, goal links, nested details, trimming, removing the last focus, invalid rows, and preservation of the underlying session note.
- On API 29, the production Coming up ticket opened the session detail. Both focus actions opened the sheet, and the separate Edit session action opened the full editor. The save fixture exercised goal selection and cancellation, keyboard entry, an injected save failure, retry, and reopening the saved checklist. The integrated APK passed these tests at 320 × 640 after an emulator restart. An earlier build passed at 390 × 844. Live authenticated writes were outside the fixture. [Saved focus sheet](images/android-training-focus/upcoming-session-focus-sheet.png)
- Generated tokens and whitespace passed. The integrated Gradle build produced both staging APKs. All 142 JVM tests passed (99 model, 26 network, 17 data). The app JVM target has no test source. Lint reported zero errors and 23 warnings. Both packaged 64-bit native libraries passed the 16 KB ELF alignment check.
- The initial hosted Android job stopped at SDK setup. The integrated build, tests, lint and APK verification used the local Android SDK. [Hosted job](https://github.com/tienmai56/mat-monkey/actions/runs/46942511132/job/143680825054)
- Staging APK SHA-256 `125f2ae4c02520c88574ae74e09555212e31e30213e02c8d52aaff331cdd7e2f`, 61,465,514 bytes. Signature scheme v2 and 16 KB ZIP alignment passed. Signing certificate SHA-1 `ca538a8b2b3eddf77770f1acbef2f0c43b1efcc6` and SHA-256 `9e8ab06ea8215f902837eabeeee8d5a7f13396424f895cef6be52ef57749a6f4`.
- The app reuses the deployed `edit_session_focus` contract. This run did not deploy backend changes or write to a live member's session.

The subsequent integration with main `9bfcd424` preserved the tested focus composables, detail entry points and save path. Source `1a3a6018f7da479b922d4697132676ff3f0fe7f4` built both staging APKs and passed 144 JVM tests (101 model, 26 network, 17 data). Its staging APK is 61,484,429 bytes, SHA-256 `756df7eec1470ce8658cedde48d67cf598d99ef2d34afe55fe1b2990c99041dd`. The v2 signature, signing certificate and 16 KB ZIP and native alignment were reverified. All three focus instrumentation tests passed on the preceding integrated build, including the shared checklist options regression.

## December 2 — training time, editing and stamps

Source iOS/main cutoff `436601df57c7085eb7db54a1395c6d0478a406cf`. Android uses the iOS wheel-sheet interaction for custom time, removes additional-session creation from editing per the user's explicit instruction, and supplies personal stamp history from confirmed sessions and private quick logs.

- Generated-token and whitespace checks passed.
- Model 100, network 26 and data 17 tests passed: **143 total**, zero failures/errors/skips. Regression coverage includes selected-day/backdated logs, multiple logs per day, private-profile separation, malformed/future logs, undo-shaped removal, confirmed-session deduplication, legacy edit drafts and lost-response retries. App JVM has no source.
- Staging app and instrumentation APKs assembled. Lint: zero errors and 24 warnings (15 UseKtx, 3 HardcodedText, one each InflateParams, GradleDependency, IconLauncherShape, ModifierParameter, ObsoleteSdkInt, UnusedAttribute). Four legacy instrumentation-runner deprecation warnings remain.
- Runtime incomplete: ADB fails with `Cannot mkdir '/home/agent/.android': Read-only file system`; `/dev/kvm` is unavailable. The wheel and immediate-stamp fixtures compile, but no device result or visual comparison is claimed.
- No schema, server contract or backend deployment changed.

Artifact: `android/app/build/outputs/apk/staging/debug/app-staging-debug.apk`, **61,588,757 bytes**, package `com.tienmai.matmonkey.staging.debug`.

- SHA-256: `dc015e9f21dc4e0baf5db8dc6d9f516348d6db86cc697be8eb060fd4d6a70384`.
- APK Signature Scheme v2 and 16 KB ZIP alignment passed.
- Signing certificate SHA-1: `1c6856c931c66711f4df1fec3ce03ad41162a55e`; SHA-256: `a5f323f866ff53fa4d8a3d740ee21fb2af3302e91fcff345b66c70990665a587` (existing key retained).

Device acceptance:

1. Plan → Other: change hour/minute/AM-PM, close without saving, reopen, then **Use this time**; check normal and large text. For past logging today, confirm a future clock time clamps to now.
2. Edit a session: verify no **Add another time**, change its time and guests, save, then check the original ID and absence of extra sessions. Retry a failed edit and a restored legacy draft.
3. Quick-log today and a previous day; open Stats → Activity, verify each selected-day stamp and multiple-log count, tap the ticket to open the private technique log, undo a new log and verify the stamp/count updates. Confirm published training counts once and partner profiles expose no private logs.

## December 2 — Account sheet

Android source `f04b1e9c696f066a4adaf159a4d9f5b8511abaab`, including the follow-suggestions update from `e56b7550`. The production iOS reference was `216abd25`.

- Generated tokens and whitespace passed. Gradle assembled staging debug and the instrumentation APK. JVM results were 98 model, 26 network and 17 data tests, all passing. The app unit target has no source. Staging lint reported zero errors and 23 warnings.
- On Android 10/API 29, the two targeted instrumentation tests passed on the integrated APK. The isolated profile fixture opens the production Account sheet components, checks the visible fields and dismisses to Stats. The calendar integration test inserts, updates and removes a tagged event in a temporary local calendar and preserves an unrelated event. [Runtime screenshot](images/android-account/stats-account-sheet.png).
- Artifact `android/app/build/outputs/apk/staging/debug/app-staging-debug.apk`, SHA-256 `fab8a6762493150be5cb79dd106e2399388c43622516f26405ad6914c26b5e02`. Signature scheme v2 and 16 KB ZIP alignment passed. Certificate SHA-1 `CA:53:8A:8B:2B:3E:DD:F7:77:70:F1:AC:BE:F2:F0:C4:3B:1E:FC:C6`, SHA-256 `9E:8A:B0:6E:A8:21:5F:90:28:37:EA:BE:EE:E8:D5:A7:F1:33:96:42:4F:89:5C:EF:6B:E5:2E:F5:77:49:A6:F4`.
- The hosted Android job failed during SDK setup, before Gradle. The checks above ran with the local SDK. Signed-in profile writes, third-party calendar delivery, phone verification, push and account deletion require staging device acceptance. Backend deployments were unnecessary.

## Current run — pop-up audit at main `e56b755099ab1376995451f9523a41513c9d08ce`

Android's session-deletion dialog and every production pop-up call site were compared with the production SwiftUI confirmation, sheet and modal patterns. The default Material alert responsible for the reported lavender center card has been removed. Destructive confirmations now share one iOS-aligned bottom sheet; content sheets share one white 28 dp wrapper; compact informational modals share one white, shadowed 340 dp card. Network-backed destructive sheets remain present and non-dismissible while saving, close only after success and remain retryable after failure. After rebasing over Android main `8c573b411fc80878c96a678d7173638e9b91ccf3`, its new Account and number-privacy pop-ups were also moved onto the shared sheet.

This is an Android client-only UI and interaction correction. It changes no schema, migration, RPC/command, Storage policy, Auth setting or Edge Function.

| Check | Result |
| --- | --- |
| Generated tokens / whitespace | Passed |
| Production raw `AlertDialog` inventory | Zero remaining call sites |
| Model / network / data JVM | 98 / 26 / 17 passed; **141 total**, zero failures/errors/skips |
| App JVM | `NO-SOURCE`; excluded from executed counts |
| Staging Kotlin + Android runtime-test compilation | Passed; four existing legacy-runner deprecation warnings |
| Lint | Zero errors; 23 warnings (`UseKtx` 15, `HardcodedText` 3, and one each of `GradleDependency`, `IconLauncherShape`, `ModifierParameter`, `ObsoleteSdkInt`, `UnusedAttribute`) |
| Staging app + isolated UI-test APK | Assembled |
| APK signature / 16 KB ZIP alignment | Passed; APK Signature Scheme v2 |
| Runtime execution | Not run: `/dev/kvm` is unavailable and ADB cannot create `/home/agent/.android` on this managed read-only filesystem |

APK: `android/app/build/outputs/apk/staging/debug/app-staging-debug.apk`, 61,569,782 bytes.

- APK SHA-256: `193814d9afb299502c21b3c90284f82eecf3beff51318662f02c863536c3055a`
- Signing SHA-1: `1C:68:56:C9:31:C6:67:11:F4:DF:1F:EC:3C:E0:3A:D4:11:62:A5:5E`
- Signing SHA-256: `A5:F3:23:F8:66:FF:53:FA:4D:8A:3D:74:0E:E2:1F:B2:AF:33:02:E9:1F:CF:F3:45:B6:6C:70:99:06:65:A5:87`

Final device acceptance should compare the Training-list and session-detail delete sheets at normal and large text, retry after a forced command failure, series deletion's second destructive option, the centered open-mat review modal, and keyboard behavior in caption/report/account sheets.

## Current run — follow-suggestion regression at main `216abd25023c19910a444d44851e896f077819a5`

The production **Train with people you know** card is now independently renderable by the Android parity fixture, so the fixture and Activity use the same composable rather than parallel markup. The regression rejects the retired vertical-profile copy, verifies the current gym-based explanation and belt treatment, caps the overall card height, and locks compact suggestions to the iOS 148 dp rail width. The stale screenshot copy (`A familiar face makes a good training partner.` / `Trains at …`) is absent from both the active source and this clean APK.

This remains an Android client-only presentation correction. It changes no schema, migration, RPC/command, Storage policy, Auth setting or Edge Function. The supplied staging APK has application ID `com.tienmai.matmonkey.staging.debug` and installs beside the production `com.tienmai.matmonkey` app.

| Check | Result |
| --- | --- |
| Generated tokens / whitespace | Passed |
| Model / network / data JVM | 97 / 26 / 17 passed; **140 total**, zero failures/errors/skips |
| App JVM | `NO-SOURCE`; excluded from executed counts |
| Staging Kotlin + Android runtime-test compilation | Passed; three existing legacy-runner deprecation warnings |
| Lint | Zero errors; 24 warnings |
| Staging app + isolated UI-test APK | Assembled from a clean build |
| APK signature / 16 KB ZIP alignment | Passed; APK Signature Scheme v2 |
| Runtime execution | Not run: this host has no KVM, and its managed ADB home is read-only; the software-emulated API 35 guest did not reach a usable Activity service |

APK: `android/app/build/outputs/apk/staging/debug/app-staging-debug.apk`, 57,773,636 bytes.

- APK SHA-256: `13235cf75660c5390485f85c8f8bb645c443bc34d100470f3e3fffe366e43d18`
- Signing SHA-1: `1C:68:56:C9:31:C6:67:11:F4:DF:1F:EC:3C:E0:3A:D4:11:62:A5:5E`
- Signing SHA-256: `A5:F3:23:F8:66:FF:53:FA:4D:8A:3D:74:0E:E2:1F:B2:AF:33:02:E9:1F:CF:F3:45:B6:6C:70:99:06:65:A5:87`

Final device acceptance should launch **Mat Monkey Staging**, verify a one-person and multi-person horizontal rail at normal/large text, and confirm that the dismiss, Follow/Following, delayed removal, Undo and See all interactions still work.

## Current run — iOS/main baseline `a3e5f000830f1711ebe5eb38871d9204388ba8c4`

Android's **Add an open mat** and **Fix your open mat** flow now matches the production SwiftUI structure and behavior: a centered close header, home-gym/city prefill, venue-to-city resolution, the next Saturday default, weekly/one-off scheduling, iOS time presets, style tabs, the icon amenity grid, optional description, sticky review action, reviewer-feedback sheet, and sent confirmation. The shared form, tab, navigation and gym-search controls also expose the enabled state and accessibility labels required by the flow.

This is an Android client-only correction. It reuses the existing open-mat review command and payload. **No Supabase migration, RPC/command change, Edge Function deployment, storage-policy change or backend deployment is required.** A new Android build is required.

| Check | Result |
| --- | --- |
| Generated tokens / whitespace | Passed |
| Model / network / data JVM | 97 / 26 / 17 passed; **140 total**, zero failures/errors/skips |
| App JVM | `NO-SOURCE`; excluded from executed counts |
| Staging Kotlin + Android test fixture compilation | Passed; three existing legacy-runner deprecation warnings |
| Lint | Zero errors; 23 warnings (`UseKtx` 15, `HardcodedText` 3, and one each of `GradleDependency`, `IconLauncherShape`, `ModifierParameter`, `ObsoleteSdkInt`, `UnusedAttribute`) |
| Staging app + isolated UI-test APK | Assembled |
| APK signature / 16 KB ZIP alignment | Passed; APK Signature Scheme v2 |
| Runtime execution | Not run: no Android device is attached to this workspace |

APK: `android/app/build/outputs/apk/staging/debug/app-staging-debug.apk`, 61,294,882 bytes.

- APK SHA-256: `c40168d17ba84239d205d46fbc87591ad46ab4afd95c0917e6ed46e7d0a78bb8`
- Signing SHA-1: `CA:53:8A:8B:2B:3E:DD:F7:77:70:F1:AC:BE:F2:F0:C4:3B:1E:FC:C6`
- Signing SHA-256: `9E:8A:B0:6E:A8:21:5F:90:28:37:EA:BE:EE:E8:D5:A7:F1:33:96:42:4F:89:5C:EF:6B:E5:2E:F5:77:49:A6:F4`

Final device acceptance should exercise both add and sent-back edit states on a signed-in Pixel, including venue suggestions/geocoding, weekly and one-off dates, custom time entry, reviewer feedback, submission confirmation, keyboard handling and large text.

## Current run — iOS/main baseline `6bc76c8ddc199513b9550b03b80b6e0dab956b35`

Android's Activity follow suggestions, session tickets, upcoming/past training creation and detail, completion handoff, and Add/Fix open-mat editor now follow the production SwiftUI structure and behavior. A created elapsed session goes directly to **Share the session**; future-only privacy controls stay out of that path. All session surfaces use the same perforated ticket and contextual action hierarchy, while follow suggestions remain a compact horizontal rail with the iOS dismiss/Undo and optimistic Follow behavior.

This is an Android client-only correction. It reuses the existing follow, session, media, invitation and open-mat review contracts. **No Supabase migration, RPC/command change, Edge Function deployment, storage-policy change or backend deployment is required.** A new Android build is required.

| Check | Result |
| --- | --- |
| Generated tokens / whitespace | Passed |
| Model / network / data JVM | 95 / 25 / 17 passed; **137 total**, zero failures/errors/skips |
| App JVM | `NO-SOURCE`; excluded from executed counts |
| Staging Kotlin + Android test fixture compilation | Passed; three existing legacy-runner deprecation warnings |
| Lint | Zero errors; 24 warnings (`UseKtx` 15, `HardcodedText` 3, and one each of `GradleDependency`, `IconLauncherShape`, `ModifierParameter`, `ObsoleteSdkInt`, `UnusedAttribute`) |
| Staging app + isolated UI-test APK | Assembled |
| APK signature / 16 KB ZIP alignment | Passed; APK Signature Scheme v2 |
| Runtime execution | Not run: no Android device is attached to this workspace |

APK: `android/app/build/outputs/apk/staging/debug/app-staging-debug.apk`, 61,216,594 bytes.

- APK SHA-256: `aceeb5cb49cd46be8b3e362279617af3ef4334a0298eef4739c4a4c3408d3e81`
- Signing SHA-1: `1C:68:56:C9:31:C6:67:11:F4:DF:1F:EC:3C:E0:3A:D4:11:62:A5:5E`
- Signing SHA-256: `A5:F3:23:F8:66:FF:53:FA:4D:8A:3D:74:0E:E2:1F:B2:AF:33:02:E9:1F:CF:F3:45:B6:6C:70:99:06:65:A5:87`

Final device acceptance should compare Activity suggestions with one and several candidates, upcoming and elapsed ticket/detail states, past creation through completion, and weekly/one-off open-mat review at the target display and font scales.

## Current run — iOS/main baseline `7b2013011e140799d5214b82c45a1d6232c39a6d`

Android's dark month review, menu system, created-session detail, invitation response and **Share the session** workflow now follow the production SwiftUI hierarchy and behavior. All production popup menus route through one paper/ink component; session detail includes current metadata, focus, attendees, organizer controls, RSVP/decline-note behavior and completion actions; the memory composer retains session context and enforces the same media-or-real-words publication rule as iOS.

This is an Android client-only correction. It reuses the existing session, media, invitation and decline-note contracts. **No Supabase migration, RPC/command change, Edge Function deployment, storage-policy change or backend deployment is required.** A new Android build is required.

| Check | Result |
| --- | --- |
| Generated tokens / whitespace | Passed |
| Model / network / data JVM | 94 / 25 / 17 passed; **136 total**, zero failures/errors/skips |
| App JVM | `NO-SOURCE`; excluded from executed counts |
| Staging Kotlin + Android test fixture compilation | Passed; three existing legacy-runner deprecation warnings |
| Lint | Zero errors; 23 warnings (`UseKtx` 15, `HardcodedText` 3, and one each of `GradleDependency`, `IconLauncherShape`, `ModifierParameter`, `ObsoleteSdkInt`, `UnusedAttribute`) |
| Staging app + isolated UI-test APK | Assembled |
| APK signature / 16 KB ZIP alignment | Passed; APK Signature Scheme v2 |
| Runtime execution | Not run: no Android device is attached to this workspace |

APK: `android/app/build/outputs/apk/staging/debug/app-staging-debug.apk`, 57,511,492 bytes.

- APK SHA-256: `92973e2498501c2f02cc589b6caa42f5a7e4dbc86fb583bef735ef4a18e4e557`
- Signing SHA-1: `D7:32:C6:24:D7:0C:81:1F:BC:43:8D:7E:9E:EA:B3:B3:D1:67:0D:C4`
- Signing SHA-256: `BA:4E:3D:63:B3:B7:8B:84:41:03:18:47:9A:CA:F3:68:04:59:E8:F0:41:C2:58:7E:04:5F:DE:E1:66:2B:A5:67`

Final device acceptance should compare the dark month-review Back action, each migrated popup menu, a newly created upcoming and elapsed session, pending-invitation accept/decline states, organizer-only decline notes, and media/words-only complete-and-share states at the target display and font scales.

## Current run — iOS/main baseline `097be1078087fea5e835c9968f31e35ee590b632`

Android's **Plan a training** and **Add a goal / Goal detail** journeys now match the production SwiftUI interaction model rather than only sharing its data contract. Planning starts with no upcoming day selected, uses the iOS 10:00 AM / 6:00 PM defaults, preserves upcoming multi-selection while temporarily logging a past session, prevents future times when logging today, and uses the compact calendar, repeat sheet, ranked invite rail, place suggestions, join-mode tabs, destructive-focus confirmation, and sticky context-aware action. Repeat edits are staged until **Done**.

Goals now open from full-card targets, add in the large rounded sheet, edit on a dedicated detail route, protect unsaved changes, normalize reference links, confirm destructive note/part removal, keep imported media private and durable, and expose planning/sharing/deletion from the goal menu. Planning from a goal records a local private session-to-goal association so cards and detail can show the next relevant session. The local goal store remains backward compatible with the previous list-only JSON.

This is an Android client-only change. It reuses the existing session, sharing, media, and snapshot contracts. **No Supabase migration, RPC/command change, Edge Function deployment, storage-policy change, or backend deployment is required.** A new Android build is required.

| Check | Result |
| --- | --- |
| Generated tokens / whitespace | Passed |
| Model / network / data JVM | 93 / 25 / 17 passed; **135 total**, zero failures/errors/skips |
| App JVM | `NO-SOURCE`; excluded from executed counts |
| Staging Kotlin + debug fixture compilation | Passed |
| Lint | Zero errors; 25 warnings (`UseKtx` 16, `HardcodedText` 3, and one each of `GradleDependency`, `IconLauncherShape`, `ModifierParameter`, `ObsoleteSdkInt`, `UnusedAttribute`) |
| Staging APK | Assembled |
| APK signature / 16 KB ZIP alignment | Passed; APK Signature Scheme v2 |
| Runtime execution | Not run: the managed Linux host could not create ADB's user directory and no usable Android runtime was available |

APK: `android/app/build/outputs/apk/staging/debug/app-staging-debug.apk`, 57,347,652 bytes.

- APK SHA-256: `41f76ca25aa526966f8acad85f09319e8634ae728986c2fa220beb8326a49914`
- Signing SHA-1: `8E:1D:4C:B1:C5:4F:92:9D:FF:22:E4:3C:C7:27:47:8E:41:E8:30:8B`
- Signing SHA-256: `25:67:74:53:2C:2C:74:59:22:0B:4D:63:08:41:2E:F3:FE:FA:14:D1:88:E0:E0:BE:86:97:84:E1:E2:14:5D:C3`

Final device acceptance should cover past-today time clamping, upcoming multi-date restoration, repeat-sheet cancellation, invite search/ranking, goal media save/discard, unsaved-goal back handling, and planning from a goal at the target display and font scales.

## Current run — iOS main `8e7223287c5b553671d4b877754749bcb08efb96`

Android's Activity open mats, Friends/Search/Add Friends, Plan a Training focus composer and Add/Edit Goal flow now follow the production SwiftUI structure and shared design system. The obsolete combined partner screen and visible training **Break it down…** field are no longer wired. No backend or deployment change was required.

| Check | Result |
| --- | --- |
| Generated tokens / whitespace | Passed |
| Model / network / data JVM | 87 / 23 / 15 passed; **125 total**, zero failures/errors/skips |
| App JVM | `NO-SOURCE`; excluded from executed counts |
| Staging Kotlin + Android test fixture compilation | Passed; three existing legacy-runner deprecation warnings |
| Lint | Zero errors; 29 warnings |
| Staging app + isolated UI-test APK | Assembled |
| APK signature / 16 KB ZIP alignment | Passed; APK Signature Scheme v2 |
| Runtime execution | Not run: no Android device is attached to this workspace |

APK: `android/app/build/outputs/apk/staging/debug/app-staging-debug.apk`, 61,794,711 bytes.

- APK SHA-256: `60d2af6d22d6a15656192d1e96abfe92462a2704e85daf7f4dbdad63b1d97a8c`
- Signing SHA-256: `83:6C:B6:38:82:8A:C3:97:DD:81:EE:7F:2F:3B:77:C2:07:3F:D1:CF:E6:1F:5D:9D:9B:33:62:C1:6B:63:48:E7`

The open-mat empty state and focus composer have isolated runtime fixtures. Compilation is not device visual evidence; final acceptance still requires the signed-in Pixel flow at the target display/font scale.

## Current run — iOS main `858c7a098b818c84dd516e11f388c49ae45663ac`

The current `android-main-parity-work` working tree replaces Android's stale welcome/profile-setup UI with the production iOS welcome and four-step Details → Meet → Build → Reveal behavior. The prior **Meet your crew** production route and its duplicate setup code were removed. Google Credential Manager remains the native Android authentication provider; Apple's native authorization control is iOS-only. This UI correction required no Supabase migration or Edge Function deployment.

| Check | Result |
| --- | --- |
| Generated tokens / whitespace | Passed |
| Model / network / data JVM | 87 / 23 / 15 passed; **125 total**, zero failures/errors/skips |
| App JVM | `NO-SOURCE`; excluded from executed counts |
| Staging Kotlin + Android test fixture compilation | Passed; three existing legacy-runner deprecation warnings |
| Lint | Zero errors; 24 warnings (`GradleDependency` 1, `HardcodedText` 3, `IconLauncherShape` 1, `ModifierParameter` 1, `ObsoleteSdkInt` 1, `UnusedAttribute` 1, `UseKtx` 16) |
| Staging APK / signature / 16 KB ZIP alignment | Passed |
| Runtime execution | Not run: no emulator executable, system image, or attached Android device was available |

APK: `android/app/build/outputs/apk/staging/debug/app-staging-debug.apk`, 49,207,293 bytes.

- APK SHA-256: `2a5b96944d4af299a8963415b8c6030c324850c21cdde1e0583f347ed87bc565`
- Signing SHA-1: `FE:D0:E4:5E:61:74:EB:4A:19:5E:60:FF:75:2B:67:AA:09:7B:27:8D`
- Signing SHA-256: `83:6C:B6:38:82:8A:C3:97:DD:81:EE:7F:2F:3B:77:C2:07:3F:D1:CF:E6:1F:5D:9D:9B:33:62:C1:6B:63:48:E7`

This is an ephemeral host debug certificate and differs from the older artifact documented below. Install it only as a staging/debug build; Google OAuth must include package `com.tienmai.matmonkey.staging.debug` with this SHA-1 before device sign-in can succeed. Authenticated SMS, photo, keyboard, screen-size, large-text and process-recreation acceptance remain for a configured emulator/device. Debug fixtures are present for the welcome and each setup step, but compilation is not runtime evidence.

## Historical `44249eaa` verification

Android implements iOS/main through `44249eaafab7b8847f3b981e8f215a6b5d105e42`. Android source revision: `9f39ac1b039a9510ab6c42421a13dd0f5b04859a`. Draft [PR #147](https://github.com/tienmai56/Calculated-Reps/pull/147). No production deployment or merge was performed.

## Result

| Check | Final result |
| --- | --- |
| Model / network / data JVM | 57 / 21 / 11 passed; **89 total**, zero failures/errors |
| App JVM | NO-SOURCE; excluded |
| API 29 instrumentation | **11 passed**, zero failures/errors/skips |
| Notification worker | 28 mocked tests passed |
| Database | Four affected suites passed on isolated PostgreSQL 17; full photo-discussion suite passed on staging with rollback |
| Lint | Zero errors; 20 warnings |
| Tokens / whitespace | Passed |
| Staging APK / strict dependencies | Passed; no dependencies added in this pass |
| Signing / 16 KB ZIP / 64-bit ELF | Passed; previous debug key preserved |

Lint categories: `{"GradleDependency": 1, "HardcodedText": 3, "IconLauncherShape": 1, "ModifierParameter": 1, "ObsoleteSdkInt": 1, "UnusedAttribute": 1, "UseKtx": 12}`. No new lint suppressions were added. The legacy framework test runner emits three deprecation warnings. Unchanged JVM suites were reused after passing earlier in this run; XML reports were inspected rather than counting NO-SOURCE tasks.

The first validation exposed two unobserved StateFlow reads; these were fixed. Initial device runs exposed a hidden decorative-label assertion and a scoped-storage screenshot-path error; the final tests use visible semantics and an app-owned capture folder. An emulator OOM during concurrent lint was resolved by separating lint/build work from device tests and lowering memory/parallelism. Earlier failed logs remain in the artifact bundle; the counts above describe the final passing runs.

## Covered changes

- Activity contact/mutual/gym suggestions, ordering/deduplication, profile links, Follow/Unfollow, See all and persistent dismiss/Undo. Contact matches persist per account across sign-out and are deleted with the account.
- Session photo captions/discussions and Friends/Everyone post audience, capability gating, durable retry drafts/receipts, expected-photo guards, explicit draft discard/recovery, author/host moderation and comment pagination. Hydration removes replaced/revoked content from memory and the restart cache.
- Stamps-first announcements, widgets then stamps during onboarding, an interactive example month, and Stats → Activity navigation. The rhythm chart is read-only. Free open mats is Coming soon for everyone. The reverted Activity week-swiping change is excluded.
- Optional native home-gym autocomplete in setup/settings, taller caption editors and real goal-video thumbnails/playback.
- Session-day notification routing, cancellation/RSVP rechecks and a quiet Android reminder channel.
- Both widget providers advertise eligible keyguard hosts and retain account-bound destinations. Home widgets show monthly counts, ongoing sessions and stale captions.

iOS browser-auth branding has no direct change in Android's native Google Credential Manager flow. Android uses the OS geocoder plus known gym names; provider availability varies and typed names remain valid. WidgetKit accessory families do not exist on Android. Android Lock Screen entries deliberately redact account data and open the app through system unlock; real host acceptance remains pending.

## Runtime evidence

Android 10/API 29 x86_64, software emulation, 390×844 at density 160; affected layouts also tested at 1.3× font size. Non-exported debug fixtures exercise the production Compose components. They are isolated examples, and do not bypass authentication or represent full signed-in acceptance.

The final suite covers real Room sign-out/deletion/account isolation, saved-date selection, month paging/large text, a physical carousel swipe, static open mats, stamp routing/scrolling, Follow/Unfollow, read-only rhythm, author/comment/photo order, native video thumbnail decoding, and full-duration compression of a two-second 60 fps clip padded above 50 MiB. Compression keeps the source unchanged and produces approximately 60 frames below the upload limit.

![Stamp introduction](images/android-sync-44249eaa/stamp-introduction.png)

![Photo discussion order](images/android-sync-44249eaa/photo-discussion-order.png)

![Goal video thumbnail](images/android-sync-44249eaa/goal-video-thumbnail.png)

All 12 screenshots and raw XML/logs are included in the delivered bundle. Full signed-in upload/retry/audience UI flows, live permissions and a recent Lock Screen host still need acceptance on a configured device.

## APK

`Mat-Monkey-staging-44249eaa.apk`, 47,222,222 bytes. Package `com.tienmai.matmonkey.staging.debug`, version 0.1.0 (1), minimum API 29, target API 36.

- APK SHA-256: `42ec0a63524ea1bfea8010f54474b25b3d68e1e59ce81909a38aa26a09784434`
- Signing SHA-1: `86:EB:3F:E4:55:7A:C1:49:47:D0:63:CD:66:CC:82:95:6C:F0:69:E7`
- Signing SHA-256: `E8:20:E7:A7:63:D9:6C:BD:52:E2:DA:2F:86:5F:6C:1E:AE:0A:2C:31:EA:16:C6:3D:0D:DF:4B:E2:2D:2A:F6:0E`

The signing key matches the preceding a42637ed build. Register the package/certificate with Google OAuth; a configured Web client ID alone does not verify sign-in. Keep device-only goal notes before uninstalling an older APK with a different certificate.

The APK includes staging settings and the supplied Google Web client ID. Privacy is configured to the owner-provided `https://mymatmonkey.com/privacy`. The terms/community-guidelines URL is still missing, so new-account memory publishing remains gated. URL availability could not be checked because the workspace proxy blocks that website. Firebase push and verified App Links remain disabled; staging SMS delivery is not verified.

## Staging

Only the existing project `kwqqglnpoqresgqttkbr` was modified. Reused gym suggestions and initial photo captions after exact deployed/source MD5 checks. Applied `android_sync_session_photo_comments_and_audience` as `20261109002008`; source SHA-256 `29f12dd4e6acc10a62eab04fdad0f84e1b7bbfaf2b132e43d6ca1a2735ee5646`. Deployed notification-worker version 3 with the existing worker-secret authentication and verified its deployed source.

The full discussion suite checks draft/publication separation, strangers/friends/attendees, blocks, metadata/image/comment RLS, capability flags, Unicode limits, receipts, moderation, pagination and replacement/removal. All synthetic data rolled back; zero fixture users or sessions remained. Local suites: gym_mates, participant_photos, session_photo_comments, session_day_reminders. The disposable local database was removed.

Security advisors remained at zero errors, 11 warning findings and eight informational findings. Performance review found no finding for the new photo-comment table; existing init-plan recommendations remain. These are not claimed resolved. See [the staging record](android-staging-deployment.json) for hashes and [security-helper guidance](https://supabase.com/docs/guides/database/database-linter?lint=0029_authenticated_security_definer_function_executable).

## Reproduce and test on a Mac

Use [the emulator guide](android-emulator-testing.md): create a Google Play Pixel AVD in Android Studio, choose the matching Mac architecture, start it and drag the APK onto the emulator. The guide also shows a separate Android clone so local iOS changes remain intact.

```sh
python3 scripts/gen-android-tokens.py --check
git diff --check
cd android
./gradlew --no-daemon --max-workers=1 -Dorg.gradle.parallel=false \
  :core:model:test :core:network:test :core:data:testDebugUnitTest \
  :app:testStagingDebugUnitTest :app:lintStagingDebug :app:assembleStagingDebug
./gradlew --no-daemon --max-workers=1 -Dorg.gradle.parallel=false \
  -Dorg.gradle.jvmargs=-Xmx768m \
  -Pandroid.testInstrumentationRunnerArguments.class=com.tienmai.matmonkey.ParityRuntimeTests \
  :app:connectedStagingDebugAndroidTest
```

This workspace uses JDK 21, SDK 36, build-tools 35.0.0 and Gradle 8.13. Local signing/configuration and proxy/trust-store settings are intentionally excluded from source. Production/optimized release signing is not configured and was not built. Xcode/iOS device checks were not run on this Linux environment.

## December 5 — Find me by number settings

The Account control now follows the separate two-step iOS confirmation flow at `34df1237`, including switch styling, privacy, cancellation, confirmed-number display and safe retries. All 178 JVM tests and five focused API 29 device checks pass; staging lint has zero errors and 25 existing warnings. See [the dedicated verification report](android-phone-settings-verification.md) for screenshots, exact source revision, artifact/signing evidence and the remaining live SMS/OAuth acceptance checks.
