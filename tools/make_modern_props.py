#!/usr/bin/env python3
"""Makes the 3D roadside plants of the modern look (assets/modern/props/, docs/GRAPHICS.md "Modern look", ASSETS.md
"Third-party CC0 assets"). No game data involved. Python 3.9+ with numpy.

    python3 tools/make_modern_props.py reduce <model>.gltf <preset> <out folder>
    python3 tools/make_modern_props.py palm <out folder>
    python3 tools/make_modern_props.py fence <ambientCG Fence003 folder> <out folder>

reduce: a Poly Haven plant (its glTF download: <model>.gltf + .bin + textures/) is far too heavy for 100 ... 200
copies along a road (island_tree_02: 1.07 million triangles, 40 MB). A plant is thousands of small separate pieces
(leaf clusters, twigs); the preset (PRESETS) keeps a fraction of the pieces of each material, chosen at random or the
biggest ones, and scales the kept ones up about their own centres so the crown stays closed. The trunk is kept as it
is. Writes one mesh with one surface per material (<name>.gltf + .bin + the textures it names), alpha blending turned
into alpha test (depth and shadows work). The leaves' cut-out: Poly Haven's glTF leaves out the alpha map
(<...>_alpha_1k.png, a separate download: put it into the model's textures/ folder); it is merged into the colour
map here. Without it every leaf card is an opaque rectangle, black around the leaf.

palm: Poly Haven and the other CC0 libraries have no palm, so this one is generated: a slightly bent trunk (to be
textured with Poly Haven's palm_tree_bark) and a crown of feather fronds built from real leaflets (no leaf texture:
vertex colours), about 6000 triangles, 16 m tall. Own work (LICENSE-assets).
"""
import json
import math
import os
import sys

import numpy as np

CT = {5123: '<u2', 5125: '<u4', 5126: '<f4'}
# preset: model node (None = the first), then per material name suffix: (fraction kept, scale of the kept pieces,
# 'random' | 'big', pieces of at least this many triangles are always kept)
PRESETS = {
    # (a fifth value: the kept triangles are also merged on a grid of this many metres, for trunks and thick branches)
    # 'crown': (from height m, vertical factor, horizontal factor): everything above that height is pressed flat
    # towards the top and pulled in: the jacaranda's tall round crown becomes the flat, closed umbrella of the game's
    # tree; with more and bigger leaf clusters kept than the open original has
    'jacaranda_tree': {'node': None, 'crown': (7.0, 0.5, 0.82), 'parts': {
        'jacaranda_tree_trunk': (1.0, 1.0, 'big', 0, 0.10),
        'jacaranda_tree_leaves': (0.055, 5.2, 'random', 10 ** 9),
        'jacaranda_tree_branches': (0.012, 1.0, 'big', 10 ** 9, 0.05)}},
    'searsia_burchellii': {'node': 'searsia_burchellii_medium_LOD0', 'parts': {
        'searsia_burchellii': (0.01, 1.0, 'big', 60),
        'searsia_burchellii_leaves': (0.6, 2.3, 'random', 10 ** 9),
        'searsia_burchellii_twigs': (0.45, 1.3, 'random', 10 ** 9)}},
    # the same asset's small plant, cut down hard: the bush scattered over the slopes by the hundred
    'searsia_small': {'node': 'searsia_burchellii_small_LOD0', 'parts': {
        'searsia_burchellii': (0.02, 1.0, 'big', 80),
        'searsia_burchellii_leaves': (0.3, 2.6, 'random', 10 ** 9),
        'searsia_burchellii_twigs': (0.35, 1.5, 'random', 10 ** 9)}},
    # three rocks of Poly Haven's rock_moss_set_01 (10 000 triangles each: merged on a 9 cm grid for a rock that
    # lies on a slope by the hundred)
    'rock_a': {'node': 'rock_moss_set_01_rock01', 'parts': {'rock_moss_set_01': (1.0, 1.0, 'big', 0, 0.09)}},
    'rock_b': {'node': 'rock_moss_set_01_rock03', 'parts': {'rock_moss_set_01': (1.0, 1.0, 'big', 0, 0.09)}},
    'rock_c': {'node': 'rock_moss_set_01_rock04', 'parts': {'rock_moss_set_01': (1.0, 1.0, 'big', 0, 0.09)}},
    # The middle level of detail of the two heavy plants (modern/sets.json "lod"), made from the reduced model itself
    # (reduce assets/modern/props/<...>/<model>.gltf <model>_lod1 <a scratch folder>, then <model>_lod1.gltf + .bin
    # beside the model: the textures are the model's): a quarter of the leaf clusters at twice the size (the same leaf
    # area), the thickest branches, the trunk on a coarse grid. Drawn from some 30 m on, where the model's leaf
    # triangles are smaller than a pixel.
    'jacaranda_tree_lod1': {'node': None, 'parts': {
        'jacaranda_tree_trunk': (1.0, 1.0, 'big', 0, 0.3),
        'jacaranda_tree_leaves': (0.22, 2.05, 'random', 10 ** 9),
        'jacaranda_tree_branches': (0.3, 1.0, 'big', 10 ** 9, 0.12)}},
    'searsia_burchellii_lod1': {'node': None, 'parts': {
        'searsia_burchellii': (0.5, 1.0, 'big', 60, 0.08),
        'searsia_burchellii_leaves': (0.25, 1.95, 'random', 10 ** 9),
        'searsia_burchellii_twigs': (0.2, 1.9, 'random', 10 ** 9)}},
    # The forest's trees (modern_forest.gd): six plants of Poly Haven, each cut down in two steps to some 6 000 ...
    # 23 000 triangles (the three with broad leaves keep more, smaller leaves: few big ones read as a pot plant) (they stand by the hundred, 35 m and more from the road, and are never drawn finer):
    #   reduce <Poly Haven's download>.gltf <name>_src <scratch>, then reduce <scratch>/<name>_src.gltf <name> <scratch 2>
    # and <name>.gltf + .bin + the colour maps into assets/modern/props/<folder>/. 'albedo_only': the forest's shader
    # reads the colour maps alone. 'max_piece': no kept piece grows beyond this many metres.
    #   jacaranda_forest: the jacaranda as it grows, its crown tall and round (not pressed flat as the roadside
    #     tree's), pulled in to 0.6 of its width, 0.6 of the leaf area;
    #   oak_forest: island_tree_01, a round dense crown on a thick trunk;  lean_forest: tree_small_02, a leaning
    #     trunk with a one-sided crown;  island_forest: island_tree_02, low, a pale trunk (also the undergrowth);
    #   fir_a_forest, fir_b_forest: the first two of the three firs of fir_tree_01 (19 and 14 m).
    'jacaranda_forest_src': {'node': None, 'crown': (3.0, 1.0, 0.6), 'parts': {
        'jacaranda_tree_trunk': (1.0, 1.0, 'big', 0, 0.25),
        'jacaranda_tree_leaves': (0.008, 8.5, 'random', 10 ** 9),
        'jacaranda_tree_branches': (0.002, 1.0, 'big', 10 ** 9, 0.08)}},
    'jacaranda_forest': {'node': None, 'albedo_only': True, 'parts': {
        'jacaranda_tree_trunk': (1.0, 1.0, 'big', 0, 0.5),
        'jacaranda_tree_leaves': (0.22, 2.05, 'random', 10 ** 9),
        'jacaranda_tree_branches': (0.3, 1.0, 'big', 10 ** 9, 0.2)}},
    'oak_forest_src': {'node': None, 'parts': {
        'island_tree_01': (1.0, 1.0, 'big', 0, 0.07),
        'island_tree_01_leaves': (0.02, 6.5, 'random', 10 ** 9),
        'island_tree_01_branches': (0.004, 1.0, 'big', 10 ** 9, 0.03)}},
    'oak_forest': {'node': None, 'albedo_only': True, 'parts': {
        'island_tree_01': (1.0, 1.0, 'big', 0, 0.14),
        'island_tree_01_leaves': (1.0, 1.0, 'random', 10 ** 9),
        'island_tree_01_branches': (0.3, 1.0, 'big', 10 ** 9, 0.08)}},
    'lean_forest_src': {'node': None, 'parts': {
        'tree_small_02_trunk': (1.0, 1.0, 'big', 0, 0.06),
        'tree_small_02_leaves': (0.011, 8.0, 'random', 10 ** 9),
        'tree_small_02_branches': (0.02, 1.0, 'big', 10 ** 9, 0.03)}},
    'lean_forest': {'node': None, 'albedo_only': True, 'parts': {
        'tree_small_02_trunk': (1.0, 1.0, 'big', 0, 0.12),
        'tree_small_02_leaves': (1.0, 1.0, 'random', 10 ** 9),
        'tree_small_02_branches': (0.3, 1.0, 'big', 10 ** 9, 0.08)}},
    'island_forest_src': {'node': None, 'parts': {
        'island_tree_02': (1.0, 1.0, 'big', 0, 0.07),
        'island_tree_02_leaves': (0.03, 5.0, 'random', 10 ** 9),
        'island_tree_02_branches': (0.01, 1.0, 'big', 10 ** 9, 0.03)}},
    'island_forest': {'node': None, 'albedo_only': True, 'parts': {
        'island_tree_02': (1.0, 1.0, 'big', 0, 0.12),
        'island_tree_02_leaves': (1.0, 1.0, 'random', 10 ** 9),
        'island_tree_02_branches': (0.3, 1.0, 'big', 10 ** 9, 0.08)}},
    'fir_a_forest_src': {'node': 'fir_tree_01_a_LOD0', 'max_piece': 2.5, 'parts': {
        'fir_tree_01_bark': (0.1, 1.0, 'big', 10 ** 9, 0.10),
        'fir_tree_01_trunk_a': (1.0, 1.0, 'big', 0, 0.12),
        'fir_tree_01_twig': (0.012, 8.5, 'random', 10 ** 9),
        'fir_tree_01_dead_branches': (0.0, 1.0, 'big', 10 ** 9, 0.05)}},
    'fir_a_forest': {'node': None, 'albedo_only': True, 'max_piece': 4.5, 'parts': {
        'fir_tree_01_bark': (0.3, 1.0, 'big', 10 ** 9, 0.2),
        'fir_tree_01_trunk_a': (1.0, 1.0, 'big', 0, 0.3),
        'fir_tree_01_twig': (0.13, 2.8, 'random', 10 ** 9),
        'fir_tree_01_dead_branches': (1.0, 1.0, 'big', 0, 0.1)}},
    'fir_b_forest_src': {'node': 'fir_tree_01_b_LOD0', 'max_piece': 2.5, 'parts': {
        'fir_tree_01_bark': (0.1, 1.0, 'big', 10 ** 9, 0.10),
        'fir_tree_01_trunk_b': (1.0, 1.0, 'big', 0, 0.12),
        'fir_tree_01_twig': (0.022, 8.5, 'random', 10 ** 9),
        'fir_tree_01_dead_branches': (0.0, 1.0, 'big', 10 ** 9, 0.05)}},
    'fir_b_forest': {'node': None, 'albedo_only': True, 'max_piece': 4.5, 'parts': {
        'fir_tree_01_bark': (0.3, 1.0, 'big', 10 ** 9, 0.2),
        'fir_tree_01_trunk_b': (1.0, 1.0, 'big', 0, 0.3),
        'fir_tree_01_twig': (0.13, 2.8, 'random', 10 ** 9),
        'fir_tree_01_dead_branches': (1.0, 1.0, 'big', 0, 0.1)}},
    'island_tree_02': {'node': None, 'parts': {
        'island_tree_02': (1.0, 1.0, 'big', 0),
        'island_tree_02_leaves': (0.12, 2.7, 'random', 10 ** 9),
        'island_tree_02_branches': (0.025, 1.0, 'big', 10 ** 9)}},
    'searsia_lucida': {'node': 'searsia_lucida_a_LOD0', 'parts': {
        'searsia_lucida': (0.02, 1.0, 'big', 40),
        'searsia_lucida_leaves': (0.75, 1.9, 'random', 10 ** 9),
        'searsia_lucida_twigs': (1.0, 1.0, 'big', 0)}},
}


def cluster(P, N, UV, I, cell):
    """vertex clustering: the vertices of one grid cell become one (mean position, normal, uv); triangles that
    collapse are dropped. Coarse but enough for a trunk seen from the road."""
    q = np.floor(P / cell).astype(np.int64)
    _, inv = np.unique(q, axis=0, return_inverse=True)
    inv = inv.ravel()
    n = inv.max() + 1
    cnt = np.bincount(inv, minlength=n)[:, None]
    out = []
    for a in (P, N, UV):
        acc = np.zeros((n, a.shape[1]))
        np.add.at(acc, inv, a)
        out.append(acc / cnt)
    nn = np.linalg.norm(out[1], axis=1, keepdims=True)
    out[1] = out[1] / np.maximum(nn, 1e-6)
    t = inv[I.reshape(-1, 3)]
    t = t[(t[:, 0] != t[:, 1]) & (t[:, 1] != t[:, 2]) & (t[:, 0] != t[:, 2])]
    _, first_i = np.unique(np.sort(t, axis=1), axis=0, return_index=True)
    t = t[np.sort(first_i)]
    return out[0].astype(np.float32), out[1].astype(np.float32), out[2].astype(np.float32), t.astype(np.uint32).ravel()


def read_gltf(path):
    with open(path, encoding='utf-8') as f:
        g = json.load(f)
    with open(os.path.join(os.path.dirname(path), g['buffers'][0]['uri']), 'rb') as f:
        b = f.read()

    def acc(i):
        a = g['accessors'][i]
        bv = g['bufferViews'][a['bufferView']]
        n = {'VEC3': 3, 'VEC2': 2, 'SCALAR': 1}[a['type']]
        return np.frombuffer(b, CT[a['componentType']], a['count'] * n,
                             bv.get('byteOffset', 0) + a.get('byteOffset', 0)).reshape(-1, n)
    return g, acc


def pieces(idx, nv):
    """label per vertex: the smallest vertex index of its connected piece"""
    lab = np.arange(nv)
    t = idx.reshape(-1, 3)
    while True:
        m = lab[t].min(1)
        new = lab.copy()
        for k in range(3):
            np.minimum.at(new, t[:, k], m)
        new = new[new]
        if (new == lab).all():
            return lab
        lab = new


def thin(P, N, UV, I, keep, scale, mode, always, rng, max_piece=0.0):
    lab = pieces(I, len(P))
    tl = lab[I[::3]]                                   # piece of each triangle
    ids, inv, cnt = np.unique(tl, return_inverse=True, return_counts=True)
    if keep < 1.0:
        if mode == 'big':
            order = np.argsort(-cnt, kind='stable')
            sel = np.zeros(len(ids), bool)
            sel[order[:max(1, int(round(len(ids) * keep)))]] = True
        else:
            sel = rng.random(len(ids)) < keep
        sel |= cnt >= always
    else:
        sel = np.ones(len(ids), bool)
    tri = I.reshape(-1, 3)[sel[inv]]
    used = np.unique(tri)
    remap = np.full(len(P), -1, np.int64)
    remap[used] = np.arange(len(used))
    P2, N2, UV2 = P[used].astype(np.float64), N[used], UV[used]
    if scale != 1.0:                                   # each kept piece grows about its own centre
        l2 = lab[used]
        u, li = np.unique(l2, return_inverse=True)
        c = np.zeros((len(u), 3))
        np.add.at(c, li, P2)
        c /= np.bincount(li)[:, None]
        k = np.full(len(u), float(scale))
        if max_piece > 0.0:                            # ... but none beyond max_piece m (a whole branch among twigs)
            lo = np.full((len(u), 3), np.inf)
            hi = np.full((len(u), 3), -np.inf)
            np.minimum.at(lo, li, P2)
            np.maximum.at(hi, li, P2)
            k = np.clip(max_piece / np.maximum((hi - lo).max(1), 1e-6), 1.0, scale)
        P2 = c[li] + (P2 - c[li]) * k[li][:, None]
    return P2.astype(np.float32), N2.astype(np.float32), UV2.astype(np.float32), remap[tri].astype(np.uint32).ravel()


def write_gltf(out, name, prims, materials, textures=None, images=None, samplers=None, extensions=None):
    """prims: [(P, N, UV or None, COLOR or None, I, material index)] -> <out>/<name>.gltf + .bin (one mesh, one node)"""
    os.makedirs(out, exist_ok=True)
    blob = bytearray()
    views, accs, ps = [], [], []

    def add(a, kind, target):
        a = np.ascontiguousarray(a)
        while len(blob) % 4:
            blob.append(0)
        views.append({'buffer': 0, 'byteOffset': len(blob), 'byteLength': a.nbytes, 'target': target})
        blob.extend(a.tobytes())
        d = {'bufferView': len(views) - 1, 'componentType': 5125 if a.dtype == np.uint32 else 5126,
             'count': len(a), 'type': kind}
        if kind == 'VEC3' and target == 34962 and a.shape[1] == 3 and len(accs) >= 0:
            d['min'] = [float(x) for x in a.min(0)]
            d['max'] = [float(x) for x in a.max(0)]
        accs.append(d)
        return len(accs) - 1
    for P, N, UV, C, I, mat in prims:
        at = {'POSITION': add(P.astype(np.float32), 'VEC3', 34962), 'NORMAL': add(N.astype(np.float32), 'VEC3', 34962)}
        if UV is not None:
            at['TEXCOORD_0'] = add(UV.astype(np.float32), 'VEC2', 34962)
        if C is not None:
            at['COLOR_0'] = add(C.astype(np.float32), 'VEC3', 34962)
        ps.append({'attributes': at, 'indices': add(I.astype(np.uint32), 'SCALAR', 34963), 'material': mat})
    g = {'asset': {'version': '2.0', 'generator': 'NFSSE Reloaded tools/make_modern_props.py'},
         'scene': 0, 'scenes': [{'nodes': [0]}], 'nodes': [{'mesh': 0, 'name': name}],
         'meshes': [{'name': name, 'primitives': ps}], 'materials': materials,
         'buffers': [{'uri': name + '.bin', 'byteLength': len(blob)}], 'bufferViews': views, 'accessors': accs}
    for k, v in (('textures', textures), ('images', images), ('samplers', samplers), ('extensionsUsed', extensions)):
        if v:
            g[k] = v
    with open(os.path.join(out, name + '.bin'), 'wb') as f:
        f.write(blob)
    with open(os.path.join(out, name + '.gltf'), 'w', encoding='utf-8', newline='\n') as f:
        json.dump(g, f, indent=1)
    return sum(len(p[4]) // 3 for p in prims), len(blob)


def with_alpha(diff, alpha, out):
    """<out>/textures/<diff name>.png = the colour map with the alpha map as its alpha; the colour of the opaque
    texels is spread into the transparent ones (else the mip levels mix the black background into the leaf edges)"""
    from PIL import Image
    rgb = np.asarray(Image.open(diff).convert('RGB')).astype(np.float32)
    a = np.asarray(Image.open(alpha).convert('L').resize((rgb.shape[1], rgb.shape[0])))
    known = a > 100
    for _ in range(24):
        if known.all():
            break
        acc = np.zeros_like(rgb)
        cnt = np.zeros(known.shape, np.float32)
        for dy, dx in ((0, 1), (0, -1), (1, 0), (-1, 0)):
            acc += np.roll(rgb, (dy, dx), (0, 1)) * np.roll(known, (dy, dx), (0, 1))[:, :, None]
            cnt += np.roll(known, (dy, dx), (0, 1))
        new = (~known) & (cnt > 0)
        rgb[new] = acc[new] / cnt[new][:, None]
        known |= new
    name = 'textures/' + os.path.basename(diff).rsplit('.', 1)[0] + '.png'
    os.makedirs(os.path.join(out, 'textures'), exist_ok=True)
    Image.fromarray(np.dstack([rgb.astype(np.uint8), a])).save(os.path.join(out, name))
    return name


def reduce(src, preset, out):
    g, acc = read_gltf(src)
    pr = PRESETS[preset]
    node = next(n for n in g['nodes'] if 'mesh' in n and (pr['node'] is None or n['name'] == pr['node']))
    rng = np.random.default_rng(1996)
    prims = []
    for p in g['meshes'][node['mesh']]['primitives']:
        mname = g['materials'][p['material']]['name']
        keep, scale, mode, always = pr['parts'][mname][:4]
        cell = pr['parts'][mname][4] if len(pr['parts'][mname]) > 4 else 0.0
        P, N, UV = acc(p['attributes']['POSITION']), acc(p['attributes']['NORMAL']), acc(p['attributes']['TEXCOORD_0'])
        I = acc(p['indices']).ravel().astype(np.int64)
        P2, N2, UV2, I2 = thin(P, N, UV, I, keep, scale, mode, always, rng, pr.get('max_piece', 0.0))
        if cell > 0.0:
            P2, N2, UV2, I2 = cluster(P2, N2, UV2, I2.astype(np.int64), cell)
        if 'crown' in pr:
            y0, ky, kxz = pr['crown']
            P2 = P2.copy()
            top = float(acc(p['attributes']['POSITION'])[:, 1].max()) if 'top' not in pr else pr['top']
            pr.setdefault('top', max(float(acc(q['attributes']['POSITION'])[:, 1].max())
                                     for q in g['meshes'][node['mesh']]['primitives']))
            top = pr['top']
            up = P2[:, 1] > y0
            w = np.clip((P2[:, 1] - y0) / 2.0, 0.0, 1.0)             # eased in over 2 m above y0 (no kink in the trunk)
            flat = top - (top - P2[:, 1]) * ky - (top - y0) * (1.0 - ky)   # the crown's foot stays at y0
            P2[:, 1] = np.where(up, P2[:, 1] + (flat - P2[:, 1]) * w, P2[:, 1])
            P2[:, 0] *= 1.0 + (kxz - 1.0) * w
            P2[:, 2] *= 1.0 + (kxz - 1.0) * w
        print('  %-28s %7d -> %6d triangles' % (mname, len(I) // 3, len(I2) // 3))
        prims.append((P2, N2, UV2, None, I2, p['material']))
    mats = g['materials']
    images = g.get('images', [])
    # a file with several plants (fir_tree_01: three firs): only the materials, textures and images this one uses
    # 'albedo_only': the colour maps alone (the forest's matte shader reads nothing else)
    used = sorted({p[5] for p in prims})
    if pr.get('albedo_only'):
        for m in mats:
            for k in ('normalTexture', 'occlusionTexture', 'emissiveTexture'):
                m.pop(k, None)
            m.get('pbrMetallicRoughness', {}).pop('metallicRoughnessTexture', None)
    if len(used) < len(mats) or pr.get('albedo_only'):
        def tex_refs(o, out):
            if isinstance(o, dict):
                for k, v in o.items():
                    if isinstance(v, dict) and 'index' in v and k.endswith('Texture'):
                        out.append(v)
                    else:
                        tex_refs(v, out)
        mats = [mats[i] for i in used]
        prims = [p[:5] + (used.index(p[5]),) for p in prims]
        refs = []
        for m in mats:
            tex_refs(m, refs)
        t_used = sorted({r['index'] for r in refs})
        i_used = sorted({g['textures'][t]['source'] for t in t_used})
        for r in refs:
            r['index'] = t_used.index(r['index'])
        g['textures'] = [dict(g['textures'][t], source=i_used.index(g['textures'][t]['source'])) for t in t_used]
        images = [images[i] for i in i_used]
        g['images'] = images
    sdir = os.path.dirname(src)
    os.makedirs(os.path.join(out, 'textures'), exist_ok=True)
    for m in mats:
        if m.get('alphaMode') in ('BLEND', 'MASK'):    # alpha test: the leaves write depth and cast shadows
            m['alphaMode'] = 'MASK'
            m['alphaCutoff'] = 0.33
            # Poly Haven's glTF names only the colour map (a JPG, the leaves on black): the cut-out is its separate
            # alpha map (<...>_alpha_1k.png, downloaded beside the textures). Both become one RGBA PNG here.
            im = images[g['textures'][m['pbrMetallicRoughness']['baseColorTexture']['index']]['source']]
            alpha = os.path.join(sdir, im['uri'].replace('_diff_', '_alpha_').rsplit('.', 1)[0] + '.png')
            if not im['uri'].endswith('.png') and os.path.exists(alpha):
                im['uri'] = with_alpha(os.path.join(sdir, im['uri']), alpha, out)
            elif not im['uri'].endswith('.png'):
                print('  WARNING: no alpha map %s: the leaf cards of %s stay opaque' % (alpha, m['name']))
    import shutil
    for im in images:                                  # the textures the model names, beside it
        s_ = os.path.join(sdir, im['uri'])
        if os.path.exists(s_):
            shutil.copyfile(s_, os.path.join(out, im['uri']))
    tris, size = write_gltf(out, preset, prims, mats, g.get('textures'), g.get('images'), g.get('samplers'),
                            g.get('extensionsUsed'))
    lo = np.min([p[0].min(0) for p in prims], axis=0)
    hi = np.max([p[0].max(0) for p in prims], axis=0)
    print('%s: %d triangles, %.1f MB, box %s ... %s' % (preset, tris, size / 1e6, np.round(lo, 2), np.round(hi, 2)))


# ---------------------------------------------------------------- the generated palm

def frame(d):
    """two unit vectors across direction d"""
    d = d / np.linalg.norm(d)
    a = np.cross(d, [0.0, 1.0, 0.0])
    if np.linalg.norm(a) < 1e-4:
        a = np.array([1.0, 0.0, 0.0])
    a /= np.linalg.norm(a)
    return d, a, np.cross(a, d)


def palm(out, height=16.0, fronds=26, seed=7):
    rng = np.random.default_rng(seed)
    # trunk: a gentle S bend, 12 sides, thicker at the foot and under the crown
    rings, sides = 28, 12
    P, N, UV, I = [], [], [], []
    lean = rng.uniform(-1, 1, 2) * 0.5
    centre = []
    for r in range(rings + 1):
        t = r / rings
        c = np.array([lean[0] * t * t + 0.12 * math.sin(t * 5.0), t * (height - 1.2), lean[1] * t * t])
        rad = 0.24 - 0.07 * t + 0.10 * math.exp(-t * 9.0) + 0.05 * math.exp(-(1 - t) * 14.0)
        centre.append(c)
        for s in range(sides + 1):
            a = s / sides * math.tau
            n = np.array([math.cos(a), 0.0, math.sin(a)])
            P.append(c + n * rad)
            N.append(n)
            UV.append([s / sides * 2.0, t * (height - 1.2) / 1.2])
    for r in range(rings):
        for s in range(sides):
            a = r * (sides + 1) + s
            I += [a, a + sides + 1, a + 1, a + 1, a + sides + 1, a + sides + 2]
    trunk = (np.array(P), np.array(N), np.array(UV), None, np.array(I), 0)
    top = centre[-1]
    # crown: fronds from upright young ones to hanging old ones, each a bent rachis with leaflet pairs
    P, N, C, I = [], [], [], []

    def quad(a, b, c, d, n, col):
        k = len(P)
        P.extend([a, b, c, d])
        N.extend([n] * 4)
        C.extend([col] * 4)
        I.extend([k, k + 1, k + 2, k, k + 2, k + 3])
    for f in range(fronds):
        age = f / (fronds - 1)                          # 0 = young (upright), 1 = old (hanging)
        az = f * 2.399963 + rng.uniform(-0.2, 0.2)      # golden angle
        elev = math.radians(75.0 - 105.0 * age + rng.uniform(-8, 8))
        length = (2.2 + 1.0 * math.sin(age * math.pi * 0.9)) * rng.uniform(0.9, 1.1)
        droop = 0.9 + 1.0 * age                          # how far the rachis bends down along its length (rad)
        base_col = np.array([0.105, 0.21, 0.05]) * (1.0 - 0.25 * age) + np.array([0.10, 0.07, 0.0]) * max(0.0, age - 0.75) * 2.0
        horiz = np.array([math.cos(az), 0.0, math.sin(az)])
        pts, dirs = [top + np.array([0.0, 0.25, 0.0]) + horiz * 0.12], []
        seg = 14
        for k in range(seg):
            e = elev - droop * (k / seg) ** 1.6
            d = horiz * math.cos(e) + np.array([0.0, math.sin(e), 0.0])
            dirs.append(d)
            pts.append(pts[-1] + d * length / seg)
        dirs.append(dirs[-1])
        for k in range(seg):                             # the rachis: a thin strip seen from above and from the side
            d, a, u = frame(dirs[k])
            w = 0.035 * (1.0 - k / seg) + 0.006
            col = np.array([0.22, 0.24, 0.08])
            quad(pts[k] - a * w, pts[k] + a * w, pts[k + 1] + a * w * 0.8, pts[k + 1] - a * w * 0.8, u, col)
            quad(pts[k] - u * w, pts[k] + u * w, pts[k + 1] + u * w * 0.8, pts[k + 1] - u * w * 0.8, a, col)
        leaflets = 26
        for j in range(leaflets):
            t = 0.12 + 0.88 * (j + 0.5) / leaflets
            x = t * seg
            k = min(int(x), seg - 1)
            p = pts[k] + (pts[k + 1] - pts[k]) * (x - k)
            d, a, u = frame(dirs[k])
            ll = (0.75 * math.sin(math.pi * min(1.0, t * 1.15)) ** 0.7 + 0.12) * length / 3.0
            for side in (-1.0, 1.0):
                # a leaflet: out sideways, a little forward, hanging more towards its tip; two quads
                o = a * side * 0.82 + d * 0.45 + u * (0.25 - 0.3 * age) + rng.normal(0, 0.06, 3)
                o /= np.linalg.norm(o)
                tip_dir = o + np.array([0.0, -0.55 - 0.5 * age, 0.0])
                tip_dir /= np.linalg.norm(tip_dir)
                w = 0.028 + 0.012 * rng.random()
                wv = np.cross(o, u)
                wv /= np.linalg.norm(wv)
                m = p + o * ll * 0.55
                e = m + tip_dir * ll * 0.45
                n1 = np.cross(wv, o)
                n1 /= np.linalg.norm(n1)
                if n1[1] < 0:
                    n1 = -n1
                col = base_col * rng.uniform(0.8, 1.2) + rng.normal(0, 0.008, 3)
                quad(p - wv * w * 0.6, p + wv * w * 0.6, m + wv * w, m - wv * w, n1, col)
                quad(m - wv * w, m + wv * w, e + wv * w * 0.15, e - wv * w * 0.15, n1, col * 0.92)
    crown = (np.array(P), np.array(N), None, np.clip(np.array(C), 0, 1), np.array(I), 1)
    mats = [{'name': 'palm_trunk', 'normalTexture': {'index': 0},
             'pbrMetallicRoughness': {'baseColorTexture': {'index': 1}, 'metallicFactor': 0,
                                      'metallicRoughnessTexture': {'index': 2}}},
            {'name': 'palm_fronds', 'doubleSided': True,
             'pbrMetallicRoughness': {'baseColorFactor': [1, 1, 1, 1], 'metallicFactor': 0, 'roughnessFactor': 0.5}}]
    tex = [{'sampler': 0, 'source': i} for i in range(3)]
    img = [{'uri': 'textures/palm_tree_bark_%s_1k.jpg' % s} for s in ('nor_gl', 'diff', 'arm')]
    tris, size = write_gltf(out, 'palm', [trunk, crown], mats, tex, img, [{'magFilter': 9729, 'minFilter': 9987}])
    print('palm: %d triangles, %.2f MB, %.1f m tall' % (tris, size / 1e6, max(crown[0][:, 1].max(), height)))


def fence(src, out):
    """chain_link.png (RGBA) + chain_link_nor.jpg from ambientCG Fence003 (1K-JPG: Color, Opacity, NormalGL): the
    colour with the opacity as alpha. The photographed wire is 3 texels of a 128 texel mesh; it is widened to about
    7 (a maximum filter on the opacity), else the mesh is gone a few metres away."""
    import glob
    from PIL import Image, ImageFilter
    f = lambda m: glob.glob(os.path.join(src, '*_%s.jpg' % m))[0]
    col = Image.open(f('Color')).convert('RGB')
    op = Image.open(f('Opacity')).convert('L').filter(ImageFilter.MaxFilter(5)).filter(ImageFilter.GaussianBlur(0.7))
    c = np.asarray(col).astype(np.float32)
    a = np.asarray(op)
    # the colour under the widened wire: the wire's own (bright) colour spread outwards
    known = np.asarray(Image.open(f('Opacity')).convert('L')) > 128
    rgb = c.copy()
    for _ in range(6):
        acc = np.zeros_like(rgb)
        cnt = np.zeros(known.shape, np.float32)
        for dy, dx in ((0, 1), (0, -1), (1, 0), (-1, 0)):
            acc += np.roll(rgb, (dy, dx), (0, 1)) * np.roll(known, (dy, dx), (0, 1))[:, :, None]
            cnt += np.roll(known, (dy, dx), (0, 1))
        new = (~known) & (cnt > 0)
        rgb[new] = acc[new] / cnt[new][:, None]
        known |= new
    os.makedirs(out, exist_ok=True)
    Image.fromarray(np.dstack([rgb.astype(np.uint8), a])).save(os.path.join(out, 'chain_link.png'))
    Image.open(f('NormalGL')).convert('RGB').save(os.path.join(out, 'chain_link_nor.jpg'), quality=90)
    print('fence: coverage %.3f' % (a.mean() / 255.0))


if __name__ == '__main__':
    a = sys.argv[1:]
    if len(a) == 4 and a[0] == 'reduce':
        reduce(a[1], a[2], a[3])
    elif len(a) == 2 and a[0] == 'palm':
        palm(a[1])
    elif len(a) == 3 and a[0] == 'fence':
        fence(a[1], a[2])
    else:
        sys.exit(__doc__)
