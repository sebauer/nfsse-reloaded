## NFSSE Reloaded: drive a PBS car on a flat test ground or on a track of the game and tune its
## values live.
## Cars are read from res://cars/*.json (made by `python3 toolkit/nfsse/pbs.py export <CARSPECS dir> cars`).
## Tracks are read from res://tracks/<T>/: <T>_road.json (the virtual road for the physics, made by
## `python3 toolkit/nfsse/tri.py export`), <T>.glb (the visual model, optional) and <T>_horizon.png/.json (the
## game's horizon, optional, made by `python3 toolkit/nfsse/fam.py horizon`). See docs/PORT_STATUS.md "Tracks".
extends Node3D

const CAR_DIR := "res://cars"
const TRACK_DIR := "res://tracks"
const FLAT_NAME := "Test ground"

var car := CarModel.new()
var car_files: Array[String] = []
var body: Node3D
var car_mesh: CarMesh     # the game's 3D model of the car (null: box placeholder)
var cam: Camera3D
var hud: Label
var status: Label
var sliders := {}            # param -> HSlider
var car_select: OptionButton
var skid_mm: MultiMeshInstance3D
var skid_i := 0
var skid_live := {}          # wheel key -> [instance index, start point]: the strip that follows the drawn tyre
var accum := 0.0
var shot_frames := -1        # --shot=<path>: save a screenshot after a few seconds of driving
var shot_seg := -1           # --seg=<n>: start on segment n of the track (with --shot: short straight run)
var shot_stand := false      # --stand: with --seg and --shot, no throttle (the car stands still)
var shot_speed := 0.0        # --speed=<km/h>: with --seg, start at this speed (m/s here)
var shot_steer := 0.0       # --steer=<-1..1>: with --seg and --shot, hold the steering (1 = left key)
var shot_brake := false      # --brake: with --seg and --shot, full brake from the start (no throttle), shot below 50 km/h
var shot_air := 0            # --shotair=<n>: with --shot, shoot after n ticks in the air; -1 = right after a landing
var fps_acc := Vector2.ZERO   # --print-fps (with --shot; vsync off): frame time sum, frames
var shot_at := -1            # --shotframe=<n>: with --seg and --shot, shoot at drawn frame n (default 120)
var shot_release := -1       # --release=<n>: with --brake, release the brake below 50 km/h and shoot n frames later
var shot_released := -1      # the frame of that release
var flat_root: Node3D        # the flat test ground and its layout
var track_root: Node3D       # the loaded track: glb model and debug lines (null on the test ground)
var road_lines: MeshInstance3D
var road: TrackRoad          # null = test ground
var prop_meshes := {}        # prop index -> Array of the glb's prop_<i> / prop_<i>_2 nodes (bitmaps only)
var prop_rest := {}          # such a node -> its standing global transform
var prop_drawn := PackedByteArray()   # road.knocked as last drawn
var prop_anim: Array[Dictionary] = []  # animated prop descriptions of the track (_collect_prop_anim)
var animated_props := true    # game panel "Animated props" (--staticprops: off = the glb's first frame, as before)
var track_names: Array[String] = []
var track_select: OptionButton
var variant := ""             # texture variant of the track: "" = standard (the glb's 001 textures), "T", "R" (_apply_variant)
var variant_select: OptionButton   # "Variant" selector beside the track selector (--variant=T|R)
var variant_codes: Array[String] = []   # its items' codes for the current track
var variant_tex := {}         # "<T>/<V>" -> {glb material name: ImageTexture} of the loaded variant (_variant_textures)
var show_road := false
var body_up := Vector3.UP    # smoothed road normal under the car
var env: Environment
var sky_flat: Sky            # procedural sky of the test ground
var sky_horizon: Sky         # the game's horizon as a panorama (HORIZON_SHADER), built on first use
var snd: CarSound            # the car's sounds from the game's sound banks (silent without the export)
var cockpit: Cockpit         # the dashboard overlay of the cockpit view (camera mode 0)
var game_hud: GameHud        # the game's race HUD (bar, tachometer, map) over the 3D view and the dashboard
var mirror_vp: SubViewport   # rear-view mirror of the cockpit view
var mirror_cam: Camera3D
var ui_panel: PanelContainer # the game settings panel on the right (F1 hides it, e.g. to see the cockpit's mirror)
var phys_panel: PanelContainer   # the car's physics panel (PBS sliders, export), beside it; F2 / --physics, closed by default
var sound_view := 0          # 0 = sound follows the view (cockpit sound in modes 0 and 1), 1 = always cockpit, 2 = always outside
var race_end := RaceEnd.new()  # the game's take-over before the start area / past the finish of an open road
							   # (only with the race simulation on), and the reset after leaving the road (always)
var race_check: CheckBox       # "Race simulation" (--race): the game's race logic, default off (_set_race_sim)
var race_start := RaceStart.new()  # race clock, start countdown and lights, start camera (race simulation only)
var sun: DirectionalLight3D
var sun_soft_angle := 0.0    # the panel's sun angle in degrees (0 = soft shadows off); _sun_softness applies it
var mirror_env: Environment  # the mirror's own background in tunnels (TrackModes.mirror_fill), else null
var track_lights: TrackLights  # Reloaded: lights at the lamps painted into the tunnels (track_lights.gd)
var car_lights: CarLights      # Reloaded: the car's headlights, tail and brake lights (car_lights.gd)
var scene_dark := false        # LIGHT_SCENE "dark" of the loaded track and variant (headlights on in Auto)
var ambient_k := 1.0                   # game panel "Ambient" (--ambient=<k>): × the track's LIGHT_SCENE ambient
var ambient_label: Label               # its label (shows the resulting ambient energy for the track)
var brightness_k := 1.0                # game panel "Brightness" (--brightness=<k>, BRIGHTNESS_K_MIN ... _MAX): × the track's
									   # LIGHT_SCENE brightness, scales sun and ambient together
var brightness_label: Label            # its label (shows the resulting ambient and sun energy, before the contrast)
var shadow_contrast := 0.0             # game panel "Shadow contrast" (--shadowcontrast=<c>, -1 ... 1): + the track's LIGHT_SCENE
									   # contrast (SHADOW_CONTRAST_MAX_REDUCTION, SHADOW_FLATTEN_MAX)
var contrast_label: Label              # its label (shows the final ambient and sun energy)
var shadow_min := SHADOW_MIN_DEFAULT   # game panel "Low-sun shadow" (--shadowmin=<d>, 0 ... SHADOW_MIN_MAX): shadow_floor
var shadow_min_label: Label
var sun_elev_cli := NAN                # --sunelev=<deg> (SUN_ELEV_MIN ... _MAX): replaces the scene's sun elevation, every track
var sun_heading_cli := NAN             # --sunheading=<deg> (0 ... 359): replaces the scene's sun heading, every track
var sun_elev_set := NAN                # game panel "Sun elevation" in degrees (NAN = the scene's sun_rot); back to
var sun_heading_set := NAN             # sun_*_cli on every track / variant change (_reset_sun); "Sun heading" likewise
var sun_elev_slider: HSlider
var sun_heading_slider: HSlider
var sun_elev_label: Label
var sun_heading_label: Label
var sun_shadow_rot := Vector3.ZERO     # the sun rotation the props' sun-facing shadow copies are turned to
var bloom_k := 1.0                     # game panel "Bloom" (--bloom=<k>, 0 ... BLOOM_K_MAX): × the track's bloom
var bloom_label: Label
var haze_k := 1.0                      # game panel "Haze" (--haze=<k>, 0 ... HAZE_K_MAX): × the track's haze density
var haze_label: Label
var haze_auto_color := Color(0.7, 0.75, 0.8)   # mean colour of the horizon picture at its skyline (_set_horizon)
var horizon_mirror_mode := "auto"      # game panel "Horizon mirror" (--horizonmirror=auto|on|off, HORIZON_MIRROR)
var horizon_key := ""                  # "<T>" or "<T>/<V>" of the horizon shown (_set_horizon)
var horizon_json_mirror := false       # its <T>_horizon.json "mirror" flag
var glow_gain := 1.0                   # game panel "Light glow" (--glow=<k>, 0 ... 2): × the emission of painted lights
var far_glow := FAR_GLOW_DEFAULT       # game panel "Far glow" (--farglow=<k>, 0 ... FAR_GLOW_MAX): peak mips of the emission
var far_glow_texs: Array[ImageTexture] = []   # the glowing sprites' emission textures (mean / peak chains as meta)
var render_scale := 1.0                # game panel "Render scale" (--renderscale=<f>, 0.5 ... 1): 3D resolution × f
var glow_view := false                 # --glowview: the emissive mask in magenta (debug)
var emissive_mats: Array[ShaderMaterial] = []   # the current track's emissive materials (_track_materials)
var sprite_emit_mats: Array = []      # [BaseMaterial3D, strength] of the glowing animated sprites (_collect_prop_anim)

## How the game maps its horizon picture (toolkit/docs/EXE.md "Horizon"; read from the code, not compared in game).
## Horizontally the picture is a cylinder panorama: image x = heading × 1280 px / full turn (EXE 0x4a8f0,
## column table 0x49a78), heading 0 = TRI +z, growing towards TRI +x; the picture repeats after its width.
## The width-per-turn value comes from <T>_horizon.json (span_deg); this is the fallback without the JSON.
const HORIZON_PX_PER_TURN := 1280.0
## Vertically the game does not project: it draws the rows flat on the screen, HORIZON_ROW_SCALE screen
## rows per image row at 640x480 (EXE 0x14191), with the shape's centre row on the projected horizon line.
## The angle of a row therefore depends on the game's field of view: the chase views use view object 1
## (data 0xe8e08, 96 degrees across the 640 px width, square pixels; the cockpit uses 85, data 0xe8de8).
## Static reading, see toolkit/docs/EXE.md "Camera". The panorama uses rows = tan(elevation) × f / scale.
const HORIZON_GAME_FOV_DEG := 96.0        # = GAME_CAM_FOV_DEG; per view: _set_horizon_scale
const HORIZON_GAME_WIDTH := 640.0
const HORIZON_ROW_SCALE := 2.0
## Fallback for the row on the true horizon if <T>_horizon.json is missing (fraction of the height).
const HORIZON_ROW_FALLBACK := 0.8
## Circuits (tr1 ... tr7, horizon table +0x38 = 1) draw the picture on a 3D ring (EXE 0x4ace8) and ignore the
## shape's centre row: each ring quad (image rows 1 ... h-2, uv built at 0x4a741) is stretched in screen space
## from the projected ring line − (hi − lo) to + (hi + lo) rows of 480 (0x4ae07 ... 0x4b067, turned by the
## camera roll), lo = table +0x3c, hi = table +0x40 (112 for all). So the picture always covers 2 × hi = 224
## screen rows whatever its height, and the ring line (on the horizon) falls on image row
## 1 + (h − 3) × (hi − lo) / (2 hi). The JSON's horizon_row (the shape's y centre) is wrong there: 0 on TR6/TR7
## (picture entirely below the horizon, hidden by the ground), 222 of 250 on TR3 (far too high).
## <T>_horizon.json may carry ring_lo / ring_hi itself; else these values from the EXE table (data 0xec5dc) apply.
const HORIZON_RING_LO := {"TR1": -60, "TR2": -80, "TR3": -20, "TR4": -100, "TR5": -50, "TR6": -20, "TR7": -50}
const HORIZON_RING_HI := 112
## Mirrored horizons (Reloaded override, on top of <T>_horizon.json "mirror"; the JSON's flag comes from the EXE's
## per-track table, true for TR3, TR5, TR7 only). Key "<T>" or "<T>/<V>" like LIGHT_SCENE. The T pictures of CL3, TR1
## and TR2 have HALF a sun cut exactly at the left edge (x = 0): drawn plainly, half a disc sits at the seam
## (heading 0 and 180); mirrored, the two halves meet as one whole sun at heading 0. They were clearly made to be
## mirrored, but the game's mechanism for these T pictures is not found in the EXE yet (toolkit docs/EXE.md "Horizon",
## the T variant does not pick another table entry), so this is an override. TR6 T (no half sun, the sunset glow
## behind the buttes in the middle): mirrored by Sebastian's decision (2026-12-05), so its plain seams at heading 0
## and 180 (dark left edge against the brighter right edge) close; the glow keeps its place in the first half. Panel "Horizon mirror" Auto / On / Off
## (--horizonmirror=auto|on|off): Auto = JSON flag, then this table; On / Off force it for the horizon shown.
const HORIZON_MIRROR := {"CL3/T": true, "TR1/T": true, "TR2/T": true, "TR6/T": true}
const HORIZON_MIRROR_MODES := ["auto", "on", "off"]

## Light. The game draws its textures unlit at full brightness; Reloaded keeps a sun with shadows but
## balances it so that a lit, level surface shows about the texture's own colour: sun energy × sin(elevation)
## + ambient ≈ 1 (Godot's directional light gives albedo × energy × N·L). Shadows keep the ambient part.
## Neutral linear tonemapping (exposure 1): no filmic/AgX desaturation, and the sky (the game's horizon
## picture) passes through unchanged, like the track. Fixed ambient colour instead of the sky, so that a
## horizon picture (a sunset, for example) does not tint the track model.
## Default sun direction (rotation of the DirectionalLight3D in degrees: x = -elevation, y = yaw = -heading of the
## sun, heading as the horizon picture: image x / width × span_deg). A LIGHT_SCENE entry can set its own "sun_rot".
const SUN_ROTATION_DEG := Vector3(-50, 30, 0)
## Range of the panel's "Sun elevation" slider and --sunelev (degrees); "Sun heading" / --sunheading is 0 ... 359.
const SUN_ELEV_MIN := 2.0
const SUN_ELEV_MAX := 85.0
const SUN_ENERGY := 0.8
const AMBIENT_COLOR := Color(1, 1, 1)
const AMBIENT_ENERGY := 0.4
## Light scene per track (Reloaded): factors on AMBIENT_ENERGY and SUN_ENERGY; a track not listed (and the test
## ground) uses 1.0 for both. Texture variants (Variant selector, --variant=T|R, _apply_variant): the entry of
## "<T>/<V>" is laid over the one of "<T>" field by field (light_scene), after its "preset" (LIGHT_PRESETS) if it names
## one; a variant without an entry (all R) uses the track's. Optional fields for every entry: "sun_rot" (Vector3, the
## sun's rotation in degrees, default SUN_ROTATION_DEG), "sun_color" (default white), "ambient_color" (default
## AMBIENT_COLOR). The game panel's "Ambient" slider (ambient_k, --ambient=<k>, 0 ... 1.5, default 1)
## multiplies the ambient on top (_apply_light_scene). Optional fields per track (contrast: the overcast preset, TR1 and
## TR2 T; brightness: the evening preset):
## "brightness" (default 1.0; × the "Brightness" slider, scales sun and ambient together) and "contrast" (default 0.0;
## + the "Shadow contrast" slider, the sum clamped to -1 ... 1). Order: scene_light (ambient, sun, "Ambient") ->
## × brightness (both) -> contrast_light. Everything lit by the scene follows: the track, props and car
## (their materials use the environment's ambient), the "Reflect scenery" probe (rendered with it), the mirror's
## tunnel environment (_update_mirror copies it), the coat's sun glint (_car_sun). The sky shader does not use it.
## TR3 and TR4: UNTUNED starting guesses (the author found the ambient too high there); find the values in the game
## with the "Ambient" slider, then bake them in here. TR1 is right as it is.
## Optional fields for bloom and haze (see GLOW_* and HAZE_* below): "bloom" (× GLOW_INTENSITY, default
## BLOOM_TRACK_DEFAULT), "haze" (fog density per m, default HAZE_DEFAULT), "haze_color" (Color, default: sampled
## from the horizon picture).
## "dark": true (Reloaded, car_lights.gd): a dark scene, the car's headlights and tail lights are on in "Headlights"
## Auto. Set on the night / dusk / stormy tracks TR3, TR4, TR7 and on every T variant (evening / overcast); elsewhere
## they come on in tunnels only (by the car's tunnel amount). A variant entry inherits the track's (light_scene).
## "head" (Reloaded, car_lights.gd, default 1.0): × the headlight beams and lens glow in this scene (with "Headlight
## strength"), not the tail / brake glow. 0.5 on every T variant (dusk / overcast: full beams killed the mood; the
## author, 2026-12-06); the night tracks TR3, TR4, TR7 keep 1.
## Haze 0 where the horizon picture's skyline is a dark ground band (forest, lake, dark hills: the haze would only
## darken the distance): AL1, AL2, AL22, AL3, CY1, TR2. TR4: the skyline is the black mountain silhouette, the haze
## gets a dark blue-grey of its own (the night clouds) instead.
const LIGHT_SCENE := {
	"AL1": {"haze": 0.0}, "AL2": {"haze": 0.0}, "AL22": {"haze": 0.0}, "AL3": {"haze": 0.0},
	"CY1": {"haze": 0.0}, "TR2": {"haze": 0.0},
	"TR3": {"ambient": 0.75, "sun": 1.0, "haze": 0.004, "dark": true,      # light guess, untuned; misty ("enchanted")
		"sun_rot": Vector3(-50, -180, 0)},   # sun rays at the picture's right edge (mirrored: heading 180)
	"TR5": {"sun_rot": Vector3(-35, 0, 0)},  # the sun disc at x = 0 (mirrored: whole at heading 0, drawn at 22°); 35° = compromise between the drawn sun and brightness
	"TR4": {"ambient": 0.6, "sun": 1.0, "haze": 0.0025, "haze_color": Color(0.11, 0.12, 0.15), "dark": true},   # light guess, untuned; night city haze
	"TR7": {"dark": true},
	# T variants (docs/LIGHTING.md "Variants"): sun_rot from the brightest / warmest spot of the variant's horizon
	# picture (heading = its x, elevation = its height above the skyline, clamped to 6 ... 20°), sun_color from that
	# spot where it is clearly coloured (else the preset's); haze_color set where the skyline sample is off (dark
	# rock or a bright glare line: guessed). UNTUNED starting points, not compared with the game. CL3, TR1, TR2: the
	# half sun at x = 0 becomes one whole sun at heading 0 with the mirror (HORIZON_MIRROR), so heading 0 exactly;
	# CL2: the centre of the glow at the sea line (x 90 ... 210), not its left end (was 27°).
	"AL1/T": {"preset": "evening", "dark": true, "head": 0.5, "sun_rot": Vector3(-20, -169, 0), "sun_color": Color(1.0, 0.97, 0.77)},
	"AL2/T": {"preset": "evening", "dark": true, "head": 0.5, "sun_rot": Vector3(-20, -93, 0), "sun_color": Color(1.0, 0.98, 0.6)},
	"AL22/T": {"preset": "evening", "dark": true, "head": 0.5, "sun_rot": Vector3(-20, -93, 0), "sun_color": Color(1.0, 0.98, 0.6)},
	"AL3/T": {"preset": "evening", "dark": true, "head": 0.5, "sun_rot": Vector3(-13, -100, 0), "sun_color": Color(1.0, 0.67, 0.48)},
	"CL1/T": {"preset": "evening", "dark": true, "head": 0.5, "sun_rot": Vector3(-18, -65, 0), "sun_color": Color(1.0, 0.99, 0.6),
		"haze_color": Color(0.62, 0.42, 0.38)},
	"CL2/T": {"preset": "evening", "dark": true, "head": 0.5, "sun_rot": Vector3(-6, -44, 0), "haze_color": Color(0.6, 0.48, 0.38)},
	"CL3/T": {"preset": "evening", "dark": true, "head": 0.5, "sun_rot": Vector3(-6, 0, 0), "haze_color": Color(0.55, 0.4, 0.28)},
	"CY1/T": {"preset": "evening", "dark": true, "head": 0.5, "sun_rot": Vector3(-20, -153, 0), "sun_color": Color(1.0, 0.99, 0.73)},
	"CY2/T": {"preset": "evening", "dark": true, "head": 0.5, "sun_rot": Vector3(-20, -179, 0), "haze_color": Color(0.42, 0.36, 0.34)},
	"CY3/T": {"preset": "evening", "dark": true, "head": 0.5, "sun_rot": Vector3(-20, -3, 0)},
	# TR6: mirrored since 2026-12-05 (HORIZON_MIRROR); the glow lies mid-picture (x 123 ... 514, brightest around
	# x 448), so the first half is unchanged and the mirrored second half shows it at 234° instead of 306°: 126° kept.
	"TR6/T": {"preset": "evening", "dark": true, "head": 0.5, "sun_rot": Vector3(-6, -126, 0), "sun_color": Color(1.0, 0.84, 0.54),
		"haze_color": Color(0.5, 0.36, 0.3)},
	# TR1, TR2 T: the horizon shows a whole sun, so a soft shadow (still overcast: grey, cool, flat): more sun, less
	# ambient and contrast than the preset at the same level-ground L (12°: 0.751 vs the preset's 0.747); shadowed
	# ground 22 % darker instead of 7 % (since the low-sun floor SHADOW_MIN_DEFAULT: 41 %, same L).
	"TR1/T": {"preset": "overcast", "dark": true, "head": 0.5, "sun_rot": Vector3(-12, 0, 0), "haze_color": Color(0.45, 0.38, 0.32),
		"ambient": 1.42, "sun": 1.1, "contrast": -0.1},
	"TR2/T": {"preset": "overcast", "dark": true, "head": 0.5, "sun_rot": Vector3(-12, 0, 0), "ambient": 1.42, "sun": 1.1, "contrast": -0.1},
	"TR3/T": {"preset": "overcast", "dark": true, "head": 0.5, "sun_rot": Vector3(-6, -104, 0)},
	"TR7/T": {"preset": "overcast", "dark": true, "head": 0.5, "sun_rot": Vector3(-18, -133, 0), "shadow_min": 0.0},  # keeps the flat overcast look (the author)
}
## Shared presets of the variant entries (Reloaded, untuned). evening (sunsets: AL, CL, CY, TR6): a low warm sun,
## warm ambient, a bit darker (a level surface at 20° sun elevation ≈ 0.83, at 6° ≈ 0.55 instead of ≈ 1).
## overcast (TR1, TR2, TR3, TR7: grey or stormy skies): flat grey light, a weak sun (also a weak sun glint on the car,
## the sky shader draws no sun disc), shadows flattened.
const LIGHT_PRESETS := {
	"evening": {"ambient": 1.2, "sun": 1.6, "brightness": 0.9, "sun_color": Color(1.0, 0.8, 0.6),
		"ambient_color": Color(1.0, 0.87, 0.76)},
	"overcast": {"ambient": 1.7, "sun": 0.4, "contrast": -0.3, "sun_color": Color(0.9, 0.92, 0.95),
		"ambient_color": Color(0.93, 0.95, 1.0)},
}
const AMBIENT_K_MAX := 1.5
## Bloom (Reloaded, docs/LIGHTING.md "Bloom"): Godot's Environment glow, before the linear tonemapper. Only pixels
## brighter than GLOW_HDR_THRESHOLD feed the glow (Godot: × smoothstep(threshold, threshold + GLOW_HDR_SCALE, max(r, g, b))),
## so the sky (≤ 1, unlit picture), sunlit asphalt and white paint (L ≈ 1, steep sun-facing faces ≈ 1.2) stay out and
## only the HDR emissive lights (strength > 1: TR4 tubes and neon, flashers, TR7 foundry, tunnel lamps) and the car's
## sun glint halo. Additive blend, no glow_bloom (that would add the whole picture). Intensity = GLOW_INTENSITY ×
## LIGHT_SCENE "bloom" (BLOOM_TRACK_DEFAULT if not listed) × the panel's "Bloom" slider (--bloom=<k>, 0 = glow off).
const GLOW_HDR_THRESHOLD := 1.3
const GLOW_HDR_SCALE := 2.0
const GLOW_INTENSITY := 0.8
const GLOW_STRENGTH := 1.0
## Glow levels 1 ... 7 (small to wide halo). Levels 4 ... 6 carry weight so a light only a few pixels big (far
## obelisks / tubes, 100 ... 500 m) still gets a visible halo (until 2026-12-05: 0, 0.3, 1, 0.6, 0.4, 0, 0).
const GLOW_LEVELS := [0.0, 0.3, 1.0, 0.8, 0.6, 0.3, 0.0]
## Far glow (Reloaded, docs/LIGHTING.md "Far glow"): a thin painted light seen from afar is averaged with its dark
## surroundings by the texture's mipmaps, so its emission (and on the track textures even the mask: the averaged texel
## falls below the luminance threshold) drops below GLOW_HDR_THRESHOLD and it gets no halo. Every emissive texture also
## gets a "peak" mip chain (per-channel max of each 2 × 2 block instead of the mean, _peak_mips); the emission is
## mean + k × (peak − mean), k = the panel's "Far glow" (--farglow=<k>, 0 ... FAR_GLOW_MAX; 0 = the old look).
## Mip level 0 is the same in both chains, so a light whose texels are at least one pixel big is unchanged (track
## shader: the blend fades in from mip 0 to 1 by the texture derivatives; sprites: the composed chain's level 0).
const FAR_GLOW_DEFAULT := 1.0
const FAR_GLOW_MAX := 2.0
const BLOOM_TRACK_DEFAULT := 1.0
const BLOOM_K_MAX := 3.0
## Haze (Reloaded, docs/LIGHTING.md "Haze"): Godot's exponential depth fog (not volumetric), opacity
## 1 - exp(-density × distance). Density = LIGHT_SCENE "haze" (HAZE_DEFAULT if not listed; the test ground has none)
## × the panel's "Haze" slider (--haze=<k>, 0 = off). Colour = LIGHT_SCENE "haze_color" or, by default, the mean
## colour of the horizon picture's rows just above and at the skyline (_horizon_haze_color), so the far scenery
## blends into the picture with no edge. fog_sky_affect 0: the painted horizon is never fogged. No height fog,
## no sun scatter, no aerial perspective.
const HAZE_DEFAULT := 0.0006
const HAZE_K_MAX := 3.0
const HAZE_SAMPLE_ABOVE := 6       # horizon picture rows above the skyline row averaged for the haze colour
const HAZE_SAMPLE_BELOW := 2       # and below it
## Brightness (Reloaded, game panel "Brightness", --brightness=<k>, default 1): track brightness × k scales sun and
## ambient together, so the shadow contrast (their ratio) stays and a level sunlit surface L scales by the factor.
const BRIGHTNESS_K_MIN := 0.3
const BRIGHTNESS_K_MAX := 1.5
## Shadow contrast (Reloaded, game panel "Shadow contrast", --shadowcontrast=<c>, 0 ... 1, default 0 = the look
## above): on top of LIGHT_SCENE and the "Ambient" slider, takes ambient away and gives it to the sun so that a level,
## sunlit surface keeps exactly its brightness L = sun × sin(elevation) + ambient (shadows get darker, sunlit
## ground stays):  ambient' = ambient × (1 - SHADOW_CONTRAST_MAX_REDUCTION × c),  sun' = (L - ambient') / sin(elevation)
## (contrast_light; sin(elevation) at least SHADOW_CONTRAST_MIN_SIN). c = 1 on the default scene: ambient 0.08, sun
## 1.218 at 50°. Faces turned away from the sun (and the car's sides) get darker too, steeper sunlit faces brighter.
## Negative c (down to -1) flattens instead: light moves from the sun to the ambient at the same L,
## ambient' = ambient + SHADOW_FLATTEN_MAX × |c| × (L - ambient), sun' = (L - ambient') / sin(elevation); at c = -1 the
## ambient is 80 % of the way to L and the shadows are weak (a misty look). The effective c is the track's LIGHT_SCENE
## "contrast" + the slider, clamped to -1 ... 1.
## Low-sun shadow (Reloaded, game panel "Low-sun shadow", --shadowmin=<d>, 0 ... SHADOW_MIN_MAX, default
## SHADOW_MIN_DEFAULT; 0 = the old light): with L kept, the sun's part of a level sunlit surface is sun × sin(elevation)
## = L - ambient, so a low sun gives a faint shadow however the scene is set: TR1 T at 12° ambient 0.583 of L 0.751
## (shadow 22 % darker, 18 % measured with Godot's Burley diffuse against the sun), CL3 T at 6° 22 %, TR3 T 6° 4 %,
## against 60 % for the default sun at 50°. The floor makes the sun carry at least d of L on level ground:
##   ambient' = min(ambient, (1 - d) × L),  sun' = (L - ambient') / sin(elevation)   (shadow_floor; L unchanged)
## before the shadow contrast (so its slider and the LIGHT_SCENE "contrast" still flatten or deepen from there). Scenes
## already above d are unchanged bit-exact (the default light from 24° up, every non-variant track, the evening variants
## at 18 ... 20°); changed: TR1 / TR2 T, CL2 / CL3 / TR6 T, AL3 T, TR3 / TR7 T (docs/LIGHTING.md 1.5.1).
const SHADOW_MIN_DEFAULT := 0.45
const SHADOW_MIN_MAX := 0.8
const SHADOW_CONTRAST_MAX_REDUCTION := 0.8
const SHADOW_FLATTEN_MAX := 0.8
const SHADOW_CONTRAST_MIN_SIN := 0.05
## Tunnels (node modes 4, 7, 9, 12, 13, see track_modes.gd): the scene light is left alone: the sun's shadow of
## the tunnel roof darkens the road by itself (a tunnel is darker than the game's unlit drawing, on purpose). The
## earlier tunnel light (sun faded out, ambient lifted to the texture's own colour) is off (_tunnel_light); only
## the car's tunnel look (car_mesh.gd set_daylight) still follows the tunnel amount. Tunnels with lamps painted
## into their textures get real lights there (track_lights.gd, game panel "Tunnel lights", docs/GRAPHICS.md
## "Tunnel lights"); the car reflects the nearest of them (car_mesh.gd set_lights, LIGHT_GLSL).
## Sun shadow (Godot's defaults, bias 0.1 / normal bias 2.0 over 100 m in 4 splits, let the car's shadow
## start well away from the tyres: peter-panning). Small biases need sharp near splits; the car at the chase
## views is 3 ... 12 m from the camera and lies in the first two. Bias in m along the light, normal bias in
## shadow texels along the surface normal.
const SUN_SHADOW_BIAS := 0.02
const SUN_SHADOW_NORMAL_BIAS := 0.5
## Low sun (2026-12-05): the depth bias needed by a level receiver grows with cot(elevation) (over one shadow texel /
## filter radius its depth changes by texel / tan(elevation)), so the bias tuned at 50° let the lit road shadow itself
## at a low sun: at 12° (TR1 T) the blurred filter put about a quarter of the sunlit road into its own shadow (lit road
## 5.8 % darker with shadows on than off, measured), a third of the car shadow's contrast. The bias is scaled by
## cot(elevation) / cot(SUN_BIAS_REF_ELEV), at least 1 (50° and above: unchanged; 12°: × 5.6, 6°: × 11.3; _sun_bias).
## The normal bias needs no such factor (its offset covers the same filter radius at every elevation).
const SUN_BIAS_REF_ELEV := 50.0
## Shadow distance (game panel "Shadow distance", --shadowdist=<m>; SUN_SHADOW_DIST_MIN ... _MAX, default
## SUN_SHADOW_MAX_DISTANCE): at 80 m the shadow ended close enough that a rolling shadow edge ran ahead of the car
## along rock walls. The split ends (Godot: fractions of the distance) and the fade scale with the distance d so
## that d = SUN_SHADOW_REF_DISTANCE gives the old values exactly (splits 4.8 / 14.4 / 36 m, Godot's fade start 0.8):
##   split_i [m] = SUN_SHADOW_SPLITS_i × 80 × (d / 80) ^ SUN_SHADOW_SPLIT_EXP_i   (fraction = split_i / d)
##   fade start  = 1 - SUN_SHADOW_FADE_M / d            (the last 16 m fade out, as at 80 m)
## 110 m (earlier default, since 2026-12-05 500 m = the author's choice): splits 5.6 / 17.4 / 45.6 m, fade from 94 m; 350 m: 10 / 35 /
## 104 m, fade from 334 m; 500 m: 12 / 43 / 135 m. The near splits grow much slower than d (square root for the
## first); the doubled shadow atlas (project.godot, 8192) keeps the car's shadow as sharp.
const SUN_SHADOW_MAX_DISTANCE := 500.0
const SUN_SHADOW_DIST_MIN := 80.0
const SUN_SHADOW_DIST_MAX := 500.0
const SUN_SHADOW_REF_DISTANCE := 80.0
const SUN_SHADOW_SPLITS := Vector3(0.06, 0.18, 0.45)    # at 80 m: split ends × distance = 4.8, 14.4, 36 m
const SUN_SHADOW_SPLIT_EXP := Vector3(0.5, 0.6, 0.72)
const SUN_SHADOW_FADE_M := 16.0
const SUN_SHADOW_BLUR := 0.5
## Soft shadows (Reloaded, game panel "Soft shadows", default on; off = the values above with Godot's default
## filter, the old hard look): the High filter (also set in project.godot), a wider blur and a sun disc of
## SUN_SOFT_ANGLE_DEG, so that a shadow gets softer with the distance from its caster (PCSS). Godot's directional
## PCSS has a bug that made the softness depend on the place on the track (SUN_SOFT_REF_M below; the old notes
## "0.1° is a smudge, 0.5° is gone" were that bug far from the world origin). The panel's softness slider k scales only the blur (blur = SUN_SOFT_BLUR × k, default
## SUN_SOFT_DEFAULT_K); the angle has its own slider "Sun angle" (0 ... SUN_ANGLE_MAX_DEG°, default
## SUN_SOFT_ANGLE_DEG). Soft shadows off = angle 0. Defaults k 1.5, 0° (was 0.39° until 2026-12-05: PCSS too expensive under high roofs), 500 m: the author's choice.
## --hardshadows / --softness=<k> / --sunangle=<deg> on the command line.
## Godot multiplies the depth bias by the blur (effective bias = shadow_bias × shadow_blur; tested: at blur 0 even
## bias 1.0 gives acne), so a small blur takes the bias with it and the road shadows itself (concentric moiré).
## Below SUN_SHADOW_BLUR the bias is raised to keep the hard values' product (0.01 m); the blur stays at least
## SUN_SOFT_BLUR_MIN (softness 0 = the sharpest shadow without acne). From softness 1/3 up the bias is unchanged.
const SUN_SOFT_FILTER := RenderingServer.SHADOW_QUALITY_SOFT_HIGH
const SUN_HARD_FILTER := RenderingServer.SHADOW_QUALITY_SOFT_LOW   # Godot's default
const SUN_SOFT_BLUR := 1.5
const SUN_SOFT_BLUR_MIN := 0.05
const SUN_SOFT_DEFAULT_K := 1.5
const SUN_SOFT_ANGLE_DEG := 0.0   # 2026-12-05 the author: was 0.39; PCSS cost up to 3x frame time under TR7's hall roof (44 -> 146 FPS)
const SUN_ANGLE_MAX_DEG := 1.0
## Godot 4.5 bug (scene_forward_clustered.glsl, directional PCSS): the blocker search radius is
##   (range_pos - range_begin) × tan(angle),  range_pos = dot(light dir, vertex) in VIEW space,
##   range_begin = z_max of the cascade (renderer_scene_cull.cpp) in WORLD space.
## Mixing the spaces adds the camera's world position along the sun axis: |radius| = (C + z·cam) × tan(angle)
## instead of C × tan(angle), C = the receiver's distance from the cascade's near plane (≈ cascade radius +
## pancake 20 m, about 30 m for the car in the chase view). The softness therefore grew with the distance from
## the world origin along the sun (TR3: start z·cam ≈ 0 sharp, segment 300 z·cam ≈ 855 m gone), not with the
## caster-receiver gap. _sun_softness gives Godot an angle with tan(a') = tan(angle) × SUN_SOFT_REF_M / |C + z·cam|
## every frame, C computed as Godot does for the cascade holding the car: the car's shadow is the same everywhere,
## as Godot shows it at |C + z·cam| = SUN_SOFT_REF_M (the panel's angle refers to that). Far cascades have a
## larger C (less soft than near ones by C_near / C_far once |z·cam| ≫ C); not fixable from outside the shader.
## Shown by moving the whole scene 800 m along the sun axis (TR3 segment 2, chase near): without the correction
## the car's shadow went from shadow/lit 0.78 to 0.93 (gone), with it the two images are the same (mean 0.09/255).
const SUN_SOFT_REF_M := 100.0
const SUN_SOFT_MIN_M := 5.0            # |C + z·cam| floor (where z·cam ≈ -C the bug's radius passes through 0)
const SUN_SOFT_MAX_DEG := 20.0         # cap of the angle handed to Godot

## Skid marks (Reloaded drawing; the condition is the game's, 0x671dc): strip pieces of SKID_PIECE_LEN m in a
## ring buffer of SKID_PIECES (4 wheels skidding at 50 m/s: 40 s of marks), SKID_LIFT m above the road against
## z-fighting. A wheel moving more than SKID_PIECE_MAX in one frame (reset, teleport) starts a new strip.
## Without a car model: the old box's axles.
const SKID_PIECE_LEN := 0.4
const SKID_PIECE_MAX := 5.0
const SKID_PIECES := 20000
const SKID_LIFT := 0.02
const SKID_BOX_X := 0.95
const SKID_BOX_Z := 1.3

## Camera: the game's views (toolkit/docs/EXE.md "Camera" and "Cockpit view"; static reading of the EXE, not compared
## in game). Mode table at data 0xe80f0, 0x58 bytes per mode: +0 view object (fov), +4 offset x/y/z in
## metres in the car's frame (y up, z forward; the game's x is to the right: the cockpit's -0.4 m is the
## driver's seat on the left, the wheel is centred in the dashboard art), +0x18 behaviour type, +0x2c easing
## shift. In a race the view key cycles 0, 1, 2, 3 (table +0x24), then 10 (a move back into the seat) and 0;
## Reloaded's key C cycles 0, 1, 2, 3 without the transition.
## Modes 0 and 1 are type 0: the offset is turned by the car's pitch, heading and roll, and the camera looks
## with the car's angles (0x13780 ... 0x1387c, 0x140ef). The game adds two small pitch/roll offsets (camera
## +0x5c/+0x64: car +0x365/+0x369 and a shake on rough ground, 0x316af) that Reloaded leaves out.
## Only mode 0 draws the dashboard (0x5c00d) and the mirror (table +0x38 -> camera +0x68, 0x5be1c).
## Modes 2 and 3 are type 3: the offset is turned by the car's pitch and roll and by a heading that follows
## the car's heading by 1/8 per update (shift 3, 0x13cd1); the camera looks along that heading, pitched
## 1.25 × the car's pitch (0x1409c), rolled with the car. No look-at point, so on a level road the horizon
## is on the row of the projection centre.
## Projection centre (toolkit/docs/EXE.md "Camera", "Projection"): the centre of the view record's rectangle
## (0x83c5b: [0x17a28] = x + w/2, [0x17a2c] = y + h/2; read back in 0x1486c and used by 0x83bec/0x83c06).
## The view object's config (+0xc) picks the record: fov 96 (0xe8e08) -> config 1 + [0x4c30c] -> record 3 at
## 640x480 (data 0xe88e0: 640x384 at row 32) -> centre row 32 + 192 = 224. fov 85 (0xe8de8, cockpit) ->
## config 0 -> record 0 (data 0xe8868: 640x480 at row 0), whose y is set per car by 0x147cf ... 0x14855:
## y = trunc((PBS 0x370 - 108) × 480 / 200) -> centre row 240 + y (Viper 76: 164, 34 % from the top).
## The same routine writes PBS 0x36c into the cockpit's eye height (mode 0 and 10 offset y, 0x147be/0x147c4).
## Entries: name, offset in the Reloaded frame (x left, y up, z forward), fov across the 640 px width,
## projection centre row on the 640x480 screen (cockpit: replaced by the car's value, cockpit_centre_row()).
const GAME_CAMS := [
	["Game: cockpit (mode 0)", Vector3(0.4, 0.9, 0.0), 85.0, 240.0],
	["Game: in-car, centre (mode 1)", Vector3(0.0, 0.9, 0.0), 96.0, 224.0],
	["Game: chase, near (mode 2)", Vector3(0, 1.7, -4.0), 96.0, 224.0],
	["Game: chase, far (mode 3)", Vector3(0, 2.8, -6.2), 96.0, 224.0],
]
const CAM_COCKPIT := 0
const CAM_IN_CAR := 1
## Without a dashboard export the cockpit view falls back to this mode.
const CAM_COCKPIT_FALLBACK := 3
## View objects (data 0xe8de8 fov 85, 0xe8e08 fov 96): the angle across the 640 px width of 640x480 with
## square pixels (the projection 0x83b5c scales x and y by the same 320 / tan(fov / 2)). Reloaded keeps
## the game's vertical angle (Hor+): 2 × atan(tan(48°) × 480 / 640) = 79.6° at any aspect ratio. In the
## cockpit view the angle is fitted to the 4:3 dashboard instead (the same unless the window is taller than 4:3).
## The camera uses an off-centre frustum (Camera3D frustum_offset) so that the projection centre lands on the
## game's row of the 4:3 frame (_game_projection).
const GAME_CAM_FOV_DEG := 96.0
## Rear-view mirror: view object 0xe8e28, fov 70 (taken across the mirror rectangle's width), looking back
## from the cockpit camera. NOT CONFIRMED: the position of the mirror camera (camera +0xb8 matrix, not traced;
## Reloaded uses the driver's eye) and that the picture is reversed left to right like a real mirror.
const MIRROR_FOV_DEG := 70.0
const GAME_CAM_EASE := 1.0 / 8.0        # heading easing per update (table +0x2c = 3)
## NOT CONFIRMED: the camera routine 0x136b0 is called from the frame routine 0x5bc40 (under the flags
## [0x65c8c] / [0x63e1c]); whether that is once per 30 Hz physics tick or per drawn frame is not traced.
## Reloaded eases per 30 Hz tick.
const GAME_CAM_RATE := 30.0
const GAME_CAM_PITCH_SCALE := 1.25
## Old Reloaded camera (smoothed heading, 9 m behind, 3.5 m up, looking at a point 4 m ahead).
const OLD_CAM_FOV := 65.0
## Look back (Reloaded only, not in NFS SE; panel checkbox "Look back with B", default on): while B is held the
## chase views (modes 2, 3 and the old Reloaded camera) turn 180° about the car, offset and view heading together
## like the camera pan, in LOOK_BACK_TIME with smoothstep easing; releasing B turns back the same way, from
## wherever the turn is (look_back_t runs linearly between 0 and 1, the angle is PI × smoothstep of it). The views
## from the driver's seat (cockpit, in-car) cut at once to a rear bumper camera instead: in the car's frame
## (heading, pitch, roll, no easing), BUMPER_CAM_HEIGHT above the road and BUMPER_CAM_GAP behind the rear end
## (half the model box length, else half the PBS length), looking backwards with the chase views' projection
## (fov 96, centre row 224); no dashboard and no mirror while it is on. Camera only: car, physics and the sound
## view are untouched.
const LOOK_BACK_TIME := 0.10
const BUMPER_CAM_HEIGHT := 0.8
const BUMPER_CAM_GAP := 0.1

## Track surfaces (_track_materials): the glb's StandardMaterial3D replaced by this shader, same look in the main view
## (albedo texture, Godot's default diffuse, roughness 1, no specular: see _fix_alpha_materials). Why: every track
## material is two-sided (cull disabled) and the converter's faces are inside out (winding and normals point away
## from the visible side; its axis mapping is a mirror), so Godot's side check (normal = -normal on back faces) turns
## them right in the main view, but in a ReflectionProbe pass that check comes out the other way (Godot 4.5; also
## for a correct Godot PlaneMesh with cull disabled): the faces the probe sees get normals pointing away from it, the
## sun and the lamps light their far side and the probe's picture of the track is ambient only (0.4 instead of ≈ 1:
## TR4's dark night textures went black in the car's paint and glass). Here the normal comes from the vertex normal
## turned towards the viewer (VIEW), so it is right in both passes. With alpha scissor for the materials with alpha.
## The roadside props (prop_<i> nodes: animated sprites, sun-facing shadow copies) keep the StandardMaterial3D.
## Placeholders: 1 = the emission uniforms (TRACK_EMISSION_UNIFORMS or ""), 2 = alpha scissor, 3 = the emission
## (TRACK_EMISSION or ""), 4 = the headlight constants (CarLights.track_light_consts). Materials without an entry in
## lights/emissive_<T>.json get the plain variant.
## light(): every light but the car's headlights gets Godot's own diffuse_burley (copied, the same pixels as the
## render_mode before 2026-12-06; the render_mode line only documents it now); the headlights (marked by their
## light_specular) get a Lambert term with a floor and a cap on the incidence, see docs/LIGHTING.md 1.8.
const TRACK_SHADER := """
shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;   // as StandardMaterial3D (a shader's default diffuse is Lambert)
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 albedo_col : source_color = vec4(1.0);
uniform vec3 uv_scale = vec3(1.0);
uniform vec3 uv_offset = vec3(0.0);
%s
varying vec3 world_n;
void vertex() {
	UV = UV * uv_scale.xy + uv_offset.xy;
	world_n = MODEL_NORMAL_MATRIX * NORMAL;
}
void fragment() {
	vec4 c = texture(albedo_tex, UV) * albedo_col;
	ALBEDO = c.rgb;
	%s
	ROUGHNESS = 1.0; SPECULAR = 0.0; METALLIC = 0.0;
	vec3 n = normalize((VIEW_MATRIX * vec4(world_n, 0.0)).xyz);
	NORMAL = dot(n, VIEW) < 0.0 ? -n : n;
	%s
}
%s
float schlick5(float u) { float m = 1.0 - u; float m2 = m * m; return m2 * m2 * m; }
void light() {
	if (LIGHT_IS_DIRECTIONAL || abs(SPECULAR_AMOUNT - HEAD_MARK) > 1e-4) {
		// sun, pool lights, the red rear light: Godot 4.7's light_compute (scene_forward_lights_inc.glsl) for
		// diffuse_burley with size A = 0 (sun angle <= 0.39 deg: A <= 2.3e-5); specular_schlick_ggx gives exactly 0
		// here (SPECULAR 0, METALLIC 0: f0 = f90 = 0), so there is no specular term
		float ndl = min(dot(NORMAL, LIGHT), 1.0);
		float cndv = max(dot(NORMAL, VIEW), 1e-4);
		float cndl = max(ndl, 0.0);
		vec3 h = normalize(VIEW + LIGHT);
		float cldh = clamp(dot(LIGHT, h), 0.0, 1.0);
		float fd90_1 = 2.0 * cldh * cldh * ROUGHNESS - 0.5;
		float fdv = 1.0 + fd90_1 * schlick5(cndv);
		float fdl = 1.0 + fd90_1 * schlick5(cndl);
		DIFFUSE_LIGHT += LIGHT_COLOR * ((1.0 / PI) * fdv * fdl * cndl) * ATTENUATION;
	} else {
		// car headlights (SPECULAR_AMOUNT = 2 × light_specular = 2 × CarLights.HEAD_SPECULAR, docs/LIGHTING.md 1.8): Lambert with the incidence
		// held at HEAD_K or above (the beam pattern compensates exactly that: the road is evenly lit, no steps at
		// the segment edges), fading in over HEAD_ONSET around 0 (faces turned away stay dark), and capped at HEAD_CAP
		// times what a level face at this spot gets (banks and barriers facing the lamps); no specular. Then a soft
		// knee on what the lamp adds to the pixel (albedo × light, brightest channel): at most HEAD_WHITE per lamp, so
		// white paint (albedo 0.9 next to asphalt of 0.01 ... 0.1 in the same texture) stays below the bloom threshold
		// while the asphalt is lit almost linearly
		float ndl = dot(NORMAL, LIGHT);
		float ly = dot(LIGHT, VIEW_MATRIX[1].xyz);      // the lamp's elevation seen from here (world up in view space)
		float ng = min(max(ndl, HEAD_K), HEAD_CAP * max(ly, HEAD_K)) * smoothstep(HEAD_ONSET.x, HEAD_ONSET.y, ndl);
		vec3 e = LIGHT_COLOR * (ng / PI) * ATTENUATION;
		float o = max(max(e.r * ALBEDO.r, e.g * ALBEDO.g), e.b * ALBEDO.b);
		if (o > 1e-6) e *= HEAD_WHITE * (1.0 - exp(-o / HEAD_WHITE)) / o;
		DIFFUSE_LIGHT += e;
	}
}
"""

## Emissive painted lights (Reloaded only; docs/GRAPHICS.md "Emissive painted lights"): the bright texels of the
## textures listed in lights/emissive_<T>.json glow. mask = smoothstep(lo, hi) of the texel's sRGB luminance, only inside
## the uv box (u0, v0, u1, v1 of the texture tile: fract(UV)); emission = texel colour × tint × mask × strength × the
## panel's "Light glow" gain. Strength above 1 is HDR: the main view clips at 1 (linear tonemapper), the car's scenery
## probe keeps it, so paint and glass reflect the lamps brightly. mask_view (--glowview) shows the mask in magenta.
## Far glow: emit_peak = texel × mask per texel (sRGB, box applied) with a max-filtered mip chain (_track_peak_emission),
## blended in by far_glow × clamp(mip level, 0, 1) (FAR_GLOW_DEFAULT); far_glow 0 = exactly the emission above.
const TRACK_EMISSION_UNIFORMS := """
uniform vec2 emit_lum = vec2(0.5, 0.8);
uniform vec4 emit_box = vec4(0.0, 0.0, 1.0, 1.0);
uniform vec3 emit_tint = vec3(1.0);
uniform float emit_strength = 0.0;
uniform float glow_gain = 1.0;
uniform bool mask_view = false;
uniform sampler2D emit_peak : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float far_glow = 0.0;
"""
const TRACK_EMISSION := """
	vec3 srgb = mix(c.rgb * 12.92, 1.055 * pow(c.rgb, vec3(1.0 / 2.4)) - 0.055, step(vec3(0.0031308), c.rgb));
	vec2 t = fract(UV);
	float inside = step(emit_box.x, t.x) * step(t.x, emit_box.z) * step(emit_box.y, t.y) * step(t.y, emit_box.w);
	float m = smoothstep(emit_lum.x, emit_lum.y, dot(srgb, vec3(0.2126, 0.7152, 0.0722))) * inside;
	vec3 e = c.rgb * m;
	if (far_glow > 0.0) {      // Far glow: towards the peak mip chain once minified (mip 0 -> 1); near texels unchanged
		vec2 ts = vec2(textureSize(emit_peak, 0));
		vec2 dx = dFdx(UV) * ts, dy = dFdy(UV) * ts;
		float lod = 0.5 * log2(max(max(dot(dx, dx), dot(dy, dy)), 1e-8));
		vec3 pk = texture(emit_peak, UV).rgb * albedo_col.rgb;
		e = max(e + far_glow * clamp(lod, 0.0, 1.0) * (pk - e), vec3(0.0));
	}
	EMISSION = e * emit_tint * (emit_strength * glow_gain);
	if (mask_view) { ALBEDO = c.rgb * 0.15; EMISSION = vec3(1.0, 0.0, 1.0) * m * 2.0; }
"""
## Folder of the per-track emissive light lists (emissive_<T>.json, our own measurement, committed).
const EMISSIVE_DIR := "res://lights"

## Sky shader: heading -> u (repeating, optionally every second width mirrored), tan(elevation) -> row.
## Above the picture the colour of its first pixel, below it the colour of its last pixel, as in the game
## (EXE 0x4a94a, 0x4a9a2). A sky has no position, so there is no parallax.
## Not in the game: the game draws the rows flat, so the picture's top edge is a straight line. Mapped onto
## constant elevations it becomes a curve, which shows as a hard arc near the top of a wide view where the
## first row differs from the fill colour. Reloaded fades the rows of the top HORIZON_TOP_FADE_DEG degrees
## of the picture into the fill colour; the mapping itself is unchanged.
const HORIZON_TOP_FADE_DEG := 4.0
const HORIZON_SHADER := """
shader_type sky;
uniform sampler2D horizon : source_color, filter_linear, repeat_enable;
uniform vec3 top_color : source_color;
uniform vec3 bottom_color : source_color;
uniform float widths_per_turn = 2.0;
uniform bool mirror = false;
uniform float rows_per_tan = 174.6;
uniform float horizon_row = 105.0;
uniform float height = 130.0;
uniform float top_fade_rows = 0.0;

void sky() {
	// Reloaded frame = TRI (-x, y, z): game heading 0 looks along +z and grows towards TRI +x = Reloaded -x
	float u = atan(-EYEDIR.x, EYEDIR.z) / TAU * widths_per_turn;
	if (mirror) {
		float t = fract(u * 0.5) * 2.0;
		u = t < 1.0 ? t : 2.0 - t;
		// the fold is at the picture's edges: keep the linear filter off the repeat wrap there, or it blends
		// in the opposite edge column and draws a thin line at the fold
		float half_texel = 0.5 / float(textureSize(horizon, 0).x);
		u = clamp(u, half_texel, 1.0 - half_texel);
	}
	float row = horizon_row - EYEDIR.y / max(length(EYEDIR.xz), 1e-5) * rows_per_tan;
	if (row <= 0.5) {
		COLOR = top_color;
	} else if (row >= height - 0.5) {
		COLOR = bottom_color;
	} else {
		vec4 c = texture(horizon, vec2(u, row / height));
		vec3 col = mix(top_color, c.rgb, c.a);   // index 255 of the few keyed pictures shows the fill colour
		// Reloaded only: the top rows fade into the fill colour (HORIZON_TOP_FADE_DEG in main.gd)
		COLOR = row < top_fade_rows ? mix(top_color, col, smoothstep(0.5, top_fade_rows, row)) : col;
	}
}
"""

# param, min, max, step, label, from PBS?
const PARAMS := [
	["mass", 600.0, 2500.0, 1.0, "Mass kg (0x008)", true],
	["front_share", 0.3, 0.7, 0.01, "Front weight share (0x000/0x004)", true],
	["wheelbase", 2.0, 3.2, 0.01, "Wheelbase m (0x040)", true],
	["weight_transfer", 0.0, 1.5, 0.01, "Weight transfer (0x024)", true],
	["grip_front", 0.5, 6.0, 0.01, "Front grip (0x2DC)", true],
	["grip_rear", 0.5, 6.0, 0.01, "Rear grip (0x2E0)", true],
	["curve_scale_front", 0.3, 1.8, 0.01, "Front grip curve × (0x374)", true],
	["curve_scale_rear", 0.3, 1.8, 0.01, "Rear grip curve × (0x574)", true],
	["lat_max", 5.0, 40.0, 0.1, "Max. lateral accel. (0x31C)", true],
	["efficiency", 0.2, 1.5, 0.01, "Drivetrain efficiency (0x03C)", true],
	["drive_scale", 100.0, 1500.0, 1.0, "Drive force scale (0x328)", true],
	["final_drive", 2.0, 5.5, 0.01, "Final drive (0x05C)", true],
	["front_drive", 0.0, 1.0, 0.01, "Front drive share (0x018)", true],
	["brake_front", 0.3, 0.9, 0.01, "Front brake bias (0x01C)", true],
	["brake_max_low", 5.0, 60.0, 0.1, "Max. brake <27 m/s (0x028)", true],
	["drag", 0.05, 1.5, 0.01, "Drag (0x034)", true],
	["top_speed", 40.0, 110.0, 0.1, "Top speed m/s (0x038)", true],
	["engine_brake", 0.0, 60.0, 1.0, "Engine braking (0x368)", true],
	["steer_step_kbd", 1.0, 16.0, 1.0, "Keyboard steering step (0x300)", true],
]


func _ready() -> void:
	_setup_input()
	_build_world()
	snd = CarSound.new(); add_child(snd); snd.attach(car)
	_build_ui()
	race_end.start = race_start; game_hud.start = race_start
	_scan_cars()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--variant="): variant = a.substr(10).to_upper()   # texture variant T / R (with --track)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="): shot_frames = 0; car.start_in_gear = true; car.reset()   # scripted runs start in D
		if a == "--manual": gearbox_check.button_pressed = false                            # manual gearbox
		if a == "--auto": gearbox_check.button_pressed = true                               # automatic gearbox
		if a.begins_with("--seg="): shot_seg = int(a.substr(6))
		if a == "--nopanel": ui_panel.visible = false; phys_panel.visible = false
		if a == "--physics": phys_panel.visible = true                                     # open the physics panel
		if a == "--race": race_check.button_pressed = true                                 # race simulation on
		if a == "--stand": shot_stand = true
		if a == "--print-fps": DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		if a == "--brake": shot_brake = true
		if a.begins_with("--speed="): shot_speed = float(a.substr(8)) / 3.6
		if a.begins_with("--shotair="): shot_air = int(a.substr(10))
		if a.begins_with("--steer="): shot_steer = float(a.substr(8))
		if a.begins_with("--shotframe="): shot_at = int(a.substr(12))
		if a.begins_with("--release="): shot_release = int(a.substr(10))
		if a.begins_with("--pan="): pan_slider.value = float(a.substr(6))   # camera pan in degrees
		if a.begins_with("--hudscale="): hud_scale_slider.value = float(a.substr(11))   # tachometer + map size
		if a.begins_with("--car="):        # start with this car, e.g. -- --car=CZR1
			var ci := car_files.find(a.substr(6).to_upper() + ".json")
			if ci >= 0: car_select.select(ci); _on_car_selected(ci)
		if a.begins_with("--cam="): cam_mode = clampi(int(a.substr(6)), 0, GAME_CAMS.size())   # game mode 0..3, 4 = old
		if a.begins_with("--track="):      # start on a track, e.g. -- --track=AL1
			var i := track_names.find(a.substr(8))
			if i >= 0: track_select.select(i + 1); _on_track_selected(i + 1)
	if shot_seg >= 0: _start_at(shot_seg)
	cam_select.select(cam_mode)

## Puts the car on segment `seg` of the track, in the right lane (like the reset does for the start).
func _start_at(seg: int) -> void:
	if road == null: return
	var n := road.node(seg)
	var s := road.start(n, road.verge_r[n] * 0.5)
	var h: float = s.heading; var p: Vector2 = s.pos
	car.heading = h; car.segment = n; car.pos = p
	car.place_on_road()      # height, pitch and roll from the road plane, as at the race start
	car.set_speed(shot_speed)
	car.prev_pos = car.pos; car.prev_heading = car.heading; car.prev_height = car.height
	car.prev_pitch = car.pitch; car.prev_roll = car.roll
	race_end.reset(car); race_start.reset(car)
	cam_heading = car.heading; cam_seg = car.segment
	game_hud.reset()

func _setup_input() -> void:
	var map := {
		"throttle": [KEY_UP, KEY_W], "brake": [KEY_DOWN, KEY_S],
		"left": [KEY_LEFT], "right": [KEY_RIGHT, KEY_D], "reset": [KEY_R], "horn": [KEY_H], "view": [KEY_C], "panel": [KEY_F1],
		"look_back": [KEY_B],          # Reloaded: look back while held (LOOK_BACK_TIME)
		"physics_panel": [KEY_F2],     # F3 (debug overlay) and F8 (game HUD) are handled in hud.gd; P is kept for the pause
		# the game's shift keys A / Z (0x48714); T switches automatic / manual (Reloaded)
		"shift_up": [KEY_A], "shift_down": [KEY_Z], "gearbox": [KEY_T],
		"handbrake": [KEY_SPACE],      # the game's handbrake (control word bit 0x8000); gamepad: A / south button
	}
	for action in map:
		if not InputMap.has_action(action): InputMap.add_action(action)
		for k in map[action]:
			var e := InputEventKey.new(); e.physical_keycode = k
			InputMap.action_add_event(action, e)
	var hb := InputEventJoypadButton.new(); hb.button_index = JOY_BUTTON_A
	InputMap.action_add_event("handbrake", hb)

func _build_world() -> void:
	var we := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_SKY
	sky_flat = Sky.new(); sky_flat.sky_material = ProceduralSkyMaterial.new(); e.sky = sky_flat
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = AMBIENT_COLOR; e.ambient_light_energy = AMBIENT_ENERGY
	e.tonemap_mode = Environment.TONE_MAPPER_LINEAR; e.tonemap_exposure = 1.0
	e.glow_hdr_threshold = GLOW_HDR_THRESHOLD; e.glow_hdr_scale = GLOW_HDR_SCALE; e.glow_bloom = 0.0
	e.glow_strength = GLOW_STRENGTH; e.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	e.glow_normalized = false; e.glow_mix = 0.0
	for i in GLOW_LEVELS.size(): e.set_glow_level(i, GLOW_LEVELS[i])
	e.fog_mode = Environment.FOG_MODE_EXPONENTIAL; e.fog_light_energy = 1.0; e.fog_sun_scatter = 0.0
	e.fog_sky_affect = 0.0; e.fog_aerial_perspective = 0.0; e.fog_height_density = 0.0
	we.environment = e; add_child(we); env = e
	sun = DirectionalLight3D.new(); sun.rotation_degrees = SUN_ROTATION_DEG
	sun.light_energy = SUN_ENERGY
	sun.shadow_enabled = true; sun.shadow_bias = SUN_SHADOW_BIAS; sun.shadow_normal_bias = SUN_SHADOW_NORMAL_BIAS
	sun.shadow_blur = SUN_SHADOW_BLUR; sun.directional_shadow_blend_splits = true
	sun.shadow_caster_mask = 0xFFFFF & ~CarLights.HEAD_SHADOW_LAYER   # the lamp-facing prop copies cast into the headlights only
	add_child(sun); _set_soft_shadows(true, SUN_SOFT_DEFAULT_K, SUN_SOFT_ANGLE_DEG); _set_shadow_distance(SUN_SHADOW_MAX_DISTANCE)
	_car_sun()      # the sun of the car coat's glint (car_mesh.gd COAT_SUN_GLINT)
	track_lights = TrackLights.new(); track_lights.name = "track_lights"; add_child(track_lights)
	car_lights = CarLights.new(); car_lights.name = "car_lights"; add_child(car_lights)    # not under `body` (hidden from the seat)

	# ground with a 10 m grid
	flat_root = Node3D.new(); add_child(flat_root)
	var ground := MeshInstance3D.new(); var pm := PlaneMesh.new(); pm.size = Vector2(2000, 2000)
	ground.mesh = pm
	var gm := StandardMaterial3D.new(); gm.albedo_color = Color(1, 1, 1)     # the grid texture alone (the old tint was for filmic + sky light)
	gm.albedo_texture = _grid_texture(); gm.uv1_scale = Vector3(200, 200, 1)
	gm.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	ground.material_override = gm; flat_root.add_child(ground)

	# test layout: oval track (asphalt ribbon) + slalom cones + skidpad circle
	flat_root.add_child(_ribbon(_oval(250.0, 60.0, 120), 12.0, Color(0.18, 0.18, 0.2)))
	flat_root.add_child(_ribbon(_circle(Vector2(-120, 0), 40.0, 64), 10.0, Color(0.22, 0.2, 0.2)))
	for i in 12:
		_cone(Vector3(4.0 if i % 2 else -4.0, 0, 30 + i * 18))
	for i in 4:
		_cone(Vector3(-6 + i * 4, 0, -20))

	body = Node3D.new(); add_child(body); _build_box()     # replaced by the car's model in _load_body

	# skid marks: a ring buffer of strip pieces (unit quads, stretched per instance, see _skid_marks)
	skid_mm = MultiMeshInstance3D.new()
	var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D
	var q := QuadMesh.new(); q.size = Vector2(1, 1); q.orientation = PlaneMesh.FACE_Y
	mm.mesh = q; mm.instance_count = SKID_PIECES; mm.visible_instance_count = 0
	skid_mm.multimesh = mm
	var sm := StandardMaterial3D.new(); sm.albedo_color = Color(0.05, 0.05, 0.05, 0.7)
	sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA; sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	skid_mm.material_override = sm; add_child(skid_mm)

	cam = Camera3D.new(); cam.fov = OLD_CAM_FOV; cam.far = 3000; add_child(cam)

## The car body: the game's 3D model if it has been exported (CarMesh, `python3 toolkit/nfsse/cfm.py export`), else
## the box placeholder. Returns a note for the status line ("" if the model was found).
func _load_body(car_id: String) -> String:
	for c in body.get_children(): body.remove_child(c); c.queue_free()
	car_mesh = CarMesh.create(car_id); skid_live.clear()
	if car_mesh != null:
		body.add_child(car_mesh); car_lights.setup(car_mesh, true); return ""
	car_lights.setup(null)
	_build_box()
	return "No 3D model for %s, box placeholder (python3 toolkit/nfsse/cfm.py export <CARFAMS> cars/model)" % car_id

## Placeholder body: box + cabin + four cylinders (wheel_fl ... steered in _process).
func _build_box() -> void:
	var shell := MeshInstance3D.new(); var bm := BoxMesh.new(); bm.size = Vector3(1.9, 0.7, 4.4)
	shell.mesh = bm; shell.position.y = 0.55
	var cm := StandardMaterial3D.new(); cm.albedo_color = Color(0.85, 0.1, 0.1); shell.material_override = cm
	body.add_child(shell)
	var cab := MeshInstance3D.new(); var cb := BoxMesh.new(); cb.size = Vector3(1.6, 0.5, 2.0)
	cab.mesh = cb; cab.position = Vector3(0, 1.1, -0.3)
	var glass := StandardMaterial3D.new(); glass.albedo_color = Color(0.1, 0.12, 0.15)
	cab.material_override = glass; body.add_child(cab)
	for z in [1.3, -1.3]:
		for x in [0.95, -0.95]:
			var w := MeshInstance3D.new(); var cy := CylinderMesh.new()
			cy.top_radius = 0.32; cy.bottom_radius = 0.32; cy.height = 0.25
			w.mesh = cy; w.rotation_degrees.z = 90; w.position = Vector3(x, 0.32, z)
			w.name = ("wheel_f" if z > 0 else "wheel_r") + ("l" if x > 0 else "r")   # unique: Godot renames duplicates
			var wm := StandardMaterial3D.new(); wm.albedo_color = Color(0.05, 0.05, 0.05)
			w.material_override = wm; body.add_child(w)


func _grid_texture() -> ImageTexture:
	var img := Image.create(64, 64, false, Image.FORMAT_RGB8)
	img.fill(Color(0.36, 0.42, 0.33))
	for i in 64:
		img.set_pixel(i, 0, Color(0.25, 0.3, 0.22)); img.set_pixel(0, i, Color(0.25, 0.3, 0.22))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

func _oval(len: float, r: float, n: int) -> PackedVector2Array:
	# stadium: half circle around (cx, len), then around (cx, 0); the straights join them
	var pts := PackedVector2Array()
	var cx := r - 6.0      # right straight runs along x = -6 next to the start
	for i in n:
		var t := float(i) / n * TAU
		var cz := len if t < PI else 0.0
		pts.append(Vector2(cx + r * cos(t + PI), cz + r * sin(t)))
	return pts

func _circle(c: Vector2, r: float, n: int) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in n:
		var t := float(i) / n * TAU
		pts.append(c + Vector2(cos(t), sin(t)) * r)
	return pts

func _ribbon(pts: PackedVector2Array, w: float, col: Color) -> MeshInstance3D:
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := pts.size()
	for i in n:
		var p0 := pts[i]; var p1 := pts[(i + 1) % n]; var p2 := pts[(i + 2) % n]
		var n0 := (p1 - p0).orthogonal().normalized() * w / 2.0
		var n1 := (p2 - p1).orthogonal().normalized() * w / 2.0
		var a := Vector3(p0.x + n0.x, 0.02, p0.y + n0.y); var b := Vector3(p0.x - n0.x, 0.02, p0.y - n0.y)
		var c := Vector3(p1.x + n1.x, 0.02, p1.y + n1.y); var d := Vector3(p1.x - n1.x, 0.02, p1.y - n1.y)
		for v in [a, b, c, b, d, c]:
			st.set_normal(Vector3.UP); st.add_vertex(v)
	var mi := MeshInstance3D.new(); mi.mesh = st.commit()
	var m := StandardMaterial3D.new(); m.albedo_color = col; m.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = m
	return mi

func _cone(p: Vector3) -> void:
	var c := MeshInstance3D.new(); var cm := CylinderMesh.new()
	cm.top_radius = 0.02; cm.bottom_radius = 0.2; cm.height = 0.6; c.mesh = cm
	c.position = p + Vector3(0, 0.3, 0)
	var m := StandardMaterial3D.new(); m.albedo_color = Color(1, 0.45, 0); c.material_override = m
	flat_root.add_child(c)

# --- tracks ---

func _scan_tracks() -> void:
	track_names.clear()
	var d := DirAccess.open(TRACK_DIR)
	if d:
		for t in d.get_directories():
			if FileAccess.file_exists("%s/%s/%s_road.json" % [TRACK_DIR, t, t]): track_names.append(t)
	track_names.sort()
	track_select.clear(); track_select.add_item(FLAT_NAME)
	for t in track_names: track_select.add_item(t)

## Texture variants of the game's track FAMs (docs/LIGHTING.md "Variants"; exported by build_assets.py, step
## variants, into tracks/<T>/var/<V>/): T = <T3>_T01.FAM, the evening / weather variant the track menu switches on
## (sunset on AL, CL, CY, TR6; overcast or storm on TR1, TR2, TR3, TR7), R = <T3>_R01.FAM, the rally cheat's road
## without lines. M (mirror cheat, the track mirrored) is not supported (TODO.md).
const VARIANT_NAMES := {"": "Standard", "T": "Evening (T)", "R": "Rally (R)"}

## Fills the "Variant" selector with the variants tracks/<T>/var/<V>/ holds for `track` ("" = test ground: only
## Standard) and selects `variant` if it exists, else Standard.
func _scan_variants(track: String) -> void:
	variant_codes = [""]
	for v in ["T", "R"]:
		if track != "" and FileAccess.file_exists("%s/%s/var/%s/map.json" % [TRACK_DIR, track, v]): variant_codes.append(v)
	if not variant in variant_codes: variant = ""
	if variant_select == null: return
	variant_select.clear()
	for i in variant_codes.size():
		var v: String = variant_codes[i]
		variant_select.add_item(VARIANT_NAMES[v])
		var tip: String = {"": "The standard textures (ETRACKFM <T>_001.FAM, as the glb)",
			"T": "<T>_T01.FAM: the evening / weather variant of the game's track menu (horizon, scenery, some sprites)",
			"R": "<T>_R01.FAM: the rally cheat EARALLYE's textures (road without lines)"}[v]
		if v == "R" and track == "TR1": tip += ".\nThe game never used it on TR1: the rally cheat skips this track"
		variant_select.set_item_tooltip(i, tip.replace("<T>", track.substr(0, 3)))
	variant_select.select(variant_codes.find(variant))
	variant_select.disabled = variant_codes.size() < 2

func _on_variant_selected(i: int) -> void:
	variant = variant_codes[i]
	_on_track_selected(track_select.selected)     # reload the track with the variant's textures, horizon and light

func _on_track_selected(i: int) -> void:
	if track_root: track_root.queue_free(); track_root = null
	road_lines = null
	road = null
	prop_meshes.clear(); prop_rest.clear(); prop_anim.clear()
	if i > 0:
		var t := track_names[i - 1]
		road = TrackRoad.load_json("%s/%s/%s_road.json" % [TRACK_DIR, t, t])
		if road == null: status.text = "Cannot read road JSON: " + t
	_scan_variants(road.track_name if road != null else "")
	_reset_sun()         # the sun sliders back to the scene's values (or --sunelev / --sunheading)
	_apply_sun_dir()     # before the props: their sun-facing shadows are turned to it
	sun_shadow_rot = sun.rotation_degrees
	var vdir := "%s/%s/var/%s" % [TRACK_DIR, road.track_name, variant] if road != null and variant != "" else ""
	flat_root.visible = road == null
	skid_mm.multimesh.visible_instance_count = 0; skid_i = 0; skid_live.clear()
	if road != null:
		track_root = Node3D.new(); add_child(track_root)
		var model := _load_glb("%s/%s/%s.glb" % [TRACK_DIR, road.track_name, road.track_name])
		if model:
			# The converter's glb holds TRI (x, y, z) as (-z, y, -x). Reloaded uses (-x, y, z)
			# (see TrackRoad), which is the glb turned by +90 degrees about the y axis.
			model.rotation.y = PI / 2.0
			_apply_variant(model, road.track_name)     # first: alpha and emission follow the variant's textures
			_fix_alpha_materials(model)
			_track_materials(model, road.track_name)
			track_root.add_child(model)
			_collect_props(model)
			var anim := "%s/%s_anim.json" % [vdir, road.track_name]
			if vdir == "" or not FileAccess.file_exists(anim): anim = "%s/%s/%s_anim.json" % [TRACK_DIR, road.track_name, road.track_name]
			_collect_prop_anim(anim)
			status.text = "%s loaded (%d nodes)" % [road.track_name, road.count]
		else:
			status.text = "%s: no %s.glb found, virtual road only" % [road.track_name, road.track_name]
		road_lines = _road_lines(road)
		road_lines.visible = show_road or model == null
		track_root.add_child(road_lines)
	var std_horizon := "%s/%s/%s_horizon" % [TRACK_DIR, road.track_name, road.track_name] if road != null else ""
	var has_horizon := road != null and vdir != "" and _set_horizon("%s/%s_horizon" % [vdir, road.track_name], std_horizon)
	has_horizon = has_horizon or (road != null and _set_horizon(std_horizon))
	if not has_horizon:      # test ground, or a track without a horizon picture: the procedural sky
		env.sky = sky_flat
	race_end.reset(car)
	car.set_track(road)
	race_start.reset(car)
	track_lights.load_track(road, variant)
	_apply_light_scene()
	cam_heading = car.heading; cam_seg = car.segment; body_up = Vector3.UP
	game_hud.reset()

## Finds the converter's prop meshes (prop_<i>, prop_<i>_2 of two-sided bitmaps) for the knocked-over
## drawing. 3D-model props are hit as well, but the game draws them unchanged.
func _collect_props(model: Node3D) -> void:
	prop_meshes.clear(); prop_rest.clear()
	prop_drawn = PackedByteArray(); prop_drawn.resize(road.knocked.size())
	var re := RegEx.create_from_string("^prop_(\\d+)(_2)?$")
	var stack: Array[Node] = [model]
	while not stack.is_empty():
		var nd: Node = stack.pop_back()
		stack.append_array(nd.get_children())
		var m := re.search(str(nd.name))
		if m == null or not (nd is Node3D): continue
		var i := int(m.get_string(1))
		if i < road.prop_type.size() and road.prop_type[i] != 4: _head_shadow_layer(nd)
		if i >= road.prop_type.size() or road.prop_type[i] == 1: continue
		if not prop_meshes.has(i): prop_meshes[i] = []
		(prop_meshes[i] as Array).append(nd)
		prop_rest[nd] = (nd as Node3D).global_transform
		if road.prop_type[i] == 4 and nd is MeshInstance3D: _add_sun_facing_shadow(nd)

## 3D roadside models and two-sided bitmaps (two planes at right angles) cast into the car's headlights as they are:
## their meshes join CarLights.HEAD_SHADOW_LAYER (the one-plane bitmaps get lamp-facing copies, car_lights.gd).
func _head_shadow_layer(nd: Node) -> void:
	if nd is GeometryInstance3D: (nd as GeometryInstance3D).layers |= CarLights.HEAD_SHADOW_LAYER
	for c in nd.get_children(): _head_shadow_layer(c)

## A bitmap prop is one flat plane, so its shadow is as wide as the plane seen from the sun: one standing edge-on
## to the (fixed) sun casts a line, and which signs and trees have a shadow depended on the road's direction
## (CL1: a fifth of them nearly edge-on). The shadow comes from a copy turned about the plane's vertical centre
## line to face the sun (shadows only; a child, hidden while the prop lies knocked over); the plane itself casts
## none and its material receives none, else the crossing copy would shade half of it. Reloaded only.
func _add_sun_facing_shadow(mi: MeshInstance3D) -> void:
	var x: Variant = _sun_shadow_xform(mi, mi.global_transform)
	if x == null: return
	var copy := MeshInstance3D.new(); copy.mesh = mi.mesh; copy.name = "sun_shadow"
	copy.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	mi.add_child(copy); copy.global_transform = x
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for s in mi.mesh.get_surface_count():
		var bm := mi.mesh.surface_get_material(s) as BaseMaterial3D
		if bm: bm.disable_receive_shadows = true

## Global transform of the sun-facing shadow copy of plane `mi` standing at global transform `g` (its rest pose):
## turned about its vertical centre line to face the current sun. null if the plane or the sun is (near) vertical.
func _sun_shadow_xform(mi: MeshInstance3D, g: Transform3D) -> Variant:
	var c := Vector3.ZERO; var t := Vector3.ZERO
	var v: PackedVector3Array = mi.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	for a in v.size():
		c += g * v[a] / v.size()
		for b in range(a + 1, v.size()):
			var d := g * v[b] - g * v[a]; d.y = 0.0
			if d.length() > t.length(): t = d
	var l := -sun.basis.z; var want := Vector3(-l.z, 0.0, l.x)    # horizontal, across the sun's direction
	if t.length() < 0.01 or want.length() < 0.01: return null
	var ang := t.signed_angle_to(want, Vector3.UP)
	ang = wrapf(ang, -PI / 2.0, PI / 2.0)                      # a plane has no front: turn by at most 90°
	var r := Basis(Vector3.UP, ang)
	return Transform3D(r, c - r * c) * g

## The sun moved at run time ("Sun elevation" / "Sun heading"): turns every sun-facing shadow copy to it again, from
## its prop's rest pose (prop_rest), as _add_sun_facing_shadow would have at load with that sun.
func _turn_sun_shadows() -> void:
	sun_shadow_rot = sun.rotation_degrees
	for arr: Array in prop_meshes.values():
		for nd: Node in arr:
			var copy := nd.get_node_or_null("sun_shadow") as MeshInstance3D
			if copy == null or not prop_rest.has(nd): continue
			var g: Transform3D = prop_rest[nd]
			var x: Variant = _sun_shadow_xform(nd as MeshInstance3D, g)
			if x != null: copy.transform = g.affine_inverse() * (x as Transform3D)

## Animated props (EXE 0x595f6, toolkit/docs/EXE.md "Animated props"): a description with flag bit 2 draws texture
## slot `texture + (clock / delay) % frames`, clock = the 60 Hz race clock [0x65c94] (race_start.clock, +2 per tick),
## one clock for every prop, so all props of a description are in step. The frames are the FAM's consecutive object
## slots, exported by `toolkit/nfsse/fam.py anim` as `<T>_anim.json` + `<T>_anim_<slot>.png` (the glb holds only
## the first). Per description one copy of the glb material (alpha scissor from _fix_alpha_materials) goes on all
## its prop planes and their sun_shadow copies as a surface override, so a frame change is one texture swap per
## description (cost independent of the prop count and the distance) and the shadow follows the frame's outline.
## Off ("Animated props", --staticprops): the overrides are removed, the glb's own first frame as before.
## Glowing sprites (Reloaded only): descriptions listed under "sprites" in lights/emissive_<T>.json get an emission
## texture per frame (the frame × the mask of its bright texels, _sprite_emission) on the glb material (so the first
## frame glows with "Animated props" off too) and on the description's copy (swapped with the frame); emission energy
## = the entry's strength × "Light glow" (_set_glow).
func _collect_prop_anim(path: String) -> void:
	prop_anim.clear(); sprite_emit_mats.clear(); far_glow_texs.clear()
	_static_sprite_emission()
	if not FileAccess.file_exists(path):
		if not sprite_emit_mats.is_empty(): _set_glow(glow_gain)
		return
	var glow := _load_sprite_emissive(road.track_name)    # description -> entry
	var js: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(js) != TYPE_DICTIONARY: return
	for a: Dictionary in js.get("anim", []):
		var nodes: Array[MeshInstance3D] = []
		for p in a["props"]:
			for nd in prop_meshes.get(int(p), []):
				if nd is MeshInstance3D: nodes.append(nd)
		if nodes.is_empty(): continue            # not placed on the track (or no glb prop)
		var frames: Array[Texture2D] = []
		var emits: Array[Texture2D] = []
		var ge: Dictionary = glow.get(int(a["descr"]), {})
		for f in a["files"]:
			var img: Image = null
			if f != null: img = Image.load_from_file(ProjectSettings.globalize_path(path.get_base_dir() + "/" + str(f)))
			if img == null or img.is_empty(): frames.clear(); break   # a frame missing: leave the description static
			if not ge.is_empty(): emits.append(_sprite_emission(img, ge))
			img.generate_mipmaps()
			frames.append(ImageTexture.create_from_image(img))
		var base := nodes[0].mesh.surface_get_material(0) as BaseMaterial3D
		if frames.is_empty() or base == null: continue
		if not emits.is_empty():
			base.emission_enabled = true; base.emission_texture = emits[0]
			base.emission = Color.WHITE; base.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY   # Add would add white
			sprite_emit_mats.append([base, float(ge.get("strength", 1.0))])
		var mat := base.duplicate() as BaseMaterial3D
		mat.albedo_texture = frames[0]
		if not emits.is_empty(): sprite_emit_mats.append([mat, float(ge.get("strength", 1.0))])
		prop_anim.append({"descr": int(a["descr"]), "delay": maxi(int(a["delay"]), 1), "frames": frames,
			"emission": emits, "material": mat, "nodes": nodes, "shown": 0})
	if not sprite_emit_mats.is_empty(): _set_glow(glow_gain)
	_apply_prop_anim()

## Static glowing props (Reloaded only): "sprites" entries of lights/emissive_<T>.json with a "material" (the glb
## material name, e.g. "foreground/0/3200" for a bitmap slot or "props/2/0/assets/ANT" for a 3D model's texture; the
## naming differs per track) instead of a "descr": that material of the roadside props (prop_<i>, bitmaps and models)
## gets the emission texture of its own picture (_sprite_emission: the same mask as for the animated sprites),
## operator multiply, energy = strength × "Light glow". One material is shared by every prop drawing that texture, so
## the cost does not depend on the prop count. The emission texture is kept on the material (meta), so a reload of
## the cached glb does not build it again. Tracks without such entries are untouched.
func _static_sprite_emission() -> void:
	var want := _load_static_sprite_emissive(road.track_name)    # material name -> entry
	if want.is_empty() or track_root == null: return
	var done := {}
	var stack: Array[Node] = [track_root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children(): stack.append(c)
		var mi := n as MeshInstance3D
		if mi == null or mi.mesh == null or not str(mi.name).begins_with("prop_"): continue
		for s in mi.mesh.get_surface_count():
			var bm := mi.mesh.surface_get_material(s) as BaseMaterial3D
			if bm == null or done.has(bm) or not want.has(bm.resource_name) or bm.albedo_texture == null: continue
			done[bm] = true
			var e: Dictionary = want[bm.resource_name]
			var ekey := "sprite_emit_" + variant          # per texture variant (_apply_variant)
			if not bm.has_meta(ekey):
				var img := bm.albedo_texture.get_image()
				if img == null or img.is_empty(): continue
				bm.set_meta(ekey, _sprite_emission(img, e))
			var st: ImageTexture = bm.get_meta(ekey)
			if not st in far_glow_texs: far_glow_texs.append(st)
			_compose_far_glow(st)
			bm.emission_enabled = true; bm.emission_texture = st
			bm.emission = Color.WHITE; bm.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
			sprite_emit_mats.append([bm, float(e.get("strength", 1.0))])

## The overrides on (animated) or off (the glb's material), then the current frame.
func _apply_prop_anim() -> void:
	for a in prop_anim:
		for mi: MeshInstance3D in a["nodes"]:
			for g: MeshInstance3D in [mi, mi.get_node_or_null("sun_shadow") as MeshInstance3D]:
				if g == null: continue
				for s in g.mesh.get_surface_count():
					g.set_surface_override_material(s, a["material"] if animated_props else null)
	_animate_props()

## Frame of an animated description at race clock c (60 Hz), as the EXE picks it (0x595f6).
static func prop_anim_frame(c: int, delay: int, count: int) -> int:
	return (c / delay) % count

func _animate_props() -> void:
	if not animated_props: return
	for a in prop_anim:
		var fr: Array[Texture2D] = a["frames"]
		var f := prop_anim_frame(race_start.clock, a["delay"], fr.size())
		if f != a["shown"]:
			a["shown"] = f
			(a["material"] as BaseMaterial3D).albedo_texture = fr[f]
			var em: Array[Texture2D] = a["emission"]
			if not em.is_empty(): (a["material"] as BaseMaterial3D).emission_texture = em[f]

func set_animated_props(on: bool) -> void:
	animated_props = on
	_apply_prop_anim()

## Knocked-over bitmap props (0x4f9c2): the height vector is laid down, horizontal, at the sprite's angle
## + 90 degrees; the angle is -rotation - node orientation, the rotation first folded into +-90 degrees
## (0x4fb1a), so the sign falls along the road for rotation 0. Turned about its foot point P here; 3 cm
## above the ground (Reloaded, against z-fighting).
func _draw_props() -> void:
	if prop_drawn.size() != road.knocked.size(): prop_drawn.resize(road.knocked.size())    # no glb
	for i in road.knocked.size():
		if road.knocked[i] == prop_drawn[i] or not prop_meshes.has(i): continue
		for nd: Node3D in prop_meshes[i]:
			var sh := nd.get_node_or_null("sun_shadow") as Node3D
			if sh: sh.visible = road.knocked[i] == 0
			var rest: Transform3D = prop_rest[nd]
			if road.knocked[i] == 0: nd.global_transform = rest; continue
			var n := road.node(road.prop_node[i])
			var r := -road.prop_rotation[i]
			if r < -64: r += 128
			var b := (r + 64) * TAU / 256.0 + road.heading[n]     # game angle; Reloaded heading = -game
			var fall := Vector3(-cos(b), 0.0, sin(b))            # game (cos b, sin b) with x mirrored
			var p := road.prop_pos[i]
			var rot := Basis(Vector3.UP.cross(fall).normalized(), PI / 2.0)
			nd.global_transform = Transform3D(rot, p - rot * p + Vector3(0, 0.03, 0)) * rest
	prop_drawn = road.knocked.duplicate()

## Shows `<base>.png` (with the values of `<base>.json`, both from `toolkit/nfsse/fam.py horizon`) as the sky.
## Returns false if there is no picture. The PNG is read directly, so it needs no import by the editor.
## `std_base`: for a variant's picture, the standard one; an open road's variant picture with its centre row 0
## (CL3 T: the whole picture would lie below the horizon) takes the standard picture's row.
func _set_horizon(base: String, std_base: String = "") -> bool:
	if not FileAccess.file_exists(base + ".png"): return false
	var img := Image.load_from_file(ProjectSettings.globalize_path(base + ".png"))
	if img == null or img.is_empty(): return false
	var w := float(img.get_width()); var h := float(img.get_height())
	var span := w * 360.0 / HORIZON_PX_PER_TURN
	var row := h * HORIZON_ROW_FALLBACK
	var mirror := false
	var d := {}
	if FileAccess.file_exists(base + ".json"):
		var info: Variant = JSON.parse_string(FileAccess.get_file_as_string(base + ".json"))
		if typeof(info) == TYPE_DICTIONARY:
			d = info
			span = float(d.get("span_deg", span)); row = float(d.get("horizon_row", row))
			mirror = bool(d.get("mirror", false))
	var row_scale := HORIZON_ROW_SCALE
	var trk := base.get_file().trim_suffix("_horizon").to_upper()
	var vd := base.get_base_dir()      # tracks/<T>/var/<V> for a variant's picture
	horizon_key = trk + ("/" + vd.get_file().to_upper() if vd.get_base_dir().get_file() == "var" else "")
	horizon_json_mirror = mirror
	if row <= 0.5 and std_base != "" and not d.has("ring_lo") and not HORIZON_RING_LO.has(trk) \
			and FileAccess.file_exists(std_base + ".json"):
		var sd: Variant = JSON.parse_string(FileAccess.get_file_as_string(std_base + ".json"))
		if typeof(sd) == TYPE_DICTIONARY: row = float(sd.get("horizon_row", row))
	if d.has("ring_lo") or HORIZON_RING_LO.has(trk):      # circuit: the 3D ring's vertical placement
		var lo := float(d.get("ring_lo", HORIZON_RING_LO.get(trk, 0)))
		var hi := float(d.get("ring_hi", HORIZON_RING_HI))
		row = 1.0 + (h - 3.0) * (hi - lo) / (2.0 * hi)
		row_scale = 2.0 * hi / (h - 3.0)
	if sky_horizon == null:
		var sh := Shader.new(); sh.code = HORIZON_SHADER
		var sm := ShaderMaterial.new(); sm.shader = sh
		sky_horizon = Sky.new(); sky_horizon.sky_material = sm
	var m := sky_horizon.sky_material as ShaderMaterial
	var top := img.get_pixel(0, 0); var bottom := img.get_pixel(img.get_width() - 1, img.get_height() - 1)
	m.set_shader_parameter("horizon", ImageTexture.create_from_image(img))
	# as Color, not Vector3: only a Color gets the sRGB -> linear conversion of a source_color uniform. As a
	# Vector3 the fill came out lighter than the picture's own first rows, a visible arc above the picture.
	m.set_shader_parameter("top_color", Color(top.r, top.g, top.b))
	m.set_shader_parameter("bottom_color", Color(bottom.r, bottom.g, bottom.b))
	m.set_shader_parameter("widths_per_turn", 360.0 / span)
	m.set_shader_parameter("mirror", horizon_mirror(horizon_key, mirror, horizon_mirror_mode))
	m.set_shader_parameter("horizon_row", row)
	m.set_shader_parameter("height", h)
	horizon_row_scale = row_scale
	haze_auto_color = _horizon_haze_color(img, row)
	horizon_fov = -1.0; _set_horizon_scale(HORIZON_GAME_FOV_DEG)
	env.sky = sky_horizon
	return true

## Whether the horizon `key` ("<T>" or "<T>/<V>") is drawn mirrored: mode "on" / "off" force it, "auto" = the JSON's
## flag `json_mirror` or HORIZON_MIRROR.
static func horizon_mirror(key: String, json_mirror: bool, mode: String = "auto") -> bool:
	if mode == "on": return true
	if mode == "off": return false
	return json_mirror or bool(HORIZON_MIRROR.get(key, false))

## Panel "Horizon mirror" / --horizonmirror: re-applies the mirror flag to the horizon shown (no reload).
func _set_horizon_mirror_mode(mode: String) -> void:
	horizon_mirror_mode = mode if mode in HORIZON_MIRROR_MODES else "auto"
	if sky_horizon != null and horizon_key != "":
		(sky_horizon.sky_material as ShaderMaterial).set_shader_parameter("mirror",
			horizon_mirror(horizon_key, horizon_json_mirror, horizon_mirror_mode))

## Haze colour of a horizon picture: the mean (sRGB, as the sky shows it) of the rows HAZE_SAMPLE_ABOVE above to
## HAZE_SAMPLE_BELOW below the skyline row `row` over the whole width; keyed pixels (alpha < 0.5) are skipped.
static func _horizon_haze_color(img: Image, row: float) -> Color:
	var h := img.get_height(); var w := img.get_width()
	var r0 := clampi(int(row) - HAZE_SAMPLE_ABOVE, 0, h - 1); var r1 := clampi(int(row) + HAZE_SAMPLE_BELOW, 0, h - 1)
	var sum := Vector3.ZERO; var n := 0
	for y in range(r0, r1 + 1):
		for x in w:
			var c := img.get_pixel(x, y)
			if c.a < 0.5: continue
			sum += Vector3(c.r, c.g, c.b); n += 1
	if n == 0: return img.get_pixel(0, r0)
	sum /= float(n)
	return Color(sum.x, sum.y, sum.z)

## Bloom and haze of the selected track into the environment (and the mirror's tunnel copy): glow intensity
## GLOW_INTENSITY × LIGHT_SCENE bloom × bloom_k (glow off at 0), fog density LIGHT_SCENE haze × haze_k (fog off at 0;
## always off on the test ground), fog colour LIGHT_SCENE haze_color or the horizon's skyline colour.
func _apply_post() -> void:
	var track: String = road.track_name if road != null else ""
	var ls := light_scene(track, variant)
	var tb := float(ls.get("bloom", BLOOM_TRACK_DEFAULT))
	var gi := GLOW_INTENSITY * tb * bloom_k
	env.glow_enabled = gi > 0.0; env.glow_intensity = gi
	var th := float(ls.get("haze", HAZE_DEFAULT)) if track != "" else 0.0
	var dens := th * haze_k
	var col: Color = ls.get("haze_color", haze_auto_color)
	env.fog_enabled = dens > 0.0; env.fog_density = dens; env.fog_light_color = col
	if mirror_env != null:
		for p in ["glow_enabled", "glow_intensity", "fog_enabled", "fog_density", "fog_light_color"]:
			mirror_env.set(p, env.get(p))
	if bloom_label != null:
		bloom_label.text = "Bloom × %.2f (%sintensity %.2f)" % [bloom_k, "track × %.2f, " % tb if tb != 1.0 else "", gi]
	if haze_label != null:
		haze_label.text = "Haze × %.2f (%sdensity %.4f/m)" % [haze_k, "track %.4f, " % th if track != "" else "", dens]

## The sun of the car's clear coat glint (CarMesh.sky, COAT_SUN_GLINT in car_mesh.gd).
func _car_sun() -> void:
	CarMesh.sky = {}
	CarMesh.sky.sun_dir = sun.global_transform.basis.z.normalized()
	var sc := sun.light_color * sun.light_energy; CarMesh.sky.sun_col = Vector3(sc.r, sc.g, sc.b)
	if car_mesh != null: car_mesh.apply_sky()

## The LIGHT_SCENE entry of track `track` in texture variant `v` ("" = standard, "T", "R"): the track's entry, then
## the variant entry's preset (LIGHT_PRESETS), then the variant entry itself, field by field. {} if nothing is listed.
static func light_scene(track: String, v: String = "") -> Dictionary:
	var out: Dictionary = (LIGHT_SCENE.get(track, {}) as Dictionary).duplicate()
	if v != "" and LIGHT_SCENE.has(track + "/" + v):
		var ve: Dictionary = LIGHT_SCENE[track + "/" + v]
		if ve.has("preset"): out.merge(LIGHT_PRESETS[ve.preset], true)
		out.merge(ve, true)
	return out

## Ambient and sun of track `track` (variant `v`): AMBIENT_ENERGY / SUN_ENERGY × LIGHT_SCENE (1.0 if not listed), the
## ambient also × ak ("Ambient" slider), before the shadow contrast. Returns Vector2(ambient, sun energy).
static func scene_light(track: String, ak: float, v: String = "") -> Vector2:
	var ls := light_scene(track, v)
	return Vector2(AMBIENT_ENERGY * float(ls.get("ambient", 1.0)) * ak, SUN_ENERGY * float(ls.get("sun", 1.0)))

## Brightness factor of track `track`: LIGHT_SCENE "brightness" (1.0 if not listed) × bk ("Brightness" slider).
static func scene_brightness(track: String, bk: float, v: String = "") -> float:
	return float(light_scene(track, v).get("brightness", 1.0)) * bk

## Effective shadow contrast of track `track`: LIGHT_SCENE "contrast" (0.0 if not listed) + c (slider), in -1 ... 1.
static func scene_contrast(track: String, c: float, v: String = "") -> float:
	return clampf(float(light_scene(track, v).get("contrast", 0.0)) + c, -1.0, 1.0)

## Sun direction of the selected track and variant (LIGHT_SCENE "sun_rot", default SUN_ROTATION_DEG). Before the
## track model is loaded: the sun-facing prop shadows (_add_sun_facing_shadow) are turned to it.
func _apply_sun_dir() -> void:
	sun.rotation_degrees = sun_rot_with(_scene_sun_rot(), sun_elev_set, sun_heading_set)

## The scene's sun rotation of the selected track and variant (LIGHT_SCENE "sun_rot", default SUN_ROTATION_DEG).
func _scene_sun_rot() -> Vector3:
	var track: String = road.track_name if road != null else ""
	return light_scene(track, variant).get("sun_rot", SUN_ROTATION_DEG)

## Sun rotation `rot` (degrees) with elevation `elev` and heading `heading` (degrees) put in where they are not NAN:
## x = -elevation, y = -heading. Both NAN: `rot` unchanged (bit-exact).
static func sun_rot_with(rot: Vector3, elev: float, heading: float) -> Vector3:
	if not is_nan(elev): rot.x = -elev
	if not is_nan(heading): rot.y = -heading
	return rot

## Elevation and heading in degrees (heading 0 ... 360) of sun rotation `rot`.
static func sun_elev_heading(rot: Vector3) -> Vector2:
	return Vector2(-rot.x, fposmod(-rot.y, 360.0))

## On a track or variant change: the sun sliders back to the scene's values, or to --sunelev / --sunheading.
func _reset_sun() -> void:
	sun_elev_set = sun_elev_cli; sun_heading_set = sun_heading_cli

## Shadow contrast c (-1 ... 1) on a scene light (ambient, sun energy) for a sun at sin(elevation) = sin_el:
## Vector2(ambient', sun') with the same sun × sin_el + ambient. c > 0: ambient × (1 - SHADOW_CONTRAST_MAX_REDUCTION c);
## c < 0: ambient moved SHADOW_FLATTEN_MAX |c| of the way to L. c = 0 returns it unchanged.
## Low-sun shadow floor d (SHADOW_MIN_DEFAULT) on a scene light (ambient, sun energy) for a sun at sin(elevation) =
## sin_el: Vector2(ambient', sun') with the same L = sun × sin_el + ambient and sun' × sin_el >= d × L. Unchanged
## (bit-exact) when the sun already carries d of L, or d <= 0.
static func shadow_floor(light: Vector2, sin_el: float, d: float) -> Vector2:
	var s := maxf(sin_el, 0.01)      # (SUN_ELEV_MIN 2°: sin 0.035)
	var lit := light.y * s + light.x
	var amb := (1.0 - clampf(d, 0.0, 1.0)) * lit
	if d <= 0.0 or light.x <= amb: return light
	return Vector2(amb, (lit - amb) / s)

static func contrast_light(light: Vector2, sin_el: float, c: float) -> Vector2:
	if c == 0.0: return light
	var s := maxf(sin_el, SHADOW_CONTRAST_MIN_SIN)
	var lit := light.y * s + light.x
	var amb: float
	if c > 0.0: amb = light.x * (1.0 - SHADOW_CONTRAST_MAX_REDUCTION * minf(c, 1.0))
	else: amb = light.x + SHADOW_FLATTEN_MAX * minf(-c, 1.0) * (lit - light.x)
	return Vector2(amb, (lit - amb) / s)

## sin of the sun's elevation (its direction towards the sun, up component).
func _sun_sin_elevation() -> float:
	var b := sun.global_transform.basis if sun.is_inside_tree() else sun.basis
	return b.z.normalized().y

## Ambient and sun of the selected track (scene_light), × the brightness (scene_brightness), with the shadow contrast
## on top (scene_contrast, contrast_light), into the environment, the mirror's tunnel environment and the coat's sun
## glint. Called on a track change and by the "Ambient", "Brightness", "Shadow contrast", "Sun elevation" and "Sun
## heading" sliders (it sets the sun direction itself, _apply_sun_dir, and re-turns the prop shadows if it moved).
func _apply_light_scene() -> void:
	var track: String = road.track_name if road != null else ""
	var ls := light_scene(track, variant)
	scene_dark = bool(ls.get("dark", false))
	if car_lights != null: car_lights.scene_head = float(ls.get("head", 1.0))
	_apply_sun_dir()
	if sun.rotation_degrees != sun_shadow_rot: _turn_sun_shadows()   # only after a sun slider moved
	_sun_bias()                                                      # the depth bias follows the elevation
	var base := scene_light(track, ambient_k, variant)
	var kb := scene_brightness(track, brightness_k, variant)
	var bright := base * kb
	var ce := scene_contrast(track, shadow_contrast, variant)
	var floored := shadow_floor(bright, _sun_sin_elevation(), shadow_min * float(ls.get("shadow_min", 1.0)))
	var fin := contrast_light(floored, _sun_sin_elevation(), ce)
	env.ambient_light_energy = fin.x
	env.ambient_light_color = ls.get("ambient_color", AMBIENT_COLOR)
	sun.light_energy = fin.y
	sun.light_color = ls.get("sun_color", Color.WHITE)
	if mirror_env != null:
		mirror_env.ambient_light_energy = env.ambient_light_energy; mirror_env.ambient_light_color = env.ambient_light_color
	_car_sun()
	_apply_post()
	if ambient_label != null:
		var ka := float(ls.get("ambient", 1.0))
		ambient_label.text = "Ambient × %.2f (%s%.2f)" % [ambient_k, "track × %.2f = " % ka if ka != 1.0 else "", base.x]
	if brightness_label != null:
		var tb := scene_brightness(track, 1.0, variant)
		brightness_label.text = "Brightness × %.2f (%sambient %.2f, sun %.2f)" % [brightness_k,
			"track × %.2f, " % tb if tb != 1.0 else "", bright.x, bright.y]
	if contrast_label != null:
		var tc := scene_contrast(track, 0.0, variant)
		contrast_label.text = "Shadow contrast %+.2f (%sambient %.2f, sun %.2f)" % [shadow_contrast,
			"track %+.2f = %+.2f, " % [tc, ce] if tc != 0.0 else "", fin.x, fin.y]
	if shadow_min_label != null:
		shadow_min_label.text = "Low-sun shadow %.2f (%s)" % [shadow_min,
			"ambient %.2f, sun %.2f" % [floored.x, floored.y] if floored != bright else "not needed"]
	if sun_elev_label != null:
		var eh := sun_elev_heading(sun.rotation_degrees); var se := sun_elev_heading(_scene_sun_rot())
		sun_elev_label.text = "Sun elevation %.0f° (track %.0f°)" % [eh.x, se.x]
		sun_heading_label.text = "Sun heading %.0f° (track %.0f°)" % [eh.y, se.y]
		sun_elev_slider.set_value_no_signal(eh.x); sun_heading_slider.set_value_no_signal(eh.y)

## The game draws the picture's rows flat, HORIZON_ROW_SCALE screen rows each, around the projected horizon,
## so in angle the picture depends on the view's fov (f = 320 / tan(fov / 2)): taller in the cockpit (85°)
## than in the chase views (96°). As a sky the rows map to tan(elevation) × f / HORIZON_ROW_SCALE.
## Screen rows (of 480) per image row: HORIZON_ROW_SCALE on the open roads, 2 hi / (h - 3) on the circuits.
var horizon_fov := -1.0
var horizon_row_scale := HORIZON_ROW_SCALE
func _set_horizon_scale(fov: float) -> void:
	if sky_horizon == null or fov == horizon_fov: return
	horizon_fov = fov
	var m := sky_horizon.sky_material as ShaderMaterial
	var rpt := HORIZON_GAME_WIDTH / 2.0 / tan(deg_to_rad(fov / 2.0)) / horizon_row_scale
	var row: float = m.get_shader_parameter("horizon_row"); var h: float = m.get_shader_parameter("height")
	m.set_shader_parameter("rows_per_tan", rpt)
	# rows of the fade: from the picture's top edge (elevation atan(row / rows_per_tan)) down by the fade angle
	var top_el := atan(row / rpt)
	m.set_shader_parameter("top_fade_rows", clampf(row - tan(top_el - deg_to_rad(HORIZON_TOP_FADE_DEG)) * rpt, 0.0, h))

## The track model: the imported scene if the editor has imported it, else read at run time.
func _load_glb(path: String) -> Node3D:
	if ResourceLoader.exists(path):
		var res: Resource = load(path)
		if res is PackedScene: return (res as PackedScene).instantiate() as Node3D
	if not FileAccess.file_exists(path): return null
	var doc := GLTFDocument.new(); var st := GLTFState.new()
	if doc.append_from_file(ProjectSettings.globalize_path(path), st) != OK: return null
	return doc.generate_scene(st) as Node3D

## Texture variant (Variant selector, --variant; VARIANT_NAMES): the glb material named in tracks/<T>/var/<V>/map.json
## gets that PNG (toolkit `fam.py textures`: the converter's names and decoding, so the 001 export equals the glb's own
## textures), every other one keeps the glb's 001 texture (a variant lacks some entries: TR4 GA00, CY2 left / rite,
## TR1 R cutp). The glb's meshes and materials are shared by every load of the cached scene and _track_materials
## replaces the surface materials, so each mesh keeps its glb materials (meta "glb_mats", recorded on first sight)
## and their 001 texture (meta "tex_001"); here every surface gets its glb material back with the texture set
## explicitly, also back to 001 for the standard. Runs before _fix_alpha_materials and _track_materials, so alpha
## scissor, the emissive masks and the far-glow peaks follow the variant's textures (cached per variant). Returns the
## number of materials that got a variant texture.
func _apply_variant(root: Node, track: String) -> int:
	var tex := _variant_textures(track, variant)
	var n := 0
	var seen := {}
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var nd: Node = stack.pop_back()
		stack.append_array(nd.get_children())
		var mi := nd as MeshInstance3D
		if mi == null or mi.mesh == null: continue
		var mesh := mi.mesh
		if not mesh.has_meta("glb_mats"):
			var mats := []
			for s in mesh.get_surface_count(): mats.append(mesh.surface_get_material(s))
			mesh.set_meta("glb_mats", mats)
		var glb: Array = mesh.get_meta("glb_mats")
		for s in mesh.get_surface_count():
			var bm := glb[s] as BaseMaterial3D
			if bm == null: continue
			mesh.surface_set_material(s, bm)
			if seen.has(bm): continue
			seen[bm] = true
			if not bm.has_meta("tex_001"):
				if bm.albedo_texture == null: continue          # untextured (the glb has a few)
				bm.set_meta("tex_001", bm.albedo_texture)
			var t: Texture2D = tex.get(bm.resource_name, null)
			if t != null: n += 1
			bm.albedo_texture = t if t != null else bm.get_meta("tex_001")
	return n

## {glb material name: ImageTexture} of tracks/<T>/var/<v>/ (map.json), {} for the standard or a missing variant.
## Loaded like the editor imports the glb's textures: mipmaps, transparent edges filled (fix_alpha_border), sRGB by
## the materials (source_color); the filter (anisotropic) comes from the material. Kept for the current track.
func _variant_textures(track: String, v: String) -> Dictionary:
	if v == "": return {}
	var key := track + "/" + v
	if variant_tex.has(key): return variant_tex[key]
	var dir := "%s/%s/var/%s" % [TRACK_DIR, track, v]
	var out := {}
	var js: Variant = JSON.parse_string(FileAccess.get_file_as_string(dir + "/map.json")) if FileAccess.file_exists(dir + "/map.json") else null
	if typeof(js) == TYPE_DICTIONARY:
		var texs: Dictionary = js.get("textures", {})
		for name: String in texs:
			var img := Image.load_from_file(ProjectSettings.globalize_path(dir + "/" + str(texs[name]["file"])))
			if img == null or img.is_empty(): continue
			if img.detect_alpha() != Image.ALPHA_NONE: img.fix_alpha_edges()
			img.generate_mipmaps()
			out[name] = ImageTexture.create_from_image(img)
	for k in variant_tex.keys():           # one track's variants at a time
		if not str(k).begins_with(track + "/"): variant_tex.erase(k)
	variant_tex[key] = out
	return out

## The converter's glb marks every material opaque. The game keys roadside sprites with palette index 255
## (binary transparency), so every material whose texture has alpha gets alpha scissor. Returns the names of
## the switched materials.
## Also, for every material: no specular. The glb asks for that (KHR_materials_specular, factor 0), but
## Godot's importer ignores it and keeps 0.5, so the ground mirrored the bright sky at grazing angles and the
## distance looked hazy. And anisotropic filtering (the glb sampler gives plain trilinear), so the road and
## ground stay sharp towards the horizon.
func _fix_alpha_materials(root: Node) -> PackedStringArray:
	var switched := PackedStringArray()
	var tex_alpha := {}   # Texture2D -> bool
	var seen := {}        # Material -> true
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children(): stack.append(c)
		var mi := n as MeshInstance3D
		if mi == null or mi.mesh == null: continue
		var mats: Array[Material] = [mi.material_override]
		for s in mi.mesh.get_surface_count():
			mats.append(mi.mesh.surface_get_material(s))
			mats.append(mi.get_surface_override_material(s))
		for m in mats:
			var bm := m as BaseMaterial3D
			if bm == null or seen.has(bm): continue
			seen[bm] = true
			bm.metallic = 0.0; bm.metallic_specular = 0.0; bm.roughness = 1.0
			bm.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
			var tex := bm.albedo_texture
			if tex == null: continue
			if not tex_alpha.has(tex): tex_alpha[tex] = _texture_has_alpha(tex)
			var has_alpha: bool = tex_alpha[tex]
			if not has_alpha:
				bm.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED   # as the glb (a variant texture may differ)
				continue
			bm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
			bm.alpha_scissor_threshold = 0.5
			bm.cull_mode = BaseMaterial3D.CULL_DISABLED
			switched.append(bm.resource_name)
	return switched

func _texture_has_alpha(tex: Texture2D) -> bool:
	var img := tex.get_image()
	if img == null or img.is_empty(): return false
	if img.is_compressed():
		img = img.duplicate() as Image
		if img.decompress() != OK: return false
	return img.detect_alpha() != Image.ALPHA_NONE

## Puts TRACK_SHADER on every surface of the track model except the roadside props (prop_<i>, see TRACK_SHADER),
## one ShaderMaterial per glb material and texture variant (kept on the glb material as meta "track_mat_<V>", so a
## second load of the cached glb finds it; _apply_variant has put the glb materials back on the meshes).
## Materials listed in lights/emissive_<track>.json get the emissive variant (TRACK_EMISSION) with their entry's
## values; they are collected in emissive_mats for the "Light glow" gain (_set_glow).
func _track_materials(root: Node, track: String) -> void:
	var emit := _load_emissive(track)   # glb material name -> entry
	emissive_mats.clear()
	var shaders := {}     # alpha scissor? + 2 × emissive? -> Shader
	var done := {}        # BaseMaterial3D -> ShaderMaterial
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		var mi := n as MeshInstance3D
		if mi != null and str(mi.name).begins_with("prop_"): continue     # with its children (sun_shadow)
		for c in n.get_children(): stack.append(c)
		if mi == null or mi.mesh == null: continue
		for s in mi.mesh.get_surface_count():
			var sm := mi.mesh.surface_get_material(s) as ShaderMaterial    # already replaced (no _apply_variant)
			if sm != null and sm.has_meta("emissive") and not sm in emissive_mats: emissive_mats.append(sm)
			var bm := mi.mesh.surface_get_material(s) as BaseMaterial3D
			if bm == null or bm.albedo_texture == null: continue
			var mkey := "track_mat_" + variant
			if not done.has(bm) and bm.has_meta(mkey):         # built on an earlier load of this variant
				var cm: ShaderMaterial = bm.get_meta(mkey)
				if cm.has_meta("emissive") and not cm in emissive_mats: emissive_mats.append(cm)
				done[bm] = cm
			if not done.has(bm):
				var cut := bm.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
				var e: Dictionary = emit.get(bm.resource_name, {})
				var glow := not e.is_empty()
				var key := int(cut) + 2 * int(glow)
				if not shaders.has(key):
					var sh := Shader.new()
					sh.code = TRACK_SHADER % [TRACK_EMISSION_UNIFORMS if glow else "",
						"ALPHA = c.a; ALPHA_SCISSOR_THRESHOLD = 0.5;" if cut else "",   # as _fix_alpha_materials
						TRACK_EMISSION if glow else "", CarLights.track_light_consts()]
					shaders[key] = sh
				var m := ShaderMaterial.new(); m.shader = shaders[key]; m.resource_name = bm.resource_name
				m.set_shader_parameter("albedo_tex", bm.albedo_texture); m.set_shader_parameter("albedo_col", bm.albedo_color)
				m.set_shader_parameter("uv_scale", bm.uv1_scale); m.set_shader_parameter("uv_offset", bm.uv1_offset)
				if not e.is_empty():
					var th: Array = e.get("threshold", [0.5, 0.8])
					var box: Array = e.get("uv", [0.0, 0.0, 1.0, 1.0])
					var tint: Array = e.get("tint", [1.0, 1.0, 1.0])
					m.set_shader_parameter("emit_lum", Vector2(th[0], th[1]))
					m.set_shader_parameter("emit_box", Vector4(box[0], box[1], box[2], box[3]))
					m.set_shader_parameter("emit_tint", Vector3(tint[0], tint[1], tint[2]))
					m.set_shader_parameter("emit_strength", float(e.get("strength", 1.0)))
					m.set_shader_parameter("emit_peak", _track_peak_emission(bm.albedo_texture, Vector2(th[0], th[1]),
						Vector4(box[0], box[1], box[2], box[3])))
					m.set_meta("emissive", true)
					emissive_mats.append(m)
				done[bm] = m
				bm.set_meta(mkey, m)
			mi.mesh.surface_set_material(s, done[bm])
	_set_glow(glow_gain)

## lights/emissive_<track>.json: {"entries": [{"texture", "threshold": [lo, hi], "strength", "tint"?, "uv"?, "comment"}]}.
## "texture" is the glb material name ("background/0/12A0") or the FAM id ("0/12A0" = background/0/12A0).
## Returns material name -> entry; {} without a file.
func _load_emissive(track: String) -> Dictionary:
	var out := {}
	var path := "%s/emissive_%s.json" % [EMISSIVE_DIR, track]
	if not FileAccess.file_exists(path): return out
	var data = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not (data is Dictionary): push_warning("bad JSON: " + path); return out
	for e in data.get("entries", []):
		var t := str(e.get("texture", ""))
		if not (t.begins_with("background/") or t.begins_with("foreground/")): t = "background/" + t
		out[t] = e
	return out

## lights/emissive_<track>.json "sprites": [{"descr" | "material", "threshold": [lo, hi], "strength", "saturation"?, "uv"?,
## "comment"}]. Entries with "descr": animated descriptions; returns description -> entry; {} without a file or list.
func _load_sprite_emissive(track: String) -> Dictionary:
	var out := {}
	for e: Dictionary in _sprite_entries(track):
		if e.has("descr"): out[int(e.descr)] = e
	return out

## The static "sprites" entries (with "material", see _static_sprite_emission): glb material name -> entry.
func _load_static_sprite_emissive(track: String) -> Dictionary:
	var out := {}
	for e: Dictionary in _sprite_entries(track):
		if e.has("material") and not e.has("descr"): out[str(e.material)] = e
	return out

func _sprite_entries(track: String) -> Array:
	var path := "%s/emissive_%s.json" % [EMISSIVE_DIR, track]
	if not FileAccess.file_exists(path): return []
	var data = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not (data is Dictionary): return []
	return data.get("sprites", [])

## Emission texture of a sprite frame: rgb × smoothstep(lo, hi, max(r, g, b)) (the HSV value: neon is saturated, so
## not the luminance) × smoothstep(s_lo, s_hi, HSV saturation) if the entry has "saturation" (keeps white glints of an
## unlit lens dark), 0 outside the entry's uv box (u0, v0, u1, v1, v down), × the entry's "tint" (rgb factor 0 ... 1,
## optional: TR3's grey-green lantern glass glows warm); alpha kept.
func _sprite_emission(src: Image, e: Dictionary) -> Texture2D:
	var img := src.duplicate() as Image
	if img.is_compressed(): img.decompress()
	img.convert(Image.FORMAT_RGBA8)
	var th: Array = e.get("threshold", [0.55, 0.8])
	var box: Array = e.get("uv", [0.0, 0.0, 1.0, 1.0])
	var sat: Array = e.get("saturation", [])
	var tn: Array = e.get("tint", [1.0, 1.0, 1.0])
	var w := img.get_width(); var h := img.get_height()
	for y in h:
		for x in w:
			var c := img.get_pixel(x, y)
			var u := (x + 0.5) / w; var v := (y + 0.5) / h
			var mx := maxf(c.r, maxf(c.g, c.b))
			var m := smoothstep(float(th[0]), float(th[1]), mx)
			if sat.size() == 2: m *= smoothstep(float(sat[0]), float(sat[1]), (mx - minf(c.r, minf(c.g, c.b))) / maxf(mx, 1e-4))
			if u < float(box[0]) or u > float(box[2]) or v < float(box[1]) or v > float(box[3]): m = 0.0
			img.set_pixel(x, y, Color(c.r * m * float(tn[0]), c.g * m * float(tn[1]), c.b * m * float(tn[2]), c.a))
	return _far_glow_texture(img)

## Emission texture with both mip chains (Far glow, FAR_GLOW_DEFAULT): the mean chain (generate_mipmaps, the old
## texture) and the peak chain (_peak_mips) as meta "far_glow" [mean, peak, offset of mip 1]; the texture holds
## mean + far_glow × (peak − mean) (_compose_far_glow). Registered in far_glow_texs for the slider.
func _far_glow_texture(img: Image) -> ImageTexture:
	var peak := _peak_mips(img)
	var mean := img.duplicate() as Image
	mean.generate_mipmaps()
	var t := ImageTexture.create_from_image(mean)
	t.set_meta("far_glow", [mean.get_data(), peak.get_data(), mean.get_mipmap_offset(1) if mean.get_mipmap_count() > 0 else 0])
	t.set_meta("far_k", 0.0)
	_compose_far_glow(t)
	far_glow_texs.append(t)
	return t

## The texture's data = mean + far_glow × (peak − mean) per byte (mip 1 and below; mip 0 is the same in both).
func _compose_far_glow(t: ImageTexture) -> void:
	if not t.has_meta("far_glow") or is_equal_approx(float(t.get_meta("far_k")), far_glow): return
	var ch: Array = t.get_meta("far_glow")
	var mean: PackedByteArray = ch[0]
	var peak: PackedByteArray = ch[1]
	var d := mean
	if is_equal_approx(far_glow, 1.0): d = peak
	elif far_glow > 0.0:
		d = mean.duplicate()
		var k := far_glow
		for i in range(int(ch[2]), d.size()):
			var a := mean[i]
			d[i] = clampi(int(a + k * (peak[i] - a) + 0.5), 0, 255)
	t.update(Image.create_from_data(t.get_width(), t.get_height(), true, Image.FORMAT_RGBA8, d))
	t.set_meta("far_k", far_glow)

## Mip chain of an RGBA8 image (without mipmaps) where every level is the per-channel maximum of the source block of
## the level above (2 × 2, 3 at an odd edge) instead of the mean: a thin bright line keeps its peak value at every
## distance (Far glow). Same layout as generate_mipmaps.
static func _peak_mips(src: Image) -> Image:
	var out := src.duplicate() as Image
	out.generate_mipmaps()
	var data := out.get_data()
	var sw := src.get_width(); var sh := src.get_height()
	var prev := src.get_data()
	for lvl in range(1, out.get_mipmap_count() + 1):
		var dw := maxi(sw / 2, 1); var dh := maxi(sh / 2, 1)
		var cur := PackedByteArray(); cur.resize(dw * dh * 4)
		for y in dh:
			var y0 := y * sh / dh; var y1 := (y + 1) * sh / dh
			for x in dw:
				var x0 := x * sw / dw; var x1 := (x + 1) * sw / dw
				for c in 4:
					var mx := 0
					for yy in range(y0, y1):
						for xx in range(x0, x1):
							mx = maxi(mx, prev[(yy * sw + xx) * 4 + c])
					cur[(y * dw + x) * 4 + c] = mx
		var off := out.get_mipmap_offset(lvl)
		for i in cur.size(): data[off + i] = cur[i]
		prev = cur; sw = dw; sh = dh
	return Image.create_from_data(src.get_width(), src.get_height(), true, Image.FORMAT_RGBA8, data)

## Far glow source of an emissive track texture: texel × the TRACK_EMISSION mask (smoothstep of the sRGB luminance,
## 0 outside the uv box) per texel, sRGB, with the peak mip chain (_peak_mips). Kept on the texture (meta) for reloads.
func _track_peak_emission(tex: Texture2D, lum: Vector2, box: Vector4) -> Texture2D:
	var key := "%s %s" % [lum, box]
	var cache: Dictionary = tex.get_meta("far_peak", {})
	if cache.has(key): return cache[key]
	var img := tex.get_image()
	if img == null or img.is_empty(): return null
	img = img.duplicate() as Image
	if img.is_compressed(): img.decompress()
	img.clear_mipmaps(); img.convert(Image.FORMAT_RGBA8)
	var w := img.get_width(); var h := img.get_height()
	for y in h:
		for x in w:
			var c := img.get_pixel(x, y)
			var u := (x + 0.5) / w; var v := (y + 0.5) / h
			var m := smoothstep(lum.x, lum.y, 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b)
			if u < box.x or u > box.z or v < box.y or v > box.w: m = 0.0
			var l := c.srgb_to_linear()
			img.set_pixel(x, y, Color(l.r * m, l.g * m, l.b * m, c.a).linear_to_srgb())
	var t := ImageTexture.create_from_image(_peak_mips(img))
	cache[key] = t; tex.set_meta("far_peak", cache)
	return t

## "Light glow" gain on every emissive track material and glowing sprite (0 = no emission at all: the look without
## this feature).
func _set_glow(k: float) -> void:
	glow_gain = k
	for m in emissive_mats:
		m.set_shader_parameter("glow_gain", k); m.set_shader_parameter("mask_view", glow_view)
		m.set_shader_parameter("far_glow", far_glow)
	for ms: Array in sprite_emit_mats:
		(ms[0] as BaseMaterial3D).emission_energy_multiplier = float(ms[1]) * k

## Debug lines of the virtual road: centre (white), verges (yellow), barriers (red).
func _road_lines(r: TrackRoad) -> MeshInstance3D:
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_LINES)
	var last := r.count if r.closed else r.count - 1
	for i in last:
		var j := r.node(i + 1)
		var up := Vector3(0, 0.15, 0)
		for line in [[0.0, 0.0, Color.WHITE], [-r.verge_l[i], -r.verge_l[j], Color.YELLOW],
				[r.verge_r[i], r.verge_r[j], Color.YELLOW], [-r.barrier_l[i], -r.barrier_l[j], Color.RED],
				[r.barrier_r[i], r.barrier_r[j], Color.RED]]:
			var o0: float = line[0]; var o1: float = line[1]; var col: Color = line[2]
			st.set_color(col); st.add_vertex(r.pos[i] + r.right[i] * o0 + up)
			st.set_color(col); st.add_vertex(r.pos[j] + r.right[j] * o1 + up)
	var mi := MeshInstance3D.new(); mi.mesh = st.commit()
	var m := StandardMaterial3D.new(); m.vertex_color_use_as_albedo = true
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mi.material_override = m
	return mi

## The cockpit overlay (own canvas layer below the UI) and the mirror's viewport with its rear camera.
func _build_cockpit() -> void:
	var cl := CanvasLayer.new(); cl.layer = 0; add_child(cl)
	cockpit = Cockpit.new(); cockpit.visible = false; cl.add_child(cockpit)
	game_hud = GameHud.new(); cl.add_child(game_hud)     # over the dashboard
	mirror_vp = SubViewport.new(); mirror_vp.size = Vector2i(8, 8)
	mirror_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(mirror_vp)
	mirror_cam = Camera3D.new(); mirror_cam.keep_aspect = Camera3D.KEEP_WIDTH
	mirror_cam.fov = MIRROR_FOV_DEG; mirror_cam.far = 3000; mirror_vp.add_child(mirror_cam)
	cockpit.mirror_texture = mirror_vp.get_texture()

func _build_ui() -> void:
	_build_cockpit()
	var layer := CanvasLayer.new(); add_child(layer)
	var dbg := DebugOverlay.new(); hud = dbg.label; dbg.fps.car = car   # debug text + FPS line / graph (F3 cycles), top left
	layer.add_child(dbg)
	game_hud.debug_label = dbg   # F3 cycles it, hud.gd keeps it below the bar
	if "--nodebug" in OS.get_cmdline_user_args(): dbg.mode = 0   # debug overlay off at startup (screenshots)

	# two panels at the right edge: game settings (F1, open) and, beside it on its left, the physics panel (F2, closed)
	var box := _ui_panel_box(layer); ui_panel = box.get_parent().get_parent() as PanelContainer
	var pbox := _ui_panel_box(layer); phys_panel = pbox.get_parent().get_parent() as PanelContainer; phys_panel.visible = false
	ui_panel.visibility_changed.connect(_place_panels); _place_panels()

	car_select = OptionButton.new(); car_select.item_selected.connect(_on_car_selected)
	car_select.focus_mode = Control.FOCUS_NONE
	box.add_child(car_select)
	track_select = OptionButton.new(); track_select.item_selected.connect(_on_track_selected)
	track_select.focus_mode = Control.FOCUS_NONE
	track_select.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# texture variant of the track (_scan_variants, --variant=T|R) beside the track selector
	variant_select = OptionButton.new(); variant_select.item_selected.connect(_on_variant_selected)
	variant_select.focus_mode = Control.FOCUS_NONE
	variant_select.tooltip_text = "Variant: the game's other texture sets of this track (tracks/<T>/var/; build_assets.py)"
	var track_row := HBoxContainer.new(); track_row.add_child(track_select); track_row.add_child(variant_select)
	box.add_child(track_row)
	_scan_tracks()
	_scan_variants("")
	cam_select = OptionButton.new(); cam_select.focus_mode = Control.FOCUS_NONE
	for c in GAME_CAMS: cam_select.add_item(c[0])
	cam_select.add_item("Reloaded camera (old)")
	cam_select.select(cam_mode)
	cam_select.item_selected.connect(func(i: int) -> void: cam_mode = i)
	box.add_child(cam_select)
	# camera pan (Reloaded): orbits the chase views around the car
	var pan_label := Label.new(); pan_label.add_theme_font_size_override("font_size", 13)
	pan_label.add_theme_color_override("font_color", Color(1, 0.85, 0.3))
	box.add_child(pan_label)
	pan_slider = HSlider.new(); pan_slider.min_value = -180; pan_slider.max_value = 180; pan_slider.step = 1
	pan_slider.focus_mode = Control.FOCUS_NONE
	pan_slider.value_changed.connect(func(v: float):
		cam_pan = deg_to_rad(v)
		pan_label.text = "Camera pan: %+d° (chase views; 0 = game camera)" % int(v))
	box.add_child(pan_slider); pan_label.text = "Camera pan: +0° (chase views; 0 = game camera)"
	# Reloaded only: look back while B is held (LOOK_BACK_TIME; --nolookback = off)
	var look := CheckBox.new(); look.text = "Look back with B (chase: turn; cockpit/in-car: rear bumper cam)"
	look.focus_mode = Control.FOCUS_NONE
	look_back_on = not "--nolookback" in OS.get_cmdline_user_args(); look.button_pressed = look_back_on
	for k in ["font_color", "font_pressed_color", "font_hover_color", "font_hover_pressed_color"]:
		look.add_theme_color_override(k, Color(1, 0.85, 0.3))
	look.toggled.connect(func(on: bool) -> void: look_back_on = on)
	box.add_child(look)
	var lines := CheckBox.new(); lines.text = "Show virtual road (centre, verges, walls)"
	lines.focus_mode = Control.FOCUS_NONE
	lines.toggled.connect(func(on):
		show_road = on
		if road_lines: road_lines.visible = on)
	box.add_child(lines)
	# the game's animated roadside sprites (_collect_prop_anim); off = every prop its first frame (--staticprops)
	var anim := CheckBox.new(); anim.text = "Animated props"; anim.focus_mode = Control.FOCUS_NONE
	animated_props = not "--staticprops" in OS.get_cmdline_user_args()
	anim.button_pressed = animated_props
	anim.toggled.connect(set_animated_props)
	box.add_child(anim)

	var mode := CheckBox.new(); mode.text = "Rally mode (cheat, flag [0x4dd2c])"
	mode.focus_mode = Control.FOCUS_NONE
	mode.toggled.connect(func(on): car.mode_m = on; car._update_limits(0.0))
	box.add_child(mode)
	var nitro := CheckBox.new(); nitro.text = "NITRO cheat (flag [0x4cca0]; N + Shift: 2 s boost)"
	nitro.focus_mode = Control.FOCUS_NONE
	nitro.toggled.connect(func(on: bool) -> void: car.nitro_cheat = on)
	box.add_child(nitro)
	gearbox_check = CheckBox.new(); gearbox_check.text = "Automatic gearbox (player option +0x3e9; T, shift A / Z)"
	car.set_automatic(false)                      # default: manual gearbox (Sebastian, 2026-12-03); --auto / T / checkbox: automatic
	gearbox_check.focus_mode = Control.FOCUS_NONE; gearbox_check.button_pressed = car.auto_shift
	gearbox_check.toggled.connect(func(on: bool) -> void: car.set_automatic(on))
	box.add_child(gearbox_check)
	# driving aids, player options with the game's defaults (ABS on, traction control off); greyed out for a car
	# without them (PBS 0x334 / 0x338), as the game's menu shows N/A (_update_aid_checks)
	abs_check = CheckBox.new(); abs_check.focus_mode = Control.FOCUS_NONE; abs_check.button_pressed = car.abs_option
	abs_check.toggled.connect(func(on: bool) -> void: car.abs_option = on)
	box.add_child(abs_check)
	tc_check = CheckBox.new(); tc_check.focus_mode = Control.FOCUS_NONE; tc_check.button_pressed = car.tc_option
	tc_check.toggled.connect(func(on: bool) -> void: car.tc_option = on)
	box.add_child(tc_check)
	_update_aid_checks()
	race_check = CheckBox.new(); race_check.text = "Race simulation (finish take-over, start area)"
	race_check.focus_mode = Control.FOCUS_NONE; race_check.button_pressed = race_end.enabled
	race_check.toggled.connect(_set_race_sim)
	box.add_child(race_check)
	# fine analog steering (Enhanced patch) is on by default (Sebastian, 2026-12-03); keyboard steering x 2 and "Fix steering overflow" stay off
	car.steer_kbd_mult = 1; car.analog_fine = true
	for opt in [["Fix steering overflow (0x40e3c)", func(on: bool) -> void: car.fix_steer_overflow = on, car.fix_steer_overflow],
			["Enhanced: keyboard steering × 2 (steer=2)", func(on: bool) -> void: car.steer_kbd_mult = 2 if on else 1, false],
			["Enhanced: fine analog steering (analog)", func(on: bool) -> void: car.analog_fine = on, true]]:
		var cb := CheckBox.new(); cb.text = opt[0]; cb.focus_mode = Control.FOCUS_NONE; cb.button_pressed = opt[2]
		cb.toggled.connect(opt[1]); box.add_child(cb)

	# sound: the game's effects volume (0..127) and which view the sound code assumes
	var vol_label := Label.new(); vol_label.add_theme_font_size_override("font_size", 13)
	vol_label.add_theme_color_override("font_color", Color(1, 0.85, 0.3))
	box.add_child(vol_label)
	var vol := HSlider.new(); vol.min_value = 0; vol.max_value = 127; vol.step = 1
	vol.focus_mode = Control.FOCUS_NONE
	vol.value_changed.connect(func(v: float):
		snd.fx_volume = int(v)
		vol_label.text = "Sound effects volume: %d / 127%s" % [int(v), "  (off)" if int(v) == 0 else ""])
	box.add_child(vol); vol.value = 100
	var incar := OptionButton.new(); incar.focus_mode = Control.FOCUS_NONE
	for t in ["Sound by view (cockpit/in-car: cockpit)", "Always cockpit sound (with shift sound)",
			"Always outside sound"]:
		incar.add_item(t)
	incar.select(sound_view)
	incar.item_selected.connect(func(i: int) -> void: sound_view = i)
	box.add_child(incar)
	# HUD scale (Reloaded): size of the game HUD's tachometer and map, 1.0 = the game's (hud.gd element_scale)
	var hs_label := Label.new(); hs_label.add_theme_font_size_override("font_size", 13)
	hs_label.add_theme_color_override("font_color", Color(1, 0.85, 0.3))
	box.add_child(hs_label)
	hud_scale_slider = HSlider.new(); hud_scale_slider.min_value = GameHud.ELEMENT_SCALE_MIN
	hud_scale_slider.max_value = GameHud.ELEMENT_SCALE_MAX; hud_scale_slider.step = 0.05
	hud_scale_slider.focus_mode = Control.FOCUS_NONE
	hud_scale_slider.value_changed.connect(func(v: float):
		game_hud.element_scale = v; hs_label.text = "HUD scale: %.2f (tachometer, map; 1 = game)" % v)
	box.add_child(hud_scale_slider); hud_scale_slider.value = GameHud.ELEMENT_SCALE_DEFAULT

	# Reloaded only: fade the tunnel-dependent sounds in and out (car_sound.gd smooth_tunnel; off = the game)
	var tun := CheckBox.new(); tun.text = "Smooth tunnel sound"; tun.focus_mode = Control.FOCUS_NONE
	tun.button_pressed = snd.smooth_tunnel; tun.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tun.size_flags_stretch_ratio = 3.0
	for k in ["font_color", "font_pressed_color", "font_hover_color", "font_hover_pressed_color"]:
		tun.add_theme_color_override(k, Color(1, 0.85, 0.3))
	tun.toggled.connect(func(on: bool) -> void: snd.smooth_tunnel = on)
	var fade_label := Label.new(); fade_label.add_theme_font_size_override("font_size", 13)
	fade_label.add_theme_color_override("font_color", Color(1, 0.85, 0.3))
	var fade := HSlider.new(); fade.min_value = 0.05; fade.max_value = 1.0; fade.step = 0.05
	fade.focus_mode = Control.FOCUS_NONE; fade.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fade.size_flags_vertical = Control.SIZE_SHRINK_CENTER; fade.tooltip_text = "Tunnel sound fade time"
	fade.value = snd.tunnel_fade; fade_label.text = "%.2f s" % fade.value
	fade.value_changed.connect(func(v: float) -> void:
		snd.tunnel_fade = v
		fade_label.text = "%.2f s" % v)
	var tun_row := HBoxContainer.new(); box.add_child(tun_row)
	for w: Control in [tun, fade_label, fade]: tun_row.add_child(w)
	_add_shadow_controls(box)
	_add_sun_controls(box)
	_add_ambient_control(box)
	_add_brightness_control(box)
	_add_shadow_contrast_control(box)
	_add_tunnel_light_controls(box)
	_add_car_light_controls(box)
	_add_glow_control(box)
	_add_post_controls(box)
	_add_horizon_mirror_control(box)
	_add_render_scale_control(box)
	_add_car_look_controls(box)
	var keys := Label.new(); keys.text = "F1 = this panel · F2 = physics panel · F3 = debug overlay · F8 = HUD"
	keys.add_theme_font_size_override("font_size", 12); keys.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(keys)

	var legend := Label.new(); legend.text = "white = PBS field · yellow = Reloaded only · physics 30 Hz (EXE)"
	legend.add_theme_font_size_override("font_size", 12); pbox.add_child(legend)
	for prm in PARAMS:
		var lab := Label.new(); lab.name = "L_" + prm[0]
		lab.add_theme_font_size_override("font_size", 13)
		if not prm[5]: lab.add_theme_color_override("font_color", Color(1, 0.85, 0.3))
		pbox.add_child(lab)
		var s := HSlider.new(); s.min_value = prm[1]; s.max_value = prm[2]; s.step = prm[3]
		s.focus_mode = Control.FOCUS_NONE
		s.value_changed.connect(_on_slider.bind(prm[0]))
		pbox.add_child(s); sliders[prm[0]] = s

	var row := HBoxContainer.new(); pbox.add_child(row)
	for b in [["Reload", _reload_car], ["Reset (R)", _reset], ["Export JSON", _export]]:
		var btn := Button.new(); btn.text = b[0]; btn.focus_mode = Control.FOCUS_NONE
		btn.pressed.connect(b[1]); row.add_child(btn)
	status = Label.new(); status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status.add_theme_font_size_override("font_size", 12); pbox.add_child(status)
	_style_panel(box); _style_panel(pbox)

## Sun shadow: soft (SUN_SOFT_* blur × softness, sun angle in degrees) or the old hard values (SUN_SHADOW_*, angle 0).
func _set_soft_shadows(on: bool, softness: float, angle: float) -> void:
	RenderingServer.directional_soft_shadow_filter_set_quality(SUN_SOFT_FILTER if on else SUN_HARD_FILTER)
	var blur := maxf(SUN_SOFT_BLUR * softness, SUN_SOFT_BLUR_MIN) if on else SUN_SHADOW_BLUR
	sun.shadow_blur = blur
	sun_soft_angle = angle if on else 0.0
	_sun_bias(); _sun_softness()

## Depth bias of the sun shadow for the current blur and sun elevation: SUN_SHADOW_BIAS, raised below SUN_SHADOW_BLUR to
## keep the product with the blur, × max(1, cot(elevation) / cot(SUN_BIAS_REF_ELEV)) (low sun, see SUN_BIAS_REF_ELEV).
func _sun_bias() -> void:
	sun.shadow_bias = sun_bias_for(sun.shadow_blur, _sun_sin_elevation())

## The sun shadow's depth bias at blur `blur` and sin(elevation) `sin_el` (_sun_bias).
static func sun_bias_for(blur: float, sin_el: float) -> float:
	var s := clampf(sin_el, sin(deg_to_rad(SUN_ELEV_MIN)), 1.0)
	var cot := sqrt(1.0 - s * s) / s
	var k := maxf(1.0, cot * tan(deg_to_rad(SUN_BIAS_REF_ELEV)))
	return SUN_SHADOW_BIAS * maxf(blur, SUN_SHADOW_BLUR) / blur * k

## Sun angle for Godot that undoes its PCSS bug (SUN_SOFT_REF_M): C of the cascade that holds the car, replicating
## RendererSceneCull::_light_instance_setup_directional_shadow (frustum slice -> bounding sphere -> near plane).
func _sun_softness() -> void:
	if sun_soft_angle <= 0.0 or cam == null or body == null or not cam.is_inside_tree() or not body.is_inside_tree():
		sun.light_angular_distance = 0.0; return
	var z := sun.global_transform.basis.z.normalized()
	var ct := cam.global_transform
	var depth := -(ct.affine_inverse() * body.global_position).z      # the car's depth in the view
	var near := cam.near; var far := minf(sun.directional_shadow_max_distance, cam.far)
	var ends := [near]
	for f: float in [sun.directional_shadow_split_1, sun.directional_shadow_split_2, sun.directional_shadow_split_3]:
		ends.append(near + f * (far - near))
	ends.append(far)
	var i := 0
	while i < 3 and depth >= ends[i + 1]: i += 1
	var d0: float = ends[maxi(i - 1, 0)] if sun.directional_shadow_blend_splits else ends[i]
	var d1: float = ends[i + 1]
	var pr := cam.get_camera_projection()
	var tx := 1.0 / pr.x.x; var ty := 1.0 / pr.y.y                  # tan of the half fov across and up
	var pts: Array[Vector3] = []
	var center := Vector3.ZERO
	for d: float in [d0, d1]:
		for sx: float in [-1.0, 1.0]:
			for sy: float in [-1.0, 1.0]:
				var p := ct * Vector3(sx * d * tx, sy * d * ty, -d); pts.append(p); center += p
	center /= 8.0
	var radius := 0.0
	for p in pts: radius = maxf(radius, center.distance_to(p))
	var size := float(ProjectSettings.get_setting("rendering/lights_and_shadows/directional_shadow/size", 4096))
	radius *= size / (size - 2.0)
	var c := z.dot(center) + radius + sun.directional_shadow_pancake_size - z.dot(body.global_position)
	var k := SUN_SOFT_REF_M / maxf(absf(c + z.dot(ct.origin)), SUN_SOFT_MIN_M)
	sun.light_angular_distance = minf(rad_to_deg(atan(tan(deg_to_rad(sun_soft_angle)) * k)), SUN_SOFT_MAX_DEG)

## Sun shadow range d in m with splits and fade scaled from the 80 m values (formula at SUN_SHADOW_MAX_DISTANCE).
func _set_shadow_distance(d: float) -> void:
	var r := d / SUN_SHADOW_REF_DISTANCE
	sun.directional_shadow_max_distance = d
	sun.directional_shadow_split_1 = SUN_SHADOW_SPLITS.x * pow(r, SUN_SHADOW_SPLIT_EXP.x - 1.0)
	sun.directional_shadow_split_2 = SUN_SHADOW_SPLITS.y * pow(r, SUN_SHADOW_SPLIT_EXP.y - 1.0)
	sun.directional_shadow_split_3 = SUN_SHADOW_SPLITS.z * pow(r, SUN_SHADOW_SPLIT_EXP.z - 1.0)
	sun.directional_shadow_fade_start = 1.0 - SUN_SHADOW_FADE_M / d

## Game panel: "Soft shadows" checkbox, the softness slider (0 ... 2 × SUN_SOFT_BLUR) and the sun angle slider.
func _add_shadow_controls(box: VBoxContainer) -> void:
	var soft := CheckBox.new(); soft.focus_mode = Control.FOCUS_NONE
	var k := HSlider.new(); k.min_value = 0.0; k.max_value = 2.0; k.step = 0.05; k.value = SUN_SOFT_DEFAULT_K
	k.focus_mode = Control.FOCUS_NONE
	k.tooltip_text = "Shadow blur × k (default %.2f; the sun angle has its own slider)" % SUN_SOFT_DEFAULT_K
	var al := Label.new(); al.add_theme_font_size_override("font_size", 13)
	var an := HSlider.new(); an.min_value = 0.0; an.max_value = SUN_ANGLE_MAX_DEG; an.step = 0.01
	an.value = SUN_SOFT_ANGLE_DEG; an.focus_mode = Control.FOCUS_NONE
	an.size_flags_horizontal = Control.SIZE_EXPAND_FILL; an.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	an.tooltip_text = ("Sun angle (shadows soften with distance from the caster, PCSS; default %.2f°).\n"
		+ "Corrected for a Godot bug: the same softness everywhere on the track.") % SUN_SOFT_ANGLE_DEG
	al.tooltip_text = an.tooltip_text; al.mouse_filter = Control.MOUSE_FILTER_PASS
	var apply := func(_v = null) -> void:
		k.editable = soft.button_pressed; an.editable = soft.button_pressed
		_set_soft_shadows(soft.button_pressed, k.value, an.value)
		soft.text = "Soft shadows (blur × %.2f)" % k.value; al.text = "Sun angle %.2f°" % an.value
	var args := OS.get_cmdline_user_args()
	soft.button_pressed = not "--hardshadows" in args
	for a in args:
		if a.begins_with("--softness="): k.value = float(a.substr(11))
		if a.begins_with("--sunangle="): an.value = float(a.substr(11))
	soft.toggled.connect(apply); k.value_changed.connect(apply); an.value_changed.connect(apply)
	apply.call()   # (a Range outside the tree emits no value_changed)
	box.add_child(soft); box.add_child(k)
	# one row: "Shadow distance 350 m" + slider (80 m = the old range)
	var dl := Label.new(); dl.add_theme_font_size_override("font_size", 13)
	var ds := HSlider.new(); ds.min_value = SUN_SHADOW_DIST_MIN; ds.max_value = SUN_SHADOW_DIST_MAX; ds.step = 10.0
	ds.focus_mode = Control.FOCUS_NONE; ds.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ds.size_flags_vertical = Control.SIZE_SHRINK_CENTER; ds.tooltip_text = "Sun shadow range (80 m = old)"
	var dist := func(v: float) -> void:
		_set_shadow_distance(v); dl.text = "Shadow distance %d m" % v
	ds.value = SUN_SHADOW_MAX_DISTANCE
	for a in args:
		if a.begins_with("--shadowdist="): ds.value = float(a.substr(13))
	ds.value_changed.connect(dist); dist.call(ds.value)   # (a Range outside the tree emits no value_changed)
	var drow := HBoxContainer.new(); box.add_child(drow); drow.add_child(dl); drow.add_child(ds)
	var arow := HBoxContainer.new(); box.add_child(arow); arow.add_child(al); arow.add_child(an)

## Game panel, light group (Reloaded only): "Sun elevation" (SUN_ELEV_MIN ... _MAX degrees) and "Sun heading"
## (0 ... 359 degrees, the horizon picture's sense: sun_rot.y = -heading) sliders, step 1. They start at the scene's
## sun_rot (LIGHT_SCENE incl. the variant, else SUN_ROTATION_DEG) and go back to it on every track or variant change
## (_reset_sun). --sunelev=<deg> / --sunheading=<deg> replace the scene's value on every track (they persist across
## track changes like the other options; the slider then resets to the option's value). Moving one turns the sun
## live and re-runs _apply_light_scene (contrast_light with the new elevation, mirror environment, the coat's glint,
## bloom / haze) and turns the props' sun-facing shadow copies (_turn_sun_shadows): the same as that sun_rot in
## LIGHT_SCENE. Labels: the value and the scene's value.
func _add_sun_controls(box: VBoxContainer) -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--sunelev="): sun_elev_cli = clampf(float(a.substr(10)), SUN_ELEV_MIN, SUN_ELEV_MAX)
		if a.begins_with("--sunheading="): sun_heading_cli = fposmod(float(a.substr(13)), 360.0)
	_reset_sun()
	var mk := func(lo: float, hi: float, tip: String, on_change: Callable) -> Array:
		var l := Label.new(); l.add_theme_font_size_override("font_size", 13)
		l.add_theme_color_override("font_color", Color(1, 0.85, 0.3))
		var sl := HSlider.new(); sl.min_value = lo; sl.max_value = hi; sl.step = 1.0
		sl.focus_mode = Control.FOCUS_NONE; sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		sl.tooltip_text = tip; l.tooltip_text = tip; l.mouse_filter = Control.MOUSE_FILTER_PASS
		sl.value_changed.connect(on_change)
		var row := HBoxContainer.new(); box.add_child(row); row.add_child(l); row.add_child(sl)
		return [l, sl]
	var e: Array = mk.call(SUN_ELEV_MIN, SUN_ELEV_MAX,
		"Sun height above the horizon in degrees (track = the scene's value; reset on a track change).\n"
		+ "Sun and ambient energy stay the scene's: a level surface gets L = sun × sin(elevation) + ambient (lower = darker)",
		func(v: float) -> void: sun_elev_set = v; _apply_light_scene())
	var h: Array = mk.call(0.0, 359.0,
		"Sun direction in degrees as in the horizon picture (0 = its x = 0, growing with x; reset on a track change)",
		func(v: float) -> void: sun_heading_set = v; _apply_light_scene())
	sun_elev_label = e[0]; sun_elev_slider = e[1]; sun_heading_label = h[0]; sun_heading_slider = h[1]
	_apply_light_scene()

## Game panel, light group (Reloaded only): "Ambient" slider, 0 ... AMBIENT_K_MAX × the track's ambient (LIGHT_SCENE),
## default 1, --ambient=<k>; applied at once (_apply_light_scene). The label shows the resulting ambient energy.
func _add_ambient_control(box: VBoxContainer) -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--ambient="): ambient_k = clampf(float(a.substr(10)), 0.0, AMBIENT_K_MAX)
	ambient_label = Label.new(); ambient_label.add_theme_font_size_override("font_size", 13)
	ambient_label.add_theme_color_override("font_color", Color(1, 0.85, 0.3))
	var sl := HSlider.new(); sl.min_value = 0.0; sl.max_value = AMBIENT_K_MAX; sl.step = 0.05; sl.value = ambient_k
	sl.focus_mode = Control.FOCUS_NONE; sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sl.tooltip_text = "Ambient light × k on top of the track's own value (1 = default; base %.2f)" % AMBIENT_ENERGY
	sl.value_changed.connect(func(v: float) -> void: ambient_k = v; _apply_light_scene())
	var row := HBoxContainer.new(); box.add_child(row); row.add_child(ambient_label); row.add_child(sl)
	_apply_light_scene()

## Game panel, light group (Reloaded only): "Brightness" slider BRIGHTNESS_K_MIN ... _MAX × the track's brightness
## (LIGHT_SCENE), default 1, --brightness=<k>; scales sun and ambient together (same contrast); applied at once
## (_apply_light_scene). The label shows the resulting ambient and sun energy before the shadow contrast.
func _add_brightness_control(box: VBoxContainer) -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--brightness="): brightness_k = clampf(float(a.substr(13)), BRIGHTNESS_K_MIN, BRIGHTNESS_K_MAX)
	brightness_label = Label.new(); brightness_label.add_theme_font_size_override("font_size", 13)
	brightness_label.add_theme_color_override("font_color", Color(1, 0.85, 0.3))
	var sl := HSlider.new(); sl.min_value = BRIGHTNESS_K_MIN; sl.max_value = BRIGHTNESS_K_MAX; sl.step = 0.05
	sl.value = brightness_k
	sl.focus_mode = Control.FOCUS_NONE; sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sl.tooltip_text = "Sun and ambient × k together on top of the track's own brightness (1 = default; contrast unchanged)"
	brightness_label.tooltip_text = sl.tooltip_text; brightness_label.mouse_filter = Control.MOUSE_FILTER_PASS
	sl.value_changed.connect(func(v: float) -> void: brightness_k = v; _apply_light_scene())
	var row := HBoxContainer.new(); box.add_child(row); row.add_child(brightness_label); row.add_child(sl)
	_apply_light_scene()

## Game panel, light group (Reloaded only): "Shadow contrast" slider -1 ... 1 (SHADOW_CONTRAST_MAX_REDUCTION,
## SHADOW_FLATTEN_MAX), default 0, --shadowcontrast=<c>; added to the track's LIGHT_SCENE contrast; applied at once
## (_apply_light_scene). The label shows the final ambient and sun energy.
func _add_shadow_contrast_control(box: VBoxContainer) -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shadowcontrast="): shadow_contrast = clampf(float(a.substr(17)), -1.0, 1.0)
	contrast_label = Label.new(); contrast_label.add_theme_font_size_override("font_size", 13)
	contrast_label.add_theme_color_override("font_color", Color(1, 0.85, 0.3))
	var sl := HSlider.new(); sl.min_value = -1.0; sl.max_value = 1.0; sl.step = 0.05; sl.value = shadow_contrast
	sl.focus_mode = Control.FOCUS_NONE; sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sl.tooltip_text = ("c > 0, darker shadows: ambient × (1 - %.1f c); c < 0, weaker shadows: ambient + %.1f |c| × (L - ambient);\n"
		+ "the sun set so that a level sunlit surface keeps its brightness L (0 = default look)") % [
		SHADOW_CONTRAST_MAX_REDUCTION, SHADOW_FLATTEN_MAX]
	contrast_label.tooltip_text = sl.tooltip_text; contrast_label.mouse_filter = Control.MOUSE_FILTER_PASS
	sl.value_changed.connect(func(v: float) -> void: shadow_contrast = v; _apply_light_scene())
	var row := HBoxContainer.new(); box.add_child(row); row.add_child(contrast_label); row.add_child(sl)
	_add_shadow_min_control(box)
	_apply_light_scene()

## Game panel, light group: "Low-sun shadow" d (0 ... SHADOW_MIN_MAX, default SHADOW_MIN_DEFAULT, --shadowmin=<d>):
## the sun carries at least d of a level sunlit surface's brightness L (shadow_floor, before the shadow contrast).
func _add_shadow_min_control(box: VBoxContainer) -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shadowmin="): shadow_min = clampf(float(a.substr(12)), 0.0, SHADOW_MIN_MAX)
	shadow_min_label = Label.new(); shadow_min_label.add_theme_font_size_override("font_size", 13)
	shadow_min_label.add_theme_color_override("font_color", Color(1, 0.85, 0.3))
	var sl := HSlider.new(); sl.min_value = 0.0; sl.max_value = SHADOW_MIN_MAX; sl.step = 0.05; sl.value = shadow_min
	sl.focus_mode = Control.FOCUS_NONE; sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sl.tooltip_text = ("Low sun: the sun carries at least this part of a level sunlit surface's brightness L\n"
		+ "(ambient <= (1 - d) L, L unchanged; shadows at least that much darker before the shadow contrast;\n"
		+ "0 = off, default %.2f; a sun at 50° carries 0.60)") % SHADOW_MIN_DEFAULT
	shadow_min_label.tooltip_text = sl.tooltip_text; shadow_min_label.mouse_filter = Control.MOUSE_FILTER_PASS
	sl.value_changed.connect(func(v: float) -> void: shadow_min = v; _apply_light_scene())
	var row := HBoxContainer.new(); box.add_child(row); row.add_child(shadow_min_label); row.add_child(sl)

## Game panel, in the light group below the sun / shadow rows (Reloaded only): "Tunnel lights" at the lamps painted
## in the tunnels (track_lights.gd; --nolights = off), their "Light strength" slider (--lightstrength=<k>) and the
## "Light distance" slider (TrackLights.distance, 0.5 ... 2 × the fade distances FADE_NEAR 150 m / FADE_FAR 250 m;
## --lightdistance=<k> as a factor, or <m> > 10 as the full-energy distance in metres), "Car shadows from lights"
## (TrackLights.shadow_count 0 ... SHADOW_MAX 16, default 8, --lightshadows=<n>), "Light shadow threshold"
## (TrackLights.shadow_min 0 ... SHADOW_MIN_MAX, default SHADOW_MIN_SCORE 0.05, --lightshadowmin=<f>) and "Light shadow
## opacity" (TrackLights.shadow_opacity 0 ... 1, default 0.8, --lightshadowopacity=<f>).
func _add_tunnel_light_controls(box: VBoxContainer) -> void:
	var args := OS.get_cmdline_user_args()
	TrackLights.enabled = not "--nolights" in args
	for a in args:
		if a.begins_with("--lightstrength="): TrackLights.strength = clampf(float(a.substr(16)), 0.0, 2.0)
		if a.begins_with("--lightdistance="):
			var v := float(a.substr(16))
			if v > 10.0: v /= TrackLights.FADE_NEAR                   # metres of full energy
			TrackLights.distance = clampf(v, TrackLights.DISTANCE_MIN, TrackLights.DISTANCE_MAX)
		if a.begins_with("--lightshadows="): TrackLights.shadow_count = clampi(int(a.substr(15)), 0, TrackLights.SHADOW_MAX)
		if a.begins_with("--lightshadowopacity="): TrackLights.shadow_opacity = clampf(float(a.substr(21)), 0.0, 1.0)
		if a.begins_with("--lightshadowmin="): TrackLights.shadow_min = clampf(float(a.substr(17)), 0.0, TrackLights.SHADOW_MIN_MAX)
	var lights := CheckBox.new(); lights.text = "Tunnel lights (at the lamps painted in the tunnels)"
	lights.focus_mode = Control.FOCUS_NONE; lights.button_pressed = TrackLights.enabled
	for k in ["font_color", "font_pressed_color", "font_hover_color", "font_hover_pressed_color"]:
		lights.add_theme_color_override(k, Color(1, 0.85, 0.3))
	lights.toggled.connect(func(on: bool) -> void: TrackLights.enabled = on)
	box.add_child(lights)
	var ll := Label.new(); ll.add_theme_font_size_override("font_size", 13)
	ll.add_theme_color_override("font_color", Color(1, 0.85, 0.3))
	var ls := HSlider.new(); ls.min_value = 0.0; ls.max_value = 2.0; ls.step = 0.05; ls.value = TrackLights.strength
	ls.focus_mode = Control.FOCUS_NONE; ls.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ls.size_flags_vertical = Control.SIZE_SHRINK_CENTER; ls.tooltip_text = "Energy of the tunnel lights (1 = default)"
	var set_ls := func(v: float) -> void: TrackLights.strength = v; ll.text = "Light strength × %.2f" % v
	ls.value_changed.connect(set_ls); set_ls.call(ls.value)
	var lrow := HBoxContainer.new(); box.add_child(lrow); lrow.add_child(ll); lrow.add_child(ls)
	var dl := Label.new(); dl.add_theme_font_size_override("font_size", 13)
	dl.add_theme_color_override("font_color", Color(1, 0.85, 0.3))
	var ds := HSlider.new(); ds.min_value = TrackLights.DISTANCE_MIN; ds.max_value = TrackLights.DISTANCE_MAX; ds.step = 0.05
	ds.value = TrackLights.distance
	ds.focus_mode = Control.FOCUS_NONE; ds.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ds.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	ds.tooltip_text = ("How far the lights reach full energy (× %.0f m, fading out to × %.0f m). Beyond about 1.4 the pool of %d " \
		+ "lights can run out on the busiest track (CY3): the nearest lamps keep their light, the farthest go dark") % [
		TrackLights.FADE_NEAR, TrackLights.FADE_FAR, TrackLights.POOL_SIZE]
	dl.tooltip_text = ds.tooltip_text; dl.mouse_filter = Control.MOUSE_FILTER_PASS
	var set_ds := func(v: float) -> void:
		TrackLights.distance = v
		dl.text = "Light distance %.0f m (to %.0f m)" % [TrackLights.fade_near(), TrackLights.fade_far()]
	ds.value_changed.connect(set_ds); set_ds.call(ds.value)
	var drow := HBoxContainer.new(); box.add_child(drow); drow.add_child(dl); drow.add_child(ds)
	var sl := Label.new(); sl.add_theme_font_size_override("font_size", 13)
	sl.add_theme_color_override("font_color", Color(1, 0.85, 0.3))
	var ss := HSlider.new(); ss.min_value = 0; ss.max_value = TrackLights.SHADOW_MAX; ss.step = 1
	ss.value = TrackLights.shadow_count
	ss.focus_mode = Control.FOCUS_NONE; ss.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ss.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	ss.tooltip_text = ("The lights contributing most at the car cast a shadow of the car (only the car casts; 0 = off,\n"
		+ "default 8; only lights above the threshold; fades in / out over %.1f s)") % TrackLights.SHADOW_FADE_TIME
	sl.tooltip_text = ss.tooltip_text; sl.mouse_filter = Control.MOUSE_FILTER_PASS
	var set_ss := func(v: float) -> void:
		TrackLights.shadow_count = int(v); sl.text = "Car shadows from lights %d" % int(v)
	ss.value_changed.connect(set_ss); set_ss.call(ss.value)
	var srow := HBoxContainer.new(); box.add_child(srow); srow.add_child(sl); srow.add_child(ss)
	var tl := Label.new(); tl.add_theme_font_size_override("font_size", 13)
	tl.add_theme_color_override("font_color", Color(1, 0.85, 0.3))
	var ts := HSlider.new(); ts.min_value = 0.0; ts.max_value = TrackLights.SHADOW_MIN_MAX; ts.step = 0.01
	ts.value = TrackLights.shadow_min
	ts.focus_mode = Control.FOCUS_NONE; ts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ts.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	ts.tooltip_text = ("A light casts the car's shadow only if it contributes at least this at the car\n"
		+ "(energy × falloff; 1 = a unit light at 1 m; default %.2f)") % TrackLights.SHADOW_MIN_SCORE
	tl.tooltip_text = ts.tooltip_text; tl.mouse_filter = Control.MOUSE_FILTER_PASS
	var set_ts := func(v: float) -> void:
		TrackLights.shadow_min = v; tl.text = "Light shadow threshold %.2f" % v
	ts.value_changed.connect(set_ts); set_ts.call(ts.value)
	var trow := HBoxContainer.new(); box.add_child(trow); trow.add_child(tl); trow.add_child(ts)
	var ol := Label.new(); ol.add_theme_font_size_override("font_size", 13)
	ol.add_theme_color_override("font_color", Color(1, 0.85, 0.3))
	var ops := HSlider.new(); ops.min_value = 0.0; ops.max_value = 1.0; ops.step = 0.05; ops.value = TrackLights.shadow_opacity
	ops.focus_mode = Control.FOCUS_NONE; ops.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ops.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	ops.tooltip_text = "Opacity of the car's shadows from the lights (1 = the light is fully blocked)"
	ol.tooltip_text = ops.tooltip_text; ol.mouse_filter = Control.MOUSE_FILTER_PASS
	var set_os := func(v: float) -> void:
		TrackLights.shadow_opacity = v; ol.text = "Light shadow opacity %.2f" % v
	ops.value_changed.connect(set_os); set_os.call(ops.value)
	var orow := HBoxContainer.new(); box.add_child(orow); orow.add_child(ol); orow.add_child(ops)

## Game panel, light group below the track lights (Reloaded only, car_lights.gd): "Headlights" Auto / On / Off
## (CarLights.mode, --headlights=auto|on|off; Auto = on in the LIGHT_SCENE "dark" scenes and in tunnels), "Headlight
## strength" (CarLights.head_strength 0 ... 2, --headlightstrength=<k>: beams and lens glow), "Headlight range"
## (CarLights.head_range HEAD_RANGE_MIN ... _MAX m, --headlightrange=<m>), "Tail light glow" (CarLights.tail_strength
## 0 ... 2, --tailglow=<k>: tail glow and the red light behind the car) and "Brake light glow" (CarLights.brake_strength
## 0 ... 2, --brakeglow=<k>).
func _add_car_light_controls(box: VBoxContainer) -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--headlights="): CarLights.mode = maxi(["auto", "on", "off"].find(a.substr(13).to_lower()), 0)
		if a.begins_with("--headlightstrength="): CarLights.head_strength = clampf(float(a.substr(20)), 0.0, 2.0)
		if a.begins_with("--headlightrange="):
			CarLights.head_range = clampf(float(a.substr(17)), CarLights.HEAD_RANGE_MIN, CarLights.HEAD_RANGE_MAX)
		if a.begins_with("--tailglow="): CarLights.tail_strength = clampf(float(a.substr(11)), 0.0, 2.0)
		if a.begins_with("--brakeglow="): CarLights.brake_strength = clampf(float(a.substr(12)), 0.0, 2.0)
	var yellow := Color(1, 0.85, 0.3)
	var l := Label.new(); l.add_theme_font_size_override("font_size", 13)
	l.add_theme_color_override("font_color", yellow); l.text = "Headlights"
	var ob := OptionButton.new(); ob.focus_mode = Control.FOCUS_NONE
	ob.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for t in ["Auto (dark scenes and tunnels)", "On", "Off"]: ob.add_item(t)
	ob.select(CarLights.mode)
	ob.tooltip_text = "The car's headlights and tail lights. Auto: on in the dark scenes (every T variant, TR3, TR4, TR7)\nand in tunnels (faded with the tunnel amount). Brake lights glow on every track"
	l.tooltip_text = ob.tooltip_text; l.mouse_filter = Control.MOUSE_FILTER_PASS
	ob.item_selected.connect(func(i: int) -> void: CarLights.mode = i)
	var row := HBoxContainer.new(); box.add_child(row); row.add_child(l); row.add_child(ob)
	var mk := func(lo: float, hi: float, step: float, v: float, tip: String, on_change: Callable) -> void:
		var sl := Label.new(); sl.add_theme_font_size_override("font_size", 13)
		sl.add_theme_color_override("font_color", yellow)
		var s := HSlider.new(); s.min_value = lo; s.max_value = hi; s.step = step; s.value = v
		s.focus_mode = Control.FOCUS_NONE; s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		s.tooltip_text = tip; sl.tooltip_text = tip; sl.mouse_filter = Control.MOUSE_FILTER_PASS
		s.value_changed.connect(func(x: float) -> void: sl.text = on_change.call(x))
		sl.text = on_change.call(v)
		var r := HBoxContainer.new(); box.add_child(r); r.add_child(sl); r.add_child(s)
	mk.call(0.0, 2.0, 0.05, CarLights.head_strength, "Headlight beams and lens glow (1 = default)",
		func(x: float) -> String: CarLights.head_strength = x; return "Headlight strength × %.2f" % x)
	mk.call(CarLights.HEAD_RANGE_MIN, CarLights.HEAD_RANGE_MAX, 5.0, CarLights.head_range,
		"Where the headlight beams end (spot range, %.0f m = default)" % CarLights.HEAD_RANGE,
		func(x: float) -> String: CarLights.head_range = x; return "Headlight range %.0f m" % x)
	mk.call(0.0, 2.0, 0.05, CarLights.tail_strength, "Tail light glow with the lights on and its red light on the road (1 = default)",
		func(x: float) -> String: CarLights.tail_strength = x; return "Tail light glow × %.2f" % x)
	mk.call(0.0, 2.0, 0.05, CarLights.brake_strength, "Brake light glow and its red light on the road, every track (1 = default)",
		func(x: float) -> String: CarLights.brake_strength = x; return "Brake light glow × %.2f" % x)

## Game panel, light group below "Light strength" (Reloaded only): "Light glow" slider 0 ... 2, default 1, --glow=<k>:
## the gain of the emissive painted lights (lights/emissive_<T>.json, TRACK_EMISSION); 0 = the look without them.
## --glowview shows their mask in magenta.
func _add_glow_control(box: VBoxContainer) -> void:
	var args := OS.get_cmdline_user_args()
	glow_view = "--glowview" in args
	for a in args:
		if a.begins_with("--glow="): glow_gain = clampf(float(a.substr(7)), 0.0, 2.0)
	var gl := Label.new(); gl.add_theme_font_size_override("font_size", 13)
	gl.add_theme_color_override("font_color", Color(1, 0.85, 0.3))
	var gs := HSlider.new(); gs.min_value = 0.0; gs.max_value = 2.0; gs.step = 0.05; gs.value = glow_gain
	gs.focus_mode = Control.FOCUS_NONE; gs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gs.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	gs.tooltip_text = "Glow of the lights painted into the track textures (1 = default, 0 = off);\nthe car reflects them"
	gl.tooltip_text = gs.tooltip_text; gl.mouse_filter = Control.MOUSE_FILTER_PASS
	var set_g := func(v: float) -> void: _set_glow(v); gl.text = "Light glow × %.2f" % v
	gs.value_changed.connect(set_g); set_g.call(gs.value)
	var row := HBoxContainer.new(); box.add_child(row); row.add_child(gl); row.add_child(gs)
	_add_far_glow_control(box)

## Game panel, below "Light glow" (Reloaded only): "Far glow" slider 0 ... FAR_GLOW_MAX, default FAR_GLOW_DEFAULT,
## --farglow=<k>: how far the emission of the painted lights and glowing sprites is pulled from the mean towards the
## peak mip chain (FAR_GLOW_DEFAULT), so far thin lights keep their brightness and halo; 0 = the old look.
func _add_far_glow_control(box: VBoxContainer) -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--farglow="): far_glow = clampf(float(a.substr(10)), 0.0, FAR_GLOW_MAX)
	var fl := Label.new(); fl.add_theme_font_size_override("font_size", 13)
	fl.add_theme_color_override("font_color", Color(1, 0.85, 0.3))
	var fs := HSlider.new(); fs.min_value = 0.0; fs.max_value = FAR_GLOW_MAX; fs.step = 0.05; fs.value = far_glow
	fs.focus_mode = Control.FOCUS_NONE; fs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fs.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	fs.tooltip_text = "Keeps far thin lights (obelisks, tubes, neon 100 ... 500 m away) bright, so they bloom too\n(1 = default, 0 = the old look: they fade into their dark surroundings); near lights are unchanged"
	fl.tooltip_text = fs.tooltip_text; fl.mouse_filter = Control.MOUSE_FILTER_PASS
	var set_f := func(v: float) -> void: far_glow = v; fl.text = "Far glow × %.2f" % v; _set_far_glow(v)
	fs.value_changed.connect(set_f); set_f.call(fs.value)
	var row := HBoxContainer.new(); box.add_child(row); row.add_child(fl); row.add_child(fs)

## "Far glow" on the track materials (uniform) and the sprite textures (composed per byte: TR4's 32 textures
## about 20 ms).
func _set_far_glow(k: float) -> void:
	far_glow = k
	for m in emissive_mats: m.set_shader_parameter("far_glow", k)
	for t in far_glow_texs: _compose_far_glow(t)

## Game panel, light group below "Light glow" (Reloaded only): "Bloom" slider 0 ... BLOOM_K_MAX (default 1, --bloom=<k>)
## × the track's bloom (glow intensity, 0 = glow off) and "Haze" slider 0 ... HAZE_K_MAX (default 1, --haze=<k>)
## × the track's haze density (0 = fog off); applied at once (_apply_post).
func _add_post_controls(box: VBoxContainer) -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--bloom="): bloom_k = clampf(float(a.substr(8)), 0.0, BLOOM_K_MAX)
		if a.begins_with("--haze="): haze_k = clampf(float(a.substr(7)), 0.0, HAZE_K_MAX)
	var mk := func(lo: float, hi: float, v: float, tip: String, on_change: Callable) -> Label:
		var l := Label.new(); l.add_theme_font_size_override("font_size", 13)
		l.add_theme_color_override("font_color", Color(1, 0.85, 0.3))
		var sl := HSlider.new(); sl.min_value = lo; sl.max_value = hi; sl.step = 0.05; sl.value = v
		sl.focus_mode = Control.FOCUS_NONE; sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		sl.tooltip_text = tip; l.tooltip_text = tip; l.mouse_filter = Control.MOUSE_FILTER_PASS
		sl.value_changed.connect(on_change)
		var row := HBoxContainer.new(); box.add_child(row); row.add_child(l); row.add_child(sl)
		return l
	bloom_label = mk.call(0.0, BLOOM_K_MAX, bloom_k,
		"Halo around the bright HDR lights (emissive lamps, neon, the car's sun glint) × the track's bloom;\n0 = off. Sky and sunlit surfaces stay below the threshold",
		func(v: float) -> void: bloom_k = v; _apply_post())
	haze_label = mk.call(0.0, HAZE_K_MAX, haze_k,
		"Distance haze (depth fog) × the track's density, in the colour of the horizon at the skyline;\n0 = off. The horizon picture itself is not fogged",
		func(v: float) -> void: haze_k = v; _apply_post())
	_apply_post()

## Game panel, light group below "Haze" (Reloaded only): "Horizon mirror" Auto / On / Off (--horizonmirror=auto|on|off,
## default auto): Auto = the horizon JSON's mirror flag (the EXE's table) or the HORIZON_MIRROR override (CL3, TR1,
## TR2, TR6 T); On / Off force it for the horizon shown. Applied at once (_set_horizon_mirror_mode).
func _add_horizon_mirror_control(box: VBoxContainer) -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--horizonmirror="): _set_horizon_mirror_mode(a.substr(16).to_lower())
	var l := Label.new(); l.add_theme_font_size_override("font_size", 13)
	l.add_theme_color_override("font_color", Color(1, 0.85, 0.3)); l.text = "Horizon mirror"
	var ob := OptionButton.new(); ob.focus_mode = Control.FOCUS_NONE
	ob.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for t in ["Auto (game table + overrides)", "On", "Off"]: ob.add_item(t)
	ob.select(HORIZON_MIRROR_MODES.find(horizon_mirror_mode))
	ob.tooltip_text = "Draw every second width of the 180° horizon picture mirrored.\nAuto: the game's per-track flag (TR3, TR5, TR7) and the T pictures of CL3, TR1, TR2 (half a sun at the edge) and TR6"
	l.tooltip_text = ob.tooltip_text; l.mouse_filter = Control.MOUSE_FILTER_PASS
	ob.item_selected.connect(func(i: int) -> void: _set_horizon_mirror_mode(HORIZON_MIRROR_MODES[i]))
	var row := HBoxContainer.new(); box.add_child(row); row.add_child(l); row.add_child(ob)

## Game panel, light group below "Light glow" (Reloaded only): "Render scale" slider 0.5 ... 1 (step 0.05), default 1,
## --renderscale=<f>: the 3D scene is rendered at f × the window's pixels and scaled up bilinearly
## (Viewport.scaling_3d_scale); the 2D UI (HUD, panels, overlay) stays at full resolution. 1 = unchanged rendering.
## For slow GPUs; project.godot has allow_hidpi off, so a Retina screen already renders at the logical window size.
func _add_render_scale_control(box: VBoxContainer) -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--renderscale="): render_scale = clampf(float(a.substr(14)), 0.5, 1.0)
	var rl := Label.new(); rl.add_theme_font_size_override("font_size", 13)
	rl.add_theme_color_override("font_color", Color(1, 0.85, 0.3))
	var rs := HSlider.new(); rs.min_value = 0.5; rs.max_value = 1.0; rs.step = 0.05; rs.value = render_scale
	rs.focus_mode = Control.FOCUS_NONE; rs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rs.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	rs.tooltip_text = "3D resolution × f, scaled up bilinearly (1 = full resolution); the UI stays sharp"
	rl.tooltip_text = rs.tooltip_text; rl.mouse_filter = Control.MOUSE_FILTER_PASS
	var vp := get_viewport()
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	var set_r := func(v: float) -> void:
		render_scale = v; vp.scaling_3d_scale = v; rl.text = "Render scale × %.2f" % v
	rs.value_changed.connect(set_r); set_r.call(rs.value)
	var row := HBoxContainer.new(); box.add_child(row); row.add_child(rl); row.add_child(rs)

## Game panel: "Car materials" (CarMesh.materials_on; --nocarmat), "Reflect scenery" (CarMesh.scenery, default on; --noscenery)
## and the reflection strength slider 0 ... 2 (--reflect=<k>); the paint's clear coat "Coat" 0 ... 1 (--coat=<k>) and
## base roughness "Paint roughness" 0 ... 1 (--roughness=<k>); --matview shows the material classes.
func _add_car_look_controls(box: VBoxContainer) -> void:
	var args := OS.get_cmdline_user_args()
	CarMesh.materials_on = not "--nocarmat" in args
	CarMesh.scenery = not "--noscenery" in args
	CarMesh.matview = "--matview" in args
	for a in args:
		if a.begins_with("--reflect="): CarMesh.reflect_strength = clampf(float(a.substr(10)), 0.0, 2.0)
		if a.begins_with("--coat="): CarMesh.coat_strength = clampf(float(a.substr(7)), 0.0, 1.0)
		if a.begins_with("--roughness="): CarMesh.paint_roughness = clampf(float(a.substr(12)), 0.0, 1.0)
	var refresh := func() -> void:
		if car_mesh != null: car_mesh.apply_look()
	var mat := CheckBox.new(); mat.text = "Car materials"; mat.button_pressed = CarMesh.materials_on
	mat.toggled.connect(func(on: bool) -> void: CarMesh.materials_on = on; refresh.call())
	var sce := CheckBox.new(); sce.text = "Reflect scenery"; sce.button_pressed = CarMesh.scenery
	sce.toggled.connect(func(on: bool) -> void: CarMesh.scenery = on; refresh.call())
	for cb: CheckBox in [mat, sce]: cb.focus_mode = Control.FOCUS_NONE; box.add_child(cb)    # one per line: two do not fit the panel
	var rl := Label.new(); rl.add_theme_font_size_override("font_size", 13)
	var rs := HSlider.new(); rs.min_value = 0.0; rs.max_value = 2.0; rs.step = 0.05; rs.value = CarMesh.reflect_strength
	rs.focus_mode = Control.FOCUS_NONE; rs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rs.size_flags_vertical = Control.SIZE_SHRINK_CENTER; rs.tooltip_text = "Car reflection strength (1 = default)"
	var set_k := func(v: float) -> void:
		CarMesh.reflect_strength = v; rl.text = "Reflections × %.2f" % v; refresh.call()
	rs.value_changed.connect(set_k); set_k.call(rs.value)
	var rrow := HBoxContainer.new(); box.add_child(rrow); rrow.add_child(rl); rrow.add_child(rs)
	# the paint's clear coat and its base roughness, 0 ... 1
	_look_slider(box, "Coat", CarMesh.coat_strength, "Clear coat of the paint (%.2f = default)" % CarMesh.MAT_PARAMS.paint[3],
			func(v: float) -> void: CarMesh.coat_strength = v; refresh.call())
	_look_slider(box, "Paint roughness", CarMesh.paint_roughness,
			"Roughness of the paint under the clear coat (%.2f = default)" % CarMesh.MAT_PARAMS.paint[0],
			func(v: float) -> void: CarMesh.paint_roughness = v; refresh.call())

## A labelled 0 ... 1 slider row of the car look controls; `apply` gets the value.
func _look_slider(box: VBoxContainer, text: String, value: float, tip: String, apply: Callable) -> void:
	var lb := Label.new(); lb.add_theme_font_size_override("font_size", 13)
	var sl := HSlider.new(); sl.min_value = 0.0; sl.max_value = 1.0; sl.step = 0.01; sl.value = value
	sl.focus_mode = Control.FOCUS_NONE; sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sl.size_flags_vertical = Control.SIZE_SHRINK_CENTER; sl.tooltip_text = tip
	var set_v := func(v: float) -> void:
		lb.text = "%s %.2f" % [text, v]; apply.call(v)
	sl.value_changed.connect(set_v); set_v.call(sl.value)
	var row := HBoxContainer.new(); box.add_child(row); row.add_child(lb); row.add_child(sl)

## Panels: PANEL_W px wide, fonts PANEL_SCALE of Godot's default 16 px and of the labels' own sizes.
const PANEL_W := 280.0
const PANEL_SCALE := 0.75

## A panel (PanelContainer > ScrollContainer > VBoxContainer) on the layer, full height; returns the box.
func _ui_panel_box(layer: CanvasLayer) -> VBoxContainer:
	var panel := PanelContainer.new()
	var th := Theme.new(); th.default_font_size = roundi(16 * PANEL_SCALE); panel.theme = th
	panel.anchor_left = 1.0; panel.anchor_right = 1.0; panel.anchor_bottom = 1.0
	panel.offset_top = 8; panel.offset_bottom = -8
	layer.add_child(panel)
	var scroll := ScrollContainer.new(); panel.add_child(scroll)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var box := VBoxContainer.new(); box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(box)
	return box

## Smaller labels (PANEL_SCALE) and long texts wrapped instead of cut at the panel's right edge.
func _style_panel(box: Control) -> void:
	for c in box.find_children("*", "Control", true, false):
		if c is Label and (c as Label).has_theme_font_size_override("font_size"):
			c.add_theme_font_size_override("font_size", roundi((c as Label).get_theme_font_size("font_size") * PANEL_SCALE))
		if c is CheckBox: (c as CheckBox).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		if c is OptionButton: (c as OptionButton).clip_text = true

## Game settings panel at the right edge; the physics panel on its left, or at the edge while the other is hidden.
## Both start below the game HUD's bar, like the debug overlay (GameHud.bar_bottom, per frame from _process).
func _place_panels() -> void:
	var top := 8.0 + (game_hud.bar_bottom() if game_hud != null else 0.0)
	ui_panel.offset_left = -8 - PANEL_W; ui_panel.offset_right = -8; ui_panel.offset_top = top
	var x := -(PANEL_W + 8.0) if ui_panel.visible else 0.0
	phys_panel.offset_left = -8 - PANEL_W + x; phys_panel.offset_right = -8 + x; phys_panel.offset_top = top

func _scan_cars() -> void:
	car_files.clear(); car_select.clear()
	var d := DirAccess.open(CAR_DIR)
	if d:
		for f in d.get_files():
			if f.ends_with(".json") and not f.ends_with("_tuned.json"): car_files.append(f)
	car_files.sort()
	for f in car_files: car_select.add_item(f.get_basename())
	if car_files.is_empty():
		status.text = "No cars in cars/. Export them first:\npython3 toolkit/nfsse/pbs.py export <CARSPECS> cars"
		_sync_sliders()
	else:
		var i := maxi(car_files.find("DVIPER.json"), 0)
		car_select.select(i); _on_car_selected(i)

func _on_car_selected(i: int) -> void:
	var txt := FileAccess.get_file_as_string(CAR_DIR + "/" + car_files[i])
	var data = JSON.parse_string(txt)
	if typeof(data) != TYPE_DICTIONARY:
		status.text = "Cannot read JSON: " + car_files[i]; return
	car.load_pbs(data)
	cam_heading = car.heading
	_sync_sliders()
	_update_aid_checks()
	status.text = "%s loaded" % car.car_name
	var no_sound := snd.load_car(car.car_name)       # reloads the sound banks for this car
	if no_sound != "": status.text += "\n" + no_sound
	var no_dash := cockpit.load_car(car, car.car_name)   # and the dashboard of the cockpit view
	if no_dash != "": status.text += "\n" + no_dash
	var no_model := _load_body(car.car_name)             # and its 3D model
	if no_model != "": status.text += "\n" + no_model
	if game_hud.hint != "": status.text += "\n" + game_hud.hint

## ABS / traction control checkboxes: enabled only for a car that has the aid (PBS 0x334 / 0x338).
func _update_aid_checks() -> void:
	if abs_check == null: return
	abs_check.disabled = not car.abs_pbs; tc_check.disabled = not car.tc_pbs
	abs_check.text = "ABS (player option, PBS 0x334)%s" % ("" if car.abs_pbs else ": not on this car")
	tc_check.text = "Traction control (player option, PBS 0x338)%s" % ("" if car.tc_pbs else ": not on this car")

func _reload_car() -> void:
	if car_select.selected >= 0: _on_car_selected(car_select.selected)

func _sync_sliders() -> void:
	for k in sliders:
		if car.p.has(k): sliders[k].set_value_no_signal(car.p[k]); _label(k)

func _label(k: String) -> void:
	for prm in PARAMS:
		if prm[0] == k:
			var l: Label = sliders[k].get_parent().get_node("L_" + k)
			l.text = "%s: %s" % [prm[4], str(snappedf(car.p[k], prm[3]))]

func _on_slider(v: float, k: String) -> void:
	car.p[k] = v; _label(k)

func _export() -> void:
	var c := car.to_pbs()
	if c.is_empty(): status.text = "No PBS car loaded."; return
	var path := CAR_DIR + "/" + car.car_name + "_tuned.json"
	var f := FileAccess.open(path, FileAccess.WRITE); f.store_string(JSON.stringify(c, " "))
	f.close()
	status.text = "Written: %s\npython3 toolkit/nfsse/pbs.py build cars/%s_tuned.json %s.PBS" % [
		ProjectSettings.globalize_path(path), car.car_name, car.car_name]

func _input_axis() -> Array:
	var thr := Input.get_action_strength("throttle")
	var brk := Input.get_action_strength("brake")
	var st := Input.get_action_strength("left") - Input.get_action_strength("right")
	# steering device as in the game: keys (0x483e4) or joystick (0x4853c); the last one used wins
	if st != 0.0: steer_pad = false
	if Input.get_connected_joypads().size() > 0:
		var j := Input.get_connected_joypads()[0]
		var ax := -Input.get_joy_axis(j, JOY_AXIS_LEFT_X)
		if abs(ax) > 0.05: steer_pad = true
		if steer_pad: st = ax
		thr = max(thr, Input.get_joy_axis(j, JOY_AXIS_TRIGGER_RIGHT))
		brk = max(brk, Input.get_joy_axis(j, JOY_AXIS_TRIGGER_LEFT))
	else:
		steer_pad = false
	if shot_frames >= 0 and shot_seg >= 0:   # screenshot on a track segment: short run, straight on
		thr = 1.0 if shot_frames < 60 and not shot_stand and not shot_brake else 0.0; st = shot_steer; steer_pad = false
		if shot_brake and shot_released < 0: brk = 1.0
	elif shot_frames >= 0:   # scripted run for the screenshot: accelerate, then turn
		thr = 1.0; st = 0.6 if shot_frames > 240 else 0.0; steer_pad = false
	car.steer_analog = steer_pad
	return [thr, brk, st]

var cam_heading := 0.0       # camera heading (camera struct +0x78), follows the car's heading
var cam_mode := 3            # game camera mode = index into GAME_CAMS; GAME_CAMS.size() = the old Reloaded camera
var cam_seg := 0             # the camera's own track segment (camera struct +0x38)
var cam_shake := 0.0         # [0x4ba20], pitch shake of the cockpit view in game angle units (1/256 circle)
var cam_select: OptionButton
var cam_pan := 0.0           # Reloaded: chase views orbit the car by this angle (radians; positive = counter-clockwise
							 # seen from above, the camera swings out to the car's right)
var pan_slider: HSlider
var look_back_on := true     # Reloaded: B looks back (LOOK_BACK_TIME); panel checkbox, --nolookback = off
var look_back_t := 0.0       # chase views' turn, 0 = forward ... 1 = backwards (linear; eased in _update_camera)
var hud_scale_slider: HSlider   # game panel: GameHud.element_scale (--hudscale=<0.4..1>)
var steer_pad := false       # steering with the gamepad's left stick (the game's joystick path)
var gearbox_check: CheckBox  # automatic / manual gearbox (T)
var abs_check: CheckBox      # player options ABS / traction control
var tc_check: CheckBox

## Simulation runs in the car's own fixed 30 Hz ticks; stepped here per rendered frame.
func _simulate(dt: float) -> void:
	if Input.is_action_just_pressed("reset"): _reset()
	# nitro (0x3ed8e): with the NITRO cheat checkbox on, N + Shift starts a boost (the game's N + B alternative and
	# its B + R + W combination with the automatic are not wired in Reloaded: B is the look-back key)
	car.nitro_keys = Input.is_physical_key_pressed(KEY_N) and Input.is_physical_key_pressed(KEY_SHIFT)
	if Input.is_action_just_pressed("gearbox"): gearbox_check.button_pressed = not car.auto_shift   # calls set_automatic
	car.handbrake = Input.is_action_pressed("handbrake")     # the race take-over (race_end.gd) overrides it per tick
	var i := _input_axis()
	snd.horn = Input.is_action_pressed("horn")
	snd.set_listener(cam.transform, body.position)      # camera distance / angle for the sound (0x7fb58)
	# shift key held (the car acts on a new press, 0x48714): 1 = down (Z), 2 = up (A)
	var shift := 2 if Input.is_action_pressed("shift_up") else (1 if Input.is_action_pressed("shift_down") else 0)
	var resets := race_end.void_resets
	race_end.step(car, dt, i[0], i[1], i[2], shift)     # = car.step, unless the game takes the car over
	if race_end.void_resets != resets: _reset()          # the car left the road: the rest of the reset (camera, HUD)

## Race simulation (Reloaded option, default off): the game's race logic: the ends of the open roads
## (race_end.gd: finish take-over 0x10180, start-area hold) and the race start (race_start.gd: race clock,
## countdown with the start lights, shift keys ignored until the green light, start camera). Switching it on
## starts a race: back to the start with the countdown.
func _set_race_sim(on: bool) -> void:
	race_end.enabled = on; race_start.enabled = on
	if on: _reset()
	else: race_start.end_intro()

## Back to the start: the origin of the test ground or the start of the track.
func _reset() -> void:
	race_end.reset(car); car.reset(); skid_live.clear(); cam_heading = car.heading; cam_seg = car.segment; cam_shake = 0.0   # 0x2f23e
	if car_mesh != null: car_mesh.reset_suspension()
	game_hud.reset()
	race_start.reset(car)          # race clock 0; with the race simulation the countdown and the start camera

## Orientation of the car body: heading, tilted onto the road plane (`up`).
func _body_basis(h: float, up: Vector3) -> Basis:
	var fwd := Vector3(sin(h), 0, cos(h))
	fwd = (fwd - up * fwd.dot(up)).normalized()
	return Basis(up.cross(fwd), up, fwd)

## Skid marks under the condition of 0x671dc (car_model.gd: skid_f / skid_r per axle), drawn under the drawn
## tyres: per wheel a strip from the contact patch's centre (wheel centre x, z of the car model, moved inboard
## by half the tyre width; without a model the old box's axles) on the drawn (interpolated) body, so the mark
## ends exactly under the tyre and never ahead of it. The live piece of each wheel stretches from its start to
## the tyre every frame and is closed after SKID_PIECE_LEN (the next starts there): a continuous strip. The
## steered front wheels keep the contact at the wheel centre (the patch does not move with the steer). Called after the body is placed.
func _skid_marks() -> void:
	var mm := skid_mm.multimesh
	var t := body.transform
	var n := t.basis.y.normalized()
	for w in _skid_wheels():
		var key: String = w[0]
		if not (car.skid_f if w[1] else car.skid_r):
			skid_live.erase(key); continue
		var p: Vector3 = t * (w[2] as Vector3) + n * SKID_LIFT
		var live: Array = skid_live.get(key, [])
		if live.is_empty() or (live[1] as Vector3).distance_to(p) > SKID_PIECE_MAX:   # new strip (or a jump)
			live = _skid_piece(key, p)
		var a: Vector3 = live[1]
		var d := p - a; d -= n * d.dot(n)
		var l := d.length()
		var dir := d / l if l > 1e-4 else t.basis.z.normalized()
		mm.set_instance_transform(live[0], Transform3D(Basis(n.cross(dir).normalized() * float(w[3]), n, dir * l),
				(a + p) * 0.5))
		if l >= SKID_PIECE_LEN: _skid_piece(key, p)       # closed; the next piece starts at the tyre

## Starts a new live piece of wheel `key` at `p` (zero length until the next frame stretches it).
func _skid_piece(key: String, p: Vector3) -> Array:
	var mm := skid_mm.multimesh
	var live := [skid_i, p]; skid_live[key] = live
	mm.set_instance_transform(skid_i, Transform3D(Basis.from_scale(Vector3.ZERO), p))
	skid_i = (skid_i + 1) % mm.instance_count
	mm.visible_instance_count = mm.instance_count if skid_i == 0 else maxi(mm.visible_instance_count, skid_i)
	return live

## The wheels for the skid marks: [key, front, contact point in the body frame (on the road), tyre width].
func _skid_wheels() -> Array:
	var r := []
	if car_mesh != null and not car_mesh.wheels.is_empty():
		for k in car_mesh.wheels:
			var w: Dictionary = car_mesh.wheels[k]
			var c: Vector3 = w.centre; var wd := float(w.width)
			var sx := signf(c.x) if c.x != 0.0 else 1.0
			r.append([k, bool(w.front), Vector3(c.x - sx * wd / 2.0, 0, c.z), wd])
		return r
	for k in ["fl", "fr", "rl", "rr"]:
		r.append([k, k[0] == "f", Vector3(SKID_BOX_X * (1.0 if k[1] == "l" else -1.0), 0,
				SKID_BOX_Z * (1.0 if k[0] == "f" else -1.0)), CarMesh.TYRE_WIDTH_DEFAULT])
	return r

func _process(dt: float) -> void:
	_simulate(dt)
	var rp := car.render_pos(); var rh := car.render_heading()
	body.position = Vector3(rp.x, car.render_height(), rp.y)
	if road != null: body.basis = car.render_basis(rh)     # height, pitch and roll of the car (0x38808)
	else: body.basis = _body_basis(rh, Vector3.UP)
	_skid_marks()
	if road != null and road.knocked != prop_drawn: _draw_props()
	_animate_props()
	_update_camera(dt, rh)
	_sun_softness()                                         # after the camera (SUN_SOFT_REF_M)
	game_hud.step(dt, car, road, not cockpit.visible)       # tachometer and map outside the cockpit view
	_place_panels()                                         # below the HUD's bar (start lights, F8)
	_tunnel_light(dt)
	if car_mesh != null: car_mesh.update(car, dt, cam)      # after the camera: lean, low-poly, wheel side
	else:
		for w in body.get_children():
			if w.name.begins_with("wheel_f"): w.rotation.y = deg_to_rad(car.steer_eff * 360.0 / 256.0)
	_car_lights(dt)
	var d := car.dbg
	var gname := "%s (%s; A/Z shift, T)" % [car.gear_name(), "auto" if car.auto_shift else "manual"]
	hud.text = "%s   %3d km/h   Gear %s   %5d rpm%s\nSlip angle F %5.1f°  R %5.1f°   Grip usage F %3d%%  R %3d%%\nGrip limit F %4.1f  R %4.1f m/s²   Long. %5.1f  Lat. %5.1f m/s²   Yaw %5.1f°/s\nSteering %s %5.1f  effective %5.1f (1/256 circle)%s%s\n%s\nArrows/WASD · R = reset · H = horn · C = view · B = look back · F1 = settings · F2 = physics · F3 = this text / FPS graph · F8 = HUD · gamepad" % [
		car.car_name, int(car.v_long * 3.6), gname, int(car.rpm), "  [Rally]" if car.mode_m else "",
		d.get("slip_f", 0.0), d.get("slip_r", 0.0), int(d.get("sat_f", 0.0) * 100), int(d.get("sat_r", 0.0) * 100),
		d.get("lim_f", 0.0), d.get("lim_r", 0.0), d.get("ax", 0.0), d.get("ay", 0.0), rad_to_deg(car.yaw_rate),
		"pad" if car.steer_analog else "keys", car.steer, car.steer_eff,
		"   Squeal" if car.squeal else "", "   Skid marks" if car.skid_f or car.skid_r else "", _track_hud()]
	if shot_frames >= 0:
		shot_frames += 1
		if shot_frames > 60: fps_acc += Vector2(dt, 1.0)      # --print-fps: mean frame time from frame 60 on
		var due := shot_frames == ((shot_at if shot_at > 0 else 120) if shot_seg >= 0 else 330)
		if shot_brake: due = car.v_long < 50.0 / 3.6 or shot_frames == 3000
		if shot_brake and shot_release >= 0:
			if due and shot_released < 0: shot_released = shot_frames
			due = shot_released >= 0 and shot_frames == shot_released + shot_release
		if shot_air > 0: due = car.air_ticks >= shot_air or shot_frames == 600
		elif shot_air < 0: due = car.air_ticks < 0 or shot_frames == 600
		if due:
			if fps_acc.y > 0.0 and "--print-fps" in OS.get_cmdline_user_args():
				print("FPS %.1f (%.2f ms, %d frames)" % [fps_acc.y / fps_acc.x, 1000.0 * fps_acc.x / fps_acc.y, int(fps_acc.y)])
			for a in OS.get_cmdline_user_args():
				if a.begins_with("--shot="):
					get_viewport().get_texture().get_image().save_png(a.substr(7))
			get_tree().quit()

## Camera of the selected view: the game's modes 0 ... 3 as read from the EXE (0x136b0; see the consts at the
## top and toolkit/docs/EXE.md "Camera" / "Cockpit view"), or the old Reloaded camera. Also what goes with the view:
## the car body (hidden in the views from the driver's seat), the dashboard, the mirror and the sound.
func _update_camera(dt: float, rh: float) -> void:
	if Input.is_action_just_pressed("panel"): ui_panel.visible = not ui_panel.visible
	if Input.is_action_just_pressed("physics_panel"): phys_panel.visible = not phys_panel.visible
	if Input.is_action_just_pressed("view"):
		# the game's view key (mode table +0x24): 0, 1, 2, 3, (10 = the move back into the seat), 0
		cam_mode = 0 if cam_mode >= CAM_COCKPIT_FALLBACK else cam_mode + 1
		cam_select.select(cam_mode)
		race_start.end_intro()                           # the game: mode 8 -> view key -> mode 0
	if race_start.intro:
		look_back_t = 0.0
		_start_camera(); return
	var mode := cam_mode
	if mode == CAM_COCKPIT and not cockpit.loaded(): mode = CAM_COCKPIT_FALLBACK   # no dashboard export
	# crash: [0x65c98] = 60 (0x1d7db) makes the camera leave the views from inside the car (0x14aa9)
	if car.crashed and (mode == CAM_COCKPIT or mode == CAM_IN_CAR): mode = CAM_COCKPIT_FALLBACK
	var inside := mode == CAM_COCKPIT or mode == CAM_IN_CAR
	# Reloaded: look back (LOOK_BACK_TIME): the bumper camera for the views from the seat, else the chase turn
	var back := look_back_on and Input.is_action_pressed("look_back")
	var bumper := back and inside
	look_back_t = move_toward(look_back_t, 1.0 if back and not inside else 0.0, dt / LOOK_BACK_TIME)
	var look := PI * smoothstep(0.0, 1.0, look_back_t)
	body.visible = not inside
	cockpit.visible = mode == CAM_COCKPIT and not bumper
	mirror_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS if cockpit.visible else SubViewport.UPDATE_DISABLED
	snd.in_car = inside if sound_view == 0 else sound_view == 1
	if mode >= GAME_CAMS.size():
		# old Reloaded camera: follows only the smoothed heading, fixed distance and height
		cam.projection = Camera3D.PROJECTION_PERSPECTIVE; cam.fov = OLD_CAM_FOV
		_set_horizon_scale(GAME_CAM_FOV_DEG)
		cam_heading = lerp_angle(cam_heading, rh, 1.0 - exp(-6.0 * dt))
		var fwd := Vector3(sin(cam_heading + cam_pan + look), 0, cos(cam_heading + cam_pan + look))
		cam.position = body.position - fwd * 9.0 + Vector3(0, 3.5, 0)
		cam.look_at(body.position + fwd * 4.0 + Vector3(0, 1.0, 0))
		return
	_game_projection(CAM_IN_CAR if bumper else mode)
	if inside:
		# type 0: fixed in the car with its heading, pitch and roll, no easing (0x13780 ... 0x1387c, 0x140ef)
		cam_heading = rh; cam_seg = car.segment
		var cb := Basis(Vector3.UP, rh) * Basis(Vector3.RIGHT, -car.pitch) * Basis(Vector3(0, 0, 1), car.roll)
		if bumper:
			# Reloaded: rear bumper camera, looking backwards along the car's -z (no PI turn as below)
			var l: float = car.model_box.z if car.model_box != Vector3.ZERO else float(car.pbs.get("length", 4.4))
			cam.position = body.position + cb * Vector3(0, BUMPER_CAM_HEIGHT, -(l / 2.0 + BUMPER_CAM_GAP))
			cam.basis = cb
			return
		var o: Vector3 = GAME_CAMS[mode][1]
		if mode == CAM_COCKPIT: o.y = float(car.pbs.get("menu_36c", o.y))   # eye height PBS 0x36c (0x147b2)
		cam.position = body.position + cb * o
		# the view angles get offsets the position does not (camera +0x5c / +0x64, 0x1378c ... 0x137ee):
		# pitch + lean +0x369 + shake [0x4ba20] - body shake, roll + lean +0x365 / 2 - body shake. Game angles
		# are the negated Reloaded ones, the body shake (car.shake_*) is already in Reloaded radians.
		if mode == CAM_COCKPIT: cam_shake = _cockpit_shake()
		var u := CarModel.ANGLE_UNIT
		var dp := -(car.lean_pitch / 65536.0 + cam_shake) * u - car.shake_pitch
		var dr := -(car.lean_roll / 131072.0) * u - car.shake_roll
		cam.basis = Basis(Vector3.UP, rh) * Basis(Vector3.RIGHT, -(car.pitch + dp)) * Basis(Vector3(0, 0, 1), car.roll + dr) \
				* Basis(Vector3.UP, PI)
		if cockpit.visible: _update_mirror()
		return
	# heading += (car heading - heading) >> 3 per update (0x13cd1)
	cam_heading = lerp_angle(cam_heading, rh, 1.0 - pow(1.0 - GAME_CAM_EASE, dt * GAME_CAM_RATE))
	# offset in the car frame (Reloaded: x left, y up, z forward), turned by the car's pitch and roll and the
	# camera heading (0x13544); the camera looks along the same frame, pitch × 1.25 (0x1409c). Reloaded: the pan
	# turns the offset and the view heading together about the vertical, so the car keeps its place in the frame.
	var yaw := Basis(Vector3.UP, cam_heading + cam_pan + look)   # Reloaded: + the look-back turn
	# Reloaded: level while the car tumbles in a crash (the body's angles would turn the view upside down)
	var cpitch := 0.0 if car.crashed else car.pitch
	var tilt := Basis(Vector3(0, 0, 1), 0.0 if car.crashed else car.roll)
	var off: Vector3 = GAME_CAMS[mode][1]
	var p := body.position + yaw * Basis(Vector3.RIGHT, -cpitch) * tilt * off
	if road != null:
		# slope term (0x13dbe): + sin(k × slope) × z offset / 2, slope interpolated over the segment,
		# k = 1.5 downhill and 0.75 uphill: higher behind the car downhill, lower uphill
		var n0 := road.node(car.segment); var n1 := road.node(car.segment + 1)
		var len := maxf(Vector2(road.pos[n1].x - road.pos[n0].x, road.pos[n1].z - road.pos[n0].z).length(), 0.01)
		var f := clampf(road.along(car.segment, car.pos) / len, 0.0, 1.0)
		var sl := lerpf(road.slope[n0], road.slope[n1], f)
		p.y += 0.5 * sin(sl * (0.75 if sl > 0.0 else 1.5)) * off.z * cos(cam_pan + look)   # along the car only
		# keep the camera between the track's invisible walls (0x13eb7 ... 0x14067): its own segment, and the
		# offset across the road clamped to the barrier distances of that node
		var d := car.segment - cam_seg
		if road.closed: d = posmod(d + (road.count >> 1), road.count) - (road.count >> 1)
		if absi(d) > 16: cam_seg = car.segment
		cam_seg = road.track_segment(cam_seg, Vector2(p.x, p.z))
		var nc := road.node(cam_seg)
		var lat := road.lateral(cam_seg, Vector2(p.x, p.z))
		var cl := clampf(lat, -road.barrier_l[nc], road.barrier_r[nc])
		if cl != lat:
			var h := road.heading[nc]
			p.x += -cos(h) * (cl - lat); p.z += sin(h) * (cl - lat)
	cam.position = p
	cam.basis = yaw * Basis(Vector3.RIGHT, -cpitch * GAME_CAM_PITCH_SCALE) * tilt * Basis(Vector3.UP, PI)

## Start camera of the race simulation (race_start.gd, the game's camera mode 8): from 38 m behind and 9 m up
## towards the driver's eye, then the selected view. Drawn like the chase views (view object fov 96).
func _start_camera() -> void:
	body.visible = true; cockpit.visible = false
	mirror_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	snd.in_car = false if sound_view == 0 else sound_view == 1
	_game_projection(RaceStart.INTRO_FOV_MODE)
	cam.transform = race_start.intro_transform(car, body.position, car._acc * CarModel.TICK)
	cam_heading = car.heading; cam_seg = car.segment

## Pitch shake of the cockpit view (0x316af), computed in the dashboard draw 0x31684, which runs per frame
## and only in camera mode 0: mode 1 keeps the last value. While the landing counter [0x4ba24] is above 1
## -0.5 units; else on a surface with the traction flag (car +0x4a6) above 1 m/s rand(128) x 256 - 64
## (16.16, 0 ... 0.5 units, up to 0.7 degrees); else 0.
func _cockpit_shake() -> float:
	if car.land_shake > 1: return -0.5
	if car.surf_flag != 0 and absf(car.v_long) > 1.0: return (randi_range(0, 127) * 256 - 64) / 65536.0
	return 0.0

## Projection centre row of the cockpit view on the 640x480 screen: view record 0 gets
## y = trunc((PBS 0x370 - 108) × 480 / 200) (0x147cf ... 0x14855), its centre is y + 480 / 2.
func cockpit_centre_row() -> float:
	var v := int(car.pbs.get("menu_370", 108))
	@warning_ignore("integer_division")
	return 240.0 + float(((v - 108) * 480) / 200)

## The game's projection for view `mode`: f = 320 / tan(fov / 2) px across the 640-wide 4:3 frame (square
## pixels), centre at (320, row) of that frame. The frame is the cockpit's 4:3 art rectangle in the cockpit
## view, else the window height with the width 4/3 of it centred (Hor+: wider windows see more at the sides).
## Godot: an off-centre frustum, keep height; near-plane height and offset scale with near / f.
func _game_projection(mode: int) -> void:
	var hfov: float = GAME_CAMS[mode][2]
	var row: float = cockpit_centre_row() if mode == CAM_COCKPIT else float(GAME_CAMS[mode][3])
	var vs := get_viewport().get_visible_rect().size
	var frame := Rect2((vs.x - vs.y * 4.0 / 3.0) * 0.5, 0.0, vs.y * 4.0 / 3.0, vs.y)
	if mode == CAM_COCKPIT: frame = cockpit.art_rect()
	var k := frame.size.y / 480.0
	var f := 320.0 / tan(deg_to_rad(hfov) / 2.0) * k            # focal length in window pixels
	var c := frame.position + Vector2(320.0, row) * k            # projection centre in window pixels
	var n := cam.near
	cam.keep_aspect = Camera3D.KEEP_HEIGHT
	cam.set_frustum(vs.y * n / f, Vector2(vs.x * 0.5 - c.x, c.y - vs.y * 0.5) * n / f, n, cam.far)
	_set_horizon_scale(hfov)

## The mirror's viewport gets the size of the mirror rectangle in window pixels; its camera sits at the driver's
## eye and looks back (Cockpit draws the picture reversed left to right).
func _update_mirror() -> void:
	var r := cockpit.mirror_rect()
	var sz := Vector2i(maxi(roundi(r.size.x), 1), maxi(roundi(r.size.y), 1))
	if mirror_vp.size != sz: mirror_vp.size = sz
	mirror_cam.transform = Transform3D(cam.basis * Basis(Vector3.UP, PI), cam.position)
	# 0x5adbc: in tunnels the game fills the mirror with one colour instead of drawing the horizon
	var fill: Variant = TrackModes.mirror_fill(road, cam_seg) if road != null else null
	if fill == null:
		mirror_cam.environment = null
	else:
		if mirror_env == null: mirror_env = env.duplicate()
		mirror_env.background_mode = Environment.BG_COLOR; mirror_env.background_color = fill
		mirror_env.ambient_light_energy = env.ambient_light_energy
		mirror_cam.environment = mirror_env

## Tunnel look of the car by the camera's place on the road (TrackModes.tunnel_amount). The scene light is not
## touched in tunnels (see the note at AMBIENT_ENERGY); the tunnel lights (track_lights.gd) follow the camera.
## Should a tunnel light fade or lift the ambient again, it must work relative to the track's value set by
## _apply_light_scene (LIGHT_SCENE × "Ambient" × "Brightness", shadow contrast), not to AMBIENT_ENERGY.
func _tunnel_light(dt: float) -> void:
	var t := 0.0; var seg := 0
	if road != null:
		var p := Vector2(cam.position.x, cam.position.z)
		seg = road.track_segment(car.segment, p)
		t = TrackModes.tunnel_amount(road, seg, p)
	# lights of animated sprites (TR4's fire barrels) follow the frame the sprite shows (_animate_props)
	track_lights.race_clock = race_start.clock; track_lights.anim_on = animated_props
	track_lights.update(cam, seg, t, dt)
	if car_mesh != null:
		car_mesh.set_daylight(1.0 - t)
		# the track lights the car reflects: the pool lights with energy nearest to it (after their fades)
		var n := track_lights.car_lights(car_mesh.global_position)
		car_mesh.set_lights(track_lights.refl_ps, track_lights.refl_cl, n)
		# the lights contributing most at the car cast its shadow (car layer only; TrackLights.car_shadows)
		track_lights.car_shadows(car_mesh.global_position + Vector3.UP * 0.7, dt)

## The car's lights (car_lights.gd): headlights by "Headlights" (Auto: the scene's "dark" flag, else the car's tunnel
## amount), brake lights by the pedal; then the lamp-facing shadow copies of the props ahead.
func car_light_target() -> float:
	var t := 0.0
	if road != null: t = TrackModes.tunnel_amount(road, car.segment, car.pos)
	return CarLights.target(scene_dark and road != null, t)

func _car_lights(dt: float) -> void:
	if car_mesh == null: return
	car_lights.step(dt, car_light_target())
	car_lights.update_prop_shadows(road, car.segment, prop_meshes)

## HUD line for the track: segment (car +0x48), offset from the road centre, surface, grip bonus.
func _track_hud() -> String:
	if road == null: return FLAT_NAME
	var tp := TrackRoad.tri_pos(car.pos)
	return "%s   Segment %d/%d   Road offset %4.1f m %s   %s   Grip bonus %+5.1f m/s²   Assist 1/2^%d   Height %6.1f m   TRI x %.0f z %.0f%s" % [
		road.track_name, car.segment, road.count - 1, abs(car.road_offset), "right" if car.road_offset > 0.0 else "left",
		"Road" if car.surface == 0 else "Shoulder (%d)" % car.surface, car.grip_bonus,
		int(car.dbg.get("assist_k", 0)), car.height, tp.x, tp.y,
		("   WALL" if car.wall_side != 0 else "") + ("   AIRBORNE %d" % car.air_ticks if not car.on_ground else "")
		+ ("   Signs %d" % car.prop_hits if car.prop_hits > 0 else "")
		+ ("   CRASH (game) %d" % car.wall_spins if car.wall_spins > 0 else "")
		+ ("   TUNNEL" if TrackModes.is_tunnel(TrackModes.mode_at(road, car.segment)) else "")
		+ (["", "   NOT RACING (start area)", "   FINISHED"][RaceEnd.status(road, car.segment)] if race_end.enabled else "")
		+ ("   COUNTDOWN %.1f s" % race_start.to_go() if race_start.counting() else "")]
