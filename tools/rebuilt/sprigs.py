"""Plants put together from sprigs of photoscanned shrubs (bake_sprigs.py, assets/rebuilt/sprigs): every card carries hundreds of real,
small leaves, so a crown has the fine grain, the gaps and the dark inside of a real one at a few thousand triangles. Used for the live
oaks, the chaparral, the clipped figs and hedges of the town and the dry grass. The colour of a card is a factor on the picture,
the fourth channel the occlusion: how little of the sky its place in the crown sees, worked out from the crown itself (shut_in)."""
import json
import math
import os

import numpy as np

from meshlib import Mesh

PI = math.pi
ASSETS = os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "assets", "rebuilt")
_meta = None


def meta():
    global _meta
    if _meta is None: _meta = json.load(open(os.path.join(ASSETS, "sprigs", "sprigs.json"), encoding="utf-8"))
    return _meta


def cell(name, i):
    """Atlas corners (u0, v0, u1, v1) of a cell, v down."""
    q = meta(); x, y = q["sprigs"][name]["cells"][i][:2]; c = q["cell"]; w, h = q["size"]
    return (x * c + 3) / w, (y * c + 3) / h, (x * c + c - 3) / w, (y * c + c - 3) / h


def views(name, kind):
    """The cells of a sprig seen from the side (s) or from outside (f)."""
    q = [i for i, c in enumerate(meta()["sprigs"][name]["cells"]) if c[2] == kind]; return q or list(range(len(meta()["sprigs"][name]["cells"])))


def unit(a): a = np.asarray(a, float); return a / max(np.linalg.norm(a), 1e-9)


def shut_in(p, at, size, dense=1.0):
    """For every point of `at` 0 (open) ... 1 (deep inside): the share of the sky the cards at `p` hide, by marching through their density."""
    s = max(size * 0.6, 0.12); lo = np.minimum(p.min(0), at.min(0)) - 2 * s; q = np.floor((p - lo) / s).astype(int); n = np.maximum(q.max(0), np.floor((at.max(0) - lo) / s).astype(int)) + 3; g = np.zeros(n); np.add.at(g, tuple(q.T), 1.0)
    dirs = [unit((math.sin(k * 2.39996) * math.sqrt(1 - y * y), y, math.cos(k * 2.39996) * math.sqrt(1 - y * y))) for k, y in enumerate(np.linspace(0.97, -0.25, 18))]; w = np.array([0.35 + max(d[1], 0) for d in dirs]); see = np.zeros(len(at))
    for d, k in zip(dirs, w):
        t = np.zeros(len(at))
        for i in range(1, 9):
            c = np.floor((at + d * s * i - lo) / s).astype(int); ok = ((c >= 0) & (c < n)).all(1); t[ok] += g[tuple(c[ok].T)]
        see += k * np.exp(-0.16 * dense * t)
    return 1 - see / w.sum()


class Crown:
    """Collects cards, then shades them as a whole."""

    def __init__(self, seed):
        self.rng = np.random.default_rng(seed); self.q = []

    def add(self, name, kind, p, out, size, col=(1, 1, 1), lean=0.35):
        r = self.rng; out = unit(out); c = views(name, kind); c = c[int(r.integers(len(c)))]
        if kind == "s": up = unit(out + r.normal(0, lean, 3)); side = unit(np.cross(up, unit(r.normal(0, 1, 3)))); at = np.asarray(p, float) + up * size * 0.5
        else: n = unit(out + r.normal(0, lean, 3)); a = r.uniform(0, 2 * PI); t = unit(np.cross((0.013, 1, 0.02), n)); b = np.cross(n, t); up = b * math.cos(a) + t * math.sin(a); side = np.cross(up, n); at = np.asarray(p, float)
        self.q.append((name, c, at, up, side * (1 if r.uniform() < 0.5 else -1), size, np.asarray(col, float) * r.uniform(0.90, 1.10) * (1 + r.uniform(-0.04, 0.05, 3)), out))

    def leaf(self, name, i, hub, up, face, size, col, out):
        """A single leaf of the fan palm: its hub at `hub`, the blade along `up`, its upper side towards `face`."""
        up = unit(up); side = unit(np.cross(up, unit(face))); self.q.append((name, i, np.asarray(hub, float) + up * 0.42 * size / 2, up, side, size, np.asarray(col, float) * self.rng.uniform(0.86, 1.14), unit(out)))

    def mesh(self, m, mid, dense=1.0, dome=0.75, floor=None):
        """Into `m`; the light falls on the cards as on a crown round `mid`, mixed (`dome`) with the way each card grows."""
        V, U, G, C = [], [], [], []
        for name, c, p, up, side, size, col, out in self.q:
            u0, v0, u1, v1 = cell(name, c); n = np.cross(side, up); n = n if n @ out > 0 else -n; h = size * 0.5
            for y in (-1, 0, 1):
                for x in (-1, 0, 1):
                    q = p + side * x * h + up * y * h - n * (x * x + 0.6 * y * y) * h * 0.20; V.append(q); U.append((u0 + (u1 - u0) * (x * 0.5 + 0.5), v1 + (v0 - v1) * (y * 0.5 + 0.5))); C.append(col)
                    G.append(unit(unit(q - mid) * dome + unit(out + side * x * 0.5 + up * y * 0.4) * (1 - dome) + (0, 0.15, 0)))
        V = np.array(V); at = np.array([q[2] for q in self.q]); occ = shut_in(at, V, float(np.median([q[5] for q in self.q])), dense); lo, hi = np.percentile(occ, 5), np.percentile(occ, 96); occ = np.clip((occ - lo) / max(hi - lo, 1e-3), 0, 1)
        if floor is not None: occ = np.maximum(occ, np.clip(0.75 - (V[:, 1] - floor) / 0.7, 0, 0.75))
        i = (np.arange(len(self.q)) * 9)[:, None, None]; tr = np.array([t for r in (0, 1) for a in (r * 3, r * 3 + 1) for t in ((a, a + 1, a + 4), (a, a + 4, a + 3))])
        m.add(V, (i + tr[None]).reshape(-1, 3), np.concatenate([np.array(C), occ[:, None]], 1), True, uv=np.array(U), mat="rb_sprig", nrm=np.array(G))
        return m


def ball(k, n):
    """The k-th of n points spread evenly over a sphere."""
    y = 1 - 2 * (k + 0.5) / n; r = math.sqrt(1 - y * y); a = k * 2.39996; return np.array([math.sin(a) * r, y, math.cos(a) * r])


def limb(m, a, b, r0, r1, rng, col, bend=0.18, n=6, sides=7):
    """A crooked limb from a to b."""
    a, b = np.asarray(a, float), np.asarray(b, float); L = np.linalg.norm(b - a); t = np.linspace(0, 1, n + 1); w = rng.normal(0, 1, (n + 1, 3)); w = (w + np.roll(w, 1, 0) + np.roll(w, -1, 0)) / 3 * np.sin(PI * t)[:, None] * L * bend; p = a + (b - a) * t[:, None] + w + np.array([0, 1, 0]) * (np.sin(PI * t) * L * 0.06)[:, None]
    m.tube(p, r0 + (r1 - r0) * t ** 0.8, col, sides, True, False, mat="rb_bark"); return p


def live_oak(i):
    """Coast live oak: a short trunk that forks low, crooked limbs, a wide dark dome of separate clouds of leaves down to head height."""
    rng = np.random.default_rng(500 + i); m = Mesh("rb_bark"); W, H = ((5.6, 6.6), (6.8, 7.6), (4.3, 5.4))[i]; wood = (0.155, 0.135, 0.115, 0.25); fork = np.array([rng.normal(0, 0.3), H * 0.20, rng.normal(0, 0.3)])
    limb(m, (0, -0.5, 0), fork, 0.42 * W / 5, 0.33 * W / 5, rng, wood, 0.10, 4, 10); C = Crown(520 + i); n = (30, 36, 24)[i]; mid = np.array([0, H * 0.30, 0])
    for k in range(n):
        q = (k + 0.5) / n; a = k * 2.39996 + rng.normal(0, 0.25); u = math.sqrt(q) * rng.uniform(0.86, 1.06); r = W * u * 0.80; y = H * (0.86 * math.sqrt(max(1 - (u * 0.92) ** 2, 0)) + 0.10) - 0.8; y = max(y, H * 0.30) * rng.uniform(0.90, 1.08); c = np.array([r * math.sin(a), y, r * math.cos(a)]); R = (0.95 + 0.55 * (1 - q)) * W / 5.6 * rng.uniform(0.85, 1.2); tone = rng.uniform(0.84, 1.14)
        if k % 2 == 0: limb(m, fork, c - (0, R * 0.3, 0), 0.17 * W / 5, 0.035, rng, wood, 0.16, 5, 5)
        N = int(62 * (R / 1.2) ** 1.3)
        for j in range(N):
            o = ball(j, N) + rng.normal(0, 0.12, 3)
            if o[1] < -0.55: continue
            e = c + o * R * np.array([1.12, 0.72, 1.12]) * rng.uniform(0.70, 1.05); out = unit(o * 0.8 + unit(c - mid) * 0.5); kind = "s" if rng.uniform() < 0.38 else "f"
            C.add("oak", kind, e - (out * 0.25 if kind == "s" else 0), out, rng.uniform(0.62, 0.98), np.array([1.12, 0.96, 1.02]) * tone)
    return C.mesh(m, mid, 0.8)


SHRUBS = [                                      # name, size across / high, clouds, cards each, colour, sprigs
    ("chamise", 1.45, 1.55, 6, 24, (1.05, 1.12, 0.95), (("chamise", 1.0),)), ("toyon", 1.7, 2.1, 7, 24, (1.15, 0.88, 1.05), (("oak", 0.6), ("chamise", 0.4))),
    ("sage", 1.05, 1.0, 5, 18, (2.1, 1.9, 2.35), (("sage", 0.8), ("bare", 0.2))), ("buckwheat", 0.85, 0.65, 4, 17, (3.2, 2.6, 2.6), (("rooibos", 0.65), ("bare", 0.35))),
    ("mat", 2.0, 0.85, 8, 17, (1.35, 1.40, 1.15), (("chamise", 0.75), ("toyon", 0.25)))]


def chaparral(i):
    """0 chamise, 1 toyon and scrub oak, 2 sagebrush, 3 dry buckwheat, 4 a low mat."""
    _, W, H, n, N, col, mix = SHRUBS[i]; C = Crown(560 + i); rng = C.rng; m = Mesh("rb_sprig"); names, w = zip(*mix)
    for k in range(n):
        q = (k + 0.35) / n; a = k * 2.39996 + rng.normal(0, 0.3); r = W * 0.62 * math.sqrt(q); R = W * 0.52 * (1 - 0.35 * q) * rng.uniform(0.8, 1.15); hh = H * (1 - 0.55 * q) * rng.uniform(0.85, 1.12); c = np.array([r * math.sin(a), hh * 0.45, r * math.cos(a)]); tone = rng.uniform(0.80, 1.18)
        for j in range(N):
            o = ball(j, N) + rng.normal(0, 0.13, 3)
            if c[1] + o[1] * hh * 0.55 < 0.10: o[1] = abs(o[1]) * 0.3
            e = c + o * (R, hh * 0.55, R) * rng.uniform(0.62, 1.0); out = unit(o * (1, 0.8, 1) + (0, 0.45, 0) + 0.4 * unit(c + (0, 0.2, 0))); name = names[int(rng.choice(len(names), p=np.array(w) / sum(w)))]; kind = "s" if rng.uniform() < 0.5 else "f"; s = rng.uniform(0.62, 0.92) * min(W / 1.2, 1.15)
            C.add(name, kind, e - (out * s * 0.35 if kind == "s" else 0), out, s, np.asarray(col) * tone * ((0.72, 1.16, 0.80) if i == 1 and name == "chamise" else 1.0))
    return C.mesh(m, np.array([0, -0.2, 0]), 0.75, 0.5, 0.0)


def fig(i):
    """The pavements' round, clipped ficus on a bare trunk."""
    rng = np.random.default_rng(590 + i); m = Mesh("rb_bark"); H, R = ((6.4, 2.5), (5.6, 2.1))[i]; wood = (0.27, 0.245, 0.215, 0.2); top = np.array([0.1, H - 1.75 * R, 0.0]); limb(m, (0, -0.2, 0), top, 0.17, 0.13, rng, wood, 0.04, 4, 8); C = Crown(595 + i); mid = np.array([0, H - R, 0])
    for k in range(9): limb(m, top, mid + ball(k, 9) * R * 0.75, 0.07, 0.02, rng, wood, 0.12, 3, 4)
    N = 330
    for k in range(N):
        o = ball(k, N) + rng.normal(0, 0.06, 3); lump = 1 + 0.10 * math.sin(o[0] * 5 + i) * math.sin(o[1] * 4 + 1) * math.cos(o[2] * 5); s = rng.uniform(0.75, 1.05); inner = 0.72 if k % 4 == 0 else rng.uniform(0.86, 1.0)
        C.add("laurel" if i == 0 or k % 3 else "oak", "f" if k % 3 else "s", mid + o * (R, R * 0.86, R) * lump * inner - (o * s * 0.4 if k % 3 == 0 else 0), unit(o), s, (0.78, 0.95, 0.95))
    return C.mesh(m, mid, 1.0, 0.8)


def fan_palm(h, seed, lean=None, skirt=None):
    """Washingtonia: a very slim trunk, a small ball of stiff fans whose tips hang, a short skirt of dead leaves under it."""
    from flora import tint, trunk
    rng = np.random.default_rng(seed); m = Mesh("rb_palm_bark"); own = rng.uniform(0.2, 1.0) * h * 0.07; top, d = trunk(m, h, own if lean is None else lean, 0.185, 0.125, 14, seed, 0.9, 14, (0.185, 0.160, 0.135)); C = Crown(seed + 400); n = 46; top = top + d * 0.1
    for i in range(n):
        q = (i + 0.5) / n; az = i * 2.39996 + rng.normal(0, 0.12); el = 1.40 - 2.15 * q ** 0.95 + rng.normal(0, 0.12); o = np.array([math.sin(az), 0, math.cos(az)]); f = o * math.cos(el) + np.array([0, math.sin(el), 0]); L = rng.uniform(0.62, 0.95) * (0.8 + 0.3 * q); base = top + d * (0.30 - 0.45 * q); hub = base + f * L - np.array([0, 0.10 * L * L, 0]); b = el - rng.uniform(0.15, 0.45) - 0.25 * q
        up = o * math.cos(b) + np.array([0, math.sin(b), 0]); face = np.array([0, math.cos(b), 0]) - o * math.sin(b); s = rng.uniform(1.45, 1.80); cellno = 3 if q > 0.86 else (int(rng.choice([0, 0, 1])) if q < 0.45 else int(rng.choice([0, 1, 1, 2]))); m.tube([base, (base + hub) / 2 + (0, 0.05, 0), hub], [0.030, 0.022, 0.016], tint(0.13, 0.14, 0.05, 0.3), 4, True, False)
        C.leaf("fan", cellno, hub, up, face, s, (1.45, 1.32, 1.30) if q < 0.8 else (1.15, 0.98, 0.9), f + (0, 0.35, 0))
    k = int(rng.integers(26, 44)); deep = rng.uniform(0.7, 2.2); deep = deep if skirt is None else skirt
    for i in range(k):
        q = (i + 0.5) / k; az = i * 2.39996 + rng.normal(0, 0.2); o = np.array([math.sin(az), 0, math.cos(az)]); hang = rng.uniform(0.10, 0.45) * (1.2 - 0.5 * q); up = o * math.sin(hang) - np.array([0, math.cos(hang), 0]); hub = top - d * (0.12 + deep * q) + o * (0.30 - 0.10 * q); C.leaf("fandead", int(rng.integers(2)), hub, up, o + (0, 0.3, 0), rng.uniform(0.95, 1.35), np.array([0.80, 0.74, 0.70]) * (1 - 0.35 * q), o)
    return C.mesh(m, top - (0, 0.9, 0), 1.0, 0.45)


def bed(L, w, seed, flowers=True):
    """What grows in a raised bed: clipped low shrubs with gaps, a flowering mat that hangs over the edge."""
    C = Crown(seed); r = C.rng; m = Mesh("rb_sprig"); x = -L / 2 + 0.3; k = 0
    while x < L / 2 - 0.2:
        R = r.uniform(0.30, 0.50); h = r.uniform(0.35, 0.70); z0 = r.uniform(-0.18, 0.18) * w; kind = ("laurel", "sage", "toyon")[int(r.integers(3))]; col = {"laurel": (0.85, 1.0, 1.0), "sage": (1.8, 1.7, 1.9), "toyon": (0.9, 1.0, 0.9)}[kind]; n = 22
        for j in range(n): o = ball(j, n); o[1] = abs(o[1]) if o[1] > -0.3 else 0.1; C.add(kind, "f" if j % 3 else "s", (x + o[0] * R, 0.05 + h * 0.5 + o[1] * h * 0.5, z0 + o[2] * R * 0.9), o + (0, 0.4, 0), r.uniform(0.36, 0.55), col)
        x += R * 1.5; k += 1
    if flowers:
        for j in range(int(L * 9)): a = r.uniform(-L / 2, L / 2); z = r.uniform(-0.5, 0.5) * w; C.add("bloom", "f", (a, r.uniform(0.10, 0.30), z), (r.normal(0, 0.3), 1, z / w * 1.4), r.uniform(0.32, 0.46), (0.95, 0.90, 0.88))
    return C.mesh(m, np.array([0, -0.4, 0]), 0.6, 0.4, 0.0)


def turf(seed):
    """A handful of mown lawn, half a metre across."""
    m = straw(seed, "turf", 0.62, 0.52, 3, (0.95, 0.86, 0.95), 0.7); return m


def hedge(i, L=2.0, w=0.80, h=0.95):
    """A length of clipped hedge along x: leaves all round a dark core, a little uneven where the shears went."""
    C = Crown(610 + i); r = C.rng; m = Mesh("rb_leafy"); m.box(0, 0, 0, L, h - 0.16, w - 0.24, (0.012, 0.016, 0.006, 0.8))
    for x in np.arange(-L / 2, L / 2, 0.21):
        for y in np.arange(0.14, h + 0.02, 0.21):
            for sg in (-1, 1): C.add("laurel" if r.uniform() < 0.7 else "oak", "f" if r.uniform() < 0.7 else "s", (x + r.uniform(0, 0.2), y - 0.05, sg * (w / 2 - 0.06 + r.normal(0, 0.025))), (r.normal(0, 0.15), 0.25, sg), r.uniform(0.34, 0.48), (0.80, 1.0, 0.95), 0.25)
        for z in np.arange(-w / 2 + 0.1, w / 2, 0.21): C.add("laurel" if r.uniform() < 0.7 else "oak", "f", (x + r.uniform(0, 0.2), h - 0.04 + r.normal(0, 0.03), z), (r.normal(0, 0.15), 1, r.normal(0, 0.15)), r.uniform(0.34, 0.48), (0.95, 1.08, 0.95), 0.25)
    return C.mesh(m, np.array([0, -0.3, 0]), 0.5, 0.15, 0.0)


def straw(seed, name="straw", w=0.95, h=0.85, n=3, col=(1, 1, 1), low=0.55):
    """A tuft of dry grass: upright cards that cross, darker towards the ground where the blades stand close."""
    rng = np.random.default_rng(seed); m = Mesh("rb_sprig"); k0 = len(meta()["sprigs"][name]["cells"])
    for i in range(n):
        a = i * PI / n + rng.uniform(-0.3, 0.3); x = np.array([math.cos(a), 0, math.sin(a)]) * w / 2; b = np.array([math.sin(a), 0, -math.cos(a)]); d = b * rng.uniform(-0.22, 0.22) * w; up = np.array([0, h * rng.uniform(0.88, 1.1), 0]); u0, v0, u1, v1 = cell(name, int(rng.integers(k0))); f = rng.uniform() < 0.5; u0, u1 = (u1, u0) if f else (u0, u1); v, uv, c = [], [], []
        for t in (0.0, 0.45, 1.0):
            for s in (-1, 1): v.append(d * 0.6 + x * s + up * t + b * 0.16 * h * t * t * rng.choice([-1, 1]) * 0 + d * t * 0.8 - (0, 0.04 * (t == 0), 0)); uv.append((u0 if s < 0 else u1, v1 + (v0 - v1) * t)); c.append((*(np.array(col) * (low + (1 - low) * min(t * 2.0, 1))), 0.75 * (1 - min(t * 1.8, 1))))
        m.add(v, [(0, 1, 3), (0, 3, 2), (2, 3, 5), (2, 5, 4)], np.array(c), True, uv=np.array(uv), nrm=[(0.0, 1, 0.0)] * 6)
    return m
