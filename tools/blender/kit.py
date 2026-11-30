"""Shared helpers for the Neon Run procedural car builders (Blender 5.x, run headless).

Conventions: Blender space, Z up, metres, car front faces -Y, left side is +X.
Everything here is plain bpy/bmesh; no add-ons required.
"""

import bisect
import math
import os

import bmesh
import bpy
from mathutils import Matrix, Vector

MATS = {}


# --------------------------------------------------------------------------------------
# Scene / materials
# --------------------------------------------------------------------------------------
def reset_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    MATS.clear()


def srgb(h):
    h = h.lstrip("#")
    c = [int(h[i:i + 2], 16) / 255.0 for i in (0, 2, 4)]
    return [x / 12.92 if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4 for x in c]


def mat(name, hexcol, rough=0.5, metal=0.0, alpha=1.0, coat=0.0, emit=None, emit_strength=0.0, spec=0.5):
    m = bpy.data.materials.get(name) or bpy.data.materials.new(name)
    nt = m.node_tree
    bsdf = nt.nodes.get("Principled BSDF")
    col = srgb(hexcol)
    bsdf.inputs["Base Color"].default_value = (*col, 1.0)
    bsdf.inputs["Roughness"].default_value = rough
    bsdf.inputs["Metallic"].default_value = metal
    bsdf.inputs["Specular IOR Level"].default_value = spec
    if coat > 0:
        bsdf.inputs["Coat Weight"].default_value = coat
        bsdf.inputs["Coat Roughness"].default_value = 0.03
    if emit:
        bsdf.inputs["Emission Color"].default_value = (*srgb(emit), 1.0)
        bsdf.inputs["Emission Strength"].default_value = emit_strength
    if alpha < 1.0:
        bsdf.inputs["Alpha"].default_value = alpha
        m.surface_render_method = "BLENDED"
        try:
            m.blend_method = "BLEND"
        except Exception:
            pass
    m.diffuse_color = (*col, alpha)
    m.use_backface_culling = alpha >= 1.0
    MATS[name] = m
    return m


def car_materials(paint_hex="#1d4fb8"):
    mat("Paint", paint_hex, 0.32, 0.45, coat=1.0)
    mat("Trim", "#0d0e10", 0.55, 0.0, spec=0.35)
    mat("Glass", "#0a0e12", 0.04, 0.0, alpha=0.82, spec=0.9)
    mat("Headlight", "#f4f8ff", 0.02, 0.0, alpha=0.1, spec=1.0)
    mat("Taillight", "#8c000a", 0.05, 0.0, alpha=0.82, emit="#ff1020", emit_strength=0.2, spec=0.9)
    mat("Chrome", "#f2f3f5", 0.07, 1.0)
    mat("Interior", "#141416", 0.9, 0.0, spec=0.2)
    mat("Tire", "#151515", 0.86, 0.0, spec=0.3)
    mat("Rim", "#c9ccd1", 0.22, 1.0)
    mat("Caliper", "#c4161c", 0.35, 0.0, coat=0.6)


# --------------------------------------------------------------------------------------
# 1D curves
# --------------------------------------------------------------------------------------
class Curve:
    """Monotone cubic (PCHIP) interpolation through (x, y) knots, clamped outside."""

    def __init__(self, pts):
        pts = sorted(pts)
        self.x = [p[0] for p in pts]
        self.y = [p[1] for p in pts]
        n = len(pts)
        h = [self.x[i + 1] - self.x[i] for i in range(n - 1)]
        d = [(self.y[i + 1] - self.y[i]) / h[i] for i in range(n - 1)]
        m = [0.0] * n
        if n == 2:
            m = [d[0], d[0]]
        else:
            m[0], m[-1] = d[0], d[-1]
            for i in range(1, n - 1):
                if d[i - 1] * d[i] <= 0:
                    m[i] = 0.0
                else:
                    w1 = 2 * h[i] + h[i - 1]
                    w2 = h[i] + 2 * h[i - 1]
                    m[i] = (w1 + w2) / (w1 / d[i - 1] + w2 / d[i])
        self.m, self.h = m, h

    def __call__(self, t):
        x = self.x
        if t <= x[0]:
            return self.y[0]
        if t >= x[-1]:
            return self.y[-1]
        i = bisect.bisect_right(x, t) - 1
        h = self.h[i]
        s = (t - x[i]) / h
        h00 = 2 * s ** 3 - 3 * s ** 2 + 1
        h10 = s ** 3 - 2 * s ** 2 + s
        h01 = -2 * s ** 3 + 3 * s ** 2
        h11 = s ** 3 - s ** 2
        return h00 * self.y[i] + h10 * h * self.m[i] + h01 * self.y[i + 1] + h11 * h * self.m[i + 1]


def smoothstep(a, b, t):
    if b == a:
        return 0.0 if t < a else 1.0
    s = max(0.0, min(1.0, (t - a) / (b - a)))
    return s * s * (3 - 2 * s)


def lerp(a, b, t):
    return a + (b - a) * t


# --------------------------------------------------------------------------------------
# Face accumulator: welded vertices + per-face material/part tags.
# Parts are split into separate objects AFTER normals are computed on the whole surface,
# so panels that meet (body/hood/bumper) shade seamlessly.
# --------------------------------------------------------------------------------------
class Acc:
    def __init__(self, weld=1e-5):
        self.verts = []
        self.faces = []
        self.fmat = []
        self.fpart = []
        self.keys = {}
        self.fkeys = set()
        self.q = 1.0 / weld

    def v(self, co):
        k = (round(co[0] * self.q), round(co[1] * self.q), round(co[2] * self.q))
        i = self.keys.get(k)
        if i is None:
            i = len(self.verts)
            self.verts.append((co[0], co[1], co[2]))
            self.keys[k] = i
        return i

    def face(self, cos, m, part):
        idx = [self.v(c) for c in cos]
        # drop degenerate corners
        out = []
        for i in idx:
            if not out or out[-1] != i:
                out.append(i)
        if len(out) > 2 and out[0] == out[-1]:
            out.pop()
        if len(set(out)) < 3:
            return
        key = frozenset(out)
        if key in self.fkeys:
            return
        self.fkeys.add(key)
        self.faces.append(out)
        self.fmat.append(m)
        self.fpart.append(part)

    def grid(self, G, tag, mirror=True, flip=False):
        """G[c][r] -> Vector. tag(c, r) -> (mat, part) or None for no face.
        Faces wind so the normal points 'out' when columns run front->rear on the +X side
        and rows run bottom->top (flip=True reverses)."""
        nc, nr = len(G), len(G[0])
        for c in range(nc - 1):
            for r in range(nr - 1):
                t = tag(c, r)
                if not t:
                    continue
                q = [G[c][r], G[c][r + 1], G[c + 1][r + 1], G[c + 1][r]]
                if flip:
                    q = q[::-1]
                self.face(q, t[0], t[1])
                if mirror:
                    qm = [Vector((-p.x, p.y, p.z)) for p in q[::-1]]
                    self.face(qm, t[0], t[1])

    def quad(self, q, m, part, mirror=True):
        self.face(q, m, part)
        if mirror:
            self.face([Vector((-p[0], p[1], p[2])) for p in q[::-1]], m, part)

    def build(self, parts_filter=None, sharp_deg=40.0, name_map=None):
        """Create one object per part. Returns {part: obj}."""
        me = bpy.data.meshes.new("_acc_full")
        me.from_pydata(self.verts, [], self.faces)
        me.validate(clean_customdata=False)
        for p in me.polygons:
            p.use_smooth = True
        me.set_sharp_from_angle(angle=math.radians(sharp_deg))
        cn = [tuple(c.vector) for c in me.corner_normals]
        loop_start = [p.loop_start for p in me.polygons]
        # validate() may drop faces; rebuild the face list from the mesh itself
        faces = [list(p.vertices) for p in me.polygons]
        if len(faces) != len(self.faces):
            raise RuntimeError("mesh validate dropped faces (%d -> %d)" % (len(self.faces), len(faces)))
        out = {}
        parts = sorted(set(self.fpart))
        for part in parts:
            if parts_filter and part not in parts_filter:
                continue
            fids = [i for i, p in enumerate(self.fpart) if p == part]
            remap = {}
            verts, pf, loops, mats = [], [], [], []
            mat_names = []
            for fi in fids:
                f = faces[fi]
                lf = []
                for k, vi in enumerate(f):
                    if vi not in remap:
                        remap[vi] = len(verts)
                        verts.append(self.verts[vi])
                    lf.append(remap[vi])
                    loops.append(cn[loop_start[fi] + k])
                pf.append(lf)
                mn = self.fmat[fi]
                if mn not in mat_names:
                    mat_names.append(mn)
                mats.append(mat_names.index(mn))
            nm = (name_map or {}).get(part, part)
            pm = bpy.data.meshes.new(nm)
            pm.from_pydata(verts, [], pf)
            for mn in mat_names:
                pm.materials.append(MATS[mn])
            for i, p in enumerate(pm.polygons):
                p.material_index = mats[i]
                p.use_smooth = True
            pm.normals_split_custom_set(loops)
            o = bpy.data.objects.new(nm, pm)
            bpy.context.scene.collection.objects.link(o)
            out[part] = o
        bpy.data.meshes.remove(me)
        return out


# --------------------------------------------------------------------------------------
# Hard-surface primitives (objects at identity, transform baked into the mesh)
# --------------------------------------------------------------------------------------
def link(o):
    bpy.context.scene.collection.objects.link(o)
    return o


def obj_from_bm(name, bm, mats):
    me = bpy.data.meshes.new(name)
    bm.normal_update()
    bm.to_mesh(me)
    bm.free()
    for mn in mats:
        me.materials.append(MATS[mn])
    return link(bpy.data.objects.new(name, me))


def apply_mods(o):
    dg = bpy.context.evaluated_depsgraph_get()
    me = bpy.data.meshes.new_from_object(o.evaluated_get(dg))
    o.modifiers.clear()
    old = o.data
    o.data = me
    bpy.data.meshes.remove(old)


def bevel(o, width, segs=2, angle=35.0, clamp=True, harden=False):
    if width <= 0:
        return o
    m = o.modifiers.new("bev", "BEVEL")
    m.width = width
    m.segments = segs
    m.limit_method = "ANGLE"
    m.angle_limit = math.radians(angle)
    m.use_clamp_overlap = clamp
    m.harden_normals = harden
    apply_mods(o)
    return o


def subsurf(o, levels=1):
    m = o.modifiers.new("sub", "SUBSURF")
    m.levels = levels
    m.render_levels = levels
    apply_mods(o)
    return o


def xform(o, loc=(0, 0, 0), rot=(0, 0, 0), scale=(1, 1, 1)):
    M = Matrix.LocRotScale(Vector(loc), Matrix.Rotation(rot[2], 3, "Z") @ Matrix.Rotation(rot[1], 3, "Y")
                           @ Matrix.Rotation(rot[0], 3, "X"), Vector(scale))
    o.data.transform(M)
    return o


def box(name, size, loc, m, bev=0.0, segs=2, rot=(0, 0, 0), angle=35.0):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    for v in bm.verts:
        v.co = Vector((v.co.x * size[0], v.co.y * size[1], v.co.z * size[2]))
    o = obj_from_bm(name, bm, [m])
    bevel(o, bev, segs, angle)
    return xform(o, loc, rot)


def cyl(name, r, depth, loc, m, axis="Z", verts=20, bev=0.0, segs=2, r2=None, rot=None):
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, cap_tris=False, segments=verts, radius1=r,
                          radius2=r if r2 is None else r2, depth=depth)
    o = obj_from_bm(name, bm, [m])
    bevel(o, bev, segs)
    if rot is None:
        rot = {"Z": (0, 0, 0), "X": (0, math.pi / 2, 0), "Y": (math.pi / 2, 0, 0)}[axis]
    return xform(o, loc, rot)


def sphere(name, r, loc, m, scale=(1, 1, 1), segs=16, rings=8, rot=(0, 0, 0)):
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=segs, v_segments=rings, radius=r)
    o = obj_from_bm(name, bm, [m])
    o.data.transform(Matrix.Diagonal((*scale, 1.0)))
    return xform(o, loc, rot)


def revolve(name, prof_xr, mats, steps=40, prof_mats=None, closed=True, a0=0.0, a1=2 * math.pi):
    """Revolve an (x, r) profile around the X axis (ring at angle a: (x, r sin a, r cos a))."""
    bm = bmesh.new()
    n = len(prof_xr)
    rings = []
    full = abs((a1 - a0) - 2 * math.pi) < 1e-6
    count = steps if full else steps + 1
    for s in range(count):
        a = a0 + (a1 - a0) * s / steps
        ca, sa = math.cos(a), math.sin(a)
        rings.append([bm.verts.new((x, r * sa, r * ca)) for x, r in prof_xr])
    for s in range(steps):
        r0, r1 = rings[s], rings[(s + 1) % count]
        for i in range(n if closed else n - 1):
            j = (i + 1) % n
            try:
                f = bm.faces.new((r0[i], r0[j], r1[j], r1[i]))
            except ValueError:
                continue
            if prof_mats:
                f.material_index = prof_mats[i]
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-6)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return obj_from_bm(name, bm, mats)


def loft(name, sections, mats, closed_sections=True, cap=True, face_mat=None, smooth=True):
    """Loft a list of sections (each a list of 3D points, same count). face_mat(si, pi) -> mat index."""
    bm = bmesh.new()
    rows = [[bm.verts.new(p) for p in sec] for sec in sections]
    n = len(sections[0])
    for s in range(len(rows) - 1):
        for i in range(n if closed_sections else n - 1):
            j = (i + 1) % n
            f = bm.faces.new((rows[s][i], rows[s][j], rows[s + 1][j], rows[s + 1][i]))
            if face_mat:
                f.material_index = face_mat(s, i)
    if cap and closed_sections:
        for k, rr in ((0, rows[0]), (len(rows) - 1, rows[-1])):
            f = bm.faces.new(rr)
            if face_mat:
                f.material_index = face_mat(-1 if k == 0 else len(rows) - 1, -1)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    for f in bm.faces:
        f.smooth = smooth
    return obj_from_bm(name, bm, mats)


def prism(name, outline_uv, depth, origin, u_axis, v_axis, n_axis, m, bev=0.0, segs=2, angle=35.0):
    """Extrude a 2D outline (u, v) along n_axis by depth, placed at origin."""
    bm = bmesh.new()
    O, U, V, N = Vector(origin), Vector(u_axis), Vector(v_axis), Vector(n_axis)
    A = [bm.verts.new(O + U * a + V * b) for a, b in outline_uv]
    B = [bm.verts.new(O + U * a + V * b + N * depth) for a, b in outline_uv]
    k = len(A)
    bm.faces.new(A)
    bm.faces.new(list(reversed(B)))
    for i in range(k):
        j = (i + 1) % k
        bm.faces.new((A[i], A[j], B[j], B[i]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    o = obj_from_bm(name, bm, [m])
    return bevel(o, bev, segs, angle)


def fillet_path(pts, radius, closed=False, steps=5):
    pts = [Vector(p) for p in pts]
    out = []
    n = len(pts)
    for i in range(n):
        if not closed and (i == 0 or i == n - 1):
            out.append(pts[i])
            continue
        p0, p1, p2 = pts[i - 1], pts[i], pts[(i + 1) % n]
        d0, d2 = (p0 - p1), (p2 - p1)
        r = min(radius, d0.length * 0.45, d2.length * 0.45)
        a = p1 + d0.normalized() * r
        b = p1 + d2.normalized() * r
        for k in range(steps + 1):
            t = k / steps
            out.append((1 - t) ** 2 * a + 2 * (1 - t) * t * p1 + t * t * b)
    return out


def tube(name, pts, r, m, closed=False, fillet=0.0, res=2, caps=True):
    path = fillet_path(pts, fillet, closed) if fillet > 0 else [Vector(p) for p in pts]
    cu = bpy.data.curves.new(name, "CURVE")
    cu.dimensions = "3D"
    cu.bevel_depth = r
    cu.bevel_resolution = res
    cu.use_fill_caps = caps
    sp = cu.splines.new("POLY")
    sp.points.add(len(path) - 1)
    for p, q in zip(sp.points, path):
        p.co = (q.x, q.y, q.z, 1.0)
    sp.use_cyclic_u = closed
    co = bpy.data.objects.new(name + "_c", cu)
    bpy.context.scene.collection.objects.link(co)
    dg = bpy.context.evaluated_depsgraph_get()
    me = bpy.data.meshes.new_from_object(co.evaluated_get(dg))
    bpy.data.objects.remove(co)
    bpy.data.curves.remove(cu)
    me.materials.clear()
    me.materials.append(MATS[m])
    return link(bpy.data.objects.new(name, me))


def beam(name, p0, p1, w, d, m, bev=0.0, segs=2, up=(0, 0, 1)):
    p0, p1 = Vector(p0), Vector(p1)
    z = (p1 - p0)
    L = z.length
    z.normalize()
    x = Vector(up).cross(z)
    if x.length < 1e-4:
        x = Vector((1, 0, 0)).cross(z)
    x.normalize()
    y = z.cross(x)
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    for v in bm.verts:
        v.co = Vector((v.co.x * w, v.co.y * d, v.co.z * L))
    o = obj_from_bm(name, bm, [m])
    bevel(o, bev, segs)
    R = Matrix((x, y, z)).transposed().to_4x4()
    o.data.transform(Matrix.Translation((p0 + p1) / 2) @ R)
    return o


def rrect(w, h, r, steps=4):
    pts = []
    r = min(r, w / 2 - 1e-4, h / 2 - 1e-4)
    for cx, cy, a0 in ((w / 2 - r, h / 2 - r, 0), (-w / 2 + r, h / 2 - r, 90),
                       (-w / 2 + r, -h / 2 + r, 180), (w / 2 - r, -h / 2 + r, 270)):
        for k in range(steps + 1):
            a = math.radians(a0 + 90 * k / steps)
            pts.append((cx + r * math.cos(a), cy + r * math.sin(a)))
    return pts


def mirror_copy(o, name=None):
    """Return a new object that is `o` mirrored across X=0 (normals fixed)."""
    me = o.data.copy()
    me.transform(Matrix.Diagonal((-1, 1, 1, 1)))
    me.flip_normals()
    n = bpy.data.objects.new(name or (o.name + "_m"), me)
    return link(n)


def join(objs, name):
    objs = [o for o in objs if o is not None]
    if not objs:
        return None
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    if len(objs) > 1:
        bpy.ops.object.join()
    o = bpy.context.view_layer.objects.active
    o.name = name
    o.data.name = name
    return o


def harden(o, sharp_deg=35.0, weighted=True):
    """Smooth shading with sharp edges by angle (+ weighted normals) for hard-surface parts."""
    me = o.data
    for p in me.polygons:
        p.use_smooth = True
    me.set_sharp_from_angle(angle=math.radians(sharp_deg))
    if weighted:
        wn = o.modifiers.new("wn", "WEIGHTED_NORMAL")
        wn.keep_sharp = True
        wn.weight = 50
        apply_mods(o)
    return o


def empty(name, loc, size=0.1):
    e = bpy.data.objects.new(name, None)
    e.empty_display_size = size
    e.location = loc
    bpy.context.scene.collection.objects.link(e)
    return e


def tri_count(o):
    if o.type != "MESH":
        return 0
    return sum(len(p.vertices) - 2 for p in o.data.polygons)


def export_glb(path, objs):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", export_yup=True, export_apply=True,
                              use_selection=True, export_normals=True, export_tangents=False,
                              export_cameras=False, export_lights=False, export_extras=False)
