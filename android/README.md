# Mat Monkey for Android

Completed past training cards omit the Completed tag and show independent small design-system **Post proof** / **View memory** and **Check in** / **Checked in** buttons in one row while publication or a bad-habit outcome is missing. Actions open the existing sharing or private habit flow directly. After 72 hours, cards with neither a memory nor your habit outcome leave Past while their underlying history and rhythm remain. Apply the history-preservation migration and install a new Android build. `TrainingMemoryTests` covers publication, independent habit check-ins, saved unpublished media, guest contributions, attendance, permissions and feed pagination.

Native Kotlin / Jetpack Compose client alongside the existing iOS app. Android 10+ (API 29), target/compile API 36, JDK 21. Staging builds load the checked-in public Supabase URL, publishable key, Google Web client ID and privacy URL from `config/staging.properties.example`. Hosted provider settings and Android OAuth registration still need device verification. The repository contains no service-role keys, sample users or fake network actions.

After sign-in, a neutral loading screen stays visible until the first account snapshot finishes loading. The reconnect screen appears only if that load fails, and the saved-training banner appears only when cached content exists. This client fix requires a new Android build. Verify on a slow connection with both an existing profile and a new account; a failed load should still offer Retry and Sign out.

## Run

Open this directory in Android Studio, select `stagingDebug`, and run on a device with Google Play services. Or:

```sh
cd android
./gradlew :app:assembleStagingDebug
adb install -r app/build/outputs/apk/staging/debug/app-staging-debug.apk
```

Package: `com.tienmai.matmonkey.staging.debug`. Production: `com.tienmai.matmonkey`. Staging release: `com.tienmai.matmonkey.staging`. Confirm the permanent production ID before uploading to Play.

The separate staging backend is `kwqqglnpoqresgqttkbr` in `us-east-1`. Its authenticated schema and Edge Functions are deployed. The website-only anonymous preview is omitted from staging. No production connection settings are bundled. Never put service-role keys or FCM service-account JSON into this project.

Profile **Follow** uses the same username-bound connection command as Search and suggestions, so a teammate found through their username, contacts or home gym can be followed without an existing mutual training connection. Unfollow keeps its confirmation and removes the connection for both people. This fix requires a new Android build; no backend migration is needed.

Modal sheets retain their state when saving temporarily blocks dismissal. This prevents the quick-log **Bad habits** sheet from replaying its opening animation when a check-in is saved. This fix requires a new Android build; no backend migration is needed.

## Configuration

`config/staging.properties.example` supplies safe public defaults so `stagingDebug` works from a clean checkout. To override a staging value locally, copy that file to the ignored `config/staging.properties` and edit the copy. `config/prod.properties` remains ignored and has no bundled defaults. Register Android OAuth clients for each package/signing-certificate SHA-1 and configure Supabase Google Auth with the same web client ID. Enable **Places API (New)** in Google Cloud and set `GOOGLE_PLACES_API_KEY` to an Android-restricted key for the matching package and signing-certificate SHA-1. Gym autocomplete uses Google Places when configured and falls back to Android's system geocoder when it is not. Credential Manager receives a hashed nonce; Supabase receives the original nonce. Cancellation returns to Welcome.

Push defaults off. After applying `android_push_providers`, deploying the new worker and setting its `FCM_SERVICE_ACCOUNT_JSON` secret, set `PUSH_ENABLED=true` and the four `FIREBASE_*` public app settings. Copy these from the matching Firebase Android application's `google-services.json` (application ID, API key, project ID, project number). These are client configuration, not service-account credentials. SDK auto-init and analytics collection default off. Configured builds request notification permission automatically after profile creation and register push when it is granted; people can silence Mat Monkey from Android's native notification settings. Foreground/background notifications carry the recipient ID and route to the corresponding training, partner, memory or shared goal.

App Links also default off until the website's Android association and the actual signing certificate are verified. The current sharing host is `mymatmonkey.com` (older `matmonkey.lovable.app` QR links remain accepted); the older implementation plan refers to a retired host. Existing `matmind://` links remain supported. Staging invitations use the custom scheme until a staging association is available.

## Structure

- `app`: Activity, navigation, feature screens, application graph, Credential Manager and gated Firebase integration.
- `core/model`: snapshot rows, focus tree/codec, invitation grammar, UTF-16 mentions, timezone-aware friendship streaks. Pure JVM.
- `core/network`: OkHttp REST client, verified Google credential acceptance, single-flight refresh, bounded retries, private Storage access and deletion.
- `core/data`: Keystore AES-GCM, account-scoped Room cache/drafts/retry receipts, persisted publish jobs, WorkManager, JPEG processing.
- `core/designsystem`: generated color/spacing/type tokens, bundled fonts/Lucide assets, Silverback logo, monkey renderer and Compose primitives.
- `../contract`: platform-neutral test vectors, also consumed by XCTest.

Manual dependency injection keeps worker and account lifetimes explicit. Feature packages remain in `app`, per the plan's initial module recommendation.

## Checks

```sh
python3 ../scripts/gen-android-tokens.py --check
./gradlew :core:model:test :core:network:test :core:data:testDebugUnitTest :app:testStagingDebugUnitTest :app:lintStagingDebug :app:assembleStagingDebug
```

Dependency versions, resolution lockfiles, verification metadata and the Gradle distribution checksum are checked in. Update them deliberately when changing dependencies. Room schema 1 is checked in; future schema changes require migrations.

## Release

Production releases require configured policy URLs, Google/Supabase settings and signing. Set `MM_UPLOAD_KEYSTORE_PATH`, `MM_UPLOAD_STORE_PASSWORD`, `MM_UPLOAD_KEY_ALIAS`, `MM_UPLOAD_KEY_PASSWORD` in the build environment, then:

```sh
./gradlew :app:bundleProdRelease -PversionCode=2
```

Keep the keystore in a password manager/CI secrets, outside source control. Use Play App Signing's SHA-1 for Google OAuth and SHA-256 for website associations. See [implementation status](../docs/android-implementation-status.md) and [device acceptance](../docs/android-beta-testers.md). This implementation has not passed staging/device acceptance or been uploaded to Play.

The November 10 rebuild uses a new debug signing certificate because the previous key was unavailable. For staging Google OAuth use package `com.tienmai.matmonkey.staging.debug` and SHA-1 `90:5C:BD:33:CB:86:22:77:F3:39:09:BC:65:DE:00:08:E8:4A:43:9B`. A differently signed debug APK cannot be updated in place. Preserve device-local goals and notes before considering an uninstall. The key is retained outside source in the persistent tooling directory; full fingerprints are in the follow-up report.

The latest audit compares the current iOS `LiveProfileSetup` with Android and replaces the outdated first-run form with the four-step Details → Meet → Build → Reveal flow; see [the parity ledger](../docs/android-main-parity.md) for the exact gaps, checks and remaining device acceptance. Local goals and techniques persist across sign-out. Native Android widgets are installed from the launcher’s widget picker.

The latest verification report records this run’s checks and later upstream commits: [Android sync verification](../docs/android-sync-verification.md). New goal videos above 50 MB are prepared at up to 1080p/720p and 30 fps; unreadable or still-oversized clips show an inline error. Input clips above 2 GB require trimming first.

For the isolated emulator acceptance suite, select its class explicitly. The legacy framework runner otherwise scans dependency classes in the entire APK before starting:

```sh
./gradlew :app:connectedStagingDebugAndroidTest -Pandroid.testInstrumentationRunnerArguments.class=com.tienmai.matmonkey.ParityRuntimeTests
```

The December 5 Find me by number correction matches the production iOS Account confirmation flow. See [phone settings verification](../docs/android-phone-settings-verification.md) for the APK hash, five passing device checks, screenshots, new debug-certificate fingerprints and installation/OAuth requirements.

The focused `ParityRuntimeTests#testSheetDoesNotReopenWhenSavingChangesDismissalGuard` regression checks that the rendered sheet stays in place across both saving transitions, blocks Back while saving, and allows dismissal afterward.
