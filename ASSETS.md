# Assets: what NFSSE Reloaded derives from the game data

NFSSE Reloaded ships no game data. Everything it reads from `gamedata/cars/` and `gamedata/tracks/` is exported from your own
install of the game and stays out of git. This document lists every such asset: which original file it comes
from, which step makes it, where it goes and which code or check reads it. File formats and the exporters
themselves are documented in the toolkit (`toolkit/docs/FORMATS.md`, the docstrings in `toolkit/nfsse/`); this
is the Reloaded side.

## Rebuild everything

```
python3 build_assets.py --game <game folder> --cd <NFSSE.iso or CD folder>
```

Run it from the repository root with Python 3.9+, numpy and Pillow (`pip install -r toolkit/requirements.txt`).
The game folder is only read. Without `--out` the assets go to the repository's own `gamedata/cars/` and `gamedata/tracks/`.
An asset whose output already exists is skipped (`skip (exists)`), so hand-corrected files are never overwritten;
`--force` rebuilds and overwrites. The script does not have to run after every development step: run it on a new
clone, after a change to an exporter, or with `--only` / `--cars` / `--tracks` for the part that changed.

| option | effect |
|---|---|
| `--game DIR` | the NFS SE game folder (read only, must hold `SIMDATA/`); without it the environment variable `NFSSE_GAME` |
| `--list` | the steps with source, output and consumer, and how many units exist in `--out`; builds nothing |
| `--dry-run` | what would be built |
| `--only pbs,glb,...` | only these steps (always in the fixed order below) |
| `--cars DVIPER,CZR1` | only these cars (`pbs`, `bnk`: the car's bank plus the collision banks, `dash`, `cfm`, `materials`) |
| `--tracks AL1,TR7` | only these tracks (`road`, `horizon`, `glb`, `reflect`, `anim`, `variants`, `collision`, `anomalies`) |
| `--out DIR` | another output root than `gamedata/` (e.g. a scratch folder to compare against); `DIR/cars`, `DIR/tracks`, `DIR/analysis` |
| `--force` | overwrite existing outputs |
| `--cd PATH` | the CD for the car specs (`NFSSE_CD`): an ISO (extracted with `bsdtar`), a mounted CD or a copy |
| `--variants T,R` | the texture variants of the step `variants` (default `T,R`; `M` is not supported yet) |
| `--german` | German install: cockpits from `SIMDATA/GDASH`, HUD from `MASKHIG.FSH` |
| `--realesrgan PATH` | the realesrgan-ncnn-vulkan program (or its folder) for the optional step `upscale` (`REALESRGAN`; else looked up on `PATH`) |
| `--upscale-model M` | its model (default `realesrgan-x4plus`) |

`<out>/build_manifest.json` (ignored by git: it holds hashes of EA files and local paths) records per unit
(one car, bank or track of a step): the step, every source file with size and sha256, the tool, the toolkit
commit, the date and the files written (older manifests may still carry `converter`, `converter_version` and
`blender` in the `glb` entries from the tailslab + Blender days; a rebuild replaces them).
Units that were skipped keep their entry from an earlier run. At the end the script checks that every expected
output exists and prints one line per step (`ok`, `MISSING n`, `MANUAL`). Exit code 1 only on errors;
`MANUAL` (an input or tool is not available) is not an error.

## Steps (fixed order)

`<T>` = track (`AL1` ... `TR7`, 17 TRI files), `<T3>` = its first three letters (the texture families: `AL22`, a
variant of `AL2`, uses `AL2`'s FAMs as the game does), `<CAR>` = PBS / archive name (`DVIPER`, ...).
Paths of the sources are relative to the game folder unless marked CD.

### Generated automatically

| step | asset | source | tool | output | read by |
|---|---|---|---|---|---|
| `pbs` | car specs | CD: `SIMDATA/CARSPECS/<CAR>.PBS` (9 cars, on the CD only) | `toolkit/nfsse/pbs.py export` | `gamedata/cars/<CAR>.json` | `main.gd` (car list, physics, crash body), the `verify/*.gd` scripts (`DVIPER.json`) |
| `bnk` | sounds | `SIMDATA/SOUNDBNK/<BANK>.BNK` (38 banks; used: the car banks of `sound_logic.gd` `CAR_BANK`, `COLLSWWT`, `COLLSWMT`, the opponents' horns `AI_HORN_BANK`) | `bnk.py export` | `gamedata/cars/sounds/<BANK>/<BANK>.json` + `<BANK>_<slot>.wav` | `sound_logic.gd`, `car_sound.gd`, `verify/sound_smoke.gd`, `tunnel_fade.gd`, `sound_logic.gd`, `sound_mixer.gd`, `opponent_sound.gd` |
| `dash` | cockpits | `SIMDATA/DASH/<CAR>DH.FSH` (German: `GDASH`) | `dash.py export` | `gamedata/cars/dash/<CAR>/<CAR>.json` + one PNG per shape; `gamedata/cars/dash/.gdignore` (the PNGs are read with `Image.load_from_file`, the editor need not import them) | `cockpit.gd` |
| `cfm` | car 3D models | `SIMDATA/CARFAMS/<CAR>.CFM` (39 models: the 9 player cars, traffic, police, the `M*` variants) | `cfm.py export --no-low` (without the low-poly models, which are not drawn) | `gamedata/cars/model/<CAR>/<CAR>.json` + texture PNGs (`_254` tail light masks, `_cop` police masks) | `car_mesh.gd`, `car_model.gd` (the prop hit box from the model box) |
| `hud` | race HUD | `SIMDATA/MISC/MASKHI.FSH` (German: `MASKHIG.FSH`) | `maskhi.py` | `gamedata/cars/hud/hud.json` + one PNG per shape | `hud.gd` |
| `road` | virtual road | `SIMDATA/MISC/<T>.TRI` | `tri.py export` | `gamedata/tracks/<T>/<T>_road.json` (required: a track without it is not listed; since 2026-12-06 also `ai_speed_0`/`_1`/`_2`, the raw 3-byte records per chunk, not interpreted yet) | `main.gd`, `track_road.gd`, `track_modes.gd`, most `verify/*.gd`, `collision_glb.py`, `track_anomalies.py` |
| `horizon` | horizon picture | `SIMDATA/ETRACKFM/<T3>_001.FAM` (German install: `GTRACKFM`) | `fam.py horizon` | `gamedata/tracks/<T>/<T>_horizon.png` + `.json` | `main.gd` `_set_horizon`, `verify/horizon.gd` |
| `anim` | animated prop frames | `SIMDATA/MISC/<T>.TRI` + `SIMDATA/ETRACKFM/<T3>_001.FAM`, only tracks whose TRI has animated prop descriptions (AL1, TR1-TR7) | `fam.py anim` | `gamedata/tracks/<T>/<T>_anim.json` + `<T>_anim_<slot>.png` | `main.gd` `_collect_prop_anim`, `verify/prop_anim.gd` |
| `glb` | track model | `SIMDATA/MISC/<T>.TRI` + `SIMDATA/ETRACKFM/<T3>_001.FAM` (English family only, no language variants) | `track_glb.py export` + `track_glb.py overlaps` | `gamedata/tracks/<T>/<T>.glb` (optional for a track: without it only the debug lines of the road are drawn) + `gamedata/tracks/<T>/<T>_overlaps.json` (terrain strips over a far road, shown only near their own chunk; only CL3 lists any) | `main.gd` (model, `prop_<i>` nodes for knocked props, animated props, shadows), `track_overlaps.gd`, `verify/prop_anim.gd`, `prop_sprites.gd`, `terrain_textured.gd`, `collision_overlay.gd`, `main_props.gd` |
| `reflect` | reflection table (Reloaded's own format, no game data read) | the outputs of `glb` and `road`: `gamedata/tracks/<T>/<T>.glb`, `<T>_road.json`, `<T>_overlaps.json` | `tools/track_reflect.py` (numpy; also alone: `python tools/track_reflect.py gamedata/tracks [T,...]`) | `gamedata/tracks/<T>/<T>_reflect.json`: per node the nearest drawn surface left / right of the centre line and above the road, its height and kind (docs/SOUND.md "Reflections: geometry table") | `track_reflect.gd` (main.gd F3 line; the sound reflections), `verify/track_reflect.gd` |
| `variants` | texture variants T (evening / weather, the track menu's switch) and R (rally cheat: road without lines) | `SIMDATA/NTRACKFM/<T3>_T01.FAM`, `<T3>_R01.FAM` (+ `MISC/<T>.TRI`); 31 units: T on every track but TR4, TR5; R on every track but TR5 (TR1's R was never used by the game) | `fam.py textures` + `horizon` + `anim` | `gamedata/tracks/<T>/var/<V>/`: `map.json` + one PNG per texture under its glb material name (`background_1_A000.png`, ...), `<T>_horizon.png/.json`, `<T>_anim.json` + frames, `.gdignore` (the editor does not import them; `main.gd` reads the PNGs) | `main.gd` `_apply_variant` ("Variant" selector, `--variant`), `verify/variants.gd`, `verify/horizon.gd` |

### The track model (`glb`)

`toolkit/nfsse/track_glb.py` writes the glb in the layout the converter + Blender used to make (node, mesh and
material names, `prop_<i>` nodes, rotation, flat normals, float32 positions and UVs, embedded textures, one image
for identical pictures of one shape name), so Reloaded's code reads it unchanged. Its rules were learned from
AndyGura's converter ([tailslab](https://github.com/AndyGura/tailslab), Apache 2.0, formerly
nfs-resources-converter), quirks included (also its TR2 `ga00` palette choice). No other program is needed.

Deliberate differences from the converter's glb (`track_glb.py compare <TRI> <FAM> <converter glb> --textures`
lists them as intended and fails on anything else; checked 2026-12-06 on all 17 tracks against the glbs in use
until then):

- Terrain strips whose texture id names a shape the FAM lacks are left out: the game draws nothing there (EXE,
  toolkit docs/EXE.md "Terrain textures"); the converter made them untextured white surfaces (CY1's tunnel ends,
  the AL2 / AL22 bridge). Per track: AL1 22, AL2 35, AL22 35, AL3 2, CL3 3, CY1 43, CY2 92, CY3 288, TR2 15,
  TR4 42; none on CL1, CL2, TR1, TR3, TR5, TR6, TR7. Everything else (geometry, UVs, winding, materials, texture
  pixels) is the same; the vertex count per mesh can differ (shared vertices) and image names lose trailing blanks
  (`top ` -> `top`), neither changes the picture.
- Fences follow the game's EXE rules (side, column, height, texture; toolkit docs/EXE.md "Fences"), not the
  converter's; `compare` lists them by chunk and side without comparing them node by node.
- `<T>_overlaps.json` (new): see the `glb` row above and `track_overlaps.gd`.
- Painted roof shadows (2026-12-07): the darker copies of open-road textures under bridges, arches and in tunnels
  listed in `toolkit/nfsse/painted_shadows.json` get their bright twin's picture (CY1, CY2, TR1, TR5; the long
  tunnels of AL1, AL3, CL2 are listed with `"keep"` and stay painted; `compare` lists them, the variant export
  `fam.py textures` does the same; toolkit docs/FORMATS.md "Painted shadows"). The real sun shadow does the darkening.
- Painted sides (2026-12-27): on CY1, CY2, CY3, AL1, AL2 (with AL22), AL3 and TR6 the walls, verges and
  tree walls with the shade painted in (37 textures, listed by hand in `toolkit/nfsse/painted_sides.json`) get their
  bright twin's picture too, in the glb and the variants. The scene light does the shading.

Godot extracts the glb's embedded textures on import into `gamedata/tracks/<T>/<T>_<image>.png` (with `.import` files):
made by the editor / `Godot --headless --path . --import`, not by the script.

### Upscaled track textures (`upscale`, optional)

Only with `--only upscale`, and only for tracks with a table `data/remastered/<T>.json` (Remastered, docs/GRAPHICS.md
"Remastered"; so far CL1). Not a default step: it needs a program that is not part of the repository.

| step | asset | source | tool | output | read by |
|---|---|---|---|---|---|
| `upscale` | the game's track textures x4, and the artwork of prop sprites Remastered keeps (sign faces, lamp banners: `data/remastered/<T>.json` "props") as `<name>_art.png`, cut to the board / banner, transparent texels filled, model `realesrgan-x4plus-anime` (`map.json` "art": file, uv box) | `gamedata/tracks/<T>/<T>.glb` in `--out` (its embedded textures; the step `glb` first): the materials `data/remastered/<T>.json` maps, without cut-out textures (alpha) and the emissive painted lights of `data/lights/emissive_<T>.json` | `realesrgan-ncnn-vulkan`, model `realesrgan-x4plus` (`--upscale-model`) | `gamedata/tracks/<T>/upscale/`: `map.json` (tool, model, scale, glb material name -> file) + one PNG per texture, `.gdignore` (read with `Image.load_from_file`) | `remastered_material.gd` `upscale_textures` (with `--remastered`; not the variants T / R) |

```
python3 build_assets.py --game <game folder> --only upscale --tracks CL1 --realesrgan <folder of realesrgan-ncnn-vulkan>
```

- The program: the portable release of https://github.com/xinntao/Real-ESRGAN (v0.2.5.0, "realesrgan-ncnn-vulkan",
  one zip each for Windows, Linux and macOS, with the models in `models/` beside the executable; code and models
  BSD 3-Clause). Unpack it anywhere outside the repository and name it with `--realesrgan` (the executable or its
  folder) or `REALESRGAN`, or put it on `PATH`. It is a standalone Vulkan program, no Python ML stack: any GPU with
  a Vulkan driver runs it. Tested on Windows with an AMD Radeon RX 9070 XT (24 textures in about 4 s); NVIDIA and
  Intel GPUs and the Linux / macOS builds take the same path, untested here. Never commit the program or its models.
- Without the program (or without the track's glb) the step prints `MANUAL`; like every step it skips a track whose
  `gamedata/tracks/<T>/upscale/map.json` exists and rebuilds with `--force`.
- Seams: a track texture repeats along the road (u) and lies once across its strip (v). Before upscaling it gets 16
  texels of context on every side, wrapped copies of itself left and right and its mirrored edge rows above and
  below; the result is cut back, so the tile still repeats without a seam.
- Colour: the result is put back on the original's colour at coarse scale (the blurred difference between the
  original and the shrunk result is added), so only the fine structure is the model's.
- The game's own textures (`gamedata/tracks/<T>/<T>_<name>.png`, the glb) are not touched: the upscaled copies live in their
  own folder and only Remastered reads them. To go back, delete `gamedata/tracks/<T>/upscale/` (or start with
  `--noupscale` / untick "Upscaled textures").
- EA-derived like everything in `gamedata/tracks/`: ignored by git, never commit.

### Tracked in the repository (own work)

| asset | made from | tool | read by |
|---|---|---|---|
| `data/materials/<CAR>.json`: car material maps (which texel is paint, glass, trim, chrome, rubber, light) | the `cfm` export of the car, then corrected by hand (regions, or painted with the material map editor) | `toolkit/nfsse/car_materials.py` (`suggest` for a first proposal, `check` to validate, both with `--no-low`); `tools/material_editor.tscn` (hand editor, docs/GRAPHICS.md "Car materials") | `car_mesh.gd` |

| `data/lights/tunnels_<T>.json`: where the game paints lamps into its tunnel textures (TRI node, TRI x, y, z per lamp; light class and colour per group) | own measurement on the converted track model (the lamp's uv located in the tunnel strips' triangles), colours estimated from the painted lamp and halo | research scripts, not in the repo (toolkit/docs/EXE.md "Lights in the tracks") | `track_lights.gd` |
| `data/lights/emissive_<T>.json`: which track textures hold painted lights and which of their texels glow (material name, luminance threshold, uv box, strength, comment) | own measurement: texel luminance statistics of the converted textures, uv boxes read off the pictures, checked with `--glowview`; no game pixels | not in the repo (scratch analysis) | `main.gd` `_track_materials` |
| `data/lights/props_<T>.json`: roadside lamp / fire sprites (prop description, slot, size, head position, colour, every placed prop: node, offset, rotation) | the same research (its `head_*` fields are an automated guess, not used) | as above | the scratch scripts that wrote `street_<T>.json` |
| `data/lights/street_<T>.json`: the street lamps' lenses (per group: sprite slot, light class, colour, lens uv in the sprite; per lamp: TRI node, TRI x, y, z, prop index; the track's lamp gain) | own measurement: the lens uv from the sprite's texel statistics, the position read off the converted track's prop quad at that uv; colours from the lens texels | scratch script (Godot, not in the repo), checked by `verify/track_lights.gd` | `track_lights.gd` |
| `data/lights/edge_TR4.json`: the light tubes on TR4's barriers (one lamp every 4 nodes per side: TRI node, TRI x, y, z; the measured textures, tube rows and node runs) | own measurement: the tube row from the texture's row statistics, positions as the iso-line of that row on the converted track's barrier triangles | scratch script (Godot, not in the repo), checked by `verify/track_lights.gd` | `track_lights.gd` |
| `data/lights/fire_TR4.json`: TR4's burning oil barrels (flame core per barrel: TRI node, TRI x, y, z, prop index; the light's energy per animation frame) | own measurement: flame uv from the texel statistics of the five frames, positions off the prop quads, frame gains from the flame luminance per frame | the same scratch script | `track_lights.gd` |
| `assets/fx/smoke_sixway_a.png`, `assets/fx/smoke_sixway_b.png`: the six-way lit smoke flipbook of the particle effects (8 x 8 frames of 256 px; a = light from the right, top, behind + alpha, b = from the left, bottom, front) | own work: a Blender Mantaflow smoke simulation rendered with Cycles six times per frame (one light direction each), no game data; CC BY-NC-SA 4.0 (`LICENSE-assets`) | `tools/bake_smoke.py` (`blender --background --factory-startup --python tools/bake_smoke.py -- fx`, about 8 min with a GPU; docs/GRAPHICS.md "Particle effects") | `particles.gd`, `assets/fx/puff.gdshader` |
| `assets/tyre/side.png`, `tread.png`, `side_blur.png`, `tread_blur.png`: sidewall and tread of the own car models' tyres (slopes in R and G, brightness in B, linear), and the same averaged around the tyre for fast wheels | own work: drawn by the script, no game data and no real maker's design; CC BY-NC-SA 4.0 (`LICENSE-assets`). The lettering is set in Russo One, slanted (SIL Open Font License 1.1, see below) | `tools/tyre_texture.py` | `car_glb.gd` |
| `assets/disc/plain_col.png`, `plain_dat.png`, `drilled_col.png`, `drilled_dat.png`: the own car models' brake discs, unrolled around the axle, plain and drilled (`_col` color; `_dat` slopes in R and G, bare steel in B, linear) | own work: drawn by the script, no game data and no photo; CC BY-NC-SA 4.0 (`LICENSE-assets`) | `tools/disc_texture.py` | `car_glb.gd` |
| `assets/remastered/props/palm/palm.gltf`, `palm.bin`: the palm of Remastered (trunk + fronds, 7 500 triangles); `palm_impostor.png`, `palm_octa_*.webp`, `palm_octa.json`: its far pictures (`tools/bake_impostors.gd`, 0.9 MB) | own work: generated, no game data and no third-party mesh (its bark textures are Poly Haven's, see below); CC BY-NC-SA 4.0 (`LICENSE-assets`) | `tools/make_remastered_props.py palm assets/remastered/props/palm` | `remastered_props.gd` |
| `assets/reimagined/banners/banners_diff.webp`: the painted cloth at the finish of the Reimagined look (0.1 MB) | own work: painted by a script, own letters; CC BY-NC-SA 4.0 (`LICENSE-assets`) | `tools/reimagined/make_prints.py` | `cloth.gdshader` |
| `assets/reimagined/prints/prints_diff.webp`, `prints.json`: mural, posters, stickers and shelves of the shops of the Reimagined look (0.2 MB) | own work: painted by a script with the fonts below, every name invented; CC BY-NC-SA 4.0 (`LICENSE-assets`) | `tools/reimagined/make_prints.py` | `print.gdshader` |
| `assets/reimagined/flora/flora_diff.webp`, `flora_nor.jpg`: the plant atlas of the Reimagined look (palm fronds, fan leaves, twigs, blossom, needles, grass; 2048 px, 1.8 MB) | own work: painted by a script; the leaves of the twigs are cut from ambientCG's LeafSet022 and LeafSet024 (CC0, see below); CC BY-NC-SA 4.0 (`LICENSE-assets`) | `tools/reimagined/bake_flora.py` | `reimagined_world.gd` |

The maps hold class letters and UV regions only, no game pixels, so they are committed. The smoke flipbook is
rendered from our own simulation; the PNGs are committed so that nobody needs Blender to run Reloaded. The light files hold
positions and colours we measured, no game data, and are committed too. `build_assets.py` never
writes them; its `materials` step only reports which cars have a map and runs `car_materials.py check` on each when
the toolkit has that tool. (Work in progress in a parallel branch: until it is merged the step reports the maps as
missing.)

### Tracked in the repository (third party)

| asset | source | licence | read by |
|---|---|---|---|
| `assets/fonts/CopperplateCC-Bold.otf` (unmodified; its `.import` file sets the distance field rendering) | Copperplate CC 1.000, Copyright 2020 The Cowboy Collective (https://cowboycollective.cc) | SIL Open Font License 1.1 (`assets/fonts/CopperplateCC-OFL.txt`), not the project's licences | `hud.gd` |
| `assets/fonts/CopperplateHud.ttf` (digits, R, N, / without serifs, bolder) | derived from the font above by `assets/fonts/make_hud_font.py` | SIL Open Font License 1.1, like its source | `hud.gd` |
| `assets/reimagined/fonts/BarlowSemiCondensed-Bold.ttf` (unmodified): road signs of the Reimagined look | Barlow, Copyright 2017 The Barlow Project Authors (https://github.com/jpt/barlow) | SIL Open Font License 1.1 (`barlow-OFL.txt` beside it) | `tools/reimagined/lettering.py` (letters become meshes; the game does not load the file) |
| `assets/reimagined/fonts/Bungee-Regular.ttf` (unmodified): shop fronts, boards, gates | Bungee, Copyright 2023 The Bungee Project Authors (https://github.com/djrrb/Bungee) | SIL Open Font License 1.1 (`bungee-OFL.txt`) | the same |
| `assets/reimagined/fonts/Pacifico-Regular.ttf` (unmodified): names in handwriting | Pacifico, Copyright 2018 The Pacifico Project Authors (https://github.com/googlefonts/Pacifico) | SIL Open Font License 1.1 (`pacifico-OFL.txt`) | the same |
| `assets/fonts/RussoOne-Regular.ttf` (unmodified) | Russo One, Copyright 2011-2012 Jovanny Lemonad (jovanny.ru), from https://github.com/google/fonts/tree/main/ofl/russoone | SIL Open Font License 1.1 (`assets/fonts/RussoOne-OFL.txt`), not the project's licences | `tools/tyre_texture.py` (not used by the game itself) |

### Tracked in the repository (third-party CC0 assets, not game data)

Everything above this section is derived from the game or is our own work. `assets/remastered/` is neither: photographed
PBR material sets, plant models and one sky from Poly Haven and ambientCG, used only by the optional Remastered (`remastered_material.gd`,
docs/GRAPHICS.md "Remastered"). All of them are CC0 1.0 (public domain, https://polyhaven.com/license, https://docs.ambientcg.com/license/),
unmodified downloads unless the table says otherwise; no game data is involved. Per set three files `<set>_diff_1k.jpg` (albedo), `<set>_nor_gl_1k.jpg` (normal,
OpenGL) and `<set>_arm_1k.jpg` (AO / roughness / metal), 1024 px; their `.import` files set VRAM compression and
mipmaps. The plant models under `assets/remastered/props/` are Poly Haven's glTF downloads cut down by
`tools/make_remastered_props.py reduce` (fewer leaf clusters and twigs, see the tool), with their 1K textures; the
leaves' colour map and Poly Haven's separate alpha map, `<...>_alpha_1k.png` from the same asset page, are merged
into one RGBA PNG (the glTF download leaves the alpha map out). `tools/make_remastered_props.py mips` then made the
leaf textures fit for mipmaps (2026-12-18; their `.import` files turn the mipmaps on): the colour under every texel
that is not fully opaque is filled in from the leaves around it, the leaves' normal and AO / roughness maps
(jacaranda, searsia) the same way outside the leaves (written again as JPG, quality 95; the texels a mesh shows are
the originals'), and `props/leaf_alpha.json` holds the measured alpha threshold per mip level (our own numbers).
Beside each model lie its far pictures, rendered from the model itself by `tools/bake_impostors.gd` (a window is
needed: `Godot --path . -s res://tools/bake_impostors.gd`; run it again after changing a model, its textures or
its tint): `<model>_impostor.png`, one front view, and for the four roadside and slope plants (palm, jacaranda
tree, the two searsia bushes) a view atlas for the octahedral impostors (docs/GRAPHICS.md "Octahedral impostors"):
`<model>_octa_a.webp` (64 views, colour + coverage), `_octa_n.webp` (normal + depth), `_octa_m.webp` (leaf / wood,
roughness; half size), packed by `tools/pack_impostors.py` (Python with numpy and Pillow), and `_octa.json` (the
bounding sphere, the alpha threshold per mip level); their `.import` files set VRAM compression and mipmaps.
8.8 MB of atlases (lossy WebP; 2048 px, 1024 px for `_m`): palm 0.9, tree 2.2, the bushes 2.9 each.
96 MB in total, 29.2 MB of it the skies. The forest's trees (`*_forest`, `remastered_forest.gd`) keep only their colour
maps (their shader reads nothing else).

| asset | source | author (Poly Haven) | licence | size |
|---|---|---|---|---|
| `assets/remastered/asphalt031/` (class asphalt: grey asphalt with visible aggregate; `Color`, `NormalGL` and `AmbientOcclusion` + `Roughness` of the 1K-JPG download, renamed and packed to `_diff` / `_nor_gl` / `_arm`) | https://ambientcg.com/a/Asphalt031 | ambientCG (Lennart Demes) | CC0 | 1.4 MB |
| `assets/remastered/dry_ground_rocks/` (gravel: the road shoulder, dry dirt with small stones; replaced sandy_gravel 2026-12-18) | https://polyhaven.com/a/dry_ground_rocks | Rob Tuytel | CC0 | 2.3 MB |
| `assets/remastered/ground037/` (grass: grass ground with bare patches; packed as above) | https://ambientcg.com/a/Ground037 | ambientCG (Lennart Demes) | CC0 | 1.7 MB |
| `assets/remastered/ground093c/` (sand: light beach sand; packed as above) | https://ambientcg.com/a/Ground093C | ambientCG (Lennart Demes) | CC0 | 0.5 MB |
| `assets/remastered/marble_cliff_03/` (rock: a bedded, jointed cliff face) | https://polyhaven.com/a/marble_cliff_03 | Amal Kumar | CC0 | 2.5 MB |
| `assets/remastered/concrete_wall_008/` (concrete) | https://polyhaven.com/a/concrete_wall_008 | Charlotte Baglioni (photography), Dario Barresi (processing) | CC0 | 1.7 MB |
| `assets/remastered/props/jacaranda_tree/` (tree: reduced mesh, its crown reshaped flat by the tool, `jacaranda_tree_lod1`: a coarser one made from it for the middle distance, + 1K textures, + its view atlas; `jacaranda_forest`: a forest tree, the same download reduced much harder with its crown left tall, the same colour maps) | https://polyhaven.com/a/jacaranda_tree | Rob Tuytel, Rico Cilliers | CC0 | 18.5 MB |
| `assets/remastered/props/oak_tree/` (`oak_forest`: a forest tree, reduced mesh + 1K colour maps) | https://polyhaven.com/a/island_tree_01 | Rob Tuytel (scanning, processing), Rico Cilliers (cleanup, processing) | CC0 | 2.9 MB |
| `assets/remastered/props/island_tree/` (`island_forest`: the forest's low tree and undergrowth, reduced mesh + 1K colour maps) | https://polyhaven.com/a/island_tree_02 | Rob Tuytel (scanning, processing), Rico Cilliers (cleanup, processing) | CC0 | 2.9 MB |
| `assets/remastered/props/lean_tree/` (`lean_forest`: a forest tree, reduced mesh + 1K colour maps) | https://polyhaven.com/a/tree_small_02 | Rico Cilliers | CC0 | 3.3 MB |
| `assets/remastered/props/fir_tree/` (`fir_a_forest`, `fir_b_forest`: two of the asset's three firs, reduced meshes + 1K colour maps) | https://polyhaven.com/a/fir_tree_01 | Rob Tuytel (photography), Rico Cilliers (modeling) | CC0 | 4.2 MB |
| `assets/remastered/props/searsia_burchellii/` (bush: its medium plant, `searsia_burchellii_lod1`: a coarser one made from it, and `searsia_small`: its small plant for the slopes, reduced + 1K textures, + the two view atlases) | https://polyhaven.com/a/searsia_burchellii | James Ray Cock, Jenelle van Heerden | CC0 | 14.7 MB |
| `assets/remastered/props/rocks/` (three rocks of the set, merged on a 9 cm grid by the tool, + 1K textures; `*_impostor.png` baked) | https://polyhaven.com/a/rock_moss_set_01 | Kless Gyzen | CC0 | 0.9 MB |
| `assets/remastered/props/palm/textures/` (bark of the generated palm) | https://polyhaven.com/a/palm_tree_bark | Dimitrios Savva, Rico Cilliers | CC0 | 4.9 MB |
| `assets/remastered/weathered_brown_planks/` (timber of the guard rail posts: albedo, normal, AO / roughness 1K) | https://polyhaven.com/a/weathered_brown_planks | Dimitrios Savva, Rico Cilliers | CC0 | 0.6 MB |
| `assets/remastered/steel/` (steel of lamps, signs, rails, fence posts: colour, normal, roughness 1K, renamed `steel_*`) | https://ambientcg.com/view?id=Metal009 | ambientCG (Lennart Demes) | CC0 | 1.8 MB |
| `assets/remastered/chain_link/` (`chain_link.png` = colour + opacity as alpha, the wire widened; `chain_link_nor.jpg`; made by `tools/make_remastered_props.py fence`) | https://ambientcg.com/view?id=Fence003 | ambientCG (Lennart Demes) | CC0 | 2.3 MB |
| `assets/remastered/sky/kloofendal_48d_partly_cloudy_puresky_4k.hdr` (4096 x 2048 HDRI, cumulus, sun at 48°; CL1's look variant `pch`, graded in the sky shader) | https://polyhaven.com/a/kloofendal_48d_partly_cloudy_puresky | Greg Zaal (original), Jarod Guest (sky edits) | CC0 | 19.7 MB |
| `assets/remastered/sky/qwantani_noon_puresky_2k.hdr` (2048 x 1024 HDRI, clear sky, sun at 50°; CL1's look variant `noon`) | https://polyhaven.com/a/qwantani_noon_puresky | Greg Zaal, Jarod Guest | CC0 | 4.0 MB |

The ground sets were replaced 2026-12-18 for the Pacific coast look (before: Poly Haven asphalt_04, gravelly_sand,
leafy_grass, coast_sand_01, rock_face_03; in the history). Looked at for it: Poly Haven's and ambientCG's asphalt,
ground, grass, rock and sand sets (contact sheets of some 280 materials), the Godot Asset Library and the Godot
Asset Store (no photographed ground, road or cliff materials there: stylised and low-poly kits, single PBR
materials of other kinds).

Downloaded 2026-12-15 through the Poly Haven API (`https://api.polyhaven.com/files/<id>`: `Diffuse`, `nor_gl`, `arm`
at `1k` / `jpg`; `hdri` at `4k` / `hdr`; the clear sky 2026-12-17 at `2k`, enough for a sky without clouds; a second one, drakensberg_solitary_mountain_puresky, was removed with the photographic look variants 2026-12-18). `data/remastered/sets.json` (classes, tile sizes, the albedo maps' mean colours, the
sky's sun position) and `data/remastered/<T>.json` (which game texture becomes which class, the road lines) are our own tables:
they hold material names and numbers we measured, no game pixels.

#### Texture sets of the Reimagined look (`assets/reimagined/`)

Used only by the optional Reimagined look (docs/REIMAGINED.md), all CC0 1.0 (same licence pages as above, read 2026-12-27). Not the
unmodified downloads: `tools/reimagined/pack_textures.py` packed them as `<name>_diff.jpg`, `_nor.jpg` (OpenGL), `_arm.jpg` (AO /
roughness / metal), 1024 px if the table says nothing else; `sets.json` holds the mean colour of each set (our own numbers). 10 MB
with the plant atlas; the trees below come on top. The Reimagined look also reads from `assets/remastered/`: `concrete_wall_008`, `weathered_brown_planks`, `steel`,
`marble_cliff_03`, `dry_ground_rocks` and the sky `kloofendal_48d_partly_cloudy_puresky_4k.hdr`.

| asset | source | author | licence | size |
|---|---|---|---|---|
| `asphalt/` (roads) | https://ambientcg.com/a/Asphalt015 | ambientCG (Lennart Demes) | CC0 | 1.1 MB |
| `slabs/` (pavements, promenade) | https://ambientcg.com/a/PavingStones136 | ambientCG (Lennart Demes) | CC0 | 0.5 MB |
| `paving/` (forecourts) | https://polyhaven.com/a/rectangular_paving | Dimitrios Savva | CC0 | 0.4 MB |
| `granite/` (bands in the paving) | https://polyhaven.com/a/granite_tile_03 | Charlotte Baglioni | CC0 | 0.7 MB |
| `stucco/` (plaster) | https://polyhaven.com/a/white_stucco | Amal Kumar | CC0 | 0.5 MB |
| `sand/` | https://ambientcg.com/a/Ground080 | ambientCG (Lennart Demes) | CC0 | 0.5 MB |
| `sand_wet/` | https://polyhaven.com/a/damp_beach_sand | Dimitrios Savva | CC0 | 0.5 MB |
| `lawn/` | https://ambientcg.com/a/Grass004 | ambientCG (Lennart Demes) | CC0 | 1.4 MB |
| `mulch/` (planting beds) | https://polyhaven.com/a/yellow_flower_mulch | Dimitrios Savva | CC0 | 1.2 MB |
| `roof_tiles/` | https://polyhaven.com/a/clay_roof_tiles_02 | Amal Kumar | CC0 | 0.7 MB |
| `fabric/` (umbrellas, awnings, loungers; 512 px) | https://ambientcg.com/a/Fabric030 | ambientCG (Lennart Demes) | CC0 | 0.3 MB |
| `manhole/` (512 px, cut out) | https://ambientcg.com/a/ManholeCover009 | ambientCG (Lennart Demes) | CC0 | 0.2 MB |
| `grate/` (drains; 512 px, cut out) | https://ambientcg.com/a/Grate001 | ambientCG (Lennart Demes) | CC0 | 0.2 MB |
| `redbark/` (redwood trunks) | https://polyhaven.com/a/metasequoia_bark | Charlotte Baglioni | CC0 | 0.8 MB |
| `palmbark/` (palm trunks) | https://polyhaven.com/a/palm_bark | Charlotte Baglioni | CC0 | 0.9 MB |
| `gravel/` (shoulders) | https://polyhaven.com/a/gravel_ground_01 | Rob Tuytel | CC0 | 1.1 MB |
| `grime/` (the pattern of the dirt on walls and pavements) | https://polyhaven.com/a/dirty_concrete | Rob Tuytel | CC0 | 0.8 MB |
| leaves in `flora/` (cut out, scaled, tinted) | https://ambientcg.com/a/LeafSet022, https://ambientcg.com/a/LeafSet024 | ambientCG (Lennart Demes) | CC0 | in the atlas |

#### Photoscanned plants and things of the Reimagined look (CC0, changed by us)

Poly Haven models (glTF, 1K, with the separate alpha maps), CC0 1.0 (https://polyhaven.com/license, read again 2026-12-27). The models are not in the repository, only what
our tools draw from them or leave of them.

- `sprigs/sprigs_diff.webp`, `sprigs_nor.jpg`, `sprigs.json`, `straw_mat/` (4.0 MB): pictures of small pieces of the plants with their real leaves, rendered by
  `tools/reimagined/bake_sprigs.py` and packed by `pack_sprigs.py`, which also turns the green grass into straw. The leaves of the fan palm among them are our own model.

  | used for | source | author |
  |---|---|---|
  | oak leaves, figs | https://polyhaven.com/a/tree_small_02 | Rico Cilliers |
  | chamise, bare twigs | https://polyhaven.com/a/searsia_burchellii | James Ray Cock (modeling), Jenelle van Heerden (photography) |
  | toyon | https://polyhaven.com/a/searsia_lucida | James Ray Cock (modeling), Jenelle van Heerden (photography) |
  | sage | https://polyhaven.com/a/othonna_cerarioides | James Ray Cock (modeling), Jenelle van Heerden (photography) |
  | dry buckwheat | https://polyhaven.com/a/wild_rooibos_bush | James Ray Cock (modeling), Jenelle van Heerden (photography) |
  | figs, hedges | https://polyhaven.com/a/island_tree_01 | Rob Tuytel (scanning, processing), Rico Cilliers (cleanup, processing) |
  | flowers | https://polyhaven.com/a/leipoldtia_schultzei | Jenelle van Heerden |
  | dry grass, lawn, `straw_mat/` | https://polyhaven.com/a/grass_medium_01 | Rob Tuytel (photography), Rico Cilliers (modeling) |
  | dry grass, `straw_mat/` | https://polyhaven.com/a/grass_medium_02 | Rico Cilliers |

- `things/things.npz` and the picture sets beside it (3.1 MB): stones, branches and technical things reduced to 150 ... 2400 triangles, their pictures to 512 px (`boulder` 1024),
  by `tools/reimagined/pack_things.py`.

  | set | source | author |
  |---|---|---|
  | `boulder/` | https://polyhaven.com/a/namaqualand_boulder_02 | Greg Zaal (photography), Rico Cilliers (modeling) |
  | `stone/` | https://polyhaven.com/a/namaqualand_boulder_05 | Dario Barresi (photography), Jenelle van Heerden (modeling) |
  | `cobble/` | https://polyhaven.com/a/namaqualand_rocks_01 | Greg Zaal (photography), Jenelle van Heerden (modeling) |
  | `branch/` | https://polyhaven.com/a/dry_branches_medium_01 | Rico Cilliers |
  | `aircon/`, `aircon_old/` | https://polyhaven.com/a/exterior_aircon_unit | Monsta3D |
  | `utility/` | https://polyhaven.com/a/utility_box_01 | James Ray Cock |
  | `can/` | https://polyhaven.com/a/metal_trash_can | GurJas Studios |
  | `gutter/` | https://polyhaven.com/a/modular_metal_gutter | Maxim Domnin |
  | `carton/` | https://polyhaven.com/a/cardboard_box_01 | Rahul Chaudhary |

#### Trees of the Reimagined look (CC BY 4.0, changed by us)

**"Gravel Rally tree pack" by Deni S.** (Sketchfab user deni_spa), https://sketchfab.com/3d-models/65da19fc1a4449a988f8dbaf2513ae59,
licensed under CC BY 4.0 (https://creativecommons.org/licenses/by/4.0/; licence read from Sketchfab's public API, December 2026). The author
states that the trees come from their game's own procedural generator, which was AI-generated under their direction, and that the bark
textures are Poly Haven's (CC0). Credit line: *Deni S., Gravel Rally tree pack*.

**We changed the files** (`tools/reimagined/pack_trees.py`, `tools/reimagined/trees.py`): eleven of the 27 trees, summer version only, reduced to
their leaf cards and thicker limbs, then stretched, thinned out and recoloured as sycamores, pepper trees and pines (until 2026-12-27 the live oaks and the chaparral too); the twig
pictures shrunk into one atlas, in which one field was painted anew (redwood sprays, fern, dry grass). Redwoods, Monterey cypresses and gum trees are our own shapes
that use the pack's twigs. The original file is not in the repository.

| asset | what is from the pack | size |
|---|---|---|
| `trees/trees.npz`, `trees/trees_diff.webp` | leaf cards, limbs, twig pictures | 1.5 MB |
| `bark/` (diff, nor; `arm` derived from them) | its cedar bark (Poly Haven, CC0) | 0.3 MB |
| `far/` (`far_diff.webp`, `far_geo.webp`, `far_sun.webp`, `far.json`, `far_fit.json`) | far pictures of the finished trees from eight sides with their depth and normals, and as the sun sees them, drawn by `tools/reimagined/bake_far.py`; partly derived from the pack, partly from the sprigs (CC0, above) | 7.0 MB |

### Third-party code

| code | source | author | licence |
|---|---|---|---|
| the grass blade shader in `remastered_grass.gd` (`SHADER`: adapted, see the file's header and docs/GRAPHICS.md "Remastered", "Grass") | https://github.com/2Retr0/GodotGrass (`assets/shaders/spatial/grass.gdshader`) | Ethan Truong (2Retr0), (c) 2024 | MIT, text in `data/remastered/LICENSE-GodotGrass.txt` |

### Not generated: gaps

| asset | source | state |
|---|---|---|
| the racers' crash body from their PDN | `SIMDATA/CARFAMS/<CAR>.PDN` (Huffman packed, read by EXE `0x1e9cc`; 16.16 at +0x00..+0x10 half extents, inertia, mass) | **not read** (TODO.md, crash mode). `car_model.gd` `_crash_setup` reads only a `"crash"` entry of `gamedata/cars/<CAR>.json` (nothing writes it) and else falls back to the 3D model's box, mass 1, inertia 2 (Viper's PDN: 0.962 / 0.574 / 2.262, mass 1.04, inertia 2.03). The traffic models' masses and inertias are a table in `traffic.gd` (`PDN_BODY`); the racers' could be hardcoded the same way. |

### Analysis output (optional, `--only collision,anomalies`)

| step | output | from | for |
|---|---|---|---|
| `collision` | `gamedata/analysis/<T>_collision.glb` | `gamedata/tracks/<T>/<T>_road.json` (`collision_glb.py`) | Blender overlay over the track glb, `verify/collision_overlay.gd` |
| `anomalies` | `gamedata/analysis/<T>_anomalies.txt` | `gamedata/tracks/<T>/<T>_road.json` (`track_anomalies.py`) | reading (phantom collision, TODO.md) |

## Single commands (reference)

What the script runs per unit, by hand (from the repository root; `<game>` = the game folder):

```
# car specs: the PBS files are on the CD only
mkdir -p /tmp/nfsse-pbs && bsdtar -xf NFSSE.iso -C /tmp/nfsse-pbs SIMDATA/CARSPECS
python3 toolkit/nfsse/pbs.py export /tmp/nfsse-pbs/SIMDATA/CARSPECS gamedata/cars
python3 toolkit/nfsse/bnk.py export <game>/SIMDATA/SOUNDBNK gamedata/cars/sounds
python3 toolkit/nfsse/dash.py export <game>/SIMDATA/DASH gamedata/cars/dash          # [cars ...]
touch gamedata/cars/dash/.gdignore
python3 toolkit/nfsse/cfm.py export --no-low <game>/SIMDATA/CARFAMS gamedata/cars/model   # [cars ...]
python3 toolkit/nfsse/maskhi.py <game>/SIMDATA/MISC/MASKHI.FSH gamedata/cars/hud
# per track, e.g. AL1 / TR7
python3 toolkit/nfsse/tri.py export <game>/SIMDATA/MISC/AL1.TRI gamedata/tracks/AL1/AL1_road.json
python3 toolkit/nfsse/fam.py horizon <game>/SIMDATA/ETRACKFM/AL1_001.FAM gamedata/tracks/AL1/AL1_horizon.png
python3 toolkit/nfsse/fam.py anim <game>/SIMDATA/MISC/TR7.TRI <game>/SIMDATA/ETRACKFM/TR7_001.FAM gamedata/tracks/TR7
# a texture variant (V = T or R), e.g. CL1 T: textures + map.json, horizon, (anim if the track has animated props)
python3 toolkit/nfsse/fam.py textures <game>/SIMDATA/NTRACKFM/CL1_T01.FAM gamedata/tracks/CL1/var/T
python3 toolkit/nfsse/fam.py horizon <game>/SIMDATA/NTRACKFM/CL1_T01.FAM gamedata/tracks/CL1/var/T/CL1_horizon.png
touch gamedata/tracks/CL1/var/T/.gdignore
# track model + the list of terrain strips over far road
python3 toolkit/nfsse/track_glb.py export <game>/SIMDATA/MISC/CL3.TRI <game>/SIMDATA/ETRACKFM/CL3_001.FAM gamedata/tracks/CL3/CL3.glb
python3 toolkit/nfsse/track_glb.py overlaps <game>/SIMDATA/MISC/CL3.TRI <game>/SIMDATA/ETRACKFM/CL3_001.FAM gamedata/tracks/CL3/CL3_overlaps.json
# check: the 001 export equals the glb's textures
NFSSE_GAME=<game> python3 verify/textures_001.py
# analysis (from gamedata/: the tools read tracks/<T>/<T>_road.json in the current folder)
cd gamedata
python3 ../toolkit/nfsse/collision_glb.py [TR1 ...]     # gamedata/analysis/<T>_collision.glb
python3 ../toolkit/nfsse/track_anomalies.py [TR1 ...]   # gamedata/analysis/<T>_anomalies.txt
```


## Read from the game folder directly (not exported)

The EXE comparisons in `verify/emu/` read `NFSSE_GAME` themselves: `NFS.EXE` (the tested 86f8 EXE; `le.py` caches
its fixups in `toolkit/nfsse/fix.pkl`, ignored) and `SIMDATA/MISC/<T>.TRI`. See `verify/README.md`.

## Ignored by git (EA-derived or local)

`gamedata/` as a whole: `gamedata/cars/`, `gamedata/tracks/` (all exports above, the editor's `.import` files and extracted glb textures, `gamedata/cars/<CAR>_tuned.json`
written by "Export JSON"), `gamedata/analysis/`, `gamedata/build_manifest.json`; also `verify/emu/out/` (venv, traces),
`toolkit/nfsse/fix.pkl`, `.godot/`, and the game file extensions (`*.PBS`, `*.TRI`, `*.FAM`, ...). A worktree links
`gamedata` from the main checkout (the `gamedata` pattern covers the link).

## Order and dependencies

`pbs`, `bnk`, `dash`, `cfm`, `hud` and `road`, `horizon`, `glb`, `anim`, `variants` are independent of each other; each reads
only the game files. `materials` checks against the `cfm` export, `collision` and `anomalies` need `road`. The
frames of `anim` must come from the texture family the glb was made from, else frame 0 differs from the glb's
picture (`verify/prop_anim.gd` checks frame 0 against the glb with a small tolerance): the glb uses
`ETRACKFM/<T3>_001`, and so do `horizon` and `anim` since 2026-12-05 (before: `R01`, TR5 `M01`; the frames and
horizon pictures are byte-identical, the horizon JSON differs in `source` and, on AL2 / AL22, in the centre row:
`001` 82, `R01` 104, so the AL2 picture now sits 22 rows (44 screen rows) lower, as the English game draws it; TR5's
row is not used, it is a circuit). `variants` replaces textures by the glb's material names: `fam.py textures`
names and decodes them as the converter does; `verify/textures_001.py` checks that the `001` export reproduces the
glb's textures (all 17 models pixel-identical except TR2 `ga00`, whose attached palette in `001` is broken: the glb
takes the listed `!pal` there, as the converter did).

## Known gaps and caveats

- The glb textures, horizon and animation frames come from `ETRACKFM/<T3>_001.FAM` (English signs). The `T01` and
  `R01` variants are applied at run time by material name (step `variants`); `M01` (mirror cheat: the track is
  mirrored, signs mirrored) is not supported. A variant lacks a few textures (TR4 `GA00`, CY2 `left` / `rite`,
  TR1 R `cutp`): those keep the `001` texture. The track model is made from `ETRACKFM` only (no language variants).
- PNG bytes depend on the Pillow version (zlib settings); pixels do not. The script's own exporters gave PNGs
  byte-identical to the ones in use with Pillow 11.3.0 / numpy 2.0.2.
- `gamedata/cars/model/<CAR>/<CAR>.json` exported before the toolkit's wording change differ from a fresh export in the
  `axes` text only ("the sandbox" -> "NFSSE Reloaded").
- `NTRACKFM/TR8_R01.FAM` has no TRI and is not used.
- The hi-res HUD variants (`MASKHJ` / `MASKHK`, Enhanced patch) are not used: `hud.gd` scales the 640x480 one.
