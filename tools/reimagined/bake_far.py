"""Draws every tree of trees.shapes() from eight sides for the card that stands for it in the distance, into assets/reimagined/far/:

  far_diff.webp  2 x 4 parts of 2048 x 1024, one per side: colour (with the leaves' own darkness inside the crown), coverage
  far_geo.webp   the same places: which way the leaves look (x right, y up), how far they stand towards the eye, how shut in they are
  far_sun.webp   the coverage as the sun sees the tree (trees.SUN_ELEV high, from eight sides, SUN_W px each), for its shadow
  far.json       fields and measures of each

  python tools/reimagined/bake_far.py            (about 1 min; again after a change to trees.py, sprigs.py, flora.palm or their atlases)

How they are lit is in src/reimagined/shaders/far.gdshader; its four numbers per tree (far_fit.json) come from tools/reimagined/fit_far.py."""
import json
import math
import os
from concurrent.futures import ProcessPoolExecutor

import numpy as np
from PIL import Image

import trees
from meshlib import MATS, Mesh

SS, SIDES = 2, 8


def linear(a):
    return np.where(a <= 0.04045, a / 12.92, ((a + 0.055) / 1.055) ** 2.4)


def srgb(s): s = np.clip(s, 0, 1); return np.where(s <= 0.0031308, s * 12.92, 1.055 * np.maximum(s, 1e-7) ** (1 / 2.4) - 0.055)


def picture(*p):
    a = np.asarray(Image.open(os.path.join(trees.ASSETS, *p)).convert("RGBA"), float) / 255
    return np.concatenate([linear(a[..., :3]), a[..., 3:]], 2)


def draw(m, w, h, tex, x0, x1, y0, y1, ss=SS, only_cover=False):
    """The mesh seen along -z in the window x0 ... x1, y0 ... y1: (h, w, 9) = colour (not multiplied by the coverage), coverage, normal, depth z, occlusion."""
    v, f, c, _ = m.arrays(); k = m.k[0]; u = m.u[0]; g = m.g[0]; p = v[f]; W, H = w * ss, h * ss; out = np.zeros((H, W, 9)); depth = np.full((H, W), -1e9); X = (p[..., 0] - x0) / (x1 - x0) * W; Y = (y1 - p[..., 1]) / (y1 - y0) * H; Z = p[..., 2]
    flat = np.cross(p[:, 1] - p[:, 0], p[:, 2] - p[:, 0])[:, None]; g = np.where(np.abs(g).sum(2, keepdims=True) > 0, g, flat); g = g / np.maximum(np.linalg.norm(g, axis=2, keepdims=True), 1e-9)
    for i in range(len(f)):
        xs, ys = X[i], Y[i]; a0, a1 = max(int(xs.min()), 0), min(int(xs.max()) + 1, W); b0, b1 = max(int(ys.min()), 0), min(int(ys.max()) + 1, H); det = (ys[1] - ys[2]) * (xs[0] - xs[2]) + (xs[2] - xs[1]) * (ys[0] - ys[2])
        if a1 <= a0 or b1 <= b0 or abs(det) < 1e-9: continue
        gx, gy = np.meshgrid(np.arange(a0, a1) + 0.5, np.arange(b0, b1) + 0.5); l0 = ((ys[1] - ys[2]) * (gx - xs[2]) + (xs[2] - xs[1]) * (gy - ys[2])) / det; l1 = ((ys[2] - ys[0]) * (gx - xs[2]) + (xs[0] - xs[2]) * (gy - ys[2])) / det; l2 = 1 - l0 - l1
        z = l0 * Z[i, 0] + l1 * Z[i, 1] + l2 * Z[i, 2]; on = (l0 >= 0) & (l1 >= 0) & (l2 >= 0) & (z > depth[b0:b1, a0:a1])
        if not on.any(): continue
        L = np.stack([l0, l1, l2], -1); t = tex.get(MATS[k[i]]); q = np.ones((*on.shape, 4))
        if isinstance(t, tuple): q[..., :3] = t
        elif t is not None: U = L @ u[i]; th, tw = t.shape[:2]; q = t[np.clip((U[..., 1] * th).astype(int), 0, th - 1), np.clip((U[..., 0] * tw).astype(int), 0, tw - 1)]; on &= q[..., 3] > 0.42
        if not on.any(): continue
        s, d = out[b0:b1, a0:a1], depth[b0:b1, a0:a1]
        if only_cover: s[on, 3] = 1; d[on] = z[on]; continue
        col = L @ c[i]; occ = np.clip(col[..., 3:], 0, 1); n = L @ g[i]; s[on] = np.concatenate([q[..., :3] * col[..., :3] * (1 - 0.5 * occ), np.ones((*on.shape, 1)), n, z[..., None], occ], 2)[on]; d[on] = z[on]
    s = out.reshape(h, ss, w, ss, 9).sum((1, 3)); a = s[..., 3:4] / (ss * ss); s = s / np.maximum(s[..., 3:4], 1e-6); s[..., 3:4] = a; return s


def textures():
    return {"rb_twigs": picture("trees", "trees_diff.webp"), "rb_flora": picture("flora", "flora_diff.webp"), "rb_sprig": picture("sprigs", "sprigs_diff.webp")}


def tree(name):
    (x, y, w, h), make = trees.shapes()[name]; m = trees.mid(make()); v, f, _, _ = m.arrays(); half = float(np.hypot(v[:, 0], v[:, 2]).max()) * 1.01; y0, y1 = max(float(v[:, 1].min()), -0.3), float(v[:, 1].max()) * 1.01; tex = textures(); out, sun = [], []; e = math.radians(trees.SUN_ELEV)
    for k in range(SIDES): out.append(draw(Mesh().merge(m, yaw=-2 * math.pi * k / SIDES), w, h, tex, -half, half, y0, y1))
    # as the sun sees it: turned, then tilted about x by its height; the window is centred on the middle of the tree
    mid = (max(y0, 0.0) + y1) / 2; R = math.hypot(half * math.sin(e), (y1 - y0) / 2 * math.cos(e)) + half * 0.12; tilt = np.array([[1, 0, 0], [0, math.cos(e), -math.sin(e)], [0, math.sin(e), math.cos(e)]])
    for k in range(SIDES): q = Mesh().merge(m, yaw=-2 * math.pi * k / SIDES).merge(Mesh()); q.arrays(); q.v[0] = (q.v[0] - (0, mid, 0)) @ tilt.T; sun.append(draw(q, trees.SUN_W, trees.SUN_W, tex, -half, half, -R, R, 2, True)[..., 3])
    leaf = np.isin(m.k[0], [i for i, q in enumerate(MATS) if q in ("rb_sprig", "rb_twigs", "rb_flora")]); p = v[f[leaf]].reshape(-1, 3); lo, hi = np.percentile(p[:, 1], (3, 97))
    return name, out, sun, {"field": [x, y, w, h], "half": round(half, 3), "low": round(y0, 3), "high": round(y1, 3), "sun": [round(mid, 3), round(R, 3)], "crown": [round(float(lo), 3), round(float(hi), 3), round(float(np.percentile(np.hypot(p[:, 0], p[:, 2]), 92)), 3)]}


def filled(im, a, steps=7):
    """What lies outside the outline takes the colour of what is nearest inside it (for the small pictures)."""
    h, w = a.shape; out = im * (a > 0.02)[..., None]; done = a > 0.02; q = np.where(done[..., None], im, 0) * a[..., None]; c = a.copy()
    for s in range(1, steps):
        k = 2 ** s; H, W = h // k, w // k
        if H < 1 or W < 1: break
        Q = q[:H * k, :W * k].reshape(H, k, W, k, -1).sum((1, 3)); C = c[:H * k, :W * k].reshape(H, k, W, k).sum((1, 3)); up = lambda x: np.repeat(np.repeat(x, k, 0), k, 1); new = ~done & (up(C) > 0.05); val = up(Q / np.maximum(C, 1e-6)[..., None]); out[new] = val[new]; done |= new
    rest = ~done; out[rest] = (q.reshape(-1, im.shape[2]).sum(0) / max(c.sum(), 1e-6)); return out


def main():
    at = np.zeros((4096, 4096, 4), np.float32); geo = np.zeros((4096, 4096, 4), np.float32); geo[..., :3] = 0.5; sun = np.zeros((8 * 256, 8 * 256), np.float32); meta = {}; S = trees.shapes(); n = trees.SUN_W
    with ProcessPoolExecutor(min(os.cpu_count() or 4, 12)) as ex:
        for j, (name, ims, suns, q) in enumerate(ex.map(tree, S)):
            x, y, w, h = S[name][0]
            for k, im in enumerate(ims):
                a = im[..., 3]; X, Y = x + k % 2 * 2048, y + k // 2 * 1024; at[Y:Y + h, X:X + w] = np.concatenate([filled(im[..., :3], a), a[..., None]], 2)
                nn = im[..., 4:7]; nn = nn / np.maximum(np.linalg.norm(nn, axis=2, keepdims=True), 1e-6); g = np.concatenate([nn[..., :2] * 0.5 + 0.5, im[..., 7:8] / q["half"] * 0.5 + 0.5, im[..., 8:9]], 2); geo[Y:Y + h, X:X + w] = filled(g, a)
            for k, im in enumerate(suns): r, c = trees.sun_field(j, k); sun[r:r + n, c:c + n] = im
            q["index"] = j; meta[name] = q; print(name, q, "cover %.2f, by the sun %.2f" % (np.mean([i[..., 3].mean() for i in ims]), np.mean(suns)), flush=True)
    to = os.path.join(trees.ASSETS, "far"); os.makedirs(to, exist_ok=True); b = lambda x: (np.clip(x, 0, 1) * 255 + 0.5).astype(np.uint8)
    Image.fromarray(b(np.concatenate([srgb(at[..., :3] / 0.5), at[..., 3:]], 2)), "RGBA").save(os.path.join(to, "far_diff.webp"), quality=85, alpha_quality=95, method=6, exact=True)             # stored twice as bright: dark greens keep their steps
    Image.fromarray(b(geo), "RGBA").save(os.path.join(to, "far_geo.webp"), quality=85, alpha_quality=85, method=6, exact=True); Image.fromarray(b(sun)).save(os.path.join(to, "far_sun.webp"), quality=85, method=6)
    with open(os.path.join(to, "far.json"), "w", encoding="utf-8", newline="\n") as f: json.dump(meta, f, indent=1); f.write("\n")


if __name__ == "__main__": main()
