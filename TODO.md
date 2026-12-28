# NFSSE Reloaded: open points

One list for everything known to be missing, approximated or unconfirmed in NFSSE Reloaded. Details and
addresses are in toolkit/docs/EXE.md; this file only tracks what is left. Tick or remove an item when it is done.

Status words: **missing** = not ported; **approx** = ported with assumed values; **unconfirmed** = ported from a
static reading, not checked by emulation or in the game.

The Remastered tracks (the optional track world that follows the original, `--remastered`) have their own list,
[REMASTERED_TODO.md](REMASTERED_TODO.md), and their playbook, [docs/REMASTERED.md](docs/REMASTERED.md).

## Physics

- [ ] Analyse the road grip bonus on banks (`CarModel._track_bonus`, EXE 0x4071c): on banked corners (TR4 nodes
  300-335) the axle limits rise from about 12 to 42, so a car turns 3-5x more per steering angle than on flat ground;
  the owner feels it too strong while driving. Check against the EXE in detail (own work item): the roll term
  |roll| x |v| / 64 (units of `roll`, which roll the game uses: the car's or the road's, sign, per tick or once),
  the left-out downforce term, the cap of the bonus, and tick-by-tick with the Unicorn harness on a banked node
  (verify/emu, there is no banked case yet). If the port is wrong, fix it in `_track_bonus`, then
  `AiDriver.grip_c` (it repeats the formula for the speed profile, see "AI opponents") must follow, and the AI's
  strength sweep (`verify/ai_drive.gd --all`, `--all --behind`) must be redone.
- [x] Crash mode (car mode 4, `crash_body.gd`): start `0x1cb14` / `0x1cbb0`, kick `0x78204`, crash tick `0x1cfe0`
  with integrate `0x2c9c0`, plane `0x2a334`, impulse `0x2a918` (its in-place cross product kept), crash walls and
  tunnel ceiling (`0x1d14f`, road frame `0x7dbd8` in fixed point), countdown and ends (drive on `0x1ceb4`, reset
  `0x1d8a8` with the lane table `0x7d15c`). Emulated: `verify/emu/crash.py` (trigger and kick exact, body within
  mm for ~10 ticks, 25 of 28 runs end alike). Left:
  - **missing** the racers' PDN values: body half extents, mass, inertia (SIMDATA/CARFAMS/<car>.PDN, Huffman, read
    by `0x1e9cc`) are not used: they could be hardcoded like the traffic models' (`traffic.gd` `PDN_BODY`);
    `car_model.gd` `_crash_setup` reads only a `"crash"` entry of gamedata/cars/<CAR>.json (nothing writes it): the model
    box, mass 1, inertia 2 stand in (Viper: 0.962 / 0.574 / 2.262, mass 1.04, inertia 2.03). Wiring them changes
    the racers' collisions and crashes (run_all, full_field).
  - **approx** integrate `0x2c9c0` / rotation `0x2c894` in float (the game: sine table, atan2 `0x927b0`, 16.16);
    ~1e-4 per tick, enough to part the chaotic runs after ~10-15 ticks. An exact port is possible but costly.
  - **missing** the traffic check `0x1d7fd` (timer = 1 when a car approaches), the rpm to 1500 for car 1
    `[0x5c270]` in mode 4. Car-to-car contact in mode 4 and the opponent in mode 4 run through Reloaded's own
    `car_collision.gd` (2026-12-07), not the game's code.
  - Crash camera (`crash_camera.gd`, EXE.md "Camera" / "Crash camera"): timer `[0x65c98]` (60 per crash tick
    `0x1d7db`, cleared at the end), attitude check `0x14de8` (emulated: `verify/emu/crash_cam.py`), the per-tick
    switch `0x6324c` to the road camera mode 13 and back through 10 / 11, the view key refused while the timer
    runs (`0x14aa9`), modes 13 (type 4) and 10 / 11 (type 3), the 6 m clamp `0x13e9a` (car `+0x88` = the car,
    `+0x512` = 4 = crash mode), the chase views' offset easing after a mode change; checked headless by
    `verify/crash_camera.gd`. Left: **unconfirmed** in the game (static reading; e.g. that mode 13 also comes up
    when the car faces the wrong way or spins without a crash, 2 s after it is straight again); **approx** the
    first update of mode 13 starts from the drawn camera of the last frame, float easing; Reloaded decisions:
    by default only the crash mode switches to mode 13 (panel "Classic camera" / `--classiccam` = the game's attitude
    check, spins and wrong way included, 2 s hold); look back in modes 2 / 3 (bumper camera in 0 / 1) and, without
    the classic camera, in 10 / 11, the camera pan also turns modes 10, 11, 13, the view
    list (panel) sets the next mode and switches only once the timer is 0, the old Reloaded camera has no crash
    camera; the view key's other columns (`+0x1c` other car, `+0x20` not racing: road cameras 4 ... 7, 9, 12)
    **missing**.
  - Impact sound (`0x52e40` type 4 = slot 37 / type 2 = slot by impulse × 20, `0x52c38`) is played by sound_logic.gd /
    car_sound.gd (emulated: `verify/emu/crash.py` impact ticks / impulses, the retired `sound.py oneshots` slot / volume /
    pan). Left:
    slide sound in the crash **approx**.
  - **unconfirmed** in the game: the look of a crash (only emulated).
- [ ] Slip angle quantisation: very small steering angles (< 1 unit) turn 15-30 % more than in the game.
- [x] ABS and traction control (PBS `0x334` / `0x338`, player options `[0x4da5f]` / `[0x4da5b]`, loader `0x51046`,
  game defaults ABS on / traction control off from the menu `0x73a80`): no wheel lock and friction-circle clamp
  with ABS (`0x3f88e`, `0x3f6fd`), the analog brake without ramp (`0x48b23`), slide amount cleared (`0x3fb2c`);
  traction control: first gear 3/4 drive (`0x40a81`), friction-circle cut (`0x3f655`), throttle − 12 (`0x40bc0`), no
  lateral /8 while spinning (`0x3fa82`). Active (`+0x4b6` / `+0x4b2`) only on every 4th tick (`0x409e5`, tick flag
  `0x10` of `[0x4f1bc]`). Emulated: `verify/emu/aids.py` (speed within 0.03 m/s, active ticks equal). Left:
  **unconfirmed** in the game; the port runs the input every tick, the game every second one (unchanged assumption).
- [x] Nitro block `0x3ed8e..0x3eea8` (the "burnout / forced throttle" block): NITRO cheat `[0x4cca0]` (N + Shift /
  B, 2 s boost, 2 s lockout) and the B + R + W combination with the automatic (`[0x4ccac]`); `verify/emu/nitro.py`.
- [ ] Drag / 8 while roll > 10 (`0x3f30d`) **missing**.
- [ ] Rally mode yaw controller `0x41365` **missing** (cheat only).
- [x] Gearbox: start in N, the shift keys `0x48714` (automatic selector R / N / D, manual up / down incl. N and
  R, the manual's clutch countdown in the input code), the selector forcing the gear in R / N (`0x40a56`), the
  saved pedal `+0x3b5`; the old automatic reverse on the brake is gone. Emulated (`verify/emu/gearbox.py`, real
  input `0x48990`): gears, clutch and pedal on the same tick in every case, speed within 0.02 m/s (a launch from
  revs shifts to 2nd one tick early). The keys are ignored while the race clock `[0x65c94]` < 300: done in
  race_start.gd (race simulation only; car_model.gd still documents it as left out). Reloaded can switch
  automatic / manual while driving (the game: once per race).
- [x] Sign hit box: the model's box as in the game (`+0x64e` width x, `+0x64a` length z, full extents, compared
  with their halves in `0x1ee80`), from the `cfm.py` export (Viper 4.52 × 1.92 m); PBS length/width without one.
  AL1 drive unchanged (props hit 3, prop_hit.gd 57 of 60 either way).
- [ ] Sign gate `0x1c918` (`+0x80` outside lanes x lane width) assumes `+0x80` = offset from the road centre.
- [x] Track node modes (`track_modes.gd`, `race_end.gd`): no node mode reaches the physics, walls or camera (static
  reading of every reader of node `+7`); sound was already ported; the mirror background in tunnels, the end of
  the open roads (finish line 181 nodes before the end, the game's take-over `0x10180`, start-area hold) and
  Reloaded's tunnel light are in. Left: the take-over is **unconfirmed** (not emulated, no game comparison; with
  the handbrake ported it turns the car across the road: AL1 at 237 km/h stops after 8.1 s, no crash); mode 8 (CL3
  redwoods) mirror colour; circuits finish after the race's laps since 2026-12-11 (Stage B). The crash-mode walls per mode (`0x1d173`,
  ceiling in mode 4 `0x1d364`) are in with the crash mode.
- [x] Race simulation option (panel "Configure Race…" / "Cancel Race", `--race`, default off; the checkbox was removed 2026-12-07): the race-end logic of `race_end.gd` (finish
  take-over, start-area hold, HUD FINISHED / NOT RACING) runs only with it on (`RaceEnd.enabled`). Always on: a
  car that leaves an open road (2 m past the last node or behind node 0, or 10 m below the road) is reset to the
  start as with R (with an opponent racing only the player's car, the race goes on: 2026-12-09); this replaced the old hold at the last node. The start countdown (`race_start.gd`) hangs on
  the same switch; switching it on resets the car and starts the countdown.
- [x] Handbrake (`Space` / gamepad A, car `+0x3f5` from control word bit `0x8000`, `0x489e0` / `0x48ad2`): rear drive 0
  and rear brake force 40, the front brake stays (`0x40b2b`; the docs said "front 0"), the longitudinal braking
  limit as with brake > 100 (`0x40ec7`), friction circle scaled (`0x3f70e`), a rear axle over 1.25 × limit locks
  with ABS too (`0x3f8df`), ABS / traction control off (`0x409ee`); rally mode: brake pedal 250 instead
  (`0x40944`). The rpm clamp (`0x3ed41`) writes the same field: over 11000 rpm the car brakes like with the
  handbrake for that tick (both writers confirmed, emulated in `aids.py` "overrev"). race_end.gd sets
  `car.handbrake`. Also ported in that branch: on track number 3 (TR1) outside segments 98..464 the braking limit
  also caps the lateral sum (`0x40f1d`). Left: the start-grid write (`0x51862`, no direct caller found) and the
  debug call `0x78c30` (only active with `[0x174f8]` = 4, never written) are not ported.
- [x] Car-to-car collisions (2026-12-07, `car_collision.gd`, docs/PORT_STATUS.md "Car-to-car collisions"): Reloaded's
  own (not the game's `0x1c878` / `0x2afb8`, see toolkit docs/EXE.md "Car-to-car collisions"), player and opponent
  alike; check `verify/car_collision.gd`. Open points under "AI opponents" below. Traffic: Reloaded's own (below,
  docs/TRAFFIC.md); police: **missing**.
- [x] FIXED 2026-12-03 (`_roll_pull` now wraps the node heading step; verify/phantom_drive.gd shows 0 roll-pull ticks, laps faster; to be confirmed by the author in the game; the cause text below is kept for the record). Phantom collision on Rusty Springs (TR1) and TR2-TR4 (the author, 2026-12-03): shortly before the first arch ahead of the
  last right-hand bend, on the inside of the bend, something rams the car. It is not the track walls (barrier
  distance). Suspects: a prop/sign hit box (`prop_hit.gd`, props hit 3 on the AL1 drive; check TR1 separately) or a roadside object
  placed too close to the road, the sign gate `0x1c918` (`+0x80` assumption, see above), or the TRI wall type /
  shoulder data at those nodes. Find the segment (HUD, near the end of the lap), log what the car hits
  (prop index, wall tick, which force), and compare with the game: is there an object there, and does the game
  hit it too?
  **Same problem on TR2** (the author, 2026-12-03, screenshot with the HUD map: the bend in the left half of the
  map, the car in the tight left-hand bend on a descent): there the invisible thing is on the **outside** of the
  bend. Both are circuits (TR1, TR2) in tight bends, so look for a cause they share before chasing single props:
  e.g. the barrier/wall distance or wall type of nodes in a tight curve (inner/outer side swapping with the
  bend direction), the sign gate or prop boxes placed along the curve, or the road's lateral limit
  (`track_road.gd`) where nodes are close together. Check a closed-road-only code path as well.
  **And on TR3** (the author, 2026-12-03, screenshot at the church, chase view): the same invisible hit, at least
  in the middle of the road, so it is not tied to bend sides or to one side of the road. Three tracks, three
  places: look for something systematic (a road-wide check, e.g. the sign gate/prop hit boxes with a wrong
  lateral offset on circuits, or a wall/knock test using the wrong node) and log the hit's source on all three.
  **TR3 a second time** (the author, 2026-12-03, screenshot in the forest, chase view, map: the last right-hand bend
  before start/finish): again an invisible hit, in a stretch with tall tree walls on both sides. So TR3 has at
  least two places (church, forest bend); note the segments of all of them and check whether they share a node
  property (wall type, shoulder, prop/sign gate) in the TRI.
  **TR4 too** (the author, 2026-12-03, screenshot at night, chase view, map: a fast left-hand bend, the car near
  the right edge with a guard rail): the same push. Four circuits now (TR1-TR4), so a shared cause is likely.
  **Symptom (the author):** the car is pushed sideways and the crash sound does **not** play. The wall-hit branch
  plays it for a hard wall (wall type 0 in the TRI, `0x4036b`/`0x4041a`), so this is probably not that branch:
  look at the softer lateral push (wall types other than 0, the shoulder/surface code `0x4030c`/`0x403c3`, the
  lateral limit) and at the prop/sign hit (no crash sound?) first. Log which branch pushes the car.
  **Cause found (2026-12-03), fixed in car_model.gd:** not the track data and not a wall or prop, but
  the heading pull while rolled, `CarModel._roll_pull` (`0x41565`). It takes `heading[next] − heading[this]`
  unwrapped; where a node pair crosses ±180° the step is ~±357°, and on a banked node (|roll| > 3 units) the
  heading turns by sin(roll) × v × 2π / 128 per tick: 15° (TR1) to 40° (TR2, TR4 with 20° bank) per tick for 3 to 4
  ticks, the car loses 20 ... 35 m/s, no wall tick, no prop hit, no sound. Such nodes exist only on TR1-TR4:
  TR1 seg 328, TR2 412 / 479 / 646, TR3 655 / 838 / 927, TR4 713 (`toolkit/nfsse/track_anomalies.py`; TR5-TR7 and the open
  roads wrap only on flat nodes). The EXE does not do it: one emulated tick with roll 10 on these nodes gives the
  small pull of the real 1 ... 3° step (`verify/emu/heading_wrap.py`), so the docs' "not wrapped" must be read as
  "the EXE's arithmetic wraps it" (a ~0.01 unit offset at the ±180° wraps remains, at 0/360° none).
  `verify/phantom_drive.gd` (TR1-TR4, three lanes) logs every push with its source: all pushes without a wall or
  prop are these roll-pull ticks; with `--unwrap` (continuous headings, CarModel untouched) none are left.
  Fix done: `_roll_pull` wraps the step with `wrapf(d, -PI, PI)`; AL1 reference values unchanged.
  Spots: TR4 713 is in the fast left-hand bend 673-748 (bank 20°); TR2 479 in the tightest left-hand bend 460-513
  (412 and 646 in the right-hand bends 384-427 and 597-684); TR3 655 in the right-hand bend 637-670 (church?), 927
  in the tight right-hand bend 917-943 (forest), 838 in the left-hand bend 794-854 (fires only above 3 units of
  roll); TR1 328 is 14 nodes before the right-hand bend 342-368 (the third of four), not the last one: check
  with the HUD segment. Other data oddities (not circuit-specific, open roads have them too): nodes where
  barrier − half car < verge, so the wall fires at the visible road edge (TR4 513-520 L, TR6 198-199, TR7 469-471,
  AL1 596, CL1 236), barrier steps of 3 ... 11 m between neighbours (TR5, TR7 991), signs whose hit zone reaches into
  the road (hit = sound slot 33 only, no force). Blender overlay: `toolkit/nfsse/collision_glb.py` (docs/PORT_STATUS.md "Collision
  data in Blender").
  From the sound port (2026-12-03): a prop/sign hit plays slot 33 and does not move the car, the crash mode plays
  its impact sound, a type-0 wall above 6 m/s across plays slot 35. A silent sideways push is therefore the wall
  branch `0x40461` at a wall with fence type ≠ 0 (or below 6 m/s across), which is silent in the game too.
- [ ] Own traffic AI (the author, 2026-12-03). Stages 1 + 2 DONE 2026-12-13 on branch `traffic` (`traffic.gd`,
  `traffic_car.gd`, docs/TRAFFIC.md, check `verify/traffic.gd`): window around the player, exponential gaps, both
  directions, all lanes incl. splits / merges, speed limit array (curvature + the track's posted limit), IDM following,
  MOBIL lane changes, passes on the oncoming lane (sight, oncoming gap, abort), going round wrecks and standing cars,
  horn, reactions to the player's horn and the new flash key (L / LB), wrecks via the crash body, hard cars in the
  racecraft, drawn with the 12 traffic models. To be checked in the game by the owner. Owner's first findings fixed
  2026-12-13: a car popping up ahead right after the start (a spawn from the road's start end slid 200 m inwards, into
  the dip after AL1's grid that the chase / start cameras see: in view is now tested from those cameras too), the start
  area pre-filled (not the grid, not the oncoming road the grid needs), separate densities for the player's direction
  and oncoming (default 6 + 3 per km), traffic driving into the stopped player (the race start's second fill lost the
  racers' proxies). Second round (2026-12-13): defaults halved to 3 + 1.5 per km; mixed headways
  (bunched traffic; replaced 2026-12-15: one uniform random gap per direction, docs/TRAFFIC.md "Distribution"); a settled wreck reports exactly
  zero velocity (its jitter flipped the racers' AI between oncoming and same direction); two cars no longer start to
  pass the same queue at once; `verify/traffic.gd` checks overtakes in a scripted scene instead of the random flow.
  Third round (2026-12-13, branch `traffic-ai`): a lane change sweeps the whole band between the lanes (a car changed
  lanes through a wreck standing on the lane line: overlapping traffic cars; new check scene); traffic for every racer
  (each racer its own window, overlapping windows merged, a racer that joins or is put back elsewhere gets its window
  filled out of the player's view and clear of every racer's nose; only the player's window is drawn; new check scene
  with eight racers spread over AL1).
  Open:
  - the road's ends: a car leaves there even in view (rare; docs/TRAFFIC.md "Open");
  - stage 3: lights DONE 2026-12-14 (`traffic_lights.gd`: head / tail / brake lights, indicators, hazard lights, headlight
    flash; docs/TRAFFIC.md "Lights", docs/LIGHTING.md 1.8 "Traffic"; to be checked by the owner in the game);
    rolling 3D wheels DONE 2026-12-14 (`traffic_wheels.gd`, all 12 models; docs/TRAFFIC.md "Wheels"; to be checked by the
    owner in the game). Open: material maps for the traffic models; engine
    sound DONE 2026-12-14 (Corvette bank OZR1MB, the Viper's OVIPMB lower for the pickup and the green camper van, a
    virtual gearbox, the 4 nearest cars within 60 m; docs/TRAFFIC.md "Engine sound"), to be tuned by ear;
  - stage 4: the posted speed limits DONE 2026-12-14: 50 mph on AL / CL, 65 mph on CY (`Traffic.CRUISE_MPH`), spread 15 %.
    The limit-sign sprite (FAM part 1 slot 2, AL3: slot 3) carries one value per track, nothing per section;
  - option (owner 2026-12-14: not now, the curve speed is enough): lower the traffic's speed also before narrow
    sections and where the sight is short (crests, blind bends), our own design; the TRI records' byte 2 (the original's
    per-chunk traffic cruise speed, toolkit docs/FORMATS.md) as a comparison, not as the target; the
    posted limit stays the base;
  - light cones, fine tuning of their range of sight (owner 2026-12-15), traffic and opponents together: from how far
    the beams on the road, the fog cones, the beam shadows and the red rear light show and how they fade in. Today:
    traffic the 16 nearest cars (`TrafficLights.BEAM_CARS`, 6 before: the owner saw beams pop up right in front of
    him; more do not fit the shadow atlas); beams, fog cones and rear light (20 cars, 8 before) out together by
    200 ... 300 m (`CarLights.LIGHT_DIST`, 2026-12-15; before 130 ... 160, 60 ... 90 and 60 ... 80 m), the opponents' beams
    too (no limit before), their fog cones 60 ... 90 m (`CarLights.BEAM_LOD`); shadows of both up to 120 m
    (`OTHER_SHADOW_DIST`, 60 before). Fixed 2026-12-15: the beams of other cars appeared in one frame at 60 m (the
    pattern needs a shadow map, docs/LIGHTING.md 1.8), so farther beams are seen for the first time: to be checked by the
    owner in the game. Option: the glare's halo starts to grow abruptly at about 85 m (1440 px height, clear air; in
    haze farther), where its smallest size in pixels stops holding (`GLARE_HALO_PX`); a smooth law without a kink:
    drawn radius = sqrt(true² + smallest²) for core and halo, the energy from it as now (tried: lamp light + 6 % at 206 m,
    + 27 % at 86 m, + 6 % at 38 m);
  - police (own design);
  - racers in traffic: measured and reworked 2026-12-13 (docs/AI_RACECRAFT_DESIGN.md 14, stage B2a built: no braking
    for traffic, gaps taken flat out, parked racers off the tarmac; `verify/ai_traffic.gd`). Open: stage B2b (the
    oncoming half as a gap: head-on crashes in blind bends remain, the race with 4 / km still takes the AIs
    20 % / 15 % longer on AL1 / CL1 with traffic around every racer (around the player only: 20 ... 23 % / 9 %, after the
    one-sided bend budget 14.12), target +10 %), to be decided after the owner's drive; `verify/ai_traffic.gd`'s
    scene `turn-in 1180` (light touches of a wreck at a turn-in, 2 of 5 starts: owner's decision open, 14.12); light
    contacts in the parking row;
  - racers in traffic, full field: usable as of 2026-12-14 (owner: duels drive well, full races "for now"), but needs
    fine tuning: about 3 hard contacts with traffic cars per race in the 78-race matrix (docs/AI_RACECRAFT_DESIGN.md
    14.15 ... 14.18; 5 before 14.18). Most are lines lost in the last half second, no longer the car leaving a clean
    plan. Levers in order: a path start that fits the car (option 1 of 14.16), sight at crests and blind bends (R8),
    the two-view test of 14.17 against racers too (costs longer passes among racers). DONE 2026-12-14: a larger side
    gap to traffic cars where there is room (`CLEAR_TRAFFIC` 1.2 m, 14.18: hard 388 -> 226, crash level 94 -> 66);
  - passes on 1 + 1 roads are rare with dense oncoming traffic (500 ... 900 m of clear road needed), by design;
  - the TRI byte 1 is not the posted limit but about 10 mph above it (27 against 22.35 m/s on AL / CL, 33 against 29.06
    on CY); read only by the police, who compare the player with it (EXE, 2026-12-14; likely their tolerance, inferred).
    The traffic no longer uses it.
  Original note: road traffic gets its own AI instead of a port of the game's. The
  original behaves very oddly, but one trait is wanted and must stay: traffic cars overtake each other now and
  then, even on roads with only one lane per direction (including using the oncoming lane when it is free).
  Wanted: cleaner driving (stay in lane, smooth speed and steering, brake for the car ahead, no jerks or
  teleport-like corrections), cleaner spawning (nothing appears or vanishes in view, no spawning inside other cars
  or on the player), and a realistic distribution (spacing, mix of speeds and car types, density per track and
  direction instead of random clumps). Needs the traffic car slots/models (see Car to car collisions above and
  EXE.md "Car slots"); decide first what of the original (lane choice, speed table, overtake trigger) is kept as
  reference, then design the AI as its own script, with a headless check (no overlaps, no NaN, overtakes happen).
- [x] Start countdown (`race_start.gd`, race simulation only; docs/PORT_STATUS.md "Race start"): race clock `[0x65c94]` + 2 per
  tick (`0x63551`), shift keys ignored below 300 with the key state tracked (`0x48714`), start lights `0x2dbbc`
  (lamp i from clock 60 i, green from 300, bar from 360, yellow time from 390 = clock − 300), HUD clock = race
  clock, start camera (mode 8). Emulated: lights, cue calls, shift keys, clock format (`verify/emu/start_lights.py`);
  checks `verify/race_start.gd`, `verify/main_race.gd`. Findings: nothing holds the car but N and the ignored
  shift keys (no brake, no false start); the countdown cue `0x5257c` is an empty `ret` (silent); opponents wait
  until clock 310 (`0x7d0a7`). Left open:
  - **unconfirmed**: nothing compared with the running game (lamp timing, look of the strip, camera move).
  - **approx**: the bar art is redrawn at clock 370 in the game (`[0x4b944]` = last light clock + 10), the values
    from 362; Reloaded shows the whole bar from 360. Lamps on a wide window stretched like the patcher.
  - **approx** start camera: mode 8 is ported per physics tick (the game's camera update rate is not traced), no
    roll, no slope term or wall clamp, the >> 5 truncation ignored, ends in the selected view instead of the
    cockpit; the game skips it when `[0x63e14]` holds a mode 1 ... 13 (not traced: maybe the view kept from the
    previous race). Look-at point and road direction as read from `0x13968 ... 0x13af4`, not emulated.
  - Engine sound during the countdown: no reader of the clock in the sound code (static), so it runs as usual.
  - Circuits: the game's lap times are clock − 300 (`0x505c4`); Reloaded counts them the same way since 2026-12-11
    (`race_order.gd`).
- [ ] Diablo (LDIABL): in almost every corner at full steering lock the front wheels leave tyre marks (the author,
  2026-12-08). Check whether the game does the same or it is a port / PBS issue: compare the front slide and flags
  (`skid_f` in `car_model.gd`, condition of `0x671dc`) tick by tick with `verify/emu`, and against the other cars.
- [ ] No surface effects while airborne (the author, 2026-12-08): jumping over a gravel area affects the car (e.g. the
  slight shaking). Wanted: off the ground, the surface below has no effect. Check shake, grip / drag, tyre sound and
  marks against `on_ground`. If the game does the same (**unconfirmed**), this is a deliberate deviation; re-check the
  expected values in `verify/run_all.sh` (AL1 drive has jumps).
- [ ] Low-gravity bit (never set; maybe a removed cheat).
- [x] Unit of the statistics clock `[0x65c94]`: 1/60 s, + 2 per 30 Hz race tick (`0x63551`, read only).
- [ ] Tick flags `[0x4f1bc]` (set before every race tick, `0x634dc`): 1 every tick, 4 when the clock % 4 = 0 (every
  other tick), 0x10 every fourth. Bit 4 gates the loop at `0x51b07` (over `[0x5c298]`) and the rpm update
  `0x3ea98` in gear (`0x40a2a`, every tick in N); the emulation harness sets 4 permanently. Check whether the
  player's input / rpm really run at 15 Hz in the game (found while porting the countdown, not followed).

## AI opponents

- [ ] Deferred (owner, 2026-12-10): **blocked road** (standing cars across the road, e.g. after accidents). Built only
  once traffic and accidents produce such situations; until then the AI just takes the best evasive path past a much
  slower car and may stop at a fully closed road. The independent analysis (gap speed below the crash threshold, checks
  with real cars) is summarised in docs/AI_RACECRAFT_DESIGN.md.
- [ ] Deferred (owner, 2026-12-10): **evading before a jump**. At AL1 node 1588 the AI sees a standing car behind the
  crest and swerves, but plans the move so late that half of it falls into the flight and it still clips the car
  (about 52 m/s, 0.6 - 0.9 m overlap). Idea: no bend budget on nodes where the car will be airborne. Not urgent: the AI
  is already a real challenge.

- [ ] `AiDriver.grip_c` repeats the formula of `CarModel._track_bonus` (vertical curvature and bank) for the speed
  profile instead of calling a shared function: a change of the bank bonus in car_model.gd would leave the AI's
  corner speeds planned for the old grip. Move the formula into one static function both use. (The steering already
  follows the live bonus: `_grip_factor` reads `lim_front` / `grip_bonus` every tick, so less bank grip later only
  means less steering gain there; the planned speed is what would be wrong.) `AiDriver._bonus_ahead` (the grip
  bonus at the car's speed on its node and the next, for the steering's lateral budget) is a second copy of the same
  formula and must move into the shared function too.
- [ ] Fine-tuning of bumps from behind may still be needed (owner, 2026-12-09): the face-contact yaw gains were softened
  (`YAW_GAIN_END` 0.25 -> 0.1, `END_V_LO` / `END_V_HI` 3 / 10 -> 7.5 / 15 m/s), that was a bit too soft, now 0.15 and
  6 / 13 m/s. The range is narrow (0.17 with 5 / 12 m/s spins the logged AL2 hit again); for the AI the new
  counter-steering (`CATCH_SLIP_*`, docs/AI_DRIVER.md) is the other knob. docs/PORT_STATUS.md "Softer face contacts".
- [ ] Car-to-car collisions to check in the game (owner): feel of rear / side / head-on hits, the yaw gains (see the
  item below; 1.5 on the side / for hard hits: a corner hit at 12 m/s turns the hit car ~45 ... 60°), `FRICTION` (0.4), `CRASH_IMPULSE` (20), the sound slots (33 / 34 /
  36) and the body shake; all constants in docs/PORT_STATUS.md "Car-to-car collisions".
- [x] **Car-to-car collisions: light contacts are messy** (owner, in game 2026-12-08; fixed 2026-12-08, docs/PORT_STATUS.md
  "Car-to-car collisions", checks a / b / c of `verify/car_collision.gd` with steering drivers on AL1). Measured causes:
  (1) the contact point (`CarCollision.centroid`) in 32-bit world coordinates lost the area of a light contact: up to
  2 km off, its lever arm turned an impulse of 0.01 ... 1 into a yaw kick of up to +-100 deg/s; (2) the height test
  compared the centres' heights: nose to tail uphill (AL1 node 1200) they touched only after 0.9 m of overlap, then a
  hard correction / impulse; (3) every impulse turned the car by `YAW_GAIN` 1.5 x the rigid change: a light rear bump
  (1 ... 3 m/s, friction on the bumper 2 m from the centre + a small side offset) gave both cars +-70 deg/s at once,
  which the tyre model and the counter-steering turned into a spin (2 m/s faster, 0.5 m off: 120 deg / 93 deg), and the
  small kicks of cars leaning on each other side by side added up (impulses 0.15 -> 0.66). Fixed: centroid relative to
  a corner, height test along the road plane, a yaw gain per car by where the contact is (side behind the centre
  `YAW_GAIN` 1.5: PIT; side ahead `YAW_GAIN_FRONT` 0.5; front / rear face `YAW_GAIN_END` 0.25 rising to 1.5 from 3 to
  10 m/s closing) x `REST_SHARE` 0.2 for resting contacts, with the impulse computed for that response. The AI's
  contact handling (`AiDriver.contact`, yaw trim, rejoin) and the tick order were not a cause (unchanged).
- [ ] Car-to-car collisions, to check in the game (owner, after the 2026-12-08 fix): a light bump on the AI's rear in a
  corner (only a small twitch, no rocking, neither car spins); side by side leaning on each other (calm, no hooking);
  a push on the side of its rear end (may turn it round); a hard hit from behind at a big speed difference (may spin
  either car: the hitter of a 12 m/s off-centre hit on the flat turns 151 deg now, before 60 deg). Knobs:
  `YAW_GAIN_END` (bump from behind), `REST_SHARE` (leaning on each other), `YAW_GAIN` / `YAW_GAIN_FRONT` (PIT and the
  pusher's nose), `END_V_LO` / `END_V_HI` (from which speed difference a hit from behind spins).
- [ ] Car-to-car collisions, to check in the game (owner, after the 2026-12-09 softening, docs/PORT_STATUS.md "Softer
  face contacts"): the hit of his AL2 log (into the AI's rear corner at about 7 m/s more, in a corner) only unsettles
  the AI (rebuilt: 26 deg extra rotation with the AI driving, before 86; the log itself about 340); a hit from behind
  at 15 m/s more or harder still spins; does the hitter now feel too stable (a 12 m/s off-centre hit on the flat turns
  it 16 deg, before 151)? Knobs: `YAW_GAIN_END` 0.1 (was 0.25), `END_V_LO` / `END_V_HI` 7.5 / 15 m/s (was 3 / 10).
- [ ] AI spin and turn-around, to check in the game (owner 2026-12-09, docs/AI_DRIVER.md "Spin and turn-around"):
  the AI is reset only as the player is (off the road data; a crash ends in CarModel's crash mode; the stuck timer as
  the last resort), never because it spun (the wrong-way timer 2.5 s and the crash timer 8 s are gone). To try: (1) bump
  it from behind into a slide: it should counter-steer and catch it (no steering into the spin); (2) spin it at speed:
  it brakes to a stop with the wheels straight, never accelerates the wrong way; (3) leave it standing across the road:
  it turns round by itself on the tarmac (three-point turn on a 10 m road, about 6 s), never into a wall; (4) arrive
  from behind while it turns: it waits, does not pull out across you; (5) roll it onto its roof: put back on the road
  as you would be; (6) does the turn-around look natural, is it too slow? Knobs: `CATCH_SLIP_LO` / `CATCH_SLIP_HI`
  10 / 25 deg, `SPIN_DEG` 100, `TURN_DEG` 60, `TURN_DONE_DEG` 25, `TURN_SPEED` 2.5 m/s, `TURN_EDGE` 0.5 m,
  `TURN_YIELD_T` 3 s, `TURN_STUCK` 20 s.
- [x] AI contacts and horn (2026-12-07): main.gd passes each of `CarCollision.last_events` to `AiDriver.contact()`:
  the reference follows the push for a few ticks and merges back (rejoin), the yaw trim pauses; a light contact
  (`CONTACT_LIGHT_J`) leaves the reference on its track. The game's horn (`0x79d0a`, slot 65 of `O<car>MB`, own
  channel).
- [ ] To check in the game (owner): tight following (`FOLLOW_GAP` 1 m, `FOLLOW_REACT` 0.2 s: no fixed gap, brakes only
  when a collision threatens; the horn then honks in series behind the player); crash the AI near the player's car:
  the recovery must not put it onto that car; fall off the road with an opponent racing: only the player goes back to
  the grid, opponent and race clock run on; the horn's loudness and Doppler. Owner's decisions 2026-12-09 (no work):
  an AI that ends up beside the road past the finish line is not reset (ignored, the finish grip keeps it on the road
  in practice); on a reset of the player alone (left the road data) knocked-over props stay down (intended).
- [x] AI brakes over the AL1 crest corner 650 ... 668 (owner, 2026-12-08): the profile ignores the first 0.05 per m/s
  of a crest's grip loss (`CREST_LOSS_FREE`); the understeer response's yaw-ratio rule acts only near the outside verge
  (`_us_danger`). docs/AI_DRIVER.md "Understeer", "Crest corners"; crest corner check in `verify/ai_drive.gd`.
- [ ] To check in the game (owner): brake in front of the AI from 50 m to a stop, on the line and off it: it should go
  around without braking much; lateral moves are now harder when the gap is short (up to 90 % of the grip left): too
  abrupt? `MOVE_GRIP`. Known limit: a car swerving across the AI's side while it is alongside can still be hit.
- [x] Gravel exit (owner, 2026-12-08, docs/AI_DRIVER.md "Gravel exit"): an AI put onto the
  shoulder merged back with the gentle rejoin budget (2 m/s² over up to 400 m) and treated the shoulder as its path.
  Now a merge that would run off the road is a two-stage exit (off the shoulder with `EXIT_GRIP` 0.85 of the grip
  there, then the soft merge), the reference stays on the road (`EDGE_MARGIN` 1 m), light contacts (`CONTACT_LIGHT_J`)
  keep the reference, no contact winds up the yaw trim. AL1 shoulder 1.2 ... 1.8 s → 0.57 ... 0.73 s, speed loss up to
  16.7 → 8.8 m/s. Check `verify/ai_gravel.gd`.
- [ ] To check in the game (owner): push the AI onto the shoulder (side, at speed): it should leave it at once, without
  a visible twitch (`EXIT_GRIP` 0.85: the first steering tick can be a step of about 10 units). Tracks
  with other shoulders: TR1 (grip 1, drag 20 ×), AL3 (snow, grip 0.3), tracks from 4 on (grip 1.2).
- [x] Lazy line (owner, 2026-12-08, docs/AI_DRIVER.md "Lazy line"): on full-throttle stretches the AI keeps its side
  (the grid lane, a pass's lane, the line where it runs along the road) and moves to the line only in a window before
  the first node that needs it (a corner or its braking at the speed the car will have, a flight, the road's curve at
  that side), ending at that node; the profile stays the line's. AL1 / CY1 from the grid: lane held within 0.2 m for
  800 / 2800 m, +0.03 / +0.07 s; AL1 161.9 s, TR1 47.2 s unchanged. Check `verify/ai_line.gd`; `--nolazy` for a comparison.
- [ ] To check in the game (owner): start beside the AI and drive away / stay beside it: it should hold its grid lane
  until the first corner's window (no crossing over in front of you), then merge smoothly; after a pass it should stay
  in its pass lane on the straight. Too lazy / too late (`LAZY_DV`, `LAZY_U`, `REJOIN_ACCEL` for the window)?
- [ ] Optional later: cap the player's yaw change from hits (the hitter spins as much as the hit car: equal lever
  arms in a corner-to-corner hit), AI push resistance (heavier / steadier AI under contact), damage.
- [ ] Not done from the game's contact code: a crashing human crashes any car it touches; the AI car's crash through
  its yaw recovery after a side hit (mode 3, `0x7b8d8`); force feedback; replay event codes; the crash-mode traffic
  check `0x1d7fd` (timer held while a racer approaches). The sound plays at the contact point (game: the other car).

- [ ] Difficulty setting (the author, 2026-12-07): a difficulty control for the opponents (e.g. in the Configure Race
  popup). The current balance feels good, but the opponents may need to be somewhat weaker to be closer to the
  original. Candidate knobs: `strength`, the rubber band constants (ahead / behind, `RB_*` in ai_driver.gd), the
  start (revving in N). The original has no difficulty option (toolkit docs/EXE.md "Opponent AI": the race type
  picks a driver record; Head To Head uses the neutral record H), so this is a Reloaded addition.
- [x] Stage 1 (2026-12-06, docs/AI_DRIVER.md): one opponent (`--opponent=<CAR>`, `opponent.gd`) driven by
  `ai_driver.gd` with the player's physics, through the driver inputs only (analog throttle / brake / stick, the
  automatic's shift key). Per-car calibration by headless test drives (lateral limit, braking, steering gain), lane
  line (open roads the right-hand lane, circuits the middle), speed profile from curvature + backward pass + crest /
  flight check, pure-pursuit steering through the inverted 0x40e05 speed term and the analog table, stop past the
  finish of open roads, laps on circuits, timed reset onto the road as the only recovery, waits for race clock 310
  with the race simulation. Check `verify/ai_drive.gd` (AL1 + one TR1 lap, in run_all.sh). All 8 cars on all 16
  tracks complete without recovery, 34 wall ticks in 128 runs.
- [x] Stage 2 (2026-12-07, docs/AI_DRIVER.md): racing line over the full road width (minimum curvature within the
  verges less 1.3 m, multi-level relaxation, straight over flights, cached; `lat_lo` / `lat_hi` / `keep_lane` for a
  later lane constraint), the owner's feedback "too strict keep-right" and the AL1 crest braking (ZR1 68 → 56 m/s at
  nodes 320 ... 350, the right lane ended past the crest) fixed. Mid-corner slowness measured: steering gain
  calibrated at a dead-zone angle (2 ... 3 × too low), pedal target 0.45 s ahead + no holding throttle (car 1 ... 3
  m/s under its profile); fixed, plus grip of crests / banks, friction circle in the backward pass, roll pull,
  brake eased while the front slides. Viper AL1 179.4 → 167.9 s, TR1 51.0 → 47.7 s; 128 runs: 34 → 0 wall ticks.
  `verify/ai_drive.gd` has a crest check (ZR1 AL1).
- [x] Direct analog input + AI driver interface (2026-12-07, docs/PORT_STATUS.md "Steering", docs/AI_DRIVER.md):
  gamepad stick and triggers act directly (no ramp / rate limit; Reloaded deviation, keys keep the game's shaping,
  old joystick path and the "fine analog steering" checkbox removed); the AI sets steering angle, pedals and the
  selector through `CarModel.drive_tick` / `set_selector`, decoupled from all player input. Steering reversals
  (cause: pursuit heading measured against the node chord, stepping at every node) Viper AL1 1095 → 45, TR1 408 → 20;
  front axle flips in the wrap gaps 463 → 47 (coming tick's speed, side kept). `--check` bounds reversals (150).
- [ ] Driver feel to check in the game (owner): corner speed against the player, the racing line across both
  directions, front wheels (should be calm now); gamepad feel without ramps (light smoothing needed?).
- [x] Race setup popup (2026-12-07, `race_setup.gd`): "Configure Race…" in the game panel, a shortcut for test races:
  Time trial or Duel (one opponent), track, variant, player car, opponent car, opponent strength 0.6 ... 1 (also
  `--strength=`); "Start race" applies through main.gd's handlers, race simulation on, countdown; the panel's "Cancel Race"
  (beside it, enabled only during a race) = free driving. Laps (circuits), positions and results since 2026-12-11 (Stage B). Check `verify/race_setup.gd` (not in run_all.sh). Steering keys still act
  on the car while the popup is open (no pause).
- [x] Rubber band (2026-12-07, docs/AI_DRIVER.md "Rubber band"): gap along the road to the player, dead zone ±50 m,
  full at 300 m, filtered; ahead: profile towards strength − 0.10 and target speed capped up to −10 %; behind: profile
  towards strength 1.0 and `CarModel.power_scale` up to +15 % on straights (Reloaded addition). Neutral at the
  countdown, after the finish, with the player standing or crashed. Race setup checkbox "Rubber band" (default on),
  `--norubber`; F3 shows gap and factors. Check `verify/rubber_band.gd` (in run_all.sh). Extra load cost AL1 ~1 s
  (two more profiles, cached).
- [x] Rubber band stronger + car performance (owner: AI Diablo vs his RX-7 never caught, 2026-12-07, docs/AI_DRIVER.md
  "Rubber band"): both directions stronger (dead zone ±30 m, full at 250 m; ahead strength − 0.12, cap − 12 %;
  behind strength 0.95 (1.0 hit a wall after a hop), power +25 %); ahead scaled by the opponent car's advantage over
  the player's (calibrated top speed, 0-160 km/h, lateral limit): up to cap 0.80 at 250 m and 0.65 from 800 m,
  referred to the player car's top speed. `verify/rubber_band.gd`: Diablo vs RX-7 both ways. AI launch (docs "Start"):
  revs in N in the countdown (calibrated pedal per car), no 245 throttle cap during the launch (Diablo AL1 6.6 → 5.4 s
  to 100 km/h with a countdown).
- [x] Rubber band rework + strength (owner: the AI races away on straights or stays level but is far too slow in
  corners, 2026-12-07, docs/AI_DRIVER.md "Rubber band"): strength default 0.85 → 0.88 (`AiDriver.STRENGTH_DEFAULT`,
  highest with 0 wall ticks in 128 runs; 0.95 had 6); behind: grip boost (`CarModel.grip_scale` up to +8 %, the behind
  profile planned for that grip: `cal_grip`) instead of strength 0.95, power on straights +25 % → +8 %; ahead: cap
  −18 % (was −12 %), dead zone 20 m, full at 150 m (was 30 / 250). Behind the AI gains mainly in corners, ahead it
  loses on straights too (`verify/rubber_band.gd` prints the corner / straight split and checks it). Live knobs
  (static `AiDriver.rb_*`) in the game panel section "Opponent / rubber band" with "Reset to defaults" (since
  2026-12-18: Driving → "Advanced: rubber band").
  `verify/ai_drive.gd --all` (16 tracks × 8 cars, totals).
- [x] Game panel in collapsible sections (owner, 2026-12-07): below track, car, "Configure Race…" / "Cancel Race"
  everything sits in FoldableContainer sections, all folded at startup, state kept while the program runs: "Opponent /
  rubber band", "Driving & input", "Camera & views", "Sound", "HUD & debug", "Sun, shadows & exposure", "Lights, glow &
  post", "Scenery & rendering", "Car look" (docs/SETUP.md). No control removed, command line options unchanged.
- [x] Game panel in tabs (owner, 2026-12-18: "too much and too unsorted"): nine tabs (Driving, Camera, Sound, HUD &
  Debug, Graphics, Lighting, Post FX, Car, Track look), each with named groups, the developer / tuning rows in folded
  "Advanced: ..." groups; labels without inline explanations (tooltips instead). Every row kept with its default
  (`verify/panel_rows.gd`, 142 rows before and after); docs/SETUP.md "Game panel".
- [ ] Rubber band: tune the knobs by driving (owner; live in the panel, Driving → "Advanced: rubber band", then bake
  the values into the RB_* constants). Behind it now comes back more slowly than before (AL1 −192 m after 60 s from
  −300, was −138): raise `rb_grip_behind` / `rb_power_behind` if it never catches up.
- [x] AI strength above 0.88 (owner wanted about 0.95; 2026-12-07, docs/AI_DRIVER.md "Speed profile", "Understeer",
  "Rejoin", "Control"): the rejoin captures only real disturbances (no far-off capture, landings take over only what the
  flight moved the car), an understeer response (lift, light brake), the steering gain follows the tyres' grip (banks:
  TR4), the pursuit takes the course, the steering stops at the front's peak angle, the 911's lateral calibration spike
  cut. 128 runs: 0 wall ticks from 0.88 to 1.0 (before 3 ... 29 from 0.90 on), with the rubber band's behind boost 0
  up to 0.98. `STRENGTH_DEFAULT` 0.88 → 0.98. To be confirmed by the owner in the game (lower it in the panel if the
  AI is too strong).
- [x] Rubber band defaults = the owner's slider values (2026-12-07): `RB_TAU` 2 → 1 s, `RB_GRIP_BEHIND` 0.08 → 0.12,
  `RB_POWER_BEHIND` 0.08 → 0.12, `RB_SPEED_AHEAD` 0.18 → 0.20 (strength ahead 0.12, dead zone 20 m, full 150 m kept).
- [ ] CL2 Supra with the rubber band's behind boost at strength 0.99 / 1.0: 1 wall tick (`ai_drive.gd --all --behind`);
  AL1 crest node 1063 (the car flies 7 ticks over a right-hander and lands 3.5 ... 6 m out, F512TR / CZR1): the crest
  check allows it (only 1.5 m off the straight flight path at the profile speed). Look at both if the default rises.
- [x] Player launch: no change (the author, 2026-12-07). The player revs in N during the countdown and shifts up by hand
  (also with the automatic), so the launch is dosed by the player, as it should be. Measured for reference: shifting
  with the throttle without revving first gives the Diablo 7.2 s to 100 km/h vs 5.7 s revved; the game data's ~4.7 s
  is not reachable in this physics (long first gear, torque table; launch term only while the engine is > 3 m/s
  ahead of the road speed).
- [x] Debug track map (2026-12-07, `debug_map.gd`, `F4`, `--nodebugmap`): whole track at the left, one dot per car
  (entry list {car, kind, colour}: traffic / police can be added), gap and speed of the nearest opponent ahead /
  behind. Dots in the game's map colours per race slot (2026-12-07: palette 240 .. 252 from the EXE's data 0x16d18,
  queued by the HUD loader 0x5f8cc; see hud.gd), small (radius 2 px at 900 rows plus rim).
- [x] AI start, rejoin and the EXE grid (2026-12-07, docs/AI_DRIVER.md "Start", "Low-speed steering", "Rejoin";
  docs/PORT_STATUS.md start grid): the owner saw the AI's wheel at full lock before the start and a hesitant start
  (CY1 Diablo 15 nodes behind the F512TR at 10 s). Cause: the old start blend kinked the line's direction at its
  first node, the pursuit turned the wheel 10 ... 13 units at a standstill, which ended the launch (throttle 245, no
  launch term). Now: no start blend; a rejoin reference (line + offset + a quintic shift from the car's place to 0
  within a lateral budget of 2 m/s², captured at the start, after contacts / landings / crashes, far off, or an
  offset change; profile unchanged, so merging never brakes); no pursuit during the countdown; geometric steering
  with the walking-pace gain below 3 m/s; the launch and first-gear throttle cap look only at the line's corners.
  Grid as the EXE's Head To Head (node 20, lane width from node 10; player +w/2, opponent −w/2, CY +w, TR3 −w; random
  0 ... 1 m in world z). Check `verify/ai_start.gd` (in run_all.sh). 128 runs: 18025 → 17762 s, 0 wall ticks.
- [ ] To check in the game (owner): the start with `--race` on AL/CL (opponent in the left lane), CY (inner lane,
  its line merges towards the player's lane: contacts likely if the player starts slowly), TR3 (outer left lane);
  the merge after a contact (`REJOIN_*` in ai_driver.gd: budget 2 m/s², 3 ticks following the car after contact).
- [ ] Stage 3: more opponents and the staggered grid of more racers. Step A (full field) DONE 2026-12-11
  (docs/AI_DRIVER.md "Full field"): `main.opponents` (up to 7; `--field`, `--opponents=`, race setup "Single race"),
  the EXE's single race grid (slots 7, 6, 2, 3, 4, 5, 1, 0, node 32 − 2 × slot), collisions of every pair, every AI
  sees every racer and reads the other AIs' published plans on staggered decision ticks, every opponent with full
  sound, horn and headlights, every car on the HUD and debug maps; `verify/full_field.gd` (not in run_all.sh, about
  70 s). 0 / 1 opponent unchanged (a duel log replays EXACT). Left: standings over several races (tournament points),
  the tournament's grid (by points) and the driver records by slot (A ... H, `+0x33c` lane offsets).
- [x] Stage B: race positions and results (2026-12-11; `race_order.gd`, `results.gd`, toolkit docs/EXE.md "Race positions
  and results", docs/PORT_STATUS.md "Laps and the finish on circuits" / "Race order and results", docs/AI_DRIVER.md
  "Finish on circuits"): the game's lap counter at node 0 and race status for every racer, race order (finished cars by
  finish time, then progress = (lap − 1) × nodes + fractional node), HUD position "n/N" and "LAP x/y" (race setup "Laps",
  `--laps`, default 2), the map's and the debug map's ahead / behind from the race order; circuits end (player: the
  take-over; AIs park past the line as on open roads, on the side away from the racing line); a results table after the
  player's finish. Checks: `verify/full_field.gd` (race order, TR1 2 laps, a car a lap down past the parked ones),
  `verify/race_end.gd` (circuits finish after the laps), `verify/race_setup.gd` (laps). The duel on AL1 replays EXACT.
  Reloaded deviation (owner): a lap that has begun runs through (a reverse over the line takes no lap off, the highest
  lap reached counts; docs/PORT_STATUS.md).
- [ ] Stage B, to check in the game (owner): the HUD position and LAP x/y, the results table (look, font, closing with
  Enter / Escape), a circuit race's end (the player's car stops across the road just past the line, as the game's
  take-over does: the AIs still racing must get round it), the parked cars on TR1 (all on the right).
- [ ] Stage B open points: the game's menu choices for the laps (default 4; Reloaded offers 1 ... 16, default 2); the
  game's results / records screens (menus, separate topic); time trial shows 1/1 (the game: 1/2 or 2/2 against the
  record split `[0x6ea6c]`); the best-lap / final-lap messages (`0x2c9c` ... `0x2cbc`) and the four-second hold of the
  last lap time are not shown.
- [ ] Full field: CPU. Step 1 done 2026-12-27 (same results bit by bit, `verify/field_trace.gd`): a tick with 8 cars costs
  2.9 ms headless on AL1 (before: 6.1), a decision about 0.4 ms (1.3); in the game (5120x1440, Classic) AL1 144 -> 165 FPS,
  CL1 T 116 -> 138, numbers in docs/AI_DRIVER.md "Full field". The game ticks 30 times per second (one tick every second
  frame at 60 FPS), so a frame with a tick is still about 4 ms longer than one without: the uneven frame times are
  smaller, not gone. The owner's drive without an FPS limit (2026-12-27): feels much better. Dropped (they change the AI's
  behaviour for little gain): planning apart from the tick, decisions of far cars less often. Next for the tick: the C++
  port below. The single frames of 60 ... 90 ms and the shorter ones were things set up at their first use (the first
  gravel stones, HUD glyphs, prop planes read back for the headlight shadows): prepared during loading since 2026-12-27
  (docs/SETUP.md "Loading"); in 45 s of AL1 / CL1 T with the full field the only frames over 20 ms left were 0 ... 3 AI ticks
  (20 ... 23 ms, with another Godot running). The F3 text is laid out 10 times per second instead of every frame: about
  0.5 ms per frame less. Left: the cost per drawn frame (particles, skid marks, about 1 ms GPU not explained).
- [ ] **AI in C++ (GDExtension), at the end of the development** (owner 2026-12-27: yes, but only when the AI's content is
  settled: afterwards every AI change needs a compiler run). Same algorithm, same results: `verify/field_trace.gd` must
  stay identical (same order of operations, same mix of 32 and 64 bit). Scope: `ai_tactics.gd`, large parts of
  `ai_driver.gd` (about 3,700 lines together) and the road functions they use; the physics can stay in GDScript (about
  0.4 ms per tick with 8 cars). In steps: the most expensive loops first, measure, go on only if it pays. Expected on
  AL1 with the full field (estimate, C++ taken as 10 ... 20 times faster): a frame with a tick 9.6 -> about 6.3 ms (without
  one 5.3), 165 -> about 185 FPS. Needs one compiled library per platform (macOS, Windows, Linux) in the builds, see
  "CI release workflow" (Release section).
- [ ] Full field: load time. The first single race on a track costs about 26 s (AL1; per car calibration 0.4 s, line
  + profile 1.1 ... 1.5 s, rubber band profiles 1.5 ... 2 s; cached afterwards). Owner's plan (2026-12-11): first a
  loading indicator (progress overlay, loading in steps that let the window draw; after stage B; **done** 2026-12-11:
  loading.gd, main.gd run_load, docs/SETUP.md "Loading"), then as its own step **parallel loading**: the 7 drivers' calibration and profiles are independent, build them on worker threads
  (WorkerThreadPool) to cut the wait itself. Disk cache **done** 2026-12-11 (option 1): every calibration, line and
  profile is kept in `user://cache/ai` (ai_cache.gd, keyed by inputs + code hash; AL1 full field 25.7 s cold, 1.0 s
  from disk; `verify/ai_cache.gd`; docs/AI_DRIVER.md "Disk cache").
- [ ] Full field: precompute the AI data in the builder (option 2, owner 2026-12-11; relevant for a release): a headless
  Godot pass (from build_assets.py) over all tracks × variants × 8 cars at the default settings fills the disk cache
  (ai_cache.gd), so even the first race loads fast; non-default settings (strength, rubber band knobs) still compute
  live. Shipped as files the game copies or reads as a second, read-only cache root; the code hash must match the
  shipped scripts (export: `.gdc`). Belongs with "Precompute cache" (Release section).
- [x] Full field: finish (owner 2026-12-11, the field stood still before CL1's line behind the finished cars): cars past
  the line are no obstacle for an AI before its own line; past the line each AI pulls over to the side with fewer
  finished cars and parks 255 m past the line less 10 m per car on that side (docs/AI_DRIVER.md "Finish (open roads)";
  `verify/full_field.gd` CL1). The duel changes past the AI's line (it parks at 255 m).
- [ ] To check in the game (owner): the finish of a single race on an open road (CL1): the field through the line at
  full pace, the parked cars on both sides, nobody running into them; the duel's AI pulling over.
- [ ] Full field: `verify/replay_log.gd` replays only `o0` of a field's drive log (the groups `o1_` ... are logged).
- [ ] Full field, to check in the game (owner): the start (7 cars launching on the staggered grid, contacts in the
  first corner), AIs blocking each other, the sound of 7 opponents (84 3D voices, 12 per opponent, plus the player's 15), the TR1 screenshot at 20 s (the
  check's windowed shot missed the field: frame counting without `--fixed-fps`).
- [ ] Car-to-car collisions (see Physics), opponent sound (the horn is done 2026-12-07, engine / wind / tyres in 3D
  2026-12-09: `car_sound.gd` as an opponent, tuning by ear open, see "Sound"; its skid marks 2026-12-09), headlights for more
  opponents (every opponent since 2026-12-11, the full field), race positions (done 2026-12-11, Stage B: the HUD map's
  arrows and the debug map use the race order).
- [ ] Driver quality: flights predicted from node data only (stage 1: TR7 595 ... 605 landed off the line; the TR4
  node 436 slope glitch caps one node at 55 m/s). Minimum curvature is not minimum time (no late apex). Low-speed lateral limit underestimated
  (6° slip criterion): hairpins slow. The 32-bit wrap of 0x40e05 leaves gaps of unreachable front axle angles (the
  driver holds one side, occasional 2-unit jumps); decide whether opponents follow the player's "Fix steering
  overflow" option.
- [ ] Opponent drawing: tunnel look (`set_daylight`) and live material settings are not applied to the opponent's
  model; no "Reflect scenery" probe for it (cost).
- [x] Open-road finish braking (owner, AL1 against the CZR1, 2026-12-07, docs/AI_DRIVER.md "Finish"): the profile
  stopped 25 nodes past the line, so the AI braked before it (Viper AL1 34.6 m/s at the line). Now the profile ends
  at the line (nothing past it limits the speed), the driver brakes to a stop after crossing it wherever it comes to
  rest (no recovery there; run-off walls accepted): AL1 71.8 m/s at the line, all 9 open roads 0 wall ticks before
  and after the line. `verify/ai_drive.gd` checks the run-in (no brake over the last 300 m unless the profile needs it).
- [x] Open-road finish stop distance (owner, 2026-12-07, docs/AI_DRIVER.md "Finish"): the Viper stopped 440 m past
  the AL1 line, out of the player's sight. Past the line the AI car gets `CarModel.grip_scale` = 2.0 (set by the owner; 2.8 gave 154 m) (Reloaded
  addition: axle limits, lateral and braking caps; 1.0 = the game, bit-identical): AL1 215 m; with 2.8 the other open roads
  41 ... 142 m, 0 wall ticks after the line. `verify/ai_drive.gd --check`: AL1 Viper stands within 250 m.
- [x] Open-road finish: finish times, race order and results (Stage B, 2026-12-11).
- [x] AL2 nodes 355-365, the driver alone up to 3.5 m off its line (2026-12-08, docs/AI_DRIVER.md "Throttle in
  corners"): full throttle off the brake at a crest apex, the weight transfer and the crest halved the front axle's
  limit, the front slid. Throttle friction circle (`THR_U0` / `THR_U1`): 0.7 ... 1.0 m for all 8 cars; check in
  `verify/ai_drive.gd` (crest apex, <= 1.4 m).
## Sound

- [x] New sound system (the owner, 2026-12-09: "Altkram rauswerfen"): the game's logic kept (`sound_logic.gd`, frozen by
  `verify/sound_logic.gd`), the 16-channel mixer replaced by Godot: every car's voices in 3D (the player's too),
  buses Player / Opponent Engine, Tyres, FX, Ambient, Road Noise (default 70 %, 2026-12-09) with panel sliders and `--vol-<group>=`, tunnel reverb, cabin
  low-pass, distance low-pass, Doppler, one-shot pool (docs/SOUND.md). The mixer-channel EXE comparisons of
  `verify/emu/sound.py` were retired with it. Open: **tune by ear** (docs/SOUND.md section 6: levels of the groups,
  `REF_DISTANCE`, the reverb, the cabin cutoff, voice positions, `OPPONENT_SQUEAL_DB`); nothing of it is
  heard headless.
- [x] Cockpit hum (the owner, 2026-12-09: a permanent engine tone ~121 Hz, ~4 dB louder overall than the old build):
  Godot's inverse distance model boosted the near cockpit voices (+12 dB at 1.47 m for `unit_size` 6) up to `max_db`,
  and its equal-power pan put a centred voice at -3 dB. Fixed in the output stage (own distance law, +3.01 dB pan law
  on SFX, voices centred on the driver's ear); measured with the movie writer against main e97f5aa: cockpit
  -17.2 / -17.4 dB mean, chase far -22.0 / -21.5 dB (docs/SOUND.md section 3 "Output stage"). Open: **by ear**.
- [x] Listener on the player's car and headroom (the owner, 2026-12-11: a car right behind was far too loud in the
  chase views; the audio clipped with many opponents): an `AudioListener3D` at the driver's head with the camera's
  orientation and the car's Doppler, the player's own voices shifted by listener - camera so they keep the camera's
  mix exactly; a compressor on a new Opponents bus (the opponents' sum, the player's buses bypass it) and a hard
  limiter last on Master (docs/SOUND.md "Listener", section 2 "Headroom"; `verify/sound_levels.gd`, levels estimated:
  headless has no mixer). Open: **by ear** (compressor threshold / ratio, whether the duel's near opponent should sit
  lower: with main's `OPP_MAX_DB` cap it reaches the limiter at the grid by the estimate).
- [x] Headroom with a pack of opponents (the owner, 2026-12-13: a full field with 2 ... 3 cars right beside the camera
  in heavy limiting): the opponents' near boost capped at `OPP_NEAR_DB` (a near voice at most its logic level; the law
  from 11.3 m on unchanged), a deterministic level budget for the opponents' sum (`CarSound.field_db`: power sum of
  their loop voices above `OPP_BUDGET_DB` at `OPP_BUDGET_RATIO` : 1, eased by main.gd), a fixed mix trim
  `MIX_TRIM_DB` -6 dB on SFX, and an Opponents master slider (`--vol-opponents=`) after their compressor
  (docs/SOUND.md section 2 "Headroom", section 3 "Opponents' distance law"; `verify/sound_levels.gd` pack case: Master
  power +1.6 -> -7.3 dBFS in the chase far view). Open: **by ear** (`OPP_BUDGET_DB` / `OPP_BUDGET_RATIO`,
  `OPP_NEAR_DB`, `MIX_TRIM_DB`).
- [x] Outside views quieter, no glitch on a view switch (the owner, 2026-12-13: the outside views were hardly quieter
  than the cockpit; the sound glitched on camera switches and on look back): `REF_DISTANCE` 6 -> 3 m (chase near
  about -5 dB, chase far -8.5 dB, the opponents follow through `view_db`, `VIEW_DB_RATE` 40 dB/s), the distance shelf
  kept on its 6 m (`FILTER_REF_DISTANCE`), the roadside loop and the TR6 tunnel shot moved to 2.8 m beside the car so
  the cockpit keeps their level; no Godot Doppler on the player's own voices (the `listen_shift` jumps bent the own
  engine's pitch), the cabin low-pass faded over `CABIN_FADE_S` instead of switched, the listener's position eased
  on every jump of its place in the car body's frame (`LISTENER_EASE_S`) and its Doppler tracking restarted after a
  teleport (docs/SOUND.md section 3 "Listener", "Output stage"; `verify/sound_mixer.gd`, `verify/sound_levels.gd`).
  Open: **by ear** (whether the glitch is gone; the instant 180 degree turn of the bumper look-back and the `in_car`
  wind step are left as they are).
- [x] Tyre squeal pan: the EXE negates `+0x411` (`0x7fd21`), `SKID_PAN_SIGN` = -1; the old `verify/emu/sound.py` agreed.
  Reloaded: the cockpit front squeal voice moves to that side (`FRONT_SIDE_M`).
- [x] Landing sound (the author, 2026-12-03: no crash sound after a big landing). The game has a single cue: slot 37
  (one of the crash samples) through `0x52ea8(-1, 4, 1)` from `0x38b44` on the landing tick after more than 10 ticks
  in the air (`+0x401` = -1 after the landing), view car only, distance 1 / angle 0 in every view: full volume,
  centred, no threshold on the vertical speed, no volume by impact. No separate thump. Emulated (`sound.py
  landing`, `landing-full`: the same landings on the AL1 jumps, Reloaded's closed-loop drive a tick or a few off).
  **unconfirmed** in the running game (is 37 the "crash sound" the author remembers?).
- [x] Outside views: distance and angle from the camera (`0x7fb58`, the game's distance estimate) for engine, tyres,
  horn, wall crash; roadside objects and crash impacts use them in every view. Emulated (`sound.py oneshots`).
  Replaced 2026-12-09 by Godot's 3D listener at the camera (docs/SOUND.md).
- [x] Sign hit, wall crash, landing, crash-mode impact: slot, volume and pan as `0x52d2c` / `0x52c38` (`sound.py oneshots`).
- [x] Track-section sounds, the whole of `0x53338` (node mode -> car flags `0x4008c`): tunnels wind +20 / pitch 94,
  no outside-view damping; bridges swinging wind pitch; roadside loop slot 62 on channel 11 (left 14 / 17, right
  15 / 18). Track number 5 (TR6): tunnels slot 80 on voice 15 with rand() volume / pan, chance 1/30 per tick
  (`0x53471`); bridges slot 33 restarted on voice 4 every tick, volume by speed band (`0x5356d`, jump table
  `0x5331c`), wind pitch kept. Track number 7 (TR7): bank COLLSWMT, left roadside slot 61 at pitch 0, the fade-out's
  slot 62 is refused (61 keeps its level). No engine or tyre change in tunnels (no other reader of the flags).
  Emulated (`sound.py ambient`, every tick identical). **unconfirmed** by ear: the slot-33 restart rattle on the TR6
  bridge, slot 61 never fading on TR7, the start value 1 of the swing direction `[0xe36c]` (data, not reset per race).
- [ ] Police siren (slot 98 on voice 9) and its tunnel variant (slot 100 on voice 11 every 4 ticks while the view car
  is in a tunnel, `0x80533`), `0x530b0` (slot 97) **missing** with the police.
- [ ] Opponent and traffic voices, car-to-car crash sounds (`0x1c769`) **missing**. The opponent's engine, wind and
  tyres are done Reloaded-style (2026-12-09, `car_sound.gd` as an opponent: the car's own bank as the player's, 3D
  with Doppler; docs/PORT_STATUS.md "Sound"), its crash sounds and horn too (wall, roadside object, landing,
  crash-mode impacts from its own tick flags, the player's slots; a one-shot pool); every opponent of the full field
  has its own set (2026-12-11); main's 5e7c3de distance tuning ("carry further with distance", made for the old
  `opponent_sound.gd`) carried over to the opponents' voices (2026-12-11, docs/SOUND.md "Opponents' distance law").
  Open: tune by ear in the game (docs/SOUND.md section 6, the Opponent sliders); traffic: its horns play since
  2026-12-13 (since 2026-12-14 the game's: collision bank slot 63, pitch by model, docs/TRAFFIC.md), its engines since 2026-12-14 (stage 3: the Corvette's / Viper's O<car>MB loop, docs/TRAFFIC.md "Engine sound"; tune by ear).
- [ ] Sound of the bonus car TRAFC is rendered very oddly (the author, 2026-12-04; the bonus car, NOT the traffic vehicles): check how its engine sound is played (BNK/bank, pitch, volume, rpm mapping, slots/voices) against the EXE and the other cars, and fix.
- [x] AL3: the sound for driving through the snow at the roadside is missing (the author, 2026-12-07). Cause: the AL3
  branch of `0x3f364` never writes the traction flag of surface entry 2 (all snow nodes use it); the table is BSS, so
  the flag is 0 only in the first race after the start and 1 after a race on any other track. The port took 0; now 1
  (`car_model.gd` `shoulder_surface`): gravel tyre slots 38 / 40 and cockpit shake in the snow, grip unchanged.
- [ ] Loudness of a logic volume: played as linear amplitude **approx** (the game's mixer curve is not confirmed).
- [ ] TR6, the bridge behind the mine: the sample repeats much too fast while driving over it, which sounds very odd (the
  author, 2026-12-27). Likely cause, not checked yet: slot 33 is restarted on every tick (`sound_logic.gd`, "bridge";
  `car_sound.gd` `_start(bridge, ..)`), ported that way from the EXE (`0x5356d`) and noted above as unconfirmed by ear. To
  find out: what the original really sounds like there (whether its sound driver restarts a sample that is still
  playing), then e.g. let the sample play out or tie the repeats to the speed.

## Views and graphics

- [x] Game HUD (`hud.gd`, docs/PORT_STATUS.md "Game HUD"): the bar at the top in every view (race time, speed, gear, miles left
  or laps, position), the R&T tachometer outside the cockpit view and the map in every view, from the game's `MASKHI.FSH`
  (`toolkit/nfsse/maskhi.py`); debug text behind `F2`. Approximated: race clock without countdown unless the race
  simulation is on, no record times
  (grey clock blank on open roads, best lap of the run on circuits), total laps and the race position from the race's
  standings since 2026-12-11 (Stage B), no split time, mph only. Map (2026-12-07): racers by slot
  colour, off-map arrows, police dot (no police car yet), open roads end 60 nodes past the finish (table 0xaab4).
  Map in the cockpit view and the `M` key (2026-12-07, static reading, EXE.md "Game HUD"): buffer at (518, 304) in
  every view, the darkened dashboard under it in the cockpit, grey frame, gear lever not animated while it is on.
  Not compared with the game (screenshots of the game's HUD in a chase and the cockpit view would confirm the
  layout); the HUD code addresses could go into toolkit/docs/EXE.md.
- [x] HUD scale (the author, 2026-12-03): tachometer and map at 0.65 of the game's size by default, anchored at
  their outer bottom corners; slider "HUD scale" 0.4 ... 1.0 in the game panel, `--hudscale=`; 1.0 = the game's
  layout (pixel-identical to before at 1280x720 and 1600x900). Bar and start lights unscaled. The HUD has no shift
  gate (only the cockpit's gear lever, `cockpit.gd`, not scaled). Open: the game panel (right edge, full height)
  covers the map bottom right while it is open (as before; F1 hides it).

- [ ] Ultrawide screens (the author, 2026-12-07; later): rendering over the full width is fine, but the HUD
  (tachometer, minimap etc.) should move further in from the screen edges there, e.g. a maximum HUD width / aspect or
  an adjustable side margin. Check the cockpit view and 16:9 stays as it is.
- [ ] HUD modes (the author, 2026-12-03): implement every HUD mode the game cycles through with F8 (today
  Reloaded has the one default bar, tachometer and map). First find them in the EXE (the F8 handler and what each
  mode draws; EXE.md already mentions an acceleration display "F8" in the patch table, `0x2d913..0x2da3e`, and a
  cockpit digital speedometer `0x2fdd9..0x2fdf8`), then port them into `hud.gd` with their own toggle key.
  Special case: a performance-measurement mode (acceleration/timing display) that the game activates only in
  Time Trial on Rusty Springs (= TR1); it needs the race clock and the start logic
  (see Start countdown) and should only be reachable with "Race simulation" on and that track.

- [x] TR3 horizon sat too high, TR6/TR7 horizon missing (the author, 2026-12-03/04). One cause: Reloaded placed the
  circuits' picture like the open roads (2 screen rows per image row, the shape's y centre `horizon_row` from
  `fam.py` on the horizon line), but the circuits (tr1 ... tr7) draw a 3D ring (`0x4ace8`) that ignores the centre
  row: each quad spans image rows 1 ... h-2 from the ring line − (hi − lo) to + (hi + lo) screen rows of 480
  (lo = table `+0x3c`: TR1 −60, TR2 −80, TR3 −20, TR4 −100, TR5 −50, TR6 −20, TR7 −50; hi = `+0x40` = 112).
  The centre row is 0 on TR6/TR7 (picture below the horizon, behind the ground: a flat fill colour sky) and
  222 of 250 on TR3 (lake 70+ rows too high). Fixed in `main.gd` (`HORIZON_RING_LO`, `horizon_row_scale`);
  `verify/horizon.gd` checks every track. Not checked: the faint mirrored copy near the top edge in the author's
  TR3 screenshot (TR3 has the mirror flag; compare in game), and the ring's exact 3D geometry (radius, height;
  assumed on the horizon line). Toolkit follow-up: `fam.py horizon` should write `ring_lo`/`ring_hi` (and the
  ring's horizon row) for TR1-TR7; `main.gd` already reads them from the JSON when present.

- [ ] Pause (the author, 2026-12-03): key `P`, and it must look and behave exactly like the original's pause. Do not
  build a Reloaded-style pause: find the game's pause handler in the EXE (key, what stops: physics, race clock,
  sound, camera), and its picture (the HUD archive MASKHI.FSH has the shapes `paus`, `paud`, `paui`, `paul`: see the
  position table in nfsse-enhanced `nfsse/hud.py`) and the pause menu if there is one (resume, restart, quit?).
  Needs the race simulation for the clock behaviour.

- [x] Fences misplaced (AL1, e.g. segment ~298, left side): in NFSSE Reloaded the fence runs right at the road
  edge and follows it in waves; in the game it stands further out on the grass and runs straight
  (the author's comparison screenshots, 2026-12-03). Done 2026-12-06: track_glb.py now places fences by the EXE's
  rules (toolkit docs/EXE.md "Fences"): left at A7 or A8 by the node mode (AL1 chunks 68-84 move 8-15 m out, TR6
  137-146 up to 9 m), height 2.0 / 0.9 m by bit 5 of the fence byte, texture id 0x20 + (f & 0x1f) (TR4 chunks 48-156
  left: missing texture, no fence; TR3 chunks 0-1: 0/19A0), no TR7 shift. The physics wall (node barrier) needs no
  change: every fence now stands 0.6 m or more outside it (the old AL1 fence stood up to 6 m inside).
  Not yet compared with the original game by the author: AL1 segments 272-339 left (fence far out on the grass),
  AL1 376-415 left (low fence), TR4 192-627 left (no fence at all?).

- [x] DONE 2026-12-07 (cause: `main.gd` placed the camera at the interpolated body position but turned it with the
  30 Hz tick values of the car's pitch / roll (and in the cockpit lean / body shake), the slope term used the tick
  position: a 30 Hz staircase, chase far ~1.4° view pitch and ~0.1 m per tick step at 210 km/h. Fix: these inputs
  interpolated between ticks like the body (`CarModel.render_pitch / render_roll / render_lean / render_shake`,
  `main.gd` `chase_pose`), drawing only; `verify/camera_jitter.gd`: view pitch 2nd difference 0.064 -> 0.0024°
  per frame at 144 fps; confirmed by the author in the game 2026-12-07) Vertical jitter over crests (the author, 2026-12-03): driving over a hill crest, most clearly in the cockpit
  view, the whole picture shakes up and down by a few pixels. Cause unknown. Suspects: the road height under the
  car (TRI virtual road, slope/segment switch at a crest), the suspension/heave or landing-shake values feeding the
  camera, the camera following the car pose one tick late, or physics ticks vs rendered frames (interpolation).
  Reproduce with a headless/windowed run over a crest (e.g. AL1 jump spots) and log the camera height per frame;
  check whether the jitter is already in the car pose or only appears in the camera. Compare with the game.

- [x] Rendering glitch on the bridge of AL2 / AL22 (the author, 2026-12-03). Cause (2026-12-06): terrain strips whose
  texture id names a shape the FAM lacks (AL2 `11/B000`, `11/C000`, chunks 180, 203 near nodes 720 and 812, ...);
  the game skips them (EXE: NULL texture pointer, toolkit docs/EXE.md "Terrain textures"), the converter's glb drew
  them white. `track_glb.py` leaves them out on every track (577 strips; also CY1's white tunnel ends);
  `verify/terrain_textured.gd` checks that no untextured terrain is left. To check in the game: AL2 bridge.

- [ ] Sun position (the author, 2026-12-03): set the sun (direction, and with it the shadows; probably colour and
  energy too) per track and per time of day (the T01/M01/R01 variants) so that it fits the horizon picture, e.g.
  low and orange for the dusk variants, the sun disc of the picture in the right place. Today one fixed sun serves
  every track (see the light constants at the top of scene_light.gd). Needs: a per-track/variant table or values read from
  the horizon picture (brightest spot / sun disc), and a selector for the variant (Reloaded currently uses R01
  everywhere, TR5 M01). Check whether the game has any light direction at all (it draws unlit textures), otherwise
  this is a Reloaded-only choice. (2026-12-05: partly done with the variant selection, light work queue 5: the sun is
  per scene (`LIGHT_SCENE` `sun_rot`, `sun_color`) and the T variants have a sun estimated from their horizon; the
  standard tracks still share the default sun: estimate theirs the same way if wanted, docs/LIGHTING.md 1.7.
  2026-12-27: done with the day light, docs/LIGHTING.md 1.1.3.)

- [ ] View distance limit (the author, 2026-12-03): limit how far one sees, e.g. with distance fog, but quite far
  towards the horizon, just so that the view is not unlimited (the track model pops out or ends abruptly
  at the far edge today). Fog colour should follow the horizon picture's colour near the horizon (per track and
  variant, see the sun item), start late and end at the camera far plane or at the end of the loaded geometry;
  check that the sky/horizon picture itself is not fogged and that the far limit of the game's draw distance
  (`draw=44` blocks in the patcher, EXE.md) is a sensible reference for the range.

- [ ] Cockpit: transition mode 10 (back into the seat) **missing**. The view offsets of modes 0/1 (lean, body
  shake, gravel/landing shake `0x316af`) are ported; the gravel shake is rolled per rendered frame (the game:
  per drawn frame, i.e. at its frame rate) and moves the mirror too (game mirror matrix not traced); camera
  angles are not quantised to 1/16384 circle (`0x140fb`). Not compared with the game.
- [x] Car body: the lean `+0x369` / ¾ `+0x365` of the car drawing (`0x66dd9`) is applied to the whole model.
  **Unconfirmed** against the game (signs by the NFSSE Reloaded convention); per tick, not interpolated. Now only the
  target of the visual suspension (Modernisation), which tilts the body without the wheels.
- [ ] Rear-view mirror: own view record (view object `0xe8e28`), camera position and left-right flip **approx**;
  shares the horizon scale with the main view.
- [x] 2026-12-07 (EXE check: the slope term `0x13dbe` and the offset turned by the car's pitch are game-faithful,
  confirmed by disassembly; chase far ~3.9 m above the car at −10 %, 2.8 m level, ~1.95 m at +10 %. The visible
  bobbing was the 30 Hz tick staircase, fixed with the jitter item above; confirmed by the author in the
  game 2026-12-07) Chase camera moves up and down when driving uphill / downhill (the author, 2026-12-07). Compare the camera
  height and pitch on slopes with the game (`0x136b0`, see also the missing ground clamp below).
- [x] DONE 2026-12-07 (cause: the pitch was applied about the turned camera's own axis, so the 180° turn flipped
  its sign for the offset, and the slope term lowered it further. Rule: looking back in modes 2 / 3 the camera is
  rigid in the car frame, always the offset's height above the car and the same angle to it; blended in during the
  turn; `--lookback` for screenshots; docs/GRAPHICS.md, `verify/camera_jitter.gd`; confirmed by the author
  in the game 2026-12-07) Look back (B) while driving uphill puts the camera below the road surface, so nothing is visible
  (the author, 2026-12-07).
- [ ] Road cameras (modes 4+, other cars and replays) **missing**; only useful once Reloaded has opponents or
  replays. (Whether `0x136b0` runs per tick or per frame stays untraced; since 2026-12-07 it no longer matters for
  the picture: the camera is interpolated between ticks and the heading easing is normalised to 30 Hz.)
- [ ] Cockpit: radar lights stay dark (no police); speedometer always mph; needles not snapped to pixels;
  gear lever animation **unconfirmed**; in-cockpit key toggles and texts (`0x2f644`, `0x30d8c`) **missing**.
- [x] Car model: the game's high-poly model from the CFM (`toolkit/nfsse/cfm.py`, `car_mesh.gd`), every car with an export,
  box fallback without one. Placement by the car origin on the road (tyres 2.3 cm below), scale 1/128 m from the
  EXE's box loader `0x65160`; brake lights by palette index 254 as in the game (`0x66921`); front wheels turned
  (see Modernisation: both wheels, physics angle), 3D tyres in cut-out wheel arches with wells (see
  Modernisation; replaced the game's "tyres over the body" render group `outside`); the game's low-poly model beyond 50 m
  (`0x66d08`) is not used (removed 2026-12-09, see docs/GRAPHICS.md). Left open: police lights not drawn (masks exported); F512TR slot `red` drawn flat
  (**assumed**); the `!xxx` palette (VGA 48 ... 71 for the player car, `0x64f78`) **not traced**; compare the look
  with the game (steered wheels in a 3/4 view, the Warrior).
- [ ] Low-resolution (320x200) view records not considered.

## Modernisation (beyond the original)

- [x] DONE 2026-12-12 (particles.gd, `verify/particles.gd`, docs/GRAPHICS.md "Particle effects"; panel checkbox,
  `--noparticles`) Particle effects: tyre smoke while an axle skids (the skid mark condition, amount from the slide
  amount `+0x405/+0x409` and the speed), dust and small stones behind the rear wheels on a shoulder (colour per track),
  white powder spray on snow (AL3: found by the terrain texture beside the road, the surface table has no snow), for
  every car of the race.
- [x] REWORKED 2026-12-13 (smoke_source.gd + particles.gd, assets/fx/, tools/bake_smoke.py, `verify/particles.gd`,
  docs/GRAPHICS.md "Particle effects") Smoke rebuilt from an industry recipe: sources (SmokeSource) apart from the
  renderer; tyre smoke from wheelspin, locked wheels and hard spins only (no smoke for an ordinary slide); emission by
  slip distance (continuous plume at any speed, dense cloud in a standing burnout); a six-way lit flipbook baked from a
  Blender smoke simulation, eroded over the life; dust and snow on the same renderer; the game's crash smoke from the
  CFM point `smok` for every car. Judged by video (burnout, full brake, spin, shoulder dust on AL1). To check in the
  game: look and amounts, performance on weaker GPUs, fog / tunnels / night / cockpit view, crash smoke, AL3 snow.
  Fine-tuned 2026-12-13: the tyre smoke strength comes from the axle's friction power (grip limit x slip speed) through
  a threshold and a steep curve, times a tyre heat state (warms with the power, cools over seconds); it sets emission,
  opacity and size of the puffs (light wheelspin: a thin haze or nothing; locked at 25 km/h: none; at 140: heavy).
  Refined 2026-12-13: finer, slightly lighter tyre smoke, dust half as opaque, smaller and lower; the puffs are
  unshaded and lit in their own shader (Godot's per-pixel lighting and shadows were 85 % of their GPU cost: the field
  start went from up to 10.4 ms to 3.1 ms render GPU time at 1600 x 900); a shared puff budget with a LOD by the
  distance to the camera; benchmark `--fxbench` (docs/GRAPHICS.md "Performance"). Open: the smoke no longer gets the
  car's or a bridge's shadow (only tunnel / covered nodes darken it), point lights do not light it (night).
  2026-12-13: dust, stones and snow start on the drawn terrain under the rear wheel and snow is decided by the
  terrain texture under it, both from the skid marks' TrackSurfaces lookup (the own snow-texture list and the
  0.25 / 0.35 m lift are gone). Open: no grass / gravel distinction (the lookup's "dirt" covers both; grey dust on
  AL1's green verge), which would need the texture's average colour from the lookup.
  2026-12-13: snow puffs replaced by snow clumps (3D lumps of packed snow thrown from the rear wheels, crumbling on
  landing; an optional faint powder veil, off by default); dust reworked into a pale, flat, wide veil close to the
  ground (half the opacity, lighter, nearly flat light) that scales over-proportionally with the speed. To check in
  the game: the clumps' landing on AL3's slopes (they land on a plane through the terrain under the wheel), the dust
  veil from other camera views and on the other tracks' dust colours.
  2026-12-13 (clips7): dust clouds from just behind the rear wheels, thrown outward and up with less of the car's
  speed (the own car no longer veiled in the chase view), an own soft noise texture instead of the smoke flipbook,
  half the opacity; snow clumps 4 ... 10 cm, 1.5 x as many. Open: in the far chase view at 90 km/h little dust is
  seen (it falls behind the camera within about half a second); the cloud shows from behind (`--trailcam`).
  2026-12-13 (clips8): snow clumps replaced by fine snow grains (1 ... 3 cm, bursts of 6, thrown like the stones,
  landing on the terrain per burst); dust opacity halved again (0.025, judged by the opponents' dust in a pack).
  To check in the game: the grains at a distance (2 ... 3 px in the chase view), the dust of several opponents.
- [x] DONE 2026-12-15 (post_fx.gd, docs/LIGHTING.md 1.11 / 2.8; panel rows "Anti-aliasing", "SMAA", "Ambient
  occlusion", "Colour grade", "Eye adaptation"; `--nomsaa`, `--nossao`, `--noexposure`, `--nograde`) Modern post
  extras: MSAA 4x (main view and mirror) with alpha to coverage on the track's cut-out surfaces, subtle SSAO, an eye
  adaptation at long tunnel portals driven by the tunnel depth (not Godot's auto exposure: settled the exposure is
  always 1, so the painted tunnels and sky keep their look), a per-track colour grade (LIGHT_SCENE "grade": CL1 warm,
  AL3 cool, AL3 T neutral). SMAA and SSIL tried: no visible gain (SMAA kept as an option, SSIL left out). Cost at the
  AL1 field start: +0.3 ms render GPU time. To check in the game: AL1's two tunnels (1596-1607, 1836-1847) driving out
  and in, chase and cockpit view, the mirror; AA on the tree lines and fences in motion (shimmer); SSAO under the
  cars and at walls (CY1, TR4 at night: too strong or halos?); the CL1 / AL3 grades and whether more tracks want one.
  Open: the eye
  adaptation knows tunnel node runs only (not CL3's forest roof or TR7's hall).
  DROPPED 2026-12-17 (owner: "alles Speed/Motion-Blur-mäßige wieder ausbauen"): the motion blur (part B) and the
  speed blur (part C) below were removed again: code, panel rows, flags and the addons; history in git.
  RESTORED 2026-12-18 at the owner's request: the speed blur in its depth-aware form (the speedfx rework below,
  branch speedblur; docs/LIGHTING.md 1.11.6). The motion blur (part B, 1.11.5) stays removed.
  REMOVED AGAIN 2026-12-21 (owner: "raus mit dem Speed Blur"): the speed blur left a sharp patch of road around the own
  car and smeared the opponents beside it; it does not suit a racing game with other cars close by. Code, panel rows,
  flags and docs removed (docs/LIGHTING.md 1.11.6 keeps a stub); history in git. The notes below are history.
  2026-12-15 (part B, replaced the same day, dropped 2026-12-17): the own per-pixel motion blur (McGuire's filter, motion_blur.gd) failed
  in the game (nothing visible at 1, tile artefacts and a growing sharp zone at 10) and was replaced by sphynx-owner's
  "Godot Motion Blur" addon v1.1.2 + "Easy Compositor" v1.0.6 (MIT, unmodified in addons/; docs/LIGHTING.md 1.11.5):
  Guertin's tile-based filter with camera turn / travel / object motion separated, an activation threshold and a cap.
  Ours around it: a frame-rate independent shutter (default 1/120 s), the cuts (view change, reset, jump, look-back
  turn), main camera only. Panel rows "Motion blur" (shutter), "Blur max length", "Blur quality", "Blur threshold",
  "Blur from turning" (`--motionblur=<k>`, `--nomotionblur`, `--mblength`, `--mbsamples`, `--mbthreshold`, `--mbturn`).
  Cost +0.18 ms render GPU time. To check in the game: AL1 / CL1 at full speed in the chase and cockpit view (subtle
  enough at 0.5? try 0.3 ... 0.8, the threshold 0 ... 2 %), every slider at its ends (no tile seams, no grain worth
  noticing at 2 samples), overtaking and being overtaken (other cars), steering hard and the cockpit on gravel
  (turning share), B (look back) and C (no smear when switching), crashes (camera 13), smoke over the road, a low and
  a high frame rate (the smear should look the same). An exported build would need the Easy Compositor plugin enabled.
  2026-12-15 (part C): the owner saw practically nothing of the motion blur when driving (straight ahead the scenery
  near the vanishing point hardly moves). Added a stylised speed blur (speed_blur.gd, our own CompositorEffect, docs/
  LIGHTING.md 1.11.6): a radial blur towards the projection centre, from 100 km/h to full at 260 km/h, a clear
  ellipse in the centre, the own car kept sharp by depth, off on cuts / look back / crash road camera; panel rows
  "Speed blur" (k), "from", "full at", "clear centre", "edge softness", "quality" (`--speedblur`, `--nospeedblur`,
  `--sbstart`, `--sbfull`, `--sbcenter`, `--sbsoft`, `--sbsamples`). The motion blur is now OFF by default (slider
  0), pending the owner's comparison speed blur alone vs. both (`--motionblur=0.5`); then it goes or stays. To check
  in the game: AL1 / CL1 flat out, chase and cockpit: noticeable but subtle at the default? (try k 0.5 ... 1.5, start
  / full speed, the clear centre); the fade-in when accelerating (no pop), C and B (no blur on the switch / looking
  back), a crash, the car's outline in the chase views (no halo), a tree against the sky at the edge.
  2026-12-17 (speed blur rework, branch speedfx): the owner did not perceive the speed blur at all. Rebuilt after a
  research pass (docs/LIGHTING.md 1.11.6) as the racing games' view blur: streaks along the lines from the focus of
  expansion (the camera's travel direction), length ∝ offset × depth share (full up to 12 m, ∝ 1 / depth beyond, the
  far scenery and sky 0.1), so the near road and roadside streak and the far centre stays sharp; from 50 km/h to full
  at 300 km/h, 20 % of the offset at k 1 (the near road at the bottom edge 10 % of the height), capped at 25 %; the own
  car masked by its 3D box (no sharp box of road around it), taps centred (a shutter), tap count follows the length.
  New rows "Speed blur near range" (`--sbnear`), "far share" (`--sbfar`); k up to 3, quality up to 32. About +0.1 ms
  GPU. To check in the game: AL1 / CL1 flat out, chase and cockpit: felt like Forza Horizon / GT7 but not Underground?
  (try k 0.6 ... 1.5, "from" 30 ... 120, near range 6 ... 25); slides and crests (the streaks follow the travel, not
  the nose); the car's outline and the road right behind it; trees and poles passing close; tunnels (walls near:
  strong streaks); B, C, crash, reset.
  2026-12-15 (MSAA edge seam): the dotted dark line in the sky along the tree walls' top edge and the light seam on
  the grass slopes' upper edge (AL1 seg 1614, CY1 seg 60) were the repeat sampler wrapping the texture's opposite edge
  row in, made visible by MSAA's extrapolated UVs at polygon edges; the track shader now holds v inside the edge texel
  centres (track_material.gd, docs/LIGHTING.md 1.11.1). To check in the game: tree walls and slope tops in motion.
  2026-12-16 ("Mehr Lametta" part A, look base): panel "Look" Classic / Modern (`--look=classic|modern`, default
  Modern; docs/LIGHTING.md 1.11.7): Modern = AgX (white 3, contrast 1.25) at exposure 1.25, a base grade under the
  track's (contrast 1.08, saturation 1.2), a vignette 0.3 (vignette.gd); the bloom threshold × the exposure, the glare
  clamp 1.5; Classic = the old look unchanged. Sliders "Film curve white / contrast", "Look exposure", "Base contrast /
  saturation", "Vignette". To check in the game: A/B on a day track (CL1), an overcast one (TR3), the night (TR4: darks
  deeper, too dark?), a tunnel exit (glare), cockpit (dashboard art less saturated than the world?); tune TR3 / TR4
  ambient in Modern. Next parts: B car gloss, C SSR, D sun glare.
  2026-12-16 ("Mehr Lametta" part C, road gloss): the road strips (TrackSurfaces.road_strips: between the verges, on
  the road plane; not shoulders, walls, terrain) get a weak GGX sheen towards the sun and the pool lights (soft knee,
  capped at half of the light's own diffuse, so night roads stay dark) and our own screen-space reflections
  (road_reflections.gd, a CompositorEffect on the road pixels only, half resolution, lamp knee, vertical blur; not
  Godot's SSR, which also took over the car paint's coat). Mirror: no reflections (sheen only). Panel rows "Road
  gloss" (`--roadgloss`, 0 = old look), "Road reflection steps" (`--ssrsteps`, `--nossr`), "Road reflection reach"
  (`--ssrreach`); `--ssrview` debug. `wetness` (0) is the hook for the rain item. Cost about +0.03 ms GPU (noise).
  docs/LIGHTING.md 1.11.8. To check in the game: dry enough or too wet-looking (TR4 lamp streaks, CY2 tunnel lamps;
  try "Road gloss" 0.5 ... 1.5)? cars ahead in the sun (CL1, AL1: visible at all?), the sun glare on the road with
  a low sun (CL1 T, AL3 T), reflections popping in / out at the screen edges and when a car leaves the picture while
  turning, under smoke, flicker or grain on far reflections at speed (more steps?), the chase / bumper / cockpit views.
  2026-12-16 ("Mehr Lametta" part D, sun glare): sun_glare.gd, a CompositorEffect on the main camera (HDR, before glow
  and the tonemapper): a soft core (sky pixels only), halo and veil on the sun and four very faint lens ghosts through
  the picture's centre; hidden by depth taps around the sun (eased 0.08 s), faded at the screen edge, off deep in long
  tunnels, per scene via LIGHT_SCENE "glare" (dark scenes 0, evening preset 1, overcast 0, TR1 / TR2 T 0.6). Panel rows "Sun glare", "Sun glare size", "Lens ghosts" (`--sunglare`, `--nosunglare`, `--glaresize`,
  `--glareghosts`). About +0.02 ms GPU with the sun on screen. docs/LIGHTING.md 1.11.9. To check in the game: strength
  and size into a low sun (CL3 T, AL3 T, TR5, CL1 T; a day track with "Sun elevation" ~10°): subtle enough or too
  weak? the ghosts (visible at all, too many?), driving past trees and palms into the sun (no popping, no flicker
  through foliage), a car passing in front, a tunnel exit with the sun ahead (fade-in at the portal), cockpit view
  (glare on the painted sun, dashboard untouched), the mirror (none). Decide: glare on the overcast TR3 / TR7 T and the
  misty TR3 standard (now off)?
  2026-12-16 (part E): the sun LIGHT moved onto the painted sun (TR3 50 -> 12°, TR5 35 -> 22°, CL3 T 6 -> 2°, CL2 T
  6 -> 4°, AL1 T 20 -> 22°, CY1 T 20 -> 23°, CY2 T 20 -> 28°; "sun" × sin(old) / sin(new) keeps level ground as bright),
  so light, shadows, glint and glare agree with the picture; "glare_row" removed, the glare follows the picture's
  fov mapping in every view (PostFx.sun_view_dir: on the painted disc in chase and cockpit). docs/LIGHTING.md 1.1.2.
  To check in the game: TR3 (12° behind the start: lit cliffs, long shadows, brighter sun-facing faces), TR5 (into
  the sun at the start), CL3 T (2°: cliff faces towards the sun brighter, very long shadows), CY2 T, the cockpit view
  into the sun. Open: TR6 T (two glows, light kept on the lower one at 6°), CL1 T / AL2 T (broad glows, kept).
  Coat sun glint tamed (car_mesh.gd COAT_SUN_*: radiance 100 -> 25, Fresnel capped at 0.25, sun brightness at 1.5,
  soft knee 1.5 -> 4; "Sun glint" scales after it): CL3 T's blown roof blot is a small highlight. To check: visible
  enough on day tracks (raise "Sun glint" if not), cockpit bonnet.
- [ ] Volumetric smoke layer for dense clouds (FogVolume or raymarching) on the same source data (SmokeSource): a
  standing burnout or a long spin builds a cloud that billboards can only approximate.
- [ ] Sparks on wall contact (and car-to-car scrapes): particles.gd could take them as another effect; driven by the
  wall hits (`wall_hit_peak`, `wall_side`) and CarCollision events.

- [x] Gamepad rumble (rumble.gd, `verify/rumble.gd`, docs/SETUP.md "Gamepad rumble"): wall, car-to-car and roadside
  object hits kick the strong motor (instant attack, exponential decay, a shape per kind, a rebound pulse on hard hits),
  landings after jumps by the landing speed, a heavy rumble-out at a crash's start, a two-stage pulse on gear shifts
  (gear change begins, shift sound), a tyre ramp from the first slide up to skids, locked wheels / wheelspin, by the speed, an irregular stone rattle on gravel, and the last 300 rpm
  below the redline. Higher layers duck the lower ones (hits > landing > crash > shift > tyres > gravel > limiter).
  Panel slider "Gamepad rumble" 0 ... 1.5, `--rumble=<k>`, `--norumble`. Strengths (constants in rumble.gd) tuned at the
  pad (GameSir Cyclone 2, 2026-12-12). No extra ABS / traction control rumble: the
  locked-wheel / wheelspin vibration already pulses with them (owner's decision).
- [ ] Wheel force feedback (steering wheels, the owner's wish 2026-12-10): torque on the wheel from the physics, not
  just rumble. Needs: an FFB-capable device path (Godot's Input only has the two-motor rumble: a native extension or
  an SDL haptic / DirectInput bridge, Windows / macOS / Linux differ), a steering input mapping for wheels (absolute
  angle, lock-to-lock, pedals as separate axes, the mapping config of the controller debug window), and a force model:
  self-aligning torque from the front slip angle and grip (the car model has them), understeer lightening at the
  grip limit, kerb / gravel / bump texture, collision impulses, damping and a centre spring at standstill. Decide first
  which wheels to support (Logitech G29 / G920, Thrustmaster, Fanatec: protocols and SDK licences differ).

- [x] Rotating wheels: the standing tyre picture turns by v / r with r = the drawn tyre's radius (Viper 0.35 m;
  the physics keeps PBS `0x60`, 0.28 m), driven axle at the engine's road speed `+0x6c`, stopped while the axle
  locks; fades into the game's blur picture `tire4` from 20° to 40° per drawn frame (docs/GRAPHICS.md "Car model"). Open:
  maybe a radial-blur shader instead of the fade; wheels in the air keep their speed (no spin-down).

- [x] Steered front wheels: both turn in every view by the physics' front axle angle `steer_eff` (the game: camera
  side only, morph angle, `0x6634c`), about a kingpin halfway into the tyre's width.
- [x] 3D tyres, wheel arches and wells (docs/GRAPHICS.md "Car model"): each wheel a cylinder (rim picture outside, darkened
  inside, rubber tread; width = the real car's tyre), the game's tyre quad and `circ` disc not drawn; the body
  shader cuts a tube per wheel out of the body (arch circle r + 4 cm, clipped below the fender found by rays), a
  dark liner closes it. No depth tricks any more. Open: the tyre quads reach the fender top (Viper tyre top 87
  units, fender edge 85 ... 90), so a 1 ... 2 cm sliver of tyre shows above the fender line from the front at
  some angles; the Warrior's
  wheel skirts are cut away with the arch; tread pattern is a simple groove stripe, no lighting.
  Fixed 2026-12-07: dark blocks inboard of the tyres from behind at a low camera were the game's `shad` strips
  (its flat tyres seen end-on), now not drawn with 3D tyres; the liners end at the body's underside on all cars
  (checked by rays). MRX7 tyres stuck out of its inward-curving flanks: moved inboard (`TYRE_INSET`, front 1.2 cm,
  rear 3.5 cm).
- [x] Skid marks: continuous strips under the drawn tyres (were dashed quads at the tick position, up to a tick
  ahead of the drawn car). (Steered front wheels need no contact offset: the contact patch stays at the wheel
  centre.) The seams of the overlapping 0.4 m pieces on crests are gone since 2026-12-12 (shared vertices, see
  "Modern skid marks").
- [x] Car shadow meets the tyres (sun shadow bias / normal bias / splits tuned, `SUN_SHADOW_*` in `scene_light.gd`).
- [x] Soft shadows (the author, 2026-12-03; game panel "Soft shadows" + softness slider, default on, off = old values
  exactly): High filter, blur 1.5 × softness (default 0.65), `SUN_SOFT_*` in `scene_light.gd`. A real contact-hardening
  look would need a custom shadow or an extra contact shadow / AO under the car. The "Sun angle" slider (Godot's PCSS) was
  removed on 2026-12-27: default 0 since 2026-12-05 because of its cost.
- [x] Shadow acne at low softness (the author, 2026-12-03: concentric moiré on the road at softness 0): Godot scales
  the depth bias with the blur, so blur 0 meant bias 0. Bias now raised below blur 0.5 (bias × blur ≥ 0.01 m), blur
  at least 0.05 (`SceneLight.set_soft_shadows`).
- [x] Only some roadside objects cast a shadow (the author, 2026-12-03): not the material (alpha scissor casts
  fine) but the geometry: bitmaps are flat planes, and a plane edge-on to the fixed sun casts a line. Sun-facing
  shadow-only copy per one-plane bitmap (`_add_sun_facing_shadow`). Open: if the sun gets a per-track direction
  (see "Sun position"), the copies must be turned when it changes; shadows of props further than the 80 m shadow
  range or behind the prop from the camera's view (sun behind the camera) stay invisible, see "Shadow distance".
- [x] Shadow distance (the author, 2026-12-03/04: shadows only near the car, a rolling shadow edge ahead of the car
  along rock walls): 350 m instead of 80 m, game panel slider "Shadow distance" 80 ... 500 m / `--shadowdist=<m>`;
  splits and fade scale with the distance (formula at `SUN_SHADOW_MAX_DISTANCE` in `scene_light.gd`; 80 m = the old splits
  4.8 / 14.4 / 36 m and fade 0.8, pixel-identical apart from the atlas), shadow atlas 8192 (project.godot; at 4096
  the car's shadow edge got visibly jagged at 350 m). Checked CL1 1450 / 1600, CL2 1150 / 1450 (tunnel portal) /
  1600, CL3 100 / 1150, AL1 300 / 1405, chase and cockpit, softness 0 / 1 / 2 and hard: no acne, no peter-panning,
  biases unchanged. Open: the edge at 350 m (fade over the last 16 m) is still there on very long straight walls
  (the slider goes to 500 m); +96 MB video memory for the atlas; at 80 m the 8192 atlas makes the shadows a little
  finer than before (the old look exactly would need the atlas switched with the slider,
  `RenderingServer.directional_shadow_atlas_set_size`).
- [x] Camera pan slider (`--pan=<deg>`): orbits the chase views around the car; cockpit/in-car ignore it.
  Open: at side angles the wall clamp pulls the camera in on narrow roads (the car then leaves the frame's
  centre).

- [x] Modern skid marks (2026-12-12, docs/GRAPHICS.md "Skid marks", `verify/skid_marks.gd`): continuous strips with
  shared vertices in a ring of chunked meshes (no seams), points on the road surface from node row to node row with an
  extra point on bending rows (no floating chords on crests), depth pull + small normal lift in the shader instead of
  the 2 cm lift; intensity and width from the slide amount; lit shader with soft edges, procedural rubber streaks and
  tread lines; slow fade over time and a fade-out of the oldest pages before the ring reuses them; dark rubber on
  asphalt, lighter brownish ruts on gravel, grey-bluish pressed tracks on AL3's snow shoulder (AL3's lanes are plain
  asphalt). Open (the owner): tuning by eye in a race, at night and with the full field; gravel look only checked by
  assertions; the car's shadow on the marks not looked at.
  2026-12-13: the look is per wheel, from the texture of the TRI terrain strip under each contact point (class from
  its average colour plus an override table, `track_surfaces.gd`), no longer the game's whole-car surface value (a car
  half on the shoulder left ruts with its road wheels too); it switches exactly at the strip edge. Open: the owner's
  look at the classes (`verify/skid_marks.gd --classes`), e.g. TR5's orange road counts as dirt.
  2026-12-13: off the road the marks lie on the terrain strip under the wheel (its height and normal, blended in from
  the road surface past the verge, a point where the terrain bends; they sank into AL3's rising snow and cut off into
  TR3's shoulder), the air check against the same ground; TR3 takes the road edge from the verge lines (its grey gravel
  shoulders counted as asphalt by colour), `SkidMarks.VERGE_TRACKS`.
- [x] Dirt marks whenever a wheel drives through dirt (the owner, 2026-12-13): today gravel / dirt marks are only drawn
  under the game's skid condition; in reality every wheel rolling through dirt leaves a track, and carries the dirt
  onto the road when it comes back (the dust carry-over of the skid marks, `DIRT_TO_ASPHALT`). Caveat (the owner): the
  look must follow what is visibly there, not the physics surface: TR1's edge is gravel by the physics but looks like
  asphalt (a dirty road edge), so dirt tracks would be wrong there (use the visible class, `TrackSurfaces`, and the
  `VERGE_TRACKS` rule where the textures do not tell).
  Done 2026-12-14 (branch skid-loose; docs/GRAPHICS.md "Skid marks", Rolling tracks): a wheel marks while it skids,
  rolls on loose ground beyond the verge lines (the visible class, `VERGE_TRACKS`) or still carries dirt / slush onto
  the asphalt (the Carry, faded over the pair's carry length, then the strip ends); rolling tracks weaker (opacity
  0.5 × speed factor, 85 % width, half the rut, no rubber), blending into skid marks per strip; ring 40 → 80 pages.
  Open: the owner's look in a race (full field, night), TR5's dirt-coloured road (`ROLL_WITHIN_VERGE`), the pale
  dust trace on the asphalt.

- [x] Wrong shadows of upright sprites (the author, 2026-12-07; built 2026-12-27, to be checked by the author in the game): sign boards over the road (frequent on CY, motorway
  signs) cast strange shadows, as seemingly all upright sprites do; the shadows of the overpass guard rails lie on the
  ground at another angle than the overpass itself. Likely cause (**unconfirmed**): the shadow-only copy turned towards
  the sun (`_add_sun_facing_shadow`), which is wrong for planes that belong to a structure. Those need to cast in their
  own orientation; the "clean solution" below must not turn them either. Cause confirmed. Now only plants and bodies
  with depth are turned; flat and built props cast as they stand (`data/lights/prop_shadows.json`,
  `verify/prop_shadows.gd`, docs/GRAPHICS.md). Since 2026-12-27 the fixed props also have a
  shadow body with depth (`src/track/prop_shadow_body.gd`), because a plane edge-on to the sun cast only a hairline.
  Left: check the depths in the game (only CY1 seen in pictures).
  Built 2026-12-27: first shadow range to 50 m, atlas 16384, softness 0.65 (GPU 2.0 -> 2.4 ms, video memory +400 MB at 1600x900), so thin shadows no longer turn dark in front of the car; the author to judge flicker while driving. The normal bias at a low sun follows the filter's reach now (docs/LIGHTING.md 1.5.1).
- [ ] Shadow map size as a setting (the author, 2026-12-27; later): a control for weaker graphics cards, today the size is
  fixed in project.godot (`directional_shadow/size` 16384). Measured on CY1, RX 9070 XT, 1600x900, standing: 16384 2.4 ms GPU
  and 1.81 GB video memory, 8192 2.0 ms and 1.41 GB. It can be switched at run time
  (`RenderingServer.directional_shadow_atlas_set_size`), but `SceneLight.sun_bias` reads the size from the project setting
  and must get the chosen one. With 8192 and the 50 m range the car's own shadow gets softer and thin shadows paler, so
  look at the range ends (`SUN_SHADOW_SPLITS`) and the softness for the small size too.
- [ ] Prop shadows, clean solution (the author, 2026-12-04): the current fix (`_add_sun_facing_shadow`, a shadow-only copy of every type-4 prop turned towards the sun) is a stopgap: it doubles the prop instances in the shadow pass (CL1 +798), is fixed to one sun direction (must be re-turned when the sun changes per track), and the visible plane no longer receives shadows (car shadow no longer falls on signs). Replace it with a vertex shader in the shadow pass of the prop materials that turns the plane towards the sun, so there are no copies. It must respect the classes in `data/lights/prop_shadows.json`: only the `turn` materials are turned, the `fixed` ones cast as they stand, from their shadow bodies. Measure FPS before/after; check all tracks, not just CL1/CY1/AL1.
- [x] Car receives no shadows (the author, 2026-12-04): done as "Car materials" (docs/GRAPHICS.md "Car materials"): lit car shaders (`BODY_LIT_SHADER` / `TYRE_LIT_SHADER` in `car_mesh.gd`, Godot's standard lighting: sun, its shadows incl. soft-shadow / shadow-distance settings, ambient, tunnel light), material classes per texel from `data/materials/<CAR>.json` (paint / glass / trim / chrome / rubber / light), reflections of the sky (radiance of the horizon sky) and optionally of the scenery (ReflectionProbe, "Reflect scenery"); game panel "Car materials" (off = the old unlit look, pixel-identical), "Reflections × k". Wheel wells, tyre blur, brake lights kept; no self-shadow acne found (sun biases unchanged).
- [x] MRX7 rear window is split into three parts: the inner area is wrongly classified as trim (the author,
  2026-12-07). Done 2026-12-07: glass regions in `data/materials/MRX7.json` (rear window `rsid`, the UV triangle of its two
  faces; the windscreen `topv` had the same dark-middle-as-trim error; low-poly `low_rear` / `low_frnt` too).
- [x] F512TR seen from the front has a continuous line down the middle, like a split (the author, 2026-12-07,
  screenshot: over the roof / hood, rear-facing camera or look back). Done 2026-12-07: texture wrap. Both mirrored
  halves map the centre line to the texture's edge (J001 v = 0, frnt u = 1) and the body shaders sampled with
  `repeat_enable`, so the bilinear / mip filter blended in the opposite edge (different colours there). Now clamped
  (`repeat_disable` for albedo, material and tail textures, lit and unlit shaders; docs/GRAPHICS.md "Car model").
- [ ] Car materials, open points (2026-12-04): hand-correct the heuristic maps of MRX7, TRAFFC, TSUPRA (`toolkit/nfsse/car_materials.py preview`; ANSX, CZR1, LDIABL, P911 rebuilt paint-first after in-game / preview feedback 2026-12-04: paint by default, regions on the model's own quads for windows, intakes, grilles, plates, the Diablo's engine-cover louvres, lamps, and the painted wheels of the low-poly side textures; check them in game) and the low-poly textures of F512TR / DVIPER (only the high-poly ones were corrected); police / other non-drivable cars have no map (drawn as paint). Tune `MAT_PARAMS` in game (only screenshots so far: CL1, AL1, CL3, CL2 gallery, CY1 gantry shadow). Faces away from the sun get the ambient only (40 %) and look darker than the game's unlit car: consider a sky-coloured ambient for the car or a small wrap term if that is too dark in game. The sky reflection has no occlusion (recessed windows reflect the open sky). "Reflect scenery" costs about 0.5 ms (probe every frame, default atlas 256): try a lower update rate or resolution if it is to be on by default. Tunnel/street lamps (items below) will now light the car. Car in tunnels (2026-12-04): the car looked switched off (sun and sky reflection gone, flat ambient only); now a made-up tunnel reflection (walls + ceiling lamp row) and a soft top-down shade, faded in with `set_daylight` (`TUNNEL_LOOK` in `car_mesh.gd`, docs/GRAPHICS.md "Car materials"); tune `TUNNEL_LOOK` in game; the made-up lamp row is replaced by the real lights' reflections since 2026-12-04 (light work queue item 2).
- [x] Paint looks matt, not lacquered (the author, 2026-12-04; also with "Reflect scenery"): paint = semi-matt base (roughness 0.4) under a sharp clear coat (0.05); the coat's sky reflection (horizon panorama, `COAT_SKY_GAIN` 0.35, ground below the picture) and a sun glint (`COAT_SUN_GLINT`) added in the shader, because Godot's own coat reflection is faint and replaced inside the reflection probe (docs/GRAPHICS.md "Car materials"). Game panel "Coat" and "Paint roughness" sliders, `--coat=<k>`, `--roughness=<k>`. Open: tune `COAT_SKY_GAIN` / `COAT_SUN_GLINT` / `COAT_SUN_SIZE` in game (screenshots only: CL1 Viper, TR4 tunnel); the glint is not shadowed (shows under trees / bridges); the coat reflects the scenery since 2026-12-04 (it rides on Godot's specular path, which the probe feeds; probe at `PROBE_HZ` 30). Retuned 2026-12-04 (paint looked like chrome, tinted by the sky: orange on TR1, silver-grey on TR6 / TR3): isolated with --coat=0 / --noscenery / --reflect=0: the coat's sky at 1 × the LDR sky (Godot's CLEARCOAT and the own term) and the base specular 0.35 under the probe; now the coat is all in the shader (no Godot CLEARCOAT), sky gain 0.35, base × (1 − coat × Fresnel), base specular 0.1.
- [x] Animated roadside sprites (the author, 2026-12-04; done 2026-12-04): ported. The game (EXE `0x595f6` in the prop drawer `0x59490`, emulated: `verify/emu/prop_anim.py`) draws a type-4 description with flag bit 2 as texture slot `+2/4 + (clock / +9) % +8`, clock = the 60 Hz race clock `[0x65c94]`, one clock for all props; the frames are the next object slots of the FAM (open roads one FSH per slot, circuits shapes `NN00`; toolkit/docs/EXE.md "Animated props", FORMATS.md). `toolkit/nfsse/fam.py anim <TRI> <FAM> gamedata/tracks/<T>` exports `<T>_anim.json` + `<T>_anim_<slot>.png` (use `R01`, else `ETRACKFM/<T>_001`: frame 0 = the glb texture within 3/255); `main.gd` `_collect_prop_anim` puts one material copy per description on its planes and sun-shadow copies (the shadow follows the frame) and swaps the texture by `race_start.clock`; game panel "Animated props" (default on, `--staticprops`). `verify/prop_anim.gd --check` in `run_all.sh`. 23 placed animated descriptions: AL1 locomotive, TR1 fan, TR2 pennants / flag / fountain, TR3 waterfalls (descr 1 / 35, 4 frames at 8 / 7 ticks: falling streaks, neighbouring planes out of phase) and spray, TR4 neon signs, lights, burning oil barrels (descr 29, 98 placed: not a lamp row), TR6 water, TR7 foundry sparks, pouring metal (the ladles), chevron sign. CY1's flag value 1 (descr 20, a plain bitmap, 8 placed) is not the animation bit; the drawer tests bits 0 / 1 only for two-sided bitmaps (corner order), so it has no effect. Left open: the LOD copies (`+2` low bits and the table `0x1458c` / `0x14604`, Reloaded uses the one texture with mipmaps); not compared in the running game (DOSBox) side by side.
- [x] Darker light scene in tunnels (the author, 2026-12-04; done 2026-12-04): solved by switching the old tunnel light off in `_tunnel_light` (sun fade and ambient lift): the roof's sun shadow darkens the tunnel by itself and looks good enough. The scene light is no longer changed in tunnels; only the car's tunnel look follows (`tunnel_weights`). Open: sun shadow reach in very long tunnels (shadow distance 500 m), thin roofs leaking light, tunnels that are only partly roofed (galleries) get real stripes now; real tunnel lights below.
- [x] Light sources in tunnels (the author, 2026-12-04): DONE 2026-12-04 (to be confirmed by the author in the game): real lights at the lamps the game paints into its tunnel textures (research: toolkit/docs/EXE.md "Lights in the tracks"): CY1, CY2, CY3, TR3 galleries, TR4, TR6 nodes 201-324, each in its tunnel's colour; tunnels without painted lamps stay dark (the author's decision). Data `data/lights/tunnels_<T>.json` (own measurement, committed), `track_lights.gd`: pool of 32 OmniLight3D without shadows for the nearest lamps ahead of the camera, fades in / out (no popping), × the tunnel amount; game panel "Tunnel lights" (`--nolights`) and "Light strength" (`--lightstrength=<k>`); the car's reflected lamp row (`TUNNEL_LOOK`) now has the tunnel's colour and 12 m spacing and is gone in tunnels without lamps (docs/GRAPHICS.md "Tunnel lights"; `verify/track_lights.gd`). Screenshots only CY1 and TR6 (before the last wall-class retune). Open: FPS and look in game; tune `CLASSES` (energy / range) per class, `POOL_SIZE` (32 since the first test: 12 lights covered only about 35 m and lit up visibly ahead; CY3 has 4 lamps per 2 nodes), `OUTSIDE_GAIN`; TR4's arch 88-91 (24 m) has no tunnel amount, its lamps shine at `OUTSIDE_GAIN` only; the reflected lamp row on the car is not aligned with the real lamps (made-up phase); CY1's grey bar on the upper wall (12/B000) is taken as a ledge, not a lamp; TR3's barn (492-519): DONE 2026-12-04 (to be confirmed in the game): its 6 hanging bulbs (prop slot 34, nodes 494-516) are a group of `data/lights/tunnels_TR3.json` with the class `tunnel_bulb` (4.5 / 20 m, attenuation 1.0, inset 0.3, warm white (255,245,210)); bulb = sprite foot + 0.30 m up, checked per bulb by `verify/track_lights.gd` (8.3 m above the road centre, light 1.2 m under the crossbeam, roof ridge 12.6 m); the car's lamp row now takes each group's own spacing (barn 24 m) and colour, so TR4's later groups also give the row (same colour). One screenshot at energy 3.0 (barn segment 500): bulbs right under the crossbeams, walls and roof warmly lit, road pools weak, hence 4.5 (not looked at); tune `tunnel_bulb` energy / range in game.
- [x] Emissive painted lights (the author, 2026-12-04): DONE 2026-12-04 (to be confirmed by the author in the game): the bright texels of the textures listed in `data/lights/emissive_<T>.json` emit light in their own colour (`TRACK_SHADER` emissive variant, HDR strength, × "Light glow" 0 ... 2, `--glow=<k>`, `--glowview`), so they look lit and the car's scenery probe reflects them: TR4's barrier light tubes (12A0 / 17A0 / GA00, nearly the whole track) and the painted tunnel lamps of CY1, CY2, CY3, TR3, TR4, TR6 (docs/GRAPHICS.md "Emissive painted lights"). Unlisted surfaces pixel-identical (TR4, CY1). Open: tune threshold / strength per entry in the game (strips 6, lamps 4 are first guesses; the reflection on the paint is thin and faint head-on, strong only at grazing angles); TR4's arch 09C0 and TR3 / CY2 / CY3 / TR6 not looked at in a screenshot.
  - [x] Emissive neon / sprites: DONE 2026-12-05 (TR4 neon signs and strips, flashers, the magenta pillars; static props too since 2026-12-05: TR7 foundry, chevrons, CY1 LED sign, TR4 shops and backdrop, TR1 pumps, CL3 lighthouse; the roadside props keep their StandardMaterial3D with its own emission).
  - Environment glow / bloom and haze: see light work queue 7 (the author, 2026-12-05: TR4 looks great with the lights, a fine haze would add to it; bloom wanted for the neon signs).
- [ ] TR3 waterfalls: animated water (the author, 2026-12-04; note 2026-12-04: the waterfalls are not part of the track model but bitmap props, descriptions 1 and 35 at nodes 535-539 and 590-593, 10 x 70 / 80 m planes, and the game animates them with 4 frames of falling streaks, now ported, see "Animated roadside sprites"; a shader would replace those props' material, e.g. as a switchable alternative to the frames): replace the waterfalls on TR3 with nice animated water: flowing/falling water shader (scrolling and distorted normal/flow texture, foam, a bit of transparency and spray at the bottom), maybe a soft water sound for it (see the roadside sound sources `track_modes.gd`, node mode 15 on TR3). Reloaded-only, switchable (off = the game's texture). Needs: find the waterfall meshes/materials in `TR3.glb` (names, UVs, size), own shader/textures (no EA files in the repo: generate procedurally or use free assets under the project licence), and a check from the road and in the mirror. Possibly reusable for other water on the tracks (rivers, sea, lakes) later.
- [ ] Light work queue (the author, 2026-12-04, order changed after the tuning detour: light SOURCES first, fine tuning later; one agent at a time because all of it touches main.gd; the author wants lights rather strong so they show on the road, adjustable through the class table and "Light strength"; every knob and the tuning cookbook: docs/LIGHTING.md, update it with every light change):
  1. [x] DONE 2026-12-04 (group `"prop": 22` in `data/lights/tunnels_TR7.json`, class `tunnel_truss` 10 / 40 m, attenuation 0.7, `outside` 1.0; lamps 22.4 m up, 49.5 m apart, one over the road, one over the hall floor; see docs/GRAPHICS.md "Tunnel lights"; to be checked by the author in the game) TR7 steel truss lamps (slot 22, 6 pieces, 2 lamps each, `data/lights/props_TR7.json`): a group in `data/lights/tunnels_TR7.json` like TR3's barn bulbs, white, each lamp checked against the model.
  2. [x] DONE 2026-12-04 (to be checked by the author in the game: look and FPS) Car reflections of the real lights (the author: all lights must reflect in the car like the tunnel lamps do): the 12 nearest pool lights go to the car shaders (`TrackLights.car_lights`, `CarMesh.set_lights`, uniforms `lr_n` / `lr_ps` / `lr_cl`, world space) and are reflected as spheres with Karis' representative-point specular and the class Fresnel / roughness model (`LIGHT_GLSL`); new class fields `size`, `radiance`, `length` (tube hook); the made-up lamp row of `TUNNEL_LOOK` is gone (walls and shade stay). `light_size` on the pool lights gave only faint spots. docs/GRAPHICS.md "Light reflections on the car". Tune `size` / `radiance` per class and `LIGHT_MIN_ALPHA` in game.
  3. [x] DONE 2026-12-05 (to be checked by the author in the game: look, bias at the tyres, FPS) Car shadows from the pool lights (night look): the "Car shadows from lights" (default 3, 0 ... 6, `--lightshadows=<n>`; since the follow-up default 8, 0 ... 16, threshold "Light shadow threshold" 0.05 `--lightshadowmin=<f>`, atlas quadrants 2 / 2 / 3 / 3) pool lights contributing most at the car (energy × omni falloff) cast the car's shadow only (`shadow_caster_mask` = `CarMesh.CAR_LAYER`), hysteresis 1.5, fade 0.3 s via `shadow_opacity` × "Light shadow opacity" (0.8, `--lightshadowopacity=<f>`); positional atlas 8192; `TrackLights.car_shadows`, docs/LIGHTING.md 1.5 / 2.3, docs/GRAPHICS.md "Car shadows from the pool lights", `verify/track_lights.gd` section 9.
  4. [x] DONE 2026-12-05: TR4 barrier light tubes as a pool light class (cold white-blue, every ~4 nodes along `barrier_l` / `barrier_r`; `data/lights/edge_TR4.json`, class `edge_tube`, 455 lamps, `POOL_SIZE` 48, docs/GRAPHICS.md "Barrier light tubes (TR4)"; the tube reflection as a segment is still open, see the end of this item), [x] DONE 2026-12-05: TR3 street lamps (all 19 lantern posts, slot 33, nodes 132-955 including the forest group 859-955), street lamps everywhere (see the item below; `data/lights/street_<T>.json`, classes `street_*`, lamp gain per track, docs/GRAPHICS.md "Street lamps"; to be checked by the author in the game: look, gains, FPS), [x] DONE 2026-12-05: TR4 burning barrels (slots 29-33, flicker; `data/lights/fire_TR4.json`, class `fire_barrel`, energy per sprite frame + flicker, docs/GRAPHICS.md "Fire barrels (TR4)"), [x] DONE 2026-12-05: TR4 flashers / neon / Cash Cabaret / fairy-light trees (`data/lights/signs_TR4.json`, classes `flasher`, `neon_sign`, `neon_strip`, `fairy_tree`; frame tables with on / off and a colour per frame; the neon and flasher sprites glow via the `"sprites"` of `data/lights/emissive_TR4.json`; blinkers, cowgirl, wheel, arch, cyan strips and the facade too far or behind the scenery: glow only or nothing, docs/GRAPHICS.md "Signs and flashers (TR4)") and the magenta towers (not 3D models: the obelisks of terrain texture 0/12C0, 14 m outside the road edge; emissive entry + `data/lights/towers_TR4.json`, class `tower_neon`, docs/GRAPHICS.md "Magenta obelisks (TR4)"; to be checked by the author in the game: look, energies, FPS with the pool full at 48), [x] DONE 2026-12-05: TR7 foundry (`data/lights/foundry_TR7.json`, kind `foundry`: 9 pour streams `molten_pour`, 13 spark bursts `sparks` with the sprite's frame table, 18 lights over the molten channel 0/03B0 `molten_channel`; glow: ladle, furnace, streams, sparks, channel, the far wall's heat glow 0/03C0), TR7 curve chevrons (`data/lights/signs_TR7.json`, class `chevron`, 2 × 25 lamps alternating with the frames) and antenna (glow only), CY1 LED sign (`data/lights/signs_CY1.json`, class `led_sign`, 2), glow only: TR4 shops (Pawn Brokers, Bondsman, Late Nite Hotel; no pool light: behind the embankment), TR4 backdrop (facade model 3, portal model 1, slot 36, d40, d42, d43, house fronts 07B0-08C0, night city 10B0 / 10C0, casino 06B0), TR1 fuel pump globes, CL3 lighthouse lantern (static and unlit in the game: no beam); static props glow through `"material"` entries of `data/lights/emissive_<T>.json` (`main.gd` `_static_sprite_emission`); docs/GRAPHICS.md "Foundry, chevrons, LED sign and other glowing props"; to be checked by the author in the game: look, energies, FPS. All of them reflect in the car (item 2) as soon as they are pool lights; give each class a `size` and `radiance`. TR4's tubes: a class with `length` > 0 is carried to the shader (`lr_cl.w`) but still drawn as a sphere; implement the tube (axis array + Karis' representative point on the segment, see docs/GRAPHICS.md "Light reflections on the car") together with this item.
  5. [x] DONE 2026-12-05 (T and R; to be checked by the author in the game: look of the evening light, sun directions, haze colours; FPS not measured) Variant selection: T = evening / weather (the track menu's switch), R = rally (road without lines); M stays open (item "Mirror tracks" below). Toolkit `fam.py textures` exports every texture under the glb's material name (the `001` export is pixel-identical to the glb's textures except TR2 `ga00`: `verify/textures_001.py`); `build_assets.py` step `variants` writes `gamedata/tracks/<T>/var/<V>/` (textures, map.json, horizon, anim frames); horizon and anim of the standard now from `001` (AL2 / AL22 horizon 22 rows lower, see ASSETS.md); panel "Variant" beside the track selector, `--variant=T|R` (`main.gd` `_apply_variant`, before the alpha / emissive setup; switching back restores the 001 textures exactly: `verify/variants.gd`). Light per variant: `LIGHT_SCENE["<T>/<V>"]` over `"<T>"`, presets evening / overcast, `sun_rot` / `sun_color` / `ambient_color` per scene, the T suns estimated from the T horizons, haze colours where the sample is off, TR6 T lamp colour (`variant_rgb`); docs/LIGHTING.md 1.7 / 3.6. Lamp colours of the other tracks' T textures not checked one by one (the T textures change little apart from TR6's mine lamp).
  6. DONE 2026-12-06, to be checked by the author in the game: car headlights, tail and brake lights (car_lights.gd; docs/LIGHTING.md 1.8, docs/GRAPHICS.md "Car lights").
  7. [x] DONE 2026-12-05 (to be checked by the author in the game: look, values, FPS) Both on by default (the author's choice): Environment glow (threshold 1.3, additive, intensity 0.8; day tracks change by < 0.002 / 255 on average) and exponential depth fog (colour sampled from the horizon at the skyline, horizon not fogged; haze 0.0006 by default, TR3 0.004, TR4 0.0025 with its own colour, 0 on AL1/AL2/AL22/AL3/CY1/TR2); per track `bloom` / `haze` / `haze_color` in `LIGHT_SCENE`, panel "Bloom" / "Haze", `--bloom` / `--haze`; docs/LIGHTING.md 1.6, 2.5, 3.5. 2026-12-10: zone fog, the haze density (and optionally colour) changes along the track (`LIGHT_SCENE` `"fog_zones"`, smooth blends, × "Haze"; TR3 first, docs/LIGHTING.md 1.6 "Zone fog", `verify/fog_zones.gd`). Not done: volumetric fog (lamp cones), FPS on TR4, in-game tuning of the values. Original item: Bloom and haze as options (the author, 2026-12-05; a later step, after the sprite lights): `Environment.glow_enabled` (threshold `glow_hdr_threshold` high enough that sky and sunlit asphalt do not bloom; intensity, strength, blend mode) so the HDR emissive lights (TR4 tubes, tunnel lamps, later neon, flashers, TR7 foundry) shine; plus depth fog (`fog_enabled`, density and colour per track in `LIGHT_SCENE`, TR3 / TR4 first; volumetric fog would show the pool light cones but costs a lot: check separately). Both as sliders with default 0 = today's look (pixel comparison), per-track values in `LIGHT_SCENE`. Needs: the linear tonemapper stays; neon sprites must first become emissive (queue 4 remainder); FPS on TR4 with 48 lights; document in docs/LIGHTING.md. Includes the parked "Misty mood, TR3".
- [ ] Mirror tracks, the M01 variant (the author, 2026-12-05; after the T / R variant selection): in the original the mirror cheat SKCART ([0x4dd28]) mirrors the whole track and loads <trk>_M01.FAM (signs and texts mirrored, otherwise = 001; it also swaps the steering wheel side, EXE.md). Reloaded: mirror geometry, TRI virtual road, physics side conventions, props, lights data and the camera consistently; the signs should read the right way round (use the 001 textures on the mirrored track instead of M01, or unmirror the M texture UVs). Research first: how the EXE mirrors (TRI x negated? which tables), what the physics port needs.
- [ ] Light coronas (the author, 2026-12-05; high priority among the light items): bloom only shows within ~20 m and pops up while driving. Cause: the near halos come from the pool lights burning out the tube right next to them (lights sit 0.006 m from TR4's barrier tubes); those spots and the thin emissive lines shrink to a few pixels with distance, and Godot's screen-space glow makes almost no halo from them (Bloom / Far glow sliders do not help: far glow only keeps far lines bright). Scaling emission with distance was rejected as fiddling (surfaces get white-hot, fights haze / far glow, depends on resolution). Clean fix: a corona per light source: a small soft camera-facing billboard with near-constant screen size, depth-tested (hidden behind walls), colour and animation (frame tables, knocked props) from the existing data/lights/*.json; size / strength per light class, one panel slider, CLI option. Check with TR4 barrier tubes at the barrels (seg ~450-600) and the obelisks. Document in docs/LIGHTING.md.
- [x] Sun and light analysis for all standard tracks (the author, 2026-12-05; as done for the T variants, LIGHTING.md 3.6 "Sun check"): per standard track (no variant) read the sun / glow position and height from the horizon picture (x -> heading, mirror flag and HORIZON_MIRROR included), set LIGHT_SCENE sun_rot (heading and elevation) to match, pick the sun / ambient colours and strength from the sky (midday, haze, clouds), check the low-sun shadow floor and the shadows in the game. Today only TR3 and TR5 have their own sun direction; all others use the default (-50, 30, 0). Use the panel's "Sun elevation" / "Sun heading" sliders to try values; the author checks the look in the game. Update docs/LIGHTING.md. 2026-12-27: DONE for every day track (sun heading and height, colors, haze; `DAY_SCENE`, docs/LIGHTING.md 1.1.3); the owner keeps it, the comparison switch is gone.
- [ ] Zone fog for more tracks (2026-12-10; the mechanism exists, LIGHT_SCENE `"fog_zones"`, docs/LIGHTING.md 1.6 "Zone fog"; values only with the author's decision): DONE 2026-12-11 (to be checked by the author in the game): TR3; CL3 sea mist on the coast 1075-1839 (0.004, denser 0.009 at the lighthouse 1300-1450; T 0.0056 / 0.0126) and a light mist in the redwood forest 428-635 (0.0035 in a dark grey, zone light × 0.75, T 0.0055 / × 0.85; the forest about 16 % darker), docs/LIGHTING.md 3.5 "CL3 zone fog"; horizon fog (2026-12-11, to be checked in the game): in the zones the painted horizon is mixed towards the haze colour (`"horizon_fog"`, TR3 / CL3 350 m, max 0.6, 15°; docs/LIGHTING.md 1.6 "Horizon fog"); the lighthouse beam is the separate item "CL3 lighthouse". AL2 / AL22 DONE 2026-12-10 (to be checked by the author in the game): lake mist from the crest before the lake (590, 33 m: bridge and lake in view from there) to 1100 (bridge 724-811 inside), fades 500-590 / 1100-1140, 0.0009 in a blue grey (0.45, 0.53, 0.64) (was 0.0025 from 640, then 0.0015: too strong by day, and clear from the crest but misty below, the author's test), T 0.0035 in the dark treeline colour (0.2, 0.19, 0.17), horizon fog with fall 25° (since 2026-12-10 1100 m / max 0.85: the painted horizon as fogged as the far 3D shore, no step at the skyline; volumetric fog and fog banks for AL2 tested, not needed); the forest hollow 450-550 as a second light zone not built (docs/LIGHTING.md 3.5 "AL2 / AL22 zone fog"). CL1 DONE 2026-12-10 (to be checked by the author in the game): sea mist over the promenade 225-565 (0.0012 in the auto colour, T 0.004 in its haze_color), fading in over the beach road 125-225 (the hotels are in view across the bay from about 180), out 565-615; horizon fog 1500 m / 0.85 (day 0.59, T 0.85) (docs/LIGHTING.md 3.5 "CL1 zone fog"). Open: the remaining candidates: AL3, CL2 (forest stretches, light mist), AL1 (only in its low passages; the rest blue sky); AL2's forest hollow 450-550; the T variants (evening / weather) with denser fog than their track. Each: segments from the road heights / debug text, screenshot in each zone and on a fade, check the skyline against the horizon picture (`haze_color` / zone `color`).
- [ ] Volumetric fog (the author, 2026-12-05; after the light coronas): STEP 1 DONE 2026-12-10 (to be checked by the author in the game): TR3 / TR3 T, the street lamps glow in bells of mist in the valley (LIGHT_SCENE `"vol_fog"` coupled to the valley zone's weight, panel "Volumetric fog", `--volfog=<k>`, not in the mirror; docs/LIGHTING.md 1.6 "Volumetric fog"); cost about 0.2 ... 0.9 ms at 1600 × 900. 2026-12-10 fix after the author's test (bells popped in at about 80 m, far lamps had none, too bright): length 72 -> 200 m with a per-lamp bell fade 175 -> 122.5 m (`lamp_near` / `lamp_far`), so a bell grows steadily; lamp_energy TR3 8 -> 4 (picture +1.8 % at segment 900, was +6.4 %), TR3 T 3 -> 1.5; then with the zone light (darker forest) and the author's wish for less intense bells TR3 2, TR3 T 0.8 (+1.3 % / +7.5 % at 900); cost unchanged (LIGHTING.md 1.6 "Bell fade and length"). Open: flicker / ghosting while driving (two frames at speed looked stable), the bells' size (pool range), sun shafts (step 2 built as panel "Sun shafts", default off: no visible shafts on TR3, only a bright wall; LIGHTING.md 1.6), other tracks (TR4 / TR7: many lights, FPS). Original item: the look of a misty road at night, where the fog around each lamp glows (a light bell several metres wide) and the sun falls in visible shafts through the trees. Coronas only give the bright core and halo; the glowing fog needs Godot's volumetric fog (Environment volumetric_fog, per-light volumetric_fog_energy, sun shafts from its shadow). Limits: only within a set distance of the camera (default 64 m), coarse froxel grid, noticeable GPU cost, more lights = more cost. Plan: a switchable "Volumetric fog" option, per track in LIGHT_SCENE (density, albedo, length), tried first on TR3 (constant mist, at most 32 lights at once); TR4 / TR7 (many lights) only if the author finds the FPS acceptable. Must fit together with the exponential haze (fog_density) and the coronas. Document in docs/LIGHTING.md.
- [x] CL3 lighthouse: rotating light cone: DONE 2026-12-11 (to be checked by the author in the game: look, speed, brightness day / evening): two beams back to back, 8 s per turn, warm white, additive cones 600 m long with their own fog fade, a flash at the lantern when a beam faces the camera, a weak SpotLight3D per beam on the ground; lantern position from the model's window UVs; LIGHT_SCENE `"lighthouse"` (CL3 and CL3 T), panel "Lighthouse beam", `--nobeam`, `--beamangle=<deg>`; docs/LIGHTING.md 1.10, `verify/lighthouse.gd`. Open: in-game tuning; a volumetric beam later only if wanted (no vol_fog on CL3). Original item (the author, 2026-12-05; our own addition, the original is static: model 0 'fron' at node 1382, lat -72, 1 material, 30 vertices, no beam geometry, lantern panes show sky; today only a weak lantern glow, data/lights/emissive_CL3.json). Build a rotating beam: a SpotLight3D (or two, back to back) turning at a lighthouse pace, plus a visible beam (additive cone mesh or volumetric fog later, see queue 7) and a brighter lantern glow while the beam faces the camera. Decide the rotation speed, colour and whether the beam lights the road (it is 72 m away) with the author. Document the knobs in docs/LIGHTING.md.
- [ ] Sprite animation speeds (the author, 2026-12-05; compare with the original in DOSBox first): TR4 Cash Cabaret (descr 20, 3 frames, delay 2) cycles in 0.1 s here and looks far too fast; its pool light now jumps colour at the same 30 Hz. The data is EXE-faithful (frame = (clock / delay) % frames, clock [0x65c94] 60 Hz, +2 per tick), but the original drew far fewer frames per second, so it probably looked slower. Other fast ones: TR4 white / red blinkers (delay 2 / 3), TR7 sparks. Options: a global minimum delay ("animation speed cap"), a per-descr override, and/or the frame-driven pool lights use the mean colour of fast animations instead of jumping.
- [x] Refactor the lighting code out of main.gd (the author, 2026-12-05; after the light sources and docs/LIGHTING.md, before fine tuning): DONE 2026-12-06: `scene_light.gd` (SceneLight: sun, ambient, brightness / contrast, LIGHT_SCENE, bloom / haze, their panel rows), `track_material.gd` (TrackMaterial: TRACK_SHADER, emission, light glow / far glow), pool / car light panel rows in `track_lights.gd` / `car_lights.gd` `add_controls`; main.gd 2885 -> about 1680 lines; screenshots on 4 spots pixel-identical, verify checks PASS. Cleanups done: one constant `CarMesh.LIGHT_MAX` (also the GLSL array size), shadow distance texts say 500 m, panel switch "Tunnel lights" renamed "Track lights". Original note: scene light (LIGHT_SCENE, ambient / brightness / contrast), track material and emission (TRACK_SHADER), and the light sliders move into own scripts; docs/LIGHTING.md gets the new places. Must be pixel-identical: compare screenshots before and after on a few spots, run verify/shadow_contrast.gd, verify/track_lights.gd and a headless start. Related cleanups from the LIGHTING.md review: CAR_LIGHTS / LIGHT_MAX / the 12 in LIGHT_GLSL as one constant; SUN_SHADOW_MAX_DISTANCE (code 500, texts say 110 m); stale tunnel-only wording (checkbox, tooltip, README, GRAPHICS.md).
- [ ] Shadow concept (the author, 2026-12-05: "the soft shadows are strange", look at them again; decide before fine tuning; start with research and a proposal, no code): per track sun shadow yes / no (night tracks: TR4 has clear sun shadows at night, see "Night mode"), softness and distance per track; one rule for roofs (tunnels, TR7 hall, the Rusty Springs arches count as tunnels: a hard switch would show there), e.g. a penumbra limit by roof height instead of on / off; cost: Godot's distance-dependent softening (PCSS, `light_angular_distance`) scales with sun angle x blur x caster distance (TR7 seg 1015, 1600x900, no pool lights: 1.5 / 0.39° 44 FPS, 1.0 / 0.20° 77, angle 0 146-170, seg 8 140), so it is not used; shadow distance 500 m spreads the cascades; car shadows from pool lights (queue 3). Document the result in docs/LIGHTING.md.
- [ ] Night mode per track (the author, 2026-12-04; parked, fine tuning): TR4 is a night track but the sun still casts clear shadows. Per-track night setup in `LIGHT_SCENE`: the sun becomes a moon (weak, bluish, optional other direction), own shadow opacity (almost none at night), ambient lifts the textures' own colour so the track is not black. Which tracks: at least TR4, maybe TR6 / TR7 (decide with the author). Until then: Shadow contrast -1 weakens the sun's shadows. 2026-12-27: TR4 has a weak bluish moon, a lower ambient and stronger lamps with the day light (`DAY_SCENE`, docs/LIGHTING.md 1.1.3); open: the moon's direction and shadow opacity, TR7.
- [ ] Misty mood, TR3 (the author, 2026-12-04; parked, fine tuning): (2026-12-05: first step done, TR3 has a haze of 0.004 in the horizon's grey, light work queue 7; brightness / contrast still to bake in. 2026-12-10: zone fog DONE (to be checked by the author in the game): misty down in the valley, forest 860-955 + village + start to segment 10 at 0.010, clearer on the heights 90-860 at 0.0018; after the author's tests the mist starts before the left-hand hairpin of the descent (794-856, town sign "Hidden Point" at 837 in it) and thickens over the whole hairpin from 770 to 0.010 at the forest edge (860, `fade_in` 90; 0.0032 at 794, 0.0087 at the sign: driving down into it); 0.004 only on the climb 10-90, blends over 40 segments (about 240 m) there; T and R inherit the zones; docs/LIGHTING.md 1.6 "Zone fog" and 3.5 (segment / height table). Open: tune the values and zone ends in the game; TR3 T: the edge where the grey far hills stood in front of its dark painted treeline is gone with its own dark `haze_color` (0.22, 0.21, 0.23; the mist is darker overall: the author judges it in the game); optional height fog as a complement (mist lying in the valley seen from above; a single level does not separate valley and plateau cleanly, LIGHTING.md 1.6); the volumetric fog item below builds on the zone value.; 2026-12-10: zone light, the forest is darker, sun and ambient and the haze colour × 0.8 (TR3 T × 0.85), LIGHT_SCENE `"zone_light"` with its own range (860-928, ramps 770-860 in and 928-950 out; the first version over the whole valley zone made the village too dark, the second (out 945-980) brightened too late, the author), the village keeps its mist at full light; docs/LIGHTING.md 1.6 "Zone light"; to be checked by the author in the game.) TR3 should look "enchanted": dark and foggy with soft light. Brightness scales sun and ambient together (shadow ratio unchanged), so the author needs Shadow contrast about -0.8 ... -1 as well; that works but takes two sliders. Ideas, only if wanted later: one "Mood" slider coupling brightness and contrast, a per-track distance fog / haze (colour per track, so the far scenery blends into the mist; check against the horizon picture), and the values baked into `LIGHT_SCENE` for TR3 (brightness about 0.6, contrast about -0.5).
- [ ] Light sources at street lamps (the author, 2026-12-04; street lamps DONE 2026-12-05, see docs/GRAPHICS.md "Street lamps": every lamp sprite of CL1, CY1-3, TR2, TR3, TR4 (globes), TR7 has a pool light at its lens, knocked over = off, lamp gain per track 0.5 by day / 1.0 at night; TR4's fire barrels and barrier light tubes DONE 2026-12-05 (docs/GRAPHICS.md "Fire barrels (TR4)", "Barrier light tubes (TR4)"); TR4's flashers, neon signs and magenta obelisks DONE 2026-12-05 (docs/GRAPHICS.md "Signs and flashers (TR4)", "Magenta obelisks (TR4)"); TR7 foundry, chevrons, CY1 LED sign and the remaining glowing props DONE 2026-12-05 (docs/GRAPHICS.md "Foundry, chevrons, LED sign and other glowing props"); open: AL1's locomotive headlight (skipped, steam)): wherever street lamps stand as props, add a real light source (Godot OmniLight3D/SpotLight3D, soft warm cone onto the road), especially on the darker tracks (e.g. TR7 and other night/dusk tracks). Reloaded-only extension, switchable (default on) with a strength slider maybe. Needs: which prop types/textures are lamps (find them via the TRI prop table / glb prop names, per track), where the lamp head is (height, arm direction), and a limit on the number of active lights (only the nearest N lamps ahead of the camera, e.g. 8-16, since Forward+/Mobile have light limits per object; fade lights in/out with distance, no popping). Also: lit road/prop textures must stay close to the game's look (the game draws unlit), so keep the effect subtle by day and stronger where the ambient/sun is low. Check FPS, tunnel lights (lamps inside tunnels?), and interaction with the sun shadow settings. Research done 2026-12-04 (toolkit/docs/EXE.md "Lights in the tracks", tables of every lamp, fire and flashing sprite; data in `data/lights/props_<T>.json`, compact copy of the research output: per prop description label, slot, sprite width / height, head position, head colour and every placed prop [TRI node, offset x, y, z, rotation]): curved street lamps on CL1 (slot 10), CY1 (10), CY2 / CY3 (7), TR7 (28) with the head towards the road (head = foot + (u_head - 0.5) × width across the road, rotation 0 = left side, 128 = right), TR2 floodlight masts (5), TR3 lantern posts (33) and the barn's hanging bulbs (34, nodes 494-516, inside the tunnel 492-519; already lit as tunnel lights, `data/lights/tunnels_TR3.json` group `"prop": 34`: skip slot 34 of TR3 here); TR7's steel truss lamps (22) are lit too (`data/lights/tunnels_TR7.json` group `"prop": 22`: skip slot 22 of TR7 here), TR4 globe lamp posts (19) at the start; fire: TR4's burning oil barrels (slots 29-33, 98 placed, nodes 440-832, animated 5 × 16, flicker), TR4 flashers (26-27) and blinking lights (6-7 white, 9-10 red), neon signs; TR7 foundry: sparks (0-3), pouring molten metal (29-31), the ladle with glowing metal (32), the furnace glow (39), chevron running lights (40-41); AL1's locomotive headlight (19-21, in the second tunnel). Caution: the `head_*` fields of `data/lights/props_<T>.json` come from an automated pass and disagree with the hand-checked EXE.md table for some street lamps (CY1 / CY2 / TR7 head height 0.3 m in the file, 8.4 / 12.1 m in EXE.md): take the EXE.md values. The road JSON exports no prop description index (only the type): match props by node and offset, or add `prop_descr` to `tri.py road_json`. Lights via `track_lights.gd` (a new class per kind; `flicker` for fire, the animation frame for flashers); knocked props must switch their light off. Owner's request (2026-12-04): on TR4 the animated flashing sprites must become light sources in step 2 together with the fire barrels (slots 29-33): the barrier flashers (slots 26-27, alternating left / right at about 3 Hz), the white and red blinking lights (slots 6-7 and 9-10) and the neon signs (slots 1 / 12 / 17 / 20 / 23 / 44); their on / off phase follows `prop_anim_frame` (the shown animation frame), so the light blinks in step with the sprite.
- [ ] Tune per-track light scene values (knobs: docs/LIGHTING.md; TR3, TR4 guessed; the owner finds values with the Ambient slider, then bake them into the table): `scene_light.gd` `LIGHT_SCENE` (ambient and sun factor per track, default 1.0), game panel "Ambient" (`--ambient=<k>`), docs/GRAPHICS.md "Light and camera". 2026-12-27: TR4 and the day tracks have new values (`DAY_SCENE`, docs/LIGHTING.md 1.1.3); TR3 and TR7 are open.
- [ ] Tune brightness / contrast per track; TR3 wanted misty: about brightness 0.6, contrast -0.5: the owner's findings go into LIGHT_SCENE (`"brightness"`, `"contrast"` fields, default 1.0 / 0.0): `scene_light.gd` `brightness_k`, `shadow_contrast` (sliders, default 1 / 0), `SHADOW_CONTRAST_MAX_REDUCTION` (0.8), `SHADOW_FLATTEN_MAX` (0.8), game panel "Brightness" (`--brightness=<k>`) and "Shadow contrast" (`--shadowcontrast=<c>`, -1 ... 1), docs/GRAPHICS.md "Light and camera"; check whether the coat's sun glint or the "Reflect scenery" probe look too hot at high sun energy (c = 1: sun 1.22 instead of 0.8).
- [x] Car headlights (DONE 2026-12-06, to be checked by the author in the game; docs/LIGHTING.md 1.8 / 2.6, docs/GRAPHICS.md "Car lights", `verify/car_lights.gd`): two SpotLight3D with a low-beam projector at the measured lamp positions (`data/lights/cars.json`), shadows of cars and props in the beams, lens / tail / brake glow with bloom, a red light on the road behind; on in dark scenes (`LIGHT_SCENE` `"dark"`) and tunnels, panel "Headlights" Auto / On / Off plus strength / range / tail / brake sliders.
- [ ] Bright tree trunks reflect headlights like road reflectors (the author, 2026-12-10; e.g. the aspens on TR3):
  light-coloured trunks light up sharply in the beam of the cars' headlights. Give such materials a definition that
  reduces this (matt: high roughness, low or no specular, so they only scatter diffusely), per prop description or by
  texture brightness; first find which materials / descriptions are affected (screenshots at night: TR3, other
  birch / aspen / white-trunk props), check that real reflectors and lit signs keep their look, and note it in
  docs/LIGHTING.md.
- [x] Headlight glare and beams in fog (the owner, 2026-12-13; DONE 2026-12-13, to be checked by the owner in the game, in motion; docs/LIGHTING.md 1.8 "Glare" / "Beam in fog", 2.6, docs/GRAPHICS.md "Car lights", `verify/car_lights.gd` section 3c): a glare quad per head lamp (hot core + soft halo, smallest size in pixels for far cars, full looking into the beam, nothing from behind, hidden by the depth at the lens, per view so the mirror gets its own) and an additive fog cone per lamp scaled by the haze density (none without haze, faint from behind); every car. Lens glow decoupled from "Headlight strength" (now × "Headlight glare", at about the bloom threshold). Panel "Headlight glare" / "Beam in fog" (`--headlightglare=<k>`, `--beamfog=<k>`). To judge in motion: an opponent behind in the mirror (cockpit view), far cars on TR4 at night, the cones in TR3's valley and CL3's forest from the look-back and the cockpit view, the defaults of both sliders.
- [ ] Car lights follow-ups: (1) DONE 2026-12-11 for the full field (owner: no budget): every opponent has real headlight spots (`Opponent.lights`, beam shadows within `OTHER_SHADOW_DIST` of the camera; atlas quadrant 3 back to 64 cells, docs/LIGHTING.md 1.5); traffic: DONE 2026-12-14 with a budget (`traffic_lights.gd`: beams for the 16 nearest cars; glow and glare for all); (2) coronas (billboard halos) for far headlights: DONE 2026-12-13 (glare quads, to be checked by the owner in the game, see the item below); tail lights still open, bloom alone gives a few pixels at 200 m; (3) traffic models: DONE 2026-12-14 (`data/lights/cars.json` `"traffic"`, texel rects); cop models open (with the police); (5) headlights blowing out bright car paint a few metres ahead: DONE 2026-12-17 ("Headlights on cars", docs/LIGHTING.md 1.8); open: the traffic's own beams light no cars (`traffic_lights.gd` `_new_beam`), left out because of that; with the cap they could; (4) tune in the game: `HEAD_ROAD` (short tunnels: Auto by time since 2026-12-07); the segment steps over crests, glaring banks / barriers and the hot spot on white lines are fixed 2026-12-06 (track shader `light()` for the headlights: incidence floor `HEAD_K`, cap `HEAD_CAP`, knee `HEAD_WHITE`, docs/LIGHTING.md 1.8): to be checked in the game.
- [x] Headlights Auto like a real car, CY2 big tunnel darker with brighter lamps (the author, 2026-12-07; DONE 2026-12-07, to be checked by the author in the game; docs/LIGHTING.md 1.1.1, 1.8, 2.6, 3.3): Auto switches on after `HEAD_AUTO_ON_S` 0.5 s on tunnel nodes (any length), off after `HEAD_AUTO_OFF_S` 0.5 s in the open (both 1 s / 2 s at first, shortened by the author the same day), fade `HEAD_AUTO_FADE_S` 0.2 s, by the car's segment and game time, a start in a tunnel on at once (`verify/head_auto.gd`); CY2 `LIGHT_SCENE` `"tunnel_ambient"` 0.5 (new per-track field) and the wall lamps of the 1058 m tunnel class `tunnel_wall` with file gain 2.5 (`data/lights/tunnels_CY2.json`): first guesses, tune in the game (drive CY2 330-380, the underpasses 1244 / 1340, the big tunnel 592-767; at seg 717 the change is modest); `verify/track_lights.gd` expects car shadows only where a light reaches the threshold. Both delays are live panel sliders since 2026-12-08: "Headlights on delay" / "Headlights off delay" (`CarLights.head_on_delay` / `head_off_delay`, 0 ... 3 s, `--headlightondelay=<s>` / `--headlightoffdelay=<s>`).
- [x] Headlights Auto also in CL3's forest (DONE 2026-12-07, to be checked by the author in the game: drive CL3 428-635): `CarLights.car_in_tunnel` also counts node mode 8 (forest roof, `TrackModes.COVERED_EXTRA`; only CL3 has it, nodes 428-635, 1241 m), same delays; only Auto's switch, the car's tunnel look, tunnel amount / weights / depths, pool lights and mirror stay on the tunnel modes (docs/LIGHTING.md 1.8; `verify/head_auto.gd` section 3).
- [ ] Forest ambient sounds (the author, 2026-12-04): when driving through forests, fade in fitting ambient sounds (birds, wind in the trees, rustling). Reloaded-only extension (the game has none), switchable and part of the sound optimisation below. Trigger: node mode 8 (forest roof, the redwoods of CL3, see `track_modes.gd`) and, where the glb/props show dense trees, maybe other stretches; fade in/out like the tunnel sounds (`smooth_tunnel` logic in `sound_logic.gd`; a voice on the Ambient bus, docs/SOUND.md). Needs own sound material (no EA files in the repo, so own or freely licensed samples under the project licence); maybe different beds per track (redwoods vs. palms).
- [x] HUD drawn cleanly (2026-12-09, `hud.gd`, `hud_map_board.gdshader`, docs/PORT_STATUS.md "Game HUD"; to be checked by the
  author in the game): map with smooth scrolling and turning, a round antialiased road through every node, own dots, arrows
  and board; top bar with own lines and text (Copperplate CC Bold, OFL 1.1), only the icons are still the game's
  bitmaps. Tachometer and start lights unchanged.
- [x] Map: coloured player dot (the author, 2026-12-04; done: slot colours from the EXE, own round dots 2026-12-09): the player's position marker on the game HUD's map (`hud.gd`) should be drawn in colour, as in the original (not the current plain marker). Check the original's colour and shape for the player (and for opponents/traffic, if the map shows them) in the EXE's map drawing and the HUD archive (`toolkit/nfsse/maskhi.py`, `hud.json`), keep it readable at the new HUD scale (`element_scale`, default 0.65).
- [x] CL3 near the lighthouse: sand-coloured flat patch (the author, 2026-12-04; segment 1313). Cause (2026-12-06): in
  the data, strip 0 (`5/C000`) of chunks 362-365 (the other leg of the hairpin) reaches back over the road of nodes
  1316-1328, 0.3-2.6 m above it; the game never draws the two together (it draws from the viewer's block forward).
  Fix: toolkit `track_glb.py overlaps` lists every terrain strip over the road of far nodes (only CL3 on all 17
  tracks: 16 strips, also 324-336 over nodes 1432-1481), `gamedata/tracks/<T>/<T>_overlaps.json` next to the glb, and
  `track_overlaps.gd` shows each only while the camera is within its window of its own chunk; checked by
  `verify/terrain_textured.gd`. 2026-12-07, generalised (the legs' terrain also overlaps beside the road: foreign
  meadow cutting into the house at 1426, strips floating at 1335): the exporter cuts every terrain triangle that
  overlaps the terrain of a road part > 24 nodes away (< 30 m height difference) along the overlap into
  `<strip>_over<k>` meshes (CL3 186 strips -> 380 pieces, AL2 / AL22 28 -> 56), fences and props over the other
  leg's terrain are listed as a whole (CL3 10 fences, 59 props, e.g. the house prop_795); only the leg nearer to the
  camera (in nodes) is drawn there, no holes (sampled < 0.3 m2), CL3 switches at camera nodes 1387-1393 (nearest
  switching mesh 102 m away). Checked by the author in the game 2026-12-07: good so far.
- [x] DONE 2026-12-07 (to be checked by the author in the game) Painted roof shadows: the game paints a roof's shadow
  into the road under it (darker copies of the open-road texture), so under bridges and arches the road showed two
  dark bands (painted + the offset real sun shadow). Toolkit `track_glb.py shadows` finds the copies (tunnel-mode
  chunks, same size, RGB correlation >= 0.87, factor < 0.9) into the reviewed list `toolkit/nfsse/painted_shadows.json`
  (AL1, AL3, CL2, CY1, CY2, TR1, TR5; T / R variants inherit the 001 pairs; TR1 `13A0` added by hand: a repaint, not a
  copy); the glb and the variant textures give them their bright twin (open road pixel-identical; the other 10 glbs
  byte-identical). Long tunnels lost their painted darkness and are darkened by the light instead: ambient ×
  lerp(1, 0.5, smoothstep over the depth 25 ... 75 m to the nearer portal), short passages untouched (docs/LIGHTING.md
  1.1.1). To drive: CY1 498-512 and 1060-1175, CY2 84-92 and 247-255, TR1 400-412, TR5 360-412, AL1 1596 and 1836,
  AL3 616-640 and 1080-1120, CL2 1144-1175 and 1464-1575, TR6 mine (199-546), CY3 / TR3 / TR4 / TR7 tunnels.
  Same day, after the author's test (AL3 seg 612: bright road under dark painted walls did not fit): the long tunnels
  of AL1, AL3 and CL2 keep their painting (`"keep"` entries in the list, survive a rerun) and the ambient darkening is
  off (`TUNNEL_AMBIENT_MIN` 1.0); only the bridges and arches of CY1, CY2, TR1, TR5 are unpainted.
- [x] Painted sides: the game also paints sun and shade into the open road's walls and verges. Step 1 (CY1, CY2, CY3)
  built 2026-12-27, checked by the author the same day (good): 14 dark pictures show their bright twin (hand-made list
  `toolkit/nfsse/painted_sides.json`, standard, T and R; docs/LIGHTING.md 1.1.1). Places: CY1 60, 492-512 (the
  underpass) and 1060-1175, CY2 330 and 1140-1200 (panel walls), CY3 40, 1015 and 2000, also with T.
  Step 2 started 2026-12-27: AL2 / AL22 and AL3 (16 pictures: rock, meadow, tree walls, AL3's left canyon wall),
  checked by the author 2026-12-27 (good). Places: AL2 324, 816-871 (cliff on the right), 1600, 1916-2079 and 2080-2311 (rock
  below shaded snow), AL3 0-467 and 456 (snow and trees), 584-771 (canyon), also with T. AL2's rock foot on the
  right (`6/A000`, seg 232-395 and 1184-1351), painted nearly black without a bright twin, stays as it is (the author,
  2026-12-27).
  Step 3 built 2026-12-27: AL1 and TR6 (7 pictures), checked by the author the same day (good). Places: TR6
  180-196 and 548-992 (left canyon wall), AL1 504-2079 with 1156-1423
  (hollow on the right), also with T. CL2 and CL3 keep their painted grass on the left: tried, too bright and flat by day (the
  author, 2026-12-27). The review of all tracks is complete; CL1, TR1 ... TR5 and TR7 have no pair (reasons in the list and in the
  toolkit's docs/FORMATS.md). Staying painted, no bright twin: the dark rock of CL1 (`4/B000`), CL2 (`5/B000`) and CL3
  (`3/B000`), TR6's wall foot (`11B0`), the forests of CL3 (428-635) and TR3 (856-955).
- [ ] Unlimited draw distance shows things the game never shows (the author, 2026-12-07): Reloaded draws the whole
  track, the game only a window of blocks around the car, so scenery of far road parts can look odd. Example: on CL3
  after the lighthouse a big "wall" stands in view, the back of the higher terrain of the opposite road part. There
  are such places at several spots. Find a nice solution (not decided; keep the long view distance in mind): first
  collect the places per track with screenshots, then weigh e.g. closing or dressing the open backs, hiding or
  fading far road parts per camera position, or fog / a distance limit (see the fog item under "Views and graphics"). The
  overlap rule above only handles terrain that overlaps, not terrain that is merely visible from behind.
  (2026-12-10: the end of CL3 is another such place, parts that were never modelled or textured from behind.)
- [ ] Too little scenery beside the road, the horizon picture shows through (the author, 2026-12-10): the same cause
  as the item above, the other way round: with the long view distance the horizon picture is seen where the game never
  drew it. Example AL2 at the bridge: to the left there is a lake. Where the horizon picture's water shows, it matches
  the modelled shore line; in Reloaded it does not, and below the shore line the horizon's mountains show through.
  Collect the places per track (screenshots) and decide together with the item above: fill the gaps (a ground / water
  plane under the horizon, an extended skirt at the far edge of the modelled terrain), or match the horizon to the
  model; keep the long view distance. The fog item under "Views and graphics" is related.
  (2026-12-16: AL2 / AL22's lake is done this way, a water plane to the horizon, track_water.gd.)
- [x] DONE 2026-12-04 (B + R + W and N + B removed from the keys, N + Shift kept: it only acts with the panel's NITRO cheat checkbox; R resets also with B held; `_nitro` / `nitro_combo` unchanged in `car_model.gd` for `verify/emu/nitro.py`; to be confirmed by the author in the game) Remove the NITRO cheat key combination (the author, 2026-12-04): B+R+W (and N+Shift/B if it counts as the cheat) no longer triggers nitro in Reloaded; this frees key B for "Look back with key B" below. Keep the nitro block itself (`0x3ed8e..0x3eea8`, ×4 torque path, `_nitro`) so `verify/nitro` and the emulation comparison still work: only decouple it from the key input in `main.gd` (~line 1006); activation stays available via the game panel's NITRO checkbox. Update README/controls and the docs that mention the key combo (EXE.md keeps documenting the original cheat, marked "not in Reloaded"). Physics unchanged with nitro off.
- [x] DONE 2026-12-04 (panel checkbox "Look back with B", default on, `--nolookback`; chase views and the old camera turn 180° about the car in 0.18 s with smoothstep, reversible mid-turn; cockpit and in-car cut to a rear bumper camera without dashboard and mirror; see docs/GRAPHICS.md; to be confirmed by the author in the game) Look back with key B (the author, 2026-12-04): hold B to look backwards (the camera turns 180 degrees, back to the normal view on release), as in the later NFS games (not in NFS SE). Reloaded-only extension, switchable. Check: B is already read in `main.gd` (~line 1006) for the NITRO cheat combination (B+R+W, `_nitro`): the look-back key must not trigger or disturb it (or pick the cheat's keys apart, e.g. look back only while no other cheat key is held). Works in chase and cockpit view (cockpit: dashboard and mirror stay, outside view turns; maybe hide the cockpit overlay while looking back); the rear-view mirror (see below) and the horizon/sky rows must follow the turned camera (`_set_horizon_fov`); sound view (cockpit/outside sound) unchanged.
- [ ] Sound optimisation (the author, 2026-12-03): improve the sound beyond the original's mixer, as a modern layer
  on top of the faithful port (switchable, default on): reverb/echo in tunnels, galleries and under bridges
  (reverb bus per node mode: wet level and decay by the tunnel type and length, a short-lived tail when leaving;
  engine, tyres and wind go through it), distance/Doppler and occlusion for outside views, proper stereo panning
  and a better volume curve instead of the assumed linear mixer, filtering (low-pass behind walls, in the cockpit
  vs outside), smoother loops (crossfades, no clicks at sample ends), resampling/pitch quality (Godot's filter vs
  the game's mixer), and a loudness balance between engine, tyres, wind and crash sounds. Needs the tunnel/bridge
  wind port first (see the wind sound item) and the node modes (`track_modes.gd`). Keep the game-faithful values
  available as a switch ("original sound") so verify/emu/sound.py stays meaningful. Superseded in part 2026-12-09
  (docs/SOUND.md): no "original sound" switch any more (the owner's decision: the game's mixer is gone, its logic is
  kept and frozen by `verify/sound_logic.gd`); done: tunnel reverb (one reverb on the SFX bus, faded by the tunnel
  flag; not yet per tunnel type / length), distance low-pass, Doppler for every car, 3D panning, cabin low-pass,
  group sliders for the loudness balance. Open: reverb by node mode / tunnel length and under bridges, occlusion,
  a better volume curve, smoother loops.
  - [x] Tunnel fades (2026-12-03): "Smooth tunnel sound" (game panel, default on, fade time slider, default
    0.25 s): wind volume / pitch crossfade at the portals, TR6 slot 80 faded in / out; off = the game's values
    (`sound_logic.gd` `smooth_tunnel`, `verify/tunnel_fade.gd`). Not heard in the running sandbox yet. Police
    siren tunnel variant: not ported, no fade.

- [ ] Nicer cockpit needles: today flat tapered quads like the game (`0x2fc40`, colour/width table `0xea710`).
  Modern: small 3D needle meshes (or at least shaded 2D: gradient, soft drop shadow on the dial face, a centre
  cap), anti-aliased, smooth sub-pixel motion. Keep the game's dial geometry (centre, length, angle range from
  the dash export) so the readings stay correct.

- [ ] Pseudo-3D cockpit (2.5D) from the 2D dash art, in this order (most effect per effort first):
  1. Gauge glasses as transparent 3D discs over the dials, reflecting the live sky/scene; needles in 3D (see above)
     casting real shadows on the dial faces.
  2. Lit dash: depth + normal (+ roughness) maps derived from the art (local depth estimation, e.g. Depth
     Anything V2 Small, Apache-2.0; the larger models are non-commercial), hand-fixed where needed. Sun direction
     follows the heading, A-pillar/roof shadow sweeps over the dash in turns, chrome rings glossy, plastic matte.
  3. Layers with parallax (dash, gauges, wheel, frame at slightly different depths), driven by the ported head
     movement (lean/shake of camera modes 0/1). Windscreen: faint dash reflection, low-sun glare.
  4. Steering wheel: the art has only 6 pre-rendered steps; with light/parallax a modelled 3D wheel that turns
     smoothly would be the clean solution.
  Derived maps are EA-derived: generated locally at export from the user's install, never shipped. Prototype on
  the Viper first to see whether automatic depth is good enough or each car needs hand work.

- [ ] Light effects: subtle reflections on the cars (car paint material with clearcoat, reflections of the
  sky/horizon and the scene via reflection probes or SSR); headlights (spot lights + lens flare/bloom) and tail
  lights that switch on in the dark: tunnels (node modes, see Physics), night and dusk (the T/M/R horizon
  variants suggest time of day per track: check what the game uses), brake lights on braking. Needs the 3D car
  models.

- [x] Suspension travel (visual pseudo-sim): the wheels stay on the road, only the body + well liners pitch/roll
  about the wheel centres' height between the axles; the game's lean is the target of a damped spring per axis
  (1.7 Hz, zeta 0.55), body raised 1.75 cm (2.5 cm looked too high), travel limited per wheel from the geometry (car_mesh.gd SPRING_HZ,
  docs/GRAPHICS.md "Car model"); heave on jumps and landings (droop in the air, landing compression and rebound, docs/GRAPHICS.md
  "Car model" Heave). Constants checked by the author in motion (2026-12-03). Left: no per-wheel road contact (the
  wheels follow the body's road plane, not the road under each tyre); no heave from road bumps.

- [ ] Menus, hybrid (decided 2026-12-08; build them only once the race loop stands: opponents, start, finish,
  pause). The original's flow and layout (Game Mode -> Control Central with 4 tiles -> car showcase / track screen
  -> race -> pause -> finish menu -> standings), drawn natively in Godot (live text, any resolution, own options),
  multiplayer screens dropped. Backgrounds: the original 640x480 reliefs with the baked text removed. Reconstruction
  from the ISO (FRONTEND/ART + GART, both languages): per 12x12 tile the background is the group of screens that
  agree in both languages on >= 2 distinct screens. Families beige (setup), teal (checkpoint / pause), blue
  (standings) are clean except where every screen has text (title start, DONE); those spots get a one-off patch
  made by the author (generative fill), the only part that goes into the repo (own asset); the build step
  reconstructs the rest and must reproduce it exactly. Work files, masks and scripts:
  workspace `menu-fill/` (outside the repos, EA-derived). Toolkit: `btree.py` (0x46fb) for ALPBST, CHECK/AL2, CY1,
  LOOP3.

- [ ] Track screens with a live background (the author's idea, 2026-12-08), instead of the reconstructed track
  menu pictures (SEL + BST give only 2 screens per track: 17-26 % would need filling). Behind the track screen a slow
  camera flight over that track (e.g. a smooth spline above the TRI road nodes, or a fixed set of nice views with
  slow dolly), rendered into a SubViewport and run through a post shader that imitates the original look: relief /
  emboss (better from depth + normals than from texture luminance, which shimmers in motion; a light blur first,
  the originals are soft), then a gradient map in the track's colour scheme (ramp per track taken from the original
  SEL/BST pictures at build time), the bright hot spot / vignette of the originals, darker zones under the text.
  To decide: same effect for the other menus (car showcase?), load time (the track must be loaded for the menu;
  load it in the background), whether opponents/traffic drive through.

- [x] DONE 2026-12-16 (track_water.gd, docs/GRAPHICS.md "Sea", LIGHTING.md 2.9; panel "Sea", `--nosea`) Sea to the
  horizon on CL1 and CL3 (taken over from Remastered, branch `modern-assets`, on its own here): the painted sea
  strip becomes water (waves, sky reflection, foam), a masked level plane continues it to the horizon. To check in
  the game: CL1 / CL3 and their T variants (water colours of T, the glitter at a low sun, the far fade into the
  horizon picture, the sea mist), CL3's lighthouse bay, the mirror. Open:
  - [x] DONE 2026-12-16 AL2 / AL22: the mountain lake (7/C000, 8/C000) as water, `"kind": "lake"` (level strips at
    y -30; calmer, darker, no foam; T darker). Second step the same day: the first version had water on the strips
    only, behind them the pale horizon picture; now a masked plane continues the lake to the horizon (mask = the
    ground nearer to the lake strips than to any other world edge, `_build_lake_mask`), the far water fades into the
    horizon picture mirrored at its horizon line (`far_mirror`), reflect 0.65. To check in the game: the lake from
    the road (640-1100, 690 towards the bridge) and from the bridge (water on both sides), the far shore line at the
    horizon, no water elsewhere on AL2 / AL22 (e.g. around 500, north of the bend 900-1000, from 1150-1300), T and R,
    the shore line (v 0.52 ... 0.62) up close, the glitter at a low sun, the mirror.
    Third step (the author's test of 4cdaa46): the water ended at a straight line in the open (859, right); the mask
    now counts only low world edges (from which the void beyond could be seen) as land and fades into the horizon
    picture at its edges. Fourth step (his test of a7ede49): the lake has its own hazed, wave-broken Fresnel reflection
    (no crisp mirror of the far shore, more body colour), and the bank stays matte (texture sampled as TrackMaterial,
    shore range 0.51 ... 0.55): to check at 687, 808, 844. Fifth step: the valley left of the road at 428-560
    (outer edges down to y -59) is part of the lake (from the hill at 424 the painted lake band showed): to check
    at 424 / 460 and that start and finish stay dry. Sixth step: the valley is its own lower lake (-58.3), the
    slopes at 483 are no longer drowned. Open: at the start (node 10, looking left) the horizon picture's painted
    lake band shows below the road as before (low outer edges, chunks 0-4, outside LAKE_NEAR): decide whether it
    gets water too.
  - [ ] CL2 has no sea strip (the sea only in the horizon picture): a plane would need its own coast line.
  - [ ] No breaking waves, no depth, no mirrored 3D scenery in the water (only the sky picture; the lake's far water
    shows the horizon picture mirrored).

- [ ] Rain and wet track (the author's idea, 2026-12-15; to look at later, own work item): wet road with puddles and
  reflections (SSR or planar/probe reflections on the road shader), spray and mist behind the cars, rain particles,
  drops and wipers on the cockpit windscreen, rain sound. To decide: which tracks / variants get rain (the T variant
  is the evening/weather one), whether wetness changes the grip (physics: then with the EXE-comparison discipline, as
  an option off by default), performance with the full field.

## Release (sandbox builds on GitHub)

Goal (2026-12-07): offer a sandbox build as a GitHub release soon. The release must hold no EA data, so the player
makes the assets once from their own CD/install. Plan, smallest steps first:

- [ ] **One asset load path (runtime only).** Almost everything is already read at runtime (`Image.load_from_file`
  in cockpit, HUD, car textures, horizon, anim props, variants); only the track glb goes through the editor import
  (`main.gd` `_load_glb`: imported PackedScene if present, `GLTFDocument` as fallback). Always use `GLTFDocument`,
  also in the editor, so what is tested is what ships. The import options lost (`AL1.glb.import`: `generate_lods`,
  `create_shadow_meshes`, mesh compression) are performance only; compare AL1 (2-3 screenshots, FPS) against today.
  Bonus: no `--import` step for the data in new worktrees.
- [ ] **Data folder outside the package.** `GamePaths` (`src/paths.gd`) `CARS` / `TRACKS` from one setting:
  `res://gamedata/cars|tracks` in the editor (as today), `user://data/...` (or a folder next to the executable) in an
  export. Mind case-sensitive paths on Linux.
- [ ] **Build flags (feature tags).** Two export presets in `export_presets.cfg`: "Sandbox" (custom feature tag
  `sandbox`) and later "Release". One central check (e.g. `Build.sandbox := OS.has_feature("editor") or
  OS.has_feature("sandbox")`) guards slider panel, debug overlay, FPS graph and the command-line switches (today
  spread over `main.gd`, `scene_light.gd`, `track_material.gd`, `track_lights.gd`). GDScript has no conditional
  compilation: to really leave debug code out, exclude whole files via the preset's export filter and load them
  with `load()` behind the check (no `preload`).
- [ ] **Asset builder without Python on the player's machine.** Package `build_assets.py` + toolkit (numpy,
  Pillow) with PyInstaller or Nuitka as one executable per platform (built in CI on macOS/Windows/Linux runners;
  ~30-60 MB each; PyInstaller is sometimes flagged by Windows virus scanners, Nuitka less so; on macOS it sits
  inside the signed app bundle). Long term option: port the exporters to GDScript and drop Python entirely.
- [ ] **ISO as input.** Check first (no code change): does the CD image alone (its SIMDATA, not an install) cover
  every `build_assets.py` step? Then accept an ISO directly (pure-Python ISO reader, e.g. pycdlib, so Windows
  needs no extra tools); today `--cd` only serves CARSPECS.
- [ ] **Setup screen in the game.** No second app: when the data is missing, Godot shows a setup screen instead
  of the menu (`FileDialog`: ISO or game folder), runs the packaged builder via `OS.execute_with_pipe` with a
  progress display, writes to the data folder, then continues.
- [ ] **Precompute cache (only if load time or FPS got worse).** (The AI's data: see "Full field: precompute the AI
  data in the builder".) After the builder, a "preparing tracks" pass over
  all tracks: glb -> `ImporterMesh` -> `generate_lods()`, `create_shadow_mesh()`, compressed `get_mesh()` ->
  `PackedScene.pack()` -> `ResourceSaver.save("user://cache/<T>.scn")`; later loads read only the .scn. Cache the
  raw geometry only (materials, variants, `TrackMaterial.apply_to` stay per load, or code changes would leave
  them stale). Cache key: Godot version + own cache version + glb hash (`gamedata/build_manifest.json`). To check in a real
  export build: is `generate_lods` (meshoptimizer) in the export templates? Runtime texture VRAM compression
  (`Image.compress`) is probably editor-only; irrelevant at these texture sizes.
- [ ] **CI release workflow.** On a tag: headless `Godot --export-release "Sandbox"` for macOS/Windows/Linux
  (export templates installed in the job) plus the builder executables, draft release as in nfsse-enhanced
  (publish by hand). macOS unsigned at first: document "right-click -> Open" (Gatekeeper).
  With the AI in C++ (AI opponents section) the job also builds its library for every platform.
- [ ] **Licence check of the package**: no file derived from EA data in the export (export filter excludes
  `gamedata/`); LICENSE, LICENSE-assets and ASSETS.md included.

## Code quality

- [ ] GDScript debugger warnings (the author, 2026-12-03, screenshot of the editor's debugger on script reload;
  many repeats, among them `car_model.gd:450`): (1) `INTEGER_DIVISION` "Decimal part will be discarded":
  mostly deliberate, the port mirrors the EXE's integer arithmetic (`idiv`, shifts), so do NOT change the maths:
  mark each intended site with `@warning_ignore("integer_division")` (or use `/` on floats only where the
  game does) and review the rest; an unintended one would be a real physics bug, so check every site once.
  (2) Shadowing: local variable `tr` shadows `Object.tr()`, parameter `p` shadows the class variable `p` (car_model
  line 56), parameter `name` shadows `Node.name`, local `step` / parameter `step` shadow the function `step` (line
  125), variable/parameter `len` has the name of the built-in `len()`. Rename them (after the Crash mode, ABS and
  sound work have landed, to avoid merge conflicts in car_model.gd/car_sound.gd/main.gd), then reimport and
  check that the debugger is quiet; physics results must stay identical (`verify/run_all.sh`). Consider failing
  the headless verify runs on new warnings.

## Assets

- [x] Own track exporter (2026-12-06): `toolkit/nfsse/track_glb.py` makes the glb (step `glb`, no tailslab, no
  Blender); `compare` against the converter's glbs shows only the intended left-out strips (ASSETS.md "The track
  model"). Open: other colour variants as their own glb (today `variants` swaps textures by material name).
- [ ] AI speed records (2026-12-06): `tri.py` exports the 600 3-byte records behind the TRI node table raw as
  `ai_speed_0` / `_1` / `_2` per chunk (road JSON). Order, meaning and units are not checked (FORMATS.md "AI speed
  records ?"; the per-chunk indexing is inferred from the data): read them in the EXE before using them.
- [ ] The racers' crash body from their PDN (see Physics, crash mode): no export; the values could be hardcoded like
  the traffic models' (`traffic.gd` `PDN_BODY`, 2026-12-14); `car_model.gd` `_crash_setup` still reads only a
  `"crash"` entry of gamedata/cars/<CAR>.json, which nothing writes.
- [x] Car material maps in a higher resolution (the owner, 2026-12-18): `data/materials/<CAR>.json` holds one class per
  game texel (e.g. 81 x 36 for DVIPER `bott`), so paint / trim / glass / chrome borders are texel-sized steps and the
  paint looks blotchy under the modern light (sky reflections, sun highlight). Make the class maps finer than the
  game textures (e.g. 4x, with smooth borders: upsampled masks, edge-aware against the upscaled car textures, or
  hand-drawn regions as vectors) and feed paint roughness / clearcoat from them; check every car, keep the old
  maps' look as the baseline. Done 2026-12-18: `data/materials/fine/<CAR>.json` (4 x, `car_materials.py fine`), the lit
  shader blends the classes' values over the fine texels (docs/GRAPHICS.md "Car materials"). Open: the pictures' own
  pixels still step (painted window frames, vents); smoothing those would be an upscale of the car textures.

- [ ] New car models (docs/GRAPHICS.md "Own car models (GLB)"), once their repository (nfsse-reloaded-cars) is published:
  add them to the README ("Improvements over the original", "Current state"; take "Improved / upscaled car models" out of
  "Further goals" as far as it is done) and let the build scripts download them into `gamedata/cars/reloaded/`.
  The traffic's (docs/TRAFFIC.md "Own models"): built and approved (2026-12-28); add them to the README's "Road traffic"
  with the others. Open: models for AXXESS BMW JEEP RODEO; roof lights of COPMUST with the police.
- [ ] Other cars mirrored in the paint (the author, 2026-12-28; after the rim blur, same code): the player's reflection probe leaves
  out every car (`CarMesh.CAR_LAYER`), so paint and glass show only the scenery. Wanted: the opponents in it, the own car still
  left out. To solve: opponents near the player use the same probe and must not mirror themselves; the probe is taken from the
  car's centre, so a car right beside it appears shifted. Check with clips (overtaking, starting grid) and measure the full field.
- [ ] Later: levels of detail for the new race car models on weaker machines, and a blurred picture for the rims of fast wheels
  (spokes can seem to turn backwards). Cost of the full field (8 cars, 5120 x 1440, starting grid on AL1, 2026-12-28): 203 FPS
  with the original models, 188 with the new ones.

## Verification debt

Ported from a static reading only, not compared by emulation: wall crash branch, signs, chase camera,
projection centre, cockpit animations, sound triggers for walls/gravel/horn. Nothing except acceleration and
the cockpit vanishing point has been compared with the running game.
