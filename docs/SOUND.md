# Sound: design and tuning guide

The one place for how NFSSE Reloaded plays its sounds: the split between the game's sound logic and Reloaded's own
output stage, the buses and their sliders, the voices of a car, and every constant to tune by ear. What the game
does (which sample plays when, with which volume and pitch) is documented in toolkit/docs/EXE.md "Car sound" and
summarised in [PORT_STATUS.md](PORT_STATUS.md) "Sound".

## 1. Decision (the owner, 2026-12-09): the game's logic, a modern output

Reloaded does not keep the original's 16-channel mixer. Kept, because it is the game's feel: the sound **logic**,
i.e. per physics tick which sample plays with which target volume and pitch (0..127 integers as the EXE computes
them): the engine crossfade through `VOLUME_CURVE` by the smoothed throttle, pitch from the rpm, wind / road noise
by speed and surface, tunnels / bridges / roadside loops / the TR6 and TR7 rules, tyre squeal per axle, the crash
slot choice (`crash_slot`), the shift sound in the cockpit only, the horn. Dropped (it was the old mixer): channel
allocation, priorities and channel masks, the per-channel buses, the 0..127 volume / pan pipeline at the output,
the camera distance / angle maths (`0x7fb58`, `0x7fb2c` by distance, `0x52ac8`). Their side effects go with them:
a one-shot no longer silences the front squeal (shared channel 4 in the game), the shift sound plays while the
front tyres squeal, and one-shots never cut each other (pool).

Files: `sound_logic.gd` (`SoundLogic`: the game's logic per car, its integer targets, bank loading),
`car_sound.gd` (`CarSound`: one car's voices, `AudioStreamPlayer3D`, driven by a `SoundLogic`; the player's car
and every opponent), `sound_buses.gd` (`SoundBuses`: bus layout, sliders, tunnel reverb, closed-cabin stage).
`verify/sound_logic.gd` proves that the logic layer still produces the old integers (section 5).

## 2. Buses (AudioServer) and sliders (game panel, tab Sound)

```
Master             hard limiter (LIMITER_CEILING_DB -0.3 dBFS), the last effect
 └ SFX             "Sound effects volume" 0..127 (the game's option, linear, default 100) + the fixed mix trim
                   (MIX_TRIM_DB -6 dB), tunnel reverb, +3.01 dB pan law
    ├ Cabin             closed cabin only (faded, else off): low-pass, low shelf, small-room reverb; no slider
    │  ├ Player Engine     engine on / off loops of the player's car
    │  ├ Player Tyres      the player's squeal, front and rear axle
    │  ├ Player FX         shift, horn, wall / prop / landing / crash-mode one-shots, car-to-car hits
    │  │                   (+ cabin impact low shelf)
    │  └ Road Noise        wind / road noise (slot 41, the `wind` voice of every car: player and opponents), default 70 %
    ├ Ambient           roadside loop, TR6 tunnel / bridge sounds           (+ cabin low-pass)
    ├ Reflections       the own engine's echoes (section 4, "Reflections: engine echoes") (+ cabin low-pass)
    │  └ Echo left / right / up A, B   six delay lines (AudioEffectDelay, low-pass); no sliders
    └ Opponents         compressor (COMP_*) on the opponents' sum, then the "Opponents" slider (the opponents' master)
       ├ Opponent Engine   the opponents' engine loops, the traffic's    (+ cabin low-pass: CABIN_OUTSIDE_CUTOFF_HZ, faded)
       ├ Opponent Tyres    the opponents' squeal                         (+ cabin low-pass)
       └ Opponent FX       the opponents' one-shots and horn             (+ cabin low-pass)
```

A bus can only send to one created before it: `SoundBuses.ensure` creates SFX, Opponents and Cabin before the groups.

Group sliders: 0..200 % of linear amplitude (100 % = 0 dB = the mix as designed, 200 % = +6 dB, 50 % = -6 dB,
0 % = muted), default 100 %, live, a Reset button, the dB shown in the label. Command line defaults:
`--vol-player-engine=`, `--vol-opponent-engine=`, `--vol-player-tyres=`, `--vol-opponent-tyres=`,
`--vol-player-fx=`, `--vol-opponent-fx=`, `--vol-ambient=`, `--vol-road-noise=`, `--vol-opponents=` (percent).
**Opponents (2026-12-13)**: the last slider is the master over the three opponent groups, the `Opponents` bus's own
volume, which acts after its compressor (the compressor sees the groups' sum as before; the slider only scales what
comes out). With it the opponents can be set against the own car in one move, as the sims do with their "opponents"
master (see "Tyres" below).

**Closed cabin (2026-12-14, Reloaded only).** When the drawn view is the real cockpit (mode 0 with the dashboard:
`cockpit.visible` in main.gd), the player sits in a closed cabin: the world outside comes through the body and the own
car is heard through it. Not in the bumper camera (mode 1), not in the look-back bumper view from the cockpit, not in
the chase / crash / start views and not in mode 3 as the cockpit's fallback without a dashboard export. main.gd sets
`CarSound.closed_cabin` per frame; the player's `CarSound.tick` passes it to `SoundBuses.set_cabin`. It is separate
from `in_car` (the game's cockpit logic: shift sound, wind x 6 / 10, pan), which stays on in the bumper camera. The
panel's sound view override applies to both: "Always cockpit" (`sound_view` 1) = closed cabin in every view,
"Always outside" (2) = never.

Basis: a car body's sound insulation rises with frequency roughly by the mass law, about 5-6 dB per octave from a few
hundred Hz; material figures relative to 125 Hz are about -7 dB at 500 Hz, -15 at 1 kHz, -17 at 2 kHz and -19 at
4 kHz. A cabin sounds muffled because the highs are gone, not because of extra bass, so the stage is built on
first-order (6 dB/octave) low-passes aiming at about half to two thirds of those figures, and the bass shelves stay
small (the high-shelf version of 2026-12-14 sounded far too bright, and turning it up only made the bass extreme).
What the stage does, at "Cabin damping" 100 %:
- the world outside: a first-order low-pass at `CABIN_OUTSIDE_CUTOFF_HZ` (400 Hz: -4.1 / -8.6 / -14.2 / -20.3 dB at
  0.5 / 1 / 2 / 4 kHz) on the three Opponent buses and on Ambient (roadside loops, TR6 tunnel / bridge sounds). Until
  2026-12-14 a 12 dB/octave low-pass at 1500 Hz (2500 Hz on the opponents in all views from the seat before that);
- the own car: Player Engine, Player Tyres, Player FX and Road Noise sum into the Cabin bus: a first-order low-pass at
  `CABIN_OWN_CUTOFF_HZ` (650 Hz: -2.0 / -5.3 / -10.2 / -16.1 dB at 0.5 / 1 / 2 / 4 kHz; aimed at about -3 / -6 / -11 /
  -14), a low shelf of `CABIN_LOW_SHELF_DB` (+1 dB, +2.5 until 2026-12-14) below `CABIN_LOW_SHELF_HZ` (120 Hz, body
  boom), then a small-room reverb (early
  reflections: `CABIN_ROOM_*`, room size 0.1, damping 0.9, predelay 5 ms, wet 0.08). It does not touch the tunnel
  reverb on SFX: the cabin's room comes first and both act in a tunnel, the tunnel's tail on everything;
- impacts: Player FX gets another low shelf of `CABIN_IMPACT_DB` (+2 dB, +3 until 2026-12-14) below `CABIN_IMPACT_HZ` (150 Hz) on top
  (walls, roadside objects, landings, crashes, car-to-car hits). The shift sound and the horn live on Player FX too and
  get it as well: they are inside the car anyway, and the shelf is below their main energy;
- Road Noise carries the opponents' wind too: it goes through the cabin stage with the own wind (heard through the
  body as well; next to their engines the opponents' wind is quiet, so splitting it off was not worth a bus).
Godot's shelf filters take their `gain` as the cookbook's A (the shelf is A², one stage): `SoundBuses.shelf_gain`
converts dB to 10^(dB / 40). The low shelf boosts add up to about +3 dB below 120 Hz on the impacts; the hard limiter
on Master catches what sums up.

Godot's low-pass is not first order by itself: `AudioEffectLowPassFilter` (AudioFilterSW) runs one RBJ-cookbook biquad
per stage, `FILTER_6DB` = one stage = 12 dB/octave (the name is misleading), and at the default resonance (Q) 0.5 its
two poles coincide (-6 dB at the cutoff). Q never adds a peak below 0.707; below 0.5 the two poles are real and split,
w0 (S ∓ sqrt(S² - 4)) / 2 with S = 1/Q, with 6 dB/octave between them. `SoundBuses.set_first_order_lowpass` uses
that: one pole at the wanted cutoff, the other fixed at `CABIN_OPEN_HZ` (20 kHz, at most 0.48 x the mix rate), both
pre-warped for the bilinear transform (tan(pi f / fs)); Godot's cutoff = their geometric mean, resonance = w0 / (sum of
the poles), e.g. 650 Hz at 44.1 kHz: cutoff 7180 Hz, resonance 0.082. The result is -3.01 dB at the cutoff, no peak
(at most 0.00 dB over the whole band) and 6 dB/octave up to about 10 kHz. At the open end both poles sit at 20 kHz,
Q 0.5: the same filter as the plain one there.

"Cabin damping" (panel slider, 0..200 %, default 75 % (by ear), `--cabin=<percent>`, `SoundBuses.cabin_damping`; not part of
"Reset mixer") scales the high-frequency loss over the whole range: both cutoffs logarithmically between
`CABIN_OPEN_HZ` and their 100 % value, above 100 % extrapolated further down to at most `CABIN_CUTOFF_MIN_HZ` (200 Hz:
reached at 200 % by both, about twice the dB loss of 100 % on the own car). The bass shelves (dB) and the room's wet
level scale linearly with the damping only up to 100 % and stay at their designed values above it, so more damping
never means more bass. 0 % = no cabin effect at all (every effect off).

"Cabin room" and "Cabin room width" (panel sliders, 2026-12-15, for tuning by ear; not part of "Reset mixer"): the
small room's wet level at full cabin strength (0..`CABIN_ROOM_WET_MAX` 0.5, step 0.01, default `CABIN_ROOM_WET` 0.08,
`SoundBuses.cabin_room_wet`; still scaled by the damping and faded with the stage) and its stereo spread (0..1, step
0.05, default `CABIN_ROOM_SPREAD` 0.5, `SoundBuses.cabin_room_spread`; set on the reverb at once). At their defaults the
bus is exactly as before.

**Cabin fade (2026-12-13; the owner heard the sound glitch on a view switch).** The cabin effects are not switched
hard (`set_bus_effect_enabled` can click). `SoundBuses.set_cabin` only sets the target: going in, every cabin effect is
enabled at once at its neutral end (low-passes at `CABIN_OPEN_HZ`, 20 kHz, next to transparent; shelves at 0 dB; room wet
0) and swept to its full value over `CABIN_FADE_S` (0.15 s; the cutoff logarithmically, shelf dB and wet linearly:
strength = `cabin_mix` x damping, min(damping, 100 %) for the shelves and the room); going out, swept back and disabled at the neutral end (`SoundBuses.update_cabin`,
driven once per drawn frame by the player's `CarSound._process`, parameters written only while the mix changes). The
player car's first tick sets it at once (no fade at start-up); headless, the target and the enabled state are right
without a frame in between (`verify/sound_mixer.gd`).

**Road Noise: the one default that is not 100 %.** Its default is 70 % (-3.1 dB; the fourth field of
`SoundBuses.GROUPS`, also what "Reset mixer" returns to): the owner found the wind / road noise too loud against the
rest at 100 % (2026-12-09, by ear) and wanted it at 60..75 % with the rest of the Ambient group unchanged, so the
`wind` voice got its own bus. Only the bus level changes: the logic (slot 41 volume / pitch, the tunnel crossfade and
wind fade) is untouched, the tunnel reverb still sits on SFX behind it.

**Headroom (2026-12-13; the owner heard a full field with 2 ... 3 opponents right beside the camera in heavy
limiting).** Why it happened (by reading the code, then computed with `verify/sound_levels.gd`): single voices sat at
full scale (a full-throttle engine has logic level 0 dB, the SFX bus only took 2.1 dB off); main's near law lifted every
opponent voice within about 10 m by up to +15 dB to the +1 dB cap, the quiet ones too (off-throttle loop, squeal), so a
near opponent was two or three voices at the cap, louder than the own car; the 3:1 compressor could not hold three
such cars and the limiter worked all the time. The grid check passed because the grid's cars stand 8 m and more apart.
Four changes, in the order the signal meets them:
- **Near field** (`car_sound.gd`, section 3 "Opponents' distance law"): the distance boost is capped at `OPP_NEAR_DB`
  (0 dB): a near voice is never louder than its logic level.
- **Level budget for the opponents' sum** (`car_sound.gd`, `CarSound.field_db`), the first stage: per drawn frame
  `main._place_listener` power-sums the intended gains of every opponent loop voice (engine on / off, front / rear
  squeal, horn; the distance law + `view_db` x Godot's max_distance fade, at the level before the pan-law
  compensation; not the one-shots, not the wind, not `field_db` itself, not the sample peaks, not the sliders:
  `CarSound.field_target_db`). Above `OPP_BUDGET_DB` (0 dB, about one full-throttle opponent right beside the player)
  the excess is taken down at `OPP_BUDGET_RATIO` 4 : 1; `field_db` eases towards that target, down at
  `FIELD_DB_ATTACK` 30 dB/s, up at `FIELD_DB_RELEASE` 10 dB/s, and is added to every opponent voice (its wind and
  one-shots too). Deterministic on purpose: it follows the levels the logic and the distance law ask for, not the
  signal, so it cannot pump with a sample's waveform, does not feed back (the sum never includes `field_db`), works the
  same headless and is checked by numbers; and a pack is quieter by a known amount, the same every time. The sliders
  stay outside it, so 100 % means "as designed" and a slider is never fought by the budget. Back to 0 dB without
  opponents (also at once when the field is removed, `_clear_opponents`, and at main.gd's start).
- **Mix trim** (`sound_buses.gd`): `MIX_TRIM_DB` -6 dB on the SFX bus volume (`set_master`: 20 log10(effects volume /
  127) + trim), apart from the pan-law calibration `PAN_LAW_DB`. Every level below the "Sound effects volume" is
  6 dB lower; the relations inside the mix do not change.
- The compressor and the limiter stay as they were (constants unchanged); with the budget in front the compressor only
  catches peaks, one-shots and sliders above 100 %, the limiter is the safety net:
- `Opponents`: an `AudioEffectCompressor` on the sum of the three Opponent buses (threshold -1 dB, ratio 3:1, attack
  10 ms, release 250 ms, no make-up gain). Its threshold is on the per-channel peak at that bus, where a centred voice
  is still 3 dB down (the pan-law amplifier comes after it, on SFX); a voice fully to one side is 0.26 dB down on its near
  channel with the stereo width 0.75 (0.97 dB with the old 0.5; section 3 "Stereo width"), so a single opponent voice
  (at most its logic level) still stays under the threshold, and the pack below leaves the compressor idle. Without opponents nothing passes through it. The player's buses bypass it: the own car is never ducked (no sidechain: a
  sidechain from the player's engine would duck the opponents whenever the player revs, which is not what was asked).
  The opponents' wind is on Road Noise and is not compressed (it is quiet: x 6 / 10 of the outside view).
- `Master`: an `AudioEffectHardLimiter` as the last effect (ceiling -0.3 dBFS, release 0.1 s): the safety net for
  whatever still sums up (several near cars, the pan law's up to +2.75 dB on the near ear at the stereo width 0.75, the
  reverb, sliders at 200 %).
  Not a level knob.
The +3.01 dB pan-law amplifier on SFX stays (calibration: it only puts a centred voice back at the logic level); the
headroom under it is the "Sound effects volume" default 100 / 127 (-2.1 dB). Estimated levels (headless: no mixer, so
`verify/sound_levels.gd` computes them from volume_db, the sample peaks, the bus gains and the compressor's static
curve, per channel; "power" = the voices uncorrelated, "coherent" = all sample peaks in phase, the bound), AL1 grid
and start, player at full throttle from the green light:

| case | Opponents bus in (power / coherent) | compressor | Master before the limiter (power / coherent) |
|---|---|---|---|
| duel CZR1 beside, chase far | -0.3 / +4.2 dB | -0.5 dB | +1.1 / +4.5 dBFS |
| duel CZR1 beside, cockpit | -0.2 / +4.2 dB | -0.5 dB | +1.7 / +5.4 dBFS |
| full field, chase far | -8.6 / +2.3 dB | 0 dB | -4.7 / +3.7 dBFS |
| full field, cockpit | -8.7 / +2.2 dB | 0 dB | -2.6 / +4.4 dBFS |

(2026-12-11, measured before the outside-view attenuation `view_db`, section 3 "Listener"; with it the opponents in
the chase far rows are 2.5 dB lower, e.g. full field chase far: Master power -5.1 dBFS.) So a near duel opponent at full
throttle with the player's own engine already reached the limiter (its +1 dB cap was main's tuning, section 3), the
grid of a full field did not (its cars stand 8 m and more apart).

Since 2026-12-13 (near cap, budget, trim; `verify/sound_levels.gd`, AL1, full field: TSUPRA, LDIABL, P911 ...). The
pack: three of the field's cars at 3.5 m left, 3.5 m right and 4 m behind the listener, each at full throttle (engine on
127) with a front squeal, the player at full throttle (11 s after the green light). "before" = the same voices through
the law before this change (main's near boost up to +1 dB, no budget, no trim), computed in the script:

| case | opponents' sum (budget's view) | budget `field_db` | Opponents bus in (power / coherent) | compressor (power / coherent) | Master before the limiter (power / coherent) |
|---|---|---|---|---|---|
| pack, chase far, before | | | +1.2 / +8.9 dB | -1.4 / -6.6 dB | **+1.6 / +5.9 dBFS** |
| pack, chase far, now | +2.5 dB | -1.86 dB | -4.2 / +2.8 dB | 0 / -2.5 dB | **-7.3 / -1.5 dBFS** |
| pack, cockpit, before | | | +3.7 / +11.4 dB | -3.1 / -8.3 dB | **+2.8 / +7.2 dBFS** |
| pack, cockpit, now | +5.0 dB | -3.75 dB | -3.5 / +3.4 dB | 0 / -3.0 dB | **-5.9 / -0.5 dBFS** |
| full field grid + start, chase far, now (max over the run) | | 0 dB | -11.2 / -0.3 dB | 0 / -0.5 dB | -11.1 dBFS power (worst frame -3.2 coherent) |
| full field grid + start, cockpit, now (max over the run) | | 0 dB | -8.7 / +2.3 dB | 0 / -2.2 dB | -8.6 dBFS power (worst frame -1.5 coherent) |
| pack, chase far, `REF_DISTANCE` 3 m (2026-12-13, `view_db` -8.54 dB) | -3.5 dB | 0 dB | -8.3 / -1.4 dB | 0 / 0 dB | **-12.0 / -4.3 dBFS** |
| full field grid + start, chase far, `REF_DISTANCE` 3 m (max over the run) | | 0 dB | -17.3 / -6.3 dB | 0 / 0 dB | -17.1 dBFS power (worst frame -9.3 coherent) |
| pack, chase far, stereo width 0.75 + rear shading (2026-12-15) | -3.5 dB | 0 dB | -8.0 / -1.1 dB | 0 / 0 dB | **-11.8 / -4.1 dBFS** |
| full field grid + start, chase far, stereo width 0.75 + rear shading (max over the run) | | 0 dB | -16.9 / -6.1 dB | 0 / 0 dB | -17.1 dBFS power (worst frame -9.1 coherent, measured at 0.8) |

The budget does not act at the grid and the start (cars 8 m and more apart, `field_db` stays 0); in the pack it takes
1.9 dB (chase far) / 3.8 dB (cockpit) off; with `REF_DISTANCE` 3 m (section 3, "Output stage") the chase far pack is
6 dB lower through `view_db` and the budget no longer acts there (the cockpit rows are unchanged). The wider stereo of
2026-12-15 puts the side voices about 0.7 dB higher on their near channel (estimate per voice on its louder ear), the
rear shading the car behind 1.5 dB lower: the pack and the start move by +0.3 ... +0.4 dB, the compressor stays idle. Of the about 9 dB the pack lost at Master, the trim gives 6 dB, the near
cap and the budget the rest (the near cap takes only about 1.5 dB off a full-throttle engine, whose logic level is
close to 0 dB, but 7 dB and more off its squeal and up to 15 dB off the quiet loops). The coherent bound (every sample peak in phase) stays just under 0 dBFS, so the
limiter can still touch a pack's peaks now and then: that is its job.

**Tyres: one slider per side (Player Tyres / Opponent Tyres), not one shared.** Consumer racing games usually
offer only Master / Music / Effects (sometimes Engine); sims split by category (engine, tyres, wind, surfaces)
for all cars and add one "opponents" master on top (Assetto Corsa, as remembered, not re-checked). Our grouping
already splits engine and FX by player / opponent and had no opponents master (it has one since 2026-12-13, on top of
the split groups), so a shared Tyres slider would be
the one category where the opponent's level cannot be set apart, and that is exactly the known tuning issue (the
opponent's squeal was too loud: it plays `SQUEAL_DB` = -6 dB below the player's). Split: the same tuning power as
"category x opponents master" with one layer less; the price is one more slider.

## 3. Voices of a car (`car_sound.gd`)

Every car (player and opponents) has the same voice set, each an `AudioStreamPlayer3D` on the car's drawn body
(+x = left, +z = forward): engine on-throttle and off-throttle loop (at the engine: front, mid or rear by car),
wind / road noise (above the cabin), front and rear squeal (at the axles; in the cockpit the front one sits on the
side the game pans it to by the lateral acceleration), horn (at the nose), a pool of one-shot voices (oldest cut
when all are busy; at the wall's side, at the nose for a roadside object, a car-to-car hit at the contact point).
The player's car also has the track sounds: roadside loop (beside the car on the game's side), TR6 tunnel one-shot
(random side), TR6 bridge rattle (restarted every tick as in the game). Logic volume v (0..127) and the slot
header's volume h give the level `20 log10(h / 127 x v / 127)` dB; pitch p gives the rate as the game's library
(`(p - 64) x range / 64` semitones plus the header's detune).

**The player's car is 3D, heard from the camera; the other cars are heard from the player's car (see "Listener"
below), not a centred 2D voice.** The game
has two mixes: the cockpit (distance 1, centred) and the outside views (camera distance and angle). In 3D the
camera does both by itself: in the cockpit the engine sits a metre ahead (or behind, for the mid / rear engines),
the axles at their places, the wind around the cabin; in the chase views the same voices come from the car with
distance, direction and Doppler. The logic is therefore always evaluated at the game's cockpit values (distance 1,
angle 0), and the game's remaining view rules stay in the logic or map onto the buses:
- wind x 6 / 10 in the outside views (logic, unchanged: the game's cabin is *louder* in wind and road noise);
- shift sound in the cockpit views only (logic);
- the cockpit squeal side by the lateral acceleration (logic -> the front voice's lateral position);
- inside the closed cabin (the cockpit view with its dashboard, not the bumper camera) the world outside is muffled
  and the own car is heard through the body (Reloaded, section 2 "Closed cabin").
A centred 2D voice would have needed the old distance / pan maths again for the outside views and Doppler only
for the opponents.

### Listener (2026-12-11)

The owner: in the outside views a car right behind the player was far too loud, because the listener was the camera,
which sits 4 ... 6 m behind the car: a car behind was nearer to it than the player's own car. Now:
- `main.listener`, an `AudioListener3D` (current on the root viewport; the mirror's `SubViewport` is no listener), is
  placed every drawn frame after the camera (`main._place_listener`): position = the **driver's head** on the drawn
  body (`main.listener_head()`: the cockpit eye, x 0.4 m left, y = eye height PBS 0x36c), orientation = the camera's
  (left / right as in the picture, also while looking back), Doppler tracking `IDLE_STEP` (its own movement = the
  car's velocity). The head rather than the car's centre: the same place as in the cockpit view, so a view switch does
  not move the other cars. In the views from the seat (cockpit, in-car centre) the listener is the camera itself, so
  nothing changes there; in the bumper look-back it is the head with the bumper camera's orientation.
- **Eased position (2026-12-13; the owner heard the sound glitch on view switches).** Between the camera (views from
  the seat; the in-car centre camera is 0.4 m beside and below the head) and the head the listener's position moved
  in one frame (also between the two views from the seat: cockpit eye and in-car centre camera are 0.4 m apart), and
  Godot's Doppler tracking made a velocity of it (an opponent's pitch blip). Now any jump of its place in the car
  body's frame by more than `main.LISTENER_JUMP_M` (0.05 m) in one frame is eased over `main.LISTENER_EASE_S` (0.1 s,
  smoothstep; otherwise the listener is exactly on the camera / head) in the car body's frame (not in world space: the car moves at up to
  80 m/s); the orientation stays the camera's, `listen_shift` follows the eased listener - camera. At start-up and after
  `_reset` (a teleport) it is set at once and its Doppler tracking starts anew at the new place (Godot's tracker would
  take the jump for a velocity).
- **The player's own car keeps the camera's mix**: its `CarSound` is shifted by `listen_shift` = listener - camera
  (world space, set by `_place_listener`; the whole voice set moves, a car-to-car hit's world position too). Every own
  voice is then at the same offset from the listener as the real one from the camera, so distance (the 0x7fb2c-like
  law), direction, Godot's max_distance fade and Doppler (the relative velocity) are exactly the camera's: in the
  chase far view the engine is at -8.4 dB by its 7.8 m (verify/sound_levels.gd: equal to the camera law to 0.05 dB).
  Zero in the views from the seat.
- **The own car has no Doppler (2026-12-13).** Shifting the voice set by `listen_shift` made it jump by up to 6.5 m in
  one frame on a view switch and swing around the car while looking back; Godot derived a velocity from that and
  bent the pitch of the own engine (the glitch the owner heard). The player's voices have `doppler_tracking`
  DISABLED; the opponents keep theirs. Godot 4.7 (scene/3d/audio_stream_player_3d.cpp, 4.7-stable) skips the whole
  Doppler step for such a player: the listener's velocity is only read inside it, so the own engine is not detuned by
  the car's speed either. Lost: only the small pitch shift of the own voices while the chase camera lags behind or
  swings around the car, which the game did not have.
- `CarSound._out` measures from the viewport's current `AudioListener3D` (`CarSound.ear`), falling back to the camera
  (tests without main.gd).
- **The outside views are quieter for every car** (the owner, 2026-12-11: "for everything, not only the own car"):
  every opponent voice gets `CarSound.view_db` on top of its distance law, the own engine's level in the current view
  minus its level in the cockpit, by the player's law (incl. Godot's max_distance fade) at the engine-to-camera vs
  engine-to-head distance (`CarSound.view_target_db`, set by `main._place_listener`). Measured (verify/sound_levels.gd,
  equal to the own engine's difference to 0.01 dB), since `REF_DISTANCE` 3 m (2026-12-13): cockpit and in-car 0 dB,
  chase near about -5.3 dB (computed: its engine is 5.4 m from the camera), chase far -8.54 dB (7.8 m); with 6 m they
  were -0.12 / -2.52 dB and the owner found the outside views hardly quieter than the cockpit. The start camera much
  more (38 m behind at first). Only the level: direction and Doppler stay the listener's on the car, so a car behind
  does not become louder again. Eased at `VIEW_DB_RATE` 40 dB/s (a view switch to chase far ramps in about 0.21 s,
  no click; it was 12 dB/s for the 2.5 dB of the 6 m law). The player's road noise / ambient sounds are the own car's and have the camera mix anyway.
By distance alone, opponents are therefore louder than before in the chase views when they are beside or ahead of
the player (nearer to the head than to the camera) and quieter when they are right behind it: an engine 5 m behind is now as loud as one
5 m ahead (since 2026-12-15 1.5 dB quieter and duller: "Rear shading" below) and not louder than one 5 m beside (the side
one gets the pan law's +2.75 dB on the near ear at the stereo width 0.75); with the camera as the listener the one behind
was 2.2 m from it.

### Opponents' distance law (main's tuning, carried over 2026-12-11; near field capped 2026-12-13)

main tuned the old `OpponentSound` before the merge (5e7c3de, 2026-12-10, by ear: "carry further with distance", a
full-throttle car was nearly inaudible at 50 m): Godot's inverse distance model with `unit_size` 16 m, volume -3 dB,
`max_db` +1, `max_distance` 400 m, air absorption -12 dB (Godot's units: -24 dB real), the equal-power centre loss uncompensated. The merge first
put the opponents on the player's law (above), which made them 2.5 ... 4.5 dB quieter from 16 m on. Now every voice of
a `CarSound(false)` uses that tuning again (`CarSound.opponent_db`, the `OPP_*` constants; the player keeps its law):
`volume_db = min(logic dB + OPP_VOLUME_DB + 20 log10(OPP_UNIT_SIZE / d), OPP_MAX_DB) - 3.01`, Godot's
`1 - d / OPP_MAX_DISTANCE` fade, the high shelf by the distance only, up to `OPP_FILTER_DB`. The -3.01 dB undoes the
SFX pan-law amplifier for the opponents, so per channel they are exactly where main had them (a full-throttle engine:
16 m -6.4 dB, 50 m -17.1 dB, 150 m -29.5 dB, equal to main to 0.01 dB; the shared law gave -9.0 / -20.0 / -34.0).
Two things differ from main: d is measured from the listener on the player's car, not from the camera (in the cockpit
the same; in the chase views as described above, which was the point); and the shelf follows the distance only (main's
Godot shelf also took the logic volume in).

**Near field (2026-12-13).** main's law lifted every voice within about 10 m up to the `OPP_MAX_DB` cap (+1 dB): near
opponents were evenly loud whatever their logic level, a quiet off-throttle loop or squeal as loud as a full-throttle
engine (+15 dB at 3 m), and a pack of them drove the mix into the limiter (section 2, "Headroom"). Now the boost is
capped instead of the level: `volume_db = min(logic dB + min(OPP_VOLUME_DB + 20 log10(OPP_UNIT_SIZE / d), OPP_NEAR_DB),
OPP_MAX_DB) - 3.01` (+ `view_db` + `field_db`), `OPP_NEAR_DB` 0 dB: a near voice never exceeds its logic level, so
near opponents keep their logic's dynamics (throttle, lift, squeal below the engine) instead of being evenly loud.
`OPP_MAX_DB` stays as a safety bound (with `OPP_NEAR_DB` 0 it is never reached). From about 11.3 m outwards (where the
boost falls below 0 dB) the law is unchanged: 16 / 50 / 150 m still -6.36 / -17.07 / -29.53 dB (verify/sound_levels.gd);
the owner's far tuning "carry further with distance" is untouched. Example (the check): an engine at logic volume 40
(-10.0 dB) at 4 m comes out at -10.0 dB (main's law: -1.0 dB). The high shelf is unchanged (by the distance only, none
within `OPP_UNIT_SIZE`); `_out`'s shelf correction is generic in `volume_db`, so `view_db` and `field_db` do not move
it.

### Output stage: levels as the game's (calibrated 2026-12-09)

Goal: with every slider at 100 %, a voice the game plays centred in the cockpit (distance 1) comes out at exactly the
logic's level `20 log10(h / 127 x v / 127)` on both channels, as the old 2D players with `AudioEffectPanner` at pan 64
did; the outside views and the opponents follow by distance from there.

What was wrong (the owner heard a permanent engine hum in the cockpit; the old build was 4 dB quieter overall, the
121 Hz engine peak 9 dB): measured with the movie writer (a 500 Hz test tone through one `AudioStreamPlayer3D`, 1 s
per setting, against a 2D reference), Godot's 3D stage did three things to the near voices:
- **near boost + clamp**: the inverse distance model gives `20 log10(unit_size / d)` dB, so with `unit_size` 6 m a
  voice 1.47 m away (the cockpit engine) got +12.2 dB; Godot adds `volume_db` and only then clamps the sum at `max_db`
  (0 dB). The logic's levels were pushed up towards 0 dB (the engine at -14 dB came out at -2 dB), quiet voices most;
  "full level within 6 m" was what was meant, not what Godot does;
- **pan law**: a centred 3D voice reaches each stereo channel at sqrt(1/2) = -3.01 dB (equal power; with any
  `panning_strength`), where the old panner gave unity;
- **off-centre ear**: the cockpit eye sits 0.4 m left of the car's centre line, so the wind voice (0.55 m above the
  centre) was panned hard right (L -21 / R -15 dB in the recording).
Godot's attenuation filter also took the logic volume into its shelf (a quiet voice was damped more than a loud one at
the same distance).

The calibration:
- `CarSound` computes the distance law itself, `ATTENUATION_DISABLED`, `max_db` 0: `volume_db = logic dB +
  min(0, 20 log10(REF_DISTANCE / d))`, d = voice to camera, `REF_DISTANCE` 3 m (6 m until 2026-12-13); Godot adds its
  `max_distance` fade (`1 - d / MAX_DISTANCE`). Updated per tick (`_level`) and per frame (`_process`, the camera
  moves). The distance high-shelf is corrected (`attenuation_filter_db`) so Godot applies `(1 - g) x FILTER_DB` (real
  dB, x the panel's "Distance damping") with g the distance gain at its own reference `FILTER_REF_DISTANCE` 6 m
  (`CarSound.filter_gain`): none within 6 m, -0.5 dB at 6 m, -12.5 dB at 12 m (real since 2026-12-15, twice that
  before), the reference as before the level's law went to 3 m (the outside views are quieter, not duller).
- **`REF_DISTANCE` 3 m (2026-12-13, the owner's decision: the outside views were hardly quieter than the cockpit).**
  The level: 6 m -6.02 dB, 12 m -12.04 dB; the own engine in the chase near view about -5.3 dB, chase far -8.4 dB
  (was -0.1 / -2.3 dB); the opponents follow through `view_db` (section 3 "Listener"); their own distance law is
  unchanged. Every own voice keeps its cockpit level: all sit within 3 m of the driver's ear in the views from the seat
  (the farthest, the tunnel shot, 2.84 m; the P911's engine at -1.7 m 1.8 m; `verify/sound_mixer.gd`). The two that
  did not were moved in, in the same direction from the ear (the pan depends on the direction only): the roadside loop
  `ROADSIDE_SIDE_M` 6 -> 2.8 m (height 1.0 m, about the ear), the TR6 tunnel one-shot `TUNNEL_SHOT_SIDE_M` 4 -> 2.8 m,
  its height 1.5 -> 1.35 m (0.5 m above the ear scaled by 0.7). In the chase views they are therefore nearer to the
  camera and less wide: the roadside loop chase near -4.5 dB (was -1.9), chase far -7.6 dB (was -3.6), its sideways
  share of the direction 0.57 / 0.40 (was 0.83 / 0.68); the tunnel shot -4.4 / -7.5 dB (was -0.2 / -2.2), sideways
  0.57 / 0.40 (was 0.71 / 0.53) (computed for the camera straight behind the car). Against the own engine (-5.3 /
  -8.6 dB there) the roadside loop is about 2 ... 2.5 dB louder than before, the tunnel shot about 1 dB.
- `SoundBuses.PAN_LAW_DB` = +3.0103 dB: an `AudioEffectAmplify` on SFX (effect 1, after the reverb). Every voice on
  SFX is 3D, so a centred one is back at unity (at any stereo width: Godot's stereo law is equal power). A voice fully to
  one side gets +2.75 / -9.30 dB at the stereo width 0.75 (since 2026-12-15; +2.06 / -3.96 dB at Godot's default 0.5
  before, measured 2026-12-09 in the game as +1.9 / -3.7) where the old panner gave 0 dB / silent: side sounds (wall
  hit, roadside loop, a hard-panned front squeal) are up to 2.8 dB louder on the near ear than in the old build.
- Godot's distance high-shelf is twice as deep as its attenuation dB (measured 2026-12-15, white noise: 6 dB asked of
  `(1 - m) x attenuation_filter_db` gave -12 dB above the cutoff; the playback's shelf takes it as the cookbook's A).
  Since 2026-12-15 (later the same day) `FILTER_DB` / `OPP_FILTER_DB` are the real depth above the cutoff, like
  `REAR_SHADE_DB`: `_out` adds both shelves in real dB and converts once (`CarSound.godot_shelf_db`, / `GODOT_SHELF_SCALE`
  2). The values stayed (-24 / -12 dB), so the default is half as deep as before: the builds until then handed them
  to Godot as they are, i.e. -48 dB (player) / -24 dB (opponents; -17 dB at 50 m). Panel "Distance damping" (0 ... 200 %,
  step 10, default 100 %; `CarSound.distance_damping`; live, not part of "Reset mixer") scales both distance shelves:
  100 % = the constants, 200 % = the sound before, 0 = none; the rear shelf stays. Measured (headless capture, white
  noise through an opponent voice ahead, 2026-12-15; the shelf = band level against 100 Hz ... 2 kHz, relative to the
  same voice with no shelf; +-0.5 dB of noise):

  | opponent, ahead | 2-4 kHz | 4-6 kHz | 6-8 kHz | 8-16 kHz | wanted (real) |
  |---|---|---|---|---|---|
  | 50 m, before (old build) | -0.6 | -8.5 | -15.2 | -18.2 | (-17.3) |
  | 50 m, 100 % | +0.2 | -4.4 | -8.3 | -9.0 | -8.6 |
  | 50 m, 200 % | -1.3 | -9.3 | -15.5 | -18.6 | -17.3 |
  | 150 m, before (old build) | -1.7 | -10.4 | -18.0 | -23.4 | (-22.4) |
  | 150 m, 100 % | -0.2 | -5.2 | -10.3 | -11.9 | -11.2 |
  | 150 m, 200 % | -1.8 | -11.1 | -18.9 | -23.3 | -22.4 |
- `CarSound.seat_x`: main.gd moves the player's whole voice set by the eye's lateral offset in the views from the seat
  (cockpit 0.4 m, in-car centre 0), 0 elsewhere: the engine, wind, rear squeal and horn are straight ahead / above /
  behind the driver, as the game centres them. Since 2026-12-16 the centred ones are also pinned to the centre there
  (section 3, "Centred voices from the seat"): straight above the ear their direction is ill-conditioned.

Measured after the fix (movie writer, `--track=AL1 --seg=60 --speed=140`, DVIPER; old = main e97f5aa):

| view | old build | new before | new after |
|---|---|---|---|
| cockpit, mean / max | -17.4 / -5.0 dB | -13.3 dB (the owner) | -17.2 / -4.4 dB |
| cockpit, 121 Hz peak (FFT magnitude at 3 s) | 1954 | about +9 dB | 2033 (+0.35 dB) |
| cockpit, L / R per 0.5 s | -18 / -17 | | -18 / -17 (before the seat fix: -21 / -15) |
| chase far (mode 3), mean / max | -21.5 / -9.2 dB | (computed: about -3 dB) | -22.0 / -10.1 dB |
| cockpit wall crash (`--speed=180 --crashangle=20`), mean / max | -20.0 / -3.2 dB | | -19.9 / -1.8 dB (side pan law) |

Per group in the cockpit: every player voice is within `REF_DISTANCE` of the eye (also with 3 m), so its level is the logic's
(output stage test tone: -20.0 dB in, -20.04 / -20.02 / -20.07 dB out at 1.49 / 0.55 / 2.5 m): Player Engine and
Road Noise wind centred = the old build exactly (at 100 %; its default 70 % is -3.1 dB below); Player Tyres (rear centred, front panned by the lateral acceleration) and
Player FX (shift a little right, wall crash from its side, crash centred) equal at the centre, up to +2 dB on the near
ear when panned (above; +2.75 dB since the stereo width 0.75). Outside views (with 6 m, the table above): the chase near camera (engine 5.5 m) is within 6 m
(0 dB; the game had about -1.2 dB there by its 32 m linear law), the far one (7.9 m) -2.4 dB (game -2.1 dB). Since
2026-12-13 (3 m, by the owner's ear, not the game's numbers): about -5.3 / -8.4 dB.

Until 2026-12-11 the opponents used the same law (one `CarSound` class; now their own, "Opponents' distance law"
above). What follows is the state before that: versus the build before the fix they are 3 dB louder beyond 6 m
(the pan law) and no longer boosted / clamped within 6 m; versus the player's own engine they are about 12 dB louder
than before the fix (the player lost the near boost). Against the old build's `OpponentSound` (inverse distance,
`unit_size` 8 m, -3 dB, `max_db` +3, uncompensated pan law: `20 log10(8 / d) - 6` dB beyond 8 m) they are 3.5 dB
louder at any distance beyond 8 m (5 m: 0 dB against -1.9 dB). Not retuned by ear (an opponent at the cockpit engine's
distance now sounds as loud as the own engine at the same logic level, as designed); `OPPONENT_SQUEAL_DB` unchanged.
main retuned the old `OpponentSound` meanwhile (5e7c3de, 2026-12-10, "carry further with distance": `unit_size` 16 m,
`max_db` +1, `max_distance` 400 m, air absorption -12 dB; by ear, a full-throttle car was nearly inaudible at 50 m).
That class is gone with the merge of main (2026-12-11) and its tuning was not carried over, because the distance law
is now one for every car: against it the opponents here are about 2 dB louder within 10 m, 2.5 dB quieter at 16 m,
3 dB at 50 m and 4.5 dB at 150 m, and their highs are damped by up to -24 dB instead of -12 dB. Decided 2026-12-11 (the owner): main's tuning is
carried over (above).

**Opponents and the full field.** Every opponent (`main.opponents`: one in a duel, up to 7 in a single race,
docs/AI_DRIVER.md "Full field") has its own `CarSound` (`Opponent.sound`, a child of the opponent node, made by
`Opponent.load_sound` when the car is added: in a stepped load the step "Opponent k/n <car>: model and sound…"). No
voice budget (the owner, 2026-12-11): every opponent is audible at once, each with the opponent voice set (engine on /
off, wind, front / rear squeal, horn, `ONE_SHOT_VOICES` one-shots: 12 `AudioStreamPlayer3D`, 84 for a field of 7; the
player's car has 15). main.gd ticks each opponent's sound after the physics tick of all cars (`Opponent.sound_tick`,
lockstep); its horn sounds while its own tactics honk (`AiTactics.honking`, slot 65 of its own car's `O<car>MB` bank:
each opponent its own car's horn, where the game plays slot 63 of the collision bank for cars 2 ... 9). Removing the
opponents (a new field, a duel, Cancel Race: main.gd `_clear_opponents`) silences their voices and frees them with
the opponent; a field kept for a new race only `reset()`s them.

**Traffic** (`traffic.gd`, docs/TRAFFIC.md): the honks (Opponent FX, up to `HORN_VOICES` 4) and the engines (Opponent
Engine, up to `ENGINE_VOICES` 4: the nearest driving cars within 60 m, an `O<car>MB` engine loop pitched by a virtual
gearbox, the opponents' distance law, view level, budget gain and shelf at -6 dB). Their engines do not count into the
opponents' level budget (`field_sum` takes the CarSounds only). Both follow "Stereo width" (below), not "Rear shading".

### Stereo width (2026-12-15, Reloaded only)

The owner: on ordinary stereo speakers the 3D sound was flat. Godot's default panning is narrow: a voice at 90 degrees
was only 6 dB louder on its own side. Godot 4.7's stereo law (`AudioStreamPlayer3D._calc_output_vol_stereo`, 4.7-stable)
with the effective strength P = `audio/general/3d_panning_strength` (project setting, default 0.5, not set here) x the
voice's `panning_strength`: g = (1 - P)², f = (1 - g) / (1 + g), c = the horizontal sideways share of the direction
(x / sqrt(x² + z²) in the listener's frame; the height is ignored), left / right = sqrt((1 ∓ f c) / 2). Equal power,
so a centred voice is at sqrt(1/2) on both channels at any P (`PAN_LAW_DB` stays right); front and back are the same
(that is what "Rear shading" adds). Above P = 1 the law narrows again ((1 - P)² grows) and at 2 it is mono.
`CarSound.stereo_width` IS P: every voice of every `CarSound` (player and opponents) gets `panning_strength` =
`stereo_width` / the global setting (`_out`). Measured (2026-12-15, headless: white noise through one
`AudioStreamPlayer3D` / an opponent `CarSound` voice, `AudioEffectCapture` on Master, levels per channel against the same
voice straight ahead):

| P | 90 degrees, near / far channel | apart | 45 degrees | ahead / behind |
|---|---|---|---|---|
| 0.5 (Godot's default, until 2026-12-15) | +2.06 / -3.96 dB | 6.0 dB | +1.52 / -2.42 dB | 0 / 0 dB |
| **0.75 (`STEREO_WIDTH`, default)** | +2.75 / -9.30 dB | 12.0 dB | +2.10 / -4.25 dB (from the law) | 0 / 0 dB |
| 0.8 (the first default) | +2.85 / -11.13 dB | 14.0 dB | +2.17 / -4.61 dB | 0 / 0 dB |
| 1.0 | +3.03 dB / silent | | | 0 / 0 dB |

0.75: the owner's choice by ear (2026-12-15; 0.8 was the first default), 12 dB at the side; 1.0 mutes the far speaker, which sounds
like a hole on speakers. `CarSound.pan_db()` is the law (the checks use it). Panel: "Stereo width" (0 ... 1, step 0.05,
default 0.75; 0.50 = the old sound; not part of "Reset mixer"). Headroom: the near channel of a voice at the side is
0.7 dB higher than before (section 2).

### Centred voices from the seat (2026-12-16)

The owner: at 120+ mph in a slight right curve, long before any squeal, a loud drone from front right, on every track,
in the bumper cam (mode 1) and the cockpit, also with Reflections off; on the Road Noise bus. Diagnosis (headless,
main.gd's real camera / listener / voice transforms, the wind voice in the listener's frame; Viper at about 120 mph):
- The wind / road-noise voice (`WIND_POS`, 1.6 m up, on the car's centre line, shifted onto the ear by `seat_x`) sits
  0.7 m **straight above** the ear in the views from the seat. Godot's stereo law takes only the horizontal sideways
  share c = x / sqrt(x² + z²) of the direction (height ignored), so with x and z near 0 any lateral offset, however
  small, gives c = +-1: a hard pan, 12 dB between the channels at the stereo width 0.75 (6 dB at the old 0.5).
- The offset comes from the cockpit camera's lean (the game: the view gets lean +0x365 / 2 and minus the body shake as
  extra roll, `main._update_camera`; the drawn body, which carries the voices, does not). In a curve the camera rolls
  against the body by about 0.2 degrees (lean 0.3 units at 1.5 steering units), the voice moves 0.003 m sideways in
  the listener's frame: right curve x +0.003, c +1.00, L -9.3 / R +2.7 dB; left curve x -0.003, c -1.00, L +2.7 / R -9.3
  dB; the same in modes 0 and 1 (flat ground, steering +-1.5). The chase views (2, 3) are not affected: the camera is
  4 / 6.2 m behind (z), c 0.00.
- One-sided bias: on a straight the wind flickered hard **right** in about 30 % of the frames and never left (flat
  ground, mode 1: 303 of 960 frames c > 0.5, none below -0.5; on AL1 at speed 131 right / 40 left). Cause: the game's
  lean (`CarModel._lean`, EXE-faithful) takes the lateral acceleration as floor(ay x 256) (an arithmetic shift), so the
  tiniest negative ay (numerical noise on a straight, or the start of a right curve) is a full step of lean towards the
  right-curve side (about +20 units, 0.0003 degrees of roll, x a few micrometres), while a tiny positive one rounds to
  0. Harmless for the picture; for the overhead voice it decided the side. The headless runs show the curves
  themselves symmetric (left curves panned left as hard), so the right-only report most likely comes from this bias
  (the drone on straights and right bends, sitting right) together with the slight right curves being where it stays
  on.
- The engine, rear squeal and horn are 1.3 ... 2 m ahead / behind: the same 0.003 m give c 0.002 (no audible pan).

Fix (`CarSound.seat_view`, set by main.gd in modes 0 / 1 without the look-back, i.e. while the listener is the camera
in the seat): every voice the game mixes centred in the cockpit (`Voice.centred`: engine on / off, wind, rear squeal,
horn, the TR6 bridge rattle (0.3 m straight below), and the one-shots `CENTRED_SHOTS` prop, landing and crash; the
crash position is 0.5 m straight below the ear) gets `panning_strength` 0: Godot then plays it at sqrt(1/2) on both
channels, exactly the centred level, whatever the geometry. Distance law and levels are unchanged (`_out` computes
them as before). Chosen over moving the voices (the wind somewhere ahead would change its distance and the chase
views) and over taking the lean out of the listener (the camera's orientation is the picture's; the degenerate
direction would stay sensitive to any other micro-offset). The deliberately panned voices keep their panning: the
cockpit front squeal (side by the lateral acceleration), the shift sound (a little right), wall hits (the wall's side),
the roadside loop, the TR6 tunnel shot and car-to-car hits. The bumper look-back and the outside views keep panning for
every voice: the camera is metres from the car there, every direction is well-conditioned (the look-back's left / right
swap stays as in the picture). The EXE's lean rounding stays (physics, EXE-faithful; invisible in the picture). The
ceiling echo is centred for the same reason (section 4, "Reflections: engine echoes"). `verify/sound_mixer.gd`
"centred from the seat" checks it.

### Cockpit squeal side (2026-12-28, Reloaded's output stage)

The owner, after the fix above: in the cockpit at higher speed, when steering left / right, something still panned
wildly back and forth. Diagnosis (headless, cockpit view, about 120 mph, weaving with the keys and with direct steering
on the flat ground and along AL1, every playing voice and echo copy in the listener's frame with Godot's law,
`CarSound.pan_db`):
- The only own voice whose side follows the steering is the **cockpit front squeal**. The centred voices stay pinned;
  the side echoes keep their wall's side (they do not flip with the steering) and sit 22 ... 40 dB below the dry mix
  (their share of the mix's balance under 0.1 dB); the shift sound, wall hits and the roadside loop did not occur.
- The squeal plays at full level (any slide amount above 1/512 is full volume, EXE-faithful), 2.5 ... 5 dB below the
  whole dry mix, so it is heard as clearly as the engine. Its side is the game's: `SoundLogic.angle_pan` of
  -lateral acceleration x 6 (1/256 circle, `0x7fd1b`). That law is not monotonic: 0 m/s² is the centre, 10.7 m/s²
  (angle 0x40) the hard side (on the outside of the curve), 21.3 m/s² (0x80, "behind") the centre again, and the
  physics caps the lateral acceleration at 21.5 m/s² (the game's `lat_max`). Checked against EXE.md: the port is
  faithful (sign `SKID_PAN_SIGN`, the 24-bit mask, `accel_lat` in m/s² as +0x411 in 16.16); not a port error.
- In a weave the lateral acceleration crosses 10.7 m/s² at every reversal on its way to the cap: the squeal starts, is
  put hard to the outside for one or two ticks (pan 117 / 2, the voice 0.8 m to the side: 4.3 dB between the channels)
  and returns to the centre two ticks later; the next reversal does the same on the other side. `CarSound` moved the
  voice to the logic's side at once: steps of 0.8 m per tick, a flick to alternating sides at every steering
  reversal. In the game the flick was the same with its hard panner (one side 0 dB, the other silent); the wider
  stereo (0.75 since 2026-12-15) made it obvious here.

Fix (output stage only; the logic's `front_pan` stays the game's, `verify/sound_logic.gd` unchanged): the voice's x
eases towards the logic's side with `FRONT_SIDE_TIME_S` (0.25 s) and starts every squeal from the centre. The one-tick
flicks at the reversals now stay within 0.1 m of the centre (about 0.6 dB between the channels); a squeal held for a
second settles on its side as before (95 % after 0.75 s). `verify/sound_mixer.gd` "cockpit squeal side" checks it in a
hard weave (before: steps of 0.80 m per tick, out to 0.79 m; after: at most 0.10 m per tick, out to 0.10 m).
Alternatives, not applied: pin the front squeal centred in the views from the seat like the rear one (no side at all,
the simplest and the quietest; departs from the game, which panned it), or a monotonic side (the hard side from
10.7 m/s² up, the outside tyre where it belongs; that pans more, not less).

### Rear shading (2026-12-15, Reloaded only)

With panning alone a source straight behind sounds exactly like one straight ahead. Real heads shade sound from behind:
darker and a little quieter. `CarSound._out` computes the amount r from the direction to the voice in the listener's
frame (the listener has the camera's orientation, so looking back with B turns "behind" with it): 0 in the front
half-plane, cos² of the angle to the forward direction behind it (0 at the side, 0.5 at 135 degrees, 1 straight
behind; smooth at both ends). Then: the level `REAR_LEVEL_DB` (-1.5 dB) x r, and a high shelf of `REAR_SHADE_DB`
(-6 dB, the real depth) x r at `REAR_CUTOFF_HZ` (2500 Hz). For the opponents' voices (all of them) and the world-placed
one-shots (car-to-car hits, played by the player's `CarSound`), not for the player's own voices: their mix is
calibrated to the game's and they sit around the camera. Not in the level budget's sum (`field_sum`: the budget stays
a little conservative behind).

Godot has one attenuation filter per voice (a high shelf: cutoff, dB), already used by the distance shelf at 5000 Hz.
The samples are 16 kHz (content below 8 kHz), so a shelf at 5 kHz barely touches them; the rear shelf needs a lower
cutoff. The two are merged: depth = distance shelf + rear shelf (both in real dB, converted to Godot's units once, see
"Output stage"), cutoff = their dB-weighted logarithmic mean, exp((D ln 5000 + R ln 2500) / (D + R)), which keeps the summed loss
over a logarithmic frequency axis (dB x octaves above the cutoff). In the front half-plane R = 0: the cutoff stays
5000 Hz and the distance shelf is exactly as before; straight behind and near it is 2500 Hz; far behind in between
(50 m: about 3800 Hz; 4200 Hz with the distance shelves twice as deep before 2026-12-15 or at Distance damping 200 %). The same `(1 - m)` correction as before keeps the depth independent of the voice's level (for a
very loud near voice m approaches 1 and Godot's shelf can reach at most 2 x 80 x (1 - m) dB; the rear level itself
makes room).

Measured (2026-12-15, the capture above, an opponent voice at logic 0 dB, band levels behind against ahead at the same
distance; ahead is unchanged; with the distance shelves as deep as Distance damping 200 % today):

| distance | 100-500 Hz | 0.5-1 kHz | 1-2 kHz | 2-3 kHz | 3-4 kHz | 4-6 kHz | 6-8 kHz |
|---|---|---|---|---|---|---|---|
| 10 m, behind (rear shading off: 0 dB in every band) | -1.3 | -0.7 | -1.3 | -4.3 | -6.8 | -8.8 | -7.6 |
| 10 m, 135 degrees (near channel) | +1.3 | +1.4 | +1.4 | +0.2 | -0.9 | -2.4 | -2.1 |
| 50 m, behind | -0.9 | -1.6 | -1.1 | -3.6 | -7.5 | -8.1 | -8.1 |

(bands +-0.5 dB of noise; the goal was -1.5 dB below the shelf and -7.5 dB above it.) Panel: "Rear shading" checkbox
(on; A / B by ear).

`verify/sound_mixer.gd` "output stage" guards the calibration (the player's law) (no near boost, -6.02 dB at 12 m, the corrected shelf,
the +3.01 dB amplifier, `seat_x`).

## 4. Modern effects (Reloaded only)

- Tunnel reverb: `AudioEffectReverb` on the SFX bus, its wet level faded in and out (`REVERB_FADE`) with the
  player car's tunnel flag (node modes 4, 7, 9, 12, 13); disabled while dry. On SFX because everything heard in a
  tunnel is in it (engine, tyres, wind, the opponent behind). The game's own tunnel logic stays: wind +20 / pitch
  94, TR6's random one-shot, and Reloaded's "Smooth tunnel sound" crossfade of those (`smooth_tunnel`).
- Distance high-shelf: each voice's `attenuation_filter_cutoff_hz` / `attenuation_filter_db` (the highs damped by
  more the further the source; by the distance alone, see "Output stage"); panel "Distance damping" 0 ... 200 %.
- Stereo width 0.75 instead of Godot's 0.5 (12 dB between the channels at the side) and rear shading (sources behind
  duller and 1.5 dB quieter): section 3, "Stereo width" and "Rear shading".
- Doppler: Godot's, on the opponents' voices (`doppler_tracking`, the listener `main.listener` tracks its velocity: the
  player's car); the player's own voices without (since 2026-12-13, section 3 "Listener").
- Level budget for the opponents' sum, compressor on it, mix trim and a hard limiter on Master (section 2, "Headroom").
- Closed cabin in the cockpit view: outside low-pass, the own car's shelves and small room, heavier impacts (section 2,
  "Closed cabin").
- Echoes of the own engine from the real walls, fences, cliffs and ceilings ("Reflections: engine echoes" below).

### Reflections: geometry table (2026-12-15, step 1: the data; heard since step 2, below)

Goal: echoes of the own engine from the real surfaces beside and above the road (a delayed, filtered copy from the
wall's side). Step 1 is the data: per track a table of where those surfaces are. The TRI's invisible walls (node
+0x02 / +0x03, wall type +0x05) are physics limits, not what is there (an open road over grass has one too), so the
table comes from the drawn track model instead.

**Built by** `tools/track_reflect.py` (numpy, no game data, no Godot; about 1-2.5 s per track, all 17 tracks in
20 s): `python tools/track_reflect.py tracks [T,T,...] [--out DIR]` for tracks that are already built, and the step
`reflect` of `build_assets.py` (after `glb`; `--only reflect --tracks AL1 --force` to remake one). Input:
`tracks/<T>/<T>.glb` (every triangle Reloaded draws of a track: terrain strips with tunnels and galleries, fences,
props; main.gd adds no geometry, the lighthouse beam and the track lights are lights and animated props only swap
textures), `<T>_road.json` (nodes, right vectors), `<T>_overlaps.json` (meshes shown only on one leg: for node i a
mesh counts only where `TrackOverlaps.shown` would show it for a camera on node i; without that CL3's hairpin legs
put the other leg's terrain 1-2 m above the road).

**Rays** per TRI node i, from the centre line, in the road plane of segment i (as `TrackRoad.plane`; n its upward
normal, r the node's right vector, with the bank, made parallel to it), triangles counted from both faces:
- left / right (along -r / +r, up to 40 m) at the ear height 1.0 m: distance, kind and angle of the surface hit;
- the same at 0.25 m (`low`): guard rails and the 0.9 m fences, which the ear ray passes over;
- a height ladder 1.5, 2, 3, 4, 6, 8, 12, 16, 24, 32 m: the wall height is the highest ladder height up to which
  every ray hits within the ear hit + max(3 m, 0.3 x distance) (a lower bound; a 2 m fence standing 0.5 m below
  the road plane reads 1.0 m);
- up (along n from the ear point, up to 50 m above the road): tunnel ceilings, bridges, roofs. The TR tracks' rock
  arches and caves are 20-48 m high (TR6 median 26 m), hence 50.

**Size rule** for props: a roadside object counts when its mesh's bounding box is at least 3 m wide (larger
horizontal extent) and 3 m high: buildings, big billboards, trees; signs, lamps and posts (AL1: 1.5 x 3 m, 3.5 x 2 m)
do not. Bitmap props count as their whole quad (transparent texels included).

**Format** `tracks/<T>/<T>_reflect.json` (ignored like all track data, about 20-100 KB), `"format":
"nfsse-reloaded-reflect/1"`: `track`, `count` (nodes), `closed`, the constants used (`ear_height`, `low_height`,
`ladder`, `max_side`, `max_up`, `tolerance`, `prop_min`), `kinds` (0 none, 1 terrain, 2 fence, 3 model = 3D
roadside model, 4 bitmap = roadside sprite), and per node (arrays of `count`):
- `left`, `right`: `d` metres from the centre line to the hit (-1 = none within `max_side`), `h` wall height (m, 0
  with no hit), `k` kind, `a` angle of the hit surface to the road plane (degrees, 90 = upright, 10 = a gentle
  slope), `low` / `lowk` distance and kind of the low ray;
- `up`: `d` ceiling height above the road (-1 = none within `max_up`), `k` kind.

**Read by** `track_reflect.gd` (`TrackReflect`, loaded by main.gd with the track): `at(fractional node, metres right
of the centre)` gives left / right from that place across the road, the ceiling, the wall heights and the surfaces'
angles (between two nodes interpolated when both have a value, else the nearer node's) and the kinds. The F3 overlay shows it at the
player's car: `Walls L x.x m / R x.x m / up x.x m   high L .. R ..   <kinds>` ("-" = none).

**Checked by** `verify/track_reflect.gd` (AL1: the first tunnel 1596-1607 has both walls at 10 m and the ceiling at
8 m; the open valley 464-476 nothing within 40 m; the right fence along 81-115 is found at the glb fence mesh's own
distance, largest error 0.06 m).

**Known limits** (for step 2): bitmap props are solid quads (AL1's finish banner over node 1901 gives a 1.5 m
"ceiling" for one node; TR3's grid area two sprites reaching into the road at nodes 24 and 29); a ray that grazes a
gently rising bank reports that terrain with a low height and a small angle `a` (weigh by `h` and `a`); one ray per
side and height from the centre line, so a narrow gap in a wall or a prop between two nodes can be missed.

### Reflections: engine echoes (2026-12-16, step 2)

The own engine and road noise are heard a second time from each real surface beside and above the car: one echo from
the left wall, one from the right, one from the ceiling, from the geometry table above. Goal: on stereo speakers a wall or a tunnel
sounds "there" (the whoosh when passing a wall), the open road stays as it was. `engine_echoes.gd` (`EngineEchoes`,
made by main.gd next to the player's `CarSound`, which forwards its engine voices to it), driven per drawn frame by
`main._place_listener` -> `main.echo_targets()`.

**Road noise feeds the echoes too (2026-12-16).** A real wall's "whoosh" is mostly tyre, road and wind noise, not the
engine: the wind / road-noise voice (slot 41, the Road Noise bus) feeds the same three echoes, with its own copies
(started, pitched, levelled and stopped with the dry voice like the engine's: `EngineEchoes.SRC_ROAD`). It shares the
engine's image, delay and low-pass per side (one delay line per side; the wind voice is 1.1 m higher and 1.3 m further
back than a front engine, its own path would differ by well under a metre, < 3 ms). Level: `ECHO_ROAD_LEVEL_DB` (0 dB,
by reasoning: a hard wall reflects nearly all of the sound, the image's distance law is the only loss; broadband noise
makes a reflection audible as a moving comb, the whoosh) relative to the wind's logic level, with the same weights
(height, angle, kind) and distance law as the engine echo, times the Road Noise group slider (default 70 %), not the
Player Engine one; its cap is `ECHO_ROAD_LEVEL_DB` likewise.

**Image sources.** Per surface the engine is mirrored across the surface's plane: the side walls are planes normal to
the road's right vector (interpolated between the nodes) through the hit point at the table's distance from the car's
place (`TrackReflect.at(fractional node, car.road_offset)`), the ceiling a plane normal to the road plane at the
table's height above the road point under the car. The path is image -> camera: the own car is heard from the camera
in every view (section 3 "Listener"), so the echoes are too; the echo voices sit at image + `listen_shift`, so Godot
pans them by the image's direction from the listener exactly as the own voices (stereo width 0.75, no rear shading,
no Doppler); the ceiling's echo is centred (panning 0, since 2026-12-16): its image is straight above the ear, where
Godot's panning is ill-conditioned (section 3, "Centred voices from the seat"). In the cockpit view (camera = the driver's eye) a wall 10 m to each side gives 57 / 60 ms (the eye is
0.4 m left of the centre line), AL1's tunnel ceiling (8 m) 42.5 ms: the engine (0.5 m up, 1.3 m ahead) is mirrored to
15.5 m and the ear is 1.0 m up. The camera beyond a surface (a chase camera above a low ceiling) hears no echo from it.

**Level** relative to the engine's logic level (so throttle, lift and the on / off crossfade carry over):
`ECHO_LEVEL_DB` (-6 dB) + the player's distance law on the path (`CarSound.distance_gain`: full within 3 m, then
inverse distance) + the weights, capped at `ECHO_MAX_DB` (-6 dB):
- height: amplitude x clamp(h / `ECHO_FULL_HEIGHT_M` 3 m) (a 1 m fence -9.5 dB, a rock wall full);
- angle: smoothstep(`ECHO_ANGLE_MIN` 15, `ECHO_ANGLE_FULL` 45 degrees) of the surface's angle to the road plane: a
  slope sends the sound upwards, so grazing banks (the table's low h / small a) are silent, AL1's tunnel walls (48
  degrees) full;
- kind: bitmap (roadside sprites: trees, banners; solid quads in the table) `ECHO_BITMAP_DB` -6 dB and half the
  low-pass cutoff; terrain, fence and 3D models as they are;
- times the panel's "Reflections level" and the Player Engine slider (the engine echo; the road-noise echo the Road
  Noise slider).
Examples (cockpit geometry, `verify/sound_reflect.gd`): AL1 tunnel walls at 10 m -22.9 / -23.3 dB, its ceiling
-20.2 dB, the portal node 1596 (walls at 8 m) -20.9 dB; the 1.0 m right fence along 81-115 (20-26 m away) -36 ... -42 dB
(there, but faint); a wall 2 m beside the car about -9 dB. A low-pass per echo (the air and a rough surface): Godot's
12 dB/octave low-pass (`FILTER_6DB`, Q 0.5) at `ECHO_LP_NEAR_HZ` 6 kHz for a path up to 5 m, falling logarithmically
to `ECHO_LP_FAR_HZ` 1.5 kHz at 60 m and beyond.

**Ignored hits** (the table's known limits): a ceiling below `ECHO_MIN_CEILING_M` (3 m: AL1's finish banner, a sprite
1.5 m "above" the road at node 1901) or of kind bitmap; a bitmap hit on a side nearer to the centre line than the
road's edge (`TrackRoad.verge_l / verge_r`: TR3's grid, sprites at 3.8 / 2.5 m with the verge at 5 m); no table, no
hit within 40 m (`max_side`) or 50 m up: silent.

**Delay lines, and why two per echo.** Godot 4.7 plays one player into exactly one bus, and its `AudioEffectDelay`
reads at an integer tap without interpolation: a tap changed while signal passes jumps (measured 2026-12-16, a 220 Hz
tone: about 1000 x the tone's own second difference, a hard click). So:
- every echo has two buses, "Echo <side> A" and "B" (`SoundBuses.echo_bus`): `AudioEffectDelay` with dry 0, tap 1 at
  0 dB, no tap 2, no feedback, then the echo's low-pass; both send into `Reflections`;
- each line is fed by its own copies of the engine on / off loops and the wind loop (3 x 2 x 3 = 18
  `AudioStreamPlayer3D`, top level; 12 before the road-noise feed):
  the same stream, started in the same frame as the dry voice (`play(dry position)`), the same pitch scale and logic
  level every tick (`CarSound._start / _level / _stop` forward to `EngineEchoes.start / follow / stop`), so the copy is
  sample-locked to the dry voice and the bus delay makes it a true delayed copy (the comb against the dry sound is the
  whoosh); with Reflections off and faded they are stopped (no mixing cost);
- a line's delay is only changed while its input has been silent for longer than both its old and its new delay plus
  `ECHO_SILENT_MARGIN_MS` (80 ms: the volume reaches the mix a frame or so after it is set; 20 ms still clicked in the
  test, 60 ms did not). A new distance (more than `ECHO_DELAY_STEP_MS` 1 ms of delay away) is reached by setting the
  idle line and crossfading the two lines' inputs linearly over `ECHO_XFADE_S` (60 ms); when the echo is silent the
  active line is set at once and the level fades in. While the distance keeps changing (a car drifting towards a wall
  at 7 m/s) the delay follows in steps of about 10 ms every 0.2 s;
- the level eases to its target with `ECHO_GAIN_TIME_S` (80 ms);
- the low-pass cutoff is a line's own, like its delay (2026-12-28): it is only set together with the delay on a silent
  line, and a cutoff alone more than `ECHO_HZ_STEP_OCT` (0.1 octave) from the active line's also goes through the
  crossfade. Until then the cutoff of both lines eased (logarithmically, `ECHO_GAIN_TIME_S`) under signal: Godot's filter
  takes a new cutoff at the next mix buffer without interpolating its coefficients, and the step of the filter's group
  delay is a step in the signal (estimated for 5.9 -> 4.6 kHz: about 12 µs, a step of the signal's slope x 12 µs). That was
  the click test's recurring worst case near 8 s: the wall jumping from 2 to 30 m makes the cutoff fall from 5.9 to
  4.6 kHz in one frame (2 ... 10 x the bound over runs; with the cutoff frozen it vanished).
Rejected: one line per echo with a "duck, move, fade in" (gaps whenever the distance changes), a bank of fixed delays
(dozens of buses), `AudioEffectChorus` (interpolates, but at most 50 + 20 ms: a wall up to 6 m), a bus send (Godot has
one send per bus; the Area3D reverb send is one bus per area).

**Views and the cabin.** As the own car: from the camera (chase views: the echo's path from the image to the
camera, so it is relatively louder against the engine there, as it would be). The Reflections bus is in
`SoundBuses.MUFFLED_GROUPS`: in the closed cabin it gets the outside low-pass (400 Hz first order, faded with the
stage, "Cabin damping") like the opponents and Ambient: an echo is a sound from outside. The tunnel reverb on SFX acts
on the echoes as well; in AL1's tunnel the three echoes sum to about -17 dB below the engine, the reverb's wet 0.3
stays the larger part of the tunnel sound (by-ear starting values: listen whether the combination is muddy).

**Headroom.** Each echo at most `ECHO_MAX_DB` (-6 dB) below the engine's logic level before the pan law; at the side
the near channel gets +2.75 dB (stereo width 0.75), so -3.25 dB. Worst case (walls hugging both sides and a low
ceiling, every echo at the cap): the own engine's channel rises by +2.4 dB power (all sample peaks in phase, the
bound: +7.5 dB; delayed copies of a loop are not in phase). Realistic: AL1's tunnel +0.1 dB power, a wall 2 m beside
the car about +0.9 dB. The own engine alone is about -6 dBFS at full throttle in the cockpit (the mix trim), so the
limiter's reasoning (section 2) holds; `verify/sound_levels.gd` (the grid and the pack, no walls there) is unchanged. The
road-noise echo is capped at the wind's own level (`ECHO_ROAD_LEVEL_DB` 0 dB, reached only with a surface within about
1.5 m of the camera's mirror distance): worst case three of them at the cap, +6 dB power on the road-noise share
(+4.8 near channel at the side); realistic: the tunnel +0.3 dB, a wall 2 m beside the car +1.5 dB on the road noise;
the hard limiter on Master is the safety net.

**Cost.** `EngineEchoes.update()` 22-38 us per frame (median, `verify/sound_reflect.gd`, headless; 29-31 us with the
road-noise copies); the mixer adds 18 resampled voices (12 before the road-noise feed; while the sources play and
Reflections is on) and 6 delay + low-pass buses: small next to the 84 opponent voices of a full field. The player's
car: 15 voices + 18 echo copies.

**Levels at speed (2026-12-16, computed; the Viper at about 117 mph, 3rd gear, full throttle: engine logic -2.9 dB,
wind logic -1.7 dB, -4.8 dB after the Road Noise slider's 70 %; cockpit geometry, before the pan law and the cabin
filters, the three echoes power-summed):**

| place | engine echo vs the dry engine | road echo vs the dry wind (both after the Road Noise slider) |
|---|---|---|
| AL1 tunnel (node 1601: walls 10 m, ceiling 8 m) | -17.1 dB (at 200 %: -11.1) | -11.1 dB |
| wall 3 m right of the car's centre line (full height, upright) | -13.0 dB (at 200 %: -7.0) | -7.0 dB |
| wall 2 m right of the car's centre line | -9.9 dB (at 200 %: -3.9) | -3.9 dB |

A delayed copy of a steady tone 13 ... 17 dB down only colours it (a comb ripple of +-1 ... 2 dB) and in the closed
cabin it also gets the outside low-pass (400 Hz) where the own engine gets 650 Hz: that is why the owner heard no engine
echo even at 200 % (2026-12-16). Proposal, not applied: `ECHO_LEVEL_DB` and `ECHO_MAX_DB` -6 -> 0 dB (the same
physical reasoning as the road echo: the image's distance law is the loss; then -7 dB at a wall 3 m away, -11 dB in
the tunnel).

**Panel.** "Reflections" checkbox (default on) and "Reflections level" (0 ... 200 % of amplitude, default 100 %;
`--reflections=<percent>`, 0 = off); not part of "Reset mixer". The F3 overlay's "Walls" line ends with the echoes:
`Echoes L 58 ms -23 dB / R ... / up ...` ("-" = silent, below -60 dB).

## 5. Regression check

`verify/sound_logic.gd` (in `run_all.sh`) drives a fixed AL1 run (Viper, 3000 ticks: full throttle, a lift, full
brake, hard steering for squeal, horn; the cockpit view, from tick 2400 an outside view), segment sweeps through the
TR6 and TR7 tunnels / bridges / roadside stretches (rand() from a fixed seed) and an LDIABL opponent on AL1, and
compares the per-tick logic targets (engine on / off volume and pitch, wind volume / pitch, squeal slot / volume /
pitch per axle, roadside loop, horn, the TR6 tunnel shot's faded volume, one-shot slots; on the sweeps also their
volumes) with `verify/sound_logic_ref.txt` (5287 lines), recorded from the old channel mixer port before it was
removed (commit 6d46f22): all equal. Not in the comparison, because they were camera distance in the old port: the
engine / squeal / horn levels of the outside view and the one-shot volumes of the drive (now always the cockpit's
126, the 3D distance does the rest). Known logic differences, outside the reference's cases: an opponent's wind now
takes the player's bridge rule (pitch swing, no 6 / 10 on bridges; it had x 6 / 10 and no swing) and the tunnel
crossfade (`smooth_tunnel`; it switched hard). A logic change that is meant: `-- --write`, and say so in the commit.

Other checks: `verify/sound_mixer.gd` (bus layout, 0 % = muted, dB per percent, closed cabin, the reverb in AL1's
tunnel, the output stage calibration, the panel's sliders and Reset, the Road Noise default 70 %, `--vol-ambient=`, `--vol-road-noise=`), `verify/tunnel_fade.gd` (the smooth tunnel crossfade and
the reverb's wet ramp), `verify/opponent_sound.gd` (banks, crossfade, squeal, pool, horn, the voices under main.gd's
bodies, the listener; with `--field` one `CarSound` per opponent of the full field, silenced and freed by Cancel
Race), `verify/sound_smoke.gd`, `verify/full_field.gd` (the 7 opponents with sound in a whole race), `verify/sound_levels.gd`
(not in `run_all.sh`; `-- --track=AL1 --field --race --cam=3`, or `--opponent=<car>`, `--cam=0`: the listener on the
player's head in the chase view, the own engine on the camera law, behind vs beside, the opponents' law against main at
16 / 50 / 150 m, the near law (a quiet voice at 4 m at its logic level + `OPP_NEAR_DB`), the estimated headroom and the
limiter with the budget in it, and the pack: three opponents at full throttle 3.5 ... 4 m beside / behind the listener,
the budget held and Master power <= -3 dBFS, with the numbers of the law before 2026-12-13 for comparison, section 2).
`verify/sound_mixer.gd` "stereo width / rear shading" (2026-12-15): every voice's effective panning strength =
`stereo_width`, >= 12 dB between the channels at 90 degrees and 0 / 0 dB centred by `CarSound.pan_db`, an opponent voice
ahead / beside unshaded (cutoff 5000 Hz, level by the law), behind `REAR_LEVEL_DB` quieter with the shelf deeper by
`godot_shelf_db(REAR_SHADE_DB)` at a lower cutoff, the same with the shading off, the player's own voice behind unshaded; "panel"
also drives the Stereo width slider, the Rear shading checkbox and (2026-12-15) the Distance damping slider (100 / 200 %). `verify/sound_levels.gd` "behind vs beside": behind =
ahead + `REAR_LEVEL_DB` (was: equal), its near-ear estimate is Godot's law (`pan_db`; was 1.9 dB x the sideways share).
`verify/sound_reflect.gd` (2026-12-16, not in `run_all.sh`; `Godot --headless --path . -s res://verify/sound_reflect.gd`):
the engine echoes on AL1 with the cockpit's geometry: the tunnel (1596-1607) all three active, the sides' delays at 2 x
the table's distance / 343 m/s, the ceiling's 42.5 ms, levels between -30 dB and `ECHO_MAX_DB`; the open valley
(464-476) silent; the right fence (81-115) right active, left as the table; no ceiling echo from the finish banner;
TR3's grid sprites inside the verge silent; Reflections off silent; `CarSound` forwards the engine voices' and the
wind's level and pitch; the road copies at `ECHO_ROAD_LEVEL_DB - ECHO_LEVEL_DB` against the engine's, on the Road Noise
slider, the ceiling's centred; then a click test through Godot's dummy driver (a 220 Hz tone, not looped, as the engine
and as the road noise through the right echo, `AudioEffectCapture` after Reflections, the wall sweeping 2 -> 30 -> 2 m
and jumping 30 -> 6 m -> none -> 12 m): the largest second difference stays below 10 x the tone's own (measured 2.4 ...
5.8 x; 2.2 ... 9.4 x over repeated runs on 2026-12-16, engine alone or with the road feed alike, the worst near 8 s
where the sweep ends at 2 m and the wall jumps to 30 m: the low-pass cutoff moved under signal, see "Delay lines";
since the cutoff only changes on a silent line (2026-12-28) 1.14 / 1.09 / 1.09 / 2.44 / 1.55 x over five runs, the
worst at the start of a crossfade; with the delays moved under signal about 80 x, with a 20 ms silence margin about
40 x); and the update's cost. The test's dummy audio driver mixes in blocks of 4096 frames (93 ms), so several frames'
changes reach the mix at once (a crossfade can collapse into one 512-frame ramp); when the machine is busy the mix also
falls behind the frames (seen: 1.8 s), the silence before a delay change is then counted in frame time while less
has been mixed, and single runs reached about 5 x in the diagnosis. A real driver mixes in small buffers every frame.
`verify/sound_mixer.gd` also checks the Reflections bus and its six lines (layout), the cabin low-pass on Reflections,
the "Reflections" checkbox and "Reflections level" slider (not reset by "Reset mixer"), and (2026-12-28) "cockpit squeal
side": a hard weave in the cockpit at 125 mph, the front squeal's side eased (per tick at most (`FRONT_SIDE_M` + |x|) x
(1 - exp(-1 / (`FRONT_SIDE_TIME_S` x 30))), from the centre) and within 0.2 m of the centre there.
`verify/sound_mixer.gd` also checks the mix trim (effects volume 127 = `MIX_TRIM_DB`), the Opponents slider
(`--vol-opponents=`, the bus created once, its panel slider and Reset), and since 2026-12-13 the cabin fade (on at once
at the first tick, the target at once on a switch, half way at the logarithmic middle, off at the end, back in at the
neutral end, half way at half the dB / wet and at the constants after `CABIN_FADE_S`; since 2026-12-14 the whole
closed-cabin stage: Cabin bus, Ambient low-pass, impact shelf (since the retune of 2026-12-14 also both low-passes
first order: poles recovered from Godot's cutoff / resonance, the response from the same biquad coefficients without a
peak and at 6 dB/octave, the own car within 2.5 dB of -3 / -6 / -11 / -14 dB at 0.5 / 1 / 2 / 4 kHz, the bass shelves
and the room held from 100 to 200 %), following `closed_cabin` and not `in_car`, Cabin damping
0 / 50 (`--cabin=50`) / 100 / 200 % and its panel slider, and main.gd's views: on in the cockpit, off in the bumper
camera, the look-back bumper view and the chase view), the output stage at 6 and 12 m (`REF_DISTANCE` 3 m, the
shelf on its 6 m), every player voice position within `REF_DISTANCE` of the ear in the views from the seat, and
Doppler tracking off on the player's voices, on on an opponent's, and the centred voices pinned in the views from
the seat in a left and a right curve (the front squeal and the roadside loop still panned). All headless: values only, **nothing is heard**; the levels, the
reverb, the filters and the 3D placement are tuned by ear.

Retired with the mixer (2026-12-09): `verify/sound_cmp.gd` and the channel comparisons of `verify/emu/sound.py`
(default scenarios, `oneshots`, `ambient`; `landing` stays), which compared the old port's 16 channels with the EXE;
their result is what the reference above froze.

## 6. Constants to tune by ear

| where | knob | default | what it does |
|---|---|---|---|
| panel | Sound effects volume | 100 / 127 | the game's option: SFX bus, master of every group (linear) |
| panel / `--vol-<key>=` | group sliders (`SoundBuses.GROUPS`) | 100 %, Road Noise 70 % | per bus, 0..200 % of linear amplitude |
| panel | Tunnel reverb, wet | on, 0.30 | `SoundBuses.reverb_on` / `reverb_wet` (default `REVERB_WET`) |
| panel | Smooth tunnel sound, fade | on, 0.25 s | `SoundLogic.smooth_tunnel` / `tunnel_fade`: the wind / TR6 shot crossfade at portals |
| `sound_buses.gd` | `REVERB_ROOM_SIZE`, `REVERB_DAMPING`, `REVERB_SPREAD`, `REVERB_HIPASS`, `REVERB_PREDELAY_MS`, `REVERB_PREDELAY_FEEDBACK` | 0.6, 0.6, 1.0, 0.15, 35 ms, 0.25 | character of the tunnel reverb |
| panel / `--cabin=` | Cabin damping | 75 % | `SoundBuses.cabin_damping`, 0..200 %: scales the high-frequency loss (both cutoffs) over the whole range, the bass shelves and the room up to 100 % (0 = off) |
| panel | Cabin room, Cabin room width | 0.08, 0.50 | `SoundBuses.cabin_room_wet` (0..0.5, the room's wet at full cabin strength) / `cabin_room_spread` (0..1); defaults `CABIN_ROOM_WET` / `CABIN_ROOM_SPREAD` |
| `sound_buses.gd` | `CABIN_OUTSIDE_CUTOFF_HZ` | 400 Hz (1500 Hz 12 dB/oct until 2026-12-14) | closed cabin: first-order low-pass on the opponent groups and Ambient |
| `sound_buses.gd` | `CABIN_OWN_CUTOFF_HZ` | 650 Hz (a -6 dB high shelf at 4.5 kHz until 2026-12-14) | closed cabin: first-order low-pass on the own car (Cabin bus) |
| `sound_buses.gd` | `CABIN_CUTOFF_MIN_HZ` | 200 Hz | closed cabin: floor of both cutoffs above 100 % damping |
| `sound_buses.gd` | `CABIN_LOW_SHELF_HZ`, `CABIN_LOW_SHELF_DB` | 120 Hz, +1 dB (+2.5 until 2026-12-14) | closed cabin: body boom on the own car (Cabin bus) |
| `sound_buses.gd` | `CABIN_IMPACT_HZ`, `CABIN_IMPACT_DB` | 150 Hz, +2 dB (+3 until 2026-12-14) | closed cabin: extra bass on Player FX (impacts; shift and horn too) |
| `sound_buses.gd` | `CABIN_ROOM_WET`, `CABIN_ROOM_SIZE`, `CABIN_ROOM_DAMPING`, `CABIN_ROOM_SPREAD`, `CABIN_ROOM_HIPASS`, `CABIN_ROOM_PREDELAY_MS`, `CABIN_ROOM_PREDELAY_FEEDBACK` | 0.08, 0.1, 0.9, 0.5, 0.3, 5 ms, 0 | closed cabin: small-room early reflections on the Cabin bus (only the wet level is faded) |
| `sound_buses.gd` | `CABIN_FADE_S`, `CABIN_OPEN_HZ` | 0.15 s, 20000 Hz | the cabin stage's fade on a view switch: the cutoffs swept logarithmically from / to the open end, shelves and wet linearly; every effect off at the neutral end; `CABIN_OPEN_HZ` is also the low-passes' fixed second pole |
| `car_sound.gd` | `REVERB_FADE` | 0.4 s | how fast the reverb follows the tunnel flag |
| `car_sound.gd` | `REF_DISTANCE`, `MAX_DISTANCE` | 3 m (6 m until 2026-12-13), 300 m | the player's distance law (`CarSound._out`, not Godot's): full level within 3 m, -6 dB at 6 m, -12 dB at 12 m, -34 dB at 150 m; sets the outside views' drop (`view_db`) |
| `car_sound.gd` | `FILTER_REF_DISTANCE` | 6 m | the reference of the player's distance high-shelf (none within it), kept apart from `REF_DISTANCE` |
| `sound_buses.gd` | `PAN_LAW_DB` | +3.0103 dB | calibration, not a taste knob: Godot's centre pan loss, undone on SFX |
| panel / `car_sound.gd` | Stereo width, `STEREO_WIDTH` | 0.75 (Godot's 0.50 until 2026-12-15) | `CarSound.stereo_width` = Godot's effective 3D panning strength P (0..1) on every voice: 0 mono, 0.5 6 dB, 0.75 12 dB, 0.8 14 dB between the channels at 90 degrees, 1 far channel silent |
| panel / `car_sound.gd` | Distance damping, `distance_damping` | 100 % | factor on both distance shelves (`FILTER_DB`, `OPP_FILTER_DB`), 0..200 %: 100 % = the constants in real dB, 200 % = the sound until 2026-12-15, 0 = none |
| panel / `car_sound.gd` | Rear shading, `REAR_SHADE_DB`, `REAR_CUTOFF_HZ`, `REAR_LEVEL_DB` | on, -6 dB, 2500 Hz, -1.5 dB | opponents and car-to-car hits behind the listener: high shelf (real depth) and level x cos² of the angle behind; merged with the distance shelf (cutoff = dB-weighted log mean) |
| `sound_buses.gd` | `MIX_TRIM_DB` | -6 dB | fixed trim on the SFX bus volume: headroom for the whole mix (not a slider) |
| panel / `--vol-opponents=` | Opponents (`SoundBuses.GROUPS`, last) | 100 % | the opponents' master, after their compressor |
| `car_sound.gd` | `OPP_BUDGET_DB`, `OPP_BUDGET_RATIO` | 0 dB, 4 | level budget for the opponents' sum (`field_db`): above the budget the excess at ratio : 1 |
| `car_sound.gd` | `FIELD_DB_ATTACK`, `FIELD_DB_RELEASE` | 30 dB/s, 10 dB/s | how fast `field_db` goes down / up towards its target |
| `car_sound.gd` | `OPP_NEAR_DB` | 0 dB | cap on the opponents' near boost: a near voice at most its logic level + this |
| `sound_buses.gd` | `COMP_THRESHOLD_DB`, `COMP_RATIO`, `COMP_ATTACK_US`, `COMP_RELEASE_MS`, `COMP_GAIN_DB` | -1 dB, 3, 10 ms, 250 ms, 0 dB | compressor on the Opponents bus (the opponents' sum) |
| `sound_buses.gd` | `LIMITER_CEILING_DB`, `LIMITER_RELEASE_S` | -0.3 dBFS, 0.1 s | hard limiter, last on Master (safety net, not a level knob) |
| `car_sound.gd` | `VIEW_DB_RATE` | 40 dB/s (12 until 2026-12-13) | how fast the opponents' outside-view attenuation (`view_db`) follows a view switch (chase far -8.5 dB in about 0.21 s) |
| `main.gd` | `listener_head()` | cockpit eye (0.4, PBS 0x36c, 0) | where the listener sits on the player's car outside the views from the seat |
| `main.gd` | `LISTENER_EASE_S`, `LISTENER_JUMP_M` | 0.1 s, 0.05 m | the listener's ease (smoothstep, car body frame) when its place jumps by more than 0.05 m in one frame (a view switch) |
| `car_sound.gd` | `OPP_UNIT_SIZE`, `OPP_VOLUME_DB`, `OPP_MAX_DB`, `OPP_MAX_DISTANCE`, `OPP_FILTER_DB` | 16 m, -3 dB, +1 dB, 400 m, -12 dB | the opponents' distance law (main's 5e7c3de tuning; `OPP_MAX_DB` only a safety bound since the near cap); `OPP_FILTER_DB` real dB since 2026-12-15 (-24 dB real before) |
| `main.gd` | `snd.seat_x` | cockpit eye x (0.4 m) | the player's voices centred on the driver's ear in the views from the seat |
| `car_sound.gd` | `FILTER_CUTOFF_HZ`, `FILTER_DB` | 5000 Hz, -24 dB | the player's distance high-shelf (Godot's attenuation filter, corrected to follow the distance only); real dB since 2026-12-15 (-48 dB real before), converted with `GODOT_SHELF_SCALE` 2 |
| `car_sound.gd` | `DOPPLER` | true | Godot's Doppler on the opponents' voices (the player's own voices never: see "Listener") |
| `car_sound.gd` | `OPPONENT_SQUEAL_DB` | -6 dB | the opponent's squeal below the player's |
| `car_sound.gd` | `OPPONENT_WIND` | true | the opponents' wind / road noise |
| `car_sound.gd` | `ONE_SHOT_VOICES` | 6 | one-shot pool per car (the oldest is cut) |
| `car_sound.gd` | `ENGINE_Z` / `ENGINE_Z_DEFAULT`, `ENGINE_Y` | 1.3 m (front), Diablo / 512 TR -1.0, NSX -0.9, 911 -1.7; 0.5 m | engine voice position |
| `car_sound.gd` | `WIND_POS`, `FRONT_POS`, `REAR_POS`, `FRONT_SIDE_M`, `HORN_POS`, `SHIFT_POS`, `WALL_SIDE_M`, `PROP_POS`, `CRASH_POS` | see the file | where the voices sit on the car |
| `car_sound.gd` | `FRONT_SIDE_TIME_S` | 0.25 s (0 = the game's jump) | the cockpit front squeal's side eases towards the logic's with this time constant, from the centre at every start (section 3, "Cockpit squeal side") |
| `car_sound.gd` | `ROADSIDE_SIDE_M`, `ROADSIDE_Y`, `TUNNEL_SHOT_SIDE_M`, `TUNNEL_SHOT_Y`, `BRIDGE_POS` | 2.8 m, 1.0 m, 2.8 m, 1.35 m (6 m, 1.0, 4 m, 1.5 until 2026-12-13) | the player's track sounds beside / under the car, within `REF_DISTANCE` of the ear |
| panel / `--reflections=` | Reflections, Reflections level | on, 100 % | `EngineEchoes.enabled` / `level` (0 ... 200 % of amplitude): the own engine's echoes |
| `engine_echoes.gd` | `ECHO_LEVEL_DB`, `ECHO_MAX_DB` | -6 dB, -6 dB | an echo's level against the engine's logic level on top of the player's distance law on its path; the cap per echo |
| `engine_echoes.gd` | `ECHO_ROAD_LEVEL_DB` | 0 dB | the road-noise echo (wind voice, slot 41) against the wind's logic level, same distance law and weights; its cap |
| `car_sound.gd` | `CENTRED_SHOTS`, `Voice.centred` | prop, land, crash; engine, wind, rear, horn, bridge | the voices pinned to the centre (panning 0) in the views from the seat (`seat_view`) |
| `engine_echoes.gd` | `ECHO_BITMAP_DB`, `ECHO_BITMAP_LP` | -6 dB, x 0.5 | roadside sprites reflect less and duller |
| `engine_echoes.gd` | `ECHO_FULL_HEIGHT_M`, `ECHO_ANGLE_MIN`, `ECHO_ANGLE_FULL` | 3 m, 15, 45 degrees | weights: wall height (amplitude x h / 3 m), surface angle (smoothstep; grazing banks silent) |
| `engine_echoes.gd` | `ECHO_MIN_CEILING_M` | 3 m | lower "ceilings" (sprite banners) ignored |
| `engine_echoes.gd` | `ECHO_LP_NEAR_HZ`, `ECHO_LP_FAR_HZ`, `ECHO_LP_NEAR_M`, `ECHO_LP_FAR_M` | 6000 Hz, 1500 Hz, 5 m, 60 m | the echo's low-pass by its path (logarithmic) |
| `engine_echoes.gd` | `ECHO_GAIN_TIME_S`, `ECHO_XFADE_S`, `ECHO_DELAY_STEP_MS`, `ECHO_SILENT_MARGIN_MS` | 0.08 s, 0.06 s, 1 ms, 80 ms | smoothing: level time constant, the two delay lines' crossfade, the smallest delay change, the silence before a line's delay moves (no clicks) |
| `engine_echoes.gd` | `ECHO_HZ_STEP_OCT` | 0.1 octave | the smallest low-pass change that moves a line (with its delay, on a silent line, through the crossfade; 2026-12-28) |
| `sound_logic.gd` | `SHIFT_SOUND_IN_ANY_VIEW` | false | true = shift sound also in the outside views (not the game) |

Known side effects to listen for: the TR6 bridge rattle restarts a voice every tick as the game did (unconfirmed by
ear in the game). Steps that remain on a view switch (2026-12-13, by reading the code; not changed): the own voices
jump with the camera cut itself (distance, direction; `seat_x` 0.4 m sideways between the cockpit and the other
views), the logic's wind x 6 / 10 (-4.4 dB) and the shift sound switch with `in_car` in one tick, and the bumper
look-back turns the listener by 180 degrees in one frame (left and right swap at once). Godot ramps a volume change
over one mix buffer, so these are steps, not clicks. The Doppler blip of the own voices on a camera cut is gone (no
Doppler on the own car since 2026-12-13); an opponent's own restart teleport can still give its voices one.
