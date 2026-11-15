# App Store preview video

A 29.5-second App Store app preview, recorded from the real SwiftUI screens running
on the sample data in **MatMindPrototype**. It needs no sign-in and no backend.

## What it shows

`MatMonkeyAppPreviewUITests/AppPreviewTour.swift` taps through the app's main journeys:

1. **Activity**: friends' training memories.
2. **Plan a training**: pick a day two days ahead at 7:30 PM, invite Sarah and Alex, then **Send invites to 2**.
3. **Session page**: Sarah and Alex accept live (in-app toasts).
4. **Training › Past › Complete & Share** for yesterday's *No-gi open mat*: **Take photo**, pick a photo, then **Complete & Share**.
5. **Celebration**: this week's friendship streaks tick up.

The `--app-preview` launch argument (`Prototypes/MatMind/App/AppPreviewTour.swift`) loads
the regular sample data with dates moved next to today, and answers the what's-new sheets
so nothing covers the recording. It only exists in the prototype target.

## Record it on a Mac

Requires Xcode 26 and ffmpeg (`brew install ffmpeg`).

```sh
scripts/record-app-preview.sh
```

The script picks the largest available iPhone simulator (Pro Max first). It sets the
status bar to 9:41 with full battery, records the screen while the UI test runs, and
keeps the part between the test's `start` and `end` marks. If that part runs over
29.5 seconds, the script speeds it up evenly to fit. Results go in `build/app-preview/`:

| File | Use |
|---|---|
| `mat-monkey-app-preview.mp4` | Upload this one |
| `raw-recording.mov` | The untrimmed simulator recording |
| `AppPreviewTour.xcresult` | Step screenshots and any failed steps |

Each step is best effort. If a label changes, the test reports the failure and carries
on, so check the video before you upload it. Choose a device with `SIMULATOR_ID=<udid>`.

To re-encode an existing recording (this also works on Linux):

```sh
scripts/encode-app-preview.sh raw-recording.mov out.mp4 START_SECONDS END_SECONDS
```

Output spec: 886 × 1920 portrait, 30 fps constant, H.264 High at about 10 Mbps, and a
silent stereo AAC track (256 kbps, 48 kHz), between 15 and 30 seconds long. This size is
accepted for the 6.9" and 6.5" iPhone preview slots. Set `WIDTH=1080 HEIGHT=1920` for 5.5".

## On GitHub Actions

`.github/workflows/app-preview.yml` runs the same script on macOS. Start it with
**Actions › App Store preview video › Run workflow**, or by pushing to the branch it
watches. Then download the **mat-monkey-app-preview** artifact.

## Upload

In App Store Connect, open the app version, then **App Previews and Screenshots** and
**iPhone 6.9" Display**. Drag in `mat-monkey-app-preview.mp4`, then pick a poster
frame (the celebration or the Activity feed work well). Apple allows up to three
previews per size.

Guideline 2.3.4 requires previews to show footage captured from the app itself. These
are the shipped screens with sample people and Unsplash sample photos, which are free
for commercial use.
