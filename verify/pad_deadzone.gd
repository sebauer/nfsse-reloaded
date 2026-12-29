extends SceneTree
# The steering device switch of main.gd (steer_device, called by _input_axis): a gamepad stick resting inside the
# steering curve's dead zone (CarModel.STEER_DEAD_ZONE = 3/35, where analog_target gives 0) does not take the steering
# from the keys. Before, the switch used |x| > 0.05: a stick resting at 0.07 claimed the steering every frame and
# delivered angle 0, so the keys could not steer (not built as a switch here; the 0.07 case below is that situation).
# Cases: stick at 0.07 with a key held (the key steers); stick at 0.07, no key, the stick steered before (it keeps the
# steering, angle 0: as before); a stick beyond the dead zone takes over, also from a held key; a key after the stick
# takes it back; no gamepad connected; and the switch agrees with analog_target around the dead zone's edge (a stick
# that takes over always gives an angle, one that does not gives 0).
#   Godot --headless --path . -s res://verify/pad_deadzone.gd
# Prints "pad_deadzone: PASS" or "pad_deadzone: FAIL" (exit code 1) with the numbers.
const Main := preload("res://src/main.gd")
var ok := true

func _initialize() -> void:
	var car := CarModel.new()
	print("dead zone %.6f (3/35 = %.6f)" % [CarModel.STEER_DEAD_ZONE, 3.0 / 35.0])
	# [what, key, pad, was, connected] -> [steer_pad, steering input]
	var rows := [
		["stick resting at 0.07, key left held", 1.0, 0.07, false, true, [false, 1.0]],
		["stick resting at 0.07, key left held, the stick steered before", 1.0, 0.07, true, true, [false, 1.0]],
		["stick resting at 0.07, no key, the stick steered before", 0.0, 0.07, true, true, [true, 0.07]],
		["stick resting at 0.07, no key, the keys steered before", 0.0, 0.07, false, true, [false, 0.0]],
		["stick at 0.3, no key: takes over", 0.0, 0.3, false, true, [true, 0.3]],
		["stick at -0.3 with key left held: the stick wins", 1.0, -0.3, false, true, [true, -0.3]],
		["key right after the stick, stick back at 0.07", -1.0, 0.07, true, true, [false, -1.0]],
		["no gamepad, key left", 1.0, 0.0, true, false, [false, 1.0]],
		["no gamepad, no key", 0.0, 0.0, true, false, [false, 0.0]],
	]
	for r in rows:
		var got: Array = Main.steer_device(r[1], r[2], r[3], r[4])
		var good: bool = got == r[5]
		ok = ok and good
		var ang := car.analog_target(got[1]) if got[0] else 0.0
		print("%s: steer_pad %s, input %.2f, stick angle %.2f (expect %s) -> %s" % [r[0], str(got[0]), got[1], ang,
			str(r[5]), "ok" if good else "FAIL"])
	# the 0.07 stick claimed by the switch gives angle 0 (the old switch's trap)
	var a07 := car.analog_target(0.07)
	ok = ok and a07 == 0.0
	print("analog_target(0.07) = %.4f (expect 0) -> %s" % [a07, "ok" if a07 == 0.0 else "FAIL"])
	# the switch and analog_target agree around the edge: takes over <=> angle != 0
	var bad := 0; var n := 0
	for i in 4001:
		for sgn in [1.0, -1.0]:
			var x: float = sgn * (CarModel.STEER_DEAD_ZONE + (i - 2000) * 1e-17)
			var takes: bool = Main.steer_device(0.0, x, false, true)[0]
			if takes != (car.analog_target(x) != 0.0): bad += 1
			n += 1
	for i in 2001:
		var x := -1.0 + i / 1000.0
		if (Main.steer_device(0.0, x, false, true)[0] as bool) != (car.analog_target(x) != 0.0): bad += 1
		n += 1
	ok = ok and bad == 0
	print("switch vs analog_target over %d stick positions (edge +- 2e-14 and -1 ... 1): %d disagree -> %s" % [n, bad,
		"ok" if bad == 0 else "FAIL"])
	print("pad_deadzone: %s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)
