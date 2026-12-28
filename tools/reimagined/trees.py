"""The trees and shrubs of the Californian coast: oaks, chaparral and figs from sprigs.py; some cut from the Gravel Rally tree pack (pack_trees.py), the others built
here from the pack's twigs: redwood, Monterey cypress, blue gum, fern, dune plants. Leaves are cards with the material rb_twigs
(the colour is the leaf's own, linear; fourth channel = occlusion), their normals follow the crown. For the distance every tree
has pictures of itself from eight sides (rb_far, made by bake_far.py)."""
import json
import math
import os

import numpy as np

from flora import card as flora_card, palm, tint
from meshlib import Mesh
from sprigs import chaparral, fan_palm, fig, live_oak

PI = math.pi
ASSETS = os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "assets", "reimagined")
FIELD = {"round": (0, 0), "small": (1024, 0), "lobed": (0, 512), "narrow": (1024, 512), "juniper": (0, 1024), "palmate": (1024, 1024)}      # fields of 4 x 2 twigs, 256 px each
LONG = {"needles": [(0, 1536), (512, 1536), (0, 1792)], "straw": [(512, 1792)], "redwood": [(1024, 1536), (1024, 1792)], "fern": [(1536, 1536), (1536, 1792)]}               # 512 x 256 px each
_pack = None


def pack():
    global _pack
    if _pack is None:
        with np.load(os.path.join(ASSETS, "trees", "trees.npz"), allow_pickle=False) as q: _pack = {k: q[k] for k in q.files}
    return _pack


def normals(p, mid, up=0.35):
    n = np.asarray(p, float) - mid; n = n / np.maximum(np.linalg.norm(n, axis=-1, keepdims=True), 1e-6); n[..., 1] += up
    return n


def cut(key, cards, col, seed=0, wide=1.0, high=1.0, grow=1.0, wood=(0.15, 0.12, 0.095), vary=0.22, limbs=1.0, down=0.0):
    """A tree of the pack: `cards` of its leaf cards (made larger so that the crown stays closed), stretched to wide x high."""
    P = pack(); rng = np.random.default_rng(seed); m = Mesh("rb_bark"); S = np.array([wide, high, wide])
    v = P[key + "_card_v"].astype(float); uv = P[key + "_card_uv"].astype(float); lum = P[key + "_card_c"].astype(float) / 100; n = len(v)
    if limbs > 0:
        wv, wf = P[key + "_wood_v"].astype(float) * S, P[key + "_wood_f"].astype(int); a = np.arctan2(wv[:, 0], wv[:, 2]); q = np.stack([a * 0.35, -wv[:, 1]], 1)
        m.add(wv, wf, np.append(wood, 0.25), True, uv=q)
    k = np.sort(rng.permutation(n)[:cards]) if cards < n else np.arange(n)
    c = v.mean(1) * S; mid = c.mean(0); R = np.abs(c - mid).max(0); size = grow * min(math.sqrt(n / len(k)), 1.9) ** 0.8
    r = np.linalg.norm((c - mid) / np.maximum(R, 0.1), axis=1); occ = np.clip(0.75 - 0.85 * r, 0, 0.7) + 0.25 * np.clip((mid[1] - c[:, 1]) / R[1], 0, 1)
    p = c[k][:, None] + (v[k] - v[k].mean(1, keepdims=True)) * size; p[..., 1] -= down
    tone = rng.uniform(1 - vary, 1 + vary, (len(k), 1)); C = np.concatenate([lum[k] * np.asarray(col) * tone * (1 + rng.uniform(-0.06, 0.10, (len(k), 1)) * (1, 0, 0)), np.clip(occ[k], 0, 0.9)[:, None]], 1)
    i = np.arange(len(k)) * 4; tr = np.concatenate([np.stack([i, i + 1, i + 2], 1), np.stack([i, i + 2, i + 3], 1)])
    m.add(p.reshape(-1, 3), tr, np.repeat(C, 4, 0), True, uv=uv[k].reshape(-1, 2), mat="rb_twigs", nrm=normals(p, mid - (0, 0.3 * R[1], 0)).reshape(-1, 3))
    return m


def twig(m, kind, p, d, L, n, rng, col, occ, mid, width=None, bend=0.0):
    """One twig: from p along d, L long; `n` = roughly where its upper face looks."""
    d = np.asarray(d, float); d = d / np.linalg.norm(d); s = np.cross(d, n); s /= max(np.linalg.norm(s), 1e-6); p = np.asarray(p, float)
    if kind in LONG:
        q = LONG[kind]; x, y = q[int(rng.integers(len(q)))]; r = (x + 6, y + 4, x + 508, y + 252); w = L * 0.5 if width is None else width
    else:
        X, Y = FIELD[kind]; i = int(rng.integers(8)); x, y = X + (i % 4) * 256, Y + (i // 4) * 256; r = (x + 8, y + 26, x + 251, y + 232); w = L * 0.85 if width is None else width
    f = 1 if rng.uniform() < 0.5 else -1; a, b = p - s * w / 2 * f, p + s * w / 2 * f; e = d * L; dn = np.array([0, -bend * L, 0])
    v = np.array([a, a + e + dn, b + e + dn, b]); uv = np.array([(r[0], r[1]), (r[2], r[1]), (r[2], r[3]), (r[0], r[3])]) / 2048.0
    m.add(v, [(0, 1, 2), (0, 2, 3)], np.append(np.asarray(col) * rng.uniform(0.82, 1.2), min(occ, 0.9)), True, uv=uv, mat="rb_twigs", nrm=normals(v, mid))


# --- the species ---
def sycamore():
    return cut("plane", 620, (0.135, 0.165, 0.055), 5, 1.0, 0.85, 1.1, (0.42, 0.38, 0.31))


def pepper():
    return cut("willow", 760, (0.125, 0.165, 0.062), 6, 0.80, 0.85, 1.05, (0.20, 0.16, 0.12))


def monterey_pine():
    return cut("pine", 560, (0.062, 0.088, 0.040), 7, 1.25, 1.25, 1.25, (0.13, 0.095, 0.075))


def cypress(i):
    """A Monterey cypress on the cliffs: the trunk leans away from the wind, the foliage lies in flat dense layers. The wind
    comes from -z."""
    rng = np.random.default_rng(60 + i); m = Mesh("rb_bark"); H = (7.5, 9.5)[i]; wood = (0.27, 0.235, 0.20, 0.15); lean = (2.6, 1.7)[i]
    path = np.array([(0, -0.4, 0), (0.15, H * 0.22, 0.25 * lean), (-0.1, H * 0.45, 0.62 * lean), (0.1, H * 0.68, lean)]); m.tube(path, [0.55, 0.36, 0.28, 0.16], wood, 8, True, False); mid = np.array([0, H * 0.55, 1.2 * lean])
    for k in range(15):
        q = (k + 0.5) / 15; a = k * 2.39996 + 0.4; r = (0.7 + 2.5 * math.sin(PI * min(0.15 + 0.8 * (1 - q), 1))) * rng.uniform(0.75, 1.15); y = H * (0.52 + 0.46 * q)
        c = np.array([r * math.sin(a), y, lean * (0.45 + 0.75 * q) + r * math.cos(a) * 0.9 + 0.8]); w = rng.uniform(1.6, 2.6) * (1.05 - 0.3 * q); b = path[2] + (path[3] - path[2]) * min(q * 1.2, 1)
        m.tube([b, (b + c) / 2 - (0, 0.25, 0), c], [0.15, 0.09, 0.04], wood, 4, True, False)
        for j in range(40):
            t = j * 2.39996; u = math.sqrt((j % 26 + 0.5) / 26); o = np.array([math.sin(t) * u, 0.0, math.cos(t) * u]); p = c + o * w * 0.66 + (0, w * 0.17 * (1 - u * u) + rng.normal(0, 0.08) - 0.22 * (j % 2), 0); up = np.array([rng.normal(0, 0.45), 1, rng.normal(0, 0.45)])
            if j < 26: twig(m, "small", p - o * 0.4, o + (rng.normal(0, .3), rng.uniform(-0.1, 0.35), 0.2), rng.uniform(1.3, 1.8), up, rng, (0.050, 0.070, 0.030), 0.35 * (1 - u) + 0.15 * (j % 2), mid - (0, 3, 0), 1.35)
            else: twig(m, "juniper", p, o + (0, rng.uniform(0.0, 0.7), 0.25), rng.uniform(1.1, 1.6), up, rng, (0.066, 0.092, 0.040), 0.1, mid - (0, 3, 0), 1.15)
    return m


def redwood(i):
    """A coast redwood: a fluted reddish trunk, no branch for the first fifteen metres, then drooping ones."""
    rng = np.random.default_rng(80 + i); m = Mesh("rb_redbark"); H, r0 = ((46.0, 1.25), (38.0, 0.85), (54.0, 1.65))[i]; n = (30, 24, 36)[i]; red = (0.235, 0.140, 0.095)
    ys = np.array([-0.6, 0.0, 0.7, 1.8, 4.0, 9.0, 17.0, 28.0, H * 0.82, H]); rr = r0 * np.array([1.75, 1.60, 1.33, 1.14, 1.0, 0.90, 0.75, 0.52, 0.22, 0.03]); an = np.arange(n) / n * 2 * PI; ph = rng.uniform(0, 6, 3)
    v, c = [], []
    for y, r in zip(ys, rr):
        k = 1 + (0.10 + 0.10 * math.exp(-max(y, 0) / 2)) * np.sin(an * 5 + ph[0]) * 0.6 + 0.05 * np.sin(an * 3 + ph[1] + y * 0.05) + 0.030 * np.sin(an * (n // 3) + ph[2] + 0.12 * y); v.append(np.stack([r * k * np.sin(an), np.full(n, y), r * k * np.cos(an)], 1)); g = 0.85 + 0.3 * rng.uniform(); c.append(np.tile([*(np.array(red) * g), 0.45 if y < 0.3 else 0.12], (n, 1)))
        c[-1][:, :3] *= (1 + 0.35 * np.sin(an * 5 + ph[0]))[:, None]
    tr, uv = [], []; W = 2 * PI * r0 / n
    for a in range(len(ys) - 1):
        for k in range(n):
            p, q = a * n + k, a * n + (k + 1) % n; tr += [(p, q, q + n), (p, q + n, p + n)]; e = [(k * W, -ys[a]), ((k + 1) * W, -ys[a]), ((k + 1) * W, -ys[a + 1]), (k * W, -ys[a + 1])]; uv += [(e[0], e[1], e[2]), (e[0], e[2], e[3])]
    m.add(np.concatenate(v), tr, np.concatenate(c), True, uv=uv)
    first = (13.0, 9.0, 17.0)[i]; N = (78, 74, 84)[i]; green = (0.085, 0.120, 0.046)
    for k in range(N):
        q = (k + 0.3) / N; y = first + (H - first - 1.0) * q ** 0.9; a = k * 2.39996 + rng.normal(0, 0.2); L = (1.8 + 3.6 * math.sin(PI * min(0.25 + 0.75 * q, 1)) ** 0.8) * rng.uniform(0.8, 1.15); d = np.array([math.sin(a), 0, math.cos(a)]); r = float(np.interp(y, ys, rr)); mid = np.array([0, y - 3.5, 0])
        for j in range(4):                                                             # four sprays along a drooping bough
            t = (j + 0.2) / 4; p = d * (r + L * t) + (0, y - 0.35 * L * t * t + 0.10 * L * t, 0); s = 0 if j == 3 else (1 if j % 2 else -1) * rng.uniform(0.5, 0.9); e = np.array([math.sin(a + s), -0.28 - 0.25 * t, math.cos(a + s)])
            twig(m, "redwood", p, e, L * 0.70 * (1 - 0.25 * t), np.array([rng.normal(0, .25), 1, rng.normal(0, .25)]), rng, green, 0.45 * (1 - t) + 0.2 * (1 - q), mid, L * 0.50, 0.10)
    return m


def gum(i):
    """A blue gum: tall, a pale peeling trunk that forks, thin foliage hanging from the ends of the limbs."""
    rng = np.random.default_rng(95 + i); m = Mesh("rb_bark"); H = (21.0, 16.0)[i]; pale = (0.36, 0.315, 0.26, 0.1); top = np.array([0.6, H * 0.62, 0.3]); m.tube([(0, -0.4, 0), (0.1, H * 0.2, 0), (0.2, H * 0.4, 0.15), top], [0.48, 0.34, 0.28, 0.2], pale, 9, True, False); mid = np.array([0, H * 0.6, 0])
    for k in range(15):
        q = (k + 0.5) / 15; a = k * 2.39996; r = H * 0.19 * math.sin(PI * (0.25 + 0.7 * (1 - q))) * rng.uniform(0.7, 1.15); y = H * (0.42 + 0.56 * q); c = np.array([r * math.sin(a) + 0.4, y, r * math.cos(a) + 0.2]); b = np.array([0.2, 0, 0.1]) + (0, min(y * 0.72, top[1]), 0)
        m.tube([b, (b + c) / 2 + (0, 0.5, 0), c], [0.16, 0.10, 0.04], pale, 4, True, False); w = H * 0.095 * rng.uniform(0.8, 1.25)
        for j in range(54):
            t = j * 2.39996; h = 1 - 1.7 * (j + 0.5) / 54; u = math.sqrt(1 - h * h); o = np.array([math.sin(t) * u, h, math.cos(t) * u]); twig(m, "narrow", c + o * w * rng.uniform(0.5, 1.0), o * 0.45 + (rng.normal(0, .3), -0.75, rng.normal(0, .3)), rng.uniform(0.62, 0.95), o + rng.normal(0, .3, 3), rng, (0.105, 0.130, 0.070), 0.30 * (0.5 - 0.5 * h), mid)
    return m


def fern(seed, n=9):
    """A sword fern."""
    rng = np.random.default_rng(seed); m = Mesh("rb_twigs")
    for k in range(n):
        a = k * 2.39996 + rng.normal(0, 0.2); up = rng.uniform(0.75, 1.15); L = rng.uniform(0.75, 1.15); d = np.array([math.sin(a), 0, math.cos(a)]); s = np.array([d[2], 0, -d[0]]) * 0.13; x, y = LONG["fern"][k % 2]; v, uv, tr = [], [], []; p = np.array([0, 0.02, 0]) + d * 0.05
        for j in range(4):
            t = j / 3; v += [p - s, p + s]; uv += [((x + 6 + 500 * t) / 2048, (y + 20) / 2048), ((x + 6 + 500 * t) / 2048, (y + 236) / 2048)]; g = up - 1.25 * t; p = p + (d * math.cos(g) + (0, math.sin(g), 0)) * L / 3
            if j: b = 2 * j; tr += [(b - 2, b - 1, b + 1), (b - 2, b + 1, b)]
        c = np.repeat([[0.095, 0.145, 0.045, 0.0]], 8, 0) * rng.uniform(0.8, 1.2); c[:, 3] = np.repeat([0.7, 0.3, 0.05, 0.0], 2); m.add(v, tr, c, True, uv=uv, nrm=normals(np.array(v), np.array([0, -0.6, 0])))
    return m


def grass(seed, col, w=0.8, h=0.55, n=3, bend=0.25):
    """A tuft of dry grass with its ears."""
    rng = np.random.default_rng(seed); m = Mesh()
    for i in range(n):
        a = i * PI / n + rng.uniform(-0.3, 0.3); x = np.array([math.cos(a), 0, math.sin(a)]) * w / 2; b = np.array([math.sin(a), 0, -math.cos(a)]) * bend * h * rng.uniform(-1, 1); up = np.array([0, h * rng.uniform(0.85, 1.1), 0]) + b; k = rng.uniform(0.85, 1.15)
        m.add([-x - (0, .05, 0), x - (0, .05, 0), x * 1.12 + up, -x * 1.12 + up], [(0, 1, 2), (0, 2, 3)], np.array([[*(np.array(col) * 0.75 * k), 0.4]] * 2 + [[*(np.array(col) * k), 0]] * 2), uv=np.array([(516, 1794), (516, 2046), (1022, 2046), (1022, 1794)]) / 2048.0, mat="rb_twigs", nrm=[(0, 1, 0)] * 4)
    return m


def ice_plant(seed, bloom=True):
    """A mat of ice plant, 3 m wide: green and wine-red fingers, a few magenta flowers."""
    rng = np.random.default_rng(seed); m = Mesh()
    for i in range(46):
        r = 1.5 * math.sqrt((i + 0.5) / 46); a = i * 2.39996; p = np.array([r * math.sin(a), 0.03 + 0.10 * (1 - r / 1.6) + rng.uniform(0, 0.05), r * math.cos(a) * 0.75]); red = rng.uniform() < 0.3
        flora_card(m, "pine", p, (rng.normal(0, .35), 1, rng.normal(0, .35)), (0, 1, 0), rng.uniform(0.6, 0.85), rng, np.array([1.9, 0.95, 0.9] if red else [1.35, 1.45, 0.85]) * rng.uniform(0.85, 1.15), 0.15)
    if bloom:
        for i in range(7): r = 1.2 * math.sqrt(rng.uniform()); a = rng.uniform(0, 6.28); flora_card(m, "blossom", (r * math.sin(a), 0.17, r * math.cos(a) * 0.75), (rng.normal(0, .3), 1, rng.normal(0, .3)), (0, 1, 0), 0.34, rng, (0.95, 1.25, 1.1), 0.0)
    return m


# --- the far pictures ---
# shape: (its field in the first of the eight parts of far_diff.webp: x, y, w, h; how it is made)
def shapes():
    q = {}; tall, square = 0, 0

    def add(name, make, wide):
        nonlocal tall, square
        if wide: q[name] = ((tall, 0, wide, 512), make); tall += wide
        else: q[name] = ((square % 8 * 256, 512 + square // 8 * 256, 256, 256), make); square += 1
    for i in range(3): add(f"redwood_{i}", lambda i=i: redwood(i), 256)
    for i, h in enumerate(PALMS): add(f"palm_fan_{i}", lambda i=i, h=h: fan_palm(h, 10 * i + 3), 128)
    for i in range(2): add(f"gum_{i}", lambda i=i: gum(i), 256)
    for i in range(3): add(f"oak_{i}", lambda i=i: live_oak(i), False)
    for i in range(5): add(f"scrub_{i}", lambda i=i: chaparral(i), False)
    for i in range(2): add(f"cypress_{i}", lambda i=i: cypress(i), False)
    for i in range(2): add(f"street_{i}", lambda i=i: fig(i), False)
    add("sycamore", sycamore, False); add("pepper", pepper, False); add("pine", monterey_pine, False); add("palm_date_0", lambda: palm("date", 7.4, 14), False)
    return q


PALMS = (15.0, 18.5, 22.0, 25.5)
SUN_ELEV = 40.0                  # degrees: the height of the sun the shadow pictures are drawn for (look.sun_elev)
SUN_W = 128                      # px of a shadow picture
_far = None


def sun_field(index, side):
    """Row and column of a tree's shadow picture in far_sun.webp (2048 x 2048), by its place among shapes()."""
    n = index * 8 + side; return n // 16 * SUN_W, n % 16 * SUN_W


def measures(name):
    global _far
    if _far is None: _far = json.load(open(os.path.join(ASSETS, "far", "far.json"), encoding="utf-8"))
    return _far[name]


def far(name):
    """The card a shape's far pictures are shown on (src/reimagined/shaders/far.gdshader turns it); measures from far.json."""
    q = measures(name); x, y, w, h = q["field"]; R, y0, y1 = q["half"], q["low"], q["high"]
    return Mesh("rb_far").add([(-R, y0, 0), (R, y0, 0), (R, y1, 0), (-R, y1, 0)], [(0, 1, 2), (0, 2, 3)], (0.5, 0.5, 0.5, 0.0), True, uv=np.array([(x + 1, y + h - 1), (x + w - 1, y + h - 1), (x + w - 1, y + 1), (x + 1, y + 1)]) / 4096.0, nrm=[(0, 0, 1)] * 4)


def sun(name):
    """The card that throws its shadow there (sunshade.gdshader stands it square to the light): x, y = its place on the card, z = the height of its middle."""
    q = measures(name); r, c = sun_field(q["index"], 0); R, (mid, H) = q["half"], q["sun"]; e = 0.5
    return Mesh("rb_sunshade").add([(-R, -H, mid), (R, -H, mid), (R, H, mid), (-R, H, mid)], [(0, 1, 2), (0, 2, 3)], (0.5, 0.5, 0.5, 0.0), True, uv=np.array([(c + e, r + SUN_W - e), (c + SUN_W - e, r + SUN_W - e), (c + SUN_W - e, r + e), (c + e, r + e)]) / 2048.0, nrm=[(0, 0, 1)] * 4)


def mid(m):
    """The same plant with every bent card of sprigs.Crown (8 triangles) as a flat one (2) at its mean depth: for the middle distance and for all
    shadows. Anything else stays."""
    from meshlib import MATS
    v, f, c, s = m.arrays()
    if "rb_sprig" not in MATS or not (m.k[0] == MATS.index("rb_sprig")).any(): return m
    k = m.k[0] == MATS.index("rb_sprig"); i = np.flatnonzero(k); assert len(i) % 8 == 0; i = i.reshape(-1, 8); P = v[f]
    pick = [(i[:, 0], 0), (i[:, 2], 1), (i[:, 6], 2), (i[:, 5], 2)]; corner = lambda A: np.stack([A[t, e] for t, e in pick], 1); n = len(i); tr = (np.arange(n)[:, None, None] * 4 + np.array([(0, 1, 2), (0, 2, 3)])[None]).reshape(-1, 3)
    out = Mesh(); keep = ~k
    if keep.any(): u, inv = np.unique(f[keep], return_inverse=True); out.v.append(v[u]); out.f.append(inv.reshape(-1, 3)); out.c.append(c[keep]); out.s.append(s[keep]); out.u.append(m.u[0][keep]); out.k.append(m.k[0][keep]); out.g.append(m.g[0][keep]); out.n = len(u)
    q = corner(P); q = q + (P[i[:, 0], 2] - q.mean(1))[:, None] * 0.5                       # half way from the plane of the corners to the top of the bend
    out.add(q.reshape(-1, 3), tr, corner(c).reshape(-1, 4), True, uv=corner(m.u[0]).reshape(-1, 2), mat="rb_sprig", nrm=corner(m.g[0]).reshape(-1, 3)); return out
