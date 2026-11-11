# Google sign-in setup

The installed app uses Supabase's Google OAuth flow with PKCE in an iOS system authentication session. UI preview stays available independently in Debug builds. The welcome screen also offers native [Apple sign-in](apple-sign-in-setup.md).

## Google Cloud

1. Open Google Cloud Console → Google Auth Platform (or APIs & Services) → Credentials/Clients in the app's Google project.
2. If prompted, configure the consent screen with the Mat Monkey name, support email and developer contact. In Testing mode, add the Google accounts used for verification under Audience → Test users.
3. Create an OAuth client with application type **Web application**. The existing iOS client recorded as `GoogleClientID` in Info.plist is a different client type; this hosted OAuth flow needs the web client.
4. Add both authorized redirect URIs (keep the original for older builds):

   ```text
   https://cmiqavyrazypmulrfezj.supabase.co/auth/v1/callback
   https://auth.mymatmonkey.com/auth/v1/callback
   ```

5. Save the web Client ID and Client secret in the Supabase provider settings below. Keep the secret out of the iOS app, repository and chat.

## Supabase

1. Open project `cmiqavyrazypmulrfezj` → Authentication → Sign In / Providers → Google.
2. Enable Google and enter the web Client ID and Client secret. Leave nonce verification enabled; this browser-based flow does not require disabling it.
3. Save the provider settings.
4. Under Authentication → URL Configuration → Redirect URLs, allow `matmind://auth`. This is the return URL to iOS, separate from Google's hosted callback above.

The settings in `supabase/config.toml` describe local development; they do not automatically enable Google on the hosted project. Hosted provider credentials must be saved separately.

## Branded iOS sign-in prompt

iOS displays the host of the URL passed to `ASWebAuthenticationSession`. The app reads that URL from `SupabaseURL` in `IntentionalTrainingNotes/Info.plist`, now set to `https://auth.mymatmonkey.com`. Updating the Site URL or Redirect URLs in Supabase Authentication does not change the host opened by an installed app.

Before distributing this build, confirm that `auth.mymatmonkey.com` is verified and activated as the project's custom domain in Supabase project settings, and add its callback URI in Google Cloud as shown above. Rebuild and install the updated app; existing installed builds continue opening the original Supabase host. The app return URL remains `matmind://auth`.

Reference: [Supabase custom domains](https://supabase.com/docs/guides/platform/custom-domains).

## Verify

1. Pull the app changes, run the IntentionalTrainingNotes scheme, and select **Continue with Google** rather than UI preview.
2. The app checks the public Auth settings before opening the provider sheet. A disabled provider produces an in-app availability message instead of the raw JSON browser error.
3. Complete Google consent. Supabase redirects through its hosted callback to `matmind://auth?code=…`; the app validates that route and exchanges the authorization code with its original PKCE verifier. Errors/cancellation never count as sign-in.
4. A new user is asked to create a mat profile. Returning users see their existing live sessions and friends. Verify sign-out and sign-in again before release.
5. Closing the Google sheet returns to Welcome without an error alert. An account not on the consent screen's test-user list may be rejected until added or the consent configuration is published.

CI covers callback validation, disabled-provider handling, preview isolation and native builds. Completing real Google consent on a device/simulator remains an interactive acceptance check.
