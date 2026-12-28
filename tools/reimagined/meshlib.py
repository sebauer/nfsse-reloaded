"""A small mesh builder for the Reimagined generator: triangles with a colour and a gloss per corner, flat or smooth; textured
materials (data/reimagined/surfaces.json) with uv in metres, their fourth colour channel is occlusion (0 = open).
Axes: Reloaded's (y up; a shape's front is +z, its left +x). numpy only; output.py makes Blender meshes from it."""
import math

import numpy as np

from course import fbm, srgb


def rgb(c, gloss=0.0):
    """Colour as linear rgb + gloss: '#rrggbb', (r, g, b) linear or (r, g, b, gloss)."""
    if isinstance(c, str):
        c = srgb(c)
    c = np.asarray(c, float)
    return c if len(c) == 4 else np.append(c, gloss)


def shade(c, k):
    c = rgb(c).copy(); c[:3] = np.clip(c[:3] * k, 0, 1)
    return c


def rot_y(yaw):
    s, c = math.sin(yaw), math.cos(yaw)
    return np.array([[c, 0, s], [0, 1, 0], [-s, 0, c]])       # +z -> (sin yaw, cos yaw), as Godot's Basis(UP, yaw)


def rot_axis(axis, ang):
    a = np.asarray(axis, float); a = a / np.linalg.norm(a)
    K = np.array([[0, -a[2], a[1]], [a[2], 0, -a[0]], [-a[1], a[0], 0]])
    return np.eye(3) + math.sin(ang) * K + (1 - math.cos(ang)) * K @ K


MATS = ["rb_solid"]             # material names; a triangle carries an index


def mat_index(name):
    if name not in MATS: MATS.append(name)
    return MATS.index(name)


def box_uv(p):
    """Metres along each triangle's own plane, for (m, 3, 3) corners: level faces by x, z, all others by their run and height."""
    n = np.cross(p[:, 1] - p[:, 0], p[:, 2] - p[:, 0]); n /= np.maximum(np.linalg.norm(n, axis=1), 1e-12)[:, None]
    t = np.stack([n[:, 2], np.zeros(len(n)), -n[:, 0]], 1); l = np.linalg.norm(t, axis=1); level = l < 0.55
    t[level] = (1, 0, 0); t[~level] /= l[~level][:, None]
    w = np.cross(n, t); w[level] = (0, 0, 1)                              # up the slope
    return np.stack([(p * t[:, None]).sum(2), np.where(level[:, None], (p * w[:, None]).sum(2), -np.abs(w[:, 1:2]) * p[..., 1] - (p[..., 0] * w[:, 0:1] + p[..., 2] * w[:, 2:3]) * np.sign(w[:, 1:2]))], -1)


class Mesh:
    def __init__(self, mat="rb_solid"):
        self.v, self.f, self.c, self.s = [], [], [], []      # vertex blocks, triangle blocks, corner colours, smooth flags
        self.u, self.k, self.g = [], [], []                    # corner uvs, material indices, corner normals (0 = the mesh's own)
        self.n = 0
        self.mat = mat                                         # what add() uses unless told otherwise

    def use(self, mat):
        self.mat = mat
        return self

    def add(self, verts, tris, col, smooth=False, uv=None, mat=None, nrm=None):
        """`col`: one colour, one per vertex (n, 4) or one per triangle (m, 4) if the counts differ. `uv`: per vertex (n, 2) or
        per corner (m, 3, 2); without it metres along the faces. `nrm`: per vertex, if not the mesh's own."""
        verts = np.array(verts, float).reshape(-1, 3); tris = np.asarray(tris, int).reshape(-1, 3)      # a copy: shapes bend their last parts in place (turbine)
        if not len(tris):
            return self
        col = np.asarray(col, float) if not isinstance(col, (str, tuple)) else rgb(col)
        if col.ndim == 1:
            cc = np.broadcast_to(rgb(col), (len(tris), 3, 4))
        elif len(col) == len(verts):
            cc = col[tris]
        else:
            cc = np.repeat(col[:, None, :], 3, 1)
        self.v.append(verts); self.f.append(tris + self.n); self.c.append(np.array(cc)); self.s.append(np.full(len(tris), smooth))
        mat = mat or self.mat; self.k.append(np.full(len(tris), mat_index(mat)))
        if uv is not None: uv = np.asarray(uv, float); uv = uv if uv.ndim == 3 else uv[tris]
        self.u.append(uv if uv is not None else (np.zeros((len(tris), 3, 2)) if mat == "rb_solid" else box_uv(verts[tris])))
        self.g.append(np.zeros((len(tris), 3, 3)) if nrm is None else np.asarray(nrm, float)[tris])
        self.n += len(verts)
        return self

    def merge(self, o, at=(0, 0, 0), yaw=0.0, scale=(1, 1, 1), tint=None, basis=None):
        if o.n == 0:
            return self
        v, f, c, s = o.arrays()
        m = rot_y(yaw) if basis is None else basis
        v = (v * np.asarray(scale, float)) @ m.T + np.asarray(at, float)
        if tint is not None:
            c = c.copy(); c[..., :3] *= rgb(tint)[:3]
        self.v.append(v); self.f.append(f + self.n); self.c.append(c); self.s.append(s); self.u.append(o.u[0]); self.k.append(o.k[0]); self.g.append(o.g[0] @ m.T)
        self.n += len(v)
        return self

    def arrays(self):
        if not self.v:
            return np.empty((0, 3)), np.empty((0, 3), int), np.empty((0, 3, 4)), np.empty(0, bool)
        if len(self.v) > 1:
            self.v = [np.concatenate(self.v)]; self.f = [np.concatenate(self.f)]
            self.c = [np.concatenate(self.c)]; self.s = [np.concatenate(self.s)]
            self.u = [np.concatenate(self.u)]; self.k = [np.concatenate(self.k)]; self.g = [np.concatenate(self.g)]
        return self.v[0], self.f[0], self.c[0], self.s[0]

    # --- parts ---
    def box(self, x, y, z, w, h, d, col, yaw=0.0, top=1.0, open_bottom=True):
        """Box standing on y, centred on x, z. `top`: scale of the upper face."""
        a, b, t = w / 2, d / 2, top
        v = np.array([(-a, 0, -b), (a, 0, -b), (a, 0, b), (-a, 0, b), (-a * t, h, -b * t), (a * t, h, -b * t), (a * t, h, b * t), (-a * t, h, b * t)])
        q = [(3, 2, 6, 7), (1, 0, 4, 5), (2, 1, 5, 6), (0, 3, 7, 4), (7, 6, 5, 4)] + ([] if open_bottom else [(0, 1, 2, 3)])
        tr = [t3 for p in q for t3 in ((p[0], p[1], p[2]), (p[0], p[2], p[3]))]
        return self.add((v @ rot_y(yaw).T if yaw else v) + (x, y, z), tr, col)

    def prism(self, pts, y0, y1, col, cap=None, bottom=False):
        """Upright prism over a counter-clockwise outline (seen from above: x right, z down) of (x, z); fan-capped."""
        p = np.asarray(pts, float); n = len(p)
        v = np.concatenate([np.stack([p[:, 0], np.full(n, y0), p[:, 1]], 1), np.stack([p[:, 0], np.full(n, y1), p[:, 1]], 1)])
        tr = []
        for i in range(n):
            j = (i + 1) % n
            tr += [(i, j, n + j), (i, n + j, n + i)]
        self.add(v, tr, col)
        c = np.mean(p, 0)
        self.add(np.concatenate([v[n:], [[c[0], y1, c[1]]]]), [(i, (i + 1) % n, n) for i in range(n)], cap if cap is not None else col)
        if bottom:
            self.add(np.concatenate([v[:n], [[c[0], y0, c[1]]]]), [((i + 1) % n, i, n) for i in range(n)], col)
        return self

    def tube(self, pts, radii, col, n=6, smooth=True, cap=True, mat=None):
        """Round bar along points with a radius each."""
        p = np.asarray(pts, float); r = np.broadcast_to(radii, (len(p),)).astype(float)
        t = np.gradient(p, axis=0); t /= np.maximum(np.linalg.norm(t, axis=1), 1e-9)[:, None]
        ref = np.array([1.0, 0, 0]) if abs(t[0][0]) < 0.8 else np.array([0, 0, 1.0])
        v = []
        for q, d, rr in zip(p, t, r):
            u = ref - d * d.dot(ref); u /= np.linalg.norm(u); w = np.cross(d, u); ref = u
            an = np.arange(n) / n * 2 * math.pi
            v.append(q + rr * (np.cos(an)[:, None] * u + np.sin(an)[:, None] * w))
        v = np.concatenate(v); tr = []; uv = []; L = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(p, axis=0), axis=1))]); w = 2 * math.pi * float(r.max()) / n
        for i in range(len(p) - 1):
            for k in range(n):
                a, b = i * n + k, i * n + (k + 1) % n
                tr += [(a, b, b + n), (a, b + n, a + n)]; q = [(k * w, -L[i]), (k * w + w, -L[i]), (k * w + w, -L[i + 1]), (k * w, -L[i + 1])]; uv += [(q[0], q[1], q[2]), (q[0], q[2], q[3])]
        c = rgb(col) if isinstance(col, (str, tuple)) or np.ndim(col) == 1 else np.repeat(np.asarray(col), n, 0)
        self.add(v, tr, c, smooth, uv=uv, mat=mat)
        if cap and r[-1] > 0.02:
            m = (len(p) - 1) * n
            self.add(np.concatenate([v[m:], [p[-1]]]), [(k, (k + 1) % n, n) for k in range(n)], c if np.ndim(c) == 1 else np.asarray(col)[-1])
        return self

    def bar(self, a, b, r, col, n=4):
        return self.tube([a, b], [r, r], col, n, smooth=False)

    def revolve(self, prof, col, n=12, smooth=False, at=(0, 0, 0)):
        """Body of revolution about y: profile [(radius, y), ...] from bottom to top. `col`: one or one per profile step."""
        p = np.asarray(prof, float); an = np.arange(n) / n * 2 * math.pi
        v = np.concatenate([np.stack([r * np.sin(an), np.full(n, y), r * np.cos(an)], 1) for r, y in p]) + np.asarray(at, float)
        multi = isinstance(col, list)
        for i in range(len(p) - 1):
            tr = []
            for k in range(n):
                a, b = i * n + k, i * n + (k + 1) % n
                tr += [(a, b, b + n), (a, b + n, a + n)]
            self.add(v[i * n:(i + 2) * n], np.array(tr) - i * n, rgb(col[i]) if multi else rgb(col), smooth)
        return self

    def blob(self, at, r, col, sub=1, rough=0.25, seed=0, smooth=True, under=0.55):
        """A lumpy ball: icosphere of radii r (x, y, z); `under` = brightness at its underside (baked self-shade)."""
        v, f = icosphere(sub)
        r = np.broadcast_to(r, (3,)).astype(float)
        k = 1 + rough * fbm(v[:, 0] * 1.7 + v[:, 1] * 1.1 + seed * 7.7, v[:, 2] * 1.7 - v[:, 1] * 0.8 + seed * 3.1, 2, 90 + seed)
        c = np.repeat(rgb(col)[None], len(v), 0)
        c[:, :3] *= (under + (1.08 - under) * np.clip(v[:, 1] * 0.5 + 0.55, 0, 1))[:, None]
        return self.add(v * k[:, None] * r + np.asarray(at, float), f, c, smooth)

    def sweep(self, base, right, prof, col, up=None, closed=False, caps=False, along=None, mat=None):
        """Profile [(across, height), ...] along points `base` (n, 3) with unit right vectors `right`; colours one, or one
        per profile step. The profile runs so that its outside is on the left of its direction (right -> up). uv = metres
        along (`along`, else counted from the start), metres round the profile."""
        b = np.asarray(base, float); r = np.asarray(right, float); p = np.asarray(prof, float)
        m = len(p); n = len(b)
        u = np.zeros((n, 3)); u[:, 1] = 1
        v = (b[:, None, :] + r[:, None, :] * p[None, :, 0, None] + u[:, None, :] * p[None, :, 1, None]).reshape(-1, 3)
        steps = m if closed else m - 1
        run = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(b, axis=0), axis=1))]) if along is None else np.asarray(along, float)
        rnd = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(np.concatenate([p, p[:1]]), axis=0), axis=1))])
        i = np.arange(n - 1) * m
        for k in range(steps):
            a, c = i + k, i + (k + 1) % m
            tr = np.concatenate([np.stack([a, c, c + m], 1), np.stack([a, c + m, a + m], 1)])
            ck = col[k] if isinstance(col, list) else col
            if ck is None:
                continue
            w = np.unique(tr); idx = np.zeros(len(v), int); idx[w] = np.arange(len(w))
            q = run[tr // m]; first = tr % m == k
            self.add(v[w], idx[tr], rgb(ck), uv=np.stack([q, -np.where(first, rnd[k], rnd[k + 1])], -1), mat=mat)
        if caps and closed:
            for e, flip in ((0, False), (n - 1, True)):
                q = v[e * m:(e + 1) * m]; ctr = q.mean(0)
                tr = [(k, (k + 1) % m, m) if flip else ((k + 1) % m, k, m) for k in range(m)]
                self.add(np.concatenate([q, [ctr]]), tr, rgb(col[0] if isinstance(col, list) else col))
        return self

    def displace(self, amp, scale, seed=0):
        """Moves every vertex by 3-D-ish noise (rocks)."""
        v = self.arrays()[0]
        for k in range(3):
            q = v[:, (k + 1) % 3] / scale + v[:, k] * 0.37 / scale; w = v[:, (k + 2) % 3] / scale - v[:, k] * 0.21 / scale
            v[:, k] += amp * fbm(q, w, 3, seed + 5 * k)
        return self


_ico = {}


def icosphere(sub):
    if sub in _ico:
        return _ico[sub]
    g = (1 + 5 ** 0.5) / 2
    v = np.array([(-1, g, 0), (1, g, 0), (-1, -g, 0), (1, -g, 0), (0, -1, g), (0, 1, g), (0, -1, -g), (0, 1, -g), (g, 0, -1), (g, 0, 1), (-g, 0, -1), (-g, 0, 1)], float)
    f = [(0, 11, 5), (0, 5, 1), (0, 1, 7), (0, 7, 10), (0, 10, 11), (1, 5, 9), (5, 11, 4), (11, 10, 2), (10, 7, 6), (7, 1, 8), (3, 9, 4), (3, 4, 2), (3, 2, 6), (3, 6, 8), (3, 8, 9), (4, 9, 5), (2, 4, 11), (6, 2, 10), (8, 6, 7), (9, 8, 1)]
    v = v / np.linalg.norm(v, axis=1)[:, None]
    for _ in range(sub):
        vl = v.tolist(); mid = {}; nf = []

        def m(a, b):
            k = (min(a, b), max(a, b))
            if k not in mid:
                q = (np.array(vl[a]) + np.array(vl[b])); q /= np.linalg.norm(q)
                mid[k] = len(vl); vl.append(q.tolist())
            return mid[k]
        for a, b, c in f:
            x, y, z = m(a, b), m(b, c), m(c, a)
            nf += [(a, x, z), (b, y, x), (c, z, y), (x, y, z)]
        v, f = np.array(vl), nf
    _ico[sub] = (v, np.array(f))
    return _ico[sub]
