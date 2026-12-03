# Sandbox: open points

One list for everything known to be missing, approximated or unconfirmed in the physics sandbox. Details and
addresses are in docs/EXE.md; this file only tracks what is left. Tick or remove an item when it is done.

Status words: **missing** = not ported; **approx** = ported with assumed values; **unconfirmed** = ported from a
static reading, not checked by emulation or in the game.

## To check (Sebastian)

- [x] Gravel at the road edge (shoulder): confirmed by Sebastian in the game on 2026-12-03, the original brakes
  just as hard on the AL1 shoulder. Check in detail against the original (handling, sound, look).
  Observed (Sebastian): on the gravel the car is braked almost to a standstill; the original does not do that.
  Found (2026-12-03): AL1 is track 2, stage 0 and uses the default shoulder set of `0x3f364` (grip `0xcc`/256,
  drag x 15, rolling 0.35); the drag factor multiplies the air-drag term of both the longitudinal and the lateral
  resistance (`0x3f260`). The EXE tick, emulated on AL1 with walls, brakes exactly as hard as the port: coasting
  100 -> 26 km/h in 5 s, 180 -> 59 km/h; full throttle holds 100 km/h, 180 drops to 109 km/h (docs/EXE.md
  "Surface table"). Fixed only grip 0.8 -> 0.797 and the per-track sets. So if the original really feels
  different, the cause is outside the car tick: to check in the game whether the gravel starts at the same place
  (verge vs. drawn road edge), and the speed loss on the AL1 shoulder at full throttle / coasting.
  Gravel squeal slots 38/40 and the louder road noise follow the surface as in the code, **unconfirmed** by ear.
- [ ] Quarter mile with the automatic gearbox in the game as a cross-check (sandbox: 13.4 s @ 114 mph).

## Physics

- [ ] Crash mode: detected (`0x3fed4`, HUD "CRASH"), but the rigid-body crash/roll-over (`0x1cb14`, mode 4
  `0x1cfe0`, angular momentum `0x78204`) is **missing**; the car drives on.
- [ ] Slip angle quantisation: very small steering angles (< 1 unit) turn 15-30 % more than in the game.
- [ ] ABS and traction control (PBS `0x334/0x338` + player option) **missing**. NSX, ZR1, Supra have both;
  F512TR, RX-7, 911 have ABS. ABS also clears the slide amount (`0x3fb2c`).
- [ ] Burnout / forced throttle block `0x3ed8e..0x3eea8` **missing**.
- [ ] Drag / 8 while roll > 10 (`0x3f30d`) **missing**.
- [ ] Rally mode yaw controller `0x41365` **missing** (cheat only).
- [ ] Automatic gearbox start: the game starts in N and the shift-up key selects D (`0x48714`); the sandbox
  starts in 1st (about 0.1 s difference).
- [ ] Sign hit box: the game uses the 3D model's bounding box (`+0x64a/+0x64e`), the sandbox PBS length/width.
  The gate `0x1c918` (`+0x80` outside lanes x lane width) assumes `+0x80` = offset from the road centre.
- [ ] Track node modes: tunnels and other special node types **missing**; open roads end at the last node.
- [ ] Car to car collisions, traffic, opponents, police: **missing**; formula documented (`0x1c6a4`,
  `0x1e314`, impulse `0x2afb8` not read).
- [ ] Low-gravity bit (never set; maybe a removed cheat).
- [ ] Unit of the statistics clock `[0x65c94]` unknown.

## Sound

- [ ] Tyre squeal pan probably mirrored: emulation (`sandbox/verify/emu/sound.py`) gives pan 44 on channel 4
  in the EXE vs 83 in the sandbox; `SKID_PAN_SIGN` in car_sound.gd (marked not confirmed) is likely -1.

- [ ] Landing thump (slot 37) **missing**.
- [ ] Outside view: pan is always centre; the game takes it from the camera angle.
- [ ] Sign hit and wall crash volume/pan **approx** (`0x7fb58`).
- [ ] Opponent and traffic voices **missing**.
- [ ] Mixer: linear amplitude vs volume, pan 0 = left: **approx**.

## Views and graphics

- [ ] Fences misplaced (AL1, e.g. segment ~298, left side): in the sandbox the fence runs right at the road
  edge and follows it in waves; in the game it stands further out on the grass and runs straight
  (Sebastian's comparison screenshots, 2026-12-03). The fence comes from the converter's glb, not from our code.
  Find how the game places fences (TRI per-node fence flags/texture, which side, at which distance: barrier,
  verge or a terrain column) and either correct the glb fence or draw the fences ourselves from the TRI.
  Check whether the physics wall (barrier distance) is where the game's fence/wall really is.

- [ ] Cockpit: transition mode 10 (back into the seat) **missing**. The view offsets of modes 0/1 (lean, body
  shake, gravel/landing shake `0x316af`) are ported; the gravel shake is rolled per rendered frame (the game:
  per drawn frame, i.e. at its frame rate) and moves the mirror too (game mirror matrix not traced); camera
  angles are not quantised to 1/16384 circle (`0x140fb`). Not compared with the game.
- [ ] Car body: the lean `+0x369` / ¾ `+0x365` of the car drawing (`0x66dd9`) is computed (`car.lean_*`) but not
  drawn on the body yet.
- [ ] Rear-view mirror: own view record (view object `0xe8e28`), camera position and left-right flip **approx**;
  shares the horizon scale with the main view.
- [ ] Chase views: horizon at about 48 % of the 4:3 frame vs about 44 % in the game (the game draws a
  640x384 window below the 32-row bar).
- [ ] Chase camera: the "at most 6 m above ground" clamp (`0x13e9a`) **missing**; whether `0x136b0` runs per
  tick or per frame is **unconfirmed**. Road cameras (modes 4+) **missing**.
- [ ] Horizon on circuits (TR1-TR7): the game draws a 3D ring (`0x4ace8`), the sandbox the open-road panorama.
- [ ] Cockpit: radar lights stay dark (no police); speedometer always mph; needles not snapped to pixels;
  gear lever animation **unconfirmed**; in-cockpit key toggles and texts (`0x2f644`, `0x30d8c`) **missing**.
- [ ] Car model: still a box placeholder. Next: import the Viper as a 3D model (game data
  `SIMDATA/CARFAMS/*.CFM`, ORIP meshes + textures; AndyGura's converter reads them, or our own reader), placed by
  the car origin on the road; wheels steer/spin, brake lights if the game has them; per-car for the others later.
  Use its bounding box for the sign hit test too (see Physics).
- [ ] Low-resolution (320x200) view records not considered.

## Modernisation (beyond the original)

- [ ] Particle effects: dust and stones on gravel/shoulder, tyre smoke when sliding, maybe sparks on wall
  contact. Driven by the ported state (surface, slide amounts `+0x405/+0x409`, wall hits), so they match the
  physics.

- [ ] Rotating wheels (with the car model): the game swaps wheel textures by speed (standing, slow, fast
  blur). Modern: rotate the standing texture for real, angle from wheel speed v / wheel radius (PBS `0x60`),
  stopped when locked, faster with wheelspin (physics state). Above the speed where the rotation aliases
  (wagon-wheel effect at 60 fps) blend into the game's blur texture or a radial-blur shader.

- [ ] Opponent engine sounds: the game plays only one constant engine sample per opponent (`O…MB` bank). Modern:
  give each opponent its own car's player bank (`<car>_SW`: load/off-throttle loops) with pitch from its rpm and
  the load/off crossfade as for the player (car_sound.gd logic), positioned in 3D (distance attenuation, doppler,
  pan from the camera). Needs opponents first (see Physics: car to car, opponents).

## Verification debt

Ported from a static reading only, not compared by emulation: wall crash branch, signs, chase camera,
projection centre, cockpit animations, sound triggers for walls/gravel/horn. Nothing except acceleration and
the cockpit vanishing point has been compared with the running game.
