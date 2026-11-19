# Android implementation status

The uploaded client is restored into `android/` and synchronized with main through `858c7a09`. See [main parity](android-main-parity.md) for the behavior mapping, verification and outstanding account/device setup.

Implemented: the current Silverback/tape welcome and four-step Details → Meet → Build → Reveal profile setup; Credential Manager Google sign-in; account-isolated caches/drafts/idempotency; future and past planning; focus checklists; private quick logs/Undo and technique trends; rhythm history and trained-day home-screen widgets; media galleries and participant photos; Activity, likes, comments and notifications; the native Month Review story/share flow; partner connections, Roll call and optional phone discovery; local/shared goals with per-note references; monkey extras; read-only email, blocking, sign-out and deletion. Design tokens, fonts, icons and server contracts come from this repository.

Staging `kwqqglnpoqresgqttkbr` has the 12 missing main migrations. Live smoke checks passed and synthetic rows were rolled back. Production was not modified. Anonymous website previews remain disabled. Exact checksums and migration versions are in [staging deployment](android-staging-deployment.json).

Emulator/device acceptance is pending. Google OAuth needs this APK's new debug fingerprint (artifact `APK-SIGNING.txt`). Firebase delivery, SMS-provider availability, policy URLs, website App Links and Play distribution need their corresponding setup. The source archive excludes config, signing keys, caches and build output. No production connection settings are bundled.

Private goals/media and technique details persist locally per account across sign-out. Account deletion clears them. Local iPhone notes do not automatically transfer to Android.
