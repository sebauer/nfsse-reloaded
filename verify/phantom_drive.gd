extends SceneTree
# Phantom collision hunt (TODO.md): drives laps of a circuit (or an open road) with a lane-keeping driver and a
# speed limit from the curvature ahead, and logs every tick where the car is pushed: a heading change that the
# yaw rate does not explain, an abrupt change of the car-frame speeds, a wall tick or a prop hit. Each event gets
# its source: wall (fence type, crash sound or not), prop (sign gate open), roll pull (_roll_pull, 0x41565:
# heading change while |roll| > 3 units) or none.
#   --track=TR1[,TR2,...] (default TR1..TR4)  --lat=-3,0,3 (lane offsets, m right)  --laps=1  --vmax=70
#   --unwrap  make the node headings continuous before driving (shows what a wrapped heading step in
#             _roll_pull would change; CarModel is not touched)
#   --quiet   only the per-track summary
const ROLL_PULL_MIN := 0.5     # degrees per tick of unexplained heading change counted as a push
const DV_MIN := 2.0            # m/s per tick change of v_lat or v_long counted as abrupt

func _init() -> void:
	var tracks := ["TR1", "TR2", "TR3", "TR4"]; var lats := [-3.0, 0.0, 3.0]; var laps := 1; var vmax := 70.0
	var unwrap := false; var quiet := false
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--track="): tracks = Array(a.substr(8).split(","))
		if a.begins_with("--lat="):
			lats = []
			for v in a.substr(6).split(","): lats.append(float(v))
		if a.begins_with("--laps="): laps = int(a.substr(7))
		if a.begins_with("--vmax="): vmax = float(a.substr(7))
		if a == "--unwrap": unwrap = true
		if a == "--quiet": quiet = true
	for t in tracks:
		var road := TrackRoad.load_json("res://tracks/%s/%s_road.json" % [t, t])
		if road == null: print("%s: no road json" % t); continue
		if unwrap: _unwrap(road)
		for lat_t in lats:
			_drive(road, t, lat_t, laps, vmax, quiet)
	quit()

## Continuous headings: each node's heading = previous + wrapped step. Only the seam of a closed road keeps
## a jump of one full turn (where the circuit closes).
func _unwrap(road: TrackRoad) -> void:
	for i in range(1, road.count):
		road.heading[i] = road.heading[i - 1] + wrapf(road.heading[i] - road.heading[i - 1], -PI, PI)

func _drive(road: TrackRoad, t: String, lat_t: float, laps: int, vmax: float, quiet: bool) -> void:
	var car := CarModel.new()
	car.steer_input = false
	car.start_in_gear = true
	car.load_pbs(JSON.parse_string(FileAccess.get_file_as_string("res://cars/DVIPER.json")))
	car.set_track(road)
	var lap := 0; var tick := 0; var last_seg := car.segment; var stuck := 0; var best_prog := 0
	var counts := {"wall": 0, "wall_crash": 0, "prop": 0, "roll_pull": 0, "unexplained": 0}
	var events := []
	var max_pull := 0.0; var max_pull_seg := -1; var last_push := -1000
	while lap < laps and tick < 30 * 600:
		# driver: look ahead by speed, steer to the lane offset; speed from the heading change ahead
		var look := 3 + int(car.v_long / 4.0)
		var ori := -road.heading[road.node(car.segment + look)]
		var he := wrapf((ori + car.heading) * 256.0 / TAU, -128.0, 128.0)
		var lat := road.lateral(car.segment, car.pos) - lat_t
		car.steer = -clampf(he - lat * 1.5, -27.0, 27.0)
		var turn := 0.0
		for k in range(0, 12):
			turn = maxf(turn, absf(road.heading_step(car.segment + k)))
		var radius := 6.1 / maxf(turn, 1e-4)
		var vcap := minf(vmax, sqrt(9.0 * radius))
		var thr := 1.0 if car.v_long < vcap else 0.0
		var brk := 0.6 if car.v_long > vcap + 3.0 else 0.0
		var h0 := car.heading; var vl0 := car.v_lat; var vg0 := car.v_long; var seg0 := car.segment
		var roll0 := car.roll_g
		car._tick(thr, brk, 0.0)
		tick += 1
		var yaw_part := deg_to_rad(car.yaw * CarModel.YAW_UNIT) / CarModel.TICK * CarModel.POS_SCALE
		var resid := rad_to_deg(wrapf(car.heading - h0 - yaw_part, -PI, PI))
		var dvl := car.v_lat - vl0; var dvg := car.v_long - vg0
		var src := []
		if car.wall_side != 0:
			var n := road.node(car.segment)
			var fence := road.fence_l[n] if car.wall_side < 0 else road.fence_r[n]
			src.append("wall %s fence %d%s" % ["L" if car.wall_side < 0 else "R", fence, " CRASH SOUND" if car.wall_crash > 0.0 else " no crash sound"])
			counts.wall += 1
			if car.wall_crash > 0.0: counts.wall_crash += 1
		if car.prop_hit >= 0:
			src.append("prop %d (type %d)" % [car.prop_hit, road.prop_type[car.prop_hit]]); counts.prop += 1
		var pulled := absf(resid) >= ROLL_PULL_MIN and car.wall_side == 0
		if pulled:
			src.append("roll pull (roll %.1f units, heading step %.1f deg seg %d->%d)" % [roll0, rad_to_deg(road.heading[road.node(seg0 + 1)] - road.heading[road.node(seg0)]), seg0, seg0 + 1])
			counts.roll_pull += 1
			if absf(resid) > max_pull: max_pull = absf(resid); max_pull_seg = seg0
		var abrupt := absf(dvl) >= DV_MIN or absf(dvg) >= DV_MIN
		if not src.is_empty(): last_push = tick
		if abrupt and src.is_empty():
			# within 2 s after a push: the car recovering (tyres catching the turned velocity), not a new source
			if tick - last_push <= 60: src.append("aftermath of the push at tick %d" % last_push)
			else: src.append("none"); counts.unexplained += 1
		if pulled or abrupt or car.prop_hit >= 0 or (car.wall_side != 0 and absf(dvl) >= 0.5):
			events.append("  t %5d seg %4d lat %6.2f v %5.1f dv_lat %+6.2f dv_long %+6.2f dheading(unexplained) %+7.2f deg  <- %s" % [
				tick, car.segment, road.lateral(car.segment, car.pos), car.v_long, dvl, dvg, resid, ", ".join(src)])
		# lap counting on closed roads, end of an open road
		if road.closed and last_seg > road.count - 20 and car.segment < 20: lap += 1
		if not road.closed and car.segment >= road.count - 3: break
		if car.segment != last_seg: stuck = 0
		else: stuck += 1
		if stuck > 30 * 15: events.append("  stuck at seg %d" % car.segment); break
		last_seg = car.segment
		if is_nan(car.pos.x) or is_nan(car.heading): events.append("  NaN at tick %d" % tick); break
	print("%s lane %+.1f: %d ticks (%.1f s), laps %d, wall ticks %d (crash sound %d), prop hits %d, roll-pull ticks %d (max %.1f deg/tick at seg %d), abrupt without source (not within 2 s of a push) %d" % [
		t, lat_t, tick, tick / 30.0, lap, counts.wall, counts.wall_crash, counts.prop, counts.roll_pull, max_pull, max_pull_seg, counts.unexplained])
	if not quiet:
		for e in events: print(e)
