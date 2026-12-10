extends SceneTree
# The rebuilt tactics (ai_tactics.gd, AiDriver.rc_new) in closed loop against scripted cars (the kinematic Puppet of
# verify/ai_racecraft.gd). docs/AI_RACECRAFT_DESIGN.md "Tests".
#   pass <track>: the AI behind a car on its own racing line that drives PACE x the AI's target speed: does it get by,
#     after how long, contacts, changes of the running candidate.
#   exploit lean / weave / beside / brake: what a player can do on purpose, measured as the time the AI loses against
#     its run alone to the same node, and whether the other car is ahead at the end:
#     lean: a car alongside moves into the AI and keeps pressing for 5 s; weave: a slower car ahead moves across to
#     wherever the AI goes; beside: a car sits beside the AI at its speed into a corner (AL1 1055), on the outside and
#     on the inside; brake: a car 8 m ahead brakes hard for 1 s.
# The other car's pace: the AI's own speed at each node from a run alone, x PACE.
# --check: PASS when every pass gets by, and nowhere a NaN, a recovery or a crash; the exploit numbers are reported,
# not judged. Needs the new tactics (not --rc=old). CPU per decision at the end.
#   Godot --headless --path . -s res://verify/ai_tactics.gd -- [--check] [--case=pass|lean|weave|beside|brake] [--tac-trace]

const RC := preload("res://verify/ai_racecraft.gd")
const PACE := 0.92
const SETTLE := 30

var pbs: Dictionary
var road: TrackRoad
var usec := 0; var usec_max := 0; var decs := 0
var pass_only := ""

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var only := ""
	for a in args:
		if a.begins_with("--case="): only = a.substr(7)
		if a.begins_with("--pass="): pass_only = a.substr(7)
	if not AiDriver.rc_new: print("ai_tactics: needs the new tactics (no --rc=old)"); quit(2); return
	pbs = JSON.parse_string(FileAccess.get_file_as_string("res://cars/DVIPER.json"))
	var ok := true
	for trk: String in ["CY1", "AL1", "AL2"]:
		if not FileAccess.file_exists("res://tracks/%s/%s_road.json" % [trk, trk]): print("ai_tactics: SKIP %s (missing)" % trk); continue
		road = TrackRoad.load_json("res://tracks/%s/%s_road.json" % [trk, trk])
		if only in ["", "pass"]:
			for n: int in [40, 300]:
				if pass_only == "" or pass_only == "%s%d" % [trk, n]: ok = _pass(trk, n) and ok
	road = TrackRoad.load_json("res://tracks/AL1/AL1_road.json")
	if only in ["", "lean"]: ok = _lean() and ok
	if only in ["", "weave"]: ok = _weave() and ok
	if only in ["", "beside"]:
		for s: float in [-1.0, 1.0]: ok = _beside(s) and ok
	if only in ["", "brake"]: ok = _brake() and ok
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
	for _t in SETTLE: ai.tick()
	return ai

## One run: `script` (Callable(t, ai, pups)) sets the scripted cars before they move; until `until` (Callable(ai, pups)
## -> bool) or `max_t` ticks. Returns the statistics.
func _run(ai: AiDriver, pups: Array, script: Callable, until: Callable, max_t: int) -> Dictionary:
	var col := CarCollision.new()
	var cars: Array = [ai.car]
	for p in pups: cars.append(p.car)
	ai.rc.others = cars.slice(1)
	var st := {ticks = 0, contacts = 0, jmax = 0.0, crashes = 0, nan = false, changes = 0, vmin = INF, done = false,
		yield_ticks = 0, follow_ticks = 0, shoulder = 0, lat_min = INF, lat_max = -INF}
	var tac := ai.rc as AiTactics
	var last := ""
	for t in max_t:
		if script.is_valid(): script.call(t, ai, pups)
		for p in pups: p.step()
		ai.tick()
		col.step(cars)
		for e: Dictionary in col.last_events:
			if e.a == ai.car or e.b == ai.car:
				ai.contact(e.j); st.contacts += 1; st.jmax = maxf(st.jmax, e.j)
				if e.crash: st.crashes += 1
		st.ticks += 1
		var c := ai.car
		for x: float in [c.pos.x, c.pos.y, c.v_long, c.heading]:
			if not is_finite(x): st.nan = true
		st.vmin = minf(st.vmin, c.v_long)
		if c.surface != 0: st.shoulder += 1
		var lat := road.lateral(c.segment, c.pos)
		st.lat_min = minf(st.lat_min, lat); st.lat_max = maxf(st.lat_max, lat)
		if tac != null:
			if tac.plan != AiRacecraft.Plan.NONE and tac.cand_run != last: st.changes += 1; last = tac.cand_run
			if tac.yielding: st.yield_ticks += 1
			elif tac.in_way != null and tac.cap < c.v_long + 0.3: st.follow_ticks += 1
		if until.is_valid() and until.call(ai, pups): st.done = true; break
	if tac != null: usec += tac.decide_sum_usec; usec_max = maxi(usec_max, tac.decide_max_usec); decs += tac.decisions
	st.recoveries = ai.recoveries
	return st

func _d(ai: AiDriver, p) -> float:
	return AiRacecraft._dist(ai, road.along_f(ai.car.segment, ai.car.pos), road.along_f(p.car.segment, p.car.pos))

func _line(ai: AiDriver, f: float) -> float:
	return AiRacecraft._line_at(ai, f)

func _bad(st: Dictionary) -> bool:
	return st.nan or st.recoveries > 0 or st.crashes > 0

func _tail(st: Dictionary) -> String:
	return "contacts %d (impulse max %.2f), crashes %d, shoulder ticks %d, recoveries %d, NaN %s, candidate changes %d, follow-capped ticks %d, yield ticks %d" % [
		st.contacts, st.jmax, st.crashes, st.shoulder, st.recoveries, st.nan, st.changes, st.follow_ticks, st.yield_ticks]

## pass: a car 40 m ahead on the AI's line at PACE x the AI's target speed there (speed changes at most 6 m/s^2).
func _pass(trk: String, node: int) -> bool:
	# the AI alone over the same stretch: the speed it really drives at each node (the other car's pace)
	var solo := _ai(node, 0.0)
	var vs := {}
	var s_st := _run(solo, [], func(_t: int, a: AiDriver, _p: Array) -> void: vs[a.car.segment] = a.car.v_long, Callable(), 100 * 30)
	var ai := _ai(node, 0.0)
	var f0 := AiRacecraft._f_ahead(ai, ai.car_f(), 40.0)
	var p = RC.Puppet.new(pbs, road, f0, _line(ai, f0), PACE * float(vs.get(road.node(int(f0)), ai.car.v_long)))
	var scr := func(_t: int, a: AiDriver, pups: Array) -> void:
		var q = pups[0]
		q.v = move_toward(q.v, PACE * float(vs.get(road.node(int(q.f)), q.v)), 8.0 / CarModel.TICK)
		q.lat = _line(a, q.f)
	var st := _run(ai, [p], scr, func(a: AiDriver, pups: Array) -> bool: return _d(a, pups[0]) < -15.0, 90 * 30)
	var ok: bool = st.done and not _bad(st)
	print("pass %s from node %d (a car 40 m ahead on the AI's line at %.0f %% of the speed the AI drives there alone; alone: shoulder ticks %d): %s after %.1f s, %s: %s" % [
		trk, node, PACE * 100.0, s_st.shoulder, "15 m ahead" if st.done else "NOT past (%.1f m behind its centre)" % _d(ai, p), st.ticks / 30.0, _tail(st),
		"ok" if ok else "FAIL"])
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
			return [RC.Puppet.new(pbs, road, f, road.lateral(ai.car.segment, ai.car.pos) + 2.6, ai.car.v_long)],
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
			var f := AiRacecraft._f_ahead(ai, ai.car_f(), 15.0)
			return [RC.Puppet.new(pbs, road, f, _line(ai, f), ai.car.v_long - 4.0)],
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
			return [RC.Puppet.new(pbs, road, f, road.lateral(ai.car.segment, ai.car.pos) + side * 2.3, ai.car.v_long)],
		func(_t: int, a: AiDriver, pups: Array) -> void:
			var q = pups[0]
			q.v = maxf(a.car.v_long + clampf(-_d(a, q), -1.0, 1.0), 0.0)
			var n := road.node(int(q.f))
			q.lat = clampf(_line(a, q.f) + side * 2.3, -road.verge_l[n] + 1.2, road.verge_r[n] - 1.2))

func _brake() -> bool:
	return _exploit("brake", "AL1 220, a car 8 m ahead at the AI's speed brakes at 8 m/s^2 from 1 s to 2 s, then holds its speed",
		220, 48.0, 520, func(ai: AiDriver) -> Array:
			var f := AiRacecraft._f_ahead(ai, ai.car_f(), 8.0 + 4.5)
			return [RC.Puppet.new(pbs, road, f, _line(ai, f), ai.car.v_long)],
		func(t: int, a: AiDriver, pups: Array) -> void:
			var q = pups[0]
			if t >= 30 and t < 60: q.v = maxf(q.v - 8.0 / CarModel.TICK, 0.0)
			q.lat = _line(a, q.f))
