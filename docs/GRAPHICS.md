# Graphics: light, camera, car model, materials

The rendering side of NFSSE Reloaded: what follows the game and what is modernised. Physics, sound, tracks, cockpit and
HUD are in [PORT_STATUS.md](PORT_STATUS.md); setup, controls and options in [SETUP.md](SETUP.md).

## Light and camera

Every lighting knob (constants, data files, sliders, command line, checks) in one table: [LIGHTING.md](LIGHTING.md).
This section and the light sections below keep the research and the reasoning.

The game draws its textures unlit. NFSSE Reloaded keeps a sun with shadows, balanced so that a lit, level
surface shows about the texture's own colour (sun 0.8 at 50° elevation + neutral white ambient 0.4), with a
linear tonemapper at exposure 1: no filmic or AgX desaturation, and the horizon picture passes through
unchanged like the track (since 2026-12-16 the Look "Classic"; the default "Modern" puts an AgX film curve, a base
grade and a vignette on top, calibrated so a lit level surface keeps its brightness: LIGHTING.md 1.11.7). Shadows keep the ambient part (40 %). The sun's shadow uses small biases (0.02 m,
normal bias 0.5, more at a low sun: LIGHTING.md 1.5.1), so the car's shadow meets the tyres (Godot's defaults 0.1 / 2.0 over
100 m left a visible gap). Values at the top of `scene_light.gd`.

Light scene per track (Reloaded only, `scene_light.gd` `LIGHT_SCENE`, `apply`): a factor on the ambient and one on
the sun per track, 1.0 for every track not listed (and the test ground). TR3 ambient 0.75 and TR4 ambient 0.6 are
untuned starting guesses (the author found the ambient too high on most tracks, TR3 and TR4 above all; TR1 is right
as it is). On top, the game panel's "Ambient" slider in the light group (yellow, 0 ... 1.5 × the track's value,
default 1; `--ambient=<k>`; the label shows the resulting energy, e.g. TR4 at 1.0: 0.6 × 0.4 = 0.24) changes the
ambient at once. Everything lit by the scene follows: track, props and the car (their materials take the
environment's ambient), the "Reflect scenery" probe (rendered with it), the mirror's tunnel environment, the coat's
sun glint (sun factor). The sky shader does not use the ambient. In tunnels the sun is not changed; deep in long
tunnels the ambient is lowered relative to the track's value (tunnel darkness, docs/LIGHTING.md 1.1.1), because the
road textures no longer carry the game's painted roof shadows (the toolkit's glb gives those darker copies their
open-road twin; under bridges and arches the real sun shadow alone darkens the road; the walls of CY1 ... CY3 lost
their painted shade the same way, LIGHTING.md 1.1.1). Note: with less ambient
the shadows get darker (they keep the ambient part only) and a level sunlit surface is darker than the texture's
own colour (sun 0.61 + ambient). Two optional fields per track (none set yet; the owner tunes them with the sliders
first): `"brightness"` (default 1.0) and `"contrast"` (default 0.0), see the next two paragraphs.

Texture variants (Reloaded, 2026-12-05; knobs and per-track values: LIGHTING.md 1.7 / 3.6). The game has an evening /
weather texture set per track (`T01`, switched in the track menu) and the rally cheat's (`R01`); the "Variant" selector
(`--variant=T|R`) swaps the glb's textures for them by material name (toolkit `fam.py textures`, the converter's names
and decoding: the `001` export is pixel-identical to the glb's own textures on all 17 models, except TR2 `ga00`).
Reasoning for the light: the T textures hardly darken (mean ±1, toolkit FORMATS.md), so the evening look must come from
the light; the T horizons show where the bright sky is, so the sun's heading and (low) elevation are read from the
picture's brightest / warmest spot with the same mapping the sky shader uses (heading = x / width × 180°, rows above
the skyline -> elevation by the chase view's projection). That makes the shadows fall away from the glow in the
picture. A real elevation of 1 ... 3° (CL2, CL3: the sun on the sea line) would leave the ground unlit (sun × sin 2°)
and stretch every shadow over the road, so it is clamped to 6 ... 20°. Overcast pictures (TR1, TR2, TR3, TR7) get a
flat grey light instead (weak sun, flattened shadows): their sun disc, where there is one, sits low in grey haze. The
haze colour is sampled from the shown picture, so it follows the variant; a few T skylines are a dark rock band or a
glare line, there it is set by hand. The variant's alpha masks, emissive masks and far-glow peaks are rebuilt from its
own textures (the swap runs before `_fix_alpha_materials` / `TrackMaterial.apply_to`); runtime-loaded PNGs get mipmaps and
filled transparent edges like the editor's import. Not compared with the game.

Brightness (Reloaded only, game panel "Brightness" in the light group, yellow, 0.3 ... 1.5, default 1;
`--brightness=<k>`; `scene_light.gd` `BRIGHTNESS_K_MIN` / `_MAX`, `scene_brightness`): scales sun AND ambient together, so
their ratio (the shadow contrast) stays and a level sunlit surface L scales by the factor. Effective factor = the
track's `LIGHT_SCENE` `"brightness"` × slider. The label shows the resulting ambient and sun energy (before the
shadow contrast). Use it with a negative shadow contrast for a darker scene without harsh shadows.

Order of operations (`SceneLight.apply`): (ambient, sun) = `scene_light` (AMBIENT_ENERGY / SUN_ENERGY × the
track's factors, ambient × "Ambient" slider) -> × brightness (both) -> `contrast_light` with the effective contrast.

Shadow contrast (Reloaded only, game panel "Shadow contrast" in the light group, yellow, -1 ... 1, default 0 = the
look above; `--shadowcontrast=<c>`, negatives allowed; `scene_light.gd` `SHADOW_CONTRAST_MAX_REDUCTION` = 0.8,
`SHADOW_FLATTEN_MAX` = 0.8, `scene_contrast`, `contrast_light`): darker (c > 0) or weaker (c < 0) shadows without
changing sunlit ground. Effective c = clamp(the track's `LIGHT_SCENE` `"contrast"` + slider, -1, 1). It applies on
top of `LIGHT_SCENE`, the "Ambient" slider and the brightness: with that ambient a and sun energy e and
s = sin(sun elevation) (at least 0.05), the brightness of a level sunlit surface L = e × s + a is kept exactly:

    c > 0:  a' = a × (1 - 0.8 × c)                 e' = (L - a') / s
    c < 0:  a' = a + 0.8 × |c| × (L - a)           e' = (L - a') / s

For c < 0 the light moves from the sun to the ambient: at c = -1 the ambient is 80 % of the way to L and the
shadows are weak; e' stays >= 0 and a' <= L. c = 0 with brightness 1 is bit-exact the look above.
Default scene at 50° (s = 0.766), c = 1: ambient 0.08, sun 1.218 (L 1.013 unchanged); TR4 at c = 1: 0.048 / 1.051;
default scene at c = -1: 0.890 / 0.160; TR3 with brightness 0.6 and c = -0.5: 0.327 / 0.288 (L 0.548; TR3's sun factor 1.0 at 50°
of before 2026-12-16, LIGHTING.md 1.1.2).
The values go to the environment, the mirror's tunnel environment and the coat's sun glint (`car_sun`, sun colour ×
energy), so the car's lit shaders and the "Reflect scenery" probe follow. Side effects: faces turned away from the sun
(car sides, walls in shade) get darker like the shadows, faces steeper towards the sun than level ground get brighter
(up to e' + a' at normal incidence), and the coat's glint grows with e'. The elevation is read from the sun node in
`SceneLight.apply`. The scene light is still not changed in tunnels. Check: `verify/shadow_contrast.gd`.

Shadow distance (game panel slider "Shadow distance", 80 ... 500 m, default 500 (the author's choice, 2026-12-05; was 110 from 2026-12-04, 350 before); `--shadowdist=<m>`): with 80 m
a rolling shadow edge ran ahead of the car along rock walls (CL1 1600, CL2). Godot draws the sun shadow in four ranges;
their ends and the fade follow the distance d: end i in m = (50, 110, 240) × (d / 500) ^ (0.5, 0.6, 0.72), fade
start = 1 - 16 m / d (the last 16 m fade out). 80 m: 20 / 37 / 64 m; 110 m: 23 / 44 / 81 m; 350 m: 42 / 89 / 186 m;
500 m: 50 / 110 / 240 m. The shadow atlas is 16384 (project.godot, `directional_shadow/size`; 16-bit depth, 512 MB;
each range gets 8192²).

Ranges, atlas and softness since 2026-12-27 (the author's choice; before: 12 / 43 / 135 m, 8192, softness 1.5): the
shadow texel jumped about 3.6 times at the first end, and Godot's blur is a fixed number of texels, so thin shadows were
pale beyond 12 m and turned dark right in front of the car. Darkest part of a speed-limit sign's shadow 14 m from the
camera (CY1 node 74 seen from segment 73): 23 % before, 42 % with the lower softness alone, 34 % with the 50 m range and
atlas 8192, 53 % with 50 m and 16384. A first range of 100 m washed out the car's own shadow. The texel at the car is now
1.7 cm (0.8 cm before); with the lower softness its shadow edge is about as soft as before. Cost (RX 9070 XT, 1600×900,
standing): GPU 2.0 -> 2.4 ms per frame, video memory +400 MB.

Soft shadows (game panel checkbox "Soft shadows" with a softness slider, default on; `--hardshadows` / `--softness=<k>`):
Godot's High shadow filter (`soft_shadow_filter_quality` in project.godot, switched at run time with
`RenderingServer.directional_soft_shadow_filter_set_quality`) and a shadow blur of 1.5 × softness (0 ... 2, default 0.65 =
blur 0.975, the author's choice). Off = Godot's default filter Soft Low and blur 0.5. Cost: about 0.4 ms per frame in one
short run (AL1 chase view, 1600×900). The edges are equally soft at every distance from the caster: the sun has no disc size
(`light_angular_distance` 0), because Godot's distance-dependent softening (PCSS) dropped TR7's hall entrance from about 146
to 44 FPS (1600×900).

Biases: Godot multiplies the depth bias by the blur (at blur 0 even a bias of 1.0 left acne), so a small softness gave the
road concentric moiré rings (it shadowed itself). Below blur 0.5 the bias is raised so that bias × blur stays at the hard
values' 0.01 m, and the blur stays at least 0.05 (softness 0 = sharpest without acne); from softness 1/3 up the bias is the
plain 0.02 m. The normal bias follows blur, filter, sun elevation and atlas size (LIGHTING.md 1.5.1).

Roadside bitmaps (trees, signs, lamps; TRI type 4) are single flat planes, so a plane standing edge-on to the
fixed sun cast only a thin line: which ones had a shadow depended on the road's direction (CL1: a fifth of them
nearly edge-on, e.g. every palm and lamp along CL1 segment 450). Each one casts its shadow from a copy (shadows only,
hidden while the prop lies knocked over); the visible plane casts none, and its material receives none (a crossing
copy would shade half of it; so the car's shadow does not fall on signs either). Where the copy stands depends on
the picture (`data/lights/prop_shadows.json`, made by hand, per track and glb material):

- `turn`: plants and bodies with depth (trees, cacti, rocks, animals, balloons, barrels). The copy is turned about
  the plane's vertical centre line to face the sun.
- `fixed`: flat and built things (signs, gantries, railings, street lamps, banners, buildings). The copy stays in the
  plane, so the shadow keeps the direction of the gantry or bridge and starts at the foot of the mast. A plane alone
  would cast only a hairline when the sun shines along it (on CY1, 162 of the 295 fixed props stand within 15 degrees of
  that), so the copy has a mesh of its own: the plane plus a body with the picture's outline, extruded to both sides
  (`src/track/prop_shadow_body.gd`). The file gives its depth in m per material: 0.12 for small signs, 0.25 for lamps, 1 for
  gantry trusses, the width of the post for lattice posts, more for houses and vehicles. Depth 0 (the plane alone) is
  for light, sparks, water, single-colour pictures and animations whose outline changes (e.g. TR1's fan, TR2's flags,
  TR4's Ferris wheels).

The body is made at load from the opaque texels of the standard picture, as boxes that stay inside its outline (holes
stay open); all props of one material and size share it. The triangles the fixed copies cast: 78,888 on CY1, at most
95,426 (TR6). The T variant keeps the body of the standard picture; the outline differs visibly only on CY2 (chimneys,
`foreground/11`). A lamp's shadow is clear near the car but still faint beyond about 43 m, where the shadow map's third
range begins: its texel is 9 cm there (3 cm before it), and the soft filter spreads the 25 cm mast over several texels.

A material missing from the file counts as fixed with depth 0; `verify/prop_shadows.gd` finds missing and unused entries. Two-sided bitmaps (type 6, two planes at right angles) and 3D models are unchanged.

Tunnels (node modes 4, 7, 9, 12, 13): the scene light is not changed there. The sun's shadow of the tunnel roof
darkens the road by itself, so a tunnel is darker than the game's unlit drawing (on purpose; the earlier tunnel light
that faded the sun out and lifted the ambient to the texture's own colour is switched off in `_tunnel_light`). What
still follows the tunnel is the car's look (the made-up tunnel reflection, see "Car materials"), weighted by the length
of the run of tunnel nodes (`TrackModes.tunnel_weights`): none up to 60 m, full from 150 m, so short covered stretches
(TR1's gantries and rock arches, the TR2 / TR5 / TR7 / CY arches) keep the normal look. Tunnels whose textures show
lamps get real lights (see "Tunnel lights" below).

The camera selector under the track list offers the game's four race views (key `C` cycles them) and the old
NFSSE Reloaded camera (`-- --cam=0..4` on the command line; 3 is the default). From the EXE (toolkit/docs/EXE.md "Camera";
read from the code, not compared in the game):

- Mode 2 ("chase, near"): 1.7 m up, 4.0 m behind the car's origin; mode 3 ("chase, far"): 2.8 m up, 6.2 m behind.
- The offset turns with the car's pitch and roll and with a camera heading that follows the car's heading by
  1/8 per update. The camera looks along that heading, pitched 1.25 × the car's pitch and rolled with the
  car: no look-at point, so on a level road the horizon is on the projection centre: row 224 of 480 (the
  game's 3D window is rows 32 ... 416), 47 % from the top, not the middle.
- On slopes the camera rises behind the car downhill and drops uphill (chase far: ~3.9 m above the car at
  −10 %, 2.8 m level, ~1.95 m at +10 %); it stays between the track's walls.
- Not in the game: NFSSE Reloaded interpolates the camera's inputs between the 30 Hz physics ticks like the drawn
  body (car pitch and roll, the position for the slope term; in the cockpit and in-car views also the lean and the
  body shake), so the view does not step at 30 Hz over crests and dips (`main.gd` `chase_pose`,
  `verify/camera_jitter.gd`). Drawing only.
- Field of view 96° across the width of the 4:3 screen; NFSSE Reloaded keeps its vertical angle (79.6°), so a
  wide window shows more at the sides. The projection centre is placed with an off-centre frustum
  (`_game_projection`).
- View key `C` as the game: 0, 1, 2, 3, then mode 10 (the camera moves from behind the car back into the driver's
  seat, about 9 ticks) and 0. After a mode change the chase views' offset eases to its place (1/8 per tick; from the
  in-car view mode 2 starts at 1.3 m up, 2.7 m behind).
- Crash camera (`crash_camera.gd`): while the car crashes (crash mode 4) every game view switches to mode 13, a road camera 10 m behind and 2.8 m
  above the car that looks along the road towards a point 12 m ahead of the car (at most 6 m above the road while the
  car crashes). The view key does nothing meanwhile. It comes back when the crash ends; the cockpit and in-car views
  through mode 10 / 11 (back into the seat, about 8 ticks).
- Not in the game by default: the game also switches when the car is past 42° from the road direction or tilted
  more than 50.6° without a crash (a spin, facing the wrong way) and comes back 2 s after it is straight again.
  Reloaded does that only with the panel checkbox "Classic camera" (default off; `--classiccam` = on); off, only
  the crash switches. The debug overlay (F3) shows `Cam <mode> classic / modern` and the hold timer while it runs.

Not in the game: the "Camera pan" slider (-180° ... +180°, 0 = the game's camera; `--pan=<deg>`) orbits the chase
views (modes 2, 3 and the old NFSSE Reloaded camera; also the crash camera and the move back into the seat) around the car: offset and view heading turn together about the
car's up axis (modes 2, 3: inside the car's pitch and roll, so a panned camera tilts with the car; at pan 0 this is
the game's formula), so the car keeps its place in the frame; positive = counter-clockwise seen from above (the
camera swings out to the car's right). Distance, height, easing, slope term (scaled by the cosine of the pan) and
the wall clamp work as before. The cockpit and in-car views ignore it.

Not in the game: look back (panel checkbox "Look back with B", default on; `--nolookback` = off; `--lookback` holds
it from the start, for screenshots). While `B` is held the chase views (modes 2, 3, old camera) turn 180° about the
car like the pan, in `LOOK_BACK_TIME` (0.1 s) with smoothstep easing, and turn back on release from wherever the
turn is; the sky follows the camera. Modes 2 and 3 looking back are rigid in the car's frame: always the offset's
height (1.7 / 2.8 m) above the car along its up axis and the same angle to it (view pitch and roll = the car's,
1:1), no slope term, the car's heading instead of the eased camera heading, so on a steep hill the camera never
dips under the road or behind the car. During the turn (w = smoothstep of the turn) the pitch and roll act in the
car's frame outside the turn, the slope term fades by 1 − w, the view pitch scale from 1.25 to 1 and the heading
from the eased camera heading to the car's; the eased heading keeps running underneath, so the return is smooth.
The wall clamp still moves the camera across the road (`main.gd` `chase_pose`). The cockpit and in-car views cut at
once to a rear bumper camera (car frame, 0.8 m above the road, 0.1 m behind the model box's rear end, looking back
with the chase views' projection: fov 96, row 224); no dashboard and no mirror while it is on, the HUD shows the
tachometer and map as outside the cockpit. The sound view does not change (`main.gd` `LOOK_BACK_TIME`).

The look back works in modes 0 ... 3 and the old camera, and in the move back into the seat (10, 11, as the chase
turn) unless the classic camera is on; never in the crash camera (mode 13).

Not confirmed: the game updates the camera once per physics tick (static reading, 0x51f0f) and possibly also per
drawn frame (NFSSE Reloaded eases per 30 Hz tick), and that the car's origin is on the road surface (NFSSE Reloaded's is; the 3D models support it: their tyres end
2.3 cm below the origin).

Not in the game: the horizon picture's top rows fade into the sky colour over `HORIZON_TOP_FADE_DEG` (4°).
The game draws the rows flat, so its top edge is straight; mapped onto constant elevations it would show as a
hard arc in a wide view.

Horizon mirror. The horizon picture covers 180°, so it is seen twice per turn (`HORIZON_SHADER`: heading
h -> u = h / 180°, heading 0 = picture x 0). The game's per-track table (toolkit docs/EXE.md "Horizon", exported as the
JSON's `mirror` by `fam.py horizon`) draws every second width mirrored on TR3, TR5 and TR7 only; every other picture
repeats plainly, so its right edge meets its left edge as a seam at heading 0 and 180. The T pictures of CL3, TR1 and
TR2 have half a sun cut exactly at the left edge (x = 0), drawn plainly half a disc at both seams; mirrored, the two
halves meet as one whole sun at heading 0 (TR5's standard picture has the same half sun at x = 0, and the game
mirrors it). They were clearly painted to be mirrored, but where the game mirrors them is not found (the T variant
picks no other table entry), so Reloaded overrides it: `HORIZON_MIRROR` in `main.gd` ({"CL3/T", "TR1/T", "TR2/T", "TR6/T"},
keys like `LIGHT_SCENE`), applied in `_set_horizon` on top of the JSON flag (`horizon_mirror()`). Panel "Horizon
mirror" in the light group below "Haze": Auto (JSON flag or the override table, default) / On / Off (forced for the
horizon shown), `--horizonmirror=auto|on|off`; switching re-sets the shader flag at once, no reload. With Auto every
horizon not in the table is drawn as before. The light of these three scenes points at the whole sun (heading 0,
LIGHTING.md 3.6). TR6 T (2026-12-05, Sebastian: it must be mirrored) has no half sun but a sunset glow in the middle
(x 123 ... 514 of 640) and a dark left edge against a brighter right one: mirrored, both seams close; the glow keeps
its place in the first half (its sun at 126° is unchanged), the second half shows it at 234° instead of 306°. Checked by `verify/horizon.gd`.

### Tunnel lights

Reloaded only (game panel "Track lights" (until 2026-12-06 "Tunnel lights"; it switches every pool light), yellow, default on, `--nolights`; "Light strength" 0 ... 2,
`--lightstrength=<k>`; "Light distance" 0.5 ... 2 × the fade distances, `--lightdistance=<k or m>`; all in the panel's light group, right below the shadow rows "Soft shadows" and
"Shadow distance", above the car look controls). The game has no lights at all: its tunnel lamps are painted into the ceiling and wall
textures, with painted light pools on the road (toolkit/docs/EXE.md "Lights in the tracks"). Reloaded puts real
Godot lights where those lamps are painted, so the darker tunnel (roof shadow, above) gets light pools on the road
and lit walls. Tunnels without painted lamps get none and stay dark (the author's decision, no invented lamps).
The exceptions are TR3's barn and TR7's foundry hall: their lamps are not painted but hang as roadside sprites
(below).

- Data: `data/lights/tunnels_<T>.json` (committed: our own measurement, not EA data), minified JSON
  `{"track", "kind": "tunnel", "groups": [{"label", "texture" | "prop", "class", "rgb", "colour", "lamps": [[node, x, y, z], ...]}]}`,
  positions in raw TRI axes in metres (2 decimals; Reloaded = (-x, y, z) like `TrackRoad`). A texture tile covers
  2 nodes, so the lamps repeat every 2 nodes (about 12 m). Checked with `verify/track_lights.gd`: the first lamp of
  every group lies on the track model's surface (0.000 ... 0.005 m) and, for ceiling lamps, at the roof height
  straight above the road (CY1 node 1065: 7.98 m above the node, roof 7.99 m).

  | Track | Tunnel nodes | Lamps | Class | Colour |
  |---|---|---|---|---|
  | CY1 | 1064-1171 | 108 round ceiling lamps, 2 rows | tunnel_ceiling | (255,250,240) cold / neutral |
  | CY2 | 592-767 | 176 fixtures on the ceiling edges | tunnel_ceiling | (255,235,190) warm white |
  | CY3 | 276-483, 1596-1843 | 456 ceiling bands + 416 small wall lamps | tunnel_ceiling + tunnel_wall_low | (255,200,130) + (250,160,70) sodium |
  | TR3 | 76-107, 328-351 | 56 wall lamps above the windows | tunnel_wall | (255,230,160) incandescent |
  | TR3 barn | 492-519 | 6 hanging bulbs (prop slot 34), nodes 494-516 | tunnel_bulb | (255,245,210) warm white |
  | TR4 | 1016-15 (wraps), 88-91 | 56 amber ceiling bars | tunnel_ceiling | (255,160,40) sodium orange |
  | TR7 hall | 1011-62 (wraps, mode 17) | 12 lamps under 6 steel trusses (prop slot 22), nodes 1022, 7-47 | tunnel_truss | (254,254,226) white |
  | TR6 | 201-324 of the mine | 124 barred wall lamps | tunnel_wall | (110,235,255) cold cyan |

  Not lit (nothing painted): AL1, AL3 (its galleries are daylight), CL2, the short CY tunnels, TR1, TR2, TR5, the
  mine of TR6 from node 325, TR7 apart from the hall's truss lamps (its tunnel 471-609 and the short ones).
- TR3's barn (mode 13, 169 m): nothing painted; a roadside sprite (prop slot 34, "truss with hanging bulb", 15 x 5 m,
  6 placed at nodes 494, 498, 502, 506, 510, 516) hangs its truss from the roof with a bulb on a short cord in the
  middle. Its group (`"prop": 34`) holds the bulb itself: TRI node + prop offset (the sprite foot, 7.98 m above the
  node over the road centre: the quad spans 7.98 ... 12.98 m, the gable roof's ridge is at 12.6 m) + 0.30 m up
  (the bulb's centre, texture rows 74-80 of 82) + 0.04 m along the right vector (column 72 of 144). The bulb is at
  8.3 m above the road, the truss crossbeam at 9.2 ... 9.7 m (rows 54-61). `verify/track_lights.gd` checks every
  bulb against its sprite, the road centre and the roof, and that the light (after the inset) hangs at least 1 m
  under the crossbeam. Step 2 (street lamps from `data/lights/props_<T>.json`) must skip slot 34 of TR3: it is lit here.
- TR7's foundry hall (nodes 1011-62 over the wrap, node mode 17: no tunnel by its mode, but roofed 32.9 m above the
  road from about 50 m left to 28 m right): nothing painted; a roadside sprite (prop slot 22, "steel truss with 2
  hanging lamps", 100 x 10 m, 194 x 24 px, rotation 0, 6 placed at nodes 7, 17, 25, 35, 47, 1022, foot 22 m above
  the node and about 21 m left of it) spans the hall under its roof: girder rows 0-15 (3.3 ... 10 m above the foot),
  cords below, the two lamps (grey shade, white bulb) at the bottom edge. Its group (`"prop": 22`) holds the lamps:
  TRI node + prop offset (the sprite foot) + (u - 0.5) × 100 m along the node's right vector (rotation 128 would
  mirror it) + 0.42 m up, with u = 0.2526 and 0.7474 (bulb columns 45-52 and 141-148, centres 49 and 145 of 194)
  and the bulb rows 22-23 of 24. So the lamps are 49.5 m apart: one over the road (lateral -1.9 ... 5.6 m), one over
  the hall floor 43 ... 51 m to the left; both 22.4 m above the road, 2.9 m under the girder's lower edge and 10.4 m
  under the hall roof. (EXE.md's research table says u about 0.33; the glb's texture shows the bulbs at 0.25.)
  `verify/track_lights.gd` reads every lamp from the glb quad `prop_<i>` at its texture u, v (0.002 ... 0.010 m off)
  and checks the girder, the roof above, the floor 22 ... 24 m below, that no track surface is within 1 m, and one
  lamp per truss over the road. Class `tunnel_truss` with `"outside": 1.0`: the hall has no tunnel amount, so these
  lights skip `OUTSIDE_GAIN`; the car reflects them there like any pool light ("Light reflections on the car").
  Step 2 must skip slot 22 of TR7: it is lit here.
- `track_lights.gd` (`TrackLights`, a node of main.gd, loaded in `_on_track_selected`, updated in `_tunnel_light`):
  a fixed pool of `POOL_SIZE` = 96 `OmniLight3D` without shadows (32 until the TR4 barrier tubes, 48 until the fade
  distances grew from 60 / 110 m to 150 / 250 m on 2026-12-05: with 60 m lamps visibly lit up in view once the
  ambient was lowered; now up to 68 lamps rank within 150 m on CY3, 62 on TR4). The lamps are sorted by node with an
  index per node, so each frame only the nodes from `BEHIND_NODES` (4) before the camera's segment to the node where
  the road ahead has run `FADE_FAR` (42 ... 44 nodes at 250 m; at most `AHEAD_MAX` 200) are looked at; their lamps
  are ranked by distance to the camera, lamps behind the camera counting `BEHIND_WEIGHT` (2.5) times farther, and
  the best 96 get a light. A light whose lamp leaves the set fades out over `FADE_TIME` (0.35 s) and moves to its new
  lamp only at energy 0, where it fades in: nothing pops. The energy also fades with the distance (`FADE_NEAR` 150 m
  ... `FADE_FAR` 250 m, both × "Light distance") and with the camera's tunnel amount (`OUTSIDE_GAIN` 0.4 outside, 1
  inside; the TR4 arch 88-91 is too short for a tunnel amount and stays at 0.4). The update costs about 0.04 ... 0.07 ms
  per frame (worst 0.15 ms on CY3).
- Classes (`CLASSES`): energy, range, attenuation, inset (the light sits that far from the painted lamp towards a
  point 2.5 m above the road centre, so it does not burn a hot spot into the ceiling) and flicker (0 for tunnels;
  for fire later). `tunnel_ceiling` 2.0 / 14 m, `tunnel_wall` (lamps 8 ... 15 m up the walls, TR3 / TR6) 2.0 / 18 m,
  `tunnel_wall_low` (CY3's small wall lamps) 0.8 / 8 m, `tunnel_bulb` (TR3's barn bulbs, one every 4 nodes / 24 m,
  hanging free: attenuation 1.0, inset 0.3 m straight down) 4.5 / 20 m, `tunnel_truss` (TR7's truss lamps, 22.4 m
  above the road, a truss every 8 ... 12 nodes: attenuation 0.7 so the pools reach the road, inset 0.3 m, `outside`
  1.0) 10 / 40 m. Optional class field `outside`: the energy factor with the camera outside a tunnel instead of
  `OUTSIDE_GAIN`. Colours per group from the data. Reflection fields: `size` (m, the lamp's radius as a sphere in
  the car's reflection), `radiance` (its brightness there at full class energy, × colour) and optional `length`
  (m, default 0, for a tube class later), see "Light reflections on the car".
- The car is lit by these lights with "Car materials" on (Godot's standard lighting in the lit shaders); with them
  off the car stays unlit as in the game. Its paint, glass and chrome also reflect the nearest of them as lamps
  ("Light reflections on the car" below); with "Track lights" off there is nothing to reflect.
- More kinds share the pool and the switches: street lamps, TR4's fire barrels, barrier tubes, flashers / neon signs
  and magenta obelisks (below). TR7's foundry (sparks, ladle, furnace) is still to come (TODO.md "Light sources at
  street lamps").

### Street lamps

Reloaded only, part of the pool lights (same switch "Track lights", same "Light strength", same pool; `--nolights` turns them off
too). The game's street lamps are roadside sprites (toolkit/docs/EXE.md "Lights in the tracks"): a real light now
hangs under every lamp's lens, wherever the game places one. Only in a dark scene (since 2026-12-06, the author:
"on real day tracks the street lamps must be off"): `TrackLights.street_on` = `SceneLight` `LIGHT_SCENE` "dark" of
the track and variant, the flag that also turns the headlights on in Auto. On: TR3, TR4, TR7 (and their R variants)
and every T variant; off (not loaded): CL1, CY1-3, TR2 standard and R. A variant switch reloads the lamps. The day
tracks have no lens glow of their own (no street entry in `data/lights/emissive_<T>.json`; only TR3's lantern glass
glows, and TR3 is dark). `verify/track_lights.gd` section 0 checks it.

- Data: `data/lights/street_<T>.json` (committed, our own measurement), the format of the tunnel files plus a file-level
  `"gain"` and, per group, `"prop"` (the sprite slot) and `"uv"` (the lens in the sprite texture: u from the quad's
  uv-0 corner, v down; `"uv_note"` says which texels); lamp = `[node, x, y, z, prop index]` in raw TRI axes, the
  lens itself, read off the glb quad `prop_<i>` (corners by their uv, bilinear at u, v). So the light sits on the
  lens the converter draws, whatever the sprite's rotation (CY's 43 / 164 / 213 and TR3's 32 included; the
  research formula foot + (u - 0.5) × W across the road gives the same for rotation 0 / 128). The `head_*` fields
  of `data/lights/props_<T>.json` (an automated pass, 0.3 m for CY1 / CY2 / TR7) are not used.
- The lens (u, v) from the sprite pixels (the amber / brightest texels of the texture the glb uses; 2026-12-05):

  | Track | Slot | Sprite | Lens u, v | Lens above the foot | Placed | Class | Colour |
  |---|---|---|---|---|---|---|---|
  | CL1 | 10 | curved lamp with banner, 7 x 10 m | 0.914, 0.062 | +2.90 m towards the road, 9.38 m | 42 | street_sodium | (255,215,75) |
  | CY1 | 10 | curved lamp, 4 x 9 m | 0.867, 0.070 | +1.47 m, 8.37 m | 174 | street_sodium | (255,220,86) |
  | CY2 | 7 | curved lamp, 4 x 9 m | 0.869, 0.070 | +1.48 m, 8.37 m | 172 | street_sodium | (255,220,86) |
  | CY3 | 7 | curved lamp, 4 x 9 m | 0.867, 0.070 | +1.47 m, 8.37 m | 163 | street_sodium | (255,216,66) |
  | TR2 | 5 | floodlight mast, 4 x 15 m | 0.485, 0.095 | centred, 13.58 m | 38 | street_white | (240,250,255) |
  | TR3 | 33 | lantern post, 1 x 8 m | 0.501, 0.116 | centred, 7.07 m (lantern glass) | 19 (nodes 132-955, the forest 859-955 included) | street_warm | (255,230,160) |
  | TR4 | 19 | globe lamp post, 3 x 17 m | 0.503, 0.090 | centred, 15.46 m | 4 (start, 1007-1010) | street_globe | (255,254,210) |
  | TR7 | 28 | curved lamp, 5 x 14 m | 0.833, 0.145 | +1.67 m, 11.97 m | 79 | street_sodium_dim | (255,240,140) |

  Colours: the lens texels' mean, scaled to 255 and mixed a quarter towards white (a lamp's light is paler than its
  painted lens); TR3's lantern glass is grey in the texture, so the research's warm incandescent. Not lit here:
  TR3 slot 34 (the barn bulbs) and TR7 slot 22 (the truss lamps), both in `data/lights/tunnels_<T>.json`.
- Classes (`track_lights.gd` `CLASSES`, all `"outside": 1.0`: street lamps do not take `OUTSIDE_GAIN`):

  | Class | Energy | Range | Attenuation | Inset | Size | Radiance | For |
  |---|---|---|---|---|---|---|---|
  | street_sodium | 5.0 | 22 m | 1.0 | 0.3 m | 0.35 m | 8 | lens 8.4 ... 9.4 m up |
  | street_sodium_dim | 5.0 | 28 m | 0.9 | 0.3 m | 0.35 m | 6 | TR7, 12 m up |
  | street_white | 7.0 | 32 m | 1.0 | 0.4 m | 0.8 m | 10 | TR2's masts, 13.6 m |
  | street_warm | 4.0 | 22 m | 1.0 | 0 | 0.3 m | 7 | TR3's gas lanterns, 7.1 m: glow all around, the light in the glass |
  | street_globe | 8.0 | 34 m | 1.0 | 0.3 m | 1.2 m | 6 | TR4's globes, 15.5 m, 2.5 m wide |

  The energy is chosen so that the road under a lamp gets about 0.5 (Godot's omni falloff: energy / d^attenuation)
  at gain 1.
- Lamp gain per track (the file's `"gain"`, × the class energy, also × the car's reflection of the lamp): CL1, CY1,
  CY2, CY3, TR2 1.5 (2026-12-06: they burn only on their T variants since then, at dusk; the old daylight gain 0.5
  left hardly a pool, 1.0 not much more: CL1 T seg 258 lit the verge by about +4 levels at 1.0, +14 at 1.5, nothing
  blown out; the evening scene's sun and ambient still dominate, more would need the class energy / range or a
  darker scene), TR4, TR7 1.0
  (night / dusk; TR6 has no street lamps), TR3 1.0 (2026-12-05: its lanterns are gas lamps that glow all around,
  Sebastian wanted them "a whole lot more intense", most of all in the misty forest at 859-955; class street_warm
  puts the light into the glass, inset 0, range 22 m, and the glass itself glows with strength 8 and a warm tint,
  bright enough to bloom: `data/lights/emissive_TR3.json` "sprites", LIGHTING.md 3.3). A track without street lamps (AL1-3, CL2, CL3, TR1, TR5, TR6) has no
  file. The owner tunes the gains in the files and the classes in `CLASSES`; "Light strength" scales everything.
- Knocked over: a lamp with a prop index goes dark while `TrackRoad.knocked[i]` is set (it leaves the pool's set
  and fades out over `FADE_TIME`, its reflection with it) and comes back when the race restarts.
- Many lamps: the pool ranks by distance, so dense groups (TR3's forest, CY's lamps every 5 ... 10 nodes on both
  sides) do not pop. Measured while driving the whole lamp stretches at 250 km/h pace (fade 150 / 250 m): lamps
  ranked within `FADE_NEAR` at most 68 on CY3, 62 on TR4, 33 on CY2, 32 on TR3, 31 on CY1, 30 on TR6, 22 on TR7, 9
  on TR2, 4 on CL1 (in reach up to `FADE_FAR`: CY3 96, TR4 80); whenever more than `POOL_SIZE` are in reach, the
  first one left without a light ranks beyond `FADE_NEAR` (the pool's own cut, `TrackLights.min_cut`), so no lamp
  within the full-energy distance goes dark; at every lamp's node a light of its class shines. "Light distance" above
  about 1.4 (210 m) lets more lamps rank within the full-energy distance than the pool holds on CY3 (135 at 2.0):
  the nearest keep their light, the farthest go dark; TR4 stays within the pool up to 2.0 (87).
- Checked with `verify/track_lights.gd -- --track=<T>` (every lamp: its prop index belongs to its node and the
  slot's sprite size, the lamp is the lens on the glb quad (at most 0.008 m off, the rounding), the light is at
  least 4 m above the road below (CY 8.2 m, TR3 7.0 m, TR7 11.8 m) and at least 0.3 m from any track surface (CY2:
  three lamps 0.32 ... 0.35 m under an overpass, else 2.6 m and more); the curved lamps with rotation 0 left / 128
  right of the road point their arm at it (CL1 42 of 42, CY1 168 of 168, CY2 157 of 157, CY3 156 of 156, TR7 79 of
  79; 4 / 13 / 7 CY lamps stand on the other side for their rotation: they light the city's other streets, some on
  upper levels 20 ... 50 m to the side); while driving, a light of the lamp's class shines at every lamp's node;
  knocked over / stood up again).

### Fire barrels (TR4)

Reloaded only, part of the pool lights (switch "Track lights", strength, pool as above). TR4's burning oil barrels (prop slot 29,
animated 29-33: 5 flame frames × 16 / 60 s, 98 placed at nodes 440-832 on both sides 12 ... 14 m from the node; the
only fire barrels in the game) each get a flickering pool light in the flame.

- Data: `data/lights/fire_TR4.json` (committed, own measurement), the street lamp format plus the group's `"anim"`:
  `{"delay": 16, "frame_gain": [0.788, 0.706, 0.794, 1.0, 0.79]}`. The light sits in the flame core, uv (0.496,
  0.243) of the 50 x 120 sprite (the bright texels of all five frames: columns 7-41, centre row 29; per frame v
  0.222 ... 0.259), read off the glb quad: 2.27 m above the sprite's foot, 0.4 m above the drum's rim (row 45),
  so not the brief's 1.8 m, which would put it inside the drum. `frame_gain` = each frame's flame luminance (sum
  over the flame texels of `gamedata/tracks/TR4/TR4_anim_29..33.png`) over the brightest frame's (frame 3, the tall flame).
- Class `fire_barrel`: energy 6.0, range 20 m (the barrels stand 12 ... 14 m to the side of the node, 6 ... 7 m from
  the road edge behind the fence; with a 12 ... 14 m range Godot's range window left almost nothing on the road),
  attenuation 1.0, inset 0, colour (255,170,60) orange-yellow,
  `"outside": 1.0`, reflection size 0.5 m, radiance 8; gain 1.0 (TR4 is a night track). Energy = class energy ×
  "Light strength" × gain × the frame gain of the frame the sprite shows (`TrackLights.anim_gain`: frame =
  `main.gd prop_anim_frame(race clock, delay, frames)`, the clock the sprites use, so light and flame change
  together; all barrels are in step like their sprites; "Animated props" off: frame 0) × the flicker (`flicker`
  0.15 at `flicker_hz` 6: the energy dips by up to 15 % with two sines and a phase per barrel, so neighbours do not
  pulse together).
- Checked with `verify/track_lights.gd -- --track=TR4`: every barrel light on the flame core of its quad (at most
  0.008 m off), at least 2.27 m above the foot and 1.21 m from any track surface; a light at every barrel node
  while driving; the group's delay and frame count equal TR4_anim.json's description 29 (5 × 16); `anim_gain`
  equals the frame table at `prop_anim_frame`'s frame for race clocks 0 ... 400 (and frame 0 with "Animated
  props" off); every shining barrel light's energy is the product above with a flicker factor within 0.85 ... 1
  (10027 light-frames). Knocked over: as street lamps.

### Barrier light tubes (TR4)

Reloaded only, part of the pool lights (switch "Track lights", strength, pool as above). Along almost all of TR4 a blue-white light
tube runs on top of the barrier at the road edge (painted into the barrier textures 0/12A0, 0/17A0 and the fence
0/GA00; they glow, "Emissive painted lights"). Real lights now sit on the tube, one every 4 nodes (about 24 m) per
side, staggered (left at nodes ≡ 0, right at ≡ 2 mod 4), so the road edge gets a light pool every 12 m.

- Data: `data/lights/edge_TR4.json` (committed, own measurement): the tunnel format (lamp = `[node, x, y, z]`, raw TRI
  axes) plus `"gain"` and `"tube"` (the measured textures with the tube's centre row as v, the node runs per side,
  the height). Measured on the glb: the tube's centre line is the iso-line v = row (12A0 / 17A0: rows 17-24 of 56,
  v 0.375; GA00: rows 2-10 of 41, v 0.1585; v tiled, every whole-number offset) on every triangle of those
  materials (5368 line pieces); per node and side the piece crossing the node's cross-section plane nearest the
  road, kept if it lies 1 m inside ... 3.5 m outside the invisible wall (`barrier_l` / `barrier_r`) and -1 ... 7 m
  above the banked road plane (other roads' tubes nearby drop out). The tube is drawn at nodes 16-436 and 628-1012 on
  the left (since the EXE fence rules, 2026-12-06: no left fence in TR4 chunks 48-156, its texture id names a missing
  shape; 192-436 keep the barrier's tube), 16-435 and 613-1011 on the right (not in the tunnel 1016-15; the right
  side's gap 436-612 is the barrel stretch's fence without a tube), 0.3 ... 0.95 m above the road, 0.8 ... 2.8 m
  outside the wall: 203 lamps left, 205 right (remeasured 2026-12-06 with the 0.9 m fences; before 250 + 205).
  The remeasurement keeps only hits 0.2 ... 1.5 m above the road (the check's window; -1 ... 7 m took a low 17A0
  hit at node 624). With the inset 0.4 m 18 left lamps (nodes 304-352, 940-984) came 0.28 ... 0.30 m from the lower
  barriers, under the check's MIN_CLEAR 0.3; the inset is 0.43 m since.
- Class `edge_tube`: energy 5.0, range 16 m, attenuation 1.0, inset 0.43 m (off the barrier towards the road),
  colour (220,230,255) (the tube texels, rows 19-22, (122,124,142) scaled), `"outside": 1.0`, reflection size 0.3 m,
  radiance 8, `length` 0; gain 1.0. The car reflects each as a sphere: the tube as a segment needs its axis in the
  shader (a third array, Karis' representative point on the segment, "Light reflections on the car"); the hook is
  the class's `length` (carried in `lr_cl.w`) and a per-lamp axis to be added to the data (the iso-line pieces give
  the direction).
- Brightness: at TR4 segment 650 (chase view, `--stand`, right tube lit) the road's right half got 17 % of its
  pixels more than 10 levels brighter than with `--nolights` (mean +6 on a mean of 40), the barrels' light reaches
  the road edge (range 20 m); the owner tunes in game.
- Checked with `verify/track_lights.gd -- --track=TR4`: every lamp lies on a triangle of a tube material (at most
  0.006 m) at the tube's row (at most 0.006 of the texture off), 0.5 ... 1.1 m above the banked road, 0.8 ... 2.8 m
  outside the wall, the light at least 0.31 m from any surface; one lamp every 4 nodes through the runs (0 gaps); a
  tube light shines at every lamp's node while driving (565 of 565 lamp nodes with street, fire and tube lamps).

### Signs and flashers (TR4)

Reloaded only, part of the pool lights (switch "Track lights", strength, pool as above). TR4's other glowing roadside sprites
(EXE.md "Lights in the tracks", research table) became pool lights where they can reach the road; the rest only glow
("Emissive painted lights", "Glowing sprites").

- Data: `data/lights/signs_TR4.json` (committed, own measurement), the fire format (`"prop"` = slot = the animated
  description, `"uv"`, `"anim"`, lamp = `[node, x, y, z, prop index]` read off the glb quad `prop_<i>` at uv) plus an
  optional `"frame_rgb"` in `"anim"`: the light's colour per frame (`TrackLights.anim_color`, set on the pool light
  every frame and used for the car reflection; without it the group's `rgb`). A lamp whose frame gain is 0 keeps its
  pool light (energy 0, invisible), so blinking does not fade in and out over `FADE_TIME`.
- Positions and frames measured on the sprite textures (`gamedata/tracks/TR4/TR4_anim_<slot>.png`, `TR4_0500.png`) and on
  the glb; for every placed prop the distance from the lamp to the road surface (between the verges) and whether
  the line from the lamp to the road crosses a track surface:

  | What | Slot | Lamp (uv) | Frames | Placed, distance to the road | Light | Class |
  |---|---|---|---|---|---|---|
  | barrier with two flashers | 26 | left lens (0.128, 0.085), right lens (0.894, 0.085): the lit yellow texels (columns 7-17 / 76-85, rows 0-10 of 90 x 65), 2.75 m above the foot | 2 × 10 / 60 s: frame 0 right lamp on, frame 1 left (the unlit lens is grey) | 6 at nodes 421-433, 6 ... 13 m | yes, 12 (one per lens), `frame_gain` [0, 1] / [1, 0], (255,253,157) | flasher |
  | Cash Cabaret sign | 20 | (0.5, 0.30) between CA$H (v 0.21) and the CABARET column (v 0.40), 18.4 m above the road | 3 × 2: neon luminance 0.35 / 0.59 / 1.0 (CA$H dim, bright, + CABARET), colours (217,109,255) / (240,59,255) / (149,84,255) (the neon texels' mean, max channel 255) | 2 back to back above the tunnel portal (node 1015), 18 m | yes, 2, colour per frame | neon_sign |
  | neon strip, orange-red running spot | 44 | spots u 0.239 / 0.511 / 0.825, v 0.491 (the bright texels' centroid per frame, 70 x 4) | 3 × 14: the spot runs left to right | 7 at node 92 (the arch), 21 m up: props 18, 20, 23 at 22 ... 33 m with a free line; 17 / 19 / 21 / 22 at 41 ... 83 m | yes, 3 strips × 3 spots, each on in its frame only, (255,168,138) | neon_strip |
  | neon strip, cyan running spot | 23 | as d44 | 3 × 14 | 6 at nodes 90 / 94, 18 m up: every spot 18 ... 67 m, all but one behind a track surface (the arch roof) | no (glow only) | - |
  | tree with fairy lights | 5 | (0.445, 0.702): the light dots' centroid (21 x 110), 2.1 m above the foot | static | 8 at nodes 1012-1013, 4 m | yes, 8, weak, (191,255,230) | fairy_tree |
  | white blinking light | 6 | 1 x 1 m | 2 × 2 | 20 at nodes 105-185, 31 ... 107 m, all 10 ... 35 m below the road behind the terrain | no | - |
  | red aircraft warning light | 9 | 1 x 1 m | 2 × 3 | 2: node 162 at 83 m, node 459 at 22 m behind a track surface | no | - |
  | neon cowgirl / neon wheel / light arch | 1 / 12 / 17 | - | 4 × 15 / 5 × 4 / 2 × 10 | 1 at 43 m (49 m above the road), 2 at 76 / 92 m, 5 at 66 ... 108 m | no (glow only) | - |
  | lit facade | 11 | - | static | 6 at nodes 1020-1023 beside the tunnel, 17 ... 48 m, behind the tunnel wall | no | - |

  Rule: a light only where the lamp reaches the road with a range of about 35 m at most and nothing of the track
  stands in between (pool lights cast no shadows, a light behind a wall would shine through it).
- Classes (`CLASSES`, all `"outside": 1.0`, inset 0): `flasher` energy 7, range 18 m, attenuation 1.0, size 0.3,
  radiance 10; `neon_sign` 9 / 28 m / 1.0, size 1.5, radiance 4; `neon_strip` 9 / 34 m / 0.9, size 1.0, radiance 6;
  `fairy_tree` 1.5 / 10 m / 1.0, size 0.6, radiance 3. Gain 1.0. Energies chosen strong (the owner wants lights that
  show on the road); tune in game.
- Knocked over: every lamp has its prop index (a flasher's two lamps go out together; the trees too).
- Checked with `verify/track_lights.gd -- --track=TR4`: every lamp on its sprite quad at the group's uv (at most
  0.007 m), at least 1.0 m above the foot, at least 1.3 m from any track surface (strips 6.3 m, Cash 9.7 m); the frame
  tables against `TR4_anim.json` (delay, frame count, a colour per frame) and `prop_anim_frame` for race clocks
  0 ... 400 (gain and colour); every shining animated light's energy and colour while driving (11143 light-frames
  with the barrels); a light assigned at every lamp's node; a flasher knocked over: both lamps and their reflections
  off, back when stood up.

### Magenta obelisks (TR4)

Reloaded only, part of the pool lights ("Track lights"). The magenta "towers" along TR4's edge (around segment 214 and more) are
neither 3D models nor sprites: they are painted into the outermost terrain strips (0 and 9) as texture 0/12C0, a
dark obelisk with two magenta neon strips (columns 11-32 of 128, the magenta at columns 15-30, rows 60-100) on a
transparent tile; the chunks of nodes 180-436 and 928-1012, both sides, so an obelisk every 2 nodes per side, about
14 m outside the road edge (340 in all). Found by scanning every TR4 texture for magenta texels (r, b > 120, g <
0.6 × min(r, b)): only 12C0 among the track surfaces (06B0 has 50 stray texels; the rest are sprites); the 3D models'
textures (`TR4_frn1*.png`, `TR4_side.png`, `TR4_top1.png`) have none.

- Glow: `data/lights/emissive_TR4.json` entry 0/12C0 (threshold 0.15 ... 0.22 on the sRGB luminance inside the uv box u
  0.08 ... 0.26, v 0.44 ... 0.8: exactly the 397 magenta texels; strength 4), so every obelisk shines.
- Lights: `data/lights/towers_TR4.json` (the edge format, `"tower"`: texture, uv (0.1758, 0.625) = the obelisk's centre
  column 22.5 and the middle of the magenta rows, u tiled, and the runs). Measured on the glb: on every 0/12C0
  triangle the point at that uv (barycentric in uv), 340 points; one lamp every 4 nodes per side (left at nodes ≡ 0,
  right at ≡ 2 mod 4, like the tubes), and only where the line from the obelisk to 2.5 m above the nearest road point
  crosses no track surface: the obelisks standing 11 ... 14 m high on top of the embankment (left 236-252, right 194,
  294-378, 934-990) have the terrain in between and only glow. 80 lamps left (184-232, 256-436, 932-1012), 46 right.
- Class `tower_neon`: weak, energy 2.5, range 22 m (the road edge 11.5 ... 15 m away), attenuation 1.0, inset 0.5 m
  (off the strip towards the road), `"outside": 1.0`, size 0.6, radiance 4, colour (255,40,250) (the strip texels
  (227,7,223) scaled); gain 1.0.
- Checked with `verify/track_lights.gd -- --track=TR4`: every lamp on a 0/12C0 triangle (at most 0.006 m) at the uv
  (at most 0.0006 off), 11.5 ... 15.1 m outside the road edge, a free line to the road, the light at least 0.45 m
  from any surface, one every 4 nodes through the runs (0 gaps), a tower light at every lamp's node while driving.

### Foundry, chevrons, LED sign and other glowing props (TR7, CY1, TR4, TR1, CL3)

Reloaded only, part of the pool lights ("Track lights") and "Light glow" (emission). The remaining light sources of the
research table (EXE.md "Lights in the tracks"), 2026-12-05. Measuring method as for TR4's signs: the glowing texels of
the sprite / model texture by the emission mask itself (`TrackMaterial.sprite_emission`: max channel, optional saturation, uv box;
previewed offline on the exported textures, the mask in magenta, before anything went in), the lamp = the centroid of
those texels read off the glb quad `prop_<i>` at that uv; for a pool light the distance to the road and whether the
line from the lamp to 2.5 m above the road crosses a track surface (the rule of "Signs and flashers (TR4)").
Generator scripts stay outside the repo.

- **TR7 foundry** (`data/lights/foundry_TR7.json`, kind `foundry`; hall nodes 1012 ... 64):
  - Pour streams, d29 (slots 29-31, 3 × 5 ticks), 9 at nodes 3-36 and 1016 / 1020, 34 ... 41 m left of the road: one
    light per stream (the ladle d32 hangs right above it, so one light for both) at the stream's centroid (uv 0.506,
    0.519), 8.6 m up, 28 ... 35 m from the road edge; class `molten_pour` (255,235,150), energy 8, range 30 m,
    attenuation 0.7, inset 7 (the light 7 m off the stream towards the road, so range 30 still reaches the road edge;
    the car reflects the stream itself; until 2026-12-05 range 40 at the stream, inset 0.5, attenuation 0.9: it
    covered the whole hall), flicker 0.08 at 2 Hz; `frame_gain` [0.961, 0.992, 1.0] (the frames' summed glow: about constant).
  - Sparks, d0 (slots 0-3, 4 × 7 ticks), 13 at nodes 4-51 and 1020, mostly 13 ... 15 m left, 7 ... 10 m up (three at
    nodes 48-51 near the road): class `sparks` (255,200,80), energy 3, range 12 m, at the burst's centroid (0.481,
    0.520); `frame_gain` [0.95, 1, 0.23, 0] in step with the sprite (burst, spread, red embers, nearly gone; from the
    bright yellow-white spark texels per frame).
  - Molten channel: the orange band of terrain texture 0/03B0 (rows 20-41 of 111, centre v 0.279), strip 1 left of the
    road, about 41 m from the node: 9 lights every 8 nodes (the nodes divisible by 8, 1016 ... 56; at the hall's end,
    nodes 60-64, the strip fans out and the band runs off diagonally: none), each 3 m above the band's point (on the
    surface a light would not light it); class `molten_channel` (255,184,85), energy 7, range 30 m, attenuation 0.9,
    size 2 (until 2026-12-05 18 lights every 4 nodes, 1.5 m up, energy 5: the floor gets about the same light with
    half the lights, a bit less right on the band, a bit more beside it).
  - Glow only: the ladle d32 (static, the molten metal in its mouth: max 0.75 ... 0.9 inside u 0.4 ... 1, v 0.55 ...
    1; the rusty rims stay dark), the furnace d39 (static backdrop 62 m left of node 60: the orange pillars and hot
    floor lines, saturation ≥ 0.5), the stream and sparks sprites themselves, 0/03B0 (the channel band) and the far
    hall wall 0/03C0 (the dark red heat glow at its foot, luminance 0.08 ... 0.14 inside u 0.27 ... 0.75, v 0.8 ... 1:
    749 texels, all red-brown). Left out: the walls 0/04B0 / 0/04C0 (their red is painted girders, the mask caught
    0 ... 6 texels).
- **TR7 curve chevrons**, d40 (slots 40 / 41, 2 × 18 ticks), 25 at curves (nodes 85-985), 6 m up, 11 ... 24 m from
  the road: frame 40 lights the left chevron, 41 the right one (warm white dots on dark blue). Glow: max 0.5 ... 0.7
  (the blue ground and the unlit dots stay dark). Light: two groups in `data/lights/signs_TR7.json`, one lamp per chevron at
  the lit dots' centroid of its frame (u 0.421 / 0.590, v 0.50: the dots form a ">" so the centroid lies near the tip,
  not at the chevron's box centre), `frame_gain` [1, 0] / [0, 1]; class `chevron` (245,237,154), energy 2, range 12 m,
  inset 0.3, size 0.4. A knocked sign switches both off.
- **TR7 antenna** (model 2 `ANT`, 65 m left): the red warning lights glow (6 texels, saturation ≥ 0.5); no light.
- **CY1 LED sign** "EXPRESS LANES CLOSED", d7 (static), 2 at nodes 1185 / 1519 over the road edge (5 m out, 7.2 m
  up): glow on the amber LED dots (max 0.5 ... 0.7; the grid stays dark); light in `data/lights/signs_CY1.json` at the dots'
  centroid (0.488, 0.482), class `led_sign` (195,172,13), energy 2, range 12 m, inset 0.3, gain 1.0.
- **TR4 shops and backdrop** (glow only, `data/lights/emissive_TR4.json`): Pawn Brokers d38 (13, front slot 38: magenta
  neon, saturation ≥ 0.5), Bondsman / Bail d39 (3), Late Nite Hotel d47 (1, 44 m up), the shops' back side slot 36
  (door lamp and the brightest door streaks inside a uv box), high-rise d40 (slots 40 / 41: windows, the back's red
  glow band), skyline d42, pyramid d43 (the red fire at the tip only, steady: the game does not animate it), facade
  model 3 (floodlights and windows), portal model 1 (the cyan arch, the hazard stripes left out by a uv box); terrain:
  house fronts 0/07B0, 07C0, 08B0, 08C0 (lit windows, luminance 0.35 ... 0.55), night city 0/10B0, 10C0 (light dots),
  casino interior 0/06B0 (the two chandeliers only, v 0.1 ... 0.34). No pool light for the Pawn Brokers shops: even
  the 3 nearest (nodes 520, 524, 722, 23 ... 26 m out, 11 ... 15 m up) stand on the embankment above the trench, every
  line from the sign to the road crosses it (1 ... 4 track surfaces) and the road is 30 ... 41 m away, so a light would
  shine through the wall. Left out: 0/12B0 (the magenta halo is luminance 0.1: no clean mask).
- **TR1 fuel pumps**, d31 (4, 20 m from the road): the yellow GAS globe glows (uv v 0 ... 0.2; the red pump stays
  unlit); no light.
- **CL3 lighthouse** (model 0 `fron`, prop 762, node 1382, 72 m left, 42 m high): the game does not animate it. CL3
  has no animated description (EXE.md "Animated props": none on CL1-3), a 3D model is drawn with its one texture set
  (the drawer `0x59490` → `0x66738`, no frame or rotation term), the model has a single material and 30 vertices (no
  beam geometry), and no sprite near it is a beam. Its lantern windows are painted with the sky mirrored in them, unlit
  (CL3 is a day track). Reloaded adds only a faint lantern glow (the windows, max 0.3 ... 0.45 inside u 0.27 ... 0.68,
  v 0.09 ... 0.19, strength 0.8) and no light (72 m from the road, a day track); no rotating beam, since the game has
  none.
- Checked with `verify/track_lights.gd` (TR7, CY1, TR4 and every other track with lights): every new lamp on its quad
  at the group's uv (at most 0.007 m), the channel lamps 3 m above the 0/03B0 band at its row, one every 8 nodes, the
  frame tables against `<T>_anim.json` and `prop_anim_frame`, the chevrons' alternation, a light at every lamp's node
  while driving, a chevron and the LED sign knocked over (lights and reflections off, back when stood up); the static
  glow with `verify/prop_anim.gd --check` (every listed material found and glowing, no other prop material glows).

### Emissive painted lights

Reloaded only (game panel "Light glow", yellow, 0 ... 2, default 1, `--glow=<k>`, right below "Light strength";
`--glowview` shows the glowing texels in magenta on darkened listed textures, a debug view). The lamps the game paints
into its track textures were lit like everything else: on a dark track (TR4, ambient 0.24) a painted tube was a dim
grey line, and the car's paint reflected only a few per cent of it. Now the bright texels of the listed textures emit
light, so they look lit in the main view and the "Reflect scenery" probe sees them bright: paint and glass reflect
them (thin lines of light along the car's sides on TR4).

- Shader (`track_material.gd` `TRACK_SHADER` with `TRACK_EMISSION_UNIFORMS` / `TRACK_EMISSION`): mask = smoothstep(lo, hi) of
  the texel's sRGB luminance (0 ... 1, the value an image editor shows), × 1 inside the uv box (u0, v0, u1, v1 of the
  texture tile, v down, tested on fract(UV)), else 0; EMISSION = texel colour × tint × mask × strength × "Light
  glow". The emission has the texture's own colour (blue-white tube, amber bars, cyan lamp). Strength above 1 is HDR:
  the main view shows it through the bloom above `GLOW_HDR_THRESHOLD` (see "Bloom and haze"), the probe keeps it (checked: the car's pixels got
  brighter again from glow 1 to 2, which a clipped probe would not show).
- Only materials with an entry get the emissive variant; every other track surface keeps the plain shader (no
  per-pixel cost). Pixels of surfaces without an entry are unchanged (TR4 segment 402 and CY1 segment 1100, chase
  view, `--stand`: 0 of 1,014,687 / 966,214 compared pixels differ; car, its shadow and the HUD clock excluded, which
  change from run to run). "Light glow" 0 = exactly the old look (0 differing pixels outside the car on both).
  Emission does not light other surfaces: the road next to a strip does not get brighter (its painted light pools
  stay as they are); real light comes from the pool lights ("Track lights") only.
- Data: `data/lights/emissive_<T>.json` (committed, our own measurement: names, thresholds and boxes, no game pixels):
  `{"track", "kind": "emissive", "entries": [{"texture", "threshold": [lo, hi], "strength", "tint"?, "uv"?,
  "comment"}]}`. `texture` is the glb's material name (`background/0/12A0`) or the FAM id (`0/12A0`; the converter
  names the materials `background/<chunk>/<id>`, the FAM ids of `data/lights/tunnels_<T>.json` map 1:1). Loaded in
  `TrackMaterial.apply_to` (`load_emissive`); "Light glow" sets `glow_gain` on the collected materials (`set_glow`).

  | Track | Texture | What | Threshold | uv box | Strength |
  |---|---|---|---|---|---|
  | TR4 | 0/12A0, 0/17A0 | barrier at the road edge (strip 2 / 7, 282 chunks): blue-white light tube on top | 0.55 ... 0.85 | v 0.25 ... 0.53 (tube rows; the grille below not) | 6 |
  | TR4 | 0/GA00 | barrier fence (left / right fence, 280 chunks; 389 before the EXE fence rules): the same tube | 0.55 ... 0.85 | v 0 ... 0.35 | 6 |
  | TR4 | 0/06C0 | tunnel ceiling: 2 × 2 amber bars | 0.42 ... 0.6 | v 0.08 ... 0.42 (the orange speckle stays below) | 4 |
  | TR4 | 0/09C0 | arch 88-91: 2 × 2 amber bars | 0.25 ... 0.45 | v 0.05 ... 0.4 | 4 |
  | CY1 | 12/C000 | round ceiling lamp with halo | 0.3 ... 0.8 | - | 4 |
  | CY2 | 12/B000 | ceiling-edge fixture, warm tube | 0.45 ... 0.8 | - | 4 |
  | CY3 | 6/C000 | ceiling band (sodium) | 0.4 ... 0.8 | - | 4 |
  | CY3 | 6/B000 | pair of small wall lamps | 0.3 ... 0.7 | - | 4 |
  | TR3 | 0/06B0, 0/07A0 | brass wall lamp above the windows | 0.5 ... 0.8 | v 0 ... 0.2 (the lit sill and the window pictures not) | 4 |
  | TR6 | 0/09B0 | barred cyan wall lamp | 0.35 ... 0.7 | - | 4 |
  | TR4 | 0/12C0 | outermost terrain strips: dark obelisk with two magenta neon strips | 0.15 ... 0.22 | u 0.08 ... 0.26, v 0.44 ... 0.8 (exactly the 397 magenta texels, luminance 0.27) | 4 |

- How TR4's strips were found: the glb's materials sorted by bright bluish texels; the only terrain textures with a
  blue-white tube are 12A0 / 17A0 (one picture: barrier with the tube on top and a grille) and GA00 (the fence with
  the same tube); 02B0's white band is the painted road edge line (not a light). The 70 × 4 streaks 2300 / 4400 are
  roadside sprites (`prop_*`, "Glowing sprites" below); the magenta pillars are track surfaces after all: the
  obelisks of 0/12C0 ("Magenta obelisks (TR4)"). Confirmed with `--glowview` on TR4 segment 402 (the barrier tubes along both road edges).
- Glowing sprites (TR4, 2026-12-05): roadside sprites are StandardMaterial3D, not the track shader, so they get the
  material's own emission instead: animated descriptions listed under `"sprites"` in `data/lights/emissive_<T>.json`
  (`{"descr", "threshold": [lo, hi], "strength", "saturation"?, "uv"?}`) get one emission texture per frame
  (`track_material.gd` `sprite_emission`: the frame × smoothstep(lo, hi, max(r, g, b)), the HSV value, because neon is
  saturated and its luminance low; × smoothstep on the HSV saturation if given; 0 outside the uv box), set on the
  glb's material (frame 0, so the sprite glows with "Animated props" off too) and on the description's animated copy
  (swapped with the frame in `_animate_props`); `emission_operator` multiply (the default add would add the white
  emission colour to every texel), energy = strength × "Light glow". Only TR4 has entries, so no other track
  changes (`verify/prop_anim.gd --check` passes for all tracks). TR4: cowgirl d1, neon wheel d12, light arch d17,
  Cash Cabaret d20, neon strips d23 / d44 (threshold 0.55 ... 0.8, Cash 0.45 ... 0.7), barrier flashers d26 (0.85 ...
  0.94, saturation 0.25 ... 0.4, v 0 ... 0.18: only the lit yellow lens, not the unlit lens' white glints nor the
  yellow stripes), strength 1.5. Not glowing: the white / red blinkers d6 / d9 (2 × 2 texels), the fairy-light trees
  d5 and the lit facade d11. In the car's probe the props stay ambient-only ("Car materials").
- Static glowing props (2026-12-05): a `"sprites"` entry with `"material"` (the glb material name of a static bitmap
  slot, `foreground/0/3200`, or of a 3D model's texture, `props/2/0/assets/ANT`; the naming differs per track, CY1 uses
  `foreground/7/0000`) instead of `"descr"`: `track_material.gd` `static_sprite_emission` gives that material (shared by every
  prop drawing it) the emission texture of its own picture with the same mask, operator multiply, energy = strength
  × "Light glow"; kept as a meta on the material, so a reload of the cached glb does not rebuild it. Used on TR7, CY1,
  TR4, TR1, CL3 ("Foundry, chevrons, LED sign and other glowing props"); `verify/prop_anim.gd --check` checks every
  track: each listed material found and glowing, no other prop material glows (tracks without entries unchanged).
- Not emissive on purpose: the painted light pools on the tunnel roads (CY1, CY2, CY3, TR4) and the AL3 gallery's
  window light (painted ground), CY1's grey bar 12/B000 (a ledge, see "Tunnel lights").
- Glow / bloom: on since 2026-12-05, see "Bloom and haze" below.

### Bloom and haze

Reloaded only, both on by default; every knob and the per-track values: [LIGHTING.md](LIGHTING.md) "Bloom" / "Haze".

- Bloom = Godot's Environment glow before the tonemapper (`scene_light.gd` `GLOW_*`, `apply_post`). Threshold 1.3
  (scale 2): the sky picture is unlit (≤ 1), a level sunlit surface is L ≈ 1 and a steep sun-facing face ≈ 1.2, so day
  scenes do not bloom; only the HDR emissive lights (strength 1.5 ... 6) and the car's sun glint do. Additive blend,
  levels 2 ... 6 (weights 0.3 / 1 / 0.8 / 0.6 / 0.3; until 2026-12-05 0.3 / 1 / 0.6 / 0.4 on 2 ... 5), intensity 0.8,
  no `glow_bloom`. Measured 2026-12-05 (1600x900,
  segment 100, standing, bloom 1 vs 0, HUD / debug text rows excluded): AL1 mean |d| 0.0001 / 255 (max 1), CL1 0.0013
  (max 4), TR1 0.0016 (max 3); re-measured with the 2026-12-05 levels and Far glow 1: AL1 0.0000 (max 0), CL1 0.0001 (max 1),
  TR1 0.0000 (max 0); TR4 segment 300: 4.7 / 255 on average, 9.6 % of the pixels change by more than 8
  (halos around the obelisks and barrier tubes).
- Far glow (2026-12-05): far thin lights (TR4 obelisk stripes, barrier tubes at 100 ... 500 m) were only thin lines
  without a halo: the mipmaps average them with the dark texels around (on the track textures the luminance mask is
  taken from the averaged texel and vanishes altogether), so their emission fell below the threshold. Fix: every
  emissive texture also gets a max-filtered "peak" mip chain, blended in by "Far glow" (`--farglow=<k>`, default 1,
  0 = old); mip 0 is unchanged, so near lights are not brighter. Chosen over a derivative-based gain because the
  real coverage of a light inside a texel is unknown per texture (a gain would over-brighten wide lights) and a
  clamped-LOD sample aliases (thin lines flicker); the peak chain needs no per-texture tuning and works for the
  StandardMaterial3D sprites too (composed into their emission texture). Details: LIGHTING.md 1.2.
- Haze = Godot's exponential depth fog (`fog_enabled`, not volumetric): opacity 1 - exp(-density × distance).
  `fog_sky_affect` 0, so Godot's fog never touches the horizon picture (in fog zones the sky shader mixes it towards
  the haze colour itself, LIGHTING.md 1.6 "Horizon fog"); the colour is the mean of the picture's rows 6 above to
  2 below the skyline row (the row the sky shader puts at elevation 0), so the fogged far scenery runs into the picture
  without an edge. Sampled colours (sRGB): AL1 #174715 (forest), AL2 / AL22 #17293b, AL3 #3a4b6e, CL1 #8999ae,
  CL2 #8a8478, CL3 #beab80, CY1 #4e5724, CY2 #707478, CY3 #77706e, TR1 #df781f, TR2 #374a17, TR3 #93989e, TR4
  #000000 (mountain silhouette; overridden), TR5 #dd9457, TR6 #9a8580, TR7 #484b4e. Where the skyline is a dark ground
  band (AL1, AL2, AL22, AL3, CY1, TR2) a haze would only darken the distance: haze 0 there
  (since 2026-12-27 a thin one in a colour of its own, docs/LIGHTING.md 1.1.3).
- Mirror: it renders with the world environment (glow and fog included); its tunnel copy (`SceneLight.mirror_env`) gets the
  same glow / fog values (`apply_post`). The car's "Reflect scenery" probe has no glow (no post-processing in
  probes); whether Godot fogs the probe pass was not checked: the probe sees the scenery close to the car, where the
  haze is a few per cent at most (TR3: 4 % at 10 m), so the reflections look about the same either way.
- Not done: volumetric fog (would show the lamp cones; costly), height fog, a sun-scatter tint. FPS not measured.

### Sea

Reloaded only, on by default (2026-12-16, `track_water.gd`, class `TrackWater`; panel "Sea" in "Scenery &
rendering", reloads the track; `--nosea` / `--sea`). Knobs: [LIGHTING.md](LIGHTING.md) 2.9. The classic look's
water, not part of Reimagined: it was born there and taken over on its own. Reimagined keeps its own sea
(`reimagined_ocean.gd`, class `ReimaginedOcean`, "Reimagined" below: driven by `--reimagined`, `data/reimagined/<T>.json` "ocean", the
HDRI sky and the look variants, with a far plane under the distant landscape); a track drawn in Reimagined
(CL1 with `--reimagined`) gets that one and none of this (`TrackWater.apply`'s `reimagined`), every other track and CL1
without `--reimagined` this one.

- The game paints the sea into the coast's outermost terrain strip and the world ends at its edge. CL1: strip 9
  (right) along the whole road, texture 8/C000 (blue water with painted waves, then dark shore rocks, sand towards
  the road). CL3: strip 9 from chunk 200 (node 800) to the end, 8/C000, and strip 0 (left) at chunks 413-459 (nodes
  1652-1839, the bay inside the lighthouse loop), 7/C000; both materials show the same picture (blue water, white
  surf, rocks, sand). The variants T and R have the same strips with their own pictures (T: the sunset's sea).
- That strip gets `WATER_SHADER` (variant SHORE): the sand and rocks stay the game's picture (the table's `shore` =
  the v range where the water ends: CL1 0.47 ... 0.6, CL3 0.40 ... 0.52), the water part becomes water: three layers
  of moving wave normals (a tiling noise made at run time, no asset), the sky mirrored with Fresnel (Godot's own
  reflection of the environment, i.e. the horizon picture; dark and clear looking down, a mirror at flat angles),
  turquoise shallows and a foam fringe along the rocks.
- One level plane per side with the same shader lies at the strip's height and reaches 3.2 km beyond the strip on
  every side, past the camera's far plane (3 km). From 1.1 to 2.7 km the water turns into the horizon picture's own
  colour in that direction (mapped as the sky shader maps it, with its horizon fog): the painted horizon shows the
  sea below its horizon line, so where the plane ends the painted sea goes on without a line.
- No edge, no fighting: plane and strip are at the same height and the shader works in world space, so where they
  overlap both give the same pixel. The plane is cut by a mask bitmap (20 m per texel): sea = what a flood fill
  reaches from a point 150 m off the strip's outer edge, stopped by the strip's centre line and by its straight
  continuation beyond both ends (direction from the point 40 m back). So the plane ends inside the strip's water part
  and does not show under the road or through the open edges of the world. CL3: one mask and plane per side (strip
  number); the outer coast's mask also counts the mainland east of the continuation at node 800 as sea, but the land
  there lies far above the sea level (checked from nodes 300-760 with the haze off: no water shows).
- The sun's glitter is emission, not Godot's light specular (`specular_disabled`): GGX of the water (F0 0.02, its
  roughness) through the car's sun-highlight cap (`CarMesh.SUN_SPEC_GLSL`: the sun's brightness at most
  `COAT_SUN_ENERGY_MAX`, the peak through `COAT_SUN_KNEE`) × `GLITTER`. With Godot's own specular the low-sun floor's
  energy (CL3 T 7.1) would light a blown sun path. Not shadowed (emission).
- Haze: the water computes the environment's exponential fog itself (`FOG` output, the density of
  `SceneLight.apply_haze` every frame), but towards the horizon picture's colour in that direction (the painted sea at
  the horizon; in the sea mist zones the picture carries the horizon fog, so there it goes towards the mist). With
  the haze colour itself (the skyline's mean: CL3 beige #beab80) the open sea turned beige where the game shows its
  painted blue sea, and the far water did not meet the picture (Godot's fog does not touch the sky).
- The road reflections' roughness tag (0.96 ... 0.99) is kept off the shore's blend (the water writes at most 0.95, the land
  part 1.0).
- Per track: CL3's painted sea is a brighter blue under a golden sky, so CL3 has bluer `deep` / `shallow` and
  `reflect` 0.35 (× the sky's mirror picture: at the flat angles from the cliff road the golden sky's reflection
  covered the blue). Variants: T has other water colours (`deep` / `shallow` per "<T>/<V>" entry: CL1 T rose, CL3 T
  amber with the full reflection, taken from the painted sunset sea); R keeps the day's.
- CL2 has no sea strip (its coast strips 6/B000, 6/C000 are cliff and sand; the sea is only in the horizon picture),
  so it keeps its painted look. TR2's and TR7's blue textures are roofs and glass fronts (a scan of every terrain
  texture for water blue).
- Lake (AL2 / AL22 and their T / R variants, 2026-12-16; table entry `"kind": "lake"`): the mountain lake lies in
  strip 0 (left) from chunk 160 to 278 (nodes 640-1112, 7/C000) and in strip 9 (right) at chunks 178-179 and 204-217
  (nodes 712-871 around the bridge 724-811, 8/C000); the bridge chunks 180-203 have no lake strip. Both textures
  show the same picture: blue water (v 0, the outer edge) to about v 0.52, a dark bank line, the green bank to v 1.
  The strips lie level at y -30, painted bank included (the next strip, 7/B000, rises from there).
  - The strips become water as on the coast (`shore` 0.51 ... 0.55 since 2026-12-17). The few faces that are not level (closing edges
    at a strip's start, chunk 160 and 178, up to y 68) keep the game's picture (variant `LAKE`: a face whose normal is
    not vertical counts as land).
  - Beyond the strips the world ends; the first version (4922d72) stopped there, so from the road the lake was a
    narrow strip and behind it the flat horizon picture, pale and hazy (its rows below the horizon line are the near
    bank: forest and rocks, with a thin painted lake band at the very bottom). Now one level plane, 0.3 m under the
    strips (`LAKE_DROP`: they hide it where they lie, nothing fights), continues the water to the horizon, 3.2 km
    beyond the lake strips as for the sea: from the road before the bridge (node 690) the whole bay left of the road
    up to the bend's far shore and on to the horizon, and right of the bridge the open water between the bridge and
    the forest; the bridge stands in water on both sides.
  - The mask (`_build_lake_mask`, 20 m texels) is not the coast's flood fill: the strip has a gap (the bridge) and
    its ends turn away from the lake, so straight continuations cut the bay wrongly. It is built from two distance
    fields (each texel keeps the nearest seed its neighbours pass on, Euclidean): water seeds = the outer half of
    every lake strip and the terrain of the bridge chunks; land seeds = the outer edge of the outermost strips (0
    and 9, not lake) of the whole track wherever that edge lies no higher than its road + 3 m (`LAKE_SEE`): only
    there could the void beyond be seen from the road. A higher edge hides what lies beyond it, so the water goes on
    behind it (the forest bank right of the road before the bridge, the hillside outside the bend after it). Full
    water where the lake is the nearer edge, fading out until the land edge is 1.6 times nearer (`LAKE_SHARE`, a
    ratio: sharp near the track, soft far out), and within 2.6 km of the lake (`LAKE_RANGE`), fading out over 500 m
    (`LAKE_EDGE`). The plane blends into the horizon picture (what the sky shows behind it) with the mask's value,
    so there is no cut line in the open. Road, bank and verges seed nothing: the plane lies under them, hidden (no
    terrain of the lake section is below y -30.04). First version of the same day (a plain halfway split between
    lake strips and all other outermost strips): the water ended at a straight line in the open, e.g. right of the
    road at node 859 (the split towards the hillside after the bend). Since 2026-12-17 also water seeds: outer edges
    of outermost strips within 60 chunks of the lake's section (`LAKE_NEAR`) that dip more than 2 m under the water
    (`LAKE_DIP`): the valley left of the road at nodes 428-560 (strip 0, chunks 107-134, down to y -59) is the
    lake's shore there; from the hill at node 424 the game showed the horizon picture's painted lake band below
    the road (no terrain texture of AL2 other than 7/C000 and 8/C000 is painted water: scan of all of them), now
    the plane fills the valley and runs on to the painted far side. The valley is its own lake (second plane and
    mask): at -30 the main lake's plane drowned the valley's slopes (node 483); its level is the 5th percentile of
    those outer edges' heights + 0.5 m (`LAKE_VALLEY_UP`; AL2 -58.3). The two lakes never meet in a step: each
    fades out before the halfway line to the other's water (`LAKE_SPLIT` 0.6 ... 0.95 of the distance ratio); between
    them (nodes 560-640) hills and forest hide the gap anyway. The start (chunks 0-4) and
    the finish (565-577), also low, lie outside `LAKE_NEAR`. Leak checks: nodes 400, 520, 600, 900 and 1000
    looking north, 1150 (the lake seen from afar, correct), 1180, 1300: no water where the picture belongs. The mask
    costs some 0.4 s at the track's load (once per track and run).
  - Reflection and far colour (`LAKE_FAR`, 2026-12-17): the lake does not use Godot's sky reflection (that
    mirrored the horizon picture crisp and unhazed, while the direct view sees the far shore through the lake mist:
    the lake read as a clean mirror). It computes its own: the view reflected off the wave normal looks up the
    horizon picture's upper half (mirrored at its horizon line; below it the picture is the near bank, never
    water), hazed towards the environment's fog colour as if it lay `haze_d` 1500 m beyond the water point (the far
    shore), × Schlick Fresnel (F0 0.02: looking down the water's own colour, at a flat angle the reflection, broken
    up by the waves) × `reflect`; the body colour (`deep` / `shallow`) takes the rest. Far out (the far fade) the
    same with a flat normal, mixed over `deep` by `far_mirror` 0.75, so the plane meets the painted far shore at the
    horizon line. The water's haze and the bank's go towards the environment's fog colour, as on the land around.
  - The painted bank of the lake strips (AL2 nodes 808 / 844, 2026-12-17): it looked glossy, with blue streaks.
    Causes: the strip's texture was sampled with the repeat sampler over the whole v range, so at the far mips the
    painted water row (v 0) blended into the bank's yellow row (v 1); now sampled as TrackMaterial does (v held
    inside the first and last texel row). And the shore range reached into the dark bank line (0.52 ... 0.62 plus
    the edge noise): now 0.51 ... 0.55. The bank is the game's matte picture again (node 808: mean colour difference
    to `--nosea` over the bank 35 -> 8 of 765, the rest is the haze colour).
  - Values: green-blue `deep` (0.03, 0.11, 0.13) / `shallow` (0.06, 0.18, 0.17) (darker before 2026-12-17), calmer waves (`wave` 0.22
    instead of 0.5), no foam, `reflect` 0.65 (0.8 before the plane: the larger surface read too pale), `far_mirror`
    0.75; T darker (0.03, 0.05, 0.06) / (0.07, 0.10, 0.09); R keeps the day's. Glitter as for the sea. Under the lake
    mist (fog zone 590-1100) the water's haze goes towards the mirrored picture's colour. The bridge's terrain overlaps (`AL2_overlaps.json`, two lake meshes
    at chunks 255 / 263) are unchanged (`verify/terrain_textured.gd`).
- Cost (1600 × 900, RX 9070 XT): CL1 node 180 looking at the sea, `--print-fps`: 2.49 ms (on) against 2.47 ms
  (off); CL1 field start `--fxbench=145,265`: render GPU time the same within the noise (1.66 / 1.67 / 1.89 against
  1.68 / 1.67 / 1.89 ms mean).
- Known limits: no breaking waves and no depth (a level plane, the strip's foam is a fringe); the water does not show
  the scenery mirrored (only the sky picture); the mirror and the car's probe draw it like the main view.

### Anti-aliasing, ambient occlusion, eye adaptation, colour grade

Reloaded only (post_fx.gd, 2026-12-15): MSAA 4x with alpha to coverage on the track's cut-out surfaces, subtle SSAO,
an exposure curve driven by the depth into long tunnels (a short glare driving out, settled always at exposure 1, so
the painted tunnels and sky keep their look; chosen over Godot's luminance-based auto exposure for that reason), a
per-track colour grade (a per-pixel motion blur was tried and removed again on 2026-12-17, a depth-aware speed blur
on 2026-12-21: it smeared the opponents beside the car; history in git). Why each was built this way, what was tried and rejected (SMAA, SSIL, alpha to coverage on
the props), the measured cost and every knob: [LIGHTING.md](LIGHTING.md) 1.11 and 2.8.

#### Anti-aliasing modes (2026-12-17: TAA and FSR 2 added)

Panel "Anti-aliasing" (Graphics → "Quality & performance"), `--aa=off|msaa2|msaa4|msaa8|taa|fsr2` (the older `--msaa=0|2|4|8`
and `--nomsaa` still work). Default: FSR 2 (since 2026-12-17; MSAA 4x before: Sebastian found it clearly better in motion).

| Mode | What it smooths | Price |
|---|---|---|
| MSAA 2x / 4x / 8x | polygon edges; alpha-cut edges (sprites, leaves, fences) only through alpha to coverage, coarsely; nothing once a leaf is smaller than a pixel | sharpest picture, no ghosting; the most GPU time of the three |
| TAA (Godot's) | everything, over time: leaves, far crowns, thin wires, shader aliasing (specular, road texture) | clearly softer picture (also the road texture and HUD-less 3D lettering); ghosting behind fast motion |
| FSR 2 (2.2, at the render scale: 1 = native) | the same as TAA | much sharper than TAA (own sharpening pass, `FSR_SHARPNESS` / "FSR 2 sharpening" / `--fsrsharp=<x>`, Godot's scale: 0 = sharpest ... 2 = none, default 1.5); ghosting risk as TAA; with "Render scale" below 1 it also does the upscaling |

How the temporal modes are wired (post_fx.gd `apply_aa`, `temporal()`):

- No MSAA and no SMAA with them (MSAA off: alpha to coverage does nothing, the leaves are the plain cut, which the
  jitter resolves over time). The main window gets TAA or FSR 2 (`Viewport.scaling_3d_mode`, owned by PostFx; the
  panel's "Render scale" only sets the scale); the rear-view mirror's SubViewport gets TAA in both.
- Motion vectors: Godot writes them for everything opaque and alpha-cut, also for what the vertex shader moves by
  `TIME` or by the camera's place (the grass' wind and growth, the cards turning to the camera): checked with
  `--mvview` (Godot's motion vector debug draw: the standing camera shows vectors on the waving grass only).
  Nothing in the project moves vertices by a per-frame uniform, so nothing needed a hand-written previous position.
  No motion vectors: blended surfaces (smoke, dust, glass, skid marks, lamp glow), which may smear or ghost.
- The plants' dissolve (model <-> card, forest, scatter's far end) is a screen pattern. In the temporal modes
  it moves every frame (global shader uniform `temporal_dither`, project.godot `[shader_globals]`, set in
  `PostFx._pre_draw`; `DITHER_STEP` px per frame over 64 frames) and so adds up to an even cross-fade; in the
  other modes the uniform is 0 and the pattern stands as before.
- The CompositorEffects (road reflections, sun glare, vignette) run after the transparent
  pass, which in Godot is BEFORE the temporal resolve: they work on the jittered frame and are resolved with it (no
  change needed). SSAO and bloom are Godot's own and unchanged. The car's
  reflection probe and the cockpit's light probe render on their own, without any of this.
- A camera cut (view change, reset) has no history reset in Godot: the first frames after it blend with the old view.

Cost, CL1 with `--reimagined`, 5120 x 1440, driving 150 km/h (`--perf=base`, GPU time of the main viewport, ms):

| | MSAA 4x | TAA | FSR 2 |
|---|---|---|---|
| seg 12 | 9.3 | 7.0 | 7.8 |
| seg 330 | 5.9 ... 6.9 (three runs) | 4.8 | 5.7 |

Stills (seg 1180, standing): FSR 2 gives the cleanest leaves and far crowns and stays sharp; TAA is as smooth but
visibly soft everywhere; MSAA 4x keeps stair steps on leaf edges. Stills cannot show ghosting at speed, so MSAA 4x
stays the default until the temporal modes are judged in motion.

#### Flicker of a still picture (2026-12-17)

With FSR 2 the picture shimmers while the camera stands still (CL1, `--reimagined`). Measured with the flicker probe
(verify/flicker_probe.gd + verify/flicker.py, main.gd `--flicker`, verify/README.md): the car is held at `--seg`,
the HUD hidden; per state 90 frames to settle, then 32 consecutive frames are grabbed and each pixel's change from
frame to frame is measured (grey levels 0 ... 255): the mean, and the share of changes above 24 levels (hard
flicker: a pixel toggling between leaf and sky). One suspect is changed at a time, each right after a base
(bases repeat within ±3 %); heat maps show where it flickers.

    Godot --path . -- --track=CL1 --reimagined --seg=8 --stand --nopanel --nodebug --nodebugmap --flicker --flickersize=2560x1440

2560 x 1440, standing, mean change / % of changes above 24 (FSR 2 rows: that suspect changed, the rest as the base):

| state | seg 8 (start) | seg 1180 (bushes) |
|---|---|---|
| FSR 2 (base) | 0.82 / 0.376 | 1.07 / 0.55 |
| TAA instead | 0.25 / 0.010 | 0.33 / 0.031 |
| MSAA 4x instead (what changes: the grass blades waving; with the wind off 0.02 / 0.000) | 0.22 / 0.109 | 0.31 / 0.23 |
| without `--reimagined`, FSR 2 / MSAA 4x | 0.15 / 0.008, 0.01 / 0 | 0.19 / 0.014, 0.01 / 0 |
| plants off (scatter, forest, plant props) | 0.47 / 0.055 | 0.62 / 0.12 |
| scatter off | 0.63 / 0.183 | 0.77 / 0.25 |
| every plant as its card (no models) | 0.63 / 0.150 | 0.81 / 0.25 |
| props off / forest off | 0.77 / 0.32, 0.78 / 0.41 | 1.04 / 0.52, 0.97 / 0.47 |
| grass off / its wind off | 0.69 / 0.33, 0.75 / 0.35 | 0.84 / 0.43, 0.92 / 0.46 |
| FSR 2 sharpening off (`--fsrsharp=2`) | 0.68 / 0.297 | 0.91 / 0.46 |
| mip bias +1 / +0.5 (Viewport.texture_mipmap_bias) | 0.72 / 0.344, 0.77 / 0.358 | 0.92 / 0.48, 1.01 / 0.53 |
| dissolve pattern standing (`temporal_dither` 0) | 0.82 / 0.379 | 1.07 / 0.54 |
| all reimagined objects off | 0.29 / 0.002 | 0.34 / 0.002 |

No measurable share (within the bases' spread): the dissolve pattern's movement, ocean, rails and fences, sun
glare, SSAO, bloom, volumetric fog, sun shadows, the blur (the motion blur then; the probe's suspect is the speed
blur now, not measured again), particles, the car and its reflection probe, the
horizon's trees; road reflections only a little on the road (mean -0.01 ... -0.05). Under TAA the same suspects
are small: plants off 0.26 -> 0.22 (seg 8), grass off -> 0.21. At 5120 x 1440 (seg 8) the wide picture shows more
grass at the sides: FSR 2 1.31 / 0.73, grass off 0.75 / 0.33, plants off 1.01 / 0.51, TAA 0.47 / 0.10.

What it means: the flicker shows in the plants (85 % of the hard flicker at 2560 x 1440) and the grass, but its
cause is FSR 2's resolve at native size: with the same assets Godot's TAA is 18 ... 37 times calmer, MSAA is still.
FSR 2 does not settle on alpha-cut detail smaller than a pixel (each frame's jittered coverage passes its history
clamp) and its sharpening adds to it. Even the plants' plain cards shimmer at their cut edges, so other plant
assets alone would not remove it. Levers: the AA mode (TAA: calm stills, a softer picture; ghosting in motion not
judged), less FSR 2 sharpening, cards from a shorter distance, a softer leaf alpha or a positive mip bias for the
leaves only, fewer and wider far grass blades.

#### Flicker: what was done about it (2026-12-17, second round)

FSR 2 stays the default. Every lever of the list above was measured with the probe (CL1 `--reimagined`, standing, 2560 x
1440 unless noted; numbers: % of changes above 24 levels, the hard flicker; bases repeat within ±3 %, with the grass
waving in gusts at 5120 x 1440 only within ±15 %).

What the flicker is made of (a correction of the first round's reading):

- The plant MODELS, not their textures. The leaves of the scanned plants are geometry (each leaf its own few
  triangles with the leaf's outline, 2 ... 4 px wide at 30 m), so nothing on the texture side reaches them: a mip
  bias of +2 / +4 on the leaf maps, a lower leaf threshold, no specular, no normal map, full crown normals, no back
  light: all within the bases' spread. Half of the hard flicker at seg 8 are the scatter's bushes (`searsia_small`,
  thin twigs and narrow leaves before bright grass), also the ones 20 ... 60 m away.
- The CARDS flicker at their cut and inside (leaf against the dark gap in the picture): every plant as its card is
  0.156 (seg 8) against 0.376.
- The grass does not flicker, it waves: with the wind off the grass costs 0.03 at seg 1180 and 0.01 at 5120 x 1440
  seg 8; "grass off" removes the wind's motion from the measurement (0.77 -> 0.33 at 5120 x 1440), which the probe
  counts as change. MSAA 4x measures the same waving (0.10 at seg 8).

Adopted (all three together: the table's "before" -> "after"):

- **Cards read one mip level coarser under FSR 2** (`PostFx.CARD_BIAS` 1, `--cardbias=<x>`, global shader uniform
  `card_bias`; `ReimaginedProps.CARD_TEXEL`, used by the impostor, forest and far-woods card shaders; 0 in every other
  mode and in orthogonal passes: sun shadows, the impostor bake). Colour and alpha come from the coarser level and
  the threshold's mip level counts it in, so twigs and gaps below about two pixels merge into the crown instead
  of toggling. All plants as cards: 0.156 -> 0.104 (bias 1), 0.089 (2), 0.083 (3); the forest's ninth of the
  picture 0.55 -> 0.31 -> 0.23 -> 0.14 mean. From 2 on the crowns' outlines turn into round blobs (the cartoon
  look TAA was rejected for); 1 keeps the leafy outline.
- **FSR 2 sharpening 1.5** (`PostFx.FSR_SHARPNESS`, was 1; panel 0.5). Flicker and sharpness go together, there is
  no free value: 1.25 / 1.5 / 1.75 / 2 (none) give -4 / -8 / -11 / -22 % hard flicker for 90 / 91 / 84 / 75 % of
  the road texture's fine contrast (mean absolute Laplacian of a road crop; 1 = 100 %). 1.5 is as sharp as 1.25
  and calmer.
- **Grass**: a blade is never narrower than `ReimaginedGrass.MIN_PX` 1.5 px at its root (the far blades were 1 ...
  1.8 px wide and thinner towards the tip) and its own colour and sheen give way to the ground's over
  `BLEND` 30 ... 90 m (before: only where the blades sink, 87 ... 125 m). The standing grass' own flicker at seg
  1180: 0.034 -> 0.013. Fewer far blades (`KEEP`) added nothing measurable and was left.

| hard flicker, % > 24 (mean change) | before | after | after, wind off (before) |
|---|---|---|---|
| 2560 x 1440, seg 8 | 0.375 (0.82) | 0.300 (0.72) | 0.273 (0.347) |
| 2560 x 1440, seg 1180 | 0.51 ... 0.55 (1.04) | 0.46 ... 0.50 (0.96) | 0.397 (0.460) |
| 5120 x 1440, seg 8 | 0.75 ... 0.81 (1.34) | 0.58 ... 0.76 (1.20) | 0.273 (0.341) |
| 5120 x 1440, seg 1180 | 1.0 ... 1.4 (1.7) | 0.76 ... 1.25 (1.5) | 0.416 (0.474) |

("before" = the same run with the three knobs at their old values, `--flicker=card_bias=0&sharp=1&g.min_px=0&g.blend=87.5/125`,
which reproduces the first round's numbers.) So about -20 % at seg 8 and -10 ... -14 % at seg 1180; what is left are the
plant models. Cost: none measurable (5120 x 1440, seg 12, `--perf=base`: 7.91 -> 7.85 ms GPU).

Measured and NOT adopted:

- **Cards from a shorter distance** ("Plant detail distance", `ReimaginedProps.lod_k`; with the three changes above):
  4.25 (default) 0.300 / 0.465 (seg 8 / 1180), 2: 0.279 / 0.440, 1: 0.216 / 0.394, every plant a card: 0.08 /
  0.16 ... 0.20. Even at 1 (bushes cards from 55 m, trees from 80 m) only -28 % / -15 %: the models within 50 m
  carry most of it. Left at 4.25: the gain is not large, and a model and its card differ visibly at 50 ... 100 m
  (the card is brighter and fuller, every bush the same picture).
- **The cut's texture lookup without the camera jitter** (the lookup moved back by this frame's jitter, taken from
  the projection matrix, so the cut stands still on the screen): cards 0.153 -> 0.126, but worse than the mip bias
  alone when combined (0.106 against 0.089), and no anti-aliasing of the cut. On the models it reads beside the
  leaf's own triangle (bluish, thinned leaves).
- **The plant models' vertices without the jitter** (`POSITION` from a projection without it): the models' share
  falls by two thirds at seg 8, but the plants then have no anti-aliasing at all, their motion vectors are wrong
  by the jitter's step, half the jitter gains nothing (0.357), and on the waving grass it adds flicker (its corner
  of the picture at seg 1180: 1.4 -> 2.5 mean change).
- **An invisible depth shell around each scattered bush** (so FSR 2's depth test sees one closed body): at most a
  quarter of the bushes' share; not worth what it does to everything drawn after it.
- A lower scene exposure before FSR 2 (camera exposure × 1/4, tonemap × 4): no clear effect.

What is left and what would help: the remaining flicker is the plant models near and at mid distance, above all the
twiggy scatter bush. It is geometry smaller than FSR 2 at native size can hold still, so the levers are assets and
levels of detail, not shaders: a bush with fewer and broader leaves and no free-standing twigs; for every plant a
middle level whose leaves are a few big alpha-cut clusters instead of single leaves (the mip bias then works on
them as on the cards); or leaf islands that grow and thin out with the distance in the vertex shader (the grass'
`keep` / `WIDEN`; needs each leaf's centre in the mesh). Or the mode: TAA is 15 ... 30 times calmer, MSAA does not
flicker at all.

#### Leaf textures with mipmaps (2026-12-18, third flicker round)

All glTF textures of the plant models were imported without mipmaps (found in the second round: that is why no mip
bias on the leaf maps had any effect there). A leaf map without mip levels is read at random texels once it is
minified; under FSR 2 that toggles from frame to frame. Mipmaps are on now (`mipmaps/generate=true` in the
`.import` files under `assets/reimagined/props/*/textures/`). Turning them on alone had three side effects, each
with its cause and fix (`tools/make_reimagined_props.py mips`, `ReimaginedProps.ALPHA_MIP`):

| side effect | cause | fix |
|---|---|---|
| bright specks on bushes | the scans' roughness maps are 0 (a mirror) outside the leaves; a mip level that reaches over a leaf's edge reads it | the normal and AO / roughness maps are filled in outside the leaves from the leaves around (push-pull over the mip pyramid), only where no opaque material shows the texel |
| dark leaf edges | the colour under the transparent texels was filled only 24 texels deep (beyond: dark), and the rim of a leaf holds the photo's black background | the colour under every texel that is not fully opaque (alpha below 230) is filled the same way |
| thin crowns, at 200 m half a tree gone | the mip levels average the alpha down; the fixed cutoff (0.33) then cuts more and more away. And beyond level 5 a texel is bigger than a leaf cluster: it holds the map's mean alpha, all leaves pass or all fail | the alpha threshold per mip level that keeps the coverage (`props/leaf_alpha.json`: per model file and material, levels 0 ... 7), and no level beyond `LEAF_MIP_MAX` 5 is read (`leaf_texel`: `textureLod` with the level worked out in the shader) |

How the thresholds are measured: the mesh's triangles are drawn into the texture's uv square (the texels the mesh
really shows: 4 % of the searsia map, 50 % of the jacaranda's); per mip level (box filtered, as the import makes
them, then read bilinearly at 4 x 4 points per texel, as the shader reads between texels) the threshold is the
alpha value at which as much of those texels is left as level 0 shows. A threshold taken at the texels alone lost
thin leaves (interpolation flattens their peaks). No threshold goes below `FAR_MIN` 0.4 x the cutoff (a leaf may
grow by the blur of its level, a card never opens up as a plate).

`"far_fill"` (data/reimagined/sets.json, per model; the roadside jacaranda: 0.5): the share of the gaps between the leaves
that closes from mip level 1 to 4. Without mip levels the minified map was cut at random texels and FSR 2 added
that up to a veil of the leaves' mean opacity: two leaf cards behind each other looked closed. The filtered cut is
full or nothing per pixel: the same mean coverage, but holes, and the jacaranda's flat crown looked thinner than
before. 0.5 gives its far crown back. The bushes are left at 0: with it their far leaf cards showed as plates.

Measured: the slope bushes' pixels on the test stills have the same mean colour with and without mip levels
(102 / 99 / 17 against 102 / 99 / 17 of 255) and the same share of dark pixels (0.42 / 0.43); what changes is the
grain (the leaves read smoother). `--noleafmips` shows the state before (no mip levels read, the old threshold).

#### Octahedral impostors (2026-12-18, third flicker round)

A plant's card flickers about half as much as its model under FSR 2, but switching earlier was turned down in the
second round: model and card differed in plain sight (the card one front picture with its light baked in: brighter
and flatter than the model, the same picture for every plant and from every side). The cards of the four roadside
and slope plants (palm, jacaranda tree, the two searsia bushes: 523 props and the scatter's bushes) are now
octahedral impostors: many views of the model, not lit, and the light worked out on the card as on the model.

**Technique.** After Ryan Brucks' "Octahedral Impostors" (Epic Games, 2018); our own baker and shader. Looked at
first: wojtekpil's "Godot Octahedral Impostors" (MIT, an editor plugin for Godot 3.2; its users bake in Godot 3 and
port the shader by hand), hdrsniped's "Octahedral Impostor LOD" (Godot 4.0, a custom licence that asks for
credit), zhangjt93's "godot-imposter" (MIT, Godot 4, another kind of impostor). None fits what the cards here must
do besides (the dissolve to the model per pixel, the sun's shadow pass, MultiMesh instances, the FSR 2 mip bias,
the model's own crown normals), so nothing was taken over.

**The atlas** (`tools/bake_impostors.gd` + `tools/pack_impostors.py`; `data/reimagined/sets.json` "octa": `grid`, `frame`,
`super`). 8 x 8 views of 256 px in a 2048 px picture, from the upper half of the directions around the model (a
hemi-octahedral map: the atlas' border is the horizon, 28 views about 13° apart, its centre the view from above),
each a parallel view of the model's bounding sphere x `IMPOSTOR_K` 1.05. Three pictures per model, drawn with the
model's own material (`PLANT_SHADER`) so that everything it does is in them:

| file | holds | import |
|---|---|---|
| `<model>_octa_a.webp` | the albedo (maps x tint) and the cut-out's coverage as alpha | BC7, mipmaps (read as sRGB) |
| `<model>_octa_n.webp` | the normal the model lights with (crown normals at their far blend, normal maps; model space) and the depth (towards the camera, from the plane through the sphere's centre) | BC7, mipmaps |
| `<model>_octa_m.webp` | leaf or wood (red: the leaves' light from behind and their sheen), roughness (green); 1024 px | BC1, mipmaps |
| `<model>_octa.json` | the sphere (`centre`, `radius`), `coverage`, the alpha threshold per mip level | read by `ReimaginedProps.octa` |

- Not anti-aliased: a texel is one leaf or one gap, with that leaf's colour and normal, as a pixel of the model is.
  The first bake drew every view twice as big with MSAA 8x and shrank it: a soft alpha that the cut turned into
  closed patches with one even colour and normal each. The crowns lost their holes and their leaves' play of
  light: blobs. Only the palm is drawn bigger and shrunk (`"super": 2`): its fronds are narrower than a texel and
  single texels made dotted lines of them.
- Where a view shows nothing, colour, normal and depth are filled in from what is around (push-pull, per view):
  no mip level and no filter mixes black into a crown's edge. A view is a power of two wide and lies on the
  atlas' grid, so the mip levels never mix two views.
- Why 8 x 8 x 256: a view covers 25.6 m (tree), 18.3 m (palm), 4.2 m and 2.6 m (bushes), that is 10 ... 100 texels
  per m. At 1440 rows (the camera's 65° upright) a pixel is 1 m / 14 at 80 m: the tree's views are 1 : 1 at about
  115 m, the palm's at 80 m, the bushes' at 18 m and 11 m. Nearer than that a card is magnified and goes soft (the
  tree at 80 m: 1.4 x, still good in the stills). 12 x 12 views of the same size would be 3072 px (2.25 x the
  files and the memory); with the depth correction below 8 x 8 blends without ghosts.
- Size: 8.8 MB in the repository (lossy WebP, quality 92, alpha exact; as PNG they were 34.7 MB, most of it the
  normals' grain; the card's brightness and coverage against the model's are the same with both), 12 MB of video
  memory per model (two BC7 pictures of 2048 px and one BC1 of 1024 px with their mip levels).

**The card** (`ReimaginedProps.OCTA_SHADER`). A square through the sphere's centre, square to the direction from the
centre to the camera's place, in the model's own frame (the card's node or MultiMesh instance has the model's
transform): the direction, seen from the model, picks the three views around it and their weights, so every plant
shows the side its turn puts towards the camera, and circling one changes the views smoothly. Per view the pixel's
line of sight is cut with that view's picture plane and, with the view's depth there, once more with the plane
through the surface: the three pictures lie on each other where the crown is (no ghosts in the blend; `parallax`,
`--octaparallax=<0..1>`). A camera below the centre's height reads the horizon's views and the card stands upright
(its foot does not dip into the ground).

**Lighting parity.** The card hands the engine's own light code what the model hands it: the albedo, the baked
normal (so the crown's lit and shaded side, any sun), roughness, and by the leaf / wood picture the leaves' light
from behind and sheen (the values are read from the model's materials). `LIGHT_VERTEX` is the surface's own place
(from the depth), so the card takes shadows as the model does: both are shaded by the same shadow card, the half of
the crown behind it dark on both. In the sun's shadow pass the card stands upright, turned to the light, and shows
the plant as the light sees it: the shadow on the ground is the plant's own outline from the sun (it was the front
picture's). The crown normals' far blend is in the atlas; the model reaches it at the latest where the dissolve
starts (`crown_dist`), so the two have the same look where they hand over. Checked by `verify/impostor_parity.gd`
(model and card alone, same camera, the sun from four sides; needs a window): the card's mean brightness is within
-5 ... +8 % of the model's for all four plants, its coverage within -5 ... +2 % (the palm: -12 %). In the game
(seg 1170, a bush of 30 pixels at 114 m): mean colour 60 / 68 / 32 as card, 56 / 67 / 32 as model.

**The cut.** Alpha test, with the threshold per mip level that leaves the crown's true coverage (the mean alpha of
the atlas; measured by the packer on each level as the shader reads it, bilinear between the texels):
`alpha_mip` in `<model>_octa.json`. Under FSR 2 every map is read `card_bias` (1) mip level coarser, as the other
cards. Tried and dropped: a soft cut by the moving dissolve pattern (to get the palm's feathery fronds as partial
coverage): FSR 2 does not add it up, it eats holes into trunks and adds 6 ... 44 % hard flicker.

**What still differs** (stills `switch_<tree|bush|palm>_<model|impostor>.png`, at "Plant detail distance" 1):

- Tree at 88 ... 105 m, bush at 54 m: same outline, same lit and shaded sides, same colour; the card is a little
  smoother inside (it reads one mip level coarser) and lacks single twigs and the smallest holes.
- Palm: its model's fronds are a feathery veil of leaflets thinner than a pixel; a card can only cut them out as
  solid shapes of the same coverage. At 240 m the crown is darker and knobbier than the model's. So the palm
  never becomes a card nearer than `"near_min"` 240 m, whatever the plant detail distance.
- Far away (a bush of 30 pixels) the card is the same shape with the same light and shadow halves but smooth:
  no speckle. That is the part that does not flicker.
- A card magnified (the tree nearer than about 80 m) goes soft and flat: below "Plant detail distance" 1.

**Flicker and the plant detail distance** (CL1 `--reimagined`, FSR 2, standing, 2560 x 1440, the grass' wind off; %
of pixel changes above 24 levels, seg 8 / seg 1180; "before" = the state before this round, 0.273 / 0.398):

| "Plant detail distance" (`--lod`) | model within: tree / palm / bush / slope bush | hard flicker | against before | model ↔ card |
|---|---|---|---|---|
| 4.25 (default) | 340 / 510 / 212 / 234 m | 0.183 / 0.274 | -33 % / -31 % (the mipmaps) | not seen (as before: far away) |
| 3 | 240 / 360 / 150 / 165 m | 0.176 / 0.257 | -36 % / -35 % | not seen |
| 2 | 160 / 240 / 100 / 110 m | 0.166 / 0.228 | -39 % / -43 % | not seen in the stills |
| 1.5 | 120 / 240 / 75 / 83 m | 0.157 / 0.234 | -43 % / -41 % | as 1 |
| 1 | 80 / 240 / 50 / 55 m | 0.134 / 0.200 | -51 % / -50 % | tree and bush: only side by side (smoother, no single twigs); palm: knobbier crown at 240 m |
| 0.75 | 60 / 240 / 38 / 41 m | 0.120 / 0.176 | -56 % / -56 % | the tree's card is magnified 1.9 x: soft |
| 0.5 | 40 / 240 / 25 / 28 m | 0.099 / 0.149 | -64 % / -63 % | trees flat and soft; bushes still close |
| 0.3 | 24 / 240 / 15 / 17 m | 0.107 / 0.213 | worse again | magnified cards flicker at their cut |

With the old front-picture cards (`--noocta`) the numbers are the same within the bases' spread (1: 0.129 /
0.203; 0.5: 0.085): the gain of this round is not less flicker per card but a card that can stand nearer. Without
the FSR 2 mip bias the new cards are clearly worse (`--cardbias=0` at 1: 0.174 / 0.234): it stays 1.

The four agreed measurements, before -> after at the default 4.25 -> at 1 (wind off; with the wind in brackets):

| hard flicker, % > 24 | before | after, 4.25 | after, 1 |
|---|---|---|---|
| 2560 x 1440, seg 8 | 0.273 (0.31) | 0.183 (0.21) | 0.134 (0.16) |
| 2560 x 1440, seg 1180 | 0.398 (0.48 ... 0.50) | 0.274 (0.35 ... 0.36) | 0.200 (0.27 ... 0.28) |
| 5120 x 1440, seg 8 | 0.273 (0.61 ... 0.68) | 0.169 (0.51 ... 0.59) | 0.132 (0.46) |
| 5120 x 1440, seg 1180 | 0.434 (0.87 ... 1.22) | 0.331 (0.75 ... 1.05) | 0.258 (0.66 ... 0.98) |

The default stays 4.25 until the change at 1 has been judged in the game (panel "Plant detail distance", `--lod=1`).

**Cost** (5120 x 1440, seg 12, 150 km/h, `--perf=base`, GPU ms of the main viewport, two runs each): before 7.58 /
7.62; after 7.00 / 7.02 (the mip levels: the minified maps are read from small levels); with `--noocta` 6.87 (the
atlas cards cost about 0.15 ms: three maps and three views per pixel, plus the depth step); at "Plant detail
distance" 1: 6.31 (3.5 instead of 5.6 million triangles).

**Knobs:** `data/reimagined/sets.json` "models": `octa` (`grid`, `frame`, `super`), `near_min`, `far_fill`;
`tools/bake_impostors.gd` (`--only=<model>,...`, `--octa`, `--front`; run it after changing a model, its textures,
its tint or `--crown`), `tools/make_reimagined_props.py mips` (`FAR_MIN`); `ReimaginedProps`: `LEAF_MIP_MAX`, `--noleafmips`,
`--noocta`, `--octaparallax=<0..1>`; `PostFx.CARD_BIAS`. Not done: the forest's and the far woods' cards (their
models and cards share one matte shading already and are never near), the rocks (not plants), wind.

## Reimagined (experimental)

Reloaded only, a prototype (2026-12-15), default off: `--reimagined` (the old name `--modern` is still accepted as a
deprecated alias, as is `--modernmix` for `--reimaginedmix`) or the game panel's "Reimagined track (experimental, CL1)"
(tab Reimagined; it reloads the track). Until 2026-12-21 this was called the "modern look" (`modern_*.gd`, `modern/`,
`assets/modern/`). How a track is reimagined (goals, rules, workflow, lessons): [REIMAGINED.md](REIMAGINED.md); open
work and decided departures from classic: [REIMAGINED_TODO.md](../REIMAGINED_TODO.md). The question behind it: how far do free photographed materials
and shaders get a track of 1996 towards a current look, without anybody painting textures? Only CL1 has a table so far.
With the switch off nothing of it touches the scene (`ReimaginedMaterial.apply_to` / `apply_sky` return at once).
Code: `reimagined_material.gd`; tables: `data/reimagined/sets.json`, `data/reimagined/<T>.json`; files: `assets/reimagined/` (CC0, listed in
[ASSETS.md](../ASSETS.md) "Third-party CC0 assets").

Not to be mixed up with the panel's "Look: Classic / Modern" (`--look`, the film curve and base grade of
post_fx.gd, LIGHTING.md 1.11.7): that one is the picture's tone and applies with and without this switch.

With the post effects (merged 2026-12-16; LIGHTING.md 1.11): Reimagined is drawn through the same post chain
as the game's textures (MSAA 4x, SSAO, the Look's film curve, grade, sun glare). What was fitted:

- **Road gloss.** The broad sheen of the sky, a low sun and the lamps (LIGHTING.md 1.11.8) also lies on the Reimagined asphalt: the
  Reimagined material of a road strip (`TrackSurfaces.road_strips`, the track material's meta "road") writes the same tag into the
  normal-roughness buffer and takes the same glow in `light()` (`road_glow`, in `SPEC_CODE`), on the set's own roughness and normal map. Those are its
  grain: the game road's stones are left out. The old highlight (`SUN_SPEC` × "Road gloss" × the track's base) remains only where
  "road_sheen" is below 1. The shoulders and the terrain are not road strips: their highlight is always × 1 and they get no reflections.
- **Alpha to coverage** on every cut-out of the look, as on the game's sprites (`PostFx.A2C_RENDER_MODE`,
  `ALPHA_EDGE` 0): the leaf and frond materials of the plant models, the impostor cards, banners and notice boards
  (`ReimaginedProps._a2c`, `IMPOSTOR_SHADER`), the chain-link mesh (`LINK_SHADER`, its `discard` became an alpha scissor
  with the same threshold). Under MSAA the cut's edge is smoothed; with MSAA off the cut is the same as before
  (the thresholds did not change). The grass blades, rails, signs, lamps and rocks are geometry: MSAA alone.
- **Unchanged on purpose:** the impostor cards' threshold falling with the mip level, and the fence's far dither
  (tried: coverage from the mip alpha under MSAA, an even veil without the dots, but of another strength than the
  dither and without depth; not calibrated, left out). The plants' near / far switch and the grass thinning were
  rebuilt in the stabilisation round (below).
- **Diffuse light:** `TRACK_LIGHT` takes roughness 1 in its Burley term since the road gloss (ROUGHNESS is the tag
  on a road strip), so the Reimagined surfaces' diffuse light is now exactly the game textures'; the set's roughness
  reaches the highlight through the varying `m_rough`.
- **Ambient occlusion:** the sets' AO maps (`AO`, `AO_LIGHT_AFFECT` 0.35) and the SSAO combine (Godot takes the
  darker of the two).
- Measured with all of it (1600 x 900, RX 9070 XT, 840 frames from segment 240 / 985 at 150 km/h, `--print-fps`,
  default post settings): 257 / 382 FPS without `--reimagined`, 220 / 312 with it (with `--nomsaa`: 207 / 314).
- Open: the HDRI's own sun only shares the scene sun's heading (the hero sky draws a sun at the scene sun's
  direction, where the sun glare stands too); the HDRI is graded by the Look like the horizon picture (its roll-off
  below 1 was tuned for the linear tonemapper). The car's clear coat mirrors the HDRI since 2026-12-18 (before: its
  "Coat limit" still read the horizon picture; see "Car materials", "What the paint reflects in the
  Reimagined").

What it does:

- **Materials.** `data/reimagined/<T>.json` "materials" maps a glb material (= one game texture) to a material class of
  `data/reimagined/sets.json` (asphalt, gravel, grass, sand, rock, concrete: each a Poly Haven or ambientCG set of albedo, normal and
  AO / roughness maps, 1K; which ones: "Ground sets for the Pacific coast" below). After `TrackMaterial.apply_to` the mapped surfaces get `ReimaginedMaterial.SHADER` instead.
  It projects the set in world space (from above, or from three sides for walls and slopes), so there are no seams
  between the game's strips and no stretching on cliffs; the game's own UV is only used for the lines, the tint and
  the mask. A side of the three-sided projection that would count less than 3 % is not read at all (`TRI_MIN`; level ground reads one projection instead of three: 5 texture reads
  per set instead of 15, with the screen derivatives handed to `textureGrad`). Against visible tiling every set is sampled at two scales (the coarse one, turned, takes over with
  distance) and a noise varies the brightness over some 10 m.
- **Original ↔ photo** (panel slider, `--reimaginedmix=<0..1>`, default 0.2 since 2026-12-18 (Sebastian, in game); reworked 2026-12-16). The first version
  (= 1) showed the set's own picture, tinted to the game texture's colour: clean, but the road lost what the game's
  artists had painted into it (patches, cracks, tar seams, worn edges, the shoulders' broken ground) and looked
  uniform. So the roles are the other way round now, the classic detail-texture approach. At 0 the visible surface is
  the game's own texel, bilinear with a mild unsharp mask where it is magnified (`SHARPEN`), and the set only adds
  what a 128 px texture cannot hold: its fine brightness detail around 1 (`DETAIL_K`; luminance only, so no colour of
  the photo and no pattern of its own), the normal map, roughness / AO and the specular response. The game texture's
  brightness also bends the normal a little (`ORIG_BUMP`: dark cracks lie lower). In between the two colours are mixed.
- **Ground sets for the Pacific coast** (2026-12-18; `data/reimagined/sets.json` "classes"). The first sets were picked for
  the tinted photo side; at "Original ↔ photo" 0.2 the picture was mostly the upscaled game texture, and that is
  what read as painted: the shoulder's brush-stroked dark gravel, streaky asphalt, slopes of one colour. Now:
  asphalt = ambientCG Asphalt031 (grey, visible aggregate, as a chip-sealed coast road; CL1's road colour 0.43
  instead of 0.33), shoulder = Poly Haven dry_ground_rocks (dry dirt with small stones; sandy_gravel, a light decomposed granite, until the shoulder round below), grass = ambientCG Ground037
  (grass with bare patches), rock = Poly Haven marble_cliff_03 (a bedded, jointed cliff), sand = ambientCG
  Ground093C (light beach sand). Three new fields per class:
  - `photo`: the class' own share of the photo side. With the slider at `PHOTO_FULL` (0.2, the default) or more
    a surface shows at least this much of the set's picture; the slider still goes higher, and below 0.2 the
    share falls to 0 with it (0 = the game's texture everywhere, as before). Asphalt 0.55, shoulder 0.8 (the
    photo dominates: the game's shoulder texture is the painterly one), grass 0.35, rock 0.5, sand 0.6, concrete
    none. A track's material entry can name its own `photo`. On a texture of two grounds each layer has its own.
  - `tint`: x how far the set's colour is pulled to the game texture's colour (shoulder 0.35, rock and sand 0.6:
    more of the photo's own colour; the others 1).
  - `macro` (`dry`, `lush`): x the colour in patches of some 80 m, broken up at 25 m (`MACRO_M` 420 m per repeat
    of the noise; `ReimaginedMaterial.MACRO_CODE`): the grass golden-dry here and green there, so a hillside is not
    one colour. The grass blades take the same factor (`ReimaginedGrass._set_ground`), so blades and ground agree.
  The road's lines, the lane's dark band and the layout (road, shoulder, grass, rock, sand where the game has
  them) are unchanged; the game's texture still sets where the shoulder ends and the grass begins (the mask).
  Open: the cliff's beds run
  level everywhere (three-sided projection), not with the rock's dip.
- **Hillsides of one ground** (2026-12-18, owner's feedback at CL1 segment 1138). The upper slopes turned into a
  pale beige surface with a hard line against the gold-green grass below. Cause: not the distant landscape but the
  track's own strips. The game paints its hillsides with several textures (green grass, olive, and the golden-dry
  crackle of the hilltops, `7/C000`, 12 ... 74 m above the sea), and the table had mapped the crackle to `sand`:
  60 % beach-sand photo, × `pch`'s pale sand tint. And each strip had its own texture's colour, so wherever two
  strips met the colour jumped. Now:
  - `7/C000` is `grass` (it lies nowhere near the sea). Sand is for beaches only; `verify/reimagined_surfaces.gd` checks
    that every `sand` material of the table reaches down to within 3 m of the sea level.
  - `unify` (sets.json, per class; grass 1): every material of the class has its game texture's mean colour taken
    to the class' mean on the track (by area; `ReimaginedMaterial._unify`, uniforms `unify` / `unify_m`, layer A only):
    a texel becomes the class colour at its own relative brightness, plus `UNIFY_HUE` 0.5 of how far its hue differs
    from its texture's mean (`unify_apply`). So the texture's pattern stays but the colour is one; the hillside's
    variation is the world-space macro patches (golden-dry / green), which run across the strips. The grass blades
    on those strips get the same map (`ReimaginedGrass`). A table entry with a fixed `color` is left out. 0 = each
    texture its own colour, as before. Tried first: a factor per channel (the promenade's bright green texture went
    × 2.4 / 1.2 / 3.8 to gold, its yellow flowers turned orange) and a brightness factor plus a hue offset (dark
    texels got the whole shift: orange-red blades). The promenade's lawns (`6/A000`, `9/A000`, bright green in the
    game) are golden now as well.
  - The distant landscape's grass is the same class mean (`ReimaginedMaterial.class_mean`) and the same macro patches
    and factors (it had its own dry patches, pulled to a pale straw), so the land beyond the track's edge goes on in
    the track's colours.
- **Rock without repeats** (2026-12-18, owner's feedback: "looks like a 2000s video game maker" on the big cliff
  faces, segments 1348, 1372, 1450). The cliff set (`marble_cliff_03`, 8 m per repeat, a coarse turned copy taking
  over with distance) showed the same joints and slabs every 8 m along a 100 m face. Two sets.json fields of the
  rock class, layer A only:
  - `stochastic` (`#define STOCH_A`, `proj()`): a slow noise over the set's uv (`STOCH_F` 0.15 per repeat) runs through
    `STOCH_N` 5 offsets of the picture; each area reads its own offset, and where two areas meet both are read and
    blended over a narrow band (`STOCH_W` 0.08) whose edge follows the darker picture (`STOCH_H` 0.5: the seam runs
    along joints and cracks, the picture stays sharp). Offsets only, no turning: the bedding stays level. Tried
    first: the wide blend of Quilez's variant (0.2 ... 0.8, 8 offsets, `STOCH_F` 0.3), which averaged most pixels of
    two pictures: blurred, a patchwork of small blocks.
  - `streaks` (0.8): weathering bands down a face: noise stretched along the fall line (19 / 13 m across, 55 ... 70 m
    down, plus a slow patch of some 150 m), read along the face as x + z and x - z, so a face of any heading varies;
    the darker bands slightly warmer (× 0.78 / 0.74 / 0.70 at full), the lighter × 1.12 / 1.1 / 1.08. Differences of
    two noise reads, so they are centred whatever the noise's mean (one read minus 0.5 made almost the whole face
    lighter).
  - The second rock set (Poly Haven / ambientCG) was not needed: the repeat is gone with the one set.
  - Cost: 11 texture reads per projection instead of 5 on rock only. `--perf=base` at 5120 x 1440 (another Godot
    running beside): segment 12 7.41 ms both; standing at segment 1450 (the cliff fills 40 % of the picture) GPU
    4.73 / 4.76 -> 4.87 / 4.90 ms (+0.14 ms).
- **Road shoulder** (2026-12-18, the hi-fi round; table entry `"shoulder"`, `#define SHOULDER`). The review found the
  shoulder a wide, flat, bright beige band (sandy_gravel, as bright as the sky) that competed with the road and gave no
  speed sensation (the classic's dark cobble shoulder did). Now:
  - Set: `dry_ground_rocks` (dirt with small stones, more structure), pulled further to the game's dark gravel
    (`tint` 0.55, was 0.35) and darkened / cooled by `pch`'s `tints.gravel` (0.62, 0.66, 0.78): a mid brown-grey
    dirt darker than the verge, lighter than the asphalt.
  - The game's shoulder textures run across the strip in v (CL1: 1 at the asphalt, 0.45 where the grass starts;
    `"v"`), so the shader knows how far a pixel is from the asphalt (`sv`, 0 ... 1):
    - grass growing in from the verge, ragged by two noise scales, and single tufts further in (`"grass"`; the grass
      set in `"grass_color"` sRGB, not the game's texel, which is the gravel's there). The band reads narrower.
    - tyre tracks: two darker, smoother bands along it at 0.13 and 0.48 of the width, in stretches (`"tracks"`).
    - dirt and rubber right at the asphalt edge (`"edge"`) and loose grey stones within the first 30 % (`"stones"`).
    Each factor 0 ... 1 (default 1). The 3D grass blades do not follow the grass growing in (they keep the game
    texture's mask).
  - CL1: `1/B000` and `14/B000` (the shoulder beside the guard rail at the beach, mapped as rock until now: the
    smeared rock strip under the rail).
  - Beach sand: `8/B000` and `17/B000` show the sand set's picture (`photo` 1) in a fixed light sand colour instead
    of the game's orange crackle. The wet sand between the beach and the water is the sea strip's own picture
    (`8/C000`, `ReimaginedOcean`): its knob `sand` (pch 0.58, 0.52, 0.42) draws it as wet sand, the picture's light and
    dark kept (the shore rocks), darker towards the water; it read as rust before.
- **Not pale** (2026-12-16). The second version (mix 0.15, `SKY_REFLECT` 0.3, `SUN_SPEC` 1) looked washed out next to
  the game: 15 % of the photo side's even grey lay over the dark asphalt, and under the bright HDRI the sky mirrored
  by the ground and the sun's highlight added a grey veil on top. Now the mix defaults to 0 (the game's colours
  exactly, the set only modulates their brightness around 1), `SKY_REFLECT` is 0.08 (a hint of sheen at flat angles,
  no veil) and `SUN_SPEC` 0.5. Measured on the two test screenshots (CL1 segments 4 and 1372, a road patch beside the
  car, sRGB mean of 255): game 73 / 72, second version 87 / 82, now 79 / 76; the grass verge's saturation 0.43 in
  the game, 0.33 then, 0.40 now. The rest of the difference is the sheen and the brighter haze of the HDRI's horizon.
- **Upscaled game textures** (optional, 2026-12-16). With the game's texel as the visible surface its size shows
  again: 2 ... 9 cm per texel on the road, 15 cm on the terrain. `build_assets.py --only upscale` (ASSETS.md "Upscaled
  track textures") makes x4 copies of the textures a track's table maps with realesrgan-ncnn-vulkan, into
  `gamedata/tracks/<T>/upscale/`; Reimagined shows them instead where they exist (standard textures only, not the
  variants T / R; panel "Upscaled textures (if built)", `--noupscale`). The game's own PNGs are not replaced, so
  the look without `--reimagined`, the variants and `TrackSurfaces` never see them. The shader knows per material
  whether it got an upscaled texture: no unsharp mask then (`SHARPEN_UP` 0: the edges are sharp already, more would
  ring), less of the set's detail (`DETAIL_K_UP` 1.2 instead of 2: the texture has fine structure of its own), and the
  tint reads two mip levels deeper (the same blur in metres). Model: `realesrgan-x4plus`. Compared with
  `realesrgan-x4plus-anime` on the same textures (`shots/upscale_compare.png` of the review): the anime model
  turns the dithered 8-bit textures into flat, outlined shards (a cel look); x4plus keeps grain and soft
  transitions and reads the dithering as texture. It is still a guess of a network: rock and the cracked
  shoulder come out plausible, the asphalt's streaks get a slightly painted, brushed look up close, which the set's
  grain on top partly hides.
- **Photo side (slider towards 1).** The set's colour is pulled to the game texture's own colour at that spot (a
  blurred mip of it, `tint`), the asphalt to a fixed colour ("color") with a generated dark lane band ("wear"). A
  texture that holds two things (rock with grass at its foot, the shoulder's gravel running into grass) names a second
  class "b"; it is blended in where the game's texel is saturated (`"sat"`) or green (`"green"`), the edge broken up
  by the noise and the set's own detail. The mask also picks whose detail, normal and roughness apply at 0.
- **Road lines.** The game's road textures hold the lines at 128 x 256 px per 12 m of lane. The table lists them per
  texture instead ("lines": across-strip range, optional dash range along the 12 m tile, colour; read off the
  texture), and the shader paints them: box-filtered over the pixel (sharp near, fading instead of flickering far
  away), a little worn by the asphalt's grain, smoother than the asphalt. They stay on at every slider value and lie
  exactly over the game's own lines (same ranges, the dashes' faded ends included): the painted originals are the one
  part of the road texture that only loses from being magnified (9 cm per texel along the road, smeared by the mips
  further away), and where the generated paint is worn the game's line shows through, not bare asphalt. Towards 0
  the game's red reflectors in the centre line are visible again (they are part of its texture).
- **Sky.** `data/reimagined/<T>.json` "sky" names an HDRI of `data/reimagined/sets.json` "skies"; it replaces the horizon picture
  (`SKY_SHADER`), turned so that its sun stands at the scene sun's heading (it follows the panel's sun sliders; the
  elevation is the picture's own: 48° against CL1's 50°). The scene keeps its linear tonemapper, fixed ambient and
  sun energy, so the HDRI is rolled off below 1 (`SKY_KNEE`) and stays out of the bloom like the horizon picture.
  The haze takes the HDRI's colour at its horizon; the fog zones' horizon fog works on it (same uniforms).
  Which HDRI, its exposure and grading, and the light that goes with it: "Look variants" below.
- **Light.** The shader shares its `light()` with the game textures' shader (`TrackMaterial.TRACK_LIGHT`: the
  headlight term, Burley diffuse for the sun and the pool lights) and fills its slot with a GGX highlight for the sun
  and the pool lights (on road strips × the panel's "Road gloss", see above). The normal is the vertex normal turned to the
  viewer, as there (right in the car's scenery probe too), bent by the normal maps without tangents. `SPECULAR` is
  a little above 0 here (`SKY_REFLECT`), so the ground mirrors a hint of the sky at flat angles.

- **Roadside props** (2026-12-16, `reimagined_props.gd`, table "props" of `data/reimagined/<T>.json`: sprite material ->
  replacement). CL1 has 827 props, all flat sprites; by count: bush 230, palm 195, umbrella tree 159, parasol 54,
  pole 53, street lamp 42, road signs 55 (seven pictures), a few boards, the boat, 29 buildings. Replaced: the three
  plants (584 props), the lamps, poles and parasols (149) and the signs; the boards, the boat and the buildings
  stay (unique pictures).
  - Plants are 3D models (`data/reimagined/sets.json` "models"), scaled to the sprite's height with the foot on the sprite's
    foot, each turned by a fixed angle per prop. Tree = Poly Haven jacaranda_tree, bush = searsia_burchellii (its
    medium plant), both cut down by `tools/make_reimagined_props.py reduce` (the originals have 3.86 million and
    210 000 triangles: a fraction of the leaf clusters and twigs is kept and scaled up, trunk and thick branches
    merged on a grid; now 173 000 and 72 000) and a little recoloured (`tint`). The game's tree has a flat, closed
    umbrella crown; no free library had such a tree (umbrella pine, acacia) with a clear licence, so the
    jacaranda's tall open crown is reshaped by the tool (preset `crown`: everything above 7 m pressed to half its
    height and pulled in, more and bigger leaf clusters kept). The palm's bark is darkened (`tint` trunk). The palm is generated by the same
    tool (`palm`: bent trunk with Poly Haven's palm bark, fronds of real leaflets, 7 500 triangles): none of the
    searched libraries had a realistic palm with a clear licence.
  - Leaf cut-outs (2026-12-16, the cause of the "pixelated", almost black plants of the first rounds): Poly Haven's
    glTF download names only the leaves' colour map, a JPG with the leaves on black; the cut-out is a separate
    alpha map the glTF leaves out. Without it every leaf card was drawn as an opaque rectangle, black around the
    leaf: black bushes, crumbly speckled crowns. `reduce` now merges the alpha map into the colour map (RGBA PNG,
    leaf colour spread under the transparent texels so the mip levels do not mix black in) and the leaves are
    alpha-tested (cutoff 0.33), with alpha to coverage on the cut under MSAA. Alpha test, not alpha hash: without
    temporal anti-aliasing a hash shows as standing noise; not blending: the leaves must write depth and cast shadows.
  - Crown normals (2026-12-17, `PLANT_SHADER`; roadside trees, palms, bushes and the scatter's slope bushes): a scan
    has a normal per leaf, so a crown was lit leaf by leaf: a bright / dark speckle (with the sky's sheen on single
    leaves) that turns to noise at a few pixels per leaf. The leaves' light normal is now blended towards the
    crown's (from the crown's centre, `CROWN_CENTRE` up the leaves' box, to the leaf): by `crown_near` (0.5) up to
    10 m, by `crown_far` (0.85) from 50 m (`CROWN_DIST`; at the latest where the dissolve to the card starts, so
    with a short "Plant detail distance" the model has its far look before it hands over), and by `crown_far` in
    the impostor bake, so the card is the model's far look. The leaves' specular fades with the blend (a whole crown mirroring the sun or sky
    looked chalky), the back light stays. Bark, rocks and the forest's models (`"crown": 0` in sets.json; the forest
    has its own one-normal shading and its cards are unchanged) are not touched. The cards of palm, jacaranda and
    the two searsia bushes were re-baked (mean brightness within 1 / 255 of the old pictures).
  - Far leaves (2026-12-17; measured thresholds since 2026-12-18): the leaf maps have mipmaps, and the smaller
    levels average a leaf's alpha down: with one fixed threshold the far leaves thin out and a crown falls apart.
    The models' threshold follows the leaf map's mip level, per level the value that keeps the cut-out's coverage
    (`ALPHA_MIP`, `props/leaf_alpha.json`; "Leaf textures with mipmaps" above). Before the maps had mip levels the
    threshold simply fell to 0.4 x the cutoff over levels 1 ... 4 (`--noleafmips` shows that state).
    What is left of the frayed look under MSAA is the cut itself: only a temporal mode resolves that
    ("Anti-aliasing modes" above).
  - Far plants must not be geometry (built without anti-aliasing; MSAA 4x does not change it): thousands of leaf
    triangles smaller than a pixel flicker and dissolve, and cost far more than they show. Within "near" (tree 80 m,
    palm 120 m, bush 50 m; × the panel's "Plant detail distance") the model is drawn; beyond it
    a card with pictures of the model itself, which the texture filter smooths. Since 2026-12-18 the roadside and
    slope plants' cards are octahedral impostors (`OCTA_SHADER`: 64 views per plant with colour, normal and depth,
    lit like the model; "Octahedral impostors" above). The rocks, the forest and the far woods keep the first
    kind (`IMPOSTOR_SHADER`; one front picture, 512 px, baked with its light by `tools/bake_impostors.gd`): that
    card turns about the prop's own upright axis towards the camera's place (in the shadow pass against the sun,
    so its shadow is right too) and is cut out by alpha test whose threshold drops with the mip level (0.5 near
    ... `ALPHA_FAR` 0.2). Under FSR 2 every card reads its
    picture `PostFx.CARD_BIAS` (1) mip level coarser ("Flicker: what was done about it"). The game's sprite is no longer
    shown for plants. The tree and the bush have a coarser model for the middle distance (from 30 / 20 m to
    "near": a quarter of the leaf clusters at twice the size, `tools/make_reimagined_props.py` presets `*_lod1`).
    How the levels hand over: "Stable levels of detail" below.
  - Street lamps, poles and parasols are built in `reimagined_props.gd` from the sprite's own measures (`build_lamp`,
    `build_pole`, `build_parasol`; the table gives uv positions in the picture): the parts stand exactly where the
    picture has them. The lamp (rebuilt 2026-12-16, the first one was a few straight tubes and a box): a base
    plate with bolts and a conical shoe, one conical mast of 20 sides swept in a smooth quarter circle into the
    arm (`_sweep`: one skin, smooth normals, the cross-section carried along the bend), collars, a cobra head (a
    flattened shell) and a glass bowl under it. The lamp's head and lens sit at the lens uv of `data/lights/street_<T>.json`, which is where
    `track_lights.gd` has its light, so nothing of the lighting moves; the lens glows (emission) when the street
    lamps burn (a dark scene, e.g. variant T). The lamp's banners are cloth: one panel on each side of the pole,
    hung between two bracket arms and bellied a little, carrying the game's banner artwork (upscaled, see below).
    The pole's notice board stays the game's picture as a flat cut-out; the pole carries its own picture column
    as bark.
  - Signs are real signs (`build_sign`): a 6 mm plate with the outline of the picture's board (a diamond or a
    rectangle, the table says which; corners rounded), a bare galvanised back with two bracket rails, a round post
    behind it with a clamp at each rail and a cap. The game's own sign graphic is on the front. A sign faces the
    traffic it is for: the plate is turned against the road's direction at its node. The sprite was a two-sided
    picture, so drivers on its far side saw it mirrored, and the game's placement counts on that (the chevrons and
    curve arrows of a left-hand bend are the right-hand pictures seen from behind): a sign turned round gets the
    mirrored graphic. The sprite that shows a sign's back (11/0000) becomes a sign facing the other way.
  - Artwork that stays the game's (sign faces, banners) is upscaled: `build_assets.py --only upscale` also cuts
    the board / banner box out of these cut-out sprites, fills the transparent texels with the neighbouring
    colours (the 3D outline cuts the picture, so no alpha has to survive the upscaler), and upscales x4 with the
    model `realesrgan-x4plus-anime`, which is the right one here: flat colours and clean lines ("art" in the
    step's `map.json`). Without that step the sprite's own texture is used (as pixelated as before).
  - Only the drawing changes: the new parts are children of the prop's own node, so a knocked-over prop lies down
    with its model (main.gd turns the node), collisions come from the road data as before, and the mirror and the
    car's scenery probe see the models like any mesh. Built objects cast real sun and headlight shadows (no
    lamp-facing sprite copy for them, `car_lights.gd`); signs keep the sprite's sun-facing shadow copy. A plant's
    sun shadow is cast by its card at every distance (2 triangles facing the sun; panel "Plant shadows from the
    models", `--plantshadows=full`: by the model within "near"), its headlight shadow by the model (a shadow-only
    copy the sun ignores).
  - Far level of detail: built objects and signs are drawn within their "range" (default 300 m), the game's
    sprite and its shadow copy beyond it, fading into each other over 15 m (Godot's visibility range fade); plants
    as above. Godot's own mesh LODs from the import never came into play on the plants (the same triangle count
    with every `lod_bias`: the simplifier finds no cheaper version of a cloud of leaf cards within its error).
    No MultiMesh: every prop must be able to fall on its own, and Godot's renderer already
    draws repeated meshes with the same material as instances.
  - Not in the gravel (2026-12-18; table `"plant_ground"`: `off` classes, `clear` m, `max` m; `ReimaginedProps._off_hard`). The
    game stands some trees and bushes in the road's shoulder; a flat picture got away with that, a 3D trunk in the
    gravel reads as a mistake (CL1: the umbrella tree on the right at the start). A plant model whose foot lies on
    ground the look draws as one of the `off` classes (CL1: asphalt, gravel), or within `clear` (0.8 m) of it, is
    drawn moved straight away from the road to the first level place clear of them, at most `max` (10 m; none
    found: it stays), standing on the terrain there. "Draws as": on a texture of two grounds (the shoulder's
    gravel running into grass) the rule reads the same mask from the game's texture as the surface shader, so a
    plant on the texture's grass part stays. CL1: 13 of 523 plants move, by 0.3 ... 7.3 m (`verify/reimagined_surfaces.gd`
    lists them). Only the drawing moves: the game's prop point (`TrackRoad.prop_pos`) is where it was, so a car
    off the lanes still knocks such a plant over by driving through its old place in the gravel, and the plant
    falls about that point. Signs, lamps, poles and parasols are not moved.
  - Density (`"thin"` per sprite in the table): the share of a sprite's plants that is left out, always the same
    ones, and only plants beyond the road's invisible walls (what a car can hit stays where the game put it). CL1:
    the umbrella tree 0.35 (the start's hillside stood too full of them next to the woods); 0 = as the game placed
    them.
  - Measured (1600 x 900, RX 9070 XT, 840 frames driving from segment 240 / 985, `--print-fps`): 295 / 408 FPS
    without `--reimagined`, 228 / 312 with it (materials, sky, sea, props, rails, grass and the slopes' bushes
    together; before the grass went up the slopes and the bushes came: 319 / 389). Loading CL1: 1.0 s without,
    3.6 s with: the props 0.64 s, the rails 0.47 s, the smooth terrain 0.7 s (from its cache), materials and sea
    0.18 s each, grass and scatter the rest; 2.9 s with `--nosmooth`.

- **Guard rails and fences** (2026-12-16, `reimagined_rails.gd`, table "rails": material -> kind). The game draws
  CL1's guard rail (18/A000, two runs on the sea side) and chain-link fence (6/B000, behind the promenade) as upright
  polygons with a picture. Those polygons are not drawn any more (render layers 0; the nodes stay) and a real
  object stands on the same line.
  - The line is the polygons' lower edge, smoothed by a Catmull-Rom curve through their corner points (2 m steps):
    it passes every original corner, so it cannot drift off the game's line or into the road, it only loses the
    kinks of the 6 m polygons; heights are the polygons' own.
  - Guard rail: the W-beam's real profile (312 x 83 mm) swept along the line with smooth normals, its centre 0.6 m
    up, on square timber posts (15 x 20 cm) with a timber block behind the beam and a bolt through, one every 4 m
    (as on US coast roads), and at both ends of a run the rail turned down into the ground over 3 m. The beam is
    weathered galvanised steel, dark and matte (`mat_steel_matte`: the first version was a bright mirror of the
    sky); the timber is Poly Haven's weathered_brown_planks with the grain upright.
  - Fence: round steel posts with caps every 3 m, a top rail, chain-link mesh between: a photographed mesh
    (ambientCG Fence003; its wire widened from 3 to about 7 texels by the tool, and laid 8 meshes per 1.1 m, bigger
    than a real fence's, as the game's own picture is, so it reads from the road), metallic, with its normal map
    for the wire's roundness (`LINK_SHADER`). Near it is cut out by alpha test. A wire thinner than a pixel cannot
    be cut out (the small mip levels hold the mesh's mean coverage everywhere: a threshold then gives nothing or a
    solid wall), so from mip level 1.2 ... 2.6 on the threshold turns into a fixed 4 x 4 dither of the screen: the
    fence lets through exactly as much as it covers, a steady veil, still solid geometry (depth, shadows). The
    first version (a generated texture, alpha-blended) was an even grey without structure.
  - Collisions come from the road data (`TrackRoad` fences and barriers), untouched. Tracks whose far legs
    overlap (`track_overlaps.gd`) would need the built rails listed there too; CL1 has no overlaps.
  - Knobs in `reimagined_rails.gd`: `SUBDIV` 3, `RAIL_HEIGHT` 0.6 m, `RAIL_POST_EVERY` 2 steps, `RAIL_STANDOFF`,
    `RAIL_END` 3 m, `W_PROFILE`, `FENCE_POST_EVERY` 3 m, `FENCE_TILE` 1.1 m, `STEEL`, `LINK_SHADER` `lod_dither` 1.2 ... 2.6.
- **Delineator posts** (2026-12-18, the hi-fi round; `reimagined_posts.gd`, table "posts"). The review found the near
  field empty (long bare shoulders) where current racing games frame the road with posts, signs and rocks every few
  metres, which is also what gives the speed sensation. Now white plastic delineator posts with a reflector stand along
  both edges, as on the real Highway 1. Visual only: no collision, not in the game's data (a car on the shoulder
  drives through them), nothing with the look off.
  - Placement per side, walking the road's nodes: a post every `spacing` m (24), closer in bends (the bend's radius
    × `curve_k` 0.1, at least `min_spacing` 12 m), `offset` m (2.6) beyond the road's edge (`TrackRoad.verge_l` /
    `verge_r`) but `wall_clear` (0.3 m) inside the road's invisible wall, on the terrain there
    (`ReimaginedProps.terrain_at`: the drawn strip's height and material class). Only on level ground (normal y 0.85)
    of the classes `on` (CL1: the gravel shoulder and grass: none on the promenade's concrete, the beach or a
    cliff's foot), within 1.5 m of the road's height, at least `clear` m (2) from a roadside prop
    (`TrackRoad.prop_pos`) and `rail_clear` m (4) from a built guard rail or fence (`ReimaginedRails.feet`). Where a
    candidate is rejected the next node is tried. CL1: 586 posts (none along the guard rails, the promenade, the
    cliffs' feet and where plants stand).
  - The post (`post_mesh`): 1.15 m, 10 x 6 cm, slightly tapered with a slanted top, white plastic (roughness
    0.55); a silver retro-reflector (metallic) on the face towards the traffic of its own side and a smaller one on
    the back. Each post a little turned and tilted at random (by its place).
  - Drawn as MultiMeshes per 40 road nodes (`BLOCK`, some 240 m) within `RANGE` 450 m, casting sun and headlight
    shadows. Cost: some 12 triangles per post, one draw per block; not measured (negligible against the plants).
  - Open: no night retro-reflection (the reflectors are a metallic material, not lit by the headlights as a real
    one is); no km / mile markers, culvert markers or other near-field clutter yet.
- **Materials of the props** (2026-12-16). Everything built or loaded has real material maps now:
  - steel (lamp masts, sign backs, posts, clamps, fence posts, the rail): ambientCG Metal009 (colour, normal,
    roughness), projected from three sides, the parts' vertex colours on top (`ReimaginedProps.setup_materials`:
    `mat_steel`, and `mat_steel_matte` for the rail);
  - timber (rail posts): Poly Haven weathered_brown_planks (colour, normal, AO / roughness);
  - plants: the models' own colour, normal and AO / roughness maps (the glTF import sets them); leaves, fronds and
    twigs get Godot's backlight (light through the leaf, one cheap term per light) and a soft sheen, bark none;
    the far cards (`IMPOSTOR_SHADER`) the same backlight;
  - sign faces and banners: the game's artwork (upscaled), paint-like roughness; lamp glass and parasol cloth keep
    plain values (smooth glass, matte cloth).
- **Grass** (`reimagined_grass.gd`; a dense meadow since the stabilisation round of 2026-12-16. Before: 57 blades per
  m², 3.5 cm wide, "single stubs, not grass"; the first version was tufts of crossed picture cards: lit by their own
  normals they never had the ground's brightness, and scattered thinly they stood on the slopes like polka dots).
  - Techniques looked at for a closed, lush meadow at a racing game's low camera: **instanced blades with a level
    of detail** (Ghost of Tsushima's grass; in Godot: **GodotGrass**, Ethan Truong / 2Retr0, MIT, the most
    complete blade shader, used here; **OpenGrass**, asset library, MIT; **godot-procedural-grass**, chaoticbyte,
    MIT: simpler, nothing GodotGrass lacks; hexaquo's "Grass rendering series" on full-geometry grass and its
    levels of detail, text only); **shell texturing with fins** (layers of the ground itself with a noise cut-out,
    e.g. the "Fur/Grass with Shell Texturing" shader on godotshaders.com after Acerola's: closed from above and
    cheap in triangles, but seen flat along the ground, as from a car, the layers show as stripes, it has no
    blades against the sky or the road, and every layer is full-screen overdraw under MSAA at 5120 pixels);
    **placement by compute shader** (GodotGrass names it as its next step: needed where the camera roams a
    height map; here the patches of a track chunk are worked out in 36 ms for 17 000 patches, in a worker thread);
    **Grass-Shader-Example** (Malidos: no licence file in the repository, not used); the godotshaders.com
    card and billboard grasses (the look we left). Chosen: blades, because only they give the ragged edge against
    the road and the horizon that reads as grass at a glancing angle; made dense where it counts instead of
    everywhere. None of the projects places grass on an arbitrary track mesh by a material mask: placement and
    level of detail are ours.
  - Dense where it counts. How closed a meadow looks goes by blades × width × height per m² seen at the view's
    angle: right before the camera (looking down) it takes some 300 thin blades per m², at 30 m a tenth of that,
    wider. A patch (one MultiMesh instance) is 224 blade roots on a disc of 0.8 m, in random order; 1.5 patches
    per m² = 336 blades per m², 2 cm wide. `keep(distance)` = (9 m / distance)^1.25, at least 0.035, is the share
    of a patch's blades that stands at a distance: a blade stands while keep is above its rank in the patch and
    grows out of the ground over the last bit, the others get wider as blades go (up to × 4.5). No blade ever
    appears or vanishes at full size, so nothing pops (the old thinning switched blades on and off at full
    height, and still ran every blade's vertices at every distance).
  - The patch mesh exists in four versions: all blades with 5 triangles, the first 40 % with 3, the first 15 % and
    5 % as one triangle. Patches are sorted into 12 m squares of ground; each square has one MultiMesh per version
    (the same patches), drawn in its own range of distances: the smallest version that still holds every blade
    standing anywhere in the square. The change of version only drops blades that are already in the ground: it
    cannot be seen. The ranges are visibility ranges on boxes with one centre (exactly one version is drawn,
    nothing is done per frame). Tried first and thrown out: one MultiMesh per square whose mesh was swapped;
    `MultiMesh.mesh =` stalls the renderer (11 ms per frame with four swaps a frame while driving).
  - Taken from GodotGrass (`SHADER`, licence in `data/reimagined/LICENSE-GodotGrass.txt`): the blade shaping (per-blade
    hashes, clump noise for height, turn and bend), the wind (two scrolling noise fields for direction and strength:
    gusts travel across the field as waves, the turbulence runs up the blade) and the view-space thickening of
    blades seen edge-on.
  - Lighting and colour: a blade is lit with the TERRAIN's normal, not its own, and takes the game texel's colour
    at its patch (the colour the Reimagined terrain shows there), fresh in some patches of ground and dry in others
    (noise over some 10 m, each blade a little on its own), dark at the foot where the blades stand dense, a
    little light through the tip. So grass and ground share brightness and colour; over `BLEND` (30 ... 90 m from
    the camera) the blade's own colour and sheen give way to the ground's, and towards `RANGE` the blades sink into
    the ground: no edge. A blade is at least `MIN_PX` (1.5) pixels wide at its root at any distance and window
    size: thinner far blades flicker under FSR 2 ("Flicker: what was done about it").
  - Placement: a patch lies on a random point of a grass triangle with its y axis along the terrain's normal.
    Same mask as before: class "grass" and the grass part of two-layer materials, never inside the road's verges
    (+ `ROAD_CLEAR` + the patch radius), not steeper than `MIN_UP`, on all such ground up to `REACH` 95 m from the
    centre line (from 25 to 70 m off it thinning to half: those slopes are only seen from afar). Patches are
    planted per track chunk around the camera (`AROUND` 6 chunks = 144 m each way): at load all at once, while
    driving in a worker thread, the finished chunk's squares made 3 per frame. The triangles of every chunk are
    read once at load: reading a mesh back while frames are drawn waits for the graphics card (10 ms per chunk,
    the hitch every 24 m of the first version; `ReimaginedScatter` had the same and does the same now).
  - Knobs: panel "Grass density" 0 ... 2 (`--grass=<k>`, default 1, 0 = none; for weaker graphics cards) ×
    `DENSITY` 1.5 patches / m² × `BLADES` 224; `PATCH_R` 0.8 m, `LODS` (share of the blades, segments per blade),
    `KEEP` (9 m, 1.25, 0.035), `CELL` 12 m, `REACH` 95 m, `SPARSE` (25 m, 70 m, 0.5), `ROAD_CLEAR` 0.5 m, `MIN_UP`
    0.55, `AROUND` 6 chunks, `RANGE` 125 m (the blades are gone there; from 0.7 × on they sink), `BLADE_W` 2 cm,
    `WIDEN` (0.55, 4.5), `MIN_PX` 1.5, `BLEND` (30 m, 90 m), `BLADE_H` 0.2 ... 0.62 m, `WIND` 1, `JOBS` 2, `PER_FRAME` 3. About 5 million blades planted
    around the camera on CL1's start straight, 2 million triangles of them drawn; cost below.
- **Bushes and rocks on the slopes** (2026-12-16, `reimagined_scatter.gd`, table "scatter"). So that a slope is not a
  flat picture: single bushes (the bush asset's small plant, cut down to 10 000 triangles: `searsia_small`) and
  rocks (three of Poly Haven's rock_moss_set_01, 3 000 ... 4 500 triangles) stand on the terrain. Per kind the
  table gives the models, the density per m², the size range, the ground classes ("grass": grass, or another
  ground with a grass layer; "rock": rock with a grass layer; bare cliffs and the beach's bare sand stay bare) and
  how level the ground must be. They stand only BEYOND the road's invisible walls (`TrackRoad.barrier_l` /
  `barrier_r` + `CLEAR` 1.5 m), where no car can get: they have no collision and need none. The same every load
  (a random generator seeded per chunk and kind). Drawn as MultiMeshes of the model per 16 m square of ground and,
  per track chunk, of far cards with the model's baked picture, up to `FAR` 700 m (dissolving from `FAR_FADE`
  580 m); every bush and rock is a model within its "near" (bush 55 m, rock 60 m) and a card beyond, changing
  over at its own distance ("Stable levels of detail" below). The models cast no sun shadow, the cards do;
  scattered around the camera like the grass (`AROUND` 30 chunks = 720 m each way, `AT_LOAD` 8 of them at once,
  then two per frame). On CL1 bush 0.009 / m² (1.5 ... 3.4 m high; 0.014 and 1.1 ... 3 m until 2026-12-18), rock 0.008 / m² (0.5 ... 2.4 m wide).
- **Forest** (2026-12-17, `reimagined_forest.gd`, table "forest"; needs the distant landscape; `--noforest`: off).
  Some tracks end at the side in a painted tree wall: an upright outermost strip with the picture of a thicket
  (CL1: 116 chunks = 2.8 km on the left, 34 ... 106 m from the road, up to 23 m high). The look kept it as it
  was, with the landscape's woods behind its top edge: it read as a green wall with trees standing on it. Now
  the surface itself is a forest:
  - **The wall** is not drawn (render layers 0, the node stays, as the guard rails' polygons). The road's own
    walls (`TrackRoad`) are where they were: nothing changes for the car.
  - **Ground:** the distant landscape starts at the wall's foot there (`ReimaginedHorizon._track_edges`,
    `forest_mats`: the wall strip's inner edge, whatever its slope), so the skirt is the forest's floor, in the
    landscape's dark wood colour. `ReimaginedHorizon` hands over the skirt's vertices and the stretches of wall
    (`skirt_vertices`, `forest_quads`, `forest_rise` = the wall's height per vertex; kept in its cache): every
    plant stands exactly on that mesh. The trees the landscape put right behind a wall's top (`behind_walls`) are
    left out there.
  - **Rows** along the foot line, the same every load (a generator seeded per stretch of wall): two rows of
    undergrowth 1 and 3.4 m from the foot, one plant every 2.6 m (low trees at 2.2 ... 4.2 m: nobody sees in
    under the crowns), then rows of trees from 3 m on, every 6 m, a tree every 7 m, each row shifted against the
    one before and every plant up to 0.32 of the spacing out of its place. Along a row the count follows the
    row's real length (rays spread in an outer bend), so the spacing is the same in bends.
  - **Height:** the canopy is 1.15 x the height the game's wall had at that spot, within 9 ... 24 m, each tree
    0.7 ... 1.12 of it and the first row 0.8 of that (a forest's edge rises). Where the game's wall tapers off at
    its ends, the forest gets low too.
  - **Depth:** full density for 45 m from the foot, then thinning to 0.2 of it at 170 m (or the skirt's end,
    30 ... 190 m), where the landscape's far woods go on.
  - **Species:** six trees of Poly Haven (CC0; ASSETS.md), cut down for this by `tools/make_reimagined_props.py`
    (presets `*_forest`): `jacaranda_forest` (the jacaranda with its crown left tall; the roadside tree's is
    pressed flat; 6 300 triangles), `oak_forest` (island_tree_01: a round dense crown on a thick trunk, 22 500),
    `lean_forest` (tree_small_02: a leaning trunk, 23 700), `island_forest` (island_tree_02: low, a pale trunk,
    22 400; also the undergrowth), `fir_a_forest` and `fir_b_forest` (two of fir_tree_01's firs, 19 and 14 m,
    6 500 each). The three with broad leaves keep more, smaller leaf cards: a few big ones read as a pot plant.
    The table gives the mix per layer (a model's name, or `{"model", "n": parts, "k": x height}`).
  - **Not repetitive** (the first version was one tree turned and scaled, and read as that): the species are
    not shuffled evenly. Which one stands where follows a noise over the ground along the table's list (`MIX_M`
    55 m; `MIX_LOOSE` 0.4 of the choice is chance per plant), so there are stands of firs, of oaks, and mixed
    edges between them. Every plant has its own height, turn, brightness (up to `SHADE` 0.3 darker; `SHADE_DEEP`
    0.22 more from 4 to 30 m into the forest) and hue (`HUE` 0.85: towards a warmer, yellower or a cooler green,
    in patches of 70 m plus chance), all in the instance's INSTANCE_CUSTOM (r, b; g = `near_k` below).
  - **One shading at every distance** (`MODEL_SHADER`, `CARD_SHADER`). The forest stands beyond the road's walls,
    35 m and more away; with the roadside plants' materials (normal maps, a sheen, light through the leaves on
    the model, none of it in the card's picture) a whole hillside changed its light as one drove up to it. So
    the forest's plants, model or card, are matte (roughness 1, no specular, no backlight, colour maps only),
    lit by ONE normal for the whole plant, the same on both (up 0.8, towards the camera's place 0.6), and
    receive no shadows (a card turned to the camera lies half in its own sun-facing shadow, a model does not).
    The model only darkens the inside and the underside of its crown by the vertex's place in the model's box
    (what the card's picture has baked in). Nothing in it is tuned to a sun direction. The landscape's far woods
    (`ReimaginedHorizon.TREE_SHADER`) are matte the same way, with the same `tint` (table "horizon": "trees"), x
    `BRIGHT` 1.15 here (table `brightness`).
  - **Never the full model:** the forest's models ARE the coarse ones, and the cards are pictures of exactly
    those (`tools/bake_impostors.gd`). The trees of the first 7 m (the first row) and the undergrowth are models
    within `near` (26 m x "Plant detail distance" = 110 m), MultiMeshes per 24 m square, dissolving per pixel
    into their cards (the same screen pattern as the roadside plants'); the undergrowth already at 0.3 of that
    (33 m: `near_k`). Everything further in is a card only, per 240 m square. The edge's cards cast the
    shadows; the models are not drawn into the car's scenery probe (`DETAIL_LAYER`), the cards further in are.
  - On CL1: 410 model trees, 2 203 undergrowth plants, 8 548 card trees, in 984 nodes.
  - Cost (render cost probe, driving at 150 km/h, runs with and without `--noforest` back to back; GPU ms of the
    main viewport): 5120 x 1440 start (segment 12) 9.18 -> 9.35, segment 70 7.01 -> 7.32; 2560 x 1440 5.80 ->
    5.73 and 4.40 -> 4.44 (noise). The first version, with the roadside plants' materials and two model levels,
    cost 1.9 ms at segment 70: leaf cards with four maps each over each other, hundreds of bush models.
  - Checked by `verify/reimagined_surfaces.gd` (walls drawn and no forest with the look off; none drawn, the forest
    there, no plant inside the road's walls, no land above half a wall's height behind it with the look on) and
    `verify/reimagined_lod.gd` (boxes and ranges; model and card of a species share dissolve distance, tint and the
    matte lines of the shaders).
  - Knobs: table "forest": `walls`, `density` (x plants per m²: THE knob), `brightness`, `depth`, `thin`,
    `model_depth`, `trees` (`models`, `first`, `rows`, `spacing`, `canopy`, `height`), `back` (`models`), `bushes`
    (`models`, `rows`, `spacing`, `size`, `near`); `reimagined_forest.gd`: the same as constants (`SPACING`, `ROWS`,
    `FIRST`, `HEIGHT`, `CANOPY`, `MODEL_DEPTH`, `DEPTH`, `THIN`, `THIN_END`, `BUSH_ROWS`, `BUSH_SPACING`,
    `BUSH_SIZE`, `BUSH_NEAR`, `BRIGHT`), `EDGE_LOW`, `EDGE_RISE`, `JITTER`, `SHADE`, `SHADE_DEEP`, `HUE`, `MIX_M`,
    `MIX_LOOSE`, `GAIN` (x the models' colour against their cards'), `CELL`, `BLOCK`; `data/reimagined/sets.json` "models":
    `near` and `tint` of the six trees.
  - Open: no cypress, live oak or eucalyptus (Poly Haven has none; the firs and the three broad-leaved trees
    stand in); the broad-leaved models' leaves are big seen close up; the trees do not move in the wind;
    the forest is 34 m and more from the road on CL1, a wall right beside a road is untried; the track's far
    stand-in (beyond 3 km) has no forest; the variants T / R get the same day forest.
- **Smooth terrain** (2026-12-16, `reimagined_smooth.gd`; with `--reimagined`, own switch: panel "Smooth terrain" (tab
  Reimagined), `--nosmooth`; default on). The game's terrain is flat-shaded: every polygon of an embankment is its own
  facet. The terrain meshes get smooth normals: at every corner the mean (by area) of the faces meeting there, over
  all strips and chunks (corners within `WELD` 2 cm are one point), but only of faces within `ANGLE` 38° of the
  corner's own face: cliff breaks, walls, kerbs and the foot of an embankment stay creases. The road (class
  "asphalt") is left out: flat as before, its edge sharp. The grass takes its ground normal from the same meshes, so
  blades and ground stay equally bright.
  - Normals only, no vertex moves, no subdivision (`verify/reimagined_surfaces.gd` compares every terrain mesh's
    positions with the look off). What goes by positions is untouched: the physics has no part in the drawn model at
    all (road, verges and walls come from the road data), `TrackSurfaces` reads the glb file (skid marks, dust), and
    props, grass and rocks stand where they stood. The glb's cached meshes are not changed: each terrain node gets a
    copy with the new normals.
  - Cost: working them out takes about 1.5 s on CL1, so they are kept in `user://reimagined_cache/` (per track, glb
    file and angle); from the cache the copies still cost about 0.7 s of loading.
  - Judged on CL1: the embankments' facets get softer, not gone: where neighbouring polygons differ much in slope
    the shading still shows the polygon, now as a gradient instead of a step, and the silhouette stays angular (the
    mesh is as coarse as it was). No harm seen on cliffs or walls.
- **Sea** (2026-12-16, `reimagined_ocean.gd`, table entry "ocean"). The game paints CL1's sea into the outermost terrain
  strip on the right (8/C000: sand, dark shore rocks, then blue water) and the world ends at its edge, 56 m out.
  - That strip gets `WATER_SHADER`: its sand and rocks stay the game's picture (the table's `shore` = where in the
    texture the water ends), the water part becomes water: three layers of moving wave normals, the sky mirrored
    with Fresnel and the sun's glitter (Godot's own specular on a smooth surface: dark and clear looking down, a
    mirror at flat angles), turquoise shallows and a foam fringe along the rocks.
  - One level plane with the same shader lies at the strip's height and reaches 3.2 km beyond the track on every
    side, past the camera's far plane (3 km; with the distant landscape a second plane goes on to its end). From 1.1 to 2.7 km the water turns into the sky's own colour just
    above the horizon in that direction (the HDRI, sampled as the sky shader does), on top of the scene's haze: sea
    and sky meet without a line.
  - No edge, no fighting: plane and strip are at the same height and the shader works in world space, so where
    they overlap both give the same pixel. The plane is cut by a mask bitmap of the surroundings (20 m per texel):
    sea = what a flood fill reaches from a point off the strip's outer edge, stopped by the strip's centre line
    and by its straight continuation beyond both ends of the track. So the plane ends inside the strip's water
    part and never shows inland, under the road or through the open edges of the world, however the coast winds
    (CL1's sea lies inside the bend of the track).
  - The far coast: the dark band in 8/C000 is the shore's rocks at the water's edge, not a far coast, and stays.
    What shows across the bay is the track's own far terrain and buildings, now with water in front.
  - Knobs in `reimagined_ocean.gd`: `REACH` 3200 m, `MASK_TEXEL` 20 m, `FADE` 1100 ... 2700 m, `DEEP` / `SHALLOW`
    colours, `WAVE` 0.5, `ROUGH` 0.07, `FOAM` 0.7; table: `material`, `shore` [0.47, 0.6]. A look variant sets
    its own colours, fade, glitter path, whitecaps and surf (`KNOBS`, "Look variants" below).
- **Distant landscape** (2026-12-16, `reimagined_horizon.gd`, table entry "horizon"; own switch: panel "Distant landscape"
  (tab Reimagined), `--nohorizon`; default on with `--reimagined`). The game's world ends at the outer edge of the track's
  terrain strips, 50 ... 250 m beside the road; beyond it stood the horizon picture, which the HDRI sky replaced.
  Now the land goes on, 15 km out, on the land side only.
  - **What the game's horizon shows.** The plan was to take the mountain skyline from the horizon picture, heading by
    heading, so that mountains stand where the game painted them. `ReimaginedHorizon.silhouette` does that (the picture
    mapped as `HORIZON_SHADER` maps it: heading = picture x, elevation = rows above the horizon row / `rows_per_tan`
    at the game's 96° view): sky = every colour of the picture's top rows, every clear blue and every bright grey;
    going up a column from the horizon row the land ends at the first two sky pixels, smoothed over 5 columns. But
    **CL1's picture is sea and sky all round** (so are CL2's and CL3's): no hills, no town. The mountains and towers
    remembered from the game are AL1's and CY1's pictures. The reading finds exactly that on CL1 (0 % land, water
    under the whole horizon), so CL1's skyline is invented: the table's "profile" ([heading, elevation] pairs,
    2 ... 4.6°). Tried on the other pictures (no track but CL1 has a table yet): TR1's buttes and CY1's hills and
    towers come out, AL1's blue-grey mountains too low (8 ... 25 rows of some 25 ... 37: they share the clouds'
    colours), and the yellow evening skies of CL2 / CL3 are taken for land. A reading by colour, good enough to
    start a table from, not to trust blindly ("silhouette": false turns it off).
  - **Three layers**, one shader in world space (where they overlap they cannot differ in colour):
    the *skirt* starts at the very vertices of the track's outermost strips (no gap) and reaches `SKIRT` 190 m out
    along rays, round the open ends of the road too (their cross-sections, a fan of rays at each corner). A ray
    stops where another part of the track's edge is nearer than its own start (the centre of the circle through
    both, tangent to the edge), so in an inner bend the rays of both sides meet instead of crossing, and none
    crosses the road. Where the outermost strip is a wall (rising more than 1 m with less than 0.2 m across per m up,
    0.35 where it continues a wall: CL1's promenade fence; walked inwards over up to 3 strips) the skirt and the
    edge's height start at its foot, not its top: from its top the ground filled the see-through fence up to its
    height and hid the hotels' lower floors. Steep slopes (CL1's cliffs, 0.25 and more) keep their top, and so do
    painted tree walls ("woods_behind") that are still drawn; those the forest replaces (table "forest", below)
    are not drawn, and the land starts at their foot however they lean. The *near grid* (`NEAR_CELL` 64 m, 2.3 km around the track) is cut away within `GRID_CLEAR`
    25 m of the track's terrain and lies `SINK` 3 m lower where the skirt covers it; the *far grid* (`FAR_CELL`
    192 m, out to the reach) is cut away under the near grid and lies 8 m lower along its rim. Nothing is
    coplanar; seen from the road every overlap is hidden (the lower layer continues under the upper one).
  - **Height** (`_field`): at the track the edge's own height (the lower envelope of the edge vertices, further out
    its mean over a longer and longer stretch of road, so there is no step where the nearest piece of road
    changes), fading to a base level over 1.8 km; rolling hills (`hills` 110 m, noise); the skyline's mountains:
    ridged noise, at most the skyline's elevation seen from the nearest part of the road, the ridge standing
    `ridge` 7 km out.
  - **The sea.** Land only where `ReimaginedOcean`'s mask has none, and none beside the track where its outermost strip
    is the sea. Towards the coast (the sea strip's centre line and its straight continuation beyond both ends of
    the road) the land comes down to a beach and dips under the water; beyond the road's end the coast first goes
    on as steep as it was there (CL1 ends on a cliff). The camera now sees 24 km, so the sea got a second plane
    around the first (`ReimaginedOcean.extend`, mask 128 m per texel; the beach reaches 40 m into the fine mask and
    200 m into the coarse one, so the mask's edge is under the sand). Open sea stays open to the horizon; the far
    shore of CL1's bay is the track's own last leg and the land behind it.
  - **Colour:** grass, dry grass in patches, rock on steep faces, sand at sea level (1.2 ... 4.5 m above it, never on
    the hills), dark woods; the grass colour is the one the track's grass strips are drawn in (`class_mean`, "Hillsides
    of one ground" above), its golden-dry and green patches the track's own (`MACRO_CODE`, sets.json "macro"), the
    rock colour the mean of the track's rock textures (so the join does not show), the Poly Haven
    sets give the grain near the camera. Relief the mesh is too coarse for comes from three scales of noise as a
    normal. Light: `TrackMaterial.TRACK_LIGHT`, as the track's terrain. No shadows are cast (the sun's shadow range
    ends long before).
  - **Trees:** the plant models' baked pictures on cards (`TREE_SHADER`, as the roadside props' far cards), one
    MultiMesh per model: 15 800 on CL1 (25 000 until the stabilisation round), in the woods (the same noise mask
    as the ground's dark wood colour) up to 2.6 km from the track, thinning out; further away the ground's colour
    alone. Behind the track's painted tree walls (table "woods_behind": the strips' materials) woods stand and,
    where the wall is still drawn (no "forest", `--noforest`), trees rise over its top edge. Density: table "trees" `per_km2` (1100; was 1700) and `behind_walls`,
    the trees per 6 m right behind a painted wall (1; was a fixed 3: with the 3D umbrella trees in front the
    start's hillside was a wall of trees). The cards face the camera's place, as the roadside plants' cards.
    Since the forest (2026-12-17) the far woods mix in four of its species (CL1: six models) and are matte as
    the forest's trees (roughness 1, no specular; 0.8 / 0.1 before): one shading for all woods.
  - **Aerial perspective** (`AERIAL`, shared by land, trees and blocks; they are `fog_disabled` and do it
    themselves): haze by distance with the scene's own density near the camera, handing over to a thin far
    density (`AERIAL_FAR`), in the scene's haze colour near and the colour of the sky just above the horizon far
    out (five taps of the HDRI, so no cloud shows through a ridge), a little bluer in between; the land's outer rim
    goes to the sky altogether. The scene's haze (0.0006 / m: 83 % at 3 km) was made for a world of 3 km before a
    painted horizon: with the landscape the track's own haze is × `HAZE_K` 0.3 (`SceneLight.haze_far`; the fog
    zones' mist keeps its density). Without that the far coast was a pale shape.
  - **The track beyond 3 km:** the cameras' far plane is the landscape's end, but the track's own meshes
    (thousands) are still drawn only within `TRACK_FAR` 3000 m (a visibility range, as the game's far plane had
    it); beyond it a stand-in of the track's terrain is drawn (a coarse strip from edge to edge, 120 pieces).
    Without it driving along the bay cost 29 % of the frame rate (214 -> 152 FPS at segment 240).
  - **Towns** (table "city"): boxes on a street grid, the tall ones in the middle, windows drawn by the shader
    (floors of 3.3 m, glass darker and smoother, averaged where a window is smaller than a pixel), one MultiMesh.
    The game's horizon shows none on CL1; its promenade has hotel sprites, so one town stands behind the promenade
    and a smaller one on the far coast beyond the road's end (invented, 136 blocks; delete the entries to have
    none).
  - Cost: working it out takes 0.7 s (60 000 heights, each with a nearest-point search on the road and the
    coast), so the result is kept in `user://reimagined_cache/` (per track, glb, table entry and script version;
    `--nohorizoncache` builds every time); from the cache 40 ms. Frame rate (1600 x 900, RX 9070 XT, 840 frames
    from segment 240 / 985 at 150 km/h, another Godot running beside): 190 / 200 FPS with it, 189 / 217 with
    `--nohorizon`.
  - Knobs in `reimagined_horizon.gd`: `REACH`, `RIDGE`, `HILLS` (table: `reach`, `ridge`, `hills`), `SKIRT`,
    `SKIRT_ROWS`, `SKIRT_MIN`, `GRID_CLEAR`, `SINK`, `SINK_FAR`, `NEAR_CELL`, `NEAR_REACH`, `FAR_CELL`, `BASE_FADE`,
    `BEACH`, `BEACH_OUT`, `BEACH_OUT_FAR`, `SEA_KEEP`, `HAZE_K` (table `haze`), `AERIAL_FAR` (table `aerial`),
    `AERIAL_HAND` 8 km, `AERIAL_BLUE`, `TRACK_FAR`, `PROXY_NODES`, `TREE_REACH`, `FLOOR_H`; table: `profile`,
    `silhouette`, `base`, `relief`, `colors` (grass, rock, wood, sand), `woods_behind`, `trees` (`models`,
    `per_km2`, `size`, `reach`, `tint`), `city` (`node`, `ahead`, `left`, `radius`, `blocks`, `height`, `street`,
    `seed`).
  - Open: the hills are noise, not a designed landscape; the far skyline is smooth (192 m cells); the towns'
    blocks have no roofs, streets or lower houses; the track's stand-in beyond 3 km has no road, props or
    buildings (the promenade's hotels disappear at 3 km as before); the mirror and the car's scenery probe see the
    landscape with their own far planes (the mirror: the same); the variants T / R get the same day landscape.

### Look variants (2026-12-17)

The first Reimagined did not read as a sunny day at the sea: a whitish sky (a highveld sky with veil clouds), flat
light (ambient 0.4 against a sun of 0.8: shadows at 40 % of the lit ground), a warm grade made for the painted
horizon, and a matte grey-blue sea that took the pale horizon's colour from 1.1 km on. A look variant is one coherent
set of sky, light, colour and sea for a track: `data/reimagined/<T>.json` "look" = `{"default": name, "variants": {name:
entry}}`. Picked by `--lookvar=<name>` or the panel's "Look variant" (below "Original ↔ photo"; reloads the track),
else the table's default. Only with `--reimagined` and the standard textures (T / R keep their own light); with the look
off nothing of it runs. Code: `ReimaginedMaterial.begin_track` (main.gd calls it before `SceneLight.start_track`).

CL1's variants (the aim: Highway 1 on a clear day; all put the sun over the sea side, heading 180°, where the
game's stands inland):

| variant | sky | light | film curve | what it is |
|---|---|---|---|---|
| `pch` (default) | `kloofendal_48d_partly_cloudy_puresky` (cumulus), × 1.0, saturation 1.1, gamma 1.25; hero sky (below) | sun 34°, warm, 1.40; ambient 0.28, bluish; haze 0.00045 | AgX, white 4, contrast 1.3, exposure × 1.1 | the postcard: deep blue sky with cumulus, golden hills, long shadows, the sun's glitter path on the sea (below) |
| `noon` | `qwantani_noon_puresky`, clear, × 2.8, saturation 1.35, gamma 1.25 | sun 50° (the game's elevation), near white, 1.04; ambient 0.24 | ACES, white 6, exposure × 0.95 | clear midday: harder, cooler, the sea dark blue without a glitter path (the sun stands too high for one) |
| `clouds` | the first sky (`kloofendal_48d_partly_cloudy_puresky`), × 0.85, saturation 1.4, gamma 1.15 | sun 48°, warm, 0.96; ambient 0.30 | AgX, white 4, exposure × 1.1 | the cumulus sky kept, graded to blue |
| `current` | - | - | - | empty entry: the look before the variants, for comparison |

An entry's parts (all optional; what is left out stays as without a variant):

| part | fields | goes to |
|---|---|---|
| `sky` | `hdri`, `exposure`, `knee`; `sat` (saturation around the luminance), `tint` [r, g, b], `gamma` (> 1: the blue deeper, the bright horizon stays); hero sky: `zenith` [r, g, b], `zenith_el` [deg, deg], `sun_cap` [cap, deg, deg], `sun_disk` [strength, radius deg, halo] (below) | laid over the track's "sky"; `ReimaginedMaterial.apply_sky`, `sky_grade`. The sea's far fade and the distant landscape's haze read the same graded picture (`SKY_PARAMS`), the haze colour is the graded horizon |
| `light` | any field of `SceneLight.LIGHT_SCENE` (LIGHTING.md 1.7): `ambient`, `sun` (× 0.4 / 0.8), `contrast`, `haze`, `glare`, `horizon_fog` ...; colours as [r, g, b] (`sun_color`, `ambient_color`, `haze_color`); `sun_elev`, `sun_heading` in degrees; `fog_zone_k` (× the density of the track's fog zones) | laid over the track's entry: `SceneLight.look_scene`, read by `light_scene()`. Set the sun's elevation to the HDRI's (`sets.json` "skies" `sun_elev`): the sky is only turned, not tilted |
| `grade` | `saturation`, `contrast`, `brightness`, `gain`, `lift`, `green_sat`, `green_hue` (LIGHTING.md 1.11.4) | replaces the track's grade (CL1's warm gain greyed the blue sky) |
| `crown` | `near`, `dist` [m, m], `shade` [strength, from, to], `clump`, `rim` | the plant models' leaves and their view atlas cards (`ReimaginedProps._set_fades`, `CROWN_CODE`) |
| `plants` | `tone` {model: [r, g, b]}, `vary` [hue, value, saturation, dry share], `dry`, `red` (sRGB) | the leaves of the roadside and slope plants, model and view atlas card alike (`ReimaginedProps` `CROWN_CODE` `plant_colour`; "Vegetation colour" below) |
| `grass` | `fresh`, `dry` [r, g, b] (× the ground's colour), `back` [r, g, b] (light through the tip) | the grass blades (`ReimaginedGrass.SHADER` `fresh_k`, `dry_k`, `blade_back`; defaults 0.8 / 1.1 / 0.66, 1.2 / 1.1 / 0.72, 0.16 / 0.2 / 0.06) |
| `tone` | `mapper` (`agx`, `aces`, `filmic`, `reinhard`, `linear`), `white`, `agx_contrast`, `exposure` (× "Look exposure") | `PostFx.tone`, Look "Modern" only; `white` and `agx_contrast` stand in for the panel's "Film curve white" / "Film curve contrast" |
| `ocean` | `ReimaginedOcean.KNOBS`, table below | the water materials |
| `tints` | `{class: [r, g, b]}` | × the colour of a material class: the terrain (`a_mul` / `b_mul`), the grass blades and the distant land for `grass`. CL1 `pch`: grass golden, the beach sand paler |

The sea's knobs (`ReimaginedOcean.KNOBS`; defaults = the sea without a variant, CL1 `pch` in brackets):

| knob | default | effect |
|---|---|---|
| `deep`, `shallow` | 0.03 / 0.15 / 0.24, 0.10 / 0.40 / 0.42 (0.05 / 0.17 / 0.29, 0.16 / 0.50 / 0.52; until 2026-12-18 0.02 / 0.16 / 0.33, 0.08 / 0.55 / 0.58) | water colour looking down, near the shore (sRGB) |
| `wave`, `rough`, `foam` | 0.5, 0.07, 0.7 (foam 0.9, rough 0.06) | as `WAVE`, `ROUGH`, `FOAM` |
| `fade`, `fade_max` | 1100 ... 2700 m, 1 (2500 ... 14000 m, 0.75) | where the water goes over to the horizon's sky colour, and how far: below 1 the sea keeps a horizon line |
| `swell` | 0 (0.16; 0.22 until 2026-12-18) | far water leans towards the viewer by this slope, as the wave faces of a rough sea do: it mirrors higher, bluer sky and less of it. 0 = a level mirror, which shows the pale sky just above the horizon |
| `shallow_k` | 0 (0.8) | the shallow colour also on the open water along the coast, some 150 m out (the sea mask's blurred mip levels) |
| `glitter`, `glitter_s2` | 0, 0.03 (0.4, 0.04) | the sun's glitter path: the share of wave facets that mirror the sun to the eye (Cox and Munk's slope distribution of variance `glitter_s2`: wider path), × the Fresnel term, as sparkles near the camera and a sheen far out. Above 0 the engine's own sun highlight on the water is off (`specular_disabled`). Shows when looking towards a sun below some 40° |
| `caps` | 0 (0.3) | whitecaps on the open water |
| `surf` | 0 (0.8) | lines of surf running up to the shore (the sea strip) |
| `sand` | black = the game's picture (0.58 / 0.52 / 0.42) | the sea strip's shore part as wet sand of this colour, the picture's brightness kept |

#### Postcard grade (2026-12-18, `pch`)

The art-direction review of 2026-12-18 chose a stylised hi-fi remaster ("1996 as you remember it": saturated
postcard daylight as in current racing games) over photographic grading. The two photographic variants `pch_photo`
and `photo` of the same day went the other way (muted sky, greens and shadows, lifted blacks, more haze) and were
removed with what only they used: the grade's `shadow_sat`, the variants' screen-space indirect light (`post`:
+0.8 ms at 5120 x 1440, and it softens the contrast the postcard wants) and the light thrown back by the ground
(`bounce`: a warm fill that greys the blue shadows). Kept and adopted by `pch`: the crowns' inner shadow (`crown`,
cheap, in the shader of model and card alike, so the near crowns are no smooth green lumps).

`pch` now:
- **Sky:** the hero sky (below): ultramarine with cumulus, pale only just above the horizon.
- **Colour:** `grade.saturation` 1.1, `contrast` 1.06, warm highlights (`gain` 1.0 / 0.99 / 0.96), no lift (black
  stays black), no shadow desaturation (shadows stay blue). The greens: `green_sat` 0.92 and `green_hue` -10° (the
  yellow-greens turned towards gold, not candy green; LIGHTING.md 1.11.4), and the grass class tinted to gold
  (`tints.grass` 0.97 / 0.96 / 0.78).
- **Film curve:** AgX, white 4, contrast 1.3 (crisper mid-tones). ACES (white 6) was tried: punchier, but it turned
  the sky around the sun violet and blew the shoulder out; AgX keeps the highlights clean, the grade's saturation
  puts the colour back into them.
- **Haze:** 0.00045 per m (the track's 0.0006 before; × 0.3 with the distant landscape): clear blue distance.
- **Crowns:** `crown` shade 0.35 (from 0.3 to 0.95 of the crown's box), clump 0.2, rim 0.4; the crown-normal blend
  near the camera and its distances stay the defaults (no new flicker risk).
- Cost: nothing measurable added (the grade's 3D lookup table replaces the 1D curve; the crown terms were in the
  shaders already).

#### Sea saturation (2026-12-18, `pch`)

The owner found the sea a little too saturated after the postcard grade (deep royal blue, candy turquoise in the
shallows). `pch`'s `ocean`: `deep` and `shallow` moved some 25 % towards their grey (0.05 / 0.17 / 0.29, 0.16 / 0.50 /
0.52), `swell` 0.22 -> 0.16 (the far water mirrors a little less of the deep zenith blue). Measured (sRGB, HSV
saturation, the screenshots at segments 1138, 1450, 70): open water 0.70 ... 0.83 -> 0.57 ... 0.66 (hue 219° kept),
the shallows at the beach 0.61 -> 0.50. The horizon blend (`fade`, `fade_max`), the glitter path and the wet sand are
unchanged.

#### Vegetation colour (2026-12-18, `pch`)

The review and the owner found the vegetation one uniform green, the grass blades too saturated yellow-green, and the
3D trees, the 1996-style palms and the slope bushes (dots) reading like different games. `pch` now sets one
Californian coastal palette, golden-dry with olive and deep greens, consistent with the postcard grade:

- **Per species** (`plants.tone`, × the leaves' colour at run time, so no atlas is re-baked): the umbrella tree
  (`jacaranda_tree`) a deeper olive (0.92, 0.96, 0.88), the palms' fronds warmer, towards olive-gold (1.1, 1.05,
  0.84), the roadside bushes (`searsia_burchellii`) a darker cool sage (0.86, 0.92, 0.96), the slope bushes
  (`searsia_small`) a lighter sage (0.9, 0.94, 1.0). The forest keeps its own per-tree hue and shade
  (`reimagined_forest.gd` `HUE`, `SHADE`).
- **Within a species** (`plants.vary` [0.45, 0.22, 0.25, 0.1]): per plant (a hash of its place: model and card get
  the same) and in patches of some 60 m, a hue towards olive-gold or blue-green (brightness kept), lighter or
  darker plants (darker clusters), more or less saturated ones, and a share of dry plants (10 %, more in the
  patches' dry half): 3 of 4 of them yellowed (`dry`), 1 of 4 reddish brown (`red`), mixed in 40 ... 65 % so a
  dry plant still has some green. The leaves only; bark, trunks and the forest are untouched.
- **Grass blades** (`grass`): fresh blades × (0.88, 1.0, 0.78) of the ground's colour (was 0.8, 1.1, 0.66: the
  candy yellow-green), dry ones × (1.12, 1.0, 0.68), the light through the tip less green (0.14, 0.14, 0.06). With
  `tints.grass` gold (postcard grade) blades and ground stay one colour.
- **Slope bushes** larger and fewer (table "scatter" `bush`: 0.009 per m², 1.5 ... 3.4 m; was 0.014, 1.1 ... 3.0):
  they read as dots from the road before.
- Checked: `verify/impostor_parity.gd -- --lookvar=pch` PASS (cards within 6.6 % of the models' brightness).
- Open: the palms' fronds are still a generated model next to scanned trees (the shape, not the colour, differs);
  the forest's species have no dry members.

#### Hero sky (2026-12-18, `pch`)

The art-direction review (CL1, 2026-12-18) found the cloudless pale-cyan sky (hue 209°) the biggest gap to both the
classic look (ultramarine 228° with cumulus) and current racing games. `pch` now uses the cumulus HDRI
`kloofendal_48d_partly_cloudy_puresky` (Poly Haven, CC0; it was the `clouds` variant's), graded in the sky shader
(`ReimaginedMaterial.SKY_SHADER`; all of it neutral by default, so other variants are unchanged):

- `zenith` [r, g, b] (`pch` 0.9, 0.62, 1.0): × the blue sky from `zenith_el.x` to `.y` degrees up (3 ... 35°). Only
  the blue: a pixel counts by its blueness ((b - r) / b, from 0.2 to 0.55), so the clouds stay white (a global tint
  turned them lavender). Lowering green is the hue shift: the bluest sky pixels at CL1's start measure 222° (sat
  0.81, value 0.63) against 209° (0.62, 0.89) before and 229° (0.67, 0.71) in the classic look. Nothing of it reaches
  below `zenith_el.x`, so the sea's and the landscape's horizon taps (`SKY_PARAMS`, same picture) still match.
- `sun_cap` [cap, full within deg, none from deg] (`pch` 0.9, 8, 35): the HDRI's own sun and aureole are capped (a
  brightness above `cap` keeps 15 % of the excess). The HDRI's sun stands at the picture's elevation (48°), not the
  scene's (34°), and its aureole whitened half the sky when driving towards it.
- `sun_disk` [strength, radius, halo] (`pch` 6, 0.55°, 0.25): a sun drawn at the scene sun's own direction
  (`sun_world`, set by `update_sun`), with a small halo; so the visible sun, the shadows and the sea's glitter agree.

Looking into the sun (segments 1450, 1750, look-back at 70) the sky is now blue with clouds around a small bright
sun. The haze colour is still the HDRI's horizon ([0.38, 0.42, 0.50] linear, graded).

Open: the sun's heading is one per track, so parts of the road are always backlit; the game's
textures set the hue of grass and sand (the tints only shift them); cars and props are lit by the fixed ambient
colour, not by the sky.

### Stable levels of detail (stabilisation round, 2026-12-16)

Played at 5120 x 1440 the look popped all the time and near objects vanished for a moment at the picture's edges.
A picture of 1440 rows shows everything 1.6 times as big as the 900 rows the look was built and judged on, so
every change of level that was "far enough" there happened in plain sight here. The causes found, and what was
done (`verify/reimagined_lod.gd` checks that the rules still fit together):

| what was seen | cause | now |
|---|---|---|
| bushes and rocks on the slopes gone for a moment, or a flat card right beside the road | a track chunk's bushes (24 m of road, up to 250 m wide) changed over all at once by the distance of the chunk's MultiMesh box, model and card at the same distance without overlap, and the two MultiMeshes' boxes had different centres: for some metres of driving neither was drawn. And a bush 20 m from the camera was a card while its chunk's centre was far | every instance changes over at its own distance, in the shader, by the pixel's distance from the camera; the nodes' ranges only skip what cannot show |
| trees, palms and bushes jumped from picture to model (a 16 m palm at 170 m is 220 pixels tall at 1440 rows) | a hard switch (visibility ranges with hysteresis) | a dissolve: over the last 15 % of the distance (at least 8 m) the model is thinned out by a fixed screen pattern (interleaved gradient noise) and the card shows in exactly the pixels the model leaves out (`PLANT_SHADER` / `IMPOSTOR_SHADER` `fade`, `fade_in`); the same between the model and its coarser model |
| every card swung round when the camera turned; cards thin at the edge of the wide picture | cards faced the camera's view direction | they face the camera's place (also the 15 800 far trees) |
| grass blades flickered on and off while driving | the old thinning removed and restored whole blades at full height as the distance changed | blades grow out of the ground as their turn comes ("Grass") |
| a hitch every 24 m (frame times 26 ms at a median of 14.6) | planting a new chunk read its meshes back from the graphics card while frames were drawn | read once at load; grass planted in a worker thread |
| lamps, poles, parasols and signs jumped from sprite to object at 200 ... 300 m | a hard switch | Godot's visibility range fade over 15 m |

Plant materials: the models' imported StandardMaterial3D became `PLANT_SHADER` (the same maps and values) because
the dissolve must not run in the sun's shadow pass (a StandardMaterial3D's own distance fade does, with the
light's distance) and a generated shader cannot be changed. One trap on the way: anisotropic filtering on its four
maps cost three times the whole material at 5120 x 1440; it filters like the import (trilinear).

Still open: the track's own meshes end at 3 km (`TRACK_FAR`) without a fade (the promenade's hotels across the
bay); the kept sprites do not change at all, so they do not pop either.

Found on the way (2026-12-17): a model no roadside prop uses (the slopes' bush and rocks) was
read after `ReimaginedProps.apply` had set the dissolve distances, so on the first load of a session it had none and
ended at once where its node's range ends; `ReimaginedProps.refresh_fades` sets them again after the forest.

### Cost (stabilisation round, 2026-12-16)

Measured with the render cost probe (`perf_probe.gd`): `--perf` switches one part of the picture off after the
other, each right after a measurement with everything on (the machine's state drifts: only neighbours compare),
and prints medians of the frame time, the main viewport's GPU and CPU render time, draw calls and primitives.
`--stand` measures at `--seg`; without it the car is moved along the road at `--speed` in fixed steps, the same
stretch for every state.

    Godot --path . -- --track=CL1 --reimagined --seg=12 --speed=150 --nopanel --nodebug --nodebugmap --perf --perfsize=5120x1440

RX 9070 XT, Ryzen 9850X3D, default post settings of the time (MSAA 4x, SSAO, road reflections, sun glare, bloom, speed blur; the speed blur was removed on 2026-12-21),
start straight (segment 12) and promenade (segment 330). Another Godot (a play test) ran on the same graphics
card during the "before" runs; the runs without the look came out the same in both rounds (3.3 ... 4.2 ms), so
the comparison holds. Frame times come in steps (the window's presentation); the GPU column is the finer measure.

| frame ms (FPS) / GPU ms | start, standing | start, 150 km/h | promenade, standing | promenade, 150 km/h |
|---|---|---|---|---|
| 5120 x 1440 without `--reimagined` | 3.3 ... 3.7 (270 ... 300) / 3.0 | 3.7 ... 4.2 (240 ... 270) / 3.3 | 3.7 (270) / 3.0 | 3.7 (270) / 3.2 |
| 5120 x 1440 before | 9.5 (105) / 8.2 | 14.6 (69) / 11.6, worst frame 26.6 | 7.8 (128) / 6.6 | 7.4 (135) / 6.3 |
| 5120 x 1440 after | 6.4 (156) / 6.1 | 8.3 (120) / 7.5, worst frame 9.5 | 5.9 (170) / 5.4 | 6.1 (165) / 5.7 |
| 2560 x 1440 without `--reimagined` | 3.3 ... 3.7 (270 ... 300) / 2.3 | 3.0 ... 3.3 (300 ... 330) / 2.4 | 3.0 ... 3.3 (300 ... 330) / 2.3 | 3.3 (300) / 2.4 |
| 2560 x 1440 before | 7.6 (132) / 6.2 | 9.7 (103) / 7.6, worst frame 18.1 | 4.2 (240) / 3.6 | 4.2 (240) / 3.7 |
| 2560 x 1440 after | 3.8 (264) / 3.5 | 4.8 (210) / 4.2 | 3.5 (285) / 3.2 | 3.7 (270) / 3.3 |

What each part costs (GPU ms of the main viewport at 5120 x 1440; "car probe": whole frame ms, it is drawn outside
the viewport; parts overlap, they do not add up):

| part | start 150 km/h, before | after | promenade standing, before | after | what was done |
|---|---|---|---|---|---|
| roadside props (plants, lamps, signs) | 4.2 (10.7 million triangles, 7.7 of them in the shadow splits) | 1.2 (0.7) | 0.2 | 0.2 | plants' shadows from their cards; coarser model for the middle distance; nearer cards |
| MSAA 4x | 3.6 | 2.2 | 1.8 | 1.6 | nothing (panel "Anti-aliasing"); cheaper because less is drawn |
| car probe ("Reflect scenery"), frame ms | 3.7 | 0.8 | 1.1 | 0.3 | grass and the slopes' bush and rock models are not drawn into it (`ReimaginedMaterial.DETAIL_LAYER`) |
| track shading (the Reimagined terrain shader against one plain material) | 2.5 | 1.0 | 2.0 | 1.1 | sides of the three-sided projection that do not count are not read |
| sun shadows | 2.1 | 1.0 | 1.0 | 0.9 | (the plants' part) |
| bushes and rocks on the slopes | 1.7 | 0.9 | 0.5 | 0.5 | models per 16 m square instead of per chunk, no model shadows |
| grass | 0.1 (+ 1.5 ms of frame time in hitches) | 0.7 | 0.1 | 0.5 | six times the blades near the camera for 0.5 ms; no hitches |
| distant landscape | 0.3 | 0.2 | 0.2 | 0.2 | fewer far trees |
| SSAO, road reflections, bloom, speed blur, sun glare | 1.1, 0.2, 0.4, 0.4, 0.1 | 0.2, 0.3, 0.4, 0.3, 0 | 0.2, 0.3, 0.4, 0, 0 | 0.2, 0.3, 0.4, 0, 0 | nothing |
| rails, sea | 0.2, 0.8 (noise: 0.1 standing) | 0.1, 0.1 | 0.2, 0.1 | 0.2, 0.1 | nothing |

What is left at the start at 150 km/h (7.5 ms GPU against 3.3 without the look): MSAA 2.2, the props 1.2 (the
nearest trees' leaves, pixel work), sun shadows 1.0, the terrain shader 1.0, the slopes' bushes 0.9, the grass 0.7.
Levers for weaker machines, all in the panel: "Anti-aliasing" (2x / off), "Grass density", "Plant detail
distance", "Render scale". Not measured: the cockpit view with its mirror, the variants, other tracks (only CL1
has the look).

What keeps the game's texture: everything not in the table (on CL1: of
the props the boards, the boat and the buildings, and every animated or
glowing sprite; the painted bushes and trees at the edge only with `--noforest`), and whatever the table
says, every emissive painted light (`data/lights/emissive_<T>.json`) and every cut-out texture (alpha).

What it does not touch: meshes, material names, the virtual road, `TrackSurfaces` (it reads the glb file, not the
scene), so grip, skid marks, dust and sound are the same either way; `verify/reimagined_surfaces.gd` checks that.

| knob | where | default | effect |
|---|---|---|---|
| `--reimagined`, panel "Reimagined track (experimental, CL1)" | `ReimaginedMaterial.enabled`, `add_control` | off | the whole look; reloads the track |
| class table | `data/reimagined/sets.json` "classes": `set`, `tile` (m per repeat), `mean` (linear mean of the albedo map), `triplanar`, `normal` | per class | which files, how big, how projected, how bumpy |
| track table | `data/reimagined/<T>.json` "materials": `class`, `b` + `mask` [mode, lo, hi], `tint`, `tint_lod`, `color`, `lines`, `wear` | per texture | what a game texture becomes |
| paint colours | `data/reimagined/sets.json` "paint" | white 0.86 / 0.86 / 0.83, yellow 0.85 / 0.66 / 0.10 (sRGB) | the lines' colours |
| "Original ↔ photo", `--reimaginedmix=<k>` | `ReimaginedMaterial.photo`, `PHOTO_DEFAULT`, `set_photo` | 0.2 | 0 = the game's texture + the set's detail, normal, roughness; 1 = the set's picture; applied at once |
| "Upscaled textures (if built)", `--noupscale` | `ReimaginedMaterial.upscaled`, `upscale_textures` | on | show `gamedata/tracks/<T>/upscale/` where it exists; reloads the track |
| `DETAIL_K`, `DETAIL_K_UP` | `reimagined_material.gd` | 2.0, 1.2 | original side: × the set's fine brightness detail on the game texel (`_UP`: on an upscaled texture) |
| `SHARPEN`, `SHARPEN_UP` | | 0.6, 0 | original side: unsharp mask on the magnified game texture; 0 = plain bilinear |
| `ORIG_BUMP` | | 0.015 | original side: relief from the game texture's brightness (m per unit) |
| `TINT_DEFAULT` | | 0.8 | photo side: 0 = the photo's own colour, 1 = the game texture's |
| `TINT_LOD` | | 3.5 | mip of the game texture the tint reads: lower = the game's pattern shows more (and its pixels) |
| `NORMAL_K` | | 1.6 | × the normal maps |
| `MACRO_K` | | 0.14 | photo side: brightness variation over some 10 m |
| `SKY_REFLECT` | | 0.08 | `SPECULAR`: sky mirrored by the ground; 0 = none (as the game textures); 0.3 looked pale |
| `SUN_SPEC` | | 0.5 | × the highlight of the sun and the pool lights (road strips: × the panel's "Road gloss") |
| `PAINT_ROUGHNESS` | | 0.55 | roughness of the painted lines |
| `SKY_EXPOSURE`, track "sky" `exposure` | | 1.0 | × the HDRI |
| `SKY_KNEE` | | 0.7 | where the HDRI's roll-off towards 1 starts |
| "Look variant", `--lookvar=<name>` | `ReimaginedMaterial.look_var`, `begin_track`; `data/reimagined/<T>.json` "look" | CL1: `pch` | sky, light, colour and sea as one set ("Look variants" above); reloads the track |
| props table | `data/reimagined/<T>.json` "props": `model` (+ `height_k`) or `sign` ("diamond" / "rect", `back_view`, `face`), `range` m; `data/reimagined/sets.json` "models": `file`, `centre`, `sink` | per sprite | which sprite becomes which model / a 3D sign |
| `RANGE_DEFAULT`, `RANGE_MARGIN` | `reimagined_props.gd` | 300 m, 15 m | built object within, sprite beyond; the fade's length |
| "Plant detail distance", `--lod=<k>` | `ReimaginedProps.lod_k` | 4.25 (0.5 ... 6) | × every model's `near` and `lod_from`; reloads the track. 1 halves the plants' flicker under FSR 2 ("Octahedral impostors": the table) |
| "Plant shadows from the models", `--plantshadows=full` | `ReimaginedProps.shadows_full` | off | near plants' sun shadows from the model instead of the card; reloads the track |
| `"thin"` | `data/reimagined/<T>.json` "props", per sprite | CL1 umbrella tree 0.35 | share of the sprite's plants left out (only beyond the road's walls) |
| `FADE` | `reimagined_props.gd` | 15 % of the distance, at least 8 m | length of the dissolve between two levels of a plant |
| `--crown=<far>`, `--crownnear=<near>` | `ReimaginedProps.crown_far`, `crown_near`; `CROWN_DIST`, `CROWN_CENTRE`; sets.json "models": `crown` | 0.85, 0.5; 10 ... 50 m; 0.1 | blend of the leaves' normals to the crown's (0 = the leaves' own, as before); the far value is baked into the cards: re-bake after changing it |
| `--noleafmips` | `ReimaginedProps.leaf_mips`, `LEAF_MIP_MAX`, `props/leaf_alpha.json` | mipmaps on, up to level 5 | the plant models' maps read without their mip levels, the leaves' threshold 0.4 x the cutoff from mip level 1 ... 4: the state before 2026-12-18 ("Leaf textures with mipmaps") |
| `--noocta`, `--octaparallax=<0..1>` | `ReimaginedProps.octa_on`, `octa_parallax`; sets.json "models": `octa`, `near_min`, `far_fill` | on, 1 | the plants' far cards as the one front picture also where a view atlas is baked; x the atlas cards' depth correction ("Octahedral impostors") |
| `--noleafa2c` | `ReimaginedProps.leaf_a2c` | on | the models' leaves without alpha to coverage (measuring: 0.2 ms of 2.4 at the start, 5120 x 1440) |
| built props | `data/reimagined/<T>.json` "props": `lamp` (`pole_u`, `arm_v`, `head`, `lens`, `banner`), `pole` (`u`, `top_v`, `board`), `parasol` (`foot`, `hub`, `radius`, `lean`, `colors`) | per sprite | uv positions in the sprite's picture the parts are built from |
| `tint`, `near`, `lod`, `lod_from` | `data/reimagined/sets.json` "models" | jacaranda leaves 0.42 / 0.5 / 0.35, bush 0.56 / 0.63 / 0.49 (all leaf tints × 0.7 on 2026-12-17 for more contrast); near: tree 80, palm 120, bush 50, slope bush 55, rocks 60 m; coarser model from: tree 30, bush 20 m | rgb factor on a model's leaves; model within `near` (never nearer than `near_min`: the palm, 240 m), impostor card beyond; the coarser model's file and where it starts |
| `ALPHA_FAR`, `NEAR_DEFAULT`, `IMPOSTOR_K` | `reimagined_props.gd` | 0.2, 60 m, 1.05 | the card's alpha threshold at small mip levels; default near; picture size / model extent |
| `CARD_BIAS` (`--cardbias=<x>`) | `post_fx.gd` | 1 | FSR 2 only: mip levels the plants' cards read their picture coarser (0 = as in the other modes; from 2 on the crowns turn into blobs) |
| `SIGN_THICK`, `SIGN_POST_R`, `METAL` | | 6 mm, 3.5 cm, grey 0.62 | the sign plate, its post, the galvanised steel |
| `POST_COLOR`, `POST_SIDES` | | grey 0.56, 10 | the sign posts and the boards' backs |
| plant presets | `tools/make_reimagined_props.py` `PRESETS`, `palm()` | | how much of a plant is kept; the palm's shape |
| sky table | `data/reimagined/sets.json` "skies": `file`, `sun_u`, `sun_elev`, `horizon` | | the sun's place in the picture, the haze colour |
| "Distant landscape" (tab Reimagined), `--nohorizon` | `ReimaginedHorizon.enabled`, table "horizon" | on | the land beyond the track's terrain (above); reloads the track |
| `HAZE_K`, table `haze` | `reimagined_horizon.gd`, `SceneLight.haze_far` | 0.3 | × the track's own haze density while the landscape shows (1 = the scene's haze as without it) |
| `--nohorizoncache` | `ReimaginedHorizon.cache` | cache on | build the landscape on every load |
| table "trees": `per_km2`, `behind_walls` | `data/reimagined/<T>.json` "horizon" | CL1: 1100, 1 | far tree cards per km² of wood; per 6 m right behind a painted tree wall that is still drawn (`WALL_TREES` 3 without) |
| `--noforest` | `ReimaginedForest.enabled` | on | the painted tree walls stay, no forest ("Forest" above) |
| table "forest": `density` | `data/reimagined/<T>.json` | CL1: 1 | x the forest's plants per m² (spacings / √density); the other entries: "Forest" above |
| `TRI_MIN` | `reimagined_material.gd` `SHADER` | 0.03 | a side of the three-sided projection that would count less is not read |
| `--perf`, `--perfsize=`, `--perfframes=` | `perf_probe.gd` | | the render cost probe ("Cost" below) |

Known limits of the prototype: the terrain is still the game's coarse, flat-shaded mesh, so the materials end at
hard polygon edges; the remaining sprites (buildings, boards) stand out against the new
ground; the plants do not move in the wind; the sea has no waves breaking and no depth (a level plane);
the texture variants T / R keep the day HDRI and the same sets (only tint and mask follow the variant's textures);
ambient and sun colour are the scene's, not the HDRI's; the mirror shows the same materials, untested (it has no
road reflections, as without the look); two-layer triplanar materials read up to 20 textures per pixel.

## Car model

`car_mesh.gd` builds the game's high-poly model of the selected car (`<CAR>.CFM`, read by our own
`toolkit/nfsse/cfm.py`; format in toolkit/docs/FORMATS.md "Car models", the game's use in toolkit/docs/EXE.md "Car model") at run time;
a car change loads its model. From the data and the EXE:

- Scale 1/128 m per model unit (the game's box loader `0x65160` shifts the units `<< 9` into world 16.16):
  the Viper is 1.92 m wide (= PBS width) and 4.52 m long (PBS 4.45). Game axes x right, y up, z forward; x is
  negated like the TRI data. The model's origin is the car's origin on the road (the tyres reach 2.3 cm below
  it), placed with the body's transform as before (heading, pitch, roll, height).
- Textures: in the game unshaded (their shading is painted in, the game draws them unlit; NFSSE Reloaded lights
  them per material, see "Car materials" below, switchable back to the game's look), `!PAL` palette, index 255 by
  alpha scissor; backfaces culled, two-sided polygons twice. Sampled clamped, not wrapped: many models put the
  car's centre line on a texture edge (both mirrored halves of roof / hood map to v = 0 or u = 1, F512TR `J001`,
  MRX7 `topv`); wrapping let the bilinear / mip filter blend in the opposite edge, a line down the middle of the car
  (fixed 2026-12-07). The game's uvs stay within 0 ... 1 (except two vertices of the non-drivable MF512M / MP911T).
- Tail lights: the pixels of palette index 254 get the car type's colour from the EXE's table, the lit one while
  the brake pedal is above 10 (`0x66921`), as in the game.
- Wheels: four nodes on the tyre quads' axles (labels `lt_frnt` ...); all of them roll, the front ones steer (see
  below). What is drawn there is modernised (below); the game draws two flat discs per wheel over the body.
- Body lean (`0x66dd9`): the game draws the whole model, wheels included, with pitch + lean `+0x369` and roll + ¾ of
  lean `+0x365` (`car.lean_*`, 30 Hz steps, not interpolated); braking dips the nose, a left turn rolls it to the
  right. Read from the code, the signs follow NFSSE Reloaded's convention (game angles negated); not compared with the
  game. Here that pose drives the suspension below (modernisation).

Not as in the game (modernisation, see toolkit/docs/EXE.md "Car model" for what the game does):

- No level of detail: the high-poly model is drawn at every distance. The game switches to a low-poly model of
  4 ... 6 polygons when the car is more than 50 m in front of the camera (`0x66d08`; never for car slot 2, the police)
  and draws no car beyond 180 m. The high-poly models have at most 86 polygons (plus our 3D wheels), so the switch
  would only cost looks. The asset build leaves the low-poly models out (`cfm.py --no-low`).
- Steered front wheels: NFSSE Reloaded deliberately turns both front wheels in every view by the angle the physics
  gives the front axle (`car.steer_eff`, `0x40e05`: incl. × 1.5 slowly, the speed term and "Fix steering
  overflow"; keys held: 40.5 units = 57° standing, 26.8 = 38° at 140 km/h), drawn at most 35° (a real car's lock), about the kingpin. The game
  turns only the wheel on the camera's side, none while the camera is within 14° of the car's axis, by steering
  `+0x18` / 32 × the morph's own turn (`0x6634c`, Viper 26.6° / 29.1°: 22° at the keyboard's 27 units), blending
  the morph's vertices. Here they turn about a kingpin halfway into the 3D tyre's width (below).
- Rolling wheels: the game swaps four tyre pictures by speed (standing, two alternating, blurred above
  30 m/s). Here the standing picture `tire1` turns for real, angle += v / r × dt with r = the drawn tyre's radius
  (half the tyre quad's height, `roll_radius` in the export: Viper 45 units = 0.35 m; the physics keeps PBS `0x60`,
  0.28 m). v = road speed `+0x68` for free wheels, the engine's road speed `+0x6c` for the driven axle (higher while
  the wheels spin), 0 while the axle locks (`0x3f56c`, `car.locked_f/r`); in the air the wheels keep turning. While
  the turn per drawn frame goes from 20° to 40° (wagon-wheel effect from 60° for three spokes, 36° for five) the
  picture fades into the blurred `tire4`: at 60 fps and r = 0.35 m from 27 to 53 km/h. Visual only.
- Not drawn: the police lights (palette 250 ... 253; the export keeps them as `<shape>_cop.png` masks), the engine
  smoke point. The game's far limit (no car beyond 180 m depth) is left to Godot's culling.
- The F512TR's tail strip has a texture slot `red` without a picture; drawn flat in its tail light colour
  (assumed).
- 3D tyres instead of the game's two flat discs (the tyre quad with the rim picture and the dark `circ` disc
  further in, both not drawn): a 32-sided cylinder of the drawn radius (`roll_radius`). Outer face = the tyre
  picture with the quad's own (y, z) → uv mapping, inner face the same picture × 0.45 (mirrored, as seen from
  inside), tread in the picture's rubber colour (mean of its outer ring) with fine grooves and a little shading by
  the normal; transparent picture pixels inside the disc show that rubber colour. Outer face where the game's
  quad is. Width = the real car's stock tyre section width of the time, front / rear (`TYRE_WIDTH`, e.g. Viper
  0.275 / 0.335 m, NSX 0.205 / 0.225), 0.24 m for other cars; the `circ` discs (0.24 ... 0.41 m inboard) follow
  the same front/rear proportions but are too deep for most cars. The front wheels turn about a kingpin halfway
  into the tyre's width. Per car the outer face may sit inboard of the quad (`TYRE_INSET`): only the MRX7 (front
  1.2 cm, rear 3.5 cm), whose quads sit at the body box's widest x while its flanks curve inward at wheel height
  (body side above the tyres 112 ... 114 units rear, tyre quad 117); the whole wheel moves (pivot, travel, well depth,
  skid marks), the well's outer end stays at the body side.
- The game's `shad` strips (a vertical quad across the car at each axle, axle height to the road, opaque in its
  outer quarters: the flat tyres' width seen end-on) are not drawn on a model with 3D tyres; inboard of the wells
  they hung below the body as dark blocks next to the tyres (seen from behind at a low camera).
- Wheel arches and wells instead of the game's "tyres always over the body" (render group `outside`): the body
  sides run flat through the wheels with the arch only painted dark. Per wheel a tube along x is cut out of the
  body by its shader (every body pixel inside it is discarded: the side panel, the underside) and
  closed by a dark liner (faces visible from inside only), so the tyre sits in real depth with plain depth
  testing. Tube cross-section: within r + 4 cm of the wheel centre along the car, up to the circle of that radius
  but at most 1.2 cm below the body's lowest upward-facing surface above it (vertical rays through the body
  triangles, 24 points along × 8 across the tube), front and rear wall down to the body's underside there (rays
  down). The tube runs from the body side inboard as deep as the tyre reaches at 35° lock + 4 cm; the liner's
  outer edge follows the body side (horizontal rays). Derived from the geometry, not from the painted arch
  (black cars, dark windows). The tyre quads reach the fender top (Viper: tyre top 87 units, fender edge 85 ...
  90), so a sliver of tyre shows above the fender line at some angles, as in the game.
- Suspension (visual pseudo-sim): the wheels stay on the road; only the sprung part (body and well liners, so the
  arch cut-out moves with the body) pitches and rolls, about the wheel centres' mean height halfway between the
  axles. The game's lean (above) is the target of a damped spring per axis (pitch, roll), stepped exactly per
  drawn frame: 1.7 Hz, damping ratio 0.55 (about 13 % overshoot, a small rebound after braking). The body is
  raised 1.75 cm (the game's tyres touch the fenders: no room to compress otherwise). Per wheel the body above the
  tyre top may come down by 1.75 cm + the measured gap between tyre and body (vertical rays; the smaller side of
  the axle; Viper front 3.2 cm, MRX7 7 ... 8 cm, most others 0) and rise by 5 cm; beyond that the pose is scaled
  back (bump stop). In practice about 0.8° pitch (Viper braking 1.6°, its front gap) and 0.8 ... 1° roll; the game's targets reach 1.6 ... 2.3° braking,
  1.5° accelerating, 3.5° roll. Trace:
  `verify/suspension.gd` (prints, no check).
- Heave (visual pseudo-sim, car_mesh.gd `HEAVE_HZ`): the body's height relative to the wheels is a damped spring of
  its own (1.8 Hz, damping ratio 0.4). The body stays where the physics puts it. Above the road plane (drawn
  clearance > 5 mm, `car.render_clearance()`) the target is 4 cm of droop: the wheels hang down below the body (the
  tyre top stays inside the arch), never below the road, so on the way down the tyres touch first and the body
  closes the gap. On the road the target is 0 and the wheels stay on it. Landing: the spring's first swing
  compresses by 0.004 × the fastest descent relative to the road since the apex (AL1: small hops 0.3 ... 3 m/s,
  the long jumps 13 ... 14 m/s), then it rebounds; the game's pitch snap on landings after more than 10 ticks
  kicks the pitch spring by 0.3 × the snap (nose first: front deeper). Travel per wheel holds for heave, pitch and
  roll together: the pose is limited first, the heave gets what is left (bump stop), so the acceleration squat
  already uses most of the rear's 1.75 cm on a full-throttle landing. The game's bounce after long jumps lifts the
  car again one frame after the touchdown, so most of that compression happens in the air. Trace:
  `verify/heave.gd` (AL1 jumps, prints, no check).

### Car materials (lit car, reflections)

Not in the game (modernisation). The game draws the car unlit; NFSSE Reloaded lights it like the track (sun,
sun shadows of the track and of the car itself, ambient, tunnel light) and gives each part of it its own material.

- Material maps: the models are split only by texture, and paint, windows, black trim and lamps are painted into
  the same pictures, so `data/materials/<CAR>.json` (in the repository: no game pixels, only class letters and UV
  shapes) gives every texel a class: paint, glass, trim (black plastic, grilles, underside), chrome (chrome,
  headlights), rubber, light (lamp lenses). Format: toolkit/docs/FORMATS.md "Car material maps". At load each
  texture's entry is rasterised into a class-id texture of the texture's size (nearest), or, where
  `data/materials/fine/<CAR>.json` has a fine map made from exactly that raster, the fine one (below). Written by
  `python3 toolkit/nfsse/car_materials.py suggest --no-low gamedata/cars/model/<CAR> data/materials/<CAR>.json` (colour heuristic: near
  black = trim, grey = glass (darker grey = trim), bright grey = chrome, saturated red/orange/yellow away from the
  paint colour and the tail-light texels = light, the rest paint; white, silver and black cars by the grey value of
  the paint) and corrected by hand: `regions` (rectangles or polygons in UV or, with `"px": true`, in texels) are
  painted over the heuristic grid; the grid letters can be edited too. `car_materials.py preview` writes the
  textures with the classes tinted in, `check` validates a map.
  State: F512TR and DVIPER hand-corrected (windscreens, side and rear windows, headlights, exhausts, vents,
  number plates); ANSX, CZR1, LDIABL, P911 rebuilt paint-first (the artists shaded
  the lower body darker, which the heuristic took for trim or glass): the grid keeps only the heuristic's lights,
  everything else is paint, and regions on the model's own quads carve out windows (glass), intakes, grilles,
  number plates and the Diablo's engine-cover louvres (trim), headlights / exhausts (chrome) and lamp lenses
  (light); TRAFFC, TSUPRA are the heuristic's
  proposal, not checked by hand; MRX7 too, except glass regions for the rear window and windscreen
  (the heuristic read their dark middles as trim, which split the rear window into three parts). A car without a map
  is drawn as paint everywhere (lit, with the paint values).
- Fine class maps (2026-12-18; TODO "Car material maps in a higher resolution"): one class per game texel made
  every paint / trim / glass / chrome border a texel stair-step in gloss and reflection. `data/materials/fine/<CAR>.json`
  (`python toolkit/nfsse/car_materials.py fine --no-low gamedata/cars/model/<CAR> data/materials/<CAR>.json
  data/materials/fine/<CAR>.json`, format and method in FORMATS.md) holds, per texture of more than one class, the classes at
  4 × the picture's size with smooth borders (the grid's class masks upsampled and smoothed, pulled towards the
  picture's colour edges; regions rasterised as vectors; every texel keeps its class, the shares per texture within
  0.5 %). `CarMesh.class_texture` uploads it with a mip chain of nearest-picked ids (a mean of ids would be another
  class); `BODY_LIT_SHADER` `cls_fetch` takes the 2 × 2 class texels around the pixel at the level of its footprint
  and blends the classes' values bilinearly (a quarter of a picture texel wide; the roughness is the largest
  weight's: a blend of smooth paint and rough trim drew a bright sun line along the borders), the paint floor by the
  paint's weight, the lamp glow's class is the largest weight's. Each fine map entry carries the MD5 of the raster it
  was made from: after an edit with the material map editor that texture falls back to its normal raster (and
  `verify/car_materials.gd` fails) until `fine` is run again. All cars (9 maps, 92 KB). What stays: the pictures'
  own pixels (a black window frame painted in steps still shows its steps in the albedo; only the gloss change at
  the border is smooth now).
- Material map editor (a tool, `tools/material_editor.tscn`, started with
  `godot --path . res://tools/material_editor.tscn -- --car=DVIPER`): paints the classes by hand on the texture (brush,
  rectangle, flood fill, eyedropper; keys 1 ... 6 for the classes, undo / redo) next to the car drawn with the same
  `CarMesh` materials, lit by the game's `SceneLight` sun and ambient under a plain sky; every stroke re-uploads that
  texture's class texture (`CarMesh.mat_keys`), and Shift+click on the car paints at the hit texel. "Highlight
  texture" (H, `--highlight`) hatches the car's surfaces that use the shown texture in green (a `next_pass` on
  those materials only; display only, combinable with the class tint T). Two sliders turn the editor's sun (azimuth
  0 ... 360°, elevation 5 ... 90°, `--sunaz=` / `--sunel=`; "Reset sun" = the default `SUN_ROTATION_DEG`) to check
  shading and shadows from other angles; this is the preview only. The 2D view shows
  exactly what `class_image` rasterises. Saving (Ctrl+S) bakes every edited texture into one full-resolution `grid` at
  the texture's size (its `regions` are dropped, `default` = its most frequent class); untouched textures and the
  top-level keys stay byte for byte, `source` gets " + editor" once, the result is checked against the editor's
  classes before it is written, and the old file goes to `data/materials/<CAR>.json.bak` (git-ignored) before the first
  save of a session. Code: `tools/material_editor.gd` (UI), `tools/material_map_edit.gd` (load, bake, save; the
  only change in `car_mesh.gd` is the key -> material table `mat_keys`). `--selftest` runs scripted edits headless.
- Shaders: `BODY_LIT_SHADER` / `TYRE_LIT_SHADER` use Godot's standard lighting (sun, its shadows with the
  soft-shadow and shadow-distance settings, ambient, environment radiance), so a level, sunlit surface shows the
  texture's own colour (sun × sin(elevation) + ambient ≈ 1, as on the track) and faces turned away from the sun
  the ambient only. The model has no normals: per corner the area-weighted mean of the face normals at that
  position within 40° (`CREASE_DEG`). No self-shadow acne with the sun's biases (roof, rear deck, wings checked).
  Wheel wells, tyre blur, grooves and the brake lights work as before; lit brake-light texels glow (since 2026-12-06
  `LAMP_GLSL` with the car lights' tail / brake values instead of `TAIL_GLOW` 0.6, section "Car lights"), so they
  stay red in a shadow.
- Per class (`MAT_PARAMS`): paint = a smooth base (roughness 0) whose reflection is the clear coat (strength 1;
  details below); glass = smooth, Fresnel reflection; trim and rubber = matt; chrome = metallic (reflection tinted
  by the texture); light = smooth plastic. Tyres: rubber matt, the rim's light grey texels a little metallic.
- Clear coat (paint; rebuilt 2026-12-16 after the model of modern racing games): base coat = the paint colour
  (diffuse) with metallic flakes, on top a clear coat = a dielectric with Schlick Fresnel, F0 `COAT_F0` 0.04: 4 %
  head-on, a near mirror at grazing angles, almost sharp ("Paint roughness", default 0.03, the owner's choice of 2026-12-27; 0.15 for some hours before that looked matt and spread the sun's glint into a large milky spot). Not Godot's CLEARCOAT (it reflects
  only the sky cubemap, is replaced inside the "Reflect scenery" probe by the probe's result, Godot 4.5
  `scene_forward_clustered.glsl`, and has no strength of its own). The coat rides on the paint's own specular path,
  which Godot feeds with the probe (the scenery: trees, signs, rock walls, tunnel walls, and the sky behind them)
  or, with "Reflect scenery" off, with the sky's radiance cubemap. Godot's reflectance there is f0 + (f90 − f0) ×
  the environment BRDF's Fresnel part with f90 = clamp(50 f0); the shader sets f0 = 0.04 × "Coat reflection" ×
  coat × reflection strength (SPECULAR = √(f0 / 0.16)): at 1 exactly Schlick 0.04 ... 1; the default 3 (F0 0.12)
  is art-directed, and so is "Coat limit" (a soft knee on bright sky and scenery, 0.05 by default; "Probe at maximum" below,
  docs/LIGHTING.md 1.4).
  The base colour × (1 − that reflectance). Until 2026-12-16 the coat was damped (f0 0.007, f90 0.35, `COAT_SKY_GAIN` 0.35 / 50) because a
  sunlit white surface and the LDR sky picture are both about 1.0; until 2026-12-27 that strength (0.175 in the new units) was
  kept in tunnels and "dark" scenes. Now the coat is the same everywhere ("The same paint in every scene" below).
  Plus a sun glint: the sun's image in the same coat around the sun's mirror direction, a gaussian core
  of `COAT_SUN_SIZE` (0.022 rad) plus a faint wide halo (see "Sun glint, two lobes" below; wider and dimmer with
  "Paint roughness"), radiance `COAT_SUN_RADIANCE` (160) × the coat's Schlick Fresnel at v·h capped at 0.25 × the
  sun's brightness capped at 1.5, through a soft knee (`COAT_SUN_GLINT_KNEE`, 11 towards 30), in the sun's colour,
  × "Sun glint" (docs/LIGHTING.md 1.4; part D had one lobe of 100 at 0.06 rad without caps: a blown blot at a low
  sun); the other sun highlights on the car (glass, chrome, trim, lenses, tyres) are capped and knee'd terms
  (`COAT_SUN_KNEE`, 1.5 towards 4) instead of Godot's light specular (`specular_disabled`, `SUN_SPEC_GLSL`); faded
  out on faces turned from the sun, and all of them gone in the sun's shadow (see "Sun highlights in the shade"
  below). Metallic flakes (`FLAKES_DEFAULT` 0.3): fine glitter around the sun's reflection under the coat (see "Metallic
  flakes, fine glitter" below); without the metallic base coat also a wide sun lobe (`FLAKE_SIZE` 0.35 rad) in the paint's
  colour. Probe resolution: Godot renders
  a probe in `UPDATE_ALWAYS` only with a reflection atlas of 256 px (a larger atlas prints "ReflectionProbes set to
  UPDATE_ALWAYS must have an atlas size of 256"), so the probe stays at Godot's default 256; the sharpness of the
  reflection is limited by the model's smoothed normals more than by the probe. With the probe off
  the coat reflects the cubemap's colour below the horizon picture (its bottom colour, the sea on the coast
  tracks) at grazing angles on the lower sides; the probe shows the real ground.
- Probe at maximum (2026-12-27, the owner's decision): the paint mirrors the "Reflect scenery" probe at `COAT_SKY_GAIN` 3 and
  nothing painted, with `COAT_KNEE` 0.05 (before: 1.15 and 0.12). The two painted sky terms it had on top until then ("Sky in coat",
  "Horizon in coat") were removed: they drew the horizon picture, which knows no trees or hills, about four times as strong on the
  bonnet as all real scenery in the reflection (AL2 seg 387), and the car looked like chrome.
  - The coat limit 0.05 (the owner's decision, 2026-12-27) holds down bright skies and clouds (CY1). Paint only: glass and
    lenses are not limited.
  - The limit's estimate and the opponents' less blue sky (`sky_swap`) read the horizon picture as soft as the paint mirrors
    (`env_est_soft`, `ENV_SOFT` 1.5 rad per roughness: 12 directions, in the picture's mip levels). Read sharp, the picture's
    hills and clouds stood in the paint although its reflection was soft (ZR1, CY1 seg 60). At roughness 0 as before.
  - Cars without a probe of their own (opponents) mirror the player's within its box (`PROBE_SIZE`), outside it the sky alone.
    In the box they show the real trees and hills as the player's car does; outside it, where the sky is blue, `sky_swap`
    ("Metallic base coat" below) draws most of what they mirror above the horizon from the sky picture, through trees and hills.
  - Glass and lamp lenses follow the same day (the owner's decision): their painted sky (`MAT_LOOK` "sky") was removed, and
    glass mirrors the probe at F0 0.10 (specular 0.79; before 0.058). A pane's two surfaces give about 0.08, the paint has 0.12.
    The painted sky drew the white streaks along the window edges and lit the glass in deep shade. ZR1, mean / p99 brightness of the
    glass (of 255): AL2 seg 387 51 / 133 -> 23 / 58, CY1 seg 60 79 / 119 -> 87 / 119, AL1 seg 925 (shade) 34 / 112 -> 8 / 22.
  - The numbers in the points below were measured with the painted sky still in paint and glass.
- What the paint reflects in Reimagined (checked 2026-12-18 with the inspection camera, CL1 `pch`, by tinting
  one source at a time and looking at close-ups of bonnet, door and boot). Godot's specular path (the coat's F0, the
  base's specular, glass, chrome) reflects the "Reflect scenery" probe and, outside it or with the probe off, the
  radiance cubemap; both hold the Reimagined HDRI sky (`reimagined_material.gd` `SKY_SHADER`, grading and hero zenith
  included): the HDRI tinted magenta turned the whole paint magenta, clouds and all. The probe renders the scenery
  within `PROBE_MAX_DISTANCE` (250 m), the Reimagined sea and landscape included where they are that near (tinted red:
  red bands on the side and the rear pillar towards the sea), and the sky beyond; the small things of
  `ReimaginedMaterial.DETAIL_LAYER` (grass, scatter) not. But the painted sky (removed since) and the
  "Coat limit"'s estimate of the reflected radiance still mapped the game's horizon picture, which Reimagined
  does not draw (`CarMesh.sky_material` was set by `_set_horizon` and never replaced): the picture tinted green
  showed green on bonnet, wing and door (up to 20 ... 36 of 255), and the knee measured the darker picture instead of
  the HDRI. Fix: with the HDRI sky `main.gd` hands its material to `CarMesh.sky_material`; the body shader's
  `hdri_sky` samples the panorama exactly as `SKY_SHADER` (grade, exposure, contrast, the HDRI sun's cap, the deeper
  zenith blue, roll-off; not the drawn sun disc, the sun glint is the coat's sun), `sky_top` is the HDRI's zenith
  blue (`ReimaginedMaterial.sky_zenith_color`: the median of samples at 50 ... 80° elevation away from the HDRI's sun, now for
  the metallic base's surroundings), `sky_horizon` its horizon (`haze_auto_color`); below the horizon the knee's estimate is
  the HDRI's horizon × `SKY_GROUND_EST` (0.4; the probe shows road and ground there). The green test shows nothing on
  the paint afterwards. The HDRI's sun is turned before the coats read it (signal order in `main.gd`), and the sun
  glare reads a painted sun row only from the horizon picture. Side effect: the knee now sees the brighter HDRI
  (zenith luminance about 0.2 linear instead of the picture's 0.09), so at the default 0.12 the coat's reflection on
  CL1 Reimagined is weaker than before (bonnet, mean red channel of the paint 5.5 instead of 10.8; `--coatknee` 0.25 ...
  0.3 gives the old strength, 0 = 16). Classic look: pixel-identical (`--aa=msaa4`, bonnet and door close-ups).
  Hence Reimagined's knee is 0.3 since 2026-12-18 (the owner, after the paint review): the clouds are back
  in bonnet and roof. That 0.3 was first set for both looks (9aaece7), and the classic look's roof and boot then
  mirrored the horizon picture's clouds at near full strength (AL1 seg 20, chase cam). Since the coat fix the knob
  is normalised per sky source: "Coat limit" is in units of the horizon picture (default `COAT_KNEE` 0.05, before 2026-12-27 0.12, the
  owner's classic tuning), and with the HDRI sky the shader's knee is × `COAT_KNEE_HDRI` 2.5 (= 0.125,
  `CarMesh.coat_knee_level()`): the HDRI as drawn is about 2 ... 2.5 × as bright as the pictures. Per sky source,
  not per track: the knee exists to hold CY1's pale bright sky down against AL1 / CL1's deep blue ones, and a
  per-track normalisation to each sky's own brightness would undo that.
- Light balance (2026-12-18, after the paint review `workspaces/paint-review/review.md`): the game's car textures carry
  the artist's own shading (doors, sills and lower bumpers 2 ... 4 × darker than the roof, for the unlit game), so
  under the flat ambient alone the faces turned from the sun fell to near black and dark paints (P911, CZR1, LDIABL)
  became silhouettes. Two changes: "Car fill light" (`CAR_FILL` 1.5, `--carfill=<k>`, 0 ... 2) adds the scene's
  ambient (colour × energy, `CarMesh.sky.amb` from `SceneLight.car_sun`) once more on side and down-facing faces
  (`FILL_SHAPE`: none above a normal y of 0.7, full below -0.3) that the sun does not light (`FILL_SUN`: faded out
  by N·L 0 ... 0.4), as emission on the albedo; and the paint value floor (`PAINT_FLOOR`
  0.02, 0.01 since "Dark paints" below): a paint texel's largest channel (linear) m becomes √(m² + 0.02²), the hue kept, so the black Diablo is a dark
  grey and every paint above about 0.06 is unchanged. The fill is there in scenes with a sun (`CarMesh.sunny()`: day and evening) and fades with the
  daylight in tunnels; night and overcast scenes get none. The floor is the paint's colour and applies everywhere. Both looks.
- Dark paints (2026-12-18, the owner: a black Diablo 10 ... 20 m ahead on CL1 Reimagined, seg 1300, read as a uniform
  silver-grey "mirror blob", no dark paint and no form). Found with flag-only shots (inspection camera at 12 ... 15 m,
  each term switched off alone, the linear difference × 8): the coat on Godot's path (probe and sky) varies with the
  shape (sky on the roof, the sunlit hill on the deck, road on the sides); a painted road and sky at grazing angles (removed
  since, "Probe at maximum" above) was a flat grey over the rear and side faces, on top of the probe, which already shows the real
  road there; and the paint value floor 0.02 lifted the Diablo's
  and the Corvette's sides (median 0.009 linear) to about 0.022 and flattened their painted shading (0.005 ... 0.03)
  into 0.02 ... 0.036. Car fill light and the flakes add little there. Fix: `PAINT_FLOOR` 0.01 (0.009 -> 0.013; paints above about 0.04 change
  by less than 3 %). The black and dark green bodies are dark again with their shading, the reflections sit on the
  grazing faces (sky on roof and deck, the road on the sides) and glass and body separate. Unchanged by eye: DVIPER bonnet
  (mean difference 0.9 / 255), DVIPER side and chase, F512TR; classic AL1 the rear a little darker. What stays: where the
  probe mirrors bright scenery at grazing angles (CL1 seg 1300: the sunlit yellow hill on the Diablo's rear deck from
  the chase cam) that panel reads in the scenery's colour; that is the probe's real reflection (Schlick at N·V about
  0.3: 20 % of the hill), not a separate term. Shots `workspaces/modern-stabilize/shots/dark_before_*` /
  `dark_after_*`, `dark_compare.png`.
- Sun glint, two lobes (2026-12-18): the single 0.06 rad lobe was a blown-out white disc as large as a headlight. Now
  a core of `COAT_SUN_SIZE` 0.022 rad at `COAT_SUN_RADIANCE` 160 (hotter, about a fifth of the old energy, so the
  bloom stays small) plus a faint wide halo `COAT_SUN_HALO` (0.15 rad, 1.5 % of the core's peak) for the gentle
  falloff; both wider and dimmer with "Paint roughness".
- Sun highlights in the shade (2026-12-27, all cars): the glint's core and halo, the flakes' sheen and sparkle, and the
  highlights of glass, chrome, trim, lenses, rims and rubber follow the sun shadow as drawn, per pixel and with its soft
  edge. Until then they were emission, which knows no shadow: the glint stayed on the bonnet under trees and behind
  hills. `fragment()` still works them out as finished radiance (caps, knees, daylight fade) and hands the sum on in
  `sun_hl`; `light()` (`CAR_LIGHT_GLSL`) adds it to `SPECULAR_LIGHT` × `ATTENUATION`, for the sun its shadow alone.
  Godot adds `SPECULAR_LIGHT` to the pixel as it adds `EMISSION` (not × albedo, metallic or the light's energy), so in
  the sun the picture is unchanged; without shadows and beyond the shadow distance the factor is 1. No texture read
  or pass more. Passing trees switch the glint within one to three frames; the bloom is never stronger than in open sun.
  The water's glitter (`track_water.gd`) is still emission.
- Wheels, glass, lamp lenses, flakes (2026-12-18, the paint review): the wheel picture is desaturated (`RIM_DESAT`
  0.9: the beige tinted the metal's reflection), so its tinted texels count as rim metal too, with `RIM_ROUGHNESS` 0.2
  and `RIM_METALLIC` 0.4 (a sun highlight; at 0.6 the ground's warm tint in the metal's reflection read as beige
  again); tread and sidewall are at least `TYRE_ALBEDO_MIN` 0.06 (dark grey rubber,
  linear) with `RUBBER_ROUGHNESS` 0.7 / `RUBBER_SPECULAR` 0.35 (a faint sheen at grazing angles). Tyre fix (the same
  day, the owner: light grey, plastic-like tyres about as bright as the asphalt, a whitish sidewall sheen, pale rims;
  the tyre picture's rubber colour is used as linear, 0.1 ... 0.2, and the car fill light lifted the down-facing
  sidewall): the rubber is near-black and neutral, its linear luminance clamped to `RUBBER_ALBEDO` 0.02 ... 0.035
  (tread, and the sidewall texels about as dark as the tyre's own rubber; brighter wheel texels keep their value),
  `RUBBER_ROUGHNESS` 0.8 / `RUBBER_SPECULAR` 0.2 (F0 0.6 %: only a faint broad sheen towards grazing), only
  `RUBBER_FILL` 0.15 of the car fill light; the rim fully neutral (`RIM_DESAT` 1) with `RIM_METALLIC` 0.6 /
  `RIM_ROUGHNESS` 0.25 (with the full desaturation the metal stays neutral grey, a real highlight, clear contrast
  to the black tyre). Glass and lamp
  lenses get art-directed values on Godot's path (`MAT_LOOK`: roughness, specular, diffuse): glass 0.06 / 0.79 (F0
  0.10; 0.6 until 2026-12-27) / diffuse 0.5 (the dark interior instead of a lit tint), lenses 0.05 / 0.5 / 1 (smooth like a
  coat). Chrome has roughness 0.03 there since 2026-12-27 (polished, the owner's decision; before 0.3), specular and metallic as
  before. It mirrors as much as its texel is bright, and the cars' chrome texels are dark (0.01 ... 0.04 linear, exhaust
  tips), except TRAFFC's sill strips (0.6). The flakes' sparkle is in the paint's
  hue at full value (30 % white) instead of × the paint colour (on dark paints it was invisible); its strength since
  2026-12-28: "Metallic flakes, fine glitter" below.
  The car fill light reaches the tyres' outer faces too. The same in every scene and in tunnels; the lamp reflections (`LIGHT_GLSL`) and the tunnel look keep the old class and wheel values
  (`MAT_PARAMS`, the old rim mask), so no lamp gets brighter in any class.
- Metallic flakes, fine glitter (2026-12-28, `FLAKE_GLSL`; before: one flake per 4 mm cube of the model, a few coarse,
  angular splinters right at the sun's glint). Sun only, shadowed with the glint (`sun_hl`), so no flake shines in the shade.
  - A flake is a small round mirror in a cell of a grid on the body (projected along the largest axis of the normal, measured
    on the surface, so it stays round on slopes), with its own size, place and tilt from an integer hash. It shines when its normal
    is within about `FLAKE_LOBE` 0.1 rad of the half vector of sun and eye. The tilts are Gaussian (`FLAKE_TILT` 0.13 rad):
    many flakes shine at the sun's reflection, ever fewer around it, none beyond 3.5 × the tilt (there the work is skipped too).
  - Size: `FLAKE_CELL` 1.1 mm is the finest grid, flakes 0.5 ... 1 mm across. They would be smaller than a pixel
    from little more than half a metre, and flicker. So a grid is only used down to about `FLAKE_PIXELS` 2.5 pixels per cell (by
    the longer axis of the pixel's footprint), beyond that the next one, twice as coarse, fades in for it (after Zirr & Kaplanyan 2016,
    "Real-time Rendering of Procedural Multiscale Materials"). A dot of the coarser grid stands for four times as many real
    flakes, whose sparkle averages out; by the statistics it would have half the strength per step, but that left hardly any
    glitter from 2 m on, so it has `FLAKE_FADE` 0.7. Between `FLAKE_FAR` 5 and 12 mm per pixel the glitter ends and nothing is computed
    any more: visible to about 4 m, nothing but the sheen from the chase camera, without a visible step. Two grids lie over each other, the second turned and 1.3 × as coarse.
  - Strength: the paint's hue at full value, 30 % white, × `FLAKE_SPARK` 2.5 × (the paint's largest channel, linear) ^ 0.35.
    One strength for all paints was a grey veil on the black Diablo and invisible on silver.
  - The overall brightness stays: mean luminance of the sunlit fender from 1.2 m +0.5 % (silver NSX) ... +2.8 % (original CZR1),
    black Diablo +1.3 %, unchanged from the chase camera.
  - Solid paints have no flakes (`flake_on`, a uniform per material, 0 instead of 1); the metallic base coat stays. An
    original car is marked by the top-level field `"paint": "solid"` in `data/materials/<CAR>.json` (TSUPRA, DVIPER, LDIABL, F512TR);
    without it the paint is metallic, any other value is a warning and metallic. The fine maps do not depend on it, and the
    material map editor keeps it. GLB cars do not read it, their materials carry their own mark ("Own car models (GLB)").
- Metallic base coat (2026-12-27, every car; "Metallic base", `--metalbase=<k>`, 0 ... 1,
  default 1, 0 = the paint above, unchanged). Why: without its reflections the body was one evenly
  lit colour (plain Lambert under a nearly uniform ambient: bonnet, fenders and sides about equally bright), and the up-facing
  panels mirrored an even, deep blue sky that turned green paint into petrol and the black Diablo into navy. Real
  metallic paint has little diffuse; its flakes reflect in a wide lobe tinted by the paint, bright towards the light, dark at steep
  angles. The layer lies under the clear coat (× 1 − the coat's reflectance):
  - `METAL_DIFFUSE` 0.3 of the paint colour stays diffuse, the rest is the lobe (GGX, `METAL_ROUGHNESS` 0.6, no
    Fresnel). The sun's part is computed in `light()`, so it has the sun's shadows. The surroundings' part is the ambient
    (and the car fill light) the paint gets anyway, spread by direction (`metal_env`: sky overhead, horizon and ground, mean
    luminance 1, so it moves light instead of adding it), × 1 − `METAL_FLOP` 0.35 × (1 − N·V)³. The three
    levels come from the sky's colours (`sky_top`, `sky_horizon`) and a road of `METAL_GROUND_ALBEDO` 0.08 in the
    scene's light, compressed (`METAL_ENV_CONTRAST` 0.6, `METAL_ENV_RANGE` 0.6 ... 2) and neutral (`METAL_ENV_SAT`
    0; the ambient has a colour already). With 0.18 as ground AL1's road was twice as bright as its sky picture and lit the
    car from below. The lobe replaces the flakes' coloured sheen; their glitter up close stays.
  - Dark paints (largest channel below `METAL_FLAKE_RANGE` 0.03 ... 0.15, linear) get `METAL_FLAKE` 0.003 more lobe
    reflectance, 60 % neutral (`METAL_FLAKE_WHITE`), the rest in the paint's hue. It follows the lobe, so it draws the form
    instead of an even grey (0.006 did read as a grey veil on the Diablo), and being the same amount on every
    texel it softens the light and shade painted into the original textures instead of multiplying it.
  - Less blue sky in the reflections of paint, glass, lenses, chrome and rims (glass and rims looked cobalt next to the
    neutral paint). The blue part of the sky (`METAL_SKY`: blueness (b − r) / b from 0.05 to 0.4, so clouds and a hazy
    horizon stay as they are) is replaced to 90 % by the same sky at 30 % saturation × `METAL_SKY_GAIN` 0.85 (at the same
    luminance the film curve shows a grey sky brighter than a blue one). A shader cannot recolour what Godot's path
    mirrors, so the car's "Reflect scenery" probe gets its own sky: `sky_dome`, a box around the probe that only the probe
    renders (`METAL_SKY_LAYER`, above the cameras' 20 layers), drawn at the far plane with the sky's own shader (`dome_code`
    turns its code into a mesh shader, `_update_sky_dome` copies its uniforms 30 times a second). Every class mirrors it at
    its own roughness, and trees, buildings and bridges stay in front of it at full strength (the first version drew the
    sky over them in the paint). With the recolouring off it matches the real sky to 0.2 / 255 (glass and rims, CL1 Reimagined).
  - The setting is the same for every car, so one probe serves the player's car and the opponents within it. Cars that no
    probe reaches (opponents outside its box, `in_dome`, or "Reflect scenery" off) take the blue out in the shader (`sky_swap`) for paint, glass and lenses;
    there scenery above the horizon is weaker. Rims and chrome (both wheel shaders) have `sky_swap_metal`: rough metal
    mirrors a wide, pale mean of the sky (with SDFGI its reflection), so it works with the sky's mean over the whole turn and takes off
    only what is too blue. Inside the player's probe neither does anything: that probe's sky is less blue already.
    The effect is small (AL1, the rim's upper edge, without -> with it: saturation 0.30 -> 0.30 with SDFGI, 0.41 -> 0.40
    without it; visible mainly on the edges that mirror the open sky, without SDFGI): most of the blue on an opponent's rim is the scene's blue
    ambient light on its diffuse share.
  - The same in every scene; track lamps, headlights and tunnels: "The same paint in every scene" below.
  Measured, inspection camera 6 m, strength 0 -> 1. Paint pixels with the largest channel below 8 / 255: LDIABL CL1
  Reimagined seg 100 11.1 -> 10.0 %, AL1 seg 70 0 -> 0. Mean linear luminance of the paint: LDIABL +4 ... 7 %. Glass,
  saturation (max − min) / max on screen, blue sky -> now: LDIABL AL1 0.56 -> 0.32, CL1 0.51 -> 0.27, mean brightness
  −1 ... −5 %. Frame time (CL1 Reimagined seg 100, 5120 × 2160, 9.7 ... 10 ms): no difference between 0 and 1. The strength 0 gives the old picture within the noise of two
  equal runs. The paint's red channel that stays at 0 on screen is not the shader: it leaves the lighting at 10 / 255 (Classic look), 5 after
  the film curve, and the Modern look's base contrast 1.08 around mid grey (`LOOK_CONTRAST`) takes 10 / 255 off the blacks: whatever is
  below 9 / 255 after the film curve is cut to 0; `LOOK_SATURATION` 1.2 pulls the weakest channel down further.
- Light in the shade (2026-12-27; "Light in the shade", `--carshade=<k>`, 0 ... 1, default `CAR_SHADE` 0.55, 1 = off). A car
  in deep shade was as bright as one on a sunlit road, because the car fill light and the surroundings' part of the
  metallic base are the same everywhere. Both are now × a factor (`CarMesh.shade_gain`) between the row's value where no sun
  reaches the car's surroundings and 1 in the sun. Godot's
  ambient and SDFGI are not touched; the mirrored road has its own factor ("Mirrored ground in the shade" below). By the strength of the metallic base; with
  `--metalbase=0` the light is as before.
  - The shade value (`src/car/car_shade.gd`) comes from a table per track: the share of sun at 4 places across the road
    every 3 m. It is measured once from the sun shadows Godot draws. A strip along the road is drawn unrolled into a
    64 × 64 picture, 32 nodes (190 m) at a time, with a shader that returns only the sun's shadow factor, and read back without waiting.
    So hills, walls, bridges and the trees' cut-out shadow copies count exactly as drawn. The cars do not: Godot
    only lets objects on the camera's layers cast the sun's shadow. A track takes about 130 frames after loading, the cars' own
    places first; then nothing is rendered any more. It is made again when a sun slider moves the sun.
  - Each car, opponents too, takes the table's mean around it: 6 m (sigma) along the road, 4 m across, and at speed
    also what it passes within 0.25 s, as much ahead as behind. A shadow's edge is therefore not late, and rows of trees average
    out. After a reset or a track change the value is there at once.
  - Before the table is there, with the Compatibility renderer and on the test ground the value is 1 (the light without this).
    Knocked-over props and moving things are not followed.
  - Tunnels: the fill light fades out and the paint takes the tunnel's own ambient, without this factor. In the evening as by
    day; none in night and overcast scenes (`CarMesh.sunny()`).
  - Measured (AL1 classic, chase camera, node 925 in the shade -> node 960 in the sun, linear luminance): road
    0.010 -> 0.094. Paint pixels of the black Diablo with the largest channel below 8 / 16 of 255 in the shade: 0 / 9.6 %
    without it, 4.2 / 30 % with it (1.1 / 21 % with the metallic base off). In the sun nothing changes. At 0.4 a dark car's
    boot and bumper sank into one black.
  - Table against the road as drawn (82 places at nodes 912 ... 952 from above): correlation 0.994. At 250 km/h from node 900 to
    970 the factor rises steadily, at most 0.006 per frame; at 100 km/h it dips by at most 0.07 between the trees.
  - Cost once the table is there (AL1, 2560 × 1440, three cars, on / off, three runs each): 2.65 / 2.66 ms GPU and
    1.38 / 1.38 ms render CPU. The frames in which the table is made were not measured on their own.
- Mirrored ground in the shade (2026-12-27; `CarMesh.ground_gain()`, `GROUND_EDGE`, `GROUND_GLSL`). The car's probe is rendered
  without sun shadows, so in the shade the car mirrored a sunlit road, and sills and bumper corners glowed at grazing angles.
  (`enable_shadows` on the probe cost 1.1 ms per frame with worst frames of 12 ms.) What the car mirrors from below the horizon is
  now × a factor: 1 in the sun, k where no sun reaches the car's surroundings (the shade value above), linear between.
  - k = ambient / (ambient + sun × the sine of its elevation), luminances from `CarMesh.sky`: AL1 0.22. No constant to tune.
  - Below the horizon only, fully from `GROUND_EDGE` 0.05 (sine; the road within about 18 m), wider with the roughness. Sky, trees and hills
    above it stay. A narrow band at the horizon keeps some of the sunlit road.
  - A shader cannot scale Godot's reflection itself, so it hands over the F0 whose reflectance is k × the original:
    R = F0 a + min(50 F0, 1) b with a, b from `tun_brdf` (at roughness 0 close to Schlick's), so F0' = k R / (a + 50 b), above 0.02
    F0' = (k R − b) / a. F0 × k alone leaves grazing angles nearly as bright. Metal (chrome, rims): ALBEDO and
    METALLIC that give F0' and keep the diffuse share.
  - Paint, glass, lenses, trim, chrome and wheels. "Coat limit" sees the darkened radiance; the base coat's share
    (1 − the coat's reflectance) stays.
  - Part of "Light in the shade": full at the default 0.55 and below, fading to none at 1, and by the metallic base's strength.
    In tunnels too (the probe has no sun shadows, so the sun shines through the roof on the road there); 1 in scenes without a sun.
  - Black Diablo, AL1 node 925: paint pixels with the largest channel below 8 / 16 of 255 11.7 / 18.2 % -> 30.9 / 58.7 %, mean
    luminance 17.4 -> 8.5. In the sun (node 960) and in a tunnel (CY2 636) the picture is the same within the render noise.
- The same paint in every scene (2026-12-27, the owner's decision). Until then most of the new car look was off in "dark" scenes (night,
  overcast, every T variant) and in tunnels: the coat at 0.175 instead of 3, no metallic base, the old glass, lens and wheel
  and chrome values, no less blue sky. The reason was lamps in a paint that was a sharp mirror; with the soft shoulder of today's coat (coat limit, no painted sky) the
  share of blown-out paint pixels does not grow (table). Now nothing asks for the kind of scene but:
  - the car fill light and "Light in the shade" (with the mirrored ground), only where there is a sun (`SceneLight.sunny`: not "dark", or
    the preset "evening"). In the evening the fill does little (CL3 T 100: paint +0.3 ... 1.6 %), but keeps shaded dark paint from sinking.
  - Tunnels, by the tunnel amount: the metallic base has no sky, horizon or flat ambient there. Its lobe takes the ambient Godot has at
    that place (SDFGI, or the dimmed flat one), evenly from all sides, through `ALBEDO`; `light()` takes that share out again (`metal_d`).
    So it needs no factor of its own and follows "SDFGI tunnel light" and `tunnel_ambient`.
  - The "Coat limit" is on in every scene, because its estimate is that scene's own sky: it holds an evening glow down as it does a
    day sky, and does nothing under a night sky below the knee. In a tunnel it goes with the depth (`TrackModes.tunnel_dark`: full for
    25 m, none from 75 m on). With the daylight, which is gone after 12 m, the paint mirrored the sky behind the portal without a limit and
    the black Diablo became a third brighter while driving into CY2's tunnel.
  - Track lamps and headlights act on the flakes as the sun does (`metal_lobe`), × `METAL_LAMP` 1.38: the lobe gives back 0.72 of the
    light that falls on it (mean over all directions, computed), so a lamp lights the paint as much as before on average, but by
    direction. The headlights' cap and knee hold for both parts.
  - Opponents get the tunnel look too. Within the player's probe they mirror the tunnel; outside it their
    reflection is the sky's and fades with the daylight.
  - Paint pixels, inspection camera (6, 150, 15), before -> now, largest channel below 16 / from 250 of 255 in %:

    | Scene | Diablo (black) | Corvette (dark green) | NSX (silver) from 250 |
    |---|---|---|---|
    | CL3 T 100 | 0 -> 0 / 0 -> 0 | 0.05 -> 0.03 / 0.01 -> 0.01 | 8.48 -> 2.06 |
    | CL2 T 300 | 0 -> 0 / 0 -> 0 | 0 -> 0 / 0 -> 0 | 0.02 -> 0.05 |
    | TR4 1008 | 0.48 -> 0.47 / 0.71 -> 0.71 | 0.55 -> 0.70 / 0.80 -> 0.80 | 0.38 -> 0.40 |
    | CY2 636 | 9.1 -> 11.2 / 0.08 -> 0.08 | 0.17 -> 2.06 / 0.77 -> 0.87 | 0.85 -> 0.91 |
    | TR3 300 | 9.3 -> 0.2 / 0.25 -> 0.24 | 0.50 -> 0.31 / 0.36 -> 0.37 | 0.03 -> 0.03 |

    Below 8 of 255: at most 0.46 % (Corvette TR4, before 0.27). By day on the open road (AL1 960) the picture is the same within the noise of two equal runs.
- Reflections: the horizon panorama is a sky shader, and Godot renders the sky into its radiance cubemap, so paint,
  glass and chrome reflect the track's own sky and horizon. "Reflect scenery" (default on, `--noscenery`): a
  ReflectionProbe that follows the car and renders the track around it about 30 times a second (`PROBE_HZ`): it is
  top level and stays where it was rendered; on a due frame it moves to the car in `UPDATE_ALWAYS` (all six faces at
  once), on the other frames it rests in `UPDATE_ONCE` (nothing to redraw). The car is on its own render layer (20),
  which the probe does not render and which alone receives its reflection. In tunnels without the probe the sky
  reflection fades out with the sun (the sky must not shine on a car in a tunnel); with the probe the reflection
  stays (the probe sees the tunnel), only the sun glint fades.
- Track surfaces in the probe (fixed 2026-12-04, TR4: black patches on the paint and spots on the rear window with
  "Reflect scenery" on, gone with it off): every track material of the converter's glb is two-sided, and its faces
  are inside out (winding and normals point away from the visible side; the axis mapping (-z, y, -x) is a mirror).
  Godot's side check (normal = -normal on back faces) turns them right in the main view, but in a ReflectionProbe pass
  it comes out the other way (Godot 4.5; the same for a correct Godot `PlaneMesh` with cull disabled), so the probe
  saw every track face lit from behind: the sun and the lamps lit the far side, its picture of the track was the
  ambient alone (0.4 of the texture instead of about 1). On TR4's dark night textures that is black, darker than the
  horizon picture's cloud band that the car reflects without the probe. Shown with a mirror ball on the car's layer:
  the probe's ground did not change when the sun was switched off (TR4 0.056 both) but lit up with a light from
  below; a correct plane with cull back was lit, the same plane with cull disabled was not. Fix (`track_material.gd`
  `TRACK_SHADER`, `apply_to`): the track surfaces get a shader with the StandardMaterial3D's look (albedo
  texture, Burley diffuse, roughness 1, no specular; alpha scissor where `_fix_alpha_materials` set it) whose
  normal is the vertex normal turned towards the viewer, right in both passes. The main view is pixel-identical
  (TR1, TR4, CY1, AL1 chase view); in the probe the ground is now sun-lit (mirror ball, lower half: TR4 0.056 ->
  0.113, TR1 0.30 -> 0.47), so every track's scenery reflection got brighter (as bright as the track itself). The
  roadside props (`prop_<i>`: bitmaps, their sun-facing shadow copies, the animated sprites, 3D props) keep their
  StandardMaterial3D and are still ambient only in the probe.
- Tunnel look (part of "Car materials"): by the same amount (`set_daylight`, i.e. `TrackModes.tunnel_amount` with
  its portal ramps; arches below 60 m none) the lit shaders reflect the tunnel's dark walls instead (`TUNNEL_LOOK`
  `wall`, `TUNNEL_GLSL` in `car_mesh.gd`), per class with its own Fresnel and roughness, × the reflection strength,
  added as emission; plus a soft top-down shade of the ambient (down-facing faces −30 %), so the shape reads under the
  flat tunnel ambient. The tunnel's lamps are the real track lights ("Light reflections on the car" below; until
  2026-12-04 a made-up lamp row 3.5 m above the car, every 12 m, at a made-up phase). Only the car's materials:
  track, props and sky unchanged; outside the tunnels the shaders give the same pixels as before (checked on CL1).
- Game panel: "Car materials" (default on; off = the old unlit shaders, pixel-identical to before: checked with
  screenshots on CL1, AL1, CL3, both cars, chase near and far; again after the clear coat change on CL1), "Reflect
  scenery", "Reflections × k" slider (0 ... 2, scales specular, the clear coat, metallic and the sun glint),
  "Coat" (0 ... 1, the paint's clear coat strength), "Paint roughness" (0 ... 1, the sharpness of the paint's
  reflection), "Coat reflection", "Coat limit", "Sun glint", "Metallic flakes", "Car fill light", "Light in the shade", "Metallic base" and "Lamp reflections" (docs/LIGHTING.md
  table 2.4). Command line: `--nocarmat`, `--noscenery`, `--reflect=<k>`, `--coat=<k>`, `--roughness=<k>`, `--coatsky=<k>`,
  `--coatknee=<k>`, `--sunglint=<k>`, `--flakes=<k>`, `--carfill=<k>`, `--carshade=<k>`, `--metalbase=<k>`, `--lampreflect=<k>`, `--matview`
  (the classes in flat colours: paint blue, glass cyan, trim orange, chrome white, rubber brown, light magenta).
- Cost (M4 Pro, 1600×900, chase view, `--print-fps` = mean over frames 61 ... 900 of a `--shot` run, vsync off):
  car materials about +0.05 ... 0.1 ms (CL1 5.0 -> 5.1 ms, AL1 4.58 -> 4.63 ms), "Reflect scenery" about +0.5 ms
  more (CL1 5.5 ms, AL1 5.1 ms) when rendered every frame; at `PROBE_HZ` 30 (2026-12-04, CL1, three runs each):
  +0.10 ... 0.15 ms (5.23 ... 5.32 -> 5.38 ... 5.40 ms; every frame: 5.32 ... 5.37 -> 5.52 ... 5.61 ms).
- Check: `verify/car_materials.gd` (in `run_all.sh`): every exported car has a valid, complete map, each body
  material gets its class texture, the switch restores the unlit shaders, `set_daylight` switches the tunnel look,
  `set_lights` switches the light reflections on and off, every texture of more than one class has a fine class map
  made from the map as it is and the built car uses it. `verify/material_editor.gd` (in `run_all.sh`): every map
  loaded into the editor and saved with every texture baked to a temp file rasterises exactly as before, an unedited
  map saves byte for byte, a one-texel edit rewrites only that texture's entry.
  `verify/car_shade.gd` ("Light in the shade", mirrored ground): the factors' ends, no double darkening at a tunnel, and with a renderer
  the table itself on AL1 (node 925 in the shade, 960 in the sun with the car standing there).

### Light reflections on the car

Reloaded only, part of "Car materials" (the author's decision 2026-12-04: every light source of the track must
reflect in the car's paint and glass). Every light of the `track_lights.gd` pool (switch "Track lights"; tunnel lamps first, later street
lamps, fire barrels, neon, the foundry: all pool lights) reflects through one mechanism, inside and outside tunnels.

- Data path: `TrackLights.car_lights(p)` (main.gd `_tunnel_light`, every frame after the pool's update, p = the
  car's position) takes the pool lights with energy, nearest to the car first, at most `CarMesh.LIGHT_MAX` = 12
  (also the size of the shader arrays), and fills `refl_ps` (world position of the painted lamp, without the light's inset, so the
  reflection shows the lamp where it is drawn; w = the class's `size`) and `refl_cl` (rgb = colour, linear, ×
  the class's `radiance` × `light_energy / energy`, i.e. after "Light strength", `OUTSIDE_GAIN`, the pool fade, the
  distance fade and the flicker: a light fading out fades out of the reflection; w = the class's `length`, 0 =
  sphere). `CarMesh.set_lights` puts them on every car material as uniforms `lr_n`, `lr_ps[LIGHT_MAX]`, `lr_cl[LIGHT_MAX]` (only
  when something changed from or to none).
- Shader (`car_mesh.gd` `LIGHT_GLSL`, `light_refl()`, in `BODY_LIT_SHADER` and `TYRE_LIT_SHADER`, world space): per
  light and lobe (base: the class's F0 from specular / metallic and its roughness; paint also the clear coat lobe,
  coat × F0 0.04 at the coat roughness, as in the tunnel look) the sphere-light specular of Karis 2013 ("Real
  Shading in Unreal Engine 4"): representative point = the point of the sphere closest to the reflection ray;
  GGX D with α = max(roughness², `LIGHT_MIN_ALPHA` 0.02) towards it × the normalisation (α / α')², α' = clamp(α +
  radius / (2 distance)); Smith-Schlick visibility; Schlick Fresnel on v·h; × N·L × the sphere's irradiance
  π r² / d²; capped per light at F × radiance (a reflection is never brighter than the lamp's mirror image). Summed,
  × "Lamp reflections" (`LAMP_REFLECT` 0.8, on its own, not × "Reflections × k"; until 2026-12-16: × the
  reflection strength, i.e. 1), added as emission. The smooth coat shows each lamp as a small soft
  disc (the α floor gives it a little glare), glass and chrome likewise, rough trim / rubber only a faint sheen.
- Values (`TrackLights.CLASSES`): `tunnel_ceiling` size 0.6 m, radiance 8; `tunnel_wall` 0.5 / 8; `tunnel_wall_low`
  0.3 / 5; `tunnel_bulb` 0.6 / 10; `tunnel_truss` 1.2 / 10. A mirror (coat at grazing angles, chrome, glass at
  grazing angles) shows a lamp at radiance × F, the coat head-on 4 % of it (0.3 for a tunnel lamp). Outside tunnels
  the pool lights burn at `OUTSIDE_GAIN` 0.4, so a lamp's glint is 0.4 × as bright there: subtle head-on, clear at
  grazing angles. Tuning knobs: `size` and `radiance` per class, `LIGHT_MIN_ALPHA` (glare), `CarMesh.LIGHT_MAX`, the
  "Lamp reflections" and "Light strength" sliders.
- No light in the pool (outside the lamp stretches, `--nolights`): `lr_n` = 0 and the code does not run; the car's
  pixels are identical to before (TR1 segment 200 outside, TR7 segment 530 in the unlit tunnel, CY1 segment 1100
  with `--nocarmat`: 0 differing pixels on the car, only the HUD clock / FPS line differ). `--nocarmat`: the unlit
  shaders have no reflections at all.
- Before / after on CY1 segment 1100 (chase view, `--stand`, car region 220 × 190 px): the made-up row put a broad
  band over the rear deck and bumper (4599 pixels above 128, 2652 above 200, added light 1.13 M); the real lamps
  give four small clipped-white glints of the two lamp rows on the roof and rear window edge (363 / 219 pixels,
  added light 0.13 M): the same peak (white), about an eighth of the area, at the true lamp positions.
- Godot's own specular was tried first (pool `OmniLight3D.light_size` 0.4, also with `light_specular` 4): only a few
  faint spots on the roof, nothing on the coat (the paint's specular on Godot's path is the coat's 0.7 ... 35 %;
  why the size widens so little was not looked into); hence the analytic reflection, which also works for lights
  beyond the shader's per-object light budget and shows the lamp's shape.
- Tubes (TR4's barrier tubes, `edge_tube`, now with `length` 0, see "Barrier light tubes (TR4)"): `length` > 0 is
  already carried in `lr_cl.w` but drawn as a sphere. A tube needs its axis too (a third vec4 array, e.g. `lr_ax`: direction × half length) and Karis'
  representative point on the segment: the point of the segment closest to the reflection ray, then the sphere step
  around it with the tube's radius, the normalisation α / α' once for the length (instead of squared) and the
  irradiance of a line source.
- Check: `verify/track_lights.gd` (per frame: at most 12, finite, size > 0, radiance within the class bound;
  reflected lights in the lamp stretch, none with `--nolights` or in TR6's dark mine; TR3's barn reflects a bulb and
  TR7's hall a truss lamp in every frame) and `verify/car_materials.gd`.


### Car shadows from the pool lights

Reloaded only (light work queue item 3, 2026-12-05): the night look under street lamps, in tunnels and in TR7's hall.
The "Car shadows from lights" (default 8, 0 ... 16) pool lights that contribute most at the car (light energy × Godot's
omni falloff at the car's distance, not the pure distance) and at least the "Light shadow threshold" (default 0.05: lights
the car hardly sees never get one) get `shadow_enabled`; `Light3D.shadow_caster_mask`
(Godot ≥ 4.4) = `CarMesh.CAR_LAYER`, so only the car (body, wells, tyres, already on that layer for the reflection
probe) is drawn into their shadow maps: the track and props cast nothing (cheap, no self-shadowing of the track, no
change to how lamps light through walls). A light holding a shadow ranks 1.5 × stronger (hysteresis), shadows fade in
and out over 0.3 s through `shadow_opacity` (× "Light shadow opacity", default 0.8), and a newcomer waits until a
leaving shadow has faded out, so never more than the set number render. Omni (cube) shadows in the positional atlas
(8192, quadrants 2 / 2 / 3 / 4 since 2026-12-11 for the full field's headlight spots: an omni shadow takes two cells, 44 fit: 4 at 2048 px, 8 at 1024 px, 32 at 512 px per hemisphere;
128 MB), bias 0.05 / normal bias 0.6 / blur 1.5 (also fine for TR4's low barrier tubes: long sideways shadows). The sun's shadows are unchanged. Every knob and the
algorithm: docs/LIGHTING.md 1.5 and 2.3; check: `verify/track_lights.gd` section 9.

### Own car models (GLB)

Every car (the player's and the opponents') with a model in `gamedata/cars/reloaded/` is drawn with it, the others with the
game's. A model is `<CAR>.glb` or `<CAR>/<CAR>.glb` (`CZR1`, `DVIPER`, ...). The folder is optional and ignored by git.
`build_assets.py` creates it with an empty file `.gdignore`, which keeps the Godot editor from importing the models (the game
reads them itself); add that file when you make the folder by hand.

- Panel: Car → "New car models" (default on). It reloads the track with all cars.
- `--carglb=off`: the game's models (the switch starts off). `--carglb=<absolute directory>`: the models of that directory
  instead of the folder's; one that does not exist is reported and the game's models are drawn.
- When Godot runs a script (`-s`, the checks in `verify/`) the folder is not used, only a directory given with `--carglb`.

Code: `src/car/car_glb.gd`, called at the end of `CarMesh.create`. A file that cannot be used (not readable, a wheel node
missing) is reported once and the game's model stays. What a model has to look like and how it is drawn:

- Frame: glTF +y up, +z = the nose, +x = the car's left, metres, transforms applied (scale 1), tyres on y = 0, centre
  line x = 0. Four nodes `wheel_fl`, `wheel_fr`, `wheel_rl`, `wheel_rr`, origin = the wheel's centre, hold everything
  that spins; every other mesh is body, with its own wheel arches. Optional nodes `caliper_fl` ... `caliper_rr` (same origin)
  hold what steers with the wheel but does not roll. Along the car the model is moved so that the
  midpoint of its axles lies on the game model's.
- The game's model is still built, only its meshes (body, well liners, 3D tyres) are hidden. Suspension, travel limits,
  steering and rolling move the GLB's parts through the same nodes; physics and collision box do not know about it. From
  the GLB come the wheels' centre, radius and width (rolling speed, skid marks, smoke), the body's bounds and the place
  of the headlight beams, glare and rear light (centre of the `head` / `tail` lamps, `CarMesh.lamp_pos`; without such a
  lamp `data/lights/cars.json`).
- Materials: `cls_<class>__<name>`, class = `paint`, `glass`, `trim`, `chrome`, `rubber` or `light`, get
  `BODY_LIT_SHADER` with that class as a constant, so "Car materials", the light reflections and the panel settings
  apply; the paint has the metallic base coat ("Metallic base", section "Car materials"). Taken from the GLB: base colour × its texture (tiled), the normal map (needs tangents), double-sided, alpha
  cut-out. Blended materials are drawn opaque; the GLB's roughness, metallic and emission are ignored (the class or the
  surface name below decides). In the wheel nodes `rubber` and `chrome` get the values of the original's 3D tyres
  (near-black rubber, neutral metal rims). "Car materials" off does not change these models. Materials without the prefix
  are drawn as imported.
- Surfaces: `trim`, `chrome` and `rubber` materials can name one as a third part, `cls_<class>__<name>__<surface>`
  (`cls_chrome__lock__steel`): `plastic_matt`, `plastic_satin`, `rubber_seal`, `opening`, `alloy_painted`, `alloy_lacquer`,
  `alloy_polished`, `steel`, `brake_disc`, `brake_disc_drilled`, `mirror`. It replaces the class's roughness, specular and metallic by those in
  `CarGlb.SURFACES`, the one list for all cars; on the wheels the colour handling above stays. For the lamp reflections and
  the tunnel look the roughness is at least 0.3, so a glossy surface does not raise them. Without a third part the class's
  values stay; an unknown surface, or one on `paint`, `glass` or `light`, is ignored with a warning.
- Solid paint: `cls_paint__<name>__solid` has no metallic flakes ("Metallic flakes, fine glitter", section "Car materials");
  the metallic base coat and everything else stay. Without the mark a paint is metallic. The wheels never have flakes (on a turning
  rim they would flicker).
- Rims: a wheel material with the surface `alloy_lacquer` is drawn as the car's paint (metallic base coat under a clear coat), toned
  down by `CarGlb.LACQUER_LOOK` (car fill light, coat, surroundings), because most alloy rims are painted. The coat fades on the walls of the
  windows between the spokes and in the baked shade (`LACQUER_WALL`), or they mirror the grass beside the road. The rims' corners and rounded edges are
  pictures in the model, baked from its own shape (`shared/rim/bake_rims.py` in nfsse-reloaded-cars): a shade × the base colour and a normal map.
- Tyres: `rubber` in the wheel nodes without a surface name is the tyre, and all models get the same one: its own colour,
  texture and UVs are not used. The shader lays the pictures of `assets/tyre/` (drawn by `tools/tyre_texture.py`: slopes
  and brightness of the sidewall with its lettering, and of the tread) on it by the place on the wheel: the sidewall
  where the surface faces sideways, once around and from the rim's edge to the shoulder, the tread elsewhere, 36
  repeats around. The slopes bend the normal for sun, reflections and fill light. The rim's edge, the tyre's radius and the tread's
  width are measured per wheel (`CarGlb._tyre_dim`), so the wheel's axle must be the mesh's x axis, without a rotation.
  Fast wheels blend to the pictures averaged around the tyre, with the same value as the original's wheels. Tuning:
  `CarGlb.TYRE` (albedo, roughness and specular of sidewall and tread, `bump`, `fill` = share of the car fill light).
  Rubber on a wheel that is not the tyre (a valve) needs a surface name.
- Brake discs: a material in the wheel nodes with the surface `brake_disc` (plain) or `brake_disc_drilled` gets the same disc on
  all models; its own colour, texture and UVs are not used. The shader lays the pictures of `assets/disc/` (drawn by
  `tools/disc_texture.py`: colour, slopes, bare steel or rust) on it by the place on the wheel, from the material's inner to
  its outer radius (measured per mesh, `CarGlb._disc_dim`); what does not face sideways (a modelled edge) is plain rust. A flat
  ring facing outwards is enough. Turned steel mirrors a light as a fan along the radius: the sun's highlight is narrow around
  the disc and wide along the radius, and the mirrored surroundings are brighter where the radius points up or down (the sky;
  not in tunnels). Both stand still while the wheel turns. Tuning: `CarGlb.DISC` (`bump`, `rust`, `sun`, `fan`); the steel's
  roughness, specular and metallic are the surface's in `CarGlb.SURFACES`. On the body both surfaces are only those values.
- Number plate: `cls_light__plate...` is matt sheet metal, not a lens (`CarGlb.PLATE`): darker than its picture, only part of the direct
  light, more of the ambient. Nearly white and square to a low sun, it jumped in brightness with every shadow that swept over the car.
- Lamps, by the start of the name: `cls_light__tail...` glows like the original's tail lamp texels (tail lights and
  brake), `cls_light__brake3...` with the brake only, `cls_light__head...` with the headlights; any other lamp
  (`cls_light__marker...`) never glows. The values are those of "Car lights" below; the glow follows the lamp's own
  texture (`LAMP_CONTRAST`), so the lens stays readable. Its bright texels set the full glow, so a lamp should not share
  its texture with brighter parts.
- Form: these models have no painted shading, so two even lights are cut on the body. The car fill light is × `CarGlb.FILL` (0.25,
  and only 0.35 of that on faces that point down). The surroundings of the metallic base coat are × `CarGlb.SHAPE` (1.45 where the
  paint sees the sky ... 0.35 where it sees the road). Dark colours keep most of both (`CarGlb.SHAPE_DARK`), or they lose their hue in the shade. Before, a silver car seen from behind was one even grey. The original cars
  keep theirs: their textures are painted darker below.
- Missing: levels of detail, a blurred picture for the rims of fast wheels (spokes can seem to turn backwards).

### 3D cockpit

Reloaded only (2026-12-28, pilot: DVIPER). The cockpit view with a modelled interior instead of the game's dashboard picture, for a car with
`gamedata/cars/reloaded/cockpit/<CAR>.glb` (ignored by git; with `--carglb=<directory>`: `<directory>/cockpit/<CAR>.glb`) whose own
model is drawn ("New car models" on). Otherwise the 2D cockpit; a file that cannot be used is reported once.

- Panel: Lighting → Cockpit → "3D cockpit" (default on, no reload). `--cockpit3d=off`: the 2D cockpit.
- Code: `src/car/cockpit_3d.gd`. Frame of the GLB: that of the car's own model. Nodes: `cockpit_static`; `steering_wheel` (turns about its z,
  + = left); `needle_speed`, `needle_rpm` (about their z, 0 = 12 o'clock) with the extras `speed_deg` (degrees clockwise per
  10 mph) and `rpm_deg` (per dial step); `mirror_glass` (UV 0 ... 1, u from the driver's left to the right, v down); `eye`.
  Pictures by name: `lm_static`, `lm_wheel` (baked light, second UV set), `cabin` (what glossy parts mirror), `det_<name>` (scanned grain: red, green =
  normal, blue = roughness, alpha = brightness, all around their mean). Materials' extras: `det`, `tile` (metres), `bump`, `rough_var`, `shade`; `light` = the four
  terms of a part without a baked light (needles, glass). Vertex colours: red = worn edge, green = polished. Colour and roughness are the material's own; the grain
  is laid on from three sides at its real size.
- Composition (DVIPER): gauges and the dashboard's upper edge stand where the game's picture has them, seen from 1.03 m; the eye of the GLB is 3 cm lower
  (1.00 m), so they appear about 20 rows of 480 higher. The wheel is placed for the GLB's eye: upper edge at row 229 (the game's: 231), its axis level, so that the rim is a
  circle in the picture, and the hub on the axis.
- Seat: panel "Seat height", `--seat=<cm>` (-8 ... +4 around the GLB's eye), live; `_sit` moves the eye, `at_view` and the mirror's glass.
- Camera: the game's angles, fov and centre row; only the eye is the GLB's. The view fills the window, without borders.
- Placement: interior and body are placed against the camera, not by the suspension (`place`), so the cabin stands still in the
  picture. The shader takes each part's place in the view as a constant (`at_view`): AL1 is 10 km long, there a 32-bit world position has
  steps of 1 mm, which is about two pixels on the wheel.
- The car's own model is shown too, without the parts in `HIDDEN_NODES` and `HIDDEN_SURFACES`; `SHADOW_NODES` (the hardtop) only cast. In this view it is on
  `Cockpit3D.BODY_LAYER`, the interior on `INNER_LAYER`: both cast shadows, the mirror and the car's reflection probe do not see them, and the probe
  does not light the interior.
- Mirror: the picture of the 2D cockpit, drawn over the glass while all of it is in the window (wider than about 2.85:1), else as a
  framed inset at the game's place.
- Light from outside (`interior/bake.py` of nfsse-reloaded-cars, Cycles, with the light thrown back inside the cabin): four pictures in one, the light of a white sky ahead, on the car's
  left, on its right (what is behind: half each) and of a white ground. The shader adds them up with `sides`: the side of the sun is brighter (`SUN_SIDE`), the road darker
  than the sky (`GROUND`), so the cabin's shading changes as the car turns. Times the scene's ambient light without its colour (`AMBIENT`, `AMBIENT_HUE`), darker by a power
  below a normal day (`AMBIENT_DARK`), and by `TUNNEL` in tunnels, where the scene keeps its ambient light. `FILL` is added for what the bake does not know.
- Reflections: `cabin`, the same four terms as a panorama seen from above the dashboard, in five blurs; not where the baked light is low.
- `ambient_light_disabled` is needed: with RADIANCE and IRRADIANCE written instead, the sky's light still came through (a blue veil on black parts, a bright cabin in tunnels; tested 2026-12-28).
- Sun: its shadow map, with the first range cut to `CABIN_SHADOW` while this view is shown (the scene's first two ranges follow, its third is dropped); `show` restores them.
- Lamps have no shadow of the roof. `light()` weakens them by how open the baked light says the spot is towards them (`LAMP_OPEN`), and from steeply above.
- Gauges' glass: a second shader that only adds what it mirrors.
- Tuning: `WHEEL_RATIO` (degrees per steering unit, the art's 22 at 19), those above, `RELIEF` (grain in the light from outside), `GRAIN`, `SPECULAR`, `REFLECT`, `GLASS`,
  `FACE_LIGHT`, `FACE_GLOW`, `NEEDLE_GLOW` (gauges), `MIRROR_PX`. The 2D cockpit's light settings do nothing here.
- Missing: radar detector, moving gear lever.

### Car lights

Reloaded only (the game has no car lights; 2026-12-06, to be checked by the author in the game): `car_lights.gd`.
Headlights and tail lights come on in dark scenes (`LIGHT_SCENE` `"dark"`: TR3, TR4, TR7 and every T variant) and in
tunnels (Auto like a real car's light sensor since 2026-12-07: on after 0.5 s on tunnel nodes or under CL3's forest
roof (mode 8), whatever the stretch's length, off 0.5 s after leaving, by the car's own segment and game time;
docs/LIGHTING.md 1.8), panel "Headlights"
Auto / On / Off. Brake lights glow strongly on every track.

- **Beams:** two SpotLight3D (player car and the AI opponent, its beam shadows only near the camera, docs/LIGHTING.md 1.8) with a procedural low-beam projector: an even road stretch from 4 m,
  falling to 35 % at 40 m and out by the range (60 m), a sharp cut-off just below the horizon rising on the kerb side,
  a wide soft spread. The projector compensates the spot's distance falloff and the track shader's incidence (held at
  0.1 or above, not the true grazing angle), so "Headlight strength" 1 means a road irradiance of 6 per lamp, even
  over crests. On the track the headlights have their own light term (`TRACK_SHADER` `light()`): faces facing the
  lamps (banks, barriers) at most 3 × the road, a soft knee keeps white lines below the bloom; cars get the same
  rule in their own `light()` ("Headlights on cars", 10 × by default: with the knee no white blow-out of a car ahead); props stay
  physical (signs about 10 × the road). Details and knobs: LIGHTING.md 1.8.
- **Shadows in the beams:** caster mask = the car layer plus a new layer (`HEAD_SHADOW_LAYER`) that `_collect_props`
  puts on the 3D-model props and the crossed bitmaps; one-plane bitmaps get lamp-facing shadow-only copies (pool of
  48 within 20 nodes ahead), as the sun's copies face the sun. The sun ignores that layer. The lamps sit 5 cm in front
  of the body, so the own car never shadows its beams. The track casts nothing into them. Atlas: 1 cell per spot
  (2 of 40 besides the pool lights' omni pairs).
- **Glow:** `LAMP_GLSL` in both body shaders: tail mask × lit tail colour × 1.8 with the lights on (weak bloom, threshold
  1.3), × 3.5 braking (clear bloom); headlight lenses (texels of the lamp's class within its radius) × 2.0 × "Headlight
  glare" (at about the bloom threshold; × "Headlight strength" until 2026-12-13, which left them below it at the
  then default 0.15). Part of the body, so hidden with it in the cockpit and in-car views (the beams stay).
- **Glare and beams in fog** (2026-12-13, to be checked by the author in the game; LIGHTING.md 1.8): why: a lit car
  seen from the front showed only its lamp texture, and in fog there was no visible beam. A lens' emission alone
  cannot do it: at 100 ... 300 m it is a pixel or less, and the bloom of one pixel is nothing; making the lens hotter
  burns out the whole body around it near the camera. So each head lamp gets a glare quad (a hot core that blooms
  plus a soft halo) with a smallest size in pixels and a direction lobe (full looking into the beam, nothing from
  behind), computed per view so the mirror sees its own; it has no depth test (it would clip on the own bumper and the
  road) and reads the depth at the lens instead, so walls, cars and crests hide it softly. The visible beam is an
  additive analytic cone per lamp from the lens, a low beam's spread aimed 5° down, like the lighthouse beam but cut
  by the scene only where the scene stands in front of the lit chord (so the own body behind the lens does not cut off
  its start), scaled by the haze density at the camera: none without
  haze, clear in TR3's valley mist; a forward-scatter phase keeps it faint from behind, because the volumetric fog's
  full scattering had made a wall of mist in front of the car in the chase view (`HEAD_VOL_FOG` stays 0.15).
  Panel "Headlight glare" and "Beam in fog", both apart from "Headlight strength" (the light on the road).
- **Red road light:** a shadowless SpotLight3D behind the car aimed 30° down, 0.5 with the tail lights, 2.5 braking,
  faded together with the brake (0.12 s).
- **Lamp positions** (`data/lights/cars.json`, measured by `verify/car_lights.gd` from the high body model and the
  material maps; `-- --write` regenerates): left lamp in metres (car frame, y up, z forward), lens radius, class.

| Car | Front lamp (m) | Source | Class, r | Tail lamp (m) | Note |
|---|---|---|---|---|---|
| ANSX | 0.557, 0.375, 2.199 | override (light of frnt) | light, 0.27 | 0.396, 0.756, -2.037 | pop-ups: bumper lamps stand in; the side marker on rsid left out |
| CZR1 | 0.664, 0.505, 2.253 | auto | light, 0.30 | 0.529, 0.753, -2.197 | pop-ups: nose lamps stand in |
| DVIPER | 0.667, 0.580, 1.986 | override (glass of topv) | glass, 0.28 | 0.685, 0.640, -2.008 | the glass covers over the headlamps; the light texels are corner lamps and side markers |
| F512TR | 0.459, 0.306, 2.115 | override (light of frnt, rect) | light, 0.13 | 0.693, 0.508, -2.047 | pop-ups: the white driving lamp in the nose stands in; the amber indicator beside it left out |
| LDIABL | 0.574, 0.278, 2.164 | auto | light, 0.24 | 0.654, 0.758, -2.196 | pop-ups: nose lamps stand in |
| MRX7 | 0.626, 0.417, 1.896 | override (uv of frnt) | light, 0.08 | 0.468, 0.624, -2.103 | pop-ups: the lamp beside the intake stands in; the round fog lamps in the intake left out |
| P911 | 0.635, 0.608, 1.915 | override (light of frnt, rect) | light, 0.15 | 0.593, 0.431, -2.025 | the round headlamps; the indicator / fog strip below them left out |
| TRAFFC | 0.908, 0.772, 1.763 | override (uv of topp) | glass, 0.12 | 0.761, 1.212, -2.219 | headlight cluster painted on topp; light texels = side markers |
| TSUPRA | 0.560, 0.678, 1.948 | override (light of topv, rect) | light, 0.24 | 0.388, 0.847, -2.212 | the headlamp units; the rect keeps the radius short of the amber bumper indicators |

Traffic and cop models in `gamedata/cars/model` are not drawn yet (no opponents / traffic, no material maps). Every knob,
the beam pattern and the budget: docs/LIGHTING.md 1.8 and 2.6; check: `verify/car_lights.gd` (and `-- --track=TR4`).

## Particle effects

Reloaded only (the game draws no tyre smoke, dust or spray; it draws crash smoke for the view car only). Rebuilt
2026-12-13 from an industry recipe after three rounds that did not convince (cotton-ball puffs, random motion, gaps
between puffs). Panel Graphics → "Scenery & effects": "Particle effects"; `--noparticles` starts with them off. Check:
`verify/particles.gd --check`. Judged by video (below); to check in the game: performance on weaker GPUs, fog,
tunnels, night, cockpit view, crash smoke, AL3 snow.

### Architecture: sources and renderer

- **Sources** (`smoke_source.gd`, `SmokeSource`, pure static functions, read the car, never change it): per wheel the
  contact point on the drawn body (`SkidMarks.wheels`), the body's up / forward vectors, the **slip** (world m/s: the
  tyre surface against the road; car frame (v_long − rolling speed, lateral speed at the axle)) and the strengths
  0 ... 1 of tyre smoke, dust, stones and snow, plus the axle's friction power and tyre heat; per crashed car the
  crash smoke strength and the smoke point. A later volumetric renderer (FogVolume or raymarching, TODO.md) reads the
  same data.
- **Renderer** (`particles.gd`, `CarParticles`, one node in main.gd, `fx`): called after each body is placed like the
  skid marks (`draw(key, transform, mesh, car, road)`; player key `"player"`, opponents `Opponent.skid_key`). It turns
  the sources into particles and keeps each car's tyre heat (`SmokeSource.Heat`, `fx.heats`): one shared
  `GPUParticles3D` per puff effect (smoke, dust, powder, crash) for all cars, each with its own draw material
  (colour, erosion, shape, light), `emitting` off, every puff placed by `emit_particle` (position, velocity, colour,
  custom; Forward+ / Mobile only). main.gd hands it the scene's sun and environment (`fx.sun`, `fx.env`) for the
  lighting. Motion in `assets/fx/puff_process.gdshader`, drawing in `assets/fx/puff.gdshader`. The stones stay as before: per rear
  wheel a time-based `GPUParticles3D` with a `ParticleProcessMaterial` and an own 16 px stone sprite. The snow grains
  (below) have one more shared `GPUParticles3D` of tiny 3D meshes, moved by `assets/fx/grain_process.gdshader`.

### What makes smoke (SmokeSource)

- **Tyre smoke**, on the tarmac only (a wheel on the shoulder throws dust instead). Three conditions are the
  **gates** (`smoke_gate`); an ordinary slide (the skid mark condition) makes **no** smoke:
  - wheelspin (`CarModel.wheelspin`, `[0xc288]`, set by the engine from 3 m/s of slip) at the driven wheels (`front_drive`);
  - a locked axle (`locked_f` / `locked_r`, the locked path `0x3f56c`; also the handbrake);
  - a hard spin: the rear axle's slip angle (lateral speed incl. the yaw part at wheelbase / 2) over
    `HARD_SPIN_ANGLE` 30° above `HARD_SPIN_V` 30 km/h.
  Within a gate the **strength** follows the axle's **friction power** and the **tyre heat** (below). The slip per
  axle (`axle_slip`, car frame): (`v_long` − rolling speed, lateral speed at the axle); rolling speed 0 locked, the
  wheel speed (rpm / rpm per m/s, at least `v_engine`) while spinning, else `v_long`.
- **Friction power** (`axle_power`, W per kg of car): the axle's grip limit `lim_front` / `lim_rear` (m/s², = load ×
  friction coefficient per car mass: load share × PBS grip × surface, with the weight transfer of the last tick)
  × `LOCK_MU` 0.625 for a locked axle (it slides with 5/8 of its limit, `0x3f56c`) × |slip|. Viper on AL1: a burnout
  from 6000 rpm about 340 W/kg at the rear (20 m/s of slip), a light wheelspin 100 ... 170, front axle locked at
  140 km/h about 300 (at 100 km/h when the pedal ramp has locked it), at 25 km/h about 70.
- **Strength** (`smoke_strength`) = ((P − min) / (`POWER_FULL` 300 − min))^`POWER_POW` 2 (0 below min, 1 above full)
  × lerp(`HEAT_COLD` 0.3, 1, heat), with min = `POWER_MIN` 70 W/kg × (1 − `HEAT_EASE` 0.5 × heat) (a hot tyre smokes
  more easily). Over-proportional: half the excess power gives a quarter of the smoke.
- **Tyre heat** (`SmokeSource.Heat`, 0 cold ... 1, per axle; the physics has one force per axle, so both wheels of an
  axle share it): dh/dt = min(P / `HEAT_REF`, `HEAT_RATE_MAX`) / `HEAT_UP` × (1 − h) − h × (1 − min(P / `HEAT_REF`, 1))
  / `HEAT_COOL` (`HEAT_REF` 300 W/kg, 1.5, `HEAT_UP` 0.6 s, `HEAT_COOL` 3 s): a sustained full burnout heats to 0.8
  in 1 s and 0.96 in 2 s, a hard slip does not cool, without slip the heat halves in about 2 s. Heat alone emits
  nothing (no slip, no puffs); its effect is that the smoke builds up over a sustained slip and that a hot tyre smokes
  again at once. Stepped once per drawn frame by the renderer (one `Heat` per car key in `CarParticles.heats`), reset
  when the car's `race_tick` goes back (reset, restart) or it jumps (`JUMP`).
  Result (Viper, `verify/particles.gd`): a light wheelspin (5 m/s) makes nothing, a full burnout dense smoke; a full
  brake from 140 km/h heavy smoke building up, from 25 km/h none; a light launch (≈ 9 m/s of slip for 1.5 s) a brief
  thin haze.
- **Dust and stones:** a rear wheel whose contact point lies beyond the verge of the car's node on a side with a
  shoulder surface (`surface_l` / `surface_r` ≠ 0, as `CarModel._road_edges`, per wheel). Dust = (speed share
  (`DUST_V_MIN` 4 ... `DUST_V_FULL` 30 m/s))^`DUST_POW` 1.5 + `DUST_SLIDE_BOOST` 0.5 × slide share: over-proportional,
  so almost nothing when slow (30 km/h: 0.03) and a trail when fast (100 km/h: 0.65), × the track's **dryness**
  (below); stones from `GRIT_V_MIN` 6 to `GRIT_V_FULL` 40 m/s. Dust colour and dryness per track (`DUST_TRACKS`, full
  name first, then the two-letter prefix; `dust_for`, `dust_dry`).
- **Snow grains** instead of dust and stones where the ground under the wheel is snow. The surface table has no snow
  entry (AL3's shoulder entries are a low-grip gravel, toolkit docs/EXE.md "Surface table"), so snow is read from the
  drawn ground: the skid marks' `TrackSurfaces.lookup` (track_surfaces.gd, see "Skid marks": the TRI terrain strip
  under the rear wheel's contact point and its texture's colour class) says snow. Every other class on a loose
  shoulder (dirt, and also a hard-looking texture such as TR3's grey shoulder: the game's surface value says loose
  ground) gives dust and stones; the lookup has no grass / gravel distinction (both "dirt"), so the dust colour stays
  per track. Strength linear in the speed (`SNOW_V_MIN` 3 ... `SNOW_V_FULL` 30 m/s) + the slide boost as dust; the
  renderer emits by ground distance, so the grains per second grow with the speed squared. Roadside snow is packed:
  no snow dust (the snow puffs of 2026-12-12 ... 13 are gone, decided by the owner 2026-12-13).
- **Where the puffs start** (the source's `base`): on a shoulder the DRAWN ground under the rear wheel, the height of
  that terrain strip from the same lookup (the terrain beside the road lies off the physics plane the wheel rides on:
  on the AL1 shoulder about 0.1 m on average, measured by `verify/particles.gd`); no strip found (no glb, a transparent
  strip, beyond the terrain) the contact point + `NO_TERRAIN_LIFT` 0.25 m. Dust (0.08 m), the stone emitters (0.1 m)
  and the snow grains (0.12 m) start a little above it (half a start puff lies in the ground and is faded by the depth fade). On the road the contact
  point (the drawn road strips are the physics planes; tyre smoke keeps `lift` 0.15 m). Until 2026-12-13 snow came
  from an own list of snow textures on the strip right beside the road and dust / snow were lifted 0.25 / 0.35 m
  above the contact point instead.
- **Crash smoke** (the game's, toolkit docs/EXE.md "Crash mode"): crashed, the crash body slower than `CRASH_V` 8 m/s
  (|v.x| + |v.y| + |v.z|, `0x1d7a1`) and not on its wheels (body up · world up ≤ `CRASH_UPRIGHT` 0.7; in the game a
  car resting on its wheels drives on, which clears the smoke). Rises from the CFM effect point `smok` (car_mesh.gd
  `smok`, EXE `+0x616`); traffic models without it use `CRASH_FALLBACK` of the model box. For every car.
- Nothing in the air (`on_ground` false), no tyre effect in a crash; a car that moved more than `JUMP` 5 m in one
  frame (reset, restart) emits nothing that frame.

### Emission by slip distance

Per wheel and effect the renderer sums the distance the tyre surface slid over the road this frame (|slip| × dt;
dust and powder: the ground speed × dt) and emits one puff every `spacing` m of it (smoke 0.07 m), carried over between
frames. Each puff is placed where it was due along the contact point's path of this frame (lerp of last and this
frame's contact point) and pre-aged by the rest of the frame. So the plume has no gaps at any speed, and a standing
burnout (contact point still, slip 20 m/s) emits up to 2 × 20 / 0.07 = 571 puffs per second and builds a dense cloud
from many fine puffs.
**Tyre smoke by strength** s: the spacing is divided by lerp(`SMOKE_RATE` 0.6, 1, s) (not far below 1: fewer puffs
would show as separate blobs), the opacity × lerp(`SMOKE_ALPHA` 0.15, 1, s), the size (birth and end) × lerp(`SMOKE_SIZE`
0.8, 1.15, s) (per puff in CUSTOM.w, read by assets/fx/puff_process.gdshader); below `SMOKE_EPS` 0.01 no puffs at all. Crash
smoke is emitted by time (`CRASH_RATE` 22 per s). A puff starts with `inherit` of the contact point's velocity, a push
along the slip (`push` × slip, at most `push_max`; dust and powder: thrown backwards by the ground speed), `up` m/s
upwards and a little random (± `spread`, default 0.1 m/s, `jitter` m in place); then it relaxes towards its drift (the shared `WIND`
plus its rise) at the rate `drag` (1/s), so the push is gone in about 1 / drag s. No turbulence, no random spread.
**Dust by strength** s (× the track's dryness): the spacing is divided by lerp(`DUST_RATE` 0.15, 1, s), the opacity ×
lerp(`DUST_ALPHA` 0.25, 1, s), no puffs below `DUST_EPS` 0.02 (with `DUST_POW` above: almost nothing at 30 km/h).
Pools: smoke 8192, dust 2048, powder 512, crash 1024 particles (GPU buffers, processed and
depth-sorted every frame).

### Dust clouds

Dry dust from a loose shoulder makes big, airy clouds as in a rally (the owner, 2026-12-13: the earlier flat veil lay
in the ground and was too opaque): the wheels kick the dust up and out to the side, it rises, then hangs and drifts
with the wind. Few large, very transparent puffs (`FX.dust`). Reworked again 2026-12-13 (clips6 review: in the chase
view the dust lay as a haze over the player's own car, which inherited 0.9 of the car's speed, and the flipbook
looked lumpy and low-resolution on 10 m quads):
- **Start:** just behind the rear wheel (`back` 0.5 → **0.7** m, `lift` 0.3 m, ± `jitter` 0.3 m), moved `out_off`
  0.6 m **outward** (away from the car's centre line, on the wheel's side); velocity `inherit` 0.9 → **0.65** of the
  wheel's velocity, `out` **2.5 m/s outward** × 0.5 ... 1.5 per puff (replaces the random ± 2 m/s sideways; `spread`
  0.6 m/s remains), `up` 2 → **3 m/s**, no backward `push`.
- **Rise and hang:** drag 0.45 /s (the start speed fades over about 2 s: about 5 m outward, 6 m up), then `rise`
  0.1 → **0.25** m/s (× 1 ± `RISE_VARY`) and the shared `WIND`. Life 5 s.
- **Size:** quad 2.5 → 10 m with `grow_pow` 0.35 → now **1 → 10 m**, `grow_pow` **0.6**: a young puff near the car is
  small (about 2.5 m after 0.3 s instead of 5 m) and grows big once it is beside and behind the car; `aspect` 1.2 × 0.9.
- **Car stays clean:** the small young puffs, the outward start and a slower fade in (`fade_in` **0.15 s**, the
  shared `FADE.x` 0.06 s for the other effects) keep the cloud off the car. A rough screen-space model of the chase
  view (puffs as soft discs, composited over the car's screen box) gave a veil over the car of 0.21 for the clips6
  values and about 0.003 for these.
- **Transparent:** peak opacity `alpha` 0.1 → 0.05 → **0.025** per puff × lerp(`DUST_ALPHA` 0.25, 1, strength)
  (the owner, twice: 50 % more transparent; the last time judged by how the OPPONENTS' dust looks in a pack, where
  several cars' clouds overlap, not by the own car's). Spacing 0.8 m / lerp(`DUST_RATE` 0.15, 1, strength): at 90 km/h on TR1 about 15 ... 25 puffs
  per second per rear wheel; below `DUST_EPS` 0.02 (slow) no puffs at all.
- **Texture (own, soft):** dust no longer uses the smoke flipbook (`FX.dust.soft_tex`, assets/fx/puff.gdshader
  `soft_mode`): a round body falling softly to 0 at the quad's inscribed circle ((1 − r²)^1.6, no rim) × a
  high-resolution, low-frequency noise (`_dust_texture`: `DUST_TEX_SIZE` 512 px seamless FastNoiseLite simplex fbm,
  frequency `DUST_TEX_FREQ` 0.006 per px = about 3 shapes across, `DUST_TEX_OCT` 4 octaves at gain `DUST_TEX_GAIN`
  0.42: large soft shapes, little grain, no billows; one channel, mipmapped, linear filtering with mipmaps, not
  compressed), sampled at `DUST_SCALE` 0.45 repeats per quad side and scrolled slowly per puff, density × mix(`DUST_MOD`
  0.35, 1.45, noise) × 1 ± `DUST_FINE` 0.12 of fine grain (the erosion noise's detail channel). The **dissolve** is
  the erosion as before (threshold `erode` 0.04 → 0.5 along age^`ERODE_POW`), with a wide edge (`DUST_EDGE` 0.35): the
  thin parts fade first, softly, without hard rims.
- **Light:** flat (`contrast` 0, no six-way maps): the sun × `flat` 0.95 plus the sky ambient (`sky` 0.9 / 1), × 1 ±
  `DUST_SHADE` 0.12 from the puff's bottom to its top (world up in the quad's frame); tint = the track's dust colour
  towards white by `DUST_LIGHTEN` 0.45.
- **Near the camera:** the dust material moves the camera fade out by `near_size` 0.3 → **0.15** × the quad side (the
  young puffs are smaller now; 0 for the other effects). `soft` 0.8 m depth fade against the ground.
- **Dryness** (`SmokeSource.DUST_TRACKS`, × the dust strength, so rate and opacity):

| tracks | dryness | why |
|---|---|---|
| TR1, TR5, TR6 | 1.0 | desert: dry sand and dust, the big rally cloud |
| CL* | 0.6 | coastal: dry grass and earth |
| others (CY*, TR2 ... TR4, TR7: `DRY_DEFAULT`) | 0.6 | gravel and earth, no desert |
| AL* | 0.45 | alpine: damp earth and meadow beside the road (AL3's snow throws snow grains instead) |

- **Seen in the videos** (`workspaces/smoke/clips7/`): in the far chase view on TR1 at 85 ... 90 km/h the car stays
  clean; the dust is only a faint lightening at the lower right edge of the picture, because the puffs (at 0.65 of
  the car's speed, 7 ... 9 m/s slower than the car) fall behind the camera within about half a second. The hanging
  cloud is seen from behind (`--trailcam`, the far chase view of a car following 0.5 s behind, about 19 m): a soft,
  light, wide haze beside and behind the car, rising, without lumps or visible texels. Open: the chase view shows
  little dust at this opacity; more of it there needs the puffs to keep pace with the car (higher `inherit`), which
  puts them back between the camera and the car.
- The stones are unchanged.

### Snow grains

Packed snow on a snow shoulder (AL3) throws up fine crumbs, thrown and falling like the gravel stones (the owner,
2026-12-13, after the clips7 review: the clumps were too coarse; before that 4 ... 10 cm lumps, 3D, tumbling, renamed
from "snow clumps": `CLUMP_*` → `GRAIN_*`, `assets/fx/clump_process.gdshader` → `assets/fx/grain_process.gdshader`):
- **Emission** (`_emit_grains`): per rear wheel by ground distance in small **bursts**: one burst of `GRAIN_BURST` 6
  grains every `GRAIN_SPACING` 0.12 m / strength / LOD (clumps: one every 0.13 m, so about 6.5 × as many particles),
  at most 32 bursts per wheel and frame, at the base's path of the frame (`GRAIN_LIFT` 0.12 m up, `GRAIN_BACK`
  0.35 m back, ± 0.1 m sideways, each grain ± 0.08 m more), pre-aged like the puffs. Burst velocity: `GRAIN_INHERIT`
  0.7 (was 0.6; the stones 0.8) of the contact point's velocity, plus thrown backwards and up at `GRAIN_SPEED` 3.5 ...
  8 m/s (was 2.5 ... 6; the stones 4 ... 9) × lerp(0.6, 1, strength) and `GRAIN_ELEV` 15 ... 55° above the ground
  (was 50°), ± `GRAIN_SPREAD` 1.5 m/s sideways; every grain ± `GRAIN_JITTER` 0.5 m/s per axis around it (a spray,
  not a line). Size `GRAIN_SIZE` **1 ... 3 cm** (was 4 ... 10) × lerp(0.8, 1, strength). No puff budget (the meshes
  are cheap); the verify drive onto the AL3 snow (from 100 km/h, 47 ticks out) throws about 2200 grains.
- **Motion** (`assets/fx/grain_process.gdshader`, unchanged): gravity, air drag `GRAIN_DRAG` 0.4 /s, tumbling about a
  random axis (`GRAIN_TUMBLE` 3 ... 12 rad/s). Each grain carries its burst's GROUND PLANE (CUSTOM.x the plane's
  height at x = z = 0, COLOR.rg its slopes); when its lower side reaches it, it **lands**: it stops after a short
  slide and **crumbles** within `GRAIN_CRUMBLE` **0.12 s** (was 0.22; squashed flat, spread, then gone). At most
  `GRAIN_LIFE` 1.6 s (over a drop; was 2).
- **Landing height** (`_grain_ground`, CPU, once per **burst** at the emission, for the burst's velocity): the flight
  is known in closed form (gravity and linear drag, as the process shader: y(t) = y0 + (vy + g/k)(1 − e^(−kt))/k −
  g t/k, x(t) = x0 + vx (1 − e^(−kt))/k), so the time it reaches a plane is solved by a few Newton steps; the drawn
  terrain is looked up where it comes down (`TrackSurfaces.lookup`: the strip's height and the triangle's normal
  there), the plane through that point is solved again (`GRAIN_LAND_ITER` 2 lookups per burst), and that plane goes
  to the shader for all the burst's grains (they come down within a few decimetres of each other, where the terrain
  plane still fits). So the CPU cost stays that of the clumps (one solve per 0.12 m instead of per 0.13 m) for 6 × the
  particles. Without terrain at the landing point the plane through the wheel's base, tilted like the car. Measured on
  AL3 (`verify/particles.gd`): the landing point's terrain within 3 mm on average of the plane, 98 % of the grains
  over terrain within 5 cm (base plane: 3.6 cm on average, up to 28 cm).
- **Look:** one mesh for all: an icosahedron (20 faces, no subdivision at this size) with its vertices pushed in and
  out by noise (± `GRAIN_BUMP` 30 %), smooth normals; per grain a random size per axis and turn. Opaque, matte, lit
  by the scene (`GRAIN_COLOR` (0.86, 0.89, 0.95) white, slightly blue-grey, roughness 1), no shadow. No vertex
  colours: the particle COLOR (the ground plane's slopes and the size) would tint them black. Pool `GRAIN_POOL` 8192
  (was 1024).
- **Powder veil** (optional, `SNOW_POWDER`, default **off**; `fx.snow_powder` at runtime): a very faint (`alpha`
  0.06), very short (0.45 s) flat puff at the tyre above `POWDER_V` 25 m/s ground speed, with the dust's flat light.
- Check (`verify/particles.gd`, "snow"): grains thrown, no snow puffs, no dust, no stones on AL3's snow shoulder;
  every grain's flight (the shader's motion integrated on the CPU) comes down where the terrain lies within 5 cm of
  its burst's plane for ≥ 95 % of the grains over terrain. "dryness": the AL1 shoulder drive with the road named TR1 gives
  exactly dust_dry(TR1) / dust_dry(AL1) × the dust strength and more puffs.

### Budget and LOD

- **Per car:** at most `CAR_RATE` 600 puffs per second (all its wheels and effects) × its **LOD** (`lod()`): 1 up to
  `LOD_NEAR` 15 m from the camera, then 1 / (1 + (d − 15 m) / `LOD_DIST` 30 m) (45 m: ½, 75 m: ⅓), × `LOD_BEHIND`
  0.08 for a car more than `LOD_BEHIND_M` 4 m behind the camera's plane.
- **Shared:** all cars together get `BUDGET_RATE` = the smoke pool over its life (8192 / 4.2 s ≈ 1950 puffs per
  second). `share_budget()` (in `_process`, after main.gd has drawn every car) hands it out from this frame's demands
  for the next frame: a share of what is left in proportion to the LOD, what the satisfied cars leave goes to the
  others (a few passes); every car at most its demand and `CAR_RATE` × LOD. So the cars near the camera keep their
  full, fine plume when the whole field smokes, the far ones are thinned first.
- **Thinning** (`thin` = demand / allowance > 1): the spacing × thin, the puffs × min(√thin, `LOD_SIZE_MAX` 1.35) in
  size and × min(thin / size², `ALPHA_COMP` 2) in opacity: fewer, slightly larger and denser puffs, so a thinned plume
  keeps about its coverage (a distant car's plume looks coarser, which the distance hides).
- Check (`verify/particles.gd`, "budget"): 8 cars at LODs 1 ... 0.08 all wanting the most share exactly the budget,
  none above its LOD cap, the near car gets more than the far one, a car wanting little gets all of it; a burnout cut
  to ¼ of its rate emits about ¼ of the puffs.

### Lifetime curves (assets/fx/puff_process.gdshader, assets/fx/puff.gdshader)

- **Size** (quad side): `size.x` at birth to `size.y` at the end along age^`grow_pow` (< 1: fast at first, then slowly),
  × 1 ± `SIZE_VARY` per puff. The flipbook's own puff fills about 45 % of the quad at the first frames used and 85 % at
  the end, so the visible smoke grows from about 0.5 m to 5 m.
- **Opacity:** 0 at birth, fades in over `FADE.x` 0.06 s (per effect: × 1 / its life), peak `alpha` × lerp(0.6, 1,
  strength) (tyre smoke:
  × lerp(`SMOKE_ALPHA`, strength), see above), eroded over the life,
  faded out over the last `FADE.y` 25 %. Density comes from many overlapping puffs, not from a single one.
- **Erosion** (the dissolve the owner liked in the second round's variant A): alpha only where flipbook density ×
  mix(`NOISE_MOD`, noise) is above a threshold rising from `erode.x` to `erode.y` (per effect, `FX.<effect>.erode`)
  along age^`ERODE_POW`, with a soft edge
  `EDGE_SOFT`; the noise (own seamless fbm, `NOISE_SIZE` px, generated at start) scrolls slowly per puff. The thin parts
  go first, the puff tatters into wisps.
- **Rotation:** random start angle, slow spin (± `SPIN` rad/s). **Life:** × 1 ± 0.2 per puff.
- **Flipbook frame:** a random first frame in `FLIP_FIRST` (14 ... 22; the earlier frames show the round source of
  the simulation), then played to frame 63 over the life, the two nearest frames blended.

### Six-way lit flipbook (assets/fx/smoke_sixway_a.png, _b.png)

Baked by `tools/bake_smoke.py` (Blender, own work, ASSETS.md): a Mantaflow gas simulation of one puff (a 0.28 m sphere
bursting outwards for 10 frames, gentle turbulence field, vorticity, wavelet noise, slow dissolve, no gravity), 64
frames taken evenly from sim frames 6 ... 100, rendered with Cycles (orthographic camera, transparent film, a white
Principled Volume, isotropic scattering, 3 volume bounces) six times per frame with one white sun each: from the
right, top, behind, left, bottom, front (relative to the camera). Packed like Unity's six-way smoke:

| texture | R | G | B | A |
|---|---|---|---|---|
| `smoke_sixway_a.png` | lit from the right | from the top | from behind (light through the puff) | alpha |
| `smoke_sixway_b.png` | lit from the left | from the bottom | from the front (camera side) | 1 (spare) |

8 × 8 frames of 256 px (2048 px atlases, 3.4 + 2.2 MB PNG; imported VRAM compressed, high quality, with mipmaps, not
sRGB). Light values unpremultiplied (light per unit of coverage), one common scale so that the 99.5th percentile is 1,
gamma 2 encoded (stored √value, the shader squares); at thin edges (alpha 0.03 ... 0.3) blended towards the frame's
mean, so the unpremultiplied noise of almost empty texels does not show. Rebuild (about 8 min on a Radeon RX 9070 XT
with HIP: 3 min simulation at 112 voxels + noise ×2, 5 min for 384 renders at 96 samples; on the CPU much longer):

```
blender --background --factory-startup --python tools/bake_smoke.py -- fx
```

`--quick` (32 px, low resolution, about 1.5 min) checks the script; `--px=`, `--res=`, `--samples=` override frame
size, simulation resolution and samples for tests. Every other value is a constant at the top of the script.

**Shader** (`assets/fx/puff.gdshader`): a camera-facing quad turned by the puff's angle, **unshaded**: it lights itself from
uniforms that `CarParticles._light()` sets every frame from the scene (the sun's direction, its colour × energy, the
environment's ambient colour × energy; all linear), because Godot's per-pixel light loop and shadow lookup were about
85 % of the smoke's GPU time (see "Performance"). The sun lights a puff through the six maps facing it: weights =
the squared components of the sun direction in the quad's frame (x right, y up, z towards the camera; computed once
per quad in vertex()), so they add up to 1; × `SUN_GAIN` × the puff's **sun visibility** (COLOR.r): 0 for puffs
emitted on a tunnel node or a covered node (TrackModes `TUNNEL`, `COVERED_EXTRA`), 1 elsewhere, per car eased over
`SUN_VIS_TIME` 0.3 s. There is no shadow map lookup: the car's own shadow and shadows of bridges or trees no longer
darken the smoke. Point and spot lights are ignored (they added only 3 % before, so brake lights never tinted the
smoke). The sky ambient: the maps lit from world up give `SKY.y` (1), from below `SKY.x` (0.45). Soft against the
scene (depth fade over `SOFT_EDGE` 0.4 m), faded near the camera (`NEAR_FADE` 0.4 ... 2.5 m: no puff on the
windscreen in the cockpit view; the quad is parallel to the view plane, so the fade is per quad, and a quad nearer
than 0.4 m is collapsed in vertex() and costs no pixels), fogged by Godot. Colour per effect (material uniform
`tint`): tyre smoke a light, slightly bluish grey, dust the track's dust colour lightened, powder white, crash smoke
dark grey. Per material also `aspect` (quad width / height after the turn), `contrast` and `flat_light` (six-way
light against a flat level) and `sky`: all neutral (1, 1; 1; the shared `SKY`) but for dust and powder. The skid marks are drawn
before every other transparent thing (`render_priority` −10, see "Skid marks"), so smoke lies over them.

### Knobs

| Knob | Default | Effect |
|---|---|---|
| smoke_source.gd `HARD_SPIN_ANGLE`, `HARD_SPIN_V` | 30°, 30 km/h | hard spin gate: rear slip angle, speed |
| `LOCK_MU` | 0.625 | friction share of a locked axle (power) |
| `POWER_MIN` / `POWER_FULL` | 70 / 300 W/kg | friction power: no smoke below, full share at |
| `POWER_POW` | 2 | curve of the power share (> 1: over-proportional) |
| `HEAT_UP`, `HEAT_REF`, `HEAT_RATE_MAX` | 0.6 s, 300 W/kg, 1.5 | tyre heating: time constant at `HEAT_REF`, rate cap |
| `HEAT_COOL` | 3 s | tyre cooling time constant (none during a slip at `HEAT_REF`) |
| `HEAT_COLD` | 0.3 | smoke factor of a cold tyre (1 hot) |
| `HEAT_EASE` | 0.5 | a hot tyre smokes from `POWER_MIN` × (1 − this × heat) |
| `DUST_V_MIN` / `DUST_V_FULL`, `DUST_POW`, `DUST_SLIDE_BOOST`, `DUST_SLIDE_FULL` | 4 / 30 m/s, 1.5, 0.5, 150 | dust strength (speed share^`DUST_POW` + slide) |
| `GRIT_V_MIN` / `GRIT_V_FULL`, `SNOW_V_MIN` / `SNOW_V_FULL` | 6 / 40, 3 / 30 m/s | stones, snow grain strength |
| `CRASH_V`, `CRASH_UPRIGHT`, `CRASH_FALLBACK` | 8 m/s, 0.7, (0, 0.8, 0.28) | crash smoke condition, smoke point without `smok` |
| `DUST_DEFAULT`, `DRY_DEFAULT`, `DUST_TRACKS` | grey, 0.6; TR1/TR5, TR6 1, CL 0.6, AL 0.45 | dust colour and dryness (× dust strength) per track |
| `NO_TERRAIN_LIFT` | 0.25 m | puff base above the contact point on a shoulder without a terrain strip found |
| particles.gd `FX.<effect>.spacing` | smoke 0.07, dust 0.8, powder 0.5 m | slip / ground distance per puff |
| `FX.<effect>.life` | smoke 4.2, dust 5, powder 0.45, crash 4.5 s | life (× 1 ± 0.2) |
| `FX.<effect>.size`, `grow_pow` | smoke 1.1 → 5.5 m, 0.5; dust 1 → 10, 0.6; powder 0.35 → 1.3, 0.5; crash 1.2 → 6, 0.6 | quad size at birth / end, growth curve |
| `FX.<effect>.drag`, `rise` | smoke 4 /s, 0.15 m/s; dust 0.45, 0.25; powder 5, 0; crash 1.5, 1.3 | air drag, rise (× 1 ± `RISE_VARY` 0.7) |
| `FX.<effect>.inherit`, `push`, `push_max`, `up` | smoke 0.15, 0.12, 2 m/s, 0.2 m/s; dust 0.65, 0, 1, 3; powder 0.3, 0.05, 1.5, 0.3; crash 0, 0, 0, 0.8 | start velocity |
| `FX.<effect>.spread` | dust 0.6 m/s, else 0.1 | random sideways start speed |
| `FX.<effect>.out`, `out_off` | dust 2.5 m/s, 0.6 m; else 0 | thrown outward (× 0.5 ... 1.5), start moved outward |
| `FX.<effect>.fade_in` | dust 0.15 s; else `FADE.x` | fade in |
| `FX.<effect>.soft_tex` | dust on | own soft noise texture instead of the flipbook |
| `DUST_TEX_SIZE`, `DUST_TEX_FREQ`, `DUST_TEX_OCT`, `DUST_TEX_GAIN` | 512 px, 0.006, 4, 0.42 | dust texture (seamless fbm) |
| `DUST_SCALE`, `DUST_MOD`, `DUST_EDGE`, `DUST_FINE`, `DUST_SHADE` | 0.45, 0.35 ... 1.45, 0.35, 0.12, 0.12 | dust look: texture repeats per quad, density by noise, eroded edge, grain, shading along up |
| `FX.<effect>.alpha` | smoke 0.22, dust 0.025, powder 0.06, crash 0.45 | peak opacity of one puff |
| `FX.<effect>.lift`, `back`, `jitter` | smoke 0.15, 0, 0.12 m; dust 0.3, 0.7, 0.3 m; powder 0.08, 0.25, 0.08 m | start offset from the base |
| `FX.<effect>.erode` | smoke 0.08 → 0.66, dust 0.04 → 0.5, powder 0.15 → 0.85, crash 0.06 → 0.62 | erosion threshold at birth / end |
| `FX.<effect>.aspect`, `contrast`, `flat`, `sky` | dust 1.2 × 0.9, 0 (soft mode: flat), 0.95, 0.9 / 1; powder 1.3 × 0.6, 0.25, 0.9, 0.85 / 1; else 1 × 1, 1, -, `SKY` | puff shape (width × height), six-way light against a flat level, ambient |
| `FX.<effect>.color` | smoke (0.80, 0.82, 0.86), powder (0.95, 0.97, 1), crash (0.30, 0.29, 0.28) | colour (dust: per track) |
| `FX.<effect>.pool` | 8192 / 2048 / 512 / 1024 | particles of the shared emitter |
| `FX.<effect>.soft`, `near_size` | dust 0.8 m, 0.15; else `SOFT_EDGE`, 0 | depth fade; camera fade moved out by this × the quad side |
| `DUST_RATE`, `DUST_ALPHA`, `DUST_LIGHTEN`, `DUST_EPS` | 0.15 ... 1, 0.25 ... 1, 0.45, 0.02 | dust emission share and opacity by strength, tint towards white, no puffs below |
| `SNOW_POWDER`, `POWDER_V` | off, 25 m/s | optional powder veil at the tyre, from this ground speed |
| `GRAIN_SPACING`, `GRAIN_BURST`, `GRAIN_POOL`, `GRAIN_LIFE`, `GRAIN_CRUMBLE` | 0.12 m, 6, 8192, 1.6 s, 0.12 s | snow grains: ground distance per burst at full strength, grains per burst, pool, life, crumbling |
| `GRAIN_SIZE`, `GRAIN_COLOR`, `GRAIN_BUMP` | 1 ... 3 cm, (0.86, 0.89, 0.95), 0.3 | grain size, colour, irregularity |
| `GRAIN_LAND_ITER` | 2 | landing point solved against the terrain this many times (lookups per burst) |
| `GRAIN_SPEED`, `GRAIN_ELEV`, `GRAIN_SPREAD`, `GRAIN_JITTER`, `GRAIN_INHERIT` | 3.5 ... 8 m/s, 15 ... 55°, 1.5 m/s, 0.5 m/s, 0.7 | grain throw (per burst; jitter per grain and axis) |
| `GRAIN_LIFT`, `GRAIN_BACK`, `GRAIN_DRAG`, `GRAIN_TUMBLE` | 0.12 m, 0.35 m, 0.4 /s, 3 ... 12 rad/s | grain start offset, air drag, tumbling |
| `CRASH_RATE` | 22 /s | crash smoke puffs per second |
| `WIND`, `SPIN`, `SIZE_VARY`, `RISE_VARY` | (0.5, 0, 0.25) m/s, 0.3 rad/s, 0.3, 0.7 | shared wind, spin, per-puff variation |
| `CAR_RATE`, `BUDGET_RATE` | 600 /s, 8192 / 4.2 s | puffs per second per car (× LOD), of all cars together |
| `LOD_NEAR`, `LOD_DIST`, `LOD_BEHIND`, `LOD_BEHIND_M` | 15 m, 30 m, 0.08, 4 m | LOD by the distance to the camera, behind it |
| `LOD_SIZE_MAX`, `ALPHA_COMP` | 1.35, 2 | a thinned plume's puffs: size, opacity at most × this |
| `SMOKE_RATE`, `SMOKE_ALPHA`, `SMOKE_SIZE` | 0.6 ... 1, 0.15 ... 1, 0.8 ... 1.15 | tyre smoke emission share, opacity and size by strength |
| `SMOKE_EPS` | 0.01 | tyre smoke weaker than this emits nothing |
| `FLIP_FIRST` | 14 ... 22 | first flipbook frame |
| `FADE` | 0.06 s, 0.25 | fade in (s), fade out (last share of the life) |
| `ERODE_POW`, `EDGE_SOFT`, `NOISE_MOD`, `NOISE_SIZE` | 1.4, 0.2, 0.55 ... 1.35, 256 px | erosion |
| `SUN_GAIN`, `SKY`, `SUN_VIS_TIME` | 1, 0.45 / 1, 0.3 s | light; sun visibility change (tunnel) |
| `NEAR_FADE`, `SOFT_EDGE` | 0.4 ... 2.5 m, 0.4 m | camera fade, depth fade |
| `JUMP` | 5 m | a car moving further in one frame emits nothing that frame |
| `GRIT_AMOUNT`, `GRIT_LIFE`, `GRIT_SIZE`, `GRIT_SPEED`, `GRIT_DARK` | 20, 0.9 s, 7 cm, 4 ... 9 m/s, 0.45 | stones (as before) |
| `GRIT_LIFT`, `GRIT_BACK` | 0.1 m, 0.3 m | stone emitter above the base, behind it |

### Video recording (evaluation)

Smoke is judged by video, not by stills: a deterministic scripted run (main.gd) with Godot's movie writer, a fixed
60 fps (the 30 Hz physics then runs identically every time), then ffmpeg. Windowed runs on the author's PC only
through the workspace's `bg_godot.ps1` (no focus); the window renders off screen.

```
Godot --write-movie clips/burnout.avi --fixed-fps 60 --path . -- --track=AL1 --nopanel --seg=600 --launch=30 --clip=360
Godot --write-movie clips/brake.avi   --fixed-fps 60 --path . -- --track=AL1 --nopanel --seg=600 --speed=140 --brake --clip=330
Godot --write-movie clips/spin.avi    --fixed-fps 60 --path . -- --track=AL1 --nopanel --seg=600 --speed=100 --steer=1 --handbrake=25 --steerticks=45 --clip=330
Godot --write-movie clips/dust.avi    --fixed-fps 60 --path . -- --track=AL1 --nopanel --nodebug --seg=150 --speed=100 --steer=-0.5 --steerticks=10 --clip=330
Godot --write-movie clips/dustfast.avi --fixed-fps 60 --path . -- --track=AL1 --nopanel --nodebug --seg=150 --speed=130 --shotgo=1 --steer=-0.5 --steerticks=10 --clip=330
Godot --write-movie clips/dusttr1.avi --fixed-fps 60 --path . -- --track=TR1 --nopanel --nodebug --seg=250 --speed=130 --shotgo=1 --steer=-0.4 --steerticks=10 --clip=600
Godot --write-movie clips/dusttrail.avi --fixed-fps 60 --path . -- --track=TR1 --nopanel --nodebug --seg=250 --speed=130 --shotgo=1 --steer=-0.4 --steerticks=10 --clip=660 --trailcam=0.5
Godot --write-movie clips/snow.avi    --fixed-fps 60 --path . -- --track=AL3 --nopanel --nodebug --seg=36 --speed=100 --steer=-0.5 --steerticks=10 --clip=330
Godot --write-movie clips/field.avi   --fixed-fps 60 --path . -- --track=AL1 --nopanel --nodebug --field --race --launch=150 --clip=650
Godot --write-movie clips/al1_roll.avi --fixed-fps 60 --path . -- --track=AL1 --nopanel --nodebug --seg=300 --speed=70 --steerseq=-0.6:12,0.6:12,0:50,0.6:12,-0.6:12 --clip=420 --trailcam=0.6 --trailup=3
Godot --write-movie clips/al3_roll.avi --fixed-fps 60 --path . -- --track=AL3 --nopanel --nodebug --seg=300 --speed=55 --steerseq=-1:5,0:4,1:4,0:30,1:10,0:5,-1:6 --clip=450 --trailcam=0.6 --trailup=3
ffmpeg -i clips/burnout.avi -an -vf "scale=1280:720:in_range=pc:out_range=tv,format=yuv420p" -c:v libx264 -crf 23 clips/burnout.mp4
```

(`dustfast`: `--shotgo=1` keeps full throttle, about 110 km/h onto the shoulder, then 85 km/h on the gravel; without
it the car coasts after 1 s. The movie writer's AVI is full-range MJPEG: without `in_range=pc:out_range=tv` the
MP4 comes out as yuvj420p. `field`: the whole field's race start from the back of the grid, green light at frame 300; cut with
`ffmpeg -ss 4.6 ... -t 6`.) main.gd options: `--clip=<n>` a scripted run like `--shot` (with `--seg`, `--speed`, `--brake`, `--steer`) that quits
at drawn frame n without a picture; `--launch=<tick>` starts in N at full throttle and shifts up at that physics tick
(30 = from about 6000 rpm: 3.3 s of wheelspin with the Viper; without `--seg` the player starts on his grid place
and drives straight on); `--handbrake=<tick>` holds the handbrake up to that
tick; `--steerticks=<tick>` steers only up to that tick; `--steerseq=<v>:<n>,...` holds steering v for n physics
ticks each in turn, then straight on (keys: |v| ≥ 0.5 steers; onto the shoulder and back without a slide, the rolling
track clips `al1_roll` / `al3_roll`); `--trailup=<m>` raises the `--trailcam` camera by m and tilts it down at the
ground 12 m ahead (the tracks seen from above); `--trailcam=<s>` puts the camera where the far chase camera (mode 3) of a car following the player's
drawn path s seconds later would be (the dust cloud seen from behind, as when following an opponent on the shoulder;
the AI keeps opponents on the road, so the player's own cloud stands in for theirs); `--fxlog` prints the player's sources (incl. the friction
power, tyre heat and grip limits per axle) and emitted puffs every 10 frames (also headless, for numeric checks). The
movie is written at the window size (1600 × 900 through bg_godot.ps1), so ffmpeg scales it.

Seen in the videos of 2026-12-13 (AL1, Viper, chase camera): the burnout plume is continuous from the standing start
to 60 km/h, billowing, lit from above; the full brake from 140 km/h locks after about 1 s (the pedal ramps) and leaves a
dense cloud round the stopped car, with no pink tint from the brake lights; the handbrake spin leaves a long trail
along the slide, on the ground, with an uneven top. Not looked at: crash smoke, AL3 snow, fog, tunnels, night, the
cockpit view, several cars at once.

After the power / heat fine-tuning (videos of 2026-12-13, `--launch=15` light, `--launch=30` full, `--brake` from
50 and 140 km/h): the light launch (about 9 m/s of slip for 1.5 s) leaves a brief thin haze, then nothing; the full
burnout starts thin and builds a dense cloud within about a second, the plume thins out as the slip falls with the
speed (none from about 60 km/h); the brake from 50 km/h makes no smoke (the pedal ramp locks the wheels only at about
5 km/h); from 140 km/h the wheels lock at about 100 km/h and the smoke builds up to a heavy cloud (the car ends up on
the shoulder, so the last part is dust).

Refined 2026-12-13 (the owner: "now it looks really good and authentic"; wishes: tyre smoke a bit finer and lighter
with the same feel, dust clearly finer and more transparent, and the FPS drop when the whole field launches):
tyre smoke from more, finer puffs (spacing 0.15 → 0.07 m, size 1.3 → 6.5 m to 1.1 → 5.5 m, growth 0.45 → 0.5,
opacity 0.25 → 0.22, erosion end 0.62 → 0.66), a full burnout about as dense as before and slightly lighter; dust
half as opaque (0.38 → 0.19), smaller (1 → 4.5 m to 0.65 → 3 m), lower (up 1.2 → 0.5 m/s, rise 0.1 → 0, lift
0.35 → 0.25 m), shorter (2.6 → 1.9 s), more eroded (end 0.78), from more puffs (spacing 0.3 → 0.2 m). The friction
power × heat model is unchanged. Videos `workspaces/smoke/clips3/` (burnout, dust on the AL1 shoulder, field start).

Reworked 2026-12-13 (the owner: roadside snow is packed, no snow dust; dust too smoke-like): AL3 throws irregular
white clumps from the rear wheels that tumble, fall and crumble on the snow (many at 90 km/h, a few at 40 km/h as the
car slows on the snow); the AL1 dust is a pale, flat, wide veil low behind the car, visible at 110 km/h, faint at
85 km/h, almost nothing when slow. Videos `workspaces/smoke/clips5/` (dustfast as `dust.mp4`, snow).

Reworked again 2026-12-13 (the owner: dust flat and too opaque, dry dust should make large rally clouds; snow clumps
too big and bright, some floating): dust clouds and the dryness per track ("Dust clouds"), smaller, rounder, matte
clumps landing on the terrain at their own landing point ("Snow clumps"). Videos `workspaces/smoke/clips6/`
(dust_al1, dust_tr1, snow_al3 with contact sheets and crops): AL3 throws small light-grey lumps that land on the
snow and crumble, none visibly floating.

Reworked again 2026-12-13 (clips6 review: the dust veiled the player's car in the chase view and looked lumpy and
pixelated; dust 50 % more transparent; clumps too small and too few): dust from just behind the rear wheels with
less of the car's speed, thrown outward and up, small when young, its own soft noise texture, half the opacity
("Dust clouds"); clumps 4 ... 10 cm and 1.5 × as many ("Snow clumps"). Videos `workspaces/smoke/clips7/` (dust_tr1:
chase view, dust_trail_tr1: `--trailcam=0.5`, snow_al3; contact sheets and crops): the car stays clean, the cloud is
soft and light, seen mostly from behind; the clumps are visibly bigger and denser at 60 ... 30 km/h.

Reworked again 2026-12-13 (clips7 review: snow clumps too coarse; dust liked, but another 50 % more transparent,
judged by the opponents' dust in a pack): fine snow grains of 1 ... 3 cm in bursts of 6, thrown like the stones
("Snow grains"); dust `alpha` 0.05 → 0.025 ("Dust clouds"). Videos `workspaces/smoke/clips8/` (snow_al3,
dust_trail_tr1 with `--trailcam=0.5`; contact sheets and crops): a fine white spray of crumbs behind the rear
wheels that lands and vanishes, dense at 60 km/h, sparse below 30 km/h; the single car's dust cloud from behind is
now only a faint haze.

### Performance

Benchmark (main.gd `--fxbench=<from>,<to>`, physics ticks; vsync off, the viewport's render time measured): the
race start of the full field (8 cars, AL1, the player on the last grid place in the far chase view, all launching at
the green light, the player with a burnout), recorded from tick 145 (just before green) to 265 (4 s after). It prints
mean / p50 / p99 / max of the frame time, the particle step's CPU time (`CarParticles.step`, all cars), puffs per
frame, render CPU / GPU time (`RenderingServer.viewport_get_measured_render_time_*`) and the smoking cars, plus a
series of 30-frame means. Windowed only (the GPU time is 0 headless), on the author's PC through bg_godot.ps1:

```
Godot --path . -- --track=AL1 --field --race --nopanel --nodebug --launch=150 --clip=100000 --fxbench=145,265 [--noparticles]
```

Measured 2026-12-13 (Radeon RX 9070 XT, 1600 × 900, Forward+; ms, mean / p99 / max):

| run | frame | render GPU | particle CPU |
|---|---|---|---|
| `--noparticles` | 4.41 / 7.93 / 34.5 | 0.79 / 1.02 / 1.03 | 0.21 / 0.25 / 0.34 |
| before (lit shader, shadows) | 5.05 / 11.0 / 33.3 | 2.70 / 8.38 / 10.39 | 0.28 / 0.43 / 0.53 |
| test: + `shadows_disabled` | 4.87 / 8.33 / 31.8 | 1.85 / 4.83 / 5.61 | |
| test: `unshaded` (no light at all) | 4.78 / 8.33 / 29.9 | 1.15 / 2.08 / 2.22 | |
| after (unshaded, own six-way light, finer puffs, budget) | 4.71 / 8.33 / 20.6 | 1.31 / 2.91 / 3.07 | 0.31 / 0.40 / 0.72 |

The cost was the GPU, fill bound: up to 9.4 ms over the scene for about 1000 puffs per second at the start, of which
Godot's lighting of the transparent puffs (the directional shadow lookup about half, the clustered light loop with
the cars' head and brake lights most of the rest) took about 85 %; textures, erosion and blending about 1.2 ms. It
grows with the pixel count (4K: about 4 × 1600 × 900), so the drop was strong also on a fast GPU. After: at most
about 2.1 ms over the scene, with denser, finer smoke. The CPU side is small: about 17 µs per car and frame for the
sources and heat, 3.6 µs per puff emitted (a burnout at 571 puffs per second about 35 µs per frame at 60 fps); the
budget bounds it for a whole smoking field. The frame time's p99 of 8.33 ms in every run is the frame pacing, the
mean is CPU bound (AI and physics of 8 cars).

Dust clouds (2026-12-13, same PC): the field start (little dust) unchanged within noise: render GPU 1.24 / 2.71 /
3.00 ms with particles against 0.78 / 0.81 / 0.82 without (before the clouds 1.31 / 2.91 / 3.07), particle CPU
0.36 ms mean (0.23 without: the sources). A dust drive (TR1 node 250 at 90 km/h on the sand, `--fxbench=100,300`,
the dusttr1 clip's options without `--fixed-fps`): render GPU 0.82 / 0.98 / 1.02 ms against 0.68 / 0.71 / 0.87 ms
without: about 0.15 ms for one car's cloud (few large puffs: about 40 per second, at most about 200 alive). The
fill cost grows with the screen area the clouds cover; the budget and LOD bound the count, not the area.

Dust rework (soft texture, clips7; 2026-12-13, same PC): the field start render GPU 1.29 / 2.74 / 3.09 and
1.30 / 2.86 / 3.08 ms in two runs (before 1.24 / 2.71 / 3.00), particle CPU 0.39 / 0.35 ms mean (0.36): unchanged
within noise. The first run's frame p99 of 16.2 ms did not repeat (second run 4.82 / 8.33 / 22.9 ms, as before).

Not done: sparks on wall contact (TODO.md), a volumetric layer for dense clouds (TODO.md), wet / water spray.

## Skid marks

Reloaded drawing (`skid_marks.gd`, `SkidMarks`, one node in main.gd shared by the player and every opponent). Only
the **skid condition** is the game's: a wheel pair skids while `CarModel.skid_f` / `skid_r` hold (`0x671dc`: slide
amount `+0x405` / `+0x409` ≥ 60 with axle flag 1 or 2). Everything else is ours; nothing is taken from the game files
(no EA texture, the rubber pattern is procedural). A wheel marks while it skids, **or** while it rolls on loose ground,
**or** while it still carries dirt / slush onto asphalt (Rolling tracks below).

- **Strips:** per car and wheel (`main.gd SKID_KEY`, `Opponent.skid_key` + wheel key) one continuous strip from the
  contact patch (wheel centre moved inboard by half the tyre width, on the drawn, interpolated body), so it ends
  exactly under the drawn tyre. The strip's head follows the tyre every frame; a point is committed after `SEG_LEN`
  (at most one per drawn frame: 0.8 m at 48 m/s), on every node row where the road bends by more than `BEND_DEG`
  (crests, dips, banks) and every `BLEND_SEG` while the wheel's look is changing (see Transitions). Neighbouring points share their vertices (indexed triangles),
  so there are no overlaps and no seams (the old 0.4 m quads overlapped and showed darker seams on crests).
- **On the road:** points lie on the road surface as the track model builds it: straight from node row to node row
  (node + right × lateral, `SkidMarks.surface_at`, a bilinear patch per segment inverted by Newton). The virtual
  road planes (`TrackRoad.plane`) would not do: they part by up to ~4 cm at the node rows on crests (AL1 1427).
  The drawn road strips match these rows within 1.4 cm for 90 % of the lane vertices (AL1; 3 cm for 99 %; CL1
  < 1 cm). No fixed lift any more (was 2 cm): the shader lifts the mark by `NORMAL_LIFT` and pulls it towards the
  camera along the view ray by `PULL_BASE + PULL_PER_M × distance` (same screen position, nearer depth: no
  z-fighting, no visible floating). A contact point more than `AIR_GAP` above the ground (the road surface, off the
  road the terrain, below) marks nothing (in the air).
- **Off the road** (`SkidMarks.ground_at`): beyond the verge the virtual road surface goes on straight, but the terrain
  model there rises or falls away from it (AL3 21 … 23: +4 cm at 8 m, +10 cm at 12 m; TR3 24 … 28 left: +20 cm at
  12 m), so the marks sank into AL3's snow and cut off into TR3's shoulder. There the point's height and normal come
  from the TRI terrain strip under the wheel (the same `TrackSurfaces` search that finds the look, which now also
  returns the triangle's height and normal; a transparent strip or no strip: the road surface as before). Within the
  verge lines nothing changes. Road and terrain meet within ~1.5 cm at the verge line (TR3), not exactly, so the height
  is blended from the road surface to the terrain over `TERRAIN_BLEND` past the verge line (smoothstep; no step, the
  check: ≤ 4 mm per 2 cm across the boundary). Off the road the frame's move is probed every `TERRAIN_SEG` and a point
  is committed where the chord from the last point would leave the probed ground by more than `TERRAIN_TOL` (where the
  terrain bends: triangle edges, the node rows); the strip's vertices near or beyond the verge (`DRAPE_MARGIN` more
  than half the tyre width inside it) are put on the ground under them, so a strip lying across a bend or across the
  blend does not leave it. Checked: vertices and chord midpoints within 1 cm of the terrain (AL3 6 … 12 m right,
  TR3 8 … 12 m left; worst ~6 mm in TR3's blend). The air check measures against the same ground: a wheel whose
  contact point (on the physics' road plane) is under rising terrain, or just above it, still marks.
- **Breaks:** a wheel moving more than `PIECE_MAX` in one frame (reset, teleport) starts a new strip; `end(car)` (a
  car's reset, restart, new body, removal) ends that car's strips and keeps the marks; `set_road()` (a new track)
  clears everything. A strip tapers in over its first and out over its last segment.
- **Rolling tracks** (Reloaded, 2026-12-14; the owner: on loose ground every wheel leaves a track, not only a sliding
  one): per wheel, the condition is skidding (the game's) **or** loose ground under the contact point (the look's
  ground, see Surfaces: dirt or snow, the same decision incl. `VERGE_TRACKS` and the fallbacks) beyond the verge lines
  (`ROLL_WITHIN_VERGE` false: TR5's whole road texture is dirt by its colour, rolling tracks would cover the road; all
  other tracks have no loose ground within the verge lines) **or** asphalt while the wheel's Carry still runs its
  transition to asphalt (the dirt / slush the tyre picked up, see Transitions). Rolling tracks are weaker than skid
  marks: opacity factor `ROLL_INTENSITY` (0.5; skid marks 0.6 … 1) × a gentle speed factor (`ROLL_SLOW` 0.6 at a
  standstill up to 1 at `ROLL_SPEED_REF` 20 m/s, smoothstep; the speed from the drawn body's move between calls, so
  the call sites are unchanged), width `ROLL_WIDTH` × tyre width (0.85; skid marks 0.75 … 1), the rut shading
  (wall tilt, darker bottom) × `ROLL_RUT` (0.5), and no rubber on flat ground (in a rut the rubber look is grime and
  stays). Per vertex the slide share (`CUSTOM0.w`: 1 skidding, 0 rolling) is smoothed per strip over `ROLL_BLEND_S`
  (0.15 s), so a rolling track blends into a skid mark and back in one strip (opacity, width, rut, rubber).
  Back on asphalt without a slide the strip goes on only as the carried trace (the dirt / slush look weights fading
  over the pair's carry length: dirt 3 m, snow 1.5 m) and ends there with the usual taper; rolling on asphalt
  otherwise leaves nothing. A rolling track commits a point every `ROLL_SEG_LEN` (1 m; skid marks `SEG_LEN`; the
  other points, bends, terrain and blends, as for skid marks), so it costs fewer segments. Non-sliding wheels are
  probed every frame now (only within the verge with nothing carried a quick surface test and no terrain lookup:
  0.15 ms per frame for 8 cars rolling on the asphalt); a non-marking wheel's Carry follows the ground it is on.
  Seen in the clips of 2026-12-14 (AL1 gravel, AL3 snow, a raised follower camera): thin brownish lines in the gravel,
  grey-bluish pressed lines in the snow, clearly fainter than skid marks; the dust trace on the asphalt is short and
  pale.
- **Intensity and width:** from the slide amount, `k = (slide − SLIDE_MIN) / (SLIDE_FULL − SLIDE_MIN)` clamped to
  0 ... 1, smoothed per strip over `INTENSITY_SMOOTH_S`; opacity × `lerp(INTENSITY_MIN, 1, k)`, width = tyre width ×
  `lerp(WIDTH_MIN, 1, k)`.
- **Look:** a lit, alpha-blended shader (not unshaded): soft edges across the strip (`EDGE_SOFT`), lengthwise rubber
  streaks (value noise, `STREAKS`, `STREAK_LEN`, `STREAK_DEPTH`) and `TREAD_GROOVES` lighter groove lines. Its
  `light()` is the road's (`TrackMaterial.TRACK_SHADER`, Burley for the sun and lamps, the headlight branch of
  docs/LIGHTING.md 1.8), so a mark is lit exactly like the asphalt under it, at night and in the headlight beams.
  Transparent objects receive the sun's shadows in Godot's Forward+, so the car's shadow should fall on the marks;
  they cast none. `render_priority` −10: drawn first among the transparent things (they lie under everything else).
- **Surfaces, per wheel** (per vertex): the look follows what is visibly under each wheel's contact point, not the
  game's whole-car value (`CarModel.surface`: the car's centre beyond the verge, which the physics, the tyre sound,
  the shake and the rumble keep). So a car whose centre is already beyond the verge leaves rubber with the wheels
  still on the asphalt and ruts with the wheels on the shoulder, and the reverse. Looks: rubber = dark marks
  (`RUBBER_COLOR`, `RUBBER_ALPHA`); dirt = lighter brownish ruts (`GRAVEL_COLOR`, `GRAVEL_ALPHA`), the normal tilted
  at the rut walls (`RUT_TILT`) so the groove is lit on one side and shaded on the other; snow = pressed grey-bluish
  tracks (`SNOW_COLOR`, `SNOW_ALPHA`, the same rut shading, a faint tread imprint across the track every
  `SNOW_IMPRINT` m, `SNOW_IMPRINT_DEPTH`). The strip stays one continuous strip across grounds; the looks blend
  (Transitions).
- **Transitions and carry-over** (per wheel): every vertex carries look weights (rubber, dirt, snow; sum 1) and a rut
  depth 0 … 1 (`CUSTOM1`); the shader mixes the three looks by their weights (premultiplied by each look's alpha,
  so a faint look counts less in the colour) and tilts the normal at the rut walls by the rut depth. Without a rut
  the dirt look is the dust a tyre drags onto asphalt (`DUST_COLOR`, `DUST_ALPHA`, patchy by `DUST_PATCH`) and the
  snow look a wet slush trace (`SLUSH_COLOR`, `SLUSH_ALPHA`: whitish grey, low contrast); rubber in a rut is road
  grime pressed into the gravel or snow (it greys them). The weights come from a `Carry` per wheel (what the tyre
  carries; kept per strip key, so a skid that stops or a wheel in the air keeps it; `end()`, `clear()`/`set_road()`
  and a teleport drop it). When the wheel reaches another ground, the transition starts from the tyre's current
  look there and runs over the distance travelled on the new ground, per from → to pair `Vector3(cross-fade m,
  carry share, carry m)`: the share 1 − carry share goes over to the new ground's look within the cross-fade length,
  the carried share within the carry length (smoothstep each, so every weight moves monotonically); the rut follows
  the cross-fade (the ground's shape changes with the ground, only colour is carried). The transition starts where
  the wheel is first seen on the new ground: while a look is changing (or the ground under the tyre did), the frame's
  move is probed every `BLEND_SEG` (at most `BLEND_STEPS_MAX` probes) and a point committed at each probe, so the blend
  is drawn smoothly; a steady look costs one step per frame as before (no bisection any more). A wheel oscillating
  along an edge does not flicker: every ground change starts from the current weights (no reset, no jump), so a
  brief contact moves the look only a little; the change between neighbouring points stays within the steepest
  smoothstep slope × `BLEND_SEG` (1.5 / cross-fade × 0.1 m: 0.2 … 0.38; the check on AL1's asphalt ↔ dirt edge: ≤ 0.3). Unmarked distance (on the asphalt, in the air) counts too: a wheel that rolled
  10 m off the gravel before it slides again leaves no dust (with the rolling tracks the wheel marks the carried
  trace on the way anyway). The pairs:

  | from → to | cross-fade | carry share | carry | why |
  |---|---|---|---|---|
  | asphalt → dirt (`ASPHALT_TO_DIRT`) | 0.75 m | 0 | – | rubber does not stick to gravel: a short cross-fade only |
  | dirt → asphalt (`DIRT_TO_ASPHALT`) | 0.5 m | 0.6 | 3 m | the tread drags dirt and dust: the rubber mark starts dusty brown and turns to pure rubber over 3 m |
  | asphalt → snow (`ASPHALT_TO_SNOW`) | 0.5 m | 0.3 | 1 m | the tyre cuts ruts at once; the first metre is greyed by road grime |
  | snow → asphalt (`SNOW_TO_ASPHALT`) | 0.4 m | 0.7 | 1.5 m | packed snow / slush in the tread: a whitish, low-contrast wet trace (no rut, never brown) that dies out sooner than dirt, the dark rubber builds up behind it |
  | dirt → snow (`DIRT_TO_SNOW`) | 0.6 m | 0.35 | 2 m | mud in the tread browns the first snow ruts |
  | snow → dirt (`SNOW_TO_DIRT`) | 0.6 m | 0.25 | 1 m | snow grains lighten the first gravel ruts a little |

  Why snow is different: dirt and mud cling in the tread and keep shedding dust for a while, and dust on asphalt stays
  visible. Snow in the tread is packed or melting slush: on asphalt it is wiped out within a few tyre turns (shorter
  than dirt) and leaves water and a little white residue rather than a coloured deposit, so its trace is light,
  whitish grey and low in contrast. The rubber mark needs the tyre back on dry asphalt, so it builds up behind the
  slush. Going onto snow the soft ground is shaped at once (short cross-fade, the rut is there within 0.5 m); what the
  tyre brings along (road grime, mud) tints the first snow ruts.
- **Which look** (`track_surfaces.gd`, `TrackSurfaces`): the TRI terrain strip under the contact point (toolkit
  docs/FORMATS.md "Terrain chunks": per chunk of 4 nodes 10 strips, each with its own texture) and the class of that
  texture. Read once per track from the glb when the road is set (`SkidMarks.set_road`; the meshes
  `terrain_chunk_<c>_<s>_background/<texture>` and their cut pieces `…_over<k>`: triangles in Reloaded axes, a
  bounding box per strip) and cached for the session: 65 … 330 ms per track on the first load (the glb's JSON).
  Lookup per marking wheel and frame: only the chunk of the wheel's own segment (derived from the drawn car's
  segment, so the other leg of an overlapping hairpin, CL3 / AL2, is never found; not found there: the neighbouring
  chunk nearer to the segment), strips from the inside out (a shared edge belongs to the inner strip), bounding box,
  then the triangles in plan; the strip's height there must be within `HEIGHT_TOL` of the wheel's point (a tunnel
  roof, strip 0 in the tunnel node modes, lies over the road). No texture reads per frame. Fallback (no glb, a fully
  transparent texture, beyond the terrain, a strip the game does not draw): within the verge rubber, beyond it the
  node's shoulder surface of that side (0 rubber, else dirt).
- **Edge from the verge lines** (`SkidMarks.VERGE_TRACKS`, now only `TR3`): on tracks whose textures do not show where
  the road ends (TR3: grey stony gravel shoulders, by colour rubber like the asphalt), a wheel beyond the virtual
  road's verge lines (`TrackRoad.verge_l` / `verge_r` per node, interpolated along the segment: the yellow lines of
  the debug view) is on dirt, within them on asphalt, whatever the texture class; snow and the fallback (a
  transparent strip, no strip) keep priority. The transitions and the carry-over apply at these edges as at any other.
- **Classification** (`TrackSurfaces.classify`, per texture at load): the average colour (sRGB) of its opaque pixels
  (alpha > 0.5, at most ~4096 samples), as HSV: darker than `DARK_V` → rubber (tunnels, shadowed walls); at least
  `SNOW_V` bright with a saturation of `SNOW_S_MIN` … `SNOW_S_MAX` and no warm hue (`WARM_HUE`) → snow (snow
  textures carry blue / green shadows; concrete, paint and start lines are neutral grey; sandstone and cream walls
  are warm); more saturated than `DIRT_S` with a hue in `DIRT_HUE` (orange over yellow to green) → dirt (gravel,
  grass, sand); else rubber (asphalt, concrete, pavement, rock, wood, metal). No opaque pixel: clear (the fallback).
  `TrackSurfaces.OVERRIDES` (track → texture → class) holds the textures the rule gets wrong (24, checked by eye on
  every track's terrain textures 2026-12-13): AL2 / AL22 bridge truss, CY1 a light stone wall, CY2 a tunnel wall with
  yellow stripes and a light concrete barrier, CY3 a concrete wall with an orange stripe, TR3 a grey rock face, TR4
  the road, shoulders and walls under orange street light, TR6 wooden planks, TR7 a metal grate. Result: AL3's snow
  is `1/B`, `8/B`, `9/B`, `12/A`…`C` (its lanes `1/A`, `2/A`, `3/A` rubber), AL2 / AL22 `16/C`; city pavements and
  hard shoulders are rubber; TR5's road (`0/01A0`, an orange dirt texture) is dirt. The list per track:
  `verify/skid_marks.gd --classes`.
- **Fade:** per-vertex birth time against the marks' own clock (`now`): the opacity falls to `FADE_FLOOR` over
  `FADE_TIME` (smoothstep); old marks stay faintly.
- **Storage:** a ring of `PAGES` pages (one MeshInstance3D + ArrayMesh each, `PAGE_SEGS` segments, `PAGE_VERTS`
  vertices); new points go into the current page, only pages changed in a frame are rebuilt (deferred, once per
  frame). Capacity 80 × 512 = 40960 segments of up to 0.5 m (rolling tracks 1 m; old: 20000 pieces of 0.4 m). Raised
  from 40 pages with the rolling tracks: all 8 cars rolling along AL1's shoulders at 48 m/s add about 1560 segments
  per second (the ring holds 26 s of that; the player alone about 200 per second, over 3 minutes); more pages, not
  bigger ones, as a touched page is rebuilt whole. Memory: about 116 KB of CPU arrays per page (1280 vertices × 80
  bytes + indices), 9.3 MB for 80 pages (4.6 MB before), the GPU buffers of the filled pages about as much; up to 80
  small draw calls. When a page is started,
  the page `WRAP_AHEAD` places ahead starts fading out over `WRAP_FADE_S` (instance uniform `kill_t0`), so the oldest
  marks fade instead of vanishing. Cost (`verify/skid_marks.gd`, 8 cars × 4 wheels marking): about 0.4 … 0.6 ms per
  frame for draw (with the look lookup) + rebuild (2026-12-13 on the PC: 0.5 … 0.6 ms with the transitions, the
  version before them 0.6 ms in the same session; with the terrain following 0.6 … 0.7 ms, against 0.54 ms just before
  it: in that test a few wheels slide over AL1's left verge and now probe the terrain).

| knob | default | what |
|---|---|---|
| `SEG_LEN` | 0.5 m | longest segment of a strip |
| `SEG_MIN` | 0.05 m | shortest segment committed on a bend |
| `BEND_DEG` | 0.25° | extra point on a node row where the surface bends more than this |
| `PIECE_MAX` | 5 m | move per frame that starts a new strip |
| `AIR_GAP` | 0.25 m | contact point above the ground (road or terrain): in the air, no mark |
| `TERRAIN_BLEND` | 0.5 m | past the verge line: the ground goes from the road surface to the terrain |
| `TERRAIN_SEG` | 0.2 m | ground probe step off the road (steady look) |
| `TERRAIN_TOL` | 3 mm | a chord may leave the probed ground by this before a point is committed |
| `DRAPE_MARGIN` | 0.05 m | vertices put on the ground from half the tyre width + this inside the verge |
| `VERGE_TRACKS` | `["TR3"]` | tracks whose road edge comes from the verge lines, not the texture class |
| `SLIDE_MIN` / `SLIDE_FULL` | 60 / 150 | slide amount of the faintest / darkest mark |
| `INTENSITY_MIN` | 0.6 | opacity factor at `SLIDE_MIN` |
| `WIDTH_MIN` | 0.75 | width factor (× tyre width) at `SLIDE_MIN` |
| `INTENSITY_SMOOTH_S` | 0.08 s | smoothing of intensity and width per strip |
| `ROLL_INTENSITY` | 0.5 | opacity factor of a rolling track (loose ground, carried dirt; no slide) at speed |
| `ROLL_SLOW` / `ROLL_SPEED_REF` | 0.6 / 20 m/s | its share at a standstill, full from this speed (smoothstep) |
| `ROLL_WIDTH` | 0.85 | width factor of a rolling track (× tyre width) |
| `ROLL_RUT` | 0.5 | rut shading depth of a rolling track |
| `ROLL_SEG_LEN` | 1 m | longest committed segment of a rolling track |
| `ROLL_BLEND_S` | 0.15 s | smoothing of the slide share per strip (rolling ↔ skidding) |
| `ROLL_WITHIN_VERGE` | false | loose ground within the verge lines (TR5's road) takes rolling tracks too |
| `PAGES` / `PAGE_SEGS` / `PAGE_VERTS` | 80 / 512 / 1280 | ring size |
| `WRAP_AHEAD` / `WRAP_FADE_S` | 2 / 2 s | fade-out of the pages next in line for reuse |
| `PULL_BASE` / `PULL_PER_M` | 0.012 m / 0.0015 | depth pull towards the camera |
| `NORMAL_LIFT` | 0.008 m | lift along the road normal |
| `EDGE_SOFT` | 0.22 | share of the width over which the sides fade |
| `STREAKS` / `STREAK_LEN` / `STREAK_DEPTH` | 14 / 0.35 1/m / 0.25 | rubber streaks |
| `TREAD_GROOVES` / `TREAD_WIDTH` / `TREAD_DEPTH` | 3 / 0.035 / 0.25 | lighter groove lines |
| `RUBBER_COLOR` / `RUBBER_ALPHA` | sRGB 0.03 / 1.0 | asphalt |
| `GRAVEL_COLOR` / `GRAVEL_ALPHA` | sRGB (0.50, 0.41, 0.30) / 0.6 | gravel / dirt |
| `SNOW_COLOR` / `SNOW_ALPHA` | sRGB (0.52, 0.57, 0.68) / 0.75 | snow |
| `RUT_TILT` | 0.9 | normal tilt at the rut walls (gravel, snow) |
| `SNOW_IMPRINT` / `SNOW_IMPRINT_DEPTH` | 0.07 m / 0.25 | tread imprint in snow |
| `FADE_TIME` / `FADE_FLOOR` | 240 s / 0.45 | slow fade |
| `DUST_COLOR` / `DUST_ALPHA` / `DUST_PATCH` | sRGB (0.56, 0.47, 0.36) / 0.5 / 0.6 | dirt dragged onto asphalt |
| `SLUSH_COLOR` / `SLUSH_ALPHA` | sRGB (0.66, 0.68, 0.70) / 0.35 | snow / slush dragged onto asphalt or dirt |
| `ASPHALT_TO_DIRT` … `SNOW_TO_DIRT` | see Transitions | per from → to pair: cross-fade m, carry share, carry m |
| `BLEND_SEG` / `BLEND_STEPS_MAX` | 0.1 m / 64 | point spacing and ground probe step while a look changes; most probes per wheel and frame |
| `TrackSurfaces.HEIGHT_TOL` | 2 m | the strip's surface within this of the wheel's point (not a tunnel roof) |
| `TrackSurfaces.DARK_V` | 0.13 | darker average: rubber |
| `TrackSurfaces.SNOW_V` / `SNOW_S_MIN` / `SNOW_S_MAX` / `WARM_HUE` | 0.5 / 0.045 / 0.16 / 15 … 60° | snow: bright, slightly tinted, not warm |
| `TrackSurfaces.DIRT_S` / `DIRT_HUE` | 0.30 / 15 … 160° | dirt: saturated orange … green |
| `TrackSurfaces.OVERRIDES` | 24 textures | track → texture → class where the rule is wrong |

Check: `verify/skid_marks.gd --check` (crest, gravel, snow, per wheel, transitions, oscillation, terrain, TR3 verge
lines, rolling tracks, breaks, ring wrap;
see verify/README.md). Open: tuning by
eye in a race, at night and with the full field; the look of gravel marks was not checked on screen (assertions only);
a skid condition that drops for a single tick splits a strip (a short tapered gap); the car's shadow on the marks
was not looked at. Rolling tracks: not seen in a race with the full field (AI cars rarely leave the road); whether
TR5's road should take them (`ROLL_WITHIN_VERGE`); the short dust trace on the asphalt is pale (`DUST_ALPHA` ×
`ROLL_INTENSITY` × the carry share).
