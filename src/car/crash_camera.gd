## The game's camera mode logic around a crash, and the camera modes it brings with it that main.gd's own views
## do not have. Static reading of the EXE (toolkit/docs/EXE.md "Camera" and "Crash camera"), not compared in the
## game; the attitude check 0x14de8 is emulated (verify/emu/crash_cam.py).
##
## Game:
## - Attitude 0x14de8(car): ok while the car's heading (+0x10) is within ±0x1e0000 (30/256 turn, 42.2°, both
##   limits excluded) of the orientation of its node (node +0x18 << 10, wrapped once by a full turn) and |roll|
##   (+0x14) and |pitch| (+0x0c) are at most 0x240000 (36/256 turn, 50.6°). So also facing the wrong way.
## - Timer [0x65c98]: 0 at the race init (0x635c8); every crash tick sets it to 60 (0x1d7db, car mode 4); the end
##   of the crash clears it (drive on 0x1cfa7, put back on the road 0x1da5d).
## - Once per world step (0x6324c from 0x51f05, before the camera update 0x136b0 at 0x51f0f): the timer counts
##   down; if the current mode (+0) differs from the next mode (+4), or is 0 ... 3 or 10: a bad attitude sets the
##   timer to 60 and switches modes 0 ... 3, 10, 11 to mode 13; a good one, with the modes differing and the timer
##   at 0, switches back: next 0 -> mode 10, next 1 -> mode 11, else the next mode itself.
## - The switch 0x14b00 turns a switch to 0 ... 3, 10, 11 with a bad attitude into mode 13 (camera heading = the
##   node's orientation); copies the table offset as the current one only for modes with +0x3c = 0 (mode 0), so
##   the other modes ease from the camera's current offset; mode 2's start offset (+0x48 with +0x54) only from a
##   mode <= 3 and with the timer at 0 (0x14c10); then one camera update at once (0x14c6a).
## - View key 0x1494c: next = the mode table's +0x24 of the current mode (own car in a race: 0 -> 1 -> 2 -> 3 ->
##   10 -> 0, 13 -> 10); a next mode 0 ... 3, 10 or 11 is refused while the timer runs (0x14aa9: +4 restored).
## - Mode 13 (table 0xe80f0 + 13 × 0x58): view object 1 (fov 96), offset (0, 2.8, -10), type 4, easing shift 4,
##   look-ahead 12 m. Per update (0x136b0): offset += (offset - current) >> 4, heading += (road heading -
##   heading) >> 4 (road direction from node seg - 12 to seg + 12, blended by the progress in the segment,
##   0x13968); pitch towards the point 12 m ahead of the car along that direction at the car's height, seen from
##   the camera's position of the last update (0x13a67 ... 0x13af4); the offset is turned by that pitch and the
##   heading (only mode 13 turns it by the pitch, 0x13d92); slope term (0x13dbe); at most 6 m above the road
##   while the car is in the crash mode (0x13e9a, car +0x88 = the car itself, 0x50ae6, +0x512 = 4); walls. View:
##   heading, that pitch, roll 0. No sideways shift (only types 1 and 2). It never ends by itself.
## - Modes 10 / 11: type 3 (as the chase views: offset turned by the car's pitch and roll and the camera heading,
##   pitch × 1.25, roll), offset (-0.4, 0.9 (mode 10: PBS 0x36c, 0x147c4), 0) eased >> 4, heading eased >> 4
##   towards the car's; done when the offset z >= -3.5 m (+0x44): mode 0 / 1 (+0x40).
## - Modes 2 / 3 ease their offset >> 3 towards the table's after a mode change (0x13630).
##
## Reloaded: mode = the game's +0, next = +4 (main.gd's view selection 0 ... 3; the old Reloaded camera, 4, is
## outside this logic). Updated once per physics tick (CarModel.ticked) like the game's world step; drawn
## interpolated between the last two updates (offset, heading, pitch) on the interpolated car. Without a dashboard
## export (`has_cockpit` false) the view key and the return from mode 13 go straight to 0 (drawn as 3), not
## through 10.
## Classic camera (`classic`, Reloaded option, default off): on = the game's attitude check 0x14de8 decides (a spin
## or driving the wrong way also switches to mode 13 and holds it for 60 ticks); off = only the crash mode itself
## counts as a bad attitude, so mode 13 lasts exactly as long as the crash, and the timer (view key gate) runs only
## then. The easing of 2 / 3 and the move back through 10 / 11 are the same in both.
## APPROX: on the first update of mode 13 the camera position and heading of the previous view are the drawn ones
## of the last frame (main.gd keeps `pos`, `heading` and `seg` in step for the views it draws); float easing
## instead of the >> steps; the view key uses the race column +0x24 always.
class_name CrashCamera
extends RefCounted

const ROAD := 13                 # road camera of the crash
const SEAT := 10                 # move back into the driver's seat, then mode 0
const SEAT_CENTRE := 11          # the same, then mode 1
const TIMER := 60                # [0x65c98] while the attitude is bad and while the car crashes
const HEADING_LIMIT := 0x1e0000  # 0x14e33: ±30/256 turn, excluded
const TILT_LIMIT := 0x240000     # 0x14e52 / 0x14e69: |roll|, |pitch| <= 36/256 turn
const CLAMP_UP := 6.0            # 0x13eaa: at most 6 m above the road in the crash mode
const ROAD_SPAN := 12            # 0x13968: nodes seg - 12 ... seg + 12
const ROAD_LOOK := 12.0          # mode 13 +0x14
const SEAT_END_Z := -3.5         # modes 10 / 11 +0x44
## Table offsets in Reloaded axes (x left = the game's x negated, y up, z forward).
const OFFSET := {0: Vector3(0.4, 0.9, 0.0), 1: Vector3(0.0, 0.9, 0.0), 2: Vector3(0.0, 1.7, -4.0),
	3: Vector3(0.0, 2.8, -6.2), 10: Vector3(0.4, 0.9, 0.0), 11: Vector3(0.4, 0.9, 0.0), 13: Vector3(0.0, 2.8, -10.0)}
const SHIFT := {2: 3, 3: 3, 10: 4, 11: 4, 13: 4}   # +0x2c
const START_2 := Vector3(0.0, 1.3, -2.7)           # mode 2 +0x48 (+0x54 = 1)
const KEY_NEXT := {0: 1, 1: 2, 2: 3, 3: 10, 10: 0, 11: 0, 13: 10}   # +0x24: the view key, own car in a race

var timer := 0                   # [0x65c98]
var mode := 3                    # camera +0x00
var next := 3                    # camera +0x04
var off := Vector3.ZERO          # +0x6c, current offset
var heading := 0.0               # +0x78, Reloaded radians (main.gd keeps it in step for modes 0 ... 3)
var look := 0.0                  # mode 13: view pitch, positive = looking down (the game's [esp+0x4c])
var pos := Vector3.ZERO          # +0x1c, camera position of the last update (main.gd: the drawn one in 0 ... 3)
var seg := 0                     # +0x38, the camera's own segment
var eye_y := 0.9                 # PBS 0x36c: offset y of modes 0 and 10 (0x147be / 0x147c4)
var has_cockpit := true          # Reloaded: false without a dashboard export (mode 0 drawn as 3): no mode 10
var prev_off := Vector3.ZERO
var prev_heading := 0.0
var prev_look := 0.0
var classic := false            # Reloaded: true = the game's attitude check, false = only the crash mode switches
var road_switches := 0           # switches to mode 13 since the reset (checks)
var _crash_ticks := false        # the car was in the crash mode after the last tick: this tick ran 0x1cfe0
var _entered := false

## The attitude check 0x14de8 in the game's units: heading and node orientation 2^24 per turn (car +0x10, node
## +0x18 << 10), pitch and roll 16.16 of 1/256 turn (car +0x0c, +0x14). True = attitude ok.
static func attitude_ok(heading_g: int, node_g: int, pitch_g: int, roll_g: int) -> bool:
	var d := heading_g - node_g
	if d > 0x800000: d -= 0x1000000
	elif d < -0x800000: d += 0x1000000
	if d >= HEADING_LIMIT or d <= -HEADING_LIMIT: return false
	return absi(roll_g) <= TILT_LIMIT and absi(pitch_g) <= TILT_LIMIT

## 0x14de8 for a Reloaded car on its road (true without a road: the test ground has no node table).
static func car_ok(car: CarModel, road: TrackRoad) -> bool:
	if road == null: return true
	var hg := posmod(roundi(-car.heading / TAU * 16777216.0), 0x1000000)
	var ng := posmod(roundi(-road.heading[road.node(car.segment)] / TAU * 16384.0) << 10, 0x1000000)
	return attitude_ok(hg, ng, roundi(car.pitch_g * 65536.0), roundi(car.roll_g * 65536.0))

## The car's position of the last tick (what the camera is placed against; body.position at k = 1).
static func car_origin(car: CarModel) -> Vector3:
	if car.crashed: return car.crash_pos
	return Vector3(car.pos.x, car.height, car.pos.y)

## Road direction around segment `s` (0x13968 ... 0x13a45): node s - 12 to s + 12, blended with the next
## segment's by the progress of `p` in the segment.
static func road_heading(road: TrackRoad, s: int, p: Vector2) -> float:
	var a := road.pos[road.node(s + ROAD_SPAN)] - road.pos[road.node(s - ROAD_SPAN)]
	var b := road.pos[road.node(s + 1 + ROAD_SPAN)] - road.pos[road.node(s + 1 - ROAD_SPAN)]
	var n0 := road.node(s); var n1 := road.node(s + 1)
	var len := maxf(Vector2(road.pos[n1].x - road.pos[n0].x, road.pos[n1].z - road.pos[n0].z).length(), 0.01)
	var d := a.lerp(b, clampf(road.along(s, p) / len, 0.0, 1.0))
	if Vector2(d.x, d.z).length_squared() < 1e-6: return road.heading[n0]
	return atan2(d.x, d.z)

## Slope term of the camera update (0x13dbe): the lift per metre of offset z, 0.5 × sin(k × slope) with the
## slope of the car's node and the next one blended by the drawn car's progress in the segment, k = 1.5 downhill,
## 0.75 uphill (Reloaded: progress of the drawn position, back to the previous segment while it is still before
## this one's node).
static func slope_lift(car: CarModel, road: TrackRoad) -> float:
	var rp := car.render_pos()
	var sg := car.segment
	if road.along(sg, rp) < 0.0 and (road.closed or sg > 0): sg -= 1
	var n0 := road.node(sg); var n1 := road.node(sg + 1)
	var len := maxf(Vector2(road.pos[n1].x - road.pos[n0].x, road.pos[n1].z - road.pos[n0].z).length(), 0.01)
	var f := clampf(road.along(sg, rp) / len, 0.0, 1.0)
	var sl := lerpf(road.slope[n0], road.slope[n1], f)
	return 0.5 * sin(sl * (0.75 if sl > 0.0 else 1.5))

## Mode 13 before the height clamp and the walls: the offset turned by the view pitch `a` (positive = down) and
## the heading, the slope term; the view along heading and pitch, roll 0. `pan` (Reloaded camera pan) turns
## offset and view about the vertical through the car, as in the chase views.
static func road_pose(car: CarModel, road: TrackRoad, origin: Vector3, o: Vector3, h: float, a: float,
		pan: float) -> Transform3D:
	var frame := Basis(Vector3.UP, h) * Basis(Vector3.RIGHT, a) * Basis(Vector3.UP, pan)
	var p := origin + frame * o
	if road != null: p.y += slope_lift(car, road) * o.z * cos(pan)
	return Transform3D(frame * Basis(Vector3.UP, PI), p)

## 0x13e9a: in the crash mode the camera stays at most 6 m above the road plane of its segment (0x14c9c).
static func clamp_height(car: CarModel, road: TrackRoad, s: int, p: Vector3) -> Vector3:
	if road != null and car.crashed: p.y = minf(p.y, road.height(s, Vector2(p.x, p.z)) + CLAMP_UP)
	return p

## Walls (0x13eb7 ... 0x14067): the camera's own segment `s` (to the car's when more than 16 apart, then tracked,
## 0x4f534) and its offset across the road clamped to the barrier distances of that node. Returns [segment, p].
static func walls(road: TrackRoad, car_seg: int, s: int, p: Vector3) -> Array:
	if road == null: return [s, p]
	var d := car_seg - s
	if road.closed: d = posmod(d + (road.count >> 1), road.count) - (road.count >> 1)
	if absi(d) > 16: s = car_seg
	s = road.track_segment(s, Vector2(p.x, p.z))
	var nc := road.node(s)
	var lat := road.lateral(s, Vector2(p.x, p.z))
	var cl := clampf(lat, -road.barrier_l[nc], road.barrier_r[nc])
	if cl != lat:
		var h := road.heading[nc]
		p.x += -cos(h) * (cl - lat); p.z += sin(h) * (cl - lat)
	return [s, p]

## Race init (0x635c8: timer 0) and Reloaded's resets: the view `sel` (0 ... 3) as mode and next mode.
func reset(car: CarModel, sel: int) -> void:
	timer = 0; mode = sel; next = sel; road_switches = 0; _crash_ticks = false; _entered = false
	off = _target(sel); prev_off = off
	heading = car.heading; prev_heading = heading; look = 0.0; prev_look = 0.0
	pos = car_origin(car); seg = car.segment

## The view selection the next mode stands for (main.gd's 0 ... 3).
func selection() -> int:
	if next == SEAT: return 0
	if next == SEAT_CENTRE: return 1
	return next

## The view key (0x1494c, race column +0x24). False = refused while the timer runs (0x14aa9).
func view_key(car: CarModel, road: TrackRoad) -> bool:
	var n: int = KEY_NEXT.get(mode, 0)
	if n == SEAT and not has_cockpit: n = 0          # Reloaded: no dashboard export, mode 0 is drawn as 3
	if (n <= 3 or n == SEAT or n == SEAT_CENTRE) and timer != 0: return false
	next = n; _switch(car, road, n)
	return true

## Reloaded's view list: `m` becomes the next mode; switched to at once unless the timer runs.
func choose(car: CarModel, road: TrackRoad, m: int) -> void:
	next = m
	if timer == 0: _switch(car, road, m)

## The attitude the switches use: the game's 0x14de8 with `classic`, else only "not in the crash mode".
func _ok(car: CarModel, road: TrackRoad) -> bool:
	return car_ok(car, road) if classic else not car.crashed

## One world step after the car's tick: the timer of the crash mode, 0x6324c, the camera update 0x136b0.
func tick(car: CarModel, road: TrackRoad) -> void:
	prev_off = off; prev_heading = heading; prev_look = look
	if _crash_ticks: timer = TIMER                      # 0x1d7db, every tick of the crash mode
	if car.crash_end != 0: timer = 0                    # 0x1cfa7 / 0x1da5d
	_crash_ticks = car.crashed
	if timer > 0: timer -= 1
	if mode != next or mode <= 3 or mode == SEAT:
		if not _ok(car, road):
			timer = TIMER
			if mode <= 3 or mode == SEAT or mode == SEAT_CENTRE: _switch(car, road, ROAD)
		elif mode != next and timer == 0:
			_switch(car, road, SEAT if next == 0 and has_cockpit else (SEAT_CENTRE if next == 1 else next))
	_update(car, road)
	if _entered:                                        # no interpolation from the previous view's pitch
		prev_look = look; _entered = false

## 0x14b00.
func _switch(car: CarModel, road: TrackRoad, m: int) -> void:
	var ok := _ok(car, road)
	if (m <= 3 or m == SEAT or m == SEAT_CENTRE) and not ok:
		m = ROAD
		if road != null: heading = road.heading[road.node(car.segment)]
	var old := mode
	mode = m
	if m <= 1: off = _target(m)                         # +0x3c = 0 (mode 0); mode 1 copies it every update
	if m == 2 and m != old and timer == 0 and ok and old <= 3: off = START_2
	if m == ROAD and old != ROAD:
		road_switches += 1; _entered = true
	_update(car, road)

func _target(m: int) -> Vector3:
	var t: Vector3 = OFFSET.get(m, OFFSET[3])
	if m == 0 or m == SEAT: t.y = eye_y
	return t

## 0x136b0 for what main.gd does not draw itself: the offset easing of 2 / 3, modes 10 / 11 and 13.
func _update(car: CarModel, road: TrackRoad) -> void:
	if mode <= 1:
		off = _target(mode); heading = car.heading; return     # 0x1386e / 0x13871
	var t := _target(mode)
	var k := 1.0 / float(1 << int(SHIFT.get(mode, 3)))
	if mode == 2 or mode == 3:                          # the heading is eased per frame in main.gd
		off += (t - off) * k
		if off.distance_to(t) < 1e-4: off = t
		return
	if mode == SEAT or mode == SEAT_CENTRE:
		off += (t - off) * k
		heading += wrapf(car.heading - heading, -PI, PI) * k
		if off.z >= SEAT_END_Z:                         # 0x13cfe: done, mode +0x40 (0x13d1c ... 0x13d4c)
			off = t; heading = car.heading
			next = 0 if mode == SEAT else 1
			_switch(car, road, next)
		return
	# mode 13
	var origin := car_origin(car)
	if road != null:
		var d := car.segment - seg
		if road.closed: d = posmod(d + (road.count >> 1), road.count) - (road.count >> 1)
		if absi(d) > 16: seg = car.segment; pos = origin       # 0x13930: also the position
	var rh := road_heading(road, car.segment, car.pos) if road != null else car.heading
	var lp := origin + Vector3(sin(rh), 0.0, cos(rh)) * ROAD_LOOK
	look = atan2(pos.y - lp.y, maxf(Vector2(lp.x - pos.x, lp.z - pos.z).length(), 0.01))
	off += (t - off) * k
	heading += wrapf(rh - heading, -PI, PI) * k
	var p := road_pose(car, road, origin, off, heading, look, 0.0).origin
	p = clamp_height(car, road, seg, p)
	var w := walls(road, car.segment, seg, p)
	seg = w[0]; pos = w[1]

## Mode 13 for drawing: offset, heading and pitch between the last two updates, on the drawn car at `origin`.
func road_draw(car: CarModel, road: TrackRoad, origin: Vector3, pan: float) -> Transform3D:
	var k := car.render_k()
	return road_pose(car, road, origin, prev_off.lerp(off, k), lerp_angle(prev_heading, heading, k),
		lerpf(prev_look, look, k), pan)

## Offset and heading between the last two updates (modes 2, 3, 10, 11).
func draw_off(car: CarModel) -> Vector3:
	return prev_off.lerp(off, car.render_k())

func draw_heading(car: CarModel) -> float:
	return lerp_angle(prev_heading, heading, car.render_k())
