# Mat Monkey Lock Screen widgets

The iOS `MatMonkeyWidgets` extension offers Your rhythm and Next session in
inline, circular and rectangular Lock Screen sizes, alongside the existing
small and medium Home Screen sizes. Requires a new app build; this change
does not place a widget on an installed phone automatically.

## Add on iPhone

1. Install and open the updated app, then sign in to populate the shared snapshot.
2. Touch and hold the Lock Screen and choose **Customize → Lock Screen**.
3. Tap the widget area below the clock, select **Mat Monkey**, and choose
   **Your rhythm** or **Next session**, circular or rectangular.
4. For the inline version, tap the date area above the clock and select Mat Monkey.
5. Tap **Done** to save.

The onboarding widget guide focuses on the Home Screen route; this document retains
the separate Lock Screen setup and verification steps.

## Behavior

| Widget | Display | Tap |
| --- | --- | --- |
| Your rhythm | Days trained this month | Stats → Progress |
| Next session | Day/time, or Now/Cancelled; rectangles also show the title | Session details |
| No upcoming session | Nothing planned yet / Plan a training | Plan a training |
| Signed out / missing snapshot | Sign in | App home/sign-in |

Existing providers handle day/month rollover and session start/end boundaries.
Your rhythm counts days with at least one quick log this month. Multiple logs
on the same date count as one trained day. Planned and attended sessions do not
contribute; accounts without Quick Log show zero.
Rectangles replace their secondary line with **As of …** when data is stale;
circles show **Cached** (or **Cancelled**). Inline stale data has a cloud-off
glyph. VoiceOver includes the stale timestamp in all three layouts. Session
details and training counts are privacy-sensitive and follow system redaction.
The system chooses Lock Screen colors to suit the wallpaper. Widgets only read
the shared App Group snapshot and open existing app destinations.

## Device acceptance

Use Xcode on macOS to build and test `IntentionalTrainingNotes` and its embedded
widget extension. Existing `WidgetSnapshotTests` cover counting, month rollover,
session selection and deep links shared with these new layouts.

- Add both widgets in all three Lock Screen sizes. Verify gallery previews,
  real account data, legibility on light/dark wallpapers and larger text.
- Tap each size: rhythm opens Stats, a session opens its details, an empty
  session widget opens the planner, and a signed-out widget opens the app.
- Check fresh account (zero sessions), missing snapshot and sign-out. Confirm
  sign-out clears account data on both Home and Lock Screens.
- Test with Lock Screen widget privacy restricted, on a locked device, and
  after unlocking. Verify sensitive content follows system redaction settings.
- Check stale data after six hours, a live session, the next session after
  an end boundary, and month rollover. Cancellation rendering exists, though
  the current app bridge omits cancelled sessions from its snapshot.
- Run VoiceOver across each size. Check counts and time labels are spoken
  clearly and the stale caption is included.
- Confirm the existing Home Screen layouts and Log training action still work.
- Open onboarding → Show me how. Confirm the three Home Screen cards and
  Got it are reachable by scrolling, including at larger text sizes.

## Android

The native Android app and its existing Your rhythm and Next session providers
are on `codex/android-main-parity`, rather than this iOS branch. Port this change
there using `.agents/skills/ios-to-android-sync/SKILL.md`. The iOS WidgetKit
implementation cannot run on Android. Lock Screen widget availability also
depends on the device and OS; the Android implementation must support eligible
Lock Screen widget hosts and provide Home Screen instructions where no Lock
Screen host is available. Android support has not been implemented or verified
by this iOS change.
