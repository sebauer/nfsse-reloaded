extends SceneTree
# Headless comparison of a whole race with the full field, bit by bit: the proof that a change of the AI or the physics
# meant to be only faster (caches, tighter loops) changes nothing. verify/replay_log.gd replays one opponent of a drive
# log; this one runs the race of verify/full_field.gd (8 cars, the same grid, order of the ticks and rubber band; the
# player's car driven by an AiDriver without rubber band) and records every car on every tick: FIELDS below, floats with
# all their 64 bits, the long arrays (the running path, the published plan, the candidates' paths) as a hash of their
# bytes. No expected values in the repo: write a trace with the old code, compare the new code against it.
#   --out=<file>: writes the trace (outside the repo; AL1 about 40 MB). --ref=<file>: compares with it and stops at the
#     first tick that differs (tick, car, every field that differs with both values). Neither: only the time per tick.
#   --track=<T> (AL1), --laps=<n> (circuits, 2), --ticks=<n>: at most so many ticks (default: until every car is parked)
#   --traffic=<n> [--trafficseed=<n>]: road traffic (traffic.gd, open roads) of n cars per km and direction as in
#     full_field.gd; every traffic car's state and published plan is in the trace too
#   --check: PASS when the race has the same number of ticks as the trace and every tick is the same (needs --ref).
# The disk cache (ai_cache.gd) is keyed by the scripts' hash: after a change of ai_driver.gd the profiles are computed
# anew, so the line and the profiles are compared as well (first run slow; --noaicache forces it).
#   Godot --headless --path . -s res://verify/field_trace.gd -- --out=<file> [--track=<T>] [--laps=<n>] [--ticks=<n>] [--traffic=<n>]
#   Godot --headless --path . -s res://verify/field_trace.gd -- --ref=<file> --check [the same options]
const JITTER := 0.5                # m: the racers' random forward place, fixed (full_field.gd)
const PLAYER := "DVIPER"
const HOLD_PLAYER := 150           # ticks: the green light (race clock 300)
const FIELDS := ["pos", "height", "vel", "v_long", "heading", "yaw", "segment", "gear", "rpm", "steer", "pedal", "brake", "grip_scale",
	"power_scale", "crashed", "rb_k", "lazy", "merge", "spin", "progress", "recoveries", "steer_trim", "us_level", "plan", "cap", "cap_dec", "why",
	"cand_run", "cand_best", "cand_margin", "cands", "p_i0", "p_d", "p_k", "pub", "pub_tick", "moves", "passes", "honks",
	"decisions", "sight", "obs"]
var cars: Array = []
var ais: Array = []
var ops: Array = []
var road: TrackRoad
var race: RaceOrder
var col: CarCollision
var ticks := 0
var tick_usec := 0
var laps := 2
var density := 0.0
var traffic_seed := -1
var tr: Traffic = null

func _init() -> void:
	var track := "AL1"; var out := ""; var ref := ""; var limit := 0; var check := false
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--track="): track = a.substr(8)
		if a.begins_with("--laps="): laps = clampi(int(a.substr(7)), 1, RaceOrder.LAPS_MAX)
		if a.begins_with("--ticks="): limit = int(a.substr(8))
		if a.begins_with("--traffic="): density = float(a.substr(10))
		if a.begins_with("--trafficseed="): traffic_seed = int(a.substr(14))
		if a.begins_with("--out="): out = a.substr(6)
		if a.begins_with("--ref="): ref = a.substr(6)
		if a == "--check": check = true
	var ok := _run(track, out, ref, limit)
	_close()
	if check: print("field_trace: %s (expect every tick of every car identical to the trace)" % ("PASS" if ok and ref != "" else "FAIL"))
	quit(0 if ok else 1)

func _run(track: String, out: String, ref: String, limit: int) -> bool:
	if not _setup(track): return false
	var fo: FileAccess = null; var fr: FileAccess = null
	var head := [track, laps, FIELDS]
	if tr != null: head.append([density, tr.seed_])
	if out != "":
		fo = FileAccess.open(out, FileAccess.WRITE)
		if fo == null: print("cannot write %s" % out); return false
		fo.store_var(head)
	if ref != "":
		fr = FileAccess.open(ref, FileAccess.READ)
		if fr == null: print("cannot read %s" % ref); return false
		if fr.get_var() != head: print("the trace is of another race or has other fields"); return false
	var end := limit if limit > 0 else 30 * (300 if not road.closed else 60 + 90 * laps)
	var same := true; var done := false
	while ticks < end and same and not done:
		_tick()
		if fo != null or fr != null:
			var row := []
			for i in cars.size(): row.append(_state(cars[i], ais[i]))
			if tr != null: row.append(_traffic_state())
			if fo != null: fo.store_var(row)
			if fr != null: same = _compare(row, fr)
		done = ais.all(func(ai: AiDriver) -> bool: return ai.finished)
	if fr != null and same and fr.get_position() < fr.get_length() and limit == 0:
		print("the race ended at tick %d, the trace goes on" % ticks); same = false
	print("%s: %d ticks, %.3f ms per tick%s" % [track, ticks, tick_usec / 1000.0 / maxi(ticks, 1),
		"" if fr == null else (", identical to the trace" if same else ", DIFFERENT")])
	return same

## A row against the trace's next one, by its bytes (a NaN equals itself, -0 is not 0).
func _compare(row: Array, fr: FileAccess) -> bool:
	if fr.get_position() >= fr.get_length(): print("the trace ends before tick %d" % ticks); return false
	var want: Array = fr.get_var()
	if var_to_bytes(want) == var_to_bytes(row): return true
	if tr != null and var_to_bytes(want[-1]) != var_to_bytes(row[-1]):
		print("tick %d, traffic: %d cars in the trace, %d now" % [ticks, want[-1].size(), row[-1].size()])
		for i in mini(want[-1].size(), row[-1].size()):
			if var_to_bytes(want[-1][i]) != var_to_bytes(row[-1][i]): print("  trace %s, now %s" % [var_to_str(want[-1][i]), var_to_str(row[-1][i])]); break
	for i in cars.size():
		for k in FIELDS.size():
			if var_to_bytes(want[i][k]) != var_to_bytes(row[i][k]):
				print("tick %d, car %d %s, %s: trace %s, now %s" % [ticks, i, cars[i].car_name, FIELDS[k],
					var_to_str(want[i][k]), var_to_str(row[i][k])])
	return false

func _state(c: CarModel, ai: AiDriver) -> Array:
	var t := ai.rc
	var cands := []
	for d: Dictionary in t.cands:
		cands.append([d.id, d.bad, d.score, d.prog, d.move, d.late, d.v_end, d.touch, d.way, _hash([d.d, d.k, d.xs, d.ds, d.vs])])
	var obs := []
	for o: Dictionary in t.obs: obs.append([o.d, o.lat, o.v, o.vrel, o.acc, o.seen])
	return [c.pos, c.height, c.vel, c.v_long, c.heading, c.yaw, c.segment, c.gear, c.rpm, c.steer, c.pedal_pos, c.brake_pos, c.grip_scale,
		c.power_scale, c.crashed, ai.rb_k, [ai.lz_on, ai.lz_t, ai.lz_f0, ai.lz_len, ai.lz_need], [ai.rj_amp, ai.rj_slope, ai.rj_f0, ai.rj_len, ai.rj_end],
		ai.spin, ai.progress, ai.recoveries, ai.steer_trim, ai.us_level, t.plan, t.cap, t.cap_dec, t.why, t.cand_run, t.cand_best, t.cand_margin, cands,
		t.p_i0, _hash(t.p_d), _hash(t.p_k), _hash([t.pub_f, t.pub_d, t.pub_v]), t.pub_tick, t.moves, t.passes, t.honks, t.decisions,
		[t.sight_checks, t.sight_hidden, t.sight_recalled, t.sight_dropped], obs]

func _traffic_state() -> Array:
	var out := []
	for q: TrafficCar in tr.cars:
		out.append([q.serial, q.model, q.x, q.d, q.v, q.vd, q.acc, q.state, q.lane, q.lane_to, q.offset, q.indicator, q.hazard, q.brake, q.flash,
			q.horn_t, q.shaken_t, q.roll, q.steer, q.shell.pos, q.shell.heading, q.plan_tick, _hash([q.plan_x, q.plan_d, q.plan_vx])])
	return out

static func _hash(v: Variant) -> int:
	return hash(var_to_bytes(v))

# --- the race (verify/full_field.gd) ---

## The driver of a car; a script that times the parts of a tick extends this one and returns its own.
func _driver() -> AiDriver:
	return AiDriver.new()

static func _pbs(id: String) -> Dictionary:
	var p := GamePaths.car_json(id)
	if not FileAccess.file_exists(p): return {}
	return JSON.parse_string(FileAccess.get_file_as_string(p))

func _setup(track: String) -> bool:
	road = TrackRoad.load_json(GamePaths.road_json(track))
	if road == null: print("SKIP (missing gamedata/tracks/%s/%s_road.json)" % [track, track]); return false
	var ids: Array = ["TSUPRA", "LDIABL", "P911", "CZR1", "F512TR", "ANSX", "MRX7"]      # main.gd FIELD_CARS less the player's
	for id: String in [PLAYER] + ids:
		if _pbs(id).is_empty(): print("SKIP (missing gamedata/cars/%s.json)" % id); return false
	var player := CarModel.new(); player.load_pbs(_pbs(PLAYER)); player.set_track(road)
	Opponent.put(player, road, TrackRoad.GRID_PLAYER_SLOT, 8)
	var pai := _driver(); pai.rubber = false
	pai.setup(player, road, AiDriver.STRENGTH_DEFAULT); pai.start_here()
	cars = [player]; ais = [pai]
	for k in ids.size():
		var o := Opponent.new()
		o.ai = _driver()
		o.car_id = ids[k]; o.player = player; o.rubber = true; o.strength = AiDriver.STRENGTH_DEFAULT
		o.slot = Opponent.FIELD_SLOTS[k + 1]; o.racers = 8
		o.car.load_pbs(_pbs(ids[k]))
		o.set_road(road)
		Opponent.grid(o.car, road, JITTER, o.slot, o.racers)
		ops.append(o); cars.append(o.car); ais.append(o.ai)
	Opponent.link_field(ops, player)
	pai.rc.others = cars.slice(1); pai.rc.players = []
	for o: Opponent in ops: pai.rc.peers[o.car] = o.ai.rc
	col = CarCollision.new()
	race = RaceOrder.new(); race.laps = laps
	race.setup(road, cars, ais)
	if density > 0.0 and not road.closed:
		tr = Traffic.new(); tr.draw = false
		tr.density_own = density; tr.density_onc = density
		if traffic_seed >= 0: tr.seed_ = traffic_seed
		tr.set_road(road); tr.reset_window(cars[0], true, cars)
		for o: Opponent in ops: o.traffic = tr
		pai.traffic_on = true
	return true

## One tick in main.gd's order: every car, the collisions of every pair, the standings.
func _tick() -> void:
	for o: Opponent in ops:
		o.prepare()
		o.ai.rc.peers[cars[0]] = ais[0].rc
	@warning_ignore("integer_division")
	for o: Opponent in ops: o.ai.hold = ticks < Opponent.START_CLOCK / RaceStart.CLOCK_PER_TICK
	ais[0].hold = ticks < HOLD_PLAYER
	if tr != null: tr.ai_view(ais[0].rc, cars.slice(1), cars[0].segment)
	var t0 := Time.get_ticks_usec()
	for ai: AiDriver in ais: ai.tick()
	_after_cars()
	tick_usec += Time.get_ticks_usec() - t0
	ticks += 1

func _after_cars() -> void:
	if tr != null:
		tr.tick(cars[0], cars)
		col.step(cars + tr.collide_cars(cars))
		tr.after_collisions(col.last_events)
	else: col.step(cars)
	for e: Dictionary in col.last_events:
		for i in cars.size():
			if e.a == cars[i] or e.b == cars[i]: (ais[i] as AiDriver).contact(e.j_ai)
	race.update(maxf(float(ticks + 1 - HOLD_PLAYER), 0.0) / 30.0)

func _close() -> void:
	for ai: AiDriver in ais: ai.rc.peers = {}
	for o: Opponent in ops: o.field = []; o.free()
	if race != null: race.setup(null, [])
	if tr != null: tr.free()
