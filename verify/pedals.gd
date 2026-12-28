extends SceneTree
# Throttle and brake at once (Reloaded deviation: the game lets one pedal override the other). --check: PASS / FAIL.
# Keys (ramps, inputs 0 / 1): both pressed -> both pedals rise; one pressed -> the other stays 0 (as before).
# Analog (pedal_analog, direct): 0.5 / 0.5 -> both 128; brake only -> throttle 0; throttle only -> brake 0.
func _car(analog: bool) -> CarModel:
	var car := CarModel.new()
	car.load_pbs(JSON.parse_string(FileAccess.get_file_as_string(GamePaths.car_json("DVIPER"))))
	car.ramp_pedals = true; car.pedal_analog = analog
	return car

func _init() -> void:
	var ok := true
	var k := _car(false)
	for i in 12: k._tick(1.0, 1.0, 0.0, 0)
	var keys_both: bool = k.pedal_pos > 0 and k.brake_pos > 0
	k = _car(false)
	for i in 12: k._tick(1.0, 0.0, 0.0, 0)
	var keys_thr: bool = k.pedal_pos > 0 and k.brake_pos == 0
	k = _car(false)
	for i in 12: k._tick(0.0, 1.0, 0.0, 0)
	var keys_brk: bool = k.pedal_pos == 0 and k.brake_pos > 0
	var a := _car(true)
	a._tick(0.5, 0.5, 0.0, 0)
	var pad_both: bool = a.pedal_pos == 128 and a.brake_pos == 128
	a._tick(0.0, 0.6, 0.0, 0)
	var pad_brk: bool = a.pedal_pos > 0 and a.pedal_pos < 128 and a.brake_pos == 153   # the throttle falls at the game's rate
	a._tick(0.6, 0.0, 0.0, 0)
	var pad_thr: bool = a.pedal_pos == 153 and a.brake_pos == 0
	# a trigger let go within 3 ticks in neutral: the rpm falls without a step (the free-revving rpm is clamped to
	# redline x pedal / 256; with an instantly falling pedal it snapped down by 2600)
	var n := _car(true); n.auto_shift = true; n.selector = 2
	var prev := 0; var worst := 0
	for i in 120:
		n._tick(0.95 if i < 60 else (0.5 if i < 62 else (0.2 if i < 63 else 0.0)), 0.0, 0.0, 0)
		if i > 59: worst = maxi(worst, prev - n.rpm)
		prev = n.rpm
	var pad_release: bool = worst <= 600 and n.rpm == int(n.p.idle)
	ok = keys_both and keys_thr and keys_brk and pad_both and pad_brk and pad_thr and pad_release
	print("pedals: %s (keys both %s, throttle only %s, brake only %s; pad both %s, brake only %s, throttle only %s; release in neutral %s, worst rpm drop %d per tick)" % [
		"PASS" if ok else "FAIL", keys_both, keys_thr, keys_brk, pad_both, pad_brk, pad_thr, pad_release, worst])
	quit(0 if ok else 1)
