#!/usr/bin/env python3
"""Build data/city.bin: Dhaka along the shortened game line, from the cached map boxes.

Usage: python3 tools/city/make_city.py <map cache> [output file]

osm_map.py decides where every building goes. This program turns the result into meshes
(shells, roofs, ground, roads, signs, wires) and into lists of ready-made parts (windows,
balconies, tanks, trees), which city/city_kit.gd models. The output is deterministic.

File: "MCC1", length of the JSON header (uint32), the header, then zlib blocks. The header
says where each block lies. Only the Python standard library is needed.
"""
import array
import json
import math
import random
import struct
import sys
import zlib
from collections import Counter
from pathlib import Path

from osm_map import (ROOT, MIDDLE, STOREY_M, TRACK_SPACING, Grid, Layout, area, box_ring, closed_ring, inside,
                     middle, overlap, place_buildings, read_cache, shrink, side_gap, thin, tight_box, triangles)

OUT = ROOT / "data" / "city.bin"
CHUNK_M = 150.0
FROM_M, TO_M = -600.0, 6300.0
SEED = 20261223

LAYERS = ["plaster", "weathered", "brick", "concrete", "flat_a", "flat_b", "flat_c", "flat_shop",
          "flat_office", "roof", "asphalt", "dirt", "grass", "paver", "tin", "shutter",
          "goods", "panes", "tiles", "metal", "water", "gate", "bark", "seats"]
L = {name: i for i, name in enumerate(LAYERS)}
TILE_M = {"plaster": 5.0, "weathered": 6.0, "brick": 3.0, "concrete": 4.0, "roof": 10.0, "asphalt": 5.0,
          "dirt": 8.0, "grass": 6.0, "paver": 2.4, "tin": 3.0, "tiles": 2.4, "metal": 2.0, "water": 10.0,
          "bark": 1.5, "gate": 3.2, "shutter": 3.2, "seats": 10.0}
FACADE_M = 4 * STOREY_M

DETAIL_GAP_M = 75.0  # real windows and balconies up to this distance from the track
ROOF_GAP_M = 110.0  # roof edges and roof clutter
PARAPET_M = 0.9
BALCONY_M = 1.15

# Weathered paint, as linear-ish display colours.
PAINTS = [(232, 224, 204), (238, 232, 218), (222, 210, 184), (240, 236, 226), (214, 208, 196), (198, 194, 186),
          (226, 200, 186), (218, 184, 172), (234, 212, 202), (200, 210, 190), (186, 202, 184), (212, 218, 202),
          (198, 206, 208), (182, 196, 202), (228, 214, 172), (212, 188, 150), (190, 152, 132), (184, 180, 172)]
OFFICE_PAINTS = [(226, 222, 212), (212, 206, 196), (190, 116, 92), (204, 200, 194), (232, 228, 220), (178, 108, 86)]
TIN_PAINTS = [(200, 204, 204), (176, 180, 180), (150, 120, 100), (120, 150, 170), (150, 176, 150), (190, 190, 184)]
CLOTHES = [(200, 70, 60), (230, 224, 210), (70, 100, 160), (220, 170, 60)]

ROAD_WIDTH_M = {"trunk": 15, "primary": 14, "secondary": 12, "tertiary": 9, "unclassified": 6, "residential": 5,
                "living_street": 4, "service": 4, "trunk_link": 7, "primary_link": 7, "secondary_link": 6,
                "tertiary_link": 6, "pedestrian": 5, "track": 3.5}


def jitter(rng, rgb, spread=10):
    k = rng.uniform(0.9, 1.04)
    return tuple(max(0, min(255, int(v * k + rng.uniform(-spread, spread) * 0.5))) for v in rgb)


class Chunk:
    """Everything within one stretch of the line on one side of it."""

    def __init__(self, index, side, line):
        self.index, self.side = index, side
        self.from_m = FROM_M + index * CHUNK_M
        x, z, _ = line.frame(self.from_m + CHUNK_M / 2)
        self.origin = (round(x), round(z))
        self.surfaces = {}
        self.parts = {}

    def surface(self, name):
        return self.surfaces.setdefault(name, Surface(self.origin))

    def part(self, kind, at, right, normal, size, rgb, cut, variant=0.0, glow=0.0):
        """A ready-made part: `at` its foot, `right` and `normal` its axes, `size` its scale."""
        ox, oz = self.origin
        cx, cz, radius = cut
        self.parts.setdefault(kind, []).extend((
            right[0] * size[0], 0.0, normal[0] * size[2], at[0] - ox,
            0.0, size[1], 0.0, at[1],
            right[1] * size[0], 0.0, normal[1] * size[2], at[2] - oz,
            rgb[0] / 255, rgb[1] / 255, rgb[2] / 255, glow,
            round(cx - ox, 2), round(cz - oz, 2), radius, variant))


class Surface:
    """Four-sided faces with everything the shader needs."""

    def __init__(self, origin):
        self.origin = origin
        self.points = array.array("f")
        self.normals = array.array("f")
        self.uvs = array.array("f")
        self.cuts = array.array("H")
        self.paints = bytearray()
        self.quads = 0

    def quad(self, corners, normal, uvs, rgb, layer, cut=(0.0, 0.0, 0.0), extra=0.0):
        """Corners go clockwise as seen from the front."""
        ox, oz = self.origin
        for x, y, z in corners:
            self.points.extend((round((x - ox) * 64) / 64, round(y * 64) / 64, round((z - oz) * 64) / 64))
            self.normals.extend(normal)
        for u, v in uvs:
            self.uvs.extend((round(u * 512) / 512, round(v * 512) / 512))
        cx, cz, radius = cut
        if radius:
            cx, cz = cx - ox, cz - oz
        packed = struct.unpack("<4H", struct.pack("<4e", cx, cz, radius, extra))
        self.cuts.extend(packed * 4)
        shades = rgb if isinstance(rgb[0], tuple) else (rgb,) * 4
        for c in shades:
            self.paints += bytes((c[0], c[1], c[2], layer))
        self.quads += 1

    def flat(self, ring, y, layer, rgb, cut=(0, 0, 0), extra=0.0, turn=0.0):
        """A level polygon seen from above, with the texture lying along the compass."""
        tile = TILE_M[LAYERS[layer]]
        c, s = math.cos(turn), math.sin(turn)
        parts = triangles(ring)
        quads = []
        while parts:
            a = parts.pop()
            if parts:
                b = parts[-1]
                shared = [p for p in a if p in b]
                if len(shared) == 2:
                    parts.pop()
                    lone = next(p for p in a if p not in shared)
                    i = a.index(lone)
                    other = next(p for p in b if p not in shared)
                    quads.append((lone, a[(i + 1) % 3], other, a[(i + 2) % 3]))
                    continue
            quads.append((a[0], a[1], a[2], a[2]))
        for q in quads:
            corners = [(p[0], y, p[1]) for p in q]
            uvs = [((p[0] * c + p[1] * s) / tile, (p[1] * c - p[0] * s) / tile) for p in q]
            self.quad(corners, (0, 1, 0), uvs, rgb, layer, cut, extra)

    def wall(self, p, q, y0, y1, layer, rgb, cut=(0, 0, 0), inward=0.0, facade=None, low_rgb=None):
        """The wall over the ring edge p to q. The outside is on its right. `facade` gives
        (bays, u offset, v offset) for the window sheets, which hang from the wall top."""
        ex, ez = q[0] - p[0], q[1] - p[1]
        size = math.hypot(ex, ez)
        if size < 1e-3 or y1 <= y0:
            return
        nx, nz = ez / size, -ex / size
        px, pz, qx, qz = p[0] - nx * inward, p[1] - nz * inward, q[0] - nx * inward, q[1] - nz * inward
        if facade:
            bays, du, dv = facade
            u0, u1, v0, v1 = du, du + bays / 4, dv, dv + (y1 - y0) / FACADE_M
        else:
            tile = TILE_M[LAYERS[layer]]
            v0, v1 = -y1 / tile, -y0 / tile
            u0, u1 = (qx * nz - qz * nx) / tile, (px * nz - pz * nx) / tile
        tints = rgb if low_rgb is None else (low_rgb, rgb, rgb, low_rgb)
        self.quad(((qx, y0, qz), (qx, y1, qz), (px, y1, pz), (px, y0, pz)), (nx, 0, nz),
                  ((u0, v1), (u0, v0), (u1, v0), (u1, v1)), tints, layer, cut)

    def box(self, centre, half, y0, y1, angle, layer, rgb, cut=(0, 0, 0), top_layer=None, bottom=False):
        ring = box_ring(centre, angle, half[0], half[1])
        for i in range(4):
            self.wall(ring[i], ring[(i + 1) % 4], y0, y1, layer, rgb, cut)
        self.flat(ring, y1, layer if top_layer is None else top_layer, rgb, cut)
        if bottom:
            corners = [(p[0], y0, p[1]) for p in ring[::-1]]
            tile = TILE_M[LAYERS[layer]]
            self.quad(corners, (0, -1, 0), [(c[0] / tile, c[2] / tile) for c in corners], rgb, layer, cut)

    def slope(self, a, b, c, d, layer, rgb, cut=(0, 0, 0), extra=0.0, uvs=None):
        """Any flat face. a, b, c, d run clockwise as seen from the front."""
        u = [c[i] - a[i] for i in range(3)]
        v = [b[i] - a[i] for i in range(3)]
        if sum(abs(k) for k in v) < 1e-6:
            v = [d[i] - a[i] for i in range(3)]
            v = [-k for k in v]
        n = (u[1] * v[2] - u[2] * v[1], u[2] * v[0] - u[0] * v[2], u[0] * v[1] - u[1] * v[0])
        size = math.sqrt(sum(k * k for k in n)) or 1.0
        n = tuple(k / size for k in n)
        if uvs is None:
            tile = TILE_M[LAYERS[layer]]
            wide, tall = math.dist(a, d) / tile, math.dist(a, b) / tile
            uvs = ((0, tall), (0, 0), (wide, 0), (wide, tall))
        self.quad((a, b, c, d), n, uvs, rgb, layer, cut, extra)

    def blob(self):
        if sys.byteorder != "little":
            for item in (self.points, self.normals, self.uvs, self.cuts):
                item.byteswap()
        return b"".join((self.points.tobytes(), self.normals.tobytes(), self.uvs.tobytes(), self.cuts.tobytes(),
                         bytes(self.paints)))


class City:
    def __init__(self, layout, nodes, ways, relations):
        self.layout, self.line = layout, layout.game
        self.nodes, self.ways, self.relations = nodes, ways, relations
        self.rng = random.Random(SEED)
        self.chunks = {}
        self.stats = Counter()
        self.landmarks = []
        self.crossings = []

    # --- helpers ---

    def chunk(self, m, side):
        count = round((TO_M - FROM_M) / CHUNK_M)
        i = min(max(int((m - FROM_M) // CHUNK_M), 0), count - 1)
        if (i, side) not in self.chunks:
            self.chunks[i, side] = Chunk(i, side, self.line)
        return self.chunks[i, side]

    def is_city(self, m):
        """0 in the open land of Uttara, 1 from Pallabi on."""
        return min(max((m - 2250) / 150, 0), 1)

    def near_station(self, m, margin):
        return any(s["platform_start_m"] - margin < m < s["platform_end_m"] + margin for s in self.layout.stations)

    # --- buildings ---

    def add_buildings(self, placed, grid):
        for b in placed:
            self.finish_building(b)
        for b in placed:
            if b["shape"] == "tin":
                self.add_tin(b)
            elif b["gap"] < ROOF_GAP_M:
                self.add_near(b, grid)
            else:
                self.add_far(b, grid)

    def finish_building(self, b):
        rng = b["rng"]
        gap, size, levels = b["gap"], b["size"], b["levels"]
        ring = b["ring"]
        centre, angle, w, h = tight_box(ring)
        fills = size / max(4 * w * h, 1)
        if gap >= ROOF_GAP_M:
            ring = box_ring(centre, angle, w, h) if fills > 0.8 or gap > 400 else thin(ring, 1.5)
        elif gap > 40:
            ring = thin(ring, 0.6)
        b["ring"] = ring
        b["shape"] = "tin" if levels == 1 and size < 260 and fills > 0.6 else "block"
        b["box"] = (centre, angle, w, h)
        b["shops"] = b["front"] and gap < 22 and levels > 1
        base = 4.2 if b["shops"] else STOREY_M
        b["base"] = base
        b["top"] = base + (levels - 1) * STOREY_M + 0.2
        b["cut"] = (centre[0], centre[1], math.hypot(w, h))
        office = b["station"] == 8 and size > 450 or b["tags"].get("office") or \
            b["tags"]["building"] in ("office", "government", "hospital", "university", "college")
        shop = b["front"] and rng.random() < 0.38 or b["tags"]["building"] in ("commercial", "retail")
        b["style"] = "office" if office else "shop" if shop else rng.choice(("a", "a", "b", "b", "b", "c"))
        b["paint"] = jitter(rng, rng.choice(OFFICE_PAINTS if office else PAINTS))
        b["wall"] = rng.choices(("plaster", "weathered", "tiles", "concrete", "brick"),
                                (50, 30, 10 if levels > 4 else 2, 5, 7))[0]
        if b["wall"] == "tiles":
            b["paint"] = jitter(rng, rng.choice(((214, 188, 168), (200, 204, 204), (224, 216, 200), (176, 120, 100))))
        b["side_wall"] = b["wall"] if rng.random() < 0.55 else rng.choice(("weathered", "brick", "concrete", "weathered"))
        if office:
            b["side_wall"] = b["wall"] = "plaster" if b["paint"][1] > 150 else "brick"

    def add_tin(self, b):
        """One-storey houses and sheds under a corrugated roof."""
        (centre, angle, w, h), rng, cut = b["box"], b["rng"], b["cut"]
        solid = self.chunk(b["m"], b["side"]).surface("solid")
        eave, ridge = rng.uniform(2.3, 3.0), rng.uniform(0.7, 1.5)
        walls = rng.choice(("tin", "tin", "brick", "weathered"))
        rgb = jitter(rng, rng.choice(TIN_PAINTS if walls == "tin" else PAINTS), 14)
        ring = box_ring(centre, angle, w, h)
        for i in range(4):
            if b["gap"] < 250 or self.seen(ring[i], ring[(i + 1) % 4], b):
                solid.wall(ring[i], ring[(i + 1) % 4], 0, eave, L[walls], rgb, cut)
        roof = jitter(rng, rng.choice(TIN_PAINTS), 16)
        c, s = math.cos(angle), math.sin(angle)

        def at(x, y, z):
            return centre[0] + x * c - z * s, y, centre[1] + x * s + z * c
        out = 0.35
        w2, h2 = w + out, h + out
        low = eave - ridge * out / h
        top = eave + ridge
        solid.slope(at(-w2, low, h2), at(-w2, top, 0), at(w2, top, 0), at(w2, low, h2), L["tin"], roof, cut)
        solid.slope(at(w2, low, -h2), at(w2, top, 0), at(-w2, top, 0), at(-w2, low, -h2), L["tin"], roof, cut)
        if b["gap"] < 250:
            for x, z in ((w, 1), (-w, -1)):
                solid.slope(at(x, eave, h * z), at(x, top, 0), at(x, top, 0), at(x, eave, -h * z), L[walls], rgb, cut)
        self.stats["tin roofs"] += 1

    def facing(self, p, q, b):
        """1 for a wall that faces the track, -1 for one that faces away."""
        ex, ez = q[0] - p[0], q[1] - p[1]
        size = math.hypot(ex, ez) or 1.0
        x, z = (p[0] + q[0]) / 2, (p[1] + q[1]) / 2
        _, _, h = self.line.frame(b["m"])
        along = (x - b["box"][0][0]) * math.sin(h) - (z - b["box"][0][1]) * math.cos(h)
        tx, tz, _ = self.line.frame(b["m"] + along)
        return (ez * (tx - x) - ex * (tz - z)) / size / (math.hypot(tx - x, tz - z) or 1.0)

    def seen(self, p, q, b):
        """Whether any point of the line within sight sees the front of this wall."""
        t = self.facing(p, q, b)
        return t > 0 or math.sqrt(max(0.0, 1 - t * t)) * 600 > -t * (b["gap"] + 25)

    def hidden_below(self, p, q, b, grid):
        """How high neighbours cover this wall completely."""
        ex, ez = q[0] - p[0], q[1] - p[1]
        size = math.hypot(ex, ez) or 1.0
        nx, nz = ez / size, -ex / size
        low = 1e9
        for t in (0.08, 0.35, 0.65, 0.92):
            spot = (p[0] + ex * t + nx * 0.9, p[1] + ez * t + nz * 0.9)
            high = 0.0
            for other in grid.near([spot]):
                if other is not b and other["shape"] == "block" and inside(spot, other["ring"]):
                    high = max(high, other["top"])
            low = min(low, high)
            if low == 0:
                break
        return low

    def add_far(self, b, grid):
        ring, cut, top, rng = b["ring"], b["cut"], b["top"], b["rng"]
        solid = self.chunk(b["m"], b["side"]).surface("solid")
        sheet = {"office": "flat_office", "shop": "flat_shop", "a": "flat_a", "b": "flat_b", "c": "flat_c"}[b["style"]]
        du, dv = rng.randrange(4) / 4, rng.randrange(4) / 4
        shade = tuple(int(v * 0.72) for v in b["paint"])
        for i in range(len(ring)):
            p, q = ring[i], ring[(i + 1) % len(ring)]
            if not self.seen(p, q, b):
                continue
            low = self.hidden_below(p, q, b, grid) if b["gap"] < 400 else 0
            if low >= top - 1:
                continue
            bays = max(1, round(math.dist(p, q) / 3.3))
            solid.wall(p, q, 0, top + 0.6, L[sheet], b["paint"], cut, 0, (bays, du, dv), shade)
        solid.flat(ring, top + 0.6, L["roof"], jitter(rng, (205, 200, 190), 20), cut, 0, b["box"][1])
        self.stats["simple buildings"] += 1

    def columns_for(self, b, bays, front, balcony_ok):
        """One kind of part for every bay of a wall."""
        rng, style = b["rng"], b["style"]
        if style == "office":
            return ["office"] * bays
        if style == "shop":
            return [rng.choice(("band", "band", "band", "window_a"))] * bays if front else \
                [rng.choice(("window_b", "vent", "blank", "window_b")) for _ in range(bays)]
        if not front:
            return [rng.choice(("window_c", "vent", "blank", "window_b", "vent")) for _ in range(bays)]
        window = {"a": "window_a", "b": "window_b", "c": "window_c"}[style]
        out = [window] * bays
        if balcony_ok and bays > 1:
            every = rng.choice((2, 2, 3, 3))
            for i in range(rng.randrange(every), bays, every):
                out[i] = "balcony"
        elif bays == 1 and balcony_ok:
            out[0] = "balcony"
        return out

    def add_near(self, b, grid):
        ring, cut, top, rng, base = b["ring"], b["cut"], b["top"], b["rng"], b["base"]
        chunk = self.chunk(b["m"], b["side"])
        solid = chunk.surface("solid")
        detail = b["gap"] < DETAIL_GAP_M
        wall_paint = b["paint"]
        raw = (206, 200, 190)
        sheet = {"office": "flat_office", "shop": "flat_shop", "a": "flat_a", "b": "flat_b", "c": "flat_c"}[b["style"]]
        room = b["gap"] - self.layout.clearance(b["m"])
        unfinished = not b["tags"].get("name") and b["style"] != "office" and rng.random() < 0.14 and b["levels"] > 2
        levels = b["levels"] - 1 if unfinished else b["levels"]
        if unfinished:
            top -= STOREY_M
            self.stats["unfinished top floors"] += 1
        tall = top + PARAPET_M
        crowns = []
        for i in range(len(ring)):
            p, q = ring[i], ring[(i + 1) % len(ring)]
            length = math.dist(p, q)
            if length < 0.05:
                continue
            facing = self.facing(p, q, b)
            seen = self.seen(p, q, b) or b["gap"] < 60  # the outside camera sees backs too
            low = self.hidden_below(p, q, b, grid)
            n = ((q[1] - p[1]) / length, -(q[0] - p[0]) / length)
            front = facing > 0.55
            layer = L[b["wall"] if front else b["side_wall"]]
            paint = wall_paint if front or b["side_wall"] == b["wall"] else raw
            dark = tuple(int(v * 0.7) for v in paint)
            if low < tall - 0.5:
                crowns.append((p, q, n, length, layer, paint))
            if low >= top - 1 or not seen:
                continue
            bays = max(1, round(length / 3.2))
            wide = length / bays
            if not detail or facing < -0.35 or length < 1.9:
                solid.wall(p, q, 0, top, L[sheet] if length > 2.4 else layer, paint, cut, 0,
                           (bays, 0, 0) if length > 2.4 else None, dark)
                continue
            # A plain shell stands just inside; the parts cover it up close.
            shops = b["shops"] and front
            if low < base:
                solid.wall(p, q, 0, base, L["shutter"] if shops else layer, raw if shops else dark, cut,
                           1.5 if shops else 0.45)
            solid.wall(p, q, base, top, L[sheet], paint, cut, 0.45, (bays, 0, 0), dark)
            # Closes the gap above the shell, which shows when the parts are switched off.
            lip = [(p[0], top, p[1]), (p[0] - n[0] * 0.45, top, p[1] - n[1] * 0.45),
                   (q[0] - n[0] * 0.45, top, q[1] - n[1] * 0.45), (q[0], top, q[1])]
            solid.quad(lip, (0, -1, 0), ((0, 0), (0, 0.1), (length / 6, 0.1), (length / 6, 0)), dark, L["weathered"], cut)
            right = (n[1], -n[0])
            columns = self.columns_for(b, bays, front, room > BALCONY_M + 0.1 and b["levels"] > 2)
            variant = layer + rng.random() * 0.9
            for k in range(bays):
                t = 1 - (k + 0.5) / bays
                x, z = p[0] + (q[0] - p[0]) * t, p[1] + (q[1] - p[1]) * t
                for level in range(levels):
                    y = 0.0 if level == 0 else base + (level - 1) * STOREY_M
                    high = base if level == 0 else STOREY_M
                    if level == levels - 1:
                        high = top - y
                    if y + high <= low + 0.5:
                        continue
                    kind = columns[k]
                    if level == 0:
                        if shops:
                            kind = rng.choices(("shop_open", "shop_shutter", "gate"), (60, 32, 8))[0]
                        elif kind in ("balcony", "blank"):
                            kind = "gate" if rng.random() < 0.25 else "blank"
                    elif kind == "balcony" and rng.random() < 0.06:
                        kind = "blank"
                    if kind == "balcony":
                        kind = rng.choice(("balcony_a", "balcony_a", "balcony_b", "balcony_c"))
                    if kind == "window_a" and rng.random() < 0.3:
                        kind = "window_ac"
                    chunk.part(kind, (x, y, z), right, n, (wide / STOREY_M, high / STOREY_M, 1), paint, cut,
                               variant, rng.random())
                    self.stats["wall parts"] += 1
            if shops:
                self.add_signs(b, p, q, n, length, base, top, room, chunk)
        self.add_roof(b, top, crowns, unfinished, chunk)
        self.stats["detailed buildings"] += 1

    def add_signs(self, b, p, q, n, length, base, top, room, chunk):
        rng, cut = b["rng"], b["cut"]
        signs = chunk.surface("signs")
        solid = chunk.surface("solid")
        units = max(1, round(length / rng.uniform(4.0, 6.4)))
        right = (n[1], -n[0])

        def board(centre, half, y0, y1, out, box, thick=0.16):
            """A sign board in front of the wall. `box` is its place on the sheet."""
            c0 = (centre[0] + n[0] * out, centre[1] + n[1] * out)
            a = (c0[0] - right[0] * half, c0[1] - right[1] * half)
            d = (c0[0] + right[0] * half, c0[1] + right[1] * half)
            u0, v0, u1, v1 = box
            signs.quad(((a[0], y0, a[1]), (a[0], y1, a[1]), (d[0], y1, d[1]), (d[0], y0, d[1])), (n[0], 0, n[1]),
                       ((u0, v1), (u0, v0), (u1, v0), (u1, v1)), (255, 255, 255), 0, cut)
            back = (c0[0] - n[0] * thick, c0[1] - n[1] * thick)
            ring = [(d[0], d[1]), (a[0], a[1]), (a[0] - n[0] * thick, a[1] - n[1] * thick),
                    (d[0] - n[0] * thick, d[1] - n[1] * thick)]
            if area(ring) < 0:
                ring.reverse()
            for i in range(4):
                e, f = ring[i], ring[(i + 1) % 4]
                if {e, f} != {(a[0], a[1]), (d[0], d[1])}:
                    solid.wall(e, f, y0, y1, L["metal"], (150, 150, 146), cut)
            solid.flat(ring, y1, L["metal"], (150, 150, 146), cut)
            return back

        def shop_box(i):
            return (i % 4) / 4, (i // 4) / 16, (i % 4 + 1) / 4, (i // 4 + 1) / 16
        for i in range(units):
            t = (i + 0.5) / units
            at = (p[0] + (q[0] - p[0]) * t, p[1] + (q[1] - p[1]) * t)
            half = length / units / 2 - 0.12
            if half < 0.8:
                continue
            y0 = 3.05 + rng.uniform(-0.05, 0.2)
            board(at, half, y0, y0 + min(1.25, half / 2 * rng.uniform(0.85, 1.05)), rng.uniform(0.28, 0.5),
                  shop_box(rng.randrange(48)))
            self.stats["signs"] += 1
        if b["levels"] > 2 and room > 1.6 and rng.random() < 0.6:  # upright sign standing out from the wall
            for _ in range(rng.choice((1, 1, 2))):
                t = rng.choice((0.04, 0.96, 0.5))
                at = (p[0] + (q[0] - p[0]) * t, p[1] + (q[1] - p[1]) * t)
                k = rng.randrange(8)
                y0 = base + 0.4 + rng.uniform(0, 1.5)
                y1 = min(top, y0 + rng.uniform(3.2, 4.4))
                near = (at[0] + n[0] * 0.25, at[1] + n[1] * 0.25)
                far = (at[0] + n[0] * 1.3, at[1] + n[1] * 1.3)
                for a, d in ((near, far), (far, near)):
                    ex, ez = d[0] - a[0], d[1] - a[1]
                    face = (-ez / 1.05, ex / 1.05)
                    a2 = (a[0] + face[0] * 0.06, a[1] + face[1] * 0.06)
                    d2 = (d[0] + face[0] * 0.06, d[1] + face[1] * 0.06)
                    signs.quad(((a2[0], y0, a2[1]), (a2[0], y1, a2[1]), (d2[0], y1, d2[1]), (d2[0], y0, d2[1])),
                               (face[0], 0, face[1]),
                               ((k / 16, 1), (k / 16, 0.75), ((k + 1) / 16, 0.75), ((k + 1) / 16, 1)),
                               (255, 255, 255), 0, cut)
                self.stats["signs"] += 1
        if b["style"] == "shop" and b["levels"] > 2 and length > 6 and rng.random() < 0.75:  # boards for upstairs offices
            for _ in range(rng.choice((1, 2, 3))):
                t = rng.uniform(0.25, 0.75)
                at = (p[0] + (q[0] - p[0]) * t, p[1] + (q[1] - p[1]) * t)
                y0 = base + rng.randrange(max(1, b["levels"] - 2)) * STOREY_M - 0.35
                half = rng.uniform(1.6, 2.6)
                board(at, half, y0, y0 + half / 2, 0.5, shop_box(rng.randrange(48)))
                self.stats["signs"] += 1
        if b["levels"] > 3 and length > 8 and rng.random() < 0.16:  # billboard on the roof
            at = ((p[0] + q[0]) / 2 - n[0] * 1.0, (p[1] + q[1]) / 2 - n[1] * 1.0)
            k = rng.randrange(8)
            half = min(length * 0.42, rng.uniform(3.4, 5.0))
            y0 = b["top"] + 2.0
            u, v = 0.5 + (k % 4) / 8, 0.75 + (k // 4) / 8
            board(at, half, y0, y0 + half * 1.3, 0, (u, v, u + 0.125, v + 0.125), 0.25)
            for x in (-0.8, 0, 0.8):
                foot = (at[0] + right[0] * half * x - n[0] * 0.4, at[1] + right[1] * half * x - n[1] * 0.4)
                solid.box(foot, (0.07, 0.07), b["top"] - 3, y0 + half, 0, L["metal"], (120, 116, 110), cut)
            self.stats["billboards"] += 1

    def add_roof(self, b, top, crowns, unfinished, chunk):
        ring, cut, rng = b["ring"], b["cut"], b["rng"]
        solid = chunk.surface("solid")
        _, angle, w, h = b["box"]
        floor = jitter(rng, (214, 208, 198), 24)
        tall = 0.0 if unfinished else rng.choice((PARAPET_M, PARAPET_M, 0.6))
        for p, q, n, length, layer, paint in crowns if tall else ():
            solid.wall(p, q, top, top + tall, layer, paint, cut)
            solid.wall(q, p, top, top + tall, L["weathered"], (200, 194, 184), cut, 0.15)
            a, d = (p[0] - n[0] * 0.15, p[1] - n[1] * 0.15), (q[0] - n[0] * 0.15, q[1] - n[1] * 0.15)
            strip = [(p[0], p[1]), (q[0], q[1]), d, a]
            solid.flat(strip if area(strip) > 0 else strip[::-1], top + tall, L["weathered"], (190, 184, 174), cut)
        solid.flat(ring, top, L["roof"], floor, cut, 0, angle)
        c, s = math.cos(angle), math.sin(angle)
        right, normal = (c, s), (-s, c)

        def spot(margin):
            """A place on the roof, away from its edges, that no other object uses."""
            for _ in range(14):
                x, z = rng.uniform(-w, w), rng.uniform(-h, h)
                at = (b["box"][0][0] + x * c - z * s, b["box"][0][1] + x * s + z * c)
                if all(inside((at[0] + dx * margin, at[1] + dz * margin), ring)
                       for dx, dz in ((1, 0), (-1, 0), (0, 1), (0, -1))) and \
                        all(math.dist(at, o[:2]) > margin + o[2] for o in used):
                    used.append((at[0], at[1], margin))
                    return at
            return None
        used = []
        if b["levels"] < 2:
            return
        if unfinished:
            for i in range(len(ring)):
                p, q = ring[i], ring[(i + 1) % len(ring)]
                length = math.dist(p, q)
                n = ((q[1] - p[1]) / (length or 1), -(q[0] - p[0]) / (length or 1))
                for k in range(max(1, int(length / 4.2))):
                    t = k / max(1, int(length / 4.2))
                    x, z = p[0] + (q[0] - p[0]) * t, p[1] + (q[1] - p[1]) * t
                    x, z = x + (cut[0] - x) * 0.04, z + (cut[1] - z) * 0.04
                    chunk.part("column", (x, top, z), right, normal, (1, rng.choice((1, 1, 1, 0.45)), 1),
                               (170, 166, 158), cut)
                if length > 4 and rng.random() < 0.35:  # half-built brick wall
                    solid.wall(p, q, top, top + rng.uniform(0.6, 1.6), L["brick"], (230, 224, 214), cut, 0.05)
                    solid.wall(q, p, top, top + 0.6, L["brick"], (230, 224, 214), cut, 0.2)
        elif min(w, h) > 2.6:
            at = spot(1.7)
            if at:
                chunk.part("stairhead", (at[0], top, at[1]), right, normal, (1, 1, 1),
                           b["paint"], cut, L[b["side_wall"]] + rng.random() * 0.9)
                if rng.random() < 0.55:
                    chunk.part("tank", (at[0], top + 2.6, at[1]), right, normal, (1, 1, 1),
                               rng.choice(((26, 26, 28), (26, 26, 28), (40, 70, 130), (225, 225, 220))), cut)
                    self.stats["water tanks"] += 1
        for _ in range(rng.choice((0, 1, 1, 2)) if min(w, h) > 2 else 0):
            at = spot(0.9)
            if at:
                size = rng.uniform(0.8, 1.15)
                chunk.part("tank_stand", (at[0], top, at[1]), right, normal, (size, size, size),
                           rng.choice(((26, 26, 28), (26, 26, 28), (26, 26, 28), (40, 70, 130), (225, 225, 220))), cut)
                self.stats["water tanks"] += 1
        if b["gap"] > DETAIL_GAP_M or b["style"] == "office":
            return
        if rng.random() < 0.55 and w > 3.2:
            at = spot(1.3)
            if at:
                chunk.part("washing", (at[0], top, at[1]), right, normal, (1, 1, 1), (255, 255, 255), cut)
                self.stats["washing lines"] += 1
        for _ in range(rng.choice((0, 0, 1, 2, 5))):
            at = spot(0.45)
            if at:
                chunk.part("pot", (at[0], top, at[1]), right, normal, (1, 1, 1), jitter(rng, (150, 176, 110), 40), cut,
                           rng.random())
        if rng.random() < 0.4:
            at = spot(0.6)
            if at:
                chunk.part("dish", (at[0], top, at[1]), (0, 1), (-1, 0), (1, 1, 1), (190, 190, 186), cut)
        if b["levels"] >= 6 and rng.random() < 0.07:
            at = spot(1.2)
            if at:
                chunk.part("mast", (at[0], top, at[1]), right, normal, (1, 1, 1), (210, 70, 50), cut)
                self.stats["phone masts"] += 1

    # --- ground and roads ---

    def read_roads(self):
        """OSM streets as game polylines: (width, class, [(m, d)])."""
        out = []
        for key in sorted(self.ways):
            way = self.ways[key]
            kind = way.get("tags", {}).get("highway")
            if kind not in ROAD_WIDTH_M or way["tags"].get("bridge") or way["tags"].get("tunnel"):
                continue
            flat = [self.layout.real.flat(self.nodes[i]) for i in way["nodes"] if i in self.nodes]
            run = []
            places = []
            for a, b in zip(flat, flat[1:]):
                steps = max(1, int(math.dist(a, b) / 25))
                places += [(a[0] + (b[0] - a[0]) * i / steps, a[1] + (b[1] - a[1]) * i / steps) for i in range(steps)]
            places += flat[-1:]
            station = None
            for p in places:
                s, d = self.layout.real.locate(p)
                i = self.layout.station_of(s)
                m = self.layout.chainage(s, i)
                far = 900 if ROAD_WIDTH_M[kind] >= 9 else 330
                if m is None or abs(d) > far or station not in (None, i) or not FROM_M < m < TO_M:
                    if len(run) > 1:
                        out.append((ROAD_WIDTH_M[kind], kind, run))
                    run, station = [], None
                    if m is None or abs(d) > far or not FROM_M < m < TO_M:
                        continue
                station = i
                run.append((m, d + self.layout.push(m, d)))
            if len(run) > 1:
                out.append((ROAD_WIDTH_M[kind], kind, run))
        return out

    def add_roads(self, roads):
        for width, kind, run in roads:
            spots = [(m, d, self.line.at(m, d)) for m, d in run]
            layer = L["asphalt"] if width >= 6 else L["concrete"] if kind != "track" else L["dirt"]
            rgb = (225, 220, 212) if width >= 6 else (190, 180, 164)
            across = 0.0
            for (m0, d0, a), (m1, d1, b) in zip(spots, spots[1:]):
                length = math.dist(a, b)
                if length < 0.5 or max(abs(d0 - MIDDLE), abs(d1 - MIDDLE)) < 17 and abs(m1 - m0) > abs(d1 - d0):
                    continue
                if (d0 - MIDDLE) * (d1 - MIDDLE) <= 0 or min(abs(d0 - MIDDLE), abs(d1 - MIDDLE)) < 14:
                    for side in (-1, 1):
                        if max(side * (d0 - MIDDLE), side * (d1 - MIDDLE)) > 11:
                            self.crossings.append((side, (m0 + m1) / 2, width / 2 + 2.0))
                nx, nz = -(b[1] - a[1]) / length * width / 2, (b[0] - a[0]) / length * width / 2
                lap = min(max(1.2, width * 0.3), length / 2) / length
                a2 = (a[0] - (b[0] - a[0]) * lap, a[1] - (b[1] - a[1]) * lap)
                b2 = (b[0] + (b[0] - a[0]) * lap, b[1] + (b[1] - a[1]) * lap)
                ring = [(a2[0] - nx, a2[1] - nz), (b2[0] - nx, b2[1] - nz), (b2[0] + nx, b2[1] + nz), (a2[0] + nx, a2[1] + nz)]
                chunk = self.chunk((m0 + m1) / 2, -1 if d0 < MIDDLE else 1)
                chunk.surface("ground").flat(ring, 0.02, layer, jitter(self.rng, rgb, 8), (0, 0, 0),
                                             2.0 if width >= 9 else 1.0, math.atan2(nz, nx))
                across += length
            self.stats["side street metres"] += round(across)

    def crossing_at(self, side, m):
        return any(s == side and abs(m - at) < half for s, at, half in self.crossings)

    def strip(self, surface, m0, m1, x0, x1, y0, y1, layer, rgb, extra=0.0, tile=None):
        """A band along the line from x0 to x1, measured from the middle of the viaduct."""
        tile = tile or TILE_M[LAYERS[layer]]
        a, b = self.line.at(m0, MIDDLE + x0), self.line.at(m1, MIDDLE + x0)
        c, d = self.line.at(m1, MIDDLE + x1), self.line.at(m0, MIDDLE + x1)
        rise = y1 - y0
        run = x1 - x0
        h = self.line.frame((m0 + m1) / 2)[2]
        size = math.hypot(rise, run)
        n = (-rise * math.cos(h) / size, run / size, -rise * math.sin(h) / size)
        across = size / tile
        surface.quad(((a[0], y0, a[1]), (b[0], y0, b[1]), (c[0], y1, c[1]), (d[0], y1, d[1])), n,
                     ((x0 / tile, -m0 / tile), (x0 / tile, -m1 / tile), (x0 / tile + across, -m1 / tile),
                      (x0 / tile + across, -m0 / tile)), rgb, layer, (0, 0, 0), extra)

    def add_avenue(self, circle):
        """The road under the viaduct: two carriageways, a planted median and footpaths."""
        rng = self.rng
        step = 5.0
        m = FROM_M
        while m < TO_M - 0.1:
            m1 = m + step
            mid = m + step / 2
            city = self.is_city(mid)
            edge = 10.2 + 1.1 * city
            round_about = abs(mid - circle[0]) < 34
            for side in (-1, 1):
                ground = self.chunk(mid, side).surface("ground")
                tint = jitter(rng, (236, 232, 226), 5)

                def band(x0, x1, y0, y1, layer, rgb, extra):
                    if side < 0:
                        x0, x1, y0, y1 = -x1, -x0, y1, y0
                    self.strip(ground, m, m1, x0, x1, y0, y1, layer, rgb, extra)
                if not round_about:
                    band(2.3, edge, 0.04, 0.04, L["asphalt"], tint, 3.0)
                    band(edge - 0.7, edge, 0.045, 0.045, L["dirt"], (150, 146, 140), 4.0)
                    # Median: kerb painted black and yellow, planted top.
                    kerb = (206, 176, 60) if int(m / step) % 2 else (52, 52, 52)
                    band(2.3 - 0.02, 2.3, 0.32, 0.03, L["plaster"], kerb, 4.0)
                    band(2.05, 2.28, 0.32, 0.32, L["concrete"], (190, 186, 178), 4.0)
                    band(0.0, 2.05, 0.30, 0.30, L["grass"] if int(mid / 45) % 4 else L["dirt"], (190, 186, 160), 4.0)
                if round_about or self.crossing_at(side, mid):
                    if not round_about:
                        band(edge, 14.2, 0.04, 0.04, L["asphalt"], tint, 3.0)
                elif city > 0.5:
                    band(edge, edge + 0.02, 0.03, 0.22, L["concrete"], (176, 172, 164), 4.0)
                    band(edge, edge + 0.3, 0.22, 0.22, L["concrete"], (186, 182, 174), 4.0)
                    band(edge + 0.3, 14.6, 0.21, 0.21, L["paver"], jitter(rng, (206, 200, 192), 10), 4.0)
                else:
                    band(edge, edge + 0.3, 0.06, 0.06, L["concrete"], (170, 166, 158), 4.0)
                # Painted lines.
                if not round_about:
                    if int(m / step) % 2 == 0:
                        x = (2.3 + edge - 0.7) / 2
                        band(x - 0.07, x + 0.07, 0.05, 0.05, L["plaster"], (212, 210, 200), 5.0)
                    band(2.62, 2.74, 0.05, 0.05, L["plaster"], (206, 186, 90), 5.0)
            m = m1
        for side, at, half in self.crossings:  # stop line where a wide street comes in
            if half < 6 or abs(at - circle[0]) < 50:
                continue
            ground = self.chunk(at, side).surface("ground")
            for k in range(12):
                x = 2.8 + k * 0.7
                lo, hi = (x, x + 0.35) if side > 0 else (-x - 0.35, -x)
                self.strip(ground, at - half - 4.5, at - half - 1.5, lo, hi, 0.05, 0.05, L["plaster"], (214, 212, 204), 5.0)

    def add_furniture(self, circle):
        """Poles with their bundles of cable, street trees and median planting."""
        rng = self.rng
        for side in (-1, 1):
            m = 2360.0
            last = None
            count = 0
            while m < 5150:
                if self.near_station(m, 8) or abs(m - circle[0]) < 36:
                    last = None
                    m += 8
                    continue
                if self.crossing_at(side, m):
                    m += 2
                    continue
                x = MIDDLE + side * 12.0
                at = self.line.at(m, x)
                h = self.line.frame(m)[2]
                right = (-side * math.sin(h), side * math.cos(h))
                normal = (-right[1], right[0])  # towards the road
                cut = (at[0], at[1], 0.6)
                kind = "transformer" if count % 6 == 3 else "pole"
                self.chunk(m, side).part(kind, (at[0], 0.2, at[1]), right, normal, (1, 1, 1), (176, 172, 164), cut)
                if last is not None:
                    self.add_wires(side, last, m, x)
                last = m
                count += 1
                m += rng.uniform(27, 34)
        m = FROM_M + 20
        while m < TO_M - 20:
            m += rng.uniform(7, 13)
            if abs(m - circle[0]) < 34 or m % 30 < 3 or m % 30 > 27:
                continue
            side = rng.choice((-1, 1))
            at = self.line.at(m, MIDDLE + rng.uniform(-1.3, 1.3))
            size = rng.uniform(0.6, 1.0)
            self.chunk(m, side).part("shrub", (at[0], 0.25, at[1]), (1, 0), (0, 1), (size, size * 0.9, size),
                                     jitter(rng, (170, 190, 130), 24), (at[0], at[1], 0.0), rng.random())

    def add_wires(self, side, m0, m1, x):
        """Dozens of telephone and internet cables, each with its own sag, some in a thick rope."""
        rng = self.rng
        wires = self.chunk((m0 + m1) / 2, side).surface("wires")
        h = self.line.frame((m0 + m1) / 2)[2]
        px, pz = math.cos(h), math.sin(h)
        a, b = self.line.at(m0, x), self.line.at(m1, x)
        cables = [(0.65 * k, 8.75, 0.35, 0.011) for k in (-1, 0, 1)]
        for _ in range(rng.randrange(9, 15)):
            cables.append((rng.uniform(-0.3, 0.3), rng.uniform(5.7, 6.7), rng.uniform(0.35, 1.35), rng.uniform(0.008, 0.02)))
        cables.append((0.12, 6.1, rng.uniform(0.6, 0.9), 0.05))
        parts = 7
        for off, y, sag, r in cables:
            ring0 = None
            for i in range(parts + 1):
                t = i / parts
                cx = a[0] + (b[0] - a[0]) * t + px * off
                cz = a[1] + (b[1] - a[1]) * t + pz * off
                cy = y - 4 * sag * t * (1 - t)
                ring1 = [((cx + px * r * c), cy + r * s, cz + pz * r * c, px * c, s, pz * c)
                         for c, s in ((0.0, 1.0), (0.87, -0.5), (-0.87, -0.5))]
                if ring0:
                    for k in range(3):
                        p, q = ring0[k], ring0[(k + 1) % 3]
                        p1, q1 = ring1[k], ring1[(k + 1) % 3]
                        n = [(p[j] + q[j]) for j in (3, 4, 5)]
                        size = math.sqrt(sum(v * v for v in n))
                        wires.quad((p[:3], q[:3], q1[:3], p1[:3]), [round(v / size, 3) for v in n],
                                   ((0, 0), (0, 0.05), (0.05, 0.05), (0.05, 0)), (24, 24, 26), L["metal"],
                                   (a[0], a[1], 0.6))
                ring0 = ring1
        self.stats["cable spans"] += len(cables)

    def add_ground(self, placed, greens):
        """A quilt of cells that shades from bare city soil to grass."""
        cell = 40.0
        built = Counter()
        for b in placed:
            c = b["box"][0]
            key = math.floor(c[0] / cell), math.floor(c[1] / cell)
            built[key] += b["size"] / (cell * cell)
        points = [self.line.at(m, MIDDLE) for m in range(int(FROM_M), int(TO_M) + 1, 50)]
        reach = 950
        near = {}
        for i, p in enumerate(points):
            for cx in range(math.floor((p[0] - reach) / cell), math.floor((p[0] + reach) / cell) + 1):
                for cz in range(math.floor((p[1] - reach) / cell), math.floor((p[1] + reach) / cell) + 1):
                    d = math.hypot((cx + 0.5) * cell - p[0], (cz + 0.5) * cell - p[1])
                    if d < reach and d < near.get((cx, cz), (1e9, 0))[0]:
                        near[cx, cz] = (d, i)
        green_grid = Grid(200.0)
        for ring in greens:
            green_grid.add(ring, ring)

        def lush(ix, iz):
            """0 bare, 1 grass, at a cell corner."""
            around = [built.get((ix + dx, iz + dz), 0) for dx in (-2, -1, 0, 1) for dz in (-2, -1, 0, 1)]
            value = 1 - min(1, sum(around) / 16 / 0.12)
            p = (ix * cell, iz * cell)
            if value > 0.9:  # sand-filled plots and worn paths between the grass
                value = 0.62 + 0.3 * math.sin(p[0] / 90 + 1) * math.sin(p[1] / 130)
            if any(inside(p, ring) for ring in green_grid.near([p])):
                value = 1.0
            return value
        memo = {}
        for (cx, cz), (d, i) in sorted(near.items()):
            m = FROM_M + i * 50
            f = self.line.frame(m)
            side = -1 if ((cx + 0.5) * cell - f[0]) * math.cos(f[2]) + ((cz + 0.5) * cell - f[1]) * math.sin(f[2]) < MIDDLE else 1
            surface = self.chunk(m, side).surface("ground")
            corners, tints, weights = [], [], []
            for ix, iz in ((cx, cz + 1), (cx, cz), (cx + 1, cz), (cx + 1, cz + 1)):
                if (ix, iz) not in memo:
                    r = random.Random(ix * 7919 + iz * 104729 + SEED)
                    memo[ix, iz] = (lush(ix, iz), jitter(r, (214, 212, 206), 26))
                weights.append(memo[ix, iz][0])
                tints.append(memo[ix, iz][1])
                corners.append((ix * cell, 0.0, iz * cell))
            surface.quad(corners, (0, 1, 0), [(c[0] / 8, c[2] / 8) for c in corners], tuple(tints), L["dirt"],
                         (0, 0, 0), 0.0)
            # The grass share travels in the first cut value; a zero radius says it is not a building.
            for k, w in enumerate(weights):
                surface.cuts[len(surface.cuts) - 16 + k * 4] = struct.unpack("<H", struct.pack("<e", round(w, 2)))[0]
            self.stats["ground cells"] += 1
        # Beyond that, one broad skirt that ends in the haze.
        lo = [min(p[k] for p in points) - reach for k in (0, 1)]
        hi = [max(p[k] for p in points) + reach for k in (0, 1)]
        skirt = self.chunk(TO_M / 2, 1).surface("skirt")
        big = 400.0
        for ix in range(math.floor(lo[0] / big) - 3, math.ceil(hi[0] / big) + 3):
            for iz in range(math.floor(lo[1] / big) - 3, math.ceil(hi[1] / big) + 3):
                corners = [(ix * big, -0.6, (iz + 1) * big), (ix * big, -0.6, iz * big),
                           ((ix + 1) * big, -0.6, iz * big), ((ix + 1) * big, -0.6, (iz + 1) * big)]
                skirt.quad(corners, (0, 1, 0), [(c[0] / 8, c[2] / 8) for c in corners], (200, 200, 180), L["dirt"],
                           (0.8, 0, 0), 0.0)

    def clip(self, ring, axis, limit, keep_less):
        out = []
        for i in range(len(ring)):
            a, b = ring[i - 1], ring[i]
            ka, kb = (a[axis] <= limit) == keep_less, (b[axis] <= limit) == keep_less
            if ka != kb:
                t = (limit - a[axis]) / (b[axis] - a[axis])
                out.append((a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t))
            if kb:
                out.append(b)
        return out

    def map_area(self, flat):
        """A flat real ring as game rings, one for each station it reaches."""
        places = []
        for a, b in zip(flat, flat[1:] + flat[:1]):
            steps = max(1, int(math.dist(a, b) / 40))
            places += [self.layout.real.locate((a[0] + (b[0] - a[0]) * i / steps, a[1] + (b[1] - a[1]) * i / steps))
                       for i in range(steps)]
        out = []
        for i in range(len(self.layout.stations)):
            back, ahead = self.layout.reach[i]
            mid = self.layout.real_mid[i]
            ring = places
            for axis, limit, less in ((0, mid - back, False), (0, mid + ahead, True), (1, -850, False), (1, 850, True)):
                ring = self.clip(ring, axis, limit, less) if len(ring) > 2 else []
            if len(ring) < 3:
                continue
            dense = []
            for a, b in zip(ring, ring[1:] + ring[:1]):
                steps = max(1, int(math.dist(a, b) / 40))
                dense += [(a[0] + (b[0] - a[0]) * k / steps, a[1] + (b[1] - a[1]) * k / steps) for k in range(steps)]
            moved = [self.line.at(self.layout.game_mid[i] + s - mid, d + self.layout.push(self.layout.game_mid[i] + s - mid, d))
                     for s, d in dense]
            moved = thin(moved, 1.0)
            if abs(area(moved)) > 40:
                out.append(((self.layout.game_mid[i] + sum(s for s, _ in ring) / len(ring) - mid,
                             sum(d for _, d in ring) / len(ring)), moved if area(moved) > 0 else moved[::-1]))
        return out

    def read_areas(self):
        """Water and green land, already on the game line."""
        water, green, woods = [], [], []
        members = {m["ref"]: r.get("tags", {}) for r in self.relations.values() for m in r["members"]
                   if m["type"] == "way" and m.get("role") != "inner"
                   and r.get("tags", {}).get("natural") == "water"}
        for key in sorted(self.ways):
            way = self.ways[key]
            tags = way.get("tags", {}) or members.get(key, {})
            ids = closed_ring(way, self.nodes)
            if not ids:
                continue
            if tags.get("natural") == "water" or tags.get("landuse") in ("reservoir", "basin", "aquaculture"):
                goal = water
            elif tags.get("natural") == "wood" or tags.get("landuse") == "forest":
                goal = woods
            elif tags.get("leisure") in ("park", "garden", "pitch") or tags.get("natural") in ("grassland", "scrub", "wetland") \
                    or tags.get("landuse") in ("grass", "meadow", "farmland", "cemetery", "recreation_ground"):
                goal = green
            else:
                continue
            flat = [self.layout.real.flat(self.nodes[i]) for i in ids]
            if len(flat) > 400:
                flat = thin(flat, 2.0)
            goal += self.map_area(flat)
        return water, green, woods

    def add_water(self, water):
        for (m, d), ring in water:
            surface = self.chunk(m, -1 if d < MIDDLE else 1).surface("ground")
            surface.flat(ring, 0.01, L["water"], (190, 196, 180), (0, 0, 0), 1.0)
            for i in range(len(ring)):
                a, b = ring[i], ring[(i + 1) % len(ring)]
                length = math.dist(a, b)
                if length < 0.5:
                    continue
                nx, nz = (b[1] - a[1]) / length * 1.6, -(b[0] - a[0]) / length * 1.6
                strip = [a, (a[0] + nx, a[1] + nz), (b[0] + nx, b[1] + nz), b]
                strip = strip if area(strip) > 0 else strip[::-1]
                surface.flat(strip, 0.015, L["dirt"], (150, 134, 108), (0, 0, 0), 1.5)
            self.stats["water areas"] += 1

    def add_trees(self, placed_grid, water, green, woods, circle):
        """Trees are not mapped one by one, so apart from mapped woods and rows they are invented."""
        rng = self.rng
        kinds = ("rain", "mango", "krishna", "debdaru", "coconut", "mango")
        water_grid = Grid(200.0)
        for _, ring in water:
            water_grid.add(ring, ring)
        planted = Grid(12.0)

        def free(p, room):
            if any(inside(p, r) for r in water_grid.near([p])):
                return False
            for other in placed_grid.near([p], 4.0):
                if inside(p, other["ring"]) or any(
                        math.dist(p, q) < room for q in other["ring"]):
                    return False
            return not any(math.dist(p, q) < 3.5 for q in planted.near([p], 3.5))

        def plant(p, m, d, kind=None, size=None):
            gap = abs(d - MIDDLE)
            if gap < 11.8 or (self.near_station(m, 16) and gap < 19):
                return
            kind = kind or rng.choice(kinds)
            size = size or rng.uniform(0.75, 1.2)
            if gap < 20:  # keep the crowns off the viaduct
                size = min(size, 0.75)
                kind = "krishna" if kind == "rain" else kind
            planted.add([p], p)
            turn = rng.random() * 2 * math.pi
            c, s = math.cos(turn), math.sin(turn)
            tint = jitter(rng, (214, 214, 196), 22)
            self.chunk(m, -1 if d < MIDDLE else 1).part(
                "tree_" + kind, (p[0], 0, p[1]), (c, s), (-s, c), (size, size * rng.uniform(0.9, 1.15), size), tint,
                (p[0], p[1], 2.5 * size), rng.random())
            self.stats["trees"] += 1
        m = FROM_M + 40
        while m < TO_M - 40:  # avenue
            city = self.is_city(m)
            for side in (-1, 1):
                if abs(m - circle[0]) < 40 or self.crossing_at(side, m) or rng.random() < 0.35:
                    continue
                d = MIDDLE + side * (rng.uniform(13.2, 13.9) if city else rng.uniform(13, 18))
                p = self.line.at(m, d)
                if free(p, 0.8):
                    plant(p, m, d, rng.choice(("mango", "krishna", "debdaru", "krishna")) if city else None,
                          rng.uniform(0.45, 0.72) if city else None)
            m += rng.uniform(13, 26) if not city else rng.uniform(16, 38)
        for _ in range(9000):  # yards, compounds and open land
            m = rng.uniform(FROM_M, TO_M)
            d = MIDDLE + rng.choice((-1, 1)) * (17 + 330 * rng.random() ** 1.6)
            office = m > 4950
            if rng.random() > (0.30 if not self.is_city(m) else 0.75 if office else 0.28):
                continue
            p = self.line.at(m, d)
            if not self.is_city(m):  # clumps with open grass between them
                if math.sin(p[0] / 47) + math.sin(p[1] / 61 + 1) + math.sin((p[0] + p[1]) / 33) < 0.55:
                    continue
            if self.on_road(p) or not free(p, 1.4):
                continue
            plant(p, m, d)
        for (m, d), ring in woods:
            if abs(d) > 450:
                continue
            xs, zs = [p[0] for p in ring], [p[1] for p in ring]
            for _ in range(int(min(140, abs(area(ring)) / 60))):
                p = (rng.uniform(min(xs), max(xs)), rng.uniform(min(zs), max(zs)))
                if inside(p, ring) and free(p, 1.0):
                    mm, dd = self.line.locate(p)
                    plant(p, mm, dd)
        for _ in range(26000):  # tall grass and reeds on the open land
            m = rng.uniform(FROM_M, 2420)
            d = MIDDLE + rng.choice((-1, 1)) * (12.5 + 170 * rng.random() ** 1.6)
            p = self.line.at(m, d)
            if math.sin(p[0] / 23) + math.sin(p[1] / 31 + 2) < 0.1 or self.on_road(p) or not free(p, 0.8):
                continue
            turn = rng.random() * 6.283
            c, k = math.cos(turn), math.sin(turn)
            kash = math.sin(p[0] / 80) + math.sin(p[1] / 95) > 0.5
            size = rng.uniform(0.8, 1.6)
            self.chunk(m, -1 if d < MIDDLE else 1).part(
                "kash" if kash else "shrub" if rng.random() < 0.2 else "reeds", (p[0], 0, p[1]), (c, k), (-k, c), (size, size, size),
                jitter(rng, (236, 230, 190) if kash else (236, 232, 160), 20), (p[0], p[1], 0.0), rng.random())
            self.stats["grass clumps"] += 1

    def on_road(self, p):
        if not hasattr(self, "road_grid"):
            self.road_grid = Grid(40.0)
            for width, _, run in self.roads:
                spots = [self.line.at(*q) for q in run]
                for a, b in zip(spots, spots[1:]):
                    self.road_grid.add([a, b], (a, b, width / 2 + 0.8))
        for a, b, half in self.road_grid.near([p]):
            ex, ez = b[0] - a[0], b[1] - a[1]
            t = min(1, max(0, ((p[0] - a[0]) * ex + (p[1] - a[1]) * ez) / (ex * ex + ez * ez + 1e-9)))
            if math.hypot(p[0] - a[0] - ex * t, p[1] - a[1] - ez * t) < half:
                return True
        return False

    # --- places ---

    def add_circle(self, circle):
        """Mirpur 10 circle: the round junction below the line, with footbridges around it."""
        m, d = circle
        centre = self.line.at(m, d)
        h = self.line.frame(m)[2]
        for side in (-1, 1):
            surface = self.chunk(m, side).surface("ground")
            arc = [h - math.pi / 2 + side * math.pi * i / 16 for i in range(17)]

            def disc(r0, r1, y, layer, rgb, extra):
                for a, b in zip(arc, arc[1:]):
                    ring = [(centre[0] + r * math.sin(t), centre[1] - r * math.cos(t))
                            for r, t in ((r0, a), (r1, a), (r1, b), (r0, b))]
                    ring = [p for i, p in enumerate(ring) if math.dist(p, ring[i - 1]) > 1e-6]
                    if area(ring) < 0:
                        ring.reverse()
                    surface.flat(ring, y, layer, rgb, (0, 0, 0), extra)
            disc(0, 38, 0.04, L["asphalt"], (230, 226, 220), 3.0)
            disc(12.6, 12.9, 0.05, L["plaster"], (214, 206, 180), 5.0)
            disc(11.4, 12.0, 0.34, L["concrete"], (200, 196, 188), 4.0)
            disc(0, 11.4, 0.36, L["grass"], (206, 214, 170), 4.0)
            for i in range(16):
                a, b = arc[i], arc[i + 1]
                p = (centre[0] + 12 * math.sin(a), centre[1] - 12 * math.cos(a))
                q = (centre[0] + 12 * math.sin(b), centre[1] - 12 * math.cos(b))
                kerb = (208, 178, 60) if i % 2 else (50, 50, 50)
                surface.wall(*((p, q) if side > 0 else (q, p)), 0.03, 0.34, L["plaster"], kerb)
        for i in range(14):
            t = i / 14 * 2 * math.pi
            p = (centre[0] + 9 * math.sin(t), centre[1] - 9 * math.cos(t))
            self.chunk(m, 1 if i % 2 else -1).part("shrub", (p[0], 0.36, p[1]), (1, 0), (0, 1), (0.9, 0.8, 0.9),
                                                   (150, 180, 110), (p[0], p[1], 0.0), i / 14)
        # Footbridges over the four roads, joined at the corners and passing below the viaduct.
        solid = self.chunk(m, -1).surface("solid")
        half, deck, wide = 27.0, 6.2, 1.6
        fwd, right = (math.sin(h), -math.cos(h)), (math.cos(h), math.sin(h))

        def at(x, y):
            return centre[0] + right[0] * x + fwd[0] * y, centre[1] + right[1] * x + fwd[1] * y
        green = (60, 116, 84)
        lane = math.atan2(right[1], right[0])
        for x, y, long, angle in ((0, half, half, lane), (0, -half, half, lane),
                                  (half, 0, half, lane + math.pi / 2), (-half, 0, half, lane + math.pi / 2)):
            c = at(x, y)
            cut = (c[0], c[1], 0.0)
            solid.box(c, (long + wide, wide), deck - 0.5, deck, angle, L["concrete"], (190, 188, 182), cut, bottom=True)
            for k in (-1, 1):
                off = (c[0] - math.sin(angle) * wide * k, c[1] + math.cos(angle) * wide * k)
                solid.box(off, (long + wide, 0.05), deck + 0.95, deck + 1.05, angle, L["metal"], green, cut, bottom=True)
                solid.box(off, (long + wide, 0.04), deck + 0.45, deck + 0.52, angle, L["metal"], green, cut, bottom=True)
                for j in range(-13, 14):
                    post = (off[0] + math.cos(angle) * j * 2.1, off[1] + math.sin(angle) * j * 2.1)
                    solid.box(post, (0.04, 0.04), deck, deck + 1.0, angle, L["metal"], green, cut)
        for x in (-half, half):
            for y in (-half, half):
                solid.box(at(x, y), (0.45, 0.45), 0, deck - 0.5, h, L["concrete"], (176, 172, 164))
                low, high = at(x, y + math.copysign(15.5, y)), at(x, y + math.copysign(1.6, y))
                sx, sz = right[0] * 1.2, right[1] * 1.2
                a, b = (low[0] - sx, 0.1, low[1] - sz), (high[0] - sx, deck, high[1] - sz)
                c, d2 = (high[0] + sx, deck, high[1] + sz), (low[0] + sx, 0.1, low[1] + sz)
                if y > 0:
                    a, b, c, d2 = d2, c, b, a
                solid.slope(a, b, c, d2, L["concrete"], (186, 182, 174))
                under = [(v[0], v[1] - 0.35, v[2]) for v in (d2, c, b, a)]
                solid.slope(*under, L["concrete"], (150, 146, 140))
        self.landmarks.append({"name": "Mirpur 10 circle", "at_m": round(m, 1), "across_m": round(d, 1),
                               "distance_m": 0.0, "height_m": 0.0})

    def stadium_rings(self):
        """(outer ring, playing field) of the cricket stadium on the game line."""
        rings = []
        for key in (121390579, 121390580):
            ids = closed_ring(self.ways[key], self.nodes)
            flat = [self.layout.real.flat(self.nodes[i]) for i in ids]
            centre = middle(flat)
            if not rings:
                s, d = self.layout.real.locate(centre)
                m = self.layout.chainage(s)
                h = self.line.frame(m)[2] - self.layout.real.heading(s)
                base, spot = centre, self.line.at(m, d + self.layout.push(m, d))
                self.stadium_at = (m, d)
            c, k = math.cos(h), math.sin(h)
            ring = [(spot[0] + (p[0] - base[0]) * c - (p[1] - base[1]) * k,
                     spot[1] + (p[0] - base[0]) * k + (p[1] - base[1]) * c) for p in flat]
            rings.append(ring if area(ring) > 0 else ring[::-1])
        return rings

    def add_stadium(self, outer, field):
        """Outline and field are mapped. Heights, roofs and light towers are a guess."""
        m, d = self.stadium_at
        chunk = self.chunk(m, 1)
        solid = chunk.surface("solid")
        centre = middle(field)
        count = 64

        def reach(ring, t):
            dx, dz = math.sin(t), -math.cos(t)
            best = 0.0
            for i in range(len(ring)):
                a, b = ring[i - 1], ring[i]
                ex, ez = b[0] - a[0], b[1] - a[1]
                det = dx * ez - dz * ex
                if abs(det) < 1e-9:
                    continue
                ax, az = a[0] - centre[0], a[1] - centre[1]
                far, along = (ax * ez - az * ex) / det, (ax * dz - az * dx) / det
                if 0 <= along <= 1 and far > best:
                    best = far
            return best
        rims = []
        for i in range(count):
            t = 2 * math.pi * i / count
            rims.append((math.sin(t), -math.cos(t), reach(field, t) + 5, reach(outer, t)))

        def at(i, r, y):
            dx, dz, r0, r1 = rims[i % count]
            q = r0 + (r1 - r0) * r
            return centre[0] + dx * q, y, centre[1] + dz * q
        surface = chunk.surface("ground")
        surface.flat(thin(field, 1.0), 0.05, L["grass"], (196, 206, 160), (0, 0, 0), 3.0)
        colours = ((196, 52, 48), (40, 120, 76), (222, 170, 50), (60, 96, 160))
        for i in range(count):
            j = i + 1
            if i % 8 == 0:
                continue  # gangways between the stands
            tall = 15.0 if (i // 8) % 2 == 0 else 11.0
            seat = colours[(i // 8) % 4]
            solid.slope(at(i, 0.0, 1.6), at(i, 0.8, tall), at(j, 0.8, tall), at(j, 0.0, 1.6), L["seats"], seat)
            solid.slope(at(i, 0.0, 0), at(i, 0.0, 1.6), at(j, 0.0, 1.6), at(j, 0.0, 0), L["concrete"], (210, 206, 196))
            solid.slope(at(j, 1.0, 0), at(j, 1.0, tall + 3), at(i, 1.0, tall + 3), at(i, 1.0, 0), L["flat_office"],
                        (222, 216, 204), uvs=((0, 1.4), (0, 0), (0.5, 0), (0.5, 1.4)))
            solid.slope(at(i, 0.8, tall), at(i, 1.0, tall + 3), at(j, 1.0, tall + 3), at(j, 0.8, tall), L["concrete"], (200, 196, 188))
            if (i // 8) % 2 == 0:
                for flip in (0, 1):
                    face = [at(i, 0.15, tall + 9), at(i, 1.05, tall + 6), at(j, 1.05, tall + 6), at(j, 0.15, tall + 9)]
                    solid.slope(*(face[::-1] if flip else face), L["tin"], (232, 234, 234))
                if i % 2:
                    p = at(i, 0.85, 0)
                    solid.box((p[0], p[2]), (0.25, 0.25), tall, tall + 6.6, 0, L["metal"], (220, 220, 216))
        for k in range(6):
            i = round((k + 0.5) * count / 6)
            x, _, z = at(i, 1.06, 0)
            dx, dz = rims[i][0], rims[i][1]
            chunk.part("floodlight", (x, 0, z), (-dz, dx), (-dx, -dz), (1, 1, 1), (214, 214, 210), (x, z, 0.0))
        self.landmarks.append({"name": "Sher-e-Bangla National Cricket Stadium", "at_m": round(m, 1),
                               "across_m": round(d, 1),
                               "distance_m": round(min(abs(self.line.locate(p, m, 400)[1] - MIDDLE) for p in outer), 1),
                               "height_m": 24.0, "tower_m": 46.0,
                               "spot": [round(centre[0], 1), round(centre[1], 1)]})

    def note_places(self, placed):
        names = {"Passport Bhaban": "Passport Bhaban", "Election Commission Bhaban": "Election Commission Bhaban",
                 "Ban Bhaban": "Forest Department (Ban Bhaban)", "BTRC": "Telecom regulator (BTRC)",
                 "Bureau of Statistics": "Bureau of Statistics", "Islamic Foundation": "Islamic Foundation"}
        for b in placed:
            name = b["tags"].get("name:en") or b["tags"].get("name", "")
            for key, title in names.items():
                if key in name:
                    self.landmarks.append({"name": title, "at_m": round(b["m"], 1), "across_m": round(b["d"], 1),
                                           "distance_m": round(b["gap"], 1), "height_m": round(b["top"], 1),
                                           "height_mapped": not b["estimated"],
                                           "spot": [round(b["box"][0][0], 1), round(b["box"][0][1], 1)]})


def view_report(city, placed):
    """How much of each landmark shows above the buildings in front, seen from the track."""
    grid = Grid(60.0)
    for b in placed:
        if b["shape"] == "block":
            grid.add(b["ring"], b)
    eye = 14.6
    for place in city.landmarks:
        if "spot" not in place:
            continue
        goal = place["spot"]
        best = (0.0, None)
        seen = total = 0
        for i in range(-40, 41):
            m = place["at_m"] + i * 10
            if not 140 <= m <= 5300:
                continue
            p = city.line.at(m, 0.0)
            far = math.dist(p, goal)
            slope = -1.0
            steps = int(far / 4)
            for k in range(3, steps - int(12 / 4)):
                t = k / steps
                q = (p[0] + (goal[0] - p[0]) * t, p[1] + (goal[1] - p[1]) * t)
                for b in grid.near([q]):
                    if b["top"] > eye and b["box"][0] != tuple(goal) and inside(q, b["ring"]) and not inside(goal, b["ring"]):
                        slope = max(slope, (b["top"] + 0.9 - eye) / (t * far))
            show = place.get("tower_m", place["height_m"]) - (eye + slope * far)
            total += 1
            if show > 2:
                seen += 1
            if show > best[0]:
                best = (show, m)
        place["seen_share"] = round(seen / max(total, 1), 2)
        place["best_view_m"] = best[1]
        place["best_shows_m"] = round(min(best[0], place.get("tower_m", place["height_m"])), 1)
        del place["spot"]


def check(layout, placed, city):
    """Stops the build when a building stands too close to the track."""
    least = {"station": 1e9, "line": 1e9}
    for b in placed:
        if b["gap"] > 60:
            continue
        ring = b["ring"]
        for i, p in enumerate(ring):
            q = ring[i - 1]
            for k in range(1 + int(math.dist(p, q))):
                t = k / (1 + int(math.dist(p, q)))
                m, d = layout.game.locate((p[0] + (q[0] - p[0]) * t, p[1] + (q[1] - p[1]) * t), b["m"], 150)
                need = layout.clearance(m)
                gap = side_gap(d)
                key = "station" if need > 10 else "line"
                least[key] = min(least[key], gap)
                if gap < need - 0.05:
                    raise SystemExit("building %d is %.2f m from the track at %.0f m" % (b["id"], gap, m))
    return {k: round(v, 2) for k, v in least.items()}


def write(city, header, path):
    blocks, chunks = [], []
    at = 0
    kinds = sorted({k for c in city.chunks.values() for k in c.parts})

    def add(data):
        nonlocal at
        packed = zlib.compress(data, 9)
        blocks.append(packed)
        at += len(packed)
        return [at - len(packed), len(packed), len(data)]
    for key in sorted(city.chunks):
        c = city.chunks[key]
        item = {"from_m": c.from_m, "side": c.side, "origin": list(c.origin), "surfaces": {}, "parts": []}
        for name in sorted(c.surfaces):
            s = c.surfaces[name]
            if s.quads:
                item["surfaces"][name] = {"quads": s.quads, "block": add(s.blob())}
        for kind in sorted(c.parts):
            values = array.array("f", (round(v, 4) for v in c.parts[kind]))
            item["parts"].append({"kind": kinds.index(kind), "count": len(values) // 20, "block": add(values.tobytes())})
        chunks.append(item)
    header.update({"chunk_m": CHUNK_M, "kinds": kinds, "chunks": chunks, "stats": dict(sorted(city.stats.items())),
                   "landmarks": city.landmarks})
    text = json.dumps(header, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
    text += b" " * (-len(text) % 4)
    path.write_bytes(b"MCC1" + struct.pack("<I", len(text)) + text + b"".join(blocks))


def build(cache, path):
    route_text = (ROOT / "data" / "route.json").read_text(encoding="utf-8")
    route = json.loads(route_text)
    raw = json.loads((ROOT / "tools" / "osm_line6_raw.json").read_text(encoding="utf-8"))
    layout = Layout(route, raw)
    nodes, ways, relations = read_cache(cache)
    city = City(layout, nodes, ways, relations)
    outer, field = city.stadium_rings()
    circle_s, circle_d = layout.real.locate(middle([layout.real.flat(nodes[i]) for i in ways[24787810]["nodes"]]))
    circle = (layout.chainage(circle_s), MIDDLE)
    plaza = [(layout.game.at(circle[0], MIDDLE)[0] + 28 * math.cos(t / 12 * math.pi),
              layout.game.at(circle[0], MIDDLE)[1] + 28 * math.sin(t / 12 * math.pi)) for t in range(24)]
    placed, grid, count = place_buildings(layout, nodes, ways, relations, [outer, plaza])
    least = check(layout, placed, city)
    city.roads = city.read_roads()
    city.add_buildings(placed, grid)
    city.add_roads(city.roads)
    city.add_avenue(circle)
    water, green, woods = city.read_areas()
    city.add_ground(placed, [r for _, r in green + woods])
    city.add_water(water)
    city.add_furniture(circle)
    city.add_trees(grid, water, green, woods, circle)
    city.add_circle(circle)
    city.add_stadium(outer, field)
    city.note_places(placed)
    view_report(city, placed)
    mapped = sum(not b["estimated"] for b in placed)
    header = {
        "credit": "© OpenStreetMap contributors, ODbL",
        "credit_url": "https://www.openstreetmap.org/copyright",
        "note": "Building outlines, streets and water are map data. Heights are mapped for a few buildings and"
                " estimated for the rest. Colours, windows, signs, trees, wires and roof objects are invented.",
        "route": {"length": route["total_length_m"], "stops": [s["stop_m"] for s in route["stations"]],
                  "curvature": route["curvature"]},
        "buildings": count, "heights_mapped": mapped, "heights_estimated": len(placed) - mapped,
        "nearest_m": least,
    }
    write(city, header, path)
    return header


def main():
    if len(sys.argv) not in (2, 3):
        raise SystemExit(__doc__)
    path = Path(sys.argv[2]) if len(sys.argv) > 2 else OUT
    header = build(sys.argv[1], path)
    for key in ("buildings", "heights_mapped", "heights_estimated", "nearest_m", "stats"):
        print(key, json.dumps(header[key]))
    for place in header["landmarks"]:
        print(json.dumps(place))
    quads = Counter()
    for c in header["chunks"]:
        for name, s in c["surfaces"].items():
            quads[name] += s["quads"]
    print("quads", dict(quads))
    print("%s: %.1f MB" % (path, path.stat().st_size / 1e6))


if __name__ == "__main__":
    main()
