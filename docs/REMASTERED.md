# NFSSE Reloaded – Remastered tracks: playbook

How the Remastered version of CL1 (Coastal 1) was built in the session of 2026-12-15 … 2026-12-18, which rules apply,
what failed and why, and how to do the next track with agents. Written for the owner and for agent briefs.

> **Naming: before 2026-12-28 this look was called "Reimagined"** (and until 2026-12-21 "modern"). Older notes, commits, branches and
> screenshots that say "Reimagined" mean it; today's Reimagined is the invented
> world of [REIMAGINED.md](REIMAGINED.md). `--modern` is still accepted as an alias of `--remastered`.
>
> "Remastered" = the track world that follows the original (ground, sky, sea, landscape, props, vegetation). "Modern" /
> "Look: Modern" = only postfx's film curve and grade.
> Open points and the decided departures from classic: [REMASTERED_TODO.md](../REMASTERED_TODO.md).

Out of scope here: postfx fine tuning (AA modes, SSAO, bloom, speed blur, film curve) and the car materials. Both
apply to Remastered tracks but are track-independent; see docs/GRAPHICS.md "Car materials" and docs/LIGHTING.md.

---

## 1. Goal and art direction

- **"NFSSE, but as a modern racing game."** Benchmark: Forza Horizon 5/6, The Crew Motorfest, NFS Hot Pursuit
  Remastered, Burnout Paradise Remastered, GT7. NOT photorealism and NOT a neutral photographic grade.
- **Stylised hi-fi remaster, "1996 as you remember it":** keep and push the original track's identity (its palette,
  sky, landmarks, layout, signs), rendered with modern light, materials, geometry and density. Saturated "postcard"
  daylight: a hero sky with cumulus and a deep blue zenith, warm ground against blue sky, high local contrast, no haze
  veil, no lifted blacks, dark road with crisp markings framed by a lively edge.
- **Per track, write down a reference look first** (owner + art-director agent). CL1's was "Pacific Coast Highway /
  Big Sur": golden-dry and green hills, turquoise shallows, deep blue Pacific, chaparral, cypress/oak/palms.
- **The art-direction review** (an independent agent that only gets the question and renders its own 25–40 shots,
  classic vs Remastered) was the most useful single step of the session: it found that the photographic variants were
  the wrong direction, that the sky carries the identity, and that the shoulder competed with the road. Do one per
  track early (after the first ground/sky pass) and again near the end. Brief it NOT with our conclusions.
- **Classic is the reference, every round.** The goal is the classic track, remastered: its layout, palette, sky,
  landmarks, vegetation types, the feel of each stretch. In the CL1 session we lost sight of it for long stretches
  (green hills turned gold, the original's dark cobbled shoulders became beige, invented towns and hills, dry red
  trees) without anyone deciding it. Rules:
  - Every screenshot set shows **classic next to Remastered** at the same spot (same `--seg`, camera, time), not
    only before/after of the last round.
  - Keep a per-track **classic reference sheet** (Phase 0): 8–12 classic shots of characteristic spots with a short
    description of what defines each (colours, landmarks, mood). Agents read it before every round.
  - **Departures from classic are explicit decisions by the owner**, recorded in the track's section of
    REMASTERED_TODO.md under "Decided departures" (what, why, date). An agent that changes the character of a stretch
    (colour of a surface, adds/removes landmarks, invents scenery, changes the time of day/weather feel) must name it
    as a proposed departure in its report instead of just doing it.
  - The art-direction review checks fidelity to classic as a separate point: "what of the original is lost or
    changed, and was it decided?"
- **Consistency beats detail.** Mixed eras (1996 sprites next to scanned 3D trees next to a photo-graded sky) read
  as three different games. Every asset class must reach the same standard, or the weakest stays visible.
- **No "big green blobs".** Simplified cluster-card plants were rejected by the owner; plants must keep a real,
  readable silhouette and inner structure.

## 2. Hard rules (owner decisions; put them into every brief)

**Product**
- Remastered is optional and default off (`--remastered` / panel). With it off the picture is exactly as before
  (pixel-identical where measured). Physics, AI, collision and sound are untouched: everything is visual only.
  Props that move keep the game's collision position (`TrackRoad.prop_pos`); a visual offset is allowed and must be
  stated.
- Data-driven per track: generic code, one table `data/remastered/<T>.json`; shared catalogue `data/remastered/sets.json`.
- **No EA data in the repo, ever.** Game-derived data (textures, horizon pictures, upscaled game textures, the
  extracted horizon silhouette) is produced locally at build/load time from the CD ISO (see ASSETS.md, build_assets.py)
  and stays git-ignored (`gamedata/tracks/`, `gamedata/cars/`). Only generators, tables and own/third-party assets are committed.
- **Third-party assets:** CC0 preferred; CC BY and MIT ok; every asset recorded in ASSETS.md (author, source URL,
  licence). No NC/ND/"engine-only"/"no redistribution" licences: Megascans/Fab, SpeedTree, The Grove, BlenderKit
  "Royalty Free", Synty, FoliMesh are excluded (they forbid raw files in a public repo). Search Poly Haven,
  ambientCG, the Godot Asset Library and the Godot Asset Store (the last two had no usable photographed sets for CL1),
  Sketchfab CC0/CC BY (e.g. e-on's PlantCatalog, CC BY, has the real palm species). Overview of sources and licences:
  workspaces/asset-research/vegetation.md (owner's workspace, not in the repo).
- Repo size: keep sets at 1K (2K only where it shows); CL1 ended at ~91 MB in assets/remastered/. JPG albedo/normal is fine.
- README "Improvements over the original": one terse, plain bullet per new feature (US English, no knobs).

**Performance (owner's machine: Ryzen 9850X3D, RX 9070 XT, plays at 5120×1440)**
- Target: on average PCs ≥ 100 FPS at 2560×1440; on the owner's machine about 160 FPS at 5120×1440 (CL1 ended at
  ~156–170 standing, ~120 driving through the densest stretch, 210–285 at 2560×1440). Measure with the probe (§6),
  never guess; add quality knobs instead of silently lowering quality.
- AA is FSR 2 at native resolution (default since 2026-12-17). TAA was rejected (soft, smeared trees), MSAA is calm
  but loses in motion. **Consequence for assets:** no sub-pixel geometric detail that flickers under FSR 2's jitter
  (see §5 "Foliage").

**Process**
- One worktree/branch per session (owner's workspace: workspaces/<topic>/nfsse-reloaded with toolkit/, gamedata/
  copied and `--import` run); agents run **strictly one after another** in it (two agents on
  "disjoint files" still broke each other's screenshots and scripts).
- Coding by agents, model Opus by default; Fable only for genuinely complex work, agreed with the owner.
- Before each agent: impact / effort (scope, files, what to retest; never time) / risk + a short test plan; the owner
  decides the scope. Defaults: 2–5 targeted screenshots, the directly affected verify checks, no run_all.sh unless
  shared/physics code changed.
- Windowed Godot only through `.claude/tools/bg_godot.ps1` (owner's workspace, not in the repo; hidden desktop, muted, no pad). "Before" shots from a
  `git archive` export in the scratchpad, never by swapping files in the shared worktree.
- The owner judges look and motion in game (flicker, popping, speed sensation). Agents report honestly what they could
  not judge from stills.
- No merge into main before the owner's in-game check and explicit OK.

## 3. Architecture (what exists after CL1)

| Module | Table key(s) | What it does |
|---|---|---|
| `remastered_material.gd` | `materials`, `look`, `sky` | Ground shader for every mapped game texture: world-space (top / triplanar) PBR set over the game texel ("Original ↔ photo", default 0.2; per-class `photo` share), procedural road lines, shoulder synthesis, macro colour, `unify`, stochastic rock; HDRI sky (zenith grading, `sun_cap`, `sun_disk`); look variants (`pch`). Shares `TrackMaterial.TRACK_LIGHT`. |
| `remastered_props.gd` | `props`, `plant_ground`, `keep` | Game sprites → 3D models (plants: model → coarse model → octahedral impostor, per-pixel dissolve), built props (lamps, poles, parasols), 3D signs carrying the original sign picture; plants moved off gravel/asphalt; `thin`; tints and colour variety. |
| `remastered_rails.gd` | `rails` | Guard rails (W-beam, timber posts) and chain-link fences swept along the game's rail/fence polygons, which are hidden. |
| `remastered_posts.gd` | `posts` | Delineator posts along the road edge (spacing/side rules). |
| `remastered_grass.gd` | (class `grass`, look `grass`) | Blade grass (adapted GodotGrass, MIT) on grass-masked ground, camera-centred chunks, terrain-normal lighting, fade into the ground. |
| `remastered_scatter.gd` | `scatter` | Bushes and rocks on slopes beyond the road's walls (MultiMesh + impostors). |
| `remastered_forest.gd` | `forest` | Replaces painted tree walls with a forest (rows, undergrowth, 6 species, one matte shading at all distances). |
| `remastered_horizon.gd` | `horizon` | Distant 3D landscape ring to 15 km (skirt from the outer terrain edge/wall foot, near/far grids, silhouette from the game's horizon picture where it shows land, woods, towns, aerial perspective). |
| `remastered_ocean.gd` | `ocean` | Water shader on the game's sea strip + a masked sea plane to the horizon (land mask by flood fill), shallows, glitter, surf, wet sand. Main also has a "lake" kind (AL2/AL22). |
| `remastered_smooth.gd` | – | Smooth terrain normals with a 38° crease angle (normals only, cached). |
| `data/remastered/sets.json` | `classes`, `models`, `skies`, `paint` | The catalogue: ground classes (sets, tile, projection, tint, photo, unify, stochastic, macro), plant/prop models (file, LOD, near, tint, crown), skies. |
| tools | – | `tools/make_remastered_props.py` (reduce models, generate palm/bush, presets, `mips` fixing leaf textures), `tools/bake_impostors.gd` + `tools/pack_impostors.py` (front cards and octahedral atlases), `build_assets.py --only upscale` (Real-ESRGAN ncnn-vulkan, optional, local). |

Switches for A/B: `--remastered`, `--nohorizon`, `--noforest`, `--nosmooth`, `--noupscale`, `--remasteredmix=<k>`,
`--grass=<k>`, `--lod=<k>` (plant detail distance, default 4.25), `--lookvar=<name>`, `--noocta`, `--noleafmips`,
`--plantshadows=full`. Panel: tab "Track look".

## 4. Recipe for a new track (phases, in this order)

Work one phase per agent round; owner looks at screenshots (and plays) between rounds. The order below is the
improved one from the retrospective (§8): the frame (survey, reference look, AA/performance budget, asset intake)
comes before any material work.

**Phase 0 – Survey (one analysis agent, no code)**
- List every glb material/texture of the track with a crop: classify (asphalt, shoulder/gravel, grass, rock, sand,
  concrete, painted pictures like sea/tree walls/billboards, emissive). Watch for misleading textures (CL1's golden
  hilltop texture had been mapped to "sand" — check heights: sand only near sea level).
- Props inventory: sprite types and counts (CL1: 827 props; 4 types made up 639), which glow/animate, which are hittable.
- Rails, fences, walls, tree walls, buildings, billboards, water (sea/lake), the horizon picture (land silhouette or
  sea only? CL1's horizon is sea all round; AL1/CY1 have mountains/skyline), variants T/M/R.
- Classic reference sheet: 8–12 classic shots of characteristic spots (`--seg`, camera noted) with what defines each.
- Define the reference look with the owner (photos/places), and run the first art-direction review on classic.
- Fix the frame: AA mode (FSR 2), performance budget and test resolutions, the owner's drive-test route; asset
  intake checklist (licence, leaf alpha present, mipmaps + coverage fix, LODs, octahedral impostor, triangle budget,
  material maps, parity check).

**Phase 1 – Sky and light** (first: it defines the palette the ground is judged under)
- HDRI with cumulus (CL1: Poly Haven kloofendal_48d_partly_cloudy_puresky), graded: `zenith` towards the classic
  sky's hue (measure it: CL1 classic 229°, Remastered 222°), `sun_cap` against the white aureole, `sun_disk` at the
  scene light's direction. Rotate the HDRI so its sun heading matches; keep the scene sun consistent with shadows and
  sea glitter. Landscape HDRIs (with hills/coast in the photo) failed: no parallax, photo foreground, clashes with the
  ocean.
- Look variant per track (`look` in the table; CL1: `pch`): saturation ~1.1, greens towards gold (`green_hue`),
  no lifted blacks, less haze, crisp AgX curve. Photographic variants (desaturated, SSIL, ground bounce) were the
  wrong direction and were removed.

**Phase 2 – Ground**
- Mapping table `materials` → classes; pick CC0 sets that fit the reference look (CL1: ambientCG Asphalt031,
  Poly Haven dry_ground_rocks for shoulders, ambientCG Ground037 grass, Poly Haven marble_cliff_03 rock, ambientCG
  Ground093C sand).
- The game texture stays the structure ("Original ↔ photo" 0.2 globally; per-class `photo` where the game picture is
  weak, e.g. shoulders 0.8). Pure photo sets looked generic and lost the track's painted detail (v1); pure game
  texture looked pale/pixelated (v2).
- Road lines: generate them crisp from the table's line ranges (re-measure ranges incl. faded dash ends).
- `unify` for grass classes (one colour across strips at each texel's own brightness) + `macro` patches across strip
  borders — otherwise every strip border shows as a hard line.
- Shoulders: darker, lively (grass growing in, tyre tracks, stones at the asphalt edge); a wide flat bright shoulder
  competes with the road.
- Rock: `stochastic` offsets along dark joints + streaks; one tiled set reads as a "2000s game maker".
- Optional upscaling of game textures (Real-ESRGAN x4plus for terrain; x4plus-anime for flat sign graphics): helps
  pixelation, but upscaled asphalt looks painterly — prefer photo detail there.

**Phase 3 – Props**
- Plants: real models (Poly Haven CC0; reduce with make_remastered_props.py) or generated (the palm); scale to the
  sprite's height; turn per instance; `plant_ground` moves plants off gravel/asphalt; `thin` for too-dense walls of
  trees beyond the barriers.
- Signs: 3D plate/post carrying the ORIGINAL sign picture (upscaled with the anime model); a sign seen from behind in
  the game is a mirrored sprite — handle the mirroring.
- Lamps: built 3D lamps whose lens sits exactly at the lamp light position (data/lights/street_<T>.json); banners keep the
  original artwork on cloth. Buildings/billboards stayed original on CL1 (still the weakest element).
- Material maps for everything (CC0 metal/wood sets); no plastic-looking defaults.

**Phase 4 – Barriers and near field**
- Rails along the game polygons' lower edge (curve through every original corner, no drift into the road), timber
  posts on CL1; fences with a real chain-link texture (ambientCG Fence003) and a far dither. Hide the game polygons
  (render layers 0, nodes stay).
- Delineator posts every ~24 m (denser in bends), not on promenades/at rails — framing and speed sensation.

**Phase 5 – Vegetation**
- Blade grass on grass masks only (never road/verge margin/sand/sea/steep faces); dense near (≈336 blades/m²),
  terrain-normal lit, ground-coloured, fading into the ground by ~125 m.
- Slope scatter (bushes/rocks) beyond the walls; forest replacing painted tree walls (ground starts at the wall foot;
  rows + undergrowth; several species in stands; one matte shading at every distance so approaching shows no light change).
- Colour: one regional palette, per-species tones, per-plant and patchy hue/value/saturation variety, ~10 % dry
  (yellowed/reddish) plants; grass blades matched to the ground.

**Phase 6 – Water and distant landscape**
- Sea: water shader on the game's sea strip + masked plane to the horizon; turquoise shallows ~150 m; don't
  oversaturate (CL1 was reduced ~25 %). Lakes use the "lake" kind (main).
- Landscape ring: starts at the real ground edge (wall/fence/tree-wall foot, not their tops: CL1's fence bug), only
  on the land side, colours/patches identical to the track's grass (no own "sand/dry" colours on hills), soft
  junction; silhouette from the game's horizon picture where it shows land (colour heuristic: verify per track; it
  misread AL1's blue mountains and CL2/CL3's yellow evening skies); invented hills/towns only with the owner's OK.
- The track's own meshes end at 3 km; a coarse stand-in strip continues.

**Phase 7 – Terrain smoothing** (normals only, crease 38°, cached; never move vertices — physics/effects read the glb).

**Phase 8 – Review, performance, stability** (see §6): art-direction review, perf probe at 5120×1440 and 2560×1440,
flicker probe on plants, LOD checks, owner's drive test.

## 5. Lessons learned (what went wrong and the fix)

**Foliage and FSR 2**
- Poly Haven glTF plant downloads lack the separate leaf alpha map → every leaf card an opaque black-edged rectangle
  ("almost black bush"). Merge the alpha into the colour map (make_remastered_props.py).
- Imported plant textures had mipmaps off → crowns speckled/flickered; turning them on needs fixes: fill colour
  under transparent texels, fill roughness outside leaves (0 = mirror → bright specks), measured alpha threshold per
  mip level (`leaf_alpha.json`), `far_fill` per model. Tool: `make_remastered_props.py mips`.
- FSR 2 flickers on static photoscanned plants: leaves are tiny geometry (2–4 px at 30 m); shader tricks (mip bias,
  alpha) don't reach geometry. Measured with the flicker probe; cluster-card bushes halved it but looked like blobs
  (rejected). What worked: octahedral impostors (64 views, albedo+normal+depth+mask, lit with the model's light) so
  plants can switch to cards earlier without a light jump, plus leaf mipmaps.
- Front-only impostor cards cause a visible lighting/"transparency" jump when switching (owner: popping at 50–100 m);
  octahedral impostors + per-pixel dissolve + `--lod` 4.25 (models to ~340 m) solved it.
- Popping/disappearing at screen edges: wrong AABBs of vertex-displaced MultiMeshes and whole chunks switching
  model ↔ card at once with different box centres → per-instance switch in the shader, correct boxes. Hitches every
  24 m: GPU readbacks while planting chunks → read once at load, plant grass in a worker thread.
- Shadows of thousands of plant models were the biggest GPU cost (10.7 M triangles) → shadows from the cards.
- Crown normals calm the light but make crowns "green balls" → inner shadow/clump/rim terms (in `pch`), keep some
  leaf detail near.
- Grass as crossed tuft cards looked "lieblos" (odd brightness, polka dots) → blade grass lit with the terrain normal.

**Ground and landscape**
- Misclassified texture (hill crackle as sand) → beige band with a hard line; check class vs height (verify does).
- Each strip keeping its texture colour → hard lines between strips → `unify` + world-space macro patches.
- Landscape skirt started at the fence top → ground at fence height hid the hotels → start at the foot of
  near-vertical outer strips.
- Painted tree walls (sprites/textures) under 3D trees read as "hedge with trees on top" → forest replaces the wall.

**Look**
- First versions were pale/washed out (too much sky reflection/specular on ground) → reduced.
- Photographic grading made the 1996 assets look worse and lost "radiant PCH" → postcard grade.
- Sky without clouds/too cyan lost the identity → cumulus HDRI graded to the classic hue.

**Workflow**
- Long-lived parallel branches (look, forest, foliage, horizon …) cost merge rounds → one branch per session.
- Agents sharing one worktree broke each other's shots → strictly sequential.
- Measure GPU per part (perf probe) before optimising; FPS from screenshots of a busy machine are noise.

## 6. Verification and tools

- `verify/remastered_surfaces.gd -- --track=<T>`: classification/grip identical with and without the look, props/rails/
  ocean/grass/forest present only with it, no plants inside the road walls, sand only at sea level, no landscape above
  half a wall's height behind walls.
- `verify/remastered_lod.gd -- --track=<T> --remastered`: dissolve distances, ranges and boxes, impostor fit.
- `verify/impostor_parity.gd` (window): model vs card brightness under several sun directions.
- `verify/prop_anim.gd --check`: animated/knockable props.
- `src/debug/flicker_probe.gd` + `src/debug/flicker.py` (`--flicker`, window): frame-to-frame instability of a still
  picture per suspect; report hard-flicker share (>24 levels), measure with wind off.
- `--perf` (perf_probe.gd, window): per-part GPU/CPU ms, draw calls, primitives; `--perfsize=5120x1440`.
- Inspection camera: `I` in game; `--inspect=<dist>,<yaw>,<pitch>[,<fov>] --inspectat=…`, `--inspectpose=…`.
- Shots: `--track=<T> --remastered --seg=<n> [--shotlat=<m>] [--lookback] --stand --nopanel --nodebug --nodebugmap --nohud --shot=<png>`.
- run_all.sh only when physics/shared code changed.

## 7. Agent brief template (per phase)

```
Context: NFSSE Reloaded (Godot 4.7), Remastered track <T> (optional, default off). Read docs/GRAPHICS.md
"Remastered", docs/REMASTERED.md (this playbook), data/remastered/<T>.json, data/remastered/sets.json.
Workspace: workspaces/<topic>/nfsse-reloaded (the only one; you are the only agent there).
Reference look: <one paragraph>. Classic reference sheet: <path>; decided departures: REMASTERED_TODO.md <T>.
Owner feedback for this round: <quotes>. Any change of a stretch's character vs classic = a proposed departure in
the report, not done silently.
Do: <phase items>. Rules: §2 of the playbook (visual only, off = unchanged, no EA data, licences+ASSETS.md,
README bullet if new feature, docs/knobs in GRAPHICS.md, no artificial limits for merge convenience).
Checks (agreed): <shots: classic | before | after at the same spots, names, folder>, <verify scripts>, <perf/flicker if relevant>; windowed runs only via
bg_godot.ps1; before-shots from a git archive export.
Git: commit per item on <branch>, English, no Co-Authored-By/session links/model names; do not push or merge.
Report: what changed, sources/licences, numbers, screenshot paths, honest assessment, open issues.
```

## 8. Retrospective of the CL1 session (process, not technique)

**What worked**
- **Short rounds:** one agent round, a few targeted screenshots, the owner's reaction, the next round. Most good
  decisions came from the owner's eye on a concrete picture ("the roads lose their structure", "green lumps",
  "mirror blob"), not from up-front plans.
- **Measure, then fix:** the perf probe, the flicker probe, impostor parity and the LOD checks turned arguments into
  numbers and twice overturned the obvious explanation: the flicker was FSR 2 on leaf geometry, not wind or the dissolve;
  the mirror blob was a doubled ground term, not the coat. Diagnosis rounds without fixes were worth it.
- **Independent art-direction reviews** with no conclusions in the brief: they reset the direction (stylised postcard
  instead of photographic) and named the biggest levers.
- **Switches for every part** (`--nohorizon`, `--noforest`, `--lookvar`, `--lod`, …): A/B in game and in agents'
  flag-only shots made causes easy to isolate.
- **The inspection camera:** close-ups made the car paint problems visible and judgeable.
- **The asset research agent:** it settled the licence question (no free AAA vegetation in a public repo) before more
  time went into searching.

**What did not work**
- **No reference look up front.** We started with "modern = photoreal", built photographic sets and two
  photographic look variants, then reversed to the stylised postcard direction after the review. The review and the
  reference look belong at the start.
- **Judging from standing stills for too long.** Popping, flicker, hitches and the speed feel only showed when the
  owner drove. Several rounds polished stills that motion later invalidated.
- **Performance and AA decided late.** Plant assets were chosen and tuned before FSR 2 became the default; its jitter
  made the photoscanned leaves flicker, which cost four rounds (mipmaps, cluster bush, impostors, LOD). Fix the AA
  mode and the performance budget first, then pick assets that survive them.
- **No asset intake check.** Missing leaf alpha in Poly Haven glTFs and plant textures without mipmaps were found
  only when things looked wrong, rounds later.
- **Classic forgotten.** Comparisons were mostly "last round vs this round"; classic shots appeared only in the two
  reviews. So the character drifted unnoticed (gold instead of green hills and lawns, beige then brown shoulders,
  invented landscape, dry red trees). The owner: departures are fine, but as explicit decisions.
- **Survey skipped.** The distant landscape was built on the assumption that CL1's horizon shows land; it is sea all
  round, so the landscape is invented. The "sand" hilltop texture was mapped without checking heights. A Phase 0
  survey would have caught both.
- **Detours:** AI-upscaling of game textures (painterly asphalt), landscape HDRIs, cluster-card bushes, TAA: each
  was a reasonable test, but could have been ruled out faster with one targeted still or a quick check against the
  art direction.
- **Global changes without checking other tracks and the classic look.** The coat limit 0.3 and "horizon in coat"
  were tuned on CL1 Remastered only; AL1 classic turned into a mirror. The art director had warned. Every change to
  shared code needs one classic shot on another track.
- **Coordinator claims without checking the code** (I claimed the paint had no clear coat; I assumed CL1's horizon
  showed land). Read the code/data before stating how something works.
- **Too many parallel branches and two agents in one worktree.** Seven feature branches needed merge rounds; the
  long-lived branch diverged from main (main re-tuned the paint and changed the car shaders meanwhile), which made
  the final merge the hardest step. Agents sharing a worktree broke each other's shots.
- **Fable kept running** for rounds that Opus would have handled; the request covered one task only.
- **Knob growth.** Every round added knobs and long doc sections; the docs are thorough but hard to read. Prefer
  fewer, well-chosen defaults and move experiments' knobs out once decided.

**Better order for the next track**
1. Survey (textures, props, walls, water, horizon, variants) + reference look + art-direction review of classic.
2. Fix the frame: AA mode (FSR 2), performance budget and test resolutions, the drive-test route for the owner.
3. Asset intake checklist for every imported asset: licence, alpha present, mipmaps on with coverage fix, LODs,
   octahedral impostor baked, triangle budget, material maps, a parity check.
4. Sky and grade first (they define the palette), then ground under the final light.
5. Props and vegetation with the LOD/impostor strategy built in from the start (not added later).
6. Water and distant landscape, then smoothing.
7. Every round: classic next to Remastered at the same spots, departures from classic named and decided by the owner,
   a short drive by the owner or a captured drive, one classic shot on another track, the perf probe
   when anything heavy changed.
8. Merge into main often (behind the switch) instead of one long-lived branch.

## 9. CL1 status and known limits (as of 2026-12-18)

- Done: ground, sky, postcard grade, shoulders, rails/fences/posts, palms/trees/bushes/signs/lamps (3D),
  grass, scatter, forest, sea to the horizon, distant landscape with invented hills/towns, smoothing, impostors.
- Weakest left: hotel facades and billboards (low-res boxes/sprites), palm model shape (generated, vs scanned trees),
  3D grass not following grass grown into the shoulder, T/R variants keep the day sky, the promenade lawns are now
  gold (unify; can be excluded), invented landscape on CL1 (the original horizon is sea only).
- Next track candidates: AL1 or CY1, whose horizon pictures really show mountains/skyline — the silhouette path of
  the distant landscape gets its first real test there.
