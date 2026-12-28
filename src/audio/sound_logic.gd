## The game's sound logic for one car (toolkit/docs/EXE.md "Car sound"; docs/SOUND.md): per physics tick which sample
## plays with which target volume and pitch, as the EXE's sound pass 0x53338 + 0x7fcbc and the one-shot calls
## 0x52d2c / 0x52c38 compute them (0..127 integers): the engine with its on-throttle and off-throttle loop crossfaded
## through VOLUME_CURVE by the smoothed throttle, pitch from the rpm; wind / road noise by speed and surface; the track
## sections (tunnels, bridges, roadside loops, the TR6 and TR7 rules); tyre squeal per axle; the one-shots (shift
## sound, wall, roadside object, landing, crash mode) with the slot from crash_slot; the horn.
## The output is `logic` (keys below); car_sound.gd (CarSound) plays it on Godot voices and buses. Everything the
## game's 16-channel mixer did on top (channel allocation, priorities, the camera distance / angle, pan) is gone
## (2026-12-09): the logic is always evaluated at the game's cockpit values (distance 1, angle 0) and the 3D voices do
## distance, direction and Doppler. The game's view rules that remain are logic: the wind is turned down to 6 / 10 in
## the outside views (`in_car` false), the shift sound plays in the cockpit views only, and the front squeal's side
## in the cockpit follows the lateral acceleration (`front_pan`).
## The sample banks come from the game, exported with
## `python3 toolkit/nfsse/bnk.py export <game>/SIMDATA/SOUNDBNK gamedata/cars/sounds` (EA data, ignored by git).
## verify/sound_logic.gd compares `logic` tick by tick with the reference recorded from the old mixer port.
class_name SoundLogic
extends RefCounted

const SOUND_DIR := GamePaths.CARS + "/sounds"
## Bank of a car (EXE table 0x524c0, by car number) and the collision bank of a normal race
## (0x52550: COLLSWMT on track number 7 = TR7, COLLSWWT else; COLLSB* with the 8-bit sound setting, not used here).
const CAR_BANK := {"TSUPRA": "SUPRA_SW", "LDIABL": "DIABLOSW", "P911": "911_SW", "CZR1": "ZR1_SW",
		"F512TR": "TR512_SW", "DVIPER": "VIPERSW", "ANSX": "NSX_SW", "MRX7": "RX7_SW", "TRAFFC": "TRAFFC"}
const COLL_BANK := "COLLSWWT"
const COLL_BANK_TR7 := "COLLSWMT"
## The opponent's horn (the game's 0x80974): slot 65 of the opponent car's own bank O<car>MB (table 0x6fa80 by car
## index), pitch 64 (table 0x6faa8, a racer's own honk). The game's Doppler factor and distance curve for it are
## Godot's 3D now.
const AI_HORN_BANK := {"TSUPRA": "OSUPMB", "LDIABL": "ODIAMB", "P911": "O911MB", "CZR1": "OZR1MB", "F512TR": "O512MB",
		"DVIPER": "OVIPMB", "ANSX": "ONSXMB", "MRX7": "ORX7MB"}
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
const SLOT_BRIDGE_TR6 := 33         # track 5 bridges: restarted every tick (0x5356d)
const SLOT_TUNNEL_TR6 := 80         # track 5 tunnels: now and then (0x53471)
const SLOT_AI_HORN := 65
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
## The cockpit squeal side is -(car +0x411) x 6 (0x7fd1b negates it); +0x411 has the sign of Reloaded's
## `accel_lat` (emulated: the old verify/emu/sound.py).
const SKID_PAN_SIGN := -1.0
## The game plays the shift sound only in the cockpit view ([0x49ecc] = 0). True = Reloaded plays it
## with `in_car` off as well (not the game's behaviour).
const SHIFT_SOUND_IN_ANY_VIEW := false

var car: CarModel
var player := true           # the player's car: track sounds (roadside loop, TR6), shift sound; false = an opponent
var in_car := true           # cockpit views (the player's; an opponent is always heard from outside)
var horn := false            # car +0x4ba (horn key); an opponent: AiTactics.honking
var slots := {}              # slot number -> {"stream": AudioStreamWAV, "meta": Dictionary}
var hint := ""               # why there is no sound (status line), "" = fine
## The targets of the last tick:
##   eng [on, off, pitch]       both engine loops (always running)
##   wind [vol, pitch]          slot 41 (always running)
##   front / rear [slot, vol, pitch]   squeal per axle, [] = stopped; front_pan 0..127 = the front's side (64 = centre,
##                              0 = left; only the cockpit pans it)
##   road [slot, vol, pitch, pan]      roadside loop asked for this tick; absent = left as it is (a refused slot too)
##   horn vol (-1 = off), horn_slot
##   tshot vol                  the TR6 tunnel one-shot as it plays now (faded), -1 = none
##   shots [[slot, vol, kind, pan], ...]   one-shots asked for this tick; kind = shift, wall_l, wall_r, prop, land,
##                              crash, hit, tunnel (pan = its side), bridge (the TR6 rattle, restarted every tick)
##   tunnel                     the car is in a tunnel (the reverb follows it)
var logic := {}

# state of the EXE's sound code
var throttle_smooth := 0     # [0xe368]
var wind_pitch := 64         # [0xe360]
var wind_swing_up := false   # [0xe36c]
var roadside_vol := 0        # [0xe370]
var roadside_pan := 0        # [0xe374]
var rear_pitch := 64         # [0xded8 + 4 x 12]: the rear squeal keeps the pitch it started with
var engine_pitch := 0        # [0xe364]
var rear_slot := 0           # what the rear squeal plays (0 = stopped): a new start takes a new pitch
var _tshot_ticks := 0.0      # the TR6 tunnel one-shot: ticks until it has run out, its start volume, now
var _tshot_vol := 0
var _tshot_now := -1

## Reloaded only, not EXE behaviour: the game switches what depends on the tunnel flag (car +0x4aa, from the node
## mode) on and off from one tick to the next at a portal: the wind / road noise (volume + 20, pitch 94, no
## outside-view x 0.6) and on track 5 (TR6) the random slot 80 one-shots. With smooth_tunnel the wind's volume and
## pitch crossfade between the open-road and the tunnel values over tunnel_fade seconds, and slot 80 is faded in and
## out with the same ramp (a one-shot still playing after the portal fades out instead of playing on). Engine, tyres
## and the rest are untouched, and so are the game's rand() calls. Off = exactly the game's values every tick.
var smooth_tunnel := true
var tunnel_fade := 0.25      # seconds for a full fade (0 = switch at once, like the game)
var tunnel_mix := 0.0        # 0 = open road, 1 = tunnel; follows +0x4aa at once while smooth_tunnel is off
## Tests only: values for the game's random number calls (0x91e04, low 16 bits used), taken before randi()
var rand_feed: Array = []
var _car_name := ""          # the car whose banks are loaded
var _coll_loaded := ""       # the collision bank loaded with it

## Loads the banks for a car (PBS name, e.g. DVIPER): its own bank, the collision bank of its track and, for an
## opponent, the horn of its O<car>MB bank. Returns "" or the reason for staying silent.
func load_car(car_name: String) -> String:
	slots.clear()
	hint = ""
	_car_name = car_name
	_coll_loaded = _coll_bank()
	var name := car_name.trim_suffix("_tuned")
	var bank: String = CAR_BANK.get(name, "")
	if bank == "":
		hint = "No sound: no sound bank known for %s" % car_name
		return hint
	for b in [bank, _coll_loaded]:
		var err := read_bank(b, slots)
		if err != "":
			slots.clear()
			hint = "No sound: %s\npython3 toolkit/nfsse/bnk.py export <game>/SIMDATA/SOUNDBNK gamedata/cars/sounds" % err
			return hint
	if not player and AI_HORN_BANK.has(name):
		var horn_slots := {}
		if read_bank(AI_HORN_BANK[name], horn_slots) == "" and horn_slots.has(SLOT_AI_HORN):
			slots[SLOT_AI_HORN] = horn_slots[SLOT_AI_HORN]     # a missing horn bank only silences the horn
	reset()
	return ""

## The track changed to or from TR7 since the banks were loaded (the game loads the collision bank per race, 0x52774).
func needs_reload() -> bool:
	return _car_name != "" and _coll_bank() != _coll_loaded

func car_name() -> String:
	return _car_name

func _coll_bank() -> String:
	return COLL_BANK_TR7 if car != null and car.track_number == TRACK_TR7 else COLL_BANK

## Back to the start of a race: the sound code's state cleared.
func reset() -> void:
	# [0xe36c] starts as 1 in the EXE's data (not reset per race): the first bridge swings the pitch up
	throttle_smooth = 0; wind_pitch = 64; wind_swing_up = true
	roadside_vol = 0; roadside_pan = 0; rear_pitch = 64; engine_pitch = 0; rear_slot = 0
	tunnel_mix = 0.0; _tshot_ticks = 0.0; _tshot_now = -1
	logic = {}

## The horn slot of this car: its own bank's slot 3 (the player) or the O<car>MB bank's 65 (an opponent).
func horn_slot() -> int:
	return SLOT_HORN if player else SLOT_AI_HORN

## Reads the samples of sound bank `bank` (gamedata/cars/sounds/<bank>) into `out`: slot number -> {"stream", "meta"}.
## Returns "" or what is missing.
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

## Rate factor of a sample: the header's detune plus (pitch - 64) x range semitones / 64, in cents, truncated like
## the game's library does (0xa2181), as a power of two (0xa2196).
static func pitch_scale(pitch: int, range_semitones: int, base_cents: float) -> float:
	var cents := base_cents + float((pitch - 64) * range_semitones * 100 / 64)
	return pow(2.0, cents / 1200.0)

## Length of a one-shot slot in physics ticks at pitch 64 and the header's detune (no random part).
func shot_ticks(slot: int) -> float:
	if not slots.has(slot): return 0.0
	var m: Dictionary = slots[slot].meta
	var r := pitch_scale(64, int(m.get("pitch_range", 0)), float(m.get("detune", 0)))
	return float(m.get("samples", 0)) / float(m.get("rate", 16000)) / r * CarModel.TICK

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

## Volume by the distance (0x7fb2c): 127 at 0 m, 0 from 32 m on. Raw = 16.16 metres. The logic only uses it at the
## game's cockpit distances (0 and 1); the real distance is the 3D voices' business.
static func distance_volume(raw: int) -> int:
	if raw >= 0x200000: return 0
	return (((0x200000 - raw) >> 8) * 127) >> 13

## Pan 0..127 (0 = left) from an angle in 1/256 circle (0x52ac8); used for the cockpit squeal's side only.
static func angle_pan(a: int) -> int:
	var p := a - 0x40
	if a >= 0 and a <= 0x40: p = 0x40 - a
	elif a >= 0xc0 and a <= 0x100: p = 0x13f - a
	return clampi(p, 0, 127)

## The game's rand() (0x91e04), the low 16 bits as the sound code uses them.
func _rand16() -> int:
	if not rand_feed.is_empty(): return int(rand_feed.pop_front()) & 0xffff
	return randi() & 0xffff

func _mode() -> int:
	if car.track == null or car.track.mode.is_empty(): return 0
	return car.track.mode[car.track.node(car.segment)]

## One pass of the sound logic (the EXE's 0x53338 + 0x7fcbc and the one-shot calls of the car's tick); fills `logic`.
func tick() -> void:
	logic = {"shots": []}
	if car == null: return
	if _tshot_ticks > 0.0: _tshot_ticks -= 1.0
	_events()
	_engine_and_wind()
	_skids()
	logic.horn = distance_volume(0) if horn else -1      # 0x7fe3d -> 0x5316c: slot 3 while the key is down
	logic.horn_slot = horn_slot()
	logic.tshot = _tshot_now if _tshot_ticks > 0.0 else -1

func _shot(slot: int, vol: int, kind: String, pan := 64) -> void:
	if slot > 0: logic.shots.append([slot, mini(vol, 127), kind, pan])

## One-shots the physics tick asks for: shift sound (0x40c93), wall crash (0x404f0), roadside object (0x1ef94),
## landing (0x38b44) and the impacts of the crash mode (0x1e1e7). All go through 0x52d2c with voice -1 at pitch 64
## (plus the slot's random detune); the force only picks the slot (0x52c38). The volume is the cockpit's (distance 1).
func _events() -> void:
	var dv := distance_volume(1)
	if player and car.shift_sound and (in_car or SHIFT_SOUND_IN_ANY_VIEW):
		_shot(SLOT_SHIFT, dv, "shift")               # the game: a little to the right (angle 0xf0), the gear lever
	if car.wall_crash > 0.0:
		# the game: in the cockpit views from the wall's side (angle 0xd7 right / 0x28 left, 0x40509)
		_shot(crash_slot(2, 9, int(car.wall_crash * 65536.0) * 20), dv, "wall_r" if car.wall_crash_side > 0 else "wall_l")
	if car.prop_hit >= 0:
		_shot(crash_slot(2, 10, 0x10000), dv, "prop")
	# landing after more than 10 ticks in the air (0x38b0b): slot 37 whatever the vertical speed
	if car.landed:
		_shot(crash_slot(4, 1, int(car.landing * 65536.0)), dv, "land")
	# crash mode (0x1e101): an impulse above the running level, type 4 with the wheels down (slot 37), 2 else
	if car.crash_sound != 0:
		_shot(crash_slot(car.crash_sound, 1, int(car.crash_impact * 65536.0) * 20), dv, "crash")

## 0x53338: roadside loop, wind / road noise, the ambient sounds of track 5, engine.
func _engine_and_wind() -> void:
	var mode := _mode()
	var track_no := car.track_number
	# roadside loop (slot 62): fades in by 5 per tick next to the objects, out again after (0x5337a). On track 7 the
	# left side plays slot 61 at pitch 0 (an octave down); the right side and the fade-out still ask for 62, which
	# COLLSWMT lacks: the game's library refuses it and 61 keeps its last volume (CarSound leaves a missing slot).
	if player:
		var side := 0
		if mode in ROADSIDE_LEFT_MODES: side = -1
		elif mode in ROADSIDE_RIGHT_MODES: side = 1
		if side != 0:
			roadside_pan = 0 if side < 0 else 127
			if roadside_vol < 0x7a: roadside_vol += 5
			if side < 0 and track_no == TRACK_TR7: logic.road = [SLOT_ROADSIDE_TR7, roadside_vol, 0, roadside_pan]
			else: logic.road = [SLOT_ROADSIDE, roadside_vol, 64, roadside_pan]
		elif roadside_vol >= 5:
			roadside_vol -= 5
			logic.road = [SLOT_ROADSIDE, roadside_vol, 64, roadside_pan]

	# wind / road noise (slot 41): volume 2 x speed, pitch by what the car drives on (0x53434)
	var speed := int(car.speed_est)                # car +0x70, whole m/s
	var wv := speed * 2
	var tunnel := mode in TUNNEL_MODES
	var bridge := mode in BRIDGE_MODES
	logic.tunnel = tunnel
	_tunnel_mix_step(tunnel)                       # Reloaded only (smooth_tunnel)
	if tunnel:
		wind_pitch = 0x5e; wv += 0x14
		if track_no == TRACK_TR6 and player:
			# three rand() calls per tick; about once in 30 ticks slot 80 starts with a random volume and side
			# 0..126, pitch 64 (plus the slot's random detune of +-600 cents)
			var r_vol := (_rand16() * 127) >> 16
			var r_pan := (_rand16() * 127) >> 16
			if (_rand16() * 30) >> 16 == 0 and slots.has(SLOT_TUNNEL_TR6):
				_shot(SLOT_TUNNEL_TR6, r_vol, "tunnel", r_pan)
				_tshot_ticks = shot_ticks(SLOT_TUNNEL_TR6); _tshot_vol = r_vol; _tshot_now = r_vol
	elif bridge and track_no == TRACK_TR6:
		# slot 33 (a crash sample) restarted every tick, centred, pitch 64, volume by speed band; the wind keeps its
		# pitch
		if player:
			var band := wv / 10 - 2
			_shot(SLOT_BRIDGE_TR6, BRIDGE_VOLUME[band] if band >= 0 and band <= 6 else wv, "bridge")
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
	if not in_car and not tunnel and not bridge: wv = wv * 6 / 10     # outside views
	_tunnel_shot_fade()                                             # Reloaded only (smooth_tunnel)
	var w := _wind_fade(Vector2i(wv, wind_pitch), tunnel, speed)   # Reloaded only (smooth_tunnel)
	logic.wind = [w.x, w.y]

	# engine: pitch from the rpm, volume from the pitch, the two loops crossfaded by the throttle (distance 1)
	engine_pitch = mini(car.rpm * 127 / (int(car.p.redline) + 2000), 127)
	var pedal := car.sound_pedal
	var diff := pedal - throttle_smooth
	if throttle_smooth <= pedal: throttle_smooth += diff / 2       # rises by half the gap per tick
	else: throttle_smooth += diff / 8                               # falls by an eighth (towards zero)
	var i := throttle_smooth >> 1
	var master := mini(((engine_pitch + 0x14) * (distance_volume(1) + 1)) >> 7, 127)
	logic.eng = [(VOLUME_CURVE[i] * master) >> 7, (VOLUME_CURVE[0x80 - i] * master) >> 7, engine_pitch]

## Reloaded only (see smooth_tunnel): moves tunnel_mix towards the tunnel flag of this tick by one tick's share
## of tunnel_fade; with smooth_tunnel off (or no fade time) it follows the flag at once, as the game does.
func _tunnel_mix_step(tunnel: bool) -> void:
	var target := 1.0 if tunnel else 0.0
	if not smooth_tunnel or tunnel_fade <= 0.0: tunnel_mix = target
	else: tunnel_mix = move_toward(tunnel_mix, target, 1.0 / (tunnel_fade * CarModel.TICK))

## Reloaded only: the slot 80 one-shot of the TR6 tunnels at its start volume x tunnel_mix, so it fades in at the
## portal and fades out (and stops) after it. Does nothing with smooth_tunnel off.
func _tunnel_shot_fade() -> void:
	if _tshot_ticks <= 0.0 or not smooth_tunnel: return
	if tunnel_mix <= 0.0:
		_tshot_ticks = 0.0
		return
	_tshot_now = roundi(_tshot_vol * tunnel_mix)

## Reloaded only: wind volume / pitch after the tunnel crossfade. game = the EXE's values of this tick. The other
## side of the fade is computed without touching the sound state: in a tunnel the open-road branch (road or
## shoulder; a node is never tunnel and bridge at once), outside the tunnel branch. At mix 0 or 1 (always with
## smooth_tunnel off) the game's values are returned unchanged.
func _wind_fade(game: Vector2i, tunnel: bool, speed: int) -> Vector2i:
	if tunnel_mix == (1.0 if tunnel else 0.0): return game
	var open := game; var tun := game
	if tunnel:
		var v := speed * 2
		var p := 0x40
		if car.surface != 0:
			v += v / 4
			p = 0x18
		v = mini(v, 127)
		if not in_car: v = v * 6 / 10
		open = Vector2i(v, p)
	else:
		tun = Vector2i(mini(speed * 2 + 0x14, 127), 0x5e)
	return Vector2i(roundi(lerpf(open.x, tun.x, tunnel_mix)), roundi(lerpf(open.y, tun.y, tunnel_mix)))

## 0x7fcbc: tyre squeal from the slide amounts of the axles (car +0x405 / +0x409), at the cockpit's distance 0.
func _skids() -> void:
	var dirt: bool = car._surface().spin               # traction flag of the surface (0x7fd7a)
	var raw_f := int(car.slide_f * 65536.0)
	var raw_r := int(car.slide_r * 65536.0)
	var dv := distance_volume(1)
	# front: pitch = slide amount, volume = slide amount x distance volume / 128 (full at once); in the cockpit on the
	# side of the lateral acceleration x 6 (0x7fd1b)
	if raw_f > 0:
		logic.front = [SLOT_SKID_FRONT_DIRT if dirt else SLOT_SKID_FRONT, mini((raw_f * dv) >> 7, 127), mini(raw_f >> 16, 127)]
		logic.front_pan = angle_pan(((int(car.accel_lat * SKID_PAN_SIGN * 65536.0) * 6) & 0xffffff) >> 16) if in_car else 64
	else:
		logic.front = []
	# rear: the pitch is the slide amount at the moment the squeal starts
	var slot_r := SLOT_SKID_REAR_DIRT if dirt else SLOT_SKID_REAR
	if raw_r > 0:
		if rear_slot != slot_r: rear_pitch = raw_r >> 16
		rear_slot = slot_r
		logic.rear = [slot_r, dv, mini(rear_pitch, 127)]
	else:
		rear_slot = 0
		logic.rear = []
