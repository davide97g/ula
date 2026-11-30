"""Shared helpers for the Neon Run world + traffic asset builders (Blender 5.x, headless only).

Authoring space (Blender): Z up, metres, the asset FRONT faces -Y, its left side is +X, origin on
the ground. The glTF exporter's standard conversion gives Godot (x, y, z) = Blender (x, z, -y),
so in Godot the front faces +Z and +Y is up (same frame as docs/car-contract.md).

Everything here is plain bpy/bmesh; no add-ons. kit.py (car pipeline) is imported read-only for
material creation and a few primitives.
"""

import json
import math
import os
import sys

import bmesh
import bpy
from mathutils import Matrix, Vector

HERE = os.path.dirname(os.path.abspath(__file__))
BL = os.path.dirname(HERE)                      # tools/blender
ROOT = os.path.dirname(os.path.dirname(BL))     # project root
if BL not in sys.path:
    sys.path.insert(0, BL)
import kit  # noqa: E402  (read-only reuse)

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
V = Vector


def arg(name, default=None):
    if name in ARGS:
        i = ARGS.index(name)
        return ARGS[i + 1] if i + 1 < len(ARGS) and not ARGS[i + 1].startswith("--") else True
    return default


def reset():
    kit.reset_scene()


# --------------------------------------------------------------------------------------
# Materials (exact names are the contract; see docs/world-assets.md)
# --------------------------------------------------------------------------------------
PALETTE = {
    # buildings
    "Facade": dict(h="#bfbab0", rough=0.86),
    "FacadeAlt": dict(h="#5f5c58", rough=0.8),
    "WindowGlass": dict(h="#0f151c", rough=0.07, metal=0.55, spec=0.9),
    "ShopGlass": dict(h="#10161c", rough=0.05, metal=0.4, spec=0.9),
    "Trim": dict(h="#2a2c30", rough=0.45, metal=0.45),
    "Roof": dict(h="#66645f", rough=0.95),
    "SignPanel": dict(h="#e6e9ee", rough=0.45, emit="#eef3ff", es=1.0),
    "Shutter": dict(h="#9a9da2", rough=0.42, metal=0.7),
    "Concrete": dict(h="#9b978e", rough=0.93),
    "Metal": dict(h="#7b7f86", rough=0.4, metal=0.85),
    "Emissive": dict(h="#ffffff", rough=0.3, emit="#fff1dc", es=6.0),
    "LightRed": dict(h="#5a0000", rough=0.25, emit="#ff1a10", es=8.0),
    "Cladding": dict(h="#a7adb0", rough=0.5, metal=0.5),
    "Awning": dict(h="#8a2430", rough=0.75),
    "RoofTile": dict(h="#3c4048", rough=0.6, metal=0.2),
    # props
    "Glass": dict(h="#b4c4d0", rough=0.04, alpha=0.3, spec=0.9),
    "Paint": dict(h="#d0d2d4", rough=0.45, metal=0.15),
    "Plastic": dict(h="#ff5a0a", rough=0.5),
    "Rubber": dict(h="#141414", rough=0.9),
    "Reflector": dict(h="#f4f4f0", rough=0.25, metal=0.2),
    "Foliage": dict(h="#2f4a26", rough=0.8),
    "Bark": dict(h="#3b2f26", rough=0.9),
    "Soil": dict(h="#2a2420", rough=1.0),
    "LampRed": dict(h="#3a0505", rough=0.15, emit="#ff2010", es=0.0),
    "LampYellow": dict(h="#3a2a05", rough=0.15, emit="#ffb000", es=0.0),
    "LampGreen": dict(h="#05302a", rough=0.15, emit="#10ffc0", es=0.0),
}


def mat(name, **over):
    p = dict(PALETTE.get(name, dict(h="#888888", rough=0.6)))
    p.update(over)
    return kit.mat(name, p["h"], p.get("rough", 0.5), p.get("metal", 0.0), alpha=p.get("alpha", 1.0),
                   emit=p.get("emit"), emit_strength=p.get("es", 0.0), spec=p.get("spec", 0.5))


def ensure(name):
    if name not in kit.MATS:
        mat(name)
    return kit.MATS[name]


# --------------------------------------------------------------------------------------
# Mesh builder: unwelded faces with explicit per-corner UV (metres) and UV2, merged later.
# --------------------------------------------------------------------------------------
def newell(pts):
    n = V((0, 0, 0))
    for i in range(len(pts)):
        a, b = pts[i], pts[(i + 1) % len(pts)]
        n.x += (a.y - b.y) * (a.z + b.z)
        n.y += (a.z - b.z) * (a.x + b.x)
        n.z += (a.x - b.x) * (a.y + b.y)
    return n


def auto_uv(pts, n):
    """World-aligned metres. Walls: u along the wall (left->right seen from outside), v = z.
    Up faces: (x, y). Down faces: (x, -y)."""
    n = n.normalized()
    if abs(n.z) > 0.7:
        s = 1.0 if n.z > 0 else -1.0
        return [(p.x, p.y * s) for p in pts]
    t = V((-n.y, n.x, 0)).normalized()
    return [(p.dot(t), p.z) for p in pts]


class MB:
    """Collects polygons (CCW seen from outside => normal out) with material, UV and UV2."""

    def __init__(self):
        self.verts, self.faces, self.fmat, self.uv, self.uv2, self.ftex = [], [], [], [], [], []

    def __len__(self):
        return len(self.faces)

    def face(self, pts, m, uv=None, uv2=(0.0, 0.0), tex=False):
        """tex=True: UV0 is a 0..1 texture space (v up in Blender -> standard top-left texture
        orientation in Godot). Otherwise UV0 is metres and is exported so that Godot's UV.y grows
        upward in metres (glTF flips V, so we pre-flip). UV2 is always pre-flipped so Godot reads
        the stored values verbatim."""
        pts = [V(p) for p in pts]
        if len(pts) < 3:
            return
        n = newell(pts)
        if n.length < 1e-10:
            return
        if uv is None:
            uv = auto_uv(pts, n)
        b = len(self.verts)
        self.verts.extend(pts)
        self.faces.append(list(range(b, b + len(pts))))
        self.fmat.append(m)
        self.ftex.append(tex)
        self.uv.extend([tuple(x) for x in uv])
        self.uv2.extend([tuple(uv2)] * len(pts))

    def quad(self, a, b, c, d, m, uv=None, uv2=(0.0, 0.0)):
        self.face([a, b, c, d], m, uv, uv2)

    def tri_count(self):
        return sum(len(f) - 2 for f in self.faces)

    # ---- primitives --------------------------------------------------------------------
    def box(self, x0, x1, y0, y1, z0, z1, m, skip=(), mats=None, uv2=(0.0, 0.0)):
        """Axis-aligned box. skip: subset of {'+x','-x','+y','-y','+z','-z'}; mats overrides per side."""
        x0, x1 = min(x0, x1), max(x0, x1)
        y0, y1 = min(y0, y1), max(y0, y1)
        z0, z1 = min(z0, z1), max(z0, z1)
        mats = mats or {}
        P = lambda x, y, z: V((x, y, z))
        sides = {
            "-y": [P(x0, y0, z0), P(x1, y0, z0), P(x1, y0, z1), P(x0, y0, z1)],
            "+y": [P(x1, y1, z0), P(x0, y1, z0), P(x0, y1, z1), P(x1, y1, z1)],
            "+x": [P(x1, y0, z0), P(x1, y1, z0), P(x1, y1, z1), P(x1, y0, z1)],
            "-x": [P(x0, y1, z0), P(x0, y0, z0), P(x0, y0, z1), P(x0, y1, z1)],
            "+z": [P(x0, y0, z1), P(x1, y0, z1), P(x1, y1, z1), P(x0, y1, z1)],
            "-z": [P(x0, y1, z0), P(x1, y1, z0), P(x1, y0, z0), P(x0, y0, z0)],
        }
        for k, q in sides.items():
            if k in skip:
                continue
            self.face(q, mats.get(k, m), uv2=uv2)

    def cbox(self, cx, cy, z0, sx, sy, h, m, **kw):
        self.box(cx - sx / 2, cx + sx / 2, cy - sy / 2, cy + sy / 2, z0, z0 + h, m, **kw)

    def obox(self, center, size, rot_z, m, skip=(), mats=None):
        """Box rotated about Z (rot_z radians) centred at center (x, y, zc)."""
        sub = MB()
        sx, sy, sz = size
        sub.box(-sx / 2, sx / 2, -sy / 2, sy / 2, -sz / 2, sz / 2, m, skip=skip, mats=mats)
        M = Matrix.Translation(V(center)) @ Matrix.Rotation(rot_z, 4, "Z")
        self.merge(sub, M)

    def beam(self, p0, p1, w, d, m, up=(0, 0, 1), caps=True):
        """Box beam from p0 to p1, cross-section w (side) x d (up-ish)."""
        p0, p1 = V(p0), V(p1)
        z = p1 - p0
        L = z.length
        if L < 1e-6:
            return
        z.normalize()
        x = V(up).cross(z)
        if x.length < 1e-4:
            x = V((1, 0, 0)).cross(z)
        x.normalize()
        y = z.cross(x)
        sub = MB()
        sub.box(-w / 2, w / 2, -d / 2, d / 2, 0, L, m, skip=() if caps else ("+z", "-z"))
        R = Matrix((x, y, z)).transposed().to_4x4()
        self.merge(sub, Matrix.Translation(p0) @ R)

    def cyl(self, cx, cy, z0, r, h, m, n=12, cap_top=True, cap_bot=False, r_top=None, cap_m=None):
        """Vertical cylinder/frustum. UV: u = arc length, v = z."""
        rt = r if r_top is None else r_top
        ring0 = [V((cx + r * math.cos(2 * math.pi * k / n), cy + r * math.sin(2 * math.pi * k / n), z0)) for k in range(n)]
        ring1 = [V((cx + rt * math.cos(2 * math.pi * k / n), cy + rt * math.sin(2 * math.pi * k / n), z0 + h)) for k in range(n)]
        seg = 2 * math.pi * r / n
        for k in range(n):
            j = (k + 1) % n
            u0, u1 = k * seg, (k + 1) * seg
            self.face([ring0[k], ring0[j], ring1[j], ring1[k]], m, uv=[(u0, z0), (u1, z0), (u1, z0 + h), (u0, z0 + h)])
        if cap_top and rt > 1e-5:
            self.face(ring1, cap_m or m)
        if cap_bot:
            self.face(ring0[::-1], cap_m or m)

    def tube(self, p0, p1, r, m, n=8, caps=True):
        """Round tube between two points (n sides)."""
        p0, p1 = V(p0), V(p1)
        z = p1 - p0
        L = z.length
        if L < 1e-6:
            return
        sub = MB()
        sub.cyl(0, 0, 0, r, L, m, n=n, cap_top=caps, cap_bot=caps)
        zz = z.normalized()
        ref = V((1, 0, 0)) if abs(zz.z) > 0.9 else V((0, 0, 1))
        xx = ref.cross(zz).normalized()
        yy = zz.cross(xx)
        R = Matrix((xx, yy, zz)).transposed().to_4x4()
        self.merge(sub, Matrix.Translation(p0) @ R)

    def path_tube(self, pts, r, m, n=8):
        for a, b in zip(pts[:-1], pts[1:]):
            self.tube(a, b, r, m, n=n, caps=False)

    def prism(self, outline, z0, z1, m, cap_top=True, cap_bot=False, mats=None, top_m=None):
        """Extrude a CCW (seen from above) plan polygon [(x, y)] from z0 to z1."""
        k = len(outline)
        for i in range(k):
            a, b = outline[i], outline[(i + 1) % k]
            mm = (mats[i] if mats else m)
            self.face([V((a[0], a[1], z0)), V((b[0], b[1], z0)), V((b[0], b[1], z1)), V((a[0], a[1], z1))], mm)
        if cap_top:
            self.face([V((x, y, z1)) for x, y in outline], top_m or m)
        if cap_bot:
            self.face([V((x, y, z0)) for x, y in outline[::-1]], m)

    def merge(self, other, M=None):
        b = len(self.verts)
        if M is None:
            self.verts.extend(other.verts)
        else:
            self.verts.extend([M @ p for p in other.verts])
        self.faces.extend([[i + b for i in f] for f in other.faces])
        self.fmat.extend(other.fmat)
        self.ftex.extend(other.ftex)
        self.uv.extend(other.uv)
        self.uv2.extend(other.uv2)

    def transformed(self, M):
        o = MB()
        o.merge(self, M)
        return o

    # ---- object ------------------------------------------------------------------------
    def to_obj(self, name, smooth_deg=30.0, merge_dist=1e-4, link=True):
        me = bpy.data.meshes.new(name)
        me.from_pydata([tuple(v) for v in self.verts], [], self.faces)
        names = []
        for mn in self.fmat:
            if mn not in names:
                names.append(mn)
        for mn in names:
            me.materials.append(ensure(mn))
        idx = {mn: i for i, mn in enumerate(names)}
        for i, p in enumerate(me.polygons):
            p.material_index = idx[self.fmat[i]]
        l1 = me.uv_layers.new(name="UVMap")
        l2 = me.uv_layers.new(name="UV2")
        for pi, poly in enumerate(me.polygons):
            tex = self.ftex[pi]
            for li in poly.loop_indices:
                vi = me.loops[li].vertex_index
                u, v = self.uv[vi]
                l1.data[li].uv = (u, v) if tex else (u, 1.0 - v)
                x, y = self.uv2[vi]
                l2.data[li].uv = (x, 1.0 - y)
        me.uv_layers.active_index = 0
        bm = bmesh.new()
        bm.from_mesh(me)
        if merge_dist:
            bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=merge_dist)
        bm.to_mesh(me)
        bm.free()
        me.validate()
        for p in me.polygons:
            p.use_smooth = True
        me.set_sharp_from_angle(angle=math.radians(smooth_deg))
        o = bpy.data.objects.new(name, me)
        if link:
            bpy.context.scene.collection.objects.link(o)
        return o


# --------------------------------------------------------------------------------------
# Facade helpers
# --------------------------------------------------------------------------------------
def plan_dir(p0, p1):
    d = V((p1[0] - p0[0], p1[1] - p0[1], 0))
    L = d.length
    d.normalize()
    n = V((d.y, -d.x, 0))      # outward normal (walls listed CCW seen from above)
    return d, n, L


def wall_pt(p0, d, n, s, z, off=0.0):
    return V((p0[0] + d.x * s + n.x * off, p0[1] + d.y * s + n.y * off, z))


def wall_rect(mb, p0, d, n, s0, s1, z0, z1, m, off=0.0, uv2=(0.0, 0.0), uvo=(0.0, 0.0)):
    """Flat rectangle in the wall plane (offset `off` along the outward normal). UV = (s, z) - uvo."""
    a = wall_pt(p0, d, n, s0, z0, off)
    b = wall_pt(p0, d, n, s1, z0, off)
    c = wall_pt(p0, d, n, s1, z1, off)
    e = wall_pt(p0, d, n, s0, z1, off)
    uv = [(s0 - uvo[0], z0 - uvo[1]), (s1 - uvo[0], z0 - uvo[1]), (s1 - uvo[0], z1 - uvo[1]), (s0 - uvo[0], z1 - uvo[1])]
    mb.face([a, b, c, e], m, uv=uv, uv2=uv2)


def wall_box(mb, p0, d, n, s0, s1, z0, z1, out0, out1, m, skip=(), mats=None):
    """Box attached to a wall: spans s0..s1 along it, z0..z1, from out0 to out1 along the normal.
    Sides: 'front' (outer face), 'back', 'left', 'right', 'top', 'bottom'."""
    mats = mats or {}
    P = lambda s, z, o: wall_pt(p0, d, n, s, z, o)
    faces = {
        "front": [P(s0, z0, out1), P(s1, z0, out1), P(s1, z1, out1), P(s0, z1, out1)],
        "back": [P(s1, z0, out0), P(s0, z0, out0), P(s0, z1, out0), P(s1, z1, out0)],
        "left": [P(s0, z0, out0), P(s0, z0, out1), P(s0, z1, out1), P(s0, z1, out0)],
        "right": [P(s1, z0, out1), P(s1, z0, out0), P(s1, z1, out0), P(s1, z1, out1)],
        "top": [P(s0, z1, out1), P(s1, z1, out1), P(s1, z1, out0), P(s0, z1, out0)],
        "bottom": [P(s0, z0, out0), P(s1, z0, out0), P(s1, z0, out1), P(s0, z0, out1)],
    }
    for k, q in faces.items():
        if k in skip:
            continue
        mb.face(q, mats.get(k, m))


class Grid:
    """Window grid of one wall: columns (bays) and rows (window storeys) in wall coords.

    cols: list of (s0, s1) window spans; rows: list of (z0, z1) window spans.
    cell: (bay_w, floor_h) written to UV2 of glass so the night shader lights each cell (room)
    separately. uvo: UV origin (s, z) of the grid; every pane lies inside one cell.
    """

    def __init__(self, cols, rows, cell, uvo):
        self.cols, self.rows, self.cell, self.uvo = cols, rows, cell, uvo


def even_grid(L, z_first, n_floors, floor_h, bay, win_w=None, sill=0.9, head=0.35, margin_s=0.0, win_h=None):
    """Regular grid of bays across a wall of length L (bays centred), floors from z_first."""
    n_b = max(1, int((L - 2 * margin_s) / bay + 1e-6))
    s_start = (L - n_b * bay) / 2
    ww = win_w if win_w is not None else bay * 0.62
    cols = [(s_start + k * bay + (bay - ww) / 2, s_start + k * bay + (bay + ww) / 2) for k in range(n_b)]
    rows = []
    for f in range(n_floors):
        zb = z_first + f * floor_h
        wh = win_h if win_h is not None else floor_h - sill - head
        rows.append((zb + sill, zb + sill + wh))
    return Grid(cols, rows, (bay, floor_h), (s_start, z_first))


def window_wall(mb, p0, p1, z0, z1, grid, m_wall="Facade", m_reveal=None, m_glass="WindowGlass",
                depth=0.18, frame=None, sill_m=None, sill_out=0.0, lod=0, skip_cells=None):
    """Wall from p0 to p1 (plan points, CCW around the footprint), z0..z1, with punched windows.

    lod 0: holes with reveals and a recessed glass pane per cell (optionally a thin frame
           and a projecting sill). lod 1: flat wall + one glass quad per window row, slightly
           proud of the wall (same UV/UV2 as lod 0 so the same rooms light up).
    """
    d, n, L = plan_dir(p0, p1)
    m_reveal = m_reveal or m_wall
    skip_cells = skip_cells or set()
    if lod >= 1:
        wall_rect(mb, p0, d, n, 0, L, z0, z1, m_wall)
        for r, (wz0, wz1) in enumerate(grid.rows):
            # contiguous runs of columns
            run = None
            cs = [c for i, c in enumerate(grid.cols) if (i, r) not in skip_cells]
            for c in cs + [None]:
                if c is not None and run is not None and c[0] - run[1] < grid.cell[0] * 0.55:
                    run = (run[0], c[1])
                    continue
                if run is not None:
                    wall_rect(mb, p0, d, n, run[0], run[1], wz0, wz1, m_glass, off=0.03, uv2=grid.cell, uvo=grid.uvo)
                run = c
        return
    # breakpoints
    ss = sorted(set([0.0, L] + [x for c in grid.cols for x in c]))
    zs = sorted(set([z0, z1] + [z for r in grid.rows for z in r]))
    col_of = {}
    for i, (a, b) in enumerate(grid.cols):
        col_of[(round(a, 5), round(b, 5))] = i
    row_of = {}
    for j, (a, b) in enumerate(grid.rows):
        row_of[(round(a, 5), round(b, 5))] = j
    for zi in range(len(zs) - 1):
        za, zb = zs[zi], zs[zi + 1]
        rj = row_of.get((round(za, 5), round(zb, 5)))
        if rj is None:
            wall_rect(mb, p0, d, n, 0, L, za, zb, m_wall)
            continue
        for si in range(len(ss) - 1):
            sa, sb = ss[si], ss[si + 1]
            ci = col_of.get((round(sa, 5), round(sb, 5)))
            if ci is None or (ci, rj) in skip_cells:
                wall_rect(mb, p0, d, n, sa, sb, za, zb, m_wall)
                continue
            # window hole: reveals + recessed glass
            P = lambda s, z, o: wall_pt(p0, d, n, s, z, o)
            mb.face([P(sa, za, 0), P(sa, za, -depth), P(sa, zb, -depth), P(sa, zb, 0)], m_reveal)     # left jamb
            mb.face([P(sb, za, -depth), P(sb, za, 0), P(sb, zb, 0), P(sb, zb, -depth)], m_reveal)     # right jamb
            mb.face([P(sa, zb, 0), P(sa, zb, -depth), P(sb, zb, -depth), P(sb, zb, 0)], m_reveal)     # head
            mb.face([P(sa, za, -depth), P(sa, za, 0), P(sb, za, 0), P(sb, za, -depth)], sill_m or m_reveal)  # sill
            wall_rect(mb, p0, d, n, sa, sb, za, zb, m_glass, off=-depth, uv2=grid.cell, uvo=grid.uvo)
            if frame:
                ft, fm = frame          # thickness, material: a centre mullion + transom look
                mid = (sa + sb) / 2
                if sb - sa > 1.2:
                    wall_box(mb, p0, d, n, mid - ft / 2, mid + ft / 2, za, zb, -depth, -depth + 0.04, fm, skip=("back",))
            if sill_out > 0:
                wall_box(mb, p0, d, n, sa - 0.05, sb + 0.05, za - 0.06, za, 0, sill_out, sill_m or m_reveal, skip=("back",))


def glass_wall(mb, p0, p1, z0, z1, cell, uvo=(0.0, 0.0), m="WindowGlass", off=0.0):
    """Curtain-wall face: one glass quad whose UV2 grid the shader subdivides into rooms."""
    d, n, L = plan_dir(p0, p1)
    wall_rect(mb, p0, d, n, 0, L, z0, z1, m, off=off, uv2=cell, uvo=uvo)


def sign_face(mb, corners, m="SignPanel"):
    """Sign panel quad with UV 0..1 and UV2 = (width, height) in metres. corners CCW from
    bottom-left as seen from the front."""
    a, b, c, e = [V(p) for p in corners]
    w = (b - a).length
    h = (e - a).length
    mb.face([a, b, c, e], m, uv=[(0, 0), (1, 0), (1, 1), (0, 1)], uv2=(w, h), tex=True)


# --------------------------------------------------------------------------------------
# Empties / anchors
# --------------------------------------------------------------------------------------
def anchor(name, loc, normal=(0, -1, 0), size=0.5, extras=None, parent=None):
    """Empty whose Godot +Z axis points along `normal` (Blender), +Y up (Godot)."""
    e = bpy.data.objects.new(name, None)
    e.empty_display_size = size
    n = V(normal).normalized()
    up = V((0, 0, 1))
    if abs(n.dot(up)) > 0.99:
        up = V((0, 1, 0))
    yl = -n
    xl = yl.cross(up).normalized()
    zl = xl.cross(yl).normalized()
    R = Matrix((xl, yl, zl)).transposed().to_4x4()
    e.matrix_world = Matrix.Translation(V(loc)) @ R
    for k, v in (extras or {}).items():
        e[k] = v
    bpy.context.scene.collection.objects.link(e)
    if parent is not None:
        e.parent = parent
    return e


def to_godot(p):
    return [round(p[0], 4), round(p[2], 4), round(-p[1], 4)]


def godot_dir(n):
    return [round(n[0], 4), round(n[2], 4), round(-n[1], 4)]


# --------------------------------------------------------------------------------------
# Export + manifest
# --------------------------------------------------------------------------------------
def tri_count(o):
    return kit.tri_count(o)


def export_glb(path, objs):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", export_yup=True, export_apply=True,
                              use_selection=True, export_normals=True, export_tangents=False,
                              export_texcoords=True, export_cameras=False, export_lights=False,
                              export_extras=True, export_vertex_color="NONE", export_materials="EXPORT",
                              export_image_format="NONE")


def describe(objs):
    """Manifest entry: nodes with kind, Godot-space transform, tris, materials, extras."""
    out = []
    for o in objs:
        M = o.matrix_world
        loc = M.to_translation()
        ent = {"name": o.name, "kind": "mesh" if o.type == "MESH" else "empty",
               "pos": to_godot(loc)}
        if o.type != "MESH" or o.parent is not None:
            ent["fwd"] = godot_dir(-(M.to_3x3() @ V((0, 1, 0))).normalized())   # Godot +Z
        if o.parent is not None:
            ent["parent"] = o.parent.name
        if o.type == "MESH":
            ent["tris"] = tri_count(o)
            ent["materials"] = [m.name for m in o.data.materials]
        ex = {k: (list(o[k]) if hasattr(o[k], "__len__") and not isinstance(o[k], str) else o[k])
              for k in o.keys() if not k.startswith("_")}
        if ex:
            ent["extras"] = ex
        out.append(ent)
    return out


def bounds(objs):
    lo, hi = V((1e9, 1e9, 1e9)), V((-1e9, -1e9, -1e9))
    for o in objs:
        if o.type != "MESH":
            continue
        for v in o.data.vertices:
            p = o.matrix_world @ v.co
            lo = V((min(lo.x, p.x), min(lo.y, p.y), min(lo.z, p.z)))
            hi = V((max(hi.x, p.x), max(hi.y, p.y), max(hi.z, p.z)))
    return lo, hi


def write_manifest(path, key, entries):
    data = {}
    if os.path.exists(path):
        try:
            with open(path) as f:
                data = json.load(f)
        except Exception:
            data = {}
    data.setdefault(key, {})
    data[key].update(entries)
    data[key] = dict(sorted(data[key].items()))
    with open(path, "w") as f:
        json.dump(data, f, indent=1, sort_keys=False)


# --------------------------------------------------------------------------------------
# Preview rendering (never part of the exported assets)
# --------------------------------------------------------------------------------------
def _nodes(m):
    nt = m.node_tree
    return nt, nt.nodes, nt.links, nt.nodes.get("Principled BSDF")


def _math(nodes, links, op, a, b=None, val_a=None, val_b=None):
    n = nodes.new("ShaderNodeMath")
    n.operation = op
    if a is not None:
        links.new(a, n.inputs[0])
    else:
        n.inputs[0].default_value = val_a
    if b is not None:
        links.new(b, n.inputs[1])
    elif val_b is not None:
        n.inputs[1].default_value = val_b
    return n.outputs[0]


def preview_window_glass(m, lit=0.5, strength=4.0):
    """Blender approximation of assets/world/shaders/window_glass.gdshader: per-cell rooms,
    lit in clusters along each storey, varied colour temperature and level."""
    nt, N, Lk, bsdf = _nodes(m)
    uv = N.new("ShaderNodeUVMap")
    uv.uv_map = "UVMap"
    g = N.new("ShaderNodeUVMap")
    g.uv_map = "UV2"
    su = N.new("ShaderNodeSeparateXYZ")
    sg = N.new("ShaderNodeSeparateXYZ")
    Lk.new(uv.outputs[0], su.inputs[0])
    Lk.new(g.outputs[0], sg.inputs[0])
    # stored pre-flipped for glTF (see MB.face): v_m = 1 - V, cell_h = 1 - UV2.y
    vm = _math(N, Lk, "SUBTRACT", None, su.outputs[1], val_a=1.0)
    gyr = _math(N, Lk, "SUBTRACT", None, sg.outputs[1], val_a=1.0)
    gx = _math(N, Lk, "MAXIMUM", sg.outputs[0], val_b=0.3)
    gy = _math(N, Lk, "MAXIMUM", gyr, val_b=0.3)
    qx = _math(N, Lk, "DIVIDE", su.outputs[0], gx)
    qy = _math(N, Lk, "DIVIDE", vm, gy)
    cx = _math(N, Lk, "FLOOR", qx)
    cy = _math(N, Lk, "FLOOR", qy)
    fx = _math(N, Lk, "FRACT", qx)
    fy = _math(N, Lk, "FRACT", qy)
    tc = N.new("ShaderNodeTexCoord")
    sn = N.new("ShaderNodeSeparateXYZ")
    Lk.new(tc.outputs["Normal"], sn.inputs[0])
    k1 = _math(N, Lk, "MULTIPLY", sn.outputs[0], val_b=7.0)
    k2 = _math(N, Lk, "MULTIPLY", sn.outputs[1], val_b=13.0)
    key = _math(N, Lk, "ROUND", _math(N, Lk, "ADD", k1, k2))
    oi = N.new("ShaderNodeObjectInfo")
    seed = _math(N, Lk, "MULTIPLY", oi.outputs["Random"], val_b=100.0)

    def noise(vx, vy, vz):
        cmb = N.new("ShaderNodeCombineXYZ")
        Lk.new(vx, cmb.inputs[0])
        Lk.new(vy, cmb.inputs[1])
        Lk.new(vz, cmb.inputs[2])
        wn = N.new("ShaderNodeTexWhiteNoise")
        wn.noise_dimensions = "4D"
        Lk.new(cmb.outputs[0], wn.inputs["Vector"])
        Lk.new(seed, wn.inputs["W"])
        return wn

    wn = noise(cx, cy, key)
    h = wn.outputs["Value"]
    grp = noise(_math(N, Lk, "FLOOR", _math(N, Lk, "DIVIDE", cx, val_b=3.0)), cy, _math(N, Lk, "ADD", key, val_b=0.5))
    sc = N.new("ShaderNodeSeparateColor")
    Lk.new(wn.outputs["Color"], sc.inputs[0])
    on_grp = _math(N, Lk, "LESS_THAN", grp.outputs["Value"], val_b=lit)
    on_a = _math(N, Lk, "MULTIPLY", on_grp, _math(N, Lk, "LESS_THAN", h, val_b=0.85))
    on_b = _math(N, Lk, "LESS_THAN", h, val_b=0.1)
    lit_m = _math(N, Lk, "MAXIMUM", on_a, on_b)
    # frame: distance to the cell edge in metres (mullions on curtain walls)
    ex = _math(N, Lk, "MULTIPLY", _math(N, Lk, "MINIMUM", fx, _math(N, Lk, "SUBTRACT", None, fx, val_a=1.0)), gx)
    ey = _math(N, Lk, "MULTIPLY", _math(N, Lk, "MINIMUM", fy, _math(N, Lk, "SUBTRACT", None, fy, val_a=1.0)), gy)
    inside = _math(N, Lk, "MULTIPLY", _math(N, Lk, "GREATER_THAN", ex, val_b=0.05), _math(N, Lk, "GREATER_THAN", ey, val_b=0.06))
    ramp = N.new("ShaderNodeValToRGB")
    cr = ramp.color_ramp
    cr.interpolation = "CONSTANT"
    cr.elements[0].color = (1.0, 0.86, 0.66, 1)          # neutral office white
    cr.elements[1].position = 0.55
    cr.elements[1].color = (1.0, 0.6, 0.28, 1)           # warm
    e = cr.elements.new(0.8)
    e.color = (0.62, 0.8, 1.0, 1)                        # cool LED
    e = cr.elements.new(0.96)
    e.color = (1.0, 0.45, 0.75, 1)                       # pink
    Lk.new(sc.outputs[0], ramp.inputs[0])
    grad = _math(N, Lk, "ADD", _math(N, Lk, "MULTIPLY", fy, val_b=0.6), None, val_b=0.4)
    level = _math(N, Lk, "ADD", _math(N, Lk, "MULTIPLY", sc.outputs[1], val_b=1.1), None, val_b=0.2)
    s = _math(N, Lk, "MULTIPLY", _math(N, Lk, "MULTIPLY", _math(N, Lk, "MULTIPLY", lit_m, inside), grad), level)
    sv = N.new("ShaderNodeValue")
    sv.name = "WinStrength"
    sv.outputs[0].default_value = strength
    s = _math(N, Lk, "MULTIPLY", s, sv.outputs[0])
    Lk.new(ramp.outputs[0], bsdf.inputs["Emission Color"])
    Lk.new(s, bsdf.inputs["Emission Strength"])


def set_night(night):
    """Toggle preview emission (windows, signs, lamps) between night and day renders."""
    for nm, st in (("WindowGlass", 1.9), ("ShopGlass", 4.0)):
        m = kit.MATS.get(nm)
        if m and "WinStrength" in m.node_tree.nodes:
            m.node_tree.nodes["WinStrength"].outputs[0].default_value = st if night else 0.0
    for nm, es in (("SignPanel", 2.2), ("Emissive", 6.0), ("LightRed", 8.0)):
        mm = kit.MATS.get(nm)
        if mm:
            mm.node_tree.nodes.get("Principled BSDF").inputs["Emission Strength"].default_value = es if night else 0.05


def preview_sign(m, strength=2.2):
    nt, N, Lk, bsdf = _nodes(m)
    oi = N.new("ShaderNodeObjectInfo")
    g = N.new("ShaderNodeUVMap")
    g.uv_map = "UV2"
    tc = N.new("ShaderNodeTexCoord")
    # hue from object-space position of the panel (stable per panel)
    wn = N.new("ShaderNodeTexWhiteNoise")
    wn.noise_dimensions = "3D"
    vm = N.new("ShaderNodeVectorMath")
    vm.operation = "SNAP"
    vm.inputs[1].default_value = (40.0, 40.0, 3.0)
    Lk.new(tc.outputs["Object"], vm.inputs[0])
    Lk.new(vm.outputs[0], wn.inputs["Vector"])
    ramp = N.new("ShaderNodeValToRGB")
    cr = ramp.color_ramp
    cr.interpolation = "CONSTANT"
    cols = [(1.0, 0.02, 0.35), (0.0, 0.7, 1.0), (1.0, 0.45, 0.02), (0.45, 0.1, 1.0), (0.9, 0.95, 1.0)]
    cr.elements[0].color = (*cols[0], 1)
    cr.elements[1].position = 0.2
    cr.elements[1].color = (*cols[1], 1)
    for i, c in enumerate(cols[2:]):
        e = cr.elements.new(0.4 + 0.2 * i)
        e.color = (*c, 1)
    Lk.new(wn.outputs["Value"], ramp.inputs[0])
    Lk.new(ramp.outputs[0], bsdf.inputs["Emission Color"])
    bsdf.inputs["Emission Strength"].default_value = strength


def preview_materials(night=True):
    if "WindowGlass" in kit.MATS:
        preview_window_glass(kit.MATS["WindowGlass"], strength=1.9 if night else 0.0)
    if "ShopGlass" in kit.MATS:
        preview_window_glass(kit.MATS["ShopGlass"], lit=0.92, strength=4.0 if night else 0.0)
    for nm, pal in (("Facade", [(0.62, 0.6, 0.56), (0.5, 0.45, 0.4), (0.7, 0.68, 0.64), (0.36, 0.34, 0.33), (0.55, 0.52, 0.45),
                                (0.42, 0.44, 0.47)]),
                    ("FacadeAlt", [(0.25, 0.24, 0.23), (0.35, 0.3, 0.27), (0.18, 0.19, 0.21)])):
        m = kit.MATS.get(nm)
        if m:
            nt, N, Lk, bsdf = _nodes(m)
            oi = N.new("ShaderNodeObjectInfo")
            ramp = N.new("ShaderNodeValToRGB")
            ramp.color_ramp.interpolation = "CONSTANT"
            ramp.color_ramp.elements[0].color = (*pal[0], 1)
            ramp.color_ramp.elements[1].position = 1.0 / len(pal)
            ramp.color_ramp.elements[1].color = (*pal[1], 1)
            for i, c in enumerate(pal[2:]):
                e = ramp.color_ramp.elements.new((i + 2) / len(pal))
                e.color = (*c, 1)
            Lk.new(oi.outputs["Random"], ramp.inputs[0])
            Lk.new(ramp.outputs[0], bsdf.inputs["Base Color"])
    if "SignPanel" in kit.MATS and night:
        preview_sign(kit.MATS["SignPanel"])
    if not night:
        for nm in ("SignPanel", "Emissive", "LightRed", "LampRed", "LampYellow", "LampGreen"):
            m = kit.MATS.get(nm)
            if m:
                m.node_tree.nodes.get("Principled BSDF").inputs["Emission Strength"].default_value = 0.3
    # shutter ribs / concrete grain help read scale
    for nm, scale, amt in (("Shutter", 9.0, 0.6), ("Concrete", 3.0, 0.15), ("Facade", 2.0, 0.08), ("Roof", 1.0, 0.2)):
        m = kit.MATS.get(nm)
        if not m:
            continue
        nt, N, Lk, bsdf = _nodes(m)
        if nm == "Shutter":
            tx = N.new("ShaderNodeTexWave")
            tx.wave_type = "BANDS"
            tx.bands_direction = "Z"
            tx.inputs["Scale"].default_value = scale
            tc = N.new("ShaderNodeTexCoord")
            Lk.new(tc.outputs["Object"], tx.inputs["Vector"])
        else:
            tx = N.new("ShaderNodeTexNoise")
            tx.inputs["Scale"].default_value = scale
        bp = N.new("ShaderNodeBump")
        bp.inputs["Strength"].default_value = amt
        Lk.new(tx.outputs[1] if nm != "Shutter" else tx.outputs[1], bp.inputs["Height"])
        Lk.new(bp.outputs[0], bsdf.inputs["Normal"])


def setup_render(night=True, res=(1600, 1000), samples=48, ground=True, ground_size=400.0):
    scn = bpy.context.scene
    scn.render.engine = "BLENDER_EEVEE"
    scn.render.resolution_x, scn.render.resolution_y = res
    try:
        scn.eevee.taa_render_samples = samples
        scn.eevee.use_raytracing = True
        scn.eevee.use_shadows = True
    except Exception:
        pass
    try:
        scn.view_settings.view_transform = "AgX"
        scn.view_settings.look = "AgX - Medium High Contrast" if night else "AgX - Base Contrast"
    except Exception:
        pass
    world = bpy.data.worlds.new("w")
    scn.world = world
    nt = world.node_tree
    bg = nt.nodes.get("Background")
    tc = nt.nodes.new("ShaderNodeTexCoord")
    sep = nt.nodes.new("ShaderNodeSeparateXYZ")
    ramp = nt.nodes.new("ShaderNodeValToRGB")
    cr = ramp.color_ramp
    if night:
        cr.elements[0].position = 0.0
        cr.elements[0].color = (0.004, 0.004, 0.008, 1)
        cr.elements[1].position = 0.5
        cr.elements[1].color = (0.05, 0.03, 0.07, 1)
        e = cr.elements.new(0.62)
        e.color = (0.012, 0.016, 0.035, 1)
        e = cr.elements.new(1.0)
        e.color = (0.003, 0.004, 0.012, 1)
    else:
        cr.elements[0].position = 0.0
        cr.elements[0].color = (0.05, 0.05, 0.055, 1)
        cr.elements[1].position = 0.5
        cr.elements[1].color = (0.75, 0.62, 0.55, 1)
        e = cr.elements.new(0.7)
        e.color = (0.35, 0.45, 0.62, 1)
        e = cr.elements.new(1.0)
        e.color = (0.18, 0.26, 0.45, 1)
    mp = nt.nodes.new("ShaderNodeMapRange")
    mp.inputs["From Min"].default_value = -1.0
    mp.inputs["From Max"].default_value = 1.0
    nt.links.new(tc.outputs["Generated"], sep.inputs[0])
    nt.links.new(sep.outputs["Z"], mp.inputs["Value"])
    nt.links.new(mp.outputs["Result"], ramp.inputs["Fac"])
    nt.links.new(ramp.outputs["Color"], bg.inputs["Color"])
    bg.inputs[1].default_value = 1.0
    if night:
        add_sun((0.9, 0.2, 2.6), 0.04, (0.55, 0.62, 1.0))       # faint moon/sky fill
    else:
        add_sun((0.95, 0.3, 0.7), 3.2, (1.0, 0.86, 0.7))
    if ground:
        gm = kit.mat("_Ground", "#16171a", 0.32 if night else 0.75)
        me = bpy.data.meshes.new("_ground")
        s = ground_size
        me.from_pydata([(-s, -s, 0), (s, -s, 0), (s, s, 0), (-s, s, 0)], [], [[0, 1, 2, 3]])
        me.materials.append(gm)
        g = bpy.data.objects.new("_ground", me)
        scn.collection.objects.link(g)
    cam = bpy.data.objects.new("_cam", bpy.data.cameras.new("_cam"))
    cam.data.clip_end = 5000
    scn.collection.objects.link(cam)
    scn.camera = cam
    return cam


def add_sun(rot, energy, col=(1, 1, 1)):
    L = bpy.data.lights.new("_sun", "SUN")
    L.energy = energy
    L.color = col
    L.angle = math.radians(2.0)
    o = bpy.data.objects.new("_sun", L)
    o.rotation_euler = rot
    bpy.context.scene.collection.objects.link(o)
    return o


def add_point(loc, energy, col=(1.0, 0.8, 0.6), radius=0.3, kind="POINT"):
    L = bpy.data.lights.new("_pt", kind)
    L.energy = energy
    L.color = col
    try:
        L.shadow_soft_size = radius
    except Exception:
        pass
    o = bpy.data.objects.new("_pt", L)
    o.location = loc
    bpy.context.scene.collection.objects.link(o)
    return o


def add_area(loc, target, size, energy, col=(1, 1, 1)):
    L = bpy.data.lights.new("_area", "AREA")
    L.size = size
    L.energy = energy
    L.color = col
    o = bpy.data.objects.new("_area", L)
    o.location = loc
    o.rotation_euler = (V(target) - V(loc)).to_track_quat("-Z", "Y").to_euler()
    bpy.context.scene.collection.objects.link(o)
    return o


def aim(cam, loc, target, lens=35.0):
    cam.location = loc
    cam.rotation_euler = (V(target) - V(loc)).to_track_quat("-Z", "Y").to_euler()
    cam.data.lens = lens


def render(path, cam=None):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    bpy.context.scene.render.filepath = path
    bpy.ops.render.render(write_still=True)
    print("[render] " + path)


def instance(o, loc=(0, 0, 0), rot_z=0.0, name=None):
    """Linked duplicate (with children) for preview layouts."""
    c = bpy.data.objects.new(name or (o.name + "_i"), o.data)
    c.matrix_world = Matrix.Translation(V(loc)) @ Matrix.Rotation(rot_z, 4, "Z") @ o.matrix_world
    bpy.context.scene.collection.objects.link(c)
    out = [c]
    for ch in o.children:
        for k in instance(ch, (0, 0, 0), 0.0):
            k.parent = c
            k.matrix_parent_inverse = Matrix.Identity(4)
            k.matrix_local = ch.matrix_local
            out.append(k)
    return out
