## NFSSE car physics, ported from the EXE (car update 0x408e0, see docs/EXE.md "Car physics").
##
## Floating point instead of the game's 16.16 fixed point, so results differ in detail; structure,
## constants and the use of every PBS field follow the code. Simplified (marked SIMPLIFIED below):
## ABS and traction control (player options), collisions between cars, AI, network.
## The drive train (rpm, automatic gearbox, engine force, wheelspin) and the longitudinal path were
## checked tick by tick against the EXE running in an emulator (docs/EXE.md "Car physics").
## The car moves on a flat plane; heading 0 = +z, positive yaw turns left.
## With a track (set_track) the pieces of the EXE that read the virtual road are active: segment
## tracking, road assist, grip bonus, shoulder surfaces and the invisible walls. The physics stays
## planar (x, z); height, pitch and roll come from the road plane and only the roll feeds back.
class_name CarModel
extends RefCounted

const G := 9.81
const TICK := 30.0                  # physics ticks per second (car +0x50a), dt = 1/30 (+0x506)
const POS_SCALE := 1.25             # position and heading advance 1.25 x v x dt (0x41241, 0x4155b)
const YAW_UNIT := 360.0 / 256.0     # yaw rate unit (car +0x74): 1/256 circle per second
const YAW_MAX := 150.0              # |yaw| clamp (0x41522)
const STEER_MAX := 27.0             # digital steering target 0x1b0000 = 27/256 circle (0x483e4)
const REV_TABLE := [67, 67, 67, 119, 164, 212, 263, 341]   # data 0xc268, by gear R, N, 1..6
const RPM_MAX := 11000              # rpm clamp (0x3ed2b)
# surface table 0x4cc00 (filled by 0x3f364): grip, drag, rolling decel; road entry
# "spin" = traction flag (+0xc): rally mode lets the wheels spin up on it (0x3f09e)
const SURF_ROAD := {"grip": 1.0, "drag": 1.0, "roll": 0.2, "spin": false}
const SURF_MODE_M := {"grip": 1.5, "drag": 0.5, "roll": 0.1, "spin": true}
# entries 1 and 2 (road shoulders), default branch of 0x3f364 (used for AL1?; other tracks differ)
const SURF_SHOULDER := {"grip": 0.8, "drag": 15.0, "roll": 0.35, "spin": true}
# road assist: share of the across-road speed moved along the road, as a shift count per 8 m/s of
# |along| + |across| (data 0xc320, mode M 0xc36c; 19 entries each)
const ASSIST := [16, 10, 6, 4, 4, 4, 3, 3, 3, 3, 3, 2, 1, 1, 1, 1, 1, 1, 1]
const ASSIST_M := [16, 16, 8, 4, 2, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1]
const ANGLE_UNIT := TAU / 256.0     # the game's angle unit as 16.16: 1/256 circle
const START_NODE := 18              # start line of the open roads (?: from the converter, not checked)

# --- tunable values (PBS field names) ---
var p := {}
var pbs := {}                       # the JSON the car came from
var car_name := "car"
var mode_m := false                 # global flag [0x4dd2c]: the rally mode cheat; 0 in a normal race
var auto_shift := true              # automatic gearbox (player option): shifts by 0x188a0, efficiency x 248/256
var auto_reverse := true            # sandbox: brake at standstill selects reverse, throttle first gear
var ramp_pedals := true             # pedals follow the input with the game's rates (0x48990 / 0x48a80)

# --- state (car struct offsets in comments) ---
var pos := Vector2.ZERO             # +0x00 / +0x08 (x, z)
var heading := 0.0                  # +0x10, radians here
var vel := Vector2.ZERO             # +0x54 / +0x5c, world velocity m/s (the state that persists)
var v_lat := 0.0                    # +0x60, m/s, positive = left (car frame, derived each tick)
var v_long := 0.0                   # +0x68, m/s
var yaw := 0.0                      # +0x74, units of YAW_UNIT deg/s
var steer := 0.0                    # +0x18, units of 1/256 circle
var gear := 0                       # +0x3ed: -2 = R, -1 = N, 0 = 1st
var rpm := 800                      # +0x3c1
var rpm_road := 700                 # +0x3c5, rpm from the road speed +0x6c (min 700)
var v_engine := 0.0                 # +0x6c, road speed the engine sees (above v_long while the wheels spin)
var clutch := true                  # +0x3f1, engaged
var clutch_ticks := -1              # +0x3bd, countdown of a gear change; -1 = none
var shifting := false               # +0x3f9, throttle cut during a gear change
var wheelspin := false              # [0xc288], set by the engine in first gear, cleared every tick
var rear_flags := 0                 # +0x426, bit 1 = rear axle over its limit under power
var over_rear := 0.0                # +0x40d, how far the rear axle was over its limit (0x3f7a8)
var speed_est := 0.0                # +0x70, max + min/4 of the world velocity components
var pedal_pos := 0                  # +0x3b1 throttle pedal 0..255 as the input code leaves it
var brake_pos := 0                  # +0x3b9 brake pedal
var lim_front := 0.0                # +0x3d1 axle grip limit, m/s^2
var lim_rear := 0.0                 # +0x3cd
var accel_long := 0.0               # +0x415 / total longitudinal accel of the last tick
var dbg := {}
var _acc := 0.0
var prev_pos := Vector2.ZERO        # state of the previous tick, for drawing between ticks
var prev_heading := 0.0

# --- track state; unused (and without effect) while track == null ---
var track: TrackRoad = null
var segment := 0                    # +0x48, index into the virtual road
var surface := 0                    # +0x4a2, 0 = road, else the shoulder's surface index
var grip_bonus := 0.0               # +0x3c9, m/s^2
var road_offset := 0.0              # metres from the segment's node, positive = right
var height := 0.0                   # +0x04, from the road plane
var pitch := 0.0                    # +0x0c, radians, positive = nose up
var roll := 0.0                     # +0x14, radians, positive = left side higher
var road_normal := Vector3.UP       # normal of the road plane under the car
var prev_height := 0.0
var wall_side := 0                  # -1 / 1 while touching the left / right wall
var wall_hits := 0

# what the sound code reads (docs/EXE.md "Car sound"); CarSound listens to `ticked`
signal ticked                       ## after every 30 Hz tick
var slide_front := 0.0              # +0x405, how far the front axle is over its limit (0x3f7b8), 0..150
var slide_rear := 0.0               # +0x409
var sound_pedal := 0                # +0x3b1 as the tick leaves it: 0 during a gear change (0x3eab0)
var accel_lat := 0.0                # +0x411, lateral sum of the axle forces (positive = left here)
var last_gear := 0                  # +0x419, to notice a gear change (0x40c18)
var shift_anim := 0                 # +0x421, countdown of the gear lever animation, 16 at a gear change
var shift_sound := false            # this tick the countdown reached 11: the game plays the shift sound (0x40c93)
var wall_crash := 0.0               # this tick: speed into a hard wall (fence type 0) in m/s, 0 = none (0x404f0)
var wall_crash_side := 0
var _circle_over := 0.0             # friction circle: length - limit of the last call, not capped

func load_pbs(car: Dictionary) -> void:
	pbs = car
	car_name = car.get("_name", "car")
	p = {}
	for k in ["mass", "mass_front", "mass_rear", "front_drive", "brake_front", "weight_transfer",
			"brake_max_low", "brake_max_high", "drag", "top_speed", "efficiency", "wheelbase",
			"rpm_per_mps", "final_drive", "wheel_radius", "slip_cap", "redline", "idle",
			"grip_front", "grip_rear", "lat_max", "drive_scale", "shift_ticks", "rev_drop_free",
			"rev_rise_free", "rev_drop", "rev_rise", "engine_brake"]:
		p[k] = float(car[k])
	# automatic gearbox: upshift rpm per forward gear, PBS 0x294 (older JSON exports: from the raw bytes)
	var sr: Array = car.get("shift_rpm", [])
	if sr.is_empty() and car.has("_raw"):
		var raw: String = car._raw
		for i in maxi(car.gear_ratio.size() - 3, 0):
			var o := (0x294 + 4 * i) * 2
			sr.append(("%s%s%s%s" % [raw.substr(o + 6, 2), raw.substr(o + 4, 2), raw.substr(o + 2, 2), raw.substr(o, 2)]).hex_to_int())
	p["shift_rpm"] = sr.duplicate()
	# pedal rates per tick (PBS 0x33c..0x350; "steer_33c".. in older JSON exports)
	var names := ["throttle_rise", "throttle_fall", "brake_rise_low", "brake_rise_high", "brake_fall_low", "brake_fall_high"]
	var old := ["steer_33c", "steer_340", "steer_344", "steer_348", "steer_34c", "steer_350"]
	var dflt := [25, 17, 12, 2, 51, 51]
	for i in names.size():
		p[names[i]] = float(car.get(names[i], car.get(old[i], dflt[i])))
	p["gear_ratio"] = car.gear_ratio.duplicate()
	p["gear_torque"] = car.gear_torque.duplicate()
	p["torque"] = car.torque.duplicate(true)
	p["curve_front"] = car.curve_front.duplicate()
	p["curve_rear"] = car.curve_rear.duplicate()
	p["front_share"] = p.mass_front / (p.mass_front + p.mass_rear)
	# sandbox only: scale on the grip curves (1.0 = PBS)
	p["curve_scale_front"] = 1.0
	p["curve_scale_rear"] = 1.0
	p["steer_rate"] = 4.0           # steering units per tick (sandbox; game: 0x483e4)
	reset()

## The tuned values as a PBS JSON for pbs.py build (mass split from front_share).
func to_pbs() -> Dictionary:
	var c := pbs.duplicate(true)
	if c.is_empty(): return c
	for k in p:
		if c.has(k): c[k] = p[k]
	c.mass_front = p.mass * p.front_share
	c.mass_rear = p.mass * (1.0 - p.front_share)
	for side in ["front", "rear"]:
		var s: float = p["curve_scale_" + side]
		var cv: Array = p["curve_" + side].duplicate()
		for i in cv.size(): cv[i] = clampi(int(round(cv[i] * s)), 0, 255)
		c["curve_" + side] = cv
	for k in ["redline", "idle", "drive_scale", "shift_ticks", "rev_drop_free", "rev_rise_free",
			"rev_drop", "rev_rise", "engine_brake"]:
		c[k] = int(round(p[k]))
	return c

func reset() -> void:
	pos = Vector2.ZERO; heading = 0.0; vel = Vector2.ZERO; v_lat = 0.0; v_long = 0.0; yaw = 0.0; steer = 0.0
	gear = 0; rpm = int(p.get("idle", 800.0)); rpm_road = 700; v_engine = 0.0; accel_long = 0.0
	clutch = true; clutch_ticks = -1; shifting = false; wheelspin = false; rear_flags = 0; over_rear = 0.0
	speed_est = 0.0; pedal_pos = 0; brake_pos = 0
	_acc = 0.0
	segment = 0; surface = 0; grip_bonus = 0.0; road_offset = 0.0; height = 0.0; pitch = 0.0; roll = 0.0
	road_normal = Vector3.UP
	wall_side = 0; wall_hits = 0
	slide_front = 0.0; slide_rear = 0.0; sound_pedal = 0; accel_lat = 0.0
	last_gear = gear; shift_anim = 0; shift_sound = false; wall_crash = 0.0; wall_crash_side = 0
	if track != null:
		var s := track.start(START_NODE, track.verge_r[START_NODE] * 0.5)
		heading = s.heading; segment = s.segment
		pos = s.pos + Vector2(sin(heading), cos(heading)) * 3.0     # between two nodes, right lane
		_place_on_road()
	prev_pos = pos; prev_heading = heading; prev_height = height
	_update_limits(0.0)
	if not p.is_empty():
		# the car init (0x3fcaf) leaves the surface out: only the first tick sees these
		lim_front = G * _share(true) * _mode("grip_front")
		lim_rear = G * _share(false) * _mode("grip_rear")

## Drive on a virtual road (null = flat ground) and go to its start.
func set_track(t: TrackRoad) -> void:
	track = t
	if not p.is_empty(): reset()

# --- derived values, as the loader (0x50e79, 0x18990) and car init (0x3fb90) compute them ---
func _mode(k: String) -> float:
	var v: float = p[k]
	if mode_m:
		match k:
			"grip_front", "grip_rear", "drive_scale", "brake_max_low", "brake_max_high": v *= 0.5
			"weight_transfer": v *= 1.5
			"efficiency": v *= 1.2
	return v

func _surface() -> Dictionary:
	if mode_m: return SURF_MODE_M
	return SURF_SHOULDER if surface != 0 else SURF_ROAD

func _ratio(g: int) -> float:
	var i := g + 2
	return p.gear_ratio[i] if i >= 0 and i < p.gear_ratio.size() else 0.0

## Gear ratio with 8 fraction bits, as the drive train code uses it (ratio >> 8 everywhere).
func _ratio8(g: int) -> float:
	return floorf(_ratio(g) * 256.0) / 256.0

## Road rpm at speed v in gear g with the game's truncations (0x3eaba, 0x188a6).
func _road_rpm(v: float, g: int) -> int:
	var a := floorf(floorf(v * 256.0) * floorf(p.rpm_per_mps * 256.0) / 256.0)
	return int(floorf(a * floorf(_ratio(g) * 256.0) / 65536.0))

func _gear_torque(g: int) -> float:
	var i := g + 2
	return p.gear_torque[i] / 256.0 if i >= 0 and i < p.gear_torque.size() else 1.0

## 1/mass as the PBS stores it (0x014 = 65536/mass, an integer: Viper 41 instead of 41.56).
## Everything "per mass" uses it, so the game's car is about 1.3 % heavier than its PBS mass.
func _inv_mass() -> float:
	return floorf(65536.0 / p.mass) / 65536.0

## Load share of an axle as the car init computes it (0x3fba6: axle mass x 1/mass; the two do not
## add up to 1 because of the integer 1/mass).
func _share(front: bool) -> float:
	var fs: float = p.get("front_share", 0.5)
	return p.mass * (fs if front else 1.0 - fs) * _inv_mass()

## Torque table (0x18a04): 200 rpm steps, no interpolation; converted at load (0x18990) to
## m/s^2 per unit gear ratio: T x final_drive x efficiency / wheel_radius / mass. The efficiency
## is x 248/256 with the automatic gearbox (player option, edx of 0x18990).
func _drive_per_ratio(r: int) -> float:
	var t: Array = p.torque
	var first := int(t[0][0])
	var idx := (r + 100 - posmod(r + 100, 200) + 100 - first) / 200
	idx = clampi(idx, 0, t.size() - 1)
	var eff := _mode("efficiency") * (248.0 / 256.0 if auto_shift else 1.0)
	return t[idx][1] * p.final_drive * eff / p.wheel_radius * _inv_mass()

## Engine rpm per m/s in gear g as the integer the engine code divides by (0x3efd3).
func _rpm_per_mps(g: int) -> float:
	var d := floorf(floorf(p.rpm_per_mps * 256.0) * floorf(_ratio(g) * 256.0) / 65536.0)
	return d if d != 0.0 else 1.0

func _curve(front: bool, slip_deg: float) -> float:
	var cap: float = p.slip_cap * 360.0 / 256.0
	var s: float = min(slip_deg, cap)
	var idx := clampi(int(s / 45.0 * 512.0), 0, 511)
	var cv: Array = p.curve_front if (front or mode_m) else p.curve_rear
	var k: float = p.curve_scale_front if front else p.curve_scale_rear
	return cv[idx] / 128.0 * k

## Axle grip limits from load share, grip, weight transfer and surface (0x3fc41, 0x40f80).
## ax is the longitudinal sum of the axle forces before the 1/drive_scale step.
func _update_limits(ax: float) -> void:
	if p.is_empty(): return
	var transfer: float = _mode("weight_transfer") / p.get("wheelbase", 2.5) * ax
	var sg: float = _surface().grip
	lim_front = max((G * _share(true) * _mode("grip_front") - transfer) * sg, 0.0)
	lim_rear = max((G * _share(false) * _mode("grip_rear") + transfer) * sg, 0.0)

# --- drive train: rpm 0x3ea98, gear change 0x3e9c4 / 0x188a0, engine force 0x3ed68 ---

## Engine rpm (0x3ea98). Returns the pedal the rest of the tick sees: 0 during a gear change.
func _rpm_update(pedal: int) -> int:
	if shifting: pedal = 0
	rpm_road = maxi(_road_rpm(v_engine, gear), 700)
	var limit := (int(p.redline) * pedal) >> 8
	if not clutch:
		var neutral := gear == -1
		if pedal < 13:
			var d := int(p.rev_drop_free)
			if neutral: d /= 2
			if rpm > int(p.idle): rpm = maxi(rpm - d, int(p.idle))
			else: rpm = mini(rpm + d, int(p.idle))
		else:
			var r := pedal * int(p.rev_rise_free)
			if neutral: r /= 2
			rpm = mini(rpm + (r >> 8), limit)
	elif rpm > rpm_road:
		# falls towards the road rpm, 8 times slower while the rear wheels spin under power
		var d := int(p.rev_drop)
		if (rear_flags & 2) != 0 and pedal > 220: d /= 8
		rpm = maxi(rpm - d, rpm_road)
	else:
		rpm = mini(rpm + int(p.rev_rise), rpm_road)
	if auto_shift and gear == 0 and rpm < int(p.idle): rpm = int(p.idle)
	rpm = mini(rpm, RPM_MAX)          # the game also marks the engine as blown here (+0x3f5), left out
	rpm_road = mini(rpm_road, RPM_MAX)
	return pedal

## Gear change of the automatic (0x3e9c4, every tick in D): the clutch stays open for shift_ticks
## ticks with the throttle cut, then the gear selection 0x188a0 runs again.
func _shift() -> void:
	if not auto_shift or gear < 0: return
	if clutch_ticks > 0: clutch_ticks -= 1
	if clutch_ticks == 0:
		clutch = true; clutch_ticks = -1; shifting = false
	if clutch_ticks >= 0: return
	var before := gear
	_select_gear()
	if gear != before:
		shifting = true; clutch = false; clutch_ticks = int(p.shift_ticks)

## Gear selection (0x188a0): up when the road rpm in this gear passes the PBS shift rpm (0x294),
## down when the road rpm in the gear below would be under 15/16 of that gear's shift rpm.
func _select_gear() -> void:
	var sr: Array = p.shift_rpm
	var top: bool = gear + 3 == p.gear_ratio.size()
	var rr := _road_rpm(v_long, gear)
	if not top and gear < sr.size() and rr > int(sr[gear]):
		gear += 1
		rpm_road = _road_rpm(v_long, gear)
	elif gear > 0 and gear - 1 < sr.size():
		var rl := _road_rpm(v_long, gear - 1)
		if rl < int(sr[gear - 1]) * 15 / 16:
			rpm_road = rl; gear -= 1

## Engine force (0x3ed68) in the scaled-up unit of the tyre forces: x drive_scale/256 here, the sum of
## the axle forces is scaled back by 1/drive_scale in the tick (0x40ff6). Uses the car-frame speed
## of the previous tick. SIMPLIFIED: the burnout / forced-throttle block at 0x3ed8e is left out.
func _engine(pedal: int) -> float:
	var ratio := _ratio8(gear)
	var redline := int(p.redline)
	var f := 0.0
	if clutch:
		if rpm_road > rpm:
			# engine slower than the road: drag
			f = floorf(-float(rpm_road - rpm) * 8.0 * p.engine_brake / 256.0) * ratio / 256.0
		else:
			var limit := (redline * pedal) >> 8
			if rpm > limit:
				# over the throttle-limited rpm: engine braking, at most 16 x v
				f = floorf(float(rpm - limit) * p.engine_brake / 256.0) * abs(ratio) / 256.0
				if f > 16.0 * abs(v_long): f = -16.0 * v_long
				else: f = -f * signf(v_long)
			else:
				f = min(floorf(_drive_per_ratio(rpm) * 256.0) / 256.0 * ratio * _gear_torque(gear), 7.0)
				# first gear, full throttle, engine more than 3 m/s away from the road speed:
				# the force follows the speed difference instead of the torque table
				var diff := float(rpm) / _rpm_per_mps(gear) - v_long
				if abs(diff) > 3.0 and pedal > 250 and gear < 1:
					f = diff * 1.25
					wheelspin = true
				else:
					f = f * pedal / 256.0
	f *= float(int(_mode("drive_scale")) >> 6) / 4.0
	var spin := false
	if mode_m and _surface().spin and abs(f) > lim_rear and rpm < redline and pedal > 240:
		spin = true; f *= 4.0
	var sr: Array = p.shift_rpm
	var spin_rpm := int(sr[1]) if sr.size() > 1 else redline     # PBS 0x298
	if spin or (pedal > 240 and abs(f) > lim_rear - over_rear and spin_rpm - 500 > rpm and p.front_drive == 0.0):
		# wheels spin: the road speed the engine sees follows the engine rpm
		v_engine = float(rpm) / _rpm_per_mps(gear)
		if spin and rpm + 200 < redline:
			rpm += 150
			v_engine = float(rpm - 200) / _rpm_per_mps(gear)
		if v_long > 0.0: v_engine = max(v_engine, v_long)
		else: v_engine = min(v_engine, v_long)
	elif v_engine > v_long and v_engine > 0.0:
		v_engine = max(v_engine - REV_TABLE[clampi(gear + 2, 0, 7)] * 15.0 / 128.0, v_long)
	else:
		v_engine = v_long
	if mode_m and pedal > 250 and gear > 0 and v_long < 25.0: f *= 2.0
	return f

## Speed-dependent drag and rolling resistance (0x3f260), opposite to v, never more than stops it.
## The downforce drag term (car +0x49c/+0x49e) is 0: the loader clears both (0x510bc).
## SIMPLIFIED: the /8 while rolled more than 10 units on track types > 2 is left out.
func _resistance(v: float) -> float:
	var s := _surface()
	var vi := floorf(v)
	var c := roundf(p.drag * floorf(65536.0 / p.mass)) / 65536.0      # scaled in place by the car init (0x3fc0e)
	var f: float = c * s.drag * vi * vi + s.roll
	f = min(f, abs(v) * TICK)
	return f if v < 0.0 else -f

## Friction circle (0x3f60c) with max + min/4 as the length. Over the limit the grip drops by the
## excess (at most 1/8) and only the longitudinal force is scaled; the lateral one is just clamped.
func _circle(f: Vector2, limit: float, rear: bool, pedal: int, brake_pedal: int) -> Vector2:
	var a: float = abs(f.y); var b: float = abs(f.x)
	var mag: float = max(a, b) + min(a, b) / 4.0
	var over := 0.0
	_circle_over = max(mag - limit, 0.0)      # 0x3f6a1, the slide amount of the axle before its x 8
	if mag > limit:
		over = min(mag, limit * 1.125) - limit
		var k: float = floorf((limit - over) / mag * 256.0) / 256.0      # 8 fraction bits (0x3f6f3)
		if brake_pedal > 150:
			f *= k
		else:
			f.y = clamp(f.y, -limit, limit)
			if pedal < 50: f.x = clamp(f.x, -limit, limit)
			else: f.x *= k
	if rear and f.x * v_long > 0.0: over_rear = over
	return f

## One axle (0x3f7b8): the demand is the force that cancels the contact patch velocity in one tick.
## Laterally it is limited by curve(slip) x limit. Longitudinally drive and brake replace the demand
## (under power: drive + brake; else the demand, at most the brake force). Then the friction circle.
## A locked axle (brake pedal > 245 or brake force > 1.25 x limit) slides with 5/8 of the limit.
## Returns (longitudinal, lateral) in the car frame.
## The slide amount of the axle (+0x405 front, +0x409 rear; tyre sound and skid marks): locked = length
## - 5/8 limit; else the excess over the friction circle, x 8 under power, combined with the part of a
## lateral demand above 8 x the curve limit at slip angles over 15 units (/4 up to 30 units); at most 150.
## SIMPLIFIED: no ABS (PBS 0x334 with the player option; it also clears the slide amount, +0x4b6).
func _axle(lat_need: float, long_need: float, drive: float, brake: float, limit: float,
		steer_rad: float, front: bool, pedal: int, brake_pedal: int) -> Vector2:
	# into the wheel frame
	var c := cos(steer_rad); var s := sin(steer_rad)
	var lon := long_need * c + lat_need * s
	var lat := -long_need * s + lat_need * c
	var slip := rad_to_deg(atan2(abs(lat), abs(lon) + 0.0001))
	var flags := 0
	var f := Vector2(lon, lat)
	var mag := 0.0
	var slide := 0.0
	if brake_pedal > 245 or limit * 1.25 < abs(brake):
		# locked (0x3f56c)
		mag = max(abs(lat), abs(lon)) + min(abs(lat), abs(lon)) / 4.0
		if mag > limit:
			f *= floorf(limit * 0.625 / mag * 256.0) / 256.0
			slide = mag - limit * 0.625                               # 0x3f600
	else:
		var flat := _curve(front, slip) * limit
		var extra := 0.0                                              # 0x3f99e
		var slip_units: float = min(slip * 256.0 / 360.0, p.slip_cap)
		if abs(lat) > flat * 8.0 and slip_units > 15.0:
			extra = abs(lat) - flat * 8.0
			if slip_units <= 30.0: extra /= 4.0
		if abs(lat) > flat: f.y = flat * signf(lat)
		var total := drive + (brake if lon > 0.0 else -brake)
		var power: bool = abs(brake) < abs(drive)
		if power:
			f.x = total
			if abs(f.y) + abs(f.x) > limit:
				flags = 2
				if abs(f.x) > limit and wheelspin: f.y /= 8.0
		elif abs(total) < abs(lon):
			f.x = abs(total) * signf(lon)
		mag = max(abs(f.x), abs(f.y)) + min(abs(f.x), abs(f.y)) / 4.0
		f = _circle(f, limit, not front, pedal, brake_pedal)
		if power: slide = max(_circle_over * 8.0, extra)              # 0x3fab2
		else: slide = float(int(_circle_over * 65536.0) | int(extra * 65536.0)) / 65536.0   # 0x3fb2a: a bitwise or
	slide = min(slide, 150.0)                                         # 0x3fb3b
	if front: slide_front = slide
	else: slide_rear = slide
	if not front: rear_flags = flags
	dbg["slip_f" if front else "slip_r"] = slip
	dbg["sat_f" if front else "sat_r"] = mag / max(limit, 0.001)
	# back to the car frame
	return Vector2(f.x * c - f.y * s, f.x * s + f.y * c)

# --- pedals: the input code moves +0x3b1 / +0x3b9 towards the input at fixed rates ---

func _toward(v: int, target: int, up: int, down: int) -> int:
	if target > v: return v + up if target - v > up else target
	if target < v: return v - down if v - target > down else target
	return v

## Throttle 0x48600: PBS 0x33c per tick up, 0x340 down.
func _ramp_throttle(target: int) -> void:
	pedal_pos = _toward(pedal_pos, target, int(p.throttle_rise), int(p.throttle_fall))

## Brake 0x48658: below pedal 144 PBS 0x344 x 1.25 up and 0x34c down, from 144 on 0x348 x 1.25 and 0x350.
func _ramp_brake(target: int) -> void:
	var low := brake_pos < 0x90
	var up := int(p.brake_rise_low if low else p.brake_rise_high)
	brake_pos = _toward(brake_pos, target, up + up / 4, int(p.brake_fall_low if low else p.brake_fall_high))

## Keys (inputs of exactly 0 or 1) as 0x48990, anything between as the analog axis 0x48a80.
## SIMPLIFIED: assumes one input call per physics tick; without ABS.
func _pedals(th: float, br: float) -> void:
	var digital: bool = (th <= 0.0 or th >= 1.0) and (br <= 0.0 or br >= 1.0)
	if digital:
		if th >= 1.0:
			brake_pos = 0; _ramp_throttle(255)
		elif br >= 1.0:
			_ramp_brake(255); _ramp_throttle(0)
		else:
			brake_pos = mini(brake_pos, 100)
			if pedal_pos != 0: _ramp_throttle(0)
			elif brake_pos != 0: _ramp_brake(0)
	elif br > 0.0:
		pedal_pos = 0
		_ramp_brake(int(round(br * 255.0)))
	else:
		brake_pos = 0
		pedal_pos = _toward(pedal_pos, int(round(th * 255.0)), 76, 51 if clutch else 12)

## Advances real time dt in fixed 1/30 s ticks.
func step(dt: float, throttle: float, brake: float, steer_in: float) -> void:
	_acc += dt
	while _acc >= 1.0 / TICK:
		_acc -= 1.0 / TICK
		_tick(throttle, brake, steer_in)

## Sets the car-frame speed directly (tests): forward and left in m/s.
func set_speed(forward: float, left := 0.0) -> void:
	var fwd := Vector2(sin(heading), cos(heading)); var lft := Vector2(cos(heading), -sin(heading))
	vel = fwd * forward + lft * left; v_long = forward; v_lat = left

## Position and heading for drawing: interpolated between the last two ticks, so a 30 Hz
## simulation looks smooth on a 60/120 Hz display (one tick of latency).
func render_pos() -> Vector2:
	return prev_pos.lerp(pos, clamp(_acc * TICK, 0.0, 1.0))

func render_heading() -> float:
	return lerp_angle(prev_heading, heading, clamp(_acc * TICK, 0.0, 1.0))

func _tick(throttle: float, brake: float, steer_in: float) -> void:
	var dt := 1.0 / TICK
	prev_pos = pos; prev_heading = heading
	var fwd := Vector2(sin(heading), cos(heading))
	var left := Vector2(cos(heading), -sin(heading))
	wheelspin = false
	speed_est = max(abs(vel.x), abs(vel.y)) + min(abs(vel.x), abs(vel.y)) / 4.0      # 0x40908
	# input: steering towards the target, about 0x483e4 (rate is a sandbox value)
	steer = move_toward(steer, steer_in * STEER_MAX, p.get("steer_rate", 4.0))
	# reverse on brake at standstill (game: gear select)
	if auto_reverse:
		if gear >= 0 and brake > 0.1 and v_long < 0.5 and throttle < 0.1 and clutch: gear = -2
		elif gear == -2 and throttle > 0.1 and v_long > -0.5: gear = 0
	var pedal_in := throttle; var brk := brake
	if gear == -2: pedal_in = brake; brk = throttle
	if ramp_pedals: _pedals(pedal_in, brk)
	else:
		pedal_pos = int(round(clamp(pedal_in, 0.0, 1.0) * 255.0))
		brake_pos = int(round(clamp(brk, 0.0, 1.0) * 255.0))
	var brake_pedal := brake_pos
	# drive train; like the game with the car-frame speed of the previous tick (0x40a37..0x40a78)
	var pedal := _rpm_update(pedal_pos)
	var was_shifting := shifting
	_shift()
	if was_shifting and not shifting: pedal = pedal_pos        # 0x3ea07
	var drive := _engine(pedal)
	over_rear = 0.0                                             # 0x40aab
	# gear lever animation and shift sound (0x40c18): 16 at a gear change, counts down to 12, waits
	# there for the end of the clutch countdown, and at 11 the game plays the shift sound
	shift_sound = false; wall_crash = 0.0
	if gear != last_gear: shift_anim = 16; last_gear = gear
	if shift_anim > 0:
		if shift_anim > 12 or clutch_ticks < 1: shift_anim -= 1
		shift_sound = shift_anim == 11 and clutch_ticks < 1
	var drive_f: float = drive * p.front_drive
	var drive_r: float = drive - drive_f

	# brake force per axle (0x40aec): pedal x 330/256 x (lim_f + lim_r), split by brake_front;
	# pedal > 240: 20 on each axle
	var brake_f := 20.0; var brake_r := 20.0
	if brake_pedal <= 240:
		var brake_total := brake_pedal * 330.0 / 65536.0 * (lim_front + lim_rear)
		brake_f = brake_total * p.brake_front
		brake_r = brake_total - brake_f
	# rolling against the selected gear (0x40b48): the driven axle brakes instead of driving
	if abs(v_lat) < 0.1 and ((v_long > 1.0 and gear == -2) or (v_long < -1.0 and gear >= 0)):
		if drive_f != 0.0 and drive_f < lim_front: drive_f = 0.0; brake_f = _mode("brake_max_low")
		if drive_r != 0.0 and drive_r < lim_rear: drive_r = 0.0; brake_r = _mode("brake_max_low")

	# resistances, still with the speeds of the previous tick (0x40cc8)
	var res_lat := _resistance(v_lat)
	var res_long := _resistance(v_long)
	# above top_speed the resistance is at least as large as the drive force (0x40cf0)
	if v_long > p.top_speed and abs(res_long) < abs(drive): res_long = -abs(drive)

	# world velocity into the car frame with the current heading (0x40d60)
	v_long = vel.dot(fwd); v_lat = vel.dot(left)
	var speed: float = abs(v_long) + abs(v_lat)

	# effective steering angle (0x40e05): more lock slowly, less with speed
	var st := steer
	if speed_est < 12.0:
		if brake_pedal < 10: st = steer * 1.5
	elif brake_pedal > 200: st = steer * 0.5
	else:
		# steer - steer x v / 128, but the game's 32-bit product steer x v overflows from
		# steer x v > 128 (units x m/s) and wraps, which turns the reduction into an increase
		var prod := wrapi(int(steer * 65536.0) * int(floorf(v_long * 256.0)), -0x80000000, 0x80000000)
		st = steer - float(prod / 32768) / 65536.0
	var steer_rad := deg_to_rad(st * 360.0 / 256.0)

	# what each axle must deliver to stop its contact patch this tick (0x40d65): the car's speed by
	# load share, the yaw part in full (arm = wheelbase / 2)
	var fs := _share(true)
	var yaw_rad := deg_to_rad(yaw * YAW_UNIT)
	var yaw_v: float = yaw_rad * p.wheelbase / 2.0 * TICK
	var lat_f := -v_lat * TICK * fs - res_lat / 2.0 - yaw_v
	var lat_r := -v_lat * TICK * (1.0 - fs) - res_lat / 2.0 + yaw_v
	var lon_f := -v_long * TICK * fs - res_long / 2.0
	var lon_r := -v_long * TICK * (1.0 - fs) - res_long / 2.0

	var ff := _axle(lat_f, lon_f, drive_f, brake_f, lim_front, steer_rad, true, pedal, brake_pedal)
	var fr := _axle(lat_r, lon_r, drive_r, brake_r, lim_rear, 0.0, false, pedal, brake_pedal)

	var ax := ff.x + fr.x
	var ay := ff.y + fr.y
	# braking limit while the brake pedal is over 100 (0x40ed4) and total lateral limit lat_max (0x40f52)
	if brake_pedal > 100:
		var bmax: float = _mode("brake_max_low")
		if speed_est >= 40.0: bmax = max(_mode("brake_max_high"), bmax)
		elif speed_est >= 26.78: bmax = _mode("brake_max_high")
		ax = clamp(ax, -bmax, bmax)
	var lat_cap: float = max(p.lat_max + grip_bonus, 0.0)   # the bonus of the previous tick
	ay = clamp(ay, -lat_cap, lat_cap)
	_update_limits(ax)       # grip of the next tick (0x40f80), from the unscaled sum
	if track != null: _track_bonus()
	# the longitudinal sum back from the tyre force unit: x PBS 0x32c / 256 (0x40ff6),
	# 0x32c = 65536 / drive_scale as an integer (Viper 102 / 256 = 0.398)
	ax *= floorf(65536.0 / floorf(_mode("drive_scale"))) / 256.0
	accel_long = ax

	# integrate (0x41034): below 0.3 m/s the forces act without resistance
	var a: float = p.wheelbase * _share(false)     # CG to front axle (car +0x461)
	var b: float = p.wheelbase * fs                # CG to rear axle (car +0x465)
	if speed < 0.3:
		v_lat += ay * dt; v_long += ax * dt
		if gear == -1 or pedal == 0: v_lat = 0.0; v_long = 0.0
	else:
		v_lat += (res_lat + ay) * dt
		v_long += (res_long + ax) * dt
		if abs(v_long) < 10.0 and (gear == -1 or pedal == 0):   # 0x410ee
			v_long -= v_long / 64.0; v_lat -= v_lat / 64.0

	# yaw (0x4132b): torque from the lateral axle forces, clamp 150
	var inertia: float = p.wheelbase * p.wheelbase * PI / 256.0
	var yaw_acc := (ff.y * a - fr.y * b) / inertia
	yaw = clamp(yaw + yaw_acc * dt, -YAW_MAX, YAW_MAX)

	# back to world with the same heading (0x41142), position, then heading, both x 1.25
	vel = fwd * v_long + left * v_lat
	if track != null: pos += _road_assist(vel) * dt * POS_SCALE
	else: pos += vel * dt * POS_SCALE
	heading += deg_to_rad(yaw * YAW_UNIT) * dt * POS_SCALE
	if track != null:
		# SIMPLIFIED: the pull of the heading towards the road while rolled more than 3 units
		# (0x41565) is left out
		_road_edges()                                   # 0x40230, called at 0x4169d
		segment = track.track_segment(segment, pos)     # 0x5056c -> 0x4f534, after the physics
		prev_height = height
		_place_on_road()
	dbg["ax"] = ax; dbg["ay"] = ay; dbg["lim_f"] = lim_front; dbg["lim_r"] = lim_rear
	dbg["drive"] = drive
	sound_pedal = pedal; accel_lat = ay
	ticked.emit()

# --- track hooks ---

## Road assist (0x41147): the velocity used for the position update. In the frame of the segment's
## road direction the across component loses 1/2^k and its amount is added along the road, when the
## car moves forward along the road. The stored velocity is not changed.
func _road_assist(v: Vector2) -> Vector2:
	var h := track.heading[track.node(segment)]
	var dir := Vector2(sin(h), cos(h)); var lft := Vector2(cos(h), -sin(h))
	var al := v.dot(dir); var ac := v.dot(lft)
	var table: Array = ASSIST_M if mode_m else ASSIST
	var k: int = table[mini(int((abs(al) + abs(ac)) / 8.0), table.size() - 1)]
	if al > 0.0:
		var f := 1.0 / float(1 << k)
		al += abs(ac) * f
		ac -= ac * f
	dbg["assist_k"] = k
	return dir * al + lft * ac

## Grip bonus (0x4071c), added to both axle limits and to the lateral cap of the next tick:
## vertical curvature (slope of the next node minus this one, through the sine table in steps of
## 1/1024 circle) x speed x 4, x 1.5 when positive (compression), plus |roll| x |speed| / 64.
## SIMPLIFIED: the downforce term (v^2 x car +0x498 / +0x49a) is left out.
func _track_bonus() -> void:
	# the game subtracts the 14-bit slopes and shifts right by 4 (floor, so a small drop counts as -1)
	var q := floorf(roundf(track.slope_step(segment) * 16384.0 / TAU) / 16.0)
	var b := sin(q * TAU / 1024.0) * v_long * 4.0
	if b > 0.0: b *= 1.5
	b += abs(roll) / ANGLE_UNIT * abs(v_long) / 64.0
	grip_bonus = b
	lim_front = max(lim_front + b, 0.0)
	lim_rear = max(lim_rear + b, 0.0)

## Road edge and wall (0x40230), all against the node of the current segment: beyond the verge the
## shoulder surface applies from the next tick on; beyond barrier - half car extent the car is put
## back and loses speed.
func _road_edges() -> void:
	var n := track.node(segment)
	var h := track.heading[n]
	var lat := track.lateral(segment, pos)
	road_offset = lat
	# half extent of the car across the road, between width and length by its angle (0x401d8)
	var a := floorf(abs(wrapf(h - heading, -PI, PI)) / ANGLE_UNIT)
	if a > 64.0: a = 128.0 - a
	var length: float = pbs.get("length", 4.4); var width: float = pbs.get("width", 1.9)
	var half := ((length - width) * a / 64.0 + width) / 2.0
	wall_side = 0
	if lat < -track.verge_l[n]:
		surface = track.surface_l[n]
		var edge := half - track.barrier_l[n]
		if lat < edge: _wall(-1, edge + 0.3 - lat, track.fence_l[n], h)
	elif lat > track.verge_r[n]:
		surface = track.surface_r[n]
		var edge := track.barrier_r[n] - half
		if lat > edge: _wall(1, lat - (edge - 0.3), track.fence_r[n], h)
	else:
		surface = 0

## Wall response (0x40461): move the car back by the penetration (+ 0.3 m), cut the speed into the
## wall, take speed off along the road and turn the velocity 2 units away from the wall.
## A hard wall (fence type 0) hit with more than 6 m/s across the road is a crash for the sound (0x404f0).
## SIMPLIFIED: no crash/spin branch (0x3ff76), no body shake (+0x429).
func _wall(side: int, pen: float, fence: int, h: float) -> void:
	wall_side = side; wall_hits += 1
	pos += Vector2(cos(h), -sin(h)) * (pen * side)        # right of the road is (-cos h, sin h)
	var dir := Vector2(sin(h), cos(h)); var lft := Vector2(cos(h), -sin(h))
	var al := vel.dot(dir); var ac := vel.dot(lft)
	var m: float = abs(ac)
	if fence == 0 and m > 6.0: wall_crash = m; wall_crash_side = side
	if m < 24.0: ac = clamp(ac, -2.0, 2.0)
	else: ac /= 4.0
	if al > 3.0: al = max(al - m * (0.625 if mode_m else 1.25), 0.0)
	elif al < -3.0: al = min(al + m * (0.5 if mode_m else 1.25), 0.0)
	var hv := h + side * 2.0 * ANGLE_UNIT
	vel = Vector2(sin(hv), cos(hv)) * al + Vector2(cos(hv), -sin(hv)) * ac
	# heading (0x3fed4, 0x40057): a car pointing into the wall by less than 19 units is set to
	# 5 units away from it (3.5 at walls with a fence type)
	var target := h + side * (2.0 + (3.0 if fence == 0 else 1.5)) * ANGLE_UNIT
	var diff := wrapf(target - heading, -PI, PI) * side
	if v_long > 0.0 and diff > 0.0 and diff < 19.0 * ANGLE_UNIT: heading = target

## Height, pitch and roll from the road plane of the segment (0x38548: node, node + right vector,
## next node). SIMPLIFIED: the game samples the plane at the car's corners and smooths the angles.
func _place_on_road() -> void:
	var pl := track.plane(segment)
	var nrm := pl.normal
	road_normal = nrm
	height = (pl.d - nrm.x * pos.x - nrm.z * pos.y) / nrm.y
	var fwd := Vector2(sin(heading), cos(heading)); var lft := Vector2(cos(heading), -sin(heading))
	pitch = atan(-(nrm.x * fwd.x + nrm.z * fwd.y) / nrm.y)
	roll = atan(-(nrm.x * lft.x + nrm.z * lft.y) / nrm.y)

func render_height() -> float:
	return lerpf(prev_height, height, clamp(_acc * TICK, 0.0, 1.0))

# compatibility with the sandbox UI
var vx: float:
	get: return v_long
var yaw_rate: float:
	get: return deg_to_rad(yaw * YAW_UNIT) * POS_SCALE
