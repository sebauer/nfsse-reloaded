## Engine, wind and tyre sounds of an AI opponent (opponent.gd). Reloaded only, not the game's behaviour: the game plays
## an opponent as one continuous sound (the O<car>MB banks); Reloaded renders it like the player's car (car_sound.gd):
## the real samples of the car's own bank (CarSound.CAR_BANK: slot 1 on-throttle, slot 2 off-throttle loop) crossfaded
## by the smoothed throttle through the game's VOLUME_CURVE, pitch from the rpm (rpm x 127 / (redline + 2000)), wind /
## road noise (slot 41) and tyre squeal per axle (slots 42 / 43, on the shoulder's spin surfaces 38 / 40) from the
## collision bank, with the same values, pitch conversion and sample data as the player's (CarSound.pitch_scale,
## channel_volume, read_bank).
## The difference: every sound is an AudioStreamPlayer3D on the opponent's drawn body. Distance, direction and the
## Doppler shift come from Godot's 3D audio (the listener is the main camera, main.gd `cam`, Doppler tracked there
## too), so the values below are those of the player's sound pass at distance 1 / angle 0 (the cockpit views:
## no distance volume, centred) and the 3D player does the rest. Tuning: the constant block below.
## Driven once per physics tick in main.gd's lockstep (Opponent.sound_tick, after the opponent's tick); silent
## without the sound export or without a bank for the car (load_car returns why).
class_name OpponentSound
extends Node3D

## --- tuning ---
## Inverse distance attenuation: level = UNIT_SIZE / distance (0 dB at UNIT_SIZE m, -6 dB per doubling), at most
## MAX_DB: 5 m about as loud as the player's own engine, 150 m about -25 dB (faint), nothing beyond MAX_DISTANCE.
const UNIT_SIZE := 8.0
const MAX_DB := 3.0
const MAX_DISTANCE := 300.0
## Added to every voice (dB): the opponent's level against the player's 2D sounds.
const VOLUME_DB := -3.0
## Air absorption: frequencies above the cutoff fall by up to FILTER_DB with the distance (Godot's defaults).
const FILTER_CUTOFF_HZ := 5000.0
const FILTER_DB := -24.0
## Godot's Doppler (speed of sound 343 m/s, from the relative velocity of the body and the camera, both tracked per
## drawn frame: they move in _process). False = no pitch shift.
const DOPPLER := true
## Wind / road noise of the opponent (slot 41) as the player's outside views have it (volume x 6 / 10); false = none.
const WIND := true
## Local positions of the voices on the body (m; +z = forward): engine, front and rear axle.
const ENGINE_POS := Vector3(0.0, 0.5, 0.8)
const FRONT_POS := Vector3(0.0, 0.2, 1.3)
const REAR_POS := Vector3(0.0, 0.2, -1.3)

## One 3D voice: what plays on it and the start values the library fixes (detune).
class Voice:
	var player: AudioStreamPlayer3D
	var slot := -1               # -1 = stopped
	var cents := 0.0
	var meta := {}
	var vol := 0                 # 0..127 as given to the library (before the header volume)
	var pitch := 64

var car: CarModel
var slots := {}                  # slot number -> {"stream", "meta"} of the car bank and the collision bank
var hint := ""                   # why there is no sound, "" = fine
var engine_on: Voice
var engine_off: Voice
var wind: Voice
var front: Voice
var rear: Voice
var throttle_smooth := 0         # as CarSound [0xe368]
var engine_pitch := 0            # as CarSound [0xe364]
var rear_pitch := 64             # the rear squeal keeps the pitch it started with
var _car_name := ""
var _coll_loaded := ""

func _init() -> void:
	engine_on = _voice(ENGINE_POS); engine_off = _voice(ENGINE_POS); wind = _voice(ENGINE_POS)
	front = _voice(FRONT_POS); rear = _voice(REAR_POS)

func _voice(pos: Vector3) -> Voice:
	var v := Voice.new()
	var p := AudioStreamPlayer3D.new()
	p.position = pos
	p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	p.unit_size = UNIT_SIZE; p.max_db = MAX_DB; p.max_distance = MAX_DISTANCE
	p.attenuation_filter_cutoff_hz = FILTER_CUTOFF_HZ; p.attenuation_filter_db = FILTER_DB
	p.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_IDLE_STEP if DOPPLER else AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED
	add_child(p)
	v.player = p
	return v

## Loads the car's bank (PBS name) and the collision bank of its track. Returns "" or why it stays silent.
func load_car(car_name: String) -> String:
	silence()
	slots.clear()
	hint = ""
	_car_name = car_name
	_coll_loaded = _coll_bank()
	var bank: String = CarSound.CAR_BANK.get(car_name.trim_suffix("_tuned"), "")
	if bank == "":
		hint = "No opponent sound: no sound bank known for %s" % car_name
		return hint
	for b in [bank, _coll_loaded]:
		var err := CarSound.read_bank(b, slots)
		if err != "":
			slots.clear()
			hint = "No opponent sound: %s" % err
			return hint
	reset()
	return ""

## The collision bank as the player's (0x52550): COLLSWMT on track 7, else COLLSWWT.
func _coll_bank() -> String:
	return CarSound.COLL_BANK_TR7 if car != null and car.track_number == CarSound.TRACK_TR7 else CarSound.COLL_BANK

## Back to the start (Opponent.restart): smoothing state cleared, the tyres quiet; the engine loops go on.
func reset() -> void:
	throttle_smooth = 0; engine_pitch = 0; rear_pitch = 64
	_stop(front); _stop(rear)

## Every voice stopped (no road, the opponent leaves the race).
func silence() -> void:
	for v: Voice in [engine_on, engine_off, wind, front, rear]: _stop(v)

func _stop(v: Voice) -> void:
	v.slot = -1; v.vol = 0
	if v.player.playing: v.player.stop()

## Keeps `slot` on voice `v` with volume / pitch 0..127 (starting it if needed); the level and rate as the player's
## channels (CarSound._apply): header volume x vol, pitch range and detune of the slot header.
func _play(v: Voice, slot: int, vol: int, pitch: int) -> void:
	if not slots.has(slot):
		_stop(v); return
	if v.slot != slot:
		var m: Dictionary = slots[slot].meta
		v.slot = slot; v.meta = m
		var spread := float(m.get("detune_random", 0))
		v.cents = float(m.get("detune", 0)) + randf_range(-spread, spread)
		v.player.stream = slots[slot].stream
		# headless runs have no mixer: a playback started there is never released (leak warning at exit)
		if v.player.is_inside_tree() and DisplayServer.get_name() != "headless": v.player.play()
	v.vol = clampi(vol, 0, 127)
	if pitch >= 0 and pitch <= 127: v.pitch = pitch
	v.player.pitch_scale = CarSound.pitch_scale(v.pitch, int(v.meta.get("pitch_range", 0)), v.cents)
	var level := CarSound.channel_volume(int(v.meta.get("volume", 127)), v.vol)
	v.player.volume_db = linear_to_db(level / 127.0) + VOLUME_DB if level > 0 else -80.0

## One sound pass per physics tick; fx = the effects volume 0..127 (CarSound.fx_volume).
func tick(fx: int) -> void:
	if car == null: return
	if _car_name != "" and _coll_bank() != _coll_loaded: load_car(_car_name)   # the track changed to or from TR7
	if slots.is_empty(): return
	if fx <= 0:
		silence(); return
	# engine (CarSound._engine_and_wind at distance 1, angle 0)
	engine_pitch = mini(car.rpm * 127 / (int(car.p.redline) + 2000), 127)
	var pedal := car.sound_pedal
	var diff := pedal - throttle_smooth
	if throttle_smooth <= pedal: throttle_smooth += diff / 2
	else: throttle_smooth += diff / 8
	var i := throttle_smooth >> 1
	var master := mini(((engine_pitch + 0x14) * (CarSound.distance_volume(1) + 1)) >> 7, 127)
	var on := (CarSound.VOLUME_CURVE[i] * master) >> 7
	var off := (CarSound.VOLUME_CURVE[0x80 - i] * master) >> 7
	_play(engine_on, CarSound.SLOT_ENGINE_ON, on * fx / 127, engine_pitch)
	_play(engine_off, CarSound.SLOT_ENGINE_OFF, off * fx / 127, engine_pitch)
	# wind / road noise: volume 2 x speed, tunnels + 20 at pitch 94, the shoulder louder at pitch 24; outside the
	# tunnels x 6 / 10 as in the player's outside views (bridges: the player's pitch swing is left out)
	if WIND:
		var wv := int(car.speed_est) * 2
		var wp := 0x40
		var tunnel := _mode() in CarSound.TUNNEL_MODES
		if tunnel:
			wv += 0x14; wp = 0x5e
		elif car.surface != 0:
			wv += wv / 4; wp = 0x18
		wv = mini(wv, 127)
		if not tunnel: wv = wv * 6 / 10
		_play(wind, CarSound.SLOT_WIND, wv * fx / 127, wp)
	# tyres (CarSound._skids at distance 0): front pitch = slide amount, rear pitch fixed at the start of the squeal
	var dirt: bool = car._surface().spin
	var dv := CarSound.distance_volume(1)
	var raw_f := int(car.slide_f * 65536.0)
	var raw_r := int(car.slide_r * 65536.0)
	if raw_f > 0:
		_play(front, CarSound.SLOT_SKID_FRONT_DIRT if dirt else CarSound.SLOT_SKID_FRONT,
				mini((raw_f * dv) >> 7, 127) * fx / 127, mini(raw_f >> 16, 127))
	elif front.slot >= 0: _stop(front)
	var slot_r := CarSound.SLOT_SKID_REAR_DIRT if dirt else CarSound.SLOT_SKID_REAR
	if raw_r > 0:
		if rear.slot != slot_r: rear_pitch = mini(raw_r >> 16, 127)
		_play(rear, slot_r, dv * fx / 127, rear_pitch)
	elif rear.slot >= 0: _stop(rear)

func _mode() -> int:
	if car.track == null or car.track.mode.is_empty(): return 0
	return car.track.mode[car.track.node(car.segment)]

## What every voice plays, for logs and tests.
func state() -> Dictionary:
	var out := {}
	for k: String in ["engine_on", "engine_off", "wind", "front", "rear"]:
		var v: Voice = get(k)
		if v.slot >= 0:
			out[k] = {"slot": v.slot, "vol": v.vol, "pitch": v.pitch, "rate": snappedf(v.player.pitch_scale, 0.001),
				"db": snappedf(v.player.volume_db, 0.1)}
	return out
