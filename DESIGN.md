# DESIGN.md — Mat Monkey Design System

> **Source of truth.** Future Claude (and human) sessions should read this file first. When this file and any other doc disagree, this file wins; when this file and the token CSS disagree, the CSS in `design-system/tokens/` wins and this file should be updated.
>
> Version 1.7.0 · Last updated 2026-11-12

## Contents
1. Product
2. Repository map
3. Tokens
4. Content & voice
5. Visual foundations
6. Components
7. Iconography
8. Screens & journeys
9. Guardrails
10. Working with this system (for Claude)

---

## 1. Product
**Mat Monkey** is a mobile-first social app for the Jiu-Jitsu community. Its job is to get training partners to **show up and train together in real life**: connect with partners (instant QR), plan sessions as easily as inviting a friend to hang out, share a photo memory after training, see friends' sessions, and keep **weekly friendship streaks**. Think Strava meets a close-knit academy: less competitive, more playful, focused on friendships.

One product surface: the **iOS/Android app** (390pt, light-first). Four tabs (Activity, Training, Goals, Stats) and a center **Plan a training** button.

### Following and session invitations
Scanning a code and tapping Follow create the same mutual training-partner connection immediately, with no approval. Both people can see each other's activity, invite each other to train, and explicitly share notes and goals. Personal notes stay private until shared. Unfollowing removes the connection for both people; it does not block them or erase shared training history.

An invitation shows the host, the session title and the venue, with View details. Accept and Decline appear only on the full session page. View details opens the date and time, description, focus outline and guest list before answering. Viewing leaves the RSVP pending. Saved session photos and comments stay with the host and accepted guests until the memory is published; participant contributions then follow its shared post audience. Upcoming sessions appear only for the host and accepted guests; following alone does not grant invitation details. The one exception is a plan the host opens to their crew (link-visible): the host's training partners see it under **Open from your crew** in Activity and can open its details to join.

### Delete past planned training
In past planned-session details, the organizer sees a 44pt trash icon beside Edit and Share. It opens **Delete planned session?**, with destructive **Delete session** and **Keep session**. Explain that the plan comes off the relevant participants' schedules and other repeat dates stay saved. Disable repeat taps while saving. Close details only after success; a failed request leaves the plan available to retry. Guests cannot delete the plan.

### Delete completed training
The host sees a 44pt trash icon beside Share in completed session details. It opens **Delete completed session?**, with destructive **Delete session** and **Keep session**. Explain that the session, everyone's photos, videos, comments and shared memory are permanently deleted, including its training-history and streak credit. Disable repeat taps while saving. Return to the previous screen only after success and show **Session deleted**; a failed request leaves the session available to retry. Other participants cannot delete the session. Independent quick logs and other recurring dates remain.

### Sources & provenance
- Product brief pasted by the user (vision, 8 screens, 3 journeys, MVP constraints). No codebase, Figma, or brand files were provided. This is an original direction.
- **Logo: the Silverback** (adopted v1.1.0). A geometric gorilla head with a coral brow band, paired with the lowercase wordmark "mat monkey." in Bricolage Grotesque 800 with a coral period. Files live in `assets/brand/`; rules in §5.1. **Mat Monkey** is the product name as of design-system v1.2.0. Existing bundle identifiers, callbacks and storage keys (including `matmind.hasCompletedOnboarding` and `matmind.reflection.reminder`) retain their original values so existing installs, links and sign-in continue working.
- Fonts (Google Fonts, self-hosted in `assets/fonts/`): **Bricolage Grotesque** (display), **Archivo** (body), **JetBrains Mono** (codes/links only).
- Icons: **Lucide v0.454.0** (ISC), copied from `lucide-static` into `assets/icons/` and embedded in `design-system/components/core/Icon.jsx`.
- Photos: Unsplash (free license), 10 training photos in `assets/photos/`. Swap for real community photos when available.

## 2. Repository map
| Path | What it is |
|---|---|
| `DESIGN.md` | This spec |
| `README.md` | Short introduction |
| `.claude/skills/mat-monkeys-design/SKILL.md` | Agent skill: core rules and guardrails, loaded by Claude Code |
| `.claude/design-system-spec.json` | Machine-readable tokens, palettes, component parameters |
| `styles.css` | Global CSS entry point, `@import`s only |
| `design-system/tokens/` | `fonts.css`, `colors.css`, `typography.css`, `spacing.css`, `base.css` (CSS custom properties on `:root`) |
| `design-system/tailwind.config.js` | Tailwind preset mapped to the CSS variables |
| `design-system/components/` | React primitives (`.jsx` + `.d.ts` + `.prompt.md`), one preview `*.card.html` per group |
| `guidelines/` | Foundation specimen cards (HTML) |
| `ui_kits/app/` | `index.html` interactive prototype, `flows.html` IA & journeys |
| `assets/brand/` | Logo: `logo-mark.svg`, `logo-mark-mono.svg`, `app-icon.svg`, `app-icon-1024.png`, `logo-lockup.svg` |
| `assets/fonts/`, `assets/icons/`, `assets/photos/` | Webfonts, Lucide SVGs, sample photos |

## 3. Tokens
All tokens are CSS custom properties on `:root`. Use semantic aliases in UI code; use base ramps only when building new tokens.

### 3.1 Color — base ramps
**Paper & ink**
| Token | Value |
|---|---|
| `--paper` | `#FAF6EF` |
| `--paper-2` | `#F3ECE0` |
| `--paper-3` | `#E9E0D1` |
| `--white` | `#FFFFFF` |
| `--ink-900` | `#1D1B18` |
| `--ink-800` | `#2E2A25` |
| `--ink-700` | `#4A453D` |
| `--ink-500` | `#756E62` |
| `--ink-400` | `#9A9284` |
| `--ink-300` | `#BDB5A7` |
| `--ink-200` | `#DDD5C7` |
| `--ink-100` | `#EDE6DA` |

**Coral (primary)**
| Token | Value |
|---|---|
| `--coral-100` | `#FFE4DB` |
| `--coral-300` | `#FF9C80` |
| `--coral-500` | `#FF5C39` |
| `--coral-600` | `#EB4521` |
| `--coral-700` | `#C2350F` |

**Friend palette:** each friendship gets one hue and keeps it everywhere (streak belt, pair card, session ticket).
| Token | Value |
|---|---|
| `--sun-100` | `#FFF1C7` |
| `--sun-400` | `#FFC93C` |
| `--sun-600` | `#E0A100` |
| `--mint-100` | `#D6F5E8` |
| `--mint-500` | `#1FB27E` |
| `--mint-700` | `#0E7A55` |
| `--sky-100` | `#DCE6FF` |
| `--sky-500` | `#3E6BFF` |
| `--sky-700` | `#2347C4` |
| `--plum-100` | `#EDE3FF` |
| `--plum-500` | `#8D63F0` |
| `--plum-700` | `#5E3BB5` |

**Flame (streaks only)**
| Token | Value |
|---|---|
| `--flame-500` | `#FF7A1A` |
| `--flame-100` | `#FFE8D4` |

**Belt ranks (only to represent rank)**
| Token | Value |
|---|---|
| `--belt-white` | `#FFFFFF` |
| `--belt-blue` | `#1F5BD6` |
| `--belt-purple` | `#7A3FC4` |
| `--belt-brown` | `#7A4E2D` |
| `--belt-black` | `#16140F` |
| `--belt-coral` | `#E2563F` |
| `--belt-red` | `#C8232C` |
| `--belt-grey` | `#9AA0A6` |
| `--belt-yellow` | `#F2C230` |
| `--belt-orange` | `#F28C28` |
| `--belt-green` | `#2E9E4F` |
| `--belt-bar-black` | `#16140F` |
| `--belt-bar-red` | `#C8232C` |
| `--belt-stripe` | `#FFFFFF` |

**Status**
| Token | Value |
|---|---|
| `--success-500` | `#1FB27E` |
| `--success-tint` | `#D6F5E8` |
| `--warning-500` | `#E0A100` |
| `--warning-tint` | `#FFF1C7` |
| `--danger-500` | `#E5383B` |
| `--danger-tint` | `#FDE1E1` |
| `--info-500` | `#3E6BFF` |
| `--info-tint` | `#DCE6FF` |

### 3.2 Color — semantic aliases
| Token | Value |
|---|---|
| `--bg-app` | `#FAF6EF` ← `var(--paper)` |
| `--surface-base` | `#FAF6EF` ← `var(--paper)` |
| `--surface-card` | `#FFFFFF` ← `var(--white)` |
| `--surface-raised` | `#FFFFFF` ← `var(--white)` |
| `--surface-sunken` | `#F3ECE0` ← `var(--paper-2)` |
| `--surface-input` | `#FFFFFF` ← `var(--white)` |
| `--surface-hover` | `rgba(29,27,24,.04)` |
| `--surface-press` | `rgba(29,27,24,.08)` |
| `--surface-overlay` | `rgba(29,27,24,.48)` |
| `--surface-inverse` | `#1D1B18` ← `var(--ink-900)` |
| `--text-primary` | `#1D1B18` ← `var(--ink-900)` |
| `--text-secondary` | `#4A453D` ← `var(--ink-700)` |
| `--text-tertiary` | `#756E62` ← `var(--ink-500)` |
| `--text-disabled` | `#BDB5A7` ← `var(--ink-300)` |
| `--text-inverse` | `#FAF6EF` ← `var(--paper)` |
| `--text-on-accent` | `#FFFFFF` |
| `--text-accent` | `#EB4521` ← `var(--coral-600)` |
| `--text-link` | `#EB4521` ← `var(--coral-600)` |
| `--border-subtle` | `rgba(29,27,24,.06)` |
| `--border-default` | `rgba(29,27,24,.12)` |
| `--border-strong` | `rgba(29,27,24,.22)` |
| `--border-focus` | `#FF5C39` ← `var(--coral-500)` |
| `--control-off` | `#DDD5C7` ← `var(--ink-200)` |
| `--control-border` | `#BDB5A7` ← `var(--ink-300)` |
| `--accent` | `#FF5C39` ← `var(--coral-500)` |
| `--accent-hover` | `#FF6F4F` |
| `--accent-press` | `#EB4521` ← `var(--coral-600)` |
| `--accent-shade` | `#C2350F` ← `var(--coral-700)` |
| `--accent-tint` | `#FFE4DB` ← `var(--coral-100)` |

### 3.3 Typography
Families: `--font-display` **Bricolage Grotesque** · `--font-body` **Archivo** · `--font-mono` **JetBrains Mono** (links/codes only).

| Step | Size | Line height | Face |
|---|---|---|---|
| display-xl | 48px | 0.95 | Bricolage 800 |
| display-l | 36px | 1 | Bricolage 800 |
| display-m | 28px | 1.05 | Bricolage 800 |
| title-l | 22px | 1.15 | Bricolage 800 |
| title-m | 18px | 1.2 | Bricolage 800 |
| title-s | 16px | 1.25 | Bricolage 800 |
| body-l | 17px | 1.45 | Archivo 400–700 |
| body | 15px | 1.45 | Archivo 400–700 |
| body-s | 13px | 1.4 | Archivo 400–700 |
| caption | 12px | 1.3 | Archivo 400–700 |
| overline | 11px | 1.2 | Archivo 400–700 |

Tracking: display `-0.03em`, title `-0.015em`, overline `0.1em`.

### 3.4 Spacing, layout, radii
| Token | Value |
|---|---|
| `--space-0` | `0` |
| `--space-1` | `2px` |
| `--space-2` | `4px` |
| `--space-3` | `6px` |
| `--space-4` | `8px` |
| `--space-5` | `12px` |
| `--space-6` | `16px` |
| `--space-7` | `20px` |
| `--space-8` | `24px` |
| `--space-9` | `32px` |
| `--space-10` | `40px` |
| `--space-11` | `56px` |

Layout: screen gutter 16px · tap target 44px · header 54px · tab bar 86px · section gap 22px · design frame 390×844.

| Token | Value |
|---|---|
| `--radius-xs` | `6px` |
| `--radius-sm` | `10px` |
| `--radius-md` | `14px` |
| `--radius-lg` | `22px` |
| `--radius-xl` | `28px` |
| `--radius-pill` | `999px` |

### 3.5 Elevation
| Token | Value |
|---|---|
| `--shadow-none` | `none` |
| `--shadow-hairline` | `0 0 0 1px var(--border-subtle)` |
| `--shadow-card` | `0 1px 0 rgba(29,27,24,.04), 0 6px 18px rgba(29,27,24,.06)` |
| `--shadow-float` | `0 12px 32px rgba(29,27,24,.16), 0 0 0 1px var(--border-subtle)` |
| `--shadow-sheet` | `0 -10px 40px rgba(29,27,24,.18)` |
| `--shadow-press` | `0 3px 0 var(--accent-shade)` |
| `--ring-focus` | `0 0 0 3px var(--accent-tint), 0 0 0 1.5px var(--border-focus)` |

### 3.6 Motion
| Token | Value |
|---|---|
| `--ease-out` | `cubic-bezier(.2,.8,.2,1)` |
| `--ease-in-out` | `cubic-bezier(.65,0,.35,1)` |
| `--ease-bounce` | `cubic-bezier(.34,1.56,.64,1)` |
| `--dur-fast` | `140ms` |
| `--dur-base` | `220ms` |
| `--dur-slow` | `420ms` |

## 4. Content & voice
Voice: **your favorite training partner.** Warm, a little cheeky, mat-literate, never preachy or competitive.
- **Person:** "you" for the user. Friends by first name ("Roll together by Sunday to make it 9"). The product never says "we".
- **Casing:** sentence case everywhere: buttons, titles, badges. The wordmark is lowercase. No ALL-CAPS labels except the 3-letter day on session tickets (SAT).
- **Buttons:** verb-first, friendly: "Plan a training", "Join", "Invite Sarah to train", "Complete & share", "Start again".
- **Streak copy is encouraging, never guilt:** "8 weeks with Sarah", "Roll together by Sunday to make it 9", "This week's locked in". A broken streak reads "Pick it back up · best 12 weeks", never "You lost your streak".
- **Celebrate people, not numbers:** "Shared with the crew", "You & Lena are friends", "Sarah joined Saturday open mat". Avoid stats, scores, and rankings.
- **Light humor in empty and prompt states:** "Sweaty, smiling, slightly crooked. That's the one." / "Rolls are better with friends."
- **Jargon:** real BJJ words, unexplained: open mat, rolls, rounds, no-gi, stripes, knee cut, leg drag.
- **Emoji:** none in UI chrome (Lucide icons instead). Users may type them.
- **Confirmations:** short and human. "You're in. See you on the mat." / "Declined. No hard feelings." / "Declined. Jamie got your note."

## 5. Visual foundations
- **Mood:** an academy on a Saturday morning. A warm cotton canvas, a coral pop, and a different friendly hue for every friendship. Playful and soft, not a dashboard.
- **Color:** background **Paper #FAF6EF** (unbleached gi); white cards; ink #1D1B18 text (never pure black). **Coral #FF5C39** is the single primary: CTAs, the create button, likes, focus. The **friend palette** (sun, mint, sky, plum, coral, each with a 100 tint) colors streak belts, pair cards, and session tickets; a friend keeps the same hue everywhere. **Flame #FF7A1A** is only for streaks. Belt colors appear only to show rank.
- **Type:** **Bricolage Grotesque 800** for display, titles, and buttons (tight −0.02 to −0.04em tracking). **Archivo** 400–700 for body and meta. Mono only for links and codes, not for stats.
- **Spacing:** 2px-based steps; 16px screen gutters; cards padded 14–18px; sections separated by 22px with an 18px Bricolage section title. 44px minimum tap targets.
- **Radii:** soft everywhere. Inputs 14, cards 22–24, photo posts and sheets 28, buttons/chips/tabs pill. Rounded-but-not-round is reserved for photos (20–26).
- **Cards:** white, 22–24 radius, `--shadow-card` (soft two-layer), no borders. Tinted cards (friend hue 100) for streak and nudge moments, ink cards for prompts ("How was open mat?"), sun-100 for the QR prompt.
- **Signature motifs:**
  1. **Streak belt:** each calendar week is a belt segment with a white tape stripe; consecutive weeks join into one belt; missed weeks are bare mat; the current week is a hatched slot until you train.
  2. **Athletic tape label:** a slightly rotated, ragged-edge off-white strip on photos showing the gym.
  3. **Ticket stub:** session cards with a tinted date stub, dashed tear line, and punched notches.
  4. **Tied avatars:** two overlapping avatars with a small hue "knot" bar, the friendship mark.
- **Buttons:** pill-shaped. Primary has a 3px darker coral "pressable" bottom edge that sinks 2px on press. Secondary is white with a 1.5px border and a subtle edge.
- **Shadows:** `--shadow-card` for surfaces, `--shadow-float` for toasts and modals, `--shadow-sheet` for bottom sheets. No inner shadows except hairlines and outlines.
- **Backgrounds:** flat paper. No gradients (except the faint fade under sticky footers) and no textures, apart from a 135° hatch on empty photo slots and the pending week.
- **Imagery:** real, candid training photos: warm, natural light, people mid-roll or post-class. Full-bleed inside rounded tiles; double-tap to like. Celebration uses a tilted "polaroid" frame.
- **Motion:** quick, physical, joyful. `--ease-out` 140–220ms for UI and screen pushes; `--ease-bounce` (overshoot) for joins, likes, checkmarks, switches, and the QR "connect" moment; counters flip up when streaks increase. Toasts drop from the top as ink pills. No parallax and no long page transitions.
- **Hover/press:** hover lightens to paper-2 (secondary) or a lighter coral (primary); cards lift 1px. Press sinks the primary 2px, scales icon buttons to .86 with bounce, and scales cards to .985.
- **Transparency & blur:** the bottom TabBar (white 90% + 20px blur), the dialog overlay (ink 48%), and overlay icon buttons on photos (white 88%).
- **Layout:** status bar, screen header (large 32px Bricolage title on tabs, centered 18px on pushed screens), a scrolling body, then a sticky footer CTA on task screens or the 86px TabBar on tabs.

### 5.1 Logo — the Silverback
A calm, front-facing gorilla head built from simple geometry: an ink head, a paper-3 face, a pill-shaped brow band, narrow eyes, two nostrils and a flat mouth. Strong, steady, a little cheeky; never snarling, never cute (no big round eyes, no smile).

| File | Use |
|---|---|
| `assets/brand/logo-mark.svg` | Default mark: ink head, `--paper-3` face, **coral brow**. On paper, white, or sun backgrounds. |
| `assets/brand/logo-mark-mono.svg` | Ink brow. On coral backgrounds and for one-color print. |
| `assets/brand/app-icon.svg` | 1024² app icon: default mark on **sun #FFC93C**. Also the reversed logo on ink or photos (as a rounded tile). |
| `assets/brand/app-icon-1024.png` | Opaque 1024² PNG render of the app icon, used by the iOS `AppIcon` set. Re-render it from the SVG if the SVG changes. |
| `assets/brand/logo-lockup.svg` | Horizontal lockup: mark + "mat monkey." wordmark. |

- **Colors:** ink `#1D1B18`, paper-3 `#E9E0D1`, coral `#FF5C39` brow; app icon ground sun `#FFC93C`. Nothing else.
- **Lockup:** mark left of the wordmark, mark height ≈ 1.7× the wordmark cap height, gap ≈ 0.3× mark height. The wordmark is always lowercase with a coral period (ink period on coral).
- **Clear space:** at least the brow band's height on every side.
- **Minimum size:** mark 24px tall; lockup 120px wide; below that use the mark alone.
- **Don't:** recolor the head, swap the brow to belt or friend hues, add outlines, shadows, gradients, or expressions, rotate it, place the ink head directly on ink (use the app-icon tile), or redraw it. Use the files.
- **In code:** use the `Logo` component (`design-system/components/core/Logo.jsx`, variants `mark` / `mono` / `appIcon` / `lockup` / `lockupInverse`). It draws from tokens, so no asset paths are needed.
- **In the app:** the full lockup (mark + wordmark) appears on the splash screen and onboarding. Activity, Training, Goals and Friends headers show the mark alone at 32pt, left of the plain Bricolage screen title. Profile hides the mark and shows only its title and Settings gear; pushed screens with a back button show the title only. The mark also appears as a character in empty-state artwork. One logo (mark or lockup) per screen at most, not counting empty-state artwork.

## 6. Components
React primitives live in `design-system/components/<group>/`. Each has `Name.jsx` (named export), `Name.d.ts` (props contract), and `Name.prompt.md` (usage). Styling comes only from the CSS variables, with no CSS-in-JS libraries and no npm dependencies besides React.

| Component | Key parameters |
|---|---|
| **Button** | variants: primary / secondary / soft / ghost / inverse / danger · sizes: sm 36, md 48, lg 56 · radius: pill · font: display 700 · pressEdge: 3px accent-shade, sinks 2px on press |
| **Logo** | variants: mark / mono / appIcon / lockup / lockupInverse · size: mark height or tile side, default 40, min 24 · tile: sun-400, radius 22.5% |
| **IconButton** | variants: ghost / filled / accent / overlay / inverse · defaultSize: 44 · press: scale(.86) ease-bounce |
| **Input** | minHeight: 50 · radius: md · border: 1.5px border-default · focus: border-focus + 4px accent-tint ring |
| **Select** | height: 50 · radius: md |
| **Checkbox** | size: 24 · radius: 8 |
| **Radio** | size: 24 |
| **Switch** | track: 52 / 32 · knob: 26 |
| **Card** | variants: default / sunken / outline · radius: lg · shadow: shadow-card |
| **Badge** | variants: neutral / accent / soft / success / warning / danger / info / flame · height: 24 · radius: pill · casing: sentence |
| **Tag** | sizes: sm 32, md 40 · selected: ink-900 fill, paper text |
| **Avatar** | sizes: 24 / 28 / 30 / 34 / 40 / 44 / 52 / 60 / 80 / 104 / 108 · fallback: initials on friend-hue tint · ring: belt color |
| **Monkey** | after the name, not the avatar · sizes: 16 (comments, tickets) / 20 (posts, lists) / 28 (profile) · fur: ink-900 / ink-700 / ink-500 / coral-700 / sky-700 / plum-700 / mint-700 · face: white · no backdrop |
| **AvatarStack** | overlap: 32% of size · ringWidth: 2.5 |
| **Belt** | sizes: xs 8, sm 12, md 16, lg 24 · stripes: 0–4 · bar: black; red for black/coral/red belts |
| **StreakBelt** | segment: 1 calendar week (Mon–Sun) · states: done / missed / pending-hatched · hues: friendHues |
| **Tabs** | variants: segmented / underline |
| **TabBar** | height: 86 · items: Activity / Training / Goals / Profile · centerAction: Plan a training (coral, 56×46 pill) |
| **Dialog** | variants: sheet / modal · sheetRadius: xl top · overlay: surface-overlay |
| **Toast** | shape: ink pill · variants: default / success / danger / streak / friend · autoDismissMs: 2600 |
| **Tooltip** | surface: ink-900 · radius: 10 |

Groups: **core/** Button, IconButton, Icon, Logo · **forms/** Input, Select, Checkbox, Radio, Switch · **display/** Belt, Avatar, AvatarStack, StreakBelt, Badge, Tag, Card · **navigation/** Tabs, TabBar · **feedback/** Dialog, Toast, Tooltip.

Prototype-level patterns (in `ui_kits/app/Shell.jsx` and `Training.jsx`, candidates for promotion): **TapeLabel**, **PairAvatars**, **SessionTicket**, **PhotoTile**.

## 7. Iconography
- **Set:** Lucide (outline, round caps and joins). 2px stroke by default, 2.25 in buttons, 2.5 for the active tab. CDN-available, ISC license. **This is a substitution; no brand icon set was provided.**
- **Delivery:** about 75 glyphs copied into `assets/icons/*.svg` and embedded in `design-system/components/core/Icon.jsx` (`<Icon name="qr-code" />`). To add more, copy from `https://unpkg.com/lucide-static@0.454.0/icons/<name>.svg` into both.
- **Key glyphs:** house (Activity), calendar (Training), notebook-pen (Goals), user (Profile), users (Friends), plus (create), flame (streak, filled when alive), qr-code / scan-line (add friend), handshake (connected), calendar-plus (invite to train), camera / image-plus (photo), map-pin (gym), link (invite link), lock / globe (privacy).
- **Color:** inherit currentColor. Active like = coral, filled. Flame = flame orange, filled when the streak is alive and grey outline when not.
- **No emoji, no unicode icons** (only "·" as a meta separator). No PNG icons.

## 8. Screens & journeys
Tabs: **Activity** (open upcoming plans and completed sessions) · **Training** (upcoming and past) · **Goals** (what you're working on) · **Profile** (me, friends and streaks, my sessions). The center tab button is **Plan a training**.

All upcoming sessions appear under Coming up in the host's and accepted guests' Activity, ordered soonest first, including solo and friends-only plans. Followers receive an invitation that previews the title and venue, with View details. Pending invitees can open read-only session details before answering; accepting adds the plan to Coming up. Opening an invitation link creates a pending invitation and never accepts automatically. Declined, cancelled and completed plans leave Coming up; quick-log-enabled clients keep started plans awaiting attendance. Publishing a completed session creates a separate memory with the existing photo-or-note rule, visible to its participants and followers. Blocks revoke access. Invitation links require a Mat Monkey account.

| # | Screen | Prototype file |
|---|---|---|
| 0 | Welcome / Google and Apple sign-up and login | `Prototypes/MatMind/Features/Welcome/WelcomeScreen.swift` (native), `Prototypes/WelcomePreview/` (browser companion) |
| 1 | Activity feed | `ui_kits/app/Activity.jsx` |
| 2 | Upcoming training (+ empty state) | `ui_kits/app/Training.jsx` |
| 3 | Create training session (plan / log past) | `ui_kits/app/Create.jsx` |
| 4 | Complete & share → celebration | `ui_kits/app/Complete.jsx` |
| 5 | Friends & weekly streaks | `ui_kits/app/Friends.jsx` |
| 6 | Add friends via QR | `ui_kits/app/Friends.jsx` |
| 7 | Profile (+ account sheet) | `ui_kits/app/Me.jsx` |
| 8 | Notifications | `ui_kits/app/Me.jsx` |
| 9 | Search & discover people | `Prototypes/MatMind/Features/Friends/FriendsScreen.swift` (`PeopleSearchScreen`) |
| 10 | Someone else's profile | `Prototypes/MatMind/Features/Profile/ProfileScreen.swift` (`PersonProfileScreen`) |

Journeys:
- **A — Plan together:** Training → Plan a training → gym/date/time → invite → friends join → session shows participants.
- **B — Share a memory:** completed session → take or upload a photo and/or write a note → publish → post on every participant's profile and friends' feeds → likes/comments. A photo **or** a note enables publishing (see Share the session); no completion toggle is required.
- **C — Keep a streak:** Stats → Friends → active streak → friend profile → invite → complete together → streak +1.

Streak rule: a week counts when two friends both participate in ≥1 **completed** session together within the same Mon–Sun calendar week; consecutive weeks extend the streak.

### Share the session

**Participant photos and comments:** after accepting and confirming attendance on elapsed training, each guest can post one photo with a **Comment** field. Show the discussion above that photo, after its author's name, in session details and under **Photos from the session** in the published memory detail. Reuse existing fields, buttons, author profile links and paper-canvas photo layout. The host controls one **Post audience** menu: **Friends** (existing participants/friends audience) or **Everyone** (signed-in Mat Monkey members). Show it in the share composer and the host's post options; keep session details free of a separate audience section. Omit the “Until the host publishes…” helper copy. Apply it to participant photo metadata, image bytes and reading/writing comments. Keep unpublished host gallery drafts private to accepted session participants. Before publication, a guest photo does not publish a memory. Use one sticky bottom composer for general post comments, with the current user’s avatar and send action. Do not show photo-specific reply buttons, selectors, or composers. The photo header identifies its owner; omit the repeated author name on their opening comment, while retaining attribution on comments by other people and later comments. Replies retain their draft after failure; authors and the host can delete comments. Replacing a photo starts a new discussion and removing it hides that discussion, preserving attendance.

**Multiple media:** the host can select up to **5 photos and videos total** in selection order. Show a large preview and removable thumbnails, an Add tile until full, and a `3/5` count. Save the ordered selection to the session before publishing; removal changes the session selection immediately. A save failure retains the draft with Retry and blocks publishing. Media or a meaningful caption enables publishing. Activity and memory detail use one swipeable gallery, a `1/3` counter and page dots; hide pagination for one item. Videos show a poster, duration and play button; play only on tap, pause on dismissal. Caption, participants, likes and comments belong to the post. Photos/videos remain private under existing session/post visibility. Guest single-photo contributions remain separate from the host gallery. Older single-photo and caption-only memories remain valid.

**Rule: a photo or a note, at least one.** Photos are optional, but a post is never blank. **Complete & Share** unlocks once there is a photo, a note, or both; already completed, unshared sessions use **Share a memory**. The session focus ("What we worked on") is copied from the plan and never counts on its own. A note that is only whitespace or only `@tags` counts as empty (trim before checking).

- **Remember the session.** The Activity prompt and the white details card above the photo area use "How was {session title}?", preserving the full session title. The details card shows the gym, host, session access and saved session note when present; omit the date and time. Allow long text to wrap. Show the full "What we worked on" outline immediately below the details, before the photo area; "Who trained" remains below the caption. Keep the saved session note separate from the new post's caption.
- **Keep the photo with the training.** Taking or uploading a photo saves it to the session immediately, even if the organizer closes the composer without publishing. Show a Photos section on training detail above the focus outline, with a count and the saved photos. Before the first photo, show the hatched camera prompt and organizer guidance. The organizer and accepted guests with confirmed attendance can add photos after the session starts. Accepted guests can see saved session photos and comments. Publishing reuses the selected photo; it does not create a second copy.
- **Label the note.** Show **Caption** above the "What happened on the mat?" text box using the standard field label.
- **Say the rule up front.** One hint line sits centered above Publish (13px Archivo with a 16px Lucide icon). Neither field is labeled required or optional.
- **Nothing yet:** Publish uses the standard disabled button (no shade edge). Hint: info icon, ink-700, “Add a photo, a few words, or both to share.”
- **Publish tapped while empty:** no banner, toast or dialog. The hint turns coral-700 with a circle-alert icon, “Add a photo or a few words first”, and the note field takes focus (`--ring-focus`, keyboard up), since typing is the fastest fix. Announce the hint to VoiceOver.
- **Photo, no note:** the photo fills the slot with Retake and Remove. The note placeholder becomes “Add a few words? @tag a partner”. Hint: circle-check, mint-700, “Photo's in. Words are a bonus.”
- **Note, no photo:** the photo slot stays as the hatched prompt, but Take photo turns white so Publish is the only coral button. Hint: “Words are in. A photo's a bonus.”
- **Both:** hint “Photo and words. The crew's going to love it.”
- Removing the photo or clearing the note re-evaluates the rule immediately; the hint and button change with `--ease-out` at `--dur-fast`.

**A post without a photo** in Activity is the same white card (radius 28) with the pair header, the note as plain body-l text (17px Archivo, ink-900, coral mentions), the focus as a neutral paper-2 chip, then Like and Comment. No colored block, quote mark or placeholder image: the card is simply shorter.

### Planning calendar

**Upcoming** picks dates on a calendar card that stays short until you need more, and reaches up to 12 months ahead. It is one white card (22pt radius, card shadow, no border). The header shows a single title (display 18), plus 44pt ghost chevron buttons on the right. Below are a Monday-first row of single-letter weekdays (12pt bold, ink-500) and seven equal columns of 40pt date circles in 44pt rows.

- **Collapsed (default):** two Monday–Sunday weeks, so there are always at least eight days you can pick. The title shows only the visible date range ("Nov 2–15" or "Nov 30 – Dec 13"). The chevrons page two weeks at a time. When a week crosses into a new month, the 1st carries a 9pt coral-700 month label ("DEC") above its number.
- **Expanded:** the whole month. The title is the month name (the year shows only outside the current year), and the chevrons page a month at a time.
- **Grab handle:** a 36×4pt ink-200 capsule in a 44pt tap row at the bottom of the card toggles between the two (VoiceOver: "Show whole month" / "Show two weeks"), animated with `--ease-out`. Expanding opens the month of the visible weeks. Collapsing returns to the first two weeks on the current month, otherwise to that month's first week.
- **Day states:** today has a 1.5pt coral ring. Picked days fill ink-900 with paper numbers and pop with `--ease-bounce`. Days before today or past the horizon are ink-300 and disabled. The chevrons fade to 30% at either end of the range.
- **Picks:** tap as many days as you like. The **When** hint counts every pick ("5 selected"). Picks the card isn't showing are listed under the grid ("Also 2 in Dec, 1 in Jan"). Each picked day becomes its own session at the chosen time.

**Already happened** uses the same card, picking one day up to 12 months back. It opens on the last two weeks (last week and this week), with yesterday picked and the visible date range as its title. The **When** hint names the pick ("Yesterday" or "Mon, Nov 2"). Today and later are disabled; you plan those under Upcoming. Paging works the same way, and collapsing an earlier month shows its last two weeks. A pick the card isn't showing reads "Picked Mon, Nov 2" under the grid. Switching to Already happened resets it to yesterday.

### Recurring training

Upcoming adds one **unboxed Repeat row** directly below the existing time chips,
on the paper background: repeat-2 icon, **Repeat**, current frequency and chevron.
When enabled, show a muted weekday/time/end summary beneath it. Keep the original
calendar card, outlined time chips, Location and Description input boxes. The row
opens a content-sized **Repeat training** sheet with **Doesn't repeat**, **Every
week**, **Every 2 weeks**, and an optional inclusive end date (default no end date).
Repeating uses one starting date; one-off plans retain multi-select. Hide Repeat
under Already happened. The primary action says **Create recurring training** or
**Send recurring invites to N**. Each invitee receives one invitation for the
series; accepting it joins every future date. A guest can still decline one date,
and each date keeps its own edits. Training's delete confirmation offers **Delete
session** and, for a series, **Stop all future repeats**; stopping preserves past
sessions. See `docs/recurring-training.md`.

### Session focus outline

Session planning keeps its existing title, date picker, time pills, gym search, privacy controls, and footer actions. Upcoming omits the instructional sentence about choosing days with the same time and details. **Description** is an always-visible optional three-line `MMTextField`, replacing Add a note. **What are we working on?** shows one white checklist card using `MMCheckbox` (24pt, radius 8, coral checked state), body typography, and card/spacing tokens. The empty state starts with an unchecked row, a borderless **Focus title** field and a smaller **Add a description** field. Both fields are edited directly in the row. **Compact card (option A):** the white surface hugs the checklist rows with 12pt padding and 12pt row spacing, without separators or an internal footer. Title and description editing fields use 24pt minimum line heights. A small, left-aligned coral **+ Add focus** action sits outside the card, with a 44pt touch target and no button background. It appends a row in place and focuses its title; an existing untouched blank row is reused. No additional editor sheet opens while planning or logging. Checked focus titles show a strikethrough in the form, inline editor, session details, and share composer; unchecking removes it. Descriptions and private goal references remain readable. The existing session-detail edit sheet uses the same inline checklist and commits changes only on Save.

**Invite friends** (and **Who was there** when logging) is one sideways rail, so the section keeps the same height however many friends you have and **Who can join** stays in view. Friends are the people who follow you. The rail shows up to 8: streak friends first (longest streak first), then whoever you trained with most recently, then A–Z. Each is a 52pt avatar in a 64pt column with the first name on one truncated line; picks get the coral ring and check, and unpicked streak friends keep the flame count. With more than 8 friends, a paper-2 **Search** tile starts the rail and a **+N / See all** tile ends it. Both open the **Invite friends** sheet (white, 28pt radius, large detent): Search focuses its field straight away, See all does not. The sheet lists every friend in one A–Z list headed "24 friends" (no groups); rows show a 44pt avatar, name (display 16) and either the streak line with a filled flame or @username, with a round coral check. Typing narrows to word starts in the name or the @username ("2 matches"); no match reads "No friends by that name" · "Only people who follow you show up here. Have them scan your code first." Picked friends sit in an ink-900 chip strip under the search field; tap one to remove it. Picks apply immediately, and the full-width primary reads **Done**, **Add Dani** or **Add 3 friends**. Friends picked from the sheet who aren't in the rail join its front, right after Search.

**Picking from goals.** Small `+` goal tags sit above the inline checklist. Tapping a goal adds a focus carrying over the goal's name only, and the tag turns selected (ink, check). Tapping the tag again removes that focus. The planning, logging and session-edit forms show only focus titles and session-specific descriptions and details; they do not show the "Goal notes" toggle or reference content, including while editing a row. Goal notes are never copied into the session. Saved session details and the share composer retain their read-only goal references.

The description edits the first detail in the existing outline, preserving its ID and descendants. The row's ellipsis menu offers Add a detail and Remove focus; additional details render inline with remove controls. Keep stable IDs and sibling order. Deeper items saved by earlier builds retain their indentation and accessible level labels. Clearing a description removes only a sole leaf detail; it never silently drops additional or nested details. Named items are required when present; an untouched blank focus is optional and is not saved.

Removing a branch requires confirmation and removes all descendants; cancel preserves the branch. The organizer can edit the session's outline. Store it with the session and copy it to the completed post so publication does not discard the plan. Read-only checklists retain the same hierarchy. **Session completion:** each root focus is one checklist item with a completed/total counter. Upcoming items are unchecked; logging an already-happened session allows checking them. On training details and the share composer, only the organizer can toggle items after the session enters Past. Save each change through the versioned focus update, retaining description, details, and linked goal IDs; failures retain saved state. Completion is session-specific and never updates a goal. Older encoded outlines default to unchecked. **Posts show focus names only, never details or completion counters:** in the Activity feed, one horizontally scrolling row of small non-interactive tags directly under the post title, led by a notebook icon on a sunken circle (the caption clamps to two lines); on post detail, the same tags wrapping under "What we worked on". No technique scoring, rankings, or free-form posts are added.

Native: `TrainingFocus.swift` and `Features/Focus/TrainingFocusEditor.swift`. Browser companion: `Prototypes/FocusPreview/`.

### Activity feed

**What's new — monkey stamps:** one paper sheet introduces **Your monkey. Every mat memory.** with the actual white monthly stamp calendar used in **Stats → Activity**. Show the member's monkey (Silverback fallback) on sun-100 trained days; a selected stamp uses sun-400 with an ink ring. Use isolated example history and label it as an example. Tapping a preview stamp selects the day without changing account data. Keep coral **See my stamps** and ghost **Maybe later** pinned below the scrolling content; the primary action closes the sheet and opens Stats with Activity selected. Dismissal is remembered per account with a distinct key from the earlier quick-log prompt. Wait for a complete profile and Activity with no pushed screen; monthly stamps do not depend on quick-log support. Suppress during onboarding, widget quick-log actions and other announcements. Keep the UIKit activation handling and one introduction per launch. Respect Reduce Motion, and retain the real calendar's month grid, stamp artwork and selection behavior.

Activity shows the private This week strip, Invites (only while invitations are pending), Coming up and completed-session posts under an Activity heading. Coming up contains all hosted/joined future plans, including solo and friends-only plans, with one ticket per session and the session's own title without a “Coming up:” prefix. With two or more plans, Coming up becomes a **horizontal carousel**: each ticket (with its visibility row and badge) is 90% of the content width, so the next one peeks in from the right. Cards sit 12pt apart, snap into place and keep the 16pt gutter at the start. Under the carousel, page dots (6pt, ink-200) show the position; the current dot stretches to an 18pt ink-900 pill with `--ease-out`. A selection haptic plays on each snap. A single plan keeps the plain full-width ticket. Quick-log-enabled clients also keep started plans awaiting attendance; a separate quick log never closes or removes them. The ink How was…? catch-up prompt lives in Training. It has no friendship streak reminder cards ("8 weeks with Sarah" / "Roll together by Sunday").

### Notifications: All and Invites

Notifications has two full-width tabs under the header, **All** and **Invites**, with the same coral underline as the profile sections. Invites carries a coral count while invitations are waiting. All is the existing New / Earlier list; invitation rows there read "Jamie invited you to {title}" with the venue underneath, and offer View details. Accept and Decline appear only on the full session page.

- **Invites** lists every upcoming training someone else invited or added you to. **Waiting on you**: one compact white card (radius 22) per pending invitation, with the host's monkey tile, "Jamie invited you · 20m", the session title (17pt Bricolage) and a map-pin venue line, then a full-width secondary **View details**. Accept and Decline appear only on the full session page. There is no overflow menu. **You're in**: accepted invitations, soonest first, with the same tile, a Going badge and "Day, Mon D · time · venue"; tapping opens the session. **Declined**: one-line rows ("You passed on {title}") with a text **View details**; the full session page offers Accept to change the response. Nothing waiting, joined or declined shows the plan empty state: "No invites right now" · **Plan a training**.
- **Monkey tile:** 52pt, radius 14. The host's monkey (about 40pt) on their friend-hue 100 tint. A host without a monkey shows the Silverback mark on paper-2, never a placeholder monkey. This tile is the one place a monkey stands in for the avatar.
- **Privacy:** only the pending invitee can read the plan details before acceptance. Blocks, cancellation, completion and removal of the invitation revoke this access. Viewing never changes the RSVP or attendance. Older backends keep the summary and show a details-unavailable message; acceptance is always an explicit action.
- **Activity › Invites:** while invitations are pending, an **Invites** section title (the same 18pt eyebrow as Coming up) sits directly below This week, above the upcoming-session prompter and Coming up. One white card (radius 22): a 56pt coral-100 tile where the Silverback peeks out of a white envelope (Lucide `mail` in coral-700), nods twice, and ducks back about every 5s (`--ease-bounce` on the pop; Reduce Motion holds the peeking pose), then "Jamie and Marco invited you", the hosts' 22pt avatar stack with "2 sessions waiting on you" (one invitation shows its title), a coral count and a chevron. Tapping opens Notifications on the Invites tab.
- **Activity › Open from your crew:** future link-visible crew plans, soonest first, above the posts. No subtitle or external guest/hosting line. Each shared session ticket keeps only the host's first name beside the avatars. Use the same compact ticket layout as other upcoming cards, with the host avatar first at the bottom left, followed by going guests. The host avatar remains visible when discovery data omits participant rows. There is no card CTA: tap the ticket to review details, then join there. After a successful join, keep the ticket in this section. It remains in the Training schedule and appears only once in Activity. Invited, declined, started, completed, and friends-only plans stay hidden. One ticket uses the screen gutter; multiple tickets use the shared carousel and page dots.
- **Activity › Open mats in town:** an **Open mats in town** eyebrow with the Lucide `map-pin` icon sits above Coming up in every Activity state. **With open mats near you**, the soonest three approved ones (soonest first) sit in one white card (radius 22, card shadow) as compact rows split by subtle hairlines: a 52×60 accent-tint date tile (radius 14; 11pt coral-700 weekday caps over the 24pt date), then the 16pt title, a 13pt "11:00 AM · Rogue Jiu-Jitsu · Gi and no-gi" line, and a 12pt tertiary `repeat-2` "Every Sunday" or `calendar` "One-off" line (plus " · You host" on your own). A success **Going** badge trails a row once you're in. Rows carry no button: tapping a row opens the open mat's details, where you join. There's no Live badge and no shared schedule line above the list. The eyebrow’s trailing **See all {count}** opens Open mats in town only when more than three public open mats are available; otherwise it is hidden. About 8pt under the card, a 13pt line reads "Your gym runs one?" with a bold link-colored **Add an open mat**. Your own submission's review status (**In review**, **Needs a tweak**) is never shown on Activity. **With none yet**, one white map card (radius 22, 8pt inset) shows instead: the 116pt paper-2 map with white streets, dropping ink-900 `map-pin`s, placeholder monkey bubbles and the Silverback tilting behind a white "Add the first one near you" sign (decorative animation only; tapping it does nothing), with the row under it: "Your gym runs one?" · "Add it. We'll check it and put it on the map." with a small coral **Add**. Reduce Motion shows the map without movement. See Open mats in town below.

Native: `Features/Profile/ProfileScreen.swift` (`NotificationsScreen`, `InviteMonkeyTile`), `Features/Activity/ActivityScreen.swift` (`ActivityInvitesCard`). Backend: `supabase/migrations/20261106230000_invitation_card_previews.sql` (`invitation_previews` in the snapshot).

### Declining with a note

**Decline** on a training invitation, and **Can't make it** on a session you're going to, open a content-sized white sheet (`mmSheet`) titled **Note for {host}**, with no description. It holds a multiline text field (3 rows, no label; placeholder "Anything {host} should know?", hint "Optional. Only {host} sees it.", 200 characters), then a row of small tags that drop a starter phrase at the end of the note: **Can't make the time**, **Nursing an injury**, **Next one for sure** (a tag reads selected while its phrase is in the note). The one primary button reads **Decline**, or **Decline & send note** once there's text. Declining closes the sheet and the session, with the toast "Declined. {host} got your note.", or "Declined. No hard feelings." without one.

- **Organizer notification:** a `declined` row: the guest's avatar with an ink-500 `user-minus` badge, "**Lena** can't make **{title}**", the note in quotes underneath (the comment-quote style), and the time. Tapping opens the session. The push reads "Lena Park can't make {title} · “note”".
- **Who's coming:** the organizer sees the note in a paper-2 bubble (radius 14, `message-circle`) under the declined guest's name, and "Only you can see Lena's note." (lock icon) under the card. Other guests see only the Declined badge.
- **Privacy and lifetime:** notes live in `session_decline_notes`, readable only by the organizer and the note's author. Accepting again, or leaving the guest list, removes the note; declining again replaces it.

Backend: `supabase/migrations/20261130120000_decline_notes.sql` (`private.record_decline`, `decline_notes` in the snapshot, `notifications.quote`). Native: `Features/Training/TrainingScreen.swift` (`DeclineInvitationSheet`, `AttendeeRow`).

### Session-day push

At **12:01 AM** in your timezone, every planned session you're going to that day (hosting or accepted) sends one push. Unanswered invitations, declined and cancelled sessions stay quiet.

- **Title:** "Today: {session name}". **Body:** "{time} at {gym}. {quip}", e.g. *Today: Open mat* / *6:30 PM at Atos SF. Cancel plans, not training.* Time is in your own timezone.
- **Quip:** one moderately sassy, mat-literate line from a fixed list of 18 (`public.session_day_quip`). The same session gives everyone going the same line that day, so the crew can enjoy it together. Quips tease the training (getting swept, cardio, ego, being humbled), never your body, attendance or guilt, and skip gear and attire (gi or no-gi) so they fit every session.
- **Quiet delivery:** passive interruption level and no sound, so it waits on the lock screen in the morning instead of waking anyone at midnight.
- **Push only:** it never appears in Notifications. Tapping it opens the session. One per session per day; sessions added or accepted after 1 AM don't send one.

Backend: `supabase/migrations/20261108200000_session_day_reminders.sql` (`queue_session_day_reminders`, run every minute by pg_cron) and the existing `notification-worker`.

### Week strip and quick logs (UI preview)

The quick-log database is deployed through `20261105212524_quick_training_log.sql`. Live accounts enable the shared quick-log UI when their snapshot exposes all four feature fields. The **QuickTrainingLogMock** scheme continues to use isolated seeded data without a runtime. Older backend snapshots keep the existing Activity flow and read-only Profile heatmap; unsupported operations remain disabled.

In the mock, the dark quick-log strip appears first, followed by **Coming up**
with session tickets. Personal plans use the same list as other accepted plans;
there is no duplicate calendar prompter above the section. Keep open plans after
their start and across tab switches until completion; a day-only quick log never
completes them. Social posts follow under **Activity** when posts exist.

The preview Activity card uses ink-900, paper text, 24pt radius and no shadow. Its heading is **This week**, followed by **Tap a day you trained. It counts right away.** in 13pt ink-200. For five seconds after a log, that line becomes **[circle-check] Training logged** with a small paper-tint **Undo** pill (28pt, 44pt hit area), so confirmation and Undo sit next to the tap instead of in the top toast; removals show **Quick log removed** there too. There is no trained-day count. Seven equal columns have an 11pt weekday and a 40pt date circle. Days with a quick log are solid coral (Activity shows quick logs only); today has a coral ring; future dates are outlined, with a dashed outline for plans. Corner badges show ×N and/or a calendar. Below the dates, show **[calendar] = You have a planned session** in 12pt ink-300 when a plan exists.

Tapping any elapsed day logs it immediately: one private quick log, no sheet. Planned days work the same way. There is no planned-session chooser and no separate plan entry on this card; the calendar badge stays on the day as a reminder only and is not a control. A quick log never completes or changes a plan; hosts still complete sessions with **Complete & Share** from Training or session details, and only that confirms attendance. Future days are disabled. The ×N badge removes the latest quick log on any elapsed date (with its hits), never a plan, attendance or post. Successful logs offer Undo and never publish automatically. The result is shown in the same frame as the tap: the day dips while pressed (scale 0.92, none with Reduce Motion), then fills, the ×N badge, **Training logged · Undo** and the follow-up row appear together with a light haptic. The live save runs behind it with the log's client-made ID as its idempotency key, never locks the app (rapid taps each add a log) and skips the full reload; one quiet reload follows a burst of taps. A failed save takes that log and its hits back off the card, shows **Couldn't save training. Try again.** in the subtitle and plays an error haptic. Undo or ×N on a log that is still saving waits for its save, so a delete never reaches the server before its create.

After a log, a 1pt paper-14% divider and a single row appear under the dates: **Not now** (ink-300 text) and an outlined **[plus] Log techniques** pill (paper text, 1.5pt paper-35% border), which pulses twice with a soft coral ring (none with Reduce Motion). Nothing is listed or expanded until Log techniques is tapped. Not now hides the row; the day stays logged. Once hits are counted, the row summarizes them (**[check] Heel hook ×2 · Armbar**) with an outlined **Edit** pill and a hide ×. Undo or removal of that log hides the row.

**Log techniques** opens a content-sized white sheet headed **What landed on {weekday}?** with **Subs, sweeps, passes. Optional, and it saves as you tap.** It edits the hits on the log just made: every −/+ saves immediately, a mint **Saved to Stats** note appears once something is counted, and the only filled action is an ink **Done**. Stats → Progress's first-log invitation (**Log hits**) opens the same sheet titled **What did you hit today?**, where counts stay a draft until **Save log** (coral, requires positive reps) creates today's log. Start with Heel hook, Back take and Armbar; use 44pt minus/plus buttons and zero counts. **Add technique** opens a plain name field with Cancel and a secondary **Add technique** button, so it never competes with Done or Save log. Cancel text aligns with the field's leading edge. Edit switches to removal controls with Undo. Additions and removals save immediately as the latest usual list, including edits made while logging an older date; an intentionally empty list stays empty. Hits are saved as name/count snapshots on that log; past saved reps never change when the list changes. Use the shared dialog, text field, buttons, icons and layout tokens. Like Goals, the usual list and per-log rep details are account-scoped data on this device, without cross-device sync. The preview uses its own storage namespace; live quick logging retains the existing backend gate.

Training has Upcoming/Past lists and no standalone share prompter or Coming up heading. In Past, an unlogged hosted session replaces **You host** with a compact, right-aligned **Complete & Share** action (12pt text), opening the existing photo/note composer. A session already logged privately or published, with or without a photo, shows the **Completed** tag. Ticket footers show avatars without a going-count label. On narrow screens, the action/tag moves below the avatars while staying right-aligned.

**Week browsing:** swipe right across the date row for the previous Monday–Sunday week and left for the next, stopping at this week. Keep the card at its original height: one title row, one instruction line, the dates, and the plan legend only when the shown week has a plan. The title row holds the heading (This week, Last week, then Earlier week) and previous/next chevrons whose 44pt hit areas bleed into the card padding. Undo keeps its reserved slot beside the chevrons; on older weeks a **Today** pill (same 28pt paper-tint style, 44pt hit area) takes that slot whenever Undo isn't available. Older weeks put the compact date range in the instruction line: **Nov 2 – 8** · Tap a day you trained. (paper semibold range; the year only outside the current year). There is no separate date-range row and no reserved second instruction line. The week row slides/fades with the existing 220ms ease-out; Reduce Motion disables the slide. Paging dismisses the technique follow-up. Every week behaves the same: tapping an elapsed day logs it immediately with the **Log techniques** follow-up row and Undo, and the ×N badge removes the latest quick log on that date. Widget Log training first returns to this week. This client-only change uses the existing historical quick-log snapshot and needs a new iOS build, with no backend deployment.

### Your rhythm (quick-log preview)

Stats Progress shows a read-only 17-week rhythm calendar, including in the mock and on quick-log-enabled backends. Older backends without quick-log snapshot fields use the read-only Profile rhythm described below. A day is trained when it has a quick log, a confirmed session, or a planned session you host or joined whose start has passed (the same session rule as the read-only rhythm below; live data comes from its 17-week query). Invitations, declined sessions and future plans don't count. Days and weeks are static: tapping them never logs training or opens a sheet. There is no tap instruction, and VoiceOver announces one image summary with the trained-day count. Keep the rest copy and legend.

Regression commands and acceptance checks: [Quick training log UI guide](docs/quick-training-log-regression.md).

### Stats and technique trends

The personal tab and its screen heading read **Stats**, retaining the existing `user` icon and the internal `profile` route for navigation compatibility. Other people still have profile pages.

Below **Your rhythm**, show one compact line chart per technique with positive hits in a saved quick log. Hits come only from quick logs: those counted with Log techniques after a tap, or saved with Log hits; planned sessions never add technique hits. Unused presets and orphaned/deleted logs create no chart. The shared legend identifies solid coral as This week and a muted dashed line as Last week. Chart each Monday–Sunday day’s total, include zero for elapsed days without hits, and stop this week’s line at today; future days have no points. Show this week’s running total and last week’s full total without a percentage claim about an unfinished week. Use integer y-axis ticks, restrained grid lines, the shared paper/white card treatment and existing typography. No explanatory paragraph or new controls are needed.

Use each log’s selected `loggedOn` date, sum multiple logs per day, and combine a removed/re-added technique by its case-insensitive saved name. Older techniques retain their chart with zero recent totals; changing presets never rewrites saved history. Delete/Undo and account clearing update the chart immediately. Hit details retain Quick Log’s account-scoped on-device storage boundary. This personal technique-count view is explicitly supported; competitive rankings and leaderboards remain out of scope.

### Profile training rhythm

On your own **Stats → Progress**, **Your rhythm** sits below the section tabs, followed by the technique hit charts when saved hits exist. The Weekly/Monthly selector, period summary counts (Sessions, Partners, Photos) and session bar chart are removed. Backends without quick-log support show the static heatmap in its own white card; supported backends also use a read-only rhythm card with quick logs included. The heatmap always shows the last 17 Monday–Sunday weeks, oldest on the left. It is private to your own Progress tab.

Each day is a 14pt square, with 4pt gaps and a 4pt radius. A logged training day is coral-500; no entry is paper-3; future days are outlined and empty. Month labels appear above and M / W / F / S labels to the left. The heading has **Since {first Monday}** and the legend reads **Trained** / **No entry**. There is no explanatory paragraph, tap hint, button, day sheet or interaction on the heatmap. VoiceOver announces a single chart summary and trained-day count.

A day fills for any past session you host or joined, including an unshared past-session log with no photo or note. This follows the existing Training/Past definition: an elapsed joined/hosted plan is also past history. Completed sessions only count when your attendance remains confirmed. Invitations, declined/cancelled sessions and future sessions do not count. Multiple sessions on one local calendar date fill one square at one intensity. The source is session history, independently of feed posts, post deletion and photos; a paginated, owner-filtered read covers the whole 17-week range beyond the schedule's 100-row limit. No quick-log records, logging controls, attendance writes or backend migrations are introduced.

Regression commands and acceptance checks: [Profile heatmap regression guide](docs/profile-heatmap-regression.md).

### Activity: stamp calendar

**Stats → Activity** and the **Activity** tab on someone else's profile show past training one month at a time instead of a week-grouped list.

- **Calendar card:** one white card (22pt radius, card shadow) with the month name (display 22; the year only outside the current year) between 44pt chevron buttons. It opens on the current month, pages back to the month of the first session and never past this month; an unavailable chevron is ink-300. A Monday-first row of single-letter weekdays (12pt bold, ink-500) sits over seven equal columns of 46pt rows.
- **Stamps:** every day with a session is a 42pt sun-100 circle stamped with the profile owner's monkey exactly as built (32pt), tilted a few degrees per date, with the date in 10pt bold at its lower right. Someone without a monkey gets the Silverback mark, as drawn, never a placeholder monkey. Other days show the date in 13pt (ink-500; future days ink-300) and today has a 1.5pt ink ring. A stamp with two or more sessions shows a ×N badge at the upper right, styled like Quick Log. Stamps drop in with `--ease-bounce` when a month appears; Reduce Motion shows them in place.
- **Picking a day:** tapping a stamp picks it (sun-400 fill, 2pt ink ring). The pick defaults to the month's latest trained day and resets when the month changes. Below the card, an eyebrow names the day ("Fri, Nov 6") over that day's ticket stubs. On someone else's profile a month without sessions reads "Nothing logged in October."; on yours the Silverback's line says it.
- **The Silverback's line (your own profile only):** the Silverback mark (36pt) beside a white speech bubble (4pt top-leading corner, 18pt elsewhere). The line is warm with a light wink, never guilting, and never compares you with anyone. A picked day speaks when it stands out, in this order: three or more sessions ("Three sessions in one day. Ice bath earned."), two sessions ("Double session day. Your legs will remember this one."), a return after 14+ days ("Back after 18 days. Good to see you back on the mat."), three or more days in a row ("Five days in a row. Your rash guard has filed a complaint."), a partner in three or more of the month's sessions ("Luana again? You two make a good team."), Sunday ("A Sunday session. Love the commitment.") and Monday ("Starting the week on the mat. Nice."). Otherwise the month speaks: 1–5 sessions "Every one counts.", 6–11 "Your washing machine has been busy.", 12+ "The mat's basically your second home.", none "Nothing logged in October. Rest counts too." (this month: "Fresh month. The mat's ready when you are."). Other people's profiles show no line.

Native: `Features/Profile/TrainingCalendar.swift` (`TrainingStampCalendar`, `TrainingQuips`), used by `ProfileActivitySection` in `Features/Profile/ProfileScreen.swift`.

### Empty Activity and Training

Use the paper canvas with a small photo-memory frame for Activity and an undated ticket for Training, reusing existing typography, surfaces, icons, and pill actions. No placeholder people, fake dates, zero-stat dashboards, or loading skeletons.

- Activity artwork (all Activity empty states: a first-time user, someone who deleted their only post, and a planned first session still awaiting its photo): **Peek-a-boo**. A Silverback hides behind the photo-memory frame, springs out past its edge with `--ease-bounce`, the camera "clicks" (a white flash over the photo slot as the icon squeezes to .86), nods, then ducks back; about a 5s loop. The mark only moves as a whole and is never redrawn. Reduce Motion shows it still, peeking.
- No completed posts or plans: “Good memories start on the mat.” Plan a training session; add existing friends by QR as the secondary action when needed.
- A friends-only plan exists but no shared post or open link-visible plan: “Your first photo is on its way.” View the plan or invitation. An upcoming link-visible plan renders its Activity ticket even without any memories. Training past cards show Complete & Share for an unlogged hosted session, or Completed once it is logged.
- No upcoming sessions/invitations: “Summon your crew” Plan a training session; Already trained? Log it is secondary.
- No personal past sessions: offer Log a past session.
- No saved technique hits on **Stats → Progress**: show the **Peek-a-boo** Silverback behind a tilted white index card with three paper rules and a coral plus. Reuse the existing mark and peek/nod phases; move the asset as a whole and hold the peeking pose with Reduce Motion. Copy: **What did you hit?** · **Your technique charts start with one log.** · **Log hits**. The action opens today’s existing Quick Log sheet. The first saved hit replaces the invitation with technique charts; removing the last log restores it. No fabricated line charts, counts or legend are shown. Hide the logging invitation when the backend does not support Quick Log.
- No goals: three athletic-tape strips with example goals ("Single leg", "RNC finish", "Knee cut") drop in one after another with `--ease-bounce`, then sway gently; Reduce Motion shows them still. "What are you chasing?" · "Name it. Bring it to the mat." · **Add a goal**, with a ghost **Import from old notebook** when available. The export steps live in a dialog shown before the file picker, not on the screen.
- An empty schedule never removes completed posts from Activity. Declined invitations do not count as upcoming plans.
- Training’s ink “How was {session title}?” prompt shows the most recent completed, unshared planned session you host. Match main’s ReadyToShare prompt: 24pt card corners, 16pt padding, a 64pt paper-2 camera tile with a 3pt white rim rotated −4° on the left, and a text/action stack 14pt away. Use a 17pt Bricolage title, inline 13pt ink-200 audience copy 4pt below, and the small coral Complete & share button 10pt below that. The audience explanation sits directly on ink. Full titles and copy wrap. Complete & share opens that session’s composer. It never appears for guests or quick logs.

Native pattern: `Prototypes/MatMind/DesignSystem/Patterns/EmptyState.swift`. Browser companion: `Prototypes/EmptyPreview/`.

### Tabs, Goals and Training

Tab bar: **Activity · Training · + (Plan a training) · Goals · Profile**. Friends is no longer a tab: it opens from Profile, and the streak reminder dot sits on the Profile tab. Activity, Training, Goals and Friends headers carry **Search**, **Notifications** (with the shared unread count), and **My code** (QR), in that order. Profile shows only its title and **Settings** gear, with all other header icons hidden. Header actions retain 44pt tap targets; titles can scale down to fit narrow screens. Other pushed screens keep their own back and action buttons.

- **Training** has **Upcoming** and **Past** tabs using the same ticket cards, spacing and layout. Upcoming shows hosted and accepted session tickets, soonest first. Pending invitations stay in Notifications → Invites and the Activity invite prompt; they appear in Training only after acceptance. Past shows sessions whose start time has passed, newest first, including sessions without a photo or shared post and completed sessions. Declined and cancelled sessions stay out. Editing the date moves a session between tabs; publishing keeps it in Past. Every upcoming ticket carries an ellipsis menu with **Share session**. For a host in the live app, it creates an invitation URL and opens the native share sheet with that URL, enabling the rich preview described below. Other participants and the demo share the existing plain-text summary (name, date/time including timezone, and gym), without granting invitation permissions. Uncompleted tickets you host also offer: **Edit session** (name, date and time, gym, note, **What we're working on**, and **Guest list**) and **Delete session** (confirmed; it comes off everyone's schedule). Focus and guest changes stay in the draft until **Save changes**. The organizer stays on the list; retained guests keep their RSVP and newly added friends receive invitations for upcoming sessions. Stats → Activity still shows shared posts.
- **Goals** lists what you're working on as white cards: name, a two-line notes preview, link/photo counts and when it's next on the mat ("On Sat with Sarah", never a score). **Add a goal** sits in the section header; its sheet has the name, notes and **References** (an **Add photo** tile and **Add a link**, each removable before saving; photos are saved when the goal is added). **Import** (in the empty state, a quiet link under the list) reads the file from Settings → Export local sessions (the .zip, or its training-v1.json): each active goal keeps its name; each task becomes a "- Task: notes" line, with its link and photos. Archived goals, sessions and reflections are left out, and importing twice adds nothing.
- **Goal page** is edited in place: the name (a 28pt display field) and next session; **Details** as a multi-line field ("-" starts a sub-point); **References** (photos, with an **Add photo** tile that opens the photo library and touch-and-hold to remove; links shown by host in mono, opening in the browser; **Add a link**). Goal photos are re-encoded as JPEG without location metadata, capped at 2048 px and stored privately on the device; an ellipsis menu with **Plan a training for this** (attaches the goal to the session you create) and Delete goal; and the primary **Save goal**, enabled once the name or details change. Leaving with unsaved edits asks before discarding. Photos and links save as soon as they're added.
- **Stats → Friends:** a card with friend avatars and the count (opens the friends list), or "Add your first training partner" (opens My code), followed by Weekly streaks and Activity.
- Goals are personal (name, free-form notes, reference links and photos). They're stored on the device per account and attached only to sessions in your own schedule until you share one. No progress, completion counts or rankings.

### Sharing goals

Sharing works like a session invite. Goals has two segmented tabs under the title, **Mine** and **Shared**; Shared carries the coral count badge while invitations are waiting.

- **Share** (the share icon on the goal page, also in its ellipsis menu) opens a sheet: "Share <goal>", a line saying exactly what goes along (notes, parts, videos, photos, links; read-only, saved edits come through), a row of training partners (56pt avatars with belt rings; a picked one gets a coral ring and check, ones who already have it read "Has it" or "Invited" and can't be picked again), **Copy a link to this goal**, a lock-icon note that the link needs a Mat Monkey account, and the primary **Share with Dani** / **Share with 2 partners**. Unsaved edits must be saved first.
- **The shared goal page** (from the notification or a link) opens with who sent it: tied avatars on the sender's friend-hue tint, "Sarah Lee shared a goal with you", belt · gym · when. Then the name (28pt), "Sarah's notes · read-only", Details, the parts (notes, video row, photos) and References. A pending invitation has a sticky footer: "Lands in Goals under Shared. Sarah's edits come through.", secondary **Decline** and primary **Add to my goals**. Accepting switches Goals to Shared with the toast "<goal> is in Shared"; declining reads "Declined. No hard feelings." An accepted goal's ellipsis menu has **Remove from Shared**.
- **Goals › Shared** lists **Invites** (avatar, "Kenji shared Berimbolo entries", what's inside · when; ghost **Decline** and inverse **Accept**) and **Shared with you** (white cards with a "From Sarah" chip on the sender's hue, the notes preview and what's inside). With nothing shared, a sunken card reads "Nothing shared yet".
- **Links** (`/goal/<token>`, valid 30 days) work for anyone with an account, friend or not. Opening one creates the same pending invitation; opening your own opens your goal. Without the app, the web fallback only says someone shared a goal and offers the App Store; it never shows the goal's content.
- Shared copies follow the owner's saves. Deleting a goal stops sharing it for everyone; blocking hides it. There's still no feed, discovery, comments or chat on goals.

Native: `Features/Goals/GoalsScreen.swift`, `Features/Goals/GoalSharing.swift`, `Features/Training/TrainingScreen.swift`, `MatGoal` and `SharedGoal` in `App/Models.swift`.

**Goal editor sheet:** the **Add a goal** / **Edit goal** header leads directly into **Goal** and **Break it down**, both using the `titleM` typography token (18pt Bricolage Grotesque). The goal field keeps its example placeholder; the parts section offers **Add a part**. Omit the introductory paragraph and the instructions about adding notes and attachments. Keep the sticky **Add goal** / **Save goal** action and the existing part editor controls.

**Goal note sections:** all parts start expanded when a goal opens. Each part expands and collapses independently; adding a part opens it without closing other parts. The default card shows only saved text and references, omitting blank entries and attachment CTAs. One **…** menu at the card level offers exactly **Edit note** and **Delete note**; deletion confirms removal of the whole card and its references. Editing reveals the objective, numbered entry fields, add/remove controls and **Done**; new cards start editing. **Done** returns to reading and **Save goal** persists changes. Only in edit mode, each numbered entry offers quiet **Link** and **Photo/video** text actions: 13pt medium Archivo labels, 16pt Lucide icons, text-tertiary color, and no filled background or horizontal padding. The link action turns coral-700 while its editor is open; disabled actions use text-disabled. Separate the actions by `space-6` (16pt), with `space-5` (12pt) above the row and `space-4` (8pt) below. Retain 44pt minimum tap areas, descriptive accessibility labels, and the horizontal-to-vertical fallback on narrow layouts.

### Share to your story

People who trained in a published memory see a plain ink **outlined curved share arrow** (`share-2`) icon button (44pt, same weight as Comment, aria "Share to your story") beside the comment count in the post's Like · Comment row. It is deliberately quiet: no tint, label or pulse, so Like stays the only coral on the card. "On N profiles" sits in the post's date line.

The button opens a sheet, **Share to your story** ("The Silverback hops on your photo. Pick its move."): a half-size live preview of the 9:16 story, a **Monkey move** picker (3-column chips), a **Show who trained** switch ("First names and gym only", on by default), the primary **Share to Instagram story** and a ghost **Save video**. The story is a paper canvas with the first photo (or a video's first frame, or the caption for note-only posts) in a tilted polaroid, the gym on a tape label, the session title and first names, and the `MMWordmark` lockup; Instagram's top and bottom overlays stay clear.

**Moves** (the official Silverback, moved only as a whole: offset, even scale, opacity; never rotated, squashed, mirrored, recolored or given props or expressions): **Oss bow** (dips and pops back, "Oss." stamps in), **Crash zoom** (slams in from 3×, the photo shakes, "Game face on."), **Duo bump** (two marks meet at the partner's friend-hue knot, "You & Sam."; only offered when someone else trained), **Tap tap** (three slams with coral rings and "tap tap tap."), **Round six** (sinks a little lower each breath, sweat drops, the round counter ticks to 6) and **Shrimp** (hip-escapes across a mat line in four hops, leaving a coral track, "Shrimped home."). Reduce Motion shows the settled pose in the preview.

Sharing renders the loop to a 1080×1920 H.264 MP4 (two passes; three for the short bow) and hands it to Instagram Stories when it's installed and `FacebookAppID` is set in Info.plist, otherwise to the system share sheet. **Save video** adds it to Photos (add-only access). Failures are an ink toast: "Couldn't make your story. Try again."

Native: `Prototypes/MatMind/Features/Activity/StoryShare.swift` (`StoryMove`, `StoryCard`, `StoryVideoExporter`, `StoryShareModifier`), button in `PostCard` (`ActivityScreen.swift`).

### External shared-link previews

Training-session links show a useful summary before opening the app: session title,
date/time with timezone, gym, confirmed participant names (up to three plus a
remaining count), and up to three top-level focus names. Full session notes and
nested focus details remain inside the app. This session summary is intentionally
visible to anyone receiving the bearer invitation link. Friend and goal links use
generic branded previews; goal content remains private.

Use the ticket motif: **paper-3** main canvas, **coral-500** date stub, ink text,
white focus chips, and the supplied monochrome Silverback on coral. Headline in
Bricolage Grotesque 800, body in Archivo, Lucide location and people icons. Design
canvas 1200 × 630. Long titles fit two lines; full metadata and the browser summary
retain the original title and details. No pretend buttons in the preview image.

An HTTPS link supplies server-rendered Open Graph / Twitter metadata and a PNG
image, and routes to the exact native invitation via Universal Links. The web
fallback has **Open in Mat Monkey** and App Store actions. It does not redeem an
invitation. After installation, return to the original link. Expired, revoked, and
cancelled session links show an unavailable state. Social apps control preview
layout and caching.

Implementation: website repository `your-note-haven`, with the read-only
`invitation_preview` RPC in this repository. Rollout: `website-link-handoff/README.md`.

### Free open mats

Members add their gym's weekly open mat; a Mat Monkey admin checks it before anyone else sees it. Every screen reuses Plan a training's pieces, nothing new.

- **Add an open mat** (Activity's **Add**, or the sticky **Add an open mat** on Free open mats) is a pushed screen laid out like Plan a training: x to close, the 30pt title field (prefilled "Saturday open mat", renamed when the day changes unless edited), then `SessionFormField`s. **When** (hint "Every Saturday" or "Sat, Nov 14"): segmented **Weekly · One-off**; Weekly shows Mon–Sun as one row of 40pt day circles (outlined, ink fill when picked, like calendar days), One-off shows Plan a training's month calendar with a single pick from today on; under either, the start time uses Plan a training's time chips with open mat presets (**10:00 AM · 11:00 AM · 2:00 PM · 5:00 PM** · **Other** with the clock icon and the time wheel). There is no end time: open mats show only when they start, like sessions, and are kept for two hours after it (so today's stays joinable while it's on). **Location** (gym search, prefilled with your home gym) has no separate City field: the city comes from Apple Maps for the picked suggestion and shows as one 13pt line with a globe ("In San Francisco. Once it's live, members whose home gym is in San Francisco can see it and join."), or "We couldn't place this gym. Pick it from the suggestions." **Style** (segmented Gi · No-gi · Both). **What's available** (hint "3 picked") is a 4-column grid of 84pt tiles (radius 14) with a 24pt Lucide icon over a 12pt label: Showers `shower-head`, Gi loan and No-gi loan `shirt`, In-house sandals `footprints`, Nail clippers `scissors`, Towels `towel-rack`, Parking `square-parking`; unpicked tiles are white with the default border, picked ones fill ink with paper text, like picked tags. **Description** is optional ("Mat fee, where to park, where to sign in"). The sticky footer has a 13pt line (what's missing, else "We check every open mat before it goes on the map.") and the primary **Send for review**. Sent: the form stays on screen (locked) under a centered modal, **Sent for review** (or **Sent again for review** when fixing) · "It usually takes less than 2 hours to approve. You'll get a notification once it's published." · primary **Done**. Done, or tapping outside the modal, closes the form back to where you were.
- **Fix your open mat** is the same screen, filled in, with the admin's note on top in a white card (Silverback tile, "Note from Mat Monkey"), and **Resend for review**. Live open mats can't be edited here.
- **Open mats in town** (pushed): **Near you** with the city as meta, other people's live open mats as Coming up cards (kind row, ticket, **Join open mat**), soonest first; **Yours** lists your own with the same card, the status badge (In review · Needs a tweak · Live) in the kind row, the admin's note in quotes and **Fix and resend** when sent back. Your own live open mats always show, whatever your home gym's city. No home gym: "Add your home gym in Account to see open mats near you."
- **Open mat details** (tapping any open mat ticket, or the "is live" notification) mirror a training session's details: back, and for the organizer an ellipsis menu (**Fix and resend** when sent back, destructive **Unpublish open mat**); the big ticket; a white info card (venue · city, schedule, Every week / One-off, style); the description in quotes; **What's available** as icon badges; **Who's coming** (partners named with their avatars, everyone else counted) and "Added by Marco. Checked by Mat Monkey." Your own not-yet-live open mat shows its status badge and the admin's note above the ticket. Footer: **Join open mat**, or **You're going** with a ghost **Can't make it**; the organizer gets a secondary **Unpublish open mat** (live) or **Fix and resend** (sent back).
- **Unpublish** asks first, like Delete session: "Unpublish Saturday open mat?" · "It comes off the map, and the 3 people going get a notification." · destructive **Unpublish** / **Keep it**. It leaves the map, Free open mats, the review list and Yours at once; everyone going to an upcoming date gets "**Natalie** unpublished Saturday open mat at Rogue Jiu-Jitsu. It's off the map." (opens Open mats in town, where notified participants retain the ticket under **Cancelled** with a **Cancelled** badge, no tap action and no join button). The cancelled date stays fixed and the card is separate from live discovery. Toast: "Unpublished. It's off the map."
- **Who sees whom:** live open mats show to members whose home gym's city matches. A shared link also grants its recipient access to that date outside their city. Attendee names and photos follow the existing open mat attendee list. No chat, no rankings.
- **New open mat near you:** the first time an admin approves an open mat, everyone whose home gym is in the same city (same city name, ignoring case and spaces) gets one notification for it, one per open mat, no daily cap. Not the creator, not people blocking or blocked by them, and not one-offs that already ended. It comes from the Mat Monkey team: push title "New open mat near you", body "Saturday open mat at Rogue Jiu-Jitsu · Every Saturday, 11:00 AM", delivered quietly (no sound, like the session-day reminder). Approvals between 8 PM and 9 AM local wait until 9 AM, and one unpublished meanwhile isn't pushed. In Notifications it's the Silverback tile with a coral `map-pin` glyph, "**Mat Monkey** New open mat near you", the open mat in quotes and a ghost **View**; tapping opens the open mat's details. The city is saved privately from your home gym. City open mat alerts are on for everyone by default, with no account-level toggle.
- **Share an open mat:** every live open mat's details have an ellipsis menu with **Copy link** (`link`); organizers retain their existing management actions. Success uses the existing **Invite link copied** toast. Recipients follow the training invitation website/sign-in flow into open mat details, with the existing **Join open mat** / **Can't make it** controls. Copying and opening never change attendance. Links are for the displayed date, expire when it ends and stop working when unpublished or sent back. The web preview shows the date, time, title, gym and count without attendee identities or private notes.
- **Open mat review** (admins only): Profile › Account shows **Open mat review** (shield icon, "(2 waiting)"). The pushed screen has segmented **Waiting (n) · Sent back · Live** tabs and one white card per submission: creator and @username, status badge, title, schedule · style, venue · city, amenity badges, their description, the last note, a **Note to Natalie** field and **Send back** (secondary, needs a note) + **Approve** (primary, note optional). Live ones offer only Send back, which takes them off the map.
- **Notifications** from the review come from the Mat Monkey team: the Silverback tile with a status glyph, "**Mat Monkey** Your Saturday open mat needs a tweak", and the note in quotes. Tapping the notification opens the review feedback; there is no **Fix and resend** button in the notification. Approval reads "Your Saturday open mat is live" with the note or "Anyone in San Francisco can join it now." and opens the open mat's details. Admins get "Open mat to review", which opens the review screen.

Native: `Features/OpenMats/OpenMatScreens.swift`, `App/OpenMats.swift`. Backend: `supabase/migrations/20261110120000_open_mat_submissions.sql` `20261111120000_one_off_open_mats.sql` (one-offs leave the map once they end; Parking) `20261112120000_unpublish_open_mats.sql` (`unpublish_open_mat`) and `20261113120000_open_mat_city_alerts.sql` (`set_home_city`, `set_open_mat_alerts`, the city announcement) and `20261114120000_open_mat_start_times.sql` (start-time-only wording) (`open_mat_board`, `submit_open_mat`, `review_open_mat`, `set_open_mat_attendance`). Admins are rows in `private.app_admins`.

### Train with people you know (Activity)

A white card (22 radius, card shadow) between the Activity cards above it (This week, Invites, the share prompt) and **Free open mats**. It shows whenever at least one person qualifies, and never as an empty state.

- **Who:** people matched from your contacts, people who train with your training partners (your circle), and people who list the same home gym. Gyms match ignoring case and extra spaces. Never yourself, people you already follow or train with, or blocks either way. Each person gets one reason, strongest first: **In your contacts** (plum-100 chip, plum-700, `user-check`) → **Trains with Sarah** or **3 shared partners** (mint, `users`; most shared partners first) → **At Tidewater BJJ** (sky, `map-pin`).
- **Layout:** title **Train with people you know** (display 18) with a 44pt ghost `x` (**Dismiss suggestions**) on the right; the subtitle names the one source when only one qualified ("Teammates at Tidewater BJJ you don't follow yet.") and otherwise reads "From your gym, your contacts and your partners' partners." Below, one sideways rail of 148pt paper tiles (22 radius): a 60pt avatar with belt ring, name (display 16), the reason chip, "Blue belt", and a full-width small inverse **Follow** pill with `user-plus`. Tapping the tile opens the profile. Up to 8 tiles, then a paper-2 **See all** tile that opens Search.
- **Follow:** the same explicit follow as Search or scanning a code, instant and mutual. The pill turns into a secondary **Following** with `check` (bounce), and the tile leaves after 1.5s. Following everyone hides the card.
- **Dismiss:** one tap on the `x` hides the card at once, with no confirmation. A paper-2 row (14 radius) takes its place for 5 seconds: "Hidden. New faces will bring it back, or find people in Search." with a secondary **Undo**. The card stays hidden until someone who wasn't on it when you dismissed it qualifies (a new gym mate, a new contact match, a partner's new partner). Dismissal is kept per account on the device.
- **Privacy:** gym mates come from `gym_mates()`, which returns only the profile card (name, @username, belt, stripes, gym, monkey), at most 20, and never widens profile RLS, name search or the circle. After onboarding, iOS asks for Contacts access once. With access, the app sends normalized numbers for private matching at most once per day and keeps only returned profile cards on the device; it never stores or uploads contact names.

Native: `FollowSuggestionsSection` in `Features/Activity/ActivityScreen.swift`, `AppModel.followSuggestions(keeping:)`, `showsFollowSuggestions`, `dismissFollowSuggestions`, `loadFollowSuggestions`. Backend: `supabase/migrations/20261108140000_gym_mate_suggestions.sql` (`gym_mates`).

### Search & people profiles

**Your circle** is your training partners plus the people they train with (one shared partner is enough). Name search and Search's **Suggested for you** come from it. Activity's **Train with people you know** card also suggests people who list your home gym or whose confirmed number is in your contacts. Explicit username search can find someone outside your circle; following that account has the same behavior as scanning their code. Circle members can see each other's name, belt, gym and photo.

- **Profile navigation:** tapping a member name or avatar in a post, comment, participant list or shared-goal sender opens that member's profile. Inline names keep their existing typography and link by member ID; tapping your own name opens your Profile tab. In Notifications, names and avatars are plain content: tapping them opens the notification's destination, just like the rest of the row. Comment expansion, RSVP and guest selection keep their separate actions.
- **Entry:** a round paper-2 **Search** button (Lucide `search`) in Activity, Training, Goals and Friends headers, before Notifications and My code. It pushes Search from the current screen; Back returns there.
- **Search**: back button and a search field ("Search name or @username") at the top. Before typing, **Suggested for you** · "People who train with your training partners": a plain list, most shared partners first. Rows show a 48pt avatar with belt ring, name (display 16), @username, gym and mutual partners. The row opens the profile; **Follow** sits on the right as a small inverse pill with `user-plus`, and turns into a secondary **Following** pill with `check` (tap again to unfollow). Name search matches word starts in your circle. At three valid username characters, a debounced server lookup adds up to 20 username prefix matches from outside your circle, with optional `@` and case-insensitive matching. Username results come first and duplicates are removed; results include an xs belt strip with belt · gym. Blank, short and malformed queries never enumerate accounts. Blocked accounts and yourself are omitted. Show loading and retry states; ignore cancelled responses. No match: "No people found", with a hint to check the username or scan a code. Follow is disabled while saving and restores its prior state if saving fails.
- **Someone else's profile** reuses the personal profile header (80pt avatar, 28pt name, @username · gym, belt strip), then the same partners row as your own profile (a 30pt avatar stack, "12 training partners", chevron) that opens **Rafa's training partners**: the full list, **Your training partners** first, then **Others**, in Search's row style. Then a full-width primary **Follow Rafa**, or a secondary **Following** that opens an "Unfollow Rafa?" sheet ("You can follow again anytime"). Two underline tabs only: **Activity** (the stamp calendar below, stamped with Rafa's monkey and without the Silverback's line; ticket stubs' "with …" lists everyone but the profile's owner) and **Gallery** (3-column photo grid by month). No Progress and no Training partners tab. A closing line explains the scope: "You see the sessions Rafa trained in with you or your training partners."
- **Partner lists** are visible for anyone in your circle, and include people outside it: every row has Follow (your own partners included), and you can open their profiles. People outside your circle appear only through explicit username search, not suggestions, and show no partner list of their own before connecting.
- **Following** and QR scanning create the same mutual training-partner connection, instantly and without approval. Both partners see each other's activity, can invite each other, and can explicitly share notes and goals. Unfollowing removes the connection both ways; blocking also prevents reconnection. Tapping anyone, training partners included, opens this same profile page. A training partner's version adds your streak line under the header ("8-week streak together · 31 sessions together", flame only while the streak is live) and a secondary **Invite to train** beside Follow, which keeps the streak journey (Stats → Friends → partner → invite).

Native: `PeopleSearchScreen`, `PersonProfileScreen`, `AppModel.circle` / `following`. Backend: `supabase/migrations/20261104150000_people_and_follows.sql` (`follows`, `in_circle`, `my_circle`, `set_follow`), `20261104160000_partner_lists.sql` (`partners_of`) and `20261105181902_username_people_search.sql` (`search_usernames`, `follow_username`).

### Contact suggestions

New members confirm a required phone number before their profile is created. A confirmed new profile starts with **Find me by number** on, so teammates who already have that number can receive an **In your contacts** suggestion. Existing members keep their current setting, and Account always allows switching it off.

Existing members with a complete profile but no Auth-confirmed number get one account-scoped what's-new sheet on Activity after their contact-discovery status loads. It has priority over stamps, monkey, extras and widget announcements, still obeys the one-sheet-per-launch rule, and never appears over a pushed screen or onboarding. The first state uses **One quick thing**, **Let your crew find you.**, the body “Add and confirm your number. Training partners who already have it can find you on Mat Monkey.”, a required mobile-number field with country calling code, the private-matching note, **Text me a code**, and **Maybe later**. The code state uses **Check your texts.**, a masked destination, one-time-code autofill, **Confirm my number**, and **Use a different number**. A successful confirmation enables discovery; Maybe later, a swipe, or success retires the sheet for that account, while Account keeps the permanent control. The illustration reuses the original Find your crew composition: the unmodified `SilverbackMark` centered on `paper-2` with five colored user bubbles; only the bubbles bounce into place, and Reduce Motion shows the final layout. Native: `PhoneDiscoveryPromptSheet` in `Features/Friends/RollCallScreen.swift`, presentation and priority in `App/AppShell.swift` and `App/AppModel.swift`.

After the widget and stamp introductions finish, iOS asks for Contacts access. There is no separate contact-matching screen, Friends card, Search button, picks grid or bulk-follow step. If access is granted, Mat Monkey matches in the background and puts relevant people into Activity's existing **Train with people you know** card. Every connection remains explicit: the member must tap **Follow**, and nobody is told that a lookup happened. With access already granted, matching refreshes when Activity loads or the app becomes active, at most once per 24 hours.

- **Find me by number:** in Account, a plain form row with one 14pt bold display label, a 16pt `info` icon in a 44pt button, and the standard 52×32 `MMSwitch` with a 44pt touch target. The helper reads "Teammates with your number can see you in suggestions. Your number stays private." Once confirmed, a compact row shows a mint-700 `circle-check`, "Number ending 4567" and a secondary **Change**. The info sheet explains that teammates see name, gym and belt, matching uses a scrambled copy of the confirmed number, Mat Monkey never texts contacts, and switching off removes the member from future matches immediately.
- **Privacy:** contacts are read on the device. Only phone numbers, normalized to E.164, are sent, at most 1000 per check and 5000 per day, and they're compared against keyed hashes and never stored. Contact names never leave the device. Your own number is matched only while it is confirmed through Supabase Auth and the setting is on. A changed number needs switching on again. Matches carry name, @username, belt, stripes, gym and monkey only, and blocked people in either direction never match. Matching widens nothing else: profile RLS, circle suggestions and name search stay as they are.

Native: `FollowSuggestionsSection`, `FindMeByNumberSection`, `App/ContactRollCall.swift` (`PhoneNumbers`, `ContactBook`, `AppModel.syncContactSuggestions`), `LiveMatMindRuntime.matchContacts`. Backend: `supabase/migrations/20261107213000_contact_roll_call.sql` and `20261114012249_contact_discovery_default.sql`. Setup: `docs/contact-roll-call.md`.

### Calendar sync (Account)

Profile › Settings gear › Account, right after **Find me by number** (live accounts only). Same row pattern: a 14pt bold display label **Add to my calendar** with the standard 52×32 `MMSwitch`, then a 13pt tertiary helper: "Sessions you plan or join go on your calendar, and move when plans change." Off by default.

- **On:** a paper-2 card (radius 22, 16pt padding, 14pt spacing) holds two `MMRadio` rows, **Apple Calendar** ("On this iPhone") and **Google Calendar** ("Uses your Google account"), a 1pt `border-default` rule, then one status line in 13pt with a 14pt icon: mint-700 `circle-check` "3 upcoming sessions on Apple Calendar" (or "All set. New plans will show up on …" with none), and "Adding your sessions to …" while the first pass runs.
- **What syncs:** sessions you host or said yes to that haven't started, the same set as the Next session widget. Each event reads "BJJ · {title}", the gym as its location, two hours long, a 1-hour reminder, and notes with partners' first names ("Training with Sarah & Alex"), the focus list, the session description and "Added by Mat Monkey". Partners are never added as guests and private goal notes never leave the app.
- **Changes:** a new time, title, gym, crew or focus updates the event. Cancelled, declined or left sessions that are still ahead are removed; ones that already happened stay as history. An event the member deleted in their calendar isn't re-added until the session changes. Switching calendars moves upcoming sessions to the new one. Turning sync off or signing out removes upcoming Mat Monkey events and leaves past ones.
- **Apple access off:** coral-700 `circle-alert` "Calendar access is off for Mat Monkey, so your sessions can't be added." and a ghost **Turn on in Settings** (`calendar`). Returning to the app re-checks access.
- **Google not connected:** a 13pt secondary note ("Connect your Google account once. We only add and update Mat Monkey sessions, nothing else on your calendar.") and a full-width secondary **Connect Google Calendar** (system sign-in sheet; "Connecting…" while open). A revoked connection returns to this state. Builds without a Google client ID show "Google Calendar isn't available in this version yet."
- **Errors:** coral-700 "Couldn't update your calendar. We'll try again soon." The next refresh retries.

Native: `Features/Profile/CalendarSyncSection.swift`, `App/CalendarSync.swift` (`CalendarSync`, EventKit full access, Google Calendar API with PKCE and `calendar.events` scope), `AppModel.syncCalendar` called from `LiveMatMindRuntime.sync`. Settings, event references and Google tokens are isolated by Mat Monkey account. Failed offline removals persist for cleanup retries, including after sign-out; another account never inherits that connection. Setup, privacy disclosure, Google verification and device checks: `docs/google-calendar-setup.md`. Design canvas: Calendar Sync Directions (Claude design artifact), P1.

### Monkeys

Every member can have a **monkey**: a minimal two-color face that sits **right after their name**, about the height of the text. It never replaces the avatar; photos, initials, belt rings and friend hues stay as they are. No monkey yet means just the name, with no placeholder. The one exception is the host tile on invitation cards (see Notifications: All and Invites), where a host without a monkey shows the Silverback.

- **Drawing:** a round fur head, two ears with light centers, a peanut-shaped white face mask, dot eyes and a single mouth line, all drawn in the fur color. No backdrop circle, outline, blush, highlight or attire. It's a separate character from the Silverback, which is never redrawn.
- **Options (three, plus extras):** **Mood** (Oss., Good rolls, Game face, Round six, Side-eye, Tapped), **Fur** (Midnight `ink-900`, Charcoal `ink-700`, Smoke `ink-500`, Ginger `coral-700`, Navy `sky-700`, Grape `plum-700`, Moss `mint-700`; dark tokens only, at least 3:1 on white, because the features are drawn in the fur color. Monkey fur is the one place friend-hue 700s appear outside a friendship, and a monkey's fur never signals one) and **Haircut** (Clean, Tuft, Fringe, Mohawk, Top knot, Curls). The face is always white. A monkey that isn't built yet (the invitation sheet, the Account row) is drawn in `ink-300` (`--text-disabled`), never faded with opacity.
- **Extras:** optional accessories worn on top of the face, one per spot, so up to three at once. **Head** (Ear guards, Headband), **Eyes** (Specs, Shades, Goggles, Bandit, Luchador, Sleep mask) and **Mouth** (Mouthguard). The luchador mask covers the head but leaves the eye patches and muzzle open, so it takes the Eyes spot and still goes with head and mouth extras. Flat shapes, no outlines, no gradients, same 200 grid as the face. Anything on the eye patches (Specs, Shades) is drawn in the fur color, like the eyes; gear and masks are `coral-500`, which flips to `ink-900` on Ginger fur so it never blends in. Each extra leaves the eyes or the mouth free so the mood still reads; the mouthguard replaces the mood's mouth with an open grin. Extras are face-only: no clothing. New and random monkeys start with none, and nothing unlocks them.
- **Sizes:** 28 on profile headers, 20 in post headers and lists, 16 in comments and tickets. Inside a sentence ("Sam trained with Lena & Kenji") each first name carries its own monkey.
- **Builder:** a large preview, a "Name + monkey" chip, one hint line, a segmented **Mood · Fur · Haircut · Extras** control and a 3-column grid of white tiles. Every tile shows a fixed default monkey (happy, midnight fur, tuft haircut, no extras) with only that option applied; thumbnails stay the same as selections change. The large preview and name chip reflect the current selections; the selected tile gets a 2pt ink border. Changes pop with `--ease-bounce`; Reduce Motion skips the pop.
- **Extras tab:** every extra in one place under Head, Eyes and Mouth headings (each with a short note: Mat gear, Eyewear and masks). Tiles always show the fixed default monkey wearing only that extra, including while selected; a picked tile gets the 2pt ink border plus a 22pt ink check badge, since several can be picked at once. Picking another in the same spot swaps it; tapping a picked tile takes it off. While anything is worn, the hint line becomes one white chip per extra ("Headband ×"; tap to take it off) and the footer adds a ghost **Clear all** before the primary button. Hint with nothing worn: "Mix up to three: one per spot."
- **New members:** profile setup is four steps. 1 Details ("First, who's rolling?", button **Next**) · 2 **Meet your monkey** (a random one is already waiting; Build my monkey, or Keep this one / Skip) · 3 **Build** ("Looks like me") · 4 **Reveal** ("Looking sharp, Sam.", a tilted polaroid and a name-row preview) with **Complete my profile**, which saves the profile and the monkey together. A valid phone number is required in step 1 ("Required and private. We'll text a code to confirm it's yours before setup finishes."). **Text me a code** sends the Supabase/Twilio OTP; the six-digit **Confirm number** step has one-time-code autofill, and **Next** stays disabled until Auth reports success. An interrupted setup restores an already-confirmed number instead of texting it again. New confirmed profiles start discoverable by number. Onboarding continues directly to widgets and stamps; after the final sheet, iOS asks for Contacts access and matches suggestions into Activity.
- **Existing members:** one sheet on Activity, once the feed is up, never over a pushed screen: "Your monkey's waiting, Lena." · "Your monkey goes next to your name." · **Build my monkey** / **Maybe later**. Building opens the builder over the current screen; **Save my monkey** closes it onto the same screen, refreshed with the monkey after their name, and the toast "Fresh monkey on the mat". Maybe later (or swiping the sheet away) ends the invitation; **Account** keeps a **Build my monkey** row (later **Edit my monkey**).
- **New gear (members whose monkey predates extras):** one sheet on Activity, same rules as above (once the feed is up, never over a pushed screen, never right after "Your monkey's waiting"). The picture is *their own* monkey on a `surface-sunken` panel (28 radius, 168pt) trying on three looks: Side-eye in Specs (84pt, −10°), Good rolls in Headband + Shades (124pt), Oss. in the Luchador mask (84pt, +10°). Title "Your monkey got new gear, {first name}.", body "Ear guards, shades, a luchador mask and more. Mix up to three.", primary **Try on extras** (opens the builder in edit mode on the Extras tab), ghost **Maybe later**. Either button or a swipe answers it for good. Skipped for members already wearing extras, members who saved their monkey since extras shipped, and anyone still setting up their profile (they meet extras in the builder).
- **Storage:** `profiles.monkey` holds `mood.fur.haircut` (null until built), changed only through the `set_monkey` command and returned in the snapshot like the rest of the profile. Extras live in `profiles.monkey_extras` as `head.eyes.mouth` with `none` for an empty spot (null when nothing is worn), set through `set_monkey`'s optional `extras`. Leaving `extras` out keeps the current extras, so older clients can't wipe them; removing the monkey removes them. Clients that don't know extras still draw the monkey.

Native: `DesignSystem/Components/Display.swift` (`MMMonkey`, `MMMonkeyLook`, `mmMonkey`, `mmMonkeyText`), `Features/Profile/MonkeyScreens.swift`, profile setup in `MatMind/App/MatMindRoot.swift`. Backend: `supabase/migrations/20261104170000_monkey_avatars.sql`, `supabase/migrations/20261107040000_monkey_extras.sql`.

### A month in review

A look back at last month's training, told by the Silverback. It encourages, never scores: no comparisons with other people or with earlier months. Design canvas: Month in Review (Claude design artifact).

- **When:** the review of the month just ended is ready at midnight on the 1st, in the member's timezone, every month, quiet or not. Members who join on or after that midnight never see or receive the previous month's review; their first review arrives after they have been a member during a reviewed month. A sun-400 card sits first on Activity (above This week) for **two days**, the 1st and the 2nd, then leaves on its own: **A month in review** · **Your October, rolled up.** · "Eight cards and a few opinions from the Silverback." · inverse **Roll through it** · "Here until Monday night", with a tilted polaroid of a photo from the month when there is one. Nothing dismisses it and nothing brings it back.
- **Push:** one at 10:00 AM local on the 1st, to every eligible member with a device: **Your October, rolled up.** / "The Silverback kept notes all month. Take a look before it's gone on Tuesday." Push only (never in the Notifications list); tapping it opens the story, or says "That review has rolled off. The next one lands on the 1st." after the two days.
- **Story:** eight full-screen cards with a segment bar, a share arrow (jumps to the last card) and Close. Tap the right side to go on, the left edge to go back. Flat grounds only: cover sun-400, sessions paper, days ink-900 (echoing the quick-log strip), partner mint-100, technique coral-100, photos paper-2, topic sun-100, share paper.
  1. **Cover:** "Your October, rolled up." and the Silverback.
  2. **Sessions you planned or joined:** every session that month you host or are going to, as a count with up to three ticket stubs.
  3. **Days you trained:** days with a quick log, on a Monday-first month grid (coral-500 fills).
  4. **Your most dedicated training partner:** whoever shared the most of those sessions (ties go to the most recent), as tied avatars, their name and monkey, and the streak belt when the streak is two weeks or more.
  5. **What you landed most:** the top technique from Log techniques that month, with up to three more as white pills. Techniques are the member's own list, so the card never calls one a submission.
  6. **Photos from the mat:** up to six polaroids of photos saved to that month's sessions.
  7. **New on your mind:** one new topic from goals started and session goals set that month, with a note and a session goal quoted on white cards.
  8. **Share:** the month as one sentence on a sun-400 card, each fact a tilted pill ("I showed up for 9 sessions, trained 14 days, mostly with Lena, landed Armbar ×11 and fell for Half guard sweeps."), three small polaroids and the lockup. Facts with no data drop out of the sentence. Primary **Share my October** exports a 1080×1920 image to the system share sheet. This sentence is the one place the app speaks as "I", because the member posts it as their own.
- **Empty cards teach the feature.** A card with no data stays in the story: its headline says so ("Nothing logged. Yet.", "Still a mystery.", "9 sessions, zero evidence.", "A solo month.", "Nothing new written down. Yet."), the Silverback names what's missing, and the one primary button goes where that data is captured: **Log today's training**, **Log techniques**, **Add a photo to a session**, **Plan a training**, **Start a goal**, each with a one-line note. With no quick logs, the days grid outlines the days that had a planned session in dashed coral-300.
- **The Silverback's lines** sit on a white card under each card, labelled "The Silverback", beside the official mark (as drawn: no moods, no props). They come from a fixed, reviewed library (`MonthReviewQuotes`), chosen by how much there is to say (none / a little / some / a lot) and filled with the member's numbers and names. A member sees the same line all month and never the same one two months running. A little sassy, never guilt, never "we", no emoji. Nothing is generated at runtime.
- **The one model call** names the new topic. The app sends that month's goal titles, goal notes and session goals (and a few earlier titles for contrast) to the `month-review-topic` function, which returns a two-to-four-word topic or nothing. It runs once per member and month, the answer is kept on the device, and nothing is stored on the server. Offline or before the function ships, the card uses the newest goal or most repeated new session goal instead.
- **Type:** review cards use poster numerals above the type scale (Bricolage 800 at 128pt for counts, 64–88pt for names and headlines, tracking −0.04 to −0.05em). They exist only on these cards.

Native: `App/MonthReview.swift` (`MonthReviewPeriod`, `MonthReview`, `MonthReviewQuotes`), `Features/Review/MonthReviewScreen.swift`, the entry in `Features/Activity/ActivityScreen.swift`. Backend: `supabase/migrations/20261116120000_month_in_review.sql`, `supabase/functions/month-review-topic`. Rollout: `docs/month-in-review.md`.

### Home-screen widgets

Two independent widget kinds, each small (5 weeks) and medium (12 weeks), with no settings: **Your rhythm** ("How much you’ve trained lately, and a one-tap way to log it.") and **Next session** ("When and where you’re training next, and who’s coming."). Code: `MatMonkeyWidgets/`; the app writes a snapshot to the App Group `group.com.tienmai.intentionaltrainingnotes` (`Prototypes/MatMind/App/WidgetBridge.swift`) and widgets only read it.

- **Your rhythm:** the Stats › Your rhythm grammar at glance size: Mon–Sun columns, oldest left, coral-500 trained (one fill however many sessions), paper-3 no entry, outlined future, a 1.5pt ink ring on today. Copy: **{n} sessions this month**, then on medium **on {d} days**, **{d} days, today included** or **{d} days · twice today**. A session is any day entry behind the ×N badge (quick logs plus past sessions you hosted or joined). The only button, **Log training**, is an App Intent that opens the app on today’s Quick Log (or **What are you logging?** when today has a plan); it stays after you’ve trained. Anywhere else opens Stats › Progress. First use reads **Your rhythm starts with one log.**; accounts without Quick Log show no button.
- **Next session:** the Training ticket stub in the organizer’s friend hue (coral when you host). Order: **Today/Tomorrow/weekday · time**, title (2 lines), gym (1 line), up to 3 avatars + N with **with Sarah, Alex & Priya**. Only sessions you host or accepted; pending invitations never appear (an empty widget may name the inviting host only). It reads **Now · until {end}** from start to end (start + 2h until sessions have end times), then moves on. Empty: Silverback + **Nothing planned yet** · **Rolls are better with friends.** + **Plan a training**. Tap opens session details.
- **What's new (existing members):** one sheet on Activity with the New gear rules (once the feed is up, never over a pushed screen) and one what's-new sheet per launch, so it never follows another sheet. It waits until the monkey sheets are answered or don't apply, and shows only with Quick Log on the account and when WidgetKit reports no Your rhythm widget (unknown means no sheet). The picture is the small Your rhythm widget on a `surface-sunken` panel (28 radius, 168pt). Title **Log training in one tap**, body “Your rhythm opens today’s quick log from your home screen.”, primary **Show me how**, ghost **Maybe later**. Show me how swaps in **Track your training** with three separate visual instruction cards: **Press and hold** (an empty Home Screen area) · **Open the widget gallery** (Edit → Add Widget) · **Add Your rhythm** (pick Mat Monkey, choose a size, and place it). **Got it** and **Maybe later** remain available below the steps. Any answer or a swipe ends it for good. New members see this sheet directly after profile setup; their required phone was already confirmed in Details. **Got it** or **Maybe later** on widgets swaps to the stamp preview; a widget swipe closes that sheet before re-presenting stamps. The stamp preview uses **Your training story** instead of What's New. **See my stamps** finishes onboarding and opens Stats › Activity; **Maybe later** or a stamp swipe finishes on Activity, then contact matching may request system permission. Remember both answers per account so neither Activity announcement repeats on later launches. An interruption before either answer retains that step's later-launch announcement as a fallback. Native: `WidgetPromptSheet` in `Features/Activity/QuickLogSheet.swift`, `shouldAnnounceWidget` in `App/AppModel.swift`.
- **States:** placeholder (redacted), signed out (Silverback + **Sign in to see …**; sign-out clears the snapshot), stale after 6h (**As of 9:40 AM**, cloud-off). Dark maps to existing tokens (ink-900 ground, paper/ink-200 text, ink-700 empty cells, friend 700 stubs). Tinted/clear marks counts, trained cells, stubs and buttons accentable; the Silverback keeps full color. Increase Contrast moves coral fills to coral-700.
- **Lock Screen (iOS):** both kinds also support inline, circular and rectangular accessory families. Your rhythm shows the monthly session count and opens Stats; Next session shows the day/time (or Now/Cancelled) and opens that session. Empty Next session opens Plan a training; signed-out widgets open the app. No direct logging action in these compact sizes. Use system vibrant foreground rendering and `AccessoryWidgetBackground` for circles, with the existing Bricolage/Archivo type and Lucide glyphs. Mark account content privacy-sensitive so the system can redact it while locked. Stale content uses cloud-off and an **As of …** caption on rectangles, **Cached** on circles (cancelled sessions retain **Cancelled**). Adding widgets remains a manual system action; onboarding focuses on the Home Screen flow. See [device checks and Android status](docs/lock-screen-widgets.md).
- Design canvas: Mat Monkey Widgets (Claude design artifact). Cancelled sessions have a widget state but the snapshot omits cancelled sessions today, so they currently drop out.

### Phone number & contacts suggestions (proposed)

> **Status: proposal, not adopted.** Two parts conflict with current rules and need sign-off before build: contact-matched friendships use a **request + accept** (§9 says friends connect instantly via QR with no requests), and contact matching is a narrow form of **discovery** (§9 says never public discovery). Proposed amendment: QR stays instant; requests exist only for contact matches; suggestions only ever show people whose number is already in your contacts. Until adopted, §9 wins.

**Sign-up.** On "First, who's rolling?" the phone number becomes required (coral asterisk, like Name, Home gym and Belt). Helper with the lock icon: "Private, never on your profile. Partners who already have your number can find you here." The footer action becomes **Text me a code** → **Verify your number** ("Check your texts", six 60pt code boxes on 14 radius inputs, Change number, "No code? Resend in 0:24", **Verify & continue**). Numbers are stored in E.164 and stay in account settings, readable only by their owner.

**Contacts primer.** Before the system permission prompt: the Silverback mark (the brand file, unchanged) peeks over an ink-outlined phone while a contact list scrolls; matched rows get a success check with `--ease-bounce` and a float-shadow "Found one" pill pops in, then it loops (~5s). Only the whole mark moves, never its expression; Reduce Motion shows one still frame. "Your crew might already be here" · three promises (Matched privately · Nobody gets texted · Friends only with a yes) · **Check my contacts** / Not now. "Matched privately" requires numbers to be hashed on device before matching; change the copy if the implementation differs.

**Activity.** "Already on the mat · N people from your contacts" heads the feed: a horizontal row of 156pt white suggestion cards (60pt avatar, name, belt + gym, "In your contacts", secondary sm **Add friend**, × to hide, **See all**). Suggestions use neutral paper-2 avatars; a friend hue is assigned only once the friendship exists. Sending turns the button into a paper-2 **Requested** (tap to cancel) with an ink toast "Request sent to Sarah". The recipient sees "Tien wants to train with you · gym · Has your number" with **Not now** / **Accept**. Accepting turns the card into the new friend's hue-100 with tied avatars: "You & Tien are friends · Roll together by Sunday to start your first week" and **Invite Tien to train**. Suggestions never appear inside posts and never let anyone join a session.

**Existing accounts.** Accounts without a number get a non-dismissable sheet: "Add your number to keep rolling", the phone field, **Text me a code**, and a "Why a number?" link.

**Open:** one-way vs mutual matching (and whether to show "Has your number"); grace period for existing accounts; code-error, contacts-denied and no-matches states; the incoming-request push.

Browser companion: `Prototypes/ContactsPreview/`.

## 9. Guardrails
**Always**
- One primary button per screen.
- Coral is the only primary accent.
- Flame color only for streaks.
- Belt colors only to represent rank.
- Each friend keeps one hue everywhere.
- Posts originate only from completed sessions.
- Sentence case everywhere.

**Never**
- Free-form posts.
- Public browsing or matching. Name search and Search's suggestions stay inside your circle. Activity may also suggest people who list your home gym or whose confirmed, discoverable number is in your contacts; explicit username lookup is available to follow someone as you would by scanning their code.
- Group chat / DMs.
- Daily streaks.
- Leaderboards.
- Badges or milestones.
- Performance analytics.
- Avatar options beyond the monkey (mood, fur, haircut and the extras listed in Monkeys): no outfits or clothing, photo filters, extra colors, or extras that unlock.
- Emoji in UI chrome.
- Gradients as decoration.
- Pure black text.
- Altered, redrawn or recolored logo (use `assets/brand/` files as-is).

**Product constraints (MVP)**
- Activity shows upcoming link-visible session tickets and posts tied to completed sessions; the completion flow remains the memory composer.
- Join sessions via invitation, direct addition, a valid link (Mat Monkey account required), or a friend's upcoming link-visible ticket in Activity. No public discovery of strangers.
- Only the organizer can publish, edit, or delete the shared Activity post; participants can like, comment, and remove themselves. Confirmed attendees can separately post one session photo each after training, replace it or remove it. Show the author's name, their optional comment, then their photo in both session and post details, directly on the paper canvas, with no white wrapper, inset or outer shadow. Empty comments add no space. Rounded photos span the screen's content width; separate contributions by 24pt. Only the author's own entry has a menu. A participant photo does not publish an Activity post or change attendance. Photos stay below the session focus and use the existing session audience.
- Friends connect instantly via QR, with no requests or approvals.

## 10. Working with this system (for Claude)
1. Read `DESIGN.md`, then `.claude/design-system-spec.json` for exact values.
2. Link `styles.css` (or the five token files) and use `var(--…)` tokens, never raw hex in UI code.
3. Reuse components from `design-system/components/` before inventing new ones; match their `.d.ts` props.
4. Copy icons from `assets/icons/` and fonts from `assets/fonts/`; don't hand-draw SVGs or use emoji.
5. When adding a token, update the CSS first, then regenerate the spec JSON / Tailwind preset and this file.
6. Native iOS (SwiftUI): mirror the semantic aliases as `Color` assets with the same names (`bgApp`, `surfaceCard`, `textPrimary`, `accent` …) and the type scale as `Font` extensions.

### Share icon

All share actions use the outlined curved right arrow (`share-2`), following the Facebook-style reference. This custom glyph is an exception to the Lucide-only rule. Use the same template asset in posts, session menus, goals, reflection feedback, and sharing buttons; preserve each action's existing label, size, tint and behavior. Regular and bold assets share the same path; the web icon map and SVG source match them. Publishing and sharing buttons use this arrow; invitation sends keep `send`.

Activity section headings use the shared eyebrow with a 20pt regular Lucide icon in ink-900 and an 8pt gap: `calendar` for Coming up, `house` for Activity, and `map-pin` for Open mats in town.

Open mats in town lists nearby public open mats soonest first, followed by Yours. Omit the Near you section when empty, including the “No other open mats…” message.
