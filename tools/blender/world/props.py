"""Neon Run street furniture & road props (Blender 5.x, headless only).

    blender -b --python tools/blender/world/props.py                          # all props
    blender -b --python tools/blender/world/props.py -- --only cone,bollard   # some
    blender -b --python tools/blender/world/props.py -- --render <dir>        # + preview stills
    blender -b --python tools/blender/world/props.py -- --render <dir> --no-export

Exports assets/world/props/<id>.glb (one prop per file) + assets/world/props/props_manifest.json.
Contract: docs/world-assets.md ("Props"). Authoring frame as wkit.py: Z up, metres, FRONT = -Y
(Godot +Z), origin on the ground at the base centre. For road-edge props the front faces the
road. All designs original: no text, brands or people.

Library use: `import props; props.build_all(only=None, render_dir=None)` (it resets the Blender
scene per prop).
"""

import math
import os
import random
import sys

import bmesh
import bpy
from mathutils import Matrix, Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import wkit as W  # noqa: E402
from wkit import MB, V  # noqa: E402

kit = W.kit
OUT = os.path.join(W.ROOT, "assets", "world", "props")
MANIFEST = os.path.join(OUT, "props_manifest.json")
TAU = 2 * math.pi
X, Y, Z = V((1, 0, 0)), V((0, 1, 0)), V((0, 0, 1))


# --------------------------------------------------------------------------------------
# Geometry helpers (local; wkit stays untouched)
# --------------------------------------------------------------------------------------
def extrude_poly(mb, pts, O, U, Vv, N, depth, m, caps=True, cap_m=None, side_m=None, uv2=(0.0, 0.0)):
    """Extrude a 2D polygon (coords in the U, V plane at O) by depth along N. Normals out."""
    O, U, Vv, N = V(O), V(U), V(Vv), V(N)
    area = sum(pts[i][0] * pts[(i + 1) % len(pts)][1] - pts[(i + 1) % len(pts)][0] * pts[i][1] for i in range(len(pts)))
    if area * U.cross(Vv).dot(N) < 0:
        pts = pts[::-1]
    A = [O + U * a + Vv * b for a, b in pts]
    B = [p + N * depth for p in A]
    k = len(pts)
    for i in range(k):
        j = (i + 1) % k
        mm = side_m[i] if isinstance(side_m, (list, tuple)) else (side_m or m)
        mb.face([A[i], A[j], B[j], B[i]], mm, uv2=uv2)
    if caps:
        mb.face(B, cap_m or m, uv2=uv2)
        mb.face(A[::-1], cap_m or m, uv2=uv2)


def extrude_x(mb, prof_yz, x0, x1, m, **kw):
    extrude_poly(mb, prof_yz, (x0, 0, 0), Y, Z, X, x1 - x0, m, **kw)


def extrude_y(mb, prof_xz, y0, y1, m, **kw):
    extrude_poly(mb, prof_xz, (0, y0, 0), X, Z, Y, y1 - y0, m, **kw)


def extrude_z(mb, prof_xy, z0, z1, m, **kw):
    extrude_poly(mb, prof_xy, (0, 0, z0), X, Y, Z, z1 - z0, m, **kw)


def lathe(mb, prof, m, n=12, M=None, mats=None, a0=0.0, a1=TAU):
    """Revolve a (r, z) profile about local Z. Traverse bottom-axis -> out -> up -> top-axis
    for outward normals. mats: per profile segment."""
    full = abs(a1 - a0 - TAU) < 1e-6
    cnt = n if full else n + 1
    angs = [a0 + (a1 - a0) * k / n for k in range(cnt)]
    sub = MB()
    rings = [[V((r * math.cos(a), r * math.sin(a), z)) for a in angs] for r, z in prof]
    for j in range(len(prof) - 1):
        mm = mats[j] if mats else m
        r0, r1 = prof[j][0], prof[j + 1][0]
        if r0 < 1e-7 and r1 < 1e-7:
            continue
        for k in range(n):
            k2 = (k + 1) % cnt
            a, b, c, d = rings[j][k], rings[j][k2], rings[j + 1][k2], rings[j + 1][k]
            if r0 < 1e-7:
                sub.face([a, c, d], mm)
            elif r1 < 1e-7:
                sub.face([a, b, c], mm)
            else:
                sub.face([a, b, c, d], mm)
    mb.merge(sub, M)


def sweep(mb, pts, r, m, n=8, caps=True, r_end=None, cap_m=None):
    """Round tube along a polyline (parallel-transport frames)."""
    pts = [V(p) for p in pts]
    N = len(pts)
    if N < 2:
        return
    ts = []
    for i in range(N):
        a = pts[max(0, i - 1)]
        b = pts[min(N - 1, i + 1)]
        ts.append((b - a).normalized())
    up = Z if abs(ts[0].z) < 0.9 else X
    nrm = (up - ts[0] * up.dot(ts[0])).normalized()
    rings = []
    re = r if r_end is None else r_end
    for i in range(N):
        if i > 0:
            nrm = ts[i - 1].rotation_difference(ts[i]) @ nrm
            nrm = (nrm - ts[i] * nrm.dot(ts[i])).normalized()
        bi = ts[i].cross(nrm)
        ri = r + (re - r) * i / (N - 1)
        rings.append([pts[i] + (nrm * math.cos(TAU * k / n) + bi * math.sin(TAU * k / n)) * ri for k in range(n)])
    for i in range(N - 1):
        for k in range(n):
            k2 = (k + 1) % n
            mb.face([rings[i][k], rings[i][k2], rings[i + 1][k2], rings[i + 1][k]], m)
    if caps:
        mb.face(rings[-1], cap_m or m)
        mb.face(rings[0][::-1], cap_m or m)


def tube(mb, p0, p1, r, m, n=8, caps=True):
    sweep(mb, [p0, p1], r, m, n=n, caps=caps)


def bezier(p0, p1, p2, p3, steps=10):
    p0, p1, p2, p3 = V(p0), V(p1), V(p2), V(p3)
    out = []
    for k in range(steps + 1):
        t = k / steps
        s = 1 - t
        out.append(p0 * s ** 3 + p1 * 3 * s * s * t + p2 * 3 * s * t * t + p3 * t ** 3)
    return out


def bm_into(mb, bm, m, M=None):
    for f in bm.faces:
        pts = [v.co.copy() for v in f.verts]
        if M is not None:
            pts = [M @ p for p in pts]
        mb.face(pts, m)


def rrect(w, h, r, steps=3):
    return kit.rrect(w, h, r, steps)


def disc(mb, c, r, normal, m, n=16, uv01=False, M=None):
    """Flat disc facing `normal` (radius r, centred at c)."""
    nrm = V(normal).normalized()
    up = Z if abs(nrm.z) < 0.9 else Y
    u = up.cross(nrm).normalized()
    v = nrm.cross(u)
    pts = [V(c) + (u * math.cos(TAU * k / n) + v * math.sin(TAU * k / n)) * r for k in range(n)]
    uv = None
    if uv01:
        uv = [(0.5 + 0.5 * math.cos(TAU * k / n), 0.5 + 0.5 * math.sin(TAU * k / n)) for k in range(n)]
    mb.face(pts, m, uv=uv, uv2=(2 * r, 2 * r) if uv01 else (0.0, 0.0))


def finish(mb, name, smooth=40.0):
    return mb.to_obj(name, smooth_deg=smooth)


def sign_box(mb, cx, cy, cz, w, h, t, normal_y=-1, frame_m="Trim", back_m="Metal", border=0.06):
    """Rectangular sign: SignPanel face (UV 0..1, UV2 = size) on the -Y (or +Y) side of a box."""
    s = normal_y
    yf = cy + s * t / 2
    mb.box(cx - w / 2 - border, cx + w / 2 + border, cy - t / 2, cy + t / 2, cz - h / 2 - border, cz + h / 2 + border,
           back_m, skip=("-y",) if s < 0 else ("+y",))
    # frame ring on the face side
    yo = yf + s * 0.004
    fz0, fz1, fx0, fx1 = cz - h / 2 - border, cz + h / 2 + border, cx - w / 2 - border, cx + w / 2 + border
    for (a0, a1, b0, b1) in ((fx0, fx1, fz0, cz - h / 2), (fx0, fx1, cz + h / 2, fz1),
                             (fx0, cx - w / 2, cz - h / 2, cz + h / 2), (cx + w / 2, fx1, cz - h / 2, cz + h / 2)):
        if s < 0:
            mb.face([V((a0, yf, b0)), V((a1, yf, b0)), V((a1, yf, b1)), V((a0, yf, b1))], frame_m)
        else:
            mb.face([V((a1, yf, b0)), V((a0, yf, b0)), V((a0, yf, b1)), V((a1, yf, b1))], frame_m)
    if s < 0:
        W.sign_face(mb, [(cx - w / 2, yo, cz - h / 2), (cx + w / 2, yo, cz - h / 2), (cx + w / 2, yo, cz + h / 2), (cx - w / 2, yo, cz + h / 2)])
    else:
        W.sign_face(mb, [(cx + w / 2, yo, cz - h / 2), (cx - w / 2, yo, cz - h / 2), (cx - w / 2, yo, cz + h / 2), (cx + w / 2, yo, cz + h / 2)])
    # thin edge strip so the panel face is never coplanar with the frame
    return V((cx, yo, cz))


PROPS = {}
INFO = {}


def prop(pid, **info):
    def deco(fn):
        PROPS[pid] = fn
        INFO[pid] = info
        return fn
    return deco


# --------------------------------------------------------------------------------------
# Utility poles
# --------------------------------------------------------------------------------------
def _insulator(mb, base, m="Reflector"):
    prof = [(0, 0), (0.018, 0), (0.018, 0.03), (0.06, 0.05), (0.05, 0.075), (0.045, 0.09), (0.055, 0.11),
            (0.035, 0.14), (0.02, 0.15), (0, 0.155)]
    lathe(mb, prof, m, n=8, M=Matrix.Translation(V(base)))
    return V(base) + V((0, 0, 0.15))


def _spool(mb, c, m="Reflector"):
    prof = [(0, -0.05), (0.045, -0.05), (0.03, -0.03), (0.03, 0.03), (0.045, 0.05), (0, 0.05)]
    lathe(mb, prof, m, n=8, M=Matrix.Translation(V(c)))


def utility_pole_common(transformer):
    W.mat("Concrete", h="#a9a69d", rough=0.88)
    W.mat("Metal", h="#5d6166", rough=0.5, metal=0.8)
    W.mat("Reflector", h="#e9e6de", rough=0.18, metal=0.0)
    W.mat("Paint", h="#8d958f", rough=0.5, metal=0.3)
    W.mat("Plastic", h="#e7bd16", rough=0.55)
    W.mat("Rubber", h="#151515")
    mb = MB()
    H = 12.6
    prof = [(0, 0), (0.19, 0), (0.18, 3.0), (0.165, 6.0), (0.148, 9.0), (0.13, H), (0.07, H + 0.04), (0, H + 0.05)]
    lathe(mb, prof, "Concrete", n=12)
    # yellow/black guard sleeve at the base (road side)
    zs = [0.25, 0.55, 0.85, 1.15, 1.45, 1.75, 2.0]
    for i in range(len(zs) - 1):
        lathe(mb, [(0.198, zs[i]), (0.198, zs[i + 1])], "Plastic" if i % 2 == 0 else "Rubber", n=12)
    anchors = []
    # high-voltage crossarms (along Y, mounted on the +X face), 3 pin insulators each
    ax = 0.21
    for lvl, za in enumerate((11.95, 11.15)):
        mb.box(ax - 0.04, ax + 0.04, -1.0, 1.0, za - 0.09, za, "Metal")
        # band clamp + braces
        lathe(mb, [(0.165, za - 0.2), (0.165, za + 0.02)], "Metal", n=12)
        for sy in (-1, 1):
            tube(mb, (ax, sy * 0.72, za - 0.09), (0.15, sy * 0.05, za - 0.65), 0.018, "Metal", n=5)
        for i, y in enumerate((-0.88, -0.38, 0.88)):
            top = _insulator(mb, (ax, y, za))
            anchors.append(("wire_anchor_hv%d_%d" % (lvl, i), top))
    # low-voltage rack on the -Y (road) face: 3 spools on a vertical bracket
    mb.box(-0.03, 0.03, -0.42, -0.36, 9.0, 9.95, "Metal")
    mb.box(-0.03, 0.03, -0.36, -0.14, 9.85, 9.92, "Metal")
    mb.box(-0.03, 0.03, -0.36, -0.14, 9.03, 9.1, "Metal")
    for i, z in enumerate((9.78, 9.48, 9.18)):
        _spool(mb, (0, -0.47, z))
        anchors.append(("wire_anchor_lv_%d" % i, V((0, -0.52, z))))
    # telecom cable clamp (+Y face, lower)
    mb.box(-0.05, 0.05, 0.13, 0.3, 6.9, 7.05, "Metal")
    lathe(mb, [(0.155, 6.86), (0.155, 7.08)], "Metal", n=12)
    anchors.append(("wire_anchor_tel_0", V((0, 0.33, 6.97))))
    # street light-ish service drop bracket + small box
    mb.box(0.12, 0.38, -0.12, 0.12, 4.6, 5.05, "Paint")
    # step bolts (alternating -X / +X), from 2.3 m up
    z = 2.3
    k = 0
    while z < 9.6:
        sx = -1 if k % 2 == 0 else 1
        r = 0.185 - 0.004 * z
        tube(mb, (sx * r, 0, z), (sx * (r + 0.17), 0, z + 0.02), 0.012, "Metal", n=4, caps=False)
        z += 0.45
        k += 1
    # blank ID tag
    mb.box(-0.09, 0.09, -0.21, -0.19, 2.5, 2.78, "Reflector")
    if transformer:
        # two pole-mounted transformer cans on a platform bracket (-X face)
        zb = 8.0
        mb.box(-0.85, -0.12, -0.55, 0.55, zb - 0.08, zb, "Metal")
        for sy in (-1, 1):
            tube(mb, (-0.8, sy * 0.45, zb - 0.08), (-0.16, sy * 0.05, zb - 0.75), 0.02, "Metal", n=5)
        lathe(mb, [(0.17, zb - 0.1), (0.17, zb + 0.15)], "Metal", n=12)
        for i, y in enumerate((-0.27, 0.27)):
            c = Matrix.Translation(V((-0.5, y, zb)))
            lathe(mb, [(0, 0), (0.24, 0), (0.24, 0.05), (0.25, 0.08), (0.25, 0.85), (0.27, 0.88), (0.26, 0.92),
                       (0.18, 0.97), (0, 0.99)], "Paint", n=14, M=c)
            # cooling fins
            for a in range(6):
                ang = TAU * a / 6 + 0.3
                p = V((-0.5 + math.cos(ang) * 0.25, y + math.sin(ang) * 0.25, zb + 0.15))
                q = p + V((math.cos(ang), math.sin(ang), 0)) * 0.05
                mb.beam(p, p + V((0, 0, 0.6)), 0.012, 0.012, "Paint")
                mb.beam(q, q + V((0, 0, 0.6)), 0.012, 0.012, "Paint")
            for bx in (-0.08, 0.08):
                _insulator(mb, (-0.5 + bx, y, zb + 0.98), "Rubber")
                tube(mb, (-0.5 + bx, y, zb + 1.12), (ax - 0.02, -0.88 if y < 0 else 0.88, 11.15), 0.008, "Rubber", n=4, caps=False)
        # cutout switches on the lower arm
        for y in (-0.6, 0.6):
            mb.box(ax - 0.06, ax + 0.06, y - 0.05, y + 0.05, 10.55, 10.95, "Reflector")
    o = finish(mb, "utility_pole_transformer" if transformer else "utility_pole", 40)
    objs = [o]
    for nm, p in anchors:
        objs.append(W.anchor(nm, p, normal=(1, 0, 0), size=0.15))
    return objs


@prop("utility_pole", road="front", kerb=0.4)
def b_utility_pole():
    return utility_pole_common(False)


@prop("utility_pole_transformer", road="front", kerb=0.4)
def b_utility_pole_tr():
    return utility_pole_common(True)


# --------------------------------------------------------------------------------------
# Street lamps
# --------------------------------------------------------------------------------------
def _luminaire(mb, end, direction, tilt=0.06):
    """Flat LED head: length 0.78 along `direction` (+-Y), width 0.34, lens below."""
    s = 1 if direction > 0 else -1
    e = V(end)
    L, Wd = 0.8, 0.34
    prof = [(0.0, 0.03), (L, -0.01), (L, 0.03), (L - 0.12, 0.10), (0.1, 0.12), (0.0, 0.08)]
    # shape in (along, z) extruded along X; then mirror for -Y heads
    sub = MB()
    extrude_poly(sub, prof, (-Wd / 2, 0, 0), Y, Z, X, Wd, "Paint")
    # lens (Emissive) slightly below the bottom face
    inset = 0.035
    lens = [V((-Wd / 2 + inset, 0.07, 0.025)), V((-Wd / 2 + inset, L - 0.06, -0.008)),
            V((Wd / 2 - inset, L - 0.06, -0.008)), V((Wd / 2 - inset, 0.07, 0.025))]
    lens = [p + V((0, 0, -0.004)) for p in lens]
    sub.face(lens, "Emissive")
    R = Matrix.Rotation(-s * tilt, 4, "X")
    M = Matrix.Translation(e) @ (Matrix.Diagonal((1, s, 1, 1)) if s < 0 else Matrix.Identity(4)) @ R
    if s < 0:
        # mirror flips winding: rebuild faces reversed
        sub.faces = [f[::-1] for f in sub.faces]
    mb.merge(sub, M)
    centre = M @ V((0, L * 0.55, -0.01))
    return centre


def lamp_common(double):
    W.mat("Paint", h="#a4a9ae", rough=0.38, metal=0.55)
    W.mat("Metal", h="#6b6f75", rough=0.45, metal=0.8)
    W.mat("Concrete", h="#8f8c85")
    W.mat("Emissive", h="#ffffff", emit="#fff4e6", es=8.0)
    mb = MB()
    H = 9.6 if double else 9.0
    lathe(mb, [(0, 0), (0.12, 0), (0.12, 0.6), (0.105, 0.68), (0.095, 4.0), (0.072, H - 0.9)], "Paint", n=12)
    # base cover + plinth + hatch
    lathe(mb, [(0, 0), (0.22, 0), (0.22, 0.08), (0.16, 0.12), (0.13, 0.5), (0.13, 0.62), (0.0, 0.62)], "Metal", n=12)
    mb.box(-0.05, 0.05, -0.115, -0.1, 0.9, 1.25, "Metal")
    objs = []
    lights = []
    sides = (-1, 1) if double else (-1,)
    for s in sides:
        top = V((0, 0, H - 0.9))
        arm = bezier(top, top + V((0, 0, 0.9)), V((0, s * 0.85, H + 0.25)), V((0, s * 2.3, H + 0.2)), steps=12)
        sweep(mb, arm, 0.07, "Paint", n=10, r_end=0.048, caps=False)
        end = arm[-1] + V((0, 0, -0.02))
        c = _luminaire(mb, end + V((0, s * 0.02, -0.05)), s)
        lights.append((s, c))
    o = finish(mb, "lamp_double" if double else "lamp_single", 40)
    objs.append(o)
    for s, c in lights:
        nm = "light" if not double else ("light_F" if s < 0 else "light_B")
        # Godot light convention: -Z = light direction (down) -> +Z up.
        objs.append(W.anchor(nm, c, normal=(0, 0, 1), size=0.3))
    return objs


@prop("lamp_single", road="front", kerb=0.6)
def b_lamp_single():
    return lamp_common(False)


@prop("lamp_double", road="both", kerb=0.0)
def b_lamp_double():
    return lamp_common(True)


# --------------------------------------------------------------------------------------
# Traffic signal (Japanese horizontal head)
# --------------------------------------------------------------------------------------
@prop("traffic_signal", road="front", kerb=0.5)
def b_traffic_signal():
    W.mat("Paint", h="#b5babd", rough=0.4, metal=0.5)
    W.mat("Metal", h="#6c7076", rough=0.45, metal=0.8)
    W.mat("Trim", h="#141517", rough=0.55, metal=0.1)
    W.mat("Plastic", h="#e5c01a", rough=0.5)
    W.mat("LampGreen", h="#062b26", rough=0.12, emit="#18ffd0", es=0.0)
    W.mat("LampYellow", h="#2e2005", rough=0.12, emit="#ffb400", es=0.0)
    W.mat("LampRed", h="#300505", rough=0.12, emit="#ff2414", es=0.0)
    W.mat("PedRed", h="#2a0606", rough=0.15, emit="#ff2a1a", es=0.0)
    W.mat("PedGreen", h="#062a26", rough=0.15, emit="#18ffd0", es=0.0)
    mb = MB()
    H = 7.0
    lathe(mb, [(0, 0), (0.2, 0), (0.2, 0.1), (0.15, 0.16), (0.14, 3.0), (0.115, H), (0.06, H + 0.05), (0, H + 0.07)], "Paint", n=12)
    za = 5.95
    arm_len = 6.4
    sweep(mb, [(0, 0.0, za), (0, -arm_len, za)], 0.08, "Paint", n=10, r_end=0.06)
    lathe(mb, [(0.15, za - 0.15), (0.15, za + 0.15)], "Metal", n=12)
    tube(mb, (0, 0, 6.8), (0, -3.3, za + 0.04), 0.03, "Metal", n=6)
    # signal head: rounded box, long axis along Y, face toward -X
    yc, zc = -4.8, 5.45
    hw, hh, dep = 1.28, 0.46, 0.24
    prof = [(y + yc, z + zc) for y, z in rrect(hw, hh, 0.12, 3)]
    extrude_x(mb, prof, -dep / 2, dep / 2, "Paint")
    # hanger brackets
    for dy in (-0.42, 0.42):
        mb.box(-0.03, 0.03, yc + dy - 0.03, yc + dy + 0.03, zc + hh / 2, za - 0.06, "Metal")
        lathe(mb, [(0.09, za - 0.09), (0.09, za + 0.09)], "Metal", n=8, M=Matrix.Translation(V((0, yc + dy, 0))))
    anchors = []
    xf = -dep / 2
    for name, dy, lm in (("lamp_green", 0.4, "LampGreen"), ("lamp_yellow", 0.0, "LampYellow"), ("lamp_red", -0.4, "LampRed")):
        cy = yc + dy
        c = V((xf - 0.005, cy, zc))
        disc(mb, c, 0.185, (-1, 0, 0), "Trim", n=16)
        # domed lens
        lathe(mb, [(0.0, 0.0), (0.15, 0.0), (0.145, 0.012), (0.12, 0.024), (0.07, 0.033), (0, 0.036)], lm, n=16,
              M=Matrix.Translation(c + V((-0.002, 0, 0))) @ Matrix.Rotation(-math.pi / 2, 4, "Y"))
        # visor: annular sector (top 240 deg) extruded toward -X
        sec = []
        a0, a1 = math.radians(-30), math.radians(210)
        nseg = 8
        for k in range(nseg + 1):
            a = a0 + (a1 - a0) * k / nseg
            sec.append((cy + 0.19 * math.cos(a), zc + 0.19 * math.sin(a)))
        for k in range(nseg, -1, -1):
            a = a0 + (a1 - a0) * k / nseg
            sec.append((cy + 0.175 * math.cos(a), zc + 0.175 * math.sin(a)))
        extrude_poly(mb, sec, (xf - 0.25, 0, 0), Y, Z, X, 0.25, "Trim")
        anchors.append((name, c + V((-0.04, 0, 0)), (-1, 0, 0)))
    # rear cover ribs
    mb.box(dep / 2, dep / 2 + 0.03, yc - 0.55, yc + 0.55, zc - 0.12, zc + 0.12, "Paint")
    # pedestrian signal box (faces -Y, across the road): blank lenses only
    py, pz = -0.27, 2.75
    mb.box(-0.17, 0.17, py - 0.11, py + 0.11, pz - 0.36, pz + 0.36, "Paint")
    mb.box(-0.05, 0.05, -0.16, py + 0.11, pz - 0.1, pz + 0.1, "Metal")
    for name, dz, lm in (("ped_red", 0.17, "PedRed"), ("ped_green", -0.17, "PedGreen")):
        c = V((0, py - 0.112, pz + dz))
        mb.face([c + V((0.13, 0, -0.13)), c + V((-0.13, 0, -0.13)), c + V((-0.13, 0, 0.13)), c + V((0.13, 0, 0.13))][::-1], "Trim")
        mb.face([c + V((-0.11, -0.004, -0.11)), c + V((0.11, -0.004, -0.11)), c + V((0.11, -0.004, 0.11)), c + V((-0.11, -0.004, 0.11))], lm)
        # hood
        mb.box(-0.15, 0.15, py - 0.3, py - 0.11, pz + dz + 0.13, pz + dz + 0.15, "Trim")
        anchors.append((name, c + V((0, -0.02, 0)), (0, -1, 0)))
    # push-button box
    mb.box(-0.08, 0.08, -0.25, -0.13, 1.05, 1.32, "Plastic")
    o = finish(mb, "traffic_signal", 40)
    objs = [o]
    for nm, p, n in anchors:
        objs.append(W.anchor(nm, p, normal=n, size=0.2))
    return objs


# --------------------------------------------------------------------------------------
# Pedestrian bridge
# --------------------------------------------------------------------------------------
def _stair(mb, x0, xdir, y0, y1, z0, z1, steps, run, m_tread="Concrete", m_side="Paint"):
    """Flight descending from (x0, z1) along xdir to z0. Returns end x."""
    rise = (z1 - z0) / steps
    yl, yh = min(y0, y1), max(y0, y1)
    x = x0
    z = z1
    for i in range(steps):
        xn = x + xdir * run
        zt = z - rise
        # tread at height zt from x to xn, riser at x from zt to z
        if xdir > 0:
            mb.face([V((x, yl, zt)), V((xn, yl, zt)), V((xn, yh, zt)), V((x, yh, zt))], m_tread)
            mb.face([V((x, yl, zt)), V((x, yh, zt)), V((x, yh, z)), V((x, yl, z))], m_tread)
        else:
            mb.face([V((xn, yl, zt)), V((x, yl, zt)), V((x, yh, zt)), V((xn, yh, zt))], m_tread)
            mb.face([V((x, yh, zt)), V((x, yl, zt)), V((x, yl, z)), V((x, yh, z))], m_tread)
        x, z = xn, zt
    # underside slab
    th = 0.32
    xa, xb = x0, x
    a, b = (xa, z1 - th), (xb, z0 - th)
    za, zb = max(0.0, z1 - th), max(0.0, z0 - th)
    if xdir > 0:
        mb.face([V((xa, yh, za)), V((xb, yh, zb)), V((xb, yl, zb)), V((xa, yl, za))], m_side)
    else:
        mb.face([V((xa, yl, za)), V((xb, yl, zb)), V((xb, yh, zb)), V((xa, yh, za))], m_side)
    # side parapets (stringers) on both sides, 1.1 m above the nosing line
    for yy, t in ((yl - 0.12, 0.12), (yh, 0.12)):
        poly = [(xa, max(0.0, z1 - th - 0.05)), (xb, max(0.0, z0 - th - 0.05)), (xb, z0 + 1.1), (xa, z1 + 1.1)]
        extrude_y(mb, poly, yy, yy + t, m_side)
        # handrail
        tube(mb, (xa, yy + t / 2, z1 + 1.15), (xb, yy + t / 2, z0 + 1.15), 0.035, "Metal", n=6)
    return x


@prop("ped_bridge", road="spans", kerb=None)
def b_ped_bridge():
    W.mat("Paint", h="#7f9aa3", rough=0.5, metal=0.2)
    W.mat("Concrete", h="#8e8b84")
    W.mat("Metal", h="#a3a7ab", rough=0.35, metal=0.85)
    W.mat("Emissive", h="#ffffff", emit="#eaf3ff", es=5.0)
    mb = MB()
    span = 24.0
    hy = span / 2
    xw = 1.5                       # deck half width (along the road)
    zb, zt = 5.0, 5.75             # girder bottom / walking surface
    ye = hy + 1.6                  # landing outer edge
    # deck girder box (along Y, across the road)
    mb.box(-xw, xw, -ye, ye, zb, zt, "Paint", mats={"-z": "Concrete", "+z": "Concrete"})
    # parapets (solid) with a top cap and handrail
    for sx in (-1, 1):
        x0, x1 = (xw - 0.14, xw) if sx > 0 else (-xw, -xw + 0.14)
        mb.box(x0, x1, -ye, ye, zt, zt + 0.18, "Paint", skip=("-z",))           # kerb upstand
        mb.box(x0, x1, -ye, ye, zt + 1.05, zt + 1.15, "Paint")                   # top rail beam
        mb.box(x0 - 0.02, x1 + 0.02, -ye, ye, zt + 1.15, zt + 1.2, "Metal", skip=("-z",))
        yb = -ye + 0.1
        while yb < ye - 0.1:
            mb.box(x0 + 0.04, x1 - 0.04, yb, yb + 0.04, zt + 0.18, zt + 1.05, "Paint", skip=("-z", "+z"))
            yb += 0.2
        tube(mb, (sx * (xw - 0.2), -ye + 0.2, zt + 0.9), (sx * (xw - 0.2), ye - 0.2, zt + 0.9), 0.03, "Metal", n=6)
        # horizontal reveal line on the outer face
        mb.box(sx * xw - 0.01, sx * xw + 0.01, -ye, ye, zb + 0.32, zb + 0.36, "Metal", skip=("-z", "+z"))
    # end walls of the landings
    for sy in (-1, 1):
        y0, y1 = sorted((sy * ye, sy * (ye - 0.14)))
        mb.box(-xw, xw, y0, y1, zt, zt + 1.15, "Paint", skip=("-z",))
    # columns: two per end, under the landings
    for sy in (-1, 1):
        for sx in (-1, 1):
            lathe(mb, [(0.0, 0), (0.32, 0), (0.32, 0.12), (0.24, 0.2), (0.24, zb), (0.0, zb)], "Paint", n=12,
                  M=Matrix.Translation(V((sx * 0.85, sy * hy, 0))))
    # stairs: at +Y end descend toward +X, at -Y end toward -X (rotational symmetry)
    stair_w = 2.0
    for sy in (-1, 1):
        xdir = 1 if sy > 0 else -1
        ya, yb = sy * (ye - stair_w - 0.12), sy * (ye - 0.12)
        steps1 = 17
        run = 0.3
        zmid = zt / 2
        x1 = _stair(mb, xdir * xw, xdir, ya, yb, zmid, zt, steps1, run)
        # mid landing
        xl = x1 + xdir * 1.4
        yl, yh = min(ya, yb), max(ya, yb)
        mb.box(min(x1, xl), max(x1, xl), yl - 0.12, yh + 0.12, zmid - 0.32, zmid, "Paint", mats={"+z": "Concrete"})
        for yy in (yl - 0.12, yh):
            mb.box(min(x1, xl), max(x1, xl), yy, yy + 0.12, zmid, zmid + 1.1, "Paint", skip=("-z",))
        # end wall of mid landing
        xe0, xe1 = sorted((xl, xl + xdir * 0.12))
        mb.box(xe0, xe1, yl - 0.12, yh + 0.12, zmid - 0.32, zmid + 1.1, "Paint")
        lathe(mb, [(0, 0), (0.2, 0), (0.2, zmid - 0.32), (0, zmid - 0.32)], "Paint", n=10,
              M=Matrix.Translation(V(((x1 + xl) / 2, (yl + yh) / 2, 0))))
        # second flight goes back the other way on the outer side? keep straight run: continue
        _stair(mb, xl, xdir, ya, yb, 0.0, zmid, steps1, run)
    # under-deck lights + sign panels on both girder faces (facing -X and +X)
    lights = []
    for k, yy in enumerate((-6.0, 0.0, 6.0)):
        mb.box(-0.3, 0.3, yy - 0.15, yy + 0.15, zb - 0.06, zb, "Metal", skip=("+z",))
        mb.face([V((-0.25, yy - 0.12, zb - 0.062)), V((-0.25, yy + 0.12, zb - 0.062)), V((0.25, yy + 0.12, zb - 0.062)),
                 V((0.25, yy - 0.12, zb - 0.062))], "Emissive")
        lights.append(("light_%d" % k, V((0, yy, zb - 0.07))))
    signs = []
    sw, sh = 5.0, 0.55
    for nm, sx in (("sign_A", -1), ("sign_B", 1)):
        x = sx * (xw + 0.06)
        mb.box(min(sx * xw, x), max(sx * xw, x), -sw / 2 - 0.05, sw / 2 + 0.05, zb + 0.08, zb + 0.08 + sh + 0.1, "Metal")
        xf = x + sx * 0.003
        c = [V((xf, -sw / 2, zb + 0.13)), V((xf, sw / 2, zb + 0.13)), V((xf, sw / 2, zb + 0.13 + sh)), V((xf, -sw / 2, zb + 0.13 + sh))]
        if sx > 0:
            pass
        else:
            c = [c[1], c[0], c[3], c[2]]
        W.sign_face(mb, c)
        signs.append((nm, V((xf, 0, zb + 0.13 + sh / 2)), (sx, 0, 0), sw, sh))
    o = finish(mb, "ped_bridge", 40)
    objs = [o]
    for nm, p in lights:
        objs.append(W.anchor(nm, p, normal=(0, 0, 1), size=0.3))
    for nm, p, n, w, h in signs:
        objs.append(W.anchor(nm, p, normal=n, size=0.5, extras={"w": w, "h": h}))
    return objs


# --------------------------------------------------------------------------------------
# Guardrails / walls / barriers
# --------------------------------------------------------------------------------------
def _wbeam(mb, x0, x1, yb, zc, m):
    """W-beam: profile bulging toward -Y (road), back plane at y = yb."""
    p = [(0.0, -0.175), (-0.075, -0.13), (-0.085, -0.085), (-0.03, -0.03), (-0.03, 0.03), (-0.085, 0.085),
         (-0.075, 0.13), (0.0, 0.175)]
    th = 0.006
    outer = [(yb + y, zc + z) for y, z in p]
    inner = [(yb + y + th, zc + z) for y, z in p[::-1]]
    extrude_x(mb, outer + inner, x0, x1, m)


@prop("guardrail_2m", road="front", kerb=0.3)
def b_guardrail_2():
    return guardrail(2.0)


@prop("guardrail_4m", road="front", kerb=0.3)
def b_guardrail_4():
    return guardrail(4.0)


def guardrail(L):
    W.mat("Paint", h="#ecebe6", rough=0.35, metal=0.1)
    W.mat("Metal", h="#8f9399", rough=0.4, metal=0.85)
    W.mat("Reflector", h="#ff9a1a", rough=0.2, emit="#ff8a10", es=0.0)
    mb = MB()
    _wbeam(mb, -L / 2, L / 2, -0.12, 0.6, "Paint")
    posts = [0.0] if L <= 2.0 else [-1.0, 1.0]
    for px in posts:
        lathe(mb, [(0, 0), (0.07, 0), (0.07, 0.8), (0.05, 0.84), (0, 0.85)], "Paint", n=10, M=Matrix.Translation(V((px, 0, 0))))
        mb.box(px - 0.05, px + 0.05, -0.12, -0.06, 0.48, 0.72, "Paint")
        # bolts
        for dz in (-0.04, 0.04):
            lathe(mb, [(0, 0), (0.014, 0), (0.014, 0.01), (0, 0.012)], "Metal", n=6,
                  M=Matrix.Translation(V((px, -0.15, 0.6 + dz))) @ Matrix.Rotation(math.pi / 2, 4, "X"))
        # delineator reflector on the beam crest
        mb.box(px - 0.04, px + 0.04, -0.215, -0.2, 0.62, 0.7, "Reflector")
    o = finish(mb, "guardrail_%dm" % int(L), 35)
    return [o]


@prop("guardpipe_4m", road="front", kerb=0.3)
def b_guardpipe():
    """City-street guard pipe: three horizontal pipes on round posts (white)."""
    W.mat("Paint", h="#ecebe6", rough=0.35, metal=0.1)
    mb = MB()
    L = 4.0
    for z in (0.35, 0.6, 0.85):
        tube(mb, (-L / 2, -0.05, z), (L / 2, -0.05, z), 0.024, "Paint", n=8, caps=False)
    for px in (-1.0, 1.0):
        lathe(mb, [(0, 0), (0.045, 0), (0.045, 0.92), (0.03, 0.95), (0, 0.955)], "Paint", n=10, M=Matrix.Translation(V((px, 0, 0))))
        for z in (0.35, 0.6, 0.85):
            mb.box(px - 0.03, px + 0.03, -0.075, -0.0, z - 0.03, z + 0.03, "Paint")
    return [finish(mb, "guardpipe_4m", 35)]


@prop("sound_wall", road="front", kerb=0.0)
def b_sound_wall():
    W.mat("Paint", h="#8f9c97", rough=0.45, metal=0.35)
    W.mat("Concrete", h="#9a978f")
    W.mat("Metal", h="#62666c", rough=0.4, metal=0.85)
    W.mat("Glass", h="#bfd0d8", rough=0.05, alpha=0.35)
    mb = MB()
    L = 4.0
    # concrete parapet (road side sloped like a barrier), 0.9 m
    prof = [(-0.32, 0), (0.25, 0), (0.25, 0.9), (-0.12, 0.9), (-0.17, 0.25), (-0.32, 0.08)]
    extrude_x(mb, prof, -L / 2, L / 2, "Concrete")
    # H posts at x = -L/2 (tiles every 4 m)
    hx, hy = 0.1, 0.1
    hprof = [(-hx, -hy), (hx, -hy), (hx, -hy + 0.015), (0.008, -hy + 0.015), (0.008, hy - 0.015), (hx, hy - 0.015),
             (hx, hy), (-hx, hy), (-hx, hy - 0.015), (-0.008, hy - 0.015), (-0.008, -hy + 0.015), (-hx, -hy + 0.015)]
    for px in (-L / 2,):
        extrude_z(mb, [(px + x, 0.08 + y) for x, y in hprof], 0.9, 4.15, "Metal")
    # absorbing panels 0.9..3.0 (3 panels), louvred road face
    for i in range(3):
        z0, z1 = 0.9 + 0.7 * i, 0.9 + 0.7 * (i + 1)
        mb.box(-L / 2 + 0.1, L / 2 - 0.1, 0.02, 0.14, z0 + 0.01, z1 - 0.01, "Paint")
        for k in range(4):
            zz = z0 + 0.1 + k * 0.15
            mb.box(-L / 2 + 0.12, L / 2 - 0.12, -0.0, 0.02, zz, zz + 0.07, "Paint", skip=("+y",))
    # translucent upper panel 3.0..4.0 with frame
    mb.box(-L / 2 + 0.1, L / 2 - 0.1, 0.05, 0.11, 3.0, 4.0, "Glass")
    mb.box(-L / 2 + 0.1, L / 2 - 0.1, 0.03, 0.13, 3.95, 4.1, "Metal")
    mb.box(-L / 2 + 0.1, L / 2 - 0.1, 0.03, 0.13, 2.98, 3.03, "Metal")
    o = finish(mb, "sound_wall", 35)
    return [o]


@prop("barrier_concrete", road="front", kerb=0.0)
def b_barrier():
    W.mat("Concrete", h="#a7a49b", rough=0.9)
    W.mat("Reflector", h="#f2f2ee", rough=0.2)
    W.mat("Rubber", h="#202020")
    mb = MB()
    L = 2.0
    prof = [(-0.305, 0.0), (0.305, 0.0), (0.305, 0.075), (0.205, 0.255), (0.08, 0.79), (0.06, 0.81), (-0.06, 0.81),
            (-0.08, 0.79), (-0.205, 0.255), (-0.305, 0.075)]
    extrude_x(mb, prof, -L / 2 + 0.01, L / 2 - 0.01, "Concrete")
    # top delineator
    mb.box(-0.05, 0.05, -0.02, 0.02, 0.81, 0.93, "Rubber")
    mb.box(-0.045, 0.045, -0.025, -0.02, 0.84, 0.92, "Reflector")
    mb.box(-0.045, 0.045, 0.02, 0.025, 0.84, 0.92, "Reflector")
    return [finish(mb, "barrier_concrete", 30)]


# --------------------------------------------------------------------------------------
# Vending machine / bus stop
# --------------------------------------------------------------------------------------
@prop("vending_machine", road="front", kerb=None)
def b_vending():
    W.mat("Paint", h="#e9ebee", rough=0.35, metal=0.1)
    W.mat("Trim", h="#1b1c1f", rough=0.4, metal=0.3)
    W.mat("Metal", h="#9ba0a6", rough=0.3, metal=0.9)
    W.mat("Glass", h="#c9dbe6", rough=0.02, alpha=0.18)
    W.mat("Emissive", h="#ffffff", emit="#f3f8ff", es=4.0)
    W.mat("SignPanel")
    W.mat("ProductA", h="#c8202c", rough=0.3, metal=0.4)
    W.mat("ProductB", h="#1d6fd0", rough=0.3, metal=0.4)
    W.mat("ProductC", h="#f0f0ea", rough=0.3, metal=0.3)
    mb = MB()
    Wd, D, H = 1.0, 0.72, 1.83
    x0, x1, y0, y1 = -Wd / 2, Wd / 2, -D / 2, D / 2
    mb.box(x0, x1, y0, y1, 0.06, H, "Paint", skip=("-y",))
    mb.box(x0 + 0.02, x1 - 0.02, y0 + 0.07, y1 - 0.02, 0.0, 0.06, "Trim")
    # front door face with the display opening (x0+0.06..x1-0.06, 0.92..1.62)
    for (a0, a1, b0, b1, mm) in ((x0, x1, 0.06, 0.92, "Paint"), (x0, x1, 1.62, H, "Paint"),
                                 (x0, x0 + 0.06, 0.92, 1.62, "Paint"), (x1 - 0.06, x1, 0.92, 1.62, "Paint")):
        mb.face([V((a0, y0, b0)), V((a1, y0, b0)), V((a1, y0, b1)), V((a0, y0, b1))], mm)
    # dark bezel around the window
    for (a0, a1, b0, b1) in ((x0 + 0.03, x1 - 0.03, 0.89, 0.92), (x0 + 0.03, x1 - 0.03, 1.62, 1.65),
                             (x0 + 0.03, x0 + 0.06, 0.92, 1.62), (x1 - 0.06, x1 - 0.03, 0.92, 1.62)):
        mb.face([V((a0, y0 - 0.001, b0)), V((a1, y0 - 0.001, b0)), V((a1, y0 - 0.001, b1)), V((a0, y0 - 0.001, b1))], "Trim")
    # header light box (blank)
    W.sign_face(mb, [(x0 + 0.06, y0 - 0.002, 1.66), (x1 - 0.06, y0 - 0.002, 1.66), (x1 - 0.06, y0 - 0.002, 1.79), (x0 + 0.06, y0 - 0.002, 1.79)])
    # display window: recess with lit back wall, 3 rows of dummies + button strips
    wx0, wx1, wz0, wz1 = x0 + 0.06, x1 - 0.06, 0.92, 1.62
    rd = 0.14
    yb = y0 + rd
    mb.face([V((wx0, yb, wz0)), V((wx1, yb, wz0)), V((wx1, yb, wz1)), V((wx0, yb, wz1))], "Emissive")
    mb.face([V((wx0, y0, wz0)), V((wx0, yb, wz0)), V((wx0, yb, wz1)), V((wx0, y0, wz1))], "Paint")
    mb.face([V((wx1, yb, wz0)), V((wx1, y0, wz0)), V((wx1, y0, wz1)), V((wx1, yb, wz1))], "Paint")
    mb.face([V((wx0, y0, wz1)), V((wx0, yb, wz1)), V((wx1, yb, wz1)), V((wx1, y0, wz1))], "Emissive")
    mb.face([V((wx0, yb, wz0)), V((wx0, y0, wz0)), V((wx1, y0, wz0)), V((wx1, yb, wz0))], "Paint")
    rng = random.Random(7)
    rows = 3
    for r in range(rows):
        zr = wz0 + 0.02 + r * (wz1 - wz0) / rows
        # shelf
        mb.box(wx0, wx1, y0 + 0.02, yb, zr - 0.012, zr, "Paint", skip=("+y",))
        # button strip (lit) under the products
        mb.face([V((wx0 + 0.02, y0 + 0.03, zr + 0.005)), V((wx1 - 0.02, y0 + 0.03, zr + 0.005)),
                 V((wx1 - 0.02, y0 + 0.03, zr + 0.03)), V((wx0 + 0.02, y0 + 0.03, zr + 0.03))], "Emissive")
        n = 8
        for k in range(n):
            cx = wx0 + (k + 0.5) * (wx1 - wx0) / n
            m = rng.choice(("ProductA", "ProductB", "ProductC", "ProductA", "ProductB"))
            h = rng.choice((0.12, 0.15, 0.17))
            lathe(mb, [(0, 0), (0.031, 0), (0.031, h * 0.85), (0.022, h), (0, h)], m, n=7,
                  M=Matrix.Translation(V((cx, y0 + 0.085, zr + 0.035))))
    # glass over the display
    mb.face([V((wx0, y0 - 0.003, wz0)), V((wx1, y0 - 0.003, wz0)), V((wx1, y0 - 0.003, wz1)), V((wx0, y0 - 0.003, wz1))], "Glass")
    # lower panel: coin unit, small display, bill slot, return cup, take-out bin
    yl = y0 - 0.002
    mb.box(0.2, 0.42, y0 - 0.03, y0, 0.62, 0.88, "Metal")
    mb.face([V((0.24, y0 - 0.032, 0.8)), V((0.38, y0 - 0.032, 0.8)), V((0.38, y0 - 0.032, 0.85)), V((0.24, y0 - 0.032, 0.85))], "Emissive")
    mb.box(0.25, 0.37, y0 - 0.04, y0 - 0.03, 0.7, 0.72, "Trim")
    mb.box(0.27, 0.35, y0 - 0.04, y0 - 0.03, 0.66, 0.68, "Trim")
    mb.box(0.24, 0.38, y0 - 0.05, y0, 0.48, 0.56, "Metal")
    # take-out bin: dark recess with metal flap
    bx0, bx1, bz0, bz1 = -0.38, 0.3, 0.14, 0.36
    mb.box(bx0, bx1, y0 - 0.025, y0, bz0 - 0.03, bz1 + 0.03, "Metal", skip=("+y",))
    mb.face([V((bx0 + 0.02, y0 - 0.027, bz0)), V((bx1 - 0.02, y0 - 0.027, bz0)), V((bx1 - 0.02, y0 - 0.027, bz1)), V((bx0 + 0.02, y0 - 0.027, bz1))], "Trim")
    # side vents
    for sx in (-1, 1):
        for k in range(6):
            z = 0.2 + k * 0.05
            mb.box(sx * Wd / 2 - 0.003, sx * Wd / 2 + 0.003, 0.12, 0.3, z, z + 0.02, "Trim")
    o = finish(mb, "vending_machine", 30)
    return [o, W.anchor("light", V((0, y0 - 0.05, 1.25)), normal=(0, 1, 0), size=0.2)]


@prop("bus_stop", road="front", kerb=0.6)
def b_bus_stop():
    W.mat("Paint", h="#3d4c57", rough=0.4, metal=0.5)
    W.mat("Metal", h="#a0a5ab", rough=0.35, metal=0.85)
    W.mat("Glass", h="#cfdde6", rough=0.03, alpha=0.22)
    W.mat("Trim", h="#202226")
    W.mat("Concrete", h="#8b8881")
    W.mat("Emissive", h="#ffffff", emit="#eef5ff", es=4.0)
    W.mat("SignPanel")
    mb = MB()
    Wd, D, H = 3.6, 1.5, 2.55
    x0, x1, y0, y1 = -Wd / 2, Wd / 2, -D / 2, D / 2
    # posts: back corners + front corners
    for px in (x0 + 0.06, x1 - 0.06):
        for py in (y1 - 0.06, y0 + 0.2):
            mb.box(px - 0.05, px + 0.05, py - 0.05, py + 0.05, 0, H, "Paint")
    # roof (slight fall to the back) + fascia with light strip underneath
    rz = H
    mb.face([V((x0 - 0.1, y0 - 0.15, rz + 0.18)), V((x1 + 0.1, y0 - 0.15, rz + 0.18)), V((x1 + 0.1, y1 + 0.1, rz + 0.1)), V((x0 - 0.1, y1 + 0.1, rz + 0.1))], "Paint")
    mb.face([V((x0 - 0.1, y1 + 0.1, rz - 0.02)), V((x1 + 0.1, y1 + 0.1, rz - 0.02)), V((x1 + 0.1, y0 - 0.15, rz)), V((x0 - 0.1, y0 - 0.15, rz))], "Paint")
    for (a, b) in ((V((x0 - 0.1, y0 - 0.15, rz)), V((x1 + 0.1, y0 - 0.15, rz))),):
        mb.face([a, b, b + V((0, 0, 0.18)), a + V((0, 0, 0.18))], "Paint")
    mb.face([V((x1 + 0.1, y1 + 0.1, rz - 0.02)), V((x0 - 0.1, y1 + 0.1, rz - 0.02)), V((x0 - 0.1, y1 + 0.1, rz + 0.1)), V((x1 + 0.1, y1 + 0.1, rz + 0.1))], "Paint")
    mb.face([V((x0 - 0.1, y1 + 0.1, rz - 0.02)), V((x0 - 0.1, y0 - 0.15, rz)), V((x0 - 0.1, y0 - 0.15, rz + 0.18)), V((x0 - 0.1, y1 + 0.1, rz + 0.1))], "Paint")
    mb.face([V((x1 + 0.1, y0 - 0.15, rz)), V((x1 + 0.1, y1 + 0.1, rz - 0.02)), V((x1 + 0.1, y1 + 0.1, rz + 0.1)), V((x1 + 0.1, y0 - 0.15, rz + 0.18))], "Paint")
    mb.face([V((x0 + 0.2, y0 + 0.05, rz - 0.006)), V((x0 + 0.2, y0 + 0.15, rz - 0.006)), V((x1 - 0.2, y0 + 0.15, rz - 0.006)), V((x1 - 0.2, y0 + 0.05, rz - 0.006))], "Emissive")
    # back glazing in 3 bays with rails
    yb = y1 - 0.06
    for k in range(3):
        a = x0 + 0.11 + k * (Wd - 0.22) / 3
        b = a + (Wd - 0.22) / 3
        mb.box(a + 0.02, b - 0.02, yb - 0.01, yb + 0.01, 0.15, 2.2, "Glass")
        mb.box(a, a + 0.03, yb - 0.025, yb + 0.025, 0.12, 2.25, "Metal") if k > 0 else None
    mb.box(x0 + 0.1, x1 - 0.1, yb - 0.03, yb + 0.03, 2.2, 2.27, "Metal")
    mb.box(x0 + 0.1, x1 - 0.1, yb - 0.03, yb + 0.03, 0.1, 0.16, "Metal")
    # -X end: glass side panel ; +X end: blank double-sided light box
    mb.box(x0 + 0.04, x0 + 0.08, y0 + 0.28, y1 - 0.12, 0.15, 2.2, "Glass")
    lb_y0, lb_y1, lb_z0, lb_z1 = y0 + 0.26, y1 - 0.1, 0.25, 2.2
    mb.box(x1 - 0.13, x1 + 0.03, lb_y0, lb_y1, lb_z0, lb_z1, "Trim")
    for sx, xx in ((1, x1 + 0.032), (-1, x1 - 0.132)):
        c = [V((xx, lb_y0 + 0.06, lb_z0 + 0.06)), V((xx, lb_y1 - 0.06, lb_z0 + 0.06)), V((xx, lb_y1 - 0.06, lb_z1 - 0.06)), V((xx, lb_y0 + 0.06, lb_z1 - 0.06))]
        if sx < 0:
            c = [c[1], c[0], c[3], c[2]]
        W.sign_face(mb, c)
    # bench
    for px in (x0 + 0.6, x1 - 0.7):
        mb.box(px - 0.03, px + 0.03, yb - 0.4, yb - 0.05, 0.0, 0.44, "Paint")
    for k in range(4):
        yy = yb - 0.42 + k * 0.09
        mb.box(x0 + 0.35, x1 - 0.45, yy, yy + 0.07, 0.44, 0.47, "Metal")
    # pole sign: round blank plate + timetable box (both faces SignPanel)
    px, py = x0 - 0.55, y0 + 0.15
    lathe(mb, [(0, 0), (0.18, 0), (0.18, 0.06), (0.05, 0.08), (0, 0.08)], "Concrete", n=10, M=Matrix.Translation(V((px, py, 0))))
    lathe(mb, [(0, 0.0), (0.035, 0.0), (0.035, 2.75), (0, 2.76)], "Metal", n=8, M=Matrix.Translation(V((px, py, 0))))
    dz = 2.6
    lathe(mb, [(0, -0.02), (0.29, -0.02), (0.29, 0.02), (0, 0.02)], "Trim", n=20,
          M=Matrix.Translation(V((px, py, dz))) @ Matrix.Rotation(math.pi / 2, 4, "Y"))
    disc(mb, V((px - 0.022, py, dz)), 0.27, (-1, 0, 0), "SignPanel", n=20, uv01=True)
    disc(mb, V((px + 0.022, py, dz)), 0.27, (1, 0, 0), "SignPanel", n=20, uv01=True)
    mb.box(px - 0.06, px + 0.06, py - 0.2, py + 0.2, 1.25, 1.8, "Trim")
    for sx in (-1, 1):
        xx = px + sx * 0.062
        c = [V((xx, py - 0.17, 1.28)), V((xx, py + 0.17, 1.28)), V((xx, py + 0.17, 1.77)), V((xx, py - 0.17, 1.77))]
        if sx < 0:
            c = [c[1], c[0], c[3], c[2]]
        W.sign_face(mb, c)
    o = finish(mb, "bus_stop", 35)
    objs = [o,
            W.anchor("light", V((0, y0 + 0.1, rz - 0.05)), normal=(0, 0, 1), size=0.3),
            W.anchor("sign_lightbox", V((x1 + 0.035, (lb_y0 + lb_y1) / 2, (lb_z0 + lb_z1) / 2)), normal=(1, 0, 0),
                     extras={"w": round(lb_y1 - lb_y0 - 0.12, 3), "h": round(lb_z1 - lb_z0 - 0.12, 3), "double_sided": 1}),
            W.anchor("sign_disc", V((px - 0.025, py, dz)), normal=(-1, 0, 0), extras={"w": 0.54, "h": 0.54, "double_sided": 1})]
    return objs


# --------------------------------------------------------------------------------------
# Small road props
# --------------------------------------------------------------------------------------
@prop("cone", road="any", kerb=None)
def b_cone():
    W.mat("Plastic", h="#ff3d12", rough=0.5)
    W.mat("Reflector", h="#f5f5f2", rough=0.25)
    W.mat("Rubber", h="#1a1a1a")
    mb = MB()
    s = 0.19
    mb.box(-s, s, -s, s, 0, 0.035, "Plastic")
    prof = [(0.145, 0.035), (0.125, 0.18), (0.105, 0.3), (0.088, 0.4), (0.072, 0.5), (0.055, 0.6), (0.038, 0.69),
            (0.028, 0.7), (0.0, 0.7)]
    mats = ["Plastic", "Reflector", "Plastic", "Reflector", "Plastic", "Plastic", "Plastic", "Plastic"]
    lathe(mb, prof, None, n=14, mats=mats)
    return [finish(mb, "cone", 45)]


@prop("construction_barrier", road="front", kerb=None)
def b_construction_barrier():
    W.mat("Paint", h="#f0c41b", rough=0.45)
    W.mat("Rubber", h="#151515")
    W.mat("Metal", h="#9aa0a6", rough=0.4, metal=0.8)
    W.mat("Emissive", h="#ffcf80", emit="#ff9a10", es=6.0)
    mb = MB()
    L = 1.6
    # A-frame legs (square tube) at both ends
    for sx in (-1, 1):
        x = sx * (L / 2 - 0.05)
        for sy in (-1, 1):
            mb.beam((x, sy * 0.32, 0.02), (x, 0, 1.0), 0.04, 0.04, "Metal")
        mb.beam((x, -0.2, 0.35), (x, 0.2, 0.35), 0.03, 0.03, "Metal")
        for sy in (-1, 1):
            mb.box(x - 0.05, x + 0.05, sy * 0.32 - 0.06, sy * 0.32 + 0.06, 0, 0.03, "Rubber")
    # two striped boards
    for zc in (0.86, 0.56):
        h = 0.2
        y0, y1 = -0.025, 0.025
        mb.box(-L / 2, L / 2, y0, y1, zc - h / 2, zc + h / 2, "Paint", skip=("-y", "+y"))
        # diagonal stripes on both faces
        stripe = 0.16
        n = int(L / stripe) + 2
        for face_y, sgn in ((y0, -1), (y1, 1)):
            for k in range(-1, n):
                xa = -L / 2 + k * stripe
                pts = []
                # parallelogram clipped to board: bottom from xa to xa+stripe, top shifted by h
                b0, b1 = xa, xa + stripe
                t0, t1 = xa + h, xa + stripe + h
                clip = lambda v: max(-L / 2, min(L / 2, v))
                quad = [(clip(b0), zc - h / 2), (clip(b1), zc - h / 2), (clip(t1), zc + h / 2), (clip(t0), zc + h / 2)]
                if abs(quad[1][0] - quad[0][0]) < 1e-4 and abs(quad[2][0] - quad[3][0]) < 1e-4:
                    continue
                m = "Rubber" if k % 2 else "Paint"
                ps = [V((x, face_y, z)) for x, z in quad]
                if sgn < 0:
                    mb.face(ps, m)
                else:
                    mb.face(ps[::-1], m)
    # warning lamp on top centre
    lathe(mb, [(0, 0.96), (0.05, 0.96), (0.05, 1.0), (0, 1.0)], "Rubber", n=10)
    lathe(mb, [(0, 1.0), (0.075, 1.0), (0.075, 1.04), (0.07, 1.1), (0.05, 1.13), (0, 1.14)], "Emissive", n=12)
    mb.beam((0, 0, 0.96), (0, 0, 0.73), 0.03, 0.03, "Metal")
    return [finish(mb, "construction_barrier", 40), W.anchor("lamp", V((0, 0, 1.07)), normal=(0, -1, 0), size=0.15)]


@prop("manhole", road="any", kerb=None)
def b_manhole():
    W.mat("Metal", h="#2d2d2f", rough=0.4, metal=0.7)
    mb = MB()
    r, n, h = 0.32, 24, 0.012
    disc(mb, V((0, 0, h)), r, (0, 0, 1), "Metal", n=n, uv01=True)
    # bevelled rim
    lathe(mb, [(r + 0.025, 0.0), (r, h)], "Metal", n=n)
    return [finish(mb, "manhole", 60)]


@prop("post_delineator", road="front", kerb=0.3)
def b_post_delineator():
    W.mat("Paint", h="#ecebe6", rough=0.4)
    W.mat("Reflector", h="#ffb21a", rough=0.15, emit="#ff9a10", es=0.0)
    W.mat("Trim")
    mb = MB()
    lathe(mb, [(0, 0), (0.03, 0), (0.03, 1.05), (0.0, 1.06)], "Paint", n=8)
    # reflector heads facing both ways along the road (+-X)
    for sx in (-1, 1):
        lathe(mb, [(0, -0.012), (0.06, -0.012), (0.06, 0.012), (0, 0.012)], "Trim", n=14,
              M=Matrix.Translation(V((sx * 0.04, 0, 1.0))) @ Matrix.Rotation(math.pi / 2, 4, "Y"))
        disc(mb, V((sx * 0.053, 0, 1.0)), 0.05, (sx, 0, 0), "Reflector", n=14)
    mb.box(-0.025, 0.025, -0.02, 0.02, 0.96, 1.04, "Paint")
    return [finish(mb, "post_delineator", 40)]


@prop("post_flex", road="any", kerb=None)
def b_post_flex():
    W.mat("Plastic", h="#ff6a10", rough=0.5)
    W.mat("Reflector", h="#f4f4f0", rough=0.2)
    W.mat("Rubber", h="#161616")
    mb = MB()
    lathe(mb, [(0, 0), (0.15, 0), (0.15, 0.025), (0.11, 0.045), (0, 0.045)], "Rubber", n=14)
    prof = [(0.04, 0.045), (0.04, 0.55), (0.04, 0.6), (0.04, 0.66), (0.04, 0.71), (0.036, 0.8), (0.0, 0.8)]
    lathe(mb, prof, None, n=10, mats=["Plastic", "Reflector", "Plastic", "Reflector", "Plastic", "Plastic"])
    return [finish(mb, "post_flex", 45)]


@prop("bollard", road="front", kerb=0.3)
def b_bollard():
    W.mat("Metal", h="#4c5056", rough=0.35, metal=0.85)
    W.mat("Reflector", h="#f4f4f0", rough=0.2)
    mb = MB()
    prof = [(0, 0), (0.1, 0), (0.1, 0.03), (0.07, 0.05), (0.068, 0.7), (0.068, 0.76), (0.068, 0.8), (0.06, 0.86),
            (0.04, 0.89), (0.0, 0.9)]
    lathe(mb, prof, None, n=12, mats=["Metal", "Metal", "Metal", "Metal", "Reflector", "Metal", "Metal", "Metal", "Metal"])
    return [finish(mb, "bollard", 40)]


# --------------------------------------------------------------------------------------
# Tree in planter
# --------------------------------------------------------------------------------------
@prop("tree_planter", road="front", kerb=0.8)
def b_tree():
    W.mat("Concrete", h="#9d9990")
    W.mat("Metal", h="#3a3c40", rough=0.5, metal=0.8)
    W.mat("Soil", h="#2b241f")
    W.mat("Bark", h="#4a4038", rough=0.9)
    W.mat("Foliage", h="#3d5a2c", rough=0.75)
    mb = MB()
    rng = random.Random(11)
    # planter: square kerb ring + soil + grate frame
    s, t, hgt = 0.75, 0.12, 0.25
    for (a0, a1, b0, b1) in ((-s, s, -s, -s + t), (-s, s, s - t, s), (-s, -s + t, -s + t, s - t), (s - t, s, -s + t, s - t)):
        mb.box(a0, a1, b0, b1, 0, hgt, "Concrete")
    mb.box(-s + t, s - t, -s + t, s - t, 0, hgt - 0.08, "Soil", skip=("-z", "-x", "+x", "-y", "+y"))
    # grate bars
    for k in range(7):
        x = -s + t + (k + 0.5) * (2 * (s - t)) / 7
        if abs(x) < 0.16:
            continue
        mb.box(x - 0.015, x + 0.015, -s + t, s - t, hgt - 0.05, hgt - 0.02, "Metal")
    # trunk + main branches (vase form: zelkova-like)
    trunk = [V((0, 0, hgt - 0.08)), V((0.02, 0.01, 1.2)), V((0.04, -0.02, 2.3)), V((0.03, 0.0, 2.7))]
    sweep(mb, trunk, 0.13, "Bark", n=8, r_end=0.09, caps=True)
    tips = []
    nb = 5
    for b in range(nb):
        a = TAU * b / nb + rng.uniform(-0.3, 0.3)
        out = V((math.cos(a), math.sin(a), 0))
        p0 = V((0.03, 0, 2.5 + rng.uniform(-0.1, 0.15)))
        p1 = p0 + out * 0.5 + V((0, 0, 1.2))
        p2 = p0 + out * rng.uniform(1.1, 1.5) + V((0, 0, rng.uniform(2.6, 3.2)))
        sweep(mb, [p0, p1, p2], 0.075, "Bark", n=6, r_end=0.03, caps=False)
        tips.append(p2)
    # canopy: clustered, jittered low-poly blobs
    def blob(c, r):
        bm = bmesh.new()
        bmesh.ops.create_icosphere(bm, subdivisions=2, radius=1.0)
        for v in bm.verts:
            j = 1.0 + rng.uniform(-0.18, 0.18)
            v.co = V((v.co.x * r * j, v.co.y * r * j, v.co.z * r * 0.78 * j)) + V(c)
            if v.co.z < c[2] - r * 0.3:
                v.co.z = c[2] - r * 0.3 - (c[2] - r * 0.3 - v.co.z) * 0.5   # flatter underside
        bm_into(mb, bm, "Foliage")
        bm.free()
    for p in tips:
        blob(p + V((0, 0, 0.25)), rng.uniform(0.95, 1.15))
    centre = V((0.0, 0.0, 5.4))
    for k in range(10):
        a = TAU * k / 10 + rng.uniform(-0.25, 0.25)
        el = rng.uniform(-0.15, 0.75)
        d = V((math.cos(a) * math.cos(el) * 2.1, math.sin(a) * math.cos(el) * 2.1, math.sin(el) * 1.3))
        blob(centre + d, rng.uniform(0.75, 1.0))
    blob(centre + V((0.2, -0.1, 0.4)), 1.5)
    o = finish(mb, "tree_planter", 50)
    return [o]


# --------------------------------------------------------------------------------------
# Highway direction gantry
# --------------------------------------------------------------------------------------
@prop("gantry", road="spans", kerb=None)
def b_gantry():
    W.mat("Paint", h="#9ea6ab", rough=0.4, metal=0.6)
    W.mat("Metal", h="#70757b", rough=0.45, metal=0.85)
    W.mat("Trim", h="#25272b")
    W.mat("Concrete", h="#8f8c85")
    W.mat("Emissive", h="#ffffff", emit="#f2f7ff", es=4.0)
    W.mat("SignPanel")
    mb = MB()
    hx = 9.2
    zb, zt = 6.5, 7.7
    yf, yk = -0.5, 0.5
    # columns: tapered tubes on concrete footings
    for sx in (-1, 1):
        x = sx * hx
        mb.box(x - 0.7, x + 0.7, -0.9, 0.9, 0, 0.5, "Concrete")
        for yy in (yf, yk):
            lathe(mb, [(0, 0.5), (0.24, 0.5), (0.22, zt + 0.25), (0, zt + 0.25)], "Paint", n=10,
                  M=Matrix.Translation(V((x, yy, 0))))
        # column bracing between the two tubes
        for z0 in (1.2, 3.0, 4.8):
            tube(mb, (x, yf, z0), (x, yk, z0 + 1.5), 0.06, "Paint", n=6, caps=False)
            tube(mb, (x, yf, z0 + 1.5), (x, yk, z0 + 1.5), 0.06, "Paint", n=6, caps=False)
        tube(mb, (x, yf, zt + 0.1), (x, yk, zt + 0.1), 0.08, "Paint", n=6, caps=False)
    # truss: 4 chords + verticals + diagonals (front/back), top/bottom laterals
    for yy in (yf, yk):
        for zz in (zb, zt):
            tube(mb, (-hx, yy, zz), (hx, yy, zz), 0.11, "Paint", n=8, caps=False)
    npanel = 12
    for k in range(npanel + 1):
        x = -hx + 2 * hx * k / npanel
        for yy in (yf, yk):
            tube(mb, (x, yy, zb), (x, yy, zt), 0.05, "Paint", n=5, caps=False)
        tube(mb, (x, yf, zt), (x, yk, zt), 0.04, "Paint", n=5, caps=False)
        if k < npanel:
            xn = -hx + 2 * hx * (k + 1) / npanel
            for yy in (yf, yk):
                if k % 2 == 0:
                    tube(mb, (x, yy, zb), (xn, yy, zt), 0.045, "Paint", n=5, caps=False)
                else:
                    tube(mb, (x, yy, zt), (xn, yy, zb), 0.045, "Paint", n=5, caps=False)
    # signs hanging in front of the truss (faces -Y), blank SignPanel faces
    signs = []
    ys = yf - 0.45
    for k, (cx, w) in enumerate(((-5.4, 4.6), (0.2, 5.4), (5.6, 3.8))):
        h = 2.5
        cz = 5.25 + h / 2
        c = sign_box(mb, cx, ys, cz, w, h, 0.14, normal_y=-1, frame_m="Trim", back_m="Metal", border=0.05)
        # brackets to the truss
        for dx in (-w / 3, w / 3):
            mb.box(cx + dx - 0.05, cx + dx + 0.05, ys + 0.07, yf, zb - 0.05, zb + 0.05, "Metal")
            mb.box(cx + dx - 0.05, cx + dx + 0.05, ys + 0.07, yf, zt - 0.05, zt + 0.05, "Metal")
        signs.append(("sign_%d" % k, c, w, h))
    # maintenance catwalk under the signs + rail
    cw0, cw1 = -hx + 0.6, hx - 0.6
    mb.box(cw0, cw1, ys - 0.1, yf + 0.1, 5.05, 5.12, "Metal")
    for z in (5.6, 6.1):
        tube(mb, (cw0, ys - 0.85 + 0.75, z), (cw1, ys - 0.85 + 0.75, z), 0.02, "Metal", n=4, caps=False)
    # sign lights: arms forward with up-facing lamp heads
    lights = []
    for k, (cx, w) in enumerate(((-5.4, 4.6), (0.2, 5.4), (5.6, 3.8))):
        for dx in ((-w / 4, w / 4) if w > 4 else (0.0,)):
            x = cx + dx
            tube(mb, (x, ys + 0.05, 5.1), (x, ys - 0.9, 5.05), 0.025, "Metal", n=5, caps=False)
            mb.box(x - 0.2, x + 0.2, ys - 1.05, ys - 0.8, 4.95, 5.08, "Metal", mats={"+z": "Emissive"})
            lights.append(("light_sign_%d" % len(lights), V((x, ys - 0.92, 5.1))))
    o = finish(mb, "gantry", 40)
    objs = [o]
    for nm, c, w, h in signs:
        objs.append(W.anchor(nm, c, normal=(0, -1, 0), extras={"w": w, "h": h}))
    for nm, p in lights:
        # spot aimed up at the sign face: Godot -Z = up -> +Z down
        objs.append(W.anchor(nm, p, normal=(0, 0, -1), size=0.2))
    return objs


# --------------------------------------------------------------------------------------
# Containers
# --------------------------------------------------------------------------------------
def _corrugated(mb, axis_pts, z0, z1, outward, depth, pitch, m):
    """Trapezoid corrugated wall along a straight run from a to b (plan), bulging `outward`."""
    a, b = V((axis_pts[0][0], axis_pts[0][1], 0)), V((axis_pts[1][0], axis_pts[1][1], 0))
    d = (b - a)
    L = d.length
    d.normalize()
    n = V(outward).normalized()
    k = max(1, int(round(L / pitch)))
    p = L / k
    prof = []
    for i in range(k):
        s = i * p
        prof += [(s, 0.0), (s + p * 0.1, depth), (s + p * 0.4, depth), (s + p * 0.5, 0.0)]
    prof.append((L, 0.0))
    for (s0, o0), (s1, o1) in zip(prof[:-1], prof[1:]):
        p0 = a + d * s0 + n * o0
        p1 = a + d * s1 + n * o1
        q = [V((p0.x, p0.y, z0)), V((p1.x, p1.y, z0)), V((p1.x, p1.y, z1)), V((p0.x, p0.y, z1))]
        nn = W.newell(q)
        if nn.dot(n) < 0:
            q = q[::-1]
        mb.face(q, m)


def container(L, colour, name):
    W.mat("Paint", h=colour, rough=0.6, metal=0.25)
    W.mat("Metal", h="#8c9095", rough=0.45, metal=0.85)
    W.mat("Trim", h="#1e1f22", rough=0.8)
    mb = MB()
    Wd, H = 2.438, 2.591
    hx, hy = L / 2, Wd / 2
    cp = 0.16          # corner post / rail size
    dep = 0.036
    # long walls (corrugated), recessed by dep so ribs stay inside the frame envelope
    _corrugated(mb, ((-hx + cp, -hy + dep), (hx - cp, -hy + dep)), 0.16, H - 0.12, (0, -1, 0), dep, 0.278, "Paint")
    _corrugated(mb, ((hx - cp, hy - dep), (-hx + cp, hy - dep)), 0.16, H - 0.12, (0, 1, 0), dep, 0.278, "Paint")
    # front end wall (-X) corrugated
    _corrugated(mb, ((-hx + dep, hy - cp), (-hx + dep, -hy + cp)), 0.16, H - 0.12, (-1, 0, 0), dep, 0.3, "Paint")
    # roof + floor
    mb.box(-hx + 0.02, hx - 0.02, -hy + 0.02, hy - 0.02, H - 0.04, H - 0.01, "Paint", skip=("-z",))
    mb.box(-hx, hx, -hy, hy, 0.0, 0.03, "Trim", skip=("+z",))
    # rails and corner posts
    for sy in (-1, 1):
        y0, y1 = sorted((sy * hy, sy * (hy - 0.12)))
        mb.box(-hx, hx, y0, y1, 0.0, 0.16, "Paint")
        mb.box(-hx, hx, y0, y1, H - 0.12, H, "Paint")
    for sx in (-1, 1):
        x0, x1 = sorted((sx * hx, sx * (hx - 0.12)))
        mb.box(x0, x1, -hy, hy, 0.0, 0.16, "Paint")
        mb.box(x0, x1, -hy, hy, H - 0.12, H, "Paint")
        for sy in (-1, 1):
            y0, y1 = sorted((sy * hy, sy * (hy - cp)))
            mb.box(x0, x1, y0, y1, 0.16, H - 0.12, "Paint")
            # corner castings (slightly proud)
            for z0, z1 in ((0.0, 0.118), (H - 0.118, H)):
                xa, xb = sorted((sx * (hx + 0.004), sx * (hx - 0.178)))
                ya, yb = sorted((sy * (hy + 0.004), sy * (hy - 0.162)))
                mb.box(xa, xb, ya, yb, z0 - (0.002 if z0 == 0 else 0), z1 + (0.004 if z1 == H else 0), "Metal")
    # door end (+X): two leaves, ribs, locking bars, hinges
    xd = hx - 0.02
    mb.box(hx - 0.06, xd, -hy + cp, hy - cp, 0.16, H - 0.12, "Paint")
    mb.box(xd, xd + 0.004, -0.008, 0.008, 0.16, H - 0.12, "Trim")
    for leaf in (-1, 1):
        ya, yb = (-hy + cp, -0.01) if leaf < 0 else (0.01, hy - cp)
        for k in range(4):
            z = 0.45 + k * 0.55
            mb.box(xd, xd + 0.018, ya + 0.05, yb - 0.05, z, z + 0.09, "Paint")
        for frac in (0.25, 0.72):
            y = ya + (yb - ya) * frac
            sweep(mb, [(xd + 0.045, y, 0.2), (xd + 0.045, y, H - 0.16)], 0.016, "Metal", n=6)
            for zz in (0.2, H - 0.18):
                mb.box(xd, xd + 0.06, y - 0.04, y + 0.04, zz - 0.04, zz + 0.04, "Metal")
            mb.box(xd + 0.02, xd + 0.08, min(y - 0.015, y - 0.12 * leaf), max(y - 0.015, y - 0.12 * leaf), 1.15, 1.19, "Metal")
        yh = (-hy + cp + 0.02) if leaf < 0 else (hy - cp - 0.02)
        for z in (0.45, 1.2, 1.95):
            mb.box(xd, xd + 0.03, yh - 0.05, yh + 0.05, z, z + 0.14, "Metal")
    o = finish(mb, name, 30)
    return [o]


@prop("container_20", road="any", kerb=None)
def b_container_20():
    return container(6.058, "#a8432f", "container_20")


@prop("container_40", road="any", kerb=None)
def b_container_40():
    return container(12.192, "#2f5f8f", "container_40")


# --------------------------------------------------------------------------------------
# Ship-to-shore gantry crane
# --------------------------------------------------------------------------------------
@prop("harbor_crane", road="water_front", kerb=None)
def b_crane():
    W.mat("Paint", h="#c83a2c", rough=0.5, metal=0.3)
    W.mat("FacadeAlt", h="#e6e4de", rough=0.55)          # white secondary paint
    W.mat("Metal", h="#5a5e64", rough=0.5, metal=0.8)
    W.mat("Trim", h="#1c1d20")
    W.mat("Glass", h="#20303a", rough=0.05, alpha=0.6)
    W.mat("LightRed")
    W.mat("Emissive", h="#ffffff", emit="#fff6e8", es=6.0)
    mb = MB()
    gx = 9.0              # half spacing of legs along the quay (X)
    gy = 15.25            # half rail gauge (Y); waterside = -Y
    zp = 40.0             # portal top
    zg0, zg1 = 41.0, 44.0  # girder/boom box
    out_y = -gy - 50.0    # boom tip
    back_y = gy + 16.0    # backreach end
    # bogies + legs
    for sx in (-1, 1):
        for sy in (-1, 1):
            x, y = sx * gx, sy * gy
            mb.box(x - 3.2, x + 3.2, y - 0.6, y + 0.6, 0.9, 2.2, "Paint")
            for k in range(4):
                xw = x - 2.4 + k * 1.6
                lathe(mb, [(0, -0.3), (0.45, -0.3), (0.45, 0.3), (0, 0.3)], "Metal", n=8,
                      M=Matrix.Translation(V((xw, y, 0.45))) @ Matrix.Rotation(math.pi / 2, 4, "X"))
            mb.box(x - 0.7, x + 0.7, y - 0.7, y + 0.7, 2.2, zp, "Paint")
    # sill / portal beams along X (between leg pairs) and along Y (each side)
    for sy in (-1, 1):
        mb.box(-gx, gx, sy * gy - 0.8, sy * gy + 0.8, zp - 2.5, zp, "Paint")
    for sx in (-1, 1):
        mb.box(sx * gx - 0.6, sx * gx + 0.6, -gy, gy, 12.0, 13.6, "Paint")
        mb.box(sx * gx - 0.6, sx * gx + 0.6, -gy, gy, zp - 2.0, zp, "Paint")
        # diagonal brace in the side frame
        mb.beam((sx * gx, -gy + 0.6, 13.6), (sx * gx, gy - 0.6, zp - 2.0), 0.6, 0.6, "Paint")
    # girders (landside, fixed) and boom (waterside), twin boxes at x = +-gx
    hinge_y = -gy - 1.0
    for sx in (-1, 1):
        x = sx * gx
        mb.box(x - 0.8, x + 0.8, hinge_y, back_y, zg0, zg1, "Paint")
        mb.box(x - 0.7, x + 0.7, out_y, hinge_y - 0.15, zg0 + 0.2, zg1 - 0.2, "Paint")
        # boom underside rail + walkway rail
        mb.box(x - 0.9, x + 0.9, out_y, back_y, zg1, zg1 + 0.08, "Metal")
    # cross beams between girders/boom
    for y in (back_y - 0.6, gy, 0.0, -gy, -gy - 15.0, -gy - 30.0, out_y + 0.8):
        mb.box(-gx, gx, y - 0.5, y + 0.5, zg1 - 1.2, zg1, "Paint")
    # boom tip frame
    mb.box(-gx - 0.8, gx + 0.8, out_y - 0.6, out_y + 0.4, zg0, zg1 + 1.5, "Paint")
    # A-frame: from the portal tops up to the apex, white secondary paint
    apex_z = 78.0
    apex_y = -gy + 3.0
    for sx in (-1, 1):
        x = sx * gx
        mb.beam((x, -gy, zg1), (x * 0.3, apex_y, apex_z), 1.1, 1.1, "FacadeAlt")
        mb.beam((x, gy - 2.0, zg1), (x * 0.3, apex_y, apex_z), 1.0, 1.0, "FacadeAlt")
    mb.box(-gx * 0.3 - 0.8, gx * 0.3 + 0.8, apex_y - 0.9, apex_y + 0.9, apex_z - 1.2, apex_z + 0.6, "FacadeAlt")
    mb.box(-gx * 0.3, gx * 0.3, apex_y - 0.6, apex_y + 0.6, apex_z - 12.0, apex_z - 11.0, "FacadeAlt")
    # forestays to the boom (two per side) and backstays to the girder end
    for sx in (-1, 1):
        x = sx * gx
        for yy in (-gy - 22.0, out_y + 6.0):
            mb.beam((x * 0.3, apex_y, apex_z - 0.6), (x, yy, zg1 + 0.4), 0.35, 0.35, "FacadeAlt")
        mb.beam((x * 0.3, apex_y, apex_z - 0.6), (x, back_y - 6.0, zg1 + 0.4), 0.5, 0.5, "FacadeAlt")
    # machinery house on the backreach
    mh_y0, mh_y1 = gy + 4.0, back_y - 1.0
    mb.box(-gx + 0.5, gx - 0.5, mh_y0, mh_y1, zg1 + 0.08, zg1 + 6.0, "FacadeAlt")
    mb.box(-gx + 0.3, gx - 0.3, mh_y0 - 0.2, mh_y1 + 0.2, zg1 + 6.0, zg1 + 6.4, "Paint")
    # trolley + hanging operator cab (empty, tinted) + spreader on ropes
    ty = -gy - 12.0
    mb.box(-gx + 0.6, gx - 0.6, ty - 3.0, ty + 3.0, zg0 - 1.6, zg0, "Metal")
    cx = gx - 3.0
    mb.box(cx - 1.4, cx + 1.4, ty - 1.4, ty + 1.4, zg0 - 4.6, zg0 - 1.6, "FacadeAlt", mats={"-y": "Glass", "-z": "Glass", "+x": "Glass"})
    sz = 24.0
    mb.box(-6.1, 6.1, ty - 1.25, ty + 1.25, sz, sz + 0.7, "Paint")
    mb.box(-1.5, 1.5, ty - 1.0, ty + 1.0, sz + 0.7, sz + 1.6, "Metal")
    for sx in (-1, 1):
        for sy in (-1, 1):
            mb.beam((sx * 1.2, ty + sy * 0.8, sz + 1.6), (sx * 2.4, ty + sy * 1.6, zg0 - 1.6), 0.08, 0.08, "Metal")
    # stairs tower (abstract) on a landside leg + walkways rails along the girder sides
    mb.box(gx + 0.7, gx + 2.2, gy - 0.9, gy + 0.9, 2.2, zp - 2.5, "FacadeAlt", skip=("-x",))
    for z in range(4, 37, 4):
        mb.box(gx + 0.7, gx + 2.6, gy - 1.1, gy + 1.1, z, z + 0.12, "Paint", skip=("-x",))
    # lights: red warning on apex, boom tip, machinery house corners; floods under the boom/girder
    reds = [("light_red_apex", V((0, apex_y, apex_z + 0.6))),
            ("light_red_tip_L", V((gx + 0.8, out_y - 0.6, zg1 + 1.5))),
            ("light_red_tip_R", V((-gx - 0.8, out_y - 0.6, zg1 + 1.5))),
            ("light_red_mh_L", V((gx - 0.3, mh_y1 + 0.2, zg1 + 6.4))),
            ("light_red_mh_R", V((-gx + 0.3, mh_y1 + 0.2, zg1 + 6.4)))]
    for nm, p in reds:
        mb.box(p.x - 0.25, p.x + 0.25, p.y - 0.25, p.y + 0.25, p.z, p.z + 0.4, "LightRed")
    floods = []
    for k, y in enumerate((-gy - 40.0, -gy - 25.0, -gy - 8.0, 0.0, gy)):
        for sx in (-1, 1):
            p = V((sx * (gx - 1.2), y, zg0 - 0.4))
            mb.box(p.x - 0.4, p.x + 0.4, p.y - 0.3, p.y + 0.3, p.z, zg0, "Metal", mats={"-z": "Emissive"})
            floods.append(("light_white_%d" % len(floods), p + V((0, 0, -0.02))))
    o = finish(mb, "harbor_crane", 30)
    objs = [o]
    for nm, p in reds:
        objs.append(W.anchor(nm, p + V((0, 0, 0.2)), normal=(0, -1, 0), size=1.0))
    for nm, p in floods:
        objs.append(W.anchor(nm, p, normal=(0, 0, 1), size=1.0))
    return objs


# --------------------------------------------------------------------------------------
# Build / export / manifest
# --------------------------------------------------------------------------------------
def build_one(pid):
    objs = PROPS[pid]()
    return objs


def export_one(pid):
    W.reset()
    objs = build_one(pid)
    path = os.path.join(OUT, pid + ".glb")
    W.export_glb(path, objs)
    lo, hi = W.bounds(objs)
    tris = sum(W.tri_count(o) for o in objs if o.type == "MESH")
    info = INFO[pid]
    ent = {"file": "res://assets/world/props/%s.glb" % pid,
           "size_xyz": [round(hi.x - lo.x, 3), round(hi.z - lo.z, 3), round(hi.y - lo.y, 3)],
           "aabb_min": W.to_godot((lo.x, hi.y, lo.z)), "aabb_max": W.to_godot((hi.x, lo.y, hi.z)),
           "height": round(hi.z, 3), "tris": tris, "road": info.get("road"), "kerb_offset": info.get("kerb"),
           "nodes": W.describe(objs)}
    print("[prop] %-26s tris %6d  size %.2f x %.2f x %.2f (W x H x D)" % (pid, tris, hi.x - lo.x, hi.z - lo.z, hi.y - lo.y))
    return pid, ent


def build_all(only=None, render_dir=None, export=True):
    ids = [p for p in PROPS if not only or p in only]
    entries = {}
    if export:
        for pid in ids:
            k, e = export_one(pid)
            entries[k] = e
        W.write_manifest(MANIFEST, "props", entries)
    if render_dir:
        import props_preview
        props_preview.render_all(render_dir)
    return entries


def main():
    only = W.arg("--only")
    only = set(only.split(",")) if isinstance(only, str) else None
    rd = W.arg("--render")
    build_all(only, rd if isinstance(rd, str) else None, export=not W.arg("--no-export"))


if __name__ == "__main__":
    main()
