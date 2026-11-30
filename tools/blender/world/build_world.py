"""Build every world asset (building kit + street props), headless.

    blender -b --python tools/blender/world/build_world.py [-- --render <dir>]

Runs tools/blender/world/buildings.py and tools/blender/world/props.py in separate Blender
processes (each resets its scene), passing the same arguments through. Then, with --render,
renders the street vignette (tools/blender/world/preview_street.py) from the exported GLBs.
"""

import os
import subprocess
import sys

import bpy

HERE = os.path.dirname(os.path.abspath(__file__))
ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []


def run(script, args):
    cmd = [bpy.app.binary_path, "-b", "--factory-startup", "--python", os.path.join(HERE, script), "--"] + args
    print("[build_world] " + " ".join(cmd))
    r = subprocess.run(cmd)
    if r.returncode != 0:
        raise SystemExit("[build_world] %s failed (%d)" % (script, r.returncode))


run("buildings.py", ARGS)
run("props.py", ARGS)
if "--render" in ARGS:
    out = ARGS[ARGS.index("--render") + 1]
    run("preview_street.py", ["--out", out])
