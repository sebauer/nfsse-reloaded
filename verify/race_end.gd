extends SceneTree
# The ends of the open roads (race_end.gd). With the race simulation on (RaceEnd.enabled): full throttle over the
# finish line, then the game's take-over (0x10180) must stop the car before the last node; and rolling back past
# the start area it is taken over and held at z >= 18 m. With it off (the default): full throttle past the last
# node and rolling back past node 0 must put the car back at the start (Reloaded's reset after leaving the road),
# with no take-over and no race status.
# Circuits (race simulation on, the race's standings race_order.gd with 2 laps): driven over the line at node 0 twice
# (put back before it in between): the first crossing starts lap 2 without a take-over, the second finishes the race
# (lap 3 > 2: status 2, a finish time), the take-over follows within a few segments past the line and stops the car.
# Circuits, a lap runs through (Reloaded deviation, race_order.gd): a car put on the nodes around the line goes forwards
# over it, back, forwards again: the lap counter and the lap's start time stay as after the first crossing, no lap
# time is added, the race order's progress steps by at most 2 nodes per move; then a whole lap counts normally (lap + 1,
# its time recorded).
# Per open road: takeover segment, ticks to standstill, stopping segment, angle to the road, resets, NaN.
# --track=AL1 (default: every track in res://tracks with an open road) --from=<segments before the finish, 60>
# --back=<m/s, 30>
# --check: PASS if every run behaves so, never below the road, no NaN.
func _init() -> void:
	var tracks: Array[String] = []; var from := 60; var check := false; var back := 30.0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--track="): tracks.append(a.substr(8))
		if a.begins_with("--from="): from = int(a.substr(7))
		if a.begins_with("--back="): back = float(a.substr(7))
		if a == "--check": check = true
	if tracks.is_empty():
		var d := DirAccess.open("res://tracks")
		for t in d.get_directories():
			if FileAccess.file_exists("res://tracks/%s/%s_road.json" % [t, t]): tracks.append(t)
		tracks.sort()
	var ok := true
	for t in tracks:
		var road := TrackRoad.load_json("res://tracks/%s/%s_road.json" % [t, t])
		if road == null: continue
		if road.closed:
			ok = _circuit(road, 2) and ok
			ok = _reverse(road) and ok
			continue
		ok = _finish(road, from) and ok
		ok = _back(road, back) and ok
		ok = _last(road) and ok
		ok = _first(road) and ok
	if check: print("race_end: %s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok or not check else 1)

func _car(road: TrackRoad) -> CarModel:
	var car := CarModel.new()
	car.load_pbs(JSON.parse_string(FileAccess.get_file_as_string("res://cars/DVIPER.json")))
	car.steer_input = false
	car.start_in_gear = true
	car.set_track(road)
	return car

func _place(car: CarModel, road: TrackRoad, seg: int, speed: float) -> void:
	var s := road.start(seg, road.verge_r[road.node(seg)] * 0.5)
	car.heading = s.heading; car.segment = s.segment; car.pos = s.pos
	car.place_on_road(); car.set_speed(speed)

## Lane-keeping driver of full_drive.gd: sets the steering angle while the player drives.
func _drive(car: CarModel, road: TrackRoad) -> void:
	var look := 3 + int(car.v_long / 4.0)
	var ori := -road.heading[road.node(mini(car.segment + look, road.count - 1))]
	var he := wrapf((ori + car.heading) * 256.0 / TAU, -128.0, 128.0)
	var lat := road.lateral(car.segment, car.pos) - 2.0
	car.steer = -clampf(he - lat * 1.5, -27.0, 27.0)

func _finish(road: TrackRoad, from: int) -> bool:
	var car := _car(road); var re := RaceEnd.new(); re.enabled = true
	var fin := RaceEnd.finish_segment(road)
	_place(car, road, fin - from, 60.0)
	var t := 0; var taken := -1; var v_taken := 0.0; var stop := -1; var nan := false; var below := 0.0
	var turn_ticks := 0
	while t < 30 * 120:
		if re.state == 0: _drive(car, road)
		re.tick(car, 1.0, 0.0, 0.0)
		t += 1
		if taken < 0 and re.state != 0: taken = car.segment; v_taken = car.v_long
		if re.state == 1: turn_ticks += 1
		# a crashed car is the crash body (a box that may lie on its side: its bottom centre dips below the road)
		if not car.crashed: below = minf(below, car.height - car.road_height)
		if is_nan(car.pos.x) or is_nan(car.height) or is_nan(car.heading): nan = true; break
		if taken >= 0 and not car.crashed and car.vel.length() < 0.3: stop = t; break
	var n := road.node(car.segment)
	var ang := rad_to_deg(absf(wrapf(road.heading[n] - car.heading, -PI, PI)))
	var good := stop > 0 and car.segment < road.count - 2 and re.void_resets == 0 and not nan and below >= -0.001
	print("%s finish: line %d, taken over at %d (%.0f km/h), handbrake turn %d ticks, stopped after %.1f s on segment %d/%d (%d before the end), %.0f° to the road, crashes %d, resets %d, NaN %s, min height-road %.3f: %s" % [
		road.track_name, fin, taken, v_taken * 3.6, turn_ticks, stop / 30.0, car.segment, road.count - 1,
		road.count - 1 - car.segment, ang, car.crash_count, re.void_resets, nan, below, "ok" if good else "BAD"])
	return good

## Rolling backwards in neutral from segment 20 at `speed` m/s (--back=, default 30): below segment 12 the game takes over and holds
## z >= 18 m.
func _back(road: TrackRoad, speed: float) -> bool:
	var car := _car(road); var re := RaceEnd.new(); re.enabled = true
	_place(car, road, 20, -speed); car.gear = -1; car.auto_shift = false
	var t := 0; var min_z := INF; var nan := false; var stop := -1; var taken := false
	while t < 30 * 60:
		re.tick(car, 0.0, 0.0, 0.0)
		t += 1
		min_z = minf(min_z, car.pos.y)
		taken = taken or re.state != 0
		if is_nan(car.pos.x) or is_nan(car.heading): nan = true; break
		if car.vel.length() < 0.3: stop = t; break
	# the game clamps before the physics tick, which may then move the car back by up to one tick (v × 1.25 / 30)
	var good := taken and stop > 0 and min_z >= RaceEnd.START_MIN_Z - speed * 1.25 / 30.0 - 0.001 and not nan \
			and re.void_resets == 0
	print("%s start: taken over %s, stopped after %.1f s on segment %d, min z %.2f m, NaN %s: %s" % [
		road.track_name, taken, stop / 30.0, car.segment, min_z, nan, "ok" if good else "BAD"])
	return good

## Race simulation off (the default): drives on until the end of the data. Expect one reset to the start (car
## reset: START_NODE, standing), at most VOID_MARGIN plus one tick of travel past the end, no take-over, no NaN.
func _void(road: TrackRoad, re: RaceEnd, car: CarModel, drive: bool, thr: float, past: Callable) -> Dictionary:
	var over := -INF; var nan := false; var below := 0.0; var taken := false; var t := 0
	var v_max := 0.0
	while t < 30 * 120 and re.void_resets == 0:
		if drive: _drive(car, road)
		v_max = maxf(v_max, car.vel.length())
		re.tick(car, thr, 0.0, 0.0)
		t += 1
		taken = taken or re.state != 0
		if re.void_resets == 0:
			over = maxf(over, past.call(car))
			below = minf(below, car.height - car.road_height)
		if is_nan(car.pos.x) or is_nan(car.height) or is_nan(car.heading): nan = true; break
	var start := _car(road)       # where R puts the car
	var at_start := car.pos.distance_to(start.pos) < 0.01 and car.segment == start.segment and car.vel.length() == 0.0
	var good := re.void_resets == 1 and at_start and not taken and not nan and below >= -0.001 \
			and over <= RaceEnd.VOID_MARGIN + 0.001
	return {"good": good, "t": t, "over": over, "nan": nan, "below": below, "taken": taken, "at_start": at_start,
			"v": v_max}

## Full throttle into the last node with the race simulation off.
func _last(road: TrackRoad) -> bool:
	var car := _car(road); var re := RaceEnd.new()
	_place(car, road, road.count - 40, 40.0)
	var last := road.count - 1
	var h := road.heading[last - 1]
	var end := Vector2(road.pos[last].x, road.pos[last].z)
	var r := _void(road, re, car, true, 1.0, func(c: CarModel) -> float:
		return (c.pos - end).dot(Vector2(sin(h), cos(h))))
	print("%s last node: reset after %.1f s (%.0f km/h), furthest %.2f m past it before, back at the start %s, take-over %s, NaN %s, min height-road %.3f: %s" % [
		road.track_name, r.t / 30.0, r.v * 3.6, r.over, r.at_start, r.taken, r.nan, r.below, "ok" if r.good else "BAD"])
	return r.good

## Rolling backwards in neutral from segment 20 past node 0 with the race simulation off.
func _first(road: TrackRoad) -> bool:
	var car := _car(road); var re := RaceEnd.new()
	_place(car, road, 20, -30.0); car.gear = -1; car.auto_shift = false
	var r := _void(road, re, car, false, 0.0, func(c: CarModel) -> float: return -road.along(0, c.pos))
	print("%s node 0: reset after %.1f s, furthest %.2f m behind it before, back at the start %s, take-over %s, NaN %s, min height-road %.3f: %s" % [
		road.track_name, r.t / 30.0, r.over, r.at_start, r.taken, r.nan, r.below, "ok" if r.good else "BAD"])
	return r.good

## Circuits: the player's car over the line `laps` times, put back 30 nodes before it each time (race lap counter kept).
## Expect no take-over before the last crossing, then status 2 (finished, a finish time), the take-over within
## TAKE_MAX segments past the line and a stop.
const TAKE_MAX := 4
func _circuit(road: TrackRoad, laps: int) -> bool:
	var car := _car(road); var re := RaceEnd.new(); re.enabled = true
	var race := RaceOrder.new(); race.laps = laps; race.setup(road, [car]); re.race = race
	var t := 0; var early := false; var taken := -1; var stop := -1; var nan := false; var lap_after := []
	for k in laps:
		_place(car, road, road.count - 30, 50.0); race.racer(car).prev_seg = car.segment
		var t0 := t
		while t - t0 < 30 * 30:
			if re.state == 0: _drive(car, road)
			re.tick(car, 1.0, 0.0, 0.0)
			t += 1
			race.update(float(t) / 30.0)
			if is_nan(car.pos.x) or is_nan(car.heading): nan = true; break
			if re.state != 0:
				if k < laps - 1: early = true
				elif taken < 0: taken = car.segment
			if k < laps - 1 and car.segment > 40 and car.segment < road.count / 2: break     # well past the line
			if k == laps - 1 and taken >= 0 and not car.crashed and car.vel.length() < 0.3: stop = t; break
		lap_after.append(race.lap_of(car))
	var e := race.racer(car)
	var good := not early and not nan and taken >= 0 and taken <= TAKE_MAX and stop > 0 and e.finished() \
		and lap_after == range(2, laps + 2) and re.car_status(car) == 2
	print("%s circuit, %d laps: lap counter after each crossing %s, take-over before the last %s, finished %s (race time %.1f s), taken over on segment %d, stopped %s, NaN %s: %s" % [
		road.track_name, laps, str(lap_after), early, e.finished(), e.finish, taken, stop > 0, nan, "ok" if good else "BAD"])
	return good

## Circuits: forwards, backwards, forwards over the line (the car put node by node), then a whole lap (see the top).
var _rv_t := 0.0
var _rv_jump := 0.0
func _rv_put(road: TrackRoad, car: CarModel, seg: int) -> void:
	var st := road.start(seg, 0.0); car.segment = seg; car.pos = st.pos; car.heading = st.heading

func _rv_walk(road: TrackRoad, car: CarModel, race: RaceOrder, segs: Array) -> void:
	var e := race.racer(car)
	for sg: int in segs:
		var p0 := e.progress
		_rv_put(road, car, sg); _rv_t += 1.0; race.update(_rv_t)
		_rv_jump = maxf(_rv_jump, absf(e.progress - p0))

func _reverse(road: TrackRoad) -> bool:
	var car := _car(road)
	var race := RaceOrder.new(); race.laps = 3
	var n := road.count
	_rv_t = 0.0; _rv_jump = 0.0
	_rv_put(road, car, n - 3); race.setup(road, [car])
	var e := race.racer(car)
	_rv_walk(road, car, race, [n - 2, n - 1, 0, 1])          # forwards over the line: lap 2
	var lap1 := e.lap; var start1 := e.lap_start(); var splits1 := e.splits.size()
	_rv_walk(road, car, race, [0, n - 1, n - 2])             # back over it
	var lap_back := e.lap; var start_back := e.lap_start(); var splits_back := e.splits.size()
	_rv_walk(road, car, race, [n - 1, 0, 1, 2])              # forwards again
	var lap_again := e.lap; var start_again := e.lap_start(); var splits_again := e.splits.size()
	var same := lap1 == 2 and lap_back == 2 and lap_again == 2 and start_back == start1 and start_again == start1 \
		and splits_back == splits1 and splits_again == splits1
	var segs: Array = []
	for k in range(3, n): segs.append(k)
	segs.append_array([0, 1])
	_rv_walk(road, car, race, segs)                          # a whole lap: lap 3, its time recorded
	var lap_ok := e.lap == 3 and e.splits.size() == 2 and e.lap_time(2) > 0.0 and not e.finished()
	var good := same and lap_ok and _rv_jump <= 2.0
	print("%s lap runs through: forwards lap %d (lap start %.0f, splits %d), backwards %d (%.0f, %d), forwards again %d (%.0f, %d), a whole lap then %d (its time %.0f), largest progress step %.2f nodes: %s" % [
		road.track_name, lap1, start1, splits1, lap_back, start_back, splits_back, lap_again, start_again, splits_again,
		e.lap, e.lap_time(2), _rv_jump, "ok" if good else "BAD"])
	return good
