extends SceneTree
# Headless check of the start grid and the AI driver's start (docs/AI_DRIVER.md "Start", "Low-speed steering",
# "Rejoin"; toolkit docs/EXE.md "Start grid").
# 1. Grid: the player's place (CarModel.reset) and the opponent's (Opponent.grid, forward jitter fixed at JITTER)
#    against the EXE's Head To Head table: both on node 20 (the car's segment may read 19: exactly on the node),
#    lateral offsets from the node line (m, + = right) as listed in GRID, within GRID_TOL, heading along the road;
#    the opponent JITTER m further in world z.
# 2. Start: every car on AL1, CY1, TR1, TR3 (those exported) from the opponent's grid place WITH the countdown hold
#    (Opponent.START_CLOCK race clock = 155 ticks, as main.gd with --race): steering at the green light (|+0x18| <=
#    STEER_GREEN_MAX units), steering reversals in the first REV_SECONDS s (a change of +0x18 by more than 0.3 units in
#    a tick against the last such change, any speed; <= REV_MAX), the launch (AiDriver.launch_run, no throttle cap)
#    not ended by the steering (only by LAUNCH_END_V or the first upshift: "launch end" = the speed it ended at), time
#    from the green light to 100 km/h against the car's calibration t_launch_hold (flat ground, same revving; <= +
#    T100_MARGIN s: TR3's grid lies on a 12 ... 22 degree climb, about 0.4 ... 0.8 s slower), no wall ticks in the
#    first DRIVE_SECONDS s, no recovery, no NaN. Prints one table row per run (speed at 1 / 5 / 10 / 20 s after the
#    green light, lateral place at 0 / 3 / 10 s, m right of the node line).
#   Godot --headless --path . -s res://verify/ai_start.gd -- [--check] [--track=<T>] [--car=<CAR>] [--trace]
#   --trace: per-tick log of the first 4 s after the green light (with --track and --car).
# A start track or car that is not exported prints "SKIP <what> (missing <file>)" and counts as a FAIL; the grid
# check covers the exported tracks of GRID and lists the missing ones (SKIP, not a FAIL).
const JITTER := 0.5                # m: the opponent's random forward place, fixed for the check
const GRID_TOL := 0.05             # m
const STEER_GREEN_MAX := 1.0       # units of +0x18 at the green light
const REV_SECONDS := 3.0
const REV_MAX := 3
const T100_MARGIN := 1.0           # s over the flat calibration (AL1 runs downhill: quicker; TR3 uphill: slower)
const DRIVE_SECONDS := 20.0
const CARS := ["DVIPER", "LDIABL", "MRX7", "ANSX", "CZR1", "F512TR", "P911", "TSUPRA"]
# EXE.md "Start grid", Head To Head: [player, opponent] offset from the node line at node 20 (m, + = right)
const GRID := {"AL1": [2.5, -2.5], "AL2": [2.5, -2.5], "AL3": [2.5, -2.5], "CL1": [2.5, -2.5], "CL2": [2.5, -2.5],
	"CL3": [2.5, -2.5], "CY1": [7.5, 2.5], "CY2": [7.5, 2.5], "CY3": [7.5, 2.5], "TR1": [4.5, -4.5], "TR2": [4.0, -4.0],
	"TR3": [2.5, -7.5], "TR4": [3.5, -3.5], "TR5": [7.0, -7.0], "TR6": [3.0, -3.0], "TR7": [3.0, -3.0]}

func _init() -> void:
	var tracks: Array = ["AL1", "CY1", "TR1", "TR3"]; var cars: Array = CARS
	var args := OS.get_cmdline_user_args()
	for a in args:
		if a.begins_with("--track="): tracks = [a.substr(8)]
		if a.begins_with("--car="): cars = [a.substr(6).to_upper()]
	var ok := _grid()
	print("track car     green  rev  launch end  t100 (cal)     v 1s   5s   10s  20s m/s  lat 0 / 3 / 10 s      wall rec")
	for t in tracks:
		var road := TrackRoad.load_json(GamePaths.road_json(t))
		if road == null:
			print("SKIP start %s (missing gamedata/tracks/%s/%s_road.json)" % [t, t, t])
			ok = false
			continue
		for c in cars:
			ok = _start(road, c, args.has("--trace")) and ok
	if args.has("--check"):
		print("ai_start: %s (expect the grid places of the EXE within %.2f m; at the green light |steer| <= %.1f, <= %d steering reversals in %.0f s, the launch not ended by steering, 100 km/h within the calibration + %.1f s, no wall ticks in %.0f s, no recovery, no NaN)" % [
			"PASS" if ok else "FAIL", GRID_TOL, STEER_GREEN_MAX, REV_MAX, REV_SECONDS, T100_MARGIN, DRIVE_SECONDS])
		quit(0 if ok else 1)
		return
	quit()

## Grid places of every exported track against GRID.
func _grid() -> bool:
	if not FileAccess.file_exists(GamePaths.car_json("DVIPER")):
		print("SKIP grid (missing gamedata/cars/DVIPER.json)")
		return false
	var pbs: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(GamePaths.car_json("DVIPER")))
	var ok := true
	var rows := []
	var missing := []
	for t: String in GRID:
		var road := TrackRoad.load_json(GamePaths.road_json(t))
		if road == null:
			missing.append(t)
			continue
		var pl := CarModel.new(); pl.load_pbs(pbs); pl.set_track(road)
		var op := CarModel.new(); op.load_pbs(pbs); op.set_track(road); Opponent.grid(op, road, JITTER)
		var n := CarModel.START_NODE
		var jit := Vector2(0.0, JITTER)                     # the EXE's random 0 ... 1 m is added to world z
		var lp := road.lateral(n, pl.pos); var lo := road.lateral(n, op.pos - jit)
		var exp: Array = GRID[t]
		var want_p: Vector2 = road.start(n, exp[0]).pos; var want_o: Vector2 = road.start(n, exp[1]).pos + jit
		var good := absi(pl.segment - n) <= 1 and pl.pos.distance_to(want_p) <= GRID_TOL and op.pos.distance_to(want_o) <= GRID_TOL \
			and absf(wrapf(pl.heading - road.heading[n], -PI, PI)) < 1e-4 and absf(wrapf(op.heading - road.heading[n], -PI, PI)) < 1e-4
		ok = ok and good
		rows.append("%s %+.2f / %+.2f (EXE %+.1f / %+.1f)%s" % [t, lp, lo, exp[0], exp[1], "" if good else " FAIL (seg %d, %.2f / %.2f m off)" % [pl.segment, pl.pos.distance_to(want_p), op.pos.distance_to(want_o)]])
	print("grid (player / opponent, m right of node %d): %s" % [CarModel.START_NODE, ", ".join(rows)])
	if not missing.is_empty(): print("SKIP grid %s (missing gamedata/tracks/<T>/<T>_road.json)" % ", ".join(missing))
	if rows.is_empty(): ok = false
	return ok

func _start(road: TrackRoad, car_id: String, trace: bool) -> bool:
	if not FileAccess.file_exists(GamePaths.car_json(car_id)):
		print("SKIP start %s %s (missing gamedata/cars/%s.json)" % [road.track_name, car_id, car_id])
		return false
	var pbs: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(GamePaths.car_json(car_id)))
	var car := CarModel.new()
	car.load_pbs(pbs); car.set_track(road)
	Opponent.grid(car, road, JITTER)
	var ai := AiDriver.new()
	ai.setup(car, road, 0.85); ai.start_here()
	var hold_ticks: int = Opponent.START_CLOCK / RaceStart.CLOCK_PER_TICK
	var t := 0; var green_steer := 0.0; var hold_steer := 0.0
	var flips := 0; var last_rate := 0.0; var prev_steer := 0.0
	var t100 := -1.0; var walls := 0; var nan := false; var v_launch := -1.0; var was_launch := false; var gear_launch := -9
	var vs := {}; var lats := {}
	var n_ticks := hold_ticks + int(DRIVE_SECONDS * AiDriver.TICK)
	while t < n_ticks:
		ai.hold = t < hold_ticks
		ai.tick(); t += 1
		if was_launch and not ai.launch_run and v_launch < 0.0: v_launch = car.v_long; gear_launch = car.gear
		was_launch = ai.launch_run
		var g := t - hold_ticks                  # ticks since the green light (the opponent's start)
		if g <= 0:
			hold_steer = maxf(hold_steer, absf(car.steer))
			if g == 0: green_steer = car.steer
		else:
			var rate := car.steer - prev_steer
			if g <= int(REV_SECONDS * AiDriver.TICK) and absf(rate) > 0.3:
				if last_rate != 0.0 and signf(rate) != signf(last_rate): flips += 1
				last_rate = rate
			if t100 < 0.0 and car.v_long >= AiDriver.LAUNCH_V: t100 = g / AiDriver.TICK
			if car.wall_side != 0: walls += 1
			for s in [1, 3, 5, 10, 20]:
				if g == s * int(AiDriver.TICK):
					vs[s] = car.v_long; lats[s] = road.lateral(car.segment, car.pos)
			if trace and g <= 4 * int(AiDriver.TICK):
				print("  g %3d v %5.2f steer %6.2f eff %6.2f thr %3d brk %3d gear %s lat %5.2f line %5.2f err %+5.2f rj %+5.2f launch %s/%s" % [
					g, car.v_long, car.steer, car.steer_eff, car.pedal_pos, car.brake_pos, car.gear_name(),
					road.lateral(car.segment, car.pos), ai.line_off[road.node(car.segment)], ai.dbg.get("err", 0.0),
					ai.dbg.get("rejoin", 0.0), ai.launching, ai.launch_run])
				if g <= 2: print("    psi %.4f kff %.4f kd %.4f" % [ai.dbg.psi, ai.dbg.kff, ai.dbg.kd])
		if g == 0: lats[0] = road.lateral(car.segment, car.pos)
		prev_steer = car.steer
		if is_nan(car.pos.x) or is_nan(car.v_long) or is_nan(car.heading): nan = true; break
	var cal: Dictionary = ai.cal
	var t_cal: float = cal.get("t_launch_hold", INF)
	var launch_ok := v_launch >= AiDriver.LAUNCH_END_V - 0.5 or gear_launch > 0
	var good := absf(green_steer) <= STEER_GREEN_MAX and flips <= REV_MAX and t100 > 0.0 and t100 <= t_cal + T100_MARGIN and launch_ok \
		and walls == 0 and ai.recoveries == 0 and not nan
	print("%-5s %-7s %+5.1f  %3d  %5.1f m/s   %4.2f (%4.2f)   %5.1f %4.1f %4.1f %4.1f      %+5.2f / %+5.2f / %+5.2f  %4d %3d%s" % [
		road.track_name, car_id, green_steer, flips, v_launch, t100, t_cal, vs.get(1, NAN), vs.get(5, NAN), vs.get(10, NAN),
		vs.get(20, NAN), lats.get(0, NAN), lats.get(3, NAN), lats.get(10, NAN), walls, ai.recoveries,
		"" if good else "  FAIL (hold max %.1f)" % hold_steer])
	return good
