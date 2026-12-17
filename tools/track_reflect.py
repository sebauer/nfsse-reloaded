#!/usr/bin/env python3
"""Reflection table of a track: per TRI node, how far the nearest real surface is to the left, to the right and above
the road, how high it stands and what it is (terrain, fence, roadside model, roadside bitmap). For the engine-echo
reflections of the sound (docs/SOUND.md "Reflections: geometry table"). Reloaded only, own format.

    python tools/track_reflect.py <tracks dir> [T,T,...] [--out DIR]       (from the repository root; Windows: python)

Reads, per track, tracks/<T>/<T>.glb (the drawn model: terrain strips, fences, props), <T>_road.json (the virtual
road: node positions, right vectors) and <T>_overlaps.json (if present: meshes shown only on one leg of the track) and
writes tracks/<T>/<T>_reflect.json (--out DIR: DIR/<T>/<T>_reflect.json instead). Without track names: every track folder that has a glb and a road JSON. Needs
numpy (toolkit/requirements.txt); no game data and no Godot. build_assets.py runs it as the step "reflect" after
"glb"; for tracks that are already built this command alone (re)makes the table.

Why the glb and not the TRI barriers: the TRI's invisible walls (node +2 / +3) are physics limits, not what is there
(an open road over grass has one too). Everything Reloaded draws of a track is in the glb (main.gd adds no geometry:
the lighthouse beam and the track lights are lights, animated props only swap textures), so rays against its triangles
hit what the player sees.

Rays, per node i (Reloaded axes: x = -TRI x, as TrackRoad; glb mesh (x, y, z) is Reloaded (-x, y, -z) after the
glb's and main.gd's +90 degree turns): the road plane of segment i (TrackRoad.plane: node i, its right vector, node
i + 1), n its upward normal, r the node's right vector (with the bank) made parallel to the plane. Origins on the
centre line at a height h along n. Side rays along +r / -r up to MAX_SIDE m at the ear height EAR (distance, kind,
surface angle), at LOW (low things the ear ray passes over: guard rails, the 0.9 m fences) and at the heights of
LADDER (the wall height: the highest ladder height up to which every ray hits within the ear hit + max(TOL_MIN,
TOL_REL x distance), i.e. a lower bound). One ray along n from the ear point up to MAX_UP m above the road (tunnel
ceilings, bridges, roofs). Triangles count from both sides. Meshes of <T>_overlaps.json count only where main.gd
would show them for a camera on node i (TrackOverlaps.shown).

Size rule for props: a roadside object counts when its mesh's bounding box is at least PROP_MIN_W m wide (larger
horizontal extent) and PROP_MIN_H m high: buildings, walls, big billboards, trees; signs, lamps and posts (AL1:
1.5 x 3 m, 3.5 x 2 m) do not.
"""
import json
import os
import struct
import sys
import time

import numpy as np

FORMAT = 'nfsse-reloaded-reflect/1'
EAR = 1.0                 # m above the road: the ear / the engine
LOW = 0.25
LADDER = (1.5, 2.0, 3.0, 4.0, 6.0, 8.0, 12.0, 16.0, 24.0, 32.0)
MAX_SIDE = 40.0
MAX_UP = 50.0
TOL_MIN, TOL_REL = 3.0, 0.3
PROP_MIN_W, PROP_MIN_H = 3.0, 3.0
CELL = 16.0               # grid of the triangle buckets, m
KIND = {'none': 0, 'terrain': 1, 'fence': 2, 'model': 3, 'bitmap': 4}
TUNNEL_MODES = (4, 7, 9, 12, 13)


def read_glb(path):
    """[(node name, triangles (n, 3, 3) float64 in Reloaded axes)] of the converter-layout glb (one primitive per mesh,
    vertices baked, every node turned +90 degrees about y)"""
    d = open(path, 'rb').read()
    jl = struct.unpack_from('<I', d, 12)[0]
    g = json.loads(d[20:20 + jl])
    b0 = 20 + jl + 8
    ctype = {5126: np.float32, 5125: np.uint32, 5123: np.uint16, 5121: np.uint8}
    width = {'SCALAR': 1, 'VEC2': 2, 'VEC3': 3}

    def acc(i):
        a = g['accessors'][i]
        bv = g['bufferViews'][a['bufferView']]
        o = b0 + bv.get('byteOffset', 0) + a.get('byteOffset', 0)
        n = width[a['type']]
        v = np.frombuffer(d, dtype=ctype[a['componentType']], count=a['count'] * n, offset=o)
        return v.reshape(-1, n) if n > 1 else v

    out = []
    for nd in g['nodes']:
        if 'mesh' not in nd:
            continue
        if nd.get('translation') or nd.get('scale'):
            raise ValueError('%s: node %s has a translation / scale (not the converter layout)' % (path, nd['name']))
        p = g['meshes'][nd['mesh']]['primitives'][0]
        pos = acc(p['attributes']['POSITION']).astype(np.float64)
        pos = np.stack([-pos[:, 0], pos[:, 1], -pos[:, 2]], axis=1)       # glb mesh -> Reloaded axes
        idx = acc(p['indices']).astype(np.int64).reshape(-1, 3)
        out.append((nd['name'], pos[idx]))
    return out


def kind_of(name):
    if 'fence_' in name:
        return 'fence'
    if name.startswith('prop_'):
        return 'prop'
    return 'terrain'


def prop_index(name):
    return int(name.split('_')[1])


class Road:
    def __init__(s, path):
        d = json.load(open(path))
        s.count = int(d['count'])
        s.closed = bool(d.get('closed', False))
        s.pos = np.stack([-np.array(d['x'], float), np.array(d['y'], float), np.array(d['z'], float)], axis=1)
        r = np.stack([-np.array(d['right_x'], float), np.array(d['right_y'], float), np.array(d['right_z'], float)],
                     axis=1)
        s.right = r / np.linalg.norm(r, axis=1, keepdims=True)
        s.mode = list(d['mode'])
        s.prop_type = list(d.get('prop_type', []))

    def node(s, i):
        return i % s.count if s.closed else min(max(i, 0), s.count - 1)

    def frame(s, i):
        """(node position, upward normal of the road plane, right vector in that plane) of segment i"""
        a = s.pos[s.node(i)]
        j = s.node(i + 1)
        if j == s.node(i):                      # last node of an open road: the plane of the segment before
            c = a + (a - s.pos[s.node(i - 1)])
        else:
            c = s.pos[j]
        r = s.right[s.node(i)]
        n = np.cross(c - a, r)
        ln = np.linalg.norm(n)
        n = np.array([0.0, 1.0, 0.0]) if ln < 1e-9 else n / ln
        if n[1] < 0:
            n = -n
        r = r - n * np.dot(r, n)
        return a, n, r / np.linalg.norm(r)


def overlap_rules(path):
    """{glb node name (or prop index for 'prop_<i>' entries): (lo, hi, partners)}"""
    if not os.path.exists(path):
        return {}
    js = json.load(open(path))
    out = {}
    for e in js.get('meshes', []):
        out[e['name']] = (int(e['nodes'][0]), int(e['nodes'][1]), [(int(p[0]), int(p[1])) for p in e['partners']])
    return out


def shown(road, seg, lo, hi, partners):
    """TrackOverlaps.shown: the leg nearer to the camera node wins (equal: the lower range)"""
    def dist(lo_, hi_):
        if road.closed:
            if (seg - lo_) % road.count <= hi_ - lo_:
                return 0
        elif lo_ <= seg <= hi_:
            return 0
        dd = min(abs(seg - lo_), abs(seg - hi_))
        return min(dd, road.count - dd) if road.closed else dd
    own = dist(lo, hi)
    for p in partners:
        dd = dist(*p)
        if dd < own or (dd == own and p[0] < lo):
            return False
    return True


def gather(meshes, road, rules):
    """triangles that may reflect: arrays v0, e1, e2, kind code, rule id (-1 = always shown); the rules as a list"""
    props = {}
    for name, tris in meshes:
        if kind_of(name) == 'prop':
            props.setdefault(prop_index(name), []).append(tris.reshape(-1, 3))
    big = set()
    for i, ps in props.items():
        p = np.concatenate(ps)
        lo, hi = p.min(axis=0), p.max(axis=0)
        if hi[1] - lo[1] >= PROP_MIN_H and max(hi[0] - lo[0], hi[2] - lo[2]) >= PROP_MIN_W:
            big.add(i)
    rule_list, rule_id = [], {}
    tris_all, kinds, rids = [], [], []
    skipped = 0
    for name, tris in meshes:
        k = kind_of(name)
        if k == 'prop':
            i = prop_index(name)
            if i not in big:
                skipped += 1
                continue
            ptype = road.prop_type[i] if i < len(road.prop_type) else 4
            k = 'model' if ptype == 1 else 'bitmap'
            rkey = 'prop_%d' % i           # overlaps.json lists a prop by its base name (main.gd adds _2, _<sub>)
        else:
            rkey = name
        rid = -1
        if rkey in rules:
            if rkey not in rule_id:
                rule_id[rkey] = len(rule_list)
                rule_list.append(rules[rkey])
            rid = rule_id[rkey]
        tris_all.append(tris)
        kinds.append(np.full(len(tris), KIND[k], np.int8))
        rids.append(np.full(len(tris), rid, np.int32))
    t = np.concatenate(tris_all)
    return t, np.concatenate(kinds), np.concatenate(rids), rule_list, len(big), skipped


def build_grid(t):
    """xz cell -> triangle indices (by each triangle's bounding box)"""
    mn = np.floor(t[:, :, [0, 2]].min(axis=1) / CELL).astype(np.int64)
    mx = np.floor(t[:, :, [0, 2]].max(axis=1) / CELL).astype(np.int64)
    grid = {}
    for k in range(len(t)):
        for cx in range(mn[k, 0], mx[k, 0] + 1):
            for cz in range(mn[k, 1], mx[k, 1] + 1):
                grid.setdefault((cx, cz), []).append(k)
    return {c: np.array(v, np.int64) for c, v in grid.items()}


def cast(o, dirs, v0, e1, e2, tmax):
    """nearest hit of each ray (origins o (R, 3), unit dirs (R, 3)) on the triangles, both faces counted.
    -> t (R,) (inf = none), triangle index (R,) (-1)"""
    p = np.cross(dirs[:, None, :], e2[None, :, :])                    # (R, T, 3)
    det = np.einsum('rtk,tk->rt', p, e1)
    ok = np.abs(det) > 1e-12
    inv = np.where(ok, 1.0 / np.where(ok, det, 1.0), 0.0)
    s = o[:, None, :] - v0[None, :, :]
    u = np.einsum('rtk,rtk->rt', s, p) * inv
    q = np.cross(s, e1[None, :, :])
    v = np.einsum('rk,rtk->rt', dirs, q) * inv
    t = np.einsum('rtk,tk->rt', q, e2) * inv
    hit = ok & (u >= 0) & (v >= 0) & (u + v <= 1) & (t > 1e-4) & (t <= tmax[:, None])
    t = np.where(hit, t, np.inf)
    k = np.argmin(t, axis=1)
    tt = t[np.arange(len(t)), k]
    return tt, np.where(np.isfinite(tt), k, -1)


def table(track_dir, t_name):
    road = Road(os.path.join(track_dir, t_name + '_road.json'))
    meshes = read_glb(os.path.join(track_dir, t_name + '.glb'))
    rules = overlap_rules(os.path.join(track_dir, t_name + '_overlaps.json'))
    tri, kind, rid, rule_list, n_big, n_small = gather(meshes, road, rules)
    v0 = tri[:, 0]
    e1 = tri[:, 1] - v0
    e2 = tri[:, 2] - v0
    nrm = np.cross(e1, e2)
    nrm /= np.maximum(np.linalg.norm(nrm, axis=1, keepdims=True), 1e-12)
    grid = build_grid(tri)
    reach = int(np.ceil((MAX_SIDE + 2.0) / CELL))
    heights = (EAR, LOW) + LADDER
    nh = len(heights)
    cols = {s: {'d': [], 'h': [], 'k': [], 'a': [], 'low': [], 'lowk': []} for s in ('left', 'right')}
    up_d, up_k = [], []
    for i in range(road.count):
        a, n, r = road.frame(i)
        cx, cz = int(np.floor(a[0] / CELL)), int(np.floor(a[2] / CELL))
        cand = [grid[(x, z)] for x in range(cx - reach, cx + reach + 1) for z in range(cz - reach, cz + reach + 1)
                if (x, z) in grid]
        idx = np.unique(np.concatenate(cand)) if cand else np.zeros(0, np.int64)
        if len(idx) and rule_list:
            vis = np.array([True] + [shown(road, i, *rl) for rl in rule_list])     # index rid + 1
            idx = idx[vis[rid[idx] + 1]]
        # rays: per side the heights (ear, low, ladder), then the up ray
        org, dirs, tmax = [], [], []
        for sgn in (-1.0, 1.0):
            for h in heights:
                org.append(a + n * h); dirs.append(r * sgn); tmax.append(MAX_SIDE)
        org.append(a + n * EAR); dirs.append(n); tmax.append(MAX_UP - EAR)
        org, dirs, tmax = np.array(org), np.array(dirs), np.array(tmax)
        if len(idx):
            t, k = cast(org, dirs, v0[idx], e1[idx], e2[idx], tmax)
            k = np.where(k >= 0, idx[np.maximum(k, 0)], -1)
        else:
            t, k = np.full(len(org), np.inf), np.full(len(org), -1)
        for si, side in enumerate(('left', 'right')):
            ts, ks = t[si * nh:(si + 1) * nh], k[si * nh:(si + 1) * nh]
            c = cols[side]
            d = ts[0]
            if np.isfinite(d):
                c['d'].append(round(float(d), 1)); c['k'].append(int(kind[ks[0]]))
                c['a'].append(int(round(np.degrees(np.arccos(min(1.0, abs(float(np.dot(nrm[ks[0]], n)))))))))
                h = EAR
                lim = d + max(TOL_MIN, TOL_REL * d)
                for j, hh in enumerate(LADDER):
                    if ts[2 + j] <= lim:
                        h = hh
                    else:
                        break
                c['h'].append(h)
            else:
                c['d'].append(-1); c['k'].append(0); c['a'].append(0); c['h'].append(0)
            if np.isfinite(ts[1]):
                c['low'].append(round(float(ts[1]), 1)); c['lowk'].append(int(kind[ks[1]]))
            else:
                c['low'].append(-1); c['lowk'].append(0)
        if np.isfinite(t[-1]):
            up_d.append(round(float(t[-1]) + EAR, 1)); up_k.append(int(kind[k[-1]]))
        else:
            up_d.append(-1); up_k.append(0)
    return {
        'format': FORMAT, 'track': t_name, 'count': road.count, 'closed': road.closed,
        'about': 'per TRI node i (road plane of segment i): left / right = rays across the road from the centre line '
                 '(d m to the hit, -1 = none within max_side; h = wall height lower bound, m; k = kind; a = angle of '
                 'the hit surface to the road plane, deg, 90 = upright; low / lowk = the ray at low_height); '
                 'up = height of a ceiling above the road (m, -1 = none up to max_up), k its kind. '
                 'See docs/SOUND.md "Reflections: geometry table".',
        'kinds': {v: k for k, v in KIND.items()},
        'ear_height': EAR, 'low_height': LOW, 'ladder': list(LADDER), 'max_side': MAX_SIDE, 'max_up': MAX_UP,
        'tolerance': [TOL_MIN, TOL_REL], 'prop_min': [PROP_MIN_W, PROP_MIN_H],
        'props_counted': n_big, 'prop_meshes_skipped': n_small, 'triangles': int(len(tri)),
        'left': cols['left'], 'right': cols['right'], 'up': {'d': up_d, 'k': up_k},
    }


def tracks_in(root):
    out = []
    for t in sorted(os.listdir(root)):
        d = os.path.join(root, t)
        if os.path.isfile(os.path.join(d, t + '.glb')) and os.path.isfile(os.path.join(d, t + '_road.json')):
            out.append(t)
    return out


def write(track_dir, t_name, out_path=None):
    tab = table(track_dir, t_name)
    out_path = out_path or os.path.join(track_dir, t_name + '_reflect.json')
    with open(out_path, 'w') as f:
        json.dump(tab, f, separators=(',', ':'))
    return tab, out_path


def main(argv):
    if not argv or argv[0] in ('-h', '--help'):
        print(__doc__)
        return 0 if argv else 2
    out = None
    if '--out' in argv:
        k = argv.index('--out')
        out = argv[k + 1]
        argv = argv[:k] + argv[k + 2:]
    root = argv[0]
    names = [x.strip().upper() for x in argv[1].split(',')] if len(argv) > 1 else tracks_in(root)
    for t_name in names:
        t0 = time.time()
        p = None
        if out:
            os.makedirs(os.path.join(out, t_name), exist_ok=True)
            p = os.path.join(out, t_name, t_name + '_reflect.json')
        tab, p = write(os.path.join(root, t_name), t_name, p)
        print('%-5s %5d nodes  %6d triangles  props %4d counted  %6.1f s  %s (%d bytes)' % (
            t_name, tab['count'], tab['triangles'], tab['props_counted'], time.time() - t0, p, os.path.getsize(p)))
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
