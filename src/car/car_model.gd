## NFSSE car physics, ported from the EXE (car update 0x408e0, see toolkit/docs/EXE.md "Car physics").
##
## Floating point instead of the game's 16.16 fixed point, so results differ in detail; structure,
## constants and the use of every PBS field follow the code. Simplified (marked SIMPLIFIED below):
## collisions between cars, AI, network.
## The drive train (rpm, automatic gearbox, engine force, wheelspin) and the longitudinal path were
## checked tick by tick against the EXE running in an emulator (toolkit/docs/EXE.md "Car physics").
## The car moves on a flat plane; heading 0 = +z, positive yaw turns left.
## With a track (set_track) the pieces of the EXE that read the virtual road are active: segment
## tracking, road assist, grip bonus, shoulder surfaces, the invisible walls and the vertical part
## (0x38808): gravity, height, airborne phase and landing; pitch and roll follow the road plane as
## the game smooths them, and the pitch gives the slope force (car +0x3e1).
class_name CarModel
extends RefCounted

const G := 9.81
const TICK := 30.0                  # physics ticks per second (car +0x50a), dt = 1/30 (+0x506)
const POS_SCALE := 1.25             # position and heading advance 1.25 x v x dt (0x41241, 0x4155b)
const YAW_UNIT := 360.0 / 256.0     # yaw rate unit (car +0x74): 1/256 circle per second
const YAW_MAX := 150.0              # |yaw| clamp (0x41522)
const STEER_KEY_TARGET := 27.0      # keyboard steering target 0x1b0000 = 27/256 circle (0x48406)
# joystick: steering angle per step, data 0xc538 (0x4853c); step 0 = +T[0], j >= 1 = T[j + 1], j < 0 = -T[-j]
const STEER_TABLE := [0.2, 0.4, 0.7, 1.0, 1.4, 1.8, 2.3, 2.8, 3.4, 4.0, 4.8, 5.7, 6.6, 7.5, 8.5, 9.5, 10.5,
		11.5, 12.5, 13.5, 14.5, 15.5, 16.5, 17.5, 18.5, 19.5, 20.7, 21.9, 23.2, 24.3, 25.6, 26.9, 28.5, 30.0]
const STEER_STEPS := 35.0           # joystick: steps from the centre to the calibrated end, 3 of them dead zone (0x4e0b8);
                                    # Reloaded's analog_target keeps the dead zone and the table's shape
const SKID_MIN := 60.0              # skid mark from this slide amount on, with axle flag 1 or 2 (0x67212, 0x67229)
const REV_TABLE := [67, 67, 67, 119, 164, 212, 263, 341]   # data 0xc268, by gear R, N, 1..6
const RPM_MAX := 11000              # rpm clamp (0x3ed2b)
# surface table 0x4cc00 (filled by 0x3f364 at the car init): grip (8.8), drag factor (8.8), rolling decel
# (16.16 m/s^2), traction flag; entry 0 = road, 1 and 2 = the shoulder nibbles of the nodes (always equal
# except the flag in the AL3 branch). "spin" = traction flag (+0xc): gravel sound, cockpit shake (+0x4a6),
# rally mode wheelspin (0x3f09e)
const SURF_ROAD := {"grip": 1.0, "drag": 1.0, "roll": 0.2, "spin": false}
const SURF_MODE_M := {"grip": 1.5, "drag": 0.5, "roll": 0.1, "spin": true}
# shoulder entries by track number [0x4da12] and stage [0x4da0e] (0x3f364); the default branch is the one
# of AL1 (emulated: the port loses speed on the AL1 shoulder like the EXE, toolkit/docs/EXE.md "Surface table")
const SURF_SHOULDER := {"grip": 0xcc / 256.0, "drag": 0xf00 / 256.0, "roll": 0x5999 / 65536.0, "spin": true}
# track numbers: the name table at 0x36290 (prefix + stage + 1, "%s%d" at 0x3786b)
const TRACK_NUMBERS := {"cy": 0, "cl": 1, "al": 2, "tr1": 3, "tr2": 4, "tr6": 5, "tr3": 6, "tr7": 7, "tr4": 8}
# road assist: share of the across-road speed moved along the road, as a shift count per 8 m/s of
# |along| + |across| (data 0xc320, mode M 0xc36c; 19 entries each)
const ASSIST := [16, 10, 6, 4, 4, 4, 3, 3, 3, 3, 3, 2, 1, 1, 1, 1, 1, 1, 1]
const ASSIST_M := [16, 16, 8, 4, 2, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1]
const ANGLE_UNIT := TAU / 256.0     # the game's angle unit as 16.16: 1/256 circle
const START_NODE := 20              # grid node of the player (Head To Head slot 7, TrackRoad.grid_node; toolkit docs/EXE.md "Start grid")
const SLOPE_G := 2511.0 / 65536.0   # slope force: (sin(pitch) >> 8) x 2511 = g x sin(pitch) (0x38b92)
const SLOPE_UP := 0x2666 / 65536.0  # ... x 0.15 while the car climbs (+0x58 > 0, 0x38bcb)
const G_TICK := 21424.0 / 65536.0   # gravity per tick: dt / 4 x 0x9cf5c (9.81) >> 14 (0x38825), 0.327 m/s
const AIR_HEIGHT := 0.25            # airborne from 0x4000 = 0.25 m above the road (0x388be)
const AIR_PITCH := 0x3d7 / 65536.0  # nose-down drift per airborne tick, metres at the front point (0x38927)
const SHAKE: Array[int] = [0, 0, -1, -2, -2, -1, 0, 1, 2, 3, 4, 5, 5, 4, 3, 2, 0, -2, -4, -6, -7, -8, -7, -6,
		-5, -3, 0, 4, 8, 12, 16, 16]     # 0x4c28c, read backwards from the counter
const AIR_ROLL := 0x28f / 65536.0   # roll drift per airborne tick, metres at the side point (0x38921)

# --- tunable values (PBS field names) ---
var p := {}
var pbs := {}                       # the JSON the car came from
var car_name := "car"
var model_box := Vector3.ZERO       # the 3D model's box in m (x width, y height, z length; +0x64e/+0x652/+0x64a), 0 = none
var mode_m := false                 # global flag [0x4dd2c]: the rally mode cheat; 0 in a normal race
var nitro_cheat := false            # global flag [0x4cca0]: the NITRO cheat (typed in the menu, 0x44ace); 0 normally
var nitro_keys := false             # input: N held together with a Shift key or B (0x3edbb; read only with the cheat)
var nitro_combo := false            # input: both shift bits of the control word (0x3000), which the input code sets
                                    # for B + R + W held with the automatic gearbox (0x48dfc); no cheat needed
var auto_shift := true              # automatic gearbox (player option): shifts by 0x188a0, efficiency x 248/256;
                                    # change it while driving with set_automatic()
var start_in_gear := false          # tests: reset() puts the car in D / 1st with the clutch engaged (the state the
                                    # emulator harness starts from); false = the game's start in N (0x50915)
var ramp_pedals := true             # pedals follow the input with the game's rates (0x48990 / 0x48a80)
var steer_analog := false           # steering device: false = keys (0x483e4), true = analog (stick, wheel): direct
var steer_kbd_mult := 1             # Enhanced option steer=2: keyboard step x 2 (patched loads at 0x4840b..)
var fix_steer_overflow := false     # Reloaded: steer x v at 0x40e3c without the 32-bit overflow
var steer_input := true             # tests: false = the steering angle +0x18 is set from outside
# Reloaded addition (not the game): GRIP SCALE. Multiplies the car's own grip: the static axle limits of
# _update_limits (G x load share x PBS grip, not the weight transfer, not the surface factor, not the track bonus),
# so the lateral force (slip curve x limit), the friction circle and the brake force (pedal x (lim_f + lim_r))
# follow; plus the total lateral cap lat_max (0x40f52) and the braking cap brake_max (0x40ec2), which would otherwise
# keep the boosted axles at the PBS values. Set only by the AI driver: after the finish line of an open road
# (FINISH_GRIP: the AL1 Viper stops in about 215 m instead of 440) and by its rubber band while behind the player (up
# to 1 + RB_GRIP_BEHIND); the player never sets it. 1.0 = the game: every multiply is skipped (bit-identical).
var grip_scale := 1.0
# Reloaded addition (not the game): POWER SCALE. Multiplies the engine's positive drive force (_engine, 0x3ed68: torque
# table x pedal, or the first-gear launch term) before drive_scale; engine braking and drag are not touched. Set only
# by the AI driver's rubber band (ai_driver.gd: up to + RB_POWER_BEHIND, 12 %, on straights while far behind the player); the player never sets it.
# 1.0 = the game: the multiply is skipped (bit-identical). reset() puts it back to 1.0.
var power_scale := 1.0
# Reloaded deviation (not the game): DIRECT ANALOG INPUT. The game shapes every input with ramps / rate limits (keys
# 0x483e4 / 0x48990, joystick 0x4853c, analog pedal axis 0x48a80). Reloaded keeps them only for binary inputs (keys):
# an analog device (steer_analog / pedal_analog) sets the steering angle +0x18 = analog_target(x) and the pedals
# +0x3b1 / +0x3b9 = input x 255 at once, in the tick it arrives. The game's joystick rate limit is not ported any more
# (verify/emu/steer_input.py keeps a Python copy of it for the EXE comparison).
var pedal_analog := false           # pedal device: false = keys (0x48990 ramps, inputs 0 / 1), true = analog (triggers, pedals)
var exe_analog_pedals := false      # TEST ONLY (verify/aids.gd, case abs_analog against the EXE): inputs between 0 and 1
                                    # with pedal_analog off take the game's analog pedal axis 0x48a80 (ramps); main.gd
                                    # never sets it. Off: such inputs are applied directly as with pedal_analog
# Non-human driver (AI, Reloaded): its own control interface, no player input path (no keys, stick table, ramps or
# shift keys). With `driver` on, _tick ignores its input arguments and takes these control quantities as they are;
# everything downstream (0x40e05 speed term, halving above brake pedal 200, gearbox, physics) is the player's.
# Set them with control() / drive_tick(); the automatic's selector with set_selector().
var driver := false
var ctl_steer := 0.0                # steering angle +0x18 (units of 1/256 circle, + = left), clamped to +-30
var ctl_throttle := 0               # throttle pedal +0x3b1, 0..255
var ctl_brake := 0                  # brake pedal +0x3b9, 0..255
var ctl_handbrake := false          # handbrake +0x3f5
# driving aids: PBS 0x334 (ABS) / 0x338 (traction control) and the player options of the menu (words [0x76cad] /
# [0x76ca3], 0 = on); the loader (0x51046, 0x51083) sets car +0x492 / +0x48e = option on and PBS field > 0. The menu
# (0x73a80, on every car change) sets ABS on and traction control off for a car that has them: the defaults here.
var abs_option := true              # player option ABS ([0x4da5f + 75 x player])
var tc_option := false              # player option traction control ([0x4da5b + 75 x player])
var abs_pbs := false                # PBS 0x334 > 0: the car has ABS (NSX, ZR1, Supra, F512TR, RX-7, 911)
var tc_pbs := false                 # PBS 0x338 > 0: the car has traction control (NSX, ZR1, Supra)
var handbrake := false              # input: the handbrake key (control word bit 0x8000, 0x489e0 / 0x48ad2), also set
                                    # by the finish take-over (race_end.gd, 0x10180); copied into handbrake_on each tick

# --- state (car struct offsets in comments) ---
var pos := Vector2.ZERO             # +0x00 / +0x08 (x, z)
var heading := 0.0                  # +0x10, radians here
var vel := Vector2.ZERO             # +0x54 / +0x5c, world velocity m/s (the state that persists)
var v_lat := 0.0                    # +0x60, m/s, positive = left (car frame, derived each tick)
var v_long := 0.0                   # +0x68, m/s
var yaw := 0.0                      # +0x74, units of YAW_UNIT deg/s
var steer := 0.0                    # +0x18, units of 1/256 circle; positive = left here, right in the game
var steer_eff := 0.0                # steering angle the front axle uses (0x40e05), same units
var gear := -1                      # +0x3ed: -2 = R, -1 = N, 0 = 1st
var selector := 2                   # +0x3e9 of the automatic: 1 = R, 2 = N, 3 = D (the manual gearbox has 0 there)
var pedal_saved := 0                # +0x3b5: throttle pedal saved at a gear change, put back at its end
var rpm := 800                      # +0x3c1
var rpm_road := 700                 # +0x3c5, rpm from the road speed +0x6c (min 700)
var v_engine := 0.0                 # +0x6c, road speed the engine sees (above v_long while the wheels spin)
var clutch := false                 # +0x3f1, engaged
var clutch_ticks := -1              # +0x3bd, countdown of a gear change; -1 = none
var shifting := false               # +0x3f9, throttle cut during a gear change
var wheelspin := false              # [0xc288], set by the engine in first gear, cleared every tick
var nitro := false                  # this tick: the nitro block 0x3ed8e forced full throttle and x 4 engine force
var nitro_on := false               # [0xc31c]: a NITRO cheat boost was started and its lockout has not ended
var nitro_end := 0                  # [0xc314] / [0xc318]: timer value up to which the boost runs / the lockout lasts
var nitro_lock := 0
var timer_ticks := 0                # physics ticks since the car was made: the 100 Hz timer [0xd100] = ticks x 10/3
var race_tick := 0                  # physics ticks since reset(): the race clock [0x65c94] / 2 (0x6348c adds 2 per tick)
var handbrake_on := false           # +0x3f5: the handbrake of this tick (the input's key), also set by the rpm clamp at
                                    # 11000 (0x3ed41) for the rest of the tick
var abs_on := false                 # +0x4b6: ABS active this tick (0x409e5: only on every 4th tick, bit 0x10 of [0x4f1bc])
var tc_on := false                  # +0x4b2: traction control active this tick (same)
var rear_flags := 0                 # +0x426: 1 = slip angle capped / sliding, 2 = over the limit under power, 4 = sliding
var front_flags := 0                # +0x425, same for the front axle
var slide_f := 0.0                  # +0x405 slide amount front (0..150, tyre force unit); +0x409 rear
var slide_r := 0.0
var locked_f := false               # the axle took the locked-wheel path of 0x3f56c this tick (drawing only)
var locked_r := false
var skid_f := false                 # skid mark condition of 0x671dc for the front / rear axle
var skid_r := false
var squeal := false                 # tyre squeal condition (0x41709, sound 0x28)
var _circle_amt := 0.0
var over_rear := 0.0                # +0x40d, how far the rear axle was over its limit (0x3f7a8)
var speed_est := 0.0                # +0x70, max + min/4 of the world velocity components
var pedal_pos := 0                  # +0x3b1 throttle pedal 0..255 as the input code leaves it
var brake_pos := 0                  # +0x3b9 brake pedal
var lim_front := 0.0                # +0x3d1 axle grip limit, m/s^2
var lim_rear := 0.0                 # +0x3cd
var accel_long := 0.0               # +0x415 / total longitudinal accel of the last tick
var dbg := {}
var ai_view: RefCounted = null     # AiTactics.View: its place on the road as the AIs measure it, kept until it moves (no physics)
var _acc := 0.0
var prev_pos := Vector2.ZERO        # state of the previous tick, for drawing between ticks
var prev_heading := 0.0

# --- track state; unused (and without effect) while track == null ---
var track: TrackRoad = null
var segment := 0                    # +0x48, index into the virtual road
var surface := 0                    # +0x4a2, 0 = road, else the shoulder's surface index
var surf_shoulder := SURF_SHOULDER  # entries 1 and 2 of the surface table for this track (0x3f364)
var track_number := -1              # [0x4da12] of the track file (TRACK_NUMBERS), -1 = flat ground
var surf_flag := 0                  # +0x4a6: 4 while the surface of the tick has the traction flag (0x3f281)
var grip_bonus := 0.0               # +0x3c9, m/s^2
var road_offset := 0.0              # metres from the segment's node, positive = right
var height := 0.0                   # +0x04, from the road plane
var pitch := 0.0                    # +0x0c, radians, positive = nose up
var roll := 0.0                     # +0x14, radians, positive = left side higher
var road_normal := Vector3.UP       # normal of the road plane under the car
var prev_height := 0.0
var prev_road_height := 0.0         # road_height of the previous tick (drawing only: render_clearance)
var prev_pitch := 0.0
var prev_roll := 0.0
var pitch_g := 0.0                  # +0x0c in the game's units (1/256 circle), positive = nose down
var roll_g := 0.0                   # +0x14, 1/256 circle, positive = left side lower
var vy := 0.0                       # +0x58, vertical speed m/s, positive = up
var slope_acc := 0.0                # +0x3e1, longitudinal acceleration from the pitch, m/s^2 (positive = forward)
var road_height := 0.0              # +0x389, height of the road plane under the car
var on_ground := true               # +0x3fd, wheels on the ground; 0 = the axles deliver no force (0x3f7de)
var air_ticks := 0                  # +0x401, ticks in the air; -2 / -1 after a landing from more than 10
var low_gravity := false            # bit 0x20 of [0x4da28]: 1 g instead of 1.5 g; nothing in the game sets it
var landing := 0.0                  # this tick: landing after more than 10 ticks in the air, |+0x58| in m/s
						# (the game plays sound slot 37 with it, 0x38b44; and records event 0x54, 0x38a8f)
var landed := false                # this tick: that landing; the game plays sound slot 37 then (0x38b0b), also at landing = 0
var land_shake := 0                 # [0x4ba24]: 5 after such a landing, counts down per tick (camera, player only)
var wall_side := 0                  # -1 / 1 while touching the left / right wall
var wall_hits := 0
var wall_spin := false              # this tick: a wall hit the game turns into a crash (0x3ff76, not ported)
var wall_spins := 0
# body shake (drawing only, 0x66dc3): amplitude (game angle units) x SHAKE[counter] / 16 is added to the
# drawn pitch (+0x42d, counter +0x428) and roll (+0x429, counter +0x427); the counters run down per tick
var shake_pitch_amp := 0.0
var shake_roll_amp := 0.0
var shake_pitch_n := 0
var shake_roll_n := 0
var shake_pitch := 0.0              # Reloaded radians, this tick and the last one (interpolated when drawn)
var shake_roll := 0.0
var prev_shake_pitch := 0.0
var prev_shake_roll := 0.0
# roadside objects (0x1ebf4, run after all car ticks): a prop whose point lies in the car's rectangle is
# knocked over; no effect on the car
var prop_hit := -1                  # this tick: index of the prop hit, -1 = none (sound slot 33)
var prop_hits := 0

# what the sound code reads (toolkit/docs/EXE.md "Car sound"); CarSound listens to `ticked`
signal ticked                       ## after every 30 Hz tick
var sound_pedal := 0                # +0x3b1 as the tick leaves it: 0 during a gear change (0x3eab0)
var accel_lat := 0.0                # +0x411, lateral sum of the axle forces (positive = left here)
var lean_roll := 0                  # +0x365, body lean from the lateral acceleration, 16.16 game angle units
var lean_pitch := 0                 # +0x369, body lean from the longitudinal acceleration (1/256 circle = 0x10000)
var prev_lean_roll := 0             # the leans of the previous tick (drawing only: render_lean)
var prev_lean_pitch := 0
var last_gear := 0                  # +0x419, to notice a gear change (0x40c18)
var shift_anim := 0                 # +0x421, countdown of the gear lever animation, 16 at a gear change
var shift_sound := false            # this tick the countdown reached 11: the game plays the shift sound (0x40c93)
var wall_crash := 0.0               # this tick: speed into a hard wall (fence type 0) in m/s, 0 = none (0x404f0)
var wall_crash_side := 0
var wall_hit_peak := 0.0           # Reloaded: strongest hard wall hit since the last read (rumble.gd takes and clears it)

# --- crash mode (car mode 4, 0x1cfe0): a rigid body instead of the car physics, see _crash_start ---
const CRASH_SND_LEVEL := 0x6666 / 65536.0   # [0xa5d4] after its countdown [0xa5d0] ran out (0x1c896)
var crashed := false                # car +0x512 == 4 (+0x4f2 = 1): the body moves the car, no input
var crash := CrashBody.new()        # body struct car +0xc0
var crash_seg := 0                  # segment of the road frame car +0x8c..+0xb0 (0x7dbd8 when the segment changes)
var crash_end := 0                  # this tick: the crash ended, 1 = the car drives on (0x1ceb4), 2 = put back on the road
var crash_sound := 0                # this tick: impact sound type 2 / 4 (0x52e40), 0 = none
var crash_impact := 0.0             # its impulse (sound slot by its size, 0x52c38)
var crash_snd_level := CRASH_SND_LEVEL   # [0xa5d4]: an impact sound needs a larger impulse than this
var crash_snd_wait := 0             # [0xa5d0]
var crash_count := 0
var crash_basis := Basis()          # body orientation for drawing (Reloaded axes), this tick and the last one
var prev_crash_basis := Basis()
var crash_pos := Vector3.ZERO       # car position (body centre - half height x up), this tick and the last one
var prev_crash_pos := Vector3.ZERO

const PBS_KEYS := ["mass", "mass_front", "mass_rear", "front_drive", "brake_front", "weight_transfer",
		"brake_max_low", "brake_max_high", "drag", "top_speed", "efficiency", "wheelbase",
		"rpm_per_mps", "final_drive", "wheel_radius", "slip_cap", "redline", "idle",
		"grip_front", "grip_rear", "lat_max", "drive_scale", "shift_ticks", "rev_drop_free",
		"rev_rise_free", "rev_drop", "rev_rise", "engine_brake"]
const PBS_TABLES := ["gear_ratio", "gear_torque", "torque", "curve_front", "curve_rear"]

## Loads a car (PBS JSON as pbs.py exports it). An invalid dictionary (pbs_problems) is rejected with push_error and
## the model keeps its previous data unchanged: returns false; true when loaded.
func load_pbs(car: Dictionary) -> bool:
	var bad := pbs_problems(car)
	if not bad.is_empty():
		push_error("CarModel: car %s rejected: %s" % [str(car.get("_name", "?")), "; ".join(bad)])
		return false
	pbs = car
	car_name = car.get("_name", "car")
	model_box = CarMesh.box_size(car_name)
	p = {}
	for k in PBS_KEYS:
		p[k] = float(car[k])
	# automatic gearbox: upshift rpm per forward gear, PBS 0x294 (older JSON exports: from the raw bytes)
	var sr: Array = car.get("shift_rpm", [])
	if sr.is_empty() and car.has("_raw"):
		var raw: String = car._raw
		for i in maxi(car.gear_ratio.size() - 3, 0):
			var o := (0x294 + 4 * i) * 2
			sr.append(("%s%s%s%s" % [raw.substr(o + 6, 2), raw.substr(o + 4, 2), raw.substr(o + 2, 2), raw.substr(o, 2)]).hex_to_int())
	p["shift_rpm"] = sr.duplicate()
	# pedal rates per tick (PBS 0x33c..0x350; "steer_33c".. in older JSON exports)
	var names := ["throttle_rise", "throttle_fall", "brake_rise_low", "brake_rise_high", "brake_fall_low", "brake_fall_high"]
	var old := ["steer_33c", "steer_340", "steer_344", "steer_348", "steer_34c", "steer_350"]
	var dflt := [25, 17, 12, 2, 51, 51]
	for i in names.size():
		p[names[i]] = float(car.get(names[i], car.get(old[i], dflt[i])))
	p["gear_ratio"] = car.gear_ratio.duplicate()
	p["gear_torque"] = car.gear_torque.duplicate()
	p["torque"] = car.torque.duplicate(true)
	p["curve_front"] = car.curve_front.duplicate()
	p["curve_rear"] = car.curve_rear.duplicate()
	p["front_share"] = p.mass_front / (p.mass_front + p.mass_rear)
	# Reloaded only: scale on the grip curves (1.0 = PBS)
	p["curve_scale_front"] = 1.0
	p["curve_scale_rear"] = 1.0
	# steering input (0x483e4); 0x314 / 0x318 have no field in the JSON export, read from the raw bytes
	p["steer_step_kbd"] = float(car.get("steer_step_kbd", 4))
	p["steer_base"] = float(car.get("unk_30c", 2.2))
	p["steer_speed_k"] = float(car.get("unk_310", 2621)) / 65536.0
	p["steer_shl"] = float(_raw_i32(car, 0x314, 1))
	p["steer_sar"] = float(_raw_i32(car, 0x318, 1))
	# ABS / traction control of the car (PBS 0x334 / 0x338, 16.16; the loader tests > 0)
	abs_pbs = _raw_i32(car, 0x334, int(float(car.get("unk_334", 0.0)) * 65536.0)) > 0
	tc_pbs = _raw_i32(car, 0x338, int(float(car.get("unk_338", 0.0)) * 65536.0)) > 0
	_crash_setup(car)
	reset()
	return true

## What makes a car dictionary unusable for load_pbs ("" each: key = value, why); empty = fine. Every PBS_KEYS value a
## finite number, the tables present as arrays, and the values the model divides by safe: mass (1/mass, 0x014), the
## axle masses' sum (front_share), wheel_radius (the torque table's conversion), wheelbase (weight transfer, yaw
## inertia), drive_scale (65536 / drive_scale at 0x40ff6; at least 128 so that the rally mode's half, >> 6 in _engine,
## still gives an engine force), and the crash entry's mass and inertia when given (1 / both in CrashBody).
static func pbs_problems(car: Dictionary) -> PackedStringArray:
	var bad := PackedStringArray()
	for k: String in PBS_KEYS:
		if not car.has(k): bad.append("%s missing" % k); continue
		var v: Variant = car[k]
		if not (v is float or v is int) or not is_finite(float(v)): bad.append("%s = %s: not a finite number" % [k, str(v)])
	for k: String in PBS_TABLES:
		if not car.get(k) is Array or (car[k] as Array).is_empty(): bad.append("%s = %s: not a table" % [k, str(car.get(k))])
	if not bad.is_empty(): return bad
	for k: String in ["mass", "wheel_radius", "wheelbase"]:
		if float(car[k]) <= 0.0: bad.append("%s = %s: must be > 0" % [k, str(car[k])])
	if float(car.mass_front) + float(car.mass_rear) <= 0.0:
		bad.append("mass_front + mass_rear = %s: must be > 0" % str(float(car.mass_front) + float(car.mass_rear)))
	if int(float(car.drive_scale) * 0.5) >> 6 < 1: bad.append("drive_scale = %s: must be >= 128" % str(car.drive_scale))
	var c: Variant = car.get("crash", {})
	if c is Dictionary:
		for k: String in ["mass", "inertia"]:
			if (c as Dictionary).has(k):
				var v: Variant = c[k]
				if not (v is float or v is int) or not is_finite(float(v)) or float(v) <= 0.0:
					bad.append("crash.%s = %s: must be a finite number > 0" % [k, str(v)])
	return bad

## A signed dword of the PBS from the JSON's raw hex dump (fallback without the dump).
func _raw_i32(car: Dictionary, off: int, fallback: int) -> int:
	var raw: String = car.get("_raw", "")
	if raw.length() < (off + 4) * 2: return fallback
	var v := ("%s%s%s%s" % [raw.substr(off * 2 + 6, 2), raw.substr(off * 2 + 4, 2), raw.substr(off * 2 + 2, 2),
			raw.substr(off * 2, 2)]).hex_to_int()
	return v - 0x100000000 if v >= 0x80000000 else v

## The tuned values as a PBS JSON for pbs.py build (mass split from front_share).
func to_pbs() -> Dictionary:
	var c := pbs.duplicate(true)
	if c.is_empty(): return c
	for k in p:
		if c.has(k): c[k] = p[k]
	c.mass_front = p.mass * p.front_share
	c.mass_rear = p.mass * (1.0 - p.front_share)
	for side in ["front", "rear"]:
		var s: float = p["curve_scale_" + side]
		var cv: Array = p["curve_" + side].duplicate()
		for i in cv.size(): cv[i] = clampi(int(round(cv[i] * s)), 0, 255)
		c["curve_" + side] = cv
	for k in ["redline", "idle", "drive_scale", "shift_ticks", "rev_drop_free", "rev_rise_free",
			"rev_drop", "rev_rise", "engine_brake", "steer_step_kbd"]:
		c[k] = int(round(p[k]))
	return c

func reset() -> void:
	pos = Vector2.ZERO; heading = 0.0; vel = Vector2.ZERO; v_lat = 0.0; v_long = 0.0; yaw = 0.0; steer = 0.0
	steer_eff = 0.0; front_flags = 0; slide_f = 0.0; slide_r = 0.0; skid_f = false; skid_r = false; squeal = false
	rpm = int(p.get("idle", 800.0)); rpm_road = 700; v_engine = 0.0; accel_long = 0.0
	# the race start (0x50901): N, clutch open, no gear change running; the automatic's selector in N (0x5115c)
	gear = -1; selector = 2; clutch = false
	if start_in_gear: gear = 0; selector = 3; clutch = true
	pedal_saved = 0
	clutch_ticks = -1; shifting = false; wheelspin = false; rear_flags = 0; over_rear = 0.0
	speed_est = 0.0; pedal_pos = 0; brake_pos = 0
	race_tick = 0; handbrake_on = false; abs_on = false; tc_on = false    # 0x50b48 / 0x50b52, 0x5090b
	_acc = 0.0
	grip_scale = 1.0; power_scale = 1.0
	segment = 0; surface = 0; surf_flag = 0; grip_bonus = 0.0; road_offset = 0.0; height = 0.0; pitch = 0.0; roll = 0.0
	road_normal = Vector3.UP; pitch_g = 0.0; roll_g = 0.0; vy = 0.0; slope_acc = 0.0; road_height = 0.0
	on_ground = true; air_ticks = 0; landing = 0.0; land_shake = 0; landed = false
	wall_side = 0; wall_hits = 0; wall_spin = false; wall_spins = 0
	shake_pitch_amp = 0.0; shake_roll_amp = 0.0; shake_pitch_n = 0; shake_roll_n = 0
	shake_pitch = 0.0; shake_roll = 0.0; prev_shake_pitch = 0.0; prev_shake_roll = 0.0
	prop_hit = -1; prop_hits = 0
	if track != null: track.knocked.fill(0)         # zeroed at the race start (0x1c630)
	sound_pedal = 0; accel_lat = 0.0; lean_roll = 0; lean_pitch = 0; prev_lean_roll = 0; prev_lean_pitch = 0
	last_gear = gear; shift_anim = 0; shift_sound = false; wall_crash = 0.0; wall_crash_side = 0
	crashed = false; crash_end = 0; crash_sound = 0; crash_impact = 0.0; crash_count = 0
	crash_snd_level = CRASH_SND_LEVEL; crash_snd_wait = 0
	if track != null:
		# the player's grid place (0x7c938, Head To Head slot 7): node 20, lateral as TrackRoad.grid_lateral, along the road
		var s := track.start(START_NODE, track.grid_lateral(TrackRoad.GRID_PLAYER_SLOT, START_NODE))
		heading = s.heading; segment = s.segment; pos = s.pos
		place_on_road()
	snap_prev()
	_update_limits(0.0)
	if not p.is_empty():
		# the car init (0x3fcaf) leaves the surface out: only the first tick sees these
		lim_front = G * _share(true) * _mode("grip_front")
		lim_rear = G * _share(false) * _mode("grip_rear")

## After a teleport (reset, grid place, recovery, the end of a crash, a placed traffic car): the previous tick's state
## = the current one, so the drawing between ticks starts from the new place (no slide from the old one, no hanging
## wheels or landing bump from a stale road height). Drawing only: the tick takes its own prev_* over.
func snap_prev() -> void:
	prev_pos = pos; prev_heading = heading; prev_height = height; prev_road_height = road_height
	prev_pitch = pitch; prev_roll = roll
	prev_shake_pitch = shake_pitch; prev_shake_roll = shake_roll; prev_lean_pitch = lean_pitch; prev_lean_roll = lean_roll

## Drive on a virtual road (null = flat ground) and go to its start.
func set_track(t: TrackRoad) -> void:
	track = t
	surf_shoulder = shoulder_surface(t.track_name) if t != null else SURF_SHOULDER
	track_number = track_number_of(t.track_name) if t != null else -1
	if not p.is_empty(): reset()

## ABS available (car +0x492): the player option and PBS 0x334 (loader 0x51046).
func has_abs() -> bool:
	return abs_option and abs_pbs

## Traction control available (car +0x48e): the player option and PBS 0x338 (loader 0x51083).
func has_tc() -> bool:
	return tc_option and tc_pbs

## Track number [0x4da12] of a track file name (name table 0x36290), -1 if unknown.
static func track_number_of(track_name: String) -> int:
	var n := track_name.to_lower()
	return TRACK_NUMBERS.get(n, TRACK_NUMBERS.get(n.substr(0, 2), -1))

# --- derived values, as the loader (0x50e79, 0x18990) and car init (0x3fb90) compute them ---
func _mode(k: String) -> float:
	var v: float = p[k]
	if mode_m:
		match k:
			"grip_front", "grip_rear", "drive_scale", "brake_max_low", "brake_max_high": v *= 0.5
			"weight_transfer": v *= 1.5
			"efficiency": v *= 1.2
	return v

func _surface() -> Dictionary:
	if mode_m: return SURF_MODE_M
	return surf_shoulder if surface != 0 else SURF_ROAD

## Shoulder entries of the surface table for a track file name (0x3f364): AL3 (track 2, stage 2)
## 0.3 / 1 / 0.1, TR1 (track 3) 1.0 / 20 / 0.2, tracks from 4 on 1.2 / 1 / 0.2, else the default.
## In the AL3 branch the flag of entry 2 (the one the files use) is not written: it stays from the
## previous race, 0 (BSS) in the first race after the start, 1 after a race on any other track (every
## other branch sets it). Taken as 1 here, the usual case: gravel tyre sound and cockpit shake in the snow.
static func shoulder_surface(track_name: String) -> Dictionary:
	var n := track_name.to_lower()
	var t: int = TRACK_NUMBERS.get(n, TRACK_NUMBERS.get(n.substr(0, 2), -1))
	var stage := int(n.substr(2)) - 1 if t >= 0 and t < 3 else 0
	if t == 2 and stage == 2: return {"grip": 0x4c / 256.0, "drag": 1.0, "roll": 0x1999 / 65536.0, "spin": true}
	if t >= 4: return {"grip": 0x133 / 256.0, "drag": 1.0, "roll": 0x3333 / 65536.0, "spin": true}
	if t == 3: return {"grip": 1.0, "drag": 0x1400 / 256.0, "roll": 0x3333 / 65536.0, "spin": true}
	return SURF_SHOULDER

func _ratio(g: int) -> float:
	var i := g + 2
	return p.gear_ratio[i] if i >= 0 and i < p.gear_ratio.size() else 0.0

## Gear ratio with 8 fraction bits, as the drive train code uses it (ratio >> 8 everywhere).
func _ratio8(g: int) -> float:
	return floorf(_ratio(g) * 256.0) / 256.0

## Road rpm at speed v in gear g with the game's truncations (0x3eaba, 0x188a6).
func _road_rpm(v: float, g: int) -> int:
	var a := floorf(floorf(v * 256.0) * floorf(p.rpm_per_mps * 256.0) / 256.0)
	return int(floorf(a * floorf(_ratio(g) * 256.0) / 65536.0))

func _gear_torque(g: int) -> float:
	var i := g + 2
	return p.gear_torque[i] / 256.0 if i >= 0 and i < p.gear_torque.size() else 1.0

## 1/mass as the PBS stores it (0x014 = 65536/mass, an integer: Viper 41 instead of 41.56).
## Everything "per mass" uses it, so the game's car is about 1.3 % heavier than its PBS mass.
func _inv_mass() -> float:
	return floorf(65536.0 / p.mass) / 65536.0

## Load share of an axle as the car init computes it (0x3fba6: axle mass x 1/mass; the two do not
## add up to 1 because of the integer 1/mass).
func _share(front: bool) -> float:
	var fs: float = p.get("front_share", 0.5)
	return p.mass * (fs if front else 1.0 - fs) * _inv_mass()

## Torque table (0x18a04): 200 rpm steps, no interpolation; converted at load (0x18990) to
## m/s^2 per unit gear ratio: T x final_drive x efficiency / wheel_radius / mass. The efficiency
## is x 248/256 with the automatic gearbox (player option, edx of 0x18990).
func _drive_per_ratio(r: int) -> float:
	var t: Array = p.torque
	var first := int(t[0][0])
	var idx := (r + 100 - posmod(r + 100, 200) + 100 - first) / 200
	idx = clampi(idx, 0, t.size() - 1)
	var eff := _mode("efficiency") * (248.0 / 256.0 if auto_shift else 1.0)
	return t[idx][1] * p.final_drive * eff / p.wheel_radius * _inv_mass()

## Engine rpm per m/s in gear g as the integer the engine code divides by (0x3efd3).
func _rpm_per_mps(g: int) -> float:
	var d := floorf(floorf(p.rpm_per_mps * 256.0) * floorf(_ratio(g) * 256.0) / 65536.0)
	return d if d != 0.0 else 1.0

func _curve(front: bool, slip_deg: float) -> float:
	var cap: float = p.slip_cap * 360.0 / 256.0
	var s: float = min(slip_deg, cap)
	var idx := clampi(int(s / 45.0 * 512.0), 0, 511)
	var cv: Array = p.curve_front if (front or mode_m) else p.curve_rear
	var k: float = p.curve_scale_front if front else p.curve_scale_rear
	return cv[idx] / 128.0 * k

## Axle grip limits from load share, grip, weight transfer and surface (0x3fc41, 0x40f80).
## ax is the longitudinal sum of the axle forces before the 1/drive_scale step.
func _update_limits(ax: float) -> void:
	if p.is_empty(): return
	var transfer: float = _mode("weight_transfer") / p.get("wheelbase", 2.5) * ax
	var sg: float = _surface().grip
	var gf: float = G * _share(true) * _mode("grip_front")
	var gr: float = G * _share(false) * _mode("grip_rear")
	if grip_scale != 1.0: gf *= grip_scale; gr *= grip_scale     # Reloaded (grip_scale), skipped at 1.0
	lim_front = max((gf - transfer) * sg, 0.0)
	lim_rear = max((gr + transfer) * sg, 0.0)

# --- drive train: rpm 0x3ea98, gear change 0x3e9c4 / 0x188a0, engine force 0x3ed68 ---

## Engine rpm (0x3ea98). Returns the pedal the rest of the tick sees: 0 during a gear change.
func _rpm_update(pedal: int) -> int:
	if shifting: pedal = 0; pedal_pos = 0          # 0x3eab0 zeroes +0x3b1 itself; +0x3b5 keeps the old value
	rpm_road = maxi(_road_rpm(v_engine, gear), 700)
	var limit := (int(p.redline) * pedal) >> 8
	if not clutch:
		var neutral := gear == -1
		if pedal < 13:
			var d := int(p.rev_drop_free)
			if neutral: d /= 2
			if rpm > int(p.idle): rpm = maxi(rpm - d, int(p.idle))
			else: rpm = mini(rpm + d, int(p.idle))
		else:
			var r := pedal * int(p.rev_rise_free)
			if neutral: r /= 2
			rpm = mini(rpm + (r >> 8), limit)
	elif rpm > rpm_road:
		# falls towards the road rpm, 8 times slower while the rear wheels spin under power
		var d := int(p.rev_drop)
		if (rear_flags & 2) != 0 and pedal > 220: d /= 8
		rpm = maxi(rpm - d, rpm_road)
	else:
		rpm = mini(rpm + int(p.rev_rise), rpm_road)
	if auto_shift and gear == 0 and rpm < int(p.idle): rpm = int(p.idle)
	if rpm > RPM_MAX:
		# 0x3ed37: the clamp also sets +0x3f5, the handbrake field, for the rest of the tick (the input code
		# writes it again before the next one): over 11000 rpm the car brakes like with the handbrake
		rpm = RPM_MAX; handbrake_on = true
	rpm_road = mini(rpm_road, RPM_MAX)
	return pedal

## Gearbox part of the tick (0x40a3e): the automatic in D runs 0x3e9c4; in R / N the selector forces the gear
## every tick (0x40a56). The manual gearbox does nothing here (its countdown runs in the input code, 0x48941).
func _gearbox() -> void:
	if not auto_shift: return
	if selector == 3: _shift()
	elif selector == 2: gear = -1
	elif selector == 1: gear = -2

## Gear change of the automatic (0x3e9c4, every tick in D): the clutch stays open for shift_ticks
## ticks with the throttle cut, then the gear selection 0x188a0 runs again.
func _shift() -> void:
	if clutch_ticks > 0: clutch_ticks -= 1
	if clutch_ticks == 0:
		clutch = true; clutch_ticks = -1; shifting = false; pedal_pos = pedal_saved     # 0x3e9e7..0x3ea07
	if clutch_ticks >= 0: return
	var before := gear
	_select_gear()
	if gear != before:
		pedal_saved = pedal_pos
		shifting = true; clutch = false; clutch_ticks = int(p.shift_ticks)

## Shift keys (0x48714, called by the input code before the pedals), the gearbox part: `event` = a new press
## of this tick, 0 = none, 1 = down, 2 = up. The game's rule that makes a press out of the key level (a change
## against +0x3d5, the key state of the last call) and its start countdown gate (race clock [0x65c94] under 300)
## run in the input layer before the tick (ShiftKeys, src/input/shift_keys.gd); the car gets only the event.
## Automatic: the selector moves R - N - D (down from D goes to N at any speed, up from N to D in first gear
## with the clutch open for shift_ticks + 1 ticks). Manual: one gear down (clutch open for shift_ticks / 2) or
## up (shift_ticks), from 1st down to N and on to R. Then the manual's clutch countdown (SIMPLIFIED: also
## during the start countdown, where the game skips it; the car stands in N there, nothing counts). SIMPLIFIED:
## the up shift of a car with +0x48a = 4 (not the player's) sometimes takes 3 ticks more; left out.
func _shift_keys(event: int) -> void:
	if auto_shift:
		if event == 1 and selector >= 2: _selector_step(-1)
		elif event == 2 and selector <= 2: _selector_step(1)
	else:
		if event == 1 and gear >= -1:
			gear -= 1; clutch = false; shifting = true
			clutch_ticks = int(p.shift_ticks) / 2; pedal_saved = pedal_pos
		elif event == 2 and gear + 3 < p.gear_ratio.size():
			gear += 1; clutch = false; shifting = true
			clutch_ticks = int(p.shift_ticks); pedal_saved = pedal_pos
	if not auto_shift and clutch_ticks > -1:                       # 0x48941
		if clutch_ticks == 0:
			shifting = false; pedal_pos = pedal_saved
			if gear != -1: clutch = true
		clutch_ticks -= 1

## The automatic's selector one place down (-1) or up (+1), as a shift event moves it (0x48714).
func _selector_step(d: int) -> void:
	if d < 0:
		selector -= 1
		if selector == 2: gear = -1; clutch = false
		else: gear = 0; clutch = true; shifting = false          # R: the tick turns gear 0 into -2
	else:
		selector += 1
		if selector == 2: clutch = false; gear = -1
		else:
			gear = 0; clutch = false; shifting = true
			clutch_ticks = int(p.shift_ticks) + 1; pedal_saved = pedal_pos

## Non-human driver: the automatic's selector to `sel` (1 = R, 2 = N, 3 = D) directly, through the same state
## changes as the selector moving there one place at a time (N -> D: first gear, clutch open for shift_ticks + 1).
## Switches to the automatic if needed.
func set_selector(sel: int) -> void:
	if not auto_shift: set_automatic(true)
	sel = clampi(sel, 1, 3)
	while selector != sel: _selector_step(1 if sel > selector else -1)

## Non-human driver: the control quantities for the following ticks (driver mode on; see `driver`).
func control(steer_units: float, throttle_pedal: int, brake_pedal: int, hand := false) -> void:
	driver = true
	ctl_steer = steer_units; ctl_throttle = throttle_pedal; ctl_brake = brake_pedal; ctl_handbrake = hand

## Non-human driver: one physics tick with these control quantities.
func drive_tick(steer_units: float, throttle_pedal: int, brake_pedal: int, hand := false) -> void:
	control(steer_units, throttle_pedal, brake_pedal, hand)
	_tick(0.0, 0.0, 0.0, 0)

## Switches between the automatic and the manual gearbox while driving (the game sets it once per race from
## the player option). A running gear change is finished at once; the automatic's selector follows the gear.
func set_automatic(on: bool) -> void:
	if on == auto_shift: return
	auto_shift = on
	if clutch_ticks >= 0 or shifting:
		clutch_ticks = -1; shifting = false; pedal_pos = pedal_saved
	clutch = gear != -1 and on_ground
	selector = 1 if gear == -2 else (2 if gear == -1 else 3)

## Gear for display: R, N, the gear number, with the automatic D and the gear (e.g. "D3").
func gear_name() -> String:
	if gear == -2: return "R"
	if gear == -1: return "N"
	return ("D%d" if auto_shift else "%d") % (gear + 1)

## Gear selection (0x188a0): up when the road rpm in this gear passes the PBS shift rpm (0x294),
## down when the road rpm in the gear below would be under 15/16 of that gear's shift rpm.
func _select_gear() -> void:
	var sr: Array = p.shift_rpm
	var top: bool = gear + 3 == p.gear_ratio.size()
	var rr := _road_rpm(v_long, gear)
	if not top and gear < sr.size() and rr > int(sr[gear]):
		gear += 1
		rpm_road = _road_rpm(v_long, gear)
	elif gear > 0 and gear - 1 < sr.size():
		var rl := _road_rpm(v_long, gear - 1)
		if rl < int(sr[gear - 1]) * 15 / 16:
			rpm_road = rl; gear -= 1

## Nitro block at the start of the engine force (0x3ed8e..0x3eea8), only with the clutch engaged.
## With the NITRO cheat ([0x4cca0]) for the local player in a single machine game: N with a Shift key or B
## starts a boost when none runs ([0xc31c]): rpm = redline + 1200, boost up to timer + 200, lockout up to
## timer + 400 (the 100 Hz timer [0xd100]: 2 s boost, 2 s more before the next one). Otherwise, for a human
## player's car: every tick its control word carries both shift bits ([0x4ccac], 0x49445), boost with
## rpm = redline + 1200. A boost tick sets the throttle pedal +0x3b1 to 255 (it stays there for the input code)
## and makes _engine skip the engine braking / rev limiter and multiply the torque force by 4.
## SIMPLIFIED: the timer runs in steps of 10/3 per physics tick (the game's is real time, so several ticks of
## one frame see the same value); [0xc31c] is also cleared while the timer is under 100 (the first second
## after the program start), left out. Returns whether this tick is a boost tick.
func _nitro() -> bool:
	if not clutch: return false                       # 0x3ed88: the block is skipped with the clutch open
	if nitro_cheat:
		var now := timer_ticks * 10 / 3
		if nitro_keys and not nitro_on:               # 0x3edbb..0x3ee1d
			nitro_on = true; nitro_end = now + 200; nitro_lock = now + 400
			rpm = int(p.redline) + 1200
		if not nitro_on: return false
		if now > nitro_end:
			if now > nitro_lock: nitro_on = false      # 0x3ee5b
			return false
	elif not nitro_combo: return false                # 0x3ee6d: car index < humans [0x4da30], [0x4ccac + 4 x index]
	else: rpm = int(p.redline) + 1200
	pedal_pos = 255
	return true

## Engine force (0x3ed68) in the scaled-up unit of the tyre forces: x drive_scale/256 here, the sum of
## the axle forces is scaled back by 1/drive_scale in the tick (0x40ff6). Uses the car-frame speed
## of the previous tick. boost: a nitro tick (_nitro, 0x3ed8e): no engine braking, torque force x 4.
func _engine(pedal: int, boost := false) -> float:
	var ratio := _ratio8(gear)
	var redline := int(p.redline)
	var f := 0.0
	if clutch:
		if rpm_road > rpm:
			# engine slower than the road: drag
			f = floorf(-float(rpm_road - rpm) * 8.0 * p.engine_brake / 256.0) * ratio / 256.0
		else:
			var limit := (redline * pedal) >> 8
			if rpm > limit and not boost:
				# over the throttle-limited rpm: engine braking, at most 16 x v
				f = floorf(float(rpm - limit) * p.engine_brake / 256.0) * abs(ratio) / 256.0
				if f > 16.0 * abs(v_long): f = -16.0 * v_long
				else: f = -f * signf(v_long)
			else:
				f = min(floorf(_drive_per_ratio(rpm) * 256.0) / 256.0 * ratio * _gear_torque(gear), 7.0)
				# first gear, full throttle, engine more than 3 m/s away from the road speed:
				# the force follows the speed difference instead of the torque table
				var diff := float(rpm) / _rpm_per_mps(gear) - v_long
				if abs(diff) > 3.0 and pedal > 250 and gear < 1:
					f = diff * 1.25
					wheelspin = true
				else:
					f = f * pedal / 256.0
				if boost: f *= 4.0                    # 0x3f05b
				if power_scale != 1.0 and f > 0.0: f *= power_scale   # Reloaded (power_scale, AI rubber band), skipped at 1.0
	f *= float(int(_mode("drive_scale")) >> 6) / 4.0
	var spin := false
	if mode_m and _surface().spin and abs(f) > lim_rear and rpm < redline and pedal > 240:
		spin = true; f *= 4.0
	var sr: Array = p.shift_rpm
	var spin_rpm := int(sr[1]) if sr.size() > 1 else redline     # PBS 0x298
	if spin or (pedal > 240 and abs(f) > lim_rear - over_rear and spin_rpm - 500 > rpm and p.front_drive == 0.0):
		# wheels spin: the road speed the engine sees follows the engine rpm
		v_engine = float(rpm) / _rpm_per_mps(gear)
		if spin and rpm + 200 < redline:
			rpm += 150
			v_engine = float(rpm - 200) / _rpm_per_mps(gear)
		if v_long > 0.0: v_engine = max(v_engine, v_long)
		else: v_engine = min(v_engine, v_long)
	elif v_engine > v_long and v_engine > 0.0:
		v_engine = max(v_engine - REV_TABLE[clampi(gear + 2, 0, 7)] * 15.0 / 128.0, v_long)
	else:
		v_engine = v_long
	if mode_m and pedal > 250 and gear > 0 and v_long < 25.0: f *= 2.0
	return f

## Speed-dependent drag and rolling resistance (0x3f260), opposite to v, never more than stops it.
## The downforce drag term (car +0x49c/+0x49e) is 0: the loader clears both (0x510bc).
## SIMPLIFIED: the /8 while rolled more than 10 units on track types > 2 is left out.
func _resistance(v: float) -> float:
	var s := _surface()
	surf_flag = 4 if s.spin else 0
	var vi := floorf(v)
	var c := roundf(p.drag * floorf(65536.0 / p.mass)) / 65536.0      # scaled in place by the car init (0x3fc0e)
	var f: float = c * s.drag * vi * vi + s.roll
	f = min(f, abs(v) * TICK)
	return f if v < 0.0 else -f

## Friction circle (0x3f60c) with max + min/4 as the length. Over the limit the grip drops by the
## excess (at most 1/8) and only the longitudinal force is scaled; the lateral one is just clamped.
## Both are scaled with the handbrake, or with the brake pedal over 150 on a car without ABS (0x3f6fd).
## Traction control active (+0x4b2, 0x3f655): the longitudinal force first loses the excess over the limit
## (down to 0), then the length is taken again.
func _circle(f: Vector2, limit: float, rear: bool, pedal: int, brake_pedal: int) -> Vector2:
	var a: float = abs(f.y); var b: float = abs(f.x)
	var mag: float = max(a, b) + min(a, b) / 4.0
	if tc_on:
		if mag > limit:
			var ex := mag - limit
			if b > ex: b -= ex; f.x = b * signf(f.x)
			else: b = 0.0; f.x = 0.0
		mag = max(a, b) + min(a, b) / 4.0
	var over := 0.0
	if mag > limit:
		_circle_amt = mag - limit                                        # slide amount, uncapped (0x3f6a7)
		over = min(mag, limit * 1.125) - limit
		var k: float = floorf((limit - over) / mag * 256.0) / 256.0      # 8 fraction bits (0x3f6f3)
		if handbrake_on or (brake_pedal > 150 and not has_abs()):
			f *= k
		else:
			f.y = clamp(f.y, -limit, limit)
			if pedal < 50: f.x = clamp(f.x, -limit, limit)
			else: f.x *= k
	if rear and f.x * v_long > 0.0: over_rear = over
	return f

## One axle (0x3f7b8): the demand is the force that cancels the contact patch velocity in one tick.
## Laterally it is limited by curve(slip) x limit. Longitudinally drive and brake replace the demand
## (under power: drive + brake; else the demand, at most the brake force). Then the friction circle.
## A locked axle (brake pedal > 245 or brake force > 1.25 x limit) slides with 5/8 of the limit; with ABS
## (+0x492) the wheels only lock with the handbrake and a brake force > 1.25 x limit (0x3f88e).
## Returns (longitudinal, lateral) in the car frame.
## Also the axle flags (+0x425/+0x426) and the slide amount (+0x405/+0x409) that the tyre squeal (0x41709)
## and the skid marks (0x671dc) read. ABS active (+0x4b6) clears the slide amount of a braking axle (0x3fb2c);
## traction control (+0x48e) keeps the full lateral force of an axle spinning in first gear (0x3fa82).
func _axle(lat_need: float, long_need: float, drive: float, brake: float, limit: float,
		steer_rad: float, front: bool, pedal: int, brake_pedal: int) -> Vector2:
	if not on_ground:
		# wheels in the air (0x3f7de): no force, no flags
		if front: front_flags = 0; slide_f = 0.0; locked_f = false
		else: rear_flags = 0; slide_r = 0.0; locked_r = false
		return Vector2.ZERO
	# into the wheel frame
	var c := cos(steer_rad); var s := sin(steer_rad)
	var lon := long_need * c + lat_need * s
	var lat := -long_need * s + lat_need * c
	var slip := rad_to_deg(atan2(abs(lat), abs(lon) + 0.0001))
	var slip_u: float = min(slip * 256.0 / 360.0, p.slip_cap)     # 1/256 circle, capped by PBS 0xa4
	var flags := 1 if slip * 256.0 / 360.0 > p.slip_cap else 0    # 0x3f88b
	var amount := 0.0
	_circle_amt = 0.0
	var f := Vector2(lon, lat)
	var mag := 0.0
	var locked: bool = (brake_pedal > 245 and not has_abs()) or (limit * 1.25 < abs(brake) and (not has_abs() or handbrake_on))
	if front: locked_f = locked
	else: locked_r = locked
	if locked:
		# locked (0x3f56c)
		if abs(lon) > limit: flags |= 1                                 # 0x3f8fb
		mag = max(abs(lat), abs(lon)) + min(abs(lat), abs(lon)) / 4.0
		if mag > limit:
			f *= floorf(limit * 0.625 / mag * 256.0) / 256.0
			amount = mag - limit * 0.625
	else:
		var flat := _curve(front, slip) * limit
		var lat_amt := 0.0
		if abs(lat) > flat:
			# far beyond the curve (8 x) at a large slip angle: sliding (0x3f99a)
			if abs(lat) > flat * 8.0 and slip_u > 15.0:
				if slip_u > 30.0:
					flags |= 1; lat_amt = abs(lat) - flat * 8.0
				else:
					flags |= 4; lat_amt = (abs(lat) - flat * 8.0) / 4.0
			f.y = flat * signf(lat)
		var total := drive + (brake if lon > 0.0 else -brake)
		var power: bool = abs(brake) < abs(drive)
		if power:
			f.x = total
			if abs(f.y) + abs(f.x) > limit:
				flags = 2                                                 # a byte store: replaces 1 and 4
				if abs(f.x) > limit and wheelspin and not has_tc(): f.y /= 8.0
			mag = max(abs(f.x), abs(f.y)) + min(abs(f.x), abs(f.y)) / 4.0
			f = _circle(f, limit, not front, pedal, brake_pedal)
			amount = max(_circle_amt * 8.0, lat_amt)                      # 0x3fab2
		else:
			if abs(total) < abs(lon):
				f.x = abs(total) * signf(lon)
			mag = max(abs(f.x), abs(f.y)) + min(abs(f.x), abs(f.y)) / 4.0
			f = _circle(f, limit, not front, pedal, brake_pedal)
			# the game ORs the two 16.16 values (0x3fb2a)
			amount = float(int(_circle_amt * 65536.0) | int(lat_amt * 65536.0)) / 65536.0
			if abs_on: amount = 0.0                                       # 0x3fb2c
	amount = min(amount, 150.0)
	if front: front_flags = flags; slide_f = amount
	else: rear_flags = flags; slide_r = amount
	dbg["slip_f" if front else "slip_r"] = slip
	dbg["sat_f" if front else "sat_r"] = mag / max(limit, 0.001)
	# back to the car frame
	return Vector2(f.x * c - f.y * s, f.x * s + f.y * c)

# --- pedals: the input code moves +0x3b1 / +0x3b9 towards the input at fixed rates ---

func _toward(v: int, target: int, up: int, down: int) -> int:
	if target > v: return v + up if target - v > up else target
	if target < v: return v - down if v - target > down else target
	return v

## Throttle 0x48600: PBS 0x33c per tick up, 0x340 down.
func _ramp_throttle(target: int) -> void:
	pedal_pos = _toward(pedal_pos, target, int(p.throttle_rise), int(p.throttle_fall))

## Brake 0x48658: below pedal 144 PBS 0x344 x 1.25 up and 0x34c down, from 144 on 0x348 x 1.25 and 0x350.
func _ramp_brake(target: int) -> void:
	var low := brake_pos < 0x90
	var up := int(p.brake_rise_low if low else p.brake_rise_high)
	brake_pos = _toward(brake_pos, target, up + up / 4, int(p.brake_fall_low if low else p.brake_fall_high))

## Keys (inputs of exactly 0 or 1) as 0x48990. Anything between: applied directly (_pedals_direct), or with
## exe_analog_pedals (TEST ONLY) as the game's analog axis 0x48a80 (with ABS, +0x492, the analog brake sets the pedal
## at once instead of ramping it, 0x48b23).
## SIMPLIFIED: assumes one input call per physics tick (the game: every second tick, bit 4 of [0x4f1bc]).
func _pedals(th: float, br: float) -> void:
	var digital: bool = (th <= 0.0 or th >= 1.0) and (br <= 0.0 or br >= 1.0)
	if not digital and not exe_analog_pedals:
		_pedals_direct(th, br)
	elif digital:
		if th >= 1.0 and br >= 1.0:       # Reloaded: both pedals at once (the game: the throttle wins and releases the brake)
			_ramp_throttle(255); _ramp_brake(255)
		elif th >= 1.0:
			brake_pos = 0; _ramp_throttle(255)
		elif br >= 1.0:
			_ramp_brake(255); _ramp_throttle(0)
		else:
			brake_pos = mini(brake_pos, 100)
			if pedal_pos != 0: _ramp_throttle(0)
			elif brake_pos != 0: _ramp_brake(0)
	elif br > 0.0:
		pedal_pos = 0
		if has_abs(): brake_pos = int(round(br * 255.0))
		else: _ramp_brake(int(round(br * 255.0)))
	else:
		brake_pos = 0
		pedal_pos = _toward(pedal_pos, int(round(th * 255.0)), 76, 51 if clutch else 12)

## Direct analog pedals (Reloaded deviation, pedal_analog): the pedals take the input at once, 0..1 -> 0..255
## (1.0 included), no ramp, no rate limit. Reloaded deviation: throttle and brake are independent (the game's analog axis
## 0x48a80 zeroes the throttle while the brake is pressed).
func _pedals_direct(th: float, br: float) -> void:
	brake_pos = int(round(clampf(br, 0.0, 1.0) * 255.0))
	var target := int(round(clampf(th, 0.0, 1.0) * 255.0))
	# a falling throttle keeps the game's analog fall rate (0x48a80: 51 per tick, 12 with the clutch open): the free-revving
	# rpm is clamped to redline x pedal / 256, a trigger let go in a few ticks would otherwise snap the rpm down at once
	if target < pedal_pos: pedal_pos = maxi(target, pedal_pos - (51 if clutch else 12))
	else: pedal_pos = target

# --- steering input (0x10400 calls 0x483e4 for keys or 0x4853c for the joystick, once per tick; Reloaded: keys only,
# analog devices set the angle directly, see analog_target) ---
# 0x10400 also passes the angle to a point six segments ahead (0x10010), but drops it unless it is within
# 0x40 raw (0.001 units): in effect always 0, so it is left out here (it would bend the rules below slightly).
# The game's positive angle turns right (left key -> step -32, right key -> 28, joystick x grows to the right:
# assumed from the key order of the config at 0x36b12); the Reloaded frame is mirrored, positive = left.

## Keys (0x483e4): target +-27 units; step = PBS 0x300 x (PBS 0x30c - min(PBS 0x310 x floor|v|, 1.5)),
## at most 1.6 x 0x300 (Viper: 6.4 units below 15 m/s, 4.8 at 25, 2.8 from 38 m/s on). Moving forward the
## step is x 2 (<< PBS 0x314) towards the centre and / 2 (>> PBS 0x318) away from it; without a key x 4.
## dir: 1 = left key, -1 = right key, 0 = none.
func _steer_keys(dir: int) -> void:
	var target := STEER_KEY_TARGET * dir
	var f: float = min(floorf(abs(v_long)) * p.steer_speed_k, 1.5)
	var st: float = min(p.steer_base - f, 1.6) * p.steer_step_kbd * steer_kbd_mult
	if v_long > 0.0:
		if (steer < 0.0 and target > steer) or (steer > 0.0 and target < steer):
			st *= pow(2.0, p.steer_shl)
			if dir == 0: st *= 2.0
		else:
			st /= pow(2.0, p.steer_sar)
			if dir == 0: st /= 2.0
	steer = move_toward(steer, target, st)

const STEER_DEAD_STEPS := 3.0                          # of the STEER_STEPS: the joystick's dead zone (0x4e0b8)
const STEER_DEAD_ZONE := STEER_DEAD_STEPS / STEER_STEPS  # analog_target is 0 up to this |x| (3/35); main.gd: a stick
                                                         # inside it does not take the steering over from the keys

## Steering angle (units, + = left) for the analog position x (-1..1, + = left as everywhere in Reloaded), applied
## directly (Reloaded deviation, see steer_analog). The game's joystick (0x4e0b8 / 0x4853c) has 32 steps per side
## (x x 35, 3 of them dead zone) and the angle table 0xc538 (the Enhanced patch "analog" interpolates inside a step);
## Reloaded keeps the table's shape as one smooth, symmetric curve: 0 inside the dead zone |x| < 3/35, then linear
## through 0 and the table values T[0] ... T[32] evenly spaced up to full lock 28.5 units at |x| = 1 (the game's largest
## joystick angle). Unlike the game it is 0 at the centre (the game's step 0 is +0.2 units, slightly right).
func analog_target(x: float) -> float:
	var pv := absf(clampf(x, -1.0, 1.0)) * STEER_STEPS
	if pv <= STEER_DEAD_STEPS: return 0.0
	var w := (pv - STEER_DEAD_STEPS) / (STEER_STEPS - STEER_DEAD_STEPS) * 33.0   # 0 = dead zone edge (angle 0), k = T[k - 1]
	var k := mini(int(w), 32)
	var a0: float = 0.0 if k == 0 else STEER_TABLE[k - 1]
	var a := lerpf(a0, STEER_TABLE[mini(k, 32)], w - float(k))
	return a if x > 0.0 else -a

## Advances real time dt in fixed 1/30 s ticks.
## shift: a shift event (0 none, 1 down, 2 up; see _tick) for the first of the ticks.
func step(dt: float, throttle: float, brake: float, steer_in: float, shift := 0) -> void:
	_acc += dt
	while _acc >= 1.0 / TICK:
		_acc -= 1.0 / TICK
		_tick(throttle, brake, steer_in, shift)
		shift = 0

## Sets the car-frame speed directly (tests): forward and left in m/s.
func set_speed(forward: float, left := 0.0) -> void:
	var fwd := Vector2(sin(heading), cos(heading)); var lft := Vector2(cos(heading), -sin(heading))
	vel = fwd * forward + lft * left; v_long = forward; v_lat = left

## Position and heading for drawing: interpolated between the last two ticks, so a 30 Hz
## simulation looks smooth on a 60/120 Hz display (one tick of latency).
func render_pos() -> Vector2:
	if crashed:
		var p := prev_crash_pos.lerp(crash_pos, clamp(_acc * TICK, 0.0, 1.0))
		return Vector2(p.x, p.z)
	return prev_pos.lerp(pos, clamp(_acc * TICK, 0.0, 1.0))

func render_heading() -> float:
	return lerp_angle(prev_heading, heading, clamp(_acc * TICK, 0.0, 1.0))

## Drawing between ticks: the fraction of the tick since the last one (0 = the previous tick's state, 1 = this tick's).
func render_k() -> float:
	return clampf(_acc * TICK, 0.0, 1.0)

## Pitch and roll for drawing (radians, without the body shake): interpolated between the last two ticks.
func render_pitch() -> float:
	return lerpf(prev_pitch, pitch, render_k())

func render_roll() -> float:
	return lerpf(prev_roll, roll, render_k())

## Body shake (shake_pitch, shake_roll) and lean (lean_pitch, lean_roll, game units) for drawing: interpolated.
func render_shake() -> Vector2:
	var k := render_k()
	return Vector2(lerpf(prev_shake_pitch, shake_pitch, k), lerpf(prev_shake_roll, shake_roll, k))

func render_lean() -> Vector2:
	var k := render_k()
	return Vector2(lerpf(prev_lean_pitch, lean_pitch, k), lerpf(prev_lean_roll, lean_roll, k))

## One physics tick. shift: the shift event of this tick (0 none, 1 down, 2 up): a new press of that key, which the
## gearbox acts on (_shift_keys); the input layer makes it from the key level (ShiftKeys, src/input/shift_keys.gd).
func _tick(throttle: float, brake: float, steer_in: float, shift := 0) -> void:
	# [0xa5d0] / [0xa5d4]: the threshold of the crash impact sound falls back after 10 ticks (0x1c881)
	if crash_snd_wait > 0: crash_snd_wait -= 1
	else: crash_snd_level = CRASH_SND_LEVEL
	crash_end = 0; crash_sound = 0; crash_impact = 0.0
	# tick flags of 0x6348c: bit 0x10 of [0x4f1bc] when the race clock (2 per tick) is a multiple of 8
	var aid_tick := race_tick % 4 == 0
	race_tick += 1
	if crashed and track != null:
		_crash_tick()
		_finite_guard()
		ticked.emit()
		return
	var dt := 1.0 / TICK
	prev_pos = pos; prev_heading = heading; prev_pitch = pitch; prev_roll = roll
	prev_shake_pitch = shake_pitch; prev_shake_roll = shake_roll; prev_lean_pitch = lean_pitch; prev_lean_roll = lean_roll
	wall_spin = false; prop_hit = -1
	var fwd := Vector2(sin(heading), cos(heading))
	var left := Vector2(cos(heading), -sin(heading))
	wheelspin = false
	speed_est = max(abs(vel.x), abs(vel.y)) + min(abs(vel.x), abs(vel.y)) / 4.0      # 0x40908
	# input (0x10400, once per tick before the physics; v_long is still the previous tick's)
	if driver: steer = clampf(ctl_steer, -30.0, 30.0); shift = 0       # non-human driver: set directly
	elif not steer_input: pass
	elif steer_analog: steer = analog_target(steer_in)          # Reloaded: direct, no rate limit (0x4853c not used)
	else: _steer_keys(signi(int(roundf(steer_in))) if abs(steer_in) >= 0.5 else 0)
	# shift event, then the pedals (0x48990 calls 0x48714 first); in R the throttle drives backwards.
	# Both shift bits mean nitro: the control word reader clears them (0x49453; ShiftKeys reads no key then)
	timer_ticks += 1
	if nitro_combo: shift = 0
	_shift_keys(shift)
	handbrake_on = ctl_handbrake if driver else handbrake       # 0x489e0 / 0x48ad2: control word bit 0x8000
	if driver: pedal_pos = clampi(ctl_throttle, 0, 255); brake_pos = clampi(ctl_brake, 0, 255)
	elif pedal_analog: _pedals_direct(throttle, brake)          # Reloaded: direct (keys: the game's ramps below)
	elif ramp_pedals: _pedals(throttle, brake)
	else:
		pedal_pos = int(round(clamp(throttle, 0.0, 1.0) * 255.0))
		brake_pos = int(round(clamp(brake, 0.0, 1.0) * 255.0))
	# rally mode (0x40944): the handbrake becomes the brake pedal at 250
	if handbrake_on and mode_m: handbrake_on = false; brake_pos = 250
	# driving aids of this tick (0x409e5): only on every 4th tick and without the handbrake
	abs_on = aid_tick and not handbrake_on and has_abs()
	tc_on = aid_tick and not handbrake_on and has_tc()
	var brake_pedal := brake_pos
	# drive train; like the game with the car-frame speed of the previous tick (0x40a37..0x40a78)
	var pedal := _rpm_update(pedal_pos)
	var was_shifting := shifting
	_gearbox()
	if was_shifting and not shifting: pedal = pedal_pos        # 0x3ea07
	nitro = _nitro()
	if nitro: pedal = 255                                       # +0x3b1, read by the rest of the tick
	var drive := _engine(pedal, nitro)
	if tc_on and gear == 0: drive -= drive / 4.0                # 0x40a81: traction control, first gear: 3/4
	over_rear = 0.0                                             # 0x40aab
	# gear lever animation and shift sound (0x40c18): 16 at a gear change, counts down to 12, waits
	# there for the end of the clutch countdown, and at 11 the game plays the shift sound
	shift_sound = false; wall_crash = 0.0
	if gear != last_gear: shift_anim = 16; last_gear = gear
	if shift_anim > 0:
		if shift_anim > 12 or clutch_ticks < 1: shift_anim -= 1
		shift_sound = shift_anim == 11 and clutch_ticks < 1
	var drive_f: float = drive * p.front_drive
	var drive_r: float = drive - drive_f

	# brake force per axle (0x40aec): pedal x 330/256 x (lim_f + lim_r), split by brake_front;
	# pedal > 240: 20 on each axle
	var brake_f := 20.0; var brake_r := 20.0
	if brake_pedal <= 240:
		var brake_total := brake_pedal * 330.0 / 65536.0 * (lim_front + lim_rear)
		brake_f = brake_total * p.brake_front
		brake_r = brake_total - brake_f
	# handbrake (0x40b2b): no drive on the rear axle, rear brake force 40; the front keeps the pedal's
	if handbrake_on: drive_r = 0.0; brake_r = 40.0
	# rolling against the selected gear (0x40b48): the driven axle brakes instead of driving
	if abs(v_lat) < 0.1 and ((v_long > 1.0 and gear == -2) or (v_long < -1.0 and gear >= 0)):
		if drive_f != 0.0 and drive_f < lim_front: drive_f = 0.0; brake_f = _mode("brake_max_low")
		if drive_r != 0.0 and drive_r < lim_rear: drive_r = 0.0; brake_r = _mode("brake_max_low")
	# traction control (0x40bc0): off below throttle 40; else above 7 units of drive force the throttle pedal
	# +0x3b1 loses 12 (from 84 on), which the input code ramps on from; ABS off below brake 40 (0x40c05)
	if pedal_pos < 40: tc_on = false
	elif tc_on and abs(drive) > 7.0 and pedal_pos > 83:
		pedal_pos -= 12; pedal = pedal_pos
	if brake_pedal < 40: abs_on = false

	# resistances, still with the speeds of the previous tick (0x40cc8)
	var res_lat := _resistance(v_lat)
	var res_long := _resistance(v_long)
	# above top_speed the resistance is at least as large as the drive force (0x40cf0)
	if v_long > p.top_speed and abs(res_long) < abs(drive): res_long = -abs(drive)

	# world velocity into the car frame with the current heading (0x40d60)
	v_long = vel.dot(fwd); v_lat = vel.dot(left)
	var speed: float = abs(v_long) + abs(v_lat)

	# effective steering angle (0x40e05): more lock slowly, less with speed
	var st := steer
	if speed_est < 12.0:
		if brake_pedal < 10: st = steer * 1.5
	elif brake_pedal > 200: st = steer * 0.5
	else:
		# steer - steer x v / 128, but the game's 32-bit product steer x v (16.16 x 8.8) overflows from
		# |steer x v| = 128 (units x m/s) on and wraps: the term is (steer x v) mod 256 / 128, so it never
		# changes the angle by more than 1 unit. fix_steer_overflow (Reloaded) computes it in 64 bits.
		var prod := int(steer * 65536.0) * int(floorf(v_long * 256.0))
		if not fix_steer_overflow: prod = wrapi(prod, -0x80000000, 0x80000000)
		st = steer - float(prod / 32768) / 65536.0
	steer_eff = st
	var steer_rad := deg_to_rad(st * 360.0 / 256.0)

	# what each axle must deliver to stop its contact patch this tick (0x40d65): the car's speed by
	# load share, the yaw part in full (arm = wheelbase / 2)
	var fs := _share(true)
	var yaw_rad := deg_to_rad(yaw * YAW_UNIT)
	var yaw_v: float = yaw_rad * p.wheelbase / 2.0 * TICK
	var lat_f := -v_lat * TICK * fs - res_lat / 2.0 - yaw_v
	var lat_r := -v_lat * TICK * (1.0 - fs) - res_lat / 2.0 + yaw_v
	var lon_f := -v_long * TICK * fs - res_long / 2.0
	var lon_r := -v_long * TICK * (1.0 - fs) - res_long / 2.0

	var ff := _axle(lat_f, lon_f, drive_f, brake_f, lim_front, steer_rad, true, pedal, brake_pedal)
	var fr := _axle(lat_r, lon_r, drive_r, brake_r, lim_rear, 0.0, false, pedal, brake_pedal)
	# tyre squeal (0x41709): a slide amount, over 20 m/s, an axle with flag 1
	squeal = (slide_f != 0.0 or slide_r != 0.0) and speed_est > 20.0 and ((front_flags | rear_flags) & 1) != 0
	# skid marks (0x671dc, called from 0x68243 / 0x6836b): per axle, amount >= 60 and flag 1 or 2
	skid_f = slide_f >= SKID_MIN and (front_flags & 3) != 0
	skid_r = slide_r >= SKID_MIN and (rear_flags & 3) != 0

	var ax := ff.x + fr.x
	var ay := ff.y + fr.y
	# braking limit while the brake pedal is over 100 or the handbrake is on (0x40ec2) and total lateral limit
	# lat_max (0x40f52); on track number 3 (TR1) outside segments 98..464 the braking limit also caps the
	# lateral sum (0x40f1d)
	if brake_pedal > 100 or handbrake_on:
		var bmax: float = _mode("brake_max_low")
		if speed_est >= 40.0: bmax = max(_mode("brake_max_high"), bmax)
		elif speed_est >= 26.78: bmax = _mode("brake_max_high")
		if grip_scale != 1.0: bmax *= grip_scale                  # Reloaded (grip_scale), skipped at 1.0
		ax = clamp(ax, -bmax, bmax)
		if track_number == 3 and (segment <= 0x61 or segment >= 0x1d1): ay = clamp(ay, -bmax, bmax)
	var lat_max: float = p.lat_max
	if grip_scale != 1.0: lat_max *= grip_scale                   # Reloaded (grip_scale), skipped at 1.0
	var lat_cap: float = max(lat_max + grip_bonus, 0.0)   # the bonus of the previous tick
	ay = clamp(ay, -lat_cap, lat_cap)
	_update_limits(ax)       # grip of the next tick (0x40f80), from the unscaled sum
	if track != null: _track_bonus()
	# the longitudinal sum back from the tyre force unit: x PBS 0x32c / 256 (0x40ff6),
	# 0x32c = 65536 / drive_scale as an integer (Viper 102 / 256 = 0.398)
	ax *= floorf(65536.0 / floorf(_mode("drive_scale"))) / 256.0
	accel_long = ax

	# integrate (0x41034): below 0.3 m/s the forces act without resistance
	var a: float = p.wheelbase * _share(false)     # CG to front axle (car +0x461)
	var b: float = p.wheelbase * fs                # CG to rear axle (car +0x465)
	if speed < 0.3:
		v_lat += ay * dt; v_long += ax * dt
		if gear == -1 or pedal == 0: v_lat = 0.0; v_long = 0.0
	else:
		# the slope force of the last vertical update (+0x3e1) only acts here; the lateral one (+0x3d9) is
		# always 0 (0x38bbe)
		v_lat += (res_lat + ay) * dt
		v_long += (res_long + ax + slope_acc) * dt
		if abs(v_long) < 10.0 and (gear == -1 or pedal == 0):   # 0x410ee
			v_long -= v_long / 64.0; v_lat -= v_lat / 64.0

	_lean(ax, ay)

	# yaw (0x4132b): torque from the lateral axle forces, clamp 150
	var inertia: float = p.wheelbase * p.wheelbase * PI / 256.0
	var yaw_acc := (ff.y * a - fr.y * b) / inertia
	yaw = clamp(yaw + yaw_acc * dt, -YAW_MAX, YAW_MAX)

	# back to world with the same heading (0x41142), position, then heading, both x 1.25
	vel = fwd * v_long + left * v_lat
	if track != null: pos += _road_assist(vel) * dt * POS_SCALE
	else: pos += vel * dt * POS_SCALE
	heading += deg_to_rad(yaw * YAW_UNIT) * dt * POS_SCALE
	if track != null:
		_roll_pull()
		_road_edges()                                   # 0x40230, called at 0x4169d
	# end of 0x408e0 (0x419f2): the shake counters run down, roll by 2, pitch by 1
	if shake_roll_n > 1: shake_roll_n -= 2
	if shake_pitch_n > 0: shake_pitch_n -= 1
	if track != null:
		segment = track.track_segment(segment, pos)     # 0x5056c -> 0x4f534, after the physics
		prev_height = height; prev_road_height = road_height
		_vertical()                                     # 0x38808, after the segment update
		_props()                                        # 0x1c97a -> 0x1ebf4, after all cars
	shake_pitch = -shake_pitch_amp * SHAKE[shake_pitch_n] / 16.0 * ANGLE_UNIT
	shake_roll = -shake_roll_amp * SHAKE[shake_roll_n] / 16.0 * ANGLE_UNIT
	dbg["ax"] = ax; dbg["ay"] = ay; dbg["lim_f"] = lim_front; dbg["lim_r"] = lim_rear
	dbg["drive"] = drive
	sound_pedal = pedal; accel_lat = ay
	_finite_guard()
	ticked.emit()

## After a tick (normal or crash): a non-finite place, velocity, heading or height (a bad value got in somewhere) is
## reported and the car reset() to its start, instead of NaN spreading into the drawing, the collisions and the AI.
## Only reads while everything is finite.
func _finite_guard() -> void:
	if pos.is_finite() and vel.is_finite() and is_finite(heading) and is_finite(height): return
	var bad := PackedStringArray()
	if not pos.is_finite(): bad.append("pos %s" % str(pos))
	if not vel.is_finite(): bad.append("vel %s" % str(vel))
	if not is_finite(heading): bad.append("heading %s" % str(heading))
	if not is_finite(height): bad.append("height %s" % str(height))
	push_error("CarModel: car %s non-finite after tick %d (%s): reset" % [car_name, race_tick, ", ".join(bad)])
	reset()

## Body lean (0x41285, after the integration): with v_long + v_lat > 0.1 m/s (signed sum) each lean moves
## half way (truncated) to -(acceleration x gain), roll from +0x411 x PBS 0x2d4, pitch from +0x415 x PBS
## 0x2d8, both 8.8 x 8.8; else both lose half. Drawn by the body (0x66dd9, not used here) and the
## cockpit camera (0x1378c).
func _lean(ax: float, ay: float) -> void:
	if v_long + v_lat > 0x1999 / 65536.0:
		var tr: int = -((int(floorf(ay * 65536.0)) >> 8) * (int(floorf(float(pbs.get("roll_gain", 0.0)) * 65536.0)) >> 8))
		var tp: int = -((int(floorf(ax * 65536.0)) >> 8) * (int(floorf(float(pbs.get("pitch_gain", 0.0)) * 65536.0)) >> 8))
		@warning_ignore("integer_division")
		lean_roll += (tr - lean_roll) / 2
		@warning_ignore("integer_division")
		lean_pitch += (tp - lean_pitch) / 2
	else:
		@warning_ignore("integer_division")
		lean_roll -= lean_roll / 2
		@warning_ignore("integer_division")
		lean_pitch -= lean_pitch / 2

# --- track hooks ---

## Road assist (0x41147): the velocity used for the position update. In the frame of the segment's
## road direction the across component loses 1/2^k and its amount is added along the road, when the
## car moves forward along the road. The stored velocity is not changed.
func _road_assist(v: Vector2) -> Vector2:
	var h := track.heading[track.node(segment)]
	var dir := Vector2(sin(h), cos(h)); var lft := Vector2(cos(h), -sin(h))
	var al := v.dot(dir); var ac := v.dot(lft)
	var table: Array = ASSIST_M if mode_m else ASSIST
	var k: int = table[mini(int((abs(al) + abs(ac)) / 8.0), table.size() - 1)]
	if al > 0.0:
		var f := 1.0 / float(1 << k)
		al += abs(ac) * f
		ac -= ac * f
	dbg["assist_k"] = k
	return dir * al + lft * ac

## Heading pull while rolled (0x41565..0x4166e): with |roll| over 3 units the heading turns by
## sin(roll) x speed x (orientation of the next node - this one) / 128. The difference wraps in the game
## (16-bit angle arithmetic, emulated in verify/emu/heading_wrap.py): at the +-180 degree wrap of the road
## heading the step is the real 1..3 degrees, not about 357 (that was the phantom push on TR1-TR4).
func _roll_pull() -> void:
	if absf(roll_g) <= 3.0: return
	var d := wrapf(track.heading[track.node(segment + 1)] - track.heading[track.node(segment)], -PI, PI)
	heading -= sin(floorf(roll_g * 4.0) * TAU / 1024.0) * v_long * d / 128.0

## Grip bonus (0x4071c), added to both axle limits and to the lateral cap of the next tick:
## vertical curvature (slope of the next node minus this one, through the sine table in steps of
## 1/1024 circle) x speed x 4, x 1.5 when positive (compression), plus |roll| x |speed| / 64.
## SIMPLIFIED: the downforce term (v^2 x car +0x498 / +0x49a) is left out.
func _track_bonus() -> void:
	# the game subtracts the 14-bit slopes and shifts right by 4 (floor, so a small drop counts as -1)
	var q := floorf(roundf(track.slope_step(segment) * 16384.0 / TAU) / 16.0)
	var b := sin(q * TAU / 1024.0) * v_long * 4.0
	if b > 0.0: b *= 1.5
	b += abs(roll) / ANGLE_UNIT * abs(v_long) / 64.0
	grip_bonus = b
	lim_front = max(lim_front + b, 0.0)
	lim_rear = max(lim_rear + b, 0.0)

## Road edge and wall (0x40230), all against the node of the current segment: beyond the verge the
## shoulder surface applies from the next tick on; beyond barrier - half car extent the car is put
## back and loses speed.
func _road_edges() -> void:
	var n := track.node(segment)
	var h := track.heading[n]
	var lat := track.lateral(segment, pos)
	road_offset = lat
	# half extent of the car across the road, between width and length by its angle (0x401d8)
	var a := floorf(abs(wrapf(h - heading, -PI, PI)) / ANGLE_UNIT)
	if a > 64.0: a = 128.0 - a
	var length: float = pbs.get("length", 4.4); var width: float = pbs.get("width", 1.9)
	var half := ((length - width) * a / 64.0 + width) / 2.0
	wall_side = 0
	if lat < -track.verge_l[n]:
		surface = track.surface_l[n]
		var edge := half - track.barrier_l[n]
		if lat < edge: _wall(-1, edge + 0.3 - lat, track.fence_l[n], h)
	elif lat > track.verge_r[n]:
		surface = track.surface_r[n]
		var edge := track.barrier_r[n] - half
		if lat > edge: _wall(1, lat - (edge - 0.3), track.fence_r[n], h)
	else:
		surface = 0

## Wall response (0x40461): move the car back by the penetration (+ 0.3 m), cut the speed into the
## wall, take speed off along the road and turn the velocity 2 units away from the wall.
## A hard wall (fence type 0) hit with more than 6 m/s across the road is a crash for the sound (0x404f0).
## From 24 m/s across at over 35 m/s (34 / 45 in mode M) the car goes into the crash mode (0x3ff76, _crash_start).
func _wall(side: int, pen: float, fence: int, h: float) -> void:
	wall_side = side; wall_hits += 1
	pos += Vector2(cos(h), -sin(h)) * (pen * side)        # right of the road is (-cos h, sin h)
	var dir := Vector2(sin(h), cos(h)); var lft := Vector2(cos(h), -sin(h))
	var al := vel.dot(dir); var ac := vel.dot(lft)
	var m: float = abs(ac)
	if fence == 0 and m > 6.0: wall_crash = m; wall_crash_side = side; wall_hit_peak = maxf(wall_hit_peak, m)
	# body shake (0x4065e): min(|across| / 4, 10) units; at the right wall roll +, pitch -
	var amp: float = min(_trunc(m / 4.0), 10.0)
	shake_roll_amp = amp * side; shake_pitch_amp = -amp * side
	shake_roll_n = 30; shake_pitch_n = 30
	if m < 24.0: ac = clamp(ac, -2.0, 2.0)
	else: ac /= 4.0
	if al > 3.0: al = max(al - m * (0.625 if mode_m else 1.25), 0.0)
	elif al < -3.0: al = min(al + m * (0.5 if mode_m else 1.25), 0.0)
	var hv := h + side * 2.0 * ANGLE_UNIT
	vel = Vector2(sin(hv), cos(hv)) * al + Vector2(cos(hv), -sin(hv)) * ac
	# heading (0x3fed4, 0x40057): a car pointing into the wall by less than 19 units is set to
	# 5 units away from it (3.5 at walls with a fence type)
	var target := h + side * (2.0 + (3.0 if fence == 0 else 1.5)) * ANGLE_UNIT
	if (m >= 34.0 and speed_est > 45.0) if mode_m else (m >= 24.0 and speed_est > 35.0):
		wall_spin = true; wall_spins += 1
		_crash_start(side, m, fence, h)                 # 0x3ff76 -> 0x78204 -> 0x1cb14
	else:
		var diff := wrapf(target - heading, -PI, PI) * side
		if v_long > 0.0 and diff > 0.0 and diff < 19.0 * ANGLE_UNIT: heading = target
	if vy > 0.0: vy = 0.0                               # 0x40702: no upward speed after a wall hit

# --- vertical part (0x38808, called by 0x382d0 after the physics and the segment update) ---

## atan2 of the game (0x8bb7c): a 256-entry table of atan(i/256), the ratio rounded to 1/256; the
## result in 1/1024 circle, returned here in 1/256 circle.
static func atan_q(y: float, x: float) -> float:
	var ay := absf(y); var ax := absf(x)
	var a := 128.0
	if ax == 0.0 and ay == 0.0: return 32.0
	if ay != ax:
		var i := floorf(minf(ay, ax) / maxf(ay, ax) * 256.0 + 0.5)
		a = roundf(atan(i / 256.0) * 512.0 / PI)
		if ay > ax: a = 256.0 - a
	if x < 0.0: a = 512.0 - a
	return (-a if y < 0.0 else a) / 4.0

## sin of an angle in 1/256 circle as the game reads it: table in steps of 1/1024 circle (0x18448), then
## >> 8 (8 fraction bits).
static func sin_q(a: float) -> float:
	var s := roundf(sin(floorf(a * 4.0) * TAU / 1024.0) * 65536.0)
	return floorf(s / 256.0) / 256.0

## The road plane under the car (0x38548 with the car's heading, 0x382f0): road height at the car and
## the height of the plane, relative to it, one car length ahead (+0x371) and one car width to the
## left (+0x37d).
func _road_points() -> Vector3:
	var pl := track.plane(segment)
	var nrm := pl.normal
	road_normal = nrm
	var h := func(p: Vector2) -> float: return (pl.d - nrm.x * p.x - nrm.z * p.y) / nrm.y
	var fwd := Vector2(sin(heading), cos(heading)); var lft := Vector2(cos(heading), -sin(heading))
	var rh: float = h.call(pos)
	var length: float = pbs.get("length", 4.4); var width: float = pbs.get("width", 1.9)
	return Vector3(rh, float(h.call(pos + fwd * length)) - rh, float(h.call(pos + lft * width)) - rh)

## Pitch and roll towards the road plane (0x3871c): the target from the plane (raised by po at the front
## point and ro at the side point), the angles move 1/4 of the way per tick.
func _smooth_angles(pts: Vector3, po: float, ro: float) -> void:
	var length: float = pbs.get("length", 4.4); var width: float = pbs.get("width", 1.9)
	var tp := atan_q(po - pts.y, length)
	var tr := atan_q(-pts.z - ro, width)
	var sp := absf(_trunc((tp - pitch_g) / 4.0))
	var sr := absf(_trunc((tr - roll_g) / 4.0))
	var d := pitch_g - tp
	if d > sp: pitch_g -= sp
	elif d < -sp: pitch_g += sp
	d = roll_g - tr
	if d > sr: roll_g -= sr
	elif d < -sr: roll_g += sr

## Division that rounds towards zero at the game's resolution (16.16, sar with sign correction).
static func _trunc(v: float) -> float:
	return (floorf(absf(v) * 65536.0) / 65536.0) * signf(v)

## Vertical update (0x38808), after the physics and the segment update. Gravity 1.5 g (1 g with the
## unused low-gravity flag), the height advances by 1.25 x vy x dt like the position. Below the road
## plane (or less than 1/1024 m above it) the car is on the road: road height, pitch and roll towards
## the plane, and the vertical speed becomes the road's rise along the velocity. Up to 0.25 m above it
## the car keeps its height and speed but counts as on the ground. Higher it is in the air: no axle
## forces, clutch open, the nose drops and the roll grows with the air time. Landing after more than 20
## ticks bounces (vy += air/4 x g x dt), after more than 10 snaps pitch and roll to the road.
## The slope force comes from the car's pitch in every state (0x38b6f).
func _vertical() -> void:
	var pts := _road_points()
	road_height = pts.x
	landing = 0.0; landed = false
	vy -= G_TICK
	if not low_gravity: vy -= floorf(G_TICK * 65536.0 / 2.0) / 65536.0
	var y := height + 1.25 * vy * 136.0 / 4096.0      # ((vy + vy/4) >> 12) x (dt >> 4)
	var length: float = pbs.get("length", 4.4); var width: float = pbs.get("width", 1.9)
	if y - 1.0 / 1024.0 > pts.x:
		if y - pts.x < AIR_HEIGHT:
			_smooth_angles(pts, 0.0, 0.0)
			if not on_ground and gear != -1: clutch = true
			on_ground = true
		else:
			clutch = false; on_ground = false
			air_ticks += 1
			var ro := -air_ticks * AIR_ROLL if roll_g >= 0.0 else air_ticks * AIR_ROLL
			_smooth_angles(pts, air_ticks * AIR_PITCH, ro)
		height = y
	else:
		height = pts.x
		_smooth_angles(pts, 0.0, 0.0)
		var tp := atan_q(-pts.y, length); var tr := atan_q(-pts.z, width)
		vy = -(sin_q(tp) * v_long + sin_q(tr) * v_lat)
		if air_ticks > 20:
			# bounce after a long jump; /6 instead of /4 with the low-gravity flag on track "tr6" (0x38a1e)
			vy += float(air_ticks / 4) * G_TICK
		if air_ticks > 10:
			air_ticks = -2
			pitch_g = tp; roll_g = tr
			land_shake = 5
			landing = absf(vy); landed = true
			shake_pitch_amp = 9.0; shake_pitch_n = 29   # 0x38ac1: (-2 - 7) negated, counter 0x1d
		if air_ticks < 0: air_ticks += 1
		else: air_ticks = 0
		if not on_ground and gear != -1: clutch = true
		on_ground = true
	_update_slope()
	if land_shake > 0: land_shake -= 1
	pitch = -pitch_g * ANGLE_UNIT; roll = -roll_g * ANGLE_UNIT

## Slope force of the next tick from the pitch (0x38b6f).
func _update_slope() -> void:
	slope_acc = sin_q(pitch_g) * 256.0 * SLOPE_G
	if vy > 0.0: slope_acc *= SLOPE_UP

## Puts the car on the road plane under it, pitch and roll at their targets (start, reset).
func place_on_road() -> void:
	segment = track.track_segment(segment, pos)
	var pts := _road_points()
	var length: float = pbs.get("length", 4.4); var width: float = pbs.get("width", 1.9)
	road_height = pts.x; height = pts.x; vy = 0.0; slope_acc = 0.0; on_ground = true; air_ticks = 0
	pitch_g = atan_q(-pts.y, length); roll_g = atan_q(-pts.z, width)
	pitch = -pitch_g * ANGLE_UNIT; roll = -roll_g * ANGLE_UNIT

func render_height() -> float:
	if crashed: return lerpf(prev_crash_pos.y, crash_pos.y, clamp(_acc * TICK, 0.0, 1.0))
	return lerpf(prev_height, height, clamp(_acc * TICK, 0.0, 1.0))

## Height above the road plane under the car, interpolated like render_height (drawing only: the visual
## suspension's wheel droop and landing, car_mesh.gd HEAVE_HZ). 0 on the road.
func render_clearance() -> float:
	var k: float = clamp(_acc * TICK, 0.0, 1.0)
	return maxf(lerpf(prev_height - prev_road_height, height - road_height, k), 0.0)

## Body orientation for drawing: heading, pitch and roll of the car (interpolated between ticks).
## Local axes as in Reloaded: +z forward, +x left, +y up. In a crash: the body's orientation (h unused).
func render_basis(h: float) -> Basis:
	var k: float = clamp(_acc * TICK, 0.0, 1.0)
	if crashed:
		return Basis(prev_crash_basis.get_rotation_quaternion().slerp(crash_basis.get_rotation_quaternion(), k))
	var pt := lerpf(prev_pitch, pitch, k) + lerpf(prev_shake_pitch, shake_pitch, k)
	var rl := lerpf(prev_roll, roll, k) + lerpf(prev_shake_roll, shake_roll, k)
	return Basis(Vector3.UP, h) * Basis(Vector3.RIGHT, -pt) * Basis(Vector3.BACK, rl)

## Roadside objects (0x1ebf4): the props of the car's node that still stand; the first whose point lies in
## the car's rectangle (0x1ee80: |across| <= width / 2, |along| <= length / 2, height ignored) is knocked
## over. Only runs while the car is outside the lanes (0x1c918, see _outside_lanes). The rectangle is the 3D
## model's box as in the game (0x65160: full extents (max - min) of the shape vertices, min / max starting at 0;
## 0x1ee80 compares with half of them about the car's origin): width +0x64e (x), length +0x64a (z). Without a
## model export the PBS length and width stand in.
func _props() -> void:
	if not _outside_lanes(): return
	var n := track.node(segment)
	if not track.props_at.has(n): return
	var length: float = pbs.get("length", 4.4); var width: float = pbs.get("width", 1.9)
	if model_box != Vector3.ZERO: length = model_box.z; width = model_box.x
	var fwd := Vector2(sin(heading), cos(heading)); var rgt := Vector2(-cos(heading), sin(heading))
	var l: PackedInt32Array = track.props_at[n]
	for i in l:
		if track.knocked[i] != 0: continue
		var pp := track.prop_pos[i]
		var d := Vector2(pp.x, pp.z) - pos
		if absf(d.dot(rgt)) <= width / 2.0 and absf(d.dot(fwd)) <= length / 2.0:
			track.knocked[i] = 1        # game: race time / 1800 + 1 (0x1ece6)
			prop_hit = i; prop_hits += 1
			return

## Gate of the prop check (0x1c918): the lateral position +0x80 beyond lanes x lane width on either side.
## Lane width = whole metres of the right verge / right lanes, as 8.8 (table 0x7d15c, built at 0x7df41 for
## 1..3 lanes; 0 lanes: 0). +0x80 is taken as the offset from the node, positive right (assumed: its
## writer 0x786d4 is in the traffic code).
func _outside_lanes() -> bool:
	var n := track.node(segment)
	var lr := track.lanes_r[n]; var ll := track.lanes_l[n]
	var w := 0.0
	if lr > 0: w = floorf(floorf(track.verge_r[n]) * 256.0 / lr) / 256.0
	var lat := track.lateral(segment, pos)
	return lat > lr * w or lat < -ll * w

# --- crash mode (car mode 4) ---

## Body values of the car (PDN, SIMDATA/CARFAMS/<car>.PDN, loaded by 0x1e9cc): half extents, mass and inertia.
## From the car JSON's "crash" entry ({"half": [x, y, z], "mass": m, "inertia": i}) when an export provides it;
## else the 3D model's box (the PDN boxes are the model's box within a few mm: Viper 0.962 / 0.574 / 2.262)
## with mass 1 and inertia 2 (CZR1 and TRAFFC have exactly these, the Viper 1.04 / 2.03).
func _crash_setup(car: Dictionary) -> void:
	var c: Dictionary = car.get("crash", {})
	var half := Vector3(float(car.get("width", 1.9)) / 2.0, 0.58, float(car.get("length", 4.4)) / 2.0)
	if model_box != Vector3.ZERO: half = model_box / 2.0
	if c.has("half"): half = Vector3(float(c.half[0]), float(c.half[1]), float(c.half[2]))
	crash.setup(half, float(c.get("mass", 1.0)), float(c.get("inertia", 2.0)))

## Heading, pitch and roll of the body as the game reads them back each crash tick (0x2cb78): the inverse of
## the order the crash start builds the matrix in (0x2ccd0): heading, then roll, then pitch.
func _crash_angles() -> void:
	var b := crash.reloaded_basis()
	roll = asin(clampf(b.x.y, -1.0, 1.0))
	heading = atan2(-b.x.z, b.x.x)
	pitch = atan2(b.z.y, b.y.y)
	pitch_g = -pitch / ANGLE_UNIT; roll_g = -roll / ANGLE_UNIT

## Crash start (0x3ff76 in 0x3fed4, then 0x78204 -> 0x1cb14 / 0x1cbb0). The body starts with the car's
## position (raised by the half height along its up axis), velocity (vy included), the yaw rate as angular
## velocity about the vertical and a matrix from heading, roll and pitch. Then a kick on the angular velocity
## in the body's axes: roll and yaw from the speed into the wall, pitch from the angle to the wall, worked
## out in the game's 16.16 angle units (1/256 circle = 0x10000).
func _crash_start(side: int, m: float, fence: int, h: float) -> void:
	var hg := posmod(int(roundf(-heading / ANGLE_UNIT * 65536.0)), 0x1000000)
	# node orientation: 1/64 unit steps in the game (word << 10); the float heading is rounded back to them
	var target := roundi(-h / ANGLE_UNIT * 64.0) * 1024 - side * (0x20000 + (0x30000 if fence == 0 else 0x18000))
	var b := posmod(target - hg, 0x1000000)
	var c := 0x1000000 - b if b > 0x800000 else b
	if c > 0x400000: c = 0x1000000 - (b + 0x800000)     # as in the game: negative for b > 128 units
	var e := mini(int(m * 65536.0) - 0x60000, 0xe0000)  # |across| - 6, at most 14 (m/s)
	b = (b >> 3) if b < 0x800000 else 0x1000000 - ((0x1000000 - b) >> 3)
	if b > 0x800000: b -= 0x1000000
	@warning_ignore("integer_division")
	var a := ((c >> 16) * e) / 64                      # truncated towards zero (0x3ffd2)
	var kb := e - a
	if b <= 0: kb = -kb; e = -e
	var kc := a
	if fence == 0: kb = -kb
	else: kc = -a
	@warning_ignore("integer_division")
	var k0 := (kc * 3) / 4
	@warning_ignore("integer_division")
	var k1 := e / 4
	_crash_body()
	# 0x78204: the kick, w += k0 x right - k1 x up + kb x back
	crash.w += (crash.m0 * k0 - crash.m1 * k1 + crash.m2 * kb) / 65536.0
	_crash_begin(height)          # inside _tick before _vertical: `height` is still the previous tick's

## 0x1cbb0: the body from the car (position raised by the half height along its up axis, velocity with vy, the
## yaw rate as angular velocity about the vertical, matrix from heading, roll and pitch), timer 300.
func _crash_body() -> void:
	crash.pos = CrashBody.to_body(Vector3(pos.x, height, pos.y))
	crash.vel = CrashBody.to_body(Vector3(vel.x, vy, vel.y))
	crash.w = Vector3(0.0, deg_to_rad(yaw * YAW_UNIT), 0.0)
	crash.set_reloaded_basis(Basis(Vector3.UP, heading) * Basis(Vector3.BACK, roll) * Basis(Vector3.RIGHT, -pitch))
	crash.pos += crash.m1 * crash.half.y
	crash.timer = CrashBody.TIMER

## The car is in the crash mode from now on (after _crash_body and the kick). `prev_y`: the height of the
## previous tick (the drawn pose the crash's drawing starts from).
func _crash_begin(prev_y: float) -> void:
	crashed = true; crash_count += 1; crash_seg = segment
	crash_basis = crash.reloaded_basis()
	crash_pos = CrashBody.from_body(crash.pos - crash.m1 * crash.half.y)
	prev_crash_pos = Vector3(prev_pos.x, prev_y, prev_pos.y)
	prev_crash_basis = Basis(Vector3.UP, prev_heading) * Basis(Vector3.RIGHT, -(prev_pitch + prev_shake_pitch)) * Basis(Vector3.BACK, prev_roll + prev_shake_roll)

## Reloaded's car-to-car crash (car_collision.gd, CarCollision.CRASH_IMPULSE): into the crash mode like a wall
## crash, but the kick comes from the hit instead of the game's fixed one (0x1e838: w x 0.35, w += -3.85 x road
## side - 1.85 x road forward, vel += 5.7 m/s up). Here: w x KICK_KEEP_W, then KICK_W rad/s about the horizontal axis
## up x n, so the roof tips away along `n` (the direction of the impulse this car got, Reloaded (x, z), unit),
## and KICK_UP m/s up. Needs a road (the crash mode runs only there).
func crash_hit(n: Vector2) -> void:
	if crashed or track == null: return
	_crash_body()
	var nb := CrashBody.to_body(Vector3(n.x, 0.0, n.y))
	crash.w = crash.w * CarCollision.KICK_KEEP_W + Vector3.UP.cross(nb) * CarCollision.KICK_W
	crash.vel.y += CarCollision.KICK_UP
	_crash_begin(prev_height)     # after all ticks: prev_height is the previous tick's

## Road frame of the crash (0x7dbd8, body space, fixed point as in the game: CrashBody.road_frame): node point,
## its right vector, forward to the next node and up = forward x right (TRI space).
func _crash_frame() -> Dictionary:
	var n := track.node(crash_seg)
	return CrashBody.road_frame(TrackRoad.tri3(track.pos[n]), TrackRoad.tri3(track.pos[track.node(crash_seg + 1)]),
		TrackRoad.tri3(track.right[n]))

## One tick of the crash mode for the player's car (0x1cfe0): integrate the body, collide it with the crash
## wall on its side of the node, a tunnel ceiling and the road plane, write it back to the car. The countdown
## (300) runs 1 per tick, 3 while the body is slow and lies on a side, its roof or its wheels; the car drives
## on (0x1ceb4) when it is slow, upright and faces along the road, and is put back on the road (lane centre,
## standing, N) when the countdown runs out.
func _crash_tick() -> void:
	prev_pos = pos; prev_heading = heading; prev_height = height; prev_pitch = pitch; prev_roll = roll
	prev_road_height = road_height
	prev_crash_basis = crash_basis; prev_crash_pos = crash_pos
	prev_shake_pitch = 0.0; prev_shake_roll = 0.0; shake_pitch = 0.0; shake_roll = 0.0
	prev_lean_pitch = lean_pitch; prev_lean_roll = lean_roll
	shake_pitch_n = 0; shake_roll_n = 0
	wall_spin = false; prop_hit = -1; wall_crash = 0.0; shift_sound = false; landing = 0.0; landed = false; wall_side = 0
	skid_f = false; skid_r = false; squeal = false; nitro = false
	timer_ticks += 1
	var c := crash
	# segment (0x5056c) and, when it changed, the road frame (0x7dbd8); node data from the segment
	var s := track.track_segment(segment, pos)
	if s != segment: segment = s; crash_seg = s
	var f := _crash_frame()
	var pt: Vector3 = f.pf; var rt: Vector3 = f.rf; var up: Vector3 = f.uf; var fw: Vector3 = f.ff
	var ns := track.node(segment)
	c.integrate()
	# crash walls (0x1d14f): only the one on the side of the body's centre, barrier distance (node +2 / +3,
	# 1/8 m) + 1 m with no fence type on that side or on a bridge (mode 5), else + 3.25 m
	var impact := 0.0
	if (c.pos - pt).dot(rt) > 0.0:
		var ex := CrashBody.WALL_EXTRA if track.fence_r[ns] == 0 or track.mode[ns] == 5 else CrashBody.WALL_EXTRA_FENCE
		var dr := (roundi(track.barrier_r[ns] * 8.0) << 13) + roundi(ex * 65536.0)
		impact = maxf(impact, c.plane(-rt, CrashBody.wall_point(f, dr)))
	else:
		var ex := CrashBody.WALL_EXTRA if track.fence_l[ns] == 0 or track.mode[ns] == 5 else CrashBody.WALL_EXTRA_FENCE
		var dl := -(roundi(track.barrier_l[ns] * 8.0) << 13) - roundi(ex * 65536.0)
		impact = maxf(impact, c.plane(rt, CrashBody.wall_point(f, dl)))
	if track.mode[ns] == 4: impact = maxf(impact, c.plane(-up, pt + up * CrashBody.CEILING))   # tunnel ceiling
	impact = maxf(impact, c.plane(up, pt))                  # road plane
	# the car while it crashes (0x1d455): angles from the body, pedals, speeds, gear and steering zeroed
	_crash_angles()
	pedal_pos = 0; brake_pos = 0; sound_pedal = 0
	rpm = rpm - 200 if rpm > 200 else 0
	v_long = 0.0; v_lat = 0.0; yaw = 0.0; v_engine = 0.0; rear_flags = 0; front_flags = 0
	clutch = false; gear = -1; clutch_ticks = -1; pedal_saved = 0; shifting = false; steer = 0.0; steer_eff = 0.0
	if selector != 0: selector = 2
	last_gear = gear
	# rest damping (0x1d565): slow, on the road and lying flat on any side: velocities halved
	if absf(c.vel.x) < CrashBody.REST_V and absf(c.vel.y) < CrashBody.REST_V and absf(c.vel.z) < CrashBody.REST_V \
			and absf(c.w.x) < CrashBody.REST_W and absf(c.w.y) < CrashBody.REST_W and absf(c.w.z) < CrashBody.REST_W \
			and c.dist < 0.2:
		var a := c.m1.dot(up)
		if a > 1.0 - CrashBody.REST_TILT or a < CrashBody.REST_TILT - 1.0 or absf(a) < CrashBody.REST_TILT:
			c.vel *= 0.5; c.w *= 0.5
	# countdown (0x1d87e; the traffic check before it, 0x1d7fd, has no cars to look at here)
	if c.timer == 0:
		_crash_reset(f, ns)
		return
	c.timer -= 1
	if c.timer != 0 and absf(c.vel.y) < CrashBody.SLOW and absf(c.w.z) < CrashBody.SLOW:
		var a := c.m1.dot(up)
		if absf(c.vel.x) < CrashBody.SLOW and absf(c.vel.z) < CrashBody.SLOW and absf(c.w.x) < CrashBody.SLOW \
				and absf(c.w.y) < CrashBody.SLOW:
			c.timer -= 1
			if a > CrashBody.UPRIGHT or a < -CrashBody.UPRIGHT or absf(a) < CrashBody.SIDE:
				if a > CrashBody.UPRIGHT and -c.m2.dot(fw) > CrashBody.FACING: _crash_drive_on()
				elif c.timer != 0: c.timer -= 1
		elif c.m2.dot(up) > 0.9 and a > CrashBody.UPRIGHT:
			_crash_drive_on()             # 0x1de67: cannot happen with an orthonormal matrix
	# sound (0x1e101): on the road, the slide amount from the contact point's speed; impact sound type 4
	# with the wheels down, 2 else, when the impulse beats the last one by 0.5 (or 10 ticks passed)
	if c.dist < 0.2:
		if c.impulse > 0.0:
			var sl := 30.0 * (absf(c.contact_vel.x) + absf(c.contact_vel.z))
			slide_f = 0.0 if sl < 35.0 else minf(sl, 700.0)
		var typ := 4 if c.m1.y > 0xcccc / 65536.0 else 2
		slide_r = (typ * 256 + 1) / 65536.0              # +0x409 = type << 8 | 1, as raw 16.16
		if crash_snd_level < impact:
			if c.mass < 8.0: crash_sound = typ; crash_impact = impact
			crash_snd_level = impact + 0.5; crash_snd_wait = 10
	else:
		slide_f = 0.0
	# back to the car (0x1e213): position = body centre - half height x up; matrix tidied every 4 ticks
	var cp := CrashBody.from_body(c.pos - c.m1 * c.half.y)
	pos = Vector2(cp.x, cp.z); height = cp.y
	var cv := CrashBody.from_body(c.vel)
	vel = Vector2(cv.x, cv.z); vy = cv.y
	if (c.timer & 3) == 2 or c.timer == 0: c.orthonormalize()
	crash_basis = c.reloaded_basis(); crash_pos = Vector3(pos.x, height, pos.y)
	if track != null: _props()

## 0x1ceb4 (-> 0x1cd40 with mode 2): the car drives on from where the body is, with the body's velocity and
## half its yaw rate; N in the automatic's selector (the player selects D again).
func _crash_drive_on() -> void:
	var c := crash
	var cp := CrashBody.from_body(c.pos - c.m1 * c.half.y)
	pos = Vector2(cp.x, cp.z); height = cp.y
	var cv := CrashBody.from_body(c.vel)
	vel = Vector2(cv.x, cv.z); vy = cv.y
	yaw = c.w.y * 128.0 / PI / 2.0                    # (yaw + (-w.y x 40.74 - yaw)) >> 1 with yaw = 0 (0x1ce4f)
	c.timer = 0; slide_f = 0.0; slide_r = 0.0
	_crash_angles()
	if selector != 0: selector = 2
	crashed = false; crash_end = 1

## Reset when the countdown ran out (0x1d8a8): the body is set to the road frame and moved across to the
## middle of the first lane right of the centre line (lane width from table 0x7d15c, see _outside_lanes), the
## car stands there in N at idle (0x1cd40 mode 2, 0x38808 with edx 0).
func _crash_reset(f: Dictionary, ns: int) -> void:
	var c := crash
	var pt: Vector3 = f.pf; var rt: Vector3 = f.rf; var up: Vector3 = f.uf; var fw: Vector3 = f.ff
	c.m0 = rt; c.m1 = up; c.m2 = -fw
	var lr := track.lanes_r[ns]
	var lw := 0.0
	if lr > 0: lw = floorf(floorf(track.verge_r[ns]) * 256.0 / lr) / 256.0
	c.pos += rt * (lw / 2.0 - (c.pos - pt).dot(rt))
	_crash_angles()
	pedal_pos = 0; brake_pos = 0; rpm = 700; rpm_road = 0
	v_long = 0.0; v_lat = 0.0; yaw = 0.0; v_engine = 0.0; rear_flags = 0; front_flags = 0
	clutch = false; gear = -1; clutch_ticks = -1; pedal_saved = 0; shifting = false; steer = 0.0
	if selector != 0: selector = 2
	var cp := CrashBody.from_body(c.pos - c.m1 * c.half.y)
	pos = Vector2(cp.x, cp.z); height = cp.y
	c.timer = 0; slide_f = 0.0; slide_r = 0.0
	crashed = false; crash_end = 2
	place_on_road()
	vel = Vector2.ZERO; vy = 0.0; yaw = 0.0; speed_est = 0.0
	snap_prev()

# compatibility with the Reloaded UI
var vx: float:
	get: return v_long
var yaw_rate: float:
	get: return deg_to_rad(yaw * YAW_UNIT) * POS_SCALE
