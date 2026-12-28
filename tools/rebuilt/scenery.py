"""Everything that stands on the land of a Rebuilt world, placed from the design table: road edges, the promenade, town,
beach, pier, landmarks, plants, signs. One-off things go into the zone's `solid` meshes, repeated ones are instances of
shapes.py (drawn as MultiMeshes)."""
import math

import numpy as np

from course import curve, fbm, noise, srgb, sstep, wrap
import california as cal
import fittings as fit
import flora
import kit
import roadside as us
import sprigs
import storefront
import things
import trees
from meshlib import Mesh, rgb, rot_y, shade
from shapes import Shapes

PI = math.pi

def dress(m, mat, gloss=0.35):
    """Gives the plain-coloured parts of a mesh a real material (what is glossy, its glass, stays)."""
    from meshlib import box_uv, mat_index
    v, f, c, _ = m.arrays(); on = (m.k[0] == 0) & (c[:, 0, 3] <= gloss); m.k[0] = np.where(on, mat_index(mat), m.k[0]); m.u[0] = m.u[0].copy(); m.u[0][on] = box_uv(v[f[on]]); c[on, :, 3] = 0.0
    return m


PIECE = 48              # nodes per piece of a zone (about 290 m): the unit of culling


GROUPS = {"oak": ("oak_0", "oak_1", "oak_2"), "chaparral": ("scrub_0", "scrub_1", "scrub_4"), "sage": ("scrub_2", "scrub_3"), "redwood": ("redwood_0", "redwood_1", "redwood_2"), "ice": ("ice_0", "ice_1"),
          "gum": ("gum_0", "gum_1"), "straw": ("straw_0", "straw_1"), "cobbles": ("cobbles_0", "cobbles_1", "cobbles_2"), "branch": ("branch_0", "branch_1"), "meadow": ("meadow_0", "meadow_1", "meadow_2"), "fern": ("fern_0", "fern_1", "fern_2")}         # a name in the table that stands for several shapes


class Scenery:
    def __init__(self, course, land, table, make_text):
        self.c, self.land, self.t = course, land, table
        self.text = make_text
        self.sh = Shapes(table["palette"])
        self.solid = {}                                           # chunk -> Mesh
        self.inst = {}                                            # shape -> rows [x, y, z, yaw, across, up, r, g, b, node]
        self.keepout = []                                         # (x, z, radius): no plants here
        self.lib = {}
        self.hits = []
        self.zones = table["zones"]
        self.starts = [z["nodes"][0] for z in self.zones]

    # --- helpers ---
    def chunk(self, node):
        z = max(int(np.searchsorted(self.starts, node, side="right")) - 1, 0)
        a, b = self.zones[z]["nodes"]
        n = max(int(round((b - a) / PIECE)), 1)
        return z, min(int((node - a) / (b - a) * n), n - 1)

    def pieces(self, n0, n1, step=0.5):
        """The node range split at the chunk borders: (chunk, s array)."""
        cuts = [n0]
        for z in self.zones:
            a, b = z["nodes"]; n = max(int(round((b - a) / PIECE)), 1)
            cuts += [x for x in np.linspace(a, b, n + 1) if n0 < x < n1]
        cuts = sorted(set(cuts)) + [n1]
        for a, b in zip(cuts, cuts[1:]):
            if b - a > 1e-6:
                yield self.chunk((a + b) / 2), np.linspace(a, b, max(int(round((b - a) / step)), 1) + 1)

    def m(self, key):
        return self.solid.setdefault(key, Mesh())

    def edge(self, s, side):
        return self.c.val(self.c.edge_l if side < 0 else self.c.edge_r, s)

    def at(self, s, side, a):
        """Point a metres beyond the corridor's edge, at the height of the edge; the level outward vector."""
        s = np.asarray(s, float)
        q = self.c.place(s, side * (self.edge(s, side) + np.asarray(a, float)))
        _, r, _ = self.c.at(s)
        o = r * side; o = o.copy(); o[..., 1] = 0
        return q, o / np.linalg.norm(o, axis=-1)[..., None]

    def ground(self, xz):
        return self.land.height(np.asarray(xz, float).reshape(-1, 2))

    def yaw_road(self, s):
        return float(self.c.at(s)[2])

    def metres(self, s):
        """Metres along the course (what the textures beside the road count in)."""
        return np.interp(np.asarray(s, float) + self.c.before, np.arange(self.c.total), self.c.along)

    def strip(self, n0, n1, side, a0, a1, y0, y1, col, step=0.5, mat="rb_solid"):
        """A band beside the road between two offsets (numbers or functions of s), heights over the corridor's edge.
        Its uv: metres outwards (on an upright band: up), metres along."""
        f = lambda v, s: v(s) if callable(v) else np.full(len(s), float(v))
        for key, s in self.pieces(n0, n1, step):
            p, _ = self.at(s, side, f(a0, s)); q, _ = self.at(s, side, f(a1, s))
            p[:, 1] += f(y0, s); q[:, 1] += f(y1, s)
            n = len(s); i = np.arange(n - 1)
            tr = np.concatenate([np.stack([i, i + n, i + n + 1], 1), np.stack([i, i + n + 1, i + 1], 1)])
            across = np.concatenate([f(a0, s), f(a1, s)]) + np.concatenate([f(y0, s), f(y1, s)]) * (np.abs(f(a1, s) - f(a0, s)).max() < 0.02)
            self.m(key).add(np.concatenate([p, q]), tr if side < 0 else tr[:, ::-1], rgb(col), uv=np.stack([across, np.tile(self.metres(s), 2)], 1), mat=mat)

    def run(self, n0, n1, side, a, prof, col, step=0.5, closed=False, mat="rb_solid"):
        """A profile (outward, up) swept beside the road at offset a."""
        for key, s in self.pieces(n0, n1, step):
            p, o = self.at(s, side, a(s) if callable(a) else a)
            self.m(key).sweep(p, o, prof, col, closed=closed, along=self.metres(s), mat=mat)

    def put(self, shape, x, y, z, yaw=0.0, across=1.0, up=1.0, tint=(1, 1, 1), node=None):
        if node is None:
            node = float(self.c.locate(np.array([[x, z]]))[0][0])
        self.inst.setdefault(shape, []).append([x, y, z, yaw, across, up, tint[0], tint[1], tint[2], node])

    def place(self, mesh, node, side, a, yaw_off=0.0, y=None, r=None, dy=0.0):
        """A one-off mesh beside the road, its front to the road."""
        p, o = self.at(node, side, a)
        if y is None: y = p[1]
        yaw = math.atan2(-o[0], -o[2]) + yaw_off
        self.m(self.chunk(node)).merge(mesh, (p[0], y + dy, p[2]), yaw)
        if r: self.keepout.append((p[0], p[2], r))
        return p, yaw

    def drape(self, n0, n1, side, a0, a1, col, mat, dy=0.12, na=8, step=0.4):
        """A surface laid over the land beside the road (lots, paths, streets)."""
        for key, s in self.pieces(n0, n1, step):
            f = lambda q: q(s) if callable(q) else np.full(len(s), float(q)); lo, hi = f(a0), f(a1); rows = []
            for t in np.linspace(0, 1, na + 1):
                p, _ = self.at(s, side, lo + (hi - lo) * t); rows.append(np.stack([p[:, 0], self.ground(p[:, [0, 2]]) + dy, p[:, 2]], 1))
            n = len(s); i = np.arange(n - 1); tr = np.concatenate([np.concatenate([np.stack([k * n + i, (k + 1) * n + i, (k + 1) * n + i + 1], 1), np.stack([k * n + i, (k + 1) * n + i + 1, k * n + i + 1], 1)]) for k in range(na)])
            uv = np.concatenate([np.stack([lo + (hi - lo) * t, self.metres(s)], 1) for t in np.linspace(0, 1, na + 1)]); self.m(key).add(np.concatenate(rows), tr if side < 0 else tr[:, ::-1], col, uv=uv, mat=mat)

    # --- the edges of the road ---
    def edges(self):
        c = self.sh.c
        for e in self.t["edges"]:
            n0, n1 = e["nodes"]; side = -1 if e["side"] == "l" else 1; k = e["kind"]
            if k == "rail":                                              # W-beam on wooden posts
                w = [(0.07, 0.42), (-0.01, 0.47), (-0.01, 0.52), (0.07, 0.565), (-0.01, 0.61), (-0.01, 0.66), (0.07, 0.71)]
                self.run(n0, n1, side, 0.24, w, us.GALV, mat="rb_metal"); self.posts(n0, n1, 0.32, side, 0.50, (0.17, 0.76, 0.20), us.WOOD, "rb_wood"); self.posts(n0, n1, 0.32, side, 0.36, (0.13, 0.70, 0.15), us.WOOD, "rb_wood", 0.42)
            elif k == "fence":                                            # a ranch fence of split rails
                self.ranch_fence(n0, n1, side)
            elif k == "wire":                                             # wooden posts with three wires along the pastures
                self.posts(n0, n1, 0.6, side, 1.6, (0.08, 1.15, 0.08), (0.16, 0.13, 0.10, 0), "rb_wood")
                for y in (0.45, 0.78, 1.10): self.run(n0, n1, side, 1.6, [(-0.008, y), (0.008, y), (0.0, y + 0.014)], (0.10, 0.10, 0.10, 0), closed=True, mat="rb_metal")
            elif k == "sandfence":
                rng = np.random.default_rng(n0 + side)
                s = np.arange(n0, n1, 0.2); a = 0.7 + 0.35 * noise(s / 3.0, 0.5, 5); keep = noise(s / 9.0, 4.5, 6) > -0.45
                p, o = self.at(s[keep], side, a[keep]); y = self.ground(p[:, [0, 2]])
                for q, yy, sk in zip(p, y, s[keep]):
                    self.m(self.chunk(sk)).use("rb_wood").box(q[0], yy - 0.25, q[2], 0.07, 1.0 + rng.uniform(0.1, 0.45), 0.05, c("timber_grey", rng.uniform(0.6, 0.9)), yaw=rng.uniform(0, 3)); self.m(self.chunk(sk)).use("rb_solid")
            elif k == "logs":
                self.posts(n0, n1, 0.5, side, 0.55, (0.20, 0.60, 0.20), (0.15, 0.105, 0.07, 0), "rb_wood")
                self.run(n0, n1, side, 0.55, [(-0.10, 0.44), (0.0, 0.40), (0.10, 0.44), (0.12, 0.54), (0.0, 0.63), (-0.12, 0.54)], (0.18, 0.125, 0.083, 0), closed=True, mat="rb_wood")
            elif k == "posts":
                for s in np.arange(n0, n1, 4.0):
                    p, _ = self.at(s, side, 0.35); self.put("post", *p, self.yaw_road(s) + PI, node=s)
            elif k == "bridge":                                           # a concrete rail with openings
                w = us.CONC; self.run(n0, n1, side, 0.0, [(0.0, 0.0), (0.0, 0.18), (0.34, 0.18), (0.55, -0.35), (0.55, -1.7)], w, mat="rb_concrete"); self.run(n0, n1, side, 0.05, [(0.0, 0.80), (0.0, 1.02), (0.28, 1.02), (0.28, 0.80)], w, closed=True, mat="rb_concrete")
                self.posts(n0, n1, 0.125, side, 0.18, (0.16, 0.84, 0.26), w, "rb_concrete", -0.05); self.posts(n0, n1, 1.0, side, 0.18, (0.34, 1.14, 0.55), w, "rb_concrete", -0.05)

    def ranch_fence(self, n0, n1, side, a=0.6, every=2.55):
        """Split rails between posts, no two alike: each post leans and stands at its own height, each rail sags to its own ends;
        grey weathered wood, darker at the foot; here and there a rail has slipped."""
        rng = np.random.default_rng(int(n0 * 7 + side + 900)); s = np.arange(n0, n1, every / 6.0); p, o = self.at(s, side, a + rng.normal(0, 0.03, len(s))); y = np.minimum(self.ground(p[:, [0, 2]]), p[:, 1] + 0.1); last = None

        def stick(m, q0, q1, w, h, col, foot=0.0):
            """A squared, slightly uneven piece of timber from q0 to q1, the grain along it, its arrises broken."""
            d = q1 - q0; L = float(np.linalg.norm(d)); d = d / L; up = np.array([0, 1.0, 0]) if abs(d[1]) < 0.8 else np.array([o[0][0], 0, o[0][2]]); sd = np.cross(d, up); sd /= np.linalg.norm(sd); up = np.cross(sd, d); n = 5; e = min(w, h) * 0.22; V, U, C = [], [], []; u0 = rng.uniform(0, 5)
            ring = [(-w / 2 + e, -h / 2), (w / 2 - e, -h / 2), (w / 2, -h / 2 + e), (w / 2, h / 2 - e), (w / 2 - e, h / 2), (-w / 2 + e, h / 2), (-w / 2, h / 2 - e), (-w / 2, -h / 2 + e)]; run = [0, w, w * 1.2, w + h, w + h * 1.2, 2 * w + h, 2.2 * w + h, 2 * (w + h)]
            for i in range(n):
                t = i / (n - 1); k = 1 + rng.uniform(-0.10, 0.10); at = q0 + d * L * t + sd * rng.normal(0, 0.006) + up * (rng.normal(0, 0.006) - 0.02 * math.sin(PI * t) * (L > 2))
                for (x, z), r in zip(ring, run): V.append(at + sd * x * k + up * z * k); U.append((u0 + L * t, r)); C.append((*(np.array(col) * (1 - 0.45 * foot * (1 - min(t * 3, 1)))), 0.55 * foot * (1 - min(t * 2.5, 1))))
            tr = [q for i in range(n - 1) for k in range(8) for q in ((i * 8 + k, i * 8 + (k + 1) % 8, i * 8 + 8 + (k + 1) % 8), (i * 8 + k, i * 8 + 8 + (k + 1) % 8, i * 8 + 8 + k))]; uv = np.array(U)
            m.add(V, [(t[0], t[2], t[1]) for t in tr], np.array(C), False, uv=uv, mat="rb_wood")
            for i in (0, n - 1): m.add([V[i * 8 + k] for k in range(8)], [(0, k, k + 1) for k in range(1, 7)], (*(np.array(col) * 0.8), 0), False, uv=np.array(ring) * 0.3 + 0.1, mat="rb_wood")
        for i in range(len(s)):
            m = self.m(self.chunk(s[i])); g = rng.uniform(0.78, 1.12); grey = np.array([0.27, 0.245, 0.215]) * g; top = np.array([rng.normal(0, 0.035), 1.18 + rng.uniform(-0.07, 0.09), rng.normal(0, 0.035)]); foot = np.array([p[i, 0], y[i] - 0.25, p[i, 2]]); head = np.array([p[i, 0], p[i, 1], p[i, 2]]) + top; stick(m, foot, head, rng.uniform(0.13, 0.17), rng.uniform(0.12, 0.16), grey, 1.0)
            if last is not None:
                for h in (0.42, 0.84):
                    if rng.uniform() < 0.03: continue
                    slip = -0.32 if rng.uniform() < 0.04 else 0.0; q0 = np.array([p[i - 1, 0], p[i - 1, 1] + h + rng.normal(0, 0.03), p[i - 1, 2]]); q1 = np.array([p[i, 0], p[i, 1] + h + slip + rng.normal(0, 0.03), p[i, 2]]); d = (q1 - q0) / np.linalg.norm(q1 - q0); off = -np.array([o[i][0], 0, o[i][2]]) * rng.uniform(0.075, 0.10); g = rng.uniform(0.75, 1.15)
                    stick(m, q0 + off - d * rng.uniform(0.05, 0.16), q1 + off + d * rng.uniform(0.05, 0.16), rng.uniform(0.045, 0.06), rng.uniform(0.12, 0.16), np.array([0.285, 0.26, 0.23]) * g)
            last = i

    def posts(self, n0, n1, every, side, a, size, col, mat="rb_solid", low=None):
        """Posts beside the road from the ground (`low`: from this height over the edge) to size[1] over the edge."""
        s = np.arange(n0, n1 + 1e-6, every); p, _ = self.at(s, side, a)
        y = np.minimum(self.ground(p[:, [0, 2]]), p[:, 1]) - 0.3 if low is None else p[:, 1] + low
        for q, yy, sk in zip(p, y, s):
            m = self.m(self.chunk(sk)); m.use(mat).box(q[0], yy, q[2], size[0], q[1] - yy + size[1], size[2], col, yaw=self.yaw_road(sk)); m.u[-1] = m.u[-1][..., ::-1] if mat == "rb_wood" else m.u[-1]; m.use("rb_solid")          # (the grain runs up a wooden post)

    # --- promenade and town ---
    def promenade(self):
        """The sea side of the bay road: kerb, lawn with palms, cycle path, paving with beds, sea wall with a rail; the town's
        side: pavement with tree pits. Offsets are metres beyond the wall the road ends at."""
        t = self.t; n0, n1 = 246, 554; up = 0.16; rng = np.random.default_rng(41); K, S = fit.CONC, fit.STONE; mean = lambda k, f=1.0: tuple(np.array(k) * f) + (0.0,)
        w = lambda s: curve(t["profile_r"], s)[0] - 0.05
        slab, cyc, lawn = (0.295, 0.283, 0.260, 0.0), (0.30, 0.285, 0.255, 0.0), (0.110, 0.125, 0.045, 0.0)
        self.strip(n0, n1, 1, 0.0, 0.0, -0.05, up, K, mat="rb_kerb"); self.strip(n0, n1, 1, 0.0, 0.30, up, up, K, mat="rb_kerb")
        self.strip(n0, n1, 1, 0.30, 2.4, up - 0.02, up + 0.05, lawn, mat="rb_lawn"); self.strip(n0, n1, 1, 2.4, 4.5, up + 0.05, up - 0.02, lawn, mat="rb_lawn")
        for a0 in (4.5, 7.55): self.strip(n0, n1, 1, a0, a0 + 0.13, up + 0.012, up + 0.012, K, mat="rb_kerb"); self.strip(n0, n1, 1, a0, a0, up - 0.05, up + 0.012, K, mat="rb_kerb")
        self.strip(n0, n1, 1, 4.63, 7.55, up, up, cyc, mat="rb_path")
        for s in np.arange(n0 + 0.5, n1 - 1, 0.75): self.strip(s, s + 0.3, 1, 6.05, 6.14, up + 0.006, up + 0.006, (0.55, 0.33, 0.04, 0), 0.3, "rb_paint")
        self.strip(n0, n1, 1, 7.68, lambda s: w(s) - 0.55, up, up, slab, mat="rb_slabs")
        dark = (0.20, 0.175, 0.15, 0.0)                                           # granite: a line along the lamps, bands across
        for a0 in (8.15,): self.strip(n0, n1, 1, a0, a0 + 0.40, up + 0.006, up + 0.006, dark, mat="rb_granite")
        for s in np.arange(n0 + 1, n1 - 1, 1.6): self.strip(s, s + 0.10, 1, 8.55, lambda q: w(q) - 0.55, up + 0.006, up + 0.006, dark, 0.1, "rb_granite")
        # the sea wall: a stone bench-high wall with a coping and a rail, its foot in the sand
        self.strip(n0, n1, 1, w, w, 0.62, -9.0, S, mat="rb_stone"); self.strip(n0, n1, 1, lambda s: w(s) - 0.50, lambda s: w(s) - 0.50, up, 0.62, S, mat="rb_stone")
        self.run(n0, n1, 1, lambda s: w(s) - 0.25, [(-0.31, 0.60), (-0.31, 0.71), (0.31, 0.71), (0.31, 0.60)], (0.50, 0.47, 0.41, 0.0), closed=True, mat="rb_kerb")
        for y, r in ((1.22, 0.030), (1.05, 0.009), (0.93, 0.009), (0.82, 0.009)): self.run(n0, n1, 1, lambda s: w(s) - 0.25, [(-r, y - r), (-r, y + r), (r, y + r), (r, y - r)], fit.STEEL, closed=True, mat="rb_metal")
        for s in np.arange(n0 + 0.15, n1, 0.3):
            p, _ = self.at(s, 1, float(w(np.array([s]))[0]) - 0.25); m = self.m(self.chunk(s)); m.use("rb_metal").box(p[0], p[1] + 0.70, p[2], 0.05, 0.52, 0.05, fit.STEEL, yaw=self.yaw_road(s)); m.use("rb_solid")
        # raised beds between the walk and the wall, with a palm in each; benches look at the sea, lamps, bins
        for i, s in enumerate(np.arange(n0 + 4, 505, 4.6)):
            p, o = self.at(s, 1, 11.4); yaw = self.yaw_road(s) - PI / 2; y = p[1] + up; self.put("planter", p[0], y, p[2], yaw, node=s)
            for dx in (-1.45, 1.45): q = p + np.array([math.sin(yaw + PI / 2), 0, math.cos(yaw + PI / 2)]) * dx; self.put(f"bed_{(i * 2 + (dx > 0)) % 6}", q[0], y + 0.36, q[2], yaw + (PI if (i + (dx > 0)) % 2 else 0), node=s)
            self.palm(("fan", "date", "fan")[i % 3], p[0], y + 0.3, p[2], rng, s, (0.82, 1.12)); self.keepout.append((p[0], p[2], 3))
            for ds, a, shape, turn in ((1.15, 13.9, "bench", 0), (1.85, 13.9, "bench", 0), (2.3, 11.6, "path_lamp", 0), (1.5, 13.75, "bin", 0), (-0.6, 9.75, "bench", PI)):
                q, _ = self.at(s + ds, 1, a); self.put(shape, q[0], q[1] + up, q[2], self.yaw_road(s) - PI / 2 + PI + turn + PI, node=s + ds)
        for s in np.arange(n0 + 2, n1 - 1, 0.42):                                   # tufts the mower leaves along the kerb and round the palms
            for a in (0.40, 4.38):
                if rng.uniform() < 0.8: p, _ = self.at(s + rng.uniform(-.2, .2), 1, a + rng.normal(0, 0.05)); self.put("grass_edge", p[0], p[1] + up - 0.02, p[2], rng.uniform(0, 6.28), rng.uniform(0.5, 0.95), rng.uniform(0.35, 0.75), tuple(np.full(3, rng.uniform(0.8, 1.05))), s)
        for s in np.arange(n0 + 0.1, n1, 0.075):                                       # the lawn itself: short blades, thin where people walk and round the palms
            for a in np.arange(0.45, 4.4, 0.42):
                q = noise(s / 1.3, a / 2.0, 91); g = rng.uniform(0.75, 1.15) * (1 + 0.25 * noise(s / 3.1, a / 3.0, 92))
                if q + rng.uniform(-0.3, 0.3) > -0.35: p, _ = self.at(s + rng.uniform(-.04, .04), 1, a + rng.uniform(-.2, .2)); self.put(f"turf_{int(rng.integers(2))}", p[0], p[1] + up - 0.03, p[2], rng.uniform(0, 6.28), rng.uniform(0.9, 1.35), rng.uniform(0.55, 0.95), (g * rng.uniform(0.95, 1.25), g, g * 0.95), s)
        # the town's side: pavement, broken by the streets
        gaps = [s["node"] for s in t["streets"]]; cuts = [n0] + [x for g in gaps for x in (g - 1.1, g + 1.1)] + [n1]
        for a, b in zip(cuts[::2], cuts[1::2]):
            if b <= a: continue
            red = (0.30, 0.055, 0.035, 0.0)                                       # no parking: the kerb is red at the corners
            for x0, x1, k in ((a, min(a + 1.6, b), red), (min(a + 1.6, b), max(b - 1.6, a), K), (max(b - 1.6, a), b, red)):
                if x1 - x0 > 0.05: self.strip(x0, x1, -1, 0.0, 0.0, -0.05, up, k, mat="rb_kerb"); self.strip(x0, x1, -1, 0.0, 0.30, up, up, k, mat="rb_kerb")
            self.strip(a, b, -1, 0.30, 5.3, up, up, slab, mat="rb_slabs")
            self.strip(a, b, -1, 2.3, 2.62, up + 0.006, up + 0.006, dark, mat="rb_granite"); self.strip(a, b, -1, 5.3, 5.5, up + 0.02, up + 0.02, K, mat="rb_kerb"); self.strip(a, b, -1, 5.5, 5.5, up + 0.02, -0.6, K, mat="rb_kerb")

    def street_furniture(self):
        """Signals on mast arms, street names, hydrants, meters, bus shelters, news racks, billboards, guide signs."""
        t = self.t; up = 0.16; at = lambda shape, s, side, a, yaw: (lambda p: self.put(shape, p[0], p[1] + up, p[2], self.yaw_road(s) + yaw, node=s))(self.at(s, side, a)[0]); names = t["street_names"]
        for i, st in enumerate(t["streets"]):
            n = st["node"]; name = names[i % len(names)]; el, er = float(self.edge(n, -1)), float(self.edge(n, 1))
            if i % 2 == 0:                                                       # the lights hang beyond the crossing and look back at who comes
                for s, side, yaw, reach in ((n + 1.55, 1, PI, er * 0.80), (n - 1.55, -1, 0.0, el * 0.80)):
                    p, _ = self.at(s, side, 0.55); self.m(self.chunk(s)).merge(us.mast_arm(reach, name), p + (0, up, 0), self.yaw_road(s) + yaw)
            else:
                p, _ = self.at(n - 1.3, -1, 1.35); self.m(self.chunk(n)).merge(us.street_name(name), p + (0, up, 0), self.yaw_road(n))
            at("hydrant", n + 1.5, -1, 0.75, -PI / 2)
        for s in t["crossings"]:
            if min(abs(s - st["node"]) for st in t["streets"][::2]) > 2.4:
                for side, d, yaw in ((1, -0.62, PI), (-1, 0.62, 0.0)): at("crossing_sign", s + d, side, 0.42, yaw)
        for s in (274, 316, 341.5, 394, 431, 466, 512): at("shelter", s, -1, 4.35, -PI / 2)
        streets = [q["node"] for q in t["streets"]]
        for i, s in enumerate(np.arange(248, 553, 1.05)):
            if min(abs(s - g) for g in streets) < 1.9: continue
            at("meter", s, -1, 0.62, -PI / 2)
            if i % 9 == 4: at(f"news_{i % 2}", s + 0.1, -1, 4.9, -PI / 2); at(f"news_{(i + 1) % 2}", s + 0.2, -1, 4.9, -PI / 2); at("bin", s + 0.4, -1, 0.9, 0)
        for q in t["billboards"]:
            n, side = q["node"], -1 if q["side"] == "l" else 1; p, _ = self.at(n, side, q["a"]); y = self.ground(p[[0, 2]])[0]; b = us.billboard(q["ad"], up=q.get("up", 5.4)); self.m(self.chunk(n)).merge(b, (p[0], y, p[2]), self.yaw_road(n) + PI + (0.35 if side < 0 else -0.35)); self.keepout.append((p[0], p[2], 5))
        for q in t["guides"]:
            n = q["node"]; p, _ = self.at(n, 1, q.get("a", 2.6)); self.m(self.chunk(n)).merge(us.guide([tuple(x) for x in q["rows"]], q.get("route", "7")), (p[0], max(self.ground(p[[0, 2]])[0], p[1] - 1.5), p[2]), self.yaw_road(n) + PI); self.keepout.append((p[0], p[2], 3))

    def palm(self, kind, x, y, z, rng, node, scale=(0.9, 1.1)):
        k = rng.uniform(*scale); g = rng.uniform(0.92, 1.05); i = int(rng.integers({"fan": 4, "date": 1}[kind])); self.put(f"palm_{kind}_{i}", x, y, z, rng.uniform(0, 2 * PI), k, k * rng.uniform(0.95, 1.06), (g, g * rng.uniform(0.98, 1.02), g * rng.uniform(0.94, 1.0)), node)

    def streets(self):
        for st in self.t["streets"]:
            n = st["node"]; a = np.concatenate([[0.12, 2.0], np.arange(5.0, st["len"] + 1, 6.0)])
            p, o = self.at(np.full(len(a), float(n)), -1, a)
            y = self.ground(p[:, [0, 2]]); y[:3] = p[0, 1] - 0.08
            d = np.array([-o[0][2], 0, o[0][0]]); m = self.m(self.chunk(n))
            base = np.stack([p[:, 0], y, p[:, 2]], 1); side = np.repeat(d[None], len(a), 0); K = fit.CONC
            m.sweep(base, side, [(-3.9, 0.13), (3.9, 0.13)], (0.130, 0.127, 0.123, 0), mat="rb_asphalt"); m.sweep(base[2:], side[2:], [(-0.06, 0.145), (0.06, 0.145)], (0.6, 0.59, 0.55, 0), mat="rb_paint")
            for sg in (-1, 1):
                m.sweep(base, side, [(sg * 3.9, 0.1), (sg * 3.9, 0.27), (sg * 4.2, 0.27)], K, mat="rb_kerb"); m.sweep(base, side, [(sg * 4.2, 0.27), (sg * 6.6, 0.27)], (0.295, 0.283, 0.260, 0.0), mat="rb_slabs"); m.sweep(base, side, [(sg * 6.6, 0.27), (sg * 6.6, -0.5)], K, mat="rb_concrete")
            for s0, s1, col, mat, y1 in ((n - 0.66, n + 0.66, (0.130, 0.127, 0.123, 0), "rb_asphalt", 0.05), (n - 1.1, n - 0.66, (0.295, 0.283, 0.260, 0.0), "rb_slabs", 0.19), (n + 0.66, n + 1.1, (0.295, 0.283, 0.260, 0.0), "rb_slabs", 0.19)):
                self.strip(s0, s1, -1, 0.0, 0.0, -0.05, y1 - 0.02, col, 0.22, mat); self.strip(s0, s1, -1, 0.0, 0.9, y1 - 0.02, y1, col, 0.22, mat)                 # closes the wedge between the bend of the road and the straight street
            rng = np.random.default_rng(n)
            cross = self.t["town"]["cross"]
            for k in range(1, int(st["len"] / 13)):                        # palms or trees along the pavements
                for sg in (-1, 1):
                    aa = 9.0 + 13.0 * k
                    if min(abs(aa - x) for x in cross) < 9: continue
                    q, _ = self.at(n, -1, aa); q = q + d * sg * 5.7; y = self.ground(q[[0, 2]])[0] + 0.2
                    if st.get("palms"): self.palm("fan", q[0], y, q[2], rng, n, (0.8, 1.0))
                    elif rng.uniform() < 0.8: kk = rng.uniform(0.75, 1.0); self.put(f"street_{(n + k) % 2}", q[0], y, q[2], rng.uniform(0, 6), kk, kk, node=n)
        self.cross_streets()

    def cross_streets(self):
        """The streets that run along behind the front row, and the alley with its poles and wires."""
        t = self.t; n0, n1 = t["town"]["nodes"]; rng = np.random.default_rng(9); nodes = [q["node"] for q in t["streets"]]; slab = (0.295, 0.283, 0.260, 0.0)
        for i, a in enumerate(t["town"]["cross"]):
            m0, m1 = min(q["node"] for q in t["streets"] if q["len"] >= a) - 1.2, max(q["node"] for q in t["streets"] if q["len"] >= a) + 1.2
            self.drape(m0, m1, -1, a - 3.9, a + 3.9, (0.125, 0.122, 0.118, 0), "rb_asphalt", 0.17, 3, 1.0)
            cuts = [m0] + [x for g in nodes if m0 < g < m1 for x in (g - 0.66, g + 0.66)] + [m1]
            for s0, s1 in zip(cuts[::2], cuts[1::2]):
                if s1 - s0 < 1: continue
                for a0, a1 in ((a - 6.6, a - 3.9), (a + 3.9, a + 6.6)): self.drape(s0, s1, -1, a0, a1, slab, "rb_slabs", 0.29, 2, 1.0)
                for s in np.arange(s0 + 1.2, s1 - 1, 2.3):
                    for sg in (-1, 1):
                        p, _ = self.at(s, -1, a + sg * 5.4); y = self.ground(p[[0, 2]])[0] + 0.25
                        if i % 2 == 0: self.palm("fan", p[0], y, p[2], rng, s, (0.85, 1.05))
                        elif rng.uniform() < 0.75: k = rng.uniform(0.75, 1.0); self.put(f"street_{i // 2 % 2}", p[0], y, p[2], rng.uniform(0, 6), k, k, node=s)
        a = t["town"]["alley"]; self.drape(n0 + 2, n1 - 2, -1, a - 2.4, a + 2.4, (0.17, 0.165, 0.155, 0), "rb_asphalt", 0.13, 2, 1.0); self.pole_line(n0 + 3, n1 - 3, -1, a + 3.0, 6.0)

    def pole_line(self, n0, n1, side, a, every):
        """Utility poles with their wires, `every` nodes; the wires hang along the road."""
        last = None
        for s in np.arange(n0, n1 + 1e-6, every):
            p, o = self.at(s, side, a); y = self.ground(p[[0, 2]])[0]; h = self.yaw_road(s); q = np.array([p[0], y, p[2]]); x = np.array([math.cos(h), 0, -math.sin(h)]); self.put("pole", q[0], y, q[2], h, node=s); self.keepout.append((q[0], q[2], 1.5))
            if last is not None: us.wires(self.m(self.chunk((s + last[2]) / 2)), last[:2], (q, x), 0.9)
            last = (q, x, s)

    def front(self):
        """The row of buildings along the pavement, block by block from the table; lawn, hedges and trees in between."""
        t = self.t; rng = np.random.default_rng(23); nodes = [q["node"] for q in t["streets"]]; cuts = [246.8] + [x for g in nodes for x in (g - 1.25, g + 1.25)] + [553.2]; k = 0
        for (a, b), row in zip(zip(cuts[::2], cuts[1::2]), t["front"]):
            free = (b - a) * 6.0 - sum(h["w"] for h in row); gap = max(free / (len(row) + 1), 0.6) / 6.0; s = a
            if free < 0: print("  the block at", a, "is too short by", -free)
            for h in row:
                s += gap; n = s + h["w"] / 12.0; self.house_front(h, n, k, rng); s += h["w"] / 6.0; k += 1
                if gap > 0.55: self.garden(s + 0.05, min(s + gap, b) - 0.05, rng)
            if gap > 0.55: self.garden(a + 0.05, a + gap - 0.05, rng)
        for s in np.arange(247, 553, 1.4):                               # green behind the houses, along the alley
            if min(abs(s - g) for g in nodes) < 1.7: continue
            p, o = self.at(s + rng.uniform(-0.4, 0.4), -1, t["town"]["alley"] - rng.uniform(4.5, 6.0))
            if any((p[0] - x) ** 2 + (p[2] - z) ** 2 < (q * 0.9 + 1.5) ** 2 for x, z, q in self.keepout): continue
            u = rng.uniform(); y = self.ground(p[[0, 2]])[0] - 0.1; q = rng.uniform(0.8, 1.1); self.keepout.append((p[0], p[2], 2.5))
            if u < 0.35: self.palm("fan", p[0], y, p[2], rng, s, (0.8, 1.0))
            else: self.put(("street_0", "pepper", "oak_2", "street_1")[int(u * 40) % 4], p[0], y, p[2], rng.uniform(0, 6), q, q, node=s)

    def house_front(self, h, n, i, rng):
        """One entry of the front row: the building and what lies between it and the pavement."""
        up = 0.16; kind = h["type"]; w, d, st = h["w"], h.get("d", 18), h.get("set", 5.6); half = w / 12.0; sh = self.sh; col, acc = h.get("color", "white"), h.get("accent", "navy"); fl = h.get("floors", 1); hotel = kind in ("curve", "slab", "steps", "deco", "tower")
        if hotel: b = kit.Hotel(sh, {"accent": acc, "color": col, **h}, i)
        elif kind == "shops" and h.get("fine"): b = storefront.shops(sh, w, d, col, acc, h["names"], i, h.get("mural", False))
        elif kind == "shops": b = cal.shops(sh, w, d, col, acc, h["names"], i, fl, h.get("style", "stucco"), art=h.get("mural", False))
        elif kind == "motel": b = cal.motel(sh, w, d, col, acc, h["name"], i)
        elif kind == "diner": b = cal.diner(sh, 19.0, 10.0, i)
        elif kind == "dingbat": b = cal.dingbat(sh, w, d, col, acc, h["name"], i, fl)
        elif kind == "apartments": b = cal.apartments(sh, w, d, fl, col, acc, i)
        elif kind == "spanish": b = cal.spanish(sh, w, d, fl, i)
        else: raise ValueError(kind)
        if h.get("fine") and kind != "shops": storefront.fittings(b, w, d, b.top, i)
        p, yaw = self.place(b.m, n, -1, st + d / 2, dy=up); m = self.m(self.chunk(n)); s0, s1 = n - half, n + half
        for q in ((w / 4, -d / 4), (-w / 4, -d / 4), (w / 4, d / 4), (-w / 4, d / 4), (0, 0)): c = p + rot_y(yaw) @ np.array([q[0], 0, q[1]]); self.keepout.append((c[0], c[2], max(w, d) * 0.33))
        if hotel and h.get("name"): tm = Mesh("rb_metal"); sh.text(tm, self.text, h["name"], 1.7, (0, b.top + 1.05, d * 0.38), (0.60, 0.57, 0.50, 0), depth=0.18); m.merge(tm, p + (0, up, 0), yaw)
        if hotel or kind == "spanish": self.forecourt({**h, "set": st}, n, half, i, rng); return
        put = lambda shape, s, a, yw=0.0, k=1.0, dy=up, tint=(1, 1, 1): (lambda q: self.put(shape, q[0], q[1] + dy, q[2], self.yaw_road(s) - PI / 2 + yw, k, k, tint, s))(self.at(s, -1, a)[0])
        if kind in ("motel", "diner"):
            self.strip(s0, s1, -1, 5.5, st + (0.3 if kind == "motel" else d), up + 0.005, up + 0.01, (0.125, 0.122, 0.118, 0), mat="rb_asphalt")
            if kind == "diner":
                for x in np.arange(s0 + 0.5, s1 - 0.4, 0.47): self.strip(x, x + 0.02, -1, 6.6, 11.4, up + 0.02, up + 0.02, (0.6, 0.6, 0.57, 0), 0.02, "rb_paint")
            for x0, x1 in ((s0, n - 0.9), (n + 0.9, s1)):
                if x1 - x0 < 0.4: continue
                self.strip(x0, x1, -1, 5.5, 6.35, up + 0.10, up + 0.10, (0.1, 0.1, 0.1, 0.2), mat="rb_mulch"); q, _ = self.at((x0 + x1) / 2, -1, 5.95); self.palm("fan", q[0], q[1] + up, q[2], rng, (x0 + x1) / 2, (0.75, 0.95))
                for x in np.arange(x0 + 0.25, x1 - 0.2, 0.5): put(f"bed_{int(rng.integers(6))}", x, 5.95, 0, 0.8, up + 0.05)
        elif st > 7:
            self.strip(s0, s1, -1, 5.5, st + 0.2, up, up + 0.02, (0.110, 0.125, 0.045, 0.0), mat="rb_lawn"); self.strip(n - 0.16, n + 0.16, -1, 5.5, st + 0.3, up + 0.04, up + 0.04, fit.CONC, 0.16, "rb_path")
            for x in np.arange(s0 + 0.3, s1 - 0.2, 0.55):
                if abs(x - n) > 0.4: put(f"bed_{int(rng.integers(6))}", x, st - 0.8, 0, 0.95)
        else:
            self.strip(s0, s1, -1, 5.5, st + 0.4, up + 0.005, up + 0.01, (0.295, 0.283, 0.260, 0.0), mat="rb_slabs")
            if kind == "shops":
                for x in np.arange(s0 + 0.5, s1 - 0.3, 1.6): put(("table", "bench", "table_shade", "planter_pot")[int(rng.integers(4))], x, 4.6, rng.uniform(-0.1, 0.1))

    def hedge_run(self, s0, s1, side, a, scale=1.0, tone=1.0):
        """Clipped hedge parallel to the road from node s0 to s1."""
        L = float(self.metres(s1) - self.metres(s0)); k = max(int(round(L / 1.95)), 1)
        for i in range(k):
            s = s0 + (s1 - s0) * (i + 0.5) / k; p, _ = self.at(s, side, a); self.put(f"hedge_{i % 3}", p[0], self.ground(p[[0, 2]])[0] - 0.05, p[2], self.yaw_road(s) + (-PI / 2 if side < 0 else PI / 2), scale, scale, (tone, tone, tone), s)

    def forecourt(self, h, n, half, i, rng):
        """Paving from the pavement to the house, a hedge with gaps, beds, palms, a terrace with tables."""
        up = 0.16; a1 = h["set"] + 0.3; s0, s1 = n - half - 0.1, n + half + 0.1; put = lambda shape, s, a, yaw=0.0, k=1.0, dy=up, tint=(1, 1, 1): (lambda p: self.put(shape, p[0], p[1] + dy, p[2], self.yaw_road(s) - PI / 2 + yaw, k, k, tint, s))(self.at(s, -1, a)[0])
        self.strip(s0, s1, -1, 5.5, a1, up + 0.005, up + 0.005, (0.33, 0.27, 0.205, 0.0), mat="rb_paving")
        drive = 0.95; k = 1 if i % 2 else -1
        for a, b in ((s0, n - drive), (n + drive, s1)): self.hedge_run(a, b, -1, 6.1, 0.95)
        for sx in (-1, 1):                                                           # beds and palms on both sides of the drive
            s = n + sx * (drive + 0.62); put("planter", s, 7.75 if h["set"] < 13 else 8.6)
            a = 7.75 if h["set"] < 13 else 8.6
            for dx in (-0.24, 0.24): put(f"bed_{(i + (dx > 0) + sx) % 6}", s + dx, a, 0, 1, up + 0.36)
            p, _ = self.at(s, -1, a); self.palm("date" if h["set"] >= 12 else "fan", p[0], p[1] + up + 0.3, p[2], rng, s, (0.85, 1.0))
        room = h["set"] - 9.3
        if room > 1.5:                                                               # the terrace on one side, more green on the other
            tables = np.arange(n + k * (drive + 1.35), n + k * (half - 0.35), k * 0.52)
            for j, s in enumerate(tables):
                for r in range(max(int(room / 3.0), 1)): put("table_shade" if (j + r) % 2 == 0 else "table", s + rng.uniform(-.05, .05), 9.6 + r * 2.9 + rng.uniform(-.2, .2), rng.uniform(0, 6))
            for j, s in enumerate(np.arange(n - k * (drive + 1.5), n - k * (half - 0.2), -k * 0.75)):
                put(f"bed_{j % 6}", s, 8.2, 0, 1.15, up)
                if j % 2 == 0 and h["set"] > 13: p, _ = self.at(s, -1, 10.6); self.palm("fan", p[0], p[1] + up, p[2], rng, s, (0.7, 0.9))
        for s in (n - 0.6, n + 0.6): put("bollard", s - 0.25, 5.9); put("bollard", s + 0.25, 5.9)

    def garden(self, s0, s1, rng):
        """A yard between two houses: a hedge, bushes, a tree."""
        L = (s1 - s0) * 6.0
        if L > 3.0: self.hedge_run(s0 + 0.05, s1 - 0.05, -1, 6.1, 1.05, 0.95)
        for _ in range(int(L * 0.5)):
            s, a = rng.uniform(s0, s1), rng.uniform(7.5, 36); p, _ = self.at(s, -1, a); y = self.ground(p[[0, 2]])[0]; u = rng.uniform()
            if any((p[0] - x) ** 2 + (p[2] - z) ** 2 < q * q * 0.8 for x, z, q in self.keepout): continue
            if u < 0.35: self.palm("fan", p[0], y, p[2], rng, s, (0.75, 1.0)); self.keepout.append((p[0], p[2], 2.0))
            elif u < 0.6: k = rng.uniform(0.7, 1.0); self.put(("street_1", "pepper", "street_0")[int(rng.integers(3))], p[0], y - 0.05, p[2], rng.uniform(0, 6), k, k, node=s); self.keepout.append((p[0], p[2], 3.0))
            else: k = rng.uniform(0.9, 1.4); self.put(f"bed_{rng.integers(6)}", p[0], y - 0.05, p[2], rng.uniform(0, 6), k, k, node=s)

    def town(self):
        """The flat grid behind the front row: flats, bungalows, small shops, each facing its street; houses strewn over the
        hills behind; the villas of the bays."""
        t = self.t["town"]; rng = np.random.default_rng(3); pal = lambda k: srgb(self.t["palette"][k]) / srgb(self.t["palette"]["white"])
        tints = [pal(k) for k in ("white", "white", "cream", "cream", "mint", "sky", "rose", "butter", "sand")]; streets = [(q["node"], q["len"]) for q in self.t["streets"]]
        W = {"bung_0": 9.5, "bung_1": 11, "bung_2": 9, "ding_0": 15, "ding_1": 17, "flat_0": 20, "flat_1": 24, "shop_0": 16, "shop_1": 18, "span_0": 18}; D = {"b": 13, "d": 24, "f": 18, "s": 16}
        for i, a in enumerate(t["cross"]):
            for sg in (-1, 1):                                                  # -1: the side towards the sea, its front looks inland
                s = streets[0][0] + 1.4
                while s < streets[-1][0]:
                    ahead = min((n for n, L in streets if n > s - 1.3), default=streets[-1][0]) - 1.35
                    if s >= ahead - 1.7: s = ahead + 2.72; continue
                    pick = ["flat_0", "ding_0", "shop_0", "ding_1", "flat_1", "shop_1", "span_0"] if i == 0 else ["bung_0", "bung_1", "bung_2", "ding_0", "bung_0", "bung_1", "flat_0"]; k = pick[int(rng.integers(len(pick)))]
                    if s + W[k] / 6 > ahead: k = "bung_2"
                    w, d = W[k], D[k[0]]; n = s + w / 12; dist = a + sg * (8.0 + d / 2 + (2.5 if k[0] == "b" else 0.3)); s += (w + rng.choice([1.5, 2.5, 5.0])) / 6
                    if max(L for m, L in streets if abs(m - n) < 24) < a - 5 or rng.uniform() < 0.05: continue
                    p, o = self.at(n, -1, dist); y = self.ground(p[[0, 2]])[0]
                    if any((p[0] - x) ** 2 + (p[2] - z) ** 2 < (r + d * 0.4) ** 2 for x, z, r in self.keepout): continue
                    self.put(k, p[0], y + 0.15, p[2], math.atan2(-o[0], -o[2]) + (PI if sg < 0 else 0), 1, rng.uniform(0.97, 1.05), tints[rng.integers(len(tints))], n); self.keepout.append((p[0], p[2], max(w, d) * 0.52))
        for _ in range(t["hill_houses"]):
            s, a = rng.uniform(*t["nodes"]), rng.uniform(370, 900); p, o = self.at(s, -1, a); y = self.ground(p[[0, 2]])[0]
            if any((p[0] - x) ** 2 + (p[2] - z) ** 2 < (q + 22) ** 2 for x, z, q in self.keepout): continue
            self.put(("villa_0", "bung_1", "villa_1", "span_0", "flat_0")[int(rng.integers(5))], p[0], y + 0.6, p[2], math.atan2(-o[0], -o[2]) + rng.normal(0, 0.3), 1, 1, tints[rng.integers(3)], s); self.keepout.append((p[0], p[2], 12))
        for i, (n, av) in enumerate(self.t["villas"]):
            p, o = self.at(n, -1, av); y = self.ground(p[[0, 2]])[0]
            self.put(f"villa_{i % 2}", p[0], y + 1.2, p[2], math.atan2(-o[0], -o[2]), node=n); self.keepout.append((p[0], p[2], 17))

    def coast_houses(self):
        """Beach houses on piles between the road and the surf; every now and then a gap with a view."""
        rng = np.random.default_rng(17)
        for q in self.t["beach_houses"]:
            s, n1 = q["nodes"]; j = 0
            while s < n1:
                i = int(rng.integers(5)); w = (11.0, 9.0, 13.0, 8.5, 12.0)[i]; d = (12, 13, 11, 12, 12)[i]
                if j % 5 == 4: s += rng.uniform(2.0, 3.0); j += 1; continue
                n = s + w / 12; p, o = self.at(n, 1, 2.7 + d / 2 + rng.uniform(0, 0.7)); g = rng.uniform(0.85, 1.05); self.put(f"coast_{i}", p[0], p[1] + 0.12, p[2], math.atan2(-o[0], -o[2]), 1, 1, (g, g * rng.uniform(0.97, 1.02), g * rng.uniform(0.9, 1.03)), n)
                self.keepout.append((p[0], p[2], 8)); self.strip(s, s + w / 6, 1, 0.15, 3.0, 0.03, 0.10, us.CONC, mat="rb_path"); s += (w + rng.choice([0.8, 1.2, 2.4])) / 6; j += 1
                if rng.uniform() < 0.5: b, _ = self.at(s - 0.1, 1, 2.2); self.put(f"scrub_{int(rng.integers(2))}", b[0], b[1], b[2], rng.uniform(0, 6), 0.55, 0.6, node=s)

    def beach(self):
        """A wide public beach: the bike path on the sand, lifeguard towers, volleyball, umbrellas here and there, palms."""
        rng = np.random.default_rng(5); t = self.t; shore = lambda s: curve(t["coast"], s); pier = t["landmarks"]["pier"]["node"]; wall = lambda s: curve(t["profile_r"], s)[0]
        for n0, n1 in ((248, pier - 3), (pier + 3, 462)):
            self.drape(n0, n1, 1, lambda s: wall(s) + 13.0 + 3 * np.sin(s / 9), lambda s: wall(s) + 17.2 + 3 * np.sin(s / 9), (0.36, 0.33, 0.28, 0), "rb_path", 0.07, 2, 0.5)
            for s in np.arange(n0 + 0.5, n1 - 1, 1.0): self.drape(s, s + 0.35, 1, lambda q: wall(q) + 15.05 + 3 * np.sin(q / 9), lambda q: wall(q) + 15.17 + 3 * np.sin(q / 9), (0.55, 0.33, 0.04, 0), "rb_paint", 0.085, 1, 0.35)
        for i, s0 in enumerate(np.arange(249, 508, 8.2)):
            if abs(s0 - pier) < 6: continue
            for _ in range(int(rng.integers(1, 4))):
                s, a = s0 + rng.uniform(-1.6, 1.6), rng.uniform(3.0, 9.0); q = self.c.place(s, float(self.edge(s, 1)) + float(wall(s)) + a); self.palm("fan", q[0], self.ground(q[[0, 2]])[0] - 0.1, q[2], rng, s, (0.7, 1.0))
            if i % 3 == 1:
                for k in (0, 2.2): s = s0 + 3.0 + k; q = self.c.place(s, float(self.edge(s, 1)) + float(wall(s)) + 27.0); self.put("volleyball", q[0], self.ground(q[[0, 2]])[0], q[2], self.yaw_road(s) + 0.06, node=s)
        for s in np.arange(250, 505, 0.8):
            if abs(s - pier) < 5 or rng.uniform() < 0.35 or float(shore(s)) < 62: continue
            lat = float(shore(s)) - 14 - abs(rng.normal(0, 13)); q = self.c.place(s + rng.uniform(-.3, .3), max(lat, 48)); y = self.ground(q[[0, 2]])[0]; u = rng.uniform()
            self.put(f"beach_set_{int(rng.integers(3))}" if u < 0.12 else (f"parasol_{int(rng.integers(5))}" if u < 0.62 else f"towel_{int(rng.integers(3))}"), q[0], y - 0.02, q[2], rng.uniform(0, 6.28), 1, 1, node=s)
        for s in np.arange(258, 505, 26):
            if abs(s - pier) < 5: continue
            q = self.c.place(s, float(shore(s)) - 24); y = self.ground(q[[0, 2]])[0]; self.put("guard_tower", q[0], y, q[2], self.yaw_road(s) - PI / 2 + PI, node=s)
        for s in (300, 361, 425):
            q = self.c.place(s, float(self.edge(s, 1)) + float(wall(s)) + 6.5); self.m(self.chunk(s)).merge(cal.restroom(self.sh).m, (q[0], self.ground(q[[0, 2]])[0], q[2]), self.yaw_road(s) - PI / 2)

    # --- landmarks ---
    def landmarks(self):
        L = self.t["landmarks"]; c = self.sh.c; C = self.c
        for k, back in (("portal_start", True), ("portal_end", False)):
            n = L[k]["node"]; p, _, h = C.at(n); el, er = self.edge(n, -1), self.edge(n, 1)
            m = Mesh(); ctr = (er - el) / 2; hw = (el + er) / 2 + 0.6; st = c("rock_pale")
            an = np.linspace(0, PI, 13); inner = [(-ctr + hw * math.cos(a), 2.2 + 6.4 * math.sin(a)) for a in an]
            inner = [(inner[0][0], -1)] + inner + [(inner[-1][0], -1)]
            outer = [(-ctr + (hw + 11) * math.cos(a), 4.0 + 8.5 * math.sin(a) ** 0.5) for a in an]; outer = [(outer[0][0], -1)] + outer + [(outer[-1][0], -1)]
            z0, z1 = (0.0, -26.0) if back else (0.0, 26.0)
            v = [(x, y, z0) for x, y in inner] + [(x, y, z0) for x, y in outer]; N = len(inner)
            tr = [q for i in range(N - 1) for q in ((i, i + 1, i + 1 + N), (i, i + 1 + N, i + N))]
            m.add(v, tr, st)
            m.add([(x, y, z0) for x, y in inner] + [(x, y, z1) for x, y in inner], tr, c("dark", 0.5))
            m.add([(x, y, z1) for x, y in inner] + [(-ctr, 3, z1)], [(i, i + 1, N) for i in range(N - 1)], c("dark", 0.12))
            m.add([(x, y, z0) for x, y in outer] + [(x, y, z1) for x, y in outer], tr, c("straw", 0.9))
            self.m(self.chunk(n)).merge(dress(m, "rb_concrete"), p, h)
        # the lighthouse on its spur, the hero of the start
        q = L["lighthouse"]; p = C.place(q["node"], q["lat"]); y = self.ground(p[[0, 2]])[0]
        self.m(self.chunk(q["node"])).merge(dress(self.sh.lighthouse(), "rb_stucco"), (p[0], y + 0.6, p[2]), self.yaw_road(q["node"]) + PI + 0.5); self.keepout.append((p[0], p[2], 34))
        self.gate(L["start_gate"]["node"], "START", "turquoise", 7.4)
        self.gate(L["checkpoint"]["node"] + 0.55, "CHECKPOINT", "signal", 8.6, big=True)
        n = L["welcome"]["node"]; p, _ = self.at(n, 1, 6.0); self.m(self.chunk(n)).merge(us.welcome(), p, self.yaw_road(n) + PI - 0.3); self.keepout.append((p[0], p[2], 5))
        for k in range(5): q, _ = self.at(n - 0.5 + 0.28 * k, 1, 4.9); self.put(f"bed_{k}", q[0], q[1], q[2], self.yaw_road(n) + PI / 2, node=n)
        self.pier(L["pier"])
        q = L["tower"]; p = C.place(q["node"], q["lat"]); y = float(C.place(q["node"], 20)[1]); m = self.m(self.chunk(q["node"])); yaw = self.yaw_road(q["node"]) + PI / 2
        b = kit.Hotel(self.sh, {"w": 46, "d": 22, "floors": q["floors"], "color": "white", "accent": "sky", "type": "slab"}, 3); m.merge(b.m, (p[0], y + 1.0, p[2]), yaw); base = Mesh("rb_stone"); base.box(0, -13, 0, 74, 14, 50, (0.36, 0.33, 0.28, 0)); m.merge(base, (p[0], y, p[2]), yaw); self.keepout.append((p[0], p[2], 40))
        for k in range(16): a = k / 16 * 2 * PI; x, z = p[0] + 31 * math.sin(a), p[2] + 24 * math.cos(a); self.put(f"palm_fan_{k % 4}", x, y + 0.9, z, a * 3, 0.85, 0.85, node=q["node"])
        self.marina(L["marina"]); self.surf_lot(L["surf_lot"])
        q = L["fish_shack"]; p = C.place(q["node"], q["lat"]); y = float(self.at(q["node"], 1, 1)[0][1]); self.m(self.chunk(q["node"])).merge(cal.fish_shack(self.sh).m, (p[0], y + 0.1, p[2]), self.yaw_road(q["node"]) + PI / 2); self.keepout.append((p[0], p[2], 9))
        self.arch(L["arch"]["node"]); self.gallery(*L["gallery"]["nodes"])
        x, z = L["observatory"]["at"]; y = self.ground([[x, z]])[0]
        e = C.pos[C.i(1900)]; self.m(self.chunk(1935)).merge(dress(self.sh.observatory(), "rb_stucco"), (x, y + 2.5, z), math.atan2(e[0] - x, e[2] - z)); self.keepout.append((x, z, 30))
        for i, (x, z) in enumerate(L["turbines"]):
            self.put(f"turbine_{i % 3}", x, self.ground([[x, z]])[0], z, PI + 0.55 + 0.05 * i)
        for i, (n, lat, h, r) in enumerate(self.t["stacks"]):
            p = C.place(n, lat); sur = 1140 <= n
            self.m(self.chunk(n)).merge(dress(self.sh.stack(h, r, i, ("rock_sur", "rock_sur2") if sur else ("rock_ochre", "rock_pale")), "rb_rock"), (p[0], self.land.sea, p[2]), i * 1.3)
        for br in self.t["bridges"]: self.bridge(br)
        for i, (x, z) in enumerate(((-420, 900), (-700, 1050), (-980, 1240), (-1150, 860), (-1500, 1550), (-1750, 1300), (-2300, 1900), (-2150, 2700), (-2050, 3500), (-1900, 4300), (-2500, 4600), (-3100, 4700), (-3900, 4300), (-4600, 4000))):
            self.put("sail_out", x, self.land.sea, z, 0.8 + 0.9 * math.sin(i * 2.1), 1.5, 1.5)

    def gate(self, node, txt, col, clear, big=False):
        """A start / checkpoint gantry: two pylons beyond the walls, a truss and a banner over the road."""
        c = self.sh.c; p, _, h = self.c.at(node); el, er = float(self.edge(node, -1)) + 1.3, float(self.edge(node, 1)) + 1.3
        m = Mesh(); w = c("white"); a = c(col); H = clear + (4.6 if big else 3.6)
        for x in (el, -er):                                               # +x is left
            m.box(x, -1.5, 0, 1.5, H + 2.2, 1.5, w); m.box(x, 0, 0, 1.62, 1.4, 1.62, a); m.box(x, H - 1.2, 0, 1.62, 1.2, 1.62, a)
            for k in range(3): m.bar((x + (k - 1) * 0.5, H + .5, 0), (x + (k - 1) * 0.5, H + 4.4, 0), 0.05, w); m.add([(x + (k - 1) * .5, H + 4.3, 0), (x + (k - 1) * .5, H + 3.1, 0), (x + (k - 1) * .5 + 0.2, H + 3.7, 1.8)], [(0, 1, 2)], a if k % 2 == 0 else w)
        cx, W = (el - er) / 2, el + er
        for y in (clear + 0.15, H - 0.25):
            for z in (-0.6, 0.6): m.box(cx, y, z, W, 0.2, 0.2, w, open_bottom=False)
        m.box(cx, clear + 0.35, 0, W * 0.80, H - clear - 0.7, 0.9, a, open_bottom=False)
        size = min((H - clear) * 0.62, W * 0.72 / (len(txt) * 0.98))                 # as tall as the banner lets it, never wider
        for z, yaw in ((-0.62, PI), (0.62, 0.0)): self.sh.text(m, self.text, txt, size, (cx, (clear + H - size) / 2, z), w, yaw=yaw, depth=0.12)
        self.m(self.chunk(node)).merge(dress(m, "rb_paint"), p, h)

    def surf_lot(self, q):
        """The parking lot on the cape where the surfers look at the waves: stalls, a low rail, boards leaning on it, tables."""
        n0, n1 = q["nodes"]; a1 = q["a"]; mid = (n0 + n1) / 2; m = self.m(self.chunk(mid))
        self.drape(n0, n1, 1, 6.0, a1, (0.135, 0.13, 0.12, 0), "rb_asphalt", 0.12, 14, 0.4)
        for s0 in (n0 + 1.0, n1 - 2.6): self.drape(s0, s0 + 1.6, 1, 0.1, 6.2, (0.135, 0.13, 0.12, 0), "rb_asphalt", 0.08, 5, 0.4); put = lambda shape, s, a, yaw=0.0, k=1.0: (lambda p: self.put(shape, p[0], self.ground(p[[0, 2]])[0] + 0.12, p[2], self.yaw_road(s) + yaw, k, k, node=s))(self.at(s, 1, a)[0])
        for s in np.arange(n0 + 0.7, n1 - 0.5, 0.47): self.drape(s, s + 0.02, 1, a1 - 5.6, a1 - 0.7, (0.6, 0.6, 0.57, 0), "rb_paint", 0.14, 3, 0.02)
        m.use("rb_wood"); last = None
        for s in np.arange(n0, n1 + 0.1, 0.45):
            p, _ = self.at(s, 1, a1 + 0.3); y = self.ground(p[[0, 2]])[0]; m.box(p[0], y - 0.3, p[2], 0.22, 1.1, 0.22, us.WOOD, yaw=self.yaw_road(s)); self.keepout.append((p[0], p[2], 1.2)); e = np.array([p[0], y + 0.62, p[2]])
            if last is not None: m.bar(last, e, 0.11, (0.24, 0.18, 0.125, 0), 6)
            last = e
        m.use("rb_solid")
        for i, s in enumerate((mid - 1.4, mid - 1.25, mid - 1.05, mid + 1.8, mid + 2.0)): put(f"board_{i % 3}", s, a1 - 0.05, PI / 2 + 0.1 * i)
        for s in (n0 + 1.2, n0 + 2.4, n1 - 1.4): put("picnic", s, a1 + 3.6, 0.3 * s)
        for s in (n0 + 0.8, n1 - 0.8): put("bin", s, a1 - 0.6)
        rng = np.random.default_rng(4)
        for s in np.arange(n0 + 2.9, n1 - 2.8, 0.42): put(("ice_0", "scrub_2", "ice_1", "scrub_4")[int(rng.integers(4))], s, rng.uniform(2.6, 4.6), rng.uniform(0, 6), rng.uniform(0.6, 0.9))
        for s in (n0 + 0.4, n0 + 3.3, mid, n1 - 3.4, n1 - 0.3): put(f"palm_fan_{int(rng.integers(3))}", s, 4.0, rng.uniform(0, 6), rng.uniform(0.6, 0.8))
        p, _ = self.at(n1 - 1.4, 1, 14); m.merge(cal.restroom(self.sh).m, (p[0], self.ground(p[[0, 2]])[0] + 0.1, p[2]), self.yaw_road(n1) + PI / 2); g = Mesh("rb_wood"); g.box(0, 0.6, 0, 4.4, 1.3, 0.12, (0.30, 0.20, 0.125, 0), open_bottom=False)
        for x in (-1.9, 1.9): g.box(x, -0.4, 0, 0.2, 2.6, 0.2, us.WOOD)
        for sg, yw in ((1, 0.0), (-1, PI)): us.text(g, "Gull Point", 0.46, 0, 1.24, 0.075 * sg, (0.72, 0.66, 0.50, 0), yaw=yw, font="script"); us.text(g, "SURF BEACH", 0.24, 0, 0.82, 0.075 * sg, (0.72, 0.66, 0.50, 0), yaw=yw)
        p, _ = self.at(n0 - 0.6, 1, 2.6); m.merge(g, (p[0], self.ground(p[[0, 2]])[0] + 0.1, p[2]), self.yaw_road(n0) + PI)
        for x in np.arange(n0, n1, 1.0):
            for a in (4, 12, 20, 28):
                if a < a1: k, _ = self.at(x, 1, a); self.keepout.append((k[0], k[2], 5))

    def pier(self, q):
        """The long wooden pier: planks on tarred piles, a white rail, sheds with signs, the wheel and a small coaster at its head."""
        n = q["node"]; C = self.c; sh = self.sh; p0 = C.place(n, q["from"]); p1 = C.place(n, q["to"]); y = float(C.place(n, 20)[1]) + 0.2; m = self.m(self.chunk(n)); d = p1 - p0; d[1] = 0; L = float(np.linalg.norm(d)); d /= L
        yaw = math.atan2(d[0], d[2]); t = Mesh("rb_wood"); wood, tar, w = (0.33, 0.255, 0.18, 0), (0.085, 0.065, 0.05, 0), sh.c("white"); under = self.land.sea - 9 - y; head = L - 92
        for z0, z1, hw in ((-6, head, 6.5), (head, L, 33.0)):
            for z in np.arange(z0, z1 - 0.1, 8.0): z2 = min(z + 8.0, z1); t.add([(-hw, 0, z), (hw, 0, z), (hw, 0, z2), (-hw, 0, z2)], [(0, 2, 1), (0, 3, 2)], wood, uv=[(z, -hw), (z, hw), (z2, hw), (z2, -hw)])
            t.box(0, -0.75, (z0 + z1) / 2, 2 * hw, 0.72, z1 - z0, tar, open_bottom=False)
        for z in np.arange(3, L, 7.5):
            xs = (-5.6, -1.9, 1.9, 5.6) if z < head else (-31, -21, -10.5, 0, 10.5, 21, 31)
            for x in xs: t.tube([(x * 1.04, under, z), (x, -0.7, z)], [0.24, 0.21], tar, 6, True, False)
            t.box(0, -1.15, z, xs[-1] * 2 + 0.8, 0.40, 0.34, tar, open_bottom=False)
            if int(z / 7.5) % 2 == 0:
                for a, b in zip(xs, xs[1:]): t.bar((a, -7.5, z), (b, -1.2, z), 0.08, tar, 4)
        t.use("rb_paint")
        for a, b in [((-6.4, 0), (-6.4, head)), ((6.4, 0), (6.4, head)), ((-6.4, head), (-32.8, head)), ((6.4, head), (32.8, head)), ((-32.8, head), (-32.8, L)), ((32.8, head), (32.8, L)), ((-32.8, L), (32.8, L))]:
            a, b = np.array([a[0], 0, a[1]]), np.array([b[0], 0, b[1]]); k = max(int(np.linalg.norm(b - a) / 2.4), 1)
            for h, rr in ((1.08, 0.07), (0.72, 0.035), (0.38, 0.035)): t.bar(a + (0, h, 0), b + (0, h, 0), rr, w)
            for i in range(k + 1): e = a + (b - a) * i / k; t.box(e[0], 0, e[2], 0.13, 1.1, 0.13, w)
        for i, z in enumerate(np.arange(22, head - 8, 34.0)):                                                        # sheds on the walk
            s = 1 if i % 2 else -1; k = cal.shops(sh, 11, 4.2, ("sky", "cream", "white")[i % 3], ("navy", "signal", "turquoise")[i % 3], [("BAIT", "CHURROS", "ICE CREAM", "PHOTOS", "TICKETS")[i % 5]], i, 1, "siding"); name = ("BAIT", "CHURROS", "ICE CREAM", "PHOTOS", "TICKETS")[i % 5]
            k.text(name, 0.85, (0, 2.75, -2.17), ((0.03, 0.10, 0.18, 0), (0.42, 0.06, 0.03, 0))[i % 2], yaw=PI, depth=0.05); G = kit.Face(k.m, (0, 0, -2.1), PI, i)            # the side the beach sees
            for x in (-4.2, -1.6, 1.0, 3.6): G.box(x - 0.72, x + 0.72, 0.98, 2.30, 0, 0.04, "rb_paint", w); G.glass(x - 0.6, x + 0.6, 1.1, 2.2, 0.05, (x - 1.3, 2.6, 0, 3, int(x + 5), 0))
            t.merge(k.m, (s * 3.9, 0, z), -s * PI / 2)
        for i, z in enumerate(np.arange(12, L, 17.0)): t.merge(fit.path_lamp(), (6.0 if i % 2 else -6.0, 0, z))
        t.merge(dress(sh.ferris(), "rb_paint"), (0, 0, head + 55), PI / 2)
        for (x, z, ww, dd, col, name) in ((0, head + 16, 30, 16, "cream", "ARCADE"), (-23, head + 24, 12, 14, "sky", "PELICAN GRILL"), (23, head + 24, 12, 14, "white", "CAROUSEL")):
            k = cal.shops(sh, ww, dd, col, "signal", [name] if ww < 20 else ["BUMPER CARS", name, "PRIZES"], 2, 1, "siding"); t.merge(k.m, (x, 0, z), PI)
            for i, a in enumerate(np.linspace(-ww / 2, ww / 2, 5)): t.use("rb_paint").bar((x + a, 5.0, z), (x + a, 9.5, z), 0.05, w); t.use("rb_fabric").add([(x + a, 9.4, z), (x + a, 8.6, z), (x + a + 1.3, 9.0, z + 0.2)], [(0, 1, 2)], [(0.45, 0.06, 0.04, 0), (0.05, 0.13, 0.3, 0)][i % 2])
        for i in range(9): t.merge(cal.shops(sh, 5.5, 4.5, ("white", "sky", "cream")[i % 3], ("signal", "navy", "turquoise")[i % 3], [""], i, 1, "siding", True).m, (-26 + 6.5 * i, 0, L - 5), PI)
        track = [(24 * math.cos(a), 6 + 5.5 * math.sin(2 * a + 0.6) + 2.0 * math.sin(3 * a), head + 62 + 16 * math.sin(a)) for a in np.linspace(0, 2 * PI, 49)]
        for o in (-0.5, 0.5): t.use("rb_paint").tube([(x * (1 + o / 26), h, head + 62 + (z - head - 62) * (1 + o / 18)) for x, h, z in track], [0.10] * 49, (0.55, 0.33, 0.05, 0), 4, False, False)
        for x, h, z in track[::2]: t.bar((x, 0, z), (x, h, z), 0.10, (0.50, 0.49, 0.46, 0), 4)
        m.merge(t, (p0[0], y, p0[2]), yaw); self.keepout.append((p0[0], p0[2], 10))

    def marina(self, q):
        c = self.sh.c; n0, n1 = q["nodes"]; sea = self.land.sea; rng = np.random.default_rng(8)
        for n in np.arange(n0, n1 + 1, 8.0):
            a = float(curve(self.t["coast"], n)); p0, p1 = self.c.place(n, a - 6), self.c.place(n, a + 66)
            d = p1 - p0; d[1] = 0; L = float(np.linalg.norm(d)); yaw = math.atan2(d[0], d[2]); t = Mesh("rb_wood"); t.box(0, 0.35, L / 2, 2.6, 0.45, L, (0.36, 0.30, 0.22, 0), open_bottom=False)
            for z in np.arange(4, L, 12): t.bar((1.4, -5, z), (1.4, 2.2, z), 0.18, c("white"), 6)
            self.m(self.chunk(n)).merge(t, (p0[0], sea, p0[2]), yaw)
            R = rot_y(yaw)
            for z in np.arange(16, L - 1, 4.9):
                for s in (-1, 1):
                    if rng.uniform() < 0.12: continue
                    k = rng.uniform(0.75, 1.15); o = R @ np.array([s * (2.0 + 5.0 * k), 0, z])
                    self.put("boat_sail" if rng.uniform() < 0.72 else "boat_motor", p0[0] + o[0], sea + 0.1, p0[2] + o[2], yaw + s * PI / 2, k, k, node=n)

    def arch(self, node):
        """A rock arch over the road: the gate of the cliffs."""
        C = self.c; p, _, h = C.at(node); el, er = float(self.edge(node, -1)), float(self.edge(node, 1)); cx = (el - er) / 2; hw = (el + er) / 2
        nt, nz = 19, 7; th = np.linspace(-0.12, PI + 0.12, nt); z = np.linspace(-10, 10, nz); m = Mesh()
        T, Z = np.meshgrid(th, z, indexing="ij"); e = np.abs(Z) / 10
        n1 = fbm(T * 2.3 + 1.7, Z / 6.0, 3, 101); n2 = fbm(T * 2.0 - 4.1, Z / 7.0, 3, 131)
        ri = 1 + 0.10 * np.maximum(n1 + 0.4, 0) + 0.10 * e ** 2
        ro = 1 + 0.16 * n2 - 0.16 * e ** 2 + 0.10 * np.sin(T * 3 + 0.6)
        inn = np.stack([cx + (hw + 3.4) * ri * np.cos(T), 13.2 * ri * np.sin(T), Z * 0.9 + 1.2 * n1], -1)
        out = np.stack([cx + (hw + 15.5) * ro * np.cos(T), 25.5 * ro * np.sin(T), Z * 1.05 + 2.0 * n2], -1)
        rows = [inn[:, j] for j in range(nz)] + [out[:, j] for j in range(nz - 1, -1, -1)]; k = len(rows)
        v = np.stack(rows, 1).reshape(-1, 3); rng = np.random.default_rng(4); a, b = self.sh.c("rock_sur"), self.sh.c("rock_sur2")
        for i in range(nt - 1):
            for j in range(k):
                q = [i * k + j, i * k + (j + 1) % k, (i + 1) * k + (j + 1) % k, (i + 1) * k + j]
                y = v[q, 1].mean(); w = 0.5 + 0.5 * math.sin(y * 0.55 + v[q[0], 2] * 0.12); col = a * (1 - w) + b * w
                f = 0.72 if j < nz - 1 else 1.0
                m.add(v[q], [(0, 1, 2), (0, 2, 3)], shade(col, f * rng.uniform(0.9, 1.08)))
        self.m(self.chunk(node)).merge(dress(m, "rb_rock"), p, h); self.keepout.append((p[0], p[2], 26))

    def gallery(self, n0, n1):
        """A half gallery: the road under a concrete roof, open to the sea between columns."""
        c = self.sh.c; w = us.CONC; C = self.c
        for key, s in self.pieces(n0, n1, 0.5):
            p, r, _ = C.at(s); el, er = self.edge(s, -1), self.edge(s, 1); r = r.copy(); r[:, 1] = 0; base = C.place(s, np.zeros(len(s))); m = self.m(key)
            L, R = float(el.max()), float(er.max())
            m.sweep(base, r, [(-L - 0.55, -0.6), (-L - 0.55, 7.0), (R + 1.7, 7.0), (R + 1.7, 8.1), (R + 0.6, 8.3), (-L - 7.0, 10.6)], [shade(w, 0.9), shade(w, 0.85), w, w, c("sagebrush", 1.0)], mat="rb_concrete")
        for s in np.arange(n0, n1 + 0.1, 1.25):
            q, _ = self.at(s, 1, 0.95); m = self.m(self.chunk(min(s, n1 - 0.1))); yaw = self.yaw_road(s)
            m.use("rb_concrete").box(q[0], q[1] - 3, q[2], 0.75, 10.2, 1.05, w, yaw=yaw); m.use("rb_solid")
        self.run(n0, n1, 1, 0.55, [(-0.2, -0.4), (-0.2, 0.75), (0.25, 0.75), (0.25, -0.6)], w, mat="rb_concrete")
        for s in (n0, n1):                                                # portal frames
            p, _, h = C.at(s); el, er = float(self.edge(s, -1)), float(self.edge(s, 1)); m = Mesh(); cx, W = (el - er) / 2, el + er
            m.box(cx + 1.5, 7.0, 0, W + 9.0, 3.2, 1.6, shade(w, 1.05), open_bottom=False); m.box(-er - 1.6, -4, 0, 2.0, 11, 1.6, shade(w, 1.05)); m.box(el + 2.0, -1, 0, 2.6, 9, 1.6, shade(w, 1.05))
            self.m(self.chunk(min(s, n1 - 0.1))).merge(dress(m, "rb_concrete"), C.place(s, 0.0), h)

    def bridge(self, br):
        """An open-spandrel arch of concrete, as they were built along this coast around 1930: two ribs, slender columns, tall piers."""
        w = us.CONC; C = self.c; n0, n1 = br["nodes"]
        for key, s in self.pieces(n0, n1, 0.5):                            # underside of the deck
            base = C.place(s, np.zeros(len(s))); _, r, _ = C.at(s); el, er = float(self.edge(s, -1).max()) + 0.55, float(self.edge(s, 1).max()) + 0.55
            self.m(key).sweep(base, r, [(er, -1.7), (er - 1.6, -1.9), (er - 1.9, -2.7), (-el + 1.9, -2.7), (-el + 1.6, -1.9), (-el, -1.7)], shade(w, 0.8), mat="rb_concrete")
        a0, a1 = br["arch"]; N = 33; s = np.linspace(a0, a1, N); t = np.linspace(-1, 1, N); m = self.m(self.chunk((n0 + n1) / 2)); el, er = float(self.edge(a0, -1)), float(self.edge(a0, 1)); m.use("rb_concrete")
        for lat in (-el * 0.66, er * 0.66):
            top = C.place(s, np.full(N, lat)); foot = self.ground(top[[0, -1]][:, [0, 2]]).min(); drop = np.interp(t, [-1, 1], [top[0, 1] - foot, top[-1, 1] - foot]) + 2.0
            y = top[:, 1] - 4.6 - (drop - 4.6) * np.abs(t) ** 2.0; arc = np.stack([top[:, 0], y, top[:, 2]], 1); _, r, _ = C.at(s); th = 1.5 + 0.9 * np.abs(t)
            for k in range(N - 1): m.sweep(arc[k:k + 2], r[k:k + 2], [(-0.95, 0), (-0.95, float(th[k])), (0.95, float(th[k])), (0.95, 0)], w, closed=True, mat="rb_concrete")
            for k in range(0, N, 2):
                h = top[k, 1] - 2.5 - (y[k] + 1.2)
                if h > 0.5: m.box(top[k, 0], y[k] + 1.2, top[k, 2], 0.95, h, 0.55, w, yaw=self.yaw_road(s[k])); m.box(top[k, 0], top[k, 1] - 3.1, top[k, 2], 1.5, 0.7, 0.8, w, yaw=self.yaw_road(s[k]))
            for n in (n0 + 1.0, a0 - 0.45, a1 + 0.45, n1 - 1.0):
                q = C.place(n, lat); g = self.ground(q[[0, 2]])[0]
                if q[1] - 2 > g: m.box(q[0], g - 2, q[2], 2.6, q[1] - 2.2 - g + 2, 1.9, w, yaw=self.yaw_road(n), top=0.82)
        m.use("rb_solid")

    # --- plants and small things ---
    def rows(self):
        rng = np.random.default_rng(12); streets = [s["node"] for s in self.t["streets"]]
        for r in self.t["rows"]:
            side = -1 if r["side"] == "l" else 1
            for s in np.arange(r["nodes"][0], r["nodes"][1] + 1e-6, r["every"]):
                if r.get("gaps") and any(abs(s - g) < 1.8 for g in streets): continue
                p, o = self.at(s, side, r["a"]); y = max(self.ground(p[[0, 2]])[0], p[1]) if 246 <= s <= 554 else self.ground(p[[0, 2]])[0]
                k = rng.uniform(*r["scale"]); f = r.get("face")
                yaw = math.atan2(-o[0], -o[2]) if f == "road" else (math.atan2(o[0], o[2]) if f == "sea" else rng.uniform(0, 6.28))
                if any(x0 <= s <= x1 for x0, x1 in r.get("skip", [])): continue
                if r["shape"].startswith("palm:"): self.palm(r["shape"][5:], p[0], y + (0.1 if 246 <= s <= 554 else -0.1), p[2], rng, s, r["scale"])
                else: q = GROUPS.get(r["shape"], (r["shape"],)); self.put(q[int(rng.integers(len(q)))], p[0], y + (0.16 if f else -0.1), p[2], yaw, k, k, node=s)
                self.keepout.append((p[0], p[2], 1.6))
        for q in self.t["poles"]: self.pole_line(*q["nodes"], -1 if q["side"] == "l" else 1, q["a"], q["every"])
        foot = self.footprint()
        for q in self.t["bent"]:                                          # Monterey cypresses on the edge of the cliffs, bent inland
            side = -1 if q["side"] == "l" else 1
            for s in np.arange(q["nodes"][0], q["nodes"][1], q["every"]):
                s = s + rng.uniform(-0.4, 0.4) * q["every"]; k = rng.uniform(0.75, 1.25); v = int(rng.integers(2)); low = foot[f"cypress_{v}"] * k + 0.6; a = max(rng.uniform(*q["a"]), low); p, o = self.at(s, side, a); y = self.ground(p[[0, 2]])[0]
                if y < self.land.sea + 4 or rng.uniform() < 0.25 or self.land.fields(p[[0, 2]][None])[1][0] < low - 0.2: continue
                w = v; v = -o * side; self.put(f"cypress_{w}", p[0], y - 0.1, p[2], math.atan2(v[0], v[2]) + rng.normal(0, 0.25), k, k * rng.uniform(0.85, 1.05), node=s); self.keepout.append((p[0], p[2], 3))

    def footprint(self):
        """Per shape the largest radius below 8.8 m (that is 6.6 m for a tree scaled to 0.75: what must stay out of the corridor), at scale 1."""
        out = {}
        for k, (near, _) in self.lib.items():
            v, f, _, _ = near.arrays()[:4]; e = v[f].reshape(-1, 3); lo = v[f][:, :, 1].min(1)
            r = np.hypot(e[:, 0], e[:, 2]).reshape(-1, 3).max(1)
            out[k] = float(r[lo < 8.8].max()) if (lo < 8.8).any() else 0.0
        return out

    def spread(self):
        """Shape: (radius, height) of the plants under which the ground is dark (build_world.under)."""
        out = {}
        for k in self.lib:
            if k.startswith(("oak_", "scrub_")) and "_far" not in k: v = self.lib[k][0].arrays()[0]; out[k] = (float(np.percentile(np.hypot(v[:, 0], v[:, 2]), 90)), float(v[:, 1].max()))
        return out

    def scatter(self):
        foot = self.footprint(); C = self.c
        cell = 4.0; grid = {}
        for x, z, r in self.keepout: grid.setdefault((int(x // 40), int(z // 40)), []).append((x, z, r))

        def blocked(x, z):
            i, j = int(x // 40), int(z // 40)
            return any((x - a) ** 2 + (z - b) ** 2 < r * r for u in (-1, 0, 1) for w in (-1, 0, 1) for a, b, r in grid.get((i + u, j + w), ()))
        near = {}

        def free(x, z, g):
            i, j = int(x // cell), int(z // cell); n = int(g // cell) + 1
            for u in range(i - n, i + n + 1):
                for w in range(j - n, j + n + 1):
                    for a, b in near.get((u, w), ()):
                        if (a - x) ** 2 + (b - z) ** 2 < g * g: return False
            return True
        streets = self.t["streets"]
        for ri, r in enumerate(self.t["scatter"]):
            ri = r.get("seed", ri); rng = np.random.default_rng(100 + ri); side = -1 if r["side"] == "l" else 1
            n0, n1 = r["nodes"]; a0, a1 = r["a"]; N = int(r["per_ha"] * (n1 - n0) * 6.0 * (a1 - a0) / 1e4 * 1.5)
            s = rng.uniform(n0, n1, N); a = rng.uniform(a0, a1, N)
            names, w = zip(*[(q, r["shapes"][g] / len(GROUPS.get(g, (g,)))) for g in r["shapes"] for q in GROUPS.get(g, (g,))]); w = np.array(w); pick = rng.choice(len(names), N, p=w / w.sum())
            k = rng.uniform(*r.get("scale", [0.75, 1.25]), N); asp = rng.uniform(0.9, 1.12, N); yaw = rng.uniform(0, 2 * PI, N); tone = rng.uniform(0.86, 1.14, (N, 1)) * (1 + rng.uniform(-0.06, 0.06, (N, 3)))
            low = np.array([foot[names[i]] for i in pick]) * k
            a = np.maximum(a, low + 0.45)
            p, _ = self.at(s, side, a); xz = p[:, [0, 2]]; f = self.land.fields(xz); H = self.land.height(xz, f)
            Hx, Hz = self.land.height(xz + (1.5, 0)), self.land.height(xz + (0, 1.5)); slope = np.hypot(Hx - H, Hz - H) / 1.5
            H = np.minimum(H, np.mean([self.land.height(xz + q) for q in ((3, 0), (-3, 0), (0, 3), (0, -3))], 0))          # (the mesh cuts the corners of a crest)
            cl = 0.5 + 0.5 * fbm(xz[:, 0] / 30, xz[:, 1] / 30, 3, 200 + ri)
            ok = (slope < r.get("slope", 0.7)) & (H > self.land.sea + 1.3) & (cl > r["clump"]) & (np.where(side < 0, True, f[3] > 2.5)) & (np.abs(f[1] - a) < 1.0 + a * 0.4) & (f[1] > low + 0.35)
            if r.get("bare"): ok &= rng.uniform(0, 1, N) < (1 - self.land.cover(xz)) ** 0.5
            if r.get("cover"): ok &= rng.uniform(0, 1, N) < self.land.cover(xz) ** r["cover"]
            for g in r.get("clear", []): ok &= ~((s > g[0]) & (s < g[1]))
            for br in self.t["bridges"]: ok &= ~((s > br["nodes"][0] - 3) & (s < br["nodes"][1] + 3) & (a < 60))
            for st in streets: ok &= ~((np.abs(s - st["node"]) * 6 * (1 + a / 700) < 9) & (a < st["len"] + 8) & (side < 0))
            ok &= ~((s > 1482) & (s < 1516) & (side < 0) & (a < 9))
            for i in np.flatnonzero(ok):
                x, z = xz[i]
                if blocked(x, z) or not free(x, z, r["gap"] * k[i]): continue
                near.setdefault((int(x // cell), int(z // cell)), []).append((x, z))
                self.put(names[pick[i]], x, H[i] - 0.12, z, yaw[i], k[i], k[i] * asp[i], tone[i], s[i])
        # woods on the hills
        fw = self.t["far_woods"]; rng = np.random.default_rng(55); N = int(fw["per_ha"] * 1900 * 6 * (fw["a"][1] - fw["a"][0]) / 1e4 * 3)
        s = rng.uniform(0, 1900, N); a = fw["a"][0] + (fw["a"][1] - fw["a"][0]) * rng.uniform(0, 1, N) ** 1.4; p, _ = self.at(s, -1, a); xz = p[:, [0, 2]]
        n1 = fbm(xz[:, 0] / 70, xz[:, 1] / 70, 4, 61); n3 = fbm(xz[:, 0] / 420, xz[:, 1] / 420, 3, 63); f = self.land.fields(xz)
        ok = (n3 + 0.45 * n1 > np.where(s < 900, 0.02, 0.16)) & (np.abs(f[1] - a) < a * 0.4) & ~((s > 246) & (s < 556) & (a < 350)) & (f[3] > 40)
        xz, s, a = xz[ok], s[ok], a[ok]; H = self.land.height(xz)
        for i in range(len(xz)):
            if blocked(*xz[i]) or not free(xz[i][0], xz[i][1], 6.0): continue
            near.setdefault((int(xz[i][0] // cell), int(xz[i][1] // cell)), []).append(tuple(xz[i]))
            k = rng.uniform(0.9, 1.5); t = rng.uniform(0.8, 1.1)
            self.put(("oak_far_0", "oak_far_1", "oak_far_2", "scrub_far")[i % 4] if s[i] < 900 else (("pine_far", "oak_far_0", "pine_far")[i % 3] if s[i] < 1560 else ("redwood_far_0", "pine_far", "redwood_far_1")[i % 3]), xz[i][0], H[i] - 0.3, xz[i][1], i, k, k, (t, t, t), s[i])

    def shore_rocks(self):
        rng = np.random.default_rng(31)
        for (n0, n1, per) in ((570, 960, 0.7), (1142, 1735, 1.5), (30, 110, 1.0)):
            for s in np.arange(n0, n1, 1 / per):
                lat = float(curve(self.t["coast"], s)) + rng.uniform(-3, 9); q = self.c.place(s, lat)
                if abs(self.c.locate(q[[0, 2]][None])[1][0]) < 20 or noise(s / 7.0, 1.5, 9) < -0.35: continue
                k = rng.uniform(1.2, 4.2); self.put("rock_sur" if s > 1130 else "rock_a", q[0], self.land.sea - 0.5, q[2], rng.uniform(0, 6), k, k * rng.uniform(0.7, 1.3), node=s)

    def signs(self):
        """The game's hittable signs (inside the invisible walls), each replaced by one of ours at its own place."""
        C = self.c; d = C.raw
        for i, n in enumerate(d["prop_node"]):
            h = C.head[C.i(n)]; lat = -d["prop_x"][i] * -math.cos(h) + d["prop_z"][i] * math.sin(h)
            if not (-C.bar_l[C.i(n)] - 0.5 < lat < C.bar_r[C.i(n)] + 0.5): continue
            w = d["prop_width"][i]
            j = np.clip(np.arange(n + 4, n + 22) + C.before, 0, C.total - 1); turn = float(C.head[j[-1]] - C.head[j[0]])
            k = len(self.hits); town = 240 < n < 560
            if w > 8: shape = "banner"
            elif w > 3: shape = "feather_flag"
            elif abs(turn) > 0.42: shape = "chevron_l" if turn > 0 else "chevron_r"
            elif abs(turn) > 0.20: shape = "curve_l" if turn > 0 else "curve_r"
            else: shape = ("speed_35", "route", "marker")[k % 3] if town else ("speed_55", "route", "marker", "call_box", "winding", "speed_55")[k % 6]
            self.hits.append({"prop": i, "node": int(n), "shape": shape, "yaw": round(float(wrap(h + PI)), 4)})

    # --- the library ---
    def library(self):
        s = self.sh; L = self.lib; one = lambda m: (m, None)
        for name, (_, make) in trees.shapes().items(): L[name] = (make(), trees.far(name))
        for a, b in (("oak_far_0", "oak_0"), ("oak_far_1", "oak_1"), ("oak_far_2", "oak_2"), ("scrub_far", "scrub_1"), ("pine_far", "pine"), ("redwood_far_0", "redwood_0"), ("redwood_far_1", "redwood_1")): L[a] = one(trees.far(b))
        for i in range(3): L[f"hedge_{i}"] = one(sprigs.hedge(i)); L[f"fern_{i}"] = one(trees.fern(20 + i))
        for i in range(3): L[f"cobbles_{i}"] = one(things.cobbles(300 + i, 7 + 3 * i))
        for k, scale, sink in (("boulder", 1.0, 0.12), ("stone", 1.0, 0.08), ("branch_0", 1.5, 0.02), ("branch_1", 1.6, 0.02)): L[k] = one(things.one(k, scale, (1.12, 1.0, 0.86) if k in ("boulder", "stone") else (0.85, 0.82, 0.80), sink))
        for i in range(3): L[f"meadow_{i}"] = one(sprigs.straw(84 + i, ("straw", "ears", "straw")[i], 1.7, 0.95, 4, (0.95, 0.97, 0.95), 0.62))
        for i in range(6): L[f"bed_{i}"] = one(sprigs.bed(2.6, 1.0, 50 + i, i % 3 != 2))
        for i in range(2): L[f"ice_{i}"] = one(trees.ice_plant(70 + i)); L[f"straw_{i}"] = one(sprigs.straw(74 + i, ("straw", "ears")[i])); L[f"news_{i}"] = one(us.news_box(((0.045, 0.075, 0.120, 0), (0.200, 0.075, 0.040, 0))[i]))
        L["dune_grass"] = one(trees.grass(78, (0.40, 0.38, 0.23), 0.9, 1.0, 4, 0.5)); L["grass_edge"] = one(sprigs.turf(1)); L["turf_0"] = one(sprigs.turf(2)); L["turf_1"] = one(sprigs.turf(3)); L["planter"] = one(fit.planter()); L["planter_pot"] = one(fit.pot())
        for name, f in (("lamp", us.cobra), ("path_lamp", fit.path_lamp), ("bench", fit.bench), ("bin", fit.bin_), ("bollard", fit.bollard), ("guard_tower", fit.guard_tower), ("hydrant", us.hydrant), ("meter", us.meter), ("pole", us.pole), ("post", us.delineator), ("marker", us.object_marker), ("call_box", us.call_box), ("route", us.route),
                        ("shelter", fit.shelter), ("crossing_sign", fit.crossing_sign), ("volleyball", fit.volleyball), ("picnic", fit.picnic), ("table", fit.table_set)): L[name] = one(f())
        L["speed_35"], L["speed_55"], L["curve_l"], L["curve_r"], L["winding"] = [one(q) for q in (us.speed("35"), us.speed("55"), us.diamond("curve_l", "40"), us.diamond("curve_r", "40"), us.diamond("wind"))]; L["chevron_l"], L["chevron_r"] = one(us.chevron(False)), one(us.chevron(True))
        for i, q in enumerate(((fit.CREAM, fit.CREAM), (fit.NAVY, fit.CREAM), (fit.TEAL, fit.CREAM))): L[f"beach_set_{i}"] = one(fit.beach_set(*q))
        for i, q in enumerate(((0.45, 0.06, 0.035, 0), (0.03, 0.12, 0.33, 0), (0.66, 0.40, 0.05, 0), (0.62, 0.60, 0.54, 0), (0.05, 0.27, 0.24, 0))): L[f"parasol_{i}"] = one(fit.camp(q, i))
        for i in range(3): L[f"towel_{i}"] = one(fit.towel(i)); L[f"board_{i}"] = one(fit.surfboard(i))
        L["table_shade"] = one(fit.table_set(fit.CREAM)); L["agave"] = one(dress(s.agave(), "rb_leafy"))
        for i, q in enumerate(((0.60, 0.58, 0.53, 0.0), fit.NAVY, (0.42, 0.10, 0.07, 0.0))): L[f"flag_{i}"] = one(fit.flagpole(q))
        L["rock_a"] = one(dress(s.rock(3, "rock_pale"), "rb_rock")); L["rock_sur"] = one(dress(s.rock(5, "rock_sur"), "rb_rock"))
        # the houses of the grid: their plaster is white, the instance's tint gives the colour; and a plainer version for afar
        two = {f"bung_{i}": (lambda f, i=i: cal.bungalow(s, i, f)) for i in range(3)} | {f"coast_{i}": (lambda f, i=i: cal.beach_house(s, i, f)) for i in range(5)} | {f"villa_{i}": (lambda f, i=i: cal.villa(s, i, f)) for i in range(2)}
        two |= {"ding_0": lambda f: cal.dingbat(s, 15, 24, "white", "mint", "THE CAPRI", 1, 2, f), "ding_1": lambda f: cal.dingbat(s, 17, 24, "white", "rose", "LAUREL ARMS", 2, 2, f), "flat_0": lambda f: cal.apartments(s, 20, 18, 3, "white", "timber_grey", 1, f), "flat_1": lambda f: cal.apartments(s, 24, 18, 4, "white", "sky", 3, f),
                "shop_0": lambda f: cal.shops(s, 16, 16, "white", "navy", ["LAUNDRY", "TAQUERIA"], 1, 1, "stucco", f), "shop_1": lambda f: cal.shops(s, 18, 16, "white", "signal", ["HARDWARE", "RECORDS"], 4, 2, "stucco", f), "span_0": lambda f: cal.spanish(s, 18, 14, 2, 3, f)}
        for k, make in two.items(): L[k] = (make(False).m, make(True).m)
        for k in range(3): L[f"turbine_{k}"] = one(s.turbine(0.4 + 0.7 * k))
        L["boat_sail"] = one(dress(s.boat(True), "rb_paint", 0.5)); L["boat_motor"] = one(dress(s.boat(False, "sky"), "rb_paint", 0.5)); L["sail_out"] = one(s.sail_out()); L["feather_flag"] = one(s.feather_flag("navy"))
        b = Mesh("rb_paint"); b.box(0, 6.1, 0, 10.4, 1.7, 0.12, s.c("white"), open_bottom=False)
        for k in range(8): b.box(-4.55 + 1.3 * k, 6.1 + 0.85 * (k % 2), 0.07, 0.65, 0.85, 0.01, s.c("dark")); b.box(-4.55 + 1.3 * k - 0.65, 6.1 + 0.85 * ((k + 1) % 2), 0.07, 0.65, 0.85, 0.01, s.c("dark"))
        L["banner"] = one(b)

    def build(self):
        self.library()
        for f in (self.edges, self.promenade, self.street_furniture, self.streets, self.front, self.landmarks, self.town, self.coast_houses, self.beach, self.rows, self.shore_rocks, self.signs, self.scatter):
            f()
            print("  %-12s solid triangles %d, instances %d" % (f.__name__, sum(len(m.arrays()[1]) for m in self.solid.values()), sum(len(v) for v in self.inst.values())), flush=True)
