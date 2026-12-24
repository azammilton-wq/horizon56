"""Makes the train, station, street and weather sounds in audio/train and audio/city.

python3 audio/tools/make_sounds.py [name ...]    needs numpy, scipy, soundfile and ffmpeg
"""
import sys

from synth import *

R = 32000


# --- Train loops ---

def motor():
    """Gears and motor at 40 km/h. The game changes the pitch in step with the speed."""
    s = 4.0
    wheel = 11.11 / (2 * np.pi * 0.43)
    shaft = wheel * 6.5
    mesh = shaft * 17
    x = np.zeros(round(s * R))
    for part, gain in [(1, 1.0), (2, 0.34), (3, 0.16), (4, 0.07)]:
        x += gain * tone(mesh * part, s, R)
        for side in (shaft, wheel * 2):
            x += 0.16 * gain * (tone(mesh * part + side, s, R) + tone(mesh * part - side, s, R))
    for freq, gain in [(shaft * 2, 0.55), (shaft * 4, 0.4), (shaft * 12, 0.4), (shaft * 24, 0.12)]:
        x += gain * tone(freq, s, R)
    x += 0.35 * loop_noise(s, R, [(60, -20), (mesh * 0.8, -6), (mesh, 0), (mesh * 1.25, -6), (3000, -34), (9000, -60)])
    return "train/motor", x * wobble(s, R, 3, 0.07), -20


def inverter():
    """The switching tone of the motor drive: a carrier with sidebands."""
    s = 2.0
    c, f = 760.0, 31.0
    x = np.zeros(round(s * R))
    for freq, gain in [(c, 0.25), (c - 2 * f, 0.7), (c + 2 * f, 0.7), (c - 4 * f, 0.2), (c + 4 * f, 0.2),
                       (2 * c - f, 0.8), (2 * c + f, 0.8), (2 * c - 5 * f, 0.18), (2 * c + 5 * f, 0.18),
                       (3 * c - 2 * f, 0.22), (3 * c + 2 * f, 0.22), (4 * c - f, 0.1), (4 * c + f, 0.1), (6 * f, 0.3)]:
        x += gain * tone(freq, s, R)
    return "train/inverter", x, -22


def roll():
    s = 6.0
    x = loop_noise(s, R, [(28, -14), (55, 0), (120, -2), (240, -4), (500, -5), (900, -4), (1500, -10), (3000, -23), (9000, -56)])
    return "train/roll", x * wobble(s, R, 6, 0.10), -20


def wind():
    s = 8.0
    x = loop_noise(s, R, [(90, -16), (300, -3), (700, 0), (1800, -5), (5000, -15), (12000, -34)])
    return "train/wind", x * wobble(s, R, 1.0, 0.13), -22


def squeal():
    """Flange squeal: wandering high tones that come and go."""
    s = 6.0
    t = times(s, R)
    x = np.zeros(len(t))
    for freq, gain, phase in [(1870, 0.55, 0.4), (2640, 1.0, 1.9), (3950, 0.32, 4.0)]:
        drift = sum(a * np.sin(2 * np.pi * k * t / s + phase * k) for k, a in [(1, 9.0), (3, 4.0), (31, 0.22)])
        level = np.clip(0.55 + 0.45 * np.sin(2 * np.pi * 2 * t / s + phase * 3) + 0.2 * np.sin(2 * np.pi * 7 * t / s + phase), 0, 1)
        x += gain * level * np.sin(2 * np.pi * snap(freq, s) * t + drift)
    x += 0.25 * loop_noise(s, R, [(1200, -30), (2600, 0), (4500, -6), (9000, -30)])
    return "train/squeal", x * wobble(s, R, 12, 0.12), -24


def brake_rub():
    """Brake pads on the discs, heard at low speed."""
    s = 4.0
    t = times(s, R)
    x = loop_noise(s, R, [(150, -22), (500, -10), (1500, -2), (2600, 0), (5000, -9), (11000, -30)])
    x *= 0.75 + 0.25 * np.sin(2 * np.pi * 2 * t) * np.sin(2 * np.pi * 0.25 * t)
    x += 0.28 * tone(196, s, R) + 0.16 * tone(392, s, R)
    return "train/brake_rub", x, -24


def aircon():
    s = 6.0
    x = loop_noise(s, R, [(60, -10), (180, 0), (420, -3), (1200, -12), (3500, -24), (10000, -48)])
    for freq, gain in [(50, 0.25), (100, 0.6), (200, 0.32), (148, 0.22), (296, 0.14)]:
        x += gain * tone(freq, s, R)
    return "train/aircon", x * wobble(s, R, 0.8, 0.04), -24


def horn():
    """Two notes, as in version 0.1, with the reedy edge of an air horn."""
    s = 2.0
    x = np.zeros(round(s * R))
    for note, gain in [(312, 1.0), (392, 0.9)]:
        for part in range(1, 13):
            x += gain * np.exp(-0.5 * ((part - 2.4) / 2.6) ** 2) * tone(note * part, s, R)
    x += 0.10 * loop_noise(s, R, [(300, -20), (1500, 0), (5000, -14), (12000, -40)])
    return "train/horn", x * wobble(s, R, 9, 0.03), -14


# --- Train events ---

def knock(seconds, modes, bright, body):
    t = times(seconds, R)
    x = sum(g * np.sin(2 * np.pi * f * t + p) * np.exp(-t / d) for f, g, d, p in modes)
    return x + bright * band(noise(len(t)), 900, 5200, R) * np.exp(-t / 0.006) + body * band(noise(len(t)), 60, 500, R) * np.exp(-t / 0.035)


def lead(x):
    """A few silent milliseconds, so that the sound file cannot begin with a click."""
    return np.concatenate([np.zeros(round(0.005 * R)), x])


def joints():
    """Two wheels over a rail joint, for five speeds. The gap is the time between the axles."""
    for i, gap in enumerate((0.075, 0.105, 0.15, 0.24, 0.42)):
        x = np.zeros(round((gap + 0.4) * R))
        for k, gain in enumerate((1.0, 0.86)):
            hit = knock(0.32, [(74, 1.0, 0.07, 0), (158, 0.7, 0.045, 1), (410 + 25 * k, 0.4, 0.022, 0), (1130, 0.2, 0.012, 0), (2240, 0.1, 0.008, 0)], 0.5, 0.8)
            at = round(k * gap * R)
            x[at : at + len(hit)] += gain * hit
        yield f"train/joint_{i}", lead(fade(x, R, 0.001)), -20


def air(seconds, decay, low, high):
    t = times(seconds, R)
    x = band(noise(len(t)), low, high, R) * (np.exp(-t / decay) + 0.12 * np.exp(-t / (decay * 3)))
    return x * np.minimum(1, t / 0.012)


def brake_air():
    yield "train/brake_release", fade(air(1.3, 0.26, 1400, 9500) + 0.4 * air(1.3, 0.5, 500, 2500), R, end=0.3), -20
    yield "train/brake_apply", fade(air(0.6, 0.09, 1800, 9000), R, end=0.2), -24


def doors():
    n = round(2.5 * R)
    t = times(2.5, R)
    move = np.clip(np.minimum((t - 0.12) / 0.3, (2.38 - t) / 0.45), 0, 1)
    turn = 2 * np.pi * np.cumsum(120 + 170 * move) / R
    drive = 0.35 * np.sin(turn) + 0.22 * np.sin(2 * turn + 1) + 0.1 * np.sin(5 * turn)
    slide = band(noise(n), 350, 3800, R)
    whirr = move * (drive + 0.55 * slide * (1 + 0.25 * np.sin(2 * np.pi * 23 * t)))
    latch = knock(0.3, [(240, 0.8, 0.03, 0), (690, 0.6, 0.02, 0), (1650, 0.3, 0.012, 0)], 0.9, 0.5)
    thump = knock(0.35, [(96, 1.2, 0.06, 0), (205, 0.8, 0.04, 0), (520, 0.25, 0.02, 0)], 0.35, 1.3)
    for name, first, last in [("train/doors_open", 1.6 * latch, 0.7 * thump), ("train/doors_close", 0.5 * latch, 2.2 * thump)]:
        x = np.concatenate([whirr, np.zeros(R // 3)])
        x[: len(first)] += first
        x[round(2.36 * R) :][: len(last)] += last
        yield name, lead(fade(x, R)), -21


def bell(freq, seconds, decay):
    t = times(seconds, R)
    x = sum(g * np.sin(2 * np.pi * freq * m * t) * np.exp(-t / (decay * d)) for m, g, d in [(1, 1, 1), (2, 0.3, 0.6), (3.01, 0.16, 0.35), (5.4, 0.05, 0.15)])
    return x * np.minimum(1, t / 0.004)


def chimes():
    """Our own door signals: opening rises, closing alternates."""
    for name, notes in [("train/chime_open", [(523.25, 0.0), (783.99, 0.22)]),
                        ("train/chime_close", [(880.0, 0.0), (698.46, 0.17), (880.0, 0.34), (698.46, 0.51)])]:
        x = np.zeros(round(1.25 * R))
        for freq, at in notes:
            hit = bell(freq, 1.25 - at - 0.001, 0.2)
            x[round(at * R) :][: len(hit)] += hit
        yield name, fade(x, R, 0.002, 0.25), -20


# --- Stations ---

def hall():
    """Ventilation, escalator and the size of the hall."""
    s = 12.0
    t = times(s, R)
    sides = []
    for _ in range(2):
        x = loop_noise(s, R, [(45, -9), (110, 0), (300, -5), (900, -12), (2500, -23), (8000, -44)])
        sides.append(x)
    x = np.stack(sides, 1)
    machine = 0.4 * tone(100, s, R) + 0.25 * tone(147, s, R) + 0.16 * tone(294, s, R)
    step = np.zeros(len(t))
    for k in range(round(s * 2.5)):
        add(step, knock(0.12, [(330, 0.5, 0.02, 0), (820, 0.35, 0.01, 0)], 0.35, 0.3), (k / 2.5 + rng.normal(0, 0.008)) * R, 0.55 * rng.uniform(0.6, 1))
    x += stereo(machine + step, 0.35)
    return "city/hall", loop_reverb(x, room(R, 1.6, 4000), 0.5), -25


# --- The street, 12 m below ---

def rickshaw_bell(rings):
    """A thumb bell: quick strikes on a small steel dome."""
    x = np.zeros(round((0.42 * rings + 0.8) * R))
    base = rng.uniform(2150, 2700)
    for ring in range(rings):
        for k in range(rng.integers(5, 8)):
            t = times(0.6, R)
            hit = sum(g * np.sin(2 * np.pi * base * m * t + p) * np.exp(-t / d) for m, g, d, p in
                      [(1, 1, 0.16, 0), (1.007, 0.7, 0.16, 1), (1.62, 0.5, 0.08, 0), (2.51, 0.35, 0.05, 2)])
            at = round((ring * 0.42 + k * 0.047 + rng.uniform(0, 0.006)) * R)
            x[at : at + len(hit)] += hit * rng.uniform(0.6, 1)
    return x


def beep(notes, seconds, edge):
    """A road horn: buzzing tones with a sharp start and stop."""
    t = times(seconds, R)
    x = np.zeros(len(t))
    for note in notes:
        for part in range(1, 11):
            if note * part < R * 0.45:
                x += part ** -edge * np.sin(2 * np.pi * note * part * t + part * part)
    return x * np.clip(np.minimum(t / 0.015, (seconds - t) / 0.03), 0, 1)


def engine_pass(seconds, idle, rough, bright):
    """A vehicle going by: engine pulses with noise, rising and falling."""
    t = times(seconds, R)
    x_ = (t / seconds - 0.5) * 2
    bend = 1 - 0.05 * np.tanh(4 * x_)
    turn = np.cumsum(idle * bend * (1 + 0.05 * np.sin(2 * np.pi * 0.35 * t + rng.uniform(0, 6)))) / R
    pulse = np.exp(-(turn % 1.0) * 7) - 0.142
    x = pulse + rough * band(noise(len(t)), 200, bright, R) * (0.5 + 0.5 * np.exp(-(turn % 1.0) * 4))
    return band(x, 40, bright, R) / (1 + (4.5 * x_) ** 2) * np.clip(np.minimum(t, seconds - t) / 0.4, 0, 1)


def street_event(kind):
    if kind == "bell":
        return rickshaw_bell(rng.integers(1, 4)), 0.10
    if kind == "cng":
        f = rng.uniform(430, 520)
        beat = beep([f, f * 1.03], rng.uniform(0.1, 0.22), 0.8)
        return np.concatenate([beat, np.zeros(2200), beat] if rng.random() < 0.6 else [beat]), 0.05
    if kind == "car":
        f = rng.uniform(370, 430)
        return beep([f, f * 1.26], rng.uniform(0.2, 0.6), 1.0), 0.06
    f = rng.uniform(210, 260)
    return beep([f, f * 1.19, f * 1.5], rng.uniform(0.6, 1.2), 0.9), 0.05


def street():
    s = 40.0
    x = np.stack([loop_noise(s, R, [(35, -7), (70, 0), (160, -4), (500, -11), (1200, -15), (3000, -27), (9000, -50)]) * wobble(s, R, 0.3, 0.12) for _ in range(2)], 1) * 0.32
    for k in range(15):
        three_wheeler = k % 3 != 0
        length = rng.uniform(5, 9)
        go = engine_pass(length, *((rng.uniform(75, 105), 0.35, 1900) if three_wheeler else (rng.uniform(32, 46), 0.5, 900)))
        pan = np.linspace(-0.8, 0.8, len(go)) * rng.choice([-1, 1])
        a = (pan + 1) * np.pi / 4
        add(x, np.stack([go * np.cos(a), go * np.sin(a)], 1), (k + rng.uniform(0, 0.8)) * s / 15 * R, rng.uniform(0.9, 1.6))
    for k in range(34):
        hit, gain = street_event(rng.choice(["bell", "cng", "car", "bus"], p=[0.46, 0.28, 0.18, 0.08]))
        far = rng.uniform(0.2, 1.0)
        hit = band(hit, None, 1800 + 5000 * far, R)
        add(x, stereo(hit, rng.uniform(-0.9, 0.9)), (k + rng.uniform(0, 0.9)) * s / 34 * R, gain * far * 1.3)
    return "city/street", loop_reverb(x, room(R, 0.9, 3500), 0.35), -23


def street_shots():
    """Closer sounds that the game plays now and then, so the street does not repeat."""
    ir = room(R, 0.8, 4000)
    for i, (kind, pan) in enumerate([("bell", -0.6), ("bell", 0.5), ("cng", 0.6), ("cng", -0.4), ("car", 0.2), ("bus", -0.2)]):
        x = band(street_event(kind)[0], 90, 7000, R)
        yield f"city/shot_{i}", fade(reverb(stereo(x, pan), ir, 0.35), R, 0.002, 0.4), -24


def birds():
    """Open land at Diabari by day."""
    s = 30.0
    x = np.stack([loop_noise(s, R, [(120, -10), (300, 0), (900, -5), (3000, -16), (9000, -36)]) * wobble(s, R, 0.25, 0.3) for _ in range(2)], 1) * 0.05
    for k in range(26):
        base, pan, gain = rng.uniform(2300, 4600), rng.uniform(-0.9, 0.9), rng.uniform(0.15, 0.7)
        shape = rng.integers(0, 3)
        at = (k + rng.uniform(0, 0.9)) * s / 26
        for i in range(rng.integers(2, 7)):
            d = rng.uniform(0.05, 0.13) if shape else rng.uniform(0.14, 0.24)
            t = times(d, R)
            u = t / d
            f = base * (1 + [0.18 * np.sin(np.pi * u), 0.3 * (1 - u), 0.12 * np.sin(2 * np.pi * 3 * u)][shape])
            add(x, stereo(np.sin(2 * np.pi * np.cumsum(f) / R) * np.sin(np.pi * u) ** 1.5, pan), (at + i * (d + 0.06)) * R, gain)
    return "city/birds", loop_reverb(x, room(R, 0.7, 6000), 0.25), -28


def crickets():
    """The same land at night."""
    s = 20.0
    t = times(s, R)
    x = np.stack([loop_noise(s, R, [(120, -8), (300, 0), (900, -8), (3000, -20), (9000, -40)]) for _ in range(2)], 1) * 0.10
    for _ in range(7):
        f, rate, gate = rng.uniform(3700, 5200), snap(rng.uniform(24, 38), s), snap(rng.uniform(0.7, 1.7), s)
        trill = np.clip(np.sin(2 * np.pi * rate * t + rng.uniform(0, 6)), 0, 1) ** 1.5
        song = 1 / (1 + np.exp(-9 * (np.sin(2 * np.pi * gate * t + rng.uniform(0, 6)) + 0.1)))
        x += stereo(tone(f, s, R) * trill * song, rng.uniform(-0.9, 0.9)) * rng.uniform(0.15, 0.5)
    return "city/crickets", x, -29


# --- Weather ---

def drops(s, count, low, high, ring):
    x = np.zeros((round(s * R), 2))
    for _ in range(count):
        d = rng.uniform(0.6, 1.6) * ring
        t = times(d * 6, R)
        hit = np.sin(2 * np.pi * np.exp(rng.uniform(np.log(low), np.log(high))) * t) * np.exp(-t / d) + 0.4 * noise(len(t)) * np.exp(-t / (d * 0.3))
        add(x, stereo(hit, rng.uniform(-0.9, 0.9)), rng.uniform(0, s * R), rng.pareto(3.0) + 0.1)
    return x


def rain():
    s = 14.0
    base = np.stack([loop_noise(s, R, [(120, -20), (500, -9), (1800, -2), (5000, 0), (9000, -4), (15000, -14)]) * wobble(s, R, 0.4, 0.07) for _ in range(2)], 1)
    yield "city/rain_open", base * 0.8 + 0.8 * drops(s, 5000, 1200, 6500, 0.002), -22
    base = np.stack([loop_noise(s, R, [(70, -8), (200, 0), (600, -3), (1500, -9), (4000, -20), (12000, -38)]) * wobble(s, R, 0.4, 0.07) for _ in range(2)], 1)
    yield "city/rain_roof", base * 0.6 + 1.6 * drops(s, 2600, 260, 1500, 0.006) + 0.7 * drops(s, 500, 1800, 4200, 0.002), -23


def thunder():
    for i, (length, near) in enumerate([(8.0, 0.0), (9.0, 0.35), (7.0, 1.0)]):
        t = times(length, R)
        x = np.zeros((len(t), 2))
        for side in range(2):
            low = band(noise(len(t)), 28, 140 + 160 * near, R)
            low /= np.std(low)
            envelope = np.zeros(len(t))
            for _ in range(9):
                at = rng.uniform(0, 0.55) * length * (1 - 0.4 * near)
                envelope += rng.uniform(0.4, 1.0) * np.exp(-((at * (at > 0.3)) / length) * 1.5) * np.exp(-np.maximum(t - at, 0) / rng.uniform(0.4, 1.3)) / (1 + np.exp(-(t - at) / 0.05))
            x[:, side] = low * envelope
            crack = band(noise(len(t)), 200, 3500, R) * (0.5 + 0.5 * np.sign(band(noise(len(t)), None, 30, R)))
            x[:, side] += near * 2.2 * crack * np.exp(-t / 0.3) + near * 0.5 * crack * np.exp(-((t - 0.7) / 0.3) ** 2)
        x = reverb(x, room(R, 2.5, 1500), 0.6)[: len(t)]
        yield f"city/thunder_{i}", fade(x, R, 0.02, 2.0), [-23, -21, -18][i]


STEREO_QUALITY = 3
MAKERS = [motor, inverter, roll, wind, squeal, brake_rub, aircon, horn, joints, brake_air, doors, chimes,
          hall, street, street_shots, birds, crickets, rain, thunder]

if __name__ == "__main__":
    for i, maker in enumerate(MAKERS):
        if len(sys.argv) > 1 and maker.__name__ not in sys.argv[1:]:
            continue
        rng.bit_generator.state = np.random.default_rng(100 + i).bit_generator.state
        made = maker()
        for name, x, lufs in ([made] if isinstance(made, tuple) else made):
            save(name, x, R, lufs, STEREO_QUALITY if x.ndim == 2 else 4)
