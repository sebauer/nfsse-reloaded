extends SceneTree
# Headless check of the road traffic (traffic.gd, traffic_car.gd; docs/TRAFFIC.md), in main.gd's lockstep order: the
# racers' ticks, the traffic's tick, the collisions of the racers with the traffic near them, the wrecks.
# 1. Flow: on AL1 and CY1 (--tracks=) the player's car is driven by an AiDriver (no rubber band; the traffic in its
#    racecraft as hard cars) through DENSITY cars per km and direction for FLOW_SECS s. Counted every tick: NaN, two
#    driving traffic cars overlapping (the crash boxes, CarCollision.contact), a car appearing or vanishing where the
#    player can see it (Traffic._in_view at that moment, after the first fill of the window), contacts of the player
#    with traffic. Printed: lane changes, overtakes, passes on the oncoming lane, honks, flashes, the cars in the window,
#    the traffic's time per tick.
# 2. Pass: on a 1 + 1 straight of AL1 (node PASS_NODE) a slow car and a faster one behind it, no oncoming traffic at
#    first, an oncoming car later: the faster one passes on the oncoming lane (once its sight and gap allow), no contact.
# 3. Blocked lane: the player's car stands in its lane of AL1 (PASS_NODE), three cars come up behind it, oncoming traffic
#    in the other lane: they stop without contact, honk, and go round it on the oncoming lane when it is free.
# 4. Wreck: the same with a traffic wreck instead of the player's car (the player stands beside the road): stop, queue,
#    go round.
# 5. Load: DENSITY_HIGH cars per km and direction on AL1 for LOAD_SECS s: cars in the window and the time per tick.
# PASS: no NaN, no overlap, no spawn / despawn in view, lane changes > 0, overtakes or passes > 0 in the flow, the pass
# scene passes on the oncoming lane of a 1 + 1 road, every blocked car stopped and passed the obstacle without contact,
# honks > 0.
#   Godot --headless --path . -s res://verify/traffic.gd -- [--check] [--tracks=AL1,CY1] [--secs=<flow s>]
# A missing track or car prints "SKIP ... (missing ...)" and counts as a FAIL.
const PLAYER := "DVIPER"
const DENSITY := 6.0
const DENSITY_HIGH := 16.0
const FLOW_SECS := 120.0
const LOAD_SECS := 25.0
const PASS_NODE := 915             # AL1: 1 + 1 lanes, nearly straight for about 600 m
const SCENE_SECS := 90.0

var flow_secs := FLOW_SECS
var density := DENSITY
var trace := OS.get_cmdline_user_args().has("--contacts")   # a line per contact of the player with traffic (flow)

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var tracks: Array = ["AL1", "CY1"]
	for a in args:
		if a.begins_with("--tracks="): tracks = Array(a.substr(9).split(",", false))
		if a.begins_with("--secs="): flow_secs = float(a.substr(7))
		if a.begins_with("--density="): density = float(a.substr(10))
	var t0 := Time.get_ticks_msec()
	var ok := true
	var sum := {lane_changes = 0, overtakes = 0, passes = 0, horns = 0}
	for t in tracks:
		var r: Dictionary = _flow(t, density, flow_secs)
		ok = ok and bool(r.ok)
		for k in sum: sum[k] += int(r.get(k, 0))
	var good_lc: bool = sum.lane_changes > 0
	var good_ov: bool = int(sum.overtakes) + int(sum.passes) > 0
	print("flow: lane changes %d, overtakes %d, passes on the oncoming lane %d, honks %d%s" % [sum.lane_changes,
		sum.overtakes, sum.passes, sum.horns, "" if good_lc and good_ov else "  FAIL (no lane change or no overtake)"])
	ok = ok and good_lc and good_ov
	var ps: Dictionary = _pass_scene()
	ok = ok and bool(ps.ok)
	var bl: Dictionary = _block_scene(false)
	ok = ok and bool(bl.ok)
	var wr: Dictionary = _block_scene(true)
	ok = ok and bool(wr.ok)
	var honks: int = int(sum.horns) + int(ps.get("horns", 0)) + int(bl.get("horns", 0)) + int(wr.get("horns", 0))
	if honks <= 0: ok = false; print("honks: 0  FAIL")
	var ld: Dictionary = _flow("AL1", DENSITY_HIGH, LOAD_SECS, true)
	ok = ok and bool(ld.ok)
	print("runtime %.1f s" % ((Time.get_ticks_msec() - t0) / 1000.0))
	if args.has("--check"):
		print("traffic: %s (expect no NaN, no overlap, nothing appearing / vanishing in view, lane changes and overtakes, a pass on the oncoming lane of a 1 + 1 road, blocked cars stop without contact and go round, honks)" % [
			"PASS" if ok else "FAIL"])
		quit(0 if ok else 1)
		return
	quit()

static func _pbs(id: String) -> Dictionary:
	var p := "res://cars/%s.json" % id
	if not FileAccess.file_exists(p): return {}
	return JSON.parse_string(FileAccess.get_file_as_string(p))

## Overlapping driving traffic cars (crash boxes) this tick.
static func _overlaps(tr: Traffic) -> int:
	var n := 0
	var list: Array = tr.cars.duplicate()
	list.sort_custom(func(a: TrafficCar, b: TrafficCar) -> bool: return a.x < b.x)
	for i in list.size():
		var a: TrafficCar = list[i]
		for k in range(i + 1, list.size()):
			var b: TrafficCar = list[k]
			if b.x - a.x > 12.0: break
			if a.state == TrafficCar.State.WRECK and b.state == TrafficCar.State.WRECK: continue
			if CarCollision.contact(a.shell, b.shell) != null: n += 1
	return n

static func _nan(tr: Traffic) -> bool:
	for c: TrafficCar in tr.cars:
		if is_nan(c.x) or is_nan(c.d) or is_nan(c.v) or is_nan(c.shell.pos.x) or is_nan(c.shell.heading): return true
	return false

## One tick of the player's AI, the traffic, the collisions (main.gd's order). Returns the contact events.
static func _step(pai: AiDriver, player: CarModel, tr: Traffic, col: CarCollision) -> Array:
	if pai != null:
		tr.ai_view(pai.rc, [], player.segment)
		pai.tick()
	tr.tick(player, [player])
	col.step([player] + tr.collide_cars([player]))
	tr.after_collisions(col.last_events)
	if pai != null:
		for e: Dictionary in col.last_events:
			if e.a == player or e.b == player: pai.contact(e.j)
	return col.last_events

## Every car that appeared / vanished this tick where the player sees it (the manager's own view test at that moment).
class Watch:
	var known := {}
	var appear := 0
	var vanish := 0
	func step(tr: Traffic, first: bool) -> void:
		var now := {}
		for c: TrafficCar in tr.cars:
			now[c] = Vector2(c.x, c.d)
			if not first and not known.has(c) and tr._in_view(c.x, c.d): appear += 1
		for c: TrafficCar in known:
			if not now.has(c):
				var p: Vector2 = known[c]
				# the road's data ends are no window (Traffic.END_MARGIN): counted by the manager, not here
				if p.x > tr.x_min and p.x < tr.x_max and tr._in_view(p.x, p.y): vanish += 1
		known = now

func _flow(t: String, density: float, secs: float, load := false) -> Dictionary:
	var road := TrackRoad.load_json("res://tracks/%s/%s_road.json" % [t, t])
	var pbs := _pbs(PLAYER)
	if road == null or pbs.is_empty():
		print("SKIP flow %s (missing tracks/%s or cars/%s.json)" % [t, t, PLAYER]); return {ok = false}
	var player := CarModel.new(); player.load_pbs(pbs); player.set_track(road)
	var pai := AiDriver.new(); pai.rubber = false
	pai.setup(player, road, AiDriver.STRENGTH_DEFAULT); pai.start_here()
	var tr := Traffic.new(); tr.draw = false; tr.density = density
	tr.set_road(road); tr.reset_window(player)
	var col := CarCollision.new()
	var w := Watch.new(); w.step(tr, true)
	var nan := false; var over := 0; var hits := 0; var hit_ticks := 0; var crashes := 0
	var ticks := 0; var limit := int(secs * CarModel.TICK)
	var usec := 0; var usec_max := 0; var cars_sum := 0; var cars_max := 0
	var hold := 150
	var stop := pai.stop_node - 40
	while ticks < limit:
		pai.hold = ticks < hold
		var t0 := Time.get_ticks_usec()
		var ev := _step(pai, player, tr, col)
		var dt := Time.get_ticks_usec() - t0
		usec += dt; usec_max = maxi(usec_max, dt)
		ticks += 1
		var hit := false
		for e: Dictionary in ev:
			if e.a == player or e.b == player:
				hits += 1; hit = true
				if trace:
					var other: CarModel = e.b if e.a == player else e.a
					for c: TrafficCar in tr.cars:
						if c.shell == other:
							var pr: TrafficCar = tr.me
							print("    contact tick %d j %.2f: player x %.1f d %+.2f vx %.1f vd %+.2f plan %s why %s | traffic %s dir %+d state %d lane %d->%d x %.1f d %+.2f v %.1f vd %+.2f ind %d stand %.1f" % [
								ticks, e.j, pr.x, pr.d, pr.vx, pr.vd, pai.rc.cand_run, pai.rc.why, c.model, c.dir, c.state, c.lane, c.lane_to,
								c.x, c.d, c.v, c.vd, c.indicator, c.stand_t])
			if e.crash: crashes += 1
		if hit: hit_ticks += 1
		w.step(tr, false)
		over += _overlaps(tr)
		if _nan(tr) or is_nan(player.pos.x): nan = true; break
		cars_sum += tr.cars.size(); cars_max = maxi(cars_max, tr.cars.size())
		if player.segment >= stop: break
	var s := tr.stats
	var ok := not nan and over == 0 and w.appear == 0 and w.vanish == 0 and int(s.spawn_in_view) == 0
	print("%s %s %.0f/km/dir, %.0f s (player at node %d): cars %.1f (max %d), spawns %d, despawns %d (in view: %d / %d, manager %d), road end %d (in view %d)" % [
		"load" if load else "flow", t, density, ticks / CarModel.TICK, player.segment, float(cars_sum) / maxi(ticks, 1), cars_max,
		s.spawns, s.despawns, w.appear, w.vanish, s.spawn_in_view, s.end_removed, s.end_in_view])
	print("  lane changes %d, overtakes %d, passes %d (1+1 %d, aborted %d), go-arounds %d, stops %d, honks %d, flashes %d, wrecks %d" % [
		s.lane_changes, s.overtakes, s.passes, s.passes_11, s.aborts, s.go_arounds, s.stops, s.horns, s.flashes, s.wrecks])
	print("  pass checks %d: lane %d, gap %d, sight %d refused" % [s.pass_tries, s.pass_no_lane, s.pass_no_gap, s.pass_no_sight])
	print("  player: contacts with traffic %d (ticks %d), crashes %d, recoveries %d; overlaps %d%s%s" % [hits, hit_ticks, crashes,
		pai.recoveries, over, "  NaN" if nan else "", "" if ok else "  FAIL"])
	print("  time per tick: player AI + traffic + collisions %.3f ms (max %.2f), the traffic alone %.3f ms (max %.2f)" % [
		usec / 1000.0 / maxi(ticks, 1), usec_max / 1000.0, tr.usec / 1000.0, tr.usec_max / 1000.0])
	var out := {ok = ok, lane_changes = s.lane_changes, overtakes = s.overtakes, passes = s.passes, horns = s.horns}
	tr.free()
	return out

## A standing player car beside the road (d = +25 m: the window's centre, out of every lane) at node n.
static func _bystander(road: TrackRoad, n: int, lat: float) -> CarModel:
	var pbs := _pbs(PLAYER)
	var p := CarModel.new(); p.load_pbs(pbs); p.set_track(road)
	var s := road.start(n, lat)
	p.pos = s.pos; p.heading = s.heading; p.segment = n; p.place_on_road()
	p.prev_pos = p.pos; p.prev_heading = p.heading
	return p

func _pass_scene() -> Dictionary:
	var road := TrackRoad.load_json("res://tracks/AL1/AL1_road.json")
	if road == null or _pbs(PLAYER).is_empty():
		print("SKIP pass (missing AL1 or %s)" % PLAYER); return {ok = false}
	var player := _bystander(road, PASS_NODE + 20, 25.0)
	var tr := Traffic.new(); tr.draw = false; tr.scripted = true
	tr.set_road(road); tr.reset_window(player, false)
	var col := CarCollision.new()
	_step(null, player, tr, col)
	var x0: float = tr.cs[PASS_NODE - 60]
	var lane := tr.lo[PASS_NODE]
	var slow := tr.spawn_at(x0 + 60.0, lane, 1, 18.0, "VANDURA", 0.55)
	var fast := tr.spawn_at(x0 + 10.0, lane, 1, 30.0, "PROBE", 1.1)
	var onc := false
	var over := 0; var hits := 0; var ticks := 0; var nan := false
	var limit := int(SCENE_SECS * CarModel.TICK)
	var passed_at := -1
	while ticks < limit:
		var ev := _step(null, player, tr, col)
		ticks += 1
		hits += ev.size()
		over += _overlaps(tr)
		if _nan(tr): nan = true; break
		if not onc and ticks == 60:
			# an oncoming car far ahead: the pass waits until it has gone by (or its gap is enough)
			tr.spawn_at(tr.cs[PASS_NODE + 120], lane - 1, -1, 30.0, "JEEP")
			onc = true
		if passed_at < 0 and tr.stats.passes_11 > 0: passed_at = ticks
		if passed_at > 0 and ticks > passed_at + 90: break
	var ok := not nan and over == 0 and hits == 0 and int(tr.stats.passes_11) >= 1
	print("pass AL1 node %d (1 + 1): passes on the oncoming lane %d (1+1 %d) at %.1f s, aborted %d, contacts %d, overlaps %d%s%s" % [
		PASS_NODE, tr.stats.passes, tr.stats.passes_11, passed_at / CarModel.TICK if passed_at > 0 else -1.0, tr.stats.aborts,
		hits, over, "  NaN" if nan else "", "" if ok else "  FAIL"])
	if slow != null and fast != null:
		print("  fast car %.0f m ahead of the slow one at the end (%.1f / %.1f m/s)" % [(fast.x - slow.x), fast.v, slow.v])
	var out := {ok = ok, horns = tr.stats.horns}
	tr.free()
	return out

## The player's car standing in its lane (wreck = false) or a traffic wreck there with the player beside the road; three
## cars come up behind, oncoming traffic in the other lane.
func _block_scene(wreck: bool) -> Dictionary:
	var road := TrackRoad.load_json("res://tracks/AL1/AL1_road.json")
	if road == null or _pbs(PLAYER).is_empty():
		print("SKIP block (missing AL1 or %s)" % PLAYER); return {ok = false}
	var n0 := PASS_NODE + 10
	var lane_lat := road.grid_lane_width() * 0.5
	var player := _bystander(road, n0, 25.0 if wreck else lane_lat)
	var tr := Traffic.new(); tr.draw = false; tr.scripted = true
	tr.set_road(road); tr.reset_window(player, false)
	var col := CarCollision.new()
	_step(null, player, tr, col)
	var xb: float = tr.cs[n0]
	var lane := tr.lo[n0]
	var obstacle: TrafficCar = null
	if wreck:
		obstacle = tr.spawn_at(xb, lane, 1, 0.0, "JETTA")
		tr.make_wreck(obstacle)
	var queue: Array = []
	for k in 3:
		var c := tr.spawn_at(xb - 140.0 - 45.0 * k, lane, 1, 26.0, ["BMW", "PICKUP", "WAGON"][k])
		if c != null: queue.append(c)
	var onc: Array = []
	for k in 4: onc.append(tr.spawn_at(xb + 120.0 + 160.0 * k, lane - 1, -1, 30.0, ""))
	var stopped := {}; var past := {}
	var hits := 0; var over := 0; var ticks := 0; var nan := false; var min_gap := INF
	var limit := int(SCENE_SECS * CarModel.TICK)
	var ox := xb; var ohl := player.crash.half.z
	while ticks < limit:
		var ev := _step(null, player, tr, col)
		ticks += 1
		for e: Dictionary in ev:
			var traffic_hit := false
			for c: TrafficCar in queue:
				if e.a == c.shell or e.b == c.shell: traffic_hit = true
			if traffic_hit: hits += 1
		over += _overlaps(tr)
		if _nan(tr): nan = true; break
		if obstacle != null: ox = obstacle.x; ohl = obstacle.hl
		for c: TrafficCar in queue:
			if c.shell.track != road: continue
			if c.v < Traffic.STAND_V and absf(c.d - (tr._lane_d(lane, c.seg, c.x))) < 0.5: stopped[c] = true
			var gap := ox - c.x - c.hl - ohl
			if absf(c.d - tr._lane_d(lane, c.seg, c.x)) < 1.0 and gap > -c.hl: min_gap = minf(min_gap, gap)
			if c.x - c.hl > ox + ohl + 5.0: past[c] = true
		if past.size() == queue.size(): break
	var ok := not nan and hits == 0 and over == 0 and stopped.size() >= 1 and past.size() == queue.size() and min_gap > 0.0
	if not wreck: ok = ok and int(tr.stats.horns) > 0
	print("%s AL1 node %d: %d cars behind it, stopped %d, gone round %d within %.1f s, least gap %.1f m, contacts %d, overlaps %d, go-arounds %d, honks %d, hazard lights %s%s%s" % [
		"wreck" if wreck else "standing player", n0, queue.size(), stopped.size(), past.size(), ticks / CarModel.TICK, min_gap,
		hits, over, tr.stats.go_arounds, tr.stats.horns, "yes" if obstacle == null or obstacle.hazard else "no",
		"  NaN" if nan else "", "" if ok else "  FAIL"])
	var out := {ok = ok, horns = tr.stats.horns}
	tr.free()
	return out
