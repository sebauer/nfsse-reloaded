#!/usr/bin/env python3
"""Rebuild every asset NFSSE Reloaded derives from the original game data (cars/, tracks/), in a fixed order.

What each step makes, from which original file and for whom: ASSETS.md. The steps call the exporters of the toolkit
(toolkit/nfsse/<tool>.py, run as scripts) and, for the track models, AndyGura's tailslab app plus Blender.

    python3 build_assets.py --game <game folder> [options]        (from the repository root; Windows: python)

  --game DIR         the NFS SE game folder, read only; it must hold SIMDATA/ (or NFSSE_GAME)
  --out DIR          output root (default: the repository root, i.e. its cars/ and tracks/)
  --only S,S,...     only these steps (see --list); default: all default steps
  --cars C,C,...     only these cars (pbs, bnk, dash, cfm, materials); e.g. DVIPER,CZR1
  --tracks T,T,...   only these tracks (road, horizon, glb, anim, variants, collision, anomalies); e.g. AL1,TR7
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
  --converter EXE    the tailslab app for the track glb (or NFS_CONVERTER): the .exe (setup or portable) on
                     Windows, TailsLab.app (or the executable inside it) on macOS. Default: /Applications/TailsLab.app,
                     Program Files\\TailsLab\\tailslab-*.exe, else `tailslab` on PATH
  --blender EXE      Blender 4+ (or BLENDER; default: `blender` on PATH, else /Applications/Blender.app,
                     else the newest Program Files\\Blender Foundation\\Blender *\\blender.exe)

Python 3.9+ with numpy and Pillow (toolkit/requirements.txt). Writes <out>/build_manifest.json (ignored by git):
per unit the step, the source files (size, sha256), the tool and the toolkit commit, the date and the outputs.
Without the converter or Blender the glb step reports MANUAL with the exact steps; everything else still runs.
"""
import argparse
import datetime
import glob
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.abspath(__file__))
TOOLKIT = os.path.join(ROOT, 'toolkit')
TOOLS = os.path.join(TOOLKIT, 'nfsse')
MANIFEST = 'build_manifest.json'
MANIFEST_FORMAT = 'nfsse-reloaded-build-manifest/1'

# player car -> its sound bank (car_sound.gd CAR_BANK) and the collision banks of a race (COLL_BANK, COLL_BANK_TR7)
CAR_BANK = {'TSUPRA': 'SUPRA_SW', 'LDIABL': 'DIABLOSW', 'P911': '911_SW', 'CZR1': 'ZR1_SW', 'F512TR': 'TR512_SW',
            'DVIPER': 'VIPERSW', 'ANSX': 'NSX_SW', 'MRX7': 'RX7_SW', 'TRAFFC': 'TRAFFC'}
COLL_BANKS = ('COLLSWWT', 'COLLSWMT')

# Blender side of the glb step: the converter's OBJ with Forward X / Up Z, exported as glTF binary with the
# exporter's defaults (textures embedded). This is the manual recipe from docs/PORT_STATUS.md "Tracks"; it reproduces the existing glb files.
BLENDER_SCRIPT = '''import bpy, sys
a = sys.argv[sys.argv.index('--') + 1:]
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.wm.obj_import(filepath=a[0], forward_axis='X', up_axis='Z')
bpy.ops.export_scene.gltf(filepath=a[1], export_format='GLB')
'''
# tailslab 0.1.4 conversion settings ([Conversion] of ~/nfs-resources-converter-settings.ini; the environment
# overrides it): one OBJ with the props, no chunks, no .blend (Blender runs separately), no gg-web-engine export,
# spherical sky texture, images without extra files (positions, palettes, mipmaps, texts), LOD 0 only.
# The collision helpers of the converter 28381ed (maps__save_*_collisions) are gone in tailslab.
CONVERTER_ENV = {'NFS_RESOURCES_CONVERTER_CONVERSION_' + k.upper(): v for k, v in {
    'images__save_image_positions': 'false',
    'images__save_palettes': 'false',
    'images__save_mipmaps': 'false',
    'images__save_embedded_palette': 'false',
    'images__save_texts': 'false',
    'maps__save_as_chunked': 'false',
    'maps__tnfs_chunks_per_file': '1',
    'maps__save_spherical_skybox_texture': 'true',
    'maps__add_props_to_obj': 'true',
    'maps__save_all_lods': 'false',
    'geometry__save_obj': 'true',
    'geometry__save_blend': 'false',
    'geometry__export_to_gg_web_engine': 'false',
}.items()}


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
    for car in names(game_path(c, 'CARFAMS', '*.CFM'), 4):
        if c.cars and car not in c.cars:
            continue
        src = game_path(c, 'CARFAMS', car + '.CFM')
        yield car, 'cars/model/%s/%s.json' % (car, car), [src], \
            (lambda st, car=car: tool(c, 'cfm.py', 'export', game_path(c, 'CARFAMS'),
                                      os.path.join(st, 'cars', 'model'), car))


def units_hud(c):
    src = game_path(c, 'MISC', 'MASKHIG.FSH' if c.german else 'MASKHI.FSH')
    yield 'HUD', 'cars/hud/hud.json', [src], \
        (lambda st: tool(c, 'maskhi.py', src, os.path.join(st, 'cars', 'hud')))


def units_materials(c):
    # car material maps: own work, tracked in the repo (materials/<CAR>.json), never generated here; checked only
    for car in c.dash_cars:
        if c.cars and car not in c.cars:
            continue
        yield car, None, [], None


def units_crash(c):
    for car in c.dash_cars:
        if c.cars and car not in c.cars:
            continue
        pdn = game_path(c, 'CARFAMS', car + '.PDN')
        yield car, None, [pdn] if os.path.exists(pdn) else [], None


def track_list(c):
    return [t for t in names(game_path(c, 'MISC', '*.TRI'), 4) if not c.tracks or t in c.tracks]


def units_road(c):
    for t in track_list(c):
        src = game_path(c, 'MISC', t + '.TRI')
        yield t, 'tracks/%s/%s_road.json' % (t, t), [src], \
            (lambda st, t=t, src=src: tool(c, 'tri.py', 'export', src,
                                           os.path.join(st, 'tracks', t, t + '_road.json')))


def default_fam(c, t):
    """the standard texture family 001, the one the converter's glb is made from. AL22 (the AL2 variant) uses AL2's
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


def glb_ready(c):
    """None if tailslab and Blender are usable, else the reason"""
    if not c.converter:
        return 'no tailslab (--converter / NFS_CONVERTER)'
    if not os.path.isfile(c.converter):
        return 'tailslab not found: ' + c.converter
    if not c.blender:
        return 'no Blender (--blender / BLENDER)'
    return None


def units_glb(c):
    for t in track_list(c):
        tri_p = game_path(c, 'MISC', t + '.TRI')
        fam = game_path(c, 'ETRACKFM', '%s_001.FAM' % t[:3])
        ok = glb_ready(c) is None
        yield t, 'tracks/%s/%s.glb' % (t, t), [tri_p, fam], \
            (lambda st, t=t, tri_p=tri_p, fam=fam: run_glb(c, t, tri_p, fam, st)) if ok else None


def converter_cmd(c):
    """tailslab's command line, run in the scratch folder that holds in/ (relative paths: no drive letters)"""
    return [c.converter, 'convert', 'in', '--out', 'out']


def run_glb(c, t, tri_p, fam, st):
    # tailslab resolves the FAM relative to the TRI (SIMDATA/ETRACKFM/<T3>_001.FAM): mirror that layout. terrain.mtl
    # takes the textures from the FAM's export (../../ETRACKFM/<T3>_001.FAM/), so both are converted
    work = os.path.join(st, '_conv')
    for sub, p in (('MISC', tri_p), ('ETRACKFM', fam)):
        os.makedirs(os.path.join(work, 'in', 'SIMDATA', sub), exist_ok=True)
        shutil.copy2(p, os.path.join(work, 'in', 'SIMDATA', sub))
    run(converter_cmd(c), cwd=work, env=dict(os.environ, **CONVERTER_ENV))
    obj = os.path.join(work, 'out', 'SIMDATA', 'MISC', os.path.basename(tri_p), 'map.obj')
    if not os.path.exists(obj):
        # tailslab exits 0 when a file fails: its reason is in skipped.txt (and ~/nfs-resources-converter-logs.log)
        sk = os.path.join(work, 'out', 'SIMDATA', 'MISC', 'skipped.txt')
        why = open(sk).read()[-2000:] if os.path.exists(sk) else 'see ~/nfs-resources-converter-logs.log'
        raise RuntimeError('tailslab wrote no %s:\n%s' % (obj, why))
    script = os.path.join(work, 'obj2glb.py')
    with open(script, 'w') as f:
        f.write(BLENDER_SCRIPT)
    dst = os.path.join(st, 'tracks', t, t + '.glb')
    os.makedirs(os.path.dirname(dst))
    run([c.blender, '-b', '--factory-startup', '-P', script, '--', obj, dst], cwd=os.path.dirname(obj))
    shutil.rmtree(work)
    if not os.path.exists(dst):
        raise RuntimeError('Blender wrote no ' + dst)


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
     'cars/sounds/<BANK>/', 'car_sound.gd, verify/emu/sound.py, sound_smoke.gd, tunnel_fade.gd'),
    ('dash', True, 'auto', units_dash, 'dash.py export', 'SIMDATA/DASH/<CAR>DH.FSH',
     'cars/dash/<CAR>/', 'cockpit.gd'),
    ('cfm', True, 'auto', units_cfm, 'cfm.py export', 'SIMDATA/CARFAMS/<CAR>.CFM',
     'cars/model/<CAR>/', 'car_mesh.gd, car_model.gd (prop hit box)'),
    ('hud', True, 'auto', units_hud, 'maskhi.py', 'SIMDATA/MISC/MASKHI.FSH',
     'cars/hud/', 'hud.gd'),
    ('materials', True, 'tracked', units_materials, 'car_materials.py check (when present)',
     'own work (from cars/model/<CAR>/)', 'materials/<CAR>.json (in the repo)', 'car_mesh.gd'),
    ('crash', True, 'gap', units_crash, 'none (no PDN exporter yet)', 'SIMDATA/CARFAMS/<CAR>.PDN',
     '"crash" entry of cars/<CAR>.json', 'car_model.gd _crash_setup'),
    ('road', True, 'auto', units_road, 'tri.py export', 'SIMDATA/MISC/<T>.TRI',
     'tracks/<T>/<T>_road.json', 'main.gd, track_road.gd, verify scripts'),
    ('horizon', True, 'auto', units_horizon, 'fam.py horizon', 'SIMDATA/ETRACKFM/<T3>_001.FAM',
     'tracks/<T>/<T>_horizon.png/.json', 'main.gd _set_horizon, verify/horizon.gd'),
    ('glb', True, 'external', units_glb, 'tailslab + Blender',
     'SIMDATA/MISC/<T>.TRI + SIMDATA/ETRACKFM/<T3>_001.FAM', 'tracks/<T>/<T>.glb',
     'main.gd (track model, props), verify/prop_anim.gd, prop_sprites.gd, collision_overlay.gd'),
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
    m = os.path.join(ROOT, 'materials', car + '.json')
    tool_p = os.path.join(TOOLS, 'car_materials.py')
    if not os.path.exists(m):
        return 'missing', 'no materials/%s.json (own work, tracked; see ASSETS.md)' % car
    if not os.path.exists(tool_p):
        return 'present', 'materials/%s.json present (toolkit has no car_materials.py to check it)' % car
    model = os.path.join(c.out, 'cars', 'model', car)
    args = ['check', m] + ([model] if os.path.isdir(model) else [])
    try:
        tool(c, 'car_materials.py', *args)
        return 'present', 'materials/%s.json checked' % car
    except RuntimeError as e:
        return 'error', str(e).splitlines()[0]


def manual_glb(c):
    return ('MANUAL (%s). Per track <T> (texture family <T3> = first three letters, AL22 -> AL2):\n'
            '    1) tailslab app (github.com/AndyGura/tailslab/releases): convert a folder <dir> holding\n'
            '       SIMDATA/MISC/<T>.TRI and SIMDATA/ETRACKFM/<T3>_001.FAM to <conv>, on the command line\n'
            '       <tailslab executable> convert <dir> --out <conv>, or in its GUI converter (settings: no chunks,\n'
            '       props in the OBJ, OBJ on; .blend and gg-web-engine export may stay off)\n'
            '    2) Blender 4+: File > Import > Wavefront (.obj) <conv>/SIMDATA/MISC/<T>.TRI/map.obj, Forward X, Up Z;\n'
            '       File > Export > glTF 2.0, format glTF Binary, default options (textures embedded) -> tracks/<T>/<T>.glb\n'
            '    Automated: pass --converter <tailslab app> and --blender <exe> (or NFS_CONVERTER / BLENDER).'
            % glb_ready(c))


def abs_if_path(p):
    """a relative executable path absolute: the tools run with cwd = a scratch folder"""
    return os.path.abspath(p) if p and (os.sep in p or '/' in p) else p


def newest(found):
    """the path with the highest version numbers in its file name"""
    return max(found, key=lambda f: [int(x) for x in re.findall(r'\d+', os.path.basename(f))]) if found else None


def app_exe(p):
    """a macOS .app bundle -> its executable (Info.plist CFBundleExecutable); anything else unchanged"""
    if p and p.rstrip('/\\').endswith('.app') and os.path.isdir(p):
        import plistlib
        try:
            with open(os.path.join(p, 'Contents', 'Info.plist'), 'rb') as f:
                return os.path.join(p, 'Contents', 'MacOS', plistlib.load(f)['CFBundleExecutable'])
        except (OSError, KeyError, ValueError):
            return newest(glob.glob(os.path.join(p, 'Contents', 'MacOS', 'tailslab*'))) or p
    return p


def default_tailslab():
    """the installed tailslab: macOS /Applications, Windows the setup's {pf}\\TailsLab, else PATH"""
    pf = os.environ.get('ProgramFiles', r'C:\Program Files')
    return first('/Applications/TailsLab.app', os.path.expanduser('~/Applications/TailsLab.app')) or \
        newest(glob.glob(os.path.join(pf, 'TailsLab', 'tailslab-*.exe'))) or shutil.which('tailslab')


def tailslab_version(exe):
    """the version in the executable's name (tailslab-0.1.4, tailslab-windows-portable-0.1.4.exe), else None"""
    m = re.search(r'(\d+(?:\.\d+)+)', os.path.basename(exe or ''))
    return m.group(1) if m else None


def windows_blender():
    """the newest Blender under Program Files (the installer does not put it on PATH)"""
    found = glob.glob(os.path.join(os.environ.get('ProgramFiles', r'C:\Program Files'),
                                   'Blender Foundation', 'Blender *', 'blender.exe'))
    return max(found, key=lambda f: [int(x) for x in re.findall(r'\d+', os.path.basename(os.path.dirname(f)))]) \
        if found else None


def setup(a):
    c = Ctx()
    game = a.game or os.environ.get('NFSSE_GAME')
    if not game:
        sys.exit('error: pass --game <your NFS SE game folder> (read only; it must hold SIMDATA/)')
    c.game = os.path.abspath(game)
    if not os.path.isdir(os.path.join(c.game, 'SIMDATA')):
        sys.exit('error: no SIMDATA/ in the game folder ' + c.game)
    c.out = os.path.abspath(a.out or ROOT)
    c.force, c.dry, c.german = a.force, a.dry_run, a.german
    c.variants = [x.strip().upper() for x in a.variants.split(',') if x.strip()]
    bad = [x for x in c.variants if x not in VARIANTS]
    if bad:
        sys.exit('error: unknown variant(s) %s; variants: %s' % (', '.join(bad), ', '.join(VARIANTS)))
    c.cars = {x.strip().upper() for x in a.cars.split(',') if x.strip()} if a.cars else None
    c.tracks = {x.strip().upper() for x in a.tracks.split(',') if x.strip()} if a.tracks else None
    c.dash_dir = first(game_path(c, 'GDASH') if c.german else None, game_path(c, 'DASH'), game_path(c, 'GDASH'))
    c.dash_cars = names(os.path.join(c.dash_dir, '*DH.FSH'), 6) if c.dash_dir else []
    conv = a.converter or os.environ.get('NFS_CONVERTER') or default_tailslab()
    # absolute (it runs in a scratch folder), also a bare name in the current folder; else a name on PATH
    c.converter = app_exe(os.path.abspath(conv) if conv and os.path.exists(conv) else
                          shutil.which(conv) or abs_if_path(conv) if conv else None)
    c.blender = abs_if_path(a.blender or os.environ.get('BLENDER') or shutil.which('blender') or
                            first('/Applications/Blender.app/Contents/MacOS/Blender') or windows_blender())
    c.cd = a.cd or os.environ.get('NFSSE_CD')
    c.carspecs = None
    c.tmp = None
    return c


def prepare_carspecs(c):
    """SIMDATA/CARSPECS from the CD: a folder (mounted CD or copy) or an ISO (extracted with bsdtar)"""
    if c.cd:
        if os.path.isdir(c.cd):
            c.carspecs = first(os.path.join(c.cd, 'SIMDATA', 'CARSPECS'))
        elif os.path.isfile(c.cd):
            bsdtar = shutil.which('bsdtar') or shutil.which('tar')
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
            have = sum(1 for u in us if os.path.exists(os.path.join(ROOT, 'materials', u[0] + '.json')))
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
    ap.add_argument('--converter')
    ap.add_argument('--blender')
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
    conv = tailslab_version(c.converter) if c.converter and not glb_ready(c) else None
    now = datetime.datetime.now().astimezone().isoformat(timespec='seconds')
    man.update(game=c.game, last_run=now, toolkit_commit=tk, python=sys.version.split()[0])
    print('game %s -> %s%s%s' % (c.game, c.out, ' (dry run)' if c.dry else '', ' (force)' if c.force else ''))
    print('toolkit %s\n' % tk)
    tally = {}            # step -> {status: count}
    notes = []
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
            if kind == 'gap':
                t['gap'] = t.get('gap', 0) + 1
                print('  %-9s GAP: no exporter for %s; car_model.gd falls back to the model box, mass 1, inertia 2'
                      % (unit, srcs[0].split(os.sep)[-1] if srcs else unit + '.PDN'))
                continue
            dst = os.path.join(c.out, marker)
            if os.path.exists(dst) and not c.force:
                t['exists'] = t.get('exists', 0) + 1
                print('  %-9s skip (exists) %s' % (unit, marker))
                continue
            if runner is None:
                t['manual'] = t.get('manual', 0) + 1
                if name == 'glb':
                    print('  %-9s MANUAL: %s' % (unit, marker))
                    if manual_glb(c) not in notes:
                        notes.append(manual_glb(c))
                    continue
                if name == 'pbs':
                    msg = ('MANUAL: the PBS files are on the CD only: pass --cd <NFSSE.iso or CD folder> '
                           '(or NFSSE_CD), or put SIMDATA/CARSPECS into the game folder')
                elif kind == 'analysis':
                    msg = 'needs tracks/%s/%s_road.json in --out first (step road)' % (unit, unit)
                else:
                    msg = 'MANUAL: no source found (%s)' % source
                print('  %-9s %s' % (unit, msg))
                continue
            if c.dry:
                t['would build'] = t.get('would build', 0) + 1
                print('  %-9s would build %s' % (unit, marker))
                if name == 'glb':
                    print('            tailslab: %s   (in <scratch>)' % ' '.join(converter_cmd(c)))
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
            if name == 'glb':
                entry.update(converter=c.converter, converter_version=conv, blender=c.blender)
            if name == 'pbs' and c.cd:
                entry['cd'] = c.cd
            man['units'][key] = entry
            print('  %-9s built %s (%d files%s)' % (unit, marker, len(written),
                                                    ', %d existing kept' % len(kept) if kept else ''))
        for msg in notes:
            print('  ' + msg)
        notes = []
    if not c.dry:
        os.makedirs(c.out, exist_ok=True)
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
            have = sum(1 for u in us if os.path.exists(os.path.join(ROOT, 'materials', u[0] + '.json')))
            state = 'ok' if have == len(us) else 'INCOMPLETE (own work, see ASSETS.md)'
        elif kind == 'gap':
            have, state = 0, 'GAP (no exporter; fallback values in car_model.gd)'
        else:
            miss = [u for u in us if not os.path.exists(os.path.join(c.out, u[1]))]
            have = len(us) - len(miss)
            if not miss:
                state = 'ok'
            elif kind == 'external' or (kind == 'auto' and all(u[3] is None for u in miss)):
                state = 'MANUAL (%d missing)' % len(miss)
                manual += len(miss)
            elif kind == 'analysis':
                state = 'optional'
            else:
                state = 'MISSING %d' % (len(us) - have)
        counts = ', '.join('%s %d' % kv for kv in sorted(tally.get(name, {}).items()))
        print('  %-10s %3d / %-3d %-40s %s' % (name, have, len(us), state, ('this run: ' + counts) if counts else ''))
    if manual:
        print('\n  MANUAL steps are not errors: provide the missing input or do the step by hand as printed above.')
    if c.out == ROOT and not c.dry:
        print('\n  Godot extracts the glb textures into tracks/<T>/<T>_<name>.png on the next import '
              '(open the editor or run Godot --headless --path . --import).')
    print('\n%s' % ('ERRORS: %d' % errors if errors else 'done'))
    return 1 if errors else 0


if __name__ == '__main__':
    sys.exit(main())
