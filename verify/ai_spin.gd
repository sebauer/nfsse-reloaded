extends SceneTree
# Headless check of the AI after a spin (ai_driver.gd "spin and turn-around", docs/AI_DRIVER.md "Spin and turn-around"):
# the AI (Viper, the default strength) on AL1 is never reset because it spun or points the wrong way; it catches a slide
# or brakes to a stop, turns round by itself on the tarmac and drives on. Cases:
#   a  standing, turned round: 180 deg on the straight (node A_NODE, on the line), 200 deg in a narrow place (the left
#      verge before the right-hander at node 1055: room for a three-point turn only), 180 deg with another AI arriving
#      from behind (A_GAP m, at its speed): it waits, no contact. Expect: facing the road within A_MAX s, never on the
#      shoulder, no wall ticks, no recovery.
#   b  a yaw kick at speed (the yaw rate at CarModel's limit, B_YAW units): at B_SPEEDS on the straight. Expect: it
#      catches it or spins, faces the road and drives on (above B_V) within B_MAX s, no recovery. (The owner's logged AL2
#      hit: car_collision.gd, the AI driving.)
#   c  a crash onto its roof (CarModel.crash_hit + a roll): the crash mode ends as the player's does (CarModel: drives on,
#      or put back on the road when its countdown runs out), no recovery; it drives on the right way within C_MAX s of
#      the crash's end.
#   d  driving the wrong way (heading reversed at D_V): wrong-way driving (forward along its own heading faster than
#      D_WRONG_V while pointing more than 100 deg off the road) lasts at most D_MAX s; then the right way, no recovery.
#   Godot --headless --path . -s res://verify/ai_spin.gd -- [--check] [--trace] [--case=a|b|c|d]
const SETTLE_TICKS := 30
const A_NODE := 400                # AL1: a straight, tarmac 10 m (verge 5 m each side), shoulder to the walls 3 m
const A_NARROW_NODE := 1040        # AL1: before the right-hander at 1055
const A_NARROW_LAT := -3.4         # m right of the node: the car's centre 1.6 m from the left verge
const A_MAX := 15.0                # s from the spin to facing the road
const A_GAP := 120.0               # m: the other AI behind ...
const A_GAP_V := 25.0              # ... at this speed
const B_SPEEDS := [20.0, 35.0]     # m/s
const B_YAW := 150.0               # CarModel yaw units (1.40625 deg/s each): 211 deg/s
const B_MAX := 15.0
const B_V := 10.0                  # m/s: driving on
const C_V := 30.0                  # m/s at the crash
const C_ROLL := 6.0                # rad/s about the car's forward axis on top of crash_hit's kick
const C_MAX := 15.0
const D_V := 20.0                  # m/s the wrong way
const D_WRONG_V := 2.0
const D_MAX := 4.0
const RUN := 30.0                  # s per case

var pbs: Dictionary
var road: TrackRoad
var trace := false

func _init() -> void:
	pbs = JSON.parse_string(FileAccess.get_file_as_string(GamePaths.car_json("DVIPER")))
	road = TrackRoad.load_json(GamePaths.road_json("AL1"))
	var args := OS.get_cmdline_user_args()
	trace = args.has("--trace")
	var only := ""
	for a in args:
		if a.begins_with("--case="): only = a.substr(7)
	var ok := road != null
	if not ok: print("ai_spin: gamedata/tracks/AL1 missing")
	else:
		if only in ["", "a"]:
			ok = _case_a("a 180 deg standing, straight", A_NODE, NAN, 180.0, false) and ok
			ok = _case_a("a 200 deg standing, narrow place", A_NARROW_NODE, A_NARROW_LAT, 200.0, false) and ok
			ok = _case_a("a 180 deg standing, a car arriving", A_NODE, NAN, 180.0, true) and ok
		if only in ["", "b"]:
			for v: float in B_SPEEDS: ok = _case_b(v) and ok
		if only in ["", "c"]: ok = _case_c() and ok
		if only in ["", "d"]: ok = _case_d() and ok
	if args.has("--check"):
		print("ai_spin: %s (expect: (a) turned round standing on the AL1 straight, in a narrow place, with a car arriving: facing the road within %.0f s, on the tarmac, no walls, no contact, no recovery; (b) a yaw kick at %s m/s: driving on the right way within %.0f s, no recovery; (c) on its roof: the crash ends as the player's, no recovery, the right way within %.0f s; (d) wrong-way driving at most %.0f s, no recovery)" % [
			"PASS" if ok else "FAIL", A_MAX, str(B_SPEEDS), B_MAX, C_MAX, D_MAX])
		quit(0 if ok else 1)
		return
	quit()

## The AI on its line at `node` with v0 (m/s), SETTLE_TICKS alone.
func _ai(node: int, v0: float) -> AiDriver:
	var car := CarModel.new()
	car.load_pbs(pbs); car.set_track(road)
	var ai := AiDriver.new()
	ai.setup(car, road)
	ai.start_here()
	car.start_in_gear = true; car.reset(); car.start_in_gear = false
	var s := road.start(node, ai.line_off[node])
	car.heading = s.heading; car.segment = s.segment; car.pos = s.pos
	car.place_on_road()
	car.prev_pos = car.pos; car.prev_heading = car.heading; car.prev_height = car.height
	car.set_speed(v0)
	ai.restart()
	for _t in SETTLE_TICKS: ai.tick()
	return ai

## Turn the car by `deg` (left) and move it to lateral `lat` (NAN: keep), at speed v along its new heading.
func _put(ai: AiDriver, deg: float, lat: float, v: float) -> void:
	var c := ai.car
	var n := road.node(c.segment)
	if not is_nan(lat):
		var h := road.heading[n]
		c.pos += Vector2(-cos(h), sin(h)) * (lat - road.lateral(c.segment, c.pos))
	c.heading = road.heading[n] + deg_to_rad(deg)
	c.place_on_road()
	c.prev_pos = c.pos; c.prev_heading = c.heading; c.prev_height = c.height
	c.set_speed(v); c.yaw = 0.0

func _off(c: CarModel) -> float:
	return rad_to_deg(absf(wrapf(road.heading[road.node(c.segment)] - c.heading, -PI, PI)))

## Ticks the AI (and `other`, colliding) for RUN s; per tick the watcher `w` (car, tick) -> nothing. The common result.
func _run(ai: AiDriver, other: AiDriver = null, w := Callable()) -> Dictionary:
	var c := ai.car
	var col := CarCollision.new()
	var res := {facing = -1.0, walls = 0, shoulder = 0, nan = false, contacts = 0, waited = 0, legs = 0, spins = 0,
		turns = 0, rec = 0, prog0 = ai.progress, prog = 0.0, off_max = 0.0, catch_max = 0.0}
	var bad := -1
	for t in int(RUN * CarModel.TICK):
		ai.tick()
		if other != null:
			other.tick()
			col.step([c, other.car])
			if not col.last_events.is_empty(): res.contacts += 1
		if w.is_valid(): w.call(c, t)
		if c.wall_side != 0: res.walls += 1
		if c.surface != 0 and not c.crashed: res.shoulder += 1
		if ai.turn_wait: res.waited += 1
		res.catch_max = maxf(res.catch_max, ai.catch_w)
		res.off_max = maxf(res.off_max, _off(c))
		for x: float in [c.pos.x, c.pos.y, c.v_long, c.heading, c.steer]:
			if not is_finite(x): res.nan = true
		# facing the road: from the tick after the last one spun, crashed or more than TURN_DONE_DEG off the road
		if ai.spin != AiDriver.Spin.NONE or c.crashed or _off(c) >= AiDriver.TURN_DONE_DEG: bad = t
		if trace and t % 6 == 0:
			print("    t %5.2f seg %4d v %+5.1f lat %+5.2f off %5.1f spin %d leg %+d wait %s sel %d steer %+5.1f thr %3d brk %3d catch %.2f surf %d wall %d crashed %s" % [
				t / CarModel.TICK, c.segment, c.v_long, road.lateral(c.segment, c.pos), _off(c), ai.spin, ai.turn_leg,
				ai.turn_wait, c.selector, c.steer, c.pedal_pos, c.brake_pos, ai.catch_w, c.surface, c.wall_side, c.crashed])
	res.facing = (bad + 1) / CarModel.TICK if bad < int(RUN * CarModel.TICK) - 1 else -1.0
	res.legs = ai.turn_legs; res.spins = ai.spins; res.turns = ai.turns; res.rec = ai.recoveries
	res.prog = (ai.progress - res.prog0) * 6.0
	return res

func _desc(r: Dictionary) -> String:
	return "spins %d, turn-arounds %d (legs %d), heading off the road max %.0f deg, counter-steer max %.2f, on the shoulder %d ticks, wall ticks %d, contacts %d, waited %d ticks, recoveries %d, %.0f m on in %.0f s, NaN %s" % [
		r.spins, r.turns, r.legs, r.off_max, r.catch_max, r.shoulder, r.walls, r.contacts, r.waited, r.rec, r.prog, RUN, r.nan]

func _case_a(name: String, node: int, lat: float, deg: float, arriving: bool) -> bool:
	var ai := _ai(node, 0.0)
	_put(ai, deg, lat if not is_nan(lat) else 0.0, 0.0)
	var other: AiDriver = null
	if arriving:
		var f0 := AiTactics._f_ahead(ai, float(node), -A_GAP)
		other = _ai(int(floorf(f0)), A_GAP_V)
		ai.rc.others = [other.car]; other.rc.others = [ai.car]
	var r := _run(ai, other)
	var ok: bool = r.facing >= 0.0 and r.facing <= A_MAX and r.shoulder == 0 and r.walls == 0 and r.rec == 0 \
		and r.contacts == 0 and not r.nan and r.prog > 100.0 and (not arriving or r.waited > 0)
	print("%s (node %d, lateral %+.1f m): facing the road after %.1f s; %s: %s" % [name, node, 0.0 if is_nan(lat) else lat,
		r.facing, _desc(r), "ok" if ok else "FAIL"])
	return ok

func _case_b(v: float) -> bool:
	var ai := _ai(A_NODE, v)
	ai.car.yaw = B_YAW
	var bad := [-1]
	var r := _run(ai, null, func(c: CarModel, t: int) -> void:
		if ai.spin != AiDriver.Spin.NONE or c.crashed or _off(c) >= AiDriver.TURN_DONE_DEG or c.v_long <= B_V: bad[0] = t)
	var drive: Array = [(bad[0] + 1) / CarModel.TICK]
	var ok: bool = drive[0] >= 0.0 and drive[0] <= B_MAX and r.rec == 0 and not r.nan and r.prog > 200.0
	print("b yaw kick %.0f deg/s at %.0f m/s (node %d): driving on the right way (above %.0f m/s) after %.1f s; %s: %s" % [
		B_YAW * CarModel.YAW_UNIT, v, A_NODE, B_V, drive[0], _desc(r), "ok" if ok else "FAIL"])
	return ok

func _case_c() -> bool:
	var ai := _ai(A_NODE, C_V)
	var c := ai.car
	var h := c.heading
	c.crash_hit(Vector2(cos(h), -sin(h)))                 # pushed to its left
	var fb := CrashBody.to_body(Vector3(sin(h), 0.0, cos(h)))
	c.crash.w += fb * C_ROLL
	var st := {roof = false, end = 0, end_t = -1.0, on = 0.0}
	var r := _run(ai, null, func(cc: CarModel, t: int) -> void:
		if cc.crashed and cc.crash.m1.y < 0.0: st.roof = true
		if cc.crash_end != 0 and st.end == 0: st.end = cc.crash_end; st.end_t = t / CarModel.TICK
		if cc.crashed or ai.spin != AiDriver.Spin.NONE or _off(cc) >= AiDriver.TURN_DONE_DEG or cc.v_long <= B_V:
			st.on = (t + 1) / CarModel.TICK - st.end_t)
	var ok: bool = st.roof and st.end != 0 and st.on >= 0.0 and st.on <= C_MAX and r.rec == 0 and not r.nan
	print("c crash onto its roof at %.0f m/s (node %d): on its roof %s, the crash ended after %.1f s (%s), driving on the right way %.1f s later; %s: %s" % [
		C_V, A_NODE, st.roof, st.end_t, ["-", "drove on", "put back on the road"][st.end], st.on, _desc(r), "ok" if ok else "FAIL"])
	return ok

func _case_d() -> bool:
	var ai := _ai(A_NODE, D_V)
	_put(ai, 180.0, NAN, D_V)
	var wrong := [0]
	var r := _run(ai, null, func(c: CarModel, _t: int) -> void:
		if _off(c) > 100.0 and c.v_long > D_WRONG_V and not c.crashed: wrong[0] += 1)
	var wt: float = wrong[0] / CarModel.TICK
	var ok: bool = wt <= D_MAX and r.facing >= 0.0 and r.rec == 0 and not r.nan and r.prog > 100.0
	print("d driving the wrong way at %.0f m/s (node %d): wrong-way driving %.1f s, facing the road after %.1f s; %s: %s" % [
		D_V, A_NODE, wt, r.facing, _desc(r), "ok" if ok else "FAIL"])
	return ok
