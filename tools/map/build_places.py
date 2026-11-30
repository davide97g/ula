"""Build data/places.json: every real business / place of Le Alte placed on its building's
street-facing wall, ready for scripts/ula/places.gd to dress as a GTA-style storefront.

Sources (merged, de-duplicated by name + distance):
  - data/places_research.json  (census: real names, GTA parody names, taglines, notes)
  - data/places_overrides.json (hand edits by Davide: rename, hide, move, add)   [optional]
  - data/raw/alte-osm.json.gz  (named shop / amenity / craft / office nodes and ways)

    python3 -I tools/map/build_places.py
"""
import gzip
import json
import math
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
RAW = ROOT / "data" / "raw" / "alte-osm.json.gz"
RESEARCH = ROOT / "data" / "places_research.json"
OVERRIDES = ROOT / "data" / "places_overrides.json"
TILES = ROOT / "data" / "map" / "tiles"
OUT = ROOT / "data" / "places.json"
LAT0, LON0 = 45.4955, 11.4340
KX = 111320.0 * math.cos(math.radians(LAT0))
KY = 110540.0
HALF = 1600.0

OSM_CAT = {
    "bar": "bar", "pub": "bar", "cafe": "cafe", "restaurant": "restaurant", "fast_food": "fastfood",
    "ice_cream": "cafe", "pharmacy": "pharmacy", "bank": "bank", "fuel": "fuel", "place_of_worship": "church",
    "school": "school", "kindergarten": "school", "post_office": "civic", "townhall": "civic", "library": "civic",
    "community_centre": "civic", "car_wash": "car_repair", "atm": "bank", "money_transfer": "money_transfer",
    "supermarket": "supermarket", "convenience": "grocery", "bakery": "bakery", "butcher": "butcher",
    "hairdresser": "hairdresser", "beauty": "beauty", "mobile_phone": "phone_center", "tobacco": "tobacco",
    "newsagent": "newsagent", "clothes": "clothes", "shoes": "clothes", "electronics": "electronics",
    "computer": "electronics", "furniture": "furniture", "hardware": "hardware", "doityourself": "hardware",
    "car_repair": "car_repair", "car": "car_dealer", "variety_store": "grocery", "greengrocer": "grocery",
    "wine": "grocery", "alcohol": "grocery", "pet": "other", "florist": "other", "optician": "other",
    "kiosk": "newsagent", "fitness_centre": "gym", "sports_centre": "sport", "pitch": "sport", "park": "park",
    "playground": "park",
}


def proj(lat, lon):
    return ((lon - LON0) * KX, -(lat - LAT0) * KY)


def load_osm():
    d = json.load(gzip.open(RAW))
    nodes = {e["id"]: e for e in d["elements"] if e["type"] == "node"}
    out = []
    for e in d["elements"]:
        t = e.get("tags", {})
        name = t.get("name") or t.get("brand")
        kind = None
        for k in ("amenity", "shop", "leisure", "craft", "office"):
            if k in t and t[k] in OSM_CAT:
                kind = OSM_CAT[t[k]]
                break
            if k in ("shop", "craft", "office") and k in t:
                kind = "other"
                break
        if not kind or not name:
            continue
        if e["type"] == "node":
            lat, lon = e["lat"], e["lon"]
        elif e["type"] == "way":
            pts = [nodes[n] for n in e.get("nodes", []) if n in nodes]
            if not pts:
                continue
            lat = sum(p["lat"] for p in pts) / len(pts)
            lon = sum(p["lon"] for p in pts) / len(pts)
        else:
            continue
        x, z = proj(lat, lon)
        out.append({"name": name, "category": kind, "subtype": t.get("shop") or t.get("amenity") or "",
                    "x": x, "z": z, "source": "osm", "confidence": "high",
                    "notes": t.get("cuisine", ""), "address": " ".join(filter(None, [t.get("addr:street"), t.get("addr:housenumber")]))})
    return out


def load_tiles():
    buildings, roads = [], []
    for f in TILES.glob("*.json.gz"):
        d = json.load(gzip.open(f))
        for b in d.get("buildings", []):
            if len(b["pts"]) >= 3:
                buildings.append(b)
        for r in d.get("roads", []):
            if r["kind"] in ("primary", "secondary", "tertiary", "residential", "unclassified", "living_street",
                             "pedestrian", "service", "trunk"):
                roads.append(r)
    return buildings, roads


def seg_dist(p, a, b):
    ax, az = a
    bx, bz = b
    dx, dz = bx - ax, bz - az
    L = dx * dx + dz * dz
    t = 0.0 if L == 0 else max(0.0, min(1.0, ((p[0] - ax) * dx + (p[1] - az) * dz) / L))
    qx, qz = ax + dx * t, az + dz * t
    return math.hypot(p[0] - qx, p[1] - qz), (qx, qz)


def inside(p, poly):
    x, z = p
    c = False
    n = len(poly)
    for i in range(n):
        x1, z1 = poly[i]
        x2, z2 = poly[(i + 1) % n]
        if (z1 > z) != (z2 > z) and x < (x2 - x1) * (z - z1) / (z2 - z1 + 1e-12) + x1:
            c = not c
    return c


class Grid:
    def __init__(self, items, keyf, cell=40.0):
        self.cell, self.g = cell, {}
        for it in items:
            for k in keyf(it):
                self.g.setdefault(k, []).append(it)

    def near(self, x, z, r=1):
        cx, cz = int(math.floor(x / self.cell)), int(math.floor(z / self.cell))
        seen = set()
        for i in range(cx - r, cx + r + 1):
            for j in range(cz - r, cz + r + 1):
                for it in self.g.get((i, j), []):
                    if id(it) not in seen:
                        seen.add(id(it))
                        yield it


def cells_of(pts, cell=40.0):
    xs = [p[0] for p in pts]
    zs = [p[1] for p in pts]
    out = set()
    for i in range(int(math.floor(min(xs) / cell)), int(math.floor(max(xs) / cell)) + 1):
        for j in range(int(math.floor(min(zs) / cell)), int(math.floor(max(zs) / cell)) + 1):
            out.add((i, j))
    return out


def nearest_road(p, rgrid):
    best = (1e9, None, None)
    for r in rgrid.near(p[0], p[1], 2):
        pts = r["pts"]
        for i in range(1, len(pts)):
            d, q = seg_dist(p, pts[i - 1], pts[i])
            if d < best[0]:
                best = (d, q, r)
    return best


def storefront(pl, bgrid, rgrid):
    """Wall of the place's building that faces the nearest road: anchor, outward normal, width."""
    p = (pl["x"], pl["z"])
    cands = []
    for b in bgrid.near(p[0], p[1], 1):
        poly = b["pts"]
        if inside(p, poly):
            cands.insert(0, (0.0, b))
        else:
            d = min(seg_dist(p, poly[i], poly[(i + 1) % len(poly)])[0] for i in range(len(poly)))
            if d < 25.0:
                cands.append((d, b))
    cands.sort(key=lambda c: c[0])
    if not cands:
        rd, rq, r = nearest_road(p, rgrid)
        if rq is None:
            return None
        nx, nz = rq[0] - p[0], rq[1] - p[1]
        L = math.hypot(nx, nz) or 1.0
        return {"ax": p[0], "az": p[1], "nx": nx / L, "nz": nz / L, "w": 6.0, "h": 4.0, "kiosk": True,
                "street": r.get("name") or ""}
    b = cands[0][1]
    poly = b["pts"]
    cx = sum(q[0] for q in poly) / len(poly)
    cz = sum(q[1] for q in poly) / len(poly)
    best = None
    for i in range(len(poly)):
        a, c = poly[i], poly[(i + 1) % len(poly)]
        L = math.hypot(c[0] - a[0], c[1] - a[1])
        if L < 3.0:
            continue
        m = ((a[0] + c[0]) / 2, (a[1] + c[1]) / 2)
        nx, nz = (c[1] - a[1]) / L, -(c[0] - a[0]) / L
        if (m[0] - cx) * nx + (m[1] - cz) * nz < 0:
            nx, nz = -nx, -nz
        rd, rq, r = nearest_road((m[0] + nx * 2, m[1] + nz * 2), rgrid)
        if rq is None:
            continue
        facing = ((rq[0] - m[0]) * nx + (rq[1] - m[1]) * nz) / (math.hypot(rq[0] - m[0], rq[1] - m[1]) + 1e-6)
        rank = {"primary": 0, "secondary": 0, "tertiary": 2, "residential": 4, "pedestrian": 0}.get(r["kind"], 6)
        score = rd + rank * 2.0 - facing * 8.0 - min(L, 14.0) * 0.4 + math.hypot(m[0] - p[0], m[1] - p[1]) * 0.15
        if best is None or score < best[0]:
            best = (score, m, nx, nz, L, r)
    if best is None:
        return None
    _, m, nx, nz, L, r = best
    return {"ax": m[0], "az": m[1], "nx": nx, "nz": nz, "w": min(L, 14.0), "h": float(b.get("height") or 7.0),
            "kiosk": False, "street": r.get("name") or "", "building": b["id"]}


def main():
    places = []
    if RESEARCH.exists():
        res = json.load(open(RESEARCH))
        for p in res.get("places", []):
            if p.get("lat") is None or p.get("lon") is None:
                continue
            x, z = proj(float(p["lat"]), float(p["lon"]))
            q = dict(p)
            q.update({"x": x, "z": z})
            places.append(q)
    for o in load_osm():
        dup = any((o["name"].lower() == p.get("name", "").lower() and math.hypot(o["x"] - p["x"], o["z"] - p["z"]) < 80)
                  or (o["category"] == p.get("category") and math.hypot(o["x"] - p["x"], o["z"] - p["z"]) < 60)
                  or (o["name"].lower() in p.get("name", "").lower() and math.hypot(o["x"] - p["x"], o["z"] - p["z"]) < 150)
                  for p in places)
        if not dup:
            places.append(o)
    over = json.load(open(OVERRIDES)) if OVERRIDES.exists() else {}
    hidden = set(over.get("hide", []))
    for name, patch in over.get("edit", {}).items():
        for p in places:
            if p.get("name") == name:
                p.update(patch)
    for add in over.get("add", []):
        if "lat" in add:
            add["x"], add["z"] = proj(float(add["lat"]), float(add["lon"]))
        places.append(add)
    buildings, roads = load_tiles()
    bgrid = Grid(buildings, lambda b: cells_of(b["pts"]))
    rgrid = Grid(roads, lambda r: cells_of(r["pts"]))
    out = []
    used = {}
    for p in places:
        if p.get("name") in hidden or abs(p["x"]) > HALF or abs(p["z"]) > HALF:
            continue
        if p.get("confidence") == "low" and not p.get("keep"):
            continue
        sf = storefront(p, bgrid, rgrid)
        if sf is None:
            continue
        # two places on the same wall: slide the second along it
        key = (round(sf["ax"]), round(sf["az"]))
        n = used.get(key, 0)
        used[key] = n + 1
        if n:
            tx, tz = -sf["nz"], sf["nx"]
            shift = (n * 5.5) * (1 if n % 2 else -1)
            sf["ax"] += tx * shift
            sf["az"] += tz * shift
            sf["w"] = min(sf["w"], 6.0)
        out.append({
            "id": "%s_%d_%d" % (p["category"], round(p["x"]), round(p["z"])),
            "name": p.get("name", ""), "gta_name": p.get("gta_name") or p.get("name", ""),
            "tagline": p.get("gta_tagline", ""), "category": p["category"], "subtype": p.get("subtype", ""),
            "notes": p.get("notes", ""), "x": round(p["x"], 2), "z": round(p["z"], 2),
            **{k: (round(v, 3) if isinstance(v, float) else v) for k, v in sf.items()},
        })
    out.sort(key=lambda q: (q["category"], q["name"]))
    facts = json.load(open(RESEARCH)).get("facts", []) if RESEARCH.exists() else []
    json.dump({"places": out, "facts": facts}, open(OUT, "w"), ensure_ascii=False, indent=1)
    cats = {}
    for q in out:
        cats[q["category"]] = cats.get(q["category"], 0) + 1
    print("places: %d -> %s" % (len(out), OUT))
    print(" ", dict(sorted(cats.items(), key=lambda kv: -kv[1])))


if __name__ == "__main__":
    main()
