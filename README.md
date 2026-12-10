# NFSSE Reloaded

A refresh of *The Need for Speed: Special Edition* (1996) in Godot 4.7. It drives the game's own tracks and cars with a
float port of the original car physics, and draws them with modern lighting, shadows and car materials.

<p>
  <img src="docs/img/cl3-evening.jpg" alt="CL3, evening variant: RX-7 on the cliff road into the low sun, chase view" width="49%">
  <img src="docs/img/al2-day.jpg" alt="AL2 by day: Supra at the lake, chase view" width="49%">
</p>
<p>
  <img src="docs/img/tr4-barrels.jpg" alt="TR4: burning barrels and lit barrier tubes" width="49%">
  <img src="docs/img/tr4-tunnel.jpg" alt="TR4: neon tunnel with bloom" width="49%">
</p>

> **Prototype.** This is a work in progress and a sibling of the [Enhanced patch](https://github.com/sebauer/nfsse-enhanced).
> No game data is included: you need your own copy of the game (see [Setup](#setup)).

## What it is

- **The game's driving, re-implemented.** The car physics (tyre grip curves, friction circle, weight transfer, engine,
  gearbox, ABS, traction control, handbrake, nitro, steering input) are ported in a way that makes Reloaded feel as
  authentic as the original, while still adding a slightly more modern feel.
- **The game's tracks and cars.** All open roads and circuits load from your own game files, including road data,
  walls, shoulders, jumps, roadside props, animated props, tunnels and the horizon pictures.
- **A test bench.** Live sliders for every PBS value of a car, with export back to a PBS file, to tune and modernise driving.
- **The reverse-engineering behind it** lives in [nfsse-toolkit](https://github.com/sebauer/nfsse-toolkit) (docs and Python tools).

## Current state

| Area | State |
|---|---|
| Car physics | Ported from the original |
| Tracks | All open roads and circuits drive; road, walls, props and horizon follow the game |
| Cars | 9 cars with 3D models, cockpit dashboards, engine and tyre sound |
| Race logic | Start countdown, start camera, ends of the open roads (optional "race simulation") |
| Views and HUD | The game's four views and its crash camera, race HUD, rear-view mirror |
| Opponents | Stage 1: one AI opponent (`--opponent=<CAR>`) drives with the same physics, through the driver inputs only ([docs/AI_DRIVER.md](docs/AI_DRIVER.md)) |
| Missing | More opponents, traffic, police, pause, results and other race modes (a minimal "Configure Race…" popup exists) |

## Improvements over the original

- **Lighting and shadows:** a sun with soft shadows (the original draws everything unlit), tuned so that textures
  keep their own colours; shadows for roadside props and the car; an ambient light per track with a live
  "Ambient" slider (`--ambient=<k>`), a "Brightness" slider (`--brightness=<k>`: sun and ambient together) and a
  "Shadow contrast" slider (`--shadowcontrast=<c>`, -1 ... 1: darker or weaker shadows, sunlit ground as bright as
  before) and a "Low-sun shadow" floor (`--shadowmin=<d>`: low evening suns still cast visible shadows).
- **Lit, glossy cars:** paint with clear coat, glass, chrome and rubber as separate materials, reflections of the
  track's sky and scenery, a tunnel look, and every track light (tunnel and street lamps, fires, neon) mirrored in paint and glass.
- **Tunnel lights and street lamps:** real lights at the lamps the original paints into its tunnel textures (CY1,
  CY2, CY3, TR3, TR4, TR6), in each tunnel's own colour, and under every street lamp sprite (CL1, CY1-3, TR2, TR3,
  TR4, TR7; subtle by day, strong at night), in TR4's burning oil barrels (flickering with the flames), along TR4's
  barrier light tubes, in its blinking barrier flashers, neon signs (colour per frame) and magenta obelisks;
  tunnels without painted lamps stay dark (switch "Track lights", `--nolights`).
- **Glowing painted lights:** the lamps and light strips the original paints into its track textures (TR4's
  barrier light tubes and obelisks, the tunnel lamps) and TR4's neon and flasher sprites glow; the car's paint and
  glass reflect the painted ones ("Light glow" slider, `--glow=<k>`).
- **Car model details:** real 3D tyres that roll and steer, wheel arches, a visual suspension (pitch, roll, heave
  and landing rebound).
- **Cameras and screen:** free orbit of the chase camera, any window size with the HUD spread over the width,
  adjustable HUD scale.
- **More precise steering:** a bug in the original's steering at high speed is fixed, and analog input (gamepad
  stick and triggers) acts directly, without the original's ramps (the keyboard keeps them).
- **Sound:** the original's sound logic (which sample plays when, how loud, at which pitch) on a modern output:
  every car in 3D with distance, direction and Doppler (your own car too, also in the cockpit), a tunnel reverb,
  a mixer with sliders per group (engines, tyres, effects, ambient, road noise; yours and the opponents' apart) and smoother
  transitions than the original (e.g. when entering and leaving tunnels).

Details on what is original behaviour and what is added: [docs/GRAPHICS.md](docs/GRAPHICS.md),
[docs/PORT_STATUS.md](docs/PORT_STATUS.md); all lighting knobs: [docs/LIGHTING.md](docs/LIGHTING.md); the sound and its knobs:
[docs/SOUND.md](docs/SOUND.md).

## Known issues

The full list is [TODO.md](TODO.md). The most visible ones:

- No opponents, traffic or police, no car-to-car collisions.
- Lights (Reloaded's own, the game has none) are first values, not tuned in the game yet: the player car's
  headlights come on in dark scenes and, with Auto, in tunnels; street lamps burn only in the dark scenes (TR3, TR4,
  TR7, the T variants); tunnels without painted lamps (AL1, AL3, CL2, TR7, ...) are lit only by the headlights.
- Some track glitches: vertical jitter over hill crests.
- Double shadows at tunnel portals, depending on the sun's position: the game paints the roof's shadow into the
  textures, and Reloaded's real sun shadow falls beside it (e.g. CY1). Removed under bridges and arches (CY1, CY2,
  TR1, TR5); long tunnels keep their painted textures (toolkit `nfsse/painted_shadows.json`, docs/LIGHTING.md 1.1.1).
- No particle effects (dust, tyre smoke, sparks); the engine sound of the bonus car TRAFC is off.
- Developed on macOS (Apple silicon), also runs on Windows 11; Godot 4.7.
- Retina Macs render at the logical window size (hi-DPI off, scaled up by macOS, slightly soft); on a slow GPU
  lower "Render scale" in the game panel (`--renderscale=<f>`). Details: [docs/SETUP.md](docs/SETUP.md).

## Setup

You need Godot 4.7, Python 3.9+ (numpy, Pillow), your NFS SE install and the CD (or its ISO). Nothing else: the
track models are made by the toolkit's own exporter (`toolkit/nfsse/track_glb.py`), whose naming and geometry rules
were learned from AndyGura's converter ([tailslab](https://github.com/AndyGura/tailslab), Apache 2.0, formerly
nfs-resources-converter).

```
git clone --recurse-submodules https://github.com/sebauer/nfsse-reloaded.git
cd nfsse-reloaded
pip install -r toolkit/requirements.txt

python3 build_assets.py --game <game folder> --cd <NFSSE.iso or CD folder>
```

On Windows use `py` (or `python`) instead of `python3`, `` ` `` (PowerShell) or `^` (cmd) instead of `\` at the
line ends, and quote paths with spaces (e.g. `--game "C:\Games\NFS SE"`).

`build_assets.py` exports the data it needs from your own install into the git-ignored `cars/` and `tracks/`. To
rebuild only the track models: `--only glb --force`. Then open the folder in
Godot 4.7 and run it (F5).

To start it from the command line instead, import the project first, and again after `build_assets.py` added
files (the import cache `.godot/` is not in
the repository; without it every `class_name` is unknown and `main.gd` fails with parse errors):

```
godot --headless --path . --import
godot --path .
```

`godot` stands for your Godot 4.7 executable (Windows: the `..._console.exe` shows the log).

Controls in short: arrows to drive, `A` / `Z` to shift, `C` for the next view, `B` (held) to look back, `R` to reset, `F1` game
settings, `F2` physics sliders, `F3` debug overlay, `F4` debug track map, `M` the game's map, `W` the drive log on / off, `Q` a marker in the drive log. `-- --track=AL1 --opponent=CZR1` adds one AI opponent beside you
on the grid (names as `--car`; with `--race` it waits for the green light); or use "Configure Race…" in the `F1` panel (Time trial
or Duel, track, cars, opponent strength; "Cancel Race" beside it ends the race). Everything else in the `F1` panel sits
in collapsible sections (folded at startup), the opponent's strength and rubber band live in "Opponent / rubber band". Full list of controls, options and command line:
[docs/SETUP.md](docs/SETUP.md); every exported asset: [ASSETS.md](ASSETS.md).

Drive log (telemetry): `W`, the checkbox "Drive log" in the physics panel (`F2`) or `--drivelog[=<path>]` (one and
the same switch) arm it; armed, it records every race (race simulation on a track: time trial or duel) into its own
CSV file, one line per physics tick (speed, gear, rpm, pedals, inputs, steering, gearbox state, drive force,
resistance, slope), from the race start (countdown included, also when armed during the countdown) to the race's end
(finish, `R`, "Cancel Race", a new track or car) or `W`. `R` starts the next file. Armed after the green light it
waits for the next race start; free driving records nothing. Files: `--drivelog=<path>` first that path, then
`<name>_2.csv`, `_3` ...; without a path `user://drivelog_<car>_<track>_<time>.csv` (macOS:
`~/Library/Application Support/Godot/app_userdata/NFSSE Reloaded/`). The F3 overlay shows a red "● REC" line with the
file's full path while recording, "Drive log armed" while waiting. With an opponent it also logs the AI (state, plan and why,
the player against it, events, its planned path); `Q` sets a marker; `verify/replay_log.gd` replays the race from the
log headless (docs/AI_DRIVER.md "Drive log").

## Documentation

| | |
|---|---|
| [docs/SETUP.md](docs/SETUP.md) | Setup, controls, command line, PBS export |
| [docs/PORT_STATUS.md](docs/PORT_STATUS.md) | What is ported from the game: physics, race logic, sound, steering, tracks, cockpit, HUD |
| [docs/GRAPHICS.md](docs/GRAPHICS.md) | Light and shadows, cameras, car model, materials |
| [docs/LIGHTING.md](docs/LIGHTING.md) | Lighting tuning guide: every light knob, where it lives, how to change and check it |
| [docs/SOUND.md](docs/SOUND.md) | Sound: the game's logic vs Reloaded's output stage, buses and sliders, voices, every sound knob |
| [docs/AI_DRIVER.md](docs/AI_DRIVER.md) | The AI driver (stage 1): calibration, line, speed profile, control, recovery |
| [TODO.md](TODO.md) | Open points |
| [toolkit/docs/EXE.md](https://github.com/sebauer/nfsse-toolkit/blob/main/docs/EXE.md), [FORMATS.md](https://github.com/sebauer/nfsse-toolkit/blob/main/docs/FORMATS.md) | Reverse-engineering notes and file formats |
| [verify/](verify/) | Checks against the EXE and regression scripts (`sh verify/run_all.sh`) |

## Licence

- Code: [PolyForm Noncommercial License 1.0.0](LICENSE) (free for any noncommercial purpose).
- The project's own non-code assets (art, models, sounds made for this project): Creative Commons
  Attribution-NonCommercial-ShareAlike 4.0 International (CC BY-NC-SA 4.0), see [LICENSE-assets](LICENSE-assets).
- `fonts/CopperplateCC-Bold.otf` (the HUD's text; `fonts/CopperplateHud.ttf` is derived from it) is a third-party font under the SIL Open Font License 1.1, not under
  the project's licences: see [fonts/CopperplateCC-OFL.txt](fonts/CopperplateCC-OFL.txt).
- `toolkit/` is a separate repository with its own licences (MIT for code, CC BY 4.0 for the docs).
- Game data from Electronic Arts (car specs, tracks, textures, sounds, models, cockpits) is never included: bring
  your own game files and export them as described under "Setup". The exports (`cars/`, `tracks/`) are ignored by
  git; do not commit them. *The Need for
  Speed* is a trademark of Electronic Arts; this project is not affiliated with or endorsed by Electronic Arts.

Contributions: see [CONTRIBUTING.md](CONTRIBUTING.md).
