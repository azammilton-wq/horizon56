#!/usr/bin/env python3
"""Build data/route.json from the OpenStreetMap extract of Dhaka MRT Line 6.

Usage: python3 tools/route/make_route.py [raw.json] [route.json]

Method
1. Chain the relation's subway ways and keep one track, Uttara North to Agargaon.
2. Turn the line into heading against distance and smooth it a little.
3. In each section between stations, keep the turns of TURN_MIN_DEG or more. Smaller
   back-and-forth changes are mapping jitter and are dropped.
4. Lay the same turns, in the same order, in the shorter game section. Turns stay
   outside the platforms, start and end with an easing (curvature changes linearly) and
   respect a minimum radius. If they do not fit, the bends between the two stations are
   made shallower by one common factor. Station headings always stay the real ones.

Game axes are true compass directions: +X east, -Z north, +Y up, metres. Chainage 0 is at
x = 0, z = 0. Headings are compass degrees: 0 north, 90 east, 180 south. A positive
curvature turns right.

The output is deterministic. Only the Python standard library is needed.
"""
import json
import math
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
RAW = ROOT / "tools" / "osm_line6_raw.json"
OUT = ROOT / "data" / "route.json"

FIRST, LAST = "Uttara North", "Agargaon"
FIRST_STOP_M = 200.0
SECTIONS_M = [520, 700, 1200, 450, 570, 520, 480, 660]
END_MARGIN_M = 200.0
TRAIN_M = 119.0
PLATFORM_M = 130.0
PLATFORM_AHEAD_M = (PLATFORM_M - TRAIN_M) / 2  # platform beyond the stopped train front
RAIL_HEIGHT_M = 12.0

DEFAULT_KMH = 80
FAST_KMH = 100
FAST_SECTION = 2  # Uttara South to Pallabi

STEP_M = 2.0  # every curvature breakpoint is a multiple of this
SMOOTH_SIGMA_M = 20.0
TURN_MIN_DEG = 5.0
STATION_AVERAGE_M = 60.0
STRAIGHT_MARGIN_M = 12.0  # straight track kept beyond each platform end
FILL_MAX = 0.94  # largest share of the free length that turns may use
RADIUS_M = {DEFAULT_KMH: 300.0, FAST_KMH: 500.0}
EASING_M = {DEFAULT_KMH: 40.0, FAST_KMH: 50.0}
EARTH_M = 6371008.8


def read_track(raw):
    """Return [(x_east, z_south, tags, lat, lon)] along the relation's ways."""
    items = {(e["type"], e["id"]): e for e in raw["elements"]}
    relation = next(e for e in raw["elements"] if e["type"] == "relation")
    ids = []
    for member in relation["members"]:
        if member["type"] != "way":
            continue
        nodes = items["way", member["ref"]]["nodes"]
        if ids and nodes[0] != ids[-1]:
            nodes = nodes[::-1]
        if ids and nodes[0] != ids[-1]:
            raise SystemExit("way %s does not join the track" % member["ref"])
        ids += nodes[1:] if ids else nodes
    nodes = [items["node", i] for i in ids]
    names = [n.get("tags", {}).get("name:en") for n in nodes]
    nodes = nodes[names.index(FIRST):]
    lat0 = math.radians(sum(n["lat"] for n in nodes) / len(nodes))
    lon0 = nodes[0]["lon"]
    return [(math.radians(n["lon"] - lon0) * math.cos(lat0) * EARTH_M,
             -math.radians(n["lat"] - nodes[0]["lat"]) * EARTH_M,
             n.get("tags", {}), n["lat"], n["lon"]) for n in nodes]


def heading_profile(points):
    """Return (heading in degrees for every metre, smoothed; distance of every point)."""
    dist, heads = [0.0], []
    for a, b in zip(points, points[1:]):
        dist.append(dist[-1] + math.hypot(b[0] - a[0], b[1] - a[1]))
        h = math.degrees(math.atan2(b[0] - a[0], -(b[1] - a[1]))) % 360
        if heads:
            h += 360 * round((heads[-1] - h) / 360)
        heads.append(h)
    raw, seg = [], 0
    for m in range(int(dist[-1])):
        while m + 0.5 >= dist[seg + 1]:
            seg += 1
        raw.append(heads[seg])
    reach = int(3 * SMOOTH_SIGMA_M)
    kernel = [math.exp(-0.5 * (k / SMOOTH_SIGMA_M) ** 2) for k in range(-reach, reach + 1)]
    total = sum(kernel)
    last = len(raw) - 1
    smooth = [sum(w * raw[min(max(m + k - reach, 0), last)] for k, w in enumerate(kernel)) / total
              for m in range(len(raw))]
    return smooth, dist


def find_turns(heads, start, end, h0, h1):
    """Split a section into turns. Return pivot headings and [(centre, length)] of each turn."""
    pivots, places = [h0], [start]
    best, best_m, sign = h0, start, 0
    for m in range(start, end):
        h = heads[m]
        if sign == 0:
            if abs(h - h0) >= TURN_MIN_DEG:
                sign = 1 if h > h0 else -1
                best, best_m = h, m
        elif (h - best) * sign > 0:
            best, best_m = h, m
        elif (best - h) * sign >= TURN_MIN_DEG:
            pivots.append(best)
            places.append(best_m)
            sign, best, best_m = -sign, h, m
    pivots.append(h1)
    places.append(end)
    extents = []
    for i in range(len(pivots) - 1):
        a, b = pivots[i], pivots[i + 1]
        marks = []
        for share in (0.1, 0.5, 0.9):
            goal = a + (b - a) * share
            marks.append(next((m for m in range(places[i], places[i + 1])
                               if (heads[m] - goal) * (b - a) >= 0), places[i + 1]))
        extents.append((marks[1], (marks[2] - marks[0]) / 0.8))
    return pivots, extents


def snap(value):
    return round(value / STEP_M) * STEP_M


def lay_turns(pivots, extents, real_a, real_b, game_a, game_b, lo, hi, radius, easing):
    """Return ([(start, width, angle)], share of the real bend kept)."""
    count = len(pivots) - 1
    room = (hi - lo) * FILL_MAX

    def angles(share):
        flat = [pivots[0] + (pivots[-1] - pivots[0]) * i / count for i in range(count + 1)]
        bent = [f + (p - f) * share for f, p in zip(flat, pivots)]
        return [b - a for a, b in zip(bent, bent[1:])]

    def least(angle):
        return max(2 * easing, radius * abs(math.radians(angle)) + easing) + 2 * STEP_M

    share = 1.0
    while sum(least(a) for a in angles(share)) > room and share > 0:
        share = round(share - 0.01, 2)
    turns = angles(share)
    smallest = [least(a) for a in turns]
    scale = (game_b - game_a) / (real_b - real_a)
    wanted = [max(s, e[1] * scale) for s, e in zip(smallest, extents)]
    extra = sum(wanted) - sum(smallest)
    ease = min(1.0, (room - sum(smallest)) / extra) if extra > 0 else 0.0
    widths = [math.ceil((s + (w - s) * ease - 1e-9) / STEP_M) * STEP_M
              for s, w in zip(smallest, wanted)]
    starts = [snap(game_a + (e[0] - real_a) * scale - w / 2) for e, w in zip(extents, widths)]
    edge = lo
    for i, w in enumerate(widths):
        starts[i] = max(starts[i], edge)
        edge = starts[i] + w
    edge = hi
    for i in reversed(range(count)):
        starts[i] = min(starts[i], edge - widths[i])
        edge = starts[i]
    if starts[0] < lo:
        raise SystemExit("turns do not fit between %s and %s" % (lo, hi))
    return list(zip(starts, widths, turns)), share


def build(raw):
    points = read_track(raw)
    heads, dist = heading_profile(points)
    stations = []
    for i, p in enumerate(points):
        if p[2].get("railway") == "stop":
            stations.append((i, p))
        if p[2].get("name:en") == LAST:
            break
    if len(stations) != len(SECTIONS_M) + 1:
        raise SystemExit("expected %d stations, found %d" % (len(SECTIONS_M) + 1, len(stations)))

    out_stations, stop = [], FIRST_STOP_M
    for n, (i, p) in enumerate(stations):
        if n:
            stop += SECTIONS_M[n - 1]
        near = heads[max(0, int(dist[i] - STATION_AVERAGE_M)):int(dist[i] + STATION_AVERAGE_M)]
        out_stations.append({
            "id": n + 1, "name_en": p[2]["name:en"], "name_bn": p[2]["name"], "stop_m": stop,
            "platform_start_m": stop + PLATFORM_AHEAD_M - PLATFORM_M,
            "platform_end_m": stop + PLATFORM_AHEAD_M,
            "heading_deg": round(sum(near) / len(near), 2),
            "lat": p[3], "lon": p[4], "real_m": round(dist[i], 1)})
    # The curve just after Uttara North must not turn its platform.
    out_stations[0]["heading_deg"] = round(heads[0], 2)

    curvature, report = [[0.0, 0.0]], []
    heading = out_stations[0]["heading_deg"]
    for n, (a, b) in enumerate(zip(out_stations, out_stations[1:])):
        kmh = FAST_KMH if n == FAST_SECTION else DEFAULT_KMH
        easing = EASING_M[kmh]
        lo = math.ceil((a["platform_end_m"] + STRAIGHT_MARGIN_M) / STEP_M) * STEP_M
        hi = math.floor((b["platform_start_m"] - STRAIGHT_MARGIN_M) / STEP_M) * STEP_M
        pivots, extents = find_turns(heads, int(a["real_m"]), int(b["real_m"]),
                                     heading, b["heading_deg"])
        if len(pivots) == 2 and abs(pivots[1] - pivots[0]) < 1.0:
            continue  # straight; the small rest is made up in the next turn
        half = TRAIN_M / 2
        turns, share = lay_turns(pivots, extents, a["real_m"], b["real_m"], a["stop_m"] - half,
                                 b["stop_m"] - half, lo, hi, RADIUS_M[kmh], easing)
        for start, width, angle in turns:
            k = round(math.radians(angle) / (width - easing), 9)
            for m, value in ((start, 0.0), (start + easing, k),
                             (start + width - easing, k), (start + width, 0.0)):
                if m == curvature[-1][0]:
                    if value != curvature[-1][1]:
                        raise SystemExit("curvature jump at %s" % m)
                else:
                    curvature.append([m, value])
            heading += math.degrees(k * (width - easing))
            report.append("%-13s %6.0f to %6.0f m  %+6.1f deg  radius %5.0f m  bend kept %3.0f%%" % (
                a["name_en"], start, start + width, angle, 1 / abs(k), share * 100))
    total = stop + END_MARGIN_M
    curvature.append([total, 0.0])

    fast_a, fast_b = out_stations[FAST_SECTION], out_stations[FAST_SECTION + 1]
    route = {
        "credit": "© OpenStreetMap contributors, ODbL",
        "credit_url": "https://www.openstreetmap.org/copyright",
        "source": "OpenStreetMap relation 15060935, shortened by tools/route/make_route.py",
        "axes": "metres; +X east, -Z north, +Y up; chainage 0 at x 0, z 0; heading in compass"
                " degrees; positive curvature turns right",
        "total_length_m": total,
        "rail_height_m": RAIL_HEIGHT_M,
        "start_heading_deg": out_stations[0]["heading_deg"],
        "step_m": STEP_M,
        "stations": out_stations,
        "limits": [{"at_m": 0.0, "kmh": DEFAULT_KMH},
                   {"at_m": fast_a["platform_end_m"], "kmh": FAST_KMH},
                   {"at_m": fast_b["platform_start_m"], "kmh": DEFAULT_KMH}],
        "curvature": curvature,
    }
    return route, report


def write(route, path):
    """One line per list entry, so that changes are easy to compare."""
    lines = []
    for key, value in route.items():
        if isinstance(value, list):
            rows = ",\n".join("    " + json.dumps(v, ensure_ascii=False) for v in value)
            lines.append("  %s: [\n%s\n  ]" % (json.dumps(key), rows))
        else:
            lines.append("  %s: %s" % (json.dumps(key), json.dumps(value, ensure_ascii=False)))
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text("{\n" + ",\n".join(lines) + "\n}\n", encoding="utf-8")


def main():
    source = Path(sys.argv[1]) if len(sys.argv) > 1 else RAW
    target = Path(sys.argv[2]) if len(sys.argv) > 2 else OUT
    route, report = build(json.loads(source.read_text(encoding="utf-8")))
    write(route, target)
    print("\n".join(report))
    print("%s: %.0f m, %d stations" % (target, route["total_length_m"], len(route["stations"])))


if __name__ == "__main__":
    main()
