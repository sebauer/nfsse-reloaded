"""Draws every tree of trees.shapes() from eight sides into assets/rebuilt/far/far_diff.webp (2 x 4 parts of 2048 x 1024) and far_nor.jpg (which way the
leaves look, as seen from that side; half the size), for the
card that stands for it in the distance, and far.json (field and measures of each):

  python tools/rebuilt/bake_far.py            (about 1 min; again after a change to trees.py, flora.palm or their atlases)"""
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


def picture(*p):
    a = np.asarray(Image.open(os.path.join(trees.ASSETS, *p)).convert("RGBA"), float) / 255
    return np.concatenate([linear(a[..., :3]), a[..., 3:]], 2)


def draw(m, w, h, tex, half=None):
    """(h, w, 4) linear, premultiplied; half width, lowest and highest point."""
    v, f, c, _ = m.arrays(); k = m.k[0]; u = m.u[0]; g = m.g[0]; p = v[f]; flat = np.cross(p[:, 1] - p[:, 0], p[:, 2] - p[:, 0])[:, None]; g = np.where(np.abs(g).sum(2, keepdims=True) > 0, g, flat); g = g / np.maximum(np.linalg.norm(g, axis=2, keepdims=True), 1e-9); crown = "rb_sprig" in MATS and (k == MATS.index("rb_sprig")).any()
    half = half or float(np.abs(p[..., 0]).max()) * 1.02; y0, y1 = max(float(p[..., 1].min()), -0.3), float(p[..., 1].max()) * 1.01
    W, H = w * SS, h * SS; out = np.zeros((H, W, 7)); depth = np.full((H, W), -1e9); X = (p[..., 0] / half * 0.5 + 0.5) * W; Y = (1 - (p[..., 1] - y0) / (y1 - y0)) * H; Z = p[..., 2]
    for i in range(len(f)):
        xs, ys = X[i], Y[i]; x0, x1 = max(int(xs.min()), 0), min(int(xs.max()) + 1, W); a, b = max(int(ys.min()), 0), min(int(ys.max()) + 1, H); det = (ys[1] - ys[2]) * (xs[0] - xs[2]) + (xs[2] - xs[1]) * (ys[0] - ys[2])
        if x1 <= x0 or b <= a or abs(det) < 1e-9: continue
        gx, gy = np.meshgrid(np.arange(x0, x1) + 0.5, np.arange(a, b) + 0.5); l0 = ((ys[1] - ys[2]) * (gx - xs[2]) + (xs[2] - xs[1]) * (gy - ys[2])) / det; l1 = ((ys[2] - ys[0]) * (gx - xs[2]) + (xs[0] - xs[2]) * (gy - ys[2])) / det; l2 = 1 - l0 - l1
        z = l0 * Z[i, 0] + l1 * Z[i, 1] + l2 * Z[i, 2]; on = (l0 >= 0) & (l1 >= 0) & (l2 >= 0) & (z > depth[a:b, x0:x1])
        if not on.any(): continue
        col = c[i, 0] * l0[..., None] + c[i, 1] * l1[..., None] + c[i, 2] * l2[..., None]; t = tex.get(MATS[k[i]])
        if isinstance(t, tuple): q = np.broadcast_to(np.append(t, 1.0), col.shape)
        elif t is None: q = np.ones_like(col)
        else:
            U = u[i, 0] * l0[..., None] + u[i, 1] * l1[..., None] + u[i, 2] * l2[..., None]; th, tw = t.shape[:2]; q = t[np.clip((U[..., 1] * th).astype(int), 0, th - 1), np.clip((U[..., 0] * tw).astype(int), 0, tw - 1)]; on &= q[..., 3] > 0.4
        shut = np.clip(col[..., 3:], 0, 1) if MATS[k[i]] != "rb_bark" or not crown else np.full((*col.shape[:2], 1), 0.85); rgb = q[..., :3] * col[..., :3] * (1 - (0.78 if crown else 0.6) * shut); n = g[i, 0] * l0[..., None] + g[i, 1] * l1[..., None] + g[i, 2] * l2[..., None]; n = n * np.where(n[..., 2:] < 0, (1, 1, -1), (1, 1, 1)); s = out[a:b, x0:x1]; s[on] = np.concatenate([rgb[on], np.ones((on.sum(), 1)), n[on]], 1); depth[a:b, x0:x1][on] = z[on]
    return out.reshape(h, SS, w, SS, 7).mean((1, 3)), half, y0, y1


def textures():
    return {"rb_twigs": picture("trees", "trees_diff.webp"), "rb_flora": picture("flora", "flora_diff.webp"), "rb_sprig": picture("sprigs", "sprigs_diff.webp"), "rb_palm_bark": (0.36, 0.29, 0.22)}


def tree(name):
    (x, y, w, h), make = trees.shapes()[name]; m = make(); v = m.arrays()[0]; half = float(np.hypot(v[:, 0], v[:, 2]).max()) * 1.01; tex = textures(); out = []
    for k in range(SIDES): q = Mesh().merge(m, yaw=-2 * math.pi * k / SIDES); im, _, y0, y1 = draw(q, w, h, tex, half); out.append(im)
    return name, out, half, y0, y1


def main():
    at = np.zeros((4096, 4096, 4), np.float32); nor = np.zeros((4096, 4096, 3), np.float32); nor[..., 2] = 1; meta = {}; S = trees.shapes()
    with ProcessPoolExecutor(min(os.cpu_count() or 4, 10)) as ex:
        for name, ims, half, y0, y1 in ex.map(tree, S):
            x, y, w, h = S[name][0]; al = sum(i[..., 3].sum() for i in ims); mean = sum(i[..., :3].sum((0, 1)) for i in ims) / max(al, 1e-6)
            for k, im in enumerate(ims):
                a = im[..., 3:4]; e = np.clip(a * 4, 0, 1); X, Y = x + k % 2 * 2048, y + k // 2 * 1024; at[Y:Y + h, X:X + w] = np.concatenate([im[..., :3] / np.maximum(a, 0.05) * e + mean * (1 - e), a], 2)
                n = im[..., 4:]; nor[Y:Y + h, X:X + w] = np.where(a > 0.05, n / np.maximum(np.linalg.norm(n, axis=2, keepdims=True), 1e-6), (0, 0.35, 0.94))
            meta[name] = {"field": [x, y, w, h], "half": round(half, 3), "low": round(y0, 3), "high": round(y1, 3)}; print(name, meta[name], "cover %.2f" % (al / (SIDES * w * h)), np.round(mean, 3), flush=True)
    s = np.clip(at[..., :3] / 0.5, 0, 1)                                             # stored twice as bright (the cards' colour is 0.5): dark greens keep their steps
    s = np.where(s <= 0.0031308, s * 12.92, 1.055 * s ** (1 / 2.4) - 0.055); os.makedirs(os.path.join(trees.ASSETS, "far"), exist_ok=True)
    Image.fromarray((np.concatenate([s, np.clip(at[..., 3:], 0, 1)], 2) * 255 + 0.5).astype(np.uint8), "RGBA").save(os.path.join(trees.ASSETS, "far", "far_diff.webp"), quality=85, alpha_quality=92, method=6, exact=True)
    Image.fromarray((np.clip(nor * 0.5 + 0.5, 0, 1) * 255 + 0.5).astype(np.uint8)).resize((2048, 2048), Image.BOX).save(os.path.join(trees.ASSETS, "far", "far_nor.jpg"), quality=88)
    with open(os.path.join(trees.ASSETS, "far", "far.json"), "w", encoding="utf-8", newline="\n") as f: json.dump(meta, f, indent=1); f.write("\n")


if __name__ == "__main__": main()
