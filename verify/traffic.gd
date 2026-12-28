extends SceneTree
# Headless check of the road traffic (traffic.gd, traffic_car.gd; docs/TRAFFIC.md), in main.gd's lockstep order: the
# racers' ticks, the traffic's tick, the collisions of the racers with the traffic near them, the wrecks. Every scene
# fills the window as main.gd does: once at the track's load, once more at the race start (main._reset).
# 1. Flow: on AL1 and CY1 (--tracks=) a race start: the player's car on its grid place of a single race (slot 7 of 8),
#    held through the countdown, then driven by an AiDriver (no rubber band; the traffic in its racecraft as hard cars)
#    through the track's default densities (Traffic.own_default / DENSITY_ONC_DEFAULT) for FLOW_SECS s. After the
#    start's fill: the cars in the start area per direction, none in the grid's way (Traffic._fill). Counted every tick
#    from tick 0: NaN, two driving traffic cars overlapping (the crash boxes, CarCollision.contact), a car appearing or
#    vanishing where the player can see it (Watch: an own test, not the manager's: from the driver's eye, both chase
#    cameras, and the start camera while it runs; keyed by the spawn number), contacts of the player with traffic.
#    On a one-way road (CY: no left lanes, Traffic.has_onc false; owner 2026-12-13) also every tick: no car of the
#    oncoming direction and no driving car moving against the road (vx < -0.5), and over the run every lane holds traffic.
#    Printed (not a failure): lane changes, overtakes, passes on the oncoming lane, honks, flashes, the cars in the window,
#    the traffic's time per tick, new cars beyond Traffic.VIEW_DIST a chase camera has a clear line to, and the time
#    headways (every second, every driving traffic car: the gap to the car ahead in its lane and direction / its speed;
#    the share within 3 s = cars close behind another). Overtakes are not required here: whether a random 120 s
#    sample holds one depends on how the AI-driven player drives; scene 2 and the overtake scene check them.
# 2. Pass: on a 1 + 1 straight of AL1 (node PASS_NODE) a slow car and a faster one behind it, no oncoming traffic at
#    first, an oncoming car later: the faster one passes on the oncoming lane (once its sight and gap allow), no contact.
#    Also the engine voices' selection every tick from the slow car (Traffic.engine_pick: at most ENGINE_VOICES driving cars
#    within ENGINE_RANGE, at least one voiced) and the virtual gearbox 0 -> 50 -> 0 m/s (idle, rpm bounds, no hunting).
# 2b. Overtake: on AL1's stretch with two lanes in the player's direction (node OVT_NODE) a slow car in the right lane,
#    three faster cars behind it: they change to the left lane and all get ahead of it, no contact.
# 3. Blocked lane: the player's car stands in its lane of AL1 (PASS_NODE), three cars come up behind it, oncoming traffic
#    in the other lane: they stop without contact, honk, and go round it on the oncoming lane when it is free.
# 4. Wreck: the same with a traffic wreck instead of the player's car (the player stands beside the road): stop, queue,
#    go round; once the wreck is at rest (frozen) its velocity is exactly 0 with no sign flip for WRECK_CALM_T s.
# 4b. Wreck between the lanes: a wreck on the line between AL1's two lanes of the player's direction (in neither lane's
#    band), a slow car in the left lane beyond it, four cars behind: no lane change sweeps through the wreck, no overlap,
#    no contact, all past it.
# 4c. Hits: a racer's car (kinematic until the first contact, then braking: its physics) hits a traffic car on AL1's
#    1 + 1 straight with a follower HIT_FOLLOW m behind it: from the side (drifting across from the oncoming lane at
#    HIT_SIDE_V m/s, level with it) and from behind (HIT_REAR_DV m/s faster): light hits, the car is shaken, not a wreck,
#    and by the end back in its lane (within 0.2 m of its centre), driving, hazard lights off; no contact of the follower
#    with it, no overlap, no NaN. From behind HIT_CRASH_DV m/s faster (car_collision.gd's crash level): a wreck.
# 5. Standing player (its physics running, brake held), three cars behind, oncoming traffic: straight in the lane, at
#    40 and -35 degrees across it, half on the shoulder, on the shoulder at 30 degrees. 0 contacts with the player.
# 6. Braking player: driving at V_BRAKE in its lane, a traffic car behind (at its own following gap; 12 m behind as
#    after a cut-in), the player brakes as hard as it can to a stop: the follower stops behind it without contact (if
#    physically possible: printed), its least gap printed.
# 6b. Spread racers: 8 AI-driven racers spread over AL1 (SPREAD_AT), every one with its own window: traffic in each
#    racer's window from the start, nothing appearing / vanishing in the player's view, no new car near a racer's nose
#    (NOSE_M ahead, NOSE_BEHIND_M behind; the fills and the window ends), one racer put SPREAD_JUMP_M further on at
#    SPREAD_JUMP_T (its window filled anew), no overlap. Printed: windows, cars, the traffic's time per tick.
# 6c. Lamps (traffic_lights.gd step_car, every tick): on the overtake scene's road a faster car changes lanes round a slow
#    one: its left indicator blinks (at TrafficLights.blink_hz, 10 %), from lit, before it moves sideways, the right one
#    stays dark; then the slow car is made a wreck in front of a third car: its hazard lights blink, both sides alike, the
#    third car's brake lamps are lit while it brakes and dark when it has not braked for a while.
# 6d. Wheels (traffic_wheels.gd): every model has four 3D wheels, standing on the road (0 ... 2 cm into it); on the overtake
#    scene's road a car of the player's direction and an oncoming one: every tick both turn forwards by speed x time /
#    radius (front and rear), the wheels of a car standing behind a wreck and of a wreck do not turn.
#    Own models (traffic_glb.gd), only those installed in gamedata/cars/reloaded/traffic/: each loads (body and wheels in the
#    original's nodes), is as long as the original's box and in the middle of it (5 cm), wheels on the road, levels of detail
#    on the body, lamps left / right and in the front / rear quarter. Everything else here runs with the original models.
# 6e. Headlight flash (Traffic.flashes by spawn number; AL1, the player placed kinematically): he drives at an oncoming car
#    in its lane, out of it for a second on the way: a car that flashes does so once, within FLASH_RANGE, one that does not
#    never; he closes fast from behind on a car of his direction that is a flashing one, and passes it: no flash; such a
#    car behind him changes to the left lane while an oncoming car swerves into that: no flash, no honk at him.
# 7. Load: DENSITY_HIGH cars per km and direction on AL1 for LOAD_SECS s: cars in the window and the time per tick.
# PASS: no NaN, no overlap, no spawn / despawn in view, CY1 one-way (nothing against the road, every lane used), traffic in every spread racer's window and none put at its nose, nothing in the grid's way in the flow, the pass scene passes on
# the oncoming lane of a 1 + 1 road, in the overtake scene all three cars get ahead of the slow one (lane changes >= 2,
# overtakes >= 1: Traffic counts an overtake against the car it was behind when it pulled out, which for the second and
# third car of a queue is often the first), every blocked car stopped and passed the obstacle without contact, a light
# hit shakes (back in its lane, no wreck), a crash-level hit wrecks, 0 contacts with a standing or braking player, honks > 0.
#   Godot --headless --path . -s res://verify/traffic.gd -- [--check] [--tracks=AL1,CY1] [--secs=<flow s>] [--density=<both>]
#   [--density-own=<n>] [--density-oncoming=<n>] (the flow's and the spread scene's densities)
#   [--seed=<n>] (the traffic's random seed in the flow, default Traffic's) [--contacts] (a line per contact of the player
#   with traffic) [--overlaps] (a line per overlapping pair of traffic cars: what each was doing)
# A missing track or car prints "SKIP ... (missing ...)" and counts as a FAIL.
const PLAYER := "DVIPER"
const DENSITY_ONC := Traffic.DENSITY_ONC_DEFAULT
const DENSITY_HIGH := 16.0
const FLOW_SECS := 120.0
const LOAD_SECS := 25.0
const PASS_NODE := 915             # AL1: 1 + 1 lanes, nearly straight for about 600 m
const OVT_NODE := 610              # AL1: 1 + 2 lanes (two in the player's direction) from node 597 to 848
const SCENE_SECS := 90.0
const WRECK_CALM_T := 10.0         # s the wreck scene checks the settled wreck's velocity (exactly 0, no sign flip)
const V_BRAKE := 25.0              # m/s (world): the braking player's speed
const HIT_V := 22.0                # m/s (world): the hit traffic car's speed (and the side hitter's)
const HIT_SIDE_V := 4.0            # m/s: the side hitter drifting across into it
const HIT_REAR_DV := 7.0           # m/s: the rear hitter faster than it (a light hit) ...
const HIT_CRASH_DV := 55.0         # ... and a crash-level one
const HIT_FOLLOW := 60.0           # m: the follower behind the hit car
const FLASH_OUT_GAP := 70.0         # m: in the flash scene the player leaves the oncoming car's lane for a second here
const HIT_SECS := 14.0             # s after the first contact
# spread racers: 8 AI-driven cars spread over AL1 (m along the road, 12.4 km: four groups whose windows do not touch; the
# player the fourth), SPREAD_SECS s; at SPREAD_JUMP_T the fifth is put SPREAD_JUMP_M further on (as when a racer is put
# back elsewhere: its window then overlaps the last group's)
const SPREAD_AT := [400.0, 600.0, 3900.0, 4100.0, 7500.0, 10600.0, 10800.0, 11200.0]
const SPREAD_PLAYER := 3
const SPREAD_JUMPER := 4
const SPREAD_SECS := 40.0
const SPREAD_JUMP_T := 15.0
const SPREAD_JUMP_M := 1500.0
const NOSE_M := 150.0              # m: no new car this close ahead of a racer (any lane), nor NOSE_BEHIND_M behind it
const NOSE_BEHIND_M := 30.0

var flow_secs := FLOW_SECS
var own := -1.0                   # < 0: the track's default (Traffic.own_default)
var onc := DENSITY_ONC
var seed := -1                    # --seed=: the flow's traffic seed (-1: Traffic's default)
var trace := OS.get_cmdline_user_args().has("--contacts")   # a line per contact of the player with traffic (flow)
var trace_over := OS.get_cmdline_user_args().has("--overlaps")   # a line per overlapping pair of traffic cars (each tick)

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var tracks: Array = ["AL1", "CY1"]
	for a in args:
		if a.begins_with("--tracks="): tracks = Array(a.substr(9).split(",", false))
		if a.begins_with("--secs="): flow_secs = float(a.substr(7))
		if a.begins_with("--density="): own = float(a.substr(10)); onc = own
		if a.begins_with("--density-own="): own = float(a.substr(14))
		if a.begins_with("--density-oncoming="): onc = float(a.substr(19))
		if a.begins_with("--seed="): seed = int(a.substr(7))
	var t0 := Time.get_ticks_msec()
	var ok := true
	var sum := {lane_changes = 0, overtakes = 0, passes = 0, horns = 0}
	for t in tracks:
		var r: Dictionary = _flow(t, own if own >= 0.0 else Traffic.own_default(t), onc, flow_secs)
		ok = ok and bool(r.ok)
		for k in sum: sum[k] += int(r.get(k, 0))
	print("flow: lane changes %d, overtakes %d, passes on the oncoming lane %d, honks %d (printed only)" % [sum.lane_changes,
		sum.overtakes, sum.passes, sum.horns])
	var ps: Dictionary = _pass_scene()
	ok = ok and bool(ps.ok)
	var ov: Dictionary = _overtake_scene()
	ok = ok and bool(ov.ok)
	var bl: Dictionary = _block_scene(false)
	ok = ok and bool(bl.ok)
	var wr: Dictionary = _block_scene(true)
	ok = ok and bool(wr.ok)
	var wb: Dictionary = _between_scene()
	ok = ok and bool(wb.ok)
	for k in ["side", "rear", "crash"]:
		var r: Dictionary = _hit_scene(k)
		ok = ok and bool(r.ok)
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
	var sp: Dictionary = _spread_scene()
	ok = ok and bool(sp.ok)
	var lp: Dictionary = _lamp_scene()
	ok = ok and bool(lp.ok)
	var wh: Dictionary = _wheel_scene()
	ok = ok and bool(wh.ok)
	for k in ["oncoming", "oncoming, no flasher", "from behind", "lane change"]:
		var r: Dictionary = _flash_scene(k)
		ok = ok and bool(r.ok)
	var ld: Dictionary = _flow("AL1", DENSITY_HIGH, DENSITY_HIGH, LOAD_SECS, true)
	ok = ok and bool(ld.ok)
	print("runtime %.1f s" % ((Time.get_ticks_msec() - t0) / 1000.0))
	if args.has("--check"):
		print("traffic: %s (expect no NaN, no overlap, nothing appearing / vanishing in view from the race start on, nothing in the grid's way, on a one-way road (CY) nothing against the road and every lane used, a pass on the oncoming lane of a 1 + 1 road, overtakes by lane change on a road with two lanes in the player's direction, blocked cars stop without contact and go round, a settled wreck at exactly zero velocity, a light hit shakes and a crash-level one wrecks, no contact with a standing or braking player, the lamps follow the cars' states, the wheels roll with the cars' speed, a headlight flash only at a player coming at the car, honks)" % [
			"PASS" if ok else "FAIL"])
		quit(0 if ok else 1)
		return
	quit()

static func road_lane_w() -> float:
	var road := TrackRoad.load_json(GamePaths.road_json("AL1"))
	return road.grid_lane_width() if road != null else 5.0

static func _pbs(id: String) -> Dictionary:
	var p := GamePaths.car_json(id)
	if not FileAccess.file_exists(p): return {}
	return JSON.parse_string(FileAccess.get_file_as_string(p))

## Overlapping driving traffic cars (crash boxes) this tick. `log` (--overlaps): a line per overlapping pair (tick `tick`).
static func _overlaps(tr: Traffic, log := false, tick := 0) -> int:
	var n := 0
	var list: Array = tr.cars.duplicate()
	list.sort_custom(func(a: TrafficCar, b: TrafficCar) -> bool: return a.x < b.x)
	for i in list.size():
		var a: TrafficCar = list[i]
		for k in range(i + 1, list.size()):
			var b: TrafficCar = list[k]
			if b.x - a.x > 12.0: break
			if a.state == TrafficCar.State.WRECK and b.state == TrafficCar.State.WRECK: continue
			if CarCollision.contact(a.shell, b.shell) != null:
				n += 1
				if log: print("    overlap tick %d: %s | %s" % [tick, _desc(tr, a), _desc(tr, b)])
	return n

## One traffic car for the overlap log: spawn number, model, state, lanes, place, speeds, what it does.
static func _desc(tr: Traffic, c: TrafficCar) -> String:
	var near := INF
	for p: TrafficCar in tr.proxies.values(): near = minf(near, absf(p.x - c.x))
	var ld := "-"
	if c.lead != null: ld = "racer" if c.lead.racer else "#%d" % c.lead.serial
	return "#%d %s dir %+d st %d lane %d->%d x %.1f d %+.2f tgt %+.2f v %.1f vd %+.2f acc %+.1f sig %.1f pass %d/%d back %s abort %s go %s lead %s %.1f shaken %.1f slide %+.2f crashed %s frozen %s racer %.0f m" % [
		c.serial, c.model, c.dir, c.state, c.lane, c.lane_to, c.x, c.d, c.tgt_d, c.v, c.vd, c.acc, c.sig_wait,
		c.pass_lane, c.pass_home, c.pass_back, c.pass_abort, c.go_around, ld, c.lead_gap, c.shaken_t, c.slide, c.shell.crashed, c.frozen, near]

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
			if e.a == player or e.b == player: pai.contact(e.j_ai)
	return col.last_events

## The traffic manager for the player's car on `road`, its window filled as main.gd does: at the track's load and again at
## the race start (main._reset; the racers' proxies must survive that). `scripted`: no spawning of its own.
static func _traffic(player: CarModel, road: TrackRoad, scripted: bool, own_ := 0.0, onc_ := 0.0, seed_ := -1) -> Traffic:
	var tr := Traffic.new(); tr.draw = false; tr.scripted = scripted
	if seed_ >= 0: tr.seed_ = seed_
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
				# (a car leaves at x_max + 1 m: its last place may lie a tick's way, up to 1.5 m, before that)
				if p.x > tr.x_min + 2.0 and p.x < tr.x_max - 2.0: vanish += 1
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
	var road := TrackRoad.load_json(GamePaths.road_json(t))
	var pbs := _pbs(PLAYER)
	if road == null or pbs.is_empty():
		print("SKIP flow %s (missing gamedata/tracks/%s or gamedata/cars/%s.json)" % [t, t, PLAYER]); return {ok = false}
	var player := CarModel.new(); player.load_pbs(pbs); player.set_track(road)
	Opponent.put(player, road, TrackRoad.GRID_PLAYER_SLOT, 8)          # a single race's grid (main.gd _player_grid)
	var pai := AiDriver.new(); pai.rubber = false
	pai.setup(player, road, AiDriver.STRENGTH_DEFAULT); pai.start_here()
	var tr := _traffic(player, road, false, own_, onc_, seed)
	var start_ok := _start_area(tr, t) if not load else true
	var rs := RaceStart.new(); rs.enabled = true; rs.reset(player)    # the countdown and the start camera
	var col := CarCollision.new()
	var w := Watch.new(); w.step(tr, true)
	var nan := false; var over := 0; var hits := 0; var hit_ticks := 0; var crashes := 0
	var ticks := 0; var limit := int(secs * CarModel.TICK)
	var usec := 0; var usec_max := 0; var cars_sum := 0; var cars_max := 0
	var stop := pai.stop_node - 40
	var hist := [0, 0, 0, 0, 0]      # time headway < 1.5 s, < 3, < 5, < 10, more or no car ahead within Traffic.LOOK
	var one_way := not tr.has_onc     # CY: every lane the player's direction
	var against := 0; var lanes := {}; var nl_max := 0
	for k in tr.nl.size(): nl_max = maxi(nl_max, tr.nl[k])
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
		over += _overlaps(tr, trace_over, ticks)
		if _nan(tr) or is_nan(player.pos.x): nan = true; break
		cars_sum += tr.cars.size(); cars_max = maxi(cars_max, tr.cars.size())
		if one_way:
			for c: TrafficCar in tr.cars:
				if c.dir < 0 or (c.state != TrafficCar.State.WRECK and c.vx < -0.5): against += 1
				lanes[c.lane] = true
		if ticks % int(CarModel.TICK) == 0: _headways(tr, hist)
		if player.segment >= stop: break
	var s := tr.stats
	var ok := start_ok and not nan and over == 0 and w.appear == 0 and w.vanish == 0 and int(s.spawn_in_view) == 0
	if one_way:
		var ow_ok := against == 0 and lanes.size() == nl_max
		print("  one-way %s: car-ticks against the road %d, lanes with traffic %d of %d%s" % [t, against, lanes.size(), nl_max,
			"" if ow_ok else "  FAIL"])
		ok = ok and ow_ok
	print("%s %s %.1f + %.1f oncoming per km, %.0f s (player at node %d): cars %.1f (max %d), spawns %d (start fill %d), despawns %d; in view from tick 0: appeared %d, vanished %d (manager %d); road end %d (in view %d / %d); new cars beyond %.0f m in a camera's line %d (nearest %.0f m)" % [
		"load" if load else "flow", t, own_, onc_, ticks / CarModel.TICK, player.segment, float(cars_sum) / maxi(ticks, 1), cars_max,
		s.spawns, s.start_fill, s.despawns, w.appear, w.vanish, s.spawn_in_view, s.end_removed, s.end_in_view, w.end_vanish,
		Traffic.VIEW_DIST, w.far, w.far_min])
	print("  lane changes %d, overtakes %d, passes %d (1+1 %d, aborted %d), go-arounds %d, stops %d, honks %d, flashes %d, wrecks %d" % [
		s.lane_changes, s.overtakes, s.passes, s.passes_11, s.aborts, s.go_arounds, s.stops, s.horns, s.flashes, s.wrecks])
	print("  pass checks %d: lane %d, gap %d, sight %d refused" % [s.pass_tries, s.pass_no_lane, s.pass_no_gap, s.pass_no_sight])
	print("  player: contacts with traffic %d (ticks %d), crashes %d, recoveries %d; overlaps %d%s%s" % [hits, hit_ticks, crashes,
		pai.recoveries, over, "  NaN" if nan else "", "" if ok else "  FAIL"])
	var hn := maxi(hist[0] + hist[1] + hist[2] + hist[3] + hist[4], 1)
	print("  time headways (%d samples): < 1.5 s %.0f %%, 1.5 ... 3 s %.0f %%, 3 ... 5 s %.0f %%, 5 ... 10 s %.0f %%, more / none %.0f %%; within 3 s %.0f %%" % [
		hn, 100.0 * hist[0] / hn, 100.0 * hist[1] / hn, 100.0 * hist[2] / hn, 100.0 * hist[3] / hn, 100.0 * hist[4] / hn,
		100.0 * (hist[0] + hist[1]) / hn])
	print("  time per tick: player AI + traffic + collisions %.3f ms (max %.2f), the traffic alone %.3f ms (max %.2f)" % [
		usec / 1000.0 / maxi(ticks, 1), usec_max / 1000.0, tr.usec / 1000.0, tr.usec_max / 1000.0])
	var out := {ok = ok, lane_changes = s.lane_changes, overtakes = s.overtakes, passes = s.passes, horns = s.horns}
	tr.free()
	return out

## Time headways of the driving traffic cars (faster than 5 m/s) into `hist`: the gap to the car ahead in its lane (its
## leader, Traffic._perceive; only one of its own direction) / its speed.
static func _headways(tr: Traffic, hist: Array) -> void:
	for c: TrafficCar in tr.cars:
		if c.state != TrafficCar.State.DRIVE or c.v < 5.0: continue
		var h := INF
		if c.lead != null and c.lead.vx * c.dir > 0.0: h = c.lead_gap / c.v
		hist[0 if h < 1.5 else (1 if h < 3.0 else (2 if h < 5.0 else (3 if h < 10.0 else 4)))] += 1

## A wreck standing on the line between the two lanes of the player's direction (AL1 node OVT_NODE + 40), in neither
## lane's band: cars come up in both lanes, the one in the left lane wants to keep right. A lane change must not sweep
## through the wreck (the flow's overlap on this branch: a car changed lanes across a wreck between the lanes, which
## neither lane's leader search saw). No overlap, no contact, every car past it.
func _between_scene() -> Dictionary:
	var road := TrackRoad.load_json(GamePaths.road_json("AL1"))
	if road == null or _pbs(PLAYER).is_empty():
		print("SKIP between (missing AL1 or %s)" % PLAYER); return {ok = false}
	var player := _bystander(road, OVT_NODE + 120, 25.0)
	var tr := _traffic(player, road, true)
	var col := CarCollision.new()
	_step(null, player, tr, col)
	var n0 := OVT_NODE + 40
	var xb: float = tr.cs[n0]
	var right: int = tr.nl[n0] - 1
	var wreck := tr.spawn_at(xb, right, 1, 0.0, "JETTA")
	if wreck == null: print("between: no wreck  FAIL"); return {ok = false}
	wreck.d = 0.5 * (tr._lane_d(right - 1, n0, xb) + tr._lane_d(right, n0, xb)); wreck.tgt_d = wreck.d
	tr._place(wreck, true)
	tr.make_wreck(wreck)
	# a slow car in the left lane beyond the wreck: the cars behind it in that lane want the right lane, across the wreck
	var slow := tr.spawn_at(xb + 60.0, right - 1, 1, 12.0, "VANDURA", 0.45)
	var cars: Array = []
	for k in 4:
		var c := tr.spawn_at(xb - 90.0 - 40.0 * k, right - 1 if k < 3 else right, 1, 24.0, ["BMW", "PICKUP", "WAGON", "CRX"][k], 1.05)
		if c != null: cars.append(c)
	var hits := 0; var over := 0; var ticks := 0; var nan := false; var past := {}
	while ticks < int(SCENE_SECS * CarModel.TICK):
		var ev := _step(null, player, tr, col)
		ticks += 1
		for e: Dictionary in ev:
			for c: TrafficCar in cars:
				if e.a == c.shell or e.b == c.shell: hits += 1
		over += _overlaps(tr, trace_over, ticks)
		if _nan(tr): nan = true; break
		for c: TrafficCar in cars:
			if c.shell.track == road and c.x - c.hl > wreck.x + wreck.hl + 5.0: past[c] = true
		if past.size() == cars.size() and ticks > 60: break
	var ok := not nan and hits == 0 and over == 0 and cars.size() == 4 and slow != null and past.size() == cars.size()
	print("wreck between the lanes AL1 node %d (d %+.2f): %d cars, past it %d within %.1f s, lane changes %d, contacts %d, overlaps %d%s%s" % [
		n0, wreck.d, cars.size(), past.size(), ticks / CarModel.TICK, tr.stats.lane_changes, hits, over, "  NaN" if nan else "",
		"" if ok else "  FAIL"])
	var out := {ok = ok}
	tr.free()
	return out

## A racer's car hits a traffic car on AL1's 1 + 1 straight (PASS_NODE - 60), a follower HIT_FOLLOW m behind the hit car.
## The racer is driven kinematically until the first contact, then brakes (its physics): `kind` "side" drifts into the
## car from the oncoming lane at HIT_SIDE_V m/s across, level with it at its speed; "rear" runs into it from behind
## HIT_REAR_DV m/s faster; "crash" HIT_CRASH_DV m/s faster (car_collision.gd's crash). Light hits: shaken, no wreck, by
## the end back in its lane (within 0.2 m of its centre), driving, hazard lights off; no contact of the follower with it,
## no overlap, no NaN. Printed: the hardest impulse, how far it was pushed out of its lane, its heading disturbance, its
## lowest speed. Crash: a wreck.
func _hit_scene(kind: String) -> Dictionary:
	var road := TrackRoad.load_json(GamePaths.road_json("AL1"))
	if road == null or _pbs(PLAYER).is_empty():
		print("SKIP hit %s (missing AL1 or %s)" % [kind, PLAYER]); return {ok = false}
	var n0 := PASS_NODE - 60
	var player := _bystander(road, n0, 25.0)
	var tr := _traffic(player, road, true)
	var col := CarCollision.new()
	_step(null, player, tr, col)
	var lane: int = tr.lo[n0]
	var x0: float = tr.cs[n0] + 60.0
	var fac := HIT_V / tr.limit_w(x0)
	var c := tr.spawn_at(x0, lane, 1, HIT_V, "JETTA", fac)
	var f := tr.spawn_at(x0 - HIT_FOLLOW, lane, 1, HIT_V, "BMW", fac)
	if c == null or f == null: print("hit %s: no cars  FAIL" % kind); tr.free(); return {ok = false}
	c.pass_cool = 1e9; f.pass_cool = 1e9
	var xp := c.x; var lat := c.d; var vr := HIT_V; var vlat := 0.0
	match kind:
		"side": lat = tr._lane_d(lane - 1, n0, xp); vlat = HIT_SIDE_V
		"rear": xp = c.x - 12.0; vr = HIT_V + HIT_REAR_DV
		_: xp = c.x - 30.0; vr = HIT_V + HIT_CRASH_DV
	var hit_at := -1; var ticks := 0; var nan := false; var over := 0; var fhits := 0
	var j_max := 0.0; var crash := false; var shaken := false; var off_max := 0.0; var yaw_max := 0.0; var v_min := INF
	while ticks < int((HIT_SECS + 3.0) * CarModel.TICK):
		if hit_at < 0:
			xp += vr / CarModel.TICK; lat += vlat / CarModel.TICK
			_cruise(player, tr, xp, lat, vr)
			var h := player.heading
			player.vel += Vector2(-cos(h), sin(h)) * vlat / CarModel.POS_SCALE
			player.v_lat = player.vel.dot(Vector2(cos(h), -sin(h)))
		else:
			player.drive_tick(0.0, 0, 255)
		var ev := _step(null, player, tr, col)
		ticks += 1
		for e: Dictionary in ev:
			var pc: bool = (e.a == player and e.b == c.shell) or (e.b == player and e.a == c.shell)
			if pc:
				if hit_at < 0: hit_at = ticks
				j_max = maxf(j_max, float(e.j)); crash = crash or bool(e.crash)
			if (e.a == f.shell and e.b == c.shell) or (e.b == f.shell and e.a == c.shell): fhits += 1
		over += _overlaps(tr, trace_over, ticks)
		if _nan(tr): nan = true; break
		if hit_at >= 0 and c.shell.track == road:
			shaken = shaken or c.shaken_t > 0.0
			if c.state != TrafficCar.State.WRECK:
				off_max = maxf(off_max, absf(c.d - tr._lane_d(c.lane, c.seg, c.x)))
				yaw_max = maxf(yaw_max, absf(c.yaw_off)); v_min = minf(v_min, c.v)
			if ticks > hit_at + int(HIT_SECS * CarModel.TICK): break
	var wreck := c.shell.track == road and c.state == TrafficCar.State.WRECK
	var back := c.shell.track == road and c.state == TrafficCar.State.DRIVE and absf(c.d - tr._lane_d(c.lane, c.seg, c.x)) < 0.2 \
		and not c.hazard and c.v > 0.5 * HIT_V
	var ok := not nan and hit_at >= 0
	if kind == "crash": ok = ok and crash and wreck
	else: ok = ok and not crash and shaken and not wreck and back and fhits == 0 and over == 0 and j_max >= Traffic.HIT_J
	print("hit %s AL1 node %d at %.0f m/s: impulse %.2f%s, shaken %s, wreck %s; pushed out of its lane %.2f m, heading off %.1f deg, lowest speed %.1f m/s; at the end %s (lane %+.2f m off, %.1f m/s, hazard %s); follower contacts %d, overlaps %d%s%s" % [
		kind, n0, HIT_V, j_max, " CRASH" if crash else "", shaken, wreck, off_max, rad_to_deg(yaw_max), v_min if v_min < INF else -1.0,
		"back in its lane" if back else ("a wreck" if wreck else "NOT back"), c.d - tr._lane_d(c.lane, c.seg, c.x), c.v, c.hazard,
		fhits, over, "  NaN" if nan else "", "" if ok else "  FAIL"])
	tr.free()
	return {ok = ok}

## Racers spread far apart along AL1 (SPREAD_AT: four windows), every one driven by an AiDriver (traffic in its racecraft), the default
## densities, the windows filled at the start as main.gd's race start does (Traffic.reset_window with every racer, not a
## race start's grid rules: none here). Checked: every racer has traffic in its own window at the start (per direction
## printed), nothing appears or vanishes in the player's view (Watch), no new car within NOSE_M ahead of a racer or
## NOSE_BEHIND_M behind it (in any lane; every spawn: the fill, the window ends, the fill of a racer put elsewhere), no
## overlap, no NaN. At SPREAD_JUMP_T one racer is put SPREAD_JUMP_M further on: its window is filled anew (counted).
## Printed: the windows (merged), the cars, the traffic's time per tick, racer contacts with traffic.
func _spread_scene() -> Dictionary:
	var road := TrackRoad.load_json(GamePaths.road_json("AL1"))
	var pbs := _pbs(PLAYER)
	if road == null or pbs.is_empty():
		print("SKIP spread (missing AL1 or %s)" % PLAYER); return {ok = false}
	var tr := Traffic.new(); tr.draw = false
	var dens := own if own >= 0.0 else Traffic.own_default("AL1")
	tr.density_own = dens; tr.density_onc = onc
	if seed >= 0: tr.seed_ = seed
	tr.set_road(road)
	var lat := road.grid_lane_width() * 0.5
	var cars: Array = []; var ais: Array = []
	for x: float in SPREAD_AT:
		var c := CarModel.new(); c.load_pbs(pbs); c.set_track(road)
		_put_at(c, road, tr._seg_of(x), lat)
		var ai := AiDriver.new(); ai.rubber = false
		ai.setup(c, road, AiDriver.STRENGTH_DEFAULT); ai.start_here(); ai.traffic_on = true
		cars.append(c); ais.append(ai)
	var player: CarModel = cars[SPREAD_PLAYER]
	var base: Array = []               # per racer: the other racers (ai_view adds the traffic to a copy)
	for i in cars.size():
		var others := cars.duplicate(); others.remove_at(i)
		base.append(others)
		(ais[i] as AiDriver).rc.others = others; (ais[i] as AiDriver).rc.players = []
	tr.reset_window(player, false, cars)
	var px0: float = tr.proxies[player].x
	# traffic in every racer's window (cars of its window per direction)
	var per := []; var empty := 0
	for c: CarModel in cars:
		var p: TrafficCar = tr.proxies[c]
		var n_own := 0; var n_onc := 0
		for t: TrafficCar in tr.cars:
			if t.x >= p.x - Traffic.WINDOW_BEHIND and t.x <= p.x + Traffic.WINDOW_AHEAD:
				if t.dir > 0: n_own += 1
				else: n_onc += 1
		if n_own + n_onc == 0: empty += 1
		per.append("%.0f m: %d + %d" % [p.x, n_own, n_onc])
	var nose := [0, 0]                 # violations: [at the start's fill, later]
	var nose_min := [INF]              # (an array: the lambda below changes it)
	var known := {}
	var check_nose := func(first: bool) -> void:
		for t: TrafficCar in tr.cars:
			if known.has(t.serial): continue
			known[t.serial] = true
			for c: CarModel in cars:
				var p: TrafficCar = tr.proxies[c]
				var a := (t.x - p.x) * float(p.dir)
				if a > 0.0: nose_min[0] = minf(nose_min[0], a)
				if a > -NOSE_BEHIND_M and a < NOSE_M: nose[0 if first else 1] += 1
	check_nose.call(true)
	var col := CarCollision.new()
	var w := Watch.new(); w.step(tr, true)
	var over := 0; var nan := false; var hits := 0; var ticks := 0
	var usec := 0; var usec_max := 0; var cars_sum := 0; var cars_max := 0; var win_sum := 0; var win_max := 0
	var covers0: int = tr.stats.covers; var jumped := false
	while ticks < int(SPREAD_SECS * CarModel.TICK):
		if not jumped and ticks == int(SPREAD_JUMP_T * CarModel.TICK):
			var c: CarModel = cars[SPREAD_JUMPER]
			_put_at(c, road, tr._seg_of(tr.proxies[c].x + SPREAD_JUMP_M), lat)
			(ais[SPREAD_JUMPER] as AiDriver).start_here()
			jumped = true
		for i in cars.size():
			var ai: AiDriver = ais[i]
			tr.ai_view(ai.rc, base[i], (cars[i] as CarModel).segment)
			ai.tick()
		var t0 := Time.get_ticks_usec()
		tr.tick(player, cars)
		var du := Time.get_ticks_usec() - t0
		usec += du; usec_max = maxi(usec_max, du)
		col.step(cars + tr.collide_cars(cars))
		tr.after_collisions(col.last_events)
		for e: Dictionary in col.last_events:
			for i in cars.size():
				if e.a == cars[i] or e.b == cars[i]:
					(ais[i] as AiDriver).contact(e.j_ai)
					if cars.has(e.a) != cars.has(e.b): hits += 1
		ticks += 1
		check_nose.call(false)
		w.step(tr, false)
		over += _overlaps(tr, trace_over, ticks)
		if _nan(tr): nan = true; break
		var nw: int = tr._spans(tr._racers).size()
		cars_sum += tr.cars.size(); cars_max = maxi(cars_max, tr.cars.size()); win_sum += nw; win_max = maxi(win_max, nw)
	var s := tr.stats
	var covers: int = int(s.covers) - covers0
	var ok: bool = not nan and over == 0 and empty == 0 and int(nose[0]) + int(nose[1]) == 0 and w.appear == 0 and w.vanish == 0 \
		and int(s.spawn_in_view) == 0 and covers >= 1
	print("spread AL1, %d racers (the player at %.0f m), %.1f + %.1f oncoming per km, %.0f s: traffic in each racer's window at the start (own + oncoming) %s; racers with none %d" % [
		cars.size(), px0, dens, onc, ticks / CarModel.TICK, ", ".join(per), empty])
	print("  windows %.2f (max %d), cars %.1f (max %d), spawns %d (start fill %d, window fills %d: %d cars), despawns %d; in the player's view appeared %d, vanished %d (manager %d); new cars near a racer's nose (%.0f m ahead / %.0f m behind) %d at the start, %d later (nearest ahead %.0f m); overlaps %d; racer / traffic contacts %d, wrecks %d%s%s" % [
		float(win_sum) / maxi(ticks, 1), win_max, float(cars_sum) / maxi(ticks, 1), cars_max, s.spawns, s.start_fill, covers, s.cover_fill,
		s.despawns, w.appear, w.vanish, s.spawn_in_view, NOSE_M, NOSE_BEHIND_M, nose[0], nose[1], nose_min[0], over, hits, s.wrecks,
		"  NaN" if nan else "", "" if ok else "  FAIL"])
	print("  the traffic's tick %.3f ms (worst %.2f ms)" % [usec / 1000.0 / maxi(ticks, 1), usec_max / 1000.0])
	tr.free()
	return {ok = ok, horns = s.horns}

## A car standing on the road at node n, lateral lat, heading along the road.
static func _put_at(c: CarModel, road: TrackRoad, n: int, lat: float) -> void:
	var st := road.start(n, lat)
	c.pos = st.pos; c.heading = st.heading; c.segment = st.segment; c.place_on_road()
	c.vel = Vector2.ZERO; c.v_long = 0.0; c.v_lat = 0.0; c.yaw = 0.0
	c.prev_pos = c.pos; c.prev_heading = c.heading; c.prev_height = c.height; c.prev_road_height = c.road_height
	c.prev_pitch = c.pitch; c.prev_roll = c.roll

## A standing player car beside the road (d = +25 m: the window's centre, out of every lane) at node n.
static func _bystander(road: TrackRoad, n: int, lat: float) -> CarModel:
	var pbs := _pbs(PLAYER)
	var p := CarModel.new(); p.load_pbs(pbs); p.set_track(road)
	var s := road.start(n, lat)
	p.pos = s.pos; p.heading = s.heading; p.segment = n; p.place_on_road()
	p.prev_pos = p.pos; p.prev_heading = p.heading
	return p

func _pass_scene() -> Dictionary:
	var road := TrackRoad.load_json(GamePaths.road_json("AL1"))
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
	var eng := {ok = true, max = 0, ticks = 0, why = ""}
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
		if slow != null and not _engine_pick_ok(tr, slow, eng): break
		if passed_at > 0 and ticks > passed_at + 90: break
	var ok := not nan and over == 0 and hits == 0 and int(tr.stats.passes_11) >= 1
	ok = _engine_report(eng) and ok
	print("pass AL1 node %d (1 + 1): passes on the oncoming lane %d (1+1 %d) at %.1f s, aborted %d, contacts %d, overlaps %d%s%s" % [
		PASS_NODE, tr.stats.passes, tr.stats.passes_11, passed_at / CarModel.TICK if passed_at > 0 else -1.0, tr.stats.aborts,
		hits, over, "  NaN" if nan else "", "" if ok else "  FAIL"])
	if slow != null and fast != null:
		print("  fast car %.0f m ahead of the slow one at the end (%.1f / %.1f m/s)" % [(fast.x - slow.x), fast.v, slow.v])
	var out := {ok = ok, horns = tr.stats.horns}
	tr.free()
	return out

## The traffic's engine voices (Traffic.engine_pick, the logic _engines() plays; no audio headless), every tick of the
## pass scene, the listener on the slow car (the player stands too far away): at most ENGINE_VOICES cars, each within
## ENGINE_RANGE, driving (no wreck), in the manager's list, its voice index consistent. Recorded into `eng`; false stops
## the scene.
func _engine_pick_ok(tr: Traffic, at: TrafficCar, eng: Dictionary) -> bool:
	var ear := tr._engine_pos(at) + Vector3(0.0, 1.0, 0.0)
	var n := tr.engine_pick(ear)
	var seen := 0
	for k in Traffic.ENGINE_VOICES:
		var c: TrafficCar = tr.eng_car[k]
		if c == null: continue
		seen += 1
		if c.eng_voice != k or not tr.cars.has(c) or c.state == TrafficCar.State.WRECK:
			eng.why = "voice %d: inconsistent car" % k
		elif tr._engine_pos(c).distance_to(ear) >= Traffic.ENGINE_RANGE:
			eng.why = "voice %d: out of range" % k
	if seen != n or n > Traffic.ENGINE_VOICES: eng.why = "%d voiced, %d counted" % [seen, n]
	eng.max = maxi(int(eng.max), n)
	if n > 0: eng.ticks = int(eng.ticks) + 1
	if eng.why != "": eng.ok = false
	return bool(eng.ok)

## The engine line of the pass scene: the pick (above) held every tick and voiced a car at least once; the virtual
## gearbox from 0 to 50 m/s and back (Traffic.engine_shift, one step per 0.1 m/s): idle when standing, rpm within idle
## ... ENGINE_MAX_RPM, every gear up once and down once (no hunting); the banks by model.
func _engine_report(eng: Dictionary) -> bool:
	var g := 0; var shifts := 0; var bad := ""
	var top := Traffic.ENGINE_GEARS.size() - 1
	if Traffic.engine_rpm(0.0, Traffic.engine_gear(0.0)) != Traffic.ENGINE_IDLE_RPM: bad = "no idle when standing"
	for i in 1001:
		var v := 50.0 * (1.0 - absf(i - 500) / 500.0)
		var g2 := Traffic.engine_shift(v, g)
		if g2 != g: shifts += 1
		g = g2
		var r := Traffic.engine_rpm(v, g)
		if r < Traffic.ENGINE_IDLE_RPM or r > Traffic.ENGINE_MAX_RPM: bad = "rpm %.0f at %.1f m/s" % [r, v]
	if shifts != 2 * top: bad = "%d shifts for %d gears up and down (hunting)" % [shifts, top]
	if Traffic.engine_bank("PICKUP") != Traffic.ENGINE_BANK_VIPER or Traffic.engine_bank("VANDURA") != Traffic.ENGINE_BANK_VIPER \
			or Traffic.engine_bank("PROBE") != Traffic.ENGINE_BANK_VETTE:
		bad = "banks by model"
	var ok := bool(eng.ok) and int(eng.ticks) > 0 and bad == ""
	print("  engine voices: at most %d (limit %d), voiced %d ticks%s; gearbox %d shifts 0 -> 50 -> 0 m/s%s%s" % [eng.max,
		Traffic.ENGINE_VOICES, eng.ticks, "" if eng.why == "" else " (" + String(eng.why) + ")", shifts,
		"" if bad == "" else " (" + bad + ")", "" if ok else "  FAIL"])
	return ok

## Overtakes by lane change: on AL1's stretch with two lanes in the player's direction a slow car in the right lane and
## three faster cars behind it in that lane; the player stands beside the road (the window's centre). They change to the
## left lane, get ahead of the slow car (Traffic.stats.overtakes) and keep clear of it.
func _overtake_scene() -> Dictionary:
	var road := TrackRoad.load_json(GamePaths.road_json("AL1"))
	if road == null or _pbs(PLAYER).is_empty():
		print("SKIP overtake (missing AL1 or %s)" % PLAYER); return {ok = false}
	var player := _bystander(road, OVT_NODE + 60, 25.0)
	var tr := _traffic(player, road, true)
	var col := CarCollision.new()
	_step(null, player, tr, col)
	var x0: float = tr.cs[OVT_NODE]
	var right: int = tr.nl[OVT_NODE] - 1
	var slow := tr.spawn_at(x0 + 150.0, right, 1, 18.0, "VANDURA", 0.55)
	var fast: Array = []
	for k in 3:
		var c := tr.spawn_at(x0 + 80.0 - 55.0 * k, right, 1, 26.0, ["PROBE", "BMW", "CRX"][k], 1.1 - 0.03 * k)
		if c != null: fast.append(c)
	var over := 0; var hits := 0; var ticks := 0; var nan := false; var ahead := {}
	while ticks < int(SCENE_SECS * CarModel.TICK):
		var ev := _step(null, player, tr, col)
		ticks += 1
		hits += ev.size()
		over += _overlaps(tr)
		if _nan(tr): nan = true; break
		for c: TrafficCar in fast:
			if c.shell.track == road and slow.shell.track == road and c.x - c.hl > slow.x + slow.hl: ahead[c] = true
		if ahead.size() == fast.size() or slow.shell.track != road: break
	var s := tr.stats
	var ok := not nan and over == 0 and hits == 0 and fast.size() == 3 and ahead.size() == 3 and int(s.overtakes) >= 1 and int(s.lane_changes) >= 2
	print("overtake AL1 node %d (2 lanes in the player's direction): %d of %d faster cars ahead of the slow one within %.1f s, overtakes %d, lane changes %d, passes on the oncoming lane %d, contacts %d, overlaps %d%s%s" % [
		OVT_NODE, ahead.size(), fast.size(), ticks / CarModel.TICK, s.overtakes, s.lane_changes, s.passes, hits, over,
		"  NaN" if nan else "", "" if ok else "  FAIL"])
	var out := {ok = ok, horns = s.horns}
	tr.free()
	return out

## The lamps follow the cars' states (TrafficLights.step_car; see 6c above).
func _lamp_scene() -> Dictionary:
	var road := TrackRoad.load_json(GamePaths.road_json("AL1"))
	if road == null or _pbs(PLAYER).is_empty():
		print("SKIP lamps (missing AL1 or %s)" % PLAYER); return {ok = false}
	var player := _bystander(road, OVT_NODE + 60, 25.0)
	var tr := _traffic(player, road, true)
	var col := CarCollision.new()
	_step(null, player, tr, col)
	var x0: float = tr.cs[OVT_NODE]
	var right: int = tr.nl[OVT_NODE] - 1
	var slow := tr.spawn_at(x0 + 150.0, right, 1, 15.0, "VANDURA", 0.5)
	var fast := tr.spawn_at(x0 + 80.0, right, 1, 26.0, "PROBE", 1.1)
	var third: TrafficCar = null
	var dt := 1.0 / CarModel.TICK
	var bad: PackedStringArray = []
	# the lane change
	var sig_ticks := 0; var lit := 0; var edges := 0; var was := false; var first_lit := false; var moved_before := false; var d0 := 0.0
	for _i in int(30.0 * CarModel.TICK):
		_step(null, player, tr, col)
		for c: TrafficCar in tr.cars: TrafficLights.step_car(c, dt, 0.0)
		if fast.indicator < 0 and not fast.hazard:
			if sig_ticks == 0: first_lit = fast.lamp_ind.x > 0.0; d0 = fast.d
			if sig_ticks < int(0.5 * CarModel.TICK) and absf(fast.d - d0) > 0.3: moved_before = true
			sig_ticks += 1
			var on := fast.lamp_ind.x > 0.5
			if on: lit += 1
			if on and not was: edges += 1
			was = on
			if fast.lamp_ind.y > 0.0: bad.append("right indicator lit in a change to the left")
		elif sig_ticks > 0: break
	var secs := sig_ticks * dt
	var hz := TrafficLights.blink_hz(fast.serial)
	if sig_ticks == 0: bad.append("no lane change")
	elif not first_lit: bad.append("the indicator did not start lit")
	if moved_before: bad.append("moved sideways before signalling")
	if absf(edges - secs * hz) > 1.0 or lit == 0 or lit == sig_ticks: bad.append("blinks %d in %.1f s (%.2f Hz)" % [edges, secs, hz])
	# a wreck ahead: hazard lights there, brake lamps behind it
	third = tr.spawn_at(slow.x - 110.0, slow.lane, 1, 24.0, "WAGON", 1.0)
	tr.make_wreck(slow)
	var hz_on := 0; var hz_off := 0; var brk := 0; var rel := 0; var since := 0; var brakes := 0
	for i in int(12.0 * CarModel.TICK):
		_step(null, player, tr, col)
		for c: TrafficCar in tr.cars: TrafficLights.step_car(c, dt, 0.0)
		if i * dt > 0.2 and slow.lamp_ind.x != slow.lamp_ind.y: bad.append("hazard lights not alike")
		if slow.lamp_ind.x > 0.5: hz_on += 1
		else: hz_off += 1
		if third == null: break
		if third.brake: brakes += 1; since = 0
		else: brakes = 0; since += 1
		if brakes * dt > CarLights.FADE_TIME + dt:
			brk += 1
			if third.lamp_brake < 1.0: bad.append("brake lamps not lit while braking")
		if since * dt > TrafficLights.BRAKE_HOLD + CarLights.FADE_TIME + 2.0 * dt:
			rel += 1
			if third.lamp_brake > 0.0: bad.append("brake lamps lit without braking")
	if hz_on < 60 or hz_off < 60: bad.append("hazard lights lit %d, dark %d ticks" % [hz_on, hz_off])
	if third == null or brk == 0: bad.append("the car behind the wreck never braked")
	var seen := {}
	for b in bad: seen[b] = true
	var ok := seen.is_empty()
	print("lamps AL1 node %d: lane change with %d blinks in %.1f s (%.2f Hz), wreck's hazard lights lit %d / dark %d ticks, brake lamps checked %d ticks lit, %d dark%s" % [
		OVT_NODE, edges, secs, hz, hz_on, hz_off, brk, rel, "" if ok else "  FAIL: " + "; ".join(PackedStringArray(seen.keys()))])
	tr.free()
	return {ok = ok}

## The wheels: on every model, and rolling with the cars' speed (TrafficWheels.tick / state; see 6d above).
func _wheel_scene() -> Dictionary:
	var road := TrackRoad.load_json(GamePaths.road_json("AL1"))
	if road == null or _pbs(PLAYER).is_empty():
		print("SKIP wheels (missing AL1 or %s)" % PLAYER); return {ok = false}
	var bad := {}
	for mdl: String in Traffic.MODELS:
		var m := CarMesh.create(mdl)
		if m == null: bad[mdl + " missing"] = true; continue
		var mi := m.find_child("wheels_mesh", true, false) as MeshInstance3D
		if mi == null or m.wheels.size() != 4: bad[mdl + " without 3D wheels"] = true
		elif mi.mesh.get_aabb().position.y > 0.0 or mi.mesh.get_aabb().position.y < -0.02: bad[mdl + " wheels not on the road"] = true
		m.free()
	var own := _own_models(bad)
	var player := _bystander(road, OVT_NODE + 60, 25.0)
	var tr := _traffic(player, road, true)
	var col := CarCollision.new()
	_step(null, player, tr, col)
	var x0: float = tr.cs[OVT_NODE]
	var right: int = tr.nl[OVT_NODE] - 1
	var own_car := tr.spawn_at(x0 + 50.0, right, 1, 20.0, "PICKUP", 0.8)
	var onc_car := tr.spawn_at(x0 + 400.0, 0, -1, 15.0, "CRX", 0.8)
	var stand := tr.spawn_at(x0 + 500.0, right, 1, 0.0, "JETTA", 1.0)          # held by a wreck right in front of it
	var block := tr.spawn_at(x0 + 506.5, right, 1, 0.0, "WAGON", 1.0, 0.5)
	if stand == null or block == null: print("wheels: no place for the standing car  FAIL"); tr.free(); return {ok = false}
	tr.make_wreck(block)
	var dt := 1.0 / CarModel.TICK
	var turns := 0.0; var steps := 0; var still := 0
	for i in int(10.0 * CarModel.TICK):
		if i == int(8.0 * CarModel.TICK): tr.make_wreck(own_car)
		_step(null, player, tr, col)
		for c: TrafficCar in [own_car, onc_car, stand]:
			var a := TrafficWheels.state(c, 0.0, dt); var b := TrafficWheels.state(c, 1.0, dt)
			var w := TrafficWheels.dims(c.model)
			for k in 2:
				var da := wrapf((b.x - a.x) if k == 0 else (b.y - a.y), -PI, PI)
				var want := wrapf(c.v * dt / w[1 + 2 * k], -PI, PI)
				if absf(wrapf(da - want, -PI, PI)) > 0.001: bad["turn %.3f rad per tick instead of %.3f (%s)" % [da, want, c.model]] = true
				if (c.v == 0.0 or c.state == TrafficCar.State.WRECK) and da != 0.0: bad[c.model + " stands, its wheels turn"] = true
			if c == own_car and c.v > 0.0: turns = c.roll / w[1] / TAU; steps += 1
		if stand.v == 0.0: still += 1
	if steps < 200 or turns <= 0.0 or onc_car.roll <= 0.0: bad["no forward roll"] = true
	if still < 30: bad["no standing car (%d ticks)" % still] = true
	var ok := bad.is_empty()
	print("wheels: %d models, %d own ones; AL1 node %d: %.1f turns in %.1f s, the oncoming car %.0f m, still while standing (%d ticks) and wrecked%s" % [
		Traffic.MODELS.size(), own, OVT_NODE, turns, steps * dt, onc_car.roll, still, "" if ok else "  FAIL: " + "; ".join(PackedStringArray(bad.keys()))])
	tr.free()
	return {ok = ok}

## The installed own models (6d above), their faults into `bad`; how many there are. The game's models are drawn again after it.
func _own_models(bad: Dictionary) -> int:
	var n := 0
	for mdl: String in Traffic.MODELS + TrafficGlb.POLICE:
		var path := "%s/%s/%s.glb" % [GamePaths.CAR_GLBS, TrafficGlb.DIR, mdl]
		if not FileAccess.file_exists(path): continue
		n += 1
		var m := CarMesh.create(mdl)
		var why := TrafficGlb.apply(m, path) if m != null else "no original"
		if why != "": bad["own %s: %s" % [mdl, why]] = true; continue
		var body := m.find_child("body_mesh", true, false) as MeshInstance3D
		var wh := m.find_child("wheels_mesh", true, false) as MeshInstance3D
		if body == null or wh == null or m.high.find_children("*", "MeshInstance3D", true, false).size() != 2: bad["own %s: its nodes" % mdl] = true; continue
		var box := m.body_box
		if absf(box.size.z - m.bbox_size.z) > 0.12 or absf(box.get_center().z) > 0.05: bad["own %s: length %.2f, middle %.2f" % [mdl, box.size.z, box.get_center().z]] = true
		if wh.mesh.get_aabb().position.y > 0.0 or wh.mesh.get_aabb().position.y < -0.02: bad["own %s: wheels not on the road" % mdl] = true
		if (RenderingServer.mesh_get_surface(body.mesh.get_rid(), 0).get("lods", []) as Array).is_empty(): bad["own %s: no levels of detail" % mdl] = true
		for k: String in ["head", "ind_f", "tail", "ind_r"]:
			var e: Dictionary = m.traffic_lamps.get(k, {})
			if e.is_empty(): bad["own %s: no %s lamp" % [mdl, k]] = true; continue
			var l := CarLights.vec(e.l); var r := CarLights.vec(e.r); var s := 1.0 if k in ["head", "ind_f"] else -1.0
			if l.x < 0.2 or r.x > -0.2 or minf(l.z * s, r.z * s) < box.size.z * 0.25: bad["own %s: %s lamps at %s, %s" % [mdl, k, l, r]] = true
		m.free()
	TrafficGlb.clear()
	return n

## The player's car standing in its lane (wreck = false) or a traffic wreck there with the player beside the road; three
## cars come up behind, oncoming traffic in the other lane.
func _block_scene(wreck: bool) -> Dictionary:
	var road := TrackRoad.load_json(GamePaths.road_json("AL1"))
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
	# the wreck at rest: from the tick it is frozen, WRECK_CALM_T s of exactly zero velocity (CarCollision._vel, what the
	# racers' AI reads; before the fix it jittered by a few cm/s with sign flips) and the same direction
	var calm_at := -1; var calm_bad := 0; var flips := 0; var last_sign := 0.0; var dir0 := obstacle.dir if obstacle != null else 0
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
		if obstacle != null:
			ox = obstacle.x; ohl = obstacle.hl
			if calm_at < 0 and obstacle.frozen: calm_at = ticks
			if calm_at >= 0 and ticks <= calm_at + int(WRECK_CALM_T * CarModel.TICK):
				var vw := CarCollision._vel(obstacle.shell)
				if vw != Vector2.ZERO or obstacle.v != 0.0 or obstacle.vx != 0.0 or obstacle.dir != dir0: calm_bad += 1
				var h := tr.road.heading[obstacle.seg]
				var sg := signf(vw.dot(Vector2(sin(h), cos(h))))
				if sg != 0.0 and last_sign != 0.0 and sg != last_sign: flips += 1
				if sg != 0.0: last_sign = sg
		for c: TrafficCar in queue:
			if c.shell.track != road: continue
			if c.v < Traffic.STAND_V and absf(c.d - (tr._lane_d(lane, c.seg, c.x))) < 0.5: stopped[c] = true
			var gap := ox - c.x - c.hl - ohl
			if absf(c.d - tr._lane_d(lane, c.seg, c.x)) < 1.0 and gap > -c.hl: min_gap = minf(min_gap, gap)
			if c.x - c.hl > ox + ohl + 5.0: past[c] = true
		if past.size() == queue.size() and (not wreck or (calm_at >= 0 and ticks > calm_at + int(WRECK_CALM_T * CarModel.TICK))): break
	var ok := not nan and hits == 0 and over == 0 and stopped.size() >= 1 and past.size() == queue.size() and min_gap > 0.0
	if not wreck: ok = ok and int(tr.stats.horns) > 0
	else: ok = ok and calm_at >= 0 and calm_bad == 0 and flips == 0
	print("%s AL1 node %d: %d cars behind it, stopped %d, gone round %d within %.1f s, least gap %.1f m, contacts %d, overlaps %d, go-arounds %d, honks %d, hazard lights %s%s%s" % [
		"wreck" if wreck else "standing player", n0, queue.size(), stopped.size(), past.size(), ticks / CarModel.TICK, min_gap,
		hits, over, tr.stats.go_arounds, tr.stats.horns, "yes" if obstacle == null or obstacle.hazard else "no",
		"  NaN" if nan else "", "" if ok else "  FAIL"])
	if wreck:
		print("  wreck at rest from %.1f s: %.0f s checked, ticks with a velocity other than exactly 0: %d, sign flips %d%s" % [
			calm_at / CarModel.TICK, WRECK_CALM_T, calm_bad, flips, "" if calm_at >= 0 and calm_bad == 0 and flips == 0 else "  FAIL"])
	var out := {ok = ok, horns = tr.stats.horns}
	tr.free()
	return out

## The player's car standing (its physics running, brake held) at node n0, lateral `lat`, turned by `ang` degrees against
## the road; three cars come up behind in the lane of the player's direction, oncoming traffic in the other lane. Counted:
## contacts of traffic with the player, the least gap (road-aligned boxes, the player's rotated extent) of a car in its
## band, cars gone past.
func _stand_scene(label: String, lat: float, ang: float) -> Dictionary:
	var road := TrackRoad.load_json(GamePaths.road_json("AL1"))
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

## The headlight flash and the honk at the player coming at a car in its lane (Traffic._perceive). `kind`:
## "oncoming" / "oncoming, no flasher": the player drives at a car in the oncoming lane of AL1's 1 + 1 straight, in his own
## lane for a second at FLASH_OUT_GAP m, back in its lane, past it in his own: one flash, not before Traffic.FLASH_RANGE
## (none from a car that is no flasher), and it honks;
## "from behind": he comes up fast behind a flashing car of his direction and passes it: no flash;
## "lane change": a flashing car behind him in the right one of two lanes changes to the left one while an oncoming car
## swerves across into that (both placed by the scene; `staged`: the ticks in which the car's leader is the player and the
## car coming at it the other one): no flash, no honk.
func _flash_scene(kind: String) -> Dictionary:
	var road := TrackRoad.load_json(GamePaths.road_json("AL1"))
	if road == null or _pbs(PLAYER).is_empty():
		print("SKIP flash %s (missing AL1 or %s)" % [kind, PLAYER]); return {ok = false}
	var change := kind == "lane change"
	var behind := kind == "from behind"
	var n0 := OVT_NODE + 20 if change else PASS_NODE - 60
	var player := _bystander(road, n0, 25.0)
	var tr := _traffic(player, road, true)
	var col := CarCollision.new()
	_step(null, player, tr, col)
	var xp: float = tr.cs[n0] + (110.0 if change else 0.0)
	var own_l: int = tr.nl[n0] - 1                     # the player's (rightmost) lane
	var v := 22.0
	var c: TrafficCar = null; var onc: TrafficCar = null
	if change:
		c = tr.spawn_at(tr.cs[n0], own_l, 1, v, "BMW", v / tr.limit_w(xp))
		onc = tr.spawn_at(tr.cs[n0] + 150.0, tr.lo[n0] - 1, -1, v, "JEEP", v / tr.limit_w(xp))
	elif behind:
		v = 45.0
		c = tr.spawn_at(xp + 250.0, own_l, 1, 15.0, "BMW", 15.0 / tr.limit_w(xp))
	else:
		c = tr.spawn_at(xp + 400.0, own_l - 1, -1, v, "BMW", v / tr.limit_w(xp))
	if c == null or (change and onc == null): print("flash %s: no car  FAIL" % kind); tr.free(); return {ok = false}
	c.pass_cool = 1e9
	var want := kind != "oncoming, no flasher"
	while Traffic.flashes(c.serial) != want: c.serial += 1
	if change:
		c.lane_to = own_l - 1; c.indicator = -1; c.sig_wait = 0.0
		onc.pass_cool = 1e9
	var hits := 0; var nan := false; var first := INF; var staged := 0; var out_t := 0.0
	var lat := tr._lane_d(own_l, n0, xp); var onc_d := onc.d if change else 0.0
	var dt := 1.0 / CarModel.TICK
	for _i in int(30.0 * CarModel.TICK):
		var gap: float = absf(c.x - xp) - c.hl - tr.me.hl
		var seg := tr._seg_of(xp)
		var to := tr._lane_d(own_l, seg, xp)
		if change: to -= 1.5                              # (towards the lane line: still in c's way as that pulls out)
		elif behind:
			if gap < 25.0 or xp > c.x: to = tr._lane_d(own_l - 1, seg, xp)
		elif xp < c.x and gap > 20.0:
			if gap > FLASH_OUT_GAP or out_t > 1.0: to = tr._lane_d(own_l - 1, seg, xp)
			else: out_t += dt
		lat = move_toward(lat, to, 12.0 * dt)
		xp += v * dt
		_cruise(player, tr, xp, lat, v)
		if change:
			onc_d = minf(onc_d + Traffic.LAT_V * dt, tr._lane_d(own_l - 1, onc.seg, onc.x))
			onc.d = onc_d; onc.vd = Traffic.LAT_V
			c.factor *= v / tr._v0(c)                         # (no braking for the bend: its honk is another one)
		var ev := _step(null, player, tr, col)
		hits += ev.size()
		if _nan(tr): nan = true; break
		if int(tr.stats.flashes) > 0 and first == INF: first = absf(c.x - tr.me.x) - c.hl - tr.me.hl
		if change:
			var l2: Array = tr._leader_at(c, c.d, null, Traffic.LOOK, c.tgt_d)
			if tr._leader_at(c, c.d)[0] == tr.me and l2[0] == onc:
				var ttc := float(l2[1]) / maxf(c.v + onc.v, 0.1)
				if absf(onc.d + onc.vd * minf(ttc, 2.0) - c.d) < onc.hw + c.hw: staged += 1
			if onc.x - c.x < 12.0: break
		elif xp > c.x + 60.0: break
	var s: Dictionary = tr.stats
	var fl := int(s.flashes)
	var ok := not nan and hits == 0
	match kind:
		"oncoming": ok = ok and fl == 1 and first <= Traffic.FLASH_RANGE and out_t > 1.0 and int(s.horns) > 0
		"oncoming, no flasher": ok = ok and fl == 0 and out_t > 1.0 and int(s.horns) > 0
		"from behind": ok = ok and fl == 0 and xp > c.x
		_: ok = ok and fl == 0 and int(s.horns) == 0 and staged > 0
	print("flash, %s AL1 node %d: flashes %d%s, honks %d%s, contacts %d%s%s" % [kind, n0, fl,
		" (at %.0f m)" % first if fl > 0 else "", s.horns, ", staged %d ticks" % staged if change else "", hits,
		"  NaN" if nan else "", "" if ok else "  FAIL"])
	tr.free()
	return {ok = ok}

## The player's car driving at V_BRAKE in its lane on the 1 + 1 straight of AL1, a traffic car behind it that wants to go
## a little faster (`gap0` m bumper to bumper; `settle` s before the braking, time to close up to its own following
## gap), then the player brakes as hard
## as it can (its physics from then on) to a stop. The follower must stop behind it without contact when that is
## physically possible: braking at Traffic.B_MAX from one tick later it needs a gap of
## v^2 / 2 x (1 / B_MAX - 1 / a_player) + v / TICK (a_player: the player's mean braking, printed).
func _brake_scene(label: String, gap0: float, settle: float) -> Dictionary:
	var road := TrackRoad.load_json(GamePaths.road_json("AL1"))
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
