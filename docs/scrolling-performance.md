# Scrolling performance

Opening Activity previously combined eager construction of off-screen posts, synchronous photo reads during SwiftUI rendering, and a full main-thread model rebuild for every completed download. The updated client uses lazy Activity rows, reserves the known gallery height, prepares downsampled photos away from the main thread and caches prepared images and video posters. The decoded cache is limited to 48 MiB and 160 entries; avatars use a 256-pixel thumbnail, while feed photos allow 1400 pixels on their longest edge. NSCache can evict images under memory pressure.

Each download still appears immediately. File writes run off the main thread and access is checked again after writing. Completions update the affected avatar, session or post media; shared reference downloads update shared goals. They preserve comments, local edits and calendar/widget state. Account changes clear the prepared-image cache, and revoked paths are evicted. Download concurrency, retries and access checks retain their existing behavior.

## Native validation

Run on macOS with Xcode and an installed iPhone simulator:

```sh
xcodebuild -scheme IntentionalTrainingNotes -destination 'platform=iOS Simulator,name=iPhone 17 Pro' CODE_SIGNING_ALLOWED=NO -parallel-testing-enabled NO test
```

The app test target includes coverage for thumbnail sizing, shared image preparation, per-size caching, revoked paths, cache clearing and retries. Download regression tests cover bounded concurrency, incremental display, overlapping loads, failed downloads, revoked access, saved session photos, gallery order and preserving comments/local edits while photos finish.

## Device profiling

Use a physical iPhone and a Release build, with the same account/feed for the before and after recordings. Record the device model, OS version and feed size. Use Instruments' Animation Hitches and Time Profiler to compare the first 10 seconds of scrolling immediately after a process launch with scrolling after loading settles. Repeat with Network Link Conditioner enabled and with several photos and a large video in the feed. Record hitch time, longest main-thread stalls and peak memory; this source change has no measured frame-rate result yet.

- Verify placeholders retain gallery height as the first and subsequent images arrive, including out-of-order gallery downloads. Check larger Dynamic Type and comment expansion.
- Scroll down and back up: images and video posters should reuse prepared results; videos play only after tapping.
- While downloads are suspended, like a post, expand comments, and use Quick Log/Undo. Photos must appear without resetting those states. Follow the existing quick-log regression guide for the full logging checks.
- Sign out during a download, switch accounts, replace an avatar and revoke access during loading. Old downloads must not reappear, and old private files must be removed.
- Recheck Training, profile avatars, post detail, reference photos and Share to your story because they use the shared image view.

The download-path cache remains scoped to the current app session. A persistent disk cache and visibility-based download prioritization are separate follow-up improvements.
