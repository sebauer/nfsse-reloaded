"""The building kit of the Rebuilt look: walls with real openings, framed windows, balconies, railings, ground floors, roofs;
and whole hotels and houses put together from it. A building stands on y = 0, its front is +z. Materials are the names of
data/rebuilt/surfaces.json with "rb_" in front; the fourth colour channel is occlusion (rb_glass: 1 = lobby or shop)."""
import math

import numpy as np

from meshlib import Mesh, rgb, shade

PI = math.pi
FLOOR = 3.3
ROOF = (0.27, 0.125, 0.075, 0.0)


def occ(c, o):
    q = rgb(c).copy(); q[3] = o
    return q


class Face:
    """One upright wall plane: x to the right seen from inside, y up, z outwards (0 = the wall's surface)."""

    def __init__(self, m, at, yaw, ident=0):
        self.m, self.at, self.id = m, np.asarray(at, float), ident
        self.o = np.array([math.sin(yaw), 0, math.cos(yaw)]); self.r = np.array([math.cos(yaw), 0, -math.sin(yaw)])

    def p(self, x, y, z=0.0):
        return self.at + self.r * x + np.array([0, y, 0]) + self.o * z

    def quad(self, pts, mat, col, uv=None):
        self.m.add([self.p(*q) for q in pts], [(0, 1, 2), (0, 2, 3)], np.asarray(col) if np.ndim(col) == 2 else rgb(col), uv=uv, mat=mat)

    def flat(self, x0, x1, y0, y1, z, mat, col, uv=None):
        if x1 - x0 > 1e-4 and y1 - y0 > 1e-4: self.quad([(x0, y0, z), (x1, y0, z), (x1, y1, z), (x0, y1, z)], mat, col, uv)

    def box(self, x0, x1, y0, y1, z0, z1, mat, col, under=0.35, back=False):
        """A block on the wall, without its back; its underside is a little darker."""
        c = rgb(col); v = [self.p(x, y, z) for z in (z0, z1) for y in (y0, y1) for x in (x0, x1)]                    # 0..3 back, 4..7 front
        q = [(4, 5, 7, 6), (0, 4, 6, 2), (5, 1, 3, 7), (6, 7, 3, 2)] + ([(1, 0, 2, 3)] if back else [])
        self.m.add(v, [t for a in q for t in ((a[0], a[1], a[2]), (a[0], a[2], a[3]))], c, mat=mat)
        self.m.add(v, [(0, 1, 5), (0, 5, 4)], occ(c, max(c[3], under)), mat=mat)

    def glass(self, x0, x1, y0, y1, z, room, tint=(0.75, 0.82, 0.80), kind=0.0):
        """A pane; `room` = (x at the left of the room behind, its width, its floor's height, its height, index across, index up)."""
        rx, rw, ry, rh, i, j = room; u = lambda x: (i % 60) + 64 * (self.id % 8) + (x - rx) / rw; v = lambda y: (j % 60) + 1 - (y - ry) / rh
        self.flat(x0, x1, y0, y1, z, "rb_glass", np.append(tint, kind), uv=[(u(x0), v(y0)), (u(x1), v(y0)), (u(x1), v(y1)), (u(x0), v(y1))])

    def window(self, x0, x1, y0, y1, depth, room, frame, nx=2, transom=0.0, bar=0.055, kind=0.0, tint=(0.75, 0.82, 0.80), simple=False):
        """Glass `depth` behind the wall's surface with frame, posts and an optional transom at a share of the height."""
        z = -depth; self.glass(x0, x1, y0, y1, z, room, tint, kind)
        if simple: return
        a, b = z, z + 0.06; f = frame
        for u0, u1, v0, v1 in [(x0, x1, y0, y0 + bar), (x0, x1, y1 - bar, y1)] + [(x - bar / 2, x + bar / 2, y0, y1) for x in np.linspace(x0 + bar / 2, x1 - bar / 2, nx + 1)] + ([(x0, x1, y0 + (y1 - y0) * transom, y0 + (y1 - y0) * transom + bar)] if transom else []):
            self.box(u0, u1, v0, v1, a, b, "rb_paint", f, 0.2)

    def wall(self, x0, x1, y0, y1, hole, depth, mat, col, reveal=None):
        """Wall with one opening (x0, x1, y0, y1) and its reveals."""
        a, b, c, d = hole; col = rgb(col); rv = occ(col if reveal is None else reveal, 0.30)
        self.flat(x0, a, y0, y1, 0, mat, col); self.flat(b, x1, y0, y1, 0, mat, col); self.flat(a, b, y0, c, 0, mat, col); self.flat(a, b, d, y1, 0, mat, col)
        for q in ([(a, c, -depth), (a, c, 0), (a, d, 0), (a, d, -depth)], [(b, c, 0), (b, c, -depth), (b, d, -depth), (b, d, 0)], [(a, d, -depth), (a, d, 0), (b, d, 0), (b, d, -depth)], [(a, c, 0), (a, c, -depth), (b, c, -depth), (b, c, 0)]):
            self.quad(q, mat, rv)

    def loft(self, rows, mat, col):
        """Skin through rows of points [(x, y, z), ...]; `col`: one, or one per row."""
        n = len(rows[0]); v = np.array([self.p(*q) for r in rows for q in r]); c = np.repeat(np.array([rgb(k) for k in col]), n, 0) if isinstance(col, list) else rgb(col)
        i = np.arange(n - 1); tr = np.concatenate([np.concatenate([np.stack([k * n + i, k * n + i + 1, (k + 1) * n + i + 1], 1), np.stack([k * n + i, (k + 1) * n + i + 1, (k + 1) * n + i], 1)]) for k in range(len(rows) - 1)])
        self.m.add(v, tr, c, mat=mat)

    def railing(self, line, y, kind, col, h=1.05):
        """A balustrade along [(x, z), ...]: "glass" panes under a rail, or "bars"."""
        line = np.asarray(line, float); L = lambda dy, dz=0.0: [(x, y + dy, z + dz) for x, z in line]
        rail = [L(h - 0.05, 0.03), L(h, 0.03), L(h, -0.03), L(h - 0.05, -0.03)]; self.loft(rail, "rb_metal", col)
        if kind == "glass":
            self.loft([L(0.06), L(h - 0.06)], "rb_pane", (0.60, 0.72, 0.70, 0)); return
        self.loft([L(0.10, 0.015), L(0.13, 0.015)], "rb_metal", col); d = np.concatenate([[0], np.cumsum(np.hypot(*np.diff(line, axis=0).T))])
        for t in np.arange(0.0, d[-1], 0.125):
            x, z = np.interp(t, d, line[:, 0]), np.interp(t, d, line[:, 1]); self.flat(x - 0.011, x + 0.011, y + 0.1, y + h - 0.05, z, "rb_metal", col)

    def balcony(self, x0, x1, y, depth, col, rail, rcol, thick=0.20, soffit=None, edge=None, sides=True):
        """Slab and railing; `depth`: a number or a list of (x, depth) for a curved front."""
        pts = [(x0, depth), (x1, depth)] if np.ndim(depth) == 0 else list(depth); f = lambda yy, dz=0.0: [(x, yy, max(z + dz, 0)) for x, z in pts]; back = lambda yy: [(x, yy, 0.0) for x, _ in pts]
        c = rgb(col); e = c if edge is None else rgb(edge)
        self.loft([back(y), f(y)], "rb_concrete", occ((0.52, 0.49, 0.44), 0.25)); self.loft([f(y), f(y - thick)], "rb_stucco", e)
        self.loft([f(y - thick), back(y - thick)], "rb_wood" if soffit == "wood" else "rb_stucco", [occ(c if soffit != "wood" else (0.55, 0.38, 0.24), 0.32), occ(c if soffit != "wood" else (0.55, 0.38, 0.24), 0.72)])
        for x, z in (pts[0], pts[-1]): self.quad([(x, y - thick, 0), (x, y - thick, z), (x, y, z), (x, y, 0)], "rb_stucco", e)
        line = [(x, z - 0.07) for x, z in pts]
        if sides: line = [(x0 + 0.03, 0.0), (x0 + 0.03, pts[0][1] - 0.07)] + line[1:-1] + [(x1 - 0.03, pts[-1][1] - 0.07), (x1 - 0.03, 0.0)]
        self.railing(line, y, rail, rcol)

    def awning(self, x0, x1, y, out, col, drop=0.75):
        c = rgb(col); n = max(int((x1 - x0) / 0.9), 1)
        self.loft([[(x, y, 0.02) for x in (x0, x1)], [(x, y - drop, out) for x in (x0, x1)], [(x, y - drop - 0.24, out) for x in (x0, x1)]], "rb_fabric", c)
        for x in (x0 + 0.03, x1 - 0.03): self.m.bar(self.p(x, y - drop, out - 0.03), self.p(x, y - 0.75 - drop * 0.4, 0.02), 0.018, (0.6, 0.6, 0.6, 0.0))


# --- buildings ---
class Hotel:
    fl = FLOOR                      # floor height of punched()
    """One building from a table entry: type, w, d, floors, colours. `mesh` holds the result."""

    def __init__(self, sh, h, seed):
        self.m = Mesh(); self.sh, self.h, self.rng = sh, h, np.random.default_rng(1000 + seed); self.seed = seed
        self.w, self.d, self.n = h["w"], h["d"], h["floors"]; self.col = sh.c(h["color"]); self.acc = sh.c(h["accent"]); self.white = sh.c("white")
        self.metal = (0.055, 0.060, 0.065, 0.0) if seed % 3 else (0.50, 0.49, 0.47, 0.0); self.g = 4.6                       # height of the ground floor
        getattr(self, "_" + h["type"])()
        self.top = self.g + self.n * FLOOR

    def faces(self, w, d, y=0.0, cx=0.0, cz=0.0):
        """(face, its width) of a block: front, right, left, back."""
        return [(Face(self.m, (cx, y, cz + d / 2), 0.0, 0), w), (Face(self.m, (cx + w / 2, y, cz), PI / 2, 1), d), (Face(self.m, (cx - w / 2, y, cz), -PI / 2, 2), d), (Face(self.m, (cx, y, cz - d / 2), PI, 3), w)]

    def bays(self, W, about):
        n = max(int(round(W / about)), 1); return n, W / n

    def ground_floor(self, w, d, kind="shops", awn=True, cx=0.0, cz=0.0):
        """Glazed bays between piers, a plinth, a fascia; the entrance in the middle of the front."""
        g = self.g; stone = (0.46, 0.41, 0.33, 0.0); f = self.faces(w, d, 0, cx, cz)
        for k, (F, W) in enumerate(f):
            n, b = self.bays(W, 4.6)
            for i in range(n):
                x = -W / 2 + i * b; e = 0.34
                if k == 3: F.flat(x, x + b, -2, g, 0, "rb_stucco", self.col); continue
                F.flat(x, x + b, -2.0, 0.0, 0.0, "rb_stone", stone)
                F.wall(x, x + b, 0, g, (x + e, x + b - e, 0.32 if (k or i % 2) else 0.05, g - 0.95), 0.42, "rb_stone", stone)
                F.window(x + e, x + b - e, 0.32 if (k or i % 2) else 0.05, g - 0.95, 0.42, (x, b, 0, g - 0.7, i, 0), self.metal, 3, 0.74, 0.07, 1.0)
                if awn and k == 0 and abs(x + b / 2) > b * 0.8: F.awning(x + e - 0.1, x + b - e + 0.1, g - 0.85, 1.5, self.acc if self.h["accent"] != "white" else (0.62, 0.57, 0.47))
            if k < 3: F.box(-W / 2 - 0.12, W / 2 + 0.12, g - 0.42, g, 0, 0.14, "rb_stucco", self.white)

    def canopy(self, w, y, out, z):
        """The roof over the drive in front of the entrance."""
        F = Face(self.m, (0, 0, z), 0.0); c = self.white
        F.box(-w / 2, w / 2, y, y + 0.38, 0, out, "rb_stucco", c, 0.3); F.flat(-w / 2 + .1, w / 2 - .1, 0, 0, 0, "rb_wood", c)
        F.quad([(-w / 2 + .15, y - 0.012, 0), (w / 2 - .15, y - 0.012, 0), (w / 2 - .15, y - 0.012, out - .15), (-w / 2 + .15, y - 0.012, out - .15)], "rb_wood", occ((0.60, 0.42, 0.27), 0.35))
        for x in (-w / 2 + 0.7, w / 2 - 0.7): F.box(x - 0.17, x + 0.17, 0, y, out - 0.95, out - 0.55, "rb_stone", (0.46, 0.41, 0.33, 0), back=True)

    def roof(self, w, d, y, cx=0.0, cz=0.0, parapet=0.95, plant=True, col=None):
        m = self.m; col = self.col if col is None else col
        Face(m, (cx, y, cz), 0).quad([(-w / 2, 0, -d / 2), (w / 2, 0, -d / 2), (w / 2, 0, d / 2), (-w / 2, 0, d / 2)], "rb_concrete", (0.42, 0.40, 0.37, 0.1))
        for F, W in self.faces(w, d, y, cx, cz): F.box(-W / 2, W / 2, 0, parapet, -0.28, 0.0, "rb_stucco", col, back=True); F.box(-W / 2 - .05, W / 2 + .05, parapet, parapet + 0.07, -0.33, 0.06, "rb_metal", (0.55, 0.54, 0.52, 0), back=True)
        if plant:
            pw, pd = min(w * 0.34, 9), min(d * 0.42, 7); px = cx + w * 0.16 * (1 if self.seed % 2 else -1)
            for F, W in self.faces(pw, pd, y, px, cz - d * 0.12):
                F.flat(-W / 2, W / 2, 0, 2.7, 0, "rb_stucco", shade(col, 0.94)); F.box(-W / 2 - .1, W / 2 + .1, 2.7, 2.9, 0, 0.12, "rb_stucco", self.white)
                for i in range(9): F.box(-W * 0.3, W * 0.3, 0.8 + i * 0.16, 0.90 + i * 0.16, 0, 0.05, "rb_paint", (0.36, 0.37, 0.37, 0.2))
            Face(m, (px, y + 2.9, cz - d * 0.12), 0).quad([(-pw / 2, 0, -pd / 2), (pw / 2, 0, -pd / 2), (pw / 2, 0, pd / 2), (-pw / 2, 0, pd / 2)], "rb_concrete", (0.42, 0.40, 0.37, 0))
            for i in range(4):
                x = cx - w * 0.30 * (1 if self.seed % 2 else -1) + i * 1.9 - 2.8; F = Face(m, (x, y, cz - d * 0.1), 0); F.box(-0.7, 0.7, 0.25, 1.45, -0.45, 0.45, "rb_paint", (0.60, 0.60, 0.58, 0), back=True)

    def punched(self, F, W, y, i_floor, about, sill=0.9, head=2.55, share=0.42, mat="rb_stucco", col=None, eyebrow=False, shutters=None, simple=False, surround=None, french=None, nx=2):
        """A floor of single windows in a plastered wall."""
        n, b = self.bays(W, about); col = self.col if col is None else col
        for i in range(n):
            x = -W / 2 + i * b; a, c = x + b * (0.5 - share / 2), x + b * (0.5 + share / 2); room = (x, b, y, self.fl, i, i_floor)
            if simple: F.flat(x, x + b, y, y + self.fl, 0, mat, col); F.glass(a, c, y + sill, y + head, 0.02, room); continue
            s = 0.08 if french else sill; F.wall(x, x + b, y, y + self.fl, (a, c, y + s, y + head), 0.24, mat, col)
            F.window(a, c, y + s, y + head, 0.24, room, self.frame, nx, 0.0 if not french else 0.78)
            if not french: F.box(a - 0.08, c + 0.08, y + s - 0.07, y + s, -0.02, 0.10, "rb_stucco", self.white)
            if surround is not None:
                for u0, u1, v0, v1 in ((a - 0.16, a, y + s, y + head), (c, c + 0.16, y + s, y + head), (a - 0.22, c + 0.22, y + head, y + head + 0.20)): F.box(u0, u1, v0, v1, 0, 0.07, "rb_stucco", surround)
            if eyebrow: F.box(a - 0.35, c + 0.35, y + head + 0.12, y + head + 0.27, 0, 0.55, "rb_stucco", self.white)
            if shutters is not None:
                w2 = (c - a) / 2
                for u in (a - w2 - 0.02, c + 0.02): F.box(u, u + w2, y + s, y + head, 0, 0.045, "rb_paint", shutters)
            if french: F.balcony(a - 0.3, c + 0.3, y + 0.06, french, self.white, "bars", (0.045, 0.045, 0.05, 0), 0.16)

    @property
    def frame(self): return (0.60, 0.59, 0.56, 0.0) if self.seed % 2 else (0.10, 0.105, 0.11, 0.0)

    def loggias(self, F, W, y, i_floor, bay, depth, rail="glass", soffit=None, mat="rb_stucco", fins=2, slab=None, out=None):
        """A floor of room-wide glazing behind a running balcony; `out`: the balcony's front as [(x, depth), ...]."""
        n, b = self.bays(W, bay); wood = (0.50, 0.33, 0.20, 0.0)
        for i in range(n):
            x = -W / 2 + i * b; e = 0.26; dark = occ(self.col, 0.34)
            F.wall(x, x + b, y, y + FLOOR, (x + e, x + b - e, y + 0.06, y + 2.72), 0.16, mat, dark); F.window(x + e, x + b - e, y + 0.06, y + 2.72, 0.16, (x, b, y, FLOOR, i, i_floor), self.metal, 3, 0.0, 0.065)
            if (i * 7 + i_floor * 3 + self.seed) % 5 == 0: F.box(x + b * 0.62, x + b * 0.95, y + 0.05, y + 2.75, -0.05, 0.03, "rb_wood", occ(wood, 0.25))
            # things on the balcony: two chairs and a table, or nothing
            if (i * 5 + i_floor * 7) % 3:
                cx = x + b * 0.4
                for dx in (-0.55, 0.45): F.box(cx + dx, cx + dx + 0.5, y + 0.38, y + 0.44, 0.55, 1.05, "rb_paint", (0.62, 0.59, 0.53, 0.2)); F.box(cx + dx, cx + dx + 0.5, y + 0.44, y + 0.86, 0.50, 0.56, "rb_paint", (0.62, 0.59, 0.53, 0.2), back=True); F.box(cx + dx + .02, cx + dx + 0.06, y, y + 0.4, 0.9, 0.94, "rb_paint", (0.3, 0.3, 0.3, 0.3))
        F.balcony(-W / 2, W / 2, y, depth if out is None else out, self.white if slab is None else slab, rail, self.metal, 0.24, soffit)
        if fins:
            for i in range(0, n + 1, fins):
                x = min(max(-W / 2 + i * b, -W / 2 + 0.09), W / 2 - 0.09); q = depth if out is None else float(np.interp(x, [t[0] for t in out], [t[1] for t in out]))
                F.box(x - 0.09, x + 0.09, y, y + FLOOR - 0.24, 0, q - 0.45, "rb_stucco", occ(self.col, 0.12))

    def side_walls(self, faces, n):
        """Relief for the end walls: a band at every floor, a glazed stair in a recess with its frame, a rain pipe."""
        for F, W in faces:
            y0, y1 = self.g, self.g + n * FLOOR; acc = shade(self.acc, 0.9) if self.h["accent"] != "white" else shade(self.col, 0.82)
            for i in range(1, n): F.box(-W / 2, W / 2, y0 + i * FLOOR - 0.14, y0 + i * FLOOR + 0.06, 0, 0.05, "rb_stucco", self.white)
            for x in (-1.25, 1.05): F.box(x, x + 0.20, y0, y1, 0, 0.22, "rb_stucco", acc)
            F.flat(-1.05, 1.05, y0, y1, 0.03, "rb_stucco", occ(acc, 0.15))
            for i in range(n): F.glass(-0.95, 0.95, y0 + i * FLOOR + 0.35, y0 + i * FLOOR + 2.9, 0.045, (-1.5, 3, y0 + i * FLOOR, FLOOR, 0, i), (0.7, 0.78, 0.78)); F.box(-0.03, 0.03, y0 + i * FLOOR + 0.35, y0 + i * FLOOR + 2.9, 0.045, 0.09, "rb_paint", self.metal)
            F.box(W / 2 - 0.7, W / 2 - 0.58, 0.2, y1, 0, 0.12, "rb_metal", (0.42, 0.41, 0.39, 0.1))

    # --- types ---
    def _curve(self):
        """The bay's white hotel: balconies that swell and shrink from floor to floor like a wave running along the front."""
        m, w, d, n = self.m, self.w, self.d, self.n; self.metal = (0.06, 0.065, 0.07, 0.0); self.ground_floor(w + 1.5, d, awn=False); y0 = self.g; xs = np.linspace(-w / 2, w / 2, 37)
        F = [(Face(m, (0, 0, d / 2 - 1.2), 0, 0), w), (Face(m, (w / 2, 0, -0.6), PI / 2, 1), d - 1.2), (Face(m, (-w / 2, 0, -0.6), -PI / 2, 2), d - 1.2), (Face(m, (0, 0, -d / 2), PI, 3), w)]
        for i in range(n):
            y = y0 + i * FLOOR; wave = 1.95 + 0.72 * np.sin(xs / w * 2 * PI * 1.25 + i * 0.62) + 0.25 * np.sin(xs / w * 2 * PI * 2.4 - i * 0.4)
            edge = np.minimum(np.abs(xs + w / 2), np.abs(xs - w / 2)); wave = wave * np.sqrt(np.clip(edge / 1.6, 0.0, 1.0)) ** 0.6 + 0.25
            self.loggias(F[0][0], w, y, i, 4.5, 2.0, soffit="wood" if i % 3 == 0 else None, out=list(zip(xs, wave)))
            for k in (1, 2): self.punched(F[k][0], F[k][1], y, i, 5.2, 0.35, 2.6, 0.34, nx=2)
            self.punched(F[3][0], w, y, i, 4.5, simple=True)
        self.side_walls(F[1:3], n)
        y = y0 + n * FLOOR; edge = [(x, 2.7 + 0.5 * math.sin(x / w * 7.8 + n * 0.62) - 1.6 * (abs(x) > w / 2 - 0.2)) for x in xs]; F[0][0].balcony(-w / 2, w / 2, y, edge, self.white, "glass", self.metal, 0.40, "wood")
        # the roof terrace: a set-back glass pavilion under a thin floating slab
        pw, pd = w * 0.72, d * 0.55
        for k, (G, W) in enumerate(self.faces(pw, pd, y, -w * 0.06, -d * 0.12)):
            b, q = self.bays(W, 3.4)
            for i in range(b):
                x = -W / 2 + i * q
                if k == 3: G.flat(x, x + q, 0, 3.3, 0, "rb_stucco", self.col)
                else: G.window(x, x + q, 0.05, 3.2, 0.0, (x, q, 0, 3.3, i, n), self.metal, 2, 0, 0.07, 1.0)
            G.box(-W / 2 - 1.5, W / 2 + 1.5, 3.3, 3.62, -1.0, 1.5, "rb_stucco", self.white, 0.45)
        Face(m, (0, y, -0.6), 0).quad([(-w / 2, 0.01, -d / 2 + .6), (w / 2, 0.01, -d / 2 + .6), (w / 2, 0.01, d / 2 - 0.6), (-w / 2, 0.01, d / 2 - 0.6)], "rb_wood", (0.52, 0.40, 0.28, 0.05))
        Face(m, (-w * 0.06, y + 3.62, -d * 0.12), 0).quad([(-pw / 2 - 1.5, 0, -pd / 2 - 1.5), (pw / 2 + 1.5, 0, -pd / 2 - 1.5), (pw / 2 + 1.5, 0, pd / 2 + 1.5), (-pw / 2 - 1.5, 0, pd / 2 + 1.5)], "rb_concrete", (0.45, 0.43, 0.40, 0))
        for k in (1, 2): F[k][0].railing([(-F[k][1] / 2, -0.1), (F[k][1] / 2, -0.1)], y, "glass", self.metal)
        self.canopy(11.0, 3.75, 6.2, d / 2)
        G = Face(m, (0, 0, d / 2), 0)                                                    # the shaft of wood beside the entrance runs up into the front
        G.box(w * 0.5 - 0.3, w * 0.5 + 0.9, 0, y + 1.0, -4.2, 0.2, "rb_wood", (0.46, 0.31, 0.19, 0), back=True)

    def _slab(self):
        w, d, n = self.w, self.d, self.n; self.ground_floor(w, d); bw, bd = w * 0.96, d * 0.8
        for i in range(n):
            y = self.g + i * FLOOR
            for k, (F, W) in enumerate(self.faces(bw, bd, 0)):
                if k == 0: self.loggias(F, W, y, i, 4.3, 1.75, "glass" if self.seed % 2 else "bars", None, fins=2 if self.seed % 2 else 1)
                else: self.punched(F, W, y, i, 5.0, 0.9, 2.5, 0.30, simple=k == 3)
        self.side_walls(self.faces(bw, bd, 0)[1:3], n)
        self.roof(bw, bd, self.g + n * FLOOR)

    def _steps(self):
        w, d, n = self.w, self.d, self.n; self.ground_floor(w, d); s = 1 if self.seed % 2 else -1; last = (w, d, 0.0, 0.0)
        for i in range(n):
            t = (i // 2) * 2 / max(n, 1); ww, dd = w * (0.97 - 0.42 * t), d * (0.93 - 0.36 * t); cx, cz = (w - ww) / 2 * s * 0.75, -(d - dd) / 2; y = self.g + i * FLOOR
            if i % 2 == 0:
                lw, ld, lx, lz = last; Face(self.m, (lx, y, lz), 0).quad([(-lw / 2, 0, -ld / 2), (lw / 2, 0, -ld / 2), (lw / 2, 0, ld / 2), (-lw / 2, 0, ld / 2)], "rb_paving", (0.36, 0.31, 0.24, 0.05))
                if i:
                    for F, W in self.faces(lw, ld, 0, lx, lz)[:3]: F.railing([(-W / 2, -0.12), (W / 2, -0.12)], y, "glass", self.metal)
            for k, (F, W) in enumerate(self.faces(ww, dd, 0, cx, cz)):
                if k == 0: self.loggias(F, W, y, i, 4.2, 1.7, "glass", "wood" if i % 2 else None)
                else: self.punched(F, W, y, i, 4.8, 0.9, 2.5, 0.32, simple=k == 3)
            last = (ww, dd, cx, cz)
        self.roof(last[0], last[1], self.g + n * FLOOR, last[2], last[3])

    def _deco(self):
        """Streamline: smooth plaster, eyebrows over the windows, a rounded stair tower with a fin."""
        m, w, d, n = self.m, self.w, self.d, self.n; self.ground_floor(w, d); bw, bd = w * 0.95, d * 0.92; top = self.g + n * FLOOR
        for i in range(n):
            y = self.g + i * FLOOR
            for k, (F, W) in enumerate(self.faces(bw, bd, 0)): self.punched(F, W, y, i, 3.5, 0.85, 2.5, 0.56, eyebrow=k < 3, simple=k == 3, nx=3)
        s = 1 if self.seed % 2 else -1; cx, R, z0 = s * bw * 0.36, 3.1, bd / 2 - 0.6; an = np.linspace(-PI / 2, PI / 2, 15)
        ring = lambda r, y, z=0.0: [(cx + r * math.sin(a), y, z0 + r * math.cos(a)) for a in an]; F = Face(m, (0, 0, 0), 0)
        F.loft([ring(R, 0), ring(R, top + 2.2)], "rb_stucco", self.col); F.loft([ring(R + 0.12, top + 2.2), ring(R + 0.12, top + 2.5), ring(0.01, top + 2.5)], "rb_stucco", self.white)
        for i in range(n):
            y = self.g + i * FLOOR; F.loft([ring(R + 0.10, y + 2.62), ring(R + 0.38, y + 2.62), ring(R + 0.38, y + 2.8), ring(R, y + 2.8)], "rb_stucco", self.white)
            for k in range(3, 11):
                a0, a1 = an[k] + 0.03, an[k + 1] - 0.03; q = [(cx + (R + 0.02) * math.sin(a), z0 + (R + 0.02) * math.cos(a)) for a in (a0, a1)]
                F.quad([(q[0][0], y + 0.7, q[0][1]), (q[1][0], y + 0.7, q[1][1]), (q[1][0], y + 2.55, q[1][1]), (q[0][0], y + 2.55, q[0][1])], "rb_glass", (0.7, 0.8, 0.8, 0), uv=[(k * 0.33, i + .8), (k * 0.33 + .33, i + .8), (k * 0.33 + .33, i + .25), (k * 0.33, i + .25)])
        G = Face(m, (cx, 0, z0 + R), 0); G.box(-0.16, 0.16, self.g - 0.2, top + 4.2, -1.0, 0.75, "rb_stucco", self.acc, back=True)
        self.roof(bw, bd, top)
        for F, W in self.faces(bw, bd, 0)[:3]:
            for q in (0.0, 0.22): F.box(-W / 2 - .06, W / 2 + .06, top - 0.35 + q, top - 0.23 + q, 0, 0.10, "rb_stucco", self.white if q else self.acc)

    def _grand(self):
        """The old grand hotel: stone base, French windows, cornices, a tiled hip roof with dormers."""
        m, w, d, n = self.m, self.w, self.d, self.n; self.ground_floor(w, d, awn=True); bw, bd = w * 0.97, d * 0.92; top = self.g + n * FLOOR; trim = shade(self.white, 0.97)
        for i in range(n):
            y = self.g + i * FLOOR
            for k, (F, W) in enumerate(self.faces(bw, bd, 0)): self.punched(F, W, y, i, 3.4, 0.55, 2.62, 0.40, simple=k == 3, surround=trim, french=0.75 if k == 0 and (i % 3 == 0 or i == n - 1) else None, shutters=None if k else None)
        for F, W in self.faces(bw, bd, 0)[:3]:
            for y, t, z in ((self.g + FLOOR, 0.22, 0.20), (top - FLOOR, 0.26, 0.26), (top - 0.12, 0.22, 0.45), (top + 0.10, 0.26, 0.72)): F.box(-W / 2 - z * 0.9, W / 2 + z * 0.9, y - 0.10, y - 0.10 + t, 0, z, "rb_stucco", trim)
            for i in range(int(W / 0.8)): x = -W / 2 + 0.4 + i * 0.8; F.box(x - 0.09, x + 0.09, top - 0.32, top - 0.10, 0, 0.38, "rb_stucco", trim)
            for x in (-W / 2, W / 2):                                                       # quoins
                for j in range(int((top - self.g) / 0.62)): e = 0.62 if j % 2 else 0.42; F.box(min(x, x - math.copysign(e, x)), max(x, x - math.copysign(e, x)), self.g + j * 0.62 + 0.02, self.g + j * 0.62 + 0.58, 0, 0.05, "rb_stucco", trim)
        hip_roof(m, 0, top + 0.26, 0, bw + 1.2, bd + 1.2, 4.0, ROOF)
        F = Face(m, (0, top + 0.26, bd / 2 - 1.7), 0)
        for i in range(6):
            x = ((i + 0.5) / 6 - 0.5) * bw * 0.78; F.box(x - 0.75, x + 0.75, 0.5, 2.3, -2.2, 0, "rb_stucco", self.col); F.window(x - 0.45, x + 0.45, 0.75, 2.05, -0.03, (x - 1, 2, 0, 3, i, 40), self.frame, 2); F.box(x - 0.95, x + 0.95, 2.3, 2.45, -2.6, 0.2, "rb_stucco", trim)
        self.canopy(8.0, 3.8, 4.2, d / 2)

    def _tower(self):
        """A slim point block of glass: floor edges as fine lines, balconies at the corners, a podium."""
        m, w, d, n = self.m, self.w, self.d, self.n; self.metal = (0.30, 0.31, 0.32, 0.0); self.ground_floor(w * 1.35, d * 1.1, awn=False); s = w * 0.80
        self.roof(w * 1.35, d * 1.1, self.g, plant=False)
        for i in range(n):
            y = self.g + i * FLOOR; crown = i == n - 1
            for k, (F, W) in enumerate(self.faces(s, s * 0.92, 0)):
                b, q = self.bays(W, 3.4)
                for j in range(b):
                    x = -W / 2 + j * q
                    if j in (0, b - 1) and k < 3: F.wall(x, x + q, y, y + FLOOR, (x + .2, x + q - .2, y + .06, y + 2.75), 0.12, "rb_stucco", occ(self.col, 0.25)); F.window(x + .2, x + q - .2, y + .06, y + 2.75, 0.12, (x, q, y, FLOOR, j, i), self.metal, 2, kind=0.5)
                    else: F.window(x, x + q, y + 0.30, y + FLOOR, 0.0, (x, q, y, FLOOR, j, i), self.metal, 2, 0.0, 0.05, tint=(0.62, 0.72, 0.74), simple=k == 3, kind=0.5)
                F.box(-W / 2, W / 2, y - 0.02, y + 0.32, -0.05, 0.10, "rb_stucco", self.white)
                if k < 3:
                    for x in (-W / 2, W / 2 - q): F.balcony(x, x + q, y, 1.45, self.white, "glass", self.metal, 0.22)
        self.roof(s, s * 0.92, self.g + n * FLOOR, parapet=1.6)


def hip_roof(m, x, y, z, w, d, h, col, over=0.0):
    a, b = w / 2 + over, d / 2 + over; r = max(a - b, 0.02); c = np.asarray(rgb(col))
    v = np.array([(-a, 0, b), (a, 0, b), (a, 0, -b), (-a, 0, -b), (-r, h, 0), (r, h, 0)]) + (x, y, z); L = math.hypot(b, h); L2 = math.hypot(a - r, h)
    m.add(v[[0, 1, 5, 4]], [(0, 1, 2), (0, 2, 3)], c, uv=[(-a, 0), (a, 0), (r, -L), (-r, -L)], mat="rb_roof"); m.add(v[[2, 3, 4, 5]], [(0, 1, 2), (0, 2, 3)], c, uv=[(-a, 0), (a, 0), (r, -L), (-r, -L)], mat="rb_roof")
    m.add(v[[1, 2, 5]], [(0, 1, 2)], c, uv=[(-b, 0), (b, 0), (0, -L2)], mat="rb_roof"); m.add(v[[3, 0, 4]], [(0, 1, 2)], c, uv=[(-b, 0), (b, 0), (0, -L2)], mat="rb_roof")
    m.add(v[:4] - (0, 0.02, 0), [(0, 1, 2), (0, 2, 3)], (0.45, 0.42, 0.38, 0.6), mat="rb_stucco")


def house(sh, kind, far=False):
    """A town house of the hillside: plaster (white: the instance's tint gives the colour), tiled roof, shutters."""
    m = Mesh(); rng = np.random.default_rng(kind); w, d, n = ((10, 9, 3), (8, 8, 2), (12, 9, 3), (15, 10, 4))[kind]; fh = 3.0; wall = sh.c("white", 0.96); sht = [(0.13, 0.20, 0.17, 0), (0.20, 0.25, 0.29, 0), (0.24, 0.15, 0.09, 0), (0.14, 0.21, 0.16, 0)][kind]
    for k, (yaw, W, at) in enumerate(((0, w, (0, 0, d / 2)), (PI / 2, d, (w / 2, 0, 0)), (-PI / 2, d, (-w / 2, 0, 0)), (PI, w, (0, 0, -d / 2)))):
        F = Face(m, at, yaw, k); F.flat(-W / 2, W / 2, -4, n * fh, 0, "rb_stucco", wall); b = max(int(W / 2.7), 1); q = W / b
        for i in range(n):
            for j in range(b):
                x = -W / 2 + (j + 0.5) * q; y = i * fh; door = i == 0 and k == 0 and j == b // 2
                if rng.uniform() < 0.10 and not door: continue
                h0, h1 = (0.0, 2.2) if door else (0.95, 2.35); F.glass(x - 0.5, x + 0.5, y + h0, y + h1, 0.02, (x - q / 2, q, y, fh, j, i))
                if not far: F.box(x - 0.6, x + 0.6, y + h0 - 0.1, y + h0, 0, 0.08, "rb_stucco", wall)
                if not door and not far:
                    for u in (x - 1.02, x + 0.52): F.flat(u, u + 0.5, y + h0, y + h1, 0.05, "rb_paint", sht)
        if k == 0 and kind in (0, 3) and not far: F.balcony(-W * 0.3, W * 0.3, fh, 1.2, wall, "bars", (0.05, 0.05, 0.05, 0), 0.16)
    if kind == 1:
        for yaw, W, at in ((0, w, (0, n * fh, d / 2)), (PI / 2, d, (w / 2, n * fh, 0)), (-PI / 2, d, (-w / 2, n * fh, 0)), (PI, w, (0, n * fh, -d / 2))): Face(m, at, yaw).box(-W / 2, W / 2, 0, 0.8, -0.25, 0, "rb_stucco", wall, back=True)
        Face(m, (0, n * fh, 0), 0).quad([(-w / 2, 0.05, -d / 2), (w / 2, 0.05, -d / 2), (w / 2, 0.05, d / 2), (-w / 2, 0.05, d / 2)], "rb_concrete", (0.45, 0.40, 0.34, 0)); m.box(w * 0.2, n * fh, -1, 3, 2.3, 3, wall)
    else:
        hip_roof(m, 0, n * fh, 0, w, d, 2.0, ROOF, 0.4); m.box(w * 0.22, n * fh + 0.5, -d * 0.12, 0.7, 1.9, 0.6, wall)
    return m
