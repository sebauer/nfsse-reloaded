extends SceneTree
# The ends of the open roads (race_end.gd): full throttle over the finish line, then the game's take-over
# (0x10180) must stop the car before the last node; and rolling back past the start area.
# Per open road: takeover segment, ticks to standstill, stopping segment, angle to the road, ends held, NaN.
# --track=AL1 (default: every track in res://tracks with an open road) --from=<segments before the finish, 60>
# --back=<m/s, 30>
# Third run: without the take-over the car is held at the last node.
# --check: PASS if every run stops before the last node, never below the road, no NaN.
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
		if road == null or road.closed: continue
		ok = _finish(road, from) and ok
		ok = _back(road, back) and ok
		ok = _last(road) and ok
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
	var car := _car(road); var re := RaceEnd.new()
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
		below = minf(below, car.height - car.road_height)
		if is_nan(car.pos.x) or is_nan(car.height) or is_nan(car.heading): nan = true; break
		if taken >= 0 and car.vel.length() < 0.3: stop = t; break
	var n := road.node(car.segment)
	var ang := rad_to_deg(absf(wrapf(road.heading[n] - car.heading, -PI, PI)))
	var good := stop > 0 and car.segment < road.count - 2 and re.end_stops == 0 and not nan and below >= -0.001
	print("%s finish: line %d, taken over at %d (%.0f km/h), handbrake turn %d ticks, stopped after %.1f s on segment %d/%d (%d before the end), %.0f° to the road, end stops %d, NaN %s, min height-road %.3f: %s" % [
		road.track_name, fin, taken, v_taken * 3.6, turn_ticks, stop / 30.0, car.segment, road.count - 1,
		road.count - 1 - car.segment, ang, re.end_stops, nan, below, "ok" if good else "BAD"])
	return good

## Rolling backwards in neutral from segment 20 at `speed` m/s (--back=, default 30): below segment 12 the game takes over and holds
## z >= 18 m.
func _back(road: TrackRoad, speed: float) -> bool:
	var car := _car(road); var re := RaceEnd.new()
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
	var good := taken and stop > 0 and min_z >= RaceEnd.START_MIN_Z - speed * 1.25 / 30.0 - 0.001 and not nan
	print("%s start: taken over %s, stopped after %.1f s on segment %d, min z %.2f m, NaN %s: %s" % [
		road.track_name, taken, stop / 30.0, car.segment, min_z, nan, "ok" if good else "BAD"])
	return good

## Without the take-over (RaceEnd.enabled = false) at full throttle into the last node: Reloaded holds the car there.
func _last(road: TrackRoad) -> bool:
	var car := _car(road); var re := RaceEnd.new(); re.enabled = false
	_place(car, road, road.count - 40, 40.0)
	var over := -INF; var nan := false; var below := 0.0
	for t in 30 * 90:
		_drive(car, road)
		re.tick(car, 1.0, 0.0, 0.0)
		over = maxf(over, road.along(road.count - 2, car.pos) - road.along(road.count - 2, Vector2(road.pos[road.count - 1].x, road.pos[road.count - 1].z)))
		below = minf(below, car.height - car.road_height)
		if is_nan(car.pos.x) or is_nan(car.height) or is_nan(car.heading): nan = true; break
	var good := re.end_stops > 0 and over <= 0.001 and not nan and below >= -0.001
	print("%s last node: held %d ticks, furthest %.3f m past it, NaN %s, min height-road %.3f: %s" % [
		road.track_name, re.end_stops, over, nan, below, "ok" if good else "BAD"])
	return good
