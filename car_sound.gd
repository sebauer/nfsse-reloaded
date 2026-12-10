## The player car's sounds as the EXE drives them (toolkit/docs/EXE.md "Car sound"): engine with its on-throttle
## and off-throttle loop, wind/road noise, tyre squeal per axle, gear shift, the crash one-shots (wall, roadside
## object, landing after a jump, impacts in the crash mode), horn, and the sounds of the track sections: wind in
## tunnels and on bridges, the roadside loop, the bridge rattle and tunnel sound of track 5 (TR6).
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
## (0x52550: COLLSWMT on track number 7 = TR7, COLLSWWT else; COLLSB* with the 8-bit sound setting, not used here).
const CAR_BANK := {"TSUPRA": "SUPRA_SW", "LDIABL": "DIABLOSW", "P911": "911_SW", "CZR1": "ZR1_SW",
		"F512TR": "TR512_SW", "DVIPER": "VIPERSW", "ANSX": "NSX_SW", "MRX7": "RX7_SW", "TRAFFC": "TRAFFC"}
const COLL_BANK := "COLLSWWT"
const COLL_BANK_TR7 := "COLLSWMT"
## Track numbers [0x4da12] (CarModel.TRACK_NUMBERS) with ambient sounds of their own (0x53338)
const TRACK_TR6 := 5         # bridge rattle (slot 33) and random tunnel sound (slot 80)
const TRACK_TR7 := 7         # COLLSWMT bank, left roadside loop = slot 61 at pitch 0

# slots (0x52670, 0x52b10, 0x52c38, 0x5316c, 0x533f1)
const SLOT_ENGINE_ON := 1
const SLOT_ENGINE_OFF := 2
const SLOT_HORN := 3
const SLOT_SHIFT := 32
const SLOT_WALL := 35
const SLOT_PROP := 33               # roadside object knocked over: 0x52d2c(-1, 2, 0xa) -> 0x52c38 (0x1ef94)
const SLOT_LAND := 37               # landing after more than 10 ticks in the air: 0x52ea8(-1, 4, 1) -> 0x52c38 (0x38b44)
const SLOT_SKID_FRONT_DIRT := 38
const SLOT_SKID_REAR_DIRT := 40
const SLOT_WIND := 41
const SLOT_SKID_FRONT := 42
const SLOT_SKID_REAR := 43
const SLOT_ROADSIDE := 62
const SLOT_ROADSIDE_TR7 := 61       # COLLSWMT has 61 instead of 62
const SLOT_BRIDGE_TR6 := 33         # track 5 bridges: restarted on voice 4 every tick (0x5356d)
const SLOT_TUNNEL_TR6 := 80         # track 5 tunnels: now and then on voice / channel 15 (0x53471)
# mixer channels the slots above end up on (the channel masks of their headers)
const CH_ENGINE_OFF := 1
const CH_FRONT := 4          # front tyres, and every one-shot of the car: shift sound, crashes
const CH_WIND := 5
const CH_ENGINE_ON := 6
const CH_ROADSIDE := 11
const CH_REAR := 12
const CH_HORN := 14
## Volume of slot 33 on the bridges of track 5 (jump table 0x5331c in the code), index = 2 x speed / 10 - 2
## (speed in whole m/s, car +0x70): 10..14 m/s 25, 15..24 30, 25..29 40, 30..34 50, 35..39 65, 40..44 75;
## outside the table (below 10 m/s, from 45 m/s on) 2 x speed, at most 127.
const BRIDGE_VOLUME: Array[int] = [0x19, 0x1e, 0x1e, 0x28, 0x32, 0x41, 0x4b]

## Volume curve of the engine crossfade, data 0xdf50 (129 dwords), index = smoothed throttle / 2.
const VOLUME_CURVE: Array[int] = [0, 3, 7, 10, 13, 16, 19, 22, 24, 27, 29, 31, 33, 35, 37, 39, 41, 43, 45,
		46, 48, 50, 51, 53, 54, 55, 57, 58, 60, 61, 62, 63, 65, 66, 67, 68, 69, 70, 71, 72, 73, 74, 75, 76,
		77, 78, 79, 80, 81, 82, 83, 84, 84, 85, 86, 87, 88, 88, 89, 90, 91, 91, 92, 93, 94, 94, 95, 96, 96,
		97, 98, 98, 99, 100, 100, 101, 101, 102, 103, 103, 104, 104, 105, 106, 106, 107, 107, 108, 108,
		109, 109, 110, 110, 111, 111, 112, 112, 113, 113, 114, 114, 115, 115, 116, 116, 117, 117, 118,
		118, 119, 119, 119, 120, 120, 121, 121, 122, 122, 122, 123, 123, 124, 124, 125, 125, 125, 126,
		127, 127]
const TUNNEL_MODES: Array[int] = [4, 7, 9, 12, 13]     # node +7 (0x400af): car +0x4aa
const BRIDGE_MODES: Array[int] = [5, 18]               # car +0x4c6: the wind pitch swings (track 5: slot 33)
const ROADSIDE_LEFT_MODES: Array[int] = [14, 17]       # car +0x4ca: slot 62 on the left
const ROADSIDE_RIGHT_MODES: Array[int] = [15, 18]      # car +0x4ce: slot 62 on the right

## Not confirmed: that the mixer scales the amplitude linearly with the 0..127 volume.
const VOLUME_IS_LINEAR := true
## Pan 0 = left. From the game's own geometry (0x7fb58 / 0x52ac8): a car to the left of the outside camera gets
## pan 0, one to its right 127. Not confirmed in the mixer itself (which output the library's first pan value
## feeds); set false to swap the sides.
const PAN_ZERO_IS_LEFT := true
## The right wall gets pan angle 0xd7 in the cockpit views (0x40512: the lateral offset of the car is positive,
## the branch of node +1 / +3 = verge_r / barrier_r), the left one 0x28: the same side as the camera geometry.
const WALL_RIGHT_IS_ANGLE_D7 := true
## The cockpit squeal pan is -(car +0x411) x 6 (0x7fd1b negates it); +0x411 has the sign of Reloaded's
## `accel_lat` (emulated: verify/emu/sound.py).
const SKID_PAN_SIGN := -1.0
## The game plays the shift sound only in the cockpit view ([0x49ecc] = 0). True = Reloaded plays it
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
# the camera as the sound code sees it (0x7fb58): position [0x49edc], heading [0x49f10] and the car's position,
# set by set_listener; Reloaded axes, the same frame for both positions
var listener_pos := Vector3.ZERO
var listener_yaw := 0.0      # camera heading in game units (1/256 circle, TRI axes: 0 = +z, positive towards TRI +x)
var source_pos := Vector3.ZERO
var horn := false            # car +0x4ba (horn key)
var last_events: Array[String] = []   # one-shots started in the last tick (for logs)
## The logic targets of the last sound pass (verify/sound_logic.gd): eng [on, off, pitch], wind [vol, pitch], front /
## rear [slot, vol, pitch] ([] = none), road [slot, vol, pitch, pan] (roadside loop, absent = untouched), horn vol
## (-1 = off), shots [[slot, vol], ...] one-shots asked for, tshot = volume of the TR6 tunnel one-shot (-1 = none).
var logic := {}

# state of the EXE's sound code
var throttle_smooth := 0     # [0xe368]
var wind_pitch := 64         # [0xe360]
var wind_swing_up := false   # [0xe36c]
var roadside_vol := 0        # [0xe370]
var roadside_pan := 0        # [0xe374]
var rear_pitch := 64         # [0xded8 + 4 x 12]: the rear squeal keeps the pitch it started with
var engine_pitch := 0        # [0xe364]

## Reloaded only, not EXE behaviour: the game switches what depends on the tunnel flag (car +0x4aa, from the node
## mode) on and off from one tick to the next at a portal: the wind / road noise (slot 41 on channel 5: volume
## + 20, pitch 94, no outside-view x 0.6) and on track 5 (TR6) the random slot 80 one-shots. With smooth_tunnel
## the wind's volume and pitch crossfade between the open-road and the tunnel values over tunnel_fade seconds,
## and slot 80 is faded in and out with the same ramp (a one-shot still playing after the portal fades out
## instead of playing on). Engine, tyres and the rest are untouched, and so are the game's rand() calls.
## Off = exactly the game's values every tick (the EXE comparisons run with it off).
var smooth_tunnel := true
var tunnel_fade := 0.25      # seconds for a full fade (0 = switch at once, like the game)
var tunnel_mix := 0.0        # 0 = open road, 1 = tunnel; follows +0x4aa at once while smooth_tunnel is off
var _tunnel_shot: Channel    # the channel of the last slot 80 one-shot and its unfaded volume
var _tunnel_shot_vol := 0
## Tests only: values for the game's random number calls (0x91e04, low 16 bits used), taken before randi()
var rand_feed: Array = []
var _car_name := ""          # the car whose banks are loaded
var _coll_loaded := ""       # the collision bank loaded with it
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
	_car_name = car_name
	_coll_loaded = _coll_bank()
	var bank: String = CAR_BANK.get(car_name.trim_suffix("_tuned"), "")
	if bank == "":
		hint = "No sound: no sound bank known for %s" % car_name
		return hint
	for b in [bank, _coll_loaded]:
		var err := _load_bank(b)
		if err != "":
			slots.clear()
			hint = "No sound: %s\npython3 toolkit/nfsse/bnk.py export <game>/SIMDATA/SOUNDBNK cars/sounds" % err
			return hint
	_reset_state()
	_start_loops()
	return ""

## Collision bank for the car's track (0x52550): COLLSWMT on track 7, else COLLSWWT.
func _coll_bank() -> String:
	return COLL_BANK_TR7 if car != null and car.track_number == TRACK_TR7 else COLL_BANK

## The game's rand() (0x91e04), the low 16 bits as the sound code uses them.
func _rand16() -> int:
	if not rand_feed.is_empty(): return int(rand_feed.pop_front()) & 0xffff
	return randi() & 0xffff

func _reset_state() -> void:
	# [0xe36c] starts as 1 in the EXE's data (not reset per race): the first bridge swings the pitch up
	throttle_smooth = 0; wind_pitch = 64; wind_swing_up = true
	roadside_vol = 0; roadside_pan = 0; rear_pitch = 64; engine_pitch = 0
	tunnel_mix = 0.0; _tunnel_shot = null

func _load_bank(bank: String) -> String:
	return read_bank(bank, slots)

## Reads the samples of sound bank `bank` (cars/sounds/<bank>) into `out`: slot number -> {"stream", "meta"}.
## Returns "" or what is missing. Shared with the opponents' engine and tyre sounds (opponent_sound.gd).
static func read_bank(bank: String, out: Dictionary) -> String:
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
		out[int(str(key))] = {"stream": stream, "meta": m}
	return ""

## Reads a PCM WAV written by bnk.py without the editor's import; the loop comes from the JSON.
static func _load_wav(path: String, m: Dictionary) -> AudioStreamWAV:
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

## The camera for the sound code: its transform (it looks along -z) and the car's position, both in the same
## frame (main.gd: once per frame before the physics steps).
func set_listener(cam: Transform3D, car_pos: Vector3) -> void:
	listener_pos = cam.origin; source_pos = car_pos
	var f := -cam.basis.z
	listener_yaw = atan2(-f.x, f.z) * 128.0 / PI     # TRI x = -Reloaded x

## 0x7fb58: distance (16.16 metres) and angle (1/256 circle, 0 = ahead, 0x40 = left, 0x80 = behind) of a point
## seen from the camera. The distance is the game's estimate: of |dx|, |dz| the larger + 1/4 of the smaller, then
## the same with |dy|. The angle is the camera heading minus the direction to the point (atan2 0x3e7ec), 0..255.
static func camera_geometry(src: Vector3, cam: Vector3, cam_yaw: float) -> Vector2i:
	var dx := int((cam.x - src.x) * 65536.0)          # TRI x = -Reloaded x
	var dy := absi(int((src.y - cam.y) * 65536.0))
	var dz := int((src.z - cam.z) * 65536.0)
	var a := int(floorf(atan2(float(dx), float(dz)) * 128.0 / PI * 65536.0))
	var ang := (int(floorf(cam_yaw * 65536.0)) - a) & 0xffffff
	var ax := absi(dx); var az := absi(dz)
	var m := (az >> 2) + ax if az < ax else az + (ax >> 2)
	var d := (m >> 2) + dy if m < dy else m + (dy >> 2)
	return Vector2i(d, ang >> 16)

## Slot of a one-shot played through voice -1 (0x52c38) by type, kind and force (16.16, integer part used):
## 13 = shift sound; 2 / 9 = wall; 2 / 10 = roadside object; 4 / 1 = landing, and a crash-mode impact with the
## wheels down; 2 / 1 = crash-mode impact on another side (and car against car): 36 above 80, 34 above 22,
## 35 above 16, else 33; other types: 36 above 110, 34 above 60, else 33; 12 and 14 = none.
static func crash_slot(typ: int, kind: int, force: int) -> int:
	var f := force >> 16
	if typ == 14 or typ == 12: return 0
	if typ == 13: return SLOT_SHIFT
	if typ == 4 and kind == 1: return SLOT_LAND
	if typ == 2 and kind == 9: return SLOT_WALL
	if typ == 2 and kind == 10: return SLOT_PROP
	if typ == 2 and kind == 1:
		if f > 0x50: return 36
		if f > 0x16: return 34
		if f > 0x10: return 35
		return 33
	if f > 0x6e: return 36
	if f > 0x3c: return 34
	return 33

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
	if car == null: return
	# the game loads the collision bank per race (0x52774): reload it when the track changed to or from TR7
	if _car_name != "" and _coll_bank() != _coll_loaded: load_car(_car_name)
	if slots.is_empty(): return
	sound_pass(camera_geometry(source_pos, listener_pos, listener_yaw))

## One sound pass with the camera geometry `geo` (0x7fb58: distance 16.16 m, angle 1/256 circle).
func sound_pass(geo: Vector2i) -> void:
	for c: Channel in channels.values():
		if not c.loop and c.ticks_left > 0.0: c.ticks_left -= 1.0
	logic = {"shots": []}
	if fx_volume <= 0:
		# the game's sound pass returns at once (0x53366) and leaves the channels as they are;
		# Reloaded turns them down so that the slider's 0 is silence
		for c: Channel in channels.values(): _update(c, 0, c.pitch, c.pan)
		return
	# the cockpit views (camera mode <= 1) use distance 1 / angle 0 for the engine pass (0x7ff60) and distance 0
	# for tyres and horn (0x7fd3a)
	_events(geo)
	_engine_and_wind(1 if in_car else geo.x, 0 if in_car else geo.y)
	_skids(0 if in_car else geo.x, geo.y)
	_horn(0 if in_car else geo.x, geo.y)
	var ts := -1
	for c: Channel in channels.values():
		if c.slot == SLOT_TUNNEL_TR6 and c.active(): ts = c.vol
	logic.tshot = ts

## One-shots the physics tick asks for: shift sound (0x40c93), wall crash (0x404f0), roadside object (0x1ef94),
## landing (0x38b44) and the impacts of the crash mode (0x1e1e7). All go through 0x52d2c with voice -1:
## channel 4 (or 5), pitch 64 (plus the slot's random detune), volume = the distance volume, pan by an angle;
## the force only picks the slot (0x52c38). geo = camera_geometry() of this tick.
func _events(geo: Vector2i) -> void:
	if car.shift_sound and (in_car or SHIFT_SOUND_IN_ANY_VIEW):
		# fixed distance 1 and pan angle 0xf0: a little to the right, where the gear lever is
		_one_shot(SLOT_SHIFT, distance_volume(1), angle_pan(0xf0))
	if car.wall_crash > 0.0:
		# in the cockpit views distance 1 and angle 0xd7 / 0x28 by the wall's side, else the camera (0x40509)
		var right := car.wall_crash_side > 0
		var a := 0xd7 if right == WALL_RIGHT_IS_ANGLE_D7 else 0x28
		var force := int(car.wall_crash * 65536.0) * 20                # 0x52e40: force x 20 (slot 35 anyway)
		if in_car: _crash_one_shot(2, 9, force, 1, a)
		else: _crash_one_shot(2, 9, force, geo.x, geo.y)
	# a knocked-over prop (0x1ef55): only within 9 segments of the camera's segment (the camera follows the
	# player here); distance and angle from the camera in every view
	if car.prop_hit >= 0:
		_crash_one_shot(2, 10, 0x10000, geo.x, geo.y)
	# landing after more than 10 ticks in the air (0x38b0b, the view car only): slot 37 at distance 1 and angle 0
	# in every view, whatever the vertical speed (passed as the force, unused by type 4 / 1)
	if car.landed:
		_crash_one_shot(4, 1, int(car.landing * 65536.0), 1, 0)
	# crash mode (0x1e101): an impulse above the running level, type 4 with the wheels down (slot 37), 2 else
	# (slot by impulse x 20); distance and angle from the camera in every view
	if car.crash_sound != 0:
		_crash_one_shot(car.crash_sound, 1, int(car.crash_impact * 65536.0) * 20, geo.x, geo.y)

## A car-to-car contact (car_collision.gd, the game's 0x1c6a4 -> 0x52e40(-1, type 2, kind 2, j)): slot by 20 x the
## normal impulse j (36 above 110, 34 above 60, else 33), volume by the distance of `src` (the contact point) to the
## camera, pan by its angle; pitch 64. Played at once (the collisions run after the car's tick and its sound pass).
func car_hit(j: float, src: Vector3) -> void:
	if car == null or slots.is_empty() or fx_volume <= 0: return
	var geo := camera_geometry(src, listener_pos, listener_yaw)
	_crash_one_shot(2, 2, int(j * 65536.0) * 20, geo.x, geo.y)

## 0x52d2c with voice -1: slot from type / kind / force, volume = distance volume, pan from the angle.
func _crash_one_shot(typ: int, kind: int, force: int, dist: int, angle: int) -> void:
	var slot := crash_slot(typ, kind, force)
	if slot > 0: _one_shot(slot, distance_volume(dist), angle_pan(angle))

func _one_shot(slot: int, vol: int, pan: int) -> Channel:
	if logic.has("shots"): logic.shots.append([slot, mini(vol, 127)])
	var c := _start(slot, pan, _scaled(mini(vol, 127)), 64)
	if c != null: last_events.append("slot %d ch %d vol %d pan %d" % [slot, c.index, c.vol, pan])
	else: last_events.append("slot %d not played (channel busy)" % slot)
	return c

## 0x53338: roadside loop, wind / road noise, the ambient sounds of track 5, engine. dist / angle: 1 / 0 in the
## cockpit views, else the camera's. Ambient sounds are never panned or faded by the camera.
func _engine_and_wind(dist: int, angle: int) -> void:
	var mode := _mode()
	var track_no := car.track_number
	# roadside loop (slot 62, voice / channel 11): fades in by 5 per tick next to the objects, out again after
	# (0x5337a). On track 7 the left side plays slot 61 at pitch 0 (an octave down); the right side and the
	# fade-out still ask for 62, which COLLSWMT lacks: the library refuses it and 61 keeps its last volume.
	var side := 0
	if mode in ROADSIDE_LEFT_MODES: side = -1
	elif mode in ROADSIDE_RIGHT_MODES: side = 1
	if side != 0:
		roadside_pan = 0 if side < 0 else 127
		if roadside_vol < 0x7a: roadside_vol += 5
		if side < 0 and track_no == TRACK_TR7:
			_loop_on(CH_ROADSIDE, SLOT_ROADSIDE_TR7, 0, roadside_vol, roadside_pan)
			logic.road = [SLOT_ROADSIDE_TR7, roadside_vol, 0, roadside_pan]
		else:
			_loop_on(CH_ROADSIDE, SLOT_ROADSIDE, 64, roadside_vol, roadside_pan)
			logic.road = [SLOT_ROADSIDE, roadside_vol, 64, roadside_pan]
	elif roadside_vol >= 5:
		roadside_vol -= 5
		_loop_on(CH_ROADSIDE, SLOT_ROADSIDE, 64, roadside_vol, roadside_pan)
		logic.road = [SLOT_ROADSIDE, roadside_vol, 64, roadside_pan]

	# wind / road noise (slot 41, channel 5): volume 2 x speed, pitch by what the car drives on (0x53434)
	var speed := int(car.speed_est)                # car +0x70, whole m/s
	var wv := speed * 2
	var tunnel := mode in TUNNEL_MODES
	var bridge := mode in BRIDGE_MODES
	_tunnel_mix_step(tunnel)                       # Reloaded only (smooth_tunnel)
	if tunnel:
		wind_pitch = 0x5e; wv += 0x14
		if track_no == TRACK_TR6:
			# three rand() calls per tick; about once in 30 ticks slot 80 starts on voice 15 with a random
			# volume and pan 0..126, pitch 64 (plus the slot's random detune of +-600 cents)
			var r_vol := (_rand16() * 127) >> 16
			var r_pan := (_rand16() * 127) >> 16
			if (_rand16() * 30) >> 16 == 0:
				var c := _one_shot(SLOT_TUNNEL_TR6, r_vol, r_pan)
				if c != null:
					_tunnel_shot = c
					_tunnel_shot_vol = c.vol
	elif bridge and track_no == TRACK_TR6:
		# slot 33 (a crash sample) restarted on voice 4 every tick, centred, pitch 64, volume by speed band;
		# the wind keeps its pitch; the front squeal (voice 4 as well) waits behind it
		var band := wv / 10 - 2
		_one_shot(SLOT_BRIDGE_TR6, BRIDGE_VOLUME[band] if band >= 0 and band <= 6 else wv, 64)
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
	_tunnel_shot_fade()                                             # Reloaded only (smooth_tunnel)
	var wind_out := _wind_fade(Vector2i(wv, wind_pitch), tunnel, speed, dist)   # Reloaded only (smooth_tunnel)
	logic.wind = [wind_out.x, wind_out.y]
	var wind := _channel(CH_WIND)
	if wind.slot == SLOT_WIND: _update(wind, _scaled(wind_out.x), wind_out.y, wind.pan)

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
	logic.eng = [on, off, engine_pitch]
	var pan := angle_pan(angle)                                     # 0x537b3
	var e_on := _channel(CH_ENGINE_ON)
	if e_on.slot != SLOT_ENGINE_ON: e_on = _start(SLOT_ENGINE_ON, pan, _scaled(on), engine_pitch)   # 0x53856
	if e_on != null: _update(e_on, _scaled(on), engine_pitch, pan)
	var e_off := _channel(CH_ENGINE_OFF)
	if e_off.slot == SLOT_ENGINE_OFF: _update(e_off, _scaled(off), engine_pitch, pan)

## Reloaded only (see smooth_tunnel): moves tunnel_mix towards the tunnel flag of this tick by one tick's share
## of tunnel_fade; with smooth_tunnel off (or no fade time) it follows the flag at once, as the game does.
func _tunnel_mix_step(tunnel: bool) -> void:
	var target := 1.0 if tunnel else 0.0
	if not smooth_tunnel or tunnel_fade <= 0.0: tunnel_mix = target
	else: tunnel_mix = move_toward(tunnel_mix, target, 1.0 / (tunnel_fade * CarModel.TICK))

## Reloaded only: the slot 80 one-shot of the TR6 tunnels at its start volume x tunnel_mix, so it fades in at the
## portal and fades out (and stops) after it. Does nothing with smooth_tunnel off.
func _tunnel_shot_fade() -> void:
	if _tunnel_shot == null or not smooth_tunnel: return
	var c := _tunnel_shot
	if c.slot != SLOT_TUNNEL_TR6 or not c.active():
		_tunnel_shot = null
		return
	if tunnel_mix <= 0.0:
		_stop(c)
		_tunnel_shot = null
		return
	var v := roundi(_tunnel_shot_vol * tunnel_mix)
	if v != c.vol: _update(c, v, c.pitch, c.pan)

## Reloaded only: wind volume / pitch after the tunnel crossfade. game = the EXE's values of this tick (wv,
## wind_pitch). The other side of the fade is computed without touching the sound state: in a tunnel the open-road
## branch (road or shoulder; a node is never tunnel and bridge at once), outside the tunnel branch. At mix 0 or 1
## (always with smooth_tunnel off) the game's values are returned unchanged.
func _wind_fade(game: Vector2i, tunnel: bool, speed: int, dist: int) -> Vector2i:
	if tunnel_mix == (1.0 if tunnel else 0.0): return game
	var open := game; var tun := game
	if tunnel:
		var v := speed * 2
		var p := 0x40
		if car.surface != 0:
			v += v / 4
			p = 0x18
		v = mini(v, 127)
		if dist > 2: v = v * 6 / 10
		open = Vector2i(v, p)
	else:
		tun = Vector2i(mini(speed * 2 + 0x14, 127), 0x5e)
	return Vector2i(roundi(lerpf(open.x, tun.x, tunnel_mix)), roundi(lerpf(open.y, tun.y, tunnel_mix)))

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

## 0x7fcbc: tyre squeal from the slide amounts of the axles (car +0x405 / +0x409). dist / angle: the camera's
## outside the cockpit views; in them dist 0, the front panned by the lateral acceleration, the rear centred.
func _skids(dist: int, angle: int) -> void:
	var dirt: bool = car._surface().spin               # traction flag of the surface (0x7fd7a)
	var raw_f := int(car.slide_f * 65536.0)
	var raw_r := int(car.slide_r * 65536.0)
	var dv := distance_volume(dist + 1)
	# front (channel 4): pitch = slide amount, volume = slide amount x distance volume / 128 (full at once)
	var front := _channel(CH_FRONT)
	if raw_f > 0:
		var pan := angle_pan(angle)
		if in_car:      # in the car the squeal is panned by the lateral acceleration x 6 (0x7fd1b)
			pan = angle_pan(((int(car.accel_lat * SKID_PAN_SIGN * 65536.0) * 6) & 0xffffff) >> 16)
		_loop_on(CH_FRONT, SLOT_SKID_FRONT_DIRT if dirt else SLOT_SKID_FRONT, raw_f >> 16,
				mini((raw_f * dv) >> 7, 127), pan)
		logic.front = [SLOT_SKID_FRONT_DIRT if dirt else SLOT_SKID_FRONT, mini((raw_f * dv) >> 7, 127), mini(raw_f >> 16, 127)]
	else:
		logic.front = []
		if front.slot >= 0x26 and front.slot <= 0x2e: _stop(front)
	# rear (channel 12): the pitch is the slide amount at the moment the squeal starts
	var rear := _channel(CH_REAR)
	var slot_r := SLOT_SKID_REAR_DIRT if dirt else SLOT_SKID_REAR
	if raw_r > 0:
		if rear.slot != slot_r: rear_pitch = raw_r >> 16
		_loop_on(CH_REAR, slot_r, rear_pitch, dv, 64 if in_car else angle_pan(angle))   # 0x7fd3a: angle 0x80
		logic.rear = [slot_r, dv, mini(rear_pitch, 127)]
	else:
		logic.rear = []
		if rear.slot >= 0x26 and rear.slot <= 0x2e: _stop(rear)

## Horn (0x7fe3d -> 0x5316c): slot 3 on channel 14 while the key is down, volume by distance; centred below
## distance 2 (the cockpit views), else panned by the camera angle.
func _horn(dist: int, angle: int) -> void:
	var c := _channel(CH_HORN)
	logic.horn = distance_volume(dist) if horn else -1
	if horn: _loop_on(CH_HORN, SLOT_HORN, 64, distance_volume(dist), 64 if dist < 2 else angle_pan(angle))
	elif c.slot >= 0: _stop(c)

## --- The opponent's horn (the game's 0x80974 / 0x80a60; ai_racecraft.gd decides when, AiRacecraft.honking) ---
## The game honks on voice 4 with the slot of table 0x6fa80 by car index (65 for car 1, the Head To Head opponent; 63,
## the collision bank's horn, for cars 2 ... 9) and the pitch of table 0x6faa8 (64 for a racer's own honk) x the Doppler
## factor of 0x7ff88: 27.8 / (27.8 + the change of the camera distance since the last tick, 16.16 m), no sound in a tick
## where that change is 9.375 m or more; volume = the distance volume (0x7fb2c: 127 at 0 m, 0 from 32 m) through the
## curve at data 0xdf50 (VOLUME_CURVE), pan by the camera angle (0x52ac8); stopped when the honk ends. Slot 65 lives in the
## opponent car's bank O<car>MB (the car's own horn sample). Reloaded plays it on a channel of its own (AI_HORN_CH,
## beyond the game's 16) so it never takes or is taken by another sound.
const AI_HORN_BANK := {"TSUPRA": "OSUPMB", "LDIABL": "ODIAMB", "P911": "O911MB", "CZR1": "OZR1MB", "F512TR": "O512MB",
		"DVIPER": "OVIPMB", "ANSX": "ONSXMB", "MRX7": "ORX7MB"}
const SLOT_AI_HORN := 65
const AI_HORN_CH := 16
const AI_HORN_PITCH := 64          # table 0x6faa8 [0]: a racer's own honk
var ai_horn_snd := {}              # {"stream", "meta"} of the opponent bank's slot 65; {} = none (no export, no bank)
var _ai_horn_d := -1               # camera distance of the honking car in the last tick (16.16 m), -1 = none

## Loads the horn of the opponent's car (PBS name). Returns "" or why it stays silent.
func load_ai_horn(car_name: String) -> String:
	ai_horn_snd = {}
	var bank: String = AI_HORN_BANK.get(car_name.trim_suffix("_tuned"), "")
	if bank == "": return "No opponent horn: no bank known for %s" % car_name
	var dir := "%s/%s" % [SOUND_DIR, bank]
	var path := "%s/%s.json" % [dir, bank]
	if not FileAccess.file_exists(path): return "No opponent horn: %s missing" % ProjectSettings.globalize_path(path)
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(data) != TYPE_DICTIONARY: return "No opponent horn: cannot read %s.json" % bank
	var m: Variant = (data as Dictionary).get("slots", {}).get(str(SLOT_AI_HORN))
	if typeof(m) != TYPE_DICTIONARY: return "No opponent horn: %s has no slot %d" % [bank, SLOT_AI_HORN]
	var stream := _load_wav("%s/%s" % [dir, str(m.get("file", ""))], m)
	if stream == null: return "No opponent horn: cannot read %s/%s" % [bank, str(m.get("file", ""))]
	ai_horn_snd = {"stream": stream, "meta": m}
	return ""

## Per physics tick: the opponent's horn on / off, its car at `src` (Reloaded position, camera geometry 0x7fb58).
func ai_horn(on: bool, src: Vector3) -> void:
	if not on or ai_horn_snd.is_empty() or fx_volume <= 0:
		if channels.has(AI_HORN_CH) and channels[AI_HORN_CH].slot >= 0: _stop(channels[AI_HORN_CH])
		_ai_horn_d = -1
		return
	var geo := camera_geometry(src, listener_pos, listener_yaw)
	var dd := geo.x - _ai_horn_d if _ai_horn_d >= 0 else 0
	_ai_horn_d = geo.x
	if absi(dd) >= 0x96000: return                         # 0x7ff88 gives 0: no sound this tick
	@warning_ignore("integer_division")
	var pitch := (AI_HORN_PITCH * (0x1bcccc00 / (dd + 0x1bcccc))) >> 8
	var vol := _scaled(VOLUME_CURVE[mini(distance_volume(geo.x), 127)])
	var pan := angle_pan(geo.y)
	var c := _channel(AI_HORN_CH)
	if c.slot == SLOT_AI_HORN and c.active():
		_update(c, vol, pitch, pan)
		return
	var m: Dictionary = ai_horn_snd.meta
	c.slot = SLOT_AI_HORN; c.meta = m; c.priority = int(m.get("priority", 0)); c.loop = true
	c.cents = float(m.get("detune", 0)); c.vol = vol; c.pitch = clampi(pitch, 0, 127); c.pan = pan
	c.player.stream = ai_horn_snd.stream
	_apply(c)
	if c.player.is_inside_tree() and DisplayServer.get_name() != "headless": c.player.play()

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
