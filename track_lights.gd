## Reloaded only (the game draws everything unlit; its lamps are painted into the textures, toolkit/docs/EXE.md
## "Lights in the tracks"): real Godot lights at the lamps the game paints, at the bulbs hanging in TR3's barn
## (roadside sprites, prop slot 34) and at the lamps under the steel trusses of TR7's foundry hall (prop slot 22).
## Data: res://lights/tunnels_<T>.json (our own measurements of where the lamps are, not EA data; format in
## docs/GRAPHICS.md "Tunnel lights"), groups of lamps with a light class and a colour.
## Tunnels without painted lamps get no lights (they stay dark).
##
## A fixed pool of POOL_SIZE OmniLight3D (no shadows) follows the camera: each frame the lamps of the nodes from
## BEHIND_NODES before to AHEAD_NODES after the camera's segment (lamps sorted by node, so this is a window, not a
## scan of all lamps) are ranked by distance, those behind the camera counting BEHIND_WEIGHT times farther; the
## best POOL_SIZE get a light. A light whose lamp drops out of the set fades out (FADE_TIME) and only then moves to
## another lamp, where it fades in from 0: nothing pops. On top the energy fades with the distance (FADE_NEAR ...
## FADE_FAR) and with the camera's tunnel amount (TrackModes.tunnel_amount: OUTSIDE_GAIN outside, 1 inside).
## Game panel "Tunnel lights" (default on, --nolights) and "Light strength" (0 ... 2, --lightstrength=<k>).
##
## Designed for more kinds (street lamps, fire barrels, the foundry; TODO.md "Light sources at street lamps"): a
## lamp has a class (CLASSES: energy, range, attenuation, inset towards the road, flicker); a new kind is a new
## file loader that appends lamps with their class.
class_name TrackLights
extends Node3D

const POOL_SIZE := 32
const LIGHT_DIR := "res://lights"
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
const CLASSES := {
	"tunnel_ceiling": {"energy": 2.0, "range": 14.0, "attenuation": 1.2, "inset": 0.6, "flicker": 0.0, "flicker_hz": 0.0},
	"tunnel_wall": {"energy": 2.0, "range": 18.0, "attenuation": 1.2, "inset": 0.8, "flicker": 0.0, "flicker_hz": 0.0},
	"tunnel_wall_low": {"energy": 0.8, "range": 8.0, "attenuation": 1.2, "inset": 0.4, "flicker": 0.0, "flicker_hz": 0.0},
	"tunnel_bulb": {"energy": 4.5, "range": 20.0, "attenuation": 1.0, "inset": 0.3, "flicker": 0.0, "flicker_hz": 0.0},
	"tunnel_truss": {"energy": 10.0, "range": 40.0, "attenuation": 0.7, "inset": 0.3, "flicker": 0.0, "flicker_hz": 0.0, "outside": 1.0},
}
const TARGET_HEIGHT := 2.5
const AHEAD_NODES := 20           # about 120 m: the search window ahead of the camera's segment
const BEHIND_NODES := 4
const BEHIND_WEIGHT := 2.5        # a lamp behind the camera ranks as if this many times farther
const FADE_NEAR := 60.0           # m from the camera: full energy up to here
const FADE_FAR := 110.0           # m: zero from here
const FADE_TIME := 0.35           # s, fade in / out of a pool light when its lamp joins / leaves the set
const OUTSIDE_GAIN := 0.4         # energy with the camera outside a tunnel (tunnel amount 0); 1 inside
## Car tunnel look (car_mesh.gd set_tunnel_lamps): nodes within CAR_NODES of a lamp reflect a lamp row in the colour
## and spacing of that lamp's group (the first group wins where groups overlap); others none. The spacing is the
## group's usual node step between lamps (_node_step: 2 for texture lamps, 4 for TR3's barn bulbs, 10 for TR7's
## trusses) × the mean node length. The row shows only with a tunnel amount (car_mesh.gd `tunnel`): TR7's hall
## (node mode 17) is no tunnel by its mode, so its trusses light the car but add no row.
const CAR_NODES := 2

static var enabled := true        # "Tunnel lights" (--nolights)
static var strength := 1.0        # "Light strength" (--lightstrength=<k>)

var road: TrackRoad
var lamp_pos := PackedVector3Array()   # Reloaded axes, inset applied; sorted by node
var lamp_node := PackedInt32Array()
var lamp_color := PackedColorArray()
var lamp_class: Array[Dictionary] = []
var node_first := PackedInt32Array()   # lamps of node n: node_first[n] ..< node_first[n + 1]
var car_color := PackedColorArray()    # per node: colour of the reflected lamp row (a = 0: none)
var car_step := PackedFloat32Array()   # per node: m between the lamps of that row (car_spacing_at; 0: none)
var pool: Array[OmniLight3D] = []
var pool_lamp := PackedInt32Array()    # lamp index of each pool light, -1 = free
var pool_w := PackedFloat32Array()     # its fade weight 0 ... 1 (FADE_TIME)
var active := 0                        # pool lights with energy > 0 in the last update
var max_active := 0                    # highest `active` seen (verify/track_lights.gd)
var clock := 0.0

func _ready() -> void:
	for i in POOL_SIZE:
		var l := OmniLight3D.new(); l.name = "track_light_%d" % i
		l.shadow_enabled = false; l.visible = false; l.light_energy = 0.0
		l.light_specular = 0.5
		add_child(l); pool.append(l)
	pool_lamp.resize(POOL_SIZE); pool_lamp.fill(-1)
	pool_w.resize(POOL_SIZE)

## Loads the lamps of `r`'s track (none for the test ground or a track without lights/ files).
func load_track(r: TrackRoad) -> void:
	road = r
	lamp_pos.clear(); lamp_node.clear(); lamp_color.clear(); lamp_class.clear()
	node_first.clear(); car_color.clear(); car_step.clear()
	pool_lamp.fill(-1); pool_w.fill(0.0)
	for l in pool: l.visible = false; l.light_energy = 0.0
	if road == null: return
	var path := "%s/tunnels_%s.json" % [LIGHT_DIR, road.track_name]
	var lamps: Array = []                  # [node, pos, colour, class]
	car_color.resize(road.count); car_color.fill(Color(0, 0, 0, 0))
	car_step.resize(road.count); car_step.fill(0.0)
	var seg_len := 0.0                     # mean node length
	for n in range(road.count):
		seg_len += road.pos[n].distance_to(road.pos[road.node(n + 1)])
	seg_len /= maxf(float(road.count - (0 if road.closed else 1)), 1.0)
	if FileAccess.file_exists(path):
		var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if typeof(d) == TYPE_DICTIONARY:
			for g: Dictionary in d.get("groups", []):
				var cls: Dictionary = CLASSES.get(str(g.get("class", "")), CLASSES.tunnel_ceiling)
				var rgb: Array = g.get("rgb", [255, 255, 255])
				var col := Color8(int(rgb[0]), int(rgb[1]), int(rgb[2]))
				var spacing := float(_node_step(g.get("lamps", []))) * seg_len
				for e: Array in g.get("lamps", []):
					var n := int(e[0])
					if n < 0 or n >= road.count: continue
					var p := Vector3(-float(e[1]), float(e[2]), float(e[3]))      # TRI -> Reloaded (TrackRoad)
					lamps.append([n, _inset(n, p, float(cls.inset)), col, cls])
					for k in range(n - CAR_NODES, n + CAR_NODES + 1):
						if not road.closed and (k < 0 or k >= road.count): continue
						if car_color[road.node(k)].a > 0.0: continue      # an earlier group has this node
						car_color[road.node(k)] = Color(col, 1.0); car_step[road.node(k)] = spacing
	lamps.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	node_first.resize(road.count + 1)
	var j := 0
	for n in road.count + 1:
		while j < lamps.size() and int(lamps[j][0]) < n: j += 1
		node_first[n] = j
	for e: Array in lamps:
		lamp_node.append(e[0]); lamp_pos.append(e[1]); lamp_color.append(e[2]); lamp_class.append(e[3])

## The usual node step between the lamps of a group: the most frequent gap between its lamp nodes (2 if none).
static func _node_step(lamps: Array) -> int:
	var ns := {}
	for e: Array in lamps: ns[int(e[0])] = true
	var keys: Array = ns.keys(); keys.sort()
	var hist := {}
	for i in range(1, keys.size()):
		var gap: int = int(keys[i]) - int(keys[i - 1])
		hist[gap] = int(hist.get(gap, 0)) + 1
	var best := 2; var best_n := 0
	for gap: int in hist:
		if int(hist[gap]) > best_n or (int(hist[gap]) == best_n and gap < best): best = gap; best_n = int(hist[gap])
	return best

## The painted lamp moved `d` m towards TARGET_HEIGHT above the road centre of node `n`.
func _inset(n: int, p: Vector3, d: float) -> Vector3:
	var c := road.pos[n] + road.right[n] * ((road.verge_r[n] - road.verge_l[n]) * 0.5) + Vector3.UP * TARGET_HEIGHT
	return p + (c - p).normalized() * minf(d, p.distance_to(c))

func lamp_count() -> int:
	return lamp_pos.size()

## Colour of the lamp row the car reflects on segment `seg` (a = 0: no lamps here).
func car_lamp(seg: int) -> Color:
	if road == null or car_color.is_empty(): return Color(0, 0, 0, 0)
	return car_color[road.node(seg)]

## Spacing in m of that lamp row on segment `seg` (0: no lamps here).
func car_spacing_at(seg: int) -> float:
	if road == null or car_step.is_empty(): return 0.0
	return car_step[road.node(seg)]

## Per drawn frame: `seg` = the camera's segment, `tunnel` = its tunnel amount (0 ... 1).
func update(cam: Camera3D, seg: int, tunnel: float, dt: float) -> void:
	clock += dt
	var want: Array[Vector2] = []          # (rank distance, lamp index)
	var cp := cam.global_position if cam else Vector3.ZERO
	var fwd := -cam.global_transform.basis.z if cam else Vector3.FORWARD
	if enabled and strength > 0.0 and road != null and not lamp_pos.is_empty():
		var seen := {}
		for k in range(seg - BEHIND_NODES, seg + AHEAD_NODES + 1):
			if not road.closed and (k < 0 or k >= road.count): continue
			var n := road.node(k)
			if seen.has(n): continue
			seen[n] = true
			for i in range(node_first[n], node_first[n + 1]):
				var v := lamp_pos[i] - cp
				var dist := v.length()
				if dist >= FADE_FAR: continue
				want.append(Vector2(dist * (1.0 if v.dot(fwd) >= 0.0 else BEHIND_WEIGHT), i))
		want.sort()
		if want.size() > POOL_SIZE: want.resize(POOL_SIZE)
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
			var fade := 1.0 - smoothstep(FADE_NEAR, FADE_FAR, cp.distance_to(lamp_pos[li]))
			var gain := strength * lerpf(float(cls.get("outside", OUTSIDE_GAIN)), 1.0, inside)
			e = float(cls.energy) * gain * pool_w[p] * fade * _flicker(cls, li)
		if not is_finite(e): e = 0.0
		l.light_energy = e
		l.visible = e > 0.0005
		if l.visible: active += 1
	max_active = maxi(max_active, active)
	assert(active <= POOL_SIZE)

## Energy factor of a flickering class (fire, step 2): 1 for steady lights.
func _flicker(cls: Dictionary, li: int) -> float:
	var a := float(cls.flicker)
	if a <= 0.0: return 1.0
	var t := clock * float(cls.flicker_hz) * TAU + float(li) * 2.399
	return 1.0 - a * (0.5 + 0.25 * sin(t) + 0.25 * sin(t * 2.37 + 1.3))
