# Mat Monkey: 60-second Instagram promo

A 1080×1920 (9:16) Reels video covering Mat Monkey's main features, built from the real app screens
and the design system (`DESIGN.md`, `styles.css`, `assets/`). It runs at 30 fps, has an original
soundtrack and doesn't rely on voiceover: the headlines carry the story for people watching muted.

| File | What it is |
|---|---|
| `out/mat-monkey-promo.mp4` | Final video with the marimba groove and UI sound effects |
| `out/mat-monkey-promo-anime.mp4` | Same cut with a fighting-anime style score: double-time drums, distorted guitars, racing strings, brass, taiko hits on every cut, a lead-guitar theme, plus shamisen and flute. Original melodies, not taken from any show |
| `out/mat-monkey-promo-effects-only.mp4` | Same cut with UI sounds only, so you can add a trending track inside Instagram |
| `out/cover.png` | Reel cover frame (3.6s) |
| `index.html` + `scenes.js` + `lib.js` | The animation. Open it through a local server to watch it live |
| `music.py` | Synthesizes the 120 BPM soundtrack and the effects from the page's cue list |
| `render.mjs` | Frame-accurate renderer (Playwright → ffmpeg) |

## Storyboard

Scene cuts land on bar lines (120 BPM, 2s per bar). Each scene has a flat brand ground, a chip and a
two-line headline that changes halfway through, over one phone that stays on screen.

| Time | Scene | Ground | Headline | On the phone |
|---|---|---|---|---|
| 0–4s | Hook | sun-400 | Rolls are better with friends. | Three training polaroids slam in on the beat, tape labels with gyms, then the lockup |
| 4–16s | Plan a training | coral-100 | Pick a day. Invite your crew. → Your crew gets the invite. | Rename to "Saturday rolls", pick Sat 28, 12:15 PM, invite Sarah, Alex and Kenji, **Send invites to 3**. Whip to Sarah's phone: Notifications → Invites → View details → **Accept** ("You're in. See you on the mat.") |
| 16–26s | Notes | sun-100 | Write down what clicked. → Share it with your partners. | Goal "Knee cut passing", typing a third note, share sheet, pick Sarah and Kenji, **Share with 2 partners**. Whip to Sarah: "Dani Alves shared a goal with you" → **Add to my goals** |
| 26–36s | Quick log | ink-900 | Trained today? One tap. → Then count what landed. | This week strip: tap Thursday, "Training logged · Undo", **Log techniques** → Armbar ×2, Back take ×1, "Saved to Stats", Done. Drifts down to the Saturday plan under Coming up |
| 36–46s | Crew activity | mint-100 | See your crew's training. → Cheer on every roll. | Feed posts with tape labels, focus tags and tied avatars; double-tap like with heart burst; like a second post |
| 46–54s | Open mats | sky-100 | Who's going to open mat? → See who's coming. Join in one tap. | Open mats in town card → Sunday open mat details, Who's coming avatars drop in, **Join open mat** → You're going |
| 54–60s | End card | sun-400 | Show up. Train together. | Lockup, five feature chips, "Link in bio", `mymatmonkey.com` |

All copy follows the voice rules (sentence case, verb-first buttons, no emoji, no stats or
rankings) and reuses in-app strings where they exist.

## Posting tips

- **Caption idea:** "Plan the roll, invite the crew, log it in one tap. Mat Monkey keeps your training partners close. Link in bio."
- Keep the cover frame (`out/cover.png`) so the grid shows the headline and lockup.
- Instagram's caption and buttons cover the bottom-left and right edge; key UI sits in the middle band.
- For reach, post `mat-monkey-promo-effects-only.mp4` and add a trending track in Instagram's editor at about 15–20% volume.
- Don't bake commercial songs (anime openings included) into the file: Instagram mutes or blocks them, and
  business accounts can only use the royalty-free library. If an official song is in your account's music
  library, add it inside Instagram on top of the effects-only cut instead.

## Re-render

Requirements: Node with Playwright and Chromium, ffmpeg, Python 3 with numpy.

```sh
# from the repository root
python3 -m http.server 8765 --bind 127.0.0.1 &
node marketing/instagram-promo/render.mjs marketing/instagram-promo/out --workers 3
```

Watch it live at `http://127.0.0.1:8765/marketing/instagram-promo/index.html` (add `?t=20` to start
at 20s, or `?still&t=20` to freeze a frame). Rendering takes a few minutes; the temporary segments
folder it prints can be deleted afterwards.

To change copy, edit the headline arrays and screen markup in `scenes.js`; timings are the numbers
in each scene's `render…` function and `TAPS` list (seconds into the scene). `build_icons.py`
regenerates `icons.js` if you need more Lucide glyphs from `assets/icons/`.

## Notes

- The people, gyms and posts are sample data from the design prototypes; photos are the Unsplash
  set in `assets/photos/` (`media/` holds two avatar crops from them). Swap in real community photos
  before a paid campaign.
- `mymatmonkey.com` is the domain the app's share links use. Change the end card if you'd rather
  point somewhere else.
