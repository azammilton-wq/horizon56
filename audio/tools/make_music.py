"""The menu tune: an original piece written for this game, note by note, below.

Plucked strings, a bamboo flute, soft hand drums and a pad, 88 beats per minute in D.
python3 audio/tools/make_music.py    needs numpy, scipy, soundfile and ffmpeg
"""
from synth import *

R = 44100
BEAT = 60 / 88
BARS = 32
N = round(BARS * 4 * BEAT * R)

SCALE = {"C": -1, "D": 0, "E": 2, "F": 4, "G": 5, "A": 7, "B": 9}  # F and C are sharp

# One chord a bar: bass note, then the pad's notes in semitones above D3.
CHORDS = {"D": (0, [0, 7, 12, 16]), "Bm": (-3, [-3, 4, 12, 14]), "G": (-7, [5, 9, 12, 14]), "A": (-5, [2, 7, 9, 14]),
          "Em": (2, [2, 5, 9, 14]), "F#m": (4, [1, 4, 7, 14])}
PART_A = ["D", "D", "G", "D", "Bm", "G", "A", "A"]
PART_B = ["Bm", "F#m", "G", "D", "Em", "G", "A", "A"]

# Tunes: note, octave, beats. "-" rests.
FLUTE_A = """D5 1.5 E5 .5 F5 1 A5 1 | B5 .75 A5 .25 F5 1 E5 2 | G5 1.5 F5 .5 E5 1 D5 1 | F5 3 - 1 |
B4 1 D5 .5 E5 .5 F5 1.5 E5 .5 | D5 1 B4 1 G4 2 | A4 .5 B4 .5 D5 1 E5 1 F5 .5 E5 .5 | E5 3 - 1"""
FLUTE_B = """F5 .5 G5 .5 B5 2 A5 1 | A5 1.5 F5 .5 C5 2 | B4 .5 D5 .5 G5 1.5 F5 .5 E5 1 | F5 1 D5 3 |
G5 1 F5 .5 E5 .5 B4 2 | D5 .75 E5 .25 D5 1 B4 2 | A4 1 E5 1 G5 .5 F5 .5 E5 1 | A5 1 E5 2 - 1"""
PLUCK_END = """D5 .5 F5 .5 A5 1 B5 .5 A5 .5 F5 1 | E5 .5 F5 .5 D5 1 - 2 | B4 .5 D5 .5 G5 1 F5 .5 E5 .5 D5 1 | A4 1 D5 1 - 2 |
F5 .5 E5 .5 D5 1 B4 .5 D5 .5 F5 1 | G5 .5 F5 .5 D5 1 - 2 | E5 .5 F5 .5 E5 .5 B4 .5 C5 1 E5 1 | A4 1 - 3"""


def hz(name):
    return 293.66 * 2 ** ((SCALE[name[0]] + 12 * (int(name[1]) - 4)) / 12)


def tune(text):
    """Yields (start in beats, Hz or None, beats)."""
    at = 0.0
    words = text.replace("|", " ").split()
    for note, beats in zip(words[::2], words[1::2]):
        yield at, None if note == "-" else hz(note), float(beats)
        at += float(beats)


def pluck(freq, seconds, bright=0.5, damp=0.996):
    """A plucked string (Karplus-Strong), tuned with a resample."""
    period = int(R / freq)
    out = np.zeros(round(seconds * R * 1.02) + period)
    burst = band(rng.uniform(-1, 1, period * 3), None, 1200 + 7000 * bright, R)[-period:]
    burst -= burst.mean()
    burst -= 0.6 * np.roll(burst, period // 5)
    out[:period] = burst
    # One period at a time: average with the neighbour sample, slightly damped.
    prev = burst
    for at in range(period, len(out) - period, period):
        prev = damp * (0.5 * prev + 0.5 * np.roll(prev, 1))
        out[at : at + period] = prev
    true = R / (period + 0.5)
    x = np.interp(np.arange(round(seconds * R)) * freq / true, np.arange(len(out)), out)
    return fade(x / np.abs(x).max(), R, 0.001, 0.08)


def flute(notes):
    """One breath line with glides, vibrato and air noise."""
    line = np.zeros(N)
    for i, (at, freq, beats) in enumerate(notes):
        if freq is None:
            continue
        n = round(beats * BEAT * R)
        tail = round(0.16 * R)
        t = np.arange(n + tail) / R
        before = notes[i - 1][1] if i and notes[i - 1][1] else freq * 0.97
        glide = freq * (before / freq) ** (0.55 * np.exp(-t / 0.028))
        late = np.clip((t - 0.25) / 0.4, 0, 1)
        phase = 2 * np.pi * np.cumsum(glide * (1 + 0.0055 * late * np.sin(2 * np.pi * 5.1 * t))) / R
        level = np.minimum(1, t / 0.07) * np.clip((n + tail - np.arange(n + tail)) / tail, 0, 1) ** 1.5 * (0.88 + 0.12 * np.sin(np.pi * np.minimum(1, t * R / n)))
        x = np.sin(phase) + 0.30 * np.sin(2 * phase + 0.4) + 0.13 * np.sin(3 * phase + 1) + 0.04 * np.sin(4 * phase)
        breath = band(noise(len(t)), freq * 0.9, min(freq * 5, 9000), R) * (0.10 + 0.35 * np.exp(-t / 0.05))
        add(line, (x + breath) * level, at * BEAT * R)
    return line


def drum(kind):
    """Hand drums: a ringing small one, a gliding low one, and a light tap."""
    if kind == "low":
        t = times(0.55, R)
        f = 74 + 34 * (1 - np.exp(-t / 0.09))
        return np.sin(2 * np.pi * np.cumsum(f) / R) * np.exp(-t / 0.15) * np.minimum(1, t / 0.003)
    if kind == "ring":
        t = times(0.5, R)
        x = sum(g * np.sin(2 * np.pi * 293.66 * m * t) * np.exp(-t / d) for m, g, d in [(1, 0.5, 0.16), (2, 0.7, 0.12), (3, 0.35, 0.07), (4, 0.15, 0.04)])
        return x + 0.3 * band(noise(len(t)), 1500, 7000, R) * np.exp(-t / 0.006)
    t = times(0.12, R)
    return band(noise(len(t)), 700, 4500, R) * np.exp(-t / 0.018)


def shaker():
    t = times(0.11, R)
    return band(noise(len(t)), 5200, 13000, R) * np.exp(-((t - 0.03) / 0.022) ** 2)


def pad(chords):
    out = np.zeros((N, 2))
    size = round(4 * BEAT * R)
    ease = round(0.5 * R)
    t = np.arange(size + ease) / R
    level = np.clip(np.minimum(np.arange(size + ease) / ease, (size + ease - np.arange(size + ease)) / ease), 0, 1)
    level = np.sin(level * np.pi / 2)
    for bar, chord in enumerate(chords):
        for k, step in enumerate(CHORDS[chord][1]):
            f = 146.83 * 2 ** (step / 12)
            for side, detune in ((0, 0.9985), (1, 1.0015)):
                x = sum(np.sin(2 * np.pi * f * detune * p * t + rng.uniform(0, 6.3)) / p ** 1.9 for p in (1, 2, 3, 4, 5))
                idx = (bar * size + np.arange(len(t))) % N
                out[idx, side] += x * level * 0.25
    return out


def main():
    chords = PART_A + PART_A + PART_B + PART_A
    strings, flutes, drums, bass = np.zeros((N, 2)), np.zeros((N, 2)), np.zeros((N, 2)), np.zeros((N, 2))

    # Broken chords, eight to a bar, a little uneven like a hand.
    order = [0, 2, 1, 3, 2, 1, 3, 1]
    for bar, chord in enumerate(chords):
        root, notes = CHORDS[chord]
        for k in range(8):
            f = 293.66 * 2 ** (notes[order[(k + bar) % 8 if bar % 4 == 3 else k]] / 12)
            at = (bar * 4 + k * 0.5 + (0.03 if k % 2 else 0)) * BEAT * R + rng.normal(0, 90)
            add(strings, stereo(pluck(f, 1.5, 0.3 + 0.2 * (k % 4 == 0)), -0.35), max(at, 0), 0.34 * rng.uniform(0.8, 1.05) * (1.15 if k % 4 == 0 else 0.9))
        for at, long, gain in ((0, 2.3, 1.0), (2.5, 1.4, 0.7)):
            t = times(long * BEAT, R)
            f = 73.42 * 2 ** (root / 12) * (2 if root < -4 else 1)
            x = (np.sin(2 * np.pi * f * t) + 0.4 * np.sin(4 * np.pi * f * t) + 0.12 * np.sin(6 * np.pi * f * t)) * np.exp(-t / 0.75)
            add(bass, stereo(fade(x, R, 0.006, 0.08)), (bar * 4 + at) * BEAT * R, 0.5 * gain)

    # Drums enter with the second part; an eight-beat pattern.
    pattern = [("low", 0, 1.0), ("tap", 0.5, 0.5), ("ring", 1, 0.55), ("tap", 1.5, 0.35), ("tap", 2, 0.45), ("low", 2.5, 0.75), ("ring", 3, 0.6), ("tap", 3.5, 0.35), ("tap", 3.75, 0.25)]
    for bar in range(8, BARS):
        soft = 0.6 if bar >= 24 else 1.0
        for kind, at, gain in pattern:
            if bar % 8 == 7 and kind == "low" and at:
                gain *= 0.5
            add(drums, stereo(drum(kind), {"low": 0.05, "ring": 0.25, "tap": 0.3}[kind]), (bar * 4 + at) * BEAT * R + rng.normal(0, 60), gain * 0.34 * soft)
        for k in range(16):
            add(drums, stereo(shaker(), -0.5), (bar * 4 + k * 0.25) * BEAT * R, soft * [0.13, 0.05, 0.09, 0.05][k % 4])

    # First part plucked strings alone, then the flute, then the strings answer.
    for at, freq, beats in tune(PLUCK_END):
        if freq:
            for start, gain in ((0, 0.5), (96, 0.6)):
                add(strings, stereo(pluck(freq, 1.9, 0.7, 0.9975), 0.3), (start + at) * BEAT * R, gain)
    notes = [(32 + a, f, b) for a, f, b in tune(FLUTE_A)] + [(64 + a, f, b) for a, f, b in tune(FLUTE_B)]
    flutes += stereo(flute(notes), 0.12) * 0.26

    mix = strings + bass + drums + pad(chords) * 0.13 + flutes
    wet = strings * 0.25 + drums * 0.15 + flutes * 0.45
    mix = mix + loop_reverb(wet, room(R, 2.0, 6500), 1.0, 0.0)
    save("music/menu", loop_band(mix, 32, None, R), R, -16, 4, -1.5)


if __name__ == "__main__":
    for text, bars in ((FLUTE_A, 8), (FLUTE_B, 8), (PLUCK_END, 8)):
        for i, bar in enumerate(text.split("|")):
            assert abs(sum(float(b) for b in bar.split()[1::2]) - 4) < 1e-6, (i, bar)
    main()
