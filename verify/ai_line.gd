extends SceneTree
# Headless check of the lazy line (ai_driver.gd "Lazy line", docs/AI_DRIVER.md "Lazy line"): from the opponent's grid
# place (Opponent.grid, forward jitter 0.5 m) with the countdown hold (as ai_start.gd), the Viper on AL1 and CY1:
# - the car holds its grid lane (|lateral - lateral at the green light| <= LANE_TOL m) until the window to the line
#   starts (the first node that needs the line: AiDriver._lazy_need), i.e. while the profile leaves it at full throttle,
#   and first leaves that lane inside the window (not before its start);
# - at the window's end (that node) it is on the line (within LINE_TOL m);
# - no loss against the same start without the lazy line (AiDriver.lazy = false, the old merge from the grid onto the
#   line): time to LATER nodes past the window's end within TIME_TOL s, speed at the window's end within V_TOL m/s;
# - no wall ticks, no recovery, no NaN.
# Prints per run: the lane, the window (start node, end node, length), the largest lane deviation before it, the node
# where the car first leaves the lane, the error to the line at the window's end, the times and speeds with / without.
#   Godot --headless --path . -s res://verify/ai_line.gd -- [--check] [--track=<T>] [--car=<CAR>]
# A track or car that is not exported prints "SKIP <what> (missing <file>)" and counts as a FAIL.
const JITTER := 0.5                # m: the opponent's random forward place, fixed (as ai_start.gd)
const LANE_TOL := 1.0              # m: lane held within this until the window
const LINE_TOL := 0.5              # m: on the line at the window's end
const TIME_TOL := 0.1              # s: time lost against the run without the lazy line
const V_TOL := 1.0                 # m/s: speed at the window's end against the run without
const LATER := 30                  # nodes past the window's end where the time is compared
const MAX_SECONDS := 90.0

func _init() -> void:
	var tracks: Array = ["AL1", "CY1"]; var cars: Array = ["DVIPER"]
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--track="): tracks = [a.substr(8)]
		if a.begins_with("--car="): cars = [a.substr(6).to_upper()]
	var ok := true
	for t in tracks:
		var road := TrackRoad.load_json("res://tracks/%s/%s_road.json" % [t, t])
		if road == null:
			print("SKIP %s (missing tracks/%s/%s_road.json)" % [t, t, t])
			ok = false
			continue
		for c in cars:
			ok = _run(road, c) and ok
	if OS.get_cmdline_user_args().has("--check"):
		print("ai_line: %s (expect from the grid: the lane held within %.1f m until the window to the line starts, left only inside it, on the line within %.1f m at its end; against the start without the lazy line at most %.2f s lost %d nodes past it and the speed at its end within %.1f m/s; no walls, no recovery, no NaN)" % [
			"PASS" if ok else "FAIL", LANE_TOL, LINE_TOL, TIME_TOL, LATER, V_TOL])
		quit(0 if ok else 1)
		return
	quit()

func _run(road: TrackRoad, car_id: String) -> bool:
	if not FileAccess.file_exists("res://cars/%s.json" % car_id):
		print("SKIP %s %s (missing cars/%s.json)" % [road.track_name, car_id, car_id])
		return false
	var pbs: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://cars/%s.json" % car_id))
	var lz := _drive(road, pbs, true, -1)
	if lz.is_empty(): return false
	var off := _drive(road, pbs, false, lz.need)
	var dt: float = lz.t_later - off.t_later
	var dv: float = lz.v_need - off.v_need
	var good: bool = lz.dev <= LANE_TOL and (lz.left < 0 or lz.left >= lz.ws) and absf(lz.err_need) <= LINE_TOL \
		and dt <= TIME_TOL and absf(dv) <= V_TOL and lz.walls == 0 and off.walls == 0 and lz.rec == 0 and not lz.nan
	print("%s %s: lane %+.2f m, window nodes %d ... %d (%.0f m, %.0f m after the grid), lane deviation before it max %.2f m (<= %.1f), lane left at node %s, at the window's end %+.2f m off the line, %.1f m/s (without the lazy line %.1f), node %d after %.2f s (without %.2f, %+.2f s), wall ticks %d / %d, recoveries %d, NaN %s: %s" % [
		road.track_name, car_id, lz.lane, lz.ws, lz.need, lz.len, lz.held, lz.dev, LANE_TOL, str(lz.left) if lz.left >= 0 else "-",
		lz.err_need, lz.v_need, off.v_need, lz.need + LATER, lz.t_later, off.t_later, dt, lz.walls, off.walls, lz.rec, lz.nan,
		"ok" if good else "FAIL"])
	return good

## One start from the grid with the countdown; lazy: the lazy line on. `need` < 0: drive until the first window's end
## + LATER nodes (taken from this run); else from that window end node.
func _drive(road: TrackRoad, pbs: Dictionary, lazy: bool, need: int) -> Dictionary:
	var car := CarModel.new()
	car.load_pbs(pbs); car.set_track(road)
	Opponent.grid(car, road, JITTER)
	var ai := AiDriver.new()
	ai.setup(car, road); ai.lazy = lazy; ai.start_here()
	var hold_ticks: int = Opponent.START_CLOCK / RaceStart.CLOCK_PER_TICK
	var r := {"lane": NAN, "ws": -1, "need": need, "len": 0.0, "held": 0.0, "dev": 0.0, "left": -1, "err_need": NAN,
		"v_need": NAN, "t_later": INF, "walls": 0, "rec": 0, "nan": false}
	var t := 0; var cum0 := 0.0
	while t < hold_ticks + int(MAX_SECONDS * AiDriver.TICK):
		ai.hold = t < hold_ticks
		ai.tick(); t += 1
		var g := t - hold_ticks
		var lat := road.lateral(car.segment, car.pos)
		if g == 0: r.lane = lat; cum0 = ai._line_dist(ai.car_f())
		if g <= 0: continue
		if car.wall_side != 0: r.walls += 1
		if is_nan(car.pos.x) or is_nan(car.v_long): r.nan = true; break
		var seg := car.segment
		if lazy and r.ws < 0:
			if ai.lz_fixed:
				r.ws = seg; r.need = int(ai.lz_need); r.len = ai.lz_len; r.held = ai._line_dist(ai.car_f()) - cum0
			elif not ai.lz_on:
				print("%s: the lazy line is off before its first window (node %d)" % [road.track_name, seg])
				return {}
			else:
				r.dev = maxf(r.dev, absf(lat - r.lane))
		if lazy and r.left < 0 and absf(lat - r.lane) > LANE_TOL: r.left = seg
		if r.need >= 0 and seg >= r.need and is_nan(r.v_need):
			r.v_need = car.v_long; r.err_need = lat - ai.line_off[road.node(seg)]
		if r.need >= 0 and seg >= r.need + LATER:
			r.t_later = g / AiDriver.TICK
			break
	r.rec = ai.recoveries
	return r
