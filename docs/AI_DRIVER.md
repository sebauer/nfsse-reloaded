# AI driver (stage 2)

Reloaded's own AI driver, not a port of the game's opponents (those are kinematic and slide sideways, see
nfsse-toolkit docs/EXE.md "Opponent AI", not yet in the `toolkit/` submodule; deliberately not ported). Stage 1: one opponent drives the track by itself with
the same physics as the player. Stage 2: a racing line over the full road width and a driver that holds the profile
through the corners.

- `ai_driver.gd` (`AiDriver`): the driver. Independent of main.gd's UI, usable headless: input = a `CarModel` on a
  `TrackRoad`, output = the arguments of the car's tick (throttle, brake, steering, shift event), decided per tick.
- `opponent.gd` (`Opponent`): an opponent in main.gd (`main.opponents`: one for a duel, up to 7 for a single race;
  see "Full field"): its own `CarModel` + `AiDriver` + the car's 3D model
  (`CarMesh`: wheels, steering, suspension, brake lights), its skid marks (`SkidMarks`, as the player's) and its engine,
  wind, tyre, crash and horn sounds in 3D (`car_sound.gd` as an opponent, docs/PORT_STATUS.md "Sound", docs/SOUND.md).
- `car_collision.gd` (`CarCollision`): car-to-car collisions of every pair of cars, opponents and player alike
  (docs/PORT_STATUS.md "Car-to-car collisions"); main.gd ticks all cars in lockstep for it.
- `ai_tactics.gd` (`AiTactics`, `AiDriver.rc`): the other cars: following, the right of way, passing, the horn
  (docs/AI_RACECRAFT_DESIGN.md). Idle while its car list is empty (driving alone is unchanged).
- `verify/ai_drive.gd`: the headless check (in `verify/run_all.sh`; `--all` the 128 runs, `--behind` with the rubber
  band's behind boost forced on); `verify/rubber_band.gd`: the rubber band's;
  `verify/ai_start.gd`: the start grid and the start with the countdown; `verify/ai_line.gd`: the lazy line from the
  grid (see "Lazy line"); `verify/ai_tactics.gd`: the tactics with scripted and real cars; `verify/ai_gravel.gd`: the gravel
  exit (see "Gravel exit"); `verify/full_field.gd`: the full field (see "Full field").

Try it: `godot --path . -- --track=AL1 --opponent=CZR1` (names as `--car`; add `--race` for the countdown: the
opponent starts at race clock 310 like the game's, 0x7d0a7). Without `--opponent` nothing changes.

## Rules

- Only the driver's control quantities while driving: no teleporting, no writes to position, speed or heading, with
  one exception: the recovery (below, "Recovery": off the road data as the player, or stuck as the last resort) places
  the car back on the road. A crash ends as the player's does (CarModel's crash mode); a spin never resets it (it
  turns round by itself, "Spin and turn-around").
- The driver is decoupled from every player input path (keys and their ramps, the gamepad's direct analog input, the
  stick table `analog_target`, the shift keys). It uses CarModel's **driver interface** (Reloaded's own, for a
  non-human driver):

  | call / field | sets |
  |---|---|
  | `drive_tick(steer_units, throttle_pedal, brake_pedal, hand := false)` | one tick with these quantities (= `control()` + `_tick`) |
  | `control(...)`, fields `driver`, `ctl_steer`, `ctl_throttle`, `ctl_brake`, `ctl_handbrake` | `driver` on: `_tick` ignores its input arguments and sets the steering angle +0x18 = `ctl_steer` (units of 1/256 circle, + = left, clamped ±30), throttle pedal +0x3b1 and brake pedal +0x3b9 (0 ... 255) and the handbrake +0x3f5 as they are; no shift key |
  | `set_selector(sel)` | the automatic's selector (1 = R, 2 = N, 3 = D) directly, through the same state changes as the selector moving there (N → D: first gear, clutch open for shift_ticks + 1) |

  Everything downstream (the 0x40e05 speed term with its 32-bit wrap, the halving above brake pedal 200, gearbox,
  aids, physics) is exactly the player's.
- The one exception is the **recovery**: a timed reset onto the road (below).

## Calibration (what the car can do in this physics)

The PBS values do not tell the usable limits directly (the lateral cap `lat_max`, axle limits, the yaw dynamics and
the steering's speed term all interact), so `AiDriver.calibrate(pbs)` measures them with short headless drives of a
scratch car on flat ground, once per car (static cache, about 150 ms):

| table (per speed 6 ... 90 m/s) | how |
|---|---|
| `lat`: usable lateral acceleration v × yaw rate (m/s²) | speed held, steering angle ramped 0 ... 30 units over 5 s; best value while the body slip angle stays below 6° and the speed above 80 % |
| `brake`: deceleration (m/s²) | full-throttle run to top speed, then brake pedal `BRAKE_MAX` (200) to a stop, binned by speed |
| `gain`: path curvature per radian of effective steering angle | steering angle +0x18 set directly for about 6 m/s² kinematic lateral acceleration but at least 0.04 rad (1.6 units), speed held, steady state |
| `vtop` | top speed reached on the flat |
| `gain_lo` (one value) | the gain test at walking pace (`GAIN_LO_V` 2 m/s): about 1 / (2 × wheelbase) in this physics (Diablo 0.186, Viper 0.202) |
| `gain_g` (since 2026-12-07) | the gain test with `CarModel.grip_scale` at the grip factors `GAIN_GRIPS` 0.5 / 1 / 2 / 4: at speed the gain is limited by the axle limits and grows about in proportion to them (Diablo at 78 m/s: 0.0048 / 0.0115 / 0.022 / 0.038) |
| `eff_lat`, `eff_peak` (since 2026-12-07) | the effective front axle angle at the best lateral acceleration of the `lat` test, per speed; `eff_peak` = its median from 20 m/s on (13 ... 17 units) |

A lateral value above `LAT_SPIKE` 1.05 × its larger neighbour (from 20 m/s on) is cut to that: the ramp test now and
then catches a transient (911 at 65 m/s: 23.6 m/s² between 16.4 and 16.7; its profile took AL3 1430 ... 1460 3 m/s too
fast and the car slid 7 m wide). Only the 911's table changed (65 m/s: 17.5).

Typical values (all 8 cars within ±15 %): lateral 4 m/s² at 10 m/s (limited by the slip criterion), 14 ... 17.6
from 20 m/s on; braking 8 ... 12 m/s²; gain 0.17 at 10 m/s falling to 0.027 at 50 m/s and 0.018 at 60 m/s.
Stage 1 measured the gain at the tiny angle 6 × wheelbase / v² (0.24 units at 50 m/s), where the physics has
almost a dead zone: 0.011 at 50 m/s, 0.006 at 60 m/s, 2 ... 3 × too low for real corners (Viper, 50 m/s: 0.025 at
1 ... 8 units). The driver then steered 2 ... 3 × too much and cut 2 ... 3 m inside its line. Units: speeds are the car's `v_long`; positions advance 1.25 × v × dt (0x41241), so the
backward pass divides distances by 1.25, and curvature = yaw rate / v.

## Line

A racing line over the usable road width, both directions (no traffic yet). Usable range per node (`lat_lo`,
`lat_hi`, car centre): the verges less `LINE_MARGIN` 1.3 m (half a car width + 0.3; the game puts the car on the
shoulder when its centre passes the verge). `keep_lane` narrows it to the right-hand lane of open roads (for later
stages: traffic forces the car back into its lane). `AiDriver.offset` (m, + = right) is added on top for later stages
(overtaking); it is not part of the profile, and a change of it merges like a rejoin (see "Rejoin").

`_relax`: minimum curvature within the range: minimises Σ w |P(j-1) − 2 P(j) + P(j+1)|² over the line points
P = node + right × offset, by Gauss-Seidel sweeps (over-relaxed 1.6, clamped to the range), multi-level (every 32nd,
16th ... node moves, the ones between interpolated; the coarse range is the narrowest within the gap). Circuits wrap,
open roads have free ends. Width changes come in through the range. Flights: after the first profile the line is
relaxed again with weight 40 on the nodes the car flies over at the profile speed and 4 nodes after the landing
(straight there), only within 30 nodes of them, and the crests whose flights touch a part that moved are checked
again (all 128 runs: 0 wall ticks with it, 4 without).

The line never changes for the start: the car merges onto it from its grid place through the rejoin (see "Rejoin").
Until 2026-12-07 the line itself blended from the grid offset into the racing line over 250 m; its first node kinked
the line's direction (the node before the blend kept the racing line), so the pursuit saw up to 0.34 rad of heading
error at a standstill and turned the wheel to 10 ... 13 units during the countdown (see "Start").

Cost (cached per track, car, strength, keep_lane; built when the track or the opponent loads): 0.1 s (TR1) ... 1.4 s
(AL1), stage 1 0.1 ... 0.7 s. Relaxation about 170 ms on AL1, the rest is the crest check (twice, the second time
partly). `build_ms` holds it; `verify/ai_drive.gd` prints it.

## Speed profile

1. Curve limit per node: the highest v with `strength × (lat(v) + c × v) ≥ |curvature| × v²` (curvature of the line
   averaged over ±2 nodes). `c` (`grip_c`) is the road's grip change of `CarModel._track_bonus` (0x4071c) per m/s:
   vertical curvature × 4 over 5 nodes (slope with single-node glitches taken out: TR4 node 436 has slope −0.35
   between 0.07s), gains (dips, banks: |roll| / 64) half; of a loss over a crest the first `CREST_LOSS_FREE` 0.05 per
   m/s are ignored, the rest counts (`CREST_LOSS_SHARE` 1.0). See "Crest corners" below.
2. Open roads: the profile ends at the finish line (`RaceEnd.finish_segment`): every node past it gets the top speed
   and no crest check, so nothing beyond the line (no stop, no curve, crest or flight cap) slows the car before it;
   the limits of the nodes before the line apply as usual (a flight that lands past the line still has to stay on
   the line). Until 2026-12-07 the profile stopped 25 nodes (150 m) past the line, and the backward pass from about
   70 m/s needs more than that: the Viper braked from 63 to 35 m/s over the last 300 m of AL1. See "Finish".
3. Backward pass: `v_i² ≤ v_(i+1)² + 2 a ds / 1.25` with `a = strength × brake(v) × √(1 − u²) − g sin(downhill
   slope)`, u = the curve's lateral acceleration / the lateral limit (the tyres share their grip).
4. Crests: at every node where the slope falls, the flight is simulated like `CarModel._vertical` (vy from the road
   slope, 1.5 g, flight above 0.25 m, the bounce after more than 20 ticks). A flight of 4+ ticks is unsafe if the line
   leaves the straight flight path by more than 1.5 m or the landing is faster than the profile there. The crest
   speed is capped just below the slowest unsafe speed (the flight is not monotonic in the speed). Flights that stay
   are marked: no braking there in the backward pass (and the downhill pitch speeds the car up). Two rounds, then the
   backward pass again. Speeds below a bound from the slope range of the next 16 nodes are skipped (no take-off
   possible there; identical results on all tracks).

`strength` (default `AiDriver.STRENGTH_DEFAULT` 0.92 since 2026-12-11 (the owner, with the full field); 0.95 from 2026-12-08 (evening), the owner's tuning with the rubber band below (0.93 and briefly 0.92 earlier that day); 0.95 from 2026-12-07; briefly 0.98, was 0.88, 0.85; 0.3 ... 1) scales lateral and
braking limits (`Opponent.strength`: race setup, `--strength=`, the game panel's live slider, section "Opponent /
rubber band"). 0.98 (not the default: 0.95 leaves margin) is the highest value with 0 wall ticks and 0 recoveries in all 128 runs (8 cars × 16 tracks,
`verify/ai_drive.gd --all`) both plain and with the rubber band's behind boost (`--all --behind`: a scripted player
always 300 m ahead, k = +1, grip × 1.12 with its profile, power × 1.12 on straights; measured with the knobs of
2026-12-07, the grip default is 0.13 since 2026-12-08). Before / after the stability fixes
of 2026-12-07 (rejoin captures, understeer, steering gain with the grip, course, front peak angle, see "Control",
"Understeer", "Rejoin"):

| strength | 0.88 | 0.90 | 0.92 | 0.95 | 0.96 | 0.97 | 0.98 | 0.99 | 1.0 |
|---|---|---|---|---|---|---|---|---|---|
| before: time, wall ticks | 17622 s, 0 | 17534 s, 3 | 17444 s, 2 | 17321 s, 6 | | | | | 17149 s, 29 |
| after: time, wall ticks | 17640 s, 0 | 17552 s, 0 | 17461 s, 0 | 17339 s, 0 | 17299 s, 0 | 17261 s, 0 | 17226 s, 0 | 17191 s, 0 | 17160 s, 0 |
| after, max error to the reference (m) | 3.6 | 4.0 | 2.9 | 4.9 | 3.4 | 3.4 | 3.7 | 3.1 | 3.5 |
| behind boost before (grip 0.12): time, wall ticks | 17128 s, 3 | | | 16846 s, 11 | | | | | 16679 s, 29 |
| behind boost after: time, wall ticks | 16912 s, 0 | 16831 s, 0 | 16748 s, 0 | 16637 s, 0 | 16599 s, 0 | 16567 s, 0 | 16534 s, 0 | 16500 s, 1 | 16471 s, 1 |
| behind boost after, max error (m) | 4.2 | 5.7 | 4.5 | 4.9 | 4.4 | 4.4 | 4.4 | 4.4 | 4.4 |

No recovery anywhere; steering reversals at most 98 per run after (117 ... 141 before; `REVERSALS_MAX` 150). The
plain runs cost about 0.1 % time (the understeer response lifts where the car used to slide). The only walls left:
CL2 Supra with the behind boost at 0.99 / 1.0 (1 tick each). "Max error" is the largest distance from the reference
before the finish line (`ai_drive.gd` prints it per run and the worst of `--all`): AL1 crest at node 1063 (the car flies
7 ticks over a right-hander and lands 3.5 m out), TR4 / TR5 banked corners. The "before" errors are not comparable
(the old `REJOIN_FAR` capture reset the reference whenever the car was 3 m off).

The walls before, and what fixed them:
- TR4 Diablo / F512TR, banked left-hander nodes 300 ... 335 at 76 m/s: the bank's grip bonus (`CarModel._track_bonus`,
  |roll| × v / 64: the axle limits 12 → 42) makes the car turn 3 ... 5 × more per steering angle than the flat-ground
  gain; the trim saturated at `TRIM_MAX` (0.3 rad) taking steering away, the car ran 2.7 ... 4 m inside the line and
  the `REJOIN_FAR` captures followed it to the inner wall. Now the gain follows the grip (`gain_g`, "Control") and the
  trim may take away up to `TRIM_LESS` 0.6: max line error there 4.6 → 1.2 m (Diablo 0.95), 6.8 → 1.6 m (1.0).
- AL3 / CL3 Supra, AL3 911, tight corners at the limit: the front axle slid (`front_flags` 4) at full throttle, the
  steering went to the lock, the car ran 2 ... 3 m wide and was captured there, then further out to the wall. Now the
  understeer response lifts / brakes lightly and the steering stops at the front's peak angle; the 911's lateral
  spike is cut. Max line error AL3 Supra 8.5 → 2.6 m, CL3 Supra 4.2 → 2.7 m, AL3 911 9.7 → 2.9 m (0.95; at 1.0: 10.8 →
  3.0, 6.7 → 2.9, 9.9 → 3.0).

## Control

- Pedals: target `vt` = the profile 0.2 s of travel + 2 m ahead (the profile already brakes in time; stage 1 took
  the lowest profile within 0.45 s + 4 m, which kept the car 2 ... 3 m/s under it all through every braking zone).
  Where the profile decelerates (more than 1.2 m/s²) or the car is more than 1 m/s too fast: brake pedal =
  BRAKE_MAX × (profile deceleration − 1) / calibrated deceleration − 0.4 × (vt − v), continuous into throttle when the
  car is slower (dead band, no flicker). Else throttle = a learned holding pedal (integral, 0.3 ... 1) + 0.3 ×
  (vt − v), or a lift just above the target. Stage 1 had no holding part: 0.4 at zero error, while holding a speed
  takes 0.6 ... 0.9 (measured on the flat, by gear), so the car sank under its target in every corner. Brake at most
  pedal 200 (physics: above 200 the game halves the steering, 0x40e05), at most 0.3 while the front axle slides
  (front_flags 4), and at most BRAKE_MAX × √(1 − u²), u = the lateral acceleration the steering asks for / the
  calibrated limit (friction circle, as in the backward pass; with the brake applied at once instead of ramped, a
  Viper braking on the landing of a hop on AL3 slid into the wall without it). The throttle has a friction circle too
  (since 2026-12-08, see "Throttle in corners"). Throttle up to pedal 255 (245 while steering more than 3 units in 1st gear: no launch wheelspin in slow corners; not during the start's launch, see "Start"). The pedal values
  (0 ... 1 in the controller) are set as pedals 0 ... 255 directly: no ramps (stage 2 went through the analog input
  path, whose throttle ramp made 1.0 unusable: 0.999 at most).
- Steering: the reference is the line + `offset` + the rejoin shift (see "Rejoin"). Curvature = the reference's
  curvature 0.15 s ahead (feed-forward) + pure pursuit of the error to it:
  2 (e − L sin ψ) / L² (e = distance right of the line, ψ = heading left of it, L = 5 m + 0.5 s of travel, 8 ... 55 m,
  `look_at(v)`, which the tactics also use for how fast the error to the reference decays, design 14.17;
  the line's direction at the car is interpolated between the tangents of the two nodes, see "Steering reversals"),
  less the bank's roll pull (`CarModel._roll_pull`, 0x41565: on banked roads the heading turns by itself); → effective
  angle with the calibrated gain, plus a correction integrated from the measured yaw rate (0.05 per tick, up to
  `TRIM_MAX` 0.3 rad where it adds steering, `TRIM_LESS` 0.6 where it takes steering away); → at most `EFF_CAP_K` 1.3 ×
  the front's peak angle `eff_peak` from 20 m/s on (blended in from 15; below: the lock); → steering angle by
  inverting 0x40e05 (× 1.5 below
  12 m/s, × 2 above brake pedal 200, the speed term with the game's 32-bit wrap, all with the speed and brake pedal
  the coming tick uses), set directly (`drive_tick`). Since 2026-12-07 (stability at higher strength):
  - the heading error ψ is the car's course (its velocity's direction) against the line above `COURSE_V` 5 m/s, its
    heading below: a car sliding outward with the nose in looked as if it pointed back to the line (AL3 911);
  - the gain is the calibrated one for the grip the tyres have now (`gain_g`, interpolated in log grip): grip factor =
    `CarModel.grip_scale` × the front axle's limit over that limit without the road's grip bonus (banks and dips more,
    crests less), filtered with `GRIP_F_RATE` 0.05 per tick (unfiltered it flipped the steering: reversals 120 → 190);
  - the front's peak angle cap: more lock than about the angle of the calibrated lateral limit only makes the front
    slide (AL3 911 at 60 m/s went to the lock 30 and turned less than at 15 units); the trim does not wind up there. Where the wanted angle falls in a gap of the wrap, the side the
  steering is on now is kept (0.02 units off the edge). In the air the steering holds the road's curve. During the
  countdown (`hold`) only the reference's own curvature, no pursuit (the wheel stands where the road's curve puts it).
  Below `LOW_V` 3 m/s geometric (see "Low-speed steering").
- Gearbox: the automatic. `set_selector(3)` (N → D) once the car may start (after revving, see "Start").

## Understeer (2026-12-07)

`_understeer()`, per tick on the ground above 8 m/s, gives 0 ... 1; `us_level` follows it at once upwards and decays by
`US_DECAY` 0.9 per tick (about 0.3 s). Response: throttle × (1 − level), brake pedal at least `US_BRAKE` 0.2 × level
(pedal 51; the load moves to the front axle, 0x40f80, and the speed comes down), after the friction circle cap (which
leaves no brake at the limit). Not past the finish line, not during the countdown. Triggers:
- the car turns less than `US_RATIO` 0.8 of the wanted yaw curvature (yaw rate / v against the steering's target,
  above `US_K_MIN` 0.002 1/m), full at 0.5 (`US_RANGE` 0.3), while the steering is at its limit: front axle sliding
  (`front_flags` 4), the steering within 3 units of the lock (`US_LOCK` 27), the front's peak angle cap, or the trim
  at `TRIM_MAX` adding steering;
- in a corner of the line (|curvature| > `US_K_MIN`) the car is more than `US_ERR` 1 m outside the reference, still
  moving out and turning in less than wanted; full 1.5 m further out (`US_ERR_RANGE`).
- Never while the car turns more than `US_OVER` 1.3 × the wanted curvature (the tail coming round, e.g. the 911 after a
  lift): the level drops to 0 at once.
The speed profile is unchanged: the response costs only where the car would slide (128 runs at 0.88: 17622 → 17640 s).

Since 2026-12-08 the yaw-ratio rule acts only where the understeer is a real danger (the owner: correct it only when it
puts the car near the track limit / gravel). `_us_danger()` weights it 0 ... 1:
- predicted outward drift over `US_T` 1 s: 0.5 × (kyaw − kact) × v² × T² (the curvature shortfall, towards the
  outside of the wanted turn) + the car's outward course against the reference, −side × v × sin ψ × T;
- room: from the car's centre to the outside verge, the narrowest over the nodes of that travel (v × T / 6 m + 1),
  less `US_HALF_W` 0.95 m (half a car width);
- spare = room − max(drift, 0): full response below `US_SPARE_FULL` 0.3 m, none above `US_SPARE_NONE` 1.5 m, linear
  between.
The error rule (`US_ERR`) is not weighted: it measures a real deviation (more than 1 m outside the reference and still
moving out), and weighting it with the same danger doubled the shoulder ticks of the 128 runs (16 → 32, see "Crest
corners"). The oversteer exit is unchanged. Ungated, the yaw-ratio rule fired with plenty of room: on AL2 the ANSX had
161 rule ticks, 152 of them with danger < 1 (most 0). The 128 runs with the crest change below: ungated 17308.2 s and
71 shoulder ticks, gated 17303.1 s and 16.

## Crest corners (2026-12-08)

AL1 nodes 650 ... 668: a left-hander over a crest. The profile counted the crest's grip loss fully (`grip_c` −0.048 per
m/s, the game's slope step of 2 units) on top of the strength margin and capped node 662 at 46 m/s: the ZR1 braked
from 48.4 to 45.6 m/s (pedal 34) for nothing; with the loss left out it drives through at full throttle 0.39 m from
the verge (no shoulder, no wall). A share of the loss alone did not work:
- share 0: 0 wall ticks, 0 recoveries in the 128 runs, but the loss is real at sharper crests: TR7 node 952 ... 958
  (`grip_c` −0.47, a take-off) went 42 instead of 34 m/s, the 911 landed in the next corner (node 976) and spun to
  5 m/s; TR3 node 765 ... 776 (−0.11) 4 ... 6 m outside the reference; shoulder ticks 19 → 35, max error to the
  reference 4.1 → 8.0 m;
- share 0.5: still braking at AL1 (ZR1 pedal 10, Diablo 32) and the same TR7 / TR3 errors.
So the first `CREST_LOSS_FREE` 0.05 per m/s of a crest's loss are ignored (the strength margin and the tyres absorb a
slope step of 2 units; AL1 650 ... 668 is exactly that) and the rest counts fully (`CREST_LOSS_SHARE` 1.0). The rubber
band's profiles (`_build_alt`) go through the same `v_for_curv` / `grip_c`, so they get it too.

AL1 nodes 640 → 690, solo, default strength 0.93:

| car | before: time, exit, verge margin, brake | after |
|---|---|---|
| ZR1 | 4.97 s, 50.0 m/s, 0.06 m, 34 | 4.77 s, 51.9 m/s, 0.33 m, 0 |
| Viper | 4.70 s, 52.2 m/s, 0.30 m, 38 | 4.53 s, 54.3 m/s, 0.36 m, 0 |
| Diablo | 4.83 s, 51.7 m/s, 0.32 m, 61 | 4.57 s, 54.6 m/s, 0.37 m, 0 |

(verge margin: the car's side to the nearer verge, m; the cars also arrive 1 ... 1.7 m/s faster, the profile before the
corner is higher.) `verify/ai_drive.gd` checks it (crest corner check: ZR1, brake pedal ≤ 10, no shoulder, no wall).

128 runs (`ai_drive.gd --all`, 0.93), before → after (crest dead band + understeer gating): 17430.8 → 17303.1 s
(−0.7 %), wall ticks 0 → 0, recoveries 0 → 0, shoulder ticks 19 → 16, steering reversals max 96 → 103 (mean 56 → 57),
max error to the reference 4.14 → 5.32 m (TR5 F512TR). Run-in (reported only): CL2 911 loses 0.5 m/s without braking
in the last 300 m (65.4 → 64.9, was 63.3 → 63.3).

## Throttle in corners (2026-12-08)

AL2 nodes 349 ... 365, a left-hander whose apex lies on a crest (the road's grip bonus, `CarModel._track_bonus` 0x4071c,
swings from +4.4 m/s² in the dip before it to −5.7 at node 349: slope steps of 3 → −6 units): every car ran 1.9 ... 3.5 m
wide of its line (Viper 3.0 m at node 359, Supra 3.5 m; the reference itself was the line there: no lazy side, no
rejoin, no clamp). Per-tick trace, Viper: the car came off the brake at node 349 (1.8 m/s under the profile after the
braking zone) and went to full throttle. The throttle's weight transfer (0x40f80: transfer = weight_transfer /
wheelbase × the longitudinal force) took the front axle's limit from 13.5 to 6.4 m/s² in two ticks, the crest took its
share on top; the front slid (`front_flags` 4) from node 352, the steering went to 19.5 units with the trim winding up,
the understeer response braked, and the car drifted out and lost 9 m/s against the profile. Not the steering's lead
or the line: the line lies on the inner edge from 346 to 358 with the road's own curvature (0.0093 1/m), no kink.

Fix: a friction circle for the throttle, like the brake's. The calibrated lateral limit was measured holding the speed,
so where the steering asks for more than `THR_U0` 0.95 of the lateral grip there now the throttle comes down, to a
lift (pedal 0) at `THR_U1` 1.1: u = |wanted yaw curvature| × v² / (calibrated limit × `grip_scale` + the road's grip
bonus at the car's node and the next, the lower, `_bonus_ahead`: the physics applies the previous tick's bonus, one
tick late for a crest's step). From `EFF_CAP_V0` 15 m/s on, blended in up to 20 (below, the calibrated limit is a slip
criterion, not the grip: hairpins). Not during the launch, not past the finish line. The lift is a real one: the load
moves to the front axle; a floor at the holding pedal (`thr_hold`) changed nothing at AL2 (3.0 m).

| AL2 nodes 355 ... 365, max distance from the line (m) | ZR1 | Viper | Diablo | F512TR | Supra | 911 | NSX | RX-7 |
|---|---|---|---|---|---|---|---|---|
| before | 2.35 | 2.98 | 2.36 | 2.14 | 3.47 | 2.35 | 2.04 | 1.90 |
| after | 0.80 | 0.99 | 0.92 | 0.82 | 0.91 | 1.00 | 0.76 | 0.73 |

All cars reach node 365 as fast as before (±0.1 s). 128 runs (`ai_drive.gd --all`, 0.93), before → after: 17303.2 →
17364.8 s (+0.36 %), wall ticks 0 → 0, recoveries 0 → 0, shoulder ticks 16 → 5, steering reversals max 103 → 105
(mean 57 → 56), mean distance from the line 0.890 → 0.867 m (mean of the runs), to the reference 0.241 → 0.219 m, max
error to the reference 5.32 m (TR5 F512TR) → 4.06 m (CL3 Viper). The time goes where cars used to accelerate at the
limit (AL3 +11 s over the 8 cars, CL2 +6, CY3 +6; AL2 +5). `ai_drive.gd`: Viper AL1 161.4 → 161.7 s, TR1 47.3 → 47.3 s.
Check: `verify/ai_drive.gd` crest apex check (default / `--check`): Viper and Supra through AL2 355 ... 365 within
`APEX_LINE_MAX` 1.4 m of the line, no shoulder, no wall.

Tried:
- the crest's whole grip loss in the profile (`CREST_LOSS_FREE` 0): AL2 1.2 ... 1.8 m, but it is what AL1 650 ... 668
  needs ("Crest corners"); the worst node of the curve's ±2 nodes as the profile's loss, with the throttle rule: AL2
  0.7 ... 1.3 m (floor 0.3), 128 runs +186 s and 41 shoulder ticks (floor 0);
- the lift from the line's curvature only (feed-forward, without the pursuit's correction): AL2 still 1.0 ... 1.9 m;
- `THR_U0` / `THR_U1` 1.0 / 1.2 or 1.05 / 1.25: 17336 / 17321 s, but 64 / 40 shoulder ticks; a floor of 0.3: AL2 up
  to 1.4 m, 31 shoulder ticks; without the speed gate the hairpins (AL3 node 622 at 6 m/s) lifted too.

AL1 node 1419 (an apparent understeer seen in a lap against another car): alone the cars are 1.3 ... 1.9 m outside the line
there too (RX-7 0.8 m), but in the air: the Viper flies from node 1394 to 1418 (two hops, about 60 air ticks over 1405 ... 1440) and
the line bends in the last flight nodes (curvature −0.0016 ... −0.0038 1/m at 1415 ... 1418, the landing's bend
reaching back into the flight through the ±2 node curvature average), within the flight check's `AIR_DEV` 1.5 m. Small
state differences (grid jitter 0.3 ... 0.7 m) change the landing: 1400 → 1500 in 7.87 ... 7.97 s, before and after this
change. Not a steering fault; the throttle rule does not change it. Accepted as is (owner, 2026-12-08).

## Start (2026-12-07)

The owner saw the AI Diablo start slowly (over 6 s to 100 km/h on AL1, no quicker than the RX-7). Cause: the AI
engaged D at idle. With the clutch engaging at idle the first gear pulls from the torque table at low rpm; with the
engine revved in N it engages with the first gear's launch term (`0x3f05b`, throttle > 250, engine more than 3 m/s
ahead of the road speed: force = difference × 1.25, i.e. wheelspin at the grip limit until the rpm meets the road).
The AWD Diablo has no rear wheelspin branch of its own (`front_drive` > 0), so this term is its only launch. Revving
in N is what a player can do in the countdown too (no physics change).

- `calibrate()` also measures the launch (`_launch_cal`): per car the revving pedal p (rpm limit redline × p / 256)
  with the shortest time 0 ... 100 km/h after `set_selector(3)` and throttle 255, with unlimited revving
  (`launch_hold`, a countdown) and with the revving counted (`launch_free`, no countdown; 0 = straight into D).
- The driver (`launching` after `restart()` with the car standing in N): revs with `launch_hold` during `hold` (the
  countdown), else with `launch_free`; selects D once it may go and the rpm stands at the limit (`LAUNCH_RPM_TOL`).
  Then `launch_run`: no `THROTTLE_TURN` cap until the first upshift, `LAUNCH_END_V` 15 m/s, or the line's own
  corners asking for more than `LAUNCH_STEER_MAX` 8 units (`steer_corner`: the steering for the line's curvature
  alone, without pursuit and merge). After a recovery (in D) nothing changes.
- The `THROTTLE_TURN` cap in first gear likewise looks at `steer_corner` (> 3 units), plus any steering over 8 units;
  merging onto the line never cuts the throttle.
- The profile is the racing line's (no start blend), the target stays far above the speed through the launch.

Fixed 2026-12-07 (owner: the AI's wheel at full left lock before the start, then a hesitant start; CY1 Diablo 15
nodes behind the F512TR after 10 s): the start blend's kink (see "Line") made the pursuit ask for 10 ... 13 units at a
standstill during the countdown on CY1, TR1 and TR3 (4 ... 5 on AL1); above `LAUNCH_STEER_MAX` this ended the launch
at once, the throttle fell to 245 and the launch term (throttle > 250) never came. The calibrated gain was not the
cause: at walking pace this physics gives 0.19 per radian (Diablo), close to the table's 0.172 at 6 m/s. The Diablo's
throttle 0 at 8 s in D2 in the trace was the automatic's upshift (pedal cut for its 2 shift ticks, the physics), not
the driver. With the countdown (`verify/ai_start.gd`, opponent grid place, jitter 0.5 m):

| | steering at green | CY1 Diablo 0-100 km/h | Diablo v at 1 / 5 / 10 / 20 s | F512TR v at 1 / 5 / 10 / 20 s |
|---|---|---|---|---|
| before (old grid, node 18) | AL1 −3.8 ... −4.6, CY1 +8.8 ... +10.4, TR1 −11 ... −13, TR3 −9.5 ... −11 units | 6.93 s | 4.0 / 20.6 / 37.5 / 58.9 m/s | 4.6 / 27.6 / 43.9 / 63.6 |
| now (EXE grid, node 20) | 0.0 everywhere | 5.67 s (calibration 5.70) | 8.4 / 25.5 / 41.3 / 60.9 | 5.4 / 28.5 / 44.4 / 63.9 |

Without the countdown (`ai_drive.gd --track=CY1 --trace`, same grid place for both cars) the Diablo was 15 nodes
behind the F512TR at 10 s and 27 at 20 s, now 7 and 14 (the rest is the cars: 5.70 vs 4.83 s to 100 km/h). All 32
starts of `verify/ai_start.gd` (8 cars × AL1, CY1, TR1, TR3): steering 0.0 at green, 0 reversals in the first 3 s,
the launch runs to 15 m/s, 100 km/h within 0.05 s of the calibration on CY1 / TR1, quicker on AL1 (downhill), 0.4 ...
0.8 s slower on TR3 (the grid lies on a 12 ... 22° climb), no wall ticks.

0 ... 100 km/h (s; "best" = flat ground through the driver interface, revving pedal in brackets; "player" = the
automatic with the shift key pressed together with the throttle, accel.gd's start; AI on AL1 from the grid, which
goes downhill after about 5 s, so AL1 times are below the flat ones):

| car | player | best, countdown | best, no countdown | AI AL1 before | AI AL1 now, no countdown | AI AL1 now, countdown |
|---|---|---|---|---|---|---|
| Viper | 5.47 | 5.03 (176) | 5.30 (0) | 5.37 | 5.33 | 5.07 |
| Diablo | 7.17 | 5.70 (255) | 6.43 (255) | 6.63 | 6.10 | 5.37 |
| RX-7 | 6.70 | 5.73 (208) | 6.53 (208) | 6.33 | 6.30 | 5.50 |
| NSX | 7.07 | 6.27 (255) | 6.93 (0) | 6.50 | 6.47 | 5.87 |
| ZR1 | 5.33 | 4.97 (176) | 5.20 (0) | 5.10 | 5.10 | 4.90 |
| F512TR | 5.43 | 4.83 (192) | 5.27 (0) | 5.20 | 5.20 | 4.80 |
| 911 | 5.87 | 5.57 (176) | 5.70 (0) | 5.53 | 5.50 | 5.40 |
| Supra | 5.50 | 5.27 (128) | 5.37 (0) | 5.23 | 5.20 | 5.13 |

The Diablo's ~4.7 s from the game's data is out of reach in this physics through any pedal sequence (revving
beyond the best pedal makes it slower for most cars; the Diablo is best at 255): after the launch term ends (about
11 m/s) its long first gear (to about 28 m/s) pulls with the torque table at about 3.7 m/s². The player's own start
(shift key with the throttle) does not rev first: 7.2 s for the Diablo; the player revs in N during the countdown and doses it by hand (no change wanted).

## Low-speed steering (2026-12-07)

`_eff_for_curv(k, v)`: the effective front axle angle for path curvature k. Above `CAL_SPEEDS[0]` (6 m/s) k / the
calibrated gain, unchanged. Below `LOW_V` (3 m/s) geometric: k / `gain_lo` (the gain measured at 2 m/s), clamped to
the lock (`EFF_LOCK`, 45 units = 30 × 1.5); smoothstep blend between 3 and 6 m/s. A kinematic bicycle with the
wheelbase (tan δ / wheelbase) would be wrong here: this physics turns with about half that curvature at walking pace
(Diablo 0.19 per radian, 1 / wheelbase = 0.38), the same up to 0.2 rad, so its own measured gain is the geometry. In
practice this changes the low-speed steering by under 10 %; what kept the wheel straight at the start is the hold
rule (no pursuit during the countdown) and the rejoin (no error at the start).

## Rejoin (2026-12-07)

Owner's wish: the AI should not stay on its line at all costs; speed has priority over the exact line. Mechanism
(`_rejoin_update`, `_capture`, `_rejoin_at`): the steering follows a reference = line + `offset` + a lateral shift
r(d) (m, + = right) over the line length d since a capture. r starts at the car's own place (error 0) with its
heading's slope and goes to 0 as a quintic Hermite: r(0) = a, r′(0) = m, r″(0) = 0, r(L) = r′(L) = r″(L) = 0, so the
steering has no step at either end. The pursuit takes the error and heading against the reference (err − r, ψ +
atan r′), the feed-forward the reference's curvature (line − r″). The speed profile stays the line's: merging never
brakes or lifts, and it neither ends the launch nor caps the throttle (`steer_corner`, see "Start").

- Length L = max(v, `REJOIN_V_MIN` 20 m/s) × √(`REJOIN_K` 5.77 × |a| / `REJOIN_ACCEL` 2 m/s²) within `REJOIN_LEN_MIN` 30
  ... `REJOIN_LEN_MAX` 400 m (5.77 = the largest |H0″| of the quintic: the lateral acceleration of the merge stays
  at the budget at the planned speed; a standing start plans for 20 m/s, as it speeds up in the merge). E.g. 4 m at a
  standstill: 68 m; 1 m at 67 m/s: 114 m; 4 m at 70 m/s: 240 m.
- Slope: the car's heading against the line (m = −tan ψ), towards the line at most 2 |a| / L (no overshoot past the
  line), away from it at most 0.5 |a| / L (about 4 % of |a| beyond the car's place); the pursuit takes the rest.
  Shifts under `REJOIN_MIN` 0.05 m start no merge.
- Captures (events; the plain line following stays the pursuit's, within about a metre):
  - the start (`restart`) and a recovery (`recover`; on the line, so no merge unless `offset` is set);
  - car-to-car contacts: main.gd calls `contact(j)` for every contact event of the opponent after `CarCollision.step`
    (j = the event's normal impulse); while in contact and `REJOIN_CONTACT_TICKS` 3 after, the reference follows the
    car (it does not steer against the push), then it merges back from where it was put. A light contact (j below
    `CONTACT_LIGHT_J` 4, since 2026-12-08) does not move the reference: the car holds its track. During any contact and 3 ticks after, the yaw trim does not integrate (the push turns the
    car, not its tyres: the trim held the steering against a side push and turned the car onto the shoulder when the
    contact ended);
  - the first tick on the ground after a flight of `REJOIN_AIR_TICKS` 4 or more (shorter hops do not count) or a
    crash, when it put the car more than `REJOIN_TRIGGER` 1 m off: after a flight only what the flight moved the car is
    taken over (its error to the reference at the take-off stays to be pulled back), after a crash all of it;
  - a change of `offset` (and the tactics' path changes, `rc_jump`, docs/AI_RACECRAFT_DESIGN.md): the reference stays
    where it is and merges to the new one. These merges are bounded (2026-12-09, owner's log AL2 381 ... 392): they never
    leave the tarmac (`_edges`) unless they start off it, and a plan's end (the merge back) never goes further from the
    line than the lateral it starts at (`rj_x0`): where the line sweeps away from the car's side the reference holds
    that lateral until the line arrives (`_rejoin_at` / `_merge_bounds`; the merge's own quintic otherwise unchanged).
  - Never the car's own drift (since 2026-12-07): the far-off capture (`REJOIN_FAR`, more than 3 m off at any time)
    is gone, and so is a landing capture of the error the car had before the take-off. Following the drift (understeer,
    a bank's pull) as the new reference took the car to the wall (TR4, AL3, CL3); now it keeps pulling back to the line
    and the understeer response ("Understeer") makes that possible. Captures after the start in 128 runs: 96 → 45 at 0.88, 138 → 54 at 0.95 (the rest: landings, mostly AL1 / AL2 / AL3).
- Not taken: capturing whenever the car is 1 m off. On long fast corners (TR4, F512TR / Diablo at 72 m/s) the car
  then drifted out by 1 m, captured, drifted again: 26 captures, up to 7 m off the line, a wall tick; 128 runs 605
  captures, 4 wall ticks. With the events: 88 captures in 128 runs (mostly landings), 0 wall ticks.
- `rejoins` counts the captures since the start (the start's included; `ai_drive.gd` prints the others); `dbg.rejoin`
  the shift at the car (F3).

Pushes in a headless test (Viper, `contact()` at the push, 8 s after): AL1 node 321 at 67 m/s, 6 m/s sideways (1 m
off): merged in about 1 s, no speed lost, steering at most 10 units in the push tick; TR1 node 181 at 58 m/s, 10 m/s
sideways (3.5 m off): back on the line after about 2.5 s, 55.8 m/s at the lowest, no wall.

This is the base for stage 3 (overtaking, avoiding): set `offset` (or narrow `lat_lo` / `lat_hi`), the rejoin makes
the lane change within the same lateral budget.

## Lazy line (2026-12-08)

Owner's wish: on full-throttle stretches the AI keeps its side (it may drift a little) instead of pulling onto its
line; it moves to the corner's entry side only in a window before the corner and only as far as the corner needs; the
time lost must stay small. Before, a car off the line (the grid place, after a pass) merged onto it at once with the
rejoin, and the line itself sweeps across the whole road between two corners.

Mechanism (`_lazy_update`, `_lazy_need`, `_lazy_plan`, `_lazy_shift`; `lazy`, default on, main.gd `--nolazy` off for
a comparison): the reference's base (what the rejoin works on top of, like a tactics path's lateral) is a constant
road lateral `lz_t`, the side the car is on. A window before the first node that needs the line blends it onto the
line + `offset`: r = (`lz_t` − line) × (1 − q), q the rejoin's quintic 10t³ − 15t⁴ + 6t⁵ over the window (no step in
place, direction or curvature at either end), its length from `REJOIN_ACCEL` 2 m/s² at the speed the car will have at
that node (as the rejoin: max(v, 20) × √(5.77 |move| / 2), 30 ... 400 m), ending exactly at that node. The window is
predicted every tick (the tactics see the planned path, `_ref_base`) and fixed once the car reaches its start. The speed
profile stays the line's.

A node needs the line ("not straight": by the profile, not by geometry) when
- its profile is below the top speed less `LAZY_TOP` 0.5 m/s and below the speed the car would reach there at full
  throttle + `LAZY_DV` 2 m/s (a corner or its braking zone at the car's speed; full-throttle speed from the car's
  speed now with a(v) = a0 (1 − v²/vtop²), a0 from the calibrated time to 160 km/h, never above the profile), or
- the car takes off there (`air`, from `LAZY_AIR_NODES` 6 nodes before, and `_flight_ok` at the car's speed: the line is
  straight over flights; a lazy side over AL1's jump at 1428 / 1461 landed on the wall), or
- the held lateral leaves the usable range there (`lat_lo` / `lat_hi`), or
- the road's own curve at the held lateral would take more than `LAZY_U` 0.5 of the grip at that speed (kinks taken at
  full throttle: the line straightens them, a constant lateral does not).
Looked ahead `LAZY_SCAN` 600 m. "Only as far as the corner needs": a corner the car reaches well below its profile
(a kink after the start) needs nothing, the car keeps its side through it.

The side is taken
- at the start and after a recovery: the car's place (the grid lane), clamped into the usable range;
- when a tactics path ends (`lazy_resume`): its lateral (a pass stays in its lane; a path that starts ends the lazy
  base, the jump goes into the rejoin as before);
- from the line (every `LAZY_CHECK` 6 ticks, no merge running): where the line's sweep across is slow enough that the
  reference runs out within `LAZY_RUN` 2 m at `REJOIN_ACCEL` (the side is that run-out, the rejoin takes the
  direction over: no step);
each only when the window starts at least `LAZY_HOLD_T` 2 s of travel (at least `LAZY_HOLD_MIN` 30 m) ahead. Contacts,
flights, gravel exits: the rejoin works on top of the lazy base as on the line. Past the finish line the base is the
line again.

| constant | default | meaning |
|---|---|---|
| `LAZY_DV` / `LAZY_TOP` | 2 / 0.5 m/s | a node needs the line: profile below the car's full-throttle speed there + this, and below the top speed − this |
| `LAZY_U` | 0.5 | ... or the road's curve at the held side takes more than this share of the grip |
| `LAZY_AIR_NODES` | 6 | ... or a flight (at the profile speed) within this many nodes, and the car takes off at its own speed |
| `LAZY_SCAN` | 600 m | looked ahead for such a node |
| `LAZY_HOLD_T` / `LAZY_HOLD_MIN` | 2 s / 30 m | the side is taken only when the window starts at least this far ahead |
| `LAZY_RUN` | 2 m | from the line only where its sweep runs out within this |
| `LAZY_CHECK` | 6 ticks | how often that is checked |

Check `verify/ai_line.gd` (in run_all.sh; Viper from the opponent's grid place with the countdown, against the same
start with `lazy` off):

| track | lane | window (nodes, length, from the grid) | lane deviation before it | left the lane at | at the window's end | time 30 nodes later |
|---|---|---|---|---|---|---|
| AL1 | −2.5 m | 153 ... 163, 61 m, 796 m | 0.11 m | never (−2.5 → −2.2) | −0.09 m off the line, 59.4 m/s (59.4) | +0.03 s |
| CY1 | +2.5 m | 488 ... 539, 304 m, 2809 m | 0.21 m | node 510 | −0.16 m off the line, 71.7 m/s (71.8) | +0.07 s |

Before (lazy off): AL1 from −2.5 m to +3.6 m after 10 s, CY1 from +2.5 m to +4.0 m after 3 s (`verify/ai_start.gd`'s
lateral at 0 / 3 / 10 s; now the grid lane within 0.1 m at 10 s on AL1, CY1, TR1 and TR3, launch and 100 km/h times
unchanged). `verify/ai_drive.gd`: AL1 161.9 s (161.9), TR1 47.2 s (47.2), wall ticks 0, steering reversals 46 → 58 /
19 → 18, mean distance from the line 0.18 → 0.77 m / 0.30 → 1.03 m (the held sides; to the reference unchanged 0.18 /
0.27 m), air ticks 206 → 192 (the small hops before the window). `verify/rubber_band.gd` and `verify/ai_gravel.gd`
pass.

## Gravel exit (2026-12-08)

Owner (in the game): an AI put onto the shoulder (a contact, a landing) did not leave it as fast as it could but took
it as part of its new path. Cause: the capture after the disturbance planned the merge from the car's place on the
shoulder back to the line with the gentle `REJOIN_ACCEL` 2 m/s² over up to 400 m, and nothing checked whether that path
ran off the road; the shoulder (`CarModel.shoulder_surface`: AL1 and most tracks grip 0.8 and 15 × the drag, TR1 20 ×
the drag, AL3 grip 0.3, tracks from 4 on grip 1.2) costs up to 17 m/s at 220 km/h.

- Every capture of the driver's own (`_capture`: start, recovery, contact, landing, crash, `offset`) checks its merge
  every 3 m (`_path_off_road`) against the road (the tactics' `rc_jump` since 2026-12-09 only the car's own place: a
  tactics merge that starts on the tarmac is kept on it instead, see "Rejoin"): the reference's centre at least `EDGE_MARGIN` 1.0 m inside the verges
  (`_edges`; the car's side at the verge line; the physics puts the car on the shoulder when its centre passes the
  verge). If it leaves the road (in practice: it starts off it), the merge becomes a **gravel exit** (`_exit`): a first
  stage, the same quintic, from the car's place and heading to the near edge of the usable range (`lat_lo` / `lat_hi`,
  `LINE_MARGIN` 1.3 m from the verge; straight onto the line where the line is at that edge) with the exit budget
  `EXIT_GRIP` 0.85 × (strength × the calibrated lateral limit × the grip of the surface the car is on (the shoulder's,
  at most 1) × `CarModel.grip_scale` − the line's largest curvature over the next `EXIT_CURVE_T` 1 s of travel × v²),
  at least `REJOIN_ACCEL`, length at least `EXIT_LEN_MIN` 10 m; then (value and slope continuous, curvature 0 at the
  joint) the soft merge from that edge to the line with `REJOIN_ACCEL` as before. `rj_end` holds the first stage's end
  shift (0 = the line), `rj_exit` that it runs.
- The reference is clamped to the road (`_clamp_ref`, `EDGE_MARGIN`) every tick, along the edge's direction and curve
  (`k_lat`) where it binds, except during an exit's first stage (it starts at the car's place off the road and leaves it
  by the shortest way). In practice it binds only for an `offset` beyond the edges: the line lies within `lat_lo` /
  `lat_hi`, the tactics' paths within the edges.
- On the shoulder the throttle is only taken off as far as the lateral grip there needs it: full while the steering
  asks for less than `EXIT_U_LIFT` 0.8 of the shoulder's lateral limit (calibrated limit × the shoulder's grip ×
  `grip_scale`), none at all of it (the shoulder's drag costs enough speed already). The brake pedal's friction circle
  uses the shoulder's grip there too. Not needed in the check below (full throttle all the way, no spin).

Check (`verify/ai_gravel.gd`, in run_all.sh): Viper at the default strength on its line on AL1, put sideways onto the
left shoulder (centre 1.3 m beyond the verge, the barrier 3 m out, heading along the road, the speed kept) with a
`contact()` as if pushed there; on the straight from node 214 (the line 1.3 m from the left verge) and before the
right-hander at node 1055 (from node 1014, the line −0.8 ... +0.2 m, so 4.3 ... 5.3 m to merge); 6 s; against the
same run without the put. Before → now:

| case | on the shoulder | speed loss max | time lost after 6 s | steering max |
|---|---|---|---|---|
| straight 80 km/h | 1.20 → 0.57 s | 3.4 → 1.7 m/s | 0.49 → 0.25 s | 2.7 → 11.7 units |
| straight 150 km/h | 1.30 → 0.60 s | 8.2 → 4.2 m/s | 0.92 → 0.47 s | 2.8 → 9.5 |
| straight 220 km/h | 1.37 → 0.67 s | 16.7 → 8.8 m/s | 1.48 → 0.85 s | 2.7 → 10.7 |
| corner 80 km/h | 1.53 → 0.60 s | 4.2 → 1.9 m/s | 0.56 → 0.28 s | 7.6 → 9.5 |
| corner 150 km/h | 1.80 → 0.70 s | 12.8 → 4.8 m/s | 1.07 → 0.36 s | 9.5 → 8.9 |
| corner 220 km/h | 1.47 → 0.73 s | 9.4 → 7.6 m/s | 0.39 → 0.17 s | 8.9 → 8.9 |

Heading at most 7° off the road (no spin), no wall ticks, no recovery, no NaN, before and now. `--check` fails above
1 s on the shoulder. The steering's first tick is a step (up to 12 units at 80 km/h, 11 at 220 km/h: the exit's
curvature 0.15 s ahead in the feed-forward), the car stays within 7° of the road. Tried: `EXIT_GRIP` 0.7 gave 0.60 ...
0.67 s on the straight, but 1.17 s in the corner case at 220 km/h (the curve then still counted 2.5 s ahead, the corner
at 1055 took the whole budget).

Tuning: the exit too abrupt (steering step) → lower `EXIT_GRIP`; the car leaves the shoulder too slowly → raise it (the
shoulder's grip is in it already, so AL3's snow gets a gentle exit by itself). `EDGE_MARGIN` closer to 0.96 (half a
car) lets the tactics' paths and the clamp use the tarmac up to the verge line.

| constant | default | meaning |
|---|---|---|
| `EDGE_MARGIN` | 1.0 m | the reference's centre at least this far inside the verges (clamp; exit trigger; the tactics' path corridor) |
| `EXIT_GRIP` | 0.85 | share of the grip on the car's surface (less the line's curve) a gravel exit's first stage may use |
| `EXIT_CURVE_T` | 1 s | the line's curve over this much travel counts against that grip |
| `EXIT_LEN_MIN` | 10 m | shortest first stage |
| `EXIT_U_LIFT` | 0.8 | on the shoulder: full throttle up to this share of the shoulder's lateral grip, linear to none at all of it |
| `CONTACT_LIGHT_J` | 4 | normal impulse below which a contact is light: the reference stays (CarCollision.CRASH_IMPULSE 20 is the crash) |

## Steering reversals (2026-12-07)

Measure (`verify/ai_drive.gd`, unchanged): a change of +0x18 by more than 0.3 units in one tick against the direction
of the last such change, on the ground above 10 m/s. Stage 1: 62 on AL1; stage 2: 1095 (AL1) / 408 (TR1); with
`fix_steer_overflow` on 1527, so the 32-bit wrap was not the cause.

Cause, from a per-tick log of Viper AL1: the wanted effective angle itself flipped (1303 reversals of the controller
output, a period-2 pattern ±1 unit at 50 ... 70 m/s, e.g. 4.1 / 5.2 / 4.2 / 5.3 units in successive ticks). The
pursuit measured the heading error ψ against the chord from node s to s + 1; that direction steps by curvature ×
6 m at every node (every 2 ... 3 ticks at speed), and the look-ahead L (≈ 45 m at 65 m/s) turns a 0.024 rad step into
1.1 m of pursuit error, ≈ 2 units of steering. Fix: the line's direction at the car interpolated between the node
tangents (and the error measured to the interpolated point): AL1 1131 → 43 reversals with the direct control.

A second, smaller effect: the actual front axle angle (`steer_eff`, which the drawn wheels show) still flipped 463
times on AL1 although +0x18 moved by hundredths: in the wrap's gaps (unreachable effective angles, 2 units wide) the
driver took the nearer end each tick, and its speed was the last tick's `v_long`, so the gap edge (steer × v = 128)
had moved. Fix: the coming tick's speed, the side the steering is on kept, 0.02 units margin: 463 → 47.

`--check` fails above `REVERSALS_MAX` = 150 per run.

## Finish (open roads)

Past the finish line (`stop_node` = finish segment + 1; `crossed` stays set once the car got there) the driver
brakes to a stop: throttle 0, brake pedal `BRAKE_MAX` (eased while the front slides, within the friction circle as
everywhere), half the pedal below 3 m/s to stand. There the car gets much more grip: `CarModel.grip_scale` =
`FINISH_GRIP` (2.0, set by the owner; 2.8 stopped in 154 m; a Reloaded addition, see docs/PORT_STATUS.md "Car physics": axle limits, lateral cap and braking
cap `brake_max`, which alone held the Viper at about 7.7 m/s²), and the friction circle of the brake pedal uses the
calibrated lateral limit × that scale. `restart()`, `recover()` and `CarModel.reset()` put it back to 1.0 (past the
line `inputs()` sets it again). Goal: the AI stops within about 100 ... 220 m past the line (215 m on AL1 with 2.0)
instead of about 440 m, so the player still sees it. The steering follows the line, since 2026-12-11 shifted to a side (below); the run-off is not
planned around (it may hit a wall there, accepted by the owner). `finished` = past the line and below 0.5 m/s, or
stuck / crashed / turned round there (the timers that trigger a recovery before the line just end the run past
it: no recovery loop after the finish), or off the end of the road data (`RaceEnd.left_road`; until 2026-12-09 that
one still recovered: back onto the road two nodes past the furthest point, i.e. to the end again).
An AI that ends up beside the road past the finish line is not reset either (owner's decision 2026-12-09: ignored; the
finish grip keeps it on the road in practice).

Other cars at the finish (owner 2026-12-11, after the full field queued up and stood still before CL1's line behind
the finished cars):
- *Cars past the line are no obstacle.* Before its own line an AI does not see a car (AI or player) that is past the
  finish line (`AiTactics._see`: not perceived, not remembered; so not in the candidates, the follow speed or the
  right of way): it holds its line at full pace through the line. From its own line on it sees every car again.
  Circuits: see "Finish on circuits" below.
- *Pull over* (as the EXE's opponents, toolkit docs/EXE.md "Opponent AI": "pulls to one side and stops a few segments
  after the line"): on its first tick past the line (`_finish_side`) the AI picks a side, the one with fewer cars of
  the race already past the line (an AI's side from its tactics' `fin_side`, the player's from his lateral), a tie by
  their number (even right, odd left: 1st right, 2nd left ...). A running plan and the lazy line end; the reference
  merges onto `FINISH_SIDE_IN` (0.5 m) inside the reference's range on that side (`_fin_lat`: the car's centre 1.5 m
  from the verge), REJOIN_ACCEL planned for the stop's mean speed (half the speed at the line: planned for the full
  speed the merge was 280 m, longer than the stop). Alone (`verify/ai_drive.gd`) it then brakes as before (AL1 Viper
  215 m, unchanged).
- *Parking place* (with other cars): `FINISH_PARK_FIRST` 255 m past the line (along the racing line) less
  `FINISH_PARK_GAP` 10 m per car already on that side, at least `FINISH_PARK_ROOM` 40 m before the end of the road data.
  Full braking stops every car within about 215 m, so the earlier cars roll further and a later one stops behind them
  (never passes a parked car). The speed is held under the one that stops it there at `FINISH_PARK_DEC` 6 m/s² (the
  profile's brake pedal for the deceleration needed plus `FINISH_PARK_GAIN` × the speed error; it rolls when slower,
  creeps on below `FINISH_PARK_CREEP` 4 m/s). Without this (full braking for all, one queue per side) the later cars
  ran into the parked ones at 3 ... 7 m/s (impulses up to 16, CRASH_IMPULSE 20).
- *With road traffic* (2026-12-13, `traffic_on`, set by `Opponent.prepare` while the traffic is active; open roads):
  every car pulls over to the right and parks off the tarmac, its inner side `FINISH_SIDE_IN` (0.5 m) outside the
  edge (at most as far as leaves the same to the wall; `_edges` gives the reference that range past the line), so the
  traffic's lanes stay free and nobody crosses the oncoming lane. One row: the first place is 4 x `FINISH_PARK_GAP`
  further out (295 m), the eighth at 225 m. Measured (`verify/ai_traffic.gd` scene `finish`): parked 0.54 m off the
  tarmac, no traffic car stops behind it. Without traffic nothing changes.
- Duel: the AI now pulls over and parks at 255 m (before: the line, about 215 m). A duel drive log recorded with the code
  before replays bit for bit up to the AI's own line (AL1, 5982 ticks: identical through tick 5043, the AI crossed on
  5041; the player behind, so the first rule did not act there).
- Measured (`verify/full_field.gd`, 8 cars, 2026-12-11): AL1 / CL1 run-in (300 m before the line) minimum speed 69.1
  ... 75.8 / 55.3 ... 64.7 m/s (the lowest are the profile's corner speeds, nobody brakes for a car), 0 contacts past
  the line on both (before the parking place: AL1 52, CL1 46, impulse up to 16), 4 cars per side at rest 3.4 ... 3.8 m
  off the node line.
`verify/ai_drive.gd` counts wall ticks after the line separately (reported, not part of `WALL_MAX`) and checks the
run-in: over the last 50 nodes (300 m) before the line the brake pedal stays 0 and the speed drops by at most
0.5 m/s, unless the profile there is below the entry speed (genuine braking, reported). It also prints the stop
distance past the line (path travelled), the body's dive (`lean_pitch`) and how far the heading leaves the road
there; `--check` fails if the Viper on AL1 does not stand within `STOP_DIST_MAX` = 250 m.

Speed at the line, Viper, strength 0.85 (2026-12-07): AL1 34.6 → 71.8 m/s (the run 167.7 → 169.1 s to the stop;
162.9 s with the finish grip). Stop distance AL1: 432 m (72 nodes) without the grip boost; with `FINISH_GRIP`
2.0 / 2.5 / 2.8 / 3.0: 215 / 172 / 154 / 144 m. All open roads, no braking in the run-in except where a corner needs it:

| track | at the line (m/s) | run-in | wall ticks before / after the line | stop past the line (2.8) |
|---|---|---|---|---|
| AL1 | 71.8 | flat out | 0 / 0 | 154 m |
| AL2 (AL22 identical) | 70.7 | flat out | 0 / 0 | 142 m |
| AL3 | 61.9 | flat out | 0 / 0 | 119 m |
| CL1 | 66.6 | flat out | 0 / 0 | 132 m |
| CL2 | 65.2 | flat out | 0 / 0 | 119 m |
| CL3 | 37.1 | profile brakes (corner, profile min 30.8) | 0 / 0 | 41 m |
| CY1 | 54.9 | flat out | 0 / 0 | 89 m |
| CY2 | 57.8 | profile brakes (63.1 → 56.4, profile min 56.8) | 0 / 0 | 99 m |
| CY3 | 58.9 | flat out | 0 / 0 | 104 m |

Side effects (numbers only, not looked at): the body dive (`lean_pitch`, the cockpit camera and the body) reaches
4.5° while braking past the line (1.6° without the boost); the heading stays within 6° of the road (no spin).

## Finish on circuits (2026-12-11)

Owner's decision: as on open roads and as in the original. The race's standings (`race_order.gd`, main.gd and the
verify scripts update them after every tick; toolkit docs/EXE.md "Race positions and results") count every racer's
laps at node 0 and give each driver `race` (RaceOrder) and `race_done` (set when its lap counter passes the race's
laps). Without `race` (`verify/ai_drive.gd`, free driving: no laps) a circuit never ends, as before.
- *Past the line* (`_past_line`) on a circuit = `race_done`: from there everything of "Finish (open roads)" applies:
  the finish grip, the stop, no recovery, rubber band neutral, the pull-over (`_finish_side`) with its parking place
  `FINISH_PARK_FIRST` m past node 0 less `FINISH_PARK_GAP` per car on that side ("past the line" = the cars that
  finished: an AI's `fin_side`, `RaceOrder.finished`; no end of the road data on a lap). The profile keeps the lap's
  corners (unlike an open road's run-in, nothing is cut at the line).
- *Side* (circuits only): the cars still racing come by the parking places every lap. A side whose parking lateral the
  racing line comes within `FINISH_LINE_CLEAR` (3.5 m between the car centres) of, over the stretch the 8 places can
  take (175 ... 265 m past the line), is not used while the other side is clearer: then every car parks on the clearer
  side, one behind the other (255, 245, ... 185 m). TR1: the line runs at the left edge there, so all park on the right,
  16.7 m from the line.
- *Who is no obstacle* (`AiTactics._see`): on its last lap an AI ignores the cars that finished and stand beyond its own
  line (nodes ahead at least the nodes to node 0); on an earlier lap it sees them all and drives round them (it laps
  them). Open roads unchanged.
- The player's car: the take-over as on an open road (race_end.gd status 2 above the laps): it stops across the road
  just past the line, a car the others see and pass. The opponents' rubber band goes neutral after his finish.
- Measured (`verify/full_field.gd`, 8 cars, TR1, 2 laps): every car finishes (86.3 ... 90.6 s), 0 contacts between a
  car still racing and a finished one, all 8 park on the right at nodes 30 ... 42; with the player's car 50 s late (a
  lap down, opponents without rubber band) it drives its last lap past the 7 parked cars without contact and parks
  behind them (node 30).
- Open roads and the duel are unchanged: a duel drive log on AL1 recorded with the code before (cd2ea12, a scripted
  player, the AI past its line at tick 5162, the player at 15299) replays bit for bit on every tick 1 ... 15299
  (`verify/replay_log.gd` "EXACT", which now keeps the race's standings as main.gd does).

## Rubber band (2026-12-07; reworked the same day)

Reloaded's own (the original's rubber band, nfsse-toolkit docs/EXE.md "Opponent AI", is not copied: it scales the
target speed by one factor 0.8 ... 1.2 near the human, corners and straights alike, plus an acceleration term). On by
default for main.gd's opponent (`Opponent.rubber`, race setup checkbox "Rubber band", `--norubber`); `AiDriver.rubber`
defaults to off, so headless uses without a player (`verify/ai_drive.gd`) are unchanged. Off, not a single value
changes (checked: `verify/rubber_band.gd`, the player's place fed in with the rubber band off gives the identical run).

Why the rework: the first version helped the AI behind only on straights (+25 % engine power) while its corner speed
stayed at strength 0.85 (8 % under the calibrated limit), and ahead its straight cap started at 30 m and reached only
12 % at 250 m. In the game (the author, same car) the AI raced away on straights or stayed level and was
disproportionately slow in corners. Now behind it gains in corners as well as on straights (grip and power, with the owner's knobs about evenly: TR1 at 0.95 +3.1 % / +3.3 %), ahead it loses on straights too, and
the base strength is `STRENGTH_DEFAULT` 0.95 (0.88 when this was tuned, 0.98 for a while). As in the original, both act on corners and straights, but physically: grip, engine power
and the planned speeds, never a speed write. The tactics plan with the same speeds and limits (`target_at`, `brake_eff`,
`vtop_eff`; docs/AI_RACECRAFT_DESIGN.md).

- Gap = (the AI's progress − the player's) × 6 m per node, + = the AI ahead. The player's place comes from
  `Opponent.prepare` every drawn frame (`AiDriver.set_player`: fractional node, speed, crashed / finished), unwrapped
  like the AI's progress on circuits (a lapped player counts as a lap behind).
- Effect k (−1 ... +1, + = catch up) = −sign(gap) × smoothstep(`rb_dead`, `rb_full`, |gap|), followed with a
  first-order lag of `rb_tau` s. Neutral (target 0, decays with the lag; set to 0 at once past the AI's finish line):
  countdown (`hold`), the AI past the finish line, the player slower than `RB_PLAYER_STAND`, in the crash mode or past
  the finish line of an open road.
- Ahead (k < 0): the profile blends towards one built for strength − `rb_strength_ahead` (corners and braking), and
  the target speed is capped (straights) at

  cap = (1 − (`rb_speed_ahead` + `RB_SPEED_STRONG` × s) × |k| − `RB_SPEED_FAR` × s × far) × lerp(vtop_AI, min(vtop_AI, vtop_player), s)

  far = smoothstep(`rb_full`, `RB_FAR`, gap), filtered like k; s = `rb_strong`, how much the opponent's car outperforms
  the player's: perf_adv = (vtop_AI / vtop_player × t_player / t_AI × lat_AI / lat_player)^(1/3) − 1 from both cars'
  calibration (top speed, time 0 ... 160 km/h of the calibration's full-throttle run, mean lateral limit 20 ... 60
  m/s), s = clamp(perf_adv / `RB_PERF_FULL`, 0, 1). With the defaults: equal cars (s = 0): 0.88 × the AI's top speed from
  250 m. Clearly faster AI car (s = 1): 0.80 from 250 m, down to 0.65 from 800 m, of the player car's top speed (a cap of the
  Diablo's own 90.5 m/s would never bind against an RX-7 at 70.8). `AiDriver.set_player_car(pbs)` computes it;
  `Opponent.prepare` calls it with the player's car (`player.pbs`) whenever the player's car name changes (the
  calibration is cached per car: about 150 ms the first time). Examples: Diablo vs RX-7 +15 % (s 1.0), Viper vs RX-7
  +15 %, F512TR vs RX-7 +21 %, RX-7 vs Diablo −13 % (s 0).
- Behind (k > 0): more grip: `CarModel.grip_scale` = lerp(1, `grip_hi`, k), `grip_hi` = 1 + `rb_grip_behind`, and the
  profile blends towards one planned for that grip at the same strength (`cal_grip`: the lateral and braking limits
  measured like the calibration with `grip_scale` = grip_hi, each taken as the calibrated value × the measured ratio
  clamped to 1 ... grip_hi: about 1.08 from 25 m/s on, 1.0 at 15 m/s where the steering lock limits; the clamp keeps
  single-speed noise out, RX-7 45 m/s measured 1.28). So it corners faster and brakes later, and never arrives too fast:
  the planned speeds and braking points use the boosted limits only as far as the car has them. The brake pedal's
  feed-forward divides by the boosted deceleration too. Plus `CarModel.power_scale` = lerp(1, `power_hi`, k ×
  straightness) on straights (full while the curve ahead uses less than `RB_POWER_LAT`[0] of the calibrated lateral
  limit, none above [1]; a Reloaded addition, docs/PORT_STATUS.md), `power_hi` = 1 + `rb_power_behind`; the behind
  profile's top speed is the one with that power. Past the finish line `FINISH_GRIP` wins (k is 0 there).
- Profiles: the two extra profiles (curve limits, finish, crest check, flights) are built on the cached racing line
  when the opponent loads (`_build_alt`, cached per track, car, strength, grip and power; `rb_build_ms`): AL1 about
  1.0 s, TR1 0.1 s, on top of the base line's 1.0 / 0.1 s. Per start only their backward passes are redone. Per tick
  the pedal target takes lerp(base, ahead or behind profile, |k|) per node. grip_hi, power_hi and the ahead strength
  are taken over from the knobs only when the profiles are built, so the car always gets the grip and power its
  profile was planned for.
- Live knobs (2026-12-07): the static `AiDriver.rb_dead`, `rb_full`, `rb_tau`, `rb_grip_behind`, `rb_power_behind`,
  `rb_strength_ahead`, `rb_speed_ahead` (defaults the `RB_*` constants, `AiDriver.rb_reset()`), shared by every
  driver, and the opponent's `strength`. main.gd's game panel, tab Driving ("Opponents": the strength; "Advanced: rubber band": the knobs): a slider each, "Reset
  to defaults", a status line. Strength and the three profile knobs rebuild the profiles (`AiDriver.rebuild_profiles`:
  the car drives on, the line is the same) once the slider is released or after 0.4 s without a change; a new value
  costs a build (cached afterwards): AL1 about 1 s for a new grip / power / ahead strength, 3 s for a new strength (the
  base line too). The others act at once. Not saved: bake values found there into the `RB_*` constants.
- F3 debug text (`rubber_text()`): one line "Opponent rubber band: gap, (neutral), k, strength (effective), grip ×
  (CarModel.grip_scale), speed × (cap factor, cap in m/s), power ×, car ±% vs <player car> (strong s)".

| knob (constant = default) | default | meaning |
|---|---|---|
| `rb_dead` (`RB_DEAD`) | 15 m (owner's tuning 2026-12-11, was 20, 30, 50) | dead zone either side of the player: no effect |
| `rb_full` (`RB_FULL`) | 250 m (owner's tuning 2026-12-08, was 180, 150, 250, 300) | full effect from this gap on (smoothstep between) |
| `rb_tau` (`RB_TAU`) | 0.5 s (owner's tuning 2026-12-08, was 1, 2) | filter time constant: larger = calmer, slower reaction |
| `rb_strength_ahead` (`RB_STRENGTH_AHEAD`) | 0.20 (owner's tuning 2026-12-11, was 0.19, 0.18, 0.15, 0.12) | ahead: strength lowered by up to this (0.92 → 0.72; at least 0.3): corners and braking |
| `rb_speed_ahead` (`RB_SPEED_AHEAD`) | 0.12 (owner's tuning 2026-12-08, was 0.18, 0.20, 0.18, 0.12, 0.10) | ahead, equal cars: target speed capped at up to 12 % under the top speed (straights) |
| `RB_SPEED_STRONG` | 0.08 | ahead, s = 1: the cap this much stronger (was the absolute 0.20 against 0.12) |
| `RB_FAR`, `RB_SPEED_FAR` | 800 m, 0.15 | ahead: from `rb_full` to `RB_FAR` the cap drops by up to 0.15 × s more |
| `RB_PERF_FULL` | 0.15 | performance advantage of the opponent's car for s = 1 |
| `rb_grip_behind` (`RB_GRIP_BEHIND`) | 0.13 (owner's tuning 2026-12-08, was 0.12, 0.08; replaces `RB_STRENGTH_BEHIND` 0.95) | behind: grip up to +13 %, the behind profile planned for it |
| `rb_power_behind` (`RB_POWER_BEHIND`) | 0.12 (owner's tuning, was 0.08, 0.25, 0.15) | behind: up to +12 % engine force on straights |
| `RB_POWER_LAT` | 0.3, 0.6 | straightness ramp for the power (share of the lateral limit used by the curve ahead) |
| `RB_PLAYER_STAND` | 2 m/s | the player slower than this: neutral |

The defaults are the owner's slider values (2026-12-07 tuned live at strength 0.88; retuned 2026-12-08 with the
default strength `STRENGTH_DEFAULT` 0.95 (0.92 and `rb_dead` 15 m, `rb_strength_ahead` 0.20 since 2026-12-11): `rb_full`, `rb_tau`, `rb_strength_ahead`, `rb_speed_ahead`, `rb_grip_behind`). Tuning (try it live in the panel section, then bake the values into the constants): the AI never comes back from
behind → raise `rb_grip_behind` (corners; from about 0.12 on the boosted corner speeds start to look too fast: the default
0.13 is the owner's accepted choice of 2026-12-08, go higher only with care) or `rb_power_behind`
(straights) or lower `rb_full`; too visible a catch-up → the other way round. The AI too slow in front → lower
`rb_speed_ahead` (straights) / `rb_strength_ahead` (corners); it runs away in front → raise them (for a clearly faster
AI car `RB_SPEED_STRONG` / `RB_SPEED_FAR`). Oscillating around the dead zone → raise `rb_tau` or `rb_dead`. The corner /
straight balance is what `verify/rubber_band.gd` prints per case ("AI gains … in corners …, … on straights").

Measured (`verify/rubber_band.gd`, Viper; the scripted player = the AI's own run without the rubber band shifted by
300 m, so without it the gap stays 300 m). Gap every 10 s (m); the time the AI gains against its run without, split
into corners (a node where the base profile is below 0.98 × the top speed: a corner or its braking) and straights,
in s and in % of the time spent there. Before: the first rework's constants at strength 0.85; "now": the defaults of
2026-12-07 at 0.88 (not the current defaults; measured with the old settings, not repeated since).

| | before (0.85, power 0.25, strength behind 0.95, cap 0.12 at 30 ... 250 m) | "now" 2026-12-07 (0.88, grip 0.08, power 0.08, cap 0.18 at 20 ... 150 m) |
|---|---|---|
| AL1, player 300 m ahead (AI behind), 60 s | −293 −233 −167 −132 −165 −138; corners +0.20 s (+2.5 %), straights +1.97 s (+3.9 %) | −288 −260 −233 −209 −220 −192; corners +0.33 s (+4.2 %), straights +1.13 s (+2.2 %) |
| AL1, player 300 m behind (AI ahead) | +300 +300 +272 +206 +154 +142; corners −0.30 s (−3.7 %), straights −1.93 s (−4.0 %) | +300 +298 +222 +104 +63 +80; corners −0.17 s (−2.1 %), straights −2.97 s (−6.3 %) |
| TR1, player 300 m ahead (AI behind), 40 s | −295 −248 −203 −205; corners +0.70 s (+4.5 %), straights +0.77 s (+3.3 %) | −290 −267 −249 −243; corners +0.33 s (+2.3 %), straights +0.53 s (+2.2 %) |
| TR1, player 300 m behind (AI ahead) | +300 +280 +237 +209; corners −0.77 s (−5.5 %), straights −0.63 s (−2.7 %) | +300 +284 +220 +168; corners −0.70 s (−5.5 %), straights −1.27 s (−5.3 %) |

With the owner's knobs (2026-12-07: tau 1 s, grip and power behind 0.12, speed cap ahead 0.20) at strength 0.98:
AL1 AI behind −278 −235 −195 −164 −177 −138 (corners +0.33 s, +4.7 %; straights +1.77 s, +3.4 %); AI ahead +300 +294
+200 +79 +58 +71 (corners −3.8 %, straights −6.0 %); TR1 behind −281 −245 −217 −214, ahead +300 +300 +227 +143.
Mismatched cars on AL1: AI Diablo vs player RX-7 +22 +106 +95 +77 +43 +35 +94 +104 +70 +51 +57 +146 +166 +80 +68 (largest
from 40 s on 166 m, limit 400); AI RX-7 vs player Diablo ends at −700 m (without −1089). `verify/rubber_band.gd` passes
unchanged (its expectations are relative: directions, gap smaller than without, corner / straight split).

Behind the help is now mostly in the corners (per second there) and smaller in all: the AI comes back more slowly
(AL1 −192 m after 60 s instead of −138; grip 0.10 gave −183 / TR1 −236). Ahead the gap tightens much more, mostly on
the straights (AL1 down to 63 ... 80 m). AL1 has few corners by this measure (8 of 60 s): most of it is fast bends
taken at full speed.

Mismatched cars on AL1, 150 s, both from the same grid place, the player = the other car's AI run without the rubber
band (same strength); gap every 10 s (m); measured 2026-12-07 with the settings of then (strengths as in the header):

| | without the rubber band (0.88) | before (0.85) | now (0.88) |
|---|---|---|---|
| AI Diablo vs player RX-7 | +22 +107 +237 +413 +479 +407 +479 +604 +542 +447 +462 +673 +849 +952 +1015 | +21 +106 +181 +160 +102 +58 +112 +157 +175 +98 +97 +188 +245 +223 +161 | +22 +106 +102 +78 +41 +27 +81 +116 +86 +50 +56 +133 +168 +87 +60 |
| AI RX-7 vs player Diablo | −22 −107 −237 −413 −479 −407 −479 −604 −542 −447 −462 −673 −849 −952 −1009 | −21 −105 −223 −363 −404 −320 −333 −405 −314 −280 −282 −407 −485 −551 −566 | −22 −106 −228 −390 −445 −363 −400 −497 −408 −345 −355 −511 −635 −714 −762 |

The Diablo's lead stays at 27 ... 168 m (slowest cap 52.4 m/s); the RX-7 behind gets less help than before (no more
+25 % power on the straights, where the Diablo is much faster; its grip boost helps where the RX-7 is not the slower
car). `--check` requires the Diablo's lead to stay within `MISMATCH_GAP_MAX` 400 m from 40 s on, and the RX-7 behind
to end closer than without the rubber band. No wall ticks, no recovery; with the player standing 300 m ahead the run is
identical to the one without.

## Recovery

`AiDriver.recover()` puts the car back on the line two nodes past the furthest point reached, along the road, in D,
standing, when: it leaves the road data (`RaceEnd.left_road`, the player's reset too), or, the last resort, no 2 m of
progress for 4 s (`STUCK_TIME`; 10 s, `STUCK_BLOCKED`, while the tactics hold it behind a car;
20 s, `TURN_STUCK`, while spun, turning round or within `SLIP_HOLD` 3 s of a slide; not while holding, crashed or after
the finish). Since 2026-12-09 (owner: "the AI is reset only as the player is") it is never recovered because it spun or
points the wrong way, nor because a crash lasts: the crash timer (`CRASH_TIME` 8 s) and the wrong-way timer
(`WRONG_WAY_TIME`: more than 100° off the road for 2.5 s) are gone. The crash mode is CarModel's, the same for the
player and the AI (the game's 0x1d87e): the countdown (`CrashBody.TIMER` 300 ticks, faster while slow or lying on a
side) ends in driving on (slow, upright, facing along the road: `crash_end` 1) or in the reset onto the lane right of
the middle, standing along the road (`crash_end` 2); the player's car has nothing else (main.gd resets it only on `R`
and on leaving the road data). After a crash's end the stuck timer starts afresh, and the rejoin captures the car
where it stands ("Rejoin"). Past the finish
line of an open road none of them recovers: they end the run there (`finished`, see "Finish"; since 2026-12-09 also
leaving the road data, which still recovered and contradicted the rule). This is the only direct write to the car's
position. Knocked-over props stay knocked over; also on the player's reset after leaving the road data (below), which
does not stand them up again (owner's decision 2026-12-09: intended).

The **player's** reset after leaving the road data (race_end.gd, main.gd `_reset(true)`) does not touch the opponent
(owner's decision 2026-12-09; before, it went back to the grid with the player): it drives on, the race clock runs on;
its rubber band and tactics see the player at the start from the next tick (the rubber band neutral while the player
stands, then holding the AI back by the gap). `R` and a new race restart both (`Opponent.restart`).

With other cars (owner's decisions 2026-12-09; before, an AI held up behind a car that blocked the road counted as
stuck and was put two nodes ahead after 4 s: into or through the blocker):
- **Held back is not stuck yet.** While the tactics' follow cap holds the AI behind a car (`AiTactics.held_back()`:
  `_held_car` within the last `HELD_CLEAR` 0.5 s), the stuck limit is `STUCK_BLOCKED` 10 s instead of `STUCK_TIME`
  4 s. (The morning's rule the same day let the timer stand while it waited: behind a standing car without a gap it
  waited for ever; replaced by the owner's decision "a complete standstill is never an option". The owner deferred a
  blocked road for the tactics: the AI follows a standing car down and waits.)
- **Never onto a car.** The place must be free of every car the tactics know (`rc.others` on this road,
  `_place_free`): `RECOVER_GAP` 4 m between the bumpers or `RECOVER_SIDE` 0.6 m between the sides, the AI standing
  along the road on the line; else the next node ahead, up to `RECOVER_SCAN` 100 nodes (a car arriving from behind at
  speed is not looked at).
- **A new start.** What belonged to the situation before is dropped. Driver: the contact follow-up (`_touch`,
  `_rj_contact`), the flight / crash flags of the rejoin (the recovery's own capture is the only one), the understeer
  response (`us_level`), the holding pedal (`thr_hold` 0.6 as at a start). Tactics (`AiTactics.placed()`): the path
  (no merge: the driver captures at the new place), the car that held it (`_held_*`) and the cars remembered out of
  sight (`known`). Kept: what was measured about the other cars themselves (`_lat_seen`, `_acc_seen`), the horn's
  series and the statistics.

## Spin and turn-around (2026-12-09)

Owner's rules (2026-12-09, after the AL2 drive log: a light hit from behind spun the F512TR, the wrong-way timer reset it
2.5 s later): no reset because it spun; it catches a slide or brakes to a stop, turns round by itself on the tarmac and
drives on; no heroics while still sliding.

**Catching a slide** (`inputs()`, every tick on the ground, not crashed, above `CATCH_V` 8 m/s). The body slip β (the
velocity's direction against the heading) above `CATCH_SLIP_LO` 10° blends the steering (smoothstep, fully from
`CATCH_SLIP_HI` 25°) to an effective front axle angle = β (counter-steering: the front wheels towards the velocity, at
most the lock), the pedals off and the yaw trim faded in the same share (`catch_w`, `dbg.catch`). Sliding backwards
(β beyond 90°): wheels straight. Why: the pursuit steers by the car's course (the velocity once above `COURSE_V`), so it
never saw the nose swinging round, and with the tyres at their limit the yaw rate stayed (the owner's log: +16 units
into a yaw of 125°/s, held for 15 ticks). Normal driving stays below about 6° of slip (`CAL_SLIP_DEG`): AL1 / TR1 times
unchanged (161.2 s / 47.3 s).

**Spun** (`_spin_update`, `spin`: `Spin.STOP`). Moving and more than `SPIN_DEG` 100° off the road at its node (spun
round, or driving the wrong way), or standing (below `TURN_V` 1 m/s) more than `TURN_DEG` 60° off it: wheels straight,
off the throttle, `BRAKE_MAX` to a stop. Not at the start, crashed, in the air, past the finish line. Back within
`TURN_DONE_DEG` 25° (a full spin that comes round): normal driving at once.

**Turn-around** (`Spin.TURN`, `_spin_inputs`). Standing: legs at full lock (±30 units) and `TURN_SPEED` 2.5 m/s
(throttle `TURN_THR` 0.3 + `TURN_THR_GAIN` 0.15 per m/s below it, the brake lightly above it + 1 m/s): forward in D with
the lock towards the road's direction, reverse in R with the opposite lock (both rotate the car the same way). The
direction: the shorter rotation; more than 150° off, the side with more room for the forward leg. A leg ends when its
end of the car (both bumper corners), `TURN_LOOK` 1 m + the stopping distance further on, would leave the tarmac less
`TURN_EDGE` 0.5 m (the walls' limits less `TURN_WALL` 0.5 m when the car stands off the tarmac): brake, stop, the other
leg (a three-point turn on a 10 m road; more legs where it is narrower). The first leg is the forward one unless only
the reverse one has room. **Giving way**: a car on this road (the tactics' `rc.others`) behind it, faster than
`TURN_YIELD_V` 3 m/s along the road, that would reach it within `TURN_YIELD_T` 3 s: stand on the brake and wait
(`turn_wait`), never pull out across it. Within `TURN_DONE_DEG`: normal driving from where it stands (the stuck timer
from there, the rejoin captures the car: it merges onto the line within its lateral budget; yaw trim, understeer level
and lazy line reset).

**Tactics** while spun or turning (`AiTactics.update`): no path (a running one ends), no perception (as crashed / in the air); the
other AIs see the car through `rc.others` as a car on the road (pass it, follow it, stop for it).

**Stuck timer.** It stays the last resort but gives the turn-around its time: `TURN_STUCK` 20 s while spun or turning,
and for `SLIP_HOLD` 3 s after the last tick of a slide (so a spin does not count as stuck early).

| knob | value | what it does |
|---|---|---|
| `CATCH_SLIP_LO` / `CATCH_SLIP_HI` | 10° / 25° | body slip where counter-steering starts / is full; a slide caught too late → lower; normal cornering disturbed → raise `CATCH_SLIP_LO` |
| `CATCH_V` | 8 m/s | no catching below (walking pace: the geometric steering) |
| `SPIN_DEG` | 100° | moving this far off the road: spun, brake to a stop |
| `TURN_DEG` / `TURN_V` | 60° / 1 m/s | standing (below `TURN_V`) this far off the road: the turn-around |
| `TURN_DONE_DEG` | 25° | the turn-around (or a spin that came round) ends: normal driving |
| `TURN_SPEED`, `TURN_THR`, `TURN_THR_GAIN` | 2.5 m/s, 0.3, 0.15 | the legs' creep speed and its throttle |
| `TURN_EDGE` / `TURN_WALL` / `TURN_LOOK` | 0.5 m / 0.5 m / 1 m | a leg's room: inside the verges (off the tarmac: the walls' limits), this far ahead of the bumper + the stopping distance |
| `TURN_YIELD_T` / `TURN_YIELD_V` | 3 s / 3 m/s | wait for a car from behind arriving within this time (faster than this) |
| `TURN_STUCK` / `SLIP_HOLD` | 20 s / 3 s | the stuck limit while spun / turning / within `SLIP_HOLD` of a slide |

`verify/ai_spin.gd` (in `run_all.sh`; Viper, `STRENGTH_DEFAULT`, AL1), measured 2026-12-09:

| case | result |
|---|---|
| a: standing, turned 180°, straight (node 400, the middle of the 10 m road) | facing the road after 6.0 s, 3 legs, 0 shoulder / wall ticks, no recovery |
| a: standing, turned 200°, narrow (node 1040, 1.6 m from the left verge, before the right-hander) | 5.9 s, 3 legs, 0 shoulder / wall ticks, no recovery |
| a: as the first, another AI arriving from 120 m behind at 25 m/s | waits 2.2 s, 8.7 s, no contact, no recovery |
| b: yaw kick 211°/s at 20 m/s | caught (80° off the road at most, no spin), driving on above 10 m/s after 2.0 s |
| b: yaw kick 211°/s at 35 m/s | spun (120°), braked, turned round: driving on after 7.5 s, no recovery |
| c: a crash at 30 m/s rolled onto its roof | the crash mode resets it onto the road after 5.1 s (as the player's), driving on 2.1 s later, no recovery |
| d: turned round at 20 m/s, driving the wrong way | wrong-way driving 2.8 s (braking), facing the road after 8.2 s, no recovery |

The owner's logged AL2 hit, rebuilt (`verify/car_collision.gd`, the F512TR driven by the AI): extra rotation 11.2° (with
the catching; 25.5° without it, 86° before the softer face contacts, "Collisions" in docs/PORT_STATUS.md). The side push
on the rear quarter (car_collision c) still turns it 43° (before the catching 178°: the PIT unsettles it hard, it no
longer spins round).

## Measured (headless, `verify/ai_drive.gd`, strength 0.85, 2026-12-07; at 0.88 see "Speed profile")

Measured with the settings of then (strength 0.85, before the later driver changes); not repeated at the current
default `STRENGTH_DEFAULT`.

| | stage 1 | stage 2 | stage 2 + driver interface (direct control, steering fixes) | EXE grid (node 20) + rejoin, no start blend |
|---|---|---|---|---|
| Viper AL1 (start to the stop past the finish; since 2026-12-07 flat out over the line, 169.1 s) | 179.4 s, 0 wall ticks | 167.9 s, 0 wall ticks | 167.7 s, 0 | 164.2 s, 0 (164.2 before it) |
| Viper TR1 (one lap, standing start) | 51.0 s, 0 | 47.7 s, 0 | 47.8 s, 0 | 47.7 s, 0 |
| ZR1 AL1 / TR1 | 181.0 s / 52.4 s, 0 / 0 | 168.0 s / 48.7 s, 0 / 0 | 168.1 s / 48.7 s, 0 / 0 | 164.9 s / 48.7 s, 0 / 0 |
| ZR1 AL1 crest, nodes 320 ... 355 | 68 → 56 m/s (profile 56 at node 348) | 67.8 m/s through (profile ≥ 79) | 67.9 m/s through | 67.7 m/s through |
| all 8 cars × 16 tracks (128 runs) | 19248 s, 34 wall ticks, 0 recoveries | 18035 s (−6.3 %), 0 wall ticks, 0 recoveries | 18025 s, 0 wall ticks, 0 recoveries | 17762 s, 0 wall ticks, 0 recoveries; 88 rejoins after the start (mostly landings) |
| steering reversals Viper AL1 / TR1 | 62 / ? | 1095 / 408 | 45 / 20 (128 runs: at most 112, mean 57) | 47 / 19 (128 runs: at most 113, mean 58) |
| mean distance from the line (Viper AL1 / TR1) | 0.81 / 1.71 m | 0.16 / 0.18 m | 0.18 / 0.19 m | 0.19 / 0.27 m (to the reference: 0.19 / 0.25; TR1 merges 4 m from the grid) |

Corner minimum speeds, Viper (stage 1 lane line → stage 2 racing line; profile minimum in brackets): AL1 nodes
612 ... 635 33.1 (35.3) → 45.9 (46.8) m/s, 653 ... 670 39.6 (43.8) → 46.8 (47.3), 790 ... 812 39.0 (47.8) → 51.8
(52.3), 1196 ... 1226 29.0 (30.3) → 30.4 (30.8); TR1 114 ... 152 46.5 (47.3) → 52.4 (54.8), 426 ... 472 43.2 (43.8)
→ 45.3 (45.8). Lateral acceleration used at the apexes: 11 ... 14 m/s² of a calibrated 15 ... 18.

Stage 1 mid-corner analysis (Viper AL1): at the apexes the car was 1 ... 2 m/s under its profile, in the braking
zones 2 ... 3 m/s under it, and it used only 9 ... 11 m/s² (60 ... 70 % of the calibrated limit). Pedal experiments
(lane line): reaction lead 0.45 → 0 s: −2.8 s; throttle at zero error 0.4 → 0.7: −1.2 s; both −3.8 s. The calibrated
lateral limit itself is right from 20 m/s on (17.2 ... 18.0 m/s² for any slip criterion up to 30°) and too low only
below 20 m/s (9.3 at 15 m/s, really 15 ... 17). `strength` 0.85 costs 8 % corner speed by design (1.0: AL1 −5 s).

## Drive log (2026-12-09)

To see what the AI did and why, the player's drive log (README "Drive log", `W`, `--drivelog[=<path>]` or the physics
panel's checkbox; files in `user://`, macOS `~/Library/Application Support/Godot/app_userdata/NFSSE Reloaded/`) carries
the opponents too. Since 2026-12-09 (owner) it records whole races only, so every file holds its race start and replays:
armed, each race start (the race start, `R`, a new track, "Configure Race…") opens a new file; it ends at the finish,
`R`, "Cancel Race", a new track or car, or `W` (`#ev <tick> end reason=finish|reset|race_off|race_on|track|car|off`).
Every race start is logged in memory through the countdown (the pre-roll, dropped at the green light unless armed), so a
log armed during the countdown still starts at the race start (`#ev <tick> armed countdown=1 to_go=<ticks>` marks
when); armed after green it waits for the next race start.
Read only: the race is bit for bit the same with and without it. About 1.4 MB per minute.

- **Format**: the second line is `# format <n>` (`main.gd` `DRIVELOG_FORMAT`, now 2). The readers
  (`verify/replay_log.gd`, `replay_field.gd`, `tactics_log.gd`) check it first and refuse any other number or a log
  without it (format 1: recorded before 2026-12-29): such a log cannot be replayed, nothing is read. Format 2: the
  player's column `shift_ev` is the tick's shift event (0 none, 1 down, 2 up: what the car shifted on), not the key
  level (`shift_key`) of format 1.
- **Columns** (appended; the player's old columns stay first): `clock` (race clock before the tick's advance), `x z
  heading vx vz yaw height crashed` (the player after its tick, before the collisions), `p_state` (its exact state for
  the replay: base64 of float64, main.gd `drivelog_pstate`), `frame` (drawn frame of the lockstep; a new number = the
  opponents' `prepare()` ran before this tick). Per opponent, prefix `o0_`: `x z heading v vlat seg f lat line off_line
  ref` (place, speed, fractional node, lateral, the racing line there, the reference it steers to), `thr brk steer gear
  hold`, `kind` (as the AI lines show it: line / pass / alongside / merge back), `plan_t plan_car why` (the path's
  lateral at the car, the car it passes, the tactics' cap reason), `cap follow_cap target` (the tactics' cap, the follow
  cap, `target_at` = profile with the rubber band),
  `rb_k rb_gap strength grip power speed_f` (rubber band), `gap dlat closing rel` (the player against it: bumper gap
  along the road, < 0 overlapping; lateral player − AI; closing speed, + = the gap shrinks; `behind` / `rear` (its
  front behind the AI's centre: the AI owns its line) / `alongside` / `ahead`), `state` (exact, for the replay),
  `choice score_margin in_way` (the tactics' running candidate, the best other one's score against it, the car of the
  follow speed). Missing values are empty.
- **Events** `#ev <tick> <kind> key=value ...` (after the data line of that tick; `grep '^#ev'`): `start` (log start,
  `fresh=1` when nothing has ticked yet) and `restart` (a new opponent or strength during the race) with the opponent's
  exact grid place, random states and settings; `green`, `go o0` (the AI released), `plan` (every plan change: from ->
  to, target, car, why; followed by a `#path` line), `contact` (impulse, crash), `recover o0`, `reset player` (R or left the
  road), `finish`, `settings` (strength / rubber band / knobs changed during the race). `#cand <tick> o0 ...`:
  every decision of the tactics that had a choice, with its candidates (`AiTactics.cand_line`).
- **Traffic** (with road traffic only; without it the log is as before): `#trf <tick> <car>;<car>...` after the tick's
  data line, every traffic car within 150 m (along the road) of any racer: `t<n>:<model>:<dir>:<lane>:<state>:<f>:<d>:<v>:<vd>:<offset>`
  = its spawn number, +1 the player's direction / -1 oncoming, its lane (`<from>><to>` while changing lanes), `D` drive /
  `P` passing on the oncoming lane (`Pb` returning, `Pa` aborted) / `S` shaken by a hit (driving) / `W` wreck, fractional node, lateral (m right of the
  node line), world speed along its direction and across (m/s), its offset in the lane (evading, yielding). A contact
  with a traffic car names it `t<n>` (before: `?`). `verify/replay_field.gd` replays such a log (the whole field and the
  traffic, from the race start; see verify/README.md).
- **Marker**: key `Q` (only while recording; else "no drive log running") writes `#mark <tick>` (after that tick), a `#snap` line (plan, tactics and rubber band text) and
  a `#path` line, flushes the file and shows "Marker n set" at the top of the screen.
- **Path** `#path <tick> o0 kind=... pts=f:ref:line:v;...`: the path the AI steers to (`AiLines.path_samples`, 150 m in
  3 m steps): fractional node, its reference lateral, the racing line's lateral there, `target_at` there.

**Replay** (`verify/replay_log.gd`, see verify/README.md):

    Godot --headless --path . -s res://verify/replay_log.gd -- "<log.csv>" [--mark=<n>] [--window=5,5]

It rebuilds the race from the last race start before the marker and lets the real AI drive again against the player's
car, put on its logged state every tick, in main.gd's lockstep order. Tested 2026-12-09 (Viper vs Viper on AL1, race
simulation, a scripted player alongside, 23 ticks of light contact; a run with
`R` mid-race and free frame timing): the AI's state bit for bit equal on every tick, contacts included (the collision
gets the same states, so the same impulse). It stays exact as long as the AI's state is; a player crash (no crash body
on the puppet) or a settings change is reported as the point after which it is not guaranteed.

## Full field (2026-12-11)

A single race as the game's (race type 2): the player and the 7 other cars (`main.FIELD_CARS` without the player's car,
in the game's car order TSUPRA, LDIABL, P911, CZR1, F512TR, DVIPER, ANSX, MRX7), started by `--field`,
`--opponents=A,B,...` (2 ... 7 cars; one is a duel as `--opponent=`) or "Configure Race…" → "Single race" (one
strength and rubber band setting for all). `main.set_field` builds it; with 0 or 1 opponent everything is the
duel / time trial as before (checked: a duel drive log recorded with the code before this change replays bit for bit,
`verify/replay_log.gd` "EXACT").

- Grid (toolkit docs/EXE.md "Start grid", single race): car k of the race (0 = the player) on slot
  `Opponent.FIELD_SLOTS[k]` = 7, 6, 2, 3, 4, 5, 1, 0, node 32 − 2 × slot (one car every 2 nodes: the player last on
  node 18, slot 0 on node 32), lateral `TrackRoad.grid_lateral` as for Head To Head (even slots −w/2, odd +w/2; CY +w;
  TR3 even slots −w more); the racers 0 ... 1 m further in world z (random), the player not (`Opponent.put`; main.gd
  `_player_grid` moves the player there after every `CarModel.reset`, whose own place is Head To Head's node 20). The
  driver record's lane offset (`+0x33c`, the records by slot A ... H) is not used, as in the duel. AL1 / CY1 / TR1 /
  TR3: every place within 0.01 m of the doc's table (`verify/full_field.gd`).
- Lockstep (main.gd `_simulate`): per drawn frame every opponent's `prepare()`, then per physics tick the player's
  tick, each opponent's `ai.tick()` in race order, the collisions of every pair (`CarCollision.step`: pairs within
  `PAIR_NODES` road nodes first, 28 pairs at most) and each AI's `contact()` for its events; then the horns and sounds.
- Awareness (`Opponent.link_field`): each AI's tactics see every other racer (`rc.others`: the player and the other
  opponents), read the other AIs' published plans (`rc.peers`, docs/AI_RACECRAFT_DESIGN.md 5) and decide on their own
  tick phase (`rc.phase` = index mod `DECIDE_TICKS`). The horn still reacts to the player only. Rubber band: each
  opponent against the player, as in the duel.
- Sound and lights: no budget (owner 2026-12-11): every opponent has its own `CarSound` (docs/SOUND.md) with its
  engine / wind / tyre / horn voices and a one-shot pool in 3D (12 `AudioStreamPlayer3D` each, 84 for the field; its
  horn is its own car's sample) and real headlight beams with beam shadows within
  `CarLights.OTHER_SHADOW_DIST` of the camera. The positional
  shadow atlas got a finer last quadrant for it (docs/LIGHTING.md 1.5). Maps: the HUD map and the F4 debug map draw
  every car in its race slot's colour (car k = map slot k).
- Cost (headless, `verify/field_trace.gd`, 8 cars, 2026-12-27, Windows Ryzen 9850X3D): physics + AI + collisions 2.9 ms
  per tick on AL1 and 3.1 ms on TR1 (before the tables below: 6.1 / 6.0), of it the tactics' decisions about 1 ms (2.4
  per tick at 0.4 ms each; before: 3.1 ms). The game runs 30 ticks per second: at 60 FPS one tick every second frame.
  In the game (windowed, 5120x1440, Classic, no VSync, before -> after in the same session): AL1 144 -> 165 FPS, a frame
  with a tick 12.7 -> 9.6 ms, one without 5.4 -> 5.3 ms; CL1 T 116 -> 138 FPS, 14.4 -> 10.5 ms and 6.6 -> 6.4 ms; the
  first 10 s of the race on AL1 (6 opponents within 100 m) 137 -> 160 FPS, 13.3 -> 10.1 ms and 5.6 -> 5.4 ms. All times on
  the PC vary by up to 1.6 x between phases (cause not known): compare only runs made in turn.
- Tables: what the AI needs per node is computed once, the road's (`AiDriver.RoadTab`, in `TrackRoad.ai_tab`) for all
  drivers, the line's and the profiles' per driver at the end of `_load_profiles` (`_tables`; `line_tab` again when
  `offset` changes); a car's place on the road once per move for all AIs (`AiTactics.View`). They hold the very values of
  the expressions they replace, 64-bit where those were. `verify/field_trace.gd` proves it: every car on every tick
  against a trace of the old code; run it after every change that is meant to be only faster.
- Load: the 7 drivers'
  calibration, line and profiles about 26 s on AL1 the first time (per car 0.4 s calibration, 1.1 ... 1.5 s line +
  profile, 1.5 ... 2 s the two rubber band profiles; cached per track, car and strength afterwards; the minimum
  curvature line before the flights, the only car-independent part, is now shared: `_relax_cache`, 150 ms per car
  saved); from the second time on about 1 s (the disk cache, see "Disk cache" below). GPU cost (7 more cars with beams
  and beam shadows) not measured.
- Finish: cars past the line are no obstacle for those still racing, finished cars pull over and park side by side
  (see "Finish (open roads)").
- Race positions, laps and results (2026-12-11): `race_order.gd`, see docs/PORT_STATUS.md "Race order and results" and
  "Finish on circuits" above. A drive log of a field has a group `o0_` ... `o6_` per opponent, but
  `verify/replay_log.gd` replays only `o0` (the others are not rebuilt).

## Disk cache (2026-12-11)

`ai_cache.gd` (`AiCache`) keeps the static caches on disk: the calibration per car (`calibrate`, `top_speed`,
`cal_grip`), the minimum curvature line per track (`_relax_cache`), the racing line + speed profile and the two rubber
band profiles (`_base_cache`). Before an entry is computed it is read from disk, after it is computed it is written
(`warm_cached` reads it too, so the loading overlay passes disk hits like memory hits). Files:
`user://cache/ai/<code hash>/<kind>_<key hash>.bin`, one per entry, the value as `var_to_bytes` (floats bit-exact,
the float32 arrays as they are in memory), with a magic, an md5 of the payload and the key; a missing, truncated,
corrupt or wrong-typed file is a miss (computed, written anew), writes go through a temporary file and a rename.

- Key: md5 of the entry's inputs, exact values (the in-memory keys round them): the car's PBS dictionary (sorted JSON,
  full precision), the road data (`AiCache.road_hash`: positions, headings, slopes, right vectors, verges, barriers,
  surfaces, fences, modes, lanes), strength, keep_lane and for the rubber band profiles their strength, top speed and
  grip (from `rb_strength_ahead`, `rb_power_behind`, `rb_grip_behind`).
- Code hash (the folder): `AiCache.CACHE_VERSION`, the Godot version, OS, CPU architecture and the bytes of
  `AiCache._scripts()` (ai_driver.gd, car_model.gd, crash_body.gd, car_collision.gd, track_road.gd, race_end.gd,
  ai_cache.gd): any edit of them starts a new folder (old folders stay until "Clear AI cache"). An exported build
  hashes the `.gdc` binary tokens when the `.gd` text is not in the pack; if neither is readable the disk cache
  switches itself off. Raise `CACHE_VERSION` when results change through something not hashed.
- Same values: a profile's first backward pass reads the flights (`air`) the last built profile left behind, so an
  entry depended on what was built before it in that driver. Now a line + profile starts from no flights (as a fresh
  driver did) and a rubber band profile from those of the profile a cold load builds just before it (ahead: the
  base's, behind: the ahead one's), whether those came from a cache or not. A cold load's values are unchanged
  (AL1 + TR1, Viper + ZR1, stepped and in one go: all entries bit-identical to the code before); only a rebuild after
  a live strength change, or a driver moved to another track with the same node count, can differ from before.
- `--noaicache`: nothing read or written; `--aicache=<dir>`: another root (checks). Panel Driving → "Advanced: rubber band" →
  "Clear AI cache": deletes all files under the root and empties the in-memory caches.
- Size: AL1 with a full field (7 opponents + the player's calibration) 44 files, 311 KB; about 19 bytes per road node
  per car (line + profile 9, each rubber band profile 5), the calibration 3 KB per car. All 17 tracks × 8 cars at one
  setting: about 4.2 MB.
- AL1 full field (`--field --race --loadsteps`): 25.7 s cold, 1.0 s from disk (the track and the rest of the load).
- `verify/ai_cache.gd` (not in run_all.sh): AL1, Viper and ZR1 computed, then read back: all parts cached, every
  entry and a driver's line and profiles bit-identical; another strength is a miss; a corrupt and a truncated file are
  ignored and rewritten with the same values.

## Known limits

- The steering's speed term wraps in 32 bits (0x40e05, `fix_steer_overflow` off as for the player): some effective
  angles are unreachable at speed (gaps of 2 units); the driver holds one side of a gap until the pursuit asks for
  the other, so the front axle angle still jumps by 2 units now and then (47 times on Viper AL1).
- Flights are predicted from the node data only; the slope glitch at TR4 node 436 still caps one node at 55 m/s.
- Low-speed lateral limits are underestimated (slip criterion), so hairpins are taken slowly.
- Minimum curvature is not minimum time (no late apex, no use of the exit acceleration).
- The profile has no forward pass: the car accelerates as hard as it can; the steep uphill AL1 790 ... 810 costs it
  speed at full throttle (as it would the player).
- A car pushed hard off the road by a kinematic force (a scripted car that keeps moving into it) cannot be held by
  steering; the gravel exit only starts once the push lets go. An `offset` beyond the edges is clamped, not merged.
- Other cars: the tactics' limits are in docs/AI_RACECRAFT_DESIGN.md. A contact itself is handled by the rejoin (the
  reference follows the push and merges back).
- Rubber band neutral while the AI is behind: when it goes neutral (the player crashed, slower than `RB_PLAYER_STAND`
  2 m/s, or finished) the behind grip boost (`CarModel.grip_scale`) decays with `rb_tau` 0.5 s, so within about 1 s,
  while the profile blend falls back with the same k. An AI at an apex at the boosted profile may then be too fast for
  the grip left and run wide. A potential glitch, not observed in the game yet; deliberately left as is (owner
  2026-12-09).
- The opponent's model ignores live changes of the car material settings.
- Spin and turn-around ("Spin and turn-around"): the turn-around looks at the tarmac's edges and the cars arriving from
  behind on this road only (not at props, nor at a car standing beside it); the stuck timer (`TURN_STUCK` 20 s) is the
  fallback where both legs have no room (it would alternate between them). Cars arriving from ahead (driving the wrong
  way at it) are not yielded to. Only checked on AL1 (10 m roads; the wider TR roads are not checked: there a single
  forward leg may do).
