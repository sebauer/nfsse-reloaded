"""Letters for signs and names as meshes: three free fonts (assets/reimagined/fonts, SIL Open Font License; ASSETS.md) set by Blender.
`road` = highway signs, `shop` = shop fronts, boards and gates, `script` = names in handwriting. Outside Blender (quick views of a single shape)
strokes on a 4 x 6 grid stand in for them."""
import os

import numpy as np

try: import bpy
except ImportError: bpy = None

FONTS = {"road": "BarlowSemiCondensed-Bold.ttf", "shop": "Bungee-Regular.ttf", "script": "Pacifico-Regular.ttf"}
_font, _made = {}, {}


def make_text(txt, size, depth, face=False, font="shop"):
    """Vertices and triangles of `txt`: capitals `size` high, centred on x, standing on y = 0, readable from +z; `face`: only the front."""
    if bpy is None: return strokes(txt, size, depth, face)
    key = (txt, font, face)
    if key not in _made:
        if font not in _font:
            _font[font] = bpy.data.fonts.load(os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "assets", "reimagined", "fonts", FONTS[font]))
            _font[font + " cap"] = np.ptp(raw("H", font, 0.0)[0][:, 1])
        v, f = raw(txt, font, 0.0 if face else 0.5); v = v / (_font[font + " cap"], _font[font + " cap"], 1.0); v[:, 0] -= (v[:, 0].min() + v[:, 0].max()) / 2; _made[key] = (v, f)
    v, f = _made[key]; return v * (size, size, depth), f


def raw(txt, font, extrude):
    c = bpy.data.curves.new("text", "FONT"); c.body = txt; c.font = _font[font]; c.extrude = extrude; c.resolution_u = 2 if font != "script" else 3; c.fill_mode = "FRONT" if extrude == 0.0 else "BOTH"
    o = bpy.data.objects.new("text", c); m = bpy.data.meshes.new_from_object(o); m.calc_loop_triangles()
    v = np.empty(len(m.vertices) * 3, np.float32); m.vertices.foreach_get("co", v); f = np.empty(len(m.loop_triangles) * 3, np.int32); m.loop_triangles.foreach_get("vertices", f)
    bpy.data.objects.remove(o); bpy.data.curves.remove(c); bpy.data.meshes.remove(m); return v.reshape(-1, 3).astype(float), f.reshape(-1, 3)


STROKES = {
    "A": [(0, 0, 0, 4.5), (0, 4.5, 2, 6), (2, 6, 4, 4.5), (4, 4.5, 4, 0), (0, 2.4, 4, 2.4)],
    "B": [(0, 0, 0, 6), (0, 6, 3.4, 6), (3.4, 6, 3.4, 3.2), (0, 3.2, 4, 3.2), (4, 3.2, 4, 0), (4, 0, 0, 0)],
    "C": [(4, 6, 0, 6), (0, 6, 0, 0), (0, 0, 4, 0)],
    "D": [(0, 0, 0, 6), (0, 6, 2.8, 6), (2.8, 6, 4, 4.6), (4, 4.6, 4, 1.4), (4, 1.4, 2.8, 0), (2.8, 0, 0, 0)],
    "E": [(4, 6, 0, 6), (0, 6, 0, 0), (0, 0, 4, 0), (0, 3.1, 3.2, 3.1)],
    "F": [(4, 6, 0, 6), (0, 6, 0, 0), (0, 3.1, 3.2, 3.1)],
    "G": [(4, 6, 0, 6), (0, 6, 0, 0), (0, 0, 4, 0), (4, 0, 4, 2.8), (4, 2.8, 2.2, 2.8)],
    "H": [(0, 0, 0, 6), (4, 0, 4, 6), (0, 3, 4, 3)],
    "I": [(0.4, 0, 0.4, 6)],
    "J": [(4, 6, 4, 0), (4, 0, 0, 0), (0, 0, 0, 1.8)],
    "K": [(0, 0, 0, 6), (0, 2.6, 4, 6), (1.4, 3.7, 4, 0)],
    "L": [(0, 6, 0, 0), (0, 0, 3.8, 0)],
    "M": [(0, 0, 0, 6), (0, 6, 2.4, 2.8), (2.4, 2.8, 4.8, 6), (4.8, 6, 4.8, 0)],
    "N": [(0, 0, 0, 6), (0, 6, 4, 0), (4, 0, 4, 6)],
    "O": [(0, 0, 0, 6), (0, 6, 4, 6), (4, 6, 4, 0), (4, 0, 0, 0)],
    "P": [(0, 0, 0, 6), (0, 6, 4, 6), (4, 6, 4, 2.8), (4, 2.8, 0, 2.8)],
    "R": [(0, 0, 0, 6), (0, 6, 4, 6), (4, 6, 4, 2.8), (4, 2.8, 0, 2.8), (1.8, 2.8, 4, 0)],
    "S": [(4, 6, 0, 6), (0, 6, 0, 3.1), (0, 3.1, 4, 3.1), (4, 3.1, 4, 0), (4, 0, 0, 0)],
    "T": [(0, 6, 4.2, 6), (2.1, 6, 2.1, 0)],
    "U": [(0, 6, 0, 0), (0, 0, 4, 0), (4, 0, 4, 6)],
    "V": [(0, 6, 2, 0), (2, 0, 4, 6)],
    "Y": [(0, 6, 2.1, 3), (4.2, 6, 2.1, 3), (2.1, 3, 2.1, 0)],
    "Q": [(0, 0, 0, 6), (0, 6, 4, 6), (4, 6, 4, 0), (4, 0, 0, 0), (2.6, 1.6, 4.4, -0.6)],
    "W": [(0, 6, 1.2, 0), (1.2, 0, 2.6, 4.4), (2.6, 4.4, 4.0, 0), (4.0, 0, 5.2, 6)],
    "X": [(0, 0, 4, 6), (0, 6, 4, 0)],
    "Z": [(0, 6, 4, 6), (4, 6, 0, 0), (0, 0, 4, 0)],
    "0": [(0, 0, 0, 6), (0, 6, 3.4, 6), (3.4, 6, 3.4, 0), (3.4, 0, 0, 0)],
    "1": [(0.2, 4.8, 1.6, 6), (1.6, 6, 1.6, 0)],
    "2": [(0, 6, 3.6, 6), (3.6, 6, 3.6, 3.2), (3.6, 3.2, 0, 3.2), (0, 3.2, 0, 0), (0, 0, 3.6, 0)],
    "3": [(0, 6, 3.6, 6), (3.6, 6, 3.6, 0), (3.6, 0, 0, 0), (0.8, 3.1, 3.6, 3.1)],
    "4": [(0, 6, 0, 2.6), (0, 2.6, 3.6, 2.6), (3.6, 6, 3.6, 0)],
    "5": [(3.6, 6, 0, 6), (0, 6, 0, 3.2), (0, 3.2, 3.6, 3.2), (3.6, 3.2, 3.6, 0), (3.6, 0, 0, 0)],
    "6": [(3.6, 6, 0, 6), (0, 6, 0, 0), (0, 0, 3.6, 0), (3.6, 0, 3.6, 3.2), (3.6, 3.2, 0, 3.2)],
    "7": [(0, 6, 3.6, 6), (3.6, 6, 1.2, 0)],
    "8": [(0, 0, 0, 6), (0, 6, 3.6, 6), (3.6, 6, 3.6, 0), (3.6, 0, 0, 0), (0, 3.1, 3.6, 3.1)],
    "9": [(3.6, 3.0, 0, 3.0), (0, 3.0, 0, 6), (0, 6, 3.6, 6), (3.6, 6, 3.6, 0), (3.6, 0, 0, 0)],
    "-": [(0, 3, 2.4, 3)],
    "'": [(0.3, 6, 0.3, 4.6)],
}
W = 0.5             # half the stroke's width, in grid units


def strokes(txt, size, depth, face=False):
    """The stand-in. Vertices and triangles of `txt`: cap height `size`, centred on x, standing on y = 0, readable from +z."""
    V, F, x, n = [], [], 0.0, 0
    for ch in txt.upper():
        if ch not in STROKES:
            x += 3.2
            continue
        st = np.array(STROKES[ch], float); wide = st[:, [0, 2]].max()
        for i, (x0, y0, x1, y1) in enumerate(st):
            a, b = np.array([x + x0, y0]), np.array([x + x1, y1]); d = (b - a) / np.linalg.norm(b - a); q = np.array([-d[1], d[0]]) * W
            a, b = a - d * W * 0.98, b + d * W * 0.98; z = 0.5 + 0.004 * i          # (strokes that cross do not lie in one plane)
            r = [a - q, b - q, b + q, a + q]
            if face: V += [(p[0], p[1], z) for p in r]; F += [(n, n + 1, n + 2), (n, n + 2, n + 3)]; n += 4; continue
            V += [(p[0], p[1], z) for p in r] + [(p[0], p[1], -0.5) for p in r]
            F += [(n, n + 1, n + 2), (n, n + 2, n + 3), (n + 5, n + 4, n + 7), (n + 5, n + 7, n + 6)]
            F += [t for k in range(4) for t in ((n + 4 + k, n + 4 + (k + 1) % 4, n + (k + 1) % 4), (n + 4 + k, n + (k + 1) % 4, n + k))]
            n += 8
        x += wide + 1.9
    v = np.array(V); k = size / 6.0
    v[:, 0] = (v[:, 0] - (x - 1.9) / 2) * k; v[:, 1] *= k; v[:, 2] *= depth
    return v, np.array(F)
