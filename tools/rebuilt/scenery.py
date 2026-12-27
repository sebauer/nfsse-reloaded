"""Everything that stands on the land of a Rebuilt world, placed from the design table: road edges, the promenade, town,
beach, pier, landmarks, plants, signs. One-off things go into the zone's `solid` meshes, repeated ones are instances of
shapes.py (drawn as MultiMeshes)."""
import math

import numpy as np

from course import curve, fbm, noise, srgb, sstep, wrap
import fittings as fit
import flora
import kit
from meshlib import Mesh, rgb, rot_y, shade
from shapes import Shapes

PI = math.pi
PIECE = 48              # nodes per piece of a zone (about 290 m): the unit of culling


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

    # --- the edges of the road ---
    def edges(self):
        c = self.sh.c
        for e in self.t["edges"]:
            n0, n1 = e["nodes"]; side = -1 if e["side"] == "l" else 1; k = e["kind"]
            if k == "rail":
                self.run(n0, n1, side, 0.22, [(0.02, 0.40), (-0.05, 0.47), (0.03, 0.56), (-0.05, 0.65), (0.02, 0.73)], c("steel", 1.0, 0.3))
                self.posts(n0, n1, 0.5, side, 0.36, (0.13, 0.78, 0.13), c("timber_grey", 0.8))
            elif k == "fence":
                self.posts(n0, n1, 0.5, side, 0.5, (0.15, 1.25, 0.15), c("timber_grey"))
                for y in (0.45, 0.92):
                    self.run(n0, n1, side, 0.40, [(-0.03, y), (0.03, y), (0.03, y + 0.13), (-0.03, y + 0.13)], c("timber_grey", 1.08), closed=True)
            elif k == "stone_low":
                self.run(n0, n1, side, 0.45, [(-0.28, -0.3), (-0.24, 0.55), (-0.28, 0.62), (0.28, 0.62), (0.28, -0.6)], [c("rock_pale", 0.85), c("rock_pale", 1.1), c("rock_pale", 1.15), c("rock_pale", 0.8)])
            elif k == "parapet":
                for s in np.arange(n0, n1 - 0.6, 0.78):
                    ss = np.array([s, s + 0.56]); p, o = self.at(ss, side, 0.42); w = c("white", 0.97)
                    self.m(self.chunk(s)).sweep(p, o, [(-0.24, -0.4), (-0.21, 0.72), (0.21, 0.72), (0.24, -0.8)], [w, shade(w, 1.05), shade(w, 0.8)], closed=False)
                    for j in (0, 1):
                        q = p[j]; d = o[j]
                        self.m(self.chunk(s)).add([q - d * .24 - (0, .4, 0), q + d * .24 - (0, .4, 0), q + d * .21 + (0, .72, 0), q - d * .21 + (0, .72, 0)], [(0, 1, 2), (0, 2, 3)], shade(w, 0.9))
            elif k == "sandfence":
                rng = np.random.default_rng(n0 + side)
                s = np.arange(n0, n1, 0.2); a = 0.7 + 0.35 * noise(s / 3.0, 0.5, 5); keep = noise(s / 9.0, 4.5, 6) > -0.45
                p, o = self.at(s[keep], side, a[keep]); y = self.ground(p[:, [0, 2]])
                for q, yy, sk in zip(p, y, s[keep]):
                    self.m(self.chunk(sk)).box(q[0], yy - 0.25, q[2], 0.07, 1.0 + rng.uniform(0.1, 0.45), 0.05, c("timber_grey", rng.uniform(0.75, 1.1)), yaw=rng.uniform(0, 3))
            elif k == "logs":
                self.posts(n0, n1, 0.5, side, 0.55, (0.2, 0.62, 0.2), c("timber", 0.85))
                self.run(n0, n1, side, 0.55, [(-0.11, 0.42), (0.11, 0.42), (0.11, 0.6), (-0.11, 0.6)], c("timber", 1.05), closed=True)
            elif k == "posts":
                for s in np.arange(n0, n1, 4.0):
                    p, _ = self.at(s, side, 0.35); self.put("post", *p, self.yaw_road(s) + PI, node=s)
            elif k == "bridge":
                w = c("white", 0.94)
                self.run(n0, n1, side, 0.0, [(0.0, 0.0), (0.0, 0.95), (0.42, 0.95), (0.42, -1.7)], [w, shade(w, 1.05), shade(w, 0.85)])

    def posts(self, n0, n1, every, side, a, size, col):
        s = np.arange(n0, n1 + 1e-6, every); p, _ = self.at(s, side, a)
        y = np.minimum(self.ground(p[:, [0, 2]]), p[:, 1])
        for q, yy, sk in zip(p, y, s):
            self.m(self.chunk(sk)).box(q[0], yy - 0.3, q[2], size[0], q[1] - yy + 0.3 + size[1], size[2], col, yaw=self.yaw_road(sk))

    # --- promenade and town ---
    def promenade(self):
        """The sea side of the bay road: kerb, lawn with palms, cycle path, paving with beds, sea wall with a rail; the town's
        side: pavement with tree pits. Offsets are metres beyond the wall the road ends at."""
        t = self.t; n0, n1 = 246, 554; up = 0.16; rng = np.random.default_rng(41); K, S = fit.CONC, fit.STONE; mean = lambda k, f=1.0: tuple(np.array(k) * f) + (0.0,)
        w = lambda s: curve(t["profile_r"], s)[0] - 0.05
        slab, cyc, lawn = (0.40, 0.355, 0.285, 0.0), (0.21, 0.092, 0.052, 0.0), (0.115, 0.135, 0.042, 0.0)
        self.strip(n0, n1, 1, 0.0, 0.0, -0.05, up, K, mat="rb_kerb"); self.strip(n0, n1, 1, 0.0, 0.30, up, up, K, mat="rb_kerb")
        self.strip(n0, n1, 1, 0.30, 2.4, up - 0.02, up + 0.05, lawn, mat="rb_lawn"); self.strip(n0, n1, 1, 2.4, 4.5, up + 0.05, up - 0.02, lawn, mat="rb_lawn")
        for a0 in (4.5, 7.55): self.strip(n0, n1, 1, a0, a0 + 0.13, up + 0.012, up + 0.012, K, mat="rb_kerb"); self.strip(n0, n1, 1, a0, a0, up - 0.05, up + 0.012, K, mat="rb_kerb")
        self.strip(n0, n1, 1, 4.63, 7.55, up, up, cyc, mat="rb_cycle")
        for s in np.arange(n0 + 0.5, n1 - 1, 0.75): self.strip(s, s + 0.2, 1, 6.05, 6.14, up + 0.006, up + 0.006, (0.62, 0.61, 0.57, 0), 0.2, "rb_paint")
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
            self.palm(("fan", "fan", "date")[i % 3], p[0], y + 0.3, p[2], rng, s, (0.82, 1.12)); self.keepout.append((p[0], p[2], 3))
            for ds, a, shape, turn in ((1.15, 13.9, "bench", 0), (1.85, 13.9, "bench", 0), (2.3, 11.6, "path_lamp", 0), (1.5, 13.75, "bin", 0), (-0.6, 9.75, "bench", PI)):
                q, _ = self.at(s + ds, 1, a); self.put(shape, q[0], q[1] + up, q[2], self.yaw_road(s) - PI / 2 + PI + turn + PI, node=s + ds)
        for s in np.arange(n0 + 2, n1 - 1, 0.42):                                   # tufts the mower leaves along the kerb and round the palms
            for a in (0.40, 4.38):
                if rng.uniform() < 0.8: p, _ = self.at(s + rng.uniform(-.2, .2), 1, a + rng.normal(0, 0.05)); self.put("grass_edge", p[0], p[1] + up - 0.02, p[2], rng.uniform(0, 6.28), rng.uniform(0.5, 0.95), rng.uniform(0.35, 0.75), tuple(np.full(3, rng.uniform(0.8, 1.05))), s)
        # the town's side: pavement, broken by the streets
        gaps = [s["node"] for s in t["streets"]]; cuts = [n0] + [x for g in gaps for x in (g - 1.1, g + 1.1)] + [n1]
        for a, b in zip(cuts[::2], cuts[1::2]):
            if b <= a: continue
            self.strip(a, b, -1, 0.0, 0.0, -0.05, up, K, mat="rb_kerb"); self.strip(a, b, -1, 0.0, 0.30, up, up, K, mat="rb_kerb"); self.strip(a, b, -1, 0.30, 5.3, up, up, slab, mat="rb_slabs")
            self.strip(a, b, -1, 2.3, 2.62, up + 0.006, up + 0.006, dark, mat="rb_granite"); self.strip(a, b, -1, 5.3, 5.5, up + 0.02, up + 0.02, K, mat="rb_kerb"); self.strip(a, b, -1, 5.5, 5.5, up + 0.02, -0.6, K, mat="rb_kerb")

    def street_furniture(self):
        """Traffic lights and signs at the crossings, bus shelters, flags in front of the big hotels."""
        up = 0.16; at = lambda shape, s, side, a, yaw: (lambda p: self.put(shape, p[0], p[1] + up, p[2], self.yaw_road(s) + yaw, node=s))(self.at(s, side, a)[0])
        for i, s in enumerate(self.t["crossings"]):
            for side, d, yaw in ((1, -0.62, PI), (-1, 0.62, 0.0)): at("signal" if i % 2 == 0 else "crossing_sign", s + d, side, 0.42, yaw)
        for s in (274, 316, 341.5, 394, 431, 466, 512): at("shelter", s, -1, 4.25, -PI / 2)
        for h in self.t["hotels"]:
            if h["type"] in ("grand", "tower", "slab"):
                for k in range(3):
                    for sg in (-1, 1): at(f"flag_{k}", h["node"] + sg * (1.25 + k * 0.42), -1, 6.9, PI / 2)

    def palm(self, kind, x, y, z, rng, node, scale=(0.9, 1.1), n=3):
        k = rng.uniform(*scale); g = rng.uniform(0.92, 1.05); self.put(f"palm_{kind}_{rng.integers(n)}", x, y, z, rng.uniform(0, 2 * PI), k, k * rng.uniform(0.96, 1.05), (g, g * rng.uniform(0.98, 1.02), g * rng.uniform(0.94, 1.0)), node)

    def streets(self):
        for st in self.t["streets"]:
            n = st["node"]; a = np.concatenate([[0.12, 2.0], np.arange(5.0, st["len"] + 1, 6.0)])
            p, o = self.at(np.full(len(a), float(n)), -1, a)
            y = self.ground(p[:, [0, 2]]); y[:3] = p[0, 1] - 0.08
            d = np.array([-o[0][2], 0, o[0][0]]); m = self.m(self.chunk(n))
            base = np.stack([p[:, 0], y, p[:, 2]], 1); side = np.repeat(d[None], len(a), 0); K = fit.CONC
            m.sweep(base, side, [(-3.9, 0.13), (3.9, 0.13)], (0.130, 0.127, 0.123, 0), mat="rb_asphalt"); m.sweep(base[2:], side[2:], [(-0.06, 0.145), (0.06, 0.145)], (0.6, 0.59, 0.55, 0), mat="rb_paint")
            for sg in (-1, 1):
                m.sweep(base, side, [(sg * 3.9, 0.1), (sg * 3.9, 0.27), (sg * 4.2, 0.27)], K, mat="rb_kerb"); m.sweep(base, side, [(sg * 4.2, 0.27), (sg * 6.6, 0.27)], (0.40, 0.355, 0.285, 0.0), mat="rb_slabs"); m.sweep(base, side, [(sg * 6.6, 0.27), (sg * 6.6, -0.5)], K, mat="rb_concrete")
            for s0, s1, col, mat, y1 in ((n - 0.66, n + 0.66, (0.130, 0.127, 0.123, 0), "rb_asphalt", 0.05), (n - 1.1, n - 0.66, (0.40, 0.355, 0.285, 0.0), "rb_slabs", 0.19), (n + 0.66, n + 1.1, (0.40, 0.355, 0.285, 0.0), "rb_slabs", 0.19)):
                self.strip(s0, s1, -1, 0.0, 0.0, -0.05, y1 - 0.02, col, 0.22, mat); self.strip(s0, s1, -1, 0.0, 0.9, y1 - 0.02, y1, col, 0.22, mat)                 # closes the wedge between the bend of the road and the straight street
            rng = np.random.default_rng(n)
            for k in range(3, len(a) - 1, 2):                          # street trees climbing the hill
                for sg in (-1, 1):
                    q = base[k] + d * sg * 5.5
                    if a[k] > 100: self.put("cypress", q[0], q[1] + 0.2, q[2], k, 0.6, 0.62, node=n)
                    else: kk = rng.uniform(0.8, 1.0); self.put("ficus", q[0], q[1] + 0.2, q[2], rng.uniform(0, 6), kk, kk, node=n)
            if st.get("end") == "church":
                q, _ = self.at(n, -1, st["len"] + 26); yy = self.ground(q[[0, 2]])[0]
                m.merge(self.sh.church(), (q[0], yy + 1.0, q[2]), math.atan2(-o[0][0], -o[0][2])); self.keepout.append((q[0], q[2], 30))

    def hotels(self):
        """The front row, each with its forecourt; gardens between them, a row of trees behind."""
        up = 0.16; rng = np.random.default_rng(23); streets = [s["node"] for s in self.t["streets"]]; spans = []
        for i, h in enumerate(self.t["hotels"]):
            n = h["node"]; b = kit.Hotel(self.sh, h, i); half = h["w"] / 12.0; spans.append((n - half - 0.25, n + half + 0.25))
            p, yaw = self.place(b.m, n, -1, h["set"] + h["d"] / 2, dy=up, r=max(h["w"], h["d"]) * 0.62 + 2)
            if h.get("name"):
                tm = Mesh("rb_metal"); tower = h["type"] == "tower"; size = 2.2 if h["type"] != "grand" else 1.5
                y, z = {"tower": (b.top + 1.9, h["d"] * 0.38), "grand": (5.05, h["d"] / 2 + 0.55)}.get(h["type"], (b.top + 1.15, h["d"] * 0.40)); self.sh.text(tm, self.text, h["name"], size, (0, y, z), (0.70, 0.67, 0.60, 0) if not tower else (0.10, 0.16, 0.24, 0), depth=0.18)
                self.m(self.chunk(n)).merge(tm, p + (0, up, 0), yaw)
            self.forecourt(h, n, half, i, rng)
        # gardens in the gaps: hedge along the pavement, trees, bushes, lawn (the land itself)
        taken = sorted(spans + [(g - 1.35, g + 1.35) for g in streets]); a = 247.0
        for s0, s1 in taken + [(553, 554)]:
            if s0 - a > 0.8: self.garden(a, s0, rng)
            a = max(a, s1)
        for s in np.arange(247, 553, 1.5):
            if min(abs(s - g) for g in streets) < 1.7: continue
            p, o = self.at(s + rng.uniform(-0.4, 0.4), -1, rng.uniform(44, 57))
            if any((p[0] - x) ** 2 + (p[2] - z) ** 2 < (r * 0.86 + 2) ** 2 for x, z, r in self.keepout): continue
            k = rng.uniform(1.0, 1.6); self.put(["broadleaf", "ficus", "broadleaf", "pine_umbrella"][rng.integers(4)], p[0], self.ground(p[[0, 2]])[0] - 0.1, p[2], rng.uniform(0, 6), k, k, node=s); self.keepout.append((p[0], p[2], 2.5))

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
            p, _ = self.at(s, -1, a); self.palm("date" if h["set"] >= 12 else "royal", p[0], p[1] + up + 0.3, p[2], rng, s, (0.85, 1.0))
        room = h["set"] - 9.3
        if room > 1.5:                                                               # the terrace on one side, more green on the other
            tables = np.arange(n + k * (drive + 1.35), n + k * (half - 0.35), k * 0.52)
            for j, s in enumerate(tables):
                for r in range(max(int(room / 3.0), 1)): put("table_shade" if (j + r) % 2 == 0 else "table", s + rng.uniform(-.05, .05), 9.6 + r * 2.9 + rng.uniform(-.2, .2), rng.uniform(0, 6))
            for j, s in enumerate(np.arange(n - k * (drive + 1.5), n - k * (half - 0.2), -k * 0.75)):
                put(f"bed_{j % 6}", s, 8.2, 0, 1.15, up)
                if j % 2 == 0 and h["set"] > 13: p, _ = self.at(s, -1, 10.6); self.palm("royal", p[0], p[1] + up, p[2], rng, s, (0.7, 0.9))
        for s in (n - 0.6, n + 0.6): put("bollard", s - 0.25, 5.9); put("bollard", s + 0.25, 5.9)

    def garden(self, s0, s1, rng):
        """Green between two houses."""
        self.hedge_run(s0 + 0.12, s1 - 0.12, -1, 6.1, 1.05, 0.95)
        for _ in range(int((s1 - s0) * 6.0 * 0.55)):
            s, a = rng.uniform(s0 + 0.25, s1 - 0.25), rng.uniform(8.0, 40); p, _ = self.at(s, -1, a); y = self.ground(p[[0, 2]])[0]; r = rng.uniform()
            if any((p[0] - x) ** 2 + (p[2] - z) ** 2 < q * q * 0.75 for x, z, q in self.keepout): continue
            if r < 0.30: self.palm(("date", "royal", "royal", "fan")[rng.integers(4)], p[0], y, p[2], rng, s, (0.75, 1.0)); self.keepout.append((p[0], p[2], 2.6))
            elif r < 0.55: k = rng.uniform(0.9, 1.4); self.put("broadleaf" if r < 0.45 else "olive", p[0], y - 0.05, p[2], rng.uniform(0, 6), k, k, node=s); self.keepout.append((p[0], p[2], 3.0))
            else: k = rng.uniform(1.0, 1.7); self.put(f"bed_{rng.integers(6)}", p[0], y - 0.05, p[2], rng.uniform(0, 6), k, k, node=s)

    def town(self):
        t = self.t["town"]; rng = np.random.default_rng(3)
        streets = np.array([s["node"] for s in self.t["streets"]], float); lens = np.array([s["len"] for s in self.t["streets"]], float)
        tints = [srgb(self.t["palette"][k]) / srgb(self.t["palette"]["white"]) for k in ("white", "white", "white", "cream", "cream", "cream", "butter", "rose", "sand")]
        a = float(t["from"])
        while a < t["to"]:
            s = t["nodes"][0] + rng.uniform(0, 2)
            while s < t["nodes"][1]:
                kind = int(rng.choice(4, p=[0.34, 0.26, 0.24, 0.16])); w = [10, 8, 12, 15][kind]
                p, o = self.at(s, -1, a + rng.uniform(-3, 3))
                ds = np.abs(s - streets) * 6.0 * (1 + a / 700.0)
                free = not np.any((ds < 8.5 + w / 2) & (lens + 12 > a)) and all((p[0] - x) ** 2 + (p[2] - z) ** 2 > (r + w / 2) ** 2 for x, z, r in self.keepout)
                dens = 0.95 - 0.55 * sstep(180, 400, a) - 0.25 * (noise(s / 14.0, a / 60.0, 77) < -0.3)
                if free and rng.uniform() < dens:
                    y = self.ground(p[[0, 2]])[0]; k = rng.uniform(0.9, 1.12); f = rng.choice([0.85, 1.0, 1.0, 1.25])
                    self.put(f"house_{kind}", p[0], y + 0.2, p[2], math.atan2(-o[0], -o[2]) + rng.normal(0, 0.05) + (PI / 2 if rng.uniform() < 0.12 else 0), k, k * f, tints[rng.integers(len(tints))], s)
                    self.keepout.append((p[0], p[2], w * 0.62))
                s += (w + rng.choice([1.0, 2.0, 5.0, 9.0], p=[0.4, 0.3, 0.2, 0.1])) / (6.0 * (1 + 0.0 * a))
            a += rng.uniform(21, 27) + a * 0.02
        for n, av in self.t["villas"]:
            p, o = self.at(n, -1, av); y = self.ground(p[[0, 2]])[0]
            self.put("villa", p[0], y + 1.2, p[2], math.atan2(-o[0], -o[2]), node=n); self.keepout.append((p[0], p[2], 17))

    def beach(self):
        """Clubs with loungers in rows under umbrellas, board walks to the water, lifeguards, a row of huts here and there."""
        rng = np.random.default_rng(5); shore = lambda s: curve(self.t["coast"], s); pier = self.t["landmarks"]["pier"]["node"]
        for i, s0 in enumerate(np.arange(252, 508, 10.5)):
            if abs(s0 + 4 - pier) < 9 or 466 < s0 + 4 < 500: continue
            for r in range(6 if i % 3 else 4):
                for s in np.arange(s0, s0 + 7.6, 0.66):
                    if rng.uniform() < 0.10: continue
                    lat = float(shore(s)) - 17 - r * 4.6
                    if lat < 42: continue
                    q = self.c.place(s, lat); y = self.ground(q[[0, 2]])[0]; g = rng.uniform(0.92, 1.04)
                    self.put(f"beach_set_{i % 3}", q[0] + rng.uniform(-.25, .25), y - 0.03, q[2] + rng.uniform(-.25, .25), self.yaw_road(s) - PI / 2 + rng.uniform(-.09, .09), 1, 1, (g, g, g), s)
            n = s0 - 1.4; a0, a1 = 33.5, float(shore(n)) - 9; q0 = self.c.place(n, a0); d = self.c.place(n, a1) - q0; L = float(np.linalg.norm(d[[0, 2]])); d = d / L; m = self.m(self.chunk(n)); u = np.array([d[2], 0, -d[0]])
            for t in np.arange(0, L, 1.2):                                    # the boards follow the sand
                e = [q0 + d * t, q0 + d * (t + 1.17)]; v = []
                for q in e:
                    for sg in (-0.9, 0.9): z = q + u * sg; v.append((z[0], self.ground(z[[0, 2]])[0] + 0.07, z[2]))
                m.add(v, [(0, 1, 3), (0, 3, 2)], (0.40, 0.31, 0.21, 0.0), uv=[(0, t), (1.8, t), (0, t + 1.17), (1.8, t + 1.17)], mat="rb_wood")
        for i, s0 in enumerate(np.arange(249, 508, 8.2)):                      # palms on the upper beach, courts between the clubs
            if abs(s0 - pier) < 6: continue
            for _ in range(int(rng.integers(2, 5))):
                s, a = s0 + rng.uniform(-1.6, 1.6), rng.uniform(5.0, 15.0); q = self.c.place(s, float(self.edge(s, 1)) + float(curve(self.t["profile_r"], s)[0]) + a); self.palm("royal", q[0], self.ground(q[[0, 2]])[0] - 0.1, q[2], rng, s, (0.62, 0.95))
            if i % 3 == 1: s = s0 + 4.0; q = self.c.place(s, float(self.edge(s, 1)) + float(curve(self.t["profile_r"], s)[0]) + 11.0); self.put("volleyball", q[0], self.ground(q[[0, 2]])[0], q[2], self.yaw_road(s) + 0.06, node=s)
        for s in np.arange(262, 505, 31):
            if abs(s - pier) < 5: continue
            q = self.c.place(s, float(shore(s)) - 9); y = self.ground(q[[0, 2]])[0]
            self.put("guard_tower", q[0], y, q[2], self.yaw_road(s) - PI / 2 + PI, node=s)
        cols = ["coral", "butter", "turquoise", "sky", "rose"]
        for s0 in (268, 292, 372, 420, 444):
            for k in range(9):
                s = s0 + k * 0.52; q = self.c.place(s, float(self.edge(s, 1)) + 24.0); y = self.ground(q[[0, 2]])[0]
                self.put("hut_" + cols[k % 5], q[0], y, q[2], self.yaw_road(s) - PI / 2, node=s)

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
            m.add([(x, y, z0) for x, y in outer] + [(x, y, z1) for x, y in outer], tr, c("grass_fresh", 0.9))
            self.m(self.chunk(n)).merge(m, p, h)
        # the lighthouse on its spur, the hero of the start
        q = L["lighthouse"]; p = C.place(q["node"], q["lat"]); y = self.ground(p[[0, 2]])[0]
        self.m(self.chunk(q["node"])).merge(self.sh.lighthouse(), (p[0], y + 0.6, p[2]), self.yaw_road(q["node"]) + PI + 0.5); self.keepout.append((p[0], p[2], 34))
        self.gate(L["start_gate"]["node"], "START", "turquoise", 7.4)
        self.gate(L["checkpoint"]["node"] + 0.55, "CHECKPOINT", "signal", 8.6, big=True)
        self.town_gate(L["town_gate"])
        self.pier(L["pier"])
        q = L["tower"]; p = C.place(q["node"], q["lat"]); y = float(C.place(q["node"], 20)[1])
        self.m(self.chunk(q["node"])).merge(self.sh.tower(q["floors"]), (p[0], y - 1.0, p[2]), self.yaw_road(q["node"])); self.keepout.append((p[0], p[2], 40))
        for k in range(18):
            a = k / 18 * 2 * PI; x, z = p[0] + 31 * math.sin(a), p[2] + 29 * math.cos(a)
            self.put("palm_b", x, y + 3.9, z, a * 3, 0.85, 0.85, node=q["node"])
        self.marina(L["marina"])
        q = L["chapel"]; p = C.place(q["node"], q["lat"]); y = self.ground(p[[0, 2]])[0]
        self.m(self.chunk(q["node"])).merge(self.sh.chapel(), (p[0], y + 0.8, p[2]), self.yaw_road(q["node"]) + PI + 0.55); self.keepout.append((p[0], p[2], 19))
        q = L["beach_bar"]; p = C.place(q["node"], q["lat"]); y = self.ground(p[[0, 2]])[0]
        self.m(self.chunk(q["node"])).merge(self.sh.beach_bar(), (p[0], max(y, self.land.sea + 1.4) + 0.4, p[2]), self.yaw_road(q["node"]) - PI / 2)
        self.arch(L["arch"]["node"]); self.gallery(*L["gallery"]["nodes"])
        x, z = L["observatory"]["at"]; y = self.ground([[x, z]])[0]
        e = C.pos[C.i(1900)]; self.m(self.chunk(1935)).merge(self.sh.observatory(), (x, y + 2.5, z), math.atan2(e[0] - x, e[2] - z)); self.keepout.append((x, z, 30))
        for i, (x, z) in enumerate(L["turbines"]):
            self.put(f"turbine_{i % 3}", x, self.ground([[x, z]])[0], z, PI + 0.55 + 0.05 * i)
        for i, (n, lat, h, r) in enumerate(self.t["stacks"]):
            p = C.place(n, lat); red = 1140 <= n < 1620
            self.m(self.chunk(n)).merge(self.sh.stack(h, r, i, ("rock_red", "rock_ochre") if red else ("rock_ochre", "rock_pale")), (p[0], self.land.sea, p[2]), i * 1.3)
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
        self.m(self.chunk(node)).merge(m, p, h)

    def town_gate(self, q):
        """The town's welcome: a white double arch over the road with the name in its curve."""
        c = self.sh.c; n = q["node"]; p, _, h = self.c.at(n); el, er = float(self.edge(n, -1)) + 1.6, float(self.edge(n, 1)) + 1.6
        m = Mesh(); w = c("white"); cx, hw = (el - er) / 2, (el + er) / 2
        an = np.linspace(0, PI, 25)
        for z, k in ((-1.7, 1.0), (1.7, 1.0)):
            m.tube([(cx + hw * math.cos(a) * k, 15.5 * math.sin(a) ** 0.8 - 1.0, z * (1 - 0.8 * math.sin(a))) for a in an], [0.62 - 0.25 * math.sin(a) for a in an], w, 8, True, False)
        for a in an[4:-4:2]:
            y = 15.5 * math.sin(a) ** 0.8 - 1.0
            if y > 9.4: m.bar((cx + hw * math.cos(a), y, 0), (cx + hw * math.cos(a), 9.4, 0), 0.05, c("steel"))
        m.box(cx, 7.6, 0, hw * 1.36, 1.9, 0.4, c("turquoise"), open_bottom=False)
        for s in (0, PI): self.sh.text(m, self.text, q["text"], 1.45, (cx, 8.05, 0.24 if s == 0 else -0.24), w, yaw=s, depth=0.1)
        for x in (cx + hw, cx - hw): m.box(x, -1, 0, 2.6, 1.9, 5.4, c("rock_pale")); m.box(x, 0.9, 0, 2.2, 0.5, 5.0, c("coral"))
        self.m(self.chunk(n)).merge(m, p, h)

    def pier(self, q):
        c = self.sh.c; n = q["node"]; C = self.c; p0 = C.place(n, q["from"]); p1 = C.place(n, q["to"])
        y = float(C.place(n, 20)[1]) + 0.2; m = self.m(self.chunk(n)); d = p1 - p0; d[1] = 0; L = float(np.linalg.norm(d)); d /= L
        yaw = math.atan2(d[0], d[2]); t = Mesh(); wood = c("timber", 1.25); w = c("white"); under = self.land.sea - 9 - y
        head = L - 92
        t.box(0, -0.7, head / 2 - 3, 13, 0.7, head + 6, wood, open_bottom=False); t.box(0, -0.7, head + 46, 66, 0.7, 92, wood, open_bottom=False)
        for z in np.arange(0, head, 9.0): t.box(0, 0.005, z, 13, 0.02, 0.6, c("timber", 0.95))
        for z in np.arange(6, L, 11.0):
            for x in ((-5.4, 5.4) if z < head else (-30, -15, 0, 15, 30)): t.bar((x, under, z), (x, -0.6, z), 0.38, c("timber", 0.7), 6)
        rail = [((-6.4, 0), (-6.4, head)), ((6.4, 0), (6.4, head)), ((-6.4, head), (-32.8, head)), ((6.4, head), (32.8, head)), ((-32.8, head), (-32.8, L)), ((32.8, head), (32.8, L)), ((-32.8, L), (32.8, L))]
        for a, b in rail:
            a, b = np.array([a[0], 1.05, a[1]]), np.array([b[0], 1.05, b[1]]); t.bar(a, b, 0.09, w); k = max(int(np.linalg.norm(b - a) / 3.0), 1)
            for i in range(k + 1): e = a + (b - a) * i / k; t.box(e[0], 0, e[2], 0.14, 1.05, 0.14, w)
        for i, z in enumerate(np.arange(14, head - 6, 24.0)):
            for s in (-1, 1): t.box(s * 4.3, 0, z, 3.0, 2.7, 6.5, w); t.box(s * 4.3, 2.7, z, 4.2, 0.5, 7.4, c(["timber_grey", "navy", "timber_grey", "rose"][(i + (s > 0)) % 4]), top=0.7)
        wheel = self.sh.ferris(); t.merge(wheel, (0, 0, head + 55), PI / 2)
        t.merge(self.sh.pavilion(10.5), (0, 0, head + 14)); t.merge(self.sh.pavilion(6.0), (-22, 0, head + 20)); t.merge(self.sh.pavilion(6.0), (22, 0, head + 20))
        for k in range(7): t.box(-24 + 8 * k, 0, L - 7, 5, 3.0, 5, w); t.box(-24 + 8 * k, 3.0, L - 7, 6, 0.9, 6, c(["navy", "timber_grey", "timber_grey"][k % 3]), top=0.4)
        m.merge(t, (p0[0], y, p0[2]), yaw)
        self.keepout.append((p0[0], p0[2], 10))

    def marina(self, q):
        c = self.sh.c; n0, n1 = q["nodes"]; sea = self.land.sea; rng = np.random.default_rng(8)
        for n in np.arange(n0, n1 + 1, 8.0):
            a = float(curve(self.t["coast"], n)); p0, p1 = self.c.place(n, a - 6), self.c.place(n, a + 66)
            d = p1 - p0; d[1] = 0; L = float(np.linalg.norm(d)); yaw = math.atan2(d[0], d[2]); t = Mesh(); t.box(0, 0.35, L / 2, 2.6, 0.45, L, c("timber", 1.3), open_bottom=False)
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
        v = np.stack(rows, 1).reshape(-1, 3); rng = np.random.default_rng(4); a, b = self.sh.c("rock_red"), self.sh.c("rock_ochre")
        for i in range(nt - 1):
            for j in range(k):
                q = [i * k + j, i * k + (j + 1) % k, (i + 1) * k + (j + 1) % k, (i + 1) * k + j]
                y = v[q, 1].mean(); w = 0.5 + 0.5 * math.sin(y * 0.55 + v[q[0], 2] * 0.12); col = a * (1 - w) + b * w
                f = 0.72 if j < nz - 1 else 1.0
                m.add(v[q], [(0, 1, 2), (0, 2, 3)], shade(col, f * rng.uniform(0.9, 1.08)))
        self.m(self.chunk(node)).merge(m, p, h); self.keepout.append((p[0], p[2], 26))

    def gallery(self, n0, n1):
        """A half gallery: the road under a concrete roof, open to the sea between columns."""
        c = self.sh.c; w = c("rock_pale", 1.12); C = self.c
        for key, s in self.pieces(n0, n1, 0.5):
            p, r, _ = C.at(s); el, er = self.edge(s, -1), self.edge(s, 1); r = r.copy(); r[:, 1] = 0; base = C.place(s, np.zeros(len(s))); m = self.m(key)
            L, R = float(el.max()), float(er.max())
            m.sweep(base, r, [(-L - 0.55, -0.6), (-L - 0.55, 7.0), (R + 1.7, 7.0), (R + 1.7, 8.1), (R + 0.6, 8.3), (-L - 7.0, 10.6)], [shade(w, 0.8), shade(w, 0.75), w, w, c("scrub", 1.2)])
        for s in np.arange(n0, n1 + 0.1, 1.25):
            q, _ = self.at(s, 1, 0.95); m = self.m(self.chunk(min(s, n1 - 0.1))); yaw = self.yaw_road(s)
            m.box(q[0], q[1] - 3, q[2], 0.75, 10.2, 1.05, w, yaw=yaw)
        self.run(n0, n1, 1, 0.55, [(-0.2, -0.4), (-0.2, 0.75), (0.25, 0.75), (0.25, -0.6)], w)
        for s in (n0, n1):                                                # portal frames
            p, _, h = C.at(s); el, er = float(self.edge(s, -1)), float(self.edge(s, 1)); m = Mesh(); cx, W = (el - er) / 2, el + er
            m.box(cx + 1.5, 7.0, 0, W + 9.0, 3.2, 1.6, shade(w, 1.05), open_bottom=False); m.box(-er - 1.6, -4, 0, 2.0, 11, 1.6, shade(w, 1.05)); m.box(el + 2.0, -1, 0, 2.6, 9, 1.6, shade(w, 1.05))
            self.m(self.chunk(min(s, n1 - 0.1))).merge(m, C.place(s, 0.0), h)

    def bridge(self, br):
        c = self.sh.c; w = c("white", 0.94); C = self.c; n0, n1 = br["nodes"]
        for key, s in self.pieces(n0, n1, 0.5):                            # underside of the deck
            base = C.place(s, np.zeros(len(s))); _, r, _ = C.at(s); el, er = float(self.edge(s, -1).max()) + 0.42, float(self.edge(s, 1).max()) + 0.42
            self.m(key).sweep(base, r, [(er, -1.7), (er - 3.2, -2.5), (-el + 3.2, -2.5), (-el, -1.7)], shade(w, 0.7))
        a0, a1 = br["arch"]; s = np.linspace(a0, a1, 25); t = np.linspace(-1, 1, 25); m = self.m(self.chunk((n0 + n1) / 2))
        el, er = float(self.edge(a0, -1)), float(self.edge(a0, 1))
        for lat in (-el * 0.62, er * 0.62):
            top = C.place(s, np.full(25, lat)); foot = self.ground(top[[0, -1]][:, [0, 2]]).min(); drop = np.interp(t, [-1, 1], [top[0, 1] - foot, top[-1, 1] - foot]) + 1.5
            y = top[:, 1] - 3.4 - (drop - 3.4) * np.abs(t) ** 2.1
            arc = np.stack([top[:, 0], y, top[:, 2]], 1); _, r, _ = C.at(s)
            m.sweep(arc, r, [(-1.1, 0), (-1.1, 1.7), (1.1, 1.7), (1.1, 0)], w, closed=True)
            for k in range(0, 25, 2):
                h = top[k, 1] - 2.3 - (y[k] + 1.2)
                if h > 0.6: m.box(top[k, 0], y[k] + 1.2, top[k, 2], 1.3, h, 0.8, shade(w, 0.95), yaw=self.yaw_road(s[k]))
            for n in (n0 + 1.2, a0 - 0.2, a1 + 0.2, n1 - 1.2):
                q = C.place(n, lat); g = self.ground(q[[0, 2]])[0]
                if q[1] - 2 > g: m.box(q[0], g - 2, q[2], 2.4, q[1] - 2.2 - g + 2, 2.0, w, yaw=self.yaw_road(n))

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
                if r["shape"] == "pole": yaw = self.yaw_road(s) + PI / 2 - PI / 2
                if r["shape"].startswith("palm:"): self.palm(r["shape"][5:], p[0], y + (0.1 if 246 <= s <= 554 else -0.1), p[2], rng, s, r["scale"])
                else: self.put(r["shape"], p[0], y + (0.16 if f else -0.1), p[2], yaw, k, k, node=s)
                self.keepout.append((p[0], p[2], 1.6))

    def footprint(self):
        """Per shape the largest radius below 6 m (what must stay out of the corridor), at scale 1."""
        out = {}
        for k, (near, _) in self.lib.items():
            v, f, _, _ = near.arrays()[:4]; e = v[f].reshape(-1, 3); lo = v[f][:, :, 1].min(1)
            r = np.hypot(e[:, 0], e[:, 2]).reshape(-1, 3).max(1)
            out[k] = float(r[lo < 6.6].max()) if (lo < 6.6).any() else 0.0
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
            rng = np.random.default_rng(100 + ri); side = -1 if r["side"] == "l" else 1
            n0, n1 = r["nodes"]; a0, a1 = r["a"]; N = int(r["per_ha"] * (n1 - n0) * 6.0 * (a1 - a0) / 1e4 * 1.5)
            s = rng.uniform(n0, n1, N); a = rng.uniform(a0, a1, N)
            names = list(r["shapes"]); w = np.array([r["shapes"][k] for k in names], float); pick = rng.choice(len(names), N, p=w / w.sum())
            k = rng.uniform(*r.get("scale", [0.75, 1.25]), N); asp = rng.uniform(0.9, 1.12, N); yaw = rng.uniform(0, 2 * PI, N); tone = rng.uniform(0.86, 1.14, (N, 1)) * (1 + rng.uniform(-0.06, 0.06, (N, 3)))
            low = np.array([foot[names[i]] for i in pick]) * k
            a = np.maximum(a, low + 0.45)
            p, _ = self.at(s, side, a); xz = p[:, [0, 2]]; f = self.land.fields(xz); H = self.land.height(xz, f)
            Hx, Hz = self.land.height(xz + (1.5, 0)), self.land.height(xz + (0, 1.5)); slope = np.hypot(Hx - H, Hz - H) / 1.5
            cl = 0.5 + 0.5 * fbm(xz[:, 0] / 30, xz[:, 1] / 30, 3, 200 + ri)
            ok = (slope < r.get("slope", 0.7)) & (H > self.land.sea + 1.3) & (cl > r["clump"]) & (np.where(side < 0, True, f[3] > 2.5)) & (np.abs(f[1] - a) < 1.0 + a * 0.4) & (f[1] > low + 0.35)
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
        ok = (n3 + 0.45 * n1 > 0.16) & (np.abs(f[1] - a) < a * 0.4) & ~((s > 246) & (s < 556) & (a < 420)) & (f[3] > 40)
        xz, s, a = xz[ok], s[ok], a[ok]; H = self.land.height(xz)
        for i in range(len(xz)):
            if blocked(*xz[i]) or not free(xz[i][0], xz[i][1], 6.0): continue
            near.setdefault((int(xz[i][0] // cell), int(xz[i][1] // cell)), []).append(tuple(xz[i]))
            k = rng.uniform(0.9, 1.5); t = rng.uniform(0.8, 1.1)
            self.put("conifer_far" if s[i] > 1150 and i % 3 else "pine_umbrella_far", xz[i][0], H[i] - 0.3, xz[i][1], i, k, k, (t, t, t), s[i])

    def shore_rocks(self):
        rng = np.random.default_rng(31)
        for (n0, n1, per) in ((570, 960, 0.7), (1142, 1735, 1.5), (30, 110, 1.0)):
            for s in np.arange(n0, n1, 1 / per):
                lat = float(curve(self.t["coast"], s)) + rng.uniform(-3, 9); q = self.c.place(s, lat)
                if abs(self.c.locate(q[[0, 2]][None])[1][0]) < 20 or noise(s / 7.0, 1.5, 9) < -0.35: continue
                k = rng.uniform(1.2, 4.2); self.put("rock_red" if 1140 < s < 1625 else "rock_a", q[0], self.land.sea - 0.5, q[2], rng.uniform(0, 6), k, k * rng.uniform(0.7, 1.3), node=s)

    def signs(self):
        """The game's hittable signs (inside the invisible walls), each replaced by one of ours at its own place."""
        C = self.c; d = C.raw
        for i, n in enumerate(d["prop_node"]):
            h = C.head[C.i(n)]; lat = -d["prop_x"][i] * -math.cos(h) + d["prop_z"][i] * math.sin(h)
            if not (-C.bar_l[C.i(n)] - 0.5 < lat < C.bar_r[C.i(n)] + 0.5): continue
            w = d["prop_width"][i]
            j = np.clip(np.arange(n + 4, n + 22) + C.before, 0, C.total - 1); turn = float(C.head[j[-1]] - C.head[j[0]])
            if w > 8: shape = "banner"
            elif w > 3: shape = "feather_flag"
            elif abs(turn) > 0.42: shape = "chevron_l" if turn > 0 else "chevron_r"
            else: shape = ["marker", "sign_speed", "sign_info"][len(self.hits) % 3]
            self.hits.append({"prop": i, "node": int(n), "shape": shape, "yaw": round(float(wrap(h + PI)), 4)})

    # --- the library ---
    def library(self):
        s = self.sh; L = self.lib
        for kind, hs in (("royal", (9.2, 11.4, 13.2)), ("date", (6.2, 7.4, 8.4)), ("fan", (9.5, 12.5, 15.0))):
            for i, h in enumerate(hs): L[f"palm_{kind}_{i}"] = (flora.palm(kind, h, 10 * i + len(kind)), flora.palm(kind, h, 10 * i + len(kind), True))
        L["palm_a"], L["palm_b"] = L["palm_royal_1"], L["palm_date_1"]
        for name, kind in (("pine_umbrella", "pine"), ("cypress", "cypress"), ("olive", "olive"), ("broadleaf", "broad"), ("ficus", "ficus")): L[name] = (flora.tree(kind, 1), flora.tree(kind, 1, True))
        L["conifer"] = (s.conifer(1), s.conifer(1, True)); L["shrub"] = (flora.bush("olive", 0.95, 1.0, 36, 3, (0.80, 0.84, 0.72), 0.75, 2), flora.bush("olive", 0.95, 1.0, 12, 3, (0.80, 0.84, 0.72), 1.15, 1))
        for i in range(3): L[f"hedge_{i}"] = (flora.hedge(seed=i), None)
        for i in range(6): L[f"bed_{i}"] = (fit.bed_plants(2.6, 1.0, 50 + i, i % 3 != 2), None)
        L["grass_edge"] = (flora.tuft(1), None); L["planter"] = (fit.planter(), None)
        L["lamp"], L["path_lamp"], L["bench"], L["bin"], L["bollard"], L["guard_tower"] = [(f(), None) for f in (fit.lamp, fit.path_lamp, fit.bench, fit.bin_, fit.bollard, fit.guard_tower)]
        for i, q in enumerate(((fit.CREAM, fit.CREAM), (fit.NAVY, fit.CREAM), (fit.SANDY, (0.72, 0.70, 0.64, 0.0)))): L[f"beach_set_{i}"] = (fit.beach_set(*q), None)
        L["table"], L["table_shade"] = (fit.table_set(), None), (fit.table_set(fit.CREAM), None)
        L["shelter"], L["signal"], L["crossing_sign"], L["volleyball"] = [(f(), None) for f in (fit.shelter, fit.signal, fit.crossing_sign, fit.volleyball)]
        for i, q in enumerate(((0.60, 0.58, 0.53, 0.0), fit.NAVY, (0.42, 0.10, 0.07, 0.0))): L[f"flag_{i}"] = (fit.flagpole(q), None)
        L["pine_tall"] = (self.tall_pine(), self.tall_pine(True))
        for name in ("agave", "tuft", "fern", "pole", "post", "villa"): L[name] = (getattr(s, name)(), None)
        L["rock_a"] = (s.rock(3), None); L["rock_red"] = (s.rock(5, "rock_red"), None)
        for k in range(4): L[f"house_{k}"] = (kit.house(s, k), kit.house(s, k, True))
        for k in ("coral", "butter", "turquoise", "sky", "rose"): L["hut_" + k] = (fit.beach_hut(s.c(k, 0.75)), None)
        for k in range(3): L[f"turbine_{k}"] = (s.turbine(0.4 + 0.7 * k), None)
        L["boat_sail"] = (s.boat(True), None); L["boat_motor"] = (s.boat(False, "sky"), None); L["sail_out"] = (s.sail_out(), None)
        L["conifer_far"] = (s.conifer(1, True), None); L["pine_umbrella_far"] = (flora.far_wood(4), None)
        L["chevron_l"] = (s.sign("chevron", False), None); L["chevron_r"] = (s.sign("chevron", True), None)
        L["sign_speed"] = (s.sign("speed"), None); L["sign_info"] = (s.sign("info"), None); L["marker"] = (s.sign("marker"), None)
        L["feather_flag"] = (s.feather_flag(), None)
        b = Mesh(); b.box(0, 6.1, 0, 10.4, 1.7, 0.12, s.c("white"), open_bottom=False)
        for k in range(8): b.box(-4.55 + 1.3 * k, 6.1 + 0.85 * (k % 2), 0.07, 0.65, 0.85, 0.01, s.c("dark")); b.box(-4.55 + 1.3 * k - 0.65, 6.1 + 0.85 * ((k + 1) % 2), 0.07, 0.65, 0.85, 0.01, s.c("dark"))
        L["banner"] = (b, None)

    def tall_pine(self, far=False):
        """A forest pine with a bare trunk and a crown high enough to reach over the road."""
        m = Mesh(); c = self.sh.c; rng = np.random.default_rng(2)
        m.tube([(0, 0, 0), (0.15, 5, 0.1), (0, 11, 0)], [0.42, 0.32, 0.2], c("trunk"), 4 if far else 7, True, False)
        if far:
            m.blob((0, 13.2, 0), (3.9, 3.6, 3.9), c("leaf_pine"), 1, 0.25, 7); return m
        for i in range(10):
            q = (i + 0.5) / 10; az = i * 2.4; r = 3.4 * math.sin(PI * (0.2 + 0.7 * q)); y = 9.6 + 6.6 * q
            m.blob((r * math.sin(az), y, r * math.cos(az)), (rng.uniform(1.7, 2.2), rng.uniform(1.0, 1.35), rng.uniform(1.7, 2.2)), c("leaf_pine", rng.uniform(0.85, 1.12) * (0.75 + 0.4 * q)), 1, 0.3, 40 + i, under=0.4)
        for az in (0.5, 2.6, 4.5): m.tube([(0, 8, 0), (2.4 * math.sin(az), 10.6, 2.4 * math.cos(az))], [0.14, 0.06], c("trunk"), 4, True, False)
        return m

    def build(self):
        self.library()
        for f in (self.edges, self.promenade, self.street_furniture, self.streets, self.hotels, self.landmarks, self.town, self.beach, self.rows, self.shore_rocks, self.signs, self.scatter):
            f()
            print("  %-12s solid triangles %d, instances %d" % (f.__name__, sum(len(m.arrays()[1]) for m in self.solid.values()), sum(len(v) for v in self.inst.values())), flush=True)
