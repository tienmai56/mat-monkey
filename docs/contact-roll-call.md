# Roll call: contacts setup

Roll call lets members find training partners who are already in their phone's
contacts. The design is in `DESIGN.md` › Roll call: contacts.

## What ships

- **Migration** `supabase/migrations/20261108040952_contact_roll_call.sql`:
  `match_contacts(phones text[])`, `contact_discovery()` and
  `set_contact_discovery(enabled boolean)`, plus private tables for keyed
  number hashes (`private.phone_discovery`), the hashing key
  (`private.contact_key`) and per-member check sizes
  (`private.contact_match_log`). Uploaded numbers are never stored.
- **App**: `RollCallScreen` (Friends › Find your crew in your contacts, and
  Search), the **Find me by number** section in Account, and
  `NSContactsUsageDescription` in `IntentionalTrainingNotes/Info.plist`.
- **Tests**: `supabase/tests/contact_roll_call.sql` (run by
  `scripts/test-database.sh` and the database CI job) and `RollCallTests` in the
  app test target. SQL tests use the app's named RPC arguments (`phones` and
  `enabled`) as well as checking matching, permissions and limits.

## Production deployment: November 8, 2026

The app was calling `match_contacts` before its migration had been applied to
the production Mat Mind project (`cmiqavyrazypmulrfezj`). Requests returned HTTP
404 / `PGRST202`: "Could not find the function public.match_contacts(phones) in
the schema cache". The function and all three private contact tables were absent;
this was a missing deployment rather than an iOS Contacts permission problem.

Applied the migration to production as version `20261108040952` and renamed the
previously undeployed `20261107213000` file to match hosted migration history.
The migration now explicitly requests `notify pgrst, 'reload schema'` so the API
loads the new RPC signatures after commit. No app update is required for this fix.

Verification: the complete disposable PostgreSQL 17 suite and username concurrency
checks passed. All 26 contact SQL assertions also passed on production inside a
transaction ending in `ROLLBACK`; no fixture accounts remained. The three public
RPCs run as invoker, are executable by authenticated callers, and deny anonymous
execution. Security advisor findings were unchanged. Device/SMS verification was
not performed; phone-provider setup below remains a separate requirement.

If this error recurs in another environment, verify the project URL and applied
migration first. Only when the function exists with the exact `phones text[]`
signature should you try reloading PostgREST's cache:

```sql
notify pgrst, 'reload schema';
```

A cache reload cannot create a missing function.

## Before release

1. **Apply the migration** to the target hosted project (completed for production
   above; still required for any other environment).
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
