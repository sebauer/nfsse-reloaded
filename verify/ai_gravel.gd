extends SceneTree
# Headless check of the AI's gravel exit (ai_driver.gd "Gravel exit", docs/AI_DRIVER.md "Gravel exit"): the AI (Viper,
# the default strength) drives its line on AL1, then it is put sideways onto the left shoulder (centre PUT_LAT m beyond
# the verge, heading along the road, the speed kept) and told of a contact (AiDriver.contact(), as if pushed there:
# the reference follows the car, then merges back). Cases: on the straight (nodes 220 ..., racing line 1.3 m from the
# left verge) and before the right-hander at node 1055 (nodes 1020 ..., its outside), at 80, 150 and 220 km/h.
# Per case: the time on the shoulder (CarModel.surface != 0) after the put, the speed loss (the largest shortfall
# against the AI's own run without the put over WINDOW s, the same ticks) and the time lost by the end of the window
# (the distance behind that run / its speed). Expect: the shoulder left within SHOULDER_MAX s, no spin (the heading
# within SPIN_DEG of the road's), no wall ticks, no NaN, no recovery.
#   Godot --headless --path . -s res://verify/ai_gravel.gd -- [--check] [--trace] [--case=straight|corner]
const SETTLE_TICKS := 30
const WINDOW := 6.0                # s after the put
const PUT_LAT := 1.3               # m beyond the verge (car centre): on the shoulder, the car's side 0.3 m from it (barrier 3 m out)
const SPEEDS := [80.0, 150.0, 220.0]   # km/h
const SHOULDER_MAX := 1.0          # s on the shoulder at most
const SPIN_DEG := 25.0             # heading against the road at most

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
	if not ok: print("ai_gravel: gamedata/tracks/AL1 missing")
	else:
		for kmh: float in SPEEDS:
			if only in ["", "straight"]: ok = _case("straight", 214, kmh) and ok
		for kmh: float in SPEEDS:
			if only in ["", "corner"]: ok = _case("corner 1055", 1014, kmh) and ok
	if args.has("--check"):
		print("ai_gravel: %s (expect: put onto the left shoulder at 80 / 150 / 220 km/h on the AL1 straight and before the right-hander at 1055: back on the road within %.1f s, no spin (heading within %.0f deg), no wall ticks, no NaN, no recovery)" % [
			"PASS" if ok else "FAIL", SHOULDER_MAX, SPIN_DEG])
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

func _case(name: String, node: int, kmh: float) -> bool:
	var v0 := kmh / 3.6
	var r := _run(node, v0, true)
	var alone := _run(node, v0, false)
	var loss := 0.0
	for i in mini(r.vs.size(), alone.vs.size()): loss = maxf(loss, alone.vs[i] - r.vs[i])
	var behind: float = (alone.prog - r.prog) * 6.0 / maxf(alone.v_end, 1.0)
	var ok: bool = r.shoulder <= SHOULDER_MAX and r.spin <= SPIN_DEG and r.walls == 0 and not r.nan and r.rec == 0
	print("%s %3.0f km/h (put at node %d, lateral %.1f m, verge %.1f m, line %+.1f m): on the shoulder %.2f s (first back on the road %.1f m after the put), speed loss max %.1f m/s (v min %.1f, alone %.1f), time lost %.2f s, heading off the road max %.1f deg, steering max %.1f units, wall ticks %d, recoveries %d, NaN %s: %s" % [
		name, kmh, r.node, r.lat, r.verge, r.line, r.shoulder, r.back_d, loss, r.vmin, alone.vmin, behind, r.spin, r.steer,
		r.walls, r.rec, r.nan, "ok" if ok else "FAIL"])
	return ok

func _run(node: int, v0: float, put: bool) -> Dictionary:
	var ai := _ai(node, v0)
	var c := ai.car
	var n := c.segment
	var lat := road.lateral(c.segment, c.pos)
	var target := -road.verge_l[n] - PUT_LAT
	if put:
		# sideways onto the left shoulder, heading along the road, the speed kept (as a push leaves it there)
		var h := road.heading[n]
		var v := c.v_long
		c.pos += Vector2(-cos(h), sin(h)) * (target - lat)
		c.heading = h
		c.place_on_road()
		c.prev_pos = c.pos; c.prev_heading = c.heading; c.prev_height = c.height
		c.set_speed(v)
		ai.contact()
	var res := {node = n, lat = target, verge = road.verge_l[n], line = ai.line_off[n], shoulder = 0.0, back_d = -1.0,
		vmin = INF, spin = 0.0, steer = 0.0, walls = 0, nan = false, rec = 0, vs = PackedFloat32Array(), prog = 0.0, v_end = 0.0}
	var p0 := c.pos; var d := 0.0
	var back := false
	for t in int(WINDOW * CarModel.TICK):
		var prev := c.pos
		ai.tick()
		d += prev.distance_to(c.pos)
		if c.surface != 0: res.shoulder += 1.0 / CarModel.TICK
		if put and c.surface == 0 and not back and t > 1: back = true; res.back_d = d
		res.vs.append(c.v_long)
		res.vmin = minf(res.vmin, c.v_long)
		res.spin = maxf(res.spin, rad_to_deg(absf(wrapf(c.heading - road.heading[road.node(c.segment)], -PI, PI))))
		res.steer = maxf(res.steer, absf(c.steer))
		if c.wall_side != 0: res.walls += 1
		for x: float in [c.pos.x, c.pos.y, c.v_long, c.heading, c.steer]:
			if not is_finite(x): res.nan = true
		if trace and put and t % 3 == 0:
			print("    t %4.2f seg %4d v %5.1f lat %6.2f surf %d steer %+5.1f thr %3d brk %3d rj %+5.2f err %+5.2f" % [t / 30.0, c.segment,
				c.v_long, road.lateral(c.segment, c.pos), c.surface, c.steer, c.pedal_pos, c.brake_pos, ai.dbg.get("rejoin", 0.0), ai.dbg.get("err", 0.0)])
	res.rec = ai.recoveries
	res.prog = ai.progress
	res.v_end = c.v_long
	return res
