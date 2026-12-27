"""Draws every tree of trees.shapes() from the front into assets/rebuilt/far/far_diff.webp, for the two crossed cards that stand
for it in the distance, and far.json (field and measures of each):

  python tools/rebuilt/bake_far.py            (about 1 min; again after a change to trees.py, flora.palm or their atlases)"""
import json
import os

import numpy as np
from PIL import Image

import trees
from meshlib import MATS

SS = 2


def linear(a):
    return np.where(a <= 0.04045, a / 12.92, ((a + 0.055) / 1.055) ** 2.4)


def picture(*p):
    a = np.asarray(Image.open(os.path.join(trees.ASSETS, *p)).convert("RGBA"), float) / 255
    return np.concatenate([linear(a[..., :3]), a[..., 3:]], 2)


def draw(m, w, h, tex):
    """(h, w, 4) linear, premultiplied; half width, lowest and highest point."""
    v, f, c, _ = m.arrays(); k = m.k[0]; u = m.u[0]; p = v[f]; half = float(np.abs(p[..., 0]).max()) * 1.02; y0, y1 = max(float(p[..., 1].min()), -0.3), float(p[..., 1].max()) * 1.01
    W, H = w * SS, h * SS; out = np.zeros((H, W, 4)); depth = np.full((H, W), -1e9); X = (p[..., 0] / half * 0.5 + 0.5) * W; Y = (1 - (p[..., 1] - y0) / (y1 - y0)) * H; Z = p[..., 2]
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
        rgb = q[..., :3] * col[..., :3] * (1 - 0.6 * np.clip(col[..., 3:], 0, 1)); s = out[a:b, x0:x1]; s[on] = np.concatenate([rgb[on], np.ones((on.sum(), 1))], 1); depth[a:b, x0:x1][on] = z[on]
    return out.reshape(h, SS, w, SS, 4).mean((1, 3)), half, y0, y1


def main():
    tex = {"rb_twigs": picture("trees", "trees_diff.webp"), "rb_flora": picture("flora", "flora_diff.webp"), "rb_palm_bark": (0.36, 0.29, 0.22)}; at = np.zeros((1024, 2048, 4)); meta = {}
    for name, (field, make) in trees.shapes().items():
        x, y, w, h = field; im, half, y0, y1 = draw(make(), w, h, tex); a = im[..., 3:]; mean = im[..., :3].sum((0, 1)) / max(a.sum(), 1e-6)
        k = np.clip(a * 4, 0, 1); at[y:y + h, x:x + w] = np.concatenate([im[..., :3] / np.maximum(a, 0.05) * k + mean * (1 - k), a], 2)
        meta[name] = {"field": list(field), "half": round(half, 3), "low": round(y0, 3), "high": round(y1, 3)}; print(name, meta[name], "cover %.2f" % a.mean(), np.round(mean, 3), flush=True)
    s = np.clip(at[..., :3] / 0.5, 0, 1)                                             # stored twice as bright (the shader takes rb_far's factor 0.5): dark greens keep their steps
    s = np.where(s <= 0.0031308, s * 12.92, 1.055 * s ** (1 / 2.4) - 0.055); os.makedirs(os.path.join(trees.ASSETS, "far"), exist_ok=True)
    Image.fromarray((np.concatenate([s, np.clip(at[..., 3:], 0, 1)], 2) * 255 + 0.5).astype(np.uint8), "RGBA").save(os.path.join(trees.ASSETS, "far", "far_diff.webp"), quality=85, alpha_quality=92, method=6, exact=True)
    with open(os.path.join(trees.ASSETS, "far", "far.json"), "w", encoding="utf-8", newline="\n") as f: json.dump(meta, f, indent=1); f.write("\n")


main()
