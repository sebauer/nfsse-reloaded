# What is ported from the game

Status of the EXE-faithful parts of NFSSE Reloaded: car physics, race logic, sound, steering, tracks, cockpit and HUD.
What is still open is tracked in [../TODO.md](../TODO.md); setup and controls are in [SETUP.md](SETUP.md), the
visual side (light, camera, car model, materials) in [GRAPHICS.md](GRAPHICS.md).

## Car physics

**Status:** `car_model.gd` is a floating point port of the game's car physics (EXE `0x408e0`, see
toolkit/docs/EXE.md "Car physics"): 30 Hz ticks, world velocity, velocity-cancelling axle forces with the PBS grip
curves, friction circle, weight transfer, engine, rpm, wheelspin and automatic gearbox, drag and rolling
resistance, pedal rates, steering input (keys; analog devices directly, a Reloaded deviation), slide amounts and skid marks, 1.25 position
scale, ABS, traction control and the handbrake. Left out so far: the yaw controller of the rally mode, collisions
between cars. On a track the parts that read the track data are active as well (see "Tracks").

The car model without a track was compared tick by tick with the EXE's own car update running in an emulator
(straight line, braking, steering, rally mode): speeds agree within 0.1 m/s, gear changes on the same tick.
Viper, full throttle from standstill, measured like the game's statistics (clock from 0.2 m/s, mph = m/s ×
2.24, quarter mile = 403 m of speedometer distance): 0–60 mph 4.9 s, 0–100 mph 10.8 s, quarter mile 13.4 s at
114 mph. The game on Rusty Springs: 4.8 s, 10.6 s, 13.2 s at 111 mph.

"Rally mode" switches the global flag `[0x4dd2c]`: the game's rally cheat, off in a normal race.

**Reloaded addition: `CarModel.grip_scale`** (default 1.0 = the game; at 1.0 every multiply is skipped, so the
physics stay bit-identical). It scales the static axle limits of `_update_limits` (G × load share × PBS grip; not
the weight transfer, the surface factor or the track bonus), so the lateral force, the friction circle and the brake
force (pedal × (lim_f + lim_r)) follow, plus the lateral cap `lat_max` (`0x40f52`) and the braking cap `brake_max`
(`0x40ec2`). Only the AI driver sets it (after the finish line of an open road `FINISH_GRIP`, docs/AI_DRIVER.md "Finish"; up to
1 + `RB_GRIP_BEHIND` = 1.13 while its rubber band helps it from behind, "Rubber band");
`reset()` puts it back to 1.0. The player never sets it.

**Reloaded addition: `CarModel.power_scale`** (default 1.0 = the game; the multiply is skipped at 1.0, bit-identical).
It multiplies the engine's positive drive force in `_engine` (`0x3ed68`: torque table × pedal, or the first-gear launch
term), before `drive_scale`; engine braking, drag and the rev limiter are untouched (so the top speed, rev-limited for
most cars, hardly changes: Viper 71.80 → 71.82 m/s at 1.15). Only the AI driver's rubber band sets it (up to 1 + `RB_POWER_BEHIND` = 1.12 on
straights while far behind the player, docs/AI_DRIVER.md "Rubber band"); `reset()` puts it back to 1.0.

Nitro (engine force block `0x3ed8e`, checked by emulation: `verify/emu/nitro.py`): with the clutch engaged a boost
tick forces full throttle, skips the rev limiter and multiplies the engine force by 4; from a standstill or in low
gears the rear wheels spin (burnout, skid marks). "NITRO cheat" switches the game's flag `[0x4cca0]` (the cheat
`NITRO` typed in the menu): `N` with `Shift` starts a 2 s boost (rpm to redline + 1200), the next one can
start 2 s after it ends. The game also accepts `N` with `B`, and without the cheat it boosts every tick `B` + `R` + `W`
are held with the automatic gearbox (rpm held at redline + 1200): both are not wired to keys in Reloaded (`B` is the
look-back key; the block and its inputs stay in `car_model.gd`, compared by `verify/emu/nitro.py`).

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
manual gearbox (keyboard steering × 2 is off); the game takes it once per race
from the player option (the manual has no 248/256 efficiency loss). With the race simulation on, the shift keys
are ignored during the start countdown as in the game (see "Race start" below).
Where it runs (since 2026-12-29): the car model (`CarModel._tick`) gets one shift event per tick (none / down / up)
and shifts on it. The game's rule that turns the key level into that event (a change against the key state `+0x3d5`,
also the countdown's gate and a key held through it) is in the input layer, `src/input/shift_keys.gd` (`ShiftKeys`),
compared with the EXE by `verify/emu/start_lights.py` and fed with the EXE's key levels by the gearbox / aids / nitro
comparisons. Reloaded adds a latch in front for the player (`PlayerInput`): a tap between two 30 Hz ticks still
shifts, also while the other shift key is held (`verify/shift_latch.gd`). As in the game, releasing one key while the
other stays held is a new key level and shifts (down held, up held and released: up, then down again).

Race simulation (panel "Configure Race…" → Start race, or `--race`; "Cancel Race" ends it; default off): switches on the game's race logic:
the race start (countdown, start lights, start camera, see "Race start" below) and the end of the open roads
(finish take-over and start-area hold, see "Ends of the open roads" below). Switching it on puts the car back at
the start and starts the countdown; so does every reset (`R`) and track change while it is on. Off, the car
drives at once, the HUD clock counts from the reset, and the HUD shows no "FINISHED" / "NOT RACING". Independent
of it, a car that leaves an open road at either end (more than 2 m past
the last node or behind node 0, or 10 m below the road) is put back at the start as with `R`. With an AI opponent
racing (since 2026-12-09) only the player's car is put back (standing on its grid place in N; camera, skid marks,
headlights as after `R`): the opponent drives on, the race clock and the HUD's time run on (no countdown, no start
camera), the collision counters stay; `R` and a new race still restart both.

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


## Car-to-car collisions (Reloaded's own, 2026-12-07)

**Status:** `car_collision.gd` (class `CarCollision`), Reloaded's own collision, not a port: the game's version
(toolkit/docs/EXE.md "Car-to-car collisions": pair walk `0x1c878`, 32-case point-in-box test with a 32-round
separation, normal impulse `0x2afb8` without friction, crash above 13 / 16) was read but is not reproduced, and
nothing is compared with the EXE. Check: `verify/car_collision.gd` (in run_all.sh).

How it runs: main.gd ticks the player and the opponent in lockstep when an opponent drives on a road (player tick
through `race_end.tick_one`, then the opponent's `AiDriver.tick`, then `CarCollision.step`), once per physics tick
after all car ticks, as the game does. Without an opponent (or on the test ground) the player's path is unchanged
(`race_end.step`), so every single-car check gives the same numbers.

- **Pairs** as in the game: cars within `PAIR_NODES` road nodes (circuits wrap), sorted by node, each pair resolved
  and written back at once; broad phase |Δx|, |Δz| < sum of the bounding radii (length of the half extents).
- **Shape**: the `.PDN` crash box of `CarModel.crash` (half extents, mass, inertia; without a PDN export the model
  box, mass 1, inertia 2), as a rectangle turned by the heading in the top view: separating axis test over the four
  box axes, plus a height test (box from the car's height up to 2 × half height, each car's bottom carried along its
  own road plane to the point between the two cars: a car in the air above another does not touch it, two cars nose
  to tail on a slope do; with the plain heights they overlapped 0.9 m before they touched uphill at AL1 node 1200,
  where 4 ... 6 m apart their heights differ by 1.2 ... 1.7 m). Normal: the axis of first contact (one that still separated the boxes on the previous tick,
  the least overlap among those; else the least overlap of all), pointing from A to B. Contact point: centroid of
  the overlap polygon (the two rectangles clipped against each other), computed relative to one of its corners:
  Vector2 is 32-bit, and in world coordinates (a few km) the area of a light contact was lost, the "centroid" landed
  up to 2 km away and its lever arm turned an impulse of 0.01 into a full yaw kick (fixed 2026-12-08). A crashing car takes part with its body
  (position, velocity, yaw rate w.y).
- **Impulse** at the contact point with both masses and the scalar yaw inertia (k = 1/mA + 1/mB + (rA⊥·n)²/IA +
  (rB⊥·n)²/IB), only when the contact points close; restitution `RESTITUTION` above `BOUNCE_MIN_V` closing speed, 0
  below. Coulomb friction against the sliding of the contact points before the hit (as the crash body's impulse
  `0x2a918` takes it): at most `FRICTION` × j and never more than stops the sliding. A driving car gets the change
  in its world velocity (so in `v_long` / `v_lat`) and in its yaw rate × its **yaw gain** (`CarCollision.yaw_gain`,
  clamped to the car's ±150 units); the tyre model decides the rest (a spin or not). The impulse is computed with
  that response (inverse inertia × gain in k), so it stops the closing exactly. A crashing car gets it in its body
  (vel, w.y; gain 1).
- **Yaw gain** (2026-12-08, owner's target: a light bump on the back only unsettles, a push on the side of the rear
  may turn the car round, light side contacts stay light, the hitter does not spin from a light bump), per car from
  where the contact is on it: on its **side** (normal across the car) behind the centre `YAW_GAIN`, ahead of it
  `YAW_GAIN_FRONT` (blended over ±`SIDE_Z`); on its **front or rear face** (normal along the car) `YAW_GAIN_END` (the front face since 2026-12-10 its own values, "The hitter pays"),
  rising to `YAW_GAIN` from `END_V_LO` to `END_V_HI` closing speed (a hard hit from behind may still spin the car);
  side and face blended by the normal's angle to the car's axis (|cos| `END_COS_LO` … `END_COS_HI`). Every gain ×
  `REST_SHARE` for a resting contact (closing speed below `REST_V_LO`, all of it from `REST_V_HI`): its push still
  moves the car sideways, but its small yaw kicks no longer add up tick by tick. Measured before (AL1 node 1192,
  steering drivers, `verify/car_collision.gd` a / b / c): a light rear bump at 1 … 3 m/s gave both cars ±70°/s at
  once (friction on the bumper 2 m from the centre plus a small side offset, × 1.5), and the tyre model with the
  driver's counter-steering turned that into a spin of one or both (2 m/s faster, 0.5 m off: hitter 120°, hit car
  93°); side by side, leaning on each other: the impulses grew 0.15 → 0.66.
- **The hitter pays** (owner 2026-12-10: other cars must not pay as a brake; the risk of running into a car belongs
  to the one that does it; light bumps stay harmless). A car is the hitter of a contact by the product of two
  shares (`CarCollision.hitter`, 0 … 1): the contact is on its **front face** (the normal along the car, blended
  as the yaw gain blends side and face, and the contact point ahead of its centre), and **it closes** (the share
  of the closing speed that is its own contact point moving towards the other car). From behind the hitter closes
  all of it; a car hit by one reversing or sliding backwards into its front closes nothing and pays nothing;
  head-on the share would split (equal speeds: half each), but see the scale below: head-on nobody pays; a front corner
  against a side sits between (no jump); a crash body never pays, a car driving into a wreck or a wall-pinned car
  does. The hitter loses `HIT_LOSS` × (closing speed − `HIT_V`) × its share along its own axis, at most the forward
  speed it has (never turned round); the other car gets the impulse and nothing else. A resting contact closes far
  below `HIT_V`, so the loss is taken on the hit only. The front face also has its own yaw gain
  (`YAW_GAIN_END_FRONT`, `END_V_LO_FRONT` / `END_V_HI_FRONT`): the hitter is unsettled sooner than the car it hits;
  the rear face keeps `YAW_GAIN_END`, `END_V_LO` / `END_V_HI`. The owner's three hits from behind (AL2 log
  2026-12-10, rebuilt, his keys as logged): at 6 m/s closing nearly neutral (hitter 0.4 … 0.9 m/s slower after
  1 s), at 10.8 m/s the hitter after 1 s 25.3 instead of 31.1 m/s and turned 61° instead of 15° (the car it hit
  still spins off: its rear-face values are unchanged). Bumps at 2 and 3 m/s (AL1 corner node 1192 and straight
  node 225, centred and 0.6 m off): impulses and angles as before (hitter's psi within 0.1°, the hit car's within
  0.2°). The 105 real AI runs: unchanged (the AI's own hits stay below `HIT_V`). Check: `verify/car_collision.gd`
  "hitter".
  **Not into a standing car** (owner 2026-12-10: this is fast action racing; running at full speed into a standing
  or very slow car gives a crash, rollover and so on, and that is legitimate: there the crash physics punishes, not
  the penalty). Both parts (extra loss and front-face yaw gain) scale with the other car's speed along the hitter's
  own axis (`CarCollision.hit_scale`): nothing below `HIT_SLOW_LO`, all from `HIT_SLOW_HI`, smoothstep between.
  Without the penalty the front face takes the rear-face values (the yaw gain as before the hitter rule). Head-on
  there is no car that is hit; the other car's speed along the hitter's axis is then negative, so nobody pays (both
  crash anyway). The owner's three AL2 hits (hit car at 34 … 47 m/s) are above `HIT_SLOW_HI`: the scale is 1 there.
- **Penetration**: positional correction only, split by inverse mass: `CORRECT` × (penetration − `SLOP`) per tick,
  at most `CORRECT_MAX`. No velocity shove, so side by side contact is smooth (check: 5 s pressed together, 0.03 m
  penetration, lateral speed steady).
- **Crash** only when the normal impulse exceeds `CRASH_IMPULSE`: both cars go into the existing crash mode
  (`CarModel.crash_hit`: the body from the car as for a wall crash, `0x1cbb0`), with a kick from the hit instead of
  the game's fixed one: w × `KICK_KEEP_W`, + `KICK_W` rad/s about up × n (the roof tips away from the hitter), +
  `KICK_UP` m/s up. Light and medium hits never crash a car (the game also crashes the other car when a crashing
  human is touched, and crashes AI cars through their yaw recovery: not done here).
- **Sound and shake** as the game (`0x1c6a4`): when j ≥ the global gate (`SOUND_GATE`, after a sound j +
  `SOUND_GATE_ADD` for `SOUND_GATE_TICKS` ticks), the player's CarSound plays the one-shot type 2 / kind 2 (slot by
  20 j: > 110 → 36, > 60 → 34, else 33) with the distance volume and pan of the **contact point** seen from the
  camera (the game: the position of the car that is not the view car); body shake on both cars: roll ±min(j,
  `SHAKE_MAX`), the other car the opposite sign, pitch the same random sign on both, counters `SHAKE_TICKS` (the
  existing drawn shake of `CarModel`). The gate is separate from the crash mode's impact gate (the game shares one).
- **Differences from the EXE**: no point-in-box test / 32-round separation / rewind; friction (the game has none);
  the yaw change × the yaw gain above (the game: half the body's yaw rate); the lateral part also reaches the AI car
  (the game's kinematic AI loses it); the crash threshold higher and the kick from the hit; no force feedback, no
  replay event codes. The AI does not react to a contact itself, but avoids them: docs/AI_RACECRAFT_DESIGN.md
  (`ai_tactics.gd`, Reloaded's own: following, the right of way, passing; the game's lane-bin opponent logic is not
  ported).

| Constant | Value | Meaning |
|---|---|---|
| `PAIR_NODES` | 2 | partners within this many road nodes (game) |
| `RESTITUTION` | 0.1 | bounce of the normal impulse (game: × 0.55 = (1 + 0.1) / 2) |
| `BOUNCE_MIN_V` | 1.0 m/s | no bounce below this closing speed (resting contact) |
| `FRICTION` | 0.1 | Coulomb µ: rubbing side by side drags the other car a little. Was 0.4 until 2026-12-10 (owner: "friction is not a collision"). Two real Vipers, the faster one's reference 1.0 m inside the other's side for 5 s: of its 13.8 m lead it lost 12.1 m at 0.4, 3.9 m at 0.1, nothing at 0 (0.3 m inside: 6.3 / 1.1 / 0 m). The logged AL2 rear-corner hit with the AI driving: extra rotation 18.8 / 12.3 / 11.3 deg. 0.1 and not 0 (the game's value): rubbing still costs the car that presses something |
| `YAW_GAIN` | 1.5 | × the yaw rate change of a driving car from a contact on its side behind the centre (a push on the rear quarter: PIT-like, the AI turns round in check c) and from a hard hit on a face; 1.0 = plain physics, where a corner hit at 12 m/s turns the hit car only ~15° (the tyre model kills the yaw); 1.5: ~45 … 60°, 2.0: a full spin |
| `YAW_GAIN_FRONT` | 0.5 | … from a contact on its side ahead of the centre (the nose of a car coming alongside, the hitter's front corner) |
| `SIDE_Z` | 0.5 m | blend between the two along the car (± this from the centre) |
| `YAW_GAIN_END` | 0.15 (until 2026-12-09: 0.25; 0.1 for a few hours that day: too soft, owner) | … from a contact on its front or rear face (a bump from behind) up to `END_V_LO` closing speed; higher: a bump turns the cars more (owner: small yaw, no spin; "Softer face contacts" below; since 2026-12-10 the rear face only) |
| `END_V_LO` / `END_V_HI` | 6 / 13 m/s (until 2026-12-09: 3 / 10; 7.5 / 15 for a few hours that day: too soft, owner) | closing speed from which a face contact's gain rises to `YAW_GAIN` (a hard hit from behind may spin the car); lower: medium hits spin sooner |
| `YAW_GAIN_END_FRONT` | 0.2 | the same on the **front** face (the hitter); the three rows above hold for the rear face since 2026-12-10. Higher: the hitter turns more from a bump |
| `END_V_LO_FRONT` / `END_V_HI_FRONT` | 4.5 / 11.5 m/s | closing speed from which the front face's gain rises to `YAW_GAIN`; lower: medium hits unsettle the hitter sooner |
| `HIT_LOSS` | 0.5 | the hitter's extra speed loss per m/s of closing speed above `HIT_V`; higher: hitting costs more (1.0: at 6 m/s closing the hitter fell far behind in the rebuilt hits) |
| `HIT_V` | 4.0 m/s | closing speed up to which a hit costs the hitter nothing extra; lower: lighter bumps cost too |
| `HIT_SLOW_LO` / `HIT_SLOW_HI` | 5 / 12 m/s | the other car's speed along the hitter's axis from which the hitter penalty starts / is full (smoothstep); lower: the hitter pays against slower cars too. Owner 2026-12-10: into a standing or very slow car the crash physics punishes, not the penalty |
| `END_COS_LO` / `END_COS_HI` | 0.6 / 0.85 | \|cos\| of the normal's angle to the car's axis: side below, face above, blended between |
| `REST_V_LO` / `REST_V_HI` | 0.5 / 2.0 m/s | closing speed below which a contact is resting (× `REST_SHARE`), full gain from the upper value |
| `REST_SHARE` | 0.2 | share of the yaw gain of a resting contact; 1.0: two cars leaning on each other side by side in a corner build up (one turned by 26 … 51°) |
| `SLOP` | 0.02 m | penetration left alone |
| `CORRECT` | 0.4 | share of the penetration above `SLOP` removed per tick |
| `CORRECT_MAX` | 0.3 m | correction per tick at most |
| `CRASH_IMPULSE` | 20 | normal impulse for the crash mode (≈ 36 m/s closing speed centred, Viper; game: 13 AI / 16 human) |
| `KICK_W` | 3.85 rad/s | crash kick about up × n (the game's side term `[0xa5bc]`) |
| `KICK_KEEP_W` | 0.35 | share of the angular velocity kept at the kick (`[0xa5b8]`) |
| `KICK_UP` | 5.7 m/s | upward speed at the kick (`[0xa5c4]`) |
| `SOUND_GATE` / `SOUND_GATE_ADD` / `SOUND_GATE_TICKS` | 0.4 / 0.5 / 10 | sound gate (`[0xa5d4]`, `[0xa5d0]`) |
| `SHAKE_MAX` / `SHAKE_TICKS` | 10 / 0x1c | body shake amplitude and counters |

(Since 2026-12-10 the values of the next paragraph hold for the rear face, the car that is hit; the front face has its own, see "The hitter pays".)

**Softer face contacts (2026-12-09, owner: such bumps happen quickly; a collision like the one in his drive log should
not spin a car so easily, even if it is physically right; with a light touch, no bumper cars).** The log (AL2 node
1386): his TSUPRA ran into the AI F512TR's rear corner at 6.75 m/s closing, 1.2 m off its axis, in a left-hander with
the AI at about 97 % of its profile (impulse 3); the AI spun about 340°. Rebuilt from both cars' logged states one tick
before the hit (`verify/car_collision.gd` "logged"): the hit gave the AI +32 units of yaw (×0.95 face gain), its tyres
at the limit held that yaw rate unchanged for half a second (no damping until counter-steered) and it over-rotated.
Only a smaller kick helps, so the face gain: `YAW_GAIN_END` 0.25 → 0.1, ramp `END_V_LO` / `END_V_HI` 3 / 10 → 7.5 /
15 m/s (from 15 m/s on the full gain, as before). Side contacts (rubbing, the push on the rear quarter) unchanged.
Measured with a scratch tool (two cars placed 0.3 m apart, the hitter `closing` m/s faster; after the first contact the
hitter's steering held and its pedals backing off, the hit car either with its controls held (no correction; in the
corner only the first second counts, after that held steering leaves the corner) or driven by the AI; rotation = the
largest heading difference to the same run without collisions within 3 s), TSUPRA into F512TR, AL1 straight node 225
at 33 m/s and the AL2 left-hander at node 1383 at 0.85 × the AI's profile (29.7 m/s), rotation of the hit car in °
(held / AI driving), before → after:

| closing | straight 0.6 m off | straight 1.2 m off | corner centred | corner 0.6 m off | corner 1.2 m off |
|---|---|---|---|---|---|
| 3 m/s | 0 / 0 → 0 / 0 | 0 / 0 → 0 / 0 | 2 / 9 → 1 / 8 | 0 / 5 → 0 / 5 | 1 / 2 → 0 / 3 |
| 5 m/s | 1 / 0 → 0 / 0 | 1 / 1 → 0 / 0 | 2 / 20 → 1 / 15 | 3 / 4 → 1 / 6 | 8 / 11 → 2 / 4 |
| 7.5 m/s | 4 / 2 → 0 / 0 | 7 / 6 → 0 / 0 | 2 / 25 → 2 / 19 | 15 / 17 → 3 / 11 | 36 / 37 → 4 / 9 |
| 10 m/s | 6 / 5 → 1 / 1 | 38 / 18 → 4 / 2 | 3 / 128 → 2 / 16 | 33 / 33 → 7 / 22 | 82 / 77 → 16 / 16 |
| 15 m/s | 17 / 12 → 17 / 12 | 279 / 134 → 214 / 164 (spins) | 4 / 188 → 4 / 175 | 78 / 98 → 79 / 95 | 141 / 131 → 145 / 134 (spins) |
| 20 m/s | 104 / 29 → 113 / 29 | 294 / 343 → 309 / 335 (spins) | 4 / 119 → 4 / 32 | 109 / 130 → 111 / 137 | 171 / 158 → 179 / 162 (spins) |

**Retuned the same day (owner, after driving it: rear bumps weakened a bit too much):** 0.15 and 6 / 13 m/s; the table above is the first setting (0.1, 7.5 / 15). The logged hit with the retuned values: 25° controls held, 19° AI driving (first setting 15 / 11°, before 128 / 86°); 0.17 with 5 / 12 m/s already gave 54 / 37°, so the range is narrow.

Centred on the straight 0 everywhere; Viper into Viper the same picture (straight 1.2 m off at 10 m/s: 219 / 23 → 4 /
2; 15 m/s: spins as before). The logged hit rebuilt: the AI's extra rotation 128 → 15° (controls held), 86 → 26° (AI
driving), its yaw peak 211 → 57°/s; the hitter 15 → 3°. Unchanged: the scripted push on the rear quarter, the PIT of
check c (the AI turns 178°), side by side (check b, same impulses). Large AI-driving values with small held ones (corner
centred 10 m/s before, Viper corner 0.6 m off 10 m/s: 8 / 120) are the AI's own reaction (it did not counter-steer a
slide; since the same day it does: 25.5 → 11.2° for the logged hit, the PIT of check c 178 → 43°), docs/AI_DRIVER.md
"Spin and turn-around".

Measured (`verify/car_collision.gd`, 2026-12-08), two Vipers coasting in N: rear hit at 12 m/s closing speed 1.4 m
off centre: the hit car turns 57°, the hitter 151° (a hard hit: full gain; before the yaw gain 43° / 60°; since
2026-12-09 the 12 m/s hit turns it 17°, the check takes 15 m/s: 165°); centred:
0°; head-on at 30 m/s each (AL1): impulse 33.0, both crash. Steering drivers on AL1 (against the same run without
collisions): a rear bump 1 … 3 m/s faster in the corner at node 1192, centred and 0.5 / 1.0 m off: both cars within
3.6 … 5.9° of their heading without the bump, slip ≤ 1°, one contact episode (before: up to 185°, both spinning);
side by side, both steering 0.15 m into each other: ≤ 5.2°, impulses falling (0.55 → 0.19); a push on the side of
the rear quarter on the straight (node 225): the AI turns round (177°; before: 4°).


## Sound

The game's sound **logic** is ported, its output stage is not (2026-12-09, the owner's decision; design, buses,
voices and tuning: [SOUND.md](SOUND.md)). `sound_logic.gd` computes per physics tick what the EXE's sound code
computes (toolkit/docs/EXE.md "Car sound"): which sample of the car's bank (`VIPERSW` for `DVIPER`, …) and of the
collision bank `COLLSWWT` (`COLLSWMT` on TR7) plays, with the game's 0..127 target volume and pitch. `car_sound.gd`
plays that on Godot `AudioStreamPlayer3D` voices on the car (listener = the camera: distance, direction and
Doppler are Godot's) and on mixer buses with sliders; the game's 16-channel mixer (channel allocation, priorities,
camera distance / angle / pan) is gone. "Sound effects volume" is the game's effects volume (0 = off), the master
of the mixer groups.

As in the EXE (the logic was compared tick by tick with the game's sound code in an emulator, except where noted;
since the mixer's removal `verify/sound_logic.gd` holds the logic to those values):

- Engine: two loops that always run together, one recorded under load and one off the throttle, crossfaded
  by the smoothed throttle (up fast, down slowly), both pitched by the rpm and louder with the revs. Every
  gear change fades to the off-throttle loop for its three ticks.
- Wind and road noise by speed; louder and lower on the shoulder.
- Track sections (node type of the car's segment, track number of the loaded track):
  - Tunnels and galleries (types 4, 7, 9, 12, 13): the wind is louder (+20) and higher (pitch 94, about 5.6
    semitones up) and is not turned down in the outside views. That is all: the engine and the tyres sound the
    same as outside, the game has no echo or reverb (Reloaded adds one, below).
  - Bridges (types 5, 18): the wind pitch swings between 64 and 94 by the speed.
  - Roadside loop (slot 62; types 14 / 17 on the left, 15 / 18 on the right, e.g. the TR2 and TR3
    stretches, the TR6 waterfall): fades in by 5 per tick up to 125 and out again after, panned fully to its side (Reloaded: a voice 2.8 m beside the car, 6 m until 2026-12-13).
  - TR6 (track number 5): in its long tunnel a random one-shot (slot 80) about once a second, with a
    random volume and side and a random detune of up to 6 semitones. On its bridge (type 18) the wind keeps its
    pitch and the crash sample 33 is restarted every tick, centred, its volume by the speed (25 at
    10 m/s, 30 / 40 / 50 / 65 / 75 up to 44 m/s, then 2 x speed): only the first 1/30 s of the sample is heard,
    over and over (not confirmed by ear in the game). In the game the front squeal shares its channel 4 and stays
    silent there; Reloaded plays the rattle on a voice of its own.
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
  the front tyres squeal (same mixer channel, lower priority); Reloaded plays it also then (no channels).
- Crash one-shots, all samples of the collision bank (33..37), each with a random detune of its own, at
  pitch 64; the force only picks the sample, the volume comes from the distance to the camera alone (in Reloaded
  the 3D voice's distance; they no longer cut each other or the front squeal: a pool of voices):
  - Wall crash (35): only at walls of type 0, hit with more than 6 m/s across the road. Most walls of AL1
    are of the other type and silent in the game too; there is no scraping sound in the game. It comes from the
    side of the wall.
  - Roadside object knocked over (33).
  - Landing (37) after more than 10 ticks in the air, at full volume and centred in every view. It is the
    only landing cue in the game (no separate thump, no threshold on the vertical speed, no louder sound for
    a harder landing); 37 is one of the crash samples. On the AL1 drive (`verify/full_drive.gd`) 6 of the 10 jumps are long enough.
  - Crash mode: an impact sound when an impulse beats the last one by 0.5 (or 10 ticks passed): 37 while the
    wheels are down, else 33 / 35 / 34 / 36 by the impulse. The first tick of a crash always plays 37.
  Compared with the game's code in the emulator: which sample, volume and pan for each kind (random camera
  positions), the landing ticks on the AL1 jumps and the crash-mode impacts. The wall trigger itself is read
  from the code, not emulated; the same goes for the horn. The track-section sounds are compared tick by tick
  (`sound.py ambient`: TR6, TR7 and an Alpine track, random values fed to both sides).
- The sound selector: "By view" (default) uses the cockpit sound in the two views inside the car
  and the outside sound in the chase views; the other two entries force one of them. What remains of the game's
  two mixes in Reloaded (the rest is the 3D listener at the camera): outside, the wind is at 60 % and there is no
  shift sound; in the cockpit the front squeal sits on the side of the lateral acceleration, and (Reloaded) in the
  cockpit view with its dashboard the closed cabin muffles the world outside (SOUND.md "Closed cabin"). The game's own outside sound faded everything to silence at 32 m
  from the camera and panned by its direction; that is Godot's 3D attenuation and panning now.

Reloaded only (not in the game):

- The output stage (2026-12-09, [SOUND.md](SOUND.md)): every car's sounds are 3D voices (the player's too: engine
  at the engine bay, squeal at the axles, wind above the cabin, one-shots at the wall / nose / contact point),
  Godot's distance attenuation with a distance low-pass and Doppler; buses Player / Opponent Engine, Tyres, FX and
  Ambient with sliders (0 ... 200 %) under the effects volume; a tunnel reverb faded in with the player car's
  tunnel flag; the closed cabin in the cockpit view (low-pass on the opponents and Ambient, the own car through
  the body, a small room, heavier impacts; "Cabin damping" slider).
- "Smooth tunnel sound" (game panel, default on) with its fade time (default 0.25 s): the game switches what
  depends on the tunnel flag on and off from one tick to the next at a portal. Here the wind's volume and pitch
  crossfade between the open-road and the tunnel values over the fade time, and TR6's tunnel one-shot (slot 80)
  fades in with the same ramp and fades out after the exit instead of playing on (stopped when the fade is
  over). Engine, tyres and everything else are unchanged, and so are the random values. Off = exactly the game's
  values (`smooth_tunnel` in `sound_logic.gd`; `verify/tunnel_fade.gd`; the emulator comparisons ran with it off).
  The police siren's tunnel variant is not ported, so it has no fade.
- The opponents' engine, wind, tyre, crash and horn sounds (2026-12-09; since the mixer's removal the same
  `CarSound` / `SoundLogic` as the player's car, `car_sound.gd` as an opponent; every opponent of a full field
  has its own, all audible at once, no voice budget). The game plays an opponent as one
  continuous sound of its `O<car>MB` bank; Reloaded renders it like the player's car instead: the real samples of
  the opponent car's own bank (slot 1 on throttle, slot 2 off throttle, crossfaded by the smoothed throttle through
  the game's volume curve, pitch from the rpm as the player's), the wind / road noise (41, as the player's outside
  view: 60 % except in tunnels and on bridges, the tunnel fade and the bridge pitch swing included), the tyre squeal
  per axle (42 / 43, 38 / 40 on the spin surfaces) `OPPONENT_SQUEAL_DB` (-6 dB) quieter than the player's, the
  crash one-shots of the collision bank from the opponent car's own tick flags with the player's slot choice (wall
  35, roadside object 33: no 9-segment camera rule, the 3D distance decides; landing 37, crash-mode impacts
  33 ... 37) on its own pool of one-shot voices, no shift sound, no track sounds (roadside loop, TR6: the player's);
  the car-to-car contact stays the pair's single `CarSound.car_hit` at the contact point. Its horn: slot 65 of its
  `O<car>MB` bank while the tactics honk (`ai_tactics.gd`: the game's trigger and timing, `0x79d0a`, `0x80a60`),
  pitch 64, Godot's Doppler and distance instead of the game's own Doppler factor and distance curve (`0x80974`);
  every opponent its own car's sample (the game: slot 63 of the collision bank for cars 2 ... 9), one honk at a time
  per opponent (the game: one in the race), never cutting another sound. Silent without the sound export or a bank
  for the car (a status line) and on the test ground. `verify/opponent_sound.gd` checks the values, not the sound.

Approximated or missing:

- The output stage is Reloaded's own (above), not the game's mixer: a logic volume v is played at
  20 log10(h / 127 × v / 127) dB (h = the slot header's volume), i.e. as linear amplitude like the old port assumed;
  how loud the game's mixer really made it is not confirmed.
- Godot resamples with its own filter; the game's mixer ran at the sound card's rate, so the tone differs.
- No police; road traffic is Reloaded's own (docs/TRAFFIC.md), not the game's; car-to-car crash sounds see "Car-to-car collisions". ABS silences the tyres of a braking axle on every 4th tick (slide amount 0), as in the game.
  With the police the siren is missing too, and its tunnel variant (slots 98 / 100 of `NFS_FMmb`, `0x800a0`).

## Steering

Keys: the game's steering input (toolkit/docs/EXE.md "Steering input", emulated): the keyboard path `0x483e4`
(target 27/256 circle, step from PBS `0x300` and the speed: slower at speed, turning in at half the step, centring
at 4 ×); the pedal keys ramp with the game's rates (`0x48990`).

**Reloaded deviation: direct analog input.** The game shapes every input with ramps / rate limits, also the
joystick (`0x4853c`: 35 steps with a dead zone of 3, angle table, rate limited away from the centre, instant towards
it) and the analog pedal axis (`0x48a80`: throttle up 76 / down 51 or 12 per tick, the brake with the PBS rates
unless ABS). Reloaded keeps the shaping only for binary inputs (keys). Non-binary devices (gamepad stick and
triggers; later wheels and pedals) are applied in the tick they arrive, without ramp or rate limit
(`CarModel.steer_analog` / `pedal_analog`): steering angle +0x18 = `analog_target(x)`, a smooth symmetric curve
through the game's angle table (0 inside the dead zone |x| < 3/35, then linear through 0 and the table values up to
the game's largest joystick angle 28.5 units at full stick; unlike the game 0 at the centre, where the game's step 0
is 0.2 units right); pedals = trigger × 255 (1.0 = 255; a falling throttle keeps the game's analog fall rate, 51 per tick, 12 with the clutch open, so the free-revving rpm does not snap down when a trigger is let go), throttle and brake are independent (the game's axis zeroes the throttle while the brake is pressed; `verify/pedals.gd`). Keys: both pressed at once also run both ramps (the game lets the throttle win).
Everything after the input (the `0x40e05` speed term, the halving above brake pedal 200, the physics) is unchanged.
Per input (steering, pedals) whichever device was used last acts. The HUD shows the steering device, the steering
angle and the angle the front axle uses. The game's joystick rate limit is not ported (and not compared any more:
`verify/emu/steer_input.py` checks the keyboard path only; toolkit/docs/EXE.md describes `0x4853c`); `CarModel.exe_analog_pedals` (test only, for
`verify/aids.gd`'s analog brake case) keeps the game's analog pedal axis.

Options:

- `CarModel.fix_steer_overflow` (no panel option since 2026-12-29; off = the game): the game reduces the angle by
  steer × v/128 (`0x40e05`), but the 32-bit product overflows from |steer × v| = 128 on, so in the game the reduction
  never exceeds 1/256 circle. On, the product is computed without overflow: at speed the front wheels turn less (held
  key at 200 km/h: 15 instead of 27.5 units), the car scrubs less speed, the lateral limit (`lat_max`) is reached all
  the same.
- "Enhanced: keyboard steering × 2" = the patch option `steer=2` (PBS `0x300` × 2).

Skid marks follow the game's condition (`0x671dc`): per axle, slide amount (`+0x405/+0x409`) ≥ 60 with axle
flag 1 or 2. On a flat road that is mainly locked-wheel braking (brake pedal > 245) and real slides; cornering
at the grip limit and full-throttle starts leave none. Drawing (NFSSE Reloaded): per wheel a continuous strip in the
tyre's width under the centre of the drawn tyre's contact patch (wheel centre of the car model, half a tyre
width inboard; without a model the old box's axles), laid on the drawn (interpolated) body, so it ends under
the tyre, never ahead of it; the steered front wheels' offset is ignored. `skid_marks.gd` (`SkidMarks`): one ring
buffer for every car, live strips per car and wheel; the opponents draw theirs the same way (their own `skid_f` /
`skid_r`, their CarMesh wheels), kept on a player-only reset, ended on their restart, cleared with a new road.
"Squeal" in the HUD is the squeal condition of
`0x41709` (no sound attached).

## Tracks

The track selector under the car list switches between "Test ground" (flat ground) and every track found in
`gamedata/tracks/<T>/`. Track data is EA data: `gamedata/tracks/` is ignored by git, keep it that way. A track
needs the first file, the others are optional. All of them are made by `build_assets.py` (steps `road`, `glb`,
`horizon`, `anim`; sources and single commands in [ASSETS.md](ASSETS.md)):

- `<T>_road.json`: the "virtual road" of the game's track file, the only track data the car physics reads
  (toolkit/docs/FORMATS.md "TRI track files"). Required.

- `<T>.glb`: the visual model, optional (without it only the debug lines of the road are drawn). Made by the
  toolkit's `track_glb.py` (step `glb` of build_assets.py) in the layout of the glb that AndyGura's
  [tailslab](https://github.com/AndyGura/tailslab) (formerly nfs-resources-converter) and Blender made before; its
  rules were learned from that converter (Apache 2.0). Terrain strips the game does not draw are left out, and
  `<T>_overlaps.json` lists the terrain pieces (cut by the exporter where far road parts overlap), fences and
  props that `track_overlaps.gd` shows only while the camera is nearer to their own leg (CL3, AL2 / AL22). Godot imports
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
  entry (`{"half": [x, y, z], "mass": m, "inertia": i}`, nothing writes it yet; the traffic models' PDN values are a table in `traffic.gd`) or else the 3D model's box with mass 1,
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
  "Race simulation" in [SETUP.md](SETUP.md)): the finish line is 181 nodes before the end
  (45 blocks). Past it, and when rolling back below segment 12 (the car is also held at z >= 18 m there), the game
  takes the car over: throttle off, handbrake, full lock 6 ticks one way and then the other until the car stands
  across the road, then brake 250 with the steering following the slide until it stops. NFSSE Reloaded does the
  same (with the handbrake); the car stops about 160 nodes before the end (AL1 at 237 km/h: turned across the road
  in 35 ticks, stopped after 8.1 s, no crash). The HUD shows "NOT RACING (start area)" / "FINISHED"; R resets to the start. Should a
  car still leave the road data (race simulation off, or the turn fails), NFSSE Reloaded puts it back at the start
  once it is 2 m past the last node or behind node 0 along the road, or 10 m below the road (the game has no road
  there: its block loader waits for a key past the end of the data). Circuits have no ends.
- Laps and the finish on circuits (2026-12-11, `race_order.gd`, `race_end.gd`; toolkit docs/EXE.md "Race positions
  and results"): every racer's lap counter starts at 1 and goes up when its segment wraps from the last node to below
  2 (the line is node 0; the grid, nodes 18 ... 32, lies past it, so the first lap is shorter). **Reloaded deviation**
  (owner 2026-12-11): a lap that has begun runs through. The game takes a lap off when a car drives back over the line
  and counts it again, with a new lap time, when it crosses forwards again; Reloaded counts the highest lap reached (a
  high-water mark): only reaching a lap number above every one before records a lap time and starts the next; a reverse
  over the line and the crossing back change neither the lap, the lap's time nor the finish (the race order's progress
  follows a signed crossing count, so it stays continuous). With the race simulation the status is the game's on that
  counter: lap above the race's laps = finished (the take-over as on an open road, so the player's car stops across the
  road just past the line); the game's status 1 (lap below 1) cannot occur. Laps: race
  setup "Laps" / `--laps=<n>` (default 2; the game's menu default is 4). Free driving (race simulation off) has no lap
  limit: circuits never end there, laps are counted on.
- Race order and results (2026-12-11, `race_order.gd`, `results.gd`): per physics tick after every car's tick and the
  collisions, every racer's progress = (lap − 1) × nodes + its fractional node (the game: segment, tie by the distance
  past the node); finished cars first, by finish time (the race time of the first tick past the line / above the
  laps), then the running ones by progress; equal values keep their order. Lap times from the line crossings (the
  first lap from the green light; none after a `--seg` start), best lap. After the player's finish a results table
  (Reloaded's own: place, car, total time, gap to the winner, best lap on circuits; cars still racing as running, filled
  in when they finish; Enter / Escape close it, so do Cancel Race and R). The game's results screens and records
  (menus) are not ported.
- Not ported: downforce, the game's traffic (Reloaded has its own, docs/TRAFFIC.md), car-to-car crashes (documented in toolkit/docs/EXE.md).
- Start grid from the EXE (2026-12-07, toolkit docs/EXE.md "Start grid", Head To Head; `TrackRoad.grid_node` /
  `grid_lateral`): player (slot 7, `CarModel.reset`, `START_NODE` 20) and opponent (slot 6, `Opponent.grid`) side by
  side at node 20, lane width w = whole metres of node 10's right verge / its right lanes; player +w/2, opponent
  −w/2 (+w on the one-way CY roads, whose node 0 has no left lanes; TR3: opponent −w more, node 20 has 2 left lanes
  and 1 right lane), heading along the road; the opponent random 0 ... 1 m further in world z (the EXE's random,
  `Opponent.grid(…, ahead)`, fixed in the checks). AL/CL +2.5 / −2.5 m, CY +7.5 / +2.5, TR1 ±4.5, TR2 ±4, TR3
  +2.5 / −7.5, TR4 ±3.5, TR5 ±7, TR6/TR7 ±3. Approximations: the EXE's human on open roads takes world x = the
  lateral offset and ignores the node's own x (up to 0.66 m at node 20; Reloaded measures from the node line); the
  driver record's lane offset (`+0x33c`, 0 for Head To Head's record H) is not used. The staggered grid of a single
  race (2026-12-11, `--field`, race setup "Single race"): car 0 ... 7 → slot 7, 6, 2, 3, 4, 5, 1, 0
  (`Opponent.FIELD_SLOTS`), node 32 − 2 × slot, the same laterals by slot parity, the player (slot 7) on node 18
  without random (`Opponent.put`, main.gd `_player_grid`); docs/AI_DRIVER.md "Full field". The doc names node 20
  for TR3's "2 left lanes, 1 right lane" test, the code tests the slot's own node: the same on TR3 (2 / 1 on every
  grid node 18 ... 32), so no difference. Checked by `verify/ai_start.gd` (Head To Head) and `verify/full_field.gd`. Before: node 18 + 3 m in the right lane (from the converter's notes), the
  opponent 3.5 m left of the player.

### Collision data in Blender

`python3 ../toolkit/nfsse/collision_glb.py [TR1 ...]`, run from `gamedata/`, writes `gamedata/analysis/<T>_collision.glb` (ignored: EA-derived) from the
road JSON: what the physics tests, every segment straight along its own node as `0x40230` does it. Barrier
ribbons 1 m high (orange = wall type 0, yellow = other types), red strips where the car's centre is stopped
(barrier − 0.96 m), white verge lines, the node line coloured by node mode, empties `seg_<n>` every 10 nodes,
red boxes `prop_<i>_hit` = the car-centre area that knocks a prop over (grey: outside the barriers), magenta
poles `WRAP_<seg>_bank<deg>` at the heading wraps that cause the phantom collision (TODO.md).
In Blender: File > Import > glTF 2.0 the converter's `gamedata/tracks/<T>/<T>.glb`, then `gamedata/analysis/<T>_collision.glb`,
both with the default options: they line up (same frame, no transform needed). Viewport shading: Solid, Color =
Material shows the colours; prop indices and lateral offsets are custom properties of the box objects.
Check in Godot: `Godot --path . -s res://verify/collision_overlay.gd -- --track=TR4 --seg=713` (screenshot
into `gamedata/analysis/`). `python3 ../toolkit/nfsse/track_anomalies.py --spots` (also from `gamedata/`) ranks the data anomalies per track
(`gamedata/analysis/<T>_anomalies.txt`); `verify/phantom_drive.gd` drives the circuits and logs every push with its source.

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
- Side art (Reloaded, per car: all eight cars, not the Warrior; panel Lighting → Cockpit "Cockpit side art", default on,
  `--cockpitsides=off`): on a window wider than 4:3 the picture goes on to the left and right, the original stays
  complete and unchanged in the middle; beyond the side art (wider than about 2.5:1) the strips remain. Own drawings,
  no game pixels: `assets/cockpit_sides/<CAR>/sides.json` with `width` (columns per side), `height` (480), `left` and
  `right` (RGBA PNGs of `width` x 480 with the columns x < 0 and x >= 640 only, alpha 0 = window; imported as "Image",
  so lossless and without mipmaps), `mirror.rect` (the completed interior mirror, art coordinates, corners inclusive, x
  may exceed 639) and optionally `door_mirror`. `cockpit.gd` joins them with the exported dash picture in memory, so the
  joins are filtered like any other place, and tints all of it with the cockpit light. For a car without side art, with
  the switch off or on a 4:3 window nothing changes.
- Live door mirror (Reloaded, part of the side art): `door_mirror` has the glass (`rect`, and `outline` for the shape the
  picture is cut to) and its camera: `eye` (m from the driver's eye in the view's frame: x right, y up, z back), `yaw`
  (degrees outwards from straight back), `pitch`, `fov` (across the glass). Drawn like the interior mirror, with the
  same environment and tunnel fill; the own car is hidden in both, the strip of its flank in the glass is painted. Its
  viewport renders only while part of the glass is inside the window: at 16:9 and 21:9 on every car (the Viper's shows
  only its inner end at 16:9).
- Projection centre per car, high above the middle: row 240 + trunc((PBS `0x370` − 108) × 480 / 200) of the
  art (Viper: 164, 34 % from the top), so the road shows between horizon and hood as in the game.
- Steering wheel frames by the game's steering angle limits, with the covered tach and speedometer parts.
- Needles from the dial points (1024 rpm and 10 mph per point, stop at redline + 980 rpm), colour and width
  from the EXE's table; the digital speedometer of the Corvette and the Warrior.
- Gear lever animation along the gate (old gear, neutral row, new gear) during a gear change; none while the map is on, as in
  the game. Reloaded: with side art that has `gear` (the framed field in the gate picture, art coordinates, corners
  inclusive) it is shown where the map would be, at the window's right edge.
- Rear-view mirror: a second camera (fov 70 across the mirror) rendered into the mirror rectangle. With side art the
  mirror is whole: same picture scale, the fov grows with the width (Viper 99 -> 198 columns, NSX 97 -> 195: 70 -> 109 degrees;
  512 TR 97 -> 149, Supra and Corvette 94 -> 143: 94 degrees; RX-7 87 -> 136: 95 degrees),
  straight back stays in the middle.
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


## Game HUD

`hud.gd` draws the game's race HUD from the HUD archive (`MASKHI.FSH`, see [SETUP.md](SETUP.md)) over the 3D view, fed from
the ported state. Read from the EXE (640×480 code path; addresses in the comments of `hud.gd`), not compared in
the game:

- Own drawing (Reloaded): the bar and the map are drawn antialiased at the window's resolution in the style, places, sizes
  and colours of the game's bitmaps. Text: Copperplate CC Bold (`assets/fonts/`, SIL OFL 1.1), slanted, slightly
  emboldened and placed glyph by glyph on the game's digits, with their white highlight edge
  (digits, R, N and / without the font's small serifs, which frayed the edge: `assets/fonts/make_hud_font.py`). Still the game's
  art: the bar's five icons, the start lights, the tachometer.
- The bar (`stat`, 32 rows) at the top in every view, with the label `segt` over its left half and `mile`
  (open roads) or `lap#` (circuits) and `head` ("/2") on the right. Values at the game's positions: grey reference time, yellow race time mm:ss.t (circuits: the current lap), speed in mph
  (three red digits, leading zeros blank), gear (R, N, 1 ...), remaining distance in tenths of a mile (open
  roads: segments × 48 / 1600, rounded up) or lap / total laps, race position "n/N" (the race order of
  `race_order.gd`; N = the racers: duel 2, single race 8, time trial 1).
- Outside the cockpit view (modes 1 ... 3 and the old camera): the R&T tachometer bottom left, its red needle at
  425 + 600 × rpm / redline (1/1024 circle) from the tip to a quarter of the way to the centre.
- The map in every view (the game blits one 116×142 buffer at (518, 304) in the cockpit and outside it), `M` =
  on / off like the game's map key (one flag for all views, on at the start; with the map on the cockpit's gear
  lever is not animated, as in the game). Background: outside the cockpit the board (the game: the dithered bitmap `mpbd`
  at (2, 2) of the buffer; Reloaded: a smooth gradient, `hud_map_board.gdshader`), in the cockpit view the dashboard art under it darkened twice by 0.6; a 2-pixel grey frame round the
  buffer. In the cockpit view it scales with the dashboard art (no HUD scale); with the cockpit side art it sits at the window's
  right edge (Reloaded). The map itself (the game): heading-up around the node of the car's segment, 8 track units per pixel, every 16th node joined by
  white lines (TR1: 13.5 nodes, 0x32074) from 29 steps behind to 30 ahead, open roads only up to 60 nodes past the
  finish (EXE table 0xaab4), a red finish line across the road; the racers (player slot 0, opponent slot 1) as a
  dot in the slot's palette colour under the ring `pos1` at their node, or as an arrow (`aro1` bottom = behind,
  `aru1` top = ahead) when off the map; police (head-to-head) as a blinking dot. Reloaded: the same range through every node, the cars' drawn positions
  between the nodes and the road direction interpolated between two nodes (smooth scrolling and turning); dots
  and arrows are own shapes in the same size. Details: hud.gd map notes.
- Laid out like the cockpit art (640×480 scaled to the window height); on a window wider than 4:3 the bar's
  groups, the tachometer and the map are spread over the width as the Enhanced patch does it at 1024×768.
- HUD scale (Reloaded, slider in the game settings panel, `--hudscale=<0.4..1>`, default 0.65): the tachometer and
  the map are drawn at that fraction of the game's size, anchored at their outer bottom corner (tachometer bottom
  left, map bottom right), so they keep their distance to the window's edges. The bar and the start lights keep
  their size. 1.0 gives exactly the game's layout.
- Reloaded's debug overlay is shown at startup (`F3` cycles it: off, text + FPS line, with the frame-time graph;
  the text is renewed 10 times per second),
  left aligned just below the bar (start lights included); with the HUD hidden (`F8`) or without the HUD art it moves
  up to the top left corner.

Approximated or missing:

- Without the race simulation the race clock starts at the reset and runs with the simulated time, and the bar
  is drawn from the start. With it, the game's race clock, start lights and bar timing (see "Race start").
- Grey reference time: open roads show none (the game: the record of the track section from its records
  table); circuits show the best lap of this run (`[0x5c20c]`, read 2026-12-11), not for a lap begun by a `--seg` start.
- Laps from the race's standings (`race_order.gd`), total laps from the race setup (`--laps`); the game's
  four-second hold of the last lap time is left out; in a race the clock stops at the player's finish (circuits: the
  last lap's time).
- Distance: the finish segment (`[0x5c164]`) is taken as the last node of the road.
- Race position: the game draws the art `head` ("/2"); Reloaded draws N itself. Time trial shows 1/1 (the game: 1/2 or
  2/2 against the track record's split `[0x6ea6c]`; no records in Reloaded). No split time (`splt`), no other race
  modes (`[0x4b8cc]`), mph only. Map: behind / ahead for the arrows from the race positions as in the game; the
  police dot is wired but Reloaded has no police car yet; the finish line's length is approximated.
- Map: the nearest-palette rounding of the game's 0.6 shade is ignored; `--nomap` starts with it off. Reloaded keeps
  the map state over resets (the game turns it on at every race start).
- What the game draws below its 640×384 window in the chase views (rows 416 ... 479) is not known; the
  tachometer and the map are drawn over the 3D view.
