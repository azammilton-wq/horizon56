"""Building blocks for the game's sounds. Everything is made from sines, noise and envelopes.

Loops are periodic by construction: tones fit a whole number of cycles, noise is
made in the frequency domain, and tails and reverb wrap round to the start.
"""
import json
import subprocess
import tempfile
from pathlib import Path

import numpy as np
import soundfile as sf
from scipy import signal

AUDIO = Path(__file__).resolve().parent.parent
rng = np.random.default_rng(6)


def times(seconds, rate):
    return np.arange(round(seconds * rate)) / rate


def snap(freq, seconds):
    """Nearest frequency with a whole number of cycles in the loop."""
    return np.round(np.asarray(freq) * seconds) / seconds


def tone(freq, seconds, rate, phase=None):
    phase = rng.uniform(0, 2 * np.pi) if phase is None else phase
    return np.sin(2 * np.pi * snap(freq, seconds) * times(seconds, rate) + phase)


def loop_noise(seconds, rate, curve):
    """Periodic noise. curve: (Hz, dB) points, joined by straight lines over log frequency."""
    n = round(seconds * rate)
    f = np.fft.rfftfreq(n, 1 / rate)
    hz, db = np.array(curve, float).T
    level = np.interp(np.log(np.maximum(f, 1.0)), np.log(hz), db, left=-90, right=-90)
    spectrum = 10 ** (level / 20) * np.exp(2j * np.pi * rng.random(len(f)))
    spectrum[0] = 0
    x = np.fft.irfft(spectrum, n)
    return x / np.std(x)


def wobble(seconds, rate, fastest, depth):
    """Slow periodic random gain around 1."""
    x = loop_noise(seconds, rate, [(1.0 / seconds, 0), (fastest, 0), (fastest * 1.3, -60)]) if fastest > 1.0 else None
    if x is None:
        t = times(seconds, rate)
        x = sum(np.sin(2 * np.pi * k * t / seconds + rng.uniform(0, 6.3)) for k in range(1, max(2, int(fastest * seconds)) + 1))
        x = x / np.std(x)
    return np.clip(1 + depth * x, 0, None)


def noise(n):
    return rng.standard_normal(n)


def band(x, low, high, rate, order=2):
    if low and high:
        sos = signal.butter(order, [low, min(high, rate * 0.49)], "bandpass", fs=rate, output="sos")
    elif low:
        sos = signal.butter(order, low, "highpass", fs=rate, output="sos")
    else:
        sos = signal.butter(order, min(high, rate * 0.49), "lowpass", fs=rate, output="sos")
    return signal.sosfilt(sos, x, axis=0)


def loop_band(x, low, high, rate, order=2):
    """Filter for loops: the filter has already settled when the loop starts."""
    return band(np.concatenate([x, x]), low, high, rate, order)[len(x):]


def room(rate, seconds, bright, spread=1.0):
    """Stereo reverb impulse. bright: highest frequency kept."""
    n = round(rate * seconds * 1.3)
    t = np.arange(n) / rate
    ir = rng.standard_normal((n, 2)) * np.exp(-6.9 * t / seconds)[:, None]
    ir[:, 1] = spread * ir[:, 1] + (1 - spread) * ir[:, 0]
    ir = band(ir, 120, bright, rate)
    return ir / np.sqrt((ir ** 2).sum(0))


def stereo(x, pan=0.0):
    a = (pan + 1) * np.pi / 4
    return np.stack([x * np.cos(a), x * np.sin(a)], 1)


def reverb(x, ir, wet, dry=1.0):
    if x.ndim == 1:
        x = stereo(x)
    x = np.concatenate([x, np.zeros((len(ir), 2))])
    return dry * x + wet * signal.fftconvolve(x, ir, axes=0)[: len(x)]


def loop_reverb(x, ir, wet, dry=1.0):
    n = len(x)
    pad = np.zeros((n, 2))
    for at in range(0, len(ir), n):
        part = ir[at : at + n]
        pad[: len(part)] += part
    return dry * x + wet * np.fft.irfft(np.fft.rfft(x, axis=0) * np.fft.rfft(pad, axis=0), n, axis=0)


def add(track, x, at, gain=1.0):
    """Mixes x into a loop at sample `at`; what passes the end goes on at the start."""
    index = (round(at) + np.arange(len(x))) % len(track)
    np.add.at(track, index, x * gain)


def fade(x, rate, start=0.004, end=0.05):
    x = x.copy()
    a, b = round(start * rate), round(end * rate)
    up, down = np.linspace(0, 1, a), np.linspace(1, 0, b) ** 2
    if x.ndim == 2:
        up, down = up[:, None], down[:, None]
    x[:a] *= up
    x[len(x) - b :] *= down
    return x


def loudness(x, rate):
    """Integrated loudness in LUFS (ITU-R BS.1770-4)."""
    x = x[:, None] if x.ndim == 1 else x
    x = signal.resample_poly(x, 48000 // np.gcd(48000, rate), rate // np.gcd(48000, rate), axis=0)
    x = signal.lfilter([1.53512485958697, -2.69169618940638, 1.19839281085285], [1, -1.69065929318241, 0.73248077421585], x, axis=0)
    x = signal.lfilter([1, -2, 1], [1, -1.99004745483398, 0.99007225036621], x, axis=0)
    size, hop = 19200, 4800
    if len(x) < size:
        x = np.pad(x, ((0, size - len(x)), (0, 0)))
    power = np.array([(x[i : i + size] ** 2).mean(0).sum() for i in range(0, len(x) - size + 1, hop)])
    lufs = -0.691 + 10 * np.log10(power + 1e-15)
    keep = lufs > -70
    if not keep.any():
        return -99.0
    gate = -0.691 + 10 * np.log10(power[keep].mean()) - 10
    return -0.691 + 10 * np.log10(power[keep & (lufs > gate)].mean())


def squash(x, ceiling):
    """Rounds off the few peaks above the ceiling."""
    knee = ceiling * 0.7
    over = np.abs(x) > knee
    y = x.copy()
    y[over] = np.sign(x[over]) * (knee + (ceiling - knee) * np.tanh((np.abs(x[over]) - knee) / (ceiling - knee)))
    return y


def save(name, x, rate, lufs, quality=4, ceiling_db=-2.0):
    """Sets the loudness and writes audio/<name>.ogg."""
    ceiling = 10 ** (ceiling_db / 20)
    for _ in range(4):
        x = squash(x * 10 ** ((lufs - loudness(x, rate)) / 20), ceiling)
    path = AUDIO / f"{name}.ogg"
    path.parent.mkdir(exist_ok=True)
    with tempfile.NamedTemporaryFile(suffix=".wav") as raw:
        sf.write(raw.name, x, rate, subtype="FLOAT")
        subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", raw.name, "-map_metadata", "-1", "-fflags", "+bitexact",
                        "-c:a", "libvorbis", "-q:a", str(quality), str(path)], check=True)
    print(f"{name:24s} {len(x) / rate:6.2f} s  {loudness(x, rate):6.1f} LUFS  peak {20 * np.log10(np.abs(x).max()):5.1f} dB  {path.stat().st_size / 1024:6.0f} KB", flush=True)
