# Lighting: tuning guide

The one place that lists every lighting knob of NFSSE Reloaded: where it lives, what it does, what it interacts
with, how to change it and how to check it. The research behind the values (why a class has its energy, how the
lamps were measured, Godot bugs worked around) stays in [GRAPHICS.md](GRAPHICS.md); this file only points there.

Everything here is Reloaded only: the original game draws every surface unlit at full brightness and paints its
lamps into the textures (toolkit/docs/EXE.md "Lights in the tracks").

File references give the identifier and its line as of commit `6ff9afd`; lines drift, search by identifier. Since
2026-12-06 the lighting code is out of `main.gd`: the scene light (sun, ambient, bloom, haze, LIGHT_SCENE and their
panel rows) is `scene_light.gd` (`SceneLight`, main.gd `scene_light`), the track shader and the emission
`track_material.gd` (`TrackMaterial`, main.gd `track_mat`), the panel rows of the pool and car lights
`TrackLights.add_controls` / `CarLights.add_controls`; references into these files and into main.gd give no line.

**Rule: every change to a lighting value, class, data file, slider or shader updates this file in the same commit**
(see the checklist at the end).

## 1. Architecture and order of operations

```
 SceneLight light_scene(track, variant) = LIGHT_SCENE[track]                per track and texture variant,
            <- DAY_SCENE[track] (day light, standard and R only, 1.1.3)
            <- LIGHT_PRESETS[preset of "<T>/<V>"] <- LIGHT_SCENE["<T>/<V>"]      constant (section 1.7)
            (ambient, sun, brightness, contrast, bloom, haze, haze_color,
             sun_rot, sun_color, ambient_color)
   │  apply_sun_dir():    sun rotation = LS.sun_rot (default SUN_ROTATION_DEG), before the track model loads
   │  scene_light():      ambient = AMBIENT_ENERGY × LS.ambient × "Ambient" slider
   │                      sun     = SUN_ENERGY     × LS.sun
   │  scene_brightness(): × LS.brightness × "Brightness" slider            (sun and ambient together)
   │  shadow_floor():     low sun: ambient <= (1 - d) × L, sun raised to keep L (d = "Low-sun shadow", 1.5.1)
   │  contrast_light():   effective c = clamp(LS.contrast + "Shadow contrast", -1, 1), keeps L constant
   ▼  apply():           env ambient (energy, LS.ambient_color), sun (energy, LS.sun_color), mirror env
                         ambient, car coat glint (car_sun)
 track surfaces  TrackMaterial: TRACK_SHADER (Burley diffuse, roughness 1, no specular; headlights: own term, 1.8)
   │  + TRACK_EMISSION on the textures listed in data/lights/emissive_<T>.json × "Light glow"
   │  roadside props (StandardMaterial3D): emission texture for the "sprites" of emissive_<T>.json
   │                   (animated: one per frame; static bitmaps and 3D models: one per material)
   ▼
 pool lights     track_lights.gd: POOL_SIZE OmniLight3D at the lamps of
   │             data/lights/{tunnels,street,fire,edge,signs,towers,foundry}_<T>.json
   │  energy = class energy × "Light strength" × outside/tunnel gain × file gain × pool fade × distance fade
   │           × flicker × animation frame gain;  colour = group rgb or the frame's (frame_rgb)
   │           off with "Track lights" / --nolights
   ▼
 car             car_mesh.gd lit shaders (Godot lighting: sun + shadows, ambient, sky / probe radiance, pool lights)
   │  + clear coat (COAT_F0 × "Coat reflection", Schlick; the same in every scene),
   │    through a soft knee on bright sky / scenery
   │    (COAT_KNEE, 0.05 by default, not deep in tunnels), sun glint (COAT_SUN_RADIANCE),
   │    metallic flakes (FLAKES_DEFAULT), tunnel look (TUNNEL_LOOK)
   │  + light reflections: the LIGHT_MAX nearest pool lights as spheres (LIGHT_GLSL, Karis, Fresnel)
   ▼
 car lights      car_lights.gd (section 1.8): on in dark scenes (LIGHT_SCENE "dark") and in tunnels (Auto: 0.5 s in / 0.5 s out)
   │  2 SpotLight3D headlights (low-beam projector, shadows of the car layer and HEAD_SHADOW_LAYER), lens glow,
   │  glare quads and fog cones (additive, per view; GLARE_LAYER),
   │  tail / brake glow (LAMP_GLSL in car_mesh.gd, emission), red SpotLight3D on the road behind the car
   ▼
 shadows         the sun: track, props via sun-facing copies, car
                 pool lights: the "Car shadows from lights" (8) contributing most at the car (and at least the
                 "Light shadow threshold" 0.05) cast the car's shadow only
                 (shadow_caster_mask = car layer; TrackLights.car_shadows, fades over SHADOW_FADE_TIME)
   ▼
 post            SceneLight.apply_post(): haze = exponential depth fog (density LS.haze, or LS.fog_zones at the
                 camera's segment, × "Haze"; colour = horizon skyline or LS.haze_color; the sky only by LS.horizon_fog); bloom =
                 glow of everything above GLOW_HDR_THRESHOLD (intensity GLOW_INTENSITY × LS.bloom × "Bloom"),
                 then the tonemapper: Look "Classic" linear (exposure 1), "Modern" (default) AgX at exposure 1.25
                 (1.11.7); the eye adaptation at long tunnel portals moves the exposure for a moment (1.11.3)
 PostFx          post_fx.gd (1.11): MSAA (+ alpha to coverage on the track shader's cut surfaces), SSAO (ambient
                 occlusion before the lighting sum), the road reflections (main camera, after the transparent pass, on
                 the road strips only, 1.11.8), the
                 sun glare (main camera, after the transparent pass, 1.11.9), the colour grade LS.grade after the tonemapper (Godot adjustments; Modern: × the base grade), the
                 vignette (Modern, main camera, before the tonemapper, 1.11.7)
   ▼
 cockpit         cockpit.gd (section 1.9): the 2D dashboard of camera mode 0 × the light measured by a probe in the
                 scene above (two white quads before the driver's eye in a 32 x 16 SubViewport: sun with shadows,
                 ambient, pool and car lights), normalised to the track's standard daylight, at most 1,
                 compressed to 1 - range × (1 - light) ("Cockpit light range", default 0.45)
```

Per frame (`main.gd` `_tunnel_light`): tunnel darkness of the camera (`TrackModes.tunnel_dark` ->
`scene_light.set_tunnel_dark`, 1.1.1), tunnel amount of the camera (`TrackModes.tunnel_amount`) ->
`track_lights.update` (pool assignment, fades, energies) -> `cockpit.update_light` (the dashboard's light, 1.9;
only with a dashboard export loaded) -> `car_mesh.set_daylight(1 - tunnel)` ->
`track_lights.car_lights(car position)` -> `car_mesh.set_lights` (reflection uniforms) ->
`track_lights.car_shadows(car position + 0.7 m up)` (which pool lights cast the car's shadow).
On a track change (main.gd `_on_track_selected`): `scene_light.start_track` (sun sliders reset, sun turned before the
props load), `track_mat.apply_to` (emissive materials, `set_glow`), `track_lights.load_track`, `scene_light.apply()`.

### 1.1 Scene light (sun and ambient)

Base balance (`scene_light.gd`, the comment above `SUN_ROTATION_DEG`): a level sunlit surface shows the texture's own colour,
`L = sun × sin(elevation) + ambient ≈ 1`. Defaults: sun 0.8 at 50° (sin 0.766), ambient 0.4, so L = 1.013; a
shadow keeps the ambient part (40 %). Look "Classic": linear tonemapper, exposure 1 (`SceneLight.build`): anything above 1
clips in the main view; what is above `GLOW_HDR_THRESHOLD` (1.3) also blooms (section 1.6). Look "Modern" (default since
2026-12-16, 1.11.7): AgX at exposure 1.25, calibrated so L ≈ 1 still shows about the texture's own brightness; above 1 it
rolls off instead of clipping. The scene light itself is the same in both looks. Ambient colour white
(`AMBIENT_COLOR`), not the sky; sun white from `SUN_ROTATION_DEG` (-50, 30, 0). A `LIGHT_SCENE` entry can set its
own `sun_rot`, `sun_color` and `ambient_color` (used by the texture variants, section 1.7). Standard tracks keep
the defaults, except two whose horizon shows the sun (2026-12-05, section 3.6): TR3 `sun_rot` (-12, -180, 0) (sun
rays from a cloud gap at the picture's right edge, mirrored: heading 180) and TR5 (-22, 0, 0) (the sun disc at x = 0,
mirrored: one whole sun at heading 0). Since 2026-12-16 the light stands on the painted sun (1.1.2; before: TR3 50°,
TR5 35° as a brightness compromise), with a larger `sun` factor so level ground keeps its brightness.

Sun direction live (2026-12-05): the panel's "Sun elevation" (2 ... 85°) and "Sun heading" (0 ... 359°) sliders
(`SceneLight.add_sun_controls`, step 1°) start at the scene's `sun_rot` (track + variant entry, else `SUN_ROTATION_DEG`) and go
back to it on every track or variant change (`reset_sun`). They put `x = -elevation`, `y = -heading` into the sun
(`sun_rot_with`); untouched (NAN), the scene's `sun_rot` is used bit-exactly. A move re-runs `SceneLight.apply`
(so `contrast_light`, the mirror's tunnel environment, the coat's glint and bloom / haze see the new elevation) and
turns the props' sun-facing shadow copies again from their rest pose (plants and bodies with depth only, see 1.5; signal
`sun_moved` -> main.gd `_turn_sun_shadows`, only when the rotation changed): the result equals that `sun_rot` written into `LIGHT_SCENE`. The sun's and ambient's energies stay the
scene's, so a lower sun lights level ground less (`L = sun × sin(el) + ambient`), exactly as a table entry would.
`--sunelev=<deg>` / `--sunheading=<deg>` replace the scene's values on every track (they persist across track changes
like `--haze`; the sliders reset to the option's value, not the scene's). Labels: "Sun elevation 12° (track 12°)".
Use them to find a `sun_rot`, then bake it into `LIGHT_SCENE`.

Order in `SceneLight.apply` (`scene_light.gd`):

0. `light_scene(track, variant)`: the track's entry with the day light (1.1.3) or the variant's preset and entry laid over it (section 1.7);
   "LIGHT_SCENE.x" below means this merged entry. `apply_sun_dir()` sets the sun's rotation (`sun_rot` with the
   "Sun elevation" / "Sun heading" sliders on top; also called by `start_track` from main.gd `_on_track_selected` before the model
   loads: the sun-facing prop shadow copies are turned at load, and again by main.gd `_turn_sun_shadows` when a sun
   slider moves).
1. `scene_light(track, ambient_k)`: `ambient = AMBIENT_ENERGY × LIGHT_SCENE.ambient × ambient_k`,
   `sun = SUN_ENERGY × LIGHT_SCENE.sun` (factors default 1.0 for unlisted tracks and the test ground).
2. `scene_brightness(track, brightness_k)`: `k = LIGHT_SCENE.brightness × brightness_k`; sun and
   ambient × k (ratio, i.e. shadow contrast, unchanged; L × k).
3. `scene_contrast` + `contrast_light` with `s = max(sin(elevation), 0.05)`,
   `L = sun × s + ambient` (after step 2), effective `c = clamp(LIGHT_SCENE.contrast + shadow_contrast, -1, 1)`:

       c > 0:  ambient' = ambient × (1 - SHADOW_CONTRAST_MAX_REDUCTION × c)
       c < 0:  ambient' = ambient + SHADOW_FLATTEN_MAX × |c| × (L - ambient)
       sun'    = (L - ambient') / s          (so L stays exactly; c = 0 returns the input unchanged)

4. Results go to `env.ambient_light_energy` (and `_color`), `sun.light_energy` (and `light_color`), the mirror's
   tunnel environment and `CarMesh.sky.sun_col` (coat glint). The panel labels show the intermediate and final values.
5. `apply_post()` (bloom and haze, section 1.6) runs at the end of every `apply`.

Examples (GRAPHICS.md "Light and camera"): default c = 1: ambient 0.08, sun 1.218; c = -1: 0.890 / 0.160;
TR3 with brightness 0.6 and c = -0.5: 0.327 / 0.288 (at 50° with TR3's sun factor 1.0 of before 2026-12-16; with
today's 3.684, `verify/shadow_contrast.gd` prints 0.722 / 1.061).

In tunnels the sun is NOT changed (the roof's sun shadow darkens them); only the ambient is lowered deep in long
tunnels (1.1.1). Anything that changes the scene light there must work relative to the `SceneLight.apply` result, not
to `AMBIENT_ENERGY` (comment at `_tunnel_light`).

### 1.1.1 Tunnel darkness (2026-12-07)

The game paints a roof's shadow into the textures under it (the road under a bridge, an arch or in a tunnel uses a
darker copy of the open road's picture). The toolkit's track glb (and the T / R variant textures) give such a copy
its bright open-road twin **only under bridges and arches** (CY1, CY2, TR1, TR5; toolkit `nfsse/painted_shadows.json`,
docs/FORMATS.md "Painted shadows"): there the real sun shadow alone darkens the road (with the painting, the painted
band and the offset real shadow made two dark bands). The long tunnels (AL1, AL3, CL2) keep their painting (`"keep"`
entries in the list), because their walls and ceiling are painted dark as well and a bright road under them did not
fit (AL3 seg 612).

On the open road of CY1, CY2 and CY3 the game paints the sun into the walls: bright pictures on the right, dark copies on
the left, and the wall's shadow as a band on the grass. AL1, AL2, AL22 and AL3 do the same with rock, meadow and tree
walls (AL3's left canyon wall is one of them), CL2 and CL3 with the grass on the left, TR6 with its left canyon wall. Since
2026-12-27 these 37 textures (14 on the city tracks, 20 on AL1 ... AL3, 3 on TR6) show their bright twin
as well (standard, T and R; hand-made list, toolkit `nfsse/painted_sides.json`), so the shade there comes from the scene
light alone (sun direction, sun shadow, ambient, 1.1 and 1.1.3), and a change of the sun moves it. CY1's striped
wall in the short underpasses is one of them. CL2 and CL3 keep their painted grass: with the bright pictures the slopes facing
the day sun were too bright and flat (the owner, 2026-12-27). The long tunnels' own pictures stay, and so does
AL2's dark rock foot on the right (`6/A000`, seg 232-395 and 1184-1351): it has no bright twin.
The same goes for the dark rock of CL1 ... CL3 and the painted forests of CL3 and TR3. All tracks are
reviewed; the others have no painted sun.

The darkening below is therefore **off** globally (`TUNNEL_AMBIENT_MIN` = 1.0) and only used where a track sets its
own value (`LIGHT_SCENE` field `"tunnel_ambient"`, inherited by the track's variants): **CY2 0.5** (first guess, to be
tuned in the game) for its 1058 m tunnel 592-767, which has painted lamps of its own (`tunnels_CY2.json`, 3.3) and
was as bright as the open road. The same value also darkens CY2's 71-73 m tunnels a little in their middle (dark
about 0.12 there, so the ambient is about 6 % lower; smoothstep 25 ... 75 m):

```
depth  = distance along the road from the camera to the nearer portal of its run of tunnel nodes (m)
         (TrackModes.tunnel_depth; runs of modes 4, 7, 9, 12, 13, wrapped on circuits; 0 outside)
dark   = smoothstep(TUNNEL_DARK_START_M, TUNNEL_DARK_START_M + TUNNEL_DARK_RAMP_M, depth)    (TrackModes.tunnel_dark)
ambient = SceneLight.apply's ambient × lerp(1, tunnel_ambient, dark)                       (SceneLight.tunnel_ambient)
         tunnel_ambient = LIGHT_SCENE "tunnel_ambient" of track / variant, else TUNNEL_AMBIENT_MIN (SceneLight.tunnel_amb_min)
```

With 25 m / 50 m and a value of 0.5 (CY2; elsewhere 1.0 = no effect): runs up to 50 m long (every underpass, arch and short tunnel: CY1 / CY2 / TR5 bridges 24 m,
TR1 arches 42 m, CY2 48 / 50 m) stay at 0; AL1's 72 m tunnels and the 71 ... 84 m ones (AL3, CY2, TR7) reach 0.12 ...
0.27 in the middle; from 150 m on the middle gets the full value. At most 0.05 change per quarter node (no steps). The
sun is not changed (its shadow does the portals); the sky picture, the pool lights, the emissive painted lights and
the car's lamps are not scaled, so deep in a tunnel they count for more. The car is lit by the same ambient (darker
with it); its tunnel look (`TUNNEL_LOOK`) still follows the tunnel amount. A value below 1 applies to every tunnel
of its track, also on top of painted dark pictures (with the first global try of 0.5: TR6 mine segment 320, screen
mean 32.4 -> 30.9). Per frame from the camera (`set_tunnel_dark`;
`apply` keeps the track's value in `ambient_track`); the mirror's tunnel environment copies it.

### 1.1.2 Sun and painted sun (2026-12-16)

Where the horizon picture paints a sun disc or a clearly placed glow, the scene's `sun_rot` puts the light on it, so
the light, the shadows, the coat's glint and the glare (1.11.9) all agree with the picture. The owner's decision
(2026-12-16, replacing part D's "glare_row" stopgap, which only moved the glare).

**Reference (elevation):** the picture's rows map to `tan(elevation) × rows_per_tan` (main.gd `_set_horizon_scale`,
the game's flat row drawing, toolkit EXE.md "Horizon"), and `rows_per_tan = 320 / tan(fov / 2) / row_scale` depends
on the view: chase views (fov 96) 144.1 rows per tan on the open roads, the cockpit (fov 85) 174.6 (circuits: the
same divided by the ring's `row_scale` 224 / (h − 3) instead of 2). So the same painted row is at a lower angle in the cockpit
(`tan` × 0.825: a disc at 21.9° in the chase view is at 18.3° in the cockpit). One light cannot sit on both; the
scene values use the **chase view** (fov 96, `HORIZON_GAME_FOV_DEG`, the game's default view):
`elevation = atan((horizon_row − sun row) / rows_per_tan(96°))`, heading = x / width × 180° (the 3.6 rule).
The glare does not use the light's elevation as such: `PostFx.sun_view_dir` maps it the way the picture is mapped,
`tan(el_view) = tan(el) × rows_per_tan(96°) / rows_per_tan(view)` (the sky material's meta `rows_per_tan_ref`, set
by `_set_horizon`), so it lands on the painted disc in the chase AND the cockpit view (checked: CL3 T seg 100 and TR5
seg 0, chase `--cam=3` and cockpit `--cam=0`, glare on / off crops: on the disc in all four). Shadows and the car's
glint follow the light, i.e. the chase view's sun; in the cockpit they are 0.3° (CL3 T) ... 4° (CY2 T) higher than the
painted sun there. A fov-consistent sky (rows per tan fixed at the chase value) would remove that, but would change the
cockpit's horizon against the game's; not done (owner's call).

**Brightness:** a lower sun lights level ground less (`L = sun × sin(el) + ambient`). Each moved scene gets a `sun`
factor × sin(old elevation) / sin(new elevation), so L stays what it was; faces turned towards the sun get brighter at
a lower sun (and darker at a higher one), shadows get longer. The low-sun floor (1.5.1) then works on the same L.

**Measurement:** `<T>_horizon.png` with the row / scale the game uses (open roads: JSON `horizon_row`, CL3 T the
standard's 64; circuits: the ring row, 3D ring scale), a disc = the centroid of its near-white pixels; a glow = the
centre of its brightest part on a posterized luminance map (judged by eye: several glows are wide bands). Every
standard, T and R picture was checked (R pictures equal the standard ones).

| Scene | Painted sun (chase / cockpit elevation, heading) | Light before (elevation, heading; sun factor) | Light now |
|---|---|---|---|
| TR5 | disc at x = 0, 21.9° (19.6 ... 24.0) / 18.3°, heading 0 (mirrored: whole) | 35°, 0°; 1.0 | **22°, 0°; sun 1.531** |
| TR3 | sun rays from the cloud gap at the right edge, 11.3 ... 12° / 9.3 ... 10°, heading 172 ... 180 (mirror fold) | 50°, 180°; 1.0 | **12°, 180°; sun 3.684** |
| CL3 T | disc at the sea line, x = 0, 2.1° (0.8 ... 3.6) / 1.8°, heading 0 (mirrored) | 6°, 0°; 1.6 (preset) | **2°, 0°; sun 4.792** |
| CL2 T | glow at the sea line, centre 3.9° / 3.2°, heading 46 | 6°, 44°; 1.6 | **4°, 44°; sun 2.398** |
| AL1 T | bright band 21 ... 23° / 18 ... 19°, heading 150 ... 215 (seam) | 20°, 169°; 1.6 | **22°, 169°; sun 1.461** |
| CY1 T | glow bands 16 ... 28°, brightest 20 ... 26° / 17 ... 22°, heading 105 ... 180 | 20°, 153°; 1.6 | **23°, 153°; sun 1.400** |
| CY2 T | bright cloud on the seam, 21 ... 29°, centroid 28.5° / 24.1°, heading 176 ... 182 | 20°, 179°; 1.6 | **28°, 179°; sun 1.166** |
| AL2 / AL22 T | glow dome above the peaks, 16 ... 26°, centre ≈ 20 ... 21° / 17°, heading ≈ 92 (brightest pixel 24.6°) | 20°, 93° | kept (within 1°) |
| AL3 T | red band above the peaks, 11 ... 14° / 9 ... 12°, heading ≈ 102 | 13°, 100° | kept |
| CL1 T | the whole sky glows: band 10 ... 18°, no disc | 18°, 65° | kept (light inside the band) |
| TR1 T, TR2 T | discs 12.1° / 10.0° and 11.5° / 9.5° (half behind the hills), heading 0 | 12°, 0° | kept |
| TR3 T | bright mist in the lake gap, 5.6° / 4.6°, heading 104 | 6°, 104° | kept |
| TR6 T | two glows: lit clouds 18 ... 21° (heading 75 ... 120) and the skyline glow 3 ... 8° (90 ... 150), no disc | 6°, 126° | **20°, 100°, sun 0.489** (owner, 2026-12-16: on the lit clouds instead of the skyline glow) |
| CY3 T, TR7 T | grey / overcast, no sun (CY3 T's brightest pixels are the picture's top rows) | 20°, 3° / 18°, 133° | kept |
| every other standard and R picture | day skies, CL2 / CL3 golden bands without a disc, TR4 night, TR1 a white cumulus (not a sun) | default 50°, 330° | kept |

Part D's numbers (1.11.9) were the brightest pixels; for glows the centre of the bright region is taken here (AL2 / AL22
T: 24.6° was the dome's top, its centre is at the light's 20°).

### 1.1.3 Day light (2026-12-27)

`DAY_SCENE` (scene_light.gd) lays the light of the day tracks and the night track TR4 over their `LIGHT_SCENE` entries: a
warm lower sun, a cool weaker ambient (shadows cooler and deeper), a thin haze, lamps that carry the night road.

It is a table of its own because the `"<T>/T"` entries and Remastered's look inherit the track's `LIGHT_SCENE` entry and
must not get these values. On the tracks of the table below, `LIGHT_SCENE` (the tables above and in 3.1 / 3.5) is therefore only
the base of the T variant (its cockpit reference included, 1.9) and of CL1's Remastered looks, and holds what day and T share (fog zones, grade, `road_gloss`):
tune the day in `DAY_SCENE`. TR4 and TR5 have no T; TR5's entry and TR4's `haze_color` and `cockpit` show nowhere.
"Before" below = the light until 2026-12-27, those `LIGHT_SCENE` values alone.

- **Where:** the standard textures and R (the same painted sky). Unchanged: every T variant, TR3, TR7, the test ground, and a
  track with a Remastered look while Remastered is on (CL1, "current" too; `SceneLight.look_track`).
- **How:** `light_scene` merges `day_fields(track)` = `DAY_PRESET` + the track's fields, so everything that reads the scene's
  light follows: props, cars and their coat glint, particles, mirror, road reflections, the props' sun-facing shadow
  copies. Nothing is tuned a second time.
- **Preset:** sun 38° high, (1.0, 0.95, 0.87); ambient factor 0.8, (0.82, 0.91, 1.0); no sun glare (these skies paint no
  sun). Light colours are less luminous than white (linear 0.90 and 0.79), so a tinted light at the old energies is
  dull; `"lit"` therefore gives the luminance of a level sunlit white surface, and `day_fields` works out the sun's factor:
  1.08 (before: 1.01). A level surface in the shade gets 0.25 (AL2, AL3 0.31) instead of 0.40.
- **Sun heading:** the brightest part of the painted sky. Most pictures repeat every 90°; of the equal headings the one with
  the sun beside the road most of the way, on CY2 / CY3 the one behind the car (from the side the street walls shade the
  whole road).
- **Haze:** AL1 ... AL3, CY1, TR2 had none because the skyline sample is a dark ground band (3.5); they get 0.0005 (5 % at
  100 m, 22 % at 500 m; AL1, which has the longest views, 0.0004) in the colour of the painted hills or low sky above it. On
  AL1, AL2, AL22 and CY1 the painted ground band gets the same haze (1.6 "Horizon haze"). The others keep 0.0006. AL2's lake zone lies
  over the thin haze, so its horizon fog has `dist` 2475 for the same amount (0.63).
- **Tunnels:** the ambient deep in a tunnel keeps the luminance `LIGHT_SCENE` gives it (`"tunnel_ambient"` is worked out by `day_fields`): several
  have no lamps.
- **TR4:** a bluish moon and ambient at half the light of before, and `"lamps"` / `"lamp_reach"`: the pool lights in the open × 3 in
  energy and × 1.5 in range (`TrackLights.scene_gain` / `scene_reach`; not the tunnel classes, and not the lamps' image in
  the car's paint). `road_gloss` unchanged. `"cockpit"` 0.6 instead of 0.3: the dashboard stays about as bright.

| Track | Elevation, heading | ambient / sun energy | lit | Haze, colour |
|---|---|---|---|---|
| AL1 | 38°, 288° | 0.32 / 1.49 | 1.08 | 0.0004 (0.29, 0.39, 0.53), horizon haze 1800 m |
| AL2, AL22 | 42°, 270° | 0.40 / 1.27 | 1.08 | 0.0005 (0.36, 0.43, 0.57), horizon haze 1200 m, lake zone as before |
| AL3 | 38°, 288° | 0.40 / 1.38 | 1.08 | 0.0005 (0.36, 0.43, 0.58) |
| CL1 | 38°, 130° | 0.32 / 1.49 | 1.08 | as before |
| CL2, CL3 | 35°, 85° / 86° | 0.32 / 1.60 | 1.08 | as before |
| CY1 | 38°, 265° | 0.32 / 1.49 | 1.08 | 0.0005 (0.56, 0.59, 0.60), horizon haze 800 m |
| CY2, CY3 | 38°, 190° / 198° | 0.32 / 1.49 | 1.08 | as before |
| TR1, TR6 | 38°, 135° / 130° | 0.32 / 1.35 | 1.00 (bright sand) | as before |
| TR2 | 38°, 222° | 0.32 / 1.49 | 1.08 | 0.0005 (0.36, 0.47, 0.55) |
| TR5 | 22°, 0° (its painted sun, glare kept) | 0.32 / 2.07 | 0.95 (was 0.86) | as before |
| TR4 | 50°, 330° (as before) | 0.22 / 0.64, ambient (0.75, 0.84, 1.0), moon (0.70, 0.82, 1.0) | 0.45 (was 0.85) | 0.0025 (0.08, 0.10, 0.16) |

Limits: a road in the shade of a rock face or a building is clearly darker than before (AL2 seg 1600, CY2 seg 330: half
or less), and house fronts turned away from the sun lose color (CY1 seg 60, left). SDFGI (1.11.10) follows by itself.
Check: `verify/day_light.gd`.

### 1.2 Track shader and emissive painted lights

All track surfaces except the roadside props (`prop_<i>`) get `TRACK_SHADER` (`track_material.gd`): albedo texture, Burley
diffuse, roughness 1, no specular, normal turned to the viewer (needed for the reflection probe). Since 2026-12-06 the
shader has its own `light()`: for the sun and every lamp except the car's headlights it is a copy of Godot 4.7's
`light_compute` with `diffuse_burley` (size A = 0; with SPECULAR 0 and METALLIC 0 Godot's GGX specular is exactly
0, so there is none): the same pixels as before (CL1 by day, TR3 and TR4 with their lamps: max 1 LSB). The
headlights (recognised by their `light_specular`, `CarLights.HEAD_SPECULAR`) get their own term, section 1.8. Since
2026-12-17 the sun's term goes through the low-sun face cap (`SUN_FACE_CAP` 10, `SUN_FACE_KNEE` 0.5, section 1.5.1):
a face gets at most about 10 × the sun of a level face, so a 2 ... 6° sun (whose energy is raised by 1 / sin(el))
no longer burns sun-facing walls white; every sun above about 20° is unchanged. Since
2026-12-16 the road strips themselves (not shoulders, walls, terrain) get the road variant with a weak gloss and a
roughness tag for the road reflections, section 1.11.8; every other surface is unchanged. Textures listed in
`data/lights/emissive_<T>.json` get the emissive variant (`TRACK_EMISSION`):

    mask     = smoothstep(threshold.lo, threshold.hi, sRGB luminance of the texel) × (inside uv box ? 1 : 0)
    EMISSION = texel colour × tint × mask × strength × "Light glow"

Strength above 1 is HDR: clipped at 1 in the main view but blooms there (section 1.6), kept in the car's
"Reflect scenery" probe, so paint and glass reflect the painted lamps. Emission lights nothing else (no GI). Details: GRAPHICS.md "Emissive painted lights".

Roadside sprites (`prop_<i>`) keep their StandardMaterial3D; animated descriptions listed under `"sprites"` in the same
file glow through the material's own emission (`main.gd` `_collect_prop_anim`, `TrackMaterial.sprite_emission`, operator multiply):

    mask     = smoothstep(threshold.lo, threshold.hi, max(r, g, b))           (HSV value, not luminance: neon)
             × smoothstep(saturation.lo, saturation.hi, HSV saturation)      (only with "saturation")
             × (inside uv box ? 1 : 0)
    EMISSION = texel colour × tint × mask × strength × "Light glow"           (one texture per frame, swapped with it; tint optional, ≤ 1)

Set on the glb material (frame 0, so it glows with "Animated props" off) and on the animated copy. Static props: an
entry with `"material"` (the glb material name of a static bitmap slot or a 3D model's texture) instead of `"descr"`
gets the same mask on its own picture, once per material (`TrackMaterial.static_sprite_emission`).

**Far glow** (`TrackMaterial.far_glow`, `FAR_GLOW_DEFAULT` 1, panel "Far glow" 0 ... 2, `--farglow=<k>`; 2026-12-05). Without it
a thin painted light seen from afar (TR4 obelisk stripes and barrier tubes at 100 ... 500 m) is averaged with its
dark surroundings by the texture's mipmaps: the sprite emission drops with the coverage, and on the track textures
the mask even vanishes (it is taken from the averaged texel, whose luminance falls below `threshold.lo`). Its
emission then stays below the bloom threshold (1.3, section 1.6): a thin line, no halo. Every emissive texture now
also has a **peak mip chain** (`peak_mips`: each level the per-channel maximum of its 2 × 2 source block instead
of the mean), so the light keeps its peak value at every distance:

    track (TRACK_EMISSION): peak  = texel × mask per texel (box applied, sRGB, `track_peak_emission`), sampled
                                    as uniform `emit_peak`
                            e     = e_old + far_glow × clamp(mip level, 0, 1) × (peak − e_old),  e_old = texel × mask
                                    (mip level from the UV derivatives × texture size: texels ≥ 1 px get e_old)
    sprites:                texture = mean chain + far_glow × (peak chain − mean chain), per byte, mip 1 and below
                                    (`far_glow_texture`, `compose_far_glow`; mip 0 is the same in both)

0 = exactly the old emission; 1 = the peak (a far light stays as bright as near, about 1 ... 2 px wide); above 1
extrapolates (brighter than the peak far away, clamped at 0 ... 255 for sprites). Near lights do not change at any
value (TR4 segment 300: the near obelisk's mean 122.0 at 0, 122.1 at 1). Cost: one extra texture per emissive
material / sprite frame, built at load (TR4: +≈ 100 ms for the 32 sprite textures); the slider recomposes the
sprite textures (≈ 20 ms on TR4).

### 1.3 Pool lights (track_lights.gd)

`POOL_SIZE` OmniLight3D, `light_specular` 0.5, follow the camera (shadows: only the car's, from a few of them, 1.5). Each frame the lamps of the nodes from
`seg - BEHIND_NODES` to the node where the road ahead of `seg` has run `fade_far()` m (42 ... 44 nodes at 250 m,
capped at `AHEAD_MAX`) are ranked by distance (lamps behind the camera × `BEHIND_WEIGHT`), lamps
at or beyond `fade_far()` dropped, knocked-over props' lamps dropped, the best `POOL_SIZE` get a light. A light leaving
its lamp fades out over `FADE_TIME` and only then moves (fade in from 0). A lamp in an off frame (frame gain 0) keeps
its light (energy 0, invisible), so blinking does not fade. Street lamps (`street_<T>.json`) are loaded only in a dark
scene (`TrackLights.street_on`: `LIGHT_SCENE` "dark" of track and variant, as for the headlights; since 2026-12-06):
on in TR3, TR4, TR7 and every T variant, off on the day scenes CL1, CY1-3, TR2 (standard and R). Energy per light (`update`, line 208):

    E = class.energy
      × TrackLights.strength                              ("Light strength", --lightstrength)
      × lerp(class.outside or OUTSIDE_GAIN, 1, tunnel)     (camera's tunnel amount 0 ... 1)
      × file gain                                         ("gain" of the data/lights/<kind>_<T>.json, default 1.0)
      × pool fade weight                                  (0 ... 1 over FADE_TIME)
      × (1 - smoothstep(fade_near(), fade_far(), distance camera -> light))   (FADE_NEAR / FADE_FAR × "Light distance")
      × flicker (fire: 1 - flicker × (0.5 + 0.25 sin t + 0.25 sin(2.37 t + 1.3)), t = clock × flicker_hz × 2π + phase)
      × frame gain (group "anim": frame_gain[frame of the sprite], frame 0 with "Animated props" off)

    colour = group rgb, or frame_rgb[frame] if the group's "anim" has it (TrackLights.anim_color, set every frame;
             the car reflection uses it too)

Range and attenuation come from the class (Godot omni falloff, roughly energy / d^attenuation, cut at range). The
light sits `inset` m from the painted lamp towards a point `TARGET_HEIGHT` (2.5 m) above the road centre.
Pool lights light everything with Godot's lighting: track, props (StandardMaterial3D) and the car (only with
"Car materials" on; off = the unlit car of the game).

### 1.4 Car reflections (car_mesh.gd)

`TrackLights.car_lights(p)` takes the pool lights with energy nearest the car, at most `CarMesh.LIGHT_MAX` (12),
and hands them as spheres: position = the painted lamp (no inset), radius = class `size`,
radiance = colour (linear) × class `radiance` × `E / class.energy`, w = class `length` (0 = sphere).
`CarMesh.set_lights` puts them in the uniforms `lr_n`, `lr_ps[LIGHT_MAX]`, `lr_cl[LIGHT_MAX]`; `LIGHT_GLSL` adds per light
and lobe (class base lobe; paint also the clear coat lobe, F0 0.04 at the coat roughness) Karis' sphere-light GGX
specular with Schlick Fresnel, capped at F × radiance, × "Lamp reflections" (`lr_k`, `LAMP_REFLECT` 0.8), as emission.
The lamp factor is on its own, not × "Reflections × k" (until 2026-12-16 it was × the reflection strength, i.e. 1).

Paint (rebuilt 2026-12-16 after the model of modern racing games): base coat = paint colour (diffuse) + metallic flakes
(`FLAKES_DEFAULT` 0.3: fine glitter around the sun's reflection up close, `FLAKE_CELL` 1.1 mm, fading into the sheen with
distance, GRAPHICS.md "Metallic flakes, fine glitter"); on top a clear coat with Schlick Fresnel, F0 `COAT_F0` 0.04 × "Coat reflection",
sharp, fed by Godot's specular path (the "Reflect scenery" probe, else the sky cubemap): near mirror at grazing angles.

Art-directed paint (2026-12-16, after the physical coat of 34e35ca was barely visible: the chase view mostly mirrors
dark road and grass, the smooth low-poly normals spread the reflection, the probe is 256 px). Like Forza / GT the
paint reflects more than a real coat would: "Coat reflection" (`COAT_SKY_GAIN`) 0 ... 3, default 3 =
F0 0.12 (1 = physical 0.04; at 2 the face-on panels mirror the probe twice as strongly). Since 2026-12-27
("probe at maximum", the owner's decision) the paint shows this real reflection alone, without the painted sky it had on top until
then, and so do glass and lamp lenses (`MAT_LOOK`; GRAPHICS.md "Probe at maximum"). The sky picture (`coat_sky_lod`: the track's horizon
picture mapped like the sky, main.gd `HORIZON_SHADER`; the test ground: a gradient `SKY_GRADIENT`; with Remastered the HDRI sky as
`remastered_material.gd` `SKY_SHADER` draws it, without its sun disc) is only read for the coat limit's estimate and for the
opponents' less blue sky (`sky_swap`).

The paint's base colour stays readable: it is only × (1 − the
coat's Godot reflectance), 12 % head-on at the default. The sun glint is the sun's image in the same coat (wider and
dimmer with "Paint roughness"), since 2026-12-16 (part E) tamed; part E's values, one lobe `COAT_SUN_SIZE` 0.06 rad
(today's shape and values follow below):

    g     = COAT_SUN_RADIANCE 25 × min(Schlick F at v·h, COAT_SUN_FRESNEL_MAX 0.25) × lobe × min(e, COAT_SUN_ENERGY_MAX 1.5)
    glint = coat × reflection strength × "Sun glint" × knee(g) × sun colour / e      (e = max channel of colour × energy)
    knee  = g up to COAT_SUN_KNEE.x 1.5, above: x + d / (1 + d / (y − x)), d = g − x, towards y = 4

Why: the old glint (radiance 100 × colour × energy × Schlick F: 4 head-on, up to 100 at grazing) made a large blown
white blot on the roof / boot against a low evening sun (CL3 T seg 100): the chase camera sees the roof at grazing
angles exactly there (F × 25), and the low-sun floor (1.5.1) raises the light's energy (CL3 T 7.1 since 1.1.2), which
the glint took over although the sun disc itself is not brighter. Now: day sun 0.8 head-on 0.8 (was 3.2), grazing
5 -> 3.0 (was 80); TR5 seg 0 roof 5.6 -> 3.1 (was 22); CL3 T at most 9.4 -> 3.4 (was ≈ 700): a small bright highlight
with a little bloom (threshold 1.3 × look exposure). "Sun glint" scales after the knee (3 = three times every value).
The flakes are unchanged. Before part E: radiance 100, no cap, no knee.

Since the paint rework (2026-12-18; merged with part E) the lobe is a small hot core plus a faint wide halo instead of
the 0.06 rad disc (as large as a headlight in a close-up): `COAT_SUN_SIZE` 0.022 rad at `COAT_SUN_RADIANCE` 160,
halo `COAT_SUN_HALO` 0.15 rad at 1.5 % of the core's peak. Part E's Fresnel and brightness caps apply unchanged; the
knee is the glint's own, `COAT_SUN_GLINT_KNEE` (11 towards 30) = part E's knee × the lobes' area ratio
(0.06 / 0.022)² ≈ 7.4, the same light into the bloom at the limit. The day sun's core (5 head-on, 6 ... 8 on a roof
in the chase view) lies below it, as tuned in the paint review; a low sun at grazing angles ends at 30 (60 without
the knee, 700 before part E). Not yet looked at in the game on the low-sun tracks (CL3 T, TR5, TR3) with the new
shape.

Every other sun highlight on the car the same way (2026-12-16, follow-up): a large blown blot on the Viper's rear
window remained at TR3 seg 0 (sun 12° behind the camera, energy 2.95 from the brightness factor). It was Godot's own
light specular (proved by A/B with `specular_disabled`: gone; coat sky / probe reflections unchanged): the glass
(roughness 0.1, GGX peak about 3000) and the paint's smooth layer (roughness 0, the coat's F0) × the light's full
energy. Now the car's lit shaders (body and tyres) use `render_mode specular_disabled`, and `SUN_SPEC_GLSL`
`sun_specular` adds the sun's specular of the base layer itself: GGX (alpha at least `SUN_SPEC_MIN_ALPHA`
0.0036), Smith-Schlick, Schlick F with the class's F0 and the roughness Godot's path has (the art-directed `MAT_LOOK` values on glass,
lenses and chrome, the rim's; paint: the coat's F0, only with "Paint roughness" above that floor, because at 0 the
glint's core is the sun's image in the coat and the floor's lobe was a second, wider one next to it), × N·L × min(sun brightness, `COAT_SUN_ENERGY_MAX` 1.5), through `COAT_SUN_KNEE` (1.5 towards 4), × "Sun
glint" × reflection strength × daylight. TR3 seg 0: the window shows a bright band instead of the blot; CL3 T seg 100
and TR5 seg 0 about as before (the knee'd highlight stays visible), CL1 seg 300 unchanged. Side effect:
opponents' headlights no longer put a Godot highlight on the car (the track lamps keep their own term, `LIGHT_GLSL`).
Since 2026-12-27 all sun highlights on the car (glint, flakes and these) are × the sun's shadow as drawn, added in
`light()` instead of as emission (GRAPHICS.md "Sun highlights in the shade"). Screenshot `vergleichE_TR3_Glas.jpg`.
Since 2026-12-17 the lit body and tyre shaders also have their own `light()` (`CAR_LIGHT_GLSL`, 1.8 "Headlights on
cars"): the car headlights' diffuse is capped there; every other light (sun, pool lights, red rear lights) gets the
Lambert diffuse Godot gave these materials before (pixel-identical in AL1 / CY1 daylight and the CY2 tunnel). The
lamp reflections (`LIGHT_GLSL`), the probe and the coat are emission / environment and do not pass through `light()`. Before 2026-12-16: coat f0 0.007,
f90 0.35 (`COAT_SKY_GAIN` 0.35), glint peak 3 × (1 ... 2). "Coat reflection" was 1.15 from
2026-12-16 to 2026-12-27.

Coat limit (`COAT_KNEE`, 2026-12-16; default 0.05 since 2026-12-27). At the same settings the paint on CY1 mirrored far more than on AL1, already at
the physical 1: CY1's sky is almost white-cyan near the horizon, the road light grey concrete and the buildings
light, so the probe returns much more light than AL1's deep blue sky, dark asphalt and grass, and the upward panels
(boot lid, roof) mirror that bright band. The coat therefore takes the reflected environment through a soft knee:
y' = y up to the knee k, above it k + (y − k) / (1 + (y − k) / k) (slope 1 at k, at most 2 k), y = the linear
luminance of the environment in the reflection direction. Godot's path reflects the probe, which a spatial shader
cannot read, so y is estimated from the sky as the probe sees it (`env_est`: the horizon picture mapped like
`coat_sky_lod`, plus the sky's horizon fog; below the horizon the picture's bottom rows; with Remastered's HDRI sky
its horizon × `SKY_GROUND_EST` 0.4, car_mesh.gd). The coat's F0 on Godot's path
is × y' / y; the coat's reflectance that darkens the base colour stays.
In every scene (until 2026-12-27 off in "dark" ones): the estimate is the scene's own sky. In tunnels it goes with the depth (none from 75 m on); the
factor is ≤ 1, so nothing gets brighter. Glass and lenses are not limited. The sun glint, the flakes and the lamp term (`LIGHT_GLSL`) are not limited.
At grazing angles the limit is weaker than y' / y (Godot derives f90 = min(50 f0, 1) from the scaled F0). Panel "Coat
limit", `--coatknee=<k>`, 0 ... 1, default 0.05, 0 = off (0.12 until 2026-12-27); in units of the horizon picture: with Remastered's
HDRI sky the knee is × `COAT_KNEE_HDRI` 2.5 (0.12 gives 0.3; at 0.12 the brighter HDRI clamped the clouds out of
bonnet and roof, review in `workspaces/paint-review/review.md`). From 9aaece7 until the coat fix (2026-12-18) the
default was 0.3 for both looks, and the classic roof / boot mirrored the picture's clouds near full strength. Measured (boot lid and roof, the paint pixels of a 120 ×
130 px box behind the camera's car, 1600 × 900; coat contribution = mean sRGB luminance minus the same picture with
`--coat=0`; the second number is the painted sky the coat had then):

| scene | physical 1 / 0, no knee | physical, knee 0.12 | +25 % 1.25 / 0.375, no knee | +25 %, knee 0.12 |
|---|---|---|---|---|
| AL1 seg 200 | 12.6 | 12.4 | 37.5 | 36.2 |
| CL1 seg 300 | 6.0 | 5.9 | 15.9 | 15.2 |
| CY1 seg 60 | 34.8 | 21.4 | 58.6 | 35.3 |

So at the defaults of the time CY1 is within 3 % of AL1 (it was 1.6 ×), AL1 and CL1 lose 1 / 255 or less. Knee 0.15 gives CY1
39.7, 0.1 gives 31.5. CY2 tunnel seg 636 (chase near): the frames with the knee at 0.12, with the knee off, and with
d7b2906's 2 / 1.5 are bit-identical apart from the HUD clock (measured with the coat's lamp cap of the time). Screenshots: `workspaces/postfx/shots/lookB5/` (`knee_*.jpg`, raw shots in
`raw/`).

Probe: Godot's `UPDATE_ALWAYS` needs the 256 px atlas
(larger atlases are refused with a warning), so it stays 256; GPU cost of the new paint at the AL1 field start
(`--fxbench=145,265`, 1600×900): 1.75 ms mean (1.70 with `--flakes=0`), frame time unchanged.

Lamp limit (the author, 2026-12-16: lamps in the paint must not get brighter). Two paths carry lamps into the paint:
(1) the lamp term above: under the Modern look (1.11.7: AgX, exposure 1.25) the same term stands out more than in
Classic (brighter mid-tones), so `LAMP_REFLECT` = 0.8; (2) the probe mirrors the emissive lamps (tunnel lamps,
street lamps, neon) in the coat. Until 2026-12-27 the coat's gain was therefore capped at 0.175 (`COAT_LAMP_GAIN`, the old f0 0.007 /
f90 0.35) in tunnels and "dark" scenes. The owner took the cap out: it belonged to the old paint with the painted sky on top, and at "Paint
roughness" 0.15 as well as 0.03 the share of blown-out paint pixels stays the same (GRAPHICS.md "The same paint in every scene"). The gain is now
the same everywhere. The measurements below are from before that, for the lamp term. Measured (CY2 tunnel seg 636, chase near, 1600×900; the region where the
lamp term adds > 8 / 255, 13432 px; sRGB luminance of the pixels, and of the lamp term alone = picture minus the same
picture with `--lampreflect=0`):

| CY2 tunnel | pixels mean / p99 | lamp term mean / p99 |
|---|---|---|
| before, Classic | 74.9 / 255.0 | 38.0 / 222.1 |
| before, Modern | 74.2 / 253.5 | 44.9 / 224.5 |
| now, Modern (0.8) | 63.1 / 244.8 | 33.7 / 216.2 |

TR4 night seg 1008 (4954 px; lamp term only, it has no "before" of its own): Classic 1.0 pixels 85.8 / 255.0, term
51.9 / 231.5; Modern 1.0 88.1 / 255.0, term 57.1 / 238.1; Modern 0.8 81.4 / 251.6, term 50.4 / 235.6 (the term's p99
is a little above Classic because the toe darkens the paint under it; the pixels are darker). Screenshots:
`workspaces/postfx/shots/lookB/` (`vergleichB_*.jpg`, raw shots in `raw/`).

Art-directed paint against 34e35ca (same seg, same mask: lamp term > 8 / 255, HUD excluded): CY2 tunnel seg 636 (1303
px) pixels 72.1 / 247.8, term 52.2 / 209.5, before and after; the whole frame is bit-identical, also with
`--lampreflect=0`. TR4 night seg 1008 (1287 px) pixels 82.1 / 224.1, term 58.8 / 207.1, before and after; the frame
differs in 180 px by at most 1 / 255 (run-to-run noise, the same between two runs of one build). Screenshots:
`workspaces/postfx/shots/lookB2/` (`vergleichB2_*.jpg`, raw shots in `raw/`).

Paint round 2026-12-18 (car fill light, paint floor, two-lobe sun glint, glass / lens / wheel
look, flakes, finer class maps; GRAPHICS.md "Car materials"): `LIGHT_GLSL` and the
tunnel look still get the old class values (`MAT_PARAMS`, the old wheel values), so the lamp term in the paint (and in
glass, lenses and rims) is exactly as bright as before; `LAMP_REFLECT` is unchanged. (Until 2026-12-27 the new terms were off in "dark" scenes and tunnels.) Measured
against 7b5319d (chase near, 1600×900, the car's box only, mask: lamp term > 8 / 255; pixels mean / p99, lamp term
mean / p99): TR4 night seg 1008 (1285 px) before 82.2 / 224.1, 58.4 / 207.1, after 82.6 / 224.1, 58.0 / 205.1; CY2
tunnel seg 636 (1314 px) before 70.7 / 247.9, 50.9 / 210.3, after 70.8 / 247.9, 50.7 / 210.0 (the pixels +0.1 ... 0.4:
the paint floor). Screenshots: `workspaces/modern-stabilize/shots/lamp_{old,new}_{TR4,CY2}[_0].png`.

Besides the lamps the lit car shaders have: Godot's sky / probe reflection (`SPECULAR` / `METALLIC` per class, the
coat via `COAT_F0` × "Coat reflection"), the coat's sun glint and flakes, the tunnel look (`TUNNEL_LOOK`: dark wall reflection and a top-down
ambient shade, faded in by `1 - daylight`), the car's own lamp glow (tail, brake, headlight lenses: `LAMP_GLSL`,
section 1.8). Details: GRAPHICS.md "Car materials",
"Light reflections on the car".

### 1.5 Shadows

The sun (`DirectionalLight3D`) casts shadows of everything: track, roadside props (one-plane bitmaps through a
shadow-only copy, `_add_sun_facing_shadow`) and the car. Sun knobs: table 2.1. The copy of a plant or a body with
depth faces the sun; the copy of a flat or built prop (sign, gantry, railing, lamp, banner) stays in its plane and has
a body of the picture's outline, so its shadow is not a hairline when the sun shines along the plane. Knobs:
`data/lights/prop_shadows.json`, per track by glb material name: the `turn` list and `fixed` with the body's depth in m
(0 = the plane alone). A larger depth makes the shadow of a prop that stands edge-on to the sun wider. After a change
run `verify/prop_shadows.gd`.

Pool lights cast the car's shadow only (`track_lights.gd` `car_shadows`, called from `_tunnel_light` after
`car_lights`): every pool light has `shadow_caster_mask = CarMesh.CAR_LAYER` (the layer the car's body, wells and
tyre meshes are on since the reflection probe), so nothing but the car is drawn into its shadow map: the track never
shadows itself or the car from a lamp, a lamp still lights through walls within its range. Each frame:

    score    = light_energy × omni_falloff(distance light -> car, range, attenuation)     (Godot's omni falloff:
               (1 - (d / range)^4)^2 × d^-attenuation; 0 beyond the range; dark lights 0)
    rank     = score × SHADOW_HYST (1.5) for a light already holding a shadow, else score; scores below the
               "Light shadow threshold" (shadow_min, default SHADOW_MIN_SCORE 0.05) are out, holders included
    holders  = the best "Car shadows from lights" (n, default 8, max SHADOW_MAX 16) by rank
    newcomer = gets a shadow only while fewer than n lights have one (a leaving shadow fades out first)
    opacity  = shadow weight (0 ... 1 over SHADOW_FADE_TIME 0.3 s) × "Light shadow opacity" (0.8); shadow_enabled
               only while the weight is > 0

The headlights are the exception: their caster mask also holds `CarLights.HEAD_SHADOW_LAYER` (props, section 1.8),
and the sun ignores that layer.

So at most n lights render a shadow at any time, a shadow never pops (fades in and out; a light that went dark loses
it at once, invisible), and two lamps of about the same strength do not swap back and forth. The threshold keeps
lights the car hardly sees from getting a shadow whatever n is: the score is the light's contribution at the car (1 =
a unit light 1 m away); at 0.05 a shadow would darken the car's surroundings by a few per cent at most (invisible).
Examples: a TR4 barrier tube (`edge_tube`, energy 5, range 16) 7 m away 0.67, 9.5 m 0.41, 13 m 0.12, 14.2 m 0.05,
15 m 0.02; a tunnel ceiling lamp (energy 2, range 14) straight above (6.3 m) 0.2, 9 m away 0.1, 12 m 0.02.
TR4 in the right lane (verify drive, nodes 30 ... 1000): the right tubes are 7 ... 9.5 m from the car, the left ones
14 ... 15.5 m (about the threshold); a tube holds a shadow in every frame a tube is above the threshold, about 1.2
holders per frame on average (0.8 of them tubes), up to 7 near the barrels and obelisks.

The shadow maps live in the positional shadow atlas (project.godot `rendering/lights_and_shadows/positional_shadow/`):
`atlas_size` 8192, quadrant subdivisions 2 / 2 / 3 / 4 (`atlas_quadrant_3_subdiv` = 4, Godot's default, since
2026-12-11; 3 before) = 4 / 4 / 16 / 64 cells of 2048 / 2048 / 1024 / 512 px. Godot 4 stores an omni shadow in two
neighbouring cells of one quadrant (dual-paraboloid layout: one hemisphere per cell; cube mode renders the 6 faces into
a temporary cubemap and copies them in), so the atlas holds 2 + 2 + 8 + 32 = 44 omni shadows: the 4 lights covering
most of the screen get 2 × 2048² (one hemisphere 2048 px across), 8 more 2 × 1024², the rest 2 × 512². Why 4 again:
the full field (8 cars, 16 headlight spots, 1 cell each, docs/AI_DRIVER.md "Full
field"; since 2026-12-15 32 more for the traffic, budget in 1.8) plus 16 omni shadows ("Car shadows from lights" max) need 48 cells, more than the 40 of 2 / 2 / 3 / 3; the
price: with more than 12 shadow-casting lights on screen the smallest ones get 512-px cells instead of 1024 (with the
default 8 omni shadows nothing changes unless many beams are near). Memory unchanged: 8192² × 16 bit (`atlas_16_bits`, default) = 128 MB.
(The two-cell layout is from Godot's source, light_storage.cpp `_shadow_atlas_find_omni_shadows`; not measured here.)
Cost: one shadow map per light with only the car in it (a few thousand triangles, cube mode = 6 faces), so 16 shadows
mean 96 small car passes per frame.
Bias: `SHADOW_BIAS` 0.05, `SHADOW_NORMAL_BIAS` 0.6 (Godot 0.1 / 1.0: the lower values keep the shadow at the tyres;
the track does not cast, so acne could only show on the car itself), `SHADOW_BLUR` 1.5 (a lamp is no point light).
Checked for TR4's low barrier tubes (0.5 ... 1.1 m above the road, about the height of the car's sills and windows):
long sideways shadow fans across the road from the car, no acne on the body, no gap at the car (one screenshot,
segment 300, 2026-12-05); the values stay.

### 1.5.1 Low sun (2026-12-05)

At a low sun (the T variants, 6 ... 20°) the car and the props cast no visible shadow. Measured (TR1 T, segment 79,
chase view, sun 12°, linear luminance of the same road patches with the sun shadow on / off, A/B in one run):

| | car-shadow patch | sunlit road (3 patches) |
|---|---|---|
| before | 0.822 | 0.942 ... 0.951 |
| depth bias × 5 (0.1) | 0.822 | 1.000 |
| TR1 at 50° (standard) | 0.402 | 1.000 |

Two causes, both proved by A/B:
1. **The lit road shadowed itself.** A level receiver's depth changes by texel / tan(elevation) per shadow texel,
   so the depth bias it needs grows with cot(elevation). `SUN_SHADOW_BIAS` was tuned at 50° (cot 0.84); at 12° (cot
   4.7) the blurred filter (soft shadows, blur 2.25) put a quarter of the sunlit road into its own shadow: lit road
   5.8 % darker with shadows on, i.e. a third of the remaining car-shadow contrast gone. A larger normal bias helps
   only slowly (0.5 -> 4: 5.8 % -> 0.9 %); the depth bias × 5 removes it completely without moving the car's shadow.
   First fix (2026-12-05 ... 12-17, replaced): the depth bias × `max(1, cot(el) / cot(50°))`, × 34 at 2°. Godot
   multiplies the depth bias by the blur, so at 2° (CL3 T segment 872, the slider minimum) the effective 0.68 × 2.25
   ≈ 1.5 m along the nearly level light ray moved the car's shadow that far from the tyres: the car floated.
   **Current rule (2026-12-27): normal bias by filter reach.** `sun_bias` sets the depth bias from the blur alone
   (`sun_bias_for`, 0.02 at every elevation) and the normal bias from what the filter needs on level ground
   (`sun_normal_bias_for`), all in shadow texels:

       r  = Q × blur                                          filter reach; Q = 3 (soft, High), 2 (hard, Low)
       Dt = shadow_bias × 0.01 × blur × Q × (atlas / 2)       what the depth bias already covers
       normal bias = max(1.5, (r + 1 - Dt × tan(el)) / cos(el))

   At the defaults (blur 0.975, atlas 16384): 3.8 at 2°, 3.4 at 6°, 3.0 at 12°, 1.9 at 25°, 1.5 from about 29°.
   Softness 0 needs 1.1 at 2° (it gets the least, 1.5), hard shadows 1.9, softness 2 needs 9.5: the bias depends on the blur. It is set again by
   `SceneLight.apply` (sun sliders, track change) and `set_soft_shadows` (soft / hard, softness).
   More than needed is wrong too: the bias moves every lit face, so at a 2° sun a shadow's edge reaches too far. The rule
   before (2026-12-17, by elevation only, 8.1 at 2°) darkened the lit lane beside the car on CL3 T segment 146.
   Measured (shadows on / off, 1.00 = clean, defaults unless noted, chase near, standing, SDFGI off):

   | Spot | new rule | rule before |
   |---|---|---|
   | CL3 T 146 (2°), lit shoulder beside the car | 0.99 (softness 0 1.00, hard 1.02) | 0.61 |
   | CL3 T 872 (2°), open road | 0.99 ... 1.00, also softness 0, softness 2 and hard | 0.99 ... 1.00 |
   | TR1 T 79 (12°), open road | 1.00 | 1.00 |
   | CY1 73 (38°, new 1.5, before 2.1), grass bank facing away from the sun (0.82 = clean, the fence's shadow is real) | 0.82 (0.78 with a least of 0.5) | 0.82 |
   | AL1 T 1355 (22°, road falls 15° away from the sun: 7° to the surface) | 0.99 (softness 2 0.96) | 1.00 (softness 2 0.96) |

   The rule assumes level ground, so a steep road or bank facing away from a low sun keeps a trace of self-shadowing; the least of 1.5 covers it at a high sun. At softness 2
   and a 2° sun the needed bias is so large that the lane at CL3 T 146 is still too dark (0.56).
2. **The light math leaves the sun almost nothing.** With L = sun × sin(el) + ambient held constant, a shadow keeps
   the ambient part; at a low sun sin(el) is small and the scenes kept a high ambient, so a shadow on level ground was
   only `sun × sin(el) / L` darker: TR1 T 22 % (measured 18 %: Godot's Burley diffuse gives less than Lambert against
   the sun), CL3 T / CL2 T / TR6 T (6°) 22 %, TR7 T (18°, overcast) ≈ 10 %, TR3 T (6°, overcast) 4 %, against 60 % at
   the default 50°. On a grey, noisy road texture 18 % linear (≈ 9 % in sRGB) does not read as a shadow.
   Fix: the **low-sun shadow floor** d (`SHADOW_MIN_DEFAULT` 0.45, panel "Low-sun shadow", `--shadowmin=<d>`,
   `shadow_floor`): the sun carries at least d of L on level ground,

       ambient' = min(ambient, (1 - d) × L),   sun' = (L - ambient') / sin(el)       (L unchanged)

   applied after the brightness and **before** the shadow contrast (the slider and the scenes' `contrast` still
   flatten / deepen from there). 0.45 ≈ the evening preset at 20° (0.48), so every sun from about 20° down shadows
   like a 20° evening sun. Scenes whose sun already carries d are bit-exact unchanged: every standard track
   (all at 35 ... 50°; the default light needs 24° or more) and the evening variants at 18 ... 20° (AL1, AL2, AL22,
   CL1, CY1 ... CY3). Changed (`verify/shadow_contrast.gd` prints the first three):

   | Scene | L | ambient | sun | level shadow |
   |---|---|---|---|---|
   | TR1 T, TR2 T (12°) | 0.751 | 0.583 -> 0.440 | 0.810 -> 1.495 | 22 % -> 41 % darker |
   | CL2 T, CL3 T, TR6 T (6°) | 0.552 | 0.432 -> 0.304 | 1.152 -> 2.378 | 22 % -> 45 % |
   | TR3 T (6°, overcast) | 0.713 | 0.688 -> 0.469 | 0.243 -> 2.334 | 4 % -> 34 % |
   | TR7 T (18°, overcast) | 0.779 | 0.704 (unchanged, scene `shadow_min` 0) | 0.244 | 10 % (kept flat) |
   | AL3 T (13°) | 0.691 | 0.432 -> 0.380 | 1.152 -> 1.382 | 37 % -> 45 % |

   Level sunlit ground keeps its brightness L in every scene. What changes with it: shadowed ground and faces turned
   away from the sun get darker (ambient' < ambient), so a low-sun scene with much shadow (CL3 T: terrain, trees,
   cliffs) is darker overall; faces turned towards the sun get brighter (sun' × N·L: a wall facing a 6° sun at CL3 T
   0.30 + 2.38 instead of 0.43 + 1.15, both clip on light textures); the car's coat glint ∝ sun energy grows the same way.
   The overcast scenes (TR3 T, TR7 T) lose most of their flat look (their weak sun becomes a normal one at the same L);
   The author's choice (2026-12-05): TR3 T and CL3 T as they are now; TR7 T keeps its flat overcast look, so its
   LIGHT_SCENE entry has `"shadow_min": 0.0`. A scene's `shadow_min` (default 1.0) multiplies the slider's d for that
   scene only (0 = no floor).

Since 2026-12-16 (1.1.2) CL3 T stands at 2° and CL2 T at 4° (the painted sun), with the sun factor keeping L:
`verify/shadow_contrast.gd` prints CL3 T L 0.552, ambient 0.432 -> 0.304, sun 3.450 -> 7.123 (was 1.152 -> 2.378 at
6°), level shadow 22 % -> 45 %; CL2 T at 4° about sun 3.56 after the floor. The floor still keeps L and the 45 %
shadow, but the sun energy it needs grows with 1 / sin(el): sun-facing faces get up to ≈ 7.4 (CL3 T) instead of 2.7.
Checked (CL3 T seg 100, looking back from the sun, `--pan=180`, AgX): the cliff band facing the sun is clearly
brighter and the car's shadow runs long behind it, but nothing burns out flat (AgX rolls it off; the glint is the
only white blot, tamed since, 1.4); looking into the sun the picture is unchanged. Sensible as it is; if faces look too hot, a
scene `shadow_min` below 1 (e.g. 0.4 on CL3 T: sun ≈ 2.4) trades level-ground shadow for less glare on them.

**Low-sun face cap (2026-12-17).** In the chase view (CL3 T seg 143, the cliff on the left) that glare did burn out:
the sun-facing cliff went almost white (98 % of a patch clipped). Measured with the sun term × 0.1 (classic look, no
exposure / grade / bloom, so nothing clips) against runs with the sun off and with Lambert instead of Burley: the sun
part on the cliff is about 20 × its ambient part, ≈ 25 × what level ground gets (sun 7.12 × N·L ≈ 0.9 against 7.12 ×
sin 2° = 0.25); Godot's Burley retro-reflection adds only 0 ... 16 % of it (8 % on the burnt patch), so it is not the
cause, the 1 / sin(el) energy is. Fix in the track shader's `light()` (`TrackMaterial.SUN_FACE_CAP` 10,
`SUN_FACE_KNEE` 0.5; skid marks share it): the sun's diffuse factor kd = Burley × N·L / π is held at about
`SUN_FACE_CAP × sin(el) / π`, i.e. at most ≈ 10 × a level face, by a soft knee that starts at `SUN_FACE_KNEE` of it:

    b = SUN_FACE_CAP × sin(el) / π,   a = SUN_FACE_KNEE × b
    kd' = kd                                          (kd ≤ a)
    kd' = a + (b - a) × (1 - exp(-(kd - a) / (b - a)))   (kd > a)

sin(el) comes from the light direction in the shader (no uniform). 10 is the face / ground ratio of a 6° sun, i.e.
the faces look as they did at CL3 T's 6° before 2026-12-16 while level ground, shadows and the sky stay the 2° look.
The Burley factor (Burley × N·L) is at most 1.74, so every sun with `5 × sin(el)` ≥ 1.74, i.e. above about 20°, is
bit-identical (CL1 seg 300 by day: no track pixel changed, only the animated sea and a HUD digit, which differ between
two identical runs too); TR1 T / AL3 T (12 ... 13°) only at grazing views. CL3 T seg 143: burnt patch 0.94 -> 0.47
linear luminance (98 % -> 3 % clipped), upper cliff 0.34 -> 0.11; CL2 T (4°) seg 100 looking back 0.33 -> 0.27.
Only track surfaces (and skid marks): the roadside props and the cars keep their own materials. Higher cap = hotter
sun-facing faces (1e6 = the old light).

Limits (not bugs): at 6° a road banked or sloped more than 6° away from the sun gets no sun at all (N·L ≤ 0: CL3
segment 1388 banks 7° away, N·L -0.016), so no cast shadow can show there; and at 6° every bump, tree and cliff casts a
shadow ten times its height, so much of CL3 T lies in terrain shadow where the car's own shadow is lost. A sun straight
ahead (TR1 T heading 0) puts the 5 ... 6 m car shadow straight behind the car, seen end-on by the chase camera (measured
35 % darker, but it covers the bottom middle of the picture and has no lit road behind it to compare with); from the
side (`--sunheading=70`) it reads clearly. Screenshots 2026-12-05: TR1 T segment 79 (heading 0 and 70), CL3 T
segment 1634 (6°, car shadow and chevron poles to the left).

### 1.6 Bloom and haze (scene_light.gd `apply_post`)

Both Reloaded only and on by default; both live in the one `Environment` of main.gd `_build_world` (fixed settings
in `SceneLight.build`, per-track values set by `apply_post` on every `apply`, i.e. on a track change and on every light
slider).

**Bloom** = Godot's glow, computed before the linear tonemapper. A pixel feeds the glow with
`colour × smoothstep(GLOW_HDR_THRESHOLD, GLOW_HDR_THRESHOLD + GLOW_HDR_SCALE, max(r, g, b))` (1.3 ... 3.3), blurred
over the levels `GLOW_LEVELS` and added (`GLOW_BLEND_MODE_ADDITIVE`) × intensity:

    intensity = GLOW_INTENSITY (0.8) × LIGHT_SCENE.bloom (BLOOM_TRACK_DEFAULT 1.0) × "Bloom" (bloom_k, 0 ... 3)
    glow_enabled = intensity > 0

What blooms: everything brighter than 1.3 in linear HDR before the tonemapper (Godot's glow sees the picture × the
tonemap exposure; Look "Modern" raises the threshold to 1.3 × its exposure 1.25, so the same pixels bloom, 1.11.7). The sky shader is unlit (≤ 1), a level
sunlit surface is L ≈ 1.01, a steep sun-facing face ≈ 1.2 (sun 0.8 + ambient 0.4), so day scenes stay out (measured:
AL1 / CL1 / TR1 differ by less than 0.002 / 255 on average, bloom 1 vs 0). Emissive texels are lit albedo + texel ×
mask × strength × "Light glow", so the TR4 tubes / obelisks / tunnel lamps (strength 4 ... 6) bloom strongly, sprite
neon and flashers (1.5) only on their bright texels, and the car's sun glint and lit brake lights a little.
Far lights keep their peak emission through "Far glow" (section 1.2), and the glow levels 4 ... 6 carry weight so a
light a few pixels big still gets a halo (`GLOW_LEVELS`, section 2.5).
Interactions: "Light glow" (more emission = more bloom; 0 = none from the painted lights), "Far glow" (0 = far thin
lights fade below the threshold again), "Brightness" > 1.3 or
"Shadow contrast" near 1 can push sunlit white faces over the threshold (contrast 1: sun-facing ≈ 1.3); the mirror
blooms too (its viewport uses the world environment; its tunnel copy gets the values); the probe never blooms (no
post-processing in probes).

**Haze** = Godot's exponential depth fog (`FOG_MODE_EXPONENTIAL`, not volumetric):

    opacity(d) = 1 - exp(-density × d)          d = distance from the camera in m
    density    = LIGHT_SCENE.haze (HAZE_DEFAULT 0.0006; 0 on the test ground) × "Haze" (haze_k, 0 ... 3)
    colour     = LIGHT_SCENE.haze_color, else the horizon picture's skyline colour (horizon_haze_color: mean of the
                 rows HAZE_SAMPLE_ABOVE (6) above to HAZE_SAMPLE_BELOW (2) below the row at elevation 0, whole width)
    fog_sky_affect 0 (Godot's fog never touches the horizon picture; only "Horizon fog" and "Horizon haze" below mix it, in the
    sky shader), fog_light_energy 1, sun scatter only with "Sun haze" (below), no aerial
    perspective, no height fog

Opacity at 0.0006 (day default): 6 % at 100 m, 26 % at 500 m; TR3 0.004: 33 % at 100 m, 70 % at 300 m; TR4 0.0025:
22 % at 100 m, 53 % at 300 m. The fog is applied to every lit and unlit surface including emission (a far lamp fades
into the haze too) and the car (a few per cent at chase distance). Interactions: none with the scene light (the haze
colour is unlit, like the horizon picture: "Brightness" does not change it); the mirror is fogged the same way; the
probe: not checked whether Godot fogs its pass, the scenery it sees is close (≤ 4 % on TR3 at 10 m).

**Zone fog** (2026-12-10): the density (and optionally the colour) can change along the track. LIGHT_SCENE
`"fog_zones"` is a list of zones `{"from": <segment>, "to": <segment>, "haze": <density>, "fade": <segments>,
"fade_in": <segments>, "fade_out": <segments>, "color": <Color>}` (`fade` default `FOG_ZONE_FADE_DEFAULT` 30;
`fade_in` before `from` and `fade_out` after `to` default to `fade`; `color` optional). Per frame `main.gd _tunnel_light`
hands the camera's fractional segment (`TrackRoad.along_f` from the camera's tracked segment) to
`SceneLight.set_fog_pos`; `apply_haze` works out

    w(s)     = 1 inside from ... to (inclusive; from > to wraps over the end of a closed track),
               else the larger of 1 - smoothstep(0, fade_in, segments before from) and
               1 - smoothstep(0, fade_out, segments after to) (distances both ways round on a closed track)
    haze(s)  = track haze, then for each zone in list order: lerp(haze, zone.haze, w(s))   (colour likewise, only
               for zones with "color")
    density  = haze(s) × "Haze"

so the fog changes smoothly (no jump; `verify/fog_zones.gd` steps the whole road in 0.01 segments) and is exactly
the track's haze far from every zone. Without `fog_zones` nothing changes (same density and colour as before, checked
bit-exactly for every LIGHT_SCENE entry by `verify/fog_zones.gd`). The environment is only written when the value
changes; the label shows "zone <density>" instead of "track". A segment is about 6 m on TR3 (6029 m / 1024 nodes), so
a fade of 40 segments blends over about 240 m (about 6 s at 150 km/h). Variants inherit the track's zones
(`light_scene` merges field by field); a variant entry with its own `"fog_zones"` replaces them (`[]` = none).

Where it applies: the main view; the rear-view mirror (its SubViewport shares the world, so outside tunnels it uses
the same environment, and its camera sits at the main camera's place; the tunnel copy `mirror_env` gets the fog
values from `apply_haze` too); the cockpit light probe has its own environment without fog (cockpit.gd) and is not
affected. Later (TODO.md "Volumetric fog"): a volumetric fog for the lamp bells would come on top of this; the zone
value stays the base of the depth fog (the volumetric density could follow the same zone weights).

Not used: Godot's height fog (`fog_height`, `fog_height_density`, 0 here). On TR3 a single level does not separate
"misty below, clear above" cleanly: the valley floor (village, start) lies at -6 ... 3 m and the forest descends
from 90 to 10 m, but the clear plateau (segments 80-250) is at 102 m, only just above the forest's top; a plane at
about 60 m would leave the upper forest clear, one at 100 m would fog the plateau. Height fog works on the height of
the fogged point, not the camera's, so it would add a different look (mist lying in the valley seen from the
heights, mountain tops clear above it from below); possible later as a complement, not as a replacement.

**Zone light** (2026-12-10, TR3; CL3 since 2026-12-11, section 3.5 "CL3 zone fog"): the scene light can follow a fog zone too, so the misty forest is a bit darker
than the heights. LIGHT_SCENE `"zone_light": {"from", "to", "fade", "fade_in", "fade_out", "light": <factor>}`: its
own stretch of road with the same fields and ramps as a fog zone (or the short form `{"zone": <index in fog_zones>,
"light"}`, which takes that fog zone's range); per frame in `apply_haze` (same camera place as the fog):

    factor(s) = lerp(1, zone_light.light, w(s) of the zone_light's range)      (zone_light_factor)
    sun energy, ambient energy = (after Brightness, Shadow contrast, Low-sun shadow) × factor   (apply_light_energy)
    haze colour                = zone colour × factor

Applied only when the factor changes (`light_zone_now`); `apply()` keeps the values before the factor
(`ambient_base`, `sun_base`), so the sliders and the factor never act twice or get lost. Brightness, contrast and the
low-sun floor all scale linearly with the light, so the factor at the end equals a lower "Brightness" there: the
sun / ambient ratio (the shadow contrast) stays. The haze colour must darken with it: the fog is unlit (Godot's
`fog_light_color`), and with the colour unscaled the bright mist covered most of the effect (TR3 segment 900:
picture -1.4 % instead of -15 %, a light wall in front of the darkened forest). Follows automatically: the tunnel
ambient (`set_tunnel_dark` uses the scaled `ambient_track`), the mirror (same world lights; its environments get the
ambient in `apply_light_energy`), the cockpit probe (reads sun and ambient live), the car coat's sun glint
(`car_sun`), the volumetric fog's ambient inject. Not scaled: the horizon picture (unlit), the pool lights (street
lamps; so the bells stand out more: lamp_energy lowered with it, see "Volumetric fog"), the car's lights. A variant's `"zone_light"` replaces the track's as a
whole. Without `"zone_light"` (every track but TR3) or before the first place is known: factor 1, nothing changes
(`verify/fog_zones.gd` section 5).

TR3: `{from 860, to 928, fade_in 90, fade_out 22, light 0.8}`, TR3 T the same with 0.85 (already dark): it comes in
with the valley mist (770-860, over the hairpin), is full in the forest to 928 and goes back to 1 over 928-950, so
the village is at full light where it starts. From the driver's view (chase camera, screenshots 925 / 935 / 945 /
955): 925 still deep forest; at 935 the first houses and open sky show on the right (the camera sees them 30 ... 60 m
ahead); 945 the village fills the view behind the last lamp; 955 open village. The village's mist (valley fog zone,
0.010 to segment 10) stays as it was, only no longer darkened. Picture luma against the look without it (chase view,
standing): TR3 800 -2 %, 830 -7 %, 860 -15 %, 900 -15 %, 930 -16 %, climb 50 ±0; TR3 T 900 -8 %, 930 -9 %. Against
f1f9f0a (before zone light and the weaker bells): 915 -16.9 %, 925 -17.4 %, 930 -17.4 %, 935 -15.6 %, 940 -9.0 %,
945 -5.7 %, 950 ±0, 955 -0.1 %, 960 ±0, 975 ±0, 990 ±0. The ramp keeps the smoothstep shape of the fog zones; it
was not too flat in itself, only too late and too long. History (2026-12-10): first `{"zone": 1}` (the whole valley
zone to segment 10: the village 8 ... 10 % darker, too dark for the author), then 860-945 with fade_out 35 (full
light only from 980: "half through the village before it gets lighter"), now 860-928 / 22. Rejected factors: 0.75 (-19 % at 900) and
0.65 (-26 %, gloomy); the author asked for "a bit darker, not gloomy".

**Horizon fog** (2026-12-11, TR3 and CL3 with their variants; AL2 / AL22 since 2026-12-10, section 3.5 "AL2 / AL22 zone fog"; CL1 and CL1 T, section 3.5 "CL1 zone fog"): the painted horizon is a sky shader (main.gd
`HORIZON_SHADER`), and `fog_sky_affect` 0 keeps it out of Godot's fog, so in a dense fog zone the fogged scenery ended
against a clear, sharp picture. LIGHT_SCENE `"horizon_fog"` {`dist`, `max`, `fall`} mixes the picture towards the
current haze colour (zone colour and zone light included, the colour the 3D fog has):

    amount = min(max, 1 - exp(-(density - track haze) × dist))   density at the camera (fog zones, × "Haze")
    sky    = mix(picture, haze colour, amount × (1 - smoothstep(0°, fall, elevation)))

Only the zones' extra mist counts (density minus the entry's own `haze`), so the thin default haze outside the zones
leaves the horizon as before; "Haze" 0 turns it off. Full amount at and below eye level (the skyline and the bottom
fill), fading out over `fall` degrees above it. `SceneLight.apply_horizon_fog` (from `apply_haze`, i.e. per frame via
`set_fog_pos`) sets the shader's `fog_amount`, `fog_color`, `fog_fall` when they change; at `fog_amount` 0 the shader
skips the mix (bit-exact with the plain picture), so tracks without the entry are unchanged. A variant inherits the
track's entry. Values: TR3 and CL3 `dist` 350, `max` 0.6, `fall` 15. Uncapped amounts: TR3 valley 0.010
over the track's 0.004 → 0.88, the heights (0.0018, below the track's haze) → 0; CL3 over the default 0.0006: coast
0.004 → 0.70, lighthouse 0.009 → 0.95, forest 0.0035 → 0.64; so `max` 0.6 holds inside all zones, and the amount
ramps with the zones' fades. AL2 / AL22: `dist` 1100, `max` 0.85, `fall` 25 (the fogged tree wall reaches higher into the sky than 15°;
why the longer distance: section 3.5 "AL2 / AL22 zone fog"), amount over the track's haze 0: day 0.0009 → 0.63
(below `max`), T 0.0035 → 0.85 (capped). CL1 (`CL1_HORIZON_FOG`): `dist` 1500, `max` 0.85, `fall` 15, over the default
0.0006: day 0.0012 → 0.59, T 0.004 → 0.99 → 0.85 (capped).
Side effects: the sky is the environment's radiance (`reflected_light_source` background), so the car coat's
reflection and the cockpit probe's sky see the fogged picture too, and the mirror environments (duplicates sharing the
same Sky) show it as well. The ambient is a fixed colour (`AMBIENT_SOURCE_COLOR`), so it does not change; picture luma
at the test spots: road unchanged (≤ 0.1 %), the sky part CL3 T 1430 +7.7 %, CL3 1250 +0.6 %, TR3 900 -1.0 %, TR3 990
-0.3 %, TR3 T 990 -3.4 %. Cost: no measurable FPS change (TR3 and CL3, standing and driving, within ±1 %; the sky's
radiance cubemap is re-rendered only when a uniform changes). Check: `verify/fog_zones.gd` section 6.

**Horizon haze** (2026-12-27, day light only: AL1, AL2, AL22, CY1): the horizon fog counts only the zones' extra mist, so
with a constant track haze the far 3D land (1 ... 3 km) went pale blue in front of a vivid painted forest. DAY_SCENE
`"horizon_haze"` {`dist`, `row`, `fade`} puts the picture's painted ground band into the track's own haze, as if it stood
`dist` m away:

    amount = 1 - exp(-track haze × "Haze" × dist)                     constant along the road, no zones
    band   = smoothstep(row - fade, row, picture row)                 full from the band's top edge `row` down
             × (1 - smoothstep(b, 2 b, picture's blue))               b = the haze colour's blue (linear)
    sky    = mix(picture, haze colour, max(amount × band, horizon fog's share))

| Track | `dist` | amount | `row` / `fade` | What the rows are |
|---|---|---|---|---|
| AL1 | 1800 m | 0.51 | 64 / 12 | top edge of the green forest (skyline row 75); above it the mountains' feet |
| AL2, AL22 | 1200 m | 0.45 | 72 / 10 | top edge of the dark forest hills (skyline row 82); above it the snowy treeline |
| CY1 | 800 m | 0.33 | 60 / 20 | houses and trees (skyline row 86), the tallest trees reach row 43 |

- Rows of the picture, not degrees: the band's edge stays at the same painted trees in every view (the picture's scale follows the
  fov).
- The blue term keeps sky, clouds and snow that show between or right above the trees: they are bluer than the haze.
- `max`, not a sum: a fog zone's amount already holds the haze under it. AL2's lake (0.63) is above 0.45, so it looks as before.
- Not in the sky's radiance map (`AT_CUBEMAP_PASS`): SDFGI's sky light stays as it is (the road's luminance too). The car's reflection
  probe sees the hazed band, faintly.
- None on AL3 (its painted ground is blue-grey mountains, already the haze's tone) and TR2 (no long views; the painted autumn hill
  stands right behind the track). `dist` larger = the band paler; match it to the far land's tone beside it.

Mean colour (sRGB) of the far land / the painted band beside it: AL1 seg 460 (63, 101, 131) / (14, 82, 1) before,
(53, 91, 110) / (48, 99, 113) now; AL2 seg 420 (52, 81, 99) / (7, 36, 0) before, (54, 83, 102) / (59, 89, 115) now. The mountains
above the band are unchanged. Check: `verify/fog_zones.gd` section 7.

**Sun haze** (2026-12-28, CL3 T only): the distance haze glows golden towards the low sun; about 50° off it only the plain haze
is left. LIGHT_SCENE `"sun_haze"` {`color`, `energy`, `sky`, `fall`}, `SceneLight.apply_sun_haze` (from `apply_haze`, per frame):

    haze colour in direction d = haze colour + color × energy × k × lobe        lobe = max(0, d · sun)^8
    painted sky, far sea       = mix(picture, that colour, sky × min(k, 1) × sqrt(lobe) × exp(-elevation / fall))
    k = "Sun haze" (sunhaze_k) × the fog zone's "sun" (default 1; lerped by the zone's weight)

- **Scenery:** Godot's own `fog_sun_scatter` (its lobe is the ^8), so everything with the depth fog has it, the rear-view mirror
  included. The opacity stays the haze's: near things keep their blacks, and the thicker haze zones cannot get
  brighter than the colour above.
- **The colour's light, `haze_sun`:** Godot adds each directional light's colour × energy, and the scene's sun is too pale for it (the film
  curve turned the haze milky white). A second DirectionalLight3D in the sun's direction carries `color`; it lights nothing: cull mask
  0, no shadow, specular 0, indirect energy 0 (SDFGI takes every directional light whatever its bake mode or mask: without that the
  whole scene burnt out). `SUN_HAZE_SCATTER` 0.002 keeps the real sun's share invisible; Godot drops the term at 0.001 and below.
- **Sky and sea:** `sun_hazed` in main.gd `HORIZON_SHADER` and track_water.gd `sky_col` (keep the two alike), so land, sea and
  painted sky fade into one colour at the skyline. Not in the sky's radiance map: SDFGI, the road's sheen and the car's reflections stay.
- **Why not volumetric fog:** it ends at its `length` (the coast view goes on for kilometers), does not reach the painted sky, is
  missing in the mirror, and on TR3 it gave a bright wall (below, "Sun shafts"). The price: no shadows in the haze (no shafts).
- The sun glare (1.11.9) comes on top; `energy` is low enough that only the disc itself is white.

**Volumetric fog** (2026-12-10, TR3 only): Godot's froxel fog (`Environment.volumetric_fog_*`, Forward+) around the
camera, so the street lamps stand in glowing bells of mist. LIGHT_SCENE `"vol_fog"` (fields and defaults:
`VOL_FOG_DEFAULTS`); without it `volumetric_fog_enabled` stays false (checked for every entry by
`verify/fog_zones.gd`). Per frame in `apply_haze`:

    volumetric density = vol_fog.density × weight of fog_zones[vol_fog.zone] at the camera (fog_zone_weight,
                         the same ramps; zone -1 = everywhere) × "Volumetric fog" (volfog_k, 0 ... 3, --volfog=<k>)
    volumetric_fog_enabled = density > 0

TR3: `{zone 1 (the valley), density 0.004, anisotropy 0.3, length 200 m, ambient_inject 0.2, lamp_energy 2}`, so it
comes in with the valley mist from 770 (weight 0.08 at the hairpin's start 794) and is full from the forest edge
(860) to the start (10), 0 on the heights. TR3 T has its own entry (a variant's `vol_fog` replaces the track's as a
whole) with `lamp_energy` 0.8 (the dark scene made the bells a bright yellow wall at 8: +47 % picture luma).
Fixed: albedo white, no emission, `gi_inject` 0, `sky_affect` 0 (the horizon picture stays clean), temporal
reprojection 0.9, detail spread 2.

Lights in it (`light_volumetric_fog_energy`): pool lights = class `"vol"` (default 1.0) × `TrackLights.vol_gain` (=
`lamp_energy`) × the bell fade below; the car's low beams `CarLights.HEAD_VOL_FOG` 0.15 and the rear light `REAR_VOL_FOG` 0.3 (at Godot's
1.0 the beams made a bright wall in front of the car that drowned the lamps); the sun 0 (`build`). The pool's fades
(FADE_TIME, distance fade) also fade the bells, so nothing pops at the pool's edge.

Bell fade and length (2026-12-10): Godot computes the volumetric fog only up to `length` (view depth) in a froxel grid
of 64 × 64 × 64 (project defaults, `rendering/environment/volumetric_fog/volume_size` / `volume_depth`), the slices
spread by `detail_spread` 2 (finer near the camera). With the first `length` 72 m a lamp (range 22 m) had no bell at
all beyond about 95 m, and its bell came in abruptly once the lamp itself was inside the volume: measured on one TR3
lamp alone in the fog (all other pool lights' `light_volumetric_fog_energy` 0, mean luma in a 96 px box around the
lamp minus the same picture without its scattering, segments 868 ... 895, standing):

    distance m      170    145    130    115     99     82     64     46     29
    length 72       0      0      0      0      0      0.013  0.073  0.107  0.155   (jump × 5.5 at 82 -> 64 m)
    length 200      0      0.003  0.007  0.012  0.017  0.025  0.039  0.058  0.087   (× 1.4 ... 1.6 per step)

Now `length` 200 m and each pool light's bell (`light_volumetric_fog_energy`) × `1 - smoothstep(lamp_near, lamp_far,
distance to the camera)` (`TrackLights.vol_near` / `vol_far`; defaults from `length`: `lamp_far` = length -
`VOL_LAMP_MARGIN` 25 m = 175 m, `lamp_near` = `VOL_LAMP_NEAR` 0.7 × that = 122.5 m), so a bell never reaches the
hard end of the volume and grows steadily from 175 m on. Beyond 175 m a lamp shows only its emissive sprite and
bloom (section 1.2). Same froxel count, so the cost is unchanged (a 96 × 96 grid would cost about +0.35 ms and was
not needed: the slices get deeper, at 30 m about 2.4 instead of 1.5 m, but the near bells measured the same: 0.154
at 29 m with length 180 and lamp_energy 8 against 0.155 before). The longer volume also absorbs
a little more (the volumetric part is not attenuated by the haze in Godot's blend), hence the lower `lamp_energy`.

Lamp energy history (2026-12-10): TR3 8 -> 4 with the 200 m length, -> 2 with the zone light (the author: bells a
bit less intense). The zone light darkens the mist around the bells but not the pool lights, so at the same energy
the bells stood out more: at lamp_energy 3 the same lamp gave the same absolute glow as 4 before (0.0071 at 130 m)
on a darker background, picture +3.0 % at segment 900; 2.5 was about the old relative strength. At 2 (single lamp,
glow / background): 130 m 0.0048 / 0.337 (1.4 %, was 1.8 %), 99 m 0.011, 64 m 0.025, 29 m 0.058, still growing
steadily (× 1.4 ... 1.6 per step), the far bells faint but there. TR3 T 3 -> 1.5 -> 0.8 likewise (1.1 kept +10 %).

With the exponential haze: Godot adds both (the volumetric part only within `length`). The density is kept low
(0.004 next to the haze's 0.010) and the lamps' scattering carries the look; the haze is unchanged. Picture luma at
TR3 segment 900 (chase view, standing, below the HUD bar, with the zone light): 0.246 without, 0.249 with (+1.3 %;
road +2.5 %); segment 930 +0.4 %. Before: +6.4 % (length 72, lamp_energy 8), +1.8 % (length 200, lamp_energy 4, no
zone light). TR3 T (lamp_energy 0.8): segment 900 +7.5 %, 930 +5.5 % (was +19 % at 3 with length 72); most of it is the
warm glow around the lamps in the dark scene.

Mirror: never shows it (`mirror_open_env`, a copy of the environment without volumetric fog that `main.gd
_update_mirror` uses outside tunnels while a `vol_fog` scene is loaded; the tunnel copy `mirror_env` has it off
too; both get the haze / ambient updates). Cockpit probe: own environment, unaffected.

Cost (1600 × 900, vsync off, `--print-fps`, standing, M4 Pro, noisy): TR3 segment 900 3.2 ms without, 3.4 ... 4.1 ms
with (two runs); segment 930 2.9 / 3.1 ms; TR3 T 900 3.0 / 3.2 ms. At 120 Hz no visible drop. Length 200 (second
session, frame times higher overall, two runs each, without / length 72 / length 200): segment 900 5.76 and 6.92
(outlier) / 5.54, 5.08 / 5.69, 5.18 ms; 930 5.42, 4.65 / 5.37, 4.77 / 5.36, 4.81 ms; TR3 T 900 5.03, 5.02 / - /
5.15, 5.12 ms: the longer volume costs nothing measurable, volumetric fog itself about +0.1 ... 0.2 ms.

Sun shafts (panel "Sun shafts", `--sunshafts=<k>`, default 0 = off): the sun's `light_volumetric_fog_energy` =
`vol_fog.sun_energy` (TR3, TR3 T: 4) × k. The sun's shadow map has the forest in it (track model incl. its alpha-cut
tree textures; bitmap props through their shadow copies, `main.gd _add_sun_facing_shadow`), so the lit mist is
shadowed. First test (2026-12-10, segment 900, k 1 and 2): no visible shafts, the mist only turns into a bright
white (TR3) or pink (TR3 T) wall above the road; the low overcast sun and the dense canopy give no gaps for beams
at this froxel resolution. Cost about +0 ... 1.5 ms (noisy). Kept off; would need a scene with a clear sun through
gaps (a clearing, a higher sun), maybe a finer froxel grid (project setting).

### 1.7 Texture variants (T, R) and their light

The game has up to three more texture sets per track (toolkit docs/FORMATS.md "Track texture families"): `T01`, the
evening / weather variant of the track menu, `R01`, the rally cheat's (road without lines), `M01`, the mirror cheat's
(not supported: TODO.md). `build_assets.py` (step `variants`) exports T and R into `gamedata/tracks/<T>/var/<V>/` (textures by
glb material name + `map.json`, horizon, animated-prop frames); the game panel's "Variant" selector beside the track
selector (or `--variant=T|R`) reloads the track with them (main.gd `_apply_variant`, before `_fix_alpha_materials` /
`TrackMaterial.apply_to`, so alpha scissor, emissive masks and far-glow peaks follow the variant's textures). What changes
for the light:

- **Scene light:** `light_scene(track, variant)` lays, field by field, the preset named by `LIGHT_SCENE["<T>/<V>"]`
  (`LIGHT_PRESETS`) and then that entry over `LIGHT_SCENE["<T>"]`. No R entry exists: R uses the track's light (its
  horizon is the standard one), the day light (1.1.3) included; T never gets that.
- **Presets** (untuned): `evening` (AL, CL, CY, TR6: sunsets) = ambient × 1.2, sun × 1.6, brightness 0.9, sun colour
  (1.0, 0.8, 0.6), ambient colour (1.0, 0.87, 0.76): a level surface ≈ 0.83 at 20° sun elevation, ≈ 0.55 at 6°.
  `overcast` (TR1, TR2, TR3, TR7: grey / stormy skies) = ambient × 1.7, sun × 0.4, contrast -0.3, sun colour
  (0.9, 0.92, 0.95), ambient colour (0.93, 0.95, 1.0): flat grey light, weak shadows, a weak coat glint (the sky shader
  draws no sun disc in any case). TR1 and TR2 T override it (section 3.6): ambient × 1.42, sun × 1.1, contrast -0.1.
- **Sun direction per variant** (`sun_rot`): estimated from the variant's horizon picture: the brightest / warmest
  spot above the skyline (luminance + 0.3 × (r - b), smoothed over 15 × 5 pixels, rows from 6 down to the skyline);
  heading = its x / width × span_deg (180° per width on every track, the first copy on the mirrored circuits),
  rotation y = -heading; elevation = atan((skyline row - spot row) × rows per image row / f) with f = 320 / tan(48°)
  (the chase view's projection, `_set_horizon_scale`), clamped to 6 ... 20° (a lower sun leaves the ground unlit and
  stretches every shadow). Sun colour = the spot's colour (the brightest 15 % of a 31 × 13 window, normalised, 60 %
  towards it from white) where it is clearly coloured, else the preset's. Table in section 3.6.
- **Haze:** the automatic colour (`horizon_haze_color`) is sampled from the picture that is shown, so it follows the
  variant's horizon; where that skyline sample is off (dark rock, a bright glare line) the variant entry sets
  `haze_color` (guessed, section 3.6). Haze density is the track's, fog zones included (1.6 "Zone fog").
- **Lamps:** `track_lights.load_track(road, variant)`: a group's `variant_rgb` {"<V>": [r, g, b]} replaces its `rgb`
  in that variant (TR6 T: the mine lamps are painted pale white instead of cyan). Emissive painted lights need nothing:
  the emission is the texel colour, so it follows the variant's texture.
- **Horizon:** `var/<V>/<T>_horizon.png/.json`; an open road's variant picture with centre row 0 (CL3 T) takes the
  standard picture's row (`_set_horizon(base, std_base)`).

### 1.8 Car lights (car_lights.gd, 2026-12-06)

Reloaded only: the game has no car lights. `CarLights` (a `Node3D` child of main, not of the car, so the cockpit view's
`body.visible = false` does not hide it) follows `car_mesh.sprung` every frame (`step`). Per frame in `main._process`
(`_car_lights`): `car_light_target()` -> `CarLights.step(dt, target)` -> `update_prop_shadows`.

**When on** (`CarLights.target(dark, auto)`): "Headlights" On = 1, Off = 0, Auto = 1 in a dark scene, else the
car's own tunnel switch (since 2026-12-07, like a real car's light sensor; `CarLights.auto_update`, called by
`_car_lights` every frame):

```
in_tunnel = mode of the car's node (car.segment) in TrackModes.TUNNEL (4, 7, 9, 12, 13) or TrackModes.COVERED_EXTRA
            (8: CL3's forest roof, nodes 428-635, 1241 m; since 2026-12-07), any run length (car_in_tunnel)
game time = CarModel.timer_ticks / 30 (physics ticks: deterministic headless, stands still in the pause)
off -> on  when in_tunnel without a break for head_on_delay ("Headlights on delay", default HEAD_AUTO_ON_S 0.5 s)
on  -> off when open without a break for head_off_delay ("Headlights off delay", default HEAD_AUTO_OFF_S 0.5 s)
           (a short open gap keeps them on)
auto = move_toward(auto, on ? 1 : 0, dt / HEAD_AUTO_FADE_S (0.2 s))
reset (track load, _reset, _start_at, a jump > HEAD_AUTO_JUMP = 8 nodes, ticks running back): taken from the car's
      node at once, no delay (a start inside a tunnel: on at once)
```

So every tunnel the car spends more than 0.5 s in lights up (CY2's 50 m and 73 m tunnels at 100 km/h), a 24 m
underpass at 200 km/h (0.43 s) does not; CL3's redwood forest switches them on the same way. Mode 8 counts only for
Auto's switch: the car's tunnel look, the tunnel amount / weights / depths, the pool lights and the mirror stay on
the tunnel modes. The camera and the tunnel amount play no part (the car's tunnel look, the pool lights'
`OUTSIDE_GAIN` and the darkness still use them). Before 2026-12-07 Auto followed the tunnel amount
(0 for runs up to 60 m, CY2 tunnel 1 got 14 %). A dark scene is a `LIGHT_SCENE` entry with `"dark": true`:
TR3 (misty dusk), TR4 (night), TR7 (stormy foundry), and every texture variant T `"<T>/T"` (evenings, overcast). R
and the standard textures of the other tracks are day. `amount` and the brake state fade over `FADE_TIME` (0.12 s)
on top. Check: `verify/head_auto.gd`.
**Per scene:** the `LIGHT_SCENE` field `"head"` (default 1) scales the beams, the lens glow, the glare and the fog
cones (`CarLights.scene_head`, set by `SceneLight.apply`; × "Headlight strength" for the beams, × "Headlight glare" /
"Beam in fog" for the rest); every T variant has 0.5 (dusk / overcast: the full beams
killed the mood), the night tracks TR3, TR4, TR7 keep 1. Tail and brake glow and the red road light are not scaled.

**Beams under a roof** (2026-12-17, `CarLights.roof_factor`): CL3 T's redwood forest and the other unlit covered
stretches were nearly black (effective beams 0.15 × 0.5 = 0.075 there). While the car's light sensor says it is under
a roof, the beams' energy is × "Beams under a roof" (`CarLights.head_roof`, default `HEAD_ROOF` 2.5, 1 ...
`HEAD_ROOF_MAX` 4, `--headlightroof=<k>`):

    roof_amount = move_toward(roof_amount, auto_on ? 1 : 0, dt / HEAD_ROOF_FADE_S (0.5 s))   (in auto_step)
    beams       = HEAD_ROAD × beam_k × "Headlight strength" × scene_head × amount × lerp(1, k, smoothstep(roof_amount))
    k           = LIGHT_SCENE "head_roof" of the scene if set (CarLights.scene_roof), else "Beams under a roof"

`auto_on` is Auto's switch (tunnel modes 4, 7, 9, 12, 13 and CL3's forest, mode 8; the same on / off delays), but it
is read in every "Headlights" mode: with the switch On the beams are raised under a roof too (with Off there are
none). Its own fade, slower than Auto's 0.2 s, so the beams swell rather than jump at a portal; a reset (start, teleport)
takes the state at once. Only the beams (road, scenery and cars they light, the latter still capped by "Headlights on
cars"); lens glow, glare and fog cones are not raised. Opponents use their own sensor (`Opponent.step_lights` ->
`auto_update`). No scene sets "head_roof" yet. Choice from shots (chase view, road ahead mean grey level at × 1 / 2 / 3):
AL3 seg 1270 8 / 14 / 19, AL3 T 5 / 9 / 12, TR6 seg 370 21 / 29 / 36, TR6 T 19 / 27 / 34, CL3 seg 520 39 / 52 / 61,
CL3 T 20 / 28 / 34; the lit tunnels CY1 seg 1120 57 / 69 / 78, CY2 seg 680 66 / 79 / 89, TR3 seg 90 39 / 46 / 51, TR4
seg 8 45 / 55 / 62. × 2 gives the dark places a visible pool, × 3 starts to look strong in CL3's daylit forest and
CY2's tunnel; 2.5 between. Check: `verify/head_auto.gd` section 4.

**Other cars** (2026-12-09): the AI opponent (`opponent.gd`) owns its own `CarLights` (child `lights`, rebuilt in
`load_car` with the car, `setup(mesh, true, false)`; the box placeholder `setup(null)`; freed with the opponent). Same
statics ("Headlights", strengths, range, delays), same scene (`scene_light.dark`; `scene_head` copied from the player's
instance every frame), its own Auto switch from its own segment and physics ticks (`auto_update(road, opponent
car.segment, car.timer_ticks)`; `Opponent.restart` calls `auto_reset`, so the grid / race start takes the node at
once; the player-only reset leaves it alone). `main._car_lights` calls `Opponent.step_lights` for every opponent
(after `place`, so the rig follows the drawn body). Tail / brake glow use the opponent's own `CarMesh.brake_lit`.
Differences to the player: no lamp-facing prop copies (`prop_shadows` false: the player's copies, turned to the
player's lamps, also cast into the opponent's beams; the 3D and two-sided props cast as they are), and the beam
by distance (`beam_lod`): shadows only within `OTHER_SHADOW_DIST` (120 m) of the camera, faded out by `shadow_opacity`
over the last `OTHER_SHADOW_FADE` (30 m; 60 and 15 m until 2026-12-15), the beams themselves out over `LIGHT_DIST`
200 ... 300 m (no limit until 2026-12-15; the traffic's law, it bounds the maps in the atlas). So the player's car does
shadow the beams of an opponent behind it. Godot culls the spots (and their shadow maps) outside the view anyway.

**Rule: a beam always keeps `shadow_enabled` on.** The beam pattern is a `light_projector`, and Godot projects it with
the light's shadow matrix, which is only set while the light has a map in the shadow atlas. Without one the pattern is
read through a leftover matrix: no light on the road at all, or a wrong patch. Until 2026-12-15 other cars' beams had
`shadow_enabled` off beyond 60 m: they lit nothing there and the whole beam popped up in one frame at 60 m (an oncoming
car: the road in front of the player + 28 %; found by the owner at high speed). Where a beam shall cast no shadow
(`CarLights.other_shadow`): `shadow_opacity` 0 and `shadow_caster_mask` 0, an empty map. Only `visible` = false takes a
beam (and its cell) away. The same goes for a light without a free cell: keep the atlas budget below.

**Headlights** (the player's car and the opponent, `setup(mesh, true)`): two `SpotLight3D` at the left lamp of `data/lights/cars.json`
mirrored (±x), moved forward to `HEAD_AHEAD` (5 cm) in front of the body's front-most vertex (`CarMesh.body_box`), so
the own body never stands in its beams; aimed straight ahead (level with the body). Colour `HEAD_COLOR` warm white,
`spot_range` = "Headlight range" (65 m), `spot_angle` `HEAD_ANGLE` 40° (flat `HEAD_ANGLE_ATT` 4: the shape comes from
the projector), `spot_attenuation` `HEAD_DECAY` 1. The low-beam pattern is a `light_projector` texture
(`beam_profile(h)`, built per lamp height h; Godot maps it perspective with fov = 2 × spot_angle, v = 0 at the top,
reads it as sRGB, so the values are written with `linear_to_srgb`):

- rows below the horizon: the road distance d = h / tan(angle); the wanted road irradiance r(d) = smoothstep(`NEAR_0`
  1 m, `NEAR` 4 m; 2 m / 7 m until the second 2026-12-06 change: the pool now starts just in front of the bumper)
  × a linear fall from 1 at 4 m to `FAR_K` 0.35 at `FAR` 40 m and on to 0 at 2 × FAR, multiplied by
  d^decay / max(h / d, `HEAD_K`) to undo the spot falloff and the track shader's incidence (below: not the true
  grazing angle h / d of 1 ... 2° at 20 ... 40 m, only down to `HEAD_K`); normalised by its peak `top` (about 29 m),
  so the spot energy is `HEAD_ROAD` × top × "Headlight strength" (`beam_k` = top) and the evenly lit stretch from 4 m
  gets `HEAD_ROAD` (6, after 2.2 and 2.4 on 2026-12-06: 2.4 was too weak at dusk) per lamp; rows from the peak to the horizon stay 1 (the far end is the range's falloff);
- the cut-off `CUT_DEG` 0.1° below the horizon (0.35° until 2026-12-06: a road rising past the cut-off went black),
  soft over `CUT_SOFT_DEG`, rising by `CUT_RISE_DEG` on the right side (kerb side, over `CUT_RISE_W_DEG`); `SPILL`
  (3 %, was 0.6 %) above it, so rising road, trees and signs above the line get a little;
- sideways a gaussian of sigma `SPREAD_DEG` 28° plus a dim wide part (`SPREAD_WIDE` 0.45 at 2 × sigma), the edge of
  the texture fades to 0.

**On the track** (`TRACK_SHADER` `light()`, headlights only; constants in `car_lights.gd`, handed to the shader by
`CarLights.track_light_consts()`). Why: the lamps sit about 0.6 m high and hit the road at 1 ... 2° at 20 ... 40 m.
A pattern that divides out that true grazing angle (as until 2026-12-06) makes every facet tilted by 1° double or
halve its light (hard steps at the segment edges over crests and uphill), gives anything facing the lamps d / h ≈ 50
times the road (glaring grass banks and barriers), and Godot's Burley diffuse adds up to 2 ... 4 times more where the
camera looks along the beam (a round hot spot on white lines). Now, per headlight and track pixel:

    ndl   = dot(N, L);   ly = the lamp's elevation seen from the pixel (dot(L, world up))
    inc   = min(max(ndl, HEAD_K), HEAD_CAP × max(ly, HEAD_K)) × smoothstep(HEAD_ONSET.x, HEAD_ONSET.y, ndl)
    e     = light colour × inc / π × attenuation (incl. shadow)                    (Lambert, no Burley, no specular)
    o     = max over r, g, b of e × albedo;  e ×= HEAD_WHITE × (1 - exp(-o / HEAD_WHITE)) / o      (soft knee)

- `HEAD_K` 0.1: the floor of the incidence cos: the road (cos 0.015 ... 0.15 beyond 4 m; nearer the pattern divides out the true cos) gets HEAD_K everywhere, so
  segment tilts below about 5° change nothing; the pattern compensates exactly this.
- `HEAD_ONSET` (-0.035, 0.005): faces turned away from the lamps (behind a crest) fade out softly over about 2°
  instead of switching at cos 0.
- `HEAD_CAP` 3: a face gets at most 3 × what a level face at the same spot gets: banks, barriers, walls and tunnel
  walls facing the lamps at most 3 × the road (was d / h ≈ 50 ×).
- `HEAD_WHITE` 0.6: the track textures put white paint (linear 0.9) next to asphalt of 0.01 ... 0.1 (TR4's night
  textures 0.01 ... 0.03: 30 ... 90 times darker), so `HEAD_ROAD` alone cannot light the asphalt visibly and keep the
  lines below the bloom threshold. The knee lets one lamp add at most 0.6 to a pixel (both: 1.2 < 1.3) and keeps
  dark asphalt nearly linear (-5 % at o = 0.06, -14 % at o = 0.18 = TR4 asphalt 0.03 × `HEAD_ROAD` 6). Applies to the headlights' share only; ambient, sun and pool lights
  come on top (a line under a street lamp can still bloom, as without headlights).
- The pool lights, the red rear light and the sun keep Godot's Burley (pixel-identical). They are told apart by
  `light_specular`: the headlights have `HEAD_SPECULAR` 0.45 (Godot hands 2 × that to the shader as
  SPECULAR_AMOUNT, `HEAD_MARK` = 0.9), the pool lights 0.5, the rear light 0.2. No other light may use 0.45. The
  track has no specular anyway (SPECULAR 0), so the value only matters on props and cars.

Props (StandardMaterial3D) keep their own physical materials: a sign facing the lamps gets energy × I / d, about
1 / HEAD_K = 10 times the road (was d / h ≈ 30 ... 60 ×): signs still light up and bloom, their shadows in the beams
are unchanged.

**Headlights on cars** (2026-12-17, `car_mesh.gd` `CAR_LIGHT_GLSL`, the `light()` of the lit body and tyre shaders).
Until then the car bodies had Godot's plain diffuse: the back of a car ahead, facing the beam head-on, got about
1 / HEAD_K = 10 times the grazing road beside it and blew out white with bloom (ANSX 12 m ahead on TR4 at "Headlight
strength" 0.4: car pixels mean 160 / 255, 656 clipped; even at 0.15 a white car 6 m ahead glowed). That, not the
road, was what made the owner lower "Headlight strength" to 0.15 (2026-12-11), which left the road dark. Now, per
headlight and car pixel, the track's rule with a knob of its own:

    ndl = dot(N, L);   ly = the lamp's elevation seen from the pixel
    inc = min(max(ndl, 0), car_head × max(ly, HEAD_K)) × smoothstep(HEAD_ONSET.x, HEAD_ONSET.y, ndl)
    e   = light colour × inc / π × attenuation;   then the HEAD_WHITE knee on max over r, g, b of e × albedo

With the cars protected, "Headlight strength" went from 0.15 to 0.35 (2026-12-17; the owner tunes it in the game):
the beam pool is visible on the open road in dark scenes but restrained (road ahead in the chase view, mean grey
level: TR4 seg 150 34 / 37 / 40 / 43, CL2 T seg 150 49 / 53 / 56 / 61 at 0.15 / 0.25 / 0.35 / 0.5).

So a car face gets at most `car_head` ("Headlights on cars", default `HEAD_CAR` 10 since the owner's in-game check 2026-12-17, was 3 = `HEAD_CAP` on the
track) × what a level face at its place gets (no `HEAD_K` floor on cars: grazing faces stay physical), and one lamp
adds at most `HEAD_WHITE` 0.6 to a pixel. Same scene at 0.4 after: mean 77, the only clipped pixels are the tail
lamps' own glow; the car reads as lit, not glowing (cap 1 / 2 / 3: mean 72 / 76 / 77, the knee does most of it; 10
is about uncapped, the knee stays). It applies to every car's beams on every other car (an opponent's beams on the
player's car too). Which light is a headlight: `light_specular` (`HEAD_SPECULAR`, as on the track). The cheapest
clean way: no extra lights, no cull-mask split (that would need a second pair of shadowed spots for the cars); the
only cost is that the lit car shaders now have a `light()` and must reproduce Godot's diffuse for every other light:
Lambert (measured: Godot 4.7 gave these materials Lambert, not Burley; the player's car in AL1 / CY1 daylight and in
CY2's tunnel is pixel-identical before / after). Lamp reflections in the paint (`LIGHT_GLSL`, the
probe) are emission / environment, not `light()`: unchanged (CY2 seg 636 and CY2 T seg 636 identical). Checks:
`verify/car_materials.gd`, `verify/car_lights.gd`; screenshot with an opponent held in the beams:
`--track=TR4 --opponent=ANSX --seg=150 --oppahead=2 --stand --shot=...` (`--oppahead=<n>`, main.gd: with `--seg`, the
first opponent n nodes ahead in the player's lane, held there).

**Shadows in the beams:** `shadow_enabled`, bias `HEAD_SHADOW_BIAS` 0.03, normal bias 1.0, blur 1.0;
`shadow_caster_mask = CarMesh.CAR_LAYER | HEAD_SHADOW_LAYER` (layers 20 and 19). The car layer holds the player car
(its body never shadows its own beams: the lamps sit in front of it) and later other cars; `HEAD_SHADOW_LAYER` is added
by `main._collect_props` to every roadside prop except one-plane bitmaps (type 4): 3D models (type 1) and the
crossed two-plane bitmaps (type 6) cast from any direction. One-plane bitmaps would cast a line seen edge-on, so they
get lamp-facing copies like the sun's (`update_prop_shadows`, their planes read at the track's load: `cache_prop`): up to `PROP_SHADOWS` (48) pooled `MeshInstance3D`
(`top_level`, `SHADOW_CASTING_SETTING_SHADOWS_ONLY`, layer `HEAD_SHADOW_LAYER` only) for the type-4 props on the nodes
from one behind to `PROP_SHADOW_NODES` (20) ahead, within "Headlight range" and not behind the lamps, nearest first,
not knocked over; each copy turns the plane about its vertical centre line to face the lamps (± 90° wrap).
The sun's caster mask is `0xFFFFF & ~HEAD_SHADOW_LAYER` (the copies are invisible to the sun). The track itself casts
no shadow into the beams (no acne on the road; walls do not cut the beams; a lamp beam through a wall is not possible
within 60 m of road anyway).

**Shadow atlas:** each spot shadow takes one cell of the positional atlas (section 1.5: 88 cells, 4 + 4 of 2048 px, 16
of 1024 px, 64 of 512 px); the omni car shadows of the pool lights take two each. Worst case: 16 omni ("Car shadows
from lights" max) = 32 cells + 2 spots + 7 × 2 opponent spots (a full field, all within 300 m) + 16 × 2 traffic spots
(`TrafficLights.BEAM_CARS`) = 80 of 88; with the default 8 omni 64. A spot without a cell loses its pattern (the rule
above), so the sum has to stay below 88: that is why `BEAM_CARS` is 16 (20 would make it exactly 88). Invisible and
culled lights give their cells back. Measured (2026-12-15, CL1 T, the full field, dense traffic and 16 omnis in view,
each beam's light with against without the other lights' maps): no beam lost at 80 and 88 cells, losses at 104. The mirror's SubViewport has its own atlas. The rear light casts no shadow.

**Lamp glow** (`car_mesh.gd` `LAMP_GLSL`, in both body shaders, as emission in the lit one and added to the albedo in
the unlit one): tail lamps = the texels of the brake-lights mask (`tail_tex`) × the lit tail colour (`tail_on`) ×
`tail_glow`; headlight lenses = texels of the lamp's material class (`head_cls`) within the radius `r` of the lamp
position (mirrored with |x|) × `LENS_COLOR` × `head_glow` (soft edge from 0.6 r, × 0.6 + 0.4 × texel luminance).
`CarLights.step` sets: lens = `LENS_GLOW` (2.0; 4.0 × "Headlight strength" until 2026-12-13) × "Headlight glare" ×
scene_head × amount; tail = `TAIL_GLOW` (1.8) × "Tail light
glow" × amount × (1 - brake) + `BRAKE_GLOW` (3.5, 4.5 until 2026-12-06) × "Brake light glow" × brake. The bloom threshold is 1.3
(smoothstep to 3.3): tail lights bloom weakly, brake lights clearly, on every track by day too. The lens was coupled to
"Headlight strength" until 2026-12-13: at the default 0.15 it got 0.6, below the threshold, so a lit lamp seen from
the front was a flat texture; now the lens is lit at about the threshold (2.0 × 0.6 ... 1 by the texel) and the
glare below carries the brightness. The lens glow is part
of the body, so it vanishes with the body in the cockpit and in-car views: nothing glares into the cockpit camera;
the beams themselves stay (they are not under the body).

**Glare** (2026-12-13, `GLARE_SHADER`; the player's car and every opponent): one additive quad per head lamp (`glare`,
children of the rig at the lens + `GLARE_AHEAD` 3 cm, the rig's +z = the lamp's axis), unshaded, `blend_add`,
`depth_test_disabled`, `fog_disabled`, no shadows, render layer `GLARE_LAYER` (16: the cockpit light probe and the
car's "Reflect scenery" probe skip it). The vertex shader places it per view at the lens (camera-facing, so the
mirror's SubViewport gets its own result) and computes, with c = the lens in view space, θ = the angle between the
lamp's axis and the lens -> camera line, mpp = metres per pixel at the lens' depth:

    lobe   = (exp(-(θ / GLARE_DEG)²) + GLARE_WIDE) × (1 - smoothstep(GLARE_WIDE_DEG.x, .y, θ))   (0 from behind)
    rc     = max(GLARE_CORE_R, GLARE_CORE_PX × mpp)          core radius (gaussian)
    rh     = max(GLARE_HALO_R × (1 + GLARE_HAZE_WIDE × fog_sat(haze)), GLARE_HALO_PX × mpp)   halo radius (exp)
    far    = clamp(sqrt(GLARE_CORE_R / rc), GLARE_FAR_MIN, 1)   far cars: drawn bigger than they are, a bit dimmer
    k      = lobe × far × exp(-GLARE_HAZE × haze × |c|)
    pixel  = HEAD_COLOR × k × glare_e × (GLARE_CORE × exp(-r² / rc²) + GLARE_HALO × exp(-r / rh)) × vis
    glare_e = "Headlight glare" × scene_head × amount   (0 while the body is hidden: the views from the seat)

So the core (6, far above the bloom threshold) blooms, the halo (0.3) is a soft fringe of a few decimetres; a car
100 ... 300 m away still shows a fine point of at least `GLARE_CORE_PX` 1.5 / `GLARE_HALO_PX` 2.5 pixels (minus the
haze). At 900 px picture height the pixel clamps hold from 25 m (core) / 54 m (halo) on; far = 0.5 at 100 m, 0.41 at
150 m, 0.25 at 400 m, its floor `GLARE_FAR_MIN` 0.15 only beyond 1.1 km. Until 2026-12-14 the halo was at least 6 px and
the floor 0.45 (reached at 125 m): far headlights bloomed into one bright cloud. From the side
the glare falls off over 30 ... 55° to a dim rest that ends at 88°. **Occlusion** (`vis`): a depth test would
clip the quad (bigger than the lens) on the own bumper and the road, so it has none; instead the fragment shader
reads the depth texture at the lens' screen position (5 taps `GLARE_TAP_PX` apart) and compares the scene's depth
with the lens' own: a tap counts as hidden where the scene is more than `GLARE_OCC_TOL` + `GLARE_OCC_REL` × depth
nearer, softly over as much again; vis = the mean. The lens itself (the body's surface at the lamp) stays within the
tolerance, walls, other cars and crests hide it, softly at their edges. The depth texture is per viewport, so the
mirror works the same way. Transparent things that write no depth (smoke, skid marks) do not hide it.

**Beam in fog** (2026-12-13, `CONE_SHADER`): one additive cone per head lamp (`cone`, `cone_mesh()`: a 16-sided hull
along +z from the lens, `BEAM_LEN` 16 m, radius `BEAM_R0` 0.1 ... `BEAM_R1` 2.6 m (half angle about 9°, a low beam's
spread; 0.12 ... 1.3 m until the owner's check 2026-12-13), tilted `BEAM_TILT_DEG` 5° down like a low beam (was 2°: did
not read as lowered; the axis meets the road about 7 m ahead), `blend_add`, `depth_draw_never`, `depth_test_disabled`,
same layer. The fragment shader works like the lighthouse beam
(1.10): from the view ray's closest approach to the axis (axis from the node's `MODEL_MATRIX`), the radial profile
(1 - q²)² (q = distance to the axis / the radius there; soft to the rim; front and back face each add half, both
always drawn), along
the beam (1 - a)² / (1 + `BEAM_FALL` × a) (a = 0 at the lens ... 1 at the end: brightest at the lamp, the light
spreading over a growing cross-section; the start ramps in over 0.4 % = 6 cm), a forward-scatter phase mix(`BEAM_BACK`, 1, smoothstep(-0.9, 0.2, cos))
(cos between the beam and the direction towards the camera: 1 from the side on and from the front, `BEAM_BACK` 0.08
looking along the beam from behind, i.e. the chase view), a near fade smoothstep(`BEAM_NEAR`) (2 ... 8 m from the
camera: the look-back camera stands in the shaft), the scene cut and the haze's own fade exp(-haze × distance).
**Scene cut:** the ray crosses the cone over its chord tr ± hc (tr = the ray distance of its closest approach to the
axis, hc = sqrt((R² - dist²) / (1 - b²)), R the radius there, b = cos(ray, axis)); the scene's depth at the pixel is
turned into a ray distance t_scene (view depth / cos(ray, view axis)), and the cone counts × clamp((t_scene - (tr -
hc)) / max(2 hc, `BEAM_SOFT` 0.6 m), 0, 1): the share of the lit chord in front of the scene. So the road, walls and
cars cut it softly (no hard line where the beam meets the road), and the car's own body just behind the lens leaves
the start of the shaft alone. Until 2026-12-13 the fade compared the scene with the hull's front face (as the
lighthouse beam does): at the lamp the own body sits right behind the hull, so the first metre of the shaft faded
away and the beam began some way in front of the lamp (the owner's check of the first screenshots). Energy:

    cone_e   = BEAM_FOG (0.4) × "Beam in fog" × fog_sat(haze) × scene_head × amount × cone_lod
    fog_sat  = 1 - exp(-(haze / BEAM_FOG_REF)^BEAM_FOG_POW)      (REF 0.004, POW 1.5)
             = 0.06 at the default track haze 0.0006, 0.39 at TR4's 0.0025, 0.56 in CL3's forest (0.0035),
               0.63 at TR3's 0.004, 0.98 in TR3's valley zone (0.010); 0 without haze (AL1, CY1, TR2 ...)

`haze` = `CarLights.haze`, set by `main._car_lights` every frame from `SceneLight.haze_now` (the density the depth fog
has at the camera's place: the track haze with its `fog_zones`, × "Haze"; 0 on the test ground), one value for every
car. The opponents' cones fade out between `BEAM_LOD` 60 and 90 m from the camera (`beam_fog_lod`, called by
`Opponent.step_lights`; `cone_lod`), where they are a few pixels; the traffic's have their own distance (below). The cones stay in the views from the seat (the
camera is behind the lamps: the from-behind phase and the near fade keep them a faint hint). The volumetric fog's
scattering of the spots (`HEAD_VOL_FOG` 0.15, TR3 only) is unchanged and adds to it there.

**Third brake lights** (2026-12-06): the export has one palette index (254) for every brake texel, and in the game
all of them light only when braking. Reloaded's tail lights would light the whole mask, so the high spoiler / rear
edge lines of DVIPER, ANSX, MRX7 and TSUPRA glowed as tail lights. `data/lights/cars.json` lists them per car (hand-made,
not by position on the model): `"brake_only": [{"texture": "rsid", "rect": [x0, y0, x1, y1], "what": ...}]`.
`car_mesh.gd` `brake_mask` splits each 254 mask into 8-connected components in texture space; a component whose
bounding box lies inside a rect goes into the mask's green channel. `LAMP_GLSL`: tail_rgb × (tail_glow × r -
tail_only × g), tail_only = the tail lights' part (`TAIL_GLOW` × "Tail light glow" × amount × (1 - brake)): those
texels are dark with the tail lights alone and glow like the rest when braking; lights off or full brake: as before.
Rects (texels of rsid): DVIPER [42, 5, 51, 7] (small line above the tail lamps), ANSX [0, 55, 37, 65] (spoiler
line), MRX7 [268, 71, 279, 76] (short line), TSUPRA [250, 72, 263, 76] (spoiler line). CZR1, F512TR, LDIABL, P911,
TRAFFC have no third brake light (F512TR's second component at x 0 ... 10 is the tail lamp's other part). Contact
sheet: the masks with numbered components (`verify/car_lights.gd` section 3b checks the four). `--write` keeps
`brake_only`.

**Red light behind the car:** one `SpotLight3D` `REAR_AHEAD` behind the rear-most vertex at the tail lamps' height,
aimed back and `REAR_PITCH_DEG` 30° down, `REAR_COLOR`, range `REAR_RANGE` 7 m, angle 65°, no shadow;
energy = `REAR_TAIL` 0.5 × "Tail light glow" × amount × (1 - brake) + `REAR_BRAKE` 2.5 × "Brake light glow" × brake
(smooth with the brake fade). It is cheap (no shadow), so `setup(mesh, false)` for other cars keeps it and drops the
headlight spots.

**Lamp positions** (`data/lights/cars.json`, format `nfsse-car-lights/1`, our own measurements, no EA data): per car `front`
{pos = left lamp (x > 0) in metres in the car frame (y up, z forward), r = lens radius, cls = the material class the
lens glows on, rule, how = auto / override} and `tail` {pos, rule tail_mask, how auto}, plus a `note`.
`verify/car_lights.gd` measures them from the high body model and the material map: auto = the texels of class
`light` in the front 0.6 m (centroid of the left half, r = their spread, clamped to 0.05 ... 0.3); override = a rule
chosen by hand where the plain "light" texels are not the headlamps (pop-up cars, lamps of another class, markers
and indicators nearby), with the reason in `note`: `{"class": c}` (another class), optionally narrowed by
`"texture": key` (only the texels of that texture, e.g. "frnt", "topv") and `"rect": [x0, y0, x1, y1]` (a texel box in
it, inclusive, as in `brake_only`), or `{"uv": [key, u, v], "r": r}` (one texel of a texture, the lamp painted there,
radius by hand). The runtime knows only pos, r and cls: every texel of class cls within r glows, whatever its texture,
so a texture / rect also serves to keep r short of other texels of that class (the TSUPRA's bumper indicators); tail =
the brake-lights mask's texels. Table: GRAPHICS.md "Car lights". `--write` regenerates the
file, without it the verify compares (1 cm) and checks symmetry, front / rear quarter and bounds.

**Traffic** (2026-12-14, `traffic_lights.gd`, `Traffic.lights`; stepped by `main._car_lights`): the road traffic's
headlights, tail / brake / third brake lights, indicators, hazard lights and headlight flash. The states (docs/TRAFFIC.md
"Lights") become faded lamp levels 0 ... 1 per car (`step_car`); head and tail lights follow the rule above
(`CarLights.target`; each car's own tunnel switch with the same two delays). The sliders of the car lights apply too,
"Beams under a roof" by that switch as for the racers (`TrafficCar.lamp_roof`, `CarLights.roof_gain`), and "Headlights on
cars" for the racers' beams on traffic cars.

- *Lamps* (every drawn car): the traffic cars of a model share their materials, so `CarMesh.use_lamp_map` swaps
  `LAMP_GLSL` for `LAMP_MAP_GLSL`: the lamps' texel rects per texture as uniforms (`lamp_r`, `lamp_c`, at most
  `LAMP_RECTS` 8) and the levels as instance uniforms (`lamp_e`, `lamp_b`). A rect smaller than a pixel (a tail lamp from
  about 60 m on at 1600 × 900) is widened to one pixel at full strength (× 1.15 across the car), so far lamps neither
  flicker nor get weaker (until 2026-12-15 a lamp map without mipmaps: lit at 100.3 m, dark at 101.2 m; mipmaps of the
  maximum were tried: lamps of 4 × 4 pixels at 60 m). Only on faces looking ahead or back (|normal z| > 0.4: hood and
  boot lid share the textures), inwards from the outermost lamps; where widened lamps overlap the brighter one per
  colour channel counts. Emission: lens `LENS_GLOW` ×
  "Headlight glare" × scene_head × level; tail / brake as the racers'; indicators `IND_COLOR` × `IND_GLOW`.
- *Lamps of the own models* (`traffic_glb.gd`, 2026-12-28; docs/TRAFFIC.md "Own models"): the same levels and glow values on the models'
  lenses instead of texel rects, the lamp kind per vertex, × the lens' own picture as on the race cars' models (`CarGlb.LAMP_FLOOR`, `LAMP_CONTRAST`).
  Smaller than `LAMP_PX` pixels a lit lens is drawn larger, without its picture. Its places for glare and beams are measured from the lenses at load.
- *Glare* (every drawn car): the headlights' `GLARE_SHADER` quads with one shared material, the level as its instance
  uniform `amp` (1 for the racers); a smaller amber quad per lit indicator lamp (`IND_GLARE` ...), front and rear.
- *Light on the road* from two pools: `BEAM_CARS` (16, the shadow atlas' limit; 6 until 2026-12-15) pairs of the headlight spots (same pattern, range and strength; the
  pattern shared per 10 cm of lamp height) with their fog cones, and `REAR_CARS` (20; 8 until 2026-12-15) of the red rear spots. They go to
  the cars nearest to the camera (the beams: the place 20 m ahead of the car; places behind the camera count ×
  `BEHIND_K`), faded over `SLOT_FADE` when a car gets or loses one. Beams, cones and red lights fade out together between
  `LIGHT_DIST` 200 and 300 m from the camera (until 2026-12-15: beams 130 ... 160, cones 60 ... 90, red lights 60 ... 80 m:
  the owner saw the lights of a car ahead switch on and off at about 100 m). Beam shadows:
  every beam within `OTHER_SHADOW_DIST`, as the opponents' (`CarLights.other_shadow`; only the 2 nearest cars until
  2026-12-15). The beams leave cars out (`light_cull_mask` without
  `CAR_LAYER`): in a queue every car's beams stand a few metres behind the next one's tail and blew out its paint and
  lamps (built before "Headlights on cars" capped that; kept, TODO.md "Car lights follow-ups"); cars still cast shadows
  into them.
- *Blink:* `BLINK_HZ` 1.5 ± `BLINK_SPREAD` per car, lit for `BLINK_DUTY`, starting lit. *Flash:* × `FLASH_GLARE` on lens
  and glare (not × scene_head, by day too), × `FLASH_BEAM` on the beams. Which cars flash, and when: `Traffic.FLASH_SHARE`
  (one in three, once per encounter, at a player coming at the car in its lane within `Traffic.FLASH_RANGE`, 150 m),
  docs/TRAFFIC.md "Reactions".
- *Lamp places:* `data/lights/cars.json` `"traffic"`: per model the texel rects `[texture, x0, y0, x1, y1]` (inclusive, both sides) of
  `head`, `ind_f`, `tail`, `ind_r` and, where painted, `brake` (third brake light), picked by eye on an enlarged contact
  sheet of the model's front and rear pictures with a texel grid; `l` / `r` = the left / right lamp's centre on the
  model, measured from the rects by `verify/car_lights.gd -- --write` (checked without it). The 254 masks of these
  models are stray texels, not lamps, and are not used. No painted lamp: a part of another one stands in (`note`).
- *Cost* (Radeon 9070 XT, 1600 × 900, AL1 T node 650, the player parked, `--fxbench=300,900`, with against
  `--notrafficlights`): 6 + 6 cars per km: GPU 0.91 -> 1.08 ms, whole frame 3.7 -> 4.1 ms; 20 + 20 per km (94 cars
  drawn): GPU 0.93 -> 1.16 ms, frame 5.2 -> 6.1 ms (with 6 beam cars). 20 beam cars against 6 (2026-12-15, same spot):
  6 + 6 per km: GPU 0.95 -> 0.95 ms, frame 4.0 -> 4.0 ms; 20 + 20: GPU 1.17 -> 1.22 ms, frame 6.2 -> 6.4 ms.
  `LIGHT_DIST` and 20 rear cars (2026-12-15, same spot, seed 5, two runs each; at the end lit: beam pairs / rear lights):

  | | old distances, 8 rear | 200 ... 300 m (built) | 250 ... 400 m |
  |---|---|---|---|
  | 6 + 6 per km | frame 3.94 ms, GPU 1.03 ms (4 / 1) | 3.92, 1.02 (5 / 6) | 4.64 and 3.97, 1.02 (8 / 8) |
  | 20 + 20 per km | frame 5.74 ms, GPU 1.20 ms (9 / 5) | 6.11, 1.22 (16 / 16) | 6.40, 1.23 (20 / 20) |

  A shadow map for every beam, shadows up to 120 m for all of them (2026-12-15, same spot, seed 5, means of two runs; the
  last row a race on AL1 T with 7 opponents, `--race --field --launch=150 --fxbench=600,900`):

  | | shadows of 2 cars up to 60 m | every beam a map, shadows up to 120 m (built) |
  |---|---|---|
  | 6 + 6 per km | frame 3.66 ms, render CPU 1.33 ms, GPU 1.02 ms | 3.74, 1.40, 1.07 (5 beam pairs, 3 casting) |
  | 20 + 20 per km | 5.51, 1.49, 1.22 | 6.01, 1.88, 1.36 (16 beam pairs, 9 casting) |
  | full field, 20 + 20 | render CPU 1.37, GPU 1.42 | 1.54, 1.51 (10 beam pairs, 6 casting) |

  Most of it is the maps themselves: with all of them empty 20 + 20 takes 5.82, 1.80, 1.30 ms, so a limit on the
  casting cars would save about 0.2 ms at most.
- *Shadow atlas:* 16 × 2 cells ("Shadow atlas" above).

### 1.9 Cockpit light (cockpit.gd, 2026-12-09; measured since 2026-12-10)

Reloaded only: the game draws the cockpit view's dashboard (`cockpit.gd`, 2D art from the DASH archives, painted in
daylight) at full brightness on every track, in tunnels and at night. Reloaded multiplies it with the light **measured**
at the driver's place (`Cockpit.update_light`, per frame from main.gd `_tunnel_light` right after
`track_lights.update`; the art is drawn with `draw_texture(..., modulate)`). Until 2026-12-10 the light was a
heuristic (scene formula, a roof by the camera node's mode with a 0.25 s low-pass, a sum over the pool lights with
its own falloff and attack / release); in the game it reacted too slowly and knew no bridge, building or tree shadow.

**Light probe** (`Cockpit._build_probe`):

```
quads    two matte white quads (StandardMaterial3D: albedo 1, Lambert, roughness 1, no specular, no fog, cast_shadow
         off), PROBE_QUAD 0.1 m each, side by side; placed every frame at PROBE_POS (0, -0.25, 0.45) m in the
         camera's frame (below and ahead of the eye: the top of the dashboard); normal = camera up tilted
         PROBE_TILT_DEG 20° back towards the driver
layers   "all" quad: PROBE_ALL_LAYER (render layer 18), lit by every light
         "sun" quad: PROBE_SUN_LAYER (render layer 17), left out of the light_cull_mask of the pool lights
         (track_lights.gd) and the car lights (car_lights.gd: headlights and rear light, every car): sun + ambient only
         lamps = "all" - "sun" (per channel, at least 0)
         the main camera, the mirror camera and the car's reflection probe leave both layers out of their cull mask
viewport probe_vp: SubViewport PROBE_PX 32 x 16 (one quad per half), the main World3D, use_hdr_2d (linear values,
         also above 1), positional shadow atlas 0 (pool / car light shadows only cast the cars; not needed here);
         render_target_update_mode ALWAYS only while the cockpit view is shown and "Cockpit light" > 0, else
         DISABLED (like the mirror)
camera   orthographic, 0.16 x 0.08 m (inside both quads: no background pixel), 0.3 m in front of the quads along
         their normal, near 0.05, far 0.6; cull mask PROBE_LAYERS | layer 1 (see the limits: Godot drops every
         light whose own layer is not in the camera's mask; the lights are on layer 1)
env      own Environment: black background, ambient source colour (colour and energy copied from the scene's
         environment every frame, so the tunnel darkness 1.1.1 and the sliders count), linear tonemapper exposure 1,
         no glow, no fog, no reflections: the pixel value is the light the quad gets
read     RenderingServer.frame_post_draw -> RenderingDevice.texture_get_data_async of the probe texture (half
         floats); the data arrives 2 frames later (Cockpit.probe_lag); per quad the mean of a 4 x 4 pixel grid
         (PROBE_SAMPLES). get_image instead stalled the CPU until the GPU finished the frame (4.8 ms of an 8.9 ms
         frame on an M4 Pro); it is used only without a RenderingDevice (Compatibility renderer)
```

What the quads show is Godot's own lighting at that spot: the sun with its shadow map (tunnel roofs, bridges,
buildings, trees, other cars), the ambient, the pool lights (track lamps, tunnel lamps, fire barrels) and the car
lights of every car. The own car does not shade it: its body is hidden in the cockpit view and casts no shadow (a
roof of the own car is left out on purpose: only the surroundings count; the cabriolets would need their own rule).

**Normalisation** (`Cockpit.probe_ref`): the measurement is divided by the luminance the unshadowed "sun" quad gets
under the track's **standard** LIGHT_SCENE entry at default sliders, for the probe's current normal:

```
ref    = lum(ambient colour × ambient + sun colour × sun × max(n · to_sun, 0))        (Cockpit.probe_light)
         ambient, sun = SceneLight.scene_light × scene_brightness, low-sun floor and shadow contrast as apply() does
         them (standard entry, default sliders), to_sun from its sun_rot, n = the probe normal
         the day tracks' standard and R: with DAY_SCENE (1.1.3) and linear colours; T and TR4: the LIGHT_SCENE entry alone
scene  = "sun" quad / ref, / max(1, its largest channel) × scene_factor                (never above the reference)
scene_factor = LIGHT_SCENE "cockpit" of track / variant, else COCKPIT_DARK 0.75 in a "dark" scene, else 1
lamps  = ("all" - "sun") / ref × "Cockpit lamp light"
c      = scene + lamps;  c = lerp(grey of its luminance, c, COCKPIT_TINT 0.6);  c /= max(1, largest channel)
c      = low-pass with PROBE_TAU (default 0: off)                                       (Cockpit.light_now)
d      = lerp(white, c, "Cockpit light range") = 1 - range × (1 - c) per channel           (Cockpit.light_dash)
         default range COCKPIT_RANGE 0.45: brightness and tint swing both shrink to 45 %
dashboard, steering wheel frames, wheel parts over the gauges, gauge faces, speedometer digits, radar lights, gear
lever:  × lerp(white, d, "Cockpit light")                                                (Cockpit.dash_mod)
needles only (backlit):  × grey 1 - (1 - lum(d)) × COCKPIT_INSTR_DIM (0.15) × "Cockpit light"
mirror (real 3D render), the border strips, the map / HUD:  unchanged
```

Why this reference: Godot's Lambert gives exactly `probe_light` (albedo 1: a directional light gives energy × N·L,
the colour ambient its energy; measured on AL1 day: 0.8247 against 0.825, `verify/cockpit_light.gd --check-sun`), so
on the standard variant in open sun the factor is 1 whatever the car's heading, and only what really takes light away
lowers it: a shadow (sun part gone, the ambient stays), a tunnel (roof shadow plus the tunnel darkness), a variant
with less light. The scene_factor stays as a mood knob the measurement cannot replace: TR4's night is lit by a 50°
day sun (the probe measures daylight there), and on the T variants the low sun from behind falls almost square on
the tilted probe (AL1 T measures 1.22 × the reference: capped at 1, then COCKPIT_DARK). The lamp part is not scaled
by it; the lamps' measured light matches Godot's omni formula at the probe (`verify/cockpit_light.gd` column "pool").

**Range compression** (2026-12-10): with the measured light used 1:1 (range 1) the dashboard swung from the full
bitmap in the sun to 0.3 ... 0.5 in shadows and tunnels; in the game (Sebastian, CY1 / CY2) that span was far too
wide. The light is therefore mapped linearly onto [1 - range, 1]: open sun stays exactly 1 (never brighter than the
art), total darkness ends at 1 - range (0.55 at the default), and the tint left after COCKPIT_TINT shrinks by the
same factor (warm lamps / evening sun keep 0.6 × 0.45 ≈ 27 % of their hue), so a sodium lamp only warms the art
slightly. Linear rather than floor + gamma: it keeps the relations between shadow, tunnel and lamps, and range 1
gives exactly the previous picture. Because dash_mod and instr_mod both derive from `d`, gauges, digits and the
needles stay consistent (no lit rectangles). "Cockpit light" then fades d towards white on top.

"Cockpit light" 0 = every modulate exactly white (`Color.WHITE.lerp(c, 0)`): the picture of before, pixel for pixel;
the probe viewport is off then. Without a measurement (`--headless`: the dummy renderer has no textures, no probe is
built; the 2 frames after the probe was switched on; `--cockpitprobe=0`) the "sun" part falls back to `probe_light`
of the current scene light (the quad unshadowed, no lamps).

Measured light c (luminance, before the range; dash at the default range 0.45 in brackets) (DVIPER, 1600x900,
2026-12-10, `verify/cockpit_light.gd` through bg_godot, column "dash"): AL1 start day 1.00 (dash 1.00) (sun 0.999);
CY1 bridge seg 498 in its shadow 0.49 (dash 0.77), seg 497 in the sun 1.00 (1.00); CY2 seg 589 (before the big
tunnel) 1.00, seg 638/639 in the tunnel sun part 0.22 + lamps 0.24 = 0.45 (dash 0.75); TR4 seg 1008 (start line,
globe lamps) 0.3 × 1.00 + lamps 0.36 = 0.66 (dash about 0.85, computed); TR4 without lamps (headless fallback, scene
factor 0.3) 0.30 (dash 0.69); AL1 T start 0.65 (warm; dash about 0.84, computed). Driving into CY2's tunnel at 40 m/s the sun part drops 1.00 -> 0.485 from one probe frame
to the next and the dashboard follows 2 frames later (the async read); TR4's tunnel lamps every ~9 m give a ripple of
about ±0.05 at 40 m/s, no strobing.

Cost: the probe viewport renders 2 quads at 32 x 16 pixels plus the sun's shadow map for its tiny frustum (few
casters). Its CPU render time is 0.15 ... 0.20 ms per frame (RenderingServer.viewport_get_measured_render_time_cpu);
the frame time stayed at the 120 Hz vsync cap with and without it (8.4 ... 8.5 ms, AL1); Metal reports no GPU time, so
the GPU share is not measured (expected small). `--cockpitprobe=<n>` renders it every n-th frame (0 = off: fallback).

Known limits: one light value for the whole dashboard (no hot spot of a lamp on the left); the probe sits at one
point (a shadow edge crossing the dashboard switches it as a whole); the 2-frame read lag; probe viewports smaller
than 32 x 16 lose pool lights in Godot's clustered light assignment (found at 16 x 8: dropouts of up to 60 % of the
lamp light); the probe camera has to see layer 1 because Godot culls lights by the camera's cull mask against the
light's own layers (with the probe layers alone only the ambient arrived), so track geometry inside the 0.55 m deep
probe box would be drawn (only possible with the car inside a wall); the `"cockpit"` values and COCKPIT_DARK are
untuned guesses.

### 1.10 Lighthouse beam (lighthouse.gd, 2026-12-11, CL3 and CL3 T)

Reloaded only: the game's lighthouse (CL3 prop 762 at node 1382, model 0 'fron', 30 vertices, one material) is static,
without a beam, its lantern panes painted with the sky. `Lighthouse` (built by main.gd `_build_lighthouse` only when
`SceneLight.light_scene` has `"lighthouse"`; no node at all on other tracks) turns two beams back to back about the
tower's vertical axis:

- **Lantern position from the model:** `Lighthouse.find_lantern` takes the prop's triangles whose UV covers the centre of
  the lantern windows' UV box (`window`, the box of data/lights/emissive_CL3.json: u 0.27 ... 0.68, v 0.09 ... 0.19) and
  interpolates the painted point (height); x / z = the mean of the lantern faces' vertices (the axis). CL3: Reloaded
  (-304.6, -303.0, 6489.4), 38.3 m above the prop's base (prop height 42.6 m), about 28 m above the road at 1300 and
  36 m at 1350.
- **Rotation:** heading = 360° × time / `period` (game clock from the track load; 0 = +z, growing towards -x like the
  horizon's heading); `--beamangle=<deg>` holds it at a heading (screenshots, checks).
- **Visible beam:** one mesh of two cones (+x and -x, radius `BEAM_R0` 1.8 m at the lantern to `radius` at `length`),
  `BEAM_SHADER`: unshaded, additive, both faces (half each), no depth write, depth test on, `fog_disabled`. Brightness =
  colour × `energy` × radial (1 - q², q = the view ray's closest distance to the beam axis / the cone's radius there:
  ∝ the chord through the cone, soft to 0 at its rim, also seen end-on) × (1 - along)² (fades to the tip) × exp(-haze density ×
  `fog_fade` × distance to the camera) × a soft fade into the depth buffer over 8 m (no hard line where it meets hills)
  × a near fade 3 ... 25 m (the camera inside the beam). Godot's fog is off for it on purpose: on an additive material
  it would add the fog colour; the own exp() keeps the beam visible in the mist and lets it fade with distance.
- **Flash:** a camera-facing glow (`FLASH_SHADER`, 4 m in front of the lantern, `flash_size` across, depth test on)
  of brightness `flash` × smoothstep(cos `flash_deg`, 1, |beam · direction to the camera|) (horizontal), × the same
  fog fade; per view, so the mirror sees its own. The faint lantern glow of data/lights/emissive_CL3.json (0.8) stays as the base.
- **Light on the ground:** one SpotLight3D per beam, no shadow, no specular, no volumetric fog energy, `spot_range`,
  `spot_angle`, aimed `spot_tilt` below the beam (the cone's centre meets flat ground about 90 m out); own nodes, the
  pool lights are untouched.
- **Switch:** panel "Lighthouse beam" (Graphics → "Scenery & effects", at once, no reload), `--nobeam`. In the mirror and the
  car's scenery probe it shows like any scenery.

Values (`LIGHT_SCENE` "lighthouse", the rest from `Lighthouse.DEFAULTS`: period 8 s, colour (1.0, 0.95, 0.8), length
600 m, radius 30 m, flash_deg 15, fog_fade 0.35, spot_range 150 m, spot_angle 12°, spot_tilt 22°, flash_size 14 m):

| | energy | spot_energy | flash |
| --- | --- | --- | --- |
| CL3 (day: subtle) | 0.5 | 15 | 2 |
| CL3 T (evening: clear) | 0.85 | 40 | 4 |

Wider cone (2026-12-11, the author after driving it: "the cone could be a bit wider"): radius 18 -> 30 m at the end,
1.2 -> 1.8 m at the lantern. The first version's rim term (|N·V|², per face) made the wider cone fade out where it is
seen at a grazing angle (CL3 1350, beam 200°: almost gone), so the profile became the radial chord above; energy
0.35 / 0.6 -> 0.5 / 0.85 keeps the core about as bright as before (CL3 T 1330: column peak 141 vs 155 of 255, 1400: 147 vs 145).

The spot energies look large because Godot's spot falls off as 1 / d (attenuation 1) inside its window: at about
100 m it adds a few per cent to the road (CL3 T 1350, beam towards the camera: road luma +3 %).
What shows where (screenshots 2026-12-11): from the road the tower is hidden by the crest until about 1290 and so is
the beam (1250, 706 m: nothing, not even a glow above the crest; the beam's 600 m end does not reach); at 1300 (400 m)
by day a faint pale band in the mist; at 1350 (110 m) the flash at the lantern is clear when a beam faces the
camera; at CL3 T 1350 / 1400 the beams cross the sky as soft warm bands. At 1450 the tower is behind the camera.
Cost: not measurable here (with and without the beam both at the 120 fps cap of the test runs, 8.33 ms).
Check: `verify/lighthouse.gd`.

### 1.11 Anti-aliasing, ambient occlusion, eye adaptation, colour grade, look, road gloss, sun glare (post_fx.gd, 2026-12-15; look, road gloss, sun glare 2026-12-16; speed blur removed 2026-12-21)

`PostFx` (main.gd `post`) holds four modern extras (1.11.1 ... 1.11.4; the motion blur, 1.11.5, and the speed blur, 1.11.6, were removed), the look switch (1.11.7), the road reflections' effect (driven by the track material's road gloss, 1.11.8) and the sun glare (1.11.9), all on by default,
each with a panel control and a command line
switch (docs/SETUP.md). Every constant is in the table 2.8. Cost at the AL1 field start (8 cars, 1600x900, Radeon 9070
XT, `--fxbench=145,265`): render GPU time 1.58 ms mean / 3.03 ms p99 with all four on, 1.30 / 2.73 ms with all off
(`--nomsaa --nossao --noexposure --nograde`); the frame time (5.2 ms) is CPU bound and did not change.

#### 1.11.1 Anti-aliasing

- MSAA 4x (`AA_DEFAULT`) on the main viewport and the rear-view mirror's SubViewport (`add_viewport`). It smooths
  the polygon edges: the low-poly hill and wall silhouettes against the sky, road edges, the cars. Panel "Anti-aliasing"
  Off / MSAA 2x / 4x / 8x (`--msaa=0|2|4|8`, `--nomsaa`).
- Temporal modes TAA and FSR 2 (2026-12-17; `--aa=taa|fsr2`, the same panel row; no MSAA / SMAA with them):
  [GRAPHICS.md](GRAPHICS.md) "Anti-aliasing modes" (wiring, trade-offs, cost).
- Alpha to coverage on the track shader's alpha-cut surfaces (`TRACK_SHADER` with alpha scissor: tree lines, fences,
  signs drawn as part of the track model): `alpha_to_coverage_and_one`, `ALPHA_ANTIALIASING_EDGE` = `ALPHA_EDGE` 0.0
  (Godot ADDS the edge to `ALPHA_SCISSOR_THRESHOLD` when both are set, so the effective edge is the scissor's 0.5),
  `ALPHA_TEXTURE_COORDINATE` = UV in texels. The first version set 0.5 (effective 1.0): every texel below full
  opacity was cut, and near tree walls and fences (magnified, sharp alpha slopes) vanished within ~25 m (AL1 seg 810,
  the owner's report 2026-12-15). Without MSAA it does nothing (the plain cut).
  Tried and rejected: edge 0.3 (the cut grew outwards: the dark fringe texels showed as dots in the sky on AL1 seg 1614, and a near tree line at the AL1 tunnel exit filled its gaps with dark);
  a constant texture coordinate (no mip correction: thin poles turned half transparent, CY1 seg 60).
- The roadside props (StandardMaterial3D sprites, main.gd `_fix_alpha_materials`) first kept the plain cut: with Godot's
  `ALPHA_ANTIALIASING_ALPHA_TO_COVERAGE_AND_TO_ONE` on them the near trees came out half transparent (AL1 seg 1614,
  also after setting `albedo_texture_size` by hand). Cause: the same added edge (Godot's default 0.3 on the scissor 0.5 = 0.8). Since 2026-12-15 they get alpha to coverage
  with edge 0 too (`_fix_alpha_materials`): opaque, smooth edges (AL1 seg 1614).
- Edge seam (fixed 2026-12-15, `TRACK_SHADER` in track_material.gd): with MSAA a dotted dark line ran through the sky
  along the top edge of the painted tree walls and a light seam along the upper edge of the grass slopes (AL1 seg
  1614, CY1 seg 60; the seam faintly without MSAA too). Cause: every track surface spans the texture's v 0 ... 1
  exactly (a terrain strip or fence across: toolkit track_glb.py; checked over all 17 glbs, props aside), the sampler
  repeats (u tiles along the road), so near v = 0 / 1 bilinear filtering blends in the opposite edge row; and under
  MSAA the shader runs at the pixel centre even for edge pixels whose centre lies outside the polygon (Godot has no
  centroid interpolation), so v is extrapolated past 0 and samples the wrapped bottom row: the tree texture's opaque
  dark bottom row passed the alpha cut on the covered samples. Not a crack, not z-fighting, not alpha to coverage
  (stays without it): a sampler with repeat off removed it (and broke the u tiling); clamping v alone removed it.
  Fix: v is clamped to the first / last texel centre of the mip level in use (`textureQueryLod`, sampled with
  `textureGrad` on the unclamped derivatives, so the mip choice is unchanged); u still repeats. Assumes v stays in
  0 ... 1 on every track surface (a future exporter change that tiles v would need it dropped for that material).
- SMAA (`--smaa`, panel checkbox, off): on top of MSAA 4x it changed the AL1 seg 1614 picture by 0.16 / 255 on
  average (MSAA itself: 3.3), mostly by softening the painted textures' own pixel steps. Kept as an option only.
- The fine dot grid of far fences (CY1 seg 60) is in the original texture cut too; with MSAA + alpha to coverage it is
  fainter.

#### 1.11.2 Ambient occlusion

Godot's SSAO (`AO_*`): radius 1.2 m, intensity 1.6 × "Ambient occlusion" (`--ssao=<k>`, 0 ... 2, `--nossao` = 0),
power 1.6, detail 0.3, horizon 0.08, sharpness 0.98, light affect 0.2. It darkens the ambient light (and 20 % of the
direct light) where geometry is close: under the car (the clearest effect: CY1 seg 60 chase view), at wall feet and in
tunnel corners (AL1 seg 1606). The sky has no depth and is never touched; no halos seen on the low-poly slopes (CY1).
SSIL (screen-space indirect light) was tried at radius 3 m, intensity 0.6: 0.17 / 255 mean change on CY1 seg 60, not
visible; left out (the textures are painted with their bounce light).

#### 1.11.3 Eye adaptation

Not Godot's auto exposure: that measures the picture's luminance and drives every scene towards one mean, so it would
brighten the painted dark tunnels (AL1, AL3, CL2) for good and shift the painted horizon with every view. Instead the
road says what the eye sees, so the result is exactly the same each time and the exposure is exactly 1 whenever the
eye has settled:

```
run_w   = smoothstep(EXP_RUN_MIN_M 50, EXP_RUN_FULL_M 70, length of the camera's tunnel run)   (bridges, arches: 0)
lum     = lerp(1, EXP_TUNNEL_LUM 0.35, run_w × smoothstep(0, EXP_DEPTH_RAMP_M 15, tunnel_depth))   (PostFx.scene_luminance)
adapted = log-space follower of lum: tau EXP_TAU_BRIGHT 0.7 s towards brighter, EXP_TAU_DARK 1.0 s towards darker
exposure = clamp((lum / adapted) ^ (EXP_STRENGTH 0.5 × "Eye adaptation"), EXP_MIN 0.85, EXP_MAX 1.35)
```

The exposure goes into `Environment.tonemap_exposure` of the world and the mirror's environments (one eye: the mirror
never pumps on its own). Godot's glow sees the exposed picture (copy.glsl, first glow pass: `color *= glow_exposure`
before the threshold, checked in the 4.6 source 2026-12-16; earlier versions of this file said the opposite), so at the
peak of the glare (1.35) the sky reaches the threshold 1.3 by a hair (smoothstep 1.3 ... 3.3: a faint glow at most). AL1 seg 1598 at
150 km/h, chase view: in the tunnel 0.97 ... 1.0, at the exit 1.35 for about 0.4 s, 1.2 after 1 s, 1.06 after 2 s.
Driving in, the picture dims to at most 0.85 and comes back to 1 as the eye adapts (a 72 m tunnel at speed ends before
that: it stays a little darker than painted, the intended mild darkening). `--seg` starts, resets and track changes
snap the eye to the new place (no flash). The 2D cockpit dashboard keeps its own probe light (1.9), it does not flash.
Panel "Eye adaptation" (Post FX → "Look & exposure") 0 ... 2 (`--exposure=<k>`, `--noexposure` = 0).

#### 1.11.4 Colour grade

`LIGHT_SCENE` field `"grade"` (track entry, inherited by its variants like the other fields; a variant may set its own,
`{}` = neutral): `{"brightness", "contrast", "saturation"}` (Godot's adjustments, 1 = neutral) and
`{"gain": Color, "lift": Color}` (per-channel curve out = lift + in × (gain - lift), a 256-wide GradientTexture1D as the
colour correction: gain tints the highlights, lift the shadows; default white / black). Applied after the tonemapper
to the whole frame including the painted sky and the mirror. Panel "Colour grade" 0 ... 2 moves every value that far
from neutral (`--grade=<k>`, `--nograde` = 0). Two more fields since 2026-12-18 (Remastered's postcard grade,
GRAPHICS.md "Look variants"): `"green_sat"` = × the saturation of the yellows and greens (hue 50 ... 150°, soft
edges) and `"green_hue"` = a hue shift of the greens in degrees (negative = towards gold; in full from 75 to 140°,
none below 50 and above 165°; value and saturation kept). With either set the curve and both go into one 3D lookup
table (`PostFx._grade_lut`, `LUT_N` 24 per side) instead of the 1D curve. (The photographic variants' `shadow_sat`,
screen-space indirect light and light from the ground were removed with those variants on 2026-12-18.) First guesses (2026-12-15, for the author to tune):

| Track | grade | Mood |
|---|---|---|
| CL1 (T, R inherit) | saturation 1.08, contrast 1.03, gain (1, 0.975, 0.93), lift (0.012, 0.006, 0) | warm coastal sun (seg 300: mean blue -7, green -3 of 255) |
| AL3 (R inherits) | saturation 0.95, contrast 1.04, gain (0.95, 0.98, 1), lift (0, 0.004, 0.012) | cool snowy alpine light |
| AL3 T | `{}` (neutral) | the cool grade fought the sunset |

#### 1.11.5 Motion blur

Removed 2026-12-17 (owner), history in git.

#### 1.11.6 Speed blur

Removed 2026-12-21 (owner): the screen-space view blur also smeared the opponents beside the car and the road under
it (a sharp patch around the own car); it does not suit a racing game with other cars close by. History in git
(speed_blur.gd, restored 2026-12-18, reworked 2026-12-17).

#### 1.11.7 Look: Classic / Modern (post_fx.gd `LOOK_*`, vignette.gd, 2026-12-16)

With Remastered (`--remastered`) a track's look variant can lay its own `LIGHT_SCENE` fields over the track's
(`SceneLight.look_scene`, read by `light_scene()`), replace the track's grade and set the film curve (`PostFx.tone`:
tonemapper, white, AgX contrast, × the exposure). All of it is listed in one place: GRAPHICS.md "Look variants".

Reloaded only. Until 2026-12-16 the picture went through the linear tonemapper at exposure 1 (chosen so the painted
horizon keeps its colours): every lit surface shows its texture, but the whole looks pale and everything above 1
clips flat white. The panel switch "Look" (Post FX → "Look & exposure", `--look=classic|modern`) keeps that as
**Classic** (exactly the old look: linear, exposure 1, the track grade alone, no vignette, bloom threshold 1.3) and
adds **Modern** (default):

```
exposure   look_exposure 1.25 × the eye adaptation (1.11.3; its glare may reach LOOK_EXP_MAX 1.5 instead of 1.35)
vignette   vignette.gd (CompositorEffect, main camera, after the sun glare, HDR before glow and tonemapper):
           × 1 - k × smoothstep(0.3, 1, r)^2, r = distance from the picture centre / half diagonal; k = 0.3
tonemapper Godot's AgX: tonemap_agx_white 3.0, tonemap_agx_contrast 1.25 (the allenwp curve: 0.18 -> 0.18, toe below,
           Reinhard-like shoulder reaching 1 at "white"; Rec.2020 inset / outset matrices)
grade      the track's grade (1.11.4) × the base grade: contrast × 1.08, saturation × 1.2 (Godot's adjustments, in
           sRGB after the tonemapper; contrast and saturation around fixed pivots compose exactly as products)
bloom      glow_hdr_threshold = GLOW_HDR_THRESHOLD 1.3 × look_exposure (the glow sees the exposed picture, 1.11.3)
```

Why AgX and not Filmic: AgX desaturates very bright lights towards white the way film does (the TR4 neon and the
tubes turn into white-hot cores with coloured halos instead of flat magenta blobs) and keeps hues stable; Godot's
Filmic (Hable) curve is per channel, so bright saturated lights skew towards yellow / cyan and its shoulder starts low
(it greys the painted sky more for the same mid-tones). AgX's desaturation of the mid-tones is undone by the base
saturation.

Calibration (a numerical model of Godot 4.6's AgX shader and adjustments, run over 3000 pixels of every horizon
picture and 400 of each of 80 random track textures; mean sRGB luminance and chroma max - min against Classic):
level sunlit surfaces (L 1) -0.001 (unchanged), the painted sky +0.016 (4 / 255 brighter), shadows (L 0.4) ±0, sun-facing
faces (L 1.25) -0.003; chroma ×1.14 (lit), ×1.11 (sky), ×1.25 (shadow); luminance spread ×1.11 in the shadows. A grey
ramp (input -> sRGB 0 ... 255, Classic in brackets): 0.01 -> 13 (25), 0.03 -> 42 (48), 0.1 -> 96 (89), 0.18 -> 130 (118),
0.5 -> 190 (188), 1.0 -> 225 (255), 1.25 -> 235 (255), 2.5 -> 255. So: deeper darks, brighter mid-tones, whites a little
below full white with everything above rolling off instead of clipping. AgX white 3 instead of Godot's 16.3: 16.3 greys
the whole picture (1.0 -> 203 / 255 at exposure 1). AgX contrast above 1.25 crushes the night tracks' darks (1.4:
0.01 -> 3 / 255).

Measured in the screenshots (1600x900, `workspaces/postfx/shots/lookA_<T>_classic.png` / `_modern.png`, pairs
`lookA_<T>_pair.png`; mean luminance / spread / chroma of the whole frame incl. HUD): CL1 seg 300 73.2 / 43.7 / 30.9 ->
73.2 / 48.7 / 39.3; TR3 seg 150 108.0 / 58.5 / 18.1 -> 108.8 / 61.4 / 20.1; TR4 seg 1008 (night) 48.9 / 45.6 / 23.8 ->
43.6 / 52.8 / 25.6 (darker: the toe deepens the night, the lamps and neon brighter); CY2 tunnel seg 636 cockpit 47.1 /
47.4 / 15.3 -> 45.5 / 48.3 / 18.6.

Recalibrated with it (everything else unchanged and why):
- Bloom threshold: × look_exposure (above), so the same pixels bloom; the intensity (0.8) stays: the halo goes through
  the same exposure and curve as the light.
- Haze and fog colours: unchanged. The fog is unlit and mixed in HDR before the tonemapper, like the painted sky; both
  pass through the same exposure and curve, so the far scenery still blends into the picture (the horizon fog too).
- Cockpit light (1.9): unchanged. The probe has its own linear environment and measures light, not picture values;
  its normalisation "open sun = the art as painted" still holds because L ≈ 1 keeps its brightness in Modern. Known
  difference: the 2D dashboard art does not get the base grade (it would also grade the mirror picture drawn inside
  it, which already has it), so it is a little less saturated than the 3D picture.
- Eye adaptation: EXP_MIN 0.85 kept; the upper clamp LOOK_EXP_MAX 1.5 (Classic 1.35) because the curve rolls the glare
  off where the linear tonemapper clipped the sky white at once.
- Shadow contrast, sun and ambient per track, the CL1 and AL3 grades: unchanged (the toe already deepens the shadows;
  the track grades multiply onto the base grade). TR3 / TR4 ambient: still the untuned guesses (0.75 / 0.6), the same in
  both looks; tune with "Ambient" in Modern and bake into `LIGHT_SCENE` (that changes Classic too).

Knobs (panel, all live, "(Modern only)" in Classic; table 2.8): "Look", "Film curve white" (`--agxwhite`, 2 ... 16),
"Film curve contrast" (`--agxcontrast`, 1 ... 2), "Look exposure" (`--lookexposure`, 0.5 ... 2), "Base contrast"
(`--basecontrast`, 0.8 ... 1.3), "Base saturation" (`--basesat`, 0 ... 1.6), "Vignette" (`--vignette`, 0 ... 1).
The mirror's environments get the same tonemapper, exposure, threshold and grade (`sync_mirror`), not the vignette.
Cost: the vignette is one in-place compute pass (negligible); AgX costs the same as linear in Godot's tonemap pass.

#### 1.11.8 Road gloss and road reflections (track_material.gd `ROAD_*`, road_reflections.gd, 2026-12-16; rough sheen and grain 2026-12-27)

Reloaded only: Classic, Remastered and Reimagined. The road is dry, stony asphalt. It mirrors nothing: sky, a low sun and the lamps lay a broad sheen on it, stronger
towards grazing views, and its stones break that sheen up near the camera. The owner's words: a rough structure and yet a
diffuse reflection. A first version of 2026-12-27 (edd66d6: roughness down to 0.12, a water film on CL3 T and in CY1's tunnel, traced
outlines of rock, lamps and tail lights) looked wet and was dropped. TR4 keeps its flat road of 2026-12-17.

**Which surfaces are road.** `TrackSurfaces.road_strips` (track_surfaces.gd, from the glb's terrain strips, cached per
track): a strip (`terrain_chunk_<c>_<s>_...`, its `_over<k>` cut pieces included) is road where its centre lies between
the node's verges (`TrackRoad.verge_l` / `verge_r`, `ROAD_MARGIN` 0.5 m wider), within `ROAD_HEIGHT_TOL` 1 m of the
road plane (not a tunnel roof: strip 0 in the tunnel node modes lies over the road) and parallel to it
(`|normal · plane normal|` ≥ `ROAD_MIN_NY` 0.9: not a wall; the road plane, not world up, because TR4's hills tilt the
road itself 35°). Result on the 16 tracks checked (all but AL22): strips 4 and 5 (A6-A0-A1) everywhere, strip 3 on TR3 (two left lanes) and in
places on AL1, AL2, CL1, CL2, CY2 (lane splits), strip 6 in 15 TR4 chunks; shoulders, verges, walls and terrain never.
`TrackMaterial.apply_to` gives those meshes the road variant of `TRACK_SHADER` (placeholders 2, 4 and the slot of
`TRACK_LIGHT`, the shared `light()`; its own material per glb material, meta `track_mat_<V>_road`); the skid marks
take `TRACK_LIGHT` with the slot empty (matte). Remastered (`--remastered`, GRAPHICS.md "Remastered") shares the sheen, the tag and the
reflections (`TrackMaterial.ROAD_FUNCS`); its asphalt's own roughness and normal map are the grain there, without the stones.

**Roads with their own grain** share two more pieces: `ROAD_OWN` (fragment: roughness map -> gloss, tag, `m_rough`) and `ROAD_GLOW` (the sheen on that
roughness and normal, in `TRACK_LIGHT`'s slot). Remastered's strips use them, and so does Reimagined's road (docs/REIMAGINED.md): `corridor.gdshader` is one
surface from wall to wall and only its asphalt is road. `TrackMaterial.with_road(code, mean)` puts the shared road into such a shader file: it defines `ROAD_LIT`,
fills in `ROAD_OWN` and appends `light()`; the shader scales `road_s` by its share of asphalt and keeps everything else at 0.95 or below. There the sun and
the lamps keep Lambert's diffuse, as the ground beyond the walls has it, and what is not road keeps Godot's own highlight (`plain`). The material joins `road_extra`, so all panel knobs reach
it. Wheel tracks, seals, lids and paint are at most 0.04 smoother than the asphalt (0.524), which nobody can take for a mirror. Tag range: `ROAD_GRAIN_OWN`, as Remastered.

**Grain** (`road_grain_at`, changed 2026-12-28): a pattern of stones around 0, part of the surface. It varies the texture's brightness,
× 1 + `ROAD_GRAIN` 0.27 × pattern (mean 1, standard deviation about 7 %, painted lines half), so it shows in every light: sun, shade and SDFGI's light,
lamps, headlights, tail lights. The gloss varies only weakly with it, × `ROAD_GRAIN_GLOSS` 0.75 ... 1.25, in the highlight and in the reflections. (Until then it was in the
gloss alone, × 0.2 ... 1.8: the red light behind the car, mostly gloss, showed pimples and the road beside it none.) No micro normal: a 2° sun
would turn it into black and white. World-anchored, so it does not swim:

```
stones  ROAD_STONE_M 2.2 cm: each its own gloss, duller between them        (weight 1.0)
noise   3 x = 6.6 cm, 8 x = 18 cm, 30 x = 66 cm                             (0.6, 0.3, 0.2)
```

The road textures' texels are 9.4 cm long (along the road) and 2.0 cm wide (measured from the meshes' uv; CL, AL, CY; TR 9 ... 12 and 2.0 ... 2.5 cm).
The stones are a quarter of a texel's length: coarser than real grit (about 1 cm), which suits the textures, finer than the texels.
At 7.5 cm they read as cobbles, at 3 cm with hard edges as a mosaic. Every size fades out
(`smoothstep(0.5, 1.4)` of pixel / size) before a pixel covers it: the stones some 4 ... 7 m from the chase camera at 900 rows, the noise by about 10, 17 and 32 m. Beyond, the road is evenly rough and has the texture's own colour, equally bright on average.

**The tag.** The reflection pass sees no material, only depth and Godot's normal-roughness buffer. `ROUGHNESS` of the
road is therefore only a tag (the diffuse uses roughness 1 in `light()`): one of the five values 126 ... 122 of 255 = the gloss
from one end of `road_tag_range` to the other (`ROAD_GRAIN_GLOSS`; `ROAD_GRAIN_OWN` 0.2 ... 1.8 with Remastered, whose roughness map is its grain), dithered between them; the pass averages a pixel with its four neighbours. Everything else must stay off those
values: 127 (roughness 1) or at most 121 (0.95). So the ground, plants and props of Remastered and Reimagined, the water and the car paint
are held at 0.95 or below. `StandardMaterial3D` props with a roughness texture cannot be held; the pass takes only surfaces less than about 45°
from level (`LEVEL_MIN` 0.7) with a road neighbour. The tag survives MSAA (checked with 4x: the resolve picks one sample, it does not
average). `SPECULAR` stays 0: Godot's own path would show SDFGI's coarse voxels instead of the sky.

**Glow in `light()`** (`road_glow`; lamps, the red rear light, a high sun; not the headlights, 1.8). `LIGHT_SCENE` "road_sheen" (1; TR3 0.2, TR4 0)
blends from the old term to it:

```
old   = GGX(0.55) × light × ROAD_SPEC 0.3 × "Road gloss" × track's base × (lamps ROAD_LAMP 0.15),
        soft knee at min(ROAD_SPEC_WHITE 0.05, ROAD_SPEC_REL 0.5 × this light's diffuse × albedo)
glow  = GGX(lamps ROAD_LAMP_ROUGHNESS 0.40, sun ROAD_ROUGHNESS 0.58) × light × ROAD_SHEEN_SPEC (sun 0.4, lamps 6) × "Road gloss" × grain
        soft knee at ROAD_SHEEN_CAP 0.75 × this light's diffuse on a white surface × grain
```

(both × F0 0.04, Schlick-GGX visibility; × the square of the light's own specular, which holds the red rear light, 0.4, down.) The cap follows the light
that lands on the road, not its texture: CY1's black tar glows under its lamps, a road no lamp reaches stays black. The lamps' lobe is
tighter than the sky's: at 0.58 a tunnel's lamps ran into one even grey. TR3's dark road stands under strong, low wall lamps: at "road_sheen" 1 it turned yellow-grey, hence 0.2.

**Reflections** (`RoadReflections`, road_reflections.gd, a CompositorEffect first on the main camera, after the
transparent pass, before the sun glare and vignette, HDR before glow and tonemapper; resolved colour and depth
under MSAA; `needs_normal_roughness`):

```
trace (1/4 resolution, DIV), per road pixel:
  P, N from depth and buffer normal; R = reflect(view, N); ray P -> P + R × reach (100 m, ends kept in front of the near plane)
  `steps` (24) screen-space steps, t² spacing (dense near), jittered per pixel and frame, perspective-correct depth;
  hit: the ray behind the depth buffer by less than THICK_M 0.25 m + THICK_K 0.02 × distance + this step's own depth
  span, not within MIN_TRAVEL_M 0.3 m, not the road itself (flat rays graze it at a break of its slope); 6 bisection steps
  hit colour = picture there (4 samples), soft knee WHITE 1
  no hit = the ray's vanishing point in the picture, held at the picture's edge: sky there -> the baked sky in the
     ray's true direction; something else there -> that colour (5 samples across, so it changes softly); × `sky`
  a hit fades into "no hit" within EDGE_FADE 8 % of the picture's edge and over the last 40 % of the reach;
  rays turned towards the camera fade out; + the path of a low sun
blur (1/4 resolution), across, then along the picture's vertical, over road samples only: Gaussian, radius along
  = picture height × (BLUR 0.004 + 0.42 × rough²) = 15 % at 0.58, across 0.35 × that
composite (full resolution, in place): × Karis' analytic environment BRDF (F0 0.04), × ROAD_REFL 1 (physical), × "Road gloss",
  × the grain, × the depth fog
```

The blur is what makes it a sheen: the rock beside CL3 T's road is a broad warm veil, not an image; lamps and cars leave no outline.

- **The sky** (`bake_sky`): the upper half of the radiance map, 128 × 32, read back once per load (and when the sky changes: another variant,
  Remastered's sky, the sun slider turning it), so both sky shaders keep their own orientation and energy. The painted day
  skies are strongly saturated and would turn the road blue. A colour bluer than the track's ambient at half its saturation goes `SKY_CALM` 85 % of the way to
  that hue at the same luminance, a warmer one stays, as SDFGI's sky tint (1.11.10) but per texel: sunsets stay warm.
- **A low sun's path** (`sun_path`; full below 8° elevation, none above 20°, `SUN_LOW`; there `light()` with its shadow takes over): the sun's GGX highlight
  (× `SUN_GAIN` 3, soft knee `SUN_WHITE` 3.5) is part of the reflection. In `light()` it was cut by the sun's shadow with a hard line down the lane (CL3 T seg 121:
  `ATTENUATION` alone showed the line). The shadow is real, most likely a guard rail's at the bend 50 m ahead, but a 2° sun only grazes the
  uphill road, so nothing but the highlight shows it. What hides the path now: the sun's own place in the picture (`sun_seen`, 5 depth samples: rock, a
  tunnel's roof) and things close behind the road (the car), not a far rail. The diffuse sunlight and all shadows are untouched.
- **Where the sky is hidden**: the picture itself tells. In a tunnel the vanishing point shows its roof, in AL3's
  canyon the rock, in CY2's cutting the wall, so no sky lies on the road there, without a step at the portals or
  where a ray leaves the picture. Outside the picture this is a guess from its edge.

**Car paint.** The "Reflect scenery" probe draws the road's material. Sheen, grain and film are left out
there (`ROAD_MAIN`: only cameras that draw `RemasteredMaterial.DETAIL_LAYER`, which the probe does not) and in SDFGI's voxel
pass: both get the road of 2026-12-17. The reflection pass runs on the main camera only.

Why not Godot's own SSR (`Environment.ssr_enabled`): it works on every surface with roughness below 0.6, so it also
took over the car paint's clear coat and the glass (part B, which ride on Godot's specular path): CL1 field start with
it on, the Viper's rear panel darker by up to 123 / 255 (`workspaces/postfx/shots/lookC/godot_ssr_car_off_on.png`, left off, right on); and its strength cannot be
set (fixed F0 0.04, faded only by the roughness). Ours touches the road only, has a strength and the lamp knee.

**Rain later.** "Road dampness" (`TrackMaterial.wetness`, 0 ... 1, default 0, no track sets it) lays a film of water on every road: roughness towards
`ROAD_WET_ROUGHNESS` 0.12 (the blur follows it), no grain, the texture × (1 - `ROAD_WET_DARK` 0.3), the highlights' cap up to `ROAD_WET_WHITE` 0.6,
lamps in the reflections up to `WHITE` 12 with `LAMP_GAIN` 4. A rain pass would drive it (and maybe add puddles) and call `set_road_gloss`.

**Rear-view mirror: no reflections, on purpose.** The mirror's camera has no compositor: its picture is small and reversed, a screen-space trace
there finds little, and it keeps the mirror free of edge artefacts and cost. Its road still has the lamps' glow and the grain (they are in the
material), but no sky sheen and no sun path.

**Interactions.** Look (AgX, exposure 1.25): the reflection is added in HDR before the tonemapper, so it rolls off like
the rest. The headlights add no gloss on the road (their own term, 1.8). A reflection is added under smoke lying over the road (faint).

**TR4** ("road_gloss" 0.0625, "road_refl" 0.1875, "road_sheen" 0): the old `light()` term, no sky, no grain; only the blur of its faint
reflections is new. Seg 1008, road pixels against the original: mean absolute difference 0.2 ... 0.3 / 255 (two identical runs 0.02), mean brightness
unchanged, its dark pixels 15.1 -> 15.2.

**Known limits.** Things outside the picture are not reflected (lamps through `light()` only). A tall thing just outside its edge
does not hide the sky. A car standing in a shadow while the camera sees the low sun still has the path before it. Shoulders are no road strips and stay matte, so on
tracks with a paved shoulder sheen and grain end at the line (seen on TR3 with a strong sheen). At the very bottom of the picture single stones can be made out as cells.

Debug: `--ssrview` shows on the road the reflection alone × 4, `--ssrview=gloss` the gloss read from the tag.

Cost: CL3 T drive (150 km/h, 540 frames, two runs each, median GPU ms, original -> now): 2560×1440 native without AA 3.03 / 3.03 ->
3.42 / 3.25, FSR 2 at 0.67 3.02 / 2.99 -> 3.46 / 3.14: about +0.3 ms, the two runs apart by 0.2 ... 0.3 (edd66d6 in the same session, one run: 3.38 / 3.26).

Pictures and clips (2026-12-27): workspaces/road-surface/shots/ (`*_before_v1_after.png`, `*_unreal_new.png`, `CL3_T_road_close.png`,
`*_before_v1_after.mp4`; v1 = edd66d6).

Knobs (panel Lighting → "Road surface"; table 2.8, per track 3.7): "Road gloss" (`--roadgloss=<k>`), "Road sky reflection" (`--roadsky=<k>`),
"Road grain" (`--roadgrain=<k>`), "Road dampness" (`--roadwet=<k>`), "Road reflection steps" (`--ssrsteps=<n>`, `--nossr`),
"Road reflection reach" (`--ssrreach=<m>`).

#### 1.11.9 Sun glare (sun_glare.gd, post_fx.gd `GL_*`, 2026-12-16)

Reloaded only ("Mehr Lametta" part D). Looking towards the sun, a soft glare sits on it: a small core, a halo and a
wide faint veil (the contrast a real lens loses around the sun), and a few very faint lens ghosts on the line from the
sun through the projection centre. A CompositorEffect on the main camera, after the road reflections and before the
vignette (HDR, before Godot's glow and the tonemapper): the glare is added in linear light, so the glow blooms its core
and AgX rolls it off (Modern) instead of clipping it flat; the eye adaptation's exposure applies to it too (brighter
glare when driving out of a tunnel). The rear-view mirror (no compositor), the 2D dashboard and the HUD get none.

```
glare     s × sun colour × (3.0 × exp(-(r / 0.008)^2)            core: only on sky pixels (the sun itself), whiter
                           + 0.45 / (1 + (r / 0.045)^2)^1.5       halo
                           + 0.06 × exp(-r / 0.35))               veil;  r = distance to the sun / picture height × size
ghosts    s × ghosts × sun colour × 4 soft discs at t = 0.55, 1.35, 1.75, 2.25 of the way sun -> centre (2 = mirror
          point), radius 0.018 ... 0.11 picture heights, intensity 0.07 ... 0.025, tinted amber / green / blue / violet
s         "Sun glare" k × scene "glare" × edge fade × (1 - tunnel darkness) × visibility
```

- **Where the sun is:** the light's direction (scene_light.gd `sun`, so the "Sun elevation" / "Sun heading" sliders
  move it), projected with the main camera. Behind the camera: off. Screen edge: full from `GL_EDGE_IN` 6 % inside the
  picture's edge, none `GL_EDGE_OUT` 4 % beyond it (the halo fades out as the sun leaves the picture).
- **Painted sun:** the scene suns stand on the painted sun in the chase view (1.1.2, since 2026-12-16; part D's
  per-scene "glare_row" stopgap is gone). The picture's rows follow the view's fov (main.gd `_set_horizon_scale`), so
  `PostFx.sun_view_dir` maps the light's elevation the same way: `tan(el_view) = tan(el) × rows_per_tan(96°) /
  rows_per_tan(view)` at the light's heading (unchanged in the chase views; × 0.825 in the cockpit), also with the sun
  sliders moved. Checked on CL3 T seg 100 and TR5 seg 0, chase and cockpit: the glare on the disc. TR3's sun (rays
  at 12°, heading 180) has no glare (below).
- **Occlusion:** pass 1 takes 64 depth taps in a disc of 0.012 picture heights (× size) around the sun (taps off the
  picture clamped to its edge); the share that sees the sky is the visibility, eased on the GPU over `GL_TAU` 0.08 s
  (a one-float storage buffer, no read-back; it jumps on the first frame and after a camera cut), so a tree, a
  building, a hill, the tunnel roof or a car in front dims it smoothly. The core is drawn only on sky pixels, so a
  branch in front of the sun stays dark while the halo still bleeds around it. Known limit: the painted horizon has no
  depth, so painted mountains or a painted skyline in front of a light set below them do not hide it (no scene does
  this with the values above).
- **Tunnels:** × (1 - `TrackModes.tunnel_dark` of the camera): off deeper than 25 m into a long tunnel (full at 75 m),
  so the far exit seen from inside shows none; near the portal it fades in with the opening (under short bridges and
  underpasses the roof hides the sun by depth).
- **Dark and evening scenes:** `LIGHT_SCENE` "glare" (default 0 in a "dark" scene, else 1). The night / misty
  standards TR3, TR4, TR7: 0 (no visible sun; TR4's 50° sun is a light trick). The evening preset (AL, CL, CY, TR6 T):
  1, because every one of them paints a low sun or a sunset glow, and a warm glare on it is what those pictures show;
  the glare takes the sun's colour (normalised), so it is warm there. The overcast preset (TR3, TR7 T: grey skies, no
  disc): 0. TR1 / TR2 T: 0.6 (a whole sun disc through thin clouds).
- **Day tracks** (1.1.3): only TR5 (the painted disc at 22°); `"glare"` 0 on the others, where no sun is painted.

Cost (AL1 field start as 1.11, `--sunelev=10` so the sun is on the picture, two runs each): render GPU 1.82 / 1.82 ms
mean on, 1.79 / 1.80 off (`--nosunglare`): about +0.02 ms. Off the picture, behind the camera, in tunnels and in dark
scenes the effect is disabled (no cost).

Screenshots (2026-12-16, workspaces/postfx/shots/lookD/, before = `--nosunglare`): `vergleichD_CL1_tiefe_Sonne.jpg`
(CL1 seg 300, `--sunelev=10 --sunheading=45`), `vergleichD_CL3T_Abend.jpg` (CL3 T seg 100: the glare on the painted
disc), `vergleichD_CL1_verdeckt.jpg` (sun half / fully behind a palm), `vergleichD_CY2_Tunnel.jpg` (the exit at seg
766, deep in the tunnel at seg 752).

Knobs (panel Post FX → "Sun glare"; table 2.8): "Sun glare" (`--sunglare=<k>`, 0 ... 2,
default 1, 0 = off; `--nosunglare`), "Sun glare size" (`--glaresize=<k>`, 0.5 ... 2, default 1), "Lens ghosts"
(`--glareghosts=<k>`, 0 ... 2, default 1, 0 = none).

#### 1.11.10 SDFGI (sdfgi.gd, 2026-12-26)

Godot's own dynamic global illumination, on by default since 2026-12-27 (the owner's decision). Off: `--nosdfgi` or the
panel's checkbox (Graphics → "Quality & performance"); the picture is then as without it (cost not compared). Open: the
cost on tracks with tunnels is not measured; the canyon of AL3 T (below).

- **It replaces the flat ambient, it does not add to it** (Godot 4.7.2, scene_forward_clustered.glsl: `mix` by the GI
  buffer's alpha, for the ambient and for the sky's reflection). From about 70 % of the last cascade's reach it fades
  back to the flat ambient, so there is no edge; a difference in level or hue shows as a drift there.
- **Level:** SDFGI's rays read the sky, whose light is not the scene's hand-set ambient. `sdfgi_energy` = luminance of
  the flat ambient (`ambient_light_color` × `ambient_track`) / luminance of the sky's light from above (read once per
  track load, `RenderingServer.sky_bake_panorama`) × the slider; the `light_indirect_energy` of the sun and the track
  lamps is divided by the same factor, so their bounce keeps its size. AL1's and AL3's dark blue skies need 5.4 and
  5.2 (`LEVEL_MAX` 16; the first round's 4 left them a quarter too dark). On CL1 Remastered (film curve) the open road
  still came out about 10 % brighter in the first round, before the tint.
- **Hue** (`_apply_tint`, "SDFGI sky tint"): the painted skies are far more saturated than a real sky's light (blue / red
  AL1 13, AL3 11, CY1 3.2), which turned roads and shadows blue or turquoise. The light is moved towards the track's
  ambient colour by `tint_k` (per channel in stops, same luminance), but only as far as the sky is *bluer* than that
  colour: full from half a stop on (`COOL_FULL`), nothing for a warmer sky. So one rule covers all tracks: the sunsets
  (CL3 T, TR1 T) keep the warm light that is SDFGI's gain there. The two sky shaders do it in the pass for the
  radiance map only (`AT_CUBEMAP_PASS`, uniform `gi_tint`, 0 while SDFGI is off): the visible sky, the car's coat, the
  sea and the landscape sample the picture themselves and do not change; what else reads the radiance map (sky
  reflections beyond the cascades and in the mirror) takes the tinted colour while SDFGI is on. A sky much greener than
  the ambient but not bluer would not be caught.
- **Tunnels** (`_tunnel_copy`, `_apply_rest`, "SDFGI tunnel light"): the flat ambient, with the tunnel darkness (1.1.1),
  does nothing inside the cascades. The lamps do reach the voxels (dynamic lights, up to 128 per cascade; CY1 has 46 on,
  AL1's tunnels have none), but the walls' textures have the darkness painted in (1 ... 2 %) and a voxel stores 5 bits per
  channel, so 66 ... 97 % of their texels were exactly black and bounced nothing. The strips of the chunks with tunnel
  nodes therefore go into the voxels as undrawn copies with another end of fragment() (`VOXEL_CODE`): their colour
  raised to `WALL_ALBEDO`, plus a weak light of their own (`gi_rest`), `tunnel_k` × the flat ambient (× the track's
  `tunnel_ambient`). Only GI rays that hit a tunnel wall bring it back, so it fades out at the portals by itself.
- **Canyons** (`_apply_rest`, "SDFGI shade light", 2026-12-27): AL3's canyon (seg 560 ... 720, around the tunnel at 616 ... 639)
  came out nearly black. Measured at seg 584 (road, linear, Look Classic without grade): the day light (1.1.3) takes
  20 % off, SDFGI 78 %. That is the walls' occlusion: the road sees 23 % of the sky, and the rock is painted so dark
  (2 ... 9 %, the snow above it 23 %) that hardly anything bounces back. In the Modern look's film curve the rest falls into the
  toe. So the terrain gives a weak light back outdoors too, as the tunnels' walls do: a ray that meets it brings
  `shade_k` × the flat ambient (uniform `gi_rest`, added in the voxel pass only, never drawn). A spot gets as much of
  it as the terrain hides of the sky, so it needs no list of canyons and open ground hardly changes (table).
- **Below the horizon** (`LOW_MAX`): the sky shader repeats the picture's last pixel there. On AL3 that is white snow, 13 ×
  the sky's mean, and the terrain is an open shell: it shone in under the walls' feet as a glowing band in the dark
  canyon. The radiance map (not the visible sky) now holds at most `LOW_MAX` × the sky's light from above there. Of the standard
  pictures only AL3's is far over it (TR5 1.4, TR3 1.1).
- **The T variants too** (the owner's decision, 2026-12-27): AL3 T's canyon had the same glowing wall feet, a blood-red
  road and a nearly black car. The sunsets keep their warm light (CL3 T, TR1 T in the table).

  | Linear luminance (Modern), before -> after | Whole picture | Road beside the car |
  |---|---|---|
  | AL3 612 (canyon, half in the sun) | 0.092 -> 0.122 | 0.008 -> 0.040 |
  | AL3 584 (canyon) | 0.039 -> 0.041 (the glow is gone) | 0.003 -> 0.034 (flat ambient 0.037) |
  | AL3 676 (canyon) | 0.027 -> 0.046 | 0.005 -> 0.037 |
  | AL2 1600 (rock shade) | 0.037 -> 0.041 | 0.012 -> 0.020 (flat ambient 0.018) |
  | CY2 330 (street walls) | 0.183 -> 0.188 | 0.022 -> 0.026 |
  | AL1 200, AL3 1335 (open) | 0.107 -> 0.108, 0.211 -> 0.211 | 0.113 -> 0.115, 0.196 -> 0.203 |
  | AL1 1602 (tunnel) | unchanged | unchanged |
  | AL3 T 584 (canyon) | 0.040 -> 0.052 | 0.013 -> 0.054 |
  | CL3 T 143, TR1 T 79 (open) | 0.116 -> 0.120, 0.151 -> 0.152 | 0.017 -> 0.018, 0.142 -> 0.145 |

  Ruled out: a brighter painted zenith (AL3's is only 13 % under the sky's mean, AL2's 23 %); raising the walls' colour alone (-61 %
  instead of -64 %); only steep faces giving light back (the rock stays darker). The limit now is the painted rock.
  All these numbers are from before AL2's and AL3's painted sides got their bright pictures (1.1.1): the left walls at AL3
  584 and AL2 1600 were darker then.
- **What is voxelised** (`_tag`): Godot takes every `GeometryInstance3D` with `gi_mode` STATIC, its default. While
  SDFGI is on everything is set to DISABLED (it still receives the light) except the track's own surfaces without
  the water and the fences, the near distant landscape and the 3D models / two-sided bitmaps of at least `PROP_MIN`.
  Cars, particles, grass, trees, Remastered's props and posts stay out.
- **Shaders in the voxel pass:** it runs the whole fragment(): ALBEDO and EMISSION are stored (the painted lamps
  light their surroundings), light() is not used. The lit side of a voxel comes from the vertex normal, and the
  converter's track meshes have theirs pointing inwards: the track shaders turn it over in an orthogonal pass (else
  sunlit ground bounces nothing). The props on `StandardMaterial3D` keep the wrong side. The landscape's haze is
  left out there.
- **Mirror and probes:** the mirror gets a copy of the environment without SDFGI, the cockpit probe has its own
  environment, Godot leaves reflection probes out: all three keep the flat ambient.

Settings: cells of 0.4 m, 5 cascades (410 m), Y scale 75 %, bounce 0.5, no occlusion test, Godot's defaults for rays and
frames to converge. At 300 km/h the first cascade (±26 m) scrolls about 26 times a second; 0.2 m would double that
for detail the speed hides, and with 4 cascades the fade would sit at 140 m, in plain sight on a wide track.

Cost (CL1 Remastered, FSR 2, driving 150 km/h, seg 12 / 330, `--perf=sdfgi`, median GPU ms): 2560x1440 +0.5 / +0.7,
5120x1440 +0.8 / +0.9; the frames in which a cascade scrolls about +1.0 ... 1.8 (95th percentile).

## 2. Every knob

Columns: where (file, identifier, line), default, range, effect, interactions, how to change, how to check.
"Panel" = game panel (F1), mostly the tabs Lighting and Post FX (yellow labels; the tuning rows in their folded
"Advanced: ..." groups; docs/SETUP.md "Game panel" lists every tab and group). Panel sliders are live and not saved: bake values found in the
game into the constants or data files.

### 2.1 Scene light and shadows (scene_light.gd)

| Knob | Where | Default | Range | Effect | Interactions | Change | Check |
|---|---|---|---|---|---|---|---|
| Sun direction | `SUN_ROTATION_DEG`, per scene `LIGHT_SCENE.sun_rot` (x = -elevation, y = -heading of the sun) | (-50, 30, 0)°: 50° elevation; T variants see 3.6 | any | shadow direction, sin(elevation) in L and in `contrast_light` | `apply_sun_dir` before the model loads (the sun-facing prop shadow copies are turned at load, main.gd `_turn_sun_shadows` after a slider move); the coat glint's `sun_dir` (`car_sun`); live: "Sun elevation" / "Sun heading" sliders | constant / table | `verify/shadow_contrast.gd` (elevations 15 ... 85°), `verify/variants.gd` |
| "Sun elevation" slider | `sun_elev_set` (NAN = scene), `SUN_ELEV_MIN/_MAX`, `add_sun_controls` | the scene's `sun_rot` elevation | 2 ... 85° (step 1) | sun height: shadow length, `sin(el)` in L (energies stay the scene's) | reset on track / variant change (`reset_sun`); re-runs `apply` and main.gd `_turn_sun_shadows`; = that `sun_rot` in `LIGHT_SCENE` | panel, `--sunelev=<deg>` (all tracks) | label "(track N°)", `verify/shadow_contrast.gd` section 3 |
| "Sun heading" slider | `sun_heading_set` (NAN = scene) | the scene's heading | 0 ... 359° (step 1), `sun_rot.y = -heading` | shadow direction | as "Sun elevation" | panel, `--sunheading=<deg>` (all tracks) | label, `verify/shadow_contrast.gd` section 3 |
| Sun colour | `LIGHT_SCENE.sun_color` | white | colour | tint of sunlit surfaces | coat glint colour | table (presets, 1.7) | - |
| Sun energy | `SUN_ENERGY` | 0.8 | ≥ 0 | sunlit brightness | base of `LIGHT_SCENE.sun`; coat glint ∝ sun energy up to `COAT_SUN_ENERGY_MAX` 1.5 | constant (global) or `LIGHT_SCENE.sun` (per track) | label of "Brightness" / "Shadow contrast" shows the result |
| Ambient energy | `AMBIENT_ENERGY` | 0.4 | ≥ 0 | brightness of shadows and faces away from the sun | everything lit by the scene: track, props, car, probe, mirror env | constant (global) or `LIGHT_SCENE.ambient` | "Ambient" label |
| Tunnel darkness start | `track_modes.gd` `TUNNEL_DARK_START_M` | 25 m | ≥ 0 | depth into a tunnel (to the nearer portal) where the darkness begins; runs up to twice this long stay lit | short passages vs. long tunnels (1.1.1) | constant | `TrackModes.tunnel_dark` profile; screenshots |
| Tunnel darkness ramp | `track_modes.gd` `TUNNEL_DARK_RAMP_M` | 50 m | > 0 | depth over which the darkness rises (smoothstep) to 1 | full darkness from 2 × (start + ramp) = 150 m runs | constant | as above |
| Tunnel ambient | `TUNNEL_AMBIENT_MIN` | 1.0 (off; 0.5 tried, 1.1.1) | 0 ... 1 | ambient × this at full tunnel darkness (× the track's value from `apply`) | only the ambient; sun, pool lights, emissive lights, car lamps unchanged; the car darkens with it | constant | `verify/shadow_contrast.gd` (outside tunnels unchanged); screenshots |
| Tunnel ambient per track | `LIGHT_SCENE` field `"tunnel_ambient"` (`SceneLight.tunnel_amb_min`, set by `apply`) | missing = `TUNNEL_AMBIENT_MIN`; **CY2 0.5** (first guess 2026-12-07, also CY2 T / R) | 0 ... 1 | replaces `TUNNEL_AMBIENT_MIN` for that track (a variant entry may override it) | darkness ramp `TUNNEL_DARK_*` unchanged: CY2's short tunnels (48 ... 73 m) get at most 0.27 of it, the 1058 m tunnel the full value from about 75 m in | edit the table | screenshot CY2 seg 717 |
| Ambient colour | `AMBIENT_COLOR`, per scene `LIGHT_SCENE.ambient_color` | white | colour | tint of shadows | not the sky (a horizon picture does not tint the track); the variant presets set a warm / grey one | constant / table | - |
| Track light scene | `LIGHT_SCENE` | TR3 {ambient 0.75, sun 3.684, haze 0.004, sun_rot (-12, -180, 0)}, TR5 {sun_rot (-22, 0, 0), sun 1.531}, TR4 {ambient 0.6, sun 1.0, haze 0.0025, haze_color}, haze 0 on AL1/AL2/AL22/AL3/CY1/TR2 (AL2 / AL22: a lake fog zone over it); others 1.0; variant entries "<T>/T" (3.6) | fields `ambient`, `sun`, `brightness` (1.0), `contrast` (0.0), `bloom`, `haze`, `haze_color`, `fog_zones` (2.5), `sun_rot`, `sun_color`, `ambient_color`, `shadow_min` (× the "Low-sun shadow" d, 1.0; TR7 T 0); variant entries also `preset` | per-track factors, see 1.1; variants 1.7 | sliders multiply / add on top | edit the table | `verify/shadow_contrast.gd` (iterates every listed track and variant) |
| Day light | `SceneLight.DAY_PRESET`, `DAY_SCENE`, `day_on`, `day_fields` | table in 1.1.3 | fields as `LIGHT_SCENE`, plus `lit`, `preset` | the light of the day tracks and TR4 over `LIGHT_SCENE` | standard and R only; not TR3, TR7, T, Remastered's looks | edit the tables | `verify/day_light.gd` |
| Sunlit level | `DAY_PRESET.lit`, per track `DAY_SCENE.lit` | 1.08 | > the ambient's luminance | luminance of level sunlit white ground; the sun's factor follows from it | colours, elevation and ambient change the shadows, not this level | table | `verify/day_light.gd` prints the energies |
| Variant presets | `LIGHT_PRESETS` | evening, overcast (1.7) | fields as `LIGHT_SCENE` | shared base of the T entries | the variant entry's own fields win | edit the table | `verify/shadow_contrast.gd` |
| Texture variant | main.gd `variant`, "Variant" selector (`_scan_variants`), `_apply_variant` | Standard | Standard, Evening (T), Rally (R): what `gamedata/tracks/<T>/var/` holds | textures, horizon, animated frames, light scene, lamp colours | the track is reloaded | panel, `--variant=T\|R` | `verify/variants.gd -- --track=<T>` |
| "Ambient" slider | `ambient_k`, `AMBIENT_K_MAX`, `add_ambient_control` | 1.0 | 0 ... 1.5 (step 0.05) | ambient × k | before brightness and contrast; also darkens L | panel, `--ambient=<k>` | label |
| "Brightness" slider | `brightness_k`, `BRIGHTNESS_K_MIN/_MAX`, `add_brightness_control` | 1.0 | 0.3 ... 1.5 | sun and ambient × k (contrast kept) | × `LIGHT_SCENE.brightness` | panel, `--brightness=<k>` | label, `verify/shadow_contrast.gd` |
| "Shadow contrast" slider | `shadow_contrast`, `add_shadow_contrast_control` | 0.0 | -1 ... 1 | c > 0 darker shadows, c < 0 weaker, L constant | + `LIGHT_SCENE.contrast`, clamped; c > 0 raises sun energy (coat glint grows, up to 1.5) | panel, `--shadowcontrast=<c>` | label, `verify/shadow_contrast.gd` |
| Contrast strength | `SHADOW_CONTRAST_MAX_REDUCTION` | 0.8 | 0 ... 1 | ambient taken away at c = 1 | - | constant | `verify/shadow_contrast.gd` |
| Flatten strength | `SHADOW_FLATTEN_MAX` | 0.8 | 0 ... 1 | share of the way ambient -> L at c = -1 | - | constant | `verify/shadow_contrast.gd` |
| Min sin | `SHADOW_CONTRAST_MIN_SIN` | 0.05 | > 0 | guard for a low sun | - | constant | - |
| "Low-sun shadow" slider | `shadow_min`, `SHADOW_MIN_DEFAULT`, `SHADOW_MIN_MAX`, `shadow_floor`, `add_shadow_min_control` | 0.45 | 0 ... 0.8 (step 0.05; 0 = the old light) | the sun carries at least d of a level sunlit surface's L: ambient ≤ (1 - d) L, sun raised, L constant (1.5.1) | after brightness, before the shadow contrast; only acts where sun × sin(el) < d L (low suns, overcast); raises the sun energy (coat glint, sun-facing faces) | panel, `--shadowmin=<d>`; per scene × LIGHT_SCENE `shadow_min` (TR7 T 0: flat overcast) | label ("not needed" / the floored energies), `verify/shadow_contrast.gd` section 4 |
| Low-sun face cap | track_material.gd `SUN_FACE_CAP`, `SUN_FACE_KNEE`, `sun_light_consts` (TRACK_SHADER `light()`, skid marks) | 10, 0.5 | cap > 1 / knee 0 ... 1 (1e6 = the old light) | the sun's diffuse on a track face at most ≈ cap × a level face's (soft knee from knee × cap); stops the 1 / sin(el) sun energy of a 2 ... 6° sun from burning sun-facing walls white (1.5.1) | identical for suns above ≈ 20° (Burley × N·L ≤ 1.74); props and cars not affected; the road gloss's knee follows the capped diffuse | constant | CL3 T `--seg=143` and CL2 T `--seg=100 --pan=180` screenshots |
| Shadow bias | `SUN_SHADOW_BIAS`, `SUN_SHADOW_NORMAL_BIAS` (the least), `SUN_FILTER_Q` | 0.02 m, 1.5, soft 3 / hard 2 | small | car shadow meets the tyres vs. acne (depth bias: a gap at the tyres at a low sun; normal bias: too little = the lit road shadows itself, too much = shadow edges reach too far at a low sun) | depth bias raised below blur 0.5 only (`sun_bias_for`); normal bias follows blur, soft / hard, elevation and atlas size (`sun_normal_bias_for`, `sun_bias`; 1.5.1) | constant | `verify/shadow_contrast.gd` section 4, screenshots |
| Shadow distance | `SUN_SHADOW_MAX_DISTANCE`, `_DIST_MIN/_MAX`, `set_shadow_distance`, `add_shadow_controls` | **500 m** (since 2026-12-05; 110 m before) | 80 ... 500 m (step 10) | how far sun shadows reach; splits / fade scale with it | `SUN_SHADOW_SPLITS` (range ends 50 / 110 / 240 m at 500 m, 20 / 37 / 64 m at 80 m; first end 12 m until 2026-12-27) / `_SPLIT_EXP` / `_FADE_M`; atlas 16384 in project.godot (8192 before; +400 MB); a longer first range = thin shadows even farther ahead, a coarser car shadow (GRAPHICS.md "Light and camera") | panel "Shadow distance", `--shadowdist=<m>` | label |
| Soft shadows | `SUN_SOFT_FILTER` / `SUN_HARD_FILTER`, `set_soft_shadows` | on (Soft High) | on / off | wide, smooth filter; off = old hard values | normal bias (1.5.1) | panel checkbox, `--hardshadows` | - |
| Softness | `SUN_SOFT_BLUR` × slider k (`SUN_SOFT_DEFAULT_K`), `SUN_SOFT_BLUR_MIN` | 1.5 × 0.65 = 0.975 (k 1.5 until 2026-12-27) | k 0 ... 2 | shadow blur, in shadow texels: higher = thin shadows paler | depth and normal bias (1.5.1) | panel, `--softness=<k>` | - |
| Tonemapper | `build` (Classic), post_fx.gd `apply_look` | Look "Modern": AgX, exposure 1.25 (1.11.7); "Classic": linear, exposure 1 | - | Classic: HDR clips at 1; Modern: rolls off above 1; above `GLOW_HDR_THRESHOLD` (× the look's exposure) it also blooms (2.5) | emissive strength > 1 shows as bloom and in the probe; the eye adaptation (2.8) moves the exposure for a moment at long tunnel portals and returns it to the look's base | panel "Look" and its sliders (2.8) | `lookA_*` screenshot pairs |

### 2.2 Emissive painted lights (track_material.gd + data/lights/emissive_<T>.json)

| Knob | Where | Default | Range | Effect | Interactions | Change | Check |
|---|---|---|---|---|---|---|---|
| "Light glow" | `glow_gain`, `add_glow_control`, `set_glow` | 1.0 | 0 ... 2 (step 0.05) | × all emission (track textures and glowing sprites); 0 = no emission | car reflects the track's via the probe ("Reflect scenery") | panel, `--glow=<k>` | `--glowview` (track textures only) |
| "Far glow" | `far_glow`, `FAR_GLOW_DEFAULT` / `_MAX`, `add_far_glow_control`, `set_far_glow` | 1.0 | 0 ... 2 (step 0.05) | far thin lights keep their peak emission (peak mip chains, section 1.2); 0 = the old mean | × "Light glow" and strength; feeds the bloom (1.6); near lights unchanged | panel, `--farglow=<k>` | TR4 `--seg=300 --stand` pair with `--farglow=0` |
| Mask view | `glow_view` | off | - | the mask in magenta on darkened listed textures | - | `--glowview` | - |
| `texture` | emissive JSON entry | - | glb material `background/<id>` or FAM id `<chunk>/<id>` | which material glows | unlisted materials keep the plain shader | JSON | `--glowview` |
| `threshold` [lo, hi] | entry; loader default [0.5, 0.8] | per entry | 0 ... 1 (sRGB luminance) | which texels glow, edge softness | lower lo = more texels glow | JSON | `--glowview` |
| `strength` | entry; loader default 1.0 (shader uniform default 0) | 4 or 6 | ≥ 0 (HDR) | emission brightness | > 1 clips in view, matters for the probe | JSON | screenshot of the car's paint |
| `tint` | entry (optional) | [1, 1, 1] | rgb factor | colour of the emission | - | JSON | - |
| `uv` [u0, v0, u1, v1] | entry (optional) | [0, 0, 1, 1] | box in the texture tile, v down | restricts the mask to part of the tile | - | JSON | `--glowview` |
| `sprites` | top-level list (optional) | - | `{"descr" or "material", "threshold", "strength", "saturation"?, "uv"?, "tint"?}` | roadside props that glow (`load_sprite_emissive`, `load_static_sprite_emissive`, `sprite_emission`) | `sprite_emit_mats` for "Light glow" | JSON | `verify/prop_anim.gd --check` (all tracks), screenshot |
| sprite `descr` | sprite entry | - | animated description of `<T>_anim.json` | one emission texture per frame, swapped with the frame | - | JSON | `verify/prop_anim.gd --check` |
| sprite `material` | sprite entry | - | glb material name: `foreground/0/3200` (bitmap slot; CY1: `foreground/7/0000`), `props/2/0/assets/ANT` (3D model) | static props: one emission texture per material, shared by every prop drawing it (`static_sprite_emission`, kept as meta `sprite_emit`) | an entry with both keys counts as animated | JSON | `verify/prop_anim.gd --check` (listed found and glowing, nothing else) |
| sprite `threshold` [lo, hi] | sprite entry; default [0.55, 0.8] | per entry | 0 ... 1 (max channel) | which texels glow | the HSV value, so saturated neon passes | JSON | - |
| sprite `saturation` [lo, hi] | sprite entry (optional) | - | 0 ... 1 | keeps white / grey texels dark (TR4 flashers: the unlit lens) | - | JSON | - |
| sprite `tint` | sprite entry (optional) | [1, 1, 1] | rgb factor 0 ... 1 | colour of the emission (baked into the emission texture, so at most the texel colour) | - | JSON | screenshot |
| sprite `strength` | sprite entry; default 1.0 | 1.5 | ≥ 0 | `emission_energy_multiplier` = strength × "Light glow" | the props are ambient-only in the probe: no car reflection of the glow | JSON | - |

Values per track: section 3.3.

### 2.3 Pool lights (track_lights.gd)

| Knob | Where | Default | Range | Effect | Interactions | Change | Check |
|---|---|---|---|---|---|---|---|
| "Track lights" | `TrackLights.enabled`, `TrackLights.add_controls` | on | on / off | all pool lights (tunnel, street, fire, edge, signs, towers) and with them all lamp reflections on the car | - | panel checkbox, `--nolights` | `verify/track_lights.gd -- --track=<T> --nolights` |
| "Light strength" | `TrackLights.strength` | 1.0 | 0 ... 2 (step 0.05) | × every pool light's energy | also × the car reflection's radiance | panel, `--lightstrength=<k>` | label |
| Scene lamp gain / reach | `DAY_SCENE` / `LIGHT_SCENE` fields `"lamps"`, `"lamp_reach"` (`TrackLights.scene_gain`, `scene_reach`, set by `SceneLight.apply`) | 1; TR4 3 / 1.5 | ≥ 0 | × energy / range of the pool lights in the open (classes with `outside`) | not the tunnel classes; not their image in the car's paint; × "Light strength" | table | `verify/track_lights.gd -- --track=TR4`, screenshot TR4 seg 1008 |
| "Light distance" | `TrackLights.distance`, `DISTANCE_MIN` / `_MAX`; `fade_near()` / `fade_far()` | 1.0 (150 m, to 250 m) | 0.5 ... 2 (step 0.05) | × `FADE_NEAR` and `FADE_FAR`; the search window follows `fade_far()` | above about 1.4 more lamps rank within the full-energy distance than `POOL_SIZE` on CY3 (the nearest keep their light, the farthest go dark); GPU cost grows with it (TR4 seg 1006: 8.75 ms at 0.5, 8.93 at 1, 9.00 at 2) | panel (label shows the metres), `--lightdistance=<k>` (factor) or `<m>` (> 10: metres of full energy, / 150) | label, `verify/track_lights.gd -- --track=<T> --lightdistance=<k>` |
| Pool size | `POOL_SIZE` | 96 | ≥ max lamps ranked within `FADE_NEAR` (section 3.4) | lights available at once | cost per light; `verify/track_lights.gd` prints `max_wanted`, `max_near` and the pool's own cut (`TrackLights.min_cut`) | constant | `verify/track_lights.gd` (`max_near` ≤ `POOL_SIZE`, no lamp within `fade_near()` without a light) |
| Kinds | `KINDS` | tunnels, street, fire, edge, signs, towers, foundry | - | which `data/lights/<kind>_<T>.json` load | a new kind needs an entry here | constant | - |
| Street lamps by day / night | `STREET_KIND`, `street_on`, `load_track` | on only where `LIGHT_SCENE` "dark" | - | street_<T>.json loaded only in a dark scene (night tracks, T variants) | the same flag as the headlights' Auto; to light them on a day scene give it "dark" (also turns the headlights on) or change `street_on` | `LIGHT_SCENE` | `verify/track_lights.gd` section 0 |
| Classes | `CLASSES` l.51-87 | section 3.2 | per field below | per lamp type | - | constant | `verify/track_lights.gd` |
| class `energy` | `CLASSES` | 0.8 ... 10 | ≥ 0 | light on surfaces | does NOT change the car reflection (radiance uses `E / energy`) | constant | screenshot `--stand` |
| class `range` | `CLASSES` | 8 ... 40 m | > 0 | where the light ends | too short leaves nothing on the road (fire: 20 m) | constant | screenshot |
| class `attenuation` | `CLASSES` | 0.7 ... 1.2 | Godot omni exponent | falloff; lower = reaches farther | - | constant | screenshot |
| class `inset` | `CLASSES` | 0 ... 0.8 m | ≥ 0 | light moved off the painted lamp towards 2.5 m above the road centre (no hot spot in the ceiling) | `TARGET_HEIGHT` l.88 (2.5 m); verify checks clearances | constant | `verify/track_lights.gd` |
| class `flicker`, `flicker_hz` | `CLASSES` | 0 / 0; fire 0.15 / 6 Hz | 0 ... 1 | relative energy dip | phase per lamp (`_flicker` l.279) | constant | `verify/track_lights.gd` (fire) |
| class `outside` | `CLASSES` (optional) | missing = `OUTSIDE_GAIN` | 0 ... 1 | energy with the camera outside a tunnel | all street / fire / edge classes and `tunnel_truss` have 1.0 | constant | `verify/track_lights.gd` (TR7 full energy) |
| class `size` | `CLASSES` | 0.3 ... 1.2 m | > 0 | radius of the lamp's reflection sphere | - | constant | `verify/track_lights.gd` (size > 0) |
| class `radiance` | `CLASSES` | 5 ... 10 | ≥ 0 | brightness of the reflection at full class energy | × colour × `E / energy` | constant | `verify/track_lights.gd` (radiance bound) |
| class `length` | `CLASSES` (optional) | 0 | ≥ 0 | tube length; carried to `lr_cl.w` but NOT used by the shader yet | - | constant | - |
| File `gain` | `data/lights/<kind>_<T>.json` top level | 1.0 if missing | ≥ 0 | × energy of all lamps of the file (the track's lamp gain: day 0.5, night 1.0) | also scales the car reflection | JSON | `verify/track_lights.gd` |
| Group `rgb` | JSON group | per group | 0 ... 255 | light and reflection colour | - | JSON | - |
| Group `anim` | JSON group (fire, signs, foundry) | e.g. delay 16, frame_gain 5 values | - | energy per sprite frame (0 = off in that frame) | must match `<T>_anim.json` | JSON | `verify/track_lights.gd` (anim) |
| Group `anim.frame_rgb` | JSON group (optional; TR4 Cash Cabaret) | missing = `rgb` | one [r, g, b] per frame | light and reflection colour per frame (`anim_color`) | same clock as `frame_gain` | JSON | `verify/track_lights.gd` (anim: colour per clock, shining lights' colour) |
| Lamp position | JSON `lamps` [node, x, y, z (, prop)] | measured | raw TRI axes, m | where the light is | prop index: knocked over = off | JSON (re-measure, see GRAPHICS.md) | `verify/track_lights.gd` (placement) |
| Group `surface` | JSON group (foundry: TR7's channel) | - | `{"texture", "v", "above", "step", "runs"}` | lamps above a glowing floor texture (no prop) | checks only, not read by `track_lights.gd` | JSON | `verify/track_lights.gd` (lamp `above` m over the texture at row v, one every `step` nodes (default 4), no gap in `runs`) |
| Search window | `BEHIND_NODES`, `AHEAD_MAX`, `step_len` | 4 behind; ahead until the road has run `fade_far()` (42 ... 44 nodes at 250 m, node spacing 4.5 ... 7.8 m), at most 200 | nodes | which lamps are considered | follows "Light distance" (about 90 nodes at 2.0); cost of `update` 0.04 ... 0.07 ms per frame, worst 0.15 ms (CY3) | constant | `verify/track_lights.gd` (prints `max_window`; checks 250 m fit within `AHEAD_MAX` from every node) |
| Behind weight | `BEHIND_WEIGHT` l.91 | 2.5 | ≥ 1 | lamps behind the camera rank farther | - | constant | - |
| Distance fade | `FADE_NEAR`, `FADE_FAR` | 150 m, 250 m (until 2026-12-05 60 / 110 m: lamps lit up visibly in view with a lower ambient) | NEAR < FAR | full energy up to NEAR, 0 from FAR, both × "Light distance" | verify requires no unlit lamp within `fade_near()`; more lamps in reach need a bigger pool | constant | `verify/track_lights.gd` |
| Pool fade | `FADE_TIME` l.94 | 0.35 s | > 0 | fade in / out when a lamp joins / leaves | - | constant | - |
| Outside gain | `OUTSIDE_GAIN` l.95 | 0.4 | 0 ... 1 | energy of classes without `outside` with the camera outside a tunnel | camera tunnel amount (`TUNNEL_SHORT_M` / `_LONG_M`); TR4's arch 88-91 never counts as tunnel | constant | - |
| Specular of the omni | `_ready` l.130 `light_specular` | 0.5 | 0 ... | Godot's own specular of the pool lights | the car's lamp reflections come from `LIGHT_GLSL`, not from this | code | - |
| "Car shadows from lights" | `TrackLights.shadow_count`, `SHADOW_MAX`; `car_shadows`, `add_controls` | 8 | 0 ... 16 (0 = off) | the n pool lights contributing most at the car (above the threshold) cast the car's shadow (1.5) | off with "Track lights"; one shadow map each (cost); the sun's car shadow stays; the atlas holds 20 omni shadows (4 at 2048, 16 at 1024 px) | panel, `--lightshadows=<n>` | `verify/track_lights.gd` (section 9: ≤ n, threshold, caster mask, strongest, no jumps, TR4 tubes) |
| "Light shadow threshold" | `TrackLights.shadow_min`, default `SHADOW_MIN_SCORE`, slider max `SHADOW_MIN_MAX` | 0.05 | 0 ... 0.5 (step 0.01) | lights contributing less at the car (score, 1.5) get no shadow, holders included | higher = fewer shadows, only the close lamps; 0 = only the count limits | panel, `--lightshadowmin=<f>` | `verify/track_lights.gd` (section 9: every holder ≥ threshold) |
| "Light shadow opacity" | `TrackLights.shadow_opacity` | 0.8 | 0 ... 1 (step 0.05) | how much of a light the car blocks (`shadow_opacity` at full fade) | × the shadow fade weight | panel, `--lightshadowopacity=<f>` | - |
| Shadow fade | `SHADOW_FADE_TIME` | 0.3 s | > 0 | fade in / out of a car shadow when a light gains / loses it | a newcomer waits until a leaving shadow has faded out | constant | `verify/track_lights.gd` (opacity step ≤ dt / fade × opacity) |
| Shadow hysteresis | `SHADOW_HYST` | 1.5 | ≥ 1 | a light holding a shadow ranks this many times stronger | higher = fewer swaps, a weaker light may keep it longer | constant | `verify/track_lights.gd` (holder's score × hyst ≥ n-th best) |
| Shadow caster mask | `_ready`: `shadow_caster_mask = CarMesh.CAR_LAYER` | car layer (1 << 19) | layer bits | only the car casts pool shadows | every car mesh must be on `CAR_LAYER` (body, wells, tyres) | code | `verify/track_lights.gd` |
| Shadow bias | `SHADOW_BIAS`, `SHADOW_NORMAL_BIAS`, `SHADOW_BLUR` | 0.05, 0.6, 1.5 | small | acne on the car vs. a gap at the tyres; softness | soft filter quality: project default (Low) | constant | screenshot `--stand` under a lamp |
| Positional shadow atlas | project.godot `rendering/lights_and_shadows/positional_shadow/atlas_size`, `atlas_quadrant_3_subdiv` | 8192, quadrants 2 / 2 / 3 / 4 = 4 / 4 / 16 / 64 cells of 2048 / 2048 / 1024 / 512 px (2 / 2 / 3 / 3 until 2026-12-11) | power of 2; subdiv 1 = 1, 2 = 4, 3 = 16, 4 = 64 cells | an omni shadow takes 2 cells of one quadrant: 44 omni shadows (4 at 2048, 8 at 1024, 32 at 512 px per hemisphere); a spot 1 cell (the full field: 16, the traffic: 32; worst case 80 of 88), 1.5, 1.8 | memory 128 MB (16 bit); the mirror's SubViewport keeps its own (Godot default 2048, quadrants 2 / 2 / 3 / 4) atlas | project.godot | screenshot |
| Tunnel weighting | `track_modes.gd` `TUNNEL_SHORT_M` l.53, `TUNNEL_LONG_M` l.54 | 60 m, 150 m | - | tunnel amount 0 up to 60 m runs, full from 150 m | drives `OUTSIDE_GAIN` and the car's tunnel look | constant | `verify/tunnel_light.gd --track=TR1 --check` (run_all.sh) |

### 2.4 Car (car_mesh.gd)

| Knob | Where | Default | Range | Effect | Interactions | Change | Check |
|---|---|---|---|---|---|---|---|
| "Car materials" | `CarMesh.materials_on` | on | on / off | lit shaders (own `light()` since 2026-12-17: Lambert as before, headlights capped, 1.8); off = unlit game look (no reflections at all, no headlights on the car) | - | panel, `--nocarmat` | `verify/car_materials.gd` (run_all.sh) |
| "Reflect scenery" | `CarMesh.scenery`, probe `PROBE_SIZE` / `_HEIGHT` / `_MAX_DISTANCE` / `PROBE_HZ` l.261-264 | on; 80×40×80 m, 0.9 m, 250 m, 30 Hz | - | paint / glass / chrome mirror the track, the emissive lamps and, on the player's car, the other cars (`car_reflections.gd`; their lamps at most `LAMP_MAX` 0.8) | without it: sky cubemap only, faded in tunnels | panel, `--noscenery` | - |
| "Reflections × k" | `CarMesh.reflect_strength` | 1.0 | 0 ... 2 | specular, coat, metallic, sun glint, flakes, tunnel look (not the lamp reflections since 2026-12-16) | - | panel, `--reflect=<k>` | - |
| "Coat" | `CarMesh.coat_strength` | 1.0 | 0 ... 1 | paint clear coat | coat lobe of the lamp reflections too | panel, `--coat=<k>` | - |
| "Paint roughness" | `CarMesh.paint_roughness` | 0.03 (0 until 2026-12-27, then 0.15 for some hours: too matt) | 0 ... 1 | sharpness of the paint's base reflection | - | panel, `--roughness=<k>` | - |
| Soft sky of a rough paint | `ENV_SOFT` (`env_est_soft()`) | 1.5 | ≥ 0 | radians per roughness over which the sky picture is averaged for the "Coat limit" and the opponents' sky (`sky_swap`); 0 = the sharp picture shows in the paint | nothing at "Paint roughness" 0 | constant | ZR1 at CY1 seg 60 |
| Material classes | `MAT_PARAMS` l.178 | rough / spec / metal / coat / coat rough per class | - | per class look and Fresnel F0 (0.16 × spec², metallic: texel colour) | lamp reflections and tunnel look use these | constant | `--matview` |
| "Coat reflection" | `CarMesh.coat_sky_gain` (`COAT_SKY_GAIN`), `COAT_F0` | 3 = F0 0.12 ("probe at maximum", 2026-12-27; before 1.15, "+15 %" of d7b2906's 2; 1 = physical F0 0.04, f90 1; 34e35ca 1; before 2026-12-16 0.175 in these units) | 0 ... 3 (f90 = min(2k, 1)) | scenery / sky in the clear coat, Schlick Fresnel: 12 % head-on at 3, mirror at grazing | the same in every scene and in tunnels (until 2026-12-27 capped at 0.175 there, 1.4); × "Coat", "Reflections × k"; sharpness "Paint roughness" | panel, `--coatsky=<k>` | `vergleichB2_*.jpg` |
| Sky picture | `coat_sky_lod()` in `COAT_SKY_GLSL`, `SKY_GRADIENT` | 0.5 | > 0 | the sky the "Coat limit"'s estimate and `sky_swap()` read; the constant is the gradient's top (sine of the elevation), test ground only | colours from main.gd `_set_horizon` (`CarMesh.sky_material`, `sky_top`, `sky_horizon`; Remastered: the HDRI sky's material, `hdri_sky()`, `RemasteredMaterial.sky_zenith_color()`, `haze_auto_color`), which `metal_env()` reads too | constant | - |
| "Coat limit" | `CarMesh.coat_knee` (`COAT_KNEE`), `COAT_KNEE_HDRI`, `coat_knee_level()`, `env_est()` / `knee_scale()` in `BODY_LIT_SHADER` | 0.05 (2026-12-27; before 0.12; Remastered HDRI sky: × 2.5) | 0 ... 1 (0 = off) | soft knee on the sky / scenery the coat reflects (linear luminance, estimated from the horizon picture (Remastered: the HDRI sky; below its horizon × `SKY_GROUND_EST` 0.4) and its fog in the reflection direction): unchanged up to k, at most 2 k; × the coat's F0 on Godot's path (paint only, not glass or lenses) | in every scene; × how much sky the car still sees in a tunnel (1 − `TrackModes.tunnel_dark`: none from 75 m on); never brightens; not on the sun glint, flakes or lamp term; lower = bright skies (CY) weaker, AL / CL start to lose a little below 0.1 | panel, `--coatknee=<k>` | `knee_*.jpg` (1.4) |
| "Sun glint" | `CarMesh.sun_glint`, `COAT_SUN_RADIANCE`, `COAT_SUN_SIZE`, `COAT_SUN_HALO`, `COAT_SUN_FRESNEL_MAX`, `COAT_SUN_ENERGY_MAX`, `COAT_SUN_GLINT_KNEE`, `COAT_SUN_KNEE` | 1; 160, core 0.022 rad, halo 0.15 rad at 1.5 %, 0.25, 1.5, glint knee (11, 30), knee (1.5, 4) (part E, 2026-12-16 ... 18: 25, one lobe of 0.06 rad, knee (1.5, 4); part D: 100, no cap / knee; before: peak 3 × (1 ... 2)) | 0 ... 3 | the sun's image in the coat: 160 × min(Schlick F, 0.25) × (core + halo) × min(sun brightness, 1.5), soft knee from 11 towards 30 (part E's knee × the lobes' area ratio: the day sun's core, 5 ... 8, is below it), × the slider after the knee; also every other sun highlight on the car (glass, trim, chrome, lenses, tyres, and the paint's smooth layer once "Paint roughness" is above the floor `SUN_SPEC_MIN_ALPHA`: `SUN_SPEC_GLSL`, GGX of the class with the art-directed values of `MAT_LOOK` / the rim, the same cap, knee from 1.5 towards 4; Godot's own light specular is off on the car, `specular_disabled`) | × sun colour, "Coat", "Reflections × k"; wider / dimmer with "Paint roughness"; × the sun's shadow as drawn (GRAPHICS.md "Sun highlights in the shade"); off in tunnels | panel, `--sunglint=<k>` | `vergleichE_CL3T_Glanz.jpg`, `vergleichE_TR5_Glanz.jpg` (part E's lobe) |
| "Metallic flakes" | `CarMesh.flakes`, `FLAKES_DEFAULT`, `FLAKE_CELL` / `_PIXELS` / `_TILT` / `_LOBE` / `_SPARK`, `FLAKE_GAIN` / `_SIZE` | 0.3; glitter (rebuilt 2026-12-28): 1.1 mm (finest grid, flakes 0.5 ... 1 mm), 2.5 (least pixels per cell; lower = finer, but flickers), 0.13 rad (how far around the sun's reflection), 0.1 rad (how long one flake shines; higher = more at once, calmer), 2.5 × paint value ^ 0.35 (strength; a higher power = weaker on dark paints); sheen without the metallic base: 0.6, 0.35 rad | 0 ... 1 (0 = off, no cost; more = stronger, not coarser) | fine glitter around the sun's reflection up close, only the sheen from a distance; a material's `flake_on` 0 = none (solid paint: `"paint": "solid"` in the car's material map, a GLB's `cls_paint__<name>__solid`) | sun only (no lamps, no sky); × (1 - coat reflectance), "Coat", "Reflections × k" | panel, `--flakes=<k>` | screenshot |
| "Car fill light" | `CarMesh.car_fill`, `CAR_FILL`, `FILL_SHAPE`, `FILL_SUN`, `sunny()` | 1.5; (0.7, -0.3), 0.4 | 0 ... 2 (0 = off) | the scene's ambient once more on side / down faces turned from the sun (emission on the albedo): the textures' painted shading no longer falls to black | only in scenes with a sun (`SceneLight.sunny`: day, evening), × daylight in tunnels; not occluded (no AO); uncoloured (the ambient's colour) | panel, `--carfill=<k>` | `paintround_*` shots |
| Metallic flakes, distance | `FLAKE_FADE`, `FLAKE_FAR` | 0.7; 5 ... 12 mm per pixel | 0.5 (the statistics' value) ... 1 | the glitter's strength per doubling of the distance, and where it ends (footprint of a pixel on the paint) | higher = more glitter at 2 to 4 m, unchanged up close; `FLAKE_FAR` further out = glitter, and flicker, from the chase camera | - | screenshot at 3 m |
| "Light in the shade" | `CarMesh.car_shade` (`CAR_SHADE`), `shade_gain()`, `CarShade` | 0.55 | 0 ... 1 (1 = the same light in sun and shade) | what is left of the car fill light and of the metallic base's surroundings where no sun reaches the road around the car; lower = darker in the shade, below about 0.4 dark paints sink into black (GRAPHICS.md "Light in the shade") | by the strength of "Metallic base" (off with it); only in scenes with a sun (day, evening); not Godot's ambient or SDFGI; brings in "Mirrored ground in the shade" | panel, `--carshade=<k>` | `verify/car_shade.gd`, screenshots AL1 seg 925 / 960 |
| Mirrored ground in the shade | `CarMesh.ground_gain()`, `ground_in_shade()`, `GROUND_EDGE`, `ground_dim()` in `GROUND_GLSL` | k from the scene's light (AL1 0.22); edge 0.05 | edge > 0 | what paint, glass, lenses, trim, chrome and wheels mirror from below the horizon where no sun reaches the road around the car (the probe has no sun shadows): × ambient / (ambient + sun × sin elevation); larger edge = the change starts lower, more sunlit road left at the horizon | full at "Light in the shade" 0.55 and below, none at 1; by the strength of "Metallic base"; 1 in the sun and in scenes without a sun (night, overcast) | constant | `verify/car_shade.gd`, AL1 seg 925 / 960 |
| Shade value | `CarShade` `SPREAD`, `SPREAD_ACROSS`, `SPREAD_S`, `TAU_S` | 6 m, 4 m, 0.25 s, 0.08 s | > 0 | how wide the sun on the road around a car is averaged, along and across the road and by speed; a low-pass on top | smaller = follows single tree shadows (pulses), larger = the change at a shadow's edge gets long | constant | `verify/car_shade.gd --pass=250` |
| "Metallic base" | `CarMesh.metal_base` (`METAL_BASE_DEFAULT`), `METAL_GLSL`, `metal_env()` | 1 | 0 ... 1 (0 = off, the paint as before) | the base coat as metal flakes: less diffuse, a wide lobe in the paint's colour that reads sun, sky, horizon and ground, and a less blue sky in the reflections of paint, glass and rims (GRAPHICS.md "Car materials") | spreads the ambient and "Car fill light" by direction, replaces the "Metallic flakes" sheen (not the sparkle); the same in every scene; in tunnels it takes the ambient that is there; the lamps' reflections unchanged | panel, `--metalbase=<k>` | paint pixels below 8 / 255, screenshot |
| Metallic base lobe | `METAL_DIFFUSE`, `METAL_ROUGHNESS`, `METAL_FLOP` | 0.3; 0.6; 0.35 | 0 ... 1; 0.3 ... 1; 0 ... 1 | the diffuse share left; the lobe's width (smaller = a tighter, brighter sun sheen); darkening at steep angles | the sun's part has the sun's shadows | constant | screenshot |
| Metallic base, lamps | `METAL_LAMP` | 1.38 (= 1 / 0.72, the lobe's mean albedo at `METAL_ROUGHNESS` 0.6) | ≥ 0 | track lamps and headlights in the flakes' lobe; at 1.38 as much light as the diffuse it replaces, on average | goes with `METAL_ROUGHNESS` (compute it again) | constant | TR4 1008, CY2 636 |
| Metallic base surroundings | `METAL_ENV_CONTRAST`, `METAL_ENV_RANGE`, `METAL_ENV_SAT`, `METAL_ENV_WEIGHTS`, `METAL_GROUND_ALBEDO` | 0.6; (0.6, 2); 0 (above it a deep blue sky tints the shoulders of light cars); (0.3, 0.35, 0.35); 0.08 | - | how much sky, horizon and ground differ in the lobe (0 = the flat ambient), the limits, their colour, the weights of the mean, the road's brightness (higher = lit from below) | normalised to a mean of 1: shifts light, adds none | constant | screenshot |
| Metallic base, dark paints | `METAL_FLAKE`, `METAL_FLAKE_RANGE`, `METAL_FLAKE_WHITE` | 0.003; (0.03, 0.15); 0.6 | ≥ 0 | extra lobe reflectance of dark paints, its fade by the largest channel (linear), its neutral share | higher = blacks lighter, 0.006 a grey veil on LDIABL; lower = more pixels drown in the Modern look's contrast | constant | paint pixels below 8 / 255 |
| Metallic base, sky in the reflections | `METAL_SKY`, `METAL_SKY_GAIN`, `sky_dome`, `sky_swap()`, `sky_swap_metal()` | (0.9, 0.05, 0.4, 0.3); 0.85 | 0 ... 1 | paint, glass, lenses, chrome, rims: share of the mirrored blue sky replaced, blueness from ... to, its saturation; its brightness | the car's own probe draws it (scenery stays in front); without one the shader (rims and chrome: `sky_swap_metal()`) | constant | saturation of the glass pixels, screenshot |
| Paint value floor | `PAINT_FLOOR` | 0.01 (0.02 until the dark paint fix 2026-12-18: flattened black paints to a grey) | ≥ 0 | paint texels' largest channel m (linear) → √(m² + floor²), hue kept: dark paints keep their colour; higher = black bodies greyer and flatter | paint class only, everywhere (it is the colour, not a light) | constant | `paintround_*` shots |
| Glass / lens / chrome look | `MAT_LOOK` | glass 0.06 / 0.79 (F0 0.10; 0.6 until 2026-12-27) / 0.5, light 0.05 / 0.5 / 1, chrome 0.03 (0.3 until 2026-12-27) / 0.5 / 1 | - | roughness, specular, diffuse on Godot's path | the same everywhere; the lamp term keeps `MAT_PARAMS` | constant | `paintround_*` shots |
| Wheels | `RUBBER_ALBEDO`, `RUBBER_FILL`, `RIM_DESAT`, `RIM_ROUGHNESS`, `RIM_METALLIC`, `RUBBER_ROUGHNESS`, `RUBBER_SPECULAR` | 0.02 ... 0.035, 0.15, 1, 0.25, 0.6, 0.8, 0.2 | - | near-black neutral rubber (linear luminance range), matt with a faint grazing sheen, little car fill light; neutral rim metal with a highlight (until the tyre fix 2026-12-18: rubber floor 0.06, 0.9, 0.2, 0.4, 0.7, 0.35, the full fill) | the same everywhere; the lamp term keeps the old wheel values | constant | `paintround_*` shots |
| "Lamp reflections" | `CarMesh.lamp_reflect`, `LAMP_REFLECT`, `LIGHT_GLSL` `lr_k` | 0.8 (before 2026-12-16: 1 × "Reflections × k") | 0 ... 1 | brightness of the reflected track lamps (all classes) | on its own, not × "Reflections × k"; 0.8 so the lamps under Modern are not brighter than before / Classic (1.4) | panel, `--lampreflect=<k>` | CY2 tunnel / TR4 numbers (1.4) |
| Tail / brake / lens glow | `CarLights` (table 2.6) | - | - | `LAMP_GLSL` emission (replaces `TAIL_GLOW` 0.6, 2026-12-06) | - | - | `verify/car_lights.gd` |
| Tunnel look | `TUNNEL_LOOK` l.153 | wall (0.13, 0.125, 0.12), shade 0.3 | - | reflected tunnel walls, top-down ambient shade | weight = 1 - daylight = tunnel amount | constant | `verify/car_materials.gd` |
| Reflected lamps | `CarMesh.LIGHT_MAX` (also sizes the arrays `lr_ps` / `lr_cl` in `LIGHT_GLSL`, filled in with `%`; `TrackLights.car_lights` uses it too) | 12 | - | how many lamps the car mirrors | one constant since 2026-12-06 (was `CAR_LIGHTS`, `LIGHT_MAX` and a literal 12 in the GLSL); more costs per-pixel shader time on the car | constant | `verify/track_lights.gd` (≤ LIGHT_MAX) |
| Glare floor | `LIGHT_MIN_ALPHA` l.170 | 0.02 | > 0 | GGX alpha floor: glare around the lamp disc on smooth paint | - | constant | - |

### 2.5 Bloom and haze (scene_light.gd, `build` + `apply_post`)

| Knob | Where | Default | Range | Effect | Interactions | Change | Check |
|---|---|---|---|---|---|---|---|
| Bloom threshold | `GLOW_HDR_THRESHOLD`, `GLOW_HDR_SCALE` | 1.3, 2.0 | threshold > 1.2 keeps day scenes clean | which pixels bloom (smoothstep 1.3 ... 3.3 of max(r, g, b)) | lower: sunlit white faces start to bloom (≈ 1.2, contrast 1: 1.3) | constant | pixel difference bloom 1 vs 0 on AL1 / CL1 / TR1 (section 1.6) |
| Bloom intensity | `GLOW_INTENSITY` | 0.8 | ≥ 0 | halo brightness | × track `bloom` × "Bloom" | constant | TR4 screenshot |
| Bloom strength / levels | `GLOW_STRENGTH`, `GLOW_LEVELS` | 1.0; levels 1 ... 7 = 0, 0.3, 1, 0.8, 0.6, 0.3, 0 (until 2026-12-05: 0, 0.3, 1, 0.6, 0.4, 0, 0) | 0 ... 1 per level | halo size: low levels tight, high levels wide | additive blend (`GLOW_BLEND_MODE_ADDITIVE`), `glow_bloom` 0, not normalized | constant | screenshot |
| Track bloom | `LIGHT_SCENE.bloom`, `BLOOM_TRACK_DEFAULT` | 1.0 (no track listed) | ≥ 0 | × intensity per track | - | table | "Bloom" label |
| "Bloom" slider | `bloom_k`, `BLOOM_K_MAX`, `add_post_controls` | 1.0 | 0 ... 3 (step 0.05) | × intensity; 0 = glow off | - | panel, `--bloom=<k>` | label shows the intensity |
| Haze density | `LIGHT_SCENE.haze`, `HAZE_DEFAULT` | 0.0006 per m (test ground 0) | ≥ 0 | depth fog `1 - exp(-density × d)` | - | table | "Haze" label |
| Haze colour | `LIGHT_SCENE.haze_color`, else `horizon_haze_color` (`HAZE_SAMPLE_ABOVE` 6 / `_BELOW` 2 rows) | the horizon's skyline colour | Color (sRGB) | what the distance fades to | must match the picture at the skyline or an edge shows | table | screenshot towards the horizon |
| Haze with Remastered's distant landscape | `SceneLight.haze_far` = `RemasteredHorizon.HAZE_K` (table `data/remastered/<T>.json` "horizon": `haze`) | 0.3 (1 without the landscape) | 0 ... 1 | × the track's own density, not the fog zones' (the land is seen 15 km out; GRAPHICS.md "Remastered", distant landscape) | - | const / table | - |
| "Haze" slider | `haze_k`, `HAZE_K_MAX`, `add_post_controls` | 1.0 | 0 ... 3 (step 0.05) | × density (zone value included); 0 = fog off | - | panel, `--haze=<k>` | label shows the density |
| Sun haze | `LIGHT_SCENE.sun_haze` {`color`, `energy`, `sky`, `fall`}, `apply_sun_haze`, `haze_sun`, `SUN_HAZE_SCATTER`; main.gd `HORIZON_SHADER` and track_water.gd `sun_hazed` | off (CL3 T (1, 0.64, 0), 0.6, 0.7, 10°) | sRGB; ≥ 0; 0 ... 1; > 0° | the haze's golden glow towards the low sun; how much of it the painted sky and the far sea take at eye level, and how high it reaches (1.6) | strength near the camera = the haze density; `energy` above about 0.8: milky | table | screenshot CL3 T seg 121 and 143 |
| "Sun haze" slider | `sunhaze_k`, `SUN_HAZE_K_MAX` | 1.0 | 0 ... 3 (step 0.05) | × `energy`; 0 = the plain haze | - | panel, `--sunhaze=<k>` | label shows the energy |
| Zone sun | `fog_zones[i].sun`, `sun_haze_zone` | 1 (CL3 T's forest 0.1) | 0 ... 1 | sun haze left inside the zone (a roof of trees hides the sun) | × "Sun haze" | table | screenshot CL3 T seg 500 |
| Fog zones | `LIGHT_SCENE.fog_zones` | none (TR3 and TR3 T / R; CL3, CL3 T; AL2, AL22 (`AL2_FOG_ZONES`) and their T (`AL2_T_FOG_ZONES`); CL1 (`CL1_FOG_ZONES`, R inherits) and CL1 T (`CL1_T_FOG_ZONES`)) | list of `{from, to, haze, fade, color}` | density (colour) along the track, see 1.6 "Zone fog" | laid over `haze` / `haze_color` in list order; × "Haze" | table | `verify/fog_zones.gd`, screenshots in and between the zones |
| Zone from / to | `fog_zones[i].from`, `.to` | - | segment 0 ... count-1; from > to wraps on a closed track | full zone density from ... to (inclusive) | - | table | - |
| Zone density | `fog_zones[i].haze` | - (missing = the track's haze) | ≥ 0 per m | density inside the zone | × "Haze" | table | "Haze" label ("zone") |
| Zone fade | `fog_zones[i].fade`, `.fade_in`, `.fade_out`, `FOG_ZONE_FADE_DEFAULT` | 30 segments (in / out = fade) | ≥ 0 (0 = hard step) | smoothstep blend before `from` (in) and after `to` (out) | about 6 m per segment on TR3 | table | `verify/fog_zones.gd` (continuity) |
| Zone light | `LIGHT_SCENE.zone_light` {`from`, `to`, `fade_in`, `fade_out` (or `zone`), `light`}, `zone_light_factor`, `apply_light_energy` | none (factor 1) (TR3 860-928, fade_in 90, fade_out 22, × 0.8; TR3 T × 0.85; CL3 430-610, fade_in 40, fade_out 20, × 0.85, CL3 T × 0.92) | factor > 0 (< 1 darker) | sun + ambient energy and the haze colour × lerp(1, light, zone weight) | after Brightness / contrast (ratio kept); lamps, cars, horizon not scaled | table | `verify/fog_zones.gd` section 5, picture luma |
| Zone colour | `fog_zones[i].color` | none (keeps the track's colour) | Color (sRGB) | fog colour inside the zone, blended like the density | must suit the horizon at the skyline | table | screenshot towards the horizon |
| Fog settings | `build` | exponential, `fog_sky_affect` 0, sun scatter 0 (but Sun haze), aerial perspective 0, height density 0, light energy 1; sun `light_volumetric_fog_energy` 0 | - | Godot's fog never touches the horizon picture (see Horizon fog) | - | code | - |
| Horizon fog | `LIGHT_SCENE.horizon_fog` {`dist`, `max`, `fall`}, `horizon_fog_amount`, `apply_horizon_fog`, main.gd `HORIZON_SHADER` | off (TR3, CL3 and their variants: 350 m, 0.6, 15°; AL2, AL22 and their T: `AL2_HORIZON_FOG` 1100 m, 0.85, 25°; CL1 and its variants: `CL1_HORIZON_FOG` 1500 m, 0.85, 15°) | dist > 0 m, max 0 ... 1, fall > 0° | the horizon picture mixed towards the haze colour in the fog zones, below and just above the skyline | only the zones' extra density counts; also in coat reflections, cockpit probe, mirror | table | `verify/fog_zones.gd` section 6, screenshot towards the horizon |
| Horizon haze | `DAY_SCENE.horizon_haze` {`dist`, `row`, `fade`}, `horizon_haze_amount`, `apply_horizon_fog`, main.gd `HORIZON_SHADER` (`haze_amount`, `haze_rows`) | off (AL1 1800 m, 64, 12; AL2, AL22 1200 m, 72, 10; CY1 800 m, 60, 20) | dist > 0 m, 0 < fade < row < skyline row | the painted ground band in the track's own haze (1.6) | × "Haze"; the larger of it and the horizon fog; not in the radiance map | table | `verify/fog_zones.gd` section 7, screenshot AL1 seg 460 |
| Lighthouse beam | `LIGHT_SCENE.lighthouse` {`period`, `color`, `length`, `radius`, `energy`, `spot_energy`, `flash`, `flash_deg`, `fog_fade`, `spot_range`, `spot_angle`, `spot_tilt`, `flash_size`, `material`, `window`}, `Lighthouse.DEFAULTS`, panel "Lighthouse beam", `--nobeam`, `--beamangle=<deg>` | off (CL3 0.5 / 15 / 2, CL3 T 0.85 / 40 / 4) | energy ≥ 0, period > 0 s | two rotating beams, the lantern flash, two spots on the ground (1.10) | its own fog fade (Godot's fog off on it); a variant entry replaces the track's whole entry | table | `verify/lighthouse.gd`, screenshot `--beamangle` |
| Volumetric fog | `LIGHT_SCENE.vol_fog`, `VOL_FOG_DEFAULTS`, `vol_density`, `apply_vol_settings` | off (only TR3, TR3 T; R inherits TR3's) | fields below | froxel fog near the camera, lamps glow in it (1.6 "Volumetric fog") | on top of the haze; mirror never | table | `verify/fog_zones.gd` section 4, screenshot `--volfog=0` vs 1 |
| Vol. zone / density | `vol_fog.zone`, `.density` | -1, 0 (TR3: 1, 0.004) | zone index or -1; density ≥ 0 per m | density × that zone's weight | × "Volumetric fog" | table | label shows the density |
| Vol. look | `vol_fog.albedo`, `.emission`, `.emission_energy`, `.anisotropy`, `.length`, `.detail_spread`, `.ambient_inject`, `.temporal` | white, black, 0, 0.2, 64 m, 2, 0, 0.9 (TR3: anisotropy 0.3, length 200, ambient_inject 0.2) | Godot's ranges | colour of the mist, forward scattering, reach, froxel spread, ambient lighting of the mist, temporal smoothing | length: beyond it only the haze, bells clipped there (see the bell fade); same froxel count over a longer length: coarser far slices; temporal: smoother, can ghost | table | screenshot |
| Lamp scattering | `vol_fog.lamp_energy` (`TrackLights.vol_gain`) × class `"vol"` | 1 × 1 (TR3 2, TR3 T 0.8) | ≥ 0 | how bright the lamps' bells are | high on a dark scene: a bright wall; the zone light makes them stand out more | table | picture luma `--volfog=0` vs 1 (TR3 900: +1.3 %) |
| Bell fade | `vol_fog.lamp_near`, `.lamp_far` (`TrackLights.vol_near` / `vol_far`), `VOL_LAMP_MARGIN`, `VOL_LAMP_NEAR` | -1 = from length: far = length - 25 m, near = 0.7 × far (TR3 175 / 122.5 m) | m, near < far ≤ length - range | a lamp's bell grows from 0 at lamp_far to full at lamp_near (smoothstep of the camera distance) | × the pool's own distance fade (150 ... 250 m); far > length - 22 m: bells clipped again (pop-in) | table | single-lamp series (1.6 "Bell fade and length") |
| Car lamp scattering | `CarLights.HEAD_VOL_FOG`, `REAR_VOL_FOG` | 0.15, 0.3 | ≥ 0 | low beam / rear light cones in the mist | at 1.0 the beams drown the lamps | constant | screenshot |
| "Volumetric fog" slider | `volfog_k`, `VOL_FOG_K_MAX`, `add_post_controls` | 1.0 | 0 ... 3 (step 0.05) | × density; 0 = off | - | panel, `--volfog=<k>` | label shows the density |
| "Sun shafts" slider | `sunshaft_k`, `SUN_SHAFT_K_DEFAULT`, `vol_fog.sun_energy` | 0 (sun_energy TR3 4) | 0 ... 3 | sun light in the volumetric fog, shadowed by the forest | only with vol_fog; bright wall rather than shafts on TR3 | panel, `--sunshafts=<k>` | screenshot |

### 2.6 Car lights (car_lights.gd, main.gd)

| Knob | Where | Default | Range | Effect | Interactions | Change | Check |
|---|---|---|---|---|---|---|---|
| "Headlights" | `CarLights.mode`, `CarLights.add_controls` | Auto | Auto / On / Off | Auto: on in dark scenes, else the car's tunnel switch (1.8) | tail lights and the lens glow follow it; brake lights do not | panel, `--headlights=auto\|on\|off` | `verify/car_lights.gd` section 2, `verify/head_auto.gd` |
| "Headlights on delay" | `CarLights.head_on_delay`, default `HEAD_AUTO_ON_S` | 0.5 s (the author, 2026-12-07; was 1.0) | 0 ... 3 s (step 0.05, `HEAD_AUTO_DELAY_MAX`) | Auto only: time on tunnel nodes or CL3's forest roof (mode 8; without a break) before Auto switches on | shorter: short underpasses at speed switch too; longer: short tunnels at speed stay dark; a change mid-timer applies at once | panel, `--headlightondelay=<s>` | `verify/head_auto.gd` (defaults) |
| "Headlights off delay" | `CarLights.head_off_delay`, default `HEAD_AUTO_OFF_S` | 0.5 s (the author, 2026-12-07; was 2.0) | 0 ... 3 s (step 0.05, `HEAD_AUTO_DELAY_MAX`) | Auto only: time on open nodes before Auto switches off | longer: the lights stay on between close tunnels (CY2 tunnel 1 / 2 are 16 nodes apart: off in between at 100 km/h) | panel, `--headlightoffdelay=<s>` | `verify/head_auto.gd` (defaults) |
| Auto fade | `HEAD_AUTO_FADE_S` | 0.2 s | 0 ... 1 | Auto's switch fades over this (`FADE_TIME` 0.12 s on top) | - | constant | `verify/head_auto.gd` |
| Auto teleport jump | `HEAD_AUTO_JUMP` | 8 nodes | - | a larger jump of the car's node between two frames resets Auto (taken from the node at once) | track load, reset and `_start_at` reset it anyway | constant | `verify/head_auto.gd` (teleport) |
| Dark scene | `LIGHT_SCENE` field `"dark"` | TR3, TR4, TR7, every `"<T>/T"` | bool | Auto switches the lights on for the whole track | - | edit the table | `verify/car_lights.gd` section 2 (all tracks and variants) |
| Scene headlight factor | `LIGHT_SCENE` field `"head"` -> `CarLights.scene_head` (`SceneLight.apply`) | 1.0; 0.5 on every `"<T>/T"` | ≥ 0 | × the beams' energy, the lens glow, the glare and the fog cones in this scene; not the tail / brake glow or the red road light | stacks with "Headlight strength" | edit the table | `verify/car_lights.gd` sections 2 (T 0.5, standard 1), 3 (halves beam and lens only), 4 (live value) |
| "Headlight strength" | `CarLights.head_strength` | 0.35 (2026-12-17, with "Headlights on cars"; the owner 0.15 on 2026-12-11, 0.25 from 2026-12-09, was 1.0) | 0 ... 2 | × beam energy (the light on the road and the scenery; the lens glow until 2026-12-13) | × scene_head (T 0.5) × "Beams under a roof" under a roof; cars in the beams capped by "Headlights on cars" | panel, `--headlightstrength=<k>` | label |
| "Headlights on cars" | `CarLights.car_head`, default `HEAD_CAR`, `HEAD_CAR_MAX`; shader `car_mesh.gd` `CAR_LIGHT_GLSL` (uniform `head_car.z`) | 10 (the owner, 2026-12-17; 3 = `HEAD_CAP` at first) | 0 ... 10 (step 0.1; 10 ≈ uncapped) | car bodies and tyres facing a headlight get at most this × a level face at their place (1.8 "Headlights on cars"); the `HEAD_WHITE` knee on top | every car's beams on every other car; set on a car's materials by `CarLights.step` after a change (`CarMesh.set_head_car`); not the lamp reflections | panel, `--headlightcars=<k>` | screenshot `--oppahead=2` (TR4, white ANSX) |
| "Beams under a roof" | `CarLights.head_roof`, default `HEAD_ROOF`, `HEAD_ROOF_MAX`, fade `HEAD_ROOF_FADE_S`; `roof_factor()`, `roof_amount` | 2.5 (2026-12-17), fade 0.5 s | 1 ... 4 (step 0.05), 1 = off | × the beams' energy while the car's sensor (`auto_on`, every "Headlights" mode) says it is under a roof: tunnels and CL3's forest (1.8 "Beams under a roof") | per scene replaced by `LIGHT_SCENE` "head_roof"; stacks with "Headlight strength" and scene_head; not the glow / glare / cones | panel, `--headlightroof=<k>` | `verify/head_auto.gd` section 4 |
| Scene roof factor | `LIGHT_SCENE` field `"head_roof"` -> `CarLights.scene_roof` (`SceneLight.apply`) | none (-1: the slider's value) | ≥ 1 | replaces "Beams under a roof" in that scene | the slider has no effect there | edit the table | - |
| "Headlight glare" | `CarLights.head_glare` | 1.0 (2026-12-13) | 0 ... 2 (step 0.05) | × the glare quads (core and halo) and the lens glow (1.8 "Glare") | × scene_head × amount; not with the body hidden (views from the seat) | panel, `--headlightglare=<k>` | `verify/car_lights.gd` section 3c, screenshot (look back, TR4) |
| "Beam in fog" | `CarLights.beam_fog` | 1.0 (2026-12-13) | 0 ... 2 (step 0.05), 0 = off | × the fog cones (1.8 "Beam in fog") | × fog_sat(haze) × scene_head × amount; nothing without haze | panel, `--beamfog=<k>` | `verify/car_lights.gd` section 3c, screenshot (TR3 valley, `--cam=4 --pan=110`) |
| Haze for the cones | `CarLights.haze` (static, `main._car_lights` from `SceneLight.haze_now`) | the depth fog's density at the camera | per m | drives fog_sat (cones, halo width) and the glare's haze fade | one value for every car (fog zones: the camera's place) | - | `verify/car_lights.gd` section 3c (set directly) |
| Glare core / halo | `GLARE_CORE`, `GLARE_HALO`, `GLARE_CORE_R`, `GLARE_HALO_R`, `GLARE_AHEAD` | 6.0, 0.3, 0.07 m, 0.25 m, 0.03 m | core > 1.3 blooms | brightness and size of the hot core (gaussian) and the soft halo (exp) | the bloom spreads the core further (`GLOW_LEVELS`) | constant | screenshot |
| Glare far size | `GLARE_CORE_PX`, `GLARE_HALO_PX`, `GLARE_FAR_MIN` | 1.5 px, 2.5 px, 0.15 (until 2026-12-14: 1.5, 6, 0.45) | - | smallest drawn radii (far cars stay a clear point); energy × sqrt(true / drawn core size), at least `GLARE_FAR_MIN` | resolution dependent by design (pixels); `GLARE_FAR_MIN` also for the traffic's indicators (their own smallest sizes: `IND_PX`) | constant | screenshot with an opponent far ahead / behind |
| Glare direction | `GLARE_DEG`, `GLARE_WIDE`, `GLARE_WIDE_DEG` | 30°, 0.1, (55°, 88°) | - | gaussian lobe around the lamp's axis plus a dim wide part, faded out between the two angles (nothing from behind) | - | constant | screenshot (`--pan`) |
| Glare haze | `GLARE_HAZE`, `GLARE_HAZE_WIDE` | 1.0, 1.0 | - | × exp(-k × haze × distance); halo radius × (1 + wide × fog_sat) | - | constant | screenshot TR3 |
| Glare occlusion | `GLARE_TAP_PX`, `GLARE_OCC_TOL`, `GLARE_OCC_REL` | 2 px, 0.25 m, 0.005 | - | 5 depth taps at the lens; hidden where the scene is more than TOL + REL × depth nearer, soft over as much again | too small: the own bumper / housing hides the lamp at an angle; too large: thin posts and car edges do not hide it | constant | screenshot (car behind a wall / another car) |
| Fog cone shape | `BEAM_LEN`, `BEAM_R0`, `BEAM_R1`, `BEAM_TILT_DEG`, `BEAM_FALL`, `BEAM_SEGMENTS` | 16 m, 0.1 m, 2.6 m (was 1.3), 5° (was 2°), 8, 16 | - | the visible shaft: length, radius at the lens / end, aim down, fall along it | the road pattern (40° spread) is separate | constant | screenshot (`--cam=4 --pan=110`) |
| Fog cone energy | `BEAM_FOG`, `BEAM_FOG_REF`, `BEAM_FOG_POW` | 0.4, 0.004 /m, 1.5 | - | energy at full fog saturation; fog_sat = 1 - exp(-(haze / REF)^POW) | track haze 0.0006: 0.06, TR4 0.39, CL3 forest 0.56, TR3 valley 0.98 | constant | `verify/car_lights.gd` section 3c (grows with haze) |
| Fog cone view | `BEAM_BACK`, `BEAM_NEAR`, `BEAM_SOFT` | 0.08, (2, 8) m, 0.6 m | - | seen from behind × BACK (chase view: no wall of mist); fade near the camera; the scene cuts the lit chord softly over at least BEAM_SOFT | - | constant | screenshot (chase view TR3 valley) |
| Other cars' fog cones | `BEAM_LOD` (`CarLights.beam_fog_lod`, called by `Opponent.step_lights`) | (60, 90) m | - | an opponent's cones fade out between these camera distances | the glare has no LOD; the traffic's cones: `CarLights.LIGHT_DIST` | constant | - |
| Glare layer | `GLARE_LAYER` (1 << 15, render layer 16) | - | - | glare and cones; skipped by the cockpit light probe (`PROBE_LAYERS` \| 1) and the car's "Reflect scenery" probe | the main camera and the mirror see it | constant | - |
| "Headlight range" | `CarLights.head_range`, `HEAD_RANGE` / `_MIN` / `_MAX` | 65 m (the owner, 2026-12-11, was 60) | 30 ... 120 m (step 5) | `spot_range` (the pattern's falloff end) and the reach of the prop shadow copies | prop copies only within 20 nodes (90 ... 156 m) | panel, `--headlightrange=<m>` | label |
| "Tail light glow" | `CarLights.tail_strength` | 1.3 (the owner, 2026-12-17; 1.7 from 2026-12-11, 2.0 from 2026-12-09, was 1.0) | 0 ... 2 | × `TAIL_GLOW` and `REAR_TAIL` | only while the lights are on | panel, `--tailglow=<k>` | `verify/car_lights.gd` section 3 |
| "Brake light glow" | `CarLights.brake_strength` | 1.35 (was 1.0 until 2026-12-09) | 0 ... 2 | × `BRAKE_GLOW` and `REAR_BRAKE` | every track, day too | panel, `--brakeglow=<k>` | `verify/car_lights.gd` section 3 |
| Road irradiance | `HEAD_ROAD` | 6 per lamp (2026-12-06: 2.2 with Burley's extra and the grazing compensation, then 2.4: too weak at dusk) | ≥ 0 | road brightness of the evenly lit stretch (4 ... 40 m, then down to `FAR_K`) | track faces at most `HEAD_CAP` × brighter, cars at most "Headlights on cars" ×, props about 1 / `HEAD_K`; the knee `HEAD_WHITE` limits bright paint | constant | `verify/car_lights.gd` section 3 (road at 10, 15, 25 m), screenshot |
| Incidence floor | `HEAD_K` | 0.1 | 0.05 ... 0.2 | headlights on the track: incidence cos held at ≥ K; the pattern compensates only to K (1.8) | smaller: more even to the eye but steps return on gentle tilts; larger: props (physical) dimmer relative to the road (1 / K) | constant (pattern and shader together) | screenshot over a crest |
| Turned-away onset | `HEAD_ONSET` | (-0.035, 0.005) | cos | headlights fade out on track faces turned away from the lamps over about 2° | wider: softer edge behind crests | constant | screenshot |
| Facing cap | `HEAD_CAP` | 3 | 1 ... 10 | track faces facing the lamps (banks, barriers, walls) at most this × a level face at the spot | street lamps are not affected (Burley path) | constant | screenshot (grass bank, TR4 barriers) |
| Knee | `HEAD_WHITE` | 0.6 per lamp | 2 × it < 1.3 | at most this much added to a track or car pixel by one headlight (soft, 1 - exp): white lines and white paint stay below the bloom threshold, dark asphalt nearly linear | `verify/car_lights.gd` checks 2 × HEAD_WHITE < `GLOW_HDR_THRESHOLD` | constant | `verify/car_lights.gd` section 3, screenshot TR4 |
| Beam pattern | `CUT_DEG`, `CUT_SOFT_DEG`, `CUT_RISE_DEG`, `CUT_RISE_W_DEG`, `SPILL`, `NEAR_0`, `NEAR`, `FAR`, `FAR_K`, `SPREAD_DEG`, `SPREAD_WIDE`, `PROFILE_W` / `_H` | 0.1° (was 0.35°), 0.25°, 1°, 12°, 0.03 (was 0.006), 1 m (was 2), 4 m (was 7), 40 m, 0.35, 28°, 0.45, 128 × 512 | - | low-beam projector (1.8) | built per lamp height at `setup` | constant | screenshot |
| Spot | `HEAD_COLOR`, `HEAD_ANGLE`, `HEAD_ANGLE_ATT`, `HEAD_DECAY`, `HEAD_AHEAD`, `HEAD_SPECULAR` | (1, 0.92, 0.8), 40°, 4, 1, 0.05 m, 0.45 | - | colour, cone, falloff, position in front of the body; `HEAD_SPECULAR` is also the track shader's mark of a headlight (unique: pool lights 0.5, rear 0.2) | the pattern compensates `HEAD_DECAY` | constant | `verify/car_lights.gd` section 3 |
| Beam shadows | `HEAD_SHADOW_BIAS`, `_NORMAL_BIAS`, `_BLUR`, `HEAD_SHADOW_LAYER` (1 << 18) | 0.03, 1.0, 1.0 | - | shadows of cars and props in the beams | the sun's caster mask excludes the layer; atlas budget 1.8 | constant | `verify/car_lights.gd -- --track=TR4` (section 4) |
| Prop shadow copies | `PROP_SHADOWS`, `PROP_SHADOW_NODES` | 48, 20 | - | lamp-facing copies of one-plane bitmaps (the player's car only, `setup(..., prop_shadows)`) | cost: one more draw per copy in the two spot shadow maps | constant | `verify/car_lights.gd -- --track=<T>` |
| Other cars' beam shadows | `OTHER_SHADOW_DIST`, `OTHER_SHADOW_FADE` (`CarLights.other_shadow`: opponents and traffic) | 120 m, 30 m (60, 15 until 2026-12-15) | 0 = never | other cars' beams cast shadows only within this of the camera, faded out (`shadow_opacity`) over the last 30 m; farther an empty map | never by `shadow_enabled`: the pattern needs the map (1.8, the rule); atlas budget 1.8 | constant | screenshot (opponent behind the player, TR4) |
| Other cars' lights on the road | `CarLights.LIGHT_DIST` | (200, 300) m | - | the beams of opponents and traffic, the traffic's fog cones and red road lights fade out between these camera distances | bounds the shadow maps | constant | drive, T variant |
| Lens glow | `LENS_COLOR`, `LENS_GLOW` | (1, 0.95, 0.85), 2.0 (4.0 × "Headlight strength" until 2026-12-13) | ≈ 1.3 | lit headlight lenses (× 0.6 ... 1 by the texel) | × "Headlight glare" × scene_head | constant | `verify/car_lights.gd` sections 3, 3c |
| Tail / brake glow | `TAIL_GLOW`, `BRAKE_GLOW` | 1.8, 3.5 (was 4.5) | tail 1.3 ... brake | lamp emission (bloom threshold 1.3) | × the sliders | constant | `verify/car_lights.gd` section 3 |
| Red road light | `REAR_COLOR`, `REAR_TAIL`, `REAR_BRAKE`, `REAR_RANGE`, `REAR_ANGLE`, `REAR_PITCH_DEG` | (1, 0.06, 0.03), 0.5, 2.5, 7 m, 65°, 30° | - | red light on the road behind the car | no shadow | constant | `verify/car_lights.gd` section 3 |
| Fade | `FADE_TIME` | 0.12 s | > 0 | on / off and brake fades | - | constant | `verify/car_lights.gd` section 3 |
| Third brake lights | `data/lights/cars.json` `"brake_only"` (per car: texture, texel rect) | DVIPER, ANSX, MRX7, TSUPRA | - | 254 components inside a rect glow only when braking (1.8) | `car_mesh.gd` `brake_mask`, `LAMP_GLSL` tail_only | edit the file by hand (`--write` keeps it) | `verify/car_lights.gd` section 3b |
| Lamp positions | `data/lights/cars.json` | measured (1.8) | - | where beams, lens glow and the rear light sit | overrides with a note per car | `verify/car_lights.gd -- --write` | `verify/car_lights.gd` section 1 |
| Traffic: lights on the road | `TrafficLights.BEAM_CARS`, `REAR_CARS` | 16, 20 cars | 0 = none; `BEAM_CARS` at most 16 (atlas) | how many of the nearest traffic cars get headlight beams, the red rear light | cost: 2 spots with a shadow map each per beam car; a beam without an atlas cell loses its pattern: budget 1.8 | constant | `--fxbench`, F3 text |
| Traffic: choice and fade | `BEAM_REACH`, `BEHIND_K`, `KEEP_K`, `SLOT_FADE` | 20 m, 2, 0.8, 0.4 s | - | the place that counts for "nearest", cars behind the camera, hysteresis, fade on a change of car | too short a `SLOT_FADE`: lights pop on passing cars | constant | drive, T variant |
| Traffic: beam patterns | `PROFILE_STEP` | 0.1 m | - | lamp heights share a pattern in these steps | built at a model's first car | constant | - |
| Traffic: blink | `BLINK_HZ`, `BLINK_SPREAD`, `BLINK_DUTY`, `BLINK_FADE` | 1.5 Hz, ± 8 %, 0.5, 0.07 s | 1 ... 2 Hz (law) | indicators and hazard lights | - | constant | `verify/traffic.gd` 6c |
| Traffic: brake hold | `BRAKE_HOLD` | 0.25 s | ≥ 0 | brake lamps stay on after the brake (no flicker) | - | constant | `verify/traffic.gd` 6c |
| Traffic: indicators | `IND_COLOR`, `IND_GLOW`, `IND_GLARE`, `IND_HALO`, `IND_CORE_R`, `IND_HALO_R`, `IND_PX`, `IND_DEG` | (1, 0.55, 0), 5, 1.5, 0.15, 0.06 m, 0.16 m, (1.2, 3.5) px, 50° | glow ≥ 1.3 blooms | the lit lens and its glare quad (core, halo, radii, smallest sizes, lobe) | day and night the same, no slider | constant | screenshot `--trafficscene=lane --shotwhen=signal` |
| Traffic: headlight flash | `FLASH_GLARE`, `FLASH_BEAM` | 2.5, 2.5 | ≥ 1 | × lens and glare / × the beams while a car flashes | × "Headlight glare" | constant | drive at oncoming traffic |
| Traffic: lamp places | `data/lights/cars.json` `"traffic"` | 12 models | texel rects | which texels glow, where glare and beams sit | `l` / `r` are measured from the rects | edit the rects, then `verify/car_lights.gd -- --write` | `verify/car_lights.gd` 1b |
| Traffic: own models' lamps | `TrafficGlb.LAMP_PX`, `LAMP_END` | 1.2 px, 0.6 m | ≥ 1; > 0 | the smallest size a lit lens is drawn at; how far from the car's ends an amber lens still counts as an indicator | 0.6 m keeps mirror and fender lamps dark | constant | `verify/traffic.gd` 6d, screenshot |
| Traffic lights off | `--notrafficlights` | - | - | no traffic lamps at all (comparisons) | - | command line | - |

### 2.7 Cockpit light (cockpit.gd, scene_light.gd)

| Knob | Where | Default | Range | Effect | Interactions | Change | Check |
|---|---|---|---|---|---|---|---|
| "Cockpit light" | `Cockpit.light_strength`, `Cockpit.add_controls` | 1.0 | 0 ... 1 (step 0.05) | × how far the dashboard follows the (range-compressed) light (1.9); 0 = the unlit art exactly, probe off | the label shows the measured light ("light") and what the dashboard gets ("dash"; ", no probe" on the fallback) | panel, `--cockpitlight=<k>` | screenshot `--cam=0` |
| "Cockpit light range" | `Cockpit.range_k`, `COCKPIT_RANGE` | 0.45 | 0 ... 1 (step 0.05) | share of the measured swing (brightness and tint) the dashboard follows: dash = 1 - range × (1 - light); 0 = always the original art, 1 = the full measured light (before 2026-12-10). At 0.45: shadow 0.49 -> 0.77, CY2 tunnel 0.45 -> 0.75, TR4 night 0.30 -> 0.69, never below 0.55 | sun 1 stays 1; multiplies with "Cockpit light"; scales the tint left by `COCKPIT_TINT` | panel, `--cockpitrange=<k>` | `verify/cockpit_light.gd`, column "dash" |
| "Cockpit lamp light" | `Cockpit.lamp_k` | 1.0 | 0 ... 2 (step 0.05) | × the measured lamp part ("all" - "sun" quad: pool and car lights); 1 = as measured | "Track lights" off or "Light strength" 0: no lamp part | panel, `--cockpitlamps=<k>` | drive past lamps (TR4, CY2 tunnel), column "lamps" |
| Probe rate | `Cockpit.probe_every` | 1 | 0, 1, 2, ... | the probe renders every n-th frame; 0 = no probe (fallback: the unshadowed scene light) | n > 1: the light updates less often | `--cockpitprobe=<n>` | `verify/cockpit_light.gd --perf` |
| Dark scene factor | `COCKPIT_DARK` | 0.75 | 0 ... 1 | × the sun / ambient part in a `"dark"` scene without its own `"cockpit"` (every T variant) | not the lamps | constant | screenshot of a T variant |
| Scene factor per track | `LIGHT_SCENE` / `DAY_SCENE` field `"cockpit"` (scene_light.gd) | TR3 0.6, TR4 0.6 (`DAY_SCENE`), TR7 0.65 (variants inherit) | 0 ... 1 | replaces `COCKPIT_DARK` / 1 for that scene | TR4's night is measured against its brighter `LIGHT_SCENE` light (1.1.3) | edit the table | screenshot |
| Tint | `COCKPIT_TINT` | 0.6 | 0 ... 1 | share of the light's hue (evening sun, sodium lamps) | 0 = grey dimming only; "Cockpit light range" scales what is left (0.6 × 0.45 at the defaults) | constant | screenshot T variant |
| Probe place | `PROBE_POS`, `PROBE_TILT_DEG` | (0, -0.25, 0.45) m, 20° | - | where the probe sits in the camera's frame (x right, y up, z forward) and how far its normal leans back from the camera's up towards the driver; more tilt: the sun from behind counts more, from ahead less (normalised away in daylight) | the reference uses the same normal | constant | `verify/cockpit_light.gd --check-sun` on AL1 |
| Probe size | `PROBE_QUAD`, `PROBE_PX`, `PROBE_SAMPLES` | 0.1 m, 32 x 16, 4 | PROBE_PX not below 32 x 16 | quad edge, viewport size (one quad per half), sample grid per quad | smaller viewports lose pool lights (1.9 limits) | constant | column "lamps" against "pool" |
| Low-pass | `PROBE_TAU` | 0 (off) | 0 ... 0.03 s | time constant on the final light; only against frame-to-frame flicker | adds lag on top of the 2-frame read | constant | drive log |
| Instruments | `COCKPIT_INSTR_DIM` | 0.15 | 0 ... 1 | backlit needles dim this part of the dashboard's dimming, untinted | the steering wheel parts over the gauges dim like the dashboard | constant | screenshot at night |

Check (needs a renderer, so through the workspace's bg_godot.sh, not `--headless`; not in `verify/run_all.sh`):
`Godot --path <abs> -s res://verify/cockpit_light.gd -- --track=AL1 --cam=0 --check-sun` (PASS: the probe measures
and its sun part equals the unshadowed formula); `--seg=<n> --v=<m/s> --time=<s>` logs a drive per frame (sun part,
lamp part, light, "dash" = lum(dash_mod), the unshadowed "open" value and the omni formula's "pool"); `--stop-below=<f>` stops in the first
shadow; `--perf` prints the probe's render time; `--png=<file>` a screenshot.

### 2.8 Anti-aliasing, ambient occlusion, eye adaptation, colour grade, look, road gloss, sun glare, SDFGI (post_fx.gd, vignette.gd, road_reflections.gd, sun_glare.gd, sdfgi.gd, track_material.gd `ROAD_*`)

| Knob | Where | Default | Range | Effect | Interactions | Change | Check |
|---|---|---|---|---|---|---|---|
| "FSR 2 sharpening" | `FSR_SHARPNESS`, `fsr_sharpness` | 1.5 (panel shows 2 - x; 1 until the flicker round, GRAPHICS.md "Flicker: what was done about it") | 0 (sharpest) ... 2 (none), Godot's scale | sharpening after FSR 2's resolve | rings on leaves and lines when strong; FSR 2 only | panel, `--fsrsharp=<x>` | screenshot pair |
| "Anti-aliasing" | `AA_MODES`, `AA_DEFAULT`, `aa_index`, `add_aa_controls` | MSAA 4x | Off, MSAA 2x, 4x, 8x, TAA, FSR 2 (`--aa=off\|msaa2\|msaa4\|msaa8\|taa\|fsr2`) | MSAA of the main view and the mirror | alpha to coverage needs MSAA; cost about +0.3 ms GPU together with SSAO (1.11) | panel (Graphics → "Quality & performance"), `--msaa=0\|2\|4\|8`, `--nomsaa` | screenshot pair |
| "SMAA" | `smaa`, `apply_aa` | off | on / off | screen-space edge filter on top | softens the textures (1.11.1) | panel checkbox, `--smaa` | screenshot pair |
| Alpha edge | `ALPHA_EDGE`, `A2C_RENDER_MODE`, `a2c_fragment`, track_material.gd `TRACK_SHADER` placeholder 1 / 3 | 0.0 | 0 ... 0.5 (added to the scissor 0.5; > 0 cuts near tree walls away) | alpha to coverage on the track shader's cut surfaces | lower: dots in the sky; props not included (1.11.1) | constant | `verify/variants.gd`, screenshot |
| SSAO shape | `AO_RADIUS`, `AO_POWER`, `AO_DETAIL`, `AO_HORIZON`, `AO_SHARPNESS`, `AO_LIGHT_AFFECT` | 1.2 m, 1.6, 0.3, 0.08, 0.98, 0.2 | Godot's ranges | reach, falloff, small-scale pass, flat-occluder cut, blur, share of direct light | larger radius rings the low-poly hills | constant | screenshot pair `--nossao` |
| "Ambient occlusion" | `ao_k`, `AO_INTENSITY`, `AO_K_MAX`, `apply_ao` | 1.0 (intensity 1.6) | 0 ... 2 (0 = off) | SSAO intensity × k | mirror environments synced (`sync_mirror`) | panel (Graphics → "Quality & performance"), `--ssao=<k>`, `--nossao` | label |
| "SDFGI" | sdfgi.gd `Sdfgi.on`, `_tag`; `CELL`, `CASCADES`, `BOUNCE`, `OCCLUSION`, `PROP_MIN` | on; 0.4 m, 5, 0.5, off, 6 m | on / off | Godot's dynamic GI instead of the flat ambient (1.11.10) | replaces the ambient and the tunnel darkness within 280 ... 410 m; not in the mirror and the probes; the constants need a restart | panel checkbox (Graphics → "Quality & performance"), `--sdfgi`, `--nosdfgi`; constants | screenshot pair, `--perf=sdfgi` |
| "SDFGI energy" | `Sdfgi.energy_k`, `K_MAX`, `_apply_energy` | 1.0 | 0 ... 3 | × SDFGI's light; 1 = open ground at the flat ambient's level | follows "Ambient" and "Brightness"; sun `light_indirect_energy` | panel, `--sdfgienergy=<x>` | label (the value in brackets = `sdfgi_energy`) |
| "SDFGI sky tint" | `Sdfgi.tint_k`, `TINT_DEFAULT`, `COOL_FULL`, `_apply_tint`; `gi_tint` in main.gd `HORIZON_SHADER` and RemasteredMaterial `SKY_SHADER` | 0.8; 0.5 stops | 0 ... 1 | colour of SDFGI's sky light: 0 = as painted, 1 = the track's ambient colour | only where the sky is bluer than the ambient; follows `ambient_color`; not the visible sky | panel, `--sdfgitint=<x>` | label (in brackets the tint in use), AL1 200, CY1 60, CL3 T 143 (no change) |
| "SDFGI tunnel light" | `Sdfgi.tunnel_k`, `TUNNEL_DEFAULT`, `WALL_ALBEDO`, `VOXEL_CODE`, `_tunnel_copy` | 0.5; 0.3 | 0 ... 1 | light left in tunnels as a share of the flat ambient, the lamps' bounce on top | × `tunnel_ambient`; SDFGI is rebuilt after a change | panel, `--sdfgitunnel=<x>` | AL1 1602, CY1 1120 |
| "SDFGI shade light" | `Sdfgi.shade_k`, `SHADE_DEFAULT`, `LOW_MAX`, `_apply_rest`; `gi_rest` in TRACK_SHADER and RemasteredMaterial `SHADER`, `gi_low` in the two sky shaders | 0.75; 1.0 | 0 ... 1.5 | light the terrain gives back where it hides the sky (canyons, cuttings, streets), as a share of the flat ambient | not in the tunnels; from 1 on the shade is about as flat as without SDFGI; SDFGI is rebuilt after a change | panel, `--sdfgishade=<x>` | AL3 584 and 612, AL3 T 584, AL2 1600; hardly any change: AL1 200, AL3 1335, CL3 T 143, TR1 T 79 |
| Tunnel luminance | `EXP_TUNNEL_LUM`, `EXP_DEPTH_RAMP_M`, `EXP_RUN_MIN_M`, `EXP_RUN_FULL_M`, `scene_luminance` | 0.35, 15 m, 50 m, 70 m | lum 0 ... 1 | what the eye sees deep in a long tunnel, how fast it gets there, which runs count | `TrackModes.tunnel_runs` / `tunnel_depth` of the camera (main.gd `_tunnel_light`) | constant | exposure series (1.11.3) |
| Adaptation speed | `EXP_TAU_BRIGHT`, `EXP_TAU_DARK` | 0.7 s, 1.0 s | > 0 | how fast the eye follows (to brighter / to darker) | longer: the glare lasts longer | constant | as above |
| Adaptation strength / range | `EXP_STRENGTH`, `EXP_MIN`, `EXP_MAX` | 0.5, 0.85, 1.35 | strength 0 ... 1 | exposure = (lum / adapted)^strength, clamped | settled always exactly 1; mirror the same | constant | as above |
| "Eye adaptation" | `exp_k`, `EXP_K_MAX`, `add_exposure_control` | 1.0 | 0 ... 2 (0 = exposure 1 always) | × strength | - | panel (Post FX → "Look & exposure"), `--exposure=<k>`, `--noexposure` | screenshot pair at a tunnel exit |
| Track grade | `LIGHT_SCENE.grade` {`brightness`, `contrast`, `saturation`, `gain`, `lift`}, `GRADE_NEUTRAL`, `grade_values`, `apply_grade` | neutral (CL1, AL3; AL3 T `{}`: 1.11.4) | adjustments around 1; gain / lift colours (HDR texture, > 1 allowed) | colour grade of the whole frame | after the tonemapper; the sky too; a variant's entry replaces the track's whole grade | table | screenshot pair `--nograde`, label "(track's)" |
| "Colour grade" | `grade_k`, `GRADE_K_MAX` | 1.0 | 0 ... 2 (0 = neutral) | every grade value moved k of the way from neutral | - | panel (Post FX → "Look & exposure"), `--grade=<k>`, `--nograde` | label |
| Motion blur | - | - | - | - | removed 2026-12-17 (owner), history in git (1.11.5) | - | - |
| Speed blur | - | - | - | - | removed 2026-12-21 (owner), history in git (1.11.6) | - | - |
| Cuts | `CUT_FRAMES`, `CUT_JUMP_M`, `camera_cut`, main.gd `cam_view_key` | 2 frames, 10 m | - | on view changes, resets and camera jumps the sun glare's visibility snaps instead of easing | - | constant | C through the views |
| "Look" | `LOOK_NAMES`, `LOOK_DEFAULT`, `look`, `apply_look`, `add_look_controls` | Modern | Classic / Modern | Classic = linear, exposure 1, the track grade alone, no vignette (the look before 2026-12-16); Modern = AgX, base exposure and grade, vignette (1.11.7) | bloom threshold × look exposure; the eye adaptation's upper clamp; mirror synced | panel (Post FX → "Look & exposure"), `--look=classic\|modern` | `lookA_*_pair.png` |
| "Film curve white" | `LOOK_AGX_WHITE`, `_MIN`, `_MAX`, `agx_white` | 3.0 | 2 ... 16 (Godot's default 16.3) | scene value shown as white; lower = brighter highlights, harder roll-off | with "Look exposure" sets how bright L 1 and the sky show | panel, `--agxwhite=<x>` | grey ramp 1.11.7 |
| "Film curve contrast" | `LOOK_AGX_CONTRAST`, `_MIN`, `_MAX`, `agx_contrast` | 1.25 | 1 ... 2 | slope of the AgX toe / mid-tones | above 1.25 crushes the night tracks' darks | panel, `--agxcontrast=<x>` | TR4 screenshot |
| "Look exposure" | `LOOK_EXPOSURE`, `_MIN`, `_MAX`, `look_exposure`, `look_base_exposure` | 1.25 | 0.5 ... 2 | exposure under the eye adaptation (Modern) | bloom threshold follows (`GLOW_HDR_THRESHOLD` × it) | panel, `--lookexposure=<x>` | level sunlit road vs Classic |
| "Base contrast" | `LOOK_CONTRAST`, `_MIN`, `_MAX`, `look_contrast` | 1.08 | 0.8 ... 1.3 | Godot adjustment contrast (sRGB, pivot 0.5) under the track grade | × the track grade's contrast | panel, `--basecontrast=<x>` | screenshot pair |
| "Base saturation" | `LOOK_SATURATION`, `LOOK_SATURATION_MAX`, `look_saturation` | 1.2 | 0 ... 1.6 | Godot adjustment saturation under the track grade | × the track grade's saturation; not on the 2D dashboard | panel, `--basesat=<x>` | screenshot pair |
| "Vignette" | `LOOK_VIGNETTE`, `LOOK_VIGNETTE_MAX`, `vignette_k`, vignette.gd `strength`, `INNER` | 0.3 (inner 0.3) | 0 ... 1 (0 = off) | corners × (1 - k), none inside 0.3 of the half diagonal | main camera only (not the mirror, dashboard, HUD) | panel, `--vignette=<k>` | screenshot |
| Glare clamp (Modern) | `LOOK_EXP_MAX`, `exp_max` | 1.5 | > 1 | upper clamp of the eye adaptation in Modern (Classic `EXP_MAX` 1.35) | the curve rolls the glare off | constant | tunnel exit |
| "Road gloss" | track_material.gd `road_gloss`, `ROAD_GLOSS_DEFAULT`, `ROAD_GLOSS_MAX`, `ROAD_GLOSS_BASE`, `road_base`, `set_road_gloss`, `add_road_controls`; `LIGHT_SCENE` "road_gloss" | 1.0; the base of the road without sheen 0.125 (TR4 0.0625) | 0 ... 2 (0 = matte, dry, reflections off) | × the road's sheen (`ROAD_SPEC` × base) and its reflections | road strips only (`TrackSurfaces.road_strips`); not in the mirror's reflections (1.11.8) | panel (Lighting → "Road surface"), `--roadgloss=<k>` | `*_before_after.png` |
| "Road sky reflection" | `road_sky`, `ROAD_SKY_MAX`, RoadReflections `sky` | 1.0 × the track's "road_sheen" | 0 ... 2 (0 = none) | the sky, what hides it and a low sun's path, where a ray hits nothing | × the reflections' strength | panel, `--roadsky=<k>` | AL3 seg 612 (canyon: none) |
| "Road grain" | `road_grain`, `ROAD_GRAIN`, `ROAD_GRAIN_GLOSS`, `ROAD_STONE_M`, `ROAD_STONE_MEAN`, `road_grain_at` | 1.0; 0.27 on the texture's brightness, × 0.75 ... 1.25 on the gloss; stones 2.2 cm (texel 9.4 × 2.0 cm); mean 0.341 | 0 ... 1 (0 = none, both parts) | stony structure of the road near the camera, in every light | other stone shapes need a new mean (the road's brightness); a wide gloss range = pimples in the red light behind the car; coarser = cobbles | panel, `--roadgrain=<k>`; strength, size: constants | `CY1_T_brake_close_before_after.png` |
| "Road dampness" | `wetness`, `ROAD_WET_ROUGHNESS`, `ROAD_WET_DARK`, `ROAD_WET_WHITE`; RoadReflections `WHITE`.y, `LAMP_GAIN` | 0; 0.12, 0.3, 0.6; 12, 4 | 0 ... 1 | a film of water on every road, for the rain TODO | grip unchanged (looks only); the owner wants no track wet by default | panel, `--roadwet=<k>` | - |
| Road sheen | `ROAD_ROUGHNESS`.y, `ROAD_LAMP_ROUGHNESS`, `ROAD_SHEEN_SPEC`, `ROAD_SHEEN_CAP`; `LIGHT_SCENE` "road_sheen" | 0.58, 0.40, sun 0.4 / lamps 6, 0.75; 1 (TR3 0.2, TR4 0) | roughness 0.45 ... 0.65; "road_sheen" 0 ... 1 | the broad glow of lamps and sun on the road | rougher lamps = even grey; a higher cap greys dark roads under lamps (TR3) | constants, table | CY1 seg 1120, TR3 seg 90 |
| Low sun's path | road_reflections.gd `SUN_GAIN`, `SUN_WHITE`, `SUN_GRAZE`, `SUN_LOW` | 3, 3.5, 0.05, sine 0.14 ... 0.34 | - | its strength, knee, the least cosine on the road, the elevation where `light()` takes over | - | constants | CL3 T seg 121 |
| Road without sheen (TR4, probe) | `ROAD_ROUGHNESS`.x, `ROAD_F0`, `ROAD_SPEC`, `ROAD_LAMP`, `ROAD_SPEC_WHITE`, `ROAD_SPEC_REL`, `ROAD_SPECULAR` | 0.55, 0.04, 0.3, 0.15, 0.05, 0.5 | `ROAD_SPEC_REL` > 0 keeps the darks dark | GGX highlight of sun / pool lights / rear light, soft knee per light | headlights none (1.8); larger knee greys the night road (TR4) | constant | TR4 seg 1008 dark asphalt (3 -> 7 / 255) |
| Road reflections | `ROAD_REFL` (track_material.gd; `LIGHT_SCENE` "road_refl"), road_reflections.gd `DIV`, `BLUR`, `THICK_M`, `THICK_K`, `EDGE_FADE`, `MIN_TRAVEL_M`, `WHITE`.x, `SKY_CALM` | 1.0 (TR4 0.1875), 1 / 4, (0.004, 0.42, 0.35), 0.25 m, 0.02, 8 %, 0.3 m, 1, 0.85 | `ROAD_REFL` 1 = physical | strength (× Karis BRDF), resolution, blur along / across, hit tolerance, edge fade, self-hit guard, lamp knee, the day sky's desaturation | a narrower blur shows outlines (looks wet) | constant, table | `--ssrview` screenshot |
| "Road reflection steps" | `ssr_steps`, `SSR_STEPS_DEFAULT`, `SSR_STEPS_MAX`, RoadReflections `steps` | 24 | 0 ... 64 (0 = off) | march steps per ray | 64: same GPU time within noise | panel, `--ssrsteps=<n>`, `--nossr` | thin reflections |
| "Road reflection reach" | `ssr_reach`, `SSR_REACH_DEFAULT`, `_MIN`, `_MAX`, RoadReflections `reach` | 100 m | 10 ... 150 m | longest reflection ray | 60 m missed CY2's tunnel lamps | panel, `--ssrreach=<m>` | CY2 seg 636 |
| Road detection | track_surfaces.gd `road_strips`, `ROAD_MARGIN`, `ROAD_HEIGHT_TOL`, `ROAD_MIN_NY`; RoadReflections `ROAD_TAG_8`, `TAG_STEPS`, `LEVEL_MIN` | 0.5 m, 1 m, 0.9; 126 ... 122 / 255 = gloss 0 ... 1, 0.7 | - | which strips are road; their tag in the normal-roughness buffer | no other material may write a roughness of 0.96 ... 0.99 (hold it at 0.95) | constant | `--ssrview=gloss` (only the road grey) |
| "Sun glare" | `gl_k`, `GL_K`, `GL_K_MAX`, sun_glare.gd `strength`; scene_light.gd `LIGHT_SCENE` "glare" | 1.0 × the scene's (0 in dark scenes; evening preset 1, overcast 0, TR1 / TR2 T 0.6) | 0 ... 2 (0 = off, no cost) | × core, halo, veil and ghosts | × edge fade, tunnel darkness, visibility (1.11.9); main camera only | panel (Post FX → "Sun glare"), `--sunglare=<k>`, `--nosunglare` | `vergleichD_*.jpg` |
| "Sun glare size" | `gl_size`, `GL_SIZE`, `_MIN`, `_MAX`, sun_glare.gd `size` | 1.0 | 0.5 ... 2 | × every radius (core, halo, veil, ghosts, occlusion disc) | larger: the occlusion disc grows too (a twig hides less) | panel, `--glaresize=<k>` | screenshot |
| "Lens ghosts" | `gl_ghosts`, `GL_GHOSTS`, `GL_GHOSTS_MAX`, sun_glare.gd `ghosts`, `GHOSTS` | 1.0 | 0 ... 2 (0 = none) | × the four ghost discs | axis through the projection centre (`speed.centre`) | panel, `--glareghosts=<k>` | screenshot |
| Glare shape | sun_glare.gd `CORE`, `CORE_R`, `HALO`, `HALO_R`, `VEIL`, `VEIL_R`, `GHOSTS`, `OCC_TAPS` | 3.0 / 0.008, 0.45 / 0.045, 0.06 / 0.35; ghosts 1.11.9; 64 taps | HDR peaks, radii in picture heights | core (sky only), halo, veil | the core blooms through the glow (threshold 1.3 × look exposure) | constant | screenshot |
| Glare fades | post_fx.gd `GL_EDGE_IN`, `GL_EDGE_OUT`, `GL_TAU`, sun_glare.gd `occ_radius` | 6 %, 4 %, 0.08 s, 0.012 | - | edge fade inside / beyond the picture's edge, easing of the occlusion, its disc | rate 1 on cuts (`camera_cut`) | constant | a tree passing the sun |
| Glare in the view | post_fx.gd `sun_view_dir`; main.gd `_set_horizon` meta `rows_per_tan_ref` | the chase view's rows per tan | - | the glare's elevation as the picture maps it in the current view (cockpit × 0.825 in tan) | the scene suns stand on the painted sun in the chase view (1.1.2) | code | CL3 T seg 100, TR5 seg 0, `--cam=0` |

### 2.9 Sea (track_water.gd, 2026-12-16)

The painted sea of CL1 / CL3 and the mountain lake of AL2 / AL22 as water to the horizon; what and why: GRAPHICS.md
"Sea".

| Knob | Where | Default | Range | Effect | Interactions | Change | Check |
|---|---|---|---|---|---|---|---|
| "Sea" | `TrackWater.enabled`, main.gd panel Graphics → "Scenery & effects" | on | on / off | the sea strip as water and the plane to the horizon; off = the game's painted strip | reloads the track | panel, `--nosea` / `--sea` | headless start, screenshot pair |
| Sea table | `SEA` {"<T>": `kind` ("lake": own mask and far colour, see below), `material` [glb names], `shore` [v0, v1], `deep`, `shallow`, `reflect`, `wave`, `foam`, `glitter`; "<T>/<V>" laid over it} | CL1 8/C000 0.47 ... 0.6; CL3 8/C000 + 7/C000 0.40 ... 0.52, bluer colours, reflect 0.35; CL1 T / CL3 T own colours (CL3 T reflect 1); AL2 / AL22 lake (`LAKE_AL2`, `LAKE_AL2_T`): 7/C000 + 8/C000, shore 0.51 ... 0.55, deep (0.03, 0.11, 0.13), shallow (0.06, 0.18, 0.17), wave 0.22, foam 0, reflect 0.65, far_mirror 0.75, haze_d 1500 m; T deep (0.03, 0.05, 0.06), shallow (0.07, 0.10, 0.09) | v 0 ... 1 | which strip becomes water, where its painted rocks begin; `wave` / `foam` / `glitter` override `WAVE` / `FOAM` / `GLITTER`; `far_mirror` (lake) = share of the mirrored horizon picture in the far colour over `deep`; `haze_d` (lake) = m the reflected far shore is hazed beyond the water point (the lake's own Fresnel reflection, no Godot sky reflection) | a track without an entry keeps its painted sea; a lake's faces that are not level stay land | table | `verify/variants.gd -- --track=CL1` / CL3 / AL2, screenshot |
| Water colours | `DEEP`, `SHALLOW` (sRGB) | (0.03, 0.15, 0.24), (0.10, 0.40, 0.42) | colour | looking down; the shallows towards the shore | the Fresnel reflection of the sky dominates at flat angles | constant / table | screenshot |
| Waves | `WAVE`, `ROUGH` | 0.5, 0.07 | ≥ 0; 0 ... 1 | wave steepness near the camera (flatter with distance); surface roughness (×3 from 200 to 1500 m) | roughness also widens the glitter; at most 0.95 (the road reflections' tag 0.96 ... 0.99) | constant | screenshot |
| Foam | `FOAM` | 0.7 | 0 ... 1 | the fringe along the rocks | - | constant | screenshot |
| Sun glitter | `GLITTER`; `CarMesh.COAT_SUN_ENERGY_MAX`, `COAT_SUN_KNEE`, `SUN_SPEC_MIN_ALPHA` | 0.5; 1.5, (1.5, 4.0), 0.0036 | ≥ 0 | the sun's path on the water: GGX (F0 0.02) as emission, sun brightness capped, peak knee'd, × `GLITTER` | Godot's light specular off on the water; follows the sun sliders (`coat_sun_changed`); not shadowed | constant | `--sunelev=8 --sunheading=115`, CL1 node 180 `--pan=-45` |
| Far fade | `FADE` | 1100 ... 2700 m | m | water -> the horizon picture's colour in that direction (`sky_col`, HORIZON_SHADER's mapping and horizon fog) | `set_sky` after `_set_horizon`, on `coat_sun_changed` and in `_set_horizon_scale` (cockpit fov) | constant | screenshot to the horizon |
| Plane and mask | `REACH`, `MASK_TEXEL`, `END_DIR` | 3200 m, 20 m, 40 m | - | how far the plane reaches; mask resolution; direction of the coast's straight continuation | plane at the strip's outer edge height; one per side | constant | mask dump (GRAPHICS.md "Sea") |
| Lake plane | `LAKE_DROP`, `_build_lake_mask` | 0.3 m | > 0, small | the lake's one plane lies this far under its strips (they hide it, no fighting); its mask = the ground nearer to the lake strips (outer half) and the bridge chunks than to the section's other outermost strips and the rest of the track | too large: a visible step at the strips' outer edge; the plane must stay under all terrain of the lake's section (lowest -30.04) | constant | screenshots from the lake section (690, bridge, 860 back) and from elsewhere (400, 520, 600, 900 north, 1150, 1300) |
| Lake mask | `LAKE_SEE`, `LAKE_DIP`, `LAKE_NEAR`, `LAKE_SHARE`, `LAKE_RANGE`, `LAKE_EDGE` | 3 m, 2 m, 60 chunks, 1.6, 2600 m, 500 m | m; m; chunks; > 1; m; m | outer edges more than `LAKE_DIP` under the water within `LAKE_NEAR` chunks of the lake seed a second lake (AL2's valley at 428-560) at their 5th-percentile height + `LAKE_VALLEY_UP` 0.5 m (own plane and mask); each lake fades out between `LAKE_SPLIT` 0.6 ... 0.95 of its distance ratio to the other's water (no step where they meet); land seeds only where an outermost strip's outer edge lies no higher than its road + `LAKE_SEE` (else the void beyond is hidden); the water fades out between the halfway line and `LAKE_SHARE` × nearer land, and beyond `LAKE_RANGE` over `LAKE_EDGE`; the plane blends into the horizon picture by the mask value | `LAKE_SEE` larger / `LAKE_SHARE` smaller: water stops sooner (cut-off risk, AL2 859); the other way: leak risk from other parts of the track | constant | the same screenshots (859 right, 844, leak spots) |
| Haze on the water | `set_fog` (main.gd every frame), shader `FOG` | the environment's fog density | - | Godot's exponential fog density, towards the horizon picture's colour in that direction (not the haze colour) | fog zones (through the picture's horizon fog), "Haze" slider | - | screenshot in CL1 / CL3 sea mist |

## 3. Per-track values

### 3.1 Scene light and data files

Effective defaults (sliders at 1 / 1 / 0): ambient = 0.4 × factor, sun 0.8, L at 50°. On the day tracks and TR4
the day light lies over these values (table in 1.1.3); there they are the base of the T variants.

| Track | `LIGHT_SCENE` | Ambient / sun / L | tunnels_ | street_ (gain) | fire_ | edge_ | signs_ | towers_ | foundry_ | emissive_ | props_ (research only) |
|---|---|---|---|---|---|---|---|---|---|---|---|
| AL1 | haze 0 | 0.40 / 0.80 / 1.01 | - | - | - | - | - | - | - | - | yes |
| AL2, AL3 (AL22) | haze 0 (AL2 / AL22: lake fog zone, 3.5) | 0.40 / 0.80 / 1.01 | - | - | - | - | - | - | - | - | - |
| CL1 | - | 0.40 / 0.80 / 1.01 | - | yes (0.5) | - | - | - | - | - | - | yes |
| CL2 | - | 0.40 / 0.80 / 1.01 | - | - | - | - | - | - | - | - | - |
| CL3 | - | 0.40 / 0.80 / 1.01 | - | - | - | - | - | - | - | yes (sprites only) | - |
| CY1 | haze 0 | 0.40 / 0.80 / 1.01 | yes | yes (0.5) | - | - | yes (1.0) | - | - | yes | yes |
| CY2 | tunnel_ambient 0.5 (first guess) | 0.40 / 0.80 / 1.01 | yes (2.5) | yes (0.5) | - | - | - | - | - | yes | yes |
| CY3 | - | 0.40 / 0.80 / 1.01 | yes | yes (0.5) | - | - | - | - | - | yes | yes |
| TR1 | - | 0.40 / 0.80 / 1.01 | - | - | - | - | - | - | - | yes (sprites only) | - |
| TR2 | haze 0 | 0.40 / 0.80 / 1.01 | - | yes (0.5) | - | - | - | - | - | - | yes |
| TR3 | ambient 0.75, sun 3.684 at 12° (= 1.0 at 50°; untuned guess), haze 0.004 | 0.30 / 2.95 / 0.91 | yes | yes (1.0) | - | - | - | - | - | yes | yes |
| TR4 | ambient 0.6, sun 1.0 (untuned guess), haze 0.0025 + colour | 0.24 / 0.80 / 0.85 | yes | yes (1.0) | yes (1.0) | yes (1.0) | yes (1.0) | yes (1.0) | - | yes | yes |
| TR5 | sun 1.531 at 22° (= 1.0 at 35°) | 0.40 / 1.22 / 0.86 | - | - | - | - | - | - | - | - | - |
| TR6 | - | 0.40 / 0.80 / 1.01 | yes | - | - | - | - | - | - | yes | - |
| TR7 | - | 0.40 / 0.80 / 1.01 | yes (hall trusses) | yes (1.0) | - | - | yes (1.0) | - | yes (1.0) | yes | yes |

Headlight factor `"head"` (1.8): 1 on every standard track (the night tracks TR3, TR4, TR7 included); 0.5 on every
T variant (3.6). `"head_roof"` (1.8 "Beams under a roof", optional): the beams' factor under a roof in that scene,
replacing the slider's; no scene sets it yet. `tunnels_<T>.json` has no `gain` field (1.0), except CY2 (2.5, section 3.3). A group may carry `variant_rgb` {"<V>": [r, g, b]}: its colour in
that texture variant (TR6 T: 200, 245, 255, the white the T01 texture paints, texel mean 178 / 218 / 227). `props_<T>.json` is the research output (prop descriptions, head
positions) and is not loaded at run time; its `head_*` fields are partly wrong (GRAPHICS.md "Street lamps").

### 3.2 Light classes (`track_lights.gd` `CLASSES`)

| Class | Energy | Range | Att. | Inset | Flicker | Outside | Size | Radiance | Length | Used by |
|---|---|---|---|---|---|---|---|---|---|---|
| tunnel_ceiling | 2.0 | 14 m | 1.2 | 0.6 m | 0 | (0.4) | 0.6 m | 8 | - | CY1, CY2, CY3, TR4 tunnels |
| tunnel_wall | 2.0 | 18 m | 1.2 | 0.8 m | 0 | (0.4) | 0.5 m | 8 | - | TR3 wall lamps, TR6 mine |
| tunnel_wall_low | 0.8 | 8 m | 1.2 | 0.4 m | 0 | (0.4) | 0.3 m | 5 | - | CY3 small wall lamps |
| tunnel_bulb | 4.5 | 20 m | 1.0 | 0.3 m | 0 | (0.4) | 0.6 m | 10 | - | TR3 barn bulbs |
| tunnel_truss | 10.0 | 40 m | 0.7 | 0.3 m | 0 | 1.0 | 1.2 m | 10 | - | TR7 hall |
| street_sodium | 5.0 | 22 m | 1.0 | 0.3 m | 0 | 1.0 | 0.35 m | 8 | - | CL1, CY1, CY2, CY3 |
| street_sodium_dim | 5.0 | 28 m | 0.9 | 0.3 m | 0 | 1.0 | 0.35 m | 6 | - | TR7 |
| street_white | 7.0 | 32 m | 1.0 | 0.4 m | 0 | 1.0 | 0.8 m | 10 | - | TR2 |
| street_warm | 4.0 | 22 m | 1.0 | 0 | 0 | 1.0 | 0.3 m | 7 | - | TR3 gas lanterns (glow all around: the light in the glass, no inset; was 18 m / 0.25 m until 2026-12-05) |
| street_globe | 8.0 | 34 m | 1.0 | 0.3 m | 0 | 1.0 | 1.2 m | 6 | - | TR4 start |
| fire_barrel | 6.0 | 20 m | 1.0 | 0 | 0.15 @ 6 Hz | 1.0 | 0.5 m | 8 | - | TR4 barrels |
| edge_tube | 5.0 | 16 m | 1.0 | 0.43 m | 0 | 1.0 | 0.3 m | 8 | 0 | TR4 barrier tubes |
| flasher | 7.0 | 18 m | 1.0 | 0 | 0 | 1.0 | 0.3 m | 10 | - | TR4 barrier flashers (on / off per frame) |
| neon_sign | 9.0 | 28 m | 1.0 | 0 | 0 | 1.0 | 1.5 m | 4 | - | TR4 Cash Cabaret (colour per frame) |
| neon_strip | 9.0 | 34 m | 0.9 | 0 | 0 | 1.0 | 1.0 m | 6 | - | TR4 neon strips (running spot) |
| fairy_tree | 1.5 | 10 m | 1.0 | 0 | 0 | 1.0 | 0.6 m | 3 | - | TR4 trees with fairy lights |
| tower_neon | 2.5 | 22 m | 1.0 | 0.5 m | 0 | 1.0 | 0.6 m | 4 | - | TR4 magenta obelisks |
| chevron | 2.0 | 12 m | 1.0 | 0.3 m | 0 | 1.0 | 0.4 m | 6 | - | TR7 curve chevrons (one per chevron, alternating) |
| led_sign | 2.0 | 12 m | 1.0 | 0.3 m | 0 | 1.0 | 1.0 m | 4 | - | CY1 LED sign |
| molten_pour | 8.0 | 30 m | 0.7 | 7.0 m | 0.08 @ 2 Hz | 1.0 | 1.0 m | 8 | - | TR7 pour streams (the light 7 m off the stream towards the road: range 30 still reaches the road edge 28 ... 35 m away) |
| sparks | 3.0 | 12 m | 1.0 | 0 | 0 | 1.0 | 0.5 m | 6 | - | TR7 spark bursts (energy per frame) |
| molten_channel | 7.0 | 30 m | 0.9 | 0 | 0 | 1.0 | 2.0 m | 6 | - | TR7 molten channel in the hall floor (a light every 8 nodes, 3 m up) |

"(0.4)" = no `outside` field: `OUTSIDE_GAIN`. An unknown class name in a JSON group falls back to `tunnel_ceiling`.

### 3.3 Lamps per track (data files)

| Track | File | Group class | Lamps | Colour (rgb) | Gain | Extra |
|---|---|---|---|---|---|---|
| CL1 | street_CL1 | street_sodium | 42 | 255,215,75 | 1.5 | street lamps of CL1, CY1-3, TR2: only on the T variant (dark scene); gain 1.5 since 2026-12-06 (was the daylight 0.5) |
| CY1 | tunnels_CY1 | tunnel_ceiling | 108 | 255,250,240 | 1.0 | |
| CY1 | street_CY1 | street_sodium | 174 | 255,220,86 | 1.5 | |
| CY2 | tunnels_CY2 | tunnel_wall (was tunnel_ceiling) | 176 | 255,235,190 | 2.5 | the wall fixtures 8 m up, 9 ... 10 m beside the road centre of the 1058 m tunnel: `tunnel_wall` (range 18) reaches the road, the file gain 2.5 lights it clearly and lets the car cast their shadow (contribution at the car about 0.19, threshold 0.05; with the old class and gain 1: 0.03, no shadow). First guess 2026-12-07, tune in the game: the file's `gain` (and the class) |
| CY2 | street_CY2 | street_sodium | 172 | 255,220,86 | 1.5 | |
| CY3 | tunnels_CY3 | tunnel_ceiling + tunnel_wall_low | 456 + 416 | 255,200,130 / 250,160,70 | 1.0 | |
| CY3 | street_CY3 | street_sodium | 163 | 255,216,66 | 1.5 | |
| TR2 | street_TR2 | street_white | 38 | 240,250,255 | 1.5 | |
| TR3 | tunnels_TR3 | tunnel_wall ×2 groups + tunnel_bulb | 28 + 28 + 6 | 255,230,160 / 255,245,210 | 1.0 | barn bulbs = prop slot 34 |
| TR3 | street_TR3 | street_warm | 19 | 255,230,160 | 1.0 | gas lamps: gain 1.0 even by day (was 0.5, Sebastian 2026-12-05: "a whole lot more intense"); the glass glows (sprites entry) |
| TR4 | tunnels_TR4 | tunnel_ceiling ×4 groups | 24 + 24 + 4 + 4 | 255,160,40 | 1.0 | |
| TR4 | street_TR4 | street_globe | 4 | 255,254,210 | 1.0 | |
| TR4 | fire_TR4 | fire_barrel | 98 | 255,170,60 | 1.0 | anim delay 16, frame_gain 0.788 / 0.706 / 0.794 / 1.0 / 0.79 |
| TR4 | edge_TR4 | edge_tube ×2 (left / right) | 203 + 205 | 220,230,255 | 1.0 | |
| TR4 | signs_TR4 | flasher ×2 (left / right lens) | 6 + 6 | 255,253,157 | 1.0 | slot 26, delay 10, frame_gain [0, 1] / [1, 0] |
| TR4 | signs_TR4 | neon_sign | 2 | per frame 217,109,255 / 240,59,255 / 149,84,255 | 1.0 | slot 20, delay 2, frame_gain 0.35 / 0.59 / 1.0, frame_rgb |
| TR4 | signs_TR4 | neon_strip ×3 (spot 1 / 2 / 3) | 3 + 3 + 3 | 255,168,138 | 1.0 | slot 44, delay 14, each spot on in its frame only |
| TR4 | signs_TR4 | fairy_tree | 8 | 191,255,230 | 1.0 | slot 5, static |
| TR4 | towers_TR4 | tower_neon ×2 (left / right) | 80 + 46 | 255,40,250 | 1.0 | 0/12C0, every 4 nodes, staggered |
| TR6 | tunnels_TR6 | tunnel_wall | 124 | 110,235,255 | 1.0 | |
| TR7 | tunnels_TR7 | tunnel_truss | 12 | 254,254,226 | 1.0 | truss lamps = prop slot 22 |
| TR7 | street_TR7 | street_sodium_dim | 79 | 255,240,140 | 1.0 | |
| TR7 | foundry_TR7 | molten_pour | 9 | 255,235,150 | 1.0 | slot 29, delay 5, frame_gain 0.961 / 0.992 / 1.0, flicker 0.08 |
| TR7 | foundry_TR7 | sparks | 13 | 255,200,80 | 1.0 | slot 0, delay 7, frame_gain 0.95 / 1 / 0.23 / 0 |
| TR7 | foundry_TR7 | molten_channel | 9 | 255,184,85 | 1.0 | no prop: 3 m above the 0/03B0 band, every 8 nodes (`"step": 8`) 1016 ... 56 |
| TR7 | signs_TR7 | chevron ×2 (left / right chevron) | 25 + 25 | 245,237,154 | 1.0 | slot 40, delay 18, frame_gain [1, 0] / [0, 1] |
| CY1 | signs_CY1 | led_sign | 2 | 195,172,13 | 1.0 | static (slot 7) |

Emissive entries (`data/lights/emissive_<T>.json`; what each texture is: GRAPHICS.md "Emissive painted lights"):

| Track | Texture | Threshold | uv box | Strength |
|---|---|---|---|---|
| CY1 | 12/C000 | 0.3 ... 0.8 | - | 4 |
| CY2 | 12/B000 | 0.45 ... 0.8 | - | 4 |
| CY3 | 6/C000 | 0.4 ... 0.8 | - | 4 |
| CY3 | 6/B000 | 0.3 ... 0.7 | - | 4 |
| TR3 | 0/06B0, 0/07A0 | 0.5 ... 0.8 | v 0 ... 0.2 | 4 |
| TR4 | 0/12A0, 0/17A0 | 0.55 ... 0.85 | v 0.25 ... 0.53 | 6 |
| TR4 | 0/GA00 | 0.55 ... 0.85 | v 0 ... 0.35 | 6 |
| TR4 | 0/06C0 | 0.42 ... 0.6 | v 0.08 ... 0.42 | 4 |
| TR4 | 0/09C0 | 0.25 ... 0.45 | v 0.05 ... 0.4 | 4 |
| TR4 | 0/12C0 (magenta obelisks) | 0.15 ... 0.22 | u 0.08 ... 0.26, v 0.44 ... 0.8 | 4 |
| TR6 | 0/09B0 | 0.35 ... 0.7 | - | 4 |
| TR7 | 0/03B0 (molten channel) | 0.35 ... 0.5 | v 0.18 ... 0.37 | 4 |
| TR7 | 0/03C0 (heat glow, far hall wall) | 0.08 ... 0.14 | u 0.27 ... 0.75, v 0.8 ... 1 | 2 |
| TR4 | 0/07B0, 0/07C0, 0/08B0, 0/08C0 (house fronts: lit windows) | 0.35 ... 0.55 | - | 4 |
| TR4 | 0/10B0, 0/10C0 (night city: light dots) | 0.25 ... 0.45 | - | 4 |
| TR4 | 0/06B0 (casino through the tunnel windows: chandeliers) | 0.6 ... 0.8 | v 0.1 ... 0.34 | 3 |

No tint is set on the track textures; one sprite entry has a tint (TR3 lanterns, below).

Glowing sprites (`"sprites"`, threshold on the max channel):

| Track | Description | What | Threshold | Saturation | uv box | Strength |
|---|---|---|---|---|---|---|
| TR4 | 1, 12, 17 | neon cowgirl, neon wheel, light arch | 0.55 ... 0.8 | - | - | 1.5 |
| TR4 | 20 | Cash Cabaret | 0.45 ... 0.7 | - | - | 1.5 |
| TR4 | 23, 44 | neon strips (running spot) | 0.55 ... 0.8 | - | - | 1.5 |
| TR4 | 26 | barrier flashers (lit lens only) | 0.85 ... 0.94 | 0.25 ... 0.4 | v 0 ... 0.18 | 1.5 |
| TR7 | 29, 0 | pour streams, sparks | 0.5 ... 0.7 / 0.4 ... 0.6 | - | - | 1.5 |
| TR7 | 40 | curve chevrons (lit dots) | 0.5 ... 0.7 | - | - | 1.5 |

Static glowing props (`"material"`, same mask):

| Track | Material | What | Threshold | Saturation | uv box | Strength |
|---|---|---|---|---|---|---|
| TR7 | foreground/0/3200 | ladle: molten metal in its mouth | 0.75 ... 0.9 | - | u 0.4 ... 1, v 0.55 ... 1 | 1.5 |
| TR7 | foreground/0/3900 | furnace backdrop: glowing pillars, hot floor lines | 0.55 ... 0.75 | 0.5 ... 0.7 | - | 1.5 |
| TR7 | props/2/0/assets/ANT | antenna: red warning lights | 0.5 ... 0.7 | 0.5 ... 0.7 | - | 2 |
| CY1 | foreground/7/0000 | LED sign EXPRESS LANES CLOSED | 0.5 ... 0.7 | - | - | 1.5 |
| TR4 | foreground/0/3800, 3900, 4700 | Pawn Brokers, Bondsman / Bail, Late Nite Hotel neon | 0.6 ... 0.8 (4700: 0.55 ... 0.75) | 0.5 ... 0.7 / 0.4 ... 0.6 / 0.4 ... 0.6 | - | 1.5 |
| TR4 | foreground/0/3600 | shops' back: door lamp, door streaks | 0.5 ... 0.7 | - | u 0.54 ... 0.8, v 0.5 ... 0.98 | 1.5 |
| TR4 | foreground/0/4000, 4100 | high-rise d40: windows (back: red glow band too) | 0.6 ... 0.8 | - | - | 1.5 |
| TR4 | foreground/0/4200 | skyline d42: windows, neon-lit tower faces | 0.5 ... 0.7 | - | - | 1.5 |
| TR4 | foreground/0/4300 | pyramid d43: red fire at the tip | 0.6 ... 0.8 | 0.5 ... 0.7 | v 0 ... 0.3 | 2 |
| TR4 | props/3/0/assets/frn1 | facade model 3: floodlights, windows | 0.35 ... 0.6 | - | - | 1.5 |
| TR4 | props/1/0/assets/frn1 | portal model 1: cyan arch | 0.45 ... 0.7 | 0.15 ... 0.3 | v 0 ... 0.42 | 1.5 |
| TR1 | foreground/0/3100 | fuel pumps: GAS globe | 0.6 ... 0.8 | - | v 0 ... 0.2 | 1.5 |
| CL3 | props/0/0/assets/fron | lighthouse: lantern windows (faint) | 0.3 ... 0.45 | - | u 0.27 ... 0.68, v 0.09 ... 0.19 | 0.8 |
| TR3 | foreground/0/3300 | lantern posts (gas lamps): the whole glass, tint 1, 0.9, 0.63 (the lamps' warm colour; the glass is grey-green) | 0.3 ... 0.5 | - | v 0.092 ... 0.18 (rows 14-26 of 150) | 8 (mid-grey glass, sRGB 0.52 = 0.24 linear: twice the tunnel lamps' 4 to bloom; same texels in T / R) |

### 3.4 Pool constants (same for every track)

| Constant | Value |
|---|---|
| `POOL_SIZE` | 96. Peaks measured by `verify/track_lights.gd` while driving each lamp stretch (lamps ranked within `FADE_NEAR` 150 m / in reach up to `FADE_FAR` 250 m): CY3 68 / 96, TR4 62 / 80, CY2 33 / 48, TR3 32 / 32, CY1 31 / 46, TR6 30 / 46, TR7 22 / 33, TR2 9 / 12, CL1 4 / 6; no lamp is cut at "Light distance" 1. Larger distances: CY3 81 within 180 m at 1.2, 96 within 210 m at 1.4 (the limit), 135 within 300 m at 2.0 (then the farthest within the full-energy distance go dark); TR4 69 / 73 / 87 (fits up to 2.0) |
| `BEHIND_NODES` / ahead | 4 / until the road has run `fade_far()` (42 ... 44 nodes at 250 m), `AHEAD_MAX` 200 |
| `BEHIND_WEIGHT` | 2.5 |
| `FADE_NEAR` / `FADE_FAR` | 150 m / 250 m (× "Light distance" 0.5 ... 2) |
| `FADE_TIME` | 0.35 s |
| `OUTSIDE_GAIN` | 0.4 |
| `TARGET_HEIGHT` | 2.5 m |
| `CarMesh.LIGHT_MAX` (lamps reflected in the car) | 12 |
| `shadow_count` / `SHADOW_MAX` | 8 / 16 |
| `shadow_min` (`SHADOW_MIN_SCORE`) / `SHADOW_MIN_MAX` | 0.05 / 0.5 |
| `shadow_opacity` | 0.8 |
| `SHADOW_FADE_TIME` / `SHADOW_HYST` | 0.3 s / 1.5 |
| `SHADOW_BIAS` / `SHADOW_NORMAL_BIAS` / `SHADOW_BLUR` | 0.05 / 0.6 / 1.5 |

### 3.5 Bloom and haze per track

Bloom: `GLOW_INTENSITY` 0.8 on every track (no `bloom` entry yet). Haze density (opacity at 100 m / 500 m) and colour
(sampled from the horizon unless overridden):

| Track | haze | at 100 / 500 m | colour | Why |
|---|---|---|---|---|
| AL1, AL3 | 0 | - | (#174715, #3a4b6e) | skyline = dark forest / lake band: haze would only darken the distance |
| AL2, AL22 | 0 + zone: lake 0.0009 (crest 590 to 1100) | lake 9 % / 36 % | (#17293b sampled, unused); lake zone (0.45, 0.53, 0.64) | clear, mist over the lake and the bridge; zone fog below |
| CY1, TR2 | 0 | - | (#4e5724, #374a17) | dark green ground band |
| CL1 | 0.0006 + zone: promenade 0.0012 (T 0.004) | promenade 11 % / 45 % (T 33 % / 86 %) | #8999ae (T: set (0.62, 0.42, 0.38)) | default; sea mist over the promenade, zone fog below |
| CL2 | 0.0006 | 6 % / 26 % | #8a8478 | default |
| CL3 | 0.0006 + zones: forest 0.0035, coast 0.004, lighthouse 0.009 | forest 30 % / 83 %, coast 33 % / 86 %, lighthouse 59 % / 99 % | #beab80 (sampled); forest zone (0.34, 0.35, 0.30) | redwood mist, sea mist on the coast; zone fog below |
| CY2, CY3 | 0.0006 | 6 % / 26 % | #707478, #77706e | default |
| TR1, TR5 | 0.0006 | 6 % / 26 % | #df781f, #dd9457 (desert) | default, dusty |
| TR6, TR7 | 0.0006 | 6 % / 26 % | #9a8580, #484b4e | default |
| TR3 | 0.004 + zones: 0.010 / 0.0018 | 33 % / 86 %; valley 63 % / 99 %; heights 16 % / 59 % | #93989e (sampled) | misty, "enchanted" (TODO "Misty mood, TR3"); zone fog below |
| TR4 | 0.0025 | 22 % / 71 % | (0.11, 0.12, 0.15) set (sampled #000000 = the mountain silhouette) | night city haze; a black haze would only darken |

None of these is tuned in the game yet (one screenshot each of TR3 and TR4, 2026-12-05). By day (1.1.3) AL1,
AL2, AL22, AL3, CY1 and TR2 have a haze of 0.0005 (AL1 0.0004) with a colour of their own, TR4 a bluer one; on AL1, AL2, AL22
and CY1 the painted ground band gets it too (1.6 "Horizon haze").

TR3 zone fog (2026-12-10, first guess from screenshots; the start of the mist moved up to the town sign after the
author's test; road heights from `gamedata/tracks/TR3/TR3_road.json`, 1024 nodes,
closed, about 6 m per segment):

| Segments | Height (m) | What | Fog |
|---|---|---|---|
| 0-20 | -3 ... 12 | start / finish in the village, the climb begins | valley zone (to 10), fade 10-50 |
| 20-80 | 12 ... 100 | climb along the cliff, gallery 76-107 | fades: 0.010 -> 0.004 (50) -> 0.0018 (90) |
| 80-250 | 100 ... 102 | plateau above the lake (gallery 76-107) | heights zone 0.0018 |
| 250-640 | 102 ... 300 | climb: gallery 328-351, crest 380 (165 m), barn 492-519 (146 m), waterfalls 535-593 | heights zone 0.0018 |
| 640-700 | 300 ... 305 ... 250 | summit (church about 655) | heights zone 0.0018 |
| 700-793 | 250 ... 135 | long descent, right-hand bends (about 110° in all) | heights zone 0.0018 up to 770 |
| 794-856 | 134 ... 90 | the left-hand hairpin that leads down into the forest (182°, the only left-hand bend of the descent) | valley zone fade_in 770-860: 0.0032 at 794, 0.0052 at 810 |
| 837 | 103 | town sign "Hidden Point, pop. 150" (7 x 4 m board on two posts; the only big sign 760-870), in the hairpin | 0.0087 |
| 860 | 86 | forest edge | 0.010 |
| 859-955 | 85 ... 10 | forest (lantern posts 859-955; trees end about 950) | valley zone 0.010; zone light × 0.8 to 928, back to 1 by 950 |
| 955-1023 | 10 ... -6 | village (houses), finish banner | valley zone 0.010 |

Zones (in this order): `{from 90, to 860, haze 0.0018, fade 40}`, `{from 860, to 10, haze 0.010, fade_in 90,
fade_out 40}`; the zone light (× 0.8, TR3 T × 0.85, section 1.6 "Zone light") has its own range: the hairpin
770-860 (like the mist), full in the forest 860-928, back to 1 over 928-950 (the village comes into view from about
935), so only the forest is darker; the village keeps its mist at full light. The heights zone reaches to 860 and comes first, so the valley zone's ramp lays 0.010 over the clear
value: the descent only thickens (clear -> misty, `verify/fog_zones.gd` checks 760-870 and 0.003 ... 0.004 at the
hairpin's start), with no step at 0.004 between. History: first the ramp ran 820-860, then (after the author's
test) from the town sign 835-860, which he could not notice in the game; since 2026-12-10 it runs over the whole
hairpin, 770-860 (about 530 m). Measured live (main.gd headless, `--track=TR3`, "Haze" 1): 0.0031 at the car on 794,
0.0038 on 800, 0.0089 on 840, 0.0100 on 869. Settings are not saved between runs (no settings file), so "Haze"
starts at 1 unless `--haze=` is given. The track's 0.004 is left only on the climb 10-90 (0.004 at segment 50). T (overcast) and R inherit them. TR3 T: the same zones; its horizon has a dark
painted treeline at the skyline, and with 0.010 the grey-fogged far hills (auto colour 0.42) stood lighter in front
of it (a visible edge, screenshot 2026-12-10 segment 990). Since 2026-12-10 TR3 T has its own `haze_color`
(0.22, 0.21, 0.23), the treeline's grey as shown on screen (0.20 ... 0.22): the far hills merge into the treeline;
the price is a darker mist overall (it reads more as dusk than as white fog). Not compared with the game; TR3 by day
keeps the sampled colour. TR3 by day: no edge at 0.010 (segments 990, 1010:
the far scenery fades into the grey under the lighter clouds).

CL3 zone fog (2026-12-11, from the exploration and screenshots; 1840 nodes, open, about 6 m per segment, finish at
1661):

| Segments | What | Fog |
|---|---|---|
| 0-250 | descent on the rock road | 0.0006 (track default) |
| 380-430 | the redwoods begin (open at 380, under the roof at 430) | forest zone fades in 368-428; zone light 390-430 |
| 428-635 | redwood forest with a roof (from about 350 / 470 on both sides); the exit in view from about 610, open at 640 | forest zone 0.0035, colour (0.34, 0.35, 0.30); zone light × 0.75 430-610, back to 1 by 630 |
| 635-685 | open country after the forest | forest zone fades out (to the track's 0.0006) |
| 700-1050 | long descent, beach and the painted sea on the right from 800 | 0.0006; coast zone fades in 1000-1075 |
| 1050-1250 | town on the coast; the lighthouse (prop at node 1382) almost straight ahead, but hidden behind the hill crest (1250: not visible) | coast 0.004 |
| 1300-1450 | stone wall on the left; the lighthouse comes out of the mist: hardly there at 1300 (400 m), a pale silhouette at 1320, recognisable but deep in the mist at 1350 (110 m), passed at about 1375 | core 0.009 (fades 1260-1300 and 1450-1490) |
| 1450-1839 | coast, town 1350-1450, finish 1661, sea on both sides from 1650 | coast 0.004 |

Zones (in this order): `{from 428, to 635, haze 0.0035, fade_in 60, fade_out 50, color (0.34, 0.35, 0.30)}`,
`{from 1075, to 1839, haze 0.004, fade_in 75}`, `{from 1300, to 1450, haze 0.009, fade 40}`; zone light `{from 430,
to 610, fade_in 40, fade_out 20, light 0.75}`. CL3 T (evening) has its own list, the same ranges denser: forest 0.0055
with colour (0.25, 0.18, 0.13), coast 0.0056, core 0.0126 (× 1.4), its `haze_color` on the coast, zone light
0.85 (the evening is dark already).
Forest: the sampled sand yellow made the mist under the dark roof a bright wall (picture +45 % at 500, CL3 T +53 %
with its brown); a darker grey (0.30, 0.31, 0.27) hid the mist entirely (-10 %); (0.46, 0.46, 0.39) (T: 0.6 × its
brown) shows a soft mist in depth while the near road gets a little darker. Light 0.85 and 0.9 compared at 500 (0.9:
+52 %, 0.85: +45 % with the sand colour, hardly different); 0.85 kept with the forest colour. The forest's roof shadow
is already dark, so the mist lightens the distance (the canopy, the trunks far ahead) more than the light factor
darkens: picture against the look before (standing): 380 +1.9 %, 430 +9.3 % (road -3.0 %), 500 +10.7 % (road -1.5 %),
620 +15.8 % (the exit, road +3.3 %), 640 +3.6 %, 660 +2.2 %; CL3 T 500 +17 % (road +1 %). That was the first
version (colour (0.46, 0.46, 0.39), 0.004, light 0.85; T (0.33, 0.24, 0.17), 0.92); the author: "the forest can be
darker still". Now (2026-12-11) a darker colour, a little less density and a lower light, so the forest is darker
than without its mist and the mist still shows as depth: tried A (0.38, 0.38, 0.32), 0.004, light 0.8 (T (0.28,
0.20, 0.14), 0.88): 500 -5.2 %, 620 +1.8 %, T 500 +3.2 %, not enough; B (kept) (0.34, 0.35, 0.30), 0.0035, light 0.75
(T (0.25, 0.18, 0.13), 0.0055, 0.85): against no forest mist 380 +1.4 %, 430 -15.8 %, 500 -15.6 % (road -13.5 %),
620 -6.9 % (the exit), 640 -0.7 %, 660 +0.9 %; T 500 -4.2 % (road -7.5 %). Coast: 1050 +4.7 %, 1250
+3.4 %, 1350 +12.6 % (core) with the first coast values 0.003 / 0.005.
Coast denser (2026-12-11, the author: "the lighthouse can be mistier"): coast 0.003 -> 0.004, core 0.005 -> 0.009
(T 0.004 / 0.007 -> 0.0056 / 0.0126). Tried coast 0.0045: the same look, a little more of the flat fogged backdrop
at 1700, so 0.004. Picture against the first values: 1050 +1.5 %, 1250 +1.1 %, 1350 +6.4 %, 1400 +4.8 %, 1700
+1.2 %, CL3 T 1350 +7.7 %. Edges: the fogged 3D backdrop left of the road at 1700 (a flat sand-coloured mesa against
the painted sky) was already there at 0.003 and is only a little stronger; the fogged 3D sea against the painted
sea (1050, 1400) shows no disturbing edge. The sand colour is kept: the denser mist reads as warm coastal haze.
Colour: the sampled sand yellow #beab80 of the sea line kept (the sea mist reads as warm, dusty coastal haze with
the yellow band of the horizon picture; no grey zone colour needed). The fogged 3D sea (right from 800, both sides
from 1650) against the unfogged painted sea of the horizon: no disturbing edge at 0.003 (1050) and in the core
(1350, 1400). CL3 T (2026-12-28, 1.6 "Sun haze"): `haze` 0.001 (was the default 0.0006) and `haze_color` (0.5, 0.34, 0.17) (was (0.55, 0.4, 0.28):
pinkish hills in the golden light), sun haze (1, 0.64, 0) × 0.6, sky 0.7, fall 10°; its forest zone keeps 0.1 of it. Tried: the
sun's own colour and energy 1 (milky white), energy 0.9 (peach, far hills paler than the sky). Visibility of the lighthouse: terrain hides it until about 1290 whatever the density (1050: 1.9 km,
1250: behind the crest); so the density before 1300 only sets the coast's mood, and the core (0.009: about 63 % fog
at 110 m) still lets the tower read as a misty silhouette at 1350. Not compared with the game.

AL2 / AL22 zone fog (2026-12-10, from the exploration and screenshots; 2312 nodes, open, 6 m per segment, finish at
2132; AL22 has the same road heights, modes and FAM, so the same zones: `AL2_FOG_ZONES` / `AL2_T_FOG_ZONES` in both
entries). The author's wish for the Alpine tracks: mist "sometimes in the mountains / valleys", the rest stays clear
and blue; so one zone over the lake only.

| Segments | Height (m) | What | Fog |
|---|---|---|---|
| 0-450 | -19 ... 70 | deep forest, then forest and rock | none (haze 0) |
| 450-550 | -24 ... 9 | forest hollow (lowest about 500) | none up to 500, then the lake zone's long fade-in begins (about 0.0002 at 520) |
| 500-590 | -24 ... 33 | climb out of the hollow to the crest before the lake | lake zone fades in (0.0009 at 550) |
| 590 | 33 | crest: the bridge (about 790 m away), the lake and the road beyond come into view | lake zone full 0.0009 |
| 590-640 | 33 ... 15 | forest road down to the lake | lake zone 0.0009 |
| 640-1100 | -26 ... 6 (lowest 1020) | lake on the left (lake texture 650-1100), forest on the right; bridge 724-811 (mode 5) | lake zone 0.0009, colour (0.45, 0.53, 0.64) |
| 1100-1550 | -2 ... 92 | climb away from the lake | fades out 1100-1140 |
| 1550-2311 | 76 ... 238 | heights, snow from 1800, descent from 2050 | none |

Zone: `{from 590, to 1100, haze 0.0009, fade_in 90, fade_out 40, color (0.45, 0.53, 0.64)}`; horizon fog `{dist 1100,
max 0.85, fall 25}` (`AL2_HORIZON_FOG`; amount 0.63 at 0.0009, T 0.85; was 350 / 0.6: 0.41, T 0.6, see below). AL2 T / AL22 T: the same range, 0.0035,
colour (0.2, 0.19, 0.17). No zone light (the lake is open; the mist lightens it a little, nothing looked too bright).
The fades lie on the forest road and the climbs, not on the bridge.

Why the zone starts on the crest (2026-12-10, after the author's test): the zone follows the camera, and in the first
version (640-1100, fade 600-640) the bridge and the road beyond stood clear in the view from the crest (590, 33 m, the
highest point before the lake), then everything was in mist once down at the lake: illogical, the scenery seen from
above lies in the same mist. Now the mist is full on the crest, so the view down to the bridge (about 790 m: 51 % fog, 69 % at the earlier 0.0015)
and the lake is already hazy; it fades in over 90 segments (about 540 m) from the forest hollow (500) up the climb,
so it grows gently while approaching. From the hollow the bridge is hidden by the terrain; a single zone with one
density (no thinner crest part) looked right: at 0.0009 the near trees on the crest get only a light veil (9 % at
100 m). The fade-out on the climb after the lake (1100-1140) is unchanged: the camera looks uphill into the forest
there, the lake lies behind (mirror only), and the drop from 0.0009 over 240 m shows no jump.
Density by day: 0.0025 (the first version) was too strong for the author; 0.0015 (the second) was still too much mist by day
after the horizon fog was raised (the author's drive, 2026-12-10); 0.0009 gives the forest and the lake a light veil. The evening (T, 0.0035) was right and is unchanged. Earlier tries: 0.005 and 0.003 made the forest across the
road a pale wall against the blue sky. Colour: the auto colour is the dark forest band of the skyline (#17293b), which
gives a dark fog; a silvery (0.6, 0.66, 0.72) and (0.52, 0.6, 0.7) stood lighter than the blue sky behind the fogged
tree tops (a hard silhouette); the bluer, darker (0.45, 0.53, 0.64) is near the sky at the skyline as shown (0.30 ...
0.51, 0.37 ... 0.58, 0.49 ... 0.70) and reads as blue lake mist. `fall` 25 instead of 15: the fogged trees rise 15 ...
20° above the skyline, so the sky behind them is mixed a little higher.
T colour: measured on screen at segment 900 (`--haze=0`): the painted treeline at the skyline (0.16, 0.16, 0.13), the
mountain / cloud band above it (0.21 ... 0.27); (0.2, 0.19, 0.17) lies between, so the far forest merges with the
skyline (like TR3 T).
Picture luma (chase view, standing, above the HUD bar), no fog -> 0.0015 (first version 0.0025 from 640 in brackets):
crest 590 0.253 -> 0.299 (0.253), 550 0.246 -> 0.256 (0.246), bridge 725 0.231 -> 0.269 (0.281), 900 0.238 -> 0.290
(0.307); T crest 590 0.231 -> 0.242. Edges: from the crest the fogged far forest and the bridge lie as a soft blue band
in front of the painted horizon (then horizon fog 0.41), no hard edge at the treeline; looking over the lake (first
version) the fogged 3D lake and far shore made a soft, flat pale band in front of the picture's forest band. From the
bridge the lake on both sides becomes a blue-grey surface (mist over water). Not compared with the game.
Horizon fog 350 m / 0.6 → 1100 m / 0.85 (2026-12-10): the 3D distance seen over the lake (far shore, hills, the
bridge, 0.8 ... 3 km) gets 70 ... 99 % of the zone fog, the painted horizon behind it only 0.41 (350 m at 0.0015):
a visible step at the skyline, a grey jagged 3D band under saturated painted mountains, strongest at 620 ... 700.
At 1100 m the picture gets 0.81 by day (T 0.85, the cap), about what the far 3D scenery gets, so the band merges
with the picture; the mountains above stay recognisable (fading out over `fall` 25°). Skyline strip at 650 (left
of the road, luma): std 0.061 → 0.012, mean 0.44 → 0.48; T 650 std 0.028 → 0.013; the climb 520 ... 590 looks the
same as before (550: luma within 0.01). A height-dependent amount (by elevation) was not needed. Tested and dropped:
volumetric fog (FogVolume / environment volumetric fog over the lake): its range is about 200 m, it darkens the
distance and does nothing at the horizon. Single fog banks at the bridge remain a possible, purely cosmetic extra.
Day density 0.0015 → 0.0009 (2026-12-10, after the author's drive: the horizon matched the scenery, but too much mist
by day overall; T unchanged). The horizon amount follows the density (1100 m: 0.81 → 0.63), and the far 3D scenery
gets less too (0.8 ... 3 km: 51 ... 93 %), so `dist` stays: no new step at the skyline. Skyline strip at 650 (luma,
350 m / 0.0015 → 1100 m / 0.0015 → 1100 m / 0.0009): std 0.061 → 0.012 → 0.020, largest row step 0.022 → 0.002 →
0.005; at 0.001 (tried) std 0.018. Picture luma (wide crop, 1100 m / 0.0015 → 0.0009): 590 0.313 → 0.300, 650
0.338 → 0.323, 725 0.294 → 0.283, 900 0.305 → 0.290.

CL1 zone fog (2026-12-10, from the exploration and screenshots; 1920 nodes, open, 6 m per segment). The author's
wish: a light sea mist over the promenade, denser in the evening (T), where the 42 street lamps burn.

| Segments | Height (m) | What | Fog |
|---|---|---|---|
| 0-50 | 0 | start, forest on the left, sea on the right | 0.0006 (track default) |
| 50-125 | 0 ... -36 | descent to the beach; the promenade's hotels lie 1.3 ... 2.6 km ahead across the bay, 30 ... 45° left, in the default haze (about 55 ... 80 %) | 0.0006 |
| 125-225 | -36 ... -30 | beach road along the bay (palms, rock); from about 180 the hotels stand straight ahead, 0.7 ... 1.8 km | promenade zone fades in (0.0011 at 200) |
| 225-237 | -34 | lamps begin (about 210), fence / wall on the left | 0.0012 |
| 237-562 | -35 ... -23 | promenade (mode 1): fence / wall left, sea right, palms, parasols, hotels, 84 lamp props (42 lamps) | 0.0012, T 0.004 |
| 565-615 | -31 | end of the wall, sand, rock and forest | fades out |
| 615-1919 | -37 ... 105 | beach, rock, sea; climb to the finish from 1600 | 0.0006 |

Zone: `{from 225, to 565, haze 0.0012, fade_in 100, fade_out 50}` (`CL1_FOG_ZONES`, no colour: the auto colour
#8999ae, the sea line's blue grey); CL1 T `{the same range, haze 0.004}` (`CL1_T_FOG_ZONES`) in the variant's
`haze_color` (0.62, 0.42, 0.38); horizon fog `{dist 1500, max 0.85, fall 15}` (`CL1_HORIZON_FOG`, day 0.59, T 0.85).
CL1 R inherits the day zone. No zone light: the open promenade in the mist does not look too bright (picture +2.8 %
by day, +4 % T).
Why the zone starts so early: the zone follows the camera, and from the beach road (about 180 on) the promenade's
hotels stand straight ahead across the bay (0.7 ... 1.8 km). With the mist only from the promenade's start (237) the
hotels would be seen clear and then be in mist once there (the AL2 lesson). So the mist fades in over 100 segments
(600 m) from the end of the descent (125) and is at 0.0011 by 200; the fade-in lies on the open beach road (no
building, no tunnel). From the start straight (0-100) the hotels lie 1.3 ... 2.6 km away and are hazy in the default
haze already, so no change there. The fade-out (565-615) lies after the end of the wall, looking away along the beach.
Density: 0.0012 (light, "at least slightly"; the AL2 lesson: 0.0015 there was too strong by day) adds 0.0006 to the
default: 11 % fog at 100 m, 45 % at 500 m (default 6 % / 26 %); the far end of the promenade and the hotels get a
soft blue veil, the near road hardly changes. T 0.004 (33 % / 86 %): a warm salmon mist over the promenade, the far
lamps and hotels fade into the sunset.
Colour: day the auto colour (#8999ae; the sea line in the picture as shown 0.42 ... 0.50, 0.54 ... 0.61, 0.67 ...
0.73, a little bluer); T the variant's set `haze_color` (0.62, 0.42, 0.38), measured against the T picture's sea line
as shown at 320 / 480 (0.63 ... 0.70, 0.38 ... 0.48, 0.33 ... 0.42): the fogged distance merges with it.
Horizon fog: the painted sea fills the picture below the skyline and meets the 3D sea; `dist` 1500 m (the 3D sea and
the hotels seen across the bay lie 0.5 ... 2 km away) gives the picture 0.59 by day, about the zone's own fog at
1.5 km, T 0.85 (the cap; the far 3D scenery gets 86 ... 99 %).
Measured (chase view, standing, picture luma above the HUD bar; before = no zone): 160 +0.8 %, 200 +1.8 %, 320
+2.7 %, 480 +2.8 % (road +1.1 %), 580 +2.0 %; T 320 +4.0 % (road +5.2 %), T 480 +4.0 %. Skyline strip (right of the
road at 480, painted sea over the 3D sea, x 1400-1590, rows 440-512): std 0.063 → 0.054, largest 6-row step 0.134 →
0.124 (the bright 3D shore line), mean 0.49 → 0.54; T 480 std 0.051 → 0.028, step 0.057 → 0.034; T 320 std 0.126 →
0.108, step 0.100 → 0.053. Not compared with the game.
Volumetric fog for the street lamps on CL1 T (TR3's `vol_fog` over the promenade zone, density 0.004, length 200 m)
tested and not built: the evening scene is bright (sunset sky, sun 18°), so at `lamp_energy` 2 no bell shows at all
(picture -0.5 %, the salmon mist only turns a little browner); at 8 the far lamps merge into a yellow wall down the
promenade (+1.8 %) while the near lamps still show no bell. The lamps stay plain pool lights in the haze.

### 3.6 Texture variants (T) per track

Light of the T variants (`LIGHT_SCENE["<T>/T"]`, section 1.7); R variants and the standard keep the track's light.
Heading / elevation as estimated from the T horizon (`var/T/<T>_horizon.png`, the brightest / warmest spot; elevation
in brackets before the 6 ... 20° clamp); sun colour "est." = from that spot, "preset" = the preset's; haze colour
"auto" = sampled from the T picture's skyline, "set" = guessed by eye because the sample is a dark band or a glare
line (haze density = the track's: 0 on AL1, AL2, AL22, AL3, CY1, TR2; AL2 / AL22 with their lake zone). All untuned, not compared with the game.
Every T entry also has `"head": 0.5` (headlight beams, lens glow, glare and fog cones at half, section 1.8; the author 2026-12-06:
full beams killed the dusk / overcast mood); the night standards TR3, TR4, TR7 keep 1.

| Track | Preset | sun_rot (heading, elevation) | Spot | Sun colour | Haze colour |
|---|---|---|---|---|---|
| AL1 | evening | (-22, -169): 169°, 22° (sun 1.461; was 20°, 1.1.2) | orange cloud glow, right | est. (1.0, 0.97, 0.77) | (haze 0) |
| AL2, AL22 | evening | (-20, -93): 93°, 20° (24.0) | yellow glow above the peaks | est. (1.0, 0.98, 0.6) | haze 0; lake zone 0.0035 with (0.2, 0.19, 0.17) set: the T treeline at the skyline (3.5 "AL2 / AL22 zone fog") |
| AL3 | evening | (-13, -100): 100°, 13° | red glow at the peaks | est. (1.0, 0.67, 0.48) | (haze 0) |
| CL1 | evening | (-18, -65): 65°, 18° | yellow band (ambiguous, the whole sky glows) | est. (1.0, 0.99, 0.6) | set (0.62, 0.42, 0.38); auto (0.84, 0.41, 0.33) = glare line |
| CL2 | evening | (-4, -44): 44°, 4° (sun 2.398; was 6°, 1.1.2) | centre of the glow at the sea line (x 90 ... 210; was 27°, its left end) | preset | set (0.6, 0.48, 0.38); auto (0.79, 0.62, 0.41) |
| CL3 | evening | (-2, 0): 0°, 2° (sun 4.792; was 6°, 1.1.2) | the sun disc at the sea line, half at x = 0: mirrored (`HORIZON_MIRROR`) one whole sun at heading 0 (was 2°) | preset | set (0.5, 0.34, 0.17); auto (0.64, 0.41, 0.15) |
| CY1 | evening | (-23, -153): 153°, 23° (sun 1.400; was 20°, 1.1.2) | yellow clouds, right | est. (1.0, 0.99, 0.73) | (haze 0) |
| CY2 | evening | (-28, -179): 179°, 28° (sun 1.166; was 20°, 1.1.2) | bright cloud, right edge | preset | set (0.42, 0.36, 0.34); auto (0.23, 0.19, 0.17) = dark skyline |
| CY3 | evening | (-20, -3): 3°, 20° (24.3) | top left corner (the grey sky has no clear spot: weakest estimate) | preset | auto (0.34, 0.32, 0.26) |
| TR1 | overcast + own light (below) | (-12, 0): 0°, 12° | the sun disc at the skyline, half at x = 0: mirrored, whole at heading 0 (was 1°) | preset | set (0.45, 0.38, 0.32); auto (0.41, 0.24, 0.10) = red rock |
| TR2 | overcast + own light (below) | (-12, 0): 0°, 12° | the sun disc at the hills, half at x = 0: mirrored, whole at heading 0 (was 1°) | preset | (haze 0) |
| TR3 | overcast | (-6, -104): 104°, 6° (5.6) | bright mist in the lake gap | (1.036, 0.776, 0.948) set, ambient colour (0.951, 0.835, 1.023): after the mauve of the clouds (mean of sky rows 0-95, normalised (1.0, 0.896, 0.95); the brightest spots are peach), strengthened at the author's request so the violet shows clearly: 88 % of the way from the preset's colours to a warm mauve sun (1.0, 0.72, 0.90) and a cool violet ambient (0.93, 0.80, 1.0), at 92 % of the preset's luminance (sun 0.844, ambient 0.873; at 100 % the saturated light looked brighter than the untinted scene). Was the preset's (0.9, 0.92, 0.95) / (0.93, 0.95, 1.0). On screen (segment 990, sRGB, luma Rec. 709) untinted -> now: rock (0.283, 0.294, 0.289) L 0.291 -> (0.290, 0.256, 0.296) L 0.266, road (0.165, 0.160, 0.183) L 0.163 -> (0.169, 0.139, 0.187) L 0.149, whole picture L 0.284 -> 0.270. Bloom: none from the sun light at segments 990 / 850 (bloom on / off differs only around the car's tail lights); in principle a white texel facing the 6° sun head-on reaches about 2.9 (2.7 untinted), above `GLOW_HDR_THRESHOLD`. Tried: the full-luminance versions (sun (1.157, 0.833, 1.041), ambient (1.048, 0.902, 1.127): looked brighter), the plain cloud hue (sun (0.995, 0.891, 0.945), ambient (1.004, 0.929, 0.984): hardly visible), and sun (1.076, 0.861, 1.001) / ambient (1.014, 0.918, 1.067) (visible on the rock only) | (0.22, 0.21, 0.23) set: the dark painted treeline at the skyline (auto was (0.42, 0.42, 0.43)); haze 0.004 + the track's zones |
| TR6 | evening | (-6, -126): 126°, 6° (5.8) | orange glow beside the butte (horizon mirrored since 2026-12-05, `HORIZON_MIRROR`: the glow is mid-picture, so 126° stays; second half at 234°) | est. (1.0, 0.84, 0.54) | set (0.5, 0.36, 0.3); auto (0.23, 0.13, 0.10) = dark rock |
| TR7 | overcast | (-18, -133): 133°, 18° | lighter clouds over the city, right | preset | auto (0.28, 0.29, 0.30) |

TR4 (only R) and TR5 (neither) have no T.

TR1 and TR2 T (2026-12-05, Sebastian: keep the overcast mood, but some shadow): their mirrored horizons show one whole
sun at heading 0, but the plain preset left almost no shadow (shadowed ground only 7 % darker than sunlit). Their
entries keep the preset (colours, grey cool flat look) and set ambient × 1.42, sun × 1.1, contrast -0.1. At 12°:

| | ambient × / sun × / contrast | final ambient / sun energy | L (level, sunlit) | shadowed ground vs L |
|---|---|---|---|---|
| preset only (before) | 1.7 / 0.4 / -0.3 | 0.696 / 0.243 | 0.747 | -7 % |
| TR1, TR2 T (now) | 1.42 / 1.1 / -0.1 | 0.583 / 0.810 | 0.751 (+0.6 %) | -22 % (soft, visible) |

Faces turned towards the 12° sun get brighter (≈ 0.58 + 0.79 = 1.37 vs 0.93), faces away darker (0.58 vs 0.70).
TR3 / TR7 T and the preset are unchanged.

Sun check 2026-12-05 (every horizon picture, standard and T, looked at; heading = x / width × 180°, 0 at x = 0; on a
mirrored picture heading 180 is the right edge). Changed: CL3 / TR1 / TR2 T to heading 0 (the whole mirrored sun,
GRAPHICS.md "Horizon mirror"), CL2 T to the glow's centre, and two standard tracks: TR3 (sun rays at the right edge,
x ≈ 900 of 940 -> heading 180 on the mirror fold; was the default 330°, about the opposite side) and TR5 (sun disc at
x = 0, drawn at ≈ 22° elevation -> heading 0; was 330°). TR3 keeps the default 50° elevation; TR5 uses 35°, a
compromise (a 22° sun would make TR5 a third darker, `L = sun × sin(el) + ambient`; 35° costs about 15 %); since
2026-12-16 both stand on the painted sun with a compensating sun factor (1.1.2: TR3 12°, TR5 22°; also AL1, CL2, CL3,
CY1, CY2 T moved). Kept: AL1, AL3, CL1, CY1, CY2, CY3, TR6, TR7 T (broad
glows with no disc, the estimated spot lies inside them; CY2's glow is at both edges, so 179° is right on the seam)
and AL2 / AL22 T (the glow is centred near 93°). The other standard pictures show no sun (day skies, TR4 night). The circuits' T pictures place the skyline with the 3D ring
(`HORIZON_RING_LO`), the open roads with the picture's centre row (CL3 T: 0, the standard row 64 is used).

### 3.7 Road surface per track

`LIGHT_SCENE` fields, inherited by the variants (1.11.8). Not listed: the defaults. No track is wet.

| Track | "road_sheen" | "road_refl" | "road_gloss" |
|---|---|---|---|
| default | 1 | 1.0 | 0.125 |
| TR3 (T too) | 0.2 | | |
| TR4 | 0 | 0.1875 | 0.0625 |

## 4. Known limits and open points
- **Road surface (2026-12-27, 1.11.8):** the rough version is judged on CL3 T, CY1, TR3 and TR4 (CL1 Remastered: one look) only; the other tracks
  take the defaults unseen. Limits of the reflections: 1.11.8.
- **Day light (2026-12-27, 1.1.3):** tuned on one or two spots per track. Long stretches in the
  shade (AL2's rock cuttings, CY2's walls) are much darker than before.
- **Post extras (2026-12-15, 1.11):** The eye adaptation knows tunnels only (the run of tunnel node modes), not CL3's
  forest roof, TR7's hall or a night track; its values and the colour grades are first guesses, not checked in the game.
- **Lighthouse beam (2026-12-11):** a cone mesh, not volumetric: it has no shadow of the tower or the hills inside it
  (the depth fade only softens where it meets them), it looks the same from every side, and seen end-on it shrinks to a
  disc around the flash. It is hidden from the road until about 1290 like the tower. The spots light the ground only
  faintly. Values not checked in the game yet.
- **Horizon fog is per camera, not per direction (2026-12-11):** the amount follows the density at the camera, the
  same all round; looking from the clear heights down into a misty valley the horizon stays clear, from inside the
  mist it is fogged in every direction. The mix is a flat colour blend, so a sun or bright clouds painted low in the
  picture (CL3 T evening) lose contrast below `fall` (15°) too. Values not checked in the game yet.
- **CY2 big tunnel untuned (2026-12-07):** `"tunnel_ambient"` 0.5 and the lamps' gain 2.5 (class `tunnel_wall`) are
  first guesses; at seg 717 the difference to before is modest (darker walls, brighter lamp pools; the road stays
  fairly bright, the car shadows from the lamps are faint). Knobs: `LIGHT_SCENE["CY2"]["tunnel_ambient"]`, `gain` in
  `data/lights/tunnels_CY2.json`, the `tunnel_wall` class (shared with TR3 / TR6).
- **Headlights Auto by node mode:** the tunnel modes and CL3's forest roof (mode 8) switch them; another covered
  stretch (TR7's hall, mode 17) does not, nor would a tunnel run of open-mode nodes. CL3's forest is not checked in
  the game yet (drive CL3 428-635).
- **Tunnel darkness off** except CY2 (0.5): `TUNNEL_AMBIENT_MIN` = 1.0 (1.1.1) since the long tunnels keep their
  painting; with a global 0.5 the bright road in AL3's tunnels did not fit the dark painted walls (the author, 2026-12-07). The portals of
  the painted long tunnels (AL1, AL3, CL2 and the tunnels with their own dark pictures) still show the painted step
  at the segment line next to the offset real shadow, depending on the sun's position (still visible on CY1, the
  author, 2026-12-07; README "Known issues"). TR1 `13A0` (road under the arches) is a darker repaint, not a copy, and was listed by hand.
- **Lights on props hidden by the overlap rule:** a pool light or glow attached to a prop that `track_overlaps.gd`
  hides (a prop standing over a far road part, CL3 / AL2) would stay on while the prop is hidden; none of the hidden
  props of CL3 / AL2 carries a light today.
- **Props in the probe:** the roadside props keep their StandardMaterial3D and are ambient-only in the car's
  "Reflect scenery" probe (inside-out faces, GRAPHICS.md "Car materials"); in the main view they are lit normally.
  The glowing props ("sprites" of `emissive_<T>.json`, animated and static) glow in the main view but not in the probe.
  Not glowing: TR4's fairy-light trees d5, lit facade d11, blinkers d6 / d9, the magenta halo 0/12B0.
- **Tubes reflect as spheres:** `edge_tube` `length` is carried to `lr_cl.w` but the shader draws spheres; a tube
  needs an axis array and Karis' segment point (GRAPHICS.md "Light reflections on the car").
- **Bloom and haze untuned:** values from two screenshots (TR4 segment 300, TR3 segment 200); no FPS measured.
  Far glow: far TR4 obelisks / tubes are now solid and bright, but their halo at 300 ... 500 m stays a few pixels
  (the light itself is 1 ... 2 px); a bigger far halo would need more weight on levels 5 ... 7 (also widens the near
  halos) or a size-independent bloom. Checked on one screenshot pair only (TR4 segment 300).
  The probe does not bloom; whether it is fogged is not checked. No volumetric fog (lamp cones), no height fog.
  Volumetric fog only on TR3 (first values, 2026-12-10): flicker only checked on two frames at 110 km/h (segment
  885: the boxes around three lamps change by < 0.001 luma between the frames, the same with and without volumetric
  fog), not in the game; ghosting not checked (temporal reprojection 0.9). Lamps beyond 175 m have no bell (only
  sprite and bloom); the far froxel slices near 200 m are about 6 m deep and 25 px wide (a far bell is soft and
  slightly blocky); the bells are wide (they follow the pool lights' 22 m range and attenuation 1, so
  near lamps merge into one glow); the car's pool-light shadow does not show as a streak in the mist in the
  screenshots (shadows only from the nearest lamps; the volumetric fog uses Godot's light shadows where enabled).
  Zone fog on TR3, CL3, AL2 / AL22 and CL1 (first guesses from screenshots, 2026-12-10 / 11); TR3 T's haze colour is set dark to hide the edge at its skyline
  treeline (section 3.5), to be judged in the game.
  Sun haze (CL3 T, 2026-12-28): not shadowed, so it also glows in front of a cliff that hides the sun, and no shafts; far hills near the sun
  come out about as bright as the sky behind them, their outline nearly lost; it softens the sun's glitter on the sea. GPU cost not measured.
  Haze colour is one colour per track (the horizon's mean at the skyline): a picture whose skyline changes a lot
  along its width (TR4 dark mountains / grey clouds) can show a slight edge in places.
- **Pool light shadows are car-only:** lamps light through walls within their range (the track casts no lamp
  shadow); props, other cars and the track do not shadow lamp light. The car's lamp shadow and the sun's car shadow add
  up (by day both show; the sun's is the darker one). The rear-view mirror (a SubViewport) draws them with its own
  positional atlas (Godot's default 2048, coarser); the reflection probe does not see the car at all. Look, bias and FPS not checked
  in the game yet (2026-12-05: 3 screenshots; with 8 / 16 shadows one more, TR4 tubes). More than 20 shadows would not
  fit the atlas (quadrants 2 / 2 / 3 / 3); FPS with 16 not measured.
- **Pool limit at long light distances:** "Light distance" above about 1.4 (210 m full energy) on CY3 puts more lamps
  within the full-energy distance than `POOL_SIZE` (96) holds: the nearest keep their light, the farthest go dark
  (no popping, the pool fades). Other tracks fit up to 2.0.
- **Lamps outside tunnels at 0.4:** tunnel classes without `outside` burn at `OUTSIDE_GAIN` when the camera is outside
  a counted tunnel; TR4's arch 88-91 is too short to count, so its lamps never reach full energy. The car's lamp glints
  outside follow the same factor.
- **Variants:** T and R are selectable (1.7); M (mirror) is not (TODO.md). The T light (presets, sun per track, haze
  colours) is an untuned starting point; only TR6's lamp colour has a per-variant override, the other lamp colours in
  `data/lights/` are the standard textures' (the T textures hardly change the other lamps).
- **Night mode:** none. TR4 is a night track but the sun still casts clear shadows. Workaround today: Shadow contrast
  -1 (TODO.md "Night mode per track").
- **Traffic lights** (1.8 "Traffic", 2026-12-14, to be checked in the game): only the nearest cars light the road, their
  beams light no cars (the player's car gets no light from traffic behind it); indicators light nothing.
- **Car lights** (1.8, 2026-12-06, to be checked in the game): every opponent has its own spots, beam shadows only
  near the camera. Glare and fog cones (2026-12-13, to be checked in the game, in motion): the glare's smallest size
  is in pixels, so a far car's point looks the same at any resolution step and grows relative to the car as it
  recedes; its occlusion reads the depth at the lens only (a few taps), so a thin post in front of a far lamp can
  flicker it, and smoke / particles (no depth) never hide it; the glare draws without a depth test, over every
  transparent thing in front of the lamp. The fog cones use one haze density for every car (at the camera: in a fog
  zone's ramp an opponent far ahead gets the camera's value; their LOD fades them out from 60 m anyway), and they do
  not see the volumetric fog's froxels (TR3 has both: the spots' own `HEAD_VOL_FOG` scattering adds a little). The
  cone is a fixed shaft (no shadows inside it, it goes through a car or a wall right in front of the lamps, softened
  only where it meets the depth buffer). In the cockpit view the own cones remain a faint hint (no glare). Prop shadows in the beams are verified by
  `verify/car_lights.gd` but hardly visible in the screenshots (few one-plane bitmaps stand close to TR4's road).
  Signs and cars in the beam light up brightly (physical, about 10 × the road); track faces (barriers, banks) are
  held at 3 × the road and a soft knee (`HEAD_WHITE`), both not physical, on purpose (1.8). The knee also flattens
  bright track paint a little (white lines read light grey rather than white when only the headlights light them).
  Auto leaves a roof passed in less than "Headlights on delay" (default 0.5 s) dark.
  Lamp positions of pop-up cars are stand-ins (bumper / nose lamps); MRX7, TRAFFC and TSUPRA use hand-picked areas.
  Tunnels without painted lamps are dark on purpose and now get the headlights.
- **Sprites that only glow, no light:** TR4's cowgirl (43 m from the road), neon wheel / light arch (66 ... 108 m),
  cyan neon strips d23 (behind the arch roof or 31 m and more away) and three d44 strips (41 ... 83 m), the obelisks on
  top of the embankment (terrain in between). No light and no glow: TR4's white / red blinkers (31 ... 107 m, behind
  the terrain), the lit facade at the tunnel (behind the tunnel wall). GRAPHICS.md "Signs and flashers (TR4)".
- **Missing light sources:** AL1's locomotive headlight (steam, skipped; TODO.md "Light sources at street lamps").
  TR4's Pawn Brokers shops have no pool light (behind the embankment, 30 ... 41 m from the road: glow only); the
  furnace, ladle, antenna, TR1's fuel pumps and CL3's lighthouse only glow (GRAPHICS.md "Foundry, chevrons, LED sign
  and other glowing props"). CL3's lighthouse is static and unlit in the game (no beam); Reloaded keeps a faint lantern glow and adds a rotating
  beam of its own (1.10 "Lighthouse beam").
- **Untuned:** `LIGHT_SCENE` TR3 / TR4 are guesses; class energies, gains, emissive strengths, `size` / `radiance`,
  `LIGHT_MIN_ALPHA`, `TUNNEL_LOOK`, `COAT_*` wait for in-game tuning (TODO.md).
- **Sun direction** is per scene (`sun_rot`); the standard tracks use the default (-50, 30, 0) except TR3 and TR5
  (their horizon shows the sun, 3.6); the T variants have their own (estimated from the horizon, 3.6). Where a sun is
  painted the light stands on it in the chase view; in the cockpit the picture's sun is lower (1.1.2), the glare follows
  the picture, shadows and glint the light.
- **Car faces away from the sun** get the ambient only (40 %), darker than the game's unlit car (TODO.md "Car materials").
- **Low sun** (1.5.1): roads banked away from a 6° sun get no sun (no shadow possible there); the low-sun floor
  makes sun-facing faces and the coat glint brighter and overcast T scenes less flat; the floor value 0.45 is the
  author's to tune (one screenshot set, 2026-12-05).

## 5. Cookbook

**Lamps stronger on the road (all of them, quick test):** "Light strength" slider or `--lightstrength=1.5`. This
also brightens their reflection on the car.

**Lamps stronger on the road, one kind, bake it in:** raise the class `energy` (surfaces only, the car's lamp
reflection stays as it is) and / or lower `attenuation` (reaches farther) and raise `range` (the pool must reach the
road: if the lamp is high or far to the side, range ≥ distance lamp -> road + some metres). For tunnel classes that
look too dim outside a tunnel, set `"outside": 1.0` or raise `OUTSIDE_GAIN`.

**Lamps stronger on one track only:** the file's `"gain"` in `data/lights/<kind>_<T>.json` (scales surfaces AND the car
reflection). Day tracks use 0.5, night tracks 1.0.

**Lamp reflection on the car brighter / bigger:** class `radiance` (brightness) and `size` (disc radius); softer
glare: `LIGHT_MIN_ALPHA`; overall: "Lamp reflections" (`LAMP_REFLECT`, the owner's limit: not brighter, 1.4). More lamps reflected: `CarMesh.LIGHT_MAX` (also sizes
the GLSL arrays).

**Painted lamps glow more / less:** `strength` in `data/lights/emissive_<T>.json` (mainly visible in the car's
reflection), `threshold` lo down to include more texels; check with `--glowview`. All at once: "Light glow" / `--glow=<k>`.

**Darker shadows, sunlit ground unchanged:** "Shadow contrast" > 0 (`--shadowcontrast=0.5`); per track: `"contrast"` in
`LIGHT_SCENE`. Stronger effect per step: `SHADOW_CONTRAST_MAX_REDUCTION`.

**Weaker / misty shadows:** "Shadow contrast" < 0 plus a larger softness; darker overall without harsh shadows:
"Brightness" < 1 with a negative contrast (TR3 idea: brightness 0.6, contrast -0.5).

**Whole track darker or brighter:** "Brightness" (keeps the contrast) or "Ambient" (changes contrast too). Per track:
`LIGHT_SCENE` `"brightness"` / `"ambient"`.

**Bake slider values into a track:** read the panel labels, then `LIGHT_SCENE["<T>"] = {"ambient": a, "sun": s,
"brightness": b, "contrast": c}` (sliders multiply / add on top, so reset them to 1 / 1 / 0 afterwards). Run
`verify/shadow_contrast.gd` (it iterates the listed tracks).

**Tunnel look (darker / brighter tunnel):** the tunnel itself is the sun's roof shadow (ambient only), so ambient /
brightness change it with the whole track. Lamp pools: tunnel class `energy` / `range` / `attenuation`. Painted lamps:
emissive `strength`. The car in a tunnel: `TUNNEL_LOOK` `wall` (reflected wall brightness) and `shade`. Which
tunnels count: `TUNNEL_SHORT_M` / `TUNNEL_LONG_M`.

**Lights popping or lamps ahead missing:** `POOL_SIZE` up (check `max_near` / `max_wanted` printed by
`verify/track_lights.gd`), "Light distance" / `FADE_NEAR` / `FADE_FAR` closer (lamps fade out earlier, fewer in reach),
`FADE_TIME` longer.

**Lamps visibly light up in the distance (low ambient):** "Light distance" up (`--lightdistance=1.4` or `=210`);
bake it into `FADE_NEAR` / `FADE_FAR` and re-measure the pool peaks (section 3.4) with `verify/track_lights.gd`.

**Add a new light source:** a group in an existing kind's file (or a new `data/lights/<kind>_<T>.json` plus the kind in
`KINDS`), a class in `CLASSES` with all fields including `size` and `radiance` (else the reflection is 0), measured
positions (GRAPHICS.md describes how each kind was measured), a check in `verify/track_lights.gd`, a row in sections
3.2 / 3.3 here. Blinking / running / colour-cycling sprites: an `"anim"` with `frame_gain` (0 = off) and optionally
`frame_rgb`; a running light = one group per spot position, each on in its frame (TR4 neon strips). Make the sprite
glow too: a `"sprites"` entry in `data/lights/emissive_<T>.json` (`"descr"` for an animated description, `"material"` = the
glb material name for a static bitmap or a 3D model's texture; preview the mask on the exported texture first).

**Softer / harder sun shadows:** "Soft shadows" and its softness slider (`--softness`, `--hardshadows`); default
`SUN_SOFT_DEFAULT_K`.

**Car shadows from the lamps stronger / weaker / off:** "Light shadow opacity" (`--lightshadowopacity=<f>`);
how many lamps: "Car shadows from lights" (`--lightshadows=<n>`, 0 = off); only the close / strong ones: "Light shadow
threshold" up (`--lightshadowmin=<f>`). Shadows swap too often: `SHADOW_HYST` up;
shadow detached from the tyres: `SHADOW_NORMAL_BIAS` / `SHADOW_BIAS` down; acne on the car: up. Sharper: atlas size.

**Bloom stronger / weaker / off:** "Bloom" slider (`--bloom=<k>`, 0 = off); per track: `"bloom"` in `LIGHT_SCENE`;
bigger halo: weight on the higher `GLOW_LEVELS`; far lights without halo: "Far glow" up (`--farglow=<k>`), then the
higher levels; day scenes start to bloom: raise `GLOW_HDR_THRESHOLD` (check the
pixel difference bloom 1 vs 0 on a day track). A lamp that should bloom more without lighting more: its emissive
`strength`.

**Haze glowing towards a low sun:** `"sun_haze"` in the scene's entry (1.6), tuned with "Sun haze" (`--sunhaze=<k>`): first the density
(`"haze"`), then `energy`; the hills must not turn paler than the sky behind them.
**More / less haze:** "Haze" slider (`--haze=<k>`, 0 = off); per track: `"haze"` in `LIGHT_SCENE` (density per m:
opacity at d = 1 - exp(-haze × d)). An edge between the fogged scenery and the horizon picture: set `"haze_color"`
to the picture's colour where the scenery meets it (the sampled colours are in section 3.5), or change
`HAZE_SAMPLE_ABOVE` / `_BELOW`. Misty TR3: haze plus "Brightness" < 1 and "Shadow contrast" < 0.
Fog that changes along the track (a misty valley, a clear summit): `"fog_zones"` in the track's `LIGHT_SCENE` entry
(section 1.6 "Zone fog"): find the segments with the debug text (F3, "Segment n/count") or the road heights in
`gamedata/tracks/<T>/<T>_road.json`, give each zone a `haze` and a `fade` long enough not to notice (30 ... 40 segments), run
`verify/fog_zones.gd`, screenshot inside each zone and on a fade.

**Headlights brighter / farther / softer:** "Headlight strength" / "Headlight range" (`--headlightstrength=1.5`,
`--headlightrange=90`); bake it: `HEAD_ROAD`, `HEAD_RANGE` (white lines are held by the knee `HEAD_WHITE`; banks and
barriers by `HEAD_CAP`); a longer bright stretch: `FAR` / `FAR_K`; wider: `SPREAD_DEG`
/ `SPREAD_WIDE`; a softer cut-off: `CUT_SOFT_DEG`. Headlights on a track by day: `"dark": true` in its `LIGHT_SCENE`
entry (or "Headlights" On). Tail / brake lights: "Tail light glow" / "Brake light glow" (`--tailglow`, `--brakeglow`),
bake `TAIL_GLOW` / `BRAKE_GLOW` (keep tail between 1.3 and the brake value) and `REAR_TAIL` / `REAR_BRAKE`. A car's lamp
in the wrong place: a hand rule in its `front.rule` in `data/lights/cars.json` (class, texture, rect or uv, 1.8), then
`verify/car_lights.gd -- --write`. Auto switching too eagerly / too late in
tunnels: "Headlights on delay" / "Headlights off delay" (`--headlightondelay=1.0`, `--headlightoffdelay=2.0`, 0 ... 3 s);
bake it: `HEAD_AUTO_ON_S` / `HEAD_AUTO_OFF_S`.

**Headlight glare / beams in fog:** "Headlight glare" (`--headlightglare=<k>`: glare and lens together) and "Beam in
fog" (`--beamfog=<k>`); bake them: `GLARE_CORE` (how much blooms) / `GLARE_HALO` (the soft fringe), `BEAM_FOG`. A
glare that covers the front of the car: `GLARE_CORE_R` smaller (the saturated disc is about 1.3 × it); far cars too
faint or too big: `GLARE_CORE_PX` / `GLARE_HALO_PX` / `GLARE_FAR_MIN`; glare hidden at an angle by the own housing:
`GLARE_OCC_TOL` up. A cone too long or too hard: `BEAM_FALL` up, `BEAM_LEN` / `BEAM_R1`; too strong in the chase view:
`BEAM_BACK` down; too bright when the camera stands in it (look back): `BEAM_NEAR`; visible in light haze already:
`BEAM_FOG_REF` up or `BEAM_FOG_POW` up. Check: look back on TR4 (`--track=TR4 --seg=200 --stand --lookback
--headlights=on`), the TR3 valley from the side (`--track=TR3 --seg=900 --stand --headlights=on --cam=4 --pan=110`)
and the same spot in the chase view, `verify/car_lights.gd` section 3c.

**Compare with and without:** `--nolights` (no pool lights, no lamp reflections), `--glow=0` (no emission),
`--nocarmat` (unlit car), `--noscenery` (no probe), `--reflect=0`, `--lightshadows=0` (no car shadows from lamps),
`--bloom=0`, `--haze=0`, `--farglow=0` (far lights averaged as before); screenshots with `--track=<T> --seg=<n> --cam=<m>
--stand --shot=<png> --nopanel` (README / docs/SETUP.md).

## 6. Checklist for every light change

- [ ] This file updated in the same commit: the knob's row (section 2), the per-track tables (section 3), limits
      (section 4) if one was solved or found.
- [ ] Code comments next to the constant say the same as this file (value, range, default).
- [ ] GRAPHICS.md only if the research / reasoning changed (no duplicated tables beyond what is there).
- [ ] TODO.md item ticked or updated.
- [ ] Check: `verify/track_lights.gd -- --track=<T>` for pool / class / data changes, `verify/shadow_contrast.gd` for
      scene light changes, `verify/day_light.gd` for `DAY_SCENE` (1.1.3), `verify/variants.gd -- --track=<T>` for variant / material changes, `verify/horizon.gd`
      for horizon changes, `verify/car_materials.gd` for car shader changes, `verify/tunnel_light.gd` for tunnel
      amount changes, `verify/car_lights.gd` (and `-- --track=TR4`) for car light changes; `--glowview` for emissive entries; bloom / haze changes: screenshot pair with `--bloom=0` /
      `--haze=0` and the pixel difference on a day track; `verify/fog_zones.gd` for haze / fog zone changes.
- [ ] Post extras (post_fx.gd, 1.11 / 2.8): screenshot pair with the switch (`--nomsaa`, `--nossao`, `--noexposure`,
      `--nograde`, `--look=classic`); `verify/variants.gd -- --track=<T>` after a change to the track shader's alpha to coverage.
