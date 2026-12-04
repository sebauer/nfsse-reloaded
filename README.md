# NFSSE Reloaded (Godot 4.5, prototype)

Drive a car from the original PBS car specs on a flat test ground (oval, skidpad, slalom) or on a track of
the game, and tune its values live with sliders. The tuned values can be written back to a PBS file.

**Status:** `car_model.gd` is a floating point port of the game's car physics (EXE `0x408e0`, see
toolkit/docs/EXE.md "Car physics"): 30 Hz ticks, world velocity, velocity-cancelling axle forces with the PBS grip
curves, friction circle, weight transfer, engine, rpm, wheelspin and automatic gearbox, drag and rolling
resistance, pedal rates, steering input (keys and joystick), slide amounts and skid marks, 1.25 position
scale, ABS, traction control and the handbrake. Left out so far: the yaw controller of the rally mode, collisions
between cars. On a track the parts that read the track data are active as well (see "Tracks").

The car model without a track was compared tick by tick with the EXE's own car update running in an emulator
(straight line, braking, steering, rally mode): speeds agree within 0.1 m/s, gear changes on the same tick.
Viper, full throttle from standstill, measured like the game's statistics (clock from 0.2 m/s, mph = m/s ×
2.24, quarter mile = 403 m of speedometer distance): 0–60 mph 4.9 s, 0–100 mph 10.8 s, quarter mile 13.4 s at
114 mph. The game on Rusty Springs: 4.8 s, 10.6 s, 13.2 s at 111 mph.

"Rally mode" switches the global flag `[0x4dd2c]`: the game's rally cheat, off in a normal race.

Nitro (engine force block `0x3ed8e`, checked by emulation: `verify/emu/nitro.py`): with the clutch engaged a boost
tick forces full throttle, skips the rev limiter and multiplies the engine force by 4; from a standstill or in low
gears the rear wheels spin (burnout, skid marks). "NITRO cheat" switches the game's flag `[0x4cca0]` (the cheat
`NITRO` typed in the menu): `N` with `Shift` or `B` starts a 2 s boost (rpm to redline + 1200), the next one can
start 2 s after it ends. Without the cheat the game boosts every tick `B` + `R` + `W` are held with the automatic
gearbox (rpm held at redline + 1200).

Driving aids and handbrake (checked by emulation: `verify/emu/aids.py`). ABS and traction control are player
options of the game (panel checkboxes "ABS" / "Traction control", game defaults: ABS on, traction control off;
greyed out for a car without them). The NSX, ZR1 and Supra have both, the F512TR, RX-7 and 911 ABS only, the Viper
and the Diablo neither (PBS `0x334` / `0x338`). ABS: the wheels never lock under the brake pedal (no 5/8 sliding
grip), the friction circle clamps instead of scaling the forces, the analog brake acts at once; every 4th tick
(the game's tick flag) it also clears the slide amount of a braking axle, so the tyres are quiet and leave fewer
skid marks. Traction control: a driven axle spinning in first gear keeps its full lateral force (without it the game
divides it by 8), and every 4th tick with the throttle over 40 the drive force is cut to 3/4 in first gear, the longitudinal tyre force loses
what is over the friction circle, and above 7 units of drive force the throttle pedal drops by 12. Handbrake
(`Space`, gamepad A; control word bit `0x8000`): no drive and brake force 40 on the rear axle, the front brake
stays the pedal's, the braking limit of the brake pedal over 100 applies, the friction circle scales, a rear axle
over 1.25 × its limit locks even with ABS, and both aids are off. In the rally mode the handbrake is the brake
pedal at 250. The same car field is set by the rpm clamp: above 11000 rpm (a down shift at speed) the car brakes
as with the handbrake for that tick.

Gearbox as in the game (selector `+0x3e9`, shift keys `0x48714`, checked by emulation: `verify/emu/gearbox.py`):
the car starts in N. Automatic (default): `A` moves the selector up R → N → D, `Z` down D → N → R (down from D
gives N at any speed; R only by selecting it, and in R the throttle drives backwards). In D the gears change by
the PBS shift points. Manual: `A` / `Z` one gear up / down, from 1st down to N and R. `T` (or the panel's
checkbox, or `--manual` / `--auto`) switches between automatic and manual while driving; Reloaded starts with the
manual gearbox and with the Enhanced patch's fine analog steering on (keyboard steering × 2 is off); the game takes it once per race
from the player option (the manual has no 248/256 efficiency loss). With the race simulation on, the shift keys
are ignored during the start countdown as in the game (see "Race start" below).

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
(`pip install -r toolkit/requirements.txt`):

```
NFSSE_GAME=<game folder> python3 build_assets.py --cd <NFSSE.iso or CD folder> \
    [--converter <nfs-resources-converter checkout> --blender <Blender>]
```

The car specs (PBS) are on the CD only, hence `--cd`. The track models need AndyGura's converter and Blender;
without them the script prints the manual steps and builds everything else. Existing files are kept unless
`--force` is given. [ASSETS.md](ASSETS.md) lists every asset (source file, step, output, which code reads it),
the single commands, the options and the known gaps.

What is optional: without the sound banks Reloaded runs silently, without the cockpit archives the cockpit view
falls back to the far chase view, without the car models the car is a box, without the HUD archive Reloaded's
debug text shows instead (each says so in the status line); a track needs only its road JSON (see "Tracks").

Then open this folder (the repository root) in Godot 4.5 and run it (F5).

Controls: arrows (or W / S / D), `A` / `Z` = shift up / down, `T` = automatic / manual gearbox, `Space` = handbrake, `N` + `Shift` / `B` = nitro (cheat), `B` + `R` + `W` = nitro, `R` = reset, `H` = horn, `C` = next view (cockpit, in-car, chase near, chase far),
`F1` = game settings panel (car, track, view, driving options, sound, soft shadows, shadow distance, car materials and reflections; open at startup, right edge below the game HUD's bar), `F2` = physics
panel of the car (PBS sliders, Reload / Reset / Export JSON and the status line; closed at startup, beside the game
settings panel), `F3` = Reloaded's debug overlay (top left below the game HUD's bar; cycles off -> debug text + FPS
line -> debug text + FPS line + frame-time graph, text + FPS line at startup), `F8` = the game's HUD (the game's HUD
key), gamepad (left stick, triggers, A = handbrake). `P` is kept free for the game's pause (not ported yet).
The graph shows the frame times of the last 5 s (green up to 60 FPS, yellow up to 30 FPS, red above, scale
40 ... 100 ms, clipped spikes with a red cap); the FPS line averages over the last second and adds the worst frame
and the physics ticks (30 Hz) per drawn frame.

Command line (after `--`): `--track=AL1`, `--seg=300`, `--car=CZR1`, `--cam=0..3` (game view, 4 = the old
NFSSE Reloaded camera), `--pan=<deg>` (camera pan), `--nopanel` (both panels hidden), `--physics` (physics panel open), `--shot=<png>`, `--stand`, `--speed=<km/h>`,
`--hudscale=<0.4..1>` (size of the HUD's tachometer and map, default 0.65), `--steer=<-1..1>` (with `--seg` and `--shot`: steering held, 1 = left key), `--brake`, `--shotair=<n>`,
`--shotframe=<n>` (with `--seg`: shoot at drawn frame n instead of 120), `--release=<n>` (with `--brake`: release
the brake below 50 km/h and shoot n frames later), `--manual` / `--auto` (gearbox; manual is the default), `--race` (race simulation on),
`--hardshadows` (soft shadows off), `--softness=<k>` (shadow blur × k, 0 ... 2, default 1.5), `--sunangle=<deg>` (sun angle for
the soft shadows, 0 ... 1°, default 0.39), `--shadowdist=<m>`
(sun shadow range, 80 ... 500 m, default 110), `--staticprops` (animated props off), `--nocarmat` (car materials off: the game's unlit car), `--noscenery`
(car reflects only the sky, not the scenery), `--reflect=<k>` (car reflection strength, 0 ... 2), `--coat=<k>` (the paint's clear coat,
0 ... 1, default 1), `--roughness=<k>` (the paint's base roughness under the coat, 0 ... 1, default 0), `--matview` (car material classes in
flat colours), `--print-fps` (with `--shot`: vsync off, prints the mean FPS from frame 61 to the shot).
Screenshot runs (`--shot`) start in D, every other start in N.

Race simulation (panel checkbox "Race simulation", or `--race`; default off): switches on the game's race logic:
the race start (countdown, start lights, start camera, see "Race start" below) and the end of the open roads
(finish take-over and start-area hold, see "Ends of the open roads" below). Switching it on puts the car back at
the start and starts the countdown; so does every reset (`R`) and track change while it is on. Off, the car
drives at once, the HUD clock counts from the reset, and the HUD shows no "FINISHED" / "NOT RACING". Independent
of it, a car that leaves an open road at either end (more than 2 m past
the last node or behind node 0, or 10 m below the road) is put back at the start as with `R`.

Race start (`race_start.gd`, race simulation only; read from the EXE, lights, shift keys and clock format checked
by emulation in `verify/emu/start_lights.py`):

- The race clock (`[0x65c94]`) starts at 0 and counts 2 per physics tick (60 per second). The bar's time is the
  clock − 300: the race starts at 5 s.
- Start lights instead of the HUD bar while the clock is under 360: five lamps over the top 32 rows, three red and
  two yellow, one lit per second from the start (the first at once), all five green at 5 s, the bar back at 6 s;
  the yellow race time appears at 0:01.5 (clock 390). On a wide window the lamps are stretched over the width like
  the Enhanced patch does it.
- The car is not held by any brake: it starts in N and the shift keys do nothing until the green light (the key
  state is still tracked, so a key held through the countdown counts only when pressed again). Throttle revs the
  engine in N; at green, `A` engages D (manual: 1st) and the car launches with the revs it has. There is no false
  start in the game.
- No countdown sound: the game's cue routine (`0x5257c`, called once per lamp) is empty.
- Start camera (the game's camera mode 8): from 38 m behind and 9 m above the car it glides towards the driver's
  eye, looking 20 m ahead along the road, and hands over to the selected view after about 2.5 s (`C` ends it at
  once). The game ends it in the cockpit view and its update rate is not traced: approximated.

## Sound

`car_sound.gd` plays the samples of the car's bank (`VIPERSW` for `DVIPER`, …) and of the collision bank
`COLLSWWT` (`COLLSWMT` on TR7) the way the EXE does (toolkit/docs/EXE.md "Car sound"), one pass per physics
tick, with the game's own 0..127 values for volume, pitch and pan. "Sound effects volume" is the game's effects
volume (0 = off).

As in the EXE (compared tick by tick with the game's sound code in an emulator, except where noted):

- Engine: two loops that always run together, one recorded under load and one off the throttle, crossfaded
  by the smoothed throttle (up fast, down slowly), both pitched by the rpm and louder with the revs. Every
  gear change fades to the off-throttle loop for its three ticks.
- Wind and road noise by speed; louder and lower on the shoulder.
- Track sections (node type of the car's segment, track number of the loaded track):
  - Tunnels and galleries (types 4, 7, 9, 12, 13): the wind is louder (+20) and higher (pitch 94, about 5.6
    semitones up) and is not turned down in the outside views. That is all: the engine and the tyres sound the
    same as outside, the game has no echo or reverb.
  - Bridges (types 5, 18): the wind pitch swings between 64 and 94 by the speed.
  - Roadside loop (slot 62, channel 11; types 14 / 17 on the left, 15 / 18 on the right, e.g. the TR2 and TR3
    stretches, the TR6 waterfall): fades in by 5 per tick up to 125 and out again after, panned fully to its side.
  - TR6 (track number 5): in its long tunnel a random one-shot (slot 80, channel 15) about once a second, with a
    random volume and pan and a random detune of up to 6 semitones. On its bridge (type 18) the wind keeps its
    pitch and the crash sample 33 is restarted on channel 4 every tick, centred, its volume by the speed (25 at
    10 m/s, 30 / 40 / 50 / 65 / 75 up to 44 m/s, then 2 x speed): only the first 1/30 s of the sample is heard,
    over and over (not confirmed by ear in the game). The front squeal shares channel 4 and stays silent there.
  - TR7 (track number 7) uses the collision bank `COLLSWMT`: its roadside stretch at the start (type 17) plays
    slot 61 an octave down (pitch 0). That bank has no slot 62, so the game's fade-out (which asks for 62)
    fails (the library refuses a slot that no loaded bank has, `0x95a95`) and slot 61 keeps playing at its last
    volume for the rest of the race (read from the code, not confirmed by ear).
  The other tracks have no sounds of their own.
- Tyre squeal per axle from how far the axle is over its grip limit: the front squeal changes its pitch
  with that amount, the rear one keeps the pitch it started with; both are at full volume at once. On the
  shoulder the gravel sample plays instead. In the cockpit the front squeal is panned by the lateral
  acceleration, the rear one is centred.
- Shift sound four ticks after a gear change. The game plays it in the cockpit view only, and not while
  the front tyres squeal (same mixer channel, lower priority).
- Crash one-shots, all samples of the collision bank (33..37), each with a random detune of its own, at
  pitch 64; the force only picks the sample, the volume comes from the distance to the camera alone:
  - Wall crash (35): only at walls of type 0, hit with more than 6 m/s across the road. Most walls of AL1
    are of the other type and silent in the game too; there is no scraping sound in the game. In the cockpit
    it comes from the side of the wall.
  - Roadside object knocked over (33).
  - Landing (37) after more than 10 ticks in the air, at full volume and centred in every view. It is the
    only landing cue in the game (no separate thump, no threshold on the vertical speed, no louder sound for
    a harder landing); 37 is one of the crash samples. On the AL1 drive 6 of the 9 jumps are long enough.
  - Crash mode: an impact sound when an impulse beats the last one by 0.5 (or 10 ticks passed): 37 while the
    wheels are down, else 33 / 35 / 34 / 36 by the impulse. The first tick of a crash always plays 37.
  Compared with the game's code in the emulator: which sample, volume and pan for each kind (random camera
  positions), the landing ticks on the AL1 jumps and the crash-mode impacts. The wall trigger itself is read
  from the code, not emulated; the same goes for the horn. The track-section sounds are compared tick by tick
  (`sound.py ambient`: TR6, TR7 and an Alpine track, random values fed to both sides).
- The sound selector: "Sound by view" (default) uses the cockpit sound in the two views inside the car
  and the outside sound in the chase views; the other two entries force one of them. The cockpit sound is
  what the game does in its cockpit view. The outside sound: everything fades with the distance to the
  camera (silent from 32 m; the game's estimate of the distance) and is panned by the direction from the
  camera to the car, the wind is at 60 % and there is no shift sound. Roadside objects and crash-mode
  impacts take distance and direction from the camera in every view (as in the game; with the cockpit sound
  forced in a chase view that is the chase camera).

Reloaded only (not in the game):

- "Smooth tunnel sound" (game panel, default on) with its fade time (default 0.25 s): the game switches what
  depends on the tunnel flag on and off from one tick to the next at a portal. Here the wind's volume and pitch
  crossfade between the open-road and the tunnel values over the fade time, and TR6's tunnel one-shot (slot 80)
  fades in with the same ramp and fades out after the exit instead of playing on (stopped when the fade is
  over). Engine, tyres and everything else are unchanged, and so are the random values. Off = exactly the game's
  values (`smooth_tunnel` in `car_sound.gd`; `verify/tunnel_fade.gd`; the emulator comparisons run with it off).
  The police siren's tunnel variant is not ported, so it has no fade.

Approximated or missing:

- How the game's mixer turns the 0..127 volume into loudness is not confirmed; NFSSE Reloaded takes it as
  linear amplitude. Pan 0 is the left: that follows from the game's own geometry (a car left of the camera
  gets pan 0), not from the mixer itself (`PAN_ZERO_IS_LEFT` at the top of `car_sound.gd`).
- Godot resamples with its own filter; the game's mixer ran at the sound card's rate, so the tone differs.
- No opponents, traffic or police, no car-to-car crashes. ABS silences the tyres of a braking axle on every 4th tick (slide amount 0), as in the game.
  With the police the siren is missing too, and its tunnel variant (slots 98 / 100 of `NFS_FMmb`, `0x800a0`).

## Steering

The steering input is the game's (toolkit/docs/EXE.md "Steering input", emulated): the keys use the keyboard path
`0x483e4` (target 27/256 circle, step from PBS `0x300` and the speed: slower at speed, turning in at half the
step, centring at 4 ×), the gamepad's left stick the joystick path `0x4853c` (35 steps with a dead zone of 3,
angle table, rate limited away from the centre, instant towards it). Whichever was used last steers. The HUD
shows the device, the steering angle and the angle the front axle uses.

Options:

- "Fix steering overflow": the game reduces the angle by steer × v/128 (`0x40e05`), but the 32-bit product
  overflows from |steer × v| = 128 on, so in the game the reduction never exceeds 1/256 circle. Checked, the
  product is computed without overflow: at speed the front wheels turn less (held key at 200 km/h: 15 instead
  of 27.5 units), the car scrubs less speed, the lateral limit (`lat_max`) is reached all the same. Off =
  the game.
- "Enhanced: keyboard steering × 2" = the patch option `steer=2` (PBS `0x300` × 2).
- "Enhanced: fine analog steering" = the patch option `analog` (angle interpolated inside each joystick step).

Skid marks follow the game's condition (`0x671dc`): per axle, slide amount (`+0x405/+0x409`) ≥ 60 with axle
flag 1 or 2. On a flat road that is mainly locked-wheel braking (brake pedal > 245) and real slides; cornering
at the grip limit and full-throttle starts leave none. Drawing (NFSSE Reloaded): per wheel a continuous strip in the
tyre's width under the centre of the drawn tyre's contact patch (wheel centre of the car model, half a tyre
width inboard; without a model the old box's axles), laid on the drawn (interpolated) body, so it ends under
the tyre, never ahead of it; the steered front wheels' offset is ignored. Constants `SKID_*` in `main.gd`.
"Squeal" in the HUD is the squeal condition of
`0x41709` (no sound attached).

## Tracks

The track selector under the car list switches between "Test ground" (flat ground) and every track found in
`tracks/<T>/`. Track data is EA data: `tracks/` is ignored by git, keep it that way. A track
needs the first file, the others are optional. All of them are made by `build_assets.py` (steps `road`, `glb`,
`horizon`, `anim`; sources and single commands in [ASSETS.md](ASSETS.md)):

- `<T>_road.json`: the "virtual road" of the game's track file, the only track data the car physics reads
  (toolkit/docs/FORMATS.md "TRI track files"). Required.

- `<T>.glb`: the visual model, optional (without it only the debug lines of the road are drawn). Made with
  AndyGura's [nfs-resources-converter](https://github.com/AndyGura/nfs-resources-converter) and Blender (OBJ
  imported with Forward X, Up Z, exported as glTF binary with the textures embedded). Godot imports
  the glb when the project is opened in the editor; without the import it is read at run time.
  The converter's glb marks all materials opaque, so at load every material whose texture has alpha (the
  roadside objects) is switched to alpha scissor (threshold 0.5, no backface culling). Every material also
  gets specular 0 (the glb asks for it with `KHR_materials_specular`, which Godot's importer ignores: the
  ground mirrored the sky at grazing angles) and anisotropic filtering (16×, `project.godot`).

- `<T>_horizon.png` and `<T>_horizon.json`: the game's horizon picture, optional (without it the track
  keeps the procedural sky of the test ground). `T01`, `M01` and `R01` are the colour variants of a track;
  the exports use `R01` (TR5: `M01`). It is shown as a sky panorama without parallax, mapped as the game does it (toolkit/docs/EXE.md "Horizon"):
  640 px = 180° of heading, image x 0 at the track's start direction, above and below the picture its
  first and last pixel colour. The height of the picture in degrees depends on the view's field of view
  (the game draws 2 screen rows per picture row): 96° across 640 px in the chase views, 85° in the cockpit
  (`_set_horizon_scale` in `main.gd`, toolkit/docs/EXE.md "Camera"). The mirror shares the main view's value.
  The circuits TR1-TR7 draw the picture on a 3D ring instead and ignore the JSON's `horizon_row`: image rows
  1 ... h-2 always cover 2 × 112 screen rows of 480, from 112 − lo above the horizon line to 112 + lo below it,
  with lo from the EXE's horizon table (`HORIZON_RING_LO` in `main.gd`; `ring_lo`/`ring_hi` in the JSON override
  it). `verify/horizon.gd` checks that every track with a picture sets it as the sky, across the horizon line.

- `<T>_anim.json` and `<T>_anim_<slot>.png`: the frames of the animated roadside props, optional (without them
  every prop shows the glb's single frame). Made from the FAM variant the glb's textures match (`R01`, or
  `ETRACKFM/<T>_001.FAM` where there is no `R01`, e.g. TR5). As in the game (toolkit/docs/EXE.md "Animated props", `0x595f6`): a prop description with flag bit 2 shows
  frame `(clock / delay) % frames`, clock = the 60 Hz race clock (`race_start.gd` `clock`), one clock for all,
  so every prop of a description flips together. Per description one copy of the glb material goes on all its
  planes and their sun-shadow copies (the shadow follows the frame's outline; knocked-over props keep animating
  like in the game); a frame change is one texture swap per description. Game panel "Animated props" (default on,
  `--staticprops` off = the glb's first frame as before). Tracks with animated props: AL1 (locomotive), TR1 (fan),
  TR2 (flags, fountain), TR3 (waterfalls, spray), TR4 (neon signs, lights, burning barrels), TR6 (water), TR7
  (foundry sparks, pouring metal, chevron sign); none on the other open roads and on TR5.
  `verify/prop_anim.gd --check` lists them per track and checks frames, materials and the frame by the clock.

The physics runs in the coordinates of the TRI file with x negated (`track_road.gd`): the game's velocity has
this axis too, and it makes the frame right-handed. The glb holds TRI (x, y, z) as (−z, y, −x), so it only
gets a fixed turn of +90° about the y axis; every road node of AL1 then has a terrain vertex within 1.4 cm.
"Show virtual road" draws the road centre (white), the verges (yellow) and the walls (red) over the model.
The HUD shows the segment (car `+0x48`), the offset from the road centre, the surface, the grip bonus and the
position in TRI coordinates. `-- --track=AL1` on the command line starts on a track.

From the EXE (toolkit/docs/EXE.md "Car physics"), active on a track:

- Segment tracking as in `0x4f534` (nearest midpoint of two nodes, one step at a time).
- Road assist `0x41147`: for the position update the across-road part of the velocity shrinks by 1/2^k and
  is added along the road, k from the speed tables (the rally mode has its own).
- Grip bonus `0x4071c` on both axles and on the lateral limit: slope change to the next node × speed (grip in
  compressions, less over crests) and |roll| × speed. AL1 has almost no bank, so there it is the slope term.
- Shoulders `0x40230`: beyond the verge the shoulder surface applies, per track as `0x3f364` fills the surface
  table; AL1 uses the default set (grip 0.797, drag × 15, rolling 0.35). Emulated on AL1: the car loses speed on
  the shoulder like in the EXE (coasting about 15 km/h per second, full throttle just holds 100 km/h).
- Walls `0x40461`: at the barrier distance minus the car's half extent the car is moved back, loses speed
  and is turned away from the wall; no upward speed after a wall hit. The body shakes (pitch and roll, from
  the game's shake table) by the speed across the road, up to 14°; a landing after a long jump shakes the pitch.
- Roadside objects `0x1ebf4`: a prop of the car's node whose foot lies inside the car's rectangle is knocked
  over: sound slot 33 and the sprite lies flat on the ground until the next reset. The car itself is not
  affected (as in the game). Only signs can be reached: everything else stands behind the wall. Needs the road
  JSON from the current `toolkit/nfsse/tri.py export` (props) and the converter's glb (`prop_<i>` nodes).
- Vertical part `0x38808` on the road: height from the road plane of the segment, pitch and roll move 1/4 of
  the way per tick towards the plane (`0x3871c`, angles through the game's atan table), the vertical speed is
  the road's rise along the car's velocity. The pitch gives the **slope force** g × sin(pitch), downhill in
  full, uphill (while climbing) only 0.15 of it. The car body is drawn with this height, pitch and roll.
- Gravity (1.5 g), jumps and landing (`0x38808`): the height advances like the position (× 1.25); more than
  0.25 m above the road the car is airborne: no axle forces, clutch open, the nose drops and the roll grows
  with the air time; landing snaps pitch and roll to the road after more than 10 ticks and bounces after more
  than 20. AL1 at full throttle with a simple driver: three jumps in the first 40 s (airtimes 5–42 ticks, up to
  3.5 m), 10 over the whole track (2080 nodes in 219 s, never below the road, no NaN); none below 50 m/s.
  Compared with the EXE from the same start states: the same airtimes within one tick, heights within 0.07 m.
- Heading pull while rolled more than 3 units (`0x41565`).
- Compared with the EXE in an emulator on AL1 (same driver logic on both sides, which follows the road): full
  throttle for 29 s / 1.6 km, coasting downhill and uphill, part throttle: speed within 0.4 m/s over 8 s,
  within 1 m/s over 29 s; height, pitch and slope force follow.

Simplified or missing:

- Landing: the sound (collision bank slot 37 with the vertical speed) and the camera effect of `[0x4ba24]` are
  not played or drawn; `landing` / `land_shake` in car_model.gd carry them.
- Body roll and dive from acceleration are not shown (the game has none either).
- The resistance /8 while rolled more than 10 units (`0x3f316`, only when `[0x4da12]` > 2) is left out.
- Very small steering angles (below about 1 unit) turn the car 15–30 % more than in the game (the game's
  slip angle is quantised to 1/1024 circle); found on AL1, not corrected.
- Crash mode (`crash_body.gd`, `car_model.gd` "crash mode"; checked by emulation: `verify/emu/crash.py`): from
  24 m/s across the road at over 35 m/s (34 / 45 in mode M) a wall hit switches the car to the game's rigid-body
  crash mode (car mode 4). The body starts from the car (position raised by half its height, velocity, yaw rate,
  heading / roll / pitch) and gets a kick on its angular velocity from the speed into the wall and the angle to it
  (`0x78204`). Each tick (`0x1cfe0`) it falls and flies (`0x2c9c0`) and bounces (`0x2a334` / `0x2a918`: restitution
  0.45, friction 0.8, in the game's 1/256 cuts) off the road plane, the crash wall on the side of its centre
  (barrier + 1 m, + 3.25 m where the node has a fence type; bridges + 1 m) and in tunnels (node mode 4) a ceiling
  7 road heights up. A countdown of 300 ticks runs faster while the body is slow and lies flat; the car drives on
  when it is slow, upright and faces along the road (`0x1ceb4`, in N), else it is put back standing in the middle
  of the first lane right of the centre line when the countdown runs out (`0x1d8a8`). The car mesh follows the
  body; the cockpit and in-car views switch to the chase view while it crashes (the game's camera `[0x65c98]` =
  60), with the camera kept level. Body sizes, mass and inertia come from the car's PDN: a car JSON's `"crash"`
  entry (`{"half": [x, y, z], "mass": m, "inertia": i}`, no exporter yet) or else the 3D model's box with mass 1,
  inertia 2. Compared with the EXE (14 wall hits on AL1, the body started from the EXE's or from Reloaded's own
  trigger): the trigger and kick are exact, the body agrees within millimetres for ~10 ticks, then the tumbling
  parts (a 1/65536 difference flips one of the 1/256 cuts) and 25 of 28 runs end the same way (drive on / put
  back). Not ported: the impact sound, the traffic check, other cars in mode 4, the crash camera itself.
- Props: the hit rectangle is the 3D model's box as in the game (`0x1ee80`: ± half the full x and z extents of
  the model about the car's origin; from the `cfm.py` export, Viper 4.52 × 1.92 m); the PBS length and width only
  without a model export. The check only runs outside the lanes, with the car's offset from the road centre standing in for the game's
  `+0x80` (assumed). The knocked-over sign is drawn 3 cm above its foot point (against z-fighting); the second
  sprite of a two-sided bitmap is turned the same way (not checked against the game).
- Node modes (TRI node byte +7; table and EXE sites in `track_modes.gd`): nothing in the physics, the walls or
  the camera reads them, so every node type drives alike. The game uses them for the sound (tunnel, bridge,
  roadside loop; ported), the track geometry (tunnel roofs, galleries: already in the converter's glb), the
  rear-view mirror's background (grey in tunnels of type 4, 7, 9, dark green under the CL3 redwoods; ported) and
  the walls of its crash mode (ported: bridges, mode 5, use the near crash wall; the ceiling in mode 4).
- Ends of the open roads (`race_end.gd`, from `0x10180` / `0x5162c`; only with the race simulation on, see
  "Command line" above): the finish line is 181 nodes before the end
  (45 blocks). Past it, and when rolling back below segment 12 (the car is also held at z >= 18 m there), the game
  takes the car over: throttle off, handbrake, full lock 6 ticks one way and then the other until the car stands
  across the road, then brake 250 with the steering following the slide until it stops. NFSSE Reloaded does the
  same (with the handbrake); the car stops about 160 nodes before the end (AL1 at 237 km/h: turned across the road
  in 35 ticks, stopped after 8.1 s, no crash). The HUD shows "NOT RACING (start area)" / "FINISHED"; R resets to the start. Should a
  car still leave the road data (race simulation off, or the turn fails), NFSSE Reloaded puts it back at the start
  once it is 2 m past the last node or behind node 0 along the road, or 10 m below the road (the game has no road
  there: its block loader waits for a key past the end of the data). Circuits have no ends.
- Not ported: downforce, traffic, car-to-car crashes (documented in toolkit/docs/EXE.md), laps on the circuits
  (they never finish).
- The start position is node 18 in the right lane (taken from the converter's notes, not from the EXE).

### Collision data in Blender

`python3 toolkit/nfsse/collision_glb.py [TR1 ...]` writes `analysis/<T>_collision.glb` (ignored: EA-derived) from the
road JSON: what the physics tests, every segment straight along its own node as `0x40230` does it. Barrier
ribbons 1 m high (orange = wall type 0, yellow = other types), red strips where the car's centre is stopped
(barrier − 0.96 m), white verge lines, the node line coloured by node mode, empties `seg_<n>` every 10 nodes,
red boxes `prop_<i>_hit` = the car-centre area that knocks a prop over (grey: outside the barriers), magenta
poles `WRAP_<seg>_bank<deg>` at the heading wraps that cause the phantom collision (TODO.md).
In Blender: File > Import > glTF 2.0 the converter's `tracks/<T>/<T>.glb`, then `analysis/<T>_collision.glb`,
both with the default options: they line up (same frame, no transform needed). Viewport shading: Solid, Color =
Material shows the colours; prop indices and lateral offsets are custom properties of the box objects.
Check in Godot: `Godot --path . -s res://verify/collision_overlay.gd -- --track=TR4 --seg=713` (screenshot
into `analysis/`). `python3 toolkit/nfsse/track_anomalies.py --spots` ranks the data anomalies per track
(`analysis/<T>_anomalies.txt`); `verify/phantom_drive.gd` drives the circuits and logs every push with its source.

## Light and camera

The game draws its textures unlit. NFSSE Reloaded keeps a sun with shadows, balanced so that a lit, level
surface shows about the texture's own colour (sun 0.8 at 50° elevation + neutral white ambient 0.4), with a
linear tonemapper at exposure 1: no filmic or AgX desaturation, and the horizon picture passes through
unchanged like the track. Shadows keep the ambient part (40 %). The sun's shadow uses small biases (0.02 m,
normal bias 0.5) with sharp near splits, so the car's shadow meets the tyres (Godot's defaults 0.1 / 2.0 over
100 m left a visible gap). Values at the top of `main.gd`.

Shadow distance (game panel slider "Shadow distance", 80 ... 500 m, default 110 (the author's choice, 2026-12-04; was 350); `--shadowdist=<m>`): up to 80 m
(the old range) a rolling shadow edge ran ahead of the car along rock walls (CL1 1600, CL2). The four splits and the
fade scale with the distance d so that 80 m gives the old values exactly: split i in m = (old split at 80 m) ×
(d / 80) ^ (0.5, 0.6, 0.72), fade start = 1 - 16 m / d (the last 16 m fade out, Godot's 0.8 at 80 m). 80 m: 4.8 /
14.4 / 36 m; 110 m (default): 5.6 / 17.4 / 45.6 m, fade from 94 m; 350 m: 10 / 35 / 104 m, fade from 334 m; 500 m: 12 / 43 / 135 m. The shadow atlas is 8192 (project.godot,
`directional_shadow/size`; 16-bit depth, 128 MB instead of 32 MB): at 4096 the car's shadow edge was visibly jagged
at 350 m, at 8192 it matches the old 80 m / 4096 look (and at 80 m it is a little finer than before). Biases
unchanged: no acne in the far splits (CL1, CL3, AL1 segment 1405, softness 0 / 1 / 2 and hard), no peter-panning.
Cost (M4 Pro, 1600×900): video memory +97 MB (240 -> 338 MB); at the 120 Hz cap no frame-time difference, uncapped
(`--print-fps`, noisy) roughly 300 -> 260 ... 285 FPS in the chase view (about +0.3 ... 0.5 ms), cockpit 140 -> 135.

Soft shadows (game panel checkbox "Soft shadows" with a softness slider and the row "Sun angle", default on;
`--hardshadows` / `--softness=<k>` / `--sunangle=<deg>`): Godot's High shadow filter (`soft_shadow_filter_quality` in project.godot, switched at run time
with `RenderingServer.directional_soft_shadow_filter_set_quality`), shadow blur 1.5 × softness 1.5 = 2.25 and a sun angle of 0.39° (defaults: the author's choice, 2026-12-04; were
softness 1 and 0.02°),
so the edges get softer with the distance from the caster (PCSS) while the car's shadow stays dark at the tyres.
The softness slider scales only the blur (0 ... 2 ×, default 1.5); the sun angle is set directly with its own slider
(0 ... 1°, step 0.01, default 0.39°; greyed out with soft shadows off). Godot's directional PCSS widens far more than a real sun would: at
0.1° the car's shadow is already a faint smudge, at 0.3 ... 0.6° it disappears (that was mostly the bug below). Godot
multiplies the depth bias by the blur (at blur 0 even a bias of 1.0 left acne): with the plain 0.02 m bias a small
softness gave the road concentric moiré rings (it shadowed itself). Below blur 0.5 the bias is raised so that bias ×
blur stays at the hard values' 0.01 m, and the blur stays at least 0.05 (softness 0 = sharpest without acne); from
softness 1/3 up the bias is the plain 0.02 m. Checked at softness 0 / 0.5 / 1 / 2 and off: no acne on flat road or
on AL1's steepest stretch (segment 1405, about 20°), chase and cockpit, and the car's shadow still meets the tyres. Off = the old values exactly
(Godot's default filter Soft Low, blur 0.5, angle 0). Cost: about 0.4 ms per frame in one short run (AL1 chase

Godot 4.5 bug in the directional PCSS (found on TR3, 2026-12-04: the car's shadow sharp at the start, ever softer
up the hill with the same gap to the road): the shader's blocker search radius is (range_pos - range_begin) ×
tan(angle) with range_pos in view space but range_begin (the cascade's near plane, `renderer_scene_cull.cpp`) in world
space, so the radius is |C + z·cam| × tan(angle) instead of C × tan(angle) (C = distance from the cascade's near plane,
about 30 m for the car in the chase view; z·cam = the camera's world position along the sun axis). The softness grew
with the distance from the world origin along the sun (TR3 start ≈ 0 m, segment 300 ≈ 855 m: the shadow gone), not
with height as such. Shown by moving the whole scene 800 m along the sun axis: without correction shadow/lit 0.78 ->
0.93, with it the two images are the same. `_sun_softness` (every frame) hands Godot an angle with tan(a') =
tan(angle) × 100 m / |C + z·cam| (`SUN_SOFT_REF_M`; C computed as Godot does for the cascade that holds the car):
the panel's angle now means the same everywhere, as Godot draws it 100 m from the near plane. Left over: shadows in
the far cascades are a little sharper than near ones (their C is larger); a full fix needs Godot's shader.
view, 1600×900).

Roadside bitmaps (trees, signs, lamps; TRI type 4) are single flat planes, so a plane standing edge-on to the
fixed sun cast only a thin line: which ones had a shadow depended on the road's direction (CL1: a fifth of them
nearly edge-on, e.g. every palm and lamp along CL1 segment 450). Each one now casts its shadow from a copy turned
about its vertical centre line to face the sun (shadows only, hidden while the prop lies knocked over); the visible
plane casts none, and its material receives none (the crossing copy would shade half of it; so the car's shadow
does not fall on signs either). Two-sided bitmaps (type 6, two planes at right angles) and 3D models are unchanged.

Tunnels (node modes 4, 7, 9, 12, 13): the scene light is not changed there. The sun's shadow of the tunnel roof
darkens the road by itself, so a tunnel is darker than the game's unlit drawing (on purpose; the earlier tunnel light
that faded the sun out and lifted the ambient to the texture's own colour is switched off in `_tunnel_light`). What
still follows the tunnel is the car's look (the made-up tunnel reflection, see "Car materials"), weighted by the length
of the run of tunnel nodes (`TrackModes.tunnel_weights`): none up to 60 m, full from 150 m, so short covered stretches
(TR1's gantries and rock arches, the TR2 / TR5 / TR7 / CY arches) keep the normal look.

The camera selector under the track list offers the game's four race views (key `C` cycles them) and the old
NFSSE Reloaded camera (`-- --cam=0..4` on the command line; 3 is the default). From the EXE (toolkit/docs/EXE.md "Camera";
read from the code, not compared in the game):

- Mode 2 ("chase, near"): 1.7 m up, 4.0 m behind the car's origin; mode 3 ("chase, far"): 2.8 m up, 6.2 m behind.
- The offset turns with the car's pitch and roll and with a camera heading that follows the car's heading by
  1/8 per update. The camera looks along that heading, pitched 1.25 × the car's pitch and rolled with the
  car: no look-at point, so on a level road the horizon is on the projection centre: row 224 of 480 (the
  game's 3D window is rows 32 ... 416), 47 % from the top, not the middle.
- On slopes the camera rises behind the car downhill and drops uphill; it stays between the track's walls.
- Field of view 96° across the width of the 4:3 screen; NFSSE Reloaded keeps its vertical angle (79.6°), so a
  wide window shows more at the sides. The projection centre is placed with an off-centre frustum
  (`_game_projection`).

Not in the game: the "Camera pan" slider (-180° ... +180°, 0 = the game's camera; `--pan=<deg>`) orbits the chase
views (modes 2, 3 and the old NFSSE Reloaded camera) around the car: offset and view heading turn together about the
vertical, so the car keeps its place in the frame; positive = counter-clockwise seen from above (the camera swings
out to the car's right). Distance, height, easing, slope term (scaled by the cosine of the pan) and the wall
clamp work as before. The cockpit and in-car views ignore it.

Not confirmed: whether the game updates the camera per physics tick or per drawn frame (NFSSE Reloaded eases
per 30 Hz tick), and that the car's origin is on the road surface (NFSSE Reloaded's is; the 3D models support it: their tyres end
2.3 cm below the origin).

Not in the game: the horizon picture's top rows fade into the sky colour over `HORIZON_TOP_FADE_DEG` (4°).
The game draws the rows flat, so its top edge is straight; mapped onto constant elevations it would show as a
hard arc in a wide view.

## Car model

`car_mesh.gd` builds the game's high- and low-poly model of the selected car (`<CAR>.CFM`, read by our own
`toolkit/nfsse/cfm.py`; format in toolkit/docs/FORMATS.md "Car models", the game's use in toolkit/docs/EXE.md "Car model") at run time;
a car change loads its model. From the data and the EXE:

- Scale 1/128 m per model unit (the game's box loader `0x65160` shifts the units `<< 9` into world 16.16):
  the Viper is 1.92 m wide (= PBS width) and 4.52 m long (PBS 4.45). Game axes x right, y up, z forward; x is
  negated like the TRI data. The model's origin is the car's origin on the road (the tyres reach 2.3 cm below
  it), placed with the body's transform as before (heading, pitch, roll, height).
- Textures: in the game unshaded (their shading is painted in, the game draws them unlit; NFSSE Reloaded lights
  them per material, see "Car materials" below, switchable back to the game's look), `!PAL` palette, index 255 by
  alpha scissor; backfaces culled, two-sided polygons twice.
- Tail lights: the pixels of palette index 254 get the car type's colour from the EXE's table, the lit one while
  the brake pedal is above 10 (`0x66921`), as in the game.
- Wheels: four nodes on the tyre quads' axles (labels `lt_frnt` ...); all of them roll, the front ones steer (see
  below). What is drawn there is modernised (below); the game draws two flat discs per wheel over the body.
- Body lean (`0x66dd9`): the game draws the whole model, wheels included, with pitch + lean `+0x369` and roll + ¾ of
  lean `+0x365` (`car.lean_*`, 30 Hz steps, not interpolated); braking dips the nose, a left turn rolls it to the
  right. Read from the code, the signs follow NFSSE Reloaded's convention (game angles negated); not compared with the
  game. Here that pose drives the suspension below (modernisation).
- Low-poly model: drawn when the car origin is more than 50 m in front of the camera (camera-space depth, `0x66d08`;
  never for car slot 2, the police). The chase views are nearer, so the player's car shows it only from far away.

Not as in the game (modernisation, see toolkit/docs/EXE.md "Car model" for what the game does):

- Steered front wheels: NFSSE Reloaded deliberately turns both front wheels in every view by the angle the physics
  gives the front axle (`car.steer_eff`, `0x40e05`: incl. × 1.5 slowly, the speed term and "Fix steering
  overflow"; keys held: 40.5 units = 57° standing, 26.8 = 38° at 140 km/h), drawn at most 35° (a real car's lock), about the kingpin. The game
  turns only the wheel on the camera's side, none while the camera is within 14° of the car's axis, by steering
  `+0x18` / 32 × the morph's own turn (`0x6634c`, Viper 26.6° / 29.1°: 22° at the keyboard's 27 units), blending
  the morph's vertices. Here they turn about a kingpin halfway into the 3D tyre's width (below).
- Rolling wheels: the game swaps four tyre pictures by speed (standing, two alternating, blurred above
  30 m/s). Here the standing picture `tire1` turns for real, angle += v / r × dt with r = the drawn tyre's radius
  (half the tyre quad's height, `roll_radius` in the export: Viper 45 units = 0.35 m; the physics keeps PBS `0x60`,
  0.28 m). v = road speed `+0x68` for free wheels, the engine's road speed `+0x6c` for the driven axle (higher while
  the wheels spin), 0 while the axle locks (`0x3f56c`, `car.locked_f/r`); in the air the wheels keep turning. While
  the turn per drawn frame goes from 20° to 40° (wagon-wheel effect from 60° for three spokes, 36° for five) the
  picture fades into the blurred `tire4`: at 60 fps and r = 0.35 m from 27 to 53 km/h. Visual only.
- Not drawn: the police lights (palette 250 ... 253; the export keeps them as `<shape>_cop.png` masks), the engine
  smoke point. The game's far limit (no car beyond 180 m depth) is left to Godot's culling.
- The F512TR's tail strip has a texture slot `red` without a picture; drawn flat in its tail light colour
  (assumed).
- 3D tyres instead of the game's two flat discs (the tyre quad with the rim picture and the dark `circ` disc
  further in, both not drawn): a 32-sided cylinder of the drawn radius (`roll_radius`). Outer face = the tyre
  picture with the quad's own (y, z) → uv mapping, inner face the same picture × 0.45 (mirrored, as seen from
  inside), tread in the picture's rubber colour (mean of its outer ring) with fine grooves and a little shading by
  the normal; transparent picture pixels inside the disc show that rubber colour. Outer face where the game's
  quad is. Width = the real car's stock tyre section width of the time, front / rear (`TYRE_WIDTH`, e.g. Viper
  0.275 / 0.335 m, NSX 0.205 / 0.225), 0.24 m for other cars; the `circ` discs (0.24 ... 0.41 m inboard) follow
  the same front/rear proportions but are too deep for most cars. The front wheels turn about a kingpin halfway
  into the tyre's width.
- Wheel arches and wells instead of the game's "tyres always over the body" (render group `outside`): the body
  sides run flat through the wheels with the arch only painted dark. Per wheel a tube along x is cut out of the
  body by its shader (every body pixel inside it is discarded: the side panel, the underside, the `shad` strip) and
  closed by a dark liner (faces visible from inside only), so the tyre sits in real depth with plain depth
  testing. Tube cross-section: within r + 4 cm of the wheel centre along the car, up to the circle of that radius
  but at most 1.2 cm below the body's lowest upward-facing surface above it (vertical rays through the body
  triangles, 24 points along × 8 across the tube), front and rear wall down to the body's underside there (rays
  down). The tube runs from the body side inboard as deep as the tyre reaches at 35° lock + 4 cm; the liner's
  outer edge follows the body side (horizontal rays). Derived from the geometry, not from the painted arch
  (black cars, dark windows). The tyre quads reach the fender top (Viper: tyre top 87 units, fender edge 85 ...
  90), so a sliver of tyre shows above the fender line at some angles, as in the game.
- Suspension (visual pseudo-sim): the wheels stay on the road; only the sprung part (body and well liners, so the
  arch cut-out moves with the body) pitches and rolls, about the wheel centres' mean height halfway between the
  axles. The game's lean (above) is the target of a damped spring per axis (pitch, roll), stepped exactly per
  drawn frame: 1.7 Hz, damping ratio 0.55 (about 13 % overshoot, a small rebound after braking). The body is
  raised 1.75 cm (the game's tyres touch the fenders: no room to compress otherwise). Per wheel the body above the
  tyre top may come down by 1.75 cm + the measured gap between tyre and body (vertical rays; the smaller side of
  the axle; Viper front 3.2 cm, MRX7 7 ... 8 cm, most others 0) and rise by 5 cm; beyond that the pose is scaled
  back (bump stop). In practice about 0.8° pitch (Viper braking 1.6°, its front gap) and 0.8 ... 1° roll; the game's targets reach 1.6 ... 2.3° braking,
  1.5° accelerating, 3.5° roll. The low-poly model turns as a whole about the same pivot. Trace:
  `verify/suspension.gd` (prints, no check).
- Heave (visual pseudo-sim, car_mesh.gd `HEAVE_HZ`): the body's height relative to the wheels is a damped spring of
  its own (1.8 Hz, damping ratio 0.4). The body stays where the physics puts it. Above the road plane (drawn
  clearance > 5 mm, `car.render_clearance()`) the target is 4 cm of droop: the wheels hang down below the body (the
  tyre top stays inside the arch), never below the road, so on the way down the tyres touch first and the body
  closes the gap. On the road the target is 0 and the wheels stay on it. Landing: the spring's first swing
  compresses by 0.004 × the fastest descent relative to the road since the apex (AL1: small hops 0.3 ... 3 m/s,
  the long jumps 13 ... 14 m/s), then it rebounds; the game's pitch snap on landings after more than 10 ticks
  kicks the pitch spring by 0.3 × the snap (nose first: front deeper). Travel per wheel holds for heave, pitch and
  roll together: the pose is limited first, the heave gets what is left (bump stop), so the acceleration squat
  already uses most of the rear's 1.75 cm on a full-throttle landing. The game's bounce after long jumps lifts the
  car again one frame after the touchdown, so most of that compression happens in the air. Trace:
  `verify/heave.gd` (AL1 jumps, prints, no check).

### Car materials (lit car, reflections)

Not in the game (modernisation). The game draws the car unlit; NFSSE Reloaded lights it like the track (sun,
sun shadows of the track and of the car itself, ambient, tunnel light) and gives each part of it its own material.

- Material maps: the models are split only by texture, and paint, windows, black trim and lamps are painted into
  the same pictures, so `materials/<CAR>.json` (in the repository: no game pixels, only class letters and UV
  shapes) gives every texel a class: paint, glass, trim (black plastic, grilles, underside), chrome (chrome,
  headlights), rubber, light (lamp lenses). Format: toolkit/docs/FORMATS.md "Car material maps". At load each
  texture's entry is rasterised into a class-id texture of the texture's size (nearest). Written by
  `python3 toolkit/nfsse/car_materials.py suggest cars/model/<CAR> materials/<CAR>.json` (colour heuristic: near
  black = trim, grey = glass (darker grey = trim), bright grey = chrome, saturated red/orange/yellow away from the
  paint colour and the tail-light texels = light, the rest paint; white, silver and black cars by the grey value of
  the paint) and corrected by hand: `regions` (rectangles or polygons in UV or, with `"px": true`, in texels) are
  painted over the heuristic grid; the grid letters can be edited too. `car_materials.py preview` writes the
  textures with the classes tinted in, `check` validates a map.
  State: F512TR and DVIPER hand-corrected (windscreens, side and rear windows, headlights, exhausts, vents,
  number plates); ANSX, CZR1, LDIABL, P911 rebuilt paint-first (the artists shaded
  the lower body darker, which the heuristic took for trim or glass): the grid keeps only the heuristic's lights,
  everything else is paint, and regions on the model's own quads carve out windows (glass), intakes, grilles,
  number plates and the Diablo's engine-cover louvres (trim), headlights / exhausts (chrome), lamp lenses (light)
  and on the low-poly side textures the painted wheels (rubber); MRX7, TRAFFC, TSUPRA are the heuristic's
  proposal, not checked by hand. A car without a map
  is drawn as paint everywhere (lit, with the paint values).
- Shaders: `BODY_LIT_SHADER` / `TYRE_LIT_SHADER` use Godot's standard lighting (sun, its shadows with the
  soft-shadow and shadow-distance settings, ambient, environment radiance), so a level, sunlit surface shows the
  texture's own colour (sun × sin(elevation) + ambient ≈ 1, as on the track) and faces turned away from the sun
  the ambient only. The model has no normals: per corner the area-weighted mean of the face normals at that
  position within 40° (`CREASE_DEG`). No self-shadow acne with the sun's biases (roof, rear deck, wings checked).
  Wheel wells, tyre blur, grooves and the brake lights work as before; lit brake-light texels also glow a little
  (`TAIL_GLOW`), so they stay red in a shadow.
- Per class (`MAT_PARAMS`): paint = a smooth base (roughness 0) whose reflection is the clear coat (strength 1;
  details below); glass = smooth, Fresnel reflection; trim and rubber = matt; chrome = metallic (reflection tinted
  by the texture); light = smooth plastic. Tyres: rubber matt, the rim's light grey texels a little metallic.
- Clear coat (paint): not Godot's CLEARCOAT (it reflects only the sky cubemap, is replaced inside the "Reflect
  scenery" probe by the probe's result, Godot 4.5 `scene_forward_clustered.glsl`, and cannot be made weaker than
  1 × the LDR sky). The coat rides on the paint's own specular path, which Godot feeds with the probe (the scenery:
  trees, signs, rock walls, tunnel walls, and the sky behind them) or, with "Reflect scenery" off, with the sky's
  radiance cubemap. Godot's reflectance there is f0 + (f90 − f0) × the environment BRDF's Fresnel part with
  f90 = clamp(50 f0); the shader sets f0 = `COAT_SKY_GAIN` (0.35) × coat × reflection strength / 50 (SPECULAR =
  √(f0 / 0.16)), so the reflection goes from 0.7 % head-on to 35 % at grazing angles; its sharpness is the paint's
  roughness ("Paint roughness", default 0). The base colour × (1 − that reflectance). Gain below 1 because the
  scene is balanced so that a sunlit white surface is 1.0 and the LDR sky picture is just as bright; the real sky is
  several times darker, and at 1 × the paint looked like chrome (orange / silver-grey on TR1 / TR6 / TR3,
  2026-12-04). Plus a sun glint (emission): a gaussian lobe of `COAT_SUN_SIZE` (0.06 rad) around the sun's mirror
  direction, peak `COAT_SUN_GLINT` (3) × the sun's colour and energy, Fresnel-weighted, faded out on faces turned
  from the sun; not shadowed (emission has no shadow map), so under a tree or bridge it stays. With the probe off
  the coat reflects the cubemap's colour below the horizon picture (its bottom colour, the sea on the coast
  tracks) at grazing angles on the lower sides; the probe shows the real ground.
- Reflections: the horizon panorama is a sky shader, and Godot renders the sky into its radiance cubemap, so paint,
  glass and chrome reflect the track's own sky and horizon. "Reflect scenery" (default on, `--noscenery`): a
  ReflectionProbe that follows the car and renders the track around it about 30 times a second (`PROBE_HZ`): it is
  top level and stays where it was rendered; on a due frame it moves to the car in `UPDATE_ALWAYS` (all six faces at
  once), on the other frames it rests in `UPDATE_ONCE` (nothing to redraw). The car is on its own render layer (20),
  which the probe does not render and which alone receives its reflection. In tunnels without the probe the sky
  reflection fades out with the sun (the sky must not shine on a car in a tunnel); with the probe the reflection
  stays (the probe sees the tunnel), only the sun glint fades.
- Tunnel look (part of "Car materials"): by the same amount (`set_daylight`, i.e. `TrackModes.tunnel_amount` with
  its portal ramps; arches below 60 m none) the lit shaders reflect a made-up tunnel instead (`TUNNEL_LOOK`,
  `TUNNEL_GLSL` in `car_mesh.gd`): dark walls and a row of warm ceiling lamps 3.5 m above the car every 7 m, so lamp
  glints run over paint, glass and rims while driving; per class with its own Fresnel and roughness, × the
  reflection strength, added as emission; plus a soft top-down shade of the ambient (down-facing faces −30 %), so
  the shape reads under the flat tunnel ambient. Only the car's materials: track, props and sky unchanged; outside
  the tunnels the shaders give the same pixels as before (checked on CL1).
- Game panel: "Car materials" (default on; off = the old unlit shaders, pixel-identical to before: checked with
  screenshots on CL1, AL1, CL3, both cars, chase near and far; again after the clear coat change on CL1), "Reflect
  scenery", "Reflections × k" slider (0 ... 2, scales specular, the clear coat, metallic and the sun glint),
  "Coat" (0 ... 1, the paint's clear coat strength) and "Paint roughness" (0 ... 1, the sharpness of the paint's
  reflection). Command line: `--nocarmat`, `--noscenery`, `--reflect=<k>`, `--coat=<k>`, `--roughness=<k>`, `--matview`
  (the classes in flat colours: paint blue, glass cyan, trim orange, chrome white, rubber brown, light magenta).
- Cost (M4 Pro, 1600×900, chase view, `--print-fps` = mean over frames 61 ... 900 of a `--shot` run, vsync off):
  car materials about +0.05 ... 0.1 ms (CL1 5.0 -> 5.1 ms, AL1 4.58 -> 4.63 ms), "Reflect scenery" about +0.5 ms
  more (CL1 5.5 ms, AL1 5.1 ms) when rendered every frame; at `PROBE_HZ` 30 (2026-12-04, CL1, three runs each):
  +0.10 ... 0.15 ms (5.23 ... 5.32 -> 5.38 ... 5.40 ms; every frame: 5.32 ... 5.37 -> 5.52 ... 5.61 ms).
- Check: `verify/car_materials.gd` (in `run_all.sh`): every exported car has a valid, complete map, each body
  material gets its class texture, the switch restores the unlit shaders.

## Cockpit view

Modes 0 and 1 sit in the car (mode 1 0.9 m up; mode 0 at the car's eye height, PBS `0x36c`, e.g. Viper
1.05 m, and 0.4 m to the left, the driver's seat) and move rigidly with the car's heading, pitch and roll; the
car body is hidden. The view angles get the game's offsets on top (`0x1378c`): the body lean from the
acceleration (pitch in full, roll half), the body shake after wall hits and landings against the body, and in
mode 0 a pitch shake: random up to 0.7° every frame on the gravel shoulder above 1 m/s, 0.7° up for a few ticks
after a long jump (`0x316af`). Mode 0 (fov 85) draws the dashboard of
`cockpit.gd` over the 3D view, mode 1 (fov 96) nothing. From the EXE (toolkit/docs/EXE.md "Cockpit view", read from
the code) and the cockpit archive:

- The 640×480 art at 4:3, centred and as large as the window allows, the strips beside it in a neutral
  colour (`BORDER_COLOR`); the 3D view's fov is fitted to the art, so the windows show what the game shows.
- Projection centre per car, high above the middle: row 240 + trunc((PBS `0x370` − 108) × 480 / 200) of the
  art (Viper: 164, 34 % from the top), so the road shows between horizon and hood as in the game.
- Steering wheel frames by the game's steering angle limits, with the covered tach and speedometer parts.
- Needles from the dial points (1024 rpm and 10 mph per point, stop at redline + 980 rpm), colour and width
  from the EXE's table; the digital speedometer of the Corvette and the Warrior.
- Gear lever animation along the gate (old gear, neutral row, new gear) during a gear change.
- Rear-view mirror: a second camera (fov 70 across the mirror) rendered into the mirror rectangle.
- A car change loads its dashboard.

Approximated or missing:

- The mirror camera sits at the driver's eye looking back, and its picture is mirrored left to right
  (assumed; the game's mirror matrix is not traced). It is drawn every frame.
- No police: the radar detector lights stay dark. The speedometer is always in mph (the dial's unit).
- The needles move in fractions of a pixel (the game snaps to whole pixels; the art is drawn larger here).
- The game's small head movements (pitch/roll offsets from the car and the shake on rough ground) are left
  out, and so is the transition mode 10 after the chase views.
- The top 32 rows of the art are transparent in the game too: the game's HUD bar goes there (`hud.gd`, see "Game
  HUD"). The game's key toggles and texts drawn into the cockpit are not ported.

`-- --seg=300` starts on segment 300 of the track; with `--shot=<png>` it drives straight for two seconds
and saves a screenshot after four. The car starts on the road plane (height, pitch and roll as at the race
start). `--stand` keeps it standing, `--speed=<km/h>` starts it at that speed, `--shotair=<n>` shoots after n
ticks in the air instead (`-1` = right after a landing; gives up after 600 frames). `--brake` brakes fully
from the start (no throttle) and shoots once the car is below 50 km/h, e.g. `--speed=150 --brake` for
locked-wheel skid marks.

## Game HUD

`hud.gd` draws the game's race HUD from the HUD archive (`MASKHI.FSH`, see "Setup") over the 3D view, fed from
the ported state. Read from the EXE (640×480 code path; addresses in the comments of `hud.gd`), not compared in
the game:

- The bar `stat` (32 rows) at the top in every view, with the label `segt` over its left half and `mile`
  (open roads) or `lap#` (circuits) and `head` ("/2") on the right. Values with the game's digit shapes at the
  game's positions: grey reference time, yellow race time mm:ss.t (circuits: the current lap), speed in mph
  (three red digits, leading zeros blank), gear (R, N, 1 ...), remaining distance in tenths of a mile (open
  roads: segments × 48 / 1600, rounded up) or lap / total laps, race position.
- Outside the cockpit view (modes 1 ... 3 and the old camera): the R&T tachometer bottom left, its red needle at
  425 + 600 × rpm / redline (1/1024 circle) from the tip to a quarter of the way to the centre; the map bottom
  right, heading-up around the node of the car's segment, 8 track units per pixel, every 16th node joined by
  white lines, the car as the ring `pos1`.
- Laid out like the cockpit art (640×480 scaled to the window height); on a window wider than 4:3 the bar's
  groups, the tachometer and the map are spread over the width as the Enhanced patch does it at 1024×768.
- HUD scale (Reloaded, slider in the game settings panel, `--hudscale=<0.4..1>`, default 0.65): the tachometer and
  the map are drawn at that fraction of the game's size, anchored at their outer bottom corner (tachometer bottom
  left, map bottom right), so they keep their distance to the window's edges. The bar and the start lights keep
  their size. 1.0 gives exactly the game's layout.
- Reloaded's debug overlay is shown at startup (`F3` cycles it: off, text + FPS line, with the frame-time graph),
  left aligned just below the bar (start lights included); with the HUD hidden (`F8`) or without the HUD art it moves
  up to the top left corner.

Approximated or missing:

- Without the race simulation the race clock starts at the reset and runs with the simulated time, and the bar
  is drawn from the start. With it, the game's race clock, start lights and bar timing (see "Race start").
- Grey reference time: open roads show none (the game: the record of the track section from its records
  table); circuits show the best lap of this run (assumed meaning of `[0x5c20c]`), not after a `--seg` start.
- Laps are counted here when the segment wraps; total laps fixed at 2 (the race setup is not ported); the game's
  four-second hold of the last lap time is left out.
- Distance: the finish segment (`[0x5c164]`) is taken as the last node of the road.
- Race position always 1 of 2 (`head`): no opponents. No split time (`splt`), no police, opponent dots or
  off-map arrows on the map, no time trial / other race modes (`[0x4b8cc]`, `[0x4da20]`), mph only.
- Where the map buffer lands on the screen is not traced: the board is drawn at its own position.
- What the game draws below its 640×384 window in the chase views (rows 416 ... 479) is not known; the
  tachometer and the map are drawn over the 3D view.

## Back to a PBS file

"Export JSON" writes `cars/<CAR>_tuned.json`. Build a PBS from it (RefPack packed, checksum fixed):

```
python3 toolkit/nfsse/pbs.py build cars/DVIPER_tuned.json DVIPER.PBS
```

Not tested in game yet: whether the game accepts a RefPack PBS, and how to make it load a PBS that is not
on the CD.

## Licence

- Code: [PolyForm Noncommercial License 1.0.0](LICENSE) (free for any noncommercial purpose).
- The project's own non-code assets (art, models, sounds made for this project): Creative Commons
  Attribution-NonCommercial-ShareAlike 4.0 International (CC BY-NC-SA 4.0), see [LICENSE-assets](LICENSE-assets).
- `toolkit/` is a separate repository with its own licences (MIT for code, CC BY 4.0 for the docs).
- Game data from Electronic Arts (car specs, tracks, textures, sounds, models, cockpits) is never included:
  bring your own game files and export them as described under "Setup" and "Tracks". The exports (`cars/`,
  `tracks/`) are ignored by git; do not commit them. The Need for Speed is a trademark of Electronic Arts; this
  project is not affiliated with or endorsed by Electronic Arts.

Contributions: see [CONTRIBUTING.md](CONTRIBUTING.md).
