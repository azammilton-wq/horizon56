#!/usr/bin/env python3
"""Make the tiled PBR textures of the track and the stations, from noise and simple shapes.

Usage: python3 tools/route/make_textures.py [output folder] [names...]

Every surface gets three WebP files that repeat without a seam:
  <name>_a  colour, with height in alpha (1 is high)
  <name>_n  normal map, OpenGL style (green up)
  <name>_r  red occlusion, green roughness, blue metallic
Needs numpy and Pillow. The output is deterministic.
"""
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

OUT = Path(__file__).resolve().parents[2] / "track" / "textures"
N = 1024
Y, X = np.mgrid[0:N, 0:N] / N


def noise(seed, low, high, power=1.0, stretch=(1.0, 1.0)):
    """Periodic noise between two frequencies (waves per tile), scaled to 0..1."""
    rng = np.random.default_rng(seed)
    f = np.fft.fftfreq(N, 1.0 / N)
    fy, fx = np.meshgrid(f * stretch[1], f * stretch[0], indexing="ij")
    r = np.hypot(fx, fy)
    band = np.where((r >= low) & (r <= high), 1.0 / np.maximum(r, 1.0) ** power, 0.0)
    v = np.fft.ifft2(np.fft.fft2(rng.standard_normal((N, N))) * band).real
    v = (v - v.mean()) / (v.std() + 1e-9)
    return np.clip(v / 5.0 + 0.5, 0.0, 1.0)


def blur(a, radius):
    f = np.fft.fftfreq(N)
    fy, fx = np.meshgrid(f, f, indexing="ij")
    return np.fft.ifft2(np.fft.fft2(a) * np.exp(-2 * (np.pi * radius) ** 2 * (fx**2 + fy**2))).real


def step(a, low, high):
    t = np.clip((a - low) / (high - low), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def mix(a, b, t):
    t = np.asarray(t)[..., None] if np.ndim(t) == 2 else t
    return np.asarray(a) * (1.0 - t) + np.asarray(b) * t


def grey(v):
    return np.repeat(np.asarray(v)[..., None], 3, axis=2)


def specks(seed, count, r_low, r_high):
    """Round spots with wrap-around, 1 in the middle and 0 outside."""
    rng = np.random.default_rng(seed)
    out = np.zeros((N, N))
    for _ in range(count):
        cx, cy, r = rng.integers(N), rng.integers(N), rng.uniform(r_low, r_high)
        k = int(r) + 2
        ys, xs = np.mgrid[-k:k + 1, -k:k + 1]
        d = np.clip(1.0 - np.hypot(xs, ys) / r, 0.0, 1.0)
        iy, ix = (ys + cy) % N, (xs + cx) % N
        out[iy, ix] = np.maximum(out[iy, ix], d)
    return out


def save(name, color, height, rough, metal=0.0, relief=8.0, ao=None):
    """relief: how strongly height becomes slope. Heights are 0..1."""
    height = np.clip(height, 0.0, 1.0)
    dx = (np.roll(height, -1, 1) - np.roll(height, 1, 1)) * relief
    dy = (np.roll(height, -1, 0) - np.roll(height, 1, 0)) * relief
    n = np.stack([-dx, dy, np.ones_like(dx)], 2)
    n /= np.linalg.norm(n, axis=2, keepdims=True)
    if ao is None:
        ao = np.clip(1.0 - (blur(height, 9) - height) * 2.2, 0.0, 1.0)
    metal = np.broadcast_to(np.asarray(metal, float), (N, N))
    rough = np.broadcast_to(np.asarray(rough, float), (N, N))

    def put(suffix, planes, quality):
        data = (np.clip(planes, 0, 1) * 255 + 0.5).astype(np.uint8)
        Image.fromarray(data).save(OUT / f"{name}_{suffix}.webp", quality=quality, method=5, exact=True)

    put("a", np.concatenate([color, height[..., None]], 2), 88)
    put("n", n * 0.5 + 0.5, 92)
    put("r", np.stack([ao, rough, metal], 2), 85)
    print(name)


# --- Surfaces. Tile sizes in metres are in track/surfaces.gd. ---

def concrete():
    """Weathered cast concrete: board marks, air holes, water stains, hairline cracks."""
    cloud, fine, grain = noise(1, 1, 8, 1.2), noise(2, 8, 60, 0.8), noise(3, 60, 400, 0.3)
    drips = noise(4, 2, 60, 0.6, (1.0, 7.0))
    holes = specks(5, 260, 1.2, 4.5)
    crack = np.abs(noise(6, 2, 24, 1.4) - 0.5)
    crack = step(0.004 - crack, 0.0, 0.004) * step(noise(7, 1, 4), 0.55, 0.62)
    boards = np.abs((X * 4 % 1) - 0.5) > 0.4965
    tone = 0.62 + (cloud - 0.5) * 0.14 + (fine - 0.5) * 0.08 + (grain - 0.5) * 0.08
    tone -= step(drips, 0.55, 0.9) * 0.10 + holes * 0.13 + crack * 0.14 + boards * 0.05
    color = grey(tone) * [1.0, 0.985, 0.945]
    color = mix(color, color * [1.02, 0.96, 0.84], step(noise(8, 1, 6), 0.5, 0.8) * 0.35)
    height = 0.72 + (fine - 0.5) * 0.18 + (grain - 0.5) * 0.10 - step(holes, 0.0, 0.5) * 0.5 \
        - crack * 0.5 - boards * 0.12
    rough = 0.86 + (grain - 0.5) * 0.12 - step(drips, 0.55, 0.85) * 0.12
    save("concrete", color, height, rough, relief=6.0)


def brick():
    """Running bond, 10 x 30 bricks in a 2.5 m tile."""
    across, up = 10, 30
    row = np.floor(Y * up)
    u = X * across + 0.5 * (row % 2)
    col = np.floor(u) % across
    fu, fv = u % 1.0, (Y * up) % 1.0
    edge = np.minimum(np.minimum(fu, 1 - fu) * 0.25, np.minimum(fv, 1 - fv) / 12.0)  # metres
    wobble = (noise(11, 8, 80, 0.6) - 0.5) * 0.004
    face = step(edge + wobble, 0.0035, 0.0075)
    rng = np.random.default_rng(12)
    shade = rng.uniform(0.86, 1.10, (up, across))[row.astype(int), col.astype(int)]
    warm = rng.uniform(-0.03, 0.03, (up, across))[row.astype(int), col.astype(int)]
    grain, cloud = noise(13, 40, 400, 0.4), noise(14, 1, 8, 1.0)
    clay = np.stack([0.53 + warm, 0.27 + warm * 0.3, 0.215 + 0 * warm], 2)
    clay = clay * (shade * (0.9 + (grain - 0.5) * 0.35 + (cloud - 0.5) * 0.3))[..., None]
    joint = grey(0.42 + (grain - 0.5) * 0.15) * [1.0, 0.93, 0.86]
    height = 0.25 + face * 0.6 + (grain - 0.5) * 0.16
    save("brick", mix(joint, clay, face), height, 0.80 + (1 - face) * 0.1 + (grain - 0.5) * 0.1, relief=5.0)


def granite():
    """Polished speckled granite, 4 x 4 slabs with thin joints."""
    k = 4
    fu, fv = (X * k) % 1.0, (Y * k) % 1.0
    edge = np.minimum(np.minimum(fu, 1 - fu), np.minimum(fv, 1 - fv)) * N / k
    slab = step(edge, 0.8, 2.4)
    rng = np.random.default_rng(21)
    ix, iy = np.floor(X * k).astype(int), np.floor(Y * k).astype(int)
    tint = rng.uniform(0.93, 1.05, (k, k))[iy, ix]
    a, b, c = noise(22, 60, 300, 0.2), noise(23, 90, 420, 0.1), noise(24, 20, 90, 0.4)
    base = grey(0.47 + (c - 0.5) * 0.18) * [1.0, 0.985, 0.96]
    base = mix(base, [0.70, 0.685, 0.66], step(a, 0.58, 0.72) * 0.8)
    base = mix(base, [0.13, 0.125, 0.13], step(b, 0.60, 0.72) * 0.85)
    base *= tint[..., None]
    scuff = step(noise(25, 2, 40, 0.8), 0.52, 0.8)
    rough = 0.10 + scuff * 0.10 + (a - 0.5) * 0.03
    save("granite", mix([0.20, 0.195, 0.185], base, slab), 0.4 + slab * 0.55 + (c - 0.5) * 0.01,
         np.where(slab > 0.5, rough, 0.75), relief=2.0)


def tactile():
    """Yellow warning tiles, 2 x 2 in 0.6 m, with raised flat-topped domes."""
    k, domes = 2, 6
    fu, fv = (X * k) % 1.0, (Y * k) % 1.0
    edge = np.minimum(np.minimum(fu, 1 - fu), np.minimum(fv, 1 - fv)) * N / k
    tile = step(edge, 1.5, 5.0)
    du, dv = (X * k * domes) % 1.0 - 0.5, (Y * k * domes) % 1.0 - 0.5
    dome = 1.0 - step(np.hypot(du, dv), 0.22, 0.36)
    grain, wear = noise(31, 40, 400, 0.4), noise(32, 2, 30, 0.8)
    color = mix([0.80, 0.52, 0.055], [0.91, 0.64, 0.12], dome * 0.7)
    color = color * (0.92 + (grain - 0.5) * 0.25)[..., None]
    color = mix(color, [0.36, 0.30, 0.20], np.clip(step(wear, 0.55, 0.95) * (1 - dome * 0.6) * 0.4, 0, 1))
    color = mix([0.24, 0.21, 0.17], color, tile)
    save("tactile", color, tile * 0.30 + dome * 0.65 + (grain - 0.5) * 0.04,
         0.62 - dome * 0.18 + (grain - 0.5) * 0.1, relief=9.0)


def corrugated():
    """Painted roof sheet: 5 ribs across X in 1.25 m, screws, faint dirt between ribs."""
    p = (X * 5) % 1.0
    rib = step(0.5 - np.abs(p - 0.5), 0.30, 0.40)
    small = (1 - step(np.abs(p - 0.17), 0.02, 0.035)) * 0.18 + (1 - step(np.abs(p - 0.83), 0.02, 0.035)) * 0.18
    screw_u, screw_v = p - 0.5, (Y * 1) % 1.0 - 0.5
    screw = 1 - step(np.hypot(screw_u / 5, screw_v), 0.004, 0.0065)
    dirt, grain = noise(41, 2, 40, 0.8, (1.0, 5.0)), noise(42, 40, 400, 0.3)
    tone = 0.80 - (1 - rib) * step(dirt, 0.35, 0.95) * 0.16 + (grain - 0.5) * 0.05 - screw * 0.35
    save("corrugated", grey(tone), np.maximum(rib, small) * 0.85 + screw * 0.12, 0.42 + (dirt - 0.5) * 0.25,
         relief=22.0)


def paint():
    """Thick paint over steel: slight orange peel, small chips, runs of dirt."""
    peel, dirt = noise(51, 30, 120, 0.4), noise(52, 2, 40, 0.8, (1.0, 6.0))
    chips = step(noise(53, 10, 70, 0.5), 1.0, 1.01)
    tone = 0.90 - step(dirt, 0.55, 0.9) * 0.12 + (peel - 0.5) * 0.03
    color = mix(grey(tone) * [1.0, 0.99, 0.965], [0.33, 0.27, 0.22], chips * 0.8)
    save("paint", color, 0.7 + (peel - 0.5) * 0.10 - chips * 0.3, 0.38 + (peel - 0.5) * 0.12 + chips * 0.4,
         relief=3.0)


def stainless():
    """Brushed stainless steel, grain along X."""
    brush = noise(61, 4, 500, 0.15, (0.03, 1.0))
    smudge, scratch = noise(62, 2, 20, 1.0), step(noise(63, 20, 400, 0.3, (0.04, 1.0)), 0.80, 0.9)
    tone = 0.62 + (brush - 0.5) * 0.14 - scratch * 0.05
    save("stainless", grey(tone) * [1.0, 0.995, 0.98], 0.5 + (brush - 0.5) * 0.5,
         0.27 + (brush - 0.5) * 0.18 + step(smudge, 0.5, 0.85) * 0.16, 1.0, relief=1.2, ao=np.ones((N, N)))


def galvanised():
    """Zinc-coated steel with its crystal pattern and a little white rust."""
    rng = np.random.default_rng(71)
    pts, tones = rng.random((260, 2)), rng.uniform(0.40, 0.60, 260)
    best, tone = np.full((N, N), 9.0), np.zeros((N, N))
    for (px, py), t in zip(pts, tones):
        dx, dy = np.abs(X - px), np.abs(Y - py)
        d = np.minimum(dx, 1 - dx) ** 2 + np.minimum(dy, 1 - dy) ** 2
        near = d < best
        best, tone = np.where(near, d, best), np.where(near, t, tone)
    grain, bloom = noise(72, 60, 400, 0.3), step(noise(73, 2, 30, 0.8), 0.62, 0.9)
    value = tone + (grain - 0.5) * 0.08
    save("galvanised", mix(grey(value) * [0.97, 1.0, 1.03], [0.62, 0.62, 0.60], bloom * 0.6),
         0.5 + (grain - 0.5) * 0.2, 0.45 + (tone - 0.5) * 0.4 + bloom * 0.3, 0.75 - bloom * 0.6, relief=2.0)


def rust():
    """Rail sides, clips and base plates: brown scale over steel."""
    cloud, fine, grain = noise(81, 3, 30, 0.8), noise(82, 20, 200, 0.5), noise(83, 80, 500, 0.2)
    color = mix([0.20, 0.135, 0.10], [0.36, 0.22, 0.13], step(cloud, 0.3, 0.75))
    color = mix(color, [0.11, 0.09, 0.085], step(fine, 0.55, 0.8) * 0.7) * (0.8 + (grain - 0.5) * 0.7)[..., None]
    save("rust", color, 0.5 + (fine - 0.5) * 0.5 + (grain - 0.5) * 0.3, 0.88 - step(cloud, 0.6, 0.9) * 0.2,
         0.25, relief=5.0)


def ballast():
    """Broken stone, drawn as tilted many-sided lumps, largest height wins."""
    rng = np.random.default_rng(91)
    height, tone = np.zeros((N, N)), np.full((N, N), 0.12)
    hue = np.zeros((N, N))
    for layer, (count, low, high) in enumerate([(900, 26, 40), (900, 22, 38), (700, 18, 34)]):
        for _ in range(count):
            cx, cy, r = rng.integers(N), rng.integers(N), rng.uniform(low, high)
            k = int(r * 1.3)
            ys, xs = np.mgrid[-k:k + 1, -k:k + 1]
            d = np.full(xs.shape, 9.0)
            sides = rng.integers(5, 8)
            for s in range(sides):  # distance to the nearest of a few cutting planes
                a = 2 * np.pi * (s + rng.uniform(-0.3, 0.3)) / sides
                d = np.minimum(d, rng.uniform(0.72, 1.0) - (xs * np.cos(a) + ys * np.sin(a)) / r)
            t = rng.uniform(-0.25, 0.25, 2)
            z = 0.25 + layer * 0.14 + np.minimum(d * 0.75, rng.uniform(0.18, 0.30)) \
                + (xs * t[0] + ys * t[1]) / r * 0.35
            z = np.where(d > 0, z, -1)
            iy, ix = (ys + cy) % N, (xs + cx) % N
            win = z > height[iy, ix]
            height[iy, ix] = np.where(win, z, height[iy, ix])
            tone[iy, ix] = np.where(win, rng.uniform(0.27, 0.52), tone[iy, ix])
            hue[iy, ix] = np.where(win, rng.uniform(-1, 1), hue[iy, ix])
    grain = noise(92, 50, 450, 0.3)
    height = height / height.max()
    color = grey(tone * (0.85 + (grain - 0.5) * 0.6))
    color = color * np.stack([1 + hue * 0.07, 1 + hue * 0.01, 1 - hue * 0.08], 2)
    dust = step(noise(93, 2, 12), 0.45, 0.8)
    color = mix(color, color * [1.12, 0.93, 0.74], dust * 0.7)
    save("ballast", color, height * 0.95 + (grain - 0.5) * 0.06, 0.92, relief=5.0)


def extras():
    """Macro dirt noise, spot light cookie, and the information posters."""
    macro = np.stack([noise(101, 1, 12, 1.1), noise(102, 2, 30, 0.8), noise(103, 1, 5, 1.0)], 2)
    Image.fromarray((macro * 255).astype(np.uint8)).resize((512, 512), Image.BOX).save(OUT / "macro.webp", quality=90)
    # Lamp behind a square louvre: warm middle, soft edge, dark slats.
    r = np.hypot(X - 0.5, Y - 0.5) * 2
    v = (1 - step(r, 0.55, 0.98)) * (0.55 + 0.45 * (1 - step(r, 0.0, 0.5)))
    v *= 0.62 + 0.38 * step(np.abs((X * 9) % 1 - 0.5), 0.06, 0.16)
    v *= 0.90 + 0.10 * np.cos(r * 26)
    cookie = Image.fromarray((np.clip(v, 0, 1)[..., None] * [255, 246, 228]).astype(np.uint8))
    cookie.resize((256, 256), Image.LANCZOS).save(OUT / "cookie.webp", quality=92)
    print("extras")


ALL = [concrete, brick, granite, tactile, corrugated, paint, stainless, galvanised, rust, ballast, extras]

if __name__ == "__main__":
    if len(sys.argv) > 1:
        OUT = Path(sys.argv[1])
    OUT.mkdir(parents=True, exist_ok=True)
    for make in ALL:
        if len(sys.argv) < 3 or make.__name__ in sys.argv[2:]:
            make()
