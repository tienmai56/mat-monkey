# Apple sign-in setup

The welcome screen displays Apple's native **Continue with Apple** control below Google. It uses the existing native authorization coordinator, sends Apple a SHA-256 nonce, and exchanges the identity token with the original nonce through Supabase Auth. The backend verifies the resulting user before saving the session in Keychain. Both providers use the same profile setup, session restoration and pending-invitation flow.

## Apple Developer and Xcode

1. Enable Sign in with Apple for App ID `com.tienmai.intentionaltrainingnotes`, as a primary App ID, and save the App ID changes. The optional server-to-server notification endpoint can remain blank.
2. Select that App ID's paid developer team for the main IntentionalTrainingNotes target. Both Debug and Release already reference `MatMind/Configuration/MatMind.entitlements`, which includes `com.apple.developer.applesignin` with the array value `Default`.
3. Use automatic signing, or regenerate manual provisioning profiles after changing the App ID's capabilities. The widget targets do not need this capability.

## Hosted Supabase provider

In [the project's Apple provider settings](https://supabase.com/dashboard/project/cmiqavyrazypmulrfezj/auth/providers), enable **Apple** and include `com.tienmai.intentionaltrainingnotes` in the accepted Client IDs. Keep nonce verification enabled. Adding an entitlement in Xcode does not enable this hosted provider.

This integration uses native identity tokens. A Services ID, web callback URL and rotating OAuth client secret are only needed if adding Apple's browser OAuth flow too. Do not put a private signing key or client secret in the app.

## Acceptance checks

- Run the IntentionalTrainingNotes scheme. Google and Apple must both be visible; tapping either disables both until that attempt completes.
- Complete Apple consent on an iPhone signed in to an Apple Account. The simulator also requires its own Apple Account; a physical device is the final signing/consent check.
- Repeat on an Apple Account that asks for its password in Settings. Returning to Mat Monkey must keep the original presentation window attached and automatically retry once if iOS ends the request with authorization error 1000. A second failure asks the member to tap **Continue with Apple** again without exposing the framework error.
- Test Share My Email and Hide My Email with accounts that have not yet authorized the app. Finish the existing profile setup form; it collects the display name instead of depending on Apple's one-time full-name response.
- Cancel Apple's sheet: remain on Welcome without an error alert, with both buttons usable again. Genuine authorization errors remain visible.
- Sign out, sign in again, and relaunch to verify Keychain restoration. Open an invitation while signed out and verify it continues after Apple sign-in/profile setup.
- If the hosted Apple provider is disabled, show the Apple-unavailable message before presenting Apple's sheet. Google and Debug sample-data preview remain independent.

XCTest covers Apple provider availability, cancellation classification, and the native welcome button's routing and duplicate-tap guard. Native builds, UI appearance and real Apple consent require macOS/Xcode and device testing. No hosted provider configuration is changed by this source change.

Reference: [Supabase native Sign in with Apple](https://supabase.com/docs/guides/auth/social-sign-in/auth-apple).
