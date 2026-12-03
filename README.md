# NFSSE physics sandbox (Godot 4.5, prototype)

Drive a car from the original PBS car specs on a flat test ground (oval, skidpad, slalom) or on a track of
the game, and tune its values live with sliders. The tuned values can be written back to a PBS file.

**Status:** `car_model.gd` is a floating point port of the game's car physics (EXE `0x408e0`, see
docs/EXE.md "Car physics"): 30 Hz ticks, world velocity, velocity-cancelling axle forces with the PBS grip
curves, friction circle, weight transfer, engine, rpm, wheelspin and automatic gearbox, drag and rolling
resistance, pedal rates, 1.25 position scale. Left out so far: ABS and traction control, the yaw controller
of the rally mode, collisions between cars. On a track the parts that read the track data are active as well
(see "Tracks").

The car model without a track was compared tick by tick with the EXE's own car update running in an emulator
(straight line, braking, steering, rally mode): speeds agree within 0.1 m/s, gear changes on the same tick.
Viper, full throttle from standstill, measured like the game's statistics (clock from 0.2 m/s, mph = m/s ×
2.24, quarter mile = 403 m of speedometer distance): 0–60 mph 4.9 s, 0–100 mph 10.8 s, quarter mile 13.4 s at
114 mph. The game on Rusty Springs: 4.8 s, 10.6 s, 13.2 s at 111 mph.

"Rallye-Modus" switches the global flag `[0x4dd2c]`: the game's rally cheat, off in a normal race. The
gearbox is the game's automatic (shift points from the PBS); there are no keys for manual shifting.

## Setup

The PBS files are on the CD only (`SIMDATA/CARSPECS`). They are EA data and stay out of the repo
(`sandbox/cars/` is ignored).

```
mkdir -p /tmp/nfsse-pbs && bsdtar -xf NFSSE.iso -C /tmp/nfsse-pbs SIMDATA/CARSPECS
python3 nfsse/pbs.py export /tmp/nfsse-pbs/SIMDATA/CARSPECS sandbox/cars
```

(or a mounted CD: `python3 nfsse/pbs.py export /Volumes/<CD>/SIMDATA/CARSPECS sandbox/cars`)

Then open `sandbox/` in Godot 4.5 and run it (F5).

Controls: arrows or WASD, `R` = reset, gamepad (left stick, triggers).

## Tracks

The track selector under the car list switches between "Testgelände" (flat ground) and every track found in
`sandbox/tracks/<T>/`. Track data is EA data: `sandbox/tracks/` is ignored by git, keep it that way. A track
needs the first file, the other two are optional:

- `<T>_road.json`: the "virtual road" of the game's track file, the only track data the car physics reads
  (docs/FORMATS.md "TRI track files"). Required.

  ```
  python3 nfsse/tri.py export <game>/SIMDATA/MISC/AL1.TRI sandbox/tracks/AL1/AL1_road.json
  ```

- `<T>.glb`: the visual model, optional (without it only the debug lines of the road are drawn). Convert the
  TRI with AndyGura's [nfs-resources-converter](https://github.com/AndyGura/nfs-resources-converter), import
  its output into Blender (Forward X, Up Z) and export glTF binary with the textures embedded. Godot imports
  the glb when the project is opened in the editor; without the import it is read at run time.
  The converter's glb marks all materials opaque, so at load every material whose texture has alpha (the
  roadside objects) is switched to alpha scissor (threshold 0.5, no backface culling).

- `<T>_horizon.png` and `<T>_horizon.json`: the game's horizon picture, optional (without it the track
  keeps the procedural sky of the test ground). `T01`, `M01` and `R01` are the colour variants of a track.

  ```
  python3 nfsse/fam.py horizon <game>/SIMDATA/NTRACKFM/AL1_T01.FAM sandbox/tracks/AL1/AL1_horizon.png
  ```

  It is shown as a sky panorama without parallax, mapped as the game does it (docs/EXE.md "Horizon"):
  640 px = 180° of heading, image x 0 at the track's start direction, above and below the picture its
  first and last pixel colour. The height of the picture in degrees depends on the game's field of view;
  the 85° used (`HORIZON_GAME_FOV_DEG` in `main.gd`) is not confirmed. With a horizon the ambient light is
  a fixed neutral colour instead of the sky, so a sunset picture does not tint the track.

The physics runs in the coordinates of the TRI file with x negated (`track_road.gd`): the game's velocity has
this axis too, and it makes the frame right-handed. The glb holds TRI (x, y, z) as (−z, y, −x), so it only
gets a fixed turn of +90° about the y axis; every road node of AL1 then has a terrain vertex within 1.4 cm.
"Virtuelle Straße zeigen" draws the road centre (white), the verges (yellow) and the walls (red) over the model.
The HUD shows the segment (car `+0x48`), the offset from the road centre, the surface, the grip bonus and the
position in TRI coordinates. `-- --track=AL1` on the command line starts on a track.

From the EXE (docs/EXE.md "Car physics"), active on a track:

- Segment tracking as in `0x4f534` (nearest midpoint of two nodes, one step at a time).
- Road assist `0x41147`: for the position update the across-road part of the velocity shrinks by 1/2^k and
  is added along the road, k from the speed tables (the rally mode has its own).
- Grip bonus `0x4071c` on both axles and on the lateral limit: slope change to the next node × speed (grip in
  compressions, less over crests) and |roll| × speed. AL1 has almost no bank, so there it is the slope term.
- Shoulders `0x40230`: beyond the verge the shoulder surface applies (grip 0.8, drag × 15, rolling 0.35: the
  default values of the surface table; whether AL1 uses the default set is not confirmed).
- Walls `0x40461`: at the barrier distance minus the car's half extent the car is moved back, loses speed
  and is turned away from the wall.

Simplified or missing:

- **The physics is planar.** Height, pitch and roll come from the road plane of the segment (node, node +
  side vector, next node, as the game builds it) and are used for drawing and for the roll term of the grip
  bonus only. Slopes do not act as forces yet (car `+0x3d9`/`+0x3e1` are not understood), jumps do not exist.
- The plane is evaluated at the car's centre, not at its corners, and pitch/roll are not smoothed like in the
  game; body roll and dive from acceleration are not shown.
- The wall has no crash/spin branch and no sound; the car's heading is only corrected for shallow hits.
- Not ported: the heading pull while rolled (`0x41565`), downforce, tunnels and other node modes, traffic,
  props (no collision with signs or trees), the finish line. Open roads simply end at the last node.
- The start position is node 18 in the right lane (taken from the converter's notes, not from the EXE).

## Back to a PBS file

"Export JSON" writes `sandbox/cars/<CAR>_tuned.json`. Build a PBS from it (RefPack packed, checksum fixed):

```
python3 nfsse/pbs.py build sandbox/cars/DVIPER_tuned.json DVIPER.PBS
```

Not tested in game yet: whether the game accepts a RefPack PBS, and how to make it load a PBS that is not
on the CD.
