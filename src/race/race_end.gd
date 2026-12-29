## The ends of an open road: what the game does when the player's car is not racing (before the start area,
## past the finish line; only with the race simulation on, `enabled`), plus Reloaded's reset to the start when
## the car leaves the road data at either end (always on).
##
## Game (static reading, not emulated): the player input routine 0x10400 asks 0x5162c for the race status after
## reading the keys. On an open road ([0x5bb80] = 0, 0x5169a): segment < 12 -> 1 (and the car's z is held at
## >= 18 m: the road starts along +z at node 0, so it cannot roll back past node 3), segment > [0x5c164] -> 2
## (finished), else 0. [0x5c164] = blocks × 4 - 181 (0x63959), i.e. TRI nodes - 181: the finish line is 45 blocks
## before the end of the data, so the car never reaches the last node. On a circuit ([0x5bb80] != 0, 0x51678) the
## status comes from the lap counter car +0x50: below 1 -> 1, above the race's laps [0x5c160] -> 2 (finished), else 0.
## Reloaded: the lap counter and the laps are RaceOrder's (`race`, main.gd; race_order.gd), the counter as the highest lap
## reached (a lap that has begun runs through: a reverse over the line takes none off; a Reloaded deviation), so a car
## finishes when that exceeds the laps and status 1 never comes on a circuit; without `race`, or with no laps,
## a circuit never ends (status 0).
## Status != 0 -> 0x10180 takes over the car (state car +0x4fe, set back to 0 while racing):
## - State 2, or the car stands across the road (heading within 1/32 circle of square to the node orientation):
##   brake pedal 250, throttle 0, handbrake off, longitudinal car-frame speed +0x68 = 0, yaw rate -= 1/8; the
##   steering +0x18 follows the lateral speed by 3 units per tick, at most about 25 (into the slide).
## - Else (state 0 -> 1): throttle 0 and the handbrake (+0x3f5: no rear drive, rear brake force 40, 0x40b2b);
##   full lock (30 units) for 6 ticks towards the nearer barrier, then the other way, the side picked once from
##   the offset across the road on the first tick: a handbrake turn until the car stands across the road.
## - Both: tick counter +0x4fa + 1, car-frame speeds +0x60 / +0x68 lose 1/8 (they are the previous tick's values
##   the drive train of the next physics tick uses; the physics recomputes them from the world velocity).
## The brake pedal in the second branch stays as the player's keys left it.
##
## Reloaded: the take-over sets `car.handbrake` (the input the car tick copies into +0x3f5), which overrides the
## player's handbrake key as 0x10180 overrides the key input in the game.
##
## Race simulation (Reloaded option, main.gd set_race: "Configure Race…" / `--race`, default off): `enabled`
## switches the race logic above on. Off, nothing of it runs: no race status, no start-area hold, no take-over.
## The start countdown (race_start.gd, `start`) hangs on the same switch: step() advances its race clock once per
## tick (the countdown's shift key gate is in the input layer, src/input/shift_keys.gd).
##
## Leaving the road (Reloaded, always on, also with the race simulation off): the game itself has no road beyond
## the data (its block loader waits for a key past the end of the data, EXE.md "Draw distance above 28"), and
## Reloaded's virtual road would just extend the plane of the end segment into the void. On an open road the car
## is therefore put back at the start (as with R) after the physics tick in which
## - its origin is more than VOID_MARGIN m past the last node, measured along the road direction of the last
##   segment (the last node has no orientation of its own: 0 in the TRI), or
## - more than VOID_MARGIN m behind node 0, along node 0's direction, or
## - it is more than VOID_DEPTH m below the road plane under it (a guard; the physics keeps it above the road).
## The segment tracking clamps at the ends (segment 0 / nodes − 2), so the first two only apply there.
## Circuits have no ends: nothing happens there. `void_resets` counts the resets; main.gd then does the rest of
## its reset (camera, skid marks, HUD). With an AI opponent racing only the player's car is put back: the opponent,
## the race clock and the HUD's time go on (main.gd `_reset(true)`; a restart with R still restarts both).
class_name RaceEnd
extends RefCounted

const START_SEGMENTS := 12          # status 1 below this segment (0x51702)
const START_MIN_Z := 18.0           # car z held at >= 0x120000 there (0x516a2)
const FINISH_BEFORE_END := 181      # [0x5c164] = blocks × 4 - 0xb5 (0x6396c)
const BRAKE := 250                  # 0x10203
const LOCK := 30.0                  # 0x1e0000
const FLICK_TICKS := 6              # 0x103a1
const STEER_STEP := 3.0             # +0x502 ± 3 units per tick (0x1023b, 0x10255)
const STEER_MAX := 25.0             # 0xffe70000 / 0x190000
const ACROSS_TOL := PI / 16.0       # 0x80000 of 2^24: within 11.25 degrees of square to the road (0x101d3)

const VOID_MARGIN := 2.0            # Reloaded: m past the first / last node before the reset to the start
const VOID_DEPTH := 10.0            # Reloaded: m below the road plane before the reset to the start

var enabled := false                # race simulation (Reloaded option): false = none of the race logic runs
var state := 0                      # car +0x4fe: 0 racing / not yet taken over, 1 handbrake turn, 2 stopping
var ticks := 0                      # car +0x4fa
var offset := 0.0                   # car +0x4f6: offset across the road (m, positive = right) when taken over
var steer_g := 0.0                  # car +0x502 in the game's sense (positive = right)
var _saved := {}                    # the car's input settings while the autopilot drives
var void_resets := 0                # Reloaded: resets to the start after leaving the road (never cleared)
var start: RaceStart = null         # the race clock and the start countdown (race_start.gd), null = none
var race: RaceOrder = null          # the race's standings: the player's lap counter and the laps of a circuit race

## Race status for a car on segment `seg` (0x5162c): 0 racing, 1 before the start area, 2 finished. Open roads by
## the segment; circuits by the car's lap counter `lap` against the race's `laps` (0 = no laps: always 0).
static func status(road: TrackRoad, seg: int, lap := 1, laps := 0) -> int:
	if road == null: return 0
	if road.closed:
		if laps <= 0: return 0
		if lap < 1: return 1
		return 2 if lap > laps else 0
	if seg < START_SEGMENTS: return 1
	if seg > finish_segment(road): return 2
	return 0

## Last segment of the race on an open road ([0x5c164]).
static func finish_segment(road: TrackRoad) -> int:
	return road.count - FINISH_BEFORE_END

## Race status of the player's car: status() with its lap counter and the race's laps (circuits, `race`).
func car_status(car: CarModel) -> int:
	var road := car.track
	if road != null and road.closed and race != null: return status(road, car.segment, race.lap_of(car), race.laps)
	return status(road, car.segment)

func reset(car: CarModel) -> void:
	_release(car)
	state = 0; ticks = 0; offset = 0.0; steer_g = 0.0

## Replaces car.step(dt, throttle, brake, steer, shift): the same fixed ticks, each one either the player's or the
## autopilot's (decided per tick, as the game does in its input routine). `shift` = a shift event (0 none, 1 down, 2 up;
## ShiftKeys makes it from the key level, the countdown included) for the first of the ticks.
func step(car: CarModel, dt: float, throttle: float, brake: float, steer_in: float, shift := 0) -> void:
	car._acc += dt
	while car._acc >= 1.0 / CarModel.TICK:
		car._acc -= 1.0 / CarModel.TICK
		tick_one(car, throttle, brake, steer_in, shift)
		shift = 0

## One fixed tick of step() (main.gd runs the ticks itself when other cars tick in lockstep with the player's).
func tick_one(car: CarModel, throttle: float, brake: float, steer_in: float, shift := 0) -> void:
	tick(car, throttle, brake, steer_in, shift)
	if start != null: start.advance(car)

## The take-over drives the car's coming tick (race status != 0 with the race simulation on: tick()'s own condition).
func takes_over(car: CarModel) -> bool:
	return enabled and car_status(car) != 0

func tick(car: CarModel, throttle: float, brake: float, steer_in: float, shift := 0) -> void:
	var road := car.track
	var st := car_status(car) if enabled else 0
	if st == 1 and not road.closed and car.pos.y < START_MIN_Z: car.pos.y = START_MIN_Z
	if st == 0:
		if state != 0: _release(car)
		state = 0
		car._tick(throttle, brake, steer_in, shift)
	else:
		_autopilot(car, brake)
	if left_road(car):
		reset(car); car.reset(); void_resets += 1

func _take(car: CarModel) -> void:
	if not _saved.is_empty(): return
	_saved = {"steer_input": car.steer_input, "ramp_pedals": car.ramp_pedals}
	car.steer_input = false

func _release(car: CarModel) -> void:
	if _saved.is_empty(): return
	car.steer_input = _saved.steer_input; car.ramp_pedals = _saved.ramp_pedals
	car.handbrake = false
	_saved.clear()

## 0x10180, then the physics tick.
func _autopilot(car: CarModel, player_brake: float) -> void:
	_take(car)
	var road := car.track
	var n := road.node(car.segment)
	var d := absf(wrapf(road.heading[n] - car.heading, -PI, PI))      # 0 ... PI
	var thr := 0.0; var brk := player_brake
	if state == 2 or absf(d - PI / 2.0) < ACROSS_TOL:
		# stop across the road: brake 250, steering follows the lateral speed (game: +0x60 > 0 -> +0x502 - 3)
		if car.v_lat > 0.0:
			if steer_g > -STEER_MAX: steer_g -= STEER_STEP
		elif steer_g < STEER_MAX: steer_g += STEER_STEP
		car.steer = -steer_g
		car.yaw -= car.yaw / 8.0
		car.v_long = 0.0
		car.handbrake = false
		car.ramp_pedals = false; brk = BRAKE / 255.0
		state = 2
	else:
		if state == 0:
			ticks = 0; steer_g = 0.0
			offset = road.lateral(car.segment, car.pos)
		car.ramp_pedals = _saved.ramp_pedals
		car.pedal_pos = 0                                               # +0x3b1 = 0 after the pedal code
		car.handbrake = true
		state = 1
		var dl := absf(road.barrier_l[n] + offset)                      # room to the left barrier
		var dr := absf(offset - road.barrier_r[n])                      # to the right one
		var right_first := dl >= dr                                     # game +30 = right in the first ticks
		var right := right_first if ticks < FLICK_TICKS else not right_first
		steer_g = LOCK if right else -LOCK
		car.steer = -steer_g
	ticks += 1
	car.v_lat -= car.v_lat / 8.0
	car.v_long -= car.v_long / 8.0
	car._tick(thr, brk, 0.0)

## Reloaded: has the car left the road data of an open road (see the top: past an end, or far below the road)?
static func left_road(car: CarModel) -> bool:
	var road := car.track
	if road == null or road.closed or road.count < 3: return false
	if car.height < car.road_height - VOID_DEPTH: return true
	if car.segment >= road.count - 2:
		var last := road.count - 1
		var h := road.heading[last - 1]
		var p := car.pos - Vector2(road.pos[last].x, road.pos[last].z)
		if p.dot(Vector2(sin(h), cos(h))) > VOID_MARGIN: return true
	if car.segment <= 0 and road.along(0, car.pos) < -VOID_MARGIN: return true
	return false
