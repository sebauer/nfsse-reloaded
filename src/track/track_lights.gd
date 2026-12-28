## Reloaded only (the game draws everything unlit; its lamps are painted into the textures, toolkit/docs/EXE.md
## "Lights in the tracks"): real Godot lights at the lamps the game paints, at the bulbs hanging in TR3's barn
## (roadside sprites, prop slot 34) and at the lamps under the steel trusses of TR7's foundry hall (prop slot 22).
## Data: res://data/lights/tunnels_<T>.json (our own measurements of where the lamps are, not EA data; format in
## docs/GRAPHICS.md "Tunnel lights"), groups of lamps with a light class and a colour.
## Tunnels without painted lamps get no lights (they stay dark).
##
## A fixed pool of POOL_SIZE OmniLight3D (shadows: the car's only, car_shadows below) follows the camera: each
## frame the lamps of the nodes from BEHIND_NODES before the camera's segment to the node where the road ahead has
## run fade_far() m (42 ... 44 nodes at 250 m; lamps sorted by node, so this is a window, not a scan of all lamps) are ranked by distance, those
## behind the camera counting BEHIND_WEIGHT times farther; the best POOL_SIZE get a light. A light whose lamp drops
## out of the set fades out (FADE_TIME) and only then moves to another lamp, where it fades in from 0: nothing pops.
## On top the energy fades with the distance (fade_near() ... fade_far() = FADE_NEAR ... FADE_FAR × "Light
## distance") and with the camera's tunnel amount (TrackModes.tunnel_amount: OUTSIDE_GAIN outside, 1 inside).
## Game panel "Track lights" (all pool lights: tunnels, street lamps, fires, signs ...; default on, --nolights), "Light strength" (0 ... 2, --lightstrength=<k>) and
## "Light distance" (DISTANCE_MIN ... DISTANCE_MAX × the fade distances, --lightdistance=<k or m>).
##
## Kinds (KINDS, one file each, the same format): tunnels_<T>.json (above), street_<T>.json (the street lamps of the
## roadside sprites: curved lamps, floodlight masts, lantern and globe posts, at the lens drawn on the glb quad),
## fire_<T>.json (TR4's burning oil barrels, the energy following the sprite's animation frame) and edge_<T>.json
## (TR4's barrier light tubes), signs_<T>.json (TR4's other glowing sprites: barrier flashers, the Cash Cabaret
## sign, the running neon strips, the fairy-light trees; the fire format, a frame table can also carry a colour per
## frame; also TR7's curve chevrons and CY1's LED sign), towers_<T>.json (TR4's magenta obelisks
## painted into the outermost terrain strips; the edge format) and foundry_<T>.json (TR7's foundry: the pour streams and
## their sparks in the fire format, and the molten channel in the hall floor, lamps without a prop).
## A lamp has a class (CLASSES: energy, range, attenuation, inset towards the road, flicker, reflection size and
## radiance), the file's "gain" (the track's lamp gain: night 1.0; the street lamps of CL1, CY1-3, TR2, which burn
## only on their evening T variants, 1.5 to show against the low sun), optionally its prop (the roadside sprite it belongs to: knocked over,
## TrackRoad.knocked, its light goes out) and the group's "anim" (frame table: the light follows the sprite's frame,
## main.gd prop_anim_frame on the same 60 Hz race clock; with "frame_rgb" also its colour).
## Street lamps burn only in a dark scene (street_on: SceneLight LIGHT_SCENE "dark" of the track and variant, as for
## the headlights: the night tracks TR3, TR4, TR7 with their R variants, and every T variant); on a day scene (CL1,
## CY1-3, TR2 standard and R) they are not loaded (the author, 2026-12-06). The other kinds burn on every scene.
##
## Car reflections (car_mesh.gd set_lights / LIGHT_GLSL): car_lights() hands the car the CarMesh.LIGHT_MAX pool lights with
## energy nearest to it: the painted lamp's position (no inset: the reflection shows the lamp where it is drawn), its
## size and its radiance (colour × the class's radiance × the light's current share of its class energy, i.e. after
## "Light strength", OUTSIDE_GAIN, the pool fade, the distance fade and the flicker). So every light of the pool
## reflects, and a light fading out fades out of the reflection too; no pool light (--nolights), no reflection.
##
## Car shadows (car_shadows, from main.gd after update): the shadow_count pool lights that contribute most at the car
## (light_energy × Godot's omni attenuation at the car's distance, 0 beyond the range) and at least shadow_min there
## (lights the car hardly sees get none, whatever the count) cast a shadow of the car only:
## shadow_caster_mask = CarMesh.CAR_LAYER, so the track and its props never cast (no pool shadows of walls, no
## self-shadowing of the track, cheap: one small caster per shadow). Hysteresis: a light holding a shadow ranks
## SHADOW_HYST times stronger, so two similar lamps do not swap back and forth. The shadow fades with
## shadow_opacity (0 ... shadow_opacity over SHADOW_FADE_TIME); at most shadow_count lights have shadow_enabled at any
## time, a newcomer waits until a leaving shadow has faded out. Game panel "Car shadows from lights" (0 ... SHADOW_MAX,
## 0 = off, --lightshadows=<n>), "Light shadow threshold" (shadow_min, --lightshadowmin=<f>) and "Light shadow
## opacity" (--lightshadowopacity=<f>). Atlas: project.godot rendering/lights_and_shadows/positional_shadow
## (quadrants sized for SHADOW_MAX omni shadows, docs/LIGHTING.md 1.5 / 2.3).
class_name TrackLights
extends Node3D

const POOL_SIZE := 96             # >= the peak of lamps ranked within FADE_NEAR on every track, see docs/LIGHTING.md 3.4
const KINDS := ["tunnels", "street", "fire", "edge", "signs", "towers", "foundry"]   # data/lights/<kind>_<T>.json
const STREET_KIND := "street"     # the kind that burns only in a dark scene (street_on)
## Light classes (tunnel_ceiling: lamps in the roof, about 7 ... 8 m above the road; tunnel_wall: lamps high on the
## walls, 8 ... 15 m up and about 9 m to the side (TR3, TR6), hence the longer range; tunnel_wall_low: the small lamps
## low on CY3's walls; tunnel_bulb: the bulbs of TR3's barn, hanging free 8.3 m above the road centre every 4 nodes
## (about 24 m), hence the long range and a softer attenuation; inset 0.3 puts the light about 1.2 m under the truss
## crossbeam, so the beam gets no hot spot; tunnel_truss: the lamps under TR7's hall trusses, 22.4 m above the road,
## two per truss 49.5 m apart (one over the road, one over the hall floor 46 m to the left), a truss every 8 ... 12
## nodes: long range and a soft attenuation so the pools reach the road). energy / range / attenuation: OmniLight3D; inset: m the light is moved from the painted lamp
## towards a point TARGET_HEIGHT m above the road centre (a light inside the ceiling would only burn a hot spot into
## it); flicker: 0 = steady, else the relative energy dip at flicker_hz (fire, step 2); outside (optional): the
## energy factor with the camera outside a tunnel, default OUTSIDE_GAIN (TR7's hall is node mode 17, no tunnel by
## its mode, but fully roofed: 1.0).
## Reflection in the car (car_lights, car_mesh.gd LIGHT_GLSL): size = m, radius of the lamp seen as a sphere;
## length (optional, default 0) = m, for a later tube / segment class (TR4's barrier tubes: not drawn as a tube yet,
## see car_mesh.gd LIGHT_GLSL); radiance = the lamp's brightness in the reflection at full class energy (× colour):
## a mirror (the coat at grazing angles, chrome) shows the lamp that bright, the coat head-on 4 % of it.
const CLASSES := {
	"tunnel_ceiling": {"energy": 2.0, "range": 14.0, "attenuation": 1.2, "inset": 0.6, "flicker": 0.0, "flicker_hz": 0.0,
			"size": 0.6, "radiance": 8.0},
	"tunnel_wall": {"energy": 2.0, "range": 18.0, "attenuation": 1.2, "inset": 0.8, "flicker": 0.0, "flicker_hz": 0.0,
			"size": 0.5, "radiance": 8.0},
	"tunnel_wall_low": {"energy": 0.8, "range": 8.0, "attenuation": 1.2, "inset": 0.4, "flicker": 0.0, "flicker_hz": 0.0,
			"size": 0.3, "radiance": 5.0},
	"tunnel_bulb": {"energy": 4.5, "range": 20.0, "attenuation": 1.0, "inset": 0.3, "flicker": 0.0, "flicker_hz": 0.0,
			"size": 0.6, "radiance": 10.0},
	"tunnel_truss": {"energy": 10.0, "range": 40.0, "attenuation": 0.7, "inset": 0.3, "flicker": 0.0, "flicker_hz": 0.0, "outside": 1.0,
			"size": 1.2, "radiance": 10.0},
	# street lamps (street_<T>.json; × the file's gain): the light hangs `inset` m under the lens, towards the road.
	# street_sodium: the curved amber lamps of CL1 / CY1-3, lens 8.4 ... 9.4 m up; street_sodium_dim: TR7's curved
	# lamps, 12 m up (longer range, softer); street_white: TR2's floodlight masts, 13.6 m; street_warm: TR3's lantern
	# posts, 7.1 m: gas lamps glowing all around, not shining down, so the light sits in the glass (inset 0) and
	# reaches 22 m (was inset 0.25, range 18; the glass glows through a "sprites" entry, emissive_TR3.json); street_globe: TR4's globe lamp posts at the start, 15.5 m (the globe is 2.5 m wide: big reflection).
	"street_sodium": {"energy": 5.0, "range": 22.0, "attenuation": 1.0, "inset": 0.3, "flicker": 0.0, "flicker_hz": 0.0, "outside": 1.0,
			"size": 0.35, "radiance": 8.0},
	"street_sodium_dim": {"energy": 5.0, "range": 28.0, "attenuation": 0.9, "inset": 0.3, "flicker": 0.0, "flicker_hz": 0.0, "outside": 1.0,
			"size": 0.35, "radiance": 6.0},
	"street_white": {"energy": 7.0, "range": 32.0, "attenuation": 1.0, "inset": 0.4, "flicker": 0.0, "flicker_hz": 0.0, "outside": 1.0,
			"size": 0.8, "radiance": 10.0},
	"street_warm": {"energy": 4.0, "range": 22.0, "attenuation": 1.0, "inset": 0.0, "flicker": 0.0, "flicker_hz": 0.0, "outside": 1.0,
			"size": 0.3, "radiance": 7.0},
	"street_globe": {"energy": 8.0, "range": 34.0, "attenuation": 1.0, "inset": 0.3, "flicker": 0.0, "flicker_hz": 0.0, "outside": 1.0,
			"size": 1.2, "radiance": 6.0},
	# fire_barrel: TR4's burning oil barrels (fire_TR4.json), the light in the flame core 2.3 m above the sprite's foot,
	# 12 ... 14 m to the side of the node, 6 ... 7 m from the road edge, behind the fence: hence the 20 m range;
	# its energy follows the sprite's frame (the group's "anim" table) and flickers on top (flicker: the energy dips
	# by up to this share, two sines at flicker_hz and 2.37 × it, a phase per barrel).
	"fire_barrel": {"energy": 6.0, "range": 20.0, "attenuation": 1.0, "inset": 0.0, "flicker": 0.15, "flicker_hz": 6.0, "outside": 1.0,
			"size": 0.5, "radiance": 8.0},
	# edge_tube: the light tubes on top of TR4's barriers (edge_TR4.json), a light every 4 nodes (24 m) per side,
	# 0.5 ... 1 m above the road, moved 0.43 m off the tube towards the road. length = 0: reflected as a sphere for now
	# (a tube needs its axis in the shader, docs/GRAPHICS.md "Light reflections on the car").
	"edge_tube": {"energy": 5.0, "range": 16.0, "attenuation": 1.0, "inset": 0.43, "flicker": 0.0, "flicker_hz": 0.0, "outside": 1.0,
			"size": 0.3, "radiance": 8.0, "length": 0.0},
	# TR4's other glowing sprites (signs_TR4.json), all with a frame table: flasher: the two lamps on the barriers at
	# nodes 421-433 (6 barriers, 6 ... 13 m from the road, 2.75 m above the foot), on / off with the sprite's frame
	# (left and right alternate, 10 / 60 s each); neon_sign: the Cash Cabaret sign above the tunnel portal (18.4 m above
	# the road: long range), colour and energy per frame; neon_strip: the running light of the 30 m neon strips near
	# the arch (21 m up, 22 ... 33 m from the road), one lamp per spot position, each on in its frame only;
	# fairy_tree: the trees with fairy lights at the start (weak, static, 4 m from the road).
	"flasher": {"energy": 7.0, "range": 18.0, "attenuation": 1.0, "inset": 0.0, "flicker": 0.0, "flicker_hz": 0.0, "outside": 1.0,
			"size": 0.3, "radiance": 10.0},
	"neon_sign": {"energy": 9.0, "range": 28.0, "attenuation": 1.0, "inset": 0.0, "flicker": 0.0, "flicker_hz": 0.0, "outside": 1.0,
			"size": 1.5, "radiance": 4.0},
	"neon_strip": {"energy": 9.0, "range": 34.0, "attenuation": 0.9, "inset": 0.0, "flicker": 0.0, "flicker_hz": 0.0, "outside": 1.0,
			"size": 1.0, "radiance": 6.0},
	"fairy_tree": {"energy": 1.5, "range": 10.0, "attenuation": 1.0, "inset": 0.0, "flicker": 0.0, "flicker_hz": 0.0, "outside": 1.0,
			"size": 0.6, "radiance": 3.0},
	# tower_neon: TR4's magenta obelisks (towers_TR4.json), about 14 m outside the road edge, 0 ... 12 m above the road;
	# weak (the painted strips glow through data/lights/emissive_TR4.json), the range just reaches the road edge.
	"tower_neon": {"energy": 2.5, "range": 22.0, "attenuation": 1.0, "inset": 0.5, "flicker": 0.0, "flicker_hz": 0.0, "outside": 1.0,
			"size": 0.6, "radiance": 4.0},
	# signs_<T>.json besides TR4's: chevron: TR7's curve chevron signs (5 x 3 m, 6 m up, 11 ... 24 m from the road), one
	# lamp per chevron (left / right, alternating with the sprite's 2 frames), weak; led_sign: CY1's amber LED sign
	# EXPRESS LANES CLOSED hanging over the road edge (7 m up), weak.
	"chevron": {"energy": 2.0, "range": 12.0, "attenuation": 1.0, "inset": 0.3, "flicker": 0.0, "flicker_hz": 0.0, "outside": 1.0,
			"size": 0.4, "radiance": 6.0},
	"led_sign": {"energy": 2.0, "range": 12.0, "attenuation": 1.0, "inset": 0.3, "flicker": 0.0, "flicker_hz": 0.0, "outside": 1.0,
			"size": 1.0, "radiance": 4.0},
	# TR7's foundry (foundry_TR7.json; the hall is roofed but no tunnel by its node mode: outside 1.0): molten_pour: the
	# molten metal poured from the ladles (9 streams, 34 ... 41 m left of the road, the stream's centre about 9 m up,
	# 28 ... 35 m from the road edge), a slow small flicker; the light sits 7 m off the stream towards the road (inset;
	# the car still reflects the stream itself) so that range 30 still reaches the road edge (range 40 at the stream
	# covered the whole hall: every pixel paid for it), attenuation 0.7 keeps the road about as bright as before;
	# sparks: the spark bursts at the pours (13, mostly 13 ... 15 m left, 7 ... 10 m up), energy per sprite frame;
	# molten_channel: the glowing channel in the hall floor (0/03B0, 41 m left), a light every 8 nodes (about 48 m) 3 m
	# above it (was every 4 nodes at 1.5 m and energy 5: about the same light on the floor with half the lights).
	"molten_pour": {"energy": 8.0, "range": 30.0, "attenuation": 0.7, "inset": 7.0, "flicker": 0.08, "flicker_hz": 2.0, "outside": 1.0,
			"size": 1.0, "radiance": 8.0},
	"sparks": {"energy": 3.0, "range": 12.0, "attenuation": 1.0, "inset": 0.0, "flicker": 0.0, "flicker_hz": 0.0, "outside": 1.0,
			"size": 0.5, "radiance": 6.0},
	"molten_channel": {"energy": 7.0, "range": 30.0, "attenuation": 0.9, "inset": 0.0, "flicker": 0.0, "flicker_hz": 0.0, "outside": 1.0,
			"size": 2.0, "radiance": 6.0},
}
const TARGET_HEIGHT := 2.5
const AHEAD_MAX := 200            # nodes: cap of the search window ahead (it ends where the road has run fade_far() m)
const BEHIND_NODES := 4
const BEHIND_WEIGHT := 2.5        # a lamp behind the camera ranks as if this many times farther
const FADE_NEAR := 150.0          # m from the camera: full energy up to here (× "Light distance")
const FADE_FAR := 250.0           # m: zero from here (× "Light distance")
const DISTANCE_MIN := 0.5         # "Light distance" slider range (× FADE_NEAR / FADE_FAR)
const DISTANCE_MAX := 2.0
const FADE_TIME := 0.35           # s, fade in / out of a pool light when its lamp joins / leaves the set
const OUTSIDE_GAIN := 0.4         # energy with the camera outside a tunnel (tunnel amount 0); 1 inside
const SHADOW_MAX := 16            # "Car shadows from lights" slider maximum (the positional atlas holds 20 omni shadows)
const SHADOW_FADE_TIME := 0.3     # s, a car shadow fades in / out over this (shadow_opacity 0 ... the slider's)
const SHADOW_HYST := 1.5          # a light holding a shadow ranks this many times stronger (no swapping back and forth)
const SHADOW_MIN_SCORE := 0.05    # default "Light shadow threshold": contribution at the car below this: no shadow
                                  # (5 % of a unit light: a shadow of it would hardly show; a TR4 tube 13 m away: 0.12)
const SHADOW_MIN_MAX := 0.5       # "Light shadow threshold" slider maximum
const SHADOW_BIAS := 0.05         # omni shadow_bias (Godot default 0.1): the car's own lamp shadow without acne
const SHADOW_NORMAL_BIAS := 0.6   # omni shadow_normal_bias (default 1.0): lower keeps the shadow at the tyres
const SHADOW_BLUR := 1.5          # omni shadow_blur (default 1.0): a lamp is no point, the shadow is soft

static var enabled := true        # "Track lights" (--nolights)
static var strength := 1.0        # "Light strength" (--lightstrength=<k>)
static var scene_gain := 1.0       # SceneLight "lamps" / "lamp_reach" of the scene (TR4): × energy and range of the
static var scene_reach := 1.0      # pool lights in the open. What they light gets it, their image in the car's paint does not (car_lights)
static var distance := 1.0        # "Light distance" (--lightdistance=<k or m>): × FADE_NEAR / FADE_FAR and the window
static var shadow_count := 8      # "Car shadows from lights" (--lightshadows=<n>, 0 ... SHADOW_MAX, 0 = off)
static var shadow_min := SHADOW_MIN_SCORE   # "Light shadow threshold" (--lightshadowmin=<f>, 0 ... SHADOW_MIN_MAX)
static var shadow_opacity := 0.8  # "Light shadow opacity" (--lightshadowopacity=<f>, 0 ... 1)
static var vol_gain := 1.0        # SceneLight LIGHT_SCENE vol_fog "lamp_energy": × each class's "vol" = the pool light's
								  # light_volumetric_fog_energy (only seen where the scene has volumetric fog)

static var vol_near := VOL_NEAR_NONE  # SceneLight vol_fog "lamp_near" / "lamp_far": the bell (light_volumetric_fog_energy)
static var vol_far := VOL_FAR_NONE    # of a lamp fades out from vol_near to vol_far m, so it never meets the fog's length
const VOL_NEAR_NONE := 1.0e6
const VOL_FAR_NONE := 2.0e6

static func fade_near() -> float: return FADE_NEAR * distance
static func fade_far() -> float: return FADE_FAR * distance

var road: TrackRoad
var lamp_pos := PackedVector3Array()   # Reloaded axes, inset applied; sorted by node
var lamp_raw := PackedVector3Array()   # the painted lamp itself (no inset): the car reflects it here
var lamp_node := PackedInt32Array()
var lamp_color := PackedColorArray()
var lamp_class: Array[Dictionary] = []
var lamp_gain := PackedFloat32Array()  # the file's "gain" (the track's lamp gain for this kind)
var lamp_prop := PackedInt32Array()    # roadside prop of the lamp (TrackRoad prop index), -1 = none
var lamp_anim := PackedInt32Array()    # index into `anims` (the group's frame table), -1 = none
var anims: Array[Dictionary] = []      # {"delay": 1/60 s per frame, "gain": PackedFloat32Array per frame, "rgb": PackedColorArray per frame or empty}
var node_first := PackedInt32Array()   # lamps of node n: node_first[n] ..< node_first[n + 1]
var refl_ps := PackedVector4Array()    # car_lights: per reflected light world position (xyz), size (w)
var refl_cl := PackedVector4Array()    # its radiance (rgb), length (w; 0 = sphere)
var refl_n := 0                        # reflected lights in refl_ps / refl_cl
var pool: Array[OmniLight3D] = []
var pool_lamp := PackedInt32Array()    # lamp index of each pool light, -1 = free
var pool_w := PackedFloat32Array()     # its fade weight 0 ... 1 (FADE_TIME)
var active := 0                        # pool lights with energy > 0 in the last update
var max_active := 0                    # highest `active` seen (verify/track_lights.gd)
var wanted := 0                        # lamps in reach in the last update (before the cut to POOL_SIZE)
var max_wanted := 0                    # highest `wanted` seen (verify/track_lights.gd: is the pool big enough?)
var min_cut := INF                     # smallest rank distance of a lamp in reach left without a light (pool full)
var near := 0                          # lamps ranked within fade_near() in the last update
var max_near := 0                      # highest `near` seen (verify/track_lights.gd: POOL_SIZE must cover it)
var window := 0                        # nodes searched in the last update (BEHIND_NODES + ahead)
var max_window := 0
var step_len := PackedFloat32Array()   # m from node n to node n + 1 along the road (the window's length ahead)
var clock := 0.0
var race_clock := 0                    # main.gd: race_start.clock (60 Hz), drives the "anim" frame tables
var anim_on := true                    # main.gd: "Animated props" (off: frame 0, as the sprites)
var shadow_w := PackedFloat32Array()   # car shadow fade weight of each pool light 0 ... 1 (SHADOW_FADE_TIME)
var shadow_lamp := PackedInt32Array()  # the lamp the pool light's shadow belongs to (-1 = none)
var shadow_on := {}                    # pool index -> true: holds a car shadow (fading in or full)
var shadow_score := PackedFloat32Array()   # car_shadows: contribution at the car per pool light (verify)
var pool_vol := PackedFloat32Array()   # light_volumetric_fog_energy set on each pool light (set only when it changes)
var shadows := 0                       # pool lights with shadow_enabled after the last car_shadows
var max_shadows := 0

func _ready() -> void:
	for i in POOL_SIZE:
		var l := OmniLight3D.new(); l.name = "track_light_%d" % i
		l.shadow_enabled = false; l.visible = false; l.light_energy = 0.0
		l.light_specular = 0.5
		l.shadow_caster_mask = CarMesh.CAR_LAYER | Cockpit3D.LAYER       # only the car casts (car_shadows)
		l.light_cull_mask = ~Cockpit.PROBE_SUN_LAYER   # the cockpit probe's "sun" quad: lamps = "all" - "sun" (cockpit.gd)
		l.shadow_bias = SHADOW_BIAS; l.shadow_normal_bias = SHADOW_NORMAL_BIAS; l.shadow_blur = SHADOW_BLUR
		l.shadow_opacity = 0.0
		add_child(l); pool.append(l)
	pool_lamp.resize(POOL_SIZE); pool_lamp.fill(-1)
	pool_w.resize(POOL_SIZE)
	shadow_w.resize(POOL_SIZE); shadow_lamp.resize(POOL_SIZE); shadow_lamp.fill(-1); shadow_score.resize(POOL_SIZE)
	pool_vol.resize(POOL_SIZE); pool_vol.fill(1.0)        # Godot's default light_volumetric_fog_energy

## Loads the lamps of `r`'s track (none for the test ground or a track without data/lights/ files). `v`: the texture
## variant (main.gd variant: "", "T", "R"); a group's "variant_rgb" {"<V>": [r, g, b]} replaces its "rgb" there (TR6 T:
## the mine lamps are painted white instead of cyan). Street lamps only where street_on (a dark scene).
func load_track(r: TrackRoad, v: String = "") -> void:
	road = r
	lamp_pos.clear(); lamp_raw.clear(); lamp_node.clear(); lamp_color.clear(); lamp_class.clear()
	lamp_gain.clear(); lamp_prop.clear(); lamp_anim.clear(); anims.clear()
	node_first.clear(); refl_ps.clear(); refl_cl.clear(); refl_n = 0; max_wanted = 0; min_cut = INF
	max_near = 0; max_window = 0; step_len.clear()
	pool_lamp.fill(-1); pool_w.fill(0.0)
	shadow_w.fill(0.0); shadow_lamp.fill(-1); shadow_on.clear(); shadows = 0; max_shadows = 0
	for l in pool: l.visible = false; l.light_energy = 0.0; l.shadow_enabled = false; l.shadow_opacity = 0.0
	if road == null: return
	var lamps: Array = []                  # [node, pos, colour, class, painted pos, gain, prop, anim]
	for kind: String in KINDS:
		if kind == STREET_KIND and not street_on(road.track_name, v): continue   # day scene: street lamps off
		var path := GamePaths.light_json(kind, road.track_name)
		if not FileAccess.file_exists(path): continue
		var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if typeof(d) != TYPE_DICTIONARY: continue
		var gain := float(d.get("gain", 1.0))
		for g: Dictionary in d.get("groups", []):
			var cls: Dictionary = CLASSES.get(str(g.get("class", "")), CLASSES.tunnel_ceiling)
			var rgb: Array = (g.get("variant_rgb", {}) as Dictionary).get(v, g.get("rgb", [255, 255, 255]))
			var col := Color8(int(rgb[0]), int(rgb[1]), int(rgb[2]))
			var ai := -1
			if g.has("anim"):
				var a: Dictionary = g.anim
				var fc := PackedColorArray()
				for c: Array in a.get("frame_rgb", []): fc.append(Color8(int(c[0]), int(c[1]), int(c[2])))
				anims.append({"delay": maxi(int(a.get("delay", 1)), 1), "gain": PackedFloat32Array(a.get("frame_gain", [1.0])), "rgb": fc})
				ai = anims.size() - 1
			for e: Array in g.get("lamps", []):
				var n := int(e[0])
				if n < 0 or n >= road.count: continue
				var p := Vector3(-float(e[1]), float(e[2]), float(e[3]))      # TRI -> Reloaded (TrackRoad)
				var pi := int(e[4]) if e.size() > 4 else -1
				if pi >= road.knocked.size(): pi = -1
				lamps.append([n, _inset(n, p, float(cls.inset)), col, cls, p, gain, pi, ai])
	lamps.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	step_len.resize(road.count)
	for n in road.count: step_len[n] = road.pos[n].distance_to(road.pos[road.node(n + 1)])
	node_first.resize(road.count + 1)
	var j := 0
	for n in road.count + 1:
		while j < lamps.size() and int(lamps[j][0]) < n: j += 1
		node_first[n] = j
	for e: Array in lamps:
		lamp_node.append(e[0]); lamp_pos.append(e[1]); lamp_color.append(e[2]); lamp_class.append(e[3])
		lamp_raw.append(e[4]); lamp_gain.append(e[5]); lamp_prop.append(e[6]); lamp_anim.append(e[7])

## Whether the street lamps (street_<T>.json) of track `track`, variant `v` burn: only in a dark scene (SceneLight
## light_scene "dark", the same flag that turns the headlights on in Auto).
static func street_on(track: String, v: String = "") -> bool:
	return bool(SceneLight.light_scene(track, v).get("dark", false))

## The painted lamp moved `d` m towards TARGET_HEIGHT above the road centre of node `n`.
func _inset(n: int, p: Vector3, d: float) -> Vector3:
	var c := road.pos[n] + road.right[n] * ((road.verge_r[n] - road.verge_l[n]) * 0.5) + Vector3.UP * TARGET_HEIGHT
	return p + (c - p).normalized() * minf(d, p.distance_to(c))

func lamp_count() -> int:
	return lamp_pos.size()

## The lights the car at `p` (world) reflects: the CarMesh.LIGHT_MAX pool lights with energy nearest to `p`, nearest first,
## into refl_ps (position of the painted lamp, size), refl_cl (colour × class radiance × light_energy / class energy,
## length); returns their number (refl_n). Call after update() of the frame.
func car_lights(p: Vector3) -> int:
	var near: Array[Vector2] = []          # (distance, pool index)
	for i in POOL_SIZE:
		var li := pool_lamp[i]
		if li >= 0 and pool[i].visible and pool[i].light_energy > 0.0:
			near.append(Vector2(p.distance_to(lamp_raw[li]), i))
	near.sort()
	if near.size() > CarMesh.LIGHT_MAX: near.resize(CarMesh.LIGHT_MAX)
	refl_n = near.size()
	refl_ps.resize(refl_n); refl_cl.resize(refl_n)
	for k in refl_n:
		var i := int(near[k].y); var li := pool_lamp[i]
		var cls: Dictionary = lamp_class[li]
		var rad := float(cls.get("radiance", 0.0)) * pool[i].light_energy / (float(cls.energy) * (maxf(scene_gain, 0.01) if cls.has("outside") else 1.0))
		var c := anim_color(li).srgb_to_linear()   # light_color is sRGB, the shader works linear
		refl_ps[k] = Vector4(lamp_raw[li].x, lamp_raw[li].y, lamp_raw[li].z, float(cls.get("size", 0.3)))
		refl_cl[k] = Vector4(c.r * rad, c.g * rad, c.b * rad, float(cls.get("length", 0.0)))
	return refl_n

## Godot's omni falloff (scene_forward_lights_inc.glsl get_omni_attenuation): window (1 - (d / range)^4)^2 ×
## d^-attenuation; 0 from the range on.
static func omni_falloff(d: float, rng: float, att: float) -> float:
	var nd := d / rng
	nd *= nd; nd *= nd
	nd = maxf(1.0 - nd, 0.0)
	return nd * nd * pow(maxf(d, 0.0001), -att)

## Contribution of pool light `p` at `pos` (light_energy × omni_falloff), 0 for a free or dark light.
func light_score(p: int, pos: Vector3) -> float:
	var l := pool[p]
	if pool_lamp[p] < 0 or not l.visible or l.light_energy <= 0.0: return 0.0
	return l.light_energy * omni_falloff(l.global_position.distance_to(pos), l.omni_range, l.omni_attenuation)

## Car shadows (see the header): the shadow_count lights contributing most (and at least shadow_min) at the car at
## `pos` cast its shadow, fading in / out over SHADOW_FADE_TIME. Call after update() of the frame.
func car_shadows(pos: Vector3, dt: float) -> void:
	var n := clampi(shadow_count, 0, SHADOW_MAX) if enabled else 0
	var ranked: Array[Vector2] = []        # (- ranking score, pool index)
	for p in POOL_SIZE:
		if shadow_lamp[p] >= 0 and pool_lamp[p] != shadow_lamp[p]:   # moved to another lamp (it was dark): no shadow
			shadow_w[p] = 0.0; shadow_lamp[p] = -1; shadow_on.erase(p)
		var sc := light_score(p, pos)
		shadow_score[p] = sc
		if sc < shadow_min or sc <= 0.0:
			shadow_on.erase(p)               # dark, out of range or below the threshold: leaves at once (fades out below)
			continue
		ranked.append(Vector2(-sc * (SHADOW_HYST if shadow_on.has(p) else 1.0), p))
	ranked.sort()
	var keep := {}
	for k in mini(n, ranked.size()): keep[int(ranked[k].y)] = true
	for p: int in shadow_on.keys():
		if not keep.has(p): shadow_on.erase(p)
	# newcomers only while fewer than n lights have a shadow (the leaving ones fade out first)
	var used := 0
	for p in POOL_SIZE:
		if shadow_w[p] > 0.0 or shadow_on.has(p): used += 1
	for k in mini(n, ranked.size()):
		var p := int(ranked[k].y)
		if shadow_on.has(p): continue
		if shadow_w[p] <= 0.0:             # a new shadow needs a free one of the n
			if used >= n: continue
			used += 1
		shadow_on[p] = true; shadow_lamp[p] = pool_lamp[p]   # (a leaving one that is back fades in again)
	var step := dt / SHADOW_FADE_TIME
	shadows = 0
	for p in POOL_SIZE:
		var l := pool[p]
		if shadow_on.has(p): shadow_w[p] = minf(shadow_w[p] + step, 1.0)
		else:
			shadow_w[p] = maxf(shadow_w[p] - step, 0.0)
			if shadow_w[p] <= 0.0: shadow_lamp[p] = -1
		var on := shadow_w[p] > 0.0 and l.visible
		if l.shadow_enabled != on: l.shadow_enabled = on
		var o := shadow_w[p] * shadow_opacity if on else 0.0
		if l.shadow_opacity != o: l.shadow_opacity = o
		if on: shadows += 1
	max_shadows = maxi(max_shadows, shadows)

## Per drawn frame: `seg` = the camera's segment, `tunnel` = its tunnel amount (0 ... 1).
func update(cam: Camera3D, seg: int, tunnel: float, dt: float) -> void:
	clock += dt
	var want: Array[Vector2] = []          # (rank distance, lamp index)
	var cp := cam.global_position if cam else Vector3.ZERO
	var fwd := -cam.global_transform.basis.z if cam else Vector3.FORWARD
	if enabled and strength > 0.0 and road != null and not lamp_pos.is_empty():
		var far := fade_far(); var near_m := fade_near()
		var seen := {}
		var ahead := 0.0                   # m along the road from the camera's segment to node k
		window = 0
		for k in range(seg - BEHIND_NODES, seg + AHEAD_MAX + 1):
			if k > seg and ahead >= far: break           # the road ahead has run fade_far(): no lamp beyond is in reach
			if not road.closed and (k < 0 or k >= road.count): continue
			var n := road.node(k)
			if k >= seg: ahead += step_len[n]
			if seen.has(n): continue
			seen[n] = true; window += 1
			for i in range(node_first[n], node_first[n + 1]):
				if lamp_prop[i] >= 0 and road.knocked[lamp_prop[i]] != 0: continue   # knocked over: off
				var v := lamp_pos[i] - cp
				var dist := v.length()
				if dist >= far: continue
				want.append(Vector2(dist * (1.0 if v.dot(fwd) >= 0.0 else BEHIND_WEIGHT), i))
		want.sort()
		max_window = maxi(max_window, window)
		wanted = want.size(); max_wanted = maxi(max_wanted, wanted)
		near = 0
		for w in want:
			if w.x >= near_m: break
			near += 1
		max_near = maxi(max_near, near)
		if want.size() > POOL_SIZE:
			min_cut = minf(min_cut, want[POOL_SIZE].x)
			want.resize(POOL_SIZE)
	var chosen := {}
	for w in want: chosen[int(w.y)] = true
	var step := dt / FADE_TIME
	for p in POOL_SIZE:                    # fade lights in / out; a light leaves its lamp only at 0
		var li := pool_lamp[p]
		if li < 0: continue
		if chosen.has(li):
			pool_w[p] = minf(pool_w[p] + step, 1.0); chosen.erase(li)
		else:
			pool_w[p] = maxf(pool_w[p] - step, 0.0)
			if pool_w[p] <= 0.0: pool_lamp[p] = -1
	if not chosen.is_empty():              # new lamps (best first) to free lights, starting at 0
		for w in want:
			var li := int(w.y)
			if not chosen.has(li): continue
			var p := pool_lamp.find(-1)
			if p < 0: break
			pool_lamp[p] = li; pool_w[p] = 0.0
			var cls: Dictionary = lamp_class[li]
			var l := pool[p]
			l.global_position = lamp_pos[li]; l.light_color = lamp_color[li]
			l.omni_range = float(cls["range"]); l.omni_attenuation = float(cls["attenuation"])
	var inside := clampf(tunnel, 0.0, 1.0)
	active = 0
	for p in POOL_SIZE:
		var l := pool[p]; var li := pool_lamp[p]
		var e := 0.0
		if li >= 0 and pool_w[p] > 0.0:
			var cls: Dictionary = lamp_class[li]
			var fade := 1.0 - smoothstep(fade_near(), fade_far(), cp.distance_to(lamp_pos[li]))
			var open := cls.has("outside")                 # not the tunnels' own classes: their light is right as it is
			var gain := strength * (scene_gain if open else 1.0) * lerpf(float(cls.get("outside", OUTSIDE_GAIN)), 1.0, inside)
			e = float(cls.energy) * gain * lamp_gain[li] * pool_w[p] * fade * _flicker(cls, li) * anim_gain(li)
			var reach := float(cls["range"]) * (scene_reach if open else 1.0)
			if l.omni_range != reach: l.omni_range = reach
			if lamp_anim[li] >= 0: l.light_color = anim_color(li)     # a frame table with colours: the frame's
			var ve := float(cls.get("vol", 1.0)) * vol_gain           # scattering in the volumetric fog (SceneLight vol_fog)
			ve *= 1.0 - smoothstep(vol_near, vol_far, cp.distance_to(lamp_pos[li]))   # the bell fades before the fog's end
			if pool_vol[p] != ve:
				pool_vol[p] = ve; l.light_volumetric_fog_energy = pool_vol[p]
		if not is_finite(e): e = 0.0
		l.light_energy = e
		l.visible = e > 0.0005
		if l.visible: active += 1
	max_active = maxi(max_active, active)
	assert(active <= POOL_SIZE)

## Energy factor of the lamp's animation frame (its group's "anim" frame table, the frame the sprite shows at the
## race clock: main.gd prop_anim_frame, EXE 0x595f6); 1 without a table. "Animated props" off: frame 0.
func anim_gain(li: int) -> float:
	var ai := lamp_anim[li]
	if ai < 0: return 1.0
	var a: Dictionary = anims[ai]
	var g: PackedFloat32Array = a.gain
	if g.is_empty(): return 1.0
	return g[(race_clock / int(a.delay)) % g.size()] if anim_on else g[0]

## Colour of the lamp's animation frame (its group's "frame_rgb", the frame anim_gain uses); the group's rgb without.
func anim_color(li: int) -> Color:
	var ai := lamp_anim[li]
	if ai < 0: return lamp_color[li]
	var a: Dictionary = anims[ai]
	var c: PackedColorArray = a.rgb
	if c.is_empty(): return lamp_color[li]
	return c[(race_clock / int(a.delay)) % c.size()] if anim_on else c[0]

## Energy factor of a flickering class (fire): 1 for steady lights.
func _flicker(cls: Dictionary, li: int) -> float:
	var a := float(cls.flicker)
	if a <= 0.0: return 1.0
	var t := clock * float(cls.flicker_hz) * TAU + float(li) * 2.399
	return 1.0 - a * (0.5 + 0.25 * sin(t) + 0.25 * sin(t * 2.37 + 1.3))

## Game panel (main.gd _build_ui), in the light group below the sun / shadow rows (Reloaded only): "Track lights", the switch of
## the whole pool (tunnels, street lamps, fires, signs ...; not the car's own lights, car_lights.gd; --nolights = off), their "Light strength" slider (--lightstrength=<k>) and the
## "Light distance" slider (TrackLights.distance, 0.5 ... 2 × the fade distances FADE_NEAR 150 m / FADE_FAR 250 m;
## --lightdistance=<k> as a factor, or <m> > 10 as the full-energy distance in metres), "Car shadows from lights"
## (TrackLights.shadow_count 0 ... SHADOW_MAX 16, default 8, --lightshadows=<n>), "Light shadow threshold"
## (TrackLights.shadow_min 0 ... SHADOW_MIN_MAX, default SHADOW_MIN_SCORE 0.05, --lightshadowmin=<f>) and "Light shadow
## opacity" (TrackLights.shadow_opacity 0 ... 1, default 0.8, --lightshadowopacity=<f>).
## Lighting tab: the switch, strength, distance and car shadows into `box`, the shadow threshold and opacity (tuning)
## into `adv` (null: `box`).
static func add_controls(box: VBoxContainer, adv: VBoxContainer = null) -> void:
	if adv == null: adv = box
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
	var lights := CheckBox.new(); lights.text = "Track lights"
	lights.tooltip_text = "Light from the tunnel lamps, street lamps, fires and signs. --nolights"
	lights.focus_mode = Control.FOCUS_NONE; lights.button_pressed = TrackLights.enabled
	for k in ["font_color", "font_pressed_color", "font_hover_color", "font_hover_pressed_color"]:
		lights.add_theme_color_override(k, Color(1, 0.85, 0.3))
	lights.toggled.connect(func(on: bool) -> void: TrackLights.enabled = on)
	box.add_child(lights)
	var ll := Label.new(); ll.add_theme_font_size_override("font_size", 13)
	ll.add_theme_color_override("font_color", Color(1, 0.85, 0.3))
	var ls := HSlider.new(); ls.min_value = 0.0; ls.max_value = 2.0; ls.step = 0.05; ls.value = TrackLights.strength
	ls.focus_mode = Control.FOCUS_NONE; ls.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ls.size_flags_vertical = Control.SIZE_SHRINK_CENTER; ls.tooltip_text = "Energy of the track lights (1 = default)"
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
	var trow := HBoxContainer.new(); adv.add_child(trow); trow.add_child(tl); trow.add_child(ts)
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
	var orow := HBoxContainer.new(); adv.add_child(orow); orow.add_child(ol); orow.add_child(ops)
