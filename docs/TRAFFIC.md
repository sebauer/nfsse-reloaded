# Road traffic (stages 1 + 2)

Reloaded's own road traffic (`traffic.gd`, `traffic_car.gd`), not a port of the game's traffic AI (the original is
documented in toolkit/docs/EXE.md "traffic window", "Car slots" and "Opponent AI"; it is only a reference here). One
trait of the original is kept on purpose: traffic cars overtake each other now and then, on roads with one lane per
direction too, using the oncoming lane when it is free.

Stage 1 + 2 (this document): window, spawning, lanes, speed limits, car following, lane changes, passing, reactions,
horn, wrecks, racecraft integration, drawing with the original models. Later: stage 3 (lights, indicators, hazard
and brake lights drawn, 3D wheels, engine sound: the Supra bank OSUPMB lower-pitched and quieter, owner's choice),
stage 4 (speed limits from the speed-limit sign props), police (own design).

## Where it runs

Open roads only (AL, CL, CY: the game's `[0x4da12] <= 2`; `TrackRoad.closed` false), never on the circuits. Density 0
switches it off completely: nothing of it runs, and every other system behaves exactly as before (checked: a duel
drive log recorded before the change replays bit for bit, `verify/replay_log.gd` EXACT).

Density = cars per km and direction: race setup popup ("Traffic" slider), the F1 panel ("Opponent / rubber band":
"Traffic"), `--traffic=<n>` (0 ... `DENSITY_MAX` 20; default `DENSITY_DEFAULT` 4). Headless runs (the checks) default
to 0, so the existing checks keep their references; they pass `--traffic=` when they want traffic.

## Road model

- Coordinates: `x` = metres along the node line from node 0 (`Traffic.cs`), `d` = metres right of the node line.
- Lanes per node from the road data (node +4: lanes left / right of the node line); lane width = whole metres of the
  right verge / right lanes (the game's table `0x7d15c`). Lane j (from the left edge) has its centre at
  `(j - lanes_left + 0.5) x width`.
- Driving side: right-hand traffic. The player's direction (towards higher nodes) uses the lanes right of the node line,
  oncoming traffic the lanes left of it. A road without left lanes (CY: 0 / 2, CY2 0 / 3) has its left half
  (`N / 2` lanes) oncoming. **Assumed** (the game's lane bins put oncoming cars left, its traffic code was not traced
  further): CY roads are one lane per direction (CY2's third lane belongs to the player's direction).
- Lane splits and merges: a lane that ends within `LANE_END_D` (300 m) is left (mandatory lane change with a shorter
  indicator) and never changed into; its end acts as a standing obstacle, so a car that could not merge stops there
  and merges when the gap comes.
- Speed limit per node (`Traffic.limit`, speed units = what the speedometer shows): the track's cruise value, lower in
  bends for a comfortable lateral acceleration `LAT_COMFORT` (2.5 m/s²; |curvature| averaged over 5 nodes), at least
  `LIMIT_MIN`. Cruise value: the most common byte 1 of the TRI AI records of at least 15 (AL / CL 27 m/s = 60 mph,
  CY 33 m/s = 74 mph; toolkit docs/FORMATS.md calls it "legal speed", **unverified**), else `CRUISE_DEFAULT` 27.
  Stage 4 overwrites values in `limit` and calls `rebuild_limits()`, which rebuilds the anticipation arrays
  (`ant_f` / `ant_b`: each direction brakes at `ANT_DECEL` towards a lower limit ahead).
- World speed = speed units × `CarModel.POS_SCALE` (1.25), as every car moves 1.25 × its speed value.

## The window, spawning, despawning

- The window holds `WINDOW_BEHIND` (1100 m) behind to `WINDOW_AHEAD` (1600 m) ahead of the player's car (along the
  road). Opponents far ahead of or behind the player drive on an empty road (by design: the window follows the player).
- "In view" = within `VIEW_DIST` (1000 m) of the player and a clear line of sight from his eye to the top of a car
  there (`TrackRoad.sight_clear`: the road surface, hard walls). Nothing appears or vanishes in view: cars enter at the
  window's ends (beyond `VIEW_DIST`), leave beyond them only where hidden; wrecks are removed after `WRECK_LIFE` (60 s)
  and only out of view (or when they leave the window, out of view).
- Distribution: per direction a random stream with exponential gaps of at least `MIN_HEADWAY` (40 m) and the mean
  that gives the density; gaps and bunches come by themselves. At each window end and per direction, the stream flows
  in at the relative speed of the stream (the local limit) against the window (the player's speed along the road):
  the player catches up with cars ahead, oncoming cars always enter ahead, cars faster than a slow player enter from
  behind. Lane: one of the direction's lanes, the rightmost twice as likely as each other one. Model: one of the 12
  traffic models (AXXESS BMW CRX JEEP JETTA LEMANS PICKUP PROBE RODEO SUNBIRD VANDURA WAGON; not COPMUST, not the
  bonus car TRAFFC / WARRIOR / WARIOR). Speed factor uniform in 1 ± `SPEED_SPREAD` (0.9 ... 1.1).
- A spawn needs `SPAWN_CLEAR` (30 m bumper to bumper) to every car whose side overlaps, racers included, and starts at
  its desired speed (less when the car ahead is closer than its IDM gap).
- A race start (and a new road, a new density) fills the whole window at once; the grid and `START_CLEAR` (400 m)
  beyond it stay free. When the player is put back elsewhere (left the road), the window is filled where he cannot see.
- The ends of the road data: cars leave `END_MARGIN` (60 m) before them; there they may vanish in view (counted,
  `stats.end_in_view`): oncoming cars at the start area behind the player, cars of his direction near the finish.

## Driving (per car)

Kinematic along its lane, no `car_model.gd`: speed along the road, a lateral offset, both smooth.

- **Car following (IDM):** acceleration `IDM_A` 1.4 m/s², comfortable braking `IDM_B` 2, time headway `IDM_T` 1.3 s,
  standing gap `IDM_S0` 2.5 m, hardest braking `B_MAX` 9 m/s². Desired speed = factor × the anticipated limit.
  The leader = the first car ahead whose side overlaps its own (and the lane it moves to) by `LAT_MARGIN` (0.3 m),
  racers and wrecks included, within `LOOK` (250 m). A car coming at it head-on is braked for only when it is still
  in its path where they meet (no margin); otherwise it is evaded (below).
- **Standing obstacles** (a wreck, a racer standing for `BLOCK_T` 2 s): it stops `S0_STATIC` (7 m) behind them (room
  to pull out); once its target lateral clears them, the gap may close to `GO_S0` / `GO_T` while it steers round.
- **Lateral move:** towards its target (lane centre + an offset) at most `LAT_V` (1.6 m/s), `LAT_ACC` (1 m/s²), and
  at most `STEER_TAN` × its speed (no sideways slide while standing). Heading = road heading + the move's angle.
- **Lane changes (MOBIL), every `DECIDE_T` (0.5 s):** incentive = own gain + `POLITE` (0.2) × the old and new
  followers' gain / loss + `KEEP_RIGHT` (0.25 m/s², right is preferred, left costs); it changes when the incentive
  beats `LC_THRESH` (0.25 m/s²) and the new follower would brake at most `B_SAFE` (3.5 m/s²; racers: the kinematic
  braking to stay behind, and half a second of their speed as gap). Indicator `SIGNAL_T` (1.2 s) before the move,
  safety checked again until it starts.
- **Passing on the oncoming lane** (a car in the lane next to the oncoming lanes): the leader within `PASS_GAP` (70 m)
  is at least `PASS_MIN_DV` slower than it wants to go (not queueing, not itself passing), or stands (going round at
  `GO_V` 9 m/s). The platoon right in front of it (up to 3 cars) is passed as one. Pass speed: its desired speed, at
  least the passed car's + `PASS_DV` (9 m/s), at most `PASS_OVER` (1.25) × the limit. Time: accelerating at `IDM_A`
  until it is `RETURN_GAP` (6 m + 0.2 s of the passed car's speed) ahead of the passed car, + 2 s for the lateral
  moves. Needed: the pass lane is a lane of the other direction and the home lane its own all the way; no car of its
  own direction in the pass lane, nobody closing from behind in it; the nearest oncoming car far enough for the whole
  pass + `PASS_SAFE` (40 m); the sight along the pass lane (every 25 m a clear line to a car's top there, the road not
  turning more than `BLIND_TURN` 0.9 rad) as far as the pass + an unseen oncoming car at the limit + `PASS_SAFE`.
  While passing the oncoming cars do not brake it; every tick it checks the nearest one: too close and its centre not
  yet past the passed car's → abort (back behind it, slower than it); past the middle → complete faster.
  On roads with dense oncoming traffic passes are rare (a gap of 500 ... 900 m is needed), as they should be.
- **Reactions:** something coming at it in its lane within `EVADE_TTC` (4 s): it moves towards its right edge by up to
  `EVADE_SHIFT` (1.5 m, as far as the road leaves). The player driving at it in its lane: it flashes its headlights
  within `FLASH_RANGE` (400 m) and honks within `HONK_RANGE` (120 m) or 4 s. The player's horn (held) or headlight
  flash (`L`, gamepad LB) from behind within `SIGNAL_RANGE` (150 m), in the player's lane and direction: for
  `YIELD_T` (8 s) it changes to a lane on its right when safe (+1 m/s² of incentive), else it moves `YIELD_SHIFT` (1 m)
  towards the right edge of its lane and slows to `YIELD_SLOW` (0.85) of its speed; otherwise it holds.
- **Horn** (`HONK_LEN` 0.7 s, then `HONK_COOL` 4 s): standing behind a standing racer for `HONK_WAIT` (1.5 s), a racer
  cutting in that makes it brake harder than `CUT_DECEL` (3 m/s²), a racer passing closer than `NEAR_MISS` (0.5 m) at
  `NEAR_MISS_DV` (10 m/s) or more, the player tailgating (closer than `TAILGATE_GAP` 0.5 s for `TAILGATE_T` 2 s), the
  player coming at it in its lane. Played in 3D on the opponent FX bus: the TRAFFCO bank's slots 65 / 67 / 69 by model
  (**assumed**: the `.PDN` horn kind picks one), the `HORN_VOICES` (4) nearest honks.
- **State for stage 3** (`TrafficCar`): `indicator` (-1 / +1, before and during lane changes and passes), `hazard`
  (wreck; stopped by a blocker; last car of a standing queue), `brake` (braking harder than 0.6 m/s² or standing),
  `flash` (headlight flash, 2 s of 4 Hz). The shell's `brake_pos` follows `brake`; nothing else is drawn yet.

## Hits and wrecks

Every traffic car has a `shell` (a `CarModel` that never runs its physics: its place, heading, velocity and yaw rate
are written every tick), so `car_collision.gd`, the racers' AI and the drawing treat it like any car. Car-to-car
collisions run between the racers and the traffic within 4 nodes of a racer (traffic among itself keeps its gaps).
A contact with an impulse of `HIT_J` (0.4) or more makes it a **wreck**: its crash body (`crash_body.gd`) starts from its
state after the impulse (with `car_collision.gd`'s crash kick when the hit was that hard) and moves it on the road
plane and against the crash walls as the player's crash mode does, without the crash mode's end (no driving on, no
reset). At rest it is frozen until a hit moves it again. It stays with its hazard lights; traffic behind queues and
goes round it via free lanes or the oncoming lane; it is removed after `WRECK_LIFE` (60 s) out of view.

Mass of a traffic car: box area / 8.4 (PDN units; the Viper's box gives its 1.04), inertia m × (L² + W²) / 12
(**assumed**: the traffic cars' `.PDN` values are not read, toolkit docs/EXE.md open questions).

## Racecraft (the opponents)

`traffic.ai_view` puts the traffic within 16 nodes behind / 110 ahead of an AI into its racecraft (`AiTactics.others`)
and marks it `AiTactics.Kind.TRAFFIC` (docs/AI_RACECRAFT_DESIGN.md 5: a hard car). A traffic car is predicted at its
road lateral (it keeps its lane) at its speed (oncoming: negative speed); a candidate path that lies in it beside it, or
meets it between two model steps (fast closing: an oncoming car closes 16 m and more per 0.2 s step), is impossible;
a traffic car the AI's nose already touches (a wreck it pushes) caps the speed at the follow speed for that gap.
Traffic past the finish line stays visible (the line rule is for the parked racers); it does not count as a parked
racer for the finish side. Without traffic `kinds` is empty and nothing of this runs.

## CPU

Far cars (more than `FAR_DIST` 400 m from every racer) look for their leader every `FAR_EVERY` (3) ticks; their
moves run every tick. Measured (`verify/traffic.gd`): 6 cars per km and direction, 22 ... 25 cars in the window:
0.4 ms per tick; 16 per km, 44 (max 54): 0.8 ms per tick (max 1.3). The F3 text shows the live numbers.

## Command line (main.gd)

`--traffic=<n>` density, `--trafficseed=<n>` random seed, `--trafficscene=pass|queue` a staged scene (screenshots;
the traffic's own spawning off): `pass` a slow car 670 m behind the player and a faster one behind it, which passes on
the oncoming lane (AL1 `--seg=1079 --lat=6.8 --stand --lookback`); `queue` a wreck 32 m ahead, two cars queueing,
oncoming traffic. `--shotwhen=pass|queue` (with `--shot`): shoot when a car is beside the one it passes / when two
stand. `--lat=<m>` the `--seg` start's lateral.

Keys: `L` / gamepad LB = headlight flash (traffic ahead makes room), `H` / R3 = horn (the same).

## Checks

`verify/traffic.gd` (in `verify/run_all.sh`):
1. Flow: AL1 and CY1, the player's car driven by an AiDriver through 6 cars per km and direction for 120 s: no NaN, no
   overlap of two driving traffic cars, nothing appearing / vanishing in view (an independent check of every new and
   removed car against the view test at that moment), lane changes and overtakes counted.
2. Pass: a slow and a faster car on the 1 + 1 straight of AL1 (node 915), an oncoming car after 2 s: the faster one
   passes on the oncoming lane, no contact.
3. Blocked lane: the player's car standing in its lane, three cars behind, oncoming traffic: they stop without contact,
   honk, go round.
4. Wreck: the same with a traffic wreck.
5. Load: 16 cars per km and direction, the time per tick.

`verify/full_field.gd --traffic=<n>`: the full field with traffic around the player (not in run_all).

## Open

- Racers vs traffic: the AIs still hit traffic now and then (late side changes at high closing speed when their
  tracking lags the planned path; standing in the oncoming lane after the finish), see TODO.md.
- Past the finish the parked racers stand in the lanes; traffic queues and goes round them, with contacts.
- Stage 3 / 4 and police (above).
