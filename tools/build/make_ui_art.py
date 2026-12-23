#!/usr/bin/env python3
"""Draws the driver's desk controls for ui/art.

Each control is a small solid described by distance functions, lit and drawn by
ray marching. Nothing is traced or copied from a photograph. Needs numpy and
Pillow. Usage: tools/build/make_ui_art.py [output folder]

Lengths are screen units of the 1280 x 720 layout. The pictures have 1.5 pixels
for each unit, which is one to one on a phone 1080 pixels high.
"""
import json
import math
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

SCALE = 1.5
SS = 2
TILT = 27.0
KEY = np.array([-0.42, 0.50, 0.76])
KEY /= np.linalg.norm(KEY)

# name: base colour, metalness, gloss power, gloss strength
MATS = {
	"rubber": ((0.055, 0.058, 0.060), 0, 20, 0.05),
	"bakelite": ((0.045, 0.047, 0.050), 0, 90, 0.34),
	"chrome": ((0.80, 0.82, 0.83), 1, 90, 0.7),
	"steel": ((0.52, 0.54, 0.54), 0.75, 34, 0.45),
	"slot": ((0.006, 0.006, 0.007), 0, 10, 0.0),
	"red": ((0.62, 0.018, 0.022), 0, 120, 0.50),
	"yellow": ((0.98, 0.60, 0.010), 0, 160, 0.16),
	"green": ((0.004, 0.215, 0.105), 0, 160, 0.20),
	"white": ((0.74, 0.75, 0.71), 0, 160, 0.14),
	"dial": ((0.86, 0.87, 0.84), 0, 20, 0.03),
	"lens_off": ((0.030, 0.085, 0.055), 0, 90, 0.5),
	"lens_on": ((0.10, 0.80, 0.36), 0, 90, 0.4),
}
GLOW = {"lens_on": 0.62}


def length(*parts):
	return np.sqrt(sum(p * p for p in parts))


def cylinder(p, r, z0, z1, edge=1.5, x=0.0, y=0.0):
	dx = length(p[0] - x, p[1] - y) - (r - edge)
	dz = np.abs(p[2] - (z0 + z1) / 2) - ((z1 - z0) / 2 - edge)
	return np.minimum(np.maximum(dx, dz), 0) + length(np.maximum(dx, 0), np.maximum(dz, 0)) - edge


def box(p, w, h, z0, z1, corner=6.0, edge=1.5):
	"""Upright block with rounded corners in plan and a rounded edge."""
	qx = np.abs(p[0]) - (w / 2 - corner)
	qy = np.abs(p[1]) - (h / 2 - corner)
	plan = length(np.maximum(qx, 0), np.maximum(qy, 0)) + np.minimum(np.maximum(qx, qy), 0) - (corner - edge)
	dz = np.abs(p[2] - (z0 + z1) / 2) - ((z1 - z0) / 2 - edge)
	return np.minimum(np.maximum(plan, dz), 0) + length(np.maximum(plan, 0), np.maximum(dz, 0)) - edge


def dome(p, r, z0, z1):
	"""Flat ball: a disc with a curved top."""
	k = (z1 - z0) / r
	return np.maximum((length(p[0], p[1], (p[2] - z0) / k) - r) * min(k, 1.0) * 0.8, z0 - p[2])


def capsule(p, x0, x1, z, r):
	return length(p[0] - np.clip(p[0], x0, x1), p[1], p[2] - z) - r


def ring(p, outer, inner, z0, z1, edge=1.5):
	return np.maximum(cylinder(p, outer, z0, z1, edge), inner - length(p[0], p[1]))


# --- The controls. Each returns a list of (material, distance). ---

def go(down):
	z = 0 if down else 15
	def f(p):
		cap = cylinder(p, 62, -20, 14 + z, 5)
		# A shallow hollow for the thumb, almost as wide as the cap.
		dish = length(p[0], p[1], p[2] - (14 + z + 296)) - 300.0
		return [("chrome", ring(p, 74, 64.5, 0, 10, 3)), ("green", np.maximum(cap, -dish)),
			("slot", cylinder(p, 65, 0, 1.2, 0.3))]
	return f


def brake(down):
	z = 0 if down else 14
	def f(p):
		tread = box(p, 156, 112, -20, 13 + z, 15, 6)
		rib = np.abs(((np.abs(p[1]) - 30) / 9.5 + 0.5) % 1.0 - 0.5) * 9.5 - 1.7
		groove = np.maximum(np.maximum(rib, 11.2 + z - p[2]), np.maximum(np.abs(p[0]) - 64, 25 - np.abs(p[1])))
		groove = np.maximum(groove, np.abs(p[1]) - 48)
		frame = np.maximum(box(p, 172, 128, 0, 9, 20, 3), -box(p, 159, 115, -9, 30, 16, 1))
		return [("steel", frame), ("yellow", np.maximum(tread, -groove)), ("slot", box(p, 160, 116, 0, 1.2, 15, 0.3))]
	return f


def horn(down):
	z = 0 if down else 11
	def f(p):
		return [("chrome", ring(p, 47, 38, 0, 8, 2.6)),
			("bakelite", np.minimum(cylinder(p, 36, -10, 5 + z, 3), dome(p, 34, 2 + z, 12 + z))),
			("slot", cylinder(p, 39, 0, 1, 0.3))]
	return f


def small(down):
	z = 0 if down else 8
	def f(p):
		return [("steel", ring(p, 30, 23.5, 0, 6, 2)), ("rubber", cylinder(p, 22, -9, 6 + z, 3)),
			("slot", cylinder(p, 24, 0, 1, 0.3))]
	return f


def door(material, down):
	z = 0 if down else 12
	def f(p):
		frame = np.maximum(box(p, 100, 84, 0, 8, 10, 2.6), -box(p, 89, 73, -9, 30, 8, 1))
		return [("chrome", frame), (material, box(p, 86, 70, -12, 8 + z, 7, 3.5)), ("slot", box(p, 90, 74, 0, 1, 8, 0.3))]
	return f


def lamp(on):
	def f(p):
		return [("chrome", ring(p, 13, 9.6, 0, 6, 1.8)), ("lens_on" if on else "lens_off", dome(p, 9.8, 0, 9))]
	return f


def screw(turn):
	def f(p):
		cut = np.abs(p[0] * math.sin(turn) + p[1] * math.cos(turn)) - 0.8
		return [("steel", np.maximum(dome(p, 5.4, 0, 2.6), -np.maximum(cut, 0.9 - p[2])))]
	return f


def mushroom(down):
	z = 0 if down else 13
	def f(p):
		head = np.maximum(length(p[0], p[1], (p[2] - (15 + z)) / 0.36) - 47, 13 + z - p[2]) * 0.36
		rim = cylinder(p, 47, 11 + z, 19 + z, 3.6)
		return [("yellow", box(p, 116, 116, 0, 4, 7, 1.4)), ("steel", cylinder(p, 30, 0, 9, 2)),
			("red", np.minimum(cylinder(p, 24, 0, 14 + z, 2), np.minimum(head, rim)))]
	return f


def handle(held):
	z = 54 if held else 57
	def f(p):
		flutes = np.abs((p[0] / 10.0 + 0.5) % 1.0 - 0.5) * 10.0 - 1.3
		groove = np.maximum(np.maximum(flutes, np.abs(p[0]) - 34), 14.4 - length(p[1], p[2] - z))
		return [("rubber", box(p, 34, 42, -30, 5, 7, 2.5)), ("steel", box(p, 24, 32, -30, z - 11, 5, 3)),
			("bakelite", np.maximum(capsule(p, -41, 41, z, 15.5), -groove)),
			("chrome", np.maximum(capsule(p, -46, 46, z, 14.6), 42.5 - np.abs(p[0])))]
	return f


def dial():
	def f(p):
		return [("steel", ring(p, 99, 87, 0, 15, 4.5)), ("dial", cylinder(p, 90, -4, 1.5, 0.4))]
	return f


# --- Lighting ---

def room(d):
	"""What bright metal reflects: a windscreen in front, a dark cab behind."""
	window = np.clip((d[1] - 0.02) * 5, 0, 1) * np.clip((d[2] - 0.12) * 7, 0, 1) * np.clip((0.86 - d[2]) * 7, 0, 1)
	bar = np.clip((np.abs(d[0] - 0.12) - 0.05) * 14, 0, 1)
	return 0.05 + 0.42 * np.clip(d[2], 0, 1) ** 2 + 0.85 * window * bar


def render(solids, w, h, lift, tilt):
	"""A picture with a soft shadow in its alpha, to lay on any surface."""
	tilt = math.radians(tilt)
	look = np.array([0.0, math.sin(tilt), -math.cos(tilt)])
	pw, ph = int(round(w * SCALE)), int(round(h * SCALE))
	xs = ((np.arange(pw * SS) + 0.5) / SS - pw / 2) / SCALE 
	ys = -((np.arange(ph * SS) + 0.5) / SS - ph / 2) / SCALE + lift
	sx, sy = np.meshgrid(xs, ys)
	n = sx.size
	view = look[:, None]
	# Screen height is measured on the panel itself, so a control keeps its plan position.
	origin = np.stack([sx.ravel(), sy.ravel() / math.cos(tilt), np.zeros(n)]) - view * 160
	def dist(p):
		return np.min(np.stack([d for _, d in solids(p)]), axis=0)
	t = np.zeros(n)
	for _ in range(100):
		t = np.minimum(t + np.minimum(dist(origin + view * t), 12) * 0.85, 160.0)
	p = origin + view * t
	hit = (dist(p) < 0.12) & (t < 159.99)
	q = np.where(hit, p, origin + view * 160)
	axes = np.eye(3) * 0.12
	normal = np.stack([dist(q + a[:, None]) - dist(q - a[:, None]) for a in axes])
	normal /= np.maximum(np.linalg.norm(normal, axis=0), 1e-6)
	normal = np.where(hit, normal, np.array([0, 0, 1.0])[:, None])
	# Soft shadow towards the key light, then how much open room each point sees.
	shade = np.ones(n)
	s = np.full(n, 1.2)
	start = q + normal * 0.3
	for _ in range(44):
		d = dist(start + KEY[:, None] * s)
		shade = np.minimum(shade, np.clip(7.0 * d / s, 0, 1))
		s += np.clip(d, 0.7, 9)
	ao = np.ones(n)
	for step, weight in ((2, 0.30), (5, 0.26), (10, 0.24), (18, 0.20)):
		ao -= 0.85 * weight * np.clip(step - np.maximum(dist(q + normal * step), 0), 0, step) / step
	parts = solids(q)
	which = np.argmin(np.stack([d for _, d in parts]), axis=0)
	table = [MATS[m] for m, _ in parts]
	base = np.array([m[0] for m in table])[which].T
	metal, power, gloss = (np.array([m[k] for m in table])[which] for k in (1, 2, 3))
	glow = np.array([GLOW.get(m, 0) for m, _ in parts])[which]
	facing = np.clip(-(normal * view).sum(0), 0, 1)
	mirror = room(view - 2 * (normal * view).sum(0) * normal) * (0.35 + 0.65 * ao)
	half = (KEY - look) / np.linalg.norm(KEY - look)
	spark = np.clip((normal * half[:, None]).sum(0), 0, 1) ** power * gloss * shade
	light = 0.72 * np.clip((normal * KEY[:, None]).sum(0), 0, 1) * shade + 0.27 * (0.5 + 0.5 * normal[2]) * ao
	fresnel = 0.05 + 0.6 * (1 - facing) ** 5
	colour = base * light * (1 - 0.85 * metal) + base * mirror * metal
	colour = colour + (fresnel * mirror * 0.32 + spark) * (1 - 0.3 * metal)
	colour = colour * (1 - glow) + base * glow * (0.8 + 0.75 * facing ** 2)
	shadow = np.clip((1 - (0.62 * shade + 0.38) * (0.25 + 0.75 * ao)) * 0.9 - 0.02, 0, 0.8)
	# The shadow ends inside the picture, so no edge shows.
	edge = np.minimum(np.minimum(sx - sx.min(), sx.max() - sx), np.minimum(sy - sy.min(), sy.max() - sy)).ravel()
	alpha = np.where(hit, 1.0, shadow * np.clip(edge / 10, 0, 1))
	colour = np.where(hit, np.clip(colour, 0, 1), 0)
	pic = np.concatenate([colour * alpha, alpha[None]]).reshape(4, ph, SS, pw, SS).mean((2, 4))
	a = pic[3]
	rgb = pic[:3] / np.maximum(a, 1e-5)
	rgb = np.where(rgb <= 0.0031308, rgb * 12.92, 1.055 * rgb ** (1 / 2.4) - 0.055)
	out = np.concatenate([rgb, a[None]]).transpose(1, 2, 0)
	return Image.fromarray((np.clip(out, 0, 1) * 255 + 0.5).astype(np.uint8), "RGBA")


# name: solid, width, height, height of the picture's middle above the control's middle
SPRITES = {
	"go_up": (go(False), 176, 176, 2), "go_down": (go(True), 176, 176, 2),
	"brake_up": (brake(False), 200, 146, 2), "brake_down": (brake(True), 200, 146, 2),
	"horn_up": (horn(False), 116, 108, 0), "horn_down": (horn(True), 116, 108, 0),
	"small_up": (small(False), 80, 72, 0), "small_down": (small(True), 80, 72, 0),
	"open_up": (door("green", False), 120, 100, 0), "open_down": (door("green", True), 120, 100, 0),
	"close_up": (door("white", False), 120, 100, 0), "close_down": (door("white", True), 120, 100, 0),
	"lamp_off": (lamp(False), 38, 36, 0), "lamp_on": (lamp(True), 38, 36, 0),
	"stop_up": (mushroom(False), 138, 130, 4), "stop_down": (mushroom(True), 138, 130, 4),
	"handle_up": (handle(False), 140, 116, 6), "handle_down": (handle(True), 140, 116, 6),
	"screw_a": (screw(0.5), 20, 18, 0), "screw_b": (screw(-0.9), 20, 18, 0),
	"dial": (dial(), 220, 220, 0),
}


def star(filled, radius=30, big=8):
	"""White star, coloured by the game when it is printed."""
	size = radius * 2 + 4
	points = [(size / 2 + math.sin(i * math.pi / 5) * r, size / 2 - math.cos(i * math.pi / 5) * r)
		for i in range(10) for r in [radius if i % 2 == 0 else radius * 0.42]]
	mask = Image.new("L", (size * big, size * big))
	draw = ImageDraw.Draw(mask)
	scaled = [(x * big, y * big) for x, y in points]
	if filled:
		draw.polygon(scaled, fill=255)
	draw.line(scaled + scaled[:2], fill=255, width=int(3.2 * big), joint="curve")
	mask = mask.resize((size, size), Image.LANCZOS)
	white = Image.new("L", mask.size, 255)
	return Image.merge("RGBA", (white, white, white, mask))


def spectrum(seed, size):
	rng = np.random.default_rng(seed)
	f = np.fft.fftfreq(size)[:, None] ** 2 + np.fft.fftfreq(size)[None, :] ** 2
	noise = np.fft.fft2(rng.standard_normal((size, size)))
	def band(low, high):
		v = np.real(np.fft.ifft2(noise * np.exp(-f / (2 * high ** 2)) * (1 - np.exp(-f / (2 * low ** 2)))))
		return v / v.std()
	return band


def enamel(size=256):
	"""Sprayed enamel: fine orange peel lit from the front. Repeats both ways."""
	band = spectrum(6, size)
	peel = band(0.10, 0.20)
	slope = np.roll(peel, 1, 0) - np.roll(peel, -1, 0) + 0.5 * (np.roll(peel, 1, 1) - np.roll(peel, -1, 1))
	value = 1 + 0.010 * slope + 0.010 * band(0.004, 0.02)
	return Image.fromarray(np.clip(value[..., None] * np.array([98, 114, 104.0]), 0, 255).astype(np.uint8), "RGB")


def ink(size=256):
	"""Uneven ink for the rubber stamp, used as a mask."""
	band = spectrum(9, size)
	a = np.clip((band(0.0005, 0.12) + 1.3 * band(0.0005, 0.012) + 2.4) / 1.1, 0.10, 1)
	return Image.fromarray((a * 255).astype(np.uint8), "L")


def pack(pictures, width=1024):
	"""Shelf packing, tallest first. One texture keeps the desk to a few draw calls."""
	places, x, y, shelf = {}, 2, 2, 0
	for name, pic in sorted(pictures.items(), key=lambda i: -i[1].height):
		if x + pic.width + 2 > width:
			x, y, shelf = 2, y + shelf + 3, 0
		places[name] = (x, y)
		x += pic.width + 3
		shelf = max(shelf, pic.height)
	assert y + shelf <= 1024, y + shelf
	sheet = Image.new("RGBA", (width, 1024))
	for name, pic in pictures.items():
		sheet.paste(pic, places[name])
	return sheet, places


def main():
	out = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).resolve().parents[2] / "ui" / "art"
	out.mkdir(parents=True, exist_ok=True)
	pictures = {n: render(s, w, h, c, 0.0 if n == "dial" else TILT) for n, (s, w, h, c) in SPRITES.items()}
	pictures["star_full"], pictures["star_empty"] = star(True), star(False)
	sheet, places = pack(pictures)
	sheet.save(out / "controls.png", optimize=True)
	# x, y, width and height in the sheet, then the lift of the picture's middle.
	table = {n: [*places[n], *pictures[n].size, SPRITES[n][3] if n in SPRITES else 0] for n in sorted(places)}
	(out / "controls.json").write_text(json.dumps(table, indent="\t") + "\n")
	enamel().save(out / "enamel.png", optimize=True)
	ink().save(out / "ink.png", optimize=True)


main()
