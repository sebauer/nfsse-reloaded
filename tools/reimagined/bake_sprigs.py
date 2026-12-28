"""Draws the sprigs the plants of the Reimagined look are put together from: pieces of photoscanned shrubs and trees (Poly Haven, CC0),
each with its hundreds of real leaves, seen from the side (its stalk at the bottom) or from outside the crown.

  blender --background --python tools/reimagined/bake_sprigs.py -- <folder of the downloads> <folder for the raw pictures>
  python -I tools/reimagined/pack_sprigs.py <folder of the raw pictures>        -> assets/reimagined/sprigs/

The downloads are the glTF versions (1K) in a folder each, with Poly Haven's separate alpha map in textures/ (ASSETS.md)."""
import math
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
import bpy
import numpy as np

import scan_read

SRC, OUT = (os.path.abspath(q) for q in sys.argv[sys.argv.index("--") + 1:][:2])
ONLY = sys.argv[sys.argv.index("--") + 3:]
PX = 512
# name: (download, object, radius of the piece in m, views: s = from the side, f = from outside, seed)
SPRIGS = {
    "oak": ("tree_small_02", "", 0.36, "ssff", 3), "chamise": ("searsia_burchellii", "large", 0.42, "ssff", 5), "toyon": ("searsia_lucida", "_a_", 0.50, "ssf", 2),
    "sage": ("othonna_cerarioides", "_a", 0.34, "sf", 4), "rooibos": ("wild_rooibos_bush", "_a", 0.30, "sf", 1), "laurel": ("island_tree_01", "", 0.42, "sff", 8),
    "bloom": ("leipoldtia_schultzei", "Large", 0.24, "ff", 11), "bare": ("searsia_burchellii", "medium", 0.50, "s", 9)}
GRASS = {"straw": 3, "ears": 2, "turf": 2}
FANS = [("fan", 0.05, 0.0, 0), ("fan", 0.55, 0.35, 0), ("fan", 0.95, 0.9, 0), ("fan", 0.30, -0.5, 1), ("fandead", 1.3, 0.5, 2), ("fandead", 1.6, 1.1, 2)]          # leaves of the fan palm: cell, droop, how far it is turned from the eye, age


def norm(a): return a / max(np.linalg.norm(a), 1e-9)


class Stage:
    def __init__(self):
        bpy.ops.wm.read_factory_settings(use_empty=True); s = bpy.context.scene; self.s = s; s.render.engine = "CYCLES"; s.cycles.samples = 48; s.cycles.use_denoising = False; s.cycles.transparent_max_bounces = 48; s.cycles.max_bounces = 0
        s.render.film_transparent = True; s.render.resolution_x = s.render.resolution_y = PX; s.render.image_settings.file_format = "PNG"; s.render.image_settings.color_mode = "RGBA"; s.render.image_settings.color_depth = "16"; s.view_settings.view_transform = "Raw"
        c = bpy.data.cameras.new("cam"); c.type = "ORTHO"; c.clip_end = 100; self.cam = bpy.data.objects.new("cam", c); self.cam.location = (0, 0, 20); s.collection.objects.link(self.cam); s.camera = self.cam

    def material(self, pics, reach):
        m = bpy.data.materials.new("m"); m.use_nodes = True; t = m.node_tree; t.nodes.clear(); N = t.nodes.new; L = t.links.new
        out = N("ShaderNodeOutputMaterial"); mix = N("ShaderNodeMixShader"); clear = N("ShaderNodeBsdfTransparent"); em = N("ShaderNodeEmission"); L(mix.outputs[0], out.inputs[0]); L(clear.outputs[0], mix.inputs[1]); L(em.outputs[0], mix.inputs[2])
        if pics.get("diff"): d = N("ShaderNodeTexImage"); d.image = bpy.data.images.load(pics["diff"], check_existing=True)
        else: d = N("ShaderNodeVertexColor"); d.layer_name = "Col"
        if pics.get("alpha"):
            a = N("ShaderNodeTexImage"); a.image = bpy.data.images.load(pics["alpha"], check_existing=True); a.image.colorspace_settings.name = "Non-Color"; g = N("ShaderNodeMath"); g.operation = "GREATER_THAN"; g.inputs[1].default_value = 0.45; L(a.outputs[0], g.inputs[0]); L(g.outputs[0], mix.inputs[0])
        else: mix.inputs[0].default_value = 1.0
        ao = N("ShaderNodeAmbientOcclusion"); ao.samples = 12; ao.inputs["Distance"].default_value = reach; p = N("ShaderNodeMath"); p.operation = "POWER"; p.inputs[1].default_value = 0.38 if pics.get("cards") else 1.15; L(ao.outputs["AO"], p.inputs[0])
        k = N("ShaderNodeVectorMath"); k.operation = "SCALE"; L(d.outputs[0], k.inputs[0]); L(p.outputs[0], k.inputs["Scale"])
        geo = N("ShaderNodeNewGeometry"); sep = N("ShaderNodeSeparateXYZ"); L(geo.outputs["Normal"], sep.inputs[0]); sg = N("ShaderNodeMath"); sg.operation = "SIGN"; L(sep.outputs[2], sg.inputs[0]); f = N("ShaderNodeVectorMath"); f.operation = "SCALE"; L(geo.outputs["Normal"], f.inputs[0]); L(sg.outputs[0], f.inputs["Scale"])
        h = N("ShaderNodeVectorMath"); h.operation = "MULTIPLY_ADD"; h.inputs[1].default_value = (0.5, 0.5, 0.5); h.inputs[2].default_value = (0.5, 0.5, 0.5); L(f.outputs[0], h.inputs[0])
        return m, (t, em, k, h)

    def draw(self, parts, r, path, px=PX):
        """parts = [(pictures, vertices in the card's frame, uv, triangles)]: one picture of the colour, one of the normal."""
        obs, mats = [], []
        for pics, v, u, f in parts:
            if not len(f): continue
            me = bpy.data.meshes.new("p"); me.vertices.add(len(v)); me.vertices.foreach_set("co", v.astype(np.float32).ravel()); me.loops.add(len(f) * 3); me.loops.foreach_set("vertex_index", f.astype(np.int32).ravel()); me.polygons.add(len(f)); me.polygons.foreach_set("loop_start", np.arange(0, len(f) * 3, 3, dtype=np.int32)); me.update(calc_edges=True)
            if u.shape[1] == 2: q = u[f.ravel()].copy(); q[:, 1] = 1 - q[:, 1]; me.uv_layers.new().data.foreach_set("uv", q.astype(np.float32).ravel())
            else: me.color_attributes.new("Col", "FLOAT_COLOR", "POINT").data.foreach_set("color", u.astype(np.float32).ravel())
            m, n = self.material(pics, r * 0.55); me.materials.append(m); mats.append(n); o = bpy.data.objects.new("p", me); self.s.collection.objects.link(o); obs.append(o)
        self.cam.data.ortho_scale = 2 * r; self.s.render.resolution_x = self.s.render.resolution_y = px
        for tag, i in (("diff", 2), ("nor", 3)):
            for n in mats: n[0].links.new(n[i].outputs[0], n[1].inputs[0])
            self.s.render.filepath = f"{path}_{tag}.png"; bpy.ops.render.render(write_still=True)
        for o in obs: bpy.data.objects.remove(o)


def pictures(folder, pics):
    a = pics["diff"].replace("_diff_", "_alpha_").replace(".jpg", ".png"); return {**pics, "alpha": a if os.path.exists(a) else None, "cards": folder in ("searsia_burchellii", "wild_rooibos_bush")}     # (cards: the occlusion's rays see a leaf's whole card)


def sprig(st, name):
    asset, obj, r, views, seed = SPRIGS[name]; rng = np.random.default_rng(seed); q = [p for p in scan_read.load(os.path.join(SRC, asset)) if obj in p[0]]; parts = []
    for o, mat, pics, v, n, u, f in q:
        i, k = scan_read.islands(v, f)
        if k > 3: parts.append((pictures(asset, pics), v, u, f, i, scan_read.centres(v, f, i, k), np.bincount(i, minlength=k), "leaves" in mat))
    if not any(p[7] for p in parts): parts = [(*p[:7], True) for p in parts]
    leaf = np.concatenate([p[5] for p in parts if p[7]]); mid = leaf.mean(0); mid[1] = np.percentile(leaf[:, 1], 25); size = np.linalg.norm(leaf - mid, axis=1); far = np.percentile(size, 70)
    cand = leaf[rng.permutation(np.flatnonzero(size > far))[:160]]; dens = np.array([(np.linalg.norm(leaf - c, axis=1) < r * 0.8).sum() for c in cand]); order = np.argsort(-dens); taken = []
    for w, view in enumerate(views):
        c = next((cand[j] for j in order if all(np.linalg.norm(cand[j] - t) > r * 1.1 for t in taken)), cand[order[w]]); taken.append(c)
        o = norm(c - mid + (0, 0.25 * far, 0)); ref = norm(np.cross(o, rng.normal(0, 1, 3))); C = c - o * r * 0.30
        B = np.stack([ref, o, np.cross(ref, o)]) if view == "s" else np.stack([norm(np.cross((0, 1, 0), o)), norm(np.cross(o, np.cross((0, 1, 0), o))), o])
        out = []
        for pics, v, u, f, i, ce, cnt, is_leaf in parts:
            if (name == "bare" and is_leaf) or (name == "sage" and not is_leaf): continue
            d = (ce - C) @ B.T; e = np.hypot(d[:, 0], d[:, 1]) / r; ang = np.arctan2(d[:, 0], d[:, 1]); edge = 0.80 + 0.14 * np.sin(ang * 3 + w) + 0.10 * np.sin(ang * 7 + 2 * w)
            on = (e < edge - 0.12 * rng.uniform(0, 1, len(ce))) & (np.abs(d[:, 2]) < r * (0.75 if view == "s" else 0.9))
            if view == "s": on &= (np.abs(d[:, 0]) < r * (0.28 + 0.62 * np.clip((d[:, 1] / r + 1) / 1.0, 0, 1)))          # narrower towards the stalk
            f2 = f[on[i]]; k, inv = np.unique(f2, return_inverse=True); out.append((pics, (v[k] - C) @ B.T, u[k], inv.reshape(-1, 3)))
        st.draw(out, r, os.path.join(OUT, f"{name}_{w}{view}")); print(name, w, view, "leaves", int(dens.max()), "triangles", sum(len(p[3]) for p in out), flush=True)


def grass(st, name, n):
    """A tuft, 1 m wide in the picture: blades and ears of two scanned grasses, blown a little to one side."""
    q = scan_read.load(os.path.join(SRC, "grass_medium_01")); tall = [p for p in q if "_tall_" in p[0]]; mid = [p for p in q if "_mid_" in p[0]]; old = scan_read.load(os.path.join(SRC, "grass_medium_02")); rng = np.random.default_rng(len(name) + 17)
    for w in range(n):
        out = []; short = [p for p in q if "_small_" in p[0] or "_mid_" in p[0] or "_large_" in p[0]]
        if name == "turf":                                                    # mown, half a metre wide
            for j in range(34): p = short[int(rng.integers(len(short)))]; v = (p[3] - np.array([p[3][:, 0].mean(), 0, p[3][:, 2].mean()])) * rng.uniform(0.75, 1.05); out.append((pictures("", p[2]), v + (np.clip(rng.normal(0, 0.10), -0.17, 0.17), -0.245, rng.normal(0, 0.08)), p[5], p[6]))
            st.draw(out, 0.25, os.path.join(OUT, f"{name}_{w}s")); print(name, w, flush=True); continue
        for j in range(46 if name == "straw" else 60):
            p = (old if j % 3 else mid)[int(rng.integers(3))] if (name == "straw" and j % 5 < 3) else tall[int(rng.integers(len(tall)))]
            v = p[3] - np.array([p[3][:, 0].mean(), 0, p[3][:, 2].mean()]); a = rng.uniform(0, 6.28); R = np.array([[math.cos(a), 0, math.sin(a)], [0, 1, 0], [-math.sin(a), 0, math.cos(a)]]); k = rng.uniform(1.6, 2.6) if "_tall_" in p[0] else rng.uniform(1.3, 2.1)
            v = v @ R.T * (k * 0.8, k * 1.12, k * 0.8); x = np.clip(rng.normal(0, 0.17), -0.34, 0.34); v[:, 0] += np.maximum(v[:, 1], 0) ** 1.5 * (0.35 * x / 0.3 + 0.18); v += (x, 0, rng.normal(0, 0.10)); out.append((pictures("", p[2]), v - (0, 0.49, 0), p[5], p[6]))
        st.draw(out, 0.5, os.path.join(OUT, f"{name}_{w}s")); print(name, w, flush=True)


def fan(st, w, name, droop, turn, age):
    """A leaf of the fan palm, modelled: about forty narrow folded segments, joined up to the middle, their free ends hanging. Its hub lies at
    (0, -0.42) of the picture, which is 2 across."""
    rng = np.random.default_rng(300 + w); n = 42; V, C, F = [], [], []; span = 2.75; green = np.array([(0.062, 0.098, 0.022), (0.120, 0.128, 0.030), (0.245, 0.175, 0.095)][age]); tip = np.array([(0.150, 0.155, 0.050), (0.300, 0.215, 0.090), (0.300, 0.225, 0.135)][age])
    for i in range(n):
        q = (i + 0.5) / n * 2 - 1; a = q * span * 0.5 + rng.normal(0, 0.015); L = (0.74 + 0.40 * math.cos(q * 1.25)) * rng.uniform(0.90, 1.08); half = span / n * 0.52; lean = rng.normal(0, 0.10 + 0.25 * (age == 2)); m = 11; tone = rng.uniform(0.75, 1.2); fold = 0.022 if age < 2 else 0.012; own = droop * rng.uniform(0.7, 1.4)
        for k in range(m + 1):
            t = k / m; r = 0.05 + (L - 0.05) * t; free = max(t - 0.46, 0) / 0.54; b = a + lean * free ** 1.4; wd = r * half * (1 if t < 0.5 else 1.0) if t < 0.52 else 0.55 * L * half * (1 - free) ** 0.75 + 0.002; z = 0.16 * r * (1 - abs(q)) - own * 0.55 * free ** 1.8 - 0.10 * droop * r * r - 0.25 * droop * abs(q) * r * r
            d, s = np.array([math.sin(b), math.cos(b), 0]), np.array([math.cos(b), -math.sin(b), 0]); shrink = 1 - 0.28 * min(own, 1.3) * free ** 2
            for e, h in ((-1, -fold * min(1, t * 4)), (0, fold * min(1, t * 4)), (1, -fold * min(1, t * 4))): V.append(d * r * shrink + s * e * wd + np.array([0, 0, z + h * (1 - free)])); c = (green * (1 - free ** 1.5) + tip * free ** 1.5) * tone * (1.18 if e == 0 else 0.92); C.append((*(c * rng.uniform(0.9, 1.1)), 1))
        o = i * (m + 1) * 3
        for k in range(m):
            for e in (0, 1): x = o + k * 3 + e; F += [(x, x + 1, x + 4), (x, x + 4, x + 3)]
    V, k = np.array(V), len(V); c, s = math.cos(turn), math.sin(turn); V = np.stack([V[:, 0], V[:, 1] * c + V[:, 2] * s, V[:, 2] * c - V[:, 1] * s], 1)
    st.draw([({}, V - (0, 0.42, 0), np.array(C), np.array(F))], 1.0, os.path.join(OUT, f"{name}_{w}f")); print(name, w, flush=True)


def mat(st, size=2.4):
    """Dry grass from straight above, a tile that repeats: matted blades with gaps where the soil shows."""
    q = [p for p in scan_read.load(os.path.join(SRC, "grass_medium_01")) if "_tiny" not in p[0]] + scan_read.load(os.path.join(SRC, "grass_medium_02")); rng = np.random.default_rng(77); out = {}
    for j in range(620):
        k = int(rng.integers(len(q))); p = q[k]; v = p[3] - np.array([p[3][:, 0].mean(), 0, p[3][:, 2].mean()]); a, tip = rng.uniform(0, 6.28), rng.uniform(0.15, 1.15); s = rng.uniform(1.3, 2.4); v = v * s; c, d = math.cos(tip), math.sin(tip)
        v = np.stack([v[:, 0], v[:, 1] * c - v[:, 2] * d, v[:, 1] * d + v[:, 2] * c], 1); c, d = math.cos(a), math.sin(a); v = np.stack([v[:, 0] * c + v[:, 2] * d, v[:, 1] * 0.7, v[:, 2] * c - v[:, 0] * d], 1); at = rng.uniform(-size / 2, size / 2, 2)
        for ox in (-size, 0, size):
            for oz in (-size, 0, size):
                e = at + (ox, oz)
                if np.abs(e).max() < size / 2 + 0.75: out.setdefault(k, []).append(np.stack([v[:, 0] + e[0], -(v[:, 2] + e[1]), v[:, 1]], 1))
    parts = []
    for k, vs in out.items(): n = len(vs[0]); parts.append((pictures("", q[k][2]), np.concatenate(vs), np.tile(q[k][5], (len(vs), 1)), np.concatenate([q[k][6] + n * i for i in range(len(vs))])))
    st.draw(parts, size / 2, os.path.join(OUT, "mat_0t"), 1024); print("mat", flush=True)


os.makedirs(OUT, exist_ok=True); stage = Stage()
if not ONLY or "mat" in ONLY: mat(stage)
for k in SPRIGS:
    if not ONLY or k in ONLY: sprig(stage, k)
for i, q in enumerate(FANS):
    if not ONLY or q[0] in ONLY: fan(stage, i, *q)
for k, c in GRASS.items():
    if not ONLY or k in ONLY: grass(stage, k, c)
