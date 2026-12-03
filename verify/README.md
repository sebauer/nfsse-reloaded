# Sandbox verification

Headless checks of the physics sandbox (Godot `SceneTree` scripts in this folder) and comparisons against the
original game code (`emu/`: the EXE's routines run in Unicorn on a car struct). Nothing here contains game
data; everything reads the local exports (`sandbox/cars`, `sandbox/tracks`) and the game folder.

## Requirements

- Godot 4.5 (`GODOT`, default `/Applications/Godot.app/Contents/MacOS/Godot`).
- `sandbox/cars/*.json` and `sandbox/tracks/AL1/` exported (see `sandbox/README.md`); `sandbox/cars/sounds/`
  for the sound scripts. In a worktree, symlink them from the main checkout.
- A fresh checkout has no `sandbox/.godot` class cache yet: run `Godot --headless --path sandbox --import` once
  (`run_all.sh` does it), otherwise `CarModel` / `TrackRoad` are unknown.
- For `emu/`: the game folder with `NFS.EXE` (the tested 86f8 EXE) and `SIMDATA/MISC/AL1.TRI`, given by
  `NFSSE_GAME` (default `/Volumes/mac data/dosbox/NFSSE`, read only), and a venv:

      python3 -m venv sandbox/verify/emu/out/venv
      sandbox/verify/emu/out/venv/bin/pip install -r sandbox/verify/emu/requirements.txt

  `emu/out/` (not committed) also takes the exchange files and traces; `NFSSE_VERIFY_OUT` moves them.
  `nfsse/le.py` caches the EXE's fixups in `nfsse/fix.pkl` (ignored); delete it after switching the EXE.

## Standard regression

    sh sandbox/verify/run_all.sh          # Godot checks; plus EXE comparisons if the venv and NFS.EXE exist

Exits 1 on a FAIL. Reference values (2026-12-03, physics-sandbox a06d820):

| check | expected |
|---|---|
| `accel.gd --check` | Viper, automatic: 0-60 mph 4.93 s, 0-100 mph 10.80 s, 1/4 mi 13.37 s @ 113.8 mph |
| `full_drive.gd --check` | AL1: segment 2077/2079, 9 jumps, max air 42 ticks, no NaN, never below the road (also printed: 227.9 s, wall ticks 63) |
| `pose.gd --check` | wheel contact vs road: rms <= 0.03 m, deepest >= -0.40 m, highest <= 0.40 m (now 0.024 / -0.300 / 0.359) |

When a physics change moves these on purpose, update the values in the scripts and here.

## Godot scripts

Run as `Godot --headless --path sandbox -s res://verify/<script> [-- args]`.

| script | checks |
|---|---|
| `accel.gd` | standing start on flat ground: 0-60 / 0-100, quarter mile, vmax. `--car= --manual --rally --raw --trace=FILE --check` |
| `full_drive.gd` | whole AL1 with a simple driver: progress, jumps, air time, height above road, walls, NaN. `--track= --throttle= --lat= --check` |
| `pose.gd` | body pitch / roll against the road under the four wheels over the AL1 drive. `--fp` / `--fr` flip a sign (error must grow) |
| `slope.gd` | steepest down / uphill pitch on AL1 (pitch sign) |
| `wall.gd` | wall hits at three speeds / angles: crash trigger, shake, speed after 3 s |
| `prop_hit.gd` | which AL1 props lie inside the barriers and whether a car placed on them knocks them over |
| `prop_sprites.gd` | converted glb sprites vs the EXE's sprite axes, and the knocked-over pose (worst values ~0) |
| `main_props.gd` | main.gd draws a knocked prop flat and stands it up after a reset. Needs `-- --track=AL1` |
| `sound_smoke.gd` | CarSound loads the Viper banks, a prop hit plays slot 33 on channel 4 |
| `shoulder.gd` | AL1 node 208, road vs shoulder, 100 / 180 km/h, throttle off / full (EXE: `emu/shoulder.py`) |
| `shoulder_drive.gd` | driving from the road onto the shoulder (EXE: `emu/shoulder.py --drive`) |
| `camera_log.gd` | cockpit camera lean / shake (main.gd formula, copied) over 2 minutes of AL1, statistics per situation |
| `camera_landing.gd` | cockpit camera offsets around the big AL1 jump landing |
| `scen.gd`, `trk_replay.gd`, `steer_keys.gd`, `sound_cmp.gd`, `lean.gd` | sandbox side of the `emu/` comparisons (`--in= --out=`) |

## EXE comparisons (`emu/`)

Run from `sandbox/verify/emu` with the venv's python. The Python side drives the EXE; the scripts start Godot
for the sandbox side themselves. They print the largest differences; judging them is up to the reader.
Sign conventions: the sandbox's steering angle and yaw are mirrored (positive = left), the game's +0x60 lateral
speed is positive = left like the sandbox's `v_lat`.

| script | compares |
|---|---|
| `harness.py` | base: `Sim` runs the car tick 0x408e0 on a flat fake track; alone it prints the EXE's full-throttle run |
| `scen.py [name] [-rA:B]` | 12 flat scenarios (auto / manual / launch / brake / coast / part throttle / steer / rally) tick by tick |
| `trk.py` | base: `TSim` on a real TRI track with segment update 0x4f534 and vertical 0x38808 |
| `drive.py [ticks]` | EXE drives AL1 with a simple controller (log only) |
| `cmp_trk.py [ticks]` | AL1: sandbox replays the EXE's steering / throttle (open loop; diverges after ~350 ticks once a small heading difference puts it into a wall) |
| `jumps.py [ticks]`, `jumps.py --cases` | AL1 jumps, both sides with the controller on their own state (closed loop): whole road, or short runs in front of the big jumps |
| `drive_keys.py [kmh] [--named]` | keyboard input 0x483e4 every tick: tap / hold at 50..200 km/h, standing start, braking; slide amounts, axle flags, skid marks |
| `steer_input.py` | 0x483e4 / 0x4853c against a Python copy of the sandbox's steering input formulas (20000 random states; no Godot) |
| `lean.py` | body lean +0x365 / +0x369 (cockpit camera input) |
| `sound.py [name] [-vA:B]` | sound pass 0x53338 + 0x7fcbc with a mixer-channel model vs CarSound: one-shots, channels, vol / pitch / pan |
| `shoulder.py [--drive / --free]` | shoulder / gravel on AL1 (pair of `shoulder.gd` / `shoulder_drive.gd`) |
| `start.py`, `start_manual.py` | game-like standing starts in the EXE (N -> D at full revs; manual shift points) |
| `cmp_accel.py FILE` | EXE full-throttle run vs `accel.gd --raw --trace=FILE` |
| `heading_pull.py` | heading pull of a rolled car 0x41565 against its formula (no Godot) |
| `vy_formula.py` | the EXE's vertical speed on the ground against the slope formula (no Godot) |

State of 2026-12-03 (a06d820), for orientation: `scen.py` agrees within ~0.1 m/s except around one-tick shift timing
differences (manual, launch_m, steer, rally); `jumps.py --cases` matches air ticks within 1; `drive_keys.py`
differs only in the axle flags of tick 1; `sound.py` shows the skid squeal pan (channel 4) mirrored around 64
(CarSound `SKID_PAN_SIGN`).
