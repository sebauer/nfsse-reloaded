extends SceneTree
# Headless drive of the AI driver (ai_driver.gd, stage 1): the car drives by itself through the driver inputs only.
# Default (and --check): Viper on AL1 from the start to the stop past the finish, then one lap of TR1 (a circuit),
# each from a standing start beside the player's grid place (TR1 skipped if it is not exported). Prints time, wall
# ticks, air ticks, recoveries, top speed, mean distance from the line, steering reversals.
#   --track=<T> (only this track)  --car=<CAR>  --strength=<0.3..1>  --laps=<n> (circuits)  --cal (print the
#   calibration)  --trace (per-second log)
# --check: PASS if each run reaches its end (AL1: stopped past the finish; TR1: one lap) without NaN, at most
# WALL_MAX wall ticks and no recovery.
const WALL_MAX := 5

func _init() -> void:
	var tracks: Array[String] = ["AL1", "TR1"]; var car_id := "DVIPER"; var strength := 0.85; var laps := 1
	var args := OS.get_cmdline_user_args()
	for a in args:
		if a.begins_with("--track="): tracks = [a.substr(8)]
		if a.begins_with("--car="): car_id = a.substr(6).to_upper()
		if a.begins_with("--strength="): strength = float(a.substr(11))
		if a.begins_with("--laps="): laps = int(a.substr(7))
	var pbs: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://cars/%s.json" % car_id))
	var t0 := Time.get_ticks_msec()
	var cal := AiDriver.calibrate(pbs)
	if args.has("--cal"):
		print("calibration %s (%d ms): top %.1f m/s" % [car_id, Time.get_ticks_msec() - t0, cal.vtop])
		for i in AiDriver.CAL_SPEEDS.size():
			print("  v %4.0f  lat %5.1f  brake %5.1f  gain %6.3f" % [AiDriver.CAL_SPEEDS[i], cal.lat[i], cal.brake[i], cal.gain[i]])
	var ok := true
	for track in tracks:
		ok = _run(track, pbs, strength, laps, args.has("--trace")) and ok
	if args.has("--check"):
		print("ai_drive: %s (expect each run to reach its end, no NaN, wall ticks <= %d, no recovery)" % ["PASS" if ok else "FAIL", WALL_MAX])
		quit(0 if ok else 1)
		return
	quit()

func _run(track: String, pbs: Dictionary, strength: float, laps: int, trace: bool) -> bool:
	var road := TrackRoad.load_json("res://tracks/%s/%s_road.json" % [track, track])
	if road == null:
		print("%s: not exported, skipped" % track)
		return track != "AL1"
	var car := CarModel.new()
	car.load_pbs(pbs)
	car.set_track(road)                     # the player's grid place (START_NODE, right lane)
	# beside the player's place, as main.gd --opponent puts it
	Opponent.grid(car, road)
	var ai := AiDriver.new()
	ai.setup(car, road, strength)
	ai.start_here()
	var walls := 0; var nan := false; var vmax := 0.0; var air := 0; var t := 0
	var limit := 30 * (400 if not road.closed else 200 * laps)
	var lat_err := 0.0; var lat_n := 0; var flips := 0; var last_rate := 0.0; var prev_steer := 0.0
	while t < limit:
		ai.tick(); t += 1
		if car.wall_side != 0: walls += 1
		if car.air_ticks > 0: air += 1
		vmax = maxf(vmax, car.v_long)
		if car.on_ground and car.v_long > 10.0 and not car.crashed:
			var i := road.node(car.segment)
			lat_err += absf(road.lateral(car.segment, car.pos) - ai.lane[i]); lat_n += 1
			var rate := car.steer - prev_steer
			if absf(rate) > 0.3 and signf(rate) != signf(last_rate): flips += 1
			if absf(rate) > 0.3: last_rate = rate
		prev_steer = car.steer
		if is_nan(car.pos.x) or is_nan(car.v_long) or is_nan(car.heading) or is_nan(car.height):
			nan = true; break
		if trace and t % 30 == 0:
			print("  t %5.1f seg %4d v %5.1f vt %5.1f lat %5.2f lane %5.2f steer %5.1f gear %s thr %d brk %d wall %d" % [
				t / 30.0, car.segment, car.v_long, ai.dbg.get("vt", 0.0), road.lateral(car.segment, car.pos),
				ai.lane[road.node(car.segment)], car.steer, car.gear_name(), car.pedal_pos, car.brake_pos, walls])
		if road.closed and ai.laps >= laps: break
		if not road.closed and ai.finished: break
	var done := ai.laps >= laps if road.closed else ai.finished
	var what := ""
	if road.closed:
		var lt := []
		for l in ai.lap_ticks: lt.append("%.1f s" % (l / 30.0))
		what = "%d lap(s) %s" % [ai.laps, ", ".join(lt)]
	else:
		what = "stopped at segment %d/%d (finish line %d)" % [car.segment, road.count - 1, RaceEnd.finish_segment(road)]
	var ok := done and not nan and walls <= WALL_MAX and ai.recoveries == 0
	print("%s %s strength %.2f: %s in %.1f s, vmax %.1f km/h, wall ticks %d, air ticks %d, recoveries %d, mean line error %.2f m, steering reversals %d, NaN %s" % [
		track, pbs.get("_name", "?"), strength, what, t / 30.0, vmax * 3.6, walls, air, ai.recoveries,
		lat_err / maxf(lat_n, 1.0), flips, nan])
	return ok
