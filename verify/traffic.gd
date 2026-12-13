extends SceneTree
# Headless check of the road traffic (traffic.gd, traffic_car.gd; docs/TRAFFIC.md), in main.gd's lockstep order: the
# racers' ticks, the traffic's tick, the collisions of the racers with the traffic near them, the wrecks. Every scene
# fills the window as main.gd does: once at the track's load, once more at the race start (main._reset).
# 1. Flow: on AL1 and CY1 (--tracks=) a race start: the player's car on its grid place of a single race (slot 7 of 8),
#    held through the countdown, then driven by an AiDriver (no rubber band; the traffic in its racecraft as hard cars)
#    through the default densities (Traffic.DENSITY_OWN_DEFAULT / DENSITY_ONC_DEFAULT) for FLOW_SECS s. After the
#    start's fill: the cars in the start area per direction, none in the grid's way (Traffic._fill). Counted every tick
#    from tick 0: NaN, two driving traffic cars overlapping (the crash boxes, CarCollision.contact), a car appearing or
#    vanishing where the player can see it (Watch: an own test, not the manager's: from the driver's eye, both chase
#    cameras, and the start camera while it runs; keyed by the spawn number), contacts of the player with traffic.
#    Printed: lane changes, overtakes, passes on the oncoming lane, honks, flashes, the cars in the window, the traffic's
#    time per tick, new cars beyond Traffic.VIEW_DIST a chase camera has a clear line to (not a failure).
# 2. Pass: on a 1 + 1 straight of AL1 (node PASS_NODE) a slow car and a faster one behind it, no oncoming traffic at
#    first, an oncoming car later: the faster one passes on the oncoming lane (once its sight and gap allow), no contact.
# 3. Blocked lane: the player's car stands in its lane of AL1 (PASS_NODE), three cars come up behind it, oncoming traffic
#    in the other lane: they stop without contact, honk, and go round it on the oncoming lane when it is free.
# 4. Wreck: the same with a traffic wreck instead of the player's car (the player stands beside the road): stop, queue,
#    go round.
# 5. Standing player (its physics running, brake held), three cars behind, oncoming traffic: straight in the lane, at
#    40 and -35 degrees across it, half on the shoulder, on the shoulder at 30 degrees. 0 contacts with the player.
# 6. Braking player: driving at V_BRAKE in its lane, a traffic car behind (at its own following gap; 12 m behind as
#    after a cut-in), the player brakes as hard as it can to a stop: the follower stops behind it without contact (if
#    physically possible: printed), its least gap printed.
# 7. Load: DENSITY_HIGH cars per km and direction on AL1 for LOAD_SECS s: cars in the window and the time per tick.
# PASS: no NaN, no overlap, no spawn / despawn in view, nothing in the grid's way, lane changes > 0, overtakes or passes > 0
# in the flow, the pass scene passes on the oncoming lane of a 1 + 1 road, every blocked car stopped and passed the
# obstacle without contact, 0 contacts with a standing or braking player, honks > 0.
#   Godot --headless --path . -s res://verify/traffic.gd -- [--check] [--tracks=AL1,CY1] [--secs=<flow s>] [--density=<both>]
# A missing track or car prints "SKIP ... (missing ...)" and counts as a FAIL.
const PLAYER := "DVIPER"
const DENSITY_OWN := Traffic.DENSITY_OWN_DEFAULT
const DENSITY_ONC := Traffic.DENSITY_ONC_DEFAULT
const DENSITY_HIGH := 16.0
const FLOW_SECS := 120.0
const LOAD_SECS := 25.0
const PASS_NODE := 915             # AL1: 1 + 1 lanes, nearly straight for about 600 m
const SCENE_SECS := 90.0
const V_BRAKE := 25.0              # m/s (world): the braking player's speed

var flow_secs := FLOW_SECS
var own := DENSITY_OWN
var onc := DENSITY_ONC
var trace := OS.get_cmdline_user_args().has("--contacts")   # a line per contact of the player with traffic (flow)

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var tracks: Array = ["AL1", "CY1"]
	for a in args:
		if a.begins_with("--tracks="): tracks = Array(a.substr(9).split(",", false))
		if a.begins_with("--secs="): flow_secs = float(a.substr(7))
		if a.begins_with("--density="): own = float(a.substr(10)); onc = own
	var t0 := Time.get_ticks_msec()
	var ok := true
	var sum := {lane_changes = 0, overtakes = 0, passes = 0, horns = 0}
	for t in tracks:
		var r: Dictionary = _flow(t, own, onc, flow_secs)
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
	var w := road_lane_w()
	for sc in [["standing straight", w * 0.5, 0.0], ["standing at 40 deg", w * 0.5, 40.0], ["standing at -35 deg", w * 0.5, -35.0],
			["half on the shoulder", w, 0.0], ["on the shoulder at 30 deg", w * 1.1, 30.0]]:
		var r: Dictionary = _stand_scene(sc[0], sc[1], sc[2])
		ok = ok and bool(r.ok)
	for sc in [["braking, the follower at its own gap", 60.0, 15.0], ["braking, the follower 12 m behind", 12.0, 0.1]]:
		var r: Dictionary = _brake_scene(sc[0], sc[1], sc[2])
		ok = ok and bool(r.ok)
	var ld: Dictionary = _flow("AL1", DENSITY_HIGH, DENSITY_HIGH, LOAD_SECS, true)
	ok = ok and bool(ld.ok)
	print("runtime %.1f s" % ((Time.get_ticks_msec() - t0) / 1000.0))
	if args.has("--check"):
		print("traffic: %s (expect no NaN, no overlap, nothing appearing / vanishing in view from the race start on, nothing in the grid's way, lane changes and overtakes, a pass on the oncoming lane of a 1 + 1 road, blocked cars stop without contact and go round, no contact with a standing or braking player, honks)" % [
			"PASS" if ok else "FAIL"])
		quit(0 if ok else 1)
		return
	quit()

static func road_lane_w() -> float:
	var road := TrackRoad.load_json("res://tracks/AL1/AL1_road.json")
	return road.grid_lane_width() if road != null else 5.0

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

## The traffic manager for the player's car on `road`, its window filled as main.gd does: at the track's load and again at
## the race start (main._reset; the racers' proxies must survive that). `scripted`: no spawning of its own.
static func _traffic(player: CarModel, road: TrackRoad, scripted: bool, own_ := 0.0, onc_ := 0.0) -> Traffic:
	var tr := Traffic.new(); tr.draw = false; tr.scripted = scripted
	tr.density_own = own_; tr.density_onc = onc_
	tr.set_road(road)
	tr.reset_window(player, not scripted)
	tr.reset_window(player, not scripted)
	return tr

## Every car that appeared / vanished this tick where the player could see it: an own test, independent of the
## manager's: within Traffic.VIEW_DIST and a clear line (TrackRoad.sight_clear) to a car's top from the driver's eye or one
## of the game's chase cameras (main.gd GAME_CAMS), or from the start camera while it runs (race_start.gd). Keyed by
## the spawn number (a pooled TrafficCar is a new car). The road's data ends (Traffic.END_MARGIN) apart. Also counted:
## new cars beyond VIEW_DIST a camera has a clear line to (`far`, the nearest such distance; 1 to 2 pixels there).
class Watch:
	const EYES := [Vector2(1.1, 0.0), Vector2(1.7, 4.0), Vector2(2.8, 6.2)]    # (m up, m back)
	var known := {}                # serial -> Vector2(x, d)
	var appear := 0
	var vanish := 0
	var end_vanish := 0
	var far := 0
	var far_min := INF
	var cam := Vector3(NAN, NAN, NAN)

	func seen(tr: Traffic, x: float, d: float, lim := Traffic.VIEW_DIST) -> bool:
		var f := tr.focus
		if f == null or tr.me == null or absf(x - tr.me.x) > lim: return false
		var r := tr.road
		var i := tr._seg_of(x)
		var p := tr.world(x, d, i)
		var top := Vector3(p.x, r.height(i, p) + 1.3, p.y)
		var fp := CarCollision._pos(f)
		var y := f.crash_pos.y if f.crashed else f.height
		var fw := Vector2(sin(f.heading), cos(f.heading))
		for e: Vector2 in EYES:
			var ce := fp - fw * e.y
			if r.sight_clear(r.track_segment(f.segment, ce), Vector3(ce.x, y + e.x, ce.y), i, top): return true
		if not is_nan(cam.x) and r.sight_clear(r.track_segment(f.segment, Vector2(cam.x, cam.z)), cam, i, top): return true
		return false

	func step(tr: Traffic, first: bool) -> void:
		var now := {}
		for c: TrafficCar in tr.cars:
			now[c.serial] = Vector2(c.x, c.d)
			if first or known.has(c.serial): continue
			if seen(tr, c.x, c.d): appear += 1
			elif absf(c.x - tr.me.x) > Traffic.VIEW_DIST and seen(tr, c.x, c.d, INF):
				far += 1; far_min = minf(far_min, absf(c.x - tr.me.x))
		for k in known:
			if now.has(k): continue
			var p: Vector2 = known[k]
			if seen(tr, p.x, p.y):
				if p.x > tr.x_min and p.x < tr.x_max: vanish += 1
				else: end_vanish += 1
		known = now

## After a race start's fill: the cars in the start area (up to START_AREA m past the grid's front row) per direction,
## and none in the grid's way (Traffic._fill: nothing behind the front row, the player's direction from START_AHEAD m
## ahead of it, the oncoming cars START_ONC_T s or more from it at their speed).
const START_AREA := 500.0
static func _start_area(tr: Traffic, t: String) -> bool:
	var front: float = tr.cs[Traffic.GRID_NODES[1]] + 3.0
	var n_own := 0; var n_onc := 0; var bad := 0; var f_own := INF; var f_onc := INF; var t_onc := INF
	for c: TrafficCar in tr.cars:
		var a := c.x - front
		if c.dir > 0:
			if a < Traffic.START_AHEAD - 0.01: bad += 1
			if a < START_AREA: n_own += 1
			f_own = minf(f_own, a)
		else:
			if a < 0.0 or a / maxf(c.v, 0.1) < Traffic.START_ONC_T - 0.01: bad += 1
			if a < START_AREA: n_onc += 1
			if a < f_onc: f_onc = a; t_onc = a / maxf(c.v, 0.1)
	print("  start %s: within %.0f m of the front row %d cars of the player's direction (the first %.0f m ahead), %d oncoming (the first %.0f m, %.1f s away); in the grid's way %d%s" % [
		t, START_AREA, n_own, f_own, n_onc, f_onc, t_onc, bad, "" if bad == 0 else "  FAIL"])
	return bad == 0

func _flow(t: String, own_: float, onc_: float, secs: float, load := false) -> Dictionary:
	var road := TrackRoad.load_json("res://tracks/%s/%s_road.json" % [t, t])
	var pbs := _pbs(PLAYER)
	if road == null or pbs.is_empty():
		print("SKIP flow %s (missing tracks/%s or cars/%s.json)" % [t, t, PLAYER]); return {ok = false}
	var player := CarModel.new(); player.load_pbs(pbs); player.set_track(road)
	Opponent.put(player, road, TrackRoad.GRID_PLAYER_SLOT, 8)          # a single race's grid (main.gd _player_grid)
	var pai := AiDriver.new(); pai.rubber = false
	pai.setup(player, road, AiDriver.STRENGTH_DEFAULT); pai.start_here()
	var tr := _traffic(player, road, false, own_, onc_)
	var start_ok := _start_area(tr, t) if not load else true
	var rs := RaceStart.new(); rs.enabled = true; rs.reset(player)    # the countdown and the start camera
	var col := CarCollision.new()
	var w := Watch.new(); w.step(tr, true)
	var nan := false; var over := 0; var hits := 0; var hit_ticks := 0; var crashes := 0
	var ticks := 0; var limit := int(secs * CarModel.TICK)
	var usec := 0; var usec_max := 0; var cars_sum := 0; var cars_max := 0
	var stop := pai.stop_node - 40
	while ticks < limit:
		pai.hold = rs.counting()
		# main.gd: the drawn camera is one more eye of the manager's "in view" (here the start camera while it runs)
		var cam := rs.intro_transform(player, Vector3(player.pos.x, player.height, player.pos.y), 1.0).origin if rs.intro \
			else Vector3(NAN, NAN, NAN)
		tr.cam_eye = cam
		var t0 := Time.get_ticks_usec()
		var ev := _step(pai, player, tr, col)
		rs.advance(player)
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
		w.cam = cam
		w.step(tr, false)
		over += _overlaps(tr)
		if _nan(tr) or is_nan(player.pos.x): nan = true; break
		cars_sum += tr.cars.size(); cars_max = maxi(cars_max, tr.cars.size())
		if player.segment >= stop: break
	var s := tr.stats
	var ok := start_ok and not nan and over == 0 and w.appear == 0 and w.vanish == 0 and int(s.spawn_in_view) == 0
	print("%s %s %.1f + %.1f oncoming per km, %.0f s (player at node %d): cars %.1f (max %d), spawns %d (start fill %d), despawns %d; in view from tick 0: appeared %d, vanished %d (manager %d); road end %d (in view %d / %d); new cars beyond %.0f m in a camera's line %d (nearest %.0f m)" % [
		"load" if load else "flow", t, own_, onc_, ticks / CarModel.TICK, player.segment, float(cars_sum) / maxi(ticks, 1), cars_max,
		s.spawns, s.start_fill, s.despawns, w.appear, w.vanish, s.spawn_in_view, s.end_removed, s.end_in_view, w.end_vanish,
		Traffic.VIEW_DIST, w.far, w.far_min])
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
	var tr := _traffic(player, road, true)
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
	var tr := _traffic(player, road, true)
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

## The player's car standing (its physics running, brake held) at node n0, lateral `lat`, turned by `ang` degrees against
## the road; three cars come up behind in the lane of the player's direction, oncoming traffic in the other lane. Counted:
## contacts of traffic with the player, the least gap (road-aligned boxes, the player's rotated extent) of a car in its
## band, cars gone past.
func _stand_scene(label: String, lat: float, ang: float) -> Dictionary:
	var road := TrackRoad.load_json("res://tracks/AL1/AL1_road.json")
	if road == null or _pbs(PLAYER).is_empty():
		print("SKIP %s (missing AL1 or %s)" % [label, PLAYER]); return {ok = false}
	var n0 := PASS_NODE + 10
	var player := _bystander(road, n0, lat)
	player.heading += deg_to_rad(ang); player.prev_heading = player.heading
	var tr := _traffic(player, road, true)
	var col := CarCollision.new()
	player.drive_tick(0.0, 0, 255)
	_step(null, player, tr, col)
	var xb: float = tr.me.x
	var lane := tr.lo[n0]
	var queue: Array = []
	for k in 3:
		var c := tr.spawn_at(xb - 140.0 - 45.0 * k, lane, 1, 26.0, ["BMW", "PICKUP", "WAGON"][k])
		if c != null: queue.append(c)
	for k in 4: tr.spawn_at(xb + 120.0 + 160.0 * k, lane - 1, -1, 30.0, "")
	var hits := 0; var ticks := 0; var nan := false; var min_gap := INF; var past := {}
	var limit := int(SCENE_SECS * CarModel.TICK)
	while ticks < limit:
		player.drive_tick(0.0, 0, 255)
		var ev := _step(null, player, tr, col)
		ticks += 1
		for e: Dictionary in ev:
			if e.a == player or e.b == player: hits += 1
		if _nan(tr): nan = true; break
		var me: TrafficCar = tr.me
		for c: TrafficCar in queue:
			if c.shell.track != road: continue
			if absf(c.d - me.d) < c.hw + me.hw and c.x < me.x:
				min_gap = minf(min_gap, me.x - c.x - c.hl - me.hl)
			if c.x - c.hl > me.x + me.hl + 5.0: past[c] = true
		if past.size() == queue.size() and ticks > 300: break
	var ok := not nan and hits == 0
	print("%s: %d cars behind, gone past %d within %.1f s, least gap %.1f m, contacts with the player %d, go-arounds %d, honks %d%s%s" % [
		label, queue.size(), past.size(), ticks / CarModel.TICK, min_gap, hits, tr.stats.go_arounds, tr.stats.horns,
		"  NaN" if nan else "", "" if ok else "  FAIL"])
	var out := {ok = ok, horns = tr.stats.horns}
	tr.free()
	return out

## The player's car on the road at (x, lat) driving straight along it at v (world m/s), placed kinematically (the cruise
## before the braking).
static func _cruise(player: CarModel, tr: Traffic, x: float, lat: float, v: float) -> void:
	var road := tr.road
	player.prev_pos = player.pos; player.prev_heading = player.heading; player.prev_height = player.height
	player.prev_road_height = player.road_height; player.prev_pitch = player.pitch; player.prev_roll = player.roll
	var i := tr._seg_of(x)
	var u := clampf((x - tr.cs[i]) / tr.slen[i], 0.0, 1.0)
	player.pos = tr.world(x, lat, i)
	player.heading = lerp_angle(road.heading[i], road.heading[road.node(i + 1)], u)
	player.segment = road.track_segment(player.segment, player.pos)
	player.vel = Vector2(sin(player.heading), cos(player.heading)) * v / CarModel.POS_SCALE
	player.v_long = v / CarModel.POS_SCALE; player.v_lat = 0.0; player.yaw = 0.0
	player.place_on_road()

## The player's car driving at V_BRAKE in its lane on the 1 + 1 straight of AL1, a traffic car behind it that wants to go
## a little faster (`gap0` m bumper to bumper; `settle` s before the braking, time to close up to its own following
## gap), then the player brakes as hard
## as it can (its physics from then on) to a stop. The follower must stop behind it without contact when that is
## physically possible: braking at Traffic.B_MAX from one tick later it needs a gap of
## v^2 / 2 x (1 / B_MAX - 1 / a_player) + v / TICK (a_player: the player's mean braking, printed).
func _brake_scene(label: String, gap0: float, settle: float) -> Dictionary:
	var road := TrackRoad.load_json("res://tracks/AL1/AL1_road.json")
	if road == null or _pbs(PLAYER).is_empty():
		print("SKIP %s (missing AL1 or %s)" % [label, PLAYER]); return {ok = false}
	var n0 := PASS_NODE - 60
	var lat := road.grid_lane_width() * 0.5
	var player := _bystander(road, n0, lat)
	var tr := _traffic(player, road, true)
	var col := CarCollision.new()
	_step(null, player, tr, col)                     # the player's proxy
	var xp: float = tr.me.x
	_cruise(player, tr, xp, lat, V_BRAKE); _step(null, player, tr, col)
	xp += V_BRAKE / CarModel.TICK
	var me: TrafficCar = tr.me
	# its desired speed a little above the player's (it follows, too little faster to pass him)
	var f := tr.spawn_at(xp - gap0 - me.hl - 2.3, tr.lo[n0], 1, V_BRAKE, "BMW", (V_BRAKE + 1.0) / tr.limit_w(xp), 0.5)
	if f == null: print("%s: no follower  FAIL" % label); return {ok = false}
	f.pass_cool = 1e9                                # it follows: no pass on the oncoming lane in this scene
	var brake_at := int(settle * CarModel.TICK)
	var hits := 0; var ticks := 0; var nan := false; var min_gap := INF; var gap_brake := 0.0
	var v_brake := 0.0; var t_stop := -1; var rest := 0
	while ticks < int(SCENE_SECS * CarModel.TICK):
		if ticks < brake_at:
			_cruise(player, tr, xp, lat, V_BRAKE); xp += V_BRAKE / CarModel.TICK
		else:
			player.drive_tick(0.0, 0, 255)
		var ev := _step(null, player, tr, col)
		for e: Dictionary in ev:
			if e.a == player or e.b == player: hits += 1
		if _nan(tr): nan = true; break
		var g := me.x - f.x - me.hl - f.hl
		if ticks == brake_at: gap_brake = g; v_brake = me.v
		if ticks >= brake_at:
			if f.state == TrafficCar.State.DRIVE and f.x < me.x: min_gap = minf(min_gap, g)   # (not going round him)
			if t_stop < 0 and me.v < 0.1: t_stop = ticks - brake_at
			if me.v < 0.1 and f.v < 0.1: rest += 1
			if rest > 60: break
		ticks += 1
	var a_p := v_brake / maxf(float(t_stop) / CarModel.TICK, 0.01) if t_stop > 0 else 0.0
	var need := v_brake * v_brake * 0.5 * maxf(1.0 / Traffic.B_MAX - 1.0 / maxf(a_p, 0.1), 0.0) + v_brake / CarModel.TICK
	var possible := gap_brake > need
	var ok := not nan and (hits == 0 or not possible)
	print("%s: gap at the braking %.1f m at %.1f m/s, the player's braking %.1f m/s^2 (stopped in %.1f s), needed %.1f m (%s), least gap %.1f m, contacts %d%s%s" % [
		label, gap_brake, v_brake, a_p, t_stop / CarModel.TICK, need, "possible" if possible else "impossible", min_gap, hits,
		"  NaN" if nan else "", "" if ok else "  FAIL"])
	var out := {ok = ok}
	tr.free()
	return out
