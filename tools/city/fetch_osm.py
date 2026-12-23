#!/usr/bin/env python3
"""Download the OpenStreetMap surroundings of MRT Line 6, Uttara North to Agargaon.

Usage: python3 tools/city/fetch_osm.py <cache folder outside the repo>

Small boxes of about 500 m are read from the main OpenStreetMap API, two at a time, and
kept in the cache folder. Boxes already there are not asked for again. A box with more
than the 50,000 nodes the API allows is split in four.

Data: (c) OpenStreetMap contributors, ODbL, https://www.openstreetmap.org/copyright
Only the Python standard library is needed.
"""
import json
import math
import sys
import time
import urllib.error
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
API = "https://api.openstreetmap.org/api/0.6/map.json?bbox=%.5f,%.5f,%.5f,%.5f"
AGENT = "city-outline-fetch/1.0"
AT_ONCE = 2
CELL = 0.005  # degrees
SIDE_M = 1050.0  # either side of the line
BEYOND_M = 700.0  # past both end stations
TRIES = 5


def boxes():
    """Grid cells within SIDE_M of the line between the first and last station."""
    stations = json.loads((ROOT / "data" / "route.json").read_text(encoding="utf-8"))["stations"]
    points = [(s["lat"], s["lon"]) for s in stations]
    dense = []
    for a, b in zip(points, points[1:]):
        dense += [(a[0] + (b[0] - a[0]) * t / 20, a[1] + (b[1] - a[1]) * t / 20) for t in range(21)]
    beyond = BEYOND_M / 111195
    dense.append((points[0][0] + beyond, points[0][1] + beyond * 0.25))
    dense.append((points[-1][0] - beyond, points[-1][1] + beyond * 0.25))
    side_lat = SIDE_M / 111195
    side_lon = side_lat / math.cos(math.radians(points[0][0]))
    cells = set()
    for lat, lon in dense:
        for r in range(math.floor(lat / CELL), math.floor(lat / CELL) + 1):
            for c in range(math.floor((lon - side_lon) / CELL), math.floor((lon + side_lon) / CELL) + 1):
                cells.add((r, c))
    return [(c * CELL, r * CELL, (c + 1) * CELL, (r + 1) * CELL) for r, c in sorted(cells)]


def fetch(box, cache):
    path = cache / ("map_%.5f_%.5f_%.5f_%.5f.json" % box)
    split = path.with_suffix(".split")
    if path.exists():
        return 0
    if not split.exists():
        for turn in range(TRIES):
            try:
                request = urllib.request.Request(API % box, headers={"User-Agent": AGENT})
                with urllib.request.urlopen(request, timeout=120) as reply:
                    data = reply.read()
                json.loads(data)
                part = path.with_suffix(".part")
                part.write_bytes(data)
                part.rename(path)
                time.sleep(0.5)
                return 1
            except urllib.error.HTTPError as error:
                if error.code == 400:
                    split.touch()
                    break
                wait = 60 if error.code in (429, 509) else 5
            except (OSError, ValueError):
                wait = 5
            time.sleep(wait * (turn + 1))
        else:
            raise SystemExit("could not download " + path.name)
    w, s, e, n = box
    x, y = (w + e) / 2, (s + n) / 2
    return sum(fetch(b, cache) for b in ((w, s, x, y), (x, s, e, y), (w, y, x, n), (x, y, e, n)))


def main():
    if len(sys.argv) != 2:
        raise SystemExit(__doc__)
    cache = Path(sys.argv[1]).resolve()
    if ROOT == cache or ROOT in cache.parents:
        raise SystemExit("keep the cache outside the repository")
    cache.mkdir(parents=True, exist_ok=True)
    todo = boxes()
    with ThreadPoolExecutor(AT_ONCE) as pool:
        got = sum(pool.map(lambda b: fetch(b, cache), todo))
    size = sum(p.stat().st_size for p in cache.glob("map_*.json"))
    print("%d boxes, %d downloaded now, %.1f MB in the cache" % (len(todo), got, size / 1e6))


if __name__ == "__main__":
    main()
