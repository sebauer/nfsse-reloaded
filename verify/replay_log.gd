extends SceneTree
# Replay of a drive log against the AI (main.gd --drivelog / physics panel "Drive log"; docs/AI_DRIVER.md "Drive log").
# Rebuilds the race from the log's header and its start event ('#ev <tick> start ... fresh=1' at the log's start, or
# '#ev <tick> restart' at a race start / R): track, both cars, the opponent's grid place (exact), its settings, the
# random states of its racecraft and of the collisions. Then it runs from that race start (the AI has memory: plan,
# defence lock, filters, timers; never from the middle) with the player's car as a kinematic puppet put every tick on
# its logged state (main.gd drivelog_set_pstate: the state after the player's tick, before the collisions; a CarModel
# that does not tick itself, as the scripted cars of verify/ai_tactics.gd), and the real AI (Opponent + AiDriver)
# driving freely against it in main.gd's lockstep order: per frame of the log (column frame) Opponent.prepare() with
# the logged race clock, per tick the puppet, the AI's tick, CarCollision.step, the AI's contact() and the race's
# standings (race_order.gd).
# Compares per tick the AI's state with the logged one (position, speed, heading exactly; lateral, plan kind) and the
# planned path at each '#path' snapshot; reports the first divergence, whether the marker's window is reproduced, a
# table of the window every ~0.25 s (the log's values and the replay's own: gap, plan, off the line, speed) and its
# event lines, then the replay's own plan changes in the window.
# Limits: a contact (the puppet does not react like the real car; but given the same states the impulse is the same, so
# it only breaks when the states already differ), the player crashing (the puppet has no crash body), settings changed
# during the race ('#ev settings').
# Run (headless):
#   Godot --headless --path . -s res://verify/replay_log.gd -- <log.csv> [--mark=<n>] [--window=<s before>,<s after>]
# --mark: which marker (1 = the first '#mark'; default the last; no marker: the end of the log); --window default 5,5.
# A missing track or car export prints "replay_log: SKIP (missing ...)".

const Main := preload("res://src/main.gd")
const POS_TOL := 0.01          # m: beyond this (or V_TOL, or another plan kind) the replay has diverged
const V_TOL := 0.01            # m/s
const FAITH_POS := 0.05        # m: the window counts as reproduced while the AI stays within this ...
const FAITH_V := 0.05          # ... m/s ...
const FAITH_PATH := 0.05       # ... and its planned path within this (m, reference lateral) ...
const LOG_ROUND := 0.002       # m: the '#path' values are rounded to mm
const TABLE_STEP := 7.5        # ticks between the table's rows (0.25 s)

var cols := {}                 # column name -> index
var rows: Array = []           # PackedStringArray per tick (tick 1 = rows[0])
var events: Array = []         # {tick, kind, kv, line}
var marks: Array = []          # {tick, n}
var paths := {}                # tick -> Array of the '#path' lines' pts of o0
var setup := {}
var extra_lines: Array = []    # [tick, line]: '#ev', '#mark', '#snap', '#path' lines for the window's listing

func _init() -> void:
	var file := ""; var mark_n := -1; var wb := 5.0; var wa := 5.0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--mark="): mark_n = int(a.substr(7))
		elif a.begins_with("--window="):
			var p := a.substr(9).split(",")
			wb = float(p[0]); wa = float(p[1]) if p.size() > 1 else wb
		elif not a.begins_with("--"): file = a
	if file == "":
		print("usage: Godot --headless --path . -s res://verify/replay_log.gd -- <log.csv> [--mark=<n>] [--window=<b>,<a>]")
		quit(2); return
	quit(_run(file, mark_n, wb, wa))

func _run(file: String, mark_n: int, wb: float, wa: float) -> int:
	if not FileAccess.file_exists(file):
		print("replay_log: no file %s" % file); return 2
	_parse(file)
	if rows.is_empty() or not cols.has("o0_state"):
		print("replay_log: %s has no opponent columns (a drive log from before 2026-12-09, or no data)" % file); return 2
	var last := rows.size()
	# the marker
	var mark := last; var mark_txt := "end of the log (no marker)"
	if not marks.is_empty():
		var mi := marks.size() - 1 if mark_n < 1 else mark_n - 1
		if mi >= marks.size():
			print("replay_log: the log has %d marker(s), not %d" % [marks.size(), mark_n]); return 2
		mark = mini(int(marks[mi].tick), last); mark_txt = "marker %d at tick %d" % [mi + 1, mark]
	# the race start before it
	var st := {}
	for e: Dictionary in events:
		if e.tick > mark: break
		if (e.kind == "restart" or (e.kind == "start" and e.kv.get("fresh", "0") == "1")) and e.kv.has("o0"): st = e
	if st.is_empty():
		print("replay_log: no race start before the %s (the log was started during a race: start the log before the race or press R)" % mark_txt)
		return 1
	var start: int = st.tick
	var end := mini(last, mark + roundi(wa * CarModel.TICK))
	for e: Dictionary in events:
		if e.tick > mark and e.tick < end and (e.kind == "restart" or e.kind == "start"): end = e.tick; break
	# the data
	var trk := str(setup.get("track", ""))
	var pcar := str(setup.get("player_car", ""))
	var ocar := str(st.kv.get("car", ""))
	var miss := PackedStringArray()
	var road_path := "res://tracks/%s/%s_road.json" % [trk, trk]
	if not FileAccess.file_exists(road_path): miss.append("tracks/%s" % trk)
	for c in [pcar, ocar]:
		if not FileAccess.file_exists("res://cars/%s.json" % c): miss.append("cars/%s.json" % c)
	if not miss.is_empty():
		print("replay_log: SKIP (missing %s)" % ", ".join(miss)); return 0
	# the race
	var road := TrackRoad.load_json(road_path)
	AiDriver.lazy_default = st.kv.get("lazy", "1") == "1"
	var kv: Dictionary = st.kv
	AiDriver.rb_dead = float(kv.get("rb_dead", AiDriver.RB_DEAD)); AiDriver.rb_full = float(kv.get("rb_full", AiDriver.RB_FULL))
	AiDriver.rb_tau = float(kv.get("rb_tau", AiDriver.RB_TAU))
	AiDriver.rb_strength_ahead = float(kv.get("rb_strength_ahead", AiDriver.RB_STRENGTH_AHEAD))
	AiDriver.rb_speed_ahead = float(kv.get("rb_speed_ahead", AiDriver.RB_SPEED_AHEAD))
	AiDriver.rb_grip_behind = float(kv.get("rb_grip_behind", AiDriver.RB_GRIP_BEHIND))
	AiDriver.rb_power_behind = float(kv.get("rb_power_behind", AiDriver.RB_POWER_BEHIND))
	var player := CarModel.new()
	player.load_pbs(JSON.parse_string(FileAccess.get_file_as_string("res://cars/%s.json" % pcar)))
	player.set_track(road); player.driver = true
	player.reset()                                    # the player's grid place, standing: its state at the race start
	var rs := RaceStart.new(); rs.enabled = setup.get("race_sim", "0") == "1"
	var o := Opponent.new()
	o.car_id = ocar; o.strength = float(st.kv.get("strength", AiDriver.STRENGTH_DEFAULT)); o.race_start = rs
	o.player = player; o.rubber = st.kv.get("rubber", "1") == "1"; o.defend = st.kv.get("defend", "1") == "1"
	o.car.load_pbs(JSON.parse_string(FileAccess.get_file_as_string("res://cars/%s.json" % ocar)))
	o.set_road(road)
	var g := Main.drivelog_unb64(str(st.kv.grid))
	var gs := road.start(CarModel.START_NODE, road.grid_lateral(TrackRoad.GRID_OPPONENT_SLOT, CarModel.START_NODE))
	o.restart(g[1] - gs.pos.y)                       # the logged grid place (Opponent.grid's random 0 ... 1 m)
	o.ai.rc.rng.state = int(st.kv.rng)
	var col := CarCollision.new(); col.rng.state = int(st.kv.col_rng)
	# the race's standings as main.gd keeps them (race_order.gd; circuits: the AI finishes after the laps); logs from
	# before 2026-12-11 have no laps: the default in a race
	var race := RaceOrder.new()
	race.laps = int(setup.get("laps", str(RaceOrder.LAPS_DEFAULT))) if rs.enabled else 0
	race.setup(road, [player, o.car], [null, o.ai])
	var grid_ok: bool = o.car.pos.x == g[0] and o.car.pos.y == g[1] and o.car.heading == g[2]
	print("replay_log: %s, %s (player %s, opponent %s, strength %s, rubber band %s, defend %s, race simulation %s), %s" % [
		file.get_file(), trk, pcar, ocar, st.kv.get("strength", "?"), st.kv.get("rubber", "?"), st.kv.get("defend", "?"),
		setup.get("race_sim", "?"), mark_txt])
	print("  from the race start at tick %d (%s) to tick %d; grid place %s" % [start, st.kind, end,
		"exact" if grid_ok else "NOT exact (%.6f, %.6f vs %.6f, %.6f)" % [o.car.pos.x, o.car.pos.y, g[0], g[1]]])
	for e: Dictionary in events:
		if e.tick > start and e.tick <= end and e.kind == "settings":
			print("  note: settings changed at tick %d (%s): not applied, the replay may part from there" % [e.tick, e.line])
	# lockstep, as main.gd _simulate
	var w0 := maxi(start + 1, mark - roundi(wb * CarModel.TICK)); var w1 := end
	var first_bit := -1; var first_div := -1; var div_txt := ""
	var mx := {"pos": 0.0, "v": 0.0, "lat": 0.0, "head": 0.0}       # whole run
	var wx := {"pos": 0.0, "v": 0.0, "lat": 0.0, "kind": 0, "path": 0.0, "hold": 0}   # in the window
	var path_max := 0.0; var path_n := 0
	var c_log := -1; var c_rep := -1; var crash_tick := -1
	for e: Dictionary in events:
		if e.kind == "contact" and e.tick > start and e.tick <= end: c_log = e.tick; break
	var dev := {}                  # tick -> [dpos, dv, replay kind, its off line, its v, its gap / dlat to the player, why]
	var rep_ev: Array = []         # [tick, line]: the replay's own plan changes (as main.gd's '#ev plan'), in the window
	var pv_moves := o.ai.rc.moves; var pv_kind := ""
	var prev_frame := -1
	var ki: int = cols.o0_kind; var li: int = cols.o0_lat; var hi: int = cols.o0_hold
	for t in range(start + 1, end + 1):
		var row: PackedStringArray = rows[t - 1]
		if row[cols.o0_state] == "": continue                         # no opponent on this tick
		var fr := int(row[cols.frame])
		if fr != prev_frame:
			rs.clock = int(row[cols.clock])
			o.race_cars = [player, o.car]; o.humans = [player]
			o.prepare()
			prev_frame = fr
		Main.drivelog_set_pstate(player, Main.drivelog_unb64(row[cols.p_state]))
		if player.crashed and crash_tick < 0: crash_tick = t
		o.ai.tick()
		col.step([player, o.car])
		for ev: Dictionary in col.last_events:
			if ev.a == o.car or ev.b == o.car:
				o.ai.contact(ev.j)
				if c_rep < 0: c_rep = t
		race.update(rs.race_time())
		# against the log
		var want := Main.drivelog_unb64(row[cols.o0_state])
		var have := PackedFloat64Array(Main.drivelog_ostate(o.car))
		var dpos := Vector2(have[0] - want[0], have[1] - want[1]).length()
		var dv := absf(have[5] - want[5]); var dh := absf(wrapf(have[2] - want[2], -PI, PI))
		var lat := road.lateral(o.car.segment, o.car.pos)
		var dl := absf(lat - float(row[li]))
		var kind: String = AiLines.KIND_NAMES[AiLines.kind(o.ai)]
		var kind_bad := kind != row[ki]
		var hold_bad := int(o.ai.hold) != int(row[hi])
		if first_bit < 0 and have != want: first_bit = t
		if first_div < 0 and (dpos > POS_TOL or dv > V_TOL or kind_bad or hold_bad):
			first_div = t
			div_txt = "position %.4f m, speed %.4f m/s, heading %.5f rad, lateral %.4f m, kind %s / logged %s%s" % [dpos, dv,
				dh, dl, kind, row[ki], ", hold differs" if hold_bad else ""]
		mx.pos = maxf(mx.pos, dpos); mx.v = maxf(mx.v, dv); mx.lat = maxf(mx.lat, dl); mx.head = maxf(mx.head, dh)
		if t >= w0 and t <= w1:
			wx.pos = maxf(wx.pos, dpos); wx.v = maxf(wx.v, dv); wx.lat = maxf(wx.lat, dl)
			if kind_bad: wx.kind += 1
			if hold_bad: wx.hold += 1
		var rc := o.ai.rc
		var rel := Main.drivelog_relation(o.ai, player)
		dev[t] = [dpos, dv, kind, lat - AiTactics._line_at(o.ai, o.ai.car_f()), o.car.v_long, rel[0], rel[1],
			rc.why, rel[3]]
		if (rc.moves != pv_moves or kind != pv_kind) and t >= w0 - 1 and t <= w1:
			rep_ev.append([t, "#rep %d plan from=%s to=%s target=%s why=%s moves=%d" % [t, pv_kind, kind,
				("%.3f" % rc.plan_t) if rc.plan != AiTactics.Plan.NONE else "-", rc.why.replace(" ", "_"), rc.moves]])
		pv_moves = rc.moves; pv_kind = kind
		# the planned path at the snapshots of this tick
		for pts: String in paths.get(t, []):
			var smp := AiLines.path_samples(o.ai)
			var lg := pts.split(";")
			var m := 0.0
			for i in mini(smp.size(), lg.size()):
				var q := lg[i].split(":")
				m = maxf(m, maxf(absf(float(smp[i][1]) - float(q[1])) - LOG_ROUND, 0.0))
			if smp.size() != lg.size(): m = INF
			path_max = maxf(path_max, m); path_n += 1
			if t >= w0 and t <= w1: wx.path = maxf(wx.path, m)
	# the report
	if first_bit < 0:
		print("  determinism: EXACT, the AI's state (position, heading, velocity, speed, yaw, steering) bit for bit equal on every tick %d ... %d" % [start + 1, end])
	else:
		print("  determinism: first bitwise difference at tick %d" % first_bit)
	if first_div < 0:
		print("  no divergence beyond %.2f m / %.2f m/s / plan kind (max: position %.6f m, speed %.6f m/s, lateral %.4f m, heading %.6f rad)" % [
			POS_TOL, V_TOL, mx.pos, mx.v, mx.lat, mx.head])
	else:
		print("  FIRST DIVERGENCE at tick %d (%.2f s after the start): %s; max over the run: position %.3f m, speed %.3f m/s" % [
			first_div, (first_div - start) / float(CarModel.TICK), div_txt, mx.pos, mx.v])
	print("  planned path: %d snapshot(s), max reference difference %.4f m (beyond the log's mm rounding)" % [path_n, path_max])
	if c_log >= 0 or c_rep >= 0:
		print("  contacts: first in the log at tick %s, in the replay at tick %s: the puppet does not react like the real car, so after a contact the reproduction is not guaranteed (it holds as long as both states are still equal)" % [
			str(c_log) if c_log >= 0 else "-", str(c_rep) if c_rep >= 0 else "-"])
	if crash_tick >= 0: print("  note: the player's car crashes at tick %d (the puppet has no crash body): not reproduced after it" % crash_tick)
	var faithful: bool = wx.pos <= FAITH_POS and wx.v <= FAITH_V and wx.kind == 0 and wx.hold == 0 and wx.path <= FAITH_PATH
	print("  window tick %d ... %d (%.1f s before, %.1f s after the marker): reproduced %s (max position %.3f m, speed %.3f m/s, lateral %.3f m, plan kind mismatches %d, path %.3f m)" % [
		w0, w1, (mark - w0) / float(CarModel.TICK), (w1 - mark) / float(CarModel.TICK), "YES" if faithful else "NO",
		wx.pos, wx.v, wx.lat, wx.kind, wx.path])
	# the window: table and events
	print("")
	print("     t    tick    gap   dlat  player     AI plan (why)                       AI off line  AI v  pl. v  | replay dpos  dv    | replay: gap   dlat  player     plan (why)                     off line  AI v")
	var k := 0
	while true:
		var t := w0 + roundi(k * TABLE_STEP)
		if t > w1: break
		k += 1
		var row: PackedStringArray = rows[t - 1]
		if row[cols.o0_state] == "": continue
		var why := row[cols.o0_why]
		var plan := row[ki] + (" (%s)" % why if why != "" else "")
		var d: Array = dev.get(t, [NAN, NAN, "", NAN, NAN, NAN, NAN, "", ""])
		var rp: String = str(d[2]) + (" (%s)" % d[7] if d[7] != "" else "")
		print("  %+5.2f  %5d  %6.1f  %+5.2f  %-9s  %-36s %+6.2f    %5.1f  %5.1f  |  %7.3f  %6.3f  |  %6.1f  %+5.2f  %-9s  %-30s %+6.2f  %5.1f" % [
			(t - mark) / float(CarModel.TICK), t, float(row[cols.o0_gap]), float(row[cols.o0_dlat]), row[cols.o0_rel],
			plan.left(36), float(row[cols.o0_off_line]), float(row[cols.o0_v]), float(row[cols.v_long]), d[0], d[1],
			d[5], d[6], d[8], rp.left(30), d[3], d[4]])
	print("")
	print("  events in the window:")
	for x: Array in extra_lines:
		if x[0] < w0 - 1 or x[0] > w1: continue
		var s: String = x[1]
		if s.begins_with("#path"):
			var cut := s.find(" pts=")
			s = s.left(cut) + " (pts: f:ref:line:v ...)" if cut >= 0 else s
		print("    " + s)
	print("")
	print("  the replay's own plan changes in the window (%d):" % rep_ev.size())
	for x: Array in rep_ev: print("    " + str(x[1]))
	return 0

## Reads the log: columns, data rows, events, markers, path snapshots, the setup line.
func _parse(file: String) -> void:
	var f := FileAccess.open(file, FileAccess.READ)
	while not f.eof_reached():
		var ln := f.get_line()
		if ln == "": continue
		if ln.begins_with("#"):
			var p := ln.split(" ")
			if ln.begins_with("# setup "):
				setup = _kv(p)
			elif ln.begins_with("#ev ") and p.size() >= 3:
				var kv := _kv(p)
				if p.size() >= 4 and p[3].begins_with("o") and not "=" in p[3]: kv[p[3]] = "1"   # the opponent named
				events.append({"tick": int(p[1]), "kind": p[2], "kv": kv, "line": ln})
				extra_lines.append([int(p[1]), ln])
			elif ln.begins_with("#mark "):
				marks.append({"tick": int(p[1]), "n": marks.size() + 1})
				extra_lines.append([int(p[1]), ln])
			elif ln.begins_with("#snap "):
				extra_lines.append([int(p[1]), ln])
			elif ln.begins_with("#path ") and p.size() >= 3 and p[2] == "o0":
				var i := ln.find(" pts=")
				if i >= 0:
					var t := int(p[1])
					if not paths.has(t): paths[t] = []
					paths[t].append(ln.substr(i + 5))
				extra_lines.append([int(p[1]), ln])
			continue
		if ln.begins_with("tick,"):
			var h := ln.split(",")
			for i in h.size(): cols[h[i]] = i
			continue
		var r := ln.split(",")
		var t := int(r[0])
		if t == rows.size() + 1: rows.append(r)

static func _kv(p: PackedStringArray) -> Dictionary:
	var d := {}
	for s in p:
		var i := s.find("=")
		if i > 0: d[s.left(i)] = s.substr(i + 1)
	return d
