"""Reads the photoscanned models of Poly Haven (glTF downloads) with numpy alone: their parts, and the leaves and twigs they are
made of. Used by bake_sprigs.py and pack_things.py."""
import json
import os

import numpy as np

KIND = {5121: np.uint8, 5123: np.uint16, 5125: np.uint32, 5126: np.float32}
WIDE = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}


def load(folder):
    """[(object, material, picture files by kind, vertices, normals, uv, triangles)] of the one .gltf in `folder`."""
    path = next(os.path.join(folder, f) for f in sorted(os.listdir(folder)) if f.endswith(".gltf")); g = json.load(open(path, encoding="utf-8"))
    raw = [np.fromfile(os.path.join(folder, os.path.basename(b["uri"])), np.uint8) for b in g["buffers"]]

    def get(i):
        a = g["accessors"][i]; v = g["bufferViews"][a["bufferView"]]; t, n = KIND[a["componentType"]], WIDE[a["type"]]; o = v.get("byteOffset", 0) + a.get("byteOffset", 0); size = np.dtype(t).itemsize * n; step = v.get("byteStride", 0) or size
        b = raw[v["buffer"]]
        if step != size: b = np.lib.stride_tricks.as_strided(b[o:], (a["count"], size), (step, 1)).copy().ravel(); o = 0
        return b[o:o + a["count"] * size].view(t).reshape(-1, n)
    out = []
    for nd in g["nodes"]:
        if "mesh" not in nd: continue
        x, y, z, w = nd.get("rotation", [0, 0, 0, 1]); R = np.array([[1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)], [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)], [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)]])
        for p in g["meshes"][nd["mesh"]]["primitives"]:
            m = g["materials"][p["material"]]; q = m.get("pbrMetallicRoughness", {}); pic = lambda d: os.path.join(folder, "textures", os.path.basename(g["images"][g["textures"][d["index"]]["source"]]["uri"])) if d else None
            v = get(p["attributes"]["POSITION"]).astype(float) * np.array(nd.get("scale", [1, 1, 1])) @ R.T + np.array(nd.get("translation", [0, 0, 0]))
            out.append((nd.get("name", ""), m["name"], {"diff": pic(q.get("baseColorTexture")), "arm": pic(q.get("metallicRoughnessTexture")), "nor": pic(m.get("normalTexture"))}, v, get(p["attributes"]["NORMAL"]).astype(float) @ R.T, get(p["attributes"]["TEXCOORD_0"]).astype(float), get(p["indices"]).reshape(-1, 3).astype(np.int64)))
    return out


def islands(v, f):
    """The connected part every triangle belongs to (joined where vertices share their place), and how many there are."""
    _, inv = np.unique(np.round(v * 20000).astype(np.int64), axis=0, return_inverse=True); F = inv.ravel()[f]; lab = np.arange(F.max() + 1)
    while True:
        new = lab.copy(); np.minimum.at(new, F.ravel(), np.repeat(lab[F].min(1), 3)); new = new[new]
        if (new == lab).all(): break
        lab = new
    _, i = np.unique(lab[F[:, 0]], return_inverse=True)
    return i.ravel(), int(i.max()) + 1


def centres(v, f, i, n):
    c = v[f].mean(1); k = np.bincount(i, minlength=n).astype(float)
    return np.stack([np.bincount(i, c[:, a], n) / k for a in range(3)], 1)
