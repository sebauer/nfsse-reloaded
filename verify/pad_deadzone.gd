extends SceneTree
# The steering device switch of PlayerInput (steer_device, called by poll): a gamepad stick resting inside the
# steering curve's dead zone (CarModel.STEER_DEAD_ZONE = 3/35, where analog_target gives 0) does not take the steering
# from the keys. Before, the switch used |x| > 0.05: a stick resting at 0.07 claimed the steering every frame and
# delivered angle 0, so the keys could not steer (not built as a switch here; the 0.07 case below is that situation).
# Cases: stick at 0.07 with a key held (the key steers); stick at 0.07, no key, the stick steered before (it keeps the
# steering, angle 0: as before); a stick beyond the dead zone takes over, also from a held key; a key after the stick
# takes it back; no gamepad connected; and the switch agrees with analog_target around the dead zone's edge (a stick
# that takes over always gives an angle, one that does not gives 0).
# Then PlayerInput.poll through the real InputMap (project.godot [input]) against main.gd's old _input_axis (OLD below:
# the stick and the triggers read with Input.get_joy_axis on the first pad), one frame per situation with the state
# carried on: keys only, the stick at rest 0.07 with and without keys, stick 0.5, triggers 0.04 / 0.06 / 1.0, keys over
# triggers, a second pad resting at 0 beside the first; throttle, brake, steering input, steer_pad and pedal_pad equal.
# The pads are synthetic (devices 6 and 7, InputEventJoypadMotion; FakePads stands in for the connected list).
#   Godot --headless --path . -s res://verify/pad_deadzone.gd
# Prints "pad_deadzone: PASS" or "pad_deadzone: FAIL" (exit code 1) with the numbers.
var ok := true
var pi := FakePads.new()
var old := [false, false]    # OLD's steer_pad, pedal_pad (kept from frame to frame as main.gd kept them)
var f := 0
const P0 := 6
const P1 := 7
# [what, pads, keys held, joypad events [device, axis, value] sent the frame before]
var cases := [
	["keys only, no gamepad: left + throttle", [], ["left", "throttle"], []],
	["keys only, gamepad there: left + throttle", [P0], ["left", "throttle"], []],
	["stick resting at 0.07, key left held", [P0], ["left"], [[P0, JOY_AXIS_LEFT_X, 0.07]]],
	["stick resting at 0.07, no key", [P0], [], []],
	["stick at 0.5", [P0], [], [[P0, JOY_AXIS_LEFT_X, 0.5]]],
	["stick back at 0.07 after it steered", [P0], [], [[P0, JOY_AXIS_LEFT_X, 0.07]]],
	["stick at -0.5 with key right held", [P0], ["right"], [[P0, JOY_AXIS_LEFT_X, -0.5]]],
	["key right, stick at rest 0.07", [P0], ["right"], [[P0, JOY_AXIS_LEFT_X, 0.07]]],
	["right trigger 0.04", [P0], [], [[P0, JOY_AXIS_TRIGGER_RIGHT, 0.04]]],
	["right trigger 0.06", [P0], [], [[P0, JOY_AXIS_TRIGGER_RIGHT, 0.06]]],
	["right trigger 1.0, left trigger 0.3", [P0], [], [[P0, JOY_AXIS_TRIGGER_RIGHT, 1.0], [P0, JOY_AXIS_TRIGGER_LEFT, 0.3]]],
	["brake key over the triggers", [P0], ["brake"], []],
	["triggers again after the key", [P0], [], [[P0, JOY_AXIS_TRIGGER_RIGHT, 0.5]]],
	["triggers at 0.04 / 0.0 (pedals stay with the pad)", [P0], [], [[P0, JOY_AXIS_TRIGGER_RIGHT, 0.04], [P0, JOY_AXIS_TRIGGER_LEFT, 0.0]]],
	["two pads, the second resting at 0: stick -0.4, trigger 0.7", [P0, P1], [], [[P1, JOY_AXIS_LEFT_X, 0.0], [P0, JOY_AXIS_LEFT_X, -0.4], [P0, JOY_AXIS_TRIGGER_RIGHT, 0.7]]],
	["two pads, key left", [P0, P1], ["left"], [[P0, JOY_AXIS_LEFT_X, 0.0], [P0, JOY_AXIS_TRIGGER_RIGHT, 0.0]]],
	["pad gone, key left", [], ["left"], []],
]

## PlayerInput with a stand-in list of connected pads.
class FakePads extends PlayerInput:
	var pads: Array[int] = []
	func connected_pads() -> Array[int]:
		return pads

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
		var got: Array = PlayerInput.steer_device(r[1], r[2], r[3], r[4])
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
			var takes: bool = PlayerInput.steer_device(0.0, x, false, true)[0]
			if takes != (car.analog_target(x) != 0.0): bad += 1
			n += 1
	for i in 2001:
		var x := -1.0 + i / 1000.0
		if (PlayerInput.steer_device(0.0, x, false, true)[0] as bool) != (car.analog_target(x) != 0.0): bad += 1
		n += 1
	ok = ok and bad == 0
	print("switch vs analog_target over %d stick positions (edge +- 2e-14 and -1 ... 1): %d disagree -> %s" % [n, bad,
		"ok" if bad == 0 else "FAIL"])
	root.add_child(pi)

## One situation per frame: its events are sent, read on the next frame (Input takes them at the frame's start).
func _process(_d: float) -> bool:
	if f > 0:
		var c: Array = cases[f - 1]
		pi.pads.assign(c[1])
		var want := _old(c[1])
		pi.poll()
		var got := [pi.throttle, pi.brake, pi.steer, pi.steer_pad, pi.pedal_pad]
		var good: bool = got == want
		ok = ok and good
		print("%s: [thr, brk, steer, steer_pad, pedal_pad] %s (old %s) -> %s" % [c[0], str(got), str(want), "ok" if good else "FAIL"])
	for a in ["left", "right", "throttle", "brake"]: Input.action_release(a)
	if f == cases.size():
		print("pad_deadzone: %s" % ("PASS" if ok else "FAIL"))
		quit(0 if ok else 1); return true
	var n: Array = cases[f]
	for a: String in n[2]: Input.action_press(a)
	for e: Array in n[3]:
		var m := InputEventJoypadMotion.new(); m.device = e[0]; m.axis = e[1]; m.axis_value = e[2]
		Input.parse_input_event(m)
	f += 1
	return false

## main.gd's _input_axis before PlayerInput (without the screenshot overrides), the first pad read directly.
func _old(pads: Array) -> Array:
	var thr := Input.get_action_strength("throttle")
	var brk := Input.get_action_strength("brake")
	var st := Input.get_action_strength("left") - Input.get_action_strength("right")
	var sd := PlayerInput.steer_device(st, -Input.get_joy_axis(pads[0], JOY_AXIS_LEFT_X) if pads.size() > 0 else 0.0, old[0],
		pads.size() > 0)
	old[0] = sd[0]; st = sd[1]
	if thr != 0.0 or brk != 0.0: old[1] = false
	if pads.size() > 0:
		var j: int = pads[0]
		var tr := Input.get_joy_axis(j, JOY_AXIS_TRIGGER_RIGHT); var tl := Input.get_joy_axis(j, JOY_AXIS_TRIGGER_LEFT)
		if thr == 0.0 and brk == 0.0 and (tr > 0.05 or tl > 0.05): old[1] = true
		if old[1]: thr = tr; brk = tl
	else:
		old[1] = false
	return [thr, brk, st, old[0], old[1]]
