"""Plot the road network of an area (debug aid for picking circuits): roads by class, names of
the major ones, buildings in grey, existing routes on top.

    python tools/map/plot_area.py LAT LON HALF_M out.png        (needs matplotlib)
"""
import json
import sys
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402

sys.path.insert(0, str(Path(__file__).parent))
import osmlib as L  # noqa: E402

W = {"trunk": 3.0, "primary": 2.6, "secondary": 2.2, "tertiary": 1.6, "unclassified": 0.9,
     "residential": 0.7, "service": 0.3, "pedestrian": 1.0, "living_street": 0.6}
C = {"trunk": "#c0392b", "primary": "#e67e22", "secondary": "#d4ac0d", "tertiary": "#27ae60",
     "pedestrian": "#8e44ad"}


def main():
    lat, lon, half, out = float(sys.argv[1]), float(sys.argv[2]), float(sys.argv[3]), sys.argv[4]
    cx, cz = L.proj(lat, lon)
    nodes, ways, _, _ = L.load()
    fig, ax = plt.subplots(figsize=(14, 14), dpi=90)
    named = {}
    for w in ways:
        t = w.get("tags", {})
        pts = [L.proj(*nodes[n]) for n in w["nodes"] if n in nodes]
        if not pts or all(abs(x - cx) > half or abs(z - cz) > half for x, z in pts):
            continue
        xs = [p[0] for p in pts]
        zs = [-p[1] for p in pts]
        if "building" in t:
            ax.fill(xs, zs, color="#cccccc", lw=0)
        hw = t.get("highway")
        if hw in W:
            ax.plot(xs, zs, color=C.get(hw, "#555555"), lw=W[hw])
            if hw in C and t.get("name"):
                named.setdefault(t["name"], []).append(pts[len(pts) // 2])
    for name, ps in named.items():
        x, z = ps[len(ps) // 2]
        if abs(x - cx) < half and abs(z - cz) < half:
            ax.text(x, -z, name, fontsize=7, color="#222")
    rj = L.ROOT / "data" / "map" / "routes.json"
    if rj.exists():
        for rid, r in json.loads(rj.read_text())["routes"].items():
            ax.plot([p[0] for p in r["pts"]], [-p[1] for p in r["pts"]], color="#0050ff", lw=2.2, alpha=0.6)
    ax.set_xlim(cx - half, cx + half)
    ax.set_ylim(-cz - half, -cz + half)
    ax.set_aspect("equal")
    ax.grid(True, lw=0.3)
    fig.tight_layout()
    fig.savefig(out)


if __name__ == "__main__":
    main()
