"""Compute the race routes on the real road graph and the set of 400 m map tiles they need.

    python3 -I tools/map/routes.py      # writes data/map/routes.json

Each route: waypoints (lat, lon) -> node path -> polyline in the corridor frame (x east,
z = -north metres around osmlib.ORIGIN), resampled every 4 m, plus the street name at each
sample (for the HUD). Tiles: every 400 m tile within BAND metres of any route.
"""
import json
import math
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
import osmlib as L  # noqa: E402

TILE = 400.0
BAND = 520.0
OUT = L.ROOT / "data" / "map" / "routes.json"

# kind: sprint (A -> B), circuit (closed loop: last waypoint = first), drag (straight), drift.
# kind: sprint (A -> B), circuit (closed loop), drag (straight slice of another route),
# drift (closed loop or point to point, scored on style). Waypoints (lat, lon) snap to major
# roads; "xz" waypoints are corridor metres (x, z) and snap to any road.
ROUTES = {
    "montecchio-vicenza": {
        "name": "Montecchio → Vicenza", "kind": "sprint", "town": "Montecchio · Altavilla · Creazzo · Vicenza",
        "desc": "Dal Duomo di San Vitale a piazza dei Signori: viale Europa, la Statale 11, la stazione, corso Palladio.",
        "waypoints": [(45.50525, 11.40935), (45.4990, 11.4200), (45.5100, 11.4480), (45.5200, 11.4780),
                      (45.5410, 11.5260), (45.5420, 11.5405), (45.5460, 11.5413), (45.5471, 11.5462)],
    },
    "circonvallazione": {
        "name": "Circonvallazione di Vicenza", "kind": "circuit", "town": "Vicenza",
        "desc": "L'anello attorno al centro storico: viale dei Cairoli, viale Rodolfi, viale Margherita, la stazione, viale Milano.",
        "xz": [(4700, -2300), (4720, -3040), (6080, -3150), (6130, -2500), (6050, -1950),
               (5300, -1840), (5130, -1870), (4850, -2050), (4700, -2300)],
    },
    "giro-montecchio": {
        "name": "Giro di Montecchio", "kind": "circuit", "town": "Montecchio Maggiore",
        "desc": "Sotto i castelli: via Lorenzoni, via De Gasperi, giù fino alla rotonda e indietro per viale Europa.",
        "xz": [(-5200, 2290), (-4750, 2170), (-4380, 2175), (-4350, 2400), (-4430, 2830), (-4800, 2690),
               (-5060, 2500), (-5200, 2290)],
    },
    "drag-tavernelle": {
        "name": "Drag delle Tavernelle", "kind": "drag", "town": "Altavilla Vicentina",
        "desc": "800 metri dritti sulla Statale 11 ad Altavilla. Cambio manuale, niente scuse.",
        "slice": ("montecchio-vicenza", 5280, 800),
    },
    "drag-olmo": {
        "name": "Drag di via Olmo", "kind": "drag", "town": "Creazzo",
        "desc": "Il rettilineo di via Olmo fino a Ponte Storto, verso Vicenza.",
        "slice": ("montecchio-vicenza", 8540, 800),
    },
    "drag-europa": {
        "name": "Drag di viale Europa", "kind": "drag", "town": "Montecchio Maggiore",
        "desc": "Viale Europa, dal centro di Montecchio verso Alte. Leggera curva a metà: tieni dritto.",
        "slice": ("montecchio-vicenza", 500, 800),
    },
    "drift-alte": {
        "name": "Zona di Alte Ceccato", "kind": "drift", "town": "Alte Ceccato",
        "desc": "Viale Trieste, le vie dei fiumi tra i capannoni e la provinciale: angoli secchi e rettilinei per ricaricare.",
        "xz": [(-3050, 3050), (-2750, 2850), (-2560, 3120), (-2880, 3360), (-3050, 3050)],
    },
    "drift-berico": {
        "name": "Tornanti del Berico", "kind": "drift", "town": "Vicenza · Monte Berico",
        "desc": "Viale Dante sale sul Monte Berico: curve a gomito sopra la città.",
        "xz": [(5880, -1698), (5960, -1600), (5800, -1400), (5450, -1100), (5380, -750)],
    },
}


ROAD_WIDTH = {"motorway": 12.0, "trunk": 10.0, "primary": 9.0, "secondary": 8.0, "tertiary": 7.0,
              "unclassified": 6.0, "residential": 6.0, "living_street": 5.0, "service": 4.0,
              "pedestrian": 6.0, "road": 6.0}


def way_width(t):
    hw = t.get("highway", "").replace("_link", "")
    w = ROAD_WIDTH.get(hw, 6.0)
    try:
        w = float(str(t.get("width", "")).split()[0])
    except (ValueError, IndexError):
        pass
    try:
        w = max(w, int(t.get("lanes", 0)) * 3.2)
    except ValueError:
        pass
    return w


def resample(pts, step):
    out = [pts[0]]
    carry = 0.0
    for a, b in zip(pts, pts[1:]):
        seg = math.dist(a, b)
        d = step - carry
        while d <= seg:
            t = d / seg
            out.append((a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t))
            d += step
        carry = seg - (d - step)
    if math.dist(out[-1], pts[-1]) > 0.5:
        out.append(pts[-1])
    return out


def main():
    nodes, ways, _, _ = L.load()
    g = L.road_graph(nodes, ways)
    wname = {w["id"]: w.get("tags", {}).get("name", "") for w in ways}
    wwidth = {w["id"]: way_width(w.get("tags", {})) for w in ways}
    wbridge = {w["id"]: w.get("tags", {}).get("bridge", "no") not in ("no", "") for w in ways}
    out = {"origin": {"lat": L.ORIGIN[0], "lon": L.ORIGIN[1]}, "tile": TILE, "routes": {}}
    tiles = set()
    for rid, r in ROUTES.items():
        if "slice" in r:
            continue
        wps = r.get("waypoints") or [L.unproj(x, z) for x, z in r["xz"]]
        path = L.route(nodes, g, wps, major_only=("waypoints" in r))
        raw = [L.proj(*nodes[n]) for n in path]
        # street name per raw vertex (way joining it to the next)
        names, widths, bridges = [], [], []
        for a, b in zip(path, path[1:]):
            wid = next((w for v, _, w in g[a] if v == b), None)
            names.append(wname.get(wid, ""))
            widths.append(wwidth.get(wid, 6.0))
            bridges.append(1 if wbridge.get(wid, False) else 0)
        names.append(names[-1])
        widths.append(widths[-1])
        bridges.append(0)
        pts = resample(raw, 4.0)
        # name per resampled point: nearest raw vertex index along the line
        cum = [0.0]
        for a, b in zip(raw, raw[1:]):
            cum.append(cum[-1] + math.dist(a, b))
        sn, sw, sb = [], [], []
        j = 0
        for i in range(len(pts)):
            s = i * 4.0
            while j + 1 < len(cum) and cum[j + 1] <= s:
                j += 1
            sn.append(names[j] or (sn[-1] if sn else ""))
            sw.append(widths[j])
            sb.append(bridges[j])
        length = L.polyline_length(pts)
        out["routes"][rid] = {k: r[k] for k in ("name", "kind", "desc", "town")} | {
            "closed": r["kind"] in ("circuit",) or (r["kind"] == "drift" and wps[0] == wps[-1]),
            "length": round(length, 1),
            "pts": [[round(x, 2), round(z, 2)] for x, z in pts],
            "streets": sn,
            "widths": sw,
            "bridges": sb,
        }
        for x, z in pts[::10]:
            for tx in range(math.floor((x - BAND) / TILE + 0.5), math.floor((x + BAND) / TILE + 0.5) + 1):
                for tz in range(math.floor((z - BAND) / TILE + 0.5), math.floor((z + BAND) / TILE + 0.5) + 1):
                    cx, cz = tx * TILE, tz * TILE
                    dx = max(abs(x - cx) - TILE / 2, 0)
                    dz = max(abs(z - cz) - TILE / 2, 0)
                    if math.hypot(dx, dz) <= BAND:
                        tiles.add((tx, tz))
        print(f"{rid}: {length / 1000:.2f} km, {len(pts)} samples")
    for rid, r in ROUTES.items():
        if "slice" not in r:
            continue
        src, s0, ln = r["slice"]
        base = out["routes"][src]
        i0, i1 = int(s0 / 4), int((s0 + ln + 160) / 4)   # + run-off past the finish
        out["routes"][rid] = {k: r[k] for k in ("name", "kind", "desc", "town")} | {
            "closed": False, "length": ln, "finish_m": ln,
            "pts": base["pts"][i0:i1], "streets": base["streets"][i0:i1], "widths": base["widths"][i0:i1],
            "bridges": base["bridges"][i0:i1],
        }
        print(f"{rid}: slice of {src} at {s0} m, {ln} m")
    out["tiles"] = sorted(f"{a}_{b}" for a, b in tiles)
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(json.dumps(out, ensure_ascii=False, separators=(",", ":")))
    print(f"{len(tiles)} tiles -> {OUT}")


if __name__ == "__main__":
    main()
