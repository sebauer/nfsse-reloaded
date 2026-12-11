# AI driver (stage 2)

Reloaded's own AI driver, not a port of the game's opponents (those are kinematic and slide sideways, see
nfsse-toolkit docs/EXE.md "Opponent AI", not yet in the `toolkit/` submodule; deliberately not ported). Stage 1: one opponent drives the track by itself with
the same physics as the player. Stage 2: a racing line over the full road width and a driver that holds the profile
through the corners.

- `ai_driver.gd` (`AiDriver`): the driver. Independent of main.gd's UI, usable headless: input = a `CarModel` on a
  `TrackRoad`, output = the arguments of the car's tick (throttle, brake, steering, shift key), decided per tick.
- `opponent.gd` (`Opponent`): one opponent in main.gd: its own `CarModel` + `AiDriver` + the car's 3D model
  (`CarMesh`: wheels, steering, suspension, brake lights), its skid marks (`SkidMarks`, as the player's) and its engine,
  wind, tyre and crash sounds in 3D (`opponent_sound.gd`, docs/PORT_STATUS.md "Sound"; the horn: `CarSound.ai_horn`).
- `car_collision.gd` (`CarCollision`): car-to-car collisions, opponent and player alike (docs/PORT_STATUS.md
  "Car-to-car collisions"); main.gd ticks both cars in lockstep for it.
- `ai_tactics.gd` (`AiTactics`, `AiDriver.rc`): the other cars: following, the right of way, passing, the horn
  (docs/AI_RACECRAFT_DESIGN.md). Idle while its car list is empty (driving alone is unchanged). It replaced the
  rule-based racecraft (`ai_racecraft.gd`, section "Racecraft" below), deleted on 2026-12-10.
- `verify/ai_drive.gd`: the headless check (in `verify/run_all.sh`; `--all` the 128 runs, `--behind` with the rubber
  band's behind boost forced on); `verify/rubber_band.gd`: the rubber band's;
  `verify/ai_start.gd`: the start grid and the start with the countdown; `verify/ai_line.gd`: the lazy line from the
  grid (see "Lazy line"); `verify/ai_tactics.gd`: the tactics with scripted and real cars; `verify/ai_gravel.gd`: the gravel
  exit (see "Gravel exit").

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

`strength` (default `AiDriver.STRENGTH_DEFAULT` 0.95 since 2026-12-08 (evening), the owner's tuning with the rubber band below (0.93 and briefly 0.92 earlier that day); 0.95 from 2026-12-07; briefly 0.98, was 0.88, 0.85; 0.3 ... 1) scales lateral and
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
  2 (e − L sin ψ) / L² (e = distance right of the line, ψ = heading left of it, L = 5 m + 0.5 s of travel, 8 ... 55 m;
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
in the last 300 m (65.4 → 64.9, was 63.3 → 63.3). Racecraft case i (`verify/ai_racecraft.gd`, deleted 2026-12-10: a car braking to a stop
on the AI's line from node 1029) now ends with 1 contact: the AI arrives 2 m/s faster (the crest at node 1060 no longer
caps the profile at 42.8 but 45.8 m/s), passes on the left, and the car, following its line through the S, moves left
into it (the known limit "a car swerving across the AI's side while it is alongside can still be hit"). Fixed the same day
by the squeeze rules ahead / behind ("Racecraft" → Squeezed): 0 contacts.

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

AL1 node 1419 (the racecraft lap's "understeer", see "Racecraft"): alone the cars are 1.3 ... 1.9 m outside the line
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
    `CONTACT_LIGHT_J` 4, since 2026-12-08) does not move the reference: the car holds its track (racecraft's "hold the
    edge", see "Racecraft"). During any contact and 3 ticks after, the yaw trim does not integrate (the push turns the
    car, not its tyres: the trim held the steering against a side push and turned the car onto the shoulder when the
    contact ended);
  - the first tick on the ground after a flight of `REJOIN_AIR_TICKS` 4 or more (shorter hops do not count) or a
    crash, when it put the car more than `REJOIN_TRIGGER` 1 m off: after a flight only what the flight moved the car is
    taken over (its error to the reference at the take-off stays to be pulled back), after a crash all of it;
  - a change of `offset` (and racecraft's plans, `rc_jump`): the reference stays where it is and merges to the new one.
    Racecraft's merges are bounded (2026-12-09, owner's log AL2 381 ... 392, see "Racecraft", "Merge back"): they never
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
a comparison): the reference's base (what the rejoin works on top of, like a racecraft plan's lateral) is a constant
road lateral `lz_t`, the side the car is on. A window before the first node that needs the line blends it onto the
line + `offset`: r = (`lz_t` − line) × (1 − q), q the rejoin's quintic 10t³ − 15t⁴ + 6t⁵ over the window (no step in
place, direction or curvature at either end), its length from `REJOIN_ACCEL` 2 m/s² at the speed the car will have at
that node (as the rejoin: max(v, 20) × √(5.77 |move| / 2), 30 ... 400 m), ending exactly at that node. The window is
predicted every tick (racecraft sees the planned path, `_ref_base`) and fixed once the car reaches its start. The speed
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
- when a racecraft plan ends (`_set_plan` → `lazy_resume`): its lateral (a pass stays in its lane; a plan that starts
  ends the lazy base, the jump goes into the rejoin as before);
- from the line (every `LAZY_CHECK` 6 ticks, no merge running): where the line's sweep across is slow enough that the
  reference runs out within `LAZY_RUN` 2 m at `REJOIN_ACCEL` (the side is that run-out, the rejoin takes the
  direction over: no step);
each only when the window starts at least `LAZY_HOLD_T` 2 s of travel (at least `LAZY_HOLD_MIN` 30 m) ahead. Contacts,
flights, gravel exits: the rejoin works on top of the lazy base as on the line. Past the finish line the base is the
line again.

**Held up** (2026-12-08, the rules above; `verify/ai_racecraft.gd` (deleted 2026-12-10) against the same driver): n passes the slower car
(before: followed it to the end), n faster passes later (12.1 m ahead at the end instead of 27.3 m: it plans a pass as
soon as it is held behind the car, the first ends while the car pulls away again), r new, e's two cars moved to the
middle (the old setup left room, which the AI now takes; the numbers are the same as before), m (the AI behind the car
cutting across) v min 44.0 → 44.2 m/s, 8 → 11 light contacts (impulse max 0.62 → 0.65), brake max 51 as before. a, b,
c, d, g, h, i, j, k, l, o, p identical, f defend on one move more (11; at the end, the attacker back in front). Driving alone (`others` empty) is untouched.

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
0.27 m), air ticks 206 → 192 (the small hops before the window). `verify/rubber_band.gd`, `verify/ai_gravel.gd`,
`verify/ai_racecraft.gd` pass (o now measures the distance from the AI's own path, the line or its held side).

Two equal cars from the grid (CY1, LDIABL against an `AiDriver` LDIABL from the player's place, `verify/ai_racecraft.gd`'s
diagnosis setting): both now keep their lanes abreast for 42 s (before: 76 contacts in the first 10 s, merging onto
the same line); at the kink 520 ... 545, where both lines go to the player's side, the AI alongside on the inside keeps
its side (alongside rule) and lifts and brakes for its tighter path (83 → 79 m/s), then follows.

## Gravel exit (2026-12-08)

Owner (in the game): an AI put onto the shoulder (a contact, a landing) did not leave it as fast as it could but took
it as part of its new path. Cause: the capture after the disturbance planned the merge from the car's place on the
shoulder back to the line with the gentle `REJOIN_ACCEL` 2 m/s² over up to 400 m, and nothing checked whether that path
ran off the road; the shoulder (`CarModel.shoulder_surface`: AL1 and most tracks grip 0.8 and 15 × the drag, TR1 20 ×
the drag, AL3 grip 0.3, tracks from 4 on grip 1.2) costs up to 17 m/s at 220 km/h.

- Every capture of the driver's own (`_capture`: start, recovery, contact, landing, crash, `offset`) checks its merge
  every 3 m (`_path_off_road`) against the road (racecraft's `rc_jump` since 2026-12-09 only the car's own place: a
  racecraft merge that starts on the tarmac is kept on it instead, see "Racecraft", "Merge back"): the reference's centre at least `EDGE_MARGIN` 1.0 m inside the verges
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
  by the shortest way). In practice it binds only for an `offset` beyond the edges: the line and racecraft's targets
  lie within `lat_lo` / `lat_hi`, the squeeze target within the edges.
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
car) lets squeezed cars and the clamp use the tarmac up to the verge line.

| constant | default | meaning |
|---|---|---|
| `EDGE_MARGIN` | 1.0 m | the reference's centre at least this far inside the verges (clamp; exit trigger; racecraft's squeeze target) |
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
instead of about 440 m, so the player still sees it. The steering keeps following the line; the run-off is not
planned around (it may hit a wall there, accepted by the owner). `finished` = past the line and below 0.5 m/s, or
stuck / crashed / turned round there (the timers that trigger a recovery before the line just end the run past
it: no recovery loop after the finish), or off the end of the road data (`RaceEnd.left_road`; until 2026-12-09 that
one still recovered: back onto the road two nodes past the furthest point, i.e. to the end again).
An AI that ends up beside the road past the finish line is not reset either (owner's decision 2026-12-09: ignored; the
finish grip keeps it on the road in practice).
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
and the planned speeds, never a speed write. Racecraft plans with the same speeds and limits (`target_at`, `lat_eff`,
`brake_eff`, `v_curv_eff`, `vtop_eff`; see "Racecraft" → Under the rubber band).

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
  driver, and the opponent's `strength`. main.gd's game panel, section "Opponent / rubber band": a slider each, "Reset
  to defaults", a status line. Strength and the three profile knobs rebuild the profiles (`AiDriver.rebuild_profiles`:
  the car drives on, the line is the same) once the slider is released or after 0.4 s without a change; a new value
  costs a build (cached afterwards): AL1 about 1 s for a new grip / power / ahead strength, 3 s for a new strength (the
  base line too). The others act at once. Not saved: bake values found there into the `RB_*` constants.
- F3 debug text (`rubber_text()`): one line "Opponent rubber band: gap, (neutral), k, strength (effective), grip ×
  (CarModel.grip_scale), speed × (cap factor, cap in m/s), power ×, car ±% vs <player car> (strong s)".

| knob (constant = default) | default | meaning |
|---|---|---|
| `rb_dead` (`RB_DEAD`) | 20 m (was 30, 50) | dead zone either side of the player: no effect |
| `rb_full` (`RB_FULL`) | 250 m (owner's tuning 2026-12-08, was 180, 150, 250, 300) | full effect from this gap on (smoothstep between) |
| `rb_tau` (`RB_TAU`) | 0.5 s (owner's tuning 2026-12-08, was 1, 2) | filter time constant: larger = calmer, slower reaction |
| `rb_strength_ahead` (`RB_STRENGTH_AHEAD`) | 0.19 (owner's tuning 2026-12-09, was 0.18, 0.15, 0.12) | ahead: strength lowered by up to this (0.95 → 0.76; at least 0.3): corners and braking |
| `rb_speed_ahead` (`RB_SPEED_AHEAD`) | 0.12 (owner's tuning 2026-12-08, was 0.18, 0.20, 0.18, 0.12, 0.10) | ahead, equal cars: target speed capped at up to 12 % under the top speed (straights) |
| `RB_SPEED_STRONG` | 0.08 | ahead, s = 1: the cap this much stronger (was the absolute 0.20 against 0.12) |
| `RB_FAR`, `RB_SPEED_FAR` | 800 m, 0.15 | ahead: from `rb_full` to `RB_FAR` the cap drops by up to 0.15 × s more |
| `RB_PERF_FULL` | 0.15 | performance advantage of the opponent's car for s = 1 |
| `rb_grip_behind` (`RB_GRIP_BEHIND`) | 0.13 (owner's tuning 2026-12-08, was 0.12, 0.08; replaces `RB_STRENGTH_BEHIND` 0.95) | behind: grip up to +13 %, the behind profile planned for it |
| `rb_power_behind` (`RB_POWER_BEHIND`) | 0.12 (owner's tuning, was 0.08, 0.25, 0.15) | behind: up to +12 % engine force on straights |
| `RB_POWER_LAT` | 0.3, 0.6 | straightness ramp for the power (share of the lateral limit used by the curve ahead) |
| `RB_PLAYER_STAND` | 2 m/s | the player slower than this: neutral |

The defaults are the owner's slider values (2026-12-07 tuned live at strength 0.88; retuned 2026-12-08 with the
default strength `STRENGTH_DEFAULT` 0.95: `rb_full`, `rb_tau`, `rb_strength_ahead`, `rb_speed_ahead`, `rb_grip_behind`). Tuning (try it live in the panel section, then bake the values into the constants): the AI never comes back from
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

## Racecraft (2026-12-07)

**History.** This section describes the rule-based racecraft (`ai_racecraft.gd`, class `AiRacecraft`, checks
`verify/ai_racecraft.gd`). The rebuilt tactics (`ai_tactics.gd`, docs/AI_RACECRAFT_DESIGN.md) replaced it, and it was
deleted on 2026-12-10 (its rules: docs/AI_RULES_AUDIT.md). The section stays as the record of what was tried and
measured; its code names no longer exist. What carried over unchanged: `rc.others` / `rc.players`, the follow speed's
constants (`FOLLOW_*`), the horn, `held_back()` (the follow cap part) and the geometry helpers.

Reloaded's own (`ai_racecraft.gd`, class `AiRacecraft`, one per driver: `AiDriver.rc`). Owner: "Die KI soll
natuerlich ihre Linie anpassen und Kollisionen vermeiden"; speed has priority over the exact line. The game's
opponents (toolkit docs/EXE.md "Opponent AI": lane bins, follow speeds, overtaking by lane change, blocking) are not
ported; only the horn follows the game. `rc.others` = the other cars on the road (main.gd: the player; written for
a list, so other opponents, traffic and the police can be added), `rc.players` = the ones the horn reacts to. With
`others` empty nothing of it runs: `ai_drive` / `ai_start` give the same numbers as before (below).

**Perception** (per tick, before the inputs): every other car within `LOOK_BEHIND` 80 m ... `LOOK_AHEAD` 200 m along
the AI's line (circuits wrap): distance along the line, lateral place (m right of the node line), speed along the
road, half width across and half length along the road (the `.PDN` crash box turned by its heading), bumper gap.
The distance comes from a continuous coordinate (`TrackRoad.along_f`, since 2026-12-09) for both cars: the place along
the centre line whose normal, interpolated between the two nodes' normals, passes through the car. `node_f` (the
driver's coordinate: steering, profile, rubber band; unchanged) measures against the node's own heading, which changes
in steps, so a car beside the centre line jumped at every node crossing in a corner by its lateral × the heading step:
AL2 0.26 / 0.53 m at 3 / 6 m, TR1 0.11 / 0.21 m (verify case cf, a whole lap at 40 m/s; an earlier measurement in a
race: AL2 up to 0.38 / 0.49 m). Those jumps reached the gaps, the speed the follow cap derives from the gap's change
(AL2: through `FOLLOW_VF` up to 0.9 / 1.9 m/s off at 3 / 6 m for one car) and the alongside / behind classification
near its limits (the earlier measurement: the derived speed up to 2.7 m/s off, 15 ... 78 flips per 30 s, up to 10 extra
plan changes). With `along_f`: below 0.003 m per tick, speed error 0.01 m/s. Two cars abreast are now level to rounding: `_blocker`
takes the running plan's car among cars within `LEVEL_TIE` 0.01 m (case r re-planned its pass 4 times without it).
For a car ahead also its lateral place where the AI will reach it (`lp`): its lateral speed (since 2026-12-08 from the
change of its lateral place since the last tick, × 30 / 1.25 as positions advance 1.25 × v; from its velocity across
the node line only when it was not seen last tick or jumped by `LAT_JUMP` 1 m or more: the node's heading changes in
steps, so the velocity across it spiked by about 0.9 m/s for one tick at node crossings, enough to flip a pass to the
other side; positions advance 1.25 × v) for the time to the meeting, at most `PREDICT_T` 1.5 s and `PREDICT_MAX` 3 m, kept on the road. A
player driving the racing line swings across the road (AL1: 7 m within 500 m); without this the AI chose the side the
car was moving to. And the stretch it can be in then (`lo` ... `hi`): from where it stops if it ends its move now (its
lateral speed² / 2 `LAT_STOP` 15 m/s²) to `lp`. Gaps, the corridor test and the clearance are taken against that stretch
(a car without lateral speed: its place). Without the cap and the stretch, a lane change (3 m in about 1 s) was
predicted 3 ... 8 m further on: the AI chased the side the car moved to, and when the car stopped it found itself on
the wrong side, too late.

**Plans.** A plan is a target lateral in road coordinates (`plan_t`, constant over the plan; a pass is a
shifted racing line instead, see "Passing": `plan_t` is then the side's target near the car, for the display and the
bounds; a defence is the racing line held at `plan_t` where it would leave the defended side, see "Defending"). While one runs, the
reference the steering follows is that lateral instead of the racing line (`shift_at`: the shift from the line,
its slope for the pursuit's heading error and the curvature difference for the feed-forward: the reference's own
curvature is the one of the path at that lateral, `k_lat`). Every change (start, new target, end) hands the jump of
the reference at the car to the rejoin (`AiDriver.rc_jump`, the quintic merge of "Rejoin") with the lateral budget
`MOVE_ACCEL` (3 m/s²; `SIDE_ACCEL` 6 for moves away from a car alongside; a pass as hard as it must be, below). Why not `offset`: `offset` is relative
to the racing line, and the line swings over the whole road on the straights (AL1 nodes 470 ... 560: +3.3 to −3.7
m), so a constant offset does not hold a place beside a car; `offset` is still added under no plan.
**Merge back** (owner's log 2026-12-09, AL2 381 ... 392: the player passed on the right, the AI alongside left of its
line at the right edge; at the alongside plan's end the line swept to the left edge while the merge's shift (≈ −5 m)
decayed slowly, so line + shift ran 7.5 m left; `_capture` saw a merge path off the road and made it a gravel exit,
which is never clamped: the AI went off the tarmac at 35 m/s into the barrier, 35 → 25 m/s). Since then:
- `rc_jump` hands the jump against the old base (`_rejoin_at(f, da, dm)`: the running merge's bounded shift) and
  `_capture(..., racecraft = true)` makes a gravel exit only when the car's own place is off the road (`_off_road`);
- every racecraft merge is bounded by the tarmac (`_edges`, `EDGE_MARGIN` inside the verges) where it would leave it;
- a plan's end (`_set_plan` to no plan: pass, alongside, defend, tuck-in, push) is a **merge back**: it never goes
  further from the line than the lateral it starts at (`rj_x0`, the quintic's own overshoot included): where the line
  sweeps away from the car's side the reference holds that lateral (along the road, its curve `k_lat`) until the line
  arrives, then follows the merge / the line. Never towards the gravel; the gravel stays only for blocked-road stage 2
  and a car already off the tarmac (gravel exit, unchanged);
- the speed plans along the held path: `_merge_cap` (`AiDriver.merge_held`) limits it by the held lateral's curve as a
  plan's path cap does (`why` "merge");
- `SIDE_REARM_T` 1 s: an alongside plan that ended with the car ahead and pulling away (faster than the AI) does not
  start again against the same car for this long while it stays ahead and faster (the log flipped alongside / merge
  back 6 times in 13 ticks: its lateral speed towards the AI crossed `LIGHT_VLAT` back and forth). Overlapping bumpers
  again (`BEHIND_GAP`) are alongside at once (rule 3 unchanged).
- Found (plan paths): the side / beside paths (`_pn` "pr") are clamped to `_edges` (tarmac − 1 m), pass candidates to
  `lat_lo` / `lat_hi` (verge − `LINE_MARGIN`), the constant-lateral side and squeeze lanes to `_room` / `_edge_room`
  (tarmac), defend to `_room`; only blocked-road stage 2 uses the walls (`wall_edges`). "Clamped to the road" meant the
  tarmac there; the merges between plans were the unclamped part.
- Replay of the owner's log after the fix (`verify/replay_log.gd`, marker 1, ±4 s): no flip back (plan changes in the
  window 3), the AI at most 3.3 m left (tarmac edge 4 m, verge 5 m), no shoulder, no wall; its speed still drops to
  24.6 m/s (log 25.0): after evading the player's cut across its nose it moves out at about 6 m/s across, the held
  reference turns it with the road at the outside of the right-hander's exit, and the throttle's friction circle
  (`THR_U0` / `THR_U1`) lifts for about 0.6 s with the front sliding. Open (owner): start the hold where the car's
  outward motion can be stopped (lateral speed aware) instead of at its lateral.

**In the air, crashed, at the start** (`hold`, launching) racecraft does nothing: no perception, no moves, no cap.
A plan running then (since 2026-12-09):
- over a **hop** of fewer than `REJOIN_AIR_TICKS` 4 ticks in the air it **stays**, frozen: the reference keeps the
  plan's path, and on the ground the plan goes on. The driver captures nothing after such a hop ("Rejoin"), so the
  plan must not go either;
- in a **real flight** (from the 4th tick), a crash, or at the start it **ends like every plan** (`_set_plan`): the
  reference merges on from where it was to the line, a defence sets its lock (`_def_lock`: one move per attack), the
  lazy line may keep the side. The driver's rejoin then takes the car back from where it comes down, as before (after a
  flight what the flight moved it, after a crash all of it, beyond `REJOIN_TRIGGER`).

Before, any tick in the air dropped the plan directly (`plan = NONE`, no merge): a 1 ... 3 tick hop during a pass
snapped the reference to the racing line (case x: 1.5 m in one tick), and since no capture follows a hop the next pass
plan merged from the line instead of from the car, i.e. first towards the car being passed; a defence dropped that way
skipped its lock. `verify/ai_racecraft.gd` x (the pass of case a, the AI forced into the air for 2 / 6 ticks with the
pass path 1.5 m off the line): the plan stays / ends, the reference at the car moves at most 0.27 / 0.12 m in a tick
(the path's own slope; before 1.51 / 1.78 m). Kinds:
- **pass**: the racing line, pushed beside the car ahead only as far as the margin needs, until `RETURN_GAP` 4 m +
  `RETURN_T` 0.3 s × v past it, then back to the line (see "Pass path" below; on a
  full-throttle stretch it keeps the pass lane until the window before the next corner, see "Lazy line");
  ended early when the car is no longer slower, pulls away (more than `PULL_DV` 0.75 m/s faster than the AI and not
  alongside; since 2026-12-08) or the room runs out before the AI is alongside.
- **side** (alongside rule): a car beside the AI whose bumpers overlap the AI's within `SIDE_LONG` 3 m (or a car ahead in
  a lane beside that will within `SIDE_SOON` 1 s; a car in the same lane ahead or behind is followed or passed, not
  alongside). A car **behind** counts only once its front reaches the AI's **centre** (**owner's rule 1, 2026-12-09: the
  car ahead owns its line**; `_owns`, with `OWN_HYST` 0.5 m hysteresis while an alongside plan against it runs). Before
  that the AI is ahead: no alongside limit from that car at all, no move away from it, no prediction of its move, also
  at the start; the AI stays on its line and on the throttle, a contact is the other car's business. A pass target
  (`_pass_beside`, `_try_pass`) still keeps its clearance to such a car: the AI never steers into it. Until 2026-12-09
  it counted from the bumpers overlapping (owner 2026-12-08), and the prediction of its move made the AI evade: case oa
  (owner's situation A: a follower a bit faster moving to the inside of AL1 604) 6.1 m to the outside at node 628, v min
  40 instead of 47 m/s; case ob (situation B: the AL1 start, a car close behind to the right, slightly overlapping) the
  alongside plan for the whole 15 s, 1.17 m further left. Both now on the line as alone. Before 2026-12-08, a follower a little to the side
  counted from 3 m back (or 1 s of closing), and its place became a static limit over the next 20 ... 60 m: where the line
  swept towards its side (the inside of a corner) the AI held a constant lateral away from it, up to 7 m off its line onto
  the outside (in game, AL1 about 604; case u). The reference over the next 1.5 s of travel must keep `SIDE_MARGIN` 0.6 m to it
  on the side the AI is on, against where that car **will be** (`_bound`: the nearer to the AI of two guesses, its
  lateral speed across the road, or the racing line's sweep at its offset + its lateral speed against that sweep; at
  most `PREDICT_T` of travel / `PREDICT_MAX` across, on the road) over the stretch it stays alongside (`_along_x`, from
  the speed difference; at most the 1.5 s). If the line or a plan would go closer, and that car is the only one beside,
  the AI takes a **side path** (owner 2026-12-08: as close to its racing line as it can): the racing line pushed away
  from the car just as far as that limit + `SIDE_EXTRA` 0.3 m needs, where it is needed, back to the line after the
  stretch (a pass path's smooth max with `SIDE_SOFT` 1.5 m; `_side_path`, `Plan.SIDE` with a path, rebuilt every tick
  from the car's place then, at most to the tarmac's edge). Before, the target was a constant lateral over the whole
  stretch: up to 11 m off the line through AL1 604 ... 680 for a car alongside on the inside (and a path cap from that
  lateral's own curvature, 36 ... 43 m/s; case u beside). With cars on both sides, or squeezed, it is still the nearest
  constant lateral that keeps the margins (+ `SIDE_EXTRA`), only ever away from the car; it ends when nothing is beside. The check uses the place the reference merges to (the plan's target or the line;
  a merge has no overshoot), so a running merge does not trigger new moves; the "soon" test counts only a closing
  car ahead (slower than the AI). A plan only ends (back to the line) when the line keeps the margin.
- **tuck-in** (owner's decision 2026-12-09, the rest of the owner's log marker 2; speed has priority): **really
  alongside** one car (rule 3: its front at the AI's centre or further, bumpers overlapping; not squeezed, not a blocked
  road) whose place the AI's own line needs in a corner ahead, the AI drops in **behind** it instead of holding a side
  path far off its line. **Never on a straight** (owner, after the CY1 start: "why would it lift at all when I am beside
  it on a straight?!"). `_tuck_check`, every tick while no tuck-in runs, for no plan, the side path, or a running pass
  (not a blocked-road pass, not once past): the side path the alongside rule would hold if the car stayed alongside for
  the next `TUCK_LOOK_T` 4 s (at most `TUCK_LOOK_MAX` 400 m; `_side_build` over that stretch, its prediction of the car)
  must **really cost speed in a corner** (`x_dead`): more than `TUCK_OFF` 2.5 m off the line at a node where the line
  itself bends by `CORNER_K`, the path's curve limit there (`v_curv_eff`) more than `TUCK_DV` 3 m/s below the speed the AI
  would do there on its line: from its speed now at full throttle (`_full_acc`, as the gain check), under `target_at`. A
  lane change or a sweep of the line at full throttle costs nothing, and at a start the AI is far below any curve limit
  (no launch special case). Until then any bend of 2e-4 1/m more than the line's counted as a corner: the lane change
  from the grid lane to the line (CY1, CL2: lift at 1 ... 3 m/s, the launch's revs lost), or the kink where the
  prediction of a drifting car ends (AL1 235: brake at 65 m/s on the straight).
  Not when the AI **wins the place** anyway: faster than the car, its centre passes the car's front by `OWN_HYST` (rule 1)
  before `x_dead` at the speeds now. **As late as possible**: the car's rear must be `TUCK_GAP` 1 m ahead of the AI's
  front where the path leaves the line (the last node before `x_dead` under `TUCK_LEAVE` 0.5 m off; a path already off the
  line: `x_dead`) or at the braking point of the AI's own line (both cars brake from there: no drop-back), whichever is
  first. `_tuck_need`: the deceleration that takes, both cars at their speeds now, neither above the AI's own target at a
  node. Below `TUCK_LATE` 0.7 of what off the throttle (`TUCK_LIFT_A` 1 m/s²) plus the minimal brake (`TUCK_BRAKE` =
  `SQUEEZE_BRAKE` 0.2 of the pedal × the strength's braking) give, the AI stays **flat out beside the car** (`later`);
  above all of it dropping back no longer fits (`heavy`): the side path as before.
  Started (`tucks`; 1.7 s before the turn-in in case tk, less the further the car is ahead): a running pass is aborted for
  it (an abort: `_strict`, then the side path); `_tuck_step`: the cap 2 × `SQUEEZE_LIFT_DV` below the AI's speed with the
  pedal limited to `TUCK_BRAKE` (`rc.cap_add`, `AiDriver.inputs`; never less than what the profile itself asks for) until
  the car gets clear by itself at the speeds then, by `TUCK_FREE` 1.5 × the way left; then the throttle again, and back on
  the brake only when it takes `TUCK_LATE` again (no on / off flicker). Up to the place it must be behind by, the curve
  limits of the side path beside that car do not cap the speed (`_path_cap`: it is not driven into the corner). Done
  (`tucked`) once the car's rear is `TUCK_GAP` ahead of the AI's front: the
  alongside rule lets go (`BEHIND_GAP`), the AI merges onto its line and follows (the follow cap), no pass of that car
  for `PASS_COOL_T` 3 s. It ends without getting behind when the car is gone or the road blocked, the AI is ahead by
  rule 1 after all, the car's lead grew less than `TUCK_PROG` 0.25 m in a `TUCK_PROG_T` 0.5 s and it is not pulling away
  by `TUCK_PROG_DV` 0.5 m/s (a car that slows with the AI stays alongside: the lift would only cost speed), or after
  `TUCK_MAX_T` 4 s; then no new tuck-in against that car until it is no longer really alongside (**one decision per
  alongside episode**, no flip-flop with the side path). `tk_why` says why it did not start / how it ended. Cases tk, ts.
  **Squeezed** with no room left (against the verge; owner's rules 2026-12-08, second version): the target is the edge
  of the tarmac (`_edge_room`: `EDGE_MARGIN` 1 m from the verge over the next 60 m, a little more than the usable
  range), never the gravel; the AI keeps its line as long as it can and moves aside only as above. Then per car beside:
  **AI ahead** (its front bumper ahead of that car's centre: the centre distance along the line, after the AI's own move
  of the tick, below the AI's half length along the road): it claims the place, stays on the throttle, no cap, no lift,
  no brake; a contact is accepted (the driver keeps its reference through it, see "Rejoin"). **AI behind** (its front at
  or behind that car's centre), and that car takes some of the AI's place at the edge now or `SQUEEZE_T` 0.5 s later at
  its own lateral speed (else: hold): a **light** squeeze (it moves across towards the AI slower than `LIGHT_VLAT` 2
  m/s, its speed within `LIGHT_DV` 4 m/s of the AI's, the predicted normal impulse of a centred side hit, 1.1 × that
  speed / (1/m + 1/m), below `CONTACT_LIGHT_J` 4; the crash is 20): lift (`rc.cap_brake` 0: the cap
  `SQUEEZE_LIFT_DV` 1 m/s below the AI's speed takes the throttle off, never the brake); a **strong** one (a fast
  cut-in, not level), or a lift that has not cleared it after `SQUEEZE_LIFT_TICKS` 15: a minimal brake impulse, the
  pedal at most `SQUEEZE_BRAKE` 0.2 (Viper about 2 m/s²) for at most `SQUEEZE_BRAKE_TICKS` 6 (0.2 s) per squeeze, then
  lift again. The lift and the impulse limit only the braking for racecraft's own cap: where the profile itself asks
  for the brake (a corner or the stop ahead; `inputs()` computes the pedal for the profile's target without the cap)
  that pedal stays, the squeeze may add to it but never takes it away (2026-12-09; before, the lift replaced it
  whenever the cap, 1 m/s below the AI's speed, was below the profile's target, i.e. while the AI followed its profile
  within 1 m/s through a braking zone: it ran about 1 m/s over the profile, the brake on and off; `verify/ai_racecraft.gd`
  y). Bound: one squeeze (squeezed ticks less than `SQUEEZE_RESET` 30 apart) costs at most `SQUEEZE_LOSS` 3 m/s
  below the AI's speed at its start; there it holds. The follow cap does not brake for such a car either (below). Until
  this version a strong squeeze braked to the other car's speed − `SQUEEZE_DV` 2 m/s (gone) and the AI counted as ahead
  only once fully past (centre distance ≤ −its half length): case i (a car swerving into the AI as it passes, its nose
  already 1.5 m past that car's middle) braked 42 → 39 m/s, stayed alongside longer and was hit. `rc.sq_holds`,
  `sq_lifts`, `sq_brakes` count the ticks. Passes and evasions never target the gravel (their candidates lie within the
  usable range).
- **defend**: see below.

**In the way** (`_blocker`, `_hits`): the nearest car ahead that the planned path runs into. The path (the plan's
target or the line, the running merge included) is taken where the AI will be when its front reaches that car's rear
(`_meet`: line metres = bumper gap × v / closing speed, closing at least `CLOSE_MIN` 1 m/s; since 2026-12-08 the gap less
`HIT_GAP` 1 m and one tick of the AI's own travel, the gap is seen before its move, and with `MEET_ACCEL` 2 m/s² of
speeding up while the AI is below its profile; the pass merges are planned to be done by that place too) and on over the
stretch it is alongside (at most `OVERLAP_MAX` 60 m, every 6 m), against the car's `lp`: in the way when closer than
both half widths + `CORRIDOR_MARGIN` 0.5 m. A running pass merge that is done by then is a way out, not an obstacle
(before: the path was taken at the car's place now, merge included, so an unfinished merge counted as blocked).
Since 2026-12-08 a car close ahead (bumper gap within `SIDE_LONG` 3 m) that the AI is not closing on (by `CLOSE_MIN`:
following at its speed, so there is no meeting ahead to predict for) and that does not move across towards the AI
faster than `BESIDE_VLAT` 1 m/s counts with its place now and `PASS_TOL` 0.2 m between the sides instead of its
predicted stretch: a rear-end threat only where the path runs into it; beside it the alongside rule keeps the margin
and the AI may speed up. Before, a pass from tight following (case n) moved beside the car's predicted place, the car
drifted towards it at about 0.4 m/s (it follows the swinging line), its stretch came within the corridor again, and
the follow cap held the AI at the car's speed for the rest of the case.

**Passing.** The car in the way is passed when it is slower by `PASS_DV` 1.5 m/s than the AI's own profile at its place
and (since 2026-12-08) than the AI itself, i.e. the AI is really closing; held back behind it by the follow cap (the cap
within `HELD_DV` 0.3 m/s of its speed: following tight) the profile alone counts. And the gap closes within
`PASS_TRIGGER_T` 3 s or is below `PASS_TRIGGER_GAP` 29 m + `PASS_TRIGGER_GT` 0.5 s × v (the old 25 m + following gap,
unchanged when the following gap went). Before 2026-12-08 only the profile counted: on a full-throttle stretch it is the
top speed, so an accelerating player pulling away looked slower (CY1, see "Pass only when closing" below). Candidates:
left and right of every car in the pass window (to `RETURN_GAP` past the car at the planned closing speed, at most
`PASS_WINDOW_MAX` 400 m), `PASS_MARGIN` 0.5 m (1 m until 2026-12-08) beside its `lp`; valid when inside the usable range (`lat_lo` / `lat_hi`:
the verges less half a car + 0.3 m) over the whole window, within the alongside limits of the cars up to `SIDE_LONG` +
`SIDE_PASS` 2 m (a little wider than the alongside rule's, else the rule and the pass took turns at the edge of 3 m),
`PASS_MARGIN` from every car in it and not in front of a faster car coming from behind on that side within 2 s.

**Start, end and abort of a pass (owner's log, 2026-12-09).** Two markers in a drive log
(`drivelog_TSUPRA_AL1_20261209_160114.csv`, replayed bit-exact with `verify/replay_log.gd`) showed passes that cost
speed without gaining a place. Causes and rules since then (`ai_racecraft.gd` header, "Passing"):
- **Marker 1** (a car that had just passed the AI, 1.5 m/s slower for a moment): `_try_pass` started a pass at
  1.51 m/s more than the car (`PASS_DV` 1.5), 3.2 s after being passed; the pass held the constant lateral the car's
  place at the start asked for while the line swept 12 m and the car followed it: the AI 10.4 m off its line, level with
  the car's rear, never gaining; then held up behind it, held-up passes at 0.8 and −0.7 m/s. Now: a new pass that is not
  held up needs the AI `PASS_CLOSE_DV` 2 m/s faster than the car (the profile test stays `PASS_DV`); a car that has
  just passed the AI (got ahead from behind: its rear past the AI's front) or whose pass was aborted is `_strict`
  while it stays near and ahead: only such a really closing pass, no held-up pass of it (`_pass_mode`). After an
  aborted pass no new pass of that car at all for `PASS_COOL_T` 3 s.
- **Marker 2** (passed in a corner, the car following close behind): `_maintain` ended a pass only `RETURN_GAP` +
  `RETURN_T` × v (18 m at 46 m/s) past the car; following at 0.7 ... 6.7 m it never got there: 9 s on the pass path,
  7.7 m off the line, 4 m/s slower. Now the pass **ends** as soon as the AI is ahead by owner's rule 1 (the car's front
  `OWN_HYST` behind the AI's centre, `_front`) and the AI takes its line back with the normal merge, no clearance kept
  to the car behind. While that car still overlaps the AI's rear the line keeps `DEF_ROOM` 0.25 m to its place
  (`_pass_out`; rule 2: the AI takes the room, never steers into it; without it case q's car in AL2's S-bends was hit
  by the line's sweep and the AI spun). The passed car is not defended against at once (`_def_lock`). The flutter
  (55 re-plans in 2 s): beside the car the alongside rule re-planned the pass every tick by a few cm against the car's
  predicted place. Now a pass that reaches the car becomes a path beside it (`_beside_build`: the line pushed to the
  margin beside where the car will be, the side path's prediction), rebuilt every tick without a new plan
  (`_beside_refresh`), so the alongside rule finds it fitting.
- **Abort.** A running pass is aborted (`aborts`) when the car is no longer slower / pulls away / the target leaves
  the room (as before, from `SIDE_LONG` behind) or when the AI, out to the side of the car (no lateral overlap: held
  up, it first has to get out), gained less than `HELD_DV` over the last `PASS_GAIN_T` 1 s (centre distance) and is not
  faster than it by `HELD_DV` now. An aborted pass ends also beside the car (the alongside rule keeps the margin).
- **No evasion for a pass that is not forced.** A new pass (not held up, not around a car below `SLOW_SHARE` of the
  profile, not a blocked road) whose best path needs more than the grip to merge before the meeting (an evasion) is not
  started: the AI follows and looks again after `REPLAN_TICKS` (marker 2: a pass 26 m behind a car 7 m/s slower took
  the far side of a sweeping line, 7.5 m off it).
- **A pass with a reserve, chases and side changes** (owner 2026-12-09, drive logs A `…_180526` and B `…_181923`).
  The stricter trigger blocked a car whose pass was aborted for good: a faster AI held behind a slower car on a long
  straight never tried again (it wants a closing of `PASS_CLOSE_DV`, which a car held at the follower's speed never
  has). Now a car marked `_strict` by an **aborted pass** is passed by the normal rules again (held up: a gap every
  tick) once `PASS_COOL_T` is over and the AI has a **reserve** (`_reserve`): the follow cap has held it behind that car
  for `PASS_RESERVE_T` 1 s without a break, its own target is `PASS_RESERVE_DV` 5 m/s above the car's speed and the car
  sped up by less than `PASS_RESERVE_A` 0.5 m/s² over the hold; `_gains` still decides. A car that **got past** the AI
  stays strict at first (case m1: on a full-throttle stretch the AI's own target is the top speed, a "reserve" against
  any car; that car has just shown it is faster). Owner 2026-12-09 (a stronger AI followed a weaker car that had passed
  it for ever): the reserve rule applies to it too, but only from `PASS_BACK_T` 5 s after it got past (`_passed_at`,
  the tick `_strict` "passed" was set), and its speeding up is measured over the hold from `PASS_RESERVE_T` before then
  on (`_reserve`'s `from`): a car that keeps accelerating faster than `PASS_RESERVE_A` is no reserve, the AI follows
  (case pb2); a car holding a steady speed 5 m/s or more below the AI's target is passed (case pb1: the pass starts
  5.0 s after it got past, by 2.7 s later). The **hold** of the reserve is since then "the follow cap keeps the AI below
  its own target by `HELD_DV`" (`_rs_car` / `_rs_since`), not the binding cap of `_held_up` (`c < v + HELD_DV`): behind
  a car at a steady 48 m/s the Viper's pedals settled 0.3 ... 0.6 m/s below the cap, so the binding test flickered and
  the 1 s hold never completed (no other case moved). Log A 6271 ... 6475: one pass re-targeted 35 times, the target creeping outwards
  behind a car moving into it, 7.8 m off the line. Now an outward re-target on the pass's own side (the car moved into
  the target, the AI still more than two half lengths behind it) goes `PASS_CHASE_STEP` 0.5 m beyond what the car needs
  now (within the room), and after `PASS_CHASE_N` 8 such moves of at least `PASS_TOL` the next one gives the pass up as a
  chase (an aborted pass: `PASS_COOL_T`, `chases`). Log B 1415 ... 1491: the pass changed sides 3 times; the switch at
  1458 crossed behind the car while the AI was out beside it, the reference jumped and the driver's understeer
  response braked (pedal 51 → 3, throttle 145 → 242). Now the pass keeps its side in `_pass_s` (a hold behind the car
  a little across its middle no longer turns it, 1431), changes it at most `PASS_SWITCH_MAX` 1 time, and never towards
  the far side of the car while the AI's centre is out beside it (`_off` ≥ the car's half width); the beside path
  (`_pass_beside`) keeps the pass's side too. Replay of log B (it reproduces to 1.9 m until 1490): one side change at
  1436 (the AI still behind the car), none back; the AI gets alongside and ends the pass at 1549 (log: merge back 3.8 m
  behind at 1491). Log A no longer reproduces at 6271 (the replay diverges at tick 254 through the defence changes and
  is 140 m behind there), so the chase is covered by case p2 only.
- Re-plans per pass in the replay (`#ev plan` / the replay's own plan changes): marker 1 before 3 + 3 (two passes),
  now no pass of that car; marker 2 before 59 events in the window, 55 of them in 2 s, now one pass with 2 re-targets (start, 2 re-targets, end; then the alongside rule's side path once; since the tuck-in
  rule the replay differs from tick 1923 on, see "tuck-in" and the check table, tk).

**Held up: always look for a gap** (owner, 2026-12-08: "always look for a gap when held up, react very short-term to
gaps that open"; the long room check makes sense for traffic and oncoming lanes later, not against racers):
- **Trigger.** Held up (`_held_up`): the follow cap of that car held or braked the AI within the last 2 ticks (below
  its speed + `HELD_DV`) and is below the AI's own target (the profile over the pedal lead, as `AiDriver.inputs`) by
  `HELD_DV` (it cannot run its own profile), the car within the pass trigger's reach. Then no `PASS_DV` test at all
  (neither against the profile nor against the AI's speed): being held is enough. `PASS_DV` stays for a car closed on
  from afar. A pass started held up (`_held_pass`) also keeps its re-targets free of `PASS_DV` and ends as "no longer
  slower" only when the car is within `HELD_DV` of the profile (else 0.5 `PASS_DV`).
- **Every tick.** "No gap" waits `REPLAN_TICKS` only when not held up (`_nogap`); held up, the gap is looked for every
  tick and the pass planned in the tick it opens, with the move the candidate needs: from tight following the meeting
  is now, so it is an evasion-class move (the `EVADE_GRIP` budget, merged from the car's own place); the follow cap
  holds the AI behind the car until its side is clear, then it speeds up. The wait after a pass ended stays (no start /
  end flip-flop); a running pass keeps the `_repass` / `SWITCH_COST` rules.
- **Depth per car kind** (`rc.kinds`: CarModel → `Kind`; a car not in it is a `RACER`: the player and the opponents,
  every car today). Against a racer the gap only has to be clear until the AI's front is level with the passed car's
  front (at the planned closing speed) + `PASS_DEPTH_T` 1 s of travel: the usable range over that stretch (s = 1.25 ×
  (car speed + planned closing) × that time, at most the old window), and of the other racers only those the AI comes
  alongside within that time (or that are beside / within `SIDE_LONG` already). `TRAFFIC` (later: traffic, oncoming
  lanes) keeps the long check over the whole window (`RETURN_GAP` past the car, up to `PASS_WINDOW_MAX` 400 m). What
  comes after the depth is handled short-term: `_maintain` (room before alongside), the alongside and squeeze rules.
- **Crossing behind a car.** A car ahead by more than `BEHIND_GAP` 0.5 m (no overlap along the road) that the AI is not
  closing on and that does not cut in (across towards it faster than `LIGHT_VLAT` 2 m/s) is followed, not alongside
  (`_side_bounds`): the AI may cross behind it to a gap on its far side (case r: two cars abreast drift across, the gap
  opens on the far side of the car the AI was beside; before, the alongside bound kept it on its side). While evading
  one car, another car in the way is still followed (`_follow`; before, the evasion's cap replaced every follow cap).
- **Re-targets on its own side.** A running pass does not change to a gap on the *other* side that it cannot reach
  without dropping back (as before); a new target on its own side, further out, is taken even then (following tight,
  every new target is evasion-class; the pass kept a target the car was drifting into and followed, case n).
- **Opportunities** (inside under braking, a corner exit with more speed): the existing side preference (`SIDE_PREF`
  for the next corner's inside) and the car's predicted lateral move (`lp`: a car tracking out of a corner leaves the
  inside, so that side's move is the smaller) cover them; held up, the per-tick check takes them the tick they open.
  No extra scoring.
- Lateral budget: the merge must be done before the AI reaches the car: `REJOIN_K` × |move| × max(v, 20)² / meeting
  distance² (the rejoin's length formula solved for the budget); at least `MOVE_ACCEL` 3 m/s² (gentle when there is
  the distance), at most `MOVE_GRIP` 0.9 × (strength × the calibrated lateral limit − the line's largest curvature
  over that stretch × v²) (the grip the line's curve leaves). E.g. 3.5 m at 50 m/s with 50 m to go: 5.77 × 3.5 ×
  50² / 50² ≈ 20 m/s², above the grip: the merge gets the grip's budget and its longer length, and the follow cap
  (the path at the meeting place still runs into the car) brakes just enough until it fits; with 150 m to go: 2.2
  m/s², so `MOVE_ACCEL` 3.
- Choice (score in metres, the lowest wins): the lateral move (since 2026-12-08: the pass path's mean push off the
  line over the window + its jump at the car); the side the next corner after the car prefers gets
  `SIDE_PREF` 1.5 m less (its inside, unless the corner is longer than `LONG_CORNER` 120 m: then the outside; a
  corner = line curvature ≥ `CORNER_K` 1/250 m, looked for `CORNER_LOOK` 250 m ahead), past a car slower than
  `SLOW_SHARE` 0.5 of the profile only `SIDE_TIE` 0.3 m (a slow or standing car: around it wherever there is room, the
  corner only a tie-break). A gap the `MOVE_GRIP` merge cannot make in time is an **evasion** (below) and costs
  `EVADE_COST` 0.5 m + `LOSS_COST` 1 m per m/s of speed it must lose; a gap that not even that reaches without
  dropping back to the car's speed comes only after every other (100 m + its budget): that is following, which wins
  only when no gap is reachable without contact. No candidate: follow and try again after `REPLAN_TICKS` (0.5 s; a
  gap that opens and closes every other tick started and ended passes in turn, scenario e); held up: every tick (above).
- **Evasion** (`_evade`, the idea of the game's planner, which scores its options by the speed they cost, toolkit
  docs/EXE.md "Opponent AI" → Planner): the least braking (20 levels up to `EVADE_BRAKE` 0.8 × strength × the braking
  deceleration) with which the AI, from its own place and lateral speed now, moving across at `EVADE_EFF` 0.6 of the
  grip the braking leaves (friction circle: (lateral / grip)² + (braking / brake)² ≤ 1; the grip `EVADE_GRIP` 1.0 of
  what the line's curve leaves), is `EVADE_MARGIN` 0.3 m clear of the car's stretch when its front reaches the car's
  rear (the move need not be finished). Its merge starts from the car's own place and lateral slope (not from the
  reference, which a car at the grip lags behind) with that lateral budget; the follow cap is replaced by the
  braking it needs (cap: v − the speed loss, with that deceleration as the brake's feed-forward). Closing by
  `CLOSE_MIN` or less (following it at about its speed) is no evasion: the follow cap holds the AI behind the car
  while it moves across (until 2026-12-08 this counted as clear: no follow cap, the AI sped up and hit the car's rear
  corner while crossing close behind it).
- While it runs (`_repass`, every tick, no wait; since 2026-12-08 only for a near encounter: the car within the pass
  trigger's gap or closing within `PASS_TRIGGER_T`, before out to `PASS_WINDOW_MAX` 400 m): when the car moved into the planned path (the target within the
  corridor of its stretch) or another car is in the way: a new target in the same tick (the other side of the car
  costs `SWITCH_COST` 1 m: the hysteresis against flip-flopping); a running pass may squeeze a gap at the edge of the
  room to `CORRIDOR_MARGIN`. It does not change to a gap on the other side it cannot reach (it would cross the car's
  path; it keeps its target and the follow cap brakes; on its own side it moves further out), and with no gap at all while the car moves into its target it holds where
  it is (it does not steer on into the car). `_hurry` (after the choice): a merge that would not be done before the
  car is reached is captured again with the budget that makes it (up to `MOVE_GRIP`, only when that shortens it below
  `HURRY` 0.9 of the rest); beyond that it is an evasion. Before (2026-12-07 morning), a running pass was never
  re-targeted: a player driving the racing line moved into the target lane, the AI counted it as in the way and
  followed it down to a standstill (Sebastian's report, scenarios g / i below).
- Waits: only `REPLAN_TICKS` after a pass ended (no longer slower, out of room: no start / end flip-flop) and after
  "no gap" without a plan (scenario e; not while held up, since 2026-12-08). Before, a running pass that found no gap
  also waited 0.5 s, braking.

**Pass path** (since 2026-12-08; owner: on AL2 the AI stayed behind a car in the middle of the 10 m road although it
could squeeze by). Until then a pass target was a constant road lateral: through the corners of a narrow road that is
far off the line, its path cap (the curvature of a constant lateral) dropped the AI to the car's speed, and the side
scores changed with the line's swing (sides +3.2 → −2.9 → line → +3.1, past after 12.1 s). Now the pass follows the
racing line and is pushed to the chosen side only as far as needed to keep `PASS_MARGIN` to the car: the push
N(x) = smooth max(0, s × (t − line(x))) (s the side, t = the car's `lp` ± (half widths + `PASS_MARGIN`); the smooth
max over `PASS_SOFT` 0.5 m keeps the curvature finite where the line crosses t), times a weight w(x): a quintic fade-in
(the rejoin's, over the `MOVE_ACCEL` length of the push, done by the meeting place), 1 from the meeting place to
`RETURN_GAP` + `RETURN_T` × v past the car, a quintic fade-out over the `MOVE_ACCEL` length after it. Where the line
already keeps the margin the push is 0: the AI stays on its line beside the car. Represented as a shifted line
(as the shifted-line defence was until 2026-12-08): `shift_at` gives the shift w·N, its slope and the curvature
difference from the shifted points (`_shift_dk`, three points averaged over ± `CURV_SMOOTH` nodes as the line's), so the feed-forward and `_path_cap` use the real path's curvature. A
pass that must start harder than the fade (little distance to the meeting place): the fade-in is 0 and the jump at
the car goes to the rejoin with the needed budget (`MOVE_ACCEL` ... `MOVE_GRIP`), as before; an evasion likewise.
While it runs (`_pass_refresh`): the meeting place and the return point follow the car (rebuilt when either moved by
`PASS_REPLAN` 2 m or more); when the meeting comes nearer than the fade-in planned, the rest of it becomes a rejoin merge.
Hysteresis `PASS_TOL` 0.2 m: the running pass's own car counts as in the way only within `CORRIDOR_MARGIN` − 0.2 m
(`_corridor`) and its alongside bound keeps `PASS_MARGIN` − 0.2 m: a path exactly at the margin re-planned every
few ticks (case a: 24 moves, v min 33.4 m/s). The alongside rule: a car being passed that would come closer than its
bound gets a pass path on the AI's side (`_pass_beside`, the push to its stretch + `PASS_MARGIN`) instead of a constant
side lateral; a car ahead the AI is catching, not yet within `SIDE_LONG`, is left to `_blocker` (follow cap / pass):
the 1.5 s static check forbade the line to cross its lane behind it (AL2: held on the outside at the path cap). The
SIDE plan otherwise stays a constant lateral (it only ever moves away from a car beside, for a short time; a shifted
line would add nothing there). AL2 (CZR1, a car in the middle 3 m/s below the AI's profile, case q): past after 11.3
s on one side, 0 side changes, no path cap below the car's speed (before 12.1 s, 2 changes; off-centre 11.0 s vs 13.6
s and 9 contacts).

**Gain check** (2026-12-08, owner: with the `--ailines` display, a car on the inside of a corner and the AI a bit
faster, the AI planned its pass path around the *outside* of that corner: longer, a lower curve speed, it costs far too
much speed and distance, the pass cannot work. `_try_pass` took the other side when the preferred one was blocked and
checked only room, clearance and lateral budgets, never whether the AI is actually faster along that path; and the
corner was longer than `LONG_CORNER`, so the outside was even the preferred side). Now a candidate is only taken when
the AI can gain on its path (`_gains`, run for a candidate that would win the score, so for at most a few per tick):
- The AI and the car are simulated along the line in `GAIN_DT` 0.1 s steps from now. The AI on the candidate's path
  (`_pass_new`'s, its push held from the meeting place on until the AI is past, as `_pass_refresh` moves the window's
  end with the car): at most its profile and the path's curve limit (`v_curv_eff` of the line's curvature + the path's
  own, `_shift_dk`, as `_path_cap`) with the braking run-up (0.8 × strength × the braking deceleration), speeding up from
  its speed now at full throttle (the calibrated acceleration a0 (1 − v²/vtop²), as `AiDriver._lazy_need`). The car:
  at its predicted lateral place `lp` (as the pass path assumes), at most the AI's profile + its deficit to it now (a car
  slower than the line keeps that), speeding up from its speed now at its measured acceleration (from its speed's change
  per tick, filtered `GAIN_AF` 0.1 per tick; at least 0, at most the AI's own full-throttle acceleration). Both move at
  line progress 1.25 × speed / the path length factor 1 + curvature × shift from the line (the outside of a corner is
  longer, the inside shorter; within 1 ± `GAIN_FAC` 0.15).
- Taken only when (1) the AI gets past (its rear `RETURN_GAP` ahead of the car's front) within `GAIN_LOOK` 400 m of its
  travel and (2) along the stretch the path is pushed off the line until then, the speed the AI can carry there (its
  limit as line progress) is not below the car's by more than `GAIN_TOL` 0.5 m/s. (2) compares the limits, not the
  speeds now: an AI below the car's speed now that will be faster (out of a corner, held up) is the time estimate's
  matter; an outside path that is slower than the car on the inside is rejected wherever the AI would be now. A first
  version rejected on the simulated speeds (the AI on the path slower than the car at any step): held up at the car's
  speed and accelerating no faster, the AI never passed on the exit either.
- A slow or standing car (below `SLOW_SHARE` 0.5 of the profile) is always gained on (an evasion, no check). A running
  pass's re-target (`_repass`) is checked too; on its own side with `GAIN_HYST` 0.5 m/s more tolerance (no flip-flop
  between the sides); a running pass is never ended by the check, it ends as before (`_maintain`: past, no longer
  slower, `PULL_DV`, room). Candidates rejected count in `rc.nogain`; with none left: "no gain on any pass path", the AI
  follows tight and looks again (held up: every tick; else after `REPLAN_TICKS`), e.g. on the corner exit or for an
  inside gap.
- `LONG_CORNER` / `SIDE_PREF` stay as a tie-break among the candidates that gain (a long fast corner the AI is really
  faster through: the outside may still win). Not replaced by the simulated pass distance as a score: the side
  preference keeps the plans stable while the estimate moves tick by tick.

Case s (`verify/ai_racecraft.gd`; AL1 655 ... 679, a 145 m left-hander on the 15 m road, a car 12 m ahead on the inside
line 2 m/s below the AI's profile, out of the corner speeding up at 0.5 m/s² at most): before, 3 pass plans, 2 of them
around the outside losing speed in the corner (path speed below the car's), the path cap 7 ticks below the AI's speed
in the corner (up to 2.7 m/s), passed after 7.3 s at node 717; now 1 plan, at node 681 after the corner's end, no path
cap in the corner, AI v min there 46.5 m/s (46.3), passed after 8.0 s at node 724, 31 candidates rejected, side gap min
0.97 m, 0 contacts. The other cases: g side gap min 0.39 → 0.53 m, bumper gap min 41.0 → 33.8 m (the pass starts a
little later), i passed after 7.4 s (8.4), v min 39.1 m/s (32.7; alone 39.2), 0 contacts (3 light ones), side gap min
2.37 m (−0.02); the others unchanged.

**Margin rule** (2026-12-08, owner: `PASS_MARGIN` 0.5 m stays the nominal clearance, the AI's own tracking inaccuracy
comes on top; straights tight, corners a bit more room). Since the throttle friction circle (e03b5bb) the AI no longer
slid at AL2 355 ... 360, so case q's first pass plan held and passed on the right through the S-bend at nodes 384 ...
393; there the driver's error to the pass path was 0.8 ... 0.9 m towards the car (alone 0.56 m), more than the margin:
8 contacts, side gap −0.04 m. Now `_xtra` adds the **expected** tracking error: `ERR_GRIP` 0.3 m × the largest share
of the grip the racing line uses over the stretch the AI is alongside the car (|curvature| × v² / (strength × the
calibrated lateral limit) at the profile's speed, at most 1; from the meeting to the pass window's end, `_pass_xs`; a
car beside: the next `ERR_LOOK` 1.5 s of travel). About 0 on the straights, 0.3 m at the grip. Driving alone (CZR1 /
Viper on AL1 / AL2) the error's 99th percentile is 0.35 ... 0.65 m on the straights and 0.75 ... 1.1 m in corners at
the grip; its mean rises less (0.05 → 0.25 m). Added consistently: the pass target (`PASS_MARGIN` + it), the gap check
against every car in the window (`_clear_of_all`), the corridor (`_hits`, `_repass`: `CORRIDOR_MARGIN` + it, less
`PASS_TOL` for the running pass's car, so the hysteresis against re-plan flip-flop is unchanged: case a 5 moves), the
running pass's alongside bound and `_pass_beside`, and the "no gap: hold" test. A new pass's usable range shrinks by
it towards the verges too (a wider pass otherwise ran onto the shoulder more often). A running pass squeezing a gap at
the edge of the room keeps the nominal `CORRIDOR_MARGIN` and range (with the error added there, case i lost its gap,
held, and the reference ran onto the shoulder, 21 ticks).
Not taken: the **measured** error (`AiDriver.dbg.err`, a 1 s peak per side towards the car). It lags: at AL2 386 ... 390
it grows from 0 to 0.9 m within 0.3 s, as the AI comes alongside. And the reference jumps at plan changes (a pass
ending: 1 m for 0.5 s on a straight), so the straights got wide: case n faster no longer passed, case r 6 moves, case j
0.6 s braked 49.8 → 46.4 m/s; on the q sweep below it had more contacts than without it. Nor `ERR_GRIP` 0.4 ... 0.6: in
the S-bend the error grows with the push (at node 320 with 0.6: target +3.3 m instead of +2.7, error 1.3 m), so a larger
margin did not clear it there but put more passes onto the shoulder.
Sweep (case q from nodes 280 ... 340 every 5, both laterals, 26 runs): before 25 contacts in 4 runs and 22 shoulder ticks;
now 4 contacts (node 320, the S-bend, side gap −0.02 m) and 17 shoulder ticks (315: 3, 325: 14). Case q from node 300
(the owner's scenario; at 320 since e03b5bb because of the old driver slide): middle 11.5 s, side gap 0.78 m (before
0.21 m), off-centre 12.0 s, 0 contacts. Other cases: b side gap 0.24 → 0.43 m, h 0.41 → 0.57 m, k 3.30 / 3.48 / 3.50 →
3.35 / 3.48 / 3.60 m, r 1.07 → 0.97 m (pass started 4.50 s, 0.03 s after the gap opened); i passed after 8.4 s (7.4),
v min 32.7 m/s (83 % of 39.2; 39.1), 3 light contacts (0; light ones allowed in i); the others unchanged.

**Speed.** The profile stays the racing line's; caps only where needed (`rc.cap` / `rc.cap_dec` in `inputs()`: the
target speed and the brake's feed-forward deceleration):
- following the car in the way (`_blocker` above: only when the planned path really runs into it), as tight as
  possible (owner, 2026-12-08: "in racing you follow as tight as possible"; no distance or time gap): the cap is its
  speed + the largest closing speed w that can still be stopped within the bumper gap less `FOLLOW_GAP` 1 m, after
  `FOLLOW_REACT` 0.2 s of reaction, with `FOLLOW_BRAKE` 0.6 × strength × the calibrated braking deceleration against
  the leader's own braking dl (it keeps braking): 1.25 × (w t + dl t²/2 + (w + dl t)² / 2(a − dl)) = gap − 1 m
  (positions advance 1.25 × v). Below that cap no collision threatens and the AI does not slow down for the car at
  all; above it brakes (feed-forward: the deceleration that stops the closing within the room). A car pulling away
  (faster, and moving: above `HELD_DV`; a standing car is never "pulling away" from a standing AI, see "Recovery")
  never makes it slow down, even inside the margin (the cap is at least its own speed then); only with the
  bumpers overlapping (a car cutting across its nose, gap < 0) and inside the margin the cap drops below the leader's
  speed by `FOLLOW_IN` 2 /s × the metres inside (it opens the margin again; without it the throttle's lift band held
  0.7 m/s over a cap equal to the leader's speed and crept into it). For a car cutting in (beside the AI across the
  road, moving across towards it faster than `CUT_VLAT` 0.5 m/s, or squeezing it against the verge) at about its speed
  (closing by less than `CLOSE_MIN` 1 m/s) that drop is a lift only (`rc.cap_brake`; the squeeze's impulse kept); since
  2026-12-08, scenario m was braked with the full pedal (45.9 → 43.8 m/s); a car the AI crept into in its own lane
  keeps the brake (scenario c). The gap is the one seen before the AI's own move
  of the tick (less 1.25 × v / 30: 1.9 m at 45 m/s, more than the margin), the leader's speed the one the gap sees (v
  less the closing measured from the gap's change per tick, filtered `FOLLOW_VF` 0.2 per tick: along the road a car on
  another radius or heading differs from its own speed by enough to creep into it), its braking from its own speed's
  change (same filter). Never below the leader's speed otherwise, so no full stops behind a moving car (`FOLLOW_DROP`
  is gone). A car **coming the other way or reversing** (its speed along the road negative; since 2026-12-09) enters
  with that speed: its approach is part of the closing the cap allows and the braking is planned for (the cap = its
  speed + w can be below 0: the AI brakes to a standstill and holds it; it does not reverse). Before, it counted as
  standing at the gap of the moment (`max(vo, 0)`): two cars abreast coming at 8 m/s on the AL1 10 m road, the AI at
  40 m/s 200 m away, was still at 2.2 m/s when they were 1 m from it; now it stands from 15 m on
  (`verify/ai_racecraft.gd` z). A pass around such a car is planned as for any slow car; no rule makes room for it. Before (until 2026-12-08) it kept `FOLLOW_MIN` 4 m + `FOLLOW_T` 0.5 s × v with a gain `FOLLOW_K` 0.6 /s,
  so a faster player cutting in 10 m ahead at 70 m/s capped it about 60 km/h under the player's speed: it braked
  although the gap grew (owner's report, CY1);
- a plan's path: the curve limit of the path at the target lateral (`v_curv_eff` of `k_lat`, with the grip change)
  where it is tighter than the line, with a braking run-up (0.8 × strength × the braking deceleration); not for a
  defence (owner's rule: speed has priority; it is a short `MOVE_ACCEL` lane change on the approach, below);
- squeezed: above.

**Under the rubber band** (2026-12-09; review finding): racecraft plans with what the driver really uses at this
moment, through helpers on `AiDriver` that the driver's own code uses too:
- the AI's own speed ("its profile": the pass trigger and `PASS_DV`, held up / `_own`, a pass ending as "no longer
  slower", the meeting place's `MEET_ACCEL`, the gain check's AI and car) is `target_at(f)` = `profile_at(f)` (the
  rubber band's blend) under the ahead cap `rb_cap()` = `speed_factor()` × `cap_ref()`, the cap `inputs()` puts on its
  target (it calls `rb_cap()` too);
- "strength × the calibrated lateral limit / braking deceleration" (the pass and evasion budgets `_grip_accel`, the
  evasion's braking, the expected tracking error `_err_exp`, following's `FOLLOW_BRAKE`, the braking run-ups of
  `_path_cap`, `_gains` and the defence's braking point `_brake_dist`) is `lat_eff(v)` / `brake_eff(v)`, and a path's
  curve limit (`_path_cap`, `_gains`) `v_curv_eff(k, i)`: the limits blended by |`rb_k`| the way `profile_at` blends
  the profiles: ahead towards `strength_lo` (= `strength_eff()`), behind towards strength × the limits measured with
  `grip_hi` (`cal_grip`) and the top speed `vtop_hi` (as `_build_alt` builds the behind profile);
- since 2026-12-09 also the two leftovers: the corner minimum of `_next_corner` (the defence's braking point and its
  "alongside at the turn-in" time) is the minimum of `target_at` over the corner (was the base profile `vmax`), and the
  gain check's full-throttle estimate uses `vtop_eff()` (behind: the base top speed blended towards `vtop_hi` by
  `rb_k`, as the driver's `_lazy_need` uses it; was the base `cal.vtop`).

With the rubber band off or neutral (`rb_k` 0) every value is the one before (all other cases identical). Before, racecraft
used the base profile and `strength`: an AI capped ahead counted as held up behind a car it could not pass at its cap and
planned a pass it could not complete (case rb: a car 0.5 m/s below the cap of 63.2 m/s, the uncapped profile 71.8:
before 1 pass, 55 ticks on the pass path; now none); a boosted AI behind on a pass / side path tighter than the line was
capped to the unboosted curve limit (AL1 / TR1 at full effect up to 5.0 m/s below its own profile) and braked; an AI
ahead planned its budgets with up to 19 % more grip than its profile uses. Near the player the factor is small (`rb_k`
about 0.12 at 70 m): the curve limit moves by at most +0.6 m/s behind / −0.9 ... −1.1 m/s ahead, the budgets by 1.6 /
2.3 %, the ahead cap is 1 m/s below the top speed (less than `PASS_DV`).

**Defending** (`rc.defend`, default `DEFEND_DEFAULT` = on; main.gd `--nodefend`, Configure Race "Opponent defends",
`Opponent.defend`). **Owner's decision 2026-12-08**: the defence is a short door-closing move against a real attack,
nothing else. It replaces the shifted-line defence (history, below: "Until 2026-12-08"; its constants are gone), which
shifted the AI's racing line towards the inside of the next corner whenever a car a bit faster or merely close (the
former `DEF_GAP_T` 0.6 s) followed, committed up to the former `DEF_EARLY` 80 m before the braking point with fades over
the whole approach: in AL2's sequences of bends
the AI drove a different line all the time and the owner, just following, got the racing line handed over (AL1 with a
follower 10 m behind, +1.5 m/s: 8 defences per lap, e.g. nodes 1015 ... 1061 1.75 m off the line for about 300 m; at
1105 a shift towards the inside of the next corner while still in a corner, i.e. towards the outside of the current one).

**Owner's rules, 2026-12-09** (they supersede what below contradicts them):
1. The car **ahead owns its line**. The AI is ahead while the other car's front bumper is behind the AI's centre. While
   ahead it never moves away (no alongside limit, no evasion from a prediction, also at the start), stays on its line
   or defends, on the throttle; a contact is the other car's business (see the alongside rule above).
2. **Defending = closing the door** whenever room remains, also into and in a corner, towards its **inside** (never to
   the outside). An attacker going for a side with its nose still behind the AI's rear: the AI moves in front of that
   side; if the full move would cut across its nose: a **partial** move (not none). An attacker whose nose overlaps the
   AI's rear but is behind its centre: the AI may still take room (towards it, leaving a small constant clearance,
   `DEF_ROOM` 0.25 m) but never steers into it. Speed has priority: in a corner the tighter line is limited by the grip
   (`DEF_LOSS` 1 m/s of the target speed at most). One move per attack (no weaving).
3. **Really alongside** (its nose at the AI's centre or further): room is left as before (alongside and squeeze rules
   unchanged).
4. (Later the same day, the rest of marker 2.) Really alongside on the side the AI's line sweeps across to in a corner,
   the AI not winning the place: at the last moment before the corner (never on a straight) it **tucks in behind** the car rather than running far off its line beside it (speed
   has priority; "tuck-in" above). Also confirmed to stay as they are: a passed car still overlapping the AI's rear keeps
   `DEF_ROOM` (rule 2), and an aborted pass beside a car hands over to the alongside rule.

**Attacker**: the nearest car behind within `DEF_RANGE` 60 m (bumper gap), also one overlapping the AI's rear while its
front is behind the AI's centre (rule 2; it is on the side it overlaps: "beside the rear"). Until 2026-12-09 a car closer
than `DEF_NEAR` 2 m (now removed) was neither an attacker nor alongside. Its place across the road is measured against the AI's **own track** (`track_at`: the AI's lateral where it
crossed each node, `_track`, interpolated between ticks and kept also in the air; `rel`, m, + = right, and its rate
`relv` filtered by `REL_VF` 0.3 per tick), not against the racing line: a follower right behind the AI is in its track
whatever line (lazy side, plan) the AI drives. **Triggers** (checked every tick while no plan runs):
1. a **follower within reach** that **pulled out** of the track to a side (|rel| ≥ `DEF_PULL` 0.8 m) or **heads**
   there (≥ `DEF_PULL_MIN` 0.3 m and moving out at `DEF_VLAT` 1 m/s or more). The reach (`_def_reach`, owner's decision
   2026-12-09) grows with the follower's closing speed dv: `DEF_CLOSE` 5 m (about a car length) for one not closing,
   else `DEF_NOSE` + 1.25 × dv × (the move's time + `DEF_EARLY` 0.2 s), at most `DEF_RANGE`: the move to its side
   (before a corner the one to its inside, else the straight one) starts early enough to be done with its nose still
   `DEF_NOSE` behind; `DEF_EARLY` is the margin for the tick the trigger waits for and the estimate from the speed now.
   Until 2026-12-09 the reach was `DEF_CLOSE` alone (see the table below);
2. before a corner, a car **closing fast** (by `DEF_FAST_DV` 2 m/s or more) that would be **alongside at the turn-in**
   (its nose at the AI's rear: bumper gap − 1.25 × closing × the time to the corner's start at the mean of the AI's
   speed and the corner's minimum ≤ 0).

Merely following in the AI's track triggers nothing, however close and however much faster (2 only before a corner, and
only when it would really get alongside there).

**The move**: one lane change towards the attack's side, the rejoin's quintic merge at `MOVE_ACCEL` 3 m/s² (the same as
any racecraft move; no extra grip budget, the driver's own limits), only as far as closes the door: the
attacker must find no room for its width + `PASS_MARGIN` − `DEF_SHUT` (0.5 − 0.5 m: the width alone) beside the AI within
the usable range (`lat_lo` / `lat_hi`), at the widest place of the stretch that matters (`_def_target`); a door smaller
than `DEF_MIN` 0.25 m beyond where the AI would drive anyway (`_plan_lat`: the line, a lazy side, a running merge): no
move ("closed"). The plan's reference is the racing line, never further from that side than `plan_t` (`shift_at`
returns the constant lateral's shift where the line is further away, zero where the line itself is on the door side).
If the AI is on the door side already (e.g. its lazy side), there is no lane change: it is held where it is, from where
its path would leave that side (`_def_move`; at most `DEF_SLACK` before), so it does not cross over and come back.
- **Before a corner** (the next one within `DEF_LOOK` 500 m; the side is its inside; the relevant point its braking
  point, from the AI's speed now and the corner's profile minimum at 0.9 × strength × the braking deceleration): the
  move is timed to be **done at the braking point**: it starts when the braking point is at most its merge length +
  `DEF_SLACK` 10 m ahead, never if it would end more than `DEF_LATE` 10 m into the braking zone (then no move: too
  late). Held to the braking point (or the move's end, if later), then the racing line again with the usual merge back:
  no shifted line through the corner or over several corners.
- **On the straight** (trigger 1 only; not in a braking zone): to the side the follower pulled out to, as soon as it
  does; the door over the next `DEF_AHEAD` 50 m. Held until the attack is over (the car `DEF_DROP` 10 m back and not
  closing, past, or gone) or the next corner needs the line: the door side is its inside: held to its braking point;
  its outside: ended so the merge back is done by its braking point, and only started with time for the move and that.
  The road narrowing past `plan_t` ends it too.

- **In a corner** (|line curvature| ≥ `CORNER_K` / 2 at the car; rule 2, 2026-12-09; until then never a move there):
  only towards its inside, and only against an attacker on that side (trigger 1's side, or overlapping the rear there);
  the door over the rest of the corner (at most `DEF_AHEAD`), held to the corner's end ("in corner").
- **Too late for the braking point** (it would end more than `DEF_LATE` into the braking zone; until 2026-12-09 no
  move): the move starts now and is held through the corner to its end ("... late").
- **Beside the rear** (rule 2): a car overlapping the AI's rear on a straight: towards it, as far as leaves `DEF_ROOM`.
- In and into a corner the tighter line costs at most `DEF_LOSS` 1 m/s of the speed the AI targets there: the target
  is moved back towards the line in `DEF_STEP` 0.25 m steps until the curve limit of its path (`v_curv_eff`) keeps that
  at every node to the corner's end (`_def_grip`); `_path_cap` then holds the speed to that path's curve limits.

**Safety and limits** (rule 2: a partial move instead of none, 2026-12-09): never into a car. An attacker on that side
(`DEF_SIDE` 0.5 m or more to it, or heading there: trigger 1's side) whose nose would be closer than `DEF_NOSE` 3 m
(bumper gap) when the move is done, at its closing speed now, and every car overlapping the AI's rear on that side, get
`DEF_ROOM` 0.25 m between the sides at their place now: the move goes only that far ("<why> partial"); a door below
`DEF_MIN` then: no move ("nose"). On a straight a partial move is held at its target also where the racing line goes
further towards that car (`_def_cap`, until the car is `DEF_NOSE` back or more); in a corner the line beyond the door
is the AI's own (rule 1; holding the target there would be the corner's outside). Until 2026-12-09 such a move was
not made at all ("nose"), case p g (a pull-out at 3 m/s from 14 m) went past. Trigger 2's fast attacker (`DEF_FAST_DV`) must still be
`DEF_FAST_LEN` 3 of the AI's car lengths behind then ("late"; else the AI stays on its line); the target within the
alongside limits ("alongside"). The car-lengths rule belongs to trigger 2 only (owner's decision 2026-12-09): a close
follower that pulled out (trigger 1) is moved against however fast it closes, as long as the nose rule holds. Before,
"late" applied to every attacker closing at `DEF_FAST_DV` or more, and since `DEF_CLOSE` 5 m is less than 3 car lengths
(about 13.6 m) a close attacker with a real speed surplus was never defended against: the door only closed on a
follower that was not closing. What the nose rule left with the reach fixed at `DEF_CLOSE` (until 2026-12-09; the
reason for the growing reach above): the move takes
`tm` = max(merge length, 30 m) / (1.25 × speed), i.e. 24 / v s for a hold (the AI on the door side already: 0.3 s at
79 m/s, 0.4 s at 60), 0.55 s for the smallest lane change (up to `DEF_MIN` 0.25 m), 0.78 / 1.11 / 1.57 / 1.92 / 2.48 s
for 0.5 / 1 / 2 / 3 / 5 m, and the attacker may close at most (gap − 3 m) / (1.25 × tm):

| lane change | closing allowed from 5 m | from 4 m | from 3.5 m |
|---|---|---|---|
| hold (0 m) at 79 / 60 m/s | 5.3 / 4.0 m/s | 2.6 / 2.0 | 1.3 / 1.0 |
| ≤ 0.25 m | 2.9 | 1.4 | 0.7 |
| 0.5 m | 2.0 | 1.0 | 0.5 |
| 1 m | 1.4 | 0.7 | 0.4 |
| 2 m | 1.0 | 0.5 | 0.25 |
| 3 m | 0.8 | 0.4 | 0.2 |
| 5 m | 0.6 | 0.3 | 0.15 |

So against an attacker closing at 2 m/s or more the AI still only holds a side it is on already or moves at most half a
metre; a whole lane change (2 ... 5 m, 1.6 ... 2.5 s) is only made against a follower closing at 1 m/s or less (+3 m/s
from 4 m: never; from 4.8 m: a hold). The owner chose the earlier trigger (2026-12-09; not a harsher move, not a smaller
`DEF_NOSE`): with the reach, case p h (CZR1, AL1 straight from 400, a car pulled out 3 m to the left closing from
behind, the AI's 5.3 m lane change to the left edge, 2.2 s):

| surplus | the move starts at a bumper gap of | lane change | the attacker's gap when the AI is within 0.3 m of its target | result |
|---|---|---|---|---|
| 1 m/s | 6.4 m | 5.3 m | 3.7 m | move |
| 2 m/s | 9.8 m | 5.3 m | 4.3 m | move |
| 3 m/s | 13.2 m | 5.3 m | 4.8 m | move |
| 5 m/s | 20.3 m | 5.3 m | 6.3 m | move |
| 8 m/s | 30.3 m | 5.3 m | 7.7 m | move |

(before: all "nose", a hold at most). A follower that pulls out only inside its reach (case p g: 3 m left at 3 m/s from
about 10 m, the reach 13.3 m; p i the same from 8 m) gets a partial move since rule 2 (0.25 m, `DEF_ROOM` to its side;
until 2026-12-09 "nose", no move). A surplus whose reach would pass `DEF_RANGE` 60 m (about 20 m/s for that lane change) is met only by the nose
rule (no move). **One move per attack**: a running defence is never re-targeted (no weaving; the follower switching
sides changes nothing), and after it ends no new defence against that car (`_def_lock`) until it has dropped back
(`DEF_DROP`, not closing), got past, or the AI is past the corner the defence was for. A car coming alongside turns
the defence into the alongside plan (only away from it), as before. **Speed has priority** (owner 2026-12-08): never a
lift or brake for a defence; on a straight no speed cap (`_path_cap` skips it); in / into a corner (since 2026-12-09)
the curve limits of its path, chosen within `DEF_LOSS`. Decisions per corner (apex; a straight: −node) in
`def_corners`: "<why> <door> m", or closed / nose / late / alongside; the HUD (F3) shows "defend <target> m (<why>, door
<d> m)", why = follower inside / fast attacker / pulled out / beside the rear / in corner, + " late" / " partial";
`--ailines` draws the path red while it runs (the label under the panel's toggle shows the same text).

**A running defence** (owner 2026-12-09, drive logs A and C on AL2's S-bend 345 ... 390: held 4 m off its line on the
inside of the left-hander 355 after the attacker had crossed to the right, then straight into a defence to the inside of
the right-hander 380, braking at pedal 45-50 from 37.6 to 34.2 m/s; in log C held its lane under a car whose front had
come over its rear and steered into it for about 50 ticks). Checked every tick (`_def_end`), it ends with the usual merge
back (`def_end`, debug) when:
- **side**: its attacker is `DEF_OFF_SIDE` 0.5 m on the other side of both where the AI was when the defence started and
  the AI's own track where the attacker is (either alone also flips when the door move or the line took the AI across in
  front of an attacker that stayed: the door closed, not the attack gone);
- **reach**: the attacker can no longer reach the AI before the defence's corner ends (its bumper gap less its closing
  until then above `DEF_DROP`);
- **line**: past the apex of the defence's corner the AI's own line moves away from the held lateral towards the other
  side, `DEF_LINE_OFF` 0.5 m further than where it came closest to it since the apex (and at least that far from it): the
  line takes the AI away from that side anyway. Before the apex the line swinging out for the turn-in is what the door
  closes against; a straight has no apex (a lane change there is not ended by this);
- **cost**: holding it costs more than `DEF_LOSS` 1 m/s (rule 2's limit for the whole defence, not only at its start):
  in / into a corner its path cap (the curve limits of its path ahead with their braking run-up, as `_path_cap`) below
  the AI's speed (its target alone, if lower) by more than that (`_def_costly`), or that much speed lost summed over the
  ticks with the driver's understeer response (`us_level`: off the throttle, a light brake: the path asks more than the
  car follows). A straight defence has no path cap (speed has priority), only the understeer loss counts there.

After a defence ends, **no new defence against the same car** before the AI has been back on its line (within
`DEF_ONLINE` 0.5 m of where it merges to, no plan) for `DEF_REARM_T` 0.5 s (no defend → defend to the other side). The
lock above alone did not do this: it is released past the corner's end, and a defence held to that end released it in
the same tick (log A, 1308). **Room to a car at the rear** (rule 2, every tick, `_def_back`): a car on the defended side
whose front is at or over the AI's rear (behind its centre) gets `DEF_ROOM` between the sides where the defence holds
the AI towards it (`plan_t` beyond the line, or a partial move's `plan_t` everywhere; where the line itself goes further
over, that is the AI's own line, rule 1): closer than `DEF_ROOM` by more than `DEF_BACK_TOL` 0.05 m, `plan_t` backs off
to `DEF_ROOM` + `DEF_BACK` 0.1 m and is held there (`_def_cap`), the jump merged at `SIDE_ACCEL`; only ever away from the
car (no flutter), "room" added to the HUD's why, counted in `def_backs`.

Measured (CZR1, default strength, `verify/ai_racecraft.gd` p and t): a close follower 4 m behind in the AI's track:
no defence (AL2 700 ... 900, AL1 990 ... 1100); heading 1.5 m to the inside before AL2's left-hander from 858 while
the AI is still on its lazy side there: the AI stays on the inside (door 5.2 m, held to the braking point at about 819,
within 0.03 m of its target there); before the right-hander at AL2 1280 (the AI on the outside): a 3.4 m move to the
inside (as a straight pull-out: the follower pulled out before the window), done by the braking point; a car 75 m
behind closing at 8 m/s: the same door, "fast attacker"; a car 10 m behind closing at 4 m/s heading inside: since the
reach (2026-12-09) a 2.2 m door to the inside on the straight before the braking zone ("pulled out";
before: "nose", no move); a close follower closing at 3 m/s heading inside there (its gap held by the script): 4.8 m and
3.5 m behind the AI holds the inside as above (3.5 m: until 2026-12-09 "nose", no move); on the AL1 straight a car
pulling out 3 m to the left while closing at 3 m/s from 14 m (p g) or 8 m (p i): a partial move, door 0.26 / 0.25 m,
the car lifts (until 2026-12-09: "nose", no move, it went past); a car 1 m over the AI's rear, 0.8 m to its left (p j):
"beside the rear partial", the room taken down to 0.23 ... 0.30 m, no contact; the same really alongside (1 m behind
centre to centre, p k): no defence, room left (0.76 m at least); a corner inside dive (p l: AL1 990 ... 1100, an
attacker 10 m behind closing at 2.5 m/s heads 2.4 m to the inside of 1055 from 6 m): "follower inside late partial",
its front never past the AI's centre (−3.2 m at most), it lifts, the AI's v min 38.8 m/s as alone (loss 0.01 m/s),
7.83 s to node 1100 (alone 7.80), 0 contacts (until the rearm rule 2026-12-09 a second defence followed, 3.54 m to
the inside of the run alone; now one, 0.09 m); owner's situation A with defend on (oa): "in corner partial", door
0.30 m, 0.27 m to the outside / 0.18 m to the inside of the run alone (0.40 before the "line" end, 2026-12-09), v min
as alone; on the AL1 straight (400 ...) a pull-out to the left: one 5.25 m move to the left (the line is at the right edge
of the 10 m road), the later switch to the right changes nothing. A whole lap with a follower closing at +1.5 m/s to
5 m behind and following in the AI's track: AL1 and AL2 0 defences, the path identical to the run alone (the
shifted-line defence with the follower on the racing line: AL1 8 / AL2 24 defences, up to 6.3 / 7.2 m off its path
alone). A follower on the racing line instead of the AI's track (the AI on lazy sides: the follower 1 ... 3 m beside
its track, i.e. pulled out): AL1 0 / AL2 2 defences. On wide roads the door can be far: closing a pull-out on a 10 m road
from the far edge is a 5 m lane change (about 240 m long at 79 m/s at `MOVE_ACCEL`).

**Until 2026-12-08** (history: the shifted-line defence, e48beea; none of the constants of this paragraph exists any
more): an attacker = `DEF_DV` 0.5 m/s faster or within `DEF_GAP_T`
0.6 s, up to 30 m behind; before a corner within 300 m, in the last `DEF_EARLY` 80 m before its braking point, the racing
line shifted towards the inside by d × w(x) (fade-in over the `MOVE_ACCEL` length, fade-out `DEF_OUT` 1 ... 3 × that, as
late as the room allows, `DEF_INSET` 0.3 m from the edge), the largest d in `DEF_STEP` 0.25 m steps within a grip budget
(`_def_use`: lateral and the friction circle where the profile brakes) of `strength_eff` rising with the closing speed
(`DEF_FREE_DV` 1, `DEF_GRIP_DV` 4 m/s) to `DEF_GRIP_MAX` 0.98, one move per corner. Removed with it: `_def_fit`,
`_def_build`, `_def_ctx`, `_def_use`, `_def_ref`, `_def_shift`, `_def_in_bounds`, `_dw` and those constants
(`_def_len` is now `_merge_len`, used by passing). Before that (until 2026-12-08, owner's report, CZR1 on AL1, a car
following 10 m behind at its speed) every corner was defended with a constant lateral whatever it cost (36 vs 46.8 m/s
at 630, braking at the crest corner) and re-committed in a corner's rest tick after tick.

**Blocked road** (owner's decision 2026-12-09: when the road is blocked, the basic rule "speed has priority" applies
again: a line over the gravel if need be, or aggressively into a gap that may be a bit too small; a collision is
acceptable there, a complete standstill never; the recovery's reset only when a long, absolute standstill threatens,
before that the AI tries to push its way through). An escalation for this case only; everything else stays: the
margins and the tarmac's edge in normal racing, following a car that is merely slower (no full stop behind a moving
car), the squeeze rules. Until then the AI waited behind a standing car for ever (the morning's rule "waiting is not
stuck", see "Recovery").

*Blocked* (`_block_update`): the follow cap of the last tick held the AI (`_held_car`) behind a car slower than
`BLOCK_V` 5 m/s (|speed| along the road: standing, crawling, creeping backwards) within the pass trigger's reach
(`_near`: from there the normal pass looks for a gap, every tick while held up, so it has had its chance), for
`BLOCK_TIME` 1.5 s of such ticks; `BLOCK_CLEAR` 0.5 s without one drop the count. The braking for the obstacle counts
too: a standing obstacle seen in time is taken without stopping (from 40 m/s the escalation starts 1.5 s into the
braking, well before the cars). Not counted and dropped: at the start (`hold`, launching: the cars standing in
front on the grid; a car that still stands `BLOCK_TIME` after the AI's own launch does count), past the finish line
(the AI stops there itself), crashed or in the air (a short hop keeps it). A normal pass that runs at that moment but
does not get the AI by (it stands behind the car, the merge not done) becomes a blocked-road pass with its own margin.

*Free again*: no car slower than `BLOCK_V_OFF` 7 m/s (the hysteresis: a car that starts moving again counts until it
is that fast) ahead in reach and no blocked-road plan running, for `BLOCK_CLEAR`: the normal rules, a running push
ends. A blocked-road pass whose car drives again is a normal pass from that tick on (corridor, alongside rule, the
tarmac's edge for the reference: an AI still on the shoulder leaves it by the gravel exit).

*Stages* (`_block_plan`, every tick while no stage 1 / 2 path runs; each only when the one before finds nothing):

1. **Tight gap on the tarmac.** The pass search itself (`_try_pass`: candidates beside every car, `_clear_of_all`,
   the pass path) with the margins `BLOCK_MARGINS` 0.5 / 0.25 / 0 / −0.3 m in turn instead of `PASS_MARGIN` + the
   tracking error (the last: `BLOCK_OVERLAP` 0.3 m of overlap, contact accepted), the tarmac up to its edge as the
   room (`_edge_room`: the car's side at the verge, instead of the usable range), no trigger distance, no waits. Past
   the cars at `BLOCK_PASS_V` 8 m/s at most. The overlap is **one budget for the gap, not per car** (owner's decision
   2026-12-09; `_block_gap`): between two obstacles a gap at most `BLOCK_OVERLAP` narrower than the AI is taken. Between
   two cars the target goes into the gap's middle (the overlap shared: 0.2 m narrower = 0.1 m on each side); a car with
   only the tarmac's edge (stage 2: the wall's limit) beyond takes the whole overlap, the edge none (as before: a single
   car with room on the other side is passed as it was). Until then the overlap counted per car: a gap between two cars
   up to 0.6 m narrower than the AI was taken, and with 0.5 m the AI pushed in the gap for the whole run.
2. **Gravel.** The same search with the shoulders up to the walls as the room (`_wall_room`: the car's side
   `BLOCK_WALL` 0.5 m inside the wall's limit `TrackRoad.barrier_l / _r`, where `CarModel._road_edges` puts a car
   back). Only while such a path runs (and while it is planned) may the driver's reference leave the tarmac
   (`AiRacecraft.off_road()` → `AiDriver._edges` up to the same limits; the merge is then no gravel exit). Speed: the
   path's curve limits with the shoulder's grip where it is off the tarmac (`_path_cap`: × √grip of
   `CarModel.surf_shoulder`, AL1 0.80; also where the path only follows the line's curve), `BLOCK_GRAVEL_V` 6 m/s past
   the cars; the driver's own shoulder rules (throttle by the lateral grip there) apply as always. Never into a wall.
   When the pass ends the reference is on the tarmac again and the car leaves the shoulder by the gravel exit.
3. **Push.** No path wall to wall: `Plan.PUSH`, a constant lateral at the middle of the widest gap of the barrier
   (`_push_target`: the standing cars level with the one in the way, the gaps between them and to the walls' limits;
   among equal ones the nearest; a gap at a wall narrower than the car: along the wall), re-aimed when that moved more
   than `BLOCK_RETARGET` 0.5 m. The AI arrives at `BLOCK_PUSH_V` 2.5 m/s (an impulse of about 1.4 against an equal
   car; `CarCollision.CRASH_IMPULSE` is 20) and keeps that as its target against the car: the pedal control raises the
   throttle to full while it is slower. Stages 1 and 2 are tried again every tick: a car shoved aside opens a gap.
   Which end of a car is the lighter one is not looked at.
4. **Recovery.** A push that moves nothing for `BLOCK_PUSH_DEAD` 3 s (owner's decision 2026-12-09; `_push_watch`,
   `push_dead()` → `AiDriver._watch`): the time counts only while pushing (in contact with a car the AI drives into);
   it starts anew whenever the AI got `BLOCK_PUSH_MOVE` 0.5 m further along the road or a pushed car moved 0.5 m (a
   car that yields, however slowly: pushed on), and is dropped after `BLOCK_CLEAR` without a push (backing up and
   waiting never count; a back-up drops it at once). Otherwise no 2 m of progress for `AiDriver.STUCK_BLOCKED` 10 s
   (instead of `STUCK_TIME` 4 s; while `AiRacecraft.held_back()`: in the escalation, or held by the follow cap within
   the last `BLOCK_CLEAR`), the outer limit. Either way the existing `recover()`, the first free place beyond the cars
   ("Recovery"). Against cars standing across the road that is about 3 s after the first contact (before: 10 s).

*Speed* (`_block_caps`): a blocked road's standing cars never get the follow cap (it would stop the AI behind them)
and no alongside limit (`_side_bounds`); instead, per such car ahead or alongside, the speed the AI may have when the
bumpers meet with the follow cap's braking run-up (`FOLLOW_BRAKE`): `BLOCK_PUSH_V` where the AI's lane overlaps the
car's by more than `BLOCK_OVERLAP` at the car or the planned path (its merge included) runs into it; else the stage's
pass speed until its bumpers are behind. So a stage 1 / 2 path whose merge is not done in time degrades into a slow
scrape past the car's corner, not a stop.

*Merge* (`_block_merge`, `AiDriver.rc_merge`): the rejoin plans every merge for at least `REJOIN_V_MIN` 20 m/s and
`REJOIN_LEN_MIN` 30 m; at walking pace a few metres behind a car the steering's curvature is the limit instead:
the rest of a blocked-road plan's merge is done by the meeting, at least over the length a path curvature of
`BLOCK_STEER_K` 0.12 1/m and the lateral budget at the speed now need, and `BLOCK_MERGE_MIN` 5 m.

*Back-up* (`backing`, `_back_up`; `AiDriver.tick`: selector R, wheel straight, `BACK_PEDAL` 150 up to `BLOCK_BACK_V`
3 m/s, afterwards the brake until it no longer rolls back). Standing (below `BLOCK_BACK_STAND` 0.5 m/s) closer than
`BLOCK_BACK_NEAR` 3.5 m behind the car its stage 1 / 2 path runs into (the car stopped in front of it: nose to tail no
path can be steered onto; measured before the back-up existed: 1 cm sideways per 0.2 s, held by the contact's
friction), the AI backs up until its bumper is `BLOCK_BACK_GAP` 7 m from the nearest standing car in its lane; at most
`BLOCK_BACK_T` 4 s, not into a car behind (`BLOCK_BACK_REAR` 3 m), not off the tarmac. Then the plan is dropped and
planned from there. It and the turn-around ("Spin and turn-around") are the only times the AI reverses. Not in stage 3 (no path to back up for).

A push at 2.5 m/s is no crash (largest impulse measured 0.8); an AI turned round by a contact brakes to a stop and turns
round ("Spin and turn-around"; until 2026-12-09 the crash timer `CRASH_TIME` 8 s and the wrong-way timer
`WRONG_WAY_TIME` 2.5 s recovered it).

| knob | value | what it does |
|---|---|---|
| `BLOCK_V` / `BLOCK_V_OFF` | 5 / 7 m/s | the car holding the AI counts as standing / crawling below; back to normal above |
| `BLOCK_TIME` | 1.5 s | held that long before the escalation (lower: less waiting, more squeezing behind cars that only brake hard) |
| `BLOCK_CLEAR` | 0.5 s | no such car in reach for this long: normal rules |
| `BLOCK_MARGINS` / `BLOCK_OVERLAP` | 0.5, 0.25, 0, −0.3 m / 0.3 m | clearances tried in turn in stages 1 / 2; the overlap accepted |
| `BLOCK_PASS_V` / `BLOCK_GRAVEL_V` | 8 / 6 m/s | speed past the cars on the tarmac / over the shoulder |
| `BLOCK_WALL` | 0.5 m | car's side to the wall's limit on a gravel path |
| `BLOCK_PUSH_V` | 2.5 m/s | arrival and pushing speed (higher: harder shove, at about 36 m/s closing a crash) |
| `BLOCK_STEER_K` / `BLOCK_MERGE_MIN` | 0.12 1/m / 5 m | shortest merge of a blocked-road move |
| `BLOCK_RETARGET` | 0.5 m | the push's aim follows the widest gap |
| `BLOCK_BACK_GAP` / `_NEAR` / `_STAND` / `_V` / `_T` / `_REAR` | 7 m / 3.5 m / 0.5 m/s / 3 m/s / 4 s / 3 m | the back-up |
| `BLOCK_PUSH_DEAD` / `BLOCK_PUSH_MOVE` | 3 s / 0.5 m | a push that moves nothing (the AI along the road, a pushed car anywhere: less than this since the window began) for this long: recovery (higher: pushes longer; lower move: a slowly yielding car counts as moved sooner) |
| `AiDriver.STUCK_BLOCKED` | 10 s | no progress while held back / blocked: recovery (the outer limit) |
| `AiDriver.BACK_PEDAL` | 150 | throttle in R |

Measured (`verify/ai_racecraft.gd` v; Viper 0.85 from 40 m/s, the scripted cars 150 m ahead on AL1; they are
kinematic: a push does not move them):

| case | outcome |
|---|---|
| tight: two abreast at ±1.8 m on the 10 m road (2.24 m to the verge: the normal pass needs the car's 1.92 m + 0.5 m + 0.34 m to the verge) | escalation 1.5 s after the braking starts, stage 1 with 0.25 m, past after 6.3 s, never below 0.5 m/s, 0 contacts, 0 shoulder ticks (before: stood behind them from 7.3 s for good) |
| gravel: four abreast (±1.25, ±3.75 m: the tarmac closed) | stage 2, past after 6.8 s, never standing, 0 contacts, 182 ticks on the shoulder, 0 wall ticks, back on the road 3 s later at 17.7 m/s |
| wall: three across the road at ±5.1 m and the middle (16 m between the walls, gaps of 0.6 m) | stage 3: contact at 6.0 s with 2.6 m/s, 102 push ticks with the throttle up to 255, largest impulse 0.8, no crash; recovery at 9.2 s = 3.1 s after the first contact (the push moving nothing for 3.0 s; before `BLOCK_PUSH_DEAD`: 16.3 s, 10.0 s after the last 2 m of progress, 317 push ticks), 5.5 m beyond them, then drives on without contact |
| creep: as wall, the three creeping away along the road at 0.3 m/s | pushes behind them for the whole 30 s run (first contact at 6.2 s, 722 push ticks), no recovery, largest impulse 0.8, no crash |
| gap: two abreast in the middle, the gap between them 0.2 m narrower than the AI (±1.82 m), two more outside 0.1 m from them (±3.84 m: the tarmac otherwise closed) | stage 1 into the gap's middle (target +0.00 m), past after 6.9 s, light contacts (impulse up to 3.0), no shoulder (per-car overlap before: target +0.20 m, 61 push ticks, past after 8.6 s) |
| gap: as above, 0.5 m narrower (±1.67 / ±3.69 m) | no stage 1; stage 2 over the gravel, past after 6.8 s, 0 contacts (per-car overlap before: stage 1 into the gap, pushed in it for the whole 30 s run) |
| stop: the two of `tight` 40 m ahead at 12 m/s brake to a stop (standing from 10 s) | the AI follows them down nose to tail, escalation at 9.9 s, 1 back-up, past after 16.0 s, standing 0.3 s at most, light contacts only (0.2, from the following before) |
| grid: a car 2 m in front in the AI's lane, 4 s countdown | launching at green: no escalation, 0 contacts; not starting: none before 5.9 s (green + the AI's launch + `BLOCK_TIME`), 1 back-up, past at 12.1 s |
| c (regression): two abreast at 25 m/s, 15 m/s below the AI | 0 escalations, follows as before |

Exploration (`--case=vx`, real cars with nobody at the wheel instead of scripted ones): one standing across the
middle of the 10 m road is passed by stage 1 without contact (6.1 s); three across the road wall to wall are **not**
shoved aside: 311 push ticks at full throttle moved them 5 cm and turned them 3°, the AI stood for 9.9 s and was
recovered beyond them. A car across the road holds with all four tyres' lateral grip against one car's drive; a push
moves a car only along its own axis (rolling).

**Past the finish line** (open roads) everything but defending stays on: both cars brake to a stand at the road's
end, and with racecraft off the later one ran into the earlier (two-AI run on AL1, 3.2 m/s; following alone could
not help, the stop already brakes at the limit); now it moves beside the stopped car and stands next to it.

**Horn** (the game's, toolkit docs/EXE.md "Opponent AI", horn `0x79d0a`): checked every `HORN_CHECK` 4 ticks (the
planner's rate): behind a player's car by whole nodes g ≥ 1, in the same lane (Reloaded: the cars' widths overlap
across the road; the game: the same lane bin) and |speed| > `HORN_V_PER_NODE` 20 × g m/s (gap below 0.3 s at 6 m per
node; the game's random factor is always 0, so it honks at the first check). One honk at a time, `HORN_LEN` 5 +
random(`HORN_RAND` 15) ticks (`0x80a60`: [0xdf48], [0xdf4c]); the next only after it ended, so while blocked a series
of short honks with gaps of 0 ... 3 ticks, as in the game. Reloaded limit (owner, 2026-12-08: the game honks without
end while the AI follows tight): a series lasts at most `HORN_BURST` 2.5 s from its first honk (the running honk is
cut there) and ends `HORN_END` 1 s after its last honk started; then `HORN_COOLDOWN` 6 s without a honk, whatever
happens (check e: two series of 2.4 and 1.8 s, 6.2 s apart). `rc.honking` per tick; main.gd plays it after the
opponent's tick (`CarSound.ai_horn`, docs/PORT_STATUS.md "Sound"). Not taken: the game's second trigger (passing a
human stopped by the police) and its open-road flag `[0x5bb80]` (meaning not known); one honk at a time per AI (the
game: in the whole race; one opponent here).

**Check** (`verify/ai_racecraft.gd`, in run_all.sh; Viper strength 0.85 on AL1, cases p, q, t, u: CZR1 at
`STRENGTH_DEFAULT`, partly on AL2; scripted cars moved kinematically
along the road, ticked like main.gd's lockstep with the collisions):

| case | result |
|---|---|
| cf: racecraft's along-track coordinate (`TrackRoad.along_f`) stepped a whole lap of AL2 and TR1 at ±3 / ±6 m beside the centre line, 40 m/s (geometry only; a missing track: SKIP) | per-tick jump against the stepped place ≤ 0.002 m (limit 0.05), speed error through `FOLLOW_VF` ≤ 0.01 m/s; `node_f`'s way: AL2 0.26 / 0.53 m, 0.9 / 1.9 m/s; TR1 0.11 / 0.21 m, 0.4 / 0.7 m/s |
| a: car on the AI's line 60 m ahead at 30 m/s, straight (nodes 230 ...) | passed after 2.8 s (before the pass rework: 3.6 s), sides at least 0.98 m apart, AI never below 46.2 m/s (41.9), 0 contacts |
| b: car on the AI's line at 30 m/s from node 1030 (right-hander 1055, 10 m road) | plans the pass on the corner's inside (+0.5 m) at node 1013, brakes for that tighter path (v min 36.2 m/s), is 10 m ahead at node 1057 just past the apex (4.2 s), back on the line by 1066; 2 moves, no defend against the passed car, 0 contacts |
| c: two cars abreast at 25 m/s (−1.8 / +1.8 m) on the 10 m road | no pass, follows 0.5 m behind at 24.6 ... 25 m/s (until 2026-12-08: 14 m), no stop, 0 contacts |
| d: car held beside on the right (0.9 m between the sides) while the line swings from −3.5 to +3.7 m | the AI stays left: gap between the sides at least 0.82 m, 0 contacts |
| e: the player's car (and one beside it, both 1.8 m from the middle of the 10 m road as in c: no room; until 2026-12-08 the other car was 2.5 m beside the player towards the middle, which left room on its far side that the AI, held up, now takes) 2 m ahead, both slowing from 33 to 23 m/s, from 5.5 s pulling away at 8 m/s² | 14 honks (5 ... 19 ticks, one after the other) while it follows tight (bumper gap down to 0.1 m), none in the last 2 s; a car that is not a player: no honk. Until 2026-12-08 (no pull-away) 2 honks, then the following gap was open |
| f: car 15 m behind, 3 m/s faster, before the right-hander at 1055 | since the door-closing defence (2026-12-08): defend on: no defence (the AI's line is on the inside at the braking point, about node 1011: the door is closed; the car follows in its track), v min 41.3 m/s, 0 contacts; off: no move, the path identical to the run without the other car. Before: committed at node 1005, the line shifted to the inside up to 4.7 m |
| p: the door-closing defence (2026-12-08), CZR1 (default strength), one scripted car behind placed against the AI's track | a: a close follower 4 m behind in the track (AL2 700 ... 900, AL1 990 ... 1100): 0 defences, the path as alone; b: it heads 1.5 m inside: AL2 858 (the AI on its lazy side on the inside: held there, door 5.2 m, 0.03 m from its target at the braking point), AL2 1280 (a 3.4 m move to the inside, 0.13 m beyond its target at the braking point); c: a car 75 m behind closing at 8 m/s: 1 defence, "fast attacker"; d: a car 10 m behind closing at 4 m/s heading inside: 1 defence, "pulled out", a 2.2 m door (until 2026-12-09, reach `DEF_CLOSE`: 0, "nose" / "late"); h: the reach table above; e: AL1 straight, a pull-out left then right: one 5.25 m move left, no second; owner's rule 2 (2026-12-09): f 3.5 m and g (until then "nose", no move) and i (from 8 m): partial moves; j (beside the rear): the room taken to 0.23 ... 0.30 m; k (really alongside): room left; l (corner inside dive, AL1 1055): the door closes, no room for the attacker, speed as alone; 0 contacts everywhere |
| oa / ob: owner's situations A and B (rule 1, 2026-12-09), CZR1 | oa: AL1 545 ... 640, an attacker from 8 m behind closing at 2.5 m/s moves 2.4 m to the inside of 604, up to 1 m over the AI's rear, dropping back when the AI's line leaves it no room: defend off: the path as alone, v min 47.0 as alone, 0 contacts (before: 6.1 m to the outside at 628, v min 40); defend on: "in corner partial", door 0.30 m, 0.27 m to the outside / 0.40 m to the inside of the run alone, v min as alone. ob: the AL1 start, a car 0.5 m over the AI's rear 2.4 m to its right: never further left than alone (before: 1.17 m, the alongside plan for 15 s), 0 contacts |
| tk: tuck-in (owner 2026-12-09, the rest of marker 2), CZR1, AL1 from 1255 (about 1275 after settling, on its line at the right edge before the left-hander 1305 ... 1345); a car alongside on its left, centre 1 m ahead at lateral −1.0 (where the AI's line sweeps across), held as fast as the AI until node 1280, then at the AI's speed alone | before: the side path around the outside, 7.85 m off the line at 1325, v min 30.6 m/s (alone 47.7), 62.5 m behind the car at the end; first version (2026-12-09): one tuck-in from node 1277 on, 3.5 s before the turn-in at 1313, 2 lifts, v min 46.7; now (late start): one `TUCK_BRAKE` phase of 0.5 s from 1.7 s before the turn-in (bound `TK_LATE` 2 s, 1 phase), done 1.09 m behind the car (bound 0.5 ... 2), then on its line following, off it at most 0.72 m (bound `TK_OFF` 2.5; alone 0.65), v min 47.6 (alone 47.7, bound alone − 3), 10.2 m behind at the end (first version 10.0), 0 contacts. d, p k and u beside right are back at their values without the rule (the first version lifted there); u beside left: one 0.5 s try in the corner against the car that slows with it, v min 39.6 m/s (first version 40.7). Replay of marker 2 with the first version (not repeated since): from tick 1923 on different (a tuck-in at an earlier alongside episode, 0.6 s lift); at the marker the AI now wins the place (`winning`), at most 4.06 m off its line (pass path; before 7.15), v min 47.5 m/s (before 40.2), at +6 s ahead of the player (before 33 m behind) |
| ts: no tuck-in on a straight (owner's log 2026-12-09) | a: CY1 from the grid, LDIABL, a car level with it 5 m to the right pulling away at 6.1 m/s²: no tuck-in, the launch as alone (21.6 m/s after 4 s, alone 21.5; before: a tuck-in at 1.2 m/s, up to 8.1 m/s slower). b: AL1 225 at 65 m/s, CZR1 4 m right of its line, a car alongside between it and the line, as fast, drifting towards it at 0.5 m/s for 1 s: no tuck-in, flat out, at most 0.09 m/s slower than alone (before: 5.4 m/s). Replay of the owner's CY1 log: at tick 200 / 264 12.3 / 20.1 m/s (before 4.3 / 13.9), the player 1.4 m over its rear / the same (before 0.7 / 18.3 m ahead) |
| t: a whole lap of AL1 / AL2 (CZR1 from node 20), a car closing at +1.5 m/s to 5 m behind and following in the AI's track | 0 / 0 defences, the path identical to the run alone (the shifted-line defence with the follower on the racing line: 8 / 24 defences, up to 6.3 / 7.2 m off) |
| u beside: a car alongside the AI (1 m behind centre to centre, as fast; until 2026-12-09 it came up from 5 m behind, now the AI's own line by rule 1) on its own path 2.7 m beside the AI's racing line, inside / outside, AL1 578 ... 680, CZR1 (2026-12-08) | the side path: the clearance needs up to 2.16 m off the line; the reference at most 0.77 / 0.82 m beyond that, the AI itself 2.50 / 1.93 m (the driver's tracking where the line sweeps across, AL1 674 / 668), 1 side move, 0 contacts. Before (constant lateral): 10.6 / 11.1 m beyond the need, 22 / 3 side moves, 81 / 0 contacts |
| u: a follower 5 m behind (bumper gap; +1.5 m/s while further back, then as fast) in the AI's track but ±1.2 / ±2.5 m beside it, AL1 520 ... 700 and a whole lap of AL2, CZR1, defend off (2026-12-08, the owner's AL1 604) | since the overlap rule: 0 side moves, the path identical to the run alone, 0 contacts. Before: 6 of 8 failed, side moves AL1 +2.5 / −2.5: 51 / 6 (up to 13.2 / 3.4 m off the run alone; ±1.2 none), AL2 +1.2 / −1.2 / +2.5 / −2.5: 17 / 25 / 273 / 263 (0.8 / 2.8 / 13.9 / 11.6 m) |
| w: an `Opponent` set up as main.gd does (`race_cars` = player + opponents, `humans`, `prepare()`, one tick) | `rc.others` = the player's car only, `rc.players` = the human, the perception sees the player (fails when `prepare` does not fill `rc.others`) |
| g: car 50 m ahead on the AI's racing line (node 229, 50 m/s), braking at 3 m/s² towards a stop where the line crosses the middle (node 316) | before: pass target set beside the car, the car (on the line) moved into it, the AI followed it to 0 m/s, 98 contacts, 1 recovery; now: passed after 4.7 s, AI v min 50.1 m/s (start 50.0), 4 moves, sides at least 0.58 m apart, 0 contacts |
| h: car standing in the middle of the road (node 512), 275 m ahead of the AI at 63 m/s | before and now: passed after 3.5 s on the right, no braking (v min 62.9 m/s), 0 contacts |
| i: as g from node 1029, just before the corners 1055 ... 1090 | before: followed it to 0.9 m/s, passed after 23.7 s; then: passed after 7.5 s, v min 38.7 m/s (the AI alone brakes to 39.1 there), 0 contacts; since the cut-in fix 7.5 s, v min 39.1 m/s, 0 contacts |
| j: the AI passes a car at 36 m/s on its line (AL1 straight, AI from node 220 at 45 m/s); the car moves into the AI's pass target (smoothstep, at most 15 m/s² across, ≥ 1 s) and is there 1.0 / 0.6 / 0.3 s before the AI reaches it | before the fix: 1.0 / 0.6 s passed, no braking, 0 contacts; 0.3 s: braked down to 23.4 m/s (47 % of 50.1), 8 contacts, passed after 12.9 s. Now: all three take the other gap without braking (min 100 % of the speed at the cut), 0 contacts, passed after 2.5 / 2.2 / 2.0 s. Since `PASS_CHASE_STEP` (2026-12-09): 11 / 11 / 10 moves (were 16 / 17 / 18); 0.6 s passes on the right now, brake max 0 (was 51), sides at least 2.17 m apart (0.26) |
| k: the same before the right-hander at 1055 (car at 42 m/s from node 1020, at most 0.9 of the AI's profile) | before and now: passed (4.4 ... 3.8 s / 4.6 ... 4.3 s), 0 contacts, v min 40.4 m/s = the AI's own corner minimum |
| l: a car beside on the right (0.9 m between the sides, AL1 straight from node 214, the AI's line 1.3 m from the left verge) moves across at 0.5 m/s until it takes 0.2 m of the AI's place at the tarmac's edge, level with the AI (its speed the AI's, at least the start speed) (2026-12-08) | before: dropped back with the brake (v 45.9 → 41.0 m/s, brake 200, 26 light contacts, ended 8 m behind it); now: holds the edge (lateral min −4.14 m, verge −5), v min 46.0 m/s, no brake, 85 light contacts (impulse at most 0.13), never on the shoulder, no crash |
| m: a car beside on the right, 4 m ahead, cuts across in 0.8 s (about 4 m/s) until it takes 1 m of the AI's place at the edge (2026-12-08) | before and now: brakes (pedal 200, 45.9 → 41.2 m/s; with the tight following 43.8 m/s), lets it in, 0 contacts, never on the shoulder |
| n: a car beside the AI's line, rear 2 m ahead of the AI's front, cuts across in 1 s until it overlaps the AI's lane by 0.4 m (AL1 straight from node 220), 3 m/s faster / slower (2026-12-08) | faster: brake 0, the follow cap never below the AI's speed until the AI first reaches the car's speed, v 46.1 → min 46.2 m/s, 0 contacts (then catches it, the car being slower than its profile, follows it tight and passes it; with the lazy line, 2026-12-08: the car settles beside the AI's held side, the AI goes by without a plan, 27 m ahead at the end); slower: brakes for the cut (pedal 200, 46.1 → 41.8 m/s), follows 0.3 ... 1.1 m behind, then passes it on the left (lazy line: one pass started, 1.0 m behind at the end), 0 contacts. Held up (2026-12-08): faster: 2 passes (the first ends when the car pulls away again while the AI moves across), past, 12.1 m ahead at the end (before 27.3 m, no plan), bumper gap min 1.1 m, brake 0, follow cap never below the AI's speed, 0 contacts; slower: **passes** (expected since then), 46.6 m ahead at the end, v min 41.4 m/s, follow cap below the AI's speed 24 ticks (31), 1 pass, 0 contacts |
| r: two cars abreast 1.8 m either side of the middle of the 10 m road (AL1 from node 380, no room beside them), 10 m ahead at 40 m/s (the AI's start speed: not `PASS_DV` slower); after 4 s they drift 1.25 m to the right within 1 s, opening a tight gap on the left, beside the left car, on the far side from the AI's line (2026-12-08) | the AI follows 1.0 m behind, no pass before the drift; gap open at 4.47 s, pass started at 4.43 s (the car's predicted lateral move sees it a tick early; at most 0.5 s allowed), past the left car at 6.77 s, brake 0, side gap min 1.07 m, 0 contacts, no shoulder / wall / recovery. Before: no pass at all (the left car beside within `SIDE_LONG` + `SIDE_PASS` kept the AI on its side). Variants (drift +1.25 / −1.25 / +1.5 m, from 3 or 5 s): pass started 0.03 s before ... 0.00 s after the gap opened, 0 contacts |
| o: a car on the AI's line 15 m ahead (AL1 straight from node 220), always at least 2 m/s faster than the AI, speeding up at 1 m/s² (2026-12-08) | before: 2 passes (294 ticks of pass plan), up to 3.8 m off the line; now: no pass, at most 0.08 m off the line (with the lazy line: 0.20 m off its path, the line or its held side), brake 0, 0 contacts |
| rb: the rubber band at full effect (all other cases run with it off). Ahead (rb_k −1, AL1 straight from 400) at its capped speed behind a car on its line 0.5 m/s below the cap; behind (rb_k +1): racecraft's curve limit at the line's curvature in AL1's corners up to the finish | ahead: cap 63.2 m/s (profile 71.8), no pass, follows to 1.0 m, 0 contacts (before: 1 pass, 55 ticks); behind: `v_curv_eff` − the boosted profile min −0.000 m/s over 191 corner nodes (the unboosted `v_for_curv`: −5.02 m/s) |
| s: a car 12 m ahead on the inside line (the AI's line 1 m to the left, at most to the usable range's edge) before the 145 m left-hander at AL1 655 ... 679 (15 m road; longer than `LONG_CORNER`: the outside preferred), 2 m/s below the AI's profile, out of the corner at most 0.5 m/s² faster, holding its lateral from the corner's end (2026-12-08) | before: 2 of 3 pass plans around the outside losing speed in the corner, path cap 7 ticks below the AI's speed there (up to 2.7 m/s), passed at node 717; now: no outside plan in the corner (31 candidates rejected by the gain check), no path cap, one pass from node 681 (the exit), past at node 724 after 8.0 s (bound: node 740), side gap min 0.97 m, 0 contacts |
| m1: a car passes the AI on the AL1 straight (4 m/s faster, 3.5 m beside its line, defend off), then 1.6 m/s slower than the AI was for 1.5 s while it moves onto the AI's line, then as fast as the AI was (the owner's log, marker 1; 2026-12-09) | before: a pass at 1.6 m/s, 4.9 s long, the AI 5.2 m off its run alone; now: no pass of it, at most 0.16 m off its run alone from 1.5 s on (bound `M1_OFF` 1 m), 0 contacts. Since `PASS_BACK_T` the checks cover the first 5 s after the car got past (`_passed_at`); after that the scenario is a legitimate reserve case (the car steady, the AI's target the top speed): a reserve pass starts 5.0 s after, reported only (it is aborted 3.5 s later, no gain: the AI at 52 m/s barely faster than the car) |
| m2: as b (a car at 30 m/s on the AI's line from node 1030, passed in the braking zone of 1055); once the AI is ahead (rule 1) the car follows on its line as fast as the AI, 1.4 ... 5.3 m behind (marker 2; 2026-12-09) | before: the pass never ended (18 m ahead needed), the AI 4.3 m off its run alone, 2.7 m/s slower; now: the pass over 0.03 s after (bound 0.5 s), from 1.5 s on at most 0.53 m off its run alone (bound 0.75), 1.46 m/s slower (bound `M2_LOSS` 2: the pass in the braking zone itself), 0 contacts |
| s1: a defence in an S-bend (owner's log A 2026-12-09), F512TR from the AL2 grid to 345; a car 16 m behind at −4.8 m (the inside of the left-hander 355) closes at 7 m/s to 3 m, from node 357 crosses at 6 m/s to 1 m right of the AI's line (the inside of the right-hander 380) | defences at 353 (−1) and 385 (+1), the first ends "side" at 358.8 as the attacker crosses, no defend → defend within 0.5 s, held towards the side it had left 2 ticks (≤ 6), off its line max 0.83 m (alone 0.85), no brake beyond alone's, v min as alone, 0 contacts. Before: held 23 ticks towards the left, 3.91 m off its line |
| s2: a car over the AI's rear in a corner defence (owner's log C), F512TR from the AL2 grid to 343; a car 8 m behind on the inside of 355, 0.0 m beside the AI's line there, closes at 3 m/s to 1 m over its rear, its lateral held | "in corner" defence, backed off to "room" once the car is over its rear: where the defence holds the AI towards it the gap between the sides at least 0.36 m (≥ `DEF_ROOM` − 0.1), ends "line" past the apex, 0 contacts. Before: held at the line −3.70, 0.10 m, 1 contact |
| p1: a pass with a reserve (2026-12-09), Viper on the AL1 straight from 400 at 42 m/s, a car 4 m ahead on its line at 40 m/s, its pass just aborted (`_strict` "abort", `PASS_COOL_T` running) | a new pass at 3.0 s (bound `PASS_COOL_T` + 2 = 5 s), by at 5.7 s, 0 aborts, 0 contacts. Before: no pass at all, the AI followed it to the end of the stretch |
| pb1 / pb2: the reserve rule for a car that passed the AI (owner 2026-12-09), Viper on the AL1 straight from 360 at 38 m/s, defend off; a car passes it 4 m/s faster from 3.5 m beside its line until 2 m ahead, then moves onto its line and holds the AI's speed then (pb1, the AI's own target 20 m/s above it) or speeds up from it at 1 m/s² (pb2) | pb1: no pass in the first `PASS_BACK_T` after it got past, a pass at 5.0 s (bound 7 s), by at 7.7 s, 0 aborts, 0 contacts; before: no pass at all (the AI got by only 14.6 s after, where the line swept away from the car). pb2: no pass, the AI 0.8 ... 2.3 m behind to the end, 0 contacts; without the `PASS_RESERVE_A` test a pass at 5.0 s |
| p2: a pass chase (owner's log A 6271 ... 6475), Viper on the AL1 straight from 400 at 48 m/s, a car 30 m ahead on its line at 44 m/s that drifts towards the AI's lateral at 1 m/s once the pass runs (while ahead) | 6 new targets (≥ `PASS_TOL`) in the pass (bound 8), the AI at most 3.79 m beyond the first target (bound 4.5), passed, 0 contacts. Before: 12 new targets |

The scripted cars head along their own path since the pass rework (a lateral move shows in their velocity, as a
driven car's would; `lp` needs it); b ... f gave the same values as before. The cut-in fix changed only f on (v min
39.6 → 38.6 m/s: at the end the attacker, now ahead, moves back across in front of the AI, whose follow cap takes its
stretch) and i (above); a, b, c, d, e, g, h unchanged.

**Late cut-in** (Sebastian, 2026-12-07: "it brakes again instead of taking another gap with its speed advantage when I
move into its line shortly before"). Confirmed with scenario j and variants (scratch matrix: car speed 36 / 42 / 46 m/s,
on the AI's line or 3.2 m beside it cutting into its line, the car's move at most 15 m/s² (a car at its grip) or 30
m/s², straight and corner, 1.0 / 0.6 / 0.3 s: 72 runs): before 23 failures (12 with contacts, 12 below 90 % of the
speed), now 14 (13 of them k with the car at 46 m/s, which the AI does not get past in the corners before or now,
following without contact; 2 with contacts, both with a 30 m/s² cut: one just before the crest at AL1 node 290, where
the AI is in the air and drops its plan, one in the corner). Causes, by the traces: (1) the predicted place
overshot a lane change (constant lateral speed for up to 1.5 s): the AI chased the side the car moved to and switched
to the other side when the car stopped, too late, crossing its path; (2) a running pass that found no gap waited
`REPLAN_TICKS` 0.5 s, braking; (3) a gap the `MOVE_GRIP` 0.9 merge could not make in time was only a last resort and
the follow cap braked even when a harder move would have cleared the car; the merge also started from the reference,
which the car lagged behind at the grip. Side choice by lateral distance alone (the guess) was not the main cause.

Sweep (scratch, not in run_all.sh; 2026-12-07): the car of g / h started from nodes 150, 200, ... 1100 of AL1 (20
places), braking at 3 or 8 m/s² or standing, holding the middle of the road or driving the AI's racing line (120 runs):
holding the middle, before and after 0 failures; on the racing line, before 10 failures (4 followed it to a stop, 6
with contacts), after 1 (node 879: the line takes the braking car across the whole road just as it is passed, 10
contacts at a side; also before).

Two AIs against each other (scratch runs, not in run_all.sh; Viper 0.85 from the grid against a car of strength
0.7 ... 0.85 started 0 ... 60 m ahead: AL1 Viper, TR1 Viper, CY1 Diablo, TR4 ZR1, AL2 F512TR, CL1 NSX, TR3 RX-7, to the
stop or 200 s): 1 ... 6 passes per run, 1 or 2 lead changes, 0 contacts, 0 wall ticks, 0 recoveries.

Driving alone (`ai_drive.gd --check`, `ai_start.gd --check`): identical before and after (AL1 164.2 s, 47 reversals,
line error 0.19 m; TR1 47.7 s, 19, 0.27 m; all 32 starts the same values).

Squeeze order and gravel exit (2026-12-08): a ... k as before except f defend on (v min 38.0 → 38.8 m/s, 3 → 4 moves:
beside the attacker at the corner's inside it now holds the edge instead of braking) and i (side gap min 2.38 → 2.29
m); every case also checks that the AI is never on the shoulder. The scripted cars now head along their own scripted
path (a contact's push on their position is not their move; it showed as a lateral speed of up to 1.2 m/s and made a
light squeeze look strong); without contacts nothing changes. Driving alone: `ai_start.gd` and `rubber_band.gd`
identical; `ai_drive.gd` AL1 (strength 0.95) 162.0 → 161.9 s, steering reversals 40 → 46: the landing capture at
node 1480 (1.3 m off the line, the line near the verge) is now a gravel exit (its merge came closer than `EDGE_MARGIN`
to the verge); TR1 identical.

Squeeze ahead / behind (2026-12-08, owner's rules: ahead hold the throttle, behind lift and at most a minimal impulse):
case i 1 contact → 0 (the AI 0.6 m ahead-of-centre at the critical tick holds 41.9 m/s, passes after 7.5 s, side gap
min 0.12 → 0.19 m, v min 37.3 m/s as before); i now also allows light contacts (no crash, no squeeze lift / brake while
ahead). m (car centre 4 m ahead, the AI behind): brake max 200 → 51 (the impulse; before the follow cap's `FOLLOW_IN`
and the squeeze braked), v min 43.8 → 44.0 m/s, 0 → 8 light contacts (impulse max 0.62), no shoulder; new mirrored m
(level, the AI ahead, the car takes 0.2 m): holds the throttle, brake 0, light contacts (max 0.52), no shoulder. l
identical (level = ahead: it was all holds already). Changed besides: f defend on v min 41.4 → 41.9 m/s; n slower v min
41.8 → 41.4 m/s, passes it now (follow cap below the AI 21 → 34 ticks, 0 contacts). Others identical; `ai_drive.gd`
unaffected (no other cars).

Tight following (2026-12-08, owner: no braking without a collision threat): a, b, d, g, h, j, k, l unchanged; c follows
0.5 m behind instead of 14 m; e honks in series while close (the leader now pulls away at the end, the honks are
counted from their starts since a follower close behind honks one after the other); f defend on v min 38.8 → 39.6 m/s
(the attacker moving back in front at the end no longer brakes it); i passed after 7.4 s (7.6), bumper gap min 8.6 m
(11.0); m v min 41.2 → 43.8 m/s (it drops back only as far as the overlap needs); n new.

**Pass only when closing** (owner, 2026-12-08). CY1, LDIABL against LDIABL (the "player" an `AiDriver` at 0.95 from
the player's grid place, the AI at 0.95 with the rubber band): at 10.9 s a pass plan started against the faster player
(37.9 vs 30.3 m/s: the profile there is the top speed) and ran 45 s while the player stayed within 200 m; at nodes 529
... 541 its target flipped from +1.3 to +8.7 m in a kink, the path cap and the merge made the AI lift and brake (pedal
121) from 84.3 to 79.0 m/s, and the gap grew from 115 to 143 m by 50 s. Fix: a new pass needs closing (or the follow cap
holding the AI back), a running pass ends when the car pulls away, `_repass` only re-plans for a near encounter.
Through nodes 520 ... 545: before 83.9 → 79.0 → 79.1 m/s, brake up to 141, gap 115.0 → 119.6 m (140 m at 50 s, 173 m at
60 s); now 84.2 → 85.1 m/s at full throttle on the line, gap 105.3 → 103.7 m (96 m at 50 s, 84 m at 60 s); no pass plan
in the 60 s. The other cases (`verify/ai_racecraft.gd`): a ... m unchanged in outcome; f defend on v min 39.6 → 38.8 m/s
(as before the tight following: the attacker moving back in front of the AI at the end is followed a little earlier, `HIT_GAP`), g 4 → 3 moves, i passed after
7.5 s (7.4), n faster now follows and then passes the car once it has caught it (see n); driving alone identical.

| constant | default | meaning |
|---|---|---|
| `LOOK_AHEAD` / `LOOK_BEHIND` | 200 / 80 m | other cars counted within this along the line |
| `CORRIDOR_MARGIN` | 0.5 m | lateral gap between the sides below which a car ahead is in the way |
| `PASS_MARGIN` | 0.5 m | gap kept to the cars in a pass (1.0 until 2026-12-08) |
| `PASS_SOFT` | 0.5 m | pass path: the push off the line is a smooth max(0, ·) over this |
| `PASS_TOL` | 0.2 m | pass hysteresis: its own car is in the way / out of its alongside bound only this far inside the margins |
| `ERR_GRIP` | 0.3 m | margin rule: the expected tracking error added to `PASS_MARGIN` / `CORRIDOR_MARGIN`, × the line's grip share alongside the car |
| `ERR_LOOK` | 1.5 s | ... for a car beside: the stretch of the next this many s of travel |
| `PASS_REPLAN` | 2 m | pass path rebuilt when the meeting place or the return point moved this far; fade-ins shorter than this: the rejoin |
| `LAT_JUMP` | 1 m | perception: a lateral change per tick at least this (a reset, a crash) falls back to the velocity across |
| `SIDE_MARGIN` / `SIDE_EXTRA` | 0.6 / 0.3 m | alongside: gap kept at least; added when the rule moves the target |
| `SIDE_LONG` / `SIDE_SOON` | 3 m / 1 s | alongside: bumper gap; a car ahead in a lane beside that is alongside within this (a car behind: only once its front reaches the AI's centre, rule 1) |
| `OWN_HYST` | 0.5 m | rule 1: a car the alongside rule keeps clear of stays alongside until its front is this far behind the AI's centre |
| `SIDE_REARM_T` | 1 s | an alongside plan ended with the car ahead and pulling away: not alongside again against it for this long while it stays ahead and faster (overlapping bumpers: at once, rule 3) |
| `MOVE_ACCEL` / `SIDE_ACCEL` | 3 / 6 m/s² | lateral budget of the merges racecraft starts (a pass: at least) / of moves away from a car alongside |
| `MOVE_GRIP` | 0.9 | a pass merge up to this share of the grip the line's curve leaves (strength × lateral limit − curve) |
| `HURRY` | 0.9 | a running pass merge is made harder when that shortens it below this share of the rest |
| `CLOSE_MIN` / `OVERLAP_MAX` | 1 m/s / 60 m | meeting place: closing at least this; the path checked this far alongside the car |
| `HIT_GAP` / `MEET_ACCEL` | 1 m / 2 m/s² | meeting place: where the bumper gap is down to this (after the AI's move of the tick); the AI below its profile speeds up this much on the way |
| `PREDICT_T` / `PREDICT_MAX` | 1.5 s / 3 m | a car ahead's lateral speed counts for at most this long / this far (its place where the AI reaches it) |
| `LAT_STOP` | 15 m/s² | a car moving across can end its move this hard at most (the near end of its stretch) |
| `EVADE_GRIP` / `EVADE_BRAKE` / `EVADE_EFF` | 1.0 / 0.8 / 0.6 | evasion: share of the grip left for the move / of strength × braking at most / of the lateral acceleration the estimate counts on |
| `EVADE_MARGIN` | 0.3 m | evasion: gap between the sides when the AI reaches the car |
| `EVADE_COST` / `LOSS_COST` | 0.5 m / 1 m per m/s | score of an evasion: on top of its move / per m/s of speed it loses |
| `EVADE_STEPS` | 20 | braking levels tried |
| `SIDE_PASS` | 2 m | a pass target keeps the alongside limits of cars up to `SIDE_LONG` + this |
| `SIDE_TIE` / `SLOW_SHARE` | 0.3 m / 0.5 | past a car slower than this share of the profile the corner's side is only this (a tie-break) |
| `SWITCH_COST` | 1 m | a new target on the other side of the car than the running pass |
| `GAIN_TOL` / `GAIN_HYST` | 0.5 / 0.5 m/s | gain check: on the pushed stretch the AI's limit may be this much below the car's (line progress); a running pass's re-target on its own side this much more |
| `GAIN_LOOK` / `GAIN_DT` | 400 m / 0.1 s | gain check: the AI must be past within this much of its travel; the simulation's time step |
| `GAIN_AF` / `GAIN_FAC` | 0.1 per tick / 0.15 | filter of a car's measured acceleration; the path length factors within 1 ± this |
| `PASS_DV` | 1.5 m/s | the car ahead this much slower than the AI's profile: pass; not needed when held up |
| `PASS_CLOSE_DV` | 2 m/s | a new pass that is not held up needs the AI this much faster than the car (2026-12-09; was `PASS_DV`: the owner's log started passes at 1.51 / 1.54 m/s that never got by); against a `_strict` car (it just passed the AI, or its pass was aborted, and stays near) always, no held-up pass of it until the AI has a reserve (`PASS_RESERVE_*`, 2026-12-09: an aborted one after `PASS_COOL_T`, one that passed the AI after `PASS_BACK_T`) |
| `PASS_GAIN_T` | 1 s | a running pass is aborted when, out to the side of the car, the AI gained less than `HELD_DV` on it over this and is not `HELD_DV` faster now |
| `PASS_COOL_T` | 3 s | no new pass of a car for this long after its pass was aborted |
| `PASS_RESERVE_T` / `PASS_RESERVE_DV` / `PASS_RESERVE_A` | 1 s / 5 m/s / 0.5 m/s² | a reserve against a car whose pass was aborted (after `PASS_COOL_T`) or that passed the AI (after `PASS_BACK_T`): the follow cap kept the AI below its own target behind it this long without a break, the AI's own target this much above the car's speed, the car speeding up by less than this over the hold; then the normal pass rules again. Shorter / smaller: more retries behind a slower car; too small a `_DV` lets the top-speed target count as a reserve behind any car |
| `PASS_BACK_T` | 5 s | a car that passed the AI counts for the reserve rule only this long after it got past, its speeding up measured from `PASS_RESERVE_T` before then (owner 2026-12-09). Shorter: the AI attacks a car that has just shown it is faster (case m1); longer: it follows a weaker car longer |
| `PASS_CHASE_STEP` | 0.5 m | an outward re-target on the pass's own side goes this much beyond the car's need (fewer new targets behind a car moving into the pass; moved a / g / i / j / x, see the check table) |
| `PASS_CHASE_N` | 8 | outward re-targets (each ≥ `PASS_TOL`, the AI more than two half lengths behind) a pass may make; the next gives it up as a chase. Smaller: gives up sooner behind a weaving car |
| `PASS_SWITCH_MAX` | 1 | side changes per pass; never towards the car's far side while the AI's centre is out beside it |
| `HELD_DV` | 0.3 m/s | the follow cap within this of the AI's speed: held back behind that car (then the profile alone counts for a pass); and this far below the AI's own target too: held up (no `PASS_DV`, a gap looked for every tick) |
| `PULL_DV` | 0.75 m/s | a running pass ends when the car is this much faster than the AI (pulling away) and not alongside |
| `PASS_TRIGGER_T` / `PASS_TRIGGER_GAP` / `PASS_TRIGGER_GT` | 3 s / 29 m / 0.5 s | plan the pass when the gap closes within this, or is below this + this × v |
| `PASS_WINDOW_MAX` | 400 m | room and other cars checked this far (against `TRAFFIC`) |
| `PASS_DEPTH_T` | 1 s | against a `RACER` the gap is checked until the AI's front is level with the car's front + this much travel |
| `BESIDE_VLAT` | 1 m/s | a car close ahead (`SIDE_LONG`) not closed on, moving across towards the AI slower than this: its place now (`PASS_TOL` between the sides) for the follow cap, not its predicted stretch |
| `BEHIND_GAP` | 0.5 m | a car ahead by this bumper gap, not closed on and not cutting in (`LIGHT_VLAT`): not alongside (the AI may cross behind it) |
| `RETURN_GAP` / `RETURN_T` | 4 m / 0.3 s | the pass window's end (past the car by this + this × v); a pass ends earlier, as soon as the AI is ahead by rule 1 (`OWN_HYST`) |
| `REPLAN_TICKS` | 15 | ticks before the next pass attempt after a pass ended or no gap was found without a plan (a running pass, or held up after no gap: every tick) |
| `CORNER_K` / `CORNER_LOOK` / `LONG_CORNER` | 1/250 m / 250 m / 120 m | corner detection; a longer corner prefers the outside (a tie-break among candidates that gain) |
| `SIDE_PREF` | 1.5 m | a pass on the corner's preferred side may move this much more |
| `FOLLOW_GAP` / `FOLLOW_REACT` | 1 m / 0.2 s | following: bumper margin the closing must be stopped short of; reaction time before the braking |
| `FOLLOW_BRAKE` | 0.6 | following: share of strength × the calibrated braking the closing is planned with (against the leader's braking) |
| `FOLLOW_IN` / `FOLLOW_VF` | 2 per s / 0.2 per tick | following: overlapping and inside the margin, the cap below the leader's speed per m; filter of the leader's speed and braking seen by the gap |
| `CUT_VLAT` | 0.5 m/s | following: a car moving across towards the AI faster than this is cutting in (at about its speed: `FOLLOW_IN` only as a lift) |
| `LIGHT_VLAT` / `LIGHT_DV` | 2 / 4 m/s | squeezed, AI behind: light (lift) while the other car moves across towards the AI slower than this, and is this level along the road (+ the predicted impulse below `AiDriver.CONTACT_LIGHT_J` 4); else strong (impulse) |
| `SQUEEZE_T` | 0.5 s | squeezed: the other car's place across this far ahead (no contact coming: hold) |
| `SQUEEZE_LIFT_DV` / `SQUEEZE_LIFT_TICKS` | 1 m/s / 15 | squeezed, AI behind: lift = the cap this far below its speed, throttle off, no brake; the impulse after this many ticks of lifting |
| `SQUEEZE_BRAKE` / `SQUEEZE_BRAKE_TICKS` | 0.2 / 6 | squeezed, AI behind, strong (or the lift did not clear it): the brake impulse's pedal (of 1; `BRAKE_MAX` 0.78) and its ticks per squeeze |
| `SQUEEZE_LOSS` / `SQUEEZE_RESET` | 3 m/s / 30 | one squeeze costs at most this below the AI's speed at its start; squeezed ticks further apart than this start a new one |
| `TUCK_OFF` / `TUCK_DV` | 2.5 m / 3 m/s | tuck-in: the side path this far off the line in a corner (`CORNER_K`), its curve limit this far below the speed the AI would do there |
| `TUCK_LOOK_T` / `TUCK_LOOK_MAX` | 4 s / 400 m | tuck-in: the side path looked at over this much travel (at most this) |
| `TUCK_GAP` | 1 m | tuck-in: done when the car's rear is this far ahead of the AI's front (bumper gap) |
| `TUCK_LEAVE` | 0.5 m | tuck-in: behind by where the path goes this far off the line (or the braking point) |
| `TUCK_LATE` / `TUCK_FREE` | 0.7 / 1.5 | tuck-in: starts (or brakes again) when it takes this share of the available drop-back; throttle again once the car gets clear by itself by this × the way left |
| `TUCK_LIFT_A` / `TUCK_BRAKE` | 1 m/s² / `SQUEEZE_BRAKE` | tuck-in: the drop-back available: off the throttle + this brake pedal (more needed: no tuck-in) |
| `TUCK_PROG_T` / `TUCK_PROG` / `TUCK_PROG_DV` | 0.5 s / 0.25 m / 0.5 m/s | tuck-in: per this time the car's lead grows by this, or it pulls away by this, else it ends |
| `TUCK_MAX_T` | 4 s | tuck-in: ends after this |
| `DEFEND_DEFAULT` | true | defending on |
| `DEF_RANGE` | 60 m | attacker: the nearest car behind within this bumper gap, or overlapping the AI's rear with its front behind the AI's centre (`DEF_NEAR` 2 m, "not closer", removed 2026-12-09) |
| `DEF_CLOSE` | 5 m | trigger 1's reach for a follower not closing (bumper gap, about a car length); closing: `_def_reach`, up to `DEF_RANGE` |
| `DEF_EARLY` | 0.2 s | of the follower's closing added to trigger 1's reach (margin: the nose rule holds when it fires) |
| `DEF_PULL` / `DEF_PULL_MIN` / `DEF_VLAT` | 0.8 / 0.3 m / 1 m/s | pulled out of the AI's track this far, or this far and moving out at this rate |
| `REL_VF` | 0.3 per tick | filter of the rate at which a car behind moves against the AI's track |
| `DEF_FAST_DV` / `DEF_FAST_LEN` | 2 m/s / 3 car lengths | trigger 2: closing at least this fast (alongside at the turn-in); still this many of the AI's lengths behind when the move is done, else no move (trigger 2 only since 2026-12-09; trigger 1: `DEF_NOSE` alone) |
| `DEF_SIDE` / `DEF_NOSE` | 0.5 / 3 m | an attacker this far to the move's side (or heading there: trigger 1's side), in the strip it covers, must still be this far behind (bumper gap) when the move is done; trigger 1's reach is built on it |
| `DEF_LOOK` | 500 m | the next corner is looked for this far ahead (braking points lie far before the corner's start on AL2) |
| `DEF_SLACK` / `DEF_LATE` | 10 / 10 m | before a corner the move starts at most this much before it must to be done at the braking point / not if it ends more than this into the braking zone |
| `DEF_AHEAD` | 50 m | on the straight the door is closed over this stretch ahead |
| `DEF_SHUT` / `DEF_MIN` | 0.5 / 0.25 m | the door leaves the attacker its width + `PASS_MARGIN` − this; a smaller door than `DEF_MIN` is no move |
| `DEF_DROP` | 10 m | the attack is over when the car is this far back (bumper gap) and not closing |
| `DEF_ROOM` | 0.25 m | rule 2: room between the sides left to a car overlapping the AI's rear or whose nose would be there before the move is done (a partial move as far as that allows) |
| `DEF_LOSS` / `DEF_STEP` | 1 m/s / 0.25 m | in / into a corner the defence's tighter line may cost at most this of the target speed; its target moved back towards the line in these steps; a running defence that costs more (path cap below the AI's speed by this, or this much lost to the understeer response) ends ("cost", 2026-12-09) |
| `DEF_OFF_SIDE` | 0.5 m | a running defence ends once its attacker is this far on the other side of where the AI started it and of the AI's track ("side") |
| `DEF_LINE_OFF` | 0.5 m | ... or once, past the corner's apex, the AI's line moves this far away from the held lateral (from its closest since the apex) towards the other side ("line") |
| `DEF_REARM_T` / `DEF_ONLINE` | 0.5 s / 0.5 m | no new defence against the same car before the AI has been back on its line (within this) this long: no defend -> defend |
| `DEF_BACK_TOL` / `DEF_BACK` | 0.05 / 0.1 m | a running defence that holds the AI closer than `DEF_ROOM` by more than this to a car over its rear backs off to `DEF_ROOM` + `DEF_BACK` (every tick, only away from it) |
| `HORN_CHECK` / `HORN_V_PER_NODE` / `HORN_LEN` / `HORN_RAND` | 4 ticks / 20 m/s / 5 / 15 ticks | the game's horn |

Tuning: passes too timid → lower `PASS_MARGIN` / `CORRIDOR_MARGIN` or raise `PASS_TRIGGER_T`; too close behind →
raise `FOLLOW_GAP` / `FOLLOW_REACT`; lane changes too abrupt → lower `MOVE_ACCEL`; defending a follower too eagerly → raise `DEF_PULL` /
`DEF_VLAT` or lower `DEF_CLOSE` / `DEF_EARLY`; a fast attacker defended too rarely → lower `DEF_FAST_LEN` or `DEF_FAST_DV` (from far), raise `DEF_EARLY` (one that pulls out, see the table under "Safety and limits"); the door
closed too late / too early before a corner → `DEF_SLACK` / `DEF_LATE`; the move too wide or too narrow → `DEF_SHUT`;
the defender too close to / too far from a car at its rear → `DEF_ROOM` (a running one: `DEF_BACK`); a corner defence too
slow / too timid → `DEF_LOSS`; a defence held too long after the attacker crossed over / the corner → `DEF_OFF_SIDE` /
`DEF_LINE_OFF`; defending the same car again too soon → `DEF_REARM_T`.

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
its rubber band and racecraft see the player at the start from the next tick (the rubber band neutral while the player
stands, then holding the AI back by the gap). `R` and a new race restart both (`Opponent.restart`).

With other cars (owner's decisions 2026-12-09; before, an AI held up behind a car that blocked the road counted as
stuck and was put two nodes ahead after 4 s: into or through the blocker):
- **Held back is not stuck yet.** While the tactics' follow cap holds the AI behind a car (`AiTactics.held_back()`:
  `_held_car` within the last `HELD_CLEAR` 0.5 s), the stuck limit is `STUCK_BLOCKED` 10 s instead of `STUCK_TIME`
  4 s. (The morning's rule the same day let the timer stand while it waited: behind a standing car without a gap it
  waited for ever; replaced by the owner's decision "a complete standstill is never an option". The old racecraft's
  blocked-road escalation, a tight gap, the gravel, a push and its own recovery after 3 s of a dead push, went with
  it on 2026-12-10; the owner deferred a blocked road for the tactics: the AI follows a standing car down and waits.)
- **Never onto a car.** The place must be free of every car racecraft knows (`rc.others` on this road,
  `_place_free`): `RECOVER_GAP` 4 m between the bumpers or `RECOVER_SIDE` 0.6 m between the sides, the AI standing
  along the road on the line; else the next node ahead, up to `RECOVER_SCAN` 100 nodes (a car arriving from behind at
  speed is not looked at).
- **A new start.** What belonged to the situation before is dropped. Driver: the contact follow-up (`_touch`,
  `_rj_contact`), the flight / crash flags of the rejoin (the recovery's own capture is the only one), the understeer
  response (`us_level`), the holding pedal (`thr_hold` 0.6 as at a start). Racecraft (`AiTactics.placed()`): the path
  (no merge: the driver captures at the new place), the car that held it (`_held_*`) and the cars remembered out of
  sight (`known`). Kept: what was measured about the other cars themselves (`_lat_seen`, `_acc_seen`), the horn's
  series and the statistics.

(History, the old racecraft:) `verify/ai_racecraft.gd` v wall: three cars standing across the AL1 road wall to wall, 150 m ahead of the AI at
40 m/s: it pushes, is recovered 10.0 s after its last 2 m of progress onto node 447 (the cars at 446; 5.5 m ahead of
them), racecraft's state dropped, and drives on without a contact. (Until the blocked-road escalation the case was two
cars abreast on the 10 m road: it stood 0.6 m behind them from 7.3 s on and waited the remaining 14.7 s; `recover()`
called there took node 423 instead of 422.) Standing there it also showed a creep: its own speed 0 against the standing leader's 0 counted as "pulling
away" every 1.3 s (the cap 0 instead of below 0, the pedals' holding throttle with it): 3 cm each time, into the cars
within 10 s. A leader below `HELD_DV` is no longer "pulling away" (`_follow`).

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
unchanged (161.2 s / 47.3 s); CZR1's shoulder slides in racecraft's p b / u cases touch it (1 m less over 1040 m).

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
the reverse one has room. **Giving way**: a car on this road (racecraft's `rc.others`) behind it, faster than
`TURN_YIELD_V` 3 m/s along the road, that would reach it within `TURN_YIELD_T` 3 s: stand on the brake and wait
(`turn_wait`), never pull out across it. Within `TURN_DONE_DEG`: normal driving from where it stands (the stuck timer
from there, the rejoin captures the car: it merges onto the line within its lateral budget; yaw trim, understeer level
and lazy line reset).

**Racecraft** while spun or turning (`AiTactics.update`): no path (a running one ends), no perception (as crashed / in the air); the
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

- **Columns** (appended; the player's old columns stay first): `clock` (race clock before the tick's advance), `x z
  heading vx vz yaw height crashed` (the player after its tick, before the collisions), `p_state` (its exact state for
  the replay: base64 of float64, main.gd `drivelog_pstate`), `frame` (drawn frame of the lockstep; a new number = the
  opponents' `prepare()` ran before this tick). Per opponent, prefix `o0_`: `x z heading v vlat seg f lat line off_line
  ref` (place, speed, fractional node, lateral, the racing line there, the reference it steers to), `thr brk steer gear
  hold`, `kind` (as the AI lines show it: line / pass / alongside / merge back), `plan_t plan_car why` (the path's
  lateral at the car, the car it passes, racecraft's cap reason), `cap follow_cap target` (racecraft's cap, the follow
  cap, `target_at` = profile with the rubber band),
  `rb_k rb_gap strength grip power speed_f` (rubber band), `gap dlat closing rel` (the player against it: bumper gap
  along the road, < 0 overlapping; lateral player − AI; closing speed, + = the gap shrinks; `behind` / `rear` (its
  front behind the AI's centre: the AI owns its line) / `alongside` / `ahead`), `state` (exact, for the replay),
  `choice score_margin in_way` (the tactics' running candidate, the best other one's score against it, the car of the
  follow speed). Missing values are empty. Until 2026-12-10 also `def_why block path_cap` (the old racecraft's; logs
  from before have them).
- **Events** `#ev <tick> <kind> key=value ...` (after the data line of that tick; `grep '^#ev'`): `start` (log start,
  `fresh=1` when nothing has ticked yet) and `restart` (a new opponent or strength during the race) with the opponent's
  exact grid place, random states and settings; `green`, `go o0` (the AI released), `plan` (every plan change: from ->
  to, target, car, why; followed by a `#path` line), `contact` (impulse, crash), `recover o0`, `reset player` (R or left the
  road), `finish`, `settings` (strength / rubber band / defend / knobs changed during the race). `#cand <tick> o0 ...`:
  every decision of the tactics that had a choice, with its candidates (`AiTactics.cand_line`). Until 2026-12-10 also
  `defend` events, `def_why=` / `block=` in `plan` and `rc=new|old` in the settings (the old racecraft's).
- **Marker**: key `Q` (only while recording; else "no drive log running") writes `#mark <tick>` (after that tick), a `#snap` line (plan, racecraft and rubber band text) and
  a `#path` line, flushes the file and shows "Marker n set" at the top of the screen.
- **Path** `#path <tick> o0 kind=... pts=f:ref:line:v;...`: the path the AI steers to (`AiLines.path_samples`, 150 m in
  3 m steps): fractional node, its reference lateral, the racing line's lateral there, `target_at` there.

**Replay** (`verify/replay_log.gd`, see verify/README.md):

    Godot --headless --path . -s res://verify/replay_log.gd -- "<log.csv>" [--mark=<n>] [--window=5,5]

It rebuilds the race from the last race start before the marker and lets the real AI drive again against the player's
car, put on its logged state every tick, in main.gd's lockstep order. Tested 2026-12-09 (Viper vs Viper on AL1, race
simulation, a scripted player alongside, the AI's alongside plan and a partial defence, 23 ticks of light contact; a run with
`R` mid-race and free frame timing): the AI's state bit for bit equal on every tick, contacts included (the collision
gets the same states, so the same impulse). It stays exact as long as the AI's state is; a player crash (no crash body
on the puppet) or a settings change is reported as the point after which it is not guaranteed.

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
- Racecraft ("Racecraft") predicts a car ahead's lateral move from its lateral speed only (capped, the stretch from
  where it could stop to there; no lateral acceleration, so a lane change ending is seen late), takes a constant
  target lateral per alongside plan (a pass is a shifted racing line since 2026-12-08), and knows no slipstream. The
  margin rule adds only the *expected* tracking error (`ERR_GRIP`); on a pass path through an S-bend at the grip the
  driver's error can be larger and grows with the push: a car in the middle of AL2 appearing at node 320 is still
  touched in the S-bend 384 ... 393 (4 contacts, side gap −0.02 m), and from 325 the pass runs onto the shoulder
  after the car (14 ticks) (see "Margin rule"). A car in the middle at AL2 230 is passed only after 20.4 s (4 pass
  plans, the path cap below the car's speed for 14 ticks, 27 shoulder ticks; before the margin rule the same, 20.3 s);
  1 m off-centre now 11.0 s (before 19.0 s). In a flight of 4 ticks or more (and crashed) it ends its plan and reacts to nothing while in the air, so a cut just before a crest can still end in a contact (a shorter hop keeps the plan, frozen: see "Plans").
  A contact itself is handled by the rejoin (the reference follows the push and merges back).
- Blocked road ("Racecraft" → Blocked road): a push only moves a car that can roll (along its own axis); cars standing
  across the road are not shoved aside, the AI pushes for about 3 s (`BLOCK_PUSH_DEAD`) and is recovered beyond them.
  A car that yields slowly (more than 0.5 m per 3 s) is pushed until `STUCK_BLOCKED` at most. The tight gap's overlap
  budget looks at the nearest car beyond the target within the pass window only; the stage 1 path's corridor and caps
  still allow each standing car the stage's margin (with the target in the gap's middle neither is reached). The
  back-up goes straight back along the car's own heading (not along the road) and is not checked against walls (it ends off the tarmac).
  A car crawling backwards at less than 5 m/s counts as standing: the AI drives into it at 2.5 m/s. Following a car
  that brakes to a stop the AI's bumper touches it lightly before it stands (impulse 0.2; the follow cap's creep, not
  new).
- Rubber band neutral while the AI is behind: when it goes neutral (the player crashed, slower than `RB_PLAYER_STAND`
  2 m/s, or finished) the behind grip boost (`CarModel.grip_scale`) decays with `rb_tau` 0.5 s, so within about 1 s,
  while the profile blend falls back with the same k. An AI at an apex at the boosted profile may then be too fast for
  the grip left and run wide. A potential glitch, not observed in the game yet; deliberately left as is (owner
  2026-12-09).
- The opponent's model ignores the tunnel look (`set_daylight`) and live changes of the car material settings.
- Spin and turn-around ("Spin and turn-around"): the turn-around looks at the tarmac's edges and the cars arriving from
  behind on this road only (not at props, nor at a car standing beside it); the stuck timer (`TURN_STUCK` 20 s) is the
  fallback where both legs have no room (it would alternate between them). Cars arriving from ahead (driving the wrong
  way at it) are not yielded to. Only checked on AL1 (10 m roads; the wider TR roads are not checked: there a single
  forward leg may do).
