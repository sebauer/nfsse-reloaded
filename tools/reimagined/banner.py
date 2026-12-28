"""The banner at the finish: a cloth that some street racers have painted by hand and strung across the road between two trees of the forest's edge, its
rope drawn through eyelets and tied round the trunks (picture: make_prints.py, `banner`)."""
import math

import numpy as np

import trees
from meshlib import Mesh, rot_y

PI = math.pi
ROPE = (0.42, 0.355, 0.245, 0.0)
CLEAR = 5.9                          # m over the road: the lowest the cloth may hang (the wind moves it level, by up to 0.14 m)
_rings = {}


def rings(i):
    """The rings of redwood i's trunk as its mesh has them, from the foot up: (heights, (heights, points, 3))."""
    if i not in _rings:
        v = trees.redwood(i).arrays()[0]; n = (30, 24, 36)[i]; r = v[:10 * n].reshape(10, n, 3); assert np.ptp(r[..., 1], axis=1).max() < 1e-6 and (np.diff(r[:, 0, 1]) > 0).all(); _rings[i] = r[:, 0, 1], r
    return _rings[i]


def girth(i, scale, yaw, y):
    """Where a rope pulled tight round trunk i lies at height y over its foot: the convex outline (n, 2) of x, z about the tree's middle. It
    rests on the ridges of the bark and spans the flutes between them."""
    h, r = rings(i); k = int(np.clip(np.searchsorted(h, y / scale) - 1, 0, len(h) - 2)); t = (y / scale - h[k]) / (h[k + 1] - h[k]); p = ((r[k] * (1 - t) + r[k + 1] * t) * scale @ rot_y(yaw).T)[:, [0, 2]]; q = sorted(map(tuple, p)); hull = []
    for run in (q, q[::-1]):
        s = []
        for c in run:
            while len(s) > 1 and (s[-1][0] - s[-2][0]) * (c[1] - s[-2][1]) - (s[-1][1] - s[-2][1]) * (c[0] - s[-2][0]) <= 0: s.pop()
            s.append(c)
        hull += s[:-1]
    return np.array(hull)


def tie(m, mid, outline, to, r, rng):
    """The rope's end: four turns round the trunk, a knot on the side towards `to`, a loose end that hangs down. Returns where the rope leaves the trunk."""
    c = outline.mean(0); out = outline + (outline - c) / np.linalg.norm(outline - c, axis=1)[:, None] * r * 0.9; ring = np.concatenate([out, out[:2]]); d = np.asarray(to, float)[[0, 2]] - mid[[0, 2]]; d /= np.linalg.norm(d)
    for k in range(4): tilt = rng.uniform(-0.05, 0.05); m.tube(np.stack([mid[0] + ring[:, 0], mid[1] + (k - 1.5) * r * 2.1 + tilt * (ring @ d), mid[2] + ring[:, 1]], 1), [r] * len(ring), ROPE, 6, True, False)
    j = int(np.argmax(out @ d)); q = np.array([mid[0] + out[j, 0], mid[1], mid[2] + out[j, 1]]) + np.array([d[0], 0, d[1]]) * r; m.blob(q, r * 2.6, ROPE, 1, 0.2, 3); s = np.array([-d[1], 0, d[0]]); L = rng.uniform(0.6, 1.0)
    m.tube([q, q + s * 0.08 - (0, L * 0.4, 0), q + s * 0.03 - (0, L, 0)], [r * 0.9, r * 0.9, r * 1.1], ROPE, 6, True, False); return q


def strung(left, right, middle, width, high, sag, seed):
    """Mesh of the cloth and its ropes, seen from +z. left / right = (redwood, scale, yaw, foot (x, y, z), height of the upper rope over the road); `middle` =
    the x the cloth hangs about. Also returns the lowest height of the cloth."""
    rng = np.random.default_rng(seed); m = Mesh("rb_wood"); ends = []
    for (i, k, yaw, foot, y), other in ((left, right), (right, left)):
        at = lambda h: (np.array([foot[0], h, foot[2]]), girth(i, k, yaw, h - foot[1])); ends.append((tie(m, *at(y), other[3], 0.030, rng), at(y - high * rng.uniform(0.9, 1.05)), other[3]))
    a, b = ends[0][0], ends[1][0]; e = b - a; L = float(np.hypot(e[0], e[2])); x = e / np.linalg.norm(e); z = np.cross(x, (0, 1, 0)); z /= np.linalg.norm(z); z = z if z[2] > 0 else -z; c = (middle - a[0]) / e[0]; f0, f1 = c - width / 2 / L, c + width / 2 / L; n, k, eyes = 88, 9, 11
    fall = lambda s: np.where(s < f0, s / f0, np.where(s > f1, (1 - s) / (1 - f1), 1.0)) * 0.45 + np.clip(4 * (s - f0) * (f1 - s) / (f1 - f0) ** 2, 0, 1) * sag; at = lambda s: a + e * np.asarray(s)[..., None] - np.array([0, 1.0, 0]) * fall(np.asarray(s))[..., None]       # the ropes run straight, the cloth hangs
    u, v = np.meshgrid(np.linspace(0, 1, n + 1), np.linspace(0, 1, k + 1)); U, V = u.ravel(), v.ravel(); top = at(f0 + (f1 - f0) * U); pull = np.exp(-U / 0.05) + np.exp(-(1 - U) / 0.05)
    drop = high * V * (1 - 0.035 * np.sin(PI * U)) + 0.035 * np.abs(np.sin(PI * U * eyes)) * (1 - V) ** 2 + 0.05 * np.sin(2 * PI * (U * 2.2 + 0.1)) * V
    out = (0.24 * np.sin(2 * PI * (1.65 * U + 0.15)) * (0.2 + 0.8 * V) + 0.085 * np.sin(2 * PI * 5.3 * U + 1.5 * V) * (0.35 + 0.65 * V) + 0.022 * np.sin(2 * PI * (eyes * U)) * (1 - V) + 0.030 * np.sin(26 * (U * 5 + V)) * pull) * (1 - 0.55 * np.clip(pull, 0, 1))
    P = top - np.outer(drop, (0, 1, 0)) + np.outer(out, z) + np.outer((np.exp(-(1 - U) / 0.03) - np.exp(-U / 0.03)) * V * 0.05, x); w = np.sin(PI * U) ** 0.7 * (0.12 + 0.88 * V)
    i = (np.arange(k)[:, None] * (n + 1) + np.arange(n)[None]).ravel(); tr = np.concatenate([np.stack([i, i + n + 1, i + n + 2], 1), np.stack([i, i + n + 2, i + 1], 1)]); m.add(P, tr, np.concatenate([np.ones((len(P), 3)), w[:, None]], 1), True, uv=np.stack([U, 0.004 + 0.992 * V], 1), mat="rb_cloth")
    # the upper rope through the eyelets, now before, now behind the hem; the lower corners tied back to the trunks
    s = np.linspace(0, 1, 161); g = (s - f0) / (f1 - f0); on = (g > 0) & (g < 1); R = at(s) - (0, 0.055, 0) * on[:, None] + np.outer(np.where(on, 0.040 * np.sin(PI * (g * eyes + 0.5)) + 0.022 * np.sin(2 * PI * eyes * g) + 0.048 * np.sin(2 * PI * (1.65 * g + 0.15)), 0), z); m.tube(R, [0.030] * len(s), ROPE, 6, True, False)
    for j, (_, low, to) in enumerate(ends): c = P[k * (n + 1) + j * n]; q = tie(m, *low, to, 0.026, rng); m.tube([c, (c + q) / 2 - (0, 0.18, 0), q], [0.026] * 3, ROPE, 6, True, False)
    return m, float(P[:, 1].min())
