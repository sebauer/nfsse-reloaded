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
  gearbox, ABS, traction control, handbrake, steering input) are ported to Godot physics in a way that makes Reloaded feel as
  authentic as the original, while still adding a more modern feel.
- **The game's tracks and cars.** All open roads and circuits load from your own game files, including road data,
  walls, shoulders, jumps, roadside props, animated props, tunnels and the horizon pictures.
- **A test bench.** Live sliders for every PBS value of a car, with export back to a PBS file, to tune and modernise driving.
- **The reverse-engineering behind it** lives in [nfsse-toolkit](https://github.com/sebauer/nfsse-toolkit) (docs and Python tools).

## Improvements over the original

- **Improved track appearance:** actual trackside lighting effects (street lamps, tunnel lights, burning oil barrels, neon lights, etc.) matching ambient lighting, fog, etc. to push for a much more atmospheric vibe and ambiance.
- **Fog and haze:** distance haze that blends the scenery into each track's horizon picture, changing along the track: on TR3 the forest and the village down in the valley lie in thick mist, the forest a little darker, with the street lamps glowing in bells of volumetric fog, while the view clears on the heights; on AL2 / AL22 a light mist lies over the mountain lake; a light sea mist hangs over CL1's promenade; on CL3 sea mist lies on the coast, and the lighthouse comes out of it, sweeping two rotating beams through the haze that flash as they pass the driver; inside the mist the painted horizon fades into it too.
- **Modern image quality:** a film-like tone curve with richer colors and contrast, anti-aliased edges, soft contact shading under the cars and in corners, a short glare when driving out of a tunnel, a subtle color grade on some tracks, faint reflections on the road, and a soft glare when looking into the sun.
- **Sea to the horizon:** the coast tracks' painted sea is now moving water with foam and sky reflections that stretches to the horizon; the mountain lake on AL2 is real water too.
- **Realistic shadows:** scenery around the track throws shadows, car shadows are realistically drawn based on all lighting sources.
- **Car headlights:** cars now have actual headlights, which are always on on darker tracks or while driving in the evening or morning. Additionally, the headlights are light-sensing and turn on automatically when driving through tunnels. Oncoming headlights glare at you, even from cars far down the road, and in fog the beams become visible as soft shafts of light. The beams light up tunnels and covered roads more brightly, and cars in front are lit without glaring white.
- **Particle effects:** tire smoke, plus dust and small stones kicked up on gravel shoulders and a fine spray of snow crumbs on snow.
- **Cockpit lighting effects:** the car dashboard is no longer statically lit but reacts to the environment light.
- **Reflective car paint:** material maps for each car differentiate between paint, trim and windows with different reflective properties, to show authentic reflections and lighting effects on the cars. The paint has metallic flakes under a clear coat that mirrors the surroundings and the sun.
- **Car model details:** actual 3D tires that roll and steer, including a visual suspension (pitch, roll, heave
  and landing rebound).
- **Modern skid marks:** continuous tire marks that follow the road over crests and dips, darker and wider the harder the tires slide, softly edged with a rubber texture. On gravel shoulders they leave lighter brown ruts, in the snow of AL3 pressed tracks; wheels rolling there leave fainter tracks too and carry dirt or slush a few meters back onto the road.
- **Natively rendered, adjustable HUD:** instead of static graphics, the new HUD is rendered natively for a much smoother track map, sharper font, widescreen compatibility and an overall better and more modern look.
- **More precise steering:** higher-resolution steering input instead of just a couple of steering steps, with full gamepad support (analog stick and triggers, buttons for shifting, camera, look behind and horn; adjustable rumble for hits, landings, crashes, gear shifts, tire slip, gravel and the rev limiter). Throttle and brake can be pressed at the same time (left-foot braking, burnouts).
- **Sound:** the original's sound logic on an actual 3D-calculated sound environment for every car, with distance, wide stereo, Doppler and tunnel reverb, and a mixer with sliders per group (engines, tyres, effects, ambient, road noise; yours and the opponents' apart). Cars behind you sound duller than cars ahead. Opponent cars now play actual engine, tyre and wind sounds matching their RPM instead of the previous static sample. The cockpit view sounds like a closed cabin: the world outside is muffled and your own car is heard through its body.
- **Modern racing AI:** modern AI to allow for more competitive racing against the opponents; in a single race all seven opponents read each other's plans, pass, follow and hold their line against each other as well as against you.
- **Modernized physics:** modernized physics based on Godot's physics engine. While keeping the overall feel of NFSSE, the modern physics allow for more realistic behavior in car-to-car contacts and close racing.
- **Look behind:** players can now look behind in cockpit and follow cam.
- **Inspection camera:** a free camera that pauses the game and flies around the car up close.
- **Reimagined tracks (experimental):** an optional switch adds photographed surface detail to the road and terrain, crisp road lines, a real sky and sea, grass on the verges, 3D trees, a forest in place of the painted tree walls, street lamps, guard rails and road signs, and land that goes on beyond the track to hazy hills on the horizon. So far only on CL1.

Details on what is original behaviour and what is added: [docs/GRAPHICS.md](docs/GRAPHICS.md),
[docs/PORT_STATUS.md](docs/PORT_STATUS.md); all lighting knobs: [docs/LIGHTING.md](docs/LIGHTING.md); the sound and its knobs:
[docs/SOUND.md](docs/SOUND.md).

## Current state

| Area | State |
|---|---|
| Car physics | modernized and ported to Godot, might need minimal fine tuning here and there |
| Tracks | All tracks and variants imported and enhanced (see "Improvements" above). Adjustments to track geometry or other visibility reducing "tricks" are required due to the much higher visibility in Reloaded vs NFSSE classic. |
| Cars | All cars completely ported, smaller adjustments to material maps still required (hand editor: `tools/material_editor.tscn`). |
| Race logic | Time attack, duel and single race (the full field of 8 on the game's staggered grid) implemented with race countdown, start/finish, laps on the circuits, race positions and a results table after the finish. |
| Views and HUD | All four views, crash camera and HUD are ported. HUD information and HUD modes (F8) still incomplete until all race modes are implemented. |
| Opponents | Up to seven AI opponents (duel: one; single race: the other seven cars) with fully rewritten, modern AI implemented. ([docs/AI_DRIVER.md](docs/AI_DRIVER.md)) |
| Controls | Keyboard and controller support (currently only tested with gamepads) including adjustable rumble (hits, landings, crashes, shifts, tire slip, gravel); no force feedback yet |
| Missing | Traffic, police, menu screens (results and records screens included) and the tournament (a minimal "Configure Race…" popup exists) |

## Known issues

The full list is in [TODO.md](TODO.md).

## Further goals

- Improved / upscaled car models, interior and textures
- Wheel support including force feedback effects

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

`build_assets.py` exports the data it needs from your own install into the git-ignored `gamedata/cars/` and `gamedata/tracks/`. To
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

### Project layout

| folder | contents |
|---|---|
| `src/` | the game: `main.tscn`, `main.gd`, `paths.gd` (where the data lies) and the scripts by topic (`car/`, `ai/`, `race/`, `track/`, `reimagined/`, `audio/`, `fx/`, `ui/`, `debug/`) |
| `data/` | our own tables: `lights/`, `materials/`, `reimagined/` |
| `assets/` | fonts, effect shaders and textures, the models and textures of Reimagined |
| `gamedata/` | everything exported from your game disc: `cars/`, `tracks/`, `analysis/`, `build_manifest.json` (ignored by git) |
| `tools/`, `verify/`, `docs/` | editors and bake scripts, checks, documentation |
| `toolkit/` | submodule nfsse-toolkit: exporters and file format docs |

Existing clone from before this layout: move the exports into `gamedata/` and import again. Delete the track textures
Godot extracted and its import cache first (both are made again; importing the moved textures can lose their mipmaps).
In a POSIX shell (Windows: Git Bash):

```
mkdir gamedata && mv cars tracks build_manifest.json gamedata/
for f in $(grep -l generator_parameters gamedata/tracks/*/*.png.import); do rm "$f" "${f%.import}"; done
rm -r .godot
godot --headless --path . --import
```

Controls in short: arrows to drive, `A` / `Z` to shift, `C` for the next view, `B` (held) to look back, `R` to reset, `F1` game
settings, `F2` physics sliders, `F3` debug overlay, `F4` debug track map, `M` the game's map, `P` pause (pad: Start), `W` the drive log on / off, `Q` a marker in the drive log, `I` a free inspection camera. `-- --track=AL1 --opponent=CZR1` adds one AI opponent beside you
on the grid (names as `--car`; with `--race` it waits for the green light), `--field` the full field of a single race (the
seven other cars, you start last); or use "Configure Race…" in the `F1` panel (Time trial, Duel or Single race, track,
cars, opponent strength; "Cancel Race" beside it ends the race). Everything else in the `F1` panel sits
in tabs (Driving, Camera, Sound, HUD & Debug, Graphics, Lighting, Post FX, Car, Reimagined) with collapsible groups; the
opponent's strength is under Driving → "Opponents", the rubber band's knobs under Driving → "Advanced: rubber band". Full list of controls, options and command line:
[docs/SETUP.md](docs/SETUP.md); every exported asset: [ASSETS.md](ASSETS.md).

Material map editor (a tool for `data/materials/<CAR>.json`, which texel of a car is paint, glass, trim, chrome, rubber or
light): `godot --path . res://tools/material_editor.tscn -- --car=DVIPER`, see docs/GRAPHICS.md "Car materials".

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
- `assets/fonts/CopperplateCC-Bold.otf` (the HUD's text; `assets/fonts/CopperplateHud.ttf` is derived from it) is a third-party font under the SIL Open Font License 1.1, not under
  the project's licences: see [assets/fonts/CopperplateCC-OFL.txt](assets/fonts/CopperplateCC-OFL.txt).
- `toolkit/` is a separate repository with its own licences (MIT for code, CC BY 4.0 for the docs).
- Game data from Electronic Arts (car specs, tracks, textures, sounds, models, cockpits) is never included: bring
  your own game files and export them as described under "Setup". The exports (`gamedata/cars/`, `gamedata/tracks/`) are ignored by
  git; do not commit them. *The Need for
  Speed* is a trademark of Electronic Arts; this project is not affiliated with or endorsed by Electronic Arts.

Contributions: see [CONTRIBUTING.md](CONTRIBUTING.md).
