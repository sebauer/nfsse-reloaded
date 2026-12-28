"""The land of a Reimagined world: one height function H(x, z) from the design table, the points of the terrain mesh (dense
beside the road, coarse far away; build_world.py triangulates them in one go, so there are no seams) and its colours."""
import numpy as np

from course import curve, fbm, noise, ridged, smooth, srgb, sstep


def seg_dist(q, line, chunk=20000):
    """Distance of points q (n, 2) to a polyline."""
    line = np.asarray(line, float)
    if len(line) == 1:
        return np.hypot(q[:, 0] - line[0, 0], q[:, 1] - line[0, 1])
    a, e = line[:-1], np.diff(line, axis=0)
    ee = np.maximum((e ** 2).sum(1), 1e-9)
    out = np.empty(len(q))
    for c in range(0, len(q), chunk):
        w = q[c:c + chunk, None, :] - a[None]
        t = np.clip((w * e[None]).sum(2) / ee, 0, 1)
        out[c:c + chunk] = np.sqrt(((w - e[None] * t[..., None]) ** 2).sum(2).min(1))
    return out


class Shoreline:
    """The coast as a polyline walked with the sea on the right-hand side of the road: signed distances."""
    def __init__(self, line, step=30.0):
        line = np.asarray(line, float)
        out = [line[:1]]
        for a, b in zip(line[:-1], line[1:]):                 # long pieces subdivided: the search below is by vertices
            n = max(int(np.ceil(np.hypot(*(b - a)) / step)), 1)
            out.append(a + (b - a) * (np.arange(1, n + 1) / n)[:, None])
        self.v = np.concatenate(out)
        e = np.diff(self.v, axis=0)
        self.e, self.ee = e, np.maximum((e ** 2).sum(1), 1e-9)
        n = np.stack([e[:, 1], -e[:, 0]], 1) / np.sqrt(self.ee)[:, None]
        self.n = n
        self.vn = np.concatenate([n[:1], n[:-1] + n[1:], n[-1:]])

    def signed(self, q, chunk=4000):
        out = np.empty(len(q)); v32 = self.v.astype(np.float32)
        for c in range(0, len(q), chunk):
            p = q[c:c + chunk]; p32 = p.astype(np.float32)
            k = ((p32[:, None, 0] - v32[None, :, 0]) ** 2 + (p32[:, None, 1] - v32[None, :, 1]) ** 2).argmin(1)
            w = p - self.v[k]
            best = np.hypot(w[:, 0], w[:, 1]); sign = (w * self.vn[k]).sum(1)
            for o in (-1, 0):
                j = np.clip(k + o, 0, len(self.e) - 1)
                w = p - self.v[j]
                t = (w * self.e[j]).sum(1) / self.ee[j]
                d = np.abs((w * self.n[j]).sum(1))
                u = (t > 0) & (t < 1) & (d <= best)
                best[u] = d[u]; sign[u] = (w * self.n[j]).sum(1)[u]
            out[c:c + chunk] = np.where(sign >= 0, best, -best)
        return out


class Land:
    def __init__(self, course, table):
        self.c, self.t = course, table
        self.sea = float(table["sea_level"])
        c = course
        nd = np.arange(-c.before, c.count + c.after - 1, 1.0)
        off = curve(table["coast"], nd) + curve(table["coast_jitter"], nd) * fbm(nd / 5.5, 3.1, 3, 11) * 1.6
        off = np.maximum(off, c.val(c.edge_r, nd) + 6)
        p, r, _ = c.at(nd)
        q = p[:, [0, 2]] + r[:, [0, 2]] * off[:, None]
        _, lat = c.locate(q)
        keep = np.abs(lat) > off * 0.93               # inside of bends: another stretch of road is nearer than the shore may be
        self.coast = np.concatenate([np.array(table["coast_before"], float)[::-1], q[keep], np.array(table["coast_after"], float)])
        self.shoreline = Shoreline(self.coast)
        self.islands = table["islands"]
        # a much smoothed course for the land further inland: no creases behind the inside of bends
        r40 = np.stack([smooth(c.pos[:, 0], 45), smooth(c.pos[:, 2], 45)], 1)
        self.soft = r40[::6]; self.soft_s = (np.arange(c.total) - c.before)[::6]
        self.hr_l = c.pos[:, 1] - c.right[:, 1] * c.edge_l
        self.hr_r = c.pos[:, 1] + c.right[:, 1] * c.edge_r

    def soft_node(self, xz, chunk=8000):
        a = self.soft[:-1]; e = np.diff(self.soft, axis=0); ee = (e ** 2).sum(1)
        out = np.empty(len(xz))
        for c in range(0, len(xz), chunk):
            w = xz[c:c + chunk, None, :] - a[None]
            t = np.clip((w * e[None]).sum(2) / ee, 0, 1)
            k = ((w - e[None] * t[..., None]) ** 2).sum(2).argmin(1)
            out[c:c + chunk] = self.soft_s[k] + 6 * t[np.arange(len(k)), k]
        return out

    def fields(self, xz):
        """s (fractional node), a (m beyond the corridor's edge, negative inside), left, dc (distance to the shoreline,
        land positive)."""
        c = self.c
        s, lat = c.locate(xz)
        left = lat < 0
        a = np.where(left, -lat - c.val(c.edge_l, s), lat - c.val(c.edge_r, s))
        ends = (s <= -c.before + 0.01) | (s >= c.count + c.after - 1.01)       # past the ends of the course: inland all round
        dc = self.shoreline.signed(xz)
        # the node the land further inland belongs to: of the smoothed course, averaged over a neighbourhood that grows with
        # the distance, so that no crease runs inland where two stretches of the course are equally near
        inl = np.where((left | ends) & (a > 40))[0]
        k = sstep(45, 170, a[inl])
        si = s.copy()
        if len(inl):
            acc = np.zeros(len(inl))
            for m in range(7):
                ang = m * 2.4
                o = 0.42 * np.sqrt(m / 6.0) * a[inl] * sstep(40, 200, a[inl])
                acc += self.soft_node(xz[inl] + np.stack([np.cos(ang) * o, np.sin(ang) * o], 1))
            si[inl] = s[inl] * (1 - k) + acc / 7 * k
        return s, a, left | ends, dc, si

    def height(self, xz, f=None):
        xz = np.asarray(xz, float)
        s, a, left, dc, si = f if f is not None else self.fields(xz)
        t, c, sea = self.t, self.c, self.sea
        x, z = xz[:, 0], xz[:, 1]
        ap = np.maximum(a, 0)
        # --- the natural land, inland (left) ---
        rise_a = np.array([0.0] + t["left_rise_a"])
        cols = np.concatenate([np.zeros((1, len(s))), curve(t["left_rise"], si)], 0)
        k = np.clip(np.searchsorted(rise_a, ap, side="right") - 1, 0, len(rise_a) - 2)
        u = np.clip((ap - rise_a[k]) / (rise_a[k + 1] - rise_a[k]), 0, 1)
        j = np.arange(len(s))
        rise = cols[k, j] * (1 - u) + cols[k + 1, j] * u
        hrl, hrr = c.val(self.hr_l, si), c.val(self.hr_r, s)
        far = sstep(40, 300, ap)
        town = sstep(240, 256, si) * (1 - sstep(550, 562, si))
        amp = np.clip(ap * 0.09, 0, 34) * (1 - 0.8 * town * (1 - sstep(300, 500, ap)))
        nl = hrl * (1 - far) + c.val(c.ysm, si) * far + rise + amp * fbm(x / 210, z / 210, 4, 3)
        m = t["mountains"]
        nl = nl + sstep(m["from"], m["full"], ap) * m["h"] * (0.1 + 1.25 * ridged(x / m["size"], z / m["size"], 5, 21) ** 1.6 * (0.6 + 0.4 * noise(x / 4200, z / 4200, 5)))
        # dunes: long soft crests
        dune = sstep(955, 985, si) * (1 - sstep(1112, 1150, si))
        crest = (1 - np.abs(noise(x / 46 + 0.35 * noise(x / 90, z / 90, 8), z / 78, 9))) ** 2
        nl = nl + dune * np.minimum(ap * 0.22, 6.5) * crest * (1 - sstep(260, 420, ap))
        # --- the land between the road and the sea (right) ---
        shore = curve(t["shore"], s)
        beach = sea + np.minimum(np.maximum(dc, 0) * 0.062, 3.4) + 0.02 * np.maximum(dc - 55, 0) + dune * np.clip(dc * 0.12, 0, 1) * 3.2 * crest
        hill_r = np.maximum(curve(t["right_rise"], s), curve(t["right_rise_low"], s))
        nr = np.where(hill_r > -30, hrr + hill_r * sstep(0, 11, ap) + fbm(x / 26, z / 26, 3, 6) * 1.6, sea - 60)
        nr = np.maximum(nr, beach * shore + (sea - 30) * (1 - shore))
        ends = np.maximum(sstep(12, -30, s), sstep(1904, 1934, s)) * (~left)       # the headlands close behind the course's ends
        nr = nr * (1 - ends) + np.maximum(nl, hrr - 0.25 * ap) * ends
        nat = np.where(left, nl, nr)
        for h in t["hills"]:
            d = np.hypot(x - h["at"][0], z - h["at"][1]) / h["r"]
            nat = nat + np.where(left, 1.0, ends) * h["h"] * np.exp(-d * d * 2.0)
        # --- cut and fill: the road's level shoulder, then no steeper than the profile ---
        pl, pr = curve(t["profile_l"], si), curve(t["profile_r"], s)
        hr = np.where(left, hrl, hrr)
        b = np.maximum(ap - np.where(left, pl[0], pr[0]), 0)
        rough = fbm(x / 13, z / 13, 3, 14)
        cut = np.where(left, pl[1], np.where(hill_r > -30, 2.4, 0.9)) * (1 + 0.28 * rough * sstep(0, 6, b))
        wall = sstep(1.4, 2.4, pl[1]) * left
        b = np.maximum(b + wall * sstep(0.2, 2.5, b) * (1.5 * noise(x / 7.5, z / 7.5, 33) + 2.2 * noise(x / 19, z / 19, 34)), 0)     # buttresses and gullies
        lo = hr - np.where(left, 0.55, pr[1]) * b
        up = hr + cut * b
        H = np.minimum(np.maximum(nat, lo), up)
        steep = wall * sstep(2, 7, b) * (H < nat - 1.0)          # ledges in the rock walls
        H = H + steep * 1.3 * np.sin(H * 0.85 + 2.2 * noise(x / 24, z / 24, 31))
        for q in t.get("flat", []):
            e = np.minimum(sstep(q["nodes"][0] - 4, q["nodes"][0], s), sstep(q["nodes"][1] + 4, q["nodes"][1], s)) * sstep(0, q["a"][0], ap) * sstep(q["a"][1] + 14, q["a"][1], ap) * (left == (q["side"] == "l"))
            H = H * (1 - e) + (hr + q["h"]) * e
        H = H + self.relief(x, z, s, ap, hr, H)
        # --- down to the sea ---
        ct = np.maximum(curve(t["cliff_tan"], s) * (1 + 0.45 * fbm(x / 21, z / 21, 3, 17)), 0.5)
        outer = np.maximum(sstep(1500, 1950, s) * sstep(250, 500, ap), (s < -30) * sstep(200, 400, ap))   # the outer coast: gentler
        ct = ct * (1 - outer) + 0.55 * outer
        cap = np.maximum(sea + 0.4 + np.maximum(dc, 0) * ct, beach)
        bed = sea + dc * (0.32 - 0.25 * np.where(left, 0.0, shore))
        H = np.where(dc > 0, np.minimum(H, cap), bed)
        H = np.maximum(H, sea - 15)
        # --- islands, spits, breakwaters ---
        for q in self.islands:
            d = seg_dist(xz, q["path"])
            on = d < q["r"] * 2.2
            if not on.any():
                continue
            xo, zo, R = x[on], z[on], q["r"]
            e = d[on] / R * (1 + 0.22 * fbm(xo / (R * 0.55), zo / (R * 0.55), 4, 41))
            if q.get("dome"):
                h = np.where(e < 1, np.sqrt(np.maximum(1 - np.minimum(e, 1) ** 2.6, 0)) * q["h"] * (0.86 + 0.24 * fbm(xo / 30, zo / 30, 4, 43)), (1 - e) * 26)
            elif q.get("sand"):
                h = np.where(e < 1, (1 - e * e) * q["h"] * (0.7 + 0.5 * noise(xo / 25, zo / 25, 44)), (1 - e) * 5)
            else:
                h = np.where(e < 1, np.maximum(1 - e * e, 0) ** 0.8 * q["h"] * (0.75 + 0.45 * fbm(xo / (R * 0.4), zo / (R * 0.4), 4, 45)), (1 - e) * q["h"] * 0.5)
            H[on] = np.maximum(H[on], np.maximum(sea + h, sea - 15))
        # --- ravines under the bridges ---
        for br in t["bridges"]:
            p, r, h = c.at(0.5 * (br["nodes"][0] + br["nodes"][1]))
            al = (x - p[0]) * np.sin(h) + (z - p[2]) * np.cos(h)
            inl = -((x - p[0]) * r[0] + (z - p[2]) * r[2])            # inland positive
            al = al + 9 * noise(inl / 40, 2.0, 51)
            floor = sea - 2 + np.maximum(inl + 34, -40) * br["rise"]
            v = floor + np.maximum(np.abs(al) - br["ravine_width"] * 0.5 * (1 - sstep(60, 300, inl) * 0.7), 0) * br["wall"] * (1 + 0.2 * rough)
            ok = (np.abs(al) < 170) & (inl < 420) & (inl > -160)
            H = np.where(ok, np.minimum(H, v + sstep(200, 420, inl) * 200), H)
        return H

    # --- the small forms of the ground ---
    def fine(self, s, ap):
        """How far a place belongs to the stretches with a finely divided ground (table "fine")."""
        w = np.zeros(len(s))
        for q in self.t.get("fine", []): w = np.maximum(w, np.minimum(sstep(q["nodes"][0], q["nodes"][0] + 6, s), sstep(q["nodes"][1], q["nodes"][1] - 6, s)) * sstep(q["a"], q["a"] - 14, ap))
        return w

    def relief(self, x, z, s, ap, hr, H):
        """Hummocks, small terraces that grazing cattle tread along a slope and rills: what keeps a hill from being a smooth sheet."""
        w = self.fine(s, ap) * sstep(0.2, 3.5, ap); out = np.zeros(len(x)); on = w > 0
        if on.any():
            X, Z = x[on], z[on]; up = sstep(1.5, 8.0, np.abs(H[on] - hr[on])); step = np.sin(2 * np.pi * (H[on] / 1.25 + 0.35 * noise(X / 13, Z / 13, 71)))
            out[on] = w[on] * (0.30 * fbm(X / 7.5, Z / 7.5, 3, 72) + 0.10 * noise(X / 1.9, Z / 1.9, 73) + 0.10 * up * step - 0.55 * up * sstep(0.72, 0.95, 1 - np.abs(noise(X / 17, Z / 17, 74))))
        return out

    def cover(self, xz):
        """0 bare soil ... 1 closed dry grass."""
        x, z = np.asarray(xz, float).reshape(-1, 2).T; n = fbm(x / 15, z / 15, 3, 75) + 0.55 * fbm(x / 4.2, z / 4.2, 2, 76)
        return sstep(-0.42, 0.10, n)

    # --- the points of the terrain mesh ---
    def points(self):
        """Point groups in the order of their precedence: [(xz, radius)] for thin()."""
        c = self.c
        out = []
        for q in self.t.get("fine", []):                              # a fine, slightly uneven grid beside the road
            rng = np.random.default_rng(q["nodes"][0] + 991); a = 0.9
            while a < q["a"]:
                d = q["step"] * (1 + max(a - 14, 0) / 26); s = np.arange(q["nodes"][0], q["nodes"][1], d / 6.0); s = s + rng.uniform(-0.35, 0.35, len(s)) * d / 6.0; p, r, _ = c.at(s)
                for side in (-1, 1): out.append((p[:, [0, 2]] + r[:, [0, 2]] * (side * (c.val(c.edge_l if side < 0 else c.edge_r, s) + a + rng.uniform(-0.3, 0.3, len(s)) * d))[:, None], 0.55 * d))
                a += d
        for gi, g in enumerate([1.4, 3.0, 4.8, 6.8, 9.2, 12, 15.2, 19, 19.6, 23.5, 29, 35.5, 43, 52, 62]):
            step = 0.25 if g < 4 else 0.5 if g < 13 else (0.75 if g < 30 else 1.25)
            s = np.arange(-c.before + 0.25, c.count + c.after - 1.5, step) + (0.5 * step if gi % 2 else 0)
            p, r, _ = c.at(s)
            for side in (-1, 1):
                q = p[:, [0, 2]] + r[:, [0, 2]] * (side * (c.val(c.edge_l if side < 0 else c.edge_r, s) + g))[:, None]
                rad = 0.5 if g == 19.6 else min(0.95 + 0.17 * g, 6.0)
                out.append((q, rad))
        seg = np.linalg.norm(np.diff(self.coast, axis=0), axis=1)
        al = np.concatenate([[0], np.cumsum(seg)])
        w = np.arange(0, al[-1], 5.0)
        cx = np.stack([np.interp(w, al, self.coast[:, 0]), np.interp(w, al, self.coast[:, 1])], 1)
        _, lat = c.locate(cx)
        tg = np.gradient(cx, axis=0)
        nrm = np.stack([tg[:, 1], -tg[:, 0]], 1) / np.maximum(np.linalg.norm(tg, axis=1), 1e-6)[:, None]
        nrm, cx = nrm[np.abs(lat) < 420], cx[np.abs(lat) < 420]
        out += [(cx + nrm * o, 2.6) for o in (0.0, -4.0, 4.0, -9.0, 9.0, 15.0, -16.0)]
        # graded cells over the whole domain, one jittered point in each
        rng = np.random.default_rng(7)
        cells = np.array([(x, z, 1024.0) for x in np.arange(-15000, 9000, 1024.0) for z in np.arange(-7000, 15000, 1024.0)])
        leaves = []
        while len(cells):
            ctr = cells[:, :2] + cells[:, 2:3] * 0.5
            _, lat = c.locate(ctr)
            sp = np.clip(0.058 * np.maximum(np.abs(lat) - cells[:, 2] * 0.5, 0) + 3.2, 4.0, 420.0)
            for q in self.islands:                                   # islands get their own detail
                d = seg_dist(ctr, q["path"]) - cells[:, 2] * 0.7
                sp = np.where(d < q["r"] * 1.25, np.minimum(sp, max(q["r"] * 0.075, 4.0)), sp)
            split = cells[:, 2] > sp * 1.25
            leaves.append(cells[~split])
            q = cells[split]; h = q[:, 2] / 2
            cells = np.concatenate([np.stack([q[:, 0] + ox * h, q[:, 1] + oz * h, h], 1) for ox in (0, 1) for oz in (0, 1)]) if len(q) else np.empty((0, 3))
        lv = np.concatenate(leaves)
        out.append((lv[:, :2] + lv[:, 2:3] * rng.uniform(0.2, 0.8, (len(lv), 2)), lv[:, 2] * 0.62))
        return out

    @staticmethod
    def thin(groups, fixed):
        """Greedy thinning: every point keeps its radius free of the points taken before it. Returns the kept ones
        (without `fixed`)."""
        cell = 4.0
        grid = {}
        keep = []
        for p in fixed:
            grid.setdefault((int(p[0] // cell), int(p[1] // cell)), []).append((p[0], p[1]))

        def free(p, r):
            n = int(r // cell) + 1
            cx, cz = int(p[0] // cell), int(p[1] // cell)
            if n > 12:                                             # far cells: too big for the hash, and jittered anyway
                return True
            for ix in range(cx - n, cx + n + 1):
                for iz in range(cz - n, cz + n + 1):
                    for o in grid.get((ix, iz), ()):
                        if (o[0] - p[0]) ** 2 + (o[1] - p[1]) ** 2 < r * r:
                            return False
            return True
        for q, rad in groups:
            for p, r in zip(q.tolist(), np.broadcast_to(rad, (len(q),)).tolist()):
                if free(p, r):
                    grid.setdefault((int(p[0] // cell), int(p[1] // cell)), []).append((p[0], p[1]))
                    keep.append(p)
        return np.array(keep)

    # --- colour ---
    def colours(self, xz, H, ny, f):
        """Linear rgb and rockness per vertex. `ny`: the upward part of the surface normal."""
        s, a, left, dc, si = f
        t = self.t
        pal = {k: srgb(v) for k, v in t["palette"].items()}
        x, z = xz[:, 0], xz[:, 1]
        n1 = fbm(x / 70, z / 70, 4, 61); n2 = fbm(x / 16, z / 16, 3, 62); n3 = fbm(x / 420, z / 420, 3, 63)

        def mix(p, q, w):
            w = np.asarray(w)[..., None]
            return p * (1 - w) + q * w
        col = np.zeros((len(x), 3)); rockc = np.zeros((len(x), 3)); wt = np.zeros(len(x)); floor = np.zeros(len(x))
        last = len(t["ground"]) - 1
        for gi, g in enumerate(t["ground"]):
            w = np.ones(len(x))
            if gi > 0: w = w * sstep(g["nodes"][0] - 14, g["nodes"][0] + 14, si)
            if gi < last: w = w * (1 - sstep(g["nodes"][1] - 14, g["nodes"][1] + 14, si))
            gc = mix(pal[g["grass"][0]], pal[g["grass"][1]], sstep(-0.35, 0.45, n1 + 0.5 * n2 + (g["dry"] - 0.5)))
            rc = mix(pal[g["rock"][0]], pal[g["rock"][1]], sstep(-0.4, 0.4, n2 + 0.6 * np.sin(H * 0.33 + n1 * 3)))
            col += gc * w[:, None]; rockc += rc * w[:, None]; wt += w; floor += g["floor"] * w
        wt = np.maximum(wt, 1e-6)
        col /= wt[:, None]; rockc /= wt[:, None]; floor /= wt
        dune = sstep(950, 975, si) * (1 - sstep(1125, 1150, si))
        col = mix(col, mix(pal["grass_gold"], pal["scrub"], sstep(-0.3, 0.4, n1)), dune * sstep(150, 330, a) * left)
        wood = sstep(0.02, 0.2, n3 + 0.45 * n1) * sstep(130, 260, a) * left           # woods on the hills: dark patches
        near_wood = floor * sstep(0.35, 0.8, floor) * sstep(-0.3, 0.3, n2) * (a < 260)
        col = mix(col, pal["wood"], 0.85 * wood)
        col = mix(col, pal["forest_floor"], 0.8 * near_wood)
        col = mix(col, pal["rock_grey"], 0.8 * sstep(260, 560, H))
        above = H - self.sea
        shore = np.where(left, 0, curve(t["shore"], s))
        town = sstep(243, 249, s) * (1 - sstep(552, 560, s)) * (~left) * (a > 19.3) * (dc > -30)
        sand = np.maximum(sstep(0.4, 0.75, shore) * (1 - sstep(4.2, 6.5, above)) * (dc < 160), town)
        sand = np.where((dc < 3) & (dc > -60) & (above < 1.6), np.maximum(sand, 0.8), sand)
        stone = np.zeros(len(x), bool)
        for q in self.islands:
            on = seg_dist(xz, q["path"]) < q["r"] * 1.35
            if q.get("sand"): sand = np.where(on, 1.0, sand)
            elif q.get("rock") or q.get("dome"): stone |= on
        sand = np.where(stone, 0.0, sand)
        col = mix(col, pal["sand"], sand)
        rock = sstep(0.80, 0.62, ny) * (1 - dune * (a < 300)) * (1 - 0.8 * sand)
        rock = np.where(stone, sstep(0.95, 0.8, ny), rock) * (1 - 0.4 * sstep(1500, 4000, a))
        col = mix(col, rockc, rock)
        wet = sstep(0.75, 0.15, above)
        col = mix(col, rockc * 0.55, wet * (1 - sand))                    # (the shader wets the sand itself)
        self.ground = np.stack([sand, sstep(1.35, 0.35, above) * sand], 1)   # for the shader: how much is sand, how wet it is
        col = mix(col, pal["seabed"], sstep(-0.3, -3.0, above))
        col = col * (1 + 0.10 * n2 + 0.08 * n1)[:, None]
        return np.concatenate([np.clip(col, 0, 1), rock[:, None]], 1)
