"""Flicker measurement of one state of the flicker probe (src/debug/flicker_probe.gd calls it; docs/GRAPHICS.md
"Anti-aliasing modes" - "Flicker").

    python src/debug/flicker.py <raw dir> <width> <height> <frames> <heat map png> <table tsv> <tag> <state>

<raw dir> holds f000.raw ... (grey, 8 bit, width x height, consecutive frames of a standing camera) and colour.png
(the first of them in colour). Per pixel the change from one frame to the next, |g(t+1) - g(t)| in grey levels:
  mean   the mean over every pixel and frame pair (0 = a perfectly still picture)
  >8     % of the pixel changes above 8 levels (visible shimmer)
  >24    % above 24 levels (hard flicker: a pixel toggling between leaf and sky)
  3x3    the mean in each ninth of the picture (top row left to right, then middle, then bottom)
Prints one line "FLICKER <state> ...", appends it to <table tsv> (tab separated, header on first use), writes the
heat map (half size, the per-pixel mean change, max over 2 x 2 pixels so single pixels stay visible, black ... red
... yellow ... white at HEAT_MAX levels, over the dimmed picture) and deletes the raw frames.
"""
import os
import sys

import numpy as np
from PIL import Image

HEAT_MAX = 24.0    # grey levels of mean change that show white in the heat map
LO, HI = 8, 24     # thresholds of the two shares


def main() -> None:
    raw, w, h, n, png, tsv, tag, state = sys.argv[1], int(sys.argv[2]), int(sys.argv[3]), int(sys.argv[4]), \
        sys.argv[5], sys.argv[6], sys.argv[7], sys.argv[8]
    acc = np.zeros((h, w), np.float64)
    lo = hi = 0
    prev = None
    for k in range(n):
        p = os.path.join(raw, "f%03d.raw" % k)
        g = np.fromfile(p, np.uint8).reshape(h, w).astype(np.int16)
        os.remove(p)
        if prev is not None:
            d = np.abs(g - prev)
            acc += d
            lo += int(np.count_nonzero(d > LO))
            hi += int(np.count_nonzero(d > HI))
        prev = g
    pairs = n - 1
    heat = acc / pairs
    total = heat.size * pairs
    cells = []
    for r in range(3):
        for c in range(3):
            cells.append(heat[r * h // 3:(r + 1) * h // 3, c * w // 3:(c + 1) * w // 3].mean())
    line = "%s\t%s\t%dx%d\t%.3f\t%.3f\t%.4f\t%s" % (tag, state, w, h, heat.mean(), 100.0 * lo / total,
                                                    100.0 * hi / total, " ".join("%.2f" % v for v in cells))
    print("FLICKER %-20s mean %.3f  >%d %.3f %%  >%d %.4f %%  3x3 %s" % (state, heat.mean(), LO, 100.0 * lo / total, HI,
                                                                        100.0 * hi / total, " ".join("%.2f" % v for v in cells)))
    new = not os.path.exists(tsv)
    with open(tsv, "a", encoding="utf-8") as f:
        if new:
            f.write("tag\tstate\tsize\tmean\tpct_gt%d\tpct_gt%d\tmean_3x3\n" % (LO, HI))
        f.write(line + "\n")
    # heat map at half size: max over 2 x 2, colour ramp over the dimmed picture
    hh, ww = h // 2 * 2, w // 2 * 2
    m = heat[:hh, :ww].reshape(hh // 2, 2, ww // 2, 2).max(axis=(1, 3))
    v = np.clip(m / HEAT_MAX, 0.0, 1.0)
    ramp = np.stack([np.clip(v * 3.0, 0, 1), np.clip(v * 3.0 - 1.0, 0, 1), np.clip(v * 3.0 - 2.0, 0, 1)], axis=-1)
    cp = os.path.join(raw, "colour.png")
    base = np.zeros_like(ramp)
    if os.path.exists(cp):
        img = Image.open(cp).convert("RGB").resize((ww // 2, hh // 2), Image.BILINEAR)
        base = np.asarray(img, np.float64) / 255.0 * 0.35
        os.remove(cp)
    a = np.clip(v * 4.0, 0, 1)[..., None]
    out = base * (1.0 - a) + ramp * a
    Image.fromarray((np.clip(out, 0, 1) * 255.0).astype(np.uint8)).save(png)


if __name__ == "__main__":
    main()
