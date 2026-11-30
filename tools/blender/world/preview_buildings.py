"""Preview stills for the building kit (not part of the assets). Called by buildings.py --render."""
import math
import os

import bpy
from mathutils import Matrix, Vector as V

import wkit as W


def _set_visible(objs, vis):
    for o in objs:
        o.hide_render = not vis


def _street(night):
    """Wet road strip + sidewalks in front of the building row (road along X at y < 0)."""
    mb = W.MB()
    mb.box(-400, 400, -40, -26, 0, 0.15, "Concrete", skip=("-z",))
    mb.box(-400, 400, -12, -6, 0, 0.15, "Concrete", skip=("-z",))
    o = mb.to_obj("_street")
    road = W.kit.mat("_Road", "#121316", 0.18 if night else 0.6)
    me = bpy.data.meshes.new("_road")
    me.from_pydata([(-400, -26, 0.02), (400, -26, 0.02), (400, -12, 0.02), (-400, -12, 0.02)], [], [[0, 1, 2, 3]])
    me.materials.append(road)
    r = bpy.data.objects.new("_road", me)
    bpy.context.scene.collection.objects.link(r)
    return [o, r]


def place(objs, loc, rz=0.0):
    M = Matrix.Translation(V(loc)) @ Matrix.Rotation(rz, 4, "Z")
    for o in objs:
        if o.parent is None:
            o.matrix_world = M @ o.matrix_world


def render_all(built, rdir, only_street=False):
    os.makedirs(rdir, exist_ok=True)
    W.preview_materials(night=True)
    cam = W.setup_render(night=True, res=(1400, 900), samples=32)
    lods = {bid: [o for o in objs if o.name.endswith("_lod1")] for bid, objs in built.items()}
    for objs in lods.values():
        _set_visible(objs, False)
    # per-building: night 3/4 front + day-ish view (day uses a strong sun so shapes read)
    sun = [o for o in bpy.data.objects if o.name.startswith("_sun")][0]
    kit_objs = built.pop("rooftop_kit", None)
    if kit_objs:
        _set_visible(kit_objs, False)
    for bid, objs in built.items():
        if only_street:
            break
        for other, oo in built.items():
            _set_visible([o for o in oo if not o.name.endswith("_lod1")], other == bid)
        o0 = [o for o in objs if o.name == bid][0]
        lo, hi = W.bounds([o0])
        h = hi.z
        size = max(hi.x - lo.x, hi.y - lo.y, h * 0.75)
        dist = size * 1.55 + 10
        tgt = (0, 0, h * 0.45)
        W.aim(cam, (dist * 0.55, -dist, max(2.0, h * 0.18)), tgt, 28)
        lamps = [W.add_point((x, -14, 6), 1500, (1.0, 0.78, 0.5), 0.3) for x in (-20, 0, 20)]
        W.render(os.path.join(rdir, "bld_%s_night.png" % bid))
        for l in lamps:
            bpy.data.objects.remove(l)
        # dusk/day
        W.set_night(False)
        sun.data.energy = 4.5
        sun.data.color = (1.0, 0.88, 0.74)
        sun.rotation_euler = (math.radians(50), 0, math.radians(-35))
        bpy.context.scene.world.node_tree.nodes["Background"].inputs[1].default_value = 2.5
        W.aim(cam, (-dist * 0.6, -dist * 0.9, h * 0.35 + 4), tgt, 28)
        W.render(os.path.join(rdir, "bld_%s_day.png" % bid))
        # LOD1 next to it
        _set_visible([o0], False)
        _set_visible(lods[bid], True)
        W.render(os.path.join(rdir, "bld_%s_lod1.png" % bid))
        _set_visible(lods[bid], False)
        W.set_night(True)
        sun.data.energy = 0.04
        sun.data.color = (0.55, 0.62, 1.0)
        sun.rotation_euler = (0.9, 0.2, 2.6)
        bpy.context.scene.world.node_tree.nodes["Background"].inputs[1].default_value = 1.0

    if kit_objs:
        for oo in built.values():
            _set_visible(oo, False)
        _set_visible(kit_objs, True)
        x = 0.0
        for o in kit_objs:
            if o.parent is None and o.type == "MESH":
                lo, hi = W.bounds([o])
                x += -lo.x + 1.5
                o.location.x += x
                x += hi.x
        W.set_night(False)
        sun.data.energy = 4.5
        sun.rotation_euler = (math.radians(50), 0, math.radians(-35))
        bpy.context.scene.world.node_tree.nodes["Background"].inputs[1].default_value = 2.5
        W.aim(cam, (x / 2, -38, 14), (x / 2, 0, 2.5), 32)
        W.render(os.path.join(rdir, "rooftop_kit_day.png"))
