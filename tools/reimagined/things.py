"""Photoscanned stones and technical things (pack_things.py, assets/reimagined/things) as meshes for the generator."""
import math
import os

import numpy as np

from meshlib import Mesh

ASSETS = os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "assets", "reimagined")
_npz = None


def data():
    global _npz
    if _npz is None:
        with np.load(os.path.join(ASSETS, "things", "things.npz"), allow_pickle=False) as q: _npz = {k: q[k] for k in q.files}
    return _npz


def add(m, name, at=(0, 0, 0), basis=None, scale=1.0, tint=(1, 1, 1), foot=0.0):
    """The thing into `m`; `foot`: occlusion where it touches what it stands on (over a quarter of its height)."""
    q = data(); v, n = q[name + "_v"].astype(float), q[name + "_n"].astype(float); h = max(float(v[:, 1].max()), 1e-3); o = foot * np.clip(1 - v[:, 1] / (0.30 * h), 0, 1); R = np.eye(3) if basis is None else np.asarray(basis, float)
    m.add((v * scale) @ R.T + np.asarray(at, float), q[name + "_f"].astype(int), np.concatenate([np.tile(np.asarray(tint, float), (len(v), 1)), o[:, None]], 1), True, uv=q[name + "_u"].astype(float), mat="rb_thing_" + str(q[name + "_set"]), nrm=n @ R.T); return m


def one(name, scale=1.0, tint=(1, 1, 1), sink=0.0): return add(Mesh(), name, (0, -sink, 0), None, scale, tint, 0.8)


def cobbles(seed, n=9, r=0.9):
    """Loose stones on bare ground."""
    rng = np.random.default_rng(seed); m = Mesh()
    for i in range(n):
        a, b = rng.uniform(0, 6.28, 2); d = r * math.sqrt(rng.uniform()); k = rng.uniform(0.35, 1.0) * (1.6 if i == 0 else 1.0); c, s = math.cos(b), math.sin(b)
        add(m, f"cobble_{int(rng.integers(4))}", (d * math.sin(a), -0.03 * k, d * math.cos(a)), [[c, 0, s], [0, 1, 0], [-s, 0, c]], k, np.array([1.05, 0.98, 0.90]) * rng.uniform(0.75, 1.1), 0.9)
    return m
