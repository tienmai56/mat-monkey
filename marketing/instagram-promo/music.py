"""Original soundtracks for the Mat Monkey promo, plus UI sound effects. Both run at 120 BPM so the
scene cuts land on bar lines.

- original: a warm, bouncy marimba groove in D major.
- anime: a shonen-adventure style piece in D minor (taiko, shamisen riff, shakuhachi-style flute,
  koto, strings). The style is a genre nod; every melody and riff here is written for this promo.

Everything is synthesized here (no samples, no existing songs), so the tracks are free to use anywhere.

    python3 music.py cues.json out_dir

writes out_dir/soundtrack.wav, out_dir/soundtrack-anime.wav (music + effects) and
out_dir/effects-only.wav (effects, for adding audio inside Instagram). cues.json is the list the
page exposes as window.SFX.
"""
import json
import sys
import wave

import numpy as np

SR = 48000
DUR = 60.0
BPM = 120
BEAT = 60 / BPM          # 0.5s
BAR = BEAT * 4           # 2s
N = int(SR * DUR)
rng = np.random.default_rng(7)


def t_axis(sec):
    return np.arange(int(sec * SR)) / SR


def add(buf, sig, at, gain=1.0, pan=0.0):
    """Mix a mono signal into the stereo buffer at `at` seconds with equal-power pan."""
    i = int(round(at * SR))
    if i >= N or i + len(sig) <= 0:
        return
    if i < 0:
        sig = sig[-i:]
        i = 0
    sig = sig[: N - i]
    left = np.cos((pan + 1) * np.pi / 4)
    right = np.sin((pan + 1) * np.pi / 4)
    buf[0, i : i + len(sig)] += sig * gain * left
    buf[1, i : i + len(sig)] += sig * gain * right


def fir(kind, cutoff, taps=255, cutoff2=None):
    """Windowed-sinc FIR kernel: lowpass, highpass or bandpass."""
    n = np.arange(taps) - (taps - 1) / 2
    win = np.blackman(taps)

    def lp(fc):
        h = np.sinc(2 * fc / SR * n) * win
        return h / h.sum()

    if kind == "lp":
        return lp(cutoff)
    if kind == "hp":
        h = -lp(cutoff)
        h[(taps - 1) // 2] += 1
        return h
    return lp(cutoff2) - lp(cutoff)  # bandpass


def filt(sig, h):
    return np.convolve(sig, h, mode="same")


def env_adsr(n, a=0.005, d=0.1, s=0.6, r=0.1, hold=None):
    t = np.arange(n) / SR
    hold = hold if hold is not None else n / SR - r
    e = np.where(t < a, t / a, 1.0)
    e = np.where((t >= a) & (t < a + d), 1 - (1 - s) * (t - a) / d, e)
    e = np.where((t >= a + d) & (t < hold), s, e)
    e = np.where(t >= hold, s * np.clip(1 - (t - hold) / r, 0, 1), e)
    return e


def note_hz(midi):
    return 440.0 * 2 ** ((midi - 69) / 12)


# ---------------------------------------------------------------- instruments
def kick(level=1.0):
    t = t_axis(0.42)
    f = 46 + 130 * np.exp(-t * 32)
    ph = 2 * np.pi * np.cumsum(f) / SR
    body = np.sin(ph) * np.exp(-t * 7.5)
    click = rng.standard_normal(len(t)) * np.exp(-t * 900) * 0.35
    return np.tanh((body + click) * 1.6) * level


def clap():
    t = t_axis(0.3)
    noise = rng.standard_normal(len(t))
    e = np.zeros(len(t))
    for k, off in enumerate([0.0, 0.011, 0.022]):
        e += np.where(t >= off, np.exp(-(t - off) * 140), 0) * (0.8 if k < 2 else 1)
    e += np.where(t >= 0.022, np.exp(-(t - 0.022) * 16), 0) * 0.5
    return filt(noise * e, fir("bp", 900, 255, 3200)) * 2.2


def hat(open_=False):
    t = t_axis(0.25 if open_ else 0.07)
    noise = rng.standard_normal(len(t))
    sig = filt(noise, fir("hp", 7000, 127))
    return sig * np.exp(-t * (14 if open_ else 70))


def shaker():
    t = t_axis(0.09)
    sig = filt(rng.standard_normal(len(t)), fir("bp", 4500, 127, 11000))
    a = np.minimum(t / 0.02, 1)
    return sig * a * np.exp(-t * 40)


def bass(midi, length):
    t = t_axis(length)
    f = note_hz(midi)
    sig = np.sin(2 * np.pi * f * t) + 0.35 * np.sin(4 * np.pi * f * t) + 0.12 * np.sin(6 * np.pi * f * t)
    e = env_adsr(len(t), a=0.004, d=0.12, s=0.55, r=0.05)
    return np.tanh(sig * 1.4) * e


def marimba(midi, length=0.6):
    t = t_axis(length)
    f = note_hz(midi)
    sig = (np.sin(2 * np.pi * f * t) * np.exp(-t * 7)
           + 0.4 * np.sin(2 * np.pi * f * 4 * t) * np.exp(-t * 22)
           + 0.12 * np.sin(2 * np.pi * f * 9.9 * t) * np.exp(-t * 45))
    return sig * np.minimum(t / 0.002, 1)


def bell(midi, length=1.2):
    t = t_axis(length)
    f = note_hz(midi)
    sig = (np.sin(2 * np.pi * f * t) * np.exp(-t * 3.2)
           + 0.5 * np.sin(2 * np.pi * f * 2.0 * t) * np.exp(-t * 5)
           + 0.25 * np.sin(2 * np.pi * f * 2.76 * t) * np.exp(-t * 9))
    return sig * np.minimum(t / 0.003, 1)


def pad(midis, length):
    t = t_axis(length)
    sig = np.zeros(len(t))
    for m in midis:
        for det in (-0.08, 0.0, 0.08):
            f = note_hz(m + det)
            for h in range(1, 7):
                sig += np.sin(2 * np.pi * f * h * t + rng.uniform(0, 6.28)) / (h * 1.3)
    sig = filt(sig, fir("lp", 1800, 255))
    e = np.minimum(t / 0.35, 1) * np.minimum((length - t) / 0.4, 1)
    return sig * np.clip(e, 0, 1) / (len(midis) * 3)


def riser(length):
    t = t_axis(length)
    k = t / length
    noise = rng.standard_normal(len(t))
    bright = filt(noise, fir("hp", 2500, 127))
    dark = filt(noise, fir("lp", 1200, 127))
    sig = dark * (1 - k) + bright * k
    sweep = np.sin(2 * np.pi * np.cumsum(220 + 900 * k ** 2) / SR) * 0.25
    return (sig * 0.6 + sweep) * k ** 2


def crash(length=2.2):
    t = t_axis(length)
    sig = filt(rng.standard_normal(len(t)), fir("hp", 5000, 127))
    return sig * np.exp(-t * 2.2) * np.minimum(t / 0.002, 1)


# ---------------------------------------------------------------- arrangement
# D major: D – A – Bm – G, one chord per bar.
CHORDS = [
    (50, [62, 66, 69]),  # D
    (45, [61, 64, 69]),  # A
    (47, [62, 66, 71]),  # Bm
    (43, [62, 67, 71]),  # G
]
ARP_A = [0, 1, 2, 1, 0, 2, 1, 2]                 # eighth notes over chord tones (+12 for some)
ARP_B = [0, 2, 1, 2, 0, 2, 1, 0, 2, 1, 2, 0, 1, 2, 0, 2]  # sixteenths
HOOK = [(0, 74), (0.75, 73), (1.5, 71), (2.0, 69), (2.75, 71), (3.5, 66)]  # bell melody, beats

music = np.zeros((2, N))
music_original = music


def section(t):
    if t < 2:
        return "intro"
    if t < 52:
        return "main"
    if t < 54:
        return "build"
    return "outro"


bars = int(DUR / BAR)
for b in range(bars):
    t0 = b * BAR
    root, tones = CHORDS[b % 4]
    sec = section(t0)

    # pad under everything
    add(music, pad(tones, BAR + 0.3), t0, 0.55 if sec != "intro" else 0.45)

    # drums
    for beat in range(4):
        tb = t0 + beat * BEAT
        if sec in ("main", "build", "outro"):
            if beat in (0, 2) or (sec == "main" and beat in (1, 3) and b % 2 == 1):
                add(music, kick(), tb, 0.9)
            if beat in (1, 3):
                add(music, clap(), tb, 0.32, pan=0.05)
            add(music, hat(), tb + BEAT / 2, 0.16, pan=0.3)
            add(music, hat(open_=beat == 3), tb, 0.07 if beat != 3 else 0.06, pan=0.3)
            for s16 in range(4):
                add(music, shaker(), tb + s16 * BEAT / 4, 0.05 + (0.03 if s16 == 2 else 0), pan=-0.35)
        if sec == "main" and b % 4 == 3 and beat == 3:
            add(music, kick(0.7), tb + BEAT * 0.75, 0.6)  # pickup into the next phrase

    # bass: eighth notes with an octave hop
    if sec != "intro":
        for e8 in range(8):
            m = root + (12 if e8 in (3, 7) else 0)
            if sec == "build" and e8 % 2:
                continue
            add(music, bass(m, BEAT / 2 * 0.92), t0 + e8 * BEAT / 2, 0.42)

    # marimba arpeggio (eighths in intro/notes/feed, sixteenths in log/mats for lift)
    pattern = ARP_B if 26 <= t0 < 36 or 46 <= t0 < 52 else ARP_A
    step = BAR / len(pattern)
    for i, k in enumerate(pattern):
        m = tones[k] + (12 if (i % 4 == 3 and len(pattern) == 8) else 0)
        add(music, marimba(m, 0.5), t0 + i * step, 0.17 if len(pattern) == 16 else 0.22, pan=-0.2 + 0.4 * (i % 2))

    # bell hook in the feed and open-mat stretches, and on the end card
    if 36 <= t0 < 52 or t0 >= 54:
        if b % 2 == 0:
            for beat, m in HOOK:
                add(music, bell(m, 1.0), t0 + beat * BEAT, 0.12, pan=0.25)

# intro hits under the polaroid slams, riser into the plan scene and the end card
for at in (0.0, 0.5, 1.0, 1.5):
    add(music, kick(0.8), at, 0.75)
for s16 in range(8):  # shaker drives the first bar before the groove lands
    add(music, shaker(), s16 * BEAT / 2 + BEAT / 4, 0.07, pan=-0.35)
add(music, riser(1.6), 2.4, 0.22)
add(music, riser(2.0), 52.0, 0.26)
for s16 in range(8):  # snare roll in the last beat before the end card
    add(music, clap(), 53.0 + s16 * BEAT / 4, 0.1 + 0.03 * s16)
add(music, crash(), 4.0, 0.16)
add(music, crash(3.0), 54.0, 0.12)
add(music, kick(), 54.0, 0.6)
# final chord rings out
add(music, pad([62, 66, 69, 74], 4.0), 56.0, 0.5)
for i, m in enumerate([62, 66, 69, 74, 78]):
    add(music, bell(m, 3.0), 58.0 + i * 0.06, 0.1)

# fade the last second
fade = np.ones(N)
fade[-SR:] = np.linspace(1, 0, SR) ** 1.5
music *= fade


# ---------------------------------------------------------------- anime-style instruments
def ks_pluck(midi, length, decay=0.996, soften=1):
    """Karplus–Strong plucked string, computed one period at a time."""
    n = int(length * SR)
    L = max(2, int(round(SR / note_hz(midi))))
    exc = rng.uniform(-1, 1, L)
    if soften > 1:
        exc = np.convolve(exc, np.ones(soften) / soften, mode="same")
    out = np.zeros(n + L + 1)
    out[1 : L + 1] = exc
    i = L + 1
    while i < n + 1:
        end = min(i + L, n + 1)
        out[i:end] = decay * 0.5 * (out[i - L : end - L] + out[i - L - 1 : end - L - 1])
        i = end
    return out[1 : n + 1]


def shamisen(midi, length=0.45):
    t = t_axis(length)
    s = ks_pluck(midi, length, decay=0.993)
    bachi = filt(rng.standard_normal(len(t)), fir("hp", 2500, 63)) * np.exp(-t * 400) * 0.6
    return np.tanh((s + bachi) * 1.8) * np.minimum((length - t) / 0.03, 1)


def koto(midi, length=1.4):
    return ks_pluck(midi, length, decay=0.998, soften=3) * 1.4


def flute(midi, length, from_midi=None):
    """Shakuhachi-style flute: glide in from the previous note, breath noise, delayed vibrato."""
    t = t_axis(length)
    m = np.full(len(t), float(midi))
    if from_midi is not None:
        m += (from_midi - midi) * np.exp(-t / 0.035)
    m += 0.22 * np.sin(2 * np.pi * 5.3 * t) * np.clip((t - 0.22) / 0.3, 0, 1)
    ph = 2 * np.pi * np.cumsum(440.0 * 2 ** ((m - 69) / 12)) / SR
    tone = np.sin(ph) + 0.22 * np.sin(2 * ph) + 0.07 * np.sin(3 * ph)
    breath = filt(rng.standard_normal(len(t)), fir("bp", 1200, 127, 6000))
    e = np.minimum(t / 0.05, 1) * np.clip((length - t) / 0.07, 0, 1)
    chiff = np.exp(-t * 30)
    return (tone * (0.85 + 0.15 * chiff) + breath * (0.08 + 0.35 * chiff)) * e


def taiko(level=1.0, size=1.0):
    t = t_axis(1.1)
    f = (48 + 75 * np.exp(-t * 16)) / size
    body = np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t * 4.2)
    skin = filt(rng.standard_normal(len(t)), fir("bp", 90, 255, 900)) * np.exp(-t * 22) * 0.9
    room = filt(rng.standard_normal(len(t)), fir("lp", 300, 255)) * np.exp(-t * 3.5) * 0.12
    return np.tanh((body + skin + room) * 1.3) * level


def rim():
    t = t_axis(0.08)
    click = np.sin(2 * np.pi * 1650 * t) * np.exp(-t * 110)
    wood = filt(rng.standard_normal(len(t)), fir("bp", 1800, 127, 7000)) * np.exp(-t * 160)
    return click * 0.7 + wood * 0.8


def snare():
    t = t_axis(0.3)
    tone = np.sin(2 * np.pi * 190 * t) * np.exp(-t * 28)
    wires = filt(rng.standard_normal(len(t)), fir("bp", 1500, 255, 8000)) * np.exp(-t * 17)
    return tone * 0.6 + wires * 1.3


# ---------------------------------------------------------------- anime-style arrangement
# D minor: Dm – Bb – C – A (heroic i–VI–VII–V), one chord per bar from bar 2.
A_CHORDS = {
    "Dm": (38, [62, 65, 69]),
    "Bb": (34, [62, 65, 70]),
    "C": (36, [64, 67, 72]),
    "A": (33, [61, 64, 69]),
}
CYCLE = ["Dm", "Bb", "C", "A"]
# Melodies written for this promo: (beat in bar, length in beats, midi), four bars each.
PHRASE_A = [
    [(0, 1, 69), (1, .5, 74), (1.5, .5, 76), (2, 1.5, 77), (3.5, .5, 76)],
    [(0, 1, 74), (1, 1, 77), (2, 1.5, 79), (3.5, .5, 77)],
    [(0, 1, 76), (1, .5, 79), (1.5, .5, 81), (2, 1, 84), (3, .5, 81), (3.5, .5, 79)],
    [(0, 3, 81), (3, .5, 76), (3.5, .5, 79)],
]
PHRASE_B = [
    [(0, 1.5, 81), (1.5, .5, 79), (2, 1, 77), (3, 1, 76)],
    [(0, 1, 74), (1, 1, 77), (2, 2, 74)],
    [(0, 1, 72), (1, 1, 76), (2, 1, 79), (3, 1, 76)],
    [(0, 2, 76), (2, 2, 73)],
]
RIFF8 = [0, 12, 7, 12, 0, 10, 7, 5]
RIFF16 = [0, 0, 12, 0, 7, 0, 12, 7, 0, 0, 12, 0, 10, 7, 5, 7]
HOOK_CALL = [(1.5, .25, 69), (1.75, .25, 74), (2.0, .25, 76), (2.25, 1.0, 77), (3.25, .25, 76), (3.5, .5, 74)]


def anime_plan(b):
    """Chord and section for bar b (scenes: hook 0–1, plan 2–7, notes 8–12, log 13–17, feed 18–22, mats 23–25)."""
    chord = {0: "Dm", 1: "A", 26: "A", 27: "Dm", 28: "Bb", 29: "Dm"}.get(b, CYCLE[(b - 2) % 4])
    if b < 2:
        sec = "hook"
    elif b < 10:
        sec = "full"
    elif b < 14:
        sec = "light"
    elif b < 18:
        sec = "drive"
    elif b < 26:
        sec = "full"
    elif b == 26:
        sec = "build"
    else:
        sec = "outro"
    return chord, sec


def play_melody(buf, phrase, bar0, gain, octave=0):
    prev = None
    for k, bar in enumerate(phrase):
        for beat, length, m in bar:
            m += octave
            add(buf, flute(m, length * BEAT * 0.98 + 0.05, prev), (bar0 + k) * BAR + beat * BEAT, gain, pan=0.12)
            prev = m


def arrange_anime():
    buf = np.zeros((2, N))
    for b in range(int(DUR / BAR)):
        t0 = b * BAR
        chord, sec = anime_plan(b)
        root, tones = A_CHORDS[chord]

        # strings under everything, swelling in the big sections
        add(buf, pad(tones + [tones[0] - 12], BAR + 0.3), t0, {"hook": .5, "light": .45, "full": .62, "drive": .5, "build": .6, "outro": .7}[sec])

        for beat in range(4):
            tb = t0 + beat * BEAT
            if sec in ("full", "drive", "build"):
                if sec == "drive" or beat in (0, 2):
                    add(buf, kick(), tb, .8)
                if beat in (1, 3):
                    add(buf, snare(), tb, .34, pan=.05)
                add(buf, rim(), tb + BEAT / 2, .16, pan=.35)
            if sec == "full":
                if beat == 0:
                    add(buf, taiko(), tb, .75, pan=-.1)
                if beat == 2:
                    add(buf, taiko(.8, 1.15), tb + BEAT / 2, .55, pan=.1)
            if sec == "drive":
                for s16, hit in enumerate("Ddkd"):  # D big don, d small don, k rim
                    at = tb + s16 * BEAT / 4
                    if hit == "D":
                        add(buf, taiko(), at, .7, pan=-.1)
                    elif hit == "d":
                        add(buf, taiko(.6, 1.2), at, .35, pan=.15)
                    else:
                        add(buf, rim(), at, .14, pan=.3)
            if sec == "light":
                if beat in (0, 2):
                    add(buf, kick(.8), tb, .65)
                if beat == 0:
                    add(buf, taiko(.7, 1.1), tb, .5)
                if beat in (1, 3):
                    add(buf, rim(), tb, .26, pan=.2)
                add(buf, rim(), tb + BEAT / 2, .1, pan=.35)
                for s16 in range(2):
                    add(buf, shaker(), tb + s16 * BEAT / 2 + BEAT / 4, .06, pan=-.35)
            if sec == "build":
                for s16 in range(4):
                    k = (beat * 4 + s16) / 16
                    add(buf, taiko(.5 + .5 * k, 1.1), tb + s16 * BEAT / 4, .25 + .45 * k, pan=(-.3 if s16 % 2 else .3))

        # bass
        if sec in ("full", "drive", "build"):
            for e8 in range(8):
                add(buf, bass(root + (12 if e8 in (3, 7) else 0), BEAT / 2 * .9), t0 + e8 * BEAT / 2, .4)
        elif sec == "light":
            for q in range(4):
                add(buf, bass(root, BEAT * .9), t0 + q * BEAT, .32)

        # shamisen riff: eighths in the plan and feed stretches, sixteenths in the quick-log drive
        sham_root = root + 12
        if sec == "drive":
            for i, off in enumerate(RIFF16):
                add(buf, shamisen(sham_root + off, .2), t0 + i * BEAT / 4, .2, pan=-.25)
        elif sec == "full":
            under_melody = 6 <= b < 10 or 18 <= b < 26  # step back while the flute sings
            for i, off in enumerate(RIFF8):
                add(buf, shamisen(sham_root + off, .32), t0 + i * BEAT / 2, .12 if under_melody else .2, pan=-.25)

        elif sec == "light":
            for i, off in enumerate(RIFF8):
                add(buf, shamisen(sham_root + off, .3), t0 + i * BEAT / 2, .1, pan=-.25)

        # koto runs in the lighter notes section and the end card
        if sec in ("light", "outro"):
            for i, m in enumerate(tones + [tones[0] + 12, tones[1] + 12]):
                add(buf, koto(m), t0 + i * BEAT / 2, .2, pan=.3 - .12 * i)

    # melodies: the hook call, phrase A in the plan and feed, phrase B in the notes and open mats
    for beat, length, m in HOOK_CALL:
        add(buf, flute(m, length + .05), beat, .3, pan=.12)
    play_melody(buf, PHRASE_A, 6, .3)
    play_melody(buf, PHRASE_B, 10, .26)
    play_melody(buf, PHRASE_A, 18, .32)
    play_melody(buf, PHRASE_B, 22, .32)

    # hook: taiko under each polaroid slam, rims building, a roll into the plan scene
    for at in (0.0, 0.5, 1.0, 1.5):
        add(buf, taiko(1.0), at, .85)
    for i in range(8):
        add(buf, rim(), 2.0 + i * BEAT / 2, .1 + .02 * i, pan=.3)
    for s16 in range(8):
        add(buf, taiko(.6 + .05 * s16, 1.1), 3.0 + s16 * BEAT / 4, .3 + .05 * s16)
    add(buf, crash(), 4.0, .14)
    add(buf, riser(2.0), 52.0, .2)
    # end card: one big hit, a long held flute note, then the final chord rings out
    add(buf, taiko(1.0, .9), 54.0, 1.0)
    add(buf, kick(), 54.0, .5)
    add(buf, crash(3.0), 54.0, .12)
    add(buf, flute(74, 3.4, 69), 54.5, .3, pan=.12)
    add(buf, flute(81, 1.9, 77), 58.0, .24, pan=.12)
    for i, m in enumerate([50, 57, 62, 65, 69, 74]):
        add(buf, koto(m, 2.5), 58.0 + i * .07, .22, pan=-.3 + .12 * i)
    return buf * fade


music_anime = arrange_anime()


# ---------------------------------------------------------------- effects
def fx_tap():
    t = t_axis(0.05)
    return (np.sin(2 * np.pi * 2100 * t) * np.exp(-t * 160) + rng.standard_normal(len(t)) * np.exp(-t * 600) * 0.3)


def fx_key():
    t = t_axis(0.03)
    f = rng.uniform(1700, 2600)
    return np.sin(2 * np.pi * f * t) * np.exp(-t * 260) * 0.6


def fx_pop():
    t = t_axis(0.16)
    f = 520 + 700 * (1 - np.exp(-t * 40))
    return np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t * 26)


def fx_ding():
    return bell(88, 0.8) * 0.6 + bell(95, 0.8) * 0.3


def fx_whoosh(length=0.45, lo=300, hi=4000):
    t = t_axis(length)
    k = t / length
    noise = rng.standard_normal(len(t))
    sig = filt(noise, fir("bp", lo, 255, hi))
    shape = np.sin(np.pi * k) ** 2
    return sig * shape


def fx_slam():
    t = t_axis(0.25)
    thump = np.sin(2 * np.pi * np.cumsum(70 + 90 * np.exp(-t * 40)) / SR) * np.exp(-t * 18)
    flap = filt(rng.standard_normal(len(t)), fir("bp", 800, 127, 5000)) * np.exp(-t * 60)
    return thump * 0.9 + flap * 0.8


def fx_heart():
    out = np.zeros(int(0.4 * SR))
    p = fx_pop()
    out[: len(p)] += p
    for i, m in enumerate((91, 95)):
        b = bell(m, 0.3) * 0.35
        o = int((0.06 + i * 0.05) * SR)
        out[o : o + len(b)] += b[: len(out) - o]
    return out


FX = {
    "tap": (fx_tap, 0.22),
    "key": (fx_key, 0.06),
    "pop": (fx_pop, 0.2),
    "ding": (fx_ding, 0.18),
    "whoosh": (lambda: fx_whoosh(0.5, 250, 5000), 0.2),
    "whip": (lambda: fx_whoosh(0.32, 600, 7000), 0.24),
    "swish": (lambda: fx_whoosh(0.22, 900, 6000), 0.12),
    "sheet": (lambda: fx_whoosh(0.3, 200, 2500), 0.16),
    "rise": (lambda: fx_whoosh(0.6, 200, 3000), 0.16),
    "slam": (fx_slam, 0.45),
    "heart": (fx_heart, 0.24),
}


def render_fx(cues):
    out = np.zeros((2, N))
    for c in cues:
        make, gain = FX.get(c["type"], (None, 0))
        if make is None:
            continue
        add(out, make(), c["t"], gain, pan=rng.uniform(-0.15, 0.15))
    return out


def master(sig, peak_db=-1.0):
    sig = np.tanh(sig * 1.1) / np.tanh(1.1)
    peak = np.abs(sig).max() or 1
    return sig / peak * 10 ** (peak_db / 20)


def write_wav(path, sig):
    data = (np.clip(sig.T, -1, 1) * 32767).astype("<i2")
    with wave.open(path, "wb") as w:
        w.setnchannels(2)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(data.tobytes())


if __name__ == "__main__":
    cues = json.load(open(sys.argv[1]))
    out_dir = sys.argv[2]
    fx = render_fx(cues)
    # gentle duck: music dips a little under each tap/pop so the UI sounds read
    duck = np.ones(N)
    for c in cues:
        if c["type"] in ("tap", "pop", "ding", "heart"):
            i = int(c["t"] * SR)
            L = int(0.18 * SR)
            if 0 <= i < N:
                seg = duck[i : i + L]
                seg[:] = np.minimum(seg, 0.82 + 0.18 * np.linspace(0, 1, len(seg)))
    write_wav(f"{out_dir}/soundtrack.wav", master(music_original * 0.62 * duck + fx * 0.9))
    # match the anime bed's level to the original so the UI sounds sit the same way in both mixes
    rms = lambda x: np.sqrt(np.mean(x ** 2))
    anime = music_anime * rms(music_original) / rms(music_anime)
    write_wav(f"{out_dir}/soundtrack-anime.wav", master(anime * 0.62 * duck + fx * 0.9))
    write_wav(f"{out_dir}/effects-only.wav", master(fx, -3.0))
    print("wrote soundtrack.wav, soundtrack-anime.wav and effects-only.wav")
