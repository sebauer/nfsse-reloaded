"""Finds flashes and pops in a filmed drive (verify/film.gd), i.e. parts of the picture that change by themselves and not
because the camera moves:

  python verify/flashes.py <folder of f*.jpg> [--top=12] [--sheet=<png>] [--kind=blink|step|flash] [--ref=<folder of a second film>] [--truth=<folder>]

Film slowly (--speed=24, 60 frames per second): every field of the picture (32 px of a 1080 line picture) is looked for in the
frame before within +-12 x +-4 px of a 272 line picture; what cannot be found there is new.
step    a field that differs from its best match by STEP grey levels or more on average, and by twice as much as in the frames
        before and after: something appeared, vanished or was exchanged in one frame ("+" brighter, "-" darker).
flash   a brighter step that is taken back (a darker step in the same place) within LONG frames; at 150 km/h that is 1/6 of the time.
--truth=<folder>: the same drive filmed with --filmfull (every thing in its full version at any distance). Then the film is not
held against its own frame before but against the truth, so motion cancels out at any speed: step = the difference to the truth
changes by STEP levels in one frame, flash = brighter than the truth by STEP or more for at most 6 frames (fine leaves
that differ and rush past count here), blink = off by STEP for one or two frames while the 5 x 5 fields around are off by less than 0.4
of that before and after: things that go missing for a moment, the surest sign of a fault.

Prints totals and the strongest events: frame, road node (nodes.txt), place, size. --sheet: these as crops (before, frame, after).
What leaves or enters at the picture's edge, and very near things, can still count: compare two films of the same drive."""
import glob
import os
import sys
from concurrent.futures import ProcessPoolExecutor

import numpy as np
from PIL import Image, ImageDraw

STEP, LONG, SX, SY = 9.0, 45, 12, 4
opt = {a[2:].split("=")[0]: (a.split("=") + [""])[1] for a in sys.argv[1:] if a.startswith("--")}


def grey(f):
    im = Image.open(f); w, h = im.size; W = round(272 * w / h / 8) * 8; im.draft("L", (W, 272)); return np.asarray(im.convert("L").resize((W, 272), Image.BOX), np.int16)


def chunk(files):
    """Per frame but the first: what is left of every field after the best match, and the change of its brightness."""
    prev = grey(files[0]); H, W = prev.shape; out = []
    for f in files[1:]:
        cur = grey(f); pad = np.pad(prev, ((SY, SY), (SX, SX)), mode="edge"); best = np.full((H // 8, W // 8), 1e9, np.float32); sign = np.zeros_like(best)
        for dy in range(-SY, SY + 1):
            for dx in range(-SX, SX + 1):
                d = cur - pad[SY + dy:SY + dy + H, SX + dx:SX + dx + W]; e = np.abs(d).reshape(H // 8, 8, W // 8, 8).sum((1, 3), dtype=np.int32) / 64.0; u = e < best
                if u.any(): best[u] = e[u]; sign[u] = (d.reshape(H // 8, 8, W // 8, 8).sum((1, 3), dtype=np.int32) / 64.0)[u]
        out.append((best, sign)); prev = cur
    return out


def look(src):
    files = sorted(glob.glob(os.path.join(src, "f*.jpg"))); n = len(files); k = max(n // 24, 8); parts = [files[max(i - 1, 0):i + k] for i in range(0, n, k)]
    with ProcessPoolExecutor(min(os.cpu_count() or 4, 12)) as ex: got = [x for p in ex.map(chunk, parts) for x in p]
    r = np.stack([g[0] for g in got]); s = np.stack([g[1] for g in got]); side = np.zeros_like(r); side[1:-1] = np.maximum(r[:-2], r[2:]); step = (r >= STEP) & (r >= 2.0 * side); step[[0, -1]] = False
    step[:, :, [0, 1, -2, -1]] = False; up, down = step & (s > 0.4 * r), step & (s < -0.4 * r); flash = np.zeros_like(step)
    for t, y, x in np.argwhere(up):
        if down[t + 1:t + 1 + LONG, max(y - 1, 0):y + 2, max(x - 2, 0):x + 3].any(): flash[t, y, x] = True
    nodes = os.path.join(src, "nodes.txt"); nodes = [int(q) for q in open(nodes)] if os.path.exists(nodes) else [0] * n
    return files, r, s, {"step": step, "flash": flash}, nodes


def against(f, g):
    d = grey(f) - grey(g); H, W = d.shape; return np.abs(d).reshape(H // 8, 8, W // 8, 8).mean((1, 3)).astype(np.float32), d.reshape(H // 8, 8, W // 8, 8).mean((1, 3)).astype(np.float32)


def look_truth(src, truth):
    files = sorted(glob.glob(os.path.join(src, "f*.jpg"))); other = [os.path.join(truth, os.path.basename(f)) for f in files]
    with ProcessPoolExecutor(min(os.cpu_count() or 4, 12)) as ex: got = list(ex.map(against, files, other, chunksize=16))
    s = np.stack([g[1] for g in got]); r = np.stack([g[0] for g in got]); wide = r.copy()
    for ax in (1, 2):
        for _ in range(2): p = np.pad(wide, [(1, 1) if i == ax else (0, 0) for i in range(3)], mode="edge"); wide = np.maximum(np.maximum(np.take(p, range(0, r.shape[ax]), ax), np.take(p, range(2, r.shape[ax] + 2), ax)), wide)
    blink = np.zeros(r.shape, bool); q = 0.4 * r
    blink[1:-1] |= (r[1:-1] >= STEP) & (wide[:-2] <= q[1:-1]) & (wide[2:] <= q[1:-1]); blink[1:-2] |= (r[1:-2] >= STEP) & (wide[:-3] <= q[1:-2]) & (wide[3:] <= q[1:-2])
    d = np.diff(s, axis=0); a = np.abs(d); side = np.zeros_like(a); side[1:-1] = np.maximum(a[:-2], a[2:]); step = (a >= STEP) & (a >= 1.6 * side); k = 7
    pad = np.concatenate([s[:1]] * k + [s] + [s[-1:]] * k); ero = np.stack([pad[i:i + k].min(0) for i in range(len(pad) - k + 1)]); peak = s - np.stack([ero[max(i - k + 1, 0):i + 1].max(0) for i in range(len(ero))])[k:k + len(s)]
    nodes = os.path.join(src, "nodes.txt"); nodes = [int(q) for q in open(nodes)] if os.path.exists(nodes) else [0] * len(files)
    print("  mean difference to the truth %.2f levels, fields off by 12 or more: %.2f %%" % (np.mean([g[0].mean() for g in got]), 100 * np.mean([np.mean(g[0] >= 12) for g in got]))); return files, a, d, {"blink": blink[1:], "step": step, "flash": (peak >= STEP)[1:]}, nodes


def events(hit, r, s):
    """Neighbouring fields of one frame as one event: (sum of what changed, frame, row0, row1, col0, col1, fields, brighter by)."""
    out = []
    for t in np.flatnonzero(hit.any((1, 2))):
        left = set(map(tuple, np.argwhere(hit[t])))
        while left:
            q = [left.pop()]; got = list(q)
            while q:
                a, b = q.pop()
                for d in ((a + i, b + j) for i in (-1, 0, 1) for j in (-1, 0, 1)):
                    if d in left: left.remove(d); q.append(d); got.append(d)
            g = np.array(got); out.append((float(sum(r[t][a, b] for a, b in got)), int(t), g[:, 0].min(), g[:, 0].max(), g[:, 1].min(), g[:, 1].max(), len(got), float(np.mean([s[t][a, b] for a, b in got]))))
    return sorted(out, reverse=True, key=(lambda e: e[7] * min(e[6], 6)) if opt.get("sort") == "bright" else None)


def report(src):
    files, r, s, hits, nodes = look_truth(src, opt["truth"]) if opt.get("truth") else look(src); name = os.path.basename(src.rstrip("/\\")); res = {}; m = max(nodes[-1] - nodes[0], 1) * 6
    for kind, hit in hits.items():
        ev = res[kind] = events(hit, r, s); w = hit.shape[2]; th = [int(hit[:, :, a:b].sum()) for a, b in ((0, w // 3), (w // 3, 2 * w // 3), (2 * w // 3, w))]
        print(f"{name}: {kind:5} {int(hit.sum()):6} fields in {len(ev):5} events, {sum(e[6] >= 4 for e in ev):4} of them of 4 fields or more; left/middle/right {th[0]}/{th[1]}/{th[2]}; {len(files)} frames, {m} m: {1000 * hit.sum() / m:.0f} fields per km")
    return files, res, nodes


def main():
    src = [a for a in sys.argv[1:] if not a.startswith("--")][0]; files, res, nodes = report(src)
    if opt.get("ref"): report(opt["ref"])
    top = int(opt.get("top") or 12); rows = []
    for kind in ("blink", "flash", "step"):
        if kind not in res: continue
        if opt.get("kind") and opt["kind"] != kind: continue
        for e in res[kind][:top]: print(f"  {kind:5} frame {e[1] + 1:5} node {nodes[e[1] + 1]:5}  x {e[4] * 32:5}-{e[5] * 32 + 32:<5} y {e[2] * 32:4}-{e[3] * 32 + 32:<4} fields {e[6]:4}  sum {e[0]:5.0f}  {e[7]:+.0f}"); rows.append((kind, e))
    if opt.get("sheet") and rows:
        S = Image.new("RGB", (3 * 420, len(rows) * 242))
        for i, (kind, e) in enumerate(rows):
            for j, d in enumerate((0, 1, 2)):
                im = Image.open(files[min(e[1] + d, len(files) - 1)]).convert("RGB"); k = im.height / 272.0; cx, cy = (e[4] + e[5] + 1) * 4 * k, (e[2] + e[3] + 1) * 4 * k; h = max((e[3] - e[2] + 1) * 8 * k * 1.4, (e[5] - e[4] + 1) * 8 * k * 1.4 / 1.76, im.height * 0.16); w = h * 1.76
                c = im.crop((int(cx - w / 2), int(cy - h / 2), int(cx + w / 2), int(cy + h / 2))).resize((416, 238)); ImageDraw.Draw(c).text((4, 4), f"{kind} f{e[1] + d} n{nodes[e[1]]} x{int(cx * 1080 / im.height)}", fill=(255, 0, 0)); S.paste(c, (j * 420, i * 242))
        S.save(opt["sheet"])


if __name__ == "__main__": main()
