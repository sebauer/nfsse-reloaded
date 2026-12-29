"""Packs downloaded material sets (Poly Haven, ambientCG; all CC0, ASSETS.md) for the Reimagined look:

  python -I tools/reimagined/pack_textures.py <folder with one folder per download> [names of sets: only these]

Writes assets/reimagined/<name>/<name>_{diff,nor,arm}.jpg (arm = occlusion, roughness, metal) and assets/reimagined/sets.json:
the mean colour (linear) of each set, by which the shaders divide when a surface gets its colour from the design table."""
import glob
import json
import os
import sys

import numpy as np
from PIL import Image

OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "assets", "reimagined")
# name: (download, size of the maps)
SETS = {"asphalt": ("Asphalt015", 1024), "slabs": ("PavingStones136", 1024), "paving": ("rectangular_paving", 1024),
        "granite": ("granite_tile_03", 1024), "stucco": ("white_stucco", 1024), "sand": ("Ground080", 1024),
        "sand_wet": ("damp_beach_sand", 1024), "lawn": ("Grass004", 1024), "mulch": ("yellow_flower_mulch", 1024), "roof_tiles": ("clay_roof_tiles_02", 1024),
        "gravel": ("gravel_ground_01", 1024), "redbark": ("metasequoia_bark", 1024), "palmbark": ("palm_bark", 1024), "grime": ("dirty_concrete", 1024), "fabric": ("Fabric030", 512), "manhole": ("ManholeCover009", 512), "grate": ("Grate001", 512)}
# sets of assets/remastered the look uses as they are: their mean colours
REMASTERED = {k: f"{k}/{k}_diff_1k.jpg" for k in ("concrete_wall_008", "weathered_brown_planks", "steel", "marble_cliff_03", "ground037", "dry_ground_rocks")} | {"palm_tree_bark": "props/palm/textures/palm_tree_bark_diff_1k.jpg"}


def find(d, *keys):
    for k in keys:
        for f in sorted(glob.glob(os.path.join(d, "*")) + glob.glob(os.path.join(d, "textures", "*"))):
            if k in os.path.basename(f): return Image.open(f)
    return None


def grey(im, size, value):
    return np.full((size, size), value, np.uint8) if im is None else np.asarray(im.convert("L").resize((size, size), Image.LANCZOS))


def mean(im):
    a = np.asarray(im.convert("RGB"), float) / 255.0
    return [round(float(x), 4) for x in np.where(a <= 0.04045, a / 12.92, ((a + 0.055) / 1.055) ** 2.4).reshape(-1, 3).mean(0)]


def main(src, only=()):
    old = os.path.join(OUT, "sets.json"); means = json.load(open(old, encoding="utf-8")) if os.path.exists(old) else {}          # (straw_mat is pack_sprigs.py's)
    for name, (folder, size) in SETS.items():
        if only and name not in only: continue
        d = os.path.join(src, folder); o = os.path.join(OUT, name); os.makedirs(o, exist_ok=True)
        diff = find(d, "_Color", "_Diffuse", "_diff_").convert("RGB").resize((size, size), Image.LANCZOS)
        nor = find(d, "NormalGL", "_nor_gl").convert("RGB").resize((size, size), Image.LANCZOS)
        arm = find(d, "_arm")
        if arm is None:
            arm = Image.fromarray(np.stack([grey(find(d, "AmbientOcclusion"), size, 255), grey(find(d, "Roughness", "_rough_"), size, 200), grey(find(d, "Metalness"), size, 0)], -1))
        opacity = find(d, "_Opacity")
        if opacity is None: diff.save(os.path.join(o, name + "_diff.jpg"), quality=88)
        else:                                                                       # a decal: its outline goes along as alpha
            diff.putalpha(opacity.convert("L").resize((size, size), Image.LANCZOS)); diff.save(os.path.join(o, name + "_diff.webp"), quality=90)
        nor.save(os.path.join(o, name + "_nor.jpg"), quality=88)
        arm.convert("RGB").resize((size, size), Image.LANCZOS).save(os.path.join(o, name + "_arm.jpg"), quality=85)
        means[name] = mean(diff)
        print(name, means[name], sum(os.path.getsize(f) for f in glob.glob(os.path.join(o, "*.jpg")) + glob.glob(os.path.join(o, "*.webp"))) // 1024, "KB")
    means["bark"] = mean(Image.open(os.path.join(OUT, "bark", "bark_diff.jpg")))                  # (made by pack_trees.py)
    for k, f in REMASTERED.items(): means[k] = mean(Image.open(os.path.join(os.path.dirname(OUT), "remastered", f)))
    with open(os.path.join(OUT, "sets.json"), "w", encoding="utf-8", newline="\n") as f:
        json.dump(means, f, indent=1); f.write("\n")


main(sys.argv[1], sys.argv[2:])
