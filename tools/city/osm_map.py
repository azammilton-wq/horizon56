"""Reads the cached OpenStreetMap boxes and lays the surroundings along the shorter game line.

Every place is described by its distance along the real line (s) and across it (d, positive
to the right of a train going to Agargaon). Around each station s is kept as it is, metre
for metre, up to half way to the next game station. What lies further out than that, between
two stations, is left out. d is kept too, apart from the small push that clears the viaduct.

Only the Python standard library is needed.
"""
import json
import math
import random
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools" / "route"))
import make_route  # noqa: E402

TRACK_SPACING = 4.4
MIDDLE = TRACK_SPACING / 2
CLEAR_STATION_M = 14.0  # from the nearer track centreline
CLEAR_LINE_M = 9.0
CLEAR_EXTRA_M = 1.05  # room for awnings, sunshades and sign boards
STATION_MARGIN_M = 14.0  # the station clearance also covers this much beyond a platform
STATION_EASE_M = 25.0
PUSH_M = {-1: 3.6, 1: 2.4}  # typical push beside a station
PUSH_FALL_M = 90.0
MAX_EXTRA_PUSH_M = 5.0
BEFORE_M, AFTER_M = 700.0, 1100.0
SIDE_M = 1000.0
EARTH_M = 6371008.8


class Line:
    """The game line: the same integration as RouteData in track/route_data.gd."""

    def __init__(self, route):
        self.step = route["step_m"]
        self.total = route["total_length_m"]
        breaks = route["curvature"]
        count = round(self.total / self.step) + 1
        at, curve = 0, []
        for i in range(count):
            m = i * self.step
            while at < len(breaks) - 2 and m >= breaks[at + 1][0]:
                at += 1
            a, b = breaks[at], breaks[at + 1]
            curve.append(a[1] + (b[1] - a[1]) * (m - a[0]) / (b[0] - a[0]))
        h, x, z = math.radians(route["start_heading_deg"]), 0.0, 0.0
        self.points = [(x, z, h)]
        for i in range(count - 1):
            k0, k1 = curve[i], curve[i + 1]
            h1 = h + self.step * 0.5 * (k0 + k1)
            half = h + self.step * (0.375 * k0 + 0.125 * k1)
            x += self.step / 6 * (math.sin(h) + 4 * math.sin(half) + math.sin(h1))
            z -= self.step / 6 * (math.cos(h) + 4 * math.cos(half) + math.cos(h1))
            h = h1
            self.points.append((x, z, h))
        self.curve = curve

    def frame(self, m):
        inside_m = min(max(m, 0.0), self.total)
        i = min(int(inside_m / self.step), len(self.points) - 2)
        t = inside_m / self.step - i
        a, b = self.points[i], self.points[i + 1]
        beyond = m - inside_m
        h = a[2] + (b[2] - a[2]) * t
        return (a[0] + (b[0] - a[0]) * t + beyond * math.sin(h),
                a[1] + (b[1] - a[1]) * t - beyond * math.cos(h), h)

    def curved(self, m):
        return 0 < m < self.total and \
            abs(self.curve[min(int(m / self.step), len(self.curve) - 1)]) > 1e-7

    def at(self, m, d):
        x, z, h = self.frame(m)
        return x + d * math.cos(h), z + d * math.sin(h)

    def locate(self, p, near=None, reach=60.0):
        """(chainage, d) of a point. Searches everywhere, or within `reach` of `near`."""
        lo, hi = 0, len(self.points) - 1
        if near is not None:
            lo = max(0, min(hi - 1, int((near - reach) / self.step)))
            hi = max(1, min(hi, int((near + reach) / self.step)))
        stride = 1 if hi - lo < 80 else 20
        best = min(range(lo, hi + 1, stride), key=lambda i: math.dist(p, self.points[i][:2]))
        if stride > 1:
            best = min(range(max(lo, best - 20), min(hi, best + 20) + 1),
                       key=lambda i: math.dist(p, self.points[i][:2]))
        x, z, h = self.points[best]
        dx, dz = p[0] - x, p[1] - z
        return (best * self.step + dx * math.sin(h) - dz * math.cos(h),
                dx * math.cos(h) + dz * math.sin(h))


class RealLine:
    """The mapped line, in metres from Uttara North."""

    def __init__(self, raw):
        points = make_route.read_track(raw)
        self.points = [(p[0], p[1]) for p in points]
        self.heads, self.dist = make_route.heading_profile(points)
        first = points[0]
        self.lat0, self.lon0 = first[3], first[4]
        self.shrink = math.cos(math.radians(sum(p[3] for p in points) / len(points)))
        self.last = 0
        while self.dist[self.last] < 12500 and self.last < len(points) - 1:
            self.last += 1

    def flat(self, node):
        return (math.radians(node["lon"] - self.lon0) * self.shrink * EARTH_M,
                -math.radians(node["lat"] - self.lat0) * EARTH_M)

    def locate(self, p):
        best = (1e18, 0, 0)
        for i in range(self.last):
            a, b = self.points[i], self.points[i + 1]
            dx, dz = b[0] - a[0], b[1] - a[1]
            size = dx * dx + dz * dz
            if size == 0:
                continue
            t = ((p[0] - a[0]) * dx + (p[1] - a[1]) * dz) / size
            if i > 0:
                t = max(0.0, t)
            t = min(1.0, t)
            gap = (p[0] - a[0] - t * dx) ** 2 + (p[1] - a[1] - t * dz) ** 2
            if gap < best[0]:
                side = 1 if dx * (p[1] - a[1]) - dz * (p[0] - a[0]) > 0 else -1
                best = (gap, self.dist[i] + t * math.sqrt(size), side)
        return best[1], math.sqrt(best[0]) * best[2]

    def heading(self, s):
        return math.radians(self.heads[min(max(int(s), 0), len(self.heads) - 1)])


class Layout:
    """Moves places from the real line to the game line."""

    def __init__(self, route, raw):
        self.game = Line(route)
        self.real = RealLine(raw)
        self.stations = route["stations"]
        self.real_mid = [s["real_m"] for s in self.stations]
        self.game_mid = [(s["platform_start_m"] + s["platform_end_m"]) / 2 for s in self.stations]
        n = len(self.stations)
        self.reach = []
        for i in range(n):
            back = (self.game_mid[i] - self.game_mid[i - 1]) / 2 if i else BEFORE_M
            ahead = (self.game_mid[i + 1] - self.game_mid[i]) / 2 if i < n - 1 else AFTER_M
            self.reach.append((back, ahead))

    def station_of(self, s):
        return min(range(len(self.real_mid)), key=lambda i: abs(s - self.real_mid[i]))

    def chainage(self, s, station=None, clamp=False):
        """Game chainage, or None when the place is left out."""
        i = self.station_of(s) if station is None else station
        by = s - self.real_mid[i]
        back, ahead = self.reach[i]
        if clamp:
            by = min(max(by, -back), ahead)
        elif by < -back or by > ahead:
            return None
        return self.game_mid[i] + by

    def _station_gap(self, m):
        return min(max(s["platform_start_m"] - m, m - s["platform_end_m"]) for s in self.stations)

    def station_weight(self, m):
        """1 beside a station, 0 well away from one."""
        t = min(max((self._station_gap(m) - STATION_MARGIN_M) / STATION_EASE_M, 0.0), 1.0)
        return 1 - t * t * (3 - 2 * t)

    def clearance(self, m):
        return CLEAR_STATION_M if self._station_gap(m) < STATION_MARGIN_M else CLEAR_LINE_M

    def push(self, m, d):
        side = -1 if d < MIDDLE else 1
        return side * PUSH_M[side] * self.station_weight(m) * math.exp(-abs(d) / PUSH_FALL_M)

    def move(self, p, station=None, clamp=False):
        """A flat real point to (chainage, d) in the game, or None."""
        s, d = self.real.locate(p)
        m = self.chainage(s, station, clamp)
        return None if m is None else (m, d + self.push(m, d))


def side_gap(d):
    """Distance across from the nearer track centreline."""
    return -d if d < MIDDLE else d - TRACK_SPACING


def read_cache(folder):
    nodes, ways, relations = {}, {}, {}
    files = sorted(Path(folder).glob("map_*.json"))
    if not files:
        raise SystemExit("no map boxes in %s, run fetch_osm.py first" % folder)
    kinds = {"node": nodes, "way": ways, "relation": relations}
    for path in files:
        for item in json.loads(path.read_text(encoding="utf-8"))["elements"]:
            kinds[item["type"]][item["id"]] = item
    return nodes, ways, relations


# --- Plane geometry -------------------------------------------------------------------

def area(ring):
    return sum(a[0] * b[1] - b[0] * a[1] for a, b in zip(ring, ring[1:] + ring[:1])) / 2


def middle(ring):
    size = area(ring)
    if abs(size) < 1e-6:
        return sum(p[0] for p in ring) / len(ring), sum(p[1] for p in ring) / len(ring)
    x = z = 0.0
    for a, b in zip(ring, ring[1:] + ring[:1]):
        k = a[0] * b[1] - b[0] * a[1]
        x += (a[0] + b[0]) * k
        z += (a[1] + b[1]) * k
    return x / (6 * size), z / (6 * size)


def inside(p, ring):
    hit = False
    j = len(ring) - 1
    for i in range(len(ring)):
        a, b = ring[i], ring[j]
        if (a[1] > p[1]) != (b[1] > p[1]) and \
                p[0] < (b[0] - a[0]) * (p[1] - a[1]) / (b[1] - a[1]) + a[0]:
            hit = not hit
        j = i
    return hit


def cross(o, a, b):
    return (a[0] - o[0]) * (b[1] - o[1]) - (a[1] - o[1]) * (b[0] - o[0])


def meet(a, b, c, d):
    return cross(a, b, c) * cross(a, b, d) < 0 and cross(c, d, a) * cross(c, d, b) < 0


def overlap(p, q):
    if inside(p[0], q) or inside(q[0], p):
        return True
    return any(meet(p[i - 1], p[i], q[j - 1], q[j]) for i in range(len(p)) for j in range(len(q)))


def shrink(ring, share):
    x, z = middle(ring)
    return [(x + (p[0] - x) * share, z + (p[1] - z) * share) for p in ring]


def thin(ring, tolerance):
    """Drops corners that hardly change the outline. Keeps at least a triangle."""
    ring = list(ring)
    while len(ring) > 3:
        gaps = []
        for i in range(len(ring)):
            a, p, b = ring[i - 1], ring[i], ring[(i + 1) % len(ring)]
            base = math.dist(a, b)
            gaps.append((abs(cross(a, b, p)) / base if base > 1e-6 else 0.0, i))
        gap, i = min(gaps)
        if gap > tolerance:
            break
        del ring[i]
    return ring


def hull(points):
    points = sorted(set(points))
    if len(points) < 3:
        return points
    rows = []
    for walk in (points, points[::-1]):
        row = []
        for p in walk:
            while len(row) > 1 and cross(row[-2], row[-1], p) <= 0:
                row.pop()
            row.append(p)
        rows.append(row[:-1])
    return rows[0] + rows[1]


def tight_box(ring):
    """Smallest rectangle around a ring: (centre, long axis angle, half length, half width)."""
    best = None
    outline = hull(ring)
    for a, b in zip(outline, outline[1:] + outline[:1]):
        angle = math.atan2(b[1] - a[1], b[0] - a[0])
        c, s = math.cos(angle), math.sin(angle)
        u = [p[0] * c + p[1] * s for p in outline]
        v = [p[1] * c - p[0] * s for p in outline]
        w, h = max(u) - min(u), max(v) - min(v)
        if best is None or w * h < best[0] - 1e-9:
            cu, cv = (max(u) + min(u)) / 2, (max(v) + min(v)) / 2
            best = (w * h, (cu * c - cv * s, cu * s + cv * c), angle, w / 2, h / 2)
    _, centre, angle, w, h = best
    return (centre, angle, w, h) if w >= h else (centre, angle + math.pi / 2, h, w)


def box_ring(centre, angle, w, h):
    c, s = math.cos(angle), math.sin(angle)
    return [(centre[0] + x * c - z * s, centre[1] + x * s + z * c)
            for x, z in ((-w, -h), (w, -h), (w, h), (-w, h))]


def triangles(ring):
    """Ear clipping. The ring runs with positive area; the triangles do too."""
    left = list(range(len(ring)))
    out = []
    while len(left) > 3:
        for k in range(len(left)):
            i, j, n = left[k - 1], left[k], left[(k + 1) % len(left)]
            a, b, c = ring[i], ring[j], ring[n]
            if cross(a, b, c) <= 1e-9:
                continue
            if any(cross(a, b, ring[q]) >= 0 and cross(b, c, ring[q]) >= 0 and cross(c, a, ring[q]) >= 0
                   for q in left if q not in (i, j, n)):
                continue
            out.append((a, b, c))
            del left[k]
            break
        else:  # a ring that crosses itself: use its hull
            outline = hull(ring)
            return [(outline[0], outline[i], outline[i + 1]) for i in range(1, len(outline) - 1)]
    out.append(tuple(ring[i] for i in left))
    return out


class Grid:
    def __init__(self, cell=30.0):
        self.cell = cell
        self.items = {}

    def keys(self, ring, margin=0.0):
        c = self.cell
        xs, zs = [p[0] for p in ring], [p[1] for p in ring]
        for i in range(math.floor((min(xs) - margin) / c), math.floor((max(xs) + margin) / c) + 1):
            for j in range(math.floor((min(zs) - margin) / c), math.floor((max(zs) + margin) / c) + 1):
                yield i, j

    def add(self, ring, item):
        for key in self.keys(ring):
            self.items.setdefault(key, []).append(item)

    def near(self, ring, margin=0.0):
        found, seen = [], set()
        for key in self.keys(ring, margin):
            for item in self.items.get(key, ()):
                if id(item) not in seen:
                    seen.add(id(item))
                    found.append(item)
        return found


# --- Buildings ------------------------------------------------------------------------

STOREY_M = 3.2
BANGLA_DIGITS = str.maketrans("০১২৩৪৫৬৭৮৯", "0123456789")


def mapped_levels(tags):
    text = tags.get("building:levels", "").translate(BANGLA_DIGITS).split(" ")[0].replace("th", "")
    if text.isdigit() and 0 < int(text) < 60:
        return int(text)
    try:
        metres = float(tags.get("height", "").replace("m", "").strip())
    except ValueError:
        return None
    return max(1, round(metres / STOREY_M)) if 2 <= metres < 200 else None


def guess_levels(rng, size, kind, front, open_land):
    """Storeys for a building without a mapped height. A guess, not data: footprint first,
    then more storeys on the avenue. The ranges follow the mapped buildings loosely."""
    if kind in ("shed", "roof", "garages", "hut", "container", "service"):
        return 1
    if kind in ("mosque", "temple"):
        return rng.choice((2, 2, 3, 4))
    if kind in ("school", "college", "kindergarten"):
        return rng.choice((3, 4, 5, 6))
    if size < 28:
        levels = 1 if rng.random() < 0.85 else 2
    elif size < 60:
        levels = rng.choice((1, 1, 1, 2, 2, 3, 4))
    elif size < 110:
        levels = rng.choice((1, 2, 3, 4, 5, 5, 6))
    elif size < 300:
        levels = rng.choice((3, 4, 5, 5, 6, 6, 6, 7, 7, 8))
    elif size < 900:
        levels = rng.choice((4, 5, 6, 6, 7, 8, 9, 10))
    else:
        levels = rng.choice((2, 3, 4, 4, 6, 8, 10))
    if kind == "apartments":
        levels = max(levels, rng.choice((6, 7, 8, 9)))
    if front and size > 60:
        levels = max(levels + rng.choice((0, 1, 1, 2)), rng.choice((3, 4, 4, 5)))
    if open_land and size < 400:
        levels = min(levels, rng.choice((1, 1, 2)))
    return levels


def closed_ring(way, nodes):
    ids = way["nodes"]
    if len(ids) < 4 or ids[0] != ids[-1] or any(i not in nodes for i in ids):
        return None
    return ids[:-1]


def read_buildings(layout, nodes, ways, relations):
    """All mapped outlines as (osm id, tags, flat ring)."""
    parts = {}
    for item in relations.values():
        tags = item.get("tags", {})
        if "building" in tags:
            for member in item["members"]:
                if member["type"] == "way" and member.get("role") != "inner":
                    parts[member["ref"]] = tags
    out = []
    for key in sorted(ways):
        tags = ways[key].get("tags", {})
        if "building" not in tags:
            if key not in parts:
                continue
            tags = parts[key]
        if tags["building"] in ("train_station", "no", "stadium"):
            continue
        ids = closed_ring(ways[key], nodes)
        if ids:
            out.append((key, tags, [layout.real.flat(nodes[i]) for i in ids]))
    return out


def place_buildings(layout, nodes, ways, relations, keep_out):
    """Buildings on the game line, nearest to the track first, and a count of what happened."""
    game = layout.game
    count = dict.fromkeys(("mapped", "left out between stations", "too far or too small",
                           "inside the clearance", "overlapping", "placed",
                           "pushed further than usual"), 0)
    found = []
    for key, tags, ring in read_buildings(layout, nodes, ways, relations):
        size = abs(area(ring))
        centre = middle(ring)
        s, d = layout.real.locate(centre)
        if not -BEFORE_M - 100 < s < layout.real_mid[-1] + AFTER_M:
            continue
        count["mapped"] += 1
        if abs(d) > SIDE_M or size < 9:
            count["too far or too small"] += 1
            continue
        m = layout.chainage(s)
        if m is None:
            count["left out between stations"] += 1
            continue
        turn = game.frame(m)[2] - layout.real.heading(s)
        c, k = math.cos(turn), math.sin(turn)
        at = game.at(m, d + layout.push(m, d))
        moved = [(at[0] + (p[0] - centre[0]) * c - (p[1] - centre[1]) * k,
                  at[1] + (p[0] - centre[0]) * k + (p[1] - centre[1]) * c) for p in ring]
        if area(moved) < 0:
            moved.reverse()
        moved = thin(moved, 0.35)
        spots = [game.locate(p, m, 200) for p in moved]
        station = layout.station_of(s)
        back, ahead = layout.reach[station]
        if min(q[0] for q in spots) < layout.game_mid[station] - back - 3 or \
                max(q[0] for q in spots) > layout.game_mid[station] + ahead + 3:
            count["left out between stations"] += 1
            continue
        side = -1 if d < MIDDLE else 1
        pushed = 0.0
        while abs(d) < 120:
            lack = 0.0
            for i, a in enumerate(moved):
                b = moved[i - 1]
                steps = 2 + int(math.dist(a, b) / 3)
                for j in range(steps):
                    mm, dd = game.locate((a[0] + (b[0] - a[0]) * j / steps, a[1] + (b[1] - a[1]) * j / steps), m, 200)
                    gap = -dd if side < 0 else dd - TRACK_SPACING
                    lack = max(lack, layout.clearance(mm) + CLEAR_EXTRA_M - gap)
            if lack <= 0:
                break
            pushed += lack + 0.1
            if pushed > MAX_EXTRA_PUSH_M:
                break
            h = game.frame(m)[2]
            by = side * (lack + 0.1)
            moved = [(p[0] + by * math.cos(h), p[1] + by * math.sin(h)) for p in moved]
        if pushed > MAX_EXTRA_PUSH_M:
            count["inside the clearance"] += 1
            continue
        if pushed:
            count["pushed further than usual"] += 1
            spots = [game.locate(p, m, 200) for p in moved]
        gap = min(side_gap(q[1]) for q in spots)
        found.append({"id": key, "tags": tags, "ring": moved, "m": m, "side": side, "gap": gap,
                      "size": size, "d": d, "s": s, "station": station})
    found.sort(key=lambda b: (b["gap"] > 40, round(b["gap"] / 15), -b["size"], b["id"]))
    grid, placed = Grid(), []
    for item in found:
        small = shrink(item["ring"], 0.88)
        if any(overlap(small, other["small"]) for other in grid.near(small)) or \
                any(overlap(small, ring) for ring in keep_out):
            count["overlapping"] += 1
            continue
        item["small"] = small
        grid.add(small, item)
        placed.append(item)
    for item in placed:
        rng = random.Random(item["id"])
        item["rng"] = rng
        item["open"] = item["station"] <= 2
        item["front"] = item["gap"] < 24 and not item["open"]
        levels = mapped_levels(item["tags"])
        item["estimated"] = levels is None
        guess = guess_levels(rng, item["size"], item["tags"]["building"], item["front"], item["open"])
        item["levels"] = guess if levels is None else levels
    count["placed"] = len(placed)
    return placed, grid, count
