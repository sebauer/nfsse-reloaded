extends SceneTree
# Headless check of a single race with the full field (8 racers: the player's car and the 7 other cars as AI opponents,
# opponent.gd / ai_driver.gd / ai_tactics.gd / car_collision.gd, in main.gd's lockstep order: every car's tick, then
# the collisions of every pair, each AI's contact() from its events).
# 1. Grid: on AL1, CY1, TR1, TR3 (those exported) every car's place against the EXE's single race table (toolkit
#    docs/EXE.md "Start grid": car 0 ... 7 -> slot 7, 6, 2, 3, 4, 5, 1, 0; node 32 - 2 x slot; lateral per slot parity,
#    EXP below, within GRID_TOL; heading along the road; the racers JITTER m further in world z, the player none).
# 2. Race: AL1 and CL1 to the finish and TR1 over LAPS laps (or --track=, --laps=): the player's car (DVIPER) is driven by
#    an AiDriver without rubber band (it sees the field like an AI), the 7 opponents with rubber band against it, strength
#    AiDriver.STRENGTH_DEFAULT. The opponents hold until race clock 310 (155 ticks), the player until the green light
#    (150). The race's standings (race_order.gd) are updated after every tick as in main.gd: laps, finish, race order.
#    PASS: every car finishes (the standings: open road past the finish line; circuit: LAPS laps) within the time limit,
#    no NaN, at most RECOVER_MAX recoveries per car; the race order: places 1 ... 8 unique on every tick, a change of
#    order only between two running cars within JUMP_NODES of progress of each other (a real overtake) or a car
#    finishing, the finished cars in the order of their finish times. Circuits (docs/AI_DRIVER.md "Finish on circuits"): the
#    finished cars pull over and park past the line (node 0) as on open roads; 0 contacts between a car still racing
#    (it laps them) and a finished car; every car at rest at least REST_OFF_MIN m off the node line; printed per car:
#    its lap times and best lap, the lateral at rest and its distance to the racing line there, the contacts racing /
#    finished. Circuits also run once with the player's car LATE_TICKS late and the opponents without rubber band: the 7
#    finish and park while it is a lap down, so it drives its last lap past the parked cars and parks behind them.
#    Open roads, the finish (docs/AI_DRIVER.md "Finish (open roads)"):
#    over the last RUNIN_M m before the line no car below RUNIN_V_MIN (cars past the line are no obstacle), no crash
#    past the line, every car comes to rest (AiDriver.finished) at least REST_OFF_MIN m off the node line (it pulls
#    over to its side); printed per car: the minimum speed of the run-in, the lateral at rest, and the contacts past the
#    line (pairs with a car past it). Printed: finish times, wall ticks, car-car contact ticks and hits per
#    car and in all, crashes, recoveries, the physics + AI + collision time per tick (mean, worst second), the load
#    time of the field (calibration, line, profiles; the caches are cold for the first track).
# --traffic=<n>: road traffic (traffic.gd) of n cars per km and direction on the open roads (--traffic-own= /
#    --traffic-oncoming=: one direction's), around every racer (its own window, docs/TRAFFIC.md): in every racer's
#    racecraft (hard cars), in the collisions; printed: the traffic's numbers, contacts racer / traffic (past the finish
#    line too: printed, not judged, owner 2026-12-13), the cars and windows (mean, max), the traffic's time per tick (mean,
#    mean while the field is spread over two windows or more, worst tick). Contacts and crashes past the line count only
#    between racers then.
#    --trafficseed=<n>: the traffic's seed (default: Traffic's fixed one). Racer / traffic contacts are grouped into
#    episodes (one racer and one traffic car, contacts less than 1 s apart) and printed by what the traffic car was doing
#    at the first contact (oncoming, a wreck, shaken by an earlier hit, passing on the oncoming lane, changing lanes,
#    driving its lane: hit from behind or from the side) with their hardest impulse; "hard" = impulse >= 2, "crash" = car_collision.gd's crash.
# --player-late=<ticks>: the player's car (the AI-driven DVIPER) is held this much longer at the start (it drives
#    behind the field like a slow human; the opponents' rubber band sees it behind). --player-strength=<s>: its strength.
# --plancheck (with traffic): the traffic's published plan (Traffic.plan, read by the racers' AI) against what each car
#    then did, 0.5 / 1 / 2 s later, next to the old prediction (keeps its lane and speed); the race is the same.
# --whynot (with traffic): why a hard traffic episode had no clean line (docs/AI_RACECRAFT_DESIGN.md 14.15). Each AI records
#    every decision with traffic in sight (AiTactics._wn_decide, read only: the race is the same): every candidate's
#    outcome against the traffic in its model run (contact-free; "hit" its path lies in a car coming at it; "late" behind a
#    car it cannot stop short of with full braking from now; "tie" beside one and moving into it; "bad" impossible), the car
#    it fails on, and counterfactuals: the candidate rebuilt without the racers, rolled without that car; when no candidate
#    is clean, the whole decision without the racers and with the blocking car predicted as keeping its lane and speed.
#    Per hard episode a line "whynot ..." (the cause, when the last clean candidate disappeared, when the AI committed to
#    its side of the car, the candidates then, the racers within 30 m) and "wn-dec" lines per decision from then to the
#    contact; per race a summary "whynot summary".
# --track-err=<prefix>: the tracking error of every AI car on every tick (docs/AI_RACECRAFT_DESIGN.md 14.16; read only:
#    the race is the same). Writes <prefix>_<T>_s<seed>_l<late>_tick.csv (per tick and car: the car against its reference
#    in three frames, the reference's parts and its demand ahead, the steering, the car's state, contacts, the nearest
#    traffic car) and ..._dec.csv (per decision: the taken candidate's model run, xs / ds per step, against where the car
#    really was 0 ... 1.6 s later); verify/track_err.py reads them. Prints one line per race.
#   Godot --headless --path . -s res://verify/full_field.gd -- [--check] [--track=<T>] [--laps=<n>] [--traffic=<n>]
#   [--traffic-own=<n>] [--traffic-oncoming=<n>] [--trafficseed=<n>] [--player-late=<ticks>] [--player-strength=<s>] [--plancheck] [--whynot]
#   [--track-err=<prefix>]
# A missing track or car prints "SKIP ... (missing ...)" and counts as a FAIL (the grid part lists missing tracks only).
const JITTER := 0.5                # m: the racers' random forward place, fixed for the check
const GRID_TOL := 0.05             # m
const RECOVER_MAX := 2             # recoveries (AiDriver.recover) per car at most
const PLAYER := "DVIPER"
const HOLD_PLAYER := 150           # ticks: the green light (race clock 300)
const RUNIN_M := 300.0             # m before the finish line checked for a held-up car ...
const RUNIN_V_MIN := 30.0          # ... no car slower than this there (m/s)
const REST_OFF_MIN := 2.0          # m: a finished car stands at least this far off the node line (the middle)
const LAPS := 2                    # circuits: laps of the race (RaceOrder.LAPS_DEFAULT; --laps=)
const JUMP_NODES := 2.0            # race order: two running cars swap places only within this progress of each other
const LATE_TICKS := 1500           # circuits, second run: the player's car starts this much later (50 s, more than a lap)
var laps := LAPS
var traffic := 0.0
var traffic_onc := -1.0            # --traffic-oncoming= (< 0: as --traffic)
var traffic_seed := -1             # --trafficseed= (< 0: Traffic's default)
var player_late := 0               # --player-late=<ticks>
var player_strength := AiDriver.STRENGTH_DEFAULT   # --player-strength=
var trace_contacts := OS.get_cmdline_user_args().has("--contacts")
var plan_check := OS.get_cmdline_user_args().has("--plancheck")
var whynot := AiTactics.whynot     # --whynot
const WN_WINDOW := 150             # --whynot: ticks before the contact searched (5 s)
var track_err := ""                # --track-err=<prefix>
const TE_STEPS := 8                # --track-err: model steps (STEP_T each) a decision's run is compared with the real car
const PLAN_EVERY := 10             # --plancheck: ticks between samples
const PLAN_NEAR := 300.0           # m: traffic cars this close to a racer (along the road) are sampled
const PLAN_AT := [15, 30, 60]      # ticks after the sample: 0.5, 1, 2 s
# EXE.md "Start grid", single race: lateral of [even, odd] slots from the node line (m, + = right): w = lane width;
# even -w/2, odd +w/2; TR3 (2 left lanes, 1 right) even slots -w more; CY (node 0 without left lanes) +w
const EXP := {"AL1": [-2.5, 2.5], "CY1": [2.5, 7.5], "TR1": [-4.5, 4.5], "TR3": [-7.5, 2.5]}

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var tracks: Array = ["AL1", "CL1", "TR1"]
	for a in args:
		if a.begins_with("--track="): tracks = [a.substr(8)]
		if a.begins_with("--laps="): laps = clampi(int(a.substr(7)), 1, RaceOrder.LAPS_MAX)
		if a.begins_with("--traffic="): traffic = float(a.substr(10))
		if a.begins_with("--traffic-own="): traffic = float(a.substr(14))
		if a.begins_with("--traffic-oncoming="): traffic_onc = float(a.substr(19))
		if a.begins_with("--trafficseed="): traffic_seed = int(a.substr(14))
		if a.begins_with("--player-late="): player_late = int(a.substr(14))
		if a.begins_with("--player-strength="): player_strength = float(a.substr(18))
		if a.begins_with("--track-err="): track_err = a.substr(12)
	var t_all := Time.get_ticks_msec()
	var ok := _grid()
	for t in tracks:
		ok = _race(t) and ok
		if t.begins_with("TR"): ok = _race(t, true) and ok     # circuits: a car a lap down passes the parked ones
	print("runtime %.1f s" % ((Time.get_ticks_msec() - t_all) / 1000.0))
	if args.has("--check"):
		print("full_field: %s (expect the EXE's single race grid within %.2f m; every car finishes, no NaN, <= %d recoveries per car; race order consistent; circuits: no contact racing / finished)" % [
			"PASS" if ok else "FAIL", GRID_TOL, RECOVER_MAX])
		quit(0 if ok else 1)
		return
	quit()

## The racer's and the traffic car's state at an episode's first contact (after the tick): the racer off its reference,
## its plan, whether it saw the car and for how long, the car as the AI predicted it (lateral) against where it is.
static func _ep_info(ai: AiDriver, q: TrafficCar, road: TrackRoad) -> String:
	var rc := ai.rc; var c := ai.car
	var f := ai.car_f()
	var lat := road.lateral(c.segment, c.pos)
	var seen := "unseen"
	for o: Dictionary in rc.obs:
		if o.car == q.shell: seen = "seen age %d enc %s" % [rc._ticks - int(o.seen), str(o.get("enc", false))]
	return "racer lat %+.2f ref %+.2f off %+.2f run %s why %s hitstop %s held %s cap %s | %s; traffic d %+.2f vd %+.2f v %.1f acc %+.1f lane %d>%d off %+.2f brake %s lead %s" % [
		lat, ai.ref_lateral_at(f), lat - ai.ref_lateral_at(f), rc.cand_run, rc.why.replace(" ", "_"), rc._hit_stop,
		rc._held_hard.has(q.shell), ("%.1f" % rc.cap) if rc.cap < INF else "-", seen, q.d, q.vd, q.v, q.acc, q.lane, q.lane_to,
		q.offset, q.brake, ("racer" if q.lead.racer else "traffic") if q.lead != null else "-"]

## How long the racer's AI had the traffic car in sight before the contact (from the start of its last sighting).
static func _sight_of(sight: Dictionary, i: int, serial: int, now: int) -> String:
	var sk := "%d|%d" % [i, serial]
	if not sight.has(sk): return "; in sight: never"
	var sv: Vector2i = sight[sk]
	return "; in sight %.1f s (last %.1f s ago)" % [(now - sv.x) / 30.0, (now - sv.y) / 30.0]

## What a traffic car was doing when a racer touched it (the episode's kind).
static func _ep_cat(q: TrafficCar, rc: CarModel, road: TrackRoad) -> String:
	if q.state == TrafficCar.State.WRECK: return "wreck"
	if q.shaken_t > 0.0: return "shaken"
	if q.state == TrafficCar.State.PASS: return "passing"
	if q.dir < 0: return "oncoming"
	if q.lane_to >= 0: return "lanechange"
	# its own lane, the racer's direction: from behind (the racer's centre behind its rear half) or from the side
	var h := road.heading[road.node(q.shell.segment)]
	var fwd := Vector2(sin(h), cos(h))
	var dx := (CarCollision._pos(rc) - CarCollision._pos(q.shell)).dot(fwd)
	return "own_behind" if dx < -q.hl else "own_side"

static func _pbs(id: String) -> Dictionary:
	var p := GamePaths.car_json(id)
	if not FileAccess.file_exists(p): return {}
	return JSON.parse_string(FileAccess.get_file_as_string(p))

static func _field_ids() -> Array:
	var out: Array = []
	for id: String in ["TSUPRA", "LDIABL", "P911", "CZR1", "F512TR", "DVIPER", "ANSX", "MRX7"]:   # main.gd FIELD_CARS
		if id != PLAYER: out.append(id)
	return out

## Every car's grid place on the exported tracks of EXP.
func _grid() -> bool:
	var pbs := _pbs(PLAYER)
	if pbs.is_empty():
		print("SKIP grid (missing gamedata/cars/%s.json)" % PLAYER); return false
	var ok := true; var missing := []; var n_rows := 0
	for t: String in EXP:
		var road := TrackRoad.load_json(GamePaths.road_json(t))
		if road == null: missing.append(t); continue
		var cells := []
		var good_t := true
		for k in 8:
			var g: int = Opponent.FIELD_SLOTS[k]
			var c := CarModel.new(); c.load_pbs(pbs); c.set_track(road)
			var jit := 0.0
			if k == 0: Opponent.put(c, road, g, 8)                       # the player (main.gd _player_grid)
			else: Opponent.grid(c, road, JITTER, g, 8); jit = JITTER
			var n := 32 - 2 * g
			var want_lat: float = EXP[t][g % 2]
			var want: Vector2 = road.start(n, want_lat).pos + Vector2(0.0, jit)
			var lat := road.lateral(n, c.pos - Vector2(0.0, jit))
			var good := absi(c.segment - n) <= 1 and c.pos.distance_to(want) <= GRID_TOL \
				and absf(wrapf(c.heading - road.heading[road.node(n)], -PI, PI)) < 1e-4
			good_t = good_t and good
			cells.append("%d:s%d n%d %+.2f%s" % [k, g, n, lat, "" if good else "(FAIL, EXE %+.1f, %.2f m off)" % [want_lat, c.pos.distance_to(want)]])
		# the -w rule for even slots reads node 20 in the doc, node n in the code: the lanes over the grid's nodes
		var lanes := {}
		for n in range(18, 33, 2): lanes["%d/%d" % [road.lanes_l[road.node(n)], road.lanes_r[road.node(n)]]] = true
		print("grid %s (car:slot node lateral; lanes l/r on nodes 18..32: %s): %s" % [t, ", ".join(lanes.keys()), "  ".join(cells)])
		ok = ok and good_t; n_rows += 1
	if not missing.is_empty(): print("SKIP grid %s (missing gamedata/tracks/<T>/<T>_road.json)" % ", ".join(missing))
	return ok and n_rows > 0

func _race(t: String, late := false) -> bool:
	var road := TrackRoad.load_json(GamePaths.road_json(t))
	if road == null:
		print("SKIP race %s (missing gamedata/tracks/%s/%s_road.json)" % [t, t, t]); return false
	var ppbs := _pbs(PLAYER)
	if ppbs.is_empty():
		print("SKIP race %s (missing gamedata/cars/%s.json)" % [t, PLAYER]); return false
	var t_load := Time.get_ticks_usec()
	var player := CarModel.new(); player.load_pbs(ppbs); player.set_track(road)
	Opponent.put(player, road, TrackRoad.GRID_PLAYER_SLOT, 8)
	var pai := AiDriver.new(); pai.rubber = false
	pai.setup(player, road, player_strength); pai.start_here()
	var ops: Array = []
	var ids := _field_ids()
	for k in ids.size():
		var pbs := _pbs(ids[k])
		if pbs.is_empty():
			print("SKIP race %s (missing gamedata/cars/%s.json)" % [t, ids[k]]); return false
		var o := Opponent.new()
		o.car_id = ids[k]; o.player = player; o.rubber = not late; o.strength = AiDriver.STRENGTH_DEFAULT
		o.slot = Opponent.FIELD_SLOTS[k + 1]; o.racers = 8
		o.car.load_pbs(pbs)
		o.set_road(road)                                        # calibration, line, profiles; on the grid
		Opponent.grid(o.car, road, JITTER, o.slot, o.racers)   # the fixed jitter (set_road drew a random one)
		ops.append(o)
	var load_ms := (Time.get_ticks_usec() - t_load) / 1000.0
	Opponent.link_field(ops, player)
	# the player's car races like an AI: it sees the field and the opponents' plans
	var cars: Array = [player]
	for o: Opponent in ops: cars.append(o.car)
	pai.rc.others = cars.slice(1); pai.rc.players = []
	for o: Opponent in ops: pai.rc.peers[o.car] = o.ai.rc
	var col := CarCollision.new()
	var tr: Traffic = null
	if (traffic > 0.0 or traffic_onc > 0.0) and not road.closed:
		tr = Traffic.new(); tr.draw = false
		tr.density_own = traffic; tr.density_onc = traffic_onc if traffic_onc >= 0.0 else traffic
		if traffic_seed >= 0: tr.seed_ = traffic_seed
		tr.set_road(road); tr.reset_window(player, true, cars)
		for o: Opponent in ops: o.traffic = tr
		pai.traffic_on = true
	var traffic_hits := 0; var traffic_crashes := 0; var traffic_past := 0
	var rr_last := PackedInt32Array(); rr_last.resize(8); rr_last.fill(-100000)   # --whynot: per racer its last contact with a racer
	var te := {}                                              # --track-err: its state (files, per car the last contacts, decisions)
	if track_err != "": te = _te_open(t, late)
	var tr_usec := 0; var tr_max := 0; var tr_spread_usec := 0; var tr_spread_ticks := 0; var tr_cars := 0; var tr_cars_max := 0
	var tr_win := 0; var tr_win_max := 0
	var tpast := PackedInt32Array(); tpast.resize(8)          # per racer: contacts with traffic past the finish line
	var rec_prev := PackedInt32Array(); rec_prev.resize(8)    # per racer: its recoveries before this tick
	var order_rec := 0                                        # order swaps explained by a recovery (with traffic)
	var all_ai: Array = [pai]
	for o: Opponent in ops: all_ai.append(o.ai)
	var n := 8
	# the race's standings as main.gd keeps them (every car's driver gets them: circuits finish after `laps`)
	var race := RaceOrder.new(); race.laps = laps
	race.setup(road, cars, all_ai)
	var order_bad := 0; var order_swaps := 0; var dup_ticks := 0
	var prev_place := PackedInt32Array(); prev_place.resize(n)
	var prev_prog := PackedFloat64Array(); prev_prog.resize(n)
	var prev_fin := PackedByteArray(); prev_fin.resize(n)
	for i in n: prev_place[i] = race.racers[i].place; prev_prog[i] = race.racers[i].progress
	var lap_contacts := 0; var lap_crashes := 0; var fin_contacts := 0
	var rest_line := PackedFloat32Array(); rest_line.resize(n); rest_line.fill(NAN)
	var walls := PackedInt32Array(); walls.resize(n)
	var hits := PackedInt32Array(); hits.resize(n)
	var fin := PackedFloat32Array(); fin.resize(n); fin.fill(-1.0)
	var hold_op: int = Opponent.START_CLOCK / RaceStart.CLOCK_PER_TICK
	var limit := 30 * (300 if not road.closed else 60 + 90 * laps) + (LATE_TICKS if late else 0) + player_late
	var episodes := {}                                         # "racer|traffic serial" -> episode (racer / traffic contacts)
	var sight := {}                                            # "racer index|traffic serial" -> Vector2i(first tick in sight, last)
	var ep_list: Array = []
	var nan := false; var nan_car := -1
	var tick_sum := 0; var sec_usec := 0; var sec_max := 0; var ticks := 0
	var contact_ticks := 0
	# the run-in: from the node RUNIN_M m before the finish line (finish segment = stop_node - 1) to the line
	var fseg := pai.stop_node - 1
	var runin0 := fseg
	if not road.closed:
		var dsum := 0.0
		while runin0 > 1 and dsum < RUNIN_M:
			var a := road.pos[runin0 - 1]; var b := road.pos[runin0]
			dsum += Vector2(a.x, a.z).distance_to(Vector2(b.x, b.z)); runin0 -= 1
	var vmin := PackedFloat32Array(); vmin.resize(n); vmin.fill(INF)
	var past_contacts := 0; var past_crashes := 0
	var rest_lat := PackedFloat32Array(); rest_lat.resize(n); rest_lat.fill(NAN)
	while ticks < limit:
		for o: Opponent in ops:
			o.prepare()
			o.ai.rc.peers[player] = pai.rc               # the player's car is an AI here: its finish side as the others'
		for o: Opponent in ops: o.ai.hold = ticks < hold_op
		pai.hold = ticks < HOLD_PLAYER + (LATE_TICKS if late else 0) + player_late
		if tr != null: tr.ai_view(pai.rc, cars.slice(1), player.segment)
		AiTactics.wn_now = ticks
		if not te.is_empty(): _te_pre(te, all_ai, cars, road, ticks)
		var t0 := Time.get_ticks_usec()
		pai.tick()
		for o: Opponent in ops: o.ai.tick()
		if not te.is_empty(): t0 += _te_post(te, all_ai, cars, road, ticks)
		if tr != null:
			# per racer and traffic car: since when it is in sight (seen by the racer's AI without a pause of a second)
			var by_shell := {}
			for q: TrafficCar in tr.cars: by_shell[q.shell] = q
			for i in n:
				var rc_: AiTactics = (all_ai[i] as AiDriver).rc
				for ob: Dictionary in rc_.obs:
					if int(ob.kind) != AiTactics.Kind.TRAFFIC or int(ob.seen) != rc_._ticks: continue
					var tq: TrafficCar = by_shell.get(ob.car)
					if tq == null: continue
					var sk := "%d|%d" % [i, tq.serial]
					var sv: Vector2i = sight.get(sk, Vector2i(ticks, ticks))
					if ticks - sv.y > 30: sv.x = ticks
					sv.y = ticks; sight[sk] = sv
			var t1 := Time.get_ticks_usec()
			tr.tick(player, cars)
			var du := Time.get_ticks_usec() - t1
			var nw: int = tr._spans(tr._racers).size()
			tr_usec += du; tr_max = maxi(tr_max, du); tr_cars += tr.cars.size(); tr_cars_max = maxi(tr_cars_max, tr.cars.size())
			tr_win += nw; tr_win_max = maxi(tr_win_max, nw)
			if nw >= 2: tr_spread_usec += du; tr_spread_ticks += 1
			col.step(cars + tr.collide_cars(cars))
			var pre_cat := {}                                     # traffic shell -> what it was doing before this tick's hits
			for e: Dictionary in col.last_events:
				if cars.has(e.a) == cars.has(e.b): continue
				var rc0: CarModel = e.a if cars.has(e.a) else e.b
				var ts0: CarModel = e.b if rc0 == e.a else e.a
				for q: TrafficCar in tr.cars:
					if q.shell == ts0: pre_cat[ts0] = _ep_cat(q, rc0, road)
			tr.after_collisions(col.last_events)
			if plan_check: _plan_sample(tr, ticks)
			for e: Dictionary in col.last_events:
				if cars.has(e.a) != cars.has(e.b):
					traffic_hits += 1
					var rcar: CarModel = e.a if cars.has(e.a) else e.b
					if rcar.segment >= pai.stop_node: traffic_past += 1; tpast[cars.find(rcar)] += 1
					if e.crash: traffic_crashes += 1
					var tcar: CarModel = e.b if rcar == e.a else e.a
					var tc_: TrafficCar = null
					for q: TrafficCar in tr.cars:
						if q.shell == tcar: tc_ = q; break
					if tc_ != null:
						var key := "%s|%d" % [rcar.car_name, tc_.serial]
						var ep: Dictionary = episodes.get(key, {})
						if ep.is_empty() or ticks - int(ep.last) > 30:
							ep = {racer = rcar.car_name, t0 = ticks, last = ticks, j = 0.0, crash = false, seg = rcar.segment,
								cat = pre_cat.get(tcar, _ep_cat(tc_, rcar, road)), past = rcar.segment >= pai.stop_node, v = rcar.v_long,
								info = _ep_info(all_ai[cars.find(rcar)], tc_, road) + _sight_of(sight, cars.find(rcar), tc_.serial, ticks)}
							if whynot:
								var ri := cars.find(rcar)
								ep.wn = _wn_episode(all_ai[ri], tc_, ticks, cars, ri, sight, rr_last[ri])
							episodes[key] = ep; ep_list.append(ep)
						ep.last = ticks; ep.j = maxf(float(ep.j), float(e.j)); ep.crash = bool(ep.crash) or bool(e.crash)
					if trace_contacts and (traffic_hits <= 60 or (e.j > 2.0 and traffic_hits <= 2000)):
						var rc: CarModel = e.a if cars.has(e.a) else e.b
						var ts: CarModel = e.b if rc == e.a else e.a
						var ai2: AiDriver = all_ai[cars.find(rc)]
						for tc: TrafficCar in tr.cars:
							if tc.shell == ts:
								print("    contact tick %d j %.2f %s seg %d v %.1f lat %+.2f fin %d plan %s why %s | traffic %s dir %+d state %d x-seg %d d %+.2f v %.1f stand %.1f" % [
									ticks, e.j, rc.car_name, rc.segment, rc.v_long, road.lateral(rc.segment, rc.pos), ai2.fin_side,
									ai2.rc.cand_run, ai2.rc.why, tc.model, tc.dir, tc.state, tc.seg, tc.d, tc.v, tc.stand_t])
		else:
			col.step(cars)
		for e: Dictionary in col.last_events:
			for i in n:
				if e.a == cars[i] or e.b == cars[i]:
					(all_ai[i] as AiDriver).contact(e.j_ai); hits[i] += 1
					if not te.is_empty():
						var oth: CarModel = e.b if e.a == cars[i] else e.a
						if cars.has(oth): te.lcr[i] = ticks
						else: te.lct[i] = ticks
						te.lj[i] = maxf(float(e.j), float(te.lj[i])) if int(te.ljt[i]) == ticks else float(e.j)
						te.ljt[i] = ticks
					if whynot and cars.has(e.a) and cars.has(e.b): rr_last[i] = ticks
		race.update(maxf(float(ticks + 1 - HOLD_PLAYER), 0.0) / 30.0)
		var dt := Time.get_ticks_usec() - t0
		tick_sum += dt; sec_usec += dt
		ticks += 1
		# the race order: unique places; swaps only between close running cars or at a finish
		var seen := {}
		for i in n: seen[race.racers[i].place] = true
		if seen.size() != n or not seen.has(1) or not seen.has(n): dup_ticks += 1
		for i in n:
			var a: RaceOrder.Racer = race.racers[i]
			for j in n:
				var b: RaceOrder.Racer = race.racers[j]
				if i == j or not (prev_place[i] > prev_place[j] and a.place < b.place): continue
				order_swaps += 1
				var real := (not a.finished() and not b.finished() and absf(prev_prog[i] - prev_prog[j]) < JUMP_NODES) \
					or (a.finished() and prev_fin[i] == 0 and not b.finished())
				# with traffic: a recovery (put on the line ahead of its furthest point, further when the place is taken)
				# explains a jump; printed, not judged (crashes in traffic are printed, not judged)
				if not real and tr != null and ((all_ai[i] as AiDriver).recoveries != rec_prev[i] or (all_ai[j] as AiDriver).recoveries != rec_prev[j]):
					order_rec += 1; real = true
				if not real:
					order_bad += 1
					if order_bad <= 5: print("  order jump tick %d: %s %d -> %d over %s %d -> %d (progress %.2f / %.2f, finished %s / %s)" % [
						ticks, a.id, prev_place[i], a.place, b.id, prev_place[j], b.place, prev_prog[i], prev_prog[j], a.finished(), b.finished()])
		for i in n:
			prev_place[i] = race.racers[i].place; prev_prog[i] = race.racers[i].progress
			prev_fin[i] = 1 if race.racers[i].finished() else 0
			rec_prev[i] = (all_ai[i] as AiDriver).recoveries
		# circuits: contacts between a car still racing and a finished one (it laps the parked cars)
		if road.closed:
			for e: Dictionary in col.last_events:
				var fa := race.finished(e.a); var fb := race.finished(e.b)
				if fa != fb:
					lap_contacts += 1
					if e.crash: lap_crashes += 1
					if lap_contacts <= 5: print("  racing / finished contact tick %d: %s (finished %s) and %s (finished %s), impulse %.1f" % [
						ticks, (e.a as CarModel).car_name, fa, (e.b as CarModel).car_name, fb, e.j])
				elif fa and fb: fin_contacts += 1
		if ticks % 30 == 0: sec_max = maxi(sec_max, sec_usec); sec_usec = 0
		if not col.last_events.is_empty(): contact_ticks += 1
		if not road.closed:
			for e: Dictionary in col.last_events:
				if tr != null and not (cars.has(e.a) and cars.has(e.b)): continue     # (traffic: printed below, not judged)
				if (e.a as CarModel).segment >= pai.stop_node or (e.b as CarModel).segment >= pai.stop_node:
					past_contacts += 1
					if e.crash: past_crashes += 1
		var done := true
		for i in n:
			var c: CarModel = cars[i]; var ai: AiDriver = all_ai[i]
			if c.wall_side != 0: walls[i] += 1
			if is_nan(c.pos.x) or is_nan(c.v_long) or is_nan(c.heading): nan = true; nan_car = i
			var hold := HOLD_PLAYER if i == 0 else hold_op
			if fin[i] < 0.0 and race.racers[i].finished():
				fin[i] = float(ticks - hold) / 30.0
			if not road.closed:
				if c.segment >= runin0 and c.segment <= fseg and not ai.crossed: vmin[i] = minf(vmin[i], c.v_long)
			if ai.finished and is_nan(rest_lat[i]):
				rest_lat[i] = road.lateral(c.segment, c.pos)
				var nd := road.node(c.segment)
				rest_line[i] = absf(rest_lat[i] - ai.line_off[nd])
			if not ai.finished: done = false
			if fin[i] < 0.0: done = false
		if nan or done: break
	var ok := not nan
	var dec_usec := 0; var decs := 0
	for ai: AiDriver in all_ai: dec_usec += ai.rc.decide_sum_usec; decs += ai.rc.decisions
	print("  of it the tactics' decisions: %.3f ms per tick (%d decisions, %.2f per tick, %.0f us each)" % [
		dec_usec / 1000.0 / maxi(ticks, 1), decs, float(decs) / maxi(ticks, 1), float(dec_usec) / maxi(decs, 1)])
	var rows := []
	for i in n:
		var ai: AiDriver = all_ai[i]; var c: CarModel = cars[i]
		var good := fin[i] > 0.0 and ai.recoveries <= RECOVER_MAX
		var fin_t := ""
		var re: RaceOrder.Racer = race.racers[i]
		if not road.closed:
			# (with traffic: a car that touched traffic past the line may rest where it was pushed: printed, not judged)
			var rest_ok := absf(rest_lat[i]) >= REST_OFF_MIN or tpast[i] > 0
			good = good and vmin[i] >= RUNIN_V_MIN and rest_ok
			fin_t = "  run-in min %5.1f m/s  at rest %+5.2f m (side %+d)%s" % [vmin[i], rest_lat[i], ai.fin_side,
				"" if tpast[i] == 0 else " (traffic contacts past the line %d)" % tpast[i]]
		else:
			good = good and absf(rest_lat[i]) >= REST_OFF_MIN
			var lt := []
			for k in range(1, re.splits.size() + 1): lt.append(RaceOrder.time_text(re.lap_time(k)))
			fin_t = "  laps %s best %s  at rest node %d %+5.2f m, %.1f m off the racing line (side %+d)" % [", ".join(lt),
				RaceOrder.time_text(re.best_lap()), (all_ai[i] as AiDriver).car.segment, rest_lat[i], rest_line[i], ai.fin_side]
		fin_t = "  place %d (race time %s)%s" % [re.place, RaceOrder.time_text(re.finish), fin_t]
		ok = ok and good
		rows.append("  %-7s slot %d  %s  walls %4d  contact hits %3d  recoveries %d  passes %d%s%s" % [
			c.car_name, Opponent.FIELD_SLOTS[i], ("finish %6.1f s" % fin[i]) if fin[i] > 0.0 else "no finish     ",
			walls[i], hits[i], ai.recoveries, ai.rc.passes, fin_t, "" if good else "  FAIL"])
	if not road.closed:
		ok = ok and past_crashes == 0
		print("  past the line: contacts %d, crashes %d (run-in from node %d, %.0f m, to the line at %d)%s" % [
			past_contacts, past_crashes, runin0, RUNIN_M, fseg, "" if past_crashes == 0 else "  FAIL"])
	else:
		ok = ok and lap_contacts == 0
		print("  circuit, %d laps: contacts racing / finished %d (crashes %d), finished / finished %d%s" % [laps, lap_contacts,
			lap_crashes, fin_contacts, "" if lap_contacts == 0 else "  FAIL"])
	# the race order: unique places every tick, no jumps, finish order = finish times
	var fin_sorted := true
	for k in range(1, race.order.size()):
		var a: RaceOrder.Racer = race.order[k - 1]; var b: RaceOrder.Racer = race.order[k]
		if b.finished() and (not a.finished() or a.finish > b.finish): fin_sorted = false
	var order_ok := dup_ticks == 0 and order_bad == 0 and fin_sorted
	ok = ok and order_ok
	var fo := []
	for e: RaceOrder.Racer in race.order: fo.append("%d %s %s" % [e.place, e.id, RaceOrder.time_text(e.finish)])
	print("  race order: %d swaps, %d not explained by an overtake or a finish, %d ticks with places not 1 ... %d, finish order by time %s%s%s" % [
		order_swaps, order_bad, dup_ticks, n, fin_sorted, "" if tr == null else " (with traffic: %d explained by a recovery)" % order_rec,
		"" if order_ok else "  FAIL"])
	print("  results: " + ", ".join(fo))
	print("race %s%s: %d ticks, load %.0f ms, physics + AI + collisions %.3f ms per tick (worst second %.3f ms per tick), contact ticks %d, hits %d, crashes %d, max impulse %.1f%s" % [
		t, " (the player's car %d ticks late, no rubber band)" % LATE_TICKS if late else "", ticks, load_ms, tick_sum / 1000.0 / maxi(ticks, 1), sec_max / 1000.0 / 30.0, contact_ticks, col.hits, col.crashes,
		col.max_impulse, ("  NaN (car %d)" % nan_car) if nan else ""])
	for r in rows: print(r)
	if tr != null:
		var s := tr.stats
		print("  traffic %.1f + %.1f per km: cars max %d, spawns %d (in view %d, window fills %d: %d cars), lane changes %d, overtakes %d, passes %d, honks %d, wrecks %d (shaken cars pushed off the road %d, spun %d, pushed on %d), shaken %d; racer / traffic contacts %d (crashes %d)" % [
			tr.density_own, tr.density_onc, s.max_cars, s.spawns, s.spawn_in_view, s.covers, s.cover_fill, s.lane_changes, s.overtakes,
			s.passes, s.horns, s.wrecks, s.wrecks_off, s.wrecks_spun, s.wrecks_pushed, s.shaken, traffic_hits, traffic_crashes])
		print("  traffic load: cars %.1f (max %d) in %.2f windows (max %d); its tick %.3f ms (spread over 2+ windows, %.0f %% of the ticks: %.3f ms; worst %.2f ms)" % [
			float(tr_cars) / maxi(ticks, 1), tr_cars_max, float(tr_win) / maxi(ticks, 1), tr_win_max, tr_usec / 1000.0 / maxi(ticks, 1),
			100.0 * tr_spread_ticks / maxi(ticks, 1), tr_spread_usec / 1000.0 / maxi(tr_spread_ticks, 1), tr_max / 1000.0])
		# B2a (docs/AI_RACECRAFT_DESIGN.md 14.8): parked racers stand off the tarmac; contacts with traffic past the line, the
		# wrecks and crashes on the way are printed, not judged (owner 2026-12-13: a gap is taken flat out; contacts past the
		# finish line are no concern)
		var fsum := 0.0
		for i in n: fsum += fin[i]
		print("  with traffic: racer / traffic contacts past the finish line %d (not judged); mean finish %.1f s" % [traffic_past, fsum / n])
		var cats := {}
		var km := 0.0
		for k in range(1, pai.stop_node): km += Vector2(road.pos[k].x, road.pos[k].z).distance_to(Vector2(road.pos[k - 1].x, road.pos[k - 1].z))
		km /= 1000.0
		var n_hard := 0; var n_crash := 0
		for ep: Dictionary in ep_list:
			if ep.past: continue
			var cs: Array = cats.get(ep.cat, [0, 0, 0])
			cs[0] += 1
			if float(ep.j) >= 2.0: cs[1] += 1; n_hard += 1
			if ep.crash: cs[2] += 1; n_crash += 1
			cats[ep.cat] = cs
		var ct := []
		for k2 in cats: ct.append("%s %d/%d/%d" % [k2, cats[k2][0], cats[k2][1], cats[k2][2]])
		print("  traffic episodes before the line (%.2f km, 8 racers): %d, hard %d, crashes %d; racer / racer crashes %d; by kind (all/hard/crash): %s" % [
			km, ep_list.size(), n_hard, n_crash, col.crashes - n_crash, ", ".join(ct)])
		for ep: Dictionary in ep_list:
			if not ep.past and float(ep.j) >= 2.0:
				print("    episode tick %d %s seg %d v %.1f: %s, impulse %.1f%s | %s" % [ep.t0, ep.racer, ep.seg, ep.v, ep.cat, ep.j, " CRASH" if ep.crash else "", ep.info])
		if whynot: _wn_report(t, ep_list)
		if plan_check: _plan_report()
		tr.free()
	if not te.is_empty(): _te_close(te)
	for o: Opponent in ops:
		o.ai.rc.peers = {}; o.field = []
		o.free()
	pai.rc.peers = {}
	race.setup(null, [])
	return ok

# --- --plancheck: the traffic's published plan (Traffic.plan) against what the car then did ---
# Every PLAN_EVERY ticks (after the collisions, where the racers' AI reads it next tick: the same plan, so the race is
# the same) every driving traffic car within PLAN_NEAR of a racer: its plan, and the old prediction (keeps its lane and
# speed, its lateral speed fading within AiTactics.PRED_LAT_T); PLAN_AT ticks later both against its real place. A car
# hit in between (shaken anew, a wreck) or gone is not compared (counted). Per kind of moment: "head-on" (a racer comes
# at it in its band, within 6 s), "braking" (it brakes harder than 1.5 m/s^2), "other".
var _ps: Array = []                # pending samples
var _pe := {}                      # "kind|ticks" -> [n, sum along, max along, sum across, max across, old ... the same 4]
var _p_skip := 0

func _plan_sample(tr: Traffic, now: int) -> void:
	var keep: Array = []
	for smp: Dictionary in _ps:
		var c: TrafficCar = smp.c
		var dtk := now - int(smp.t)
		if not PLAN_AT.has(dtk):
			if dtk < int(PLAN_AT[PLAN_AT.size() - 1]): keep.append(smp)
			continue
		if c.serial != int(smp.serial) or c.state == TrafficCar.State.WRECK or c.shaken_t > maxf(float(smp.shk) - dtk / 30.0, 0.0) + 0.01 or not tr.cars.has(c):
			_p_skip += 1
		else:
			var u := float(dtk) / 30.0 / AiTactics.STEP_T
			var j := mini(int(floorf(u)), AiTactics.STEPS - 1); var w := u - float(j)
			var px: PackedFloat32Array = smp.px; var pd: PackedFloat32Array = smp.pd
			var ex := absf(lerpf(px[j], px[j + 1], w) - c.x); var ed := absf(lerpf(pd[j], pd[j + 1], w) - c.d)
			var tt := minf(dtk / 30.0, AiTactics.PRED_LAT_T)
			var ox := float(smp.x) + float(smp.vx) * dtk / 30.0
			var odd := float(smp.d) + float(smp.vd) * (tt - tt * tt / (2.0 * AiTactics.PRED_LAT_T))
			var eox := absf(ox - c.x); var eod := absf(odd - c.d)
			for kk in [str(smp.kind), "all"]:
				var key := "%s|%d" % [kk, dtk]
				var e: Array = _pe.get(key, [0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0])
				e[0] += 1; e[1] += ex; e[2] = maxf(e[2], ex); e[3] += ed; e[4] = maxf(e[4], ed)
				e[5] += eox; e[6] = maxf(e[6], eox); e[7] += eod; e[8] = maxf(e[8], eod)
				_pe[key] = e
		if dtk < int(PLAN_AT[PLAN_AT.size() - 1]): keep.append(smp)
	_ps = keep
	if now % PLAN_EVERY != 0: return
	for c: TrafficCar in tr.cars:
		if c.state == TrafficCar.State.WRECK: continue
		var near := false; var kind := "other"
		for p: TrafficCar in tr._racers:
			if absf(p.x - c.x) < PLAN_NEAR: near = true
			var a := (p.x - c.x) * c.dir
			var close := c.v - p.vx * c.dir
			if a > 0.0 and p.vx * c.dir < -1.0 and absf(p.d - c.d) < p.hw + c.hw + Traffic.LAT_MARGIN and a / maxf(close, 0.1) < 6.0: kind = "head-on"
		if not near or not tr.plan(c): continue
		if kind == "other" and c.acc < -1.5: kind = "braking"
		_ps.append({c = c, serial = c.serial, t = now, kind = kind, px = c.plan_x.duplicate(), pd = c.plan_d.duplicate(),
			x = c.x, d = c.d, vx = c.vx, vd = c.vd + c.slide, shk = c.shaken_t})

func _plan_report() -> void:
	print("  plan check (traffic's plan / old prediction keep lane and speed; |error| along, across: mean / max m; %d samples dropped: hit or gone):" % _p_skip)
	for kk in ["all", "head-on", "braking", "other"]:
		var line := "    %-8s" % kk
		for dtk in PLAN_AT:
			var e: Array = _pe.get("%s|%d" % [kk, dtk], [0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0])
			var nn := maxi(int(e[0]), 1)
			line += "  | %.1f s n %d: plan %.2f/%.2f %.2f/%.2f, old %.2f/%.2f %.2f/%.2f" % [dtk / 30.0, e[0], e[1] / nn, e[2], e[3] / nn, e[4], e[5] / nn, e[6], e[7] / nn, e[8]]
		print(line)
	_ps.clear(); _pe.clear(); _p_skip = 0

# --- --whynot: why a hard traffic episode had no clean line (AiTactics._wn_decide records the decisions) ---

## The taken candidate of a decision record.
static func _wn_taken(r: Dictionary) -> Dictionary:
	for c: Dictionary in r.cands:
		if bool(c.taken): return c
	return {}

## A candidate's side of traffic car `serial` in its model run: R / L (right / left of it), B (behind it, following),
## "-" (its run does not meet it); x = its path lies in it (hit), t = beside it and moving into it.
static func _wn_label(c: Dictionary, serial: int) -> String:
	if c.is_empty() or not (c.ev as Dictionary).has(serial): return "-"
	var e: Array = c.ev[serial]
	if str(e[0]) == "follow": return "B"
	return ("R" if float(e[1]) > 0.0 else "L") + ("x" if str(e[0]) == "hit" else ("t" if str(e[0]) == "tie" else ""))

## The candidates of a record: id (* taken), its outcome (ok, or code@car: T = the episode's car, s<n> another), its side
## of that car, "edge" (no room on that side of it at the meeting), the racers it keeps a side of (rs:), the racers that
## limited its run (r:), and the counterfactuals: nr (clean without the racers), nt (clean without that car).
static func _wn_cands(r: Dictionary, serial: int) -> String:
	var out: Array = []
	for c: Dictionary in r.cands:
		var s := str(c.id) + ("*" if bool(c.taken) else "") + ":"
		if str(c.f) == "": s += "ok" + _wn_label(c, serial)
		else:
			var b := int(c.b)
			s += str(c.f)
			if str(c.f) == "bad": s += "(%s)" % str(c.note)
			if b >= 0:
				var e: Array = (c.ev as Dictionary).get(b, ["", 0.0])
				s += "@%s%s" % ["T" if b == serial else "s%d" % b, "R" if float(e[1]) > 0.0 else "L"]
				var rm: Array = (r.room as Dictionary).get(b, [])
				if not rm.is_empty() and float(rm[1 if float(e[1]) > 0.0 else 0]) < 0.0: s += ",edge"
			if int(c.nr) == 1: s += ",nr"
			if int(c.nt) == 1: s += ",nt"
		if not (c.sr as Array).is_empty(): s += ",rs:" + "/".join(c.sr)
		if not (c.r as Array).is_empty(): s += ",r:" + "/".join(c.r)
		out.append(s)
	return " ".join(out)

## At an episode's first contact: the victim's decision records of the last WN_WINDOW ticks that had the car in sight,
## where its last clean candidate disappeared (crit: the first record without one after the last with one), when it
## committed to the side it took, the cause, and the racers within 30 m now (truth: along / across, speed).
func _wn_episode(ai: AiDriver, q: TrafficCar, now: int, cars: Array, ri: int, sight: Dictionary, rr: int) -> Dictionary:
	var serial := q.serial
	var road := ai.road
	var recs: Array = []
	for r: Dictionary in ai.rc.wn_log:
		if int(r.t) >= now - WN_WINDOW and int(r.t) <= now and (r.tr as Dictionary).has(serial): recs.append(r)
	var fme := road.along_f(ai.car.segment, CarCollision._pos(ai.car))
	var mylat := road.lateral(ai.car.segment, ai.car.pos)
	var near: Array = []
	for j in cars.size():
		if j == ri: continue
		var c: CarModel = cars[j]
		var d := AiTactics._dist(ai, fme, road.along_f(c.segment, CarCollision._pos(c)))
		if absf(d) < 30.0:
			near.append("%s %s %+.0f/%+.1f %.0f" % [c.car_name, "ahead" if d > 4.5 else ("behind" if d < -4.5 else "beside"), d,
				road.lateral(c.segment, c.pos) - mylat, c.v_long])
	var sk := "%d|%d" % [ri, serial]
	var w := {serial = serial, dir = q.dir, near = near, sight = (now - (sight[sk] as Vector2i).x) / 30.0 if sight.has(sk) else -1.0,
		onc_half = mylat < -1.0, v = ai.car.v_long, off = mylat - ai.ref_lateral_at(ai.car_f()), rr = (now - rr) / 30.0 if rr > -100000 else -1.0,
		n = recs.size(), cause = "unseen", lc = 99.0, crit = 99.0, commit = 99.0, side = "-", nr = -1, keep = -1, keep_o = -1, gap = NAN,
		cands = "", dec = [], cc = NAN, toward = NAN, last = 99.0, allclean = false, racer_c = 0, edge_c = 0, other_c = 0, n_c = 0, walls = "", near_crit = ""}
	if recs.is_empty(): return w
	var last: Dictionary = recs.back()
	var lc := -1
	for k in recs.size():
		if int(recs[k].clean) > 0: lc = k
	var lab := _wn_label(_wn_taken(last), serial)
	var ck := recs.size() - 1
	while ck > 0 and _wn_label(_wn_taken(recs[ck - 1]), serial).left(1) == lab.left(1): ck -= 1
	w.side = lab; w.commit = (int(recs[ck].t) - now) / 30.0
	if lc >= 0: w.lc = (int(recs[lc].t) - now) / 30.0
	var at: Dictionary = last
	# the last decision: the taken candidate's clearance from the car in its run (cc, m), and the racer's offset from its
	# reference towards the car (+ = towards it): the model starts the path at the reference, not at the car
	var tl := _wn_taken(last)
	var el: Array = (tl.get("ev", {}) as Dictionary).get(serial, [])
	w.cc = float(el[2]) if not el.is_empty() else NAN
	w.toward = -float(el[1]) * float(last.off) if not el.is_empty() else NAN
	w.last = (int(last.t) - now) / 30.0
	var allc := true
	for r: Dictionary in recs:
		if int(r.clean) == 0: allc = false
	w.allclean = allc
	if lc == recs.size() - 1:
		w.cause = "exec" if str(_wn_taken(last).f) == "" else "choice"
	else:
		var crit: Dictionary = recs[lc + 1]
		at = crit
		w.crit = (int(crit.t) - now) / 30.0
		w.nr = int(crit.nr); w.keep = int((crit.keep as Dictionary).get(serial, -1))
		for b in crit.keep:
			if int(b) != serial: w.keep_o = maxi(int(w.keep_o), int(crit.keep[b]))
		w.gap = float(crit.tr[serial][4])
		if int(w.nr) > 0: w.cause = "racers"
		elif int(w.keep) > 0: w.cause = "manoeuvre"
		elif int(w.keep_o) > 0: w.cause = "manoeuvre_other"
		else: w.cause = "speed" if float(w.gap) < 0.0 else "brakeable"
	for c: Dictionary in at.cands:
		w.n_c = int(w.n_c) + 1
		if int(c.nr) == 1: w.racer_c = int(w.racer_c) + 1
		if str(c.f) != "" and int(c.b) >= 0 and int(c.b) != serial: w.other_c = int(w.other_c) + 1
	w.cands = _wn_cands(at, serial)
	w.edge_c = w.cands.count(",edge")
	w.walls = "/".join(at.walls); w.near_crit = ", ".join(at.near)
	for k in range(maxi(lc, 0), recs.size()):
		var r: Dictionary = recs[k]
		w.dec.append("      wn-dec %+.2f s clean %d pass %d nr %d keep %s v %.1f off %+.2f T %s | %s%s" % [(int(r.t) - now) / 30.0, r.clean, r.pass,
			r.nr, str(r.keep), r.v, r.off, str(r.tr[serial]), _wn_cands(r, serial), (" | walls " + "/".join(r.walls)) if not (r.walls as Array).is_empty() else ""])
	return w

## Per hard episode before the line its "whynot" line (key=value, greppable) and the decisions; then the race's summary.
func _wn_report(t: String, ep_list: Array) -> void:
	var by := {}                       # cause -> [oncoming, own direction]
	var flags := {nr = [0, 0], keep = [0, 0], none = [0, 0], near = [0, 0], rr = [0, 0], hard = [0, 0], unseen = [0, 0], racer_c = [0, 0], crit = [0, 0]}
	for ep: Dictionary in ep_list:
		if ep.past or float(ep.j) < 2.0 or not ep.has("wn"): continue
		var w: Dictionary = ep.wn
		var di := 0 if int(w.dir) < 0 else 1
		var cs: Array = by.get(w.cause, [0, 0]); cs[di] += 1; by[w.cause] = cs
		flags.hard[di] += 1
		if float(w.crit) < 99.0:
			flags.crit[di] += 1
			if int(w.nr) > 0: flags.nr[di] += 1
			if int(w.keep) > 0: flags.keep[di] += 1
			if int(w.nr) <= 0 and int(w.keep) <= 0 and int(w.keep_o) <= 0: flags.none[di] += 1
			if int(w.racer_c) > 0: flags.racer_c[di] += 1
		if not (w.near as Array).is_empty(): flags.near[di] += 1
		if float(w.rr) >= 0.0 and float(w.rr) <= 1.0: flags.rr[di] += 1
		print("    whynot track=%s seed=%d late=%d tick=%d racer=%s T=%d dir=%s cat=%s j=%.1f crash=%d cause=%s sight=%.1f lastclean=%+.2f crit=%+.2f commit=%+.2f side=%s nr=%d keepT=%d keepO=%d gapT=%.1f cands=%d racerc=%d edgec=%d otherc=%d near=%d rr=%.1f onchalf=%d v=%.1f off=%+.2f recs=%d last=%+.2f cc=%.2f toward=%+.2f allclean=%d | %s | walls %s | near now: %s | near then: %s" % [
			t, traffic_seed, player_late, ep.t0, ep.racer, w.serial, "onc" if int(w.dir) < 0 else "own", ep.cat, ep.j, 1 if ep.crash else 0, w.cause,
			w.sight, w.lc, w.crit, w.commit, w.side, w.nr, w.keep, w.keep_o, w.gap, w.n_c, w.racer_c, w.edge_c, w.other_c, (w.near as Array).size(), w.rr,
			1 if w.onc_half else 0, w.v, w.off, w.n, w.last, w.cc, w.toward, 1 if w.allclean else 0, w.cands, w.walls, ", ".join(w.near), w.near_crit])
		for l: String in w.dec: print(l)
	var cl: Array = []
	for k in ["racers", "manoeuvre", "manoeuvre_other", "speed", "brakeable", "choice", "exec", "unseen"]:
		var cs: Array = by.get(k, [0, 0])
		cl.append("%s %d/%d" % [k, cs[0], cs[1]])
	var fl: Array = []
	for k in ["hard", "crit", "nr", "keep", "none", "racer_c", "near", "rr"]: fl.append("%s %d/%d" % [k, flags[k][0], flags[k][1]])
	print("  whynot summary %s (oncoming/own direction): causes %s | %s" % [t, ", ".join(cl), ", ".join(fl)])

# --- --track-err: the tracking error (docs/AI_RACECRAFT_DESIGN.md 14.16). Read only: every value is read from the cars and
# the drivers (AiDriver.ref_lateral_at, dbg, the candidates of the last decision), nothing is written to them. ---

## The car's lateral in the planner's own frame: fractional node by TrackRoad.along_f (normals interpolated between the
## node headings), lateral along that interpolated normal from the interpolated node line. [fs, lateral].
static func _te_sm(road: TrackRoad, seg: int, p: Vector2) -> Vector2:
	var fs := road.along_f(seg, p)
	var i := int(floorf(fs)); var u := fs - floorf(fs)
	var a := road.pos[road.node(i)]; var b := road.pos[road.node(i + 1)]
	var h0 := road.heading[road.node(i)]; var h1 := road.heading[road.node(i + 1)]
	var nrm := Vector2(-cos(h0), sin(h0)).lerp(Vector2(-cos(h1), sin(h1)), u).normalized()
	var base := Vector2(lerpf(a.x, b.x, u), lerpf(a.z, b.z, u))
	return Vector2(fs, (p - base).dot(nrm))

## The reference's point in the world at fractional node g (the planner's frame: interpolated node line and normal).
static func _te_ref_pt(ai: AiDriver, road: TrackRoad, g: float) -> Vector2:
	var i := int(floorf(g)); var u := g - floorf(g)
	var a := road.pos[road.node(i)]; var b := road.pos[road.node(i + 1)]
	var h0 := road.heading[road.node(i)]; var h1 := road.heading[road.node(i + 1)]
	var nrm := Vector2(-cos(h0), sin(h0)).lerp(Vector2(-cos(h1), sin(h1)), u).normalized()
	return Vector2(lerpf(a.x, b.x, u), lerpf(a.z, b.z, u)) + nrm * ai.ref_lateral_at(g)

## Metres along the node line from node i0 to fractional node f (AiTactics._frame's g_cs, continued).
static func _te_x(road: TrackRoad, i0: int, f: float) -> float:
	var fi := int(floorf(f))
	var a2 := road.pos[road.node(fi)]; var b2 := road.pos[road.node(fi + 1)]
	var seg := maxf(Vector2(a2.x, a2.z).distance_to(Vector2(b2.x, b2.z)), 0.1)
	if fi < i0: return (f - float(i0)) * seg
	var x := 0.0
	for i in range(i0, fi):
		var a := road.pos[road.node(i)]; var b := road.pos[road.node(i + 1)]
		x += maxf(Vector2(a.x, a.z).distance_to(Vector2(b.x, b.z)), 0.1)
	return x + (f - float(fi)) * seg

func _te_open(t: String, late: bool) -> Dictionary:
	var base := "%s_%s_s%d_l%d" % [track_err, t, traffic_seed, player_late + (LATE_TICKS if late else 0)]
	var ft := FileAccess.open(base + "_tick.csv", FileAccess.WRITE)
	var fd := FileAccess.open(base + "_dec.csv", FileAccess.WRITE)
	if ft == null or fd == null:
		print("  track-err: cannot write %s_*.csv" % base); return {}
	ft.store_line("tick,i,f,fs,v,lat_seg,lat_sm,ref_old,ref_new,ref_s,line_s,err,psi,kff,kd,kline_ff,kact,eff,trim,steer,us,catch,edge,exit,lazy,rc_on,rj,rcs,rjlen,rjrc,ground,air,crashed,spin,surface,ffl,rfl,capped,hw,hw_road,hdg,latlim,dec,ntr,trd,trl,trhw,trbias,fin,lcr,lct,lj,ra1,ra2,ra3,ra4,touch,brk,thr,recov,ro1,ro2,kref,kref_ff")
	var hd := "tick,i,i0,traffic,plan,hit,hw0,e0,v0"
	for j in TE_STEPS + 1: hd += ",xs%d,ds%d,xr%d,lr%d,hr%d" % [j, j, j, j, j]
	fd.store_line(hd)
	var z := PackedInt32Array(); z.resize(8); z.fill(-100000)
	var zj := PackedFloat32Array(); zj.resize(8)
	print("  track-err: writing %s_tick.csv / _dec.csv" % base)
	return {ft = ft, fd = fd, lcr = z.duplicate(), lct = z.duplicate(), lj = zj, ljt = z.duplicate(), pre = [], snap = {}, pend = [], rows = 0, decs = 0, usec = 0}

func _te_close(te: Dictionary) -> void:
	(te.ft as FileAccess).close(); (te.fd as FileAccess).close()
	print("  track-err: %d tick rows, %d decisions, %.3f ms per tick spent on it" % [te.rows, te.decs, te.usec / 1000.0 / maxf(float(te.rows) / 8.0, 1.0)])

## Before the cars' ticks: each car's place (the state its AI decides and steers from) and its reference before a decision.
func _te_pre(te: Dictionary, all_ai: Array, cars: Array, road: TrackRoad, now: int) -> void:
	var u0 := Time.get_ticks_usec()
	var pre: Array = []
	var snap: Array = []
	for i in cars.size():
		var ai: AiDriver = all_ai[i]; var c: CarModel = cars[i]
		var f := ai.car_f()
		var sm := _te_sm(road, c.segment, CarCollision._pos(c))
		# the places 0.25 ... 1 s of travel ahead (this speed) where the reference's shift from the line is read, before
		# (ro: the first two) and after the tick (ra)
		var fa: Array = []; var ro: Array = []
		for k in range(1, 5):
			fa.append(AiTactics._f_ahead(ai, sm.x, CarModel.POS_SCALE * maxf(c.v_long, 5.0) * 0.25 * k))
			if k <= 2: ro.append(ai.ref_lateral_at(fa[k - 1]) - AiTactics._line_at(ai, fa[k - 1]) - ai.offset)
		pre.append({f = f, fs = sm.x, lat_sm = sm.y, lat_seg = road.lateral(c.segment, c.pos), ref_old = ai.ref_lateral_at(f),
			serial = ai.rc.cand_serial, recov = ai.recoveries, fa = fa, ro = ro})
		snap.append(Vector3(sm.x, sm.y, AiTactics._half(c, road).x))
	te.pre = pre
	te.snap[now] = snap
	te.snap.erase(now - 6 * TE_STEPS - 4)
	# the decisions whose model run is over: their row (the run's step j against the car's place at tick t + 1 + 6 j:
	# the run starts one tick ahead, AiTactics.g_xm)
	var keep: Array = []
	for d: Dictionary in te.pend:
		if now < int(d.t) + 1 + 6 * TE_STEPS: keep.append(d); continue
		var row := "%d,%d,%d,%d,%d,%d,%.3f,%.3f,%.2f" % [d.t, d.i, d.i0, d.tr, d.plan, d.hit, d.hw0, d.e0, d.v0]
		var xs: PackedFloat32Array = d.xs; var ds: PackedFloat32Array = d.ds
		for j in TE_STEPS + 1:
			var sn: Array = te.snap.get(int(d.t) + 1 + 6 * j, [])
			if sn.is_empty(): row += ",%.2f,%.3f,nan,nan,nan" % [xs[j], ds[j]]; continue
			var q: Vector3 = sn[int(d.i)]
			row += ",%.2f,%.3f,%.2f,%.3f,%.3f" % [xs[j], ds[j], _te_x(road, int(d.i0), q.x), q.y, q.z]
		(te.fd as FileAccess).store_line(row)
		te.decs = int(te.decs) + 1
	te.pend = keep
	te.usec = int(te.usec) + Time.get_ticks_usec() - u0

## Curvature (1/m, + = left) through three points (as AiDriver._set_line's raw curvature).
static func _k3(a: Vector2, p: Vector2, b: Vector2) -> float:
	var da := wrapf(atan2(b.x - p.x, b.y - p.y) - atan2(p.x - a.x, p.y - a.y), -PI, PI)
	return da / maxf(((p - a).length() + (b - p).length()) * 0.5, 0.1)

## After the cars' ticks (before the collisions): per car the row of this tick; a new decision is kept until its run is
## over. Returns the time spent (kept out of the tick's timing).
func _te_post(te: Dictionary, all_ai: Array, cars: Array, road: TrackRoad, now: int) -> int:
	var u0 := Time.get_ticks_usec()
	for i in cars.size():
		var ai: AiDriver = all_ai[i]; var c: CarModel = cars[i]
		if ai.hold or ai.dbg.is_empty(): continue
		var p: Dictionary = te.pre[i]
		var f: float = p.f; var fs: float = p.fs
		var g: Dictionary = ai.dbg
		var v := c.v_long
		var ff := f + 1.25 * absf(v) * AiDriver.STEER_LEAD / 6.0
		var kact := deg_to_rad(c.yaw * CarModel.YAW_UNIT) / maxf(absf(v), 1.0)
		var ref_s := ai.ref_lateral_at(fs)
		var line_s := AiTactics._line_at(ai, fs) + ai.offset
		var rc := ai.rc
		var dec := 1 if rc.cand_serial != int(p.serial) else 0
		# the nearest traffic car the AI sees (along the road): its lateral against the car's (planner's frame), its half
		# width, and the segment frame's bias at its place (road.lateral, as _see reads it, against the planner's frame)
		var ntr := 0; var trd := NAN; var trl := NAN; var trhw := NAN; var trb := NAN
		for o: Dictionary in rc.obs:
			if int(o.kind) != AiTactics.Kind.TRAFFIC: continue
			ntr += 1
			if is_nan(trd) or absf(float(o.d)) < absf(trd):
				var oc: CarModel = o.car
				trd = float(o.d); trhw = float(o.hw)
				var osm := _te_sm(road, oc.segment, CarCollision._pos(oc))
				trl = osm.y - float(p.lat_sm); trb = float(o.lat) - osm.y
		# the reference's shift from the line ahead (0.25 ... 1 s of travel at this speed): the demand of the swerve
		var ra: Array = []
		for fa: float in p.fa: ra.append(ai.ref_lateral_at(fa) - AiTactics._line_at(ai, fa) - ai.offset)
		var hdg := wrapf(c.heading - road.heading[road.node(c.segment)], -PI, PI)
		# the reference's own curvature in the world (three of its points one node apart) at the car and where the
		# steering takes its feed-forward (STEER_LEAD ahead)
		var fsf := fs + (ff - f)
		var kref := _k3(_te_ref_pt(ai, road, fs - 1.0), _te_ref_pt(ai, road, fs), _te_ref_pt(ai, road, fs + 1.0))
		var kref_ff := _k3(_te_ref_pt(ai, road, fsf - 1.0), _te_ref_pt(ai, road, fsf), _te_ref_pt(ai, road, fsf + 1.0))
		var vals: Array = [now, i, f, fs, v, p.lat_seg, p.lat_sm, p.ref_old, ai.ref_lateral_at(f), ref_s, line_s,
			g.err, g.psi, g.kff, g.kd, ai._curv_at(ff), kact, g.eff, g.trim, g.units,
			g.us, g.catch, 1 if g.edge else 0, 1 if g.exit else 0, 1 if g.lazy else 0, 1 if rc.active else 0,
			g.rejoin, g.rc, ai.rj_len, 1 if ai.rj_rc else 0,
			1 if c.on_ground else 0, c.air_ticks, 1 if c.crashed else 0, int(ai.spin), c.surface, c.front_flags, c.rear_flags,
			1 if ai._eff_capped else 0, rc._hw, AiTactics._half(c, road).x, hdg, ai.lat_limit(absf(v)) * c.grip_scale, dec,
			ntr, trd, trl, trhw, trb, 1 if ai.crossed else 0, now - int(te.lcr[i]), now - int(te.lct[i]), te.lj[i],
			ra[0], ra[1], ra[2], ra[3], ai._touch, c.brake_pos, c.pedal_pos, ai.recoveries - int(p.recov), p.ro[0], p.ro[1], kref, kref_ff]
		var parts := PackedStringArray()
		for x in vals:
			if x is int or x is bool: parts.append(str(int(x)))
			else: parts.append(("%.7f" if absf(float(x)) < 0.1 else "%.4f") % float(x))
		(te.ft as FileAccess).store_line(",".join(parts))
		te.rows = int(te.rows) + 1
		if dec == 1 and not rc.cands.is_empty():
			var take: Dictionary = {}
			for cd: Dictionary in rc.cands:
				if str(cd.id) == rc.cand_run and not bool(cd.bad): take = cd; break
			if take.has("ds"):
				te.pend.append({t = now, i = i, i0 = int(take.i0), tr = 1 if ntr > 0 else 0, plan = int(rc.plan),
					hit = 1 if bool(take.get("hit", false)) else 0, hw0 = rc._hw, e0 = float(p.lat_sm) - ref_s, v0 = v,
					xs = take.xs, ds = take.ds})
	var du := Time.get_ticks_usec() - u0
	te.usec = int(te.usec) + du
	return du
