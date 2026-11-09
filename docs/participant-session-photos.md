# Participant session photos

Confirmed attendees can contribute one photo to a session once its start time
has passed, including when the host has not completed or published the session.
This implements the participant-photo design reviewed in PR #102 using the
current native `SessionTicket`, metadata card, `MMPhotoTile`, `MMButton`,
`MMScreen` and empty-photo reminder. Participants can include a comment with
their upload and continue a discussion above the photo.

## Photo comments and shared audience

Migration `20261108205225_session_photo_comments_and_audience.sql` adds photo
comments and a shared **Post audience** control. These changes require a new
iOS build and the migration. The migration was deployed to the live Mat Mind
backend on November 8, 2026 as version `20261108205225`. Existing photo comments
and link audiences are preserved. Authenticated capability and audience-command
verification passed in a rolled-back transaction; content counts were unchanged,
the bucket stayed private, and security advisory findings matched the baseline.

- The host chooses **Friends** (the default) or **Everyone** from the share
  composer or a published memory's options. Session details keep the focus and
  photos together without a separate audience section. Friends retains the
  existing published audience: tagged participants and their friends. Everyone
  includes all signed-in Mat Monkey members. This is separate from who can join.
- Before the host publishes, accepted participants can see saved photos and
  comments. Selecting Everyone does not publish a draft or expose invitation
  details, training notes, or the guest list to nonmembers.
- After publication, participant photos and their comments appear in the memory
  detail and follow its audience. The same thread appears above the photo in
  session details. Changes to the shared audience apply to the post, photo
  metadata, private image bytes, reading comments and adding comments.
- Post photo saves the image and optional comment atomically. Each photo has a
  thread with comments up to 2,000 Unicode code points. Failed saves retain the
  draft; retries use the existing command receipts to avoid duplicate comments.
  Replies retain their text on failure, with stable action IDs for retry.
- Authors and the session host can delete comments. A reply notifies the host
  and photo owner once, with normal push preferences and block checks.
- Replacing a photo starts a new thread; removing it hides its thread. Neither
  changes attendance or the host's published gallery. Unpublished host gallery
  selections remain session-only; published galleries keep their existing IDs.
- Older backends/caches keep the photo-only flow. The new snapshot capability
  enables comments and audience editing after migration and refresh.

Database checks cover upload/comment atomicity, replay, access before and after
publication, Friends/Everyone changes, storage enforcement independent of media
RLS, blocks, pagination, moderation and removed photos. Native tests cover
preview posting/replies, host-only audience changes, legacy caches, post readers
without session access, refresh and sign-out. The native suite runs in macOS CI.

## Behavior

- Guest session details retain Completed and I didn't attend, with Add photo
  until that guest has a photo. Photos sit after the existing focus outline.
- **Choose a photo** opens an album sheet directly, with **Take photo** above
  the native inline picker. There is no automatic source pop-up on entry.
  Take photo uses the native still camera and asks
  for camera permission on first use; denied access offers Settings, and devices
  without a camera can still use the library. Preview mode uses sample photos.
  Both sources use the same single-image preview and JPEG draft, which
  stays on the device until Post photo; closing discards the draft. Failed
  uploads keep the draft for retry and leave the previous photo intact.
  Sheet presentation carries the session and expected existing photo ID in one
  immutable draft, so Replace always opens in replacement mode, including on the
  first presentation. Reopening creates a fresh draft; refreshing an open draft
  does not silently change which photo it replaces.
- The composer includes an optional comment (up to 2,000 characters). Text and
  photo are saved atomically; replacement opens with the current comment and
  failures retain the draft. The comment appears between the author's name and
  their photo in session details and the parent Activity post's detail view.
- A published guest photo and its comment inherit the parent post's audience.
  Friends-only retains the existing participant/friend rules. Link mode is
  available to signed-in viewers; anonymous web viewing is not implemented here.
  Blocking, removal, replacement and changing privacy apply to both metadata
  and private image bytes. Before the host publishes, accepted-session access
  remains in effect. Detached guest photos are not added to a published gallery.
- Each photo shows its author's name above the image, including while the image
  downloads. Name and image sit directly on the paper canvas, with no white
  wrapper or shadow. A 24pt gap separates contributions; photos retain their
  rounded corners. Only your own entry has Replace photo and Remove photo. A stale
  replacement/removal fails rather than overwriting another device's changes.
- Removing a photo keeps training attendance and credits. Correcting attendance,
  declining, or removing a guest detaches that person's session-photo slot.
- The host's existing completion and Activity publishing flow is preserved.
  Replacing/removing a session photo does not rewrite a published Activity image.
- Posting a participant photo creates an in-app notification for the organizer
  and queues a push through the existing notification worker (respecting push
  settings and blocks). Both open the session. Each new upload, including a
  replacement, notifies once; retries or reselecting the same media do not.
  Preparing, failing or removing a photo and the host's own photos stay quiet.
  This requires migration `20261107230006_participant_photo_notifications.sql`
  and the app version that recognizes the `session_photo` notification kind.

## Data and access

Migration `20261106215306_participant_session_photos.sql` adds `session_photo`
to `media_assets`, with a partial unique index on session + owner. Existing ready
photos are retained; the newest per person becomes their current session slot.
Older media referenced by Activity posts remain available to that post's audience.

New commands prepare, post and remove participant photos through the existing
authenticated, rate-limited, idempotent dispatcher. The private handler locks the
session and requires a going RSVP, confirmed attendance, elapsed training,
an active session and no block with its host. Finalization checks the uploaded
object, owner, session and expected previous media ID. The unique index also
enforces the limit independently of the UI.

The current slot uses the existing private `session-photos` bucket. Before
publication, media RLS and object RLS require accepted session access, with
blocks respected for the host and the photo's author. After publication, the
shared post audience can also view participant contributions. Owners retain access
to their private uploads. Replacement/removal detaches the previous image from
the session; its private media row/object remains for retries, existing Activity
references and account cleanup. This change does not delete storage objects
directly in SQL or make the bucket public.

## Rollout

Organizer photo notifications were deployed to the live Mat Mind database on
November 7, 2026 (UTC), as migration `20261107230006`. The enabled trigger and
private helper permissions were verified after deployment. The app changes
recognizing `session_photo` must ship for correct in-app and push navigation.

The migration was deployed to the live Mat Mind backend on November 6, 2026
(Pacific), with the user's authorization. Its filename matches the version
assigned by the hosted migration service; the SQL is unchanged from the tested
implementation. The signed-in snapshot now advertises
`participant_photos_available: true`. Rebuild/run the feature branch, then refresh
or reopen the signed-in app to fetch that flag. A past session still requires
an accepted RSVP and confirmed attendance for the participant photo action.
Older caches decode and retain the organizer-only fallback until refreshed.
Older clients can continue using the existing host save/publish commands.

Hosted verification confirmed all 14 existing photos received valid slots,
with no duplicates. Media, posts, sessions, participant and credit counts were
unchanged. The prior command definition was preserved exactly apart from the
three new operations, and the prior snapshot was preserved behind the wrapper.
The bucket remains private; the unique index, ready constraint, cleanup triggers,
authenticated dispatcher and private-helper grants were verified. A transaction
using the authenticated role confirmed that the new client capability is true;
it was rolled back without writing test data. Security advisories match the
pre-deployment baseline, and no new performance findings were introduced.
An actual device upload remains a device acceptance check.

## Regression checks

`sh scripts/test-database.sh` runs all migrations and database suites against the
disposable local PostgreSQL container. `participant_photos.sql` covers:

- Separate host/guest slots, replayed receipts, preparation without publication,
  stale replacement/removal, forged ownership and cross-session media.
- Private metadata/object reads for accepted attendees versus invitations,
  declines, blocks, followers and unrelated users; independent storage access
  with media RLS disabled; no direct helper/anonymous execution. Published guest
  contributions now share their parent post's audience, with comment/image parity,
  link/friends transitions and atomic length validation covered by the same suite.
- Future and unconfirmed attendance rejection, photo-only removal preserving
  attendance, attendance correction clearing a slot, and host Activity images
  surviving session-photo removal.

Native regression tests cover per-person replacement/removal, failed writes,
eligibility and capability gating, author/loading metadata, detachment after
refresh and keeping guest images out of the host's composer selection.

For device review, use two signed-in accounts. Join and confirm attendance on a
past session, add a photo as the guest, refresh the host and verify its author.
Tap Choose a photo and verify the album opens directly with Take photo inside.
Add a comment, post it, refresh, and check it between the author's name and the
image in session and post details. Also check that an empty comment leaves no
extra gap. Test replacement with retained/edited text and a 2,001-character comment.
Try both the album and Take photo, including a portrait camera shot.
Verify first-use camera permission, denied permission with Settings recovery,
and the library fallback on a simulator without a camera. Cancel the camera
while changing a selected draft and verify the draft is retained; then take a
replacement and verify its preview updates before posting. A failed upload must
keep the captured draft available for retry. Camera/library cancellation must
not change the posted photo, attendance or Activity post.
Cancel a replacement, then post one; remove it and verify attendance remains.
Confirm a pending invitation cannot upload/read it. Also review the prototype's
Participant photos preset at narrow widths and with larger text. The native
app/prototype builds and XCTest suite run in the existing macOS CI workflow.

## Photo comment rollout

`20261108192748_participant_photo_comments.sql` was deployed to the live Mat Mind
project on November 8, 2026 (Pacific). The filename matches the version assigned
by the hosted migration service. Post-deployment checks verified the column,
capability flag and grants, unchanged record counts, and unchanged security
advisories. The app changes still need to ship for the updated composer. The
optional `participant_photo_comments_available` snapshot flag prevents the new
client from silently submitting a comment to an older server. Existing clients
can still upload without a comment. Native build and device checks require
Xcode on macOS; the local SQL regression suite exercises database behavior.

## Bottom comment composer

Session details and published post details show a single comment input in the
screen's sticky footer, using the current user's avatar and send action. Photo
threads show their existing comments and a **Reply to photo** action; they do not
show inline text boxes above the image. In session details the footer targets the
first photo by default, with a photo selector when there is more than one. In post
details the footer defaults to the post discussion; **Reply to photo** switches it
to that photo, and **Post comment** switches it back. Drafts stay separate for each
photo and survive switching targets or returning to the post discussion. Failed
sends retain the draft and retry ID.

On a device, check that the footer stays below the scrolling content and above
the keyboard. Reply to two different photos, switch back to the first, and verify
its draft is retained and each sent reply appears in the correct thread. Switch
between a post comment and photo reply and confirm only one input is visible.
