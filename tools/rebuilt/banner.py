"""The banners at the start and the finish: a cloth that some street racers have painted by hand and strung across the road, its rope drawn through
eyelets and tied round whatever stands there, a palm or a utility pole (pictures: make_prints.py, `banners`)."""
import math

import numpy as np

import sprigs
from flora import trunk
from meshlib import Mesh

PI = math.pi
ROPE = (0.33, 0.275, 0.185, 0.0)
PALM = (13.6, 0.25)                  # height, how far its top leans
SEEDS = (71, 84)                     # of the two palms
CLEAR = 5.9                          # m over the road: the lowest the cloth may hang (the wind moves it level, by up to 0.14 m)


def palm(i): return sprigs.fan_palm(PALM[0], SEEDS[i], PALM[1], 0.8)


def stem(i, y):
    """Middle (x, y, z) and radius of palm i's trunk at height y."""
    v = Mesh("rb_palm_bark"); trunk(v, PALM[0], PALM[1], 0.185, 0.125, 14, SEEDS[i], 0.9, 14); r = v.arrays()[0][:14 * 14].reshape(14, 14, 3); c = r.mean(1); R = np.linalg.norm(r - c[:, None], axis=2).mean(1)
    return np.array([np.interp(y, c[:, 1], c[:, 0]), y, np.interp(y, c[:, 1], c[:, 2])]), float(np.interp(y, c[:, 1], R))


def tie(m, at, r, to, rng):
    """The rope's end: three turns round the trunk, a knot, a loose end that hangs down."""
    r = r + 0.017
    for k in range(3): a = np.linspace(0, 2 * PI, 13); t = rng.uniform(-0.10, 0.10); m.tube(np.stack([at[0] + r * np.cos(a), at[1] + (k - 1) * 0.044 + t * r * np.cos(a + k), at[2] + r * np.sin(a)], 1), [0.020] * 13, ROPE, 5, True, False)
    d = np.asarray(to, float) - at; d[1] = 0; d /= np.linalg.norm(d); q = at + d * (r + 0.02); m.blob(q, 0.055, ROPE, 1, 0.2, 3); s = np.cross(d, (0, 1, 0)); L = rng.uniform(0.35, 0.75)
    m.tube([q, q + s * 0.05 - (0, L * 0.4, 0), q + s * 0.02 - (0, L, 0)], [0.018, 0.018, 0.022], ROPE, 5, True, False)


def strung(a, b, row, width, high, sag, seed):
    """Mesh of the cloth and its ropes between the points a and b = (middle of the trunk where the upper rope is tied, its radius), seen from +z with a on the
    left. `row` = which of the two pictures."""
    (a, ra), (b, rb) = a, b; rng = np.random.default_rng(seed); m = Mesh("rb_wood"); e = b - a; L = float(np.hypot(e[0], e[2])); x = e / np.linalg.norm(e); z = np.cross(x, (0, 1, 0)); z /= np.linalg.norm(z); z = z if z[2] > 0 else -z
    f0 = (L - width) / 2 / L + rng.uniform(-0.012, 0.012); f1 = f0 + width / L; n, k, eyes = 88, 9, 11
    pull_down = lambda s: np.where(s < f0, s / f0, np.where(s > f1, (1 - s) / (1 - f1), 1.0)) * 0.30 + np.clip(4 * (s - f0) * (f1 - s) / (f1 - f0) ** 2, 0, 1) * sag; at = lambda s: a + e * np.asarray(s)[..., None] - np.array([0, 1.0, 0]) * pull_down(np.asarray(s))[..., None]       # the ropes run straight, the cloth hangs
    u, v = np.meshgrid(np.linspace(0, 1, n + 1), np.linspace(0, 1, k + 1)); U, V = u.ravel(), v.ravel(); top = at(f0 + (f1 - f0) * U); pull = np.exp(-U / 0.05) + np.exp(-(1 - U) / 0.05)
    drop = high * V * (1 - 0.035 * np.sin(PI * U)) + 0.035 * np.abs(np.sin(PI * U * eyes)) * (1 - V) ** 2 + 0.05 * np.sin(2 * PI * (U * 2.2 + 0.1)) * V
    out = (0.24 * np.sin(2 * PI * (1.65 * U + 0.15)) * (0.2 + 0.8 * V) + 0.085 * np.sin(2 * PI * 5.3 * U + 1.5 * V) * (0.35 + 0.65 * V) + 0.022 * np.sin(2 * PI * (eyes * U)) * (1 - V) + 0.030 * np.sin(26 * (U * 5 + V)) * pull) * (1 - 0.55 * np.clip(pull, 0, 1))
    P = top - np.outer(drop, (0, 1, 0)) + np.outer(out, z) + np.outer((np.exp(-(1 - U) / 0.03) - np.exp(-U / 0.03)) * V * 0.05, x); w = np.sin(PI * U) ** 0.7 * (0.12 + 0.88 * V)
    i = (np.arange(k)[:, None] * (n + 1) + np.arange(n)[None]).ravel(); tr = np.concatenate([np.stack([i, i + n + 1, i + n + 2], 1), np.stack([i, i + n + 2, i + 1], 1)]); m.add(P, tr, np.concatenate([np.ones((len(P), 3)), w[:, None]], 1), True, uv=np.stack([U, (row + 0.002 + 0.996 * V) * 0.5], 1), mat="rb_cloth")
    # the upper rope through the eyelets, now before, now behind the hem; the lower corners tied back to the trunks
    s = np.linspace(0, 1, 121); g = (s - f0) / (f1 - f0); on = (g > 0) & (g < 1); R = at(s) - (0, 0.055, 0) * on[:, None] + np.outer(np.where(on, 0.032 * np.sin(PI * (g * eyes + 0.5)) + 0.022 * np.sin(2 * PI * eyes * g) + 0.048 * np.sin(2 * PI * (1.65 * g + 0.15)), 0), z); m.tube(R, [0.021] * len(s), ROPE, 5, True, False)
    for q, r, j in ((a, ra, 0), (b, rb, 1)):
        c = P[k * (n + 1) + j * n]; low = q - (0, high * rng.uniform(0.82, 1.0), 0); mid = (c + low) / 2 - (0, 0.06, 0); m.tube([c, mid, low], [0.019] * 3, ROPE, 5, True, False); tie(m, q, r, c, rng); tie(m, low, r, c, rng)
    return m, float(P[:, 1].min())
