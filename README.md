# Mat Monkey iOS

**Past training actions:** completed cards omit the Completed tag and show small design-system **Proof you train** / **View training proof** and **Check in** / **Checked in** buttons in one row for missing publication and bad-habit outcomes. Each opens its existing flow directly and resolves independently. After 72 hours, cards with neither a published memory nor your recorded habit outcome leave Past while remaining in rhythm/history. The history-preservation migration stops the old destructive cleanup. Requires new iOS/Android builds. See [regression checks](docs/quick-training-log-regression.md#past-training-memory-cta-checks).

**Activity refresh:** pull down from the top of Activity to fetch a fresh snapshot, including on short feeds. A manual pull replaces an older background read. Memories stay newest-published first after detail loads and pagination; the date shown on a post still describes when training happened. This client fix requires a new iOS build. Regression tests cover a publication during a pending background read and stable ordering with backdated sessions and equal publication times.

In **Training → Past**, organizers can open a planned session and tap the trash icon to **Delete session**. Confirmation removes only that session from everyone's schedule; other recurring dates stay saved. Details close only after a successful save, and failures can be retried. Completed sessions keep their existing deletion flow. This client change requires a new iOS build.

**Delete completed training:** hosts can tap the trash icon in completed session details and confirm permanent deletion for everyone. The session, shared memory, all participant media records, comments, likes, invitations and streak credits are removed; stored files are queued for retryable cleanup. Requires the new migration, updated notification worker and a new iOS build. See [completed-session deletion](docs/completed-session-deletion.md).

**Faster session sharing:** Training and session details prepare invitation links in the background, show immediate **Preparing share…** feedback, and reuse active links without a full app refresh. The backend migration is deployed to production; a new iOS build is required. See [sharing latency and validation](docs/session-sharing-latency.md).

**Decline with a note:** declining a training invitation (or tapping **Can't make it**) opens a **Note for {host}** sheet with an optional note and three starter tags. The organizer gets a "can't make {title}" notification with the note quoted, and sees it beside the guest in Who's coming; other guests see only Declined. Apply `20261130120000_decline_notes.sql` and redeploy the `notification-worker` function before shipping the client (neither is deployed by this change). This client change requires a new iOS build. See DESIGN.md › Declining with a note.

**Training stamp counts:** Stats → Activity and Home’s quick training log both count quick logs plus confirmed attendance. Home’s current-week badge now includes confirmed sessions too. Sharing a post never adds another session, and backdated logs stamp the selected day. This client fix requires a new iOS build.

**Product insights:** a private onboarding, weekly engagement and feature-adoption dashboard is available at [Mat Monkey Insights](https://mat-monkey-insights.maiphuongthuytien98.chatgpt.site/). The telemetry migrations and 180-day cleanup are deployed; opt-in client collection requires the updated iOS build. See [collection, metrics and rollout](docs/product-telemetry.md).

Native SwiftUI app for planning training with partners, sharing completed sessions and maintaining weekly friendship streaks.

**Recurring training:** Plan a training adds an unboxed **Repeat** row beneath the time chips, with weekly/every-two-weeks schedules and an optional end date. Each date has its own invite and RSVP; Training can delete one date or stop all future repeats. Apply `20261111051307_recurring_training.sql` and verify its hourly cron job before shipping the updated iOS app. The migration is included, not deployed by this change. See [recurring training](docs/recurring-training.md).

**Share to your story:** people who trained in a published memory get a quiet share icon on the post. It opens **Share to your story**, where the Silverback plays one of six moves (Oss bow, Crash zoom, Duo bump, Tap tap, Round six, Shrimp) over the photo, with a **Show who trained** switch. **Share to Instagram story** renders a 1080×1920 MP4 on device and opens Instagram Stories; it uses the Meta app ID in `FacebookAppID` (`IntentionalTrainingNotes/Info.plist`); without Instagram installed it falls back to the system share sheet. **Save video** adds it to Photos. This client change requires a new iOS build. See DESIGN.md › Share to your story.

Participants can add a **Comment** when posting their session photo and reply beneath it. The host chooses one **Post audience**, **Friends** or **Everyone**, for the published memory, participant photos and photo comments. Saved contributions stay with accepted session participants until the host publishes. The `session_photo_comments_and_audience` migration is deployed; the updated controls require a new iOS build. See [photo comments and audience checks](docs/participant-session-photos.md#photo-comments-and-shared-audience).

Activity shows **Train with people you know** whenever someone qualifies: people privately matched from your contacts, people who train with your training partners, and people who list your home gym. Each tile gives one reason and a **Follow** button. New verified profiles are discoverable by number by default; after onboarding, granted Contacts access refreshes these suggestions in the background at most daily. The **x** hides the card at once with Undo, and it comes back only when someone new qualifies. Apply `20261108140000_gym_mate_suggestions.sql` and `20261114012249_contact_discovery_default.sql` before shipping the client. This change also requires a new iOS build.

**What's new — monkey stamps:** a one-time introduction previews the monthly calendar in **Stats → Activity**, using your monkey on yellow stamped days. **See my stamps** opens Stats with Activity selected; tapping a stamped date there revisits that day's sessions. The introduction's example history stays inside the preview. It uses a separate per-account answer from the earlier quick-log introduction, so people who dismissed that prompt still see the corrected feature. It does not require quick-log backend support. This client change requires a new iOS build. Preview with **MatMindPrototype** and `--calendar-stamp-review`, or select **Calendar stamps** in the demo panel.

The calendar introduction follows UIKit activation events in the installed app, so it can appear even when the hosted SwiftUI scene phase stays inactive. An announcement is counted only when its sheet actually appears. The native hosting regression test includes a screenshot attachment. This fix requires a new iOS build.

**Free open mats:** members add their gym's weekly open mat from Activity's map card (**Add**): weekly or one-off, a start time (10 AM, 11 AM, 2 PM, 5 PM or Other; no end time), gym (its city is found automatically), gi/no-gi and what's available as icon tiles (showers, gi loan, no-gi loan, sandals, nail clippers, towels, parking). The form follows Plan a training. Mat Monkey admins review submissions under Profile › Account › **Open mat review** and approve them or send them back with a note; the creator gets a notification and can **Fix and resend**. Live open mats show to members whose home gym is in the same city, who can join the next date. Tapping an open mat opens its details, laid out like a training session's; organizers can unpublish theirs, which notifies everyone going. Notified participants retain a non-interactive **Cancelled** card in Open mats in town. When an open mat is approved, everyone whose home gym is in that city gets a quiet "New open mat near you" notification (held until 9 AM if approved in the evening); City open mat alerts are enabled by default, with no account-level toggle. Apply `20261110120000_open_mat_submissions.sql`, `20261111120000_one_off_open_mats.sql`, `20261112120000_unpublish_open_mats.sql` and `20261113120000_open_mat_city_alerts.sql` and `20261114120000_open_mat_start_times.sql` and `20261115120000_cancelled_open_mat_cards.sql`, and redeploy the `notification-worker` function, before shipping the client (not deployed by these changes), then add reviewers with `insert into private.app_admins(user_id) values ('<profile id>');` in the SQL editor. This client change requires a new iOS build.

Reopening the app shows a neutral loading screen while the saved account is restored, then opens cached content before refreshing in the background. Welcome and profile setup wait until the account and profile state are known. This client fix requires a new iOS build.

Photo downloads start from the cached snapshot while the opening refresh runs. Up to four downloads run together, alternating avatars and Activity media before shared-goal references; each completed photo appears immediately. Overlapping refreshes share the batch, failures retry on the next load, and in-flight results are discarded after sign-out or revoked access. Downloaded files are reused during the current app session. This client fix requires a new iOS build. Regression tests cover concurrency, incremental display, retries and revoked access; run `MatMindLiveUITests` in Xcode, then verify a cold launch on a slow connection with a large video and several photos.

Activity now builds feed rows lazily and reserves gallery space during downloads. Photos are downsampled off the main thread, with smaller avatar thumbnails and a bounded decoded-image cache; repeated views share image preparation and video posters. Downloaded files are written off the main thread and each completion updates media without rebuilding the full app model, calendar or widgets. Sign-out and revoked access clear the corresponding cached images. This requires a new iOS build; see [scrolling performance checks](docs/scrolling-performance.md) for native regression and device profiling steps.

Account settings show your sign-in email in the read-only Email field, including for existing saved sign-ins. The email stays private to your account. This client fix requires a new iOS build.

Participants can choose **Take photo** or **Choose from library** when adding or replacing their session photo. Both sources use the same preview and **Post photo** action; camera access can be enabled in Settings if denied. This client change requires a new iOS build. See [participant photo checks](docs/participant-session-photos.md).

The host share composer supports up to five photos/videos combined, with ordered thumbnails and removal. Activity and post detail show a swipeable gallery with a counter and page dots; videos have a poster, duration and tap-to-play. Videos use MP4/MOV/M4V up to 50 MB each. Apply `20261107175852_session_media_gallery.sql` before shipping the client; this PR does not deploy it. See [gallery review and acceptance checks](docs/session-media-gallery.md).

**Share an open mat:** live open mat details offer **… → Copy link** to organizers and visitors. Recipients use the existing training invitation URL, web preview and sign-in continuation, then open that open mat's details and choose **Join open mat**. Opening or reopening preserves attendance and never creates a duplicate training session. The link works outside the recipient's city for the displayed date, expires when it ends, and becomes unavailable if unpublished or sent back for review. Attendee visibility follows the existing open mat list. Apply `20261115120001_share_open_mats.sql` after the open mat migrations and ship a new iOS build; this change does not deploy the migration. See [sharing checks](docs/open-mat-sharing.md).

New session and goal links use `https://mymatmonkey.com/` when copied or shared to Messages and other apps. Existing Lovable invitations and native QR codes remain readable. This requires a new iOS build and publishing the matching website with `mymatmonkey.com` connected; see [shared-link rollout](website-link-handoff/README.md).

Goals now use **Goal → Part → Note → References**. Cards show only saved text, links, photos and videos by default. One **…** menu on the whole card offers **Edit note** and **Delete note**. Editing reveals the numbered entries and their **Link** and **Photo/video** actions; **Done** returns to reading, and **Save goal** keeps the changes. New cards start in edit mode. Links use one inline field and an Add action, with no timestamp controls. Notes use dividers inside a part instead of nested cards. Existing part notes and references stay together as one note. Uploaded videos are private, support MP4/MOV/M4V up to 50 MB, and play from the note. Sharing preserves the note-to-reference associations. Apply `20261107012718_goal_note_references.sql` before shipping the new iOS build; the migration is included here and has not been deployed by this change.

For a native preview, launch **MatMindPrototype** with `--goal-notes-review`. CI captures the actual editor as **goal-notes-native**.

Likes update the heart and count locally on tap, then save in the background without the global spinner or a full feed reload. Rapid taps save in order per post, older refreshes preserve the latest local choice, and failed saves restore the last confirmed state with an error. This client change requires a new iOS build.

Comment sends clear the composer and show the new row immediately, with a quiet **Sending…** status while saving in the background. The tap updates only the thread; it skips the full model rebuild, global spinner and success toast. Stable row IDs prevent comments from flashing or jumping when the saved version arrives or another sync runs. Repeated taps do not duplicate a pending send. Rejected sends remove the temporary row and recover the draft without overwriting newly typed text; the failed text is also available when reopening the composer during the same account session. Confirmation reloads only the affected post. This client change requires a new iOS build; no backend migration is needed. `MatMindLiveUITests` covers immediate display, stable identity, deduplication, failure recovery and sign-out during a save.

Quick-log Undo removes the log and its technique counts immediately, then deletes in the background without a spinner or full reload. If the original save is still running, the delete waits for it while the UI stays responsive. Failed deletes restore the log and offer Undo again; stale refreshes cannot bring an undone log back. This client change requires a new iOS build.

Undo now applies its local change directly in the button handler, before scheduling any task. Matched-log acknowledgements triggered by its follow-up sync run silently without the global spinner or a full reload, and each suggestion is acknowledged once per account session.

Activity groups all future hosted and accepted sessions under **Coming up**, including solo and friends-only plans, with one ticket per session and no “Coming up:” title prefix. Social posts follow under **Activity**. This client change requires a new iOS build.

**Invite friends** is now one sideways rail instead of a grid that grew with every friend, so **Who can join** stays in view. It shows up to 8 friends (streaks first, then who you trained with most recently); **Search** and **See all** open a sheet with every friend A–Z and a search field. This change requires a new iOS build.

Planning and logging show an optional **Description** input and an inline focus checklist. The first unchecked row is visible immediately; type its title and description directly, then use the small coral **+ Add focus** link below the card to append another row without a sheet. The card hugs its rows with tighter spacing and no dividers or internal button footer. Mark each focus complete when logging a past session or, as the organizer, from past training details and the share screen. Checks save with the session and leave linked goals unchanged. Existing sessions load unchecked. These changes require a new iOS build. CI uploads empty, upcoming, and past screenshots of the actual SwiftUI checklist as **session-checklist-native**.

Follow, QR scans and username follows create the same mutual training-partner connection: both people can see activity, invite each other and explicitly share notes/goals. The backend migration `20261106074004_unify_training_partner_connections.sql` is deployed. Notes stay private until shared; the updated client copy requires a new iOS build.

Navigation and cached content stay interactive during network requests. Pending saves disable their guarded controls rather than the entire app, and the loading indicator lets taps pass through. Refreshing after returning to the app runs in the background. This client fix requires a new iOS build to take effect on installed devices.

Organizers can edit **What we're working on** from training details before or after completion, and add a focus to completed sessions that have none. The `20261106035447_edit_session_focus.sql` migration is deployed; the updated iOS client still needs to ship. Focus saves preserve session metadata, attendance, photos and publishing state.

Taking or uploading a post-training photo saves it to the training session immediately, even before publishing to Activity. Training detail shows a Photos section for the host and accepted guests, and the share screen labels its text box **Caption**. The backend migration `20261105075631_save_session_photos.sql` is deployed; the updated iOS client still needs to be built and installed.

Planning and logging a session start with **Jiu-Jitsu training** filled in as the title. The small X on the right clears it and focuses the field for a custom title. Keeping the default needs no typing; submitting a cleared title also uses **Jiu-Jitsu training**.

**Plan a training** now picks dates on a compact calendar instead of a one-week carousel. It shows the next two weeks by default; tap the grab handle at the bottom to see the whole month. Page forward up to 12 months and tap as many days as you like, across months. Each picked day becomes its own session at the chosen time. **Already happened** uses the same calendar to pick one day up to 12 months back, opening on the last two weeks with yesterday picked. This client change requires a new iOS build.

The session date picker uses the device’s local calendar and refreshes when the screen reappears, the app becomes active, the day changes, or the time zone changes. Selected dates stay on the same calendar days while they remain in range. A partly saved batch keeps its original dates for retrying.

Session links preserve existing participants' latest RSVPs when reopened. This backend fix was deployed on November 5, 2026 as `supabase/migrations/20261105053014_preserve_session_link_rsvp.sql`; see the [investigation](docs/session-link-rsvp-investigation.md).

Scanning someone's code follows them immediately. Scanning and the Follow button both grant activity visibility and permission to invite that person to train. Following remains one-way; existing training connections are migrated to follows in both directions.

“My code” uses a stable `matmind://friend/…` QR so partners on builds with different website addresses can scan each other. The updated app also recognizes existing codes from both known invitation hosts. This compatibility fix requires a new iOS build; shared session and goal links continue using the current HTTPS website.

People search accepts **name or @username**. Enter at least three username characters (with or without `@`) to find someone outside your training circle, then tap **Follow**. Username follows use the same backend connection flow as scanning their code. Search is case-insensitive, shows up to 20 username matches, and hides blocked accounts. The backend migration `20261105181902_username_people_search.sql` is deployed; the updated iOS client still needs to be built and installed.

Pending session invitations live in **Notifications → Invites**, with an Activity invite prompt and **View details**. Training shows hosted and accepted session tickets. Accept and Decline are available only on the full session page. Pending invitees can read the date/time with timezone, gym, description, full focus outline and guest list without answering or adding the session to their plans. This requires the `training_invitation_details` migration and a new iOS build; older backends retain the invitation summary. Session photos still require acceptance. Opening a shared session link creates a pending invitation. Anyone with a complete, active shared link can see its preview summary: title, date/time and timezone, gym, up to three confirmed participants and top-level focus names. Full notes and nested focus details stay inside the app. Upcoming plans remain visible only to their host and accepted guests. Apply `restore_session_invitation_previews` after `follows_and_private_invitations` to keep the backend response compatible with the published preview website.

Session editing supports **Add another time**. The first date and time updates the existing session and keeps retained guests’ RSVPs; added times create independent sessions with the edited details and guest list. Duplicate times are blocked. If saving stops partway through, the editor shows what was saved and retries only the remaining sessions.

Hosts can also tap **Edit session** in the training details header after opening a session from Home. It opens the same editor as the Training tab for sessions that haven't been completed. This client change requires a new iOS build.

The editor shares the creation form's title input, compact expandable calendar, time chips/custom-time wheel, field layout, location search, focus checklist and friend rail/search. The calendar opens on the saved date; picking another day moves that session and **Add another time** still creates separate sessions. Existing session titles are loaded verbatim. See [session editor checks](docs/session-editor.md). Requires a new iOS build.

Live UI models start empty. Sample records and photos require explicit preview mode; Release/TestFlight builds exclude the sample photo catalog and demo tools. CI inspects the archived app's asset catalog to enforce this.

Open `IntentionalTrainingNotes.xcodeproj`, select `IntentionalTrainingNotes`, and run on iOS 17 or later. The installed app renders the shared screens in `Prototypes/MatMind/`, backed by live services in `MatMind/`. Debug builds also offer **Preview without signing in** on Welcome, with isolated sample data.

**UI-only quick-log mock:** choose the **QuickTrainingLogMock** Xcode scheme to open Activity immediately with seeded data. Its state selector and Reset let you try quick logs, host/guest completion and an unstarted plan without sign-in or database calls. See [mock instructions](Prototypes/README.md#quick-training-log-ui-mock).

**Quick training logging is deployed.** Migration [`20261105212524_quick_training_log.sql`](supabase/migrations/20261105212524_quick_training_log.sql) was applied to the Mat Mind project. Live accounts enable the strip and private quick logs when their next snapshot includes the feature fields. Use the regular **IntentionalTrainingNotes** scheme and refresh/restart the app for real data; **QuickTrainingLogMock** continues to use isolated seeded data.

The welcome screen offers Continue with Google and Continue with Apple. Provider setup is described in [Google sign-in setup](docs/google-sign-in-setup.md) and [Apple sign-in setup](docs/apple-sign-in-setup.md). Backend migrations and functions are deployed; see [deployment and validation](docs/mat-mind-v2-deployment.md) for configuration and acceptance checks.

Previous local training data is available only through **Settings → Export → Export local sessions**, from Welcome or Profile. Legacy records are not imported into social sessions, photos or streaks. Goals are the one exception: **Goals → Import** reads that export file and brings over active goals with their task names, notes, links and photos (on the device only; sessions and reflections stay in the export).

After accepting a shared goal, you receive an in-app notification and a push when its owner changes the title, notes, links, photos or parts. Tapping either opens that shared goal. Unchanged saves stay quiet; pending, declined and blocked recipients receive no update alerts. Push follows your notification settings. The `goal_update_notifications` backend migration is deployed; the updated iOS client still needs to ship for goal notification display and navigation.

After commenting on a memory, you receive an in-app notification and a queued push for every new comment from someone else on that memory, including its author and people you do not follow. Each comment produces one alert per recipient; an @mention takes the place of the ordinary comment alert. Blocks and current post access still apply, and push follows your notification settings and iOS permission. The `comment_thread_notifications` backend migration is deployed and works with the existing app.

The Silverback app icon and logo come from `assets/brand/`. The production bundle identifier, existing sign-in callbacks, and stored-data identifiers retain their original values for compatibility. The `MatMindPrototype` scheme installs a separate **Mat Monkey Proto** app for reviewing the shared design.

The next production build is **1.1 (4)**. The Xcode project, schemes and source module identifiers keep their existing names; both installed app labels and wordmarks use **Mat Monkey**. Store/TestFlight listing names and Google's OAuth consent name are managed separately in App Store Connect and Google Auth Platform; set those display names to **Mat Monkey** while retaining the existing app and OAuth client IDs.

**Home-screen widgets:** first-time members get the widget preview and **Show me how** instructions directly after profile setup, followed by the monthly monkey-stamp preview. **Got it**, **Maybe later**, or a widget swipe continues to stamps. On the final stamp step, **See my stamps** finishes setup and opens **Stats → Activity**; **Maybe later** or a swipe finishes on Activity, where contact suggestions can populate after system permission. Both introductions are remembered per account and do not repeat later. This client change requires a new iOS build. The `MatMonkeyWidgets` extension (embedded in the IntentionalTrainingNotes app) adds **Your rhythm** and **Next session** in small and medium Home Screen sizes, plus inline, circular and rectangular Lock Screen sizes; see [DESIGN.md › Home-screen widgets](DESIGN.md#home-screen-widgets). The app shares a snapshot through the App Group `group.com.tienmai.intentionaltrainingnotes`, so enable that App Group for both `com.tienmai.intentionaltrainingnotes` and `com.tienmai.intentionaltrainingnotes.widgets` (automatic signing registers it on first build). Keep the extension's `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` equal to the app's when bumping a build. See [Lock Screen setup, device checks and Android status](docs/lock-screen-widgets.md). Widgets never write data: Log training opens the app's existing Quick Log, and every other tap opens an existing screen through `matmind://widget/…` links.

```sh
xcodebuild -scheme IntentionalTrainingNotes -destination 'platform=iOS Simulator,name=iPhone 17 Pro' test
```

## Design system

The design system for **Mat Monkey**, a friendship-first social app for the Jiu-Jitsu community: plan training with partners, share a photo after you roll, and keep **weekly friendship streaks**. Warm, playful, and soft, not a fitness dashboard.

> **Start with [`DESIGN.md`](DESIGN.md).** It is the full specification and the source of truth.

## What's inside
| Path | Contents |
|---|---|
| [`DESIGN.md`](DESIGN.md) | Complete spec: tokens, voice, visuals, components, screens, guardrails |
| [`.claude/skills/mat-monkeys-design/SKILL.md`](.claude/skills/mat-monkeys-design/SKILL.md) | Agent skill for Claude Code: core rules and guardrails |
| [`.claude/design-system-spec.json`](.claude/design-system-spec.json) | Machine-readable tokens and component parameters |
| [`styles.css`](styles.css) | Global entry point (imports the token files) |
| [`design-system/tokens/`](design-system/tokens) | CSS custom properties: colors, typography, spacing, fonts |
| [`design-system/tailwind.config.js`](design-system/tailwind.config.js) | Tailwind preset mapped to the tokens |
| [`design-system/components/`](design-system/components) | React primitives with `.d.ts` contracts and usage notes |
| [`guidelines/`](guidelines) | Foundation specimen cards |
| [`ui_kits/app/`](ui_kits/app) | Interactive prototype (`index.html`) and IA/journeys (`flows.html`) |
| [`assets/brand/`](assets/brand) | The Silverback logo: mark, one-color mark, app icon (SVG + 1024 PNG), lockup |
| [`assets/`](assets) | Fonts, Lucide icons, sample photos |

## At a glance
- **Colors:** Paper `#FAF6EF` · Ink `#1D1B18` · Coral `#FF5C39` (primary) · friend hues sun, mint, sky, plum · Flame `#FF7A1A` for streaks
- **Type:** Bricolage Grotesque (display) · Archivo (body) · JetBrains Mono (codes)
- **Shape:** pill buttons, 22–28px cards and photos, soft shadows
- **Logo:** the Silverback, a geometric gorilla head with a coral brow band, next to the lowercase "mat monkey." wordmark
- **Signature:** the streak belt, athletic-tape labels, ticket-stub sessions, tied avatars

## Components
Button, IconButton, Icon, Logo · Input, Select, Checkbox, Radio, Switch · Belt, Avatar, AvatarStack, StreakBelt, Badge, Tag, Card · Tabs, TabBar · Dialog, Toast, Tooltip

## Use it
```html
<link rel="stylesheet" href="styles.css">
<button style="background:var(--accent);color:var(--text-on-accent);border-radius:var(--radius-pill)">Plan a training</button>
```
```js
// tailwind.config.js
module.exports = { presets: [require('./design-system/tailwind.config.js')], content: ['./src/**/*.{html,js,jsx,tsx}'] };
```

## Credits
Fonts from Google Fonts (OFL). Icons: Lucide v0.454.0 (ISC). Sample photos: Unsplash (Unsplash License). Logo: the Silverback mark (`assets/brand/`), paired with the "mat monkey." wordmark; see `DESIGN.md` §5.1.

## Regression tests

Calendar sync is configured for the existing production iOS Google client. Google Cloud consent/verification, device acceptance and distribution remain release steps; see [Google Calendar setup](docs/google-calendar-setup.md).

Changes to Activity logging, Profile training rhythm, attendance, RSVP or publishing must follow the [quick training log regression guide](docs/quick-training-log-regression.md). It includes native checks, protected invariants and the current UI acceptance checklist. The SQL suite is included in `scripts/test-database.sh`.
## Profile training heatmap

Stats → Progress shows the 17-week **Your rhythm** heatmap followed by technique hit charts when hits have been logged. The Weekly/Monthly session chart and period summary card are removed. Past hosted/joined sessions fill a day even without a shared photo. Your rhythm is read-only on all backends, including those with quick logging enabled; tapping a day or week does not open a sheet. See the [regression guide](docs/profile-heatmap-regression.md).

### Technique stats

The **Stats** tab retains the person icon. Below **Your rhythm**, each technique with saved Quick Log hits gets a daily line chart: this week in coral through today, last week dashed, plus both weekly totals. Unused presets stay hidden. Hits use the selected log date and remain private to the account; the server syncs the technique list and per-log counts so they survive reinstall and appear on the member’s other devices. Each upgraded install first performs an additive legacy-cache merge: missing counts can fill untouched logs, while newer server edits and explicit clears win. Without saved technique hits, the existing monkey peeks behind an index card with a **Log hits** action that opens today’s Quick Log sheet. The first saved hit replaces it with the charts.

To preview: run **QuickTrainingLogMock**, then choose **Mock data → Technique stats**. This opens Stats with two weeks of sample technique hits. Choose Quick logs to test real counting in the preview, save a technique, and open Stats → Progress.

## Android

The native Kotlin/Compose client is in [`android/`](android/README.md). It is synchronized with iOS main through `858c7a09`; see the [behavior mapping and verification](docs/android-main-parity.md). Local goals and techniques stay account-scoped on the device. Staging migration history and device/account setup are documented under `docs/android-*`.
