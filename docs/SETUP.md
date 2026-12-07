# Setup, controls and command line

Reference for running NFSSE Reloaded. The overview is in the [README](../README.md); what is ported from the game is in
[PORT_STATUS.md](PORT_STATUS.md), the rendering in [GRAPHICS.md](GRAPHICS.md).

## Setup

Clone with the submodule: `toolkit/` is [nfsse-toolkit](https://github.com/sebauer/nfsse-toolkit) (the
reverse-engineering docs `toolkit/docs/EXE.md`, `toolkit/docs/FORMATS.md` and the Python tools that export the
game data used below).

```
git clone --recurse-submodules https://github.com/sebauer/nfsse-reloaded.git
# or, in an existing clone: git submodule update --init
```

Then export the game data from your own install (EA data: it goes into the ignored `cars/` and `tracks/`, never
into the repo). One script does all of it, from the repository root with Python 3.9+ and numpy + Pillow
(`pip install -r toolkit/requirements.txt`).

You need Godot 4.7, Python 3.9+, your NFS SE install and the CD (or its ISO). The track models also need:
- AndyGura's [tailslab](https://github.com/AndyGura/tailslab) (Apache 2.0, formerly nfs-resources-converter): download
  the app from its [releases](https://github.com/AndyGura/tailslab/releases), on Windows
  `tailslab-windows-setup-<version>.exe` (installs to `Program Files\TailsLab`) or the portable
  `tailslab-windows-portable-<version>.exe`, on macOS `tailslab-macos-<version>.dmg` (drag `TailsLab.app` into
  `/Applications`; it is unsigned, so open it once by right-click > Open for Gatekeeper). The script finds the
  installed app by itself; otherwise pass `--converter` (the `.exe`, or `TailsLab.app` on macOS).
- [Blender](https://www.blender.org/) 4 or newer. On Windows take the installer or the portable zip from
  [blender.org/download](https://www.blender.org/download/), NOT the Microsoft Store version: Windows does not let
  other programs start that one ("Access is denied"). The script finds Blender by itself in `/Applications` (macOS),
  under `Program Files\Blender Foundation` (Windows) or as `blender` on PATH; otherwise pass `--blender` (e.g. the
  `blender.exe` in the unpacked portable folder).

Without these two everything else is built and the script prints the manual steps, but the tracks show only the
debug lines of the road.

```
python3 build_assets.py --game <game folder> --cd <NFSSE.iso or CD folder> \
    [--converter <tailslab app>] [--blender <Blender executable>]
```

On Windows use `py` (or `python`) instead of `python3`, `` ` `` (PowerShell) or `^` (cmd) instead of `\` at the
line ends, and quote paths with spaces (e.g. `--converter "C:\Users\me\Downloads\tailslab-windows-portable-0.1.4.exe"`).

The car specs (PBS) are on the CD only, hence `--cd`. Existing files are kept unless
`--force` is given. [ASSETS.md](ASSETS.md) lists every asset (source file, step, output, which code reads it),
the single commands, the options and the known gaps.

What is optional: without the sound banks Reloaded runs silently, without the cockpit archives the cockpit view
falls back to the far chase view, without the car models the car is a box, without the HUD archive Reloaded's
debug text shows instead (each says so in the status line); a track needs only its road JSON (see "Tracks" in [PORT_STATUS.md](PORT_STATUS.md)).

Then open this folder (the repository root) in Godot 4.7 and run it (F5).

High-DPI screens (Retina Macs): `project.godot` sets `display/window/dpi/allow_hidpi=false`, so Godot renders at
the logical window size (1600x900) and macOS scales the window up. With it on, Godot rendered at the native pixel
count (about 4x the pixels on a built-in Retina display), the frame rate dropped (TR4: ~19 FPS) and the panels and
overlays came out at a fraction of their size. On 1x displays nothing changes. Still too slow: lower the game panel's
"Render scale" (`--renderscale=<f>`, 0.5 ... 1): the 3D scene is drawn at f × the window's pixels and scaled up
bilinearly, the HUD and panels stay sharp.

To start it from the command line instead, import the project first, and again after `build_assets.py` added
files (the import cache `.godot/` is not in
the repository; without it every `class_name` is unknown and `main.gd` fails with parse errors):

```
godot --headless --path . --import
godot --path .
```

`godot` stands for your Godot 4.7 executable (Windows: the `..._console.exe` shows the log).

Controls: arrows (or W / S / D), `A` / `Z` = shift up / down, `T` = automatic / manual gearbox, `Space` = handbrake, `N` + `Shift` = nitro (only with the "NITRO cheat" checkbox on), `B` (held) = look back (Reloaded, switchable), `R` = reset, `H` = horn, `C` = next view (cockpit, in-car, chase near, chase far),
`F1` = game settings panel (car, track and its texture variant; under them "Configure Race…" (popup: Time trial or Duel against one AI opponent: track, variant, your car, opponent car and strength 0.6 ... 1; "Start race" turns the race simulation on and restarts with the countdown) and "Cancel Race" (enabled only during a race: back to free driving, opponent removed); view, driving options, sound, soft shadows, shadow distance, car materials and reflections; open at startup, right edge below the game HUD's bar), `F2` = physics
panel of the car (PBS sliders, Reload / Reset / Export JSON and the status line; closed at startup, beside the game
settings panel), `F3` = Reloaded's debug overlay (top left below the game HUD's bar; cycles off -> debug text + FPS
line -> debug text + FPS line + frame-time graph, text + FPS line at startup), `F8` = the game's HUD (the game's HUD
key), gamepad (left stick, triggers, A = handbrake). `P` is kept free for the game's pause (not ported yet).
The graph shows the frame times of the last 5 s (green up to 60 FPS, yellow up to 30 FPS, red above, scale
40 ... 100 ms, clipped spikes with a red cap); the FPS line averages over the last second and adds the worst frame
and the physics ticks (30 Hz) per drawn frame.

Command line (after `--`): `--track=AL1`, `--variant=T|R` (with `--track`: the track's evening / weather (`T`) or rally (`R`) texture variant, if `build_assets.py` exported it to `tracks/<T>/var/`; panel "Variant" beside the track selector), `--seg=300`, `--car=CZR1`, `--cam=0..3` (game view, 4 = the old
NFSSE Reloaded camera), `--pan=<deg>` (camera pan), `--nolookback` (look back with B off), `--nolights` (track lights off: tunnel and street lamps, fires, signs; not the car's lights), `--lightstrength=<k>` (track light energy, 0 ... 2, default 1), `--lightdistance=<k or m>` (how far the lights shine at full energy: a factor 0.5 ... 2 on 150 m (fading out to 250 m × k), or a value above 10 as metres of full energy; panel "Light distance"), `--lightshadows=<n>` (how many pool lights cast the car's shadow, the ones contributing most at the car; 0 ... 16, default 8, 0 = off; panel "Car shadows from lights"), `--lightshadowmin=<f>` (only lights contributing at least this at the car cast it: energy × falloff, 0 ... 0.5, default 0.05; panel "Light shadow threshold"), `--lightshadowopacity=<f>` (opacity of those shadows, 0 ... 1, default 0.8; panel "Light shadow opacity"), `--headlights=auto|on|off` (car lights: auto = on in dark scenes (TR3, TR4, TR7, every T variant) and in tunnels; panel "Headlights"), `--headlightstrength=<k>` (beams and lens glow, 0 ... 2, default 1), `--headlightrange=<m>` (beam range, 30 ... 120, default 60), `--tailglow=<k>` (tail light glow and the red light behind the car, 0 ... 2, default 1), `--brakeglow=<k>` (brake light glow and its road light, every track, 0 ... 2, default 1), `--glow=<k>` (glow of the lights painted into the track textures, 0 ... 2, default 1, 0 = off; `--glowview` shows them in magenta), `--farglow=<k>` (far thin painted lights keep their peak brightness and halo instead of fading into their dark surroundings, 0 ... 2, default 1, 0 = the old look; panel "Far glow"), `--renderscale=<f>` (3D resolution × f, scaled up bilinearly, the UI stays sharp; 0.5 ... 1, default 1; panel "Render scale"), `--ambient=<k>` (ambient light × k on top of the track's own value, 0 ... 1.5, default 1), `--brightness=<k>` (sun and ambient × k together on top of the track's own brightness, contrast unchanged, 0.3 ... 1.5, default 1), `--shadowcontrast=<c>` (shadow contrast at constant sunlit brightness: c > 0 darker shadows, c < 0 weaker shadows (light moved from the sun to the ambient), -1 ... 1, default 0), `--shadowmin=<d>` (low-sun shadow: the sun carries at least d of a level sunlit surface's brightness, so a low sun still casts visible shadows, sunlit ground as bright; 0 ... 0.8, default 0.45, 0 = the old light; panel "Low-sun shadow"), `--sunelev=<deg>` (sun elevation in degrees, 2 ... 85, replaces the track's value on every track; panel "Sun elevation", which otherwise starts at the track's value and resets to it on a track or variant change), `--sunheading=<deg>` (sun heading in degrees, 0 ... 359, as in the horizon picture: 0 = its x = 0; likewise, panel "Sun heading"), `--bloom=<k>` (halo around the bright HDR lights × the track's bloom, 0 ... 3, default 1, 0 = off; panel "Bloom"), `--haze=<k>` (distance haze × the track's density, in the horizon's colour at the skyline, 0 ... 3, default 1, 0 = off; panel "Haze"), `--horizonmirror=auto|on|off` (draw every second width of the horizon picture mirrored: auto = the game's per-track flag plus the CL3 / TR1 / TR2 T overrides, on / off forced; panel "Horizon mirror"), `--nopanel` (both panels hidden), `--nodebug` (debug overlay off at startup), `--physics` (physics panel open), `--shot=<png>`, `--stand`, `--speed=<km/h>`,
`--hudscale=<0.4..1>` (size of the HUD's tachometer and map, default 0.65), `--steer=<-1..1>` (with `--seg` and `--shot`: steering held, 1 = left key), `--brake`, `--shotair=<n>`,
`--shotframe=<n>` (with `--seg`: shoot at drawn frame n instead of 120), `--release=<n>` (with `--brake`: release
the brake below 50 km/h and shoot n frames later), `--manual` / `--auto` (gearbox; manual is the default), `--race` (race simulation on),
`--opponent=<CAR>` (one AI opponent beside the player on the grid, car names as `--car`; with `--race` it starts at race
clock 310; docs/AI_DRIVER.md), `--strength=<s>` (the opponent's driving strength, AiDriver.strength, 0.3 ... 1, default
0.85), `--racesetup` (the "Configure Race…" popup open at startup, for screenshots),
`--hardshadows` (soft shadows off), `--softness=<k>` (shadow blur × k, 0 ... 2, default 1.5), `--sunangle=<deg>` (sun angle for
the soft shadows, 0 ... 1°, default 0, was 0.39 until 2026-12-05), `--shadowdist=<m>`
(sun shadow range, 80 ... 500 m, default 500), `--staticprops` (animated props off), `--nocarmat` (car materials off: the game's unlit car), `--noscenery`
(car reflects only the sky, not the scenery), `--reflect=<k>` (car reflection strength, 0 ... 2), `--coat=<k>` (the paint's clear coat,
0 ... 1, default 1), `--roughness=<k>` (the paint's base roughness under the coat, 0 ... 1, default 0), `--matview` (car material classes in
flat colours), `--print-fps` (with `--shot`: vsync off, prints the mean FPS from frame 61 to the shot).
Screenshot runs (`--shot`) start in D, every other start in N.

`-- --seg=300` starts on segment 300 of the track; with `--shot=<png>` it drives straight for two seconds
and saves a screenshot after four. The car starts on the road plane (height, pitch and roll as at the race
start). `--stand` keeps it standing, `--speed=<km/h>` starts it at that speed, `--shotair=<n>` shoots after n
ticks in the air instead (`-1` = right after a landing; gives up after 600 frames). `--brake` brakes fully
from the start (no throttle) and shoots once the car is below 50 km/h, e.g. `--speed=150 --brake` for
locked-wheel skid marks.

## Back to a PBS file

"Export JSON" writes `cars/<CAR>_tuned.json`. Build a PBS from it (RefPack packed, checksum fixed):

```
python3 toolkit/nfsse/pbs.py build cars/DVIPER_tuned.json DVIPER.PBS
```

Not tested in game yet: whether the game accepts a RefPack PBS, and how to make it load a PBS that is not
on the CD.
