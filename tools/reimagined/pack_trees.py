"""Cuts the "Gravel Rally tree pack" (Deni S., CC BY 4.0, ASSETS.md) down for the Reimagined look:

  python -I tools/reimagined/pack_trees.py <gravel_rally_tree_pack.glb>

Writes assets/reimagined/trees/trees.npz (per tree: the leaf cards and the thicker limbs), trees_diff.webp (its twigs, smaller,
in one picture; the last field holds redwood sprays and a fern drawn here) and assets/reimagined/bark (its cedar bark). What
flora.py makes of it: fewer cards, other proportions, normals that follow the crown."""
import io
import json
import math
import os
import struct
import sys

import numpy as np
from PIL import Image, ImageDraw

OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "assets", "reimagined")
TREES = ["Oak", "Walnut", "Fruit tree", "Plane", "Locust", "Scrub", "Bush", "Thicket", "Broom", "Willow", "Pine"]
# picture of the pack -> its field in the atlas (x, y, w, h); a field is the whole picture squeezed, so the uvs stay
FIELDS = {"leaves round": (0, 0, 1024, 512), "leaves small": (1024, 0, 1024, 512), "leaves lobed": (0, 512, 1024, 512), "leaves narrow": (1024, 512, 1024, 512),
          "leaves juniper": (0, 1024, 1024, 512), "leaves palmate": (1024, 1024, 1024, 512), "needles": (0, 1536, 1024, 512)}
OWN = (1024, 1536, 1024, 512)
TYPES = {5126: np.float32, 5123: np.uint16, 5125: np.uint32, 5121: np.uint8}; WIDE = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}


def parts(n, f):
    """The connected pieces of a mesh: a number per vertex."""
    p = np.arange(n)
    while True:
        q = p.copy(); m = p[f].min(1)
        for k in range(3): np.minimum.at(q, f[:, k], m)
        q = q[q]
        if (q == p).all(): return p
        p = q


def own_field():
    """Two redwood sprays (flat needles in two ranks) and two sword fern leaves, grey like the pack's twigs."""
    S = 3; w, h = OWN[2] * S, OWN[3] * S; im = Image.new("RGBA", (w, h), (0, 0, 0, 0)); d = ImageDraw.Draw(im); rng = np.random.default_rng(12)

    def needle(p, a, L, wd, g):
        q = np.array([math.cos(a), math.sin(a)]); s = np.array([-q[1], q[0]]) * wd / 2; p = np.asarray(p, float)
        d.polygon([tuple(p - s * 0.6), tuple(p + q * L * 0.4 - s), tuple(p + q * L), tuple(p + q * L * 0.4 + s), tuple(p + s * 0.6)], fill=(g, g, int(g * 0.97), 255))
    for k in range(2):
        x0, y0, L = 12 * S, (128 + 256 * k) * S, 480 * S
        for t in np.linspace(0.04, 1.0, 13):                                          # side twigs, shorter towards the tip
            for sg in (-1, 1):
                if rng.uniform() < 0.08: continue
                base = np.array([x0 + L * t, y0 + 6 * S * math.sin(t * 3 + k)]); a = sg * rng.uniform(0.75, 1.05); l = 118 * S * (1 - 0.72 * t) * rng.uniform(0.75, 1.1); e = np.array([math.cos(a), math.sin(a)])
                for u in np.linspace(0.05, 1, 15):
                    for s2 in (-1, 1): needle(base + e * l * u, a + s2 * 0.95, 15 * S * (1 - 0.4 * u), 4.6 * S, int(rng.uniform(165, 250)))
                d.line([tuple(base), tuple(base + e * l)], fill=(150, 120, 95, 255), width=2 * S)
        d.line([(x0, y0), (x0 + L, y0 + 6 * S * math.sin(3 + k))], fill=(140, 105, 80, 255), width=4 * S)
    for k in range(2):
        x0, y0, L = (512 + 12) * S, (128 + 256 * k) * S, 486 * S
        for t in np.linspace(0.05, 0.995, 44):
            for sg in (-1, 1): needle((x0 + L * t, y0), sg * (1.35 - 0.35 * t), 84 * S * math.sin(math.pi * (0.16 + 0.82 * t)) ** 0.8 * rng.uniform(0.9, 1.08), 11 * S, int(rng.uniform(170, 245)))
        d.line([(x0, y0), (x0 + L, y0)], fill=(170, 150, 110, 255), width=4 * S)
    return im.resize((OWN[2], OWN[3]), Image.LANCZOS)


def straw():
    """A tuft of dry grass, its foot on the left edge: 512 x 256, over the last of the needle twigs."""
    S = 3; w, h = 512 * S, 256 * S; im = Image.new("RGBA", (w, h), (0, 0, 0, 0)); d = ImageDraw.Draw(im); rng = np.random.default_rng(5)
    for i in range(110):
        y0 = h * (0.5 + 0.17 * rng.normal(0, 1)); L = w * rng.uniform(0.30, 0.97) * max(1 - 1.5 * abs(y0 / h - 0.5) ** 1.3, 0.3); k = rng.normal(0, 0.14) + 0.85 * (y0 / h - 0.5); g = int(rng.uniform(150, 250)); p = []
        for t in np.linspace(0, 1, 9): p.append((L * t, y0 + h * (k * t + 0.35 * k * t * t)))
        for a, b, t in zip(p, p[1:], np.linspace(1, 0.15, 8)): d.line([a, b], fill=(g, g, int(g * 0.94), 255), width=max(int(5.2 * S * t ** 0.6), 2))
        if rng.uniform() < 0.45:                                                       # an ear
            for q in range(9): e = np.array(p[-1]) - np.array([q * 3.4 * S, (p[-1][1] - p[-2][1]) * q * 0.06]); d.ellipse([e[0] - 4 * S, e[1] - 2.6 * S, e[0] + 4 * S, e[1] + 2.6 * S], fill=(g, int(g * 0.97), int(g * 0.88), 255))
    return im.resize((512, 256), Image.LANCZOS)


def main(path):
    b = open(path, "rb").read(); n = struct.unpack("<I", b[12:16])[0]; j = json.loads(b[20:20 + n]); B = b[28 + n:]

    def acc(i):
        a = j["accessors"][i]; v = j["bufferViews"][a["bufferView"]]
        return np.frombuffer(B, TYPES[a["componentType"]], a["count"] * WIDE[a["type"]], v.get("byteOffset", 0) + a.get("byteOffset", 0)).reshape(a["count"], -1)

    def image(tex):
        v = j["bufferViews"][j["images"][j["textures"][tex]["source"]]["bufferView"]]; return Image.open(io.BytesIO(B[v.get("byteOffset", 0):v.get("byteOffset", 0) + v["byteLength"]]))
    # the atlas
    atlas = np.zeros((2048, 2048, 4), float)
    for m in j["materials"]:
        if m["name"] not in FIELDS: continue
        x, y, w, h = FIELDS[m["name"]]; a = np.asarray(image(m["pbrMetallicRoughness"]["baseColorTexture"]["index"]).convert("RGBA"), float) / 255
        p = np.concatenate([a[..., :3] * a[..., 3:], a[..., 3:]], 2)                                        # shrink premultiplied
        p = np.stack([np.asarray(Image.fromarray(p[..., k].astype(np.float32)).resize((w, h), Image.BOX)) for k in range(4)], 2)
        atlas[y:y + h, x:x + w] = p
    x, y, w, h = OWN; a = np.asarray(own_field(), float) / 255; atlas[y:y + h, x:x + w] = np.concatenate([a[..., :3] * a[..., 3:], a[..., 3:]], 2)
    a = np.asarray(straw(), float) / 255; atlas[1792:2048, 512:1024] = np.concatenate([a[..., :3] * a[..., 3:], a[..., 3:]], 2)
    for x, y, w, h in [q for k, q in FIELDS.items() if k != "needles"] + [(0, 1536, 1024, 256), (0, 1792, 512, 256), (512, 1792, 512, 256), OWN]:                                                        # nothing dark round the leaves: the field's mean under clear texels
        q = atlas[y:y + h, x:x + w]; mean = q[..., :3].sum((0, 1)) / q[..., 3].sum(); k = q[..., 3:]; q[..., :3] = np.where(k > 0.02, q[..., :3] / np.maximum(k, 0.02), mean) * np.clip(k * 3, 0, 1) + mean * (1 - np.clip(k * 3, 0, 1))
    os.makedirs(os.path.join(OUT, "trees"), exist_ok=True); os.makedirs(os.path.join(OUT, "bark"), exist_ok=True)
    Image.fromarray((np.clip(atlas, 0, 1) * 255 + 0.5).astype(np.uint8), "RGBA").save(os.path.join(OUT, "trees", "trees_diff.webp"), quality=82, alpha_quality=90, method=6, exact=True)
    # the bark: a tile twice as wide as the pack's
    mat = next(m for m in j["materials"] if m["name"] == "bark cedar")
    for k, t in (("diff", mat["pbrMetallicRoughness"]["baseColorTexture"]["index"]), ("nor", mat["normalTexture"]["index"])): image(t).convert("RGB").resize((512, 1024), Image.LANCZOS).save(os.path.join(OUT, "bark", f"bark_{k}.jpg"), quality=88)
    d = np.asarray(image(mat["pbrMetallicRoughness"]["baseColorTexture"]["index"]).convert("L").resize((512, 1024)), float) / 255
    Image.fromarray((np.stack([np.clip(0.45 + 0.75 * d, 0, 1), 0.98 - 0.12 * d, 0 * d], 2) * 255).astype(np.uint8)).save(os.path.join(OUT, "bark", "bark_arm.jpg"), quality=85)
    # the trees
    out = {}
    for o in j["nodes"]:
        name = o.get("name", ""); key = name.replace(" (summer)", "")
        if "mesh" not in o or not name.endswith("(summer)") or key not in TREES: continue
        for p in j["meshes"][o["mesh"]]["primitives"]:
            mat = j["materials"][p["material"]]["name"]; v = acc(p["attributes"]["POSITION"]).astype(float); f = acc(p["indices"]).reshape(-1, 3).astype(int); c = acc(p["attributes"]["COLOR_0"])[:, :3].astype(float); k = key.lower().replace(" ", "_")
            if mat.startswith("bark"):
                g = parts(len(v), f); size = {q: np.ptp(v[g == q], axis=0).max() for q in np.unique(g)}; order = sorted(size, key=lambda q: -size[q]); keep = []; tri = 0
                for q in order:                                                               # the thick limbs first, twigs only while they are cheap
                    t = int((g[f[:, 0]] == q).sum())
                    if tri + t > 620 and keep: continue
                    keep.append(q); tri += t
                on = np.isin(g[f[:, 0]], keep); u = np.unique(f[on]); idx = np.zeros(len(v), int); idx[u] = np.arange(len(u))
                out[k + "_wood_v"] = v[u].astype(np.float32); out[k + "_wood_f"] = idx[f[on]].astype(np.uint16); print(name, mat, len(f), "->", tri, "pieces", len(order), "->", len(keep))
            else:
                uv = acc(p["attributes"]["TEXCOORD_0"]).astype(float); q = f.reshape(-1, 6); quad = np.array([sorted(set(r)) for r in q.tolist()])    # two triangles = one card of four corners
                x, y, w, h = FIELDS[mat]
                if mat == "needles": uv = uv * (1, 0.5) if uv[:, 1].max() <= 1.001 else uv                # (only its upper two twigs stay)
                at = (np.stack([x + uv[:, 0] * w, y + uv[:, 1] * h], 1) / 2048)
                ring = []                                                                        # corners in the order round the card
                for r, t in zip(quad, q): a, b2, c2 = t[:3]; e = next(i for i in t[3:] if i not in t[:3]); s = [i for i in t[:3] if i in t[3:]]; ring.append([next(i for i in t[:3] if i not in s), s[0], e, s[1]])
                ring = np.array(ring); lum = c[ring].mean(1); lum = lum / lum.mean(0)
                out[k + "_card_v"] = v[ring].astype(np.float32); out[k + "_card_uv"] = at[ring].astype(np.float32); out[k + "_card_c"] = np.clip(lum * 100, 0, 255).astype(np.uint8); print(name, mat, len(ring), "cards", np.round(c.mean(0), 3))
    np.savez_compressed(os.path.join(OUT, "trees", "trees.npz"), **out)
    print({f: os.path.getsize(os.path.join(OUT, "trees", f)) for f in os.listdir(os.path.join(OUT, "trees"))})


main(sys.argv[1])
