"""Paints what is printed or painted on the shops of the Rebuilt look: a mural, posters, stickers, shelves full of goods seen through a shop
window. Everything is drawn here, every name is invented:

  python tools/rebuilt/make_prints.py          -> assets/rebuilt/prints/prints_diff.webp, prints.json (name: x, y, w, h in pixels)"""
import json
import math
import os

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "assets", "rebuilt"); OUT = os.path.join(ROOT, "prints"); W, H = 2048, 1536
rng = np.random.default_rng(4); font = lambda n, s: ImageFont.truetype(os.path.join(ROOT, "fonts", {"road": "BarlowSemiCondensed-Bold.ttf", "shop": "Bungee-Regular.ttf", "script": "Pacifico-Regular.ttf"}[n]), s)


def noise(h, w, cell, seed, octaves=4):
    r = np.random.default_rng(seed); out = np.zeros((h, w)); a = 1.0
    for o in range(octaves):
        c = max(cell / 2 ** o, 2); g = r.uniform(-1, 1, (int(h / c) + 3, int(w / c) + 3)).astype(np.float32); out += a * np.asarray(Image.fromarray(g).resize((w + int(c), h + int(c)), Image.BICUBIC))[:h, :w]; a *= 0.55
    return out / 1.8


def arr(im): return np.asarray(im.convert("RGB"), float) / 255
def img(a): return Image.fromarray((np.clip(a, 0, 1) * 255).astype(np.uint8))


def worn(a, seed, fade=0.25, chips=0.5, base=(0.80, 0.77, 0.71)):
    """Sun and rain: paler, uneven, with the wall showing where the paint has gone."""
    h, w = a.shape[:2]; n = noise(h, w, 90, seed)[..., None]; g = a.mean(2, keepdims=True); a = a * (1 - fade) + (g * 0.55 + 0.36) * fade; a = a * (0.90 + 0.16 * n); fine = noise(h, w, 9, seed + 1, 3) + 0.55 * noise(h, w, 120, seed + 2, 2); k = np.clip((fine - (1.05 - chips * 0.45)) * 9, 0, 1)[..., None]
    streak = np.asarray(Image.fromarray(noise(8, w, 11, seed + 3, 3).astype(np.float32)).resize((w, h), Image.BICUBIC))[..., None]; a = a * (1 - 0.22 * np.clip(streak * 1.6 - 0.2, 0, 1) * np.linspace(1, 0.4, h)[:, None, None]); return a * (1 - k) + np.array(base) * (0.9 + 0.2 * n) * k


def mural(w, h):
    y, x = np.mgrid[0:h, 0:w].astype(float); u, v = x / w, y / h; warp = noise(h, w, 260, 9) * 0.05; t = v + warp; stops = [(0.0, (0.16, 0.30, 0.42)), (0.20, (0.36, 0.48, 0.52)), (0.36, (0.76, 0.60, 0.42)), (0.50, (0.80, 0.44, 0.26)), (0.60, (0.62, 0.30, 0.26))]
    a = np.stack([np.interp(t, [s[0] for s in stops], [s[1][c] for s in stops]) for c in range(3)], -1); dab = noise(h, w, 26, 10, 2); a += (dab * 0.055)[..., None]
    r = np.hypot((u - 0.66) * w / h, (v - 0.47)); sun = np.clip((0.17 - r) * 60, 0, 1)[..., None]; a = a * (1 - sun) + np.array((0.88, 0.68, 0.36)) * sun; a += np.array((0.22, 0.13, 0.03)) * np.exp(-np.maximum(r - 0.17, 0) * 7)[..., None] * 0.7
    ridge = 0.53 - 0.10 * np.exp(-((u - 0.12) / 0.13) ** 2) - 0.07 * np.exp(-((u - 0.33) / 0.10) ** 2) + noise(1, w, 60, 12)[0] * 0.012; hill = (v > ridge) & (u < 0.55); a[hill] = (np.array((0.25, 0.23, 0.32)) + dab[hill][:, None] * 0.06)
    for i, (y0, amp, col, foam) in enumerate(((0.58, 0.010, (0.10, 0.27, 0.34), 0.0), (0.68, 0.028, (0.07, 0.36, 0.42), 0.5), (0.80, 0.040, (0.05, 0.25, 0.35), 0.8), (0.92, 0.030, (0.04, 0.15, 0.24), 0.6))):
        line = y0 + amp * np.sin(u * (26 - 4 * i) + i * 1.7) + amp * 0.7 * np.sin(u * (61 - 9 * i) + i); on = v > line; c = np.array(col) * (1 + 0.55 * (dab[..., None])) + (np.clip(1 - (v - line) * 14, 0, 1) * 0.10)[..., None]; a = np.where(on[..., None], c, a); f = np.clip(1 - np.abs(v - line - 0.006) * (170 - 60 * foam), 0, 1) * (0.6 + 0.6 * noise(h, w, 14, 20 + i, 2)) * foam; a = a * (1 - np.clip(f, 0, 1)[..., None]) + np.array((0.86, 0.87, 0.82)) * np.clip(f, 0, 1)[..., None]
    im = img(a); d = ImageDraw.Draw(im)
    for px, ph, lean in ((0.055, 0.86, 0.02), (0.095, 0.66, -0.015), (0.955, 0.80, -0.02)):              # palms in silhouette
        bx, tx, ty = px * w, (px + lean) * w, h * (1 - ph); d.line([(bx, h), ((bx + tx) / 2 + 6, h * 0.55), (tx, ty)], fill=(30, 28, 38), width=9)
        for k in range(15): an = k / 15 * 2 * math.pi; L = 78 * (0.8 + 0.3 * math.sin(k * 5)); q = [(tx, ty), (tx + L * 0.55 * math.cos(an), ty + L * 0.5 * math.sin(an) - 14), (tx + L * math.cos(an), ty + L * 0.75 * math.sin(an) + 16)]; d.line(q, fill=(30, 28, 38), width=8, joint="curve")
    f1, f2 = font("script", int(h * 0.36)), font("shop", int(h * 0.085)); d.text((w * 0.50, h * 0.17), "GREETINGS FROM", font=f2, fill=(238, 228, 205), anchor="mm", stroke_width=3, stroke_fill=(38, 58, 76)); d.text((w * 0.50, h * 0.40), "Pelican Beach", font=f1, fill=(240, 231, 210), anchor="mm", stroke_width=9, stroke_fill=(36, 60, 80))
    return worn(arr(im.filter(ImageFilter.GaussianBlur(0.8))), 31, 0.22, 0.62)


def poster(i, w, h):
    q = [((214, 178, 120), (52, 84, 96), "SURF", "CLASSIC", "GULL POINT  SEPT 14"), ((170, 60, 48), (236, 220, 188), "LIVE", "TONIGHT", "THE LOW TIDES"), ((40, 62, 80), (226, 196, 130), "FISH", "TACOS", "2 FOR 1  TUESDAY"), ((222, 214, 196), (60, 60, 64), "LOST", "DOG", "CALL 555 0142"),
         ((96, 126, 104), (238, 226, 200), "SKATE", "JAM", "PIER LOT  SUNDAY"), ((230, 226, 214), (156, 58, 44), "SALE", "30% OFF", "ALL DECKS"), ((58, 48, 66), (222, 150, 92), "SUNSET", "RADIO", "88.3 FM"), ((206, 200, 184), (44, 88, 110), "BEACH", "CLEANUP", "EVERY SATURDAY")][i % 8]
    im = Image.new("RGB", (w, h), q[0]); d = ImageDraw.Draw(im); m = int(w * 0.06); d.rectangle([m, m, w - m, h - m], outline=q[1], width=3)
    if i % 2 == 0: d.ellipse([w * 0.25, h * 0.36, w * 0.75, h * 0.36 + w * 0.5], fill=q[1]); [d.arc([w * (0.1 + 0.2 * k), h * 0.60, w * (0.35 + 0.2 * k), h * 0.72], 180, 360, fill=q[0], width=5) for k in range(4)]
    else: d.polygon([(w * 0.2, h * 0.74), (w * 0.5, h * 0.40), (w * 0.8, h * 0.74)], fill=q[1]); d.ellipse([w * 0.40, h * 0.42, w * 0.60, h * 0.42 + w * 0.2], fill=q[0])
    for t, y, s in ((q[2], 0.15, 0.25), (q[3], 0.28, 0.17), (q[4], 0.88, 0.085)):
        f = font("shop" if s > 0.1 else "road", int(w * s)); b = d.textlength(t, font=f); f = font("shop" if s > 0.1 else "road", int(w * s * min(1, 0.82 * w / b))); d.text((w / 2, h * y), t, font=f, fill=q[1], anchor="mm")
    return worn(arr(im), 60 + i, 0.30, 0.25, (0.9, 0.88, 0.84))


def shirts(w, h):
    im = Image.new("RGB", (w, h), (52, 47, 42)); d = ImageDraw.Draw(im); n = 7; d.line([(0, 16), (w, 16)], fill=(120, 118, 112), width=6)
    for i in range(n):
        c = tuple(int(x) for x in rng.choice([(206, 200, 186), (60, 72, 86), (150, 62, 50), (92, 116, 104), (34, 34, 38), (190, 150, 90)])); x = (i + 0.5) * w / n; s = w / n * 0.46; y = 26; d.polygon([(x - s * 0.35, y), (x + s * 0.35, y), (x + s * 1.02, y + s * 0.62), (x + s * 0.80, y + s * 0.98), (x + s * 0.60, y + s * 0.80), (x + s * 0.62, y + s * 2.3), (x - s * 0.62, y + s * 2.3), (x - s * 0.60, y + s * 0.80), (x - s * 0.80, y + s * 0.98), (x - s * 1.02, y + s * 0.62)], fill=c)
        k = tuple(int(v * 0.45 + 70) for v in c[::-1]); d.ellipse([x - s * 0.3, y + s * 0.65, x + s * 0.3, y + s * 1.25], fill=k)
    return arr(im) * (0.75 + 0.35 * noise(h, w, 34, 77)[..., None])


def goods(i, w, h):
    """Shelves: boxes, shoes, cans, folded things; the back of each board in shade."""
    r = np.random.default_rng(80 + i); im = Image.new("RGB", (w, h), (46, 40, 34)); d = ImageDraw.Draw(im); rows = 4; pal = [(182, 172, 150), (120, 62, 48), (56, 78, 92), (150, 124, 76), (84, 96, 76), (200, 194, 180), (42, 42, 46), (164, 96, 60)]
    for y in range(rows):
        b = int(h * (y + 1) / rows) - 6; x = 6
        while x < w - 12:
            u = int(r.integers(10, 34)); t = int(r.integers(int(h / rows * 0.35), int(h / rows * 0.82))); c = pal[int(r.integers(8))]; c = tuple(int(v * r.uniform(0.7, 1.1)) for v in c); d.rectangle([x, b - t, x + u, b], fill=c); d.line([(x, b - t), (x, b)], fill=tuple(int(v * 0.6) for v in c), width=2)
            if r.uniform() < 0.6: d.rectangle([x + 4, b - t * 0.7, x + u - 3, b - t * 0.4], fill=pal[int(r.integers(8))])
            x += u + int(r.integers(1, 9))
        d.rectangle([0, b, w, b + 6], fill=(128, 108, 82))
    a = arr(im); s = (np.arange(h) % (h / rows)) / (h / rows); return a * (0.45 + 0.55 * s ** 0.6)[:, None, None]


def menu(w, h):
    im = Image.new("RGB", (w, h), (34, 38, 36)); d = ImageDraw.Draw(im); d.rectangle([4, 4, w - 5, h - 5], outline=(120, 92, 60), width=8); d.text((w / 2, 34), "Today", font=font("script", 38), fill=(226, 220, 200), anchor="mm")
    for i, t in enumerate(("FISH TACO  4", "CLAM CHOWDER  6", "CALAMARI  8", "HALIBUT  12", "LEMONADE  2", "FRIES  3")): d.text((22, 64 + i * 27), t, font=font("road", 22), fill=(206, 202, 188))
    return arr(im) * (0.9 + 0.15 * noise(h, w, 30, 95)[..., None])


def sticker(txt, w, h, back, ink, kind="road", ring=None):
    im = Image.new("RGB", (w, h), back); d = ImageDraw.Draw(im); L = txt.split("|"); s = int(h / (len(L) + 0.35) * 0.82)
    for i, t in enumerate(L): f = font(kind, s); f = font(kind, int(s * min(1, 0.86 * w / d.textlength(t, font=f)))); d.text((w / 2, h * (i + 0.62) / (len(L) + 0.24)), t, font=f, fill=ink, anchor="mm")
    if ring: d.rounded_rectangle([4, 4, w - 5, h - 5], 14, outline=ring, width=5)
    return arr(im)


def main():
    out = np.ones((H, W, 3)); meta = {}

    def put(name, a, x, y): h, w = a.shape[:2]; out[y:y + h, x:x + w] = a; meta[name] = [x, y, w, h]
    put("mural", mural(2048, 512), 0, 0)
    for i in range(8): put(f"poster_{i}", poster(i, 200, 280), 8 + i * 208, 520)
    put("menu", menu(240, 280), 1680, 520); put("white", np.ones((64, 64, 3)), 1960, 520)
    put("shirts", shirts(640, 256), 8, 810)
    for i in range(3): put(f"goods_{i}", goods(i, 440, 330), 664 + i * 452, 810)
    x = 8
    for n, q in (("open", ("OPEN", 200, 90, (18, 18, 22), (232, 74, 52), "shop", (70, 120, 190))), ("hours", ("HOURS|MON-FRI 10-7|SAT 10-9|SUN 11-6", 200, 200, (28, 28, 30), (214, 210, 200))), ("push", ("PUSH", 100, 60, (200, 196, 186), (40, 40, 42))), ("cards", ("CASH|ONLY", 140, 90, (222, 218, 206), (150, 50, 40)))): put(n, sticker(*q), x, 1160); x += q[1] + 12
    s = Image.fromarray((np.clip(out, 0, 1) * 255 + 0.5).astype(np.uint8)); os.makedirs(OUT, exist_ok=True); s.save(os.path.join(OUT, "prints_diff.webp"), quality=88, method=6)
    with open(os.path.join(OUT, "prints.json"), "w", encoding="utf-8", newline="\n") as f: json.dump({"size": [W, H], "prints": meta}, f, indent=1); f.write("\n")


main()
