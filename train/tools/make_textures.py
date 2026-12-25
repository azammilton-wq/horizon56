#!/usr/bin/env python3
"""Draws every texture of the train except the livery in train/brand/.

    python3 train/tools/make_textures.py        (needs numpy and Pillow with raqm)

Nothing here comes from a photograph. The tiled maps wrap at the edges.
"""
import json
import os
import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT = os.path.join(ROOT, "train", "textures")
FONT = os.path.join(ROOT, "track", "fonts", "HindSiliguri-SemiBold.ttf")
rng = np.random.default_rng(6)


def noise(n, sx, sy):
    """Wrapping smooth noise, sx and sy are the blur in pixels. Mean 0, deviation 1."""
    f = np.fft.fft2(rng.standard_normal((n, n)))
    fx = np.fft.fftfreq(n)[None, :]
    fy = np.fft.fftfreq(n)[:, None]
    g = np.exp(-2 * (np.pi ** 2) * ((fx * sx) ** 2 + (fy * sy) ** 2))
    a = np.real(np.fft.ifft2(f * g))
    return (a - a.mean()) / a.std()


def save(name, a):
    Image.fromarray(np.clip(a, 0, 255).astype(np.uint8)).save(os.path.join(OUT, name), optimize=True)


def normal(name, h, strength):
    dx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * strength
    dy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * strength
    n = np.dstack([-dx, dy, np.ones_like(h)])
    n /= np.linalg.norm(n, axis=2, keepdims=True)
    save(name, n * 127.5 + 127.5)


def orm(name, rough, ao=None):
    """Red: occlusion, green: roughness, blue: 1, for metallic set by the material."""
    ao = np.ones_like(rough) if ao is None else ao
    save(name, np.dstack([ao, rough, np.ones_like(rough)]) * 255)


# Stainless steel, brushed along the car, with faint handling marks.
N = 512
grain = 0.8 * noise(N, 60, 0.5) + 0.35 * noise(N, 14, 0.4)
blotch = noise(N, 40, 40)
normal("steel_normal.png", grain, 0.055)
orm("steel_orm.png", np.clip(0.40 + 0.030 * grain + 0.035 * blotch, 0.2, 0.7))

# Fine cast or powder-coated surface: underframe, desk, roof.
cast = noise(N, 1.6, 1.6) + 0.5 * noise(N, 5, 5)
normal("coat_normal.png", cast, 0.10)
orm("coat_orm.png", np.clip(0.62 + 0.05 * cast + 0.05 * blotch, 0.3, 0.95))

# Moulded plastic: a shallow orange peel.
normal("plastic_normal.png", noise(N, 7, 7), 0.10)

# Woven cloth for the driver's seat and the sun blind.
y, x = np.mgrid[0:N, 0:N] / N * 64
over = (np.floor(x) + np.floor(y)) % 2
warp = np.sin(np.pi * (x % 1)) * over + np.sin(np.pi * (y % 1)) * (1 - over)
normal("fabric_normal.png", warp + 0.12 * noise(N, 1, 1), 1.0)

# Speckled vinyl floor in violet grey.
base = np.array([147, 141, 160.0])
a = np.ones((N, N, 3)) * base + noise(N, 50, 50)[..., None] * 3.0
for level, amount in ((22, 2.1), (-20, 2.0)):
    a[(noise(N, 1.3, 1.3) > amount)] += level
save("floor_albedo.png", a)
normal("floor_normal.png", noise(N, 2.5, 2.5), 0.05)

# Beam shape of the headlights: a bright flat-topped core, rings and lens ribs.
M = 256
v, u = (np.mgrid[0:M, 0:M] + 0.5) / M * 2 - 1
r = np.hypot(u, v * 1.25)
core = np.exp(-((u / 0.34) ** 2 + ((v - 0.05) / 0.22) ** 2))
spill = 0.42 * np.clip(1 - r, 0, 1) ** 1.3
ribs = 1 + 0.07 * np.sin(u * 46) + 0.05 * np.sin(r * 40)
beam = np.clip((core + spill) * ribs, 0, 1) * np.clip((1 - r) * 9, 0, 1)
save("headlight_beam.png", np.dstack([beam, beam * 0.985, beam * 0.95]) * 255)

# A soft round glow for lamps and sparks.
g = np.clip(1 - np.hypot(u, v), 0, 1) ** 2.4
save("glow.png", np.dstack([g * 0 + 255, g * 0 + 255, g * 0 + 255, g * 255]))


# --- Signs and displays, one 2048 x 1024 sheet ---

sheet = Image.new("RGB", (2048, 1024), (16, 17, 19))
draw = ImageDraw.Draw(sheet)
GREEN, RED, WHITE, INK = (0, 104, 71), (200, 24, 28), (240, 242, 240), (28, 32, 34)


def font(size):
    return ImageFont.truetype(FONT, size, layout_engine=ImageFont.Layout.RAQM)


def text(xy, s, size, fill, anchor="mm", d=None):
    (d or draw).text(xy, s, font=font(size), fill=fill, anchor=anchor)


def led(box, lines, color, pitch=4):
    """Text shown as round dots, like an LED matrix."""
    x0, y0, w, h = box
    cols, rows = w // pitch, h // pitch
    small = Image.new("L", (cols * 4, rows * 4), 0)
    d = ImageDraw.Draw(small)
    for s, cy, size in lines:
        d.text((cols * 2, cy * rows * 4), s, font=font(int(size * rows * 4)), fill=255, anchor="mm")
    on = np.asarray(small.resize((cols, rows), Image.BOX)) / 255.0
    yy, xx = np.mgrid[0:rows * pitch, 0:cols * pitch]
    dot = np.clip(1.35 - np.hypot(xx % pitch - pitch / 2 + 0.5, yy % pitch - pitch / 2 + 0.5) / (pitch / 2), 0, 1)
    v = np.kron(np.clip(on * 1.6, 0, 1), np.ones((pitch, pitch))) * dot
    a = np.array([9, 9, 10.0]) + dot[..., None] * 5 + v[..., None] * np.array(color, float)
    sheet.paste(Image.fromarray(np.clip(a, 0, 255).astype(np.uint8)), (x0, y0))


stations = json.load(open(os.path.join(ROOT, "data", "route.json"), encoding="utf-8"))["stations"]
last = stations[-1]
led((0, 0, 768, 256), [(last["name_bn"], 0.38, 0.44), (last["name_en"], 0.79, 0.30)], (255, 140, 20))
first = stations[0]  # the other way, found by TrainView.show_destination()
led((1152, 736, 768, 256), [(first["name_bn"], 0.38, 0.40), (first["name_en"], 0.79, 0.30)], (255, 140, 20))

# Cab screens: train information, signalling and camera pictures.
def screen(x0, title):
    draw.rectangle((x0, 0, x0 + 383, 255), fill=(10, 20, 28))
    draw.rectangle((x0, 0, x0 + 383, 30), fill=(24, 58, 74))
    text((x0 + 12, 16), title, 22, (190, 220, 225), "lm")

screen(768, "TIS")
for i in range(6):
    cx = 790 + i * 58
    draw.rectangle((cx, 78, cx + 50, 116), outline=(120, 200, 170), width=3)
    text((cx + 25, 98), str(i + 1), 24, (190, 230, 215))
    for k in range(4):
        draw.rectangle((cx + 5 + k * 11, 122, cx + 12 + k * 11, 130), fill=(60, 180, 110))
for i, (name, part) in enumerate((("LINE", .82), ("AIR", .7), ("BATT", .9))):
    text((800, 162 + i * 28), name, 20, (150, 180, 190), "lm")
    draw.rectangle((880, 154 + i * 28, 1120, 170 + i * 28), outline=(70, 100, 110))
    draw.rectangle((880, 154 + i * 28, 880 + int(240 * part), 170 + i * 28), fill=(70, 160, 190))
screen(1152, "SIGNAL")
draw.arc((1190, 52, 1370, 232), 135, 45, fill=(150, 170, 175), width=6)
draw.arc((1190, 52, 1370, 232), 135, 300, fill=(60, 190, 110), width=6)
draw.rectangle((1430, 60, 1450, 230), fill=(40, 60, 66))
draw.rectangle((1430, 130, 1450, 230), fill=(60, 190, 110))
screen(1536, "CCTV")
for i in range(4):
    cx, cy = 1546 + (i % 2) * 186, 38 + (i // 2) * 108
    draw.rectangle((cx, cy, cx + 178, cy + 102), fill=(52, 58, 60))
    draw.polygon([(cx, cy + 102), (cx + 80, cy + 34), (cx + 110, cy + 34), (cx + 60, cy + 102)], fill=(104, 108, 106))
    draw.polygon([(cx + 110, cy + 34), (cx + 178, cy + 6), (cx + 178, cy + 102), (cx + 66, cy + 102)], fill=(128, 134, 136))


def line_map(box, bg, ink, name_size):
    x0, y0, w, h = box
    draw.rectangle((x0, y0, x0 + w - 1, y0 + h - 1), fill=bg)
    left, right = x0 + w * 0.075, x0 + w * 0.925
    ly = y0 + h * 0.52
    draw.rectangle((left, ly - h * 0.035, right, ly + h * 0.035), fill=GREEN)
    for i, s in enumerate(stations):
        cx = left + (right - left) * i / (len(stations) - 1)
        rr = h * 0.055
        draw.ellipse((cx - rr, ly - rr, cx + rr, ly + rr), fill=WHITE, outline=INK, width=max(2, int(h * .015)))
        up = i % 2 == 0
        text((cx, ly - h * (0.33 if up else -0.21)), s["name_bn"], int(name_size * 1.12), ink)
        text((cx, ly - h * (0.17 if up else -0.36)), s["name_en"], name_size, ink)


# Door header: a line map screen, a second screen and a red notice.
draw.rectangle((0, 256, 1023, 511), fill=(214, 214, 208))
line_map((24, 280, 600, 208), (18, 34, 40), (225, 236, 232), 14)
draw.rectangle((652, 280, 852, 487), fill=(16, 60, 48))
text((752, 340), "মেট্রোরেল", 40, WHITE)
text((752, 392), "Dhaka", 34, WHITE)
text((752, 440), "MRT Line 6", 28, (190, 225, 205))
draw.rectangle((880, 280, 1000, 487), fill=RED)
for i in range(5):
    draw.rectangle((894, 294 + i * 38, 986, 324 + i * 38), fill=(244, 236, 230))
    draw.rectangle((900, 300 + i * 38, 922, 318 + i * 38), fill=RED)
    for k in range(2):
        draw.rectangle((930, 303 + i * 38 + k * 8, 980 - k * 14, 306 + i * 38 + k * 8), fill=INK)

# Air grille.
for i in range(16):
    yy = 256 + i * 16
    draw.rectangle((1024, yy, 1535, yy + 15), fill=(60, 62, 62))
    draw.rectangle((1024, yy + 6, 1535, yy + 15), fill=(10, 10, 11))

# Small signs: no smoking pair, emergency exit, priority seats, handle notice.
def round_sign(cx, cy, r):
    draw.ellipse((cx - r, cy - r, cx + r, cy + r), outline=RED, width=int(r * .2), fill=WHITE)
    draw.rectangle((cx - r * .5, cy - r * .1, cx + r * .42, cy + r * .1), fill=INK)
    draw.line((cx - r * .62, cy - r * .62, cx + r * .62, cy + r * .62), fill=RED, width=int(r * .2))

draw.rectangle((1536, 256, 1663, 511), fill=WHITE, outline=RED, width=5)
round_sign(1600, 316, 42)
round_sign(1600, 420, 42)
text((1600, 482), "No smoking", 20, RED)
draw.rectangle((1664, 256, 1919, 383), fill=(0, 120, 74))
text((1826, 300), "জরুরি নির্গমন", 30, WHITE)
text((1826, 346), "Emergency exit", 23, WHITE)
draw.polygon([(1676, 320), (1706, 290), (1706, 308), (1736, 308), (1736, 332), (1706, 332), (1706, 350)], fill=WHITE)
draw.rectangle((1664, 384, 1919, 511), fill=GREEN)
text((1792, 424), "সংরক্ষিত আসন", 34, WHITE)
text((1792, 474), "Priority seats", 30, WHITE)
draw.rectangle((1920, 256, 2047, 511), fill=(206, 26, 26))
for i in range(4):
    draw.rectangle((1936, 272 + i * 58, 2031, 318 + i * 58), fill=WHITE)
    draw.rectangle((1946, 280 + i * 58, 1976, 310 + i * 58), fill=(206, 26, 26))

line_map((0, 512, 1536, 192), (246, 247, 244), INK, 27)

# Desk legends, engraved white on black.
draw.rectangle((0, 704, 1023, 1023), fill=(27, 28, 31))
for i, name in enumerate(("HORN", "WIPER", "READING LIGHT", "HEAD LIGHT", "HOLDING BRAKE", "DIRECTION")):
    text((190 + (i % 3) * 320, 800 + (i // 3) * 150), name, 26, (222, 224, 220))
sheet.save(os.path.join(OUT, "signs.png"), optimize=True)
