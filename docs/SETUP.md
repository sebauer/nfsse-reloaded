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

Then export the game data from your own install (EA data: it goes into the ignored `gamedata/cars/` and `gamedata/tracks/`, never
into the repo). One script does all of it, from the repository root with Python 3.9+ and numpy + Pillow
(`pip install -r toolkit/requirements.txt`).

You need Godot 4.7, Python 3.9+ (numpy, Pillow), your NFS SE install and the CD (or its ISO). Nothing else: the
track models are made by the toolkit's own exporter (`toolkit/nfsse/track_glb.py`), whose naming and geometry rules
were learned from AndyGura's converter ([tailslab](https://github.com/AndyGura/tailslab), Apache 2.0, formerly
nfs-resources-converter).

```
python3 build_assets.py --game <game folder> --cd <NFSSE.iso or CD folder>
```

On Windows use `py` (or `python`) instead of `python3`, `` ` `` (PowerShell) or `^` (cmd) instead of `\` at the
line ends, and quote paths with spaces (e.g. `--game "C:\Games\NFS SE"`).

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

Controls: arrows (W / S / D are no driving keys), `A` / `Z` = shift up / down, `T` = automatic / manual gearbox, `Space` = handbrake, `N` + `Shift` = nitro (only with the "NITRO cheat" checkbox on), `B` (held) = look back (Reloaded, switchable), `R` = reset, `H` = horn, `L` = headlight flash (road traffic ahead in your lane makes room, docs/TRAFFIC.md), `C` = next view (cockpit, in-car, chase near, chase far),
`F1` = game settings panel (car, track and its texture variant; under them "Configure Race…" (popup: Time trial, Duel against one AI opponent or Single race against 7: track, variant, laps (circuits: 1 ... 16, default 2), your car, opponent car, strength 0.6 ... 1 and the "Rubber band" checkbox (default on; docs/AI_DRIVER.md "Rubber band"); "Start race" turns the race simulation on and restarts with the countdown; the HUD shows the race position "n/N" and on circuits "LAP x/y", and after the player's finish a results table opens (place, car, time, gap, best lap; Enter / Escape close it)) and "Cancel Race" (enabled only during a race: back to free driving, opponent removed); below them nine tabs (see "Game panel" below), each a page of collapsible groups (the tab's first group open, the others folded; tab and groups keep their state while the program runs); open at startup, right edge below the game HUD's bar), `F2` = physics
panel of the car (PBS sliders, Reload / Reset / Export JSON and the status line; closed at startup, beside the game
settings panel), `F3` = Reloaded's debug overlay (top left below the game HUD's bar; cycles off -> debug text + FPS
line -> debug text + FPS line + frame-time graph, text + FPS line at startup), `F4` = Reloaded's debug track map
(debug_map.gd, on at startup, `--nodebugmap` hides it: the whole track at the left below the debug text and above
the tachometer, open roads as a tall strip, circuits as a compact square, start / finish marked; every car a small dot in
the game's map colour of its race slot (player red, opponent yellow; hud.gd MAP_SLOT_COLOURS), the player with a
white ring, road traffic as smaller plain grey dots below them; the nearest opponent ahead and behind gets its gap along the road in m and its speed in km/h), `F8` = the game's HUD (the game's HUD
key), `M` = the game's map on / off (every view, as the game's map key), `W` = drive log armed on / off (README "Drive log"), `Q` = a marker in the drive log (only while recording; docs/AI_DRIVER.md "Drive log"), `I` = inspection camera (below), gamepad (left stick = steering, RT / LT = throttle / brake, A = handbrake, B / X = shift up / down, Y = view, right stick down = look back, R3 = horn, LB = headlight flash, Start = pause; with several pads only the first connected one works and rumbles, the others do nothing). Every key and pad binding is an action in `project.godot`'s `[input]` section (Godot's Input Map; CONTRIBUTING.md "Keys and gamepad"), and the key list at the bottom of the `F3` overlay is built from it. `P` = the game's pause (gamepad: Start): everything stands (every car and the road traffic, the race clock and countdown, particles, skid marks, animated props and lights) and every sound goes silent; the game's box "PAUSED" over the frozen picture; the panels, `C`, `F3`, `F4`, `F8` and `M` keep working, the driving keys do nothing; not during a load or over the results table, a load or a new race ends it.
Game panel (`F1`, main.gd `_panel_tabs` / `_group`; Reloaded labels in yellow; tooltips explain each row and name its
command line option). Tabs and their groups ("Advanced: ..." = developer / tuning rows, dimmer title, folded at
startup; `--paneltab=<tab>` opens a tab with all its groups, for screenshots; `verify/panel_rows.gd` lists every row):
- **Driving**: "Gearbox & aids" (automatic gearbox, ABS, traction control), "Steering & gamepad" (keyboard steering × 2,
  gamepad rumble), "Opponents" (opponent strength, status),
  "Road traffic" (density in your direction and oncoming; docs/TRAFFIC.md), "Cheats" (rally mode, NITRO),
  "Advanced: rubber band" (the rubber band's knobs, "Reset to defaults", "Clear AI cache"; docs/AI_DRIVER.md "Rubber band").
- **Camera**: "Camera & views" (camera, look back with B, classic crash camera, camera pan).
- **Sound**: "Volume" (effects volume, sound view), "Mixer" (one slider per bus group, "Reset mixer"), "Tunnel" (smooth
  tunnel sound and its fade, tunnel reverb and its wet level), "Cabin" (cabin damping), "Advanced: cabin room & stereo"
  (cabin room, its width, stereo width, rear shading); docs/SOUND.md section 2.
- **HUD & Debug**: "HUD" (HUD scale), "Debug views" (virtual road, AI lines).
- **Graphics**: "Quality & performance" (anti-aliasing, SMAA, FSR 2 sharpening, render scale, ambient occlusion, SDFGI),
  "Scenery & effects" (animated props, particle effects, lighthouse beam, sea), "Advanced: horizon" (horizon mirror).
- **Lighting**: "Sun & brightness" (sun elevation and heading, brightness, ambient), "Shadows" (soft shadows, shadow
  distance, shadow contrast, low-sun shadow), "Haze & fog" (haze, sun haze, volumetric fog, sun shafts), "Track lights
  & glow" (track lights, strength, distance, car shadows from lights, light glow, far glow), "Road surface" (road gloss,
  sky reflection, grain, dampness, road reflection steps and reach), "Car lights" (headlights mode, strength, glare, beam in fog, range, tail and brake
  light glow), "Cockpit" (cockpit light, its range, lamp light), "Advanced: light tuning" (light shadow threshold and
  opacity, headlights on / off delay, beams under a roof, headlights on cars); docs/LIGHTING.md table 2.8.
- **Post FX**: "Look & exposure" (look Classic / Modern, vignette, eye adaptation, bloom, colour grade), "Sun glare"
  (strength, size, lens ghosts), "Advanced: grading tuning" (the Modern look's film curve white / contrast, look
  exposure, base contrast / saturation).
- **Car**: "Car look" (new car models, car materials, reflect scenery, reflections), "Advanced: paint & reflections" (coat, paint
  roughness, coat reflection, coat limit, sun glint, metallic flakes, car fill light, lamp
  reflections).
- **Track look**: "Remastered track" (the switch, `--remastered`; upscaled textures, original ↔ photo, look variant),
  "Nature & landscape" (grass density, plant detail distance, plant shadows, smooth terrain, distant landscape),
  docs/GRAPHICS.md "Remastered"; "Reimagined track" (its switch, `--reimagined`), docs/REIMAGINED.md.
Gamepad rumble (Reloaded only, rumble.gd; panel Driving → "Steering & gamepad", slider "Gamepad rumble" 0 ... 1.5, default 1, 0 = off,
a global factor on both motors, clamped to full strength; `--rumble=<k>`, `--norumble` = 0): hits kick the strong motor
with an instant attack and an exponential decay, each kind with its own shape: a hard wall hit hard and short (with a
sharp edge on the weak motor), a car-to-car impulse duller and longer (resting contacts stay quiet), a roadside object
(sign, lamp ...) a softer thump; a hard hit comes back as a short second rebound pulse. A landing after a jump kicks the
strong motor by the landing speed; the start of a crash rumbles out heavily on the strong motor over about 1 s, then the
pad stays quiet while crashed; a gear shift is a two-stage "klack ... KLOCK": a light short pulse on the weak motor
when the gear change begins (the lever through the gate), then a firmer one on both motors at the game's shift sound
(the gear engages), a little stronger at full throttle. Tyres: from the first slide, where the game's tyre squeal sound
starts, a very light fine vibration on the weak motor that grows with the slide amount up to where skid marks start, so
the limit can be felt coming; skid marks a step above it, locked wheels and wheelspin a coarser, stronger one (some on
the strong motor too); all growing gently with the speed and silent at a standstill. Gravel / shoulder rattles irregularly like stones (seeded noise, the pulse rate rising with the speed, a
small share on the strong motor), and the last 300 rpm below the redline vibrate the weak motor, rising with the rpm. When
several effects coincide the higher one ducks the lower ones (hits > landing > crash > shift > tyres > gravel > rev
limiter), so the strongest event stays clear. The strengths are the constants at the top of rumble.gd. Only the one
gamepad in use is driven (the first connected one, see above), and whether it rumbles depends on the OS: macOS only drives rumble for pads its Game Controller
framework knows (Xbox, DualSense, Switch Pro).

Inspection camera (Reloaded only, inspect_cam.gd): `I` (gamepad: Back / View) toggles a free-fly camera for looking
at the car, or anything else, from up close. The game pauses while it is on (as `P`, without the pause box; the driving
keys do nothing) and resumes when it is switched off, unless it was paused before. It starts where the current view
is, with its field of view. `W` `A` `S` `D` or the arrows move, `E` / `Q` (or Page Up / Page Down) up / down, the right
mouse button held turns the view (mouse look), the wheel zooms (field of view 5 ... 110°), `Shift` = 6 × faster,
`Ctrl` = slower (2 m/s by default); gamepad: left stick moves, right stick turns, RT / LT up / down, LB / RB zoom.
The near plane is 1 cm, so the camera can stop a few centimetres from the paint without cutting into the body. The
debug text (`F3`) shows the camera's pose relative to the car as the option `--inspectpose=...` that puts it there
again. Panels, `F3`, `F4`, `F8` and `M` keep working. TAA / FSR 2 follow the jump through the motion vectors like any
other camera cut.

The graph shows the frame times of the last 5 s (green up to 60 FPS, yellow up to 30 FPS, red above, scale
40 ... 100 ms, clipped spikes with a red cap); the FPS line averages over the last second and adds the worst frame
and the physics ticks (30 Hz) per drawn frame.

Names of the looks: Classic follows the game, **Remastered** follows it with new materials and models, **Reimagined** is an invented world around the same
course. Before 2026-12-28 "Reimagined" (and `--reimagined`) meant today's Remastered, and today's Reimagined was called "Rebuilt".

Command line (after `--`): `--track=AL1`, `--variant=T|R` (with `--track`: the track's evening / weather (`T`) or rally (`R`) texture variant, if `build_assets.py` exported it to `gamedata/tracks/<T>/var/`; panel "Variant" beside the track selector), `--seg=300`, `--car=CZR1`, `--remastered` (experimental Remastered track: PBR materials, generated road lines and an HDRI sky, CL1 only; panel "Remastered track", docs/GRAPHICS.md "Remastered"; `--modern` = its alias), `--reimagined` (experimental Reimagined track: a completely new world around the road, CL1 only, needs the world built with Blender; panel "Reimagined track", docs/REIMAGINED.md; `--rebuilt` = its alias; excludes `--remastered`), `--remasteredmix=<0..1>` (with `--remastered`: 0 = the game's textures with photographed detail, 1 = the photographed materials' own picture, default 0; panel "Original ↔ photo"; alias `--modernmix`), `--lookvar=<name>` (with `--remastered`: the track's look variant, sky, light, colour and sea as one set; CL1: `pch` (default), `noon`, `clouds`, `current` = the look before the variants; panel "Look variant", docs/GRAPHICS.md "Look variants"), `--noupscale` (with `--remastered`: the game's own texels even where upscaled textures were built, `build_assets.py --only upscale`, ASSETS.md "Upscaled track textures"; panel "Upscaled textures"), `--grass=<k>` (with `--remastered`: density of the grass blades on the verges, 0 ... 2, default 1, 0 = none; panel "Grass density"), `--nosmooth` (with `--remastered`: the terrain's own flat-shaded polygons instead of smooth normals; panel "Smooth terrain"), `--cam=0..3` (game view, 4 = the old
NFSSE Reloaded camera), `--pan=<deg>` (camera pan), `--nolookback` (look back with B off), `--rumble=<k>` (gamepad rumble strength, 0 ... 1.5, default 1, 0 = off; panel "Gamepad rumble"), `--norumble` (= `--rumble=0`), `--lookback` (look back held from the start, as if B were held; screenshots), `--nolights` (track lights off: tunnel and street lamps, fires, signs; not the car's lights), `--lightstrength=<k>` (track light energy, 0 ... 2, default 1), `--lightdistance=<k or m>` (how far the lights shine at full energy: a factor 0.5 ... 2 on 150 m (fading out to 250 m × k), or a value above 10 as metres of full energy; panel "Light distance"), `--lightshadows=<n>` (how many pool lights cast the car's shadow, the ones contributing most at the car; 0 ... 16, default 8, 0 = off; panel "Car shadows from lights"), `--lightshadowmin=<f>` (only lights contributing at least this at the car cast it: energy × falloff, 0 ... 0.5, default 0.05; panel "Light shadow threshold"), `--lightshadowopacity=<f>` (opacity of those shadows, 0 ... 1, default 0.8; panel "Light shadow opacity"), `--headlights=auto|on|off` (car lights: auto = on in dark scenes (TR3, TR4, TR7, every T variant) and in tunnels; panel "Headlights"), `--headlightstrength=<k>` (beams and lens glow, 0 ... 2, default 1), `--headlightrange=<m>` (beam range, 30 ... 120, default 60), `--tailglow=<k>` (tail light glow and the red light behind the car, 0 ... 2, default 1.3), `--brakeglow=<k>` (brake light glow and its road light, every track, 0 ... 2, default 1), `--glow=<k>` (glow of the lights painted into the track textures, 0 ... 2, default 1, 0 = off; `--glowview` shows them in magenta), `--farglow=<k>` (far thin painted lights keep their peak brightness and halo instead of fading into their dark surroundings, 0 ... 2, default 1, 0 = the old look; panel "Far glow"), `--roadgloss=<k>` (gloss of the road: the sheen towards the sun and the lamps and the broad reflection of the sky and the surroundings, 0 ... 2, default 1 = the track's own values, 0 = matte; panel "Road gloss"), `--roadsky=<k>` (how much of the sky the road reflects, 0 ... 2, default 1; panel "Road sky reflection"), `--roadgrain=<k>` (stony structure of the road, 0 ... 1, default 1, 0 = none; panel "Road grain"), `--roadwet=<k>` (a wet road everywhere, 0 ... 1, default 0 = dry; panel "Road dampness"), `--ssrsteps=<n>` (steps of each road reflection ray, 0 ... 64, default 24, 0 = no reflections, the sheen stays; panel "Road reflection steps"), `--nossr` (= `--ssrsteps=0`), `--ssrreach=<m>` (how far a road reflection ray looks, 10 ... 150, default 100; panel "Road reflection reach"), `--ssrview` (debug: on the road the reflections alone × 4; `--ssrview=gloss`: the grain; all of them: docs/LIGHTING.md 1.11.8), `--renderscale=<f>` (3D resolution × f, scaled up bilinearly, the UI stays sharp; 0.5 ... 1, default 1; panel "Render scale"), `--ambient=<k>` (ambient light × k on top of the track's own value, 0 ... 1.5, default 1), `--brightness=<k>` (sun and ambient × k together on top of the track's own brightness, contrast unchanged, 0.3 ... 1.5, default 1), `--shadowcontrast=<c>` (shadow contrast at constant sunlit brightness: c > 0 darker shadows, c < 0 weaker shadows (light moved from the sun to the ambient), -1 ... 1, default 0), `--shadowmin=<d>` (low-sun shadow: the sun carries at least d of a level sunlit surface's brightness, so a low sun still casts visible shadows, sunlit ground as bright; 0 ... 0.8, default 0.45, 0 = the old light; panel "Low-sun shadow"), `--sunelev=<deg>` (sun elevation in degrees, 2 ... 85, replaces the track's value on every track; panel "Sun elevation", which otherwise starts at the track's value and resets to it on a track or variant change), `--sunheading=<deg>` (sun heading in degrees, 0 ... 359, as in the horizon picture: 0 = its x = 0; likewise, panel "Sun heading"), `--bloom=<k>` (halo around the bright HDR lights × the track's bloom, 0 ... 3, default 1, 0 = off; panel "Bloom"), `--haze=<k>` (distance haze × the track's density, in the horizon's colour at the skyline, 0 ... 3, default 1, 0 = off; panel "Haze"), `--sunhaze=<k>` (the haze's golden glow towards the low sun × the track's value, 0 ... 3, default 1, 0 = off; only CL3 in the evening; panel "Sun haze"), `--msaa=0|2|4|8` (anti-aliasing of the 3D view and the mirror, default 4; panel "Anti-aliasing"), `--nomsaa` (= `--msaa=0`), `--aa=off|msaa2|msaa4|msaa8|taa|fsr2` (the same choice incl. the temporal modes TAA and FSR 2, docs/GRAPHICS.md "Anti-aliasing modes"; `--fsrsharp=<0..2>` FSR 2's sharpening, 0 = sharpest; `--mvview` shows the motion vectors), `--smaa` (screen-space edge filter on top, off by default; panel "SMAA"), `--ssao=<k>` (ambient occlusion × k, 0 ... 2, default 1; panel "Ambient occlusion"), `--nossao` (= `--ssao=0`), `--nosdfgi` (the flat ambient instead of Godot's dynamic global illumination, which is on by default; `--sdfgi` = on; panel "SDFGI", LIGHTING.md 1.11.10), `--sdfgienergy=<x>` (its strength, 0 ... 3, default 1; panel "SDFGI energy"), `--sdfgitint=<x>` (its sky light's colour, 0 = the painted sky's ... 1 = the track's ambient colour, default 0.8; panel "SDFGI sky tint"), `--sdfgitunnel=<x>` (its light left in tunnels as a share of the flat ambient, 0 ... 1, default 0.5; panel "SDFGI tunnel light"), `--sdfgishade=<x>` (light the terrain gives back where it hides the sky, in canyons and cuttings, as a share of the flat ambient, 0 ... 1.5, default 0.75; panel "SDFGI shade light"), `--exposure=<k>` (eye adaptation at long tunnel portals × k, 0 ... 2, default 1; panel "Eye adaptation"), `--noexposure` (= `--exposure=0`: exposure 1 always), `--grade=<k>` (the track's colour grade × k, 0 ... 2, default 1; panel "Colour grade"), `--nograde` (= `--grade=0`: neutral), `--look=classic|modern` (picture look: classic = the old linear calibration unchanged, modern = AgX film curve, base grade and vignette; default modern; panel "Look"), `--agxwhite=<x>` (Modern: film curve white, 2 ... 16, default 3; panel "Film curve white"), `--agxcontrast=<x>` (Modern: film curve contrast, 1 ... 2, default 1.25; panel "Film curve contrast"), `--lookexposure=<x>` (Modern: exposure under the eye adaptation, 0.5 ... 2, default 1.25; panel "Look exposure"), `--basecontrast=<x>` (Modern: contrast under the track's grade, 0.8 ... 1.3, default 1.08; panel "Base contrast"), `--basesat=<x>` (Modern: saturation under the track's grade, 0 ... 1.6, default 1.2; panel "Base saturation"), `--vignette=<k>` (Modern: darkening of the 3D picture's corners, 0 ... 1, default 0.3; panel "Vignette"), `--sunglare=<k>` (sun glare: a soft glare and faint lens ghosts when looking towards the sun, hidden by what stands in front of it, off in long tunnels and in the dark scenes except the evening ones; 0 ... 2, default 1, 0 = off; panel "Sun glare"), `--nosunglare` (= `--sunglare=0`), `--glaresize=<k>` (size of the sun glare, 0.5 ... 2, default 1; panel "Sun glare size"), `--glareghosts=<k>` (the lens ghosts, 0 ... 2, default 1, 0 = none; panel "Lens ghosts"; all of them: docs/LIGHTING.md 1.11), `--horizonmirror=auto|on|off` (draw every second width of the horizon picture mirrored: auto = the game's per-track flag plus the CL3 / TR1 / TR2 T overrides, on / off forced; panel "Horizon mirror"), `--nopanel` (both panels hidden), `--nodebug` (debug overlay off at startup), `--nohud` (the game's HUD off at startup, as `F8`),
`--inspect=<dist>,<yaw>,<pitch>[,<fov>]` (the inspection camera placed relative to the car for screenshots, following
it, the game not paused; works with `--shot`, `--seg`, `--stand`: `dist` m from the look-at point, yaw in degrees
0 = behind the car, 90 = its right side, 180 = in front, 270 = left, pitch > 0 = from above, fov = vertical field
of view, default 40°), `--inspectat=<point>` (its look-at point: `centre` (default), `bonnet`, `roof`, `door` (right),
`rear` (boot), `front` (bumper), `wheel` (front right), or `<right>,<up>,<forward>` in m from the centre of the car's
model box), `--inspectpose=<right>,<up>,<forward>,<yaw>,<pitch>[,<fov>]` (the camera at that point of the car's frame,
m from the box centre, looking yaw degrees to the right of the car's heading and pitch degrees up; `I` shows the
current one in the debug text). Example, a paint close-up of the bonnet from the front: `--track=CL1 --seg=100
--stand --nopanel --nodebug --nodebugmap --nohud --inspect=1.8,165,35 --inspectat=bonnet --shot=<png>`, `--physics` (physics panel open), `--shot=<png>`, `--stand`, `--speed=<km/h>`,
`--hudscale=<0.4..1>` (size of the HUD's tachometer and map outside the cockpit view, default 0.65), `--nomap` (the game's map off at startup), `--cockpitsides=off` (cockpit view: no side art beside the 4:3 dashboard; panel "Cockpit side art"), `--steer=<-1..1>` (with `--seg` and `--shot`: steering held, 1 = left key), `--brake`, `--shotair=<n>`,
`--shotframe=<n>` (with `--seg`: shoot at drawn frame n instead of 120), `--release=<n>` (with `--brake`: release
the brake below 50 km/h and shoot n frames later), `--shotgo=<n>` (with `--seg` and `--shot`: brake until drawn frame n,
then full throttle straight on until the shot; race screenshots, e.g. the results table: `--track=TR1 --race --field
--laps=1 --seg=505 --shotgo=2780 --shotframe=3250` with Godot's `--fixed-fps 60`), `--pauseat=<n>` (with `--shot` / `--clip`: pause, as `P`, at drawn frame n; screenshots of the pause box), `--manual` / `--auto` (gearbox; manual is the default), `--race` (race simulation on), `--drivelog[=<path>]` (drive log armed, as `W` / the physics panel's "Drive log": one CSV file per race, one line per physics tick; the given path first, then `<name>_2.csv` ...; default files `user://drivelog_<car>_<track>_<time>.csv`; only races are recorded; see README),
`--opponent=<CAR>` (one AI opponent beside the player on the grid, car names as `--car`; with `--race` it starts at race
clock 310; docs/AI_DRIVER.md), `--field` (a single race: the 7 cars other than the player's as AI opponents, in the
game's car order TSUPRA, LDIABL, P911, CZR1, F512TR, DVIPER, ANSX, MRX7, on the game's staggered grid, the player last;
docs/AI_DRIVER.md "Full field"), `--opponents=<CAR>,<CAR>,...` (the same with these 2 ... 7 cars in this order; one car
= `--opponent=`), `--strength=` and `--norubber` apply to every opponent, `--traffic=<n>` (road traffic on
the open roads, cars per km and direction, 0 ... 20, 0 = off; default 4, headless runs 0; race setup and panel Driving → "Road traffic";
docs/TRAFFIC.md, also `--trafficseed=`, `--trafficscene=`, `--shotwhen=`, `--lat=` for screenshots there), `--laps=<n>` (circuits: laps of
a race, 1 ... 16, default 2; as the race setup's "Laps"; free driving has no lap limit; docs/PORT_STATUS.md "Laps and the
finish on circuits"), `--ailines` (debug: the opponents' racing line in green and the path the driver steers to over the next 150 m: cyan on the line, orange passing, yellow alongside (leaving room), red defending, violet on a blocked road (tight gap / gravel / push), magenta while merging back; ai_lines.gd; panel HUD & Debug → "Debug views" → "Show AI lines", with a label under it naming what the opponent does), `--strength=<s>` (the opponent's driving strength, AiDriver.strength, 0.3 ... 1, default
0.88), `--norubber` (the opponent's rubber band off; default on, also the race setup's "Rubber band" checkbox; the F3
debug text shows its gap, strength, grip, speed and power factors), `--racesetup` (the "Configure Race…" popup open at startup, for screenshots; modes Time trial, Duel, Single race),
`--loadsteps` (loads in steps also headless, as in a window; see "Loading" below), `--shotload=<n>` (with `--shot=<png>`:
save the loading overlay at step n of the startup load, 1 = the first, then quit when the load is done),
`--hardshadows` (soft shadows off), `--softness=<k>` (shadow blur × k, 0 ... 2, default 0.65), `--shadowdist=<m>`
(sun shadow range, 80 ... 500 m, default 500), `--staticprops` (animated props off), `--nosea` (CL1 / CL3: the game's painted sea strip instead of water to the horizon; `--sea` = on, the default; panel "Sea", docs/GRAPHICS.md "Sea"), `--carglb=off` (the game's car models even if new ones are installed; panel "New car models"), `--carglb=<absolute directory>` (car models from there instead of `gamedata/cars/reloaded/`; docs/GRAPHICS.md "Own car models (GLB)"), `--nocarmat` (car materials off: the game's unlit car), `--noscenery`
(car reflects only the sky, not the scenery), `--reflect=<k>` (car reflection strength, 0 ... 2), `--coat=<k>` (the paint's clear coat,
0 ... 1, default 1), `--roughness=<k>` (the paint's base roughness under the coat, 0 ... 1, default 0.03), `--coatsky=<k>` (scenery and sky
in the clear coat, × its Fresnel F0 0.04, 0 ... 3, default 3, 1 = physical; the same in every scene),
`--coatknee=<k>` (soft limit on bright sky and scenery in the clear coat, 0 ... 1, default 0.05, 0 = off, × 2.5 with the Remastered HDRI sky;
not deep in tunnels, not on the sun glint or lamps),
`--sunglint=<k>` (the sun's highlights on the car: coat glint, glass, chrome; × after their soft limit, 0 ... 3, default 1), `--flakes=<k>` (metallic flakes in the paint,
0 ... 1, default 0.3, 0 = off), `--metalbase=<k>` (metallic base coat and less blue sky in the reflections, 0 ... 1, default 1, 0 = off),
`--carshade=<k>` (the car's fill light where no sun reaches the road around it, 0 ... 1, default 0.55, 1 = as in the sun), `--lampreflect=<k>` (track lamps reflected by the car, 0 ... 1, default 0.8; not × the
reflection strength), `--matview` (car material classes in flat colours), `--print-fps` (with `--shot`: vsync off, prints the mean FPS from frame 61 to the shot).
Screenshot runs (`--shot`) start in D, every other start in N.

`-- --seg=300` starts on segment 300 of the track; with `--shot=<png>` it drives straight for two seconds
and saves a screenshot after four. The car starts on the road plane (height, pitch and roll as at the race
start). `--stand` keeps it standing, `--speed=<km/h>` starts it at that speed, `--shotair=<n>` shoots after n
ticks in the air instead (`-1` = right after a landing; gives up after 600 frames). `--brake` brakes fully
from the start (no throttle) and shoots once the car is below 50 km/h, e.g. `--speed=150 --brake` for
locked-wheel skid marks.

## Loading

A load (start with `--track` / `--opponent` / `--field` / `--opponents`, the panel's track or variant selector,
"Configure Race…" → "Start race", the rubber band panel's profile rebuild) runs in steps with a loading overlay
(loading.gd, main.gd `run_load`): a bar (work done, weighted by each step's cost) and the step: `Track AL1…`,
`Your car …`, per opponent `Opponent 3/7 Porsche 911: calibration…`, `…: racing line…` (line and speed profile),
`…: rubber band profile 1/2…` / `2/2…`, `Your car …: calibration…` (the rubber band's comparison), then
`Opponent k/7 …: model and sound…`. The AI parts are built ahead by a scratch driver (AiDriver.warmer) into the
caches the opponent's own setup then reads, so the result is the same as a load in one go. Between the steps the
window draws a frame; cached steps pass without one, and the overlay only shows for a load longer than 0.2 s or a
step that is not cached. While it runs the scene tree is paused: no physics tick, no input on the car, the panels and
keys do nothing (a second load request is ignored), the race countdown starts after it. Headless (the verify scripts)
a load runs in one go as before (`--loadsteps` forces the steps). The work itself is not faster: the first single race
on a track still costs about 25 s (parallel loading: TODO.md).

The last step, `Effects…` (main.gd `_warm_up`; also after a car change in the panel, nothing headless), prepares what the
race would otherwise set up at its first use, in one frame of up to 90 ms: the glyphs of the HUD, the pause box and the
results table (`GameHud.warm_up`, about 0.25 s, once per program start), and by drawing them for two frames in the main view and
the mirror the particle effects (`CarParticles.warm_up`), the skid marks (`SkidMarks.warm_up`) and every car's beams, glare
and fog cones (`CarLights.warm_up`), about 0.1 s. They are drawn at zero strength: nothing to see. An effect with a material
of its own that appears only during a race belongs in there too. The planes for the lamp-facing prop shadows are read
while the track loads (`CarLights.cache_prop`).

The AI's calibration, racing lines and profiles are kept on disk (docs/AI_DRIVER.md "Disk cache"), in
`user://cache/ai/` (Windows `%APPDATA%\Godot\app_userdata\NFSSE Reloaded\cache\ai`, macOS
`~/Library/Application Support/Godot/app_userdata/NFSSE Reloaded/cache/ai`): the same race again, also after a
restart, loads in about 1 s (AL1 full field). Any change of the AI or car physics code starts a new cache folder by
itself. `--noaicache` turns it off (nothing read or written), `--aicache=<dir>` uses another folder; the panel's
Driving → "Advanced: rubber band" group has a "Clear AI cache" button (deletes the files and the in-memory caches; a full
field for all 17 tracks takes about 4 MB).

## Back to a PBS file

"Export JSON" writes `gamedata/cars/<CAR>_tuned.json`. Build a PBS from it (RefPack packed, checksum fixed):

```
python3 toolkit/nfsse/pbs.py build gamedata/cars/DVIPER_tuned.json DVIPER.PBS
```

Not tested in game yet: whether the game accepts a RefPack PBS, and how to make it load a PBS that is not
on the CD.
