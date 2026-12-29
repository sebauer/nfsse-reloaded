# Road traffic (stages 1 + 2)

Reloaded's own road traffic (`src/traffic/`: `traffic.gd`, `traffic_car.gd`, `traffic_lights.gd`, `traffic_wheels.gd`, `traffic_glb.gd`), not a port of the game's traffic AI (the original is
documented in toolkit/docs/EXE.md "traffic window", "Car slots" and "Opponent AI"; it is only a reference here). One
trait of the original is kept on purpose: traffic cars overtake each other now and then, on roads with one lane per
direction too, using the oncoming lane when it is free.

Stage 1 + 2 (this document): window, spawning, lanes, speed limits, car following, lane changes, passing, reactions,
horn, wrecks, racecraft integration, drawing with the original models, and from stage 3 the engine sound, the lights and the rolling wheels (below).
Later: the rest of stage 3 (material maps), police (own design).

## Where it runs

Open roads only (AL, CL, CY: the game's `[0x4da12] <= 2`; `TrackRoad.closed` false), never on the circuits. Both
densities 0 switch it off completely: nothing of it runs, and every other system behaves exactly as before (checked: a
duel drive log recorded before the change replays bit for bit, `verify/replay_log.gd` EXACT).

Density = cars per km, one per direction: the player's direction (`density_own`, default `DENSITY_OWN_DEFAULT` 3, on the
one-way CY freeways `DENSITY_OWN_CY` 6; `Traffic.own_default(track)`) and
oncoming (`density_onc`, default `DENSITY_ONC_DEFAULT` 1.5); 0 ... `DENSITY_MAX` 20 each, 0 = none in that direction.
Race setup popup and the F1 panel (Driving → "Road traffic"): two sliders "Traffic, your direction" / "Traffic,
oncoming"; `--traffic=<n>` sets both, `--traffic-own=<n>` / `--traffic-oncoming=<n>` one. Headless runs (the checks)
default to 0, so the existing checks keep their references; they pass `--traffic*=` when they want traffic. So do `--perf`
and `--flicker`, which place the car without physics ticks (traffic would stand still in their pictures).
When the track changes, a density of the player's direction that is still the old track's default becomes the new track's
(`main.traffic_own_on`, in the race setup popup too); any other value and a `--traffic=` / `--traffic-own=` one stays.

Why 2:1: the player meets a car coming at him at the sum of the speeds, a car of his direction only at the difference.
At 55 m/s against traffic at 34 m/s an oncoming car per km is met about 4 times as often as one of his direction, so the
old equal 4 + 4 per km felt like mostly oncoming traffic (owner, 2026-12-13). 6 + 3: the encounters are about 2:1 in
favour of his direction. After the owner's drive the same day halved to 3 + 1.5 ("fits reality and the game better").
CY has no oncoming traffic, so 3 per km left its 2 ... 3 lanes rather empty: 6 there (owner, 2026-12-15).

## Road model

- Coordinates: `x` = metres along the node line from node 0 (`Traffic.cs`), `d` = metres right of the node line.
- Lanes per node from the road data (node +4: lanes left / right of the node line); each side's lane width = whole metres
  of that side's verge / its lanes (`lw` right, `lwl` left: the rule of the game's table `0x7d15c`, which the game takes
  from the right side for both). Lane j (from the left edge) has its centre at `(j - lanes_left + 0.5) x` its side's
  width; between two nodes each lane's centre is interpolated. Until 2026-12-13 the right side's width held for the
  oncoming lane too: where a second lane begins on the right before its verge is 10 m (AL / CL: 2 lanes on a 5 ... 9 m
  verge) the oncoming centre moved in to -1.25 ... -2.25 m, into the racing line, and where one right lane had a 10 m
  verge it jumped out to -5 m. Nodes whose oncoming centre moved more than 0.4 m: AL1 23, AL2 12, AL3 40, CL1 12, CL2 81
  (by 0.5 ... 3 m; 0.25 m on another 44 / 2 / 0 / 2 / 171; CY: none, one-way).
- Driving side: right-hand traffic. The player's direction (towards higher nodes) uses the lanes right of the node line,
  oncoming traffic the lanes left of it. Where a node has no left lanes the road is **one-way** (owner, 2026-12-13): the
  CY freeways (0 / 2, CY2 0 / 2 and 0 / 3 on every node) carry only the player's direction in all their lanes; no
  oncoming traffic there (the oncoming density does nothing, `has_onc` false), so no passes on an oncoming lane either
  (overtaking by lane change stays). Decided by the data, not the track name; AL / CL have 1 left lane on every node
  (checked 2026-12-13), so they stay two-way. (Until 2026-12-13 the left half of a CY road was taken as oncoming.)
- Lane splits and merges: a lane that ends within `LANE_END_D` (300 m) is left (mandatory lane change with a shorter
  indicator) and never changed into; its end acts as a standing obstacle, so a car that could not merge stops there
  and merges when the gap comes.
- Speed limit per node (`Traffic.limit`, speed units = what the speedometer shows): the track's posted limit, lower in
  bends for a comfortable lateral acceleration `LAT_COMFORT` (2.5 m/s²; |curvature| averaged over 5 nodes), at least
  `LIMIT_MIN`. Posted limit (`CRUISE_MPH` per track family): 50 mph = 22.35 m/s on AL / CL, 65 mph = 29.06 m/s on CY
  (German signs 80 / 100 km/h), other tracks `CRUISE_DEFAULT` (50 mph). Source: the speed-limit signs, the sprite in
  FAM part 1 slot 2 (AL3: slot 3); every sign of a track carries the same value, so nothing changes per section. The TRI
  AI records' byte 1 (27 / 33 m/s) is about the posted limit + 10 mph and read only by the police (likely their
  tolerance, inferred); the traffic does not use it.
  After a change of `limit`, `rebuild_limits()` rebuilds the anticipation arrays
  (`ant_f` / `ant_b`: each direction brakes at `ANT_DECEL` towards a lower limit ahead).
- World speed = speed units × `CarModel.POS_SCALE` (1.25), as every car moves 1.25 × its speed value.

## The windows, spawning, despawning

- Every racer (the player and each opponent) has its own window: `WINDOW_BEHIND` (1100 m) behind to `WINDOW_AHEAD`
  (1600 m) ahead of its car along the road. Windows that overlap are one stretch of traffic; a car lives as long as it
  is inside a window (any racer's) and leaves once it is outside all of them, out of the player's view. So a leader far
  ahead or a car far behind meets the same traffic as the player (until 2026-12-13 the one window followed the player,
  and a leader far ahead had a free road).
- Each window has two ends (ahead, behind) per direction; an end that lies inside another racer's window is closed
  (the road there is populated already, nothing enters), an open one lets the stream flow in relative to its racer's
  speed (below). Every open end is at least 1100 m from every racer, so a car entering there is never near one.
  Two ends at the same place: the earlier racer's in the list is open.
- A racer that joins (a tick sees it for the first time) or is put back elsewhere (it moved more than `JUMP`, 300 m,
  in a tick: the player after leaving the road, a racer reset) has its window filled where no other window was
  (`_cover`): with the stream's gaps, out of the player's view and not within `CLEAR_AHEAD` (250 m) ahead of or
  `CLEAR_BEHIND` (60 m) behind any racer (any lane; its direction of travel), the hidden cars outside every window
  removed first. The same clearance holds for every fill that is not a race start (a new density, a new place for
  screenshots). Counted: `stats.covers` (fills) and `stats.cover_fill` (cars).
- Drawn are only the cars inside the player's window (as before: the window ends lie beyond `VIEW_DIST`); the others
  give their models back to the pool, play no honk, and update cheaply when far from every racer (CPU, below).
- "In view" = within `VIEW_DIST` (1000 m) of the player and a clear line of sight to the top of a car there
  (`TrackRoad.sight_clear`: the road surface, hard walls) from one of the `EYES`: the driver's (1.1 m up) and the two
  chase cameras' (main.gd `GAME_CAMS` modes 2 / 3, a little higher here: 1.9 m up 4 m back, 3.0 m up 6.2 m back), or
  from the drawn camera (`cam_eye`, set by main.gd every frame: the start camera 9 m up and 38 m back, the crash
  camera ...). The driver's eye alone was not enough: AL1's grid stands on a crest before a 10 m dip, which the chase
  and start cameras see into and the driver does not; a car spawned there 67 m ahead of the player (below). Nothing appears or vanishes in view: cars enter at the
  window's ends (beyond `VIEW_DIST`), leave beyond them only where hidden; wrecks are removed after `WRECK_LIFE` (60 s)
  and only out of view (or when they leave the window, out of view).
- Distribution (in every window): per direction, the gap to the next car (centre to centre) = the mean gap
  (1000 m / the direction's density) × a uniform random factor in 1 ± `GAP_SPREAD` (0.8, so 0.2 ... 1.8; `_gap`). A
  window fill and the stream at a window's end start a random part of one gap before their first car. At each open
  window end and per direction, the stream flows in at the relative speed of the stream (the local limit) against the
  window (its racer's speed along the road): the racer catches up with cars ahead, oncoming cars always enter ahead,
  cars faster than a slow racer enter from behind. Lane: one of the direction's lanes, the rightmost twice as likely as
  each other one. Model: one of the 12 traffic models (AXXESS BMW CRX JEEP JETTA LEMANS PICKUP PROBE RODEO SUNBIRD
  VANDURA WAGON; not COPMUST, not the bonus car TRAFFC / WARRIOR / WARIOR). Speed factor uniform in 1 ± `SPEED_SPREAD`
  (0.85 ... 1.15): faster cars still catch up with slower ones, so small groups form and dissolve on the way.
  Measured 2026-12-15 (a player cruising at 45 m/s, the cars in his window every second; 8 seeds at 3 + 1.5 per km, 4 at
  20 + 20): AL1 2.9 + 1.5, CY1 2.8 per km; at 20 + 20 only AL1 13.5 + 16.3, CY1 14.3, as a spawn without `SPAWN_CLEAR`
  is dropped (accepted).
- A spawn needs `SPAWN_CLEAR` (30 m bumper to bumper) to every car whose side overlaps, racers included, and starts at
  its desired speed (less when the car ahead is closer than its IDM gap).
- A late spawn at a window end (its racer's) (its place was taken or in view) moves inwards by what the stream has flowed since, at
  most `EDGE_SLIP` (50 m), and not at all where the window's end lies beyond the road's end: there the place is the
  road's end itself. (Before: up to 200 m inwards from the road's end behind the grid, which put a car of the player's
  direction 67 m ahead of him 3 s after the green light on AL1, in view of the chase camera: the "pop-up" at the start.)
- A race start (and a new road, a new density) fills the whole windows at once (main.gd passes every racer:
  `reset_window(car, true, racers)`), the start area included; only what the grid needs stays free (`_fill`, the nodes of an 8-car grid `GRID_NODES` 18 ... 32, the front row's front 3 m past
  node 32): nothing behind the front row (a car of the player's direction would run into the grid, an oncoming one
  would leave at the road's end in view), the player's direction from `START_AHEAD` (40 m) ahead of the front row on
  (those cars drive away during the countdown and are 200 m and more ahead at the green light: the field catches them
  after some seconds), the oncoming lanes only where a car needs at least `START_ONC_T` (10 s: the 5 s countdown + 5 s
  for the field to get going) at its highest desired speed to the front row (on the 1 + 1 roads the grid stands in
  both lanes: nothing comes at the cars standing in the oncoming lane, and nothing queues in front of them). The
  windows keep moving with their racers: the whole road is never filled (memory, and oncoming cars placed far ahead
  would have left that part of the road by the time he gets there). When a racer is put back elsewhere (the player
  left the road), its window is filled where no window was (above).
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
  safety checked again until it starts. The whole band it sweeps counts, not only the two lanes: a car (a wreck) standing
  between the lanes, in neither lane's band, is followed in the decision (stopped for at `S0_STATIC`; the change waits
  until that would not brake it harder than `B_SAFE`) and during the move (its leader is the first car in the band from
  where it is to where it goes). Before (2026-12-13), a car changed lanes right through a wreck on the lane line: the
  flow check's 44 overlapping ticks on AL1.
- **Passing on the oncoming lane** (a car in the lane next to the oncoming lanes): the leader within `PASS_GAP` (70 m)
  is at least `PASS_MIN_DV` slower than it wants to go (not queueing, not itself passing), or stands (going round at
  `GO_V` 9 m/s). The platoon right in front of it (up to 3 cars) is passed as one. Pass speed: its desired speed, at
  least the passed car's + `PASS_DV` (9 m/s), at most `PASS_OVER` (1.25) × the limit. Time: accelerating at `IDM_A`
  until it is `RETURN_GAP` (6 m + 0.2 s of the passed car's speed) ahead of the passed car, + 2 s for the lateral
  moves. Needed: the pass lane is a lane of the other direction and the home lane its own all the way; no car of its
  own direction in the pass lane or moving into it, nobody closing from behind in it, no traffic car of its direction
  behind it (120 m) already passing or pulling out (two cars of a queue pulling out at once ran into each other); the nearest oncoming car far enough for the whole
  pass + `PASS_SAFE` (40 m); the sight along the pass lane (every 25 m a clear line to a car's top there, the road not
  turning more than `BLIND_TURN` 0.9 rad) as far as the pass + an unseen oncoming car at the limit + `PASS_SAFE`.
  While passing the oncoming cars do not brake it; every tick it checks the nearest one: too close and its centre not
  yet past the passed car's → abort (back behind it, slower than it); past the middle → complete faster.
  On roads with dense oncoming traffic passes are rare (a gap of 500 ... 900 m is needed), as they should be.
- **Reactions:** something coming at it in its lane within `EVADE_TTC` (4 s): it moves towards its right edge by up to
  `EVADE_SHIFT` (1.5 m, as far as the road leaves). The player driving at it in its lane (he himself coming
  towards it: not a player ahead of it going its way while another car comes at it in the lane it moves to): it honks within
  `HONK_RANGE` (120 m) or 4 s, and about one car in three (`FLASH_SHARE`, fixed by its `serial`, no random draw) flashes its
  headlights within `FLASH_RANGE` (150 m), once (`FLASH_T` 2 s) per encounter: it can flash again only after the player has
  been behind it or more than `FLASH_RANGE` + `FLASH_END` (50 m) ahead. The player's horn (held) or headlight
  flash (`L`, gamepad LB) from behind within `SIGNAL_RANGE` (150 m), in the player's lane and direction: for
  `YIELD_T` (8 s) it changes to a lane on its right when safe (+1 m/s² of incentive), else it moves `YIELD_SHIFT` (1 m)
  towards the right edge of its lane and slows to `YIELD_SLOW` (0.85) of its speed; otherwise it holds.
- **Horn** (`HONK_LEN` 0.7 s, then `HONK_COOL` 4 s): standing behind a standing racer for `HONK_WAIT` (1.5 s), a racer
  cutting in that makes it brake harder than `CUT_DECEL` (3 m/s²), a racer passing closer than `NEAR_MISS` (0.5 m) at
  `NEAR_MISS_DV` (10 m/s) or more, the player tailgating (closer than `TAILGATE_GAP` 0.5 s for `TAILGATE_T` 2 s), the
  player coming at it in its lane. The sound is the game's (toolkit docs/EXE.md "Horn player"): every traffic honk is
  slot 63 of the race's collision bank (`COLLSWWT`, `COLLSWMT` on TR7; a 0.18 s sample whose loop is held for the
  honk), the model's `.PDN` horn kind (`+0x1c8`) only sets the pitch (table `0x7faa8`, 64 = unity, range 12): CRX
  +675 cents; BMW, JETTA +488; SUNBIRD, WAGON +300; PICKUP, PROBE +113; AXXESS, JEEP, LEMANS -75; RODEO, VANDURA -356
  (`traffic.gd` `HORN_KIND`, `HORN_PITCH`). Played in 3D on the opponent FX bus, full volume at the listener and
  linear to 0 at `HORN_RANGE` (32 m, the game's 127 × (32 m − d) / 32; its curve `0xdf50` on top is not ported),
  Godot's Doppler like the opponents' voices. Not the game's: the triggers above and up to `HORN_VOICES` (4) honks
  at once (the nearest within 32 m; the game plays one honk at a time on voice 4).
- **Engine sound** (stage 3, 2026-12-14; Reloaded's own, the game's traffic engines are not ported): the engine loop of
  an opponent bank `O<car>MB` (slot 67; 69 is the same sample), owner's choice: the pickup (`PICKUP`) and the green
  camper van (`VANDURA`) get the Viper's (`OVIPMB`, `ENGINE_BANK_VIPER`, models in `ENGINE_VIPER_MODELS`) at
  `ENGINE_PITCH_VIPER` 0.8, every other model the Corvette's (`OZR1MB`, smoother) at `ENGINE_PITCH_VETTE` 1.0.
  Traffic has no drivetrain, so the pitch comes from a virtual gearbox: rpm = speed × the gear's `ENGINE_GEARS` value
  (330 / 200 / 140 / 105 / 85 rpm per m/s; gears 1 ... 5), at least `ENGINE_IDLE_RPM` (800, standing), at most
  `ENGINE_MAX_RPM` (4500, top gear); up a gear above `ENGINE_UP_RPM` (3200: at about 10 / 16 / 23 / 30 m/s), down
  below `ENGINE_DOWN_RPM` (1400); the rpm follows at `ENGINE_RPM_RATE` (6000 rpm/s, a shift takes about 0.2 s). The
  sample's rate is `ENGINE_RATE_IDLE` (0.6) at idle and `ENGINE_RATE_UP` (1.25) at 3200 rpm, linear in rpm, times the
  group's factor. Level: `ENGINE_DB` (-6 dB) against an opponent's engine at the same distance, `ENGINE_IDLE_DB`
  (-6 dB) more at idle (linear in rpm up to 3200), and a load term: `ENGINE_COAST_DB` (-5 dB) braking, half of it
  cruising, 0 accelerating (load from the car's acceleration, full at `ENGINE_LOAD_ACC` 1 m/s², eased at
  `ENGINE_LOAD_RATE` 3/s). On top the opponents' distance law, view level, level budget and high shelf
  (docs/SOUND.md, `CarSound.opponent_db`, `view_db`, `field_db`) and Godot's Doppler like the horns; bus Opponent
  Engine (its slider, the cabin filter). Voices: only the `ENGINE_VOICES` (4) nearest driving cars within
  `ENGINE_RANGE` (60 m) of the listener have one, faded out over the last `ENGINE_FADE` (15 m) of the range; a car
  with a voice counts `ENGINE_KEEP` (8 m) nearer when they are picked, so two cars at about the same distance do not
  swap it. A car that leaves the range or the drawn window, wrecks (a wreck is silent) or despawns frees its voice.
  CPU: the pick runs per drawn frame without allocations (a fixed list of 4), the gearbox per tick for the 4 voiced
  cars only (`engine_pick`, `engine_tick`, `_engines` in `traffic.gd`); headless nothing plays. To be tuned by ear.
- **Lights, the states** (`TrafficCar`; drawn by `traffic_lights.gd`, next section): `indicator` (-1 / +1, before and during lane changes and passes), `hazard`
  (wreck; shaken by a hit; stopped by a blocker; last car of a standing queue), `brake` (braking harder than 0.6 m/s² or standing),
  `flash` (headlight flash: 4 flashes in 2 s). The shell's `brake_pos` follows `brake`.

## Lights (stage 3, 2026-12-14)

`traffic_lights.gd` (`Traffic.lights`, stepped by `main._car_lights` after the cars are placed) draws the states; every
knob and the budget: docs/LIGHTING.md 1.8 "Traffic" and 2.6.

- **Head and tail lights** by the racers' rule: "Headlights" Auto / On / Off; Auto = the dark scenes (on the open roads
  every T variant), else each car's own tunnel switch (tunnels, CL3's forest).
- **Brake lamps** while `brake` is set and `BRAKE_HOLD` (0.25 s) after it; the third brake light where the model has one
  painted (AXXESS, CRX, JETTA, PROBE).
- **Indicators** blink from lit at the moment the signal starts, 1.5 Hz ± 8 % per car; `hazard` blinks both sides and goes
  before `indicator`. A wreck keeps its hazard lights on, its headlights stay as they were.
- **Headlight flash**: lenses and glare at `FLASH_GLARE`, by day too.
- Every drawn car has the glowing lamps and their glare at any distance; only the nearest ones light the road (16 cars
  with headlight beams, 20 with the red light behind the car), beams, fog cones and red light alike fading out between
  200 and 300 m from the camera (`CarLights.LIGHT_DIST`). Beams within 120 m cast shadows, as the opponents'; every beam
  keeps its shadow map, its pattern needs it (docs/LIGHTING.md 1.8, the rule).
- **Lamp places:** `data/lights/cars.json` `"traffic"`, texel rects per model (docs/LIGHTING.md 1.8). Models without a painted
  rear indicator use a part of the rear lamp (the entry's `note`).
- Screenshots: `--trafficscene=lane` (a lane change that waits, oncoming cars) and `=wreck` (hazard lights, a braking car;
  `--lookback`: headlights) with `--shotwhen=signal` (shoot when an indicator is lit), AL1 `--seg=650`, `--variant=T`.
- Check: `verify/traffic.gd` scene 6c (the lamps follow the states), `verify/car_lights.gd` 1b (lamp places).

## Wheels (stage 3, 2026-12-14)

`traffic_wheels.gd`: all 12 models have rolling 3D wheels, built with the racers' machinery (`car_mesh.gd`: 3D tyres, arch
cut-out, wells; docs/GRAPHICS.md), without its suspension.

- **The models** have no wheel parts: the wheels are painted into the `side` picture, behind them stand flat strips with the
  tyres' outline (textures `tire`, `whls`, `tir2`, `shad`). The front and rear pictures show no tyres.
- **Table `WHEELS`:** per model, front and rear, the painted rim's centre and radius and the tyre's radius (model units),
  measured by eye on the side picture drawn to scale. Most pictures cut the tyre off at the road (rim centre at 27 units,
  tyre radius 34): the wheel's centre sits at the tyre's radius, 1 unit (`SINK`) in the road, the rim moves up there.
- **Tyre picture:** the rim cut out of the side picture, around it the sidewall in the painted tyre's colours per ring
  (at most `WALL_MAX` bright: the SUNBIRD's, JEEP's and BMW's photos show light grey tyres); the turning blur is the same
  picture averaged around the axle. Width `WIDTH` (0.19 m, the big ones 0.21 ... 0.235 m).
- **Body:** the painted wheel goes with the arch cut-out, what is left of it beside the cut below the sill is cleared
  (`_trim`), the strips are not drawn. The body shader reads its picture before the cut's `discard` (`body_code`): after it
  the cut showed as hairlines where the picture is transparent.
- **Rolling:** per tick the car adds speed x dt (world m/s) to `roll`; a wheel's angle is `roll` / its radius, drawn between
  the last two ticks like the car's place. Standing cars and wrecks do not roll (a racer's wreck neither). Blur by the turn
  per drawn frame, the racers' limits.
- **Steering:** the angle the path needs, atan(wheelbase x heading change / metres), eased at `STEER_RATE`: a few degrees
  in bends and lane changes; a hit's yaw does not steer.
- **Cost:** the four wheels are one mesh, shared with its material by the cars of a model; turn, steering and blur are one
  instance uniform per car (`wheel_st`), set within `ROLL_DIST` (100 m) of the camera only. 99 cars drawn (20 + 20 per km,
  AL1 T node 650, the player parked, `--fxbench=300,900`, Radeon 9070 XT, 1600 x 900): frame 6.56 -> 6.71 ms, GPU 1.18 ->
  1.21 ms. Building a model takes about 17 ms instead of 3: all 12 are built when the window is filled, not at a model's
  first car.
- Check: `verify/traffic.gd` scene 6d.

## Own models (2026-12-28)

`traffic_glb.gd` (`TrafficGlb`): the high-resolution traffic models of the repository nfsse-reloaded-cars (`traffic/<CAR>/<CAR>.glb`:
WAGON VANDURA JETTA LEMANS SUNBIRD CRX PROBE PICKUP; COPMUST loads too, but there is no police yet). AXXESS BMW JEEP RODEO have none
and keep the original look, in the same traffic.

- **Install:** `gamedata/cars/reloaded/traffic/<CAR>.glb` (or `<CAR>/<CAR>.glb`): a subfolder of the race cars' models, so
  `--carglb=<directory>` can point at a checkout of the cars' repository and finds both. Switches as for the race cars (docs/GRAPHICS.md
  "Own car models (GLB)"): panel "New car models", `--carglb=off`; checks (`-s`) draw the originals. A model without a file, or with
  one that cannot be used (reported once), is drawn as before. A switch reloads the track and builds all traffic models anew (`Traffic.drop_models`).
- **Untouched:** collision box, mass, driving. The model lies with its middle on the car's origin, where the collision box is
  (the original pictures sit up to 0.4 m in front of or behind it).
- **One mesh for many cars:** the models have about 18 surfaces, drawn one by one that is 18 draw calls per car and pass. All body
  materials become one surface, the four wheels two (rims, tyres), 3 in all (the originals: 6 or 7). A vertex carries its material's number
  (UV2.x); the materials' values are uniform arrays (`MATS_GLSL`, at most `MAX_MATS` 20), their pictures up to
  `MAX_TEX` 6 samplers, and equal pictures are one texture for all models. The shader is the race cars' (`CarGlb._shader_code`)
  with those parts swapped, so paint, glass, tyres and "Car materials" settings are theirs. Nothing is cut out by alpha, so the
  depth and shadow passes need no fragment shader.
- **Levels of detail:** made at load with Godot's mesh simplifier (`ImporterMesh.generate_lods`, about 10 ms per model; nothing to build or ship):
  about 1/2, 1/4 and 1/8 of the triangles. Godot picks them per car by the size on the screen, in the shadow maps too. `LOD_ERR` (0.03, 0.08, 0.2 m)
  = the error each stands for; it is taken once that is smaller than a pixel (1600 x 900: from about 22, 58, 145 m on). The lamps stay whole in every level.
- **Wheels:** as above (`wheel_st`, one instance uniform per car), with the drawn wheels' places and radii (`TrafficWheels.dims`); fast tyres
  blend to their turning picture. The rims have none yet (spokes can seem to turn backwards); the race cars' blur (`rim_blur.gd`).
- **Lamps:** `cls_light__tail`, `__brake3`, `__head` as on the race cars. Indicators: every `marker_amber` lens within `LAMP_END` (0.6 m) of
  the front or rear end, and `marker_red` at the front (deep orange texels of the same lens), left or right by its side. That leaves out the amber
  repeaters on the fenders and mirrors. Other markers, reversing lights and roof lights stay dark. Beams and glare
  sit on the lens of each kind that looks along the car most (`CarMesh.traffic_lamps`). LEMANS has no front indicators:
  only the amber glare at the headlamps' outer edges. WAGON's front ones are the small lenses in the bumper corners. No model has a third brake light.
  A lit lamp is drawn at least `LAMP_PX` (1.2) pixels high, so far ones neither flicker nor fade, as the originals'.
- **Loading:** about 90 ms per model instead of 20, all of them when the window is first filled (the load of the track, or the density raised from 0), about 0.6 s once more than before; none at a car's spawn.
- **Cost** (AL1 T node 650, the player parked, `--fxbench=300,900 --trafficseed=5`, Radeon 9070 XT, new race car models in both, originals -> own
  models, means of two runs in turn; the frame times scatter by up to 2.7 ms between equal runs):

  | | 1600 x 900: GPU, render CPU, frame | 5120 x 2160: GPU, render CPU, frame |
  |---|---|---|
  | 6 + 6 per km (29 cars drawn) | 3.17 -> 3.11, 2.91 -> 2.94, 8.4 -> 8.4 ms | 5.08 -> 5.17, 2.19 -> 2.22, 6.2 -> 6.4 ms |
  | 20 + 20 per km (75 cars drawn) | 3.68 -> 3.62, 3.24 -> 3.15, 10.6 -> 10.3 ms | 6.17 -> 5.66, 2.93 -> 2.63, 9.6 -> 8.3 ms |

  No difference beyond the scatter.
- Check: `verify/traffic.gd` scene 6d (the installed models: nodes, length, wheels, levels of detail, lamps).

## Hits and wrecks

Every traffic car has a `shell` (a `CarModel` that never runs its physics: its place, heading, velocity and yaw rate
are written every tick), so `car_collision.gd`, the racers' AI and the drawing treat it like any car. Car-to-car
collisions run between the racers and the traffic within 4 nodes of a racer (and so between two such traffic cars: one
pushed into another; elsewhere traffic keeps its gaps). Every contact moves a driving traffic car (`after_collisions`,
`_take_hit`; ignoring a light one made the car a wall of infinite mass the racer bounced off): it takes what
`car_collision.gd` did to its shell, the position correction and the impulse's change of velocity and yaw rate, into its
road state: its speed along its direction (not below 0), a lateral **slide** on top of its own steering that fades at
`SHAKE_GRIP` (7 m/s², its tyres sliding: a slide of v m/s moves it v² / 14 m), and a heading disturbance that springs
back (critically damped at `SHAKE_YAW_W` 3 /s; the slide does not turn it). All contacts of a tick at once.

- **Shaken** (a hit of `HIT_J` 0.4 or more below the crash level, counted `stats.shaken`): for `SHAKE_T` (4 s) after its
  last such hit it shows its hazard lights, slows to `SHAKE_SLOW` (0.6) x its desired speed at `SHAKE_DECEL` (2.5 m/s²,
  moderate), changes no lanes and starts no pass. Behind a car ahead it still brakes as IDM needs; a hit from behind
  that pushed it faster than it wants brings no hard braking, and a car alongside it (the hit's other car, bumpers
  level) is no leader to brake for (braking with a racer braking beside it kept the two together). A lane change in
  progress is called off, a pass aborted (the pass's own abort: back behind the passed car); its lane becomes the nearest
  lane of its direction (again once the slide has faded), it steers back there at its normal lateral rate and drives on
  with the flow. The cars behind follow it like any slow car (IDM).
- **Wreck**: a crash-level contact (`car_collision.gd`'s own crash decision, the event's `crash`: an impulse above
  `CarCollision.CRASH_IMPULSE` 20, the one that puts racers into the crash mode, so a traffic car is wrecked by the
  hits that crash a racer, not by a number of its own), or a shaken car whose centre is pushed past the road's edge (the
  verge), whose heading is off by more than `SHAKE_YAW_MAX` (0.6 rad: spun), or whose impulses since its first hit add
  up to the crash level (a racer pushing it on and on: pushes do not stack without end); these three are counted
  (`stats.wrecks_off` / `wrecks_spun` / `wrecks_pushed`). Until 2026-12-13 every contact from `HIT_J` on made a wreck,
  which filled the road with wrecks in a full field.

A wreck's crash body (`crash_body.gd`) starts from its state after the impulse (with `car_collision.gd`'s crash kick
when the hit was that hard) and moves it on the road plane and against the crash walls as the player's crash mode does,
without the crash mode's end (no driving on, no reset). At rest (its speed on the road below `STAND_V` and turning less
than `WRECK_REST_W` 0.3 rad/s for `WRECK_REST_T` 0.5 s) it is frozen with exactly zero velocity until a hit moves it
again (before, the body kept bouncing on the road plane by a few cm/s and never froze; the sign flips made the racers'
AI take the wreck for oncoming one tick and not the next). A driving car that has stopped (below `STAND_V` and not
accelerating) reports exactly 0 as well. It stays with its hazard lights; traffic behind queues and goes round it via
free lanes or the oncoming lane; it is removed after `WRECK_LIFE` (60 s) out of view.

Mass and inertia of a traffic car: its model's `.PDN` (`SIMDATA/CARFAMS/<NAME>.PDN`, 16.16 at +0x0c inertia, +0x10
mass, toolkit docs/EXE.md), hardcoded as the table `traffic.gd` `PDN_BODY` (the 16.16 raw values) in the units
`crash_body.gd` takes (the racers' fallback: mass 1, inertia 2). The PDN's half extents are 0 for every traffic
model: the box stays the 3D model's. Mass / inertia: AXXESS 0.858 / 1.566, BMW 1.0 / 1.4, CRX 0.5 / 1.566,
JEEP 1.0 / 1.4, JETTA 1.0 / 1.4, LEMANS 1.5 / 1.566, PICKUP 1.0 / 1.566, PROBE 1.2 / 1.4, RODEO 1.127 / 1.4, SUNBIRD
1.0 / 1.7, VANDURA 1.127 / 1.4, WAGON 0.8 / 1.566 (COPMUST, police, not used yet: 1.1 / 2.253). The old estimate,
box area / 8.4 within 0.8 ... 1.6 (the Viper's box gives its 1.04), inertia m × (L² + W²) / 12 (`traffic.gd`
`box_mass`), is kept for the racers' AI only (below).

The PDN values only go into the physics of a contact (`car_collision.gd`, the wreck's crash body). The racers' AI does
not tell obstacles by mass (owner, 2026-12-14: a crash is a crash): the impulse it judges a contact by
(`AiDriver.contact`, `CONTACT_LIGHT_J`) is the event's `j_ai`, worked out with the traffic car's box estimate
(`crash_body.gd` `ai_inv_m` / `ai_inv_i`) instead of its PDN values, so its decisions see the same contact as before
the PDN values. Between racers `j_ai` is `j`.

## Racecraft (the opponents)

`traffic.ai_view` puts the traffic within 16 nodes behind / 110 ahead of an AI into its racecraft (`AiTactics.others`)
and marks it `AiTactics.Kind.TRAFFIC` (docs/AI_RACECRAFT_DESIGN.md 5: a hard car). Since 2026-12-14 a traffic car is
predicted from the plan it publishes (below; design 14.14), as an AI racer is from its published plan; a wreck, or a
car out of sight (remembered), is predicted at its road lateral (it keeps its lane) at its speed. Since 2026-12-13 (B2a,
docs/AI_RACECRAFT_DESIGN.md 14): a traffic car is steered around, early and at full speed, however tight the line; it
is tested where the AI's model run meets it; a car with room on one side only bounds every path; an oncoming car is
never braked for unless no path avoids it; the AI follows a traffic car only while its plan has no line past it. A
traffic car the AI's nose already touches (a wreck it pushes) caps the speed at the follow speed for that gap.
Traffic past the finish line stays visible (the line rule is for the parked racers). With traffic on the road the
racers park on the right, off the tarmac (`AiDriver.traffic_on`, set by `Opponent.prepare`), so the lanes stay free.
Without traffic `kinds` is empty and nothing of this runs.

### The published plan

Each traffic car tells the racers' AI what it is going to do (`Traffic.plan`, owner 2026-12-14, option A'): its own
driving model (`_drive`: `_perceive`, the offset reset of `_decide`, `_pass_tick`, `_lane_tick`, the lateral move, IDM)
rolled ahead over the AI's horizon (`AiTactics.HORIZON_T` 5 s, a place, a lateral and a speed per `AiTactics.STEP_T`;
`PLAN_SUB` model steps each, numerical) from its state now, with its decisions frozen: nothing new starts (no lane change,
no pass, no yielding), what runs goes on (a lane change, a pass and its return), and so does what it has decided on:
braking for a car ahead, braking for and evading a racer coming at it in its lane (`EVADE_SHIFT` to its right, the
`B_MAX` braking while the racer is still in its path where they meet), the slowing and the lateral slide of a shaken car.
The other road users stay as they are now: a racer keeps its speed along the road, its lateral place and its lateral
speed (as traffic perceives it each tick: where it is, plus that speed to where they meet); another traffic car keeps its
speed and moves to the lateral it steers to (`LAT_V`). So the plan answers "what does this car do if the racers go on as
they are"; it does not guess what the racers will do. That is a loop on purpose: the AI plans from the traffic's plan,
the traffic reacts to where the AI is, and a racer that changes its line changes the traffic's next plan. Rolled when an
AI asks for it (its decision, `_live`), once per tick and car (`plan_tick`); a wreck has none (its crash body moves it).

How well it holds (`verify/full_field.gd --plancheck`, the 26 races of the matrix below, about 97 000 samples per time:
the plan against where the car was 0.5 / 1 / 2 s later, next to the old prediction "keeps its lane and speed"; mean |error|
along / across the road in m, cars hit in between not counted):

| moment | 0.5 s plan / old | 1 s plan / old | 2 s plan / old | 2 s, the largest: plan / old |
|---|---|---|---|---|
| all | 0.03 / 0.13, 0.00 / 0.02 | 0.09 / 0.39, 0.01 / 0.05 | 0.40 / 1.34, 0.03 / 0.11 | 20.6 / 18.6, 3.5 / 2.5 |
| a racer coming at it in its band (6 s or less away) | 0.11 / 0.21, 0.01 / 0.04 | 0.45 / 0.69, 0.03 / 0.14 | 1.98 / 2.33, 0.15 / 0.31 | 20.6 / 18.6, 3.5 / 2.4 |
| braking (harder than 1.5 m/s^2) | 0.07 / 0.29, 0.00 / 0.02 | 0.15 / 1.06, 0.01 / 0.05 | 0.58 / 3.78, 0.02 / 0.11 | 17.0 / 18.3, 1.4 / 2.5 |
| other | 0.01 / 0.11, 0.00 / 0.01 | 0.04 / 0.32, 0.01 / 0.04 | 0.15 / 1.08, 0.02 / 0.08 | 18.5 / 17.4, 2.3 / 2.5 |

Where nothing comes at it the plan is what the car does (along 0.15 m after 2 s against 1.08). Head-on it is only a
little better than the old prediction: there the traffic car's braking and evading follow the racer's next moves, which
the plan by design does not know (a racer that leaves the car's lane ends its braking; one that stays makes it brake to a
stop). The largest errors are those cases, and leaders that brake for something the plan's frozen world does not have.

## CPU

Far cars (more than `FAR_DIST` 400 m from every racer) look for their leader every `FAR_EVERY` (3) ticks; their
moves run every tick; cars outside the player's window are not drawn. Measured (the traffic's tick alone, 2026-12-13):

| Scene | 3 + 1.5 per km | 6 + 3 per km |
|---|---|---|
| one racer (`verify/traffic.gd` flow AL1 / CY1) | 12 / 11 cars (max 15 / 18), 0.15 ... 0.3 ms | |
| full field together (`verify/full_field.gd`, AL1 / CL1: one merged window) | 12 / 13 cars (max 17 / 21), 0.29 / 0.30 ms | 25 / 27 cars (max 35 / 44), 0.52 / 0.55 ms |
| 8 racers spread over AL1 (`verify/traffic.gd` spread scene, 3 ... 4 windows) | 40 cars (max 47; seeds 0 ... 8: 26 ... 54), 0.76 ms (worst 1.9; seeds 0.5 ... 1.0) | 83 cars (max 92), 1.46 ms (worst 8.1) |
| load (16 + 16 per km, one racer) | 49 cars (max 69), 1.2 ms | |

The F3 text shows the live numbers (cars, windows, ms per tick).

## Command line (main.gd)

`--traffic=<n>` both densities, `--traffic-own=<n>` / `--traffic-oncoming=<n>` one direction's, `--trafficseed=<n>` the
traffic's random seed. Seed per race (owner, 2026-12-13): in the windowed game every race start (and a new track) draws a
new seed (`Traffic.random_seed`, `reset_window` with `race_start`), so no two races have the same traffic; the drive log's
`# setup` line holds it (`traffic_seed=<n>`), and `--trafficseed=<n>` replays that race's traffic. Refills during a race
(a new density, a screenshot's new place) keep the race's seed; a player put back on the road does not refill (only his
window where no window was, from the running random stream). Headless runs and the checks keep the fixed default seed
(reproducible). `--trafficscene=pass|queue` a staged scene (screenshots;
the traffic's own spawning off): `pass` a slow car 670 m behind the player and a faster one behind it, which passes on
the oncoming lane (AL1 `--seg=1079 --lat=6.8 --stand --lookback`); `queue` a wreck 32 m ahead, two cars queueing,
oncoming traffic. `--shotwhen=pass|queue` (with `--shot`): shoot when a car is beside the one it passes / when two
stand. `--lat=<m>` the `--seg` start's lateral.

Keys: `L` / gamepad LB = headlight flash (traffic ahead makes room), `H` / R3 = horn (the same).

## Checks

`verify/traffic.gd` (in `verify/run_all.sh`). Every scene fills the window as main.gd does: at the track's load and again
at the race start.
1. Flow: AL1 and CY1, a race start: the player's car on its grid place of a single race (slot 7 of 8), held through the
   countdown (the start camera running, as main.gd's `cam_eye`), then driven by an AiDriver through the default
   densities (3 + 1.5 per km, CY1 6) for 120 s (`--seed=<n>` another traffic seed). After the start's fill: the cars in the
   start area and none in the grid's way. From tick 0: no NaN, no overlap of two driving traffic cars, nothing
   appearing / vanishing in view (its own test, not the manager's: from the driver's eye, both chase cameras and the
   start camera; every spawn has its own number, so a pooled `TrafficCar` that comes back counts as new). Printed (not
   a failure): lane changes, overtakes and passes (whether a random 120 s sample holds one depends on how the AI-driven
   player drives: checked in scenes 2 and 2b instead), cars leaving at the road's ends in view, new cars beyond
   `VIEW_DIST` a camera has a line to, the time headways (every second, every driving car: gap to the car ahead in its
   lane / its speed; the share within 3 s).
2. Pass: a slow and a faster car on the 1 + 1 straight of AL1 (node 915), an oncoming car after 2 s: the faster one
   passes on the oncoming lane, no contact.
2b. Overtake: AL1 node 610 (two lanes in the player's direction from node 597 to 848), a slow car in the right lane and
   three faster ones behind it: all three get ahead of it by lane changes, no contact.
3. Blocked lane: the player's car standing in its lane, three cars behind, oncoming traffic: they stop without contact,
   honk, go round.
4. Wreck: the same with a traffic wreck; once it is at rest its velocity is exactly 0 with no sign flip for 10 s.
4b. Wreck between the lanes: a wreck on the line between AL1's two lanes of the player's direction (node 650), a slow
   car in the left lane beyond it, four cars behind: no overlap, no contact, all past it (before the fix: 2494
   overlapping ticks, two cars stuck).
4c. Hits: the player's car (kinematic until the first contact, then braking) hits a traffic car at 22 m/s on AL1's 1 + 1
   straight, a follower 60 m behind it: from the side (drifting across from the oncoming lane at 4 m/s) and from behind
   (7 m/s faster) the car is shaken, not a wreck, and back in its lane, driving, its hazard lights off 14 s after the
   hit, no contact of the follower with it, no overlap; from behind 55 m/s faster (crash level) it is a wreck.
5. Standing player (its physics running, brake held), three cars behind, oncoming traffic: straight in the lane, at 40
   and -35 degrees across it, half on the shoulder, on the shoulder at 30 degrees: 0 contacts with the player.
6. Braking player: at 25 m/s in its lane, a traffic car behind (at its own following gap; 12 m behind as after a
   cut-in), the player brakes as hard as he can (about 9.5 m/s²) to a stop: the follower stops behind him without
   contact (when physically possible: braking at `B_MAX` one tick later; printed), its least gap printed.
6b. Spread racers: eight AI-driven racers spread over AL1 in four groups (400, 600, 3900, 4100 = the player, 7500, 10600,
   10800, 11200 m: four windows), the default densities, 40 s; every racer has traffic in its window from the start,
   nothing appears / vanishes in the player's view, no new car within 150 m ahead of or 30 m behind a racer (the fills,
   the window ends), the fifth racer put 1500 m further on after 15 s (its window filled anew), no overlap.
6d. Wheels: every model has four 3D wheels standing on the road; the installed own models load and fit ("Own models"); a car of the player's direction and an oncoming one turn
   them forwards by speed x time / radius every tick, a car standing behind a wreck and a wreck do not.
6e. Headlight flash (AL1): the player drives at an oncoming car in its lane, out of it for a second on the way: a car that
   flashes (`Traffic.flashes`) does so once, within `FLASH_RANGE`, another one never, both honk; he passes a flashing car
   of his own direction fast from behind: no flash; such a car behind him changes to the left lane while an oncoming car
   swerves into that one: no flash and no honk at him (before the fix: both).
7. Load: 16 + 16 cars per km, the time per tick.

On a one-way road (CY1) the flow also checks every tick that no car drives against the road and over the run that
every lane holds traffic.

Numbers (2026-12-15, 3 + 1.5 per km, CY1 6, default seed): flow AL1 10.5 cars (max 13), CY1 12.3 (max 17); in view from tick 0
appeared 0, vanished 0 on both, overlaps 0; time headways within 3 s AL1 0 %, CY1 10 %. Pass scene: passed at 10.7 s;
overtake scene: 3 of 3 ahead within 44.6 s. Standing player: 0
contacts in all 5 scenes, least gaps 3.2 / 1.2 / 1.4 m (straight / 40 / -35 degrees; on the shoulder the lane stays
free). Wreck: at rest after 0.5 s, then 0 ticks with a velocity other than 0. Braking: least gap 6.1 m (own gap, 57 m
at the braking) and 5.1 m (12 m behind), 0 contacts. Wreck between the lanes: 4 of 4 past within 10.4 s, 0 overlaps.
Hits: from the side impulse 1.8, pushed 0.6 m out of its lane, heading off 2.0 degrees, lowest speed 13.2 m/s; from
behind impulse 3.1, lowest speed 15.8 m/s; both back in their lane, 0 follower contacts, 0 overlaps; the crash-level hit
24.2: a wreck.
Spread racers: every racer with traffic in its window at the start (4 ... 7 cars of its direction), 3.4 windows on
average, 39.6 cars (max 43), appeared / vanished in the player's view 0, no new car near a racer's nose (the nearest
251 m ahead), the jumped racer's window filled (5 cars), 0 overlaps. `--overlaps` prints a line per overlapping pair (each car's state: lane change, pass, wreck, its leader).
New cars beyond `VIEW_DIST` in a camera's line: AL1 4, CY1 2 in 120 s (1 to 2 pixels). Load (16 + 16): 45.3 cars
(max 62), 1.3 ms per tick.

A bug this check now guards: the race start's second fill (main._reset after the track's load) dropped the racers'
proxies from the list the traffic searches for its leader, so traffic did not see the player any more and drove into
him when he stopped (owner, 2026-12-13); the old scenes filled only once.

`verify/full_field.gd --traffic=<n>` (`--traffic-own=` / `--traffic-oncoming=`): the full field with traffic around every
racer (not in run_all). Printed: race times, wrecks, contacts, the cars and windows, the traffic's time per tick, and the
racer / traffic contact episodes by what the traffic car was doing (oncoming, wreck, shaken by an earlier hit, passing,
lane change, own lane from behind / from the side; hard = impulse 2 or more). `--trafficseed=<n>` another traffic seed, `--player-late=<ticks>` the
AI-driven player starts that much later (behind the field, as a slow human), `--player-strength=<s>`.
Contacts with traffic past the finish line are printed, not judged (owner, 2026-12-13: no concern); so is where a car
that touched traffic there comes to rest, and a race order jump that a recovery explains. Numbers (4 + 4 per km,
2026-12-13, traffic around every racer; the field stays within one merged window on both roads): AL1 mean finish
192.0 s against 159.8 s without (+20 %), 14 wrecks, 4 racer / traffic crashes (6 in all); CL1 169.3 s against 146.7 s
(+15 %), 13 wrecks, 4 crashes; CL1's winner parks against a wreck past the line (612 contacts there, not judged).
Before (traffic around the player only): AL1 +23 % / 14 / 2, CL1 +9 % / 10 / 2. The race reacts chaotically to the
traffic: the lane-change fix alone (same window) gave AL1 +17 % / 9 / 2, CL1 +29 % / 16 / 4. Without traffic the
output is line-identical (but for the times).
Light hits (2026-12-13, 3 + 1.5 per km, seeds 0 ... 5 on AL1 / AL2 / CL1 / CL2, 24 races): with every hit from `HIT_J` on
a wreck, 194 hard racer / traffic episodes (61 of them into a wreck), 35 crash-level, 174 wrecks, the mean finish +9.5 /
+10.4 / +14.8 / +9.4 % against no traffic, 61 recoveries; with the shaken state 167 hard (16 into a wreck), 37
crash-level, 61 wrecks (of them 3 shaken cars pushed off the road, 24 pushed on), +7.8 / +11.1 / +12.5 / +7.3 %, 32
recoveries. Per seed the race reacts chaotically (one AL2 seed alone: 21 hard episodes).

`--plancheck` (with traffic): the published plan against what each car then did (above, "The published plan"); the race
itself is the same with and without it.

`verify/ai_traffic.gd` (in run_all): the racers' AI against scripted traffic, ten scenes on AL1; `--field` / `--flow`
measure a race or a drive through random traffic (docs/AI_RACECRAFT_DESIGN.md 14.2, 14.8, 14.10).

## Open

- Racers vs traffic (docs/AI_RACECRAFT_DESIGN.md 14.10): the AIs no longer brake for traffic and take the gaps, but
  still crash head-on where their line is in the oncoming lane and the sight is short (blind bends, crests), and into
  the wrecks that follow: the race with 4 cars per km takes them 20 % (AL1) / 15 % (CL1) longer than without (traffic
  around every racer, 2026-12-13; around the player only: 23 % / 9 %, 36 % / 25 % before the one-sided bend budget of
  14.12). Seen in full_field CL1 runs: a racer pushing a wreck for 15 s, a winner parked against a wreck past the
  line, racers held up in the run-in at 6 + 3 per km (the run-in check fails there): racer AI, not traffic.
  Next: the oncoming half as a gap (stage B2b), after the owner's drive. Predicting traffic from its own plan (2026-12-14,
  above) did not reduce the hits (docs/AI_RACECRAFT_DESIGN.md 14.14): most oncoming ones are seen less than 2.5 s before.
- The rest of stage 3, stage 4 and police (above).
- The road's ends: a car that reaches one leaves there even in view (counted, `stats.end_in_view`): oncoming cars at the
  road's start behind the player (rare now: the start fill puts none behind the front row), cars of his direction past
  the finish. Not solved; an idea: cars stop at the road's end like at a lane end and leave when out of view.
- Cars beyond `VIEW_DIST` (1000 m) count as out of view: on long straights a car may enter the window's ends (1600 m
  ahead, 1100 m behind) in a line of sight, 1 to 2 pixels small.
