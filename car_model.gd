## NFSSE car physics, ported from the EXE (car update 0x408e0, see docs/EXE.md "Car physics").
##
## Floating point instead of the game's 16.16 fixed point, so results differ in detail; structure,
## constants and the use of every PBS field follow the code. Simplified (marked SIMPLIFIED below):
## downforce, collisions between cars, AI, network.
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
# surface table 0x4cc00 (filled by 0x3f364): grip, drag, rolling decel; road entry
const SURF_ROAD := {"grip": 1.0, "drag": 1.0, "roll": 0.2}
const SURF_MODE_M := {"grip": 1.5, "drag": 0.5, "roll": 0.1}
# entries 1 and 2 (road shoulders), default branch of 0x3f364 (used for AL1?; other tracks differ)
const SURF_SHOULDER := {"grip": 0.8, "drag": 15.0, "roll": 0.35}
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
var mode_m := false                 # global flag [0x4dd2c]; probably arcade, not confirmed
var auto_shift := true

# --- state (car struct offsets in comments) ---
var pos := Vector2.ZERO             # +0x00 / +0x08 (x, z)
var heading := 0.0                  # +0x10, radians here
var vel := Vector2.ZERO             # +0x54 / +0x5c, world velocity m/s (the state that persists)
var v_lat := 0.0                    # +0x60, m/s, positive = left (car frame, derived each tick)
var v_long := 0.0                   # +0x68, m/s
var yaw := 0.0                      # +0x74, units of YAW_UNIT deg/s
var steer := 0.0                    # +0x18, units of 1/256 circle
var gear := 0                       # +0x3ed: -2 = R, -1 = N, 0 = 1st
var rpm := 800.0                    # +0x3c1
var v_engine := 0.0                 # +0x6c, road speed the engine sees
var clutch_ticks := 0               # +0x3bd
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
	gear = 0; rpm = p.get("idle", 800.0); v_engine = 0.0; clutch_ticks = 0; accel_long = 0.0
	_acc = 0.0
	segment = 0; surface = 0; grip_bonus = 0.0; road_offset = 0.0; height = 0.0; pitch = 0.0; roll = 0.0
	road_normal = Vector3.UP
	wall_side = 0; wall_hits = 0
	if track != null:
		var s := track.start(START_NODE, track.verge_r[START_NODE] * 0.5)
		heading = s.heading; segment = s.segment
		pos = s.pos + Vector2(sin(heading), cos(heading)) * 3.0     # between two nodes, right lane
		_place_on_road()
	prev_pos = pos; prev_heading = heading; prev_height = height
	_update_limits(0.0)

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
	return p.gear_ratio[i] if i < p.gear_ratio.size() else 0.0

func _gear_torque(g: int) -> float:
	var i := g + 2
	return p.gear_torque[i] / 256.0 if i < p.gear_torque.size() else 1.0

## Torque table (0x18a04): 200 rpm steps, no interpolation; converted at load (0x18990) to
## m/s^2 per unit gear ratio: T x final_drive x efficiency / wheel_radius / mass.
func _drive_per_ratio(r: float) -> float:
	var t: Array = p.torque
	var first: float = t[0][0]
	var idx := int((round(r / 200.0) * 200.0 + 100.0 - first) / 200.0)
	idx = clampi(idx, 0, t.size() - 1)
	return t[idx][1] * p.final_drive * _mode("efficiency") / p.wheel_radius / p.mass

func _curve(front: bool, slip_deg: float) -> float:
	var cap: float = p.slip_cap * 360.0 / 256.0
	var s: float = min(slip_deg, cap)
	var idx := clampi(int(s / 45.0 * 512.0), 0, 511)
	var cv: Array = p.curve_front if (front or mode_m) else p.curve_rear
	var k: float = p.curve_scale_front if front else p.curve_scale_rear
	return cv[idx] / 128.0 * k

## Axle grip limits from load share, grip, weight transfer and surface (0x3fc41, 0x40f80).
func _update_limits(ax: float) -> void:
	var fs: float = p.get("front_share", 0.5)
	var transfer: float = _mode("weight_transfer") / p.get("wheelbase", 2.5) * ax
	var sg: float = _surface().grip
	lim_front = max((G * fs * _mode("grip_front") - transfer) * sg, 0.0)
	lim_rear = max((G * (1.0 - fs) * _mode("grip_rear") + transfer) * sg, 0.0)

# --- engine (0x3ea98 rpm, 0x3ed68 force) ---
func _engine(throttle: float) -> float:
	var ratio := _ratio(gear)
	var in_gear := clutch_ticks <= 0 and gear != -1
	var wheel_rpm: float = max(abs(v_engine) * p.rpm_per_mps * abs(ratio), 700.0)
	var redline: float = p.redline
	# rpm (0x3ea98)
	if not in_gear:
		var half := 0.5 if gear == -1 else 1.0
		if throttle < 13.0 / 255.0:
			rpm = max(rpm - p.rev_drop_free * half, p.idle)
		else:
			rpm = min(rpm + throttle * p.rev_rise_free * half, redline * throttle)
	else:
		if rpm > wheel_rpm:
			rpm = max(rpm - p.rev_drop, wheel_rpm)
		elif rpm < wheel_rpm - 500.0:
			rpm += p.rev_rise
		else:
			rpm = min(rpm + p.rev_rise * REV_TABLE[gear + 2] / 256.0, wheel_rpm)
	rpm = clamp(rpm, p.idle, 11000.0)
	if not in_gear:
		v_engine = v_long
		return 0.0
	# force (0x3ed68)
	var f := 0.0
	if rpm > redline * throttle + 1.0:
		# over the throttle-limited rpm: engine braking, at most 16 x v
		f = (rpm - redline * throttle) * p.engine_brake * abs(ratio) / 65536.0
		f = min(f, 16.0 * abs(v_long)) * -signf(v_long)
	else:
		f = _drive_per_ratio(rpm) * ratio * _gear_torque(gear)
		f = clamp(f, -7.0, 7.0) * throttle
	v_engine = v_long
	return f * _mode("drive_scale") / 256.0

func _shift() -> void:
	if not auto_shift or gear < 0 or clutch_ticks > 0: return
	var top: int = p.gear_ratio.size() - 3
	var wheel_rpm: float = abs(v_long) * p.rpm_per_mps * _ratio(gear)
	if wheel_rpm > p.redline - 150.0 and gear < top:
		gear += 1; clutch_ticks = int(p.shift_ticks)
	elif gear > 0 and abs(v_long) * p.rpm_per_mps * _ratio(gear - 1) < p.redline * 0.7:
		gear -= 1; clutch_ticks = int(p.shift_ticks)

## Speed-dependent drag and rolling resistance (0x3f260), opposite to v, never more than stops it.
func _resistance(v: float, longitudinal: bool) -> float:
	var s := _surface()
	var vi := float(int(abs(v)))
	# SIMPLIFIED: the longitudinal call adds a downforce drag term (car +0x49c/+0x49e), left out
	var f: float = p.drag / p.mass * s.drag * vi * vi + s.roll
	f = min(f, abs(v) * TICK)
	return -f * signf(v)

## One axle (0x3f7b8): the force that would cancel the contact patch velocity in one tick, limited
## by curve(slip) x limit laterally and by the friction circle (max + min/4, 0x3f60c).
## SIMPLIFIED: the slide/lock flags and the handbrake branches are left out.
func _axle(lat_need: float, long_need: float, drive: float, brake: float, limit: float,
		steer_rad: float, front: bool) -> Vector2:
	# into the wheel frame
	var c := cos(steer_rad); var s := sin(steer_rad)
	var lon := long_need * c + lat_need * s
	var lat := -long_need * s + lat_need * c
	var slip := rad_to_deg(atan2(abs(lat), abs(lon) + 0.0001))
	var flat := _curve(front, slip) * limit
	var sliding: bool = abs(lat) > flat
	if sliding: lat = flat * signf(lat)
	# longitudinal: drive plus brakes, brakes never more than stopping the wheel
	var fl: float = drive + clamp(lon, -brake, brake)
	var mag: float = max(abs(fl), abs(lat)) + min(abs(fl), abs(lat)) / 4.0
	if mag > limit and mag > 0.0:
		var k := limit / mag
		fl *= k; lat *= k
	dbg["slip_f" if front else "slip_r"] = slip
	dbg["sat_f" if front else "sat_r"] = mag / max(limit, 0.001)
	# back to the car frame
	return Vector2(fl * c - lat * s, fl * s + lat * c)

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
	# world velocity into the car frame with the current heading (0x40d60)
	var fwd := Vector2(sin(heading), cos(heading))
	var left := Vector2(cos(heading), -sin(heading))
	v_long = vel.dot(fwd); v_lat = vel.dot(left)
	# input: steering towards the target, about 0x483e4 (rate is a sandbox value)
	steer = move_toward(steer, steer_in * STEER_MAX, p.get("steer_rate", 4.0))
	# reverse on brake at standstill (game: gear select)
	if gear >= 0 and brake > 0.1 and v_long < 0.5 and throttle < 0.1: gear = -2
	elif gear == -2 and throttle > 0.1 and v_long > -0.5: gear = 0
	var pedal := throttle; var brk := brake
	if gear == -2: pedal = brake; brk = throttle
	if clutch_ticks > 0: clutch_ticks -= 1
	_shift()
	var drive := _engine(pedal)
	if v_long > p.top_speed and drive > 0.0: drive = 0.0       # 0x40cf0
	var speed: float = abs(v_long) + abs(v_lat)

	# brake force per axle (0x40aec): pedal x 1.29 x (lim_f + lim_r), split by brake_front
	var brake_total := 0.0
	if brk * 255.0 > 240.0: brake_total = 40.0
	else: brake_total = brk * 330.0 / 256.0 * (lim_front + lim_rear)
	var brake_f: float = brake_total * p.brake_front
	var brake_r: float = brake_total - brake_f

	# effective steering angle (0x40e05): more lock slowly, less with speed
	var st := steer
	if abs(v_long) < 12.0:
		if brk * 255.0 < 10.0: st = steer * 1.5
	elif brk * 255.0 > 200.0: st = steer * 0.5
	else: st = steer - steer * abs(v_long) / 128.0
	var steer_rad := deg_to_rad(st * 360.0 / 256.0)

	# resistances and what each axle must deliver to stop its contact patch this tick
	var res_lat := _resistance(v_lat, false)
	var res_long := _resistance(v_long, true)
	var fs: float = p.front_share
	var yaw_rad := deg_to_rad(yaw * YAW_UNIT)
	var a: float = p.wheelbase * (1.0 - fs)     # CG to front axle
	var b: float = p.wheelbase * fs             # CG to rear axle
	var lat_f := -(v_lat + a * yaw_rad) * TICK * fs - res_lat / 2.0
	var lat_r := -(v_lat - b * yaw_rad) * TICK * (1.0 - fs) - res_lat / 2.0
	var lon_f := -v_long * TICK * fs - res_long / 2.0
	var lon_r := -v_long * TICK * (1.0 - fs) - res_long / 2.0
	var drive_f: float = drive * p.front_drive
	var drive_r: float = drive - drive_f

	var ff := _axle(lat_f, lon_f, drive_f, brake_f, lim_front, steer_rad, true)
	var fr := _axle(lat_r, lon_r, drive_r, brake_r, lim_rear, 0.0, false)

	var ax := ff.x + fr.x
	var ay := ff.y + fr.y
	# braking limits (0x40ed4) and total lateral limit lat_max (0x40f52)
	var bmax: float = _mode("brake_max_low") if abs(v_long) < 26.8 else max(_mode("brake_max_high"), _mode("brake_max_low"))
	if ax * signf(v_long) < 0.0: ax = clamp(ax, -bmax, bmax)
	var lat_cap: float = max(p.lat_max + grip_bonus, 0.0)   # the bonus of the previous tick
	ay = clamp(ay, -lat_cap, lat_cap)
	accel_long = ax
	_update_limits(ax)       # grip of the next tick (0x40f80)
	if track != null: _track_bonus()

	# integrate (0x41034): below 0.3 m/s the forces act without resistance
	if speed < 0.3:
		v_lat += ay * dt; v_long += ax * dt
		if drive == 0.0: v_lat = 0.0; v_long = 0.0
	else:
		v_lat += (res_lat + ay) * dt
		v_long += (res_long + ax) * dt
		if abs(v_long) < 10.0 and (gear == -1 or pedal == 0.0):   # 0x410ee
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
## SIMPLIFIED: no crash/spin branch (0x3ff76), no body shake (+0x429), no sound.
func _wall(side: int, pen: float, fence: int, h: float) -> void:
	wall_side = side; wall_hits += 1
	pos += Vector2(cos(h), -sin(h)) * (pen * side)        # right of the road is (-cos h, sin h)
	var dir := Vector2(sin(h), cos(h)); var lft := Vector2(cos(h), -sin(h))
	var al := vel.dot(dir); var ac := vel.dot(lft)
	var m: float = abs(ac)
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
