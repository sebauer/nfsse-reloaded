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
and every opponent), `sound_buses.gd` (`SoundBuses`: bus layout, sliders, tunnel reverb, cabin filter).
`verify/sound_logic.gd` proves that the logic layer still produces the old integers (section 5).

## 2. Buses (AudioServer) and sliders (game panel, section "Sound")

```
Master
 └ SFX             "Sound effects volume" 0..127 (the game's option, linear, default 100), tunnel reverb
    ├ Player Engine     engine on / off loops of the player's car
    ├ Opponent Engine   the opponents' engine loops                      (+ cabin low-pass in the cockpit views)
    ├ Player Tyres      the player's squeal, front and rear axle
    ├ Opponent Tyres    the opponents' squeal                            (+ cabin low-pass)
    ├ Player FX         shift, horn, wall / prop / landing / crash-mode one-shots, car-to-car hits
    ├ Opponent FX       the opponents' one-shots and horn                (+ cabin low-pass)
    └ Ambient           wind / road noise (every car), roadside loop, TR6 tunnel / bridge sounds
```

Group sliders: 0..200 % of linear amplitude (100 % = 0 dB = the mix as designed, 200 % = +6 dB, 50 % = -6 dB,
0 % = muted), default 100 %, live, a Reset button, the dB shown in the label. Command line defaults:
`--vol-player-engine=`, `--vol-opponent-engine=`, `--vol-player-tyres=`, `--vol-opponent-tyres=`,
`--vol-player-fx=`, `--vol-opponent-fx=`, `--vol-ambient=` (percent).

**Tyres: one slider per side (Player Tyres / Opponent Tyres), not one shared.** Consumer racing games usually
offer only Master / Music / Effects (sometimes Engine); sims split by category (engine, tyres, wind, surfaces)
for all cars and add one "opponents" master on top (Assetto Corsa, as remembered, not re-checked). Our grouping
already splits engine and FX by player / opponent and has no opponents master, so a shared Tyres slider would be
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

**The player's car is 3D, the listener is the camera (as for the opponents), not a centred 2D voice.** The game
has two mixes: the cockpit (distance 1, centred) and the outside views (camera distance and angle). In 3D the
camera does both by itself: in the cockpit the engine sits a metre ahead (or behind, for the mid / rear engines),
the axles at their places, the wind around the cabin; in the chase views the same voices come from the car with
distance, direction and Doppler. The logic is therefore always evaluated at the game's cockpit values (distance 1,
angle 0), and the game's remaining view rules stay in the logic or map onto the buses:
- wind x 6 / 10 in the outside views (logic, unchanged: the game's cabin is *louder* in wind and road noise);
- shift sound in the cockpit views only (logic);
- the cockpit squeal side by the lateral acceleration (logic -> the front voice's lateral position);
- inside the cabin the world outside is muffled: a low-pass on the Opponent buses in the cockpit views (Reloaded).
A centred 2D voice would have needed the old distance / pan maths again for the outside views and Doppler only
for the opponents.

## 4. Modern effects (Reloaded only)

- Tunnel reverb: `AudioEffectReverb` on the SFX bus, its wet level faded in and out (`REVERB_FADE`) with the
  player car's tunnel flag (node modes 4, 7, 9, 12, 13); disabled while dry. On SFX because everything heard in a
  tunnel is in it (engine, tyres, wind, the opponent behind). The game's own tunnel logic stays: wind +20 / pitch
  94, TR6's random one-shot, and Reloaded's "Smooth tunnel sound" crossfade of those (`smooth_tunnel`).
- Distance low-pass: each voice's `attenuation_filter_cutoff_hz` / `attenuation_filter_db` (Godot damps the
  highs by more the further the source).
- Doppler: Godot's, every voice (`doppler_tracking`, the camera tracks its velocity).

## 5. Regression check

`verify/sound_logic.gd` drives a fixed AL1 run (Viper, 3000 ticks: full throttle, a lift, brake, hard steering
for squeal, horn, the cockpit view and then an outside view) plus segment sweeps through the TR6 tunnel / bridge
and the TR7 roadside stretch, and an opponent, and compares the per-tick logic targets (engine on / off volume and
pitch, wind volume / pitch, squeal slot / volume / pitch per axle, roadside loop, horn, one-shot slots and
volumes) with `verify/sound_logic_ref.txt`, recorded from the old channel mixer before it was removed.

## 6. Constants to tune by ear

(Filled in with the implementation.)
