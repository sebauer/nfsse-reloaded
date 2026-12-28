"""Reduces photoscanned stones and small technical things (Poly Haven, CC0) to a few hundred to a few thousand triangles:

  blender --background --python tools/rebuilt/pack_things.py -- <folder of the downloads>

Writes assets/rebuilt/things/things.npz (per thing: vertices, normals, uv, triangles, the texture set) and the sets' pictures
assets/rebuilt/<set>/<set>_{diff,nor,arm}.jpg."""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
import bpy
import numpy as np

import scan_read

SRC = os.path.abspath(sys.argv[sys.argv.index("--") + 1]); OUT = os.path.join(HERE, "..", "..", "assets", "rebuilt")
# set: (download, material, size of the pictures)
SETS = {"boulder": ("namaqualand_boulder_02", "", 1024), "stone": ("namaqualand_boulder_05", "", 512), "cobble": ("namaqualand_rocks_01", "", 512), "branch": ("dry_branches_medium_01", "", 512), "aircon": ("exterior_aircon_unit", "unit_01", 512), "aircon_old": ("exterior_aircon_unit", "rusted_01", 512),
        "utility": ("utility_box_01", "", 512), "can": ("metal_trash_can", "rust", 512), "gutter": ("modular_metal_gutter", "", 512), "carton": ("cardboard_box_01", "", 512), "tarp_car": ("covered_car", "", 1024)}
# thing: (set, object, triangles)
THINGS = {"boulder": ("boulder", "", 2400), "stone": ("stone", "", 1100), "cobble_0": ("cobble", "_a", 260), "cobble_1": ("cobble", "_b", 260), "cobble_2": ("cobble", "_c", 260), "cobble_3": ("cobble", "_d", 260), "branch_0": ("branch", "_a", 620), "branch_1": ("branch", "_b", 420),
          "aircon": ("aircon", "", 1900), "aircon_old": ("aircon_old", "", 1900), "utility": ("utility", "", 1300), "can": ("can", "", 1700), "downpipe": ("gutter", "_section", 150), "downpipe_bend": ("gutter", "_bend", 260), "gutter_outlet": ("gutter", "_funnel", 420), "carton": ("carton", "", 260), "tarp_car": ("tarp_car", "", 3600)}


def reduce(v, u, f, n):
    """Blender's collapse; the seams of the uv stay."""
    me = bpy.data.meshes.new("m"); me.vertices.add(len(v)); me.vertices.foreach_set("co", v.astype(np.float32).ravel()); me.loops.add(len(f) * 3); me.loops.foreach_set("vertex_index", f.astype(np.int32).ravel()); me.polygons.add(len(f)); me.polygons.foreach_set("loop_start", np.arange(0, len(f) * 3, 3, dtype=np.int32)); me.update(calc_edges=True)
    me.uv_layers.new().data.foreach_set("uv", u[f.ravel()].astype(np.float32).ravel()); me.polygons.foreach_set("use_smooth", np.ones(len(f), bool)); o = bpy.data.objects.new("o", me); bpy.context.scene.collection.objects.link(o); bpy.context.view_layer.objects.active = o; o.select_set(True)
    bpy.ops.object.mode_set(mode="EDIT"); bpy.ops.mesh.select_all(action="SELECT"); bpy.ops.mesh.remove_doubles(threshold=1e-5); bpy.ops.object.mode_set(mode="OBJECT")
    d = o.modifiers.new("d", "DECIMATE"); d.ratio = min(n / len(o.data.polygons), 1.0); d.use_collapse_triangulate = True; e = o.evaluated_get(bpy.context.evaluated_depsgraph_get()).to_mesh(); e.calc_loop_triangles()
    m = len(e.loops); vi = np.zeros(m, int); e.loops.foreach_get("vertex_index", vi); co = np.zeros(len(e.vertices) * 3); e.vertices.foreach_get("co", co); no = np.zeros(len(e.vertices) * 3); e.vertices.foreach_get("normal", no); uv = np.zeros(m * 2); e.uv_layers[0].data.foreach_get("uv", uv); t = np.zeros(len(e.loop_triangles) * 3, int); e.loop_triangles.foreach_get("loops", t)
    p = np.concatenate([co.reshape(-1, 3)[vi], no.reshape(-1, 3)[vi], uv.reshape(-1, 2)], 1); q, inv = np.unique(np.round(p, 5), axis=0, return_inverse=True); bpy.data.objects.remove(o)
    return q[:, :3], q[:, 3:6], q[:, 6:8], inv.ravel()[t].reshape(-1, 3)


def picture(src, to, size, colour):
    i = bpy.data.images.load(src); i.scale(size, size); i.file_format = "JPEG"; i.filepath_raw = to; i.save(quality=88)


bpy.ops.wm.read_factory_settings(use_empty=True); npz = {}
for name, (folder, mat, size) in SETS.items():
    to = os.path.join(OUT, name); os.makedirs(to, exist_ok=True); p = next(q for q in scan_read.load(os.path.join(SRC, folder)) if mat in q[1])[2]
    for k in ("diff", "nor", "arm"):
        if p[k]: picture(p[k], os.path.join(to, f"{name}_{k}.jpg"), size, k == "diff")
for name, (st, obj, n) in THINGS.items():
    folder, mat, _ = SETS[st]; q = [p for p in scan_read.load(os.path.join(SRC, folder)) if mat in p[1] and (p[0].endswith(obj) or not obj)]; k = 0; V, U, F = [], [], []
    for p in q: V.append(p[3]); U.append(p[5]); F.append(p[6] + k); k += len(p[3])
    v, nn, u, f = reduce(np.concatenate(V), np.concatenate(U), np.concatenate(F), n); c = (v.min(0) + v.max(0)) / 2; c[1] = v[:, 1].min(); v = v - c
    npz[name + "_v"], npz[name + "_n"], npz[name + "_u"], npz[name + "_f"] = v.astype(np.float32), nn.astype(np.float32), u.astype(np.float32), f.astype(np.uint16); npz[name + "_set"] = np.array(st); print(name, len(f), "triangles", np.round(v.max(0) - v.min(0), 2), flush=True)
os.makedirs(os.path.join(OUT, "things"), exist_ok=True); np.savez_compressed(os.path.join(OUT, "things", "things.npz"), **npz)
