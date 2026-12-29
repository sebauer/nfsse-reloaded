"""Builds the Reimagined world of a track in Blender (docs/REIMAGINED.md).

  blender --background --python tools/reimagined/build_world.py -- --track=CL1 [--zones=promenade,cliffs] [--noblend]

Reads gamedata/tracks/<T>/<T>_road.json and data/reimagined/<T>.json, writes gamedata/tracks/<T>/reimagined/ (ignored by git:
its shape follows the course): one <zone>.glb + <zone>.json per zone, far.glb, props.glb, world.json, <T>.blend.
`--zones` writes only these zones; a zone with "hand": true in the table is never written (its files are made by hand)."""
import json
import math
import os
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
sys.path.insert(0, HERE)

import numpy as np
from mathutils import Vector, kdtree
from mathutils.geometry import delaunay_2d_cdt

import output
from course import Course, curve
from landform import Land
from lettering import make_text
from meshlib import MATS
from scenery import PIECE, Scenery

FAR_TILE = 2048.0
NEAR = 450.0            # m from the road's edge up to which the land belongs to a zone's pieces


def arg(name, default=None):
    for a in sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []:
        if a == "--" + name: return True
        if a.startswith("--" + name + "="): return a.split("=", 1)[1]
    return default


def vertex_normals(v, f):
    fn = np.cross(v[f[:, 1]] - v[f[:, 0]], v[f[:, 2]] - v[f[:, 0]])
    n = np.zeros_like(v)
    for k in range(3): np.add.at(n, f[:, k], fn)
    return n / np.maximum(np.linalg.norm(n, axis=1), 1e-12)[:, None]


def part(v, f, keep, *attrs):
    """The triangles `keep` with only their own vertices (and those vertices' attributes)."""
    t = f[keep]; u, inv = np.unique(t, return_inverse=True)
    return (v[u], inv.reshape(-1, 3), *[a[u] for a in attrs])


class Builder:
    def __init__(self, track):
        self.track = track
        self.out = os.path.join(ROOT, "gamedata", "tracks", track, "reimagined")
        self.t = json.load(open(os.path.join(ROOT, "data", "reimagined", track + ".json"), encoding="utf-8"))
        self.c = Course(os.path.join(ROOT, "gamedata", "tracks", track, track + "_road.json"))
        self.land = Land(self.c, self.t)
        self.sc = Scenery(self.c, self.land, self.t, make_text)
        self.t0 = time.time()

    def log(self, *a):
        print("[%6.1f s]" % (time.time() - self.t0), *a, flush=True)

    # --- the road ---
    def corridor(self):
        """The driven surface between the walls: exactly on the game's segment planes. One mesh per piece."""
        c = self.c

        def lats(i, u):
            k = min(i + 1, c.total - 1)
            e = lambda a: a[i] * (1 - u) + a[k] * u
            return [-e(c.edge_l), -e(c.verge_l), 0.0, e(c.verge_r), e(c.edge_r)]
        P, L, A = c.corridor(0, c.total - 1, lats)
        self.metres = A
        self.rows = P                                                   # (rows, 5, 3); 3 rows per segment
        rows, cols = L.shape
        s = np.arange(rows) // 3 - c.before + np.array([0.0, 0.15, 0.85])[np.arange(rows) % 3]
        ty = np.array(self.t["shoulder"], float)                           # what lies beside the asphalt; it changes within a metre
        kind = ty[np.clip(np.searchsorted(ty[:, 0], s, side="right") - 1, 0, None), 1]
        ground = []                                                        # the land's own colour at both edges
        for k in (0, 4):
            q = P[:, k][:, [0, 2]]; ground.append(self.land.colours(q, P[:, k, 1], np.full(rows, 0.97), self.land.fields(q))[:, :3])
        v = P.reshape(-1, 3); uv = np.stack([L.ravel(), np.repeat(A, cols)], 1)
        uv2 = np.stack([np.repeat(L[:, 3], cols), np.repeat(-L[:, 1], cols)], 1)
        rg = np.stack([ground[0], ground[0], (ground[0] + ground[1]) / 2, ground[1], ground[1]], 1)
        col = np.concatenate([rg, np.repeat(kind[:, None, None] / 3.0, cols, 1)], 2).reshape(-1, 4)
        r = np.arange(rows - 1)[:, None]; k = np.arange(cols - 1)[None]
        a = (r * cols + k).ravel(); q = np.stack([a, a + 1, a + cols + 1, a, a + cols + 1, a + cols], 1).reshape(-1, 3)
        # +x is left: with the lateral growing to the right this order faces up; checked here
        n = vertex_normals(v, q)
        if n[:, 1].mean() < 0: q = q[:, ::-1]; n = -n
        tri_s = s[q[:, 0] // cols]
        return v, q, n, uv, uv2, col, tri_s

    def along(self, node):
        """Metres along the course at a node, as the corridor's uv counts them."""
        s = (node + self.c.before) * 3.0; i = int(s)
        return float(self.metres[i] + (self.metres[i + 1] - self.metres[i]) * (s - i))

    # --- the land ---
    def terrain(self):
        c, land = self.c, self.land
        cuts = [0]
        for b in self.t["bridges"]: cuts += [c.i(b["nodes"][0]), c.i(b["nodes"][1])]
        cuts.append(c.total - 1)
        verts, faces, heights = [], [], []
        for a, b in zip(cuts[::2], cuts[1::2]):
            R = self.rows[a * 3:b * 3 + 1]; ring = np.concatenate([R[:, 0], R[::-1, 4]])
            faces.append(list(range(len(verts), len(verts) + len(ring)))); verts += ring[:, [0, 2]].tolist(); heights += ring[:, 1].tolist()
        fixed = len(verts)
        free = land.thin(land.points(), verts)
        f = land.fields(free)
        over = np.zeros(len(free), bool)
        for b in self.t["bridges"]: over |= (f[0] > b["nodes"][0]) & (f[0] < b["nodes"][1])
        free = free[(f[1] > 0.45) | over]
        self.log("terrain points", len(free), "+", fixed)
        allp = np.concatenate([np.array(verts), free])
        ctr = allp.mean(0)
        r = delaunay_2d_cdt([Vector(p) for p in (allp - ctr)], [], faces, 0, 1e-5, True)
        xz = np.array([tuple(p) for p in r[0]]) + ctr; tri = np.array(r[2]); inside = np.array([len(o) > 0 for o in r[5]])
        orig = np.array([o[0] if len(o) else -1 for o in r[3]])
        xz[orig >= 0] = allp[orig[orig >= 0]]                              # (the triangulation works in single precision)
        tri = tri[~inside]
        self.log("triangulated:", len(xz), "vertices,", len(tri), "triangles, new vertices", int((orig < 0).sum()))
        f = land.fields(xz); H = land.height(xz, f)
        for b in self.t["bridges"]:                                       # below a bridge: clear of the deck
            under = (f[0] > b["nodes"][0] - 0.2) & (f[0] < b["nodes"][1] + 0.2) & (f[1] < 1.6)
            H[under] = np.minimum(H[under], c.at(f[0][under])[0][:, 1] - 3.4)
        fx = (orig >= 0) & (orig < fixed); H[fx] = np.array(heights)[orig[fx]]
        v = np.stack([xz[:, 0], H, xz[:, 1]], 1)
        n = np.cross(v[tri[:, 1]] - v[tri[:, 0]], v[tri[:, 2]] - v[tri[:, 0]])
        tri = np.where((n[:, 1] < 0)[:, None], tri[:, ::-1], tri)
        nrm = vertex_normals(v, tri)
        col = land.colours(xz, H, nrm[:, 1], f); gr = land.ground
        dc = f[3]
        wet = H[tri].min(1) < land.sea + 0.25                              # the sea: the same triangles, laid flat
        dry = H[tri].max(1) > land.sea - 0.6
        return v, tri, nrm, col, gr, dc, f, dry, wet

    def under(self, v):
        """What the terrain's shader draws of the ground cover per vertex: dry grass (0 bare ... 1 closed) and the shade and litter below
        the shrubs and trees of the stretches with fine ground."""
        xz = v[:, [0, 2]]; f = self.land.fields(xz); w = self.land.fine(f[0], np.maximum(f[1], 0)); k = np.flatnonzero(w > 0); shade = np.zeros(len(v)); t = kdtree.KDTree(len(k)); size = {q: r[0] for q, r in self.sc.spread().items()}
        for i, j in enumerate(k): t.insert((xz[j, 0], xz[j, 1], 0.0), i)
        t.balance()
        for shape, r in size.items():
            for q in self.sc.inst.get(shape, []):
                R = r * q[4]
                for _, i, d in t.find_range((q[0], q[2], 0.0), R * 1.35): shade[k[i]] = max(shade[k[i]], 1 - max(d / R - 0.45, 0) / 0.9)
        return np.stack([self.land.cover(xz), np.clip(shade, 0, 1) * w], 1)

    def tile(self, tri, f, xz):
        """Which piece a triangle belongs to: (zone, k) near the road, ('far', i, j) beyond."""
        s = f[0][tri].mean(1); a = f[1][tri].min(1); p = xz[tri].mean(1); out = []
        near = a < NEAR
        zs = np.clip(np.searchsorted(self.sc.starts, s, side="right") - 1, 0, None)
        for i in range(len(tri)):
            if near[i]:
                z0, z1 = self.sc.zones[zs[i]]["nodes"]; n = max(int(round((z1 - z0) / PIECE)), 1)
                out.append((int(zs[i]), min(max(int((s[i] - z0) / (z1 - z0) * n), 0), n - 1)))
            else:
                out.append((-1, int(p[i, 0] // FAR_TILE) * 1000 + int(p[i, 1] // FAR_TILE)))
        return out

    # --- everything ---
    def build(self):
        os.makedirs(self.out, exist_ok=True)
        open(os.path.join(self.out, ".gdignore"), "w").close()                 # not for Godot's importer: loaded at run time
        output.reset()
        meshes = {}                                                          # piece -> [(object name, mesh)]
        cv, ct, cn, uv, uv2, cc, cs = self.corridor(); ctile = np.array([self.sc.chunk(q)[0] * 1000 + self.sc.chunk(q)[1] for q in cs])
        for k in np.unique(ctile):
            v, t, n, a, b, col = part(cv, ct, ctile == k, cn, uv, uv2, cc)
            meshes.setdefault((k // 1000, k % 1000), []).append(("corridor", output.mesh("corridor", v, t, point=col, normals=n, uvs=(a, b), mat="rb_corridor")))
        self.log("corridor:", len(ct), "triangles")
        self.sc.build(); self.log("scenery done")
        v, tri, nrm, col, gr, dc, f, dry, wet = self.terrain(); below = self.under(v)
        sea = self.land.sea
        depth = np.clip((sea - v[:, 1]) / 16.0, 0, 1); wc = np.stack([np.sqrt(depth), np.clip(-dc / 80.0, 0, 1), np.clip(1 - np.abs(sea - v[:, 1]) / 0.9, 0, 1), np.ones(len(v))], 1)
        flat = v.copy(); flat[:, 1] = sea; up = np.zeros_like(v); up[:, 1] = 1
        tiles = self.tile(tri, f, v[:, [0, 2]]); code = np.array([(z + 1) * 10_000_000 + k + 5_000_000 for z, k in tiles])
        for q in np.unique(code):
            m = code == q; key = tiles[int(np.argmax(m))]
            if (m & dry).any():
                a, t, n, c, g, u = part(v, tri, m & dry, nrm, col, gr, below)
                meshes.setdefault(key, []).append(("terrain", output.mesh("terrain", a, t, point=c, normals=n, uvs=(g, u), mat="rb_terrain")))
            if (m & wet).any():
                a, t, n, c = part(flat, tri, m & wet, up, wc)
                meshes.setdefault(key, []).append(("water", output.mesh("water", a, t, point=c, normals=n, mat="rb_water")))
        self.log("land:", int(dry.sum()), "triangles, sea:", int(wet.sum()))
        for key, m in sorted(self.sc.solid.items()):
            meshes.setdefault(key, []).append(("solid", output.built("solid", m)))
        self.write(meshes)

    def write(self, meshes):
        only = arg("zones"); only = only.split(",") if isinstance(only, str) else None
        zones = self.sc.zones; objs = {}
        for key, q in sorted(meshes.items()):
            z, k = key; name = zones[z]["name"] if z >= 0 else "far"; coll = output.collection(name)
            for kind, me in q:
                objs.setdefault(name, []).append(output.add(coll, f"{name}_{k if z >= 0 else len(objs.get(name, []))}_{kind}", me))
        lib = {}; lc = output.collection("props"); near = []
        for i, (shape, (a, b)) in enumerate(self.sc.lib.items()):
            for tag, m in (("", a), ("__far", b)):
                if m is None: continue
                me = output.built(shape + tag, m); near.append(output.add(lc, shape + tag, me)); lib[shape + tag] = me
        # instances by zone and piece
        rows = {}
        for shape, q in self.sc.inst.items():
            for r in q:
                z, k = self.sc.chunk(r[9]); rows.setdefault(z, {}).setdefault(k, {}).setdefault(shape, []).append([round(x, 3) for x in r[:9]])
        for name, o in objs.items():
            z = next((i for i, q in enumerate(zones) if q["name"] == name), -1)
            if (only and name not in only) or (z >= 0 and zones[z].get("hand")): self.log("kept:", name); continue
            output.export(os.path.join(self.out, name + ".glb"), o)
            if z >= 0: output.save_json(os.path.join(self.out, name + ".json"), {"name": name, "nodes": zones[z]["nodes"], "pieces": rows.get(z, {})})
        output.export(os.path.join(self.out, "props.glb"), near)
        output.save_json(os.path.join(self.out, "world.json"), {"track": self.track, "sea_level": self.land.sea, "zones": [q["name"] for q in zones], "far": "far", "pictures": {**{k + "__far": k for k, (_, q) in self.sc.lib.items() if q is not None and q.k[0][0] == MATS.index("rb_far")}, **self.sc.PICTURE}, "hittables": self.sc.hits,
            "crossings": [round(self.along(n), 2) for n in self.t.get("crossings", [])],
            "mouths": [round(self.along(s["node"]), 2) for s in self.t.get("streets", [])]})
        size = sum(os.path.getsize(os.path.join(self.out, q)) for q in os.listdir(self.out) if q.endswith((".glb", ".json")))
        self.log("written: %.1f MB" % (size / 1e6))
        if not arg("noblend"):
            for i, o in enumerate(near): o.location = (12000 + (i % 12) * 40, -4000 + (i // 12) * 40, 0)            # the shape library, out of the way
            for z, q in rows.items():
                coll = output.collection(zones[z]["name"] + " instances")
                for k, shapes in q.items(): output.instances(coll, lib, shapes, zones[z]["name"] + str(k))
            output.view_setup(); output.save_blend(os.path.join(self.out, self.track + ".blend")); self.log("blend saved")


Builder(arg("track", "CL1")).build()
