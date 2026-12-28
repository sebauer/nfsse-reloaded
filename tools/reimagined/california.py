"""Californian buildings for the Reimagined look, put together from the building kit (kit.py): shop rows, motel, diner, stucco
apartment blocks, bungalows, beach houses on piles, a few Spanish Colonial ones. Every name on them is invented. A building
stands on y = 0, its front is +z; `far` = plain walls with flat windows for the distance."""
import math

import numpy as np

from kit import FLOOR, ROOF, Face, Hotel, hip_roof, occ
from lettering import make_text
from meshlib import Mesh, rgb, rot_y, shade

PI = math.pi
CONC, STONE, DARK, GALV, WOOD = (0.40, 0.385, 0.355, 0.0), (0.36, 0.31, 0.25, 0.0), (0.05, 0.052, 0.055, 0.0), (0.40, 0.41, 0.42, 0.0), (0.36, 0.23, 0.13, 0.0)
ASPHALT, GRAVEL = (0.12, 0.117, 0.113, 0.0), (0.42, 0.40, 0.36, 0.0)


class B(Hotel):
    """The kit's wall, window and roof parts for buildings of any kind."""

    def __init__(self, sh, w, d, col, acc="white", seed=0, metal=None):
        self.m = Mesh(); self.sh, self.rng, self.seed, self.w, self.d = sh, np.random.default_rng(2000 + seed), seed, w, d; self.h = {"accent": acc}
        self.col, self.acc, self.white = rgb(sh.c(col)), rgb(sh.c(acc)), rgb(sh.c("white")); self.metal = metal or ((0.055, 0.06, 0.065, 0.0) if seed % 2 else (0.52, 0.51, 0.49, 0.0)); self.g = 4.2; self.top = 0.0

    def text(self, txt, size, at, col, yaw=0.0, depth=0.10, mat="rb_paint", face=False, font="shop"):
        v, f = make_text(txt, size, depth, face, font); self.m.add(np.asarray(v) @ rot_y(yaw).T + np.asarray(at, float), f, col, mat=mat)

    def slab(self, x0, x1, z0, z1, y, mat, col):
        self.m.add([(x0, y, z0), (x1, y, z0), (x1, y, z1), (x0, y, z1)], [(0, 1, 2), (0, 2, 3)], col, mat=mat)

    def block(self, x, y, z, w, h, d, mat, col, bottom=True):
        self.m.use(mat).box(x, y, z, w, h, d, col, open_bottom=not bottom); self.m.use("rb_solid")

    def things(self, y, w, d, n=3):
        """What stands on a flat roof: air conditioners, vents, a hatch."""
        for i in range(n):
            x, z = (self.rng.uniform(-0.38, 0.38) * w, self.rng.uniform(-0.38, 0.2) * d); s = self.rng.uniform(0.7, 1.3); self.block(x, y + 0.15, z, 1.5 * s, 0.95 * s, 1.1 * s, "rb_paint", (0.48, 0.48, 0.46, 0.0))
        for i in range(2): x, z = self.rng.uniform(-0.4, 0.4) * w, self.rng.uniform(-0.4, 0.3) * d; self.m.use("rb_metal").revolve([(0.12, y), (0.12, y + 0.8), (0.22, y + 0.85), (0.0, y + 1.0)], GALV, 8, True, (x, 0, z)); self.m.use("rb_solid")

    def flat_roof(self, w, d, y, col=None, parapet=0.9, cap=None, n=3, cz=0.0):
        """Gravel behind a parapet."""
        c = self.col if col is None else col; self.slab(-w / 2, w / 2, cz - d / 2, cz + d / 2, y, "rb_concrete", occ(GRAVEL, 0.1))
        for F, W in self.faces(w, d, y, 0, cz): F.box(-W / 2, W / 2, 0, parapet, -0.25, 0, "rb_stucco", c, back=True); F.box(-W / 2 - .04, W / 2 + .04, parapet, parapet + 0.06, -0.30, 0.05, "rb_paint", self.white if cap is None else cap, back=True)
        if n: self.things(y, w, d, n)
        self.top = y + parapet

    def sliders(self, F, W, y, floor, about, far, sill=0.95, head=2.35, share=0.52, frame=(0.60, 0.60, 0.58, 0.0), mat="rb_stucco", col=None):
        """The aluminium sliding windows of cheap flats."""
        keep = self.metal; self.punched(F, W, y, floor, about, sill, head, share, mat, col, simple=far, nx=2); self.metal = keep


def shops(sh, w, d, col, acc, names, seed, floors=1, style="stucco", far=False, art=False):
    """A row of shops under one roof; `names` = one per unit, floors above with flats or offices; `art`: painted side walls."""
    b = B(sh, w, d, col, acc, seed); g, H = 4.2, 4.2 + (floors - 1) * FLOOR; n = len(names); W = w / n; wall = {"stucco": "rb_stucco", "brick": "rb_brick", "siding": "rb_siding"}[style]; c = b.col if style != "brick" else rgb((0.27, 0.12, 0.075)); f = b.faces(w, d); front = f[0][0]; tint = [b.acc, rgb((0.03, 0.10, 0.13)), rgb((0.45, 0.10, 0.05)), rgb((0.55, 0.50, 0.40))]
    for i, name in enumerate(names):
        x = -w / 2 + i * W; e = 0.35; door = x + W * (0.5 if (seed + i) % 3 else 0.2)
        front.wall(x, x + W, 0, g, (x + e, x + W - e, 0.0, 3.0), 0.35 + 0.5 * ((seed + i) % 2), wall, c)
        z = 0.35 + 0.5 * ((seed + i) % 2); room = (x, W, 0, 3.6, i, 0)
        if far: front.glass(x + e, x + W - e, 0.5, 3.0, -z, room, kind=1.0)
        else:
            front.box(x + e, door - 0.6, 0, 0.55, -z, -z + 0.12, "rb_stone", STONE); front.box(door + 0.6, x + W - e, 0, 0.55, -z, -z + 0.12, "rb_stone", STONE)
            for x0, x1, y0, k in ((x + e, door - 0.6, 0.55, max(int((door - x) / 1.6), 1)), (door - 0.55, door + 0.55, 0.02, 1), (door + 0.6, x + W - e, 0.55, max(int((x + W - door) / 1.6), 1))):
                if x1 - x0 > 0.3: front.window(x0, x1, y0, 3.0, z, room, b.metal, k, 0.78 if y0 > 0.1 else 0.0, 0.06, 1.0)
            t = tint[(seed + i) % 4]
            if (seed + i) % 3 == 0: front.awning(x + 0.25, x + W - 0.25, 3.35, 1.35, t, 0.6)
            elif (seed + i) % 3 == 1: front.box(x + 0.15, x + W - 0.15, 3.05, 3.22, 0, 1.25, "rb_paint", b.white, 0.4)
            if name: v, _ = make_text(name, 1.0, 0.1, True); s = min(0.62, (W - 1.2) / np.ptp(v[:, 0])); front.box(x + W * 0.5 - np.ptp(v[:, 0]) * s / 2 - 0.35, x + W * 0.5 + np.ptp(v[:, 0]) * s / 2 + 0.35, 3.42, 3.52 + s + 0.1, 0, 0.07, "rb_paint", t if (seed + i) % 2 else b.white); b.text(name, s, (x + W / 2, 3.52, d / 2 + 0.13), b.white if (seed + i) % 2 else t)
    for k in (1, 2, 3):
        F, L = f[k]; F.flat(-L / 2, L / 2, 0, g, 0, wall, c)
        if k < 3 and not far:
            if art and L > 9: mural(b, F, L, g, seed)
            else:
              for x in np.arange(-L / 2 + 3, L / 2 - 1.5, 4.5): F.glass(x, x + 1.1, 1.9, 2.9, 0.02, (x - 1, 3, 0, 3, int(x), 1)); F.box(x - .06, x + 1.16, 1.82, 1.9, 0, 0.08, "rb_stucco", b.white)
    for j in range(1, floors):
        y = g + (j - 1) * FLOOR
        for k, (F, L) in enumerate(f): b.punched(F, L, y, j, 3.0 if k == 0 else 4.4, 0.8, 2.55, 0.46 if k == 0 else 0.30, wall, c, simple=far or k == 3, surround=b.white if style == "brick" and k == 0 and not far else None, nx=2)
    b.flat_roof(w, d, H, c, 1.15 if floors == 1 else 0.9, n=0 if far else 3)
    if not far:
        for y in ((H + 0.75, H + 0.95) if floors > 1 else (H + 0.95,)): front.box(-w / 2 - .08, w / 2 + .08, y, y + 0.14, 0, 0.16, "rb_stucco", b.white)
        if style == "stucco" and seed % 2 == 0: front.box(-w * 0.18, w * 0.18, H + 1.15, H + 2.1, -0.25, 0.0, "rb_stucco", c, back=True)
    return b


def mural(b, F, L, h, seed):
    """A painted side wall: a sun going down behind waves, in old paint."""
    sky = [(0.40, 0.16, 0.08, 0), (0.52, 0.27, 0.11, 0), (0.58, 0.40, 0.20, 0)] if seed % 4 == 1 else [(0.10, 0.23, 0.28, 0), (0.22, 0.35, 0.36, 0), (0.45, 0.45, 0.36, 0)]; x0, x1, z = -L / 2 + 0.8, L / 2 - 0.8, 0.012
    for i, c in enumerate(sky): F.flat(x0, x1, 3.7 - 0.85 * (i + 1), 3.7 - 0.85 * i, z, "rb_stucco", c)
    F.flat(x0, x1, 0.5, 1.15, z, "rb_stucco", (0.03, 0.10, 0.15, 0)); cx = x0 + (x1 - x0) * 0.62; an = np.linspace(0, PI, 15); p = [F.p(cx + 1.15 * math.cos(a), 1.15 + 1.15 * math.sin(a), z + 0.006) for a in an]; b.m.add(p + [F.p(cx, 1.15, z + 0.006)], [(i, i + 1, 15) for i in range(14)], (0.68, 0.52, 0.22, 0), mat="rb_stucco")
    for j, (y, c) in enumerate(((1.25, (0.05, 0.17, 0.22, 0)), (0.95, (0.08, 0.27, 0.31, 0)), (0.68, (0.45, 0.50, 0.46, 0)))):
        xs = np.linspace(x0, x1, 41); t = y + 0.13 * np.sin(xs * 2.1 + j * 1.3); F.loft([[(x, y - 0.34, z + 0.012 + 0.004 * j) for x in xs], [(x, v, z + 0.012 + 0.004 * j) for x, v in zip(xs, t)]], "rb_stucco", c)


def motel(sh, w, d, col, acc, name, seed=0):
    """Two storeys round a parking lot, doors to an outside walk; the office in front, a tall sign at the kerb."""
    b = B(sh, w, d, col, acc, seed, (0.52, 0.51, 0.49, 0.0)); m = b.m; dw = 7.5; doors = [rgb((0.05, 0.19, 0.21)), rgb((0.45, 0.13, 0.04))][seed % 2]

    def wing(at, yaw, L):
        F = Face(m, at, yaw, seed); n = int(L / 4.1); q = L / n
        for j in range(2):
            y = j * 3.0
            for i in range(n):
                x = -L / 2 + i * q; flip = i % 2; dx = x + (0.35 if flip else q - 1.30); wx = x + (1.65 if flip else 0.35)
                F.wall(x, x + q, y, y + 3.0, (wx, wx + 2.0, y + 0.85, y + 2.25), 0.12, "rb_stucco", b.col); F.window(wx, wx + 2.0, y + 0.85, y + 2.25, 0.12, (x, q, y, 3, i, j), b.metal, 2); F.box(dx, dx + 0.95, y + 0.02, y + 2.12, 0, 0.05, "rb_paint", doors)
                F.box(wx + 0.2, wx + 1.5, y + 0.12, y + 0.62, 0, 0.32, "rb_paint", (0.45, 0.44, 0.41, 0.1))
            F.box(-L / 2, L / 2, y + 2.84, y + 3.0, 0, 1.7, "rb_concrete", CONC, 0.5)
            if j: F.railing([(-L / 2, 1.62), (L / 2, 1.62)], y, "bars", (0.55, 0.54, 0.51, 0))
        for i in range(0, n + 1, 2): x = min(max(-L / 2 + i * q, -L / 2 + .06), L / 2 - .06); F.box(x - 0.05, x + 0.05, 0, 6.0, 1.50, 1.60, "rb_paint", b.white, back=True)
        F.box(-L / 2 - 0.4, L / 2 + 0.4, 6.0, 6.35, -0.2, 2.1, "rb_stucco", b.white, 0.45); return F
    zb = -d / 2 + dw; wing((0, 0, zb), 0.0, w); Ls = d - dw - 9.0; wing((-w / 2 + dw, 0, zb + 1.7 + Ls / 2), PI / 2, Ls)
    for at, yaw, L in (((0, 0, -d / 2), PI, w), ((w / 2, 0, -d / 2 + dw / 2), PI / 2, dw), ((-w / 2, 0, -d / 2 + (dw + 1.7 + Ls) / 2), -PI / 2, dw + 1.7 + Ls), ((-w / 2 + dw / 2, 0, zb + 1.7 + Ls), 0.0, dw)): Face(m, at, yaw).flat(-L / 2, L / 2, 0, 6.2, 0, "rb_stucco", b.col)
    b.slab(-w / 2, w / 2, -d / 2, zb, 6.34, "rb_concrete", GRAVEL); b.slab(-w / 2, -w / 2 + dw, zb, zb + 1.7 + Ls, 6.34, "rb_concrete", GRAVEL); b.things(6.3, w * 0.8, 5, 2)
    for i in range(9): b.block(w / 2 - 1.0, 0.33 * i, zb + 2.6 + 0.30 * (8 - i), 1.1, 0.07, 0.30, "rb_concrete", CONC)       # the stairs
    # the lot
    b.slab(-w / 2 + dw + 1.6, w / 2, zb + 1.7, d / 2, 0.02, "rb_asphalt", ASPHALT)
    for x in np.arange(-w / 2 + dw + 5, w / 2 - 3, 2.8): b.slab(x, x + 0.10, zb + 2.2, zb + 7.2, 0.035, "rb_paint", (0.6, 0.6, 0.57, 0))
    # the office: a raked roof on a glazed box
    ox, oz = w / 2 - 6.5, d / 2 - 5.5
    for yaw, at, L in ((0, (ox, 0, oz + 3), 8), (PI / 2, (ox + 4, 0, oz), 6), (-PI / 2, (ox - 4, 0, oz), 6)): F = Face(m, at, yaw, 5); F.box(-L / 2, L / 2, 0, 0.6, -0.1, 0.02, "rb_stone", STONE); F.window(-L / 2, L / 2, 0.6, 3.0, 0.05, (-L / 2, L, 0, 3.2, 0, 9), b.metal, 4, 0, 0.07, 1.0); F.box(-L / 2, L / 2, 3.0, 3.5, -0.1, 0.0, "rb_stucco", b.white)
    Face(m, (ox, 0, oz - 3), PI).flat(-4, 4, 0, 3.4, 0, "rb_stucco", b.col); m.use("rb_stucco").add([(ox - 5.2, 3.1, oz + 4.6), (ox + 5.2, 4.7, oz + 4.6), (ox + 5.2, 4.7, oz - 4), (ox - 5.2, 3.1, oz - 4), (ox - 5.2, 3.35, oz + 4.6), (ox + 5.2, 4.95, oz + 4.6), (ox + 5.2, 4.95, oz - 4), (ox - 5.2, 3.35, oz - 4)], [(4, 5, 6), (4, 6, 7), (0, 2, 1), (0, 3, 2), (0, 1, 5), (0, 5, 4), (1, 2, 6), (1, 6, 5), (3, 0, 4), (3, 4, 7)], b.white)
    sign_tower(b, (w / 2 - 2.0, 0, d / 2 - 0.9), name, "MOTEL", doors, seed); b.top = 6.4
    return b


def sign_tower(b, at, name, kind, col, seed=0):
    """The roadside sign of a motel or a diner: steel legs, a tall panel, a box with the name, VACANCY below."""
    m = Mesh("rb_metal"); x0 = 0.0
    for z in (-0.9, 0.9): m.box(x0, 0, z, 0.22, 9.4, 0.22, GALV)
    m.use("rb_paint").box(0, 5.0, 0, 0.34, 4.9, 1.15, col, open_bottom=False); W = max(0.42 * len(name), 3.6); m.box(0, 6.6, 0.4, 0.42, 1.5, W, (0.70, 0.66, 0.55, 0), open_bottom=False); m.box(0, 3.9, 0.2, 0.30, 0.7, 2.7, (0.05, 0.05, 0.055, 0), open_bottom=False)
    an = np.linspace(0, 2 * PI, 9)[:-1]
    for a in an: m.bar((0, 10.6, 0), (0, 10.6 + 0.95 * math.sin(a), 0.95 * math.cos(a)), 0.05, (0.75, 0.55, 0.14, 0), 4)
    for s in (1, -1):
        for t, k, y, z, c in ((name, min(0.56, W * 0.80 / (0.9 * len(name))), 7.05, 0.4, (0.40, 0.05, 0.03, 0)), ("VACANCY", 0.30, 4.1, 0.2, (0.75, 0.22, 0.05, 0))):
            script = t == name; t = t.title() if script else t; V, _ = make_text(t, 1.0, 0.05, True, "script" if script else "road"); k = min(k * (1.25 if script else 1), (W * 0.86 if script else 2.4) / np.ptp(V[:, 0]))
            v, f = make_text(t, k, 0.05, True, "script" if script else "road"); m.add(v @ rot_y(s * PI / 2).T + (s * 0.23, y, z), f, c)
        for i, ch in enumerate(kind): v, f = make_text(ch, 0.62, 0.05, True); m.add(v @ rot_y(s * PI / 2).T + (s * 0.19, 9.15 - 0.80 * i if i < 1 else (6.6 - 0.72 * i + 0.28 if i > 1 else 8.35), 0.0), f, (0.76, 0.74, 0.66, 0)) if len(kind) <= 2 else None
    b.m.merge(m, at)


def diner(sh, w=19.0, d=10.0, seed=0):
    """A lunch car grown up: rounded ends, ribbon windows, bright steel bands, the word on the roof."""
    b = B(sh, w, d, "white", "signal", seed, (0.58, 0.58, 0.57, 0.0)); m = b.m; r = 2.6; steel, red = (0.55, 0.56, 0.57, 0.0), rgb((0.42, 0.03, 0.025))

    def ring(o, y):
        x, z = w / 2 + o - r, d / 2 + o - r; p = []
        for cx, cz, a0 in ((-x, z, -PI / 2), (x, z, 0.0)):
            for a in np.linspace(a0, a0 + PI / 2, 7): p.append((cx + r * math.sin(a), y, cz + r * math.cos(a)))
        return [(-w / 2 - o, y, -d / 2)] + p + [(w / 2 + o, y, -d / 2)]
    F = Face(m, (0, 0, 0), 0.0)
    for y0, y1, o, mat, c in ((0, 0.35, 0.05, "rb_stone", STONE), (0.35, 1.05, 0.0, "rb_metal", steel), (1.05, 1.15, 0.05, "rb_paint", red), (2.55, 2.65, 0.05, "rb_paint", red), (2.65, 3.6, 0.0, "rb_metal", steel), (3.6, 3.75, 0.35, "rb_paint", red), (3.75, 4.3, 0.25, "rb_stucco", b.white)): F.loft([ring(o, y0), ring(o, y1)], mat, c)
    for y in (0.55, 0.75, 2.85, 3.05, 3.25): F.loft([ring(0.03, y), ring(0.03, y + 0.05)], "rb_metal", (0.70, 0.70, 0.70, 0))
    p = ring(-0.04, 0); run = np.concatenate([[0], np.cumsum([math.dist(a, c) for a, c in zip(p, p[1:])])])
    for i in range(len(p) - 1): u0, u1 = run[i] / 3.2, run[i + 1] / 3.2; F.quad([(p[i][0], 1.15, p[i][2]), (p[i + 1][0], 1.15, p[i + 1][2]), (p[i + 1][0], 2.55, p[i + 1][2]), (p[i][0], 2.55, p[i][2])], "rb_glass", (0.85, 0.8, 0.7, 1.0), uv=[(u0, 0.7), (u1, 0.7), (u1, 0.15), (u0, 0.15)])
    for x in np.arange(-w / 2 + r, w / 2 - r + 0.1, 1.6): F.box(x - 0.04, x + 0.04, 1.15, 2.55, d / 2 - 0.05, d / 2 + 0.04, "rb_metal", steel)
    for y0, y1, o in ((3.75, 3.75, 0.0), (4.3, 4.3, 0.0)): q = ring(0.3, y1); m.add(q + [(0, y1, 0)], [(i, i + 1, len(q)) for i in range(len(q) - 1)] + [(len(q) - 1, 0, len(q))], b.white, mat="rb_concrete")
    Face(m, (0, 0, -d / 2), PI).flat(-w / 2, w / 2, 0, 4.2, 0, "rb_stucco", b.white); F.box(-1.4, 1.4, 0, 3.3, d / 2 - 0.1, d / 2 + 1.5, "rb_metal", steel); F.glass(-1.0, 1.0, 0.1, 2.4, d / 2 + 1.52, (-2, 4, 0, 3, 0, 0), kind=1.0)
    for x in np.linspace(-3.4, 3.4, 5): m.use("rb_metal").bar((x, 4.3, d / 2 - 1.2), (x, 6.7, d / 2 - 1.2), 0.05, GALV)
    b.text("DINER", 1.7, (0, 4.75, d / 2 - 1.1), red, depth=0.25); sign_tower(b, (w / 2 + 3.0, 0, d / 2 - 1), "HALF MOON", "EAT", red, 1); b.top = 4.3
    return b


def dingbat(sh, w, d, col, acc, name, seed, floors=2, far=False):
    """The stucco box on posts of the sixties: parking under the front, a blank panel with a star and a name."""
    b = B(sh, w, d, col, acc, seed, (0.55, 0.55, 0.53, 0.0)); g = 2.7; b.fl = 2.8; f = b.faces(w, d); back = d - 6.0
    for k, (F, L) in enumerate(b.faces(w, back, 0, 0, -3.0)): F.flat(-L / 2, L / 2, 0, g, 0, "rb_stucco", occ(b.col, 0.5 if k == 0 else 0.0))
    b.slab(-w / 2, w / 2, d / 2 - 6, d / 2, g, "rb_stucco", occ(b.white, 0.65)); b.slab(-w / 2, w / 2, d / 2 - 6, d / 2 + 0.2, 0.02, "rb_asphalt", ASPHALT)
    for x in np.linspace(-w / 2 + 0.15, w / 2 - 0.15, max(int(w / 4.5), 2) + 1): f[0][0].box(x - 0.09, x + 0.09, 0, g, -0.35, -0.17, "rb_paint", b.white, back=True)
    for j in range(floors):
        y = g + j * 2.8
        for k, (F, L) in enumerate(f):
            if k == 0:
                panel = w * 0.38; s = 1 if seed % 2 else -1; x0 = -w / 2 if s > 0 else w / 2 - panel; F.flat(x0, x0 + panel, y, y + 2.8, 0, "rb_stucco", b.acc if j or floors == 1 else b.acc)
                c = (x0 + panel, w / 2) if s > 0 else (-w / 2, x0); G = Face(b.m, F.p((c[0] + c[1]) / 2, 0), 0.0, seed); b.punched(G, c[1] - c[0], y, j, 3.6, 0.95, 2.3, 0.56, simple=far)
            else: b.punched(F, L, y, j, 4.2, 0.95, 2.2, 0.38, simple=far or k == 3)
    H = g + floors * 2.8; F = f[0][0]
    if not far:
        F.box(-w / 2 - .05, w / 2 + .05, g - 0.22, g, 0, 0.10, "rb_stucco", b.white); cx = x0 + panel / 2; cy = g + floors * 2.8 * 0.60
        for i in range(8): a = i * PI / 4; r = 0.95 if i % 2 == 0 else 0.55; b.m.use("rb_paint").bar(F.p(cx, cy, 0.05), F.p(cx + r * math.cos(a), cy + r * math.sin(a), 0.05), 0.035, (0.60, 0.46, 0.16, 0), 4)
        name = name.title(); v, _ = make_text(name, 1.0, .1, False, "script"); b.text(name, min(0.55, panel * 0.82 / np.ptp(v[:, 0])), F.p(cx, g + 0.75, 0.06), (0.05, 0.05, 0.05, 0), font="script")
    b.flat_roof(w, d, H, parapet=0.45, n=0 if far else 2)
    return b


def apartments(sh, w, d, floors, col, acc, seed, far=False):
    """A plain modern block: stucco, balconies set into the front, glass at the corner, garage and lobby below."""
    b = B(sh, w, d, col, acc, seed); g = 3.6; b.fl = 3.1; f = b.faces(w, d); F0 = f[0][0]; wood = rgb((0.33, 0.21, 0.12))
    n = max(int(round(w / 6.0)), 2); q = w / n
    for k, (F, L) in enumerate(f):
        if k: F.flat(-L / 2, L / 2, 0, g, 0, "rb_stucco", shade(b.col, 0.85))
    for i in range(n):
        x = -w / 2 + i * q
        if far: F0.flat(x, x + q, 0, g, 0, "rb_stone", STONE); F0.glass(x + 0.4, x + q - 0.4, 0.3, 2.9, 0.02, (x, q, 0, 3.4, i, 0), kind=1.0)
        elif i == n - 1: F0.wall(x, x + q, 0, g, (x + 0.4, x + q - 0.4, 0.0, 2.6), 0.6, "rb_stone", STONE); F0.box(x + 0.4, x + q - 0.4, 0, 2.6, -0.62, -0.58, "rb_metal", (0.30, 0.30, 0.29, 0))
        else: F0.wall(x, x + q, 0, g, (x + 0.3, x + q - 0.3, 0.1, 3.0), 0.4, "rb_stone", STONE); F0.window(x + 0.3, x + q - 0.3, 0.1, 3.0, 0.4, (x, q, 0, 3.4, i, 0), b.metal, 3, 0.75, 0.06, 1.0)
    for j in range(floors - 1):
        y = g + j * 3.1
        for k, (F, L) in enumerate(f):
            if k: b.punched(F, L, y, j, 4.3, 0.9, 2.4, 0.34, simple=far or k == 3); continue
            for i in range(n):
                x = -w / 2 + i * q; room = (x, q, y, 3.1, i, j)
                if (i + seed) % 2 == 0:                                            # a balcony set into the wall
                    if far: F.flat(x, x + q, y, y + 3.1, 0, "rb_stucco", b.col); F.glass(x + 0.3, x + q - 0.3, y + 1.0, y + 2.6, 0.02, room, (0.5, 0.55, 0.55)); continue
                    F.wall(x, x + q, y, y + 3.1, (x + 0.25, x + q - 0.25, y + 0.12, y + 2.65), 1.35, "rb_stucco", b.col); F.window(x + 0.25, x + q - 0.25, y + 0.12, y + 2.65, 1.35, room, b.metal, 3); L2 = [(x + 0.25, -0.06), (x + q - 0.25, -0.06)]
                    if seed % 3 == 0: F.box(x + 0.25, x + q - 0.25, y + 0.12, y + 1.1, -0.14, 0.0, "rb_wood", wood, back=True)
                    else: F.railing(L2, y + 0.12, "glass" if seed % 3 == 1 else "bars", b.metal)
                elif far: F.flat(x, x + q, y, y + 3.1, 0, "rb_stucco", b.acc); F.glass(x + q * 0.2, x + q * 0.8, y + 0.7, y + 2.5, 0.02, room)
                else: F.wall(x, x + q, y, y + 3.1, (x + q * 0.18, x + q * 0.82, y + 0.65, y + 2.55), 0.16, "rb_stucco", b.acc); F.window(x + q * 0.18, x + q * 0.82, y + 0.65, y + 2.55, 0.16, room, b.metal, 3)
    H = g + (floors - 1) * 3.1; b.flat_roof(w, d, H, parapet=1.0, n=0 if far else 4)
    return b


def spanish(sh, w, d, floors, seed, far=False):
    """Spanish Colonial Revival: white plaster, an arcade, a low roof of red tiles, iron balconies, a stair tower."""
    b = B(sh, w, d, "white", "terracotta", seed, (0.05, 0.045, 0.04, 0.0)); g = 4.0; f = b.faces(w, d); F = f[0][0]; n = max(int(round(w / 3.8)), 3); q = w / n
    for k, (G, L) in enumerate(f):
        if k: G.flat(-L / 2, L / 2, 0, g, 0, "rb_stucco", b.col)
    for i in range(n):
        x = -w / 2 + i * q; r = q * 0.36; cx = x + q / 2; an = np.linspace(PI, 0, 9); arc = [(cx + r * math.cos(a), 2.05 + r * math.sin(a)) for a in an]; pts = [(cx - r, 0)] + arc + [(cx + r, 0)]
        if far: F.flat(x, x + q, 0, g, 0, "rb_stucco", b.col); F.glass(cx - r, cx + r, 0, 3.0, 0.02, (x, q, 0, 3.6, i, 0), kind=1.0); continue
        F.flat(x, cx - r, 0, g, 0, "rb_stucco", b.col); F.flat(cx + r, x + q, 0, g, 0, "rb_stucco", b.col)
        for a, c in zip(arc, arc[1:]): F.quad([(a[0], a[1], 0), (c[0], c[1], 0), (c[0], g, 0), (a[0], g, 0)], "rb_stucco", b.col)
        for a, c in zip(pts, pts[1:]): F.quad([(a[0], a[1], 0), (a[0], a[1], -1.4), (c[0], c[1], -1.4), (c[0], c[1], 0)], "rb_stucco", occ(b.col, 0.45))
        F.window(cx - r, cx + r, 0.05, 2.05 + r, 1.4, (x, q, 0, 3.6, i, 0), b.metal, 2, 0.7, 0.07, 1.0)
    for j in range(floors - 1):
        for k, (G, L) in enumerate(f): b.punched(G, L, g + j * FLOOR, j, 3.8, 0.75, 2.45, 0.36, simple=far or k == 3, french=0.7 if k == 0 and j == 0 and not far else None)
    H = g + (floors - 1) * FLOOR; hip_roof(b.m, 0, H, 0, w, d, 2.1, ROOF, 0.7); t = 5.0; x = -w / 2 + t / 2 - 0.4
    for G, L in b.faces(t, t, 0, x, d / 2 - t / 2 + 0.6): G.flat(-L / 2, L / 2, 0, H + 3.4, 0, "rb_stucco", b.col); G.glass(-0.6, 0.6, H + 1.0, H + 2.7, 0.02, (-1.5, 3, H, 3, 0, 5))
    hip_roof(b.m, x, H + 3.4, d / 2 - t / 2 + 0.6, t, t, 1.7, ROOF, 0.4)
    b.top = H + 5
    return b


def bungalow(sh, seed, far=False):
    """A one-storey wooden house with a porch and a wide low gable; some have a floor more."""
    w, d, two = ((9.5, 13.0, 0), (11.0, 11.0, 0), (9.0, 12.0, 1))[seed % 3]; b = B(sh, w, d, "white", "navy", seed, (0.62, 0.61, 0.58, 0.0)); b.fl = fh = 3.0; H = 0.5 + fh * (1 + two); f = b.faces(w, d, 0.5); wall = "rb_siding"; c = b.white; roof = ((0.13, 0.12, 0.115, 0), (0.20, 0.16, 0.13, 0), (0.10, 0.11, 0.12, 0))[seed % 3]
    for F, L in b.faces(w, d, 0): F.flat(-L / 2, L / 2, -1.5, 0.5, 0, "rb_concrete", CONC)
    for j in range(1 + two):
        for k, (F, L) in enumerate(f): b.punched(F, L, j * fh, j, 3.4, 0.8, 2.25, 0.44, wall, c, simple=far, surround=None if far or k > 2 else b.white)
    a, e = w / 2 + 0.7, d / 2 + 0.8; hh = 0.26 * w; L = math.hypot(a, hh)
    for s in (-1, 1): b.m.add([(s * a, H - 0.15, -e), (s * a, H - 0.15, e), (0, H + hh, e), (0, H + hh, -e)], [(0, 1, 2), (0, 2, 3)], roof, uv=[(-e, 0), (e, 0), (e, -L), (-e, -L)], mat="rb_shingle")
    for z in (-d / 2, d / 2): b.m.add([(-w / 2, H, z), (w / 2, H, z), (0, H + hh * 0.93, z)], [(0, 1, 2)], c, mat=wall)
    if not far:
        for s in (-1, 1):
            for z in (-e, e): b.m.use("rb_paint").bar((s * a, H - 0.2, z), (0, H + hh - 0.03, z), 0.07, b.white, 4)
        z = d / 2; b.block(0, 0, z + 1.2, w * 0.7, 0.5, 2.4, "rb_concrete", CONC); b.m.add([(-w * 0.4, 3.0, z + 2.7), (w * 0.4, 3.0, z + 2.7), (w * 0.4, 3.55, z), (-w * 0.4, 3.55, z)], [(0, 1, 2), (0, 2, 3)], roof, mat="rb_shingle")
        for x in (-w * 0.33, w * 0.33): b.block(x, 0.5, z + 2.2, 0.5, 0.9, 0.5, "rb_stone", STONE); b.m.use("rb_paint").box(x, 1.4, z + 2.2, 0.32, 1.65, 0.32, b.white, top=0.7)
        b.block(w * 0.28, H, -d * 0.15, 0.8, hh + 0.5, 0.6, "rb_brick", (0.27, 0.12, 0.075, 0))
    b.top = H + hh
    return b


def coast_front(b, G, L, i, far):
    """The street side of a beach house: a garage door in panels, a gate and a door, a lamp, house number, a strip of planting."""
    wood = (0.27, 0.165, 0.09, 0); gar = [shade(b.white, 0.9), wood, (0.10, 0.11, 0.115, 0), shade(b.white, 0.9), (0.08, 0.14, 0.17, 0)][i]; door = [(0.05, 0.15, 0.20, 0), (0.16, 0.09, 0.05, 0), (0.42, 0.16, 0.04, 0), (0.60, 0.56, 0.45, 0), (0.30, 0.05, 0.03, 0)][i]; x0 = -L / 2 + 0.6
    if far: G.box(x0, x0 + 4.8, 0.05, 2.35, 0, 0.03, "rb_siding", gar); G.box(L / 2 - 2.3, L / 2 - 1.3, 0.05, 2.2, 0, 0.06, "rb_paint", door); return
    G.box(x0 - 0.14, x0 + 4.94, 0, 2.50, 0, 0.05, "rb_paint", b.white); G.box(x0, x0 + 4.8, 0.05, 2.36, 0.05, 0.07, "rb_paint", gar)
    for r in range(4):
        for c in range(4): G.box(x0 + 0.12 + 1.19 * c, x0 + 1.11 + 1.19 * c, 0.13 + 0.57 * r, 0.58 + 0.57 * r, 0.07, 0.095, "rb_wood" if i == 1 else "rb_paint", shade(gar, 1.12))
    G.box(L / 2 - 2.42, L / 2 - 1.18, 0, 2.34, 0, 0.05, "rb_paint", b.white); G.box(L / 2 - 2.3, L / 2 - 1.3, 0.05, 2.22, 0.05, 0.08, "rb_paint", door); G.glass(L / 2 - 2.1, L / 2 - 1.5, 1.45, 2.05, 0.09, (0, 3, 0, 3, i, 0)); G.box(L / 2 - 3.2, L / 2 - 0.4, 2.55, 2.70, 0, 1.15, "rb_wood", wood, 0.5)
    for x in (x0 + 5.2, L / 2 - 0.9): G.box(x - 0.08, x + 0.08, 1.75, 2.10, 0, 0.16, "rb_paint", (0.04, 0.04, 0.042, 0))
    v, f = make_text(("22114", "8027", "19", "306", "5518")[i], 0.24, 0.03, True, "road"); b.m.add([G.p(a[0] + x0 + 6.05, a[1] + 1.55, 0.03) for a in v], f, (0.04, 0.04, 0.042, 0), mat="rb_paint")
    for k in range(int((L - 7.9) / 0.55)): from_ = x0 + 5.3 + 0.55 * k; b.m.use("rb_leafy").blob(G.p(from_, 0.35, 0.55), (0.42, 0.40 + 0.1 * (k % 2), 0.38), (0.07, 0.10, 0.035, 0.1), 1, 0.35, k); b.m.use("rb_solid")
    b.m.use("rb_metal").bar(G.p(x0 - 0.45, 0, 2.3), G.p(x0 - 0.45, 1.1, 2.3), 0.04, GALV, 4); b.m.use("rb_paint").add([G.p(x0 - 0.45 + a, 1.1 + y, 2.3 + z) for a, y, z in ((-0.11, 0, -0.25), (0.11, 0, -0.25), (0.11, 0, 0.25), (-0.11, 0, 0.25), (-0.11, 0.24, -0.25), (0.11, 0.24, -0.25), (0.11, 0.24, 0.25), (-0.11, 0.24, 0.25))], [(4, 5, 6), (4, 6, 7), (0, 1, 5), (0, 5, 4), (1, 2, 6), (1, 6, 5), (2, 3, 7), (2, 7, 6), (3, 0, 4), (3, 4, 7)], (0.12, 0.125, 0.13, 0)); b.m.use("rb_solid")


def beach_house(sh, i, far=False):
    """A house on piles between the road and the surf: closed towards the road (garage, door, high windows), glass and decks
    towards the sea (-z)."""
    w, d, n, wall, col, acc = ((11.0, 12.0, 2, "rb_siding", "#c9c4b6", "white"), (9.0, 13.0, 2, "rb_stucco", "white", "timber"), (13.0, 11.0, 2, "rb_wood", "timber_grey", "white"), (8.5, 12.0, 3, "rb_siding", "#8fa3a8", "white"), (12.0, 12.0, 1, "rb_siding", "#d8cfba", "navy"))[i]
    b = B(sh, w, d, col, acc, i + 3); b.fl = 3.0; c = b.col; f = b.faces(w, d); F = f[0][0]; dark = (0.05, 0.05, 0.052, 0)
    for j in range(n):
        y = j * 3.0
        for k, (G, L) in enumerate(f):
            if k == 0:
                if j == 0:
                    G.flat(-L / 2, L / 2, 0, 3.0, 0, wall, c); coast_front(b, G, L, i, far)
                else: b.punched(G, L, y, j, 3.4, 1.2, 2.3, 0.45, wall, c, simple=far)
            elif k == 3: G.flat(-L / 2, L / 2, y, y + 0.1, 0, wall, c); G.flat(-L / 2, L / 2, y + 2.6, y + 3.0, 0, wall, c); G.window(-L / 2, L / 2, y + 0.1, y + 2.6, 0.0, (-L / 2, 4, y, 3, 0, j), dark, 5, simple=far)
            else: b.punched(G, L, y, j, 4.4, 0.9, 2.3, 0.34, wall, c, simple=far)
        G = f[3][0]; G.box(-w / 2, w / 2, y - 0.25, y, 0, 2.6, "rb_wood", WOOD, 0.5)
        if not far: G.railing([(-w / 2 + .05, 0), (-w / 2 + .05, 2.5), (w / 2 - .05, 2.5), (w / 2 - .05, 0)], y, "glass", b.metal)
    H = n * 3.0; b.m.use("rb_wood").box(0, -0.45, -0.6, w, 0.45, d + 2.0, WOOD, open_bottom=False)
    for x in np.linspace(-w / 2 + 0.4, w / 2 - 0.4, 4):
        for z in (-d / 2 - 1.9, -d / 2 + 2.5, 0.5): b.m.bar((x, -13, z), (x, -0.3, z), 0.20, (0.16, 0.12, 0.09, 0.2), 6)
    if i in (0, 3, 4):
        a, e = w / 2 + 0.6, d / 2 + 0.8; hh = w * 0.22; L = math.hypot(a, hh)
        for s in (-1, 1): b.m.add([(s * a, H - 0.12, -e), (s * a, H - 0.12, e), (0, H + hh, e), (0, H + hh, -e)], [(0, 1, 2), (0, 2, 3)], (0.17, 0.155, 0.14, 0), uv=[(-e, 0), (e, 0), (e, -L), (-e, -L)], mat="rb_shingle")
        for z in (-d / 2, d / 2): b.m.add([(-w / 2, H, z), (w / 2, H, z), (0, H + hh * 0.93, z)], [(0, 1, 2)], c, mat=wall)
    else: b.flat_roof(w, d, H, parapet=0.5, n=0 if far else 1)
    b.m.use("rb_solid"); b.top = H
    return b


def villa(sh, i, far=False):
    """A modern house in the hills: white and wooden boxes shifted over each other, walls of glass, a terrace with a pool."""
    b = B(sh, 20, 11, "white", "timber", 7 + i, (0.05, 0.05, 0.055, 0)); m = b.m; wood = rgb((0.36, 0.23, 0.13)); s = 1 if i % 2 else -1
    b.block(0, -6, 6, 24, 5.9, 20, "rb_stone", STONE)                                       # the terrace holds the slope
    for x, y, z, w, h, d, c, mat in ((0, 0, 0, 19, 3.3, 10, b.white, "rb_stucco"), (-4 * s, 3.6, -1.2, 11, 3.1, 9, wood, "rb_wood")):
        for k, (F, L) in enumerate(b.faces(w, d, y, x, z)):
            if k == 0: F.flat(-L / 2, L / 2, h - 0.35, h, 0, mat, c); F.box(-L / 2, -L / 2 + 0.5, 0, h, -0.3, 0, mat, c); F.box(L / 2 - 2.2, L / 2, 0, h, -0.3, 0, mat, c); F.window(-L / 2 + 0.5, L / 2 - 2.2, 0.05, h - 0.35, 0.3, (-L / 2, 5, 0, 3.2, 0, k), b.metal, 5, simple=far)
            else: F.flat(-L / 2, L / 2, 0, h, 0, mat, c); [F.glass(q, q + 1.8, 0.9, 2.3, 0.02, (q - 1, 4, 0, 3, int(q), 1)) for q in np.arange(-L / 2 + 1.2, L / 2 - 2, 3.6) if k < 3]
        b.block(x, y + h, z + 0.6, w + 1.2, 0.32, d + 2.2, "rb_stucco", b.white)
    b.slab(-12, 12, 5, 16, 0.02, "rb_paving", (0.36, 0.33, 0.29, 0)); b.slab(1 * s - 5, 1 * s + 5, 8.5, 13, 0.05, "rb_paint", (0.03, 0.21, 0.26, 0.0))
    if not far: Face(m, (0, 0, 15.9), 0).railing([(-11.9, 0), (11.9, 0)], 0.0, "glass", b.metal)
    b.top = 7
    return b


def fish_shack(sh):
    """A wooden snack bar at the roadside with a deck, umbrellas and a hand-painted sign."""
    b = B(sh, 12, 6, "#7d9aa0", "white", 1); m = b.m; F, L = b.faces(12, 6)[0]; c = b.col
    for k, (G, W) in enumerate(b.faces(12, 6)):
        if k: G.flat(-W / 2, W / 2, 0, 3.0, 0, "rb_siding", c)
    F.wall(-6, 6, 0, 3.0, (-4.2, 1.8, 1.05, 2.4), 0.25, "rb_siding", c); F.window(-4.2, 1.8, 1.05, 2.4, 0.25, (-6, 6, 0, 3, 0, 0), (0.6, 0.59, 0.56, 0), 4, kind=1.0); F.box(-4.4, 2.0, 0.95, 1.05, 0, 0.45, "rb_wood", WOOD); F.awning(-4.5, 2.1, 2.75, 1.3, (0.60, 0.56, 0.46, 0), 0.5); F.box(3.2, 4.2, 0.02, 2.15, 0, 0.05, "rb_paint", (0.62, 0.60, 0.55, 0))
    m.add([(-6.5, 2.9, 3.6), (6.5, 2.9, 3.6), (6.5, 3.9, -3.5), (-6.5, 3.9, -3.5)], [(0, 1, 2), (0, 2, 3)], (0.30, 0.29, 0.27, 0), mat="rb_metal"); b.block(-1.2, 3.35, 2.6, 7.4, 1.15, 0.12, "rb_wood", (0.55, 0.50, 0.40, 0)); b.text("FISH TACOS", 0.72, (-1.2, 3.56, 2.72), (0.42, 0.06, 0.03, 0)); b.block(0, -3, 2.5, 15, 3.0, 13, "rb_wood", (0.34, 0.27, 0.19, 0))
    return b


def restroom(sh):
    b = B(sh, 9, 5, "#b9b3a2", "white", 2)
    for k, (F, W) in enumerate(b.faces(9, 5)):
        F.flat(-W / 2, W / 2, 0, 2.8, 0, "rb_brick", (0.42, 0.38, 0.31, 0))
        if k == 0: [F.box(x, x + 1.0, 0.02, 2.1, 0, 0.05, "rb_paint", (0.05, 0.13, 0.17, 0)) for x in (-3.0, 2.0)]
    hip_roof(b.m, 0, 2.8, 0, 9, 5, 1.3, (0.17, 0.155, 0.14, 0), 0.8); return b
