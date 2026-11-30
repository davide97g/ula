"""Procedural NPC traffic vehicles for Neon Run (Blender 5.x, headless only).

    blender -b --python tools/blender/traffic/build_traffic.py                          # all types
    blender -b --python tools/blender/traffic/build_traffic.py -- --only taxi,bus       # some types
    blender -b --python tools/blender/traffic/build_traffic.py -- --render <dir>        # + previews

Exports assets/traffic/<id>/<id>.glb and assets/traffic/traffic_manifest.json.
Contract: docs/world-assets.md ("Traffic vehicles"). Same frame as docs/car-contract.md:
Blender front -Y / left +X / Z up -> Godot front +Z / left +X / Y up; origin on the ground midway
between the front and the rearmost axle. All designs are original: no badges, logos or text,
no occupants (tinted glass, empty dark cabin).
"""

import math
import os
import sys

import bpy
from mathutils import Matrix, Vector

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import vkit  # noqa: E402
from vkit import kit, lamp, rr_panel, side_panel, poly_panel, glass_overlay, side_glass_overlay  # noqa: E402
import wkit  # noqa: E402

ROOT = wkit.ROOT
V = Vector
OUT = os.path.join(ROOT, "assets", "traffic")
MANIFEST = os.path.join(OUT, "traffic_manifest.json")


class Veh:
    def __init__(self, vid, colors):
        self.id = vid
        self.colors = colors              # export colours: Paint, Livery, Plate
        self.acc = kit.Acc()
        self.parts = []
        self.empties = []
        self.wheel_nodes = []
        self.info = {}
        self.objs = []
        self.shear = None

    def add(self, *objs):
        for o in objs:
            if isinstance(o, (list, tuple)):
                self.add(*o)
            elif o is not None:
                self.parts.append(o)

    def empty(self, name, loc, normal=(0, -1, 0)):
        e = wkit.anchor(name, loc, normal, size=0.1)
        self.empties.append(e)
        return e

    def wheels(self, R, rr, tw, style, axles, dual_gap=None, steps=24):
        """axles: list of (tag, y, half_track, dual?) e.g. ('F', -1.35, 0.73, False)."""
        meshes = {}
        for tag, y, ht, dual in axles:
            key = (dual,)
            if key not in meshes:
                o = vkit.wheel_mesh("_w_%s_%s" % (self.id, "d" if dual else "s"), R, rr, tw, style, steps=steps,
                                    dual_gap=dual_gap if dual else None)
                left = o.data
                bpy.data.objects.remove(o)
                left.name = "%s_wheel%s_L" % (self.id, "_dual" if dual else "")
                right = vkit.mirrored_mesh(left, "%s_wheel%s_R" % (self.id, "_dual" if dual else ""))
                meshes[key] = (left, right)
            left, right = meshes[key]
            for side, sx in (("L", 1), ("R", -1)):
                nm = "wheel_%s%s" % (tag, side)
                e = wkit.anchor(nm, (sx * ht, y, R), (0, -1, 0), size=0.2)
                m = bpy.data.objects.new(nm + "_mesh", left if sx > 0 else right)
                bpy.context.scene.collection.objects.link(m)
                m.parent = e
                m.matrix_parent_inverse = Matrix.Identity(4)
                m.matrix_basis = Matrix.Identity(4)
                self.empties.append(e)
                self.wheel_nodes.append(m)

    def finish(self):
        shell = self.acc.build(sharp_deg=35.0)["body"]
        if self.shear:
            # lean the cab back: y += k * (z - z0) (shell + cab details), the wheel arch stays put
            k, z0, names = self.shear
            M = Matrix(((1, 0, 0, 0), (0, 1, k, -k * z0), (0, 0, 1, 0), (0, 0, 0, 1)))
            for o in [shell] + [p for p in self.parts if p.name in names]:
                o.data.transform(M)
        print("[%s] shell %d details %d wheels %d" % (self.id, kit.tri_count(shell), sum(kit.tri_count(p) for p in self.parts),
                                                  sum(kit.tri_count(w) for w in self.wheel_nodes)))
        body = kit.join([shell] + self.parts, "body")
        body.data.name = "%s_body" % self.id
        for e in self.empties:          # detail parts may have held the name while the empty was made
            base = e.name.split(".")[0]
            if base != e.name and bpy.data.objects.get(base) is None:
                e.name = base
        self.body = body
        self.objs = [body] + self.empties + self.wheel_nodes
        return body


# --------------------------------------------------------------------------------------
# Shared detail builders
# --------------------------------------------------------------------------------------
def door_mirror(v, x, y, z, s=1.0, arm=0.06):
    out = []
    for sx in (1, -1):
        out.append(kit.box("mir_arm", (0.08 * s, 0.03 * s, 0.03 * s), (sx * (x + 0.03 * s), y, z), "Trim"))
        out.append(kit.box("mir", (0.07 * s, 0.11 * s, 0.13 * s), (sx * (x + arm + 0.05 * s), y + 0.01, z + 0.04 * s), "Paint",
                           bev=0.02 * s, segs=2))
        out.append(kit.box("mir_g", (0.055 * s, 0.006, 0.1 * s), (sx * (x + arm + 0.05 * s), y + 0.01 + 0.057 * s, z + 0.04 * s), "Chrome"))
    v.add(out)


def handles(v, shell, ys, z, m="Chrome", L=0.11):
    for y in ys:
        x = shell.side_x(y, z)
        for sx in (1, -1):
            v.add(kit.box("handle", (0.012, L, 0.024), (sx * (x + 0.004), y, z), m, bev=0.005, segs=1))


def wipers(v, pts):
    for a, b in pts:
        v.add(kit.beam("wiper", a, b, 0.016, 0.012, "Trim"))


def plate(v, y, z, facing, w=0.33, h=0.165):
    v.add(rr_panel("plate_fr", 0, y + facing * 0.004, z, w + 0.02, h + 0.02, 0.012, 0.006, facing, "Trim"))
    v.add(rr_panel("plate", 0, y + facing * 0.009, z, w, h, 0.01, 0.006, facing, "Plate"))


def seats(v, rows, zf, zt, depth=0.1, bev=0.02):
    """rows: list of (y, [(x, w), ...]); seat backs from zf to zt (+ headrests)."""
    for y, cols in rows:
        for x, w in cols:
            v.add(kit.box("seat", (w, depth, zt - zf), (x, y, (zf + zt) / 2), "Interior", bev=bev, segs=1))
            v.add(kit.box("seat_c", (w, 0.42, 0.12), (x, y - 0.24, zf + 0.06), "Interior"))
            if w < 0.7:
                v.add(kit.box("head", (w * 0.55, 0.08, 0.14), (x, y + 0.01, zt + 0.1), "Interior", bev=bev, segs=1))


def dash(v, y0, y1, w, z0, z1, wheel_x=-0.38):
    v.add(kit.box("dash", (w, y1 - y0, z1 - z0), (0, (y0 + y1) / 2, (z0 + z1) / 2), "Interior"))
    if wheel_x is not None:
        ring = []
        for k in range(13):
            a = 2 * math.pi * k / 12
            ring.append((wheel_x + 0.17 * math.cos(a), y1 + 0.12 + 0.17 * math.sin(a) * 0.45, z1 + 0.05 + 0.17 * math.sin(a) * 0.9))
        v.add(kit.tube("steer", ring, 0.018, "Interior", res=1))


def side_lamp(v, x, y, z, m, l=0.06, h=0.03):
    for sx in (1, -1):
        v.add(side_panel("slamp", sx * x, y, z, l, h, 0.01, 0.008, sx, m))


# --------------------------------------------------------------------------------------
# Vehicles
# --------------------------------------------------------------------------------------
def build_taxi():
    v = Veh("taxi", {"Paint": "#e7c13d", "Livery": "#1f3a2d", "Plate": "#ecece4"})
    wb, R = 2.70, 0.305
    y0, y1 = -2.20, 2.40
    ht = 0.73
    S = dict(
        y0=y0, y1=y1, step=0.09,
        zb=[(y0, 0.30), (y0 + 0.25, 0.22), (-1.0, 0.20), (1.0, 0.20), (2.15, 0.24), (y1, 0.34)],
        zs=[(y0, 0.74), (y0 + 0.2, 0.79), (-1.2, 0.845), (-0.80, 0.88), (0.5, 0.915), (1.6, 0.955), (2.2, 0.975), (y1, 0.95)],
        zt=[(y0, 0.4), (-0.86, 0.80), (-0.80, 0.885), (-0.42, 1.22), (-0.05, 1.45), (0.25, 1.48), (0.95, 1.48),
            (1.30, 1.40), (1.62, 1.08), (1.74, 0.94), (y1, 0.5)],
        wb=[(y0, 0.80), (y0 + 0.5, 0.84), (-1.0, 0.85), (1.2, 0.85), (y1, 0.835)],
        ledge=0.045, tumble=0.16, rs=0.06, rsh=0.05, rr=0.09, crown=0.04, bulge=0.02, bulge_z=(0.62, 0.45),
        rp_f=0.12, rp_r=0.12, x_in=0.58,
        axles=[(-wb / 2, 0.37, R), (wb / 2, 0.37, R)],
        side_z=[0.34, 0.53, 0.55, 0.57, 0.66, 0.80],
        windows=[(-0.62, 0.41), (0.50, 1.22), (1.29, 1.50)],
        pillar_rules=[(0.41, 0.50, "Trim")],
        ws=[(-0.80, -0.05)], rw=[(1.05, 1.74)],
        rules=[(y0, y1, 0.0, 0.55, "Livery"), (y0, y1, 0.55, 0.57, "Chrome"),
               (-0.735, -0.727, 0.30, 1.0, "Trim"), (0.452, 0.460, 0.30, 1.0, "Trim"), (1.255, 1.263, 0.55, 1.0, "Trim"),
               (-1.0, 1.0, 0.30, 0.345, "Trim")],
        cap_f=[(0.0, 0.55, "Livery"), (0.55, 0.57, "Chrome")],
        cap_r=[(0.0, 0.55, "Livery"), (0.55, 0.57, "Chrome")],
    )
    sh = vkit.Shell(S)
    sh.build(v.acc)
    sh.build_liner(v.acc, -0.85, 1.75)
    # bumpers
    v.add(vkit.sweep("bump_f", vkit.end_path(sh, True, 0.035, 0.40), 0.27, 0.49, 0.12, "Trim", round_top=0.02))
    v.add(vkit.sweep("bump_r", vkit.end_path(sh, False, 0.035, 0.40), 0.30, 0.50, 0.12, "Trim", round_top=0.02))
    v.add(vkit.sweep("bump_f_strip", vkit.end_path(sh, True, 0.04, 0.30), 0.405, 0.425, 0.02, "Chrome"))
    v.add(vkit.sweep("bump_r_strip", vkit.end_path(sh, False, 0.04, 0.30), 0.425, 0.445, 0.02, "Chrome"))
    # front: square lamps, chrome-framed grille
    for sx in (1, -1):
        v.add(lamp("hl", sx * 0.53, y0, 0.645, 0.30, 0.13, 0.015, -1, "Headlight"))
        v.add(lamp("ind", sx * 0.53, y0, 0.545, 0.30, 0.04, 0.01, -1, "Headlight", depth=0.022))
    v.add(rr_panel("grille_fr", 0, y0, 0.625, 0.66, 0.16, 0.02, 0.022, -1, "Chrome"))
    v.add(rr_panel("grille", 0, y0, 0.625, 0.62, 0.125, 0.015, 0.026, -1, "Trim"))
    for k in range(4):
        v.add(rr_panel("grille_bar", 0, y0, 0.58 + k * 0.03, 0.60, 0.008, 0.003, 0.03, -1, "Chrome"))
    plate(v, y0 - 0.035, 0.37, -1)
    # rear
    for sx in (1, -1):
        v.add(lamp("tl", sx * 0.52, y1, 0.79, 0.34, 0.14, 0.015, 1, "Taillight"))
        v.add(lamp("rv", sx * 0.30, y1, 0.79, 0.10, 0.08, 0.01, 1, "Headlight", depth=0.022))
    v.add(rr_panel("trunk_trim", 0, y1, 0.79, 0.44, 0.06, 0.01, 0.012, 1, "Chrome"))
    plate(v, y1, 0.64, 1)
    # fender mirrors (period taxi detail), wipers, handles, antenna, roof lamp
    for sx in (1, -1):
        v.add(kit.beam("fm_stalk", (sx * 0.64, -1.78, 0.82), (sx * 0.67, -1.80, 0.97), 0.014, 0.014, "Trim"))
        v.add(kit.box("fm", (0.05, 0.08, 0.075), (sx * 0.675, -1.81, 0.995), "Trim", bev=0.015, segs=2))
        v.add(kit.box("fm_g", (0.04, 0.005, 0.06), (sx * 0.675, -1.768, 0.995), "Chrome"))
    door_mirror(v, 0.80, -0.55, 0.96, s=0.8, arm=0.03)
    wipers(v, [((0.05, -0.76, 0.905), (0.60, -0.70, 0.925)), ((-0.62, -0.76, 0.905), (-0.08, -0.70, 0.925))])
    handles(v, sh, [-0.05, 0.98], 0.80)
    v.add(kit.beam("antenna", (-0.35, 1.72, 0.98), (-0.35, 1.95, 1.55), 0.006, 0.006, "Trim"))
    zr = 1.48 + 0.04
    v.add(kit.box("lamp_base", (0.50, 0.20, 0.03), (0, 0.30, zr + 0.005), "Trim", bev=0.008, segs=1))
    shape = [(-0.22, 0.0), (0.22, 0.0), (0.20, 0.07), (0.13, 0.17), (0.05, 0.2), (-0.05, 0.2), (-0.13, 0.17), (-0.20, 0.07)]
    v.add(poly_panel("roof_lamp", [(x, z + zr + 0.02) for x, z in shape], 0.30 + 0.075, 0.15, -1, "Emissive"))
    v.add(rr_panel("roof_lamp_band", 0, 0.30 - 0.077, zr + 0.045, 0.44, 0.03, 0.005, 0.004, -1, "Livery"))
    v.add(rr_panel("roof_lamp_band_r", 0, 0.30 + 0.077, zr + 0.045, 0.44, 0.03, 0.005, 0.004, 1, "Livery"))
    v.empty("roof_lamp", (0, 0.30, zr + 0.12))
    # interior
    dash(v, -0.70, -0.45, 1.36, 0.78, 0.98)
    seats(v, [(0.20, [(0.36, 0.5), (-0.36, 0.5)]), (1.08, [(0.0, 1.30)])], 0.55, 1.12)
    # empties
    for sx, s in ((1, "L"), (-1, "R")):
        v.empty("headlight_" + s, (sx * 0.53, y0 - 0.03, 0.645))
        v.empty("taillight_" + s, (sx * 0.52, y1 + 0.03, 0.79), (0, 1, 0))
        v.empty("hazard_F" + s, (sx * 0.53, y0 - 0.025, 0.545))
        v.empty("hazard_R" + s, (sx * 0.66, y1 + 0.03, 0.79), (0, 1, 0))
    v.wheels(R, 0.19, 0.195, "cover", [("F", -wb / 2, ht, False), ("R", wb / 2, ht, False)])
    v.info = dict(body_width=1.700, wheelbase=wb, track=2 * ht, wheel_radius=R)
    return v


def build_hatch():
    v = Veh("hatch", {"Paint": "#a3202a", "Livery": "#202326", "Plate": "#ecece4"})
    wb, R = 2.45, 0.29
    y0, y1 = -2.01, 1.89
    ht = 0.72
    S = dict(
        y0=y0, y1=y1, step=0.085,
        zb=[(y0, 0.31), (y0 + 0.25, 0.22), (1.4, 0.22), (y1, 0.36)],
        zs=[(y0, 0.70), (y0 + 0.2, 0.78), (-0.95, 0.885), (0.3, 0.925), (1.4, 0.975), (y1, 0.99)],
        zt=[(y0, 0.4), (-0.98, 0.82), (-0.92, 0.90), (-0.5, 1.22), (-0.08, 1.44), (0.6, 1.47), (1.05, 1.455), (1.35, 1.39),
            (1.65, 1.25), (y1, 1.10)],
        wb=[(y0, 0.78), (y0 + 0.45, 0.825), (-0.8, 0.835), (1.0, 0.835), (y1, 0.81)],
        ledge=0.035, tumble=0.15, rs=0.07, rsh=0.06, rr=0.08, crown=0.035, bulge=0.025, bulge_z=(0.62, 0.42),
        rp_f=0.22, rp_r=0.12, x_in=0.58,
        axles=[(-wb / 2, 0.355, R), (wb / 2, 0.355, R)],
        side_z=[0.34, 0.46, 0.50, 0.70, 0.84],
        windows=[(-0.62, 0.29), (0.37, 0.92), (0.99, 1.20)],
        pillar_rules=[(0.29, 0.37, "Trim"), (0.92, 0.99, "Trim")],
        ws=[(-0.92, -0.08)], rw=[(1.14, y1)],
        rules=[(-0.81, -0.802, 0.30, 1.0, "Trim"), (0.326, 0.334, 0.30, 1.0, "Trim"), (0.956, 0.964, 0.55, 1.0, "Trim"),
               (-0.88, 0.88, 0.30, 0.34, "Trim"), (-0.84, 0.84, 0.46, 0.50, "Trim")],
        cap_f=[(0.0, 0.40, "Trim")], cap_r=[(0.0, 0.42, "Trim")],
    )
    sh = vkit.Shell(S)
    sh.build(v.acc)
    sh.build_liner(v.acc, -0.95, 1.8)
    v.add(vkit.sweep("bump_f", vkit.end_path(sh, True, 0.04, 0.45), 0.25, 0.52, 0.14, "Paint", round_top=0.04))
    v.add(vkit.sweep("bump_r", vkit.end_path(sh, False, 0.035, 0.35), 0.30, 0.55, 0.12, "Paint", round_top=0.04))
    v.add(vkit.sweep("lip_f", vkit.end_path(sh, True, 0.042, 0.30), 0.23, 0.27, 0.10, "Trim"))
    for sx in (1, -1):
        v.add(lamp("hl", sx * 0.44, y0, 0.625, 0.34, 0.13, 0.05, -1, "Headlight"))
        v.add(rr_panel("fog", sx * 0.50, y0 - 0.04, 0.36, 0.12, 0.05, 0.02, 0.012, -1, "Headlight"))
    v.add(rr_panel("grille", 0, y0, 0.60, 0.42, 0.07, 0.03, 0.018, -1, "Trim"))
    v.add(rr_panel("intake", 0, y0 - 0.04, 0.37, 0.50, 0.08, 0.03, 0.012, -1, "Trim"))
    plate(v, y0 - 0.05, 0.44, -1)
    for sx in (1, -1):
        v.add(lamp("tl", sx * 0.62, y1, 0.83, 0.20, 0.26, 0.04, 1, "Taillight"))
        v.add(lamp("rv", sx * 0.62, y1, 0.70, 0.16, 0.05, 0.02, 1, "Headlight", depth=0.022))
    v.add(kit.box("spoiler", (1.06, 0.16, 0.035), (0, 1.13, 1.462), "Paint", bev=0.015, segs=1))
    v.add(rr_panel("hstop", 0, 1.21, 1.445, 0.30, 0.025, 0.01, 0.01, 1, "Taillight"))
    plate(v, y1 + 0.03, 0.62, 1)
    door_mirror(v, 0.80, -0.70, 0.95)
    wipers(v, [((0.05, -0.88, 0.905), (0.58, -0.82, 0.93)), ((-0.60, -0.88, 0.905), (-0.08, -0.82, 0.93))])
    handles(v, sh, [-0.10, 0.82], 0.79, m="Paint")
    v.add(kit.beam("antenna", (0.0, 1.30, 1.47), (0.0, 1.55, 1.62), 0.01, 0.01, "Trim"))
    dash(v, -0.82, -0.58, 1.34, 0.76, 0.98)
    seats(v, [(0.05, [(0.36, 0.5), (-0.36, 0.5)]), (0.95, [(0.0, 1.28)])], 0.55, 1.12)
    for sx, s in ((1, "L"), (-1, "R")):
        v.empty("headlight_" + s, (sx * 0.44, y0 - 0.03, 0.625))
        v.empty("taillight_" + s, (sx * 0.62, y1 + 0.03, 0.83), (0, 1, 0))
        v.empty("hazard_F" + s, (sx * 0.58, y0 - 0.03, 0.625))
        v.empty("hazard_R" + s, (sx * 0.62, y1 + 0.03, 0.88), (0, 1, 0))
    v.wheels(R, 0.18, 0.175, "alloy", [("F", -wb / 2, ht, False), ("R", wb / 2, ht, False)])
    v.info = dict(body_width=1.670, wheelbase=wb, track=2 * ht, wheel_radius=R)
    return v


def build_kei():
    v = Veh("kei", {"Paint": "#f0f0ec", "Livery": "#202326", "Plate": "#e9d64a"})
    wb, R = 2.35, 0.28
    y0, y1 = -1.725, 1.67
    ht = 0.65
    S = dict(
        y0=y0, y1=y1, step=0.08,
        zb=[(y0, 0.36), (y0 + 0.18, 0.27), (1.45, 0.27), (y1, 0.33)],
        zs=[(y0, 0.80), (y0 + 0.12, 0.87), (-1.40, 0.93), (-1.0, 0.985), (y1, 1.0)],
        zt=[(y0, 0.5), (-1.47, 0.90), (-1.42, 0.975), (-1.20, 1.42), (-0.98, 1.76), (-0.75, 1.855), (1.45, 1.865), (y1, 1.85)],
        wb=0.737, ledge=0.012, tumble=0.055, rs=0.04, rsh=0.03, rr=0.07, crown=0.025, bulge=0.008, bulge_z=(0.65, 0.4),
        rp_f=0.14, rp_r=0.06, x_in=0.49, apillar="Trim",
        axles=[(-wb / 2, 0.335, R), (wb / 2, 0.335, R)],
        side_z=[0.36, 0.44, 0.70, 0.90, 0.95],
        windows=[(-1.30, -0.24), (-0.16, 0.66), (0.74, 1.56)],
        pillar_rules=[(-0.24, -0.16, "Trim"), (0.66, 0.74, "Trim")],
        ws=[(-1.44, -0.80)],
        rules=[(-1.364, -1.356, 0.62, 1.0, "Trim"), (-0.204, -0.196, 0.30, 1.0, "Trim"), (0.696, 0.704, 0.30, 1.0, "Trim"),
               (0.74, 1.50, 0.955, 0.985, "Trim"), (-0.80, 0.80, 0.27, 0.36, "Trim")],
        roof_rules=[(-0.7, y1, 1.79, 1.835, "Trim")],
        cap_f=[(0.0, 0.48, "Trim")], cap_r=[(0.0, 0.44, "Trim")],
    )
    sh = vkit.Shell(S)
    sh.build(v.acc)
    sh.build_liner(v.acc, -1.45, y1 - 0.06)
    v.add(vkit.sweep("bump_f", vkit.end_path(sh, True, 0.035, 0.30), 0.30, 0.50, 0.10, "Trim", round_top=0.02))
    v.add(vkit.sweep("bump_r", vkit.end_path(sh, False, 0.035, 0.22), 0.28, 0.45, 0.10, "Trim", round_top=0.02))
    for sx in (1, -1):
        v.add(lamp("hl", sx * 0.46, y0, 0.685, 0.26, 0.15, 0.04, -1, "Headlight"))
        v.add(lamp("ind", sx * 0.50, y0 - 0.035, 0.44, 0.12, 0.05, 0.015, -1, "Headlight", depth=0.015))
    v.add(rr_panel("grille", 0, y0, 0.685, 0.56, 0.085, 0.03, 0.02, -1, "Trim"))
    v.add(rr_panel("grille_bar", 0, y0, 0.685, 0.50, 0.018, 0.009, 0.026, -1, "Paint"))
    plate(v, y0 - 0.035, 0.39, -1)
    for sx in (1, -1):
        v.add(lamp("tl", sx * 0.60, y1, 0.74, 0.12, 0.30, 0.03, 1, "Taillight"))
        v.add(lamp("rv", sx * 0.60, y1, 0.555, 0.12, 0.06, 0.02, 1, "Headlight", depth=0.022))
    v.add(glass_overlay("rear_glass", [(-0.59, 1.07), (0.59, 1.07), (0.55, 1.77), (-0.55, 1.77)], y1, 1))
    v.add(kit.box("rear_handle", (0.16, 0.02, 0.03), (0, y1 + 0.01, 0.98), "Chrome", bev=0.006, segs=1))
    plate(v, y1, 0.60, 1)
    door_mirror(v, 0.73, -1.25, 1.06, s=0.85, arm=0.03)
    wipers(v, [((0.04, -1.43, 0.97), (0.55, -1.36, 1.03)), ((-0.58, -1.43, 0.97), (-0.08, -1.36, 1.03))])
    handles(v, sh, [-0.33, 0.58], 0.90, m="Trim", L=0.10)
    dash(v, -1.33, -1.12, 1.30, 0.86, 1.06)
    seats(v, [(-0.52, [(0.31, 0.46), (-0.31, 0.46)]), (0.25, [(0.0, 1.20)])], 0.60, 1.20)
    for sx, s in ((1, "L"), (-1, "R")):
        v.empty("headlight_" + s, (sx * 0.46, y0 - 0.03, 0.685))
        v.empty("taillight_" + s, (sx * 0.60, y1 + 0.03, 0.74), (0, 1, 0))
        v.empty("hazard_F" + s, (sx * 0.50, y0 - 0.05, 0.44))
        v.empty("hazard_R" + s, (sx * 0.60, y1 + 0.03, 0.84), (0, 1, 0))
    v.wheels(R, 0.152, 0.145, "steel", [("F", -wb / 2, ht, False), ("R", wb / 2, ht, False)])
    v.info = dict(body_width=1.475, wheelbase=wb, track=2 * ht, wheel_radius=R)
    return v


def build_minivan():
    v = Veh("minivan", {"Paint": "#8f99a3", "Livery": "#2a2d31", "Plate": "#ecece4"})
    wb, R = 2.85, 0.31
    y0, y1 = -2.275, 2.425
    ht = 0.735
    S = dict(
        y0=y0, y1=y1, step=0.09,
        zb=[(y0, 0.32), (y0 + 0.28, 0.22), (2.1, 0.22), (y1, 0.38)],
        zs=[(y0, 0.74), (y0 + 0.22, 0.82), (-1.15, 0.95), (0.0, 1.0), (y1, 1.03)],
        zt=[(y0, 0.5), (-1.25, 0.93), (-1.18, 1.0), (-0.70, 1.46), (-0.15, 1.78), (0.4, 1.83), (1.9, 1.83), (2.25, 1.80), (y1, 1.75)],
        wb=[(y0, 0.80), (y0 + 0.5, 0.845), (-1.0, 0.85), (1.6, 0.85), (y1, 0.835)],
        ledge=0.03, tumble=0.12, rs=0.06, rsh=0.05, rr=0.10, crown=0.035, bulge=0.02, bulge_z=(0.62, 0.45),
        rp_f=0.25, rp_r=0.10, x_in=0.58,
        axles=[(-wb / 2, 0.375, R), (wb / 2, 0.375, R)],
        side_z=[0.34, 0.40, 0.55, 0.80, 0.90, 0.93],
        windows=[(-0.90, -0.12), (-0.02, 0.98), (1.08, 2.10)],
        pillar_rules=[(-0.12, -0.02, "Trim"), (0.98, 1.08, "Trim")],
        ws=[(-1.18, -0.15)],
        rules=[(y0, y1, 0.0, 0.40, "Trim"), (-1.104, -1.096, 0.30, 1.0, "Trim"), (-0.074, -0.066, 0.30, 1.0, "Trim"),
               (1.026, 1.034, 0.30, 1.0, "Trim"), (1.08, 2.0, 0.90, 0.93, "Trim")],
        cap_f=[(0.0, 0.40, "Trim")], cap_r=[(0.0, 0.40, "Trim")],
    )
    sh = vkit.Shell(S)
    sh.build(v.acc)
    sh.build_liner(v.acc, -1.2, y1 - 0.08)
    v.add(vkit.sweep("bump_f", vkit.end_path(sh, True, 0.04, 0.50), 0.26, 0.54, 0.14, "Paint", round_top=0.04))
    v.add(vkit.sweep("bump_r", vkit.end_path(sh, False, 0.035, 0.35), 0.32, 0.56, 0.12, "Paint", round_top=0.04))
    for sx in (1, -1):
        v.add(lamp("hl", sx * 0.47, y0, 0.645, 0.36, 0.15, 0.05, -1, "Headlight"))
        v.add(rr_panel("fog", sx * 0.52, y0 - 0.045, 0.37, 0.12, 0.05, 0.02, 0.012, -1, "Headlight"))
    v.add(rr_panel("grille", 0, y0, 0.64, 0.54, 0.10, 0.03, 0.02, -1, "Trim"))
    v.add(rr_panel("grille_bar", 0, y0, 0.665, 0.52, 0.03, 0.012, 0.026, -1, "Chrome"))
    v.add(rr_panel("intake", 0, y0 - 0.045, 0.37, 0.56, 0.08, 0.03, 0.012, -1, "Trim"))
    plate(v, y0 - 0.05, 0.47, -1)
    for sx in (1, -1):
        v.add(lamp("tl", sx * 0.64, y1, 0.80, 0.13, 0.40, 0.04, 1, "Taillight"))
    v.add(glass_overlay("rear_glass", [(-0.62, 1.10), (0.62, 1.10), (0.56, 1.66), (-0.56, 1.66)], y1, 1))
    v.add(rr_panel("garnish", 0, y1, 0.98, 1.00, 0.07, 0.02, 0.012, 1, "Chrome"))
    v.add(rr_panel("hstop", 0, y1, 1.70, 0.36, 0.025, 0.01, 0.012, 1, "Taillight"))
    plate(v, y1 + 0.005, 0.70, 1)
    for sx in (1, -1):
        v.add(kit.box("rail", (0.04, 2.3, 0.035), (sx * 0.56, 1.0, 1.885), "Trim", bev=0.01, segs=1))
        for yy in (-0.12, 2.12):
            v.add(kit.box("rail_ft", (0.05, 0.10, 0.06), (sx * 0.56, yy, 1.855), "Trim", bev=0.01, segs=1))
    door_mirror(v, 0.80, -0.95, 1.03)
    wipers(v, [((0.05, -1.15, 0.975), (0.60, -1.07, 1.02)), ((-0.62, -1.15, 0.975), (-0.08, -1.07, 1.02))])
    handles(v, sh, [-0.22, 0.88], 0.86, m="Chrome")
    dash(v, -1.05, -0.80, 1.36, 0.86, 1.08)
    seats(v, [(-0.10, [(0.36, 0.5), (-0.36, 0.5)]), (0.85, [(0.36, 0.5), (-0.36, 0.5)]), (1.75, [(0.0, 1.30)])], 0.62, 1.22)
    for sx, s in ((1, "L"), (-1, "R")):
        v.empty("headlight_" + s, (sx * 0.47, y0 - 0.03, 0.645))
        v.empty("taillight_" + s, (sx * 0.64, y1 + 0.03, 0.80), (0, 1, 0))
        v.empty("hazard_F" + s, (sx * 0.62, y0 - 0.03, 0.645))
        v.empty("hazard_R" + s, (sx * 0.64, y1 + 0.03, 0.92), (0, 1, 0))
    v.wheels(R, 0.203, 0.205, "alloy", [("F", -wb / 2, ht, False), ("R", wb / 2, ht, False)])
    v.info = dict(body_width=1.700, wheelbase=wb, track=2 * ht, wheel_radius=R)
    return v


def build_bus():
    v = Veh("bus", {"Paint": "#ecece8", "Livery": "#2a6fb0", "Plate": "#ecece4"})
    wb, R = 5.6, 0.48
    y0, y1 = -5.25, 5.55
    htf, htr = 1.03, 0.90
    wins = [(-5.0, -4.1), (-4.0, -3.05), (-2.95, -1.85), (-1.75, -0.65), (-0.55, 0.55), (0.65, 1.75), (1.85, 2.95),
            (3.05, 4.15), (4.25, 5.25)]
    S = dict(
        y0=y0, y1=y1, step=0.30,
        zb=[(y0, 0.40), (y0 + 0.3, 0.30), (5.2, 0.32), (y1, 0.46)],
        zs=[(y0, 0.93), (y0 + 0.4, 1.12), (-4.0, 1.15), (y1, 1.15)],
        zt=[(y0, 2.92), (y0 + 0.35, 3.0), (y1 - 0.3, 3.0), (y1, 2.94)],
        wb=1.245, ledge=0.0, tumble=0.05, rs=0.05, rsh=0.02, rr=0.17, crown=0.04, bulge=0.0,
        rp_f=0.32, rp_r=0.22, x_in=0.56,
        axles=[(-wb / 2, 0.58, R), (wb / 2, 0.58, R)],
        side_z=[0.42, 0.85, 1.05],
        glass_rows=[(0.0, "seal"), (0.03, "glass"), (0.86, "upper"), (1.0, "redge")],
        windows=wins, pillar="Trim",
        rules=[(y0, y1, 0.0, 0.42, "Trim"), (y0, y1, 0.85, 1.05, "Livery")],
        cap_f=[(0.0, 0.42, "Trim"), (0.85, 0.95, "Livery")], cap_r=[(0.0, 0.42, "Trim"), (0.85, 1.05, "Livery")],
    )
    sh = vkit.Shell(S)
    sh.build(v.acc)
    sh.build_liner(v.acc, -5.1, 5.4, floor_drop=0.5, min_step=0.9)
    v.add(vkit.sweep("bump_f", vkit.end_path(sh, True, 0.04, 0.55), 0.32, 0.60, 0.12, "Trim", round_top=0.03))
    v.add(vkit.sweep("bump_r", vkit.end_path(sh, False, 0.04, 0.45), 0.34, 0.62, 0.12, "Trim", round_top=0.03))
    # front: windshield, centre pillar, destination board, lamps
    v.add(glass_overlay("windshield", [(-0.88, 1.00), (0.88, 1.00), (0.86, 2.52), (-0.86, 2.52)], y0, -1))
    v.add(rr_panel("ws_pillar", 0, y0 - 0.016, 1.76, 0.045, 1.52, 0.01, 0.006, -1, "Trim"))
    v.add(rr_panel("dest_house", 0, y0, 2.71, 1.62, 0.30, 0.03, 0.025, -1, "Trim"))
    v.add(rr_panel("dest_board", 0, y0 - 0.025, 2.71, 1.50, 0.22, 0.02, 0.006, -1, "Emissive"))
    v.empty("dest_board", (0, y0 - 0.032, 2.71))
    for sx in (1, -1):
        v.add(lamp("hl", sx * 0.66, y0, 0.74, 0.22, 0.12, 0.03, -1, "Headlight"))
        v.add(lamp("hl2", sx * 0.40, y0, 0.74, 0.22, 0.12, 0.03, -1, "Headlight"))
        v.add(lamp("ind", sx * 0.80, y0 - 0.04, 0.48, 0.12, 0.06, 0.02, -1, "Headlight", depth=0.015))
        v.add(rr_panel("mk", sx * 0.70, y0, 2.93, 0.08, 0.04, 0.015, 0.02, -1, "Headlight"))
    v.add(rr_panel("front_vent", 0, y0, 0.74, 0.40, 0.10, 0.02, 0.012, -1, "Trim"))
    plate(v, y0 - 0.045, 0.47, -1)
    # rabbit-ear mirrors
    for sx in (1, -1):
        pts = [(sx * 0.80, y0 + 0.18, 2.86), (sx * 1.10, y0 - 0.12, 2.88), (sx * 1.22, y0 - 0.42, 2.70), (sx * 1.24, y0 - 0.48, 2.40)]
        v.add(kit.tube("mir_arm", pts, 0.02, "Trim", fillet=0.12))
        v.add(kit.box("mir", (0.07, 0.16, 0.36), (sx * 1.25, y0 - 0.50, 2.22), "Trim", bev=0.025, segs=2))
        v.add(kit.box("mir_g", (0.06, 0.006, 0.32), (sx * 1.25, y0 - 0.42, 2.22), "Chrome"))
    wipers(v, [((0.05, y0 - 0.03, 1.06), (0.10, y0 - 0.03, 1.95)), ((-0.80, y0 - 0.03, 1.06), (-0.70, y0 - 0.03, 1.95))])
    # left (+X, kerb side) doors: double-leaf glass doors over the shell
    xs = sh.side_x(0.0, 1.0)
    for (ya, yb) in ((-5.0, -4.1), (-0.55, 0.55)):
        ym = (ya + yb) / 2
        for (a, b) in ((ya, ym - 0.012), (ym + 0.012, yb)):
            v.add(side_glass_overlay("door", xs, [(a + 0.05, 0.40), (b - 0.05, 0.40), (b - 0.05, 2.50), (a + 0.05, 2.50)], 1))
            for (c, d, z0, z1) in ((a, a + 0.05, 0.34, 2.56), (b - 0.05, b, 0.34, 2.56), (a, b, 0.34, 0.40), (a, b, 2.50, 2.56), (a, b, 1.30, 1.36)):
                v.add(side_panel("door_fr", xs, (c + d) / 2, (z0 + z1) / 2, d - c, z1 - z0, 0.004, 0.022, 1, "Trim", steps=1))
        v.add(side_panel("door_hd", xs, ym, 2.62, yb - ya + 0.06, 0.06, 0.01, 0.03, 1, "Trim", steps=1))
    # roof: aircon pod + hatches
    zr = 3.0 + 0.04
    v.add(kit.box("aircon", (1.90, 2.70, 0.22), (0, -1.10, zr + 0.10), "Paint", bev=0.07, segs=2))
    v.add(kit.box("aircon_grille", (1.30, 2.20, 0.02), (0, -1.10, zr + 0.215), "Trim"))
    for yy in (1.6, 3.6):
        v.add(kit.box("hatch", (0.70, 0.70, 0.06), (0, yy, zr + 0.02), "Trim", bev=0.02, segs=1))
    # rear
    v.add(glass_overlay("rear_glass", [(-0.80, 1.80), (0.80, 1.80), (0.78, 2.62), (-0.78, 2.62)], y1, 1))
    v.add(rr_panel("engine_lid", 0, y1, 1.15, 1.50, 0.80, 0.04, 0.012, 1, "Paint"))
    v.add(rr_panel("engine_grille", 0, y1 + 0.012, 1.28, 1.20, 0.28, 0.02, 0.01, 1, "Trim"))
    for k in range(5):
        v.add(rr_panel("eg_bar", 0, y1 + 0.012, 1.17 + k * 0.055, 1.18, 0.012, 0.004, 0.016, 1, "Chrome"))
    for sx in (1, -1):
        v.add(lamp("tl", sx * 0.80, y1, 0.80, 0.18, 0.18, 0.04, 1, "Taillight"))
        v.add(lamp("tl2", sx * 0.80, y1, 1.00, 0.18, 0.14, 0.04, 1, "Taillight"))
        v.add(lamp("rv", sx * 0.80, y1, 0.64, 0.18, 0.09, 0.03, 1, "Headlight", depth=0.022))
        v.add(rr_panel("mk_r", sx * 0.75, y1, 2.92, 0.08, 0.04, 0.015, 0.02, 1, "Taillight"))
    plate(v, y1 + 0.012, 0.66, 1)
    # interior: driver seat + passenger rows
    dash(v, -5.0, -4.7, 2.3, 0.95, 1.20, wheel_x=-0.75)
    rows = [(-3.9, [(-0.75, 0.5)])]
    for k in range(8):
        y = -2.4 + k * 0.85
        if -0.75 < y < 0.75:
            continue
        rows.append((y, [(0.95, 0.42), (0.52, 0.42), (-0.52, 0.42), (-0.95, 0.42)]))
    seats(v, rows, 0.75, 1.50, bev=0.0)
    for sx, s in ((1, "L"), (-1, "R")):
        v.empty("headlight_" + s, (sx * 0.53, y0 - 0.03, 0.74))
        v.empty("taillight_" + s, (sx * 0.80, y1 + 0.03, 0.90), (0, 1, 0))
        v.empty("hazard_F" + s, (sx * 0.80, y0 - 0.06, 0.48))
        v.empty("hazard_R" + s, (sx * 0.80, y1 + 0.03, 1.00), (0, 1, 0))
    v.wheels(R, 0.29, 0.275, "truck", [("F", -wb / 2, htf, False)], steps=20)
    v.wheels(R, 0.29, 0.275, "truck", [("R", wb / 2, htr, True)], dual_gap=0.30, steps=20)
    v.info = dict(body_width=2.490, wheelbase=wb, track=2 * htf, track_rear=2 * htr, wheel_radius=R)
    return v


def chassis(v, y_a, y_b, half, z0, z1, xs=None, guard=None, tank_y=None, cross=()):
    for sx in (1, -1):
        v.add(kit.box("rail", (0.08, y_b - y_a, z1 - z0), (sx * half, (y_a + y_b) / 2, (z0 + z1) / 2), "Trim"))
    for yy in cross:
        v.add(kit.box("cross", (2 * half, 0.08, 0.10), (0, yy, (z0 + z1) / 2), "Trim"))
    if guard:
        ga, gb, gx = guard
        for sx in (1, -1):
            for zz in (0.50, 0.72):
                v.add(kit.box("guard", (0.03, gb - ga, 0.05), (sx * gx, (ga + gb) / 2, zz), "Trim", bev=0.008, segs=1))
            for yy in (ga + 0.1, (ga + gb) / 2, gb - 0.1):
                v.add(kit.box("guard_br", (sx * gx - sx * half if False else abs(gx - half), 0.04, 0.04), (sx * (gx + half) / 2, yy, 0.74), "Trim"))
    if tank_y is not None:
        t = kit.cyl("tank", 0.22, 0.85, (-(half + 0.30), tank_y, 0.66), "Chrome", axis="Y", verts=14)
        v.add(kit.harden(t, 40.0, weighted=False))
        v.add(kit.box("battery", (0.40, 0.55, 0.32), (half + 0.27, tank_y, 0.66), "Trim", bev=0.02, segs=1))


def cab_over(v, y0, y1, wb_half, zb, zs, zt, axle, windows, door, x_in, rp_f=0.16):
    """Cab-over truck cab shell (front -Y). door = (ya, yb)."""
    S = dict(
        y0=y0, y1=y1, step=0.08,
        zb=zb, zs=[(y0, zs - 0.06), (y0 + 0.18, zs - 0.02), (y1, zs)], zt=[(y0, zt - 0.14), (y0 + 0.25, zt - 0.02), (y1, zt)],
        wb=wb_half, ledge=0.0, tumble=0.07, rs=0.05, rsh=0.02, rr=0.12, crown=0.03, bulge=0.0,
        rp_f=rp_f, rp_r=0.04, x_in=x_in, axles=[axle],
        side_z=[zb + 0.10, 0.95, 1.05, zs - 0.15],
        windows=windows, pillar="Paint",
        rules=[(door[0] - 0.004, door[0] + 0.004, zb, 2.6, "Trim"), (door[1] - 0.004, door[1] + 0.004, zb, 2.6, "Trim"),
               (y0, y1, zb, zb + 0.10, "Trim")],
        cap_f=[(0.0, zb + 0.30, "Trim")],
    )
    return vkit.Shell(S)


def build_truck():
    v = Veh("truck", {"Paint": "#eef0f0", "Livery": "#c3c8cc", "Plate": "#ecece4"})
    wb, R = 4.2, 0.40
    y0, y1c = -3.15, -1.42
    htf, htr = 0.85, 0.80
    sh = cab_over(v, y0, y1c, 1.10, 0.52, 1.45, 2.55, (-wb / 2, 0.52, R), [(-2.88, -1.98)], (-2.94, -1.62), 0.70)
    sh.build(v.acc)
    sh.build_liner(v.acc, y0 + 0.05, y1c - 0.04)
    cab = []
    cab += [vkit.sweep("bump_f", vkit.end_path(sh, True, 0.05, 0.28), 0.48, 0.82, 0.14, "Trim", round_top=0.02)]
    cab += glass_overlay("windshield", [(-0.96, 1.46), (0.96, 1.46), (0.90, 2.33), (-0.90, 2.33)], y0, -1)
    cab += [rr_panel("grille", 0, y0, 1.16, 1.34, 0.30, 0.03, 0.02, -1, "Trim")]
    for k in range(4):
        cab += [rr_panel("gbar", 0, y0, 1.06 + k * 0.07, 1.30, 0.02, 0.008, 0.028, -1, "Chrome")]
    for sx in (1, -1):
        cab += lamp("hl", sx * 0.76, y0 - 0.05, 0.66, 0.30, 0.13, 0.03, -1, "Headlight")
        cab += lamp("ind", sx * 0.97, y0 - 0.02, 0.66, 0.10, 0.12, 0.02, -1, "Headlight", depth=0.02)
        for k in range(2):
            cab += [rr_panel("mk", sx * (0.30 + k * 0.35), y0 + 0.06, 2.47, 0.10, 0.04, 0.015, 0.03, -1, "Headlight")]
        # big mirrors on arms + under-mirror on the left front corner
        pts = [(sx * 1.04, y0 + 0.35, 2.15), (sx * 1.24, y0 + 0.25, 2.18), (sx * 1.30, y0 + 0.10, 2.10)]
        cab += [kit.tube("mir_arm", pts, 0.018, "Trim", fillet=0.06)]
        cab += [kit.box("mir", (0.08, 0.12, 0.40), (sx * 1.31, y0 + 0.10, 1.86), "Trim", bev=0.02, segs=2)]
        cab += [kit.box("mir_g", (0.07, 0.006, 0.36), (sx * 1.31, y0 + 0.165, 1.86), "Chrome")]
        cab += [kit.box("step", (0.12, 0.40, 0.03), (sx * 1.04, -2.20, 0.42), "Trim")]
    cab += [kit.beam("umir_arm", (0.85, y0 + 0.05, 2.40), (0.95, y0 - 0.18, 2.48), 0.016, 0.016, "Trim")]
    cab += [kit.box("umir", (0.16, 0.12, 0.10), (0.96, y0 - 0.22, 2.44), "Trim", bev=0.02, segs=1)]
    cab += [kit.beam("wiper", (0.05, y0 - 0.03, 1.50), (0.75, y0 - 0.03, 1.62), 0.018, 0.012, "Trim"),
            kit.beam("wiper", (-0.85, y0 - 0.03, 1.50), (-0.15, y0 - 0.03, 1.62), 0.018, 0.012, "Trim")]
    for sx in (1, -1):
        x = sh.side_x(-2.1, 1.25)
        cab += [kit.box("handle", (0.014, 0.12, 0.03), (sx * (x + 0.006), -2.05, 1.30), "Chrome", bev=0.006, segs=1)]
    cab += [kit.box("dash", (2.0, 0.28, 0.25), (0, y0 + 0.30, 1.38), "Interior")]
    v.add(cab)
    seats(v, [(-1.75, [(0.55, 0.55), (-0.55, 0.55), (0.0, 0.40)])], 1.05, 1.90)
    v.shear = (0.08, 1.0, [o.name for o in cab])
    # box body
    zb0, zb1 = 1.06, 3.20
    by0, by1 = -1.28, 4.25
    v.add(kit.box("box", (2.30, by1 - by0, zb1 - zb0), (0, (by0 + by1) / 2, (zb0 + zb1) / 2), "Livery", bev=0.02, segs=1))
    v.add(kit.box("box_rail", (2.33, by1 - by0 + 0.02, 0.10), (0, (by0 + by1) / 2, zb0 + 0.05), "Trim"))
    v.add(kit.box("box_top", (2.32, by1 - by0 + 0.02, 0.05), (0, (by0 + by1) / 2, zb1 - 0.02), "Chrome"))
    for sx in (1, -1):
        for yy in (by0 + 0.02, by1 - 0.02):
            v.add(kit.box("post", (0.05, 0.05, zb1 - zb0), (sx * 1.15, yy, (zb0 + zb1) / 2), "Chrome"))
        for k in range(1, 6):
            yy = by0 + (by1 - by0) * k / 6
            v.add(kit.box("rib", (0.02, 0.05, zb1 - zb0 - 0.12), (sx * 1.155, yy, (zb0 + zb1) / 2), "Livery"))
        v.add(kit.box("rub", (0.02, by1 - by0 - 0.1, 0.06), (sx * 1.158, (by0 + by1) / 2, 1.65), "Trim"))
        v.add(rr_panel("mk_rt", sx * 1.02, by1 + 0.015, zb1 - 0.10, 0.10, 0.05, 0.015, 0.02, 1, "Taillight"))
        v.add(rr_panel("mk_ft", sx * 1.02, by0 - 0.015, zb1 - 0.10, 0.10, 0.05, 0.015, 0.02, -1, "Headlight"))
        for k in range(4):
            v.add(kit.box("hinge", (0.06, 0.03, 0.10), (sx * 1.11, by1 + 0.02, 1.30 + k * 0.55), "Chrome"))
        for xx in (0.18, 0.80):
            v.add(kit.beam("lockbar", (sx * xx, by1 + 0.03, 1.15), (sx * xx, by1 + 0.03, 3.08), 0.025, 0.025, "Chrome"))
            v.add(kit.box("lockh", (0.03, 0.05, 0.16), (sx * (xx + 0.05), by1 + 0.05, 1.70), "Chrome"))
    v.add(kit.box("door_gap", (0.012, 0.01, zb1 - zb0 - 0.1), (0, by1 + 0.005, (zb0 + zb1) / 2), "Trim"))
    # chassis, guards, tank, fenders, rear bar + lamps
    chassis(v, -2.75, 4.10, 0.45, 0.62, 0.86, guard=(-1.40, 1.50, 1.08), tank_y=-0.40, cross=(-1.0, 0.4, 1.8, 3.2, 4.0))
    for sx in (1, -1):
        v.add(kit.box("fender", (0.66, 1.20, 0.03), (sx * htr, wb / 2, 0.93), "Trim"))
        v.add(kit.box("flap", (0.56, 0.012, 0.42), (sx * htr, wb / 2 + 0.66, 0.66), "Trim"))
        v.add(kit.box("lamp_house", (0.46, 0.08, 0.16), (sx * 0.84, 4.20, 0.62), "Trim", bev=0.01, segs=1))
        v.add(lamp("tl", sx * 0.95, 4.24, 0.62, 0.12, 0.12, 0.05, 1, "Taillight", depth=0.02))
        v.add(lamp("tl2", sx * 0.82, 4.24, 0.62, 0.12, 0.12, 0.05, 1, "Taillight", depth=0.02))
        v.add(lamp("rv", sx * 0.69, 4.24, 0.62, 0.10, 0.10, 0.04, 1, "Headlight", depth=0.02))
    v.add(kit.box("underrun", (1.40, 0.10, 0.14), (0, 4.20, 0.50), "Trim"))
    plate(v, 4.24, 0.80, 1)
    for sx, s in ((1, "L"), (-1, "R")):
        v.empty("headlight_" + s, (sx * 0.76, y0 - 0.10, 0.66))
        v.empty("taillight_" + s, (sx * 0.95, 4.27, 0.62), (0, 1, 0))
        v.empty("hazard_F" + s, (sx * 0.97, y0 - 0.05, 0.66))
        v.empty("hazard_R" + s, (sx * 0.82, 4.27, 0.62), (0, 1, 0))
    v.wheels(R, 0.22, 0.215, "truck", [("F", -wb / 2, htf, False)], steps=22)
    v.wheels(R, 0.22, 0.215, "truck", [("R", wb / 2, htr, True)], dual_gap=0.25, steps=22)
    v.info = dict(body_width=2.300, wheelbase=wb, track=2 * htf, track_rear=2 * htr, wheel_radius=R)
    return v


def build_garbage():
    v = Veh("garbage", {"Paint": "#e9ebe6", "Livery": "#2f7a4c", "Plate": "#ecece4"})
    wb, R = 2.8, 0.36
    y0, y1c = -2.42, -0.86
    htf, htr = 0.70, 0.66
    sh = cab_over(v, y0, y1c, 0.85, 0.48, 1.28, 2.15, (-wb / 2, 0.44, R), [(-2.22, -1.36)], (-2.27, -1.12), 0.55, rp_f=0.14)
    sh.build(v.acc)
    sh.build_liner(v.acc, y0 + 0.05, y1c - 0.04)
    cab = []
    cab += [vkit.sweep("bump_f", vkit.end_path(sh, True, 0.05, 0.25), 0.44, 0.74, 0.14, "Trim", round_top=0.02)]
    cab += glass_overlay("windshield", [(-0.74, 1.30), (0.74, 1.30), (0.70, 1.96), (-0.70, 1.96)], y0, -1)
    cab += [rr_panel("grille", 0, y0, 1.03, 1.00, 0.22, 0.03, 0.02, -1, "Trim")]
    for k in range(3):
        cab += [rr_panel("gbar", 0, y0, 0.96 + k * 0.07, 0.96, 0.018, 0.008, 0.028, -1, "Paint")]
    for sx in (1, -1):
        cab += lamp("hl", sx * 0.58, y0 - 0.05, 0.60, 0.24, 0.12, 0.03, -1, "Headlight")
        cab += lamp("ind", sx * 0.78, y0 - 0.02, 0.60, 0.08, 0.10, 0.02, -1, "Headlight", depth=0.02)
        pts = [(sx * 0.80, y0 + 0.30, 1.85), (sx * 0.98, y0 + 0.22, 1.88), (sx * 1.02, y0 + 0.10, 1.80)]
        cab += [kit.tube("mir_arm", pts, 0.016, "Trim", fillet=0.05)]
        cab += [kit.box("mir", (0.07, 0.10, 0.32), (sx * 1.03, y0 + 0.10, 1.60), "Trim", bev=0.02, segs=2)]
        cab += [kit.box("mir_g", (0.06, 0.006, 0.28), (sx * 1.03, y0 + 0.155, 1.60), "Chrome")]
        cab += [kit.box("step", (0.10, 0.36, 0.03), (sx * 0.80, -1.65, 0.40), "Trim")]
    cab += [kit.beam("wiper", (0.05, y0 - 0.03, 1.34), (0.58, y0 - 0.03, 1.45), 0.016, 0.012, "Trim"),
            kit.beam("wiper", (-0.66, y0 - 0.03, 1.34), (-0.12, y0 - 0.03, 1.45), 0.016, 0.012, "Trim")]
    for sx in (1, -1):
        x = sh.side_x(-1.6, 1.1)
        cab += [kit.box("handle", (0.014, 0.11, 0.03), (sx * (x + 0.006), -1.40, 1.14), "Chrome", bev=0.006, segs=1)]
    cab += [kit.box("dash", (1.55, 0.25, 0.22), (0, y0 + 0.28, 1.22), "Interior")]
    beacon = kit.cyl("beacon", 0.07, 0.10, (0, -1.3, 2.20 + 0.05), "Emissive", verts=12)
    cab += [beacon, kit.box("beacon_base", (0.20, 0.20, 0.03), (0, -1.3, 2.19), "Trim")]
    v.add(cab)
    seats(v, [(-1.18, [(0.42, 0.45), (-0.42, 0.45)])], 0.95, 1.70)
    v.shear = (0.07, 1.0, [o.name for o in cab])
    # packer body + hopper
    py0, py1 = -0.74, 2.20
    v.add(kit.box("packer", (1.84, py1 - py0, 1.55), (0, (py0 + py1) / 2, 0.95 + 0.775), "Livery", bev=0.16, segs=3))
    v.add(kit.box("packer_floor", (1.80, py1 - py0, 0.10), (0, (py0 + py1) / 2, 0.92), "Trim"))
    for sx in (1, -1):
        for k in range(5):
            yy = py0 + 0.35 + k * (py1 - py0 - 0.7) / 4
            v.add(kit.box("rib", (0.03, 0.06, 1.15), (sx * 0.925, yy, 1.62), "Livery", bev=0.008, segs=1))
        v.add(kit.box("strip", (0.012, py1 - py0 - 0.3, 0.10), (sx * 0.928, (py0 + py1) / 2, 1.20), "Paint"))
    prof = [(2.18, 0.82), (3.02, 0.82), (3.16, 1.05), (3.12, 1.55), (2.76, 2.32), (2.18, 2.50)]
    hop = kit.prism("hopper", prof, 1.86, (-0.93, 0, 0), (0, 1, 0), (0, 0, 1), (1, 0, 0), "Livery", bev=0.03, segs=2)
    v.add(hop)
    v.add(poly_panel("mouth", [(-0.78, 1.0), (0.78, 1.0), (0.78, 1.50), (-0.78, 1.50)], 3.145, 0.012, 1, "Trim"))
    v.add(kit.box("mouth_in", (1.50, 0.02, 0.44), (0, 3.15, 1.25), "Interior"))
    v.add(kit.box("sill", (1.72, 0.10, 0.07), (0, 3.10, 0.86), "Chrome"))
    for sx in (1, -1):
        v.add(kit.beam("ram", (sx * 0.96, 2.30, 1.05), (sx * 0.96, 2.85, 2.05), 0.06, 0.06, "Trim"))
        v.add(kit.beam("ram_rod", (sx * 0.96, 2.55, 1.50), (sx * 0.96, 2.92, 2.18), 0.035, 0.035, "Chrome"))
        v.add(lamp("tl", sx * 0.82, 3.10, 0.93, 0.12, 0.14, 0.03, 1, "Taillight", depth=0.03))
        v.add(lamp("rv", sx * 0.65, 3.10, 0.93, 0.10, 0.10, 0.03, 1, "Headlight", depth=0.03))
        v.add(rr_panel("work", sx * 0.70, 2.95, 2.35, 0.14, 0.08, 0.02, 0.04, 1, "Headlight"))
    chassis(v, -2.0, 2.95, 0.40, 0.56, 0.78, guard=(-0.85, 0.95, 0.88), tank_y=-0.05, cross=(-0.5, 0.6, 1.8, 2.8))
    for sx in (1, -1):
        v.add(kit.box("fender", (0.58, 1.0, 0.03), (sx * htr, wb / 2, 0.80), "Trim"))
        v.add(kit.box("flap", (0.50, 0.012, 0.36), (sx * htr, wb / 2 + 0.56, 0.56), "Trim"))
    plate(v, 3.12, 0.70, 1)
    for sx, s in ((1, "L"), (-1, "R")):
        v.empty("headlight_" + s, (sx * 0.58, y0 - 0.10, 0.60))
        v.empty("taillight_" + s, (sx * 0.82, 3.14, 0.93), (0, 1, 0))
        v.empty("hazard_F" + s, (sx * 0.78, y0 - 0.05, 0.60))
        v.empty("hazard_R" + s, (sx * 0.82, 3.14, 1.08), (0, 1, 0))
    v.empty("beacon", (0, -1.3 + 0.07 * 1.25, 2.30))
    v.wheels(R, 0.20, 0.195, "truck", [("F", -wb / 2, htf, False)], steps=22)
    v.wheels(R, 0.20, 0.195, "truck", [("R", wb / 2, htr, True)], dual_gap=0.22, steps=22)
    v.info = dict(body_width=1.860, wheelbase=wb, track=2 * htf, track_rear=2 * htr, wheel_radius=R)
    return v


BUILDERS = {"taxi": build_taxi, "hatch": build_hatch, "kei": build_kei, "minivan": build_minivan, "bus": build_bus,
            "truck": build_truck, "garbage": build_garbage}
ORDER = ["kei", "hatch", "taxi", "minivan", "truck", "garbage", "bus"]


# --------------------------------------------------------------------------------------
# Export / manifest
# --------------------------------------------------------------------------------------
def export(v):
    for k, c in v.colors.items():
        vkit.set_color(k, c)
    path = os.path.join(OUT, v.id, v.id + ".glb")
    wkit.export_glb(path, v.objs)
    lo, hi = wkit.bounds([v.body])
    tris = sum(wkit.tri_count(o) for o in v.objs)
    ys = [p.co.y for p in v.body.data.vertices if abs(p.co.x) < 0.5]
    v.info["body_length"] = max(ys) - min(ys)          # bumper to bumper, mirrors excluded
    ent = dict(file="res://assets/traffic/%s/%s.glb" % (v.id, v.id),
               length_overall=round(hi.y - lo.y, 3), width_overall=round(hi.x - lo.x, 3), height=round(hi.z, 3),
               front_z=round(-lo.y, 3), rear_z=round(-hi.y, 3), tris=tris, **{k: round(x, 3) for k, x in v.info.items()},
               default_colors=v.colors, nodes=wkit.describe(v.objs))
    print("[%s] L %.3f (overall %.3f) W %.3f (overall %.3f) H %.3f tris %d -> %s" % (
        v.id, ent["body_length"], ent["length_overall"], ent["body_width"], ent["width_overall"], ent["height"], tris, path))
    return ent


# --------------------------------------------------------------------------------------
# Previews
# --------------------------------------------------------------------------------------
PREVIEW_COLORS = {
    "kei": ("#f0f0ec", "#202326"), "hatch": ("#a3202a", "#202326"), "taxi": ("#e7c13d", "#1f3a2d"),
    "minivan": ("#8f99a3", "#2a2d31"), "truck": ("#eef0f0", "#c3c8cc"), "garbage": ("#e9ebe6", "#2f7a4c"),
    "bus": ("#ecece8", "#2a6fb0"),
}


def per_vehicle_materials(v):
    """Give each vehicle its own copy of Paint/Livery for the lineup (preview only)."""
    p, l = PREVIEW_COLORS.get(v.id, ("#888888", "#333333"))
    copies = {}
    for nm, col in (("Paint", p), ("Livery", l)):
        m = kit.MATS[nm].copy()
        b = m.node_tree.nodes.get("Principled BSDF")
        c = kit.srgb(col)
        b.inputs["Base Color"].default_value = (*c, 1)
        copies[nm] = m
    for slot in v.body.material_slots:
        if slot.material and slot.material.name in copies:
            slot.material = copies[slot.material.name]


def move(v, dx, dy, rot=0.0):
    M = Matrix.Translation((dx, dy, 0)) @ Matrix.Rotation(rot, 4, "Z")
    for o in v.objs:
        if o.parent is None:
            o.matrix_world = M @ o.matrix_world


def night_mats():
    for nm, col, s in (("Headlight", "#fff6e8", 6.0), ("Taillight", "#ff1020", 5.0), ("Emissive", "#ffd890", 6.0)):
        m = kit.MATS.get(nm)
        if m:
            b = m.node_tree.nodes.get("Principled BSDF")
            b.inputs["Emission Color"].default_value = (*kit.srgb(col), 1)
            b.inputs["Emission Strength"].default_value = s


def frame(cam, lo, hi, direction, lens=50.0, pad=1.08, lift=0.0):
    """Place cam along `direction` (from the target) so the bbox lo..hi fits the view."""
    c = (lo + hi) / 2
    c.z = hi.z * 0.42
    r = (hi - lo).length / 2
    fov_v = 2 * math.atan(9.0 / lens)           # 36 mm sensor, 2:1 frame -> 18 mm tall
    dist = r / math.tan(fov_v / 2) * pad
    d = V(direction).normalized()
    wkit.aim(cam, c + d * dist + V((0, 0, lift)), c, lens)


def render_previews(vs, out):
    for v in vs:
        per_vehicle_materials(v)
    # lineup along X, all facing -Y, staggered slightly in Y
    x = 0.0
    pos = []
    for v in vs:
        lo, hi = wkit.bounds([v.body])
        w = hi.x - lo.x
        pos.append(x + w / 2)
        x += w + 1.3
    shift = x / 2
    for v, px in zip(vs, pos):
        move(v, px - shift, 0)
    LO, HI = wkit.bounds([v.body for v in vs])
    cam = wkit.setup_render(night=False, res=(2000, 900), samples=48)
    wkit.add_area((-8, -16, 10), (0, 0, 1), 14, 9000, (1.0, 0.95, 0.9))
    wkit.add_area((10, 8, 8), (0, 0, 1), 10, 3000, (0.8, 0.9, 1.0))
    frame(cam, LO, HI, (0.45, -1.0, 0.32), lens=45, pad=0.5)
    wkit.render(os.path.join(out, "traffic_lineup_front.png"))
    frame(cam, LO, HI, (-0.45, 1.0, 0.32), lens=45, pad=0.5)
    wkit.render(os.path.join(out, "traffic_lineup_rear.png"))
    hide = {}
    for v in vs:
        lo, hi = wkit.bounds([v.body])
        others = [o for w in vs if w is not v for o in w.objs if o.type == "MESH"]
        for o in others:
            o.hide_render = True
        frame(cam, lo, hi, (0.85, -1.0, 0.35), lens=50, pad=0.75)
        wkit.render(os.path.join(out, "traffic_%s_34f.png" % v.id))
        frame(cam, lo, hi, (-0.9, 1.0, 0.4), lens=50, pad=0.75)
        wkit.render(os.path.join(out, "traffic_%s_34r.png" % v.id))
        for o in others:
            o.hide_render = False
    # night
    for o in list(bpy.data.objects):
        if o.type == "LIGHT" or o.name.startswith("_ground") or o.name.startswith("_cam"):
            bpy.data.objects.remove(o)
    night_mats()
    cam = wkit.setup_render(night=True, res=(2000, 900), samples=48)
    span = HI.x - LO.x
    for k in range(6):
        wkit.add_point((LO.x + span * k / 5, -5.0, 6.5), 900, (1.0, 0.72, 0.42), radius=0.4)
        wkit.add_point((LO.x + span * k / 5, 7.0, 6.5), 500, (0.5, 0.7, 1.0), radius=0.4)
    frame(cam, LO, HI, (0.35, -1.0, 0.22), lens=45, pad=0.5)
    wkit.render(os.path.join(out, "traffic_night_front.png"))
    frame(cam, LO, HI, (-0.35, 1.0, 0.22), lens=45, pad=0.5)
    wkit.render(os.path.join(out, "traffic_night_rear.png"))
    for v in vs:
        if v.id not in ("bus", "taxi", "garbage"):
            continue
        lo, hi = wkit.bounds([v.body])
        others = [o for w in vs if w is not v for o in w.objs if o.type == "MESH"]
        for o in others:
            o.hide_render = True
        frame(cam, lo, hi, (0.8, -1.0, 0.25), lens=50, pad=0.75)
        wkit.render(os.path.join(out, "traffic_night_%s.png" % v.id))
        for o in others:
            o.hide_render = False


def main():
    only = wkit.arg("--only")
    ids = [i for i in ORDER if i in BUILDERS and (not only or only is True or i in only.split(","))]
    wkit.reset()
    vkit.materials()
    vs = []
    entries = {}
    for vid in ids:
        v = BUILDERS[vid]()
        v.finish()
        entries[vid] = export(v)
        vs.append(v)
        # free the contract names for the next vehicle (Blender would append .001 otherwise)
        for o in v.objs:
            o.name = "%s__%s" % (vid, o.name)
            if o.type == "MESH" and not o.data.name.startswith(vid):
                o.data.name = "%s__%s" % (vid, o.data.name)
    os.makedirs(OUT, exist_ok=True)
    wkit.write_manifest(MANIFEST, "vehicles", entries)
    out = wkit.arg("--render")
    if out and out is not True:
        render_previews(vs, out)


main()
