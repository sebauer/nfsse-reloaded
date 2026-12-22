## Smoke SOURCES of every car (Reloaded only): where, how strongly and with which slip a car makes tyre smoke, dust,
## stones, snow grains or crash smoke this frame. Pure functions of the ported state (CarModel is read, never changed),
## no drawing: the renderer (particles.gd, CarParticles: billboard puffs, stone sprites, snow grain meshes) turns these sources into particles, and
## a later volumetric renderer can read the same data. docs/GRAPHICS.md "Particle effects".
##
## Per wheel (wheel_sources): the contact point on the drawn body (the skid marks' SkidMarks.wheels), the world
## vectors of the body (up, forward), the SLIP of the tyre against the road (world m/s: the tyre surface's velocity
## relative to the ground, car frame (v_long - rolling speed, lateral speed at the axle)), and the strengths 0 ... 1:
## - smoke: tyre smoke on the tarmac from three conditions (the GATES), none for an ordinary slide (the skid mark
##   condition): wheelspin (CarModel.wheelspin, [0xc288]) at the driven wheels, a locked axle (locked_f / locked_r, the
##   locked path 0x3f56c) at that axle, a hard spin (the rear axle's slip angle over HARD_SPIN_ANGLE above HARD_SPIN_V)
##   at the rear wheels. Within a gate the strength comes from the FRICTION POWER of the axle (axle_power: the axle's
##   grip limit lim_front / lim_rear, m/s^2 = load x friction coefficient per car mass, x LOCK_MU for a locked axle,
##   x |slip|; W per kg of car) through a threshold and a steep curve, times the TYRE HEAT (Heat: warms with that
##   power, cools over time; smoke_strength). The rolling speed: 0 for a locked axle, the engine's wheel speed (rpm /
##   rpm per m/s, at least v_engine) for spinning driven wheels, else v_long.
## - dust / grit (stones) / snow: a rear wheel beyond the verge of the car's node on a side with a shoulder surface
##   (TrackRoad verge_l / verge_r, surface_l / surface_r, the same test as CarModel._road_edges, per wheel); snow
##   where the drawn terrain strip under the wheel is snow (TrackSurfaces.lookup, the skid marks' search: class of the
##   strip's texture), else dust and stones (dirt, and also a hard-looking strip: the game's shoulder surface says
##   loose ground). By the speed (+ the slide amount for dust and snow; dust over-proportional, DUST_POW: almost none
##   when slow; dust x the track's dryness, DUST_TRACKS). A wheel on the shoulder never smokes.
## - base: where its puffs start: on the shoulder the DRAWN ground under the wheel (the terrain strip's height from
##   the same lookup; the terrain beside the road lies up to some decimetres off the physics plane the wheel rides
##   on), without a terrain strip there the contact point + NO_TERRAIN_LIFT; on the road the contact point (the drawn
##   road strips are the physics planes).
## Per crashed car (crash_rate, smoke_point): the game's crash smoke at the CFM point `smok` while the crash body is
## slower than CRASH_V (|v.x| + |v.y| + |v.z|, 0x1d7a1) and not on its wheels (only a car on its roof or side smokes
## in the game: one on its wheels drives on, which clears the smoke, 0x1cfa2). Toolkit docs/EXE.md "Crash mode".
## Nothing in the air (on_ground false) and no tyre effect in a crash.
class_name SmokeSource
extends RefCounted

# tyre smoke gates
const HARD_SPIN_ANGLE := 30.0    # deg: rear axle slip angle from which a spin smokes ...
const HARD_SPIN_V := 30.0 / 3.6  # ... above this speed (30 km/h)
# tyre smoke strength: friction power P = grip limit (m/s^2) x mu x |slip| (m/s), W per kg of car, per axle
const LOCK_MU := 0.625           # a locked axle slides with 5/8 of its limit (0x3f56c)
const POWER_MIN := 70.0          # W/kg: no smoke below (cold tyre; Viper rear: 4 m/s of wheelspin, locked front about
                                 # 30 km/h) ...
const POWER_FULL := 300.0        # ... the full power share here (Viper: a burnout from 6000 rpm, 20 m/s of slip)
const POWER_POW := 2.0           # share = ((P - min) / (full - min))^this: steep, over-proportional
const HEAT_UP := 0.6             # s: heating time constant at HEAT_REF ...
const HEAT_REF := 320.0          # ... W/kg (rate x P / HEAT_REF, at most HEAT_RATE_MAX x)
const HEAT_RATE_MAX := 1.5
const HEAT_COOL := 3.0           # s: cooling time constant (x 1 - min(P / HEAT_REF, 1): a hard slip only heats)
const HEAT_COLD := 0.3           # smoke x this on a cold tyre, x 1 on a hot one (lerp by the heat)
const HEAT_EASE := 0.5           # a hot tyre smokes from POWER_MIN x (1 - this x heat)
# loose ground (rear wheels on a shoulder)
const DUST_V_MIN := 4.0          # m/s: none below ...
const DUST_V_FULL := 30.0        # ... full strength here ...
const DUST_POW := 1.5            # ... along (speed share)^this (> 1: almost nothing when slow, a trail when fast)
const DUST_SLIDE_BOOST := 0.5    # added at the full slide amount (sliding over the gravel throws more)
const DUST_SLIDE_FULL := 150.0   # slide amount for the full boost (skids from CarModel.SKID_MIN = 60; 150 = the top)
const GRIT_V_MIN := 6.0          # stones from this speed on ...
const GRIT_V_FULL := 40.0        # ... full at this one
const SNOW_V_MIN := 3.0          # snow grains (packed snow, no dust): none below ...
const SNOW_V_FULL := 30.0        # ... full strength here (linear; the renderer emits by distance: count per s ~ v^2)
# crash smoke
const CRASH_V := 8.0             # m/s: |v.x| + |v.y| + |v.z| of the crash body below this (0x1d7a1, 0x80000)
const CRASH_UPRIGHT := 0.7       # body up . world up above this = on its wheels: no smoke
const CRASH_FALLBACK := Vector3(0.0, 0.8, 0.28)   # without `smok`: x 0, y share of the model height, z share of the
                                                  # length ahead of the centre (the engine bay)
# per track (full name first, then the two-letter prefix): [dust colour, DRYNESS]; default DUST_DEFAULT, DRY_DEFAULT.
# The dryness (0 ... 1) scales the dust strength (so its rate and opacity): a dry desert shoulder throws big clouds, a
# damp alpine meadow / earth shoulder little (docs/GRAPHICS.md "Dust clouds", dryness table).
const DUST_DEFAULT := Color(0.74, 0.72, 0.68)
const DRY_DEFAULT := 0.6         # the rest (city, the other circuits): dry gravel and earth, no desert
const DUST_TRACKS := {
	"TR1": [Color(0.78, 0.50, 0.30), 1.0], "TR5": [Color(0.78, 0.50, 0.30), 1.0],   # rusty desert sand: full
	"TR6": [Color(0.80, 0.70, 0.55), 1.0],                                          # pale desert sand: full
	"CL": [Color(0.66, 0.60, 0.47), 0.6],                                           # dry grass and earth by the sea
	"AL": [DUST_DEFAULT, 0.45],                     # alpine: damp earth and meadow beside the road, little dust
}
const NO_TERRAIN_LIFT := 0.25   # m: base above the contact point on a shoulder without a terrain strip found (no glb,
                                 # a transparent strip, beyond the terrain; the terrain is usually above the plane)

## The DUST_TRACKS entry of a track (full name, then the prefix; else []).
static func _dust_entry(track: String) -> Array:
	var t := track.to_upper()
	if DUST_TRACKS.has(t): return DUST_TRACKS[t]
	if t.length() >= 2 and DUST_TRACKS.has(t.substr(0, 2)): return DUST_TRACKS[t.substr(0, 2)]
	return []

## Dust colour of a track (DUST_TRACKS: full name, then the prefix; else DUST_DEFAULT).
static func dust_for(track: String) -> Color:
	var e := _dust_entry(track)
	return e[0] if not e.is_empty() else DUST_DEFAULT

## Dryness of a track's shoulders, 0 ... 1 (DUST_TRACKS; else DRY_DEFAULT): x the dust strength.
static func dust_dry(track: String) -> float:
	var e := _dust_entry(track)
	return float(e[1]) if not e.is_empty() else DRY_DEFAULT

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

## The smoke gate of an axle: wheelspin at a driven axle, a locked axle, a hard spin at the rear axle. Pure.
static func smoke_gate(car: CarModel, front: bool) -> bool:
	if car.wheelspin and driven(car, front) and car.gear >= 0: return true
	if car.locked_f if front else car.locked_r: return true
	return not front and car.vel.length() > HARD_SPIN_V and rear_slip_deg(car) > HARD_SPIN_ANGLE

## Slip of an axle in the car frame (m/s): (v_long - rolling speed, lateral speed at the axle).
static func axle_slip(car: CarModel, front: bool) -> Vector2:
	return Vector2(car.v_long - rolling_speed(car, front), axle_lateral(car, front))

## Friction power of an axle (W per kg of car): its grip limit (load x friction coefficient per mass, lim_front /
## lim_rear, x LOCK_MU when locked) x |slip|; 0 outside the smoke gate, in the air or in a crash. Pure.
static func axle_power(car: CarModel, front: bool) -> float:
	if not car.on_ground or car.crashed or not smoke_gate(car, front): return 0.0
	var lim: float = car.lim_front if front else car.lim_rear
	if car.locked_f if front else car.locked_r: lim *= LOCK_MU
	return lim * axle_slip(car, front).length()

## Tyre smoke strength (0 ... 1) from the friction power and the tyre heat (0 ... 1): none below the threshold
## (POWER_MIN, lower on a hot tyre), then ((P - min) / (full - min))^POWER_POW, x lerp(HEAT_COLD, 1, heat). Pure.
static func smoke_strength(power: float, heat: float) -> float:
	var pmin := POWER_MIN * (1.0 - HEAT_EASE * heat)
	if power <= pmin: return 0.0
	var x := clampf((power - pmin) / (POWER_FULL - pmin), 0.0, 1.0)
	return pow(x, POWER_POW) * lerpf(HEAT_COLD, 1.0, clampf(heat, 0.0, 1.0))

## Tyre heat of one car, 0 (cold) ... 1, per axle (the physics computes one force per axle, so both wheels of an
## axle share it): heats with the axle's friction power (rate min(P / HEAT_REF, HEAT_RATE_MAX) / HEAT_UP towards 1),
## cools with HEAT_COOL x (1 - min(P / HEAT_REF, 1)) (a sustained full slip reaches 0.8 after 1 s, 0.96 after 2 s).
## Heat alone does not smoke. Kept by the renderer per car (CarParticles.heats) and stepped
## once per drawn frame; back to cold when the car is reset (race_tick goes back) or jumps.
class Heat:
	var axle := [0.0, 0.0]           # front, rear
	var _tick := -1

	func reset() -> void:
		axle = [0.0, 0.0]; _tick = -1

	func step(car: CarModel, dt: float) -> void:
		if car.race_tick < _tick: reset()
		_tick = car.race_tick
		for ax in 2:
			var pw := SmokeSource.axle_power(car, ax == 0)
			var h: float = axle[ax]
			var k := pw / SmokeSource.HEAT_REF
			var up := minf(k, SmokeSource.HEAT_RATE_MAX) / SmokeSource.HEAT_UP
			var cool := (1.0 - minf(k, 1.0)) / SmokeSource.HEAT_COOL
			h += (up * (1.0 - h) - h * cool) * dt
			axle[ax] = clampf(h, 0.0, 1.0)

## The sources of one car's wheels this frame: [{key, front, pos (world contact point), up, fwd (world unit vectors of
## the drawn body), slip (world m/s, the tyre surface against the road), power (W/kg, the axle's friction power, 0
## outside the smoke gate), heat (0 ... 1, the axle's tyre heat), smoke, dust, grit, snow (strengths 0 ... 1; snow =
## snow grains), ground
## (m/s, the car's speed over the ground), base (world point the puffs start from: see above), surface (the
## TrackSurfaces class under a shoulder wheel, -1 elsewhere or none found)}]. `t` the drawn body, `mesh` its CarMesh
## (null: the box's axles), `road` null = the test ground (tyre smoke only), `surf` the track's TrackSurfaces (null:
## no glb; then no snow and the base from NO_TERRAIN_LIFT), `heat` the car's Heat (null = cold tyres). Pure (the
## lookup's hit fields of `surf` aside).
static func wheel_sources(car: CarModel, road: TrackRoad, t: Transform3D, mesh: CarMesh, surf: TrackSurfaces,
		heat: Heat = null) -> Array:
	var out := []
	var v := car.vel.length()
	var ground := car.on_ground and not car.crashed
	var n := road.node(car.segment) if road != null else 0
	var b := t.basis.orthonormalized()
	var up := b.y
	var h := car.render_heading()
	var fwd := Vector3(sin(h), 0.0, cos(h))         # CarModel's frame (vel = fwd * v_long + left * v_lat)
	var left := Vector3(cos(h), 0.0, -sin(h))
	var hs: Array = heat.axle if heat != null else [0.0, 0.0]
	var dry := dust_dry(road.track_name) if road != null else DRY_DEFAULT
	var pw := [axle_power(car, true), axle_power(car, false)] if ground else [0.0, 0.0]
	var smoke := [smoke_strength(pw[0], hs[0]), smoke_strength(pw[1], hs[1])]
	var slip := [Vector3.ZERO, Vector3.ZERO]
	for ax in 2:
		var front := ax == 0
		slip[ax] = fwd * (car.v_long - rolling_speed(car, front)) + left * axle_lateral(car, front)
	for w in SkidMarks.wheels(mesh):
		var front: bool = w[1]
		var p: Vector3 = t * (w[2] as Vector3)
		var r := {"key": w[0], "front": front, "pos": p, "up": up, "fwd": fwd, "slip": slip[0 if front else 1],
				"power": pw[0 if front else 1], "heat": hs[0 if front else 1], "smoke": 0.0, "dust": 0.0, "grit": 0.0, "snow": 0.0, "ground": v,
				"base": p, "surface": -1}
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
		var k := surf.lookup(car.segment, p) if surf != null else -1
		r.surface = k
		if k >= 0 and k != TrackSurfaces.CLEAR: r.base = Vector3(p.x, surf.hit_y, p.z)
		else: r.base = p + Vector3.UP * NO_TERRAIN_LIFT
		if k == TrackSurfaces.SNOW:
			r.snow = clampf((v - SNOW_V_MIN) / (SNOW_V_FULL - SNOW_V_MIN) + DUST_SLIDE_BOOST * slide_k, 0.0, 1.0)
		else:
			var vk := clampf((v - DUST_V_MIN) / (DUST_V_FULL - DUST_V_MIN), 0.0, 1.0)
			r.dust = clampf(pow(vk, DUST_POW) + DUST_SLIDE_BOOST * slide_k, 0.0, 1.0) * dry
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
