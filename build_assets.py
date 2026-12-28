#!/usr/bin/env python3
"""Rebuild every asset NFSSE Reloaded derives from the original game data (gamedata/cars/, gamedata/tracks/), in a fixed
order.

What each step makes, from which original file and for whom: ASSETS.md. The steps call the exporters of the toolkit
(toolkit/nfsse/<tool>.py, run as scripts); no other program is needed (but the optional step upscale: realesrgan-ncnn-vulkan).

    python3 build_assets.py --game <game folder> [options]        (from the repository root; Windows: python)

  --game DIR         the NFS SE game folder, read only; it must hold SIMDATA/ (or NFSSE_GAME)
  --out DIR          output root (default: gamedata/ in the repository, i.e. gamedata/cars/ and gamedata/tracks/;
                     the paths below are relative to it)
  --only S,S,...     only these steps (see --list); default: all default steps
  --cars C,C,...     only these cars (pbs, bnk, dash, cfm, materials); e.g. DVIPER,CZR1
  --tracks T,T,...   only these tracks (road, horizon, glb, reflect, anim, variants, collision, anomalies); e.g. AL1,TR7
  --list             list the steps, their sources and outputs, and what exists in --out; builds nothing
  --force            rebuild and overwrite existing outputs (default: a unit whose output exists is skipped,
                     "skip (exists)", so hand-corrected files are never lost)
  --dry-run          only say what would be built
  --cd PATH          the CD (ISO file, mounted CD or a copy) for the car specs SIMDATA/CARSPECS/*.PBS (or NFSSE_CD);
                     without it <game>/SIMDATA/CARSPECS is used if present, else the step is MANUAL
  --variants V,V     the texture variants of the step "variants" (default T,R): T = NTRACKFM/<T3>_T01.FAM (the
                     evening / weather variant of the track menu), R = <T3>_R01.FAM (rally: road without lines);
                     each to tracks/<T>/var/<V>/ (textures by glb material name, horizon, animated props). M (mirror)
                     is not supported yet
  --german           German install: cockpits from SIMDATA/GDASH, HUD from MASKHIG.FSH
  --realesrgan PATH  the realesrgan-ncnn-vulkan program for the optional step "upscale" (or REALESRGAN; else it is
                     looked up on PATH); its models/ folder lies beside it. Without the program the step is MANUAL
  --upscale-model M  its model (default realesrgan-x4plus)

Python 3.9+ with numpy and Pillow (toolkit/requirements.txt). Writes <out>/build_manifest.json (ignored by git):
per unit the step, the source files (size, sha256), the tool and the toolkit commit, the date and the outputs.
"""
import argparse
import datetime
import glob
import hashlib
import json
import os
import shutil
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.abspath(__file__))
GAMEDATA = os.path.join(ROOT, 'gamedata')      # default output root (ignored by git)
DATA = os.path.join(ROOT, 'data')              # our own tables: materials/, lights/, remastered/
TOOLKIT = os.path.join(ROOT, 'toolkit')
TOOLS = os.path.join(TOOLKIT, 'nfsse')
MANIFEST = 'build_manifest.json'
MANIFEST_FORMAT = 'nfsse-reloaded-build-manifest/1'

# player car -> its sound bank (sound_logic.gd CAR_BANK) and the collision banks of a race (COLL_BANK, COLL_BANK_TR7)
CAR_BANK = {'TSUPRA': 'SUPRA_SW', 'LDIABL': 'DIABLOSW', 'P911': '911_SW', 'CZR1': 'ZR1_SW', 'F512TR': 'TR512_SW',
            'DVIPER': 'VIPERSW', 'ANSX': 'NSX_SW', 'MRX7': 'RX7_SW', 'TRAFFC': 'TRAFFC'}
COLL_BANKS = ('COLLSWWT', 'COLLSWMT')

class Ctx:
    pass


def sha256(path):
    h = hashlib.sha256()
    with open(path, 'rb') as f:
        for b in iter(lambda: f.read(1 << 20), b''):
            h.update(b)
    return h.hexdigest()


def src_info(c, path):
    if path.startswith(c.game + os.sep):
        rel = os.path.relpath(path, c.game)
    elif c.carspecs and path.startswith(c.carspecs + os.sep):
        rel = 'CD:SIMDATA/CARSPECS/' + os.path.basename(path)
    else:
        rel = os.path.basename(path)
    return {'file': rel, 'size': os.path.getsize(path), 'sha256': sha256(path)}


def git_rev(path):
    try:
        rev = subprocess.run(['git', '-C', path, 'rev-parse', 'HEAD'], capture_output=True, text=True,
                             check=True).stdout.strip()
        dirty = subprocess.run(['git', '-C', path, 'status', '--porcelain', '--untracked-files=no'],
                               capture_output=True, text=True).stdout.strip()
        return rev + ('-dirty' if dirty else '')
    except (OSError, subprocess.CalledProcessError):
        return None


def first(*paths):
    for p in paths:
        if p and os.path.exists(p):
            return p
    return None


def game_path(c, *parts):
    return os.path.join(c.game, 'SIMDATA', *parts)


def names(pattern, strip):
    return sorted(os.path.basename(p)[:-strip].upper() for p in glob.glob(pattern))


# ---------------------------------------------------------------- units of the steps
# A unit is one car, bank or track of a step: (name, marker output relative to --out, source files, runner).
# The runner writes into a fresh staging folder; its files are then installed under --out.

def units_pbs(c):
    d = c.carspecs
    cars = names(os.path.join(d, '*.PBS'), 4) if d else c.dash_cars
    for car in cars:
        if c.cars and car not in c.cars:
            continue
        pbs = os.path.join(d, car + '.PBS') if d else None
        yield car, 'cars/%s.json' % car, [pbs] if pbs else [], \
            (lambda st, pbs=pbs: run_pbs(c, pbs, st)) if pbs else None


def run_pbs(c, pbs, st):
    inp = os.path.join(st, '_in')
    os.makedirs(inp)
    shutil.copy2(pbs, inp)                          # a copy: symlinks need admin rights on Windows
    tool(c, 'pbs.py', 'export', inp, os.path.join(st, 'cars'))
    shutil.rmtree(inp)


def units_bnk(c):
    banks = names(game_path(c, 'SOUNDBNK', '*.BNK'), 4)
    want = None
    if c.cars:
        want = set(COLL_BANKS) | {CAR_BANK[x] for x in c.cars if x in CAR_BANK}
    for b in banks:
        if want is not None and b not in want:
            continue
        src = game_path(c, 'SOUNDBNK', b + '.BNK')
        yield b, 'cars/sounds/%s/%s.json' % (b, b), [src], \
            (lambda st, src=src: tool(c, 'bnk.py', 'export', src, os.path.join(st, 'cars', 'sounds')))


def units_dash(c):
    for car in c.dash_cars:
        if c.cars and car not in c.cars:
            continue
        src = os.path.join(c.dash_dir, car + 'DH.FSH')
        yield car, 'cars/dash/%s/%s.json' % (car, car), [src], (lambda st, car=car: run_dash(c, car, st))


def run_dash(c, car, st):
    tool(c, 'dash.py', 'export', c.dash_dir, os.path.join(st, 'cars', 'dash'), car)
    # cockpit.gd reads the PNGs with Image.load_from_file: keep the editor from importing them
    open(os.path.join(st, 'cars', 'dash', '.gdignore'), 'w').close()


def units_cfm(c):
    # --no-low: car_mesh.gd draws the high-poly model at every distance
    for car in names(game_path(c, 'CARFAMS', '*.CFM'), 4):
        if c.cars and car not in c.cars:
            continue
        src = game_path(c, 'CARFAMS', car + '.CFM')
        yield car, 'cars/model/%s/%s.json' % (car, car), [src], \
            (lambda st, car=car: tool(c, 'cfm.py', 'export', '--no-low', game_path(c, 'CARFAMS'),
                                      os.path.join(st, 'cars', 'model'), car))


def units_hud(c):
    src = game_path(c, 'MISC', 'MASKHIG.FSH' if c.german else 'MASKHI.FSH')
    yield 'HUD', 'cars/hud/hud.json', [src], \
        (lambda st: tool(c, 'maskhi.py', src, os.path.join(st, 'cars', 'hud')))


def units_materials(c):
    # car material maps: own work, tracked in the repo (data/materials/<CAR>.json), never generated here; checked only
    for car in c.dash_cars:
        if c.cars and car not in c.cars:
            continue
        yield car, None, [], None


def track_list(c):
    return [t for t in names(game_path(c, 'MISC', '*.TRI'), 4) if not c.tracks or t in c.tracks]


def units_road(c):
    for t in track_list(c):
        src = game_path(c, 'MISC', t + '.TRI')
        yield t, 'tracks/%s/%s_road.json' % (t, t), [src], \
            (lambda st, t=t, src=src: tool(c, 'tri.py', 'export', src,
                                           os.path.join(st, 'tracks', t, t + '_road.json')))


def default_fam(c, t):
    """the standard texture family 001, the one the track glb is made from. AL22 (the AL2 variant) uses AL2's
    texture families, as in the game. German installs have GTRACKFM (German signs) instead of ETRACKFM."""
    k = t[:3]
    return first(game_path(c, 'ETRACKFM', '%s_001.FAM' % k), game_path(c, 'GTRACKFM', '%s_001.FAM' % k))


def horizon_fam(c, t):
    # 001, as the glb and the anim frames (until 2026-12-05 R01 / M01: byte-identical horizons)
    return default_fam(c, t)


def units_horizon(c):
    for t in track_list(c):
        fam = horizon_fam(c, t)
        yield t, 'tracks/%s/%s_horizon.png' % (t, t), [fam] if fam else [], \
            (lambda st, t=t, fam=fam: tool(c, 'fam.py', 'horizon', fam,
                                           os.path.join(st, 'tracks', t, t + '_horizon.png'))) if fam else None


def anim_fam(c, t):
    # the family the glb's textures come from, 001 (until 2026-12-05 R01: byte-identical frames)
    return default_fam(c, t)


def animated(c, t):
    """number of animated prop descriptions in the TRI (fam.animated); 0 = no _anim export for this track"""
    if TOOLS not in sys.path:
        sys.path.insert(0, TOOLS)
    import tri
    import fam
    with open(game_path(c, 'MISC', t + '.TRI'), 'rb') as f:
        return len(fam.animated(tri.parse(f.read())))


def units_anim(c):
    for t in track_list(c):
        if not animated(c, t):
            continue
        tri_p = game_path(c, 'MISC', t + '.TRI')
        fam = anim_fam(c, t)
        yield t, 'tracks/%s/%s_anim.json' % (t, t), [tri_p, fam], \
            (lambda st, t=t, tri_p=tri_p, fam=fam: tool(c, 'fam.py', 'anim', tri_p, fam,
                                                         os.path.join(st, 'tracks', t)))


VARIANTS = {'T': 'T01', 'R': 'R01'}     # tracks/<T>/var/<V>/ <- NTRACKFM/<T3>_<file>.FAM (M01: not yet)


def variant_fam(c, t, v):
    return first(game_path(c, 'NTRACKFM', '%s_%s.FAM' % (t[:3], VARIANTS[v])))


def run_variant(c, t, v, fam_p, tri_p, st):
    """textures (fam.py textures: by glb material name + map.json), horizon and animated-prop frames of a variant
    into tracks/<T>/var/<V>/; its .gdignore keeps the Godot editor from importing them (main.gd reads the PNGs
    itself)"""
    d = os.path.join(st, 'tracks', t, 'var', v)
    tool(c, 'fam.py', 'textures', fam_p, d)
    tool(c, 'fam.py', 'horizon', fam_p, os.path.join(d, t + '_horizon.png'))
    if animated(c, t):
        tool(c, 'fam.py', 'anim', tri_p, fam_p, d)
    with open(os.path.join(d, '.gdignore'), 'w') as f:
        f.write('')


def units_variants(c):
    for t in track_list(c):
        tri_p = game_path(c, 'MISC', t + '.TRI')
        for v in c.variants:
            fam_p = variant_fam(c, t, v)
            if not fam_p:
                continue        # the track has no such variant (TR4: no T, TR5: neither)
            yield '%s/%s' % (t, v), 'tracks/%s/var/%s/map.json' % (t, v), [fam_p, tri_p], \
                (lambda st, t=t, v=v, fam_p=fam_p, tri_p=tri_p: run_variant(c, t, v, fam_p, tri_p, st))


def units_glb(c):
    # the family 001 of ETRACKFM (no language variants)
    for t in track_list(c):
        tri_p = game_path(c, 'MISC', t + '.TRI')
        fam = first(game_path(c, 'ETRACKFM', '%s_001.FAM' % t[:3]))
        yield t, 'tracks/%s/%s.glb' % (t, t), [tri_p, fam] if fam else [tri_p], \
            (lambda st, t=t, tri_p=tri_p, fam=fam: run_glb(c, t, tri_p, fam, st)) if fam else None


def run_glb(c, t, tri_p, fam, st):
    """the track model and the list of meshes over far road parts that Reloaded shows only with the camera's leg"""
    d = os.path.join(st, 'tracks', t)
    os.makedirs(d)
    tool(c, 'track_glb.py', 'export', tri_p, fam, os.path.join(d, t + '.glb'))
    tool(c, 'track_glb.py', 'overlaps', tri_p, fam, os.path.join(d, t + '_overlaps.json'))


def units_reflect(c):
    """Reloaded's own reflection table (tools/track_reflect.py, no game data): rays against the track glb"""
    for t in track_list(c):
        d = os.path.join(c.out, 'tracks', t)
        srcs = [os.path.join(d, t + x) for x in ('.glb', '_road.json')]
        ok = all(os.path.exists(s) for s in srcs)
        ov = os.path.join(d, t + '_overlaps.json')
        if os.path.exists(ov):
            srcs.append(ov)
        yield t, 'tracks/%s/%s_reflect.json' % (t, t), srcs if ok else [], \
            (lambda st, t=t: run([sys.executable, os.path.join(ROOT, 'tools', 'track_reflect.py'),
                                  os.path.join(c.out, 'tracks'), t, '--out', os.path.join(st, 'tracks')])) \
            if ok else None


# ---------------------------------------------------------------- upscale (optional, for Remastered)

UPSCALE = 4                 # the factor of the models used
UPSCALE_PAD = 16            # texels of context added on every side before upscaling, cut off again afterwards
UPSCALE_MODEL = 'realesrgan-x4plus'
UPSCALE_ART_MODEL = 'realesrgan-x4plus-anime'   # for flat graphics (sign faces, banners): clean lines, flat colours


def realesrgan(c):
    """the realesrgan-ncnn-vulkan program (https://github.com/xinntao/Real-ESRGAN, a standalone Vulkan program for
    Windows, Linux and macOS: any GPU with a Vulkan driver) or None: --realesrgan, REALESRGAN, PATH"""
    p = c.realesrgan or os.environ.get('REALESRGAN') or shutil.which('realesrgan-ncnn-vulkan')
    if p and os.path.isdir(p):
        p = first(os.path.join(p, 'realesrgan-ncnn-vulkan.exe'), os.path.join(p, 'realesrgan-ncnn-vulkan'))
    return p if p and os.path.isfile(p) else None


def glb_textures(path):
    """{material name: PNG bytes} of a track glb (its embedded images)"""
    import struct
    with open(path, 'rb') as f:
        d = f.read()
    jl = struct.unpack_from('<I', d, 12)[0]
    j = json.loads(d[20:20 + jl])
    base = 20 + jl + 8
    out = {}
    for m in j.get('materials', []):
        t = m.get('pbrMetallicRoughness', {}).get('baseColorTexture')
        if not t:
            continue
        bv = j['bufferViews'][j['images'][j['textures'][t['index']]['source']]['bufferView']]
        o = base + bv.get('byteOffset', 0)
        out[m['name']] = d[o:o + bv['byteLength']]
    return out


def upscale_names(t):
    """the glb materials of track t the step upscales: those data/remastered/<T>.json maps, without the emissive painted
    lights of data/lights/emissive_<T>.json (they keep the game's texture in Remastered anyway)"""
    try:
        with open(os.path.join(DATA, 'remastered', t + '.json'), encoding='utf-8') as f:
            want = list(json.load(f).get('materials', {}))
    except (OSError, ValueError):
        return []
    emis = set()
    try:
        with open(os.path.join(DATA, 'lights', 'emissive_%s.json' % t), encoding='utf-8') as f:
            for e in json.load(f).get('entries', []):
                n = str(e.get('texture', ''))
                emis.add(n if n.startswith(('background/', 'foreground/')) else 'background/' + n)
    except (OSError, ValueError):
        pass
    return [n for n in want if n not in emis]


def upscale_textures(exe, model, textures, d, work):
    """Upscales {name: PNG bytes} x UPSCALE with realesrgan-ncnn-vulkan into folder d (<name with _>.png, map.json,
    .gdignore); textures with transparency are left out. -> the map.
    Seams: every track texture repeats along the road (u) and is laid once across its strip (v), so the picture gets
    UPSCALE_PAD texels of context first, wrapped copies of itself left and right, its mirrored edge rows above and
    below; the result is cut back to the picture. Colour: the models shift brightness and hue a little, so the
    result is put back on the original's colour at coarse scale (the blurred difference between the original and
    the shrunk result is added): only the fine structure is the model's."""
    import io
    import numpy as np
    from PIL import Image
    src = os.path.join(work, 'in')
    dst = os.path.join(work, 'out')
    os.makedirs(src)
    os.makedirs(dst)
    P = UPSCALE_PAD
    imgs = {}
    for name, png in sorted(textures.items()):
        im = Image.open(io.BytesIO(png))
        if im.mode in ('RGBA', 'LA', 'P') and np.asarray(im.convert('RGBA'))[:, :, 3].min() < 255:
            continue                                    # a cut-out texture: not upscaled
        a = np.asarray(im.convert('RGB'))
        a = np.concatenate([a[:, -P:], a, a[:, :P]], axis=1)                      # u: wrapped
        a = np.concatenate([a[P - 1::-1], a, a[:-P - 1:-1]], axis=0)              # v: mirrored
        f = name.replace('/', '_') + '.png'
        Image.fromarray(a).save(os.path.join(src, f))
        imgs[name] = (f, im.convert('RGB'))
    if not imgs:
        raise RuntimeError('no texture to upscale')
    run([exe, '-i', src, '-o', dst, '-n', model, '-s', str(UPSCALE), '-f', 'png',
         '-m', os.path.join(os.path.dirname(os.path.abspath(exe)), 'models')])
    os.makedirs(d, exist_ok=True)
    out = {}
    for name, (f, orig) in imgs.items():
        up = Image.open(os.path.join(dst, f)).convert('RGB')
        w, h = orig.size
        up = up.crop((P * UPSCALE, P * UPSCALE, (P + w) * UPSCALE, (P + h) * UPSCALE))
        small = up.resize((w, h), Image.BOX)
        diff = np.asarray(orig, dtype=np.int16) - np.asarray(small, dtype=np.int16)
        k = np.exp(-0.5 * (np.arange(-4, 5) / 1.5) ** 2)
        k /= k.sum()
        chans = []
        for ch in range(3):         # the difference per channel, blurred (wrapping in u, clamped in v)
            dc = np.pad(diff[:, :, ch].astype(np.float32), ((0, 0), (4, 4)), mode='wrap')
            dc = sum(k[i] * dc[:, i:i + w] for i in range(9))
            dc = np.pad(dc, ((4, 4), (0, 0)), mode='edge')
            dc = sum(k[i] * dc[i:i + h] for i in range(9)).astype(np.float32)
            chans.append(np.asarray(Image.fromarray(dc).resize((w * UPSCALE, h * UPSCALE), Image.BICUBIC)))
        res = np.clip(np.asarray(up, dtype=np.float32) + np.stack(chans, axis=2), 0, 255).astype(np.uint8)
        Image.fromarray(res).save(os.path.join(d, f))
        out[name] = {'file': f, 'size': [w * UPSCALE, h * UPSCALE]}
    m = {'tool': 'realesrgan-ncnn-vulkan', 'model': model, 'scale': UPSCALE, 'pad': UPSCALE_PAD, 'textures': out}
    with open(os.path.join(d, 'map.json'), 'w') as fp:
        json.dump(m, fp, indent=1, sort_keys=True)
    with open(os.path.join(d, '.gdignore'), 'w') as fp:
        fp.write('')
    return m


def sign_board_box(a):
    """uv box [u0, v0, u1, v1] of a sign sprite's board (RGBA array): everything above its post, the post being the
    rows whose opaque run is narrow, above an optional wider foot (as remastered_props.gd sign_parts); None without such a post"""
    import numpy as np
    op = a[:, :, 3] > 127
    h, w = op.shape
    rows = [np.flatnonzero(r) for r in op]
    width = [int(r[-1] - r[0] + 1) if len(r) else 0 for r in rows]
    widest = max(width)
    bottom = h - 1
    while bottom >= 0 and not 0 < width[bottom] <= max(widest // 5, 2):     # (empty rows, a wider foot plate)
        bottom -= 1
    top = bottom
    while top >= 0 and 0 < width[top] <= max(widest // 5, 2):
        top -= 1
    if bottom - top < 4 or top <= 2 or widest < 8:
        return None
    ys = [y for y in range(top + 1) if width[y]]
    x0 = min(int(rows[y][0]) for y in ys)
    x1 = max(int(rows[y][-1]) for y in ys) + 1
    return [x0 / w, ys[0] / h, x1 / w, (top + 1) / h]


def upscale_art_names(t):
    """{glb material: uv box or None (a sign: found in the picture)} of the prop sprites of track t whose artwork the
    Remastered puts on 3D objects (data/remastered/<T>.json "props": signs, the street lamps' banners)"""
    try:
        with open(os.path.join(DATA, 'remastered', t + '.json'), encoding='utf-8') as f:
            props = json.load(f).get('props', {})
    except (OSError, ValueError):
        return {}
    out = {}
    for name, e in props.items():
        if not isinstance(e, dict):
            continue
        if e.get('sign'):
            out[name] = None
        elif isinstance(e.get('lamp'), dict) and e['lamp'].get('banner'):
            out[name] = e['lamp']['banner']
    return out


def upscale_art(exe, model, textures, boxes, d, work):
    """Upscales the artwork of cut-out sprites x UPSCALE into folder d (<name with _>_art.png): the uv box of each
    picture (a sign's board, a banner) is cut out, its transparent texels filled with the colour of the nearest
    opaque ones (the 3D object's own outline cuts the picture, so no transparency is needed and none would survive
    the upscaler cleanly), given UPSCALE_PAD texels of repeated edge, upscaled and cut back. -> {name: entry}"""
    import io
    import numpy as np
    from PIL import Image
    src = os.path.join(work, 'art_in')
    dst = os.path.join(work, 'art_out')
    os.makedirs(src)
    os.makedirs(dst)
    P = UPSCALE_PAD
    jobs = {}
    for name, box in sorted(boxes.items()):
        if name not in textures:
            continue
        a = np.asarray(Image.open(io.BytesIO(textures[name])).convert('RGBA'))
        if box is None:
            box = sign_board_box(a)
        if box is None:
            continue
        h, w = a.shape[:2]
        x0, y0 = int(round(box[0] * w)), int(round(box[1] * h))
        x1, y1 = int(round(box[2] * w)), int(round(box[3] * h))
        c = a[y0:y1, x0:x1].astype(np.float32)
        rgb, known = c[:, :, :3].copy(), c[:, :, 3] > 127
        for _ in range(max(c.shape[:2])):               # grow the opaque colours into the transparent texels
            if known.all():
                break
            acc = np.zeros_like(rgb)
            cnt = np.zeros(known.shape, np.float32)
            for dy, dx in ((0, 1), (0, -1), (1, 0), (-1, 0)):
                k = np.roll(known, (dy, dx), (0, 1))
                v = np.roll(rgb, (dy, dx), (0, 1))
                if dy == 1: k[0] = False
                if dy == -1: k[-1] = False
                if dx == 1: k[:, 0] = False
                if dx == -1: k[:, -1] = False
                acc += v * k[:, :, None]
                cnt += k
            new = (~known) & (cnt > 0)
            rgb[new] = acc[new] / cnt[new][:, None]
            known |= new
        img = np.pad(rgb.astype(np.uint8), ((P, P), (P, P), (0, 0)), mode='edge')
        f = name.replace('/', '_') + '_art.png'
        Image.fromarray(img).save(os.path.join(src, f))
        jobs[name] = (f, [x0 / w, y0 / h, x1 / w, y1 / h], (x1 - x0, y1 - y0))
    if not jobs:
        return {}
    run([exe, '-i', src, '-o', dst, '-n', model, '-s', str(UPSCALE), '-f', 'png',
         '-m', os.path.join(os.path.dirname(os.path.abspath(exe)), 'models')])
    out = {}
    for name, (f, box, (bw, bh)) in jobs.items():
        up = Image.open(os.path.join(dst, f)).convert('RGB')
        up = up.crop((P * UPSCALE, P * UPSCALE, (P + bw) * UPSCALE, (P + bh) * UPSCALE))
        up.save(os.path.join(d, f))
        out[name] = {'file': f, 'box': box, 'size': [bw * UPSCALE, bh * UPSCALE]}
    return out


def units_upscale(c):
    exe = realesrgan(c)
    for t in track_list_out(c):
        glb = os.path.join(c.out, 'tracks', t, t + '.glb')
        want = upscale_names(t)
        if not want:
            continue            # no data/remastered/<T>.json: nothing uses upscaled textures of this track
        ok = exe and os.path.exists(glb)

        def go(st, t=t, glb=glb, want=want):
            tex = glb_textures(glb)
            work = tempfile.mkdtemp(prefix='up-', dir=c.tmp)
            d = os.path.join(st, 'tracks', t, 'upscale')
            m = upscale_textures(exe, c.upscale_model, {n: tex[n] for n in want if n in tex}, d, work)
            art = upscale_art(exe, UPSCALE_ART_MODEL, tex, upscale_art_names(t), d, work)
            if art:                                     # the prop artwork: into the same map
                m['art'] = art
                m['art_model'] = UPSCALE_ART_MODEL
                with open(os.path.join(d, 'map.json'), 'w') as fp:
                    json.dump(m, fp, indent=1, sort_keys=True)
        yield t, 'tracks/%s/upscale/map.json' % t, [glb] if os.path.exists(glb) else [], go if ok else None


def track_list_out(c):
    """the tracks present in --out (the step upscale reads their glb, not the game folder)"""
    ts = sorted(os.path.basename(os.path.dirname(p)) for p in glob.glob(os.path.join(c.out, 'tracks', '*', '*_road.json')))
    return [t for t in ts if c.tracks is None or t in c.tracks]


def analysis_units(c, script, suffix):
    for t in track_list(c):
        src = os.path.join(c.out, 'tracks', t, t + '_road.json')
        yield t, 'analysis/%s_%s' % (t, suffix), [], \
            (lambda st, t=t: tool(c, script, t, '--out', os.path.join(st, 'analysis'), cwd=c.out)) \
            if os.path.exists(src) else None


def units_collision(c):
    return analysis_units(c, 'collision_glb.py', 'collision.glb')


def units_anomalies(c):
    return analysis_units(c, 'track_anomalies.py', 'anomalies.txt')


# name, default?, kind, units, tool, source, output, consumer (ASSETS.md has the same table in prose)
STEPS = [
    ('pbs', True, 'auto', units_pbs, 'pbs.py export', 'CD: SIMDATA/CARSPECS/<CAR>.PBS',
     'cars/<CAR>.json', 'main.gd (car list, physics), every verify script'),
    ('bnk', True, 'auto', units_bnk, 'bnk.py export', 'SIMDATA/SOUNDBNK/<BANK>.BNK',
     'cars/sounds/<BANK>/', 'sound_logic.gd, car_sound.gd, verify/sound_logic.gd, sound_smoke.gd, tunnel_fade.gd'),
    ('dash', True, 'auto', units_dash, 'dash.py export', 'SIMDATA/DASH/<CAR>DH.FSH',
     'cars/dash/<CAR>/', 'cockpit.gd'),
    ('cfm', True, 'auto', units_cfm, 'cfm.py export --no-low', 'SIMDATA/CARFAMS/<CAR>.CFM',
     'cars/model/<CAR>/', 'car_mesh.gd, car_model.gd (prop hit box)'),
    ('hud', True, 'auto', units_hud, 'maskhi.py', 'SIMDATA/MISC/MASKHI.FSH',
     'cars/hud/', 'hud.gd'),
    ('materials', True, 'tracked', units_materials, 'car_materials.py check (when present)',
     'own work (from cars/model/<CAR>/)', 'data/materials/<CAR>.json (in the repo)', 'car_mesh.gd'),
    ('road', True, 'auto', units_road, 'tri.py export', 'SIMDATA/MISC/<T>.TRI',
     'tracks/<T>/<T>_road.json', 'main.gd, track_road.gd, verify scripts'),
    ('horizon', True, 'auto', units_horizon, 'fam.py horizon', 'SIMDATA/ETRACKFM/<T3>_001.FAM',
     'tracks/<T>/<T>_horizon.png/.json', 'main.gd _set_horizon, verify/horizon.gd'),
    ('glb', True, 'auto', units_glb, 'track_glb.py export + overlaps',
     'SIMDATA/MISC/<T>.TRI + SIMDATA/ETRACKFM/<T3>_001.FAM', 'tracks/<T>/<T>.glb + <T>_overlaps.json',
     'main.gd (track model, props), track_overlaps.gd, verify/prop_anim.gd, prop_sprites.gd, terrain_textured.py'),
    ('reflect', True, 'auto', units_reflect, 'tools/track_reflect.py (Reloaded, numpy)',
     'tracks/<T>/<T>.glb + <T>_road.json + <T>_overlaps.json (steps glb, road)', 'tracks/<T>/<T>_reflect.json',
     'track_reflect.gd (main.gd F3 line; the sound reflections), verify/track_reflect.gd'),
    ('anim', True, 'auto', units_anim, 'fam.py anim', 'SIMDATA/MISC/<T>.TRI + ETRACKFM/<T3>_001.FAM',
     'tracks/<T>/<T>_anim.json + _anim_<slot>.png', 'main.gd _collect_prop_anim, verify/prop_anim.gd'),
    ('variants', True, 'auto', units_variants, 'fam.py textures + horizon + anim',
     'SIMDATA/NTRACKFM/<T3>_{T01,R01}.FAM (+ MISC/<T>.TRI)',
     'tracks/<T>/var/<V>/: map.json + textures, <T>_horizon.png/.json, <T>_anim.json + frames',
     'main.gd _apply_variant (Variant selector, --variant), verify/variants.gd'),
    ('collision', False, 'analysis', units_collision, 'collision_glb.py', 'tracks/<T>/<T>_road.json',
     'analysis/<T>_collision.glb', 'Blender / verify/collision_overlay.gd (debugging)'),
    ('anomalies', False, 'analysis', units_anomalies, 'track_anomalies.py', 'tracks/<T>/<T>_road.json',
     'analysis/<T>_anomalies.txt', 'reading (phantom collision, TODO.md)'),
    ('upscale', False, 'optional', units_upscale, 'realesrgan-ncnn-vulkan (not part of the repo)',
     'tracks/<T>/<T>.glb (the textures data/remastered/<T>.json maps)', 'tracks/<T>/upscale/: map.json + textures x4',
     'remastered_material.gd (Remastered, --remastered)'),
]
STEP = {s[0]: s for s in STEPS}


# ---------------------------------------------------------------- running

def run(cmd, cwd=None, env=None):
    p = subprocess.run(cmd, cwd=cwd, env=env, capture_output=True, text=True)
    if p.returncode != 0:
        raise RuntimeError('%s failed (%d):\n%s%s' % (' '.join(cmd), p.returncode, p.stdout[-2000:], p.stderr[-2000:]))
    return p.stdout


def tool(c, script, *args, cwd=None):
    """a toolkit exporter as a script (flat imports: python3 toolkit/nfsse/<tool>.py ...)"""
    return run([sys.executable, os.path.join(TOOLS, script)] + list(args), cwd=cwd)


def install(st, out, force):
    """copy the staged files under out; existing files are kept unless --force. -> (written, kept) relative paths"""
    written, kept = [], []
    for base, _dirs, files in os.walk(st):
        for f in sorted(files):
            s = os.path.join(base, f)
            rel = os.path.relpath(s, st)
            d = os.path.join(out, rel)
            if os.path.exists(d) and not force:
                kept.append(rel)
                continue
            os.makedirs(os.path.dirname(d), exist_ok=True)
            shutil.copyfile(s, d)
            written.append(rel)
    return sorted(written), sorted(kept)


def materials_check(c, car):
    m = os.path.join(DATA, 'materials', car + '.json')
    tool_p = os.path.join(TOOLS, 'car_materials.py')
    if not os.path.exists(m):
        return 'missing', 'no data/materials/%s.json (own work, tracked; see ASSETS.md)' % car
    if not os.path.exists(tool_p):
        return 'present', 'data/materials/%s.json present (toolkit has no car_materials.py to check it)' % car
    model = os.path.join(c.out, 'cars', 'model', car)
    args = ['check', '--no-low', m] + ([model] if os.path.isdir(model) else [])
    try:
        tool(c, 'car_materials.py', *args)
        return 'present', 'data/materials/%s.json checked' % car
    except RuntimeError as e:
        return 'error', str(e).splitlines()[0]


def setup(a):
    c = Ctx()
    game = a.game or os.environ.get('NFSSE_GAME')
    if not game:
        sys.exit('error: pass --game <your NFS SE game folder> (read only; it must hold SIMDATA/)')
    c.game = os.path.abspath(game)
    if not os.path.isdir(os.path.join(c.game, 'SIMDATA')):
        sys.exit('error: no SIMDATA/ in the game folder ' + c.game)
    c.out = os.path.abspath(a.out or GAMEDATA)
    c.force, c.dry, c.german = a.force, a.dry_run, a.german
    c.variants = [x.strip().upper() for x in a.variants.split(',') if x.strip()]
    bad = [x for x in c.variants if x not in VARIANTS]
    if bad:
        sys.exit('error: unknown variant(s) %s; variants: %s' % (', '.join(bad), ', '.join(VARIANTS)))
    c.cars = {x.strip().upper() for x in a.cars.split(',') if x.strip()} if a.cars else None
    c.tracks = {x.strip().upper() for x in a.tracks.split(',') if x.strip()} if a.tracks else None
    c.dash_dir = first(game_path(c, 'GDASH') if c.german else None, game_path(c, 'DASH'), game_path(c, 'GDASH'))
    c.dash_cars = names(os.path.join(c.dash_dir, '*DH.FSH'), 6) if c.dash_dir else []
    c.cd = a.cd or os.environ.get('NFSSE_CD')
    c.realesrgan, c.upscale_model = a.realesrgan, a.upscale_model
    c.carspecs = None
    c.tmp = None
    return c


def prepare_carspecs(c):
    """SIMDATA/CARSPECS from the CD: a folder (mounted CD or copy) or an ISO (extracted with bsdtar)"""
    if c.cd:
        if os.path.isdir(c.cd):
            c.carspecs = first(os.path.join(c.cd, 'SIMDATA', 'CARSPECS'))
        elif os.path.isfile(c.cd):
            # Windows' own tar is bsdtar and reads ISOs; in Git Bash 'tar' is GNU tar, which does not
            win_tar = os.path.join(os.environ.get('SystemRoot', r'C:\Windows'), 'System32', 'tar.exe')
            bsdtar = (shutil.which('bsdtar') or (win_tar if os.name == 'nt' and os.path.isfile(win_tar) else None)
                      or shutil.which('tar'))
            dst = os.path.join(c.tmp, 'cd')
            os.makedirs(dst)
            run([bsdtar, '-xf', c.cd, '-C', dst, 'SIMDATA/CARSPECS'])
            c.carspecs = first(os.path.join(dst, 'SIMDATA', 'CARSPECS'))
        if not c.carspecs:
            sys.exit('error: no SIMDATA/CARSPECS in ' + c.cd)
    else:
        c.carspecs = first(game_path(c, 'CARSPECS'))


def list_steps(c, steps):
    print('game = %s\nout  = %s\n' % (c.game, c.out))
    for name in steps:
        n, default, kind, units, toolname, source, output, consumer = STEP[name]
        us = list(units(c))
        have = sum(1 for u in us if u[1] and os.path.exists(os.path.join(c.out, u[1])))
        if name == 'materials':
            have = sum(1 for u in us if os.path.exists(os.path.join(DATA, 'materials', u[0] + '.json')))
        print('%-10s %-8s %s%s' % (n, kind, '' if default else '(only with --only) ', toolname))
        print('           from %s\n           to   %s\n           for  %s' % (source, output, consumer))
        print('           units %d, present %d: %s\n' % (len(us), have, ' '.join(u[0] for u in us)))


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split('\n')[0],
                                 formatter_class=argparse.RawDescriptionHelpFormatter, epilog='See ASSETS.md.')
    ap.add_argument('--game')
    ap.add_argument('--out')
    ap.add_argument('--only')
    ap.add_argument('--cars')
    ap.add_argument('--tracks')
    ap.add_argument('--list', action='store_true')
    ap.add_argument('--force', action='store_true')
    ap.add_argument('--dry-run', action='store_true')
    ap.add_argument('--cd')
    ap.add_argument('--variants', default='T,R')
    ap.add_argument('--german', action='store_true')
    ap.add_argument('--realesrgan')
    ap.add_argument('--upscale-model', default=UPSCALE_MODEL)
    a = ap.parse_args(argv)
    c = setup(a)
    if a.only:
        steps = [s.strip() for s in a.only.split(',') if s.strip()]
        bad = [s for s in steps if s not in STEP]
        if bad:
            sys.exit('error: unknown step(s) %s; steps: %s' % (', '.join(bad), ', '.join(STEP)))
        steps = [s[0] for s in STEPS if s[0] in steps]        # fixed order
    else:
        steps = [s[0] for s in STEPS if s[1]]
    c.tmp = tempfile.mkdtemp(prefix='nfsse-build-')
    try:
        if 'pbs' in steps:
            prepare_carspecs(c)
        if a.list:
            list_steps(c, steps)
            return 0
        return build(c, steps)
    finally:
        shutil.rmtree(c.tmp, ignore_errors=True)


def build(c, steps):
    mpath = os.path.join(c.out, MANIFEST)
    man = {'format': MANIFEST_FORMAT, 'units': {}}
    if os.path.exists(mpath):
        try:
            with open(mpath) as f:
                old = json.load(f)
            if old.get('format') == MANIFEST_FORMAT:
                man = old
        except (OSError, ValueError):
            pass
    tk = git_rev(TOOLKIT)
    now = datetime.datetime.now().astimezone().isoformat(timespec='seconds')
    man.update(game=c.game, last_run=now, toolkit_commit=tk, python=sys.version.split()[0])
    print('game %s -> %s%s%s' % (c.game, c.out, ' (dry run)' if c.dry else '', ' (force)' if c.force else ''))
    print('toolkit %s\n' % tk)
    tally = {}            # step -> {status: count}
    errors = 0
    for name in steps:
        n, default, kind, units, toolname, source, output, consumer = STEP[name]
        t = tally.setdefault(name, {})
        print('== %s (%s)' % (name, toolname))
        for unit, marker, srcs, runner in units(c):
            key = '%s/%s' % (name, unit)
            if kind == 'tracked':
                status, msg = materials_check(c, unit)
                t[status] = t.get(status, 0) + 1
                print('  %-9s %s' % (unit, msg))
                if status == 'error':
                    errors += 1
                continue
            dst = os.path.join(c.out, marker)
            if os.path.exists(dst) and not c.force:
                t['exists'] = t.get('exists', 0) + 1
                print('  %-9s skip (exists) %s' % (unit, marker))
                continue
            if runner is None:
                t['manual'] = t.get('manual', 0) + 1
                if name == 'pbs':
                    msg = ('MANUAL: the PBS files are on the CD only: pass --cd <NFSSE.iso or CD folder> '
                           '(or NFSSE_CD), or put SIMDATA/CARSPECS into the game folder')
                elif kind == 'analysis':
                    msg = 'needs tracks/%s/%s_road.json in --out first (step road)' % (unit, unit)
                elif name == 'upscale':
                    msg = ('MANUAL: needs tracks/%s/%s.glb in --out and the program realesrgan-ncnn-vulkan '
                           '(--realesrgan, REALESRGAN or PATH; see ASSETS.md)' % (unit, unit))
                else:
                    msg = 'MANUAL: no source found (%s)' % source
                print('  %-9s %s' % (unit, msg))
                continue
            if c.dry:
                t['would build'] = t.get('would build', 0) + 1
                print('  %-9s would build %s' % (unit, marker))
                continue
            st = os.path.join(c.tmp, 'stage', name, unit)
            os.makedirs(st)
            try:
                runner(st)
                written, kept = install(st, c.out, c.force)
            except (RuntimeError, OSError) as e:
                errors += 1
                t['error'] = t.get('error', 0) + 1
                print('  %-9s ERROR %s' % (unit, e))
                continue
            finally:
                shutil.rmtree(st, ignore_errors=True)
            t['built'] = t.get('built', 0) + 1
            entry = {'step': name, 'unit': unit, 'date': now, 'tool': toolname, 'toolkit_commit': tk,
                     'sources': [src_info(c, s) for s in srcs if s], 'outputs': written}
            if kept:
                entry['kept_existing'] = kept
            if name == 'pbs' and c.cd:
                entry['cd'] = c.cd
            man['units'][key] = entry
            print('  %-9s built %s (%d files%s)' % (unit, marker, len(written),
                                                    ', %d existing kept' % len(kept) if kept else ''))
    if not c.dry:
        # the place for the own car models (car_glb.gd reads them itself: keep the editor from importing them)
        own = os.path.join(c.out, 'cars', 'reloaded')
        os.makedirs(own, exist_ok=True)
        open(os.path.join(own, '.gdignore'), 'a').close()
        with open(mpath, 'w') as f:
            json.dump(man, f, indent=1, sort_keys=True)
    return selfcheck(c, steps, tally, errors)


def selfcheck(c, steps, tally, errors):
    print('\n== self-check (%s)' % c.out)
    manual = 0
    for name in steps:
        kind = STEP[name][2]
        us = list(STEP[name][3](c))
        if kind == 'tracked':
            have = sum(1 for u in us if os.path.exists(os.path.join(DATA, 'materials', u[0] + '.json')))
            state = 'ok' if have == len(us) else 'INCOMPLETE (own work, see ASSETS.md)'
        else:
            miss = [u for u in us if not os.path.exists(os.path.join(c.out, u[1]))]
            have = len(us) - len(miss)
            if not miss:
                state = 'ok'
            elif kind == 'auto' and all(u[3] is None for u in miss):
                state = 'MANUAL (%d missing)' % len(miss)
                manual += len(miss)
            elif kind in ('analysis', 'optional'):
                state = 'optional'
            else:
                state = 'MISSING %d' % (len(us) - have)
        counts = ', '.join('%s %d' % kv for kv in sorted(tally.get(name, {}).items()))
        print('  %-10s %3d / %-3d %-40s %s' % (name, have, len(us), state, ('this run: ' + counts) if counts else ''))
    if manual:
        print('\n  MANUAL steps are not errors: provide the missing input or do the step by hand as printed above.')
    if c.out == GAMEDATA and not c.dry:
        print('\n  Godot extracts the glb textures into gamedata/tracks/<T>/<T>_<name>.png on the next import '
              '(open the editor or run Godot --headless --path . --import).')
    print('\n%s' % ('ERRORS: %d' % errors if errors else 'done'))
    return 1 if errors else 0


if __name__ == '__main__':
    sys.exit(main())
