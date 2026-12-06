# Assets: what NFSSE Reloaded derives from the game data

NFSSE Reloaded ships no game data. Everything it reads from `cars/` and `tracks/` is exported from your own
install of the game and stays out of git. This document lists every such asset: which original file it comes
from, which step makes it, where it goes and which code or check reads it. File formats and the exporters
themselves are documented in the toolkit (`toolkit/docs/FORMATS.md`, the docstrings in `toolkit/nfsse/`); this
is the Reloaded side.

## Rebuild everything

```
python3 build_assets.py --game <game folder> --cd <NFSSE.iso or CD folder> \
    [--converter <tailslab app> --blender <Blender>]
```

Run it from the repository root with Python 3.9+, numpy and Pillow (`pip install -r toolkit/requirements.txt`).
The game folder is only read. Without `--out` the assets go to the repository's own `cars/` and `tracks/`.
An asset whose output already exists is skipped (`skip (exists)`), so hand-corrected files are never overwritten;
`--force` rebuilds and overwrites. The script does not have to run after every development step: run it on a new
clone, after a change to an exporter, or with `--only` / `--cars` / `--tracks` for the part that changed.

| option | effect |
|---|---|
| `--game DIR` | the NFS SE game folder (read only, must hold `SIMDATA/`); without it the environment variable `NFSSE_GAME` |
| `--list` | the steps with source, output and consumer, and how many units exist in `--out`; builds nothing |
| `--dry-run` | what would be built |
| `--only pbs,glb,...` | only these steps (always in the fixed order below) |
| `--cars DVIPER,CZR1` | only these cars (`pbs`, `bnk`: the car's bank plus the collision banks, `dash`, `cfm`, `materials`, `crash`) |
| `--tracks AL1,TR7` | only these tracks (`road`, `horizon`, `glb`, `anim`, `variants`, `collision`, `anomalies`) |
| `--out DIR` | another output root (e.g. a scratch folder to compare against); `DIR/cars`, `DIR/tracks`, `DIR/analysis` |
| `--force` | overwrite existing outputs |
| `--cd PATH` | the CD for the car specs (`NFSSE_CD`): an ISO (extracted with `bsdtar`), a mounted CD or a copy |
| `--variants T,R` | the texture variants of the step `variants` (default `T,R`; `M` is not supported yet) |
| `--german` | German install: cockpits from `SIMDATA/GDASH`, HUD from `MASKHIG.FSH` |
| `--converter EXE`, `--blender EXE` | the track model step (`NFS_CONVERTER`, `BLENDER`): the tailslab app (Windows `.exe`, macOS `TailsLab.app` or its inner executable; default: the installed app, see below) and Blender |

`<out>/build_manifest.json` (ignored by git: it holds hashes of EA files and local paths) records per unit
(one car, bank or track of a step): the step, every source file with size and sha256, the tool, the toolkit
commit, the date and the files written; for the track models also the tailslab executable, its version (from the
file name) and Blender.
Units that were skipped keep their entry from an earlier run. At the end the script checks that every expected
output exists and prints one line per step (`ok`, `MISSING n`, `MANUAL`, `GAP`). Exit code 1 only on errors;
`MANUAL` (an input or tool is not available) and `GAP` (no exporter exists) are not errors.

## Steps (fixed order)

`<T>` = track (`AL1` ... `TR7`, 17 TRI files), `<T3>` = its first three letters (the texture families: `AL22`, a
variant of `AL2`, uses `AL2`'s FAMs as the game does), `<CAR>` = PBS / archive name (`DVIPER`, ...).
Paths of the sources are relative to the game folder unless marked CD.

### Generated automatically

| step | asset | source | tool | output | read by |
|---|---|---|---|---|---|
| `pbs` | car specs | CD: `SIMDATA/CARSPECS/<CAR>.PBS` (9 cars, on the CD only) | `toolkit/nfsse/pbs.py export` | `cars/<CAR>.json` | `main.gd` (car list, physics, crash body), the `verify/*.gd` scripts (`DVIPER.json`) |
| `bnk` | sounds | `SIMDATA/SOUNDBNK/<BANK>.BNK` (38 banks; used: the car banks of `car_sound.gd` `CAR_BANK`, `COLLSWWT`, `COLLSWMT`) | `bnk.py export` | `cars/sounds/<BANK>/<BANK>.json` + `<BANK>_<slot>.wav` | `car_sound.gd`, `verify/sound_smoke.gd`, `tunnel_fade.gd`, `verify/emu/sound.py` |
| `dash` | cockpits | `SIMDATA/DASH/<CAR>DH.FSH` (German: `GDASH`) | `dash.py export` | `cars/dash/<CAR>/<CAR>.json` + one PNG per shape; `cars/dash/.gdignore` (the PNGs are read with `Image.load_from_file`, the editor need not import them) | `cockpit.gd` |
| `cfm` | car 3D models | `SIMDATA/CARFAMS/<CAR>.CFM` (39 models: the 9 player cars, traffic, police, the `M*` variants) | `cfm.py export` | `cars/model/<CAR>/<CAR>.json` + texture PNGs (`_254` tail light masks, `_cop` police masks) | `car_mesh.gd`, `car_model.gd` (the prop hit box from the model box) |
| `hud` | race HUD | `SIMDATA/MISC/MASKHI.FSH` (German: `MASKHIG.FSH`) | `maskhi.py` | `cars/hud/hud.json` + one PNG per shape | `hud.gd` |
| `road` | virtual road | `SIMDATA/MISC/<T>.TRI` | `tri.py export` | `tracks/<T>/<T>_road.json` (required: a track without it is not listed) | `main.gd`, `track_road.gd`, `track_modes.gd`, most `verify/*.gd`, `collision_glb.py`, `track_anomalies.py` |
| `horizon` | horizon picture | `SIMDATA/ETRACKFM/<T3>_001.FAM` (German install: `GTRACKFM`) | `fam.py horizon` | `tracks/<T>/<T>_horizon.png` + `.json` | `main.gd` `_set_horizon`, `verify/horizon.gd` |
| `anim` | animated prop frames | `SIMDATA/MISC/<T>.TRI` + `SIMDATA/ETRACKFM/<T3>_001.FAM`, only tracks whose TRI has animated prop descriptions (AL1, TR1-TR7) | `fam.py anim` | `tracks/<T>/<T>_anim.json` + `<T>_anim_<slot>.png` | `main.gd` `_collect_prop_anim`, `verify/prop_anim.gd` |
| `variants` | texture variants T (evening / weather, the track menu's switch) and R (rally cheat: road without lines) | `SIMDATA/NTRACKFM/<T3>_T01.FAM`, `<T3>_R01.FAM` (+ `MISC/<T>.TRI`); 31 units: T on every track but TR4, TR5; R on every track but TR5 (TR1's R was never used by the game) | `fam.py textures` + `horizon` + `anim` | `tracks/<T>/var/<V>/`: `map.json` + one PNG per texture under its glb material name (`background_1_A000.png`, ...), `<T>_horizon.png/.json`, `<T>_anim.json` + frames, `.gdignore` (the editor does not import them; `main.gd` reads the PNGs) | `main.gd` `_apply_variant` ("Variant" selector, `--variant`), `verify/variants.gd`, `verify/horizon.gd` |

### External tools (automated when available, else MANUAL)

| step | asset | source | tool | output | read by |
|---|---|---|---|---|---|
| `glb` | track model | `SIMDATA/MISC/<T>.TRI` + `SIMDATA/ETRACKFM/<T3>_001.FAM` | AndyGura's [tailslab](https://github.com/AndyGura/tailslab) app (formerly nfs-resources-converter) + Blender | `tracks/<T>/<T>.glb` (optional for a track: without it only the debug lines of the road are drawn) | `main.gd` (model, `prop_<i>` nodes for knocked props, animated props, shadows), `verify/prop_anim.gd`, `prop_sprites.gd`, `collision_overlay.gd`, `main_props.gd` |

How the existing glb files were made, and what the script does with `--converter` and `--blender`:

1. The converter turns the TRI into `map.obj` + `terrain.mtl` (terrain chunks, fences and the roadside props as
   `prop_<i>` objects) and the FAM into PNG folders. It needs the game's layout: it finds the textures of
   `SIMDATA/MISC/<T>.TRI` in `SIMDATA/ETRACKFM/<T3>_001.FAM`, and `terrain.mtl` points into the FAM's export
   (`../../ETRACKFM/<T3>_001.FAM/`), so both are converted together. The script copies both files into a scratch
   folder and runs `<tailslab> convert in --out out` there, with the conversion settings forced through environment
   variables (`CONVERTER_ENV` in `build_assets.py`: one OBJ with the props, no chunks, no `.blend`, no gg-web-engine
   export). `--converter` is the tailslab app from its
   [releases](https://github.com/AndyGura/tailslab/releases); without it the script looks for
   `/Applications/TailsLab.app`, `Program Files\TailsLab\tailslab-<version>.exe` (the Windows setup) and
   `tailslab` on PATH. The app's executable takes the command line of tailslab's `run.py`. tailslab exits 0 even
   when a file fails (the reason goes to `skipped.txt` and `~/nfs-resources-converter-logs.log`), so the script
   checks that `map.obj` exists.
2. Blender imports `map.obj` with Forward X, Up Z and exports glTF binary with the exporter's defaults
   (textures embedded): `Blender -b --factory-startup -P <script>`, the script is `BLENDER_SCRIPT` in
   `build_assets.py`. By hand: File > Import > Wavefront (.obj), Forward X, Up Z; File > Export > glTF 2.0,
   format glTF Binary.

The existing 17 glb files were made with the converter checkout `28381ed` (run as `python run.py convert`, Blender
5.0.0, Pillow 10.2.0 for `AL1.glb`, 11.x for the others). Checked 2026-12-04 (converter `28381ed`, Blender 5.0.0,
exporter 5.0.21): all 17 rebuilt glb files have the same glTF JSON, geometry and texture pixels as the ones in use;
the embedded PNGs are byte-identical with the same Pillow (11.3.0 matches the 16). glb files built with the tailslab
0.1.4 app (which bundles Pillow 12.3.0) are not yet compared against them (TODO.md, Assets).

Godot extracts the glb's embedded textures on import into `tracks/<T>/<T>_<image>.png` (with `.import` files):
made by the editor / `Godot --headless --path . --import`, not by the script.

### Tracked in the repository (own work)

| asset | made from | tool | read by |
|---|---|---|---|
| `materials/<CAR>.json`: car material maps (which texel is paint, glass, trim, chrome, rubber, light) | the `cfm` export of the car, then corrected by hand | `toolkit/nfsse/car_materials.py` (`suggest` for a first proposal, `check` to validate) | `car_mesh.gd` |

| `lights/tunnels_<T>.json`: where the game paints lamps into its tunnel textures (TRI node, TRI x, y, z per lamp; light class and colour per group) | own measurement on the converted track model (the lamp's uv located in the tunnel strips' triangles), colours estimated from the painted lamp and halo | research scripts, not in the repo (toolkit/docs/EXE.md "Lights in the tracks") | `track_lights.gd` |
| `lights/emissive_<T>.json`: which track textures hold painted lights and which of their texels glow (material name, luminance threshold, uv box, strength, comment) | own measurement: texel luminance statistics of the converted textures, uv boxes read off the pictures, checked with `--glowview`; no game pixels | not in the repo (scratch analysis) | `main.gd` `_track_materials` |
| `lights/props_<T>.json`: roadside lamp / fire sprites (prop description, slot, size, head position, colour, every placed prop: node, offset, rotation) | the same research (its `head_*` fields are an automated guess, not used) | as above | the scratch scripts that wrote `street_<T>.json` |
| `lights/street_<T>.json`: the street lamps' lenses (per group: sprite slot, light class, colour, lens uv in the sprite; per lamp: TRI node, TRI x, y, z, prop index; the track's lamp gain) | own measurement: the lens uv from the sprite's texel statistics, the position read off the converted track's prop quad at that uv; colours from the lens texels | scratch script (Godot, not in the repo), checked by `verify/track_lights.gd` | `track_lights.gd` |
| `lights/edge_TR4.json`: the light tubes on TR4's barriers (one lamp every 4 nodes per side: TRI node, TRI x, y, z; the measured textures, tube rows and node runs) | own measurement: the tube row from the texture's row statistics, positions as the iso-line of that row on the converted track's barrier triangles | scratch script (Godot, not in the repo), checked by `verify/track_lights.gd` | `track_lights.gd` |
| `lights/fire_TR4.json`: TR4's burning oil barrels (flame core per barrel: TRI node, TRI x, y, z, prop index; the light's energy per animation frame) | own measurement: flame uv from the texel statistics of the five frames, positions off the prop quads, frame gains from the flame luminance per frame | the same scratch script | `track_lights.gd` |

The maps hold class letters and UV regions only, no game pixels, so they are committed. The light files hold
positions and colours we measured, no game data, and are committed too. `build_assets.py` never
writes them; its `materials` step only reports which cars have a map and runs `car_materials.py check` on each when
the toolkit has that tool. (Work in progress in a parallel branch: until it is merged the step reports the maps as
missing.)

### Not generated: gaps

| asset | source | state |
|---|---|---|
| `"crash"` entry of `cars/<CAR>.json`: half extents, mass and inertia of the crash body | `SIMDATA/CARFAMS/<CAR>.PDN` (Huffman packed, read by EXE `0x1e9cc`) | **no exporter yet** (TODO.md, crash mode). `car_model.gd` `_crash_setup` falls back to the 3D model's box, mass 1, inertia 2 (Viper's PDN: 0.962 / 0.574 / 2.262, mass 1.04, inertia 2.03). The step `crash` reports it as `GAP`. |

### Analysis output (optional, `--only collision,anomalies`)

| step | output | from | for |
|---|---|---|---|
| `collision` | `analysis/<T>_collision.glb` | `tracks/<T>/<T>_road.json` (`collision_glb.py`) | Blender overlay over the track glb, `verify/collision_overlay.gd` |
| `anomalies` | `analysis/<T>_anomalies.txt` | `tracks/<T>/<T>_road.json` (`track_anomalies.py`) | reading (phantom collision, TODO.md) |

## Single commands (reference)

What the script runs per unit, by hand (from the repository root; `<game>` = the game folder):

```
# car specs: the PBS files are on the CD only
mkdir -p /tmp/nfsse-pbs && bsdtar -xf NFSSE.iso -C /tmp/nfsse-pbs SIMDATA/CARSPECS
python3 toolkit/nfsse/pbs.py export /tmp/nfsse-pbs/SIMDATA/CARSPECS cars
python3 toolkit/nfsse/bnk.py export <game>/SIMDATA/SOUNDBNK cars/sounds
python3 toolkit/nfsse/dash.py export <game>/SIMDATA/DASH cars/dash          # [cars ...]
touch cars/dash/.gdignore
python3 toolkit/nfsse/cfm.py export <game>/SIMDATA/CARFAMS cars/model       # [cars ...]
python3 toolkit/nfsse/maskhi.py <game>/SIMDATA/MISC/MASKHI.FSH cars/hud
# per track, e.g. AL1 / TR7
python3 toolkit/nfsse/tri.py export <game>/SIMDATA/MISC/AL1.TRI tracks/AL1/AL1_road.json
python3 toolkit/nfsse/fam.py horizon <game>/SIMDATA/ETRACKFM/AL1_001.FAM tracks/AL1/AL1_horizon.png
python3 toolkit/nfsse/fam.py anim <game>/SIMDATA/MISC/TR7.TRI <game>/SIMDATA/ETRACKFM/TR7_001.FAM tracks/TR7
# a texture variant (V = T or R), e.g. CL1 T: textures + map.json, horizon, (anim if the track has animated props)
python3 toolkit/nfsse/fam.py textures <game>/SIMDATA/NTRACKFM/CL1_T01.FAM tracks/CL1/var/T
python3 toolkit/nfsse/fam.py horizon <game>/SIMDATA/NTRACKFM/CL1_T01.FAM tracks/CL1/var/T/CL1_horizon.png
touch tracks/CL1/var/T/.gdignore
# check: the 001 export equals the glb's textures
NFSSE_GAME=<game> python3 verify/textures_001.py
# analysis (reads tracks/<T>/<T>_road.json)
python3 toolkit/nfsse/collision_glb.py [TR1 ...]        # analysis/<T>_collision.glb
python3 toolkit/nfsse/track_anomalies.py [TR1 ...]      # analysis/<T>_anomalies.txt
```

The track glb by hand: see "External tools" above.

## Read from the game folder directly (not exported)

The EXE comparisons in `verify/emu/` read `NFSSE_GAME` themselves: `NFS.EXE` (the tested 86f8 EXE; `le.py` caches
its fixups in `toolkit/nfsse/fix.pkl`, ignored) and `SIMDATA/MISC/<T>.TRI`. See `verify/README.md`.

## Ignored by git (EA-derived or local)

`cars/`, `tracks/` (all exports above, the editor's `.import` files and extracted glb textures, `cars/<CAR>_tuned.json`
written by "Export JSON"), `analysis/`, `build_manifest.json`, `verify/emu/out/` (venv, traces),
`toolkit/nfsse/fix.pkl`, `.godot/`, and the game file extensions (`*.PBS`, `*.TRI`, `*.FAM`, ...). A worktree links
`cars` and `tracks` from the main checkout (the `cars` / `tracks` patterns cover the links).

## Order and dependencies

`pbs`, `bnk`, `dash`, `cfm`, `hud` and `road`, `horizon`, `glb`, `anim`, `variants` are independent of each other; each reads
only the game files. `materials` checks against the `cfm` export, `collision` and `anomalies` need `road`. The
frames of `anim` must come from the texture family the glb was made from, else frame 0 differs from the glb's
picture (`verify/prop_anim.gd` checks frame 0 against the glb with a small tolerance): the converter uses
`ETRACKFM/<T3>_001`, and so do `horizon` and `anim` since 2026-12-05 (before: `R01`, TR5 `M01`; the frames and
horizon pictures are byte-identical, the horizon JSON differs in `source` and, on AL2 / AL22, in the centre row:
`001` 82, `R01` 104, so the AL2 picture now sits 22 rows (44 screen rows) lower, as the English game draws it; TR5's
row is not used, it is a circuit). `variants` replaces textures by the glb's material names: `fam.py textures`
names and decodes them as the converter does; `verify/textures_001.py` checks that the `001` export reproduces the
glb's textures (all 17 models pixel-identical except TR2 `ga00`, whose attached palette in `001` is broken).

## Known gaps and caveats

- Track models depend on a third-party converter (not in the toolkit) and Blender. See the proposal below.
- The glb textures, horizon and animation frames come from `ETRACKFM/<T3>_001.FAM` (English signs). The `T01` and
  `R01` variants are applied at run time by material name (step `variants`); `M01` (mirror cheat: the track is
  mirrored, signs mirrored) is not supported. A variant lacks a few textures (TR4 `GA00`, CY2 `left` / `rite`,
  TR1 R `cutp`): those keep the `001` texture. A German install's `GTRACKFM` is not supported by the converter (it
  hard-codes `ETRACKFM`).
- PNG bytes depend on the Pillow version (zlib settings); pixels do not. The script's own exporters gave PNGs
  byte-identical to the ones in use with Pillow 11.3.0 / numpy 2.0.2.
- `cars/model/<CAR>/<CAR>.json` exported before the toolkit's wording change differ from a fresh export in the
  `axes` text only ("the sandbox" -> "NFSSE Reloaded").
- `NTRACKFM/TR8_R01.FAM` has no TRI and is not used.
- The hi-res HUD variants (`MASKHJ` / `MASKHK`, Enhanced patch) are not used: `hud.gd` scales the 640x480 one.

## Proposal: our own track exporter (TODO)

A toolkit exporter `toolkit/nfsse/track_glb.py <TRI> <FAM> <out.glb>` would remove the converter and Blender from
the chain. What it needs, all readable without Blender:

- terrain: the `TRKD` chunks (0x120 bytes, 4 nodes each; vertices relative to the nodes, 7 fraction bits; the
  converter's `TerrainChunk.read_matrix` / `build_models` is the reference, with its texture id mapping
  `_get_texture_name_from_id` and the fence rules), FAM part 0 textures;
- props: bitmaps and two-sided bitmaps as planes (`prop_<i>`, `prop_<i>_2`; the foot and axis rules are already
  checked in FORMATS.md and `verify/prop_sprites.gd`), 3D props from the ORIP models of FAM part 3 (`cfm.py`
  reads ORIP already), textures from FAM part 1 (`fam.objects`);
- a glTF writer: `collision_glb.py` already writes glb files with plain Python.

Gains: one tool for every step, any colour variant (`R01` / `M01` / `T01`, German `GTRACKFM`) with the horizon and
animation frames from the same family, alpha materials and specular set in the file instead of fixed up at load
(`main.gd`), and room for higher-quality geometry later. Check: the same node names and vertex positions as the
converter's glb (the comparison used for the test above), then `verify/run_all.sh` and `verify/prop_anim.gd`.
