#!/usr/bin/env python3
"""Draw every sign word, name and symbol into one mask, and the posters into another picture.

Usage: python3 tools/route/make_signs.py

Writes track/textures/signs.webp (white on black), track/textures/posters.webp and
track/sign_cells.gd, which tells the game where each item is. Needs Pillow with Raqm,
because Bangla letters must be joined.
"""
import json
import math
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[2]
FONT = str(ROOT / "track" / "fonts" / "HindSiliguri-SemiBold.ttf")
SIZE = 2048
GAP = 10


def font(px):
    return ImageFont.truetype(FONT, px, layout_engine=ImageFont.Layout.RAQM)


def words(text, px):
    f = font(px)
    # The same box height for every word, so that words on one board share a baseline.
    width = math.ceil(f.getlength(text)) + 4
    top, height = int(px * 0.10), int(px * 1.36)
    im = Image.new("L", (width, height), 0)
    ImageDraw.Draw(im).text((2, height * 0.72), text, 255, font=f, anchor="ls")
    return im


def drawn(w, h, paint, scale=4):
    im = Image.new("L", (w * scale, h * scale), 0)
    paint(ImageDraw.Draw(im), scale)
    return im.resize((w, h), Image.LANCZOS)


def arrow(d, s):
    d.polygon([(64 * s, 8 * s), (112 * s, 60 * s), (80 * s, 60 * s), (80 * s, 120 * s), (48 * s, 120 * s),
               (48 * s, 60 * s), (16 * s, 60 * s)], 255)


def lift(d, s):
    d.rounded_rectangle([12 * s, 8 * s, 116 * s, 120 * s], 8 * s, 255)
    d.rounded_rectangle([22 * s, 44 * s, 106 * s, 112 * s], 4 * s, 0)
    d.polygon([(40 * s, 36 * s), (52 * s, 18 * s), (64 * s, 36 * s)], 0)
    d.polygon([(68 * s, 18 * s), (92 * s, 18 * s), (80 * s, 36 * s)], 0)
    for x in (44, 64, 84):
        d.ellipse([(x - 7) * s, 54 * s, (x + 7) * s, 68 * s], 255)
        d.rounded_rectangle([(x - 8) * s, 71 * s, (x + 8) * s, 106 * s], 5 * s, 255)


def stairs(d, s):
    for i in range(5):
        d.rectangle([(14 + i * 20) * s, (98 - i * 20) * s, 116 * s, (118 - i * 20) * s], 255)


def no_entry(d, s):
    d.ellipse([6 * s, 6 * s, 122 * s, 122 * s], 255)
    d.rectangle([26 * s, 52 * s, 102 * s, 76 * s], 0)


def emblem_arc(d, s):
    """Our own mark: a half ring over a train front. This is the ring."""
    d.pieslice([8 * s, 8 * s, 248 * s, 248 * s], 180, 360, 255)
    d.pieslice([34 * s, 34 * s, 222 * s, 222 * s], 180, 360, 0)


def emblem_train(d, s):
    d.polygon([(20 * s, 122 * s), (62 * s, 70 * s), (150 * s, 58 * s), (214 * s, 58 * s), (214 * s, 122 * s)], 255)
    d.polygon([(66 * s, 96 * s), (84 * s, 78 * s), (124 * s, 72 * s), (124 * s, 96 * s)], 0)
    for x in (136, 160, 184):
        d.rectangle([x * s, 72 * s, (x + 16) * s, 94 * s], 0)
    d.rectangle([40 * s, 106 * s, 214 * s, 111 * s], 0)


def clock(d, s):
    c = 128
    for i in range(60):
        a = i * math.pi / 30
        big = i % 5 == 0
        r0, w = (100 if big else 110), (5 if big else 2)
        d.line([(c + math.sin(a) * r0) * s, (c - math.cos(a) * r0) * s, (c + math.sin(a) * 120) * s,
                (c - math.cos(a) * 120) * s], 255, w * s)
    f = ImageFont.truetype(FONT, 30 * s)
    for i in range(1, 13):
        a = i * math.pi / 6
        d.text(((c + math.sin(a) * 80) * s, (c - math.cos(a) * 80) * s), str(i), 255, font=f, anchor="mm")


def line_map(stations):
    """The nine stations on one line, Bangla names above it and English ones below."""
    w, h, s = 2028, 420, 2
    im = Image.new("L", (w * s, h * s), 0)
    d = ImageDraw.Draw(im)
    y, x0, x1 = 210 * s, 90 * s, 1810 * s
    d.rectangle([x0, y - 7 * s, x1, y + 7 * s], 255)
    for i, item in enumerate(stations):
        x = x0 + (x1 - x0) * i / (len(stations) - 1)
        d.ellipse([x - 20 * s, y - 20 * s, x + 20 * s, y + 20 * s], 255)
        d.ellipse([x - 11 * s, y - 11 * s, x + 11 * s, y + 11 * s], 0)
        for text, px, above in ((item["name_bn"], 46, True), (item["name_en"], 38, False)):
            f = ImageFont.truetype(FONT, px * s, layout_engine=ImageFont.Layout.RAQM)
            label = Image.new("L", (int(f.getlength(text)) + 8 * s, int(px * 1.5 * s)), 0)
            ImageDraw.Draw(label).text((4 * s, px * 1.1 * s), text, 255, font=f, anchor="ls")
            turned = label.rotate(28 if above else -28, expand=True, resample=Image.BICUBIC)
            im.paste(255, (int(x - 14 * s), int(y - 20 * s - turned.height) if above else int(y + 18 * s)), turned)
    return im.resize((w, h), Image.LANCZOS)


def make_signs():
    stations = json.loads((ROOT / "data" / "route.json").read_text())["stations"]
    items = {}
    for st in stations:
        items["bn%d" % st["id"]] = words(st["name_bn"], 118)
        items["en%d" % st["id"]] = words(st["name_en"], 104)
    for key, text, px in [
            ("way_out", "Way out", 80), ("lift", "Lift", 80), ("platform_1", "Platform 1", 80),
            ("platform_2", "Platform 2", 80), ("destination", "Destination", 56), ("time", "Time", 56),
            ("min_4", "4 min", 80), ("min_7", "7 min", 80), ("stop", "STOP", 110), ("kmh80", "80", 130),
            ("kmh100", "100", 130), ("gate_a", "A", 90), ("gate_b", "B", 90), ("gate_c", "C", 90),
            ("gate_d", "D", 90), ("no_entry_text", "Staff only beyond this point", 60),
            ("mind", "Mind the gap", 70), ("welcome", "Welcome to Dhaka Metro", 70), ("line6", "MRT Line 6", 90),
            ("stand", "Stand behind the yellow line", 60), ("fire", "Fire", 60)]:
        items[key] = words(text, px)
    for key, paint, w, h in [("arrow", arrow, 128, 128), ("lift_icon", lift, 128, 128),
                             ("stairs_icon", stairs, 128, 128), ("no_entry", no_entry, 128, 128),
                             ("emblem_arc", emblem_arc, 256, 130), ("emblem_train", emblem_train, 256, 130),
                             ("clock", clock, 256, 256)]:
        items[key] = drawn(w, h, paint)
    items["line_map"] = line_map(stations)
    items["solid"] = Image.new("L", (32, 32), 255)
    # Added later. They come last, so that everything before them keeps its place.
    late = {"kmh25": words("25", 130), "min": words("min", 80), "due": words("Due", 80)}
    late.update({"digit_%d" % i: words(str(i), 80) for i in range(10)})

    sheet = Image.new("L", (SIZE, SIZE), 0)
    cells, x, y, shelf = {}, GAP, GAP, 0
    for key, im in sorted(items.items(), key=lambda kv: -kv[1].height) + list(late.items()):
        if x + im.width + GAP > SIZE:
            x, y, shelf = GAP, y + shelf + GAP, 0
        assert y + im.height + GAP <= SIZE, "sign sheet is full"
        sheet.paste(im, (x, y))
        cells[key] = [x, y, im.width, im.height]
        x, shelf = x + im.width + GAP, max(shelf, im.height)
    print("signs use", y + shelf, "of", SIZE, "rows")
    sheet.save(ROOT / "track" / "textures" / "signs.webp", quality=90, method=5)
    lines = ["class_name SignCells", "extends RefCounted", "## Made by tools/route/make_signs.py. Do not edit.", "",
             "const SHEET := %.1f" % SIZE, "const CELLS := {"]
    lines += ['\t"%s": Rect2(%d, %d, %d, %d),' % (k, *cells[k]) for k in sorted(cells)]
    (ROOT / "track" / "sign_cells.gd").write_text("\n".join(lines + ["}", ""]))


# --- Posters: four landscape notices of 1024 x 512, two by two ---

def make_posters():
    W, H = 1024, 512
    sheet = Image.new("RGB", (W * 2, H * 2))

    def poster(at, back, paint):
        s = 2
        im = Image.new("RGB", (W * s, H * s), back)
        paint(ImageDraw.Draw(im), s)
        sheet.paste(im.resize((W, H), Image.LANCZOS), at)

    def text(d, s, x, y, words_, px, color, anchor="ls"):
        d.text((x * s, y * s), words_, color, font=ImageFont.truetype(FONT, px * s), anchor=anchor)

    def queue(d, s):
        text(d, s, 60, 130, "Let people off first", 84, "#ffffff")
        text(d, s, 60, 200, "Then step in from both sides of the door", 40, "#cfe6dc")
        for x in (90, 170, 250, 700, 780, 860):
            d.ellipse([x * s, 280 * s, (x + 44) * s, 324 * s], "#f2c230")
            d.rounded_rectangle([(x - 8) * s, 332 * s, (x + 52) * s, 452 * s], 22 * s, "#f2c230")
        for x in (430, 520):
            d.ellipse([x * s, 280 * s, (x + 44) * s, 324 * s], "#ffffff")
            d.rounded_rectangle([(x - 8) * s, 332 * s, (x + 52) * s, 452 * s], 22 * s, "#ffffff")

    def card(d, s):
        text(d, s, 60, 140, "Tap in. Tap out.", 96, "#123a2d")
        text(d, s, 60, 206, "Keep your card ready at the gate", 42, "#365a4d")
        d.rounded_rectangle([560 * s, 240 * s, 960 * s, 480 * s], 26 * s, "#006747")
        d.rectangle([560 * s, 290 * s, 960 * s, 330 * s], "#d6342c")
        text(d, s, 596, 440, "METRO CARD", 54, "#ffffff")
        for i in range(4):
            r = 40 + i * 34
            d.arc([(420 - r) * s, (360 - r) * s, (420 + r) * s, (360 + r) * s], -45, 45, "#006747", 12 * s)

    def city(d, s):
        d.rectangle([0, 330 * s, W * s, H * s], "#0b4a5e")
        for i, h in enumerate([120, 190, 90, 230, 150, 260, 110, 180, 140, 210, 100, 170]):
            x = 20 + i * 84
            d.rectangle([x * s, (330 - h) * s, (x + 66) * s, 330 * s], "#e9a13b" if i % 3 else "#c9582f")
            for r in range(int(h // 34)):
                d.rectangle([(x + 12) * s, (330 - h + 12 + r * 34) * s, (x + 54) * s, (330 - h + 24 + r * 34) * s], "#fbe3ae")
        text(d, s, 60, 420, "Uttara to Agargaon", 76, "#ffffff")
        text(d, s, 60, 476, "Nine stations above the traffic", 40, "#bfe0e8")

    def clean(d, s):
        d.rectangle([0, 0, 360 * s, H * s], "#e8edea")
        d.rounded_rectangle([110 * s, 170 * s, 250 * s, 420 * s], 16 * s, "#006747")
        d.rectangle([90 * s, 140 * s, 270 * s, 166 * s], "#006747")
        for x in (145, 180, 215):
            d.rectangle([(x - 5) * s, 200 * s, (x + 5) * s, 390 * s], "#e8edea")
        text(d, s, 410, 200, "Keep the", 92, "#ffffff")
        text(d, s, 410, 300, "station clean", 92, "#ffffff")
        text(d, s, 410, 400, "No food or drink on the platform", 38, "#ffd9d4")

    poster((0, 0), "#0a5c43", queue)
    poster((W, 0), "#f0ece0", card)
    poster((0, H), "#f6d9a0", city)
    poster((W, H), "#b5322a", clean)
    sheet.save(ROOT / "track" / "textures" / "posters.webp", quality=88, method=5)


make_signs()
make_posters()
