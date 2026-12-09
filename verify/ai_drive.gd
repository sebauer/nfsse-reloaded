extends SceneTree
# Headless drive of the AI driver (ai_driver.gd): the car drives by itself through the driver inputs only.
# Default (and --check): Viper on AL1 from the start to the stop past the finish, then one lap of TR1 (a circuit),
# each from a standing start on the opponent's grid place (Opponent.grid), then the crest checks. A track or car a run
# or check needs that is not exported prints "SKIP <what> (missing <file>)" and counts as a FAIL (no vacuous PASS).
# --all only runs what is exported. Prints time, wall ticks, shoulder ticks (the car's centre past the verge before the finish line; only
# reported), air ticks, recoveries, rejoins (merges back onto the reference after the start's),
# top speed, mean distance from the line, steering reversals, line build time.
#   --track=<T> (only this track)  --car=<CAR>  --strength=<0.3..1>  --laps=<n> (circuits)  --cal (print the
#   calibration)  --trace (per-second log)
#   --all: every exported track (AL22 = AL2 left out: 16) x every car (TRAFFC left out: 8), one line per run and the
#   totals (time, wall ticks before the finish line, shoulder ticks, recoveries, steering reversals); with --check PASS if every run
#   passes as below (the crest checks are not run; the run-in is only reported: it is tuned for the Viper). --cars=A,B,... limits the cars (to split the 128 runs).
#   --behind: the rubber band on with a scripted player always BEHIND_GAP ahead of the AI (the AI behind: k -> +1, the
#   grip boost rb_grip_behind with the profile planned for it and the power on straights; default knobs), to check that
#   the boosted profile drives as cleanly as the plain one.
# --check: PASS if each run reaches its end (AL1: stopped past the finish; TR1: one lap) without NaN, at most
# WALL_MAX wall ticks (open roads: before the finish line; the ticks after it, where the car brakes to a stop wherever
# it gets and may hit a wall, are only reported), at most REVERSALS_MAX steering reversals (a change of the steering
# angle +0x18 by more than 0.3 units per tick against the direction of the last such change, on the ground above 10
# m/s) and no recovery; on open roads the run-in check: over the last RUNIN_NODES nodes (300 m) before the finish
# line the brake pedal stays 0 and the speed drops by at most RUNIN_DROP_MAX, unless the profile there is below the
# speed the car enters with (then the braking is genuine, reported as such); AL1 with the Viper stands within
# STOP_DIST_MAX past the finish line (path travelled; dive and heading off the road there are only printed); and the
# three crest checks pass (crest, crest corner, crest apex).
# Crest check (default tracks only): ZR1 on AL1 up to node 360. Stage 1 braked from 68 to 56 m/s between nodes 320
# and 350 (its lane line ended just past the crest, so the flight check capped the profile there). PASS if the profile
# stays >= CREST_PROFILE_MIN over nodes 320 ... 355 and the car loses at most CREST_DROP_MAX m/s there.
# Crest corner check (default tracks only): ZR1 on AL1 at the default strength from the grid through nodes 640 ... 690,
# a left-hander over a crest. The profile counted the crest's whole grip loss and braked there for nothing (48.4 ->
# 45.6 m/s, brake pedal 34; AiDriver.CREST_LOSS_FREE, 2026-12-08). PASS if the brake pedal stays <= CREST2_BRAKE_MAX
# and the car stays off the shoulder and the walls there.
# Crest apex check (default tracks only): Viper and Supra on AL2 at the default strength from the grid through nodes
# 355 ... 365, a left-hander whose apex lies on a crest. The driver came off the brake to full throttle there, the weight
# transfer and the crest halved the front axle's limit, the front slid and the car ran 3.0 / 3.5 m wide of its line
# (AiDriver.THR_U0, 2026-12-08: 1.0 / 0.9 m). PASS if the car stays within APEX_LINE_MAX of its line there.
const WALL_MAX := 5
const REVERSALS_MAX := 150         # 2026-12-07, direct input + interpolated line direction: AL1 45, TR1 18 (before: 1095 / 408)
const CREST_PROFILE_MIN := 70.0
const CREST_DROP_MAX := 3.0
const APEX_LINE_MAX := 1.4         # m from the line at most over AL2 nodes 355 ... 365 (crest apex check)
const CREST2_BRAKE_MAX := 10       # brake pedal (0 ... 255) at most over AL1 nodes 640 ... 690 (crest corner check)
const RUNIN_NODES := 50            # 300 m before the finish line
const RUNIN_DROP_MAX := 0.5        # m/s
const STOP_DIST_MAX := 250.0       # m past the finish line: AL1 (Viper) stands within this (grip boost after the line)
const BEHIND_GAP := 300.0          # m: --behind, the scripted player's lead (full effect from AiDriver.rb_full)
var behind := false

func _init() -> void:
	var tracks: Array[String] = ["AL1", "TR1"]; var car_id := "DVIPER"; var strength := AiDriver.STRENGTH_DEFAULT; var laps := 1
	var args := OS.get_cmdline_user_args()
	for a in args:
		if a.begins_with("--track="): tracks = [a.substr(8)]
		if a.begins_with("--car="): car_id = a.substr(6).to_upper()
		if a.begins_with("--strength="): strength = float(a.substr(11))
		if a.begins_with("--laps="): laps = int(a.substr(7))
	if not FileAccess.file_exists("res://cars/%s.json" % car_id):
		print("SKIP ai_drive (missing cars/%s.json)" % car_id)
		if args.has("--check"): print("ai_drive: FAIL (missing cars/%s.json)" % car_id)
		quit(1)
		return
	var pbs: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://cars/%s.json" % car_id))
	behind = args.has("--behind")
	if behind: AiDriver.rb_reset()
	if args.has("--all"):
		_all(strength, args)
		return
	var t0 := Time.get_ticks_msec()
	var cal := AiDriver.calibrate(pbs)
	if args.has("--cal"):
		print("calibration %s (%d ms): top %.1f m/s" % [car_id, Time.get_ticks_msec() - t0, cal.vtop])
		for i in AiDriver.CAL_SPEEDS.size():
			print("  v %4.0f  lat %5.1f  brake %5.1f  gain %6.3f" % [AiDriver.CAL_SPEEDS[i], cal.lat[i], cal.brake[i], cal.gain[i]])
	var ok := true
	for track in tracks:
		ok = _run(track, pbs, strength, laps, args.has("--trace")) and ok
	if tracks.size() > 1:
		ok = _crest() and ok
		ok = _crest_corner(strength) and ok
		ok = _crest_apex(strength) and ok
	if args.has("--check"):
		print("ai_drive: %s (expect each run to reach its end, no NaN, wall ticks <= %d, steering reversals <= %d, no recovery; crest checks)" % ["PASS" if ok else "FAIL", WALL_MAX, REVERSALS_MAX])
		quit(0 if ok else 1)
		return
	quit()

## --all: every track x every car, totals.
func _all(strength: float, args: PackedStringArray) -> void:
	var tracks: Array[String] = []
	for d in DirAccess.get_directories_at("res://tracks"):
		if d != "AL22" and FileAccess.file_exists("res://tracks/%s/%s_road.json" % [d, d]): tracks.append(d)
	var cars: Array[String] = []
	for f in DirAccess.get_files_at("res://cars"):
		if f.ends_with(".json") and f != "TRAFFC.json": cars.append(f.get_basename())
	for a in args:
		if a.begins_with("--cars="): cars.assign(a.substr(7).to_upper().split(","))
	var ok := true
	_tot = {"t": 0.0, "walls": 0, "sh": 0, "rec": 0, "flips_max": 0, "flips": 0, "ref_max": 0.0, "ref_at": "", "runs": 0, "failed": [], "runin": []}
	for car_id in cars:
		var pbs: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://cars/%s.json" % car_id))
		for track in tracks:
			var good := _run(track, pbs, strength, 1, false)
			if not good: _tot.failed.append("%s %s" % [track, car_id])
			ok = good and ok
	print("ai_drive --all strength %.2f%s: %d runs, %.1f s in all, wall ticks %d, shoulder ticks %d, recoveries %d, steering reversals max %d mean %.0f, max error to the reference %.2f m (%s); failed: %s; run-in braking (reported only): %s" % [
		strength, " (rubber band: AI behind)" if behind else "", _tot.runs, _tot.t, _tot.walls, _tot.sh, _tot.rec, _tot.flips_max, float(_tot.flips) / maxf(_tot.runs, 1.0), _tot.ref_max, _tot.ref_at,
		", ".join(_tot.failed) if not _tot.failed.is_empty() else "none", ", ".join(_tot.runin) if not _tot.runin.is_empty() else "none"])
	if args.has("--check"):
		print("ai_drive: %s (expect each run to reach its end, no NaN, wall ticks <= %d, steering reversals <= %d, no recovery)" % ["PASS" if ok else "FAIL", WALL_MAX, REVERSALS_MAX])
		quit(0 if ok else 1)
		return
	quit()

var _tot := {}                     # --all: totals over the runs

## A track / car a check needs: null / false with a SKIP line when it is not exported (the caller fails).
func _need_road(track: String, what: String) -> TrackRoad:
	var road := TrackRoad.load_json("res://tracks/%s/%s_road.json" % [track, track])
	if road == null: print("SKIP %s (missing tracks/%s/%s_road.json)" % [what, track, track])
	return road

func _need_car(car_id: String, what: String) -> bool:
	if FileAccess.file_exists("res://cars/%s.json" % car_id): return true
	print("SKIP %s (missing cars/%s.json)" % [what, car_id])
	return false

func _crest() -> bool:
	var road := _need_road("AL1", "crest AL1 CZR1")
	if road == null or not _need_car("CZR1", "crest AL1 CZR1"): return false
	var pbs: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://cars/CZR1.json"))
	var car := CarModel.new()
	car.load_pbs(pbs); car.set_track(road); Opponent.grid(car, road, 0.5)
	var ai := AiDriver.new()
	ai.setup(car, road, 0.85); ai.start_here()
	var pmin := INF
	for i in range(320, 356): pmin = minf(pmin, ai.vmax[i])
	var v_in := -1.0; var v_min := INF; var t := 0
	while car.segment <= 360 and t < 30 * 120:
		ai.tick(); t += 1
		if car.segment >= 320 and car.segment <= 355:
			if v_in < 0.0: v_in = car.v_long
			v_min = minf(v_min, car.v_long)
	var ok := v_in > 0.0 and pmin >= CREST_PROFILE_MIN and v_in - v_min <= CREST_DROP_MAX
	print("crest AL1 CZR1 nodes 320-355: profile min %.1f m/s (>= %.0f), speed %.1f in, min %.1f (drop <= %.0f): %s" % [
		pmin, CREST_PROFILE_MIN, v_in, v_min, CREST_DROP_MAX, "ok" if ok else "FAIL"])
	return ok

func _crest_corner(strength: float) -> bool:
	var road := _need_road("AL1", "crest corner AL1 CZR1")
	if road == null or not _need_car("CZR1", "crest corner AL1 CZR1"): return false
	var pbs: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://cars/CZR1.json"))
	var car := CarModel.new()
	car.load_pbs(pbs); car.set_track(road); Opponent.grid(car, road, 0.5)
	var ai := AiDriver.new()
	ai.setup(car, road, strength); ai.start_here()
	var v_in := -1.0; var v_min := INF; var brk := 0; var sh := 0; var walls := 0; var t := 0
	while car.segment <= 690 and t < 30 * 120:
		ai.tick(); t += 1
		if car.segment >= 640 and car.segment <= 690:
			if v_in < 0.0: v_in = car.v_long
			v_min = minf(v_min, car.v_long); brk = maxi(brk, car.brake_pos)
			if car.surface != 0: sh += 1
			if car.wall_side != 0: walls += 1
	var ok := v_in > 0.0 and brk <= CREST2_BRAKE_MAX and sh == 0 and walls == 0
	print("crest corner AL1 CZR1 nodes 640-690: speed %.1f in, min %.1f, %.1f out, brake pedal max %d (<= %d), shoulder ticks %d, wall ticks %d: %s" % [
		v_in, v_min, car.v_long, brk, CREST2_BRAKE_MAX, sh, walls, "ok" if ok else "FAIL"])
	return ok

func _crest_apex(strength: float) -> bool:
	var road := _need_road("AL2", "crest apex AL2")
	if road == null: return false
	var ok := true
	for cid in ["DVIPER", "TSUPRA"]:
		if not _need_car(cid, "crest apex AL2 %s" % cid):
			ok = false
			continue
		var pbs: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://cars/%s.json" % cid))
		var car := CarModel.new()
		car.load_pbs(pbs); car.set_track(road); Opponent.grid(car, road, 0.5)
		var ai := AiDriver.new()
		ai.setup(car, road, strength); ai.start_here()
		var dmax := 0.0; var at := 0; var sh := 0; var walls := 0; var t := 0
		while car.segment <= 365 and t < 30 * 120:
			ai.tick(); t += 1
			if car.segment >= 355 and car.segment <= 365:
				var d := absf(road.lateral(car.segment, car.pos) - ai.line_off[road.node(car.segment)])
				if d > dmax: dmax = d; at = car.segment
				if car.surface != 0: sh += 1
				if car.wall_side != 0: walls += 1
		var good := car.segment > 365 and dmax <= APEX_LINE_MAX and sh == 0 and walls == 0
		print("crest apex AL2 %s nodes 355-365: max distance from the line %.2f m at node %d (<= %.1f), %.1f s to node 365, shoulder ticks %d, wall ticks %d: %s" % [
			cid, dmax, at, APEX_LINE_MAX, t / 30.0, sh, walls, "ok" if good else "FAIL"])
		ok = ok and good
	return ok

func _run(track: String, pbs: Dictionary, strength: float, laps: int, trace: bool) -> bool:
	var road := TrackRoad.load_json("res://tracks/%s/%s_road.json" % [track, track])
	if road == null:
		print("SKIP %s %s (missing tracks/%s/%s_road.json)" % [track, pbs.get("_name", "?"), track, track])
		return false
	var car := CarModel.new()
	car.load_pbs(pbs)
	car.set_track(road)
	# the opponent's grid place (as main.gd --opponent puts it; its random 0 ... 1 m ahead fixed at 0.5)
	Opponent.grid(car, road, 0.5)
	var ai := AiDriver.new()
	ai.setup(car, road, strength)
	ai.rubber = behind
	ai.start_here()
	var g_sum := 0.0; var g_n := 0; var ref_max := 0.0
	var shoulder := 0
	var walls := 0; var nan := false; var vmax := 0.0; var air := 0; var t := 0
	var limit := 30 * (400 if not road.closed else 200 * laps)
	var lat_err := 0.0; var ref_err := 0.0; var lat_n := 0; var flips := 0; var last_rate := 0.0; var prev_steer := 0.0
	# open roads: the run-in to the finish line and the stop after it
	var fin := RaceEnd.finish_segment(road) if not road.closed else -1
	var walls_after := 0; var v_line := -1.0; var ri_in := -1.0; var ri_min := INF; var ri_brk := 0
	var stop_d := 0.0; var lean_max := 0.0; var off_max := 0.0; var prev_pos := car.pos
	var rj0 := 0
	while t < limit:
		if behind:
			var pf := ai.progress + BEHIND_GAP / AiDriver.RB_NODE_LEN
			ai.set_player(fposmod(pf, road.count) if road.closed else pf, maxf(car.v_long, 30.0))
		ai.tick(); t += 1
		if t == 1: rj0 = ai.rejoins       # the start's capture (none when the lazy line holds the grid place)
		if behind and not ai.crossed: g_sum += car.grip_scale; g_n += 1
		if car.surface != 0 and not ai.crossed and v_line < 0.0: shoulder += 1
		if car.wall_side != 0:
			if fin >= 0 and (v_line >= 0.0 or car.segment > fin): walls_after += 1
			else: walls += 1
		if v_line >= 0.0:
			# past the line: the path travelled (stop distance), the body's dive and the heading off the road (spin)
			stop_d += car.pos.distance_to(prev_pos)
			lean_max = maxf(lean_max, absf(car.lean_pitch) / 65536.0 * 360.0 / 256.0)
			off_max = maxf(off_max, absf(rad_to_deg(wrapf(road.heading[road.node(car.segment)] - car.heading, -PI, PI))))
		prev_pos = car.pos
		if fin >= 0 and v_line < 0.0:
			if car.segment > fin: v_line = car.v_long
			elif car.segment >= fin - RUNIN_NODES:
				if ri_in < 0.0: ri_in = car.v_long
				ri_min = minf(ri_min, car.v_long); ri_brk = maxi(ri_brk, car.brake_pos)
		if car.air_ticks > 0: air += 1
		vmax = maxf(vmax, car.v_long)
		if car.on_ground and car.v_long > 10.0 and not car.crashed:
			var i := road.node(car.segment)
			lat_err += absf(road.lateral(car.segment, car.pos) - ai.line_off[i]); ref_err += absf(ai.dbg.get("err", 0.0)); lat_n += 1
			if not ai.crossed: ref_max = maxf(ref_max, absf(ai.dbg.get("err", 0.0)))
			var rate := car.steer - prev_steer
			if absf(rate) > 0.3 and signf(rate) != signf(last_rate): flips += 1
			if absf(rate) > 0.3: last_rate = rate
		prev_steer = car.steer
		if is_nan(car.pos.x) or is_nan(car.v_long) or is_nan(car.heading) or is_nan(car.height):
			nan = true; break
		if trace and t % 30 == 0:
			print("  t %5.1f seg %4d v %5.1f vt %5.1f lat %5.2f line %5.2f steer %5.1f gear %s thr %d brk %d wall %d" % [
				t / 30.0, car.segment, car.v_long, ai.dbg.get("vt", 0.0), road.lateral(car.segment, car.pos),
				ai.line_off[road.node(car.segment)], car.steer, car.gear_name(), car.pedal_pos, car.brake_pos, walls])
		if road.closed and ai.laps >= laps: break
		if not road.closed and ai.finished: break
	var done := ai.laps >= laps if road.closed else ai.finished
	if not _tot.is_empty():
		_tot.t += t / 30.0; _tot.walls += walls; _tot.sh += shoulder; _tot.rec += ai.recoveries; _tot.runs += 1
		_tot.flips += flips; _tot.flips_max = maxi(_tot.flips_max, flips)
		if ref_max > _tot.ref_max: _tot.ref_max = ref_max; _tot.ref_at = "%s %s" % [track, pbs.get("_name", "?")]
	var what := ""
	if road.closed:
		var lt := []
		for l in ai.lap_ticks: lt.append("%.1f s" % (l / 30.0))
		what = "%d lap(s) %s" % [ai.laps, ", ".join(lt)]
	else:
		what = "stopped at segment %d/%d (finish line %d)" % [car.segment, road.count - 1, fin]
	var ok := done and not nan and walls <= WALL_MAX and ai.recoveries == 0 and flips <= REVERSALS_MAX
	if fin >= 0:
		var pmin := INF
		for i in range(fin - RUNIN_NODES, fin + 1): pmin = minf(pmin, ai.vmax[i])
		var needed := pmin < ri_in - RUNIN_DROP_MAX
		var ri_ok := needed or (ri_brk == 0 and ri_in - ri_min <= RUNIN_DROP_MAX)
		print("%s %s run-in to the finish line (nodes %d ... %d): speed %.1f in, min %.1f, %.1f m/s (%.0f km/h) at the line, brake pedal max %d, profile min %.1f%s; wall ticks after the line %d: %s" % [
			track, pbs.get("_name", "?"), fin - RUNIN_NODES, fin, ri_in, ri_min, v_line, v_line * 3.6, ri_brk, pmin,
			" (the profile needs braking)" if needed else "", walls_after, "ok" if ri_ok else "FAIL"])
		# the stop past the line (AL1 with the Viper: within STOP_DIST_MAX)
		var al1v: bool = track == "AL1" and pbs.get("_name", "") == "DVIPER"
		var stop_ok: bool = not al1v or (done and stop_d <= STOP_DIST_MAX)
		print("%s %s stop past the finish line: %.0f m (%.1f nodes), body dive max %.1f deg, heading off the road max %.0f deg%s" % [
			track, pbs.get("_name", "?"), stop_d, stop_d / 6.0, lean_max, off_max,
			(": %s (<= %.0f m)" % ["ok" if stop_ok else "FAIL", STOP_DIST_MAX]) if al1v else ""])
		if not ri_ok and not _tot.is_empty(): _tot.runin.append("%s %s" % [track, pbs.get("_name", "?")]); ri_ok = true
		ok = ok and ri_ok and v_line >= 0.0 and stop_ok
	print("%s %s strength %.2f: %s in %.1f s, vmax %.1f km/h, wall ticks %d, shoulder ticks %d, air ticks %d, recoveries %d, rejoins %d, mean line error %.2f m (to the reference, merges taken out: %.2f m, max %.2f m before the finish line), steering reversals %d, NaN %s, line built in %.0f ms" % [
		track, pbs.get("_name", "?"), strength, what, t / 30.0, vmax * 3.6, walls, shoulder, air, ai.recoveries, ai.rejoins - rj0,
		lat_err / maxf(lat_n, 1.0), ref_err / maxf(lat_n, 1.0), ref_max, flips, nan, ai.build_ms])
	if behind: print("  rubber band (AI behind): mean grip_scale %.3f before the finish line, rb_k at the end %+.2f" % [g_sum / maxf(g_n, 1.0), ai.rb_k])
	return ok
