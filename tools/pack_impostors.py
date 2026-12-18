#!/usr/bin/env python3
"""Packs the views tools/bake_impostors.gd rendered of a plant model into its view atlas (the modern look's
octahedral impostors: modern_props.gd OCTA_SHADER, docs/GRAPHICS.md "Octahedral impostors"). Called by the bake;
Python 3.9+ with numpy and Pillow.

    python3 tools/pack_impostors.py <bake folder>

<bake folder> holds meta.json (grid, frame, super, plain, centre, radius, k, out) and per view <i> three raw pictures
(half floats, RGBA, linear; the colour multiplied by the coverage, as the renderer's multisample resolve gives it,
or with "plain" drawn without multisampling at the view's own size):
a_<i>.raw (albedo, coverage), n_<i>.raw (normal * 0.5 + 0.5), d_<i>.raw (depth, leaf, roughness). Writes
  <out>_a.webp  colour (sRGB) + coverage as alpha
  <out>_n.webp  the normal (model space, * 0.5 + 0.5) + the depth as alpha
  <out>_m.webp  leaf (red), roughness (green); half size
  <out>.json    grid, frame, centre, radius, k, and "alpha": the alpha threshold per mip level
and their .import files where missing (VRAM compression, mipmaps), then deletes the raw pictures. WebP, lossy at
QUALITY with the alpha exact and the colour under transparent texels kept (as PNG the four atlases were 35 MB,
most of it the normals' grain; Godot compresses them again for the graphics card anyway).
  - Each view is shrunk by `super` (a box filter over the coverage-weighted numbers) and divided by its coverage.
  - Where a view shows nothing, colour, normal and data are filled in from what is around (push-pull, per view),
    so no mip level and no filter mixes black into the crown's edge. A view is a power of two wide and sits on
    the atlas' grid, so the mip levels never mix two views either.
  - The alpha threshold per mip level: the crown of the model covers `coverage` of the picture (the mean alpha: a
    leaf smaller than a texel counts by its share). A threshold cuts a filtered alpha to full or nothing; per mip
    level it is the value at which exactly that share of the texels is left, so the card is as full as the model at
    every distance (the smaller levels average the alpha down: one fixed threshold thins the crown out).
"""
import json
import os
import sys

import numpy as np
from PIL import Image

LEVELS = 8
QUALITY = 92

IMPORT = """[remap]

importer="texture"
type="CompressedTexture2D"

[params]

compress/mode=2
compress/high_quality=%s
compress/lossy_quality=0.7
compress/uastc_level=0
compress/rdo_quality_loss=0.0
compress/hdr_compression=1
compress/normal_map=2
compress/channel_pack=0
mipmaps/generate=true
mipmaps/limit=-1
roughness/mode=0
roughness/src_normal=""
process/channel_remap/red=0
process/channel_remap/green=1
process/channel_remap/blue=2
process/channel_remap/alpha=3
process/fix_alpha_border=false
process/premult_alpha=false
process/normal_map_invert_y=false
process/hdr_as_srgb=false
process/hdr_clamp_exposure=false
process/size_limit=0
detect_3d/compress_to=0
"""


def pull_push(val, w):
    """`val` (..., h, w, c) with the texels of weight 0 (`w`: ..., h, w) filled in from the weighted ones around
    them (the mean over the smallest cell of the mip pyramid that holds any)"""
    v = val * w[..., None]
    pyr = [(v, w)]
    while v.shape[-2] > 1:
        s = v.shape
        v = v.reshape(s[:-3] + (s[-3] // 2, 2, s[-2] // 2, 2, s[-1])).sum((-4, -2))
        w = w.reshape(s[:-3] + (s[-3] // 2, 2, s[-2] // 2, 2)).sum((-3, -1))
        pyr.append((v, w))
    v, w = pyr[-1]
    cur = v / np.maximum(w, 1e-9)[..., None]
    for v, w in reversed(pyr[:-1]):
        up = np.repeat(np.repeat(cur, 2, -3), 2, -2)
        pad = np.pad(up, [(0, 0)] * (up.ndim - 3) + [(1, 1), (1, 1), (0, 0)], mode='edge')
        h, wd = up.shape[-3], up.shape[-2]
        up = sum(pad[..., dy:dy + h, dx:dx + wd, :] for dy in range(3) for dx in range(3)) / 9.0
        cur = np.where((w > 1e-6)[..., None], v / np.maximum(w, 1e-9)[..., None], up)
    return cur


def srgb(x):
    x = np.clip(x, 0.0, 1.0)
    return np.where(x <= 0.0031308, x * 12.92, 1.055 * np.power(x, 1.0 / 2.4) - 0.055)


def thresholds(alpha):
    """per mip level (box filtered, as Godot's import makes them) the alpha threshold that leaves mean(alpha) of the
    picture: between two 8 bit alpha values, at the cut whose share is nearest. Measured on the level as the card
    reads it, between its texels too (bilinear, here 4 x 4 samples per texel): interpolation flattens the peaks of
    thin leaves, and a threshold taken at the texels alone would lose them."""
    a = alpha.astype(np.float64)
    want = float(a.mean())
    out = []
    for _ in range(LEVELS):
        if a.size >= 16:
            x = np.asarray(Image.fromarray(np.clip(a * 255.0 + 0.5, 0, 255).astype(np.uint8)).resize(
                (a.shape[1] * 4, a.shape[0] * 4), Image.BILINEAR))
            hist = np.bincount(x.ravel(), minlength=256)
            above = np.cumsum(hist[::-1])[::-1] / x.size          # share of the samples with alpha >= k / 255
            err = np.abs(above[1:] - want)
            best = np.nonzero(err <= err.min() + 1e-9)[0]           # (alpha values no sample has: the middle of them)
            k = int(best[len(best) // 2]) + 1
            out.append(round(min(max((k - 0.5) / 255.0, 0.04), 0.96), 4))
        else:
            out.append(out[-1])
        if a.shape[0] >= 2:
            a = a.reshape(a.shape[0] // 2, 2, a.shape[1] // 2, 2).mean((1, 3))
    return want, out


def main():
    d = sys.argv[1]
    with open(os.path.join(d, 'meta.json'), encoding='utf-8') as f:
        meta = json.load(f)
    g, fr, ss = int(meta['grid']), int(meta['frame']), int(meta['super'])
    n = fr * ss

    def views(tag):
        out = np.zeros((g, g, fr, fr, 4), np.float32)
        for i in range(g * g):
            p = os.path.join(d, '%s_%03d.raw' % (tag, i))
            x = np.fromfile(p, np.float16).astype(np.float32).reshape(n, n, 4)
            if meta.get('plain'):
                # drawn without multisampling: a pixel is covered or not (the alpha that comes out is the leaf
                # map's own where the cut let it pass) and its numbers are not multiplied by anything; shrinking
                # then makes them the coverage-weighted means the rest expects
                x[..., 3] = (x[..., 3] > 0.0).astype(np.float32)
                x[..., :3] *= x[..., 3:4]
            out[i // g, i % g] = x.reshape(fr, ss, fr, ss, 4).mean((1, 3))
        return out

    def page(x):                                   # (g, g, fr, fr, c) -> one picture
        return x.transpose(0, 2, 1, 3, 4).reshape(g * fr, g * fr, x.shape[-1])

    a, nr, dt = views('a'), views('n'), views('d')
    cov = np.clip(a[..., 3], 0.0, 1.0)
    w = (cov > 0.02).astype(np.float32) * cov
    div = np.maximum(cov, 1e-4)[..., None]
    col = pull_push(a[..., :3] / div, w)
    nrm = pull_push(nr[..., :3] / np.maximum(nr[..., 3], 1e-4)[..., None] * 2.0 - 1.0, w)
    length = np.linalg.norm(nrm, axis=-1, keepdims=True)
    seen = cov > 0.99
    print('  normals: mean length %.3f where the view is covered (1 = linear numbers came out of the bake)' % float(length[seen].mean()))
    nrm = nrm / np.maximum(length, 1e-6)
    dat = pull_push(dt[..., :3] / np.maximum(dt[..., 3], 1e-4)[..., None], w)
    to8 = lambda x: np.clip(x * 255.0 + 0.5, 0, 255).astype(np.uint8)
    alpha = to8(page(cov[..., None]))[:, :, 0]
    want, lv = thresholds(alpha / 255.0)
    out = meta['out']
    save = lambda im, tag: im.save(out + tag + '.webp', quality=QUALITY, method=6, exact=True)
    save(Image.fromarray(np.dstack([to8(srgb(page(col))), alpha])), '_a')
    save(Image.fromarray(np.dstack([to8(page(nrm) * 0.5 + 0.5), to8(page(dat[..., 0:1]))[:, :, 0]])), '_n')
    m = page(dat[..., 1:3])
    m = m.reshape(m.shape[0] // 2, 2, m.shape[1] // 2, 2, 2).mean((1, 3))
    save(Image.fromarray(np.dstack([to8(m), np.zeros(m.shape[:2], np.uint8)])), '_m')
    for tag, hq in (('_a', 'true'), ('_n', 'true'), ('_m', 'false')):
        if not os.path.exists(out + tag + '.webp.import'):
            with open(out + tag + '.webp.import', 'w', encoding='utf-8', newline='\n') as f:
                f.write(IMPORT % hq)
    with open(out + '.json', 'w', encoding='utf-8', newline='\n') as f:
        json.dump({'grid': g, 'frame': fr, 'centre': [round(float(x), 4) for x in meta['centre']],
                   'radius': round(float(meta['radius']), 4), 'k': meta['k'], 'coverage': round(want, 4), 'alpha': lv}, f)
        f.write('\n')
    for tag in 'and':
        for i in range(g * g):
            os.remove(os.path.join(d, '%s_%03d.raw' % (tag, i)))
    print('  %s: %d x %d views of %d px, coverage %.3f, thresholds %s; %s' % (
        os.path.basename(out), g, g, fr, want, ' '.join('%.2f' % x for x in lv),
        ', '.join('%s %.1f MB' % (t, os.path.getsize(out + t + '.webp') / 1e6) for t in ('_a', '_n', '_m'))))


if __name__ == '__main__':
    main()
