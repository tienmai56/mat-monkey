"""Original soundtrack for the Mat Monkey promo: a warm, bouncy 120 BPM groove plus UI sound effects.

Everything is synthesized here (no samples), so the track is free to use anywhere.

    python3 music.py cues.json out_dir

writes out_dir/soundtrack.wav (music + effects) and out_dir/effects-only.wav (effects, for adding
trending audio inside Instagram). cues.json is the list the page exposes as window.SFX.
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
    write_wav(f"{out_dir}/soundtrack.wav", master(music * 0.62 * duck + fx * 0.9))
    write_wav(f"{out_dir}/effects-only.wav", master(fx, -3.0))
    print("wrote soundtrack.wav and effects-only.wav")
