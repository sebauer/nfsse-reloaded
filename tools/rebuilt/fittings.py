"""Street and beach furniture of the Rebuilt look, with real materials (data/rebuilt/surfaces.json). Stands on y = 0, front +z;
colours are linear."""
import math

import numpy as np

from flora import blossom_bush, bush, card, hedge, tint
from meshlib import Mesh

PI = math.pi
GRAPHITE, STEEL, STONE, WOOD, CONC = (0.045, 0.048, 0.052, 0.0), (0.33, 0.335, 0.34, 0.0), (0.37, 0.345, 0.30, 0.0), (0.235, 0.172, 0.115, 0.0), (0.335, 0.322, 0.295, 0.0)
CREAM, NAVY, TEAL, SANDY = (0.74, 0.69, 0.58, 0.0), (0.035, 0.065, 0.13, 0.0), (0.05, 0.22, 0.24, 0.0), (0.55, 0.43, 0.28, 0.0)


def lamp(h=8.2, double=True):
    """A slender mast with flat LED heads."""
    m = Mesh("rb_metal"); m.revolve([(0.17, 0), (0.17, 0.02), (0.13, 0.06), (0.105, 0.9), (0.095, 0.95), (0.055, h)], GRAPHITE, 10, True)
    for s in ((1, -1) if double else (1,)):
        m.tube([(0, h - 0.25, 0), (0, h - 0.02, s * 0.45), (0, h + 0.06, s * 1.25)], [0.045, 0.04, 0.035], GRAPHITE, 6, True, False); m.box(0, h + 0.03, s * 1.55, 0.26, 0.07, 0.85, GRAPHITE, open_bottom=False)
        m.box(0, h + 0.022, s * 1.58, 0.18, 0.01, 0.6, (0.75, 0.75, 0.70, 0.2), open_bottom=False)
    return m


def path_lamp():
    m = Mesh("rb_metal"); m.revolve([(0.13, 0), (0.10, 0.05), (0.05, 0.1), (0.042, 4.0)], GRAPHITE, 8, True); m.revolve([(0.05, 3.95), (0.13, 4.0), (0.15, 4.45)], (0.70, 0.70, 0.66, 0.0), 10, True); m.revolve([(0.15, 4.45), (0.30, 4.47), (0.28, 4.54), (0.02, 4.62)], GRAPHITE, 12, True)
    return m


def bench(L=1.9):
    m = Mesh("rb_wood")
    for i in range(5): m.box(0, 0.42, -0.20 + i * 0.105, L, 0.035, 0.09, WOOD, open_bottom=False)
    for i in range(4): y = 0.53 + i * 0.105; m.box(0, y, -0.285 - i * 0.030, L, 0.088, 0.032, WOOD, open_bottom=False)
    m.use("rb_metal")
    for x in (-L * 0.38, L * 0.38):
        for a, b in (((x, 0, 0.20), (x, 0.41, 0.17)), ((x, 0, -0.30), (x, 0.41, -0.24)), ((x, 0.40, 0.22), (x, 0.40, -0.27)), ((x, 0.40, -0.27), (x, 0.94, -0.42))): m.bar(a, b, 0.024, GRAPHITE)
    return m


def bin_():
    m = Mesh("rb_wood"); n = 14
    for i in range(n): a = i / n * 2 * PI; m.box(0.235 * math.sin(a), 0.08, 0.235 * math.cos(a), 0.085, 0.74, 0.022, WOOD, yaw=a)
    m.use("rb_metal").revolve([(0.22, 0), (0.22, 0.86), (0.265, 0.86), (0.265, 0.90), (0.15, 0.93), (0.13, 0.80)], GRAPHITE, 14, True)
    return m


def bollard():
    m = Mesh("rb_metal"); m.revolve([(0.07, 0), (0.07, 0.85), (0.075, 0.86), (0.075, 0.92), (0.0, 0.95)], GRAPHITE, 10, True)
    return m


def parasol(col, r=1.35, h=2.35, sides=8):
    """An umbrella: eight taut panels between ribs, a valance, a vent on top."""
    m = Mesh("rb_fabric"); an = np.arange(sides * 2) / (sides * 2) * 2 * PI; R = np.where(np.arange(sides * 2) % 2 == 0, r, r * 0.925); dy = np.where(np.arange(sides * 2) % 2 == 0, 0.0, 0.035)
    ring = lambda k, y, w: np.stack([R * k * np.sin(an), y + dy * w, R * k * np.cos(an)], 1); n = sides * 2; rows = [ring(0.0, h + 0.46, 0), ring(0.5, h + 0.27, 0.6), ring(1.0, h, 1.0), ring(1.01, h - 0.17, 1.0)]
    v = np.concatenate(rows); i = np.arange(n); j = (i + 1) % n; tr = np.concatenate([np.concatenate([np.stack([k * n + i, (k + 1) * n + i, (k + 1) * n + j], 1), np.stack([k * n + i, (k + 1) * n + j, k * n + j], 1)]) for k in range(3)])
    m.add(v, tr, col); m.revolve([(r * 0.26, h + 0.42), (0.02, h + 0.60)], col, 8)
    m.use("rb_paint").bar((0, 0, 0), (0, h + 0.66, 0), 0.026, (0.62, 0.60, 0.55, 0.0), 6)
    for k in range(sides): a = k / sides * 2 * PI; m.add([(0, h + 0.40, 0), (r * math.sin(a), h - 0.02, r * math.cos(a)), (r * math.sin(a), h - 0.05, r * math.cos(a)), (0, h + 0.36, 0)], [(0, 1, 2), (0, 2, 3)], (0.5, 0.48, 0.44, 0.4), mat="rb_paint")
    return m


def lounger(col, back=0.55):
    m = Mesh("rb_paint"); fr = (0.70, 0.68, 0.63, 0.0)
    for x in (-0.31, 0.31):
        m.box(x, 0.28, -0.05, 0.04, 0.05, 1.95, fr, open_bottom=False)
        for z in (-0.8, 0.75): m.box(x, 0, z, 0.04, 0.28, 0.05, fr)
    m.use("rb_fabric"); s, c = math.sin(back), math.cos(back)
    m.add([(-0.29, 0.34, 0.92), (0.29, 0.34, 0.92), (0.29, 0.36, -0.25), (-0.29, 0.36, -0.25), (0.29, 0.36 + 0.72 * s, -0.25 - 0.72 * c), (-0.29, 0.36 + 0.72 * s, -0.25 - 0.72 * c)], [(0, 1, 2), (0, 2, 3), (3, 2, 4), (3, 4, 5)], col)
    m.add([(-0.29, 0.34, 0.92), (0.29, 0.34, 0.92), (0.29, 0.28, 0.92), (-0.29, 0.28, 0.92)], [(0, 1, 2), (0, 2, 3)], col)
    for x in (-0.29, 0.29): m.add([(x, 0.34, 0.92), (x, 0.36, -0.25), (x, 0.29, -0.25), (x, 0.28, 0.92)], [(0, 1, 2), (0, 2, 3)], col)
    return m


def beach_set(canopy, cushion):
    """Two loungers in the shade of an umbrella, a small table between them."""
    m = parasol(canopy); m.merge(lounger(cushion), (-0.75, 0, 0.1)); m.merge(lounger(cushion, 0.30), (0.75, 0, 0.2)); m.use("rb_paint").box(0.0, 0.0, 0.35, 0.34, 0.36, 0.34, (0.66, 0.63, 0.56, 0.0))
    return m


def table_set(canopy=None):
    """A bistro table with four chairs, with or without an umbrella."""
    m = parasol(canopy, 1.6, 2.45) if canopy is not None else Mesh(); m.use("rb_metal"); m.revolve([(0.24, 0), (0.24, 0.02), (0.03, 0.05), (0.03, 0.72)], GRAPHITE, 10); m.revolve([(0.42, 0.71), (0.42, 0.74), (0.0, 0.74)], (0.60, 0.57, 0.50, 0.0), 14)
    for k in range(4):
        a = k * PI / 2 + 0.35; c = Mesh("rb_wood"); c.box(0, 0.43, 0, 0.42, 0.035, 0.42, WOOD, open_bottom=False); c.box(0, 0.60, -0.21, 0.42, 0.26, 0.03, WOOD, open_bottom=False)
        c.use("rb_metal")
        for x in (-0.19, 0.19): c.bar((x, 0, 0.19), (x, 0.43, 0.19), 0.013, GRAPHITE, 3); c.bar((x, 0, -0.24), (x, 0.86, -0.21), 0.013, GRAPHITE, 3)
        m.merge(c, (0.85 * math.sin(a), 0, 0.85 * math.cos(a)), a + PI)
    return m


def planter(L=6.0, w=1.7, h=0.45, seed=0, flowers=True):
    """A raised bed with a stone rim to sit on, along x; its plants are set separately but for the hedge along the back."""
    m = Mesh("rb_stone"); t = 0.32
    for z in (-w / 2 + t / 2, w / 2 - t / 2): m.box(0, 0, z, L, h, t, STONE)
    for x in (-L / 2 + t / 2, L / 2 - t / 2): m.box(x, 0, 0, t, h, w - 2 * t, STONE)
    m.use("rb_mulch").add([(-L / 2 + t, h - 0.07, -w / 2 + t), (L / 2 - t, h - 0.07, -w / 2 + t), (L / 2 - t, h - 0.07, w / 2 - t), (-L / 2 + t, h - 0.07, w / 2 - t)], [(0, 1, 2), (0, 2, 3)], (0.85, 0.85, 0.85, 0.35))
    return m


def bed_plants(L, w, seed, flowers=True):
    """What grows in a bed L x w: low bushes in groups, blossom here and there."""
    rng = np.random.default_rng(seed); m = Mesh(); x = -L / 2 + 0.45
    while x < L / 2 - 0.35:
        k = rng.uniform(); r = rng.uniform(0.42, 0.62); z = rng.uniform(-0.15, 0.15) * w
        if flowers and k < 0.34: m.merge(blossom_bush(int(rng.integers(1e6)), r, rng.uniform(0.7, 1.0)), (x, 0, z))
        elif k < 0.70: m.merge(bush("laurel", r, rng.uniform(0.55, 0.85), 22, int(rng.integers(1e6)), (0.80, 0.86, 0.78), 0.5, 1), (x, 0, z))
        else: m.merge(bush("olive", r, rng.uniform(0.5, 0.8), 22, int(rng.integers(1e6)), (1.0, 1.0, 0.95), 0.5, 1), (x, 0, z))
        x += r * 1.35
    return m


def guard_tower():
    """A lifeguard tower of the southern beaches: a pale blue hut on posts, windows all round, a ramp on the land side."""
    m = Mesh("rb_wood"); b, w = (0.30, 0.44, 0.52, 0.0), (0.70, 0.70, 0.67, 0.0)
    for x in (-1.35, 1.35):
        for z in (-1.2, 1.2): m.bar((x, -0.6, z), (x, 1.75, z), 0.09, b, 4)
        m.bar((x, 0.1, -1.2), (x, 1.6, 1.2), 0.05, b, 4)
    m.box(0, 1.75, 0, 4.4, 0.14, 4.2, b, open_bottom=False); m.use("rb_siding"); m.box(0, 1.89, -0.2, 2.7, 1.0, 2.5, b); m.box(0, 3.55, -0.2, 2.7, 0.35, 2.5, b)
    for x in (-1.3, -0.45, 0.45, 1.3):
        for z in (-1.4, 1.0): m.box(x, 2.89, z, 0.12, 0.66, 0.12, b)
    m.use("rb_glass").box(0, 2.89, -0.2, 2.55, 0.66, 2.35, (0.8, 0.85, 0.85, 0.5)); m.use("rb_paint").box(0, 3.90, -0.1, 3.7, 0.12, 3.6, w, open_bottom=False)
    for x in (-2.1, 2.1):
        for y in (2.35, 2.75): m.bar((x, y, -2.0), (x, y, 2.0), 0.03, w, 4)
        for z in (-2.0, 0, 2.0): m.box(x, 1.85, z, 0.07, 0.95, 0.07, w)
    m.use("rb_wood").add([(-0.6, 1.85, -2.1), (0.6, 1.85, -2.1), (0.6, -0.1, -6.6), (-0.6, -0.1, -6.6)], [(0, 1, 2), (0, 2, 3)], b)
    for x in (-0.6, 0.6): m.use("rb_paint").bar((x, 2.75, -2.1), (x, 0.8, -6.6), 0.03, w, 4)
    m.bar((1.6, 3.9, 1.4), (1.6, 6.2, 1.4), 0.03, w, 4); m.use("rb_fabric").add([(1.6, 6.1, 1.4), (1.6, 5.5, 1.4), (2.6, 5.75, 1.5)], [(0, 1, 2)], (0.60, 0.36, 0.03, 0))
    return m


def towel(i):
    m = Mesh("rb_fabric"); c = ((0.08, 0.25, 0.32, 0), (0.55, 0.20, 0.10, 0), (0.55, 0.50, 0.38, 0))[i]; m.box(0, 0.02, 0, 0.85, 0.02, 1.8, c, open_bottom=False)
    m.box(1.2, 0.02, 0.1, 0.85, 0.02, 1.8, (0.60, 0.58, 0.52, 0), yaw=0.15, open_bottom=False); m.box(0.7, 0.0, -1.2, 0.5, 0.34, 0.32, (0.05, 0.15, 0.28, 0))
    return m


def camp(col, i):
    """A family's place on the beach: an umbrella pushed into the sand, towels, a cool box."""
    m = Mesh(); m.merge(parasol(col, 1.05, 1.9), basis=np.array([[1, 0.16, 0], [-0.16, 1, 0], [0, 0, 1]])); m.merge(towel(i % 3), (-0.2, 0, 0.3), 0.4 * i)
    return m


def surfboard(i):
    """A board leaning against something behind it (-z)."""
    m = Mesh("rb_paint"); c = ((0.68, 0.63, 0.50, 0), (0.10, 0.28, 0.32, 0), (0.60, 0.22, 0.06, 0))[i]; L = 2.6; n = 9; v = []
    for k in range(n):
        t = k / (n - 1); w = 0.27 * math.sin(PI * (0.06 + 0.88 * t)) ** 0.6; y, z = 0.05 + L * t * 0.94, 0.62 - 0.68 * t; v += [(-w, y, z), (0, y, z + 0.04), (w, y, z)]
    tr = [q for k in range(n - 1) for a in (3 * k, 3 * k + 1) for q in ((a, a + 1, a + 4), (a, a + 4, a + 3))]; m.add(v, tr, c, True); m.add([(x * 0.12, y, z + 0.012) for x, y, z in v], tr, (0.12, 0.08, 0.05, 0))
    return m


def picnic():
    m = Mesh("rb_wood"); w = (0.33, 0.25, 0.17, 0)
    for i in range(5): m.box(0, 0.73, -0.32 + 0.16 * i, 1.9, 0.045, 0.145, w, open_bottom=False)
    for z in (-0.72, 0.72): m.box(0, 0.43, z, 1.9, 0.045, 0.27, w, open_bottom=False)
    for x in (-0.65, 0.65): m.bar((x, 0, -0.75), (x, 0.73, -0.2), 0.045, w); m.bar((x, 0, 0.75), (x, 0.73, 0.2), 0.045, w); m.bar((x, 0.40, -0.8), (x, 0.40, 0.8), 0.045, w)
    return m


def pot():
    m = Mesh("rb_concrete"); m.revolve([(0.30, 0), (0.42, 0.6), (0.36, 0.6), (0.34, 0.5)], CONC, 12, True); m.merge(bush("laurel", 0.40, 0.7, 20, 4, (0.8, 0.86, 0.78), 0.4, 1), (0, 0.48, 0))
    return m


def shelter():
    """A bus shelter: glass walls, a flat roof, a bench, a panel with a timetable."""
    m = Mesh("rb_metal"); L, D, H = 4.4, 1.5, 2.45
    for x in (-L / 2, -L / 6, L / 6, L / 2): m.box(x, 0, -D / 2, 0.07, H, 0.07, GRAPHITE)
    for x in (-L / 2, L / 2): m.box(x, 0, D / 2 - 0.25, 0.07, H, 0.07, GRAPHITE)
    m.box(0, H, 0.08, L + 0.4, 0.13, D + 0.5, GRAPHITE, open_bottom=False); m.box(0, H - 0.015, 0.08, L - 0.3, 0.02, 0.10, (0.75, 0.74, 0.68, 0.1), open_bottom=False)
    pane = (0.60, 0.72, 0.70, 0.0); m.add([(-L / 2, 0.25, -D / 2), (L / 2, 0.25, -D / 2), (L / 2, 2.25, -D / 2), (-L / 2, 2.25, -D / 2)], [(0, 1, 2), (0, 2, 3)], pane, mat="rb_pane")
    m.add([(-L / 2, 0.25, -D / 2), (-L / 2, 0.25, D / 2 - 0.25), (-L / 2, 2.25, D / 2 - 0.25), (-L / 2, 2.25, -D / 2)], [(0, 1, 2), (0, 2, 3)], pane, mat="rb_pane")
    m.box(L / 2, 0.25, -0.10, 0.12, 1.95, 1.15, GRAPHITE, open_bottom=False)
    for s in (-1, 1): m.box(L / 2 + s * 0.062, 0.36, -0.10, 0.006, 1.73, 0.98, (0.10, 0.22, 0.27, 0.0), open_bottom=False); m.box(L / 2 + s * 0.066, 1.50, -0.10, 0.006, 0.40, 0.80, (0.62, 0.55, 0.40, 0.0), open_bottom=False)
    m.use("rb_wood")
    for i in range(3): m.box(-0.35, 0.44, -0.52 + i * 0.13, 3.0, 0.04, 0.11, WOOD, open_bottom=False)
    m.use("rb_metal")
    for x in (-1.6, 0.9): m.box(x, 0, -0.42, 0.05, 0.44, 0.30, GRAPHITE)
    return m


def signal_head(m, x, y, z):
    m.use("rb_paint").box(x, y, z, 0.28, 0.86, 0.20, (0.03, 0.03, 0.032, 0.0), open_bottom=False)
    for i, c in enumerate(((0.05, 0.42, 0.20, 0), (0.10, 0.06, 0.01, 0), (0.10, 0.01, 0.01, 0))):
        cy = y + 0.15 + i * 0.28; an = np.linspace(0, 2 * PI, 13)[:-1]; m.add([(x, cy, z + 0.105)] + [(x + 0.095 * math.cos(a), cy + 0.095 * math.sin(a), z + 0.105) for a in an], [(0, 1 + k, 1 + (k + 1) % 12) for k in range(12)], c)
        m.tube([(x - 0.12, cy + 0.02, z + 0.17), (x - 0.08, cy + 0.11, z + 0.18), (x + 0.08, cy + 0.11, z + 0.18), (x + 0.12, cy + 0.02, z + 0.17)], [0.018] * 4, (0.03, 0.03, 0.032, 0.0), 4, True, False)
    m.use("rb_metal")


def signal():
    """A traffic light beside the road (its lamps look along +z), with a lamp for walkers."""
    m = Mesh("rb_metal"); m.revolve([(0.11, 0), (0.11, 0.03), (0.075, 0.08), (0.06, 3.5), (0.0, 3.52)], GRAPHITE, 10, True); signal_head(m, 0.0, 2.55, 0.17); m.use("rb_paint").box(0.17, 2.1, 0, 0.2, 0.44, 0.24, (0.03, 0.03, 0.032, 0.0), open_bottom=False); m.box(0, 1.0, 0.09, 0.11, 0.18, 0.07, (0.55, 0.42, 0.08, 0.0), open_bottom=False)
    return m


def crossing_sign():
    """The blue square with a white triangle at a zebra crossing."""
    m = Mesh("rb_metal"); m.bar((0, 0, 0), (0, 2.95, 0), 0.032, STEEL, 8); m.use("rb_paint").box(0, 2.25, 0.035, 0.62, 0.62, 0.012, (0.02, 0.09, 0.33, 0.0), open_bottom=False)
    m.add([(-0.24, 2.33, 0.0425), (0.24, 2.33, 0.0425), (0, 2.78, 0.0425)], [(0, 1, 2)], (0.70, 0.70, 0.68, 0.0)); m.bar((0, 2.40, 0.046), (0, 2.62, 0.046), 0.018, (0.02, 0.02, 0.02, 0.0), 4)
    return m


def flagpole(col, h=9.0):
    m = Mesh("rb_metal"); m.revolve([(0.09, 0), (0.06, 0.05), (0.028, h), (0.05, h + 0.04), (0.0, h + 0.10)], (0.62, 0.62, 0.61, 0.0), 8, True); m.use("rb_fabric"); n = 9; v, c = [], []
    for i in range(n):
        t = i / (n - 1); x = 0.04 + 2.0 * t; z = 0.16 * math.sin(t * 6.5) * t ** 0.5
        for y in (h - 0.15 - 0.10 * t, h - 1.45 - 0.22 * t): v.append((x, y, z)); c.append(col)
    m.add(v, [q for i in range(n - 1) for q in ((2 * i, 2 * i + 1, 2 * i + 3), (2 * i, 2 * i + 3, 2 * i + 2))], np.array(c), True)
    return m


def volleyball():
    """A beach volleyball court: two posts, a net, the lines."""
    m = Mesh("rb_wood"); W = 4.6
    for x in (-W, W): m.bar((x, -0.3, 0), (x, 2.55, 0), 0.06, (0.45, 0.36, 0.26, 0.0), 6)
    m.use("rb_fabric")
    for y in (1.45, 2.38): m.box(0, y, 0, 2 * W, 0.06, 0.012, (0.70, 0.68, 0.62, 0.0), open_bottom=False)
    for i in range(1, 6): m.box(0, 1.45 + i * 0.155, 0, 2 * W, 0.007, 0.007, (0.05, 0.05, 0.05, 0.0), open_bottom=False)
    for i in range(47): m.box(-W + 0.2 + i * 0.195, 1.45, 0, 0.007, 0.95, 0.007, (0.05, 0.05, 0.05, 0.0))
    for x in (-4.0, 4.0): m.box(x, 0.012, 0, 0.05, 0.012, 16, (0.05, 0.13, 0.30, 0.0))
    for z in (-8.0, 8.0): m.box(0, 0.012, z, 8.0, 0.012, 0.05, (0.05, 0.13, 0.30, 0.0))
    return m
