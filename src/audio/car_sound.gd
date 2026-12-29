## The sounds of one car, the player's or an opponent's (docs/SOUND.md): the game's sound logic (sound_logic.gd,
## SoundLogic: which sample, target volume and pitch per physics tick) played on Godot voices: one
## AudioStreamPlayer3D per sound on the car's drawn body (this node is a child of it: +x = left, +z = forward). The
## listener (docs/SOUND.md "Listener") is main.gd's AudioListener3D on the player's car (the driver's head) with the
## camera's orientation, so distance, direction and Doppler of the other cars are heard from the player's car in every
## view; the player's own voices are shifted by listener - camera (listen_shift), so they are heard exactly as from the
## camera (the game's chase views: quieter by the camera distance). The voices sit on the buses of sound_buses.gd (Player / Opponent Engine, Tyres, FX; Ambient; Road Noise = the wind voice).
##   engine on / off   slots 1 / 2 of the car's bank, at the engine (front, mid or rear: ENGINE_Z)
##   wind              slot 41, wind / road noise, above the cabin
##   front / rear      tyre squeal per axle (42 / 43, gravel 38 / 40); the cockpit front squeal on the side the game
##                     pans it to (lateral acceleration)
##   horn              slot 3 (the player, key) / 65 of the O<car>MB bank (an opponent, AiTactics.honking)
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
## d = voice to listener (for the player's own car: to the camera, see listen_shift): full level within REF_DISTANCE (the
## game's cockpit mix, distance 1: every own voice sits within 3 m of the driver's ear), then inverse distance (6 m
## -6 dB, 12 m -12 dB), nothing beyond MAX_DISTANCE. 3 m since 2026-12-13 (the owner: the outside views were hardly
## quieter than the cockpit with 6 m; now chase near about -5 dB, chase far about -8 dB). Computed here and put into
## volume_db (Godot's own model is off: ATTENUATION_DISABLED): Godot's inverse model boosts a voice nearer than its
## unit_size (+13 dB at 1.3 m for 6 m) and clamps logic dB + boost at max_db, which flattened the cockpit mix and made
## the player's engine 7..10 dB louder than the game's (measured 2026-12-09).
const REF_DISTANCE := 3.0
const MAX_DB := 0.0
const MAX_DISTANCE := 300.0
## Opponents (every voice of a CarSound(false)): main's tuning of the old OpponentSound (5e7c3de, 2026-12-10, "carry
## further with distance", by ear) carried over, measured from the listener on the player's car (docs/SOUND.md
## "Opponents' distance law"): Godot's inverse distance model as it played then, level = min(logic dB + OPP_VOLUME_DB +
## 20 log10(OPP_UNIT_SIZE / d), OPP_MAX_DB) x (1 - d / OPP_MAX_DISTANCE), per stereo channel 3.01 dB below that (the
## old build's uncompensated pan law; the SFX amplifier is undone in volume_db): about -10 dB at 50 m for a
## full-throttle car. Highs damped by up to OPP_FILTER_DB.
const OPP_UNIT_SIZE := 16.0
const OPP_MAX_DB := 1.0              # safety bound on the level (the near boost cap OPP_NEAR_DB acts first)
const OPP_VOLUME_DB := -3.0
const OPP_MAX_DISTANCE := 400.0
const OPP_FILTER_DB := -12.0
## Near field (2026-12-13, the owner heard a full field beside the camera in heavy limiting): the distance law's boost
## OPP_VOLUME_DB + 20 log10(OPP_UNIT_SIZE / d) is capped at OPP_NEAR_DB, so a near opponent voice never exceeds its
## logic level + OPP_NEAR_DB (main's law lifted every voice within about 10 m, also the quiet ones, up to OPP_MAX_DB).
## With 0 dB the cap acts within 11.3 m; from there outwards the law is main's unchanged.
const OPP_NEAR_DB := 0.0
## Level budget for the opponents' sum (docs/SOUND.md section 2, "Headroom"): field_target_db() power-sums the intended
## gains of every opponent loop voice (engine on / off, squeal, horn; distance law + view_db + the max_distance fade,
## without field_db and without the sliders); above OPP_BUDGET_DB the excess is taken down at OPP_BUDGET_RATIO : 1, as
## field_db on every opponent voice. Deterministic (from the voices' levels, not the signal): a pack of cars beside the
## player is quieter by a known amount, the compressor and the limiter only catch peaks and one-shots. 0 dB is about
## one full-throttle opponent right beside the player.
const OPP_BUDGET_DB := 0.0
const OPP_BUDGET_RATIO := 4.0
## How fast field_db follows its target (dB/s): down fast (a car pulls alongside), up slower (the pack breaks up).
const FIELD_DB_ATTACK := 30.0
const FIELD_DB_RELEASE := 10.0
## The budget's gain on every opponent voice (dB, <= 0; main.gd eases it per frame towards field_target_db()).
static var field_db := 0.0
## The outside views are quieter for every car, not only the own one (the owner, 2026-12-11): main.gd sets view_db per
## frame to the own engine's level in the current view minus its level in the cockpit (the player's distance law at the
## engine-to-camera vs engine-to-head distance: about -8.5 dB in the chase far view, 0 in the views from the seat),
## eased by VIEW_DB_RATE dB/s (a switch to chase far ramps in about 0.2 s), and every opponent voice gets it on top of its distance law (direction and Doppler stay
## the listener's on the car). docs/SOUND.md "Listener".
const VIEW_DB_RATE := 40.0
static var view_db := 0.0
## Distance high-shelf (air absorption): highs above the cutoff damped by up to FILTER_DB, by (1 - g), g = the distance
## gain with FILTER_REF_DISTANCE instead of REF_DISTANCE (filter_gain()), i.e. none within 6 m: the level's law went to
## 3 m on 2026-12-13, the shelf stayed where it was so the outside views are not duller than before. Godot scales its
## shelf by the voice's whole gain (logic volume included); _out() corrects attenuation_filter_db so the shelf follows
## the distance only.
const FILTER_REF_DISTANCE := 6.0
const FILTER_CUTOFF_HZ := 5000.0
const FILTER_DB := -24.0
## Godot's Doppler (speed of sound 343 m/s) from the velocities of the voices and the listener (both tracked per
## frame), on the opponents' voices only. The player's own voices have Doppler tracking off (2026-12-13): they are
## shifted by listen_shift = listener - camera, which jumps by metres on a view switch and swings around the car while
## looking back, and Godot derives a velocity from that (a pitch jump on the own engine). In Godot 4.7 a player with
## tracking DISABLED skips the Doppler step entirely (scene/3d/audio_stream_player_3d.cpp: the listener's velocity is
## only read inside it), so the own car is not detuned by its own speed either; it hardly moves relative to the camera.
const DOPPLER := true
## The opponent's squeal sits below the player's (dB, its tyre voices only; the Opponent Tyres slider on top).
const OPPONENT_SQUEAL_DB := -6.0
## Wind / road noise of the opponents (slot 41, at the outside view's 6 / 10); false = none.
const OPPONENT_WIND := true
const ONE_SHOT_VOICES := 6
## Live engine (docs/SOUND.md "Live engine"): the player's engine simulated instead of the two sample loops, for the
## cars EngineSim has, when the extension is built and "Live engine simulation" is on. Levels: 6 dB (LUFS) above the
## sample engine at full throttle, outside and through the cabin stage (equal loudness was too quiet, the owner).
## Since 2026-12-28 another 5 dB against everything else (the owner): LIVE_MIX_DB here, of which SoundBuses.LIVE_REST_DB takes
## 2 dB off the whole mix while the simulation plays (headroom): the engine +3 dB, the rest -2 dB.
const LIVE_MIX_DB := 5.0
const LIVE_OUTSIDE_DB := 4.7
const LIVE_CABIN_DB := 1.8
## The sound lab's (EngineLab.MIX), for the simulated engine alone: its level and its distance law.
static var live_mix_db := LIVE_MIX_DB
static var live_ref_distance := REF_DISTANCE
static var live_filter_db := FILTER_DB
const LIVE_FADE_S := 0.15            # crossfade simulation <-> samples (checkbox, start)
const LIVE_GLIDE_TICKS := 1.25       # rpm and gas reach a tick's values over this many ticks (a bit more than one hides late ticks)
const LIVE_CUT_PEDAL := 240          # the rev limiter cuts the spark at the rpm limit with at least this much gas (0..255)
const LIVE_START_S := 5.0             # an engine not ready by then has failed: the samples take over
static var live_on := true           # panel "Live engine simulation", --classicengine = off
static var live_variant := 5         # TEMPORARY tuning aid: EngineSim.VARIANTS, 1 ... (panel "Engine variant", --enginevariant=)
static var live_headless := false    # checks only: go through the live engine's states without a mixer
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
## The track sounds beside the car: within REF_DISTANCE of the driver's ear, so the cockpit plays them at the logic's
## level (2026-12-13, with REF_DISTANCE 3 m: they were at 6 / 4 m, the tunnel shot 1.5 m up; the pan depends on the
## direction only, and the direction from the ear (about 1.0 m up) is kept: the tunnel shot's height scaled with its side).
const ROADSIDE_SIDE_M := 2.8                 # the roadside loop beside the car (the game pans it fully)
const ROADSIDE_Y := 1.0
const TUNNEL_SHOT_SIDE_M := 2.8              # the TR6 tunnel one-shot: up to this far to its random side
const TUNNEL_SHOT_Y := 1.35
const BRIDGE_POS := Vector3(0.0, -0.3, 0.0)
## Tunnel reverb fade (s): the wet level follows the player car's tunnel flag over this time.
const REVERB_FADE := 0.4
## Stereo width (docs/SOUND.md section 3, "Stereo width"; Reloaded only, 2026-12-15): Godot's effective 3D panning
## strength P = audio/general/3d_panning_strength (project default 0.5, not set in project.godot) x the voice's
## panning_strength; every voice gets panning_strength = stereo_width / that global, so stereo_width IS P. Godot 4.7's
## stereo law (AudioStreamPlayer3D._calc_output_vol_stereo): g = (1 - P)^2, f = (1 - g) / (1 + g), c = the horizontal
## sideways share of the direction (x / sqrt(x^2 + z^2), height ignored), L / R = sqrt((1 -/+ f c) / 2): equal power, a
## centred voice at sqrt(1/2) on both channels whatever P (PAN_LAW_DB stays right). Measured (headless capture of
## white noise, 2026-12-15), a voice at 90 degrees, near / far channel against the centred level: P 0.5 (the old
## setting) +2.06 / -3.96 dB (6.0 dB apart), 0.75 +2.75 / -9.30 (12.0 dB), 0.8 +2.85 / -11.13 (14.0 dB), 1.0 far
## channel silent. Above 1 Godot's law narrows again ((1 - P)^2 grows), so the panel slider ends at 1.
const STEREO_WIDTH := 0.75                # the owner by ear, 2026-12-15 (0.8 first)
const STEREO_WIDTH_OLD := 0.5        # Godot's default, the width until 2026-12-15
static var stereo_width := STEREO_WIDTH
## Rear shading (docs/SOUND.md section 3, "Rear shading"; Reloaded only, 2026-12-15): a source behind the listener
## sounds a little darker and quieter (the head and the ears shade it), so behind is no longer the mirror of ahead.
## amount r = 0 in the front half-plane, cos^2 of the angle to the listener's forward direction behind it (0 at the
## side, 0.5 at 135 degrees, 1 straight behind; smooth at both ends). Level REAR_LEVEL_DB x r, and a high shelf of
## REAR_SHADE_DB x r (the real shelf depth) at REAR_CUTOFF_HZ, merged with the distance shelf into Godot's one
## attenuation filter (_out). Opponent voices and the world-placed one-shots (car-to-car hits) only; the player's own
## voices keep their calibrated mix. By-ear starting values.
const REAR_SHADE_DB := -6.0
const REAR_CUTOFF_HZ := 2500.0
const REAR_LEVEL_DB := -1.5
static var rear_shading := true      # panel "Rear shading" (A / B by ear)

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
	var dist := 0.0              # metres to the listener at the last output update
	var rear := 0.0              # rear shading amount at the last output update (0 = ahead / beside ... 1 = behind)
	var world := false           # one-shots: placed in the world (a car-to-car hit) at world_pos
	var world_pos := Vector3.ZERO
	var ticks_left := 0.0        # one-shots: physics ticks until the sample has run out
	var started := 0             # one-shots: start order, the oldest is cut first
	var fade_db := 0.0           # engine voices: the crossfades (simulation <-> samples, one variant to the next)
	var mix := 0.0               # simulated engine: 0 = silent ... 1 = playing
	var sim := false             # simulated engine
	var variant := 0             # ... its variant
	var build := 0               # ... EngineLab.build it was made for
	var rev := 0                 # ... EngineLab.rev it has the values of
	var broken := 0              # ... how often it ran away and was made anew
	var since := 0               # simulated engine: made at (ms)

var logic := SoundLogic.new()
var is_player := true
var car: CarModel:
	set(c): car = c; logic.car = c
var in_car: bool:            # cockpit views (the player's car)
	get: return logic.in_car
	set(v): logic.in_car = v
## The player in the closed cabin (main.gd, per frame: the real cockpit view with its dashboard, or the sound view
## forced inside): drives SoundBuses' cabin stage. Separate from in_car (the game's cockpit logic: shift sound, wind,
## which the bumper camera keeps).
var closed_cabin := false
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
	set(x): seat_x = x; _place()
## The own engine's level in the current view minus its level in the cockpit (dB, <= 0): the player's distance law at
## `d_view` (engine to camera) and `d_seat` (engine to the driver's head). main.gd eases view_db towards it.
static func view_target_db(d_view: float, d_seat: float) -> float:
	var a := distance_gain(d_view); var b := distance_gain(d_seat)
	return minf(0.0, linear_to_db(maxf(a, 1e-4)) - linear_to_db(maxf(b, 1e-4)))

## The player's car (main.gd, per frame): listener - camera, world space. The whole voice set is moved by it, so every
## own voice is at the same offset from the listener as the real one is from the camera: distance, direction, the
## distance law and Doppler (the relative velocity) of the own car stay the camera's while the other cars are heard
## from the listener on the car. Zero in the views from the seat (the listener is the camera there) and for opponents.
var listen_shift := Vector3.ZERO:
	set(s): listen_shift = s; _place()
var last_shots: Array = []   # [slot, kind] of the one-shots started in the last tick (logs, tests)
var held := false            # the game's pause: every voice held (set_paused)
var reverb_mix := 0.0        # the player's tunnel reverb ramp (0..1)
var _cabin_set := false      # the player's first tick sets the cabin stage without a fade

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
var live: Voice              # the simulated engine; null until a car needs it
var live_next: Voice         # the next variant, building in the background, then faded in while `live` fades out
var classic_mix := 1.0       # the sample loops of the engine: 0 = silent ... 1 = playing
var _live_car := false       # the loaded car has a simulated engine
var _live_failed := false    # it did not start: the samples play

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
	p.max_db = MAX_DB if is_player else OPP_MAX_DB
	p.max_distance = MAX_DISTANCE if is_player else OPP_MAX_DISTANCE
	p.attenuation_filter_cutoff_hz = FILTER_CUTOFF_HZ; p.attenuation_filter_db = FILTER_DB if is_player else OPP_FILTER_DB
	p.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_IDLE_STEP if DOPPLER and not is_player \
			else AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED     # the own car: no Doppler (see DOPPLER)
	add_child(p)
	v.player = p; v.name = n
	return v

## This node's place on the body: seat_x across, plus listen_shift turned into the body's frame.
func _place() -> void:
	var par := get_parent() as Node3D
	var b := par.global_basis if par != null and is_inside_tree() else Basis.IDENTITY
	position = Vector3(seat_x, 0.0, 0.0) + b.inverse() * listen_shift

func _exit_tree() -> void:
	if is_player: SoundBuses.set_reverb_mix(0.0); SoundBuses.set_live_share(0.0)
	if live != null and "--enginestats" in OS.get_cmdline_user_args(): print(live_stats())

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
	_live_car = is_player and err == "" and EngineSim.has_car(car_name)
	_live_failed = false
	if not _live_car: _live_free()
	elif _live_wanted() and live == null: live = _live_make()     # while loading, so that it is ready at the start
	_classic_reset()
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
	for v: Voice in [live, live_next]:
		if v != null: _live_fade(v, 0.0)
	_classic_reset()
	last_shots.clear()

## The game's pause (main.gd set_paused): every playing voice held where it is (stream_paused; Godot keeps that flag
## only on a playback that exists, so a voice started meanwhile is held in _start too; no tick runs during the pause, so
## none should); on the resume the loops and one-shots go on from there.
func set_paused(on: bool) -> void:
	held = on
	for v: Voice in _voices(): v.player.stream_paused = on

## True while the voices are held: the flag, and every playing voice paused (verify/pause.gd; headless nothing plays).
func is_paused() -> bool:
	if not held: return false
	for v: Voice in _voices():
		if v.player.playing and not v.player.stream_paused: return false
	return true

func _voices() -> Array[Voice]:
	var a: Array[Voice] = [engine_on, engine_off, wind, front, rear, horn_voice]
	for v: Voice in [roadside, tunnel_shot, bridge, live, live_next]:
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
	if _can_play(v):
		v.player.play()
		if held: v.player.stream_paused = true     # the pause (set_paused)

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

## Distance gain (linear) at `d` metres from the listener, Godot's max_distance fade included (see REF_DISTANCE).
static func distance_gain(d: float) -> float:
	return minf(1.0, REF_DISTANCE / d if d > 0.0 else 1.0) * maxf(0.0, 1.0 - d / MAX_DISTANCE)

## The player's distance gain for the high shelf (linear): as distance_gain() with FILTER_REF_DISTANCE (none within 6 m).
static func filter_gain(d: float) -> float:
	return minf(1.0, FILTER_REF_DISTANCE / d if d > 0.0 else 1.0) * maxf(0.0, 1.0 - d / MAX_DISTANCE)

## An opponent's distance gain (linear, without the near cap), for its high shelf (none within OPP_UNIT_SIZE).
static func opponent_distance_gain(d: float) -> float:
	return minf(1.0, OPP_UNIT_SIZE / d if d > 0.0 else 1.0) * maxf(0.0, 1.0 - d / OPP_MAX_DISTANCE)

## An opponent voice's volume_db for logic level `logic_db` at `d` metres from the listener (see OPP_UNIT_SIZE), before
## view_db and field_db: the boost by distance capped at OPP_NEAR_DB, the level at OPP_MAX_DB.
static func opponent_db(logic_db: float, d: float) -> float:
	if logic_db <= -80.0: return -80.0
	var boost := minf(OPP_VOLUME_DB + linear_to_db(OPP_UNIT_SIZE / maxf(d, 0.001)), OPP_NEAR_DB)
	return maxf(minf(logic_db + boost, OPP_MAX_DB) - SoundBuses.PAN_LAW_DB, -80.0)

## The budget's target for field_db (dB, <= 0) from the opponents' CarSounds `sounds`: the power sum of their playing
## loop voices on the Opponent buses (engine on / off, front / rear squeal, horn; not the one-shots, not the wind), each
## at its intended gain opponent_db + PAN_LAW_DB (the level before the pan-law compensation) + view_db, x Godot's
## max_distance fade; without field_db itself (no feedback), the sample peaks and the sliders. Above OPP_BUDGET_DB the
## excess is taken down at OPP_BUDGET_RATIO : 1.
static func field_target_db(sounds: Array) -> float:
	return field_target_for(field_sum(sounds))

## The opponents' sum in dB as field_target_db() takes it (-80 = nothing playing).
static func field_sum(sounds: Array) -> float:
	var pw := 0.0
	for s: CarSound in sounds:
		if s == null or s.is_player: continue
		for v: Voice in [s.engine_on, s.engine_off, s.front, s.rear, s.horn_voice]:
			if v.slot < 0 or v.logic_db <= -80.0: continue
			var a := db_to_linear(opponent_db(v.logic_db, v.dist) + SoundBuses.PAN_LAW_DB + view_db) \
					* maxf(0.0, 1.0 - v.dist / OPP_MAX_DISTANCE)
			pw += a * a
	return 10.0 * log(pw) / log(10.0) if pw > 1e-8 else -80.0

## The budget's gain for an opponents' sum of `sum_db` (dB, <= 0).
static func field_target_for(sum_db: float) -> float:
	if sum_db <= OPP_BUDGET_DB: return 0.0
	return -(sum_db - OPP_BUDGET_DB) * (1.0 - 1.0 / OPP_BUDGET_RATIO)

## field_db one frame (`dt` s) closer to `target`: down at FIELD_DB_ATTACK, up at FIELD_DB_RELEASE dB/s.
static func ease_field_db(target: float, dt: float) -> void:
	field_db = move_toward(field_db, target, (FIELD_DB_ATTACK if target < field_db else FIELD_DB_RELEASE) * dt)

## Where the viewport hears from: its current AudioListener3D (main.gd), else its camera; null outside the tree.
static func ear(n: Node3D) -> Variant:
	var t: Variant = ear_xform(n)
	return (t as Transform3D).origin if t != null else null

## The listener's transform (position and orientation; -z = forward): as ear().
static func ear_xform(n: Node3D) -> Variant:
	if not n.is_inside_tree(): return null
	var vp := n.get_viewport()
	var l := vp.get_audio_listener_3d()
	if l != null: return l.global_transform
	var cam := vp.get_camera_3d()
	return cam.global_transform if cam != null else null

## Godot's effective panning strength for a voice (see STEREO_WIDTH): the project's global 3D panning strength.
static func global_panning() -> float:
	return float(ProjectSettings.get_setting("audio/general/3d_panning_strength", 0.5))

## Godot 4.7's stereo gains (dB, x = left, y = right) of a voice at `local` (the listener's frame: -z ahead, -x left)
## with the effective panning strength `p`, relative to a centred voice (0 / 0 dB; i.e. after the PAN_LAW_DB amplifier).
static func pan_db(local: Vector3, p := stereo_width) -> Vector2:
	var flat := sqrt(local.x * local.x + local.z * local.z)
	var c := clampf(local.x / flat, -1.0, 1.0) if flat > 1e-6 else 0.0
	var g := clampf((1.0 - p) * (1.0 - p), 0.0, 1.0)
	var fc := (1.0 - g) / (1.0 + g) * c
	return Vector2(10.0 * log(maxf(1.0 - fc, 1e-8)) / log(10.0), 10.0 * log(maxf(1.0 + fc, 1e-8)) / log(10.0))

## Rear shading amount (0..1, see REAR_SHADE_DB) of a voice at `local` (the listener's frame, -z = forward).
static func rear_amount(local: Vector3) -> float:
	var n := local.length()
	if n < 1e-6: return 0.0
	var fwd := -local.z / n
	return fwd * fwd if fwd < 0.0 else 0.0

## The output level of a voice: logic level + distance law -> volume_db, and the distance-only high shelf.
## Godot (ATTENUATION_DISABLED) applies x (1 - d / max_distance) itself, so volume_db gets the rest: the player's
## min(1, REF / d), an opponent's opponent_db() + view_db + field_db (every opponent voice, its wind and one-shots too).
## Rear shading (opponents and world one-shots): REAR_LEVEL_DB x the rear amount on volume_db, and the rear shelf merged
## with the distance shelf (see below). Stereo width: panning_strength from stereo_width (STEREO_WIDTH).
func _out(v: Voice) -> void:
	var p := v.player
	var t: Variant = ear_xform(p)
	v.dist = p.global_position.distance_to((t as Transform3D).origin) if t != null else 0.0
	var ps := stereo_width / maxf(global_panning(), 1e-6)
	if p.panning_strength != ps: p.panning_strength = ps
	v.rear = rear_amount((t as Transform3D).affine_inverse() * p.global_position) \
			if t != null and rear_shading and (not is_player or v.world) else 0.0
	var g: float; var shelf: float
	if is_player:
		var near := minf(1.0, (live_ref_distance if v.sim else REF_DISTANCE) / v.dist) if v.dist > 0.0 else 1.0
		p.volume_db = maxf(v.logic_db + v.fade_db + linear_to_db(near) + REAR_LEVEL_DB * v.rear, -80.0) if v.logic_db > -80.0 else -80.0
		g = filter_gain(v.dist); shelf = live_filter_db if v.sim else FILTER_DB
	else:
		p.volume_db = maxf(opponent_db(v.logic_db, v.dist) + view_db + field_db + REAR_LEVEL_DB * v.rear, -80.0) \
				if v.logic_db > -80.0 else -80.0
		g = opponent_distance_gain(v.dist); shelf = OPP_FILTER_DB
	# Godot's shelf: (1 - min(1, m)) x attenuation_filter_db, m = db_to_linear(volume_db) x (1 - d / max_distance);
	# wanted: (1 - g) x the shelf with g the distance gain alone (whatever volume_db holds: logic, view_db, field_db).
	# Godot hands that dB to its high shelf as the cookbook's A, so the real shelf is twice it (measured 2026-12-15: -6 dB
	# asked gave -12 dB above the cutoff); FILTER_DB / OPP_FILTER_DB are in Godot's units, REAR_SHADE_DB is the real
	# depth, hence the / 2.
	var d_att := shelf * (1.0 - g)
	var r_att := REAR_SHADE_DB / 2.0 * v.rear
	var att := d_att + r_att
	# One filter per voice: the cutoff is the dB-weighted logarithmic mean of the two shelves' cutoffs, which keeps the
	# summed loss over a logarithmic frequency axis (dB x octaves above the cutoff) of distance shelf + rear shelf. Ahead
	# (r_att 0) it is FILTER_CUTOFF_HZ and the distance shelf exactly as before; straight behind with no distance shelf
	# it is REAR_CUTOFF_HZ.
	var hz := FILTER_CUTOFF_HZ
	if att < -1e-4 and r_att < 0.0:
		hz = exp((d_att * log(FILTER_CUTOFF_HZ) + r_att * log(REAR_CUTOFF_HZ)) / att)
	if p.attenuation_filter_cutoff_hz != hz: p.attenuation_filter_cutoff_hz = hz
	var m := minf(1.0, db_to_linear(p.volume_db) * maxf(0.0, 1.0 - v.dist / p.max_distance))
	p.attenuation_filter_db = clampf(att / (1.0 - m), -80.0, 0.0) if m < 0.9999 else 0.0

## The listener moves every frame: the playing voices follow it (a world one-shot with the listen_shift). The player's
## CarSound also drives the cabin stage's fade (SoundBuses.update_cabin, once per drawn frame).
static var _cabin_frame := -1
func _process(dt: float) -> void:
	if is_player and Engine.get_process_frames() != _cabin_frame:
		_cabin_frame = Engine.get_process_frames()
		SoundBuses.update_cabin(dt)
	if is_player: _live_frame(dt)
	for v: Voice in _voices():
		if v.slot < 0: continue
		if v.world and v.player.is_inside_tree(): v.player.global_position = v.world_pos + listen_shift
		_out(v)

## A one-shot on the pool (a free voice, else the oldest), at `pos` (local, or world with `world`).
func _one_shot(slot: int, vol: int, pos: Vector3, world := false, kind := "") -> void:
	if not slots.has(slot): return
	var v: Voice = null
	for c: Voice in pool:
		if c.ticks_left <= 0.0: v = c; break
		if v == null or c.started < v.started: v = c
	v.player.top_level = world
	v.world = world; v.world_pos = pos
	if world and v.player.is_inside_tree(): v.player.global_position = pos + listen_shift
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
	if _live_car: _live_tick()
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
		roadside.player.position = Vector3(_side(rd[3], ROADSIDE_SIDE_M), ROADSIDE_Y, 0.0)
		_loop(roadside, rd[0], rd[1], rd[2])
	for s: Array in t.shots:
		match String(s[2]):
			"tunnel":
				if tunnel_shot != null and slots.has(s[0]):
					tunnel_shot.player.position = Vector3(_side(s[3], TUNNEL_SHOT_SIDE_M), TUNNEL_SHOT_Y, 0.0)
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
		SoundBuses.set_cabin(closed_cabin, not _cabin_set)   # faded on a view switch, set at once on the first tick
		_cabin_set = true
		reverb_mix = move_toward(reverb_mix, 1.0 if t.get("tunnel", false) else 0.0, 1.0 / (REVERB_FADE * CarModel.TICK))
		SoundBuses.set_reverb_mix(reverb_mix)

## The simulated engine is to be heard: switched on, for this car, built, working, and a mixer to play it (headless: none).
func _live_wanted() -> bool:
	return live_on and _live_car and not _live_failed and (_can_play(engine_on) or live_headless) and EngineSim.available()

func _live_make() -> Voice:
	var v := _voice("live", engine_on.player.position, SoundBuses.LIVE_ENGINE)
	v.variant = live_variant; v.since = Time.get_ticks_msec(); v.logic_db = 0.0; v.fade_db = -80.0
	v.sim = true; v.build = EngineLab.build; v.rev = EngineLab.rev
	v.player.stream = EngineSim.create(live_variant, true)
	_live_gains(v)
	return v

func _live_gains(v: Voice) -> void:
	if v.player.stream != null: v.player.stream.call("gains", db_to_linear(LIVE_OUTSIDE_DB + live_mix_db), db_to_linear(LIVE_CABIN_DB + live_mix_db))

## One physics tick of the simulated engine: made if there is none, started when it is ready, the car's state handed over.
func _live_tick() -> void:
	if not _live_wanted(): return
	if live == null: live = _live_make()
	EngineLab.poll()
	if live_next == null and (live.variant != live_variant or live.build != EngineLab.build) and live.slot >= 0: live_next = _live_make()
	if live_next != null and live_next.slot < 0 and live_next.player.stream != null and float(live_next.player.stream.call("stat", 10.0)) > 0.0:
		_live_drop(live_next); live_next = null; EngineLab.broke()                # the lab's values blew it up before it could play
	if live.slot < 0 and live.player.stream != null and float(live.player.stream.call("stat", 10.0)) > 0.0:
		EngineLab.broke(); _live_drop(live); live = _live_make()
	var pedal := car.sound_pedal
	var limit := (int(car.p.redline) * pedal) >> 8
	var cut := pedal > LIVE_CUT_PEDAL and car.rpm >= limit and not car.nitro
	for v: Voice in [live, live_next]:
		if v == null: continue
		var s := v.player.stream
		if s == null or (v.slot < 0 and Time.get_ticks_msec() - v.since > LIVE_START_S * 1000.0 and float(s.call("stat", 0.0)) < 1.0):
			_live_failed = true; push_warning("live engine: did not start, the engine plays from the samples")
			return
		s.call("drive", float(car.rpm), pedal / 255.0, 1.0 if cut else 0.0, LIVE_GLIDE_TICKS / CarModel.TICK, 0.0 if car.clutch else 1.0)
		s.call("view", 1.0 if closed_cabin else 0.0, SoundBuses.CABIN_FADE_S, SoundBuses.cabin_damping / 100.0)
		if v.rev != EngineLab.rev:                    # the sound lab moved something
			v.rev = EngineLab.rev; EngineSim.send(s); _live_gains(v)
		var broken := int(s.call("stat", 9.0))
		if broken > v.broken: v.broken = broken; EngineLab.broke()
		if v.slot < 0 and float(s.call("stat", 0.0)) > 0.0:
			v.slot = 0
			_out(v)
			if _can_play(v):
				v.player.play()
				if held: v.player.stream_paused = true

## Per drawn frame, equal-power fades. The samples are silent from the start while the simulation is wanted, also until it
## is ready; only switched on while driving it lets them play until then. Stopped (its thread then sleeps) once they have
## taken over. A new variant fades in over the old one, which is freed after it.
func _live_frame(dt: float) -> void:
	var step := dt / LIVE_FADE_S
	var wanted := _live_wanted()
	var on := wanted and live != null and live.slot >= 0
	var swap := on and live_next != null and live_next.slot >= 0
	if on or not wanted: classic_mix = move_toward(classic_mix, 0.0 if on else 1.0, step)
	_classic_fade()
	if live != null: _live_fade(live, move_toward(live.mix, 1.0 if on and not swap else 0.0, step))
	if live_next != null: _live_fade(live_next, move_toward(live_next.mix, 1.0 if swap else 0.0, step))
	if swap and live_next.mix >= 1.0:
		_live_drop(live); live = live_next; live_next = null
	elif not wanted:
		if live_next != null and live_next.mix <= 0.0: _live_drop(live_next); live_next = null
		if live != null and live.slot >= 0 and live.mix <= 0.0: _stop(live)

static func _fade_gain_db(m: float) -> float:
	return linear_to_db(maxf(sin(m * PI / 2.0), 1e-4)) if m < 1.0 else 0.0

func _live_fade(v: Voice, m: float) -> void:
	v.mix = m; v.fade_db = _fade_gain_db(m)

func _classic_fade() -> void:
	engine_on.fade_db = _fade_gain_db(classic_mix); engine_off.fade_db = engine_on.fade_db
	if is_player: SoundBuses.set_live_share(1.0 - classic_mix)

## Load, silence: the samples start silent where the simulation is to play, else at full level.
func _classic_reset() -> void:
	classic_mix = 0.0 if _live_wanted() else 1.0
	_classic_fade()

## Underruns, the lowest lead in the buffer and the simulation's CPU load since the start (--enginestats: at exit).
func live_stats() -> String:
	if live == null: return "live engine: not running"
	var s := live.player.stream
	var st := func(k: float) -> float: return s.call("stat", k)
	return "live engine: underruns %d (%d frames), lowest lead %.1f of %.1f ms, CPU %.1f %% of one core" % [st.call(2.0), st.call(3.0),
		st.call(4.0) / 48.0, st.call(7.0) * 1000.0, 100.0 * st.call(5.0) / maxf(st.call(6.0), 0.001)]

func _live_drop(v: Voice) -> void:
	_stop(v); v.player.stream = null; v.player.queue_free()

func _live_free() -> void:
	for v: Voice in [live, live_next]:
		if v != null: _live_drop(v)
	live = null; live_next = null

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
