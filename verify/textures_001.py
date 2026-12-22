#!/usr/bin/env python3
"""The variant texture export reproduces the track models: toolkit `fam.py textures` of ETRACKFM/<T3>_001.FAM must give
exactly the textures embedded in gamedata/tracks/<T>/<T>.glb (pixel-identical RGB where opaque, the same alpha mask and size,
every glb material found), so that a T01 / R01 variant exported the same way replaces them like for like (main.gd
_apply_variant). Known exception: TR2 background/0/ga00, whose attached palette in 001 is broken; the converter took
the listed !pal (the variants' ga00 are fine either way; toolkit docs/FORMATS.md "Track texture families").

    NFSSE_GAME=<game folder> python3 verify/textures_001.py [T ...]      (from the repository root; numpy, Pillow)
"""
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, 'toolkit', 'nfsse'))
import fam  # noqa: E402

KNOWN = {('TR2', 'background/0/ga00')}


def main(argv):
    game = os.environ.get('NFSSE_GAME')
    if not game:
        sys.exit('set NFSSE_GAME to the game folder (read only)')
    tdir = os.path.join(ROOT, 'gamedata', 'tracks')
    tracks = argv or sorted(t for t in os.listdir(tdir) if os.path.exists(os.path.join(tdir, t, t + '.glb')))
    ok = True
    for t in tracks:
        fp = os.path.join(game, 'SIMDATA', 'ETRACKFM', '%s_001.FAM' % t[:3])
        if not os.path.exists(fp):
            fp = os.path.join(game, 'SIMDATA', 'GTRACKFM', '%s_001.FAM' % t[:3])
        r = fam.textures_check(fp, os.path.join(tdir, t, t + '.glb'))
        differ = [d for d in r['differ'] if (t, d[0]) not in KNOWN]
        known = [d[0] for d in r['differ'] if (t, d[0]) in KNOWN]
        bad = differ or r['alpha'] or r['size'] or r['missing']
        ok = ok and not bad
        print('%-5s %3d materials: %3d identical%s%s' % (t, r['glb'], len(r['same']),
              ', known: ' + ' '.join(known) if known else '', '' if not bad else '  BAD differ %s alpha %s size %s missing %s'
              % (differ[:3], r['alpha'][:3], r['size'][:3], r['missing'][:3])))
    print('textures_001: %s (%d tracks)' % ('PASS' if ok and tracks else 'FAIL', len(tracks)))
    return 0 if ok and tracks else 1


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
