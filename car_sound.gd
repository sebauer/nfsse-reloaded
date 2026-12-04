## The player car's sounds as the EXE drives them (toolkit/docs/EXE.md "Car sound"): engine with its on-throttle
## and off-throttle loop, wind/road noise, tyre squeal per axle, gear shift, wall crash, horn and the
## roadside loop of some track sections.
##
## The samples come from the game's sound banks, exported with
## `python3 toolkit/nfsse/bnk.py export <game>/SIMDATA/SOUNDBNK cars/sounds` (EA data, ignored by git).
## The game addresses a sample by its slot number and plays it on one of 16 mixer channels; the slot's
## header says which channels it may use and with which priority. Volume, pitch and pan are 0..127 as in
## the game's sound library; this script keeps them as integers and converts at the very end.
## One call of `_on_tick` per physics tick = one pass of the EXE's 0x53338 + 0x7fcbc.
class_name CarSound
extends Node

const SOUND_DIR := "res://cars/sounds"
## Bank of the player car (EXE table 0x524c0, by car number) and the collision bank of a normal race
## (0x52550; COLLSWMT on track 7, COLLSB* with the 8-bit sound setting).
const CAR_BANK := {"TSUPRA": "SUPRA_SW", "LDIABL": "DIABLOSW", "P911": "911_SW", "CZR1": "ZR1_SW",
		"F512TR": "TR512_SW", "DVIPER": "VIPERSW", "ANSX": "NSX_SW", "MRX7": "RX7_SW", "TRAFFC": "TRAFFC"}
const COLL_BANK := "COLLSWWT"

# slots (0x52670, 0x52b10, 0x52c38, 0x5316c, 0x533f1)
const SLOT_ENGINE_ON := 1
const SLOT_ENGINE_OFF := 2
const SLOT_HORN := 3
const SLOT_SHIFT := 32
const SLOT_WALL := 35
const SLOT_PROP := 33               # roadside object knocked over: 0x52d2c(-1, 2, 0xa) -> 0x52c38 (0x1ef94)
const SLOT_SKID_FRONT_DIRT := 38
const SLOT_SKID_REAR_DIRT := 40
const SLOT_WIND := 41
const SLOT_SKID_FRONT := 42
const SLOT_SKID_REAR := 43
const SLOT_ROADSIDE := 62
# mixer channels the slots above end up on (the channel masks of their headers)
const CH_ENGINE_OFF := 1
const CH_FRONT := 4          # front tyres, and every one-shot of the car: shift sound, crashes
const CH_WIND := 5
const CH_ENGINE_ON := 6
const CH_ROADSIDE := 11
const CH_REAR := 12
const CH_HORN := 14

## Volume curve of the engine crossfade, data 0xdf50 (129 dwords), index = smoothed throttle / 2.
const VOLUME_CURVE: Array[int] = [0, 3, 7, 10, 13, 16, 19, 22, 24, 27, 29, 31, 33, 35, 37, 39, 41, 43, 45,
		46, 48, 50, 51, 53, 54, 55, 57, 58, 60, 61, 62, 63, 65, 66, 67, 68, 69, 70, 71, 72, 73, 74, 75, 76,
		77, 78, 79, 80, 81, 82, 83, 84, 84, 85, 86, 87, 88, 88, 89, 90, 91, 91, 92, 93, 94, 94, 95, 96, 96,
		97, 98, 98, 99, 100, 100, 101, 101, 102, 103, 103, 104, 104, 105, 106, 106, 107, 107, 108, 108,
		109, 109, 110, 110, 111, 111, 112, 112, 113, 113, 114, 114, 115, 115, 116, 116, 117, 117, 118,
		118, 119, 119, 119, 120, 120, 121, 121, 122, 122, 122, 123, 123, 124, 124, 125, 125, 125, 126,
		127, 127]
const TUNNEL_MODES: Array[int] = [4, 7, 9, 12, 13]     # node +7 (0x400af): car +0x4aa
const BRIDGE_MODES: Array[int] = [5, 18]               # car +0x4c6: the wind pitch swings
const ROADSIDE_LEFT_MODES: Array[int] = [14, 17]       # car +0x4ca: slot 62 on the left
const ROADSIDE_RIGHT_MODES: Array[int] = [15, 18]      # car +0x4ce: slot 62 on the right

## Not confirmed: that the mixer scales the amplitude linearly with the 0..127 volume.
const VOLUME_IS_LINEAR := true
## Not confirmed: pan 0 = left (the library's first pan value, channel struct +0x64, is taken as left).
const PAN_ZERO_IS_LEFT := true
## Not confirmed: which wall side gets pan angle 0xd7 (0x40519); taken as the right wall.
const WALL_RIGHT_IS_ANGLE_D7 := true
## Not confirmed: the sign of car +0x411 (lateral acceleration) against the sandbox's `accel_lat`.
const SKID_PAN_SIGN := 1.0
## The game plays the shift sound only in the cockpit view ([0x49ecc] = 0). True = the sandbox plays it
## with `in_car` off as well (not the game's behaviour).
const SHIFT_SOUND_IN_ANY_VIEW := false

## One mixer channel of the game's sound library (16 x 0x28 bytes at data 0x80fa4).
class Channel:
	var index := 0
	var player: AudioStreamPlayer
	var panner: AudioEffectPanner
	var slot := -1               # what plays here, -1 = free
	var priority := 0
	var loop := false
	var ticks_left := 0.0        # one-shots: physics ticks until the sample has run out
	var vol := 0                 # 0..127 as given to the library (before the header volume)
	var pitch := 64
	var pan := 64
	var cents := 0.0
	var meta := {}

	func active() -> bool:
		return slot >= 0 and (loop or ticks_left > 0.0)

var car: CarModel
var slots := {}              # slot number -> {"stream": AudioStreamWAV, "meta": Dictionary}
var channels := {}           # channel index -> Channel
var hint := ""               # why there is no sound (shown in the status line), "" = fine
var fx_volume := 127         # the game's sound effects volume [0x4da67 + 75 x player], 0..127
var in_car := true           # cockpit view: listener in the car; false = chase camera
var listener_distance := 0.0 # metres from the camera to the car, used with in_car = false
var horn := false            # car +0x4ba (horn key)
var last_events: Array[String] = []   # one-shots started in the last tick (for logs)

# state of the EXE's sound code
var throttle_smooth := 0     # [0xe368]
var wind_pitch := 64         # [0xe360]
var wind_swing_up := false   # [0xe36c]
var roadside_vol := 0        # [0xe370]
var roadside_pan := 0        # [0xe374]
var rear_pitch := 64         # [0xded8 + 4 x 12]: the rear squeal keeps the pitch it started with
var engine_pitch := 0        # [0xe364]
var _bus_names: Array[StringName] = []

func _exit_tree() -> void:
	stop_all()
	for n in _bus_names:
		var i := AudioServer.get_bus_index(n)
		if i >= 0: AudioServer.remove_bus(i)
	_bus_names.clear()

## Connects to a car model: one sound pass per physics tick.
func attach(c: CarModel) -> void:
	if car != null and car.ticked.is_connected(_on_tick): car.ticked.disconnect(_on_tick)
	car = c
	if car != null: car.ticked.connect(_on_tick)

## Loads the banks for a car (PBS name, e.g. DVIPER). Returns "" or the reason for staying silent.
func load_car(car_name: String) -> String:
	stop_all()
	slots.clear()
	hint = ""
	var bank: String = CAR_BANK.get(car_name.trim_suffix("_tuned"), "")
	if bank == "":
		hint = "No sound: no sound bank known for %s" % car_name
		return hint
	for b in [bank, COLL_BANK]:
		var err := _load_bank(b)
		if err != "":
			slots.clear()
			hint = "No sound: %s\npython3 toolkit/nfsse/bnk.py export <game>/SIMDATA/SOUNDBNK cars/sounds" % err
			return hint
	_reset_state()
	_start_loops()
	return ""

func _reset_state() -> void:
	throttle_smooth = 0; wind_pitch = 64; wind_swing_up = false
	roadside_vol = 0; roadside_pan = 0; rear_pitch = 64; engine_pitch = 0

func _load_bank(bank: String) -> String:
	var dir := "%s/%s" % [SOUND_DIR, bank]
	var path := "%s/%s.json" % [dir, bank]
	if not FileAccess.file_exists(path): return "%s missing" % ProjectSettings.globalize_path(path)
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(data) != TYPE_DICTIONARY: return "cannot read %s.json" % bank
	var d: Dictionary = data
	var list: Dictionary = d.get("slots", {})
	for key in list:
		var m: Dictionary = list[key]
		var stream := _load_wav("%s/%s" % [dir, str(m.get("file", ""))], m)
		if stream == null: return "cannot read %s/%s" % [bank, str(m.get("file", ""))]
		slots[int(str(key))] = {"stream": stream, "meta": m}
	return ""

## Reads a PCM WAV written by bnk.py without the editor's import; the loop comes from the JSON.
func _load_wav(path: String, m: Dictionary) -> AudioStreamWAV:
	if not FileAccess.file_exists(path): return null
	var b := FileAccess.get_file_as_bytes(path)
	if b.size() < 44 or b.slice(0, 4).get_string_from_ascii() != "RIFF": return null
	var o := 12
	var bits := 16; var ch := 1; var rate := 16000
	var pcm := PackedByteArray()
	while o + 8 <= b.size():
		var id := b.slice(o, o + 4).get_string_from_ascii()
		var n := b.decode_u32(o + 4)
		if id == "fmt ":
			ch = b.decode_u16(o + 10); rate = b.decode_u32(o + 12); bits = b.decode_u16(o + 22)
		elif id == "data":
			pcm = b.slice(o + 8, mini(o + 8 + n, b.size()))
		o += 8 + n + (n & 1)
	if pcm.is_empty(): return null
	var s := AudioStreamWAV.new()
	if bits == 8:
		for i in pcm.size(): pcm[i] = (pcm[i] + 128) & 255      # WAV is unsigned, Godot wants signed
		s.format = AudioStreamWAV.FORMAT_8_BITS
	else:
		s.format = AudioStreamWAV.FORMAT_16_BITS
	s.data = pcm; s.mix_rate = rate; s.stereo = ch == 2
	if bool(m.get("loop", false)):
		s.loop_mode = AudioStreamWAV.LOOP_FORWARD
		s.loop_begin = int(m.get("loop_start", 0)); s.loop_end = int(m.get("loop_end", 0))
	return s

func _channel(i: int) -> Channel:
	if channels.has(i): return channels[i]
	var c := Channel.new()
	c.index = i
	var bus := StringName("NfsCh%d_%d" % [i, get_instance_id()])
	AudioServer.add_bus()
	var bi := AudioServer.bus_count - 1
	AudioServer.set_bus_name(bi, bus)
	AudioServer.set_bus_send(bi, &"Master")
	c.panner = AudioEffectPanner.new()
	AudioServer.add_bus_effect(bi, c.panner)
	_bus_names.append(bus)
	c.player = AudioStreamPlayer.new()
	c.player.bus = bus
	add_child(c.player)
	channels[i] = c
	return c

func stop_all() -> void:
	for c: Channel in channels.values(): _stop(c)

func _stop(c: Channel) -> void:            # 0x531ac -> 0x81814
	c.slot = -1; c.ticks_left = 0.0
	if c.player.playing: c.player.stop()

## Channel for a slot (library 0x98bf5): a free one of the slot's channel mask, else one whose sound
## has a priority not above the new one. null = the sound is not played.
func _allocate(m: Dictionary) -> Channel:
	var mask := int(m.get("flags", 0)); var prio := int(m.get("priority", 0))
	for i in 16:
		if (mask >> i) & 1 != 0 and not _channel(i).active(): return _channel(i)
	for i in 16:
		if (mask >> i) & 1 != 0 and prio >= _channel(i).priority: return _channel(i)
	return null

## Starts a slot (library 0x95a7a: slot, pan, volume, pitch). Returns its channel or null.
func _start(slot: int, pan: int, vol: int, pitch: int) -> Channel:
	if not slots.has(slot): return null
	var m: Dictionary = slots[slot].meta
	var c := _allocate(m)
	if c == null: return null
	c.slot = slot; c.meta = m
	c.priority = int(m.get("priority", 0))
	c.loop = bool(m.get("loop", false))
	# the header's detune and its random part are fixed at the start (0x95be6)
	var spread := float(m.get("detune_random", 0))
	c.cents = float(m.get("detune", 0)) + randf_range(-spread, spread)
	c.vol = vol; c.pitch = pitch; c.pan = pan
	c.player.stream = slots[slot].stream
	_apply(c)
	c.ticks_left = 0.0 if c.loop else float(m.get("samples", 0)) / float(m.get("rate", 16000)) / c.player.pitch_scale * CarModel.TICK
	# headless runs have no mixer: a playback started there is never released (leak warning at exit)
	if c.player.is_inside_tree() and DisplayServer.get_name() != "headless": c.player.play()
	return c

## Rate factor of a channel: the header's detune plus (pitch - 64) x range semitones / 64, in cents,
## truncated like the library does (0xa2181), as a power of two (0xa2196).
static func pitch_scale(pitch: int, range_semitones: int, base_cents: float) -> float:
	var cents := base_cents + float((pitch - 64) * range_semitones * 100 / 64)
	return pow(2.0, cents / 1200.0)

## Channel volume 0..127: header volume x given volume x master / 127^2 (0x9ea7d), master = 127.
static func channel_volume(header_vol: int, vol: int) -> int:
	return header_vol * vol * 127 / 0x3f01

func _apply(c: Channel) -> void:
	var m := c.meta
	c.player.pitch_scale = pitch_scale(c.pitch, int(m.get("pitch_range", 0)), c.cents)
	var v := channel_volume(int(m.get("volume", 127)), c.vol)
	c.player.volume_db = linear_to_db(v / 127.0) if v > 0 else -80.0
	# pan (0xa1fbb): below 64 the second side falls to 2 x pan / 127, above 64 the first side to
	# (127 - pan) x 126 / 62 / 127; Godot's panner does the same with -1..1
	var g := 0.0
	if c.pan < 64: g = c.pan * 2.0 / 127.0 - 1.0
	elif c.pan > 64: g = 1.0 - float((127 - c.pan) * 126 / 62) / 127.0
	c.panner.pan = g if PAN_ZERO_IS_LEFT else -g

func _update(c: Channel, vol: int, pitch: int, pan: int) -> void:
	c.vol = clampi(vol, 0, 127); c.pan = clampi(pan, 0, 127)
	if pitch >= 0 and pitch <= 127: c.pitch = pitch      # the library ignores other values (0x817de)
	_apply(c)

## The engine and wind loops run from the start of a race (0x52670): slot 1 and 2 with volume 0, slot 41.
func _start_loops() -> void:
	_start(SLOT_ENGINE_ON, 64, 0, 64)
	_start(SLOT_ENGINE_OFF, 64, 0, 64)
	_start(SLOT_WIND, 64, 0, 64)

## Volume by the distance to the listener (0x7fb2c): 127 at 0 m, 0 from 32 m on. Raw = 16.16 metres.
static func distance_volume(raw: int) -> int:
	if raw >= 0x200000: return 0
	return (((0x200000 - raw) >> 8) * 127) >> 13

## Pan 0..127 from an angle in 1/256 circle between the view direction and the source (0x52ac8).
static func angle_pan(a: int) -> int:
	var p := a - 0x40
	if a >= 0 and a <= 0x40: p = 0x40 - a
	elif a >= 0xc0 and a <= 0x100: p = 0x13f - a
	return clampi(p, 0, 127)

func _scaled(v: int) -> int:               # x effects volume / 127, as before every library call
	return v * fx_volume / 127

func _mode() -> int:
	if car.track == null or car.track.mode.is_empty(): return 0
	return car.track.mode[car.track.node(car.segment)]

func _on_tick() -> void:
	last_events.clear()
	if car == null or slots.is_empty(): return
	for c: Channel in channels.values():
		if not c.loop and c.ticks_left > 0.0: c.ticks_left -= 1.0
	if fx_volume <= 0:
		# the game's sound pass returns at once (0x53366) and leaves the channels as they are;
		# the sandbox turns them down so that the slider's 0 is silence
		for c: Channel in channels.values(): _update(c, 0, c.pitch, c.pan)
		return
	var dist := 1 if in_car else int(listener_distance * 65536.0)
	_events()
	_engine_and_wind(dist)
	_skids(0 if in_car else dist)
	_horn(0 if in_car else dist)

## One-shots the physics tick asks for: shift sound (0x40c93), wall crash (0x404f0) and roadside object
## (0x1ef94). All go through
## 0x52d2c with voice -1: channel 4, pitch 64, volume by distance only.
func _events() -> void:
	if car.shift_sound and (in_car or SHIFT_SOUND_IN_ANY_VIEW):
		# fixed distance 1 and pan angle 0xf0: a little to the right, where the gear lever is
		_one_shot(SLOT_SHIFT, distance_volume(1), angle_pan(0xf0))
	if car.wall_crash > 0.0:
		var right := car.wall_crash_side > 0
		var a := 0xd7 if right == WALL_RIGHT_IS_ANGLE_D7 else 0x28
		if in_car: _one_shot(SLOT_WALL, distance_volume(1), angle_pan(a))
		else: _one_shot(SLOT_WALL, distance_volume(int(listener_distance * 65536.0)), 64)
	# a knocked-over prop (0x1ef55): only within 9 segments of the view car (always the player here); volume
	# and pan by the car's distance and angle to the camera (0x7fb58), taken here as straight ahead
	if car.prop_hit >= 0:
		_one_shot(SLOT_PROP, distance_volume(1 if in_car else int(listener_distance * 65536.0)), angle_pan(0))

func _one_shot(slot: int, vol: int, pan: int) -> void:
	var c := _start(slot, pan, _scaled(mini(vol, 127)), 64)
	if c != null: last_events.append("slot %d ch %d vol %d pan %d" % [slot, c.index, c.vol, pan])
	else: last_events.append("slot %d not played (channel busy)" % slot)

## 0x53338: roadside loop, wind / road noise, engine.
func _engine_and_wind(dist: int) -> void:
	var mode := _mode()
	# roadside loop (slot 62, channel 11): fades in by 5 per tick next to the objects, out again after
	var side := 0
	if mode in ROADSIDE_LEFT_MODES: side = -1
	elif mode in ROADSIDE_RIGHT_MODES: side = 1
	if side != 0:
		roadside_pan = 0 if side < 0 else 127
		if roadside_vol < 0x7a: roadside_vol += 5
		_loop_on(CH_ROADSIDE, SLOT_ROADSIDE, 64, roadside_vol, roadside_pan)
	elif roadside_vol >= 5:
		roadside_vol -= 5
		_loop_on(CH_ROADSIDE, SLOT_ROADSIDE, 64, roadside_vol, roadside_pan)

	# wind / road noise (slot 41, channel 5): volume 2 x speed, pitch by what the car drives on
	var speed := int(car.speed_est)                # car +0x70
	var wv := speed * 2
	var tunnel := mode in TUNNEL_MODES
	var bridge := mode in BRIDGE_MODES
	if tunnel:
		wind_pitch = 0x5e; wv += 0x14
	elif bridge:
		# the pitch swings between 64 and 94 by speed / 2 per tick
		var step := int(car.speed_est / 2.0)
		wind_pitch += step if wind_swing_up else -step
		if wind_pitch <= 0x40: wind_swing_up = true
		elif wind_pitch > 0x5e: wind_swing_up = false
	elif car.surface != 0:
		wv += wv / 4; wind_pitch = 0x18             # shoulder: louder and 7.5 semitones lower
	else:
		wind_pitch = 0x40
	wv = mini(wv, 127)
	if dist > 2 and not tunnel and not bridge: wv = wv * 6 / 10     # outside views
	var wind := _channel(CH_WIND)
	if wind.slot == SLOT_WIND: _update(wind, _scaled(wv), wind_pitch, wind.pan)

	# engine: pitch from the rpm, volume from the pitch, the two loops crossfaded by the throttle
	engine_pitch = mini(car.rpm * 127 / (int(car.p.redline) + 2000), 127)
	var pedal := car.sound_pedal
	var diff := pedal - throttle_smooth
	if throttle_smooth <= pedal: throttle_smooth += diff / 2       # rises by half the gap per tick
	else: throttle_smooth += diff / 8                               # falls by an eighth (towards zero)
	var i := throttle_smooth >> 1
	var master := mini(((engine_pitch + 0x14) * (distance_volume(dist) + 1)) >> 7, 127)
	var on := (VOLUME_CURVE[i] * master) >> 7
	var off := (VOLUME_CURVE[0x80 - i] * master) >> 7
	var e_on := _channel(CH_ENGINE_ON)
	if e_on.slot != SLOT_ENGINE_ON: e_on = _start(SLOT_ENGINE_ON, 64, _scaled(on), engine_pitch)   # 0x53856
	if e_on != null: _update(e_on, _scaled(on), engine_pitch, 64)
	var e_off := _channel(CH_ENGINE_OFF)
	if e_off.slot == SLOT_ENGINE_OFF: _update(e_off, _scaled(off), engine_pitch, 64)

## Keeps a looping slot on its channel with new values, starting it if needed (0x52ecc).
## A one-shot still running on the channel is not interrupted.
func _loop_on(ch: int, slot: int, pitch: int, vol: int, pan: int) -> void:
	var c := _channel(ch)
	vol = _scaled(mini(vol, 127)); pitch = mini(pitch, 127)
	if c.slot == slot and c.active():
		_update(c, vol, pitch, pan)
	elif c.slot >= 0 and c.slot <= 0x25 and c.active():
		return
	else:
		_start(slot, pan, vol, pitch)

## 0x7fcbc: tyre squeal from the slide amounts of the axles (car +0x405 / +0x409).
func _skids(dist: int) -> void:
	var dirt: bool = car._surface().spin               # traction flag of the surface (0x7fd7a)
	var raw_f := int(car.slide_f * 65536.0)
	var raw_r := int(car.slide_r * 65536.0)
	var dv := distance_volume(dist + 1)
	# front (channel 4): pitch = slide amount, volume = slide amount x distance volume / 128 (full at once)
	var front := _channel(CH_FRONT)
	if raw_f > 0:
		var pan := 64
		if in_car:      # in the car the squeal is panned by the lateral acceleration x 6 (0x7fd1b)
			pan = angle_pan(((int(car.accel_lat * SKID_PAN_SIGN * 65536.0) * 6) & 0xffffff) >> 16)
		_loop_on(CH_FRONT, SLOT_SKID_FRONT_DIRT if dirt else SLOT_SKID_FRONT, raw_f >> 16,
				mini((raw_f * dv) >> 7, 127), pan)
	elif front.slot >= 0x26 and front.slot <= 0x2e:
		_stop(front)
	# rear (channel 12): the pitch is the slide amount at the moment the squeal starts
	var rear := _channel(CH_REAR)
	var slot_r := SLOT_SKID_REAR_DIRT if dirt else SLOT_SKID_REAR
	if raw_r > 0:
		if rear.slot != slot_r: rear_pitch = raw_r >> 16
		_loop_on(CH_REAR, slot_r, rear_pitch, dv, 64)
	elif rear.slot >= 0x26 and rear.slot <= 0x2e:
		_stop(rear)

## Horn (0x7fe3d): slot 3 on channel 14 while the key is down, volume by distance.
func _horn(dist: int) -> void:
	var c := _channel(CH_HORN)
	if horn: _loop_on(CH_HORN, SLOT_HORN, 64, distance_volume(dist), 64)
	elif c.slot >= 0: _stop(c)

## What every active channel plays, for logs and tests.
func state() -> Dictionary:
	var out := {}
	for i: int in channels:
		var c: Channel = channels[i]
		if c.active():
			out[i] = {"slot": c.slot, "vol": c.vol, "pitch": c.pitch, "pan": c.pan,
				"rate": snappedf(c.player.pitch_scale, 0.001),
				"level": channel_volume(int(c.meta.get("volume", 127)), c.vol)}
	return out
