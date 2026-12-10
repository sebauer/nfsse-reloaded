class_name Rumble
extends RefCounted
## Gamepad rumble (Reloaded only, not in NFS SE): from the player's car state a strength for the pad's two motors
## (strong = low frequency, weak = high frequency), re-issued every frame with Input.start_joy_vibration.
##   collision: a roadside object hit (CarModel.prop_hits), a hard wall hit (CarModel.wall_hit_peak, m/s into the wall) or a car-to-car impulse (CarCollision event j)
##              gives a kick on the strong motor that decays over KICK_TIME
##   gravel:    a wheel on a shoulder with the gravel flag (CarModel.surface / _surface().spin): steady rattle on the weak
##              motor, growing with the speed
##   limiter:   the last LIMITER_BAND rpm below the redline: a soft vibration on the weak motor, easing in with the rpm
## All strengths are constants here; docs/SETUP.md "Gamepad rumble".

const KICK_WALL_V := 15.0        # m/s into a wall for a full kick
const KICK_PROP_V := 25.0        # m/s into a roadside object for a full (0.8) thump
const KICK_CAR_J := 6.0          # car-to-car impulse for a full kick (CarCollision CRASH_IMPULSE is the crash limit)
const KICK_MIN := 0.35           # a kick starts at least this strong (a light hit is still felt)
const KICK_TIME := 0.35          # s, decay of a kick (linear)
const GRAVEL_MIN := 0.15         # weak motor on gravel at a standstill-ish speed ...
const GRAVEL_MAX := 0.55         # ... and at GRAVEL_V_FULL
const GRAVEL_V_FULL := 35.0      # m/s
const LIMITER_BAND := 300.0      # rpm below the redline where the vibration starts (late: only just before the cut)
const LIMITER_MIN := 0.05
const LIMITER_MAX := 0.30

var enabled := true
var kick := 0.0                  # current kick strength (strong motor), 0 ... 1
var weak := 0.0                  # last output
var strong := 0.0
var _active := false             # a vibration has been started and not yet stopped

## A kick from outside (wall or car hit): strength 0 ... 1, the stronger one wins.
func hit(strength: float) -> void:
	kick = maxf(kick, lerpf(KICK_MIN, 1.0, clampf(strength, 0.0, 1.0)))

func hit_wall(v: float) -> void:
	if v > 0.0: hit(v / KICK_WALL_V)

## A roadside object (sign, lamp ...) at v m/s: a softer thump than a wall.
func hit_prop(v: float) -> void:
	if v > 2.0: hit(minf(v / KICK_PROP_V, 1.0) * 0.8)

func hit_cars(j: float) -> void:
	if j > 0.0: hit(j / KICK_CAR_J)

## Strengths (weak, strong) for the car's state; dt = frame time (decays the kick).
func compute(car: CarModel, dt: float) -> Vector2:
	var s := kick
	kick = maxf(kick - dt / KICK_TIME, 0.0)
	var w := 0.0
	if car.surface != 0 and car._surface().get("spin", false):
		w = lerpf(GRAVEL_MIN, GRAVEL_MAX, clampf(absf(car.v_long) / GRAVEL_V_FULL, 0.0, 1.0)) if absf(car.v_long) > 1.0 else 0.0
	var red := float(car.p.redline)
	var x := clampf((float(car.rpm) - (red - LIMITER_BAND)) / LIMITER_BAND, 0.0, 1.0)
	if x > 0.0: w = maxf(w, lerpf(LIMITER_MIN, LIMITER_MAX, x * x))   # x^2: eases in, no sudden buzz
	if car.crashed: w = 0.0
	weak = w; strong = s
	return Vector2(w, s)

## Called once per frame: computes and sends to the first pad (nothing without a pad or with the option off).
func update(car: CarModel, dt: float) -> void:
	var v := compute(car, dt)
	var pads := Input.get_connected_joypads()
	if not enabled or pads.is_empty():
		stop(); return
	if v.x <= 0.0 and v.y <= 0.0:
		stop(); return
	Input.start_joy_vibration(pads[0], v.x, v.y, 0.15)
	_active = true

func stop() -> void:
	if not _active: return
	_active = false
	for p in Input.get_connected_joypads(): Input.stop_joy_vibration(p)
