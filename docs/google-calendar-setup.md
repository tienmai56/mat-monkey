# Google Calendar release setup

Calendar API enablement was confirmed by the project owner. This checklist records what
the repository configures and what must still be verified in Google Cloud and on iOS.

## App configuration

The production `IntentionalTrainingNotes` target uses:

- Bundle ID: `com.tienmai.intentionaltrainingnotes`
- Existing iOS OAuth client (also copied into `GoogleCalendarClientID`):
  `523055768394-20kj4rgm70vmohh0bebegvu13hdqmv1a.apps.googleusercontent.com`
- Registered callback scheme:
  `com.googleusercontent.apps.523055768394-20kj4rgm70vmohh0bebegvu13hdqmv1a`
- Authorization callback: that scheme followed by `:/oauthredirect`
- Requested permission: `https://www.googleapis.com/auth/calendar.events`

The client ID is public configuration. No Google client secret belongs in the iOS app.
The installed-app flow uses PKCE, a fresh state value, and the system authentication sheet.
It is separate from the hosted web-client flow used for app sign-in.

The existing client is reused based on repository configuration; its Google Cloud client
type and bundle registration still need confirmation in the console. If a different
iOS client is selected, update both `GoogleCalendarClientID` and its URL scheme.
The prototype has a different bundle ID and no Calendar client configured; use the
production scheme for real-account testing.

## Google Cloud: remaining owner actions

1. Select the existing Google Cloud project. Under **Google Auth Platform → Clients**,
   open the client above and confirm its type is **iOS** and its bundle ID matches.
2. Under **Data Access**, add `https://www.googleapis.com/auth/calendar.events`.
   This permits viewing and editing calendar events. The app's implementation only
   writes and removes Mat Monkey events on the consenting account's primary calendar.
3. Under **Audience**, use **External** for consumer accounts. While in **Testing**, add
   each real tester's Google email under **Test users**. Calendar refresh tokens in this
   mode expire after seven days. Publishing and verification are separate steps.
4. Review **Branding**: app name Mat Monkey, support/developer contact emails, public
   homepage, privacy policy URL, and authorized domain `mymatmonkey.com`. Verify domain
   ownership with an owner/editor account. Ensure the live privacy policy describes
   Calendar use before submitting verification.
5. Complete brand publication and **Verification Center** requirements for the sensitive
   Calendar scope. Provide the justification and a real consent-flow recording described
   below. Submit the app for production verification and resolve Google's feedback.

These console changes and verification have not been performed by this repository change.

## Verification material

Scope justification:

> A member can opt in to add the Mat Monkey training sessions they host or join to
> their Google primary calendar. The app creates those events, updates their times,
> titles, gyms and training details, and removes upcoming events when plans change
> or the member disables synchronization. It does not invite guests, import the
> member's other calendar events, or use calendar data for advertising.

Privacy-policy text for the owner to review and publish:

> Google Calendar is optional. When you connect it, Mat Monkey sends the title, time,
> gym, training partners' first names, session focus and description of your upcoming
> training sessions to your Google primary calendar. Google receives and stores
> those event details under its own policies. Mat Monkey uses your calendar permission
> to create, update and remove its training events. Your Google refresh token is
> stored in this device's Keychain and kept separate for each Mat Monkey account.
> Turning synchronization off or signing out removes upcoming Mat Monkey events;
> past events remain. If removal fails while offline, this device retains the event
> references and the account-specific credential needed to retry cleanup when the
> app runs online. Successful sign-out cleanup removes the local credential and
> attempts to revoke the Google connection. You can revoke access at any time from
> your Google Account's third-party connections settings.

Record the actual release-candidate app showing: Settings → Account → Add to my calendar
→ Google Calendar → Connect Google Calendar; Google account selection and full consent;
a planned session appearing in Calendar; its time changing; cancellation removing it;
and turning synchronization off. Follow any additional instructions in Verification Center.

## Native acceptance and distribution

- Build `IntentionalTrainingNotes` and `MatMindPrototype` and run the native tests.
- On a real account, create, edit, cancel and leave sessions; confirm only upcoming
  accepted/hosted plans sync, with no duplicate events or invitations to partners.
- Relaunch after the access token expires and confirm the Keychain refresh token works.
- Deny consent, cancel sign-in, revoke access, and reconnect; failures must offer retry.
- Sign out while offline, sign in to another Mat Monkey account, then return online.
  Confirm the second account never writes to the first account's Calendar and cleanup retries.
- Toggle sync off while offline, relaunch, and confirm upcoming removals retry while past events stay.
- Verify Apple access denial, return from Settings, and switching calendar providers.
- After successful checks, archive/sign and distribute a new iOS build through TestFlight
  and App Store Connect. This Linux workspace cannot build or sign an iOS archive.

Synchronization is one-way, Mat Monkey → Calendar, and runs when the app refreshes.
It does not continuously run after the app is closed.

References: [native OAuth](https://developers.google.com/identity/protocols/oauth2/native-app),
[Calendar scopes](https://developers.google.com/workspace/calendar/api/auth),
[app publishing states](https://developers.google.com/identity/protocols/oauth2/production-readiness/overview),
[sensitive-scope verification](https://developers.google.com/identity/protocols/oauth2/production-readiness/sensitive-scope-verification).
