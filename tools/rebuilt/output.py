"""Blender side of the Rebuilt generator: meshes, GLB files, the .blend to look at. Everything handed over is in
Reloaded's axes; Blender gets (x, -z, y), which its glTF exporter turns back."""
import json
import os

import bpy
import numpy as np


def to_blender(v):
    v = np.asarray(v, float)
    return np.stack([v[..., 0], -v[..., 2], v[..., 1]], -1)


def material(name):
    m = bpy.data.materials.get(name)
    if m is None:
        m = bpy.data.materials.new(name)
        m.use_nodes = True
        nt = m.node_tree; b = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
        a = nt.nodes.new("ShaderNodeVertexColor"); a.layer_name = "Color"
        nt.links.new(a.outputs["Color"], b.inputs["Base Color"])
        b.inputs["Roughness"].default_value = 0.85
    return m


def mesh(name, v, f, corner=None, point=None, smooth=None, normals=None, uvs=(), mat="rb_solid"):
    """`corner`: (m, 3, 4) colours per triangle corner, or `point`: (n, 4) per vertex. `uvs`: (n, 2) arrays."""
    me = bpy.data.meshes.new(name)
    f = np.asarray(f, np.int32); n, m = len(v), len(f)
    me.vertices.add(n); me.vertices.foreach_set("co", to_blender(v).astype(np.float32).ravel())
    me.loops.add(m * 3); me.loops.foreach_set("vertex_index", f.ravel())
    me.polygons.add(m); me.polygons.foreach_set("loop_start", np.arange(0, m * 3, 3, dtype=np.int32))
    me.update(calc_edges=True)
    if corner is not None:
        a = me.color_attributes.new("Color", "FLOAT_COLOR", "CORNER"); a.data.foreach_set("color", np.asarray(corner, np.float32).ravel())
    if point is not None:
        a = me.color_attributes.new("Color", "FLOAT_COLOR", "POINT"); a.data.foreach_set("color", np.asarray(point, np.float32).ravel())
    if me.color_attributes:
        me.color_attributes.active_color_index = 0; me.color_attributes.render_color_index = 0
    for i, uv in enumerate(uvs):
        q = np.asarray(uv, np.float32)[f.ravel()].copy(); q[:, 1] = 1.0 - q[:, 1]           # (the exporter flips v)
        me.uv_layers.new(name=f"UV{i}").data.foreach_set("uv", q.ravel())
    if smooth is None:
        smooth = np.ones(m, bool)
    me.polygons.foreach_set("use_smooth", np.broadcast_to(smooth, (m,)).astype(bool))
    if normals is not None:
        me.normals_split_custom_set_from_vertices(to_blender(normals).tolist())
    me.materials.append(material(mat))
    return me


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def collection(name, parent=None):
    c = bpy.data.collections.get(name)
    if c is None:
        c = bpy.data.collections.new(name); (parent or bpy.context.scene.collection).children.link(c)
    return c


def add(coll, name, me):
    o = bpy.data.objects.new(name, me); coll.objects.link(o)
    return o


def export(path, objects):
    """Writes the objects as one GLB."""
    bpy.ops.object.select_all(action="DESELECT")
    for o in objects: o.select_set(True)
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", use_selection=True, export_yup=True, export_apply=False, export_normals=True,
        export_texcoords=True, export_vertex_color="ACTIVE", export_all_vertex_colors=False, export_materials="EXPORT", export_animations=False,
        export_skins=False, export_morph=False, export_cameras=False, export_lights=False, export_extras=False)


def instances(coll, lib, rows, tag):
    """The plants, lamps, houses ... as linked objects, for looking at the .blend (the GLBs do not carry them)."""
    for shape, q in rows.items():
        me = lib[shape]
        for i, r in enumerate(q):
            o = bpy.data.objects.new(f"{tag}.{shape}.{i}", me)
            o.location = (r[0], -r[2], r[1]); o.rotation_euler = (0, 0, r[3]); o.scale = (r[4], r[4], r[5])
            coll.objects.link(o)


def save_json(path, d):
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        json.dump(d, f, separators=(",", ":"))


def view_setup(scene_far=40000):
    """A sun and a sky-blue world, clip distances that suit an 11 km course."""
    w = bpy.data.worlds.new("sky"); bpy.context.scene.world = w; w.use_nodes = True
    w.node_tree.nodes["Background"].inputs[0].default_value = (0.45, 0.65, 0.95, 1)
    s = bpy.data.lights.new("sun", "SUN"); s.energy = 3.5
    o = bpy.data.objects.new("sun", s); o.rotation_euler = (0.85, 0, 2.3); bpy.context.scene.collection.objects.link(o)
    for scr in bpy.data.screens:
        for ar in scr.areas:
            for sp in ar.spaces:
                if sp.type == "VIEW_3D":
                    sp.clip_end = scene_far; sp.clip_start = 0.5; sp.shading.color_type = "VERTEX"


def save_blend(path):
    if os.path.exists(path): os.remove(path)
    bpy.ops.wm.save_as_mainfile(filepath=path, compress=True)
