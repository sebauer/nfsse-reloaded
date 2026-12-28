extends SceneTree
# Car-to-car collisions (car_collision.gd): two Vipers, CarCollision.step after both ticks as main.gd does it.
# Scripted cases (driver inputs, N, no throttle; flat ground unless noted):
#   rear_offset  A hits B's rear at REAR_HARD m/s closing speed (both coasting), 1.4 m to the side: a hard hit still
#                spins B (more than SPIN_MIN degrees; the face contact's yaw gain is the full one from END_V_HI on).
#                Until 2026-12-09 12 m/s (END_V_HI was 10; with 7.5 ... 15 the 12 m/s hit turns B 17 deg, by design)
#   rear_centre  a hit at 12 m/s centred: B turns by less than CENTRE_MAX degrees
#   side         side by side at 25 m/s, both steering into the other for SIDE_TIME s: in contact, the penetration
#                stays below PEN_MAX and does not grow (last second <= first full second + PEN_GROW), the lateral
#                speed swings by at most VLAT_PP m/s peak to peak over the last 3 s
#   head_on      AL1 straight (node 208), 30 m/s each against each other: both cars go into the crash mode
#   airborne     A 3 m above B, same place and speed: no contact (control: the same on the ground touches)
#   hitter       the car that runs into another with its front pays (owner 2026-12-10): centred from behind at 8 m/s
#                closing the hitter loses HIT_LOSS x (closing - HIT_V) more than the hit car gains, at 3 m/s nothing
#                extra; the hit car gets the impulse only (j / m) in both; a car rolling backwards into a standing
#                car's front: no extra loss for either; 8 m/s into a standing car (owner 2026-12-10: there the crash
#                punishes, HIT_SLOW_LO / HIT_SLOW_HI): no extra loss and the rear-face yaw gain on the hitter's front
# Steering drivers on AL1 (owner's target 2026-12-08): the AI (AiDriver, strength 0.85, racecraft off: it holds its
# line, lazy line off) and a player-like car P (an AiDriver at 0.93 steering, its pedals holding a target speed, at
# most its own profile). Each run is compared with the same run without collisions ("control"): the change of each
# car's heading against the road (psi) and its slip angle (heading against its course) after the first contact.
#   a  rear bump  in the right-hander at node 1192 ... 1220 (uphill, the AI at its profile, 34 ... 45 m/s), P behind on
#                 the AI's path, REAR_OFF m to the right of it, REAR_DV m/s faster until 0.5 s after the first contact,
#                 then 1 m/s slower: both cars' psi within PSI_MAX of the control, slip below SLIP_MAX, at most
#                 EPISODES_MAX contact episodes (no rocking against each other), no crash
#   b  alongside  the same corner, P beside the AI (left and right) and both steering SIDE_PUSH m into each other (their
#                 references overlap): psi within PSI_MAX, slip below SLIP_MAX, the impulses do not grow (the largest of
#                 the last third of the contact ticks at most the first third's x GROW_MAX + 0.1), no crash
#   c  PIT        on the AL1 straight (node 225, at the AI's profile there), P behind-beside on the right (its nose PIT_BACK m behind the AI's
#                 centre, PIT_GAP m between the sides), its reference PIT_IN m into the AI and PIT_STEER units more
#                 steering into the AI's rear quarter for PIT_TICKS ticks: the AI turns by more than PIT_MIN deg against the control (a push on the side of the
#                 rear may turn the car round)
#   logged       the owner's drive log 2026-12-09 (AL2 node 1386): both cars rebuilt from their logged states one tick
#                before the hit (TSUPRA into the F512TR's rear corner, 6.75 m/s closing, 1.2 m off its axis, in a corner);
#                the player's inputs held as logged then, the F512TR with its controls held (no correction) and with the
#                AI driving: its extra rotation against the same run without collisions stays below LOGGED_MAX deg within
#                3 s (before 2026-12-09: 128 / 86 deg, the log itself about 340)
# Light hits (rear cases, side) must not crash a car; no NaN anywhere. --check: PASS / FAIL with the values;
# --trace: per tick of every steering run with collisions (impulse, normal, contact point, yaw rates, steering, the
# AI's contact / trim / rejoin state).
const SPIN_MIN := 30.0
const REAR_HARD := 15.0
const CENTRE_MAX := 5.0
const LOGGED_MAX := 30.0
const Main := preload("res://src/main.gd")
# the drive log's states at tick 4414 (main.gd drivelog_pstate of the player's TSUPRA, drivelog_ostate of the F512TR)
const LOG_P := [-1768.1767578125, 5709.16650390625, -0.8597546592005545, -31.219709396362305, 27.222135543823242,
	41.41383071328203, 0.7807215627034505, 12.505897028101211, 84.36248319399573, -0.1165746752317146,
	-0.002088251189758383, -5.215551984667739, -1766.875732421875, 5708.02783203125, -0.8725438630514768,
	84.57894897460938, -0.11657242818954483, 0.001305906007655574, 84.34379577636719, 1386.0, 0.0, 1.0, 27.0,
	26.199951171875, 0.0]
const LOG_P_GEAR := 3                # manual gearbox, 4th
const LOG_P_RPM := 5477
const LOG_P_IN := [0.0, 0.0, 1.0]    # throttle, brake, steering key (left) as logged at the hit
const LOG_O := [-1770.494873046875, 5713.57763671875, 5.527548049200568, -22.87616729736328, 25.017845153808594,
	33.88007077665379, 18.95727093145686, 12.80322253704071]
const LOG_O_VLAT := 1.163
const LOG_O_GEAR := 1                # D2
const SIDE_TIME := 5.0
const PEN_MAX := 0.1
const PEN_GROW := 0.02
const VLAT_PP := 1.0
const TICK := 1.0 / 30.0
const REAR_NODE := 1192
const REAR_DV := [1.0, 2.0, 3.0]
const REAR_OFF := [0.0, 0.5, -1.0]
const PSI_MAX := 10.0
const SLIP_MAX := 10.0
const EPISODES_MAX := 3
const SIDE_PUSH := 0.15
const GROW_MAX := 1.5
const PIT_NODE := 225
const PIT_BACK := 1.0
const PIT_GAP := 0.5
const PIT_STEER := 8.0
const PIT_TICKS := 20
const PIT_IN := 0.6
const PIT_MIN := 30.0
const RUN_TICKS := 120

## The player-like car: an AiDriver's steering, pedals holding `vt` (m/s), plus a scripted steering `steer_add` (units).
class PlayerAi extends AiDriver:
	var vt := 0.0
	var steer_add := 0.0
	func inputs() -> Array:
		var i := super.inputs()
		i[0] += steer_add
		var e := vt - car.v_long
		var thr := clampf(0.5 + e, 0.0, 1.0); var brk := clampf(-0.3 * e - 0.15, 0.0, 1.0)
		if brk > 0.0: thr = 0.0
		i[1] = int(thr * 255.0); i[2] = int(brk * 255.0)
		return i

var pbs: Dictionary
var road: TrackRoad
var nan := false
var trace := false

func _init() -> void:
	pbs = JSON.parse_string(FileAccess.get_file_as_string(GamePaths.car_json("DVIPER")))
	road = TrackRoad.load_json(GamePaths.road_json("AL1"))
	trace = OS.get_cmdline_user_args().has("--trace")
	var ok := true
	ok = _rear(1.4, true, REAR_HARD) and ok
	ok = _rear(0.0, false, 12.0) and ok
	ok = _side() and ok
	ok = _head_on() and ok
	ok = _airborne() and ok
	ok = _hitter() and ok
	if road == null:
		print("steering drivers: gamedata/tracks/AL1 missing: FAIL")
		ok = false
	else:
		for dv: float in REAR_DV:
			for off: float in REAR_OFF:
				ok = _drive_case("a", dv, off) and ok
		for side: float in [-1.0, 1.0]:
			ok = _drive_case("b", 0.0, side) and ok
		ok = _drive_case("c", 0.0, 1.0) and ok
	ok = _logged() and ok
	ok = ok and not nan
	if nan: print("NaN in a car state")
	if OS.get_cmdline_user_args().has("--check"):
		print("car_collision: %s (expect hard off-centre rear hit (%.0f m/s) spins > %.0f deg, centred (12 m/s) < %.0f deg, side by side smooth (pen < %.2f m, not growing, v_lat p-p < %.1f m/s), head-on crashes, airborne no contact; steering drivers on AL1: a rear bump 1 ... 3 m/s faster, centred and off-centre: psi < %.0f deg off the control, slip < %.0f deg, <= %d contact episodes; b alongside, both steering into each other: psi < %.0f, slip < %.0f, impulses not growing; c side push on the rear quarter: the AI turns > %.0f deg; the logged AL2 hit: the F512TR's extra rotation < %.0f deg held and with the AI driving; light hits no crash, no NaN)" % [
			"PASS" if ok else "FAIL", REAR_HARD, SPIN_MIN, CENTRE_MAX, PEN_MAX, VLAT_PP, PSI_MAX, SLIP_MAX, EPISODES_MAX, PSI_MAX, SLIP_MAX, PIT_MIN, LOGGED_MAX])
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

## A behind B on the flat, both heading +z, A `dv` m/s faster, `off` m to the side.
func _rear(off: float, spin: bool, dv: float) -> bool:
	var col := CarCollision.new()
	var b := _car(0.0, 0.0, 0.0, 20.0)
	var a := _car(off, -6.0, 0.0, 20.0 + dv)
	var h0 := b.heading; var turn := 0.0; var jmax := 0.0
	for i in int(3.0 / TICK):
		_tick(col, a, b)
		turn = maxf(turn, absf(rad_to_deg(wrapf(b.heading - h0, -PI, PI))))
		for e in col.last_events: jmax = maxf(jmax, e.j)
	var crash := a.crash_count + b.crash_count
	var good := (turn > SPIN_MIN if spin else turn < CENTRE_MAX) and crash == 0 and col.hits > 0
	print("rear hit %.1f m off centre, %.0f m/s closing: B turned %.1f deg (%s), A %.1f deg, max impulse %.2f, contact ticks %d, crashes %d: %s" % [
		off, dv, turn, ("> %.0f" % SPIN_MIN) if spin else ("< %.0f" % CENTRE_MAX), absf(rad_to_deg(a.heading)), jmax, col.contacts, crash,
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
	var road := TrackRoad.load_json(GamePaths.road_json("AL1"))
	if road == null:
		print("head-on: gamedata/tracks/AL1 missing: FAIL")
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

## The hitter's extra speed loss (CarCollision.hitter): see the header.
func _hitter() -> bool:
	var good := true
	for k in 4:
		var dv: float = [8.0, 3.0, -8.0, 8.0][k]
		var stand := k == 3                        # A at dv into the standing B
		var col := CarCollision.new()
		var back := dv < 0.0                       # B rolls backwards into the standing A's front
		var vb0 := 0.0 if stand else (dv if back else 20.0)
		var b := _car(0.0, 0.0, 0.0, vb0)
		var a := _car(0.0, -6.0, 0.0, 0.0 if back else vb0 + dv)
		var fwd := Vector2(0.0, 1.0)
		var g := false; var txt := "no contact"
		for i in int(2.0 / TICK):
			a._tick(0.0, 0.0, 0.0); b._tick(0.0, 0.0, 0.0)
			var va := a.vel.dot(fwd); var vb := b.vel.dot(fwd)
			var pay := CarCollision.hit_scale(a, b); var pa := a.pos
			col.step([a, b])
			if col.last_events.is_empty(): continue
			var e: Dictionary = col.last_events[0]
			var loss := va - a.vel.dot(fwd); var gain := b.vel.dot(fwd) - vb
			var closing: float = -e.vn
			var extra := CarCollision.HIT_LOSS * maxf(closing - CarCollision.HIT_V, 0.0)
			var imp: float = e.j * b.crash.inv_m
			if back or stand: extra = 0.0
			g = absf(loss - gain - extra) < 0.05 + 0.05 * extra and absf(gain - imp) < 0.03 * imp + 0.01 \
				and (extra > 0.5) == (dv == 8.0 and not stand) and float(e.loss_b) == 0.0 and absf(float(e.loss_a) - extra) < 0.05 + 0.05 * extra
			txt = "closing %.2f m/s, the %s car's speed change %.2f, the other's %.2f (impulse / mass %.2f), extra loss %.2f (expected %.2f)" % [
				closing, "standing" if back else "hitting", loss, gain, imp, float(e.loss_a), extra]
			if stand:
				# the hitter's yaw gain at this contact must be the rear-face one (as before the hitter rule)
				var pos: Vector3 = e.pos
				var ga := CarCollision.yaw_gain(a, e.n, Vector2(pos.x, pos.z) - pa, closing, pay)
				var rear := lerpf(CarCollision.YAW_GAIN_END, CarCollision.YAW_GAIN, smoothstep(CarCollision.END_V_LO, CarCollision.END_V_HI, closing))
				g = g and pay == 0.0 and absf(ga - rear) < 1e-4
				txt += ", penalty scale %.2f, its yaw gain %.3f (rear face %.3f)" % [pay, ga, rear]
			break
		good = good and g
		var what := "from behind, %.0f m/s faster" % dv
		if back: what = "a car rolling backwards into a standing car's front"
		elif stand: what = "into a standing car at %.0f m/s" % dv
		print("hitter %s: %s: %s" % [what, txt, "ok" if g else "FAIL"])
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

# --- steering drivers on AL1 ---

func _driver(ai: AiDriver, node: int, lat: float, v0: float, strength: float) -> void:
	var c := CarModel.new()
	c.load_pbs(pbs); c.set_track(road)
	Opponent.grid(c, road, 0.5)
	ai.setup(c, road, strength)
	ai.lazy = false
	ai.start_here()
	c.start_in_gear = true; c.reset(); c.start_in_gear = false
	var s := road.start(node, lat)
	c.heading = s.heading; c.segment = s.segment; c.pos = s.pos
	c.place_on_road()
	c.prev_pos = c.pos; c.prev_heading = c.heading; c.prev_height = c.height
	c.set_speed(v0)
	ai.restart()

## Heading against the road (deg) and slip angle (heading against the course, deg; 0 when slow).
func _psi(c: CarModel) -> float:
	return rad_to_deg(wrapf(c.heading - road.heading[road.node(c.segment)], -PI, PI))

func _slip(c: CarModel) -> float:
	if c.vel.length() < 3.0: return 0.0
	return rad_to_deg(wrapf(atan2(c.vel.x, c.vel.y) - c.heading, -PI, PI))

## One steering run. kind a: rear bump (dv faster, P `off` m right of the AI's path); b: alongside on side `off`
## (-1 left, +1 right), both steering SIDE_PUSH into each other; c: PIT from side `off`. `collide` false: the control.
## Returns per tick psi of P and the AI, and the statistics.
func _drive(kind: String, dv: float, off: float, collide: bool) -> Dictionary:
	var node := PIT_NODE if kind == "c" else REAR_NODE
	var ai := AiDriver.new()
	var p := PlayerAi.new()
	_driver(ai, node, 0.0, 20.0, 0.85)
	var lat_ai := ai.line_off[node]
	var v0 := ai.profile_at(float(node))
	_driver(ai, node, lat_ai, v0, 0.85)
	var w := 2.0 * ai.car.crash.half.x; var l := 2.0 * ai.car.crash.half.z
	var rel := off; var back := 6.5               # P's place: m right of the AI, m behind it
	if kind == "b": rel = off * (w + 0.3); back = 0.0
	elif kind == "c": rel = off * (w + PIT_GAP); back = PIT_BACK + l * 0.5
	_driver(p, node, lat_ai + rel, v0, 0.93)
	var fw := Vector2(sin(ai.car.heading), cos(ai.car.heading))
	p.car.pos = road.start(node, lat_ai + rel).pos - fw * back; p.car.prev_pos = p.car.pos
	p.car.segment = road.nearest_segment(p.car.pos); p.car.place_on_road()
	p.car.power_scale = 2.0                       # so it can close on the AI uphill (its own profile caps it)
	if kind == "b": ai.offset = -off * SIDE_PUSH  # the AI steers towards P as well
	var col := CarCollision.new()
	var r := {psi_p = PackedFloat32Array(), psi_ai = PackedFloat32Array(), slip_p = 0.0, slip_ai = 0.0, first = -1,
		hits = 0, crashes = 0, episodes = 0, js = PackedFloat32Array(), jmax = 0.0}
	var settle := 10
	var gap := 9
	for t in RUN_TICKS:
		var first: int = r.first
		# P's reference follows the AI's lateral place (+ rel) until the first contact, then it holds its course
		if first < 0:
			var want := rel
			if t >= settle and kind == "b": want = off * (w - SIDE_PUSH)
			if t >= settle and kind == "c": want = off * (w - PIT_IN)
			var cur := road.lateral(ai.car.segment, ai.car.pos) + want - AiTactics._line_at(p, p.car_f())
			p.offset = snappedf(cur, 0.05)
		p.vt = ai.car.v_long + (dv if t >= settle else 0.0)
		if kind == "a" and first >= 0 and t > first + 15: p.vt = ai.car.v_long - 1.0
		p.vt = minf(p.vt, p.profile_at(p.car_f() + 1.0))
		p.steer_add = off * PIT_STEER if kind == "c" and t >= settle and t < settle + PIT_TICKS else 0.0
		p.tick()
		ai.tick()
		var ev: Dictionary = {}
		if collide:
			col.step([p.car, ai.car])
			for e: Dictionary in col.last_events:
				ai.contact(e.j_ai); ev = e
		var touch := collide and CarCollision.contact(p.car, ai.car) != null or not ev.is_empty()
		if touch:
			if gap > 3: r.episodes += 1
			gap = 0
		else: gap += 1
		if not ev.is_empty():
			r.hits += 1; r.js.append(ev.j); r.jmax = maxf(r.jmax, ev.j)
			if ev.crash: r.crashes += 1
			if first < 0: r.first = t
		r.psi_p.append(_psi(p.car)); r.psi_ai.append(_psi(ai.car))
		if r.first >= 0:
			r.slip_p = maxf(r.slip_p, absf(_slip(p.car))); r.slip_ai = maxf(r.slip_ai, absf(_slip(ai.car)))
		for c: CarModel in [p.car, ai.car]:
			for f: float in [c.pos.x, c.pos.y, c.vel.x, c.vel.y, c.yaw, c.heading, c.height]:
				if not is_finite(f): nan = true
		if trace and collide and r.first >= 0 and t <= r.first + 60:
			var s := "    t %3d" % t
			if not ev.is_empty():
				var sg := 1.0 if ev.b == ai.car else -1.0          # normal and point in the AI's frame (forward, left)
				var af := Vector2(sin(ai.car.heading), cos(ai.car.heading)); var al := Vector2(cos(ai.car.heading), -sin(ai.car.heading))
				var rp: Vector2 = Vector2(ev.pos.x, ev.pos.z) - ai.car.pos
				s += " j %5.2f jt %5.2f vn %5.2f pen %.3f corr %.3f n %5.2f %5.2f pt %5.2f %5.2f dyaw P %6.1f AI %6.1f |" % [
					ev.j, ev.jt, ev.vn, ev.pen, ev.corr, sg * ev.n.dot(af), sg * ev.n.dot(al), rp.dot(af), rp.dot(al),
					(ev.dyaw_a if ev.a == p.car else ev.dyaw_b) * CarModel.YAW_UNIT, (ev.dyaw_b if ev.b == ai.car else ev.dyaw_a) * CarModel.YAW_UNIT]
			else:
				s += " %-104s |" % ("in contact, no impulse" if touch else "-")
			print(s + " yaw P %6.1f AI %6.1f deg/s, steer P %5.1f AI %5.1f, psi P %6.1f AI %6.1f, AI touch %d rejoin-contact %d trim %6.3f rejoin %5.2f" % [
				p.car.yaw * CarModel.YAW_UNIT, ai.car.yaw * CarModel.YAW_UNIT, p.car.steer, ai.car.steer, _psi(p.car), _psi(ai.car),
				ai._touch, ai._rj_contact, ai.steer_trim, ai.dbg.get("rejoin", 0.0)])
	return r

## A steering case against its control: the largest psi difference of each car after the first contact.
func _drive_case(kind: String, dv: float, off: float) -> bool:
	var ctl := _drive(kind, dv, off, false)
	var r := _drive(kind, dv, off, true)
	var dp := 0.0; var da := 0.0
	if r.first >= 0:
		for t in range(r.first, RUN_TICKS):
			dp = maxf(dp, absf(r.psi_p[t] - ctl.psi_p[t])); da = maxf(da, absf(r.psi_ai[t] - ctl.psi_ai[t]))
	var good: bool = r.hits > 0 and r.crashes == 0
	var what := ""
	if kind == "a":
		good = good and dp < PSI_MAX and da < PSI_MAX and r.slip_p < SLIP_MAX and r.slip_ai < SLIP_MAX and r.episodes <= EPISODES_MAX
		what = "a rear bump %.0f m/s faster, %4.1f m right of the AI's path" % [dv, off]
	elif kind == "b":
		var js: PackedFloat32Array = r.js
		var third := maxi(js.size() / 3, 1)
		var j0 := 0.0; var j1 := 0.0
		for i in third: j0 = maxf(j0, js[i]); j1 = maxf(j1, js[js.size() - 1 - i])
		good = good and dp < PSI_MAX and da < PSI_MAX and r.slip_p < SLIP_MAX and r.slip_ai < SLIP_MAX and j1 <= j0 * GROW_MAX + 0.1
		what = "b alongside on the %s, both steering %.2f m into each other, impulses first / last third %.2f / %.2f" % [
			"left" if off < 0.0 else "right", SIDE_PUSH, j0, j1]
	else:
		good = good and da > PIT_MIN
		what = "c side push on the rear quarter from the %s (> %.0f deg)" % ["left" if off < 0.0 else "right", PIT_MIN]
	print("%s: first contact tick %d, impulses %d (max %.2f), episodes %d, psi vs control P %.1f AI %.1f deg, slip P %.1f AI %.1f deg, crashes %d: %s" % [
		what, r.first, r.hits, r.jmax, r.episodes, dp, da, r.slip_p, r.slip_ai, r.crashes, "ok" if good else "FAIL"])
	return good

# --- the logged hit (owner's drive log, AL2, 2026-12-09) ---

## Both modes of the F512TR (controls held, AI driving), each against its run without collisions.
func _logged() -> bool:
	var road2 := TrackRoad.load_json(GamePaths.road_json("AL2"))
	var miss := road2 == null or not FileAccess.file_exists(GamePaths.car_json("TSUPRA")) or not FileAccess.file_exists(GamePaths.car_json("F512TR"))
	if miss:
		print("logged AL2 hit: gamedata/tracks/AL2 or cars TSUPRA / F512TR missing: FAIL")
		return false
	var good := true
	for ai_mode: bool in [false, true]:
		var w := _log_run(road2, ai_mode, true)
		var c := _log_run(road2, ai_mode, false)
		var rot := 0.0; var rot_p := 0.0
		for t in mini(w.ho.size(), c.ho.size()):
			rot = maxf(rot, absf(rad_to_deg(w.ho[t] - c.ho[t]))); rot_p = maxf(rot_p, absf(rad_to_deg(w.hp[t] - c.hp[t])))
		var g: bool = w.hits > 0 and rot < LOGGED_MAX and w.crashes == 0
		good = good and g
		print("logged AL2 hit (TSUPRA into the F512TR's rear corner, rebuilt from tick 4414), F512TR %s: closing %.2f m/s, impulse %.2f, its yaw rate peak %.0f deg/s, extra rotation within 3 s %.1f deg (< %.0f), the TSUPRA's %.1f deg, F512TR v_long min %.1f m/s, recoveries %d: %s" % [
			"AI driving" if ai_mode else "controls held", -w.vn, w.j, w.yaw, rot, LOGGED_MAX, rot_p, w.vmin, w.rec, "ok" if g else "FAIL"])
	return good

## One run from the logged states: the player's car with its logged inputs held, the F512TR held or driven by the AI.
## Returns the unwrapped headings per tick (ho: the F512TR, hp: the TSUPRA) and the statistics.
func _log_run(road2: TrackRoad, ai_mode: bool, collide: bool) -> Dictionary:
	var p := CarModel.new()
	p.load_pbs(JSON.parse_string(FileAccess.get_file_as_string(GamePaths.car_json("TSUPRA")))); p.set_track(road2)
	p.driver = true; p.reset(); p.set_automatic(false); p.abs_on = true
	Main.drivelog_set_pstate(p, PackedFloat64Array(LOG_P))
	p.gear = LOG_P_GEAR; p.rpm = LOG_P_RPM; p.clutch = true
	p.prev_pos = p.pos; p.prev_heading = p.heading
	var o := AiDriver.new()
	var oc := CarModel.new()
	oc.load_pbs(JSON.parse_string(FileAccess.get_file_as_string(GamePaths.car_json("F512TR")))); oc.set_track(road2)
	Opponent.grid(oc, road2, 0.5)
	o.setup(oc, road2, AiDriver.STRENGTH_DEFAULT); o.lazy = false; o.start_here()
	oc.start_in_gear = true; oc.reset(); oc.start_in_gear = false
	oc.pos = Vector2(LOG_O[0], LOG_O[1]); oc.heading = LOG_O[2]; oc.vel = Vector2(LOG_O[3], LOG_O[4])
	oc.v_long = LOG_O[5]; oc.v_lat = LOG_O_VLAT; oc.yaw = LOG_O[6]; oc.steer = LOG_O[7]
	oc.segment = road2.nearest_segment(oc.pos); oc.place_on_road()
	oc.prev_pos = oc.pos; oc.prev_heading = oc.heading; oc.prev_height = oc.height
	oc.gear = LOG_O_GEAR; oc.selector = 3; oc.clutch = true
	o.restart(); o.launching = false
	var col := CarCollision.new()
	var r := {ho = PackedFloat32Array(), hp = PackedFloat32Array(), hits = 0, crashes = 0, vn = 0.0, j = 0.0, yaw = 0.0,
		vmin = INF, rec = 0}
	var uo := 0.0; var up := 0.0; var po := oc.heading; var pp := p.heading
	var held := []
	for k in 90:
		p._tick(LOG_P_IN[0], LOG_P_IN[1], LOG_P_IN[2], 0)
		# held: the AI's own inputs of the first tick, then kept (no correction)
		if ai_mode or held.is_empty():
			o.tick()
			if held.is_empty(): held = [oc.steer, oc.pedal_pos]
		else: oc.drive_tick(held[0], held[1], 0)
		if collide:
			col.step([p, oc])
			for e: Dictionary in col.last_events:
				if r.hits == 0: r.vn = e.vn; r.j = e.j
				r.hits += 1
				if e.crash: r.crashes += 1
				if ai_mode: o.contact(e.j_ai)
		uo += wrapf(oc.heading - po, -PI, PI); up += wrapf(p.heading - pp, -PI, PI); po = oc.heading; pp = p.heading
		r.ho.append(uo); r.hp.append(up)
		r.yaw = maxf(r.yaw, absf(oc.yaw) * CarModel.YAW_UNIT); r.vmin = minf(r.vmin, oc.v_long)
		for f: float in [p.pos.x, p.pos.y, oc.pos.x, oc.pos.y, oc.yaw, p.yaw]:
			if not is_finite(f): nan = true
	r.rec = o.recoveries
	return r
