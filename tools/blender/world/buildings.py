"""Neon Run building kit: original Japanese-city architecture (Blender 5.x, headless only).

    blender -b --python tools/blender/world/buildings.py                       # all buildings
    blender -b --python tools/blender/world/buildings.py -- --only pencil      # one (comma list ok)
    blender -b --python tools/blender/world/buildings.py -- --render <dir>     # + preview stills

Output: assets/world/buildings/<id>.glb (+ buildings_manifest.json). Contract: docs/world-assets.md.
Each building is one LOD0 mesh node `<id>`, one simplified `<id>_lod1` mesh node, and empties
(`sign_*`, `light_red_*`, `lamp_*`, `roof_slot_*`). Origin at the ground centre of the footprint,
front (street side) facing -Y in Blender = +Z in Godot.

UV convention (all buildings): UV0 is in metres. On walls u runs along the wall (left -> right seen
from outside) and v up; on roofs (x, y). On `WindowGlass` UV0 is aligned to that wall's window grid
and UV2 (TEXCOORD_1) holds the grid cell size (bay width, storey height) in metres: every
cell = one room for the night shader (assets/world/shaders/window_glass.gdshader). `SignPanel`
faces have UV0 0..1 per panel and UV2 = panel (width, height) in metres. Other materials: UV2 = 0.
"""

import math
import os
import random
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import wkit as W  # noqa: E402
import bpy  # noqa: E402
from wkit import MB, V  # noqa: E402

OUT = os.path.join(W.ROOT, "assets", "world", "buildings")


# --------------------------------------------------------------------------------------
# Geometry helpers
# --------------------------------------------------------------------------------------
def rect(w, d, cx=0.0, cy=0.0):
    """CCW (seen from above) rectangle starting at the front-left corner (front = -Y)."""
    return [(cx - w / 2, cy - d / 2), (cx + w / 2, cy - d / 2), (cx + w / 2, cy + d / 2), (cx - w / 2, cy + d / 2)]


def chamfer_rect(w, d, c, cx=0.0, cy=0.0):
    x0, x1, y0, y1 = cx - w / 2, cx + w / 2, cy - d / 2, cy + d / 2
    return [(x0 + c, y0), (x1 - c, y0), (x1, y0 + c), (x1, y1 - c), (x1 - c, y1), (x0 + c, y1), (x0, y1 - c), (x0, y0 + c)]


def edges(poly):
    return [(poly[i], poly[(i + 1) % len(poly)]) for i in range(len(poly))]


def inset(poly, t):
    """Offset a CCW polygon inward by t (straight-skeleton-free, fine for convex/orthogonal)."""
    n = len(poly)
    lines = []
    for a, b in edges(poly):
        d, nrm, L = W.plan_dir(a, b)
        lines.append((V((a[0] - nrm.x * t, a[1] - nrm.y * t, 0)), d))
    out = []
    for i in range(n):
        p1, d1 = lines[i - 1]
        p2, d2 = lines[i]
        den = d1.x * d2.y - d1.y * d2.x
        if abs(den) < 1e-9:
            out.append((p2.x, p2.y))
            continue
        tt = ((p2.x - p1.x) * d2.y - (p2.y - p1.y) * d2.x) / den
        out.append((p1.x + d1.x * tt, p1.y + d1.y * tt))
    return out


def cap(mb, poly, z, m="Roof", down=False):
    pts = [V((x, y, z)) for x, y in poly]
    mb.face(pts[::-1] if down else pts, m)


def walls(mb, poly, z0, z1, m="Facade"):
    for a, b in edges(poly):
        mb.face([V((a[0], a[1], z0)), V((b[0], b[1], z0)), V((b[0], b[1], z1)), V((a[0], a[1], z1))], m)


def parapet(mb, poly, z, h, t=0.3, m_out="Facade", m_in="Concrete", m_top="Trim", roof="Roof"):
    """Roof slab at z with a parapet wall (outer face continues the facade)."""
    inn = inset(poly, t)
    walls(mb, poly, z, z + h, m_out)
    for (a, b), (c, d) in zip(edges(poly), edges(inn)):
        # inner face looks inward: reverse direction
        mb.face([V((d[0], d[1], z)), V((c[0], c[1], z)), V((c[0], c[1], z + h)), V((d[0], d[1], z + h))], m_in)
        mb.face([V((a[0], a[1], z + h)), V((b[0], b[1], z + h)), V((d[0], d[1], z + h)), V((c[0], c[1], z + h))], m_top)
    cap(mb, inn, z, roof)


def coping(mb, poly, z, h=0.25, out=0.08, m="Trim"):
    """Thin projecting band around a polygon (cornice / slab edge)."""
    big = inset(poly, -out)
    walls(mb, big, z, z + h, m)
    for (a, b), (c, d) in zip(edges(poly), edges(big)):
        mb.face([V((a[0], a[1], z)), V((b[0], b[1], z)), V((d[0], d[1], z)), V((c[0], c[1], z))][::-1], m)
        mb.face([V((c[0], c[1], z + h)), V((d[0], d[1], z + h)), V((b[0], b[1], z + h)), V((a[0], a[1], z + h))][::-1], m)


def snap_bay(L, bay):
    n = max(1, round(L / bay))
    return L / n, n


def curtain(mb, poly, z0, z1, floor_h, bay, lod, fins=0, fin_depth=0.45, band=True, m_fin="Trim", m_band="Trim",
            band_h=0.32, band_out=0.07, fin_w=0.24):
    """Glass curtain wall around a polygon, storeys from z0. Fins every `fins` bays (lod 0)."""
    nfl = int(round((z1 - z0) / floor_h))
    for a, b in edges(poly):
        d, n, L = W.plan_dir(a, b)
        if L < 0.3:
            continue
        bw, nb = snap_bay(L, bay)
        W.glass_wall(mb, a, b, z0, z1, (bw, floor_h), (0.0, z0))
        if lod > 0:
            if band and band_h >= 0.5:
                for k in range(1, nfl):
                    z = z0 + k * floor_h
                    W.wall_rect(mb, a, d, n, 0, L, z - band_h / 2, z + band_h / 2, m_band, off=0.05)
            continue
        if band:
            for k in range(1, nfl):
                z = z0 + k * floor_h
                W.wall_box(mb, a, d, n, 0, L, z - band_h / 2, z + band_h / 2, 0, band_out, m_band, skip=("back", "left", "right"))
        if fins and nb >= fins:
            for k in range(fins, nb, fins):
                s = k * bw
                W.wall_box(mb, a, d, n, s - fin_w / 2, s + fin_w / 2, z0, z1, 0, fin_depth, m_fin, skip=("back", "bottom"))


def strip_wall(mb, p0, p1, z0, z1, z_first, n_floors, floor_h, n_strips, strip_w, depth, spandrel, lod,
               m_wall="Facade", m_span="FacadeAlt"):
    """Precast facade with recessed vertical window strips (glass + spandrel per storey)."""
    d, n, L = W.plan_dir(p0, p1)
    P = L / n_strips
    top = z_first + n_floors * floor_h
    s_edges = [0.0]
    for k in range(n_strips):
        c = (k + 0.5) * P
        s_edges += [c - strip_w / 2, c + strip_w / 2]
    s_edges.append(L)
    # piers + bands above/below the strips
    W.wall_rect(mb, p0, d, n, 0, L, z0, z_first, m_wall)
    W.wall_rect(mb, p0, d, n, 0, L, top, z1, m_wall)
    for k in range(n_strips + 1):
        W.wall_rect(mb, p0, d, n, s_edges[2 * k], s_edges[2 * k + 1], z_first, top, m_wall)
    for k in range(n_strips):
        sa, sb = s_edges[2 * k + 1], s_edges[2 * k + 2]
        if lod > 0:
            W.wall_rect(mb, p0, d, n, sa, sb, z_first, top, "WindowGlass", off=0.03, uv2=(P, floor_h), uvo=(0, z_first))
            continue
        Q = lambda s, z, o: W.wall_pt(p0, d, n, s, z, o)
        mb.face([Q(sa, z_first, 0), Q(sa, z_first, -depth), Q(sa, top, -depth), Q(sa, top, 0)], m_wall)
        mb.face([Q(sb, z_first, -depth), Q(sb, z_first, 0), Q(sb, top, 0), Q(sb, top, -depth)], m_wall)
        mb.face([Q(sa, top, 0), Q(sa, top, -depth), Q(sb, top, -depth), Q(sb, top, 0)], m_wall)
        mb.face([Q(sa, z_first, -depth), Q(sa, z_first, 0), Q(sb, z_first, 0), Q(sb, z_first, -depth)], m_wall)
        for f in range(n_floors):
            zf = z_first + f * floor_h
            W.wall_rect(mb, p0, d, n, sa, sb, zf, zf + spandrel, m_span, off=-depth)
            W.wall_rect(mb, p0, d, n, sa, sb, zf + spandrel, zf + floor_h, "WindowGlass", off=-depth,
                        uv2=(P, floor_h), uvo=(0, z_first))


def storefront(mb, p0, p1, z0, z1, n_bays, lod, depth=0.35, m_pier="FacadeAlt", glass_h=None, shutters=(),
               transom=True, m_glass="ShopGlass"):
    """Ground-floor shop glazing: piers + recessed glass bays (some bays closed by roll shutters).
    Shutter bays get a shutter box on top. Glass UV2 = (bay, z1 - z0) -> one lit 'shop' per bay."""
    d, n, L = W.plan_dir(p0, p1)
    pier = 0.45
    bay = (L - pier) / n_bays
    gh = glass_h or (z1 - z0)
    for k in range(n_bays + 1):
        s = k * bay
        W.wall_rect(mb, p0, d, n, s, s + pier, z0, z1, m_pier)
    if gh < z1 - z0:
        W.wall_rect(mb, p0, d, n, 0, L, z0 + gh, z1, m_pier)
    for k in range(n_bays):
        sa, sb = k * bay + pier, (k + 1) * bay
        zt = z0 + gh
        if lod > 0:
            m = "Shutter" if k in shutters else m_glass
            W.wall_rect(mb, p0, d, n, sa, sb, z0, zt, m, off=-0.02, uv2=(bay, gh) if m == m_glass else (0, 0),
                        uvo=(0, z0))
            continue
        Q = lambda s, z, o: W.wall_pt(p0, d, n, s, z, o)
        mb.face([Q(sa, z0, 0), Q(sa, z0, -depth), Q(sa, zt, -depth), Q(sa, zt, 0)], m_pier)
        mb.face([Q(sb, z0, -depth), Q(sb, z0, 0), Q(sb, zt, 0), Q(sb, zt, -depth)], m_pier)
        mb.face([Q(sa, zt, 0), Q(sa, zt, -depth), Q(sb, zt, -depth), Q(sb, zt, 0)], m_pier)
        if k in shutters:
            W.wall_rect(mb, p0, d, n, sa, sb, z0, zt, "Shutter", off=-depth + 0.12)
            W.wall_box(mb, p0, d, n, sa, sb, zt - 0.45, zt, -depth + 0.12, -depth + 0.4, "Metal", skip=("back", "top"))
            # guide rails
            W.wall_box(mb, p0, d, n, sa, sa + 0.08, z0, zt - 0.45, -depth + 0.1, -depth + 0.18, "Metal", skip=("back",))
            W.wall_box(mb, p0, d, n, sb - 0.08, sb, z0, zt - 0.45, -depth + 0.1, -depth + 0.18, "Metal", skip=("back",))
        else:
            W.wall_rect(mb, p0, d, n, sa, sb, z0, zt, m_glass, off=-depth, uv2=(bay, gh), uvo=(pier, z0))
            if transom:
                W.wall_box(mb, p0, d, n, sa, sb, zt - 0.7, zt - 0.62, -depth, -depth + 0.06, "Trim", skip=("back",))
            W.wall_box(mb, p0, d, n, (sa + sb) / 2 - 0.03, (sa + sb) / 2 + 0.03, z0, zt, -depth, -depth + 0.05, "Trim", skip=("back",))


def awning(mb, p0, p1, s0, s1, z, proj, drop, lod, m="Awning"):
    """Sloped shop awning with a valance, attached to a wall at height z."""
    d, n, L = W.plan_dir(p0, p1)
    Q = lambda s, zz, o: W.wall_pt(p0, d, n, s, zz, o)
    zt, zb = z, z - drop
    mb.face([Q(s0, zb, proj), Q(s1, zb, proj), Q(s1, zt, 0.02), Q(s0, zt, 0.02)], m)
    if lod > 0:
        return
    mb.face([Q(s0, zt, 0.02), Q(s1, zt, 0.02), Q(s1, zb, proj), Q(s0, zb, proj)], m)   # underside
    mb.face([Q(s0, zb - 0.3, proj), Q(s1, zb - 0.3, proj), Q(s1, zb, proj), Q(s0, zb, proj)], m)   # valance
    mb.face([Q(s1, zb - 0.3, proj), Q(s0, zb - 0.3, proj), Q(s0, zb, proj), Q(s1, zb, proj)], m)
    for s, sgn in ((s0, 1), (s1, -1)):
        tri = [Q(s, zt, 0.02), Q(s, zb, proj), Q(s, zb, 0.02)]
        mb.face(tri if sgn < 0 else tri[::-1], m)


def ac_unit(mb, x, y, z, rot, scale=1.0):
    """Outdoor AC condenser (0.8 x 0.3 x 0.6) with dark fan grille, front along +rot normal."""
    w, dp, h = 0.8 * scale, 0.3 * scale, 0.6 * scale
    sub = MB()
    sub.box(-w / 2, w / 2, -dp / 2, dp / 2, 0, h, "Facade", mats={"-y": "Facade"})
    sub.face([V((-w / 2 + 0.06, -dp / 2 - 0.005, 0.08)), V((0.12, -dp / 2 - 0.005, 0.08)),
              V((0.12, -dp / 2 - 0.005, h - 0.08)), V((-w / 2 + 0.06, -dp / 2 - 0.005, h - 0.08))], "Trim")
    from mathutils import Matrix
    mb.merge(sub, Matrix.Translation(V((x, y, z))) @ Matrix.Rotation(rot, 4, "Z"))


def water_tank(mb, cx, cy, z, w=2.4, d=1.8, h=1.8, legs=0.9):
    """FRP panel water tank on a steel stand."""
    for sx in (-1, 1):
        for sy in (-1, 1):
            mb.box(cx + sx * (w / 2 - 0.1) - 0.06, cx + sx * (w / 2 - 0.1) + 0.06,
                   cy + sy * (d / 2 - 0.1) - 0.06, cy + sy * (d / 2 - 0.1) + 0.06, z, z + legs, "Metal", skip=("-z", "+z"))
    mb.box(cx - w / 2, cx + w / 2, cy - d / 2, cy + d / 2, z + legs, z + legs + 0.12, "Metal", skip=())
    mb.box(cx - w / 2 + 0.05, cx + w / 2 - 0.05, cy - d / 2 + 0.05, cy + d / 2 - 0.05, z + legs + 0.12, z + legs + h,
           "Facade", skip=("-z",))
    # panel ribs
    for k in range(1, int(w / 0.6)):
        x = cx - w / 2 + k * (w / int(w / 0.6))
        mb.box(x - 0.025, x + 0.025, cy - d / 2, cy - d / 2 + 0.05, z + legs + 0.12, z + legs + h, "Concrete", skip=("+y", "-z"))


def roof_box(mb, x0, x1, y0, y1, z, h, m="Concrete", door_side=None):
    """Stair/elevator penthouse with a door and a slab cap."""
    mb.box(x0, x1, y0, y1, z, z + h, m, skip=("-z",))
    mb.box(x0 - 0.15, x1 + 0.15, y0 - 0.15, y1 + 0.15, z + h, z + h + 0.18, "Trim")
    if door_side == "-y":
        cx = (x0 + x1) / 2
        mb.face([V((cx - 0.45, y0 - 0.01, z)), V((cx + 0.45, y0 - 0.01, z)), V((cx + 0.45, y0 - 0.01, z + 2.1)),
                 V((cx - 0.45, y0 - 0.01, z + 2.1))], "Metal")


def rail(mb, pts, z, h=1.1, post=1.5, m="Metal", r=0.025):
    """Pipe railing along a polyline at base height z."""
    for a, b in zip(pts[:-1], pts[1:]):
        A, B = V((a[0], a[1], z + h)), V((b[0], b[1], z + h))
        mb.tube(A, B, r, m, n=4, caps=False)
        mb.tube(V((a[0], a[1], z + h * 0.5)), V((b[0], b[1], z + h * 0.5)), r * 0.7, m, n=4, caps=False)
        L = (B - A).length
        k = max(1, int(L / post))
        for i in range(k + 1):
            t = i / k
            p = A.lerp(B, t)
            mb.box(p.x - r, p.x + r, p.y - r, p.y + r, z, z + h, m, skip=("-z", "+z"))


# --------------------------------------------------------------------------------------
# Result container
# --------------------------------------------------------------------------------------
class Bld:
    def __init__(self, bid, w, d, h, kind, **info):
        self.id, self.w, self.d, self.h, self.kind = bid, w, d, h, kind
        self.anchors = []
        self.info = info

    def anchor(self, name, loc, normal=(0, -1, 0), **extras):
        self.anchors.append((name, tuple(loc), tuple(normal), extras))


# ======================================================================================
# 1. Glass office tower with setbacks and an LED crown
# ======================================================================================
def tower_glass(lod, B):
    mb = MB()
    fh = 4.0
    # podium 38 x 30, 0..14
    pod = rect(38, 30)
    zp = 14.0
    for i, (a, b) in enumerate(edges(pod)):
        d, n, L = W.plan_dir(a, b)
        if i == 0:
            storefront(mb, a, b, 0, 6.0, 6, lod, depth=0.6, m_pier="FacadeAlt")
        else:
            W.wall_rect(mb, a, d, n, 0, L, 0, 6.0, "FacadeAlt")
        # two office floors: ribbon glazing between stone bands
        g = W.Grid([(0.6, L - 0.6)], [(6.9, 9.6), (10.9, 13.6)], (snap_bay(L - 1.2, 3.0)[0], 4.0), (0.6, 6.0))
        W.window_wall(mb, a, b, 6.0, zp, g, m_wall="FacadeAlt", m_reveal="Trim", depth=0.3, lod=lod)
    parapet(mb, pod, zp, 1.1, 0.3, m_out="FacadeAlt")
    if lod == 0:
        # entrance canopy
        mb.box(-8, 8, -15 - 4.5, -15, 5.2, 5.6, "Trim")
        mb.box(-7.8, 7.8, -15 - 4.3, -15 - 4.1, 5.15, 5.2, "Emissive", skip=("+z",))
        for x in (-7.5, 7.5):
            mb.box(x - 0.15, x + 0.15, -19.3, -19.0, 0, 5.2, "Metal", skip=("-z", "+z"))
        coping(mb, pod, 6.0, 0.35, 0.12, "Trim")
        B.anchor("lamp_entrance", (0, -17.2, 5.1), (0, 0, -1))
        B.anchor("sign_podium", (0, -15.05, 4.0), (0, -1, 0), w=10.0, h=1.4)
        mb.box(-5, 5, -15.25, -15.05, 3.3, 4.7, "Trim")
        W.sign_face(mb, [(-4.9, -15.26, 3.35), (4.9, -15.26, 3.35), (4.9, -15.26, 4.65), (-4.9, -15.26, 4.65)])
    # shaft 1: chamfered 30 x 24, 14..82
    s1 = chamfer_rect(30, 24, 3.0)
    z1 = zp + 17 * fh
    curtain(mb, s1, zp, z1, fh, 3.0, lod, fins=1, fin_depth=0.32, m_fin="Facade", m_band="Facade", band_h=0.7,
            band_out=0.1, fin_w=0.18)
    if lod == 0:
        coping(mb, s1, z1 - 0.1, 0.6, 0.15, "Trim")
    cap(mb, s1, z1)
    # shaft 2: 22 x 18 (offset back), 82..114
    s2 = chamfer_rect(22, 17, 2.5, cy=1.5)
    z2 = z1 + 8 * fh
    curtain(mb, s2, z1, z2, fh, 3.0, lod, fins=1, fin_depth=0.32, m_fin="Facade", m_band="Facade", band_h=0.7,
            band_out=0.1, fin_w=0.18)
    if lod == 0:
        rail(mb, s1 + [s1[0]], z1, 1.1, 3.0)
    # crown: open fin frame with LED bands, mechanical box inside
    zc = z2 + 12.0
    cap(mb, s2, z2)
    inner = inset(s2, 2.0)
    walls(mb, inner, z2, z2 + 8.0, "Concrete")
    cap(mb, inner, z2 + 8.0)
    for a, b in edges(s2):
        d, n, L = W.plan_dir(a, b)
        nf = max(2, int(L / 1.6))
        if lod == 0:
            for k in range(nf + 1):
                s = L * k / nf
                W.wall_box(mb, a, d, n, s - 0.1, s + 0.1, z2, zc, -0.1, 0.25, "Trim", skip=("back", "bottom"))
            for zz in (z2 + 0.3, z2 + 6.0, zc - 0.6):
                W.wall_box(mb, a, d, n, 0, L, zz, zz + 0.3, 0.0, 0.3, "Emissive", skip=("back",))
        else:
            W.wall_rect(mb, a, d, n, 0, L, z2 + 0.3, z2 + 0.6, "Emissive", off=0.3)
            W.wall_rect(mb, a, d, n, 0, L, zc - 0.6, zc - 0.3, "Emissive", off=0.3)
            W.wall_rect(mb, a, d, n, 0, L, z2, zc, "Trim", off=0.05)
    if lod == 0:
        # mast with aviation lights
        mb.cyl(0, 1.5, z2 + 8.0, 0.35, 14.0, "Metal", n=8, r_top=0.12)
        mb.box(-0.25, 0.25, 1.25, 1.75, z2 + 21.8, z2 + 22.3, "LightRed")
        B.anchor("light_red_mast", (0, 1.5, z2 + 22.1), (0, 0, 1))
        for i, (x, y) in enumerate(s2[::2]):
            B.anchor("light_red_%d" % i, (x, y, zc + 0.2), (0, 0, 1))
            mb.box(x - 0.15, x + 0.15, y - 0.15, y + 0.15, zc, zc + 0.3, "LightRed")
        for i, (x, y) in enumerate([(-9, -8), (9, -8), (-9, 8), (9, 8)]):
            ac_unit(mb, x * 1.1, y * 0.9 - 2, z1, 0.0, 1.6)
        for k, (x, y) in enumerate([(-12, 10), (12, 10)]):
            water_tank(mb, x, y, zp, 3.0, 2.2, 2.0)
    B.anchor("roof_slot_podium_L", (-15, -10, zp), (0, 0, 1))
    B.anchor("roof_slot_podium_R", (15, -10, zp), (0, 0, 1))
    B.anchor("roof_slot_setback", (0, -10, z1), (0, 0, 1))
    B.h = zc
    return mb


# ======================================================================================
# 2. Hotel / generic tower: precast with recessed window strips, notched corners, lit crown
# ======================================================================================
def tower_hotel(lod, B):
    mb = MB()
    w, d = 26.0, 22.0
    notch = 2.4
    # cruciform-ish plan with notched corners (CCW from front-left)
    x0, x1, y0, y1 = -w / 2, w / 2, -d / 2, d / 2
    plan = [(x0 + notch, y0), (x1 - notch, y0), (x1 - notch, y0 + notch), (x1, y0 + notch), (x1, y1 - notch),
            (x1 - notch, y1 - notch), (x1 - notch, y1), (x0 + notch, y1), (x0 + notch, y1 - notch), (x0, y1 - notch),
            (x0, y0 + notch), (x0 + notch, y0 + notch)]
    fh = 3.3
    zf = 9.0
    nfl = 24
    ztop = zf + nfl * fh       # 88.2
    # podium 34 x 28, 0..9
    pod = rect(34, 28)
    for i, (a, b) in enumerate(edges(pod)):
        d_, n_, L = W.plan_dir(a, b)
        if i == 0:
            storefront(mb, a, b, 0, 5.0, 5, lod, depth=0.5, m_pier="FacadeAlt")
            W.wall_rect(mb, a, d_, n_, 0, L, 5.0, 9.0, "FacadeAlt")
        else:
            g = W.Grid([(1.0, L - 1.0)], [(1.0, 4.0)], (snap_bay(L - 2, 4.0)[0], 4.5), (1.0, 0.0))
            W.window_wall(mb, a, b, 0, 9.0, g, m_wall="FacadeAlt", m_reveal="Trim", depth=0.3, lod=lod)
    parapet(mb, pod, 9.0, 1.0, 0.3, m_out="FacadeAlt")
    if lod == 0:
        # porte-cochere canopy with downlights
        mb.box(-7, 7, -14 - 6, -14, 4.6, 5.2, "Trim")
        mb.box(-6.8, 6.8, -19.8, -19.6, 4.55, 4.6, "Emissive", skip=("+z",))
        for x in (-6.5, 6.5):
            mb.cyl(x, -19.3, 0, 0.3, 4.6, "Metal", n=10, cap_top=False)
        B.anchor("lamp_entrance", (0, -17, 4.5), (0, 0, -1))
        # big blank sign band on the podium front
        W.sign_face(mb, [(-12, -14.06, 6.0), (12, -14.06, 6.0), (12, -14.06, 8.2), (-12, -14.06, 8.2)])
        B.anchor("sign_podium", (0, -14.06, 7.1), (0, -1, 0), w=24.0, h=2.2)
    # tower walls
    for i, (a, b) in enumerate(edges(plan)):
        d_, n_, L = W.plan_dir(a, b)
        if L > 10:
            ns = int(round(L / 2.7))
            strip_wall(mb, a, b, 9.0, ztop + 2.5, zf, nfl, fh, ns, 1.5, 0.3, 1.0, lod)
        else:
            # notch faces: full-height glazing (corner rooms)
            g = W.Grid([(0.3, L - 0.3)], [(zf + k * fh + 0.9, zf + (k + 1) * fh - 0.15) for k in range(nfl)], (L, fh), (0.0, zf))
            W.window_wall(mb, a, b, 9.0, ztop + 2.5, g, m_wall="Facade", m_reveal="Trim", depth=0.25, lod=lod)
    # crown: setback glass top floors + halo frame with emissive edge + sign band
    zc0 = ztop + 2.5
    cap(mb, plan, zc0)
    top = rect(18, 14)
    zc1 = zc0 + 9.0
    curtain(mb, top, zc0, zc1, 4.5, 3.0, lod, fins=0)
    parapet(mb, top, zc1, 1.2, 0.3, m_out="Trim")
    halo = rect(w - 1.0, d - 1.0)
    for a, b in edges(halo):
        d_, n_, L = W.plan_dir(a, b)
        W.wall_box(mb, a, d_, n_, 0, L, zc1 + 1.5, zc1 + 3.5, -0.4, 0.0, "Trim", skip=() if lod == 0 else ("back", "top", "bottom"))
        W.wall_rect(mb, a, d_, n_, 0, L, zc1 + 3.2, zc1 + 3.45, "Emissive", off=0.02)
        W.wall_rect(mb, a, d_, n_, 0, L, zc1 + 1.55, zc1 + 1.8, "Emissive", off=0.02)
    if lod == 0:
        for (x, y) in halo:
            mb.box(x - 0.3, x + 0.3, y - 0.3, y + 0.3, zc0, zc1 + 3.5, "Trim", skip=("-z",))
    # blank sign faces on the halo (front and back)
    for sy, nm in ((-1, "sign_crown_front"), (1, "sign_crown_back")):
        yy = sy * ((d - 1.0) / 2 + 0.03)
        pts = [(-7, yy, zc1 + 1.85), (7, yy, zc1 + 1.85), (7, yy, zc1 + 3.15), (-7, yy, zc1 + 3.15)]
        if sy > 0:
            pts = [pts[1], pts[0], pts[3], pts[2]]
        W.sign_face(mb, pts)
        B.anchor(nm, (0, yy, zc1 + 2.5), (0, sy, 0), w=14.0, h=1.3)
    for i, (x, y) in enumerate(halo):
        B.anchor("light_red_%d" % i, (x, y, zc1 + 3.7), (0, 0, 1))
        mb.box(x - 0.15, x + 0.15, y - 0.15, y + 0.15, zc1 + 3.5, zc1 + 3.8, "LightRed")
    if lod == 0:
        roof_box(mb, -4, 2, 1, 5, zc1, 3.0)
        for k in range(4):
            ac_unit(mb, -7 + k * 1.2, -4.5, zc1, 0.0, 1.4)
    B.anchor("roof_slot_main", (4, -2, zc1), (0, 0, 1))
    B.anchor("roof_slot_podium", (-14, -12, 9.0), (0, 0, 1))
    B.h = zc1 + 3.8
    return mb


# ======================================================================================
# 3. Pencil building: slim mixed-use with stacked vertical sign boxes and exterior stair
# ======================================================================================
def pencil(lod, B, nfl=8):
    mb = MB()
    w, d = 7.2, 16.0
    fh = 3.2
    zg = 4.2
    ztop = zg + nfl * fh           # 29.8
    x0, x1, y0, y1 = -w / 2, w / 2, -d / 2, d / 2
    # front: ground shop + upper floors with wide windows (2 bays)
    a, b = (x0, y0), (x1, y0)
    storefront(mb, a, b, 0, zg, 1, lod, depth=0.4, shutters=() if True else (0,))
    g = W.Grid([(0.9, 3.3), (3.9, 6.3)], [(zg + k * fh + 0.85, zg + k * fh + 2.75) for k in range(nfl)], (3.6, fh), (0.0, zg))
    W.window_wall(mb, a, b, zg, ztop, g, m_wall="Facade", m_reveal="Trim", depth=0.15, frame=None, sill_out=0.06, lod=lod)
    # sides: mostly blank (party walls), a column of small windows on the right
    gr = W.Grid([(2.0, 2.9), (9.0, 10.2)], [(zg + k * fh + 1.0, zg + k * fh + 2.2) for k in range(nfl)], (4.0, fh), (0.0, zg))
    W.window_wall(mb, (x1, y0), (x1, y1), 0, ztop, gr, m_wall="Concrete", m_reveal="Concrete", depth=0.12, lod=lod)
    W.wall_rect(mb, (x1, y1), *W.plan_dir((x1, y1), (x0, y1))[:2], 0, w, 0, ztop, "Concrete")
    W.wall_rect(mb, (x0, y1), *W.plan_dir((x0, y1), (x0, y0))[:2], 0, d, 0, ztop, "Concrete")
    parapet(mb, rect(w, d), ztop, 0.9, 0.2, m_out="Facade")
    # ground-floor sign band + awning
    d0, n0, L0 = W.plan_dir(a, b)
    if lod == 0:
        W.wall_box(mb, a, d0, n0, 0, w, zg - 0.9, zg, 0, 0.25, "Trim", skip=("back",))
        awning(mb, a, b, 0.4, w - 0.4, zg - 1.0, 1.1, 0.5, lod)
    W.sign_face(mb, [W.wall_pt(a, d0, n0, 0.2, zg - 0.85, 0.26), W.wall_pt(a, d0, n0, w - 0.2, zg - 0.85, 0.26),
                     W.wall_pt(a, d0, n0, w - 0.2, zg - 0.05, 0.26), W.wall_pt(a, d0, n0, 0.2, zg - 0.05, 0.26)])
    B.anchor("sign_shop", (0, y0 - 0.26, zg - 0.45), (0, -1, 0), w=w - 0.4, h=0.8)
    # vertical sign stack on the left of the front (perpendicular boxes seen from up/down the street)
    sx = x0 + 0.55
    sw, sd = 0.45, 1.3          # thickness (x), projection (y)
    for k in range(nfl - 1):
        zb = zg + 0.35 + k * fh
        zt = zb + fh - 0.35
        yb0, yb1 = y0 - 0.25 - sd, y0 - 0.25
        if lod == 0:
            mb.box(sx - sw / 2, sx + sw / 2, yb0, yb1, zb, zt, "Trim", skip=("+x", "-x"))
        for side in (-1, 1):
            xx = sx + side * (sw / 2 + 0.002)
            pts = [(xx, yb1, zb), (xx, yb0, zb), (xx, yb0, zt), (xx, yb1, zt)]
            if side < 0:
                pts = [(xx, yb0, zb), (xx, yb1, zb), (xx, yb1, zt), (xx, yb0, zt)]
            W.sign_face(mb, pts)
            B.anchor("sign_v%d_%s" % (k, "L" if side > 0 else "R"), (xx, (yb0 + yb1) / 2, (zb + zt) / 2), (side, 0, 0),
                     w=sd, h=zt - zb)
    if lod == 0:
        # steel frame holding the sign stack
        mb.box(sx - 0.08, sx + 0.08, y0 - 0.25, y0, zg, ztop - 0.6, "Metal")
        # exterior steel stair on the right side, towards the back
        sxa, sxb = x1, x1 + 1.3
        ys0, ys1 = y1 - 6.0, y1 - 0.6
        for k in range(nfl + 1):
            z = zg + k * fh if k > 0 else 0.0
            if k > 0:
                mb.box(sxa, sxb, ys0 - 1.2, ys0, z - 0.12, z, "Metal")            # landing
                mb.box(sxa, sxb, ys1, ys1 + 0.6, z - 0.12 - fh / 2, z - fh / 2, "Metal")
                rail(mb, [(sxb, ys0 - 1.2), (sxb, ys0)], z, 1.1, 0.8)
            if k < nfl:
                zn = zg + (k + 1) * fh
                zm = (z + zn) / 2 if k > 0 else zn / 2
                # two flights: up along +y on outer half, back along -y on inner half
                xm = (sxa + sxb) / 2
                mb.beam(V(((xm + sxb) / 2, ys0, z)), V(((xm + sxb) / 2, ys1, zm)), sxb - xm, 0.12, "Metal")
                mb.beam(V(((sxa + xm) / 2, ys1, zm)), V(((sxa + xm) / 2, ys0, zn)), xm - sxa, 0.12, "Metal")
                mb.tube(V((sxb, ys0, z + 1.0)), V((sxb, ys1, zm + 1.0)), 0.025, "Metal", n=4)
        for yy in (ys0 - 1.2, ys1 + 0.6):
            mb.box(sxb - 0.1, sxb, yy - 0.1, yy, 0, ztop, "Metal", skip=("-z",))
        # AC units on the front + rooftop tank
        for k in range(0, nfl, 2):
            ac_unit(mb, x1 - 0.7, y0 - 0.2, zg + k * fh + 0.1, 0.0, 0.9)
        water_tank(mb, 1.0, 4.0, ztop, 2.2, 1.6, 1.6)
        roof_box(mb, -3.0, 0.2, 2.0, 7.5, ztop, 2.6)
        # downpipe
        mb.cyl(x0 + 0.15, y0 - 0.12, 0, 0.06, ztop, "Metal", n=6)
    B.anchor("roof_slot", (0, -4, ztop), (0, 0, 1))
    B.h = ztop + 0.9
    B.info["footprint_note"] = "exterior stair adds 1.3 m on +X (Godot +X) near the back"
    return mb


# ======================================================================================
# 4. Mansion block: residential with balconies, frosted parapets, AC units; open corridors back
# ======================================================================================
def mansion(lod, B, nfl=10, units=5):
    mb = MB()
    w, d = 6.4 * units, 11.0
    fh = 2.95
    zg = 3.6
    ztop = zg + nfl * fh       # 33.1 for 10 floors
    uw = w / units
    x0, x1, y0, y1 = -w / 2, w / 2, -d / 2, d / 2
    bal = 1.5
    # front (balcony side) facade recessed behind balconies: sliding doors + small windows
    a, b = (x0, y0), (x1, y0)
    d0, n0, L = W.plan_dir(a, b)
    cols = []
    for u in range(units):
        cols += [(u * uw + 0.5, u * uw + 3.6), (u * uw + 4.2, u * uw + 5.8)]
    rows = [(zg + k * fh + 0.05, zg + k * fh + 2.2) for k in range(nfl)]
    g = W.Grid(cols, rows, (uw / 2, fh), (0.0, zg))
    # ground floor: lobby glass in the middle, bike parking walls elsewhere
    storefront(mb, a, b, 0, zg, 4, lod, depth=0.5, m_pier="FacadeAlt", shutters=(0, 3))
    W.window_wall(mb, a, b, zg, ztop, g, m_wall="Facade", m_reveal="Trim", depth=0.12, lod=lod)
    # balconies: slab + frosted parapet panel + unit dividers
    for k in range(nfl):
        z = zg + k * fh
        mb.box(x0, x1, y0 - bal, y0, z - 0.18, z, "Concrete", skip=("+y",))
        # parapet: lower solid band (Facade) + frosted panel (FacadeAlt)
        if lod == 0:
            mb.box(x0, x1, y0 - bal, y0 - bal + 0.12, z, z + 0.35, "Facade", skip=("+y",) if False else ())
            mb.box(x0 + 0.05, x1 - 0.05, y0 - bal + 0.02, y0 - bal + 0.06, z + 0.35, z + 1.1, "FacadeAlt")
            mb.box(x0, x1, y0 - bal - 0.01, y0 - bal + 0.13, z + 1.1, z + 1.16, "Metal")
            for u in range(units + 1):
                xx = x0 + u * uw
                xa, xb = (xx, xx + 0.12) if u == 0 else ((xx - 0.12, xx) if u == units else (xx - 0.04, xx + 0.04))
                m = "Facade" if u in (0, units) else "FacadeAlt"
                mb.box(xa, xb, y0 - bal, y0, z, z + fh - 0.18, m, skip=("+y", "-z"))
            for u in range(units):
                if (k * 7 + u * 3) % 5 != 0:
                    ac_unit(mb, x0 + u * uw + 4.7, y0 - 0.45, z, 0.0)
        else:
            W.wall_rect(mb, (x0, y0 - bal), V((1, 0, 0)), V((0, -1, 0)), 0, w, z, z + 1.16, "FacadeAlt")
    mb.box(x0, x1, y0 - bal, y0, ztop - 0.18, ztop + 0.4, "Facade", skip=("+y",))
    # end walls (blank, with a column of small windows)
    for (pa, pb) in (((x1, y0), (x1, y1)), ((x0, y1), (x0, y0))):
        ge = W.Grid([(4.8, 6.0)], [(zg + k * fh + 1.0, zg + k * fh + 2.0) for k in range(nfl)], (d, fh), (0.0, zg))
        W.window_wall(mb, pa, pb, 0, ztop, ge, m_wall="Facade", m_reveal="Facade", depth=0.1, lod=lod)
    # side wall stubs closing the balcony ends
    for sx in (x0, x1):
        sgn = 1 if sx > 0 else -1
        mb.box(sx - 0.12 if sgn > 0 else sx, sx if sgn > 0 else sx + 0.12, y0 - bal, y0, 0 + zg - 0.18, ztop + 0.4, "Facade")
    # back: open corridor (outward walkway with solid parapet), doors, stair + elevator core
    cor = 1.3
    ab, bb = (x1, y1), (x0, y1)
    db, nb_, Lb = W.plan_dir(ab, bb)
    gb_cols = []
    for u in range(units):
        gb_cols.append((u * uw + 3.6, u * uw + 4.8))    # kitchen windows
    gb = W.Grid(gb_cols, [(zg + k * fh + 1.1, zg + k * fh + 2.1) for k in range(nfl)], (uw, fh), (0.0, zg))
    W.window_wall(mb, ab, bb, 0, ztop, gb, m_wall="Facade", m_reveal="Facade", depth=0.1, lod=lod)
    for k in range(nfl):
        z = zg + k * fh
        mb.box(x0, x1, y1, y1 + cor, z - 0.2, z, "Concrete", skip=("-y",))
        mb.box(x0, x1, y1 + cor - 0.15, y1 + cor, z, z + 1.15, "Facade", skip=("-y",) if False else ())
        if lod == 0:
            for u in range(units):
                xd = x1 - u * uw - 1.8
                mb.face([V((xd + 0.45, y1 + 0.01, z)), V((xd - 0.45, y1 + 0.01, z)), V((xd - 0.45, y1 + 0.01, z + 2.0)),
                         V((xd + 0.45, y1 + 0.01, z + 2.0))], "Metal")
                mb.box(xd - 0.1, xd + 0.1, y1 + 0.01, y1 + 0.05, z + 2.25, z + 2.3, "Emissive")   # corridor lamp
    mb.box(x0, x1, y1, y1 + cor, ztop - 0.2, ztop + 0.4, "Facade", skip=("-y",))
    # stair/elevator core at the back-right
    cx0, cx1 = x1 - 5.0, x1 - 0.5
    mb.box(cx0, cx1, y1 + cor, y1 + cor + 3.0, 0, ztop + 3.0, "Facade", skip=("-z",))
    if lod == 0:
        for k in range(nfl):
            z = zg + k * fh
            mb.face([V((cx1 - 0.6, y1 + cor + 3.01, z + 0.9)), V((cx0 + 0.6, y1 + cor + 3.01, z + 0.9)),
                     V((cx0 + 0.6, y1 + cor + 3.01, z + 1.6)), V((cx1 - 0.6, y1 + cor + 3.01, z + 1.6))], "WindowGlass",
                    uv=[(0, 0), (1, 0), (1, 0.7), (0, 0.7)], uv2=(3.3, 0.7))
    parapet(mb, rect(w, d), ztop, 0.6, 0.2)
    if lod == 0:
        water_tank(mb, -8, 1.0, ztop, 3.0, 2.2, 2.0)
        roof_box(mb, cx0, cx1, y1 - 3.5, y1, ztop, 3.0)
        for k in range(6):
            ac_unit(mb, -2 + k * 1.1, -2.5, ztop, 0.0)
        mb.box(x0 - 0.02, x1 + 0.02, y0 - 0.02, y0 + 0.02, zg - 0.5, zg - 0.18, "Trim")
    B.anchor("lamp_entrance", (0, y0 - 0.4, zg - 0.3), (0, 0, -1))
    B.anchor("roof_slot", (6, 0, ztop), (0, 0, 1))
    B.h = ztop + 3.0
    B.info["footprint_note"] = "balconies add 1.5 m on the front, the open corridor + core 4.3 m at the back"
    return mb



# ======================================================================================
# 5. 70s/80s concrete office: horizontal ribbon windows between deep spandrels, pilotis
# ======================================================================================
def office70s(lod, B, nfl=8):
    mb = MB()
    w, d = 28.0, 20.0
    zg, fh = 4.5, 3.6
    ztop = zg + nfl * fh          # 33.3
    x0, x1, y0, y1 = -w / 2, w / 2, -d / 2, d / 2
    body = rect(w, d)
    # ground floor recessed 2.4 m behind columns on the front, glazed lobby
    yr = y0 + 2.4
    storefront(mb, (x0, yr), (x1, yr), 0, zg, 5, lod, depth=0.3, m_pier="Concrete", shutters=(4,))
    for (a, b) in edges(rect(w, d))[1:]:
        dd, nn, L = W.plan_dir(a, b)
        if a[1] < y1 - 1 and b[1] < y1 - 1 and abs(a[0]) > w / 2 - 0.1 and abs(b[0]) > w / 2 - 0.1:
            pass
    # side/back ground walls (shortened on the front by the recess)
    for (a, b) in ((( x1, yr), (x1, y1)), ((x1, y1), (x0, y1)), ((x0, y1), (x0, yr))):
        dd, nn, L = W.plan_dir(a, b)
        W.wall_rect(mb, a, dd, nn, 0, L, 0, zg, "Concrete")
    mb.box(x0, x1, y0, yr, zg - 0.6, zg, "Concrete", skip=("+y", "+z"))        # soffit over the recess
    mb.face([V((x0, y0, zg - 0.6)), V((x0, yr, zg - 0.6)), V((x1, yr, zg - 0.6)), V((x1, y0, zg - 0.6))][::-1], "Concrete")
    for k in range(6):
        x = x0 + 0.5 + k * (w - 1.0) / 5
        mb.box(x - 0.4, x + 0.4, y0 + 0.1, y0 + 0.9, 0, zg - 0.6, "Concrete", skip=("-z", "+z"))
    if lod == 0:
        for k in range(5):
            x = x0 + 0.5 + (k + 0.5) * (w - 1.0) / 5
            mb.box(x - 0.3, x + 0.3, y0 + 1.0, y0 + 1.6, zg - 0.62, zg - 0.6, "Emissive", skip=("+z",))
            B.anchor("lamp_soffit_%d" % k, (x, y0 + 1.3, zg - 0.65), (0, 0, -1))
    # ribbon windows
    for i, (a, b) in enumerate(edges(body)):
        dd, nn, L = W.plan_dir(a, b)
        rows = [(zg + k * fh + 1.05, zg + k * fh + 3.05) for k in range(nfl)]
        cw, _ = snap_bay(L - 1.2, 1.8)
        g = W.Grid([(0.6, L - 0.6)], rows, (cw, fh), (0.6, zg))
        W.window_wall(mb, a, b, zg, ztop, g, m_wall="Facade", m_reveal="Concrete", depth=0.45, lod=lod)
        if lod == 0:
            for k in range(nfl):
                z = zg + k * fh + 1.05
                W.wall_box(mb, a, dd, nn, -0.05, L + 0.05, z - 0.12, z, 0, 0.22, "Facade", skip=("back",))
            # thin mullions every cell
            nm = int(round((L - 1.2) / cw))
            for k in range(1, nm):
                s_ = 0.6 + k * cw
                for r in rows:
                    W.wall_box(mb, a, dd, nn, s_ - 0.04, s_ + 0.04, r[0], r[1], -0.45, -0.37, "Trim", skip=("back", "top", "bottom"))
    coping(mb, body, ztop, 0.5, 0.15, "Facade")
    parapet(mb, body, ztop + 0.5, 0.5, 0.25)
    # penthouse + rooftop sign frame
    zr = ztop + 0.5
    roof_box(mb, -2, 8, 0, 8, zr, 3.8, "Facade")
    sy = y0 + 3.0
    sw, sh, sz = 14.0, 4.5, zr + 2.5
    if lod == 0:
        for x in (-sw / 2 + 0.5, 0, sw / 2 - 0.5):
            mb.beam(V((x, sy + 0.2, zr)), V((x, sy + 0.2, sz + sh)), 0.18, 0.18, "Metal")
            mb.beam(V((x, sy + 0.2, zr)), V((x, sy + 2.5, zr)), 0.12, 0.12, "Metal")
            mb.beam(V((x, sy + 2.5, zr)), V((x, sy + 0.25, sz + sh - 0.5)), 0.12, 0.12, "Metal")
        for z in (zr + 0.5, sz):
            mb.beam(V((-sw / 2, sy + 0.25, z)), V((sw / 2, sy + 0.25, z)), 0.12, 0.12, "Metal")
        mb.box(-sw / 2, sw / 2, sy - 0.8, sy - 0.1, sz - 0.12, sz, "Metal")      # catwalk
        rail(mb, [(-sw / 2, sy - 0.8), (sw / 2, sy - 0.8)], sz, 0.9, 2.0)
        for k in range(4):
            x = -sw / 2 + (k + 0.5) * sw / 4
            mb.beam(V((x, sy - 0.1, sz + sh + 0.1)), V((x, sy - 0.9, sz + sh + 0.35)), 0.06, 0.06, "Metal")
            B.anchor("lamp_sign_%d" % k, (x, sy - 0.9, sz + sh + 0.3), (0, -0.4, -1))
    mb.box(-sw / 2, sw / 2, sy, sy + 0.25, sz, sz + sh, "Trim", skip=("-y",))
    W.sign_face(mb, [(-sw / 2 + 0.1, sy - 0.01, sz + 0.1), (sw / 2 - 0.1, sy - 0.01, sz + 0.1),
                     (sw / 2 - 0.1, sy - 0.01, sz + sh - 0.1), (-sw / 2 + 0.1, sy - 0.01, sz + sh - 0.1)])
    B.anchor("sign_roof", (0, sy - 0.01, sz + sh / 2), (0, -1, 0), w=sw - 0.2, h=sh - 0.2)
    if lod == 0:
        water_tank(mb, -9, 5, zr, 3.0, 2.0, 2.0)
        for k in range(3):
            ac_unit(mb, 4 + k * 1.3, 8.6, zr, 0.0, 1.5)
    B.anchor("roof_slot", (-8, -2, zr), (0, 0, 1))
    B.h = sz + sh
    return mb


# ======================================================================================
# 6. Mid-rise multi-tenant ("zakkyo") building: a tenant sign band under every floor
# ======================================================================================
def midrise(lod, B, nfl=7):
    mb = MB()
    w, d = 14.0, 18.0
    zg, fh = 4.5, 3.4
    ztop = zg + nfl * fh          # 28.3
    x0, x1, y0, y1 = -w / 2, w / 2, -d / 2, d / 2
    a, b = (x0, y0), (x1, y0)
    d0, n0, _ = W.plan_dir(a, b)
    storefront(mb, a, b, 0, zg, 2, lod, depth=0.5, m_pier="FacadeAlt")
    # front: per floor a tenant sign band (0.15..1.05) then a full-width window (1.25..3.2)
    rows = [(zg + k * fh + 1.2, zg + k * fh + 3.2) for k in range(nfl)]
    g = W.Grid([(0.7, w - 2.6)], rows, (snap_bay(w - 3.3, 2.8)[0], fh), (0.7, zg))
    W.window_wall(mb, a, b, zg, ztop, g, m_wall="Facade", m_reveal="Trim", depth=0.2, lod=lod)
    for k in range(nfl):
        zf = zg + k * fh
        if lod == 0:
            W.wall_box(mb, a, d0, n0, 0.5, w - 2.4, zf + 0.1, zf + 1.1, 0, 0.18, "Trim", skip=("back",))
        W.sign_face(mb, [W.wall_pt(a, d0, n0, 0.6, zf + 0.18, 0.19), W.wall_pt(a, d0, n0, w - 2.5, zf + 0.18, 0.19),
                         W.wall_pt(a, d0, n0, w - 2.5, zf + 1.02, 0.19), W.wall_pt(a, d0, n0, 0.6, zf + 1.02, 0.19)])
        B.anchor("sign_floor%d" % (k + 2), ((x0 + 0.6 + x1 - 2.5) / 2, y0 - 0.19, zf + 0.6), (0, -1, 0), w=w - 3.1, h=0.84)
    # projecting vertical sign on the right edge of the front
    sx = x1 - 1.1
    zb, zt = zg + 0.6, ztop - 0.8
    if lod == 0:
        mb.box(sx - 0.3, sx + 0.3, y0 - 1.6, y0 - 0.2, zb, zt, "Trim", skip=("+x", "-x"))
        mb.box(sx - 0.06, sx + 0.06, y0 - 0.2, y0, zb + 1, zt - 1, "Metal")
    for side in (-1, 1):
        xx = sx + side * 0.302
        pts = [(xx, y0 - 0.2, zb), (xx, y0 - 1.6, zb), (xx, y0 - 1.6, zt), (xx, y0 - 0.2, zt)]
        if side < 0:
            pts = [pts[1], pts[0], pts[3], pts[2]]
        W.sign_face(mb, pts)
        B.anchor("sign_vert_%s" % ("L" if side > 0 else "R"), (xx, y0 - 0.9, (zb + zt) / 2), (side, 0, 0), w=1.4, h=zt - zb)
    # sides: tiled walls with small windows; back with stair windows
    for (pa, pb) in (((x1, y0), (x1, y1)), ((x0, y1), (x0, y0))):
        gs = W.Grid([(3.0, 4.6), (8.0, 9.6), (13.0, 14.6)], [(zg + k * fh + 1.0, zg + k * fh + 2.5) for k in range(nfl)],
                    (5.0, fh), (0.0, zg))
        W.window_wall(mb, pa, pb, 0, ztop, gs, m_wall="Facade", m_reveal="Facade", depth=0.12, sill_out=0.05, lod=lod)
    gb = W.Grid([(5.5, 8.5)], [(zg + k * fh + 1.6, zg + k * fh + 2.6) for k in range(nfl)], (w, fh), (0.0, zg))
    W.window_wall(mb, (x1, y1), (x0, y1), 0, ztop, gb, m_wall="Facade", m_reveal="Facade", depth=0.1, lod=lod)
    parapet(mb, rect(w, d), ztop, 1.0, 0.2)
    if lod == 0:
        coping(mb, rect(w, d), ztop + 0.8, 0.25, 0.1, "Trim")
        roof_box(mb, -6, -1.5, 3, 8.5, ztop, 3.0, "Facade")
        water_tank(mb, 3, 5, ztop, 2.4, 1.8, 1.8)
        for k in range(3):
            ac_unit(mb, -4 + k * 1.2, -6.5, ztop, 0.0, 1.2)
        W.wall_box(mb, a, d0, n0, 0, w, zg - 1.0, zg, 0, 0.3, "Trim", skip=("back",))
    W.sign_face(mb, [W.wall_pt(a, d0, n0, 0.2, zg - 0.95, 0.31), W.wall_pt(a, d0, n0, w - 0.2, zg - 0.95, 0.31),
                     W.wall_pt(a, d0, n0, w - 0.2, zg - 0.05, 0.31), W.wall_pt(a, d0, n0, 0.2, zg - 0.05, 0.31)])
    B.anchor("sign_shop", (0, y0 - 0.31, zg - 0.5), (0, -1, 0), w=w - 0.4, h=0.9)
    B.anchor("roof_slot", (-2, -4, ztop), (0, 0, 1))
    B.h = ztop + 1.05
    return mb


# ======================================================================================
# 7. Department store: blank decorated facade, huge sign panels, glass corner atrium
# ======================================================================================
def dept_store(lod, B):
    mb = MB()
    w, d = 48.0, 36.0
    x0, x1, y0, y1 = -w / 2, w / 2, -d / 2, d / 2
    ch = 9.0
    plan = [(x0, y0), (x1 - ch, y0), (x1, y0 + ch), (x1, y1), (x0, y1)]
    zg, fh, nfl = 6.0, 5.0, 6
    ztop = zg + nfl * fh       # 36
    for i, (a, b) in enumerate(edges(plan)):
        dd, nn, L = W.plan_dir(a, b)
        if i == 1:
            # glass atrium corner, full height
            storefront(mb, a, b, 0, zg, 2, lod, depth=0.4, m_pier="FacadeAlt")
            W.glass_wall(mb, a, b, zg, ztop, (snap_bay(L, 3.2)[0], fh), (0, zg))
            if lod == 0:
                curtain(mb, [a, b], zg, ztop, fh, 3.2, lod, fins=1, fin_depth=0.25, m_fin="Trim", band=True)
            continue
        if i in (0, 2):
            storefront(mb, a, b, 0, zg, max(2, int(L / 7)), lod, depth=0.5, m_pier="FacadeAlt", glass_h=4.6)
        else:
            W.wall_rect(mb, a, dd, nn, 0, L, 0, zg, "FacadeAlt")
        # upper: blank panels, a restaurant ribbon on the top floor
        zr = zg + (nfl - 1) * fh
        g = W.Grid([(1.5, L - 1.5)], [(zr + 1.2, zr + 4.2)], (snap_bay(L - 3, 3.0)[0], fh), (1.5, zr))
        W.window_wall(mb, a, b, zg, ztop, g, m_wall="Facade", m_reveal="Trim", depth=0.3, lod=lod)
        if lod == 0:
            nf = int(L / 3.0)
            for k in range(1, nf):
                s_ = k * L / nf
                W.wall_box(mb, a, dd, nn, s_ - 0.25, s_ + 0.25, zg, zr + 0.6, 0, 0.35, "FacadeAlt", skip=("back",))
            W.wall_box(mb, a, dd, nn, 0, L, zg - 0.2, zg + 0.5, 0, 0.6, "FacadeAlt", skip=("back",))
            W.wall_box(mb, a, dd, nn, 0, L, zr + 0.6, zr + 1.0, 0, 0.45, "Trim", skip=("back",))
    parapet(mb, plan, ztop, 1.2, 0.3, m_out="FacadeAlt")
    # canopy over the main front
    if lod == 0:
        mb.box(x0 + 2, x1 - ch - 1, y0 - 3.5, y0, zg - 1.4, zg - 1.0, "Trim")
        mb.box(x0 + 2.2, x1 - ch - 1.2, y0 - 3.3, y0 - 3.1, zg - 1.45, zg - 1.4, "Emissive", skip=("+z",))
    # big blank sign panels: vertical banner at the front-left corner, top band front + side
    vx, vy = x0 + 3.0, y0 - 1.4
    vz0, vz1 = zg + 2.0, ztop - 1.0
    mb.box(vx - 0.5, vx + 0.5, vy - 0.0, y0, vz0, vz1, "Trim", skip=("-y", "+x", "-x") if False else ("+y",))
    W.sign_face(mb, [(vx - 1.8, vy - 0.02, vz0), (vx + 1.8, vy - 0.02, vz0), (vx + 1.8, vy - 0.02, vz1), (vx - 1.8, vy - 0.02, vz1)])
    mb.box(vx - 1.85, vx + 1.85, vy, vy + 0.4, vz0 - 0.05, vz1 + 0.05, "Trim", skip=("-y",))
    B.anchor("sign_banner", (vx, vy - 0.02, (vz0 + vz1) / 2), (0, -1, 0), w=3.6, h=vz1 - vz0)
    zb0, zb1 = zg + (nfl - 2) * fh + 0.6, zg + (nfl - 1) * fh + 0.4
    for nm, (a, b) in (("sign_band_front", plan[0:2]), ("sign_band_side", (plan[3], plan[4]))):
        dd, nn, L = W.plan_dir(a, b)
        s0_, s1_ = (8.0, L - 3.0) if nm == "sign_band_front" else (4.0, L - 4.0)
        W.wall_box(mb, a, dd, nn, s0_ - 0.2, s1_ + 0.2, zb0 - 0.2, zb1 + 0.2, 0.35, 0.6, "Trim", skip=("back",))
        W.sign_face(mb, [W.wall_pt(a, dd, nn, s0_, zb0, 0.61), W.wall_pt(a, dd, nn, s1_, zb0, 0.61),
                         W.wall_pt(a, dd, nn, s1_, zb1, 0.61), W.wall_pt(a, dd, nn, s0_, zb1, 0.61)])
        c = W.wall_pt(a, dd, nn, (s0_ + s1_) / 2, (zb0 + zb1) / 2, 0.61)
        B.anchor(nm, tuple(c), tuple(nn), w=s1_ - s0_, h=zb1 - zb0)
    # rooftop: machinery, tanks, a crown sign over the corner
    if lod == 0:
        roof_box(mb, -10, 4, 4, 14, ztop, 5.0, "FacadeAlt")
        for k in range(5):
            ac_unit(mb, -18 + k * 1.6, 12, ztop, 0.0, 1.8)
        water_tank(mb, 10, 10, ztop, 3.5, 2.5, 2.2)
    cc = V(((x1 - ch / 2) - 1.5, (y0 + ch / 2) - 1.5, ztop + 1.2))
    nrm = V((1, -1, 0)).normalized()
    t = V((-nrm.y, nrm.x, 0))
    hw, hz = 6.0, 5.0
    pts = [cc - t * hw, cc + t * hw, cc + t * hw + V((0, 0, hz)), cc - t * hw + V((0, 0, hz))]
    if lod == 0:
        for p in (cc - t * (hw - 0.5), cc + t * (hw - 0.5)):
            mb.beam(p + V((0, 0, 0)) + nrm * -0.5, p + V((0, 0, hz)) + nrm * -0.5, 0.2, 0.2, "Metal")
    W.sign_face(mb, pts)
    sub = MB()
    sub.face([p - nrm * 0.3 for p in pts[::-1]], "Trim")
    mb.merge(sub)
    B.anchor("sign_crown", tuple(cc + V((0, 0, hz / 2))), tuple(nrm), w=2 * hw, h=hz)
    for i, (x, y) in enumerate([(x0 + 0.5, y0 + 0.5), (x0 + 0.5, y1 - 0.5), (x1 - 0.5, y1 - 0.5)]):
        B.anchor("light_red_%d" % i, (x, y, ztop + 1.4), (0, 0, 1))
    B.anchor("roof_slot", (-14, -8, ztop), (0, 0, 1))
    B.h = ztop + 6.2
    return mb


# ======================================================================================
# 8. Parking structure: open decks, parapets with cable rails, visible ramp, strip lights
# ======================================================================================
def parking(lod, B):
    mb = MB()
    w, d = 30.0, 46.0
    x0, x1, y0, y1 = -w / 2, w / 2, -d / 2, d / 2
    fh, nd = 3.0, 4
    rx0, rx1 = x1 - 7.0, x1 - 0.5      # ramp lane (right side), cut out of the slabs
    ry0, ry1 = y0 + 8.0, y1 - 8.0
    for k in range(nd + 1):
        z = k * fh
        t = 0.3
        if k > 0:
            # slab with a hole over the ramp lane
            mb.box(x0, rx0, y0, y1, z - t, z, "Concrete")
            mb.box(rx0, x1, y0, ry0, z - t, z, "Concrete")
            mb.box(rx0, x1, ry1, y1, z - t, z, "Concrete")
            mb.box(rx1, x1, ry0, ry1, z - t, z, "Concrete")
        if k < nd and lod == 0:
            # ramp from this level up to the next, inside the lane
            zr0 = z if k > 0 else 0.0
            sub = MB()
            p = [V((rx0, ry0, zr0)), V((rx1, ry0, zr0)), V((rx1, ry1, z + fh)), V((rx0, ry1, z + fh))]
            sub.face(p, "Concrete")
            sub.face([q - V((0, 0, 0.3)) for q in p[::-1]], "Concrete")
            mb.merge(sub)
        # parapet upturn + cable rails on the perimeter, on every deck above ground
        if k > 0:
            for (a, b) in edges(rect(w, d)):
                dd, nn, L = W.plan_dir(a, b)
                W.wall_box(mb, a, dd, nn, 0, L, z, z + 0.95, -0.2, 0.05, "Concrete", skip=())
                if lod == 0 and k < nd:
                    for zc in (z + 1.25, z + 1.55):
                        W.wall_box(mb, a, dd, nn, 0, L, zc, zc + 0.04, -0.1, -0.06, "Metal", skip=("back", "left", "right"))
                W.wall_box(mb, a, dd, nn, 0, L, z - 0.5, z, 0.0, 0.08, "Concrete", skip=("back", "top"))
        # columns (LOD1: perimeter only)
        if k < nd:
            for cx in ((x0 + 0.4, 0.0 - 3.5, rx0 - 0.3, x1 - 0.4) if lod == 0 else (x0 + 0.4, x1 - 0.4)):
                for j in range(6 if lod == 0 else 3):
                    cy = y0 + 0.4 + j * (d - 0.8) / (5 if lod == 0 else 2)
                    mb.box(cx - 0.35, cx + 0.35, cy - 0.35, cy + 0.35, z, z + fh - 0.3, "Concrete", skip=("-z", "+z"))
        # strip lights under the slab of the next deck (visible through the open sides)
        if k < nd:
            zl = (k + 1) * fh - 0.32
            for lx in (x0 + 4, x0 + 10, 0.0 + 2.0):
                mb.box(lx - 0.08, lx + 0.08, y0 + 2, y1 - 2, zl - 0.06, zl, "Emissive", skip=("+z",))
    # ground: entrance opening on the front with a booth and barrier arm
    zt = nd * fh
    if lod == 0:
        mb.box(x0 + 2, x0 + 3.6, y0 + 0.8, y0 + 2.6, 0, 2.4, "Facade")
        mb.box(x0 + 1.9, x0 + 3.7, y0 + 0.7, y0 + 2.7, 2.4, 2.6, "Trim")
        mb.face([V((x0 + 2.2, y0 + 0.79, 1.0)), V((x0 + 3.4, y0 + 0.79, 1.0)), V((x0 + 3.4, y0 + 0.79, 2.1)),
                 V((x0 + 2.2, y0 + 0.79, 2.1))], "WindowGlass", uv=[(0, 0), (1.2, 0), (1.2, 1.1), (0, 1.1)], uv2=(1.2, 1.1))
        mb.box(x0 + 4.0, x0 + 4.4, y0 + 1.6, y0 + 2.0, 0, 1.0, "Metal")
        mb.box(x0 + 4.2, x0 + 7.8, y0 + 1.75, y0 + 1.85, 0.95, 1.05, "Reflector")
        rail(mb, [(x0 + 7, y1 - 2), (x0 + 7, y1 - 6)], zt, 1.0, 2.0)
        for i, (lx, ly) in enumerate([(x0 + 6, y0 + 8), (x0 + 6, y1 - 8), (rx0 - 4, 0.0)]):
            mb.cyl(lx, ly, zt, 0.08, 6.0, "Metal", n=6)
            mb.box(lx - 0.4, lx + 0.4, ly - 0.15, ly + 0.15, zt + 5.8, zt + 6.0, "Metal")
            mb.box(lx - 0.35, lx + 0.35, ly - 0.12, ly + 0.12, zt + 5.78, zt + 5.8, "Emissive", skip=("+z",))
            B.anchor("lamp_roof_%d" % i, (lx, ly, zt + 5.75), (0, 0, -1))
        # stair tower at the back-left
        mb.box(x0 - 3.5, x0, y1 - 7, y1 - 1, 0, zt + 2.6, "Facade", skip=("-z",))
        for k in range(nd + 1):
            mb.face([V((x0 - 3.51, y1 - 6, k * fh + 0.9)), V((x0 - 3.51, y1 - 2, k * fh + 0.9)) if False else V((x0 - 3.51, y1 - 6, k * fh + 0.9)),
                     V((x0 - 3.51, y1 - 6, k * fh + 2.0)), V((x0 - 3.51, y1 - 2, k * fh + 2.0))], "WindowGlass")
    # vertical blank sign at the front-right corner (game writes the parking mark on it)
    sx, sy = x1 - 1.0, y0 - 0.9
    mb.box(sx - 0.35, sx + 0.35, sy - 1.2, sy + 0.1, 3.5, zt + 3.5, "Trim", skip=("+x", "-x"))
    for side in (-1, 1):
        xx = sx + side * 0.352
        pts = [(xx, sy + 0.1, 3.5), (xx, sy - 1.2, 3.5), (xx, sy - 1.2, zt + 3.5), (xx, sy + 0.1, zt + 3.5)]
        if side < 0:
            pts = [pts[1], pts[0], pts[3], pts[2]]
        W.sign_face(mb, pts)
        B.anchor("sign_vert_%s" % ("L" if side > 0 else "R"), (xx, sy - 0.55, (3.5 + zt + 3.5) / 2), (side, 0, 0),
                 w=1.3, h=zt)
    W.sign_face(mb, [(sx - 0.34, sy - 1.21, 3.5), (sx + 0.34, sy - 1.21, 3.5), (sx + 0.34, sy - 1.21, zt + 3.5), (sx - 0.34, sy - 1.21, zt + 3.5)])
    B.anchor("sign_vert_front", (sx, sy - 1.21, (zt + 7) / 2), (0, -1, 0), w=0.68, h=zt)
    B.anchor("entrance", (x0 + 6, y0, 0.0), (0, -1, 0))
    B.h = zt + 6.0
    B.info["footprint_note"] = "stair tower adds 3.5 m on the left (-X); the vertical sign sticks 2.1 m out on the front"
    return mb


# ======================================================================================
# 9. Elevated station: viaduct with piers, two side platforms with canopies, catenary masts,
#    a glazed concourse below and a stair housing down to the street
# ======================================================================================
def station(lod, B):
    mb = MB()
    L, w = 84.0, 15.0
    x0, x1 = -L / 2, L / 2
    zd0, zd1 = 8.0, 9.2           # deck
    zp = 10.3                     # platform top
    plat_w = 3.4
    # piers + cap beams
    for k in range(9):
        x = x0 + 2 + k * (L - 4) / 8
        for y in (-4.2, 4.2):
            mb.box(x - 0.8, x + 0.8, y - 0.8, y + 0.8, 0, zd0 - 1.2, "Concrete", skip=("-z", "+z"))
        mb.box(x - 1.0, x + 1.0, -w / 2 + 0.5, w / 2 - 0.5, zd0 - 1.2, zd0, "Concrete")
    # deck girder with fascia
    mb.box(x0, x1, -w / 2, w / 2, zd0, zd1, "Concrete")
    for sy in (-1, 1):
        y = sy * w / 2
        mb.box(x0, x1, y - (0.25 if sy > 0 else 0), y + (0.25 if sy < 0 else 0), zd0 - 0.5, zd1 + 0.3, "Concrete")
    # platforms (side) + track bed
    for sy in (-1, 1):
        ya, yb = sy * (w / 2 - 0.25), sy * (w / 2 - 0.25 - plat_w)
        mb.box(x0 + 4, x1 - 4, min(ya, yb), max(ya, yb), zd1, zp, "Concrete")
        ye = yb - sy * 0.0
        mb.box(x0 + 4, x1 - 4, min(ye, ye + sy * 0.4), max(ye, ye + sy * 0.4), zp, zp + 0.01, "Reflector", skip=("-z",))
        if lod == 0:
            # platform-edge yellow line is left to a decal; a back fence + canopy
            yf = ya - sy * 0.15
            for k in range(8):
                xx = x0 + 6 + k * (L - 12) / 7
                mb.box(xx - 0.12, xx + 0.12, yf - 0.12, yf + 0.12, zp, zp + 3.6, "Metal", skip=("-z",))
                mb.beam(V((xx, yf, zp + 3.6)), V((xx, yf - sy * 2.6, zp + 3.95)), 0.16, 0.2, "Metal")
            for k in range(14):
                xx = x0 + 6 + k * (L - 12) / 13
                mb.box(xx - 0.35, xx + 0.35, min(yf, yf - sy * 2.6) + 0.6, max(yf, yf - sy * 2.6) - 0.6, zp + 3.45, zp + 3.5,
                       "Emissive", skip=("+z",))
            mb.box(x0 + 4, x1 - 4, yf - 0.05, yf + 0.05, zp, zp + 1.6, "Metal")
            for k in range(3):
                xs = x0 + 18 + k * 24
                mb.box(xs - 0.06, xs + 0.06, yb + sy * 1.2 - 0.06, yb + sy * 1.2 + 0.06, zp, zp + 2.3, "Metal")
                mb.box(xs - 0.8, xs + 0.8, yb + sy * 1.2 - 0.08, yb + sy * 1.2 + 0.08, zp + 2.3, zp + 2.75, "Trim")
                # station-name boards: blank SignPanel facing the tracks
                yy = yb + sy * 1.2 - sy * 0.081
                pts = [(xs - 0.75, yy, zp + 2.33), (xs + 0.75, yy, zp + 2.33), (xs + 0.75, yy, zp + 2.72), (xs - 0.75, yy, zp + 2.72)]
                if sy < 0:
                    pts = [pts[1], pts[0], pts[3], pts[2]]
                W.sign_face(mb, pts)
                B.anchor("sign_platform_%s%d" % ("S" if sy < 0 else "N", k), (xs, yy, zp + 2.52), (0, -sy, 0), w=1.5, h=0.39)
        # canopy roof (gently sloped, towards the tracks)
        yf = ya - sy * 0.15
        yo = yf - sy * 3.0
        roof = [V((x0 + 4.5, yf + sy * 0.3, zp + 3.75)), V((x1 - 4.5, yf + sy * 0.3, zp + 3.75)),
                V((x1 - 4.5, yo, zp + 4.1)), V((x0 + 4.5, yo, zp + 4.1))]
        if sy < 0:
            roof = roof[::-1]
        sub = MB()
        sub.face(roof, "Roof")
        sub.face([p + V((0, 0, -0.12)) for p in roof[::-1]], "Metal")
        mb.merge(sub)
        mb.box(x0 + 4.5, x1 - 4.5, min(yo, yo + sy * 0.25), max(yo, yo + sy * 0.25), zp + 3.7, zp + 4.25, "Trim")
    # rails (2 tracks)
    if lod == 0:
        for yc in (-1.9, 1.9):
            mb.box(x0, x1, yc - 1.3, yc + 1.3, zd1, zd1 + 0.25, "Concrete", skip=("-z",))
            for yr in (yc - 0.53, yc + 0.53):
                mb.box(x0, x1, yr - 0.04, yr + 0.04, zd1 + 0.25, zd1 + 0.42, "Metal", skip=("-z",))
        # catenary masts with crossbeams
        for k in range(5):
            xx = x0 + 2 + k * (L - 4) / 4
            for sy in (-1, 1):
                mb.box(xx - 0.15, xx + 0.15, sy * (w / 2 - 0.1) - 0.15, sy * (w / 2 - 0.1) + 0.15, zd1, zd1 + 7.2, "Metal", skip=("-z",))
            mb.box(xx - 0.12, xx + 0.12, -w / 2, w / 2, zd1 + 6.9, zd1 + 7.2, "Metal")
            for yc in (-1.9, 1.9):
                mb.box(xx - 0.03, xx + 0.03, yc - 0.03, yc + 0.03, zd1 + 5.4, zd1 + 6.9, "Metal")
        for yc in (-1.9, 1.9):
            mb.box(x0, x1, yc - 0.01, yc + 0.01, zd1 + 5.4, zd1 + 5.42, "Metal", skip=("-z",))
    # concourse below (glazed, lit), between piers 5..7 on the front side
    cx0, cx1 = 12.0, 32.0
    cy0, cy1 = -w / 2 + 0.5, w / 2 - 0.5
    zc = zd0 - 1.25
    storefront(mb, (cx0, cy0), (cx1, cy0), 0, zc, 4, lod, depth=0.3, m_pier="Facade", transom=False)
    for (a, b) in (((cx1, cy0), (cx1, cy1)), ((cx1, cy1), (cx0, cy1)), ((cx0, cy1), (cx0, cy0))):
        dd, nn, LL = W.plan_dir(a, b)
        W.wall_rect(mb, a, dd, nn, 0, LL, 0, zc, "Facade")
    cap(mb, rect(cx1 - cx0, cy1 - cy0, (cx0 + cx1) / 2, 0), zc, "Concrete", down=True)
    W.sign_face(mb, [(cx0 + 3, cy0 - 0.4, zc - 1.1), (cx1 - 3, cy0 - 0.4, zc - 1.1), (cx1 - 3, cy0 - 0.4, zc - 0.2), (cx0 + 3, cy0 - 0.4, zc - 0.2)])
    mb.box(cx0 + 2.9, cx1 - 2.9, cy0 - 0.39, cy0, zc - 1.2, zc - 0.1, "Trim", skip=("-y",))
    B.anchor("sign_concourse", ((cx0 + cx1) / 2, cy0 - 0.4, zc - 0.65), (0, -1, 0), w=cx1 - cx0 - 6, h=0.9)
    # stair housing from the street (front) up to the deck, on the left of the concourse
    sx0, sx1 = cx0 - 5.5, cx0 - 1.0
    sy0 = -w / 2 - 9.0
    sub = MB()
    side_l = [V((sx0, sy0, 0)), V((sx0, -w / 2, 0)), V((sx0, -w / 2, zd1 + 3.2)), V((sx0, sy0 + 1.5, 3.4)), V((sx0, sy0, 3.4))]
    side_r = [V((sx1, p.y, p.z)) for p in side_l]
    sub.face(side_l[::-1], "Facade")
    sub.face(side_r, "Facade")
    for i in range(len(side_l)):
        j = (i + 1) % len(side_l)
        if i == 1:
            continue
        sub.face([side_l[i], side_l[j], side_r[j], side_r[i]], "Roof" if i in (2, 3) else "Facade")
    mb.merge(sub)
    mb.face([V((sx0 + 0.5, sy0 - 0.01, 0.0)), V((sx1 - 0.5, sy0 - 0.01, 0.0)), V((sx1 - 0.5, sy0 - 0.01, 2.8)),
             V((sx0 + 0.5, sy0 - 0.01, 2.8))], "WindowGlass", uv=[(0, 0), (3.5, 0), (3.5, 2.8), (0, 2.8)], uv2=(3.5, 2.8))
    if lod == 0:
        g = W.Grid([(1.5, 14.5)], [(5.0, 8.0)], (3.25, 3.0), (1.5, 5.0))
        W.window_wall(mb, (sx1, sy0), (sx1, -w / 2), 0, 0.0001, g, lod=1) if False else None
        for k in range(4):
            yy = sy0 + 2.0 + k * 3.2
            zz = 3.4 + (yy - sy0 - 1.5) / (-w / 2 - sy0 - 1.5) * (zd1 + 3.2 - 3.4) - 1.6
            mb.face([V((sx0 - 0.01, yy + 2.4, zz)), V((sx0 - 0.01, yy, zz)), V((sx0 - 0.01, yy, zz + 1.0)),
                     V((sx0 - 0.01, yy + 2.4, zz + 1.0))], "WindowGlass", uv=[(0, 0), (2.4, 0), (2.4, 1), (0, 1)], uv2=(2.4, 1.0))
    B.anchor("sign_entrance", ((sx0 + sx1) / 2, sy0 - 0.01, 3.0), (0, -1, 0), w=sx1 - sx0, h=0.4)
    B.anchor("lamp_entrance", ((sx0 + sx1) / 2, sy0 - 0.4, 3.2), (0, 0, -1))
    for i, x in enumerate((x0 + 1, x1 - 1)):
        B.anchor("light_red_%d" % i, (x, 0, zd1 + 7.4), (0, 0, 1))
    B.h = zd1 + 7.2
    B.info["footprint_note"] = "track axis along X (Godot X); the street stair housing sticks 9 m out on the front"
    B.info["deck_height"] = zd1
    B.info["platform_height"] = zp
    return mb


# ======================================================================================
# 10. Row of three 2-storey shops with roll shutters, awnings and a tiled pitched roof
# ======================================================================================
def shops2(lod, B):
    mb = MB()
    w, d = 18.0, 10.0
    x0, x1, y0, y1 = -w / 2, w / 2, -d / 2, d / 2
    zg, z2 = 3.6, 6.6
    a, b = (x0, y0), (x1, y0)
    d0, n0, _ = W.plan_dir(a, b)
    # three shops of 6 m; middle one closed with a shutter
    for k in range(3):
        pa, pb = (x0 + k * 6, y0), (x0 + (k + 1) * 6, y0)
        storefront(mb, pa, pb, 0, zg - 0.9, 1, lod, depth=0.35, shutters=(0,) if k == 1 else (), m_pier="FacadeAlt")
        W.wall_rect(mb, pa, d0, n0, 0, 6, zg - 0.9, zg, "FacadeAlt")
        # sign band per shop
        W.sign_face(mb, [W.wall_pt(pa, d0, n0, 0.3, zg - 0.8, 0.12), W.wall_pt(pa, d0, n0, 5.7, zg - 0.8, 0.12),
                         W.wall_pt(pa, d0, n0, 5.7, zg - 0.1, 0.12), W.wall_pt(pa, d0, n0, 0.3, zg - 0.1, 0.12)])
        if lod == 0:
            W.wall_box(mb, pa, d0, n0, 0.25, 5.75, zg - 0.85, zg - 0.05, 0, 0.11, "Trim", skip=("back",))
        B.anchor("sign_shop%d" % k, (x0 + k * 6 + 3, y0 - 0.12, zg - 0.45), (0, -1, 0), w=5.4, h=0.7)
        if k != 1:
            awning(mb, pa, pb, 0.4, 5.6, zg - 0.95, 1.2, 0.55, lod)
            B.anchor("lamp_shop%d" % k, (x0 + k * 6 + 3, y0 - 0.6, zg - 1.0), (0, 0, -1))
    # upper floor: windows with small railings
    cols = []
    for k in range(3):
        cols += [(k * 6 + 0.8, k * 6 + 2.6), (k * 6 + 3.4, k * 6 + 5.2)]
    g = W.Grid(cols, [(zg + 0.9, zg + 2.4)], (3.0, 3.0), (0.0, zg))
    W.window_wall(mb, a, b, zg, z2, g, m_wall="Facade", m_reveal="Trim", depth=0.12, sill_out=0.06, lod=lod)
    if lod == 0:
        for (c0, c1) in cols:
            W.wall_box(mb, a, d0, n0, c0 - 0.05, c1 + 0.05, zg + 1.25, zg + 1.3, 0.25, 0.3, "Metal", skip=())
            for t in range(6):
                s_ = c0 + (c1 - c0) * t / 5
                W.wall_box(mb, a, d0, n0, s_ - 0.015, s_ + 0.015, zg + 0.85, zg + 1.25, 0.26, 0.29, "Metal", skip=("back",))
        for k in range(3):
            ac_unit(mb, x0 + k * 6 + 3.0, y0 - 0.16, zg + 0.05, 0.0, 0.8)
        W.wall_box(mb, a, d0, n0, 0, w, zg - 0.05, zg + 0.1, 0, 0.15, "Trim", skip=("back",))
    for (pa, pb) in (((x1, y0), (x1, y1)), ((x1, y1), (x0, y1)), ((x0, y1), (x0, y0))):
        dd, nn, LL = W.plan_dir(pa, pb)
        if pa[1] > 0:
            gb = W.Grid([(2.0, 3.2), (8.0, 9.2), (14.0, 15.2)], [(zg + 1.0, zg + 2.2)], (6.0, 3.0), (0.0, zg))
            W.window_wall(mb, pa, pb, 0, z2, gb, m_wall="Facade", m_reveal="Facade", depth=0.1, lod=lod)
        else:
            W.wall_rect(mb, pa, dd, nn, 0, LL, 0, z2, "Facade")
    # pitched roof, ridge along X, eaves overhang
    ov = 0.6
    zr = z2 + 2.2
    e0, e1 = x0 - 0.3, x1 + 0.3
    front = [V((e0, y0 - ov, z2 - 0.1)), V((e1, y0 - ov, z2 - 0.1)), V((e1, 0, zr)), V((e0, 0, zr))]
    back = [V((e1, y1 + ov, z2 - 0.1)), V((e0, y1 + ov, z2 - 0.1)), V((e0, 0, zr)), V((e1, 0, zr))]
    mb.face(front, "RoofTile")
    mb.face(back, "RoofTile")
    mb.face([p + V((0, 0, -0.15)) for p in front[::-1]], "Trim")
    mb.face([p + V((0, 0, -0.15)) for p in back[::-1]], "Trim")
    for sx in (x0, x1):
        tri = [V((sx, y0, z2)), V((sx, y1, z2)), V((sx, 0, zr - 0.05))]
        mb.face(tri if sx > 0 else tri[::-1], "Facade")
    if lod == 0:
        mb.box(e0, e1, -0.12, 0.12, zr - 0.05, zr + 0.15, "RoofTile")
        mb.box(e0, e1, y0 - ov - 0.15, y0 - ov, z2 - 0.3, z2 - 0.1, "Metal")          # gutter
        mb.cyl(x1 - 0.2, y0 - ov + 0.05, 0, 0.05, z2 - 0.2, "Metal", n=6)
        # small TV antenna on the ridge
        mb.tube(V((5, 0, zr)), V((5, 0, zr + 2.0)), 0.025, "Metal", n=4)
        for k in range(4):
            mb.tube(V((4.4, 0, zr + 1.4 + k * 0.15)), V((5.6, 0, zr + 1.4 + k * 0.15)), 0.01, "Metal", n=4)
    B.h = zr + 0.15
    return mb


# ======================================================================================
# 11. 3-storey corner shop: eave over the ground floor, vertical corner sign, grilles
# ======================================================================================
def shops3(lod, B):
    mb = MB()
    w, d = 10.0, 12.0
    x0, x1, y0, y1 = -w / 2, w / 2, -d / 2, d / 2
    zg, fh = 3.8, 3.0
    ztop = zg + 2 * fh
    # ground floor: front + right side are shop fronts (corner shop)
    storefront(mb, (x0, y0), (x1, y0), 0, zg - 0.8, 2, lod, depth=0.3, m_pier="Trim")
    storefront(mb, (x1, y0), (x1, y1), 0, zg - 0.8, 2, lod, depth=0.3, m_pier="Trim", shutters=(1,))
    for (pa, pb) in (((x0, y0), (x1, y0)), ((x1, y0), (x1, y1))):
        dd, nn, LL = W.plan_dir(pa, pb)
        W.wall_rect(mb, pa, dd, nn, 0, LL, zg - 0.8, zg, "FacadeAlt")
    for (pa, pb) in (((x1, y1), (x0, y1)), ((x0, y1), (x0, y0))):
        dd, nn, LL = W.plan_dir(pa, pb)
        W.wall_rect(mb, pa, dd, nn, 0, LL, 0, zg, "FacadeAlt")
    # tiled eave (hisashi) wrapping front + right side
    if lod == 0:
        for (pa, pb, s0_, s1_) in (((x0, y0), (x1, y0), 0.0, w + 0.9), ((x1, y0), (x1, y1), -0.9, d)):
            dd, nn, LL = W.plan_dir(pa, pb)
            Q = lambda s, z, o: W.wall_pt(pa, dd, nn, s, z, o)
            mb.face([Q(s0_, zg - 0.55, 0.9), Q(s1_, zg - 0.55, 0.9), Q(s1_, zg - 0.05, 0), Q(s0_, zg - 0.05, 0)], "RoofTile")
            mb.face([Q(s0_, zg - 0.05, 0), Q(s1_, zg - 0.05, 0), Q(s1_, zg - 0.6, 0.9), Q(s0_, zg - 0.6, 0.9)], "Trim")
        # lantern-free: a row of small downlights under the eave
        for k in range(4):
            B.anchor("lamp_eave_%d" % k, (x0 + 1.5 + k * 2.4, y0 - 0.5, zg - 0.7), (0, 0, -1))
    for nm, (pa, pb) in (("sign_shop_front", ((x0, y0), (x1, y0))), ("sign_shop_side", ((x1, y0), (x1, y1)))):
        dd, nn, LL = W.plan_dir(pa, pb)
        W.sign_face(mb, [W.wall_pt(pa, dd, nn, 0.6, zg + 0.1, 0.05), W.wall_pt(pa, dd, nn, LL - 0.6, zg + 0.1, 0.05),
                         W.wall_pt(pa, dd, nn, LL - 0.6, zg + 0.8, 0.05), W.wall_pt(pa, dd, nn, 0.6, zg + 0.8, 0.05)])
        B.anchor(nm, tuple(W.wall_pt(pa, dd, nn, LL / 2, zg + 0.45, 0.05)), tuple(nn), w=LL - 1.2, h=0.7)
    # upper floors: windows with steel grilles
    for i, (pa, pb) in enumerate(edges(rect(w, d))):
        dd, nn, LL = W.plan_dir(pa, pb)
        nb = int(LL / 3.3)
        bw = LL / nb
        cols = [(k * bw + 0.6, (k + 1) * bw - 0.6) for k in range(nb)]
        rows = [(zg + k * fh + 1.0, zg + k * fh + 2.4) for k in range(2)]
        g = W.Grid(cols, rows, (bw, fh), (0.0, zg))
        W.window_wall(mb, pa, pb, zg, ztop, g, m_wall="Facade", m_reveal="Facade", depth=0.12, lod=lod)
        if lod == 0 and i in (0, 1):
            for (c0, c1) in cols:
                for (r0, r1) in rows:
                    for t in range(5):
                        s_ = c0 + (c1 - c0) * (t + 0.5) / 5
                        W.wall_box(mb, pa, dd, nn, s_ - 0.012, s_ + 0.012, r0, r1, 0.05, 0.08, "Metal", skip=("back",))
                    W.wall_box(mb, pa, dd, nn, c0, c1, (r0 + r1) / 2 - 0.015, (r0 + r1) / 2 + 0.015, 0.05, 0.08, "Metal", skip=("back",))
    parapet(mb, rect(w, d), ztop, 0.8, 0.2)
    # vertical sign box on the front-right corner, at 45 degrees
    cz0, cz1 = zg + 0.4, ztop + 1.8
    cc = V((x1 + 0.55, y0 - 0.55, 0))
    nrm = V((1, -1, 0)).normalized()
    t = V((-nrm.y, nrm.x, 0))
    for side in (-1, 1):
        nn = t * side
        c = cc + nn * 0.25
        tt = V((-nn.y, nn.x, 0))
        pts = [c - tt * 0.6 + V((0, 0, cz0)), c + tt * 0.6 + V((0, 0, cz0)), c + tt * 0.6 + V((0, 0, cz1)), c - tt * 0.6 + V((0, 0, cz1))]
        W.sign_face(mb, pts)
        B.anchor("sign_corner_%s" % ("L" if side > 0 else "R"), tuple(c + V((0, 0, (cz0 + cz1) / 2))), tuple(nn), w=1.2, h=cz1 - cz0)
    if lod == 0:
        mb.obox((cc.x, cc.y, (cz0 + cz1) / 2), (1.2, 0.48, cz1 - cz0), math.atan2(t.y, t.x), "Trim")
        mb.beam(V((x1 - 0.1, y0 + 0.1, cz0 + 1)), cc + V((0, 0, cz0 + 1)), 0.1, 0.1, "Metal")
        mb.beam(V((x1 - 0.1, y0 + 0.1, cz1 - 1)), cc + V((0, 0, cz1 - 1)), 0.1, 0.1, "Metal")
        water_tank(mb, -2.5, 3, ztop, 2.0, 1.5, 1.4)
        for k in range(2):
            ac_unit(mb, x0 - 0.16, y1 - 3 - k * 2.0, zg + k * fh + 0.2, -math.pi / 2, 0.8)
        mb.cyl(x0 + 0.15, y0 - 0.12, 0, 0.05, ztop, "Metal", n=6)
    B.h = cz1
    return mb


# ======================================================================================
# 12. Harbor warehouse: gable roof, corrugated cladding, roller doors with dock + canopy
# ======================================================================================
def warehouse(lod, B):
    mb = MB()
    w, d = 44.0, 26.0
    x0, x1, y0, y1 = -w / 2, w / 2, -d / 2, d / 2
    zw, zr = 9.0, 11.2
    a, b = (x0, y0), (x1, y0)
    d0, n0, _ = W.plan_dir(a, b)
    ndoor = 4
    pitch = (w - 10.0) / ndoor
    dock_h = 1.2
    # front: cladding with roller doors at dock height + office annex on the left
    ss = [0.0, 10.0]
    for k in range(ndoor):
        c = 10.0 + (k + 0.5) * pitch
        ss += [c - 2.6, c + 2.6]
    ss.append(w)
    W.wall_rect(mb, a, d0, n0, 0, 10.0, 0, zw, "Facade")
    for k in range(ndoor + 1):
        W.wall_rect(mb, a, d0, n0, ss[2 * k + 1], ss[2 * k + 2], 0, zw, "Cladding")
    for k in range(ndoor):
        sa, sb = ss[2 * k + 2], ss[2 * k + 3]
        W.wall_rect(mb, a, d0, n0, sa, sb, 0, dock_h, "Concrete")
        W.wall_rect(mb, a, d0, n0, sa, sb, dock_h + 5.0, zw, "Cladding")
        W.wall_rect(mb, a, d0, n0, sa, sb, dock_h, dock_h + 5.0, "Shutter", off=-0.15)
        if lod == 0:
            Q = lambda s, z, o: W.wall_pt(a, d0, n0, s, z, o)
            mb.face([Q(sa, dock_h, 0), Q(sa, dock_h, -0.15), Q(sa, dock_h + 5, -0.15), Q(sa, dock_h + 5, 0)], "Trim")
            mb.face([Q(sb, dock_h, -0.15), Q(sb, dock_h, 0), Q(sb, dock_h + 5, 0), Q(sb, dock_h + 5, -0.15)], "Trim")
            mb.face([Q(sa, dock_h + 5, 0), Q(sa, dock_h + 5, -0.15), Q(sb, dock_h + 5, -0.15), Q(sb, dock_h + 5, 0)], "Trim")
            W.wall_box(mb, a, d0, n0, sa - 0.15, sb + 0.15, dock_h + 5.0, dock_h + 5.4, 0, 0.12, "Trim", skip=("back",))
            for s_ in (sa + 0.3, sb - 0.3):
                W.wall_box(mb, a, d0, n0, s_ - 0.2, s_ + 0.2, dock_h - 0.5, dock_h - 0.05, 0, 0.15, "Rubber" if False else "Trim", skip=("back",))
        c = (sa + sb) / 2
        W.wall_box(mb, a, d0, n0, c - 0.25, c + 0.25, dock_h + 5.7, dock_h + 5.95, 0, 0.3, "Emissive", skip=("back",))
        B.anchor("lamp_door%d" % k, tuple(W.wall_pt(a, d0, n0, c, dock_h + 5.65, 0.3)), (0, 0, -1))
    # high strip windows along the front + back
    for (pa, pb) in ((a, b), ((x1, y1), (x0, y1))):
        dd, nn, LL = W.plan_dir(pa, pb)
        s_from = 10.5 if pa == a else 0.5
        cw, _ = snap_bay(LL - s_from - 0.5, 3.0)
        W.wall_rect(mb, pa, dd, nn, s_from, LL - 0.5, 7.0, 8.0, "WindowGlass", off=0.02, uv2=(cw, 1.0), uvo=(s_from, 7.0))
    # dock platform + canopy
    mb.box(x0 + 10.0, x1, y0 - 3.0, y0, 0, dock_h, "Concrete", skip=("-z", "+y"))
    if lod == 0:
        mb.box(x0 + 10.0, x1, y0 - 3.0, y0 - 2.9, dock_h, dock_h + 0.05, "Reflector")
        mb.box(x0 + 10.0, x1, y0 - 4.5, y0, dock_h + 6.3, dock_h + 6.6, "Metal")
        for k in range(ndoor + 1):
            xx = x0 + 10.0 + k * pitch
            mb.beam(V((xx, y0, dock_h + 4.8)), V((xx, y0 - 4.4, dock_h + 6.3)), 0.12, 0.2, "Metal")
    # sides + back walls (gable ends)
    W.wall_rect(mb, (x1, y0), *W.plan_dir((x1, y0), (x1, y1))[:2], 0, d, 0, zw, "Cladding")
    W.wall_rect(mb, (x1, y1), *W.plan_dir((x1, y1), (x0, y1))[:2], 0, w, 0, zw, "Cladding")
    W.wall_rect(mb, (x0, y1), *W.plan_dir((x0, y1), (x0, y0))[:2], 0, d, 0, zw, "Cladding")
    for sx in (x0, x1):
        tri = [V((sx, y0, zw)), V((sx, y1, zw)), V((sx, 0, zr))]
        mb.face(tri if sx > 0 else tri[::-1], "Cladding")
    # office annex windows on the left 10 m of the front (2 storeys)
    ga = W.Grid([(0.8, 4.4), (5.6, 9.2)], [(1.0, 3.0), (5.0, 7.2)], (5.0, 4.0), (0.0, 0.0))
    if lod == 0:
        for (c0, c1) in ga.cols:
            for (r0, r1) in ga.rows:
                W.wall_box(mb, a, d0, n0, c0, c1, r0, r1, 0.0, 0.02, "WindowGlass", skip=("back",)) if False else \
                    W.wall_rect(mb, a, d0, n0, c0, c1, r0, r1, "WindowGlass", off=0.03, uv2=ga.cell, uvo=ga.uvo)
        W.wall_box(mb, a, d0, n0, 2.0, 3.6, 0, 2.3, 0, 0.02, "Metal", skip=("back",))
        W.wall_box(mb, a, d0, n0, 1.4, 4.2, 2.4, 2.6, 0, 1.0, "Trim", skip=("back",))
    else:
        for (r0, r1) in ga.rows:
            W.wall_rect(mb, a, d0, n0, 0.8, 9.2, r0, r1, "WindowGlass", off=0.03, uv2=ga.cell, uvo=ga.uvo)
    # roof
    ov = 0.5
    front = [V((x0 - ov, y0 - ov, zw - 0.1)), V((x1 + ov, y0 - ov, zw - 0.1)), V((x1 + ov, 0, zr)), V((x0 - ov, 0, zr))]
    back = [V((x1 + ov, y1 + ov, zw - 0.1)), V((x0 - ov, y1 + ov, zw - 0.1)), V((x0 - ov, 0, zr)), V((x1 + ov, 0, zr))]
    mb.face(front, "Roof")
    mb.face(back, "Roof")
    mb.face([p + V((0, 0, -0.12)) for p in front[::-1]], "Trim")
    mb.face([p + V((0, 0, -0.12)) for p in back[::-1]], "Trim")
    if lod == 0:
        for k in range(5):
            xx = x0 + 6 + k * 8
            mb.box(xx - 1.0, xx + 1.0, -0.6, 0.6, zr - 0.1, zr + 0.6, "Metal")        # ridge ventilators
        for xx in (x0 + 0.3, x1 - 0.3):
            mb.cyl(xx, y0 - 0.15, 0, 0.08, zw, "Metal", n=6)
            mb.cyl(xx, y1 + 0.15, 0, 0.08, zw, "Metal", n=6)
        # painted number field (game places the number label at sign_number)
    B.anchor("sign_number", (x0 + 12.0, y0 - 0.05, 7.6 if False else 8.4), (0, -1, 0), w=3.0, h=1.4)
    B.anchor("light_wall_L", (x0 + 0.5, y0 - 0.3, 8.6), (0, -1, -0.5))
    B.anchor("light_wall_R", (x1 - 0.5, y0 - 0.3, 8.6), (0, -1, -0.5))
    B.h = zr + 0.6
    B.info["footprint_note"] = "loading dock + canopy add 4.5 m on the front"
    B.info["dock_height"] = dock_h
    return mb


# ======================================================================================
# 13. Sawtooth harbor shed: north-light roof glazing, sliding door, gable-free ends
# ======================================================================================
def harbor_shed(lod, B):
    mb = MB()
    w, d = 36.0, 24.0
    x0, x1, y0, y1 = -w / 2, w / 2, -d / 2, d / 2
    zw = 7.0
    nt = 4
    tooth = d / nt
    zt = 2.6
    # sawtooth profile in Y (front -> back): each tooth rises from the front to a vertical glazed face
    prof = [(y0, zw)]
    for k in range(nt):
        ya = y0 + k * tooth
        prof += [(ya + tooth, zw + zt), (ya + tooth, zw)] if k < nt - 1 else [(ya + tooth, zw + zt)]
    # roof slopes + glazing
    for k in range(nt):
        ya, yb = y0 + k * tooth, y0 + (k + 1) * tooth
        slope = [V((x0 - 0.3, ya, zw)), V((x1 + 0.3, ya, zw)), V((x1 + 0.3, yb, zw + zt)), V((x0 - 0.3, yb, zw + zt))]
        mb.face(slope, "Roof")
        mb.face([p + V((0, 0, -0.1)) for p in slope[::-1]], "Trim")
        if k < nt - 1:
            gl = [V((x1, yb, zw)), V((x0, yb, zw)), V((x0, yb, zw + zt)), V((x1, yb, zw + zt))]
            # glazed north light facing +Y (back); UV: u along -X seen from the back
            cw, _ = snap_bay(w, 3.0)
            mb.face([V((x1, yb, zw + 0.3)), V((x0, yb, zw + 0.3)), V((x0, yb, zw + zt - 0.2)), V((x1, yb, zw + zt - 0.2))], "WindowGlass",
                    uv=[(0, 0.3), (w, 0.3), (w, zt - 0.2), (0, zt - 0.2)], uv2=(cw, zt))
            mb.face([V((x1, yb, zw)), V((x0, yb, zw)), V((x0, yb, zw + 0.3)), V((x1, yb, zw + 0.3))], "Cladding")
            mb.face([V((x1, yb, zw + zt - 0.2)), V((x0, yb, zw + zt - 0.2)), V((x0, yb, zw + zt)), V((x1, yb, zw + zt))], "Cladding")
    # walls
    W.wall_rect(mb, (x1, y1), *W.plan_dir((x1, y1), (x0, y1))[:2], 0, w, 0, zw + zt, "Cladding")
    for sx in (x0, x1):
        pts = [V((sx, y0, 0)), V((sx, y1, 0))] + [V((sx, y, z)) for (y, z) in prof[::-1]]
        mb.face(pts[::-1] if sx < 0 else pts, "Cladding")
    a, b = (x0, y0), (x1, y0)
    d0, n0, _ = W.plan_dir(a, b)
    W.wall_rect(mb, a, d0, n0, 0, 12, 0, zw, "Cladding")
    W.wall_rect(mb, a, d0, n0, 22, w, 0, zw, "Cladding")
    W.wall_rect(mb, a, d0, n0, 12, 22, 6.0, zw, "Cladding")
    W.wall_rect(mb, a, d0, n0, 12, 22, 0, 6.0, "Shutter", off=-0.1)
    if lod == 0:
        W.wall_box(mb, a, d0, n0, 11.6, 22.4, 6.0, 6.35, 0, 0.25, "Metal", skip=("back",))         # door track
        W.wall_box(mb, a, d0, n0, 4.0, 5.0, 0, 2.2, 0, 0.03, "Metal", skip=("back",))              # personnel door
        W.wall_box(mb, a, d0, n0, 3.6, 5.4, 2.3, 2.45, 0, 0.8, "Trim", skip=("back",))
        g = W.Grid([(1.0, 3.0), (6.0, 8.0), (25, 27), (30, 32)], [(3.8, 5.0)], (6.0, 7.0), (0.0, 0.0))
        for (c0, c1) in g.cols:
            W.wall_rect(mb, a, d0, n0, c0, c1, 3.8, 5.0, "WindowGlass", off=0.03, uv2=(c1 - c0 + 0.5, 7.0), uvo=(c0 - 0.2, 0.0))
        mb.cyl(x0 + 0.3, y0 - 0.15, 0, 0.08, zw, "Metal", n=6)
        mb.cyl(x1 - 0.3, y0 - 0.15, 0, 0.08, zw, "Metal", n=6)
        mb.box(x0 - 0.3, x1 + 0.3, y0 - 0.25, y0, zw - 0.3, zw, "Metal")
    B.anchor("lamp_door", (17.0 + x0, y0 - 0.4, 6.6), (0, 0, -1))
    W.wall_box(mb, a, d0, n0, 16.7, 17.3, 6.45, 6.65, 0, 0.35, "Emissive", skip=("back",))
    B.anchor("sign_number", (x0 + 6.0, y0 - 0.05, 6.0), (0, -1, 0), w=3.0, h=1.4)
    B.h = zw + zt
    return mb


BUILDERS = {}


def register(bid, w, d, kind, desc):
    def deco(fn):
        BUILDERS[bid] = (fn, w, d, kind, desc)
        return fn
    return deco


register("tower_glass", 38, 30, "avenue", "Glass curtain-wall office tower, chamfered shafts with two setbacks, fin crown with LED bands, mast")(tower_glass)
register("tower_hotel", 34, 28, "avenue", "Precast tower with recessed window strips, notched corners, glass crown and lit halo sign frame")(tower_hotel)
register("pencil", 7.2, 16, "street", "Slim 9-storey mixed-use 'pencil' building with stacked vertical sign boxes and exterior steel stair")(pencil)
register("mansion", 32, 11, "street", "10-storey residential mansion block: balconies with frosted parapets, AC units, open corridors at the back")(mansion)
register("office70s", 28, 20, "street", "1970s concrete office: ribbon windows between deep spandrels, pilotis, rooftop sign frame")(office70s)
register("midrise", 14, 18, "street", "8-storey multi-tenant building: tenant sign band under every floor, projecting vertical sign")(midrise)
register("dept_store", 48, 36, "avenue", "Department store: blank pilastered facade, huge sign panels, glazed corner atrium, crown sign")(dept_store)
register("parking", 30, 46, "street", "4-deck open parking structure with ramp lane, cable rails, strip lights, vertical sign")(parking)
register("station", 84, 15, "avenue", "Elevated railway station: viaduct, two side platforms with canopies, catenary, concourse, street stair")(station)
register("shops2", 18, 10, "street", "Row of three 2-storey shops: roll shutter, awnings, sign bands, tiled pitched roof")(shops2)
register("shops3", 10, 12, "street", "3-storey corner shop: tiled eave, window grilles, 45-degree corner sign box")(shops3)
register("warehouse", 44, 26, "harbor", "Harbor warehouse: corrugated cladding, gable roof, 4 roller doors on a loading dock with canopy")(warehouse)
register("pencil_short", 7.2, 16, "street", "Pencil building, 5 storeys")(lambda lod, B: pencil(lod, B, nfl=4))
register("mansion_low", 25.6, 11, "street", "Mansion block, 6 storeys, 4 units wide")(lambda lod, B: mansion(lod, B, nfl=6, units=4))
register("office70s_low", 28, 20, "street", "1970s concrete office, 5 storeys")(lambda lod, B: office70s(lod, B, nfl=5))
register("midrise_tall", 14, 18, "avenue", "Multi-tenant building, 11 storeys")(lambda lod, B: midrise(lod, B, nfl=10))
register("harbor_shed", 36, 24, "harbor", "Sawtooth-roof harbor shed with north-light glazing and a big sliding door")(harbor_shed)


# ======================================================================================
# Rooftop clutter kit (templates at the origin, one mesh node each)
# ======================================================================================
def rooftop_kit():
    """Returns [(node_name, MB, [(empty_name, loc, normal, extras)], desc)]."""
    out = []
    mb = MB()
    water_tank(mb, 0, 0, 0, 2.4, 1.8, 1.8)
    mb.box(-0.6, -0.2, 0.9, 1.1, 0.9, 2.6, "Metal")                     # ladder rail
    out.append(("rt_water_tank", mb, [], "FRP panel water tank on a steel stand, 2.4 x 1.8 x 2.7 m"))

    mb = MB()
    mb.box(-3.0, 3.0, -0.6, 0.6, 0, 0.3, "Metal")
    for k in range(3):
        x = -2.0 + k * 2.0
        mb.box(x - 0.9, x + 0.9, -0.5, 0.5, 0.3, 1.9, "Facade")
        mb.cyl(x, 0, 1.9, 0.42, 0.06, "Trim", n=12)
        mb.face([V((x - 0.75, -0.505, 0.45)), V((x + 0.75, -0.505, 0.45)), V((x + 0.75, -0.505, 1.6)), V((x - 0.75, -0.505, 1.6))], "Trim")
    mb.tube(V((-2.8, 0.5, 0.6)), V((-2.8, 1.2, 0.6)), 0.06, "Metal", n=6)
    mb.tube(V((-2.8, 1.2, 0.6)), V((-2.8, 1.2, 0.0)), 0.06, "Metal", n=6)
    out.append(("rt_ac_cluster", mb, [], "Row of 3 top-discharge condensers on a steel base, 6.0 x 1.2 x 2.0 m"))

    mb = MB()
    mb.cyl(0, 0, 0, 1.6, 0.4, "Concrete", n=16)
    mb.cyl(0, 0, 0.4, 1.55, 2.4, "Facade", n=16)
    mb.cyl(0, 0, 0.9, 1.57, 1.0, "Trim", n=16, cap_top=False)          # louvre band
    mb.cyl(0, 0, 2.8, 1.55, 0.5, "Facade", n=16, r_top=0.9)
    mb.cyl(0, 0, 3.3, 0.9, 0.6, "Metal", n=16, cap_top=False)
    mb.cyl(0, 0, 3.25, 0.85, 0.05, "Trim", n=16)
    out.append(("rt_cooling_tower", mb, [], "Round cooling tower, diameter 3.2 m, 3.9 m tall"))

    mb = MB()
    H = 10.0
    legs = [V((0.6 * math.cos(a), 0.6 * math.sin(a), 0)) for a in (0.0, 2.094, 4.189)]
    for p in legs:
        mb.tube(p, V((p.x * 0.3, p.y * 0.3, H)), 0.04, "Metal", n=5)
    for k in range(6):
        z = k * H / 6
        f0, f1 = 1 - 0.7 * k / 6, 1 - 0.7 * (k + 1) / 6
        for i in range(3):
            a, b = legs[i], legs[(i + 1) % 3]
            mb.tube(V((a.x * f0, a.y * f0, z)), V((b.x * f1, b.y * f1, z + H / 6)), 0.015, "Metal", n=4, caps=False)
    for z, a in ((6.5, 0.4), (8.0, 2.6)):
        c = V((0.35 * math.cos(a), 0.35 * math.sin(a), z))
        dirv = V((math.cos(a), math.sin(a), 0))
        sub = MB()
        sub.cyl(0, 0, 0, 0.45, 0.2, "Facade", n=12, r_top=0.05)
        q = dirv.to_track_quat("Z", "Y").to_matrix().to_4x4()
        from mathutils import Matrix
        mb.merge(sub, Matrix.Translation(c) @ q)
    mb.box(-0.08, 0.08, -0.08, 0.08, H, H + 0.25, "LightRed")
    out.append(("rt_antenna", mb, [("light_red", (0, 0, H + 0.15), (0, 0, 1), {})], "Lattice antenna mast 10 m with two dishes and a red light"))

    mb = MB()
    S, hl = 18.0, 1.6
    for x in (-7, 0, 7):
        for y in (-7, 0, 7):
            mb.box(x - 0.2, x + 0.2, y - 0.2, y + 0.2, 0, hl, "Metal", skip=("-z", "+z"))
    mb.box(-S / 2, S / 2, -S / 2, S / 2, hl, hl + 0.3, "Concrete")
    # touchdown circle (16-gon ring) + H made of strips, perimeter lights, edge net
    n = 24
    r0, r1 = 5.6, 6.0
    for k in range(n):
        a0, a1 = 2 * math.pi * k / n, 2 * math.pi * (k + 1) / n
        P = lambda r, a: V((r * math.cos(a), r * math.sin(a), hl + 0.305))
        mb.face([P(r0, a0), P(r0, a1), P(r1, a1), P(r1, a0)][::-1] if False else [P(r0, a0), P(r1, a0), P(r1, a1), P(r0, a1)], "Reflector")
    for x in (-1.6, 1.6):
        mb.box(x - 0.3, x + 0.3, -2.4, 2.4, hl + 0.3, hl + 0.31, "Reflector", skip=("-z",))
    mb.box(-1.3, 1.3, -0.3, 0.3, hl + 0.3, hl + 0.31, "Reflector", skip=("-z",))
    lights = []
    for k in range(8):
        a = 2 * math.pi * k / 8 + math.pi / 8
        x, y = 8.4 * math.cos(a) / max(abs(math.cos(a)), abs(math.sin(a))), 8.4 * math.sin(a) / max(abs(math.cos(a)), abs(math.sin(a)))
        mb.box(x - 0.12, x + 0.12, y - 0.12, y + 0.12, hl + 0.3, hl + 0.5, "Emissive")
        lights.append(("light_pad_%d" % k, (x, y, hl + 0.45), (0, 0, 1), {}))
    for (a, b) in edges(rect(S, S)):
        d_, n_, L = W.plan_dir(a, b)
        Q = lambda s, z, o: W.wall_pt(a, d_, n_, s, z, o)
        mb.face([Q(0, hl + 0.3, 0), Q(L, hl + 0.3, 0), Q(L, hl + 0.3, 1.2), Q(0, hl + 0.3, 1.2)], "Metal")
        mb.face([Q(L, hl + 0.3, 0), Q(0, hl + 0.3, 0), Q(0, hl + 0.3, 1.2), Q(L, hl + 0.3, 1.2)], "Metal")
    out.append(("rt_helipad", mb, lights, "Raised 18 x 18 m emergency helipad deck on 1.6 m legs (touchdown ring, H strips, edge net, 8 pad lights)"))

    mb = MB()
    sw, sh, sz = 12.0, 4.0, 2.0
    for x in (-sw / 2 + 0.5, 0, sw / 2 - 0.5):
        mb.beam(V((x, 0.2, 0)), V((x, 0.2, sz + sh)), 0.16, 0.16, "Metal")
        mb.beam(V((x, 0.2, 0)), V((x, 2.4, 0)), 0.12, 0.12, "Metal")
        mb.beam(V((x, 2.4, 0)), V((x, 0.25, sz + sh - 0.5)), 0.1, 0.1, "Metal")
    for z in (0.5, sz):
        mb.beam(V((-sw / 2, 0.25, z)), V((sw / 2, 0.25, z)), 0.12, 0.12, "Metal")
    mb.box(-sw / 2, sw / 2, -0.8, -0.1, sz - 0.12, sz, "Metal")
    rail(mb, [(-sw / 2, -0.8), (sw / 2, -0.8)], sz, 0.9, 2.0)
    mb.box(-sw / 2, sw / 2, 0, 0.25, sz, sz + sh, "Trim", skip=("-y",))
    W.sign_face(mb, [(-sw / 2 + 0.1, -0.01, sz + 0.1), (sw / 2 - 0.1, -0.01, sz + 0.1), (sw / 2 - 0.1, -0.01, sz + sh - 0.1), (-sw / 2 + 0.1, -0.01, sz + sh - 0.1)])
    em = [("sign", (0, -0.01, sz + sh / 2), (0, -1, 0), {"w": sw - 0.2, "h": sh - 0.2})]
    for k in range(4):
        x = -sw / 2 + (k + 0.5) * sw / 4
        mb.beam(V((x, -0.1, sz + sh + 0.1)), V((x, -0.9, sz + sh + 0.35)), 0.06, 0.06, "Metal")
        mb.box(x - 0.2, x + 0.2, -1.0, -0.8, sz + sh + 0.25, sz + sh + 0.4, "Emissive")
        em.append(("lamp_%d" % k, (x, -0.9, sz + sh + 0.3), (0, -0.4, -1), {}))
    out.append(("rt_billboard", mb, em, "Rooftop billboard frame 12 x 4 m blank SignPanel facing +Z (Godot), catwalk, 4 lamp arms; 6 m tall"))

    mb = MB()
    roof_box(mb, -3, 3, -2, 2, 0, 3.0, "Facade", door_side="-y")
    mb.box(-0.6, 0.6, -2.6, -2.0, 2.2, 2.35, "Trim")
    mb.box(-0.15, 0.15, -2.03, -2.0, 2.4, 2.6, "Emissive")
    out.append(("rt_penthouse", mb, [("lamp", (0, -2.1, 2.5), (0, -1, 0), {})], "Stair/elevator penthouse 6 x 4 x 3.2 m with a door facing +Z (Godot)"))

    mb = MB()
    mb.cyl(0, 0, 0, 0.05, 1.2, "Metal", n=6)
    mb.cyl(0, 0, 1.2, 0.1, 0.18, "LightRed", n=8)
    out.append(("rt_aviation_light", mb, [("light_red", (0, 0, 1.3), (0, 0, 1), {})], "Obstruction light on a 1.2 m post"))

    mb = MB()
    rail(mb, [(-2, 0), (2, 0)], 0, 1.1, 2.0)
    out.append(("rt_railing_4m", mb, [], "Rooftop pipe railing segment, 4 m along X, 1.1 m"))
    return out


def build_rooftop_kit():
    objs = []
    ent_nodes = {}
    for name, mb, empties, desc in rooftop_kit():
        o = mb.to_obj(name)
        o["desc"] = desc
        objs.append(o)
        for en, loc, nrm, ex in empties:
            free_name(name + "__" + en)
            e = W.anchor(name + "__" + en, loc, nrm, 0.3, ex)
            e.parent = o
            objs.append(e)
        lo, hi = W.bounds([o])
        ent_nodes[name] = {"tris": W.tri_count(o), "size": [round(hi.x - lo.x, 2), round(hi.z - lo.z, 2), round(hi.y - lo.y, 2)],
                           "desc": desc, "empties": [name + "__" + e[0] for e in empties]}
        print("[rooftop_kit] %-20s %5d tris  %s" % (name, W.tri_count(o), desc))
    path = os.path.join(OUT, "rooftop_kit.glb")
    W.export_glb(path, objs)
    ent = {"file": "res://assets/world/buildings/rooftop_kit.glb", "templates": ent_nodes, "nodes": W.describe(objs)}
    return objs, ent


# --------------------------------------------------------------------------------------
# Driver
# --------------------------------------------------------------------------------------
def free_name(name):
    """Several buildings share empty names (sign_shop, roof_slot...): park the previous holder of
    the name so the exported node gets the exact contract name (no .001 suffix)."""
    o = bpy.data.objects.get(name)
    if o is not None:
        o.name = "_prev_" + name


def build(bid):
    fn, w, d, kind, desc = BUILDERS[bid]
    B = Bld(bid, w, d, 0.0, kind)
    mb0 = fn(0, B)
    anchors = list(B.anchors)
    B.anchors = []
    mb1 = fn(1, B)
    o0 = mb0.to_obj(bid)
    o1 = mb1.to_obj(bid + "_lod1")
    lo, hi = W.bounds([o0])
    info = {"kind": kind, "footprint_w": round(w, 2), "footprint_d": round(d, 2), "height": round(hi.z, 2),
            "bounds_min": [round(lo.x, 3), round(lo.z, 3), round(-hi.y, 3)],
            "bounds_max": [round(hi.x, 3), round(hi.z, 3), round(-lo.y, 3)], "desc": desc}
    info.update({k: v for k, v in B.info.items()})
    for k, v in info.items():
        if isinstance(v, (int, float, str)):
            o0[k] = v
    objs = [o0, o1]
    for name, loc, nrm, ex in anchors:
        free_name(name)
        objs.append(W.anchor(name, loc, nrm, 0.5, ex))
    path = os.path.join(OUT, bid + ".glb")
    W.export_glb(path, objs)
    t0, t1 = W.tri_count(o0), W.tri_count(o1)
    print("[%s] LOD0 %d tris, LOD1 %d tris, h %.1f, bounds %s..%s -> %s" % (bid, t0, t1, hi.z, tuple(lo), tuple(hi), path))
    ent = dict(info)
    ent.update({"file": "res://assets/world/buildings/%s.glb" % bid, "tris_lod0": t0, "tris_lod1": t1,
                "nodes": W.describe(objs)})
    return objs, ent


def main():
    only = W.arg("--only")
    ids = list(BUILDERS) + ["rooftop_kit"] if not only or only is True else only.split(",")
    rdir = W.arg("--render")
    W.reset()
    entries = {}
    built = {}
    for bid in ids:
        objs, ent = build_rooftop_kit() if bid == "rooftop_kit" else build(bid)
        entries[bid] = ent
        built[bid] = objs
    W.write_manifest(os.path.join(OUT, "buildings_manifest.json"), "buildings", entries)
    if rdir and rdir is not True:
        import preview_buildings
        preview_buildings.render_all(built, rdir)


if __name__ == "__main__":
    main()
