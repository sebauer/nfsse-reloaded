"""Paints the plant atlas of the Reimagined look (assets/reimagined/flora/): palm fronds drawn leaflet by leaflet, twigs
stamped from leaf photographs (ambientCG LeafSet013 / 022 / 024, CC0), grass and blossoms.

  python -I tools/reimagined/bake_flora.py <folder with one folder per download>

flora_diff.webp (alpha = leaf) and flora_nor.jpg, 2048 x 2048. The cells are FLORA in flora.py."""
import glob
import os
import sys

import numpy as np
from PIL import Image

OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "assets", "reimagined", "flora")
S = 2048


class Sheet:
    """A cell painted at twice its size: colour (sRGB 0 ... 1), alpha, normal (tangent space, y up)."""

    def __init__(self, w, h):
        self.w, self.h = w * 2, h * 2
        self.c = np.zeros((self.h, self.w, 3)); self.a = np.zeros((self.h, self.w)); self.n = np.zeros((self.h, self.w, 3)); self.n[..., 2] = 1

    def over(self, x0, y0, col, alpha, nrm):
        """Lays a small picture over the cell."""
        h, w = alpha.shape
        xa, ya, xb, yb = max(x0, 0), max(y0, 0), min(x0 + w, self.w), min(y0 + h, self.h)
        if xa >= xb or ya >= yb: return
        k = (slice(ya, yb), slice(xa, xb)); q = (slice(ya - y0, yb - y0), slice(xa - x0, xb - x0)); al = alpha[q][..., None]
        self.c[k] = self.c[k] * (1 - al) + col[q] * al; self.n[k] = self.n[k] * (1 - al) + nrm[q] * al
        self.a[k] = np.maximum(self.a[k], alpha[q])

    def blade(self, p, ang, length, width, bend, col, tip=0.5, fold=0.55, base=0.35):
        """A leaflet from p (pixels), pointing to `ang` (0 = right, up positive), `bend` = sideways drop of its tip
        relative to its length, widest at about a third, a fold along its middle."""
        d = np.array([np.cos(ang), -np.sin(ang)]); r = np.array([-d[1], d[0]])               # r: to the right of d on the picture
        e = p + d * length + r * bend * length; pad = width + 3
        x0, y0 = int(min(p[0], e[0]) - pad), int(min(p[1], e[1]) - pad); x1, y1 = int(max(p[0], e[0]) + pad) + 1, int(max(p[1], e[1]) + pad) + 1
        X, Y = np.meshgrid(np.arange(x0, x1) + 0.5 - p[0], np.arange(y0, y1) + 0.5 - p[1])
        t = (X * d[0] + Y * d[1]) / length; u = X * r[0] + Y * r[1] - bend * length * np.clip(t, 0, 1) ** 2
        tt = np.clip(t, 0, 1); hw = width * 0.5 * np.minimum(base + (1 - base) * np.minimum(tt / 0.25, 1), np.maximum(1 - np.maximum(tt - 0.35, 0) / 0.65, 0) ** tip)
        al = np.clip(hw - np.abs(u) + 0.5, 0, 1) * (t > 0) * (t < 1)
        v = u / np.maximum(hw, 0.5); shade = 1.0 - 0.16 * np.sign(v) + 0.20 * np.exp(-(v / 0.16) ** 2) - 0.10 * tt        # one side lit, a pale rib
        c = np.asarray(col)[None, None] * shade[..., None]
        s = -np.sign(v) * fold * np.minimum(np.abs(v) * 4, 1)
        n = np.stack([r[0] * -s, r[1] * s, np.ones_like(s)], -1); n /= np.linalg.norm(n, axis=-1, keepdims=True)
        self.over(x0, y0, np.clip(c, 0, 1), al, n)

    def bar(self, pts, w0, w1, col):
        """A stem along points (pixels)."""
        pts = np.asarray(pts, float); n = max(int(np.linalg.norm(np.diff(pts, axis=0), axis=1).sum() / 2), 2)
        for t in np.linspace(0, 1, n):
            k = t * (len(pts) - 1); i = min(int(k), len(pts) - 2); q = pts[i] + (pts[i + 1] - pts[i]) * (k - i); w = w0 + (w1 - w0) * t; m = int(w) + 2
            X, Y = np.meshgrid(np.arange(-m, m + 1), np.arange(-m, m + 1)); d = np.hypot(X, Y); al = np.clip(w / 2 - d + 0.5, 0, 1)
            nx, ny = X / max(w / 2, 1), -Y / max(w / 2, 1); nz = np.sqrt(np.clip(1 - nx ** 2 - ny ** 2, 0.1, 1))
            self.over(int(q[0]) - m, int(q[1]) - m, np.broadcast_to(np.asarray(col) * 1.0, al.shape + (3,)) * (0.8 + 0.35 * np.clip(ny, -1, 1))[..., None], al, np.stack([nx, ny, nz], -1))

    def stamp(self, leaf, p, ang, scale, bright):
        """A photographed leaf (its stalk at p, its tip towards `ang`), colours x `bright`."""
        col, al, nor = leaf; h, w = al.shape; deg = np.degrees(ang) - 90
        k = max(int(h * scale), 4), max(int(w * scale), 3)
        im = [Image.fromarray((np.clip(q, 0, 1) * 255).astype(np.uint8)).resize((k[1], k[0]), Image.LANCZOS) for q in (col, al, nor)]
        pad = int(np.hypot(*k)) + 2; out = []
        for q, bg in zip(im, ((90, 120, 50), 0, (128, 128, 255))):
            c = Image.new(q.mode, (pad * 2, pad * 2), bg); c.paste(q, (pad - k[1] // 2, pad - k[0])); out.append(np.asarray(c.rotate(deg, Image.BICUBIC, fillcolor=bg), float) / 255)
        n = out[2] * 2 - 1; c, s = np.cos(np.radians(deg)), np.sin(np.radians(deg)); n = np.stack([n[..., 0] * c - n[..., 1] * s, n[..., 0] * s + n[..., 1] * c, n[..., 2]], -1)
        self.over(int(p[0]) - pad, int(p[1]) - pad, np.clip(out[0] * bright, 0, 1), out[1], n)

    def done(self):
        """Halved, with the leaves' colour spread under the transparent parts."""
        size = lambda q, w, h, m=Image.BOX: np.stack([np.asarray(Image.fromarray(q[..., i].astype(np.float32)).resize((w, h), m), float) for i in range(q.shape[2])], -1)
        w, h = self.w // 2, self.h // 2; al = self.a[..., None]
        p, a, n = size(self.c * al, w, h), size(al, w, h), size(self.n, w, h); c = p / np.maximum(a, 1e-4); have = a > 0.01; k = 2
        while k <= min(w, h) // 4:
            pw, aw = size(p, w // k, h // k), size(a, w // k, h // k)
            up = size(pw, w, h, Image.BILINEAR) / np.maximum(size(aw, w, h, Image.BILINEAR), 1e-4); ok = size(aw, w, h, Image.BILINEAR) > 0.004
            c = np.where(~have & ok, up, c); have |= ok; k *= 2
        c = np.where(have, c, p.sum((0, 1)) / max(a.sum(), 1))
        return c, a[..., 0], n / np.linalg.norm(n, axis=-1, keepdims=True)


def feather(rng, droop, brown, dense=1.0):
    """A feather palm's frond, 4 : 1, base at the left."""
    q = Sheet(2048, 512); n = int(86 * dense); mid = q.h / 2
    line = lambda t: np.array([q.w * (0.015 + 0.955 * t), mid + 10 * np.sin(t * 3.0)])
    order = [(t, s) for t in np.linspace(0.07, 0.995, n) for s in (-1, 1)]
    for t, s in order:
        L = q.h * 0.475 * min(0.45 + 2.6 * t, 1.0) * (1 - 0.72 * max(t - 0.55, 0) / 0.45) * rng.uniform(0.88, 1.06)
        ang = np.radians(66 - 44 * t ** 1.4 + rng.normal(0, 4.5)); g = rng.uniform(0.82, 1.16)
        col = np.array([0.36, 0.44, 0.17]) * g + np.array([0.05, 0.03, 0.0]) * rng.uniform(-1, 1)
        if rng.uniform() < brown: col = np.array([0.55, 0.45, 0.26]) * g
        q.blade(line(t), s * ang, L, 29 * (1 - 0.45 * t), s * (droop * rng.uniform(0.5, 1.4)), col, tip=0.75, fold=0.6)
    q.bar([line(t) for t in np.linspace(0, 0.98, 24)], 26, 5, (0.52, 0.52, 0.27))
    return q.done()


def fan(rng, dead):
    """A fan palm's leaf, its stalk at the bottom."""
    q = Sheet(512, 512); hub = np.array([q.w / 2, q.h * 0.60]); n = 44
    q.bar([(q.w / 2, q.h - 2), hub], 17, 12, (0.55, 0.50, 0.26) if not dead else (0.50, 0.38, 0.24))
    for i in np.argsort(np.abs(np.linspace(-1, 1, n)))[::-1]:
        a = (i / (n - 1) * 2 - 1); ang = np.radians(90 + a * 128); L = q.w * (0.53 - 0.17 * abs(a) ** 1.5) * rng.uniform(0.92, 1.05); g = rng.uniform(0.85, 1.15)
        col = np.array([0.40, 0.47, 0.21]) * g if not dead else np.array([0.56, 0.43, 0.28]) * g * rng.uniform(0.75, 1.1)
        q.blade(hub, ang, L, 46 if not dead else 30, -a * 0.10 + rng.normal(0, 0.03 if not dead else 0.12), col, tip=0.8, fold=0.7, base=0.25)
    return q.done()


def leaves(src, folder, picks, dark=1.0, tint=(1, 1, 1)):
    """Single leaves cut out of an ambientCG leaf set, upright, stalk at the bottom."""
    f = lambda k: Image.open(glob.glob(os.path.join(src, folder, "*_" + k + ".png"))[0])
    col, op, nor = np.asarray(f("Color").convert("RGB"), float) / 255 * np.asarray(tint) * dark, np.asarray(f("Opacity").convert("L"), float) / 255, np.asarray(f("NormalGL").convert("RGB"), float) / 255
    out = []
    for x0, y0, x1, y1 in picks:
        k = slice(int(y0 * 1024), int(y1 * 1024)), slice(int(x0 * 1024), int(x1 * 1024)); m = op[k] > 0.5; ys, xs = np.where(m)
        b = slice(ys.min(), ys.max() + 1), slice(xs.min(), xs.max() + 1); out.append((col[k][b], op[k][b], nor[k][b]))
    return out


def twig(rng, lv, size, sprigs, scale, stem=(0.36, 0.30, 0.20)):
    """Foliage seen from outside the bush: sprigs with alternating leaves in four layers, the inner ones dark."""
    q = Sheet(size, size); L = q.w * 0.17
    for k, br in ((1.0, 0.36), (1.0, 0.58), (0.92, 0.82), (0.78, 1.05)):
        for _ in range(sprigs):
            a = rng.uniform(0, 2 * np.pi); r = q.w * 0.36 * k * rng.uniform(0, 1) ** 0.55; p = np.array([q.w / 2 + r * np.cos(a), q.h / 2 - r * np.sin(a)])
            d = a + rng.normal(0, 0.8); e = np.array([np.cos(d), -np.sin(d)]) * L; b = p - e * 0.5
            q.bar([b, b + e], 5, 3, np.array(stem) * br); g = br * rng.uniform(0.82, 1.15)
            for t in np.linspace(0.05, 1.0, 6):
                q.stamp(lv[rng.integers(len(lv))], b + e * t, d + (0 if t > 0.95 else (1 if int(t * 20) % 2 else -1) * rng.uniform(0.5, 1.2)), scale * rng.uniform(0.75, 1.1) * (1.1 - 0.35 * t), g * rng.uniform(0.9, 1.1))
    return q.done()


def blossom(rng, lv, size):
    """Bougainvillea: green twigs under clusters of papery bracts."""
    q = Sheet(size, size); base = twig(rng, lv, size, 26, 0.17); up = lambda im, m: np.asarray(Image.fromarray((np.clip(im, 0, 1) * 255).astype(np.uint8), m).resize((q.w, q.h), Image.LANCZOS), float) / 255
    q.c, q.a = up(base[0], "RGB"), up(base[1], "L")
    for br in (0.5, 0.75, 0.95):
        for _ in range(30):
            a, r = rng.uniform(0, 2 * np.pi), q.w * 0.38 * rng.uniform(0, 1) ** 0.6; c = np.array([q.w / 2 + r * np.cos(a), q.h / 2 + r * np.sin(a)]); hue = rng.uniform(0, 1)
            for _ in range(9):
                p = c + rng.normal(0, q.w * 0.028, 2); a0 = rng.uniform(0, 2 * np.pi)
                col = (np.array([0.74, 0.16, 0.40]) * (1 - hue) + np.array([0.62, 0.17, 0.46]) * hue) * br * rng.uniform(0.75, 1.2) + rng.uniform(0, 0.09)
                for k in range(3): q.blade(p, a0 + k * 2.09 + rng.normal(0, 0.3), q.w * 0.027 * rng.uniform(0.8, 1.25), q.w * 0.026, rng.normal(0, 0.15), col, tip=0.6, fold=0.3, base=0.5)
    return q.done()


def pine(rng, size):
    q = Sheet(size, size); c = np.array([q.w / 2, q.h / 2])
    for br in (0.45, 0.7, 1.0):
        for _ in range(26):
            a, r = rng.uniform(0, 2 * np.pi), q.w * 0.36 * rng.uniform(0, 1) ** 0.6; p = c + r * np.array([np.cos(a), np.sin(a)])
            for _ in range(46):
                q.blade(p, rng.uniform(0, 2 * np.pi), q.w * rng.uniform(0.07, 0.115), 5.0, rng.normal(0, 0.1), np.array([0.30, 0.37, 0.18]) * br * rng.uniform(0.8, 1.2), tip=0.4, fold=0.2, base=0.9)
    return q.done()


def grass(rng, w, h):
    q = Sheet(w, h)
    for br in (0.6, 0.85, 1.0):
        for _ in range(95):
            x = q.w * (0.5 + 0.34 * rng.uniform(-1, 1)); lean = (x / q.w - 0.5) * 0.9 + rng.normal(0, 0.22); L = q.h * rng.uniform(0.45, 0.95) * (1 - 0.35 * abs(x / q.w - 0.5) * 2)
            col = np.array([0.38, 0.46, 0.17]) * br * rng.uniform(0.85, 1.15) + (np.array([0.12, 0.06, 0.05]) if rng.uniform() < 0.12 else 0)
            q.blade(np.array([x, q.h - 1.0]), np.pi / 2 - lean, L, 13, rng.normal(0, 0.18), col, tip=0.6, fold=0.4, base=0.7)
    return q.done()


def main(src):
    rng = np.random.default_rng(17); os.makedirs(OUT, exist_ok=True)
    laurel = leaves(src, "LeafSet022", [(0.36, 0.0, 0.64, 0.5), (0.68, 0.0, 1.0, 0.5), (0.36, 0.5, 0.64, 1.0), (0.68, 0.5, 1.0, 1.0)], 0.78, (0.95, 0.93, 0.95))
    small = leaves(src, "LeafSet024", [(0.0, 0.0, 0.33, 0.33), (0.33, 0.33, 0.66, 0.66), (0.66, 0.33, 1.0, 0.66)], 0.72, (1.05, 0.96, 0.8))
    olive = [(c * 0.4 + np.array([0.42, 0.45, 0.34]) * 0.6, a, n) for c, a, n in laurel]
    print("leaves cut", [q[1].shape for q in laurel + small], flush=True)
    cells = {(0, 0): feather(rng, 0.10, 0.03), (0, 512): feather(rng, 0.26, 0.12, 0.9), (0, 1024): fan(rng, False), (512, 1024): fan(rng, True),
             (1024, 1024): twig(rng, laurel, 512, 34, 0.27), (1536, 1024): twig(rng, small, 512, 34, 0.30), (0, 1536): blossom(rng, small, 512),
             (512, 1536): twig(rng, olive, 512, 40, 0.17), (1024, 1536): pine(rng, 512), (1536, 1536): grass(rng, 512, 512)}
    c, a, n = np.zeros((S, S, 3)), np.zeros((S, S)), np.zeros((S, S, 3)); n[..., 2] = 1
    for (x, y), (cc, aa, nn) in cells.items():
        k = slice(y, y + aa.shape[0]), slice(x, x + aa.shape[1]); c[k] = cc; a[k] = aa; n[k] = nn
    im = np.concatenate([np.clip(c, 0, 1), a[..., None]], -1)
    Image.fromarray((im * 255 + 0.5).astype(np.uint8), "RGBA").save(os.path.join(OUT, "flora_diff.webp"), quality=90, exact=True)
    Image.fromarray(((n * 0.5 + 0.5) * 255 + 0.5).astype(np.uint8), "RGB").save(os.path.join(OUT, "flora_nor.jpg"), quality=90)
    print({f: os.path.getsize(os.path.join(OUT, f)) // 1024 for f in os.listdir(OUT)})


main(sys.argv[1])
