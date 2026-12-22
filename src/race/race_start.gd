## The game's race start: the race clock, the start countdown with its lights and the start camera. Runs only
## with the race simulation on (`enabled`, main.gd set_race: "Configure Race…" / `--race`); off, the clock still
## counts but nothing is gated and the HUD keeps its own clock (Reloaded's behaviour before the option).
##
## Game (static reading; lights, shift keys and clock format emulated by verify/emu/start_lights.py):
## - Race clock [0x65c94]: 0 at the race init (0x6356c, which also arms the six cue flags [0x65c9c..0x65ca6]),
##   + 2 after every race tick (0x63551, after the control and physics loops 0x519d8): 60 per second at the
##   30 Hz physics. During tick n (from 0) the clock is 2 n.
## - Shift keys (0x48714): while the clock is < 300 the key state +0x3d5 is stored and nothing else happens
##   (no gear change, no clutch countdown). A key held through the countdown is no new press at 300.
##   Nothing else holds the car: it starts in N (0x50901), throttle revs the engine, the brake works; it moves
##   only after a shift key (automatic N -> D, manual N -> 1st) from clock 300 on. A "false start" is
##   impossible, a launch from revs at the green light is the gearbox's normal N -> D with the saved pedal.
## - Start lights 0x2dbbc, called by the bar code 0x30d8c (at 0x3115a) while the clock is < 360 instead of the
##   bar: five lamps of 120 x 28 at x = 0, 130, 260, 390, 520, y = 1 (640x480 branch; 65 / 0 at 320x200), on a
##   strip cleared to black ([0x5d5c8] = nearest to VGA (0, 0, 0)). Lamps 0-2 red, 3-4 yellow; lamp i lit
##   ('srdl' / 'syll', else 'srdd' / 'syld') from clock 60 i (k = clock / 60, lit while i <= k); from 300
##   all five 'sgrn'. The Enhanced patch stretches the lamps and their step by the screen width (patcher hud.py,
##   exe.py 0x2dd47 / 0x2dd99); Reloaded does the same.
## - Cues: each lamp calls 0x5257c once (0 for the reds, 1 for the yellows, 2 at green, the flags above), but
##   0x5257c is an empty `ret` in the EXE (86f8 and the CD's 7d21): the countdown is silent. The engine sound
##   does not look at the clock.
## - Bar: the full redraw 0x2f2a4 needs clock >= 360, the values 0x30d8c clock > 360 (the art itself is redrawn
##   once the clock passes [0x4b944] = last light clock + 10, i.e. at 370: Reloaded shows it from 360); the
##   yellow race time is drawn from clock 390 on (0x2d5e5) and shows clock - 300 (0x2d3ac): 0:01.5 when it
##   appears. Lap times on circuits are clock - 300 as well (0x505c4, 0x517cf).
## - Opponents (not in Reloaded) wait until clock 310 (0x7d0a7).
## - Start camera: the race setup (0x5bb47) puts the player's camera in mode 8 unless [0x63e14] holds a mode
##   1 ... 13 (not traced; Reloaded: always). Mode 8 (table 0xe80f0 + 8 × 0x58): type 4, offset (game x right)
##   (-0.4, 0.9, 0) = the cockpit eye (the table's 0.9, not the car's PBS 0x36c), start offset (0, 9, -38) m
##   (+0x48, flag +0x54), easing shift 5, then mode 0 (cockpit). Per update (0x136b0): offset += (target -
##   offset) >> 5 (0x13630), heading += (road heading - heading) >> 5 with the road heading from node seg - 12 to
##   seg + 12, blended by the progress in the segment (0x13968 ... 0x13a45); position = car + offset turned by
##   the heading only (0x13544); pitch towards a point 20 m (+0x14) ahead of the car along that road direction
##   (0x13a67 ... 0x13af4). The move ends when offset z >= -3.5 m (+0x44): offset := target, mode 0
##   (0x13cfe ... 0x13d4c); with the easing that takes about 75 updates.
##   APPROX: updates per physics tick (the game's update rate is not traced, see main.gd GAME_CAM_RATE), no roll,
##   no slope term or wall clamp, truncation of the >> 5 steps ignored, ends in the view selected in Reloaded.
class_name RaceStart
extends RefCounted

const CLOCK_PER_TICK := 2          # 0x63551: + 2 per race tick
const CLOCK_HZ := 60
const GO := 300                    # 0x4872b: shift keys from here; 0x2dd5b: green lights
const LAMP_STEP := 60              # 0x2dc33: lamp i lit from clock 60 i
const BAR := 360                   # 0x3114a / 0x2f2b7: lights below, the bar from here
const CLOCK_DIGITS := 390          # 0x2d5e5: the yellow race time is drawn from here
const LAMPS := 5
const RED_LAMPS := 3               # lamps 0 ... 2 red, 3 ... 4 yellow
const LAMP_X_STEP := 130.0         # 0x2dd45 (640x480 branch)
const LAMP_Y := 1.0                # 0x2dc13: [0x4c308] != 0 -> 1
## Start camera, mode 8 (Reloaded axes: x left, y up, z forward)
const INTRO_START := Vector3(0.0, 9.0, -38.0)        # +0x48
const INTRO_TARGET := Vector3(0.4, 0.9, 0.0)         # +0x04: game (-0.4, 0.9, 0)
const INTRO_SHIFT := 5                               # +0x2c
const INTRO_END_Z := -3.5                            # +0x44
const INTRO_LOOK := 20.0                             # +0x14
const INTRO_ROAD_SPAN := 12                          # 0x13968: nodes seg - 12 ... seg + 12
const INTRO_FOV_MODE := 2                            # main.gd GAME_CAMS row with the same view object (fov 96)

var enabled := false               # race simulation (Reloaded option)
var clock := 0                     # [0x65c94]
var intro := false                 # start camera (mode 8) running
var intro_off := INTRO_START       # camera +0x6c
var intro_heading := 0.0           # camera +0x78
var _prev_off := INTRO_START
var _prev_heading := 0.0

## The race init: clock 0, and with the race simulation on the start camera from its start offset.
func reset(car: CarModel) -> void:
	clock = 0
	intro = enabled and car.track != null
	intro_off = INTRO_START; _prev_off = intro_off
	intro_heading = car.heading
	if car.track != null: intro_heading = car.track.heading[car.track.node(car.segment)]   # 0x13514
	_prev_heading = intro_heading

## The countdown is running: the shift keys are ignored.
func counting() -> bool:
	return enabled and clock < GO

## Shift key for the car's input of this tick (0x48714): during the countdown only the key state +0x3d5
## follows the key, so the car sees no new press.
func gate_shift(car: CarModel, shift: int) -> int:
	if counting(): car.shift_key_prev = shift
	return shift

## After every race tick (0x63551), and the start camera's update.
func advance(car: CarModel) -> void:
	clock += CLOCK_PER_TICK
	if intro: _intro_update(car)

## Start light i (0 ... 4): its shape name in MASKHI.FSH at the current clock.
func lamp(i: int) -> String:
	if clock >= GO: return "sgrn"
	@warning_ignore("integer_division")
	var lit := i <= clock / LAMP_STEP
	if i < RED_LAMPS: return "srdl" if lit else "srdd"
	return "syll" if lit else "syld"

## The HUD shows the start lights instead of the bar.
func lights_shown() -> bool:
	return enabled and clock < BAR

## Race time in seconds as the bar shows it (0x2d3ac): clock - 300, 0 before.
func race_time() -> float:
	return maxf(float(clock - GO), 0.0) / CLOCK_HZ

## Countdown seconds left until the green light (debug text).
func to_go() -> float:
	return maxf(float(GO - clock), 0.0) / CLOCK_HZ

func end_intro() -> void:
	intro = false

func _intro_update(car: CarModel) -> void:
	_prev_off = intro_off; _prev_heading = intro_heading
	var k := 1.0 / float(1 << INTRO_SHIFT)
	intro_off += (INTRO_TARGET - intro_off) * k
	intro_heading += wrapf(_road_heading(car) - intro_heading, -PI, PI) * k
	if intro_off.z >= INTRO_END_Z:
		intro = false; intro_off = INTRO_TARGET

## Road direction around the car (0x13968 ... 0x13a45): node seg - 12 to seg + 12, blended with the next
## segment's by the progress in the segment.
func _road_heading(car: CarModel) -> float:
	var r := car.track
	if r == null: return car.heading
	var s := car.segment
	var a := r.pos[r.node(s + INTRO_ROAD_SPAN)] - r.pos[r.node(s - INTRO_ROAD_SPAN)]
	var b := r.pos[r.node(s + 1 + INTRO_ROAD_SPAN)] - r.pos[r.node(s + 1 - INTRO_ROAD_SPAN)]
	var n0 := r.node(s); var n1 := r.node(s + 1)
	var len := maxf(Vector2(r.pos[n1].x - r.pos[n0].x, r.pos[n1].z - r.pos[n0].z).length(), 0.01)
	var f := clampf(r.along(s, car.pos) / len, 0.0, 1.0)
	var d := a.lerp(b, f)
	if Vector2(d.x, d.z).length_squared() < 1e-6: return r.heading[n0]
	return atan2(d.x, d.z)

## Camera transform of the start camera for the drawn car at `origin` (body position), interpolated between
## the last two ticks like the car (`t` = car._acc × TICK).
func intro_transform(car: CarModel, origin: Vector3, t: float) -> Transform3D:
	var off := _prev_off.lerp(intro_off, clampf(t, 0.0, 1.0))
	var h := lerp_angle(_prev_heading, intro_heading, clampf(t, 0.0, 1.0))
	var p := origin + Basis(Vector3.UP, h) * off
	var rh := _road_heading(car)
	var look := origin + Vector3(sin(rh), 0.0, cos(rh)) * INTRO_LOOK
	var dist := maxf(Vector2(look.x - p.x, look.z - p.z).length(), 0.01)
	var pitch := atan2(look.y - p.y, dist)
	var dir := Vector3(sin(h) * cos(pitch), sin(pitch), cos(h) * cos(pitch))
	return Transform3D(Basis.looking_at(dir, Vector3.UP), p)
