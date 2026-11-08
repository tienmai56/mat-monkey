# Roll call: contacts setup

Roll call lets members find training partners who are already in their phone's
contacts. The design is in `DESIGN.md` › Roll call: contacts.

## What ships

- **Migration** `supabase/migrations/20261107213000_contact_roll_call.sql`:
  `match_contacts(phones text[])`, `contact_discovery()` and
  `set_contact_discovery(enabled boolean)`, plus private tables for keyed
  number hashes (`private.phone_discovery`), the hashing key
  (`private.contact_key`) and per-member check sizes
  (`private.contact_match_log`). Uploaded numbers are never stored.
- **App**: `RollCallScreen` (Friends › Find your crew in your contacts, and
  Search), the **Find me by number** section in Account, and
  `NSContactsUsageDescription` in `IntentionalTrainingNotes/Info.plist`.
- **Tests**: `supabase/tests/contact_roll_call.sql` (run by
  `scripts/test-database.sh`) and `RollCallTests` in the app test target.

## Before release

1. **Apply the migration** to the hosted project.
2. **Turn on phone confirmation in Supabase Auth.** "Let people with my number
   find me" only works with a number confirmed by a texted code (Supabase's
   `phone_change` flow: `PUT /auth/v1/user` with `phone`, then
   `POST /auth/v1/verify` with `type: phone_change`). In the dashboard, enable
   the **Phone** provider and connect an SMS provider (for example Twilio or
   MessageBird). Phone sign-up can stay off; members still sign in with Google.
   Until this is set up, Send code shows "Couldn't text that number right now"
   and nobody can be matched, while the rest of Roll call (checking contacts
   and inviting) still works.
3. **Review the App Store privacy details.** The member's confirmed *Phone
   number* is stored with their account for app functionality. Contacts' numbers
   are processed in real time and not retained; check Apple's current guidance
   on whether that still needs a *Contacts* entry.

## Limits and behavior

- Roll call searches loaded contacts as you type, on the device. The invite
  list supports names (ignoring case and accents) and full or partial phone
  numbers, including pasted spaces, brackets and dashes. Search shows the
  filtered count, a clear button and an empty state when nothing matches.
  The picks grid also searches saved contact names, profile names and usernames;
  selecting or clearing search results affects only visible picks. Hidden picks
  stay selected, and the Follow button still counts every selected new partner.
- Sync includes already-followed contacts under **Your training partners**, using
  the same profile rows and Following control as the training-partner lists.
  They remain searchable and visible after continuing to invites, and never enter
  the bulk-follow picks. With only existing partners, the footer reads Continue.
  Resync preserves these matches; following changes update the sections immediately.
- Up to 1000 numbers per check and 5000 per member per rolling day, so the
  feature can't be used to look up arbitrary numbers in bulk.
- A member is matched only while their Supabase Auth number is confirmed, their
  stored hash matches that number, and the setting is on. Changing number turns
  matching off until they switch it on again.
- Matches return name, @username, belt, stripes, gym and monkey. Blocks in
  either direction are excluded. Following a match uses `follow_username`, the
  same explicit, instant and mutual connection as scanning a code.
- Invites are sent by the member from Messages with their reusable friend link.
  Mat Monkey never texts contacts. Who was invited is kept on the device only.

## Widget onboarding checks

New members finish with the existing widget introduction after Roll call and
optional phone confirmation. Adding a widget remains a manual home-screen action.
This client change requires a new iOS build.

On an iOS simulator/device, check:

- Complete a new profile, then **Skip** Roll call: the widget introduction opens.
- Continue through contact matching, then confirm the phone number or choose
  **Skip for now**: both lead to the widget introduction. An already-findable
  member reaches it immediately after contact matching.
- Choose **Show me how**: the three setup instructions appear; **Got it** closes
  onboarding onto the app. **Maybe later** or swiping the sheet away does too.
- Relaunch with the same account: the widget announcement does not repeat.
  A different new account still gets the onboarding introduction.
- Open Roll call from Friends as an existing member: its normal invite/phone
  flow does not introduce widgets. The existing Activity announcement remains
  available to eligible members who have not answered it.

For a UI preview without signup, use **Preview without signing in**, long-press
the Activity wordmark, and choose **Onboarding · Roll call → home-screen widgets**.
Account persistence requires a live account. `MonkeyTests` in the app test target
covers announcement suppression and persistence across account model recreation.
