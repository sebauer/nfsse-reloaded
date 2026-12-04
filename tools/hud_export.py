"""Export the game's HUD archive for NFSSE Reloaded's game HUD (hud.gd).

    python3 tools/hud_export.py <game>/SIMDATA/MISC/MASKHI.FSH cars/hud
    (German install: MASKHIG.FSH)

Writes one RGBA PNG per 8-bit shape (palette index 255 transparent) and hud.json with each shape's position
and size on the 640x480 screen (header fields x, y, w, h; see toolkit/docs/FORMATS.md "FSH shape archive").
The archive is EA data: the output goes into the ignored folder cars/hud/, never into the repository.
Uses the toolkit's fsh.py (toolkit/ submodule).
"""
import json
import os
import struct
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), 'toolkit', 'nfsse'))
import fsh  # noqa: E402


def file_name(name):
    """A file name for a shape name ('lap#' -> 'lap_23', '1/2d' -> '1_2f2d'); trailing blanks dropped."""
    return ''.join(c if c.isalnum() else '_%02x' % ord(c) for c in name.rstrip()) + '.png'


def export(path, out):
    u = open(path, 'rb').read()
    if u[:4] != b'SHPI':
        sys.exit('not an FSH archive: ' + path)
    os.makedirs(out, exist_ok=True)
    shapes = {}
    for nm, o in fsh.parse(u):
        if u[o] != 0x7b:          # palettes ('!pal', '!xxx') and other blocks
            continue
        name = nm.decode('latin1').rstrip()
        w, h, _cx, _cy, x, y = struct.unpack_from('<6h', u, o + 4)
        im, _px, _pal = fsh.image(u, o)
        f = file_name(name)
        im.save(os.path.join(out, f))
        shapes[name] = {'file': f, 'x': x, 'y': y, 'w': w, 'h': h}
    with open(os.path.join(out, 'hud.json'), 'w') as fp:
        json.dump({'source': os.path.basename(path), 'screen': [640, 480], 'shapes': shapes}, fp, indent=1)
    print('%d shapes -> %s' % (len(shapes), out))


if __name__ == '__main__':
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    export(sys.argv[1], sys.argv[2])
