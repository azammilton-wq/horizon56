"""Makes weather/textures/clouds.webp: seamless noise for the sky and the rain.

    python3 weather/tools/make_textures.py

R: large clouds, G: fine wisps, B: middle size, A: unused.
"""
from pathlib import Path

import numpy as np
from PIL import Image

N = 512
OUT = Path(__file__).resolve().parents[1] / "textures"


def noise(seed, power, low, high):
    rng = np.random.default_rng(seed)
    f = np.fft.fft2(rng.standard_normal((N, N)))
    ky = np.fft.fftfreq(N)[:, None] * N
    kx = np.fft.fftfreq(N)[None, :] * N
    k = np.hypot(kx, ky)
    gain = np.where((k >= low) & (k <= high), 1.0 / np.maximum(k, 1e-6) ** power, 0)
    out = np.real(np.fft.ifft2(f * gain))
    lo, hi = np.percentile(out, (1, 99))
    return np.clip((out - lo) / (hi - lo), 0, 1)


def billow(seed, power, low, high):
    """Rounded tops and sharp gaps, as cumulus has."""
    a = noise(seed, power, low, high)
    b = noise(seed + 1, power, low * 2, high)
    return np.clip(a * 0.75 + (1 - np.abs(b * 2 - 1)) * 0.25, 0, 1)


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    layers = [billow(11, 1.75, 2, 200), billow(21, 1.45, 4, 250), noise(31, 1.5, 6, 250)]
    layers = [(x - x.min()) / (x.max() - x.min()) for x in layers]
    image = np.dstack(layers) * 255
    Image.fromarray(image.astype(np.uint8)).save(OUT / "clouds.webp", quality=92, method=6)


if __name__ == "__main__":
    main()
