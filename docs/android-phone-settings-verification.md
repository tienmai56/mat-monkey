# Android Find me by number — December 5, 2026

## Source and scope

iOS cutoff: `34df1237f63db76db91f2950e085973ce51687aa` (main fetched once for this task). Android implementation: `120865fcc4b79af042f37a63b2b24b4a7dfc91cb`, based on that same main revision. The checkout was advanced to this revision before integration, preserving the current Account layout and separate phone-discovery introduction.

The production reference is `ProfileScreen` → `FindMeByNumberSection` → `PhoneConfirmFlow` in `Prototypes/MatMind/Features/Friends/RollCallScreen.swift`. The Xcode production Sources phase includes this shared SwiftUI file. Switch measurements come from `MMSwitch` in `Forms.swift`; styling follows `DESIGN.md` and the generated Android design tokens.

## Behavior and visual mapping

| iOS behavior | Android correction |
| --- | --- |
| An unconfirmed member opens a separate two-step sheet when switching on | Replaced the inline Cancel/phone form inside Account with a dedicated confirmation sheet. The switch truthfully stays off until verification and server opt-in succeed. |
| Step 1: Add your number, Mobile number, regional-number hint, Send code and Cancel | Uses the same copy and action order, regional E.164 normalization, phone keyboard and telephone autofill metadata. Cancel leaves the saved setting unchanged. |
| Step 2: Check your texts, six-digit Code, Confirm my number, Use a different number | Uses the destination that received the code, six ASCII digits, numeric keyboard, SMS autofill metadata, inline errors and a reset to phone entry. |
| The plain settings row uses a 14-point title, info target, 52×32 switch and 44-point touch target | Matches these dimensions and hierarchy. The switch uses the coral on-track, warm off-track and white 26-point thumb from iOS, replacing Material's lavender treatment. |
| The helper explains private matching; confirmed members see Number ending … and Change | Matches the helper, mint check icon, masked hint, Change control, privacy sheet copy, white surfaces and rounded sheets. |
| Turning the setting off/on saves the server value; failures remain retryable | A single account-bound flow guards duplicate requests, disables submission/dismissal while saving, preserves the previous switch value on failure and publishes successful saves to shared state. An older settings load cannot overwrite a later save. Saves run in the ViewModel so closing Account or rotating the activity does not cancel them; reopening Account refreshes the server state after an interruption. |
| Successful confirmation enables discovery and closes the sheet | Auth confirmation precedes opt-in; refused/failed opt-in keeps the sheet open. Retry avoids reusing a consumed OTP, including checking Auth for a number already confirmed before an interruption. |

The first-run `PhoneDiscoveryIntroduction` remains on its existing route. No schema, migration, RPC contract, Auth configuration, Edge Function or staging deployment changed. No real member data or contacts were changed.

## Automated checks

Generated-token validation and `git diff --check` pass. The required Gradle baseline and instrumentation APK build pass:

```sh
./gradlew --no-daemon :core:model:test :core:network:test \
  :core:data:testDebugUnitTest :app:testStagingDebugUnitTest \
  :app:lintStagingDebug :app:assembleStagingDebug \
  :app:assembleStagingDebugAndroidTest
```

| Suite | Tests | Failures / errors / skips |
| --- | ---: | --- |
| Model | 131 | 0 / 0 / 0 |
| Network | 29 | 0 / 0 / 0 |
| Data | 18 | 0 / 0 / 0 |
| Total executed JVM tests | 178 | 0 / 0 / 0 |

The model suite includes 10 new regressions for confirmation, cancellation, wrong codes, failed sends/saves, retry after Auth success, changed destinations, duplicate submissions, malformed input and account changes during verification. The final rebuild reuses the unchanged JVM suites (`UP-TO-DATE`); app JVM is `NO-SOURCE`, not an executed test suite.

Final staging lint: **0 errors, 25 existing warnings**, with no finding in the new settings component. Remaining warning IDs are `UnusedAttribute` (1), `InflateParams` (1), `GradleDependency` (1), `ModifierParameter` (2), `ObsoleteSdkInt` (1), `IconLauncherShape` (1), `UseKtx` (15), and `HardcodedText` (3). Instrumentation compilation also reports existing deprecated framework-runner warnings.

## Android runtime

**5 focused device tests passed**, with zero failures/errors, using the framework `InstrumentationTestRunner` directly through ADB. Device: Android 10 / API 29, emulator 34.2.16 without KVM, 480×1040 pixels at 200 dpi (384×832 dp). The settings/privacy flow uses a real system font scale of 1.3×; the existing introduction also passes at 1.5×. Screenshots were opened and visually inspected. No app ANR or crash was found in the passing run.

- Complete confirmation: off → phone → invalid code → valid code → on, then off/on and Change → Cancel.
- Cancel, privacy, and Use a different number at 1.3× system text size.
- A failed discovery save keeps confirmation open and does not display a falsely enabled setting.
- Existing phone introduction: invalid input, wrong-code retry and completion.
- Existing introduction at 1.5× text: Maybe later without verification.

Earlier Gradle-connected attempts are **not** passing runtime results: the first installer saw API 1 and executed zero tests; a later run was blocked by an emulator System UI ANR. Stable Platform Tools 35.0.2, a smaller viewport and direct ADB execution removed the host/device contention. The first direct run passed the two existing tests but exposed three test-helper errors: parent/child editable semantics and sheet-dismissal readiness. Those helpers were corrected and the complete five-test selection was rerun successfully. The large-text settings test now changes Android's system font scale rather than relying on a local density override.

| Captured state | Screenshot |
| --- | --- |
| Saved off state | [Account, off](images/android-phone-settings/phone-discovery-settings-off.png) |
| Saved on state and confirmed-number row | [Account, on](images/android-phone-settings/phone-discovery-settings-on.png) |
| Phone confirmation sheet | [Add your number](images/android-phone-settings/phone-discovery-number-sheet.png) |
| Code entry and inline retry error | [Check your texts](images/android-phone-settings/phone-discovery-code-sheet.png) |
| Privacy at 1.3× text | [Privacy sheet](images/android-phone-settings/phone-discovery-privacy-large-text.png) |
| Phone entry at 1.3× text | [Large phone form](images/android-phone-settings/phone-discovery-number-large-text.png) |
| Failed save | [Retryable save error](images/android-phone-settings/phone-discovery-save-error.png) |

All runtime data is synthetic and the settings fixtures use the production Account modal and shared settings/confirmation components. The runtime selector fixes and report are in the subsequent verification commit on this branch; the production APK comes from the implementation commit above.

Live Google sign-in and delivery/confirmation of a real SMS have **not** been exercised in this run. Fixtures use isolated callbacks rather than a member's backend account. A physical-device staging acceptance check remains necessary. iOS visual comparison is against the pinned production source; no iOS simulator is available on this Linux host.

If the activity/process is recreated during verification, the transient sheet safely closes; reopening the setting starts entry again. Before confirming a submitted destination, Android checks Auth so an already accepted code need not be reused. Retaining the visible verification step through process recreation is not claimed.

## APK and signing

- APK: `android/app/build/outputs/apk/staging/debug/app-staging-debug.apk`.
- Package: `com.tienmai.matmonkey.staging.debug`, version `0.1.0` (1), minimum API 29, target API 36.
- Size: **63,205,941 bytes**.
- SHA-256: `c3075c5f21028b5d7e1d16a683a2aa01aea19ce2c92ec85a783d5c6a728c3c9c`.
- APK Signature Scheme v2 verifies. `zipalign -c -P 16 4` passes. Both packaged 64-bit `libandroidx.graphics.path.so` variants have 16 KB `PT_LOAD` alignment.
- Signing-certificate SHA-1: `AB:F9:0E:FB:D9:6F:97:29:DD:AB:3D:40:50:63:86:7E:AD:05:CC:2B`.
- Signing-certificate SHA-256: `ac8293be4875c18210c956a5449b0982f5a9d8c8264b781d4a5c0083baef6918`.

The previous debug signing key was unavailable, so this artifact uses a new local debug key retained outside the repository. It cannot update an existing install signed with another key. Use the original signing key for an in-place update; do not uninstall a member's app to bypass this because local data may be lost. Google OAuth must register this package and new SHA-1 before sign-in can be accepted for this artifact. No OAuth configuration was changed and no successful sign-in is claimed. Optimized production/release builds were not run for this client-only staging correction.

Raw local evidence is retained under `/workspace/android-tooling/`: `baseline-first.log`, `baseline.log`, `validation.json`, `apk-signature.txt`, `apk-alignment.txt`, and `artifact.json`, `runtime-direct.log`, `runtime-logcat.txt`, `runtime-crash.txt`, and `test-harness-build.log`. JVM XML and lint reports are in the corresponding Android module build directories. The structured verification summary is checked in alongside this report.
