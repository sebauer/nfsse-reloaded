## The road traffic's lamps (traffic.gd `lights`, stepped by main.gd _car_lights after the cars are placed): headlights,
## tail, brake and third brake lights, indicators, hazard lights, headlight flash. Every knob: docs/LIGHTING.md 1.8
## "Traffic" and 2.6; the states they show: docs/TRAFFIC.md "Lights".
##
## States (step_car: per drawn frame, kept in the TrafficCar's lamp_* fields, testable without a renderer): head and tail
## lights by the racers' rule (CarLights.target: "Headlights" Auto / On / Off, the scene's "dark" flag, else the car's own
## tunnel switch with the same delays), brake lamps by TrafficCar.brake, the indicators by `indicator` / `hazard` (hazard
## first), blinking from lit at the moment the signal starts, every car at its own rate, the flash by `flash`.
##
## Drawn per car: the painted lamps glow (CarMesh.use_lamp_map: texel rects of lights/cars.json "traffic", the states as
## instance uniforms, so the cars of a model keep sharing their materials), a glare quad per headlamp (CarLights'
## GLARE_SHADER, the racers' values) and a smaller amber one per lit indicator lamp. All cars, at any distance.
## Light on the road costs, so it comes from two small pools: BEAM_CARS pairs of the racers' headlight beams (with their
## fog cones; shadows only for the SHADOW_CARS nearest, within CarLights.OTHER_SHADOW_DIST of the camera) and REAR_CARS
## red lights behind the car (tail / brake), each given to the cars nearest to the camera and faded over SLOT_FADE when
## a car gets or loses one. These beams light the road and the scenery, not other cars: in a queue every car's beams
## stand a few metres behind the next car's tail, whose bright paint they would blow out, its lamps with it.
class_name TrafficLights
extends Node3D

const BEAM_CARS := 6               # cars with real headlight beams at once (2 spots each); 0 = none: lamps and glare only
const SHADOW_CARS := 2             # ... of them with shadows in their beams (2 spot shadow maps each)
const REAR_CARS := 8               # cars with the red tail / brake light on the road at once (1 small spot each)
const BEAM_DIST := Vector2(130.0, 160.0)   # m from the camera: the beams fade out between these
const REAR_DIST := Vector2(60.0, 80.0)     # ... and the red road lights
const BEAM_REACH := 20.0           # m ahead of the car: the place a beam lights, its distance to the camera picks the cars
const BEHIND_K := 2.0              # cars (lit places) behind the camera count this much farther away
const KEEP_K := 0.8                # a car that has a light counts as this much nearer (no swapping to and fro)
const SLOT_FADE := 0.4             # s: a light's fade when its car gets or loses it
const PROFILE_STEP := 0.1          # m: beam patterns (CarLights.beam_profile) are shared per lamp height in these steps
const BLINK_HZ := 1.5              # indicator / hazard blinks per second (90 per minute; the law: 60 ... 120)
const BLINK_SPREAD := 0.08         # ... ± this share from car to car (a queue does not blink in step)
const BLINK_DUTY := 0.5            # share of a blink it is lit (it starts lit)
const BLINK_FADE := 0.07           # s: the bulb's glow and afterglow
const BRAKE_HOLD := 0.25           # s the brake lamps stay on after the brake (no flicker at the braking threshold)
const IND_COLOR := Color(1.0, 0.55, 0.0)   # amber
const IND_GLOW := 5.0              # emission of a lit indicator (bloom from 1.3; seen by day too), front and rear
const IND_GLARE := 1.5             # its glare quad: core (the headlights' GLARE_CORE is 6.0) ...
const IND_HALO := 0.15             # ... and halo, radii and smallest sizes in pixels below
const IND_CORE_R := 0.06
const IND_HALO_R := 0.16
const IND_PX := Vector2(1.2, 3.5)
const IND_DEG := 50.0              # its lobe (an indicator is seen from the side too)
const FLASH_GLARE := 2.5           # headlight flash (high beam): × the headlights' glare and lens glow, day and night (not × scene_head) ...
const FLASH_BEAM := 2.5            # ... and × the beams' light on the road, where the car has beams and its lights are on

## The drawn lamps of one model node (Traffic._attach_node; goes with the node into the pool).
class Rig extends RefCounted:
	var body: GeometryInstance3D
	var head: Array[MeshInstance3D] = []      # glare quads, left / right
	var ind_l: Array[MeshInstance3D] = []     # indicator glare, left front / rear ...
	var ind_r: Array[MeshInstance3D] = []     # ... and right
	var e := Vector4(-1, -1, -1, -1)          # as set (lamp_e)
	var b := -1.0
	var amp := -1.0
	var ind := Vector2(-1, -1)

## One light of a pool: held by a car, faded in and out.
class Slot extends RefCounted:
	var car: TrafficCar = null
	var serial := -1
	var want := false
	var k := 0.0                              # 0 ... 1, the fade
	var sh := 0.0                             # beams: the shadows' fade
	var node: Node3D                          # follows the car
	var spots: Array[SpotLight3D] = []
	var cones: Array[MeshInstance3D] = []
	var cone_mat: ShaderMaterial

static var enabled := true         # --notrafficlights: off (comparisons, frame time)

var beams: Array[Slot] = []
var rears: Array[Slot] = []
var beams_lit := 0                 # beams / shadows / road lights shining in the last step (checks, measurements)
var shadows_lit := 0
var rears_lit := 0
var _head_mat: ShaderMaterial
var _ind_mat: ShaderMaterial
var _info := {}                    # model -> {head, tail: [l, r], front z, rear z, pattern, its normalisation}
static var _profiles := {}         # lamp height step -> [texture, normalisation]

func _init() -> void:
	if "--notrafficlights" in OS.get_cmdline_user_args(): enabled = false

# --- states ---

## The lamp states of `c` after `dt` s: `head` = the headlights' target 0 ... 1 (head_target).
static func step_car(c: TrafficCar, dt: float, head: float) -> void:
	var sig := 2 if c.hazard else c.indicator
	if sig != c.lamp_sig: c.lamp_sig = sig; c.blink_t = 0.0
	elif sig != 0: c.blink_t += dt
	var on := sig != 0 and fposmod(c.blink_t * blink_hz(c.serial), 1.0) < BLINK_DUTY
	var ind := Vector2(1.0 if on and (sig == 2 or sig < 0) else 0.0, 1.0 if on and sig > 0 else 0.0)
	c.brake_t = BRAKE_HOLD if c.brake else maxf(c.brake_t - dt, 0.0)
	var brake := 1.0 if c.brake or c.brake_t > 0.0 else 0.0
	if c.lamp_fresh:
		c.lamp_fresh = false
		c.lamp_head = head; c.lamp_brake = brake; c.lamp_ind = ind; c.lamp_flash = 0.0
	c.lamp_head = move_toward(c.lamp_head, head, dt / CarLights.FADE_TIME)
	c.lamp_brake = move_toward(c.lamp_brake, brake, dt / CarLights.FADE_TIME)
	c.lamp_ind = Vector2(move_toward(c.lamp_ind.x, ind.x, dt / BLINK_FADE), move_toward(c.lamp_ind.y, ind.y, dt / BLINK_FADE))
	c.lamp_flash = move_toward(c.lamp_flash, 1.0 if c.flash else 0.0, dt / BLINK_FADE)

## A car's blinks per second (by its spawn number).
static func blink_hz(serial: int) -> float:
	return BLINK_HZ * (1.0 + BLINK_SPREAD * (2.0 * fposmod(serial * 0.618034, 1.0) - 1.0))

## The headlights' target by the racers' rule: CarLights.target with the car's own tunnel switch (CarLights.auto_step:
## on / off after the same delays on tunnel / open nodes, a new car at once).
static func head_target(c: TrafficCar, dt: float, road: TrackRoad, dark: bool) -> float:
	var tun := road != null and CarLights.car_in_tunnel(road, c.seg)
	if c.lamp_fresh: c.tunnel_on = tun; c.tunnel_t = 0.0
	elif tun == c.tunnel_on: c.tunnel_t = 0.0
	else:
		c.tunnel_t += dt
		if c.tunnel_t > (CarLights.head_on_delay if tun else CarLights.head_off_delay): c.tunnel_on = tun; c.tunnel_t = 0.0
	return CarLights.target(dark, 1.0 if c.tunnel_on else 0.0)

# --- drawing ---

## The glare quads on model node `n` of `mdl` (template `t`), and its body for the lamp states (meta "rig").
func make_rig(n: Node3D, mdl: String, t: CarMesh) -> void:
	var e: Dictionary = CarLights.traffic_data().get(mdl, {})
	if e.is_empty(): return
	_materials()
	if not _info.has(mdl): _info[mdl] = _model_info(e, t)
	var r := Rig.new()
	r.body = n.find_child("body_mesh", true, false) as GeometryInstance3D
	for k: Array in [["head", "l", r.head, 1.0], ["head", "r", r.head, 1.0], ["ind_f", "l", r.ind_l, 1.0],
			["ind_f", "r", r.ind_r, 1.0], ["ind_r", "l", r.ind_l, -1.0], ["ind_r", "r", r.ind_r, -1.0]]:
		var g := CarLights.make_glare(_head_mat if k[0] == "head" else _ind_mat)
		g.position = CarLights.vec(e[k[0]][k[1]]) + Vector3(0, 0, CarLights.GLARE_AHEAD * float(k[3]))
		if k[3] < 0.0: g.basis = Basis(Vector3.UP, PI)          # the lamp's axis is the quad's +z: backwards
		n.add_child(g); (k[2] as Array).append(g)
	n.set_meta("rig", r)

func _materials() -> void:
	if _head_mat != null: return
	_head_mat = CarLights.make_glare_mat()
	_ind_mat = CarLights.make_glare_mat()
	_ind_mat.set_shader_parameter("color", IND_COLOR)
	_ind_mat.set_shader_parameter("core", IND_GLARE); _ind_mat.set_shader_parameter("halo", IND_HALO)
	_ind_mat.set_shader_parameter("core_r", IND_CORE_R); _ind_mat.set_shader_parameter("halo_r", IND_HALO_R)
	_ind_mat.set_shader_parameter("min_px", IND_PX); _ind_mat.set_shader_parameter("lobe_deg", IND_DEG)

func _model_info(e: Dictionary, t: CarMesh) -> Dictionary:
	var hl := CarLights.vec(e.head.l); var hr := CarLights.vec(e.head.r); var tl := CarLights.vec(e.tail.l)
	var h := maxf(snappedf(hl.y, PROFILE_STEP), 0.2)
	if not _profiles.has(h): _profiles[h] = CarLights.beam_profile(h)
	return {"head": [hl, hr], "tail_y": tl.y, "front": maxf(hl.z, t.body_box.end.z), "rear": minf(tl.z, t.body_box.position.z),
		"pattern": _profiles[h][0], "top": float(_profiles[h][1])}

## Per drawn frame, after Traffic.place (dt 0 in the pause): `dark` / `scene_head` the scene's (SceneLight), `cam` the camera.
func step(dt: float, cars: Array, road: TrackRoad, dark: bool, scene_head: float, cam: Transform3D) -> void:
	if not enabled: return
	var lit: Array[TrafficCar] = []; var rear: Array[TrafficCar] = []
	var ds := PackedFloat32Array(); var dr := PackedFloat32Array()
	if _head_mat != null:
		var fs := CarLights.fog_sat(CarLights.haze)
		_head_mat.set_shader_parameter("core", CarLights.GLARE_CORE); _head_mat.set_shader_parameter("halo", CarLights.GLARE_HALO)
		for m: ShaderMaterial in [_head_mat, _ind_mat]:
			m.set_shader_parameter("fog_k", CarLights.GLARE_HAZE * CarLights.haze)
			m.set_shader_parameter("fog_wide", CarLights.GLARE_HAZE_WIDE * fs)
	for c: TrafficCar in cars:
		step_car(c, dt, head_target(c, dt, road, dark))
		if c.node == null or not c.node.has_meta("rig"): continue
		_draw(c, c.node.get_meta("rig"), scene_head)
		var xf := c.node.global_transform
		if c.lamp_head > 0.0:
			var d := _dist(xf.origin + xf.basis.z * BEAM_REACH, cam)
			if d < BEAM_DIST.y: lit.append(c); ds.append(d * (KEEP_K if _holds(beams, c) else 1.0))
		if c.lamp_head > 0.0 or c.lamp_brake > 0.0:
			var d := _dist(xf.origin - xf.basis.z * 3.0, cam)
			if d < REAR_DIST.y: rear.append(c); dr.append(d * (KEEP_K if _holds(rears, c) else 1.0))
	_assign(beams, lit, ds, BEAM_CARS, dt, _new_beam)
	_assign(rears, rear, dr, REAR_CARS, dt, _new_rear)
	_shine(dt, scene_head, cam.origin)

## The car's glowing lamps and glare quads (set only when they changed).
func _draw(c: TrafficCar, r: Rig, scene_head: float) -> void:
	var amp := CarLights.head_glare * maxf(scene_head * c.lamp_head, FLASH_GLARE * c.lamp_flash)
	var e := Vector4(CarLights.LENS_GLOW * amp, CarLights.TAIL_GLOW * CarLights.tail_strength * c.lamp_head * (1.0 - c.lamp_brake)
			+ CarLights.BRAKE_GLOW * CarLights.brake_strength * c.lamp_brake, IND_GLOW * c.lamp_ind.x, IND_GLOW * c.lamp_ind.y)
	var b := CarLights.BRAKE_GLOW * CarLights.brake_strength * c.lamp_brake
	if r.body != null:
		if e != r.e: r.e = e; r.body.set_instance_shader_parameter("lamp_e", e)
		if b != r.b: r.b = b; r.body.set_instance_shader_parameter("lamp_b", b)
	if amp != r.amp:
		r.amp = amp
		for g in r.head: g.visible = amp > 0.0; g.set_instance_shader_parameter("amp", amp)
	if c.lamp_ind != r.ind:
		r.ind = c.lamp_ind
		for g in r.ind_l: g.visible = r.ind.x > 0.0; g.set_instance_shader_parameter("amp", r.ind.x)
		for g in r.ind_r: g.visible = r.ind.y > 0.0; g.set_instance_shader_parameter("amp", r.ind.y)

static func _dist(p: Vector3, cam: Transform3D) -> float:
	var v := p - cam.origin
	return v.length() * (BEHIND_K if v.dot(-cam.basis.z) < 0.0 else 1.0)

static func _holds(pool: Array[Slot], c: TrafficCar) -> bool:
	for s in pool:
		if s.car == c and s.serial == c.serial: return true
	return false

## The pool's lights to the nearest `n` of `list` (distances `d`): a car keeps its light, a car that lost it fades out
## first, then the light is free for another.
func _assign(pool: Array[Slot], list: Array[TrafficCar], d: PackedFloat32Array, n: int, dt: float, make: Callable) -> void:
	for s in pool: s.want = false
	var todo: Array[TrafficCar] = []
	for _i in mini(n, list.size()):
		var b := 0
		for j in range(1, d.size()):
			if d[j] < d[b]: b = j
		d[b] = INF
		var held := false
		for s in pool:
			if s.car == list[b] and s.serial == list[b].serial: s.want = true; held = true; break
		if not held: todo.append(list[b])
	for s in pool:
		# gone (removed, or its model back in the pool): free at once
		if s.car != null and (s.car.serial != s.serial or s.car.node == null): s.car = null
		if s.car == null: s.k = 0.0; s.sh = 0.0
		else:
			s.k = move_toward(s.k, 1.0 if s.want else 0.0, dt / SLOT_FADE)
			if s.k == 0.0 and not s.want: s.car = null
	for c in todo:
		var f: Slot = null
		for s in pool:
			if s.car == null: f = s; break
		if f == null and pool.size() < n: f = make.call(); pool.append(f)
		if f == null: continue
		f.car = c; f.serial = c.serial; f.k = 0.0; f.sh = 0.0; f.want = true

func _new_beam() -> Slot:
	var s := Slot.new(); s.node = Node3D.new(); s.node.name = "beam_%d" % beams.size(); add_child(s.node)
	s.cone_mat = CarLights.make_cone_mat()
	for i in 2:
		var l := CarLights.make_head_spot(); l.shadow_enabled = false; s.node.add_child(l); s.spots.append(l)
		l.light_cull_mask &= ~CarMesh.CAR_LAYER        # not on cars (see the header); they still cast into it
		var c := CarLights.make_cone(s.cone_mat); s.node.add_child(c); s.cones.append(c)
	return s

func _new_rear() -> Slot:
	var s := Slot.new(); s.node = Node3D.new(); s.node.name = "rear_%d" % rears.size(); add_child(s.node)
	var l := CarLights.make_rear_spot(); s.node.add_child(l); s.spots.append(l)
	return s

## The pools' lights on their cars: places, energies, shadows.
func _shine(dt: float, scene_head: float, eye: Vector3) -> void:
	beams_lit = 0; shadows_lit = 0; rears_lit = 0
	# the SHADOW_CARS nearest beams within the shadow distance cast
	var near: Array[Slot] = []
	for s in beams:
		if s.car != null and s.car.node.global_position.distance_to(eye) < CarLights.OTHER_SHADOW_DIST: near.append(s)
	near.sort_custom(func(a: Slot, b: Slot) -> bool:
		return a.car.node.global_position.distance_squared_to(eye) < b.car.node.global_position.distance_squared_to(eye))
	for s in beams:
		if s.car == null:
			for l in s.spots: l.visible = false
			for c in s.cones: c.visible = false
			continue
		var i: Dictionary = _info[s.car.model]
		s.node.global_transform = s.car.node.global_transform
		var d := s.car.node.global_position.distance_to(eye)
		var rank := near.find(s)
		s.sh = move_toward(s.sh, 1.0 if rank >= 0 and rank < SHADOW_CARS else 0.0, dt / SLOT_FADE)
		var sh := s.sh * (1.0 - smoothstep(CarLights.OTHER_SHADOW_DIST - CarLights.OTHER_SHADOW_FADE, CarLights.OTHER_SHADOW_DIST, d))
		var k := s.k * s.car.lamp_head * (1.0 - smoothstep(BEAM_DIST.x, BEAM_DIST.y, d))
		var e := CarLights.HEAD_ROAD * float(i.top) * CarLights.head_strength * scene_head * k * lerpf(1.0, FLASH_BEAM, s.car.lamp_flash)
		var ce := CarLights.BEAM_FOG * CarLights.beam_fog * CarLights.fog_sat(CarLights.haze) * scene_head * k \
				* (1.0 - smoothstep(CarLights.BEAM_LOD.x, CarLights.BEAM_LOD.y, d))
		s.cone_mat.set_shader_parameter("energy", ce); s.cone_mat.set_shader_parameter("fog_k", CarLights.haze)
		for j in 2:
			var p: Vector3 = i.head[j]; var l := s.spots[j]
			l.position = Vector3(p.x, p.y, float(i.front) + CarLights.HEAD_AHEAD)
			if l.light_projector != i.pattern: l.light_projector = i.pattern
			l.spot_range = CarLights.head_range; l.light_energy = e; l.visible = e > 0.0
			if l.shadow_enabled != (sh > 0.0): l.shadow_enabled = sh > 0.0
			l.shadow_opacity = sh
			s.cones[j].position = p + Vector3(0, 0, CarLights.GLARE_AHEAD); s.cones[j].visible = ce > 0.0
		if e > 0.0: beams_lit += 1
		if e > 0.0 and sh > 0.0: shadows_lit += 1
	for s in rears:
		var l := s.spots[0]
		if s.car == null: l.visible = false; continue
		var i: Dictionary = _info[s.car.model]
		s.node.global_transform = s.car.node.global_transform
		l.position = Vector3(0, float(i.tail_y), float(i.rear) - CarLights.REAR_AHEAD)
		var d := s.car.node.global_position.distance_to(eye)
		var e := (CarLights.REAR_TAIL * CarLights.tail_strength * s.car.lamp_head * (1.0 - s.car.lamp_brake)
				+ CarLights.REAR_BRAKE * CarLights.brake_strength * s.car.lamp_brake) * s.k * (1.0 - smoothstep(REAR_DIST.x, REAR_DIST.y, d))
		l.light_energy = e; l.visible = e > 0.0
		if e > 0.0: rears_lit += 1

## The last step's lights on the road (F3 text, --fxbench).
func text() -> String:
	return "%d beam pairs (%d with shadows), %d rear lights" % [beams_lit, shadows_lit, rears_lit]

## The traffic ended (off, a new road): every light out.
func clear() -> void:
	for s: Slot in beams + rears:
		s.car = null; s.k = 0.0; s.sh = 0.0
		for l in s.spots: l.visible = false
		for c in s.cones: c.visible = false
