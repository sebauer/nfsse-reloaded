extends SceneTree
# Replay of a full-field drive log (several opponents, road traffic) against the real AI and the real traffic
# (main.gd --drivelog; docs/AI_DRIVER.md "Drive log"). verify/replay_log.gd does the duel (o0); this one rebuilds the
# whole race from the log's start: every opponent on its logged grid place with its logged random states, the traffic
# with the logged densities and seed (`traffic_seed=` of the '# setup' line; logs from before it: the fixed default seed),
# the player's car as a kinematic puppet put every tick on its logged state. Then main.gd's lockstep: per frame of the
# log the opponents' prepare() (Opponent.link_field, the race clock), per tick the AIs' ticks, the traffic's tick, the
# collisions (traffic shells included), the AIs' contact(), the standings.
# Reports per opponent the first tick its state differs from the log (bit for bit) and the first beyond POS_TOL; the
# contacts of the replay against the log's. With --trace=<o>,<t0>,<t1> it prints that opponent's tick lines (speed,
# lateral, kind, why, cap, brake) and the traffic cars within --near= m (default 150) of it, and its '#cand' lines.
# Limits as replay_log.gd: after a contact with the player's car, or once the player crashes, not guaranteed; the
# traffic's "in view" uses no camera here (the game's cam_eye: the start camera ...), which only matters for spawns /
# removals within VIEW_DIST of the player; the player's horn / flash (traffic yields) are not in the log.
#   Godot --headless --path . -s res://verify/replay_field.gd -- <log.csv> [--to=<tick>] [--trace=<o>,<t0>,<t1>] [--near=<m>]

const Main := preload("res://main.gd")
const POS_TOL := 0.01

var cols := {}
var rows: Array = []
var events: Array = []
var setup := {}

func _init() -> void:
	var file := ""; var to := -1; var trace := -1; var t0 := 0; var t1 := 0; var near := 150.0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--to="): to = int(a.substr(5))
		elif a.begins_with("--trace="):
			var p := a.substr(8).split(",")
			trace = int(p[0]); t0 = int(p[1]); t1 = int(p[2])
		elif a.begins_with("--near="): near = float(a.substr(7))
		elif not a.begins_with("--"): file = a
	if file == "":
		print("usage: ... -s res://verify/replay_field.gd -- <log.csv> [--to=<tick>] [--trace=<o>,<t0>,<t1>] [--near=<m>]")
		quit(2); return
	quit(_run(file, to, trace, t0, t1, near))

func _run(file: String, to: int, trace: int, t0: int, t1: int, near: float) -> int:
	_parse(file)
	var starts := {}
	for e: Dictionary in events:
		if e.kind == "start" and e.kv.get("fresh", "0") == "1": starts[e.opp] = e
	if starts.is_empty():
		print("replay_field: no fresh race start in the log"); return 2
	var trk := str(setup.get("track", ""))
	var road := TrackRoad.load_json("res://tracks/%s/%s_road.json" % [trk, trk])
	var pcar := str(setup.get("player_car", ""))
	var kv0: Dictionary = starts.values()[0].kv
	AiDriver.lazy_default = kv0.get("lazy", "1") == "1"
	AiDriver.rb_dead = float(kv0.get("rb_dead", AiDriver.RB_DEAD)); AiDriver.rb_full = float(kv0.get("rb_full", AiDriver.RB_FULL))
	AiDriver.rb_tau = float(kv0.get("rb_tau", AiDriver.RB_TAU))
	AiDriver.rb_strength_ahead = float(kv0.get("rb_strength_ahead", AiDriver.RB_STRENGTH_AHEAD))
	AiDriver.rb_speed_ahead = float(kv0.get("rb_speed_ahead", AiDriver.RB_SPEED_AHEAD))
	AiDriver.rb_grip_behind = float(kv0.get("rb_grip_behind", AiDriver.RB_GRIP_BEHIND))
	AiDriver.rb_power_behind = float(kv0.get("rb_power_behind", AiDriver.RB_POWER_BEHIND))
	var n_op := int(setup.get("opponents", "0"))
	var player := CarModel.new()
	player.load_pbs(JSON.parse_string(FileAccess.get_file_as_string("res://cars/%s.json" % pcar)))
	player.set_track(road); player.driver = true
	player.reset()
	if n_op >= 2: Opponent.put(player, road, TrackRoad.GRID_PLAYER_SLOT, 1 + n_op)
	var rs := RaceStart.new(); rs.enabled = setup.get("race_sim", "0") == "1"
	var ops: Array = []
	for k in n_op:
		var st: Dictionary = starts["o%d" % k]
		var o := Opponent.new()
		o.car_id = str(st.kv.car); o.strength = float(st.kv.strength); o.race_start = rs
		o.player = player; o.rubber = st.kv.rubber == "1"; o.defend = st.kv.defend == "1"
		o.slot = Opponent.FIELD_SLOTS[k + 1] if n_op >= 2 else TrackRoad.GRID_OPPONENT_SLOT
		o.racers = 1 + n_op if n_op >= 2 else 2
		o.car.load_pbs(JSON.parse_string(FileAccess.get_file_as_string("res://cars/%s.json" % o.car_id)))
		o.set_road(road)
		var g := Main.drivelog_unb64(str(st.kv.grid))
		var gs := road.start(TrackRoad.grid_node(o.slot, o.racers), road.grid_lateral(o.slot, TrackRoad.grid_node(o.slot, o.racers)))
		o.restart(g[1] - gs.pos.y)
		if not (o.car.pos.x == g[0] and o.car.pos.y == g[1] and o.car.heading == g[2]):
			print("  o%d grid NOT exact (%.6f %.6f vs %.6f %.6f)" % [k, o.car.pos.x, o.car.pos.y, g[0], g[1]])
		o.ai.rc.rng.state = int(st.kv.rng)
		ops.append(o)
	var col := CarCollision.new(); col.rng.state = int(kv0.col_rng)
	var cars: Array = [player]
	for o: Opponent in ops: cars.append(o.car)
	var tr: Traffic = null
	if setup.has("traffic"):
		var dd := str(setup.traffic).split("/")
		tr = Traffic.new(); tr.draw = false
		tr.density_own = float(dd[0]); tr.density_onc = float(dd[1])
		if setup.has("traffic_seed"): tr.seed_ = int(setup.traffic_seed)
		tr.set_road(road)
		tr.reset_window(player)                       # main.gd: the track's load ...
		tr.reset_window(player, true, cars)           # ... and the race start (_reset)
		for o: Opponent in ops: o.traffic = tr
	var race := RaceOrder.new()
	race.laps = int(setup.get("laps", str(RaceOrder.LAPS_DEFAULT))) if rs.enabled else 0
	var ais: Array = [null]
	for o: Opponent in ops: ais.append(o.ai)
	race.setup(road, cars, ais)
	print("replay_field: %s, %s, player %s, %d opponents, traffic %s seed %s" % [file.get_file(), trk, pcar, n_op,
		setup.get("traffic", "off"), str(tr.seed_) if tr != null else "-"])
	var log_contacts := {}
	for e: Dictionary in events:
		if e.kind == "contact": log_contacts["%d %s %s" % [e.tick, e.kv.a, e.kv.b]] = e.kv.j
	var first_bit := PackedInt32Array(); first_bit.resize(n_op); first_bit.fill(-1)
	var first_div := PackedInt32Array(); first_div.resize(n_op); first_div.fill(-1)
	var prev_frame := -1
	var last := rows.size() if to < 0 else mini(to, rows.size())
	var names := {}
	names[player] = "player"
	for k in n_op: names[(ops[k] as Opponent).car] = "o%d" % k
	var rep_contacts: Array = []
	var cand_ser := -1
	for t in range(1, last + 1):
		var row: PackedStringArray = rows[t - 1]
		var fr := int(row[cols.frame])
		if fr != prev_frame:
			rs.clock = int(row[cols.clock])
			Opponent.link_field(ops, player)
			for o: Opponent in ops: o.prepare()
			prev_frame = fr
		Main.drivelog_set_pstate(player, Main.drivelog_unb64(row[cols.p_state]))
		for o: Opponent in ops: o.ai.tick()
		if tr != null:
			tr.tick(player, cars)
			col.step(cars + tr.collide_cars(cars))
			tr.after_collisions(col.last_events)
		else:
			col.step(cars)
		for e: Dictionary in col.last_events:
			for o: Opponent in ops:
				if e.a == o.car or e.b == o.car: o.ai.contact(e.j_ai)
			var na: String = names.get(e.a, _tname(tr, e.a)); var nb: String = names.get(e.b, _tname(tr, e.b))
			if e.j >= 0.3: rep_contacts.append("%d %s %s j=%.3f" % [t, na, nb, e.j])
		rs.clock = int(row[cols.clock]) + RaceStart.CLOCK_PER_TICK
		race.update(rs.race_time())
		for k in n_op:
			var c: String = row[cols["o%d_state" % k]]
			if c == "": continue
			var want := Main.drivelog_unb64(c)
			var have := PackedFloat64Array(Main.drivelog_ostate((ops[k] as Opponent).car))
			if first_bit[k] < 0 and have != want: first_bit[k] = t
			if first_div[k] < 0 and Vector2(have[0] - want[0], have[1] - want[1]).length() > POS_TOL: first_div[k] = t
		if trace >= 0 and t >= t0 and t <= t1:
			var o: Opponent = ops[trace]
			var ai := o.ai; var rc := ai.rc; var c := o.car
			var f := ai.car_f()
			var lat := road.lateral(c.segment, c.pos)
			print("T %d o%d seg %d f %.2f v %.2f lat %+.2f ref %+.2f line %+.2f kind %s run %s why %s cap %s fcap %s thr %d brk %d steer %.2f | log v %s lat %s brk %s" % [
				t, trace, c.segment, f, c.v_long, lat, ai.ref_lateral_at(f), AiTactics._line_at(ai, f),
				AiLines.KIND_NAMES[AiLines.kind(ai)], rc.cand_run, rc.why, Main._dl(rc.cap, "%.1f"), Main._dl(rc.follow_cap, "%.1f"),
				c.pedal_pos, c.brake_pos, c.steer, row[cols["o%d_v" % trace]], row[cols["o%d_lat" % trace]], row[cols["o%d_brk" % trace]]])
			if rc.cand_serial != cand_ser:
				cand_ser = rc.cand_serial
				if rc.cands.size() > 0: print("  CAND " + rc.cand_line())
				if deep: _deep(rc, tr)
			if tr != null:
				var me: TrafficCar = tr.proxies.get(c)
				for q: TrafficCar in tr.cars:
					if me == null or absf(q.x - me.x) > near: continue
					print("  TRF %s s%d %s dir %+d lane %d->%d d %+.2f vd %+.2f v %.1f dx %+.1f st %s%s%s ind %d off %+.2f tgt %+.2f" % [
						q.model, q.serial, ["DRIVE", "PASS", "WRECK"][q.state], q.dir, q.lane, q.lane_to, q.d, q.vd, q.v, q.x - me.x,
						"", " back" if q.pass_back else "", " abort" if q.pass_abort else "", q.indicator, q.offset, q.tgt_d])
	for k in n_op:
		print("  o%d: first bitwise difference %s, first beyond %.2f m %s" % [k, str(first_bit[k]) if first_bit[k] >= 0 else "none",
			POS_TOL, str(first_div[k]) if first_div[k] >= 0 else "none"])
	print("  contacts (j >= 0.3) replay: %s" % ", ".join(rep_contacts))
	var lc: Array = []
	for key in log_contacts:
		if float(log_contacts[key]) >= 0.3 and int(key.split(" ")[0]) <= last: lc.append("%s j=%s" % [key, log_contacts[key]])
	print("  contacts (j >= 0.3) log:    %s" % ", ".join(lc))
	return 0

var deep := OS.get_cmdline_user_args().has("--deep")

## --deep: the decision's inner state: the cars it planned around (prediction, encounter stretch, forced bounds) and
## each candidate's path every 4th node of the frame.
func _deep(rc: AiTactics, tr: Traffic) -> void:
	for o: Dictionary in rc.obs:
		var nm := _tname(tr, o.car) if int(o.kind) == AiTactics.Kind.TRAFFIC else (o.car as CarModel).car_name
		var px: PackedFloat32Array = o.get("px", PackedFloat32Array()); var pd: PackedFloat32Array = o.get("pd", PackedFloat32Array())
		if px.is_empty() or px[0] - rc.g_xm > 400.0 or px[0] - rc.g_xm < -30.0: continue
		var s := "    OBS %s d %.1f lat %+.2f vlat %+.2f vrel %+.2f v %.1f seen %d enc %s" % [nm, o.d, o.lat, o.vlat, o.vrel, o.v,
			rc._ticks - int(o.seen), str(o.get("enc", false))]
		if o.get("enc", false): s += " ka %d kb %d xa %.1f xb %.1f dmin %+.2f dmax %+.2f" % [o.ka, o.kb, o.xa - rc.g_xm, o.xb - rc.g_xm, o.dmin, o.dmax]
		s += " pd:"
		for k in range(0, px.size(), 2): s += " %.0f@%+.2f" % [px[k] - rc.g_xm, pd[k]]
		print(s)
	for fc: Dictionary in rc._forced:
		print("    FORCED %s s %+d" % [_tname(tr, (fc.o as Dictionary).car), int(fc.s)])
	for c: Dictionary in rc.cands:
		var d: PackedFloat32Array = c.d
		var s := "    PATH %s:" % str(c.id)
		for k in range(0, d.size(), 4): s += " %.0f@%+.2f" % [rc.g_cs[k] - rc.g_xm, d[k]]
		print(s)

static func _tname(tr: Traffic, s: CarModel) -> String:
	if tr == null: return "?"
	for q: TrafficCar in tr.cars:
		if q.shell == s: return "t%d" % q.serial
	return "?"

func _parse(file: String) -> void:
	var f := FileAccess.open(file, FileAccess.READ)
	while not f.eof_reached():
		var ln := f.get_line()
		if ln == "": continue
		if ln.begins_with("#"):
			var p := ln.split(" ")
			if ln.begins_with("# setup "): setup = _kv(p)
			elif ln.begins_with("#ev ") and p.size() >= 3:
				var opp := p[3] if p.size() >= 4 and p[3].begins_with("o") and not "=" in p[3] else ""
				events.append({"tick": int(p[1]), "kind": p[2], "kv": _kv(p), "opp": opp})
			continue
		if ln.begins_with("tick,"):
			var h := ln.split(",")
			for i in h.size(): cols[h[i]] = i
			continue
		var r := ln.split(",")
		if int(r[0]) == rows.size() + 1: rows.append(r)

static func _kv(p: PackedStringArray) -> Dictionary:
	var d := {}
	for s in p:
		var i := s.find("=")
		if i > 0: d[s.left(i)] = s.substr(i + 1)
	return d
