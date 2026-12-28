"""Plants of the Rebuilt look, made of cards cut from the atlas assets/rebuilt/flora (tools/rebuilt/bake_flora.py):
palms, clipped hedges, bushes, trees, grass. Colours here are tints (1 = as painted), the fourth channel is occlusion.
Every plant stands on y = 0 and has a near version and, where it pays, a far one."""
import math

import numpy as np

from meshlib import Mesh, rot_axis

PI = math.pi
FLORA = {"frond": (0, 0, 2048, 512), "frond_old": (0, 512, 2048, 512), "fan": (0, 1024, 512, 512), "fan_dead": (512, 1024, 512, 512), "laurel": (1024, 1024, 512, 512),
         "small": (1536, 1024, 512, 512), "blossom": (0, 1536, 512, 512), "olive": (512, 1536, 512, 512), "pine": (1024, 1536, 512, 512), "grass": (1536, 1536, 512, 512)}


def cell(name, u, v):
    """Atlas coordinates of (u, v) in a cell, v down; a few texels stay clear of the border."""
    x, y, w, h = FLORA[name]; u, v = np.clip(np.asarray(u, float), 0.004, 0.996), np.clip(np.asarray(v, float), 0.006, 0.994)
    return np.stack([(x + u * w) / 2048, (y + v * h) / 2048], -1)


def tint(r, g=None, b=None, occ=0.0):
    return np.array([r, r if g is None else g, r if b is None else b, occ], float)


def frond(m, p, az, up, L, sag, rng, old, segs, width=0.33, fold=0.42, col=(1, 1, 1)):
    """A feather frond from p: `up` = its angle above the level at the start, `sag` = how far it bends down (rad)."""
    d = np.array([math.sin(az), 0, math.cos(az)]); side = np.array([d[2], 0, -d[0]]); roll = rng.normal(0, 0.22); v, uv, c, nn = [], [], [], []
    q = np.array(p, float); ang = up
    for k in range(segs + 1):
        t = k / segs; f = d * math.cos(ang) + np.array([0, math.sin(ang), 0]); n = np.cross(f, side); n = n if n[1] > 0 or abs(ang) > 1.3 else -n
        s = side * math.cos(roll) + n * math.sin(roll); n2 = np.cross(f, s); n2 = n2 if np.dot(n2, n) > 0 else -n2; w = L * width * 0.5
        for e in (-1, 0, 1): v.append(q + s * e * w * math.cos(fold) - n2 * abs(e) * w * math.sin(fold)); nn.append(n2 * 0.75 + s * e * 0.45 + (0, 0.35, 0)); uv.append((t, 0.5 + 0.5 * e))
        occ = 0.72 * (1 - t) ** 1.5; c += [np.append(np.array(col) * (0.88 + 0.2 * t), occ)] * 3
        q = q + f * (L / segs); ang -= sag / segs * (0.45 + 1.1 * t)
    tr = [x for k in range(segs) for a in (k * 3, k * 3 + 1) for x in ((a, a + 1, a + 4), (a, a + 4, a + 3))]; uv = np.array(uv)
    m.add(v, tr, np.array(c), True, uv=cell("frond_old" if old else "frond", uv[:, 0], uv[:, 1]), mat="rb_flora", nrm=nn)


def fan_leaf(m, p, az, up, stalk, size, rng, dead=False, col=(1, 1, 1), occ=0.0):
    """A fan leaf: the stalk goes out at `up`, the blade hangs from its end."""
    d = np.array([math.sin(az), 0, math.cos(az)]); side = np.array([d[2], 0, -d[0]]); f = d * math.cos(up) + np.array([0, math.sin(up), 0]); b = up - rng.uniform(0.25, 0.6)
    g = d * math.cos(b) + np.array([0, math.sin(b), 0]); e = d * math.cos(b - 0.9) + np.array([0, math.sin(b - 0.9), 0]); hub = np.asarray(p) + f * stalk; w = size * 0.5
    rows = [(np.asarray(p, float), 0.10, 1.0, 0), (hub, 1.0, 0.60, 0.0), (hub + g * size * 0.33, 1.0, 0.28, 0.10), (hub + g * size * 0.33 + e * size * 0.27, 1.0, 0.0, 0.22)]
    v, uv, nn = [], [], []; n = np.cross(side, g); n = n if n[1] > 0 else -n
    for q, k, t, drop in rows:
        for s in (-1, 0, 1): v.append(q + side * s * w * k - n * abs(s) * w * (0.22 + drop)); uv.append((0.5 + 0.5 * s * k, t)); nn.append(n + side * s * 0.5 + (0, 0.3, 0))
    tr = [x for r in range(3) for a in (r * 3, r * 3 + 1) for x in ((a, a + 1, a + 4), (a, a + 4, a + 3))]; uv = np.array(uv)
    c = np.tile(np.append(col, occ), (12, 1)); c[:3, 3] = max(occ, 0.75); c[3:6, 3] = max(occ, 0.35)
    m.add(v, tr, c, True, uv=cell("fan_dead" if dead else "fan", uv[:, 0], uv[:, 1]), mat="rb_flora", nrm=nn)


def trunk(m, h, lean, r0, r1, sides, seed, flare=0.35, n=9, col=(1, 1, 1)):
    t = np.linspace(0, 1, n); rng = np.random.default_rng(seed); a = rng.uniform(0, 6.28)
    p = np.stack([math.cos(a) * (lean * t ** 1.7 + 0.10 * np.sin(t * 5)), h * t - 0.15 * (t == 0), math.sin(a) * (lean * t ** 1.7) + 0.08 * np.sin(t * 6 + 1)], 1)
    r = r0 + (r1 - r0) * t ** 0.7 + flare * r0 * np.exp(-t * h / 0.35)
    m.tube(p, r, np.array([tint(*(np.array(col) * (0.92 + 0.12 * math.sin(i * 2.3))), occ=0.45 if i == 0 else (0.35 if i == n - 1 else 0.0)) for i in range(n)]), sides, True, False)
    return p[-1], (p[-1] - p[-2]) / np.linalg.norm(p[-1] - p[-2])


def palm(kind, h, seed, far=False):
    """'royal': slim grey trunk, green shaft, arching feathers; 'date': stout, a dense globe of feathers; 'fan': very
    slim, a ball of fans over a skirt of dead leaves."""
    rng = np.random.default_rng(seed); m = Mesh("rb_palm_bark"); sides = 6 if far else 14; lean = rng.uniform(0.2, 1.0) * h * 0.07
    if kind == "royal":
        top, d = trunk(m, h, lean, 0.20, 0.135, sides, seed, 0.5, 5 if far else 10, (0.30, 0.28, 0.25))
        m.tube([top - d * 0.02, top + d * 0.6, top + d * 1.25], [0.15, 0.16, 0.07], tint(0.55, 0.66, 0.36, 0.25), sides, True, False, mat="rb_leafy"); top = top + d * 1.0
        n = 14 if far else 25
        for i in range(n):
            q = (i + 0.5) / n; old = q > 0.72; g = rng.uniform(0.9, 1.1); up = 1.22 - 1.55 * q + rng.normal(0, 0.10)
            frond(m, top, i * 2.39996 + rng.normal(0, 0.12), up, (3.3 + 1.2 * math.sin(PI * min(q + 0.2, 1))) * rng.uniform(0.88, 1.10), 1.55 + 0.45 * q + rng.uniform(-0.15, 0.3), rng, old, 4 if far else 8, 0.40 if far else 0.31,
                  0.45, np.array([1.06, 0.98, 0.80] if old else [0.95 + 0.1 * (1 - q), 1.0, 0.95]) * g)
    elif kind == "date":
        top, d = trunk(m, h, lean * 0.4, 0.40, 0.36, sides, seed, 0.25, 4 if far else 8, (0.175, 0.145, 0.118))
        m.tube([top - d * 0.5, top + d * 0.25, top + d * 0.75], [0.37, 0.56, 0.25], tint(0.155, 0.125, 0.085, 0.45), sides, True, True)
        n = 28 if far else 58
        for i in range(n):
            q = (i + 0.5) / n; old = q > 0.8; g = rng.uniform(0.88, 1.1); up = 1.4 - 1.95 * q ** 0.9 + rng.normal(0, 0.09)
            frond(m, top + d * (0.55 - 0.5 * q), i * 2.39996 + rng.normal(0, 0.15), up, 3.7 * rng.uniform(0.9, 1.1), 1.10 + 0.35 * q + rng.uniform(-0.1, 0.2), rng, old, 3 if far else 6, 0.31 if far else 0.23, 0.50,
                  np.array([1.0, 0.90, 0.72] if old else [0.92, 0.96, 0.94]) * g)
        if not far:
            for i in range(26):                                                     # stubs of cut fronds
                a = i * 2.39996; y = -0.15 - 0.9 * i / 26; b = top + d * y; o = np.array([math.sin(a), 0.75, math.cos(a)]); m.tube([b + o * (0.33, 0, 0.33), b + o * (0.62, 0.42, 0.62)], [0.075, 0.05], tint(0.145, 0.115, 0.080, 0.3), 4, False, True)
    else:
        top, d = trunk(m, h, lean, 0.185, 0.115, sides, seed, 0.7, 5 if far else 11, (0.20, 0.17, 0.14)); n = 20 if far else 42
        for i in range(n):
            q = (i + 0.5) / n; g = rng.uniform(0.88, 1.1)
            fan_leaf(m, top + d * (0.35 - 0.3 * q), i * 2.39996, 1.45 - 1.95 * q + rng.normal(0, 0.2), rng.uniform(0.8, 1.35), rng.uniform(1.15, 1.5) * (1.25 if far else 1), rng, False, np.array([0.95, 0.80, 0.62] if q > 0.8 else [0.80, 0.80, 0.82]) * g, 0.2 * q)
        k = 14 if far else 30
        for i in range(k):
            q = (i + 0.5) / k; fan_leaf(m, top - d * (0.1 + 1.5 * q), i * 2.39996, -0.75 - 0.5 * rng.uniform(), 0.28, 1.15, rng, True, tint(rng.uniform(0.7, 1.0))[:3], 0.35)
    return m


# --- bushes and trees: cards on the skin of lumps, a dark core inside ---
def shell(m, name, at, r, n, size, rng, col=(1, 1, 1), low=-0.35, core=0.72, vary=0.14):
    """n cards on an ellipsoid (radii r) about `at`, facing outwards; normals point away from the middle."""
    at, r = np.asarray(at, float), np.broadcast_to(r, (3,)).astype(float)
    if core:
        k = Mesh("rb_leafy"); k.blob(at, r * core, np.append(np.array([0.10, 0.13, 0.05]) * np.array(col), 0.5), 1, 0.12, 3, under=0.5); m.merge(k)
    for i in range(n):
        y = 1 - (1 - low) * (i + 0.5) / n; q = math.sqrt(max(1 - y * y, 0)); a = i * 2.39996 + rng.normal(0, 0.2); o = np.array([q * math.sin(a), y, q * math.cos(a)])
        card(m, name, at + o * r * rng.uniform(0.86, 1.04), o + rng.normal(0, 0.28, 3), o, size * rng.uniform(0.8, 1.2), rng, np.array(col) * rng.uniform(1 - vary, 1 + vary), 0.42 * (1 - (y + 1) / 2) ** 1.0)


def card(m, name, p, face, nrm, size, rng, col, occ, spin=None):
    face = np.asarray(face, float); face = face / np.linalg.norm(face); ref = np.array([0, 1.0, 0]) if abs(face[1]) < 0.9 else np.array([1.0, 0, 0])
    x = np.cross(ref, face); x /= np.linalg.norm(x); y = np.cross(face, x); s = rng.uniform(0, 2 * PI) if spin is None else spin; a, b = x * math.cos(s) + y * math.sin(s), y * math.cos(s) - x * math.sin(s); h = size / 2
    n = np.asarray(nrm, float) + (0, 0.25, 0); v = [p - a * h - b * h, p + a * h - b * h, p + a * h + b * h, p - a * h + b * h]
    m.add(v, [(0, 1, 2), (0, 2, 3)], np.append(np.clip(col, 0, 2), occ), True, uv=cell(name, [0, 1, 1, 0], [1, 1, 0, 0]), mat="rb_flora", nrm=[n] * 4)


def hedge(L=2.0, h=0.85, d=0.75, name="laurel", seed=0, col=(0.82, 0.86, 0.80)):
    """A clipped hedge of length L along x."""
    rng = np.random.default_rng(seed); m = Mesh("rb_leafy"); m.box(0, 0, 0, L, h - 0.07, d - 0.14, (0.030, 0.042, 0.014, 0.55)); s = 0.36
    for face, w, hh, at in (((0, 0, 1), L, h, lambda u, v: (u, v, d / 2 - 0.05)), ((0, 0, -1), L, h, lambda u, v: (u, v, -d / 2 + 0.05)), ((0, 1, 0), L, d, lambda u, v: (u, h - 0.05, v - d / 2)), ((1, 0, 0), d, h, lambda u, v: (L / 2 + 0.03, v, u)), ((-1, 0, 0), d, h, lambda u, v: (-L / 2 - 0.03, v, u))):
        nx, ny = int(round(w / (0.185 if abs(face[0]) < 1 else 0.25))), max(int(round(hh / 0.19)), 2)
        for i in range(nx):
            for j in range(ny):
                u = ((i + 0.5) / nx - 0.5) * w + rng.normal(0, 0.05); v = (j + 0.5) / ny * hh * (0.94 if face[1] == 0 else 1); p = np.array(at(u, v)) + rng.normal(0, 0.018, 3)
                card(m, name, p, np.array(face) + rng.normal(0, 0.20, 3), face, s * rng.uniform(0.85, 1.1), rng, np.array(col) * rng.uniform(0.86, 1.12), 0.55 * (1 - v / h) ** 1.5 if face[1] == 0 else 0.0)
    return m


def bush(name, r, h, n, seed, col=(1, 1, 1), size=0.6, lumps=3):
    rng = np.random.default_rng(seed); m = Mesh()
    for i in range(lumps):
        a = i / lumps * 2 * PI + rng.uniform(0, 1); k = 0.0 if lumps == 1 else 0.42 * r
        shell(m, name, (k * math.sin(a), h * 0.46 * rng.uniform(0.85, 1.05), k * math.cos(a)), (r * 0.66 if lumps > 1 else r, h * 0.52, r * 0.66 if lumps > 1 else r), n // lumps, size, rng, col, -0.6)
    return m


def blossom_bush(seed, r=1.0, h=1.3):
    """Bougainvillea: green below, blossom where the light is."""
    rng = np.random.default_rng(seed); m = Mesh(); shell(m, "small", (0, h * 0.5, 0), (r * 0.9, h * 0.5, r * 0.9), 26, 0.62, rng, (0.85, 0.9, 0.85), -0.8)
    for i in range(20):
        y = rng.uniform(-0.2, 0.98); a = rng.uniform(0, 2 * PI); q = math.sqrt(1 - y * y); o = np.array([q * math.sin(a), y, q * math.cos(a)])
        card(m, "blossom", (0, h * 0.5, 0) + o * (r, h * 0.55, r) * 0.98, o + rng.normal(0, 0.3, 3), o, rng.uniform(0.45, 0.75), rng, (np.array([0.86, 1.30, 0.98]) * rng.uniform(0.8, 1.05)), 0.0)
    return m


def cloud(m, name, at, r, n, size, rng, col, mid, low=-0.8, vary=0.08):
    """n cards strewn through an ellipsoid, most of them near its skin, turned every way: foliage one can look into. Normals
    point away from `mid` (the middle of the crown), the inside is darker."""
    at, r, mid = np.asarray(at, float), np.broadcast_to(r, (3,)).astype(float), np.asarray(mid, float)
    for i in range(n):
        y = 1 - (1 - low) * (i + 0.5) / n; q = math.sqrt(max(1 - y * y, 0)); a = i * 2.39996 + rng.normal(0, 0.3); o = np.array([q * math.sin(a), y, q * math.cos(a)]); t = 1.0 - 0.62 * rng.uniform() ** 1.5
        p = at + o * r * t; away = (p - mid) / np.linalg.norm(p - mid) * 0.6 + o * 0.6; under = 0.5 - 0.5 * o[1] * t
        card(m, name, p, o * 0.55 + rng.normal(0, 0.55, 3), away, size * rng.uniform(0.75, 1.25), rng, np.array(col) * rng.uniform(1 - vary, 1 + vary) * np.array([1 + rng.uniform(-0.05, 0.10), 1, 1]), min(1.0 * (1 - t) + 0.45 * under ** 1.5, 0.9))


def tree(kind, seed, far=False):
    """Umbrella pine, cypress, olive, broadleaf: a trunk, limbs, foliage in clouds of cards (far away: around dark lumps)."""
    rng = np.random.default_rng(seed); m = Mesh("rb_palm_bark"); bark = tint(0.46, 0.43, 0.39, 0.1); f = 0.45 if far else 1.0; s = 1.45 if far else 1.0
    if kind == "cypress":
        m.tube([(0, 0, 0), (0, 1.2, 0)], [0.16, 0.13], bark, 5, True, False)
        for i in range(5): y = 0.6 + i * 1.95; r = [0.75, 1.0, 0.95, 0.72, 0.40][i]; shell(m, "pine", (0, y + 1.0, 0), (r, 1.7, r), int(30 * f), 0.95 * s, rng, (0.60, 0.66, 0.60), -0.9, 0.8)
        return m
    if kind == "pine":
        red = tint(0.62, 0.47, 0.38, 0.1); m.tube([(0, 0, 0), (0.25, 2.6, 0.1), (0.1, 5.0, 0.35), (0.3, 6.9, 0.2)], [0.36, 0.27, 0.22, 0.15], red, 4 if far else 8, True, False); col = (0.80, 0.84, 0.74)
        if far:
            for i in range(3): a = i * 2.39996 + 0.6; shell(m, "pine", (1.7 * math.sin(a), 7.7, 1.7 * math.cos(a)), (2.5, 1.5, 2.5), 25, 1.95, rng, (0.92, 0.88, 0.70), -0.55)
            return m
        for i in range(11):
            a = i * 2.39996; r = 0.4 if i == 0 else rng.uniform(2.0, 3.5); p = np.array([r * math.sin(a), 7.5 + (0.85 if i == 0 else 0.55 - 0.13 * r + rng.uniform(-0.2, 0.35)), r * math.cos(a)]); w = rng.uniform(1.15, 1.75)
            m.tube([(0.2, 5.2, 0.3), (0.55 * p[0], 6.5, 0.55 * p[2]), p - (0, 0.3, 0)], [0.12, 0.08, 0.04], shade_(red, 0.35), 4, True, False)
            cloud(m, "pine", p, (w, w * 0.52, w), 44, 0.82, rng, col, (0, 5.0, 0), -0.6)
        return m
    name, h, R, col, limbs, n, size = {"olive": ("olive", 2.0, 1.6, (0.95, 0.96, 0.92), 7, 62, 0.52), "broad": ("small", 3.1, 2.5, (0.84, 0.88, 0.80), 11, 64, 0.60), "ficus": ("laurel", 2.7, 2.2, (0.78, 0.84, 0.76), 10, 68, 0.52)}[kind]
    m.tube([(0, 0, 0), (0.1, h * 0.6, 0.05), (0, h, 0)], [0.17, 0.125, 0.11], bark, 4 if far else 7, True, False)
    if far:
        for i in range(3): a = i * 2.39996; q = 0.55 if i else 0.15; shell(m, name, (q * R * math.sin(a), h + R * (0.9 if i == 0 else 0.55), q * R * math.cos(a)), R * 0.92 * np.array([1, 0.8, 1]), 21, size * 2.6, rng, col, -0.7)
        return m
    mid = np.array([0, h + R * 0.35, 0])
    for i in range(limbs):
        q = (i + 0.5) / limbs; a = i * 2.39996 + rng.normal(0, 0.2); e = 1.25 - 1.45 * q; k = rng.uniform(0.62, 0.92); p = mid + np.array([math.cos(e) * math.sin(a), math.sin(e) * 0.85 + 0.12, math.cos(e) * math.cos(a)]) * R * k; w = R * rng.uniform(0.38, 0.56)
        m.tube([(0, h * 0.75, 0), (p + (0, h, 0)) * 0.5 - (0, 0.15 * R, 0), p], [0.12, 0.08, 0.03], shade_(bark, 0.3), 4, True, False); cloud(m, name, p, (w, w * 0.82, w), n, size, rng, col, mid - (0, R * 0.3, 0))
    return m


def far_wood(seed):
    """A tree of the woods on the hills, only ever seen from far away: lumps of one dark tone."""
    rng = np.random.default_rng(seed); m = Mesh("rb_leafy")
    for i in range(3):
        a = i * 2.2; r = rng.uniform(1.7, 2.4); m.blob((1.3 * math.sin(a), 3.0 + rng.uniform(-0.6, 1.0), 1.3 * math.cos(a)), (r, r * 0.95, r), np.array([0.052, 0.058, 0.026, 0.1]) * rng.uniform(0.85, 1.15), 1, 0.3, seed + i, under=0.45)
    return m


def shade_(c, occ):
    c = np.array(c, float); c[3] = occ
    return c


def tuft(seed, w=0.55, h=0.26, n=2):
    rng = np.random.default_rng(seed); m = Mesh()
    for i in range(n):
        a = i * PI / n + rng.uniform(-0.3, 0.3); x = np.array([math.cos(a), 0, math.sin(a)]) * w / 2; up = np.array([0, h, 0])
        m.add([-x, x, x + up, -x + up], [(0, 1, 2), (0, 2, 3)], np.array([[0.9, 0.9, 0.9, 0.55]] * 2 + [[1, 1, 1, 0]] * 2), uv=cell("grass", [0, 1, 1, 0], [1, 1, 0.02, 0.02]), mat="rb_flora", nrm=[(0, 1, 0)] * 4)
    return m
