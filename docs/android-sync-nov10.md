# Android parity audit — November 10

Pinned iOS main: `d489277d5b21df8f418079eedebb083a368ed261`.
Window: November 9, 2026 06:40:32 UTC to the pinned cutoff at November 11, 06:33:09 UTC (November 8, 10:40 p.m. through November 10, 10:33 p.m. Pacific).
Verified Android source: `47a4eda86ae20c64743d4371e21a1c032956c127`.
Android baseline: `127d1273743d766d06bbdb183ecf943243dc6f9c`, existing draft PR #147. Main was merged into an isolated checkout; the original iOS working tree was preserved.

## Behavior mapping

| iOS change in window | Android result |
| --- | --- |
| Open mats submissions/review, one-offs and amenities (#182–#188 and follow-ups) | Replaces Coming soon with city-filtered compact lists; location-first form, weekly/one-off date, session-style start presets, derived two-hour end, gi/no-gi and icon amenities. Account-local durable draft and command receipt; creator feedback before editing/resending; admin-only review entry; approve/send back, attendance confirmation and host unpublish. Gym name is the title. Attendee avatars and full list use the server-filtered limited profiles. |
| Open mat notifications | Every open mat kind routes to details or review. Quiet Android city alerts recheck live status before delivery; foreground alerts use the same quiet channel and preserve the supplied title. Session-cancelled alerts open training details and show cancelled state. No alert switch or Fix and resend notification action. |
| Recurring training (#189) | Inline Repeat row: off, weekly, fortnightly and optional end. One starting day; switching off restores multi-select. Frozen schedule and durable receipts preserve retries; only the server generates occurrences. Host can stop future repeats after confirmation; independent occurrence edits remain. |
| Week browsing and older-week logging | Previous/next week, Today, swipe, disabled future days, planned-session reminder and daily quick-log counts. Any eligible past/current day adds a private log immediately. Three-second Undo window resets on each addition; repeated Undo walks backward. Switching tabs dismisses Undo. Removal also waits for a pending create. |
| Crew plans (#178–#181) | Followed hosts' future open plans appear under Open from your crew. Joined plans move to Coming up. Tickets show host avatars; RSVP actions remain in details. The old started-session Activity prompt is removed when quick logging is enabled; the legacy details link remains available on older snapshots. |
| Photo/post comments | Read-only photo discussions above photos, no repeated opening author, one post composer pinned at the bottom, saved-comment reveal and success feedback, expanded feed comments with a single wrapped author/body preview. Caption edits show success. Photos already use independent asynchronous downloads; cancellation and account checks are preserved through decoding. |
| Share glyph/action | Updated shared outlined arrow asset. Attendees get the story action next to comments. Android exports a static image through the native share sheet; iOS animated video export predates the audited window and remains a platform difference. |
| Weekly/monthly technique charts (#176) | Current/previous calendar-month buckets, varying month lengths and no future points, alongside weekly comparisons. |
| Empty profiles and daily counts | Empty profiles retain the monthly stamp calendar; stamped days show session counts. The Android rhythm widget already showed only the monthly total and did not expose daily labels/counts. |
| Account/Roll call cleanup | Removes nonmember invitations and introductory privacy paragraph. Settings has ordinary actions, local-training export and existing confirmations above navigation; no Stats reminder dot was present on Android. |
| UIKit sheets, font fix and simulator CI | SwiftUI/UIKit-specific implementation details; Android uses native Compose navigation/dialogs. Main's iOS sources and shared backend changes are retained. |

This audits the requested two-day window. Apple sign-in, Google/device calendar-provider sync, product telemetry and animated story video export were introduced before the window and are not verified Android ports here.

## Verification

All baseline Gradle tasks passed on JDK 21.0.9 with the pinned Gradle 8.13 wrapper and strict dependency verification. Model/network/data: **76/21/11 tests, 108 total, zero failures/errors/skips**. The app JVM task is NO-SOURCE and excluded. The full local PostgreSQL 17 regression suite and all **34 notification-worker tests** passed. Generated tokens and whitespace checks passed.

Lint: **zero errors, 22 warnings** (`UnusedAttribute`: 1, `GradleDependency`: 1, `ModifierParameter`: 1, `ObsoleteSdkInt`: 1, `IconLauncherShape`: 1, `UseKtx`: 14, `HardcodedText`: 3). No suppressions or dependencies were added. The framework instrumentation runner emits three deprecation warnings. iOS builds were not run in this Linux environment; no Swift source was edited during the port.

Initial setup/build attempts exposed the missing JDK compiler and a contact-screen syntax error; both were fixed before the passing build. The merged open-mat worker tests initially lacked a mock for the Android branch's delivery receipts; all 34 now pass. Earlier logs are retained separately from final passing evidence.

## Staging

Project `kwqqglnpoqresgqttkbr` only. Reused five exactly hash-matched telemetry/friend-plan migrations. Applied the seven tested source migrations for open mats and recurring training, with source hashes and actual remote version mappings retained in the deployment record. Notification worker v4 is deployed, preserving worker-secret authentication and the previous JWT setting. Both live open-mat and recurring-training SQL regressions passed inside rollback transactions. Cleanup confirmed zero auth users, sessions, open mats, series, notifications and outbox rows. The hourly recurring-training job is enabled and has a succeeded run. Security advisor categories are unchanged from the pre-deployment read. Production was not changed.

## Remaining acceptance

Direct staging Auth HTTP access is blocked by this environment's outbound proxy (403 CONNECT). No signed-in end-to-end Android claim is made. The staging terms URL and Firebase settings remain unconfigured. A configured Google web client ID does not prove device login. Recent-API permissions, camera/share destinations and a real lock-screen widget host still require configured-device acceptance. Keep PR #147 as a draft.

## APK and signing

Installable staging APK: `Mat-Monkey-staging-d489277d.apk`, 48,075,418 bytes. Package `com.tienmai.matmonkey.staging.debug`, version 0.1.0 (1), minimum API 29, target API 36.

- APK SHA-256: `6e66227d449c3ea642e1d7be496c62d25f5eb1231d6ac0c5aef99ecb5e504c09`
- Certificate SHA-1: `90:5C:BD:33:CB:86:22:77:F3:39:09:BC:65:DE:00:08:E8:4A:43:9B`
- Certificate SHA-256: `38:08:64:67:A2:88:D2:59:CF:E6:14:F0:FC:B4:D2:87:0C:34:69:F4:89:DB:27:5A:F2:46:17:A3:16:A7:E6:02`

APK signature verification and 16 KB ZIP alignment passed. Both bundled 64-bit native libraries have 16 KB ELF LOAD alignment. The old debug signing key was unavailable; the new key is retained in the persistent tooling directory outside source and is excluded from artifacts. A differently signed prior APK cannot be updated in place. Preserve device-local notes before considering an uninstall, and register the new package/certificate pair for Google OAuth. No optimized release was produced: release policy URLs/signing are not fully configured.

## Device evidence

The full class-filtered run passed **14/14 tests**, with zero failures, errors or skips, on Android 10/API 29 x86_64 under software emulation (390×844, density 160). Large-text fixtures use 1.3× font scale. This full run used Android source `8354cffb00cf3ff830cd56999829d7c8899b82d2`; the subsequent optional-city-lookup guard has additional JVM regression coverage, and the affected open-mat list check passed again (1/1) on final Android source `47a4eda86ae20c64743d4371e21a1c032956c127`.

The suite exercised previous-week logging, repeated Undo and Today, weekly/fortnightly/off controls, open-mat list selection, empty profile calendars, saved-date selection, monthly paging/large text, a physical upcoming-card swipe, Follow/Unfollow, read-only rhythm, author/comment/photo order, native video thumbnails and full-duration compression of an oversized two-second clip. These are non-exported debug fixtures using production Compose components plus real Room/codec behavior. They do not bypass authentication or establish signed-in staging acceptance.

The first unfiltered device attempt spent its time scanning dependency classes in the APK and was stopped before execution; a System UI ANR was also dismissed on the isolated emulator. Selecting `com.tienmai.matmonkey.ParityRuntimeTests` explicitly avoided that scan. The passing full-run XML and raw log are retained separately from that aborted attempt.

![Previous-week logs](images/android-sync-d489277d/older-week-logs.png)

![Open mat list](images/android-sync-d489277d/open-mat-list.png)

![Repeat controls](images/android-sync-d489277d/repeat-row.png)

![Empty stamp calendar at large text](images/android-sync-d489277d/empty-stamp-calendar.png)

All 15 captured screenshots are included with the verification evidence. The delayed-city regression preserves edits made while geocoding runs, respects a manually entered city, rejects a result for a different gym and checks the current account/gym before applying board results. Live provider availability remains a configured-device acceptance item.

## Evidence bundle

The delivered `Mat-Monkey-verification-d489277d.zip` contains raw JVM/device XML, passing build/device logs, earlier failed/aborted logs, all screenshots, APK/signing/alignment metadata, the 53-commit source inventory and staging rollback/deployment evidence. No signing keys or local client configuration are included. Machine-readable results are in [the validation record](android-sync-nov10-validation.json).
