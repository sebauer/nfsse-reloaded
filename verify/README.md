# Verification

Headless checks of NFSSE Reloaded (Godot `SceneTree` scripts in this folder) and comparisons against the
original game code (`emu/`: the EXE's routines run in Unicorn on a car struct). Nothing here contains game
data; everything reads the local exports (`cars`, `tracks`) and the game folder.

## Requirements

- Godot 4.7 (`GODOT`, default `/Applications/Godot.app/Contents/MacOS/Godot`).
- `cars/*.json` and `tracks/AL1/` exported (`build_assets.py`, see `ASSETS.md`); `cars/sounds/`
  for the sound scripts. In a worktree, symlink them from the main checkout.
- A fresh checkout has no `.godot` class cache yet: run `Godot --headless --path . --import` once
  (`run_all.sh` does it), otherwise `CarModel` / `TrackRoad` are unknown.
- For `emu/`: the game folder with `NFS.EXE` (the tested 86f8 EXE) and `SIMDATA/MISC/AL1.TRI`, given by
  `NFSSE_GAME` (required, read only), and a venv:

      python3 -m venv verify/emu/out/venv
      verify/emu/out/venv/bin/pip install -r verify/emu/requirements.txt

  `emu/out/` (not committed) also takes the exchange files and traces; `NFSSE_VERIFY_OUT` moves them.
  `toolkit/nfsse/le.py` caches the EXE's fixups in `toolkit/nfsse/fix.pkl` (ignored); delete it after switching the EXE.

## Standard regression

    NFSSE_GAME=<game folder> sh verify/run_all.sh   # Godot checks; plus EXE comparisons if the venv and NFS.EXE exist
                                                    # (start_lights.py, prop_anim.py and crash_cam.py of them print PASS / FAIL too;
                                                    # aids.py prints differences only)

Exits 1 on a FAIL. Reference values (2026-12-03, a66db7a):

| check | expected |
|---|---|
| `accel.gd --check` | Viper, automatic, start in N with D selected on the first tick: 0-60 mph 4.93 s, 0-100 mph 10.80 s, 1/4 mi 13.37 s @ 113.8 mph |
| `full_drive.gd --check` | AL1: segment 2077/2079, 10 jumps, max air 42 ticks, no NaN, never below the road (also printed: 221.2 s, wall ticks 54; from the EXE's grid place since 2026-12-07, before 9 jumps, 227.9 s, 63) |
| `pose.gd --check` | wheel contact vs road: rms <= 0.03 m, deepest >= -0.40 m, highest <= 0.40 m (now 0.024 / -0.300 / 0.359) |
| `race_end.gd --check` | every exported open road: past the finish line (nodes − 181) the game's take-over stops the car before the last node; rolling back below segment 12 it is taken over and held at z >= 18 m (both with the race simulation on); with it off (the default) full throttle past the last node and rolling back past node 0 put the car back at the start (at most 2 m past the end before), no take-over (AL1 now: taken over at 1900, handbrake turn 35 ticks, stopped on 1921 after 8.1 s, no crash; resets after 10.5 s / 3.4 s; the below-the-road check skips crash ticks) |
| `tunnel_light.gd --track=TR1 --check` (only when tracks/TR1 is exported) | tunnel light: none anywhere on TR1 (gantries 18 m, rock arches 42 m) and at TR7's 54 m arches, full in TR7's long tunnel and 0 past it, TR4's tunnel over the wrap one run, AL1's 72 m tunnels 13 %; main.gd on TR1 through all four arches: ambient / sun energy exactly the open-road values before, in and after each |
| `crash_camera.gd --check` | crash camera (crash_camera.gd): attitude limits of `0x14de8` (11 cases); Viper on AL1 at 50 m/s 40° into the right wall: cockpit view goes 0 -> 13 -> 10 -> 0, chase view 3 -> 13 -> 3, back on the tick the crash ends (now 130), the view key refused while the timer runs, the camera at most 6 m above the road in mode 13 while crashing; full AL1 drive at throttle 0.9 (full throttle spins the car near nodes 1128 ... 1223, where mode 13 is right) never leaves mode 0; all that with and without the classic camera; without it also: the car facing the wrong way at 5 m/s (no crash) stays in mode 0 with the view key working, and the full-throttle drive with the spin (now 400 ticks with a bad attitude) never leaves mode 0 |
| `race_start.gd --check` | Viper on AL1, race simulation on: shift up held from tick 0 never selects D (car does not move, N); up on tick 149 ignored, a fresh press on tick 150 (clock 300) selects D, none held over; lamps by clock (lamp i from 60 i, green from 300), bar from tick 180, race time = (clock − 300) / 60, start camera ends (tick 75); off: D on tick 0, moving at once |
| `horizon.gd --check` | every track in tracks/ with `<T>_horizon.png`: `main.gd` `_set_horizon` sets the horizon sky, and the picture straddles the horizon line with 16 ... 240 screen rows of 480 above it (open roads 2 rows per image row around the JSON's `horizon_row`; circuits TR1-TR7 the 3D ring's placement, `HORIZON_RING_LO`); mirror: `horizon_mirror` gives mirrored for CL3/T, TR1/T, TR2/T (`HORIZON_MIRROR`) and TR3 (JSON), not for CL3, CL3/R, TR1, AL1/T, and the forced on / off; the shader flag follows the panel's mode live |
| `tunnel_fade.gd --check` (only when tracks/AL3 and TR6 are exported) | Reloaded-only tunnel sound fade (`car_sound.gd` `smooth_tunnel`, one segment per tick at 30 m/s): AL3's first tunnel (616..639), wind channel off = the game's switch in one tick (vol 60 -> 80, pitch 64 -> 94 and back), on (0.25 s) = 7 ticks between the two at each portal, steps <= 3, the game's values outside; TR6 slot 80 (rand() fed: shots on the first and last tunnel segment) off = 126 at once and playing on after the exit, on = 17 rising to 126, the late one fading after the exit and stopped 8 ticks later |
| `prop_anim.gd --check` (only with `tracks/<T>/<T>_anim.json` from `toolkit/nfsse/fam.py anim`) | animated props, every track with the export: each placed animated description animated (AL1 1, TR1 1, TR2 4, TR3 3, TR4 10, TR5 0, TR6 1, TR7 3 = 23), all frames loaded and of one size, frame 0 = the glb's texture within 3 of 255, every plane and sun-shadow copy carries the description's material, the shown frame = (clock / delay) % frames over two cycles and every frame shown, "Animated props" off restores the glb's material; then every track: the static glowing props (`"material"` entries of `lights/emissive_<T>.json`) found and glowing, no other prop material glowing |
| `ai_drive.gd --check` | AI driver (docs/AI_DRIVER.md), Viper, strength `AiDriver.STRENGTH_DEFAULT`, from the opponent's grid place (since 2026-12-07 the EXE's, node 20): AL1 to its stop past the finish, one lap of TR1, then the crest checks (ZR1 on AL1 at 0.85 and at the default strength, Viper and Supra on AL2); a missing track or car prints "SKIP ... (missing ...)" and fails; each run must reach its end without NaN, at most 5 wall ticks, no recovery (stale reference, 2026-12-06 at strength 0.85: AL1 179.4 s, 0 wall ticks; TR1 51.0 s, 0 wall ticks) |
| `ai_start.gd --check` | start grid and AI start (docs/AI_DRIVER.md "Start", "Rejoin"): player and opponent grid places of every exported track against the EXE's Head To Head table (toolkit docs/EXE.md "Start grid", node 20, ±0.05 m); all 8 cars on AL1, CY1, TR1, TR3 from the opponent's place with the countdown hold (155 ticks): steering at the green light within 1 unit, at most 3 steering reversals in the first 3 s, the launch not ended by steering, 100 km/h within the car's calibration t_launch_hold + 1 s, no wall ticks in 20 s, no recovery, no NaN; prints one table row per run; a missing start track or car prints "SKIP ... (missing ...)" and fails |
| `ai_racecraft.gd --check` | AI racecraft (docs/AI_DRIVER.md "Racecraft"): scripted cars around the AI on AL1 / AL2, the cases a ... u described in the script's header (pass, follow, alongside, horn, squeeze, cut-ins, defence, follower); everywhere 0 contacts (i / l / m: light ones), never on the shoulder, no NaN, no walls, no recovery. Since 2026-12-09: p f (a close follower closing at 3 m/s heading inside before AL2 858, its gap held by the script: 4.8 m behind 1 defend to the inside, 3.5 m behind none, "nose") and p g (AL1 straight, pulling out while closing at 3 m/s from 14 m: no defend, "nose", goes past without contact), v (two cars standing abreast block the AL1 10 m road: the AI stops 0.6 m behind them and waits 14.7 s, 0 recoveries, 0 contacts; `recover()` called there puts it 4.3 m ahead of them, node 423 instead of 422), x (the pass of case a with the AI forced into the air for 2 / 6 ticks while its pass path is 1.5 m off the line: the plan stays / ends, the reference at the car moves at most 0.27 / 0.12 m in a tick, bound 0.5; 1.5 / 1.8 m before), y (the AI alone into the braking zone before AL1 1055, a squeeze's cap set by hand: on the straight the lift is throttle 0 / brake 0 and the impulse pedal 51; in the braking zone, 71 ticks with the pedal up to 95, the pedal with the cap is never below the one without it), z (two cars abreast coming towards the AI at 8 m/s from 200 m: the AI stands, 0.0 m/s, when they are 1 m from it; 2.2 m/s before) |

When a physics change moves these on purpose, update the values in the scripts and here.

## Godot scripts

Run as `Godot --headless --path . -s res://verify/<script> [-- args]`. Most of them set `car.start_in_gear = true`: the car starts in D
(or 1st) with the clutch engaged, the state `emu/harness.py` gives the EXE, instead of the game's start in N.

| script | checks |
|---|---|
| `accel.gd` | standing start on flat ground: 0-60 / 0-100 (clock from 0.2 m/s), quarter mile, vmax. Automatic: N, D on the first tick (`--ingear`: start in D). `--car= --manual --rally --raw --ingear --trace=FILE --check` |
| `full_drive.gd` | whole AL1 with a simple driver: progress, jumps, air time, height above road, walls, NaN; logs the sound one-shots it triggers (landings after > 10 air ticks = slot 37: 6 on AL1; wall crashes). `--track= --throttle= --lat= --check` |
| `race_start.gd` | race start (race_start.gd) through RaceEnd.step: countdown, shift keys, lights, race time, start camera; off = drives at once. `--track=` (empty: flat ground) `--check` |
| `horizon.gd` | horizon placement of every track with a horizon picture (row on the horizon, rows per image row, reach above/below), see the table above. `--check` |
| `rubber_band.gd --check` | the AI driver's rubber band (docs/AI_DRIVER.md "Rubber band"), Viper, strength `AiDriver.STRENGTH_DEFAULT` with the default knobs, AL1 60 s and TR1 40 s: a scripted player (the opponent's own run without the rubber band shifted 300 m ahead / behind, or standing 300 m ahead). PASS: factors in the right direction, gap after the run smaller than without the rubber band, no wall ticks / NaN / recovery; standing player: neutral and the run identical (stale reference, 2026-12-07 at strength 0.85 with the knobs of then: AL1 −300 → −179 / +300 → +186 m, TR1 −300 → −225 / +300 → +232 m). In run_all.sh (about 3 s) |
| `car_collision.gd --check` | car-to-car collisions (car_collision.gd, docs/PORT_STATUS.md "Car-to-car collisions"). Two Vipers coasting: a hard off-centre rear hit (12 m/s closing, 1.4 m off) may spin the hit car (> 30°), centred < 5°; side by side pressed together 5 s: in contact, penetration < 0.1 m and not growing, lateral speed p-p < 1 m/s; head-on at 30 m/s each on AL1: both crash; one car 3 m above the other: no contact. Steering drivers on AL1 (the AI and a player-like AiDriver, each run against the same run without collisions): a rear bumps 1 … 3 m/s faster in the corner at node 1192, centred and off-centre: both cars' heading within 10° of the control, slip < 10°, ≤ 3 contact episodes; b side by side, both steering into each other: within 10°, slip < 10°, impulses not growing; c a push on the side of the rear quarter: the AI turns > 30°. Light hits no crash, no NaN; `--trace` prints every tick of the steering runs (2026-12-08: 57°, 0°, 0.034 m, impulse 33.0; a ≤ 5.9°, b ≤ 5.2°, c 177°). In run_all.sh (about 1 s) |
| `race_setup.gd` | main.gd's "Configure Race…" popup (race_setup.gd): opens, Duel creates the opponent with the chosen car and strength and turns the race simulation on (rubber band checkbox on by default), the checkbox off switches the driver's rubber band off and keeps the car, same car + new strength keeps it, Time trial removes it, end_race ("Cancel Race") switches the race simulation off and disables the button. With and without `-- --track=AL1` (both in run_all.sh) |
| `main_topspeed.gd` | main.gd driven like a player: throttle and steering through the input actions (keys), manual shifting with A at the shift rpm (`--auto`: automatic); speed, gear, rpm, pedal every second. `--fixed-fps 60 ... -- --track=CY1 --car=F512TR --secs=85` (CY1: 191.9 mph on the straight before the tunnel, as `accel.gd`); add `--drivelog=<csv>` for the full telemetry |
| `main_race.gd` | main.gd: switching the race simulation on (`set_race`) starts the countdown (lights, start camera, car held, HUD clock = race clock), off ends it. Run with `--fixed-fps 60`, with and without `-- --track=AL1` |
| `race_end.gd` | ends of the open roads (race_end.gd): finish take-over (0x10180), start area (race simulation on); reset to the start past the last node / node 0 (off). `--track= --from= --back= --check` |
| `ai_drive.gd` | the AI driver (ai_driver.gd) on its own: time, top speed, wall / air ticks, recoveries, mean distance from its line, steering reversals. `--track=<T>`, `--car=<CAR>`, `--strength=<k>`, `--laps=<n>`, `--cal` (print the car's calibration), `--trace` (one line per second) |
| `pose.gd` | body pitch / roll against the road under the four wheels over the AL1 drive. `--fp` / `--fr` flip a sign (error must grow) |
| `slope.gd` | steepest down / uphill pitch on AL1 (pitch sign) |
| `wall.gd` | wall hits at three speeds / angles: crash trigger, shake, speed after 3 s |
| `prop_hit.gd` | which AL1 props lie inside the barriers and whether a car placed on them knocks them over |
| `phantom_drive.gd` | phantom collision (TODO.md): laps of TR1-TR4 (or `--track=`) in three lanes, every push logged with its source (wall / prop / roll pull / none); `--unwrap` drives with continuous node headings. `--track= --lat= --laps= --vmax= --quiet` |
| `collision_overlay.gd` | windowed: the converter's track glb + `analysis/<T>_collision.glb` (toolkit/nfsse/collision_glb.py), screenshot from above a segment into `analysis/`. `--track= --seg= --height=` |
| `prop_sprites.gd` | converted glb sprites vs the EXE's sprite axes, and the knocked-over pose (worst values ~0) |
| `terrain_textured.gd` | every terrain strip and fence of every track glb has a textured material (the strips the game does not draw are left out by `track_glb.py`); the strips of `<T>_overlaps.json` exist, are hidden over the far road they cover and shown at their chunk (CL3: 4 visible at node 1455, 12 at 1320). Prints PASS / FAIL |
| `tunnel_light.gd` | tunnel light (TrackModes.tunnel_weights / tunnel_amount, main.gd `_tunnel_light`), see the table above. Windowed with `--shots=<dir> [--a= --b= --cam=]` instead of `--check`: pictures on segment b before and after a drive from a through the arch, and every 4 frames on the way |
| `track_lights.gd -- --track=<T> [--nolights]` | Reloaded-only tunnel lights (`track_lights.gd`, `lights/tunnels_<T>.json`; not in run_all.sh): street lamps only in a dark scene (CL1 / CL1 R without, CL1 T and TR3 with; the loaded track and variant has all or none; a day scene with street lamps only, CL1 / TR2, ends there with PASS); the first painted lamp of every group lies on the track model (distance to the nearest triangle) and, straight above the road, at the roof; car put on every node through the lamp stretch: at most `POOL_SIZE` lights with energy, no NaN, lights on (none with `--nolights`); car shadows from the lights wherever a lit light reaches the shadow threshold at the car (when none does, e.g. a day scene without strong lamps, the reason is printed and no shadow expected); TR6: all off in the mine past node 355, the car's lamp row on at 260 and none at 400. Street lamps (`lights/street_<T>.json`): every lamp on its sprite's lens (glb quad at the group's uv), above the road, clear of the model, arms towards the road; a light of its class at every lamp's node while driving; a knocked-over lamp goes dark and comes back; no lamp within `fade_near()` left without a pool light, lamps ranked within it (`max_near`) ≤ `POOL_SIZE`, the search window reaches `fade_far()` within `AHEAD_MAX`; with `--lightdistance=<k>` the same at another light distance. Fire (TR4): the frame table equals `TR4_anim.json`, the energy follows `prop_anim_frame` and the flicker bound. Barrier tubes (`lights/edge_TR4.json`): every lamp on a tube triangle at the tube's texture row, beside the road, one every 4 nodes. Signs and foundry (`lights/signs_<T>.json`, `foundry_<T>.json`): the sprite lamp checks, frame tables, alternating chevron / flasher groups (one on per frame), the knocked test for a flasher, a chevron and CY1's LED sign; TR7's molten channel lamps 3 m above the 0/03B0 band, one every 8 nodes (the group's `step`). The drive runs at about 250 km/h pace (`NODE_TIME`, `Engine.time_scale` 4). Prints PASS / FAIL (CL1, CY1, CY2, CY3, TR2, TR3, TR4, TR6, TR7) |
| `shadow_contrast.gd [-- --track=<T>]` | Reloaded-only "Shadow contrast" and "Brightness" (`scene_light.gd` `contrast_light`, `scene_brightness`, `scene_contrast`, not in run_all.sh): for the test ground and every `LIGHT_SCENE` track, "Ambient" 0.5 / 1 / 1.5, brightness 0.3 ... 1.5, contrast -1 ... 1 and sun elevation 15 ... 85° the lit level surface L = sun × sin(elevation) + ambient stays within 0.5 % of brightness × the unscaled L (c = 0, brightness 1 exactly unchanged; c < 0: sun >= 0, ambient <= L); then main.gd live at 20 / 50 / 80° with the slider values: environment, mirror environment and the coat's sun glint get the final values. Prints the start values (`--brightness=` / `--shadowcontrast=` apply) and PASS / FAIL (7533 checks) |
| `head_auto.gd` | Reloaded-only headlights Auto (`car_lights.gd` `auto_step` / `auto_update`, docs/LIGHTING.md 1.8; cheap, no track model): a timeline relative to the delays (`CarLights.head_on_delay` / `head_off_delay`, the panel's delay sliders, reset to their defaults `HEAD_AUTO_ON_S` / `HEAD_AUTO_OFF_S` at the start; a tunnel of 0.6 × the on delay: stays off; a longer one: on at the on delay 0.5 s; a short open gap and a short tunnel: stays on; open: off at the off delay 0.5 s), switches within one 30 Hz tick, fades over `HEAD_AUTO_FADE_S`; a start on a tunnel node is on at once. CY2 road (needs tracks/CY2): 100 km/h from node 330 to 380, fully on in tunnel 1 (336-347, 73 m) and tunnel 2 (364-371, 50 m); a teleport to 1230 resets it; 200 km/h through the 24 m underpass 1244-1247 stays off. CL3 road (needs tracks/CL3): 100 km/h from node 400 to 680 through the forest roof (mode 8, 428-635): off before, fully on 440-635, off from 650. Prints PASS / FAIL, exits 1 on a FAIL |
| `prop_anim.gd` | animated props of every track with `<T>_anim.json` (main.gd `_collect_prop_anim`), see the table above. `--check` |
| `main_props.gd` | main.gd draws a knocked prop flat and stands it up after a reset. Needs `-- --track=AL1` |
| `tunnel_fade.gd` | Reloaded-only tunnel sound fade (wind channel and TR6 slot 80), off vs on, see the table above. `--track= --speed= --fade= --check` |
| `sound_smoke.gd` | CarSound loads the Viper banks, a prop hit plays slot 33 on channel 4 |
| `shoulder.gd` | AL1 node 208, road vs shoulder, 100 / 180 km/h, throttle off / full (EXE: `emu/shoulder.py`) |
| `shoulder_drive.gd` | driving from the road onto the shoulder (EXE: `emu/shoulder.py --drive`) |
| `camera_jitter.gd` | chase camera between ticks (main.gd `chase_pose`, called directly; in run_all.sh): AL1 drive drawn at 144 fps (`--fps=`), view pitch mean \|2nd difference\| < 0.01°/frame (now 0.0024, the old tick values 0.064), look back 0 / pan 0 = the game formula, look back fully on rigid in the car frame (2.8 m ± 1 cm above the car, same angle; also at the steepest up / downhill nodes). `--check` |
| `crash_camera.gd` | crash camera logic (crash_camera.gd) without a scene, see the table above. `--check`; `--in= --out=` for `emu/crash_cam.py` |
| `camera_log.gd` | cockpit camera lean / shake (main.gd formula, copied) over 2 minutes of AL1, statistics per situation |
| `camera_landing.gd` | cockpit camera offsets around the big AL1 jump landing |
| `gearbox.gd` | NFSSE Reloaded side of `emu/gearbox.py` (`--in= --out=`) |
| `nitro.gd` | NFSSE Reloaded side of `emu/nitro.py` (`--in= --out=`) |
| `aids.gd` | NFSSE Reloaded side of `emu/aids.py` (`--in= --out=`) |
| `crash.gd` | NFSSE Reloaded side of `emu/crash.py` (`--in= --out=`, several runs per call) |
| `scen.gd`, `trk_replay.gd`, `steer_keys.gd`, `sound_cmp.gd`, `lean.gd` | NFSSE Reloaded side of the `emu/` comparisons (`--in= --out=`) |

## EXE comparisons (`emu/`)

Run from `verify/emu` with the venv's python. The Python side drives the EXE; the scripts start Godot
for the NFSSE Reloaded side themselves. They print the largest differences; judging them is up to the reader.
Sign conventions: NFSSE Reloaded's steering angle and yaw are mirrored (positive = left), the game's +0x60 lateral
speed is positive = left like NFSSE Reloaded's `v_lat`.

| script | compares |
|---|---|
| `harness.py` | base: `Sim` runs the car tick 0x408e0 on a flat fake track; alone it prints the EXE's full-throttle run |
| `scen.py [name] [-rA:B]` | 12 flat scenarios (auto / manual / launch / brake / coast / part throttle / steer / rally) tick by tick |
| `trk.py` | base: `TSim` on a real TRI track with segment update 0x4f534 and vertical 0x38808 |
| `drive.py [ticks]` | EXE drives AL1 with a simple controller (log only) |
| `cmp_trk.py [ticks] [track] [car] [seg] [closed]` | default AL1 / Viper: NFSSE Reloaded replays the EXE's steering / throttle (open loop; diverges after ~350 ticks once a small heading difference puts it into a wall); `closed`: both run drive.py's driver. `2400 CY1 F512TR 18 closed`: both reach 192 mph (the limiter) on the straight 800 ... 1040 before CY1's tunnel |
| `jumps.py [ticks]`, `jumps.py --cases` | AL1 jumps, both sides with the controller on their own state (closed loop): whole road, or short runs in front of the big jumps |
| `drive_keys.py [kmh] [--named]` | keyboard input 0x483e4 every tick: tap / hold at 50..200 km/h, standing start, braking; slide amounts, axle flags, skid marks |
| `gearbox.py [case]` | N start, shift keys and the pedal input 0x48990 every tick: automatic N -> D (also from revs), R and back, D -> N -> D; manual up / down shifts, N, R |
| `nitro.py [case] [-v]` | nitro block 0x3ed8e: NITRO cheat (N + Shift at a standstill, at speed, during the lockout, with the clutch open, manual gearbox) and the B + R + W flag [0x4ccac]; boost ticks, v, rpm, v_engine, rear slide amount |
| `aids.py [case ...] [-v]` | ABS (+0x492 / +0x4b6), traction control (+0x48e / +0x4b2) and the handbrake +0x3f5 (control word bit 0x8000; rally: brake 250; the rpm clamp sets the same field), aids active every 4th tick (0x409e5); 14 cases: braking with / without ABS, keys and analog, TC launches, handbrake turns, overrev; v, v_lat, yaw, rpm, slide amounts, flags, active ticks |
| `crash.py [case ...] [-v]` | crash mode (car mode 4): 14 wall hits on AL1 (sides, speeds, a tunnel); trigger and kick, body over the first 10 ticks started from Reloaded's own trigger and from the EXE's body, and how the crash ends (drive on / put back, ticks, place); the impact sounds `0x52e40` (tick, type, impulse) of the first 15 crash ticks |
| `crash_cam.py` | crash camera: the attitude check `0x14de8` (heading vs node orientation ±0x1e0000, \|pitch\|, \|roll\| <= 0x240000) for 24 attitudes on AL1 nodes against `CrashCamera.attitude_ok`; prints PASS / FAIL (now 24/24) |
| `steer_input.py` | 0x483e4 / 0x4853c against a Python copy of NFSSE Reloaded's steering input formulas (20000 random states; no Godot). Keys: Reloaded's `_steer_keys`; joystick: the game's rate limit only (Reloaded's analog steering is direct, not compared) |
| `lean.py` | body lean +0x365 / +0x369 (cockpit camera input) |
| `sound.py [name] [-vA:B]` | sound pass 0x53338 + 0x7fcbc with a mixer-channel model vs CarSound: one-shots, channels, vol / pitch / pan. `oneshots`: wall / prop / landing / crash-mode one-shots with random camera positions (0x7fb58, 0x52d2c, 0x52c38): slot, vol, pan. `landing` (`landing-full`: the whole AL1 drive): ticks and vertical speed of the landing sound 0x52ea8 on the AL1 jumps. `ambient`: track-section sounds of 0x53338 on track numbers 5 (TR6), 7 (TR7, COLLSWMT) and 2: node modes through the real 0x4008c, speed, surface, view, front slide and rand() values per tick; one-shots (slots 33 / 80), rand() calls, every channel |
| `shoulder.py [--drive / --free]` | shoulder / gravel on AL1 (pair of `shoulder.gd` / `shoulder_drive.gd`) |
| `start_lights.py` | race start: start lights 0x2dbbc by clock (shapes, positions, cue calls; the cue 0x5257c is an empty `ret`), shift keys 0x48714 around clock 300, clock format 0x2d3ac; PASS / FAIL against race_start.gd's values (no Godot) |
| `prop_anim.py` | animated props: the texture choice 0x595f6 of the prop drawer 0x59490 for every bitmap description of every TRI (clock 0 ... 600, LOD 0 / 2) against (clock // delay) % frames, the rule main.gd uses; PASS / FAIL (no Godot) |
| `start.py`, `start_manual.py` | game-like standing starts in the EXE (N -> D at full revs; manual shift points) |
| `cmp_accel.py FILE` | EXE full-throttle run vs `accel.gd --raw --trace=FILE` |
| `cmp_top.py [car] [ticks] [pedal]` | top end on flat ground, EXE vs `accel.gd --raw --ingear --ticks= --throttle=`: speed every 10 s, time to 160 ... 192 mph (F512TR: equal within 0.02 mph, 192 mph after 55.6 s on both) |
| `grip.py [car] [kmh:steer:throttle ...]` | steady-state cornering on flat ground, fixed steering angle for 4 s (`steer_keys.gd` with a fourth row value): v, v_lat, yaw rate, lateral acceleration on both sides |
| `heading_pull.py` | heading pull of a rolled car 0x41565 against its formula (no Godot) |
| `heading_wrap.py` | the same pull on nodes whose orientation wraps (±180°, 0/360°) on TR1-TR4 / AL1: the EXE never sees a full-turn step (no Godot) |
| `vy_formula.py` | the EXE's vertical speed on the ground against the slope formula (no Godot) |

State of 2026-12-03 (a06d820), for orientation: `scen.py` agrees within ~0.1 m/s except around one-tick shift timing
differences (manual, launch_m, steer, rally); `jumps.py --cases` matches air ticks within 1; `drive_keys.py`
differs only in the axle flags of tick 1; `sound.py`: channels agree except single ticks where the float physics
is a tick early or late, `oneshots` identical in all 400 cases, `landing` the same landings (closed loop: a tick or
a few apart), `ambient` identical on every tick of the three tracks; `crash.py`: impact sounds identical until the runs part.
