"""American road furniture of the Reimagined look: signs, signals on mast arms, street lamps, hydrants, billboards, utility poles
with wires, guard rail. Names, route marks and advertisements are invented. Shapes stand on y = 0, their front is +z."""
import math

import numpy as np

from lettering import make_text
from meshlib import Mesh

PI = math.pi
GALV, GREEN, WHITE, BLACK, YELLOW = (0.29, 0.295, 0.30, 0.0), (0.006, 0.135, 0.062, 0.0), (0.72, 0.72, 0.70, 0.0), (0.015, 0.015, 0.016, 0.0), (0.72, 0.42, 0.012, 0.0)
RED, BLUE, WOOD, DARK, ORANGE = (0.42, 0.022, 0.018, 0.0), (0.012, 0.075, 0.26, 0.0), (0.155, 0.105, 0.068, 0.0), (0.045, 0.047, 0.05, 0.0), (0.72, 0.20, 0.02, 0.0)
CONC = (0.40, 0.385, 0.355, 0.0)


def text(m, txt, size, x, y, z, col, mat="rb_paint", depth=0.012, yaw=0.0, font="road"):
    """Flat letters, centred on x, their foot on y, in front of z."""
    v, f = make_text(txt, size, depth, True, font); s, c = math.sin(yaw), math.cos(yaw)
    m.add(np.stack([v[:, 0] * c + v[:, 2] * s, v[:, 1], -v[:, 0] * s + v[:, 2] * c], 1) + (x, y, z), f, col, mat=mat)


def plate(m, x, y, z, w, h, col, edge=None, r=0.0, mat="rb_paint"):
    """A sheet w x h, its middle at (x, y), with a border line; seen from behind it is bare metal."""
    m.add([(x - w / 2, y - h / 2, z), (x + w / 2, y - h / 2, z), (x + w / 2, y + h / 2, z), (x - w / 2, y + h / 2, z)], [(0, 1, 2), (0, 2, 3)], col if edge is None else edge, mat=mat)
    m.add([(x - w / 2, y - h / 2, z - .012), (x + w / 2, y - h / 2, z - .012), (x + w / 2, y + h / 2, z - .012), (x - w / 2, y + h / 2, z - .012)], [(0, 2, 1), (0, 3, 2)], GALV, mat="rb_metal")
    if edge is not None: b = min(w, h) * 0.035 + 0.008; m.add([(x - w / 2 + b, y - h / 2 + b, z + .003), (x + w / 2 - b, y - h / 2 + b, z + .003), (x + w / 2 - b, y + h / 2 - b, z + .003), (x - w / 2 + b, y + h / 2 - b, z + .003)], [(0, 1, 2), (0, 2, 3)], col, mat=mat)


def shield(m, x, y, z, s, num, back=WHITE, ink=BLACK):
    """Our own route mark: a wave under a number in a rounded field."""
    an = np.linspace(0, 2 * PI, 25)[:-1]; e = 0.55; pts = [(x + s * 0.55 * math.copysign(abs(math.cos(a)) ** e, math.cos(a)), y + s * 0.5 * math.copysign(abs(math.sin(a)) ** e, math.sin(a)), z) for a in an]
    m.add(pts + [(x, y, z)], [(i, (i + 1) % 24, 24) for i in range(24)], ink); m.add([(x + (p[0] - x) * 0.92, y + (p[1] - y) * 0.92, z + .003) for p in pts] + [(x, y, z + .003)], [(i, (i + 1) % 24, 24) for i in range(24)], back)
    text(m, num, s * 0.42, x, y - s * 0.10, z + .004, ink); q = [(x - s * 0.36 + s * 0.72 * i / 8, y - s * 0.28 + s * 0.05 * math.sin(i * 1.6), z + .006) for i in range(9)]
    for a, b in zip(q, q[1:]): m.add([(a[0], a[1] - s * .025, a[2]), (b[0], b[1] - s * .025, b[2]), (b[0], b[1] + s * .025, b[2]), (a[0], a[1] + s * .025, a[2])], [(0, 1, 2), (0, 2, 3)], ink)


def post(m, x, h, wood=False, z=-0.045):
    if wood: m.use("rb_wood").box(x, -0.6, z - 0.04, 0.10, h + 0.6, 0.10, WOOD); m.use("rb_paint")
    else: m.use("rb_metal").box(x, -0.6, z, 0.055, h + 0.6, 0.05, GALV); m.use("rb_paint")


def speed(n="55"):
    m = Mesh("rb_paint"); post(m, 0, 2.95); plate(m, 0, 2.25, 0, 0.92, 1.22, WHITE, BLACK); text(m, "SPEED", 0.15, 0, 2.60, .004, BLACK); text(m, "LIMIT", 0.15, 0, 2.36, .004, BLACK); text(m, n, 0.44, 0, 1.75, .004, BLACK)
    return m


def diamond(kind="curve_r", advisory=None):
    """A yellow warning sign with an arrow."""
    m = Mesh("rb_paint"); post(m, 0, 2.6, True); y, s = 2.25, 0.62
    for k, c, z in ((1.0, BLACK, 0.0), (0.93, YELLOW, .003)): m.add([(0, y - s * k, z), (s * k, y, z), (0, y + s * k, z), (-s * k, y, z)], [(0, 1, 2), (0, 2, 3)], c)
    m.add([(0, y - s, -.012), (s, y, -.012), (0, y + s, -.012), (-s, y, -.012)], [(0, 2, 1), (0, 3, 2)], GALV, mat="rb_metal")
    f = -1 if kind.endswith("_l") else 1                                       # (who looks at the front has +x on his right)
    path = {"curve": [(0, -0.36), (0, -0.05), (0.06, 0.10), (0.19, 0.22)], "wind": [(0, -0.36), (0.13, -0.18), (-0.10, 0.04), (0.02, 0.26)]}["wind" if kind == "wind" else "curve"]
    p = np.array(path) * (f, 1) + (0, y); w = 0.045
    for a, b in zip(p, p[1:]): d = (b - a) / np.linalg.norm(b - a); q = np.array([-d[1], d[0]]) * w; m.add([(*(a - q - d * .02), .006), (*(b - q + d * .02), .006), (*(b + q + d * .02), .006), (*(a + q - d * .02), .006)], [(0, 1, 2), (0, 2, 3)], BLACK)
    d = (p[-1] - p[-2]) / np.linalg.norm(p[-1] - p[-2]); q = np.array([-d[1], d[0]]) * 0.12; e = p[-1]; m.add([(*(e - q), .006), (*(e + d * 0.17), .006), (*(e + q), .006)], [(0, 1, 2)], BLACK)
    if advisory: plate(m, 0, 1.35, 0, 0.5, 0.5, YELLOW, BLACK); text(m, advisory, 0.24, 0, 1.28, .004, BLACK); text(m, "MPH", 0.07, 0, 1.16, .004, BLACK)
    return m


def chevron(right=True):
    m = Mesh("rb_paint"); post(m, 0, 1.95); plate(m, 0, 1.55, 0, 0.62, 0.78, YELLOW, BLACK); s = 1 if right else -1
    m.add([(0.20 * s, 1.55, .005), (-0.02 * s, 1.86, .005), (-0.22 * s, 1.86, .005), (0.0, 1.55, .005), (-0.22 * s, 1.24, .005), (-0.02 * s, 1.24, .005)], [(0, 1, 2), (0, 2, 3), (0, 3, 4), (0, 4, 5)], BLACK)
    return m


def guide(rows, num="7", w=3.4):
    """A green guide sign on two posts: [(name, miles), ...] and a route mark above."""
    m = Mesh("rb_paint"); h = 0.42 * len(rows) + 0.36; y = 2.2 + h / 2
    for x in (-w * 0.36, w * 0.36): post(m, x, 2.2 + h, True)
    plate(m, 0, y, 0, w, h, GREEN, WHITE)
    for i, (t, d) in enumerate(rows):
        yy = y + h / 2 - 0.50 - 0.42 * i; V, _ = make_text(t, 0.22, 0.01, True, "road"); text(m, t, 0.22, -w / 2 + 0.22 + np.ptp(V[:, 0]) / 2, yy, .004, WHITE)
        if d: text(m, d, 0.22, w / 2 - 0.42, yy, .004, WHITE)
    if num: shield(m, 0, 2.2 + h + 0.42, 0, 0.72, num); m.use("rb_metal").box(0, 2.1 + h, -0.05, 0.06, 0.9, 0.05, GALV); m.use("rb_paint")
    return m


def route(num="7"):
    m = Mesh("rb_paint"); post(m, 0, 2.9); shield(m, 0, 2.3, 0.01, 0.8, num); plate(m, 0, 2.86, 0.01, 0.6, 0.26, WHITE, BLACK); text(m, "NORTH", 0.11, 0, 2.80, .016, BLACK)
    return m


def object_marker():
    m = Mesh("rb_paint"); post(m, 0, 1.35); plate(m, 0, 0.95, 0, 0.30, 0.86, YELLOW)
    for i in range(4): y = 0.60 + 0.2 * i; m.add([(-0.15, y, .004), (0.15, y + 0.14, .004), (0.15, y + 0.23, .004), (-0.15, y + 0.09, .004)], [(0, 1, 2), (0, 2, 3)], BLACK)
    return m


def delineator():
    m = Mesh("rb_paint"); m.box(0, -0.2, 0, 0.10, 1.25, 0.012, WHITE, open_bottom=False); m.box(0, 0.86, 0.008, 0.075, 0.12, 0.004, (0.75, 0.70, 0.55, 0), open_bottom=False)
    return m


def call_box():
    m = Mesh("rb_metal"); m.bar((0, -0.4, 0), (0, 2.9, 0), 0.045, GALV, 8); m.use("rb_paint").box(0, 1.15, 0.10, 0.28, 0.42, 0.20, YELLOW, open_bottom=False); plate(m, 0, 2.6, 0.05, 0.46, 0.56, BLUE, WHITE); text(m, "CALL", 0.11, 0, 2.62, 0.056, WHITE); text(m, "BOX", 0.11, 0, 2.44, 0.056, WHITE)
    return m


def street_name(name):
    """Two green blades on top of a post."""
    m = Mesh("rb_metal"); m.bar((0, 0, 0), (0, 3.0, 0), 0.035, GALV, 8); m.use("rb_paint"); w = 0.16 * len(name) + 0.35
    for yaw, y in ((0, 3.02), (PI / 2, 3.26)):
        q = Mesh("rb_paint")
        for s in (1, -1): q.add([(-w / 2, y, .01 * s), (w / 2, y, .01 * s), (w / 2, y + 0.22, .01 * s), (-w / 2, y + 0.22, .01 * s)], [(0, 1, 2), (0, 2, 3)], GREEN); text(q, name, 0.12, 0, y + 0.05, .014 * s, WHITE, yaw=0 if s > 0 else PI)
        m.merge(q, (0, 0, 0), yaw)
    return m


def signal_head(m, x, y, z, lit=2, horizontal=False):
    """Three lenses in a black box with a back plate; `lit`: 0 red, 1 amber, 2 green."""
    m.use("rb_paint").box(x, y, z, 0.62, 1.25, 0.03, BLACK, open_bottom=False); m.box(x, y + 0.1, z + 0.10, 0.34, 1.05, 0.20, (0.03, 0.03, 0.03, 0), open_bottom=False)
    for i, (off, on) in enumerate((((0.06, 0.006, 0.006, 0), (0.75, 0.05, 0.03, 0)), ((0.07, 0.04, 0.004, 0), (0.75, 0.42, 0.02, 0)), ((0.004, 0.05, 0.03, 0), (0.08, 0.78, 0.40, 0)))):
        cy = y + 0.98 - 0.34 * i; an = np.linspace(0, 2 * PI, 13)[:-1]; m.add([(x, cy, z + 0.205)] + [(x + 0.125 * math.cos(a), cy + 0.125 * math.sin(a), z + 0.205) for a in an], [(0, 1 + k, 1 + (k + 1) % 12) for k in range(12)], on if i == lit else off)
        m.tube([(x - 0.15, cy, z + 0.28), (x - 0.10, cy + 0.13, z + 0.30), (x + 0.10, cy + 0.13, z + 0.30), (x + 0.15, cy, z + 0.28)], [0.02] * 4, (0.03, 0.03, 0.03, 0), 4, True, False)
    m.use("rb_metal")


def mast_arm(reach, name, lit=2):
    """A signal on a mast arm over the lanes: the pole at the origin, the arm towards -x, lights looking along +z."""
    reach = -reach; e = -1
    m = Mesh("rb_metal"); m.revolve([(0.30, 0), (0.30, 0.06), (0.17, 0.10), (0.14, 6.6), (0.10, 9.2)], GALV, 12, True); y = 6.75
    m.tube([(0, y, 0), (reach * 0.5, y + 0.22, 0), (reach, y + 0.32, 0)], [0.10, 0.08, 0.055], GALV, 8, True); m.tube([(0, 9.0, 0), (0.9 * e, 9.5, 0), (2.4 * e, 9.75, 0)], [0.05, 0.045, 0.04], GALV, 6, True); m.box(2.9 * e, 9.68, 0, 0.75, 0.13, 0.30, DARK, open_bottom=False)
    for x in (reach + 0.4, reach * 0.62): signal_head(m, x, 6.45, 0.14, lit)
    signal_head(m, 0.34, 3.1, 0.12, lit); w = 0.21 * len(name) + 0.4; x = reach * 0.30
    m.use("rb_paint")
    for s in (1, -1): m.add([(x - w / 2, 6.35, 0.1 * s), (x + w / 2, 6.35, 0.1 * s), (x + w / 2, 6.77, 0.1 * s), (x - w / 2, 6.77, 0.1 * s)], [(0, 1, 2), (0, 2, 3)], GREEN); text(m, name, 0.24, x, 6.44, 0.106 * s, WHITE, yaw=0 if s > 0 else PI)
    m.use("rb_paint").box(-0.02, 1.0, 0.18, 0.12, 0.22, 0.08, YELLOW, open_bottom=False)
    return m


def cobra(h=9.2, arm=2.6):
    """The street lamp of American cities: a tapered mast, a bent arm, a flat head."""
    m = Mesh("rb_metal"); m.revolve([(0.20, 0), (0.20, 0.35), (0.11, 0.42), (0.075, h)], GALV, 9, True); m.tube([(0, h - 0.5, 0), (0, h + 0.15, arm * 0.35), (0, h + 0.42, arm)], [0.05, 0.045, 0.035], GALV, 6, True, False); m.box(0, h + 0.33, arm + 0.32, 0.28, 0.14, 0.78, GALV, top=0.7, open_bottom=False); m.box(0, h + 0.315, arm + 0.38, 0.20, 0.02, 0.45, (0.72, 0.70, 0.62, 0.1), open_bottom=False)
    return m


def hydrant(col=YELLOW):
    m = Mesh("rb_paint"); m.revolve([(0.17, 0), (0.17, 0.05), (0.115, 0.07), (0.115, 0.48), (0.15, 0.50), (0.15, 0.55), (0.125, 0.58), (0.10, 0.68), (0.045, 0.73), (0.045, 0.79), (0.0, 0.80)], col, 12, True)
    for a, b, r in (((-0.21, 0.40, 0), (0.21, 0.40, 0), 0.055), ((0, 0.36, 0), (0, 0.36, 0.20), 0.075)): m.bar(a, b, r, col, 8)
    return m


def meter():
    m = Mesh("rb_metal"); m.bar((0, 0, 0), (0, 1.15, 0), 0.03, GALV, 8); m.use("rb_paint").revolve([(0.05, 1.12), (0.085, 1.20), (0.085, 1.36), (0.04, 1.45), (0, 1.46)], DARK, 10, True)
    return m


def news_box(col):
    m = Mesh("rb_paint"); m.box(0, 0.35, 0, 0.45, 0.75, 0.40, col, open_bottom=False); m.box(0, 0.78, 0.205, 0.34, 0.26, 0.01, (0.65, 0.64, 0.60, 0), open_bottom=False); m.box(0, 0, 0, 0.30, 0.35, 0.28, DARK)
    return m


def pole(h=11.5, arms=2, lamp=False):
    """A wooden utility pole; its cross arms lie along x (the wires run along z)."""
    m = Mesh("rb_wood"); g = (0.19, 0.145, 0.11, 0.0); m.tube([(0, -1.2, 0), (0, h * 0.5, 0), (0, h, 0)], [0.19, 0.16, 0.12], g, 8, True)
    for i in range(arms):
        y = h - 0.55 - 1.15 * i; m.box(0, y, 0.12, 2.5, 0.13, 0.11, g, open_bottom=False)
        for x in (-1.12, -0.55, 0.55, 1.12): m.use("rb_paint").revolve([(0.045, y + 0.13), (0.06, y + 0.20), (0.03, y + 0.30)], (0.16, 0.10, 0.07, 0.0), 6, True, (x, 0, 0.12)); m.use("rb_wood")
        for s in (-1, 1): m.use("rb_metal").bar((s * 0.7, y, 0.12), (0, y - 0.6, 0.12), 0.018, GALV, 3); m.use("rb_wood")
    m.use("rb_metal").revolve([(0.0, h - 3.4), (0.24, h - 3.4), (0.24, h - 2.5), (0.0, h - 2.45)], GALV, 10, True, (0.42, 0, 0))
    if lamp: m.tube([(0, h - 4.2, 0), (0, h - 3.6, 1.2), (0, h - 3.5, 2.2)], [0.035] * 3, GALV, 5, True, False); m.box(0, h - 3.6, 2.5, 0.24, 0.12, 0.65, GALV, open_bottom=False)
    return m


WIRES = [(x, 11.5 - 0.55 - 1.15 * i + 0.30) for i in range(2) for x in (-1.12, -0.55, 0.55, 1.12)] + [(0.0, 7.6)]


def wires(m, a, b, sag=0.9, points=WIRES, r=0.012):
    """The wires between two poles a, b = (position, unit vector along the cross arms)."""
    t = np.linspace(0, 1, 7)
    for x, y in points:
        p, q = a[0] + a[1] * x + (0, y, 0), b[0] + b[1] * x + (0, y, 0); c = p + (q - p) * t[:, None]; c[:, 1] -= sag * 4 * t * (1 - t); k = r * (2.2 if y < 8 else 1)
        m.tube(c, [k] * 7, (0.02, 0.02, 0.022, 0.0), 3, True, False, mat="rb_metal")


ADS = [("PELICAN COVE", "SEAFOOD ON THE PIER", (0.03, 0.13, 0.21, 0), (0.75, 0.66, 0.48, 0), "fish"), ("RADIO 88 SURF", "ALL DAY - ALL COAST", (0.62, 0.16, 0.05, 0), (0.76, 0.72, 0.60, 0), "sun"), ("SEA LANTERN MOTEL", "NEXT EXIT - VACANCY", (0.10, 0.045, 0.14, 0), (0.80, 0.60, 0.16, 0), "wave"), ("TIDEWATER BOARDS", "HAND SHAPED SINCE 71", (0.62, 0.54, 0.38, 0), (0.05, 0.16, 0.20, 0), "board")]


def billboard(i, w=9.6, h=3.6, up=5.4):
    """A hoarding on one steel post with a catwalk; what it advertises does not exist."""
    a, b, back, ink, pic = ADS[i % len(ADS)]; m = Mesh("rb_metal"); m.revolve([(0.42, -1), (0.38, up)], GALV, 12, True, (0, 0, -0.22)); y = up + h / 2; m.use("rb_paint")
    m.box(0, up - 0.1, -0.25, w + 0.3, h + 0.2, 0.35, DARK, open_bottom=False)
    for s, yaw in ((1, 0.0), (-1, PI)):
        q = Mesh("rb_paint"); q.add([(-w / 2, up, 0), (w / 2, up, 0), (w / 2, up + h, 0), (-w / 2, up + h, 0)], [(0, 1, 2), (0, 2, 3)], back); V, _ = make_text(a, 1.0, 0.01, True); k = min(0.9, w * 0.60 / np.ptp(V[:, 0])); text(q, a, k, w * 0.12, y + 0.05, .01, ink, font="shop"); V, _ = make_text(b, 1.0, 0.01, True, "road"); text(q, b, min(0.42, w * 0.60 / np.ptp(V[:, 0])), w * 0.12, y - 0.95, .01, ink)
        cx = -w * 0.36; an = np.linspace(0, 2 * PI, 25)[:-1]
        if pic == "sun":
            q.add([(cx, y, .01)] + [(cx + 0.85 * math.cos(t), y + 0.85 * math.sin(t), .01) for t in an], [(0, 1 + j, 1 + (j + 1) % 24) for j in range(24)], (0.80, 0.55, 0.12, 0))
            for j in range(4): q.add([(cx - 1, y - 0.15 - 0.2 * j, .014), (cx + 1, y - 0.15 - 0.2 * j, .014), (cx + 1, y - 0.08 - 0.2 * j, .014), (cx - 1, y - 0.08 - 0.2 * j, .014)], [(0, 1, 2), (0, 2, 3)], back)
        elif pic == "board": q.add([(cx, y, .01)] + [(cx + 0.30 * math.cos(t), y + 1.45 * math.copysign(abs(math.sin(t)) ** 1.0, math.sin(t)), .01) for t in an], [(0, 1 + j, 1 + (j + 1) % 24) for j in range(24)], (0.62, 0.17, 0.05, 0)); q.add([(cx - .03, y - 1.4, .014), (cx + .03, y - 1.4, .014), (cx + .03, y + 1.4, .014), (cx - .03, y + 1.4, .014)], [(0, 1, 2), (0, 2, 3)], (0.75, 0.70, 0.55, 0))
        elif pic == "fish": q.add([(cx, y, .01)] + [(cx + 0.95 * math.cos(t), y + 0.42 * math.sin(t), .01) for t in an], [(0, 1 + j, 1 + (j + 1) % 24) for j in range(24)], ink); q.add([(cx - 0.8, y, .01), (cx - 1.4, y + 0.5, .01), (cx - 1.4, y - 0.5, .01)], [(0, 1, 2)], ink)
        else:
            for j in range(3): p = [(cx - 1.1 + 2.2 * n / 12, y + 0.5 - 0.5 * j + 0.16 * math.sin(n * 1.05 + j)) for n in range(13)]; [q.add([(u[0], u[1] - .08, .01), (v[0], v[1] - .08, .01), (v[0], v[1] + .08, .01), (u[0], u[1] + .08, .01)], [(0, 1, 2), (0, 2, 3)], ink) for u, v in zip(p, p[1:])]
        m.merge(q, (0, 0, 0.0 if s > 0 else -0.5) if s > 0 else (0, 0, -0.44), yaw)
    m.use("rb_metal").box(0, up - 0.35, 0.35, w, 0.05, 0.6, GALV, open_bottom=False)
    for x in (-w * 0.33, 0, w * 0.33): m.bar((x, up - 0.3, 0.6), (x, up - 0.1, 1.2), 0.03, GALV, 4); m.box(x, up - 0.12, 1.25, 0.5, 0.10, 0.2, DARK, open_bottom=False)
    return m


def welcome():
    """The town's sign: painted boards between two timber posts on a stone foot, shrubs around it."""
    m = Mesh("rb_stone"); m.box(0, -0.4, 0, 6.4, 1.0, 0.9, (0.36, 0.31, 0.25, 0.0)); m.use("rb_wood")
    for x in (-2.8, 2.8): m.box(x, 0.5, 0, 0.30, 3.3, 0.30, (0.24, 0.17, 0.115, 0))
    for i in range(6): m.box(0, 0.85 + 0.42 * i, 0, 5.3, 0.40, 0.09, (0.045, 0.115, 0.135, 0), open_bottom=False)
    for s, yaw in ((1, 0.0), (-1, PI)): text(m, "WELCOME TO", 0.26, 0, 2.72, 0.06 * s, WHITE, yaw=yaw); text(m, "Pelican Beach", 0.52, 0, 1.86, 0.06 * s, (0.75, 0.62, 0.36, 0), yaw=yaw, font="script"); text(m, "ELEV 14 - POP 8420", 0.22, 0, 1.30, 0.06 * s, WHITE, yaw=yaw)
    return m
