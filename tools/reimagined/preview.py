"""Quick looks at a built world without the game: renders views from the saved .blend (a working aid).

  blender --background <T>.blend --python tools/reimagined/preview.py -- --track=CL1 --out=<folder> --nodes=36,393,1276
          [--back] [--up=<m above the road>] [--cam=x,y,z,tx,ty,tz]

--nodes: from behind the road's nodes along the course (--back: against it); --cam: one view between two points in
Reloaded's axes."""
import json
import math
import os
import sys

import bpy
from mathutils import Vector

A = {}
for q in sys.argv[sys.argv.index("--") + 1:]:
    k, _, v = q.lstrip("-").partition("="); A[k] = v or True
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
d = json.load(open(os.path.join(ROOT, "gamedata", "tracks", A["track"], A["track"] + "_road.json")))
P = lambda x, y, z: Vector((x, -z, y))
sc = bpy.context.scene
sc.render.engine = "BLENDER_EEVEE"
sc.render.resolution_x, sc.render.resolution_y = 960, 540
sc.eevee.taa_render_samples = 8
sc.view_settings.view_transform = "Standard"; sc.view_settings.exposure = -0.3
w = bpy.data.materials.get("rb_water")
if w:
    b = next(n for n in w.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    for l in list(b.inputs["Base Color"].links): w.node_tree.links.remove(l)
    b.inputs["Base Color"].default_value = (0.02, 0.25, 0.35, 1); b.inputs["Roughness"].default_value = 0.4
cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam")); sc.collection.objects.link(cam); sc.camera = cam
cam.data.angle = math.radians(96); cam.data.clip_end = 40000; cam.data.clip_start = 0.3


def shoot(eye, to, name):
    cam.location = eye; cam.rotation_euler = (to - eye).to_track_quat("-Z", "Y").to_euler()
    sc.render.filepath = os.path.join(A["out"], name + ".png"); bpy.ops.render.render(write_still=True)


if "cam" in A:
    c = [float(q) for q in A["cam"].split(",")]; shoot(P(*c[:3]), P(*c[3:]), "view")
for n in [int(q) for q in str(A.get("nodes", "")).split(",") if q]:
    h = -d["heading"][n] + (math.pi if "back" in A else 0); x, y, z = -d["x"][n], d["y"][n], d["z"][n]; up = float(A.get("up", 2.6))
    m = min(max(n + (-4 if "back" in A else 4), 0), d["count"] - 1)
    shoot(P(x - 7 * math.sin(h), y + up, z - 7 * math.cos(h)), P(x + 20 * math.sin(h), d["y"][m] + 1.2, z + 20 * math.cos(h)), f"node_{n}" + ("_back" if "back" in A else ""))
