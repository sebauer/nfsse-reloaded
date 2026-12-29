extends SceneTree
# The shift latch of PlayerInput (shift_for_tick, tick_shift): a shift key press between two 30 Hz ticks reaches the car.
# (a) shift_for_tick's table: no press, a latched tap with no key held, the key still held, pressed again between two
#     ticks, the other key held, later ticks of a frame, the countdown.
# (b) a real CarModel (Viper, manual gearbox, flat ground) through the same per-frame logic as main.gd _simulate (the
#     latch from the press, the frame's first tick takes it, later ticks the level): a tap seen by no tick as held
#     shifts exactly one gear; taps in two consecutive ticks shift two gears (the second one tick late: the port's
#     _shift_keys sees no change in key 2, 2, which the raw case shows: one gear); a key held through many ticks after
#     its press shifts once.
# (c) the countdown on AL1 (RaceStart / RaceEnd as main.gd links them, automatic in N): taps latched during the
#     countdown, the last one before its last tick, never select D, also not at the green light or after it.
#   Godot --headless --path . -s res://verify/shift_latch.gd
# Prints "shift_latch: PASS" or "shift_latch: FAIL" (exit code 1) with the numbers.
var ok := true

func _initialize() -> void:
	_table()
	_manual()
	_countdown()
	print("shift_latch: %s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)

func _expect(what: String, got: Variant, want: Variant) -> void:
	var good: bool = got == want
	ok = ok and good
	print("%s: %s (expect %s) -> %s" % [what, str(got), str(want), "ok" if good else "FAIL"])

## (a) (level, latch, prev, gated, first) -> (tick value, latch after)
func _table() -> void:
	var rows := [
		["no press", [0, 0, 0, false, true], Vector2i(0, 0)],
		["no press, up held", [2, 0, 0, false, true], Vector2i(2, 0)],
		["tap up, no key held", [0, 2, 0, false, true], Vector2i(2, 0)],
		["tap down, no key held", [0, 1, 0, false, true], Vector2i(1, 0)],
		["up pressed and held (its own change)", [2, 2, 0, false, true], Vector2i(2, 0)],
		["up held, released and pressed again between ticks", [2, 2, 2, false, true], Vector2i(0, 2)],
		["up tapped again right after a tick that saw up", [0, 2, 2, false, true], Vector2i(0, 2)],
		["tap down, up held, both new", [2, 1, 0, false, true], Vector2i(1, 0)],
		["tap down, up held since the last tick (dropped)", [2, 1, 2, false, true], Vector2i(2, 0)],
		["tap up, down held since the last tick (dropped)", [1, 2, 1, false, true], Vector2i(1, 0)],
		["later tick: the level is the latch's change", [2, 2, 0, false, false], Vector2i(2, 0)],
		["later tick: no key, latch kept", [0, 2, 2, false, false], Vector2i(0, 2)],
		["countdown: tap dropped", [0, 2, 0, true, true], Vector2i(0, 0)],
		["countdown: up held, latch dropped", [2, 2, 0, true, true], Vector2i(2, 0)],
	]
	for r in rows:
		var a: Array = r[1]
		_expect("table " + r[0], PlayerInput.shift_for_tick(a[0], a[1], a[2], a[3], a[4]), r[2])

func _viper(auto: bool, track: TrackRoad) -> CarModel:
	var car := CarModel.new()
	car.auto_shift = auto
	car.start_in_gear = not auto
	car.load_pbs(JSON.parse_string(FileAccess.get_file_as_string(GamePaths.car_json("DVIPER"))))
	car.set_track(track)
	return car

## main.gd _simulate's shift handling (PlayerInput.poll, tick_shift) for one drawn frame: `press` = the just-pressed
## key of the frame (0, 1, 2), `level` = the key held at the frame, `ticks` its ticks. Returns the latch afterwards.
func _frame(car: CarModel, latch: int, press: int, level: int, ticks: int, gate: Callable) -> int:
	if press != 0: latch = press
	for t in ticks:
		var d: Vector2i = PlayerInput.shift_for_tick(level, latch, car.shift_key_prev, gate.call(), t == 0)
		latch = d.y
		tick_fn.call(car, d.x)
	return latch

var tick_fn: Callable        # one tick of the car with the given shift key value

## (b) manual gearbox on flat ground; 4 frames per tick (120 Hz), a tap = pressed in one frame, released before the tick.
func _manual() -> void:
	var no_gate := func() -> bool: return false
	tick_fn = func(c: CarModel, s: int) -> void: c._tick(0.5, 0.0, 0.0, s)
	# a tap between two ticks: pressed in a tick-less frame, up again in the next one before any tick
	var car := _viper(false, null)
	var g0 := car.gear
	var latch := _frame(car, 0, 2, 2, 0, no_gate)      # pressed (no tick in this frame)
	latch = _frame(car, latch, 0, 0, 1, no_gate)       # released, then the tick
	for k in 30: latch = _frame(car, latch, 0, 0, 1, no_gate)
	_expect("tap between two ticks: gears shifted", car.gear - g0, 1)
	# the same tap without the latch (the level only, as before): lost
	car = _viper(false, null); g0 = car.gear
	for k in 31: car._tick(0.5, 0.0, 0.0, 0)
	_expect("tap between two ticks, level only: gears shifted", car.gear - g0, 0)
	# two taps, one before each of two consecutive ticks
	car = _viper(false, null); g0 = car.gear
	latch = _frame(car, 0, 2, 0, 1, no_gate)
	latch = _frame(car, latch, 2, 0, 1, no_gate)
	var after2 := car.gear - g0
	latch = _frame(car, latch, 0, 0, 1, no_gate)
	print("two taps on consecutive ticks: %d gear(s) after those two ticks, %d one tick later" % [after2, car.gear - g0])
	for k in 29: latch = _frame(car, latch, 0, 0, 1, no_gate)
	_expect("two taps on consecutive ticks: gears shifted", car.gear - g0, 2)
	# the port itself: key 2 on two consecutive ticks is one press (no change between them)
	car = _viper(false, null); g0 = car.gear
	car._tick(0.5, 0.0, 0.0, 2); car._tick(0.5, 0.0, 0.0, 2)
	for k in 30: car._tick(0.5, 0.0, 0.0, 0)
	_expect("raw CarModel, key 2 on two consecutive ticks: gears shifted", car.gear - g0, 1)
	# pressed and held for 20 ticks, 4 frames per tick
	car = _viper(false, null); g0 = car.gear
	latch = _frame(car, 0, 2, 2, 1, no_gate)
	for k in 79: latch = _frame(car, latch, 0, 2, 1 if k % 4 == 3 else 0, no_gate)
	for k in 30: latch = _frame(car, latch, 0, 0, 1, no_gate)
	_expect("pressed and held: gears shifted", car.gear - g0, 1)

## (c) the countdown: RaceEnd.tick_one with RaceStart.gate_shift, as main.gd's loops call it.
func _countdown() -> void:
	var road := TrackRoad.load_json(GamePaths.road_json("AL1"))
	if road == null: print("shift_latch: no road for AL1"); ok = false; return
	var car := _viper(true, road)
	car.steer_input = false
	car.reset()
	var re := RaceEnd.new(); var rs := RaceStart.new()
	re.enabled = true; rs.enabled = true; re.start = rs
	re.reset(car); rs.reset(car)
	var gate := func() -> bool: return rs.counting()
	tick_fn = func(c: CarModel, s: int) -> void: re.tick_one(c, 0.0, 0.0, 0.0, s)
	var latch := 0; var sels := {}
	var last := RaceStart.GO / RaceStart.CLOCK_PER_TICK      # ticks of the countdown
	for t in last + 60:
		var press := 2 if t < last and (t % 20 == 5 or t == last - 1) else 0
		latch = _frame(car, latch, press, 0, 0, gate)   # tapped in a frame without a tick
		latch = _frame(car, latch, 0, 0, 1, gate)       # released, then the tick
		sels[car.selector] = true
	_expect("countdown taps: selectors seen through green + 2 s", sels.keys(), [2])
	_expect("countdown taps: latch left after green", latch, 0)
