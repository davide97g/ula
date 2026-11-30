"""Helpers for the Neon Run NPC traffic vehicles (Blender 5.x, headless only).

Blender authoring frame (same as the cars): Z up, metres, FRONT faces -Y, left is +X, origin on
the ground midway between the front and the rearmost axle.

The painted body is a lofted shell: cross-sections ("stations") along Y, each a fixed list of
profile points from the bottom centre round the side to the roof centre:

    under -> inner well wall -> arch ceiling -> rounded sill -> side rows -> shoulder -> deck ledge
    -> greenhouse (seal, glass, upper band) -> roof edge -> roof

Wheel arches come from raising the outer bottom inside each arch (stations duplicated at the arch
edges give the vertical arch walls). Faces are tagged with materials by (y, segment, z, side).
End caps are flat polygons, optionally split into horizontal material bands.
"""

import math
import os
import sys

import bmesh
import bpy
from mathutils import Matrix, Vector

HERE = os.path.dirname(os.path.abspath(__file__))
BL = os.path.dirname(HERE)
for p in (BL, os.path.join(BL, "world")):
    if p not in sys.path:
        sys.path.insert(0, p)
import kit  # noqa: E402
from kit import Curve, lerp, smoothstep  # noqa: E402

V = Vector


# --------------------------------------------------------------------------------------
# Materials
# --------------------------------------------------------------------------------------
def materials(paint="#e8e8e6", livery="#20242a", plate="#ecece4"):
    kit.car_materials(paint)
    m = kit.MATS["Paint"]
    b = m.node_tree.nodes.get("Principled BSDF")
    b.inputs["Metallic"].default_value = 0.15
    b.inputs["Roughness"].default_value = 0.35
    b.inputs["Coat Weight"].default_value = 0.6
    kit.mat("Livery", livery, 0.38, 0.1, coat=0.5)
    kit.mat("Emissive", "#fff4d6", 0.3, 0.0, emit="#ffe2a0", emit_strength=2.0)
    kit.mat("Plate", plate, 0.45, 0.0)


def set_color(name, hexcol):
    m = kit.MATS[name]
    b = m.node_tree.nodes.get("Principled BSDF")
    c = kit.srgb(hexcol)
    b.inputs["Base Color"].default_value = (*c, 1.0)
    m.diffuse_color = (*c, 1.0)


def fn(v):
    if isinstance(v, (int, float)):
        return lambda y, c=float(v): c
    if callable(v):
        return v
    return Curve(v)


# --------------------------------------------------------------------------------------
# Lofted shell
# --------------------------------------------------------------------------------------
def poly_area(pts):
    n = V((0, 0, 0))
    for i in range(len(pts)):
        a, b = V(pts[i]), V(pts[(i + 1) % len(pts)])
        n += a.cross(b)
    return n.length * 0.5


def in_ranges(y, ranges):
    for r in ranges:
        if r[0] <= y <= r[1]:
            return r
    return None


class Shell:
    """S keys: y0 y1 zb zs zt wb ledge tumble rs rsh rr crown bulge rp_f rp_r x_in axles
    side_z glass_rows windows ws rw pillar pillar_rules rules roof_rules cap_f cap_r step breaks"""

    def __init__(self, S):
        self.S = S
        for k in ("zb", "zs", "zt", "wb", "ledge", "tumble"):
            setattr(self, k, fn(S[k]))
        self.y0, self.y1 = S["y0"], S["y1"]
        self.axles = [a for a in S.get("axles", []) if self.y0 < a[0] - a[1] and a[0] + a[1] < self.y1]
        self.rows = None

    # plan width reduction for rounded corners
    def red(self, y):
        S = self.S
        r = 0.0
        rpf, rpr = S.get("rp_f", 0.1), S.get("rp_r", 0.1)
        if y < self.y0 + rpf:
            t = (self.y0 + rpf - y) / rpf
            r = max(r, rpf * (1 - math.sqrt(max(0.0, 1 - t * t))))
        if y > self.y1 - rpr:
            t = (y - (self.y1 - rpr)) / rpr
            r = max(r, rpr * (1 - math.sqrt(max(0.0, 1 - t * t))))
        return r

    def arch_z(self, y, mode=None):
        zb = self.zb(y)
        if mode is not None:
            ai, which = mode
            return zb if which == "out" else max(zb, self.axles[ai][2])
        for (yw, Ra, zc) in self.axles:
            d = y - yw
            if abs(d) < Ra:
                return max(zb, zc + math.sqrt(Ra * Ra - d * d))
        return zb

    def widths(self, y):
        wbe = self.wb(y) - self.red(y)
        wg = wbe - self.ledge(y)
        wt = wbe - self.tumble(y)
        return wbe, wg, wt

    def side_x(self, y, z):
        S = self.S
        wbe = self.widths(y)[0]
        zm, hh = S.get("bulge_z", (0.6, 0.5))
        b = S.get("bulge", 0.0)
        return wbe - b * min(1.0, ((z - zm) / hh) ** 2)

    def section(self, y, mode=None):
        S = self.S
        zb, zs = self.zb(y), self.zs(y)
        zt = max(self.zt(y), zs)
        wbe, wg, wt = self.widths(y)
        rs, rsh = S.get("rs", 0.05), S.get("rsh", 0.04)
        zA = self.arch_z(y, mode)
        x_in = min(S["x_in"], wbe - rs - 0.04)
        pts = [(0.0, zb, "under"), (x_in, zb, "well"), (x_in, zA, "arch"), (wbe - rs, zA, "sill")]
        a = math.radians(45)
        pts.append((wbe - rs + rs * math.sin(a), zA + rs - rs * math.cos(a), "sill"))
        zlo = zA + rs
        zhi = max(zs - rsh, zlo)
        pts.append((self.side_x(y, zlo), zlo, "side"))
        for z in S.get("side_z", []):
            zz = min(max(z, zlo), zhi)
            pts.append((self.side_x(y, zz), zz, "side"))
        xs = self.side_x(y, zhi)
        pts.append((xs, zhi, "shoulder"))
        pts.append((xs - rsh + rsh * math.cos(a), zhi + rsh * math.sin(a), "shoulder"))
        pts.append((xs - rsh, zs, "deck"))
        hg = zt - zs
        rr = min(S.get("rr", 0.08), max(0.0, hg) * 0.45)
        zgt = max(zs, zt - rr)
        wt_e = wg - (wg - wt) * smoothstep(0.0, 0.15, hg)
        wg = min(wg, xs - rsh)
        rows = S.get("glass_rows", [(0.0, "seal"), (0.05, "glass"), (1.0, "redge")])
        for f, lab in rows:
            pts.append((lerp(wg, wt_e, f), lerp(zs, zgt, f), lab))
        pts.append((wt_e - rr + rr * math.cos(a), zgt + rr * math.sin(a), "redge"))
        pts.append((wt_e - rr, zt, "roof"))
        cr = S.get("crown", 0.03)
        pts.append((0.5 * (wt_e - rr), zt + cr * 0.75, "roof"))
        pts.append((0.0, zt + cr, "end"))
        return pts

    def stations(self):
        S = self.S
        y0, y1 = self.y0, self.y1
        step = S.get("step", 0.1)
        n = max(2, int(round((y1 - y0) / step)))
        ys = [y0 + (y1 - y0) * i / n for i in range(n + 1)]
        rpf, rpr = S.get("rp_f", 0.1), S.get("rp_r", 0.1)
        for k in range(1, 6):
            a = k / 6 * math.pi / 2
            ys += [y0 + rpf * (1 - math.cos(a)), y1 - rpr * (1 - math.cos(a))]
        brk = list(S.get("breaks", []))
        for key in ("windows", "pillar_rules"):
            for r in S.get(key, []):
                brk += [r[0], r[1]]
        for key in ("rules", "roof_rules"):
            for r in S.get(key, []):
                brk += [r[0], r[1]]
        for key in ("ws", "rw"):
            for r in S.get(key, []):
                brk += [r[0], r[1]]
        brk = [b for b in brk if y0 < b < y1]
        edges = []
        for (yw, Ra, zc) in self.axles:
            for k in range(1, 14):
                t = -math.pi / 2 + math.pi * k / 14
                ys.append(yw + Ra * math.sin(t))
            edges += [yw - Ra, yw + Ra]
        ys = [y for y in ys if all(abs(y - e) > 0.012 for e in edges)]
        ys = sorted(ys)
        out = []
        for y in ys:
            if any(abs(y - b) < 0.012 for b in brk):
                continue
            if out and abs(y - out[-1]) < 0.012:
                continue
            out.append(y)
        out = sorted(out + [b for b in brk if all(abs(b - e) > 0.004 for e in edges)])
        ded = []
        for y in out:
            if ded and abs(y - ded[-1]) < 0.003:
                continue
            ded.append(y)
        st = [(y, None) for y in ded]
        for ai, (yw, Ra, zc) in enumerate(self.axles):
            st += [(yw - Ra - 1e-9, (ai, "out")), (yw - Ra, (ai, "in")), (yw + Ra, (ai, "in")), (yw + Ra + 1e-9, (ai, "out"))]
        st.sort(key=lambda s: s[0])
        return [(round(y, 6) if m is None else y, m) for y, m in st]

    # material tagging -------------------------------------------------------------------
    def tag(self, y, seg, z, side, wall, gh):
        S = self.S
        if seg in ("under", "well", "arch"):
            return "Trim"
        if wall:
            return "Trim" if seg != "sill" else self.body_rule(y, z, side, S.get("rules", []))
        if seg in ("sill", "side", "shoulder", "deck", "upper"):
            return self.body_rule(y, z, side, S.get("rules", []))
        if seg == "seal":
            return "Trim" if gh > 0.1 else self.body_rule(y, z, side, S.get("rules", []))
        if seg == "glass":
            if in_ranges(y, S.get("windows", [])):
                return "Glass"
            if in_ranges(y, S.get("ws", [])):
                return S.get("apillar_glass", "Trim")
            r = in_ranges(y, S.get("pillar_rules", []))
            return r[2] if r else S.get("pillar", "Paint")
        if seg in ("redge", "roof"):
            if in_ranges(y, S.get("ws", [])) and seg == "roof":
                return "Glass"
            if in_ranges(y, S.get("rw", [])) and seg == "roof":
                return "Glass"
            if seg == "redge" and in_ranges(y, S.get("ws", [])):
                return S.get("apillar", "Paint")
            return self.body_rule(y, z, side, S.get("roof_rules", []))
        return "Paint"

    def body_rule(self, y, z, side, rules):
        m = "Paint"
        for r in rules:
            y0, y1, z0, z1, mm = r[:5]
            sd = r[5] if len(r) > 5 else 0
            if y0 <= y <= y1 and z0 <= z <= z1 and (sd == 0 or sd == side):
                m = mm
        return m

    def build(self, acc, part="body"):
        st = self.stations()
        G = [self.section(y, m) for y, m in st]
        nr = len(G[0])
        ys = [y for y, m in st]
        for c in range(len(G) - 1):
            wall = abs(ys[c + 1] - ys[c]) < 1e-6
            ym = 0.5 * (ys[c] + ys[c + 1])
            gh = max(self.zt(ym), self.zs(ym)) - self.zs(ym)
            for r in range(nr - 1):
                q = [V((G[c][r][0], ys[c], G[c][r][1])), V((G[c + 1][r][0], ys[c + 1], G[c + 1][r][1])),
                     V((G[c + 1][r + 1][0], ys[c + 1], G[c + 1][r + 1][1])), V((G[c][r + 1][0], ys[c], G[c][r + 1][1]))]
                if poly_area(q) < 1e-7:
                    continue
                zm = sum(p.z for p in q) / 4
                seg = G[c][r][2]
                for side in (1, -1):
                    m = self.tag(ym, seg, zm, side, wall, gh)
                    if side == 1:
                        acc.face(q, m, part)
                    else:
                        acc.face([V((-p.x, p.y, p.z)) for p in q[::-1]], m, part)
        # caps
        for idx, yend, front in ((0, ys[0], True), (len(G) - 1, ys[-1], False)):
            half = [(p[0], p[1]) for p in G[idx]]
            loop = half + [(-x, z) for x, z in half[::-1][1:-1]]
            bands = self.S.get("cap_f" if front else "cap_r", [])
            for (z0, z1, m) in bands_fill(bands, loop):
                pl = clip_z(loop, z0, z1)
                if len(pl) < 3 or poly_area([V((x, 0, z)) for x, z in pl]) < 1e-6:
                    continue
                pts = [V((x, yend, z)) for x, z in pl]
                if not front:
                    pts = pts[::-1]
                acc.face(pts, m, part)
        return st, G

    def build_liner(self, acc, y_from=None, y_to=None, part="body", floor_drop=0.42, inset=0.035, min_step=0.0):
        """Inward-facing dark cabin liner (seen through the side glass)."""
        st = [s for s in self.stations() if s[1] is None]
        ys = [y for y, m in st if (y_from is None or y >= y_from) and (y_to is None or y <= y_to)
              and max(self.zt(y), self.zs(y)) - self.zs(y) > 0.06]
        if min_step > 0 and len(ys) > 2:
            keep = [ys[0]]
            for y in ys[1:-1]:
                if y - keep[-1] >= min_step:
                    keep.append(y)
            ys = keep + [ys[-1]]
        if len(ys) < 2:
            return
        secs = []
        for y in ys:
            sec = self.section(y)
            zs = self.zs(y)
            k0 = [i for i, p in enumerate(sec) if p[2] == "deck"][0] + 1
            xg = sec[k0][0] - inset
            pts = [(0.0, zs - floor_drop), (xg, zs - floor_drop), (xg, zs - 0.01)]
            for x, z, lab in sec[k0 + 1:]:
                pts.append((max(0.0, x - inset), z - (inset if lab in ("redge", "roof", "end") else 0.0)))
            secs.append(pts)
        n = len(secs[0])
        for c in range(len(secs) - 1):
            for r in range(n - 1):
                a, b = secs[c][r], secs[c + 1][r]
                cc, d = secs[c + 1][r + 1], secs[c][r + 1]
                q = [V((a[0], ys[c], a[1])), V((b[0], ys[c + 1], b[1])), V((cc[0], ys[c + 1], cc[1])), V((d[0], ys[c], d[1]))]
                if poly_area(q) < 1e-7:
                    continue
                acc.face(q[::-1], "Interior", part)
                acc.face([V((-p.x, p.y, p.z)) for p in q], "Interior", part)
        for idx, front in ((0, True), (len(secs) - 1, False)):
            half = secs[idx]
            loop = half + [(-x, z) for x, z in half[::-1][1:-1]]
            pts = [V((x, ys[idx], z)) for x, z in loop]
            if front:
                pts = pts[::-1]
            if poly_area(pts) > 1e-6:
                acc.face(pts, "Interior", part)


def bands_fill(bands, loop):
    zmin = min(z for x, z in loop) - 1
    zmax = max(z for x, z in loop) + 1
    out = []
    cur = zmin
    for z0, z1, m in sorted(bands):
        if z0 > cur:
            out.append((cur, z0, "Paint"))
        out.append((z0, z1, m))
        cur = z1
    if cur < zmax:
        out.append((cur, zmax, "Paint"))
    return out


def clip_z(poly, z0, z1):
    def clip(pts, zc, keep_above):
        out = []
        n = len(pts)
        for i in range(n):
            a, b = pts[i], pts[(i + 1) % n]
            ina = a[1] >= zc if keep_above else a[1] <= zc
            inb = b[1] >= zc if keep_above else b[1] <= zc
            if ina:
                out.append(a)
            if ina != inb:
                t = (zc - a[1]) / (b[1] - a[1])
                out.append((a[0] + (b[0] - a[0]) * t, zc))
        return out
    p = clip(poly, z0, True)
    if len(p) < 3:
        return []
    p = clip(p, z1, False)
    # drop consecutive duplicates
    q = []
    for pt in p:
        if not q or abs(pt[0] - q[-1][0]) > 1e-6 or abs(pt[1] - q[-1][1]) > 1e-6:
            q.append(pt)
    if len(q) > 2 and abs(q[0][0] - q[-1][0]) < 1e-6 and abs(q[0][1] - q[-1][1]) < 1e-6:
        q.pop()
    return q


# --------------------------------------------------------------------------------------
# Detail primitives (each returns an object; join into `body` later)
# --------------------------------------------------------------------------------------
def rr_panel(name, cx, y, cz, w, h, r, depth, facing, m, steps=3):
    """Rounded-rect prism in the X-Z plane at plane y, extruded `depth` along facing*Y."""
    out = kit.rrect(w, h, r, steps)
    return kit.prism(name, out, depth, (cx, y, cz), (1, 0, 0), (0, 0, 1), (0, facing, 0), m)


def side_panel(name, x, cy, cz, l, h, r, depth, facing, m, steps=3):
    """Rounded-rect prism in the Y-Z plane at plane x, extruded along facing*X."""
    out = kit.rrect(l, h, r, steps)
    return kit.prism(name, out, depth, (x, cy, cz), (0, 1, 0), (0, 0, 1), (facing, 0, 0), m)


def poly_panel(name, pts_xz, y, depth, facing, m):
    return kit.prism(name, pts_xz, depth, (0, y, 0), (1, 0, 0), (0, 0, 1), (0, facing, 0), m)


def lamp(name, cx, y, cz, w, h, r, facing, lens, depth=0.03, bowl=True):
    objs = [rr_panel(name, cx, y, cz, w, h, r, depth, facing, lens)]
    if bowl:
        objs.append(rr_panel(name + "_bowl", cx, y + facing * 0.002, cz, w * 0.86, h * 0.8, r * 0.8, 0.006, facing, "Chrome"))
    return objs


def glass_overlay(name, pts_xz, y, facing, backing=True, depth=0.012):
    """Window panel on a flat end face: opaque dark backing + tinted glass slab."""
    objs = []
    if backing:
        objs.append(poly_panel(name + "_bk", pts_xz, y + facing * 0.001, 0.003, facing, "Interior"))
    objs.append(poly_panel(name, pts_xz, y + facing * 0.004, depth, facing, "Glass"))
    return objs


def side_glass_overlay(name, x, pts_yz, facing, depth=0.01):
    objs = [kit.prism(name + "_bk", pts_yz, 0.003, (x + facing * 0.001, 0, 0), (0, 1, 0), (0, 0, 1), (facing, 0, 0), "Interior"),
            kit.prism(name, pts_yz, depth, (x + facing * 0.004, 0, 0), (0, 1, 0), (0, 0, 1), (facing, 0, 0), "Glass")]
    return objs


def sweep(name, path, z0, z1, t, m, closed=False, round_top=0.0):
    """Extrude a rectangle (thickness t inward from the path, height z0..z1) along a plan path.
    path: list of (x, y) points with outward normals to the right of travel... we compute normals
    from neighbours and offset inward by t."""
    bm = bmesh.new()
    n = len(path)
    rings = []
    for i, (x, y) in enumerate(path):
        p_prev = path[i - 1] if i > 0 else path[i]
        p_next = path[i + 1] if i < n - 1 else path[i]
        d = V((p_next[0] - p_prev[0], p_next[1] - p_prev[1], 0)).normalized()
        nrm = V((d.y, -d.x, 0))           # right of travel = outward when travelling CCW seen from above
        o = V((x, y, 0))
        inner = o - nrm * t
        rt = round_top
        ring = [inner + V((0, 0, z0)), o + V((0, 0, z0)) + nrm * 0.0, o + V((0, 0, z1 - rt)),
                o - nrm * rt * 0.5 + V((0, 0, z1)), inner + V((0, 0, z1))]
        rings.append([bm.verts.new(p) for p in ring])
    k = len(rings[0])
    for i in range(n - 1):
        a, b = rings[i], rings[i + 1]
        for j in range(k):
            try:
                bm.faces.new((a[j], b[j], b[(j + 1) % k], a[(j + 1) % k]))
            except ValueError:
                pass
    for rr_, rev in ((rings[0], False), (rings[-1], True)):
        try:
            bm.faces.new(rr_[::-1] if rev else rr_)
        except ValueError:
            pass
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    o = kit.obj_from_bm(name, bm, [m])
    return kit.harden(o, 40.0, weighted=False)


def end_path(shell, front, off, wrap, steps=6):
    """Plan path hugging the front (or rear) corners of the shell, offset `off` outward,
    from the left side (wrap metres back from the end) across to the right side.
    Travel direction keeps the outside on the right."""
    S = shell.S
    if front:
        y_end = shell.y0
        rp = S.get("rp_f", 0.1)
        sgn = 1
    else:
        y_end = shell.y1
        rp = S.get("rp_r", 0.1)
        sgn = -1
    wb = shell.wb(y_end + sgn * rp)
    cx, cy = wb - rp, y_end + sgn * rp
    R = rp + off
    pts = []
    # left side going toward the end
    ys0 = y_end + sgn * max(wrap, rp)
    pts.append((wb + off, ys0))
    for k in range(steps + 1):
        a = (math.pi / 2) * k / steps         # 0 -> side, 90 -> end face
        pts.append((cx + R * math.cos(a), cy - sgn * R * math.sin(a)))
    pts.append((-(cx + R * math.cos(math.pi / 2)), cy - sgn * R))
    for k in range(steps, -1, -1):
        a = (math.pi / 2) * k / steps
        pts.append((-(cx + R * math.cos(a)), cy - sgn * R * math.sin(a)))
    pts.append((-(wb + off), ys0))
    # orientation: travel must keep the outside on the right (front: right side -> left side)
    if front:
        pts = pts[::-1]
    # dedupe
    out = []
    for p in pts:
        if not out or (abs(p[0] - out[-1][0]) > 1e-5 or abs(p[1] - out[-1][1]) > 1e-5):
            out.append(p)
    return out


# --------------------------------------------------------------------------------------
# Wheels
# --------------------------------------------------------------------------------------
def tyre_profile(R, rr, tw, grooves=True):
    hw = tw / 2
    sw = R - rr
    g = 0.22 * hw
    prof = [(hw - 0.012, rr + 0.004), (hw + 0.002, rr + 0.25 * sw), (hw + 0.006, rr + 0.55 * sw),
            (hw + 0.002, rr + 0.82 * sw), (hw - 0.012, R - 0.006), (hw - 0.03, R),
            (g + 0.01, R), (g + 0.006, R - 0.007), (g - 0.006, R - 0.007), (g - 0.01, R),
            (-g + 0.01, R), (-g + 0.006, R - 0.007), (-g - 0.006, R - 0.007), (-g - 0.01, R),
            (-hw + 0.03, R), (-hw + 0.012, R - 0.006), (-hw - 0.002, rr + 0.82 * sw), (-hw - 0.006, rr + 0.55 * sw),
            (-hw - 0.002, rr + 0.25 * sw), (-hw + 0.012, rr + 0.004)]
    if not grooves:
        prof = prof[:6] + prof[14:]
    return prof


def wheel_mesh(name, R, rr, tw, style="steel", steps=24, dual_gap=None):
    """Wheel geometry centred at the origin, axle along X, hub face toward +X (outboard left).
    dual_gap: build twin tyres (truck/bus rear) with that centre-to-centre spacing."""
    objs = []
    offsets = [0.0] if not dual_gap else [dual_gap / 2, -dual_gap / 2]
    for k, ox in enumerate(offsets):
        prof = [(x + ox, r) for x, r in tyre_profile(R, rr, tw, grooves=style not in ("truck",))]
        t = kit.revolve(name + "_tyre%d" % k, prof, ["Tire"], steps=steps, closed=True)
        objs.append(kit.harden(t, 40.0, weighted=False))
    hw = tw / 2
    fx = hw + offsets[0] - 0.015          # outboard rim face plane
    xi = -hw + offsets[-1] + 0.02
    if style in ("steel", "truck"):
        prof = [(fx + 0.004, rr + 0.012), (fx - 0.004, rr + 0.006), (fx - 0.012, rr - 0.012),
                (xi, rr - 0.012), (xi, rr * 0.9)] if style == "truck" else \
               [(fx + 0.004, rr + 0.012), (fx - 0.004, rr + 0.006), (fx - 0.014, rr - 0.012),
                (fx - 0.03, rr * 0.82), (fx - 0.045, rr * 0.62), (fx - 0.03, rr * 0.42), (fx - 0.02, rr * 0.3),
                (fx - 0.02, 0.0)]
        if style == "truck":
            prof = [(fx + 0.004, rr + 0.012), (fx - 0.004, rr + 0.006), (fx - 0.014, rr - 0.012),
                    (fx - 0.05, rr * 0.86), (fx - 0.075, rr * 0.7), (fx - 0.075, rr * 0.38), (fx - 0.06, rr * 0.3),
                    (fx - 0.06, 0.0)]
        rim = kit.revolve(name + "_rim", prof, ["Rim"], steps=steps, closed=False)
        objs.append(kit.harden(rim, 35.0, weighted=False))
        # hub cap / nut ring
        if style == "truck":
            hub = kit.cyl(name + "_hub", rr * 0.28, 0.07, (fx - 0.04, 0, 0), "Chrome", axis="X", verts=12)
            objs.append(kit.harden(hub, 40.0, weighted=False))
            for i in range(8):
                a = 2 * math.pi * i / 8
                objs.append(kit.cyl(name + "_nut%d" % i, 0.016, 0.03, (fx - 0.045, math.cos(a) * rr * 0.36, math.sin(a) * rr * 0.36), "Chrome", axis="X", verts=6))
            nh = 6
            for i in range(nh):
                a = 2 * math.pi * (i + 0.5) / nh
                objs.append(kit.cyl(name + "_hole%d" % i, rr * 0.11, 0.01, (fx - 0.07, math.cos(a) * rr * 0.55, math.sin(a) * rr * 0.55), "Trim", axis="X", verts=8))
        else:
            cap = kit.cyl(name + "_cap", rr * 0.36, 0.02, (fx - 0.012, 0, 0), "Chrome", axis="X", verts=14, r2=rr * 0.3)
            objs.append(cap)
            for i in range(6):
                a = 2 * math.pi * (i + 0.5) / 6
                objs.append(kit.cyl(name + "_hole%d" % i, rr * 0.09, 0.006, (fx - 0.034, math.cos(a) * rr * 0.62, math.sin(a) * rr * 0.62), "Trim", axis="X", verts=8))
    elif style == "cover":
        prof = [(fx + 0.004, rr + 0.012), (fx - 0.004, rr + 0.006), (fx + 0.004, rr * 0.92),
                (fx + 0.012, rr * 0.6), (fx + 0.016, rr * 0.3), (fx + 0.018, 0.0)]
        rim = kit.revolve(name + "_rim", prof, ["Rim"], steps=steps, closed=False)
        objs.append(kit.harden(rim, 35.0, weighted=False))
        for i in range(8):
            a = 2 * math.pi * i / 8
            mid = rr * 0.66
            o = kit.box(name + "_slot%d" % i, (0.006, rr * 0.32, 0.03), (fx + 0.012, math.cos(a) * mid, math.sin(a) * mid), "Trim",
                        rot=(a, 0, 0))
            objs.append(o)
    else:   # alloy: dark barrel, 5 spokes, centre cap
        prof = [(fx + 0.004, rr + 0.012), (fx - 0.004, rr + 0.006), (fx - 0.01, rr - 0.01),
                (xi, rr - 0.01), (xi + 0.0, rr * 0.5), (fx - 0.07, rr * 0.3), (fx - 0.07, 0.0)]
        rim = kit.revolve(name + "_rim", prof, ["Rim"], steps=steps, closed=False)
        objs.append(kit.harden(rim, 35.0, weighted=False))
        back = kit.cyl(name + "_back", rr * 0.98, 0.01, (fx - 0.065, 0, 0), "Trim", axis="X", verts=steps)
        objs.append(back)
        for i in range(5):
            a = 2 * math.pi * i / 5
            mid = rr * 0.6
            o = kit.box(name + "_spoke%d" % i, (0.026, rr * 0.76, 0.05), (fx - 0.02, math.cos(a) * mid, math.sin(a) * mid), "Rim",
                        bev=0.008, segs=1, rot=(a, 0, 0))
            objs.append(o)
        objs.append(kit.cyl(name + "_cap", rr * 0.24, 0.03, (fx - 0.01, 0, 0), "Rim", axis="X", verts=14))
    o = kit.join(objs, name)
    return o


def mirrored_mesh(me, name):
    m2 = me.copy()
    m2.name = name
    m2.transform(Matrix.Diagonal((-1, 1, 1, 1)))
    m2.flip_normals()
    return m2
