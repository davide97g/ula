"""Preview stills for the props kit (never exported). Called from props.build_all(render_dir=...)."""

import math
import os

import bpy
from mathutils import Matrix, Vector

import props as P
import wkit as W
from wkit import MB, V

kit = W.kit


def build_library(ids):
    """Build every prop once at the origin (hidden), materials suffixed '@pid' so colours stay
    per prop. Returns {pid: [objs]}."""
    W.reset()
    lib = {}
    for pid in ids:
        objs = P.PROPS[pid]()
        for m in list(kit.MATS.values()):
            if "@" not in m.name:
                m.name = m.name + "@" + pid
        kit.MATS.clear()
        for o in objs:
            o.hide_render = True
            o.hide_viewport = True
        lib[pid] = objs
    return lib


def place(lib, pid, loc, rot_z=0.0):
    M = Matrix.Translation(V(loc)) @ Matrix.Rotation(rot_z, 4, "Z")
    anchors = {}
    for o in lib[pid]:
        if o.type == "MESH":
            c = bpy.data.objects.new(o.name + "_i", o.data)
            c.matrix_world = M @ o.matrix_world
            bpy.context.scene.collection.objects.link(c)
        else:
            anchors[o.name] = M @ o.matrix_world
    return anchors


def base(m):
    return m.name.split("@")[0]


def night_materials():
    for m in bpy.data.materials:
        if not m.node_tree:
            continue
        b = m.node_tree.nodes.get("Principled BSDF")
        if b is None:
            continue
        nm = base(m)
        if nm == "SignPanel":
            W.preview_sign(m, 2.5)
        elif nm in ("LampGreen", "PedRed"):
            b.inputs["Emission Strength"].default_value = 12.0
        elif nm in ("LampYellow", "LampRed", "PedGreen"):
            b.inputs["Emission Strength"].default_value = 0.0
        elif nm == "Reflector" and "delineator" in m.name or nm == "Reflector" and "guardrail" in m.name:
            b.inputs["Emission Strength"].default_value = 0.6


def day_materials():
    for m in bpy.data.materials:
        if not m.node_tree:
            continue
        b = m.node_tree.nodes.get("Principled BSDF")
        if b is None:
            continue
        if base(m) in ("SignPanel",):
            W.preview_sign(m, 0.6)
        elif base(m) in ("Emissive", "LightRed"):
            b.inputs["Emission Strength"].default_value = 0.8


def street_set(night):
    """Road along X: carriageway y < 0 (kerb at y = 0), sidewalk 0..4.5, backdrop at y = 5."""
    asphalt = kit.mat("_asphalt", "#121315", 0.22 if night else 0.6)
    walk = kit.mat("_walk", "#55565a", 0.6)
    kerbm = kit.mat("_kerb", "#8a8984", 0.8)
    paint = kit.mat("_paint", "#d9d9d2", 0.5)
    wall = kit.mat("_wall", "#2a2b30" if night else "#7d7a74", 0.8)
    shop = kit.mat("_shop", "#000000", 0.4, emit="#ffd9a8", emit_strength=1.0 if night else 0.4)
    shop2 = kit.mat("_shop2", "#000000", 0.4, emit="#a8e6ff", emit_strength=0.8 if night else 0.3)
    mb = MB()
    mb.box(-80, 80, -16, 0, -0.05, 0.0, "_asphalt", skip=("-z",))
    mb.box(-80, 80, 0, 0.25, 0.0, 0.15, "_kerb")
    mb.box(-80, 80, 0.25, 5.0, 0.0, 0.14, "_walk")
    mb.box(-80, 80, -16.25, -16.0, 0.0, 0.15, "_kerb")
    mb.box(-80, 80, -21, -16.25, 0.0, 0.14, "_walk")
    for x in range(-80, 80, 9):
        mb.box(x, x + 5, -8.08, -7.92, 0.0, 0.004, "_paint")
    mb.box(-80, 80, -0.45, -0.3, 0.0, 0.004, "_paint")
    mb.box(-80, 80, -15.7, -15.55, 0.0, 0.004, "_paint")
    # backdrop facades with lit shopfronts
    for side, y0, y1, sgn in ((1, 5.0, 12.0, -1), (-1, -28.0, -21.0, 1)):
        mb.box(-80, 80, y0, y1, 0.0, 22.0, "_wall")
        yf = y0 if sgn < 0 else y1
        for k, x in enumerate(range(-60, 60, 7)):
            m = "_shop" if k % 3 else "_shop2"
            if k % 5 == 3:
                continue
            q = [V((x, yf + sgn * 0.01, 0.3)), V((x + 5.5, yf + sgn * 0.01, 0.3)), V((x + 5.5, yf + sgn * 0.01, 3.0)), V((x, yf + sgn * 0.01, 3.0))]
            mb.face(q if sgn < 0 else q[::-1], m)
            for fl in range(1, 5):
                if (k * 7 + fl * 3) % 4 == 0:
                    continue
                q = [V((x + 1, yf + sgn * 0.01, 4.5 + fl * 3.4)), V((x + 4.5, yf + sgn * 0.01, 4.5 + fl * 3.4)),
                     V((x + 4.5, yf + sgn * 0.01, 6.3 + fl * 3.4)), V((x + 1, yf + sgn * 0.01, 6.3 + fl * 3.4))]
                mb.face(q if sgn < 0 else q[::-1], "_shop" if (k + fl) % 2 else "_shop2")
    mb.to_obj("_street", smooth_deg=10)


def wire(a, b, sag, r=0.012):
    mb = MB()
    pts = []
    for k in range(11):
        t = k / 10
        p = a.lerp(b, t)
        p.z -= sag * 4 * t * (1 - t)
        pts.append(p)
    P.sweep(mb, pts, r, "_wire", n=4, caps=False)
    return mb


def spot(mat_world, energy, col, angle=110):
    L = bpy.data.lights.new("_spot", "SPOT")
    L.energy = energy
    L.color = col
    L.spot_size = math.radians(angle)
    L.spot_blend = 0.6
    L.shadow_soft_size = 0.15
    o = bpy.data.objects.new("_spot", L)
    o.matrix_world = mat_world          # light shines along local -Z = anchor Godot -Z
    # Blender: anchor local Z == Godot +Y? no: anchors store Godot +Z as Blender -Y_local.
    bpy.context.scene.collection.objects.link(o)
    return o


def light_down(loc, energy, col, angle=120):
    L = bpy.data.lights.new("_spot", "SPOT")
    L.energy = energy
    L.color = col
    L.spot_size = math.radians(angle)
    L.spot_blend = 0.7
    L.shadow_soft_size = 0.2
    L.use_shadow = False
    o = bpy.data.objects.new("_spot", L)
    o.location = loc
    bpy.context.scene.collection.objects.link(o)
    return o


def night_street(lib, out):
    street_set(True)
    kit.mat("_wire", "#0b0b0b", 0.6)
    anchors_poles = []
    # far side (y < -16, facing +Y toward the road): utility poles with wires, vending machines
    for k, x in enumerate((-46, -18, 10, 38)):
        pid = "utility_pole_transformer" if k == 1 else "utility_pole"
        anchors_poles.append(place(lib, pid, (x, -16.6, 0.14), math.pi))
    wmb = MB()
    for a, b in zip(anchors_poles[:-1], anchors_poles[1:]):
        for nm in a:
            if nm in b:
                wmb.merge(wire(a[nm].to_translation(), b[nm].to_translation(), 0.55 if "hv" in nm else 0.8,
                               0.014 if "tel" in nm else 0.01))
    wmb.to_obj("_wires", smooth_deg=60)
    for x in (-8.2, -7.2):
        an = place(lib, "vending_machine", (x, -20.6, 0.14), math.pi)
    place(lib, "vending_machine", (-3.0, 4.5, 0.14), 0.0)
    place(lib, "vending_machine", (-1.9, 4.5, 0.14), 0.0)
    # near side: lamps, trees, bus stop, guard pipe, bollards
    lamps = []
    for x in (-40, -14, 12, 38):
        a = place(lib, "lamp_single", (x, 0.55, 0.14), 0.0)
        lamps.append(a["light"].to_translation())
    for x in (-27, 0, 25):
        place(lib, "tree_planter", (x, 1.4, 0.14), 0.3 * x)
    place(lib, "bus_stop", (6.5, 3.2, 0.14), 0.0)
    for x in range(-20, -4, 4):
        place(lib, "guardpipe_4m", (x + 2, 0.45, 0.14), 0.0)
    for x in (16, 17.5, 19):
        place(lib, "bollard", (x, 0.5, 0.14), 0.0)
    # far-side lamps
    for x in (-27, 0, 25):
        a = place(lib, "lamp_single", (x, -16.55, 0.14), math.pi)
        lamps.append(a["light"].to_translation())
    # junction signal (near side, arm over the road, heads face -X toward approaching cars)
    sig = place(lib, "traffic_signal", (30, 0.6, 0.14), 0.0)
    # roadworks in the far lane
    place(lib, "construction_barrier", (-8, -12.5, 0.0), 0.0)
    for k in range(6):
        place(lib, "cone", (-14 + k * 2.4, -11.0 - 0.15 * k, 0.0), 0.0)
    for x in (-30, 4):
        place(lib, "manhole", (x, -4.2, 0.0), 0.0)
    place(lib, "post_flex", (22, -8.0, 0.0), 0.0)
    place(lib, "post_flex", (24, -8.0, 0.0), 0.0)
    night_materials()
    W.preview_materials(True)
    cam = W.setup_render(True, res=(1600, 900), samples=64, ground=False)
    for p in lamps:
        light_down(p + V((0, 0, -0.05)), 6000, (1.0, 0.86, 0.7), 110)
    for an in (sig,):
        p = an["lamp_green"].to_translation()
        W.add_point(p + V((-0.3, 0, 0)), 30, (0.1, 1.0, 0.8), 0.1)
    W.add_area((-2.45, 3.6, 1.3), (-2.45, 0, 0.5), 1.8, 120, (0.9, 0.95, 1.0))
    W.add_area((-7.7, -19.7, 1.3), (-7.7, -16, 0.5), 1.8, 120, (0.9, 0.95, 1.0))
    W.add_point((6.5, 2.7, 2.4), 60, (0.85, 0.92, 1.0), 0.4)
    W.add_point((-8, -12.5, 1.1), 25, (1.0, 0.55, 0.1), 0.05)
    W.aim(cam, (-22, -5.0, 1.9), (2, 1.5, 2.6), 26)
    W.render(os.path.join(out, "props_night_street.png"))
    W.aim(cam, (14.0, -4.0, 1.5), (30, 0.5, 4.2), 30)
    W.render(os.path.join(out, "props_night_signal.png"))
    W.aim(cam, (1.0, -3.0, 1.4), (-6, 4.5, 1.0), 30)
    W.render(os.path.join(out, "props_night_vending.png"))


def lineup(lib, out):
    """Dusk lineup of the small/medium props on a plain sidewalk."""
    W.reset()
    lib = build_library(list(lib.keys()) if isinstance(lib, dict) else lib)
    row = [("utility_pole", 0.0), ("utility_pole_transformer", 3.0), ("lamp_single", 4.0), ("lamp_double", 4.5),
           ("traffic_signal", 4.0), ("tree_planter", 4.5), ("bus_stop", 5.0), ("vending_machine", 3.2),
           ("guardrail_4m", 3.5), ("guardpipe_4m", 4.8), ("sound_wall", 5.0), ("barrier_concrete", 3.5),
           ("construction_barrier", 2.6), ("cone", 1.6), ("post_flex", 1.0), ("post_delineator", 1.0),
           ("bollard", 1.0), ("manhole", 1.6)]
    x = 0.0
    for pid, gap in row:
        x += gap
        place(lib, pid, (x, 0, 0), 0.0)
        x += gap * 0.25
    day_materials()
    W.preview_materials(False)
    cam = W.setup_render(False, res=(1800, 800), samples=48)
    W.aim(cam, (x * 0.5, -62, 9.0), (x * 0.5, 0, 4.0), 30)
    W.render(os.path.join(out, "props_dusk_lineup.png"))
    W.aim(cam, (x - 14, -9, 2.0), (x - 6, 0, 0.6), 30)
    W.render(os.path.join(out, "props_dusk_small.png"))
    W.aim(cam, (9, -16, 7.5), (8, 0, 7.0), 30)
    W.render(os.path.join(out, "props_dusk_poles.png"))


def big(lib_ids, out, night=False):
    W.reset()
    lib = build_library(lib_ids)
    place(lib, "harbor_crane", (0, 0, 0), 0.0)
    for k in range(4):
        for j in range(3):
            for h in range(2 + (k + j) % 2):
                pid = "container_40" if (k + j) % 3 else "container_20"
                place(lib, pid, (-26 + k * 13.0 if pid == "container_40" else -26 + k * 13 - 3, 22 + j * 2.6, h * 2.591), 0.0)
    place(lib, "container_40", (0, -20, 24.0 - 2.6), 0.0)
    place(lib, "gantry", (70, -10, 0), 0.0)
    place(lib, "ped_bridge", (110, -10, 0), math.pi / 2)
    if night:
        night_materials()
    else:
        day_materials()
    W.preview_materials(night)
    cam = W.setup_render(night, res=(1800, 900), samples=48, ground_size=600)
    if night:
        for o in [o for o in bpy.data.objects if o.name.startswith("harbor_crane") and o.type == "MESH"]:
            pass
    W.aim(cam, (95, -120, 22), (5, -5, 36), 30)
    W.render(os.path.join(out, "props_%s_harbor.png" % ("night" if night else "dusk")))
    W.aim(cam, (88, -38, 5), (98, -6, 5.0), 28)
    W.render(os.path.join(out, "props_%s_gantry_bridge.png" % ("night" if night else "dusk")))


def render_all(out):
    os.makedirs(out, exist_ok=True)
    only = os.environ.get("PREVIEW")
    ids = list(P.PROPS.keys())
    if not only or "lineup" in only:
        lineup(ids, out)
    if not only or "big" in only:
        big(["harbor_crane", "container_20", "container_40", "gantry", "ped_bridge"], out)
    if not only or "night" in only:
        lib = build_library(ids)
        night_street(lib, out)
