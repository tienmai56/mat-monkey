# Contact suggestions setup

Mat Monkey privately matches a member's address book to eligible accounts and
shows the results in Activity's existing **Train with people you know** card.
There is no separate Roll Call screen or bulk-follow flow.

## What ships

- **Backend**: `supabase/migrations/20261107213000_contact_roll_call.sql`
  provides `match_contacts(phones text[])`, `contact_discovery()` and
  `set_contact_discovery(enabled boolean)`, plus private keyed hashes and
  rate-limit bookkeeping. `20261114012249_contact_discovery_default.sql` makes
  newly created profiles discoverable when their Auth phone is already confirmed.
- **App**: required phone verification in profile Details, automatic contact
  matching after onboarding, contact-sourced Activity suggestions, the **Find me
  by number** control in Account, and `NSContactsUsageDescription`.
- **Tests**: `supabase/tests/contact_roll_call.sql` and `RollCallTests` in the app
  test target.

## Before release

1. Apply both contact migrations to the hosted project.
2. Turn on phone confirmation in Supabase Auth. The app uses the `phone_change`
   flow: `PUT /auth/v1/user` with `phone`, then `POST /auth/v1/verify` with
   `type: phone_change`. For Twilio Verify, use the `VA…` Service SID from
   **Twilio Console › Verify › Services › your service**; an `MG…` Messaging
   Service SID is not the same credential. Phone sign-up can stay off.
3. Review the App Store privacy details. A member's confirmed phone number is
   stored for app functionality. Contacts' numbers are processed for matching
   and not retained; contact names never leave the device.

## Behavior and privacy

- New members cannot leave profile Details until their phone is confirmed.
  Creating that profile turns **Find me by number** on by default. Existing
  members keep their current setting, and anyone can switch it off in Account.
- After the widget and stamp introductions, iOS asks for Contacts permission.
  With permission, matching runs in the background and refreshes at most once
  per 24 hours when Activity loads or the app becomes active.
- Only normalized E.164 numbers are sent: at most 1000 per request and 5000 per
  member per rolling day. They are compared with keyed hashes and never stored.
- Matches return only name, @username, belt, stripes, gym and monkey. Blocks in
  either direction are excluded. A changed phone stops discoverability until it
  is confirmed and enabled again.
- A contact match is only a suggestion. Nothing connects until the member taps
  **Follow** on Activity, using the same explicit, instant mutual connection as
  username search or scanning a code.

## Device checks

- Verify **Next** in profile Details remains disabled until the six-digit phone
  code succeeds, and an interrupted setup restores the confirmed number.
- Complete the profile and verify onboarding opens the widget introduction
  directly, followed by monkey stamps—no contact-matching screen appears.
- Finish the final sheet and grant Contacts access. Eligible contacts should
  appear on Activity under **Train with people you know** with **In your
  contacts** reason chips.
- Deny Contacts access and verify onboarding still finishes normally and no
  contact suggestions appear. Grant access later in Settings, reactivate the
  app, and verify matching retries.
- Switch **Find me by number** off in Account and verify that member immediately
  disappears from another account's future contact matches.
- Relaunch the same account and verify widget/stamp introductions do not repeat;
  cached contact suggestions remain while the daily refresh is pending.

For a UI preview without signup, use **Preview without signing in**, long-press
the Activity wordmark, and choose **Onboarding · home-screen widgets → stamps**.
