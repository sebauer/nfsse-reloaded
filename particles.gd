## Particle effects of every car of the race (Reloaded only, not in NFS SE): tyre smoke while an axle skids, dust and
## small stones behind the rear wheels on a shoulder, white powder spray on snow. Driven by the ported state only
## (CarModel is read, never changed): the skid condition of 0x671dc (skid_f / skid_r) and the slide amounts +0x405 /
## +0x409 (slide_f / slide_r) for the smoke, the shoulder of the road nodes (TrackRoad verge_l / verge_r and the
## surface nibbles surface_l / surface_r, the same as CarModel._road_edges) per rear wheel for the dust, the speed for
## the amounts. Per car and wheel a set of GPUParticles3D in world space (local_coords off: the puffs stay where they
## were thrown while the car drives on), placed at the contact points the skid marks use (SkidMarks.wheels) on the drawn
## body; the car's key as SkidMarks' ("player", Opponent.skid_key).
## Snow: the surface table has no snow entry (AL3's shoulder entries are gravel with a low grip, toolkit docs/EXE.md
## "Surface table"), so it comes from the drawn ground: the terrain strip right beside the road (glb mesh
## terrain_chunk_<chunk>_<3 left | 6 right>_<material>) carries one of SNOW_TEXTURES of the track (found by the
## shoulder textures' colour, docs/GRAPHICS.md "Particle effects"). Dust colour per track: DUST_COLORS.
## Every knob is a constant here; docs/GRAPHICS.md "Particle effects".
class_name CarParticles
extends Node3D

# tyre smoke (per wheel of a skidding axle; none from a wheel on the shoulder: it throws dust there)
const SMOKE_SLIDE_FULL := 150.0  # slide amount for the full smoke (skids from CarModel.SKID_MIN = 60; 150 = the top)
const SMOKE_BASE := 0.35         # share of the smoke at the skid threshold
const SMOKE_V_MIN := 3.0         # m/s: no smoke below
const SMOKE_V_FULL := 25.0       # m/s: full smoke from here
const SMOKE_AMOUNT := 56         # particles per wheel at full rate (alive at once)
const SMOKE_LIFE := 2.2          # s
const SMOKE_SIZE := 2.2          # m, quad size at the end of the life (spawned at SIZE / GROW; the same for every effect)
const SMOKE_GROW := 2.0
const SMOKE_INHERIT := 0.7       # share of the car's velocity a puff starts with (dragged along: it trails the car ...)
const SMOKE_DRAG := 8.0          # ... and loses this many m/s per second (air drag), so it falls back behind the car
const SMOKE_ALPHA := 0.7         # peak opacity
const SMOKE_COLOR := Color(0.95, 0.95, 0.95)
# dust and stones behind the rear wheels on a shoulder (not snow)
const DUST_V_MIN := 2.0          # m/s: none below
const DUST_V_FULL := 35.0        # m/s: full amount
const DUST_SLIDE_BOOST := 0.5    # added at the full slide amount (sliding over the gravel throws more)
const DUST_AMOUNT := 48
const DUST_LIFE := 1.8
const DUST_SIZE := 2.0
const DUST_GROW := 2.2
const DUST_ALPHA := 0.6
const DUST_SPEED := Vector2(2.0, 5.0)    # m/s thrown backwards / up from the tyre (min, max)
const DUST_INHERIT := 0.6        # share of the car's velocity (dust, snow; the stones 0.8)
const DUST_DRAG := 7.0           # m/s per second (dust, snow; the stones none, only gravity)
const GRIT_V_MIN := 6.0          # stones from this speed on ...
const GRIT_V_FULL := 40.0        # ... full at this one
const GRIT_AMOUNT := 20
const GRIT_LIFE := 0.9
const GRIT_SIZE := 0.07          # m
const GRIT_SPEED := Vector2(4.0, 9.0)
const GRIT_DARK := 0.45          # stone colour = dust colour x this
# snow spray (instead of dust and stones)
const SNOW_V_MIN := 2.0
const SNOW_V_FULL := 20.0
const SNOW_AMOUNT := 72
const SNOW_LIFE := 1.5
const SNOW_SIZE := 1.8
const SNOW_GROW := 2.4
const SNOW_ALPHA := 0.8
const SNOW_SPEED := Vector2(3.0, 7.5)
const SNOW_COLOR := Color(0.95, 0.97, 1.0)
# shared
const NEAR_FADE := Vector2(0.4, 2.5)     # m from the camera: invisible at x, full at y (cockpit: no puff on the screen)
const SOFT_EDGE := 0.3           # m, soft fade where a puff cuts the ground (proximity fade)
const LIFT := Vector2(0.12, 0.35)        # m above the contact point: smoke, loose ground (the drawn terrain beside the road
                                         # lies up to 0.3 m off the physics' road plane: spawned lower, a puff starts inside it)
const BACK := 0.3                # m behind the contact point (dust, stones, snow: thrown off the back of the tyre)
const BACKLIGHT := 0.6           # light through a puff from behind (a camera-facing quad is dark against the sun otherwise)
const JUMP := 5.0                # m: a car moved further in one frame (reset, teleport) emits nothing that frame
# per track (full name first, then the two-letter prefix): dust colour; default grey
const DUST_DEFAULT := Color(0.74, 0.72, 0.68)
const DUST_COLORS := {
	"TR1": Color(0.78, 0.50, 0.30), "TR5": Color(0.78, 0.50, 0.30),    # rusty desert sand
	"TR6": Color(0.80, 0.70, 0.55),                                     # pale sand
	"CL": Color(0.66, 0.60, 0.47),                                      # dry grass and earth
}
# terrain textures (glb material of the first strip beside the road) that are snow, per track
const SNOW_TEXTURES := {"AL3": ["background/1/B000"]}

var enabled := true
var dust_color := DUST_DEFAULT
var snow := {}                   # chunk (node / 4) -> bit 1 left shoulder is snow, bit 2 right
var cars := {}                   # car key -> {"node": Node3D, "em": {emitter key: GPUParticles3D}, "pos": Vector3}
var last := {}                   # car key -> {"smoke": sum, "dust": sum, "grit": sum, "snow": sum} of the last draw

var _proc := {}                  # effect -> ParticleProcessMaterial (shared by every car)
var _draw := {}                  # effect -> QuadMesh with its material

func _init() -> void:
	var puff := _puff_texture()
	_proc["smoke"] = _process_mat(Vector3(0, 1, 0), 70.0, Vector2(0.4, 1.4), Vector3(0, 0.5, 0), SMOKE_DRAG, SMOKE_INHERIT,
			SMOKE_GROW, SMOKE_ALPHA, 0.15)
	_proc["dust"] = _process_mat(Vector3(0, 0.45, -1), 35.0, DUST_SPEED, Vector3(0, -1.5, 0), DUST_DRAG, DUST_INHERIT,
			DUST_GROW, DUST_ALPHA, 0.1)
	_proc["snow"] = _process_mat(Vector3(0, 0.8, -1), 40.0, SNOW_SPEED, Vector3(0, -2.0, 0), DUST_DRAG, DUST_INHERIT,
			SNOW_GROW, SNOW_ALPHA, 0.15)
	_proc["grit"] = _process_mat(Vector3(0, 0.7, -1), 25.0, GRIT_SPEED, Vector3(0, -9.8, 0), 0.0, 0.8,
			1.0, 1.0, 0.05)
	(_proc["smoke"] as ParticleProcessMaterial).color = SMOKE_COLOR
	(_proc["snow"] as ParticleProcessMaterial).color = SNOW_COLOR
	_draw["smoke"] = _quad(SMOKE_SIZE, puff, false)
	_draw["dust"] = _quad(DUST_SIZE, puff, false)
	_draw["snow"] = _quad(SNOW_SIZE, puff, false)
	_draw["grit"] = _quad(GRIT_SIZE, _stone_texture(), true)
	_set_dust(DUST_DEFAULT)

## A new road: every emitter emptied, the track's dust colour and snow strips (`model`: the track glb, null = none).
func load_track(road: TrackRoad, model: Node) -> void:
	clear()
	var name_ := road.track_name.to_upper() if road != null else ""
	_set_dust(dust_for(name_))
	snow = snow_chunks(model, name_) if model != null else {}

## Every car's particles gone (a new road).
func clear() -> void:
	for k in cars.keys(): end(k)
	last.clear()

## Car `car_key` gone (removed opponent): its emitters freed.
func end(car_key: String) -> void:
	if cars.has(car_key):
		(cars[car_key].node as Node).queue_free(); cars.erase(car_key)
	last.erase(car_key)

## Turns the effects on / off (panel, --noparticles): off stops every emitter (the puffs in the air fade out).
func set_enabled(on: bool) -> void:
	enabled = on
	if not on:
		for k in cars:
			for e in cars[k].em.values(): (e as GPUParticles3D).emitting = false

## Dust colour of a track (DUST_COLORS: full name, then the prefix; else DUST_DEFAULT).
static func dust_for(track: String) -> Color:
	var t := track.to_upper()
	if DUST_COLORS.has(t): return DUST_COLORS[t]
	if t.length() >= 2 and DUST_COLORS.has(t.substr(0, 2)): return DUST_COLORS[t.substr(0, 2)]
	return DUST_DEFAULT

## The snow shoulders of a track model: chunk -> bit 1 (left) / bit 2 (right), from the material of the terrain strip
## beside the road (strip 3 = left of the road, 6 = right; toolkit track_glb.py) being one of SNOW_TEXTURES. The import
## turns the '/' of the material name in the node name into '_', so both are compared with every other character as '_'.
static func snow_chunks(model: Node, track: String) -> Dictionary:
	var out := {}
	var mats: Array = SNOW_TEXTURES.get(track.to_upper(), [])
	if mats.is_empty() or model == null: return out
	var want := {}
	for m in mats: want[_plain(m)] = true
	var re := RegEx.create_from_string("^terrain_chunk_(\\d+)_([36])_(.+)$")
	var stack: Array[Node] = [model]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		stack.append_array(n.get_children())
		if not n is MeshInstance3D: continue
		var m := re.search(String(n.name))
		if m == null or not want.has(_plain(m.get_string(3))): continue
		var c := int(m.get_string(1))
		out[c] = int(out.get(c, 0)) | (1 if m.get_string(2) == "3" else 2)
	return out

static func _plain(s: String) -> String:
	var r := ""
	for ch in s:
		r += ch if (ch >= "a" and ch <= "z") or (ch >= "A" and ch <= "Z") or (ch >= "0" and ch <= "9") else "_"
	return r

## The effect rates (0 ... 1) of one car this frame, per wheel: [{key, front, pos (world contact point), smoke, dust,
## grit, snow}]. `t` the drawn body, `mesh` its CarMesh (null: the box's axles), `road` null = the test ground (smoke
## only). Pure: reads the car, changes nothing.
static func wheel_rates(car: CarModel, road: TrackRoad, t: Transform3D, mesh: CarMesh, snow_: Dictionary) -> Array:
	var out := []
	var v := car.vel.length()
	var ground := car.on_ground and not car.crashed
	var n := road.node(car.segment) if road != null else 0
	for w in SkidMarks.wheels(mesh):
		var front: bool = w[1]
		var p: Vector3 = t * (w[2] as Vector3)
		var r := {"key": w[0], "front": front, "pos": p, "smoke": 0.0, "dust": 0.0, "grit": 0.0, "snow": 0.0}
		out.append(r)
		if not ground: continue
		var slide: float = car.slide_f if front else car.slide_r
		var slide_k := clampf((slide - CarModel.SKID_MIN) / (SMOKE_SLIDE_FULL - CarModel.SKID_MIN), 0.0, 1.0)
		# the wheel's shoulder: beyond the verge of the car's node, with a shoulder surface (as CarModel._road_edges)
		var side := 0
		if road != null:
			var lat := road.lateral(car.segment, Vector2(p.x, p.z))
			if lat < -road.verge_l[n] and road.surface_l[n] != 0: side = 1
			elif lat > road.verge_r[n] and road.surface_r[n] != 0: side = 2
		if side == 0:
			if car.skid_f if front else car.skid_r:
				r.smoke = clampf(lerpf(SMOKE_BASE, 1.0, slide_k), 0.0, 1.0) \
						* clampf((v - SMOKE_V_MIN) / (SMOKE_V_FULL - SMOKE_V_MIN), 0.0, 1.0)
			continue
		if front: continue                      # loose ground: thrown by the rear wheels only
		if int(snow_.get(n >> 2, 0)) & side:
			r.snow = clampf((v - SNOW_V_MIN) / (SNOW_V_FULL - SNOW_V_MIN) + DUST_SLIDE_BOOST * slide_k, 0.0, 1.0)
		else:
			r.dust = clampf((v - DUST_V_MIN) / (DUST_V_FULL - DUST_V_MIN) + DUST_SLIDE_BOOST * slide_k, 0.0, 1.0)
			r.grit = clampf((v - GRIT_V_MIN) / (GRIT_V_FULL - GRIT_V_MIN), 0.0, 1.0)
	return out

## The particles of one car this frame (after its body is placed; as SkidMarks.draw).
func draw(car_key: String, t: Transform3D, mesh: CarMesh, car: CarModel, road: TrackRoad) -> void:
	var rates := wheel_rates(car, road, t, mesh, snow)
	var sums := {"smoke": 0.0, "dust": 0.0, "grit": 0.0, "snow": 0.0}
	for r in rates:
		for k in sums: sums[k] += float(r[k])
	last[car_key] = sums
	if not cars.has(car_key):
		if not enabled or (sums.smoke + sums.dust + sums.grit + sums.snow) <= 0.0: return   # built on first use
		var node := Node3D.new(); node.name = "fx_" + car_key.validate_node_name(); add_child(node)
		cars[car_key] = {"node": node, "em": {}, "pos": t.origin}
	var c: Dictionary = cars[car_key]
	var jump: bool = (c.pos as Vector3).distance_to(t.origin) > JUMP
	c.pos = t.origin
	var up := t.basis.y.normalized()
	for r in rates:
		for k in ["smoke", "dust", "grit", "snow"]:
			var rate: float = r[k] if enabled and not jump else 0.0
			var ek: String = "%s/%s" % [r.key, k]
			var e: GPUParticles3D = c.em.get(ek)
			if e == null and rate <= 0.0: continue
			var loose: bool = k != "smoke"
			var off := -t.basis.z.normalized() * (BACK if loose else 0.0) + up * (LIFT.y if loose else LIFT.x)
			var xf := Transform3D(t.basis.orthonormalized(), (r.pos as Vector3) + off)
			if e == null:
				e = _emitter(k); e.name = ek.replace("/", "_"); e.transform = xf   # placed before it enters the tree
				c.em[ek] = e; (c.node as Node3D).add_child(e)
			# moved every frame, also while idle: the inherited velocity comes from the emitter's motion, so an emitter
			# left behind would fling its first puffs when it starts again
			e.global_transform = xf
			if rate > 0.0: e.amount_ratio = rate
			if e.emitting != (rate > 0.0): e.emitting = rate > 0.0

## Number of emitters emitting now (verify, debug).
func emitting_count(car_key: String, effect := "") -> int:
	var n := 0
	if not cars.has(car_key): return 0
	for ek in cars[car_key].em:
		if effect != "" and not (ek as String).ends_with("/" + effect): continue
		if (cars[car_key].em[ek] as GPUParticles3D).emitting: n += 1
	return n

func _emitter(k: String) -> GPUParticles3D:
	var e := GPUParticles3D.new()
	e.local_coords = false
	e.amount = {"smoke": SMOKE_AMOUNT, "dust": DUST_AMOUNT, "grit": GRIT_AMOUNT, "snow": SNOW_AMOUNT}[k]
	e.lifetime = {"smoke": SMOKE_LIFE, "dust": DUST_LIFE, "grit": GRIT_LIFE, "snow": SNOW_LIFE}[k]
	e.randomness = 0.5
	e.fixed_fps = 0                  # simulated every drawn frame: a continuous trail behind a fast car, not 30 Hz clumps
	e.process_material = _proc[k]
	e.draw_pass_1 = _draw[k]
	e.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	e.visibility_aabb = AABB(Vector3(-120, -20, -120), Vector3(240, 60, 240))   # world-space puffs left far behind
	e.emitting = false
	return e

func _set_dust(col: Color) -> void:
	dust_color = col
	(_proc["dust"] as ParticleProcessMaterial).color = col
	(_proc["grit"] as ParticleProcessMaterial).color = Color(col.r * GRIT_DARK, col.g * GRIT_DARK, col.b * GRIT_DARK)

## A process material: thrown along `dir` (emitter frame: x right, y up, z forward) within `spread` degrees at
## `speed` (min, max) m/s, `gravity`, `damping` (m/s^2), `inherit` of the car's velocity; grows to `grow` x its size,
## fades in within 3 % of the life to `alpha`, out slowly from 40 %; spawned in a sphere of `radius` m.
static func _process_mat(dir: Vector3, spread: float, speed: Vector2, gravity: Vector3, damping: float, inherit: float,
		grow: float, alpha: float, radius: float) -> ParticleProcessMaterial:
	var m := ParticleProcessMaterial.new()
	m.direction = dir.normalized(); m.spread = spread
	m.initial_velocity_min = speed.x; m.initial_velocity_max = speed.y
	m.gravity = gravity
	m.damping_min = damping; m.damping_max = damping
	m.inherit_velocity_ratio = inherit
	m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE; m.emission_sphere_radius = radius
	m.angle_min = 0.0; m.angle_max = 360.0
	m.angular_velocity_min = -40.0; m.angular_velocity_max = 40.0
	m.scale_min = 0.7; m.scale_max = 1.2
	var sc := Curve.new(); sc.add_point(Vector2(0, 1.0 / grow)); sc.add_point(Vector2(1, 1.0))
	var sct := CurveTexture.new(); sct.curve = sc; m.scale_curve = sct
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 0)); g.set_color(1, Color(1, 1, 1, 0))
	g.add_point(0.03, Color(1, 1, 1, alpha)); g.add_point(0.4, Color(1, 1, 1, alpha * 0.7))
	var gt := GradientTexture1D.new(); gt.gradient = g; m.color_ramp = gt
	return m

## Billboard quad of `size` m: lit (dark in tunnels, at night), fogged, faded near the camera and where it cuts the ground.
static func _quad(size: float, tex: Texture2D, opaque: bool) -> QuadMesh:
	var q := QuadMesh.new(); q.size = Vector2(size, size)
	var sm := StandardMaterial3D.new()
	sm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	sm.billboard_keep_scale = true
	sm.vertex_color_use_as_albedo = true
	sm.albedo_texture = tex
	if opaque:
		sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR; sm.alpha_scissor_threshold = 0.5
	else:
		sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		sm.proximity_fade_enabled = true; sm.proximity_fade_distance = SOFT_EDGE
		sm.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA
		sm.distance_fade_min_distance = NEAR_FADE.x; sm.distance_fade_max_distance = NEAR_FADE.y
	sm.roughness = 1.0
	if not opaque:
		sm.diffuse_mode = BaseMaterial3D.DIFFUSE_LAMBERT_WRAP
		sm.backlight_enabled = true; sm.backlight = Color(BACKLIGHT, BACKLIGHT, BACKLIGHT)
	sm.disable_receive_shadows = true
	q.material = sm
	return q

## Own soft puff (64 px): a radial falloff broken up by value noise; white, tinted by the particle colour.
static func _puff_texture() -> ImageTexture:
	var s := 64
	var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
	var noise := FastNoiseLite.new(); noise.seed = 7; noise.frequency = 0.09
	for y in s:
		for x in s:
			var d := Vector2(x + 0.5 - s / 2.0, y + 0.5 - s / 2.0).length() / (s / 2.0)
			var a := clampf(1.0 - d, 0.0, 1.0)
			a = a * a * (3.0 - 2.0 * a)
			a *= clampf(0.7 + 0.5 * noise.get_noise_2d(x, y), 0.0, 1.0)
			var l := 0.85 + 0.15 * noise.get_noise_2d(x + 100, y)
			img.set_pixel(x, y, Color(l, l, l, a))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

## Own small stone (16 px): an irregular blob, lighter on top.
static func _stone_texture() -> ImageTexture:
	var s := 16
	var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
	var noise := FastNoiseLite.new(); noise.seed = 3; noise.frequency = 0.35
	for y in s:
		for x in s:
			var d := Vector2(x + 0.5 - s / 2.0, y + 0.5 - s / 2.0).length() / (s / 2.0)
			var edge := 0.75 + 0.25 * noise.get_noise_2d(x, y)
			var l := clampf(1.0 - 0.5 * float(y) / s + 0.2 * noise.get_noise_2d(x + 50, y), 0.3, 1.0)
			img.set_pixel(x, y, Color(l, l, l, 1.0 if d < edge else 0.0))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)
