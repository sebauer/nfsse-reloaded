extends SceneTree
# CarModel's value checks: load_pbs rejects an unusable car dictionary (CarModel.pbs_problems) and keeps its previous
# car unchanged, the tick guard (_finite_guard) resets a car whose place, velocity, heading or height is not finite.
# 1. Every car JSON in gamedata/cars loads (the eight player cars and TRAFFC).
# 2. The Viper loaded, then each bad dictionary (from the Ferrari's, so a wrongly accepted one would show as a change):
#    a missing key, NaN, inf, a string, mass 0, wheel_radius 0, wheelbase 0, axle masses 0, drive_scale 127, a missing
#    table, crash mass 0: rejected (false), the model unchanged (car name, p, pbs); drive_scale 128 accepted.
# 3. AL1, the Viper driven 300 ticks with full_drive.gd's driver: the guard never fires (race_tick 300, no reset).
# 4. NaN put into pos / vel / heading / height before a tick: the car is finite after it (reset to the start when the
#    NaN reached the end of the tick: vel is recomputed from v_long / v_lat at the start of a tick).
# The push_error lines ("CarModel: car ... rejected", "... non-finite after tick ...: reset") in the output are
# expected: they are what the cases provoke. So are three "SCRIPT ERROR: Out of bounds get index" in _road_assist
# (case 4: a NaN heading or speed reaches a table index inside the tick before the guard at its end sees it).
#   Godot --headless --path . -s res://verify/car_values.gd
# Prints "car_values: PASS" or "car_values: FAIL" (exit code 1).
var ok := true

func _initialize() -> void:
	# 1. every car JSON loads
	var d := DirAccess.open(GamePaths.CARS)
	var n_ok := 0; var n := 0
	for f in d.get_files():
		if not f.ends_with(".json"): continue
		n += 1
		var c := CarModel.new()
		var data = JSON.parse_string(FileAccess.get_file_as_string(GamePaths.CARS + "/" + f))
		if c.load_pbs(data): n_ok += 1
		else: print("  %s rejected" % f)
	_expect("car JSONs that load: %d of %d" % [n_ok, n], n_ok == n and n >= 9)
	# 2. bad dictionaries
	var vip: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(GamePaths.car_json("DVIPER")))
	var fer: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(GamePaths.car_json("F512TR")))
	var car := CarModel.new()
	car.load_pbs(vip)
	var p0 := car.p.duplicate(true); var name0 := car.car_name
	var cases := {
		"missing mass": _without(fer, "mass"),
		"drag NaN": _with(fer, "drag", NAN),
		"redline inf": _with(fer, "redline", INF),
		"idle a string": _with(fer, "idle", "800"),
		"mass 0": _with(fer, "mass", 0.0),
		"wheel_radius 0": _with(fer, "wheel_radius", 0.0),
		"wheelbase 0": _with(fer, "wheelbase", 0.0),
		"mass_front + mass_rear 0": _with(_with(fer, "mass_front", 0.0), "mass_rear", 0.0),
		"drive_scale 127": _with(fer, "drive_scale", 127),
		"torque table missing": _without(fer, "torque"),
		"crash mass 0": _with(fer, "crash", {"mass": 0.0, "inertia": 2.0}),
	}
	for k: String in cases:
		var r := car.load_pbs(cases[k])
		var same: bool = car.car_name == name0 and car.p == p0 and car.pbs == vip
		_expect("%s: rejected %s, model unchanged %s" % [k, str(not r), str(same)], not r and same)
	var r128 := car.load_pbs(_with(fer, "drive_scale", 128))
	_expect("drive_scale 128: accepted %s (car %s)" % [str(r128), car.car_name], r128 and car.car_name == "F512TR")
	# 3. a normal drive: no guard
	var road := TrackRoad.load_json(GamePaths.road_json("AL1"))
	car = _viper(road)
	var resets := 0; var last := 0
	for t in 300:
		_drive(car, road)
		if car.race_tick != last + 1: resets += 1
		last = car.race_tick
	_expect("AL1 300 ticks: race_tick %d, guard resets %d" % [car.race_tick, resets], resets == 0 and car.race_tick == 300)
	# 4. NaN injected
	for f: String in ["pos", "vel", "heading", "height"]:
		car = _viper(road)
		for t in 90: _drive(car, road)
		match f:
			"pos": car.pos.x = NAN
			"vel": car.vel.y = NAN
			"heading": car.heading = NAN
			"height": car.height = NAN
		_drive(car, road)
		var fin := car.pos.is_finite() and car.vel.is_finite() and is_finite(car.heading) and is_finite(car.height)
		_expect("NaN in %s: finite after the tick %s, race_tick %d (%s)" % [f, str(fin), car.race_tick,
			"reset" if car.race_tick == 0 else "no reset needed"], fin)
	print("car_values: %s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)

func _expect(what: String, good: bool) -> void:
	ok = ok and good
	print("%s -> %s" % [what, "ok" if good else "FAIL"])

func _with(d: Dictionary, k: String, v: Variant) -> Dictionary:
	var c := d.duplicate(true); c[k] = v
	return c

func _without(d: Dictionary, k: String) -> Dictionary:
	var c := d.duplicate(true); c.erase(k)
	return c

func _viper(road: TrackRoad) -> CarModel:
	var car := CarModel.new()
	car.steer_input = false
	car.start_in_gear = true
	car.load_pbs(JSON.parse_string(FileAccess.get_file_as_string(GamePaths.car_json("DVIPER"))))
	car.set_track(road)
	return car

## One tick with full_drive.gd's driver (full throttle, 2 m right of the centre line).
func _drive(car: CarModel, road: TrackRoad) -> void:
	var look := 3 + int(car.v_long / 4.0)
	var ori := -road.heading[road.node(mini(car.segment + look, road.count - 1))]
	var he := wrapf((ori + car.heading) * 256.0 / TAU, -128.0, 128.0)
	var lat := road.lateral(car.segment, car.pos) - 2.0
	car.steer = -clampf(he - lat * 1.5, -27.0, 27.0)
	car._tick(1.0, 0.0, 0.0)
