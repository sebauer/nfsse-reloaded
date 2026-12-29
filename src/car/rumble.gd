class_name Rumble
extends RefCounted
## Gamepad rumble (Reloaded only, not in NFS SE): from the player's car state a strength for the pad's two motors
## (strong = low frequency, weak = high frequency), re-issued every frame with Input.start_joy_vibration.
## Layers, highest priority first (a higher layer ducks the ones below by DUCK x its level; per motor the max wins):
##   hits:    a wall hit (CarModel.wall_hit_peak, m/s into the wall), a roadside object (CarModel.prop_hits) or a
##            car-to-car impulse (CarCollision event j): instant attack, exponential decay, per kind its own shape
##            (wall hard and short, car duller and longer, prop a softer thump); hard hits add a short rebound pulse
##   landing: after a jump (CarModel.landing / landed, latched per tick in main.gd): a kick on the strong motor by the
##            landing speed
##   crash:   the start of a crash (CarModel.crashed rises): a long heavy rumble-out on the strong motor; silence after
##   shift:   two stages, "klack ... KLOCK" (both latched per tick in main.gd): the gear change begins
##            (CarModel.shift_anim reaches 15, the tick it was set to 16): a light short pulse on the weak motor (the
##            lever through the gate); the game's shift sound (CarModel.shift_sound, >= 4 ticks later): a firmer pulse on
##            both motors (the gear engages), a little stronger at full throttle
##   tyres:   from the first slide (CarModel.slide_f / slide_r > 0, where the game's tyre squeal sound starts) a fine
##            vibration on the weak motor that ramps up with the slide amount to SKID_MIN (skid marks start); skid
##            marks: a step above it; locked wheels / wheelspin: coarser (weak + some strong); all by the speed, silent
##            at a standstill and while crashed (the crash mode reuses slide_f / slide_r for its impact sound)
##   gravel:  a wheel on a shoulder with the gravel flag (CarModel.surface / _surface().spin): irregular stones on the
##            weak motor (seeded noise), the pulse rate rising with the speed, a small share on the strong motor
##   limiter: the last LIMITER_BAND rpm below the redline: a soft vibration on the weak motor, easing in with the rpm
## strength (panel slider, --rumble=<k>, --norumble = 0) scales the output, clamped to 1.
## All strengths are constants here; docs/SETUP.md "Gamepad rumble".

const KICK_WALL_V := 15.0        # m/s into a wall for a full kick
const KICK_PROP_V := 25.0        # m/s into a roadside object for a full (0.8) thump
const KICK_CAR_J := 6.0          # car-to-car impulse for a full kick (CarCollision CRASH_IMPULSE is the crash limit)
const KICK_MIN := 0.35           # a kick starts at least this strong (a light hit is still felt)
const KICK_FLOOR := 0.03         # an exponential tail below this is cut to 0
# per hit kind: decay time constant (s), weak motor share of the kick
const WALL_TAU := 0.10           # wall: hard and short ...
const WALL_WEAK := 0.45          # ... with a sharp edge on the weak motor
const CAR_TAU := 0.22            # car-to-car: duller and longer
const CAR_WEAK := 0.12
const PROP_TAU := 0.15           # roadside object: a softer thump
const PROP_WEAK := 0.20
const REBOUND_MIN := 0.6         # a hit at least this strong (0 ... 1 before KICK_MIN) gets a rebound pulse ...
const REBOUND_DELAY := 0.12      # s after the hit ...
const REBOUND_AMP := 0.5         # x the kick ...
const REBOUND_TAU := 0.05        # s, its decay
const LAND_V_MIN := 0.5          # m/s landing speed below which a landing is not felt
const LAND_V_FULL := 9.0         # m/s for a full landing kick
const LAND_MIN := 0.3            # a felt landing starts at least this strong
const LAND_TAU := 0.16           # s, decay
const LAND_WEAK := 0.25          # weak motor share
const CRASH_AMP := 1.0           # crash start: strong motor ...
const CRASH_TAU := 0.30          # ... decaying (exponential, cut at KICK_FLOOR: ~1 s)
const CRASH_WEAK := 0.35         # weak motor share, decaying twice as fast
# shift: the pulses last whole frames (the first always); a pad's motors need >= 2 ... 3 frames to spin up
const SHIFT_GATE := 0.28         # stage 1 (gear change begins): weak motor only, light ...
const SHIFT_GATE_TIME := 0.06    # ... and short (s)
const SHIFT_TIME := 0.10         # s, stage 2 (the shift sound: the gear engages)
const SHIFT_MIN := 0.5           # stage 2 strong motor, released throttle ...
const SHIFT_MAX := 0.6           # ... full throttle
const SHIFT_WEAK := 0.5          # stage 2 weak motor: x the strong motor's level
const TYRE_V_MIN := 1.0          # m/s: below this the tyres are silent
const TYRE_V_FULL := 30.0        # m/s for the full tyre strengths (TYRE_V_LOW x at TYRE_V_MIN)
const TYRE_V_LOW := 0.5
const TYRE_SLIDE_MIN := 0.05     # weak motor at the first slide (slide amount > 0: the game's squeal sound starts) ...
const TYRE_SLIDE_MAX := 0.16     # ... ramping linearly to this at CarModel.SKID_MIN (60) and staying there above it
const TYRE_SKID := 0.24          # weak motor with skid marks (front or rear)
const TYRE_LOCK := 0.294         # weak motor with a locked axle or wheelspin ...
const TYRE_LOCK_STRONG := 0.098  # ... and the strong motor (coarse)
const GRAVEL_MIN := 0.15         # weak motor on gravel at a standstill-ish speed ...
const GRAVEL_MAX := 0.55         # ... and at GRAVEL_V_FULL (the mean level; the stones vary around it)
const GRAVEL_V_FULL := 35.0      # m/s
const GRAVEL_RATE_MIN := 7.0     # stones per second at low speed ...
const GRAVEL_RATE_MAX := 24.0    # ... and at GRAVEL_V_FULL
const GRAVEL_LOW := 0.65         # x the level between stones ...
const GRAVEL_HIGH := 1.3         # ... and at the hardest stone's hit (the mean stays near the level x 0.8)
const GRAVEL_STRONG := 0.18      # strong motor share of a stone's hit
const GRAVEL_SEED := 1996        # the stones' noise (deterministic)
const LIMITER_BAND := 300.0      # rpm below the redline where the vibration starts (late: only just before the cut)
const LIMITER_MIN := 0.05
const LIMITER_MAX := 0.30
const DUCK := 0.8                # a higher layer at level x scales the lower ones by 1 - DUCK x

var strength := 1.0              # global factor 0 ... 1.5 (0 = off), the output is clamped to 1
var weak := 0.0                  # last output
var strong := 0.0
var last_gravel := Vector2.ZERO  # the gravel layer after ducking (verify/rumble.gd)
var _active := false             # a vibration has been started and not yet stopped
# the current hit: amplitude, time since it, decay, weak share, rebound amplitude
var _hit_amp := 0.0
var _hit_t := 0.0
var _hit_tau := WALL_TAU
var _hit_weak := 0.0
var _hit_reb := 0.0
var _land_amp := 0.0
var _land_t := 0.0
var _crash_t := -1.0             # time since the crash started, < 0 = none
var _was_crashed := false
var _shift_amp := 0.0
var _shift_left := 0.0           # stage 2: time left
var _gate_left := 0.0            # stage 1: time left
var _rng := RandomNumberGenerator.new()
var _g_phase := 0.0              # gravel: phase within the current stone (0 ... 1)
var _g_stone := 0.0              # its hardness 0 ... 1

func _init() -> void:
	_rng.seed = GRAVEL_SEED

## Everything back to rest (the output too).
func clear() -> void:
	_hit_amp = 0.0; _land_amp = 0.0; _crash_t = -1.0; _was_crashed = false; _shift_left = 0.0; _gate_left = 0.0
	_g_phase = 0.0; _g_stone = 0.0; _rng.seed = GRAVEL_SEED

## The current hit's level (strong motor) at time t since it.
func _hit_level(t: float) -> float:
	if _hit_amp <= 0.0: return 0.0
	var s := _hit_amp * exp(-t / _hit_tau)
	if _hit_reb > 0.0 and t >= REBOUND_DELAY: s = maxf(s, _hit_reb * exp(-(t - REBOUND_DELAY) / REBOUND_TAU))
	return s

## A kick from outside: strength 0 ... 1 (the kick starts at KICK_MIN), the stronger one wins.
func hit(strength01: float, tau := WALL_TAU, weak_share := WALL_WEAK, scale := 1.0) -> void:
	var x := clampf(strength01, 0.0, 1.0)
	var amp := lerpf(KICK_MIN, 1.0, x) * scale
	if amp < _hit_level(_hit_t): return
	_hit_amp = amp; _hit_t = 0.0; _hit_tau = tau; _hit_weak = weak_share
	_hit_reb = amp * REBOUND_AMP if x >= REBOUND_MIN else 0.0

func hit_wall(v: float) -> void:
	if v > 0.0: hit(v / KICK_WALL_V, WALL_TAU, WALL_WEAK)

## A roadside object (sign, lamp ...) at v m/s: a softer thump than a wall.
func hit_prop(v: float) -> void:
	if v > 2.0: hit(minf(v / KICK_PROP_V, 1.0) * 0.8, PROP_TAU, PROP_WEAK)

func hit_cars(j: float) -> void:
	if j > 0.0: hit(j / KICK_CAR_J, CAR_TAU, CAR_WEAK)

## A landing after a jump at v m/s (CarModel.landing).
func land(v: float) -> void:
	if v < LAND_V_MIN: return
	var amp := lerpf(LAND_MIN, 1.0, clampf(v / LAND_V_FULL, 0.0, 1.0))
	if amp >= _land_amp * exp(-_land_t / LAND_TAU): _land_amp = amp; _land_t = 0.0

## Shift stage 1: the gear change began (the lever goes through the gate).
func shift_gate() -> void:
	_gate_left = SHIFT_GATE_TIME

## Shift stage 2: the shift sound played (the gear engages); throttle 0 ... 1.
func shift(throttle: float) -> void:
	_shift_amp = lerpf(SHIFT_MIN, SHIFT_MAX, clampf(throttle, 0.0, 1.0)); _shift_left = SHIFT_TIME

## A pulse of `total` s in whole frames: on while time is left (the first frame always, the last when more than half
## of it is left).
static func _pulse_on(left: float, total: float, dt: float) -> bool:
	return left >= total or left > 0.5 * dt

## Strengths (weak, strong) for the car's state; dt = frame time (advances the envelopes).
func compute(car: CarModel, dt: float) -> Vector2:
	var layers: Array[Vector2] = []
	# hits
	var hs := _hit_level(_hit_t)
	if hs < KICK_FLOOR: hs = 0.0
	if hs == 0.0 and _hit_t > REBOUND_DELAY: _hit_amp = 0.0
	layers.append(Vector2(hs * _hit_weak, hs))
	_hit_t += dt
	# landing
	var ls := _land_amp * exp(-_land_t / LAND_TAU) if _land_amp > 0.0 else 0.0
	if ls < KICK_FLOOR: ls = 0.0; _land_amp = 0.0
	layers.append(Vector2(ls * LAND_WEAK, ls))
	_land_t += dt
	# crash: the rumble-out from its start, silence after
	if car.crashed and not _was_crashed: _crash_t = 0.0
	_was_crashed = car.crashed
	var c := Vector2.ZERO
	if _crash_t >= 0.0:
		var cs := CRASH_AMP * exp(-_crash_t / CRASH_TAU)
		if cs < KICK_FLOOR: _crash_t = -1.0
		else: c = Vector2(CRASH_WEAK * exp(-2.0 * _crash_t / CRASH_TAU), cs); _crash_t += dt
	layers.append(c)
	# shift: stage 1 (weak only), stage 2 (both motors), per motor the max
	var sh := Vector2.ZERO
	if _gate_left > 0.0 and _pulse_on(_gate_left, SHIFT_GATE_TIME, dt): sh.x = SHIFT_GATE
	if _shift_left > 0.0 and _pulse_on(_shift_left, SHIFT_TIME, dt):
		sh = Vector2(maxf(sh.x, _shift_amp * SHIFT_WEAK), _shift_amp)
	_gate_left -= dt; _shift_left -= dt
	layers.append(sh)
	# tyres, gravel, limiter: not while crashed
	var v := absf(car.v_long)
	var t := Vector2.ZERO
	if not car.crashed and v > TYRE_V_MIN:
		var k := lerpf(TYRE_V_LOW, 1.0, clampf((v - TYRE_V_MIN) / (TYRE_V_FULL - TYRE_V_MIN), 0.0, 1.0))
		var sl := maxf(car.slide_f, car.slide_r)
		if sl > 0.0: t.x = lerpf(TYRE_SLIDE_MIN, TYRE_SLIDE_MAX, minf(sl / CarModel.SKID_MIN, 1.0))
		if car.skid_f or car.skid_r: t.x = maxf(t.x, TYRE_SKID)
		if car.locked_f or car.locked_r or car.wheelspin: t = Vector2(maxf(t.x, TYRE_LOCK), TYRE_LOCK_STRONG)
		t *= k
	layers.append(t)
	var g := Vector2.ZERO
	if not car.crashed and car.surface != 0 and car._surface().get("spin", false) and v > 1.0:
		var sp := clampf(v / GRAVEL_V_FULL, 0.0, 1.0)
		_g_phase += dt * lerpf(GRAVEL_RATE_MIN, GRAVEL_RATE_MAX, sp)
		while _g_phase >= 1.0:
			_g_phase -= 1.0; _g_stone = _rng.randf()
		var lvl := lerpf(GRAVEL_MIN, GRAVEL_MAX, sp)
		var e := _g_stone * (1.0 - _g_phase) * (1.0 - _g_phase)     # a stone's hit, fading until the next one
		g = Vector2(lvl * lerpf(GRAVEL_LOW, GRAVEL_HIGH, e), lvl * GRAVEL_STRONG * e)
	layers.append(g)
	var m := Vector2.ZERO
	if not car.crashed:
		var red := float(car.p.redline)
		var x := clampf((float(car.rpm) - (red - LIMITER_BAND)) / LIMITER_BAND, 0.0, 1.0)
		if x > 0.0: m.x = lerpf(LIMITER_MIN, LIMITER_MAX, x * x)   # x^2: eases in, no sudden buzz
	layers.append(m)
	# mix: each layer ducked by the strongest one above it, per motor the max
	var out := Vector2.ZERO
	var above := 0.0
	for n in layers.size():
		var l := layers[n] * maxf(1.0 - DUCK * above, 0.0)
		if n == 5: last_gravel = l
		out = Vector2(maxf(out.x, l.x), maxf(out.y, l.y))
		above = maxf(above, maxf(l.x, l.y))
	out = (out * strength).clamp(Vector2.ZERO, Vector2.ONE)
	weak = out.x; strong = out.y
	return out

## Called once per frame: computes and sends to `pad` (main.gd: PlayerInput.pad(), the first connected one; nothing without
## a pad (-1) or at strength 0).
func update(car: CarModel, dt: float, pad: int) -> void:
	var v := compute(car, dt)
	if strength <= 0.0 or pad < 0:
		stop(); return
	if v.x <= 0.0 and v.y <= 0.0:
		stop(); return
	Input.start_joy_vibration(pad, v.x, v.y, 0.15)
	_active = true

func stop() -> void:
	if not _active: return
	_active = false
	for p in Input.get_connected_joypads(): Input.stop_joy_vibration(p)
