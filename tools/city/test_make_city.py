#!/usr/bin/env python3
"""Checks that make_city.py gives the same bytes every time, and that data/city.bin is up to date.

    python3 tools/city/test_make_city.py <cache folder of fetch_osm.py>
"""
import os
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
KEPT = os.path.join(HERE, "..", "..", "data", "city.bin")


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    made = []
    with tempfile.TemporaryDirectory() as folder:
        for seed in ("1", "2"):
            out = os.path.join(folder, seed + ".bin")
            subprocess.run([sys.executable, os.path.join(HERE, "make_city.py"), sys.argv[1], out],
                           check=True, stdout=subprocess.DEVNULL, env=dict(os.environ, PYTHONHASHSEED=seed))
            with open(out, "rb") as file:
                made.append(file.read())
    with open(KEPT, "rb") as file:
        kept = file.read()
    results = [(made[0] == made[1], "two runs give the same bytes"),
               (made[0] == kept, "data/city.bin is what the generator makes now")]
    for ok, title in results:
        print("PASS" if ok else "FAIL", title)
    sys.exit(0 if all(ok for ok, _ in results) else 1)


main()
