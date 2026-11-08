# Quick-log week slider

The shared native `TrainingWeekCard` uses page-style `TabView` only on Activity. Its history-sheet layout stays unchanged. Paging covers the same 17 weeks as loaded quick-log history plus 52 future weeks. No backend changes are required.

## Device acceptance checks

Run the **QuickTrainingLogMock** scheme, or use a live account with quick logs enabled.

1. On Activity, touch a date and drag left slowly. The next Monday–Sunday week should follow the finger and snap into place on release, with **Next week** above it. Drag right to return; repeat through multiple weeks. A cancelled or completed drag must not create or remove a log, including drags starting on a count badge.
2. Swipe vertically over the strip to scroll Activity. Tap an elapsed day without dragging: it should add exactly one log. Tap its count badge to remove one; verify Undo and optional technique logging still work.
3. Browse an older week, log a date, and verify its badge and techniques belong to that date. Change weeks: the old technique follow-up should disappear. Return and verify the log remains.
4. In a future week, verify dates cannot log and existing planned-session badges still appear. Arrows should page one week at a time. **Back to this week** should reset the strip. The previous arrow should disable at -16 and next at +52.
5. Check a week spanning a month/year boundary; the date range must identify both ends correctly. Check around local daylight-saving transitions: every page must still run Monday–Sunday without duplicate or missing dates.
6. While browsing another week, open **Log training** from the widget. Activity should show this week and log today, with its follow-up visible.
7. At narrow phone widths and larger text sizes, verify Sunday/count/calendar badges are not clipped. With VoiceOver, use the labelled previous/next controls and return control; day logging and removal must remain separate actions. With Reduce Motion, arrow and return actions should not animate.
8. Open an older week from Stats → Your rhythm and verify its existing single-week sheet remains unchanged.

## Build validation

On macOS with Xcode, run the repository's existing checks:

```sh
xcodebuild -scheme MatMindPrototype -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
xcodebuild -scheme IntentionalTrainingNotes -destination 'platform=iOS Simulator,name=iPhone 17 Pro' CODE_SIGNING_ALLOWED=NO -parallel-testing-enabled NO test
```

Native build and gesture checks require Xcode and an iOS simulator/device. The Linux editing environment has neither `xcodebuild` nor `xcrun`; device acceptance checks above remain pending.
