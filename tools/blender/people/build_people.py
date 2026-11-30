"""Dress Quaternius' Universal Base Characters (CC0) for Le Alte and export them for Godot.

The free base bodies are undressed: this script derives clothes from the body mesh itself
(regions by bone weight, smoothed so muscles don't show through, pushed out along the
normals, same skin weights so they follow every animation): a top (torso + upper arms),
sleeves (forearms, hidden for a tee), trousers, shoes, plus a cap and the hairstyles, all
on the body's armature. Fabric surfaces are plain white: Godot tints them per person.

    blender -b --python tools/blender/people/build_people.py -- <Base Characters dir> <Hairstyles Origin-at-0 glTF dir> <out dir>

Outputs <out>/people_male.glb and <out>/people_female.glb (no animations: they come from
the Universal Animation Library, same skeleton).
"""
import math
import os
import sys

import bmesh
import bpy
from mathutils import Vector

args = sys.argv[sys.argv.index("--") + 1:]
BASE, HAIR, OUT = args[0], args[1], args[2]

TOP = {"spine_01", "spine_02", "spine_03", "clavicle_l", "clavicle_r", "upperarm_l", "upperarm_r"}
SLEEVE = {"lowerarm_l", "lowerarm_r"}
PANTS = {"thigh_l", "thigh_r", "calf_l", "calf_r"}
SHOES = {"foot_l", "foot_r", "ball_l", "ball_r", "ball_leaf_l", "ball_leaf_r"}
# outward offset (m) and smoothing iterations per garment
GARMENTS = {"Top": (0.034, 45), "Sleeves": (0.026, 20), "Pants": (0.03, 40), "Shoes": (0.026, 12)}
HAIRS = {"male": ["Hair_Buzzed", "Hair_SimpleParted", "Hair_Beard"],
         "female": ["Hair_Long", "Hair_Buns", "Hair_BuzzedFemale"]}


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def mat(name, color, rough=0.9):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes.get("Principled BSDF")
    b.inputs["Base Color"].default_value = (*color, 1.0)
    b.inputs["Roughness"].default_value = rough
    return m


def region_of(obj, v, groups):
    """Garment a vertex belongs to, by its strongest bone (waist split on the pelvis)."""
    best, bw = None, 0.0
    for g in v.groups:
        if g.weight > bw:
            bw, best = g.weight, groups[g.group]
    z = v.co.z
    if best in SHOES:
        return "Shoes"
    if best in PANTS:
        return "Pants"
    if best == "pelvis":
        return "Top" if z > 1.0 * HSCALE else "Pants"
    if best in TOP:
        return "Top"
    if best in SLEEVE:
        return "Sleeves"
    return None


def garment(body, name, arm):
    groups = {g.index: g.name for g in body.vertex_groups}
    bones = {"Top": TOP, "Sleeves": SLEEVE, "Pants": PANTS, "Shoes": SHOES}[name]
    keep = set()
    for v in body.data.vertices:
        if region_of(body, v, groups) == name:
            keep.add(v.index)
            continue
        # overlap with the neighbouring garment (no gaps at waist / elbows / ankles)
        w = sum(g.weight for g in v.groups if groups[g.group] in bones)
        if w >= 0.2:
            keep.add(v.index)
        z = v.co.z / HSCALE
        if name == "Top" and z > 0.9 and region_of(body, v, groups) == "Pants":
            keep.add(v.index)
        if name == "Pants" and 0.9 < z < 1.06:
            keep.add(v.index)
    if name == "Top":   # clean collar: nothing that follows the neck
        for v in body.data.vertices:
            if sum(g.weight for g in v.groups if groups[g.group] in ("neck_01", "Head")) > 0.12:
                keep.discard(v.index)
    if not keep:
        return None
    me = body.data.copy()
    ob = bpy.data.objects.new(name, me)
    bpy.context.collection.objects.link(ob)
    ob.parent = arm
    for vg in body.vertex_groups:
        ob.vertex_groups.new(name=vg.name)
    # copy weights (mesh copy keeps deform data in the mesh, groups by index)
    bm = bmesh.new()
    bm.from_mesh(me)
    drop = [f for f in bm.faces if not all(v.index in keep for v in f.verts)]
    bmesh.ops.delete(bm, geom=drop, context="FACES")
    loose = [v for v in bm.verts if not v.link_faces]
    bmesh.ops.delete(bm, geom=loose, context="VERTS")
    bm.to_mesh(me)
    bm.free()
    off, it = GARMENTS[name]
    # smooth away the anatomy (Taubin: lambda/mu, keeps the volume), then push out
    nb = {v.index: [] for v in me.vertices}
    for e in me.edges:
        a, b = e.vertices
        nb[a].append(b)
        nb[b].append(a)
    for _ in range(it):
        for fac in (0.5, -0.53):
            co = {v.index: v.co.copy() for v in me.vertices}
            for v in me.vertices:
                n = nb[v.index]
                if len(n) >= 3:
                    avg = sum((co[i] for i in n), Vector()) / len(n)
                    v.co = co[v.index] + (avg - co[v.index]) * fac
    me.update()
    me.calc_normals_split() if hasattr(me, "calc_normals_split") else None
    for v in me.vertices:
        v.co += v.normal * off
    if name == "Pants":   # a bit baggier below the knee
        for v in me.vertices:
            if v.co.z < 0.55 * HSCALE:
                v.co += Vector((v.normal.x, v.normal.y, 0)) * 0.02
    if name == "Top":     # hoodie hem: loose over the belt
        for v in me.vertices:
            if v.co.z < 1.08 * HSCALE:
                v.co += Vector((v.normal.x, v.normal.y, 0)) * 0.025
    me.materials.clear()
    me.materials.append(FABRIC[name])
    for p in me.polygons:
        p.use_smooth = True
        p.material_index = 0
    mod = ob.modifiers.new("Armature", "ARMATURE")
    mod.object = arm
    return ob


def head_mesh(name, src_path, arm, head_bone="Head"):
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=src_path)
    new = [o for o in bpy.data.objects if o not in before]
    out = None
    for o in new:
        if o.type == "MESH":
            o.name = name
            o.parent = arm
            vg = o.vertex_groups.new(name=head_bone)
            vg.add(range(len(o.data.vertices)), 1.0, "REPLACE")
            m = o.modifiers.new("Armature", "ARMATURE")
            m.object = arm
            out = o
        else:
            bpy.data.objects.remove(o)
    return out


def cap(arm, body):
    """Baseball cap fitted on the real skull: dome over the head verts above the brow, visor
    out of the forehead (front = -Y in Blender)."""
    groups = {g.index: g.name for g in body.vertex_groups}
    pts = []
    for v in body.data.vertices:
        w = max((g.weight for g in v.groups if groups[g.group] == "Head"), default=0.0)
        if w > 0.6:
            pts.append(v.co.copy())
    top = max(p.z for p in pts)
    brow = top - 0.115 * HSCALE
    skull = [p for p in pts if p.z > brow]
    xs = [p.x for p in skull]
    ys = [p.y for p in skull]
    cx, cy = (min(xs) + max(xs)) / 2, (min(ys) + max(ys)) / 2
    rx, ry = (max(xs) - min(xs)) / 2 + 0.018, (max(ys) - min(ys)) / 2 + 0.018
    rz = top - brow + 0.02
    bpy.ops.mesh.primitive_uv_sphere_add(segments=24, ring_count=12, radius=1.0, location=(0, 0, 0))
    c = bpy.context.active_object
    c.name = "Cap"
    bm = bmesh.new()
    bm.from_mesh(c.data)
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if v.co.z < -0.02], context="VERTS")
    for v in bm.verts:
        v.co = Vector((cx + v.co.x * rx, cy + v.co.y * ry, brow - 0.01 + max(v.co.z, 0.0) * rz))
    # visor: a flat curved plate from the front rim, slightly down
    front = cy - ry
    ring = []
    n = 12
    for i in range(n + 1):
        a = math.pi * (0.18 + 0.64 * i / n)          # front arc
        x = cx + math.cos(a) * rx * 0.98
        y = cy - math.sin(a) * ry * 0.98
        ring.append((x, y))
    inner = [bm.verts.new((x, y, brow + 0.012)) for x, y in ring]
    outer = []
    for x, y in ring:
        d = Vector((x - cx, y - cy, 0)).normalized()
        outer.append(bm.verts.new((x + d.x * 0.065, y + d.y * 0.075 - 0.015, brow + 0.002)))
    for i in range(n):
        bm.faces.new((inner[i], inner[i + 1], outer[i + 1], outer[i]))
    bm.to_mesh(c.data)
    bm.free()
    for p in c.data.polygons:
        p.use_smooth = True
    c.data.materials.clear()
    c.data.materials.append(FABRIC["Cap"])
    c.parent = arm
    vg = c.vertex_groups.new(name="Head")
    vg.add(range(len(c.data.vertices)), 1.0, "REPLACE")
    m = c.modifiers.new("Armature", "ARMATURE")
    m.object = arm
    return c


def build(sex):
    global HSCALE, FABRIC
    reset()
    FABRIC = {"Top": mat("Fabric_Top", (1, 1, 1)), "Sleeves": mat("Fabric_Top", (1, 1, 1)),
              "Pants": mat("Fabric_Pants", (1, 1, 1)), "Shoes": mat("Fabric_Shoes", (1, 1, 1), 0.6),
              "Cap": mat("Fabric_Cap", (1, 1, 1))}
    FABRIC["Sleeves"] = FABRIC["Top"]
    src = os.path.join(BASE, "Superhero_%s_FullBody.gltf" % ("Male" if sex == "male" else "Female"))
    bpy.ops.import_scene.gltf(filepath=src)
    for o in list(bpy.data.objects):
        if o.type == "MESH" and o.parent is None:
            bpy.data.objects.remove(o)   # bone display shape
    arm = next(o for o in bpy.data.objects if o.type == "ARMATURE")
    body = next(o for o in bpy.data.objects if o.type == "MESH" and o.name.lower().startswith("superhero"))
    body.name = "Body"
    HSCALE = body.dimensions.z / 1.82
    for g in ["Top", "Sleeves", "Pants", "Shoes"]:
        garment(body, g, arm)
    # skin under the clothes is never seen: drop it (no poke-through). Forearms stay (tees).
    groups = {g.index: g.name for g in body.vertex_groups}
    covered = {v.index for v in body.data.vertices if region_of(body, v, groups) in ("Top", "Pants", "Shoes")}
    bm = bmesh.new()
    bm.from_mesh(body.data)
    bm.verts.ensure_lookup_table()
    drop = [f for f in bm.faces if all(v.index in covered for v in f.verts)]
    bmesh.ops.delete(bm, geom=drop, context="FACES")
    bm.to_mesh(body.data)
    bm.free()
    # head centre from the Head bone
    cap(arm, body)
    for h in HAIRS[sex]:
        p = os.path.join(HAIR, h + ".gltf")
        if os.path.exists(p):
            head_mesh(h, p, arm)
    for img in bpy.data.images:   # web build: 1k textures are plenty for a person on screen
        if img.size[0] > 1024:
            img.scale(1024, 1024)
            img.pack()
    os.makedirs(OUT, exist_ok=True)
    out = os.path.join(OUT, "people_%s.glb" % sex)
    bpy.ops.export_scene.gltf(filepath=out, export_format="GLB", export_animations=False,
                              export_skins=True, export_apply=False, export_yup=True)
    print("WROTE", out, [o.name for o in bpy.data.objects])
    if len(args) > 3:
        preview(arm, os.path.join(args[3], "people_%s.png" % sex))


def preview(arm, path):
    scn = bpy.context.scene
    scn.render.engine = "BLENDER_EEVEE_NEXT" if "BLENDER_EEVEE_NEXT" in [e.identifier for e in bpy.types.RenderSettings.bl_rna.properties["engine"].enum_items] else "BLENDER_EEVEE"
    scn.render.resolution_x = 900
    scn.render.resolution_y = 900
    for o in bpy.data.objects:
        if o.name in ("Hair_Beard", "Hair_SimpleParted", "Hair_Long", "Hair_Buns", "Hair_BuzzedFemale"):
            o.hide_render = True
    cols = {"Fabric_Cap": (0.85, 0.1, 0.25), "Fabric_Top": (0.05, 0.05, 0.06), "Fabric_Pants": (0.25, 0.3, 0.42), "Fabric_Shoes": (0.95, 0.95, 0.95)}
    for m in bpy.data.materials:
        if m.name in cols:
            m.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (*cols[m.name], 1)
    cam = bpy.data.objects.new("Cam", bpy.data.cameras.new("Cam"))
    scn.collection.objects.link(cam)
    cam.location = (0.55, -0.85, 1.75)
    cam.rotation_euler = (math.radians(88), 0, math.radians(33))
    scn.camera = cam
    sun = bpy.data.objects.new("Sun", bpy.data.lights.new("Sun", "SUN"))
    sun.data.energy = 4
    sun.rotation_euler = (math.radians(50), 0, math.radians(30))
    scn.collection.objects.link(sun)
    w = bpy.data.worlds.new("W")
    w.use_nodes = True
    w.node_tree.nodes["Background"].inputs["Color"].default_value = (0.5, 0.55, 0.6, 1)
    scn.world = w
    scn.render.filepath = path
    bpy.ops.render.render(write_still=True)


build("male")
build("female")
