"""The course of a track as the generator uses it: the road JSON (gamedata/tracks/<T>/<T>_road.json, made by
build_assets.py) in Reloaded axes (x = -TRI x, y up, z; looking along +z, +x is LEFT), extended straight on beyond both
ends (visual only), with the smoothed corridor edges. Read-only: nothing here changes the course."""
import json
import math

import numpy as np

EDGE_MARGIN = 0.35      # m the drawn corridor reaches beyond the invisible walls (the walls jitter by up to 0.7 m per node)
ROWS = (0.0, 0.15, 0.85)   # rows of the corridor mesh within a segment; between 0.15 and 0.85 it lies exactly on the plane


def smooth(v, sigma):
    """Gaussian smoothing along the nodes, ends held."""
    r = int(3 * sigma) + 1
    k = np.exp(-0.5 * (np.arange(-r, r + 1) / sigma) ** 2)
    return np.convolve(np.pad(v, r, mode="edge"), k / k.sum(), mode="valid")


def curve(points, s):
    """A table [[node, value ...], ...] at s, eased between the points (no overshoot). Several values: one row each."""
    p = np.asarray(points, float)
    s = np.asarray(s, float)
    i = np.clip(np.searchsorted(p[:, 0], s, side="right") - 1, 0, len(p) - 2)
    t = np.clip((s - p[i, 0]) / np.maximum(p[i + 1, 0] - p[i, 0], 1e-9), 0, 1)
    t = t * t * (3 - 2 * t)
    v = p[i, 1:].T * (1 - t) + p[i + 1, 1:].T * t
    return v if p.shape[1] > 2 else v[0]


class Course:
    def __init__(self, path, before=44, after=24):
        d = json.load(open(path))
        self.raw = d
        n = self.count = d["count"]
        pos = np.stack([-np.array(d["x"]), np.array(d["y"]), np.array(d["z"])], 1)
        right = np.stack([-np.array(d["right_x"]), np.array(d["right_y"]), np.array(d["right_z"])], 1)
        right /= np.linalg.norm(right, axis=1)[:, None]
        head = -np.array(d["heading"], float)
        right[-1] = right[-2]; head[-1] = head[-2]          # the last node has no orientation of its own
        self.before, self.after = before, after
        # straight on beyond both ends; the slope eases to level
        d0 = pos[1] - pos[0]
        pre = [pos[0] - d0 * k for k in range(before, 0, -1)]
        d1 = pos[-1] - pos[-2]
        post, p, sl = [], pos[-1].copy(), d1[1]
        for _ in range(after):
            sl *= 0.86
            p = p + np.array([d1[0], sl, d1[2]])
            post.append(p.copy())
        self.pos = np.concatenate([pre, pos, post])                 # index = node + before
        self.right = np.concatenate([np.repeat(right[:1], before, 0), right, np.repeat(right[-1:], after, 0)])
        self.head = np.unwrap(np.concatenate([np.repeat(head[:1], before), head, np.repeat(head[-1:], after)]))
        self.total = len(self.pos)

        def ext(k):
            v = np.array(d[k], float)
            return np.concatenate([np.repeat(v[:1], before), v, np.repeat(v[-1:], after)])
        self.verge_l, self.verge_r = ext("verge_l"), ext("verge_r")
        self.bar_l, self.bar_r = ext("barrier_l"), ext("barrier_r")
        self.lanes_l, self.lanes_r = ext("lanes_l"), ext("lanes_r")

        def env(v):                                                 # running maximum, smoothed, never inside the wall
            q = np.pad(v, 9, mode="edge")
            m = np.max([np.roll(q, k)[9:-9] for k in range(-6, 7)], 0)
            return np.maximum(smooth(m, 2.5), v) + EDGE_MARGIN
        self.edge_l, self.edge_r = env(self.bar_l), env(self.bar_r)
        self.seg_len = np.linalg.norm(np.diff(self.pos, axis=0), axis=1)
        self.along = np.concatenate([[0], np.cumsum(self.seg_len)])
        self.ysm = smooth(self.pos[:, 1], 14)
        a, c = self.pos[:-1], self.pos[1:]
        nrm = np.cross(c - a, self.right[:-1])                     # the game's segment plane: node, its right vector, next node
        nrm /= np.linalg.norm(nrm, axis=1)[:, None]
        nrm[nrm[:, 1] < 0] *= -1
        self.normal = nrm
        self.xz = self.pos[:, [0, 2]]

    def i(self, node):
        return int(node) + self.before

    def at(self, s):
        """Centre point, unit right vector, heading at fractional node s (scalar or array)."""
        f = np.clip(np.asarray(s, float) + self.before, 0, self.total - 1.001)
        k = f.astype(int)
        t = (f - k)[..., None]
        p = self.pos[k] * (1 - t) + self.pos[k + 1] * t
        r = self.right[k] * (1 - t) + self.right[k + 1] * t
        r = r / np.linalg.norm(r, axis=-1)[..., None]
        h = self.head[k] * (1 - t[..., 0]) + self.head[k + 1] * t[..., 0]
        return p, r, h

    def val(self, arr, s):
        return np.interp(np.asarray(s, float) + self.before, np.arange(self.total), arr)

    def place(self, s, lat):
        """World point `lat` m right of the road at fractional node s, at the height of the corridor there (beyond its
        edge: of the edge)."""
        p, r, _ = self.at(s)
        lat = np.asarray(lat, float)
        cl = np.clip(lat, -self.val(self.edge_l, s), self.val(self.edge_r, s))
        q = p + r * lat[..., None]
        q[..., 1] = p[..., 1] + r[..., 1] * cl
        return q

    def plane_y(self, seg, xz):
        """Height of the game's plane of segment (array index) `seg` at points xz."""
        n, a = self.normal[seg], self.pos[seg]
        return a[..., 1] - (n[..., 0] * (xz[..., 0] - a[..., 0]) + n[..., 2] * (xz[..., 1] - a[..., 2])) / n[..., 1]

    def locate(self, xz, chunk=4000):
        """For points (n, 2): fractional node s and signed distance from the node line (right positive)."""
        xz = np.asarray(xz, float)
        s = np.empty(len(xz)); lat = np.empty(len(xz))
        a = self.xz[:-1]; e = self.xz[1:] - a
        ee = (e ** 2).sum(1)
        rf = np.stack([-e[:, 1], e[:, 0]], 1) / np.sqrt(ee)[:, None]     # right of (sin h, cos h) is (-cos h, sin h)
        nodes32 = self.xz.astype(np.float32)
        for c in range(0, len(xz), chunk):
            q = xz[c:c + chunk]
            q32 = q.astype(np.float32)
            d2 = (q32[:, None, 0] - nodes32[None, :, 0]) ** 2 + (q32[:, None, 1] - nodes32[None, :, 1]) ** 2
            k = d2.argmin(1)
            best = np.full(len(q), np.inf); bs = np.zeros(len(q)); bl = np.zeros(len(q))
            for o in (-1, 0):
                j = np.clip(k + o, 0, len(a) - 1)
                w = q - a[j]
                t = np.clip((w * e[j]).sum(1) / ee[j], 0, 1)
                v = w - e[j] * t[:, None]
                dd = np.sqrt((v ** 2).sum(1))
                side = np.where((w * rf[j]).sum(1) >= 0, 1.0, -1.0)
                u = dd < best
                best[u] = dd[u]; bs[u] = (j + t)[u]; bl[u] = (dd * side)[u]
            s[c:c + chunk] = bs - self.before
            lat[c:c + chunk] = bl
        return s, lat

    def corridor(self, i0, i1, lats):
        """Rows of points on the segment planes from array index i0 to i1. `lats(i, u)`: the lateral breakpoints of a row
        (the same number everywhere). Returns points (rows, cols, 3), lateral (rows, cols), metres along (rows)."""
        P, L, A = [], [], []
        for i in range(i0, i1 + 1):
            for u in ROWS:
                if i == i1 and u > 0:
                    break
                j = min(i, self.total - 2); k = min(i + 1, self.total - 1)
                l = np.asarray(lats(i, u), float)
                c = self.pos[i] * (1 - u) + self.pos[k] * u
                r = self.right[i] * (1 - u) + self.right[k] * u
                xz = c[[0, 2]] + r[[0, 2]] * l[:, None]
                y = self.plane_y(np.full(len(l), j), xz)
                if u == 0.0 and i > 0:                      # on the node itself: midway between the two planes
                    y = 0.5 * (y + self.plane_y(np.full(len(l), i - 1), xz))
                P.append(np.stack([xz[:, 0], y, xz[:, 1]], 1)); L.append(l)
                A.append(self.along[i] + (self.seg_len[i] * u if i < self.total - 1 else 0.0))
        return np.array(P), np.array(L), np.array(A)


# --- noise (deterministic, vectorised) ---
def _hash(ix, iy, seed):
    with np.errstate(over="ignore"):                       # (the wrap-around is part of the hash)
        h = (ix.astype(np.int64) * 374761393 + iy.astype(np.int64) * 668265263 + seed * 2147483647) & 0xFFFFFFFFFF
        h = ((h ^ (h >> 13)) * 1274126177) & 0xFFFFFFFFFFFF
        h = ((h ^ (h >> 17)) * 104729) & 0xFFFFFFFFFFFF
        return ((h ^ (h >> 16)) & 0xFFFFFF) / float(0xFFFFFF)


def noise(x, y, seed=0):
    """Smooth value noise, -1 ... 1, one feature per unit."""
    x, y = np.broadcast_arrays(np.asarray(x, float), np.asarray(y, float))
    ix, iy = np.floor(x), np.floor(y)
    fx, fy = x - ix, y - iy
    ux, uy = fx * fx * fx * (fx * (fx * 6 - 15) + 10), fy * fy * fy * (fy * (fy * 6 - 15) + 10)
    a, b = _hash(ix, iy, seed), _hash(ix + 1, iy, seed)
    c, d = _hash(ix, iy + 1, seed), _hash(ix + 1, iy + 1, seed)
    return ((a + (b - a) * ux) * (1 - uy) + (c + (d - c) * ux) * uy) * 2 - 1


def fbm(x, y, octaves=4, seed=0, gain=0.5):
    x = np.asarray(x, float); y = np.asarray(y, float)
    out = 0.0; amp = 1.0; tot = 0.0; f = 1.0
    for o in range(octaves):
        out = out + amp * noise(x * f + 17.3 * o, y * f - 9.1 * o, seed + o)
        tot += amp; amp *= gain; f *= 2.03
    return out / tot


def ridged(x, y, octaves=4, seed=0):
    x = np.asarray(x, float); y = np.asarray(y, float)
    out = 0.0; amp = 1.0; tot = 0.0; f = 1.0
    for o in range(octaves):
        out = out + amp * (1 - np.abs(noise(x * f + 5.7 * o, y * f + 3.3 * o, seed + o))) ** 2
        tot += amp; amp *= 0.5; f *= 2.1
    return out / tot


def sstep(a, b, x):
    t = np.clip((np.asarray(x, float) - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def srgb(h):
    """'#rrggbb' -> linear rgb."""
    c = np.array([int(h[k:k + 2], 16) / 255.0 for k in (1, 3, 5)])
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)


def wrap(a):
    return (a + math.pi) % (2 * math.pi) - math.pi
