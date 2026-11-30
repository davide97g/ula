import bpy, sys, glob
src = sys.argv[sys.argv.index("--") + 1]
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=src)
for o in bpy.data.objects:
    print("OBJ", o.type, o.name, "parent", o.parent.name if o.parent else None, "loc", tuple(round(v, 3) for v in o.location), "dims", tuple(round(v, 3) for v in o.dimensions))
    if o.type == "MESH":
        print("   vgroups", len(o.vertex_groups), [g.name for g in o.vertex_groups][:8], "mods", [m.type for m in o.modifiers], "mats", [m.name for m in o.data.materials])
