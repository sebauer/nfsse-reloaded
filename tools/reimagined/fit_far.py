"""Finds the numbers of light, cover and colour (assets/reimagined/far/far_fit.json) with which every tree's far picture looks like the tree itself, by trying:
runs verify/reimagined_parity.gd again and again with other values (Gauss-Newton, all trees at once). After bake_far.py and a build:

  python tools/reimagined/fit_far.py --track=CL1 --rounds=3 --run="<command that starts Godot in a window, up to and without the --; default: $GODOT --path .>"

Per tree [sky light, sunlight, light from behind, density, cover, red, blue]; compared are brightness from each side of the sun, contrast and the area covered."""
import json
import os
import shlex
import subprocess
import sys

import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))); FILE = os.path.join(ROOT, "assets", "reimagined", "far", "far_fit.json"); TMP = os.path.join(ROOT, "gamedata", "fit_far")
opt = dict(a[2:].split("=", 1) for a in sys.argv[1:] if a.startswith("--") and "=" in a); LOW, HIGH, START = np.array([0.3, 0.3, 0.0, 0.1, 0.25]), np.array([1.15, 1.8, 0.8, 3.0, 1.6]), [0.9, 0.95, 0.10, 0.6, 1.0]; STEP = np.array([0.12, 0.12, 0.08, 0.25, 0.15])


def measure(fit):
    os.makedirs(TMP, exist_ok=True); a, b = os.path.join(TMP, "fit.json"), os.path.join(TMP, "out.json"); json.dump({k: list(map(float, v)) + hue[k] for k, v in fit.items()}, open(a, "w"))
    if os.path.exists(b): os.remove(b)
    run = shlex.split(opt.get("run", '"%s" --path "%s"' % (os.environ.get("GODOT", "godot"), ROOT)), posix=True); subprocess.run(run + ["-s", "res://verify/reimagined_parity.gd", "--", "--track=" + opt.get("track", "CL1"), "--fit=" + a.replace("\\", "/"), "--json=" + b.replace("\\", "/")] + (["--only=" + opt["only"]] if "only" in opt else []), stdout=subprocess.DEVNULL, check=False); return json.load(open(b))


def off(r):
    """What a tree's far version is off by: brightness per direction, contrast, dark share, cover."""
    a, b = np.array(r["near"]), np.array(r["far"]); la, lb = a[:, :3].mean(1), b[:, :3].mean(1); n = len(la) // 2; e = np.log(lb / la); e = (e[:n] + e[n:]) / 2
    return np.concatenate([e, [0.35 * float(np.log(b[:, 6].mean() / a[:, 6].mean())), 0.5 * float(b[:, 4].mean() - a[:, 4].mean()), 0.6 * float(np.log(b[:, 3].mean() / a[:, 3].mean()))]])


def colour(r):
    """The far version's red and blue (against its mean) are brought to the tree's own."""
    for k, q in r.items(): a, b = np.array(q["near"])[:, :3], np.array(q["far"])[:, :3]; f = ((a / a.mean(1, keepdims=True)) / (b / b.mean(1, keepdims=True))).mean(0); hue[k] = [round(float(np.clip(h * (f[i] / f[1]) ** 2.0, 0.6, 1.6)), 3) for h, i in zip(hue[k], (0, 2))]          # (^ 2: from sRGB to about linear)


class Hue(dict):
    def __missing__(self, k): self[k] = [1.0, 1.0]; return self[k]


old = json.load(open(FILE)) if os.path.exists(FILE) else {}; hue = Hue({k: v[5:7] for k, v in old.items() if len(v) > 6}); fit = {k: v[:5] for k, v in old.items()}; r = measure(fit); fit = {k: np.array(fit.get(k, START), float) for k in r}; colour(r); r = measure(fit); best = {k: (np.sum(off(r[k]) ** 2), fit[k]) for k in fit}
for turn in range(int(opt.get("rounds", 3))):
    base = {k: off(r[k]) for k in fit}; J = {k: np.zeros((len(base[k]), 5)) for k in fit}
    for i in range(5):
        d = {k: (STEP[i] if fit[k][i] + STEP[i] < HIGH[i] else -STEP[i]) for k in fit}; q = measure({k: fit[k] + d[k] * np.eye(5)[i] for k in fit})
        for k in fit: J[k][:, i] = (off(q[k]) - base[k]) / d[k]
    for k in fit: g = J[k]; fit[k] = np.clip(fit[k] - np.linalg.solve(g.T @ g + np.diag([0.01, 0.01, 0.01, 0.002, 0.01]), g.T @ base[k]), LOW, HIGH)
    r = measure(fit)
    for k in fit:
        e = np.sum(off(r[k]) ** 2)
        if e < best[k][0]: best[k] = (e, fit[k].copy())
        else: fit[k] = (best[k][1] + fit[k]) / 2
    colour(r); print("round", turn + 1, " ".join("%s %.2f" % (k, np.abs(off(r[k])[:4]).max()) for k in fit), flush=True)
old = json.load(open(FILE)) if os.path.exists(FILE) else {}; old.update({k: [round(float(x), 3) for x in best[k][1]] + hue[k] for k in best})
with open(FILE, "w", encoding="utf-8", newline="\n") as f: f.write("{\n" + ",\n".join(f' "{k}": {json.dumps(v)}' for k, v in old.items()) + "\n}\n")
