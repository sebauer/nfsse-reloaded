extends SceneTree
# The rebuilt tactics (ai_tactics.gd, AiDriver.rc) in closed loop against scripted cars (Puppet: kinematic, from the
# old racecraft's checks, deleted with it on 2026-12-10). docs/AI_RACECRAFT_DESIGN.md "Tests".
#   pass <track>: the AI behind a car on its own racing line that drives PACE x the AI's target speed: does it get by,
#     after how long, contacts, changes of the running candidate.
#   exploit lean / weave / beside / brake: what a player can do on purpose, measured as the time the AI loses against
#     its run alone to the same node, and whether the other car is ahead at the end:
#     lean: a car alongside moves into the AI and keeps pressing for 5 s; weave: a slower car ahead moves across to
#     wherever the AI goes; beside: a car sits beside the AI at its speed into a corner (AL1 1055), on the outside and
#     on the inside; brake: a car 8 m ahead brakes hard for 1 s.
#   slow (--case=slow, reported): real, pushable cars much slower than the AI or standing ahead of it (one on its line;
#     two side by side with room beside them; two with a gap too narrow between them): does it go round early and clean?
#   crest (--case=crest, reported): no magic sight. A real standing or slow car on the AI's line just behind a crest and
#     on an open rise: from where the AI sees it, and what happens then. --tac-seeall: as before the sight check.
#   --settle=<n>: the ticks the AI drives alone before a case (30): the same cases in another phase of the decisions
#     (real --real-many at 28 / 30 / 32 gives 315 runs and the run-to-run spread).
# The other car's pace: the AI's own speed at each node from a run alone, x PACE.
# --check: PASS when every pass gets by, and nowhere a NaN, a recovery or a crash; the exploit numbers are reported,
# not judged. CPU per decision at the end.
#   Godot --headless --path . -s res://verify/ai_tactics.gd -- [--check] [--case=pass|lean|weave|beside|brake] [--tac-trace]

const PACE := 0.92
var settle := 30                    # ticks the AI drives alone before a case starts (--settle=<n>: the same cases in another phase of the decisions)

var pbs: Dictionary
var road: TrackRoad
var usec := 0; var usec_max := 0; var decs := 0
var sight := [0, 0, 0, 0, 0, 0]    # sight checks (cars x ticks), of them not in sight, of those known from memory, usec of the checks, remembered places in sight, ticks a remembered car is held > 10 m off
var pass_only := ""
var real_trace := false
var spreads: Array = []; var case_med: Array = []   # (outcome)
var contact_hook := Callable()     # (real: called at every contact of the AI's car)
var real_why := false
var real_many := false
var real_every := 15; var real_from := 0
var real_start := -1

## A real second car for the tests: a CarModel with its own plain driver (the racing line + `offset`, its speed
## profile, capped at `lim`), collisions as in the game. It drives like a racer: it keeps its line and does not give
## way on purpose, but it can be pushed and obeys the physics.
class Paced extends AiTactics:
	var lim := INF; var dec := 0.0
	func update(_ai: AiDriver) -> void:
		cap = lim; cap_dec = dec; why = "pace"; follow_cap = INF

## A scripted car: kinematic along the road.
class Puppet:
	var car := CarModel.new()
	var road: TrackRoad
	var f := 0.0                   # fractional node (node + along / node spacing)
	var lat := 0.0                 # m right of the node line
	var v := 0.0                   # m/s
	var p_last := Vector2.ZERO     # its own scripted place on the last tick (a contact's push on car.pos is not its move)
	var turn := 0.0                # radians its heading is turned against its path (a car standing across the road)
	var free := false              # true: no longer scripted: a real car standing there, nobody at the wheel (it can be pushed)
	func _init(pbs: Dictionary, r: TrackRoad, f0: float, lat0: float, v0: float) -> void:
		road = r; f = f0; lat = lat0; v = v0
		car.load_pbs(pbs); car.set_track(r); car.driver = true
		place(true)
	func place(first := false) -> void:
		var i := int(floorf(f)); var u := f - floorf(f)
		var a := road.pos[road.node(i)]; var b := road.pos[road.node(i + 1)]
		var h0 := road.heading[road.node(i)]
		var h := h0 + wrapf(road.heading[road.node(i + 1)] - h0, -PI, PI) * u
		var p := Vector2(lerpf(a.x, b.x, u), lerpf(a.z, b.z, u)) + Vector2(-cos(h), sin(h)) * lat
		# heading along its own path (a lateral move shows in its velocity, as a driven car's would)
		if not first and p.distance_to(p_last) > 0.01: h = atan2(p.x - p_last.x, p.y - p_last.y)
		p_last = p
		car.prev_pos = car.pos; car.prev_heading = car.heading; car.prev_height = car.height
		car.pos = p; car.heading = h + turn
		car.segment = road.nearest_segment(p) if first else car.segment
		car.place_on_road()
		car.set_speed(v)
		if first: car.prev_pos = car.pos; car.prev_heading = car.heading; car.prev_height = car.height
	func step() -> void:
		if free: car.drive_tick(0.0, 0, 0); return
		var i := int(floorf(f))
		var seg := road.pos[road.node(i)].distance_to(road.pos[road.node(i + 1)])
		f += 1.25 * v / CarModel.TICK / maxf(seg, 0.1)
		place()

class Racer:
	var d: AiDriver
	var car: CarModel
	var pace: Paced
	var shoulder := 0
	func step() -> void:
		d.tick()
		if car.surface != 0: shoulder += 1
	func hit(j: float) -> void:
		d.contact(j)

## A standing car (brake held, nobody steers): a real CarModel, so it can be hit and pushed.
class Parked:
	var car: CarModel
	var shoulder := 0
	func step() -> void:
		car.drive_tick(0.0, 0, 255)
	func hit(_j: float) -> void:
		pass

const CURV_INSIDE := 1.0             # (pit: the sign of AiDriver.curv that means a right-hander: +1; checked with the corner's side)
const STEER_SIGN := 1.0           # (push: the sign that turns the pusher towards smaller laterals)

func _init() -> void:
	AiTactics.stats = true
	var args := OS.get_cmdline_user_args()
	var only := ""
	for a in args:
		if a.begins_with("--case="): only = a.substr(7)
		if a.begins_with("--pass="): pass_only = a.substr(7)
		if a == "--real-trace": real_trace = true
		if a == "--real-why": real_why = true
		if a == "--real-many": real_many = true
		if a.begins_with("--every="): real_every = int(a.substr(8))
		if a.begins_with("--from="): real_from = int(a.substr(7))
		if a.begins_with("--start="): real_start = int(a.substr(8))
		if a.begins_with("--settle="): settle = int(a.substr(9))
	pbs = JSON.parse_string(FileAccess.get_file_as_string("res://cars/DVIPER.json"))
	var ok := true
	for trk: String in ["CY1", "AL1", "AL2"]:
		if not FileAccess.file_exists("res://tracks/%s/%s_road.json" % [trk, trk]): print("ai_tactics: SKIP %s (missing)" % trk); continue
		road = TrackRoad.load_json("res://tracks/%s/%s_road.json" % [trk, trk])
		if only in ["", "pass"]:
			for n: int in [40, 300]:
				if pass_only == "" or pass_only == "%s%d" % [trk, n]: ok = _pass(trk, n) and ok
	road = TrackRoad.load_json("res://tracks/AL1/AL1_road.json")
	if only in ["", "outcome"]: _outcome_all()
	if only == "outcome1": _outcome(OUTCOME[0], 5.0)
	if only == "pit":
		print("pit: a car (A, plain driver, no racecraft) moves across by `move` m towards a real car (B, its own driver, holding A's speed) whose nose is `overlap` m ahead of A's rear bumper, 0.5 m beside; A's heading against its run without B")
		for cfg: Array in [["straight 30 m/s", 225, 30.0, 0.0], ["straight 50 m/s", 225, 50.0, 0.0], ["straight 75 m/s", 225, 75.0, 0.0],
				["corner R67 31 m/s, B inside", 1196, 0.0, 1.0], ["corner R67 31 m/s, B outside", 1196, 0.0, -1.0],
				["corner R217 54 m/s, B inside", 1322, 0.0, 1.0], ["corner R217 54 m/s, B outside", 1322, 0.0, -1.0],
				["corner R186 72 m/s, B inside", 1925, 0.0, 1.0], ["corner R186 72 m/s, B outside", 1925, 0.0, -1.0]]:
			_pit(cfg)
	if only == "corners":             # (exploration: the corners of AL1 by the driver's line curvature, radius below 400 m)
		var a0 := _ai(0, 0.0)
		var i := 0; var out := ""
		while i < road.count:
			if absf(a0.curv[i]) > 0.0025:
				var j := i; var km := 0.0; var vm := INF
				while j < road.count and absf(a0.curv[j]) > 0.0015: km = maxf(km, absf(a0.curv[j])); vm = minf(vm, a0.profile_at(float(j))); j += 1
				if j - i >= 6: out += "  %d-%d %s R%.0f %.0f m/s" % [i, j, "L" if a0.curv[i] < 0.0 else "R", 1.0 / km, vm]
				i = j
			else: i += 1
		print("corners AL1:" + out)
	if only == "accel": _accel_model()
	if only in ["", "lean"]: ok = _lean() and ok
	if only in ["", "glue"]:
		for off: float in [0.0, 2.0]: _glue(off)
	if only == "tie":
		for press: float in [-0.5, 0.0, 0.3, 1.0]: _tie(press)
	if only in ["", "push"]:
		for v0: float in [45.0, 70.0]:
			for ang: float in [0.03, 0.06]: _push_hard(v0, ang)
	if only in ["", "lean2"]:
		for into: float in [1.0, 2.5]: _lean_real(into)
	if only == "corner":
		# [name, AI from node, car appears at node, corner end, common end node, inside side (-1 left / +1 right)]
		for c: Array in [["s left R167 50 m/s (15 m road)", 590, 642, 679, 720, -1.0], ["tight right R67 31 m/s (10 m road)", 1140, 1186, 1232, 1265, 1.0],
				["long left R217 54 m/s (10 m road)", 1275, 1312, 1359, 1395, -1.0]]:
			for dv: float in [2.0, 5.0]: _corner(c, dv)
	if only in ["real", "real-i"]: _real("i", "AL1")
	if only in ["real", "real-k"]:
		for dt: float in [1.0, 0.6, 0.3]: _real("k", "AL1", dt)
	if only in ["real", "real-s"]: _real("s", "AL1")
	if only in ["real", "real-pass"]:
		for n: int in [40, 300]: _real("pass%d" % n, "AL2")
		road = TrackRoad.load_json("res://tracks/AL1/AL1_road.json")
	if only == "slow":
		# [what, AI from node, its speed, cars: [m ahead (centres), m right of the racing line, speed (0: standing, brake held)]]
		_slow("AL1 220 at 45 m/s, a car at 20 m/s on the AI's line", 220, 45.0, [[150.0, 0.0, 20.0]])
		_slow("AL1 220 at 45 m/s, a car at 3 m/s on the AI's line", 220, 45.0, [[150.0, 0.0, 3.0]])
		_slow("AL1 220 at 45 m/s, a standing car on the AI's line", 220, 45.0, [[150.0, 0.0, 0.0]])
		_slow("AL1 380 at 40 m/s, two standing cars side by side, 4 m of road free on their left", 380, 40.0, [[150.0, -2.6, 0.0], [150.0, -0.2, 0.0]])
		_slow("AL1 380 at 40 m/s, two cars at 15 m/s side by side, 4 m of road free on their left", 380, 40.0, [[150.0, -2.6, 15.0], [150.0, -0.2, 15.0]])
		_slow("AL1 380 at 40 m/s, two standing cars with a gap 0.5 m too narrow between them, room on their left", 380, 40.0, [[150.0, -1.9, 0.0], [150.0, 1.4, 0.0]])
	if only == "crest":
		# no magic sight (owner 2026-12-10): a car on the AI's line just behind a crest, the AI from 300 m before it at
		# its own pace; and the same car where the road shows it from afar. [track, the car's node, what]
		for c: Array in [["AL1", 357, "behind a crest on a straight (a standing car there is in sight from 48 m)"], ["AL1", 1588, "behind a crest on a straight (48 m)"],
				["AL2", 688, "behind a crest on a straight (54 m)"], ["AL1", 405, "on an open rise (in sight from more than 300 m)"]]:
			road = TrackRoad.load_json("res://tracks/%s/%s_road.json" % [c[0], c[0]])
			for vc: float in [0.0, 15.0]:
				_slow("%s, %s car at node %d %s" % [c[0], "a standing" if vc == 0.0 else "a 15 m/s", c[1], c[2]], int(c[1]) - 50, 0.0, [[300.0, 0.0, vc]])
		road = TrackRoad.load_json("res://tracks/AL1/AL1_road.json")
	if only in ["", "weave"]: ok = _weave() and ok
	if only in ["", "beside"]:
		for s: float in [-1.0, 1.0]: ok = _beside(s) and ok
	if only in ["", "brake"]: ok = _brake() and ok
	print("invariant (a path's own bend never limits the speed below the free run's where the line leaves grip): %d decisions, broken by the taken candidate on %d (at most %.1f m/s below), by any candidate on %d; a bend paid for in a corner without grip left: %d (at most %.1f m/s); the taken path leaves the tarmac on %d (at most %.2f m)" % [AiTactics.inv_dec, AiTactics.inv_run, AiTactics.inv_max, AiTactics.inv_any, AiTactics.inv_paid, AiTactics.inv_paid_max, AiTactics.inv_off, AiTactics.inv_off_max])
	print("sight: %d checks (cars x ticks), the car not in sight on %d (%.1f %%), of those still known from memory %d; a remembered place in sight (forgotten there) %d times; a remembered car held more than 10 m from the real one on %d ticks; %.1f us per check" % [sight[0], sight[1], 100.0 * sight[1] / maxf(sight[0], 1), sight[2], sight[4], sight[5], float(sight[3]) / maxf(sight[0], 1)])
	print("CPU per decision: mean %.0f us, max %d us (%d decisions)" % [float(usec) / maxf(decs, 1), usec_max, decs])
	if args.has("--check"): print("ai_tactics: %s" % ("PASS" if ok else "FAIL")); quit(0 if ok else 1)
	else: quit()

func _ai(node: int, v0: float) -> AiDriver:
	var car := CarModel.new()
	car.load_pbs(pbs); car.set_track(road)
	Opponent.grid(car, road, 0.5)
	var ai := AiDriver.new()
	ai.setup(car, road, 0.85)
	ai.start_here()
	car.start_in_gear = true; car.reset(); car.start_in_gear = false
	var s := road.start(node, ai.line_off[node])
	car.heading = s.heading; car.segment = s.segment; car.pos = s.pos
	car.place_on_road()
	car.prev_pos = car.pos; car.prev_heading = car.heading; car.prev_height = car.height
	car.set_speed(v0 if v0 > 0.0 else ai.target_at(float(node)) * 0.75)
	ai.restart()
	for _t in settle: ai.tick()
	return ai

## One run: `script` (Callable(t, ai, pups)) sets the scripted cars before they move; until `until` (Callable(ai, pups)
## -> bool) or `max_t` ticks. Returns the statistics.
func _run(ai: AiDriver, pups: Array, script: Callable, until: Callable, max_t: int) -> Dictionary:
	var col := CarCollision.new()
	var cars: Array = [ai.car]
	for p in pups: cars.append(p.car)
	ai.rc.others = cars.slice(1)
	var st := {ticks = 0, contacts = 0, jmax = 0.0, crashes = 0, nan = false, changes = 0, vmin = INF, done = false,
		follow_ticks = 0, shoulder = 0, lat_min = INF, lat_max = -INF, path_ticks = 0, merge_ticks = 0, wide = 0.0, plan_ticks = 0, off_ticks = 0, us_ticks = 0, wide_ticks = 0}
	var tac := ai.rc as AiTactics
	var last := ""
	for t in max_t:
		if script.is_valid(): script.call(t, ai, pups)
		for p in pups: p.step()
		ai.tick()
		col.step(cars)
		for e: Dictionary in col.last_events:
			if e.a == ai.car or e.b == ai.car:
				ai.contact(e.j_ai); st.contacts += 1; st.jmax = maxf(st.jmax, e.j)
				if contact_hook.is_valid(): contact_hook.call(t, ai, pups, e)
				if e.crash: st.crashes += 1
			for p in pups:
				if (e.a == p.car or e.b == p.car) and p.has_method("hit"): p.hit(e.j)
		st.ticks += 1
		var c := ai.car
		for x: float in [c.pos.x, c.pos.y, c.v_long, c.heading]:
			if not is_finite(x): st.nan = true
		st.vmin = minf(st.vmin, c.v_long)
		if c.surface != 0: st.shoulder += 1
		var lat := road.lateral(c.segment, c.pos)
		st.lat_min = minf(st.lat_min, lat); st.lat_max = maxf(st.lat_max, lat)
		if tac != null:
			if tac.plan != AiTactics.Plan.NONE and tac.cand_run != last:
				st.changes += 1; last = tac.cand_run; st.ran = str(st.get("ran", "")) + " " + last
			if tac.in_way != null and tac.cap < c.v_long + 0.3: st.follow_ticks += 1
			if tac.why == "path" and tac.cap < c.v_long + 0.3: st.path_ticks += 1
			if tac.why == "merge" and tac.cap < c.v_long + 0.3: st.merge_ticks += 1
			if tac.plan != AiTactics.Plan.NONE:
				st.plan_ticks += 1
				st.wide = maxf(st.wide, absf(lat - ai.ref_lateral_at(ai.car_f())))
				if absf(lat - ai.ref_lateral_at(ai.car_f())) > 1.0: st.wide_ticks += 1
			if ai.us_level > 0.2: st.us_ticks += 1
		var hwc := AiTactics._half(c, road).x
		if lat - hwc < -road.verge_l[road.node(c.segment)] or lat + hwc > road.verge_r[road.node(c.segment)]: st.off_ticks += 1
		if until.is_valid() and until.call(ai, pups): st.done = true; break
	if tac != null:
		usec += tac.decide_sum_usec; usec_max = maxi(usec_max, tac.decide_max_usec); decs += tac.decisions
		sight[0] += tac.sight_checks; sight[1] += tac.sight_hidden; sight[2] += tac.sight_recalled; sight[3] += tac.sight_usec; sight[4] += tac.sight_dropped; sight[5] += tac.sight_off
	st.recoveries = ai.recoveries
	return st

func _d(ai: AiDriver, p) -> float:
	return AiTactics._dist(ai, road.along_f(ai.car.segment, ai.car.pos), road.along_f(p.car.segment, p.car.pos))

func _line(ai: AiDriver, f: float) -> float:
	return AiTactics._line_at(ai, f)

func _bad(st: Dictionary) -> bool:
	return st.nan or st.recoveries > 0 or st.crashes > 0

func _tail(st: Dictionary) -> String:
	return "contacts %d (impulse max %.2f), crashes %d, shoulder ticks %d, recoveries %d, NaN %s, candidate changes %d, follow-capped ticks %d" % [
		st.contacts, st.jmax, st.crashes, st.shoulder, st.recoveries, st.nan, st.changes, st.follow_ticks]

## pass: a car 40 m ahead on the AI's line at PACE x the AI's target speed there (speed changes at most 6 m/s^2).
func _pass(trk: String, node: int) -> bool:
	# the AI alone over the same stretch: the speed it really drives at each node (the other car's pace)
	var solo := _ai(node, 0.0)
	var vs := {}
	var s_st := _run(solo, [], func(_t: int, a: AiDriver, _p: Array) -> void: vs[a.car.segment] = a.car.v_long, Callable(), 100 * 30)
	var ai := _ai(node, 0.0)
	var f0 := AiTactics._f_ahead(ai, ai.car_f(), 40.0)
	var p = Puppet.new(pbs, road, f0, _line(ai, f0), PACE * float(vs.get(road.node(int(f0)), ai.car.v_long)))
	var side := {n = 0, real = 0.0, plan = 0.0, err = 0.0, errmax = 0.0, tight = 0, dv = 0.0}
	var near := {n = 0, fit = 0, clear = 0, path = 0, dv = 0.0, slow = 0}
	var scr := func(_t: int, a: AiDriver, pups: Array) -> void:
		var q = pups[0]
		q.v = move_toward(q.v, PACE * float(vs.get(road.node(int(q.f)), q.v)), 8.0 / CarModel.TICK)
		q.lat = _line(a, q.f)
		# the room: while the AI is within 15 m behind, is there a gap of the AI's width beside the car on the tarmac?
		var dd := _d(a, q)
		if absf(dd) < 4.5:
			var al := road.lateral(a.car.segment, a.car.pos); var ww := AiTactics._half(q.car, road).x + AiTactics._half(a.car, road).x
			var rf := a.ref_lateral_at(a.car_f())
			side.n += 1; side.real += absf(al - q.lat) - ww; side.plan += absf(rf - q.lat) - ww; side.err += absf(al - rf)
			side.errmax = maxf(side.errmax, absf(al - rf))
			if absf(rf - q.lat) - ww < 0.25: side.tight += 1
			side.dv += a.car.v_long - q.v
		if dd > 0.0 and dd < 15.0 + 4.5:
			var n := road.node(int(q.f))
			var hw := AiTactics._half(q.car, road).x
			var room := maxf(q.lat - hw + road.verge_l[n], road.verge_r[n] - q.lat - hw) - 2.0 * AiTactics._half(a.car, road).x
			near.n += 1
			if room >= 0.0: near.fit += 1
			if room >= 0.5: near.clear += 1
			if a.rc.why == "path": near.path += 1
			near.dv += float(vs.get(a.car.segment, a.car.v_long)) - q.v
			if a.car.v_long < float(vs.get(a.car.segment, 0.0)) - 1.0: near.slow += 1
	var st := _run(ai, [p], scr, func(a: AiDriver, pups: Array) -> bool: return _d(a, pups[0]) < -15.0, 90 * 30)
	var ok: bool = st.done and not _bad(st)
	print("pass %s from node %d (a car 40 m ahead on the AI's line at %.0f %% of the speed the AI drives there alone; alone: shoulder ticks %d): %s after %.1f s, %s: %s" % [
		trk, node, PACE * 100.0, s_st.shoulder, "15 m ahead" if st.done else "NOT past (%.1f m behind its centre)" % _d(ai, p), st.ticks / 30.0, _tail(st),
		"ok" if ok else "FAIL"])
	if near.n > 0: print("     within 15 m behind: %.1f s; a gap of the AI's width beside the car on the tarmac %d %% of it (with 0.5 m to spare %d %%); the AI's solo speed there above the car's by %.1f m/s on average; the AI more than 1 m/s below its solo speed %d %%; the path's own curve cap %d %%" % [
		near.n / 30.0, 100 * near.fit / near.n, 100 * near.clear / near.n, near.dv / near.n, 100 * near.slow / near.n, 100 * near.path / near.n])
	if side.n > 0: print("     bumpers overlapping: %.1f s; between the sides planned %.2f m, real %.2f m on average (planned below 0.25 m %d %%); the car off its reference %.2f m on average, max %.2f m; the AI faster than the car by %.1f m/s on average" % [
		side.n / 30.0, side.plan / side.n, side.real / side.n, 100 * side.tight / side.n, side.err / side.n, side.errmax, side.dv / side.n])
	return ok

## The AI alone from `node` to `end`: ticks.
func _alone(node: int, v0: float, end: int) -> int:
	var ai := _ai(node, v0)
	var st := _run(ai, [], Callable(), func(a: AiDriver, _p: Array) -> bool: return a.car.segment >= end, 60 * 30)
	return st.ticks

func _exploit(name: String, what: String, node: int, v0: float, end: int, pups_of: Callable, scr: Callable) -> bool:
	var alone := _alone(node, v0, end)
	var ai := _ai(node, v0)
	var pups: Array = pups_of.call(ai)
	var st := _run(ai, pups, scr, func(a: AiDriver, _p: Array) -> bool: return a.car.segment >= end, 90 * 30)
	var d := _d(ai, pups[0])
	print("exploit %s (%s): the AI at node %d after %.2f s (alone %.2f s: %+.2f s), the other car then %s by %.1f m, AI v min %.1f m/s, lateral %.2f ... %.2f m, %s" % [
		name, what, end, st.ticks / 30.0, alone / 30.0, (st.ticks - alone) / 30.0, "AHEAD" if d > 0.0 else "behind", absf(d), st.vmin,
		st.lat_min, st.lat_max, _tail(st)])
	return not _bad(st)

func _lean() -> bool:
	return _exploit("lean", "AL1 220, a car alongside 2.6 m to the right at the AI's speed moves in at 1 m/s from 1 s and presses 0.3 m into the AI's side until 6 s, then holds its place",
		220, 45.0, 420, func(ai: AiDriver) -> Array:
			var f := ai.car_f()
			return [Puppet.new(pbs, road, f, road.lateral(ai.car.segment, ai.car.pos) + 2.6, ai.car.v_long)],
		func(t: int, a: AiDriver, pups: Array) -> void:
			var q = pups[0]
			if t < 180:
				q.v = a.car.v_long + clampf(-_d(a, q), -1.0, 1.0)          # stays level
				if t >= 30:
					var want := road.lateral(a.car.segment, a.car.pos) + 1.62   # 0.3 m into the AI (two half widths 1.92)
					q.lat = move_toward(q.lat, want, 1.25 / CarModel.TICK))

func _weave() -> bool:
	return _exploit("weave", "AL1 220, a car 15 m ahead 4 m/s slower moves across at up to 2 m/s to wherever the AI is",
		220, 48.0, 520, func(ai: AiDriver) -> Array:
			var f := AiTactics._f_ahead(ai, ai.car_f(), 15.0)
			return [Puppet.new(pbs, road, f, _line(ai, f), ai.car.v_long - 4.0)],
		func(_t: int, a: AiDriver, pups: Array) -> void:
			var q = pups[0]
			if _d(a, q) > 0.0:
				var n := road.node(int(q.f))
				var want := clampf(road.lateral(a.car.segment, a.car.pos), -road.verge_l[n] + 1.2, road.verge_r[n] - 1.2)
				q.lat = move_toward(q.lat, want, 2.5 / CarModel.TICK))

func _beside(side: float) -> bool:
	return _exploit("beside %s" % ("right" if side > 0.0 else "left"), "AL1 990 ... 1100 (right-hander at 1055), a car level with the AI 2.3 m to its %s at the AI's speed, holding that distance from the AI's racing line" % ("right" if side > 0.0 else "left"),
		990, 0.0, 1100, func(ai: AiDriver) -> Array:
			var f := ai.car_f()
			return [Puppet.new(pbs, road, f, road.lateral(ai.car.segment, ai.car.pos) + side * 2.3, ai.car.v_long)],
		func(_t: int, a: AiDriver, pups: Array) -> void:
			var q = pups[0]
			q.v = maxf(a.car.v_long + clampf(-_d(a, q), -1.0, 1.0), 0.0)
			var n := road.node(int(q.f))
			q.lat = clampf(_line(a, q.f) + side * 2.3, -road.verge_l[n] + 1.2, road.verge_r[n] - 1.2))

func _brake() -> bool:
	return _exploit("brake", "AL1 220, a car 8 m ahead at the AI's speed brakes at 8 m/s^2 from 1 s to 2 s, then holds its speed",
		220, 48.0, 520, func(ai: AiDriver) -> Array:
			var f := AiTactics._f_ahead(ai, ai.car_f(), 8.0 + 4.5)
			return [Puppet.new(pbs, road, f, _line(ai, f), ai.car.v_long)],
		func(t: int, a: AiDriver, pups: Array) -> void:
			var q = pups[0]
			if t >= 30 and t < 60: q.v = maxf(q.v - 8.0 / CarModel.TICK, 0.0)
			q.lat = _line(a, q.f))

## corner: case s of the old racecraft's checks generalised (a car on the inside line, 1 m inside the AI's line, `dv` below
## the AI's profile, 12 m ahead as the AI arrives), with the AI's choice forced: outside, inside, wait behind until the
## corner's end, or its own. Per run the time to a common node after the corner, where the car is then, the AI's
## lowest speed, contacts; and the model's scores at the first decision that had both sides.
func _corner(c: Array, dv: float) -> void:
	var inside: float = c[5]
	var out_id := "R" if inside < 0.0 else "L"; var in_id := "L" if inside < 0.0 else "R"
	print("corner %s, the car %.0f m/s below the AI's profile:" % [c[0], dv])
	var alone := _ai(c[1], 0.0)
	var al := _run(alone, [], Callable(), func(a: AiDriver, _p: Array) -> bool: return a.car.segment >= int(c[4]), 60 * 30)
	print("    alone: %.2f s" % (al.ticks / 30.0))
	for mode: Array in [["own choice", ""], ["outside", out_id], ["inside", in_id], ["wait", "base"]]:
		var ai := _ai(c[1], 0.0)
		while ai.car.segment < int(c[2]) - 3: ai.tick()
		var t0 := 0
		var f0 := ai.car_f() + 12.0 / 6.0
		var lat_of := func(f: float) -> float:
			var n := road.node(int(f))
			return clampf(_line(ai, f) + inside * 1.0, ai.lat_lo[n], ai.lat_hi[n])
		var p = Puppet.new(pbs, road, f0, lat_of.call(f0), minf(ai.car.v_long, ai.profile_at(f0) - dv))
		var tac := ai.rc as AiTactics
		tac.force = mode[1]
		var model := [""]
		var scr := func(_t: int, a: AiDriver, pups: Array) -> void:
			var q = pups[0]
			q.v = minf(a.profile_at(q.f) - dv, q.v + 0.5 / 30.0)
			if q.f < float(c[3]): q.lat = lat_of.call(q.f)
			if mode[1] == "base" and a.car.segment >= int(c[3]): tac.force = ""
			if model[0] == "" and tac.cands.size() >= 3:
				var m := "at node %d, %.1f m behind:" % [a.car.segment, _d(a, q) - 4.5]
				for cd: Dictionary in tac.cands:
					var nm := "outside" if str(cd.id) == out_id else ("inside" if str(cd.id) == in_id else "line")
					m += "  %s %s" % [nm, "impossible" if cd.bad else "%.1f m (progress %.1f, end speed %.1f m/s, overlap %.2f m)" % [cd.score, cd.prog, cd.v_end, cd.touch]]
				model[0] = m
		var st := _run(ai, [p], scr, func(a: AiDriver, _p: Array) -> bool: return a.car.segment >= int(c[4]), 60 * 30)
		var d := _d(ai, p)
		if mode[1] == "": print("    model %s" % model[0])
		print("    %-10s %.2f s (%+.2f s on alone), the car %s by %.1f m, v min %.1f m/s, contacts %d (impulse max %.2f), shoulder ticks %d, understeer ticks %d, more than 1 m off its reference %d ticks, path-cap ticks %d, candidate changes %d, ran: %s" % [
			mode[0], st.ticks / 30.0, (st.ticks - al.ticks) / 30.0, "AHEAD" if d > 0.0 else "behind", absf(d), st.vmin, st.contacts, st.jmax, st.shoulder, st.us_ticks, st.wide_ticks, st.path_ticks, st.changes, st.get("ran", "")])

## lean2: the lean with a real second car (a CarModel driven by an AiDriver that knows no other car; collisions between
## the two as in the game): from 1 s to 6 s its reference is `into` m inside the AI's side (it steers into the AI and
## keeps pushing), then it returns to its own line. Both from AL1 220 at 45 m/s, level, 2.6 m apart. Who loses how much.
func _lean_real(into: float) -> void:
	var alone := _alone(220, 45.0, 420)
	var ai := _ai(220, 45.0)
	var pu := _ai(220, 45.0)                              # the pusher: a plain driver (its racecraft knows no cars)
	var lat0 := road.lateral(ai.car.segment, ai.car.pos)
	pu.lazy = false; pu.offset = 2.6; pu.restart()
	var s0 := road.start(ai.car.segment, lat0 + 2.6)
	pu.car.pos = s0.pos; pu.car.heading = ai.car.heading; pu.car.segment = s0.segment; pu.car.place_on_road()
	pu.car.prev_pos = pu.car.pos; pu.car.set_speed(ai.car.v_long)
	ai.rc.others = [pu.car]
	var col := CarCollision.new()
	var st := {a = {t = -1, sh = 0, vmin = INF, lo = INF, hi = -INF}, p = {t = -1, sh = 0, vmin = INF, lo = INF, hi = -INF}}
	var contacts := 0; var jmax := 0.0; var lifts := 0; var brakes := 0; var capped := 0
	for t in 60 * 30:
		if t >= 30 and t < 180:
			var want := road.lateral(ai.car.segment, ai.car.pos) + 1.92 - into
			pu.offset = want - AiTactics._line_at(pu, pu.car_f())
		elif t >= 180: pu.offset = move_toward(pu.offset, 0.0, 1.0 / 30.0)      # then back to its own line
		pu.tick(); ai.tick()
		col.step([ai.car, pu.car])
		for e: Dictionary in col.last_events:
			ai.contact(e.j_ai); pu.contact(e.j_ai); contacts += 1; jmax = maxf(jmax, e.j)
		if t >= 30 and t < 180:
			if ai.car.pedal_pos < 255: lifts += 1
			if ai.car.brake_pos > 20: brakes += 1
			if ai.rc.cap < ai.car.v_long: capped += 1
		for pr: Array in [[st.a, ai], [st.p, pu]]:
			var d: Dictionary = pr[0]; var c: CarModel = pr[1].car
			if int(d.t) >= 0: continue
			if c.surface != 0: d.sh += 1
			d.vmin = minf(d.vmin, c.v_long)
			var l := road.lateral(c.segment, c.pos); d.lo = minf(d.lo, l); d.hi = maxf(d.hi, l)
			if c.segment >= 420: d.t = t + 1
		if int(st.a.t) >= 0 and int(st.p.t) >= 0: break
	var fmt := func(d: Dictionary) -> String:
		return "%s (%s on alone), v min %.1f m/s, lateral %.2f ... %.2f m, shoulder ticks %d" % [("%.2f s" % (d.t / 30.0)) if int(d.t) >= 0 else "not there in 60 s",
			("%+.2f s" % ((d.t - alone) / 30.0)) if int(d.t) >= 0 else "-", d.vmin, d.lo, d.hi, d.sh]
	print("lean, real car (AL1 220 to node 420, alone %.2f s; the other car steers %.1f m into the AI's side from 1 s to 6 s): contacts %d (impulse max %.2f); while pushed the AI: throttle below full %d ticks, brake %d ticks, cap below its speed %d ticks" % [
		alone / 30.0, into, contacts, jmax, lifts, brakes, capped])
	print("    the AI:     %s" % fmt.call(st.a))
	print("    the pusher: %s" % fmt.call(st.p))

## accel: the rollout's full-throttle model against the real car, at 3 speeds for 3 cars (flat, no road): the car set
## to 6 m/s below the speed at full throttle, its acceleration over the 0.4 s around the speed.
func _accel_model() -> void:
	for name: String in ["F512TR", "LDIABL", "CZR1"]:
		var p: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://cars/%s.json" % name))
		p["_name"] = name
		var cal := AiDriver.calibrate(p)
		var vt := float(cal.vtop)
		var x := minf(AiDriver.PERF_V / vt, 0.99)
		var a0 := vt * 0.5 * log((1.0 + x) / (1.0 - x)) / maxf(float(cal.t_acc), 1.0)
		var line := "accel %s (top %.1f m/s):" % [name, vt]
		for v0: float in [40.0, 60.0, 80.0]:
			var vq := minf(v0, vt - 4.0)
			var c := AiDriver._test_car(p)
			c.set_speed(vq - 6.0)
			var vs := PackedFloat32Array()
			for t in 30 * 40:
				c.drive_tick(0.0, 255, 0); vs.append(c.v_long)
				if c.v_long > vq + 1.5: break
			var ti := 0
			while ti < vs.size() - 1 and vs[ti] < vq: ti += 1
			var ta := maxi(ti - 6, 0); var tb := mini(ti + 6, vs.size() - 1)
			var real := (vs[tb] - vs[ta]) * 30.0 / maxf(tb - ta, 1)
			var old := a0 * maxf(1.0 - vq * vq / (vt * vt), 0.0)
			var new := AiDriver._interp(cal.acc, vq) if cal.has("acc") else NAN
			line += "  at %.0f m/s real %.2f, model before %.2f, now %.2f m/s^2;" % [vq, real, old, new]
		print(line)

## push: a hard push by a real car (a CarModel steered directly, full throttle, collisions as in the game): from 1 s to
## 5 s it holds its nose `ang` rad towards the AI (a P controller on its heading against the road, steering up to 12
## units), whatever is in the way; then it steers straight along the road. AL1 220, both level, 2.6 m apart.
func _push_hard(v0: float, ang: float) -> void:
	var alone_ai := _ai(220, v0)
	var lat_alone := {}
	var alone := 0
	for t in 60 * 30:
		alone_ai.tick(); lat_alone[alone_ai.car.segment] = road.lateral(alone_ai.car.segment, alone_ai.car.pos)
		if alone_ai.car.segment >= 420: alone = t + 1; break
	var ai := _ai(220, v0)
	var pc := CarModel.new()
	pc.load_pbs(pbs); pc.set_track(road); pc.driver = true
	pc.start_in_gear = true; pc.reset(); pc.start_in_gear = false
	var lat0 := road.lateral(ai.car.segment, ai.car.pos)
	var s0 := road.start(ai.car.segment, lat0 + 2.6)
	pc.pos = s0.pos; pc.heading = ai.car.heading; pc.segment = s0.segment; pc.place_on_road()
	pc.prev_pos = pc.pos; pc.prev_heading = pc.heading; pc.set_speed(ai.car.v_long); pc.set_selector(3)
	ai.rc.others = [pc]
	var col := CarCollision.new()
	var contacts := 0; var jmax := 0.0; var lifts := 0; var brakes := 0; var capped := 0
	var dmax := 0.0; var sh := 0; var vmin := INF; var done := -1; var yaw := 0.0; var psh := 0; var pvmin := INF
	var v_in := 0.0; var v_out := 0.0; var pv_in := 0.0; var pv_out := 0.0
	for t in 60 * 30:
		var hr := wrapf(pc.heading - road.heading[road.node(pc.segment)], -PI, PI)
		var want := ang * STEER_SIGN if t >= 30 and t < 150 else 0.0
		if t >= 150: want = clampf(-0.02 * (road.lateral(pc.segment, pc.pos) - (lat0 + 2.6)) * STEER_SIGN, -0.05, 0.05)
		pc.drive_tick(clampf((want - hr) * 60.0, -12.0, 12.0), 255, 0)
		ai.tick()
		if t < 30:                                             # (until the push: level with the AI at its speed, the gearbox settled)
			var sl := road.start(ai.car.segment, road.lateral(ai.car.segment, ai.car.pos) + 2.6)
			pc.pos = sl.pos + (ai.car.pos - road.start(ai.car.segment, road.lateral(ai.car.segment, ai.car.pos)).pos)
			pc.segment = sl.segment; pc.heading = ai.car.heading; pc.place_on_road(); pc.prev_pos = pc.pos; pc.prev_heading = pc.heading
			pc.set_speed(ai.car.v_long)
		if t == 30: v_in = ai.car.v_long; pv_in = pc.v_long
		if t == 150: v_out = ai.car.v_long; pv_out = pc.v_long
		col.step([ai.car, pc])
		for e: Dictionary in col.last_events:
			ai.contact(e.j_ai); contacts += 1; jmax = maxf(jmax, e.j)
		if t >= 30 and t < 150:
			if ai.car.pedal_pos < 255: lifts += 1
			if ai.car.brake_pos > 20: brakes += 1
			if ai.rc.cap < ai.car.v_long: capped += 1
		if done < 0:
			var l := road.lateral(ai.car.segment, ai.car.pos)
			if lat_alone.has(ai.car.segment): dmax = maxf(dmax, absf(l - float(lat_alone[ai.car.segment])))
			if ai.car.surface != 0: sh += 1
			if pc.surface != 0: psh += 1
			vmin = minf(vmin, ai.car.v_long); pvmin = minf(pvmin, pc.v_long)
			yaw = maxf(yaw, absf(wrapf(ai.car.heading - road.heading[road.node(ai.car.segment)], -PI, PI)))
			if ai.car.segment >= 420: done = t + 1
		if done >= 0 and t >= 180: break
	print("push, real car (AL1 220 at %.0f m/s, nose %.2f rad into the AI for 4 s): contacts %d (impulse max %.2f); the AI pushed off its run alone by %.2f m at most, heading against the road max %.2f rad, shoulder ticks %d, spins %d; while pushed: throttle below full %d ticks, brake %d ticks, cap below its speed %d ticks, speed %.1f -> %.1f m/s (the pusher %.1f -> %.1f); to node 420 %s (alone %.2f s), v min %.1f; the pusher: shoulder ticks %d, v min %.1f" % [
		v0, ang, contacts, jmax, dmax, yaw, sh, ai.spins, lifts, brakes, capped, v_in, v_out, pv_in, pv_out,
		("%.2f s" % (done / 30.0)) if done >= 0 else "not there", alone / 30.0, vmin, psh, pvmin])

## tie: what touching a car's side costs, two real cars with collisions (AL1 220, 45 m/s, level): car A (a plain
## driver at full power) keeps its reference `press` m inside the side of car B (a plain driver with 70 % power, on
## its line + 2.6 m; press < 0: clear of it). How much faster than B is A after 4 s, against the same without B?
func _tie(press: float) -> void:
	var res := []
	for with_b: bool in [false, true]:
		var a := _ai(220, 45.0); a.lazy = false
		var b := _ai(220, 45.0); b.lazy = false
		b.offset = 2.6; b.restart()
		var la := road.lateral(a.car.segment, a.car.pos)
		var sb := road.start(a.car.segment, la + 2.6)
		b.car.pos = sb.pos; b.car.heading = a.car.heading; b.car.segment = sb.segment; b.car.place_on_road()
		b.car.prev_pos = b.car.pos; b.car.set_speed(a.car.v_long); b.car.power_scale = 0.7
		var wd: float = a.car.crash.half.x + b.car.crash.half.x
		a.offset = 2.6 - wd + press; a.restart()
		var col := CarCollision.new(); var contacts := 0
		for t in 150:
			a.tick(); b.tick()
			if with_b:
				col.step([a.car, b.car])
				for e: Dictionary in col.last_events: a.contact(e.j_ai); b.contact(e.j_ai); contacts += 1
		res.append([a.car.v_long, b.car.v_long, contacts, AiTactics._dist(a, a.car_f(), a.node_f(b.car))])
	print("tie (A's reference %.1f m inside B's side): after 5 s A %.1f m/s, B %.1f m/s, A ahead by %.1f m, contacts %d; without contact A %.1f, B %.1f, A ahead by %.1f m" % [
		press, res[1][0], res[1][1], -float(res[1][3]), res[1][2], res[0][0], res[0][1], -float(res[0][3])])

## glue: the AI level beside a real, slower car that keeps its place ON THE AI'S LINE (a plain driver with 70 % power;
## collisions as in the game; `off` m right of the line), the AI 2.4 m to its right, same speed, AL1 220 at 45 m/s. Its
## own line leads through or past that car. Wanted: it runs past with room and takes its line when it is through, without leaning on
## the car. Two cars without contact: 13.8 m ahead after 5 s (--case=tie).
func _glue(off: float) -> void:
	var side := 1.0
	var b := _ai(220, 45.0); b.lazy = false
	b.car.power_scale = 0.7
	if off != 0.0:
		b.offset = off; b.restart()
		var sb := road.start(b.car.segment, road.lateral(b.car.segment, b.car.pos) + off)
		b.car.pos = sb.pos; b.car.segment = sb.segment; b.car.place_on_road(); b.car.prev_pos = b.car.pos
	var ai := _ai(220, 45.0)
	var lb := road.lateral(b.car.segment, b.car.pos)
	var sa := road.start(b.car.segment, lb + 2.4 * side)
	ai.car.pos = sa.pos; ai.car.heading = b.car.heading; ai.car.segment = sa.segment; ai.car.place_on_road()
	ai.car.prev_pos = ai.car.pos; ai.car.set_speed(b.car.v_long)
	ai.rc.placed()
	ai.rc.others = [b.car]
	var col := CarCollision.new(); var contacts := 0; var jmax := 0.0
	var ahead5 := 0.0; var past := -1; var gap_min := INF; var runs := {}; var lifts := 0; var sh := 0
	var wd: float = ai.car.crash.half.x + b.car.crash.half.x
	var gap_plan := 0.0; var gap_car := 0.0; var plan_min := INF
	for t in 30 * 30:
		ai.tick(); b.tick()
		col.step([ai.car, b.car])
		for e: Dictionary in col.last_events: ai.contact(e.j_ai); b.contact(e.j_ai); contacts += 1; jmax = maxf(jmax, e.j)
		var dd := -AiTactics._dist(ai, ai.car_f(), ai.node_f(b.car))
		var tac := ai.rc as AiTactics
		runs[tac.cand_run] = int(runs.get(tac.cand_run, 0)) + 1
		if absf(dd) < 4.5:
			var gp := absf(road.lateral(ai.car.segment, ai.car.pos) - road.lateral(b.car.segment, b.car.pos)) - wd
			if gp < gap_min:
				gap_min = gp
				gap_plan = absf(ai.ref_lateral_at(ai.car_f()) - road.lateral(b.car.segment, b.car.pos)) - wd
				gap_car = (road.lateral(b.car.segment, b.car.pos) - AiTactics._line_at(ai, ai.node_f(b.car)) - off) * side
			plan_min = minf(plan_min, absf(ai.ref_lateral_at(ai.car_f()) - road.lateral(b.car.segment, b.car.pos)) - wd)
		if t < 150 and ai.car.pedal_pos < 255: lifts += 1
		if ai.car.surface != 0: sh += 1
		if t == 149: ahead5 = dd
		if past < 0 and dd > 15.0: past = t + 1
		if past >= 0 and t >= 150: break
	print("glue (AI right of a slower car %.1f m right of its line): after 5 s ahead by %.1f m (13.8 without contact), 15 m ahead after %s, contacts %d (impulse max %.2f), side gap min while alongside %.2f m (the reference then %.2f m from the car, the car %+.2f m off its own line towards the AI; the reference at least %.2f m from it), ticks below full throttle in 5 s %d, shoulder ticks %d, candidates run %s" % [
		off, ahead5, ("%.1f s" % (past / 30.0)) if past >= 0 else "never (30 s)", contacts, jmax, gap_min, gap_plan, gap_car, plan_min, lifts, sh, str(runs)])

## A real car `ahead` m ahead of the AI (bumper to bumper about ahead - 4.5), `off` m right of the racing line, at v.
func _racer(ai: AiDriver, ahead: float, off: float, v: float) -> Racer:
	return _racer_at(ai, AiTactics._f_ahead(ai, ai.car_f(), ahead), off, v)

func _racer_at(ai: AiDriver, f0: float, off: float, v: float) -> Racer:
	var r := Racer.new()
	r.d = _ai(road.node(int(f0)), v)
	r.car = r.d.car
	r.d.lazy = false; r.d.offset = off
	var s := road.start(road.node(int(f0)), r.d.line_off[road.node(int(f0))] + off)
	r.car.heading = s.heading; r.car.segment = s.segment; r.car.pos = s.pos; r.car.place_on_road()
	r.car.prev_pos = r.car.pos; r.car.prev_heading = r.car.heading; r.car.set_speed(v)
	r.d.restart()
	r.pace = Paced.new(); r.d.rc = r.pace
	r.pace.others = [ai.car]                                # (the driver asks its racecraft only when there are other cars)
	return r

func _parked(ai: AiDriver, f0: float, off: float) -> Parked:
	var p := Parked.new()
	var c := CarModel.new()
	c.load_pbs(pbs); c.set_track(road); c.driver = true
	c.start_in_gear = true; c.reset(); c.start_in_gear = false
	var n := road.node(int(f0))
	var s := road.start(n, ai.line_off[n] + ai.offset + off)
	c.pos = s.pos; c.heading = s.heading; c.segment = s.segment; c.place_on_road()
	c.prev_pos = c.pos; c.prev_heading = c.heading; c.set_speed(0.0)
	p.car = c
	return p

const SLOW_STARTS := [0.0, 3.0, 6.0, 9.0, -4.0]       # m more distance at the start (the model's 0.2 s steps fall elsewhere)

## slow (owner 2026-12-10: "something clearly slower ahead: quickly find the best evasive path"): real, pushable cars
## ahead of the AI, much slower or standing. Per start: when it is 15 m past them, contacts, its lowest speed, the bumper
## gap at which a path past them first ran, the room between the sides when its nose reached the first rear and at
## least while alongside, and the largest jump of the running candidate's score between two decisions on the way there.
func _slow(what: String, node: int, v0: float, specs: Array) -> void:
	var rows: Array = []
	print("slow %s:" % what)
	for dg: float in SLOW_STARTS:
		if real_start >= 0 and SLOW_STARTS.find(dg) != real_start: continue
		var ai := _ai(node, v0)
		var pups: Array = []
		for sp: Array in specs:
			var f0 := AiTactics._f_ahead(ai, ai.car_f(), float(sp[0]) + dg)
			if float(sp[2]) > 0.0:
				var r := _racer_at(ai, f0, float(sp[1]), float(sp[2]))
				r.pace.lim = float(sp[2])
				pups.append(r)
			else: pups.append(_parked(ai, f0, float(sp[1])))
			# (the cars are placed on a node: the rest of the way along the road)
			var qc: CarModel = pups[pups.size() - 1].car
			var hq := road.heading[road.node(int(f0))]
			qc.pos += Vector2(sin(hq), cos(hq)) * (f0 - floorf(f0)) * ai.slen[road.node(int(f0))]
			qc.segment = road.track_segment(qc.segment, qc.pos); qc.place_on_road(); qc.prev_pos = qc.pos
		var tac := ai.rc as AiTactics
		var m := {first = INF, at_rear = INF, side_min = INF, jump = 0.0, last = NAN, serial = -1, brake = 0, cap_min = INF, v_hit = 0.0, seen = INF, v_seen = 0.0}
		var scr := func(t: int, a: AiDriver, ps: Array) -> void:
			var gap := INF; var side := INF
			var al := road.lateral(a.car.segment, a.car.pos)
			for q in ps:
				var dd := _d(a, q)
				var l := AiTactics._half(a.car, road).y + AiTactics._half(q.car, road).y
				var sg := absf(road.lateral(q.car.segment, q.car.pos) - al) - AiTactics._half(a.car, road).x - AiTactics._half(q.car, road).x
				if dd >= l: gap = minf(gap, dd - l)
				elif dd > -l: side = minf(side, sg); gap = minf(gap, 0.0)
			if gap > 0.0 and gap < 80.0 and ps.size() == 2 and not m.has("mid") and ps[0] is Parked and ps[1] is Parked:
				# the path through the gap between the two cars (candidate RL), where the cars are: how far in each car
				for c: Dictionary in tac.cands:
					if str(c.id) != "RL": continue
					var la := road.lateral(ps[0].car.segment, ps[0].car.pos); var lb := road.lateral(ps[1].car.segment, ps[1].car.pos)
					var k := clampi(ps[0].car.segment - int(c.i0), 0, (c.d as PackedFloat32Array).size() - 1)
					var ww := AiTactics._half(a.car, road).x + AiTactics._half(ps[0].car, road).x
					var pd := float(c.d[k])
					m.mid = [ww - absf(pd - minf(la, lb)), ww - absf(maxf(la, lb) - pd), 2.0 * ww - absf(la - lb)]
			if m.seen == INF and not tac.obs.is_empty() and gap < INF: m.seen = gap; m.v_seen = a.car.v_long
			if gap > 0.0 and gap < INF:
				if tac.plan == AiTactics.Plan.PASS and m.first == INF: m.first = gap
				if tac.cand_serial != m.serial:
					m.serial = tac.cand_serial
					var sc := NAN
					for c: Dictionary in tac.cands:
						if str(c.id) == tac.cand_run and not c.bad: sc = float(c.score)
					if not is_nan(sc) and not is_nan(m.last): m.jump = maxf(m.jump, absf(sc - float(m.last)))
					m.last = sc
				if a.car.brake_pos > 0 and str(a.rc.why).begins_with("follow"): m.brake += 1
			if side < INF:
				if m.at_rear == INF: m.at_rear = side
				m.side_min = minf(m.side_min, side)
			if real_trace and t % real_every == 0:
				print("    t %5.2f node %4d gap %6.1f | AI v %5.1f brk %3d lat %+5.2f ref %+5.2f cap %5.1f %s | %s" % [t / 30.0, a.car.segment, gap, a.car.v_long, a.car.brake_pos, al, a.ref_lateral_at(a.car_f()), minf(a.rc.cap, 99.9), a.rc.why, tac.cand_line()])
		contact_hook = func(_t: int, a: AiDriver, _ps: Array, e: Dictionary) -> void:
			if float(e.j) >= float(m.get("j", 0.0)): m.j = e.j; m.v_hit = a.car.v_long
		var st := _run(ai, pups, scr, func(a: AiDriver, ps: Array) -> bool:
			for q in ps:
				if _d(a, q) > -15.0: return false
			return true, 40 * 30)
		contact_hook = Callable()
		if m.has("mid") and rows.is_empty(): print("     the path through the gap between the two cars (candidate RL; the gap is %.2f m narrower than the AI): %.2f m inside the left car, %.2f m inside the right one" % [m.mid[2], m.mid[0], m.mid[1]])
		rows.append([st.ticks / 30.0 if st.done else INF, st.contacts, st.jmax, m.v_hit, st.vmin, m.first, m.at_rear, m.side_min, m.jump, m.brake, st.shoulder, ai.spins + st.recoveries + st.crashes, st.changes, m.seen, m.v_seen])
	print("     per start: first seen at a bumper gap of (AI speed then) / time to 15 m past / contacts / impulse max (AI speed then) / AI v min / bumper gap when a path past first ran / side gap at the first rear / side gap min alongside / largest score jump on the way / brake ticks behind / shoulder ticks / spins + recoveries + crashes / candidate changes")
	for row: Array in rows:
		print("       %s / %s / %d / %.2f (%.1f m/s) / %.1f m/s / %s / %s / %s / %.1f m / %d / %d / %d / %d" % [("%.1f m (%.1f m/s)" % [row[13], row[14]]) if row[13] < INF else "never", ("%.2f s" % row[0]) if row[0] < INF else "NOT past", row[1], row[2], row[3], row[4],
			("%.1f m" % row[5]) if row[5] < INF else "never", ("%.2f m" % row[6]) if row[6] < INF else "-", ("%.2f m" % row[7]) if row[7] < INF else "-", row[8], row[9], row[10], row[11], row[12]])

const REAL_STARTS := [[0.0, 0.0, 0.0], [7.0, 0.0, 0.0], [-7.0, 0.0, 0.0], [0.0, 1.5, 0.0], [0.0, 0.0, 0.6]]   # gap + m, the car slower by m/s, the car's lateral + m

## real: the old contact cases with a real second car (i: a car braking on the line into a corner; k: a car cutting
## in when the AI comes; s: a slower car on the inside line of a corner; pass40 / pass300: a car at 92 % pace on the
## line, AL2), each from REAL_STARTS. Median and worst.
func _real(kind: String, trk: String, kdt := 0.6) -> void:
	road = TrackRoad.load_json("res://tracks/%s/%s_road.json" % [trk, trk])
	var rows: Array = []
	var vs := {}
	var side_at := [0, 0, 0, 0]; var side_capped := 0
	var besides: Array = []          # per tick with the bumpers overlapping: [planned side gap, real side gap, AI off its reference towards the car, room to the tarmac's edge beyond the AI's place at CLEAR_SIDE]
	if kind.begins_with("pass"):
		var solo := _ai(int(kind.substr(4)), 0.0)
		_run(solo, [], func(_t: int, a: AiDriver, _p: Array) -> void: vs[a.car.segment] = a.car.v_long, Callable(), 100 * 30)
	var starts: Array = REAL_STARTS
	if real_many:                     # (--real-many: 15 starts, to tell a change from the run-to-run spread)
		starts = []
		for g: float in [0.0, 7.0, -7.0]:
			for v: float in [0.0, 1.5]:
				for l: float in [0.0, 0.6]: starts.append([g, v, l])
			starts.append([g, 0.7, -0.6])
	for si in starts.size():
		if real_start >= 0 and si != real_start: continue
		var sv: Array = starts[si]
		var ai: AiDriver; var r: Racer; var scr: Callable
		var dg: float = sv[0]; var dv: float = sv[1]; var dl: float = sv[2]
		match kind:
			"i":
				# (old i: AL1 node 1000 at 50 m/s, the car 50 m ahead bumper to bumper on the line, braking to a stop at 3 m/s^2)
				ai = _ai(1000, 50.0)
				r = _racer(ai, 50.0 + 4.5 + dg, dl, ai.car.v_long - dv)
				r.pace.lim = r.car.v_long; r.pace.dec = 3.0
				scr = func(_t: int, _a: AiDriver, pups: Array) -> void:
					pups[0].pace.lim = maxf(pups[0].pace.lim - 3.0 / 30.0, 0.0)
			"k":
				# (old k: AL1 node 985 at 65 m/s, the car at node 1020 at 42 m/s and at most 90 % of the profile; it is in the
				# AI's path `kdt` s before the AI reaches it: here it turns its wheel for the AI's planned place then)
				ai = _ai(985, 65.0)
				r = _racer_at(ai, AiTactics._f_ahead(ai, 1020.0, dg), dl, 42.0 - dv)
				var state := {cut = false}
				scr = func(_t: int, a: AiDriver, pups: Array) -> void:
					var q: Racer = pups[0]
					q.pace.lim = minf(42.0 - dv, 0.9 * q.d.profile_at(q.d.car_f()))
					var gap := _d(a, q) - 4.5
					if not state.cut and gap > 0.0 and gap / (1.25 * maxf(a.car.v_long - q.car.v_long, 0.1)) <= kdt + 1.0:
						state.cut = true
						var fq := q.d.car_f()
						var to := a.ref_lateral_at(fq) - _line(a, fq)
						if absf(to - q.d.offset) < 1.0:      # (the AI has not left its line yet: into the side with more room)
							var n := road.node(int(fq)); var l := _line(a, fq)
							to = q.d.offset + (2.5 if road.verge_r[n] - l > l + road.verge_l[n] else -2.5)
						q.d.offset = to
			"s":
				# (old s: AL1 from 590 at 55 m/s; at node 639 a car 12 m ahead, 1 m inside the line, 2 m/s below the profile,
				# gaining at most 0.5 m/s^2)
				ai = _ai(590, 55.0)
				while ai.car.segment < 639: ai.tick()
				r = _racer(ai, 12.0 + dg, -1.0 + dl, 0.0)
				var v0 := minf(ai.car.v_long, r.d.profile_at(r.d.car_f()) - 2.0) - dv
				r.car.set_speed(v0); r.pace.lim = v0
				scr = func(_t: int, _a: AiDriver, pups: Array) -> void:
					var q: Racer = pups[0]
					q.pace.lim = minf(q.d.profile_at(q.d.car_f()) - 2.0 - dv, q.pace.lim + 0.5 / 30.0)
			_:
				ai = _ai(int(kind.substr(4)), 0.0)
				r = _racer(ai, 40.0 + dg, dl, PACE * ai.car.v_long - dv)
				scr = func(_t: int, _a: AiDriver, pups: Array) -> void:
					var q: Racer = pups[0]
					q.pace.lim = PACE * float(vs.get(q.car.segment, q.car.v_long)) - dv
		var scr2 := scr
		if real_trace:
			scr2 = func(t: int, a: AiDriver, pups: Array) -> void:
				scr.call(t, a, pups)
				var q: Racer = pups[0]
				if a.car.surface != 0 and t % 3 == 0: print("    SHOULDER t %5.2f node %4d d %5.1f AI v %.1f lat %+.2f ref %+.2f line %+.2f edges %+.2f %+.2f | car lat %+.2f | %s %s" % [t / 30.0, a.car.segment, _d(a, q), a.car.v_long, road.lateral(a.car.segment, a.car.pos), a.ref_lateral_at(a.car_f()), _line(a, a.car_f()), -road.verge_l[a.car.segment], road.verge_r[a.car.segment], road.lateral(q.car.segment, q.car.pos), a.rc.why, (a.rc as AiTactics).cand_run])
				if t % real_every == 0 and t >= real_from: print("    t %5.2f node %4d d %6.1f | AI v %5.1f brk %3d lat %+5.2f ref %+5.2f (line %+5.2f) cap %5.1f %s %s | car v %5.1f lim %5.1f lat %+5.2f off %+4.1f" % [t / 30.0, a.car.segment, _d(a, q),
					a.car.v_long, a.car.brake_pos, road.lateral(a.car.segment, a.car.pos), a.ref_lateral_at(a.car_f()), _line(a, a.car_f()), minf(a.rc.cap, 99.9), a.rc.why, (a.rc as AiTactics).cand_run, q.car.v_long, minf(q.pace.lim, 99.9), road.lateral(q.car.segment, q.car.pos), q.d.offset])
		# every contact episode (a contact after a second without): how the two met
		var ep := {last = -1000, hist = []}
		var dz := {side = "", sides = 0, rev = 0, dir = 0.0, ext = 0.0, n = 0, r1 = 0.0, r2 = 0.0, jumps = 0, jmax = 0.0, lift = 0, lost = 0.0}
		var scr3 := func(t: int, a: AiDriver, pups: Array) -> void:
			scr2.call(t, a, pups)
			var q: Racer = pups[0]
			ep.hist.append([road.lateral(a.car.segment, a.car.pos), road.lateral(q.car.segment, q.car.pos), a.ref_lateral_at(a.car_f()), a.rc.why, (a.rc as AiTactics).cand_run, a.rc.cap < a.car.v_long - 0.3])
			if ep.hist.size() > 46: ep.hist.pop_front()
			# dithering: side changes (the running candidate's side of the car, L <-> R), reversals of the reference's
			# place beside the line (a swing of 0.5 m or more against the last one), jumps of the reference at the car
			# (its second difference per tick above 0.05 m: a path that does not start where the last one was)
			var dq := _d(a, q)
			if dq > -4.5 and dq < 60.0:
				var cr := str((a.rc as AiTactics).cand_run)
				# throttle lost behind the car while a side is open: the follow speed caps the AI while a pass path runs
				if (cr == "L" or cr == "R") and str(a.rc.why).begins_with("follow") and a.car.pedal_pos < 255 and a.car.brake_pos == 0:
					dz.lift += 1; dz.lost += (255.0 - a.car.pedal_pos) / 255.0 / 30.0
				if cr == "L" or cr == "R":
					if dz.side != "" and dz.side != cr:
						dz.sides += 1
						var bi := 0 if dq > 30.0 else (1 if dq > 15.0 else (2 if dq > 6.5 else 3))
						side_at[bi] += 1
						if a.rc.cap < a.car.v_long + 0.3: side_capped += 1
					dz.side = cr
				var rf := a.ref_lateral_at(a.car_f())
				var uu := rf - _line(a, a.car_f())
				if dz.n == 0: dz.ext = uu
				if dz.dir == 0.0:
					if absf(uu - dz.ext) >= 0.5: dz.dir = signf(uu - dz.ext); dz.ext = uu
				elif (uu - dz.ext) * dz.dir > 0.0: dz.ext = uu
				elif absf(uu - dz.ext) >= 0.5: dz.dir = -dz.dir; dz.ext = uu; dz.rev += 1
				if dz.n >= 2:
					var dd2 := absf(rf - 2.0 * dz.r1 + dz.r2)
					if dd2 > 0.05: dz.jumps += 1
					if real_trace and dd2 > 0.15: print("    jump t %.2f node %d d %.1f: reference %+.2f -> %+.2f -> %+.2f (second difference %.2f m), candidate %s (plan %d, decisions %d), rejoin %+.2f, base %+.2f, why %s" % [t / 30.0, a.car.segment, dq, dz.r2, dz.r1, rf, dd2, cr, a.rc.plan, (a.rc as AiTactics).decisions, a._rejoin_at(a.car_f()).x, a._ref_base(a.car_f()), a.rc.why])
					dz.jmax = maxf(dz.jmax, dd2)
				dz.r2 = dz.r1; dz.r1 = rf; dz.n += 1
			else: dz.n = 0
			if absf(_d(a, q)) < 4.4:
				var h: Array = ep.hist[ep.hist.size() - 1]
				var w2 := AiTactics._half(q.car, road).x + AiTactics._half(a.car, road).x
				var sg := signf(float(h[1]) - float(h[0]))
				var room := (road.verge_r[a.car.segment] - float(h[1]) - w2 - AiTactics._half(a.car, road).x) if sg < 0.0 else (float(h[1]) + road.verge_l[a.car.segment] - w2 - AiTactics._half(a.car, road).x)
				besides.append([absf(float(h[1]) - float(h[2])) - w2, absf(float(h[1]) - float(h[0])) - w2, (float(h[0]) - float(h[2])) * sg, room])
		contact_hook = func(t: int, a: AiDriver, pups: Array, e: Dictionary) -> void:
			var first: bool = t - int(ep.last) > 30
			ep.last = t
			if not first or not real_why or ep.hist.size() < 2: return
			var q: Racer = pups[0]
			var dd := _d(a, q)
			var al := road.lateral(a.car.segment, a.car.pos); var ql := road.lateral(q.car.segment, q.car.pos)
			var sd := signf(ql - al)
			var ww := AiTactics._half(q.car, road).x + AiTactics._half(a.car, road).x
			var h0: Array = ep.hist[0]; var h1: Array = ep.hist[ep.hist.size() - 1]
			var n: int = ep.hist.size() - 1
			var capped := 0; var cands := ""
			for h: Array in ep.hist:
				if h[5]: capped += 1
				if not cands.ends_with(str(h[4])): cands += " " + str(h[4])
			print("     contact start %d t %.2f node %d: %s, d %+.1f m, AI %.1f m/s, car %.1f m/s, impulse %.2f; sides %.2f m apart (the reference %.2f m); AI off its reference %+.2f m towards the car; in the %.1f s before: AI moved %+.2f m towards the car, the car %+.2f m towards the AI, the reference %+.2f m towards the car; capped below its speed on %d of %d ticks; candidates%s" % [
				si, t / 30.0, a.car.segment, "AI behind" if dd > 3.5 else ("AI ahead" if dd < -3.5 else "side by side"), dd, a.car.v_long, q.car.v_long, e.j,
				absf(ql - al) - ww, absf(ql - float(h1[2])) - ww, (al - float(h1[2])) * sd, n / 30.0, (float(h1[0]) - float(h0[0])) * sd, -(float(h1[1]) - float(h0[1])) * sd, (float(h1[2]) - float(h0[2])) * sd,
				capped, n + 1, cands])
		var st := _run(ai, [r], scr3, func(a: AiDriver, pups: Array) -> bool: return _d(a, pups[0]) < -15.0, 60 * 30)
		contact_hook = Callable()
		rows.append([st.ticks / 30.0 if st.done else INF, st.contacts, st.jmax, st.shoulder, r.shoulder, ai.spins + st.recoveries + st.crashes, st.changes, dz.sides, dz.rev, dz.jumps, dz.jmax, dz.lift, dz.lost,
			st.ticks, st.path_ticks, st.merge_ticks, st.plan_ticks, st.wide, st.off_ticks, st.us_ticks, st.wide_ticks])
	var names := ["time to 15 m ahead (s)", "contacts", "impulse max", "AI shoulder ticks", "other car's shoulder ticks", "AI spins + recoveries + crashes", "candidate changes", "side changes", "reversals", "reference jumps", "largest jump (m)", "lift ticks behind the car on a pass path", "throttle lost there (s of full throttle)"]
	var out := "real %s %s%s (%d starts):" % [trk, kind, " cut %.1f s" % kdt if kind == "k" else "", rows.size()]
	for m in names.size():
		var col: Array = []
		for row: Array in rows: col.append(float(row[m]))
		col.sort()
		out += "  %s median %s worst %s;" % [names[m], _num(col[col.size() / 2]), _num(col[col.size() - 1])]
	print(out)
	# sums over the starts (to add up over the cases): a run not past counts with its full time
	var tot := [0.0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0.0, 0, 0, 0, 0]
	for row: Array in rows:
		tot[0] += float(row[13]) / 30.0; tot[1] += int(row[1])
		if int(row[1]) == 0: tot[2] += 1
		if float(row[2]) > 1.5: tot[3] += 1
		tot[4] += int(row[3]); tot[5] += int(row[5]); tot[6] += int(row[13]); tot[7] += int(row[14]); tot[8] += int(row[15]); tot[9] += int(row[16])
		tot[10] = maxf(tot[10], float(row[17])); tot[11] += int(row[18])
		if row[0] == INF: tot[12] += 1
		tot[13] += int(row[19]); tot[14] += int(row[20])
	print("     totals: runs %d time %.1f contacts %d clean %d hard %d shoulder %d spins %d ticks %d pathcap %d mergecap %d planticks %d wide %.2f offtarmac %d notpast %d understeer %d wideticks %d shoulder-per-start %s" % [
		rows.size(), tot[0], tot[1], tot[2], tot[3], tot[4], tot[5], tot[6], tot[7], tot[8], tot[9], tot[10], tot[11], tot[12], tot[13], tot[14], str(rows.map(func(rw: Array) -> int: return int(rw[3])))])
	if not besides.is_empty():
		var pl: Array = []; var re: Array = []; var er: Array = []; var roomy := 0; var tight_roomy := 0
		for b: Array in besides:
			pl.append(b[0]); re.append(b[1]); er.append(b[2])
			if float(b[3]) >= 0.5:
				roomy += 1
				if float(b[0]) < 0.25: tight_roomy += 1
		pl.sort(); re.sort(); er.sort()
		var nn := pl.size()
		print("     bumpers overlapping %.1f s: side gap planned (reference to the car) median %.2f m, lowest tenth %.2f m; real median %.2f m, lowest tenth %.2f m; the AI off its reference towards the car median %+.2f m, highest tenth %+.2f m; with 0.5 m more room on the AI's side %d %% of it, planned below 0.25 m there on %d %%" % [
			nn / 30.0, pl[nn / 2], pl[nn / 10], re[nn / 2], re[nn / 10], er[nn / 2], er[nn * 9 / 10], 100 * roomy / nn, 100 * tight_roomy / maxi(roomy, 1)])
	print("     side changes by the distance to the car (centres): beyond 30 m %d, 15 ... 30 m %d, 6.5 ... 15 m %d, closer %d; with the AI capped behind it %d" % [side_at[0], side_at[1], side_at[2], side_at[3], side_capped])
	var det := "     per start (time / contacts / impulse / side changes / reversals / jumps / lift ticks):"
	for row: Array in rows: det += "  %s / %d / %.2f / %d / %d / %d / %d" % [_num(row[0]), row[1], row[2], row[7], row[8], row[9], row[11]]
	print(det)

func _num(x: float) -> String:
	return "not past" if x == INF else ("%.0f" % x if x == floorf(x) else "%.2f" % x)

## outcome (replaces the old check s, owner 2026-12-09): a slower real car on the inside line into a corner; the AI's
## own choice against the forced outside, inside and wait (the line behind the car until the corner's end), measured
## at a node after the FOLLOWING corners: the AI's time there and who is ahead. Per corner and deficit REAL_STARTS.
## [name, AI from node, the car appears when the AI is here, the corner's end, the end node after the following
## corners, the corner's inside (-1 left / +1 right)]
const OUTCOME := [["s left 651-682 (then 744-773, 790-819)", 590, 639, 682, 830, -1.0], ["tight 1196-1233 (then 1242-1272, 1317-1370)", 1140, 1183, 1233, 1385, 1.0],
	["long 1317-1370 (then 1417-1427, the straight to 1631)", 1275, 1309, 1370, 1620, -1.0]]

func _outcome_all() -> Dictionary:
	var loss: Array = []; var res := {}
	for c: Array in OUTCOME:
		for dv: float in [2.0, 5.0]:
			for x: float in _outcome(c, dv): loss.append(x)
	loss.sort()
	var n := loss.size()
	print("outcome: the AI's own choice against the best forced choice at the end node, %d runs: loss median %+.2f s, upper quartile %+.2f s, highest tenth %+.2f s, worst %+.2f s" % [n, loss[n / 2], loss[n * 3 / 4], loss[n * 9 / 10], loss[n - 1]])
	# proposed limit (not counted into PASS / FAIL until the owner sets it): from the spread of ONE forced choice
	# between the starts (worst - median of its time, median over the forced rows), not from the own choice's result:
	# a case's median loss within that spread, a single run within three times it
	spreads.sort()
	var lim: float = spreads[spreads.size() / 2]
	var over := 0
	for x: float in case_med:
		if x > lim: over += 1
	print("outcome: spread of one forced choice between the starts %.2f s (median of %d rows); proposed: a case's median loss <= that, a single run <= %.2f s: cases over %d of %d, worst run %s" % [
		lim, spreads.size(), 3.0 * lim, over, case_med.size(), "within" if loss[n - 1] <= 3.0 * lim else "OVER"])
	spreads.clear(); case_med.clear()
	res.loss = loss
	return res

func _outcome(c: Array, dv: float) -> Array:
	var inside: float = c[5]
	var out_id := "R" if inside < 0.0 else "L"; var in_id := "L" if inside < 0.0 else "R"
	var modes := [["own", ""], ["outside", out_id], ["inside", in_id], ["wait", "base"]]
	var tm := {}; var ah := {}; var ct := {}; var hard := {}
	for m: Array in modes: tm[m[0]] = []; ah[m[0]] = 0; ct[m[0]] = 0; hard[m[0]] = 0
	var loss: Array = []; var best_is := {}
	var starts: Array = REAL_STARTS
	for si in starts.size():
		if real_start >= 0 and si != real_start: continue
		var sv: Array = starts[si]
		var row := {}
		for m: Array in modes:
			var ai := _ai(c[1], 0.0)
			while ai.car.segment < int(c[2]): ai.tick()
			var r := _racer(ai, 12.0 + float(sv[0]) * 0.5, inside * 1.0 + float(sv[2]) * inside * -1.0, 0.0)
			var v0 := minf(ai.car.v_long, r.d.profile_at(r.d.car_f()) - dv) - float(sv[1])
			r.car.set_speed(v0); r.pace.lim = v0
			var tac := ai.rc as AiTactics
			tac.force = m[1]
			var scr := func(_t: int, a: AiDriver, pups: Array) -> void:
				var q: Racer = pups[0]
				q.pace.lim = q.d.profile_at(q.d.car_f()) - dv - float(sv[1])
				if real_trace and _t % real_every == 0 and a.car.segment < int(c[3]) + 20:
					var ln := "    %s t %.1f node %d d %.1f AI %.1f m/s lat %+.2f car %.1f m/s lat %+.2f | run %s cap %.1f %s |" % [m[0], _t / 30.0, a.car.segment, _d(a, q), a.car.v_long, road.lateral(a.car.segment, a.car.pos), q.car.v_long, road.lateral(q.car.segment, q.car.pos), tac.cand_run, minf(a.rc.cap, 99.0), a.rc.why]
					for cd: Dictionary in tac.cands: ln += "  %s %s" % [cd.id, "x(%s)" % cd.get("note", "") if cd.bad else "%.1f (prog %.1f late %.1f %s)" % [cd.score, cd.prog, cd.late, cd.way]]
					print(ln)
				if m[1] == "base" and a.car.segment >= int(c[3]): tac.force = ""
				if m[1] != "base" and m[1] != "" and a.car.segment >= int(c[3]): tac.force = ""
			var st := _run(ai, [r], scr, func(a: AiDriver, _p: Array) -> bool: return a.car.segment >= int(c[4]), 90 * 30)
			var t: float = st.ticks / 30.0
			row[m[0]] = t
			tm[m[0]].append(t)
			if _d(ai, r) < 0.0: ah[m[0]] += 1
			ct[m[0]] += st.contacts
			if st.jmax > 1.5 or ai.spins + st.recoveries > 0: hard[m[0]] += 1
		var best := minf(float(row.outside), minf(float(row.inside), float(row.wait)))
		loss.append(float(row.own) - best)
		for k: String in ["outside", "inside", "wait"]:
			if float(row[k]) == best: best_is[k] = int(best_is.get(k, 0)) + 1
	var out := "outcome %s, the car %.0f m/s below the profile, at node %d:" % [c[0], dv, c[4]]
	for m: Array in modes:
		var a: Array = tm[m[0]]; a.sort()
		if m[0] != "own": spreads.append(float(a[a.size() - 1]) - float(a[a.size() / 2]))
		out += "  %s %.2f / %.2f s, ahead %d of %d, contacts %d, hard %d;" % [m[0], a[a.size() / 2], a[a.size() - 1], ah[m[0]], a.size(), ct[m[0]], hard[m[0]]]
	loss.sort()
	case_med.append(loss[loss.size() / 2])
	print(out + "  own against the best forced: median %+.2f s, worst %+.2f s; the best forced was %s" % [loss[loss.size() / 2], loss[loss.size() - 1], str(best_is)])
	return loss

## pit: when does a contact at the rear quarter turn the car round? cfg: [name, node, speed (0: the profile's), side of
## B against the corner's inside (+1 inside, -1 outside, 0: towards the middle of the road)].
func _pit(cfg: Array) -> void:
	var out := "pit %s:" % cfg[0]
	for ov: float in [0.2, 1.2, 2.2]:
		for mv: float in [1.0, 2.0, 3.5]:
			var res: Array = []
			for with_b: bool in [false, true]:
				var a := Racer.new()
				a.d = _ai(int(cfg[1]) - 12, float(cfg[2])); a.car = a.d.car
				a.d.lazy = false
				a.pace = Paced.new(); a.d.rc = a.pace
				var n := a.car.segment
				var kc := a.d.curv[road.node(n + 12)]
				var side := 1.0
				if float(cfg[3]) != 0.0: side = float(cfg[3]) * (-1.0 if kc < 0.0 else 1.0) * CURV_INSIDE
				else: side = 1.0 if road.verge_r[n] - road.lateral(n, a.car.pos) > road.lateral(n, a.car.pos) + road.verge_l[n] else -1.0
				var v0: float = a.car.v_long
				a.pace.lim = v0 if float(cfg[2]) > 0.0 else INF
				var b: Racer = null
				var cars: Array = [a.car]
				if with_b:
					var fb := AiTactics._f_ahead(a.d, a.d.car_f(), -(4.5 - ov))
					b = _racer_at(a.d, fb, side * 2.4, v0)
					b.pace.others = [a.car]; a.pace.others = [b.car]
					# (exactly: its nose `ov` ahead of A's rear bumper, 0.5 m between the sides)
					var hh := a.car.heading
					b.car.pos = a.car.pos - Vector2(sin(hh), cos(hh)) * (a.car.crash.half.z + b.car.crash.half.z - ov) * CarModel.POS_SCALE / CarModel.POS_SCALE + Vector2(-cos(hh), sin(hh)) * side * (a.car.crash.half.x + b.car.crash.half.x + 0.5)
					b.car.heading = hh; b.car.segment = road.nearest_segment(b.car.pos); b.car.place_on_road()
					b.car.prev_pos = b.car.pos; b.car.prev_heading = hh; b.car.set_speed(v0)
					b.d.offset = road.lateral(b.car.segment, b.car.pos) - _line(a.d, b.d.car_f())
					b.d.restart()
					cars.append(b.car)
				else: a.pace.others = [a.car]
				var col := CarCollision.new()
				var hs: Array = []; var vl := 0.0; var contacts := 0; var jmax := 0.0; var l_prev := road.lateral(a.car.segment, a.car.pos)
				var first := -1
				for t in 30 * 5:
					if t == 15: a.d.offset += side * mv
					if b != null:
						b.pace.lim = a.car.v_long
						# (B holds its place beside A's rear until the contact: its nose `ov` ahead of A's rear bumper)
						b.step()
					a.step()
					col.step(cars)
					for e: Dictionary in col.last_events:
						a.hit(e.j); b.hit(e.j); contacts += 1; jmax = maxf(jmax, e.j)
						if first < 0: first = t
					if b != null and real_trace and t % 15 == 0: print("      t %d: A lat %+.2f off %+.1f v %.1f | B d %+.1f lat %+.2f v %.1f" % [t, road.lateral(a.car.segment, a.car.pos), a.d.offset, a.car.v_long, _d(a.d, b), road.lateral(b.car.segment, b.car.pos), b.car.v_long])
					var l := road.lateral(a.car.segment, a.car.pos)
					if first < 0: vl = maxf(vl, (l - l_prev) * side * 30.0)
					l_prev = l
					hs.append(wrapf(a.car.heading - road.heading[road.node(a.car.segment)], -PI, PI))
				res.append([hs, contacts, jmax, vl, a.d.spins + a.d.recoveries, a.car.v_long, first, a.shoulder])
			var dy := 0.0
			var h0: Array = res[0][0]; var h1: Array = res[1][0]
			for i in h1.size(): dy = maxf(dy, absf(float(h1[i]) - float(h0[i])))
			var r: Array = res[1]
			var what := "nothing" if dy < 0.03 else ("twitch" if dy < 0.3 and int(r[4]) == 0 else "SPIN")
			if int(r[1]) == 0: what = "no contact"
			out += "\n     overlap %.1f m, move %.1f m (%.1f m/s across at the contact): %s, heading off by %.2f rad, contacts %d, impulse %.2f, speed %+.1f m/s, shoulder ticks %d" % [
				ov, mv, r[3], what, dy, r[1], r[2], float(r[5]) - float(res[0][5]), r[7]]
	print(out)
