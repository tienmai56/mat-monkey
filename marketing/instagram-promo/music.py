"""Original soundtracks for the Mat Monkey promo, plus UI sound effects. Both run at 120 BPM so the
scene cuts land on bar lines.

- original: a warm, bouncy marimba groove in D major.
- anime: a fighting-anime style piece in D minor: double-time drums, distorted power chords, racing
  string sixteenths, brass stabs, taiko on every scene cut, an overdriven lead guitar theme, with a
  shamisen riff and shakuhachi-style flute for colour. The style is a genre nod; every melody and
  riff here is written for this promo.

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


def play_melody(buf, phrase, bar0, gain, octave=0):
    prev = None
    for k, bar in enumerate(phrase):
        for beat, length, m in bar:
            m += octave
            add(buf, flute(m, length * BEAT * 0.98 + 0.05, prev), (bar0 + k) * BAR + beat * BEAT, gain, pan=0.12)
            prev = m


# ---------------------------------------------------------------- battle-anime instruments
def saw_osc(freq, n):
    """Naive sawtooth (Hz, scalar or per sample). The distortion and filters downstream tame the aliasing."""
    ph = np.cumsum(np.broadcast_to(freq, (n,))) / SR + rng.uniform(0, 1)
    return 2 * (ph % 1.0) - 1


def power_chord(root, length, mute=True):
    """Distorted root–fifth–octave; palm-muted chugs or a ringing hit."""
    n = int(length * SR)
    t = np.arange(n) / SR
    raw = sum(saw_osc(note_hz(m + d), n) for m in (root, root + 7, root + 12) for d in (-0.07, 0.07))
    env = np.exp(-t * (26 if mute else 2.2)) * np.minimum(t / 0.002, 1) * np.clip((length - t) / 0.012, 0, 1)
    return np.tanh(raw * env * 2.5)


def lead_gtr(midi, length, from_midi=None):
    """Overdriven lead with a slide in from the previous note and delayed vibrato."""
    n = int(length * SR)
    t = np.arange(n) / SR
    m = np.full(n, float(midi))
    if from_midi is not None:
        m += (from_midi - midi) * np.exp(-t / 0.04)
    m += 0.28 * np.sin(2 * np.pi * 5.8 * t) * np.clip((t - 0.18) / 0.25, 0, 1)
    f = 440.0 * 2 ** ((m - 69) / 12)
    raw = saw_osc(f, n) + 0.6 * saw_osc(f * 1.004, n)
    env = np.minimum(t / 0.006, 1) * np.clip((length - t) / 0.05, 0, 1)
    return np.tanh(raw * 3.5) * env


def string_stab(midi, length=0.13):
    n = int(length * SR)
    t = np.arange(n) / SR
    raw = sum(saw_osc(note_hz(midi + d), n) for d in (-0.1, 0.0, 0.1)) / 3
    return raw * np.minimum(t / 0.004, 1) * np.exp(-t * 14)


def brass_stab(midis, length=0.4):
    n = int(length * SR)
    t = np.arange(n) / SR
    raw = sum(saw_osc(note_hz(m + d), n) for m in midis for d in (-0.08, 0.08)) / (2 * len(midis))
    dark = np.convolve(raw, np.ones(14) / 14, mode="same")
    k = np.exp(-t * 9)  # bright blat, then it mellows
    env = np.minimum(t / 0.012, 1) * np.exp(-t * 3.5) * np.clip((length - t) / 0.04, 0, 1)
    return (raw * k + dark * (1 - k)) * env


def fft_filt(x, h):
    n = 1 << int(np.ceil(np.log2(len(x) + len(h))))
    y = np.fft.irfft(np.fft.rfft(x, n) * np.fft.rfft(h, n), n)
    d = (len(h) - 1) // 2
    return y[d : d + len(x)]


def mono_add(bus, sig, at, gain=1.0):
    i = int(round(at * SR))
    if i >= N:
        return
    sig = sig[: N - i]
    bus[i : i + len(sig)] += sig * gain


# ---------------------------------------------------------------- battle-anime arrangement
S16 = BEAT / 4
# Sixteenth steps per bar. "drive" is the double-time beat (kick on every beat, snare on every "and").
BATTLE_STEPS = {
    "full": {"kick": (0, 6, 8, 11, 14), "snare": (4, 12), "ghost": (10, 15)},
    "groove": {"kick": (0, 6, 8, 14), "snare": (4, 12), "ghost": (7,)},
    "drive": {"kick": (0, 4, 8, 12), "snare": (2, 6, 10, 14), "ghost": ()},
}


def battle_plan(b):
    """Chord and section per bar. Scenes: hook 0–1, plan 2–7, notes 8–12, log 13–17, feed + mats 18–25, end 27–29."""
    chord = {0: "Dm", 1: "A", 26: "A", 27: "Dm", 28: "Bb", 29: "Dm"}.get(b, CYCLE[(b - 2) % 4])
    if b < 2:
        sec = "hook"
    elif b < 8:
        sec = "full"
    elif b < 13:
        sec = "groove"
    elif b < 18:
        sec = "drive"
    elif b < 26:
        sec = "full"
    elif b == 26:
        sec = "build"
    elif b < 29:
        sec = "full"
    else:
        sec = "final"
    return chord, sec


def play_lead(bus, phrase, bar0, gain, bars=None):
    prev = None
    for k, bar in enumerate(phrase[:bars] if bars else phrase):
        for beat, length, m in bar:
            mono_add(bus, lead_gtr(m, length * BEAT * 0.97 + 0.04, prev), (bar0 + k) * BAR + beat * BEAT, gain)
            prev = m


def arrange_anime():
    buf = np.zeros((2, N))
    gtr_l, gtr_r, strings, lead, brass = (np.zeros(N) for _ in range(5))

    def chug(root, at, length, gain, mute=True):
        mono_add(gtr_l, power_chord(root, length, mute), at, gain)
        mono_add(gtr_r, power_chord(root, length, mute), at + 0.008, gain)

    for b in range(int(DUR / BAR)):
        t0 = b * BAR
        chord, sec = battle_plan(b)
        root, tones = A_CHORDS[chord]
        add(buf, pad(tones, BAR + 0.3), t0, 0.5 if sec == "final" else 0.3)

        if sec in BATTLE_STEPS:
            st = BATTLE_STEPS[sec]
            for s in range(16):
                at = t0 + s * S16
                if s in st["kick"]:
                    add(buf, kick(), at, 0.85)
                if s in st["snare"]:
                    add(buf, snare(), at, 0.5, pan=0.05)
                if s in st["ghost"]:
                    add(buf, snare(), at, 0.1, pan=0.05)
                add(buf, hat(), at, 0.1 if s % 2 == 0 else 0.05, pan=0.3)
                # strings race in sixteenths everywhere the band plays
                m = tones[[0, 1, 2, 1][s % 4]] - 12 + (12 if s in (8, 9, 10, 11) else 0)
                mono_add(strings, string_stab(m), at, 0.9 if s % 4 == 0 else 0.6)
            if (b - 2) % 4 == 0 or (sec == "drive" and b % 2 == 1):  # cymbal on phrase starts
                add(buf, crash(1.5), t0, 0.05, pan=-0.3)
            add(buf, taiko(), t0, 0.45, pan=-0.1)
            if sec == "full":
                add(buf, taiko(0.8, 1.15), t0 + 10 * S16, 0.35, pan=0.1)
            if sec == "drive":
                for s in (3, 6, 10, 14):
                    add(buf, taiko(0.7, 1.15), t0 + s * S16, 0.3, pan=0.15)
            # bass: eighths, galloping sixteenths in the drive
            step = 1 if sec == "drive" else 2
            for s in range(0, 16, step):
                add(buf, bass(root + (12 if s in (6, 14) else 0), S16 * step * 0.9), t0 + s * S16, 0.38)
            # guitars: ring the downbeat, then palm-muted chugs
            if sec in ("full", "drive"):
                for s in range(0, 16, step):
                    ring = s == 0
                    chug(root + 12, t0 + s * S16, 0.5 if ring else S16 * step * 0.95, 0.55 if ring else 0.4, mute=not ring)
            # brass stabs drive the quick log and mark every other bar elsewhere
            if sec == "drive" or (sec == "full" and b % 2 == 0):
                for s in ((0, 6, 12) if sec == "drive" else (0,)):
                    mono_add(brass, brass_stab(tones), t0 + s * S16, 0.9)
            # shamisen riff keeps the Japanese colour in the plan scene and the drive
            if sec == "drive" or (sec == "full" and b < 6):
                riff, rstep = (RIFF16, S16) if sec == "drive" else (RIFF8, BEAT / 2)
                for i, off in enumerate(riff):
                    add(buf, shamisen(root + 12 + off, 0.22 if sec == "drive" else 0.3), t0 + i * rstep, 0.13, pan=-0.25)

        elif sec == "build":  # snare and taiko roll up into the end card
            for s in range(16):
                k = s / 15
                at = t0 + s * S16
                add(buf, snare(), at, 0.12 + 0.35 * k, pan=0.05)
                add(buf, taiko(0.5 + 0.5 * k, 1.1), at, 0.2 + 0.3 * k, pan=(-0.3 if s % 2 else 0.3))
                add(buf, hat(), at, 0.1, pan=0.3)
                mono_add(strings, string_stab(tones[s % 3] + (12 if s > 7 else 0)), at, 0.5 + 0.5 * k)
                if s % 2 == 0:
                    add(buf, bass(root, S16 * 1.8), at, 0.38)
                    chug(root + 12, at, S16 * 1.9, 0.3 + 0.25 * k)

    # hook: guitar, brass and taiko on every polaroid slam, then strings race into the plan scene
    for at, ch in ((0.0, "Dm"), (0.5, "Dm"), (1.0, "Bb"), (1.5, "C")):
        r, tn = A_CHORDS[ch]
        chug(r + 12, at, 0.45, 0.55, mute=False)
        add(buf, taiko(), at, 0.8)
        add(buf, kick(), at, 0.7)
        mono_add(brass, brass_stab(tn), at, 0.7)
    add(buf, crash(1.5), 0.0, 0.12)
    r, tn = A_CHORDS["A"]
    for s in range(16):
        at = 2.0 + s * S16
        k = s / 15
        mono_add(strings, string_stab(tn[[0, 1, 2, 1][s % 4]] - 12 + (12 if s >= 8 else 0)), at, 0.4 + 0.6 * k)
        add(buf, hat(), at, 0.05 + 0.07 * k, pan=0.3)
        if s % 4 == 0:
            add(buf, kick(), at, 0.7)
        if s >= 8:
            add(buf, snare(), at, 0.1 + 0.3 * (s - 8) / 7, pan=0.05)
        if s % 2 == 0:
            add(buf, bass(r, S16 * 1.8), at, 0.35)
    for beat, length, m in HOOK_CALL:
        add(buf, flute(m, length + 0.05), beat, 0.3, pan=0.12)

    # a taiko and cymbal hit on every scene cut
    for at in (4, 16, 26, 36, 46):
        add(buf, taiko(1.0, 0.9), at, 0.6)
        add(buf, crash(2.0), at, 0.1, pan=0.2)

    # melodies: lead guitar carries the theme, the flute answers in the notes scene
    play_lead(lead, PHRASE_A, 6, 1.0)
    play_melody(buf, PHRASE_B, 10, 0.3)
    play_lead(lead, PHRASE_A, 18, 1.0)
    play_lead(lead, PHRASE_B, 22, 1.0)
    play_lead(lead, PHRASE_A, 27, 1.0, bars=2)

    # end card: one big hit at 54s, the theme once more, a final ringing chord at 58s
    add(buf, taiko(1.0, 0.9), 54.0, 1.0)
    add(buf, kick(), 54.0, 0.6)
    add(buf, crash(3.0), 54.0, 0.14)
    r, tn = A_CHORDS["Dm"]
    for at in (54.0, 58.0):
        chug(r + 12, at, 1.9, 0.6, mute=False)
        mono_add(brass, brass_stab(tn + [tn[0] + 12], 1.2), at, 1.0)
    add(buf, taiko(1.0, 0.9), 58.0, 0.9)
    add(buf, crash(2.0), 58.0, 0.12)
    mono_add(lead, lead_gtr(74, 1.9, 77), 58.0, 1.0)
    for i, m in enumerate([50, 57, 62, 65, 69, 74]):
        add(buf, koto(m, 2.0), 58.0 + i * 0.05, 0.18, pan=-0.3 + 0.12 * i)

    # buses: guitar cabinet, strings, lead and brass each get their own tone filter
    cab = np.convolve(fir("lp", 3400, 255), fir("hp", 90, 255))
    add(buf, fft_filt(gtr_l, cab), 0, 0.3, pan=-0.6)
    add(buf, fft_filt(gtr_r, cab), 0, 0.3, pan=0.6)
    add(buf, fft_filt(strings, fir("lp", 3200, 255)), 0, 0.2, pan=0.15)
    add(buf, fft_filt(lead, fir("lp", 4800, 255)), 0, 0.24)
    add(buf, fft_filt(brass, fir("lp", 3800, 255)), 0, 0.2, pan=-0.1)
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
