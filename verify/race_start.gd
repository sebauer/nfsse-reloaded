extends SceneTree
# The race start (race_start.gd) through RaceEnd.step, the path main.gd drives (the shift key levels through the game's
# rule, ShiftKeys, as PlayerInput hands them on). Viper, automatic, full throttle.
# Race simulation on (EXE values, see verify/emu/start_lights.py):
# - shift up held from tick 0: no gear change during the countdown and none at the green light (no new press):
#   the car stays in N and does not move;
# - up pressed at tick 149 (clock 298) is ignored, at tick 150 (clock 300) it selects D; no motion before;
# - lights: lamp i lit from clock 60 i, all green from 300, shown until clock 360 (tick 180); race time
#   0 until the green light, 1.5 s at clock 390; the start camera ends (offset z >= -3.5 m).
# Race simulation off: up on tick 0 selects D at once and the car drives (behaviour before the option).
# --track=AL1 (default; "" = flat test ground) --check: PASS / FAIL.
# --keys=<clock>:<key>,...: only the calls of 0x48714 that verify/emu/start_lights.py makes in the EXE, here through the
# game's rule (ShiftKeys) and the car's gearbox part (CarModel._shift_keys), automatic in N, race clock set per call:
# prints "keys <clock> <key> <selector> <key state +0x3d5> <gear>" per call (start_lights.py compares them).
var TICK := 1.0 / CarModel.TICK

func _init() -> void:
	var track := "AL1"; var check := false
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--track="): track = a.substr(8)
		if a == "--check": check = true
		if a.begins_with("--keys="): _keys(a.substr(7)); quit(); return
	var road: TrackRoad = null
	if track != "":
		road = TrackRoad.load_json(GamePaths.road_json(track))
		if road == null: print("no road for ", track); quit(2); return
	var ok := true
	ok = _held(road) and ok
	ok = _go(road) and ok
	ok = _lights(road) and ok
	ok = _off(road) and ok
	if check: print("race_start: %s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok or not check else 1)

func _setup(road: TrackRoad, on: bool) -> Array:
	var car := CarModel.new()
	car.load_pbs(JSON.parse_string(FileAccess.get_file_as_string(GamePaths.car_json("DVIPER"))))
	car.steer_input = false
	car.set_track(road)
	car.reset()
	var re := RaceEnd.new(); var rs := RaceStart.new()
	re.enabled = on; rs.enabled = on; re.start = rs
	re.reset(car); rs.reset(car)
	return [car, re, rs, ShiftKeys.new()]

## One tick as main.gd runs it: the key level `level` (0 none, 2 up) through the rule, the event to the car.
func _step(s: Array, thr: float, level: int) -> void:
	var car: CarModel = s[0]; var re: RaceEnd = s[1]
	re.step(car, TICK, thr, 0.0, 0.0, (s[3] as ShiftKeys).tick(level, car, re))

## --keys: 0x48714 called with the race clock set, without the rest of the tick (as start_lights.py calls it).
func _keys(calls: String) -> void:
	var s := _setup(null, true); var car: CarModel = s[0]; var rs: RaceStart = s[2]; var keys: ShiftKeys = s[3]
	for c in calls.split(","):
		var ck := c.split(":")
		rs.clock = int(ck[0])
		car._shift_keys(keys.event(int(ck[1]), rs.counting()))
		print("keys %d %d %d %d %d" % [rs.clock, int(ck[1]), car.selector, keys.held, car.gear])

## Shift up held from the first tick through the green light.
func _held(road: TrackRoad) -> bool:
	var s := _setup(road, true); var car: CarModel = s[0]; var re: RaceEnd = s[1]
	var p0 := car.pos; var gears := {}
	for t in 300:
		_step(s, 1.0, 2)
		gears[car.gear] = true
	var moved := (car.pos - p0).length()
	var ok := moved < 0.05 and gears.keys() == [-1] and car.selector == 2
	print("held up from tick 0 (race on): moved %.3f m, gears %s, selector %d, rpm %d -> %s" % [
		moved, gears.keys(), car.selector, car.rpm, "ok" if ok else "WRONG"])
	return ok

## Up pressed at tick 149 (ignored), released, pressed at tick 150.
func _go(road: TrackRoad) -> bool:
	var s := _setup(road, true); var car: CarModel = s[0]; var re: RaceEnd = s[1]; 
	var p0 := car.pos; var d_tick := -1; var moved_before := 0.0; var sel149 := 0
	for t in 240:                                   # up pressed on tick 149 and held from there on
		_step(s, 1.0, 2 if t >= 149 else 0)
		if t == 149: sel149 = car.selector
		if d_tick < 0 and car.selector == 3: d_tick = t
		var m := (car.pos - p0).length()
		if t < 150: moved_before = maxf(moved_before, m)
	# pressed on tick 149, released on 150, pressed again on 151
	var s2 := _setup(road, true); var car2: CarModel = s2[0]; var re2: RaceEnd = s2[1]
	var d2 := -1; var p2 := car2.pos; var move2 := -1; var before2 := 0.0
	for t in 240:
		var key := 2 if t == 149 or t >= 151 else 0
		_step(s2, 1.0, key)
		if d2 < 0 and car2.selector == 3: d2 = t
		var m := (car2.pos - p2).length()
		if t < 151: before2 = maxf(before2, m)
		if move2 < 0 and m > 0.01: move2 = t
	var s3 := _setup(road, true); var car3: CarModel = s3[0]; var re3: RaceEnd = s3[1]
	var d3 := -1
	for t in 200:
		_step(s3, 1.0, 2 if t >= 150 else 0)
		if d3 < 0 and car3.selector == 3: d3 = t
	var ok := sel149 == 2 and d_tick == -1 and moved_before < 0.05 and d2 == 151 and before2 < 0.05 and move2 > 151 \
			and d3 == 150
	print("race on: up at tick 149 ignored (selector %d), held into 150: D %d (none); released, up at 151: D on %d, " % [
		sel149, d_tick, d2] + "first motion tick %d (moved %.3f m before); fresh press on tick 150: D on %d -> %s" % [
		move2, before2, d3, "ok" if ok else "WRONG"])
	return ok

## Lamps, bar, race time and the start camera against the clock.
func _lights(road: TrackRoad) -> bool:
	var s := _setup(road, true); var car: CarModel = s[0]; var re: RaceEnd = s[1]; var rs: RaceStart = s[2]
	var ok := true; var changes := []; var last := ""; var bar_tick := -1; var intro_end := -1
	var intro0 := rs.intro
	for t in 200:
		var pat := ""
		for i in RaceStart.LAMPS: pat += rs.lamp(i) + " "
		var exp := ""
		for i in RaceStart.LAMPS:
			if rs.clock >= 300: exp += "sgrn "
			elif rs.clock >= 60 * i: exp += ("srdl " if i < 3 else "syll ")
			else: exp += ("srdd " if i < 3 else "syld ")
		if pat != exp: ok = false
		if pat != last: changes.append("%d:%s" % [rs.clock, pat.strip_edges()]); last = pat
		if bar_tick < 0 and not rs.lights_shown(): bar_tick = t
		if rs.race_time() != maxf(rs.clock - 300, 0) / 60.0: ok = false
		_step(s, 0.0, 0)
		if intro_end < 0 and intro0 and not rs.intro: intro_end = t
	var rt := rs.race_time()       # clock 400 after 200 ticks
	ok = ok and bar_tick == 180 and is_equal_approx(rt, 100.0 / 60.0) and (road == null or (intro0 and intro_end > 0))
	print("lights by clock: %s" % ", ".join(changes))
	print("bar from tick %d (clock %d), race time after 200 ticks %.3f s, start camera %s, ended on tick %d -> %s" % [
		bar_tick, bar_tick * 2, rt, "on" if intro0 else "off", intro_end, "ok" if ok else "WRONG"])
	return ok

## Race simulation off: shift up on tick 0 selects D and the car moves at once.
func _off(road: TrackRoad) -> bool:
	var s := _setup(road, false); var car: CarModel = s[0]; var re: RaceEnd = s[1]; var rs: RaceStart = s[2]
	var p0 := car.pos; var d_tick := -1; var move := -1
	for t in 60:
		_step(s, 1.0, 2)
		if d_tick < 0 and car.selector == 3: d_tick = t
		if move < 0 and (car.pos - p0).length() > 0.01: move = t
	var ok := d_tick == 0 and move >= 0 and move < 30 and not rs.lights_shown() and not rs.counting() and not rs.intro
	print("race off: D on tick %d, first motion tick %d, %.1f km/h after 2 s, lights %s -> %s" % [
		d_tick, move, car.v_long * 3.6, rs.lights_shown(), "ok" if ok else "WRONG"])
	return ok
