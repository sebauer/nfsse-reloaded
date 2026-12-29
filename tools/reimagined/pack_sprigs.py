"""Packs the pictures of bake_sprigs.py into assets/reimagined/sprigs/sprigs_diff.webp, sprigs_nor.jpg (cells of 512 px, 8 across)
and sprigs.json (name: its cells and mean colour):  python -I tools/reimagined/pack_sprigs.py <folder of the raw pictures>"""
import glob
import json
import os
import sys

import numpy as np
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__)); OUT = os.path.join(HERE, "..", "..", "assets", "reimagined", "sprigs")
ORDER = ["oak", "chamise", "toyon", "sage", "rooibos", "laurel", "bare", "straw", "ears", "fan", "fandead", "bloom", "turf"]; ACROSS, C = 8, 512
STRAW = {"mat": ((0.13, 0.090, 0.042), (0.56, 0.42, 0.235)), "straw": ((0.16, 0.105, 0.045), (0.62, 0.46, 0.25)), "ears": ((0.18, 0.120, 0.055), (0.70, 0.54, 0.31))}          # dry grass: the scans are green; dark to light, linear


def spread(a, rgb, steps=9, C=C):
    """Fills the gaps with the colour of what is nearest, so that the small pictures of the distance have no dark rims."""
    w = a[..., None]; c = rgb * w; full = np.zeros_like(rgb); done = np.zeros(a.shape); q = Image.fromarray; up = lambda x: np.asarray(q(x.astype(np.float32)).resize((C, C), Image.NEAREST), float)
    for k in range(steps):
        h = C // 2 ** k; down = lambda x: np.asarray(q(x.astype(np.float32)).resize((h, h), Image.BOX), float); W = down(w[..., 0]); ok = W > 0.02
        K = np.where(ok[..., None], np.stack([down(c[..., i]) for i in range(3)], -1) / np.maximum(W, 1e-6)[..., None], 0); new = (done < 0.5) & (up(ok) > 0.5)
        full = np.where(new[..., None], np.stack([up(K[..., i]) for i in range(3)], -1), full); done = np.maximum(done, new)
    return rgb * w + full * (1 - w)


def read(f):
    a = np.asarray(Image.open(f)); return a.astype(float) / (255 if a.dtype == np.uint8 else 65535)


def dry(n, a, rgb):
    """The scanned grass is green: its light and dark on a scale of straw colours."""
    l = rgb @ (0.25, 0.60, 0.15); l = np.clip(l / np.percentile(l[a > 0.5], 92), 0, 1.25)[..., None] ** 0.8; lo, hi = np.array(STRAW[n]); green = np.clip(rgb[..., 1:2] / np.maximum(rgb[..., :1], 1e-4) - 1.0, 0, 1)
    return (lo * (1 - l) + hi * l) * (1 - 0.18 * green * (0.6, 0.25, 0.8))


def srgb(s): s = np.clip(s, 0, 1); return np.where(s <= 0.0031308, s * 12.92, 1.055 * np.maximum(s, 1e-6) ** (1 / 2.4) - 0.055)


def byte(q): return (np.clip(q, 0, 1) * 255 + 0.5).astype(np.uint8)


def mat(src):
    """The ground cover: a set of its own (assets/reimagined/straw_mat), its mean colour into sets.json."""
    d = read(os.path.join(src, "mat_0t_diff.png")); a = d[..., 3]; rgb = dry("mat", a, d[..., :3]); to = os.path.join(OUT, "..", "straw_mat"); os.makedirs(to, exist_ok=True); m = (rgb * a[..., None]).sum((0, 1)) / a.sum()
    Image.fromarray(byte(np.concatenate([srgb(spread(a, rgb, 10, 1024)), a[..., None]], 2)), "RGBA").save(os.path.join(to, "straw_mat_diff.webp"), quality=88, method=6, exact=True); Image.fromarray(byte(spread(a, read(os.path.join(src, "mat_0t_nor.png"))[..., :3], 10, 1024))).save(os.path.join(to, "straw_mat_nor.jpg"), quality=90)
    p = os.path.join(OUT, "..", "sets.json"); q = json.load(open(p, encoding="utf-8")); q["straw_mat"] = [round(float(x), 4) for x in m]
    with open(p, "w", encoding="utf-8", newline="\n") as f: json.dump(q, f, indent=1); f.write("\n")
    print("mat: cover %.2f" % a.mean(), q["straw_mat"])


def main(src):
    mat(src)
    cells = [(n, f) for n in ORDER for f in sorted(glob.glob(os.path.join(src, n + "_*_diff.png")))]; rows = -(-len(cells) // ACROSS); D = np.zeros((rows * C, ACROSS * C, 4)); N = np.zeros((rows * C, ACROSS * C, 3)); meta = {}
    for i, (n, f) in enumerate(cells):
        d = read(f); a = d[..., 3]; rgb = d[..., :3]; o = read(f.replace("_diff", "_nor"))[..., :3]
        if n in STRAW: rgb = dry(n, a, rgb)
        m = (rgb * a[..., None]).sum((0, 1)) / a.sum(); y, x = i // ACROSS * C, i % ACROSS * C; k = sum(p == n for p, _ in cells)
        D[y:y + C, x:x + C] = np.concatenate([spread(a, rgb), a[..., None]], 2); N[y:y + C, x:x + C] = spread(a, o); q = meta.setdefault(n, {"cells": [], "mean": [0, 0, 0]})
        q["cells"].append([i % ACROSS, i // ACROSS, os.path.basename(f).split("_")[1][-1]]); q["mean"] = [round(b + float(c) / k, 4) for b, c in zip(q["mean"], m)]
    D[..., :3] = srgb(D[..., :3]); os.makedirs(OUT, exist_ok=True)
    Image.fromarray(byte(D), "RGBA").save(os.path.join(OUT, "sprigs_diff.webp"), quality=88, alpha_quality=95, method=6, exact=True); Image.fromarray(byte(N)).resize((ACROSS * C // 2, rows * C // 2), Image.BOX).save(os.path.join(OUT, "sprigs_nor.jpg"), quality=90)
    with open(os.path.join(OUT, "sprigs.json"), "w", encoding="utf-8", newline="\n") as f: json.dump({"size": [ACROSS * C, rows * C], "cell": C, "sprigs": meta}, f); f.write("\n")
    print(D.shape, {k: v["mean"] for k, v in meta.items()})


main(sys.argv[1])
