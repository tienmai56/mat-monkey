# Google sign-in for Mat Monkey Android staging

Status: the user-supplied Google Web client ID is configured in the staging Android build. The Supabase Google provider and Android OAuth registration still need end-to-end verification on a device. Database deployment does not enable Google sign-in.

Use the existing Google Cloud project for Mat Monkey, or a dedicated staging Google project. These changes target Supabase staging only (`kwqqglnpoqresgqttkbr`).

## Google Cloud

Open [Google Auth Platform → Clients](https://console.cloud.google.com/auth/clients).

1. Create a **Web application** OAuth client named `Mat Monkey Staging Web`. If using a browser OAuth flow, register this exact authorized redirect URI:

   ```text
   https://kwqqglnpoqresgqttkbr.supabase.co/auth/v1/callback
   ```

2. Create an **Android** OAuth client named `Mat Monkey Staging Debug` in the same Google project:

   | Field | Value |
   | --- | --- |
   | Package name | `com.tienmai.matmonkey.staging.debug` |
   | SHA-1 | `1F:86:7A:0C:14:C4:57:75:99:89:3C:A4:38:2A:CB:86:FF:AD:9A:E7` |

   This fingerprint belongs to the current staging debug APK. Release and Play signing certificates require their own Android OAuth clients.

3. If the consent screen is in Testing mode, add the staging testers under Audience → Test users. Request only the identity scopes required for sign-in (`openid`, `email`, `profile`).

The client recorded in the iOS `Info.plist` is an iOS client and cannot replace the Web client here.

## Supabase staging

Open [staging Authentication → Sign In / Providers](https://supabase.com/dashboard/project/kwqqglnpoqresgqttkbr/auth/providers), select Google, enable it, and save the **Web** client ID and matching client secret. Leave **Skip nonce checks** disabled. Keep the secret in Supabase; do not put it in the app, source control, or chat.

Optional for browser-based OAuth: in Supabase Authentication → URL Configuration → Redirect URLs, add `matmind://auth`. Skip this for the current native Android Credential Manager ID-token flow; it does not use that redirect.

## Android build and verification

The public Web client ID has been set in the ignored `android/config/staging.properties`:

```properties
GOOGLE_WEB_CLIENT_ID=523055768394-j6om47u3p053s10vl2edfi2a62pienqt.apps.googleusercontent.com
```

Rebuild `:app:assembleStagingDebug` using the persisted debug signing key. Confirm that staging Auth settings report `external.google: true`, then complete Google sign-in on an Android device with Google Play services. Verify profile creation, sign-out, and sign-in again. The app sends a hashed nonce to Google and the matching raw nonce to Supabase; nonce verification must remain enabled.

## Access required to finish automatically

The current Supabase connector offers database/project/function operations, but no Auth configuration operation. This cloud session has no browser-control tool or configured Google Cloud/Supabase Management API credentials; attempts to open the account settings panels failed. Its network policy also excludes the Supabase and Google account-management hosts. Enabling a supported authenticated browser/account-management route is required before these hosted settings can be changed by the agent. No Google provider change has been claimed or applied.

The November 10 sync could not recover the prior debug key. The certificate above belongs to the new staging APK; add its Android OAuth registration before testing device sign-in. The configured web client ID does not replace that registration. Keep the previous client registration if older APKs remain in use.
