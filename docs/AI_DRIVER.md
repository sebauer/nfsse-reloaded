# AI driver (stage 1)

Reloaded's own AI driver, not a port of the game's opponents (those are kinematic and slide sideways, see
nfsse-toolkit docs/EXE.md "Opponent AI", not yet in the `toolkit/` submodule; deliberately not ported). Stage 1: one opponent drives the track by itself with
the same physics as the player.

- `ai_driver.gd` (`AiDriver`): the driver. Independent of main.gd's UI, usable headless: input = a `CarModel` on a
  `TrackRoad`, output = the arguments of the car's tick (throttle, brake, steering, shift key), decided per tick.
- `opponent.gd` (`Opponent`): one opponent in main.gd: its own `CarModel` + `AiDriver` + the car's 3D model
  (`CarMesh`: wheels, steering, suspension, brake lights). No headlights, sound, skid marks, HUD or map entry,
  no car-to-car collisions.
- `verify/ai_drive.gd`: the headless check (in `verify/run_all.sh`).

Try it: `godot --path . -- --track=AL1 --opponent=CZR1` (names as `--car`; add `--race` for the countdown: the
opponent starts at race clock 310 like the game's, 0x7d0a7). Without `--opponent` nothing changes.

## Rules

- Only driver inputs while driving: no teleporting, no writes to speed, heading or the steering angle. The car runs
  through `CarModel._tick(throttle, brake, steer_in, shift)` exactly as the player's (`car_model.gd` is unchanged).
- The one exception is the **recovery**: a timed reset onto the road (below).

## Calibration (what the car can do in this physics)

The PBS values do not tell the usable limits directly (the lateral cap `lat_max`, axle limits, the yaw dynamics and
the steering's speed term all interact), so `AiDriver.calibrate(pbs)` measures them with short headless drives of a
scratch car on flat ground, once per car (static cache, about 150 ms):

| table (per speed 6 ... 90 m/s) | how |
|---|---|
| `lat`: usable lateral acceleration v × yaw rate (m/s²) | speed held, steering ramped 0 ... 30 units over 5 s through the same analog path; best value while the body slip angle stays below 6° and the speed above 80 % |
| `brake`: deceleration (m/s²) | full-throttle run to top speed, then analog brake `BRAKE_MAX` (pedal 199) to a stop, binned by speed |
| `gain`: path curvature per radian of effective steering angle | steering angle +0x18 set directly for about 6 m/s² kinematic lateral acceleration, speed held, steady state |
| `vtop` | top speed reached on the flat |

Typical values (all 8 cars within ±15 %): lateral 4 m/s² at 10 m/s (limited by the slip criterion), 14 ... 17.6
from 20 m/s on; braking 8 ... 12 m/s²; gain 0.16 at 10 m/s falling to 0.005 at 60 m/s (the physics understeers
strongly at speed). Units: speeds are the car's `v_long`; positions advance 1.25 × v × dt (0x41241), so the
backward pass divides distances by 1.25, and curvature = yaw rate / v.

## Line

Per node the lane centre: open roads the outer right-hand lane (`verge_r − lane width / 2`, lane width =
`verge_r / lanes_r`), circuits the middle between the verges; averaged over ±6 nodes. From the start the line blends
from the car's grid offset into the lane over 250 m (a lane change by steering). `AiDriver.offset` (m, + = right) is
added on top for later stages (lane changes, overtaking); it is not yet part of the speed profile.

## Speed profile

1. Curve limit per node: the highest v with `strength × lat(v) ≥ |curvature| × v²` (curvature of the line averaged
   over ±2 nodes).
2. Open roads: 0 from 25 nodes past the finish line (`RaceEnd.finish_segment`): the opponent stops there and stays.
3. Backward pass: `v_i² ≤ v_(i+1)² + 2 a ds / 1.25` with `a = strength × brake(v) − g sin(downhill slope)`.
4. Crests: at every node where the slope falls, the flight is simulated like `CarModel._vertical` (vy from the road
   slope, 1.5 g, flight above 0.25 m, the bounce after more than 20 ticks). A flight of 4+ ticks is unsafe if the line
   leaves the straight flight path by more than 1.5 m or the landing is faster than the profile there. The crest
   speed is capped just below the slowest unsafe speed (the flight is not monotonic in the speed). Flights that stay
   are marked: no braking there in the backward pass (and the downhill pitch speeds the car up). Two rounds, then the
   backward pass again. This costs 0.2 ... 0.7 s per track and car (cached; done when the track or opponent loads).

`strength` (default 0.85, 0.3 ... 1) scales both lateral and braking limits. No UI yet (`Opponent.strength`).

## Control

- Pedals: target = the lowest profile speed within a reaction distance (0.45 s + 4 m); proportional analog throttle
  (at most 0.999: 1.0 would take the keyboard ramp; 0.96 while steering in 1st gear, no launch wheelspin) or analog
  brake (at most 0.78 = pedal 199: above 200 the game halves the steering, 0x40e05). With ABS the analog brake is set
  at once, without it ramps (both as the player's).
- Steering: pure pursuit to the line point 5 m + 0.75 s of travel ahead (8 ... 55 m); curvature → effective angle with the calibrated
  gain, plus a slow integral correction from the measured path curvature; → steering angle by inverting 0x40e05
  (× 1.5 below 12 m/s, the speed term with the game's 32-bit wrap); → analog stick position by inverting
  `CarModel.analog_target` with the Enhanced fine table (`analog_fine`), sent through the joystick path
  (`steer_analog`), which ramps the angle as for a player's stick. In the air the steering holds the road's curve.
- Gearbox: the automatic. The driver presses "up" once (N → D) when it may start.

## Recovery

`AiDriver.recover()` puts the car back on the line two nodes past the furthest point reached, along the road, in D,
standing, when: no 2 m of progress for 4 s (not while holding or after the finish), the crash mode lasts 8 s,
it points more than 100° off the road for 2.5 s, or it leaves the road data (`RaceEnd.left_road`). This is the only
direct write to the car's position. Knocked-over props stay knocked over.

## Measured (headless, `verify/ai_drive.gd`, strength 0.85, 2026-12-06)

Viper: AL1 start to the stop past the finish 179.4 s (0 wall ticks, 164 air ticks), TR1 one lap from a standing start
51.0 s (0 wall ticks). All 8 cars on all 16 tracks (128 runs): every run completes, 34 wall ticks in total (at most 3
per run, mostly AL3, CL2, CL3, CY3, TR7), no recovery. Strength 0.6 / 1.0: AL1 193.6 / 174.1 s, TR1 56.1 / 49.0 s,
0 wall ticks.

## Known limits

- The steering's speed term wraps in 32 bits (0x40e05, `fix_steer_overflow` off as for the player): some effective
  angles are unreachable at speed; the driver dithers between the two ends, which can make the drawn front wheels
  twitch.
- Flights are predicted from the node data only; on steep, kinked downhills (TR7 nodes 595 ... 605) the car still
  flies further than predicted and lands off the line (one wall tick there).
- Low-speed lateral limits are underestimated (slip criterion), so hairpins are taken slowly.
- No car-to-car interaction: the opponent drives through the player (the start blend crosses the player's lane).
- The opponent's model ignores the tunnel look (`set_daylight`) and live changes of the car material settings.
