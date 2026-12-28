#!/usr/bin/env python3
"""Derives CopperplateHud.ttf from CopperplateCC-Bold.otf: the HUD's digits, R, N and / without the small serifs.

At the HUD's size the serifs are about as wide as the offset of the white highlight edge, so digit and edge together
looked frayed; the game's small bitmap digits hardly show them either. The serifs are cut by a morphological opening
of the outline (shrink by RADIUS, grow again with sharp corners); the bolder weight is built in as well, because
Godot's embolden breaks the sharp inner corners of these outlines.
Needs fonttools and shapely: python3 assets/fonts/make_hud_font.py. The result is under the SIL OFL 1.1 like its source.
"""
import math
import os
from fontTools.fontBuilder import FontBuilder
from fontTools.pens.basePen import BasePen
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.ttLib import TTFont
from shapely.affinity import translate
from shapely.geometry import Polygon
from shapely.geometry.polygon import orient

HERE = os.path.dirname(os.path.abspath(__file__))
CHARS = "0123456789RN/"
RADIUS = 0.048      # em; a bit more than half a serif's width, less than half a stroke
RADIUS_SLASH = 0.035                # the slash is thinner
MIN_EDGE = 10.0     # units
BOLD = 0.0092       # em on every side = variation_embolden 0.28 (hud.gd FONT_BOLD); like there the lower left stays
NAME = "Copperplate HUD"


class Flatten(BasePen):
    """Contours as point lists, curves in 24 steps."""
    def __init__(self, glyphs):
        super().__init__(glyphs)
        self.contours = []

    def _moveTo(self, p):
        self.contours.append([p])

    def _lineTo(self, p):
        self.contours[-1].append(p)

    def _curveToOne(self, b, c, d):
        a = self.contours[-1][-1]
        for i in range(1, 25):
            t = i / 24; s = 1 - t
            self.contours[-1].append(tuple(s**3 * a[j] + 3 * s * s * t * b[j] + 3 * s * t * t * c[j] + t**3 * d[j]
                                           for j in (0, 1)))


def sharpen(pts):
    """Every edge shorter than MIN_EDGE becomes one corner (its middle)."""
    pts = list(pts)
    while True:
        d, i = min((math.dist(pts[i - 1], pts[i]), i) for i in range(len(pts)))
        if d >= MIN_EDGE:
            return pts
        pts[i] = tuple((a + b) / 2 for a, b in zip(pts[i - 1], pts[i]))
        del pts[i - 1]


def main():
    src = TTFont(os.path.join(HERE, "CopperplateCC-Bold.otf"))
    em = src["head"].unitsPerEm
    glyphs, cmap = src.getGlyphSet(), src.getBestCmap()
    out, metrics, names = {".notdef": TTGlyphPen(None).glyph()}, {".notdef": (em // 2, 0)}, {}
    for ch in CHARS:
        name = cmap[ord(ch)]
        pen = Flatten(glyphs)
        glyphs[name].draw(pen)
        shape = Polygon()
        for c in pen.contours:                       # even-odd: counters cut out of the body
            shape = shape.symmetric_difference(Polygon(c).buffer(0))
        r = (RADIUS_SLASH if ch == "/" else RADIUS) * em
        body = shape.buffer(-r).buffer(r, join_style="mitre", mitre_limit=2.5)
        shape = body.intersection(shape)             # never outside the source's outline
        # slivers off, corners sharp (also sharpen): tiny edges at the corners give specks in Godot's distance field
        shape = shape.buffer(-1.5, join_style="mitre").buffer(1.5 + BOLD * em, join_style="mitre", mitre_limit=2.5)
        shape = translate(shape, BOLD * em, BOLD * em).simplify(1.0)
        tt = TTGlyphPen(None)
        for poly in getattr(shape, "geoms", [shape]):
            poly = orient(poly, -1.0)                # TrueType: bodies clockwise
            for ring in (poly.exterior, *poly.interiors):
                pts = [(round(x), round(y)) for x, y in sharpen(ring.coords[:-1])]
                tt.moveTo(pts[0])
                for p in pts[1:]:
                    tt.lineTo(p)
                tt.closePath()
        out[name] = tt.glyph()
        metrics[name] = (src["hmtx"][name][0], 0)
        names[ord(ch)] = name
    fb = FontBuilder(em, isTTF=True)
    fb.setupGlyphOrder(list(out))
    fb.setupCharacterMap(names)
    fb.setupGlyf(out)
    fb.setupHorizontalMetrics({n: (w, fb.font["glyf"][n].xMin if fb.font["glyf"][n].numberOfContours else 0)
                               for n, (w, _) in metrics.items()})
    fb.setupHorizontalHeader(ascent=src["hhea"].ascent, descent=src["hhea"].descent)
    holder = src["name"].getDebugName(0) or ""
    fb.setupNameTable({"copyright": holder + " (modified: no serifs, bolder)", "familyName": NAME, "styleName": "Bold",
                       "psName": NAME.replace(" ", "") + "-Bold", "fullName": NAME + " Bold",
                       "licenseDescription": "SIL Open Font License, Version 1.1"})
    fb.setupOS2()
    fb.setupPost()
    fb.font["head"].created = fb.font["head"].modified = src["head"].modified      # same bytes on every run
    fb.font.recalcTimestamp = False
    fb.save(os.path.join(HERE, "CopperplateHud.ttf"))


if __name__ == "__main__":
    main()
