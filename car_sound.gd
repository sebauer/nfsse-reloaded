## The sounds of one car, the player's or an opponent's (docs/SOUND.md): the game's sound logic (sound_logic.gd,
## SoundLogic: which sample, target volume and pitch per physics tick) played on Godot voices: one
## AudioStreamPlayer3D per sound on the car's drawn body (this node is a child of it: +x = left, +z = forward), the
## listener is the main camera, so distance, direction and Doppler are Godot's in every view, also for the player's
## own car. The voices sit on the buses of sound_buses.gd (Player / Opponent Engine, Tyres, FX; Ambient; Road Noise = the wind voice).
##   engine on / off   slots 1 / 2 of the car's bank, at the engine (front, mid or rear: ENGINE_Z)
##   wind              slot 41, wind / road noise, above the cabin
##   front / rear      tyre squeal per axle (42 / 43, gravel 38 / 40); the cockpit front squeal on the side the game
##                     pans it to (lateral acceleration)
##   horn              slot 3 (the player, key) / 65 of the O<car>MB bank (an opponent, AiRacecraft.honking)
##   one-shots         a pool of ONE_SHOT_VOICES (a new one cuts the oldest when all are busy): shift, wall, roadside
##                     object, landing, crash mode, car-to-car hits (at the contact point)
##   player only       roadside loop (beside the car on the game's side), TR6 tunnel one-shot (random side, faded by
##                     the logic), TR6 bridge rattle (restarted every tick, as the game does)
## Volume: the logic's 0..127 value v and the slot header's volume h give 20 log10(h / 127 x v / 127) dB; pitch p the
## game library's rate (SoundLogic.pitch_scale: (p - 64) x range / 64 semitones plus the header's detune, its random
## part fixed at each start). The player's CarSound also drives the tunnel reverb (its tunnel flag) and the cabin
## filter (cockpit views) on the buses. Silent without the sound export (load_car returns why).
## Player: main.gd puts it under the car body and attach()es it to the CarModel (one tick per `ticked`); an opponent:
## opponent.gd ticks it after the opponent's physics tick (Opponent.sound_tick).
class_name CarSound
extends Node3D

## --- tuning (by ear; docs/SOUND.md section 6) ---
## Distance law (docs/SOUND.md section 3, "Output stage"): gain = min(1, REF_DISTANCE / d) x (1 - d / MAX_DISTANCE),
## d = voice to camera: full level within REF_DISTANCE (the game's cockpit mix, distance 1, and its close chase views),
## then inverse distance (12 m -6 dB, 150 m about -28 dB), nothing beyond MAX_DISTANCE. Computed here and put into
## volume_db (Godot's own model is off: ATTENUATION_DISABLED): Godot's inverse model boosts a voice nearer than its
## unit_size (+13 dB at 1.3 m for 6 m) and clamps logic dB + boost at max_db, which flattened the cockpit mix and made
## the player's engine 7..10 dB louder than the game's (measured 2026-12-09).
const REF_DISTANCE := 6.0
const MAX_DB := 0.0
const MAX_DISTANCE := 300.0
## Distance high-shelf (air absorption): highs above the cutoff damped by up to FILTER_DB, by (1 - distance gain), i.e.
## none within REF_DISTANCE. Godot scales its shelf by the voice's whole gain (logic volume included); _out() corrects
## attenuation_filter_db so the shelf follows the distance only.
const FILTER_CUTOFF_HZ := 5000.0
const FILTER_DB := -24.0
## Godot's Doppler (speed of sound 343 m/s) from the velocities of the voices and the camera (both tracked per frame).
const DOPPLER := true
## The opponent's squeal sits below the player's (dB, its tyre voices only; the Opponent Tyres slider on top).
const OPPONENT_SQUEAL_DB := -6.0
## Wind / road noise of the opponents (slot 41, at the outside view's 6 / 10); false = none.
const OPPONENT_WIND := true
const ONE_SHOT_VOICES := 6
## Engine position along the car (m, + = forward) by car: front-engined cars 1.3 m ahead of the centre, the mid-engined
## Diablo, 512 TR and NSX behind the cabin, the 911 at the tail.
const ENGINE_Z := {"LDIABL": -1.0, "F512TR": -1.0, "ANSX": -0.9, "P911": -1.7}
const ENGINE_Z_DEFAULT := 1.3
const ENGINE_Y := 0.5
const WIND_POS := Vector3(0.0, 1.6, 0.0)
const FRONT_POS := Vector3(0.0, 0.3, 1.3)
const REAR_POS := Vector3(0.0, 0.3, -1.3)
const FRONT_SIDE_M := 0.8              # cockpit: the front squeal moves this far towards the side the game pans it to
const HORN_POS := Vector3(0.0, 0.5, 2.0)
const SHIFT_POS := Vector3(-0.3, 0.6, 0.2)   # a little to the right of the driver (the game: angle 0xf0)
const WALL_SIDE_M := 1.2                     # a wall crash comes from the wall's side
const PROP_POS := Vector3(0.0, 0.5, 2.2)
const CRASH_POS := Vector3(0.0, 0.4, 0.0)
const ROADSIDE_SIDE_M := 6.0                 # the roadside loop beside the car (the game pans it fully)
const TUNNEL_SHOT_SIDE_M := 4.0              # the TR6 tunnel one-shot: up to this far to its random side
const BRIDGE_POS := Vector3(0.0, -0.3, 0.0)
## Tunnel reverb fade (s): the wet level follows the player car's tunnel flag over this time.
const REVERB_FADE := 0.4

## One voice: what plays on it and the start values the game's library fixes (detune).
class Voice:
	var player: AudioStreamPlayer3D
	var name := ""
	var slot := -1               # -1 = stopped
	var cents := 0.0
	var meta := {}
	var vol := 0                 # 0..127 (logic)
	var pitch := 64
	var db := 0.0                # added level (dB)
	var logic_db := -80.0        # level from the logic (h / 127 x v / 127, + db), before the distance law
	var dist := 0.0              # metres to the camera at the last output update
	var ticks_left := 0.0        # one-shots: physics ticks until the sample has run out
	var started := 0             # one-shots: start order, the oldest is cut first

var logic := SoundLogic.new()
var is_player := true
var car: CarModel:
	set(c): car = c; logic.car = c
var in_car: bool:            # cockpit views (the player's car)
	get: return logic.in_car
	set(v): logic.in_car = v
var horn: bool:
	get: return logic.horn
	set(v): logic.horn = v
var slots: Dictionary:
	get: return logic.slots
var hint: String:
	get: return logic.hint
## The listener's lateral place in the car (m, + = left; main.gd: the cockpit eye's x in the views from the seat,
## else 0). The whole voice set moves with it, so the sounds the game mixes centred in the cockpit (engine, wind, rear
## squeal, horn) are straight ahead / above / behind the driver, not 0.4 m to his right (measured: wind panned
## L -21 / R -15 dB with the voices on the car's centre line).
var seat_x := 0.0:
	set(x): seat_x = x; position.x = x
var last_shots: Array = []   # [slot, kind] of the one-shots started in the last tick (logs, tests)
var reverb_mix := 0.0        # the player's tunnel reverb ramp (0..1)

var engine_on: Voice
var engine_off: Voice
var wind: Voice
var front: Voice
var rear: Voice
var horn_voice: Voice
var roadside: Voice
var tunnel_shot: Voice
var bridge: Voice
var pool: Array[Voice] = []
var _shots := 0

func _init(player := true) -> void:
	SoundBuses.ensure()
	is_player = player
	logic.player = player
	logic.in_car = player
	var eng := SoundBuses.PLAYER_ENGINE if player else SoundBuses.OPPONENT_ENGINE
	var tyres := SoundBuses.PLAYER_TYRES if player else SoundBuses.OPPONENT_TYRES
	var fx := SoundBuses.PLAYER_FX if player else SoundBuses.OPPONENT_FX
	var engine_pos := Vector3(0.0, ENGINE_Y, ENGINE_Z_DEFAULT)
	engine_on = _voice("engine_on", engine_pos, eng); engine_off = _voice("engine_off", engine_pos, eng)
	wind = _voice("wind", WIND_POS, SoundBuses.ROAD_NOISE)
	front = _voice("front", FRONT_POS, tyres); rear = _voice("rear", REAR_POS, tyres)
	horn_voice = _voice("horn", HORN_POS, fx)
	for k in ONE_SHOT_VOICES: pool.append(_voice("shot%d" % k, CRASH_POS, fx))
	if player:
		roadside = _voice("roadside", Vector3.ZERO, SoundBuses.AMBIENT)
		tunnel_shot = _voice("tunnel_shot", Vector3.ZERO, SoundBuses.AMBIENT)
		bridge = _voice("bridge", BRIDGE_POS, SoundBuses.AMBIENT)

func _voice(n: String, pos: Vector3, bus: StringName) -> Voice:
	var v := Voice.new()
	var p := AudioStreamPlayer3D.new()
	p.name = n; p.position = pos; p.bus = bus
	p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED     # the distance law is _out()'s
	p.max_db = MAX_DB; p.max_distance = MAX_DISTANCE
	p.attenuation_filter_cutoff_hz = FILTER_CUTOFF_HZ; p.attenuation_filter_db = FILTER_DB
	p.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_IDLE_STEP if DOPPLER else AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED
	add_child(p)
	v.player = p; v.name = n
	return v

func _exit_tree() -> void:
	if is_player: SoundBuses.set_reverb_mix(0.0)

## Player: one sound pass per physics tick of the car model.
func attach(c: CarModel) -> void:
	if car != null and car.ticked.is_connected(tick): car.ticked.disconnect(tick)
	car = c
	if car != null: car.ticked.connect(tick)

## Loads the banks for a car (PBS name, e.g. DVIPER). Returns "" or the reason for staying silent.
func load_car(car_name: String) -> String:
	silence()
	var err := logic.load_car(car_name)
	var z: float = ENGINE_Z.get(car_name.trim_suffix("_tuned"), ENGINE_Z_DEFAULT)
	engine_on.player.position.z = z; engine_off.player.position.z = z
	return err

## Back to the start (Opponent.restart): the logic's state cleared, tyres, horn and one-shots quiet; the loops go on.
func reset() -> void:
	logic.reset()
	for v: Voice in [front, rear, horn_voice, tunnel_shot, bridge]: _stop(v)
	for v: Voice in pool: _stop(v)
	last_shots.clear()

## Every voice stopped (no road, the opponent leaves the race; the banks reload).
func silence() -> void:
	for v: Voice in _voices(): _stop(v)
	last_shots.clear()

func _voices() -> Array[Voice]:
	var a: Array[Voice] = [engine_on, engine_off, wind, front, rear, horn_voice]
	for v: Voice in [roadside, tunnel_shot, bridge]:
		if v != null: a.append(v)
	a.append_array(pool)
	return a

func _stop(v: Voice) -> void:
	if v == null: return
	v.slot = -1; v.vol = 0; v.ticks_left = 0.0
	if v.player.playing: v.player.stop()

## Headless runs have no mixer: a playback started there is never released (leak warning at exit).
func _can_play(v: Voice) -> bool:
	return v.player.is_inside_tree() and DisplayServer.get_name() != "headless"

## Starts `slot` on `v` from the beginning (random detune of the header fixed now).
func _start(v: Voice, slot: int) -> void:
	var m: Dictionary = slots[slot].meta
	v.slot = slot; v.meta = m
	var spread := float(m.get("detune_random", 0))
	v.cents = float(m.get("detune", 0)) + randf_range(-spread, spread)
	v.player.stream = slots[slot].stream
	if _can_play(v): v.player.play()

## Keeps a looping `slot` on `v` with the logic's volume / pitch, starting it if needed. A slot no loaded bank has is
## refused and the voice left as it is (the game's library, 0x95a95: TR7's roadside fade-out asks for 62).
func _loop(v: Voice, slot: int, vol: int, pitch: int, db := 0.0) -> void:
	if not slots.has(slot): return
	if v.slot != slot: _start(v, slot)
	_level(v, vol, pitch, db)

func _level(v: Voice, vol: int, pitch: int, db := 0.0) -> void:
	v.vol = clampi(vol, 0, 127); v.db = db
	if pitch >= 0 and pitch <= 127: v.pitch = pitch      # the game's library ignores other values (0x817de)
	v.player.pitch_scale = SoundLogic.pitch_scale(v.pitch, int(v.meta.get("pitch_range", 0)), v.cents)
	var a := float(v.meta.get("volume", 127)) / 127.0 * float(v.vol) / 127.0
	v.logic_db = linear_to_db(a) + db if a > 0.0 else -80.0
	_out(v)

## Distance gain (linear) at `d` metres from the camera, Godot's max_distance fade included (see REF_DISTANCE).
static func distance_gain(d: float) -> float:
	return minf(1.0, REF_DISTANCE / d if d > 0.0 else 1.0) * maxf(0.0, 1.0 - d / MAX_DISTANCE)

## The output level of a voice: logic level + distance law -> volume_db, and the distance-only high shelf.
## Godot (ATTENUATION_DISABLED) applies x (1 - d / MAX_DISTANCE) itself, so volume_db gets the min(1, REF / d) part.
func _out(v: Voice) -> void:
	var p := v.player
	var cam := p.get_viewport().get_camera_3d() if p.is_inside_tree() else null
	v.dist = p.global_position.distance_to(cam.global_position) if cam != null else 0.0
	var near := minf(1.0, REF_DISTANCE / v.dist) if v.dist > 0.0 else 1.0
	p.volume_db = maxf(v.logic_db + linear_to_db(near), -80.0) if v.logic_db > -80.0 else -80.0
	# Godot's shelf: (1 - min(1, m)) x attenuation_filter_db, m = db_to_linear(volume_db) x (1 - d / MAX_DISTANCE);
	# wanted: (1 - g) x FILTER_DB with g the distance gain alone
	var g := distance_gain(v.dist)
	var m := minf(1.0, db_to_linear(p.volume_db) * maxf(0.0, 1.0 - v.dist / MAX_DISTANCE))
	p.attenuation_filter_db = clampf(FILTER_DB * (1.0 - g) / (1.0 - m), -80.0, 0.0) if m < 0.9999 else 0.0

## The camera moves every frame: the playing voices follow it.
func _process(_dt: float) -> void:
	for v: Voice in _voices():
		if v.slot >= 0: _out(v)

## A one-shot on the pool (a free voice, else the oldest), at `pos` (local, or world with `world`).
func _one_shot(slot: int, vol: int, pos: Vector3, world := false, kind := "") -> void:
	if not slots.has(slot): return
	var v: Voice = null
	for c: Voice in pool:
		if c.ticks_left <= 0.0: v = c; break
		if v == null or c.started < v.started: v = c
	v.player.top_level = world
	if world and v.player.is_inside_tree(): v.player.global_position = pos
	else: v.player.position = pos
	_start(v, slot)
	_level(v, vol, 64)
	_shots += 1; v.started = _shots
	var m: Dictionary = slots[slot].meta
	v.ticks_left = float(m.get("samples", 0)) / float(m.get("rate", 16000)) / v.player.pitch_scale * CarModel.TICK
	last_shots.append([slot, kind])

## Local x of a game pan 0..127 (0 = left = +x).
static func _side(pan: int, metres: float) -> float:
	return (64.0 - pan) / 64.0 * metres

## One sound pass: the logic's targets of this tick onto the voices.
func tick() -> void:
	last_shots.clear()
	if car == null: return
	if logic.needs_reload(): load_car(logic.car_name())   # the track changed to or from TR7
	if not is_player: logic.in_car = false
	for v: Voice in pool:
		if v.ticks_left > 0.0:
			v.ticks_left -= 1.0
			if v.ticks_left <= 0.0: v.slot = -1
	if slots.is_empty(): return
	logic.tick()
	var t := logic.logic
	var eng: Array = t.eng
	_loop(engine_on, SoundLogic.SLOT_ENGINE_ON, eng[0], eng[2])
	_loop(engine_off, SoundLogic.SLOT_ENGINE_OFF, eng[1], eng[2])
	if is_player or OPPONENT_WIND: _loop(wind, SoundLogic.SLOT_WIND, t.wind[0], t.wind[1])
	var sq := 0.0 if is_player else OPPONENT_SQUEAL_DB
	var f: Array = t.front
	if f.is_empty(): _stop(front)
	else:
		front.player.position.x = _side(int(t.get("front_pan", 64)), FRONT_SIDE_M)
		_loop(front, f[0], f[1], f[2], sq)
	var r: Array = t.rear
	if r.is_empty(): _stop(rear)
	else: _loop(rear, r[0], r[1], r[2], sq)
	if int(t.horn) >= 0: _loop(horn_voice, int(t.horn_slot), int(t.horn), 64)
	else: _stop(horn_voice)
	if t.has("road") and roadside != null:
		var rd: Array = t.road
		roadside.player.position = Vector3(_side(rd[3], ROADSIDE_SIDE_M), 1.0, 0.0)
		_loop(roadside, rd[0], rd[1], rd[2])
	for s: Array in t.shots:
		match String(s[2]):
			"tunnel":
				if tunnel_shot != null and slots.has(s[0]):
					tunnel_shot.player.position = Vector3(_side(s[3], TUNNEL_SHOT_SIDE_M), 1.5, 0.0)
					_start(tunnel_shot, s[0])
					last_shots.append([s[0], s[2]])
			"bridge":
				if bridge != null and slots.has(s[0]):
					_start(bridge, s[0])            # restarted every tick: the game's rattle
					_level(bridge, s[1], 64)
					last_shots.append([s[0], s[2]])
			_:
				_one_shot(s[0], s[1], _shot_pos(String(s[2])), false, s[2])
	if tunnel_shot != null:
		if int(t.tshot) >= 0 and tunnel_shot.slot >= 0: _level(tunnel_shot, int(t.tshot), 64)
		elif tunnel_shot.slot >= 0: _stop(tunnel_shot)
	if is_player:
		SoundBuses.set_cabin(logic.in_car)
		reverb_mix = move_toward(reverb_mix, 1.0 if t.get("tunnel", false) else 0.0, 1.0 / (REVERB_FADE * CarModel.TICK))
		SoundBuses.set_reverb_mix(reverb_mix)

func _shot_pos(kind: String) -> Vector3:
	match kind:
		"shift": return SHIFT_POS
		"wall_r": return Vector3(-WALL_SIDE_M, 0.5, 0.0)
		"wall_l": return Vector3(WALL_SIDE_M, 0.5, 0.0)
		"prop": return PROP_POS
	return CRASH_POS

## A car-to-car contact (car_collision.gd, the game's 0x1c6a4 -> 0x52e40(-1, type 2, kind 2, j)): slot by 20 x the
## normal impulse j (36 above 110, 34 above 60, else 33), pitch 64, full volume at the contact point `src` (world).
## Played once per contact for the pair, by the player's CarSound (main.gd).
func car_hit(j: float, src: Vector3) -> void:
	if car == null or slots.is_empty(): return
	_one_shot(SoundLogic.crash_slot(2, 2, int(j * 65536.0) * 20), SoundLogic.distance_volume(1), src, true, "hit")

## What every voice plays, for logs and tests: name -> {slot, vol, pitch, rate, db}.
func state() -> Dictionary:
	var out := {}
	for v: Voice in _voices():
		if v.slot >= 0:
			out[v.name] = {"slot": v.slot, "vol": v.vol, "pitch": v.pitch, "rate": snappedf(v.player.pitch_scale, 0.001),
				"db": snappedf(v.player.volume_db, 0.1), "logic_db": snappedf(v.logic_db, 0.1), "dist": snappedf(v.dist, 0.01)}
	return out
