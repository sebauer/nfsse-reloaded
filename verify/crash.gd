extends SceneTree
# NFSSE Reloaded side of emu/crash.py (crash mode, car mode 4): --in=JSON {runs: [{track, car, start: "car" | "body",
# state: EXE car state (crash.py cstate), body: EXE body state (crash.py bstate, start "body" only), pdn: the PDN body
# values {half, mass, inertia}, ticks}, ...]} -> --out=TXT, one JSON line per tick and run in the EXE's terms:
# run, mode (4 crash, 2 driving), end (1 drove on, 2 put back on the road), timer, body pos / vel / w and matrix rows m
# (body space), car [TRI x, y, TRI z], head / pitch / roll (1/256 circle), seg, v, gear, sel, sound, impact.
# start "car": the car from the EXE state, throttle 0; Reloaded's own wall code triggers the crash.
# start "body": the car from the EXE state after the trigger tick and the body from the EXE's body.
func _init() -> void:
	var src := ""; var dst := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--in="): src = a.substr(5)
		if a.begins_with("--out="): dst = a.substr(6)
	var inp: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(src))
	var roads := {}; var cars := {}
	var out := ""
	var runs: Array = inp.runs
	for ri in runs.size():
		var cfg: Dictionary = runs[ri]
		if not roads.has(cfg.track):
			roads[cfg.track] = TrackRoad.load_json("res://tracks/%s/%s_road.json" % [cfg.track, cfg.track])
		if not cars.has(cfg.car):
			cars[cfg.car] = JSON.parse_string(FileAccess.get_file_as_string("res://cars/%s.json" % cfg.car))
		var road: TrackRoad = roads[cfg.track]
		road.knocked.fill(0)
		var car := CarModel.new()
		car.auto_shift = true; car.ramp_pedals = false; car.steer_input = false
		car.start_in_gear = true
		car.load_pbs(cars[cfg.car])
		car.set_track(road)
		if cfg.has("pdn"):           # the body values of the car's PDN as the EXE loaded them (0x1e9cc)
			var pd: Dictionary = cfg.pdn
			car.crash.setup(_v(pd.half), float(pd.mass), float(pd.inertia))
		_start(car, cfg)
		for i in int(cfg.ticks):
			car._tick(0.0, 0.0, 0.0)
			var c := car.crash
			out += JSON.stringify({run = ri, mode = 4 if car.crashed else 2, end = car.crash_end, timer = c.timer,
				pos = _a(c.pos), vel = _a(c.vel), w = _a(c.w), m = _a(c.m0) + _a(c.m1) + _a(c.m2),
				car = [-car.pos.x, car.height, car.pos.y], head = fposmod(-car.heading * 256.0 / TAU, 256.0),
				pitch = car.pitch_g, roll = car.roll_g, seg = car.segment, v = car.v_long, gear = car.gear,
				sel = car.selector, sound = car.crash_sound, impact = car.crash_impact}) + "\n"
	FileAccess.open(dst, FileAccess.WRITE).store_string(out)
	quit()

## The car (and for start "body" the crash body) from the EXE's state.
func _start(car: CarModel, cfg: Dictionary) -> void:
	var s: Dictionary = cfg.state
	car.pos = Vector2(-float(s.x), float(s.z)); car.height = float(s.y)
	car.heading = -float(s.head) * TAU / 256.0
	car.segment = int(s.seg)
	car.vel = Vector2(-float(s.vx), float(s.vz)); car.vy = float(s.vy)
	var fwd := Vector2(sin(car.heading), cos(car.heading)); var lft := Vector2(cos(car.heading), -sin(car.heading))
	car.v_long = car.vel.dot(fwd); car.v_lat = car.vel.dot(lft)
	car.speed_est = maxf(absf(car.vel.x), absf(car.vel.y)) + minf(absf(car.vel.x), absf(car.vel.y)) / 4.0
	car.yaw = -float(s.yaw)
	car.pitch_g = float(s.pitch); car.roll_g = float(s.roll)
	car.pitch = -car.pitch_g * CarModel.ANGLE_UNIT; car.roll = -car.roll_g * CarModel.ANGLE_UNIT
	car.on_ground = int(s.ground) != 0; car.air_ticks = int(s.air)
	car.gear = int(s.gear); car.selector = int(s.sel); car.clutch = int(s.clutch) != 0; car.rpm = int(s.rpm)
	car.v_engine = float(s.veng)
	car.prev_pos = car.pos; car.prev_heading = car.heading; car.prev_height = car.height
	if cfg.start == "body":
		var b: Dictionary = cfg.body
		var c := car.crash
		c.pos = _v(b.pos); c.vel = _v(b.vel); c.w = _v(b.w)
		var m: Array = b.m
		c.m0 = Vector3(m[0], m[1], m[2]); c.m1 = Vector3(m[3], m[4], m[5]); c.m2 = Vector3(m[6], m[7], m[8])
		c.timer = int(b.timer)
		car.crashed = true; car.crash_seg = car.segment
		car.crash_basis = c.reloaded_basis(); car.prev_crash_basis = car.crash_basis

func _v(a: Array) -> Vector3:
	return Vector3(float(a[0]), float(a[1]), float(a[2]))

func _a(v: Vector3) -> Array:
	return [v.x, v.y, v.z]
