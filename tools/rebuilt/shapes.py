"""The shape library of the Rebuilt blockout: plants, rocks, street furniture, signs, houses (instanced; a near and a far
version where it pays) and the generators of the one-off buildings. All shapes are ours, made here from primitives.
Every shape stands on y = 0, its front is +z. Colours come from the design table's palette."""
import math

import numpy as np

from meshlib import Mesh, rgb, rot_axis, rot_y, shade

PI = math.pi


class Shapes:
    def __init__(self, palette):
        self.p = palette

    def c(self, name, k=1.0, gloss=0.0):
        q = rgb(self.p.get(name, name), gloss).copy(); q[:3] = np.clip(q[:3] * k, 0, 1)
        return q

    # ------------------------------------------------------------------ plants
    def palm(self, h, fronds, length, lean, seed, crown="leaf_palm", segs=4, sides=6):
        m = Mesh(); rng = np.random.default_rng(seed); c = self.c
        t = np.linspace(0, 1, 6)
        path = np.stack([lean * t ** 2, h * t, 0.25 * lean * np.sin(t * 3)], 1)
        m.tube(path, 0.30 - 0.13 * t + 0.13 * (t < 0.05), [c("trunk_palm", 0.8 + 0.35 * (i % 2)) for i in range(6)], sides, True, False)
        top = path[-1]
        m.blob(top + (0, 0.05, 0), (0.42, 0.5, 0.42), c("leaf_gold", 0.8), 0, 0.1, seed)
        for i in range(fronds):
            ring = i % 3
            az = i * 2.399 + rng.uniform(-0.2, 0.2)
            up = [1.05, 0.55, 0.05][ring] + rng.uniform(-0.12, 0.12)          # start angle above the horizontal
            L = length * [0.86, 1.0, 0.9][ring] * rng.uniform(0.9, 1.08)
            d = np.array([math.sin(az), 0, math.cos(az)]); sd = np.array([d[2], 0, -d[0]])
            p = top + (0, 0.25, 0); ang = up; pts = [p]
            for _ in range(segs):
                p = p + (d * math.cos(ang) + np.array([0, math.sin(ang), 0])) * (L / segs)
                ang -= [0.52, 0.55, 0.5][ring] * 4 / segs
                pts.append(p)
            wd = np.array([0.14, 0.46, 0.50, 0.32, 0.03]) if segs == 4 else np.array([0.2, 0.62, 0.04])
            v, f, col = [], [], []
            for k, (q, w) in enumerate(zip(pts, wd * length / 3.4)):
                droop = w * 0.55                                               # the leaf is folded: a roof along its rib
                v += [q - sd * w - (0, droop, 0), q, q + sd * w - (0, droop, 0)]
                b = 0.62 + 0.5 * k / segs
                cc = c(crown if ring < 2 else "leaf_olive", b * [1.12, 0.98, 0.82][ring])
                col += [shade(cc, 0.78), cc, shade(cc, 0.92)]
                if k:
                    a = (k - 1) * 3
                    f += [(a, a + 1, a + 4), (a, a + 4, a + 3), (a + 1, a + 2, a + 5), (a + 1, a + 5, a + 4)]
            m.add(v, f, np.array(col), True)
        return m

    def pine_umbrella(self, seed=0, far=False):
        m = Mesh(); c = self.c
        pts = [(0, 0, 0), (0.25, 2.6, 0.1), (0.1, 5.2, 0.35), (0.35, 7.4, 0.2)]
        m.tube(pts, [0.42, 0.3, 0.25, 0.18], c("trunk"), 4 if far else 7, True, False)
        rng = np.random.default_rng(seed + 5)
        if far:
            m.blob((0.3, 8.3, 0.2), (4.3, 1.5, 4.1), c("leaf_pine"), 1, 0.2, seed)
            return m
        for az in (0.4, 2.3, 4.2, 5.4):
            e = (0.3 + 2.4 * math.sin(az), 7.6, 0.2 + 2.4 * math.cos(az))
            m.tube([(0.12, 5.0, 0.33), e], [0.14, 0.07], c("trunk"), 4, True, False)
        for i in range(8):
            az = i * 2.4; r = 2.7 * math.sqrt((i + 0.4) / 8)
            m.blob((0.3 + r * math.sin(az), 8.35 - 0.12 * r + rng.uniform(-0.15, 0.25), 0.2 + r * math.cos(az)),
                   (1.75, rng.uniform(0.75, 1.0), 1.75), c("leaf_pine", rng.uniform(0.88, 1.18)), 1, 0.3, seed + i, under=0.4)
        return m

    def cypress(self, seed=0, far=False):
        m = Mesh(); c = self.c
        m.bar((0, 0, 0), (0, 1.2, 0), 0.16, c("trunk"))
        prof = [(0.45, 0.6), (0.95, 2.0), (1.0, 4.2), (0.82, 6.6), (0.45, 8.6), (0.03, 9.9)]
        m.revolve(prof, [c("leaf_deep", k) for k in (0.6, 0.85, 1.0, 1.12, 1.2)], 5 if far else 8, True)
        if not far: m.displace(0.22, 1.1, seed)
        return m

    def conifer(self, seed=0, far=False):
        """A tall fir: tiers of drooping skirts, bare trunk below."""
        m = Mesh(); c = self.c; rng = np.random.default_rng(seed)
        h = 15.0
        m.tube([(0, 0, 0), (0, h * 0.7, 0)], [0.32, 0.12], c("trunk", 0.8), 4 if far else 6, True, False)
        n = 3 if far else 7
        for i in range(n):
            t = i / n
            y0 = h * (0.24 + 0.72 * t); r = 3.1 * (1 - t) ** 0.8 + 0.35; hh = h * (0.30 if far else 0.19)
            k = 5 if far else 9
            an = np.arange(k) / k * 2 * PI + rng.uniform(0, 1)
            rr = r * (1 + 0.24 * np.where(np.arange(k) % 2, 1, -1) + rng.uniform(-0.08, 0.08, k))
            v = [(rr[j] * math.sin(an[j]), y0 - 0.28 * r + (0.25 if j % 2 else -0.1), rr[j] * math.cos(an[j])) for j in range(k)] + [(0, y0 + hh, 0), (0, y0 - 0.05 * r, 0)]
            base = c("leaf_deep" if seed % 2 else "leaf_pine", 0.8 + 0.35 * t + rng.uniform(-0.06, 0.06))
            col = np.array([shade(base, 0.95 + 0.25 * (j % 2)) for j in range(k)] + [shade(base, 1.1), shade(base, 0.32)])
            m.add(v, [(j, (j + 1) % k, k) for j in range(k)] + [((j + 1) % k, j, k + 1) for j in range(k)], col, not far)
        return m

    def broadleaf(self, seed=0, far=False, crown="leaf_fresh"):
        m = Mesh(); c = self.c; rng = np.random.default_rng(seed + 3)
        m.tube([(0, 0, 0), (0.1, 2.5, 0.1), (0, 5.2, 0)], [0.36, 0.26, 0.14], c("trunk", 0.85), 4 if far else 6, True, False)
        if far:
            m.blob((0, 7.4, 0), (3.3, 3.2, 3.3), c(crown, 0.95), 1, 0.25, seed)
            return m
        for i in range(15):
            az = i * 2.4; q = (i + 0.5) / 15
            y = 4.6 + 5.8 * q; r = 2.9 * math.sin(PI * (0.25 + 0.68 * q))
            m.blob((r * math.sin(az), y, r * math.cos(az)), (rng.uniform(1.15, 1.7), rng.uniform(0.8, 1.15), rng.uniform(1.15, 1.7)), c(crown, rng.uniform(0.78, 1.18) * (0.72 + 0.4 * q)), 1, 0.45, seed + i, under=0.36)
        return m

    def olive(self, seed=0, far=False):
        m = Mesh(); c = self.c; rng = np.random.default_rng(seed + 9)
        m.tube([(0, 0, 0), (0.25, 1.0, 0.1), (-0.05, 2.1, 0.1)], [0.3, 0.2, 0.12], c("trunk", 0.95), 4 if far else 5, True, False)
        if far:
            m.blob((0, 3.1, 0), (2.0, 1.4, 1.9), c("leaf_olive", 0.95), 1, 0.25, seed); return m
        for i in range(5):
            az = i * 2.5; r = 1.15 * (i > 0)
            m.blob((r * math.sin(az), 3.0 + rng.uniform(-0.25, 0.5), r * math.cos(az)), rng.uniform(0.95, 1.3), c("leaf_olive", rng.uniform(0.82, 1.12)), 1, 0.3, seed + i, under=0.45)
        return m

    def shrub(self, seed=0, far=False):
        m = Mesh(); c = self.c; rng = np.random.default_rng(seed + 21)
        for i in range(1 if far else 3):
            az = i * 2.4 + seed; r = 0.55 * (i > 0)
            m.blob((r * math.sin(az), 0.42 + 0.12 * i, r * math.cos(az)), (rng.uniform(0.75, 1.05), rng.uniform(0.6, 0.85), rng.uniform(0.75, 1.05)),
                   c("scrub", rng.uniform(0.8, 1.25)), 0 if far else 1, 0.35, seed + i, under=0.4)
        return m

    def agave(self, seed=0):
        m = Mesh(); c = self.c
        for i in range(11):
            az = i * 2.399; el = 0.35 + 0.95 * (i / 11.0)
            d = np.array([math.sin(az) * math.cos(el), math.sin(el), math.cos(az) * math.cos(el)]); s = np.array([math.cos(az), 0, -math.sin(az)])
            L = 1.15 - 0.3 * i / 11
            v = [-s * 0.10 + (0, .05, 0), s * 0.10 + (0, .05, 0), d * L * 0.55 + s * 0.13, d * L * 0.55 - s * 0.13, d * L + (0, 0.08, 0)]
            k = c("#7fa08c", 0.75 + 0.4 * i / 11)
            m.add(v, [(0, 1, 2), (0, 2, 3), (3, 2, 4)], np.array([shade(k, 0.6), shade(k, 0.6), k, k, shade(k, 1.25)]))
        return m

    def tuft(self, seed=0):
        m = Mesh(); c = self.c; rng = np.random.default_rng(seed)
        for i in range(16):
            az = i * 2.399 + rng.uniform(-0.3, 0.3); lean = rng.uniform(0.2, 0.8); L = rng.uniform(0.7, 1.35)
            d = np.array([math.sin(az) * lean, 1.0, math.cos(az) * lean]); d /= np.linalg.norm(d); s = np.array([math.cos(az), 0, -math.sin(az)]) * 0.065
            o = np.array([math.sin(az), 0, math.cos(az)]) * (0.10 + 0.22 * (i % 3) / 2)
            tip = o + d * L + np.array([math.sin(az), -0.35, math.cos(az)]) * L * 0.3 * lean
            k = c("grass_gold" if i % 3 == 0 else "scrub", rng.uniform(0.95, 1.4))
            m.add([o - s, o + s, tip], [(0, 1, 2)], np.array([shade(k, 0.6), shade(k, 0.6), shade(k, 1.2)]))
        return m

    def fern(self, seed=0):
        m = Mesh(); c = self.c
        for i in range(8):
            az = i * 2.399; d = np.array([math.sin(az), 0, math.cos(az)]); s = np.array([d[2], 0, -d[0]])
            v = [(0, 0.05, 0), d * 0.55 + s * 0.17 + (0, 0.55, 0), d * 0.55 - s * 0.17 + (0, 0.55, 0), d * 1.05 + (0, 0.35, 0)]
            k = c("leaf_fresh", 0.7 + 0.06 * i)
            m.add(v, [(0, 1, 2), (2, 1, 3)], np.array([shade(k, 0.5), k, k, shade(k, 1.15)]))
        return m

    def rock(self, seed=0, color="rock_ochre", h=1.0):
        m = Mesh()
        m.blob((0, 0.25 * h, 0), (1.0, 0.75 * h, 0.8), self.c(color), 1, 0.55, seed, smooth=False, under=0.6)
        return m

    def stack(self, h, r, seed, colors=("rock_red", "rock_ochre")):
        """A sea stack: a tapering, bedded pillar with a green cap; stands 12 m into the seabed."""
        m = Mesh(); n = 11; rng = np.random.default_rng(seed); ph = rng.uniform(0, 6, 3)
        ys = np.concatenate([[-12], np.sort(rng.uniform(0.02, 0.93, 11)) * 0.5 + np.linspace(0.02, 0.93, 11) * 0.5, [1.0]]); ys[1:] *= h; an = np.arange(n) / n * 2 * PI
        rows = []
        for i, y in enumerate(ys):
            t = np.clip(y / h, 0, 1)
            k = r * (1.18 - 0.52 * t ** 1.3) * (1 + 0.10 * (i % 2)) * (1 - 0.55 * (i == 12))
            w = 1 + 0.18 * np.sin(2 * an + ph[0] + y * 0.04) + 0.13 * np.sin(3 * an + ph[1]) + rng.uniform(-0.09, 0.09, n)
            rows.append(np.stack([k * w * np.sin(an) + r * 0.25 * math.sin(ph[2]) * t, np.full(n, y) + rng.uniform(-0.6, 0.6, n) * (i < 12), k * w * np.cos(an) * 0.85], 1))
        v = np.concatenate(rows); mix = 0.25 * (np.arange(12) % 2) + rng.uniform(0.15, 0.6, 12)
        for i in range(12):
            a, b = np.arange(n), (np.arange(n) + 1) % n
            tr = np.concatenate([np.stack([a, b, b + n], 1), np.stack([a, b + n, a + n], 1)])
            col = rgb(self.c(colors[0]) * (1 - mix[i]) + self.c(colors[1]) * mix[i]) * (1, 1, 1, 0) if i < 11 else self.c("scrub")
            if ys[i] < 1.0: col = shade(self.c(colors[0]), 0.5)
            m.add(v[i * n:(i + 2) * n], tr, col)
        m.add(np.concatenate([rows[-1], [rows[-1].mean(0) + (0, 0.8, 0)]]), [(k, (k + 1) % n, n) for k in range(n)], self.c("scrub", 1.2))
        return m

    # ------------------------------------------------------------------ street furniture
    def lamp(self):
        m = Mesh(); c = self.c("white", 0.95)
        m.tube([(0, 0, 0), (0, 0.8, 0)], [0.16, 0.11], self.c("navy"), 6, False)
        m.tube([(0, 0.8, 0), (0, 8.2, 0), (0, 8.9, 0.5), (0, 9.1, 1.6)], [0.09, 0.07, 0.06, 0.05], c, 5, True)
        m.box(0, 9.0, 1.7, 0.34, 0.12, 0.9, c)
        m.box(0, 5.2, -0.62, 0.05, 2.3, 0.9, self.c("coral")); m.bar((0, 7.4, 0), (0, 7.4, -1.05), 0.03, c); m.bar((0, 5.25, 0), (0, 5.25, -1.05), 0.03, c)
        return m

    def pole(self):
        m = Mesh(); c = self.c("timber", 0.75)
        m.tube([(0, -1, 0), (0, 9.5, 0)], [0.17, 0.12], c, 6, True)
        for y in (8.9, 8.1): m.box(0, y, 0, 0.12, 0.13, 2.3, c)
        for y in (9.03, 8.23):
            for z in (-1.0, -0.4, 0.4, 1.0): m.box(0, y, z, 0.09, 0.16, 0.09, self.c("steel"))
        return m

    def bench(self):
        m = Mesh(); w = self.c("timber"); s = self.c("dark")
        m.box(0, 0.42, 0, 1.9, 0.07, 0.5, w); m.box(0, 0.62, -0.27, 1.9, 0.32, 0.06, w)
        for x in (-0.75, 0.75): m.box(x, 0, 0, 0.07, 0.42, 0.45, s)
        return m

    def post(self):
        m = Mesh()
        m.box(0, -0.2, 0, 0.13, 1.05, 0.09, self.c("white")); m.box(0, 0.62, 0, 0.135, 0.14, 0.095, self.c("signal")); m.box(0, 0.85, 0, 0.13, 0.05, 0.09, self.c("dark"))
        return m

    def bollard(self):
        m = Mesh(); m.revolve([(0.11, 0), (0.1, 0.72), (0.13, 0.78), (0.05, 0.92), (0.0, 0.93)], self.c("navy"), 7, True); return m

    def parasol(self, col):
        m = Mesh(); a = self.c(col); w = self.c("white")
        m.bar((0, -0.3, 0), (0, 2.3, 0), 0.03, w)
        n = 8; an = np.arange(n) / n * 2 * PI
        v = [(1.45 * math.sin(x), 1.95, 1.45 * math.cos(x)) for x in an] + [(0, 2.45, 0)]
        for k in range(n): m.add([v[k], v[(k + 1) % n], v[n]], [(0, 1, 2)], a if k % 4 else w)
        for x in (-0.8, 0.8):
            m.box(x, 0.25, 0.5, 0.62, 0.08, 1.35, w); m.add([(x - .31, .33, -.17), (x + .31, .33, -.17), (x + .31, .78, -.65), (x - .31, .78, -.65)], [(0, 1, 2), (0, 2, 3)], w)
        return m

    def beach_hut(self, col):
        m = Mesh(); a = self.c(col); w = self.c("white")
        m.box(0, 0, 0, 2.2, 0.35, 2.6, self.c("timber")); m.box(0, 0.35, 0, 2.0, 2.0, 2.2, a)
        self.gable(m, 0, 2.35, 0, 2.3, 0.95, 2.7, w, a)
        m.box(0, 0.35, 1.11, 0.85, 1.75, 0.04, w)
        return m

    def guard_tower(self):
        m = Mesh(); w = self.c("white"); s = self.c("signal"); t = self.c("timber")
        for x in (-1.2, 1.2):
            for z in (-1.1, 1.1): m.bar((x * 1.25, -0.4, z * 1.25), (x, 2.4, z), 0.09, t)
        m.box(0, 2.4, 0.2, 3.2, 0.14, 3.6, t); m.box(0, 2.54, -0.3, 2.3, 1.9, 2.0, w); m.box(0, 3.35, 0.71, 1.8, 0.75, 0.05, self.c("glass", 1, 0.8))
        m.box(0, 4.44, 0, 3.4, 0.16, 3.4, s); m.box(0, 2.9, 1.95, 3.1, 0.07, 0.07, w)
        m.add([(-.6, 2.4, 2.0), (.6, 2.4, 2.0), (.6, -0.2, 5.2), (-.6, -0.2, 5.2)], [(0, 1, 2), (0, 2, 3)], t)
        m.bar((1.4, 4.5, -1.3), (1.4, 7.0, -1.3), 0.04, w); m.add([(1.4, 6.9, -1.3), (1.4, 6.0, -1.3), (1.4, 6.45, -2.7)], [(0, 1, 2)], s)
        return m

    def boat(self, sail=True, col="white"):
        m = Mesh(); w = self.c(col, 1, 0.4)
        st = [(-4.6, 1.25, 0.95), (-2.0, 1.55, 0.95), (1.4, 1.35, 1.05), (3.6, 0.75, 1.2), (5.0, 0.03, 1.4)]      # z, half width, deck height
        for (z0, b0, h0), (z1, b1, h1) in zip(st, st[1:]):
            for sx in (-1, 1):
                m.add([(sx * b0 * 0.45, -0.4, z0), (sx * b1 * 0.45, -0.4, z1), (sx * b1, h1, z1), (sx * b0, h0, z0)], [(0, 1, 2), (0, 2, 3)], w)
            m.add([(-b0, h0, z0), (b0, h0, z0), (b1, h1, z1), (-b1, h1, z1)], [(0, 1, 2), (0, 2, 3)], self.c("timber", 1.2))
        m.box(0, -0.4, -4.6, 2.5, 1.35, 0.05, w); m.box(0, 0.95, -0.5, 1.7, 0.75, 3.4, w, top=0.85); m.box(0, 1.2, -0.5, 1.73, 0.28, 2.6, self.c("glass", 1, 0.8))
        if sail:
            m.bar((0, 0.9, 0.9), (0, 13.0, 0.9), 0.07, self.c("steel")); m.bar((0, 2.2, 0.9), (0, 2.1, -3.6), 0.09, self.c("navy"))
        else:
            m.box(0, 1.7, -1.0, 1.6, 0.9, 1.8, w, top=0.8)
        return m

    def sail_out(self):
        m = self.boat(True)
        m.add([(0, 2.4, 0.8), (0, 12.6, 0.8), (0.5, 2.4, -3.5)], [(0, 1, 2)], self.c("white")); m.add([(0, 1.6, 4.8), (0, 11.0, 1.0), (0.5, 1.9, 1.1)], [(0, 1, 2)], self.c("coral"))
        return m

    # ------------------------------------------------------------------ signs (stand at the places of the game's hittable signs)
    def sign(self, kind, right=True):
        m = Mesh(); w = self.c("white"); r = self.c("signal"); k = self.c("dark"); st = self.c("steel")
        if kind == "chevron":
            for x in (-0.55, 0.55): m.box(x, 0, -0.05, 0.09, 1.0, 0.09, st)
            m.box(0, 0.95, 0, 1.6, 0.8, 0.06, r, open_bottom=False)
            for i in range(2):
                x = -0.42 + 0.72 * i; s = -1 if right else 1             # seen from the front (+z looks at the driver): his right = -x
                m.add([(x + 0.25 * s, 1.35, .04), (x - 0.05 * s, 1.68, .04), (x - 0.3 * s, 1.68, .04), (x, 1.35, .04), (x - 0.3 * s, 1.02, .04), (x - 0.05 * s, 1.02, .04)],
                      [(0, 1, 2), (0, 2, 3), (0, 3, 4), (0, 4, 5)], w)
        elif kind == "speed":
            m.box(0, 0, -0.05, 0.09, 2.5, 0.09, st); self.disc(m, (0, 2.25, 0.0), 0.5, r); self.disc(m, (0, 2.25, 0.02), 0.38, w)
            m.box(-0.12, 2.1, 0.03, 0.12, 0.3, 0.01, k); m.box(0.12, 2.1, 0.03, 0.12, 0.3, 0.01, k)
        elif kind == "info":
            for x in (-0.5, 0.5): m.box(x, 0, -0.05, 0.08, 1.7, 0.08, st)
            m.box(0, 1.35, 0, 1.5, 0.95, 0.06, self.c("turquoise"), open_bottom=False); m.box(0, 1.95, 0.035, 1.1, 0.12, 0.01, w); m.box(-0.15, 1.65, 0.035, 0.8, 0.12, 0.01, w)
        else:                                                              # "marker": a kilometre stone
            m.box(0, 0, 0, 0.42, 0.62, 0.24, w); m.box(0, 0.62, 0, 0.42, 0.25, 0.24, self.c("butter"), top=0.75)
        return m

    def disc(self, m, at, r, col, n=14):
        an = np.arange(n) / n * 2 * PI
        v = [(at[0] + r * math.cos(a), at[1] + r * math.sin(a), at[2]) for a in an] + [at]
        m.add(v, [(i, (i + 1) % n, n) for i in range(n)], col)

    def feather_flag(self, col="turquoise"):
        """A tall festival pennant, 16 m; one slender mast."""
        m = Mesh(); w = self.c("white")
        m.tube([(0, 0, 0), (0, 9, 0), (0, 14.5, 0.1), (0, 16, 1.0)], [0.09, 0.07, 0.05, 0.03], w, 5, True)
        ys = np.linspace(6.2, 15.6, 8); v, f, cc = [], [], []
        for i, y in enumerate(ys):
            t = i / 7; wd = 1.9 * math.sin(PI * (0.18 + 0.7 * t)) + 0.1
            v += [(0, y, 0.05), (0.16 * math.sin(t * 6), y - 0.25, 0.05 + wd)]; k = self.c(col if (i // 2) % 2 == 0 else "white"); cc += [k, k]
            if i: f += [(2 * i - 2, 2 * i - 1, 2 * i + 1), (2 * i - 2, 2 * i + 1, 2 * i)]
        return m.add(v, f, np.array(cc))

    # ------------------------------------------------------------------ houses
    def gable(self, m, x, y, z, w, h, d, roof, wall, over=0.25):
        """Gable roof, its ridge along z."""
        a, b = w / 2 + over, d / 2 + over
        m.add([(x - a, y - 0.1, z - b), (x - a, y - 0.1, z + b), (x, y + h, z + b), (x, y + h, z - b)], [(0, 1, 2), (0, 2, 3)], roof)
        m.add([(x + a, y - 0.1, z + b), (x + a, y - 0.1, z - b), (x, y + h, z - b), (x, y + h, z + b)], [(0, 1, 2), (0, 2, 3)], roof)
        for s in (-1, 1):
            q = [(x - w / 2, y, z + s * d / 2), (x + w / 2, y, z + s * d / 2), (x, y + h * 0.95, z + s * d / 2)]
            m.add(q, [(0, 1, 2)] if s > 0 else [(1, 0, 2)], wall)

    def hip(self, m, x, y, z, w, h, d, roof, over=0.35):
        a, b = w / 2 + over, d / 2 + over; r = max(b - a, 0) if d > w else 0; q = max(a - b, 0) if w > d else 0
        v = [(x - a, y, z - b), (x + a, y, z - b), (x + a, y, z + b), (x - a, y, z + b), (x - q, y + h, z - r), (x + q, y + h, z + r)]
        if d > w: f = [(1, 0, 4), (3, 2, 5), (0, 3, 5), (0, 5, 4), (2, 1, 4), (2, 4, 5)]
        else: f = [(1, 0, 4), (1, 4, 5), (3, 2, 5), (3, 5, 4), (0, 3, 4), (2, 1, 5)]
        return m.add(v, f, roof)

    def windows(self, m, w, d, floors, fh=3.0, y0=0.0, bay=2.8, sides=True, col="glass"):
        g = self.c(col, 1, 0.7)
        for fl in range(floors):
            y = y0 + fl * fh + 0.95
            nx = max(int(w / bay), 1)
            for i in range(nx):
                x = (i + 0.5) / nx * w - w / 2
                for s in (1, -1):
                    v = [(x - 0.5, y, s * (d / 2 + 0.03)), (x + 0.5, y, s * (d / 2 + 0.03)), (x + 0.5, y + 1.45, s * (d / 2 + 0.03)), (x - 0.5, y + 1.45, s * (d / 2 + 0.03))]
                    m.add(v, [(0, 1, 2), (0, 2, 3)], g)
            if sides:
                nz = max(int(d / bay), 1)
                for i in range(nz):
                    z = (i + 0.5) / nz * d - d / 2
                    for s in (1, -1):
                        v = [(s * (w / 2 + 0.03), y, z - 0.5), (s * (w / 2 + 0.03), y, z + 0.5), (s * (w / 2 + 0.03), y + 1.45, z + 0.5), (s * (w / 2 + 0.03), y + 1.45, z - 0.5)]
                        m.add(v, [(0, 1, 2), (0, 2, 3)], g)

    def side_windows(self, m, x, d, y, col, cx=0.0, cz=0.0):
        """A row of windows on both end walls (at +-x) of a building of depth d."""
        n = max(int(d / 3.4), 2)
        for s in (-1, 1):
            for k in range(n): m.box(cx + s * (x + 0.02), y, cz + ((k + 0.5) / n - 0.5) * d * 0.92, 0.05, 1.7, 1.5, col)

    def house(self, kind):
        """Town houses, white walls (the instance colour tints them)."""
        m = Mesh(); w = self.c("white"); r = self.c("terracotta")
        if kind == 0:                                                     # two floors, hip roof
            m.box(0, -4, 0, 10, 10, 9, w); self.hip(m, 0, 6, 0, 10, 2.1, 9, r); self.windows(m, 10, 9, 2)
        elif kind == 1:                                                   # three floors, narrow, gable to the street
            m.box(0, -4, 0, 8, 13, 11, w); self.gable(m, 0, 9, 0, 8, 2.4, 11, r, w); self.windows(m, 8, 11, 3)
        elif kind == 2:                                                   # flat roofed cube with a terrace storey
            m.box(0, -4, 0, 12, 10, 10, w); m.box(0, 6, 0, 12.3, 0.35, 10.3, shade(w, 0.85)); m.box(-2, 6.35, -1, 7, 2.9, 7, w); self.windows(m, 12, 10, 2)
            m.box(3.8, 6.35, 1.0, 3.6, 0.1, 7, self.c("timber")); m.box(-2, 7.1, 2.52, 5, 1.7, 0.05, self.c("glass", 1, 0.7))
        else:                                                             # long, two wings
            m.box(0, -4, 0, 15, 10, 8, w); self.hip(m, 0, 6, 0, 15, 1.9, 8, r); m.box(4.5, -4, 4.5, 6, 13, 7, w); self.hip(m, 4.5, 9, 4.5, 6, 1.7, 7, r); self.windows(m, 15, 8, 2)
        return m

    def villa(self):
        m = Mesh(); w = self.c("white"); g = self.c("glass", 1, 0.8)
        m.box(0, -5, 0, 18, 8.4, 11, w); m.box(0, 0.3, 5.52, 15, 2.6, 0.05, g); m.box(0, 3.4, 0.6, 19.5, 0.4, 13.5, w)
        m.box(-3, 3.8, -1, 10.5, 3.1, 8, w); m.box(-3, 4.1, 3.02, 8.8, 2.3, 0.05, g); m.box(-3, 6.9, -0.6, 12, 0.35, 10.2, w)
        m.box(0, -5, 10.5, 16, 5.0, 8, self.c("paver")); m.box(1.5, 0.02, 11, 9, 0.05, 4.4, self.c("turquoise", 1.2, 0.8))
        return m

    # ------------------------------------------------------------------ hotels (one-off)
    def hotel(self, kind, w, d, floors, col, acc, seed=0):
        m = Mesh(); C, A, W = self.c(col), self.c(acc), self.c("white"); g = self.c("glass", 1, 0.8); g2 = self.c("glass", 1.5, 0.8)
        fh = 3.3; H = 4.6 + floors * fh; rng = np.random.default_rng(seed)

        def ground(w, d):
            m.box(0, -3, 0, w, 7.2, d, C); m.box(0, 0.4, d / 2 + 0.03, w * 0.92, 3.0, 0.06, g)
            n = max(int(w / 5), 2)
            for i in range(n + 1): m.box((i / n - 0.5) * w * 0.94, 0, d / 2 + 2.3, 0.45, 3.7, 0.45, W)
            m.box(0, 3.7, d / 2 + 1.3, w * 0.98, 0.5, 3.1, W)
            for i in range(n):                                            # awnings
                x = ((i + 0.5) / n - 0.5) * w * 0.94
                m.add([(x - w / n * .42, 3.5, d / 2 + 2.8), (x + w / n * .42, 3.5, d / 2 + 2.8), (x + w / n * .42, 2.6, d / 2 + 4.4), (x - w / n * .42, 2.6, d / 2 + 4.4)],
                      [(0, 2, 1), (0, 3, 2)], A if i % 2 else W)

        def slab(x, y, z, ww, dd, balcony=1.5, both=True):
            m.box(x, y, z, ww, fh, dd, C if seed % 2 else shade(C, 0.96))
            m.box(x, y + 0.35, z + dd / 2 + 0.02, ww * 0.95, fh - 0.75, 0.05, g if int(y) % 2 else g2)
            m.box(x, y, z + dd / 2 + balcony / 2, ww, 0.22, balcony, W, open_bottom=False); m.box(x, y + 0.22, z + dd / 2 + balcony - 0.05, ww, 0.85, 0.08, A)
        if kind == "slab":
            ground(w, d)
            for i in range(floors): slab(0, 4.2 + i * fh, 0, w * 0.96, d * 0.8)
            n = max(int(w / 7.5), 3)
            for i in range(n + 1): m.box((i / n - 0.5) * w * 0.96, 4.2, d * 0.4 + 0.8, 0.28, floors * fh, 1.7, W)
            m.box(w * 0.25, 4.2 + floors * fh, -1, w * 0.3, 3.4, d * 0.45, C); m.box(0, 4.2 + floors * fh, 0, w * 0.98, 0.7, d * 0.82, W)
            for s in (-1, 1):
                for i in range(floors): m.box(s * w * 0.481, 5.2 + i * fh, 0, 0.05, 1.5, d * 0.35, g)
        elif kind == "steps":
            ground(w, d)
            for i in range(floors):
                t = i / max(floors, 1); ww = w * (0.98 - 0.45 * t); dd = d * (0.95 - 0.42 * t); z = -(d - dd) / 2
                slab((w - ww) / 2 * (1 if seed % 2 else -1) * 0.7, 4.2 + i * fh, z, ww, dd, 1.8)
                self.side_windows(m, ww / 2, dd, 5.0 + i * fh, g, (w - ww) / 2 * (1 if seed % 2 else -1) * 0.7, z)
            m.box(0, 4.2 + floors * fh, -d * 0.2, w * 0.4, 0.5, d * 0.5, W)
        elif kind == "deco":
            ground(w, d); R = d * 0.28; h = floors * fh
            m.box(0, 4.2, 0, w * 0.94, h, d * 0.92, C)
            for i in range(floors):
                y = 4.2 + i * fh
                m.box(0, y + 0.95, d * 0.46 + 0.03, w * 0.94, 1.45, 0.05, g); m.box(0, y + 2.75, d * 0.46 + 0.15, w * 0.96, 0.22, 0.35, W)
                self.side_windows(m, w * 0.47, d * 0.92, y + 0.95, g)
            an = np.linspace(-PI / 2, PI / 2, 8); cx = w * 0.47 * (1 if seed % 2 else -1)                    # rounded corner
            pts = [(cx + R * math.sin(a) * 1.0, d * 0.46 - R + R * math.cos(a) * 1.35) for a in np.linspace(-PI, PI, 13)[:-1]]
            m.prism(pts, 0, 4.2 + h + 1.6, C, W)
            for i in range(floors + 1): m.prism([(cx + (q[0] - cx) * 1.05, d * 0.46 - R + (q[1] - d * 0.46 + R) * 1.05) for q in pts], 1.2 + i * fh, 2.5 + i * fh, g)
            m.box(-cx * 0.15, 4.2 + h, d * 0.44, 1.0, 4.6, 1.5, A); m.box(-cx * 0.15 - 1.6, 4.2 + h, d * 0.44, 0.6, 3.0, 1.2, W); m.box(-cx * 0.15 + 1.6, 4.2 + h, d * 0.44, 0.6, 3.0, 1.2, W)
            m.box(0, 4.2 + h, 0, w * 0.96, 0.6, d * 0.94, W)
        elif kind == "grand":
            ground(w, d); h = floors * fh
            m.box(0, 4.2, 0, w * 0.96, h, d * 0.86, C); fz = d * 0.43
            for i in range(floors):
                n = 9
                for k in range(n):
                    x = ((k + 0.5) / n - 0.5) * w * 0.9; y = 4.2 + i * fh
                    m.box(x, y + 0.5, fz + 0.03, 1.5, 2.1, 0.06, g); m.box(x, y + 0.3, fz + 0.4, 2.0, 0.2, 0.8, W, open_bottom=False)
            for i in range(floors): self.side_windows(m, w * 0.48, d * 0.86, 4.7 + i * fh, g)
            for y in (4.2 + 2 * fh, 4.2 + (floors - 1) * fh, 4.2 + h): m.box(0, y - 0.15, 0, w * 0.99, 0.4, d * 0.92, W)
            m.box(0, 4.45 + h, 0, w * 0.93, 4.2, d * 0.8, A, top=0.82)
            for k in range(7): m.box(((k + 0.5) / 7 - 0.5) * w * 0.8, 5.1 + h, d * 0.38, 1.6, 1.9, 1.2, W)
            for s in (-1, 1):                                              # corner towers with domes
                x = s * w * 0.46; T = 4.2 + h + 3.4; R = 4.2
                m.revolve([(R, 0), (R, T), (R * 1.12, T + 0.3), (R * 0.98, T + 0.6), (R * 0.93, T + 2.6), (R * 0.68, T + 4.6), (R * 0.25, T + 5.8), (0.12, T + 6.6), (0.03, T + 10)],
                          [C, W, W, A, A, A, A, W], 12, False, (x, 0, fz - 1.5))
                for i in range(floors): m.revolve([(R * 1.012, 5.0 + i * fh), (R * 1.012, 6.7 + i * fh)], g, 12, False, (x, 0, fz - 1.5))
        elif kind == "curve":
            ground(w * 0.8, d * 0.8); n = 12; R = w * 0.95; a0 = 0.56
            an = np.linspace(-a0, a0, n)
            def arc(r): return [(r * math.sin(a), r * math.cos(a) - R * 0.86) for a in an]
            for i in range(floors):
                y = 4.2 + i * fh; k = 1 - 0.02 * i
                o, q = arc(R * 1.0 * k), arc(R * k - d * 0.62)
                m.prism(o + q[::-1], y, y + fh, C if i % 1 == 0 else W)
                gl = arc(R * k + 0.04); m.prism(gl + arc(R * k - 0.3)[::-1], y + 0.5, y + fh - 0.35, g)
                b = arc(R * k + 1.5); m.prism(b + arc(R * k - 0.2)[::-1], y - 0.05, y + 0.18, W, bottom=True)
                m.prism(b + arc(R * k + 1.4)[::-1], y + 0.18, y + 1.0, A if i % 4 == 0 else W)
            m.prism(arc(R + 0.6) + arc(R - d * 0.66)[::-1], 4.2 + floors * fh, 4.8 + floors * fh, W)
        else:                                                              # "tower": a slim point block
            m.box(0, -3, 0, w * 1.5, 8, d * 1.25, C); m.box(0, 0.4, d * 0.625 + 0.03, w * 1.35, 3.4, 0.06, g)
            s = w * 0.38
            for i in range(floors):
                y = 5 + i * fh; o = [(-s, -s * .8), (-s * .8, -s), (s * .8, -s), (s, -s * .8), (s, s * .8), (s * .8, s), (-s * .8, s), (-s, s * .8)][::-1]
                m.prism(o, y, y + fh, g if i % 5 else A); m.prism([(a * 1.16, b * 1.16) for a, b in o], y, y + 0.55, W, bottom=True)
            y = 5 + floors * fh
            m.box(0, y, 0, s * 2.2, 0.8, s * 2.2, W); m.box(0, y + 0.8, 0, s * 1.1, 4.5, s * 1.1, A); m.bar((0, y + 5, 0), (0, y + 17, 0), 0.16, W)
        self.top = H
        return m

    # ------------------------------------------------------------------ landmarks (one-off)
    def lighthouse(self):
        m = Mesh(); w, r, s = self.c("white"), self.c("signal"), self.c("rock_pale")
        m.revolve([(8.5, -9), (7.5, 0), (7.5, 1.2), (4.1, 1.2)], s, 16)
        H = 30.0
        band = [w, w, r, r, w, w, r, r, w]
        y = np.linspace(1.2, H, 10); rad = 4.0 - 1.55 * ((y - 1.2) / (H - 1.2)) ** 0.8
        m.revolve(list(zip(rad, y)), band, 16, True)
        m.revolve([(2.4, H), (3.7, H + 0.7), (3.7, H + 1.0), (3.6, H + 1.0), (2.0, H + 1.0)], self.c("dark"), 16)
        for k in range(16):
            a = k / 16 * 2 * PI; m.bar((3.6 * math.sin(a), H + 1, 3.6 * math.cos(a)), (3.6 * math.sin(a), H + 2.1, 3.6 * math.cos(a)), 0.05, w, 3)
        m.revolve([(3.63, H + 2.05), (3.63, H + 2.15)], w, 16)
        m.revolve([(1.9, H + 1.0), (1.9, H + 4.2)], self.c("#ffe9a8", 1, 0.9), 12); m.revolve([(2.4, H + 4.2), (2.0, H + 5.0), (0.4, H + 6.4), (0.08, H + 7.2), (0.05, H + 9)], r, 12)
        for yy, az in ((5, 0.6), (12, 2.0), (19, 3.4), (25, 5.0)):
            q = 4.0 - 1.55 * (yy / H) ** 0.8; m.box(q * math.sin(az), yy, q * math.cos(az), 0.9, 1.6, 0.3, self.c("glass"), yaw=az)
        m.box(13, -5, 3, 13, 9.2, 8, w); self.hip(m, 13, 4.2, 3, 13, 2.6, 8, r); m.box(13, 0.8, 7.03, 8, 1.4, 0.05, self.c("glass"))
        m.box(24, -5, 0, 5, 7.6, 6, w); self.gable(m, 24, 2.6, 0, 5, 1.8, 6, r, w)
        return m

    def text(self, m, make_text, txt, size, at, col, yaw=0.0, depth=0.25):
        v, f = make_text(txt, size, depth)
        m.add(np.asarray(v) @ rot_y(yaw).T + np.asarray(at, float), f, col)

    def tower(self, floors):
        """The landmark tower by the sea: a stack of rounded plates, each turned a little further, on a wide podium."""
        m = Mesh(); W = self.c("white", 1.0, 0.2); g = self.c("glass", 1.0, 0.9); fh = 3.7
        def outline(a, b, n=20):
            an = -np.arange(n) / n * 2 * PI
            return np.stack([np.sign(np.cos(an)) * np.abs(np.cos(an)) ** 0.72 * a, np.sign(np.sin(an)) * np.abs(np.sin(an)) ** 0.72 * b], 1)
        m.prism(outline(34, 27, 24), -12, 5, self.c("paver")); m.prism(outline(26, 21, 24), 5, 10.5, g); m.prism(outline(28.5, 23.5, 24), 10.5, 11.6, W, bottom=True)
        for i in range(floors):
            t = i / (floors - 1); k = 1.0 - 0.34 * t ** 2.2; a, b = 17.5 * k, 11.0 * k; y = 11.6 + i * fh; an = -0.4 + 1.65 * t
            c, s = math.cos(an), math.sin(an); R = np.array([[c, -s], [s, c]])
            m.prism(outline(a * 0.92, b * 0.90) @ R.T, y + 0.55, y + fh, g if i % 9 != 8 else self.c("turquoise", 1, 0.6))
            m.prism(outline(a + 1.2, b + 1.2) @ R.T, y, y + 0.6, W, bottom=True)
        y = 11.6 + floors * fh
        m.prism(outline(11, 7.5), y, y + 1.0, W, bottom=True); m.revolve([(3.5, y + 1), (3.0, y + 5), (0.4, y + 7), (0.22, y + 26)], W, 10)
        return m

    def ferris(self, R=25.0):
        """Ferris wheel, its disc facing +z, hub at height R + 6."""
        m = Mesh(); w = self.c("white"); st = self.c("steel", 1.05); hub = R + 6; cols = ["white", "navy", "white", "sky"]
        n = 28; an = np.arange(n + 1) / n * 2 * PI
        for z in (-1.6, 1.6):
            for r, t in ((R, 0.26), (R * 0.86, 0.14)): m.tube([(r * math.sin(a), hub + r * math.cos(a), z) for a in an], [t] * (n + 1), w, 4, False, False)
            for k in range(14):
                a = k / 14 * 2 * PI; m.bar((0, hub, z), (R * math.sin(a), hub + R * math.cos(a), z), 0.10, st, 3)
        for k in range(20):
            a = k / 20 * 2 * PI; x, y = R * math.sin(a), hub + R * math.cos(a)
            m.bar((x, y, -1.6), (x, y, 1.6), 0.12, st, 3)
            m.box(x, y - 3.0, 0, 2.2, 1.1, 2.0, self.c(cols[k % 4])); m.box(x, y - 1.9, 0, 2.0, 1.0, 1.8, self.c("glass", 1.2, 0.8)); m.box(x, y - 0.9, 0, 2.4, 0.25, 2.2, w, top=0.6)
        m.revolve([(1.7, -2.6), (1.7, 2.6)], w, 12)
        v = m.v[-1]; v[:] = v[:, [0, 2, 1]] + (0, hub, 0)
        for s in (-1, 1):
            for z in (-4.0, 4.0): m.tube([(s * 13, 0, z * 1.5), (0, hub, z * 0.7)], [0.75, 0.5], w, 6, True, False)
        m.box(0, 0, 0, 30, 1.0, 13, self.c("navy")); m.box(9, 1, 5, 6, 3.2, 3.4, self.c("white")); m.box(-9, 1, 5, 6, 3.2, 3.4, self.c("white"))
        return m

    def pavilion(self, r=11.0):
        m = Mesh(); w, a, g = self.c("white"), self.c("#8d9c93"), self.c("glass", 0.6, 0.8)
        m.revolve([(r, 0), (r, 5.2)], g, 16)
        for k in range(16):
            an = (k + 0.5) / 16 * 2 * PI; m.box(r * math.sin(an), 0, r * math.cos(an), 0.6, 5.2, 0.6, w)
        m.revolve([(r * 1.16, 5.0), (r * 1.16, 5.6), (r * 1.0, 6.2), (r * 0.99, 7.2), (r * 0.94, 8.6), (r * 0.85, 10.0), (r * 0.72, 11.4), (r * 0.55, 12.7), (r * 0.36, 13.7), (r * 0.22, 14.2), (r * 0.22, 16.4), (r * 0.26, 16.6), (r * 0.17, 17.6), (0.1, 19.4), (0.05, 24)], [w, w, a, a, a, a, a, a, a, w, w, a, a, w], 32, True)
        return m

    def chapel(self):
        m = Mesh(); w = self.c("white"); b = self.c("#2a6fb5"); g = self.c("glass", 0.8)
        m.box(0, -8, 0, 22, 8.2, 24, self.c("rock_pale", 1.1)); m.box(0, 0.2, -1, 8, 6.2, 14, w); self.gable(m, 0, 6.4, -1, 8, 2.6, 14, b, w)
        m.box(0, 0.2, 7.6, 5.0, 12.5, 4.2, w); m.box(0, 9.0, 7.6, 5.2, 0.4, 4.4, b); m.box(0, 9.8, 9.72, 1.5, 2.3, 0.06, g)
        m.revolve([(2.5, 12.7), (2.4, 13.6), (1.9, 15.0), (0.9, 16.0), (0.1, 16.5), (0.07, 18.6)], b, 12, True, (0, 0, 7.6)); m.box(0, 17.6, 7.6, 1.1, 0.16, 0.16, w)
        m.box(0, 0.2, 9.72, 1.8, 3.2, 0.06, b)
        for z in (-5, -1, 3):
            for s in (-1, 1): m.box(s * 4.02, 2.4, z, 0.06, 2.6, 1.0, g)
        for x in (-11, 11): m.box(x, 0.2, 0, 0.5, 0.9, 24, w)
        m.box(0, 0.2, -12, 22, 0.9, 0.5, w)
        return m

    def church(self):
        m = Mesh(); w = self.c("cream"); r = self.c("terracotta"); g = self.c("glass", 0.8)
        m.box(0, -6, 0, 26, 6.2, 40, self.c("rock_pale")); m.box(0, 0, -2, 13, 12, 28, w); self.gable(m, 0, 12, -2, 13, 4.5, 28, r, w)
        for s in (-1, 1):
            m.box(s * 8.8, 0, -2, 5, 7, 24, w); m.box(s * 8.8, 7, -2, 5.4, 1.4, 24.4, r, top=0.7); m.box(s * 6.5, 0, 13.5, 6, 23, 6, w); m.box(s * 6.5, 16.5, 16.55, 2.0, 3.6, 0.06, g)
            m.box(s * 6.5, 22.8, 13.5, 6.8, 0.6, 6.8, self.c("white")); m.revolve([(3.1, 23.4), (3.0, 25), (2.0, 27.6), (0.7, 29), (0.1, 30), (0.06, 33)], r, 8, False, (s * 6.5, 0, 13.5))
        self.disc(m, (0, 12.2, 12.06), 2.0, g); m.box(0, 0, 12.04, 3.2, 5.5, 0.06, self.c("timber"))
        return m

    def observatory(self):
        m = Mesh(); w = self.c("white"); st = self.c("steel", 1.1, 0.3); g = self.c("glass", 1, 0.8)
        m.revolve([(24, -14), (24, 0), (24, 1.1), (23.4, 1.1), (23.4, 0.05), (0.1, 0.05)], self.c("paver"), 24)
        m.revolve([(12, 0), (12, 7.5), (12.8, 7.5), (12.8, 8.5), (11, 8.5)], [w, w, w, w], 20); m.revolve([(12.05, 2.2), (12.05, 5.6)], g, 20)
        prof = [(10.6 * math.cos(a), 9.6 + 10.6 * math.sin(a)) for a in np.linspace(0, PI / 2 * 0.99, 8)]
        m.revolve([(10.6, 8.5)] + prof, st, 20, True)
        for s in (-1, 1):                                                  # the open slit's rims
            m.tube([(s * 1.6, 9.6 + 10.75 * math.sin(a), 10.75 * math.cos(a)) for a in np.linspace(0.15, 1.75, 9)], [0.28] * 9, w, 4, False)
        m.add([(-1.5, 11.2, 10.72), (1.5, 11.2, 10.72), (1.5, 18.0, 7.0), (-1.5, 18.0, 7.0)], [(0, 1, 2), (0, 2, 3)], self.c("dark"))
        m.box(-19, 0, 0, 14, 5, 9, w); m.box(-19, 1.2, 4.53, 12, 2.4, 0.06, g); m.box(-19, 5, 0, 15, 0.5, 10, w)
        return m

    def turbine(self, ph):
        m = Mesh(); w = self.c("#f3f5f6", 1, 0.2); H = 78.0; L = 41.0
        m.tube([(0, -8, 0), (0, H, 0)], [2.3, 1.25], w, 10, True); m.box(0, H - 1.4, -1.8, 3.2, 3.4, 9.5, w, top=0.9); m.revolve([(1.9, 0), (1.6, 1.6), (0.3, 2.9)], w, 10)
        v = m.v[-1]
        for q in m.v[-2:]: q[:] = np.stack([q[:, 0], H + 0.3 - q[:, 2], q[:, 1] + 3.4], 1)
        for k in range(3):
            a = ph + k * 2 * PI / 3; d = np.array([math.sin(a), math.cos(a), 0]); s = np.array([d[1], -d[0], 0]); o = np.array([0, H + 0.3, 4.6])
            pts = [(1.0, 0.8), (6, 1.9), (18, 1.35), (32, 0.8), (L, 0.15)]
            v = [];
            for r, c in pts: v += [o + d * r - s * c * 0.35 + (0, 0, .25), o + d * r + s * c + (0, 0, -.15)]
            m.add(v, [t for i in range(4) for t in ((2 * i, 2 * i + 1, 2 * i + 3), (2 * i, 2 * i + 3, 2 * i + 2))], w)
        return m

    def beach_bar(self):
        m = Mesh(); t = self.c("timber"); s = self.c("butter", 0.85)
        m.box(0, -3, 0, 15, 3.2, 10, t); m.box(0, 0.2, -2, 8, 1.2, 4, self.c("turquoise")); m.box(0, 0.2, -3.6, 8, 3.0, 0.3, self.c("white"))
        for x in (-6, 0, 6):
            for z in (-4, 4): m.bar((x, 0.2, z), (x, 3.6, z), 0.1, t)
        m.add([(-8.2, 3.2, -6), (8.2, 3.2, -6), (8.2, 3.2, 6), (-8.2, 3.2, 6), (-4.5, 6.6, 0), (4.5, 6.6, 0)], [(1, 0, 4), (1, 4, 5), (3, 2, 5), (3, 5, 4), (0, 3, 4), (2, 1, 5)], s)
        for x, z in ((-4.5, 2.8), (0, 3.2), (4.6, 2.6)): m.box(x, 0.2, z, 1.1, 0.75, 1.1, self.c("white"))
        return m
