## The audio buses of NFSSE Reloaded (docs/SOUND.md section 2), created once at runtime on the AudioServer:
##   Master (hard limiter, LIMITER_*) <- SFX ("Sound effects volume" + the fixed MIX_TRIM_DB, the tunnel reverb, the
##   3D pan-law amplifier PAN_LAW_DB) <- Cabin (the closed-cabin stage, below) <- Player Engine, Player Tyres,
##   Player FX, Road Noise; SFX <- Ambient; SFX <- Opponents (compressor, COMP_*; its slider = the opponents' master)
##   <- Opponent Engine, Opponent Tyres, Opponent FX (the group sliders, 0..200 %; default 100 %, Road Noise 70 %:
##   GROUPS).
## Closed cabin (main.gd: the drawn view is the real cockpit with its dashboard, or the sound view forced inside): the
## world outside (the opponent groups and Ambient) through a first-order low-pass, the own car through the Cabin bus
## (a gentler first-order low-pass, a low-shelf body boom, a small-room reverb) and the Player FX impacts with extra bass. Every cabin effect is
## faded in and out over CABIN_FADE_S on a view switch (update_cabin, per drawn frame) and scaled by the panel's
## "Cabin damping" (cabin_damping, --cabin=<percent>).
## Static: one mixer for the whole program; car_sound.gd puts its voices on these buses, main.gd's Sound section
## drives the sliders.
class_name SoundBuses
extends RefCounted

const SFX := &"SFX"
const PLAYER_ENGINE := &"Player Engine"
const OPPONENT_ENGINE := &"Opponent Engine"
const PLAYER_TYRES := &"Player Tyres"
const OPPONENT_TYRES := &"Opponent Tyres"
const PLAYER_FX := &"Player FX"
const OPPONENT_FX := &"Opponent FX"
const AMBIENT := &"Ambient"
const ROAD_NOISE := &"Road Noise"
const OPPONENTS := &"Opponents"     # the opponent groups' sum: the compressor, then its slider (opponents' master)
const CABIN := &"Cabin"             # the own car's sum in the closed cabin (shelves, small room); no slider
const LIVE_ENGINE := &"Live Engine" # the simulated engine (CarSound.live): past the Cabin bus, its cabin microphone is muffled already; the Player Engine slider
## The groups in panel order: bus, command line key (--vol-<key>=<percent>), tooltip, default (%).
## Every default is 100 % (the mix as designed) except Road Noise: 70 % (-3.1 dB), the owner's choice by ear
## (2026-12-09: the wind / road noise was too loud against the rest at 100 %).
const GROUPS: Array = [
	[PLAYER_ENGINE, "player-engine", "Your car's engine (on- and off-throttle loops)", 100.0],
	[OPPONENT_ENGINE, "opponent-engine", "The opponents' engines", 100.0],
	[PLAYER_TYRES, "player-tyres", "Your car's tyre squeal (front and rear axle, gravel)", 100.0],
	[OPPONENT_TYRES, "opponent-tyres", "The opponents' tyre squeal (already 6 dB below yours at 100 %: CarSound.OPPONENT_SQUEAL_DB)", 100.0],
	[PLAYER_FX, "player-fx", "Your car's one-shots: shift, horn, wall / roadside object / landing / crash, car-to-car hits", 100.0],
	[OPPONENT_FX, "opponent-fx", "The opponents' crashes, landings and horn", 100.0],
	[AMBIENT, "ambient", "Roadside loops, the TR6 tunnel and bridge sounds", 100.0],
	[ROAD_NOISE, "road-noise", "Wind / road noise of every car (yours and the opponents'). Default 70 % (-3.1 dB), the only group not at 100 %: at 100 % it was too loud against the rest", 70.0],
	[OPPONENTS, "opponents", "Opponents' master: over the three opponent groups (engines, tyres, FX), after their compressor", 100.0],
]
const OUTSIDE_GROUPS: Array = [OPPONENT_ENGINE, OPPONENT_TYRES, OPPONENT_FX]   # the opponents: into Opponents
const MUFFLED_GROUPS: Array = [OPPONENT_ENGINE, OPPONENT_TYRES, OPPONENT_FX, AMBIENT]   # low-pass in the closed cabin
## Into the Cabin bus. Road Noise too: it also carries the opponents' wind, which then gets the cabin shelves as well
## (it is heard through the body like the own wind; the opponents' wind is quiet next to their engines).
const CABIN_GROUPS: Array = [PLAYER_ENGINE, PLAYER_TYRES, PLAYER_FX, ROAD_NOISE]
const PERCENT_MAX := 200.0

## --- tuning: tunnel reverb (AudioEffectReverb on SFX, faded in with the player car's tunnel flag) ---
const REVERB_WET := 0.3            # wet level deep in a tunnel (panel "Tunnel reverb" slider); 0 = off
const REVERB_ROOM_SIZE := 0.6
const REVERB_DAMPING := 0.6        # high-frequency damping of the tail
const REVERB_SPREAD := 1.0
const REVERB_HIPASS := 0.15        # keeps the engine's rumble out of the tail
const REVERB_PREDELAY_MS := 35.0   # first reflection: walls a few metres away
const REVERB_PREDELAY_FEEDBACK := 0.25
## --- calibration: 3D output stage (docs/SOUND.md section 3, "Output stage") ---
## Godot pans a 3D voice by equal power: a centred one reaches each stereo channel at sqrt(1/2) (-3.01 dB, measured
## with the movie writer 2026-12-09), where the old 2D players + AudioEffectPanner (pan 64) gave both channels unity.
## An AudioEffectAmplify of +3.01 dB on SFX (every voice there is an AudioStreamPlayer3D) puts a centred voice back at
## the game's level whatever the stereo width (Godot's stereo law is equal power). A voice fully to one side then gets
## +2.75 / -9.30 dB at the stereo width 0.75 (CarSound.STEREO_WIDTH, since 2026-12-15; measured), +2.06 / -3.96 dB at
## Godot's default 0.5 before (the old panner: 0 dB / silent).
const PAN_LAW_DB := 3.0103
## --- headroom: fixed mix trim (docs/SOUND.md section 2, "Headroom"; 2026-12-13) ---
## On the SFX bus volume, below the "Sound effects volume": the whole mix 6 dB down, so single voices no longer sit at
## full scale and the sum of the player's car and a pack of opponents stays under the limiter. Separate from PAN_LAW_DB
## (calibration) and not a slider: every level in docs/SOUND.md is relative to it.
const MIX_TRIM_DB := -6.0
## While the simulated engine plays (car_sound.gd LIVE_MIX_DB): the whole mix this much lower, room for the louder engine.
const LIVE_REST_DB := -2.0
static var live_rest_db := LIVE_REST_DB         # the sound lab
## --- tuning: closed cabin (the real cockpit view only; docs/SOUND.md "Closed cabin") ---
## A car body's sound insulation rises with frequency (mass law, about 6 dB per octave from a few hundred Hz): the cabin
## sounds muffled because the highs are gone, not because of extra bass. Both low-passes are therefore first order
## (6 dB/octave, set_first_order_lowpass; Godot's FILTER_6DB alone is a 12 dB/octave biquad).
## The world outside through the body: on the opponent groups and Ambient (MUFFLED_GROUPS).
const CABIN_OUTSIDE_CUTOFF_HZ := 400.0   # until 2026-12-14: 1500 Hz (2500 before), 12 dB/octave, -6 dB at the cutoff
## The own car (Cabin bus): about -3 / -6 / -11 / -14 dB at 0.5 / 1 / 2 / 4 kHz wanted (half to two thirds of the
## material figures); until 2026-12-14 a high shelf of -6 dB above 4.5 kHz, which left it far too bright.
const CABIN_OWN_CUTOFF_HZ := 650.0
const CABIN_CUTOFF_MIN_HZ := 200.0 # floor of both cutoffs with "Cabin damping" above 100 % (log extrapolation)
const CABIN_LOW_SHELF_HZ := 120.0  # the own car's body boom (Cabin bus)
const CABIN_LOW_SHELF_DB := 1.0    # 2.5 dB until 2026-12-14 (too much bass at high damping)
## Impacts (Player FX: wall / object / landing / crash / car hits; the shift and horn live there too): extra bass.
const CABIN_IMPACT_HZ := 150.0
const CABIN_IMPACT_DB := 2.0       # 3 dB until 2026-12-14
## Small-room early reflections on the Cabin bus: short, dry, heavily damped; only the wet level is faded.
const CABIN_ROOM_WET := 0.08
const CABIN_ROOM_SIZE := 0.1
const CABIN_ROOM_DAMPING := 0.9
const CABIN_ROOM_SPREAD := 0.5
const CABIN_ROOM_HIPASS := 0.3     # no low-end smear from the engine
const CABIN_ROOM_PREDELAY_MS := 5.0   # next to none (Godot's reverb takes at least 10 samples)
const CABIN_ROOM_PREDELAY_FEEDBACK := 0.0
const CABIN_ROOM_WET_MAX := 0.5   # panel "Cabin room" slider's top (CABIN_ROOM_WET and CABIN_ROOM_SPREAD: its defaults)
## The cabin stage is not switched hard (that can click): on a view switch every cabin effect is enabled at its
## neutral end (low-passes at CABIN_OPEN_HZ, next to transparent; shelves at 0 dB; reverb wet 0), swept over CABIN_FADE_S
## (cutoff logarithmically, shelf dB and wet linearly), and on the way out swept back and disabled at the neutral end.
const CABIN_FADE_S := 0.15
const CABIN_OPEN_HZ := 20000.0    # also the first-order low-passes' fixed second pole (set_first_order_lowpass)
## Panel "Cabin damping" (%): 0 = no cabin effect, 100 = the values above. Above 100 % only the high-frequency loss grows
## (both cutoffs further down, CABIN_CUTOFF_MIN_HZ the floor); the bass shelves and the room stay at their 100 % values.
const CABIN_DAMPING_MAX := 200.0
const CABIN_DAMPING_DEFAULT := 75.0   # the owner's choice by ear (2026-12-15): 100 % was a little too much
## --- headroom (docs/SOUND.md section 2, "Headroom") ---
## Opponents: an AudioEffectCompressor on the sum of the three Opponent buses. Since 2026-12-13 the opponents' level
## budget (CarSound.field_db, OPP_BUDGET_*) takes a pack down first, deterministically; the compressor only catches what
## is left (peaks, one-shots, sliders above 100 %). Threshold on the per-channel peak at that bus (a centred voice is at
## -3 dB there: the pan-law amplifier comes later on SFX; one fully to the side at -0.26 dB on its near channel with the
## stereo width 0.75, -0.97 dB with 0.5: the opponents' voices are at most their logic level - 3.01 dB, so a single one
## stays under the threshold; verify/sound_levels.gd: the pack's coherent bound -1.1 dB there, compressor idle). The player's buses do not pass through it: the own car is
## never ducked (no sidechain). The Opponents slider (GROUPS) is this bus's volume, applied after the compressor.
const COMP_THRESHOLD_DB := -1.0
const COMP_RATIO := 3.0
const COMP_ATTACK_US := 10000.0    # 10 ms: lets the attack of a hit through, catches the engines' sum
const COMP_RELEASE_MS := 250.0
const COMP_GAIN_DB := 0.0          # no make-up gain: below the threshold the opponents are as before
## Master: an AudioEffectHardLimiter as the last effect, the safety net against clipping (whatever sums up: the pan
## law's up to +2.75 dB on the near ear at the stereo width 0.75, the reverb, the sliders at 200 %). Not a level knob: it should hardly ever act.
const LIMITER_CEILING_DB := -0.3
const LIMITER_RELEASE_S := 0.1

static var reverb_on := true       # panel "Tunnel reverb"
static var reverb_wet := REVERB_WET
static var reverb_mix := 0.0       # 0 = open road, 1 = deep in a tunnel (CarSound of the player)
static var cabin := false          # target: the player listens from inside the closed cabin
static var cabin_mix := 0.0        # the fade: 0 = open (cabin effects off) ... 1 = the full cabin
static var cabin_damping := CABIN_DAMPING_DEFAULT  # panel "Cabin damping" / --cabin=<percent>: scales the cabin effects
static var cabin_room_wet := CABIN_ROOM_WET        # panel "Cabin room": the small room's wet level at full strength
static var cabin_room_spread := CABIN_ROOM_SPREAD  # panel "Cabin room width": the small room's stereo spread
static var percent := {}           # bus name -> slider value (%)
static var master_fx := 127        # "Sound effects volume" 0..127
static var paused := false         # the game's pause (main.gd set_paused): SFX muted, the reverb's tail too

## Creates the buses (once; later calls do nothing).
static func ensure() -> void:
	if AudioServer.get_bus_index(SFX) >= 0: return
	var sfx := _add(SFX, &"Master")
	var rev := AudioEffectReverb.new()
	rev.room_size = REVERB_ROOM_SIZE; rev.damping = REVERB_DAMPING; rev.spread = REVERB_SPREAD
	rev.hipass = REVERB_HIPASS; rev.predelay_msec = REVERB_PREDELAY_MS; rev.predelay_feedback = REVERB_PREDELAY_FEEDBACK
	rev.dry = 1.0; rev.wet = 0.0
	AudioServer.add_bus_effect(sfx, rev, 0)
	AudioServer.set_bus_effect_enabled(sfx, 0, false)
	var amp := AudioEffectAmplify.new()
	amp.volume_db = PAN_LAW_DB
	AudioServer.add_bus_effect(sfx, amp, 1)
	var opp := _add(OPPONENTS, SFX)                  # before its groups: a bus sends only to one before it
	var cab := _add(CABIN, SFX)                      # before its groups too
	var own := AudioEffectLowPassFilter.new(); set_first_order_lowpass(own, CABIN_OPEN_HZ)
	var ls := AudioEffectLowShelfFilter.new(); ls.cutoff_hz = CABIN_LOW_SHELF_HZ; ls.gain = 1.0
	var room := AudioEffectReverb.new()
	room.room_size = CABIN_ROOM_SIZE; room.damping = CABIN_ROOM_DAMPING; room.spread = cabin_room_spread
	room.hipass = CABIN_ROOM_HIPASS; room.predelay_msec = CABIN_ROOM_PREDELAY_MS
	room.predelay_feedback = CABIN_ROOM_PREDELAY_FEEDBACK; room.dry = 1.0; room.wet = 0.0
	for e: AudioEffect in [own, ls, room]:           # 0 low-pass, 1 low shelf, 2 small room
		AudioServer.add_bus_effect(cab, e, AudioServer.get_bus_effect_count(cab))
		AudioServer.set_bus_effect_enabled(cab, AudioServer.get_bus_effect_count(cab) - 1, false)
	var comp := AudioEffectCompressor.new()
	comp.threshold = COMP_THRESHOLD_DB; comp.ratio = COMP_RATIO; comp.attack_us = COMP_ATTACK_US
	comp.release_ms = COMP_RELEASE_MS; comp.gain = COMP_GAIN_DB
	AudioServer.add_bus_effect(opp, comp, 0)
	var lim := AudioEffectHardLimiter.new()
	lim.ceiling_db = LIMITER_CEILING_DB; lim.release = LIMITER_RELEASE_S
	var master := AudioServer.get_bus_index(&"Master")
	AudioServer.add_bus_effect(master, lim, AudioServer.get_bus_effect_count(master))   # last on Master
	for g: Array in GROUPS:
		var to := OPPONENTS if g[0] in OUTSIDE_GROUPS else (CABIN if g[0] in CABIN_GROUPS else SFX)
		var i := opp if g[0] == OPPONENTS else _add(g[0], to)
		percent[g[0]] = g[3]
		AudioServer.set_bus_volume_db(i, linear_to_db(g[3] / 100.0))
		if g[0] in MUFFLED_GROUPS:
			var lp := AudioEffectLowPassFilter.new()
			set_first_order_lowpass(lp, CABIN_OPEN_HZ)
			AudioServer.add_bus_effect(i, lp, 0)
			AudioServer.set_bus_effect_enabled(i, 0, false)
		elif g[0] == PLAYER_FX:
			var imp := AudioEffectLowShelfFilter.new()
			imp.cutoff_hz = CABIN_IMPACT_HZ; imp.gain = 1.0
			AudioServer.add_bus_effect(i, imp, 0)
			AudioServer.set_bus_effect_enabled(i, 0, false)
	var le := _add(LIVE_ENGINE, SFX)
	if AudioServer.get_bus_effect_count(le) == 0:                   # "Cabin room" for the simulated engine too
		var lr := AudioEffectReverb.new(); lr.room_size = CABIN_ROOM_SIZE; lr.damping = CABIN_ROOM_DAMPING; lr.spread = cabin_room_spread
		lr.hipass = CABIN_ROOM_HIPASS; lr.predelay_msec = CABIN_ROOM_PREDELAY_MS; lr.predelay_feedback = CABIN_ROOM_PREDELAY_FEEDBACK
		lr.dry = 1.0; lr.wet = 0.0
		AudioServer.add_bus_effect(le, lr, 0); AudioServer.set_bus_effect_enabled(le, 0, false)
	set_master(master_fx)
	apply_reverb()
	set_cabin(cabin, true)

static func _add(name: StringName, send: StringName) -> int:
	AudioServer.add_bus()
	var i := AudioServer.bus_count - 1
	AudioServer.set_bus_name(i, name)
	AudioServer.set_bus_send(i, send)
	return i

static func bus(name: StringName) -> int:
	ensure()
	return AudioServer.get_bus_index(name)

## A group's volume in percent of linear amplitude (100 = 0 dB, 200 = +6 dB, 0 = muted).
static func set_group(name: StringName, pct: float) -> void:
	var i := bus(name)
	if i < 0: return
	pct = clampf(pct, 0.0, PERCENT_MAX)
	percent[name] = pct
	AudioServer.set_bus_mute(i, pct <= 0.0)
	AudioServer.set_bus_volume_db(i, linear_to_db(pct / 100.0) if pct > 0.0 else -80.0)
	if name == PLAYER_ENGINE:
		var l := AudioServer.get_bus_index(LIVE_ENGINE)
		AudioServer.set_bus_mute(l, AudioServer.is_bus_mute(i)); AudioServer.set_bus_volume_db(l, AudioServer.get_bus_volume_db(i))

static func group(name: StringName) -> float:
	ensure()
	return float(percent.get(name, default_percent(name)))

## A group's default (GROUPS: 100 %, Road Noise 70 %).
static func default_percent(name: StringName) -> float:
	for g: Array in GROUPS:
		if g[0] == name: return g[3]
	return 100.0

## Every group back to its default.
static func reset_groups() -> void:
	for g: Array in GROUPS: set_group(g[0], g[3])

## How much of the mix belongs to the simulated engine (0 ... 1, its crossfade): LIVE_REST_DB on the SFX bus.
static var live_share := 0.0
static func set_live_share(s: float) -> void:
	if s == live_share: return
	live_share = s
	if AudioServer.get_bus_index(SFX) >= 0: set_master(master_fx)

static func set_live_rest(db: float) -> void:
	live_rest_db = db
	if AudioServer.get_bus_index(SFX) >= 0: set_master(master_fx)

## The game's effects volume (0..127, linear as the game scaled its 0..127 volumes) plus MIX_TRIM_DB: the SFX bus.
## 0 = silent.
static func set_master(fx: int) -> void:
	master_fx = clampi(fx, 0, 127)
	var i := bus(SFX)
	AudioServer.set_bus_mute(i, master_fx <= 0 or paused)
	AudioServer.set_bus_volume_db(i, linear_to_db(master_fx / 127.0) + MIX_TRIM_DB + live_rest_db * live_share if master_fx > 0 else -80.0)

## The game's pause: the SFX bus (every voice's way to Master) muted while `on`; the voices themselves are held by
## CarSound.set_paused. The volume slider keeps working meanwhile (set_master keeps the mute).
static func set_paused(on: bool) -> void:
	paused = on
	set_master(master_fx)

## The tunnel reverb at `mix` (0..1) of reverb_wet; disabled while dry.
static func set_reverb_mix(mix: float) -> void:
	reverb_mix = clampf(mix, 0.0, 1.0)
	apply_reverb()

static func apply_reverb() -> void:
	var i := bus(SFX)
	var wet := reverb_wet * reverb_mix if reverb_on else 0.0
	(AudioServer.get_bus_effect(i, 0) as AudioEffectReverb).wet = wet
	AudioServer.set_bus_effect_enabled(i, 0, wet > 0.0)

static func reverb_wet_now() -> float:
	var i := bus(SFX)
	if not AudioServer.is_bus_effect_enabled(i, 0): return 0.0
	return (AudioServer.get_bus_effect(i, 0) as AudioEffectReverb).wet

## The closed-cabin stage: on while the player listens from inside the closed cabin (main.gd via CarSound.closed_cabin).
## Sets the target; the effects follow over CABIN_FADE_S (update_cabin), or at once with `instant` (start-up, the player
## car's first tick). Turning it on enables the effects at once at their neutral end, so the state is right without a
## frame in between.
static func set_cabin(on: bool, instant := false) -> void:
	cabin = on
	if instant: cabin_mix = 1.0 if on else 0.0
	_apply_cabin()

## The cabin fade one frame (`dt` s) on (car_sound.gd, the player's CarSound, once per drawn frame).
static func update_cabin(dt: float) -> void:
	var m := move_toward(cabin_mix, 1.0 if cabin else 0.0, dt / CABIN_FADE_S)
	if m == cabin_mix: return
	cabin_mix = m
	_apply_cabin()

## "Cabin damping" (panel, --cabin=): 0..CABIN_DAMPING_MAX %, 100 = the tuning above; applied at once.
static func set_cabin_damping(pct: float) -> void:
	cabin_damping = clampf(pct, 0.0, CABIN_DAMPING_MAX)
	if AudioServer.get_bus_index(SFX) >= 0: _apply_cabin()

## "Cabin room" (panel): the small room's wet level at full cabin strength (0..CABIN_ROOM_WET_MAX; still scaled by
## cabin_bass_strength and faded like before); applied at once.
static func set_cabin_room_wet(wet: float) -> void:
	cabin_room_wet = clampf(wet, 0.0, CABIN_ROOM_WET_MAX)
	if AudioServer.get_bus_index(SFX) >= 0: _apply_cabin()

## "Cabin room width" (panel): the small room's stereo spread (0..1), set on the reverb directly (not faded).
static func set_cabin_room_spread(spread: float) -> void:
	cabin_room_spread = clampf(spread, 0.0, 1.0)
	if AudioServer.get_bus_index(SFX) >= 0:
		(AudioServer.get_bus_effect(bus(CABIN), 2) as AudioEffectReverb).spread = cabin_room_spread
		(AudioServer.get_bus_effect(bus(LIVE_ENGINE), 0) as AudioEffectReverb).spread = cabin_room_spread

## The cabin strength of the high-frequency loss now: the fade times the damping (0 = neutral, 1 = the constants, up
## to 2).
static func cabin_strength() -> float:
	return cabin_mix * cabin_damping / 100.0

## The strength of the bass shelves and the room now: as cabin_strength, the damping capped at 100 % (0 ... 1).
static func cabin_bass_strength() -> float:
	return cabin_mix * minf(cabin_damping, 100.0) / 100.0

## A low-pass's cutoff now (Hz): logarithmic from CABIN_OPEN_HZ (strength 0) to `full_hz` (1), beyond that
## extrapolated down to CABIN_CUTOFF_MIN_HZ.
static func cabin_cutoff_hz(full_hz: float) -> float:
	return maxf(exp(lerpf(log(CABIN_OPEN_HZ), log(full_hz), cabin_strength())), CABIN_CUTOFF_MIN_HZ)

## A shelf's level now (dB): `full_db` times the bass strength.
static func cabin_shelf_db(full_db: float) -> float:
	return full_db * cabin_bass_strength()

## Makes Godot's low-pass a first-order one (6 dB/octave) with its -3 dB point at `pole_hz`. Godot's filter
## (AudioFilterSW) is one RBJ-cookbook biquad per stage, FILTER_6DB = one stage: 12 dB/octave, and at the default
## resonance (Q) 0.5 two equal poles (-6 dB at the cutoff). A biquad with Q below 0.5 has two real poles, at
## w0 (S -/+ sqrt(S^2 - 4)) / 2 with S = 1/Q: no peak at all, and 6 dB/octave between them. So: one pole at `pole_hz`,
## the other fixed at CABIN_OPEN_HZ (at most 0.48 x the mix rate), both pre-warped for the bilinear transform
## (Omega = tan(pi f / fs)), cutoff = the poles' geometric mean, Q = w0 / (Omega1 + Omega2) (0.5 at the open end: the
## same filter as a plain FILTER_6DB at 20 kHz). The response then is exactly first order up to ~10 kHz.
static func set_first_order_lowpass(lp: AudioEffectLowPassFilter, pole_hz: float) -> void:
	var fs := AudioServer.get_mix_rate()
	var top := minf(CABIN_OPEN_HZ, 0.48 * fs)
	var o1 := tan(PI * minf(pole_hz, top) / fs)
	var o2 := tan(PI * top / fs)
	var w0 := sqrt(o1 * o2)
	lp.db = AudioEffectFilter.FILTER_6DB
	lp.cutoff_hz = atan(w0) * fs / PI
	lp.resonance = w0 / (o1 + o2)

## Godot's shelf filters (one stage, the RBJ biquad) take their `gain` as the cookbook's A: the shelf is A^2, so a
## shelf of `db` dB needs gain = 10^(db / 40).
static func shelf_gain(db: float) -> float:
	return db_to_linear(db / 2.0)

static func _apply_cabin() -> void:
	var on := (cabin or cabin_mix > 0.0) and cabin_damping > 0.0
	var hz := cabin_cutoff_hz(CABIN_OUTSIDE_CUTOFF_HZ)
	for name: StringName in MUFFLED_GROUPS:
		var i := bus(name)
		if i < 0: continue
		set_first_order_lowpass(AudioServer.get_bus_effect(i, 0) as AudioEffectLowPassFilter, hz)
		AudioServer.set_bus_effect_enabled(i, 0, on)
	var c := bus(CABIN)
	set_first_order_lowpass(AudioServer.get_bus_effect(c, 0) as AudioEffectLowPassFilter, cabin_cutoff_hz(CABIN_OWN_CUTOFF_HZ))
	(AudioServer.get_bus_effect(c, 1) as AudioEffectLowShelfFilter).gain = shelf_gain(cabin_shelf_db(CABIN_LOW_SHELF_DB))
	(AudioServer.get_bus_effect(c, 2) as AudioEffectReverb).wet = cabin_room_wet * cabin_bass_strength()
	for k in 3: AudioServer.set_bus_effect_enabled(c, k, on)
	var le := AudioServer.get_bus_index(LIVE_ENGINE)
	if le >= 0 and AudioServer.get_bus_effect_count(le) > 0:
		(AudioServer.get_bus_effect(le, 0) as AudioEffectReverb).wet = cabin_room_wet * cabin_bass_strength()
		AudioServer.set_bus_effect_enabled(le, 0, on)
	var fx := bus(PLAYER_FX)
	(AudioServer.get_bus_effect(fx, 0) as AudioEffectLowShelfFilter).gain = shelf_gain(cabin_shelf_db(CABIN_IMPACT_DB))
	AudioServer.set_bus_effect_enabled(fx, 0, on)

## Group defaults from the command line: --vol-<key>=<percent> (keys in GROUPS); --cabin=<percent> (Cabin damping).
static func apply_cmdline(args: PackedStringArray) -> void:
	for a in args:
		if a.begins_with("--cabin="): set_cabin_damping(float(a.substr(8)))
		for g: Array in GROUPS:
			var pre := "--vol-%s=" % g[1]
			if a.begins_with(pre): set_group(g[0], float(a.substr(pre.length())))
