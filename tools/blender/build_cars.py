"""Procedural original tuner cars for Neon Run (Blender 5.x, headless only).

    blender -b --python tools/blender/build_cars.py                         # all cars
    blender -b --python tools/blender/build_cars.py -- --car raijin          # one car
    blender -b --python tools/blender/build_cars.py -- --car kaze --render <dir>   # + preview stills

Exports assets/cars/<id>/<id>.glb. See docs/car-contract.md for the node/material contract.

Blender space: Z up, front faces -Y, left side +X, origin on the ground midway between the axles.
The painted shell is a structured surface: a "band" running around the car (bumpers, flanks,
tail) plus a "top patch" (hood, deck) and a separate greenhouse shell, all sampled from smooth
profile curves so normals are clean. Body-kit parts are cut out of the same surface and their
normals are computed on the whole car before splitting, so every variant meets the body
seamlessly. All designs are original; no badges, logos or text anywhere.
"""

import bisect
import math
import os
import sys

import bpy
from mathutils import Matrix, Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import kit  # noqa: E402
from kit import Curve, lerp, smoothstep  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
V = Vector


def arg(name, default=None):
    if name in ARGS:
        i = ARGS.index(name)
        return ARGS[i + 1] if i + 1 < len(ARGS) else True
    return default


from car_specs import SPECS  # noqa: E402


# --------------------------------------------------------------------------------------
# Geometry utilities
# --------------------------------------------------------------------------------------
class Outline:
    """Plan outline (half, x >= 0) from the front centre to the rear centre: superellipse
    nose and tail quadrants joined by the side width curve."""

    def __init__(self, width, y0, y1, lf, pf, lr, pr, n=240):
        W = width if callable(width) else Curve(width)
        pts = []
        for k in range(n):
            t = (k / n) * math.pi / 2
            c, s = math.sin(t), math.cos(t)
            y = y0 + lf * (1 - s ** (2.0 / pf))
            pts.append((W(y) * c ** (2.0 / pf), y))
        ya, yb = y0 + lf, y1 - lr
        m = max(4, int((yb - ya) / 0.01))
        for k in range(m):
            y = ya + (yb - ya) * k / m
            pts.append((W(y), y))
        for k in range(n + 1):
            t = (1 - k / n) * math.pi / 2
            c, s = math.sin(t), math.cos(t)
            y = y1 - lr * (1 - s ** (2.0 / pr))
            pts.append((W(y) * c ** (2.0 / pr), y))
        P = [pts[0]]
        for p in pts[1:]:
            if (p[0] - P[-1][0]) ** 2 + (p[1] - P[-1][1]) ** 2 > 1e-10:
                P.append(p)
        self.P = P
        self.S = [0.0]
        for i in range(1, len(P)):
            self.S.append(self.S[-1] + math.hypot(P[i][0] - P[i - 1][0], P[i][1] - P[i - 1][1]))
        self.L = self.S[-1]
        N = []
        for i in range(len(P)):
            a, b = P[max(0, i - 1)], P[min(len(P) - 1, i + 1)]
            tx, ty = b[0] - a[0], b[1] - a[1]
            ln = math.hypot(tx, ty) or 1.0
            N.append((ty / ln, -tx / ln))
        N[0] = (0.0, -1.0)
        N[-1] = (0.0, 1.0)
        self.N = N
        n = len(P)
        self.s_f = next(self.S[i] for i in range(n) if N[i][0] >= -N[i][1])
        self.s_r = next(self.S[i] for i in range(n // 2, n) if N[i][1] >= N[i][0])

    def at(self, s):
        s = max(0.0, min(self.L, s))
        i = min(len(self.S) - 2, max(0, bisect.bisect_right(self.S, s) - 1))
        t = (s - self.S[i]) / max(1e-12, self.S[i + 1] - self.S[i])
        a, b = self.P[i], self.P[i + 1]
        na, nb = self.N[i], self.N[i + 1]
        nx, ny = lerp(na[0], nb[0], t), lerp(na[1], nb[1], t)
        ln = math.hypot(nx, ny) or 1.0
        return (lerp(a[0], b[0], t), lerp(a[1], b[1], t)), (nx / ln, ny / ln)

    def _idx(self, s):
        return max(0, min(len(self.S) - 1, bisect.bisect_left(self.S, s - 1e-9)))

    def s_of_y(self, y):
        i0, i1 = self._idx(self.s_f), self._idx(self.s_r)
        ys = [self.P[i][1] for i in range(i0, i1 + 1)]
        j = max(0, min(len(ys) - 2, bisect.bisect_right(ys, y) - 1))
        t = (y - ys[j]) / max(1e-12, ys[j + 1] - ys[j])
        return lerp(self.S[i0 + j], self.S[i0 + j + 1], t)


def lin_x_of_y(points):
    pts = sorted(points, key=lambda p: p[1])
    ys = [p[1] for p in pts]
    xs = [p[0] for p in pts]

    def f(y):
        if y <= ys[0]:
            return xs[0]
        if y >= ys[-1]:
            return xs[-1]
        j = bisect.bisect_right(ys, y) - 1
        t = (y - ys[j]) / max(1e-12, ys[j + 1] - ys[j])
        return lerp(xs[j], xs[j + 1], t)
    return f


def coons(B, T, L, R, u, v):
    ni, nj = len(B) - 1, len(L) - 1
    P = []
    for i in range(ni + 1):
        col = []
        for j in range(nj + 1):
            uu, vv = u[i], v[j]
            p = ((1 - vv) * B[i] + vv * T[i] + (1 - uu) * L[j] + uu * R[j]
                 - ((1 - uu) * (1 - vv) * B[0] + uu * (1 - vv) * B[ni] + (1 - uu) * vv * T[0] + uu * vv * T[ni]))
            col.append(p)
        P.append(col)
    return P


def top_patch(band_tops, nf, i_side0, i_rear0, zfn):
    """Coons top patch bounded by the band's top row. zfn(x, y) gives interior heights."""
    n = len(band_tops)
    B = [band_tops[i].copy() for i in range(0, nf + 1)]
    R = [band_tops[i].copy() for i in range(i_side0, i_rear0 + 1)]
    T = [band_tops[i].copy() for i in range(n - 1, i_rear0 - 1, -1)]
    u = [b.x / B[-1].x for b in B]
    v = [(r.y - R[0].y) / (R[-1].y - R[0].y) for r in R]
    L = [V((0.0, lerp(B[0].y, T[0].y, vv), 0.0)) for vv in v]
    L[0], L[-1] = B[0].copy(), T[0].copy()
    P = coons(B, T, L, R, u, v)
    for i in range(len(P)):
        for j in range(len(P[i])):
            if i == 0:
                P[i][j].x = 0.0
            if not (i == len(P) - 1 or j == 0 or j == len(P[i]) - 1):
                P[i][j].z = zfn(abs(P[i][j].x), P[i][j].y)
    return P


def grid_loop(c, r):
    """Outward (CCW) index loop of band/top face (c, r) as written by Acc.grid(flip=True)."""
    return [(c + 1, r), (c + 1, r + 1), (c, r + 1), (c, r)]


def recess(acc, G, faces, depth, inward, back_mat, wall_mat, part, lens_mat=None, lens_faces=None):
    """Cut `faces` (set of (c, r)) out of grid G and replace them with a cavity:
    back surface (offset by inward(c, r) * depth), walls along the region boundary, and an
    optional lens skin on the original surface. lens_faces: optional dict face -> lens material."""
    loops = [grid_loop(c, r) for (c, r) in sorted(faces)]
    edges = set()
    for lp in loops:
        for k in range(4):
            edges.add((lp[k], lp[(k + 1) % 4]))
    P = lambda ix: G[ix[0]][ix[1]]
    D = lambda ix: G[ix[0]][ix[1]] + inward(ix[0], ix[1]) * depth
    for (a, b) in edges:
        if (b, a) in edges:
            continue
        if abs(P(a).x) < 1e-6 and abs(P(b).x) < 1e-6:
            continue  # centreline: the mirrored half continues the cavity
        acc.quad([P(a), P(b), D(b), D(a)], wall_mat, part)
    for f, lp in zip(sorted(faces), loops):
        acc.quad([D(ix) for ix in lp], back_mat, part)
        if lens_mat or (lens_faces and f in lens_faces):
            m = (lens_faces or {}).get(f, lens_mat)
            acc.quad([P(ix) for ix in lp], m, part)


# --------------------------------------------------------------------------------------
# Body shell
# --------------------------------------------------------------------------------------
B_D = [0.0, 0.0, 0.009, 0.022, 0.045]          # flange, edge, rounding rows (distance from bottom)
T_E = [0.09, 0.05, 0.03, 0.016, 0.007, 0.0]     # shoulder fillet rows (distance from the top)
R_SILL = len(B_D)                                # first mid row: skirt top line
R_BUMP = len(B_D) + 3                            # bumper top line
NROWS = len(B_D) + 7 + len(T_E)
GAP = 0.0035     # panel gap half width
GAP_D = 0.0045   # panel gap depth


class Car:
    def __init__(self, cid, S):
        self.id = cid
        self.S = S
        wb = S["wb"]
        self.ayf, self.ayr = -wb / 2, wb / 2
        self.y_nose = self.ayf - S["of"]
        self.y_tail = self.ayr + S["orr"]
        self.wz = S["wheel_r"]
        self.cz = self.wz + S["arch_lift"]
        self.W = Curve(S["width"])
        self.bot = Curve(S["bot"])
        self.sh = Curve(S["shoulder"])
        self.crown = Curve(S["crown"])
        self.sec_s = Curve(S["side_sec"])
        self.sec_f = Curve(S["front_sec"])
        self.sec_r = Curve(S["rear_sec"])
        self.ol = Outline(self.W, self.y_nose, self.y_tail, S["nose_len"], S["nose_p"], S["tail_len"], S["tail_p"])
        self.arches = [self.ayf, self.ayr]
        self.make_columns(nf=S.get("nf", 13))
        self.cabin = Cabin(self)

    # ---- profile helpers ------------------------------------------------------------
    def fillet_off(self, e):
        R = self.S["fillet"]
        return 0.0 if e >= R else -(R - math.sqrt(max(0.0, R * R - (R - e) ** 2)))

    def round_off(self, d):
        R = self.S["round_b"]
        return 0.0 if d >= R else -(R - math.sqrt(max(0.0, R * R - (R - d) ** 2)))

    def flare(self, y, z):
        S = self.S
        out = 0.0
        for k, ay in enumerate(self.arches):
            rho = math.hypot(y - ay, z - self.cz)
            w = 1.0 - smoothstep(S["arch_r"], S["arch_r"] + S["flare_w"], rho)
            w *= smoothstep(self.cz - 0.22, self.cz + 0.02, z)
            out += S["flare"][k] * w
        return out

    def weights(self, s):
        """Front / side / rear section blend by arc length around the plan outline."""
        ol, S = self.ol, self.S
        bf = S.get("blend_f", (0.28, 0.42))
        br = S.get("blend_r", (0.25, 0.35))
        wf = 1.0 - smoothstep(ol.s_f - bf[0], ol.s_f + bf[1], s)
        wr = smoothstep(ol.s_r - br[1], ol.s_r + br[0], s)
        return wf, 1.0 - wf - wr, wr

    def top_z(self, x, y):
        cw = self.W(y) - 0.075
        r = min(1.0, (x / cw) ** 2)
        z = self.sh(y) + self.crown(y) * (1.0 - r)
        for d in self.S.get("domes", []):
            # raised hood panel ("power dome"): plateau of half width w0, fading out by w1
            ramp = d.get("ramp", 0.2)
            z += (d["h"] * (1.0 - smoothstep(d["w0"], d["w1"], abs(x)))
                  * smoothstep(d["y0"], d["y0"] + ramp, y) * (1.0 - smoothstep(d["y1"] - ramp, d["y1"], y)))
        return z

    # ---- arch edge ---------------------------------------------------------------------
    def arch_edge(self, ay, n=18):
        Ra = self.S["arch_r"]
        cz = self.cz
        ft = math.radians(11.0)
        arc = []
        nsd = self.S.get("arch_sides")
        for k in range(61):
            a = math.pi - ft - (math.pi - 2 * ft) * k / 60
            r = Ra
            if nsd:   # polygonal arch (flat top edge), apothem = Ra
                d = ((a - math.pi / 2 + math.pi / nsd) % (2 * math.pi / nsd)) - math.pi / nsd
                r = Ra / math.cos(d)
            arc.append((ay + r * math.cos(a), cz + r * math.sin(a)))

        def leg(p, a):
            dy, dz = -math.sin(a), math.cos(a)
            if dz > 0:
                dy, dz = -dy, -dz
            t = (p[1] - self.bot(p[0])) / -dz
            return [(p[0] + dy * t * f, p[1] + dz * t * f) for f in (1.0, 0.66, 0.33)]
        full = leg(arc[0], math.pi - ft) + arc + leg(arc[-1], ft)[::-1]
        L = [0.0]
        for i in range(1, len(full)):
            L.append(L[-1] + math.hypot(full[i][0] - full[i - 1][0], full[i][1] - full[i - 1][1]))
        out = []
        for k in range(n + 1):
            s = L[-1] * k / n
            i = min(len(L) - 2, max(0, bisect.bisect_right(L, s) - 1))
            t = (s - L[i]) / max(1e-12, L[i + 1] - L[i])
            out.append((lerp(full[i][0], full[i + 1][0], t), lerp(full[i][1], full[i + 1][1], t)))
        for i in range(1, len(out)):
            if out[i][0] <= out[i - 1][0] + 0.004:
                out[i] = (out[i - 1][0] + 0.004, out[i][1])
        return out

    # ---- columns -------------------------------------------------------------------
    def make_columns(self, nf=13, ds=0.08):
        ol = self.ol
        G = GAP
        def s_at_x(x, a, b):
            lo_, hi_ = a, b
            f = lambda s_: ol.at(s_)[0][0]
            inc = f(b) > f(a)
            for _ in range(50):
                m = 0.5 * (lo_ + hi_)
                if (f(m) < x) == inc:
                    lo_ = m
                else:
                    hi_ = m
            return 0.5 * (lo_ + hi_)
        fs = [ol.s_f * (1 - (1 - i / nf) ** 1.35) for i in range(nf + 1)]
        hx = self.S["hood_x"] + 0.035
        fseam = [s_at_x(hx + d, 0.0, ol.s_f) for d in (-G, 0.0, G)]
        tx = self.S.get("trunk_x", 0.6) + 0.035
        rseam = [s_at_x(tx + d, ol.s_r, ol.L) for d in (G, 0.0, -G)]
        def merge(base, extra):
            out = sorted(base + extra)
            res = []
            for v in out:
                if res and v - res[-1] < 0.008:
                    if v in extra:
                        res[-1] = v
                    continue
                res.append(v)
            return res
        fs = merge(fs, fseam)
        rsr = merge([ol.s_r + (ol.L - ol.s_r) * (i / nf) ** 1.35 for i in range(nf + 1)], rseam)
        while len(rsr) < len(fs):
            rsr = merge(rsr, [0.5 * (rsr[-2] + rsr[-1])])
        while len(fs) < len(rsr):
            fs = merge(fs, [0.5 * (fs[0] + fs[1])])
        self.seam_s = (fseam[1], rseam[1])
        nf = len(fs) - 1
        cols = [dict(kind="front", s=v) for v in fs]
        y_a = ol.at(ol.s_f)[0][1]
        y_b = ol.at(ol.s_r)[0][1]
        archpts = {}
        edges = {}
        for k, ay in enumerate(self.arches):
            e = self.arch_edge(ay)
            for (y, z) in e:
                archpts[round(y, 5)] = (z, k)
            edges[k] = (e[0][0], e[-1][0])
        seams = [self.S["y_cowl"]] + self.S.get("door_y", []) + ([self.S["trunk_y"]] if "trunk_y" in self.S else [])
        forced = [y + d for y in seams for d in (-G, 0.0, G)] + self.S.get("y_force", [])
        self.side_seams = seams
        spans = [(y_a, edges[0][0]), (edges[0][1], edges[1][0]), (edges[1][1], y_b)]
        ys = {}
        for (a, b) in spans:
            knots = [a] + sorted(f for f in forced if a + 0.02 < f < b - 0.02) + [b]
            for k in range(len(knots) - 1):
                p, q = knots[k], knots[k + 1]
                n = max(1, int(math.ceil((q - p) / ds)))
                for m in range(n + 1):
                    ys[round(p + (q - p) * m / n, 5)] = None
        for y, zk in archpts.items():
            ys[y] = zk
        clean = []
        for y, zk in sorted(ys.items()):
            if clean and abs(y - clean[-1][0]) < 0.003:
                if zk is not None and clean[-1][1] is None:
                    clean[-1] = (y, zk)
                continue
            clean.append((y, zk))
        side = []
        for y, zk in clean:
            s = ol.s_of_y(y)
            if s <= ol.s_f + 1e-4 or s >= ol.s_r - 1e-4:
                continue
            side.append(dict(kind="side", y=y, s=s, zb=zk[0] if zk else None, arch=zk[1] if zk else None))
        rear = [dict(kind="rear", s=v) for v in rsr]
        cols = cols + side + rear
        self.nf = nf
        self.i_side0 = nf
        self.i_rear0 = len(cols) - (nf + 1)
        for c in cols:
            (x, y), n = ol.at(c["s"])
            c["xy"], c["n"] = (x, y), n
            c["gap"] = (c["kind"] == "side" and any(abs(y - g) < 1e-4 for g in self.S.get("door_y", [])))
            c["w"] = self.weights(c["s"])
            c["zb_ref"] = self.bot(y)
            if c.get("zb") is None:
                c["zb"] = c["zb_ref"]
            c["zt"] = self.sh(y)
        self.cols = cols
        # two passes so the top row sits exactly on the analytic top surface
        for _ in range(2):
            for c in cols:
                p = self.column_points(c)[-1]
                c["zt"] = self.top_z(p.x, p.y)
        tops = [self.column_points(c)[-1] for c in cols]
        acc = 0.0
        for i, c in enumerate(cols):
            if i:
                acc += (tops[i] - tops[i - 1]).length
            c["pf"] = acc
        acc = 0.0
        for i in range(len(cols) - 1, -1, -1):
            if i < len(cols) - 1:
                acc += (tops[i] - tops[i + 1]).length
            cols[i]["pr"] = acc
        self.pf_corner = cols[nf]["pf"]
        self.pr_corner = cols[self.i_rear0]["pr"]
        # leg indices for part membership
        def legs(k):
            ids = [i for i, c in enumerate(cols) if c.get("arch") == k]
            ay = self.arches[k]
            front = [i for i in ids if cols[i]["y"] < ay and cols[i]["zb"] < self.cz]
            back = [i for i in ids if cols[i]["y"] > ay and cols[i]["zb"] < self.cz]
            return max(front), min(back)
        self.fa = legs(0)
        self.ra = legs(1)
        self.tops = tops
        return cols

    def row_targets(self, c):
        wf, ws, wr = c["w"]
        S = self.S
        sl = S.get("rows_front_slope", [0.0] * 7)
        slr = S.get("rows_rear_slope", [0.0] * 7)
        x = max(0.0, c["xy"][0] - S.get("slope_x0", 0.3))
        return [wf * (a + sa * x) + ws * b + wr * (d + sd * x)
                for a, b, d, sa, sd in zip(S["rows_front"], S["rows_side"], S["rows_rear"], sl, slr)]

    def column_points(self, c, mod=None):
        zb, zt, zb_ref = c["zb"], c["zt"], c["zb_ref"]
        tg = self.row_targets(c)
        d_max = B_D[-1]
        lo_ref, hi, lo = zb_ref + d_max, zt - T_E[0], zb + d_max
        zs = [zb + d for d in B_D]
        ks = (hi - lo) / max(1e-6, hi - lo_ref) if lo > lo_ref + 1e-6 else 1.0
        need = max(tg) - lo_ref
        ks = min(ks, (hi - 0.012 - lo) / max(1e-6, need))
        for t in tg:
            zs.append(lo + (t - lo_ref) * ks)
        zs += [zt - e for e in T_E]
        for k in range(2, len(zs)):
            if zs[k] < zs[k - 1] + 0.0015:
                zs[k] = zs[k - 1] + 0.0015
        (x0, y0), (nx, ny) = c["xy"], c["n"]
        wf, ws, wr = c["w"]
        pts = []
        for k, z in enumerate(zs):
            d, e = z - zb, max(0.0, zt - z)
            sec = wf * self.sec_f(z) + ws * self.sec_s(z) + wr * self.sec_r(z)
            off = sec + self.round_off(d) + self.fillet_off(e)
            if c["kind"] == "side":
                off += self.flare(y0, z)
            zz = z
            if k == 0:
                off = sec + self.round_off(0.0) - 0.035 + (self.flare(y0, z) if c["kind"] == "side" else 0)
                zz = zb + 0.003
            if c.get("gap") and k >= R_SILL:
                off -= GAP_D
            if mod:
                doff, dz = mod(c, k, z)
                off += doff
                zz += dz
            pts.append(V((x0 + nx * off, y0 + ny * off, zz)))
        return pts

    def side_point(self, y, z, extra=0.0):
        """Point on the flank surface at (y, z) (no edge rounding), plus outward normal."""
        s = self.ol.s_of_y(y)
        (x0, y0), n = self.ol.at(s)
        w = self.weights(s)

        def off(zz):
            return w[0] * self.sec_f(zz) + w[1] * self.sec_s(zz) + w[2] * self.sec_r(zz) + self.flare(y0, zz)
        o = off(z) + extra
        p = V((x0 + n[0] * o, y0 + n[1] * o, z))
        dz = 0.01
        slope = (off(z + dz) - off(z - dz)) / (2 * dz)
        nn = V((n[0], n[1], -slope)).normalized()
        return p, nn

    def band_inward(self, c):
        n = self.cols[c]["n"]
        return V((-n[0], -n[1], 0.0))

    def face_set(self, pf=None, pr=None, rows=(0, 0), cols=None):
        """Band faces (c, r) whose two columns fall in the pf/pr range."""
        out = set()
        for c in range(len(self.cols) - 1):
            a, b = self.cols[c], self.cols[c + 1]
            if pf is not None and not (pf[0] - 1e-6 <= a["pf"] and b["pf"] <= pf[1] + 1e-6):
                continue
            if pr is not None and not (pr[0] - 1e-6 <= b["pr"] and a["pr"] <= pr[1] + 1e-6):
                continue
            if cols is not None and not (cols[0] <= c < cols[1]):
                continue
            for r in range(rows[0], rows[1]):
                out.add((c, r))
        return out


# --------------------------------------------------------------------------------------
# Greenhouse
# --------------------------------------------------------------------------------------
C_T = [None, 0.0, 0.03, 0.05, 0.2, 0.4, 0.6, 0.8, 0.94, 0.97, 1.0]
C_F = [0.4, 0.75, 1.0]
C_RECESS = 0.006


class Cabin:
    def __init__(self, car):
        self.car = car
        C = self.C = car.S["cabin"]
        self.base = Outline(Curve(C["base_w"]), C["y_wb"], C["y_rb"], C["wb_len"], C["wb_p"], C["rb_len"], C["rb_p"])
        self.top = Outline(Curve(C["roof_w"]), C["y_wt"], C["y_rt"], C["wt_len"], C["wt_p"], C["rt_len"], C["rt_p"])
        self.roofc = Curve(C["roof"])
        self.xrn = max(w for _, w in C["roof_w"])
        A0, A1 = 1.0 - C["fA"], 1.0 + C["fA"] * 0.35
        B0, B1 = 1.0 + C["fB"] - C.get("b_w", 0.022), 1.0 + C["fB"] + C.get("b_w", 0.022)
        C0 = 1.0 + C["fC"]
        R0 = 2.0 + C["rear_c"]
        self.regions = [(0.0, A0, "glass"), (A0, A1, "paint"), (A1, B0, "glass"), (B0, B1, "trim"),
                        (B1, C0, "glass"), (C0, R0, "paint"), (R0, 3.0, "glass")]
        self.glass_edges = [p for (p0, p1, k) in self.regions if k == "glass" for p in (p0, p1) if 0.0 < p < 3.0]
        self.make_columns()
        pts = [self.base.at(self.base.L * k / 400)[0] for k in range(401)]
        self._xb = lin_x_of_y(pts)
        self._yr = (min(p[1] for p in pts), max(p[1] for p in pts))

    def s_of_p(self, ol, p):
        if p <= 1.0:
            return ol.s_f * p
        if p <= 2.0:
            return lerp(ol.s_f, ol.s_r, p - 1.0)
        return lerp(ol.s_r, ol.L, p - 2.0)

    def make_columns(self, nfu=9, nsu=30):
        gas = 0.012
        forced = set()
        for (p0, p1, k) in self.regions:
            forced.update([p0, p1])
            if k == "glass":
                if p0 > 0:
                    forced.add(p0 + gas)
                if p1 < 3.0:
                    forced.add(p1 - gas)
        forced = sorted(round(p, 5) for p in forced)
        ff = [p for p in forced if 0.0 < p < 1.0]
        fr = [p for p in forced if 2.0 < p < 3.0]
        fs = [p for p in forced if 1.0 < p < 2.0]

        def seg(a, b, n, extra):
            out = []
            for p in sorted([a + (b - a) * k / n for k in range(n + 1)] + extra):
                if out and p - out[-1] < 0.006:
                    if p in extra:
                        out[-1] = p
                    continue
                out.append(p)
            return out
        nr_u = nfu
        F = seg(0.0, 1.0, nfu, ff)
        R = seg(2.0, 3.0, nr_u, fr)
        for _ in range(20):
            if len(R) < len(F):
                nr_u += 1
                R = seg(2.0, 3.0, nr_u, fr)
            elif len(R) > len(F):
                nfu += 1
                F = seg(0.0, 1.0, nfu, ff)
            else:
                break
        Sd = seg(1.0, 2.0, nsu, fs)
        self.P = F + Sd[1:-1] + R
        self.nf = len(F) - 1
        self.i_side0 = self.nf
        self.i_rear0 = len(self.P) - len(R)

    def region(self, p):
        for (p0, p1, k) in self.regions:
            if p0 - 1e-6 <= p <= p1 + 1e-6:
                return k
        return "paint"

    def roof_z(self, x, y):
        return self.roofc(y) - self.C["roof_crown"] * min(1.0, (x / self.xrn) ** 2)

    def column(self, p):
        car, C = self.car, self.C
        (bx, by), bn = self.base.at(self.s_of_p(self.base, p))
        (tx, ty), tn = self.top.at(self.s_of_p(self.top, p))
        B3 = V((bx, by, car.top_z(bx, by) + 0.003))
        T3 = V((tx, ty, self.roof_z(tx, ty)))
        Rf = 0.035
        n3 = V((tn[0], tn[1], 0.0))
        P1 = T3 + n3 * Rf
        d = (P1 - B3).normalized()
        G = P1 - d * (Rf / max(0.3, d.z))
        nb = V((bn[0], bn[1], 0.0))
        bul = C["ws_bulge"] if p < 1.0 or p > 2.0 else C["bulge"]
        pts = []
        for t in C_T:
            if t is None:
                pts.append(B3 + V((0, 0, -0.05)) - nb * 0.012)
                continue
            q = B3.lerp(G, t) + nb.lerp(n3, t).normalized() * (bul * math.sin(math.pi * t))
            pts.append(q)
        for t in C_F:
            pts.append((1 - t) ** 2 * G + 2 * (1 - t) * t * P1 + t * t * T3)
        return pts, nb.lerp(n3, 0.5).normalized()

    def build(self):
        cols, nrm = [], []
        for p in self.P:
            pts, nh = self.column(p)
            if self.region(p) == "glass" and all(abs(p - e) > 1e-4 for e in self.glass_edges):
                for k in range(3, 10):
                    pts[k] = pts[k] - nh * C_RECESS
            cols.append(pts)
            nrm.append(nh)
        roof = top_patch([c[-1] for c in cols], self.nf, self.i_side0, self.i_rear0, self.roof_z)
        self.cols, self.roof, self.nrm = cols, roof, nrm
        return cols, roof

    def tag(self, c, r):
        k = self.region(0.5 * (self.P[c] + self.P[c + 1]))
        if r <= 1 or r == 10:
            return ("Trim", "body")
        if r > 10:
            return ("Paint", "body")
        if k == "glass":
            edge = any(abs(self.P[c] - e) < 1e-4 or abs(self.P[c + 1] - e) < 1e-4 for e in self.glass_edges)
            return ("Trim", "body") if (r in (2, 9) or edge) else ("Glass", "body")
        return ("Trim", "body") if k == "trim" else ("Paint", "body")

    def xb(self, y):
        return self._xb(y)

    def inside_base(self, x, y, margin=0.04):
        if not (self._yr[0] + margin < y < self._yr[1] - margin):
            return False
        return abs(x) < self._xb(y) - margin

    def point(self, p, row):
        """Exterior point of the greenhouse column at perimeter param p, row index."""
        return self.column(p)[0][row]


# --------------------------------------------------------------------------------------
# Shell assembly for one variant
# --------------------------------------------------------------------------------------
def shaped(car, spec, key):
    """Band faces from a list of (row0, row1, s0, s1): rows [row0, row1) between arc distances s0..s1
    (pf from the front centre, or pr from the rear centre). An s given as ("c", d) means corner + d."""
    corner = car.pf_corner if key == "pf" else car.pr_corner
    rel = lambda v: corner + v[1] if isinstance(v, tuple) else v
    out = set()
    for (r0, r1, a, b) in spec:
        out |= car.face_set(**{key: (rel(a), rel(b))}, rows=(r0, r1))
    return out


def band_at(car, band, key, s, rowf, inset=0.0):
    """Point on the band at arc distance s (pf or pr, ("c", d) = corner + d) and fractional row,
    pushed inward by `inset`; returns (point, outward horizontal normal)."""
    corner = car.pf_corner if key == "pf" else car.pr_corner
    if isinstance(s, tuple):
        s = corner + s[1]
    cols = car.cols
    if key == "pf":
        c = max(0, min(len(cols) - 2, max(i for i in range(len(cols)) if cols[i]["pf"] <= s + 1e-9)))
        t = (s - cols[c]["pf"]) / max(1e-9, cols[c + 1]["pf"] - cols[c]["pf"])
    else:
        c = max(0, min(len(cols) - 2, min(i for i in range(len(cols)) if cols[i]["pr"] <= s + 1e-9) - 1))
        t = (cols[c]["pr"] - s) / max(1e-9, cols[c]["pr"] - cols[c + 1]["pr"])
    t = max(0.0, min(1.0, t))
    r0 = int(min(rowf, len(band[0]) - 2))
    tr = rowf - r0
    p = band[c][r0].lerp(band[c + 1][r0], t).lerp(band[c][r0 + 1].lerp(band[c + 1][r0 + 1], t), tr)
    n = -(car.band_inward(c).lerp(car.band_inward(c + 1), t)).normalized()
    return p - n * inset, n


def build_shell(car, var):
    """Build the painted shell for variant dict var = {bf, br, sk, hood} -> (Acc, info)."""
    S = car.S
    cols = car.cols
    nC = len(cols)
    fa_end, ra_start = car.fa[0], car.ra[1]
    sk0, sk1 = car.fa[1], car.ra[0]
    bf, br, sk, hv = var.get("bf", 0), var.get("br", 0), var.get("sk", 0), var.get("hood", 0)

    def part_of(c, r):
        if c < fa_end and r < R_BUMP:
            return "bumper_f"
        if c >= ra_start and r < R_BUMP:
            return "bumper_r"
        if sk0 <= c < sk1 and r < R_SILL:
            return "skirt"
        return "body"

    # ---- band deformation for body-kit variants (boundary rows stay put) ----
    BF = S["kit"]["bf"][bf]
    BR = S["kit"]["br"][br]
    SK = S["kit"]["sk"][sk]
    y_fa_end = cols[fa_end]["xy"][1]
    y_ra_start = cols[ra_start]["xy"][1]
    y_sk0, y_sk1 = cols[sk0]["xy"][1], cols[sk1]["xy"][1]

    def mod(c, k, z):
        ci = c["_i"]
        doff = dz = 0.0
        if ci <= fa_end and k < R_SILL and (BF["fwd"] or BF["down"]):
            t = 1.0 if c["kind"] == "front" else smoothstep(y_fa_end, y_fa_end - 0.30, c["xy"][1])
            w = [1.0, 1.0, 1.0, 0.85, 0.45][k]
            doff += BF["fwd"] * t * w
            dz -= BF["down"] * t * (1.0 if k <= 3 else 0.4)
        if ci >= ra_start and k < R_SILL and (BR["fwd"] or BR["down"]):
            t = 1.0 if c["kind"] == "rear" else smoothstep(y_ra_start, y_ra_start + 0.30, c["xy"][1])
            w = [1.0, 1.0, 1.0, 0.85, 0.45][k]
            doff += BR["fwd"] * t * w
            dz -= BR["down"] * t * (1.0 if k <= 3 else 0.4)
        if sk0 <= ci <= sk1 and k < R_SILL and (SK["out"] or SK["down"]):
            y = c["xy"][1]
            t = smoothstep(y_sk0, y_sk0 + 0.18, y) * smoothstep(y_sk1, y_sk1 - 0.18, y)
            t = max(t, 0.0)
            w = [1.0, 1.0, 1.0, 0.9, 0.5][k]
            doff += SK["out"] * t * w
            dz -= SK["down"] * t * (1.0 if k <= 3 else 0.35)
        return doff, dz
    for i, c in enumerate(cols):
        c["_i"] = i
    band = [car.column_points(c, mod) for c in cols]

    # ---- hood bulge (zero on the hood boundary) ----
    HD = S["kit"]["hood"][hv]
    nf = car.nf
    tops = [b[-1] for b in band]

    top = top_patch(tops, nf, car.i_side0, car.i_rear0, car.top_z)
    # panel-gap grooves on the top patch: hood sides + cowl line, trunk sides + front line
    ni = len(top) - 1
    i_h = min(range(nf + 1), key=lambda i: abs(car.cols[i]["s"] - car.seam_s[0]))
    rear_idx = [len(cols) - 1 - i for i in range(nf + 1)]        # top column i -> band column (rear)
    i_t = min(range(nf + 1), key=lambda i: abs(car.cols[rear_idx[i]]["s"] - car.seam_s[1]))
    side_y = [tops[i].y for i in range(car.i_side0, car.i_rear0 + 1)]
    j_cowl = min(range(len(side_y)), key=lambda j: abs(side_y[j] - S["y_cowl"]))
    j_trunk = min(range(len(side_y)), key=lambda j: abs(side_y[j] - S.get("trunk_y", 99))) if "trunk_y" in S else None
    groove = set()
    for j in range(0, j_cowl + 1):
        top[i_h][j].z -= GAP_D
        groove |= {(i_h - 1, j), (i_h, j)}
    for i in range(0, i_h + 1):
        if i < i_h:
            top[i][j_cowl].z -= GAP_D
        groove |= {(i, j_cowl - 1), (i, j_cowl)}
    if j_trunk is not None:
        for j in range(j_trunk, len(top[0])):
            top[i_t][j].z -= GAP_D
            groove |= {(i_t - 1, j), (i_t, j)}
        for i in range(0, i_t):
            top[i][j_trunk].z -= GAP_D
            groove |= {(i, j_trunk - 1), (i, j_trunk)}
    groove = {(i, j) for (i, j) in groove if 0 <= i < ni and 0 <= j < len(top[0]) - 1}
    y0h, y1h = top[0][0].y, top[0][j_cowl].y

    def bulge(x, y):
        if not HD.get("bulge"):
            return 0.0
        u = abs(x) / max(1e-3, S["hood_x"])
        v = (y - y0h) / (y1h - y0h)
        return HD["bulge"] * (1 - smoothstep(0.25, 0.95, u)) * smoothstep(0.03, 0.4, v) * (1 - smoothstep(0.55, 0.98, v))
    if HD.get("bulge"):
        for i in range(1, i_h):
            for j in range(1, j_cowl):
                p = top[i][j]
                p.z += bulge(p.x, p.y)
    info = dict(band=band, top=top, i_h=i_h, j_cowl=j_cowl, hood_z=lambda x, y: car.top_z(x, y) + bulge(x, y))

    acc = kit.Acc()
    R = S["regions"]
    cut = {}   # face -> handler key

    def add_region(key, faces):
        for f in faces:
            cut[f] = key
    hl = shaped(car, R["hl_shape"], "pf") if "hl_shape" in R else \
        car.face_set(pf=(R["hl"][0], car.pf_corner + R["hl"][1]), rows=R["hl_rows"])
    add_region("hl", hl)
    tl = shaped(car, R["tl_shape"], "pr") if "tl_shape" in R else \
        car.face_set(pr=(R["tl"][0], car.pr_corner + R["tl"][1]), rows=R["tl_rows"])
    add_region("tl", tl)
    gr = shaped(car, R["grille_shape"], "pf") if "grille_shape" in R else \
        car.face_set(pf=(0.0, R["grille"][0]), rows=R["grille_rows"])
    add_region("grille", gr)
    intakes = set()
    for (p0, p1, r0, r1) in BF["intakes"]:
        intakes |= car.face_set(pf=(p0, p1), rows=(r0, r1))
    add_region("intake", intakes)
    rvents = set()
    for (p0, p1, r0, r1) in BR["vents"]:
        rvents |= car.face_set(pr=(p0, p1), rows=(r0, r1))
    add_region("rvent", rvents)
    gar = car.face_set(pr=(0.0, R["garnish"][0]), rows=R["garnish_rows"]) if "garnish" in R else set()
    add_region("garnish", gar)
    if "plate" in R:
        add_region("plate", car.face_set(pr=(0.0, R["plate"][0]), rows=R["plate_rows"]))
    exh = car.face_set(pr=R["exh"], rows=R["exh_rows"])
    add_region("exh", exh)
    skv = set()
    for (y0, y1, r0, r1) in SK.get("vents", []):
        skv |= set((c, r) for c in range(nC - 1) for r in range(r0, r1)
                   if cols[c]["kind"] == "side" and y0 <= cols[c]["xy"][1] and cols[c + 1]["xy"][1] <= y1)
    add_region("skvent", skv)
    sint = set()   # side intakes (mid-engine cars): band recesses on the flank, part of the body
    for (y0, y1, r0, r1) in R.get("side_int", []):
        sint |= set((c, r) for c in range(nC - 1) for r in range(r0, r1)
                    if cols[c]["kind"] == "side" and y0 <= cols[c]["xy"][1] and cols[c + 1]["xy"][1] <= y1)
    add_region("sideint", sint)
    blk = set()
    for (p0, p1, r0, r1) in BF.get("black", []):
        blk |= car.face_set(pf=(p0, p1), rows=(r0, r1))
    for (p0, p1, r0, r1) in BR.get("black", []):
        blk |= car.face_set(pr=(p0, p1), rows=(r0, r1))

    gapcols = [i for i, c in enumerate(cols) if c.get("gap")]

    def btag(c, r):
        if (c, r) in cut:
            return None
        part = part_of(c, r)
        m = "Trim" if (c, r) in blk else "Paint"
        if r >= R_SILL and (c in gapcols or c + 1 in gapcols):
            m = "Trim"
        if r == 0:
            m = "Trim" if part != "body" else m
        return (m, part)
    acc.grid(band, btag, flip=True)

    inward = lambda c, r: car.band_inward(c)

    def inward_lens(c, r):
        n = car.band_inward(c)
        return (n + V((0, 0, -0.35 if r >= NROWS - 5 else 0.0))).normalized()
    # headlights: chrome reflector bowl behind a clear lens
    recess(acc, band, hl, R.get("hl_depth", 0.075), inward_lens, R.get("hl_back", "Chrome"), "Trim", "body",
           lens_mat="Headlight")
    # taillights: red lens over chrome, with a clear reverse segment
    if "tl_shape" in R:
        rev = shaped(car, R.get("rev_shape", []), "pr") & tl
    else:
        rev = set(f for f in tl if cols[f[0]]["pr"] < R["tl"][0] + R.get("rev_w", 0.0))
    recess(acc, band, tl, R.get("tl_depth", 0.05), inward_lens, R.get("tl_back", "Chrome"), "Trim", "body",
           lens_faces={f: ("Headlight" if f in rev else "Taillight") for f in tl})
    recess(acc, band, gr, R.get("grille_depth", 0.05), inward, "Trim", "Trim", "body")
    recess(acc, band, gar, 0.02 if R.get("garnish_mat", "Taillight") else 0.008, inward, "Trim", "Trim", "body",
           lens_mat=R.get("garnish_mat", "Taillight"))
    plate = car.face_set(pr=(0.0, R["plate"][0]), rows=R["plate_rows"]) if "plate" in R else set()
    recess(acc, band, plate, 0.012, inward, "Paint", "Paint", "bumper_r")
    recess(acc, band, intakes, 0.07, inward, "Trim", "Trim", "bumper_f")
    recess(acc, band, rvents, 0.05, inward, "Trim", "Trim", "bumper_r")
    recess(acc, band, exh, 0.12, inward, "Trim", "Trim", "bumper_r")
    recess(acc, band, skv, 0.03, inward, "Trim", "Trim", "skirt")
    recess(acc, band, sint, 0.07, inward, "Trim", "Trim", "body")
    info["regions"] = dict(hl=hl, tl=tl, grille=gr, intake=intakes, rvent=rvents, exh=exh, skvent=skv,
                           sideint=sint)

    # ---- top patch ----
    cab = car.cabin

    def ttag(i, j):
        q = (top[i][j] + top[i + 1][j + 1]) * 0.5
        if cab.inside_base(q.x, q.y):
            return None
        m = "Trim" if (i, j) in groove else "Paint"
        if i < i_h and j < j_cowl:
            return (m, "hood")
        if i < i_h + 1 and j_cowl <= j < j_cowl + 6 and q.y < cab.C["y_wb"] + 0.05:
            return ("Trim", "body")
        return (m, "body")
    acc.grid(top, ttag, flip=True)

    # ---- greenhouse ----
    ccols, roof = cab.build()
    acc.grid(ccols, cab.tag, flip=True)
    acc.grid(roof, lambda i, j: ("Paint", "body"), flip=True)
    # interior skin under the roof and on the inside of pillars (seen through the glass)
    # (coarse: every other row/column of the roof, a few rows of the pillars)
    ri = sorted(set(list(range(0, len(roof), 2)) + [len(roof) - 1]))
    rj = sorted(set(list(range(0, len(roof[0]), 2)) + [len(roof[0]) - 1]))
    inner = [[roof[i][j] - V((0, 0, 0.012)) for j in rj] for i in ri]
    acc.grid(inner, lambda i, j: ("Interior", "body"), flip=False)
    rows_sub = [2, 3, 9, 10, 13]
    cuts = set([0, len(ccols) - 1])
    for ci in range(len(ccols)):
        if ci % 2 == 0 or any(abs(cab.P[ci] - e) < 1e-4 for e in cab.glass_edges) or \
                any(abs(cab.P[ci] - p) < 1e-4 for (p0, p1, k) in cab.regions for p in (p0, p1)):
            cuts.add(ci)
    csub = sorted(cuts)
    icols = [[ccols[ci][r] - cab.nrm[ci] * 0.012 for r in rows_sub] for ci in csub]

    def itag(c, r):
        t = cab.tag(csub[c], rows_sub[r] + (1 if rows_sub[r] in (2, 9) else 0))
        return None if t[0] == "Glass" else ("Interior", "body")
    acc.grid(icols, itag, flip=False)
    info["cabin"] = (ccols, roof)
    return acc, info


# --------------------------------------------------------------------------------------
# Hard-surface details
# --------------------------------------------------------------------------------------
def mirrored(objs):
    out = []
    for o in objs:
        out.append(o)
        out.append(kit.mirror_copy(o))
    return out


def surface_strip(points, width_dir, w, thick, m, name="strip"):
    """Thin slab following a polyline (list of Vector), width along width_dir (Vector)."""
    secs = []
    for p in points:
        a = p - width_dir * (w / 2)
        b = p + width_dir * (w / 2)
        secs.append([a, b, b + V((0, 0, thick)), a + V((0, 0, thick))])
    return kit.loft(name, secs, [m])


def build_details(car, info):
    """Lamp internals, mirrors, handles, fuel cap, wipers, grille slats, liners, floor, interior."""
    S, cab = car.S, car.cabin
    band = info["band"]
    objs = []
    R = info["regions"]

    def region_centre(faces, r_frac=0.5, c_frac=0.5):
        cs = sorted(set(c for c, r in faces))
        rs = sorted(set(r for c, r in faces))
        c = cs[0] + (cs[-1] + 1 - cs[0]) * c_frac
        r = rs[0] + (rs[-1] + 1 - rs[0]) * r_frac
        c0, r0 = int(min(c, len(band) - 2)), int(min(r, len(band[0]) - 2))
        tc, tr = c - c0, r - r0
        p = (band[c0][r0].lerp(band[c0 + 1][r0], tc)).lerp(band[c0][r0 + 1].lerp(band[c0 + 1][r0 + 1], tc), tr)
        return p, car.band_inward(c0)

    # headlight projectors: two bowls + lenses per side
    hl = R["hl"]
    rs = sorted(set(r for c, r in hl)) or [0]
    hgt = (band[0][rs[-1] + 1].z - band[0][rs[0]].z)
    for k, cf in enumerate(S["regions"].get("hl_proj", (0.35, 0.68)) if hl else ()):
        p, inw = region_centre(hl, 0.45, cf)
        rad = min(0.048, max(0.03, hgt * 0.36))
        bowl = kit.sphere("hl_bowl", rad, p + inw * (rad * 0.9 + 0.012), "Chrome", scale=(1, 1, 1), segs=16, rings=7)
        lens = kit.sphere("hl_proj", rad * 0.55, p + inw * (rad * 0.55 + 0.01), "Headlight", segs=12, rings=5)
        ring = kit.cyl("hl_ring", rad * 0.72, 0.012, p + inw * 0.018, "Trim", axis="Y", verts=18,
                       rot=(math.pi / 2, 0, math.atan2(inw.x, -inw.y)))
        objs += mirrored([bowl, lens, ring])
    # tail light internals: horizontal chrome reflector bars (no round lamps)
    tl = R["tl"]
    cs = sorted(set(c for c, r in tl)) or [0]
    rs = sorted(set(r for c, r in tl)) or [0]
    for fr in S["regions"].get("tl_bars", (0.33, 0.66)) if tl else ():
        rr = rs[0] + (rs[-1] + 1 - rs[0]) * fr
        r0 = int(rr)
        t = rr - r0
        pts = [band[c][r0].lerp(band[c][r0 + 1], t) + car.band_inward(c) * 0.028 for c in range(cs[0], cs[-1] + 2)]
        pts = [p for p in pts]
        bar = kit.tube("tl_bar", pts[1:-1], 0.007, "Chrome", res=1)
        objs += mirrored([bar])

    # grille slats (horizontal bars inside the recess)
    gr = R["grille"]
    if gr and "grille_shape" in S["regions"]:
        objs += shaped_grille_bars(car, band, gr, S["regions"].get("grille_bars", "h"),
                                   S["regions"].get("grille_slat_mat", "Trim"))
        if S["regions"].get("grille_frame"):
            objs += region_frame(car, band, gr, S["regions"]["grille_frame"], S["regions"].get("frame_r", 0.008))
    elif gr:
        cs = sorted(set(c for c, r in gr))
        rs = sorted(set(r for c, r in gr))
        for fr in (0.3, 0.7) if len(rs) < 3 else (0.25, 0.5, 0.75):
            rr = rs[0] + (rs[-1] + 1 - rs[0]) * fr
            r0 = int(rr)
            t = rr - r0
            pts = [band[c][r0].lerp(band[c][r0 + 1], t) + car.band_inward(c) * 0.02 for c in range(cs[0], cs[-1] + 2)]
            pts = [V((-p.x, p.y, p.z)) for p in reversed(pts[1:])] + pts
            objs.append(kit.tube("gr_slat", pts, 0.006, S["regions"].get("grille_slat_mat", "Trim"), res=1))

    # round lamps sitting on the surface (classic round headlights) and lamp graphics lines
    for L in S.get("round_lamps", []):
        objs += round_lamp(car, band, L)
    for ln in S.get("lamp_lines", []):
        pts = [band_at(car, band, ln.get("key", "pf"), s_, r_, ln.get("inset", 0.02))[0] for (s_, r_) in ln["pts"]]
        objs += mirrored([kit.tube("lamp_line", pts, ln.get("r", 0.008), ln.get("mat", "Chrome"), res=1)])
    for bx in S.get("boxes", []):
        objs += [kit.box("detail", bx["size"], bx["loc"], bx.get("mat", "Trim"), bev=bx.get("bev", 0.004))]
        if bx.get("mirror", True) and abs(bx["loc"][0]) > 1e-4:
            objs.append(kit.mirror_copy(objs[-1]))

    # door mirrors
    yA = cab.base.at(cab.s_of_p(cab.base, 1.0 + 0.02))[0][1]
    xA = cab.xb(yA + 0.12)
    zA = car.top_z(xA, yA + 0.12)
    mp = V((xA + 0.13, yA + 0.12, zA + 0.085))
    base = kit.box("mir_base", (0.06, 0.12, 0.05), (xA + 0.01, yA + 0.1, zA + 0.03), "Trim", bev=0.012)
    arm = kit.beam("mir_arm", (xA + 0.02, yA + 0.12, zA + 0.04), mp + V((-0.05, 0.0, -0.01)), 0.03, 0.022, "Trim",
                   bev=0.008)
    hous = kit.box("mir_house", (0.15, 0.075, 0.095), (0, 0, 0), "Paint", bev=0.03, segs=3)
    kit.xform(hous, mp, (0, 0, math.radians(-8)))
    glass = kit.box("mir_glass", (0.125, 0.006, 0.072), (0, 0, 0), "Chrome", bev=0.006)
    kit.xform(glass, mp + V((0.002, 0.038, 0.0)), (0, 0, math.radians(-8)))
    objs += mirrored([base, arm, hous, glass])

    # door handles + fuel cap
    yB = cab.base.at(cab.s_of_p(cab.base, 1.0 + cab.C["fB"]))[0][1]
    hp, hn = car.side_point(yB - 0.12, S.get("handle_z", 0.74))
    h = kit.box("handle", (0.012, 0.13, 0.03), (0, 0, 0), "Trim", bev=0.005)
    kit.xform(h, hp + hn * 0.002, (0, math.atan2(-hn.z, hn.x) * 0, 0))
    objs += mirrored([h])
    fy = car.ayr - S.get("fuel_dy", 0.48)
    fp, fn = car.side_point(fy, S.get("fuel_z", 0.74))
    rot = (0, math.pi / 2 - math.atan2(fn.z, fn.x), 0)
    cap = kit.cyl("fuel", 0.052, 0.006, fp + fn * 0.001, "Paint", axis="Z", verts=20,
                  rot=(0, math.pi / 2 + math.asin(max(-1, min(1, fn.z))), 0))
    ring = kit.cyl("fuel_gap", 0.056, 0.004, fp - fn * 0.0005, "Trim", axis="Z", verts=24,
                   rot=(0, math.pi / 2 + math.asin(max(-1, min(1, fn.z))), 0))
    objs += [cap, ring]

    # wipers on the cowl
    ywb = cab.C["y_wb"]
    for x0 in (-0.5, 0.02):
        p0 = V((x0, ywb + 0.02, car.top_z(abs(x0), ywb) + 0.025))
        p1 = V((x0 + 0.45, ywb + 0.06, car.top_z(abs(x0 + 0.45), ywb + 0.06) + 0.03))
        objs.append(kit.beam("wiper", p0, p1, 0.012, 0.01, "Trim", up=(0, 0, 1)))

    # wheel well liners
    tw = S["tire_w"]
    for ay in car.arches:
        x_in = S["track_half"] - tw / 2 - 0.07
        x_out = car.W(ay) - 0.025
        Ra = S["arch_r"] + 0.012
        prof = [(x_out, Ra), (x_in, Ra), (x_in, 0.12)]
        lin = kit.revolve("liner", prof, ["Trim"], steps=20, closed=False, a0=-math.radians(102), a1=math.radians(102))
        for p in lin.data.polygons:
            p.use_smooth = True
        lin.data.flip_normals()
        kit.xform(lin, (0, ay, car.cz))
        objs += mirrored([lin])
    # floor pan
    fl = kit.box("floor", (2 * (S["track_half"] - tw / 2 - 0.08), car.y_tail - car.y_nose - 0.5, 0.02),
                 (0, (car.y_tail + car.y_nose) / 2, min(car.bot(0.0), 0.15) + 0.02), "Trim")
    objs.append(fl)
    for ay, L in ((car.y_nose + 0.5, 0.42), (car.y_tail - 0.45, 0.42)):
        wdt = 2 * (car.W(ay) - 0.22)
        objs.append(kit.box("floor_end", (wdt, L, 0.02), (0, ay, car.bot(ay) + 0.05), "Trim"))

    # rally mud flaps behind every wheel
    if S.get("mudflaps"):
        for ay in car.arches:
            y = ay + S["wheel_r"] + 0.07
            flap = kit.box("mudflap", (S["tire_w"] + 0.03, 0.008, 0.2), (S["track_half"], y, 0.19), "Trim", bev=0.003)
            objs += mirrored([flap])
    # side intake slats, engine-lid louvres
    if R.get("sideint"):
        objs += intake_slats(car, band, R["sideint"])
    for (x0, x1, y0, y1, n) in S.get("deck_vents", []):
        objs += louvre_panel(car, x0, x1, y0, y1, n)
    # pop-up headlight wells (dark cavity under each lid, visible when the lids are raised)
    for pod in S.get("popups", []):
        x0, x1, y0, y1 = pod["x0"], pod["x1"], pod["y0"], pod["y1"]
        hz = info["hood_z"]
        secs = []
        for k in range(7):
            y = y0 + (y1 - y0) * k / 6
            secs.append([V((x0 + (x1 - x0) * i / 4, y, hz(x0 + (x1 - x0) * i / 4, y) + 0.0015)) for i in range(5)])
        well = kit.loft("popup_well", secs, ["Trim"], closed_sections=False, cap=False)
        if well.data.polygons[0].normal.z < 0:
            well.data.flip_normals()
        objs += mirrored([well])
    # interior
    objs += build_interior(car)
    return objs


def shaped_grille_bars(car, band, faces, mode, m):
    """Bars inside a shaped grille recess: 'v' vertical at the column lines, 'h' horizontal at the
    row lines, 'mesh' both."""
    objs = []
    if mode in ("v", "mesh"):
        cs = sorted(set(c for c, r in faces))
        for ci in range(cs[0], cs[-1] + 2):
            rows = sorted(set(r for c, r in faces if c in (ci - 1, ci)))
            both = [r for r in rows if (ci - 1, r) in faces and (ci, r) in faces]
            if not both:
                continue
            lo, hi = min(both), max(both) + 1
            inw = car.band_inward(ci)
            pts = [band[ci][r] + inw * 0.022 for r in range(lo, hi + 1)]
            if len(pts) < 2:
                continue
            o = kit.tube("gr_bar", pts, 0.006, m, res=1)
            objs += [o] if abs(band[ci][lo].x) < 1e-4 else mirrored([o])
    if mode in ("h", "mesh"):
        objs += intake_slats(car, band, faces)
    return objs


def region_frame(car, band, faces, m, r=0.008):
    """Tube surround tracing the outer boundary of a band region (e.g. a chrome grille frame)."""
    edges = set()
    for (c, rr) in faces:
        lp = grid_loop(c, rr)
        for k in range(4):
            edges.add((lp[k], lp[(k + 1) % 4]))
    P = lambda ix: band[ix[0]][ix[1]] - car.band_inward(ix[0]) * 0.003
    bnd = [(a, b) for (a, b) in edges if (b, a) not in edges
           and not (abs(band[a[0]][a[1]].x) < 1e-6 and abs(band[b[0]][b[1]].x) < 1e-6)]
    nxt = {a: b for a, b in bnd}
    incoming = set(b for a, b in bnd)
    starts = [a for a, b in bnd if a not in incoming] or ([bnd[0][0]] if bnd else [])
    used = set()
    objs = []
    for st in starts + [a for a, b in bnd]:
        if st in used or st not in nxt:
            continue
        chain = [st]
        used.add(st)
        cur = st
        closed = False
        while cur in nxt:
            cur = nxt[cur]
            if cur == st:
                closed = True
                break
            if cur in used:
                break
            chain.append(cur)
            used.add(cur)
        pts = [P(ix) for ix in chain]
        if len(pts) < 2:
            continue
        o = kit.tube("frame", pts, r, m, closed=closed, res=1)
        objs += mirrored([o])
    return objs


def round_lamp(car, band, L):
    """Round headlight: trim bezel, chrome bowl, projector and a clear domed lens, placed on the band
    at (pf, row) facing outward, tilted up by `tilt` degrees and toward the side by `yaw`."""
    p, n = band_at(car, band, L.get("key", "pf"), L["pf"], L["row"], -L.get("proud", 0.0))
    n = V((n.x, n.y, 0.0)).normalized()
    side = V((n.y, -n.x, 0.0))
    yaw = math.radians(L.get("yaw", 0.0))
    n = (n * math.cos(yaw) + side * math.sin(yaw)).normalized()
    tilt = math.radians(L.get("tilt", 0.0))
    n = (n * math.cos(tilt) + V((0, 0, math.sin(tilt)))).normalized()
    if L.get("x") is not None:
        p = V((L["x"], p.y, p.z))
    if L.get("dz"):
        p = p + V((0, 0, L["dz"]))
    r = L["r"]
    q = V((0, 0, 1)).rotation_difference(n)
    M = Matrix.Translation(p) @ q.to_matrix().to_4x4()
    out = []
    bez = kit.cyl("rl_bezel", r + L.get("bezel", 0.014), 0.09, (0, 0, -0.035), L.get("bezel_mat", "Trim"),
                  axis="Z", verts=28)
    bowl = kit.cyl("rl_bowl", r, 0.012, (0, 0, 0.004), "Chrome", axis="Z", verts=28)
    lm = L.get("mat", "Headlight")
    proj = kit.sphere("rl_proj", r * 0.42, (0, 0, 0.012), lm, scale=(1, 1, 0.6), segs=14, rings=6)
    lens = kit.sphere("rl_lens", r, (0, 0, 0.012), lm, scale=(1, 1, 0.32), segs=24, rings=8)
    out = [bez, bowl, proj, lens]
    if L.get("ring"):
        ring = [V((r * 0.78 * math.cos(a), r * 0.78 * math.sin(a), 0.02))
                for a in [2 * math.pi * k / 24 for k in range(24)]]
        out.append(kit.tube("rl_ring", ring, 0.006, "Chrome", closed=True, res=1))
    for o in out:
        o.data.transform(M)
    return mirrored(out)


def build_interior(car):
    cab, S = car.cabin, car.S
    C = cab.C
    y0, y1 = C["y_wb"] + 0.12, min(C["y_rb"], C["y_rt"] + 0.5) - 0.05
    objs = []
    zf = 0.30
    # inner door/quarter panels
    secs = []
    n = 16
    for k in range(n + 1):
        y = y0 + (y1 - y0) * k / n
        x = cab.xb(y) - 0.05
        zt = car.top_z(x, y) - 0.02
        secs.append([V((x, y, zf)), V((x, y, zt)), V((x - 0.04, y, zt + 0.0))])
    side = kit.loft("int_side", secs, ["Interior"], closed_sections=False, cap=False)
    objs += mirrored([side])
    xw = cab.xb((y0 + y1) / 2) - 0.05
    objs.append(kit.box("int_floor", (2 * xw, y1 - y0, 0.02), (0, (y0 + y1) / 2, zf), "Interior"))
    # dashboard
    ywb = C["y_wb"]
    zd = car.top_z(0.0, ywb) - 0.04
    dash = kit.box("dash", (2 * (cab.xb(ywb + 0.3) - 0.06), 0.42, 0.2), (0, ywb + 0.32, zd - 0.1), "Interior", bev=0.05)
    objs.append(dash)
    # seats
    ys = ywb + C.get("seat_dy", 1.02)
    sh = C.get("seat_h", 1.0)
    for sx in (0.36, -0.36):
        objs.append(kit.box("seat_base", (0.46, 0.5, 0.12), (sx, ys, zf + 0.12), "Interior", bev=0.04))
        back = kit.box("seat_back", (0.46, 0.12, 0.62 * sh), (0, 0, 0), "Interior", bev=0.05, segs=2)
        kit.xform(back, (sx, ys + 0.27, zf + 0.15 + 0.31 * sh), (math.radians(-14), 0, 0))
        objs.append(back)
        objs.append(kit.box("headrest", (0.26, 0.1, 0.15), (sx, ys + 0.36, zf + 0.15 + 0.69 * sh), "Interior",
                            bev=0.04))
    if C.get("rear_seat", True):
        yr = ys + 0.78
        objs.append(kit.box("rear_seat", (1.1, 0.42, 0.14), (0, yr, zf + 0.1), "Interior", bev=0.05))
        back = kit.box("rear_back", (1.1, 0.12, 0.46), (0, 0, 0), "Interior", bev=0.05)
        kit.xform(back, (0, yr + 0.22, zf + 0.36), (math.radians(-22), 0, 0))
        objs.append(back)
    # steering wheel (right-hand drive)
    sw = [V((0.17 * math.cos(a), 0, 0.17 * math.sin(a))) for a in [2 * math.pi * k / 20 for k in range(20)]]
    wheel = kit.tube("steer", sw, 0.016, "Interior", closed=True)
    kit.xform(wheel, (-0.36, ys - 0.42, zd - 0.06), (math.radians(-24), 0, 0))
    objs.append(wheel)
    # rear bulkhead / parcel shelf
    yb = C["y_rb"] - 0.05
    xb = cab.xb(yb) - 0.04
    objs.append(kit.box("bulkhead", (2 * xb, 0.02, car.top_z(0, yb) - zf), (0, y1 + 0.02, (car.top_z(0, yb) + zf) / 2),
                        "Interior"))
    return objs


# --------------------------------------------------------------------------------------
# Body-kit extras (hard surface)
# --------------------------------------------------------------------------------------
def bottom_line(band, cols_range, row=1):
    return [band[c][row] for c in cols_range]


def splitter(car, band, depth, fwd, m="Trim", ends=False):
    """Blade following the front bumper bottom outline, mirrored as one piece."""
    c_end = car.fa[0]
    pts = [band[c][1] for c in range(0, c_end + 1)]
    secs = []
    for i, p in enumerate(pts):
        n = car.cols[i]["n"]
        nv = V((n[0], n[1], 0.0))
        t = 1.0 if car.cols[i]["kind"] == "front" else smoothstep(pts[-1].y, pts[-1].y - 0.25, p.y)
        a = p - nv * 0.08 + V((0, 0, -0.004))
        b = p + nv * (fwd * t) + V((0, 0, -0.004))
        secs.append([a, b, b + V((0, 0, -depth)), a + V((0, 0, -depth))])
    secs = [[V((-q.x, q.y, q.z)) for q in s] for s in reversed(secs[1:])] + secs
    objs = [kit.loft("splitter", secs, [m], cap=True)]
    if ends:
        for s in (1, -1):
            p = pts[min(len(pts) - 1, car.nf + 2)]
            objs.append(kit.box("splitter_end", (0.012, 0.18, 0.07), (s * p.x, p.y + 0.02, p.z - 0.02), m, bev=0.004))
    return objs


def canards(car, band, rows, n=2, length=0.15, reach=0.055):
    objs = []
    i = max(1, car.nf - 1)
    for k in range(n):
        r = rows[0] + k * (rows[1] - rows[0]) / max(1, n - 1) if n > 1 else rows[0]
        r0 = int(r)
        p = band[i][r0].lerp(band[i][r0 + 1], r - r0)
        nn = car.cols[i]["n"]
        nv = V((nn[0], nn[1], 0.0))
        tg = V((-nn[1], nn[0], 0.0))      # tangent toward the rear along the surface
        a = p - tg * (length * 0.5) - nv * 0.01
        b = p + tg * (length * 0.5) - nv * 0.01
        c = p + tg * (length * 0.2) + nv * reach + V((0, 0, 0.012 + 0.01 * k))
        d = p - tg * (length * 0.35) + nv * (reach * 0.7) + V((0, 0, 0.004))
        secs = [[a, b, c, d], [q + V((0, 0, 0.005)) for q in (a, b, c, d)]]
        o = kit.loft("canard", secs, ["Trim"], cap=True, smooth=False)
        objs += mirrored([o])
    return objs


def diffuser(car, band, nfins, h, span):
    objs = []
    rc = len(band) - 1
    p = band[rc][1]
    z0 = p.z
    for k in range(nfins):
        x = -span / 2 + span * k / max(1, nfins - 1)
        yb = p.y
        o = kit.prism("fin", [(0.0, 0.0), (0.55, 0.0), (0.55, 0.02), (0.08, h)], 0.008,
                      (x - 0.004, yb + 0.03, z0 - 0.01), (0, -1, 0), (0, 0, 1), (1, 0, 0), "Trim")
        objs.append(o)
    objs.append(kit.box("diff_plate", (span + 0.1, 0.6, 0.012), (0, p.y - 0.26, z0 - 0.012), "Trim"))
    return objs


def skirt_blade(car, band, depth):
    sk0, sk1 = car.fa[1], car.ra[0]
    pts = [band[c][1] for c in range(sk0, sk1 + 1)]
    secs = []
    for p in pts:
        t = smoothstep(pts[0].y, pts[0].y + 0.12, p.y) * smoothstep(pts[-1].y, pts[-1].y - 0.12, p.y)
        a = p + V((-0.05, 0, -0.004))
        b = p + V((0.012 + 0.01 * t, 0, -0.004))
        secs.append([a, b, b + V((0, 0, -depth * (0.4 + 0.6 * t))), a + V((0, 0, -depth * (0.4 + 0.6 * t)))])
    return mirrored([kit.loft("skirt_blade", secs, ["Trim"], cap=True)])


def louvre_panel(car, x0, x1, y0, y1, n=7, top=None):
    """Hood vent: Trim louvres conforming to the hood surface (top: z function)."""
    zf = top or car.top_z
    objs = []
    nx = 6
    # dark base plate
    secs = []
    for k in range(n * 2 + 1):
        y = y0 + (y1 - y0) * k / (n * 2)
        sec = [V((x0 + (x1 - x0) * i / nx, y, zf(x0 + (x1 - x0) * i / nx, y) + 0.002)) for i in range(nx + 1)]
        secs.append(sec)
    plate = kit.loft("vent_plate", secs, ["Trim"], closed_sections=False, cap=False)
    for p in plate.data.polygons:
        p.use_smooth = True
    if plate.data.polygons[0].normal.z < 0:
        plate.data.flip_normals()
    objs.append(plate)
    for k in range(n):
        y = y0 + (y1 - y0) * (k + 0.5) / n
        pts = [V((x0 + 0.01 + (x1 - x0 - 0.02) * i / nx, y, zf(x0 + (x1 - x0) * i / nx, y) + 0.012)) for i in range(nx + 1)]
        objs.append(kit.loft("louvre", [[p + V((0, -0.012, -0.008)), p + V((0, 0.012, 0.004)), p + V((0, 0.014, -0.002)),
                                          p + V((0, -0.01, -0.012))] for p in pts], ["Trim"], cap=True))
    # raised frame
    ring = [V((x0, y0, 0)), V((x1, y0, 0)), V((x1, y1, 0)), V((x0, y1, 0))]
    ring = [V((p.x, p.y, zf(p.x, p.y) + 0.006)) for p in kit.fillet_path(ring, 0.03, closed=True, steps=4)]
    objs.append(kit.tube("vent_frame", ring, 0.008, "Trim", closed=True, res=1))
    return mirrored(objs)


def scoop_shell(name, zf, y0, L, w, h):
    """Smooth intake scoop sitting on surface zf(x, y): open mouth at y0 (front), fading out rearward."""
    secs = []
    n = 10
    for k in range(n + 1):
        t = k / n
        y = y0 + L * t
        hh = h * (1 - t) ** 0.8 + 0.003
        ww = w * (1 - 0.3 * t)
        sec = []
        for a in range(11):
            u = a / 10
            x = (u - 0.5) * ww
            sec.append(V((x, y, zf(abs(x), y) + hh * (1 - (2 * u - 1) ** 6))))
        sec += [V((ww / 2, y, zf(ww / 2, y) - 0.012)), V((-ww / 2, y, zf(ww / 2, y) - 0.012))]
        secs.append(sec)
    o = kit.loft(name, secs, ["Paint", "Trim"], cap=True, face_mat=lambda s_, i: 1 if s_ == -1 else 0)
    mouth = kit.box(name + "_mouth", (w * 0.8, 0.015, h * 0.6), (0, y0 + 0.008, zf(0, y0) + h * 0.45), "Trim")
    return [o, mouth]


def hood_scoop(car, info, w=0.36, h=0.075, L=0.55):
    top = info["top"]
    yc = top[0][info["j_cowl"]].y
    y0 = yc - 0.75
    return scoop_shell("scoop", lambda x, y: info["hood_z"](x, y) - 0.004, y0, L, w, h)


def grid_z(G, x, y):
    """Height of a (Coons) grid surface at (x, y) by nearest-cell bilinear search (x >= 0)."""
    best = None
    for i in range(len(G) - 1):
        for j in range(len(G[i]) - 1):
            a, b, c = G[i][j], G[i + 1][j], G[i][j + 1]
            if not (min(a.y, c.y) - 0.05 <= y <= max(a.y, c.y) + 0.05):
                continue
            if not (min(a.x, b.x) - 0.05 <= x <= max(a.x, b.x) + 0.05):
                continue
            d = (V((x, y)) - V(((a.x + G[i + 1][j + 1].x) / 2, (a.y + G[i + 1][j + 1].y) / 2))).length
            if best is None or d < best[0]:
                best = (d, i, j)
    if best is None:
        return 0.0
    _, i, j = best
    q = [G[i][j], G[i + 1][j], G[i + 1][j + 1], G[i][j + 1]]
    # inverse-distance blend of the 4 corners
    ws = [1.0 / max(1e-4, (V((x, y)) - V((p.x, p.y))).length) for p in q]
    return sum(w * p.z for w, p in zip(ws, q)) / sum(ws)


# --------------------------------------------------------------------------------------
# Spoilers / roof scoop / exhausts
# --------------------------------------------------------------------------------------
def airfoil(chord, thick=0.12, camber=0.05, n=8):
    up, lo = [], []
    for k in range(n + 1):
        x = (1 - math.cos(math.pi * k / n)) / 2
        yt = 5 * thick * (0.2969 * math.sqrt(x) - 0.126 * x - 0.3516 * x * x + 0.2843 * x ** 3 - 0.1036 * x ** 4)
        yc = camber * 4 * x * (1 - x)
        up.append((x * chord, (yc + yt) * chord))
        lo.append((x * chord, (yc - yt) * chord))
    return up + lo[::-1][1:-1]


def wing(name, span, chord, y_le, z, aoa_deg, m="Paint", thick=0.12, camber=0.06, tip_round=0.06):
    """Inverted-camber wing: leading edge toward the front (-Y), lift downward."""
    prof = airfoil(chord, thick, camber)
    a = math.radians(aoa_deg)
    secs = []
    n = 6
    for k in range(n + 1):
        u = -1 + 2 * k / n
        x = u * span / 2
        # round the tips a little in plan
        sc = 1.0 - (1 - math.sqrt(max(0.0, 1 - max(0.0, abs(u) - (1 - tip_round)) ** 2 / tip_round ** 2))) * 0.0
        sec = []
        for (px, pz) in prof:
            pz = -pz  # inverted: suction side down
            yy = px * math.cos(a) - pz * math.sin(a)
            zz = px * math.sin(a) + pz * math.cos(a)
            sec.append(V((x, y_le + yy * sc, z + zz * sc)))
        secs.append(sec)
    o = kit.loft(name, secs, [m], cap=True)
    return o


def endplate(x, y0, y1, z0, z1, m="Trim", t=0.008):
    out = [(0, 0), (y1 - y0, 0), (y1 - y0 + 0.02, (z1 - z0) * 0.6), (y1 - y0 - 0.03, z1 - z0), (0.02, z1 - z0)]
    return kit.prism("endplate", out, t, (x - t / 2, y0, z0), (0, 1, 0), (0, 0, 1), (1, 0, 0), m)


def build_spoiler(car, k):
    S = car.S
    sp = S["spoiler"]
    objs = []
    deck = car.top_z
    if k == 0:
        return objs
    if k in (1, 2):
        cfg = sp["lip"] if k == 1 else sp["duck"]
        if cfg.get("roof"):
            return roof_lip(car, cfg)
        # follow the trailing edge of the deck
        ye = cfg["y"]
        xs = [-cfg["w"] + 2 * cfg["w"] * i / 24 for i in range(25)]
        secs = []
        for x in xs:
            u = abs(x) / cfg["w"]
            t = 1.0 - smoothstep(0.82, 1.0, u)
            yy = ye - cfg.get("sweep", 0.12) * u ** 2
            L, H = cfg["len"], cfg["h"] * t + 0.003
            z0 = deck(abs(x), yy)
            zf = deck(abs(x), yy - L)
            sec = [V((x, yy - L, zf - 0.004)), V((x, yy - L * 0.5, deck(abs(x), yy - L * 0.5) + H * 0.25)),
                   V((x, yy - 0.01, z0 + H * 0.95)), V((x, yy + cfg.get("kick", 0.02), z0 + H)),
                   V((x, yy + 0.005, z0 + H * 0.55)), V((x, yy, z0 - 0.004))]
            secs.append(sec)
        objs.append(kit.loft("lip", secs, ["Paint"], cap=True))
        return objs
    cfg = sp["wing%d" % k]
    if cfg.get("on_roof"):
        deck = car.cabin.roof_z
    ym = cfg["y"]
    xs = cfg["mounts"]
    zd = deck(abs(xs), ym)
    zw = zd + cfg["h"]
    objs.append(wing("wing", cfg["span"], cfg["chord"], ym - cfg["chord"] * 0.45, zw, cfg["aoa"], cfg.get("mat", "Paint")))
    if k == 5:
        c2 = cfg["chord"] * 0.55
        objs.append(wing("wing2", cfg["span"] * 0.98, c2, ym + cfg["chord"] * 0.35, zw + cfg["gap"], cfg["aoa"] + 14,
                         cfg.get("mat", "Paint"), thick=0.1))
    for s in (1, -1):
        x = s * xs
        z0 = deck(abs(x), ym)
        top = zw - 0.01
        objs.append(kit.prism("upright", [(-0.05, 0.0), (0.07, 0.0), (0.04, top - z0), (-0.03, top - z0)], 0.014,
                              (x - 0.007, ym, z0 - 0.01), (0, 1, 0), (0, 0, 1), (1, 0, 0), cfg.get("up_mat", "Trim")))
        objs.append(kit.box("mount_pad", (0.05, 0.13, 0.012), (x, ym, z0 + 0.002), "Trim", bev=0.004))
        ex = s * cfg["span"] / 2
        zt = zw + (cfg["gap"] + 0.06 if k == 5 else 0.05)
        objs.append(endplate(ex + s * 0.004, ym - cfg["chord"] * 0.55, ym + cfg["chord"] * (0.75 if k == 5 else 0.6),
                             zw - cfg.get("ep_down", 0.07), zt, cfg.get("ep_mat", "Trim")))
    return objs


def roof_lip(car, cfg):
    """Hatchback roof spoiler at the rear edge of the roof."""
    cab = car.cabin
    roof = cab.roof
    secs = []
    n = 20
    for k in range(n + 1):
        u = -1 + 2 * k / n
        x = u * cfg["w"]
        # rear edge of the roof patch at this x
        j = len(roof[0]) - 1
        col = min(range(len(roof)), key=lambda i: abs(roof[i][j].x - abs(x)))
        pe = roof[col][j]
        y = pe.y - 0.02
        z = pe.z
        t = 1 - smoothstep(0.85, 1.0, abs(u))
        L, H = cfg["len"], cfg["h"] * t + 0.004
        sec = [V((x, y - L, cab.roof_z(abs(x), y - L) - 0.006)), V((x, y - L * 0.4, z + H * 0.55)),
               V((x, y + cfg["kick"], z + H * 0.35 - 0.01)), V((x, y + cfg["kick"] - 0.01, z - H * 0.4)),
               V((x, y - 0.02, z - 0.03))]
        secs.append(sec)
    objs = [kit.loft("roof_lip", secs, ["Paint"], cap=True)]
    if cfg.get("plates"):
        for s in (1, -1):
            p = secs[0 if s < 0 else -1]
            objs.append(kit.box("lip_plate", (0.01, cfg["len"] + cfg["kick"], cfg["h"] + 0.04),
                                (s * cfg["w"], p[0].y + (cfg["len"] + cfg["kick"]) / 2, p[1].z - 0.01), "Trim", bev=0.003))
    return objs


def build_roof_scoop(car):
    cab = car.cabin
    return scoop_shell("roof_scoop", cab.roof_z, cab.C["y_wt"] + 0.18, 0.42, 0.34, 0.06)


def exhaust_pos(car):
    R = car.S["regions"]
    p0, p1 = R["exh"]
    r0, r1 = R["exh_rows"]
    # centre of the bumper cut-out on the right (-X) side
    cs = [i for i in range(len(car.cols)) if p0 <= car.cols[i]["pr"] <= p1]
    band = car._stock_band
    c = cs[len(cs) // 2]
    z = 0.5 * (band[c][r0].z + band[c][r1].z)
    p = band[c][(r0 + r1) // 2]
    return V((-p.x, p.y, z))


def build_exhaust(car, k):
    p = exhaust_pos(car)
    objs = []
    y_back = p.y + 0.02

    def tip(x, r, L, lip=0.006):
        prof = [(-L, r * 0.75), (-0.06, r * 0.85), (0.0, r), (0.0, r - lip), (-0.03, r - lip * 1.5), (-L * 0.6, r * 0.7)]
        o = kit.revolve("tip", [(a, b) for a, b in prof], ["Chrome"], steps=24, closed=True)
        kit.xform(o, (x, y_back, p.z), (0, 0, math.pi / 2))
        inner = kit.cyl("tip_in", r - lip * 1.2, 0.01, (x, y_back - 0.09, p.z), "Trim", axis="Y", verts=20)
        return [o, inner]
    if k == 0:
        objs += tip(p.x, 0.034, 0.16)
    elif k == 1:
        objs += tip(p.x, 0.058, 0.24, 0.008)
    else:
        objs += tip(p.x - 0.045, 0.038, 0.2)
        objs += tip(p.x + 0.045, 0.038, 0.2)
    objs.append(kit.cyl("pipe", 0.028, 0.5, (p.x, y_back - 0.38, p.z), "Trim", axis="Y", verts=12))
    return objs, V((p.x, y_back, p.z))


# --------------------------------------------------------------------------------------
# Widebody (over-fenders) and pop-up headlights
# --------------------------------------------------------------------------------------
WIDE = {
    # level: (lip out, radial width front, radial width rear, plateau, rivets)
    1: dict(out=0.048, wf=0.09, wr=0.10, plateau=0.25, rivets=True, mat="Trim"),
    2: dict(out=0.078, wf=0.14, wr=0.17, plateau=0.55, rivets=False, mat="Paint"),
}


def flare_piece(car, ay, cfg, W, rear):
    """Over-fender around the arch centred at ay: a closed loft along the arch edge, each
    section running from the lip (out from the body) over the flank and tucking back in."""
    S = car.S
    out = cfg["out"] * (1.12 if rear else 1.0)
    edge = car.arch_edge(ay, n=28)
    cz = car.cz
    secs = []
    rivet_pts = []
    zmin = car.bot(ay) + 0.06
    for k, (y, z) in enumerate(edge):
        if z < zmin:
            z = zmin
        ry, rz = y - ay, max(0.0, z - cz)
        ln = math.hypot(ry, rz) or 1.0
        ry, rz = ry / ln, rz / ln
        # keep the flare below the shoulder fillet
        zmax = car.sh(y) - S["fillet"] - 0.03
        Wk = W if rz < 0.05 else min(W, max(0.03, (zmax - z) / rz))
        # taper toward the bottom of the legs so it melts into the sill
        tap = 0.55 + 0.45 * smoothstep(zmin, zmin + 0.16, z)
        o = out * tap

        def xs(yy, zz):
            return car.side_point(yy, zz)[0].x
        x0 = xs(y, z)
        sec = [V((x0 - 0.03, y + ry * 0.012, z + rz * 0.012)),
               V((x0 + o - 0.012, y - ry * 0.002, z - rz * 0.002)),
               V((x0 + o, y + ry * 0.012, z + rz * 0.012))]
        for u in (0.12, 0.25, 0.4, 0.55, 0.7, 0.85, 1.0):
            d = Wk * u
            yy, zz = y + ry * d, z + rz * d
            b = o * (1.0 - smoothstep(cfg["plateau"], 1.0, u))
            sec.append(V((xs(yy, zz) + b + 0.0025, yy, zz)))
            if cfg["rivets"] and abs(u - 0.4) < 1e-6 and k % 3 == 1 and z > zmin + 0.02:
                rivet_pts.append(V((xs(yy, zz) + b + 0.004, yy, zz)))
        yy, zz = y + ry * (Wk + 0.004), z + rz * (Wk + 0.004)
        sec.append(V((xs(yy, zz) - 0.012, yy, zz)))
        secs.append(sec)
    o = kit.loft("flare", secs, [cfg["mat"]], closed_sections=True, cap=True)
    objs = [o]
    for p in rivet_pts:
        objs.append(kit.cyl("rivet", 0.0085, 0.01, p, "Chrome", axis="X", verts=8))
    return objs


def build_widebody(car, level):
    if level == 0:
        return []
    cfg = WIDE[level]
    objs = []
    objs += flare_piece(car, car.ayf, cfg, cfg["wf"], False)
    objs += flare_piece(car, car.ayr, cfg, cfg["wr"], True)
    if level == 2:
        # side strake joining the flares low on the doors (full-width body line)
        sk0, sk1 = car.ayf + car.S["arch_r"] + 0.05, car.ayr - car.S["arch_r"] - 0.05
        secs = []
        n = 16
        for k in range(n + 1):
            y = lerp(sk0, sk1, k / n)
            t = math.sin(math.pi * k / n) ** 0.35
            z0 = car.bot(y) + 0.06
            z1 = z0 + 0.13
            ob = cfg["out"] * (0.55 + 0.25 * (1 - t))
            sec = []
            for f in (0.0, 0.2, 0.55, 0.85, 1.0):
                zz = lerp(z0, z1, f)
                x = car.side_point(y, zz)[0].x
                bump = ob * (1.0 - smoothstep(0.5, 1.0, f))
                sec.append(V((x + bump + 0.002, y, zz)))
            sec.append(V((car.side_point(y, z1 + 0.004)[0].x - 0.012, y, z1 + 0.004)))
            sec.append(V((car.side_point(y, z0)[0].x - 0.03, y, z0 + 0.01)))
            secs.append(sec)
        objs.append(kit.loft("wide_sill", secs, ["Paint"], closed_sections=True, cap=True))
    for o in objs:
        kit.harden(o, 40.0, weighted=False)
    return mirrored(objs)


POPUP_ANGLE = 60.0   # degrees the lids rotate up (car_visual uses the same value)


def build_popups(car, info):
    """Pop-up headlight pods, closed, one object per side with its origin on the hinge (rear
    top edge of the lid, axle along X). Rotating -POPUP_ANGLE about local X raises the front;
    the lens (forward-down when closed) then faces straight ahead."""
    S = car.S
    out = []
    hz = info["hood_z"]
    th = math.radians(POPUP_ANGLE)
    lens_centres = []
    for pod in S.get("popups", []):
        x0, x1, y0, y1 = pod["x0"], pod["x1"], pod["y0"], pod["y1"]
        xc = 0.5 * (x0 + x1)
        H = V((xc, y1, hz(xc, y1) + 0.006))
        L = y1 - y0
        depth = pod.get("depth", 0.11)
        secs = []
        nx = 6
        for i in range(nx + 1):
            x = x0 + (x1 - x0) * i / nx
            lid = []
            for k in range(7):
                y = y0 + L * k / 6
                lid.append(V((x, y, hz(x, y) + 0.006)))
            A = lid[0]
            # lens face from A, tilted so it faces forward once raised
            dirv = V((0.0, math.sin(th), -math.cos(th)))
            C = A + dirv * (depth / math.cos(th))
            B = V((x, y1 - 0.02, H.z - depth))
            sec = lid + [B, C]
            secs.append(sec)
        nl = 7

        def fm(si, ei):
            if ei == -1:
                return 1
            if ei < nl - 1:
                return 0          # lid (paint)
            if ei == nl + 1:
                return 2          # C -> A: lens
            return 1
        o = kit.loft("popup", secs, ["Paint", "Trim", "Headlight"], cap=True, face_mat=fm, smooth=False)
        # reflector + projector behind the lens
        A0 = secs[nx // 2][0]
        C0 = secs[nx // 2][-1]
        mid = (A0 + C0) * 0.5
        nrm = V((0.0, -math.cos(th), -math.sin(th)))
        refl = kit.box("popup_refl", ((x1 - x0) * 0.86, 0.01, (A0 - C0).length * 0.8), (0, 0, 0), "Chrome")
        kit.xform(refl, mid - nrm * 0.025, (th, 0, 0))
        bulb = kit.sphere("popup_bulb", 0.034, mid - nrm * 0.012, "Headlight", segs=12, rings=6)
        po = kit.join([o, refl, bulb], "popup")
        kit.harden(po, 35.0, weighted=False)
        po.data.transform(Matrix.Translation(-H))
        po.location = H
        # raised lens centre (for the headlight empties)
        R = Matrix.Rotation(-th, 3, "X")
        lens_centres.append(H + R @ (mid - H))
        out.append((po, H))
    return out, lens_centres


# --------------------------------------------------------------------------------------
# Wheels (templates at the origin, axle along X, outer face toward +X)
# --------------------------------------------------------------------------------------
def build_tire(S):
    R = S["wheel_r"]
    rr = S["rim_r"]
    hw = S["tire_w"] / 2
    side = R - rr
    g = [(-0.068, 0.012, 0.007), (-0.024, 0.009, 0.006), (0.024, 0.009, 0.006), (0.068, 0.012, 0.007)]
    g = [(c * hw / 0.1125, w, d) for c, w, d in g]
    tread = [(-hw + 0.012, R - 0.004)]
    for c, w, d in g:
        tread += [(c - w / 2 - 0.002, R), (c - w / 2, R - d), (c + w / 2, R - d), (c + w / 2 + 0.002, R)]
    tread += [(hw - 0.012, R - 0.004)]
    wall = lambda f: hw + 0.006 * math.sin(math.pi * f) - 0.004 * f
    outer = [(hw - 0.003, R - 0.012), (hw + 0.002, R - 0.03)]
    for f in (0.3, 0.45, 0.6, 0.72):
        outer.append((wall(f), R - side * f))
    outer += [(hw - 0.002, rr + 0.03), (hw + 0.004, rr + 0.022), (hw + 0.004, rr + 0.014), (hw - 0.006, rr + 0.006),
              (hw - 0.012, rr)]
    inner = [(-x, r) for (x, r) in outer[::-1]]
    prof = [(x, r) for (x, r) in outer[::-1]] + [(x, r) for (x, r) in tread[::-1]] + [(x, r) for (x, r) in inner[::-1]]
    # closed: ... back along the bead seat
    prof = [(x, r) for (x, r) in prof]
    o = kit.revolve("tire", prof[::-1], ["Tire"], steps=40, closed=True)
    # sidewall ribs (subtle, both faces)
    return kit.harden(o, 40.0, weighted=False)


def rim_barrel(S, face_x, lip_x=None):
    rr = S["rim_r"]
    hw = S["tire_w"] / 2 - 0.01
    prof = [(hw + 0.004, rr + 0.012), (hw - 0.006, rr + 0.015), (hw - 0.014, rr - 0.004), (face_x + 0.004, rr - 0.014),
            (face_x - 0.012, rr - 0.03), (-hw + 0.02, rr - 0.03), (-hw, rr + 0.01), (-hw - 0.004, rr - 0.004),
            (face_x - 0.02, rr - 0.042), (hw - 0.02, rr - 0.022), (hw - 0.002, rr)]
    return kit.revolve("barrel", prof, ["Rim"], steps=36, closed=True)


def spoke(r0, r1, th0, w0, w1, x0, x1, t0, t1, sweep=0.0, n=5, prof=None):
    """Lofted spoke from radius r0 to r1 around angle th0 (radians). x(r) from x0 to x1."""
    secs = []
    prof = prof or [(-0.5, 0.0), (-0.35, 0.85), (0.35, 0.85), (0.5, 0.0), (0.0, -0.35)]
    for k in range(n + 1):
        f = k / n
        r = lerp(r0, r1, f)
        th = th0 + sweep * f
        w = lerp(w0, w1, f)
        t = lerp(t0, t1, f)
        x = lerp(x0, x1, f ** 1.3)
        d = V((0, math.sin(th), math.cos(th)))
        tg = V((0, math.cos(th), -math.sin(th)))
        secs.append([V((x, 0, 0)) + d * r + tg * (u * w) + V((v * t, 0, 0)) for (u, v) in prof])
    return secs


def build_rim(S, k):
    rr = S["rim_r"]
    hw = S["tire_w"] / 2 - 0.01
    objs = []
    r_in = rr - 0.03
    hub_r = 0.072

    def hub(x, r=hub_r, cap=0.035, nuts=5):
        o = [kit.revolve("hub", [(x - 0.03, r), (x, r), (x + 0.012, r * 0.85), (x + 0.016, cap + 0.006), (x + 0.02, cap),
                                 (x + 0.024, 0.0), (x - 0.03, 0.0)], ["Rim"], steps=20)]
        for i in range(nuts):
            a = 2 * math.pi * i / nuts + math.pi / nuts
            o.append(kit.cyl("nut", 0.0095, 0.018, (x + 0.012, 0.05 * math.sin(a), 0.05 * math.cos(a)), "Rim",
                             axis="X", verts=6))
        return o

    def loft_spokes(lst):
        out = []
        for secs in lst:
            out.append(kit.loft("spoke", secs, ["Rim"], cap=True))
        o = kit.join(out, "spokes")
        return kit.harden(o, 40.0, weighted=False)

    if k == 0:   # 5-spoke, concave, chunky
        fx = 0.035
        objs.append(rim_barrel(S, fx))
        objs.append(loft_spokes([spoke(hub_r * 0.8, r_in + 0.008, 2 * math.pi * i / 5, 0.055, 0.075, hw - 0.035, fx + 0.04,
                                       0.03, 0.022) for i in range(5)]))
        objs += hub(hw - 0.03)
    elif k == 1:  # multi-spoke mesh (cross-laced)
        fx = 0.03
        objs.append(rim_barrel(S, fx))
        lst = []
        for i in range(10):
            th = 2 * math.pi * i / 10
            for s in (1, -1):
                lst.append(spoke(hub_r * 0.9, r_in + 0.006, th, 0.014, 0.016, hw - 0.045, fx + 0.022, 0.014, 0.012,
                                 sweep=s * 0.32, n=4, prof=[(-0.5, 0.0), (0.0, 0.9), (0.5, 0.0), (0.0, -0.4)]))
        objs.append(loft_spokes(lst))
        objs.append(kit.revolve("mesh_ring", [(fx + 0.01, r_in - 0.012), (fx + 0.03, r_in - 0.012), (fx + 0.03, r_in + 0.004),
                                              (fx + 0.01, r_in + 0.004)], ["Rim"], steps=30))
        objs += hub(hw - 0.042, cap=0.04)
    elif k == 2:  # 6 split spokes
        fx = 0.04
        objs.append(rim_barrel(S, fx))
        lst = []
        for i in range(6):
            th = 2 * math.pi * i / 6
            for s in (1, -1):
                lst.append(spoke(hub_r * 0.85, r_in + 0.008, th + s * 0.06, 0.024, 0.02, hw - 0.04, fx + 0.035, 0.024,
                                 0.018, sweep=s * 0.1))
        objs.append(loft_spokes(lst))
        objs += hub(hw - 0.035, nuts=6 if False else 5)
    elif k == 3:  # deep dish, 8 spokes, stepped lip
        fx = 0.022
        rd = rr - 0.035
        prof = [(hw + 0.004, rr + 0.012), (hw - 0.004, rr + 0.016), (hw - 0.012, rr + 0.004), (hw - 0.012, rd + 0.008),
                (fx + 0.012, rd), (fx, rd - 0.01), (-hw + 0.03, rr - 0.03), (-hw + 0.012, rr - 0.012), (-hw, rr + 0.012),
                (-hw - 0.006, rr + 0.004), (-hw + 0.005, rr - 0.018), (fx - 0.02, rd - 0.024), (fx + 0.004, rd - 0.016),
                (hw - 0.02, rd - 0.004), (hw - 0.02, rr - 0.012)]
        objs.append(kit.revolve("dish", prof, ["Rim"], steps=36, closed=True))
        objs.append(loft_spokes([spoke(hub_r * 0.85, rd - 0.008, 2 * math.pi * i / 8, 0.026, 0.034, fx + 0.03, fx + 0.006,
                                       0.022, 0.02, n=6) for i in range(8)]))
        # rivets around the lip
        for i in range(12):
            a = 2 * math.pi * i / 12
            objs.append(kit.cyl("rivet", 0.0045, 0.006, (fx + 0.012, (rd + 0.004) * math.sin(a), (rd + 0.004) * math.cos(a)),
                                "Rim", axis="X", verts=6))
        objs += hub(fx + 0.03)
    elif k == 4:  # turbine / disc
        fx = 0.045
        objs.append(rim_barrel(S, fx))
        disc = kit.revolve("disc_face", [(fx + 0.006, r_in + 0.004), (fx + 0.024, r_in * 0.72), (fx + 0.032, hub_r),
                                         (fx + 0.022, hub_r), (fx + 0.014, r_in * 0.72), (fx - 0.004, r_in + 0.004)],
                           ["Rim"], steps=36)
        objs.append(kit.harden(disc, 30.0, weighted=False))
        lst = [spoke(hub_r * 1.05, r_in - 0.002, 2 * math.pi * i / 12, 0.016, 0.03, fx + 0.04, fx + 0.012, 0.01, 0.008,
                     sweep=0.55, n=5, prof=[(-0.5, 0.0), (0.0, 1.0), (0.5, 0.0), (0.0, -0.3)]) for i in range(12)]
        objs.append(loft_spokes(lst))
        # cooling slots: dark-looking cut-ins faked by recessed tiles
        objs += hub(fx + 0.034, cap=0.045)
    else:  # 10 thin spokes
        fx = 0.03
        objs.append(rim_barrel(S, fx))
        objs.append(loft_spokes([spoke(hub_r * 0.85, r_in + 0.008, 2 * math.pi * i / 10, 0.016, 0.02, hw - 0.04, fx + 0.03,
                                       0.022, 0.016) for i in range(10)]))
        objs += hub(hw - 0.035)
    o = kit.join(objs, "rim_%d" % k)
    return o


def build_brakes(S):
    rd = S.get("disc_r", 0.165)
    x = -0.03
    disc = kit.revolve("brake_disc", [(x - 0.014, rd), (x + 0.014, rd), (x + 0.014, 0.09), (x + 0.04, 0.085),
                                      (x + 0.04, 0.035), (x + 0.03, 0.035), (x + 0.03, 0.08), (x - 0.014, 0.09)],
                       ["Chrome"], steps=32)
    disc = kit.harden(disc, 30.0, weighted=False)
    disc.name = disc.data.name = "brake_disc"
    # caliper behind the axle (rear of wheel, +Y), straddling the disc
    cal = []
    a0, a1 = math.radians(60), math.radians(130)
    prof = [(x - 0.034, rd - 0.07), (x + 0.03, rd - 0.07), (x + 0.034, rd + 0.012), (x - 0.038, rd + 0.012)]
    body = kit.revolve("caliper_body", prof, ["Caliper"], steps=8, closed=True, a0=a0, a1=a1)
    # caps on the ends
    o = kit.harden(body, 35.0, weighted=False)
    o.name = o.data.name = "caliper"
    for p in o.data.polygons:
        p.use_smooth = True
    return disc, o


# --------------------------------------------------------------------------------------
# Assembly / export
# --------------------------------------------------------------------------------------
def build_car(cid, export=True):
    kit.reset_scene()
    S = SPECS[cid]
    kit.car_materials(S["paint"])
    car = Car(cid, S)
    result = {}
    stock = dict(bf=0, br=0, sk=0, hood=0)
    acc, info = build_shell(car, stock)
    car._stock_band = info["band"]
    parts = acc.build(name_map={"hood": "hood_0", "bumper_f": "bumper_f_0", "bumper_r": "bumper_r_0",
                                "skirt": "skirt_0"})
    body = parts["body"]
    details = build_details(car, info)
    for o in details:
        kit.harden(o, 35.0, weighted=False)
    body = kit.join([body] + details, "body")
    result["body"] = body
    for k in ("hood", "bumper_f", "bumper_r", "skirt"):
        result[k + "_0"] = parts[k]
    infos = {"hood_0": info, "bumper_f_0": info, "bumper_r_0": info, "skirt_0": info}
    for slot, key, n in (("bumper_f", "bf", 4), ("bumper_r", "br", 4), ("skirt", "sk", 4), ("hood", "hood", 3)):
        for v in range(1, n):
            var = dict(stock)
            var[key] = v
            a2, inf2 = build_shell(car, var)
            nm = "%s_%d" % (slot, v)
            o = a2.build(parts_filter=[slot], name_map={slot: nm})[slot]
            result[nm] = o
            infos[nm] = inf2
    # extras on variants
    K = S["kit"]
    for v in range(4):
        nm = "bumper_f_%d" % v
        cfg = K["bf"][v]
        ex = []
        band = infos[nm]["band"]
        if cfg.get("splitter"):
            ex += splitter(car, band, 0.012, cfg["splitter"], ends=cfg.get("ends", False))
        if cfg.get("canards"):
            ex += canards(car, band, cfg["canard_rows"], cfg["canards"])
        if cfg.get("slats"):
            ex += intake_slats(car, band, infos[nm]["regions"]["intake"])
        if ex:
            for o in ex:
                kit.harden(o, 35.0, weighted=False)
            result[nm] = kit.join([result[nm]] + ex, nm)
    for v in range(4):
        nm = "bumper_r_%d" % v
        cfg = K["br"][v]
        if cfg.get("fins"):
            ex = diffuser(car, infos[nm]["band"], cfg["fins"], cfg["fin_h"], cfg["span"])
            for o in ex:
                kit.harden(o, 35.0, weighted=False)
            result[nm] = kit.join([result[nm]] + ex, nm)
    for v in range(4):
        nm = "skirt_%d" % v
        cfg = K["sk"][v]
        if cfg.get("blade"):
            ex = skirt_blade(car, infos[nm]["band"], cfg["blade"])
            for o in ex:
                kit.harden(o, 35.0, weighted=False)
            result[nm] = kit.join([result[nm]] + ex, nm)
    hv = K["hood"]
    for v in range(3):
        nm = "hood_%d" % v
        cfg = hv[v]
        ex = []
        top = infos[nm]["top"]
        zf = infos[nm]["hood_z"]
        for (x0, x1, y0, y1, n) in cfg.get("vents", []):
            ex += louvre_panel(car, x0, x1, y0, y1, n, top=zf)
        if cfg.get("scoop"):
            ex += hood_scoop(car, infos[nm], *cfg["scoop"])
        for o in ex:
            kit.harden(o, 35.0, weighted=False)
        if ex:
            result[nm] = kit.join([result[nm]] + ex, nm)
    # spoilers
    sp0 = bpy.data.objects.new("spoiler_0", None)
    bpy.context.scene.collection.objects.link(sp0)
    result["spoiler_0"] = sp0
    for v in range(1, 6):
        result["spoiler_%d" % v] = kit.join(build_spoiler(car, v), "spoiler_%d" % v)
    rs0 = bpy.data.objects.new("roof_scoop_0", None)
    bpy.context.scene.collection.objects.link(rs0)
    result["roof_scoop_0"] = rs0
    result["roof_scoop_1"] = kit.join(build_roof_scoop(car), "roof_scoop_1")
    wb0 = bpy.data.objects.new("widebody_0", None)
    bpy.context.scene.collection.objects.link(wb0)
    result["widebody_0"] = wb0
    for v in (1, 2):
        result["widebody_%d" % v] = kit.join(build_widebody(car, v), "widebody_%d" % v)
    pods, lens = build_popups(car, info)
    if pods:
        po, H = pods[0]
        po.name = po.data.name = "popup_L"
        pr = kit.mirror_copy(po, "popup_R")
        pr.data.name = "popup_R"
        pr.location = (-H.x, H.y, H.z)
        result["popup_L"], result["popup_R"] = po, pr
    for v in range(3):
        objs, tip = build_exhaust(car, v)
        result["exhaust_%d" % v] = kit.join(objs, "exhaust_%d" % v)
    # wheels
    result["tire"] = build_tire(S)
    result["tire"].name = result["tire"].data.name = "tire"
    for k in range(6):
        result["rim_%d" % k] = build_rim(S, k)
    disc, cal = build_brakes(S)
    result["brake_disc"], result["caliper"] = disc, cal
    # hard-surface parts: smooth + sharp-by-angle normals (shell parts already carry custom normals)
    for nm, o in result.items():
        if o.type == "MESH" and not o.data.has_custom_normals:
            kit.harden(o, 40.0, weighted=False)
    # empties
    wx, wz = S["track_half"], S["wheel_r"]
    emp = {}
    for nm, x, y in (("wheel_FL", wx, car.ayf), ("wheel_FR", -wx, car.ayf), ("wheel_RL", wx, car.ayr),
                     ("wheel_RR", -wx, car.ayr)):
        emp[nm] = kit.empty(nm, (x, y, wz))
    def rl_centre(key):
        for L in S.get("round_lamps", []):
            if L.get("key", "pf") == key and not L.get("aux"):
                p = band_at(car, info["band"], key, L["pf"], L["row"])[0]
                return V((L["x"] if L.get("x") is not None else p.x, p.y, p.z + L.get("dz", 0.0)))
        return None
    hlc = lens[0] if pods else (rl_centre("pf") if not info["regions"]["hl"] else lamp_centre(car, info, "hl"))
    tlc = rl_centre("pr") if not info["regions"]["tl"] else lamp_centre(car, info, "tl")
    emp["headlight_L"] = kit.empty("headlight_L", hlc)
    emp["headlight_R"] = kit.empty("headlight_R", (-hlc.x, hlc.y, hlc.z))
    emp["taillight_L"] = kit.empty("taillight_L", tlc)
    emp["taillight_R"] = kit.empty("taillight_R", (-tlc.x, tlc.y, tlc.z))
    emp["exhaust_tip"] = kit.empty("exhaust_tip", tip)
    emp["underglow"] = kit.empty("underglow", (0, 0, 0.15))
    yc = car.S["y_cowl"]
    emp["cam_bonnet"] = kit.empty("cam_bonnet", (0, yc - 0.3, car.top_z(0, yc - 0.3) + 0.1))
    result.update(emp)
    car.result = result
    return car


def intake_slats(car, band, faces):
    if not faces:
        return []
    objs = []
    cs = sorted(set(c for c, r in faces))
    rows = sorted(set(r for c, r in faces))
    # group contiguous column runs
    runs, cur = [], [cs[0]]
    for c in cs[1:]:
        if c == cur[-1] + 1:
            cur.append(c)
        else:
            runs.append(cur)
            cur = [c]
    runs.append(cur)
    for run in runs:
        rr = sorted(set(r for c, r in faces if c in run))
        for r in rr[1:]:
            pts = [band[c][r] + car.band_inward(c) * 0.025 for c in range(run[0], run[-1] + 2)]
            if run[0] == 0:
                pts = [V((-p.x, p.y, p.z)) for p in reversed(pts[1:])] + pts
                objs.append(kit.tube("slat", pts, 0.005, "Trim", res=1))
            else:
                objs += mirrored([kit.tube("slat", pts, 0.005, "Trim", res=1)])
    return objs


def lamp_centre(car, info, key):
    faces = info["regions"][key]
    band = info["band"]
    pts = [band[c][r] for (c, r) in faces]
    p = sum(pts, V()) / len(pts)
    return p


EXPORT_ORDER = (["body"] + ["bumper_f_%d" % i for i in range(4)] + ["bumper_r_%d" % i for i in range(4)]
                + ["skirt_%d" % i for i in range(4)] + ["spoiler_%d" % i for i in range(6)]
                + ["hood_%d" % i for i in range(3)] + ["roof_scoop_0", "roof_scoop_1"]
                + ["exhaust_%d" % i for i in range(3)] + ["tire"] + ["rim_%d" % i for i in range(6)]
                + ["brake_disc", "caliper", "wheel_FL", "wheel_FR", "wheel_RL", "wheel_RR", "headlight_L",
                   "headlight_R", "taillight_L", "taillight_R", "exhaust_tip", "underglow", "cam_bonnet"])


def export_order(res):
    order = list(EXPORT_ORDER)
    i = order.index("tire")
    order[i:i] = ["widebody_%d" % k for k in range(3)] + [k for k in ("popup_L", "popup_R") if k in res]
    return order


def export(car):
    res = car.result
    path = os.path.join(ROOT, "assets", "cars", car.id, car.id + ".glb")
    order = export_order(res)
    objs = [res[k] for k in order]
    total = 0
    lines = []
    for k in order:
        t = kit.tri_count(res[k])
        total += t
        lines.append("  %-14s %6d" % (k, t))
    lo, hi = V((1e9, 1e9, 1e9)), V((-1e9, -1e9, -1e9))
    for k in ("body", "bumper_f_0", "bumper_r_0", "skirt_0", "hood_0"):
        for v in res[k].data.vertices:
            lo = V((min(lo.x, v.co.x), min(lo.y, v.co.y), min(lo.z, v.co.z)))
            hi = V((max(hi.x, v.co.x), max(hi.y, v.co.y), max(hi.z, v.co.z)))
    print("[%s] DIMS length %.3f width(incl. mirrors) %.3f height %.3f" % (car.id, hi.y - lo.y, hi.x - lo.x, hi.z))
    kit.export_glb(path, objs)
    print("[%s] triangles:\n%s\n[%s] TOTAL %d -> %s" % (car.id, "\n".join(lines), car.id, total, path))
    return total


# --------------------------------------------------------------------------------------
# Preview renders
# --------------------------------------------------------------------------------------
def setup_render():
    scn = bpy.context.scene
    scn.render.engine = "BLENDER_EEVEE"
    scn.render.resolution_x = 1400
    scn.render.resolution_y = 860
    try:
        scn.eevee.taa_render_samples = 48
        scn.eevee.use_raytracing = True
    except Exception:
        pass
    world = bpy.data.worlds.new("w")
    scn.world = world
    nt = world.node_tree
    bg = nt.nodes.get("Background")
    # soft studio gradient: brighter above
    tc = nt.nodes.new("ShaderNodeTexCoord")
    sep = nt.nodes.new("ShaderNodeSeparateXYZ")
    ramp = nt.nodes.new("ShaderNodeValToRGB")
    ramp.color_ramp.elements[0].position = 0.45
    ramp.color_ramp.elements[0].color = (0.015, 0.016, 0.02, 1)
    ramp.color_ramp.elements[1].position = 0.75
    ramp.color_ramp.elements[1].color = (0.32, 0.34, 0.38, 1)
    nt.links.new(tc.outputs["Generated"], sep.inputs[0])
    mp = nt.nodes.new("ShaderNodeMapRange")
    mp.inputs["From Min"].default_value = -1.0
    mp.inputs["From Max"].default_value = 1.0
    nt.links.new(tc.outputs["Normal"], sep.inputs[0])
    nt.links.new(sep.outputs["Z"], mp.inputs["Value"])
    nt.links.new(mp.outputs["Result"], ramp.inputs["Fac"])
    nt.links.new(ramp.outputs["Color"], bg.inputs["Color"])
    bg.inputs[1].default_value = 1.0
    for name, loc, size, energy in (
            ("key", (4.0, -4.5, 4.5), 4.0, 1200), ("fill", (-5.0, -2.0, 2.5), 5.0, 400),
            ("top", (0.0, 0.0, 6.0), 7.0, 900), ("rim", (-2.5, 6.0, 3.0), 4.0, 700),
            ("strip", (6.0, 1.0, 2.0), 3.0, 500)):
        L = bpy.data.lights.new(name, "AREA")
        L.size = size
        L.energy = energy
        o = bpy.data.objects.new(name, L)
        o.location = loc
        o.rotation_euler = (V((0, 0, 0.6)) - V(loc)).to_track_quat("-Z", "Y").to_euler()
        scn.collection.objects.link(o)
    gm = kit.mat("Ground", "#202125", 0.3)
    bpy.ops.mesh.primitive_plane_add(size=60)
    g = bpy.context.active_object
    g.data.materials.append(gm)
    cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
    cam.data.lens = 55
    scn.collection.objects.link(cam)
    scn.camera = cam
    try:
        scn.view_settings.view_transform = "AgX"
        scn.view_settings.look = "AgX - Medium High Contrast"
    except Exception:
        pass
    return cam


WIDE_TRACK = (0.0, 0.03, 0.055)   # extra track per side for widebody 0/1/2 (car_visual.gd too)


def place_wheels(car, rim=0, dx=0.0):
    res = car.result
    made = []
    for nm in ("wheel_FL", "wheel_FR", "wheel_RL", "wheel_RR"):
        e = res[nm]
        for t in ("tire", "rim_%d" % rim, "brake_disc", "caliper"):
            src = res[t]
            o = bpy.data.objects.new(nm + "_" + t, src.data)
            o.location = e.location + V((dx if e.location.x > 0 else -dx, 0, 0))
            if e.location.x < 0:
                o.scale = (-1, 1, 1)
            bpy.context.scene.collection.objects.link(o)
            made.append(o)
    return made


def show_config(car, cfg):
    res = car.result
    keep = {"body", "popup_L", "popup_R"}
    for slot, k in cfg.items():
        keep.add("%s_%d" % (slot, k))
    for nm, o in res.items():
        if o.type != "MESH":
            continue
        o.hide_render = nm not in keep


def render(car, out_dir, extra=True):
    for nm in ("tire", "brake_disc", "caliper") + tuple("rim_%d" % k for k in range(6)):
        car.result[nm].hide_render = True
    cam = setup_render()
    L = car.y_tail - car.y_nose
    s = L / 4.4
    views = {
        "front34": ((5.0 * s, -6.6 * s, 2.0), (0, -0.25, 0.55)),
        "rear34": ((-4.8 * s, 6.6 * s, 2.2), (0, 0.25, 0.6)),
        "side": ((10.0 * s, 0.0, 0.85), (0, 0, 0.62)),
    }
    configs = [("stock", dict(bumper_f=0, bumper_r=0, skirt=0, spoiler=0, hood=0, roof_scoop=0, exhaust=0,
                              widebody=0), 0)]
    if extra:
        configs += [("street", dict(bumper_f=1, bumper_r=1, skirt=1, spoiler=1, hood=1, roof_scoop=0, exhaust=2,
                                    widebody=1), 1),
                    ("tuned", dict(bumper_f=2, bumper_r=2, skirt=2, spoiler=3, hood=2, roof_scoop=1, exhaust=1,
                                   widebody=0), 2),
                    ("full", dict(bumper_f=3, bumper_r=3, skirt=3, spoiler=4, hood=1, roof_scoop=0, exhaust=2,
                                  widebody=2), 3),
                    ("twin", dict(bumper_f=3, bumper_r=3, skirt=3, spoiler=5, hood=2, roof_scoop=1, exhaust=1,
                                  widebody=1), 4),
                    ("duck", dict(bumper_f=1, bumper_r=2, skirt=2, spoiler=2, hood=0, roof_scoop=0, exhaust=0,
                                  widebody=0), 5)]
    only = arg("--set")
    if only:
        configs = [c for c in configs if c[0] in only.split(",")]
    scn = bpy.context.scene
    os.makedirs(out_dir, exist_ok=True)
    for name, cfg, rim in configs:
        show_config(car, cfg)
        made = place_wheels(car, rim, WIDE_TRACK[cfg.get("widebody", 0)])
        for k in ("popup_L", "popup_R"):
            if k in car.result:
                car.result[k].rotation_euler.x = -math.radians(POPUP_ANGLE) if name in ("street", "full") else 0.0
        vs = views if name in ("stock", "full") else {k: views[k] for k in ("front34", "rear34")}
        for vk, (eye, at) in vs.items():
            cam.location = V(eye)
            cam.rotation_euler = (V(at) - V(eye)).to_track_quat("-Z", "Y").to_euler()
            scn.render.filepath = os.path.join(out_dir, "%s_%s_%s.png" % (car.id, name, vk))
            bpy.ops.render.render(write_still=True)
        for o in made:
            bpy.data.objects.remove(o)
    if arg("--norims"):
        return
    # wheel close-up of all rims
    show_config(car, dict(bumper_f=0, bumper_r=0, skirt=0, spoiler=0, hood=0, roof_scoop=0, exhaust=0))
    for rim in range(6):
        made = place_wheels(car, rim)
        e = car.result["wheel_FL"].location
        cam.location = e + V((1.6, -0.9, 0.25))
        cam.rotation_euler = (e - cam.location).to_track_quat("-Z", "Y").to_euler()
        scn.render.filepath = os.path.join(out_dir, "%s_rim%d.png" % (car.id, rim))
        scn.render.resolution_x, scn.render.resolution_y = 700, 560
        bpy.ops.render.render(write_still=True)
        scn.render.resolution_x, scn.render.resolution_y = 1400, 860
        for o in made:
            bpy.data.objects.remove(o)


def closeups(car, out_dir, shots):
    cam = setup_render()
    for nm in ("tire", "brake_disc", "caliper") + tuple("rim_%d" % k for k in range(6)):
        car.result[nm].hide_render = True
    show_config(car, dict(bumper_f=0, bumper_r=0, skirt=0, spoiler=0, hood=0, roof_scoop=0, exhaust=0))
    made = place_wheels(car, 0)
    scn = bpy.context.scene
    os.makedirs(out_dir, exist_ok=True)
    for k, (eye, at, cfg) in shots.items():
        if cfg:
            show_config(car, cfg)
        cam.location = V(eye)
        cam.rotation_euler = (V(at) - V(eye)).to_track_quat("-Z", "Y").to_euler()
        scn.render.filepath = os.path.join(out_dir, "%s_%s.png" % (car.id, k))
        bpy.ops.render.render(write_still=True)


def main():
    only = arg("--car")
    if arg("--closeup"):
        car = build_car(only)
        exec(open(arg("--closeup")).read(), {"car": car, "closeups": closeups, "V": V})
        return
    out = arg("--render")
    ids = [only] if only else list(SPECS.keys())
    summary = {}
    for cid in ids:
        car = build_car(cid)
        summary[cid] = export(car)
        if out:
            render(car, out, extra=not arg("--quick"))
    print("SUMMARY", summary)


if __name__ == "__main__":
    main()
