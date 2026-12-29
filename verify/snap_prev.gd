extends SceneTree
# CarModel.snap_prev after a teleport (drawing only): the Viper on AL1 is driven a few seconds, its prev_* fields are
# then made stale on purpose (road height far below, height 1 m higher, shake, lean, place, heading, pitch, roll), and
# the car is moved the way the game moves it. Afterwards every prev_* field equals its current one and
# render_clearance() is 0 across the whole tick (_acc 0 ... just under 1/30 s): no hanging wheels, no landing bump.
# Teleports covered: CarModel.reset, Opponent.put and Opponent.grid, AiDriver.recover, main.gd _start_at (the player
# and, with --oppahead, the first opponent; main.tscn instantiated headless with one opponent). Not covered: the end of
# a crash (car_model.gd _crash_reset) and traffic.gd's shells.
#   Godot --headless --path . -s res://verify/snap_prev.gd -- --track=AL1 --opponent=DVIPER
# Prints "snap_prev: PASS" or "snap_prev: FAIL" (exit code 1) with the numbers of each case.
const FIELDS := ["pos", "heading", "height", "road_height", "pitch", "roll", "shake_pitch", "shake_roll",
	"lean_pitch", "lean_roll"]
const MAIN_SEG := 120        # _start_at's node (mid AL1)
const OPP_AHEAD := 3         # main.gd --oppahead: the opponent this many nodes ahead
var road: TrackRoad
var ok := true
var main: Node
var f := 0

func _initialize() -> void:
	road = TrackRoad.load_json(GamePaths.road_json("AL1"))
	if road == null: print("snap_prev: no road for AL1"); quit(2); return
	# reset()
	var c := _driven()
	_stale(c); c.reset()
	_report("reset", c)
	# Opponent.put (the player of a single race) and Opponent.grid (reset + put)
	c = _driven()
	_stale(c); Opponent.put(c, road, 3, 4)
	_report("Opponent.put", c)
	c = _driven()
	_stale(c); Opponent.grid(c, road, 0.5)
	_report("Opponent.grid", c)
	# AiDriver.recover (reset, then the place two nodes past the best progress)
	c = _driven()
	var ai := AiDriver.new()
	ai.setup(c, road, 0.85); ai.start_here()
	for t in 60: c._tick(1.0, 0.0, 0.0)
	ai.best_progress = float(c.segment) + 10.0
	_stale(c); ai.recover()
	_report("AiDriver.recover", c)
	# main.gd _start_at: the whole game, headless
	var sc: PackedScene = load(ProjectSettings.get_setting("application/run/main_scene"))
	main = sc.instantiate()
	root.add_child(main)

func _process(_d: float) -> bool:
	f += 1
	if f > 1200:
		print("snap_prev: main.gd never finished loading"); ok = false
		return _end()
	if (main.get("loading") as Loading).active or main.get("road") == null: return false
	var ops: Array = main.get("opponents")
	if ops.is_empty() or (ops[0] as Opponent).road == null:
		if f > 600: print("snap_prev: no opponent (needs --track=AL1 --opponent=DVIPER)"); ok = false; return _end()
		return false
	var car: CarModel = main.get("car"); var oc: CarModel = (ops[0] as Opponent).car
	_stale(car); _stale(oc)
	main.set("shot_opp_ahead", OPP_AHEAD)
	main.call("_start_at", MAIN_SEG)
	_report("main._start_at player", car)
	_report("main._start_at opponent", oc)
	return _end()

func _end() -> bool:
	print("snap_prev: %s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)
	return true

## The Viper on AL1 after 4 s at full throttle with the pose.gd driver: prev and current differ.
func _driven() -> CarModel:
	var car := CarModel.new()
	car.steer_input = false
	car.start_in_gear = true
	car.load_pbs(JSON.parse_string(FileAccess.get_file_as_string(GamePaths.car_json("DVIPER"))))
	car.set_track(road)
	for t in 120:
		var look := 3 + int(car.v_long / 4.0)
		var ori := -road.heading[road.node(mini(car.segment + look, road.count - 1))]
		var he := wrapf((ori + car.heading) * 256.0 / TAU, -128.0, 128.0)
		var lat := road.lateral(car.segment, car.pos) - 2.0
		car.steer = -clampf(he - lat * 1.5, -27.0, 27.0)
		car._tick(1.0, 0.0, 0.0)
	return car

## prev_* deliberately away from the current state (what a car brings along from its old place).
func _stale(c: CarModel) -> void:
	c.prev_pos = c.pos + Vector2(7.0, -5.0); c.prev_heading = c.heading + 0.5
	c.prev_height = c.height + 1.0; c.prev_road_height = -1000.0    # far below any road: a stale one shows as clearance
	c.prev_pitch = c.pitch + 0.1; c.prev_roll = c.roll - 0.1
	c.prev_shake_pitch = c.shake_pitch + 0.05; c.prev_shake_roll = c.shake_roll - 0.05
	c.prev_lean_pitch = c.lean_pitch + 40000; c.prev_lean_roll = c.lean_roll - 40000

func _report(what: String, c: CarModel) -> void:
	var diff: Array = []
	for n in FIELDS:
		if c.get("prev_" + n) != c.get(n): diff.append("%s %s != %s" % [n, str(c.get("prev_" + n)), str(c.get(n))])
	var acc := c._acc
	var cl_max := 0.0
	for i in 11:
		c._acc = (1.0 / CarModel.TICK) * 0.999 * i / 10.0
		cl_max = maxf(cl_max, c.render_clearance())
	c._acc = acc
	var good := diff.is_empty() and cl_max == 0.0
	ok = ok and good
	print("%s: seg %d, clearance max %.4f m, prev fields differing %d%s -> %s" % [what, c.segment, cl_max, diff.size(),
		(" (" + ", ".join(diff) + ")") if not diff.is_empty() else "", "ok" if good else "FAIL"])
