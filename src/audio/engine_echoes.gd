## Reloaded only: echoes of the player's own engine and road noise from the real surfaces beside and above the car
## (docs/SOUND.md "Reflections: engine echoes"). The geometry comes from the track's reflection table (track_reflect.gd,
## TrackReflect: per node the distance to the nearest wall / fence / cliff / roadside model left and right, its height,
## angle and kind, and the ceiling height); main.gd hands it over per drawn frame (update()).
## Three echoes: left wall, right wall, ceiling. Each is an image source: the engine mirrored across the surface's plane,
## heard from the camera like the rest of the own car (the player's distance law on the image's path, Godot's panning
## by the image's direction from the listener, via CarSound.listen_shift; the ceiling's centred: straight above the
## ear Godot's panning is ill-conditioned, CarSound.CENTRED_SHOTS), delayed by path / 343 m/s. The wind / road-noise
## voice (slot 41) feeds the same echoes (2026-12-16: a wall's "whoosh" is mostly tyre, road and wind noise) at its own
## level ECHO_ROAD_LEVEL_DB, sharing the engine's image and delay (one delay line per side; the wind voice is 1.1 m
## higher and 1.3 m further back than a front engine, its own path differs by well under a metre, < 3 ms).
## How (Godot 4.7 has one bus per player and no interpolating delay): every echo has two delay lines (buses "Echo
## <side> A / B": AudioEffectDelay tap 1 only, then a low-pass), each fed by its own copies of the engine on / off
## loops and the wind loop (same stream, started with the dry voice, same pitch and logic level every tick: CarSound
## forwards start / level / stop). A delay tap that changes while signal passes jumps (a click: measured 2026-12-16), so
## a line's delay is only ever changed while its input has been silent for longer than the old and the new delay; a
## new distance is reached by setting the idle line and crossfading the two lines' inputs (ECHO_XFADE_S, ramped by
## Godot per mix buffer). The same holds for a line's low-pass (2026-12-28): Godot's filter takes a new cutoff at the
## start of the next mix buffer without interpolating its coefficients, and the jump of the filter's group delay is a
## step in the signal (the click test's worst case, about 2 ... 10 x its bound at the wall's jump); so the cutoff is set
## together with the delay on a silent line, and a new cutoff alone (ECHO_HZ_STEP_OCT) also goes through the crossfade.
## The level follows its target smoothly (ECHO_GAIN_TIME_S). The lines sum into the Reflections bus (sound_buses.gd),
## which gets the closed cabin's outside low-pass like the world outside.
class_name EngineEchoes
extends Node

## --- tuning (by ear; docs/SOUND.md section 6) ---
const SPEED_OF_SOUND := 343.0
## Level of an echo relative to the engine's logic level, on top of the player's distance law on its path
## (CarSound.distance_gain: full within REF_DISTANCE 3 m, then inverse distance): a hard, high, upright wall.
const ECHO_LEVEL_DB := -6.0
## Cap per echo (dB relative to the engine's logic level): a wall right beside the car never gets louder (headroom).
const ECHO_MAX_DB := -6.0
## Level of the road-noise echo (the wind voice, slot 41) relative to the wind's logic level, on top of the same
## distance law and weights as the engine's (ECHO_LEVEL_DB stands for it in targets(): the road echo is the engine
## echo's level + ECHO_ROAD_LEVEL_DB - ECHO_LEVEL_DB, its cap likewise ECHO_ROAD_LEVEL_DB). By reasoning (2026-12-16):
## a hard wall reflects nearly all of the sound, so the image's own distance law is the only loss (0 dB); broadband
## noise shows a reflection as a "whoosh" (a comb filter that moves with the delay) where the engine's steady tone only
## colours. With the Road Noise group's 70 %: a wall 3 m right of the car's centre about 7 dB below the dry wind, AL1's
## tunnel (three echoes) about 11 dB below it.
const ECHO_ROAD_LEVEL_DB := 0.0
## Roadside sprites (kind bitmap: trees, banners, billboards drawn as quads) reflect less: foliage, gaps.
const ECHO_BITMAP_DB := -6.0
## Wall height weight: amplitude x clamp(h / ECHO_FULL_HEIGHT_M, 0, 1) (a 1 m fence -9.5 dB, a 3 m wall full).
const ECHO_FULL_HEIGHT_M := 3.0
## Angle weight (the surface's angle to the road plane, 90 = upright): smoothstep from ECHO_ANGLE_MIN to
## ECHO_ANGLE_FULL degrees. A slope sends the sound upwards, not back: grazing banks (10 ... 15 degrees) are silent;
## AL1's tunnel walls (48 degrees) are full.
const ECHO_ANGLE_MIN := 15.0
const ECHO_ANGLE_FULL := 45.0
## Ceilings lower than this are not ceilings (AL1's finish banner: a sprite 1.5 m "above" the road at one node); a
## ceiling of kind bitmap is never one either.
const ECHO_MIN_CEILING_M := 3.0
## Low-pass per echo (the air and the rough surface): cutoff logarithmic from ECHO_LP_NEAR_HZ at a path of
## ECHO_LP_NEAR_M to ECHO_LP_FAR_HZ at ECHO_LP_FAR_M and beyond; x ECHO_BITMAP_LP for sprites.
const ECHO_LP_NEAR_HZ := 6000.0
const ECHO_LP_FAR_HZ := 1500.0
const ECHO_LP_NEAR_M := 5.0
const ECHO_LP_FAR_M := 60.0
const ECHO_BITMAP_LP := 0.5
## Smoothing: the level eases towards its target with this time constant (s), the two delay lines crossfade over
## ECHO_XFADE_S; a new delay is taken when it differs from the line's by more than ECHO_DELAY_STEP_MS, or a new low-pass
## cutoff (with the delay: a line's two only change together, on a silent line) when it differs by more than
## ECHO_HZ_STEP_OCT octaves.
const ECHO_GAIN_TIME_S := 0.08
const ECHO_XFADE_S := 0.06
const ECHO_DELAY_STEP_MS := 1.0
const ECHO_HZ_STEP_OCT := 0.1
const ECHO_SILENT_MARGIN_MS := 80.0     # a line's input silent this much longer than its delays before a new delay (20 ms clicked, 60 ms did not: verify/sound_reflect.gd)
const ECHO_SILENT_GAIN := 1e-4          # below this (-80 dB) a line's input counts as silent
const ECHO_ACTIVE_DB := -60.0           # state() / checks: an echo above this counts as active
const LEVEL_MAX := 2.0                  # panel "Reflections level" 0 ... 200 %
const SIDES: Array[String] = ["left", "right", "up"]
const SOURCES := 3                      # engine on, engine off, wind / road noise
const SRC_ROAD := 2

static var enabled := true              # panel "Reflections"
static var level := 1.0                 # panel "Reflections level" (linear amplitude, 1 = as designed)
## Verify scripts: play the copies headless too (CarSound never plays there; the click test feeds its own tone).
static var force_play := false

class Line:
	var bus := &""
	var delay: AudioEffectDelay
	var lp: AudioEffectLowPassFilter
	var players: Array[AudioStreamPlayer3D] = []
	var delay_ms := 0.0
	var hz := ECHO_LP_NEAR_HZ    # the low-pass cutoff, set with the delay (see the class notes)
	var weight := 0.0
	var silent_s := 1e9

class Echo:
	var side := ""
	var lines: Array = []
	var active := 0
	var xfade := 1.0            # 1 = no crossfade running
	var gain := 0.0             # smoothed linear amplitude (before the line weights, level and the group slider)
	var target := 0.0
	var target_ms := 0.0
	var target_hz := ECHO_LP_NEAR_HZ
	var path := 0.0
	var hz := ECHO_LP_NEAR_HZ    # the active line's cutoff (state())
	var image := Vector3.ZERO   # world, the camera's frame (before listen_shift)
	var kind := 0

var echoes: Array[Echo] = []
var src_db := PackedFloat32Array([-80.0, -80.0, -80.0])     # the source voices' logic levels (dB)
var src_pitch := PackedFloat32Array([1.0, 1.0, 1.0])
var src_player: Array = [null, null, null]                  # the dry voices (playback position when restarted)
var src_stream: Array = [null, null, null]
var shift := Vector3.ZERO                            # CarSound.listen_shift of the last update
var held := false
var _playing := false

func _init() -> void:
	SoundBuses.ensure()
	for s in SIDES.size():
		var e := Echo.new(); e.side = SIDES[s]
		for l in 2:
			var ln := Line.new()
			ln.bus = SoundBuses.echo_bus(s, l)
			var bi := AudioServer.get_bus_index(ln.bus)
			ln.delay = AudioServer.get_bus_effect(bi, 0) as AudioEffectDelay
			ln.lp = AudioServer.get_bus_effect(bi, 1) as AudioEffectLowPassFilter
			ln.delay_ms = ln.delay.tap1_delay_ms
			ln.lp.cutoff_hz = ln.hz
			ln.weight = 1.0 if l == 0 else 0.0
			for k in SOURCES:
				var p := AudioStreamPlayer3D.new()
				p.name = "echo_%s_%d_%d" % [e.side, l, k]; p.bus = ln.bus; p.top_level = true
				p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
				p.max_db = 0.0; p.max_distance = 0.0; p.attenuation_filter_db = 0.0
				p.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED
				p.volume_db = -80.0
				add_child(p)
				ln.players.append(p)
			e.lines.append(ln)
		echoes.append(e)

func _can_play() -> bool:
	return is_inside_tree() and (force_play or DisplayServer.get_name() != "headless")

## CarSound: source voice `i` (0 engine on, 1 engine off, SRC_ROAD the wind) started `stream` on `dry` (also a test
## tone: dry may be null).
func start(i: int, stream: AudioStream, dry: AudioStreamPlayer3D = null) -> void:
	src_stream[i] = stream; src_player[i] = dry
	for e: Echo in echoes:
		for ln: Line in e.lines:
			var p: AudioStreamPlayer3D = ln.players[i]
			p.stream = stream
			if enabled and _can_play():
				p.play(dry.get_playback_position() if dry != null and dry.playing else 0.0)
				if held: p.stream_paused = true
	_playing = enabled

## CarSound, every tick: the dry voice's pitch scale and logic level (dB).
func follow(i: int, pitch: float, logic_db: float) -> void:
	src_pitch[i] = pitch; src_db[i] = logic_db
	for e: Echo in echoes:
		for ln: Line in e.lines: (ln.players[i] as AudioStreamPlayer3D).pitch_scale = pitch

func stop(i: int) -> void:
	src_db[i] = -80.0; src_stream[i] = null
	for e: Echo in echoes:
		for ln: Line in e.lines:
			var p: AudioStreamPlayer3D = ln.players[i]
			if p.playing: p.stop()

func set_paused(on: bool) -> void:
	held = on
	for e: Echo in echoes:
		for ln: Line in e.lines:
			for p: AudioStreamPlayer3D in ln.players: p.stream_paused = on

## The echoes' targets for one place on the road (pure; main.gd and the checks): `s` = TrackReflect.at() there,
## `lat` = the car's metres right of the centre line, `verge` = Vector2(left, right) road edge distances from the
## centre line, `eng` = the engine (world), `cam` = the camera (world), `p0` = the road point under the car, `r` = the
## road's right vector, `n` = its up normal. Per side (SIDES order) {db (relative to the engine's logic level, -80 =
## none), ms (delay), path (m), image (world), kind, hz (low-pass)}.
static func targets(s: Dictionary, lat: float, verge: Vector2, eng: Vector3, cam: Vector3, p0: Vector3, r: Vector3,
		n: Vector3) -> Array:
	var out := []
	for side: String in SIDES:
		var t := {"db": -80.0, "ms": -1.0, "path": -1.0, "image": eng, "kind": 0, "hz": ECHO_LP_NEAR_HZ}
		var d: float = s.get(side, -1.0)
		var kind := int(s.get(side + "_k", 0))
		var w: Vector3; var m: Vector3; var weight := 1.0
		if side == "up":
			if d < ECHO_MIN_CEILING_M or kind == 4: out.append(t); continue
			w = p0 + n * d; m = n
		else:
			if d < 0.0: out.append(t); continue
			var centre := d - lat if side == "left" else d + lat     # metres from the centre line
			var edge := verge.x if side == "left" else verge.y
			if kind == 4 and centre < edge: out.append(t); continue  # a sprite reaching into the road
			m = -r if side == "left" else r
			w = p0 + m * d
			weight = clampf(float(s.get(side + "_h", 0.0)) / ECHO_FULL_HEIGHT_M, 0.0, 1.0) \
					* smoothstep(ECHO_ANGLE_MIN, ECHO_ANGLE_FULL, float(s.get(side + "_a", 90.0)))
		if (cam - w).dot(m) >= 0.0 or weight <= 0.0: out.append(t); continue   # the camera beyond the surface
		var img := eng - 2.0 * (eng - w).dot(m) * m
		var path := img.distance_to(cam)
		var db := ECHO_LEVEL_DB + linear_to_db(maxf(CarSound.distance_gain(path), 1e-5)) + linear_to_db(weight) \
				+ (ECHO_BITMAP_DB if kind == 4 else 0.0)
		var k := clampf((path - ECHO_LP_NEAR_M) / (ECHO_LP_FAR_M - ECHO_LP_NEAR_M), 0.0, 1.0)
		t.db = maxf(minf(db, ECHO_MAX_DB), -80.0); t.ms = path / SPEED_OF_SOUND * 1000.0; t.path = path
		t.image = img; t.kind = kind
		t.hz = exp(lerpf(log(ECHO_LP_NEAR_HZ), log(ECHO_LP_FAR_HZ), k)) * (ECHO_BITMAP_LP if kind == 4 else 1.0)
		out.append(t)
	return out

## One drawn frame: `t` = targets() (or [] = no surfaces / no table), `listen_shift` = CarSound.listen_shift.
func update(dt: float, t: Array, listen_shift := Vector3.ZERO) -> void:
	shift = listen_shift
	var on := enabled and level > 0.0
	if on and not _playing: _restart()
	var groups := _groups()
	var ps_side := CarSound.stereo_width / maxf(CarSound.global_panning(), 1e-6)
	var a := 1.0 - exp(-dt / ECHO_GAIN_TIME_S) if dt > 0.0 else 1.0
	var any := false
	for j in echoes.size():
		var e := echoes[j]
		var tt: Dictionary = t[j] if j < t.size() else {}
		e.target = db_to_linear(tt.db) if on and tt.get("db", -80.0) > -80.0 else 0.0
		if e.target > 0.0:
			e.target_ms = tt.ms; e.path = tt.path; e.image = tt.image; e.kind = tt.kind
			e.target_hz = float(tt.hz)
		e.gain = lerpf(e.gain, e.target, a)
		if e.target == 0.0 and e.gain < ECHO_SILENT_GAIN * 0.1: e.gain = 0.0
		for ln: Line in e.lines:
			ln.silent_s = ln.silent_s + dt if e.gain * ln.weight < ECHO_SILENT_GAIN else 0.0
		_retarget(e, dt)
		any = any or e.gain > 0.0
		var ps := 0.0 if e.side == "up" else ps_side      # the ceiling's image is straight above: centred
		e.hz = (e.lines[e.active] as Line).hz
		for ln: Line in e.lines:
			for i in SOURCES:
				var amp := e.gain * ln.weight * level * groups[i]
				var p: AudioStreamPlayer3D = ln.players[i]
				p.volume_db = clampf(src_db[i] + linear_to_db(amp) + _src_offset_db(i), -80.0, 0.0) \
						if amp > 1e-5 and src_db[i] > -80.0 else -80.0
				if p.panning_strength != ps: p.panning_strength = ps
				if p.is_inside_tree(): p.global_position = e.image + shift
	if not on and not any and _playing:     # off and faded out: the copies stop (no mixing cost)
		for e: Echo in echoes:
			for ln: Line in e.lines:
				for p: AudioStreamPlayer3D in ln.players: if p.playing: p.stop()
		_playing = false

## The group slider of source `i` (linear): Player Engine for the engines, Road Noise for the wind (the echoes go to
## the Reflections bus, not through the groups).
static func _groups() -> PackedFloat32Array:
	var en := SoundBuses.group(SoundBuses.PLAYER_ENGINE) / 100.0
	return PackedFloat32Array([en, en, SoundBuses.group(SoundBuses.ROAD_NOISE) / 100.0])

## Source `i`'s level against the echo's (engine-relative) level (dB): 0 for the engines, the road echo's offset.
static func _src_offset_db(i: int) -> float:
	return ECHO_ROAD_LEVEL_DB - ECHO_LEVEL_DB if i == SRC_ROAD else 0.0

## The delay lines of `e`: a new delay only on a line whose input has been silent long enough (see the class notes).
func _retarget(e: Echo, dt: float) -> void:
	var act: Line = e.lines[e.active]; var idle: Line = e.lines[1 - e.active]
	if e.xfade < 1.0:
		e.xfade = minf(1.0, e.xfade + dt / ECHO_XFADE_S)
		act.weight = e.xfade; idle.weight = 1.0 - e.xfade
		return
	if e.target <= 0.0 or (absf(e.target_ms - act.delay_ms) <= ECHO_DELAY_STEP_MS \
			and absf(log(e.target_hz / act.hz)) <= ECHO_HZ_STEP_OCT * log(2.0)): return
	if act.silent_s * 1000.0 > maxf(act.delay_ms, e.target_ms) + ECHO_SILENT_MARGIN_MS:
		_set_line(act, e.target_ms, e.target_hz)     # nothing audible on it: set at once, the level fades in
	elif idle.silent_s * 1000.0 > maxf(idle.delay_ms, e.target_ms) + ECHO_SILENT_MARGIN_MS:
		_set_line(idle, e.target_ms, e.target_hz)
		e.active = 1 - e.active; e.xfade = 0.0

## A line's delay and low-pass cutoff, only while its input is silent (see the class notes).
func _set_line(ln: Line, ms: float, hz: float) -> void:
	ln.delay_ms = ms; ln.delay.tap1_delay_ms = ms
	ln.hz = hz; ln.lp.cutoff_hz = hz

## Turned back on (or the first update): the copies start where the dry voices are.
func _restart() -> void:
	_playing = true
	if not _can_play(): return
	for i in SOURCES:
		if src_stream[i] == null: continue
		var dry: AudioStreamPlayer3D = src_player[i]
		for e: Echo in echoes:
			for ln: Line in e.lines:
				var p: AudioStreamPlayer3D = ln.players[i]
				if not p.playing:
					p.stream = src_stream[i]
					p.play(dry.get_playback_position() if dry != null and dry.playing else 0.0)
					if held: p.stream_paused = true

## Per side: {db (the echo's level now relative to the engine's logic level, level slider and group included; -80 =
## silent), target_db, road_db (the road-noise echo relative to the wind's logic level, likewise), ms (the active
## line's delay), path, kind, active (above ECHO_ACTIVE_DB)}.
func state() -> Array:
	var out := []
	var groups := _groups()
	for e: Echo in echoes:
		var g := e.gain * level * groups[0]
		var tg := e.target * level * groups[0]
		var gr := e.gain * level * groups[SRC_ROAD]
		out.append({"side": e.side, "db": linear_to_db(g) if g > 1e-5 else -80.0,
			"target_db": linear_to_db(tg) if tg > 1e-5 else -80.0,
			"road_db": linear_to_db(gr) + _src_offset_db(SRC_ROAD) if gr > 1e-5 else -80.0,
			"ms": (e.lines[e.active] as Line).delay_ms,
			"target_ms": e.target_ms, "path": e.path, "kind": e.kind, "hz": e.hz,
			"active": g > db_to_linear(ECHO_ACTIVE_DB)})
	return out

## One line for the F3 overlay: per side delay / level ("-" = silent).
func text() -> String:
	var parts := []
	for s: Dictionary in state():
		parts.append("%s %s" % [{"left": "L", "right": "R", "up": "up"}[s.side],
			"%.0f ms %.0f dB" % [s.ms, s.db] if s.active else "-"])
	return "Echoes " + " / ".join(parts) + ("" if enabled else "   (off)")
