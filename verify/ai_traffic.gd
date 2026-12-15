extends SceneTree
# Headless check of the racers' AI in road traffic (ai_tactics.gd against traffic.gd; docs/AI_RACECRAFT_DESIGN.md
# "Traffic: revision 2026-12-13"): the acceptance check of build stage B2a, in verify/run_all.sh.
#
# 1. Scenes (default): one AI (DVIPER, AiDriver, no rubber band, strength STRENGTH_DEFAULT) on AL1 against scripted
#    traffic (Traffic.scripted, spawn_at), each scene from STARTS starts (the traffic moved along the road, so the
#    model's steps and the meeting places fall elsewhere), and once alone (the time reference). In main.gd's lockstep
#    order: the AI's tick, the traffic's tick, the collisions, the wrecks. Per scene: contacts with traffic (events and
#    starts with any), the hardest impulse, crashes, recoveries, the time lost against the run alone (median, worst),
#    the lowest speed as a share of the run alone, how often the gap was taken (see `gap` below), and the decisions near
#    traffic: candidates, impossible ones, decisions with every candidate impossible, decisions with a path between two
#    traffic cars offered / possible / taken.
#      slow        1 + 1 lanes: a car in the AI's lane at 30 m/s (world), nothing else
#      oncoming    1 + 1: one oncoming car, nothing else (the AI's line uses the whole road)
#      slow+onc    1 + 1: the slow car and an oncoming one that meets the AI about where it reaches the slow car
#      wreck       1 + 1: a wreck standing in the lane the AI's line is in
#      wreck+onc   1 + 1: a wreck in the AI's own lane and an oncoming car that meets the AI there
#      blind       1 + 1: an oncoming car met in a left-hander whose apex the AI's line takes in the oncoming lane
#      pair        1 + 2 lanes: two cars side by side in the two lanes of the AI's direction, the oncoming lane free
#      pair+onc    1 + 2: the same, the oncoming lane taken by three cars when the AI arrives (the gap between is left)
#      stagger+onc 1 + 2: the two cars 30 m apart along the road, the oncoming lane taken
#      turn-in 1075 / 1180   AL2: a wreck on the racing line where the line sweeps across the road into a right-hander
#                  (design 14.11): no contact; the time lost and the ticks off the tarmac are printed, not judged
#      finish      1 + 1: the AI crosses the finish line and parks; traffic of both directions arrives for FIN_SECS s
#    PASS (B2a, section 14.8 of the design; owner 2026-12-13: a gap is stabbed through at full speed, a crash there is
#    the accepted risk; braking only when no line allows an attempt). In every scene: no recovery, every start done, no
#    braking (at most BRAKE_TICKS brake ticks more than alone; blind: BRAKE_BLIND), time lost at most LOSS_MED median /
#    LOSS_MAX worst.
#    One thing to go round (slow, oncoming, wreck, pair) and finish: no contact. A gap between two cars (slow+onc,
#    wreck+onc, pair+onc, stagger+onc): at GAP_V of the speed alone or more, at most 0.3 s lost; contacts there are
#    reported, not judged. blind: only the starts that see the car from EARLY_SIGHT on are judged (the blind ones wait
#    for B2b). finish: no contact past the line, no traffic car stopped by the parked car, its inner side PARK_CLEAR m
#    or more outside the tarmac.
# 2. --field[=<track>] [--traffic=<n>]: the full field (as verify/full_field.gd: 8 AIs, the traffic around the first)
#    with the same probes: per decision near traffic and per contact episode (what kind, the AI's speed, how far it was
#    off its reference, how old its side was, what the traffic car did in the second before). A measurement, no PASS.
# 3. --flow[=<track>] [--traffic=<n>] [--secs=<s>]: one AI through random traffic, the same probes.
# Options: --scene=<name> one scene only; --start=<k> one start only; --trace a line per decision of that run (--ticks:
# and one per tick); --why the last decisions before every hard contact (field / flow).
#   Godot --headless --path . -s res://verify/ai_traffic.gd -- [--check] [--scene=..] [--field] [--flow] [--traffic=4]
const PLAYER := "DVIPER"
const STARTS := [0.0, 9.0, 18.0, 27.0, 36.0]   # m the traffic is moved along the road per start
const V_SLOW := 30.0               # m/s (world): the slow car (the AL limit is 27.94)
const V_ONC := 33.75               # m/s (world): the oncoming cars
const NODE_11 := 1458              # AL1: 1 + 1 lanes, straight 1452 ... 1570 (the crest of node 1588 is not reached)
const END_11 := 1570
const NODE_12 := 205               # AL1: 1 + 2 lanes 193 ... 367, straight
const END_12 := 345
const NODE_BLIND := 1166           # AL1: left-hander 1154 ... 1184, the line 3.7 m left of the node line, 44 ... 50 m/s
const NODES_TURN_IN := [1075, 1180]   # AL2: where the racing line sweeps across the road into a right-hander's apex
const NODE_FIN := 1790             # AL1: the finish line is at node 1899
const RUN_IN := 90                # nodes the AI drives alone before a scene starts (it is settled on its reference then)
const FIN_SECS := 40.0             # s after the line the finish scene runs
const GAP_T := 1.0                 # s between passing the two marked cars for "between them"
const GAP_V := 0.97                # share of the speed alone the AI keeps through a gap (race speed: no lift)
const EARLY_SIGHT := 200.0         # m: `blind` in B2a: only the starts that see the car from further than this are judged
# proposed limits (B2)
const LOSS_MED := 0.2              # s lost against the run alone, median of a scene's starts ...
const LOSS_MAX := 0.5              # ... and worst (gap scenes: 0.3 s worst)
const BRAKE_TICKS := 3             # ticks with the brake pedal more than alone, at most, where nothing needs braking
const BRAKE_BLIND := 10            # ... in `blind`: the 1.2 m gap to traffic makes the path round the car tighter in the bend (design 14.18)
const PARK_CLEAR := 0.3            # m between a parked car's side and the lane's edge (the tarmac's edge)
const HARD_J := 2.0                # impulse from which a contact is listed as hard (field / flow)

var road: TrackRoad
var pbs: Dictionary
var trace := false
var why := false
var one_scene := ""
var one_start := -1

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var field := ""; var flow := ""; var density := 4.0; var secs := 150.0
	for a in args:
		if a == "--field": field = "AL1"
		if a.begins_with("--field="): field = a.substr(8)
		if a == "--flow": flow = "AL1"
		if a.begins_with("--flow="): flow = a.substr(7)
		if a.begins_with("--traffic="): density = float(a.substr(10))
		if a.begins_with("--secs="): secs = float(a.substr(7))
		if a.begins_with("--scene="): one_scene = a.substr(8)
		if a.begins_with("--start="): one_start = int(a.substr(8))
		if a == "--trace": trace = true
		if a == "--why": why = true
	pbs = _pbs(PLAYER)
	var t0 := Time.get_ticks_msec()
	var ok := true
	if field != "": _field(field, density)
	elif flow != "": _flow(flow, density, secs)
	else: ok = _scenes()
	print("runtime %.1f s" % ((Time.get_ticks_msec() - t0) / 1000.0))
	if args.has("--check") and field == "" and flow == "":
		print("ai_traffic: %s (expect no braking and no time lost in any scene, no contact where one car is gone round or past the finish, gaps taken at >= %.0f %% of the speed alone, parked cars off the tarmac; blind starts are not judged)" % [
			"PASS" if ok else "FAIL", GAP_V * 100.0])
		quit(0 if ok else 1)
		return
	quit()

static func _pbs(id: String) -> Dictionary:
	var p := "res://cars/%s.json" % id
	if not FileAccess.file_exists(p): return {}
	return JSON.parse_string(FileAccess.get_file_as_string(p))

# --- the probe: what one AI's tactics do near traffic (reads AiTactics' public state only) ---

class Probe:
	var ai: AiDriver
	var road: TrackRoad
	var name := ""
	var serial := -1
	var dec := 0                   # decisions with a traffic car in the encounter set or beside the AI
	var cands := 0                 # ... their candidates
	var bad := 0                   # ... of them impossible
	var all_bad := 0               # decisions with every candidate impossible
	var took_bad := 0              # decisions whose taken candidate is impossible
	var btw_off := 0               # decisions with a path between two traffic cars among the candidates
	var btw_ok := 0                # ... not impossible
	var btw_run := 0               # ... taken
	var btw_margin := PackedFloat32Array()   # score of the best possible "between" less the taken candidate's (when not taken)
	var follow_ticks := 0          # ticks the follow speed behind a traffic car holds the AI (cap < v + 0.3)
	var onc_brake_ticks := 0       # ... of them behind an oncoming car (the AI brakes for a car coming at it)
	var near_ticks := 0            # ticks with a traffic car within 60 m ahead / 10 m behind
	var err_near := PackedFloat32Array()   # |lateral - reference| on those ticks
	var side_changes := 0          # changes of the running candidate on those ticks
	var last_run := ""
	var last_change := -1000
	var ring: Array = []           # the last decisions (text)
	var hist: Array = []           # per tick: [tick, lateral, reference, v, cap, run]
	var last_all_bad := false
	var ticks := 0
	var trace := false
	var first_seen := {}           # CarModel (traffic) -> [tick, distance m, the AI's speed then, the last tick it was seen]
	var why_bad := {}              # impossible candidates by what made them so (_bad_cause)
	var fallback := {}             # decisions with every candidate impossible: the candidate driven then

	func step(kinds: Dictionary) -> void:
		ticks += 1
		var rc := ai.rc; var car := ai.car
		var lat := road.lateral(car.segment, car.pos)
		var ref := ai.ref_lateral_at(ai.car_f())
		var near := false
		for o: Dictionary in rc.obs:
			if int(o.kind) != AiTactics.Kind.TRAFFIC: continue
			if float(o.d) < 60.0 and float(o.d) > -10.0: near = true
			if int(o.seen) == rc._ticks:
				# (the traffic's shells are reused: a car not seen for a second is a new sighting)
				if not first_seen.has(o.car) or ticks - int(first_seen[o.car][3]) > 30: first_seen[o.car] = [ticks, float(o.d), car.v_long, ticks]
				else: first_seen[o.car][3] = ticks
		if near:
			near_ticks += 1; err_near.append(absf(lat - ref))
			if rc.cand_run != last_run and rc.plan != AiTactics.Plan.NONE: side_changes += 1
		if rc.cand_run != last_run: last_change = ticks
		last_run = rc.cand_run
		if rc.in_way != null and kinds.has(rc.in_way) and rc.cap < car.v_long + 0.3:
			follow_ticks += 1
			if (rc.in_way as CarModel).vel.dot(Vector2(sin(road.heading[road.node(car.segment)]), cos(road.heading[road.node(car.segment)]))) < -1.0:
				onc_brake_ticks += 1
		hist.append([ticks, lat, ref, car.v_long, rc.cap, rc.cand_run])
		if trace and OS.get_cmdline_user_args().has("--ticks"):
			print("      tick %d node %d v %.1f lat %+.2f ref %+.2f base %+.2f line %+.2f lazy %s rejoin %.0f m plan %d run %s cap %s %s thr %d brk %d" % [ticks, car.segment, car.v_long, lat, ref,
				ai._ref_base(ai.car_f()), AiTactics._line_at(ai, ai.car_f()), ai.lz_on, ai.rj_len, rc.plan, rc.cand_run, ("%.1f" % rc.cap) if rc.cap < INF else "-", rc.why, car.throttle_pos if "throttle_pos" in car else -1, car.brake_pos])
		if hist.size() > 90: hist.pop_front()
		if rc.cand_serial == serial: return
		serial = rc.cand_serial
		var rel := false
		for o: Dictionary in rc.obs:
			if int(o.kind) != AiTactics.Kind.TRAFFIC: continue
			if o.get("enc", false) or absf(float(o.d)) < float(o.hl) + 2.3: rel = true
		if not rel: return
		dec += 1
		var n_bad := 0; var taken_bad := false
		var b_off := false; var b_ok := false; var b_run := false; var b_best := -INF; var run_score := NAN
		for c: Dictionary in rc.cands:
			cands += 1
			if c.bad:
				n_bad += 1
				var cause := _bad_cause(c)
				why_bad[cause] = int(why_bad.get(cause, 0)) + 1
			if str(c.id) == rc.cand_run:
				taken_bad = c.bad
				if not c.bad: run_score = float(c.score)
			var l := false; var r := false
			for k: CarModel in (c.sides as Dictionary):
				if not kinds.has(k): continue
				if float(c.sides[k]) > 0.0: r = true
				else: l = true
			if l and r:
				b_off = true
				if not c.bad:
					b_ok = true; b_best = maxf(b_best, float(c.score))
					if str(c.id) == rc.cand_run: b_run = true
		bad += n_bad
		last_all_bad = n_bad == rc.cands.size()
		if last_all_bad:
			all_bad += 1
			fallback[rc.cand_run] = int(fallback.get(rc.cand_run, 0)) + 1
		if taken_bad: took_bad += 1
		if b_off: btw_off += 1
		if b_ok: btw_ok += 1
		if b_run: btw_run += 1
		elif b_ok and not is_nan(run_score): btw_margin.append(b_best - run_score)
		var line := "t %d node %d v %.1f lat %+.2f ref %+.2f cap %s | %s" % [ticks, car.segment, car.v_long, lat, ref,
			("%.1f" % rc.cap) if rc.cap < INF else "-", rc.cand_line()]
		ring.append(line)
		if ring.size() > 8: ring.pop_front()
		if trace: print("    " + line.substr(0, 700))

	## Why the model called candidate c impossible (the first traffic car its model run lies in, AiTactics._roll's test
	## repeated on the published steps c.xs / c.ds against the car's prediction o.px / o.pd):
	##   "own line"  the candidate is the driver's own line / the base (no car has a side in it)
	##   "no side"   a candidate with sides, but this car has none (beyond MAX_SIDES, or not in the encounter set)
	##   "schedule"  it has one, but the model run meets the car outside the stretch the path was pushed aside for
	##               (that stretch is laid out for the AI's free run, the model run is slower or the car comes at it)
	##   "edge"      the side asked for has no room between the car and the tarmac's edge
	##   "reach"     the bound is there and has room, the path does not get to it (bend budget, two cars' bounds in conflict)
	func _bad_cause(c: Dictionary) -> String:
		var rc := ai.rc
		var xs: PackedFloat32Array = c.get("xs", PackedFloat32Array()); var ds: PackedFloat32Array = c.get("ds", PackedFloat32Array())
		if xs.size() != AiTactics.STEPS + 1: return "?"
		for o: Dictionary in rc.obs:
			if int(o.kind) != AiTactics.Kind.TRAFFIC or not o.has("px"): continue
			var px: PackedFloat32Array = o.px; var pd: PackedFloat32Array = o.pd
			var l: float = rc._hl + float(o.hl)
			for k in range(1, AiTactics.STEPS + 1):
				var r0 := px[k - 1] - xs[k - 1]; var r1 := px[k] - xs[k]
				if not ((r0 >= l and r1 < l) or absf(r1) < l or absf(r0) < l): continue
				var over: float = rc._hw + float(o.hw) - absf((pd[k - 1] + pd[k]) * 0.5 - (ds[k - 1] + ds[k]) * 0.5)
				if over <= 0.0: continue
				var sides: Dictionary = c.sides
				if sides.is_empty(): return "own line"
				if not sides.has(o.car) or not o.has("xa"): return "no side"
				var xm := xs[k - 1]
				if xm < float(o.xa) - 6.0 or xm > float(o.xb) + 6.0: return "schedule"
				var s: float = sides[o.car]
				var kk: int = rc._k_of(xm)
				var b: float = (float(o.dmax) if s > 0.0 else float(o.dmin)) + s * (rc._hw + float(o.hw))
				if (s > 0.0 and b > rc.g_hi[kk]) or (s < 0.0 and b < rc.g_lo[kk]): return "edge"
				return "reach"
		return "other"

	static func med(a: PackedFloat32Array, q := 0.5) -> float:
		if a.is_empty(): return NAN
		var b := Array(a); b.sort()
		return b[clampi(int(q * b.size()), 0, b.size() - 1)]

	func add(p: Probe) -> void:
		dec += p.dec; cands += p.cands; bad += p.bad; all_bad += p.all_bad; took_bad += p.took_bad
		btw_off += p.btw_off; btw_ok += p.btw_ok; btw_run += p.btw_run; btw_margin.append_array(p.btw_margin)
		follow_ticks += p.follow_ticks; onc_brake_ticks += p.onc_brake_ticks; near_ticks += p.near_ticks
		err_near.append_array(p.err_near); side_changes += p.side_changes; ticks += p.ticks
		for k in p.why_bad: why_bad[k] = int(why_bad.get(k, 0)) + int(p.why_bad[k])
		for k in p.fallback: fallback[k] = int(fallback.get(k, 0)) + int(p.fallback[k])

	func text() -> String:
		return "decisions near traffic %d: candidates %d, impossible %d (%.0f %%) by cause %s, every candidate impossible %d (%.1f %%; driven then: %s), the taken one impossible %d; a path between two traffic cars offered %d, possible %d, taken %d%s; held by the follow speed behind traffic %d ticks (%d of them braking for an oncoming car); within 60 m of traffic %d ticks: off the reference median %.2f m, 90 %% %.2f m, max %.2f m, side changes %d" % [
			dec, cands, bad, 100.0 * bad / maxi(cands, 1), str(why_bad), all_bad, 100.0 * all_bad / maxi(dec, 1), str(fallback), took_bad, btw_off, btw_ok, btw_run,
			(" (not taken: its score %.1f m behind the taken one in the median)" % -med(btw_margin)) if not btw_margin.is_empty() else "",
			follow_ticks, onc_brake_ticks, near_ticks, med(err_near), med(err_near, 0.9), med(err_near, 0.999), side_changes]

# --- contact episodes with traffic ---

class Contacts:
	var road: TrackRoad
	var tr: Traffic
	var thist := {}                # TrafficCar -> Array of [x, d, vx, state] per tick (the last 61)
	var last := {}                 # "racer|traffic" -> tick of the last contact
	var rows: Array = []
	var kinds_n := {}
	var events := 0
	var jmax := 0.0
	var crashes := 0
	var past_line := 0             # events with the racer past its finish line

	func track() -> void:
		for c: TrafficCar in tr.cars:
			var h: Array = thist.get_or_add(c, [])
			h.append([c.x, c.d, c.vx, c.state])
			if h.size() > 61: h.pop_front()
		for c in thist.keys():
			if not tr.cars.has(c): thist.erase(c)

	func hit(tick: int, e: Dictionary, p: Probe, why: bool) -> void:
		var rc_car := p.ai.car
		var ts: CarModel = e.b if e.a == rc_car else e.a
		var tc: TrafficCar = null
		for c: TrafficCar in tr.cars:
			if c.shell == ts: tc = c
		if tc == null: return
		events += 1; jmax = maxf(jmax, e.j)
		if e.crash: crashes += 1
		if p.ai.fin_side != 0: past_line += 1
		var key := "%s|%d" % [p.name, tc.get_instance_id()]
		var first: bool = tick - int(last.get(key, -1000)) > 30
		last[key] = tick
		if not first: return
		var h: Array = thist.get(tc, [])
		var b: Array = h[maxi(h.size() - 31, 0)] if not h.is_empty() else [tc.x, tc.d, tc.vx, tc.state]   # a second before
		var me := tr.proxies.get(rc_car) as TrafficCar
		var kind := ""
		if p.ai.fin_side != 0: kind = "past the finish line"
		elif int(b[3]) == TrafficCar.State.WRECK: kind = "a wreck"
		elif float(b[2]) < -1.0: kind = "oncoming"
		elif me != null and me.x < tc.x - tc.hl: kind = "from behind"
		else: kind = "beside / other"
		kinds_n[kind] = int(kinds_n.get(kind, 0)) + 1
		var err := 0.0; var err_max := 0.0; var v1 := rc_car.v_long
		for r: Array in p.hist:
			if int(r[0]) >= p.ticks - 30:
				err_max = maxf(err_max, absf(float(r[1]) - float(r[2])))
				if int(r[0]) == p.ticks - 30: v1 = float(r[3])
		if not p.hist.is_empty(): err = float(p.hist[-1][1]) - float(p.hist[-1][2])
		var lat_pred_err := tc.d - float(b[1])                               # the prediction "keeps its lateral", 1 s old
		var x_pred_err := tc.x - (float(b[0]) + float(b[2]) * float(h.size() - 1 - maxi(h.size() - 31, 0)) / 30.0)   # "keeps its speed"
		var fs: Array = p.first_seen.get(ts, [p.ticks, 0.0, 0.0, p.ticks])
		rows.append({seen_t = (p.ticks - int(fs[0])) / 30.0, seen_d = float(fs[1]), tick = tick, j = float(e.j), kind = kind, name = p.name, v = rc_car.v_long, v1 = v1, err = err, err_max = err_max,
			age = p.ticks - p.last_change, run = p.ai.rc.cand_run, all_bad = p.last_all_bad, tdir = tc.dir, tv = tc.v, tv1 = absf(float(b[2])),
			dlat = lat_pred_err, dx = x_pred_err, node = rc_car.segment, lat = road.lateral(rc_car.segment, rc_car.pos), td = tc.d,
			ring = p.ring.duplicate() if why else []})

	func report(hard_j: float, why: bool) -> void:
		print("  contact episodes with traffic %d (events %d, impulse max %.1f, crashes %d, events past the finish line %d): %s" % [
			rows.size(), events, jmax, crashes, past_line, str(kinds_n)])
		var hard: Array = []
		for r: Dictionary in rows:
			if float(r.j) >= hard_j: hard.append(r)
		var v := PackedFloat32Array(); var er := PackedFloat32Array(); var age := PackedFloat32Array(); var ab := 0
		var dl := PackedFloat32Array(); var dxs := PackedFloat32Array(); var slowed := 0; var solo := 0
		var st := PackedFloat32Array(); var late := 0
		for r: Dictionary in hard:
			st.append(r.seen_t)
			if float(r.seen_t) < 1.5: late += 1
			v.append(r.v1); er.append(absf(r.err_max)); age.append(r.age); dl.append(absf(r.dlat)); dxs.append(absf(r.dx))
			if r.all_bad: ab += 1
			if float(r.v1) < 40.0: slowed += 1
			if str(r.run) == "solo" or str(r.run) == "base": solo += 1
		print("  hard ones (impulse >= %.1f): %d. The AI's speed a second before: median %.1f m/s (below 40 m/s: %d); off its reference in that second: median %.2f m, max %.2f m; its side was %.0f ticks old in the median (younger than 30 ticks: %d); every candidate impossible at its last decision: %d; on its own line (solo / base): %d; the car had been in sight for %.1f s in the median (less than 1.5 s: %d); the traffic car a second before against 'keeps lane and speed': across median %.2f m (max %.2f), along median %.1f m (max %.1f)" % [
			hard_j, hard.size(), Probe.med(v), slowed, Probe.med(er), Probe.med(er, 0.999), Probe.med(age), _below(age, 30.0), ab, solo, Probe.med(st), late,
			Probe.med(dl), Probe.med(dl, 0.999), Probe.med(dxs), Probe.med(dxs, 0.999)])
		for r: Dictionary in hard:
			print("    tick %d %s node %d: %s (seen %.1f s before at %.0f m), impulse %.1f; AI v %.1f (1 s before %.1f) lat %+.2f, off its reference %+.2f (max %.2f), running %s for %d ticks%s; traffic dir %+d d %+.2f v %.1f (1 s before %.1f), moved across %+.2f m and %+.1f m along against the prediction" % [
				r.tick, r.name, r.node, r.kind, r.seen_t, r.seen_d, r.j, r.v, r.v1, r.lat, r.err, r.err_max, r.run, r.age, ", every candidate impossible" if r.all_bad else "",
				r.tdir, r.td, r.tv, r.tv1, r.dlat, r.dx])
			if why:
				for l: String in r.ring: print("        " + l.substr(0, 600))

	static func _below(a: PackedFloat32Array, x: float) -> int:
		var n := 0
		for y in a:
			if y < x: n += 1
		return n

# --- scenes ---

func _ai(node: int, v0: float) -> AiDriver:
	var car := CarModel.new()
	car.load_pbs(pbs); car.set_track(road)
	Opponent.grid(car, road, 0.5)
	var ai := AiDriver.new(); ai.rubber = false
	ai.setup(car, road, AiDriver.STRENGTH_DEFAULT)
	ai.traffic_on = true
	ai.start_here()
	car.start_in_gear = true; car.reset(); car.start_in_gear = false
	var s := road.start(node, ai.line_off[node])
	car.heading = s.heading; car.segment = s.segment; car.pos = s.pos
	car.place_on_road()
	car.prev_pos = car.pos; car.prev_heading = car.heading; car.prev_height = car.height
	car.set_speed(v0 if v0 > 0.0 else ai.target_at(float(node)) * 0.9)
	ai.restart()
	for _t in 30: ai.tick()
	return ai

## A traffic car at x (m along the road), lane, direction, world speed (0: a wreck standing there).
static func _put(tr: Traffic, x: float, lane: int, dir: int, v: float, mdl: String) -> TrafficCar:
	var c := tr.spawn_at(x, lane, dir, v, mdl, maxf(v, 1.0) / tr.limit_w(x), 4.0)
	if c != null and v <= 0.0: tr.make_wreck(c)
	return c

## One run. The AI starts RUN_IN nodes before `node` and drives there alone (settled: on its own reference); at `node`
## the clock starts and `place` (Callable(tr, x of the AI, ai) -> Array of the two marked cars or []) puts the traffic;
## invalid: alone. Until the AI is at node `end` (finish scene: FIN_SECS after its line) or max_s.
func _run(node: int, end: int, place: Callable, max_s: float, finish := false) -> Dictionary:
	var ai := _ai(node - RUN_IN, -1.0)
	var car := ai.car
	var tr := Traffic.new(); tr.draw = false; tr.scripted = true
	tr.set_road(road); tr.reset_window(car, false)
	var col := CarCollision.new()
	var guard := 0
	while car.segment < node and guard < 3000:
		ai.tick(); guard += 1
	tr.tick(car, [car])
	var marked: Array = []
	if place.is_valid(): marked = place.call(tr, tr.me.x, ai)
	var p := Probe.new(); p.ai = ai; p.road = road; p.name = PLAYER; p.trace = trace
	var cn := Contacts.new(); cn.road = road; cn.tr = tr
	var st := {ticks = 0, done = false, contacts = 0, jmax = 0.0, crashes = 0, vmin = INF, t_a = -1, t_b = -1, between = false,
		v_gap = 0.0, seen = INF, park_lat = NAN, park_clear = NAN, past = 0, wrecks = 0, stops = 0, line_tick = -1, shoulder = 0,
		x0 = tr.me.x, brake = 0, clear_gap = NAN, clear_t = NAN, in_way0 = false}
	var at := PackedInt32Array(); at.resize(road.count); at.fill(-1)   # tick at which the AI reached node n
	var limit := int(max_s * CarModel.TICK)
	var crashed := false
	while st.ticks < limit:
		tr.ai_view(ai.rc, [], car.segment)
		ai.tick()
		tr.tick(car, [car])
		col.step([car] + tr.collide_cars([car]))
		tr.after_collisions(col.last_events)
		st.ticks += 1
		if at[car.segment] < 0: at[car.segment] = st.ticks
		p.step(ai.rc.kinds)
		cn.track()
		for e: Dictionary in col.last_events:
			if e.a == car or e.b == car:
				ai.contact(e.j_ai)
				st.contacts += 1; st.jmax = maxf(st.jmax, e.j)
				cn.hit(st.ticks, e, p, why)
		if car.crashed and not crashed: st.crashes += 1
		crashed = car.crashed
		if car.surface != 0: st.shoulder += 1
		if st.line_tick < 0:
			st.vmin = minf(st.vmin, car.v_long)
			if car.brake_pos > 0: st.brake += 1
		if st.seen == INF:
			for o: Dictionary in ai.rc.obs:
				if int(o.kind) == AiTactics.Kind.TRAFFIC and float(o.d) > 0.0: st.seen = minf(st.seen, float(o.d))
		var me: TrafficCar = tr.me
		# the nearest traffic car ahead: from which bumper gap (and how long before they meet) the AI's side is clear of it
		var nc: TrafficCar = null
		for c: TrafficCar in tr.cars:
			if c.x - c.hl > me.x + me.hl and (nc == null or c.x < nc.x): nc = c
		if nc != null and (not st.has("near_car") or st.near_car == nc):
			var side := absf(me.d - nc.d) - me.hw - nc.hw
			if not st.has("near_car"):
				st.near_car = nc; st.in_way0 = side < 0.0
			elif st.in_way0 and side < 0.0: st.clear_gap = NAN               # (in its way again: clear only from the last time on)
			elif st.in_way0 and is_nan(st.clear_gap):
				st.clear_gap = nc.x - nc.hl - me.x - me.hl
				st.clear_t = float(st.clear_gap) / maxf(me.vx - nc.vx, 1.0)
		if marked.size() == 2 and marked[0] != null and marked[1] != null:
			var a: TrafficCar = marked[0]; var b: TrafficCar = marked[1]
			if st.t_a < 0 and me.x > a.x: st.t_a = st.ticks; st.d_a = me.d - a.d
			if st.t_b < 0 and me.x > b.x: st.t_b = st.ticks; st.d_b = me.d - b.d; st.v_gap = car.v_long
		if finish:
			if st.line_tick < 0 and ai.crossed: st.line_tick = st.ticks
			if ai.finished and is_nan(st.park_lat):
				st.park_lat = road.lateral(car.segment, car.pos)
				var nd := road.node(car.segment)
				var hw := AiTactics._half(car, road).x
				st.park_clear = (st.park_lat - hw - road.verge_r[nd]) if st.park_lat > 0.0 else (-road.verge_l[nd] - (st.park_lat + hw))
			if st.line_tick > 0 and st.ticks - st.line_tick > int(FIN_SECS * CarModel.TICK): st.done = true; break
		elif car.segment >= end: st.done = true; break
	if st.t_a > 0 and st.t_b > 0:
		st.between = absi(st.t_a - st.t_b) <= int(GAP_T * CarModel.TICK) and signf(st.d_a) != signf(st.d_b)
	st.past = cn.past_line; st.wrecks = tr.stats.wrecks; st.stops = tr.stats.stops
	st.recoveries = ai.recoveries
	st.probe = p; st.cn = cn
	st.cs = tr.cs.duplicate(); st.at = at
	tr.free()
	return st

## A scene: `place` per start (Callable(tr, x, ai, shift, the run alone) -> marked cars), the run alone as the reference.
func _scene(name: String, what: String, node: int, end: int, place: Callable, opt := {}) -> bool:
	if one_scene != "" and one_scene != name: return true
	var want_gap: bool = opt.get("gap", false); var finish: bool = opt.get("finish", false)
	var l_med: float = opt.get("med", LOSS_MED); var l_max: float = opt.get("max", LOSS_MAX)
	var no_brake: bool = opt.get("no_brake", true)
	var l_brake: int = opt.get("brake", BRAKE_TICKS)
	var risk: bool = opt.get("risk", false)                  # a gap taken flat out: contacts are reported, not judged
	var early_only: bool = opt.get("early", false)           # B2a: only the starts that see the car early are judged
	var blind_n := 0; var blind_hits := 0; var vgap := PackedFloat32Array()
	var report: bool = opt.get("report", false)              # a baseline: printed, not judged
	var contact_only: bool = opt.get("contact_only", false)  # judged by hard contacts alone (impulse >= HARD_J; light touches,
	                                                         # time lost, brake and shoulder ticks reported; owner 2026-12-13)
	var alone := _run(node, end, Callable(), 60.0, finish)
	var t_alone: float = (alone.line_tick if finish else alone.ticks) / CarModel.TICK
	var sum := Probe.new()
	var loss := PackedFloat32Array(); var hit_starts := 0; var contacts := 0; var jmax := 0.0; var crashes := 0; var rec := 0
	var gaps := 0; var n := 0; var vshare := PackedFloat32Array(); var not_done := 0; var past := 0; var park := PackedFloat32Array()
	var wrecks := 0; var seen := PackedFloat32Array(); var shoulder := 0; var braked := 0; var stops := 0
	var rows: Array = []
	for k in STARTS.size():
		if one_start >= 0 and k != one_start: continue
		var sh: float = STARTS[k]
		var st := _run(node, end, func(tr: Traffic, x: float, ai: AiDriver) -> Array: return place.call(tr, x, ai, sh, alone), 90.0, finish)
		if early_only and float(st.seen) < EARLY_SIGHT:
			blind_n += 1
			if st.contacts > 0: blind_hits += 1
			rows.append("      start %d (+%2.0f m): first seen at %.0f m (blind, not judged in B2a): contacts %d (impulse max %.1f), v min %.1f m/s" % [k, sh, st.seen, st.contacts, st.jmax, st.vmin])
			continue
		n += 1
		var t: float = (st.line_tick if finish else st.ticks) / CarModel.TICK
		if not st.done or (finish and st.line_tick < 0): not_done += 1; t = INF
		loss.append(t - t_alone)
		contacts += st.contacts; jmax = maxf(jmax, st.jmax); crashes += st.crashes; rec += st.recoveries
		if st.contacts > 0: hit_starts += 1
		var share: float = st.vmin / maxf(alone.vmin, 1.0)
		vshare.append(share)
		var gap: bool = st.between
		if gap: gaps += 1
		vgap.append(share)
		past += st.past; wrecks += st.wrecks; shoulder += st.shoulder; stops += st.stops
		braked = maxi(braked, int(st.brake) - int(alone.brake))
		if not is_nan(st.park_clear): park.append(st.park_clear)
		if st.seen < INF: seen.append(st.seen)
		sum.add(st.probe)
		rows.append("      start %d (+%2.0f m): %s, lost %+.2f s, contacts %d (impulse max %.1f), v min %.1f m/s (%.0f %% of alone), brake ticks %d (alone %d)%s%s%s" % [k, sh,
			"done" if st.done else "NOT done", t - t_alone, st.contacts, st.jmax, st.vmin, 100.0 * share, st.brake, alone.brake,
			(", past the two cars %.2f s apart, %s, at %.1f m/s" % [absi(st.t_a - st.t_b) / CarModel.TICK, "between them" if st.between else "not between", st.v_gap]) if st.t_a > 0 and st.t_b > 0 else "",
			(", parked at %+.2f m (side %+.2f m from the tarmac's edge), contacts past the line %d, traffic stops %d" % [st.park_lat, st.park_clear, st.past, st.stops]) if finish else "",
			(", first seen at %.0f m" % st.seen if st.seen < INF else "") + ((", in its way then, clear of it for good from a gap of %.0f m (%.2f s before they meet)" % [st.clear_gap, st.clear_t]) if not is_nan(st.clear_gap) else (", in its way then, never clear before it" if st.in_way0 else ""))])
		if why: (st.cn as Contacts).report(0.0, true)
	var lm := Probe.med(loss); var lx := Probe.med(loss, 0.999)
	var good := rec == 0 and not_done == 0 and lm <= l_med and lx <= l_max
	if not risk: good = good and hit_starts == 0 and crashes == 0
	if want_gap: good = good and Probe.med(vshare, 0.0) >= GAP_V
	if no_brake: good = good and braked <= l_brake
	if finish: good = good and past == 0 and stops == 0 and not park.is_empty() and Probe.med(park, 0.0) >= PARK_CLEAR
	print("%s (%s): %d starts; with contact %d (events %d, impulse max %.1f), crashes %d, recoveries %d, wrecks made %d, not done %d; time lost median %+.2f s, worst %+.2f s (limits %.1f / %.1f s; alone %.2f s); v min %.0f ... %.0f %% of alone; brake ticks more than alone %d at most%s; shoulder ticks %d%s%s%s" % [
		name, what, n, hit_starts, contacts, jmax, crashes, rec, wrecks, not_done, lm, lx, l_med, l_max, t_alone,
		100.0 * Probe.med(vshare, 0.0), 100.0 * Probe.med(vshare, 0.999), braked, (" (limit %d)" % l_brake) if no_brake else "", shoulder,
		(("; between the two marked cars in %d of %d (the others: another gap)" % [gaps, n]) if want_gap else "") + (("; blind starts %d, with contact %d (B2b)" % [blind_n, blind_hits]) if early_only else "") + ("; contacts reported, not judged" if risk else ""),
		("; contacts past the line %d, traffic stopped %d times, parked side to the tarmac's edge %.2f m at least" % [past, stops, Probe.med(park, 0.0)]) if finish and not park.is_empty() else "",
		"  (reported, not judged)" if report else ""])
	if contact_only: good = jmax < HARD_J and crashes == 0 and rec == 0 and not_done == 0
	if report: good = true
	elif not good: print("      FAIL%s" % (" (judged by hard contacts only)" if contact_only else ""))
	for r: String in rows: print(r)
	print("      " + sum.text())
	return good

func _scenes() -> bool:
	road = TrackRoad.load_json("res://tracks/AL1/AL1_road.json")
	if road == null or pbs.is_empty():
		print("SKIP (missing tracks/AL1 or cars/%s.json)" % PLAYER); return false
	var ok := true
	# the AI's speed on the two stretches (for the meeting places): measured alone
	var a11 := _run(NODE_11, END_11, Callable(), 60.0)
	var a12 := _run(NODE_12, END_12, Callable(), 60.0)
	var v11: float = CarModel.POS_SCALE * float(a11.vmin); var v12: float = CarModel.POS_SCALE * float(a12.vmin)
	print("AL1, %s, strength %.2f: 1 + 1 stretch from node %d (%.0f m/s world alone), 1 + 2 stretch from node %d (%.0f m/s)" % [
		PLAYER, AiDriver.STRENGTH_DEFAULT, NODE_11, v11, NODE_12, v12])
	var d_slow := 220.0
	# where the AI reaches the slow car, and the oncoming car's start so that the two meet there
	var t11 := d_slow / (v11 - V_SLOW); var onc11 := (v11 + V_ONC) * t11
	var t12 := d_slow / (v12 - V_SLOW); var onc12 := (v12 + V_ONC) * t12
	ok = _scene("slow", "a car at %.0f m/s in the AI's lane" % V_SLOW, NODE_11, END_11,
		func(tr: Traffic, x: float, _ai: AiDriver, sh: float, _al: Dictionary) -> Array:
			_put(tr, x + d_slow + sh, 1, 1, V_SLOW, "JETTA")
			return [], {}) and ok
	ok = _scene("oncoming", "one oncoming car", NODE_11, END_11,
		func(tr: Traffic, x: float, _ai: AiDriver, sh: float, _al: Dictionary) -> Array:
			_put(tr, x + 420.0 + sh, 0, -1, V_ONC, "WAGON")
			return [], {}) and ok
	ok = _scene("slow+onc", "the slow car and an oncoming car meeting the AI there", NODE_11, END_11,
		func(tr: Traffic, x: float, _ai: AiDriver, sh: float, _al: Dictionary) -> Array:
			var b := _put(tr, x + d_slow, 1, 1, V_SLOW, "JETTA")
			var a := _put(tr, x + onc11 - 36.0 + 2.0 * sh, 0, -1, V_ONC, "WAGON")
			return [a, b], {gap = true, risk = true, max = 0.3}) and ok
	ok = _scene("wreck", "a wreck in the lane of the AI's line", NODE_11, END_11,
		func(tr: Traffic, x: float, ai: AiDriver, sh: float, _al: Dictionary) -> Array:
			var xw := x + 300.0 + sh
			var lane := 1 if ai.line_off[tr._seg_of(xw)] >= 0.0 else 0
			_put(tr, xw, lane, 1 if lane == 1 else -1, 0.0, "SUNBIRD")
			return [], {}) and ok
	ok = _scene("wreck+onc", "a wreck in the AI's lane and an oncoming car meeting the AI there", NODE_11, END_11,
		func(tr: Traffic, x: float, _ai: AiDriver, sh: float, _al: Dictionary) -> Array:
			var b := _put(tr, x + 300.0, 1, 1, 0.0, "SUNBIRD")
			var a := _put(tr, x + 300.0 * (v11 + V_ONC) / v11 - 36.0 + 2.0 * sh, 0, -1, V_ONC, "WAGON")
			return [a, b], {gap = true, risk = true, max = 0.3}) and ok
	ok = _scene("blind", "an oncoming car met in the left-hander of node %d, where the AI's line is in the oncoming lane" % NODE_BLIND, NODE_BLIND - 60, NODE_BLIND + 40,
		func(tr: Traffic, _x: float, _ai: AiDriver, sh: float, al: Dictionary) -> Array:
			var t_meet: float = float(al.at[NODE_BLIND]) / CarModel.TICK
			_put(tr, float(al.cs[NODE_BLIND]) + V_ONC * t_meet - 18.0 + sh, 0, -1, V_ONC, "WAGON")
			return [], {early = true, brake = BRAKE_BLIND}) and ok
	ok = _scene("pair", "two cars side by side in the AI's two lanes, the oncoming lane free", NODE_12, END_12,
		func(tr: Traffic, x: float, _ai: AiDriver, sh: float, _al: Dictionary) -> Array:
			var a := _put(tr, x + d_slow + sh, 1, 1, V_SLOW, "JETTA")
			var b := _put(tr, x + d_slow + sh, 2, 1, V_SLOW, "PROBE")
			return [a, b], {}) and ok
	ok = _scene("pair+onc", "the same, the oncoming lane taken when the AI arrives", NODE_12, END_12,
		func(tr: Traffic, x: float, _ai: AiDriver, sh: float, _al: Dictionary) -> Array:
			var a := _put(tr, x + d_slow + sh, 1, 1, V_SLOW, "JETTA")
			var b := _put(tr, x + d_slow + sh, 2, 1, V_SLOW, "PROBE")
			for k in 3: _put(tr, x + onc12 - 60.0 + 60.0 * k + sh, 0, -1, V_ONC, ["WAGON", "CRX", "BMW"][k])
			return [a, b], {gap = true, risk = true, max = 0.3}) and ok
	ok = _scene("stagger+onc", "the two cars 30 m apart, the oncoming lane taken", NODE_12, END_12,
		func(tr: Traffic, x: float, _ai: AiDriver, sh: float, _al: Dictionary) -> Array:
			var a := _put(tr, x + d_slow + sh, 1, 1, V_SLOW, "JETTA")
			var b := _put(tr, x + d_slow + 30.0 + sh, 2, 1, V_SLOW, "PROBE")
			for k in 3: _put(tr, x + onc12 - 60.0 + 60.0 * k + sh, 0, -1, V_ONC, ["WAGON", "CRX", "BMW"][k])
			return [a, b], {risk = true, max = 0.3}) and ok
	ok = _scene("finish", "the AI parks past the line, traffic of both directions arrives for %.0f s" % FIN_SECS, NODE_FIN, 0,
		func(tr: Traffic, x: float, _ai: AiDriver, sh: float, _al: Dictionary) -> Array:
			for k in 3: _put(tr, x - 60.0 - 150.0 * k - sh, 1, 1, V_SLOW, ["JETTA", "PICKUP", "CRX"][k])
			var xl: float = tr.cs[RaceEnd.finish_segment(road)]
			for k in 4: _put(tr, minf(xl + 420.0 + 150.0 * k + sh, tr.x_max - 5.0), 0, -1, V_ONC, ["WAGON", "BMW", "RODEO", "PROBE"][k])
			return [], {finish = true}) and ok
	# AL2, the S-bends of nodes 1040 ... 1190 (owner's drive of B2a, 2026-12-13: twice into a wreck on the racing line in a
	# right-hander): a wreck standing ON the racing line where the line sweeps across the road into the right-hander's
	# apex (nodes 1075 and 1180). Judged by hard contacts (design 14.11): the AI stays out of the sweep (one-sided bend budget); a light
	# touch (impulse below HARD_J) is accepted (owner, 2026-12-13: at 1180 the path runs at the touching limit).
	var al1 := road
	road = TrackRoad.load_json("res://tracks/AL2/AL2_road.json")
	if road != null:
		for node: int in NODES_TURN_IN:
			ok = _scene("turn-in %d" % node, "AL2: a wreck on the racing line at the turn-in of the right-hander, node %d" % node, node - 70, node + 30,
				func(tr: Traffic, _x: float, ai: AiDriver, sh: float, al: Dictionary) -> Array:
					var c := tr.spawn_at(float(al.cs[node]) - 18.0 + sh, 1, 1, 30.0, "PICKUP", 1.0, 4.0)
					if c != null:
						c.d = clampf(ai.line_off[tr._seg_of(c.x)], -4.0, 4.0); c.tgt_d = c.d; c.v = 0.0; c.vx = 0.0
						tr._place(c, true); tr.make_wreck(c)
					return [], {contact_only = true}) and ok
	road = al1
	return ok

# --- the full field and the flow, measured ---

func _field(t: String, density: float) -> void:
	road = TrackRoad.load_json("res://tracks/%s/%s_road.json" % [t, t])
	if road == null or road.closed or pbs.is_empty():
		print("SKIP field %s (missing, or a circuit)" % t); return
	var player := CarModel.new(); player.load_pbs(pbs); player.set_track(road)
	Opponent.put(player, road, TrackRoad.GRID_PLAYER_SLOT, 8)
	var pai := AiDriver.new(); pai.rubber = false
	pai.setup(player, road, AiDriver.STRENGTH_DEFAULT); pai.start_here(); pai.traffic_on = true
	var ops: Array = []
	var ids: Array = []
	for id: String in ["TSUPRA", "LDIABL", "P911", "CZR1", "F512TR", "DVIPER", "ANSX", "MRX7"]:
		if id != PLAYER: ids.append(id)
	for k in ids.size():
		var o := Opponent.new()
		o.car_id = ids[k]; o.player = player; o.rubber = true; o.strength = AiDriver.STRENGTH_DEFAULT
		o.slot = Opponent.FIELD_SLOTS[k + 1]; o.racers = 8
		o.car.load_pbs(_pbs(ids[k]))
		o.set_road(road)
		Opponent.grid(o.car, road, 0.5, o.slot, o.racers)
		ops.append(o)
	Opponent.link_field(ops, player)
	var cars: Array = [player]
	for o: Opponent in ops: cars.append(o.car)
	pai.rc.others = cars.slice(1); pai.rc.players = []
	for o: Opponent in ops: pai.rc.peers[o.car] = o.ai.rc
	var col := CarCollision.new()
	var tr := Traffic.new(); tr.draw = false; tr.density = density
	tr.set_road(road); tr.reset_window(player)
	for o: Opponent in ops: o.traffic = tr
	var all_ai: Array = [pai]
	for o: Opponent in ops: all_ai.append(o.ai)
	var race := RaceOrder.new()
	race.setup(road, cars, all_ai)
	var probes: Array = []
	for i in 8:
		var p := Probe.new(); p.ai = all_ai[i]; p.road = road; p.name = (cars[i] as CarModel).car_name; probes.append(p)
	var cn := Contacts.new(); cn.road = road; cn.tr = tr
	var hold_op: int = Opponent.START_CLOCK / RaceStart.CLOCK_PER_TICK
	var ticks := 0; var limit := 30 * 300
	var fin := PackedFloat32Array(); fin.resize(8); fin.fill(-1.0)
	while ticks < limit:
		for o: Opponent in ops:
			o.prepare()
			o.ai.rc.peers[player] = pai.rc
		for o: Opponent in ops: o.ai.hold = ticks < hold_op
		pai.hold = ticks < 150
		tr.ai_view(pai.rc, cars.slice(1), player.segment)
		pai.tick()
		for o: Opponent in ops: o.ai.tick()
		tr.tick(player, cars)
		col.step(cars + tr.collide_cars(cars))
		tr.after_collisions(col.last_events)
		ticks += 1
		for p: Probe in probes: p.step(p.ai.rc.kinds)
		cn.track()
		for e: Dictionary in col.last_events:
			for i in 8:
				if e.a == cars[i] or e.b == cars[i]:
					(all_ai[i] as AiDriver).contact(e.j_ai)
					if cars.has(e.a) != cars.has(e.b): cn.hit(ticks, e, probes[i], why)
		race.update(maxf(float(ticks + 1 - 150), 0.0) / 30.0)
		var done := true
		for i in 8:
			if fin[i] < 0.0 and race.racers[i].finished(): fin[i] = float(ticks - 150) / 30.0
			if not (all_ai[i] as AiDriver).finished or fin[i] < 0.0: done = false
		if done: break
	var sum := Probe.new()
	var rec := 0
	for p: Probe in probes: sum.add(p); rec += p.ai.recoveries
	var fs := []
	for i in 8: fs.append("%s %s" % [(cars[i] as CarModel).car_name, ("%.1f" % fin[i]) if fin[i] > 0.0 else "none"])
	print("field %s, traffic %.0f / km and direction: %d ticks, finish times (s) %s, recoveries %d, wrecks %d" % [t, density, ticks,
		", ".join(fs), rec, tr.stats.wrecks])
	print("  " + sum.text())
	cn.report(HARD_J, why)
	tr.free()
	for o: Opponent in ops:
		o.ai.rc.peers = {}; o.field = []
		o.free()
	pai.rc.peers = {}
	race.setup(null, [])

func _flow(t: String, density: float, secs: float) -> void:
	road = TrackRoad.load_json("res://tracks/%s/%s_road.json" % [t, t])
	if road == null or road.closed or pbs.is_empty():
		print("SKIP flow %s (missing, or a circuit)" % t); return
	var player := CarModel.new(); player.load_pbs(pbs); player.set_track(road)
	var pai := AiDriver.new(); pai.rubber = false
	pai.setup(player, road, AiDriver.STRENGTH_DEFAULT); pai.start_here(); pai.traffic_on = true
	var tr := Traffic.new(); tr.draw = false; tr.density = density
	tr.set_road(road); tr.reset_window(player)
	var col := CarCollision.new()
	var p := Probe.new(); p.ai = pai; p.road = road; p.name = PLAYER; p.trace = trace
	var cn := Contacts.new(); cn.road = road; cn.tr = tr
	var ticks := 0; var limit := int(secs * CarModel.TICK)
	while ticks < limit:
		pai.hold = ticks < 150
		tr.ai_view(pai.rc, [], player.segment)
		pai.tick()
		tr.tick(player, [player])
		col.step([player] + tr.collide_cars([player]))
		tr.after_collisions(col.last_events)
		ticks += 1
		p.step(pai.rc.kinds)
		cn.track()
		for e: Dictionary in col.last_events:
			if e.a == player or e.b == player:
				pai.contact(e.j_ai); cn.hit(ticks, e, p, why)
		if player.segment >= pai.stop_node - 40: break
	print("flow %s, traffic %.0f / km and direction: %.0f s, the AI at node %d, recoveries %d, wrecks %d" % [t, density,
		ticks / CarModel.TICK, player.segment, pai.recoveries, tr.stats.wrecks])
	print("  " + p.text())
	cn.report(HARD_J, why)
	tr.free()
