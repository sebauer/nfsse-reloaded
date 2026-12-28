"""A row of small shops at close range: walls with worn edges and dirt where it gathers, real rooms with goods behind real glass, signs built
like signs, an awning of cloth, and all that hangs on such a building: downpipes, cables, air conditioners, lamps, stickers.
Table: a "shops" entry of "front" with "fine": true. The building stands on y = 0, its front is +z."""
import json
import math
import os

import numpy as np

import california as cal
import things
from kit import Face, occ
from lettering import make_text
from meshlib import Mesh, rgb, rot_y

PI = math.pi
BRONZE, ALU, BLACK, ZINC, RUBBER = (0.055, 0.047, 0.040, 0.0), (0.34, 0.335, 0.32, 0.0), (0.02, 0.02, 0.021, 0.0), (0.27, 0.275, 0.275, 0.0), (0.022, 0.022, 0.022, 0.0)
_prints = None


def print_uv(name, pad=1.5):
    global _prints
    if _prints is None: _prints = json.load(open(os.path.join(things.ASSETS, "prints", "prints.json"), encoding="utf-8"))
    x, y, w, h = _prints["prints"][name]; W, H = _prints["size"]; return (x + pad) / W, (y + pad) / H, (x + w - pad) / W, (y + h - pad) / H


def show(F, name, x0, x1, y0, y1, z, col=(1, 1, 1), room=0.0, yaw=0.0):
    """A print on the wall plane."""
    u0, v0, u1, v1 = print_uv(name); c, s = math.cos(yaw), math.sin(yaw); mx, my = (x0 + x1) / 2, (y0 + y1) / 2; q = [((x - mx) * c - (y - my) * s + mx, (x - mx) * s + (y - my) * c + my, z) for x, y in ((x0, y0), (x1, y0), (x1, y1), (x0, y1))]
    F.quad(q, "rb_print", (*col, room), uv=[(u0, v1), (u1, v1), (u1, v0), (u0, v0)])


def solid(F, x0, x1, y0, y1, z0, z1, col, room=1.0):
    """A plain block inside a room."""
    u = np.mean([print_uv("white")[:2], print_uv("white")[2:]], 0); m = F.m; n0 = len(m.u); F.box(x0, x1, y0, y1, z0, z1, "rb_print", (*col[:3], room), back=True)
    for i in range(n0, len(m.u)): m.u[i] = np.broadcast_to(u, m.u[i].shape).copy(); m.c[i][..., 3] = room


def wall(F, x0, x1, y0, y1, mat, col, holes=(), foot=True, top=True, z=0.0, step=0.42):
    """A wall in small fields whose corners carry the dirt: splashed at the foot, washed down below the coping, in the corners of openings."""
    xs = sorted({x0, x1, *[v for h in holes for v in h[:2]]}); ys = sorted({y0, y1, *[v for h in holes for v in h[2:]], *([y0 + 0.12, y0 + 0.3, y0 + 0.7] if foot else []), *([y1 - 0.12, y1 - 0.35] if top else [])}); cut = lambda q: np.unique(np.concatenate([np.linspace(a, b, max(int(math.ceil((b - a) / step)), 1) + 1) for a, b in zip(q, q[1:]) if b - a > 1e-6]).round(5))
    X, Y = cut(xs), cut(ys); gx, gy = np.meshgrid(X, Y); o = np.zeros_like(gx)
    if foot: o = np.maximum(o, 0.80 * np.exp(-(gy - y0) / 0.22) + 0.22 * np.exp(-(gy - y0) / 0.9))
    if top: o = np.maximum(o, 0.55 * np.exp(-(y1 - gy) / 0.20))
    for a, b, c, d in holes: dx, dy = np.maximum(np.maximum(a - gx, gx - b), 0), np.maximum(np.maximum(c - gy, gy - d), 0); o = np.maximum(o, 0.45 * np.exp(-np.hypot(dx, dy) / 0.16)); o = np.maximum(o, 0.50 * np.exp(-np.abs(np.minimum(np.abs(gx - a), np.abs(gx - b))) / 0.10) * np.exp(-np.maximum(c - gy, 0) / 0.7) * (gy <= c + 0.01))
    v = np.array([F.p(a, b, z) for a, b in zip(gx.ravel(), gy.ravel())]); n = len(X); tr = []
    for j in range(len(Y) - 1):
        for i in range(n - 1):
            mx, my = (X[i] + X[i + 1]) / 2, (Y[j] + Y[j + 1]) / 2
            if any(a < mx < b and c < my < d for a, b, c, d in holes): continue
            k = j * n + i; tr += [(k, k + 1, k + n + 1), (k, k + n + 1, k + n)]
    c = np.tile(rgb(col), (len(v), 1)); c[:, 3] = np.clip(o.ravel(), 0, 0.95); F.m.add(v, tr, c, mat=mat)


def reveal(F, a, b, c, d, depth, mat, col, sill=True):
    q = occ(col, 0.35); s = [((a, c, -depth), (a, c, 0), (a, d, 0), (a, d, -depth)), ((b, c, 0), (b, c, -depth), (b, d, -depth), (b, d, 0)), ((a, d, -depth), (a, d, 0), (b, d, 0), (b, d, -depth))] + ([((a, c, 0), (a, c, -depth), (b, c, -depth), (b, c, 0))] if sill else [])
    for p in s: F.quad(p, mat, q)


def moulding(F, x0, x1, prof, mat, col):
    """A profile [(height, out), ...] along the wall, its ends closed."""
    F.loft([[(x, y, z) for x in np.linspace(x0, x1, 9)] for y, z in prof], mat, col)
    for x in (x0, x1): p = [F.p(x, y, z) for y, z in prof] + [F.p(x, prof[-1][0], prof[0][1]), F.p(x, prof[0][0], prof[0][1])]; F.m.add(p, [(0, i, i + 1) for i in range(1, len(p) - 1)], rgb(col), mat=mat)


def glazing(F, x0, x1, y0, y1, z, frame, nx, bars=(), deep=0.09, bar=0.05):
    """Shop glass between aluminium sections."""
    F.flat(x0, x1, y0, y1, z, "rb_shopglass", (1, 1, 1, 0))
    for u0, u1, v0, v1 in [(x0, x1, y0, y0 + bar), (x0, x1, y1 - bar, y1)] + [(x - bar / 2, x + bar / 2, y0, y1) for x in np.linspace(x0 + bar / 2, x1 - bar / 2, nx + 1)] + [(x0, x1, y - bar / 2, y + bar / 2) for y in bars]: F.box(u0, u1, v0, v1, z - deep / 2, z + deep / 2, "rb_paint", frame, 0.3, back=True)


def awning(F, x0, x1, y, out, drop, col, rng):
    """Canvas over a frame: it sags between the ribs, its edge flutters a little; paler on top, stained along the wall."""
    n = max(int((x1 - x0) / 0.24), 8); xs = np.linspace(x0, x1, n + 1); ribs = max(int(round((x1 - x0) / 1.5)), 1); sag = lambda x: 0.055 * np.abs(np.sin(PI * (x - x0) / (x1 - x0) * ribs)); C = np.array(rgb(col)); rows, cols = [], []
    for t in (0.0, 0.2, 0.5, 0.8, 1.0): rows.append([(x, y - drop * t - sag(x) * math.sin(PI * t * 0.9) - 0.02 * t, 0.03 + out * t) for x in xs]); cols.append((*(C[:3] * (0.80 + 0.25 * t)), 0.55 * (1 - t) ** 2))
    F.loft(rows, "rb_fabric", cols); w = rng.normal(0, 0.012, n + 1)
    F.loft([rows[-1], [(x, y - drop - 0.14, out + 0.02 + a) for x, a in zip(xs, w)], [(x, y - drop - 0.27 - 0.025 * abs(math.sin(x * 9.0)), out + 0.01 + a * 2) for x, a in zip(xs, w)]], "rb_fabric", [(*(C[:3] * 0.95), 0.1), (*(C[:3] * 0.9), 0.15), (*(C[:3] * 0.7), 0.35)])
    for x in np.linspace(x0 + 0.02, x1 - 0.02, ribs + 1): F.m.use("rb_metal").bar(F.p(x, y - drop - 0.05, out - 0.02), F.p(x, y - 0.03, 0.02), 0.014, ZINC); F.m.bar(F.p(x, y - drop - 0.05, out - 0.02), F.p(x, y - drop - 0.35, 0.02), 0.012, ZINC)
    F.m.bar(F.p(x0, y - drop - 0.05, out - 0.02), F.p(x1, y - drop - 0.05, out - 0.02), 0.014, ZINC); F.m.use("rb_solid")


def cable(F, pts, r=0.009, sag=0.0, col=BLACK):
    """A cable clipped to the wall from point to point."""
    for a, b in zip(pts, pts[1:]): a, b = np.array(a, float), np.array(b, float); t = np.linspace(0, 1, 7 if sag else 2); q = [F.p(*(a + (b - a) * k - (0, sag * 4 * k * (1 - k), 0))) for k in t]; F.m.tube(q, [r] * len(q), col, 4, False, False, mat="rb_metal")


def fit_text(name, high, wide, font="shop"):
    v, _ = make_text(name, 1.0, 0.1, True, font); return min(high, wide / max(np.ptp(v[:, 0]), 1e-6))


def letters(b, F, name, x, y, z, high, wide, face, side, depth=0.13, font="shop"):
    """Channel letters: dark returns, a slightly smaller face let into them, standing clear of the wall on a raceway."""
    s = fit_text(name, high, wide, font); R = np.stack([F.r, [0, 1, 0], F.o], 1); v, f = make_text(name, s, depth, False, font); v = np.array(v); lo = v[:, 2].min(); F.m.add((v - (0, 0, lo)) @ R.T + F.p(x, y, z), f, occ(side, 0.15), mat="rb_paint")
    v, f = make_text(name, s, 0.02, True, font); v = np.array(v); F.m.add(v * (1, 1, 0) @ R.T + F.p(x, y, z + depth + 0.004), f, rgb(face), mat="rb_paint"); return s


def room(F, x0, x1, depth, h, kind, rng, z0):
    """What is behind the glass: floor, walls, a ceiling with tubes, goods. All of it is lit by the room itself (rb_print, a = 1)."""
    wood, plaster, dark = (0.24, 0.17, 0.11), (0.44, 0.41, 0.36), (0.16, 0.15, 0.14); W = x1 - x0; box = lambda *a, col=wood, r=1.0: solid(F, *a, col, r)
    box(x0, x1, -0.02, 0.03, z0 - depth, z0, col=(0.20, 0.17, 0.14)); box(x0, x1, h - 0.05, h, z0 - depth, z0, col=(0.34, 0.335, 0.32)); box(x0 - 0.05, x0 + 0.02, 0, h, z0 - depth, z0, col=plaster); box(x1 - 0.02, x1 + 0.05, 0, h, z0 - depth, z0, col=plaster); box(x0, x1, 0, h, z0 - depth - 0.05, z0 - depth, col=plaster)
    for i, x in enumerate(np.arange(x0 + 1.2, x1 - 0.8, 2.6)):
        for z in (z0 - 1.6, z0 - 4.0): box(x, x + 1.25, h - 0.13, h - 0.06, z - 0.09, z, col=(3.2, 3.2, 3.0) if (i + int(z)) % 4 else (0.5, 0.5, 0.48))
    zb = z0 - depth + 0.02
    if kind == "skate":
        for i, x in enumerate(np.arange(x0 + 0.3, x1 - 2.4, 2.55)): show(F, f"goods_{i % 3}", x, x + 2.4, 0.25, 2.3, zb + 0.34, (1, 1, 1), 1.0); box(x - 0.04, x + 2.44, 0.2, 2.36, zb, zb + 0.32)
        show(F, "shirts", x0 + 0.6, x0 + 4.6, 1.15, 2.55, z0 - 2.6, (1.1, 1.1, 1.1), 0.9)
        for i in range(5):                                                                  # boards leaning in the window
            x = x0 + 0.55 + 0.42 * i; c = [(0.42, 0.10, 0.06), (0.46, 0.38, 0.22), (0.06, 0.22, 0.27), (0.50, 0.48, 0.42), (0.10, 0.10, 0.11)][i]; n = 11; t = np.linspace(-1, 1, n); w = 0.20 * np.sqrt(np.maximum(1 - np.abs(t) ** 3.2, 0)) + 0.01; y = 1.10 + 0.86 * t; zz = z0 - 0.50 - 0.10 * t + 0.03 * t ** 2; n0 = len(F.m.u)
            F.loft([[(x + s * a, b, c2) for a, b, c2 in zip(w, y, zz)] for s in (-1, 0, 1)], "rb_print", (*c, 0.6)); u = np.mean([print_uv("white")[:2], print_uv("white")[2:]], 0)
            for j in range(n0, len(F.m.u)): F.m.u[j] = np.broadcast_to(u, F.m.u[j].shape).copy()
        box(x0 + 0.3, x0 + W * 0.42, 0.0, 0.32, z0 - 0.95, z0 - 0.18, col=(0.30, 0.22, 0.14), r=0.6)
        for i in range(6): x = x1 - 0.7 - 0.55 * i; box(x - 0.16, x + 0.16, 0.42, 0.55, z0 - 0.62, z0 - 0.34, col=[(0.45, 0.42, 0.36), (0.36, 0.08, 0.05), (0.08, 0.09, 0.11)][i % 3], r=0.6)
        box(x1 - 4.2, x1 - 0.3, 0.0, 0.40, z0 - 0.95, z0 - 0.18, col=(0.30, 0.22, 0.14), r=0.6); box(x0 + W * 0.3, x0 + W * 0.62, 0, 1.05, z0 - 4.6, z0 - 4.0, col=(0.14, 0.11, 0.09))
    else:
        for i, x in enumerate(np.arange(x0 + 1.1, x1 - 0.9, 2.05)):                               # tables, chairs, lamps over them
            for z in (z0 - 1.15, z0 - 3.4):
                q = rng.normal(0, 0.08); box(x - 0.42, x + 0.42, 0.72, 0.76, z - 0.42 + q, z + 0.42 + q, col=(0.34, 0.24, 0.15), r=0.8); box(x - 0.04, x + 0.04, 0, 0.72, z - 0.04 + q, z + 0.04 + q, col=dark)
                for s in (-0.72, 0.72): box(x + s - 0.19, x + s + 0.19, 0.42, 0.46, z - 0.19 + q, z + 0.19 + q, col=(0.28, 0.07, 0.045), r=0.8); box(x + s * 1.24 - 0.02, x + s * 1.24 + 0.02, 0.42, 0.88, z - 0.18 + q, z + 0.18 + q, col=(0.28, 0.07, 0.045), r=0.8); [box(x + s + a - 0.015, x + s + a + 0.015, 0, 0.42, z + c - 0.015 + q, z + c + 0.015 + q, col=dark) for a in (-0.17, 0.17) for c in (-0.17, 0.17)]
                box(x - 0.13, x + 0.13, 1.95, 2.12, z - 0.13, z + 0.13, col=(2.6, 1.9, 1.0) if i % 3 else (0.4, 0.3, 0.2)); box(x - 0.006, x + 0.006, 2.12, h, z - 0.006, z + 0.006, col=dark)
        box(x0 + 0.6, x1 - 0.6, 0, 1.1, zb + 0.7, zb + 1.3, col=(0.16, 0.24, 0.24)); show(F, "menu", x0 + 1.6, x0 + 2.6, 1.6, 2.75, zb + 0.03, (1.4, 1.4, 1.4), 1.0); show(F, "goods_1", x0 + 3.4, x0 + 6.6, 1.5, 2.6, zb + 0.05, (0.9, 0.9, 0.9), 1.0)


def shops(sh, w, d, col, acc, names, seed, art=True):
    b = cal.B(sh, w, d, col, acc, seed); m = b.m; rng = np.random.default_rng(7000 + seed); (front, _), (right, _), (left, _), (back, _) = b.faces(w, d); g, H = 4.35, 5.45; W = w / len(names); wallc = [np.array(rgb(b.col)[:3]) * k for k in ((0.80, 0.79, 0.76), (0.62, 0.645, 0.62))]; trim = (0.34, 0.33, 0.30, 0.0); tile = [(0.024, 0.058, 0.062, 0.0), (0.090, 0.034, 0.027, 0.0)]
    for i, name in enumerate(names):
        x0, x1 = -w / 2 + i * W, -w / 2 + (i + 1) * W; skate = i % 2 == 0; c = (*wallc[i % 2], 0.0); e = 0.55; a, z1 = x0 + e, x1 - e; door = a + (z1 - a) * (0.60 if skate else 0.34); dw, rec, top = 0.92, 1.05, 3.12; fr = BRONZE if skate else ALU; t = tile[i % 2]; zg = -0.16
        wall(front, x0, x1, 0, H, "rb_stucco", c, [(a, z1, 0.0, top)]); reveal(front, a, z1, 0.0, top, 0.20, "rb_stucco", c, False)
        for u0, u1 in ((a, door - dw), (door + dw, z1)):                                                     # bulkhead with tiles, display window, transom
            front.box(u0, u1, 0.0, 0.50, -0.30, -0.07, "rb_tile", occ(t, 0.12)); front.box(u0, u1, 0.50, 0.555, -0.32, -0.04, "rb_stone", trim); glazing(front, u0, u1, 0.555, 2.42, zg, fr, max(int(round((u1 - u0) / 1.75)), 1))
            if skate: glazing(front, u0, u1, 2.46, top, zg, fr, max(int(round((u1 - u0) / 0.88)), 1))
            else: front.box(u0, u1, 2.42, top, -0.22, -0.13, "rb_tile", (0.075, 0.095, 0.100, 0.1))                 # glass bricks, painted over once
        for s in (-1, 1):                                                                                     # the splayed entrance: glass at both sides, terrazzo, the door
            F = Face(m, front.p(door + s * dw, 0, zg - rec / 2), PI / 2 * -s, 3); F.box(-rec / 2, rec / 2, 0, 0.50, -0.05, 0.05, "rb_tile", occ(t, 0.35)); glazing(F, -rec / 2, rec / 2, 0.52, 2.42, 0.0, fr, 1)
        front.quad([(door - dw, 0.012, zg - rec), (door + dw, 0.012, zg - rec), (door + dw, 0.012, 0.02), (door - dw, 0.012, 0.02)], "rb_granite", (0.21, 0.195, 0.175, 0.25)); front.quad([(door - dw, 2.44, zg - rec), (door - dw, 2.44, zg), (door + dw, 2.44, zg), (door + dw, 2.44, zg - rec)], "rb_stucco", occ(c, 0.6)); front.box(door - dw, door + dw, 2.42, top, -0.24, zg + 0.02, "rb_paint" if skate else "rb_tile", occ(fr if skate else (0.075, 0.095, 0.100, 0), 0.2))
        glazing(front, door - dw, door + dw, 0.02, 2.42, zg - rec, fr, 2, (2.12,)); front.box(door + 0.05, door + 0.09, 0.85, 1.35, zg - rec + 0.05, zg - rec + 0.10, "rb_metal", ZINC, back=True); show(front, "push", door + 0.14, door + 0.30, 1.12, 1.21, zg - rec + 0.012)
        room(front, a, z1, 6.2, top, "skate" if skate else "grill", rng, zg - 0.06)
        for u0, u1, y0, y1 in ((a, door - dw, 0.50, 0.50), (door + dw, z1, 0.50, 0.50)): front.quad([(u0, 0.51, -1.0), (u1, 0.51, -1.0), (u1, 0.51, -0.2), (u0, 0.51, -0.2)], "rb_wood", (0.20, 0.15, 0.10, 0.4))
        # stuck to the glass from inside, a little crooked
        P = [("open", door - dw - 1.05, 1.35, 0.62), ("poster_0" if skate else "poster_2", a + 0.25, 1.05, 0.55), ("poster_4" if skate else "poster_7", a + 0.92, 1.12, 0.50), ("poster_5" if skate else "menu", z1 - 0.85, 1.00, 0.58), ("hours", door + dw + 0.18, 1.25, 0.34), ("poster_6" if skate else "poster_1", z1 - 1.75, 1.55, 0.46), ("cards", door + dw + 0.18, 1.02, 0.26)]
        for n, x, y, wd in P:
            u0, v0, u1, v1 = print_uv(n); hh = wd * (v1 - v0) * 1536 / ((u1 - u0) * 2048)
            if a < x and x + wd < z1: show(front, n, x, x + wd, y, y + hh, zg - 0.012, (1.6, 1.6, 1.6) if n == "open" else (0.92, 0.92, 0.92), 0.9 if n == "open" else 0.15, rng.normal(0, 0.02))
        # the sign band
        cx = (x0 + x1) / 2
        if skate:
            awning(front, a - 0.12, z1 + 0.12, 3.52, 1.25, 0.62, (0.150, 0.046, 0.040), rng); s = fit_text(name, 0.62, W * 0.52); v, _ = make_text(name, s, 0.1, True); half = np.ptp(v[:, 0]) / 2; front.box(cx - half - 0.12, cx + half + 0.12, 4.02, 4.16, 0.0, 0.10, "rb_paint", occ(trim, 0.1)); letters(b, front, name, cx, 3.86, 0.10, 0.62, W * 0.52, (0.215, 0.048, 0.036, 0), (0.030, 0.026, 0.024, 0))
            cable(front, [(cx + half + 0.1, 4.09, 0.03), (cx + half + 0.55, 4.09, 0.03), (cx + half + 0.55, 5.2, 0.03)], 0.014, 0, (0.30, 0.29, 0.27, 0))
        else:
            sw = W * 0.60; front.box(cx - sw / 2, cx + sw / 2, 3.45, 4.42, 0.05, 0.27, "rb_paint", (0.10, 0.095, 0.09, 0.05), back=True); front.box(cx - sw / 2 + 0.06, cx + sw / 2 - 0.06, 3.51, 4.36, 0.26, 0.275, "rb_paint", (0.45, 0.40, 0.31, 0.0)); s = fit_text(name, 0.46, sw * 0.62); v, f = make_text(name, s, 0.01, True); front.m.add(np.array(v) * (1, 1, 0) + front.p(cx + 0.35, 3.72, 0.279), f, (0.030, 0.105, 0.120, 0), mat="rb_paint")
            an = np.linspace(0, 2 * PI, 17)[:-1]; fx = cx - sw * 0.40; fish = [(fx + 0.36 * math.cos(q), 3.93 + 0.17 * math.sin(q)) for q in an]; front.m.add([front.p(x, y, 0.279) for x, y in fish], [(0, k, k + 1) for k in range(1, 15)], (0.30, 0.085, 0.05, 0), mat="rb_paint"); front.m.add([front.p(fx + 0.30, 3.93, 0.279), front.p(fx + 0.58, 4.10, 0.279), front.p(fx + 0.58, 3.76, 0.279)], [(0, 2, 1)], (0.30, 0.085, 0.05, 0), mat="rb_paint")
            for x in np.linspace(cx - sw * 0.36, cx + sw * 0.36, 4): m.tube([front.p(x, 4.62, 0.0), front.p(x, 4.86, 0.18), front.p(x, 4.84, 0.52), front.p(x, 4.66, 0.62)], [0.014] * 4, BLACK, 5, True, False, mat="rb_metal"); m.use("rb_paint").revolve([(0.035, 0.10), (0.05, 0.06), (0.14, 0.0)], (0.045, 0.085, 0.075, 0.0), 12, True, front.p(x, 4.58, 0.64)); m.use("rb_solid")
            front.box(a - 0.05, z1 + 0.05, 3.10, 3.24, 0.0, 0.95, "rb_concrete", occ(trim, 0.15), 0.6); front.box(a - 0.05, z1 + 0.05, 3.08, 3.27, 0.95, 1.0, "rb_metal", occ(ZINC, 0.1))
            # a blade sign on brackets
            bx = x1 - 0.30; B = Face(m, front.p(bx, 0, 0.75), PI / 2, 5)
            for q in (B, Face(m, front.p(bx, 0, 0.75), -PI / 2, 5)): q.box(-0.45, 0.45, 3.42, 4.02, 0.0, 0.045, "rb_paint", (0.030, 0.085, 0.095, 0)); v, f = make_text("Grill", 0.24, 0.01, True, "script"); q.m.add(np.array(v) * (1, 1, 0) @ np.stack([q.r, [0, 1, 0], q.o], 1).T + q.p(0, 3.60, 0.05), f, (0.55, 0.48, 0.34, 0), mat="rb_paint")
            m.bar(front.p(bx, 4.08, 0), front.p(bx, 4.08, 1.25), 0.02, BLACK, 5)
    # parapet: a stepped middle, a cap of folded sheet, scuppers, downpipes
    cap = (0.085, 0.105, 0.115, 0.0); steps = ((-w / 2 - 0.05, w / 2 + 0.05, H),); mid = w * 0.17
    front.box(-mid, mid, H, H + 0.55, -0.26, 0.0, "rb_stucco", (*wallc[0], 0.05), back=True); moulding(front, -mid - 0.05, mid + 0.05, [(H + 0.55, -0.30), (H + 0.62, -0.30), (H + 0.62, 0.05), (H + 0.605, 0.07), (H + 0.50, 0.07), (H + 0.50, 0.035)], "rb_metal", cap)
    for u0, u1 in ((-w / 2 - 0.05, -mid), (mid, w / 2 + 0.05)): moulding(front, u0, u1, [(H, -0.30), (H + 0.07, -0.30), (H + 0.07, 0.05), (H + 0.055, 0.07), (H - 0.05, 0.07), (H - 0.05, 0.035)], "rb_metal", cap)
    moulding(front, -w / 2, w / 2, [(4.98, 0.0), (5.00, 0.05), (5.06, 0.09), (5.10, 0.09), (5.11, 0.0)], "rb_stucco", (*(np.array(wallc[0]) * 0.92), 0.12)); front.flat(-0.03, 0.03, 0.0, H, 0.004, "rb_stucco", occ(np.array(wallc[1]) * 0.55, 0.7))
    for F, L in ((right, d), (left, d), (back, w)): F.box(-L / 2, L / 2, H - 1.0, H, -0.25, -0.01, "rb_stucco", occ(b.col, 0.2), back=True); moulding(F, -L / 2, L / 2, [(H, -0.30), (H + 0.07, -0.30), (H + 0.07, 0.05), (H + 0.055, 0.07), (H - 0.05, 0.07), (H - 0.05, 0.035)], "rb_metal", cap)
    b.slab(-w / 2 + 0.2, w / 2 - 0.2, -d / 2 + 0.2, d / 2 - 0.2, H - 0.85, "rb_concrete", occ((0.30, 0.29, 0.27), 0.15)); pipe = lambda F, x, y0, y1, z=0.10, tint=(0.95, 0.95, 0.95): [things.add(m, "downpipe", F.p(x, y, z), np.stack([F.r, [0, 1, 0], F.o], 1), 0.62 * np.array([1, 1.0, 1]) if False else 0.62, tint, 0.0) for y in np.arange(y0, y1, 0.62)]
    for x in (-w / 2 + 0.22, w / 2 - 0.22): pipe(front, x, 0.10, 4.55); things.add(m, "gutter_outlet", front.p(x, 4.62, 0.12), np.stack([front.r, [0, 1, 0], front.o], 1), 0.85, (0.9, 0.9, 0.9)); m.use("rb_metal"); [front.box(x - 0.07, x + 0.07, y, y + 0.03, 0, 0.17, "rb_metal", ZINC) for y in (1.1, 2.6, 4.1)]; m.use("rb_solid")
    # the roof's machines, seen over the parapet
    y = H - 0.85
    for k, (x, z, s, yaw) in enumerate(((-w * 0.30, 1.5, 1.75, 0.1), (w * 0.10, -2.0, 1.75, PI + 0.05), (w * 0.33, 2.6, 1.3, 0.0))): things.add(m, "aircon_old" if k % 2 else "aircon", (x, y + 0.45, z), rot_y(yaw), s, (0.80, 0.79, 0.75), 0.2); b.block(x, y, z, 1.6 * s * 0.55, 0.5, 0.8, "rb_wood", (0.12, 0.10, 0.08, 0.2))
    m.use("rb_metal"); m.box(-w * 0.10, y + 0.35, 0.5, 5.2, 0.48, 0.55, occ(ZINC, 0.1)); m.box(-w * 0.10 + 2.6, y + 0.0, 0.5, 0.7, 1.5, 0.7, occ(ZINC, 0.05))
    for x, z, r, h in ((-w * 0.42, 3.0, 0.07, 1.5), (w * 0.22, 4.4, 0.10, 1.3), (w * 0.26, 4.0, 0.05, 1.75), (-w * 0.2, 4.2, 0.16, 1.2)): m.revolve([(r, y), (r, y + h), (r * 1.9, y + h + 0.03), (r * 1.7, y + h + 0.16), (0.01, y + h + 0.22)], occ(ZINC, 0.1), 10, True, (x, 0, z))
    m.bar((w * 0.40, y, 5.4), (w * 0.40, y + 3.6, 5.4), 0.022, ZINC, 5); [m.bar((w * 0.40 - a, y + h, 5.4), (w * 0.40 + a, y + h, 5.4), 0.008, ZINC, 3) for h, a in ((3.5, 0.35), (3.25, 0.5), (3.0, 0.65), (2.75, 0.8))]; m.revolve([(0.0, 0.0), (0.22, 0.05), (0.38, 0.16)], (0.42, 0.42, 0.40, 0.0), 14, True, (-w * 0.36, y + 1.25, 6.2)); m.bar((-w * 0.36, y, 6.2), (-w * 0.36, y + 1.3, 6.2), 0.03, ZINC, 5); m.use("rb_solid")
    cable(front, [(-w / 2 + 0.1, 4.90, 0.02), (-w * 0.3, 4.90, 0.02), (-w * 0.12, 4.90, 0.02), (w * 0.08, 4.90, 0.02), (w * 0.3, 4.90, 0.02), (w / 2 - 0.1, 4.90, 0.02)], 0.010, 0.035); cable(front, [(-w * 0.3, 4.93, 0.02), (w * 0.08, 4.93, 0.02), (w / 2 - 0.1, 4.93, 0.02)], 0.007, 0.06)
    # the side walls: one painted, with its own share of pipes
    for F, painted in ((left, art), (right, False)):
        L = d; holes = [] if painted else [(-L / 2 + 2.4, -L / 2 + 3.6, 1.75, 2.65), (1.2, 2.4, 1.75, 2.65)]; wall(F, -L / 2, L / 2, 0, H, "rb_stucco", (*wallc[0 if F is left else 1], 0), holes)
        for a, z1, y0, y1 in holes:
            reveal(F, a, z1, y0, y1, 0.18, "rb_stucco", rgb(b.col)); F.glass(a, z1, y0, y1, -0.17, (a - 1, 3, 0, 3, int(a + 9), 1)); F.box(a - 0.05, z1 + 0.05, y0 - 0.07, y0, 0, 0.09, "rb_concrete", occ(trim, 0.2)); [F.box(x - 0.009, x + 0.009, y0, y1, 0.03, 0.05, "rb_metal", BLACK) for x in np.linspace(a + 0.05, z1 - 0.05, 9)]
        if painted:
            n = 24; xs = np.linspace(-L / 2 + 0.35, L / 2 - 0.35, n + 1); u0, v0, u1, v1 = print_uv("mural"); ys = (0.35, 1.2, 2.4, 3.6, 4.62); v = [F.p(x, q, 0.010) for q in ys for x in xs]; uv = [(u0 + (u1 - u0) * i / n, v1 + (v0 - v1) * (q - ys[0]) / (ys[-1] - ys[0])) for q in ys for i in range(n + 1)]; tr = [t for j in range(4) for i in range(n) for k in [j * (n + 1) + i] for t in ((k, k + 1, k + n + 2), (k, k + n + 2, k + n + 1))]; m.add(v, tr, (0.92, 0.92, 0.92, 0), uv=np.array(uv), mat="rb_print")
        s = 1 if painted else -1; x = s * (L / 2 - 1.3); R = np.stack([F.r, [0, 1, 0], F.o], 1); things.add(m, "utility", F.p(x, 0.02, 0.24), R, 0.95, (0.80, 0.84, 0.82), 0.5);
        if not painted:
            things.add(m, "aircon_old", F.p(x - s * 2.3, 2.9, 0.30), R, 0.9, (0.85, 0.84, 0.80))
            for q in (-0.3, 0.3): u = x - s * 2.3 + q; m.use("rb_metal").bar(F.p(u, 2.9, 0), F.p(u, 2.9, 0.5), 0.016, ZINC); m.bar(F.p(u, 2.55, 0), F.p(u, 2.9, 0.42), 0.014, ZINC); m.use("rb_solid")
        cable(F, [(x + 0.1, 1.05, 0.03), (x + 0.1, 4.95, 0.03), (-s * (L / 2 - 0.3), 4.95, 0.03)], 0.022, 0, (0.26, 0.255, 0.24, 0)); cable(F, [(x - 0.12, 1.05, 0.03), (x - 0.12, 3.9, 0.03), (x - s * 1.4, 4.75, 0.03)], 0.012, 0.0); pipe(F, -s * (L / 2 - 0.35), 0.10, 4.9)
        F.box(x + s * 0.55 - 0.14, x + s * 0.55 + 0.14, 1.35, 1.80, 0, 0.13, "rb_metal", (0.22, 0.225, 0.22, 0.1)); m.use("rb_metal").revolve([(0.09, 0.0), (0.09, 0.09), (0.0, 0.10)], (0.10, 0.10, 0.10, 0), 12, True, F.p(x + s * 0.55, 1.86, 0.10)); m.use("rb_solid")
    wall(back, -w / 2, w / 2, 0, H, "rb_stucco", b.col); b.top = H
    for u, k in ((-w / 2 + 0.9, "can"), (w / 2 - 0.8, "carton"), (w / 2 - 1.25, "carton")): things.add(m, k, front.p(u, 0.0, 0.42), rot_y(u), 0.95 if k == "can" else 0.9, (0.9, 0.9, 0.9), 0.8)
    return b


def fittings(b, w, d, H, seed, floor=3.1, ground=3.6):
    """What a few decades screw to a house ("fine": true on another type of the front row): downpipes, cables, air conditioners under the
    side windows, meters, stickers of dirt below the sills, machines on the roof."""
    m = b.m; rng = np.random.default_rng(7700 + seed); (front, _), (right, _), (left, _), _ = b.faces(w, d); R = lambda F: np.stack([F.r, [0, 1, 0], F.o], 1)
    for F, L in ((front, w), (right, d), (left, d)):
        for x in (-L / 2 + 0.18, L / 2 - 0.18):
            if F is front or rng.uniform() < 0.5:
                for y in np.arange(0.1, H - 0.9, 0.62): things.add(m, "downpipe", F.p(x, y, 0.09), R(F), 0.62, (0.85, 0.85, 0.84))
                things.add(m, "gutter_outlet", F.p(x, H - 0.85, 0.11), R(F), 0.8, (0.8, 0.8, 0.8)); [F.box(x - 0.07, x + 0.07, y, y + 0.03, 0, 0.16, "rb_metal", ZINC) for y in np.arange(1.2, H - 1.0, 1.9)]
        cable(F, [(x, ground - 0.12 + 0.03 * (i % 2), 0.02) for i, x in enumerate(np.linspace(-L / 2 + 0.2, L / 2 - 0.2, max(int(L / 3.2), 2)))], 0.011, 0.05)
        moulding(F, -L / 2, L / 2, [(H, -0.32), (H + 0.07, -0.32), (H + 0.07, 0.05), (H + 0.055, 0.07), (H - 0.05, 0.07), (H - 0.05, 0.03)], "rb_metal", (0.10, 0.10, 0.10, 0.0))
    for F in (right, left):
        for k in range(4):
            x, y = rng.uniform(-0.38, 0.38) * d, ground + floor * int(rng.integers(0, max(int((H - ground) / floor), 1))) + 0.12; things.add(m, "aircon_old" if k % 2 else "aircon", F.p(x, y, 0.30), R(F), 0.9, (0.82, 0.81, 0.78))
            for q in (-0.3, 0.3): m.use("rb_metal").bar(F.p(x + q, y, 0), F.p(x + q, y, 0.5), 0.016, ZINC); m.use("rb_solid")
            cable(F, [(x + 0.42, y + 0.3, 0.03), (x + 0.62, y + 0.3, 0.03), (x + 0.62, H - 0.2, 0.03)], 0.014, 0, (0.30, 0.29, 0.27, 0))
        x = d * 0.36 * (1 if F is left else -1); things.add(m, "utility", F.p(x, 0.02, 0.24), R(F), 1.0, (0.78, 0.80, 0.78), 0.5); cable(F, [(x, 1.1, 0.03), (x, ground + 0.6, 0.03)], 0.022, 0, (0.26, 0.255, 0.24, 0))
    for k in range(3): things.add(m, "aircon_old", (rng.uniform(-0.35, 0.35) * w, H - 0.55, rng.uniform(0.0, 0.32) * d), rot_y(rng.uniform(0, 6)), 1.6, (0.78, 0.77, 0.74), 0.2)
