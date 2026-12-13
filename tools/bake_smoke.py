"""Bakes the tyre smoke flipbook of particles.gd: a Mantaflow smoke puff, rendered as an 8 x 8 flipbook six times,
once per light direction, and packed into two six-way lighting textures (the layout of Unity's six-way smoke):

    fx/smoke_sixway_a.png  R = lit from the right   G = from the top     B = from behind   A = alpha (coverage)
    fx/smoke_sixway_b.png  R = lit from the left    G = from the bottom  B = from the front A = 1 (spare)

Directions are relative to the camera (right / top = the frame's +x / +y; behind = the light shines through the puff
towards the camera; front = from the camera's side). Light values are stored unpremultiplied (light per unit of
coverage, 0 ... 1 after one common scale for all six maps) and gamma 2 encoded (stored = sqrt(value), the shader
squares it), alpha is linear. Own work (CC BY-NC-SA 4.0, LICENSE-assets); docs/GRAPHICS.md "Particle effects".

Run (Blender 4.2+ / 5.x, no add-ons; Cycles on the CPU, or the GPU when one is set up in Blender's preferences):
    blender --background --factory-startup --python tools/bake_smoke.py -- <out dir> [--quick]
--quick: low resolution and 32 px frames (checks the script in a minute); --px=, --res=, --samples= override the
frame size, the simulation resolution and the render samples (tests). Everything else is fixed below, so the
result is reproducible (the simulation is deterministic for one Blender version).
"""
import math
import os
import shutil
import sys
import tempfile
import time

import bpy
import numpy as np
from mathutils import Vector

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT = os.path.abspath(ARGS[0] if ARGS and not ARGS[0].startswith("--") else "fx")
QUICK = "--quick" in ARGS

GRID = 8                    # flipbook columns = rows
FRAME_PX = 32 if QUICK else 256
SIM_RES = 40 if QUICK else 112   # domain resolution (voxels along the largest side)
NOISE_UPRES = 0 if QUICK else 2  # Mantaflow wavelet noise on top (0 = off)
DOMAIN = 2.4                # m, cube side (the frame shows the whole domain: orthographic camera)
SOURCE_R = 0.28             # m, the emitting sphere
SOURCE_FRAMES = 10          # the source emits during the first frames ...
SIM_FRAMES = (6, 100)       # ... flipbook frames are taken evenly from this range of sim frames
OUT_VEL = 1.6               # m/s initial velocity along the source's normals (the puff bursts outwards) ...
RAND_VEL = 0.6              # ... plus this much random
VORTICITY = 0.35            # curls
TURB = (0.5, 0.3, 2)        # turbulence force field: strength, size (m), noise seed: breaks the burst into billows
DISSOLVE = 90               # frames: the smoke slowly thins out (slow dissolve)
ANISOTROPY = 0.0            # scattering phase (0 = even: a puff lit from the camera's side is as bright as real smoke)
VOLUME_BOUNCES = 3          # multiple scattering inside the puff (bright, not a hard-shadowed solid)
DENSITY = 22.0              # volume shader density multiplier (opacity of the rendered puff)
SAMPLES = 8 if QUICK else 96
for _a in ARGS:                 # overrides for tests: --px=<frame px> --res=<sim res> --samples=<n>
    if _a.startswith("--px="): FRAME_PX = int(_a[5:])
    if _a.startswith("--res="): SIM_RES = int(_a[6:])
    if _a.startswith("--samples="): SAMPLES = int(_a[10:])
SUN = 4.0                   # sun strength of each light pass (only the common scale below matters)
EDGE = (0.03, 0.3)          # alpha range over which the light maps go from the frame's mean to the rendered value
SCALE_PCT = 99.5            # the light maps are scaled so that this percentile of the covered texels is 1


def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def setup_sim(cache_dir):
    sc = bpy.context.scene
    sc.frame_start = 1
    sc.frame_end = SIM_FRAMES[1]
    sc.render.fps = 30
    sc.gravity = (0.0, 0.0, 0.0)            # no buoyancy direction: the puff billows evenly (the particle rises)
    bpy.ops.mesh.primitive_cube_add(size=DOMAIN, location=(0, 0, 0))
    dom = bpy.context.active_object
    dom.name = "domain"
    md = dom.modifiers.new("Fluid", "FLUID")
    md.fluid_type = "DOMAIN"
    ds = md.domain_settings
    ds.domain_type = "GAS"
    ds.resolution_max = SIM_RES
    ds.cache_directory = cache_dir
    ds.cache_type = "ALL"
    ds.cache_frame_start = 1
    ds.cache_frame_end = SIM_FRAMES[1]
    ds.alpha = 0.0                          # density buoyancy
    ds.beta = 0.0                           # heat buoyancy
    ds.vorticity = VORTICITY
    ds.use_dissolve_smoke = True
    ds.dissolve_speed = DISSOLVE
    ds.use_dissolve_smoke_log = True
    ds.use_adaptive_domain = False
    for side in ("front", "back", "right", "left", "top", "bottom"):   # open borders: no smoke piles up at a wall
        setattr(ds, "use_collision_border_" + side, False)
    ds.use_noise = NOISE_UPRES > 0
    if NOISE_UPRES > 0:
        ds.noise_scale = NOISE_UPRES
        ds.noise_strength = 1.2
    bpy.ops.mesh.primitive_uv_sphere_add(radius=SOURCE_R, location=(0, 0, 0), segments=24, ring_count=12)
    src = bpy.context.active_object
    src.name = "source"
    mf = src.modifiers.new("Fluid", "FLUID")
    mf.fluid_type = "FLOW"
    fs = mf.flow_settings
    fs.flow_type = "SMOKE"
    fs.flow_behavior = "INFLOW"
    fs.flow_source = "MESH"
    fs.surface_distance = 0.6
    fs.use_initial_velocity = True
    fs.velocity_normal = OUT_VEL
    fs.velocity_random = RAND_VEL
    fs.smoke_color = (1.0, 1.0, 1.0)
    fs.density = 1.0
    fs.temperature = 0.0
    # emit during the first SOURCE_FRAMES only: the flow is switched off by a keyframe
    fs.use_inflow = True
    fs.keyframe_insert("use_inflow", frame=SOURCE_FRAMES)
    fs.use_inflow = False
    fs.keyframe_insert("use_inflow", frame=SOURCE_FRAMES + 1)
    src.hide_render = True
    # a turbulence field over the domain (Mantaflow follows force fields): the even burst breaks up into billows
    bpy.ops.object.effector_add(type="TURBULENCE", location=(0, 0, 0))
    tu = bpy.context.active_object
    tu.field.strength = TURB[0]
    tu.field.size = TURB[1]
    tu.field.seed = TURB[2]
    tu.field.flow = 0.0
    return dom, src


def bake(dom):
    t0 = time.time()
    bpy.context.view_layer.objects.active = dom
    dom.select_set(True)
    with bpy.context.temp_override(object=dom, active_object=dom, selected_objects=[dom]):
        r = bpy.ops.fluid.bake_all()
    print("bake_smoke: simulation %s in %.0f s" % (r, time.time() - t0), flush=True)


def setup_render(dom):
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    cy = sc.cycles
    cy.samples = SAMPLES
    cy.use_denoising = True
    cy.volume_step_rate = 1.0 if not QUICK else 4.0
    cy.volume_max_steps = 512
    cy.max_bounces = 4
    cy.volume_bounces = VOLUME_BOUNCES
    cy.transparent_max_bounces = 8
    try:
        prefs = bpy.context.preferences.addons["cycles"].preferences
        for kind in ("OPTIX", "CUDA", "HIP", "ONEAPI", "METAL"):
            try:
                prefs.compute_device_type = kind
            except TypeError:
                continue
            prefs.get_devices()
            devs = [d for d in prefs.devices if d.type == kind]
            if devs:
                for d in prefs.devices: d.use = d.type == kind
                cy.device = "GPU"
                print("bake_smoke: rendering on %s (%s)" % (kind, ", ".join(d.name for d in devs)), flush=True)
                break
        else:
            cy.device = "CPU"
    except Exception as e:      # no GPU setup: the CPU
        print("bake_smoke: CPU (%s)" % e, flush=True)
        cy.device = "CPU"
    sc.render.resolution_x = FRAME_PX
    sc.render.resolution_y = FRAME_PX
    sc.render.resolution_percentage = 100
    sc.render.film_transparent = True
    sc.render.image_settings.file_format = "OPEN_EXR"
    sc.render.image_settings.color_depth = "32"
    sc.render.image_settings.color_mode = "RGBA"
    sc.view_settings.view_transform = "Standard"
    sc.view_settings.look = "None"
    sc.view_settings.exposure = 0.0
    sc.view_settings.gamma = 1.0
    # black world: only the sun of the pass lights the puff
    w = bpy.data.worlds.new("black")
    w.use_nodes = True
    bg = w.node_tree.nodes.get("Background")
    bg.inputs["Strength"].default_value = 0.0
    sc.world = w
    # smoke material: white Principled Volume, density from the grid
    m = bpy.data.materials.new("smoke")
    m.use_nodes = True
    nt = m.node_tree
    for n in list(nt.nodes): nt.nodes.remove(n)
    pv = nt.nodes.new("ShaderNodeVolumePrincipled")
    pv.inputs["Color"].default_value = (1.0, 1.0, 1.0, 1.0)
    pv.inputs["Density"].default_value = DENSITY
    pv.inputs["Anisotropy"].default_value = ANISOTROPY
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    nt.links.new(pv.outputs["Volume"], out.inputs["Volume"])
    dom.data.materials.clear()
    dom.data.materials.append(m)
    # camera: orthographic, looking along +y at the domain (frame x = world +x, frame y = world +z)
    cam_d = bpy.data.cameras.new("cam")
    cam_d.type = "ORTHO"
    cam_d.ortho_scale = DOMAIN
    cam = bpy.data.objects.new("cam", cam_d)
    sc.collection.objects.link(cam)
    cam.location = (0.0, -10.0, 0.0)
    cam.rotation_euler = (math.radians(90.0), 0.0, 0.0)
    sc.camera = cam
    sun_d = bpy.data.lights.new("sun", "SUN")
    sun_d.energy = SUN
    sun_d.angle = math.radians(2.0)
    sun = bpy.data.objects.new("sun", sun_d)
    sc.collection.objects.link(sun)
    return sun


# light passes: name -> direction TOWARDS the light (world; camera at -y looking +y, frame x = +x, frame y = +z)
PASSES = [
    ("right", Vector((1, 0, 0))), ("top", Vector((0, 0, 1))), ("back", Vector((0, 1, 0))),
    ("left", Vector((-1, 0, 0))), ("bottom", Vector((0, 0, -1))), ("front", Vector((0, -1, 0))),
]


def load_exr(path):
    img = bpy.data.images.load(path)
    px = np.empty(img.size[0] * img.size[1] * 4, dtype=np.float32)
    img.pixels.foreach_get(px)
    a = px.reshape(img.size[1], img.size[0], 4).copy()
    bpy.data.images.remove(img)
    return a


def save_png(path, arr):
    h, w = arr.shape[:2]
    img = bpy.data.images.new(os.path.basename(path), w, h, alpha=True, float_buffer=False)
    img.colorspace_settings.name = "Non-Color"
    img.alpha_mode = "STRAIGHT"
    img.pixels.foreach_set(np.clip(arr, 0.0, 1.0).astype(np.float32).ravel())
    img.filepath_raw = path
    img.file_format = "PNG"
    img.save()
    bpy.data.images.remove(img)


def main():
    t_start = time.time()
    os.makedirs(OUT, exist_ok=True)
    work = tempfile.mkdtemp(prefix="bake_smoke_")
    clear_scene()
    dom, _src = setup_sim(os.path.join(work, "cache"))
    bake(dom)
    sun = setup_render(dom)
    sc = bpy.context.scene
    n = GRID * GRID
    frames = [round(SIM_FRAMES[0] + (SIM_FRAMES[1] - SIM_FRAMES[0]) * i / (n - 1)) for i in range(n)]
    raw = {name: [] for name, _ in PASSES}
    alpha = []
    t0 = time.time()
    for k, f in enumerate(frames):
        sc.frame_set(f)
        for name, d in PASSES:
            sun.rotation_euler = d.to_track_quat("Z", "Y").to_euler()
            p = os.path.join(work, "f%03d_%s.exr" % (k, name))
            sc.render.filepath = p
            bpy.ops.render.render(write_still=True)
            a = load_exr(p)
            raw[name].append(a[..., 0])          # white light on white smoke: r = g = b (premultiplied)
            if name == "right": alpha.append(a[..., 3])
        if k % 8 == 7:
            print("bake_smoke: %d / %d frames, %.0f s" % (k + 1, n, time.time() - t0), flush=True)
    # unpremultiply, one common scale for all six maps
    al = np.stack(alpha)                          # (n, h, w), rows bottom-up (Blender)
    lit = {name: np.stack(raw[name]) / np.maximum(al, 1e-3) for name in raw}
    cov = al > 0.05
    allv = np.concatenate([lit[name][cov] for name in lit])
    scale = 1.0 / max(np.percentile(allv, SCALE_PCT), 1e-6)
    # thin edges: the unpremultiplied light is noise where little smoke is; blended there towards the frame's mean
    edge = np.clip((al - EDGE[0]) / (EDGE[1] - EDGE[0]), 0.0, 1.0)
    edge = edge * edge * (3.0 - 2.0 * edge)
    for name in lit:
        v = np.clip(lit[name] * scale, 0.0, 1.0)
        for k in range(n):
            c = cov[k]
            mean = float(v[k][c].mean()) if c.any() else 0.5
            v[k] = edge[k] * v[k] + (1.0 - edge[k]) * mean
        lit[name] = np.sqrt(v)                    # gamma 2 (the shader squares)
    size = GRID * FRAME_PX
    A = np.zeros((size, size, 4), np.float32)
    B = np.zeros((size, size, 4), np.float32)
    B[..., 3] = 1.0
    for k in range(n):
        cx, cy = k % GRID, k // GRID              # frame k at column cx, row cy counted from the top
        y0 = size - (cy + 1) * FRAME_PX           # Blender images are stored bottom-up
        sl = (slice(y0, y0 + FRAME_PX), slice(cx * FRAME_PX, (cx + 1) * FRAME_PX))
        A[sl + (0,)] = lit["right"][k]; A[sl + (1,)] = lit["top"][k]; A[sl + (2,)] = lit["back"][k]
        A[sl + (3,)] = al[k]
        B[sl + (0,)] = lit["left"][k]; B[sl + (1,)] = lit["bottom"][k]; B[sl + (2,)] = lit["front"][k]
    save_png(os.path.join(OUT, "smoke_sixway_a.png"), A)
    save_png(os.path.join(OUT, "smoke_sixway_b.png"), B)
    shutil.rmtree(work, ignore_errors=True)
    print("bake_smoke: done in %.0f s: %d frames of %d px (sim frames %d ... %d), alpha max %.2f, scale %.3f -> %s" % (
        time.time() - t_start, n, FRAME_PX, frames[0], frames[-1], float(al.max()), scale, OUT), flush=True)


main()
