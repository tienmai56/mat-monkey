# Android sync verification

The native Android port covers iOS main **`a42637ed36a7359d7d71ee855d38dd7d730329a3`**, pinned at the start of this run. Android source commit: **`1d2df66dbff71f09624f1feb6ecf5eddef6006b5`**. [Draft PR #147](https://github.com/tienmai56/Calculated-Reps/pull/147).

This is the implemented cutoff. Main advanced by three commits during the work; those changes are listed separately below. Full real-account acceptance remains incomplete.

Workflow: [ios-to-android-sync](../.agents/skills/ios-to-android-sync/SKILL.md). See [the behavior mapping](android-main-parity.md) and [machine-readable verification](android-sync-validation.json).

## Implemented behavior

- Session details open the shared native editor: saved date reveal and single selection, preset/custom times, guest search, retained privacy/RSVPs, default title, and additional independent sessions. Frozen payloads, time zones, intent keys and saved progress preserve retries after partial saves or lost responses.
- Activity has a 90%-width snapping upcoming carousel with a next-card peek, stable session IDs, position dots and accessibility actions.
- Profile Activity uses a monthly stamp calendar on own/partner profiles, with session tickets and the softened calendar commentary. Private quick logs are excluded from published profile history.
- The open mats teaser uses an account-owned waitlist command, handles notification setup/denial, confirms the joining visit, then shows only the map after backgrounding. The current cutoff has no Undo control.
- First-time Roll call completion, Skip and Back continue to widget guidance and share the answered key with later introductions.
- Oversized goal videos use AVC/AAC preparation at 1080p then 720p, a 45 MiB target, a 50 MiB acceptance limit, explicit 30 fps frame dropping, aspect/rotation handling, SDR tone mapping, duration checks and cancellation cleanup. Successful imports survive failures in other selections. The removed Roll call invite explanation was already absent on Android.

## Automated checks

| Check | Result |
| --- | --- |
| Model JVM tests | 47 passed |
| Network JVM tests | 19 passed |
| Data JVM tests | 9 passed |
| Total JVM tests | **75 passed, zero failures** |
| App JVM tests | NO-SOURCE; excluded from the total |
| Shared notification-worker regression tests | 27 passed after resolving the upstream merge |
| API 29 instrumentation | **5 passed, zero failures/errors/skips** |
| Staging lint | Zero errors, **20 warnings** |
| Generated design tokens / whitespace | Passed |
| Staging APK assembly | Passed |
| Strict dependency verification | Passed; 28 added artifacts matched official Google/Maven Central downloads; existing checksum entries preserved |
| APK signature / 16 KB ZIP alignment | Passed |
| 64-bit ELF load alignment | Passed for both packaged 64-bit libraries |

Lint categories: `{"GradleDependency": 1, "HardcodedText": 3, "IconLauncherShape": 1, "ModifierParameter": 1, "ObsoleteSdkInt": 1, "UnusedAttribute": 1, "UseKtx": 12}`. These include modernization suggestions, existing widget strings, launcher/resource configuration and a newer Firebase dependency notice. The framework instrumentation test runner also emits three test-only Kotlin deprecation warnings. No lint errors are suppressed for this change.

Baseline checks ran with JDK 21, compile/target SDK 36, build-tools 35.0.0 and the pinned Gradle 8.13 distribution:

```sh
python3 scripts/gen-android-tokens.py --check
git diff --check
cd android
./gradlew --no-daemon :core:model:test :core:network:test :core:data:testDebugUnitTest \
  :app:testStagingDebugUnitTest :app:lintStagingDebug :app:assembleStagingDebug
./gradlew --no-daemon \
  -Pandroid.testInstrumentationRunnerArguments.class=com.tienmai.matmonkey.ParityRuntimeTests \
  :app:connectedStagingDebugAndroidTest
```

The final device run executed all five cases. Unchanged JVM suites were reused by later Gradle runs after passing in this session. App NO-SOURCE is not an executed test.

## Runtime evidence

Device: Android 10/API 29, x86_64 software emulation without KVM, 390×844 at density 160. The profile fixture also uses 1.3× text scale. The fixture activity is debug-only and non-exported; it supplies isolated data to the actual Compose components. Signed-in acceptance remains incomplete.

1. Saved dates outside the normal creation range are visible; tapping the selected date retains it, and picking a different day replaces it.
2. Profile month paging changes the selected memory and remains scrollable at large text scale.
3. A real touch drag advances the native upcoming pager and its announced position.
4. Waitlist confirmation changes to a map-only card for a later visit, with no duplicate join control.
5. A synthetic two-second 60 fps MP4 padded to 51 MiB is compressed below the upload limit, retains its full duration and contains approximately 60 output frames (30 fps). The source file remains unchanged.

![Profile calendar, large text](images/android-sync-a42637ed/profile-calendar-large-text.png)

![Upcoming carousel after a real swipe](images/android-sync-a42637ed/upcoming-after-swipe.png)

![Open mats on a later visit](images/android-sync-a42637ed/waitlist-later-visit.png)

Other screenshots: [saved-date selection](images/android-sync-a42637ed/editing-calendar.png), [previous month](images/android-sync-a42637ed/profile-calendar-previous-month.png), [first upcoming ticket](images/android-sync-a42637ed/upcoming-carousel.png), [joining confirmation](images/android-sync-a42637ed/waitlist-confirmation.png).

## APK and installation

File: `Mat-Monkey-staging-a42637ed.apk`. Package: `com.tienmai.matmonkey.staging.debug`, version 0.1.0 (1), minimum API 29, target API 36. The APK and complete logs/XML reports are delivered with this report in the chat artifact bundle.

- APK SHA-256: `49c10bea58996a5806a16491692ea5e752c45b0a329578f4f877fe21043e026c`
- Certificate SHA-1: `86:EB:3F:E4:55:7A:C1:49:47:D0:63:CD:66:CC:82:95:6C:F0:69:E7`
- Certificate SHA-256: `E8:20:E7:A7:63:D9:6C:BD:52:E2:DA:2F:86:5F:6C:1E:AE:0A:2C:31:EA:16:C6:3D:0D:DF:4B:E2:2D:2A:F6:0E`

The previous debug signing key was unavailable, so a new debug key was generated outside source control. An APK signed with an earlier certificate cannot be updated in place. Uninstalling clears local goals/notes; preserve anything needed before uninstalling. Register the new package/certificate SHA-1 in the Android OAuth configuration before testing Google login. The owner-supplied Web client ID is present in the APK; successful Google sign-in is not claimed.

The ignored staging config contains only the staging URL, publishable key and supplied Web client ID. Firebase app settings, SMS-provider behavior, hosted policy URLs and verified App Links still require setup/acceptance. Posting remains gated while policy URLs are absent. Production release checks were not run because release policy/signing configuration is incomplete; there was no Play publishing or PR merge.

## Staging

Only the existing staging project `kwqqglnpoqresgqttkbr` was changed. After explicit owner approval, `android_sync_open_mat_waitlist` was applied as remote version `20261108084926`, using `supabase/migrations/20261108120000_open_mat_waitlist.sql` (SHA-256 `20752be03fb2bad44b9c757282fc3508daa13aa0eef6d0464c072e196e552d77`). The migration patches the existing command handler while preserving its other operations.

The full local PostgreSQL 17 migration chain plus waitlist, session-editing, session-media and goal-note suites passed. Live waitlist checks covered profile requirements, repeated joins, leaving, invalid input and denial of direct client reads/writes; the transaction rolled back. Follow-up checks found zero synthetic users and zero synthetic waitlist rows. The deployed foreign key has ON DELETE CASCADE; a live profile-deletion scenario was not executed.

Security advisers were unchanged: zero errors, 11 warning findings and eight informational findings. Existing notices: [authenticated security-definer endpoints](https://supabase.com/docs/guides/database/database-linter?lint=0029_authenticated_security_definer_function_executable) and [RLS without client policies](https://supabase.com/docs/guides/database/database-linter?lint=0008_rls_enabled_no_policy). Production was not modified. Source hashes and the observed migration history are in [the staging record](android-staging-deployment.json).

## Platform differences and remaining acceptance

Android uses native widget setup, Compose calendar controls, a native pager and static map/stamp illustrations. iOS-specific illustration/stamp entrance animations are not reproduced. Android goal imports above 2 GiB require trimming before preparation. Account-local iPhone notes are not migrated automatically.

Real-account Google login, signed-in session/guest editing and onboarding, SMS/contacts, Android 13+ notification permission/delivery, and long/rotated/HDR clips on physical devices remain unverified. Recent Android API runtime coverage and iOS XCTest were unavailable in this Linux validation run. Local source, automated tests and component checks are complete for the pinned cutoff; full acceptance is pending, so the PR stays a draft.

## Later upstream changes outside this pass

Later iOS source through `e457071503790d3ffa1c99c80b5805490efdf51a` is merged into the PR to resolve CI/shared-worker conflicts. The Android source tree and delivered APK remain at the verified Android commit above. The shared worker merge preserves Android FCM retries/receipts and upstream iOS reminder eligibility/passive delivery; **27 mocked worker tests passed**. This worker source was not deployed in this run. The corresponding newer Android features remain pending.

The following commits landed after the pinned cutoff and are **not ported here**:

- [`02cfca5f`](https://github.com/tienmai56/Calculated-Reps/commit/02cfca5f1ddeec556b5a6f2dd17d91547801982b): session-day push reminders (#153).
- [`4817193d`](https://github.com/tienmai56/Calculated-Reps/commit/4817193d7ea407ddb81d6e6c7b9a0c25514eb77c): keep open mats in coming-soon state for everyone (#155). This changes the earlier teaser/waitlist presentation implemented at this cutoff.
- [`e4570715`](https://github.com/tienmai56/Calculated-Reps/commit/e457071503790d3ffa1c99c80b5805490efdf51a): one-time calendar-stamps introduction (#156).
