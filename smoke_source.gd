## Smoke SOURCES of every car (Reloaded only): where, how strongly and with which slip a car makes tyre smoke, dust,
## stones, snow spray or crash smoke this frame. Pure functions of the ported state (CarModel is read, never changed),
## no drawing: the renderer (particles.gd, CarParticles: billboard particles) turns these sources into particles, and
## a later volumetric renderer can read the same data. docs/GRAPHICS.md "Particle effects".
##
## Per wheel (wheel_sources): the contact point on the drawn body (the skid marks' SkidMarks.wheels), the world
## vectors of the body (up, forward), the SLIP of the tyre against the road (world m/s: the tyre surface's velocity
## relative to the ground, car frame (v_long - rolling speed, lateral speed at the axle)), and the strengths 0 ... 1:
## - smoke: tyre smoke on the tarmac from three conditions, none for an ordinary slide (the skid mark condition):
##   wheelspin (CarModel.wheelspin, [0xc288]) at the driven wheels, a locked axle (locked_f / locked_r, the locked
##   path 0x3f56c) at that axle, a hard spin (the rear axle's slip angle over HARD_SPIN_ANGLE above HARD_SPIN_V) at
##   the rear wheels. The rolling speed: 0 for a locked axle, the engine's wheel speed (rpm / rpm per m/s, at least
##   v_engine) for spinning driven wheels, else v_long.
## - dust / grit (stones) / snow: a rear wheel beyond the verge of the car's node on a side with a shoulder surface
##   (TrackRoad verge_l / verge_r, surface_l / surface_r, the same test as CarModel._road_edges, per wheel); snow
##   where that shoulder's drawn terrain strip is snow (snow_chunks), else dust and stones. By the speed (+ the slide
##   amount for dust and snow). A wheel on the shoulder never smokes.
## Per crashed car (crash_rate, smoke_point): the game's crash smoke at the CFM point `smok` while the crash body is
## slower than CRASH_V (|v.x| + |v.y| + |v.z|, 0x1d7a1) and not on its wheels (only a car on its roof or side smokes
## in the game: one on its wheels drives on, which clears the smoke, 0x1cfa2). Toolkit docs/EXE.md "Crash mode".
## Nothing in the air (on_ground false) and no tyre effect in a crash.
class_name SmokeSource
extends RefCounted

# tyre smoke conditions
const WHEELSPIN_SLIP_MIN := 3.0  # m/s the driven wheels turn faster than the road: smoke from (CarModel sets wheelspin
                                 # from 3 m/s, 0x3f048) ...
const WHEELSPIN_SLIP_FULL := 12.0  # ... full strength at this slip
const LOCK_V_MIN := 3.0          # m/s: a locked axle smokes from this speed ...
const LOCK_V_FULL := 25.0        # ... fully from this one
const HARD_SPIN_ANGLE := 30.0    # deg: rear axle slip angle from which a spin smokes ...
const HARD_SPIN_V := 30.0 / 3.6  # ... above this speed (30 km/h)
const HARD_SPIN_FULL := 60.0     # deg: full strength at this slip angle
const HARD_SPIN_V_FULL := 25.0   # m/s: full strength from this speed (60 % at HARD_SPIN_V)
const SMOKE_BASE := 0.35         # strength at the threshold of each condition
# loose ground (rear wheels on a shoulder)
const DUST_V_MIN := 2.0          # m/s: none below ...
const DUST_V_FULL := 35.0        # ... full strength here
const DUST_SLIDE_BOOST := 0.5    # added at the full slide amount (sliding over the gravel throws more)
const DUST_SLIDE_FULL := 150.0   # slide amount for the full boost (skids from CarModel.SKID_MIN = 60; 150 = the top)
const GRIT_V_MIN := 6.0          # stones from this speed on ...
const GRIT_V_FULL := 40.0        # ... full at this one
const SNOW_V_MIN := 2.0
const SNOW_V_FULL := 20.0
# crash smoke
const CRASH_V := 8.0             # m/s: |v.x| + |v.y| + |v.z| of the crash body below this (0x1d7a1, 0x80000)
const CRASH_UPRIGHT := 0.7       # body up . world up above this = on its wheels: no smoke
const CRASH_FALLBACK := Vector3(0.0, 0.8, 0.28)   # without `smok`: x 0, y share of the model height, z share of the
                                                  # length ahead of the centre (the engine bay)
# per track (full name first, then the two-letter prefix): dust colour; default grey
const DUST_DEFAULT := Color(0.74, 0.72, 0.68)
const DUST_COLORS := {
	"TR1": Color(0.78, 0.50, 0.30), "TR5": Color(0.78, 0.50, 0.30),    # rusty desert sand
	"TR6": Color(0.80, 0.70, 0.55),                                     # pale sand
	"CL": Color(0.66, 0.60, 0.47),                                      # dry grass and earth
}
# terrain textures (glb material of the first strip beside the road) that are snow, per track
const SNOW_TEXTURES := {"AL3": ["background/1/B000"]}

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

## Lateral speed of an axle's contact (m/s, car frame, positive = left): v_lat plus the yaw part at the physics' arm
## (wheelbase / 2, as the axle demand 0x40d65), + at the front, - at the rear.
static func axle_lateral(car: CarModel, front: bool) -> float:
	var arm: float = float(car.p.get("wheelbase", 2.5)) / 2.0
	var w := deg_to_rad(car.yaw * CarModel.YAW_UNIT) * arm
	return car.v_lat + w if front else car.v_lat - w

## Slip angle of the rear axle in degrees (0 ... 180, over 90 = sliding backwards). Reversing in R counts as forwards.
static func rear_slip_deg(car: CarModel) -> float:
	var lon := absf(car.v_long) if car.gear == -2 else car.v_long
	return rad_to_deg(atan2(absf(axle_lateral(car, false)), lon))

## The axle is driven (front_drive share > 0 for the front, < 1 for the rear).
static func driven(car: CarModel, front: bool) -> bool:
	var fd: float = float(car.p.get("front_drive", 0.0))
	return fd > 0.0 if front else fd < 1.0

## The tyres' rolling speed of an axle (m/s along the car): 0 locked, the engine's wheel speed while the driven wheels
## spin, else the car's forward speed.
static func rolling_speed(car: CarModel, front: bool) -> float:
	if car.locked_f if front else car.locked_r: return 0.0
	if car.wheelspin and driven(car, front) and car.gear >= 0:
		return maxf(float(car.rpm) / car._rpm_per_mps(car.gear), car.v_engine)
	return car.v_long

## Tyre smoke strength (0 ... 1) of an axle from the three conditions (the strongest one). Pure.
static func axle_smoke(car: CarModel, front: bool) -> float:
	var v := car.vel.length()
	var r := 0.0
	if car.wheelspin and driven(car, front) and car.gear >= 0:
		var slip := rolling_speed(car, front) - car.v_long
		if slip > WHEELSPIN_SLIP_MIN:
			r = maxf(r, lerpf(SMOKE_BASE, 1.0, clampf((slip - WHEELSPIN_SLIP_MIN) / (WHEELSPIN_SLIP_FULL - WHEELSPIN_SLIP_MIN), 0.0, 1.0)))
	if (car.locked_f if front else car.locked_r) and v > LOCK_V_MIN:
		r = maxf(r, lerpf(SMOKE_BASE, 1.0, clampf((v - LOCK_V_MIN) / (LOCK_V_FULL - LOCK_V_MIN), 0.0, 1.0)))
	if not front and v > HARD_SPIN_V:
		var a := rear_slip_deg(car)
		if a > HARD_SPIN_ANGLE:
			r = maxf(r, lerpf(SMOKE_BASE, 1.0, clampf((a - HARD_SPIN_ANGLE) / (HARD_SPIN_FULL - HARD_SPIN_ANGLE), 0.0, 1.0))
					* lerpf(0.6, 1.0, clampf((v - HARD_SPIN_V) / (HARD_SPIN_V_FULL - HARD_SPIN_V), 0.0, 1.0)))
	return r

## The sources of one car's wheels this frame: [{key, front, pos (world contact point), up, fwd (world unit vectors of
## the drawn body), slip (world m/s, the tyre surface against the road), smoke, dust, grit, snow (strengths 0 ... 1),
## ground (m/s, the car's speed over the ground)}]. `t` the drawn body, `mesh` its CarMesh (null: the box's axles),
## `road` null = the test ground (tyre smoke only), `snow_` from snow_chunks. Pure.
static func wheel_sources(car: CarModel, road: TrackRoad, t: Transform3D, mesh: CarMesh, snow_: Dictionary) -> Array:
	var out := []
	var v := car.vel.length()
	var ground := car.on_ground and not car.crashed
	var n := road.node(car.segment) if road != null else 0
	var b := t.basis.orthonormalized()
	var up := b.y
	var h := car.render_heading()
	var fwd := Vector3(sin(h), 0.0, cos(h))         # CarModel's frame (vel = fwd * v_long + left * v_lat)
	var left := Vector3(cos(h), 0.0, -sin(h))
	var smoke := [axle_smoke(car, true), axle_smoke(car, false)] if ground else [0.0, 0.0]
	var slip := [Vector3.ZERO, Vector3.ZERO]
	for ax in 2:
		var front := ax == 0
		slip[ax] = fwd * (car.v_long - rolling_speed(car, front)) + left * axle_lateral(car, front)
	for w in SkidMarks.wheels(mesh):
		var front: bool = w[1]
		var p: Vector3 = t * (w[2] as Vector3)
		var r := {"key": w[0], "front": front, "pos": p, "up": up, "fwd": fwd, "slip": slip[0 if front else 1],
				"smoke": 0.0, "dust": 0.0, "grit": 0.0, "snow": 0.0, "ground": v}
		out.append(r)
		if not ground: continue
		var slide: float = car.slide_f if front else car.slide_r
		var slide_k := clampf((slide - CarModel.SKID_MIN) / (DUST_SLIDE_FULL - CarModel.SKID_MIN), 0.0, 1.0)
		var side := 0
		if road != null:
			var lat := road.lateral(car.segment, Vector2(p.x, p.z))
			if lat < -road.verge_l[n] and road.surface_l[n] != 0: side = 1
			elif lat > road.verge_r[n] and road.surface_r[n] != 0: side = 2
		if side == 0:
			r.smoke = smoke[0] if front else smoke[1]
			continue
		if front: continue                      # loose ground: thrown by the rear wheels only
		if int(snow_.get(n >> 2, 0)) & side:
			r.snow = clampf((v - SNOW_V_MIN) / (SNOW_V_FULL - SNOW_V_MIN) + DUST_SLIDE_BOOST * slide_k, 0.0, 1.0)
		else:
			r.dust = clampf((v - DUST_V_MIN) / (DUST_V_FULL - DUST_V_MIN) + DUST_SLIDE_BOOST * slide_k, 0.0, 1.0)
			r.grit = clampf((v - GRIT_V_MIN) / (GRIT_V_FULL - GRIT_V_MIN), 0.0, 1.0)
	return out

## Crash smoke strength (0 or 1): crashed, the body slower than CRASH_V (sum of the absolute components, as 0x1d7a1)
## and not on its wheels (the body's up axis, CrashBody m1, against the world's up). Pure.
static func crash_rate(car: CarModel) -> float:
	if not car.crashed: return 0.0
	var b := car.crash
	if absf(b.vel.x) + absf(b.vel.y) + absf(b.vel.z) >= CRASH_V: return 0.0
	return 0.0 if b.m1.y > CRASH_UPRIGHT else 1.0

## Where the crash smoke rises in the model frame (m): the CFM effect point `smok`, else CRASH_FALLBACK of the model
## box (the mesh's, else the car's PBS box, else 1.9 x 1.2 x 4.4 m).
static func smoke_point(mesh: CarMesh, car: CarModel) -> Vector3:
	if mesh != null and mesh.has_smok: return mesh.smok
	var box := mesh.bbox_size if mesh != null else Vector3.ZERO
	if box == Vector3.ZERO and car != null: box = car.model_box
	if box == Vector3.ZERO: box = Vector3(1.9, 1.2, 4.4)
	return Vector3(0.0, box.y * CRASH_FALLBACK.y, box.z * CRASH_FALLBACK.z)
