extends SceneTree
# The rebuilt tactics (ai_tactics.gd) against a drive log (docs/AI_RACECRAFT_DESIGN.md "Tests").
# Rebuilds the race of the log as verify/replay_log.gd does (the player a puppet on its logged states) and runs the AI
#   open loop (default): after every tick the AI's car is put back on its logged state, so the tactics decide every
#     tick in exactly the situation the old racecraft was in: what would they have done there?
#   --free: the AI drives on its own from the race start against the logged player (who does not react to it).
# Prints the window --ticks=<a>,<b> every --step ticks (the decision's candidates) and its summary.
# Run: Godot --headless --path . -s res://verify/tactics_log.gd -- <log.csv> --ticks=1441,2200 [--step=30] [--free]

const Main := preload("res://main.gd")

func _init() -> void:
	AiTactics.stats = true
	var file := ""; var ta := 1; var tb := 1 << 30; var step := 30; var free := false
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--ticks="):
			var p := a.substr(8).split(","); ta = int(p[0]); tb = int(p[1])
		elif a.begins_with("--step="): step = int(a.substr(7))
		elif a == "--free": free = true
		elif not a.begins_with("--"): file = a
	if not AiDriver.rc_new: print("tactics_log: needs the new tactics (no --rc=old)"); quit(2); return
	quit(_run(file, ta, tb, step, free))

const PE_T := [1.0, 2.0, 3.0, 5.0]

func _run(file: String, ta: int, tb: int, step: int, free: bool) -> int:
	var cols := {}; var rows: Array = []; var setup := {}; var st := {}
	var f := FileAccess.open(file, FileAccess.READ)
	if f == null: print("tactics_log: no file %s" % file); return 2
	while not f.eof_reached():
		var ln := f.get_line()
		if ln == "": continue
		if ln.begins_with("#"):
			var p := ln.split(" ")
			if ln.begins_with("# setup "): setup = _kv(p)
			elif ln.begins_with("#ev ") and p.size() >= 3 and (p[2] == "restart" or p[2] == "start") and int(p[1]) <= ta:
				var kv := _kv(p)
				if kv.has("grid") and (p[2] == "restart" or kv.get("fresh", "0") == "1"): st = kv; st.tick = int(p[1])
			continue
		if ln.begins_with("tick,"):
			var h := ln.split(",")
			for i in h.size(): cols[h[i]] = i
			continue
		var r := ln.split(",")
		if int(r[0]) == rows.size() + 1: rows.append(r)
	if st.is_empty(): print("tactics_log: no race start before tick %d" % ta); return 1
	var trk := str(setup.get("track", "")); var pcar := str(setup.get("player_car", "")); var ocar := str(st.get("car", ""))
	var road_path := "res://tracks/%s/%s_road.json" % [trk, trk]
	if not FileAccess.file_exists(road_path) or not FileAccess.file_exists("res://cars/%s.json" % ocar):
		print("tactics_log: SKIP (missing data)"); return 0
	var road := TrackRoad.load_json(road_path)
	AiDriver.lazy_default = st.get("lazy", "1") == "1"
	var player := CarModel.new()
	player.load_pbs(JSON.parse_string(FileAccess.get_file_as_string("res://cars/%s.json" % pcar)))
	player.set_track(road); player.driver = true; player.reset()
	var rs := RaceStart.new(); rs.enabled = setup.get("race_sim", "0") == "1"
	var o := Opponent.new()
	o.car_id = ocar; o.strength = float(st.get("strength", AiDriver.STRENGTH_DEFAULT)); o.race_start = rs
	o.player = player; o.rubber = st.get("rubber", "1") == "1"; o.defend = false
	o.car.load_pbs(JSON.parse_string(FileAccess.get_file_as_string("res://cars/%s.json" % ocar)))
	o.set_road(road)
	var g := Main.drivelog_unb64(str(st.grid))
	var gs := road.start(CarModel.START_NODE, road.grid_lateral(TrackRoad.GRID_OPPONENT_SLOT, CarModel.START_NODE))
	o.restart(g[1] - gs.pos.y)
	var col := CarCollision.new(); col.rng.state = int(st.col_rng)
	var tac := o.ai.rc as AiTactics
	var start: int = st.tick
	tb = mini(tb, rows.size())
	print("tactics_log: %s, %s, player %s, AI %s, %s, ticks %d ... %d" % [file.get_file(), trk, pcar, ocar,
		"AI drives freely" if free else "open loop (AI on its logged states)", ta, tb])
	print("   tick    gap   dlat   v_ai  v_pl   cap  thr  why         decision")
	var prev_frame := -1
	var n := 0; var n_bind := 0; var n_lift := 0; var n_pass := 0; var n_act := 0; var sum_m := 0.0; var n_m := 0
	var contacts := 0; var first_ahead := -1; var changes := 0; var last_run := ""
	var best_gain := -INF; var worst_gain := INF
	var n_side_cap := 0; var n_side_path := 0; var side_cap_max := 0.0
	var prederr := OS.get_cmdline_user_args().has("--prederr"); var pe_serial := -1
	var pe_sum := PackedFloat64Array(); pe_sum.resize(12); var pe_n := PackedInt32Array(); pe_n.resize(4)
	var behind: Array = []         # the gain on the ticks directly behind (bumper gap below 2 m)
	for t in range(start + 1, tb + 1):
		var row: PackedStringArray = rows[t - 1]
		if row[cols.o0_state] == "": continue
		var fr := int(row[cols.frame])
		if fr != prev_frame:
			rs.clock = int(row[cols.clock])
			o.race_cars = [player, o.car]; o.humans = [player]
			o.prepare(); prev_frame = fr
		Main.drivelog_set_pstate(player, Main.drivelog_unb64(row[cols.p_state]))
		var v0 := o.car.v_long
		o.ai.tick()
		var rel := Main.drivelog_relation(o.ai, player)
		if t >= ta:
			n += 1
			if tac.cap < v0 + 0.05: n_bind += 1
			if o.car.pedal_pos < 255 and not o.ai.hold: n_lift += 1
			if tac.plan != AiRacecraft.Plan.NONE: n_act += 1
			if tac.plan == AiRacecraft.Plan.PASS: n_pass += 1
			if tac.cand_run != last_run:
				changes += 1; last_run = tac.cand_run
				if OS.get_cmdline_user_args().has("--switches"): print("  switch %d gap %.1f dlat %+.2f: %s" % [t, rel[0], rel[1], tac.cand_line()])
			# braking by the tactics' cap beside the player on a full-throttle stretch
			if tac.cap < v0 - 0.5 and float(rel[0]) < 0.0 and o.ai.target_at(o.ai.car_f()) > v0 + 3.0:
				n_side_cap += 1; side_cap_max = maxf(side_cap_max, v0 - tac.cap)
				if tac.why == "path": n_side_path += 1
			# the gain of the best pass candidate over following (base or solo)
			var fol := NAN; var pas := -INF
			for c: Dictionary in tac.cands:
				if c.bad: continue
				if (c.sides as Dictionary).is_empty(): fol = float(c.score)
				else: pas = maxf(pas, float(c.score))
			if not is_nan(fol) and pas > -INF and rel[3] == "ahead" and float(rel[0]) < 2.0:
				behind.append(pas - fol)
			if not is_nan(fol) and pas > -INF:
				sum_m += pas - fol; n_m += 1; best_gain = maxf(best_gain, pas - fol); worst_gain = minf(worst_gain, pas - fol)
			if rel[3] == "behind" and first_ahead < 0: first_ahead = t
			# --prederr: how far the prediction of the player's place across the road is off after 1 / 2 / 3 / 5 s
			if prederr and tac.cand_serial != pe_serial and not tac.obs.is_empty() and absf(float(rel[0])) < 60.0:
				pe_serial = tac.cand_serial
				var ob: Dictionary = tac.obs[0]
				for hi in PE_T.size():
					var tt := t + int(PE_T[hi] * 30.0)
					if tt > rows.size(): continue
					var rw: PackedStringArray = rows[tt - 1]
					var seg := road.node(int(rw[cols.segment]))
					var line: float = o.ai.line_off[seg] + o.ai.offset
					var real := float(rw[cols.lat_m])
					var preds := [AiTactics.lat_pred(ob, PE_T[hi], line), float(ob.lat), float(ob.lat) + line - float(ob.line0)]
					for m in 3: pe_sum[hi * 3 + m] += (preds[m] - real) * (preds[m] - real)
					pe_n[hi] += 1
			if (t - ta) % step == 0:
				if OS.get_cmdline_user_args().has("--dbg") and not tac.obs.is_empty() and tac.obs[0].has("pv"):
					var ob: Dictionary = tac.obs[0]
					print("      dbg hl %.2f %.2f d %.2f gap %.2f acc %.2f pv %s px-xf %s enc %s" % [tac._hl, ob.hl, ob.d, ob.gap, ob.acc, [ob.pv[0], ob.pv[5], ob.pv[25]], [ob.px[0] - tac._xf[0], ob.px[5] - tac._xf[5], ob.px[25] - tac._xf[25]], ob.get("enc")])
				print("  %5d  %5.1f  %+5.2f  %5.1f %5.1f  %5s  %3d  %-10s  %s" % [t, rel[0], rel[1], v0, player.v_long,
					("%.1f" % tac.cap) if tac.cap < INF else "-", o.car.pedal_pos, tac.why.left(10), tac.cand_line() + " [a_lat %.1f target %.1f]" % [tac.g_a, o.ai.target_at(o.ai.car_f())]])
		if free:
			col.step([player, o.car])
			for ev: Dictionary in col.last_events:
				if ev.a == o.car or ev.b == o.car:
					o.ai.contact(ev.j)
					if t >= ta: contacts += 1
		else:
			var a := Main.drivelog_unb64(row[cols.o0_state])
			var c := o.car
			c.pos = Vector2(a[0], a[1]); c.heading = a[2]; c.vel = Vector2(a[3], a[4]); c.v_long = a[5]; c.yaw = a[6]; c.steer = a[7]
			c.segment = int(row[cols.o0_seg]); c.v_lat = float(row[cols.o0_vlat])
			tac.rebase(o.ai, float(row[cols.o0_lat]))
	print("  summary of ticks %d ... %d (%d): path active %d, a pass candidate running %d, changes of the running candidate %d" % [ta, tb, n, n_act, n_pass, changes])
	print("    cap binding (cap <= speed) on %d ticks, throttle below full on %d ticks" % [n_bind, n_lift])
	if n_m > 0: print("    best pass candidate against following: mean %+.1f m, min %+.1f m, max %+.1f m over %d decisions-ticks (switch threshold %.1f m)" % [sum_m / n_m, worst_gain, best_gain, n_m, AiTactics.SWITCH_GAIN])
	else: print("    no tick with both a follow and a pass candidate")
	if prederr:
		for hi in PE_T.size():
			if pe_n[hi] > 0: print("    prediction of the player's lateral after %.0f s (within 60 m, %d decisions): rms error %.2f m as now (beside the line, lateral speed fading), %.2f m keeping the road lateral, %.2f m beside the line without lateral speed" % [
				PE_T[hi], pe_n[hi], sqrt(pe_sum[hi * 3] / pe_n[hi]), sqrt(pe_sum[hi * 3 + 1] / pe_n[hi]), sqrt(pe_sum[hi * 3 + 2] / pe_n[hi])])
	print("    cap below the speed with the bumpers overlapping where the profile wants more: %d ticks (%d by the path's curve limit), at most %.1f m/s below" % [n_side_cap, n_side_path, side_cap_max])
	if not behind.is_empty():
		behind.sort()
		print("    directly behind (bumper gap < 2 m, %d ticks): median %+.1f m, lower quartile %+.1f m, upper quartile %+.1f m; above the threshold on %d %%" % [behind.size(),
			behind[behind.size() / 2], behind[behind.size() / 4], behind[behind.size() * 3 / 4], 100 * behind.filter(func(x: float) -> bool: return x > AiTactics.SWITCH_GAIN).size() / behind.size()])
	if free: print("    contacts %d, AI first ahead of the player (bumper clear) at tick %s" % [contacts, str(first_ahead) if first_ahead >= 0 else "never"])
	print("    invariant (a path's own bend never limits the speed below the free run's where the line leaves grip): %d decisions, broken by the taken candidate on %d (at most %.1f m/s below), by any candidate on %d; a bend paid for in a corner without grip left: %d (at most %.1f m/s); the taken path leaves the tarmac on %d (at most %.2f m)" % [AiTactics.inv_dec, AiTactics.inv_run, AiTactics.inv_max, AiTactics.inv_any, AiTactics.inv_paid, AiTactics.inv_paid_max, AiTactics.inv_off, AiTactics.inv_off_max])
	print("    sight: %d checks (ticks with the player in reach), the player not in sight on %d (%.1f %%), of those still known from memory %d; a remembered place in sight (forgotten there) %d times; a remembered car held more than 10 m from the real one on %d ticks; %.1f us per check" % [tac.sight_checks, tac.sight_hidden, 100.0 * tac.sight_hidden / maxf(tac.sight_checks, 1), tac.sight_recalled, tac.sight_dropped, tac.sight_off, float(tac.sight_usec) / maxf(tac.sight_checks, 1)])
	print("    CPU per decision: mean %.0f us, max %d us (%d decisions)" % [float(tac.decide_sum_usec) / maxf(tac.decisions, 1), tac.decide_max_usec, tac.decisions])
	return 0

static func _kv(p: PackedStringArray) -> Dictionary:
	var d := {}
	for s in p:
		var i := s.find("=")
		if i > 0: d[s.left(i)] = s.substr(i + 1)
	return d
