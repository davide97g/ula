"""Pick the taggable walls of Le Alte -> data/tag_spots.json (scripts/ula/tags.gd).
Street-facing walls >= 6 m long, at least 85 m apart, more of them near the heart of the
neighbourhood (Piazza San Paolo), none farther than the playable square.

    python3 -I tools/map/build_tags.py
"""
import json
import math
import random
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
import build_places as B  # noqa: E402

N = 30
MIN_GAP = 85.0


def main():
    buildings, roads = B.load_tiles()
    rgrid = B.Grid(roads, lambda r: B.cells_of(r["pts"]))
    rng = random.Random(36075)
    cands = []
    for b in buildings:
        poly = b["pts"]
        h = float(b.get("height") or 7.0)
        if h < 4.0:
            continue
        cx = sum(q[0] for q in poly) / len(poly)
        cz = sum(q[1] for q in poly) / len(poly)
        if abs(cx) > 1450 or abs(cz) > 1450:
            continue
        for i in range(len(poly)):
            a, c = poly[i], poly[(i + 1) % len(poly)]
            L = math.hypot(c[0] - a[0], c[1] - a[1])
            if L < 6.0:
                continue
            m = ((a[0] + c[0]) / 2, (a[1] + c[1]) / 2)
            nx, nz = (c[1] - a[1]) / L, -(c[0] - a[0]) / L
            if (m[0] - cx) * nx + (m[1] - cz) * nz < 0:
                nx, nz = -nx, -nz
            rd, rq, r = B.nearest_road((m[0] + nx * 2, m[1] + nz * 2), rgrid)
            if rq is None or rd > 9.0:
                continue
            d0 = math.hypot(m[0], m[1])
            score = rng.random() * 0.6 + max(0.0, 1.0 - d0 / 1500.0) + (0.25 if r.get("name") else 0.0)
            cands.append((score, m, nx, nz, L, r.get("name") or "", b["id"]))
    cands.sort(key=lambda c: -c[0])
    spots = []
    for sc, m, nx, nz, L, street, bid in cands:
        if any(math.hypot(m[0] - s["x"], m[1] - s["z"]) < MIN_GAP for s in spots):
            continue
        spots.append({"id": "t%02d" % len(spots), "x": round(m[0], 2), "z": round(m[1], 2), "nx": round(nx, 4),
                      "nz": round(nz, 4), "w": round(min(L * 0.7, 5.0), 2), "street": street, "building": bid})
        if len(spots) >= N:
            break
    json.dump({"spots": spots}, open(B.ROOT / "data" / "tag_spots.json", "w"), ensure_ascii=False, indent=1)
    print("tag spots:", len(spots), "max dist %.0f m" % max(math.hypot(s["x"], s["z"]) for s in spots))


if __name__ == "__main__":
    main()
