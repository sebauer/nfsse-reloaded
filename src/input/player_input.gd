class_name PlayerInput
extends Node
## The human player's driving input: keyboard and gamepad through the actions of project.godot's [input] section.
## main.gd adds it as a child, asks it once per simulated frame (poll: the frame's fields below) and once per player
## tick (tick_shift: the tick's shift event), and hands the values to the car as they are; main.gd's screenshot / script overrides (--shot ...,
## --launch, --handbrake) act on top of them. poll's fields, tick_shift and drop_shift are the interface another input
## source (a scripted driver) would provide as well.
## Per input (steering, pedals) the device used last acts: the keys (the game's ramps, 0x483e4 / 0x48990) or the gamepad
## (Reloaded: direct analog input, CarModel.steer_analog / pedal_analog, no ramp). The stick and the triggers are their
## own actions (steer_left_pad / steer_right_pad / throttle_pad / brake_pad), read raw (Input.get_action_raw_strength:
## the axis value itself, not rescaled by the action's deadzone).
## One gamepad is the input device: the first connected one (pad()). project.godot binds the pad events to every device
## (-1, the definition of what each button / axis does); bind_pad rebinds every joypad event of the InputMap to that one
## pad, so for every node and action any other pad does nothing (stick, triggers, buttons; no rumble either).
## One-off presses of the driver (flash) arrive in _unhandled_input and hold for the frame (end_frame); held inputs and
## the shift keys are polled.

const PEDAL_DEAD := 0.05        # a trigger beyond this takes the pedals from the keys (raw axis value)
const NO_PAD := 1000            # the device the pad events are bound to while no gamepad is connected (no joypad has it)

# the frame's input (poll)
var throttle := 0.0             # 0 ... 1
var brake := 0.0                # 0 ... 1
var steer := 0.0                # steering input, + = left (keys: -1 / 0 / 1, stick: its x negated)
var steer_pad := false          # steering with the gamepad's left stick (CarModel.steer_analog); kept from frame to frame
var pedal_pad := false          # pedals with the gamepad's triggers (CarModel.pedal_analog); kept from frame to frame
var handbrake := false          # the game's handbrake (control word bit 0x8000)
var horn := false
var nitro := false              # N + Shift held (CarModel.nitro_keys; acts only with the NITRO cheat)
var shift := 0                  # the shift key level held: 0 none, 1 down (Z), 2 up (A) (tick_shift makes the events)
var flash := false              # the headlight flash pressed this frame (traffic.gd player_flash)

var shift_latch := 0            # Reloaded: a shift key press (2 = up, 1 = down) not yet seen by a tick (shift_for_tick)
var shift_keys := ShiftKeys.new()   # the game's rule level -> event (0x48714, +0x3d5 and the countdown; shift_keys.gd)
static var bound_pad := -1      # the device the InputMap's pad events are bound to now (-1 = every device: project.godot)

func _ready() -> void:
	Input.joy_connection_changed.connect(func(_device: int, _connected: bool) -> void: bind_pad())
	bind_pad()

## Binds every joypad event of the InputMap (project.godot's actions and Godot's ui_* ones) to the one gamepad, pad();
## none connected: to NO_PAD (no pad acts until one is connected). At the start and on every pad connect / disconnect
## (the first pad gone: the next first one takes over). The pads that counted until then first get a release of every
## bound button and axis, flushed into Input before the rebinding, so nothing they held stays pressed (an action held
## by a key stays held). The new pad's axes are sent again with their current values, so a stick or trigger it holds
## acts at once; its buttons count from their next press (a held Start must not pause on a pad change). The InputMap's
## events are edited in place (device only; deadzones and the rest unchanged).
func bind_pad() -> void:
	var pads := connected_pads()
	var dev: int = pads[0] if not pads.is_empty() else NO_PAD
	if dev == bound_pad: return
	var evs: Array[InputEvent] = []
	var buttons := {}; var axes := {}
	for a: StringName in InputMap.get_actions():
		for e: InputEvent in InputMap.action_get_events(a):
			if e is InputEventJoypadButton: evs.append(e); buttons[(e as InputEventJoypadButton).button_index] = true
			elif e is InputEventJoypadMotion: evs.append(e); axes[(e as InputEventJoypadMotion).axis] = true
	var old: Array[int] = []
	if bound_pad == -1: old = pads
	elif bound_pad != NO_PAD: old = [bound_pad]
	for d in old:
		if d == dev: continue
		for b: int in buttons:
			var r := InputEventJoypadButton.new(); r.device = d; r.button_index = b as JoyButton; r.pressed = false
			Input.parse_input_event(r)
		for x: int in axes:
			var m := InputEventJoypadMotion.new(); m.device = d; m.axis = x as JoyAxis; m.axis_value = 0.0
			Input.parse_input_event(m)
	Input.flush_buffered_events()
	for e in evs: e.device = dev
	bound_pad = dev
	if dev == NO_PAD: return
	for x: int in axes:
		var m := InputEventJoypadMotion.new(); m.device = dev; m.axis = x as JoyAxis
		m.axis_value = Input.get_joy_axis(dev, x as JoyAxis)
		Input.parse_input_event(m)
	Input.flush_buffered_events()

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"flash"): flash = true

## The frame's input, once per simulated frame. The shift keys: the level, and a new press latched until a tick takes
## it (the level alone loses a tap between two 30 Hz ticks); the newest press wins, up over down in the same frame as
## for the level.
func poll() -> void:
	throttle = Input.get_action_strength(&"throttle")
	brake = Input.get_action_strength(&"brake")
	var key := Input.get_action_strength(&"left") - Input.get_action_strength(&"right")
	var connected := not connected_pads().is_empty()
	var stick := Input.get_action_raw_strength(&"steer_left_pad") - Input.get_action_raw_strength(&"steer_right_pad")
	var sd := steer_device(key, stick if connected else 0.0, steer_pad, connected)
	steer_pad = sd[0]; steer = sd[1]
	if throttle != 0.0 or brake != 0.0: pedal_pad = false
	if connected:
		var tr := Input.get_action_raw_strength(&"throttle_pad"); var tl := Input.get_action_raw_strength(&"brake_pad")
		if throttle == 0.0 and brake == 0.0 and (tr > PEDAL_DEAD or tl > PEDAL_DEAD): pedal_pad = true
		if pedal_pad: throttle = tr; brake = tl
	else:
		pedal_pad = false
	handbrake = Input.is_action_pressed(&"handbrake")
	horn = Input.is_action_pressed(&"horn")
	nitro = Input.is_action_pressed(&"nitro") and Input.is_action_pressed(&"nitro_shift")
	shift = 2 if Input.is_action_pressed(&"shift_up") else (1 if Input.is_action_pressed(&"shift_down") else 0)
	if Input.is_action_just_pressed(&"shift_up"): shift_latch = 2
	elif Input.is_action_just_pressed(&"shift_down"): shift_latch = 1

## The shift event of the next tick of the player's `car` (0 none, 1 down, 2 up) for the key `level` held (poll's shift,
## or an override): the game's rule (ShiftKeys) on the level, plus a latched press the level cannot show
## (shift_for_tick); `re` = the race (take-over, countdown), `first` = the frame's first tick. Takes or keeps the latch.
func tick_shift(level: int, car: CarModel, re: RaceEnd, first: bool) -> int:
	if car.race_tick == 0: shift_keys.held = 0
	var counting := re != null and re.start != null and re.start.counting()
	var d := shift_for_tick(level, shift_latch, shift_keys.held, counting, first)
	shift_latch = d.y
	if d.z != 0: return shift_keys.press(d.z, level, car, re)
	return shift_keys.tick(d.x, car, re)

## A press not yet seen by a tick is dropped (a reset, the pause: it must not shift the car afterwards).
func drop_shift() -> void:
	shift_latch = 0

## Look back held (read every drawn frame, also while paused).
func looking_back() -> bool:
	return Input.is_action_pressed(&"look_back")

## The frame's one-off presses end (main.gd, at the end of its frame: a press is seen in the frame it arrives in, as
## Input.is_action_just_pressed was).
func end_frame() -> void:
	flash = false

## The one gamepad (input, rumble and direct pad reads): the first connected one (-1: none).
func pad() -> int:
	var pads := connected_pads()
	return pads[0] if not pads.is_empty() else -1

## The connected gamepads (a method of its own so a check can stand in for real pads).
func connected_pads() -> Array[int]:
	return Input.get_connected_joypads()

## Which device steers (poll): `key` = the keys' axis (left - right), `pad` = the stick's x (+ = left), `was` = the stick
## steered before (steer_pad), `connected` = a gamepad is there. The last device used wins: a key turns the stick off, a
## stick outside the steering curve's dead zone (CarModel.STEER_DEAD_ZONE, below it the angle is 0 anyway) turns it on
## and wins over a key held at the same time; inside the dead zone the stick keeps what it had. Returns [steer_pad, the
## steering input]; no gamepad: the keys.
static func steer_device(key: float, pad: float, was: bool, connected: bool) -> Array:
	if not connected: return [false, key]
	var on := was and key == 0.0
	if absf(pad) > CarModel.STEER_DEAD_ZONE: on = true
	return [on, pad if on else key]

## Reloaded's shift latch in front of the game's rule (ShiftKeys: an event on a change of the key level between two
## ticks): `level` = the key held now (0 none, 1 down, 2 up), `latch` = a press since the last tick that took it, `held`
## = the level the last tick read (ShiftKeys.held, +0x3d5), `gated` = the countdown (no press reaches the car), `first` =
## the frame's first tick (only it takes the latch; a later one gets the level, and when the level is the latched key's
## change itself, the latch is spent with it). Returns (the level for the rule, the latch afterwards, a press for
## ShiftKeys.press or 0):
## - no latch, or the countdown: the level; the latch is dropped (a press in the countdown never shifts, not at green).
## - the pressed key still held, or no key held (a tap between two ticks): the press. As the level's own change (the
##   rule sees the latched key) unless the last tick read that key already (released and pressed again, or tapped
##   again right after): then directly, as the level cannot show it.
## - the other key held: when the last tick read neither key, the tap first (the rule sees the latched key; the held
##   key's change follows on the next tick); when it read the held key, the tap directly, the held key stays read (no
##   second shift from it); when it read the latched key, the held key's change and the tap is dropped (one event per
##   tick).
static func shift_for_tick(level: int, latch: int, held: int, gated: bool, first := true) -> Vector3i:
	if latch == 0 or gated: return Vector3i(level, 0, 0)
	if not first: return Vector3i(level, 0 if level == latch and held != level else latch, 0)
	if level == 0 or level == latch:
		if held == latch: return Vector3i(level, 0, latch)
		return Vector3i(latch, 0, 0)
	if held == level: return Vector3i(level, 0, latch)
	if held != latch: return Vector3i(latch, 0, 0)
	return Vector3i(level, 0, 0)

## The keys bound to `action` as text ("Up", "F1", "Shift" ...; " / " between several), from the InputMap.
static func keys_text(action: StringName) -> String:
	var out: PackedStringArray = []
	for e in InputMap.action_get_events(action):
		if e is InputEventKey: out.append((e as InputEventKey).as_text_physical_keycode())
	return " / ".join(out)

## A key list from the InputMap: `items` = [[action or actions, label], ...] -> "R = reset · H = horn · ...".
static func key_help(items: Array) -> String:
	var out: PackedStringArray = []
	for it: Array in items:
		var acts: Array = it[0] if it[0] is Array else [it[0]]
		var k: PackedStringArray = []
		for a: StringName in acts: k.append(keys_text(a))
		out.append(" / ".join(k) + " = " + String(it[1]))
	return " · ".join(out)
