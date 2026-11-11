# Friends' upcoming link-accessible plans

Choosing **Anyone with link** when creating a future plan makes it visible to
the host's friends in **Activity → Open from your crew**, with a **Join session** action.
Viewing it does not RSVP, add it to the viewer's Training calendar, or award
attendance or friendship credit. Joining moves it into the personal schedule
under **Coming up**, without duplicating the Activity card.

Only uninvited friends discover these plans. Pending invitations remain in
Invites; declined invitations stay hidden. Private, started, completed and
cancelled plans are excluded. Removing the friendship or blocking either way
revokes discovery. People outside the host's friends still need an invitation
link. Photo and discussion authorization is unchanged.

The `friend_link_plans_activity` migration adds a separate read policy and
bounded `activity_sessions` snapshot list; it leaves `can_session` untouched.
It patches only first-time RSVP authorization and preserves existing snapshot
extensions, command receipts, locks, notifications and credit corrections.

The backend migration and updated iOS app are both required. Existing future
link-accessible plans qualify on refresh; recreating a plan is unnecessary.

Validation: `supabase/tests/friend_link_activity.sql` uses synthetic accounts in
a transaction that rolls back. The native regression covers discovery, joining,
deduplication, completion and sign-out. Run native tests on macOS with Xcode.
