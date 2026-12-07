extends SceneTree
# Car-to-car collisions (car_collision.gd): two Vipers, scripted (driver inputs, N, no throttle), CarCollision.step
# after both ticks as main.gd does it. Cases (flat ground unless noted):
#   rear_offset  A hits B's rear at 12 m/s closing speed (both coasting), 1.4 m to the side: B turns by more than SPIN_MIN degrees
#   rear_centre  the same hit centred: B turns by less than CENTRE_MAX degrees
#   side         side by side at 25 m/s, both steering into the other for SIDE_TIME s: in contact, the penetration
#                stays below PEN_MAX and does not grow (last second <= first full second + PEN_GROW), the lateral
#                speed swings by at most VLAT_PP m/s peak to peak over the last 3 s
#   head_on      AL1 straight (node 208), 30 m/s each against each other: both cars go into the crash mode
#   airborne     A 3 m above B, same place and speed: no contact (control: the same on the ground touches)
# Light hits (rear cases, side) must not crash a car; no NaN anywhere. --check: PASS / FAIL with the values.
const SPIN_MIN := 30.0
const CENTRE_MAX := 5.0
const SIDE_TIME := 5.0
const PEN_MAX := 0.1
const PEN_GROW := 0.02
const VLAT_PP := 1.0
const TICK := 1.0 / 30.0

var pbs: Dictionary
var nan := false

func _init() -> void:
	pbs = JSON.parse_string(FileAccess.get_file_as_string("res://cars/DVIPER.json"))
	var ok := true
	ok = _rear(1.4, true) and ok
	ok = _rear(0.0, false) and ok
	ok = _side() and ok
	ok = _head_on() and ok
	ok = _airborne() and ok
	ok = ok and not nan
	if nan: print("NaN in a car state")
	if OS.get_cmdline_user_args().has("--check"):
		print("car_collision: %s (expect off-centre rear hit spins > %.0f deg, centred < %.0f deg, side by side smooth (pen < %.2f m, not growing, v_lat p-p < %.1f m/s), head-on crashes, airborne no contact, light hits no crash, no NaN)" % [
			"PASS" if ok else "FAIL", SPIN_MIN, CENTRE_MAX, PEN_MAX, VLAT_PP])
		quit(0 if ok else 1)
		return
	quit()

func _car(x: float, z: float, h: float, v: float, road: TrackRoad = null) -> CarModel:
	var c := CarModel.new()
	c.load_pbs(pbs)
	if road != null: c.set_track(road)
	c.driver = true; c.ctl_steer = 0.0; c.ctl_throttle = 0; c.ctl_brake = 0
	c.pos = Vector2(x, z); c.heading = h
	if road != null: c.segment = road.nearest_segment(c.pos); c.place_on_road()
	c.set_speed(v)
	c.prev_pos = c.pos; c.prev_heading = c.heading; c.prev_height = c.height
	return c

func _tick(col: CarCollision, a: CarModel, b: CarModel) -> void:
	a._tick(0.0, 0.0, 0.0); b._tick(0.0, 0.0, 0.0)
	col.step([a, b])
	for c in [a, b]:
		var s := [c.pos.x, c.pos.y, c.vel.x, c.vel.y, c.yaw, c.heading, c.height]
		for f: float in s:
			if not is_finite(f): nan = true

## A behind B on the flat, both heading +z, A 12 m/s faster, `off` m to the side.
func _rear(off: float, spin: bool) -> bool:
	var col := CarCollision.new()
	var b := _car(0.0, 0.0, 0.0, 20.0)
	var a := _car(off, -6.0, 0.0, 32.0)
	var h0 := b.heading; var turn := 0.0; var jmax := 0.0
	for i in int(3.0 / TICK):
		_tick(col, a, b)
		turn = maxf(turn, absf(rad_to_deg(wrapf(b.heading - h0, -PI, PI))))
		for e in col.last_events: jmax = maxf(jmax, e.j)
	var crash := a.crash_count + b.crash_count
	var good := (turn > SPIN_MIN if spin else turn < CENTRE_MAX) and crash == 0 and col.hits > 0
	print("rear hit %.1f m off centre, 12 m/s closing: B turned %.1f deg (%s), A %.1f deg, max impulse %.2f, contact ticks %d, crashes %d: %s" % [
		off, turn, ("> %.0f" % SPIN_MIN) if spin else ("< %.0f" % CENTRE_MAX), absf(rad_to_deg(a.heading)), jmax, col.contacts, crash,
		"ok" if good else "FAIL"])
	return good

## Side by side: A left of B (B at -x = A's right), both steer into the other.
func _side() -> bool:
	var col := CarCollision.new()
	var a := _car(0.0, 0.0, 0.0, 25.0)
	var b := _car(-1.93, 0.0, 0.0, 25.0)
	a.ctl_steer = -1.5; b.ctl_steer = 1.5
	var n := int(SIDE_TIME / TICK)
	var pen := PackedFloat32Array(); var vl := PackedFloat32Array(); var touch := 0
	for i in n:
		_tick(col, a, b)
		var c: Variant = CarCollision.contact(a, b)
		pen.append(0.0 if c == null else float(c.pen))
		if c != null: touch += 1
		vl.append(a.v_lat)
	var first := 0.0; var last := 0.0; var pmax := 0.0
	for i in range(30, n):
		pmax = maxf(pmax, pen[i])
		if i < 60: first = maxf(first, pen[i])
		if i >= n - 30: last = maxf(last, pen[i])
	var lo := INF; var hi := -INF
	for i in range(n - 90, n):
		lo = minf(lo, vl[i]); hi = maxf(hi, vl[i])
	var crash := a.crash_count + b.crash_count
	var good := touch > n * 0.8 and pmax < PEN_MAX and last <= first + PEN_GROW and hi - lo < VLAT_PP and crash == 0
	print("side by side %.0f s at 25 m/s, steering into each other: in contact %d / %d ticks, pen max %.3f m (< %.2f), 2nd s %.3f, last s %.3f, A v_lat %.2f .. %.2f m/s (p-p < %.1f), speed A %.1f B %.1f m/s, crashes %d: %s" % [
		SIDE_TIME, touch, n, pmax, PEN_MAX, first, last, lo, hi, VLAT_PP, a.v_long, b.v_long, crash, "ok" if good else "FAIL"])
	return good

## Head-on on the AL1 straight from node 208.
func _head_on() -> bool:
	var road := TrackRoad.load_json("res://tracks/AL1/AL1_road.json")
	if road == null:
		print("head-on: tracks/AL1 missing: FAIL")
		return false
	var s := road.start(208, 0.0)
	var h: float = s.heading
	var fwd := Vector2(sin(h), cos(h))
	var p0: Vector2 = s.pos
	var col := CarCollision.new()
	var a := _car(p0.x, p0.y, h, 30.0, road)
	var p1 := p0 + fwd * 25.0
	var b := _car(p1.x, p1.y, h + PI, 30.0, road)
	var t_hit := -1; var jmax := 0.0
	for i in int(2.0 / TICK):
		_tick(col, a, b)
		for e in col.last_events:
			jmax = maxf(jmax, e.j)
			if e.crash and t_hit < 0: t_hit = i
	var good := a.crashed and b.crashed and col.crashes == 1
	print("head-on AL1 node 208, 30 m/s each: impulse %.1f (crash above %.0f) at tick %d, A crashed %s, B crashed %s: %s" % [
		jmax, CarCollision.CRASH_IMPULSE, t_hit, a.crashed, b.crashed, "ok" if good else "FAIL"])
	return good

## A 3 m above B over the same spot: no contact; the control on the ground touches.
func _airborne() -> bool:
	var res := []
	for hgt in [3.0, 0.0]:
		var col := CarCollision.new()
		var b := _car(0.0, 0.0, 0.0, 20.0)
		var a := _car(0.3, 0.5, 0.0, 20.0)
		a.height = hgt; a.prev_height = hgt
		for i in 10: _tick(col, a, b)
		res.append(col.contacts)
	var good: bool = res[0] == 0 and res[1] > 0
	print("airborne: A 3 m above B: contact ticks %d (expect 0); control on the ground: %d (> 0): %s" % [
		res[0], res[1], "ok" if good else "FAIL"])
	return good
