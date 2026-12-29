extends SceneTree
# The player's shift event per tick (PlayerInput.tick_shift: the game's rule ShiftKeys on the key level, plus the latch
# for a press between two 30 Hz ticks that the level cannot show).
# (a) The table: one tick from a given state (key level, latched press, the level the last tick read = ShiftKeys.held,
#     countdown, the frame's first tick) -> (the tick's event, the latch afterwards, held afterwards): no press, a tap
#     with no key held, the key still held, pressed again between two ticks, the other key held (seen by the last tick
#     or not, both directions), later ticks of a frame, the countdown.
# (b) A real CarModel (Viper, manual gearbox, flat ground) through the same per-frame logic as main.gd _simulate (the
#     latch from the press, the frame's first tick takes it): a tap seen by no tick as held shifts exactly one gear (the
#     level alone: none); taps on two consecutive ticks shift two gears, each on its tick; a key held through many ticks
#     shifts once (the rule; the car itself shifts on every event); a tap of one key while the other is held and already
#     seen shifts once, the held key not again while it stays held; with the held key not yet seen the tap comes first
#     and the held key's own press on the next tick, nothing more; releasing one key while the other stays held is a new
#     level (the game's rule): a shift.
# (c) The countdown on AL1 (RaceStart / RaceEnd as main.gd links them, automatic in N): taps latched during the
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

## (a) (level, latch, held, countdown, first) -> (event, latch after, held after). Keys: 1 = down, 2 = up.
func _table() -> void:
	var rows := [
		["no press", [0, 0, 0, false, true], Vector3i(0, 0, 0)],
		["no press, up held", [2, 0, 0, false, true], Vector3i(2, 0, 2)],
		["tap up, no key held", [0, 2, 0, false, true], Vector3i(2, 0, 2)],
		["tap down, no key held", [0, 1, 0, false, true], Vector3i(1, 0, 1)],
		["up pressed and held (its own change)", [2, 2, 0, false, true], Vector3i(2, 0, 2)],
		["up held, released and pressed again between ticks", [2, 2, 2, false, true], Vector3i(2, 0, 2)],
		["up tapped again right after a tick that read up", [0, 2, 2, false, true], Vector3i(2, 0, 0)],
		["tap down, up held, neither read by the last tick", [2, 1, 0, false, true], Vector3i(1, 0, 1)],
		["tap up, down held, neither read by the last tick", [1, 2, 0, false, true], Vector3i(2, 0, 2)],
		["tap down, up held and read by the last tick", [2, 1, 2, false, true], Vector3i(1, 0, 2)],
		["tap up, down held and read by the last tick", [1, 2, 1, false, true], Vector3i(2, 0, 1)],
		["tap up, the last tick read up, down held now (tap dropped)", [1, 2, 2, false, true], Vector3i(1, 0, 1)],
		["later tick: the level is the latch's change", [2, 2, 0, false, false], Vector3i(2, 0, 2)],
		["later tick: no key, latch kept", [0, 2, 2, false, false], Vector3i(0, 2, 0)],
		["countdown: tap dropped", [0, 2, 0, true, true], Vector3i(0, 0, 0)],
		["countdown: up held, latch dropped", [2, 2, 0, true, true], Vector3i(0, 0, 2)],
	]
	for r in rows:
		var a: Array = r[1]
		var pi := PlayerInput.new()
		var car := CarModel.new(); car.race_tick = 1          # not a fresh car (a fresh one reads +0x3d5 = 0)
		var re := RaceEnd.new(); var rs := RaceStart.new(); re.start = rs
		rs.enabled = a[3]                                      # clock 0: the countdown runs when enabled
		pi.shift_latch = a[1]; pi.shift_keys.held = a[2]
		var e := pi.tick_shift(a[0], car, re, a[4])
		_expect("table " + r[0], Vector3i(e, pi.shift_latch, pi.shift_keys.held), r[2])
		pi.free()

func _viper(auto: bool, track: TrackRoad) -> CarModel:
	var car := CarModel.new()
	car.auto_shift = auto
	car.start_in_gear = not auto
	car.load_pbs(JSON.parse_string(FileAccess.get_file_as_string(GamePaths.car_json("DVIPER"))))
	car.set_track(track)
	return car

var pin: PlayerInput         # the player's input (fresh per case: _fresh)
var race: RaceEnd            # the race tick_shift reads (countdown, take-over); none on flat ground
var tick_fn: Callable        # one tick of the car with the given shift event

func _fresh(re: RaceEnd = null) -> void:
	if pin != null: pin.free()
	pin = PlayerInput.new(); race = re

## main.gd _simulate's shift handling (PlayerInput.poll, tick_shift) for one drawn frame: `press` = the just-pressed
## key of the frame (0, 1, 2; poll's latch), `level` = the key held at the frame, `ticks` its ticks.
func _frame(car: CarModel, press: int, level: int, ticks: int) -> void:
	if press != 0: pin.shift_latch = press
	for t in ticks:
		tick_fn.call(car, pin.tick_shift(level, car, race, t == 0))

## (b) manual gearbox on flat ground; a tap = pressed in one frame, released before the tick.
func _manual() -> void:
	tick_fn = func(c: CarModel, s: int) -> void: c._tick(0.5, 0.0, 0.0, s)
	# a tap between two ticks: pressed in a tick-less frame, up again in the next one before any tick
	_fresh(); var car := _viper(false, null)
	var g0 := car.gear
	_frame(car, 2, 2, 0)                   # pressed (no tick in this frame)
	_frame(car, 0, 0, 1)                   # released, then the tick
	for k in 30: _frame(car, 0, 0, 1)
	_expect("tap between two ticks: gears shifted", car.gear - g0, 1)
	# the same tap seen by the level only (no latch): lost
	_fresh(); car = _viper(false, null); g0 = car.gear
	for k in 31: _frame(car, 0, 0, 1)
	_expect("tap between two ticks, level only: gears shifted", car.gear - g0, 0)
	# two taps, one before each of two consecutive ticks: each on its tick
	_fresh(); car = _viper(false, null); g0 = car.gear
	_frame(car, 2, 0, 1)
	var after1 := car.gear - g0
	_frame(car, 2, 0, 1)
	var after2 := car.gear - g0
	for k in 30: _frame(car, 0, 0, 1)
	_expect("two taps on consecutive ticks: gears after the first tick, the second, 30 ticks later", [after1, after2,
		car.gear - g0], [1, 2, 2])
	# the car shifts on every event; the rule makes one event of a level held over two ticks
	car = _viper(false, null); g0 = car.gear
	car._tick(0.5, 0.0, 0.0, 2); car._tick(0.5, 0.0, 0.0, 2)
	for k in 30: car._tick(0.5, 0.0, 0.0, 0)
	_expect("raw CarModel, event up on two consecutive ticks: gears shifted", car.gear - g0, 2)
	car = _viper(false, null); g0 = car.gear
	var keys := ShiftKeys.new()
	for k in 32: car._tick(0.5, 0.0, 0.0, keys.tick(2 if k < 2 else 0, car))
	_expect("ShiftKeys, level up on two consecutive ticks: gears shifted", car.gear - g0, 1)
	# pressed and held for 20 ticks, 4 frames per tick
	_fresh(); car = _viper(false, null); g0 = car.gear
	_frame(car, 2, 2, 1)
	for k in 79: _frame(car, 0, 2, 1 if k % 4 == 3 else 0)
	for k in 30: _frame(car, 0, 0, 1)
	_expect("pressed and held: gears shifted", car.gear - g0, 1)
	# a tap of one key while the other is held and already read by a tick: one shift, the held key not again
	for d in [[1, 2, "down held, tap up"], [2, 1, "up held, tap down"]]:
		var hold: int = d[0]; var tap: int = d[1]
		_fresh(); car = _viper(false, null)
		_frame(car, hold, hold, 1)                         # the held key's own press: one shift
		for k in 5: _frame(car, 0, hold, 1)
		var g1 := car.gear
		_frame(car, tap, hold, 0)                          # the tap, pressed and released between two ticks
		_frame(car, 0, hold, 1)
		var g2 := car.gear
		for k in 30: _frame(car, 0, hold, 1)
		_expect("%s (held key read): gear step of the tap, gear change while still held" % d[2], [g2 - g1, car.gear - g2],
			[1 if tap == 2 else -1, 0])
	# the same with the held key not yet read by a tick: the tap first, the held key's press on the next tick, no more
	for d in [[1, 2, "down held, tap up"], [2, 1, "up held, tap down"]]:
		var hold: int = d[0]; var tap: int = d[1]
		_fresh(); car = _viper(false, null); g0 = car.gear
		if tap == 2:                                       # up pressed (latched) and released, down pressed and held
			_frame(car, 2, 1, 0)
		else:                                              # up pressed and held, then down tapped (the newer press)
			_frame(car, 2, 2, 0); _frame(car, 1, 2, 0)
		_frame(car, 0, hold, 1)
		var s1 := car.gear - g0
		_frame(car, 0, hold, 1)
		var s2 := car.gear - g0
		for k in 30: _frame(car, 0, hold, 1)
		var st := 1 if tap == 2 else -1
		_expect("%s (held key not yet read): gears after the first tick, the second, 30 ticks later" % d[2], [s1, s2,
			car.gear - g0], [st, 0, 0])
	# the game's rule: down held, up held over a tick and released while down stays held: up, then down again
	_fresh(); car = _viper(false, null); g0 = car.gear
	_frame(car, 1, 1, 1)
	var a1 := car.gear - g0
	_frame(car, 2, 2, 1)
	var a2 := car.gear - g0
	for k in 30: _frame(car, 0, 1, 1)
	_expect("down held, up held over a tick and released: gears after down, after up, after the release", [a1, a2,
		car.gear - g0], [-1, 0, -1])

## (c) the countdown: RaceEnd.tick_one, the events from PlayerInput.tick_shift with the race, as main.gd's loops call it.
func _countdown() -> void:
	var road := TrackRoad.load_json(GamePaths.road_json("AL1"))
	if road == null: print("shift_latch: no road for AL1"); ok = false; return
	var car := _viper(true, road)
	car.steer_input = false
	car.reset()
	var re := RaceEnd.new(); var rs := RaceStart.new()
	re.enabled = true; rs.enabled = true; re.start = rs
	re.reset(car); rs.reset(car)
	_fresh(re)
	tick_fn = func(c: CarModel, s: int) -> void: re.tick_one(c, 0.0, 0.0, 0.0, s)
	var sels := {}
	var last := RaceStart.GO / RaceStart.CLOCK_PER_TICK      # ticks of the countdown
	for t in last + 60:
		var press := 2 if t < last and (t % 20 == 5 or t == last - 1) else 0
		_frame(car, press, 0, 0)          # tapped in a frame without a tick
		_frame(car, 0, 0, 1)              # released, then the tick
		sels[car.selector] = true
	_expect("countdown taps: selectors seen through green + 2 s", sels.keys(), [2])
	_expect("countdown taps: latch left after green", pin.shift_latch, 0)
	pin.free()
