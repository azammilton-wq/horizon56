#!/usr/bin/env python3
"""Draw the city's surface maps. Everything is made by this program from noise and shapes.

Usage: python3 tools/city/make_textures.py <folder with the sign fonts>

Writes to data/: city_albedo, city_normal, city_orm (occlusion, roughness, metallic,
height), city_cutout and city_signs, all .webp. The first four are grids of 1024 or 512 px
layers that Godot imports as texture arrays. Needs numpy and Pillow with Raqm (for Bangla).

Albedo alpha says how much the paint colour of a building tints the surface.
"""
import math
import random
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "data"
N = 1024
COLUMNS, ROWS = 4, 6
ORM_N = 512

NAMES = ["plaster", "weathered", "brick", "concrete",
         "flat_a", "flat_b", "flat_c", "flat_shop",
         "flat_office", "roof", "asphalt", "dirt",
         "grass", "paver", "tin", "shutter",
         "goods", "panes", "tiles", "metal",
         "water", "gate", "bark", "seats"]


def noise(seed, power=2.0, low=1, high=400, stretch=(1.0, 1.0)):
    """Seamless cloud noise from 0 to 1. `power` is how fast fine detail fades."""
    rng = np.random.default_rng(seed)
    f = np.fft.fft2(rng.standard_normal((N, N)))
    ky = np.fft.fftfreq(N)[:, None] * N * stretch[1]
    kx = np.fft.fftfreq(N)[None, :] * N * stretch[0]
    k = np.sqrt(kx * kx + ky * ky)
    gain = np.where((k >= low) & (k <= high), 1.0 / np.maximum(k, 1e-6) ** (power / 2), 0)
    out = np.real(np.fft.ifft2(f * gain))
    lo, hi = np.percentile(out, (1, 99))
    return np.clip((out - lo) / (hi - lo), 0, 1)


def smooth(x, a, b):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def paint(rgb):
    return np.ones((N, N, 3)) * (np.array(rgb) / 255.0)


def mix(a, b, t):
    return a + (b - a) * t[..., None]


def picture(array):
    return Image.fromarray((np.clip(array, 0, 1) * 255 + 0.5).astype(np.uint8))


class Surface:
    def __init__(self, rgb, rough=0.9, mask=1.0):
        self.albedo = paint(rgb)
        self.mask = np.full((N, N), float(mask))
        self.height = np.zeros((N, N))  # metres
        self.rough = np.full((N, N), float(rough))
        self.metal = np.zeros((N, N))
        self.ao = np.ones((N, N))
        self.metres = 4.0

    def cover(self, where, rgb, rough=None, height=None, mask=0.0, metal=None):
        """Lays a colour over the places where `where` is 1."""
        self.albedo = mix(self.albedo, paint(rgb), where)
        self.mask = self.mask * (1 - where) + mask * where
        if rough is not None:
            self.rough = self.rough * (1 - where) + rough * where
        if height is not None:
            self.height = self.height * (1 - where) + height * where
        if metal is not None:
            self.metal = self.metal * (1 - where) + metal * where

    def shade(self, amount):
        self.albedo = self.albedo * amount[..., None]

    def normal(self):
        scale = N / self.metres / 2
        dx = (np.roll(self.height, -1, 1) - np.roll(self.height, 1, 1)) * scale
        dy = (np.roll(self.height, -1, 0) - np.roll(self.height, 1, 0)) * scale
        z = 1 / np.sqrt(dx * dx + dy * dy + 1)
        return np.dstack((-dx * z * 0.5 + 0.5, dy * z * 0.5 + 0.5, z * 0.5 + 0.5))

    def cavity(self, radius=14):
        """Darkens what lies lower than its surroundings."""
        span = self.height.max() - self.height.min()
        if span < 1e-6:
            return self.ao
        big = picture((self.height - self.height.min()) / span)
        tiled = Image.new("L", (N + 128, N + 128))
        for x in (-N + 64, 64, N + 64):
            for y in (-N + 64, 64, N + 64):
                tiled.paste(big, (x, y))
        soft = np.asarray(tiled.filter(ImageFilter.GaussianBlur(radius)).crop((64, 64, 64 + N, 64 + N))) / 255.0
        drop = (soft * span + self.height.min() - self.height) / max(span, 0.02)
        return self.ao * np.clip(1 - 0.75 * np.maximum(drop, 0), 0.3, 1)


class Pen:
    """Draws the same shape into colour, tint mask, height, roughness and metal."""

    def __init__(self, surface):
        self.s = surface
        self.colour = picture(surface.albedo)
        self.maps = {k: Image.fromarray(getattr(surface, k).astype(np.float32))
                     for k in ("mask", "height", "rough", "metal")}
        self.c = ImageDraw.Draw(self.colour)
        self.d = {k: ImageDraw.Draw(v) for k, v in self.maps.items()}

    def rect(self, x0, y0, x1, y1, rgb=None, **maps):
        box = (round(x0), round(y0), round(x1) - 1, round(y1) - 1)
        if box[2] < box[0] or box[3] < box[1]:
            return
        if rgb is not None:
            self.c.rectangle(box, fill=tuple(int(v) for v in rgb))
        for key, value in maps.items():
            self.d[key].rectangle(box, fill=float(value))

    def done(self):
        self.s.albedo = np.asarray(self.colour).astype(float) / 255
        for k, v in self.maps.items():
            setattr(self.s, k, np.asarray(v).astype(float))
        return self.s


def drips(seed, amount=0.35):
    """Dirt that runs down from ledges: long upright streaks."""
    streak = noise(seed, 1.6, 2, 300, (1.0, 14.0))
    patch = noise(seed + 1, 2.4, 1, 60)
    return smooth(streak * 0.6 + patch * 0.5, 0.62, 0.95) * amount


def plaster():
    s = Surface((232, 228, 218), 0.92)
    s.metres = 5.0
    s.shade(0.9 + 0.1 * noise(1, 2.2))
    s.height = 0.0022 * noise(2, 1.2, 4) + 0.004 * noise(3, 2.6, 1, 20)
    dirt = drips(4, 0.5)
    s.albedo = mix(s.albedo, paint((112, 104, 90)), dirt)
    crack = np.abs(noise(6, 2.0, 2, 120) - 0.5)
    line = 1 - smooth(crack, 0.0, 0.006)
    line *= smooth(noise(7, 2.6, 1, 8), 0.6, 0.75)
    s.shade(1 - 0.45 * line)
    s.height -= 0.004 * line
    return s


def weathered():
    s = Surface((214, 208, 194), 0.95)
    s.metres = 6.0
    s.shade(0.82 + 0.18 * noise(11, 2.0))
    s.height = 0.003 * noise(12, 1.3, 3)
    black = smooth(noise(13, 1.7, 2, 300, (1.0, 7.0)) * 0.6 + noise(14, 2.4, 1, 30) * 0.5, 0.56, 0.85)
    s.albedo = mix(s.albedo, paint((58, 58, 50)), black * 0.5)
    moss = smooth(noise(15, 2.1, 1, 90), 0.66, 0.9)
    s.albedo = mix(s.albedo, paint((78, 90, 56)), moss * 0.3)
    fall = smooth(noise(16, 2.3, 2, 200), 0.80, 0.835)
    s.cover(fall, (140, 118, 98), 1.0, None, 0.15)
    s.height -= 0.012 * fall
    s.mask = np.clip(s.mask - black * 0.35, 0, 1)
    return s


def brick():
    s = Surface((150, 142, 128), 0.96, 0.0)
    s.metres = 3.0
    rows, per = 40, 12
    rng = np.random.default_rng(21)
    y, x = np.mgrid[0:N, 0:N]
    row = y * rows // N
    shift = (row % 2) * 0.5
    fx = x * per / N + shift
    column = np.floor(fx).astype(int) % per
    u, v = fx - np.floor(fx), y * rows / N - row
    edge = np.minimum(np.minimum(u, 1 - u) * (3.0 / per), np.minimum(v, 1 - v) * (3.0 / rows))
    wobble = 0.004 * noise(22, 1.4, 10)
    face = smooth(edge, 0.003 + wobble, 0.009 + wobble)
    tone = rng.random((rows, per))[row, column]
    base = mix(paint((158, 78, 54)), paint((190, 110, 76)), tone)
    s.albedo = mix(s.albedo, base * (0.85 + 0.2 * noise(23, 1.5))[..., None], face)
    s.height = face * (0.010 + 0.003 * tone) + 0.002 * noise(24, 1.2, 8)
    s.albedo = mix(s.albedo, paint((96, 88, 76)), drips(25, 0.4))
    return s


def concrete():
    s = Surface((164, 160, 152), 0.88, 0.35)
    s.metres = 4.0
    s.shade(0.82 + 0.2 * noise(31, 2.0))
    s.height = 0.002 * noise(32, 1.2, 4)
    y, x = np.mgrid[0:N, 0:N] / N
    for lines, axis in ((4, y), (3, x)):
        gap = np.abs((axis * lines + 0.5) % 1 - 0.5) / lines * 4.0
        seam = 1 - smooth(gap, 0.004, 0.012)
        s.shade(1 - 0.25 * seam)
        s.height -= 0.004 * seam
    pores = smooth(noise(33, 0.6, 60, 500), 0.9, 1.0)
    s.shade(1 - 0.3 * pores)
    s.height -= 0.003 * pores
    s.albedo = mix(s.albedo, paint((84, 80, 70)), drips(34, 0.45))
    return s


GLASS = ((46, 58, 62), (38, 46, 50), (58, 70, 70), (30, 34, 36))


def sash(pen, rng, x0, y0, x1, y1, leaves=3, frame=(196, 198, 196), depth=-0.12):
    """An aluminium window: glass, curtains, frame."""
    pen.rect(x0, y0, x1, y1, frame, mask=0, height=depth, rough=0.45, metal=0.6)
    w = (x1 - x0) / leaves
    t = max(2, (x1 - x0) * 0.022)
    for i in range(leaves):
        a, b = x0 + i * w + t, x0 + (i + 1) * w - t
        glass = rng.choice(GLASS)
        pen.rect(a, y0 + t, b, y1 - t, glass, height=depth - 0.03, rough=0.08, metal=0)
        if rng.random() < 0.5:
            cloth = rng.choice(((150, 120, 96), (128, 140, 128), (160, 150, 136), (120, 84, 80), (104, 120, 140)))
            keep = rng.uniform(0.25, 1.0)
            side = rng.random() < 0.5
            c0 = a if side else b - (b - a) * keep
            pen.rect(c0, y0 + t, c0 + (b - a) * keep, y1 - t, [v * 0.62 for v in cloth], rough=0.25)


def bars(pen, x0, y0, x1, y1, step, rgb, across=0):
    x = x0
    while x < x1:
        pen.rect(x, y0, x + 2, y1, rgb, mask=0, height=-0.02, rough=0.6, metal=0.3)
        x += step
    for i in range(across):
        y = y0 + (y1 - y0) * i / max(across - 1, 1)
        pen.rect(x0, y - 1, x1, y + 2, rgb, mask=0, height=-0.02, rough=0.6, metal=0.3)


GRILLE = ((60, 52, 46), (36, 38, 40), (150, 150, 146), (46, 70, 56), (92, 58, 42))


def unit_ac(pen, x, y, w=52, h=36):
    pen.rect(x, y, x + w, y + h, (206, 206, 198), mask=0, height=0.25, rough=0.5)
    pen.rect(x + w * 0.1, y + h * 0.12, x + w * 0.66, y + h * 0.88, (74, 78, 80), height=0.22)
    for i in range(4):
        pen.rect(x + w * 0.1, y + h * (0.2 + i * 0.18), x + w * 0.66, y + h * (0.24 + i * 0.18), (150, 152, 150))


def flat_wall(seed, office=False):
    s = Surface((230, 226, 216), 0.92)
    s.metres = 12.8
    s.shade(0.88 + 0.12 * noise(seed, 2.2))
    s.albedo = mix(s.albedo, paint((104, 98, 84)), drips(seed + 1, 0.42))
    return s


def under(s, cell=256):
    """A soft shadow below sunshades and slab edges, for the flat walls seen from afar."""
    big = picture(np.clip((s.height + 0.5) / 1.2, 0, 1))
    moved = np.roll(np.asarray(big.filter(ImageFilter.GaussianBlur(6))).astype(float) / 255 * 1.2 - 0.5, 16, 0)
    s.shade(1 - 0.55 * np.clip(moved - s.height - 0.05, 0, 0.8))
    return s


def flat_a():
    s = flat_wall(41)
    pen, rng = Pen(s), random.Random(41)
    for r in range(4):
        pen.rect(0, r * 256, N, r * 256 + 10, (214, 208, 196), height=0.05)
        for c in range(4):
            x, y = c * 256, r * 256
            wide = c in (1, 2)
            a, b = (x + 48, x + 208) if wide else (x + 72, x + 184)
            sash(pen, rng, a, y + 80, b, y + 188, 3 if wide else 2)
            bars(pen, a, y + 80, b, y + 188, 12, rng.choice(GRILLE), 5)
            pen.rect(a - 12, y + 62, b + 12, y + 72, (206, 200, 188), mask=0.8, height=0.45)
            if rng.random() < 0.3:
                unit_ac(pen, x + 100, y + 200)
    return under(pen.done())


def flat_b():
    s = flat_wall(51)
    pen, rng = Pen(s), random.Random(51)
    for r in range(4):
        for c in range(4):
            x, y = c * 256, r * 256
            if c in (0, 3):
                pen.rect(x + 14, y + 26, x + 242, y + 246, (54, 52, 48), mask=0, height=-0.4, rough=0.9)
                pen.rect(x + 90, y + 60, x + 160, y + 246, (84, 62, 46), height=-0.4)
                for k in range(rng.randrange(0, 5)):
                    a = x + 30 + rng.random() * 160
                    pen.rect(a, y + 70, a + 26, y + 70 + rng.randrange(40, 80),
                             rng.choice(((140, 76, 70), (206, 200, 186), (84, 100, 128), (180, 152, 104), (98, 120, 100))),
                             height=-0.2)
                bars(pen, x + 14, y + 26, x + 242, y + 190, 13, rng.choice(GRILLE), 4)
                pen.rect(x + 8, y + 190, x + 248, y + 252, (222, 216, 204), mask=1, height=0.35, rough=0.9)
                pen.rect(x + 2, y + 252, x + 254, y + 256, (180, 174, 162), mask=0.8, height=0.4)
                pen.rect(x + 2, y, x + 254, y + 14, (190, 184, 172), mask=0.8, height=0.4)
            else:
                sash(pen, rng, x + 60, y + 78, x + 196, y + 190, 2)
                bars(pen, x + 60, y + 78, x + 196, y + 190, 12, rng.choice(GRILLE), 5)
                pen.rect(x + 48, y + 60, x + 208, y + 70, (206, 200, 188), mask=0.8, height=0.45)
    return under(pen.done())


def flat_c():
    s = flat_wall(61)
    pen, rng = Pen(s), random.Random(61)
    for r in range(4):
        for c in range(4):
            x, y = c * 256, r * 256
            if c == 2:
                sash(pen, rng, x + 100, y + 60, x + 156, y + 104, 1)
                pen.rect(x + 200, y, x + 209, y + 256, (126, 120, 112), mask=0, height=0.1)
                pen.rect(x + 216, y, x + 222, y + 256, (150, 146, 138), mask=0, height=0.08)
                continue
            wood = rng.choice(((74, 96, 82), (104, 78, 56), (70, 84, 104), (120, 112, 98)))
            sash(pen, rng, x + 80, y + 78, x + 176, y + 192, 2, wood)
            bars(pen, x + 80, y + 78, x + 176, y + 192, 14, (52, 48, 44), 3)
            pen.rect(x + 66, y + 60, x + 190, y + 70, (200, 194, 180), mask=0.8, height=0.4)
    return under(pen.done())


def flat_shop():
    s = flat_wall(71)
    pen, rng = Pen(s), random.Random(71)
    for r in range(4):
        y = r * 256
        tint = rng.choice(((40, 66, 78), (52, 58, 62), (44, 74, 66)))
        for c in range(4):
            x = c * 256
            pen.rect(x + 8, y + 44, x + 248, y + 206, (170, 172, 170), mask=0, height=-0.05, rough=0.4, metal=0.6)
            for i in range(3):
                for j in range(2):
                    shift = rng.uniform(0.75, 1.25)
                    pen.rect(x + 13 + i * 78, y + 50 + j * 78, x + 86 + i * 78, y + 123 + j * 78,
                             [v * shift for v in tint], height=-0.08, rough=0.08, metal=0)
        pen.rect(0, y + 214, N, y + 240, (205, 200, 190), height=0.12)
    return under(pen.done())


def flat_office():
    s = flat_wall(81)
    pen, rng = Pen(s), random.Random(81)
    for r in range(4):
        y = r * 256
        sash(pen, rng, 0, y + 70, N, y + 206, 16, (150, 150, 146), -0.35)
        for c in range(8):
            pen.rect(c * 128, y, c * 128 + 18, y + 256, (214, 210, 202), mask=1, height=0.4, rough=0.9, metal=0)
        pen.rect(0, y + 50, N, y + 68, (214, 210, 202), mask=1, height=0.45, rough=0.9, metal=0)
        pen.rect(0, y + 206, N, y + 218, (200, 196, 188), mask=1, height=0.4, rough=0.9, metal=0)
    return under(pen.done())


def roof():
    s = Surface((168, 162, 150), 0.95, 0.35)
    s.metres = 10.0
    s.shade(0.7 + 0.3 * noise(91, 2.0))
    stain = smooth(noise(92, 2.3, 1, 60), 0.5, 0.75)
    s.albedo = mix(s.albedo, paint((74, 72, 62)), stain * 0.65)
    moss = smooth(noise(93, 2.0, 2, 100), 0.72, 0.95)
    s.albedo = mix(s.albedo, paint((80, 92, 60)), moss * 0.5)
    s.height = 0.02 * noise(92, 2.3, 1, 60) + 0.003 * noise(94, 1.2, 6)
    return s


def asphalt():
    s = Surface((92, 90, 88), 0.93, 0.6)
    s.metres = 5.0
    grain = noise(101, 0.3, 80, 512)
    s.shade(0.72 + 0.45 * grain)
    patch = noise(102, 2.4, 1, 40)
    s.shade(0.86 + 0.24 * patch)
    dust = smooth(noise(103, 2.2, 1, 80), 0.45, 0.9)
    s.albedo = mix(s.albedo, paint((142, 128, 106)), dust * 0.4)
    s.height = 0.006 * grain + 0.02 * noise(104, 2.8, 1, 16)
    crack = 1 - smooth(np.abs(noise(105, 1.9, 2, 160) - 0.5), 0, 0.008)
    crack *= smooth(noise(106, 2.4, 1, 12), 0.55, 0.7)
    s.shade(1 - 0.5 * crack)
    s.height -= 0.008 * crack
    return s


def dirt():
    s = Surface((146, 134, 114), 0.97, 0.8)
    s.metres = 8.0
    s.shade(0.72 + 0.34 * noise(111, 1.7))
    grey = smooth(noise(112, 2.2, 1, 80), 0.4, 0.7)
    s.albedo = mix(s.albedo, paint((136, 130, 120)), grey * 0.6)
    s.height = 0.03 * noise(113, 2.0, 1, 200)
    bits = smooth(noise(114, 0.8, 30, 300), 0.88, 0.98)
    s.albedo = mix(s.albedo, paint((186, 176, 160)), bits * 0.6)
    s.height += 0.01 * bits
    return s


def grass():
    s = Surface((98, 110, 62), 0.95, 0.8)
    s.metres = 6.0
    blades = noise(121, 0.7, 30, 500, (2.6, 0.8))
    s.shade(0.55 + 0.7 * blades)
    dry = smooth(noise(122, 2.2, 1, 60), 0.45, 0.85)
    s.albedo = mix(s.albedo, paint((150, 140, 84)) * (0.6 + 0.6 * blades)[..., None], dry * 0.6)
    bare = smooth(noise(123, 2.4, 1, 60), 0.8, 0.95)
    s.albedo = mix(s.albedo, paint((140, 120, 92)), bare * 0.7)
    s.height = 0.05 * blades * (1 - bare) + 0.03 * noise(124, 2.4, 1, 30)
    return s


def paver():
    s = Surface((156, 148, 138), 0.9, 0.4)
    s.metres = 2.4
    rng = np.random.default_rng(131)
    y, x = np.mgrid[0:N, 0:N]
    count = 12
    row = y * count // N
    fx = x * (count / 2) / N + (row % 2) * 0.5
    col = np.floor(fx).astype(int) % (count // 2)
    u, v = fx - np.floor(fx), y * count / N - row
    edge = np.minimum(np.minimum(u, 1 - u) * 0.4, np.minimum(v, 1 - v) * 0.2)
    face = smooth(edge, 0.002, 0.010)
    tone = rng.random((count, count // 2))[row, col]
    base = mix(paint((166, 104, 82)), paint((166, 160, 150)), (tone > 0.35).astype(float))
    s.albedo = mix(paint((92, 84, 74)), base * (0.8 + 0.25 * noise(132, 1.6))[..., None], face)
    s.height = face * 0.012 + 0.003 * tone + 0.002 * noise(133, 1.2, 6)
    s.albedo = mix(s.albedo, paint((112, 100, 84)), smooth(noise(134, 2.2, 1, 60), 0.4, 0.9) * 0.55)
    return s


def tin():
    s = Surface((156, 160, 160), 0.55, 0.7)
    s.metres = 3.0
    x = np.mgrid[0:N, 0:N][1] / N
    s.height = 0.018 * (0.5 + 0.5 * np.sin(x * 2 * math.pi * 32))
    s.metal[:] = 0.55
    rust = smooth(noise(141, 1.9, 1, 200, (1.0, 2.5)), 0.5, 0.75)
    s.cover(rust * 0.85, (122, 74, 46), 0.95, None, 0.1, 0.0)
    s.shade(0.8 + 0.2 * noise(142, 1.6))
    y = np.mgrid[0:N, 0:N][0] / N
    lap = 1 - smooth(np.abs((y * 2) % 1 - 0.5) / 2 * 3, 0.0, 0.03)
    s.shade(1 - 0.4 * lap)
    return s


def shutter():
    s = Surface((176, 178, 176), 0.6, 0.8)
    s.metres = 3.2
    y, x = np.mgrid[0:N, 0:N] / N
    v = (y * 34) % 1
    s.height = 0.016 * np.sin(v * math.pi)
    s.shade(0.75 + 0.3 * np.sin(v * math.pi))
    s.metal[:] = 0.35
    rust = smooth(noise(151, 1.9, 2, 300) + y * 0.35, 0.95, 1.2)
    s.cover(rust, (120, 80, 54), 0.95, None, 0.1, 0.0)
    s.albedo = mix(s.albedo, paint((110, 98, 80)), smooth(y, 0.7, 1.0) * 0.45)
    pen = Pen(s)
    for a in (0, N - 26):
        pen.rect(a, 0, a + 26, N, (120, 122, 122), mask=0.3, height=0.03)
    pen.rect(0, N - 34, N, N, (110, 110, 108), mask=0.3, height=0.03)
    return pen.done()


def goods():
    """The inside of open shops, four to a sheet."""
    s = Surface((60, 54, 46), 0.8, 0.0)
    s.metres = 6.4
    pen, rng = Pen(s), random.Random(161)
    bright = ((196, 54, 44), (226, 178, 48), (48, 110, 168), (62, 140, 82), (232, 228, 216), (214, 120, 48),
              (150, 64, 120), (90, 176, 190), (236, 200, 170))
    for q in range(4):
        x0, y0 = (q % 2) * 512, (q // 2) * 512
        wall = ((198, 190, 172), (176, 190, 184), (206, 196, 160), (190, 178, 178))[q]
        pen.rect(x0, y0, x0 + 512, y0 + 512, [v * 0.6 for v in wall])
        for lamp in range(3):
            pen.rect(x0 + 60 + lamp * 150, y0 + 24, x0 + 150 + lamp * 150, y0 + 32, (255, 252, 236))
        if q == 2:  # cloth
            for i in range(26):
                a = x0 + 10 + i * 19
                pen.rect(a, y0 + 80, a + 17, y0 + 330 + rng.randrange(60), [v * 0.8 for v in rng.choice(bright)],
                         height=0.03 * (i % 2))
        else:
            for shelf in range(6):
                y = y0 + 70 + shelf * 52
                x = x0 + 8
                while x < x0 + 496:
                    w = rng.randrange(9, 30)
                    h = rng.randrange(18, 42)
                    pen.rect(x, y + 46 - h, x + w, y + 46, [v * rng.uniform(0.5, 0.95) for v in rng.choice(bright)],
                             height=0.05)
                    x += w + rng.randrange(0, 4)
                pen.rect(x0, y + 46, x0 + 512, y + 52, (128, 100, 70), height=0.08)
        pen.rect(x0 + 20, y0 + 396, x0 + 492, y0 + 512, ((104, 70, 46), (180, 186, 188), (120, 90, 64), (90, 110, 120))[q],
                 height=0.2, rough=0.35)
        pen.rect(x0 + 16, y0 + 388, x0 + 496, y0 + 400, (196, 186, 170), height=0.22)
    return pen.done()


def panes():
    """Window leaves, four to a sheet: sliding aluminium, wooden, dark tinted, office blinds."""
    s = Surface((40, 46, 50), 0.1, 0.0)
    s.metres = 3.0
    pen, rng = Pen(s), random.Random(171)

    def frame(x0, y0, x1, y1, t, rgb, metal):
        for box in ((x0, y0, x1, y0 + t), (x0, y1 - t, x1, y1), (x0, y0, x0 + t, y1), (x1 - t, y0, x1, y1)):
            pen.rect(*box, rgb, height=0.02, rough=0.45, metal=metal)

    for i in range(3):  # sliding, curtains behind
        x = i * 171
        pen.rect(x, 0, x + 171, 512, (44, 54, 56), rough=0.06)
        if i != 1:
            for k in range(12):
                f = 0.45 + 0.2 * math.sin(k * 2.1)
                pen.rect(x + k * 12, 0, x + k * 12 + 12, 512, [v * f for v in ((190, 160, 120), 0, (150, 170, 160))[i]], rough=0.12)
        frame(x, 0, x + 171, 512, 11, (190, 194, 194), 0.7)
    for i in range(4):  # wooden shutters
        x = 512 + i * 128
        pen.rect(x, 0, x + 128, 512, (96, 74, 54), rough=0.75, mask=0.7)
        for k in range(22):
            pen.rect(x + 16, 24 + k * 21, x + 112, 36 + k * 21, (70, 52, 38), rough=0.8, height=-0.008, mask=0.7)
        frame(x, 0, x + 128, 512, 13, (110, 86, 62), 0.0)
    for i in range(2):  # tinted, partly open
        x = i * 256
        pen.rect(x, 512, x + 256, N, ((28, 34, 40), (16, 18, 18))[i], rough=0.05)
        frame(x, 512, x + 256, N, 10, (70, 62, 54), 0.5)
    for i in range(2):  # office
        x = 512 + i * 256
        pen.rect(x, 512, x + 256, N, (52, 68, 76), rough=0.05)
        for k in range(14):
            pen.rect(x, 512 + k * 16, x + 256, 521 + k * 16, (128, 130, 126), rough=0.15)
        frame(x, 512, x + 256, N, 12, (150, 152, 152), 0.7)
        frame(x, 760, x + 256, N, 10, (150, 152, 152), 0.7)
    return pen.done()


def tiles():
    s = Surface((214, 206, 194), 0.35, 1.0)
    s.metres = 2.4
    rng = np.random.default_rng(181)
    y, x = np.mgrid[0:N, 0:N]
    u, v = (x * 16 / N) % 1, (y * 16 / N) % 1
    face = smooth(np.minimum(np.minimum(u, 1 - u), np.minimum(v, 1 - v)), 0.02, 0.06)
    tone = rng.random((16, 16))[y * 16 // N, x * 16 // N]
    s.shade(0.55 + 0.45 * face * (0.84 + 0.16 * tone))
    s.height = 0.004 * face
    s.rough = 0.8 - 0.5 * face
    s.albedo = mix(s.albedo, paint((110, 104, 92)), drips(182, 0.3))
    return s


def metal():
    s = Surface((200, 202, 200), 0.5, 1.0)
    s.metres = 2.0
    s.metal[:] = 0.3
    s.shade(0.85 + 0.15 * noise(191, 1.6))
    rust = smooth(noise(192, 1.8, 2, 300), 0.74, 0.9)
    s.cover(rust, (118, 74, 48), 0.95, None, 0.1, 0.0)
    s.height = 0.002 * rust
    return s


def water():
    s = Surface((70, 80, 76), 0.08, 0.6)
    s.metres = 10.0
    s.height = 0.05 * noise(201, 1.9, 3, 200, (1.0, 1.8))
    weed = smooth(noise(202, 2.6, 1, 60), 0.86, 0.9)
    s.cover(weed * 0.9, (86, 116, 52), 0.9, None, 0.2)
    return s


def gate():
    s = Surface((170, 172, 170), 0.55, 1.0)
    s.metres = 3.2
    s.metal[:] = 0.3
    pen = Pen(s)
    for i in range(2):
        x = i * 512
        for j in range(3):
            pen.rect(x + 40, 60 + j * 320, x + 472, 330 + j * 320, (140, 142, 140), height=-0.03)
            pen.rect(x + 70, 90 + j * 320, x + 442, 300 + j * 320, (160, 162, 160), height=-0.01)
        pen.rect(x + 500, 0, x + 512, N, (80, 82, 82), height=-0.05)
    s = pen.done()
    rust = smooth(noise(211, 1.8, 2, 300), 0.72, 0.9)
    s.cover(rust, (118, 74, 48), 0.95, None, 0.1, 0.0)
    return s


def bark():
    s = Surface((112, 96, 78), 0.97, 0.3)
    s.metres = 1.5
    ridge = noise(221, 1.3, 4, 300, (0.8, 4.0))
    s.shade(0.5 + 0.7 * ridge)
    s.height = 0.03 * ridge
    s.albedo = mix(s.albedo, paint((136, 142, 118)), smooth(noise(222, 2, 2, 90), 0.7, 0.9) * 0.5)
    return s


def seats():
    s = Surface((130, 126, 120), 0.8, 0.0)
    s.metres = 10.0
    pen, rng = Pen(s), random.Random(231)
    for r in range(12):
        y = r * N / 12
        for c in range(20):
            x = c * N / 20
            pen.rect(x + 5, y + 18, x + 46, y + 70, (236, 236, 236), mask=1, height=0.3, rough=0.4)
            pen.rect(x + 5, y + 56, x + 46, y + 70, (150, 150, 150), mask=1, height=0.1)
    return pen.done()


# --- Cut-out sheet --------------------------------------------------------------------

def blank():
    return Image.new("RGBA", (N, N), (0, 0, 0, 0))


def leaf(draw, x, y, length, width, angle, rgb):
    c, s = math.cos(angle), math.sin(angle)
    side = []
    for t, w in ((0, 0), (0.25, 0.85), (0.5, 1), (0.75, 0.7), (1, 0), (0.75, -0.7), (0.5, -1), (0.25, -0.85)):
        a, b = t * length, w * width / 2
        side.append((x + a * c - b * s, y + a * s + b * c))
    draw.polygon(side, fill=rgb + (255,))
    dark = tuple(int(v * 0.8) for v in rgb)
    draw.polygon(side[4:] + side[:1], fill=dark + (255,))


def green(rng, base, spread=0.3):
    f = rng.uniform(1 - spread, 1 + spread)
    return tuple(max(0, min(255, int(v * f + rng.randrange(-8, 9)))) for v in base)


def cluster(seed, count, size, base, radius=0.47):
    im, rng = blank(), random.Random(seed)
    draw = ImageDraw.Draw(im)
    for i in range(count):
        angle = rng.random() * 2 * math.pi
        far = radius * N * math.sqrt(rng.random())
        lump = 0.72 + 0.28 * math.sin(angle * 5 + seed) * math.sin(angle * 3 + 1)
        x, y = N / 2 + math.cos(angle) * far * lump, N / 2 + math.sin(angle) * far * lump
        long = size * rng.uniform(0.7, 1.2)
        out = angle + rng.uniform(-1.1, 1.1)
        depth = 0.6 + 0.5 * i / count
        leaf(draw, x, y, long, long * 0.42, out, green(rng, [v * depth for v in base]))
    return im


def feather(seed, count, base):
    """Many small twigs with rows of tiny leaflets, as on a rain tree or krishnachura."""
    im, rng = blank(), random.Random(seed)
    draw = ImageDraw.Draw(im)
    for i in range(count):
        angle = rng.random() * 2 * math.pi
        far = 0.4 * N * math.sqrt(rng.random())
        x, y = N / 2 + math.cos(angle) * far, N / 2 + math.sin(angle) * far
        way = angle + rng.uniform(-0.9, 0.9)
        rgb = green(rng, [v * (0.6 + 0.5 * i / count) for v in base])
        long = rng.uniform(70, 120)
        for k in range(12):
            a, b = x + math.cos(way) * long * k / 12, y + math.sin(way) * long * k / 12
            for side in (-1, 1):
                leaf(draw, a, b, 26 * (1.1 - k / 16), 9, way + side * 1.1, rgb)
    return im


def frond():
    """Two palm fronds, each lying along the sheet, stem on the left."""
    im, rng = blank(), random.Random(303)
    draw = ImageDraw.Draw(im)
    for row in range(2):
        y = 256 + row * 512
        for k in range(110):
            t = k / 110
            x = 20 + t * 960
            long = 235 * math.sin(math.pi * (0.12 + 0.85 * t)) ** 0.7
            for side in (-1, 1):
                rgb = green(rng, (92, 118, 52) if row == 0 else (120, 122, 60), 0.2)
                leaf(draw, x, y, long, 15, side * rng.uniform(0.75, 1.0), rgb)
        draw.line((0, y, 990, y), fill=(140, 134, 84, 255), width=12)
    return im


def grilles():
    """Four window grilles."""
    im = blank()
    draw = ImageDraw.Draw(im)
    pale, dark = (200, 200, 196, 255), (168, 168, 164, 255)
    for q in range(4):
        x0, y0 = (q % 2) * 512, (q // 2) * 512
        for k in range(5):
            y = y0 + 6 + k * 125
            draw.rectangle((x0, y - 3, x0 + 511, y + 3), fill=dark)
        for x in (0, 503):
            draw.rectangle((x0 + x, y0, x0 + x + 8, y0 + 511), fill=pale)
        if q == 0:
            for k in range(1, 14):
                draw.rectangle((x0 + k * 37, y0, x0 + k * 37 + 4, y0 + 511), fill=pale)
        elif q == 1:
            for k in range(1, 7):
                draw.rectangle((x0 + k * 73, y0, x0 + k * 73 + 4, y0 + 511), fill=pale)
            for i in range(7):
                for j in range(4):
                    a, b = x0 + i * 73 + 40, y0 + j * 125 + 69
                    draw.ellipse((a - 29, b - 29, a + 29, b + 29), outline=pale, width=5)
        elif q == 2:
            for i in range(8):
                for j in range(8):
                    a, b = x0 + i * 64, y0 + j * 64
                    draw.line((a, b + 32, a + 32, b, a + 64, b + 32, a + 32, b + 64, a, b + 32), fill=pale, width=5)
        else:
            for k in range(1, 9):
                draw.rectangle((x0 + k * 57, y0, x0 + k * 57 + 4, y0 + 511), fill=pale)
            for j in range(4):
                for i in range(4):
                    a, b = x0 + 64 + i * 128, y0 + 69 + j * 125
                    draw.arc((a - 50, b - 50, a + 50, b + 50), 200, 520, fill=pale, width=8)
    return im


def oddments():
    """Washing line, lattice mast, fence, rebar."""
    im, rng = blank(), random.Random(305)
    draw = ImageDraw.Draw(im)
    draw.line((0, 60, 256, 82, 511, 60), fill=(90, 90, 86, 255), width=4)
    x = 18
    while x < 470:
        w, h = rng.randrange(36, 92), rng.randrange(130, 330)
        y = 60 + 22 * (1 - ((x + w / 2) / 256 - 1) ** 2)
        rgb = rng.choice(((150, 66, 60), (222, 218, 208), (74, 92, 128), (196, 158, 96), (92, 122, 98), (190, 140, 150),
                          (108, 84, 110), (222, 208, 184), (56, 60, 74), (216, 216, 214)))
        draw.polygon(((x, y), (x + w, y), (x + w - 5, y + h), (x + 4, y + h - 9)), fill=rgb + (255,))
        for k in range(3):
            a = x + w * (k + 1) / 4
            draw.line((a, y + 6, a - 2, y + h - 12), fill=tuple(int(v * 0.82) for v in rgb) + (255,), width=5)
        x += w + rng.randrange(6, 24)
    steel = (196, 196, 194, 255)
    for x in (520, 1006):
        draw.rectangle((x, 0, x + 14, 511), fill=steel)
    for k in range(4):
        y = k * 128
        draw.rectangle((520, y, 1020, y + 8), fill=steel)
        draw.line((526, y, 1012, y + 128), fill=steel, width=9)
        draw.line((1012, y, 526, y + 128), fill=steel, width=9)
    for k in range(20):
        x = 6 + k * 26
        draw.rectangle((x, 540, x + 8, 1023), fill=(186, 186, 184, 255))
        draw.polygon(((x - 3, 542), (x + 4, 516), (x + 11, 542)), fill=(186, 186, 184, 255))
    for y in (600, 960):
        draw.rectangle((0, y, 511, y + 12), fill=(176, 176, 174, 255))
    for k in range(9):
        x = 540 + k * 54
        lean = rng.randrange(-22, 23)
        draw.line((x, 1023, x + lean * 0.3, 760, x + lean, 520 + rng.randrange(0, 120)), fill=(122, 78, 56, 255), width=10)
    draw.line((530, 880, 1000, 870), fill=(110, 70, 50, 255), width=7)
    return im


def tuft():
    im, rng = blank(), random.Random(306)
    draw = ImageDraw.Draw(im)
    for i in range(420):
        x = N / 2 + rng.gauss(0, 170)
        lean = (x - N / 2) / 700 + rng.uniform(-0.3, 0.3)
        long = rng.uniform(300, 900) * (1 - abs(x - N / 2) / 900)
        leaf(draw, x, N, long, 26, -math.pi / 2 + lean, green(rng, (112, 128, 62), 0.35))
    return im


def box_blur(a, radius):
    for axis in (0, 1):
        total = np.cumsum(np.pad(a, [(radius + 1, radius) if i == axis else (0, 0) for i in (0, 1)], "edge"), axis)
        span = 2 * radius + 1
        a = (np.take(total, range(span, total.shape[axis]), axis)
             - np.take(total, range(total.shape[axis] - span), axis)) / span
    return a


def fill_colour(im):
    """Spreads the colour outwards under the transparent part, so that edges stay clean."""
    a = np.asarray(im).astype(float)
    alpha = a[..., 3:] / 255
    colour = a[..., :3] * alpha
    weight = alpha.copy()
    out = a[..., :3].copy()
    known = alpha[..., 0] > 0.5
    average = colour.sum((0, 1)) / max(weight.sum(), 1)
    for radius in (4, 16, 60):
        parts = [box_blur(ch, radius) for ch in np.moveaxis(np.dstack((colour, weight)), 2, 0)]
        w = parts[3]
        got = (~known) & (w > 0.003)
        for i in range(3):
            out[..., i][got] = parts[i][got] / w[got]
        known |= got
    out[~known] = average
    return Image.fromarray(np.dstack((out, a[..., 3])).clip(0, 255).astype(np.uint8), "RGBA")


# --- Signs ----------------------------------------------------------------------------

# All names are invented.
SIGNS = [
    ("শিউলি ফার্মেসি", "SHIULI PHARMACY"), ("কাশফুল বিরিয়ানি হাউস", "KASHPHOOL BIRIYANI HOUSE"),
    ("নতুন দিন জেনারেল স্টোর", ""), ("জোনাকি ইলেকট্রনিক্স", "JONAKI ELECTRONICS"),
    ("দোয়েল মোবাইল সেন্টার", "Doyel Mobile Centre"), ("বর্ণমালা লাইব্রেরি", "ফটোকপি • কম্পোজ • স্টেশনারি"),
    ("ধানসিঁড়ি হোটেল ও রেস্তোরাঁ", ""), ("নকশি ফ্যাশন", "NOKSHI FASHION"),
    ("শাপলা ডেন্টাল কেয়ার", "SHAPLA DENTAL CARE"), ("অরুণোদয় কোচিং সেন্টার", "৬ষ্ঠ - দ্বাদশ শ্রেণি"),
    ("সবুজ ছায়া ফার্নিচার", "SOBUJ CHHAYA FURNITURE"), ("টিপটপ লন্ড্রি", "TIPTOP LAUNDRY"),
    ("রংধনু হার্ডওয়্যার", "রং • স্যানিটারি • টাইলস"), ("মিষ্টিমুখ বেকারি", "MISHTIMUKH BAKERY"),
    ("আলোছায়া অপটিক্স", "ALOCHHAYA OPTICS"), ("ময়ূরপঙ্খী বস্ত্রালয়", ""),
    ("মেঘদূত কম্পিউটার", "MEGHDOOT COMPUTERS"), ("তালপাতা টি স্টল", ""),
    ("হাসিখুশি স্টুডিও", "HASHIKHUSHI STUDIO"), ("বৃষ্টি স্যানিটারি", "BRISHTI SANITARY"),
    ("রূপকথা টেইলার্স", "ROOPKOTHA TAILORS"), ("পালকি ট্রাভেলস", "PALKI TRAVELS"),
    ("কুয়াশা কফি হাউস", "KUASHA COFFEE HOUSE"), ("লাল সবুজ স্পোর্টস", "LAL SHOBUJ SPORTS"),
    ("জলতরঙ্গ মিউজিক", "JOLTORONGO MUSIC"), ("মাটির ঘর হস্তশিল্প", ""),
    ("সোনালি আঁশ জুট হাউস", ""), ("পাখির বাসা কিন্ডারগার্টেন", "PAKHIR BASHA KINDERGARTEN"),
    ("চাকা সাইকেল স্টোর", "CHAKA CYCLE STORE"), ("ঢেউ অ্যাকোয়া ফিল্টার", "DHEU AQUA FILTER"),
    ("দখিনা এয়ারকন", "DOKHINA AIRCON SERVICE"), ("ভোরের আলো ডায়াগনস্টিক", "BHORER ALO DIAGNOSTIC"),
    ("টক ঝাল মিষ্টি", "TOK JHAL MISHTI"), ("সাত রং প্রিন্টার্স", "SHAT RONG PRINTERS"),
    ("ঘুড়ি টয় শপ", "GHURI TOY SHOP"), ("মুড়িমুড়কি স্টোর", ""),
    ("পুকুরপাড় মাছ ও মাংস", ""), ("নোঙর কমিউনিটি সেন্টার", "NONGOR COMMUNITY CENTRE"),
    ("তারাবাতি লাইট হাউস", "TARABATI LIGHT HOUSE"), ("ডাকপিয়ন কুরিয়ার", "DAKPION COURIER"),
    ("ইচ্ছেডানা জিম", "ICHCHHEDANA GYM"), ("কলমিলতা কাঁচা বাজার", ""),
    ("রিমঝিম জুয়েলার্স", "RIMJHIM JEWELLERS"), ("অপরাজিতা বিউটি পার্লার", "APARAJITA BEAUTY PARLOUR"),
    ("বটতলা রেস্তোরাঁ", "BOTTOLA RESTAURANT"), ("ছায়াপথ ইন্টারনেট", "CHHAYAPATH INTERNET"),
    ("নবান্ন সুপার শপ", "NOBANNO SUPER SHOP"), ("চিলেকোঠা মেস", "রুম ভাড়া হবে"),
]
VERTICAL = [
    ("অরুণোদয়\nকোচিং", "ADMISSION\nGOING ON"), ("চক্ষু\nচিকিৎসা", "EYE CARE"), ("কাচ্চি\nবিরিয়ানি", "স্পেশাল\n৩য় তলা"),
    ("শরীর\nচর্চা", "GYM\n5TH FLOOR"), ("ভিসা\nপরামর্শ", "PALKI\nTRAVELS"), ("ডেন্টাল", "SHAPLA\n2nd Floor"),
    ("শোরুম", "FURNITURE"), ("কম্পিউটার\nপ্রশিক্ষণ", "TRAINING"),
]
BOARDS = [
    ("টু-লেট", "TO-LET", "ফ্যামিলি বাসা, ৩ বেড"), ("ফ্ল্যাট বিক্রি", "FLATS FOR SALE", "রেডি ফ্ল্যাট • লিফট • গ্যারেজ"),
    ("ঠান্ডা ঠান্ডা\nলেবুর শরবত", "LEBU LEBU", "এক চুমুকে সতেজ"), ("বর্ষা ছাতা", "BORSHA UMBRELLA", "ঝড়ে ভাঙে না"),
    ("পাহাড়ি চা", "PAHARI CHA", "সকালের প্রথম চুমুক"), ("নকশি শাড়ি উৎসব", "NOKSHI FASHION", "৩০% ছাড়"),
    ("দোয়েল মোবাইল", "NEW STOCK", "সহজ কিস্তিতে"), ("চাকা সাইকেল", "CHAKA CYCLES", "যানজটে আর নয়"),
]
GROUNDS = [((190, 24, 32), (255, 240, 60), (255, 255, 255)), ((0, 92, 58), (255, 255, 255), (255, 224, 70)),
           ((18, 52, 128), (255, 255, 255), (255, 214, 50)), ((250, 206, 20), (180, 14, 24), (20, 40, 110)),
           ((246, 244, 236), (190, 20, 30), (20, 70, 40)), ((24, 24, 28), (255, 206, 60), (255, 255, 255)),
           ((236, 112, 24), (255, 255, 255), (60, 20, 10)), ((110, 20, 80), (255, 236, 200), (255, 220, 90)),
           ((0, 120, 150), (255, 255, 255), (255, 240, 120)), ((238, 236, 226), (20, 50, 130), (190, 30, 30))]


class Type:
    def __init__(self, folder):
        self.folder = Path(folder)
        self.bangla = ["NotoSansBengali*", "BalooDa2*", "Galada*", "Atma*", "Mina*", "TiroBangla*", "NotoSerifBengali*"]
        self.latin = ["Anton*", "Oswald*", "ArchivoBlack*", "Lobster*", "AlfaSlabOne*"]

    def font(self, text, pick, size):
        names = self.latin if text.isascii() else self.bangla
        path = sorted(self.folder.glob(names[pick % len(names)]))[0]
        font = ImageFont.truetype(str(path), size, layout_engine=ImageFont.Layout.RAQM)
        try:
            font.set_variation_by_axes([700] if len(font.get_variation_axes()) == 1 else
                                       [100, 700] if b"idth" in font.get_variation_axes()[0]["name"] else [700, 100])
        except OSError:
            pass
        return font

    def write(self, draw, box, text, pick, rgb, edge=None):
        """The largest text that fits the box, centred."""
        x0, y0, x1, y1 = box
        size = int((y1 - y0) * 1.1)
        while size > 8:
            font = self.font(text, pick, size)
            a, b, c, d = draw.multiline_textbbox((0, 0), text, font=font, spacing=size * 0.08, align="center")
            if c - a <= x1 - x0 and d - b <= y1 - y0:
                break
            size = int(size * 0.93)
        at = ((x0 + x1 - a - c) / 2, (y0 + y1 - b - d) / 2)
        draw.multiline_text(at, text, font=font, fill=rgb, spacing=size * 0.08, align="center",
                            stroke_width=max(1, size // 16) if edge else 0, stroke_fill=edge)


def signs(folder):
    """2048 x 2048. Shop boards 512 x 128 in the first 12 rows, then uprights and billboards."""
    im = Image.new("RGB", (2048, 2048), (120, 118, 112))
    draw, rng, kind = ImageDraw.Draw(im), random.Random(400), Type(folder)
    for i, (top, low) in enumerate(SIGNS):
        x, y = (i % 4) * 512, (i // 4) * 128
        ground, ink, other = GROUNDS[(i * 7 + i // 10) % len(GROUNDS)]
        draw.rectangle((x, y, x + 511, y + 127), fill=ground)
        if i % 3 == 0:
            draw.rectangle((x, y + 88, x + 511, y + 127), fill=tuple(int(v * 0.6) for v in ground))
            if sum(ground) > 560:
                other = (255, 255, 255)
        draw.rectangle((x + 3, y + 3, x + 508, y + 124), outline=other, width=3)
        if low:
            kind.write(draw, (x + 16, y + 6, x + 496, y + 84), top, i, ink)
            kind.write(draw, (x + 40, y + 92, x + 472, y + 119), low, i + 1, other)
        else:
            kind.write(draw, (x + 16, y + 12, x + 496, y + 114), top, i, ink)
    for i, (top, low) in enumerate(VERTICAL):
        x, y = i * 128, 1536
        ground, ink, other = GROUNDS[(i * 3 + 2) % len(GROUNDS)]
        draw.rectangle((x, y, x + 127, y + 511), fill=ground)
        draw.rectangle((x + 3, y + 3, x + 124, y + 508), outline=other, width=3)
        kind.write(draw, (x + 8, y + 20, x + 120, y + 250), top, i, ink)
        kind.write(draw, (x + 10, y + 290, x + 118, y + 480), low, i, other)
    for i, (top, low, small) in enumerate(BOARDS):
        x, y = 1024 + (i % 4) * 256, 1536 + (i // 4) * 256
        ground, ink, other = GROUNDS[(i * 3 + 1) % len(GROUNDS)]
        for k in range(256):
            f = 0.75 + 0.35 * k / 256
            draw.line((x, y + k, x + 255, y + k), fill=tuple(min(255, int(v * f)) for v in ground))
        draw.ellipse((x + 150, y + 120, x + 330, y + 300), fill=other) if i % 2 else \
            draw.polygon(((x, y + 256), (x + 256, y + 150), (x + 256, y + 256)), fill=other)
        im.paste(im.crop((x, y, x + 256, y + 256)), (x, y))
        kind.write(draw, (x + 14, y + 20, x + 242, y + 120), top, i, ink)
        kind.write(draw, (x + 14, y + 132, x + 242, y + 176), low, i, (255, 255, 255), (30, 30, 30))
        kind.write(draw, (x + 14, y + 196, x + 242, y + 236), small, i, (30, 30, 34), (250, 250, 250))
    # Sun-bleached and dusty.
    a = np.asarray(im).astype(float) / 255
    big = np.tile(noise(401, 2.0), (2, 2))
    streak = np.tile(drips(402, 0.3), (2, 2))
    a = a * 0.86 + 0.07
    a = a * (0.86 + 0.14 * big)[..., None]
    a = a + (np.array((120, 110, 92)) / 255 - a) * streak[..., None]
    return picture(a)


def main():
    if len(sys.argv) != 2:
        raise SystemExit(__doc__)
    size = (COLUMNS * N, ROWS * N)
    albedo = Image.new("RGBA", size)
    normal = Image.new("RGB", size)
    orm = Image.new("RGBA", (COLUMNS * ORM_N, ROWS * ORM_N))
    for i, name in enumerate(NAMES):
        s = globals()[name]()
        at = ((i % COLUMNS) * N, (i // COLUMNS) * N)
        ao = s.cavity()
        albedo.paste(picture(np.dstack((s.albedo, s.mask))), at)
        normal.paste(picture(s.normal()), at)
        lo, hi = s.height.min(), s.height.max()
        height = (s.height - lo) / max(hi - lo, 1e-6)
        packed = picture(np.dstack((ao, s.rough, s.metal, np.maximum(height, 0.004))))
        orm.paste(packed.resize((ORM_N, ORM_N), Image.Resampling.BOX), (at[0] // 2, at[1] // 2))
        print(name, flush=True)
    keep = {"method": 6, "exact": True}
    albedo.save(OUT / "city_albedo.webp", quality=86, alpha_quality=80, **keep)
    normal.save(OUT / "city_normal.webp", quality=88, **keep)
    orm.save(OUT / "city_orm.webp", quality=86, alpha_quality=80, **keep)

    cut = Image.new("RGBA", (3 * N, 2 * N))
    layers = [cluster(301, 520, 120, (98, 128, 52)), feather(302, 420, (92, 122, 50)), frond(),
              grilles(), oddments(), tuft()]
    for i, im in enumerate(layers):
        cut.paste(fill_colour(im), ((i % 3) * N, (i // 3) * N))
    cut.save(OUT / "city_cutout.webp", quality=88, alpha_quality=90, **keep)
    signs(sys.argv[1]).save(OUT / "city_signs.webp", quality=90, method=6)


if __name__ == "__main__":
    main()
