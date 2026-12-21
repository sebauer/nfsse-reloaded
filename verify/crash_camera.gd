extends SceneTree
# Crash camera (crash_camera.gd, the game's 0x6324c / 0x14de8 / 0x14b00 and modes 10, 11, 13), headless, no scene:
# 1. the attitude limits of 0x14de8 (heading ±0x1e0000 excluded, |pitch|, |roll| <= 0x240000);
# 2. a crash on AL1 (50 m/s, 40° into the right wall) in the cockpit view: mode 13 while the attitude is bad, the
#    view key refused while the timer runs, back through mode 10 (which ends in mode 0) once the crash is over;
#    the same in the chase view 3 comes back to 3 directly;
# 3. a full AL1 drive (full_drive.gd's driver, throttle 0.9) in the cockpit view never leaves mode 0. (At full throttle
#    that driver spins the car around nodes 1128 ... 1223: there the game's camera rightly goes to mode 13.)
# 2 and 3 run with the classic camera (the game's attitude check) and without it (Reloaded's default: only the crash
# mode switches). Without it also: 4. the car turned 120° at 5 m/s (no crash) stays in mode 0 and the view key works;
# 5. the full AL1 drive at full throttle (with the spin) never leaves mode 0 unless the car crashes.
# --check: PASS / FAIL. --in=JSON --out=TXT: attitude_ok of [heading_g, node_g, pitch_g, roll_g] cases, one 0 / 1 per
# line (verify/emu/crash_cam.py).
func _init() -> void:
	var src := ""; var dst := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--in="): src = a.substr(5)
		if a.begins_with("--out="): dst = a.substr(6)
	if src != "":
		var out := ""
		for c in JSON.parse_string(FileAccess.get_file_as_string(src)):
			out += "%d\n" % int(CrashCamera.attitude_ok(int(c[0]), int(c[1]), int(c[2]), int(c[3])))
		FileAccess.open(dst, FileAccess.WRITE).store_string(out)
		quit(); return
	var ok := true
	# 1. limits
	var L := [[0x1dffff, 0, 0, 0, true], [0x1e0000, 0, 0, 0, false], [-0x1dffff, 0, 0, 0, true], [-0x1e0000, 0, 0, 0, false],
		[0xfe2001, 0, 0, 0, true], [0x10000, 0xff0000, 0, 0, true], [0x800000, 0, 0, 0, false],
		[0, 0, 0x240000, 0, true], [0, 0, 0x240001, 0, false], [0, 0, -0x240000, 0, true], [0, 0, 0, -0x240001, false]]
	var lim := 0
	for c in L:
		if CrashCamera.attitude_ok(c[0], c[1], c[2], c[3]) == c[4]: lim += 1
	print("attitude limits: %d/%d as 0x14de8" % [lim, L.size()])
	ok = ok and lim == L.size()
	var data = JSON.parse_string(FileAccess.get_file_as_string("res://cars/DVIPER.json"))
	var road := TrackRoad.load_json("res://tracks/AL1/AL1_road.json")
	for classic in [true, false]:
		ok = _crash_and_drive(data, road, classic) and ok
	# 4. no classic camera: a car facing the wrong way without a crash keeps its view
	var car := _car(data, road)
	car.heading = road.heading[road.node(car.segment)] - deg_to_rad(120.0)
	car.set_speed(5.0)
	var cc := CrashCamera.new(); cc.reset(car, 0)
	var other := 0; var keys := 0
	for t in 90:
		car._tick(0.0, 0.0, 0.0); cc.tick(car, road)
		if cc.mode != 0: other += 1
	if cc.view_key(car, road): keys += 1
	print("reimagined, wrong way at 5 m/s: attitude %s, %d ticks outside mode 0, %d crashes, view key %s" % [
		"bad" if not CrashCamera.car_ok(car, road) else "ok", other, car.crash_count, "works" if keys == 1 else "refused"])
	ok = ok and not CrashCamera.car_ok(car, road) and other == 0 and car.crash_count == 0 and keys == 1
	# 5. no classic camera: full throttle drive with the spin
	var r5 := _drive(data, road, false, 1.0)
	print("reimagined, full AL1 drive at full throttle (%.1f s): %d ticks outside mode 0, %d ticks with a bad attitude, %d crashes" % r5.slice(0, 4))
	ok = ok and (r5[1] == 0 or r5[3] > 0) and r5[2] > 0
	if OS.get_cmdline_user_args().has("--check"):
		print("crash_camera: %s" % ("PASS" if ok else "FAIL"))
		quit(0 if ok else 1)
		return
	quit()

## 2. and 3. with or without the classic camera.
func _crash_and_drive(data: Dictionary, road: TrackRoad, classic: bool) -> bool:
	var ok := true
	var tag := "classic" if classic else "modern"
	# 2. crash in the cockpit view and in chase view 3
	for view in [0, 3]:
		var car := _car(data, road)
		car.heading = road.heading[road.node(car.segment)] - deg_to_rad(40.0)
		car.set_speed(50.0)
		var cc := CrashCamera.new(); cc.classic = classic; cc.eye_y = float(car.pbs.get("menu_36c", 0.9)); cc.reset(car, view)
		var seq := [view]; var end_tick := -1; var back_tick := -1; var refused := 0; var tried := 0; var road_ticks := 0
		var max_up := -INF
		for t in 30 * 30:
			car._tick(0.0, 0.0, 0.0)
			cc.tick(car, road)
			if cc.mode != seq[-1]: seq.append(cc.mode)
			if car.crash_end != 0 and end_tick < 0: end_tick = t
			if cc.mode == CrashCamera.ROAD:
				road_ticks += 1
				if car.crashed: max_up = maxf(max_up, cc.pos.y - road.height(cc.seg, Vector2(cc.pos.x, cc.pos.z)))
			if cc.timer != 0 and t % 10 == 0:
				tried += 1
				var m := cc.mode; var n := cc.next
				if not cc.view_key(car, road) and cc.mode == m and cc.next == n: refused += 1
			if back_tick < 0 and seq.size() > 2 and cc.mode != CrashCamera.ROAD: back_tick = t
			if end_tick >= 0 and t > end_tick + 60: break
		var want := [0, 13, 10, 0] if view == 0 else [3, 13, 3]
		var good: bool = seq == want and end_tick >= 0 and back_tick >= 0 and back_tick <= end_tick + 1 \
				and tried > 0 and refused == tried and max_up <= CrashCamera.CLAMP_UP + 1e-3
		print(tag + ", crash in view %d: modes %s (expect %s), crash over on tick %d, back on tick %d, %d ticks in mode 13, view key refused %d/%d, highest %.2f m above the road" % [
			view, str(seq), str(want), end_tick, back_tick, road_ticks, refused, tried, max_up])
		ok = ok and good
	# 3. full AL1 drive in the cockpit view (throttle 0.9: no spin)
	var r3 := _drive(data, road, classic, 0.9)
	print(tag + ", full AL1 drive (%.1f s): %d ticks outside mode 0, %d ticks with a bad attitude, %d crashes" % r3.slice(0, 4))
	return ok and r3[1] == 0 and r3[4]

## full_drive.gd's driver over AL1 in the cockpit view: [seconds, ticks outside mode 0, bad attitude ticks, crashes,
## reached the end].
func _drive(data: Dictionary, road: TrackRoad, classic: bool, throttle: float) -> Array:
	var car := _car(data, road)
	var cc := CrashCamera.new(); cc.classic = classic; cc.reset(car, 0)
	var other := 0; var t := 0; var bad := 0
	while t < 30 * 900:
		var look := 3 + int(car.v_long / 4.0)
		var ori := -road.heading[road.node(mini(car.segment + look, road.count - 1))]
		var he := wrapf((ori + car.heading) * 256.0 / TAU, -128.0, 128.0)
		var lat := road.lateral(car.segment, car.pos) - 2.0
		car.steer = -clampf(he - lat * 1.5, -27.0, 27.0)
		car._tick(throttle, 0.0, 0.0)
		cc.tick(car, road)
		t += 1
		if cc.mode != 0: other += 1
		if not CrashCamera.car_ok(car, road): bad += 1
		if car.segment >= road.count - 3: break
	return [t / 30.0, other, bad, car.crash_count, car.segment >= road.count - 3]

func _car(data: Dictionary, road: TrackRoad) -> CarModel:
	var car := CarModel.new()
	car.steer_input = false
	car.start_in_gear = true
	car.load_pbs(data)
	car.set_track(road)
	return car
