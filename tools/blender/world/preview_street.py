"""Street vignette preview built from the EXPORTED GLBs (buildings, props, traffic) - previews only.

    blender -b --python tools/blender/world/preview_street.py -- --out <dir> [--quick]

Re-imports assets/world/**.glb and assets/traffic/**.glb (round-trip check of the export), lines a
road with buildings, street furniture and traffic and renders night + dusk stills.
"""

import math
import os
import re
import sys

import bpy
from mathutils import Matrix, Vector as V

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import wkit as W  # noqa: E402

ROOT = W.ROOT
CACHE = {}


def canon_materials():
    """Merge imported 'Facade.001' etc. into one material per contract name, register in kit.MATS,
    and rename the 2nd UV map to UV2 (the importer calls it UVMap.001)."""
    for o in bpy.data.objects:
        if o.type != "MESH":
            continue
        me = o.data
        if len(me.uv_layers) > 1:
            me.uv_layers[1].name = "UV2"
            me.uv_layers[0].name = "UVMap"
        for i, m in enumerate(me.materials):
            if m is None:
                continue
            base = re.sub(r"\.\d+$", "", m.name)
            keep = bpy.data.materials.get(base) or m
            if keep.name != base:
                keep.name = base
            me.materials[i] = keep
            W.kit.MATS[base] = keep


def load(path):
    """Import a GLB once; return its root objects (hidden templates, moved far away)."""
    if path in CACHE:
        return CACHE[path]
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=path)
    new = [o for o in bpy.data.objects if o not in before]
    roots = [o for o in new if o.parent is None]
    CACHE[path] = (roots, new)
    for o in new:
        o.hide_render = True
    return CACHE[path]


def place(path, loc, rz=0.0, skip=("_lod1",), only=None, scale=1.0):
    """Linked-duplicate the meshes of an imported GLB at loc / rotation rz (radians, about Z)."""
    if not os.path.exists(path):
        return []
    roots, objs = load(path)
    M = Matrix.Translation(V(loc)) @ Matrix.Rotation(rz, 4, "Z") @ Matrix.Scale(scale, 4)
    out = []
    for o in objs:
        if o.type != "MESH" or any(o.name.endswith(s) or s in o.name for s in skip):
            continue
        if only and not any(k in o.name for k in only):
            continue
        c = bpy.data.objects.new(o.name + "_p", o.data)
        c.matrix_world = M @ o.matrix_world
        bpy.context.scene.collection.objects.link(c)
        out.append(c)
    return out


def empties(path, prefix):
    roots, objs = load(path)
    return [o for o in objs if o.type == "EMPTY" and o.name.startswith(prefix)]


def B(name):
    return os.path.join(ROOT, "assets", "world", "buildings", name + ".glb")


def P(name):
    return os.path.join(ROOT, "assets", "world", "props", name + ".glb")


def T(name):
    return os.path.join(ROOT, "assets", "traffic", name, name + ".glb")


def street(night=True):
    """Road along X: carriageway |y| < 7, sidewalks to |y| = 11, kerb 0.15."""
    mb = W.MB()
    for s in (-1, 1):
        mb.box(-300, 300, s * 7.0, s * 11.0, 0, 0.15, "Concrete", skip=("-z",))
    mb.box(-300, 300, -60, -11, 0, 0.05, "Concrete", skip=("-z",))
    mb.box(-300, 300, 11, 60, 0, 0.05, "Concrete", skip=("-z",))
    W.ensure("Concrete")
    side = mb.to_obj("_sidewalk")
    road = W.kit.mat("_Road", "#0d0e10", 0.12 if night else 0.55, spec=0.6)
    lane = W.kit.mat("_Lane", "#c8c8c0", 0.4, emit="#ffffff", emit_strength=0.0)
    me = bpy.data.meshes.new("_road")
    me.from_pydata([(-300, -7, 0.01), (300, -7, 0.01), (300, 7, 0.01), (-300, 7, 0.01)], [], [[0, 1, 2, 3]])
    me.materials.append(road)
    bpy.context.scene.collection.objects.link(bpy.data.objects.new("_road", me))
    lm = W.MB()
    for x in range(-300, 300, 8):
        lm.box(x, x + 4, -0.08, 0.08, 0.01, 0.015, "_Lane", skip=("-z",))
    for y in (-6.6, 6.6):
        lm.box(-300, 300, y - 0.08, y + 0.08, 0.01, 0.015, "_Lane", skip=("-z",))
    W.kit.MATS["_Lane"] = lane
    lm.to_obj("_lanes")
    return side


def layout(night=True):
    # north side (front -Y faces the road, no rotation); south side rotated 180 deg
    north = [("shops3", 6), ("pencil", 3.6), ("midrise", 7), ("office70s", 14), ("shops2", 9), ("pencil", 3.6),
             ("mansion", 16), ("shops3", 5), ("midrise", 7), ("tower_hotel", 17)]
    south = [("shops2", 9), ("parking", 15), ("shops3", 5), ("pencil", 3.6), ("dept_store", 24), ("midrise", 7),
             ("office70s", 14), ("tower_glass", 19)]
    for row, ysign in ((north, 1), (south, -1)):
        x = -60.0
        for bid, hw in row:
            if not os.path.exists(B(bid)):
                continue
            d = {"shops3": 12, "pencil": 16, "midrise": 18, "office70s": 20, "shops2": 10, "mansion": 11, "tower_hotel": 28,
                 "parking": 46, "dept_store": 36, "tower_glass": 30}.get(bid, 20)
            front = 11.6 + (1.5 if bid == "mansion" else 0) + (2.1 if bid in ("pencil", "midrise") else 0)
            y = ysign * (front + d / 2)
            x += hw
            place(B(bid), (x, y, 0), 0.0 if ysign > 0 else math.pi)
            x += hw + 0.4
    # skyline behind
    for i, (bid, x, y) in enumerate((("tower_glass", -40, 90), ("tower_hotel", 30, 110), ("tower_glass", 120, 140),
                                     ("tower_hotel", -120, -120), ("tower_glass", 60, -150))):
        place(B(bid), (x, y, 0), 0.3 * i)


def props(night=True):
    """Street furniture along both kerbs (only the ones that exist)."""
    lamps = []
    for x in range(-70, 200, 26):
        for s in (-1, 1):
            if os.path.exists(P("lamp_single")):
                place(P("lamp_single"), (x + (13 if s < 0 else 0), s * 7.6, 0.15), 0.0 if s > 0 else math.pi)
            lamps.append((x + (13 if s < 0 else 0), s * 5.8, 8.5))
    for x in range(-60, 200, 34):
        place(P("utility_pole"), (x, 10.4, 0.15), 0.0)
        place(P("guardpipe_4m"), (x + 10, -7.3, 0.15), math.pi)
    place(P("traffic_signal"), (20, -7.8, 0.15), math.pi)
    place(P("traffic_signal"), (60, 7.8, 0.15), 0.0)
    for k in range(3):
        place(P("vending_machine"), (-28 + k * 1.05, 10.5, 0.15), 0.0)
    place(P("bus_stop"), (40, -8.4, 0.15), math.pi)
    for x in (-10, 30, 70, 110):
        place(P("tree_planter"), (x, -8.6, 0.15), math.pi)
    for k in range(4):
        place(P("cone"), (95 + k * 3, 5.5, 0.01), 0.0)
    place(P("construction_barrier"), (93, 5.0, 0.01), 0.5 * math.pi)
    return lamps


def traffic():
    # front faces -Y in Blender (asset space); rotate +90 deg -> drives toward +X? (front -Y -> +X needs rz=+90)
    lanes = [(3.5, math.pi / 2), (-3.5, -math.pi / 2)]   # keep left: +X-bound traffic on +Y
    cars = [("taxi", 10, 0), ("kei", 40, 1), ("bus", 80, 0), ("hatch", 25, 1), ("truck", 120, 1), ("minivan", 60, 0),
            ("garbage", 150, 0), ("taxi", 0, 1)]
    for kind, x, ln in cars:
        y, rz = lanes[ln]
        place(T(kind), (x, y, 0.01), rz, skip=("_lod1",))


def lights(lamps, night):
    if not night:
        return
    for (x, y, z) in lamps:
        W.add_point((x, y, z), 900, (1.0, 0.82, 0.6), 0.4)
    # neon spill from signs on both sides
    for x in range(-60, 200, 22):
        for s in (-1, 1):
            col = [(1.0, 0.2, 0.6), (0.1, 0.8, 1.0), (0.6, 0.3, 1.0), (1.0, 0.6, 0.2)][(x // 22 + (s > 0)) % 4]
            L = W.add_point((x + 7, s * 12.5, 5.0), 400, col, 1.0)
            L.data.use_shadow = False


def main():
    out = W.arg("--out", "/tmp/street")
    quick = W.arg("--quick")
    W.reset()
    layout()
    lamps = props()
    traffic()
    canon_materials()
    W.preview_materials(night=True)
    cam = W.setup_render(night=True, res=(1280, 720) if quick else (1920, 1080), samples=24 if quick else 64,
                         ground=False)
    street(True)
    lights(lamps, True)
    W.aim(cam, (-40, -3.0, 1.6), (40, 1.0, 9.0), 22)
    W.render(os.path.join(out, "street_night_a.png"))
    W.aim(cam, (-55, -5.0, 12.0), (60, 4.0, 14.0), 20)
    W.render(os.path.join(out, "street_night_b.png"))
    W.aim(cam, (-30, -1.0, 48), (70, 2.0, 0), 24)
    W.render(os.path.join(out, "street_night_aerial.png"))
    if not quick:
        W.set_night(False)
        sun = [o for o in bpy.data.objects if o.name.startswith("_sun")][0]
        sun.data.energy = 3.5
        sun.data.color = (1.0, 0.75, 0.55)
        sun.rotation_euler = (math.radians(72), 0, math.radians(-60))
        bpy.context.scene.world.node_tree.nodes["Background"].inputs[1].default_value = 2.5
        for o in list(bpy.data.objects):
            if o.name.startswith("_pt"):
                bpy.data.objects.remove(o)
        W.aim(cam, (-40, -3.0, 1.6), (40, 1.0, 9.0), 22)
        W.render(os.path.join(out, "street_dusk_a.png"))


if __name__ == "__main__":
    main()
