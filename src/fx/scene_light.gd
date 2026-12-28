## Scene light (Reloaded; the game draws its textures unlit): the sun (DirectionalLight3D with its shadow settings),
## the ambient light, bloom and haze of the environment, per track and texture variant from LIGHT_SCENE, with the game
## panel's light rows (sun shadow, sun elevation / heading, ambient, brightness, shadow contrast, low-sun shadow, bloom,
## haze). Every knob: docs/LIGHTING.md; why: docs/GRAPHICS.md "Light and camera".
##
## main.gd owns the WorldEnvironment and hands its Environment to build(), which also makes the sun (a child of this
## node); main.gd keeps `sun` and `env` as aliases. On a track or variant change main.gd calls start_track() before the
## props are loaded (their sun-facing shadow copies are turned to the scene's sun) and apply() after. apply() emits
## sun_moved when a sun slider turned the sun (main.gd turns the props' shadow copies, sun_shadow_xform) and
## coat_sun_changed after CarMesh.sky (the car coat's glint) was updated (main.gd: car_mesh.apply_sky()).
## The static helpers (light_scene, scene_light, scene_brightness, scene_contrast, shadow_floor, contrast_light,
## sun_bias_for, sun_normal_bias_for, sun_rot_with, sun_elev_heading) are what the verify scripts check.
class_name SceneLight
extends Node

signal sun_moved            ## the sun's rotation changed since the props' shadow copies were turned (sun_shadow_rot)
signal coat_sun_changed     ## CarMesh.sky (sun direction and colour of the coat's glint) was set again

## Light. The game draws its textures unlit at full brightness; Reloaded keeps a sun with shadows but
## balances it so that a lit, level surface shows about the texture's own colour: sun energy × sin(elevation)
## + ambient ≈ 1 (Godot's directional light gives albedo × energy × N·L). Shadows keep the ambient part.
## Neutral linear tonemapping (exposure 1) here: no filmic/AgX desaturation, and the sky (the game's horizon
## picture) passes through unchanged, like the track. That is the Look "Classic"; PostFx.apply_look sets the default
## "Modern" (AgX, exposure, base grade, vignette) on top, docs/LIGHTING.md 1.11.7. Fixed ambient colour instead of the sky, so that a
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
## ground) uses 1.0 for both. Texture variants (Variant selector, --variant=T|R, main.gd _apply_variant): the entry of
## "<T>/<V>" is laid over the one of "<T>" field by field (light_scene), after its "preset" (LIGHT_PRESETS) if it names
## one; a variant without an entry (all R) uses the track's. Optional fields for every entry: "sun_rot" (Vector3, the
## sun's rotation in degrees, default SUN_ROTATION_DEG), "sun_color" (default white), "ambient_color" (default
## AMBIENT_COLOR). The game panel's "Ambient" slider (ambient_k, --ambient=<k>, 0 ... 1.5, default 1)
## multiplies the ambient on top (apply). Optional fields per track (contrast: the overcast preset, TR1 and
## TR2 T; brightness: the evening preset):
## "brightness" (default 1.0; × the "Brightness" slider, scales sun and ambient together) and "contrast" (default 0.0;
## + the "Shadow contrast" slider, the sum clamped to -1 ... 1). Order: scene_light (ambient, sun, "Ambient") ->
## × brightness (both) -> contrast_light. Everything lit by the scene follows: the track, props and car
## (their materials use the environment's ambient), the "Reflect scenery" probe (rendered with it), the mirror's
## tunnel environment (main.gd _update_mirror copies it), the coat's sun glint (car_sun). The sky shader does not use it.
## TR3 and TR4: UNTUNED starting guesses (the author found the ambient too high there); find the values in the game
## with the "Ambient" slider, then bake them in here. TR1 is right as it is.
## Optional fields for bloom and haze (see GLOW_* and HAZE_* below): "bloom" (× GLOW_INTENSITY, default
## BLOOM_TRACK_DEFAULT), "haze" (fog density per m, default HAZE_DEFAULT), "haze_color" (Color, default: sampled
## from the horizon picture), "fog_zones" (haze that changes along the track, see FOG_ZONE_FADE_DEFAULT),
## "sun_haze" (the haze glows towards a low sun, see SUN_HAZE_K_MAX).
## "dark": true (Reloaded, car_lights.gd): a dark scene, the car's headlights and tail lights are on in "Headlights"
## Auto. Set on the night / dusk / stormy tracks TR3, TR4, TR7 and on every T variant (evening / overcast); elsewhere
## they come on in tunnels only (CarLights.auto_step: after HEAD_AUTO_ON_S on tunnel nodes). A variant entry inherits
## the track's (light_scene).
## "glare" (Reloaded, post_fx.gd / sun_glare.gd, default 0.0 in a "dark" scene, else 1.0): × the sun glare when looking
## towards the sun. The evening preset 1 (a low warm sun or glow painted in the picture), the overcast preset 0 (no
## clear sun), TR1 / TR2 T 0.6 (a whole sun disc through the clouds); the night standards TR3, TR4, TR7 none.
## "sun_rot" and the painted sun (2026-12-16, docs/LIGHTING.md 1.1 "Sun and painted sun"): where the horizon picture
## shown paints a sun disc or a clearly placed glow, the scene's sun_rot puts the light on it (heading = the picture's
## x, elevation = its row's angle in the chase view, fov 96: atan((horizon_row - row) / rows_per_tan)), so light,
## shadows, the coat's glint and the glare agree with the picture; TR3, TR5, AL1 / CL2 / CL3 / CY1 / CY2 T moved there.
## Their "sun" factor is × sin(old elevation) / sin(new elevation), so level sunlit ground keeps the brightness it had.
## Scenes without a painted sun (overcast, night, day skies) keep their light.
## "tunnel_ambient" (Reloaded, default TUNNEL_AMBIENT_MIN): the ambient factor at full tunnel darkness (see the
## "Tunnels" notes below), CY2 0.5.
## "head" (Reloaded, car_lights.gd, default 1.0): × the headlight beams and lens glow in this scene (with "Headlight
## strength"), not the tail / brake glow. 0.5 on every T variant (dusk / overcast: full beams killed the mood; the
## author, 2026-12-06); the night tracks TR3, TR4, TR7 keep 1.
## "road_sheen", "road_refl", "road_gloss" (Reloaded, track_material.gd ROAD_*, optional): the asphalt's broad sheen and grain (1 =
## default, 0 = the flat night road of 2026-12-17: TR4), its reflections' strength, the sheen of the road without it.
## "head_roof" (Reloaded, car_lights.gd, optional): replaces "Beams under a roof" (CarLights.head_roof) in this scene:
## × the beams while the car is under a roof (CarLights.roof_factor). No scene sets it yet.
## "cockpit" (Reloaded, cockpit.gd, default Cockpit.COCKPIT_DARK 0.75 in a "dark" scene, else 1.0): × the sun / ambient
## part of the cockpit view's measured dashboard light (not the lamps). Untuned guesses: TR3 0.6, TR4 0.3 (its night scene is lit
## like a day by the 50° sun; the lamps carry it), TR7 0.65; a variant inherits the track's (TR3 T, TR7 T).
## Haze 0 where the horizon picture's skyline is a dark ground band (forest, lake, dark hills: the haze would only
## darken the distance): AL1, AL2, AL22, AL3, CY1, TR2. TR4: the skyline is the black mountain silhouette, the haze
## gets a dark blue-grey of its own (the night clouds) instead.
## AL2 / AL22 (the same road, 2312 nodes, open): lake mist (docs/LIGHTING.md 3.5 "AL2 / AL22 zone fog"). The road
## leaves the forest towards the lake at about 640 (lake texture on the left 650-1100, bridge 724-811) and climbs
## away from it from 1100. The zone starts on the crest before the lake (590, 33 m): from there the bridge (about
## 790 m away) and the lake are in view, so the mist must be there already (the zone follows the camera); it fades in
## over 90 segments from the forest hollow (500) up the climb, and out on the climb after the lake to about 1140.
## Own colour: the auto colour is the dark forest band of the skyline (dark blue-green: a dark fog).
const AL2_FOG_ZONES := [
	{"from": 590, "to": 1100, "haze": 0.0009, "fade_in": 90, "fade_out": 40, "color": Color(0.45, 0.53, 0.64)},
]
## AL2 T / AL22 T (evening): the same range denser, in the dark colour of the T picture's treeline.
const AL2_T_FOG_ZONES := [
	{"from": 590, "to": 1100, "haze": 0.0035, "fade_in": 90, "fade_out": 40, "color": Color(0.2, 0.19, 0.17)},
]
## Horizon fog 1100 m / 0.85 (was 350 / 0.6): the 3D distance seen over the lake (far shore, hills, bridge, 0.8-3 km)
## gets 70-99 % fog, the painted horizon got only 0.41, a visible step at the skyline; now day 0.63 (zone 0.0009), T 0.85.
const AL2_HORIZON_FOG := {"dist": 1100.0, "max": 0.85, "fall": 25.0}
## CL1 (1920 nodes, open, 6 m per segment): sea mist over the promenade (mode 1, fence / wall on the left, sea, palms,
## parasols, hotels and 42 street lamps, 237-562). The beach road before it (125-225) looks across the bay at the
## promenade's hotels (600-1800 m ahead from about 180), so the mist fades in over 100 segments from the end of the
## descent (125) and is almost full there (zone follows the camera); out over 50 segments after the promenade's end
## (rock and beach from 600). Colour: the auto colour (#8999ae, the sea line); T: the variant's haze_color.
const CL1_FOG_ZONES := [
	{"from": 225, "to": 565, "haze": 0.0012, "fade_in": 100, "fade_out": 50},
]
const CL1_T_FOG_ZONES := [
	{"from": 225, "to": 565, "haze": 0.004, "fade_in": 100, "fade_out": 50},
]
## The painted sea and sky in the mist too: day 0.59 (zone 0.0012 over the haze 0.0006), T 0.85 (the max).
const CL1_HORIZON_FOG := {"dist": 1500.0, "max": 0.85, "fall": 15.0}
const LIGHT_SCENE := {
	"AL1": {"haze": 0.0},
	# colour grade (PostFx, docs/LIGHTING.md 1.11.4; first, subtle guesses for the author to tune): AL3 (snow) a little
	# cooler and less saturated, a faint blue lift in the shadows; its T (sunset) neutral
	"AL3": {"haze": 0.0, "grade": {"saturation": 0.95, "contrast": 1.04, "gain": Color(0.95, 0.98, 1.0), "lift": Color(0.0, 0.004, 0.012)}},
	# AL2 / AL22 zone fog (docs/LIGHTING.md 3.5 "AL2 / AL22 zone fog"): no haze elsewhere (dark forest skyline), mist
	# over the lake (AL22 = the same road and scenery)
	"AL2": {"haze": 0.0, "fog_zones": AL2_FOG_ZONES, "horizon_fog": AL2_HORIZON_FOG},
	"AL22": {"haze": 0.0, "fog_zones": AL2_FOG_ZONES, "horizon_fog": AL2_HORIZON_FOG},
	"CY1": {"haze": 0.0}, "TR2": {"haze": 0.0},
	# CL1 zone fog (docs/LIGHTING.md 3.5 "CL1 zone fog"): sea mist over the promenade (fence / wall on the left, sea
	# on the right, 237-562); T has its own, denser list
	# colour grade (PostFx, docs/LIGHTING.md 1.11.4; first guess): warm coastal sun, a little more saturated, warm
	# shadows; T inherits it
	"CL1": {"fog_zones": CL1_FOG_ZONES, "horizon_fog": CL1_HORIZON_FOG,
		"grade": {"saturation": 1.08, "contrast": 1.03, "gain": Color(1.0, 0.975, 0.93), "lift": Color(0.012, 0.006, 0.0)}},
	# CL3 zone fog (docs/LIGHTING.md 3.5 "CL3 zone fog"): sea mist on the coast from the end of the long descent
	# (in over 1000-1075) to the end, denser around the lighthouse (stone wall 1300-1449, lighthouse at 1382)
	"CL3": {"fog_zones": [
			{"from": 428, "to": 635, "haze": 0.0035, "fade_in": 60, "fade_out": 50, "color": Color(0.34, 0.35, 0.3)},   # light mist in the redwood forest
			{"from": 1075, "to": 1839, "haze": 0.004, "fade_in": 75},
			{"from": 1300, "to": 1450, "haze": 0.009, "fade": 40},
		],
		# the forest darker (with the forest mist's dark colour: picture -16 % at 500 against no forest mist): in over
		# 390-430 (the roof starts), full to 610, back to 1 by 630 (the exit is in view from about 610, open at 640)
		"zone_light": {"from": 430, "to": 610, "fade_in": 40, "fade_out": 20, "light": 0.75},
		"horizon_fog": {"dist": 350.0, "max": 0.6, "fall": 15.0},   # the painted horizon in the sea mist; T inherits it
		# Reloaded: the lighthouse (prop 762, node 1382) turns two beams (Lighthouse, docs/LIGHTING.md 1.10); subtle by day
		"lighthouse": {"energy": 0.5, "spot_energy": 15.0, "flash": 2.0}},
	"CY2": {"tunnel_ambient": 0.5},          # first guess, untuned: the big tunnel (592-767) darker, its lamps carry it
	"TR3": {"road_sheen": 0.2,   # its dark road turned grey under the wall lamps with more
		"ambient": 0.75, "haze": 0.004, "dark": true, "cockpit": 0.6,      # light guess, untuned; misty ("enchanted")
		"sun_rot": Vector3(-12, -180, 0),    # sun rays from the cloud gap at the picture's right edge (mirrored: heading 180), 11 ... 12°
		"sun": 3.684,                         # = 1.0 × sin 50° / sin 12°: level ground as bright as with the old 50° sun
		# zone fog (2026-12-10, first guess from screenshots): misty down in the valley (forest 859-955 descending from
		# 85 to 10 m, village 955-1023 and the start at the lowest point, -6 ... 3 m), clearer on the heights (plateau
		# 80-250 at 102 m, up to the summit 305 m at 660, and the descent's right-hand bends down to about 770); the
		# mist thickens from 770 over the whole left-hand hairpin (794-856, 182°, past the "Hidden Point" town sign at
		# 837) to its full density where the forest begins (860): about 0.0032 at the bend's start, 0.0052 at 810, 0.0087
		# at the sign. The heights zone is listed first and reaches to 860, so the valley zone's ramp starts from its
		# clear value; 0.004 (the track's haze) is left only on the climb 10-90. T and R inherit the zones
		# (docs/LIGHTING.md 3.5).
		"fog_zones": [
			{"from": 90, "to": 860, "haze": 0.0018, "fade": 40},
			{"from": 860, "to": 10, "haze": 0.010, "fade_in": 90, "fade_out": 40},
		],
		# volumetric fog (VOL_FOG_DEFAULTS) in the valley only: × the valley zone's weight (zone 1, the same ramps).
		# length 200 m (was 72: a lamp's bell appeared abruptly at ~80 m, farther lamps had none); the bells fade in
		# from lamp_far 175 m to full at lamp_near 122.5 m (the defaults from length). lamp_energy 2 (8 at first, then 4;
		# 2 since the zone light darkened the forest, which made the bells stand out more): picture at segment 900
		# +1.3 % over no volumetric fog (was +6.4 %), docs/LIGHTING.md 1.6
		"vol_fog": {"zone": 1, "density": 0.004, "anisotropy": 0.3, "length": 200.0, "ambient_inject": 0.2, "lamp_energy": 2.0, "sun_energy": 4.0},
		# darker forest (zone light): from the hairpin like the valley mist (770-860), full to 928 (the first houses and
		# open sky come into view about 930-935), back to 1 over 22 segments so the village is at full light from 950
		# (the last lamps stand about 945-950; the mist stays)
		"zone_light": {"from": 860, "to": 928, "fade_in": 90, "fade_out": 22, "light": 0.8},
		# the painted horizon in the mist too (horizon_fog_amount); T and R inherit it
		"horizon_fog": {"dist": 350.0, "max": 0.6, "fall": 15.0}},
	"TR5": {"sun_rot": Vector3(-22, 0, 0), "sun": 1.531},  # the sun disc at x = 0 (mirrored: whole at heading 0), centre 21.9°; sun × sin 35° / sin 22° (the old 35° light's level-ground brightness)
	"TR4": {"ambient": 0.6, "sun": 1.0, "haze": 0.0025, "haze_color": Color(0.11, 0.12, 0.15), "dark": true, "cockpit": 0.3, "road_gloss": 0.0625, "road_refl": 0.1875, "road_sheen": 0.0},   # light guess, untuned; night city haze; road gloss: the owner found 0.5+ wet-looking
	"TR7": {"dark": true, "cockpit": 0.65},
	# T variants (docs/LIGHTING.md "Variants"): sun_rot from the brightest / warmest spot of the variant's horizon
	# picture (heading = its x, elevation = its height above the skyline, clamped to 6 ... 20°), sun_color from that
	# spot where it is clearly coloured (else the preset's); haze_color set where the skyline sample is off (dark
	# rock or a bright glare line: guessed). UNTUNED starting points, not compared with the game. CL3, TR1, TR2: the
	# half sun at x = 0 becomes one whole sun at heading 0 with the mirror (HORIZON_MIRROR), so heading 0 exactly;
	# CL2: the centre of the glow at the sea line (x 90 ... 210), not its left end (was 27°). 2026-12-16: the clamp is
	# gone where the picture paints a disc or a clearly placed glow (AL1, CL2, CL3, CY1, CY2: the elevation of the
	# painted sun in the chase view, "sun" keeps level ground at the old brightness; docs/LIGHTING.md 1.1).
	"AL1/T": {"preset": "evening", "dark": true, "head": 0.5, "sun_rot": Vector3(-22, -169, 0), "sun": 1.461, "sun_color": Color(1.0, 0.97, 0.77)},
	"AL2/T": {"preset": "evening", "dark": true, "head": 0.5, "sun_rot": Vector3(-20, -93, 0), "sun_color": Color(1.0, 0.98, 0.6),
		"fog_zones": AL2_T_FOG_ZONES},
	"AL22/T": {"preset": "evening", "dark": true, "head": 0.5, "sun_rot": Vector3(-20, -93, 0), "sun_color": Color(1.0, 0.98, 0.6),
		"fog_zones": AL2_T_FOG_ZONES},
	"AL3/T": {"preset": "evening", "dark": true, "head": 0.5, "sun_rot": Vector3(-13, -100, 0), "sun_color": Color(1.0, 0.67, 0.48),
		"grade": {}},   # neutral: AL3's cool grade fought the sunset
	"CL1/T": {"preset": "evening", "dark": true, "head": 0.5, "sun_rot": Vector3(-18, -65, 0), "sun_color": Color(1.0, 0.99, 0.6),
		"haze_color": Color(0.62, 0.42, 0.38), "fog_zones": CL1_T_FOG_ZONES},
	"CL2/T": {"preset": "evening", "dark": true, "head": 0.5, "sun_rot": Vector3(-4, -44, 0), "sun": 2.398, "haze_color": Color(0.6, 0.48, 0.38)},
	"CL3/T": {"preset": "evening", "dark": true, "head": 0.5, "sun_rot": Vector3(-2, 0, 0), "sun": 4.792, "haze_color": Color(0.5, 0.34, 0.17),
		"haze": 0.001, "sun_haze": {"color": Color(1.0, 0.64, 0.0), "energy": 0.6, "sky": 0.7, "fall": 10.0},   # golden towards the low sun (2026-12-28)
		"fog_zones": [   # CL3's zones, denser in the evening; hardly any sun under the forest's roof
			{"from": 428, "to": 635, "haze": 0.0055, "fade_in": 60, "fade_out": 50, "color": Color(0.25, 0.18, 0.13), "sun": 0.1},
			{"from": 1075, "to": 1839, "haze": 0.0056, "fade_in": 75},
			{"from": 1300, "to": 1450, "haze": 0.0126, "fade": 40},
		],
		"zone_light": {"from": 430, "to": 610, "fade_in": 40, "fade_out": 20, "light": 0.85},   # the evening is dark already
		"lighthouse": {"energy": 0.85, "spot_energy": 40.0, "flash": 4.0}},   # clear in the evening (replaces CL3's)
	"CY1/T": {"preset": "evening", "dark": true, "head": 0.5, "sun_rot": Vector3(-23, -153, 0), "sun": 1.400, "sun_color": Color(1.0, 0.99, 0.73)},
	"CY2/T": {"preset": "evening", "dark": true, "head": 0.5, "sun_rot": Vector3(-28, -179, 0), "sun": 1.166, "haze_color": Color(0.42, 0.36, 0.34)},
	"CY3/T": {"preset": "evening", "dark": true, "head": 0.5, "sun_rot": Vector3(-20, -3, 0)},
	# TR6: mirrored since 2026-12-05 (HORIZON_MIRROR); the glow lies mid-picture (x 123 ... 514, brightest around
	# x 448), so the first half is unchanged and the mirrored second half shows it at 234° instead of 306°: 126° kept.
	# 2026-12-16 (owner): the light moved from the skyline glow (6°, 126°) to the lit clouds (20°, 100°); sun 1.6 × sin 6° / sin 20°.
	"TR6/T": {"preset": "evening", "dark": true, "head": 0.5, "sun_rot": Vector3(-20, -100, 0), "sun": 0.489, "sun_color": Color(1.0, 0.84, 0.54),
		"haze_color": Color(0.5, 0.36, 0.3)},
	# TR1, TR2 T: the horizon shows a whole sun, so a soft shadow (still overcast: grey, cool, flat): more sun, less
	# ambient and contrast than the preset at the same level-ground L (12°: 0.751 vs the preset's 0.747); shadowed
	# ground 22 % darker instead of 7 % (since the low-sun floor SHADOW_MIN_DEFAULT: 41 %, same L).
	"TR1/T": {"preset": "overcast", "dark": true, "head": 0.5, "sun_rot": Vector3(-12, 0, 0), "haze_color": Color(0.45, 0.38, 0.32),
		"ambient": 1.42, "sun": 1.1, "contrast": -0.1, "glare": 0.6},
	"TR2/T": {"preset": "overcast", "dark": true, "head": 0.5, "sun_rot": Vector3(-12, 0, 0), "ambient": 1.42, "sun": 1.1, "contrast": -0.1,
		"glare": 0.6},
	# TR3 T: haze in the dark grey of the painted treeline at the skyline (measured in the picture as shown, 0.20 ... 0.22),
	# not the auto sample (0.42): with the valley's 0.010 the grey-fogged far hills stood lighter in front of it (2026-12-10).
	# Sun and ambient tinted after the picture's mauve clouds (mean of the sky rows 0-95, normalised (1.0, 0.896, 0.95)),
	# strengthened so the violet shows clearly (the author, 2026-12-10): sun warm mauve, ambient (sky light, the shadows)
	# cool violet: 88 % of the way from the preset's colours to (1.0, 0.72, 0.90) / (0.93, 0.80, 1.0), at 92 % of the
	# preset's luminance (sun 0.844 instead of 0.917, ambient 0.873 instead of 0.949): at equal luminance the saturated
	# light looked brighter than the untinted scene. Channels above 1 are fine (light colour × energy).
	"TR3/T": {"preset": "overcast", "dark": true, "head": 0.5, "sun_rot": Vector3(-6, -104, 0), "haze_color": Color(0.22, 0.21, 0.23),
		"sun_color": Color(1.036, 0.776, 0.948), "ambient_color": Color(0.951, 0.835, 1.023),
		# volumetric fog: the track's, with weaker lamp scattering (the dark scene made the lamps' bells a bright
		# yellow wall at lamp_energy 8: picture +47 % brighter; 3 until the 200 m length, then 1.5, now 0.8 with the
		# zone light: +7.5 % at segment 900); a variant's vol_fog replaces the track's as a whole
		"vol_fog": {"zone": 1, "density": 0.004, "anisotropy": 0.3, "length": 200.0, "ambient_inject": 0.2, "lamp_energy": 0.8, "sun_energy": 4.0},
		"zone_light": {"from": 860, "to": 928, "fade_in": 90, "fade_out": 22, "light": 0.85}},
	"TR7/T": {"preset": "overcast", "dark": true, "head": 0.5, "sun_rot": Vector3(-18, -133, 0), "shadow_min": 0.0},  # keeps the flat overcast look (the author)
}
## Shared presets of the variant entries (Reloaded, untuned). evening (sunsets: AL, CL, CY, TR6): a low warm sun,
## warm ambient, a bit darker (a level surface at 20° sun elevation ≈ 0.83, at 6° ≈ 0.55 instead of ≈ 1).
## overcast (TR1, TR2, TR3, TR7: grey or stormy skies): flat grey light, a weak sun (also a weak sun glint on the car,
## the sky shader draws no sun disc), shadows flattened.
const LIGHT_PRESETS := {
	"evening": {"ambient": 1.2, "sun": 1.6, "brightness": 0.9, "sun_color": Color(1.0, 0.8, 0.6),
		"ambient_color": Color(1.0, 0.87, 0.76), "glare": 1.0},
	"overcast": {"ambient": 1.7, "sun": 0.4, "contrast": -0.3, "sun_color": Color(0.9, 0.92, 0.95),
		"ambient_color": Color(0.93, 0.95, 1.0), "glare": 0.0},
}
## Day light (Reloaded, 2026-12-27; docs/LIGHTING.md 1.1.3): DAY_SCENE lies over the track's LIGHT_SCENE entry on its
## standard textures and the R variant (day_on, day_fields; merged by light_scene), never on a T variant and never under
## Remastered's own light (look_track). A table of its own because both start from the track's LIGHT_SCENE entry: in
## there, these values would reach them too. So on the tracks listed here the LIGHT_SCENE entry is the base of the T variant
## (also of its cockpit reference, Cockpit.probe_ref) and of the look, and holds what they share with the day (fog zones,
## grade ...); tune the day here.
## (TR4 and TR5 have no T: TR5's entry and TR4's haze_color and cockpit show nowhere.)
## The day tracks take DAY_PRESET first (a warm sun, a cool and weaker ambient: shadows cooler and deeper), then their own
## fields. "lit" (instead of "sun") = the luminance of a level sunlit white surface, sun and ambient together; the sun's
## factor is worked out from it (day_fields), because the light colours are less luminous than white (linear 0.90 and
## 0.79): SUN_ENERGY and AMBIENT_ENERGY in white at 50° give 1.01. sun_rot: the heading of the brightest part of the painted sky; most
## pictures repeat every 90°, of the equal headings the one that has the sun beside the road most of the way, on CY2 and
## CY3 behind the car (from the side the street walls shade the whole road). "ambient" 1.0 on AL2, AL3: their rock and
## forest are painted dark and shade much of the road. "tunnel_ambient" is worked out too (day_fields). haze_color: the painted hills or low sky just above the picture's skyline.
## "glare" 0: these skies paint no sun (TR5 does).
const DAY_PRESET := {"sun_rot": Vector3(-38, 30, 0), "sun_color": Color(1.0, 0.95, 0.87), "ambient": 0.8,
	"ambient_color": Color(0.82, 0.91, 1.0), "lit": 1.08, "glare": 0.0}
const DAY_SCENE := {
	"AL1": {"sun_rot": Vector3(-38, 72, 0), "haze": 0.0004, "haze_color": Color(0.29, 0.39, 0.53),
		"horizon_haze": {"dist": 1800.0, "row": 64.0, "fade": 12.0}},
	"AL2": {"sun_rot": Vector3(-42, 90, 0), "ambient": 1.0, "haze": 0.0005, "haze_color": Color(0.36, 0.43, 0.57), "horizon_fog": DAY_AL2_HORIZON_FOG,
		"horizon_haze": DAY_AL2_HORIZON_HAZE},
	"AL22": {"sun_rot": Vector3(-42, 90, 0), "ambient": 1.0, "haze": 0.0005, "haze_color": Color(0.36, 0.43, 0.57), "horizon_fog": DAY_AL2_HORIZON_FOG,
		"horizon_haze": DAY_AL2_HORIZON_HAZE},
	"AL3": {"sun_rot": Vector3(-38, 72, 0), "ambient": 1.0, "haze": 0.0005, "haze_color": Color(0.36, 0.43, 0.58)},
	"CL1": {"sun_rot": Vector3(-38, -130, 0)},
	"CL2": {"sun_rot": Vector3(-35, -85, 0)},
	"CL3": {"sun_rot": Vector3(-35, -86, 0)},
	"CY1": {"sun_rot": Vector3(-38, 95, 0), "haze": 0.0005, "haze_color": Color(0.56, 0.59, 0.60),
		"horizon_haze": {"dist": 800.0, "row": 60.0, "fade": 20.0}},
	"CY2": {"sun_rot": Vector3(-38, 170, 0)},
	"CY3": {"sun_rot": Vector3(-38, 162, 0)},
	"TR1": {"sun_rot": Vector3(-38, -135, 0), "lit": 1.0},
	"TR2": {"sun_rot": Vector3(-38, 138, 0), "haze": 0.0005, "haze_color": Color(0.36, 0.47, 0.55)},
	"TR5": {"sun_rot": Vector3(-22, 0, 0), "lit": 0.95, "glare": 1.0},     # its painted sun
	"TR6": {"sun_rot": Vector3(-38, -130, 0), "lit": 1.0},
	# the night track: no preset. A weak bluish moon and sky instead of the white day sun, the lamps carry the road
	# ("lamps", "lamp_reach": × the energy / range of its pool lights, TrackLights.scene_gain, scene_reach)
	"TR4": {"preset": false, "ambient": 0.55, "sun": 0.8, "sun_color": Color(0.70, 0.82, 1.0), "ambient_color": Color(0.75, 0.84, 1.0),
		"haze_color": Color(0.08, 0.10, 0.16), "cockpit": 0.6, "lamps": 3.0, "lamp_reach": 1.5},
}
## The lake zone's mist over AL2's thin haze gives the painted horizon the amount it had (0.63: only the extra counts).
const DAY_AL2_HORIZON_FOG := {"dist": 2475.0, "max": 0.85, "fall": 25.0}
## The painted forest and hills in the thin haze (0.45; "row" = their top edge). In the lake zone the fog's 0.63 is the larger one.
const DAY_AL2_HORIZON_HAZE := {"dist": 1200.0, "row": 72.0, "fade": 10.0}
static var look_track := ""           # the track Remastered has its own look for (RemasteredMaterial.begin_track): no DAY_SCENE there
static var _day := {}                  # day_fields' results
const AMBIENT_K_MAX := 1.5
## Bloom (Reloaded, docs/LIGHTING.md "Bloom"): Godot's Environment glow, before the tonemapper (it sees the picture ×
## the tonemap exposure; the Look "Modern" sets the threshold to GLOW_HDR_THRESHOLD × its exposure, PostFx.apply_look). Only pixels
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
const BLOOM_TRACK_DEFAULT := 1.0
const BLOOM_K_MAX := 3.0
## Haze (Reloaded, docs/LIGHTING.md "Haze"): Godot's exponential depth fog (not volumetric), opacity
## 1 - exp(-density × distance). Density = LIGHT_SCENE "haze" (HAZE_DEFAULT if not listed; the test ground has none)
## × the panel's "Haze" slider (--haze=<k>, 0 = off). Colour = LIGHT_SCENE "haze_color" or, by default, the mean
## colour of the horizon picture's rows just above and at the skyline (horizon_haze_color), so the far scenery
## blends into the picture with no edge. fog_sky_affect 0: the painted horizon is never fogged. No height fog,
## no aerial perspective; sun scatter only with "sun_haze" (below).
const HAZE_DEFAULT := 0.0006
const HAZE_K_MAX := 3.0
const HAZE_SAMPLE_ABOVE := 6       # horizon picture rows above the skyline row averaged for the haze colour
const HAZE_SAMPLE_BELOW := 2       # and below it
## Zone fog (Reloaded, docs/LIGHTING.md "Haze", 2026-12-10): LIGHT_SCENE "fog_zones" = an Array of zones along the
## track, each {"from": <segment>, "to": <segment>, "haze": <density per m>, optional "fade": <segments>
## (FOG_ZONE_FADE_DEFAULT), optional "fade_in" / "fade_out" (before from / after to, default "fade"), optional
## "color": Color}. Inside from ... to (inclusive, wraps over the end of a closed
## track when from > to) the zone's density holds; over `fade` segments outside each end it blends back
## (smoothstep of the distance in segments). The zones are laid over the track's "haze" / "haze_color" in list order
## (lerp by each zone's weight), so the density is continuous along the road; the "Haze" slider multiplies the
## result. Position = the camera's fractional segment (main.gd _tunnel_light -> set_fog_pos), so the mirror (same
## camera place) gets the same value. No "fog_zones": exactly the track's haze as before. The zone value is the base
## of the depth fog; a volumetric fog (TODO.md) would come on top of it.
const FOG_ZONE_FADE_DEFAULT := 30.0
## Sun haze (Reloaded, docs/LIGHTING.md "Sun haze", 2026-12-28): the distance haze glows towards a low sun. LIGHT_SCENE
## "sun_haze" {"color", "energy", "sky": 0 ... 1, "fall": degrees}: in the direction d the haze has the colour haze colour
## + "color" × "energy" × max(0, d · sun)^8 (Godot's fog_sun_scatter, whose lobe that is), so it is golden around the sun
## and the plain haze from about 50° off it. Godot takes the lights' own colours for it, and the sun's is too pale (in the
## film curve the haze turned milky white): haze_sun, a second DirectionalLight3D that lights nothing (cull mask 0, no
## shadow, no SDFGI), carries the haze's colour; the scatter value is so small that the sun's own part does not show.
## The painted sky (HORIZON_SHADER) and the sea (track_water.gd) mix towards the same colour, "sky" at and below eye level straight at the sun, × exp(-elevation / "fall") above it. A fog zone's "sun"
## (default 1) scales it there. × the panel's "Sun haze" (sunhaze_k, --sunhaze=<k>). None without the entry.
const SUN_HAZE_K_MAX := 3.0
const SUN_HAZE_SCATTER := 0.002    # Godot leaves the term out up to 0.001
## Volumetric fog (Reloaded, docs/LIGHTING.md "Volumetric fog", 2026-12-10): Godot's froxel fog around the camera,
## so the lamps stand in glowing bells of mist. Only where LIGHT_SCENE "vol_fog" is set (TR3; its T and R inherit),
## else volumetric_fog_enabled stays false and nothing changes. Fields (VOL_FOG_DEFAULTS): "zone" = the index in
## "fog_zones" whose weight (fog_zone_weight, the same smooth ramps) scales the density (-1 = everywhere),
## "density" (per m, at zone weight 1), "albedo", "emission" (Color) and "emission_energy", "anisotropy" (-1 ... 1,
## > 0 = forward scattering: brighter looking towards a lamp), "length" (m around the camera; beyond it only the
## exponential haze), "detail_spread", "ambient_inject" (how much the ambient light lights the mist itself),
## "temporal" (reprojection amount, 0 = off), "lamp_energy" (× the pool lights' class "vol", TrackLights.vol_gain),
## "lamp_near" / "lamp_far" (m: a pool light's bell fades from full at lamp_near to none at lamp_far, so a bell never
## meets the hard end of the froxel volume at "length"; -1 = lamp_far length - VOL_LAMP_MARGIN, lamp_near
## VOL_LAMP_NEAR × lamp_far; TrackLights.vol_near / vol_far).
## Density = "density" × zone weight × the panel's "Volumetric fog" slider (volfog_k, --volfog=<k>, 0 = off).
## The sun does not light it (sun light_volumetric_fog_energy 0); the rear-view mirror never shows it (main.gd
## _update_mirror: mirror_open_env / mirror_env with volumetric_fog_enabled false); the cockpit probe has its own
## environment. It comes on top of the exponential haze (Godot adds both), so the density is kept low and the
## lamps' scattering energy carries the look.
const VOL_FOG_DEFAULTS := {"zone": -1, "density": 0.0, "albedo": Color(1, 1, 1), "emission": Color(0, 0, 0),
	"emission_energy": 0.0, "anisotropy": 0.2, "length": 64.0, "detail_spread": 2.0, "ambient_inject": 0.0,
	"temporal": 0.9, "lamp_energy": 1.0, "lamp_near": -1.0, "lamp_far": -1.0, "sun_energy": 0.0}
const VOL_FOG_K_MAX := 3.0
## Horizon fog (Reloaded, docs/LIGHTING.md "Horizon fog", 2026-12-11): the painted horizon (a sky shader, so
## fog_sky_affect 0 keeps it out of Godot's fog) is mixed towards the haze colour in dense fog. LIGHT_SCENE
## "horizon_fog" {"dist": m, "max": 0 ... 1, "fall": degrees}: amount = min(max, 1 - exp(-(density - track haze) ×
## dist)) with the density at the camera (zones, × "Haze"; only the zones' extra mist counts, so the thin default
## haze leaves the horizon clear), full at and below eye level, fading out over "fall" degrees above it.
## Without the entry: 0, the shader's mix is skipped (bit-exact). A variant inherits the track's entry.
## Horizon haze (Reloaded, 2026-12-27, docs/LIGHTING.md "Horizon haze"): the painted ground band (forest, city) in the
## track's own constant haze, as the far 3D land before it. DAY_SCENE "horizon_haze" {"dist": m, "row": r, "fade": rows}:
## amount = 1 - exp(-track haze × dist), i.e. the band stands "dist" m away, full from the picture's row "row" (the band's
## top edge) down, fading out over "fade" rows above it. Zone and haze never add up: the shader takes the larger one.
## None on AL3 (painted blue-grey mountains, the haze's own tone) and TR2 (no long views).
## Zone light (Reloaded, docs/LIGHTING.md "Zone light", 2026-12-10): LIGHT_SCENE "zone_light" {"from", "to", "fade",
## "fade_in", "fade_out" (segments, as a fog zone), "light": f} darkens (f < 1) or brightens the scene in its own
## stretch of road (or {"zone": i, "light": f}: the range of fog_zones[i]): factor = lerp(1, f, fog_zone_weight of
## that range at the camera) × sun AND ambient energy (after Brightness, Shadow contrast and the
## low-sun floor, which all scale with the light, so the sun / ambient ratio stays) and × the haze colour (the fog is
## unlit: else a light mist would stand in front of the darkened forest). The horizon picture, the pool lights
## (street lamps) and the car's lights are not scaled. Without "zone_light", or before the first place is known
## (fog_s NAN): 1.0, nothing changes. Like "vol_fog", a variant's entry replaces the track's as a whole.
const VOL_LAMP_MARGIN := 25.0   # m: default "lamp_far" = length - this (the class "vol" lamps' omni_range 22 m + 3)
const VOL_LAMP_NEAR := 0.7      # default "lamp_near" = this × lamp_far
## Sun shafts (2026-12-10): the sun's light_volumetric_fog_energy = vol_fog "sun_energy" × the panel's "Sun shafts"
## (sunshaft_k, --sunshafts=<k>, 0 ... SUN_SHAFT_K_MAX) where a scene has volumetric fog, else 0. The sun's shadow
## map (trees: alpha-cut shadow copies of the bitmap props, main.gd _add_sun_facing_shadow; rock and terrain:
## the track model) cuts the lit mist into shafts.
const SUN_SHAFT_K_MAX := 3.0
const SUN_SHAFT_K_DEFAULT := 0.0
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
## Tunnels (node modes 4, 7, 9, 12, 13, see track_modes.gd): the sun is left alone: the sun's shadow of the tunnel
## roof darkens the road by itself; deep in long tunnels the ambient is lowered too (TUNNEL_AMBIENT_MIN below). The
## earlier tunnel light (sun faded out, ambient lifted to the texture's own colour) is off (main.gd _tunnel_light); the
## car's tunnel look (car_mesh.gd set_daylight) follows the tunnel amount. Tunnels with lamps painted
## into their textures get real lights there (track_lights.gd, game panel "Track lights", docs/GRAPHICS.md
## "Tunnel lights"); the car reflects the nearest of them (car_mesh.gd set_lights, LIGHT_GLSL).
## Tunnel darkness (docs/LIGHTING.md 1.1.1): painted roof shadows are removed from the textures only under bridges
## and arches (CY1, CY2, TR1, TR5; toolkit painted_shadows.json: the darker copy shows its open-road twin, the real
## sun shadow darkens the road); long tunnels keep their painting ("keep" entries: AL1, AL3, CL2). The ambient (deep
## in a tunnel the only light besides the track lights and the car's lamps; the roof shadows the sun) is scaled by
## lerp(1, tunnel_ambient, dark), dark = TrackModes.tunnel_dark of the camera (the depth into the tunnel,
## TUNNEL_DARK_START_M / _RAMP_M there; main.gd _tunnel_light -> set_tunnel_dark), relative to the track's value from
## apply(), so the "Ambient" / "Brightness" / contrast sliders keep working. The sun, the sky picture, the tunnel
## lights and the car's lamps are not scaled. tunnel_ambient = LIGHT_SCENE "tunnel_ambient" of the track (a variant
## inherits it), else TUNNEL_AMBIENT_MIN 1.0 = off. Only CY2 sets one, 0.5 (first guess): its 1058 m tunnel 592-767
## (lamps of its own, data/lights/tunnels_CY2.json); it also darkens CY2's 71-73 m tunnels slightly in their middle (dark
## about 0.12 there: ambient about 6 % lower).
const TUNNEL_AMBIENT_MIN := 1.0
## Sun shadow (Godot's defaults, bias 0.1 / normal bias 2.0 over 100 m in 4 splits, let the car's shadow
## start well away from the tyres: peter-panning). Small biases need a sharp first split, which holds
## the car (3 ... 12 m from the camera in the chase views). Bias in m along the light, normal bias in
## shadow texels along the surface normal.
const SUN_SHADOW_BIAS := 0.02
const SUN_SHADOW_NORMAL_BIAS := 1.5      # the least; the level-ground rule alone (0.5 enough at a high sun) leaves banks facing away from the sun about 5 % too dark
## The normal bias is the least that keeps lit level ground out of its own shadow (sun_normal_bias_for). In shadow
## texels: the filter reaches r = Q × blur texels, and over that reach plus one texel the depth of level ground changes by
## (r + 1) / tan(elevation). The depth bias covers Dt texels of it, the normal bias covers the rest:
##   Dt = shadow_bias × 0.01 × blur × Q × (atlas / 2)      normal bias = (r + 1 - Dt × tan(elevation)) / cos(elevation)
## (Godot's bias in m = shadow_bias / 100 × cascade depth × blur × Q; its pancake size is left out, which errs towards a
## clean road.) Not less than SUN_SHADOW_NORMAL_BIAS. More than needed is harmful: every lit face is moved by it, so at
## a low sun a shadow's edge reaches too far (docs/LIGHTING.md 1.5.1). A larger depth bias instead would move the car's
## shadow away from the tyres along the nearly level light ray.
## Shadow distance (game panel "Shadow distance", --shadowdist=<m>; SUN_SHADOW_DIST_MIN ... _MAX, default
## SUN_SHADOW_MAX_DISTANCE): at 80 m a rolling shadow edge ran ahead of the car along rock walls. The ends of the
## first three of Godot's four shadow ranges grow slower than the distance d:
##   split_i [m] = SUN_SHADOW_SPLITS_i × (d / SUN_SHADOW_MAX_DISTANCE) ^ SUN_SHADOW_SPLIT_EXP_i   (fraction = split_i / d)
##   fade start  = 1 - SUN_SHADOW_FADE_M / d            (the last 16 m fade out)
## 80 m: 20 / 37 / 64 m; 110 m: 23 / 44 / 81 m; 350 m: 42 / 89 / 186 m; 500 m (default): 50 / 110 / 240 m.
## The first range reaches to 50 m because the blur is a fixed number of texels and the texel jumps at each end: with an end at
## 12 m, thin shadows (sign posts, lamps) were pale beyond it and turned dark right in front of the car. The 16384 atlas
## (project.godot, 8192² per range) keeps the texel near the car small: 1.7 cm at 1600x900 in the chase view.
const SUN_SHADOW_MAX_DISTANCE := 500.0
const SUN_SHADOW_DIST_MIN := 80.0
const SUN_SHADOW_DIST_MAX := 500.0
const SUN_SHADOW_SPLITS := Vector3(50.0, 110.0, 240.0)    # range ends in m at SUN_SHADOW_MAX_DISTANCE
const SUN_SHADOW_SPLIT_EXP := Vector3(0.5, 0.6, 0.72)
const SUN_SHADOW_FADE_M := 16.0
const SUN_SHADOW_BLUR := 0.5
## Soft shadows (Reloaded, game panel "Soft shadows", default on; off = the values above with Godot's default
## filter, the old hard look): the High filter (also set in project.godot) and a wider blur, SUN_SOFT_BLUR × the
## panel's softness slider k (default SUN_SOFT_DEFAULT_K, the author's choice). --hardshadows / --softness=<k> on the
## command line. The sun has no disc size (light_angular_distance 0): Godot's distance-dependent softening (PCSS) cost up
## to 3x the frame time under TR7's hall roof.
## Godot multiplies the depth bias by the blur (effective bias = shadow_bias × shadow_blur; tested: at blur 0 even
## bias 1.0 gives acne), so a small blur takes the bias with it and the road shadows itself (concentric moiré).
## Below SUN_SHADOW_BLUR the bias is raised to keep the hard values' product (0.01 m); the blur stays at least
## SUN_SOFT_BLUR_MIN (softness 0 = the sharpest shadow without acne). From softness 1/3 up the bias is unchanged.
const SUN_SOFT_FILTER := RenderingServer.SHADOW_QUALITY_SOFT_HIGH
const SUN_HARD_FILTER := RenderingServer.SHADOW_QUALITY_SOFT_LOW   # Godot's default
## Q of the bias rule: the filter's reach in texels per unit of blur, per Godot shadow quality.
const SUN_FILTER_Q := {SUN_SOFT_FILTER: 3.0, SUN_HARD_FILTER: 2.0}
const SUN_SOFT_BLUR := 1.5
const SUN_SOFT_BLUR_MIN := 0.05
const SUN_SOFT_DEFAULT_K := 0.65

var sun: DirectionalLight3D
var env: Environment                   # main.gd's environment (build)
var mirror_env: Environment            # the mirror's own background in tunnels (main.gd _update_mirror, TrackModes.mirror_fill), else null
var car_lights: CarLights              # main.gd's car lights: scene_head follows LIGHT_SCENE "head"
var track_name := ""                   # the loaded track ("" = test ground) and texture variant ("", "T", "R"; start_track)
var variant := ""
var sun_filter := SUN_SOFT_FILTER      # the sun shadow's filter quality (set_soft_shadows)
var dark := false            # LIGHT_SCENE "dark" of the loaded track and variant (headlights on in Auto)
var sunny := true            # not dark, or its preset is "evening" (a low sun); night and overcast scenes: false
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
var sun_heading_set := NAN             # sun_*_cli on every track / variant change (reset_sun); "Sun heading" likewise
var sun_elev_slider: HSlider
var sun_heading_slider: HSlider
var sun_elev_label: Label
var sun_heading_label: Label
var sun_shadow_rot := Vector3.ZERO     # the sun rotation the props' sun-facing shadow copies are turned to
var bloom_k := 1.0                     # game panel "Bloom" (--bloom=<k>, 0 ... BLOOM_K_MAX): × the track's bloom
var bloom_label: Label
var haze_k := 1.0                      # game panel "Haze" (--haze=<k>, 0 ... HAZE_K_MAX): × the track's haze density
var haze_label: Label
var haze_far := 1.0                    # × the track's own haze density (not its fog zones'): below 1 with Remastered's distant landscape (RemasteredHorizon.HAZE_K: the land is seen 15 km out), else 1
var haze_auto_color := Color(0.7, 0.75, 0.8)   # mean colour of the horizon picture at its skyline (main.gd _set_horizon)
var fog_s := NAN                       # the camera's fractional segment for the fog zones (set_fog_pos; NAN = none yet)
var fog_count := 0                     # node count and closed flag of the loaded road (set_fog_pos)
var fog_closed := false
var horizon_mat: ShaderMaterial        # the sky material apply_horizon_fog last set, and what it set
var horizon_amount_now := -1.0
var horizon_haze_now := -1.0
var horizon_rows_now := Vector2.ZERO
var horizon_col_now := Color()
var horizon_fall_now := 0.0
var light_zone_now := 1.0              # zone light factor in use (zone_light_factor; sun, ambient and haze colour × it)
var ambient_base := 0.0                # ambient and sun energy from apply() before the zone light
var sun_base := 0.0
var sunhaze_k := 1.0                   # game panel "Sun haze" (--sunhaze=<k>, 0 ... SUN_HAZE_K_MAX): × sun_haze "energy"
var sunhaze_label: Label
var haze_sun: DirectionalLight3D       # carries the sun haze's colour, lights nothing (null until a scene has sun_haze)
var sunhaze_now := []                  # what apply_sun_haze last set
var volfog_k := 1.0                    # game panel "Volumetric fog" (--volfog=<k>, 0 ... VOL_FOG_K_MAX): × vol_fog density
var volfog_label: Label
var sunshaft_k := SUN_SHAFT_K_DEFAULT  # game panel "Sun shafts" (--sunshafts=<k>): × vol_fog sun_energy
var sunshaft_label: Label
var vol_now := -1.0                    # the volumetric density apply_haze last set
var mirror_open_env: Environment       # the mirror's environment outside tunnels while a vol_fog scene is loaded (a copy
									   # of env without volumetric fog; null = the mirror uses the world's environment)
var haze_now := -1.0                   # the density and colour apply_haze last set (skips unchanged frames)
var haze_col_now := Color()
var ambient_track := AMBIENT_ENERGY   # the ambient apply() worked out (before the tunnel darkness)
var tunnel_dark := 0.0                 # TrackModes.tunnel_dark of the camera (set_tunnel_dark)
var tunnel_amb_min := TUNNEL_AMBIENT_MIN   # LIGHT_SCENE "tunnel_ambient" of the track and variant (apply)

## Sets the light part of main.gd's environment `e` (ambient source and colour, linear tonemapping, glow, fog) and
## makes the sun (default direction and energy, shadow biases, soft shadows, shadow distance), then the coat's sun.
func build(e: Environment) -> void:
	env = e
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = AMBIENT_COLOR; e.ambient_light_energy = AMBIENT_ENERGY
	e.tonemap_mode = Environment.TONE_MAPPER_LINEAR; e.tonemap_exposure = 1.0
	e.glow_hdr_threshold = GLOW_HDR_THRESHOLD; e.glow_hdr_scale = GLOW_HDR_SCALE; e.glow_bloom = 0.0
	e.glow_strength = GLOW_STRENGTH; e.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	e.glow_normalized = false; e.glow_mix = 0.0
	for i in GLOW_LEVELS.size(): e.set_glow_level(i, GLOW_LEVELS[i])
	e.fog_mode = Environment.FOG_MODE_EXPONENTIAL; e.fog_light_energy = 1.0; e.fog_sun_scatter = 0.0
	e.fog_sky_affect = 0.0; e.fog_aerial_perspective = 0.0; e.fog_height_density = 0.0
	sun = DirectionalLight3D.new(); sun.name = "sun"; sun.rotation_degrees = SUN_ROTATION_DEG
	sun.light_energy = SUN_ENERGY
	sun.light_volumetric_fog_energy = 0.0   # the sun does not light the volumetric fog (VOL_FOG_DEFAULTS)
	sun.shadow_enabled = true; sun.shadow_bias = SUN_SHADOW_BIAS; sun.shadow_normal_bias = SUN_SHADOW_NORMAL_BIAS
	sun.shadow_blur = SUN_SHADOW_BLUR; sun.directional_shadow_blend_splits = true
	sun.shadow_caster_mask = 0xFFFFF & ~CarLights.HEAD_SHADOW_LAYER   # the lamp-facing prop copies cast into the headlights only
	add_child(sun); set_soft_shadows(true, SUN_SOFT_DEFAULT_K); set_shadow_distance(SUN_SHADOW_MAX_DISTANCE)
	car_sun()      # the sun of the car coat's glint (car_mesh.gd COAT_SUN_RADIANCE)

## A track (or the test ground, "") and texture variant were selected: the sun sliders go back to the scene's values
## (or --sunelev / --sunheading) and the sun to the scene's direction, before main.gd loads the props (their sun-facing
## shadows are turned to it). apply() follows once the track is loaded.
func start_track(t: String, v: String) -> void:
	track_name = t; variant = v
	fog_s = NAN                                  # the old track's place means nothing here (set_fog_pos sets it again)
	reset_sun()
	apply_sun_dir()
	sun_shadow_rot = sun.rotation_degrees

## The glb materials of `track`'s one-plane roadside bitmaps whose sun shadow comes from a copy turned to the sun (plants,
## bodies with depth), as a set; every other bitmap casts it as it stands (prop_shadow_depths). data/lights/prop_shadows.json, hand-made.
static func turned_prop_shadows(track: String) -> Dictionary:
	var out := {}
	for m in prop_shadow_classes(track).get("turn", []): out[str(m)] = true
	return out

## The other bitmaps of `track`: glb material -> depth in m of the body that casts its sun shadow (0 = the plane alone).
static func prop_shadow_depths(track: String) -> Dictionary:
	return prop_shadow_classes(track).get("fixed", {})

## The entry {"turn": [...], "fixed": {material: depth}} of `track` in prop_shadows.json ({} if none; a string = that track's).
static func prop_shadow_classes(track: String) -> Dictionary:
	var js: Variant = JSON.parse_string(FileAccess.get_file_as_string(GamePaths.PROP_SHADOWS))
	if not js is Dictionary: push_warning("cannot read " + GamePaths.PROP_SHADOWS); return {}
	var tracks: Dictionary = js.get("tracks", {})
	var e: Variant = tracks.get(track, {})
	if e is String: e = tracks.get(e, {})
	return e if e is Dictionary else {}

## Global transform of the sun-facing shadow copy of plane `mi` standing at global transform `g` (its rest pose):
## turned about its vertical centre line to face the current sun. null if the plane or the sun is (near) vertical.
func sun_shadow_xform(mi: MeshInstance3D, g: Transform3D, v := PackedVector3Array()) -> Variant:
	var c := Vector3.ZERO; var t := Vector3.ZERO
	if v.is_empty(): v = mi.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]    # `v`: the caller has them already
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

## Haze colour of a horizon picture: the mean (sRGB, as the sky shows it) of the rows HAZE_SAMPLE_ABOVE above to
## HAZE_SAMPLE_BELOW below the skyline row `row` over the whole width; keyed pixels (alpha < 0.5) are skipped.
static func horizon_haze_color(img: Image, row: float) -> Color:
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
func apply_post() -> void:
	var ls := light_scene(track_name, variant)
	var tb := float(ls.get("bloom", BLOOM_TRACK_DEFAULT))
	var gi := GLOW_INTENSITY * tb * bloom_k
	env.glow_enabled = gi > 0.0; env.glow_intensity = gi
	if mirror_env != null:
		for p in ["glow_enabled", "glow_intensity"]: mirror_env.set(p, env.get(p))
	apply_vol_settings(ls)
	if bloom_label != null:
		bloom_label.text = "Bloom × %.2f (%sintensity %.2f)" % [bloom_k, "track × %.2f, " % tb if tb != 1.0 else "", gi]
	apply_haze(true)

## Haze of the selected track at the camera's place (fog_s) into the environment and the mirror's tunnel copy: the
## track's haze / haze_color with its fog_zones laid over (zone_haze), density × haze_k (fog off at 0; always off on
## the test ground). apply_post (force: always, label included) and set_fog_pos (only when the value changed) call it.
func apply_haze(force := false) -> void:
	var ls := light_scene(track_name, variant)
	var th := float(ls.get("haze", HAZE_DEFAULT)) * haze_far if track_name != "" else 0.0
	var th_base := th
	var col: Color = ls.get("haze_color", haze_auto_color)
	var zones: Array = ls.get("fog_zones", []) if track_name != "" else []
	if not zones.is_empty() and not is_nan(fog_s) and fog_count > 0:
		var z := zone_haze(zones, th, col, fog_s, fog_count, fog_closed)
		th = z[0]; col = z[1]
	var zl := zone_light_factor(ls, fog_s, fog_count, fog_closed) if track_name != "" else 1.0
	if zl != light_zone_now:
		light_zone_now = zl; apply_light_energy()
	if zl != 1.0: col = Color(col.r * zl, col.g * zl, col.b * zl, col.a)
	var dens := th * haze_k
	var vol := vol_density(ls, fog_s, fog_count, fog_closed) * volfog_k if track_name != "" else 0.0
	apply_horizon_fog(ls, dens, th_base * haze_k, col)
	apply_sun_haze(ls, zones, dens, col, force)
	if not force and dens == haze_now and col == haze_col_now and vol == vol_now: return
	haze_now = dens; haze_col_now = col; vol_now = vol
	env.fog_enabled = dens > 0.0; env.fog_density = dens; env.fog_light_color = col
	if ls.has("vol_fog") or env.volumetric_fog_enabled:
		env.volumetric_fog_enabled = vol > 0.0; env.volumetric_fog_density = vol
	for me: Environment in [mirror_env, mirror_open_env]:
		if me != null:
			for p in ["fog_enabled", "fog_density", "fog_light_color", "fog_sun_scatter"]: me.set(p, env.get(p))
	if volfog_label != null:
		volfog_label.text = "Volumetric fog × %.2f (%s)" % [volfog_k, "density %.4f/m" % vol if ls.has("vol_fog") else "not on this track"]
	if haze_label != null:
		haze_label.text = "Haze × %.2f (%sdensity %.4f/m)" % [haze_k, ("%s %.4f, " % ["zone" if not zones.is_empty() else "track", th]) if track_name != "" else "", dens]

## Horizon fog amount 0 ... "max" of LIGHT_SCENE entry `ls` for the haze density `dens` above the track's own haze
## `base` (both per m, × "Haze" already; so only the fog zones' extra mist counts): 1 - exp(-(dens - base) × "dist"),
## capped at "max"; 0 without "horizon_fog" or where the zones add nothing.
static func horizon_fog_amount(ls: Dictionary, dens: float, base: float) -> float:
	if not ls.has("horizon_fog") or dens <= base: return 0.0
	var hf: Dictionary = ls.horizon_fog
	var a := 1.0 - exp(-(dens - base) * float(hf.get("dist", 350.0)))
	return minf(float(hf.get("max", 0.6)), a)

## Horizon haze amount of LIGHT_SCENE entry `ls` for the track's own haze `base` (per m, × "Haze" already): 1 - exp(-base ×
## "dist"); 0 without "horizon_haze".
static func horizon_haze_amount(ls: Dictionary, base: float) -> float:
	if not ls.has("horizon_haze"): return 0.0
	return 1.0 - exp(-maxf(base, 0.0) * float(ls.horizon_haze.dist))

## The horizon fog uniforms of the sky's shader (main.gd HORIZON_SHADER: fog_amount, haze_amount, haze_rows, fog_color,
## fog_fall), set only when they change: amounts from horizon_fog_amount and horizon_haze_amount, colour = the haze
## colour `col` as the 3D fog gets it (zones, zone light).
## Skies without the uniforms (the flat test-ground sky) are left alone.
func apply_horizon_fog(ls: Dictionary, dens: float, base: float, col: Color) -> void:
	if env == null or env.sky == null or not (env.sky.sky_material is ShaderMaterial): return
	var m := env.sky.sky_material as ShaderMaterial
	if m.shader == null or not m.shader.code.contains("fog_amount"): return
	var a := horizon_fog_amount(ls, dens, base) if track_name != "" else 0.0
	var b := horizon_haze_amount(ls, base) if track_name != "" else 0.0
	var q := Color(col.r, col.g, col.b)
	var fall := float((ls.get("horizon_fog", {}) as Dictionary).get("fall", 15.0))
	var hh: Dictionary = ls.get("horizon_haze", {}); var r := float(hh.get("row", 1.0))
	var rows := Vector2(r - float(hh.get("fade", 1.0)), r)      # the picture's rows without haze and with all of it
	if m == horizon_mat and a == horizon_amount_now and b == horizon_haze_now \
			and ((a == 0.0 and b == 0.0) or (q == horizon_col_now and fall == horizon_fall_now and rows == horizon_rows_now)): return
	horizon_mat = m; horizon_amount_now = a; horizon_haze_now = b; horizon_rows_now = rows; horizon_col_now = q; horizon_fall_now = fall
	m.set_shader_parameter("fog_amount", a); m.set_shader_parameter("haze_amount", b)
	if a > 0.0 or b > 0.0: m.set_shader_parameter("fog_color", q); m.set_shader_parameter("fog_fall", fall)
	if b > 0.0: m.set_shader_parameter("haze_rows", rows)

## How much of the sun haze is left at fractional segment s: 1, in each fog zone lerped to its "sun" (default 1) in list order.
static func sun_haze_zone(zones: Array, s: float, count: int, closed: bool) -> float:
	var k := 1.0
	for zone: Dictionary in zones:
		if zone.has("sun"): k = lerpf(k, float(zone.sun), fog_zone_weight(zone, s, count, closed))
	return k

## LIGHT_SCENE "sun_haze" into the environment (and the mirror's copies) and the sky's shader (HORIZON_SHADER sun_haze_*; the
## sea takes them from there; those set only when they change). `dens`, `col`: the haze at the camera, as the 3D fog has it.
func apply_sun_haze(ls: Dictionary, zones: Array, dens: float, col: Color, force: bool) -> void:
	var sh: Dictionary = ls.get("sun_haze", {}) if track_name != "" else {}
	var on := not sh.is_empty() and sun != null and dens > 0.0
	var k := sunhaze_k if on else 0.0
	if k > 0.0 and not is_nan(fog_s) and fog_count > 0: k *= sun_haze_zone(zones, fog_s, fog_count, fog_closed)
	if not force and k <= 0.0 and env.fog_sun_scatter == 0.0: return      # every other scene, per frame
	var e := float(sh.get("energy", 0.0)) * k
	var sc: Color = sh.get("color", Color.WHITE)
	var scatter := SUN_HAZE_SCATTER if e > 0.0 else 0.0
	if e > 0.0 and haze_sun == null:
		haze_sun = DirectionalLight3D.new(); haze_sun.name = "haze_sun"; haze_sun.light_cull_mask = 0
		haze_sun.light_specular = 0.0; haze_sun.light_volumetric_fog_energy = 0.0; haze_sun.light_indirect_energy = 0.0   # SDFGI's share
		haze_sun.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
		add_child(haze_sun)
	if haze_sun != null:
		haze_sun.visible = e > 0.0
		if e > 0.0:       # Godot's term: colour × energy × PI × scatter
			haze_sun.light_color = sc; haze_sun.light_energy = e / (PI * SUN_HAZE_SCATTER); haze_sun.basis = sun.basis
	env.fog_sun_scatter = scatter
	for me: Environment in [mirror_env, mirror_open_env]:
		if me != null: me.fog_sun_scatter = scatter
	if sunhaze_label != null:
		sunhaze_label.text = "Sun haze × %.2f (%s)" % [sunhaze_k, "energy %.2f" % e if on else "not on this track"]
	var m := env.sky.sky_material as ShaderMaterial if env.sky != null else null
	if m == null or m.shader == null or not m.shader.code.contains("sun_haze_col"): return
	var c := col.srgb_to_linear(); var s := sc.srgb_to_linear()
	var now := [m, float(sh.get("sky", 0.0)) * minf(k, 1.0), float(sh.get("fall", 10.0)),
		Vector3(c.r, c.g, c.b), Vector3(s.r, s.g, s.b) * e, sun.basis.z.normalized() if on else Vector3.UP]
	if now == sunhaze_now or (now[1] == 0.0 and not sunhaze_now.is_empty() and sunhaze_now[0] == m and sunhaze_now[1] == 0.0): return
	sunhaze_now = now
	m.set_shader_parameter("sun_haze", Vector2(now[1], now[2])); m.set_shader_parameter("sun_haze_base", now[3])
	m.set_shader_parameter("sun_haze_col", now[4]); m.set_shader_parameter("sun_haze_dir", now[5])

## The camera's place on the road for the fog zones (main.gd _tunnel_light, every frame): fractional segment `s`
## (TrackRoad.along_f), the road's node count and closed flag. Only tracks with "fog_zones" change anything.
func set_fog_pos(s: float, count: int, closed: bool) -> void:
	fog_s = s; fog_count = count; fog_closed = closed
	apply_haze()

## Volumetric fog density per m of LIGHT_SCENE entry `ls` at fractional segment s, before "Volumetric fog": "density"
## × the weight of its "zone" (fog_zone_weight; -1 = 1 everywhere); 0 without "vol_fog" or before the first place
## is known (s NAN) when a zone is named.
static func vol_density(ls: Dictionary, s: float, count: int, closed: bool) -> float:
	if not ls.has("vol_fog"): return 0.0
	var vf: Dictionary = ls.vol_fog
	var d := float(vf.get("density", VOL_FOG_DEFAULTS.density))
	var zi := int(vf.get("zone", VOL_FOG_DEFAULTS.zone))
	if zi < 0: return d
	var zones: Array = ls.get("fog_zones", [])
	if zi >= zones.size() or is_nan(s) or count <= 0: return 0.0
	return d * fog_zone_weight(zones[zi], s, count, closed)

## The fixed volumetric fog settings of LIGHT_SCENE entry `ls` (VOL_FOG_DEFAULTS; apply_post): albedo, emission,
## anisotropy, length, detail spread, ambient inject, temporal reprojection, the pool lights' scattering gain
## (TrackLights.vol_gain); the mirror's open-road copy without volumetric fog (mirror_open_env) while "vol_fog" is
## set, else none (and the environment's volumetric fog off). The density follows the place (apply_haze).
func apply_vol_settings(ls: Dictionary) -> void:
	if not ls.has("vol_fog") or track_name == "":
		if env.volumetric_fog_enabled: env.volumetric_fog_enabled = false
		mirror_open_env = null; TrackLights.vol_gain = 1.0
		TrackLights.vol_near = TrackLights.VOL_NEAR_NONE; TrackLights.vol_far = TrackLights.VOL_FAR_NONE
		if sun != null: sun.light_volumetric_fog_energy = 0.0
		if sunshaft_label != null: sunshaft_label.text = "Sun shafts × %.2f (not on this track)" % sunshaft_k
		return
	var vf: Dictionary = VOL_FOG_DEFAULTS.duplicate(); vf.merge(ls.vol_fog, true)
	env.volumetric_fog_albedo = vf.albedo; env.volumetric_fog_emission = vf.emission
	env.volumetric_fog_emission_energy = float(vf.emission_energy); env.volumetric_fog_anisotropy = float(vf.anisotropy)
	env.volumetric_fog_length = float(vf.length); env.volumetric_fog_detail_spread = float(vf.detail_spread)
	env.volumetric_fog_ambient_inject = float(vf.ambient_inject); env.volumetric_fog_gi_inject = 0.0
	env.volumetric_fog_sky_affect = 0.0
	env.volumetric_fog_temporal_reprojection_enabled = float(vf.temporal) > 0.0
	env.volumetric_fog_temporal_reprojection_amount = clampf(float(vf.temporal), 0.5, 0.99)
	TrackLights.vol_gain = float(vf.lamp_energy)
	var vl := float(vf.length)
	TrackLights.vol_far = float(vf.lamp_far) if float(vf.lamp_far) >= 0.0 else maxf(vl - VOL_LAMP_MARGIN, 0.0)
	TrackLights.vol_near = float(vf.lamp_near) if float(vf.lamp_near) >= 0.0 else VOL_LAMP_NEAR * TrackLights.vol_far
	if sun != null: sun.light_volumetric_fog_energy = float(vf.sun_energy) * sunshaft_k
	if sunshaft_label != null:
		sunshaft_label.text = "Sun shafts × %.2f (sun in the mist %.2f)" % [sunshaft_k, float(vf.sun_energy) * sunshaft_k]
	mirror_open_env = env.duplicate(); mirror_open_env.volumetric_fog_enabled = false; mirror_open_env.sdfgi_enabled = false
	if mirror_env != null: mirror_env.volumetric_fog_enabled = false

## Weight 0 ... 1 of a fog zone {"from", "to", "fade", "fade_in", "fade_out"} at fractional segment s: 1 inside
## from ... to (inclusive; on a closed track of `count` nodes the zone wraps over the end when from > to), smoothstep
## down to 0 over "fade_in" segments before `from` and "fade_out" segments after `to` (both default to "fade", which
## defaults to FOG_ZONE_FADE_DEFAULT); on a closed track the larger of the two sides' weights (distances both ways round).
static func fog_zone_weight(zone: Dictionary, s: float, count: int, closed: bool) -> float:
	var a := float(zone.get("from", 0)); var b := float(zone.get("to", 0))
	var f := float(zone.get("fade", FOG_ZONE_FADE_DEFAULT))
	var fi := maxf(float(zone.get("fade_in", f)), 0.0); var fo := maxf(float(zone.get("fade_out", f)), 0.0)
	var d_in := 0.0; var d_out := 0.0      # distance before `from`, after `to` (0 = inside)
	if closed and count > 0:
		s = fposmod(s, float(count))
		var inside := (s >= a and s <= b) if a <= b else (s >= a or s <= b)
		if inside: return 1.0
		d_in = fposmod(a - s, float(count)); d_out = fposmod(s - b, float(count))
	else:
		if s >= a and s <= b: return 1.0
		d_in = a - s if s < a else INF; d_out = s - b if s > b else INF
	var w_in := 1.0 - smoothstep(0.0, fi, d_in) if fi > 0.0 and d_in < fi else 0.0
	var w_out := 1.0 - smoothstep(0.0, fo, d_out) if fo > 0.0 and d_out < fo else 0.0
	return maxf(w_in, w_out)

## Haze density and colour at fractional segment s: start from the track's `base` density and `base_col`, then lay
## each zone over it in list order, lerp(value, zone value, weight); a zone without "color" keeps the colour.
## Returns [density, colour]. Continuous in s (smoothstep weights); far from every zone exactly the base.
static func zone_haze(zones: Array, base: float, base_col: Color, s: float, count: int, closed: bool) -> Array:
	var dens := base; var col := base_col
	for zv in zones:
		var zone: Dictionary = zv
		var w := fog_zone_weight(zone, s, count, closed)
		if w <= 0.0: continue
		dens = lerpf(dens, float(zone.get("haze", base)), w)
		if zone.has("color"): col = col.lerp(zone["color"], w)
	return [dens, col]

## The sun of the car's clear coat glint (CarMesh.sky, COAT_SUN_RADIANCE in car_mesh.gd) and what kind of scene it is.
func car_sun() -> void:
	CarMesh.sky = {}
	CarMesh.sky.sun_dir = sun.global_transform.basis.z.normalized()
	var sc := sun.light_color * sun.light_energy; CarMesh.sky.sun_col = Vector3(sc.r, sc.g, sc.b)
	CarMesh.sky.sunny = sunny     # "Car fill light", "Light in the shade"
	var ac := env.ambient_light_color.srgb_to_linear() * ambient_track     # the car's fill light (CarMesh.CAR_FILL)
	CarMesh.sky.amb = Vector3(ac.r, ac.g, ac.b)
	coat_sun_changed.emit()

## The LIGHT_SCENE entry of track `track` in texture variant `v` ("" = standard, "T", "R"): the track's entry, then
## the variant entry's preset (LIGHT_PRESETS), then the variant entry itself, field by field. {} if nothing is listed.
## With Remastered's look variant (look_scene; standard textures only) its fields lie over the track's. Between the two
## DAY_SCENE where it applies (day_on), not with `day` false (the T variants' base: Cockpit.probe_ref, day_fields).
static var look_scene := {}            # {track: LIGHT_SCENE fields}: RemasteredMaterial.begin_track ({} without Remastered)
static func light_scene(track: String, v: String = "", day := true) -> Dictionary:
	var out: Dictionary = (LIGHT_SCENE.get(track, {}) as Dictionary).duplicate()
	if day and day_on(track, v): out.merge(day_fields(track), true)
	if v == "" and look_scene.has(track): out.merge(look_scene[track], true)
	if v != "" and LIGHT_SCENE.has(track + "/" + v):
		var ve: Dictionary = LIGHT_SCENE[track + "/" + v]
		if ve.has("preset"): out.merge(LIGHT_PRESETS[ve.preset], true)
		out.merge(ve, true)
	return out

## Whether DAY_SCENE lies over the light of track `track`, variant `v`.
static func day_on(track: String, v: String = "") -> bool:
	return v != "T" and track != look_track and DAY_SCENE.has(track)

## The LIGHT_SCENE fields DAY_SCENE lays over track `track`: DAY_PRESET (not with "preset" false) and the track's own,
## with the sun's factor that gives a level sunlit surface the luminance "lit".
static func day_fields(track: String) -> Dictionary:
	if _day.has(track): return _day[track]
	var own: Dictionary = DAY_SCENE[track]
	var out: Dictionary = DAY_PRESET.duplicate() if bool(own.get("preset", true)) else {}
	out.merge(own, true); out.erase("preset")
	if out.has("lit"):
		var amb := AMBIENT_ENERGY * float(out.ambient) * (out.ambient_color as Color).srgb_to_linear().get_luminance()
		var full := sin(deg_to_rad(-(out.sun_rot as Vector3).x)) * (out.sun_color as Color).srgb_to_linear().get_luminance()
		out["sun"] = (float(out.lit) - amb) / (full * SUN_ENERGY); out.erase("lit")
	# deep in a tunnel the flat ambient keeps LIGHT_SCENE's luminance: many have no lamps, the sky's cooler light does not get there
	var was := light_scene(track, "", false)
	out["tunnel_ambient"] = float(was.get("tunnel_ambient", TUNNEL_AMBIENT_MIN)) * float(was.get("ambient", 1.0)) \
			/ (float(out.ambient) * (out.ambient_color as Color).srgb_to_linear().get_luminance())
	_day[track] = out
	return out

## Ambient and sun of track `track` (variant `v`): AMBIENT_ENERGY / SUN_ENERGY × LIGHT_SCENE (1.0 if not listed), the
## ambient also × ak ("Ambient" slider), before the shadow contrast. Returns Vector2(ambient, sun energy).
static func scene_light(track: String, ak: float, v: String = "") -> Vector2:
	return entry_light(light_scene(track, v), ak)

## The same of a LIGHT_SCENE entry `ls`.
static func entry_light(ls: Dictionary, ak: float) -> Vector2:
	return Vector2(AMBIENT_ENERGY * float(ls.get("ambient", 1.0)) * ak, SUN_ENERGY * float(ls.get("sun", 1.0)))

## Brightness factor of track `track`: LIGHT_SCENE "brightness" (1.0 if not listed) × bk ("Brightness" slider).
static func scene_brightness(track: String, bk: float, v: String = "") -> float:
	return float(light_scene(track, v).get("brightness", 1.0)) * bk

## Effective shadow contrast of track `track`: LIGHT_SCENE "contrast" (0.0 if not listed) + c (slider), in -1 ... 1.
static func scene_contrast(track: String, c: float, v: String = "") -> float:
	return clampf(float(light_scene(track, v).get("contrast", 0.0)) + c, -1.0, 1.0)

## Sun direction of the selected track and variant (LIGHT_SCENE "sun_rot", default SUN_ROTATION_DEG). Before the
## track model is loaded: the sun-facing prop shadows (main.gd _add_sun_facing_shadow) are turned to it.
func apply_sun_dir() -> void:
	sun.rotation_degrees = sun_rot_with(scene_sun_rot(), sun_elev_set, sun_heading_set)

## The scene's sun rotation of the selected track and variant (LIGHT_SCENE "sun_rot", default SUN_ROTATION_DEG).
func scene_sun_rot() -> Vector3:
	return light_scene(track_name, variant).get("sun_rot", SUN_ROTATION_DEG)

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
func reset_sun() -> void:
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
func sun_sin_elevation() -> float:
	var b := sun.global_transform.basis if sun.is_inside_tree() else sun.basis
	return b.z.normalized().y

## Ambient and sun of the selected track (scene_light), × the brightness (scene_brightness), with the shadow contrast
## on top (scene_contrast, contrast_light), into the environment, the mirror's tunnel environment and the coat's sun
## glint. Called on a track change and by the "Ambient", "Brightness", "Shadow contrast", "Sun elevation" and "Sun
## heading" sliders (it sets the sun direction itself, apply_sun_dir, and re-turns the prop shadows if it moved).
func apply() -> void:
	var ls := light_scene(track_name, variant)
	dark = bool(ls.get("dark", false)); sunny = not dark or str(ls.get("preset", "")) == "evening"
	tunnel_amb_min = float(ls.get("tunnel_ambient", TUNNEL_AMBIENT_MIN))
	if car_lights != null: car_lights.scene_head = float(ls.get("head", 1.0))
	TrackLights.scene_gain = float(ls.get("lamps", 1.0)); TrackLights.scene_reach = float(ls.get("lamp_reach", 1.0))
	CarLights.scene_roof = float(ls.get("head_roof", -1.0))   # "Beams under a roof" of this scene (< 0: the slider's)
	apply_sun_dir()
	if sun.rotation_degrees != sun_shadow_rot:      # only after a sun slider moved: main.gd turns the prop shadows
		sun_shadow_rot = sun.rotation_degrees; sun_moved.emit()
	sun_bias()                                                      # the normal bias follows the elevation
	var base := scene_light(track_name, ambient_k, variant)
	var kb := scene_brightness(track_name, brightness_k, variant)
	var bright := base * kb
	var ce := scene_contrast(track_name, shadow_contrast, variant)
	var floored := shadow_floor(bright, sun_sin_elevation(), shadow_min * float(ls.get("shadow_min", 1.0)))
	var fin := contrast_light(floored, sun_sin_elevation(), ce)
	env.ambient_light_color = ls.get("ambient_color", AMBIENT_COLOR)
	sun.light_color = ls.get("sun_color", Color.WHITE)
	ambient_base = fin.x; sun_base = fin.y
	light_zone_now = zone_light_factor(ls, fog_s, fog_count, fog_closed) if track_name != "" else 1.0
	apply_light_energy()
	apply_post()
	if ambient_label != null:
		var ka := float(ls.get("ambient", 1.0))
		ambient_label.text = "Ambient × %.2f (%s%.2f)" % [ambient_k, "track × %.2f = " % ka if ka != 1.0 else "", base.x]
	if brightness_label != null:
		var tb := scene_brightness(track_name, 1.0, variant)
		brightness_label.text = "Brightness × %.2f (%sambient %.2f, sun %.2f)" % [brightness_k,
			"track × %.2f, " % tb if tb != 1.0 else "", bright.x, bright.y]
	if contrast_label != null:
		var tc := scene_contrast(track_name, 0.0, variant)
		contrast_label.text = "Shadow contrast %+.2f (%sambient %.2f, sun %.2f)" % [shadow_contrast,
			"track %+.2f = %+.2f, " % [tc, ce] if tc != 0.0 else "", fin.x, fin.y]
	if shadow_min_label != null:
		shadow_min_label.text = "Low-sun shadow %.2f (%s)" % [shadow_min,
			"ambient %.2f, sun %.2f" % [floored.x, floored.y] if floored != bright else "not needed"]
	if sun_elev_label != null:
		var eh := sun_elev_heading(sun.rotation_degrees); var se := sun_elev_heading(scene_sun_rot())
		sun_elev_label.text = "Sun elevation %.0f° (track %.0f°)" % [eh.x, se.x]
		sun_heading_label.text = "Sun heading %.0f° (track %.0f°)" % [eh.y, se.y]
		sun_elev_slider.set_value_no_signal(eh.x); sun_heading_slider.set_value_no_signal(eh.y)

## Sun and ambient energy (apply's ambient_base / sun_base × the zone light light_zone_now; the ambient also through
## tunnel_ambient) into the environment, the mirror's environments and the coat's sun glint.
func apply_light_energy() -> void:
	ambient_track = ambient_base * light_zone_now
	env.ambient_light_energy = tunnel_ambient(ambient_track, tunnel_dark, tunnel_amb_min)
	for me: Environment in [mirror_env, mirror_open_env]:
		if me != null: me.ambient_light_energy = env.ambient_light_energy; me.ambient_light_color = env.ambient_light_color
	if sun == null: return                 # (verify scripts without a sun)
	sun.light_energy = sun_base * light_zone_now
	car_sun()

## Zone light factor of LIGHT_SCENE entry `ls` at fractional segment s: lerp(1, zone_light.light, weight of its range:
## its own from / to / fades, or the fog zone zone_light.zone); 1.0 without "zone_light", without a valid range or
## before the first place is known (s NAN).
static func zone_light_factor(ls: Dictionary, s: float, count: int, closed: bool) -> float:
	if not ls.has("zone_light") or is_nan(s) or count <= 0: return 1.0
	var zl: Dictionary = ls.zone_light
	var range_zone := zl
	if not zl.has("from"):
		var zones: Array = ls.get("fog_zones", [])
		var i := int(zl.get("zone", -1))
		if i < 0 or i >= zones.size(): return 1.0
		range_zone = zones[i]
	return lerpf(1.0, float(zl.get("light", 1.0)), fog_zone_weight(range_zone, s, count, closed))

## Ambient `a` at tunnel darkness `dark` (0 ... 1): a × lerp(1, mn, dark); mn = the scene's LIGHT_SCENE
## "tunnel_ambient" (tunnel_amb_min), default TUNNEL_AMBIENT_MIN.
static func tunnel_ambient(a: float, dark: float, mn := TUNNEL_AMBIENT_MIN) -> float:
	return a * lerpf(1.0, mn, clampf(dark, 0.0, 1.0))

## The camera's tunnel darkness (main.gd _tunnel_light, every frame): the ambient of the environment and of the
## mirror's tunnel environment follows it (tunnel_ambient of the track's value from apply()).
func set_tunnel_dark(dark: float) -> void:
	if dark == tunnel_dark: return
	tunnel_dark = dark
	env.ambient_light_energy = tunnel_ambient(ambient_track, dark, tunnel_amb_min)
	if mirror_env != null: mirror_env.ambient_light_energy = env.ambient_light_energy
	if mirror_open_env != null: mirror_open_env.ambient_light_energy = env.ambient_light_energy

## Sun shadow: soft (SUN_SOFT_* blur × softness) or the old hard values (SUN_SHADOW_*).
func set_soft_shadows(on: bool, softness: float) -> void:
	sun_filter = SUN_SOFT_FILTER if on else SUN_HARD_FILTER
	RenderingServer.directional_soft_shadow_filter_set_quality(sun_filter)
	sun.shadow_blur = maxf(SUN_SOFT_BLUR * softness, SUN_SOFT_BLUR_MIN) if on else SUN_SHADOW_BLUR
	sun_bias()

## Biases of the sun shadow for the current blur, filter, atlas and sun elevation (called by set_soft_shadows and
## apply: "Soft shadows", the softness and "Sun elevation" sliders, a track change).
func sun_bias() -> void:
	sun.shadow_bias = sun_bias_for(sun.shadow_blur)
	sun.shadow_normal_bias = sun_normal_bias_for(sun_sin_elevation(), sun.shadow_blur, SUN_FILTER_Q[sun_filter],
		float(ProjectSettings.get_setting("rendering/lights_and_shadows/directional_shadow/size", 4096)))

## The sun shadow's depth bias at blur `blur`: SUN_SHADOW_BIAS, raised below SUN_SHADOW_BLUR to keep the product with
## the blur (Godot multiplies the two). The same at every sun elevation.
static func sun_bias_for(blur: float) -> float:
	return SUN_SHADOW_BIAS * maxf(blur, SUN_SHADOW_BLUR) / blur

## The sun shadow's normal bias in shadow texels at sin(elevation) `sin_el`, blur `blur`, filter reach `q`
## (SUN_FILTER_Q) and shadow atlas size `atlas`; formula at SUN_SHADOW_NORMAL_BIAS. At the defaults: 2° 3.8, 12° 3.0,
## 25° 1.9, from about 29° up 1.5.
static func sun_normal_bias_for(sin_el: float, blur: float, q: float, atlas: float) -> float:
	var el := asin(clampf(sin_el, sin(deg_to_rad(SUN_ELEV_MIN)), sin(deg_to_rad(89.0))))
	var r := q * blur
	var dt := sun_bias_for(blur) * 0.01 * r * atlas * 0.5
	return maxf(SUN_SHADOW_NORMAL_BIAS, (r + 1.0 - dt * tan(el)) / cos(el))

## Sun shadow range d in m with its splits and fade (formula at SUN_SHADOW_MAX_DISTANCE).
func set_shadow_distance(d: float) -> void:
	var r := d / SUN_SHADOW_MAX_DISTANCE
	sun.directional_shadow_max_distance = d
	sun.directional_shadow_split_1 = SUN_SHADOW_SPLITS.x * pow(r, SUN_SHADOW_SPLIT_EXP.x) / d
	sun.directional_shadow_split_2 = SUN_SHADOW_SPLITS.y * pow(r, SUN_SHADOW_SPLIT_EXP.y) / d
	sun.directional_shadow_split_3 = SUN_SHADOW_SPLITS.z * pow(r, SUN_SHADOW_SPLIT_EXP.z) / d
	sun.directional_shadow_fade_start = 1.0 - SUN_SHADOW_FADE_M / d

## Game panel: "Soft shadows" checkbox, the softness slider (0 ... 2 × SUN_SOFT_BLUR) and "Shadow distance".
func add_shadow_controls(box: VBoxContainer) -> void:
	var soft := CheckBox.new(); soft.focus_mode = Control.FOCUS_NONE
	var k := HSlider.new(); k.min_value = 0.0; k.max_value = 2.0; k.step = 0.05; k.value = SUN_SOFT_DEFAULT_K
	k.focus_mode = Control.FOCUS_NONE
	k.tooltip_text = "Shadow blur × k (default %.2f)" % SUN_SOFT_DEFAULT_K
	var apply_soft := func(_v = null) -> void:
		k.editable = soft.button_pressed
		set_soft_shadows(soft.button_pressed, k.value)
		soft.text = "Soft shadows (blur × %.2f)" % k.value
	var args := OS.get_cmdline_user_args()
	soft.button_pressed = not "--hardshadows" in args
	for a in args:
		if a.begins_with("--softness="): k.value = float(a.substr(11))
	soft.toggled.connect(apply_soft); k.value_changed.connect(apply_soft)
	apply_soft.call()   # (a Range outside the tree emits no value_changed)
	box.add_child(soft); box.add_child(k)
	# one row: "Shadow distance 500 m" + slider
	var dl := Label.new(); dl.add_theme_font_size_override("font_size", 13)
	var ds := HSlider.new(); ds.min_value = SUN_SHADOW_DIST_MIN; ds.max_value = SUN_SHADOW_DIST_MAX; ds.step = 10.0
	ds.focus_mode = Control.FOCUS_NONE; ds.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ds.size_flags_vertical = Control.SIZE_SHRINK_CENTER; ds.tooltip_text = "Sun shadow range"
	var dist := func(v: float) -> void:
		set_shadow_distance(v); dl.text = "Shadow distance %d m" % v
	ds.value = SUN_SHADOW_MAX_DISTANCE
	for a in args:
		if a.begins_with("--shadowdist="): ds.value = float(a.substr(13))
	ds.value_changed.connect(dist); dist.call(ds.value)   # (a Range outside the tree emits no value_changed)
	var drow := HBoxContainer.new(); box.add_child(drow); drow.add_child(dl); drow.add_child(ds)

## Game panel, light group (Reloaded only): "Sun elevation" (SUN_ELEV_MIN ... _MAX degrees) and "Sun heading"
## (0 ... 359 degrees, the horizon picture's sense: sun_rot.y = -heading) sliders, step 1. They start at the scene's
## sun_rot (LIGHT_SCENE incl. the variant, else SUN_ROTATION_DEG) and go back to it on every track or variant change
## (reset_sun). --sunelev=<deg> / --sunheading=<deg> replace the scene's value on every track (they persist across
## track changes like the other options; the slider then resets to the option's value). Moving one turns the sun
## live and re-runs apply (contrast_light with the new elevation, mirror environment, the coat's glint,
## bloom / haze) and turns the props' sun-facing shadow copies (sun_moved: main.gd _turn_sun_shadows): the same as that sun_rot in
## LIGHT_SCENE. Labels: the value and the scene's value.
func add_sun_controls(box: VBoxContainer) -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--sunelev="): sun_elev_cli = clampf(float(a.substr(10)), SUN_ELEV_MIN, SUN_ELEV_MAX)
		if a.begins_with("--sunheading="): sun_heading_cli = fposmod(float(a.substr(13)), 360.0)
	reset_sun()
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
		func(v: float) -> void: sun_elev_set = v; apply())
	var h: Array = mk.call(0.0, 359.0,
		"Sun direction in degrees as in the horizon picture (0 = its x = 0, growing with x; reset on a track change)",
		func(v: float) -> void: sun_heading_set = v; apply())
	sun_elev_label = e[0]; sun_elev_slider = e[1]; sun_heading_label = h[0]; sun_heading_slider = h[1]
	apply()

## Game panel, light group (Reloaded only): "Ambient" slider, 0 ... AMBIENT_K_MAX × the track's ambient (LIGHT_SCENE),
## default 1, --ambient=<k>; applied at once (apply). The label shows the resulting ambient energy.
func add_ambient_control(box: VBoxContainer) -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--ambient="): ambient_k = clampf(float(a.substr(10)), 0.0, AMBIENT_K_MAX)
	ambient_label = Label.new(); ambient_label.add_theme_font_size_override("font_size", 13)
	ambient_label.add_theme_color_override("font_color", Color(1, 0.85, 0.3))
	var sl := HSlider.new(); sl.min_value = 0.0; sl.max_value = AMBIENT_K_MAX; sl.step = 0.05; sl.value = ambient_k
	sl.focus_mode = Control.FOCUS_NONE; sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sl.tooltip_text = "Ambient light × k on top of the track's own value (1 = default; base %.2f)" % AMBIENT_ENERGY
	sl.value_changed.connect(func(v: float) -> void: ambient_k = v; apply())
	var row := HBoxContainer.new(); box.add_child(row); row.add_child(ambient_label); row.add_child(sl)
	apply()

## Game panel, light group (Reloaded only): "Brightness" slider BRIGHTNESS_K_MIN ... _MAX × the track's brightness
## (LIGHT_SCENE), default 1, --brightness=<k>; scales sun and ambient together (same contrast); applied at once
## (apply). The label shows the resulting ambient and sun energy before the shadow contrast.
func add_brightness_control(box: VBoxContainer) -> void:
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
	sl.value_changed.connect(func(v: float) -> void: brightness_k = v; apply())
	var row := HBoxContainer.new(); box.add_child(row); row.add_child(brightness_label); row.add_child(sl)
	apply()

## Game panel, light group (Reloaded only): "Shadow contrast" slider -1 ... 1 (SHADOW_CONTRAST_MAX_REDUCTION,
## SHADOW_FLATTEN_MAX), default 0, --shadowcontrast=<c>; added to the track's LIGHT_SCENE contrast; applied at once
## (apply). The label shows the final ambient and sun energy.
func add_shadow_contrast_control(box: VBoxContainer) -> void:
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
	sl.value_changed.connect(func(v: float) -> void: shadow_contrast = v; apply())
	var row := HBoxContainer.new(); box.add_child(row); row.add_child(contrast_label); row.add_child(sl)
	add_shadow_min_control(box)
	apply()

## Game panel, light group: "Low-sun shadow" d (0 ... SHADOW_MIN_MAX, default SHADOW_MIN_DEFAULT, --shadowmin=<d>):
## the sun carries at least d of a level sunlit surface's brightness L (shadow_floor, before the shadow contrast).
func add_shadow_min_control(box: VBoxContainer) -> void:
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
	sl.value_changed.connect(func(v: float) -> void: shadow_min = v; apply())
	var row := HBoxContainer.new(); box.add_child(row); row.add_child(shadow_min_label); row.add_child(sl)

## Game panel, light group below "Light glow" (Reloaded only): "Bloom" slider 0 ... BLOOM_K_MAX (default 1, --bloom=<k>)
## × the track's bloom (glow intensity, 0 = glow off) and "Haze" slider 0 ... HAZE_K_MAX (default 1, --haze=<k>)
## × the track's haze density (0 = fog off) and "Volumetric fog" 0 ... VOL_FOG_K_MAX (default 1, --volfog=<k>) × the
## LIGHT_SCENE vol_fog density (0 = off; tracks without vol_fog: none); applied at once (apply_post).
## and "Sun haze" 0 ... SUN_HAZE_K_MAX (default 1, --sunhaze=<k>) × LIGHT_SCENE sun_haze "energy".
## Panel: "Bloom" into `box`, "Haze", "Sun haze", "Volumetric fog" and "Sun shafts" into `fog_box` (null: `box`).
func add_post_controls(box: VBoxContainer, fog_box: VBoxContainer = null) -> void:
	if fog_box == null: fog_box = box
	var dest := [box]       # where mk puts its row
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--bloom="): bloom_k = clampf(float(a.substr(8)), 0.0, BLOOM_K_MAX)
		if a.begins_with("--haze="): haze_k = clampf(float(a.substr(7)), 0.0, HAZE_K_MAX)
		if a.begins_with("--sunhaze="): sunhaze_k = clampf(float(a.substr(10)), 0.0, SUN_HAZE_K_MAX)
		if a.begins_with("--volfog="): volfog_k = clampf(float(a.substr(9)), 0.0, VOL_FOG_K_MAX)
		if a.begins_with("--sunshafts="): sunshaft_k = clampf(float(a.substr(12)), 0.0, SUN_SHAFT_K_MAX)
	var mk := func(lo: float, hi: float, v: float, tip: String, on_change: Callable) -> Label:
		var l := Label.new(); l.add_theme_font_size_override("font_size", 13)
		l.add_theme_color_override("font_color", Color(1, 0.85, 0.3))
		var sl := HSlider.new(); sl.min_value = lo; sl.max_value = hi; sl.step = 0.05; sl.value = v
		sl.focus_mode = Control.FOCUS_NONE; sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		sl.tooltip_text = tip; l.tooltip_text = tip; l.mouse_filter = Control.MOUSE_FILTER_PASS
		sl.value_changed.connect(on_change)
		var row := HBoxContainer.new(); (dest[0] as VBoxContainer).add_child(row); row.add_child(l); row.add_child(sl)
		return l
	bloom_label = mk.call(0.0, BLOOM_K_MAX, bloom_k,
		"Halo around the bright HDR lights (emissive lamps, neon, the car's sun glint) × the track's bloom;\n0 = off. Sky and sunlit surfaces stay below the threshold",
		func(v: float) -> void: bloom_k = v; apply_post())
	dest[0] = fog_box
	haze_label = mk.call(0.0, HAZE_K_MAX, haze_k,
		"Distance haze (depth fog) × the track's density, in the colour of the horizon at the skyline;\n0 = off. The horizon picture itself is not fogged",
		func(v: float) -> void: haze_k = v; apply_post())
	sunhaze_label = mk.call(0.0, SUN_HAZE_K_MAX, sunhaze_k,
		"The distance haze glows towards the low sun (scenery, sea and painted sky) × the track's value;\n0 = off. Only on tracks with a sun_haze entry (CL3 in the evening)",
		func(v: float) -> void: sunhaze_k = v; apply_post())
	volfog_label = mk.call(0.0, VOL_FOG_K_MAX, volfog_k,
		"Volumetric fog near the camera (glowing mist around the lamps) × the track's density;\n0 = off. Only on tracks with a vol_fog entry (TR3); not in the rear-view mirror",
		func(v: float) -> void: volfog_k = v; apply_post())
	sunshaft_label = mk.call(0.0, SUN_SHAFT_K_MAX, sunshaft_k,
		"Sun light in the volumetric fog (shafts through the trees) × the track's value; 0 = off.\nOnly with volumetric fog (TR3)",
		func(v: float) -> void: sunshaft_k = v; apply_post())
	apply_post()
