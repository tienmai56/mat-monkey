# Test Mat Monkey on an Android emulator

## Install the supplied APK on a Mac

1. Install the current stable Android Studio. Open **Tools → Device Manager** (or **More Actions → Virtual Device Manager** on the welcome screen).
2. Choose **Create device**, pick a Pixel phone, and download a **Google Play** system image for Android 16/API 36. Use ARM64 on Apple silicon or x86_64 on an Intel Mac. The app supports Android 10/API 29 and newer; a Google Play image is needed to test Google sign-in.
3. Finish creating the device and click its Play button. Wait for the Android home screen.
4. Drag `Mat-Monkey-staging-44249eaa.apk` onto the emulator. Open **Mat Monkey Staging** from its app list.

Alternatively, install from a terminal using your Android SDK's `adb`:

```sh
adb devices
adb install -r /path/to/Mat-Monkey-staging-44249eaa.apk
```

`-r` updates an installation signed with the same key and retains app data. This build reuses the signing certificate from the preceding a42637ed build. A signature-mismatch error means the installed APK uses another key; preserve any device-only goal notes before uninstalling it.

## What to exercise

- Complete the four setup steps: required details and SMS confirmation, Meet, Build and Reveal. Confirm only adult belts appear, Stripes does not, the phone/OTP fields use numeric keyboards, and the sticky CTA stays visible while typing. After **Complete my profile**, widget guidance leads to the stamp introduction; **See my stamps** opens **Stats → Activity**.
- On an existing staging account, the stamp announcement appears before older announcements, once per account. Browse a month and tap a stamp to open its session memories.
- On Activity, check suggestion reasons, Follow, Following, dismiss/Undo, and reappearance when a new person qualifies. Suggestions come from opted-in contact matches, mutual training partners, and the same home gym. Contacts require emulator contact records and permission; permission denial must remain usable.
- Confirm **Your rhythm** has no day editing or deletion controls, and free open mats always says **Coming soon**.
- Open a goal note and import a video: check its thumbnail and playback. Larger videos show preparation progress; failed imports leave successful attachments in place.
- With a host and an attending partner account, post a participant photo with an optional comment, reply, replace/remove, and moderate as author/host. Check author and comments above the photo. Interrupt a request and retry; the draft must remain and the server must not duplicate it.
- Change **Post audience** from Friends to Everyone. A third staging account can view the published memory and photos, but cannot read private session notes, draft photos, or invitations. Changing back removes that access.
- Long-press the Android home screen → Widgets → Mat Monkey to add Your rhythm and Next session. Check tap destinations and sign-out clearing. Lock Screen widgets need a device/OS with a compatible host; the API 29 test image does not provide one. Android Lock Screen entries deliberately redact account content and open the app through system unlock.

## Staging configuration limits

The supplied APK already includes the staging backend and the owner-provided Google Web client ID. Google sign-in still requires an Android OAuth client registered for package `com.tienmai.matmonkey.staging.debug` and signing SHA-1 `86:EB:3F:E4:55:7A:C1:49:47:D0:63:CD:66:CC:82:95:6C:F0:69:E7`. A Web client ID alone does not prove sign-in works.

The staging backend is separate from production: use staging profiles and synthetic training records. Production iOS records will not appear there. Live push delivery remains off until Firebase and worker credentials are configured. The owner-provided privacy URL is https://mymatmonkey.com/privacy. The terms/community-guidelines URL is still unset, so publishing memories remains gated until it is supplied and the build is updated. SMS discovery needs a working staging SMS provider.

## Build and debug the source

The Android implementation is on `codex/android-main-parity` in [draft PR #147](https://github.com/tienmai56/Calculated-Reps/pull/147). If your iOS checkout has local or untracked files blocking a pull, create a separate clone to test Android without disturbing it:

```sh
git clone --branch codex/android-main-parity --single-branch https://github.com/tienmai56/Calculated-Reps.git MatMonkey-Android
```

Open `MatMonkey-Android/android` in Android Studio. Use JDK 21, install SDK 36/build-tools 35.0.0, select **stagingDebug** in Build Variants, and choose the emulator as the Run target. Copy the existing ignored staging configuration and debug keystore if rebuilding for the same backend/OAuth registration; the repository includes `.example` config files but no secrets or signing keys. Android Studio's default debug key is different from the certificate above and needs its own OAuth registration.

Official Android guides: [virtual devices](https://developer.android.com/studio/run/managing-avds), [install an APK](https://developer.android.com/studio/run/emulator-install-add-files).
