## Road traffic (Reloaded's own, not a port of the game's traffic AI; docs/TRAFFIC.md). Open roads only (AL, CL, CY: the
## game's [0x4da12] <= 2), never on the circuits.
##
## A window of road around every racer's car (WINDOW_BEHIND ... WINDOW_AHEAD; overlapping windows are one) holds the
## traffic of both directions, so a leader far ahead meets traffic as well. Cars enter at the windows' open ends (where
## the stream of a direction flows in relative to the moving window; an end inside another racer's window is closed) with
## random gaps
## (density = cars per km, per direction its own: the player's and the oncoming): a share BUNCH_SHARE "bunched" at a short
## time gap behind the car before (its lane, its speed), the rest free (MIN_HEADWAY + exponential; _gap),
## and leave once outside every window; both only where the player cannot see the place (beyond VIEW_DIST, or the line of
## sight from the driver's eye, the chase camera and the drawn camera blocked: TrackRoad.sight_clear). A race start fills
## the start area as well (not the grid, not the oncoming road the grid's cars need, _fill); a racer that joins or is put
## back elsewhere gets its window filled where no window was (out of the player's view, clear of every racer's nose).
## Cars outside the player's window are not drawn.
## Lanes from the road data (node +4: lanes left / right of the node line), each side's lane width = whole metres of its
## verge / its lanes (the game's rule of table 0x7d15c, applied per side). Right-hand traffic: the player's direction
## (higher nodes) in the lanes right of the node line, oncoming in the left ones; where a node has no left lanes (the CY
## freeways) the road is one-way: every lane carries the player's direction, no oncoming traffic, no passes on an oncoming
## lane (owner, 2026-12-13).
##
## A traffic car drives kinematically along its lane (no CarModel physics): speed by IDM (smooth acceleration and
## braking, time headway, stops for what stands in its lane), desired speed = its factor (1 +- SPEED_SPREAD) x the local
## limit (`limit`, per node: the track's posted limit (CRUISE_MPH), lower in bends for a comfortable LAT_COMFORT;
## rebuild_limits after a change), lane changes by MOBIL (incentive above LC_THRESH, the new follower never
## braking harder than B_SAFE, keep right), passes on the oncoming lane when the sight and the oncoming gap allow
## (aborted when it gets tight), goes round standing cars and wrecks, and reacts to the player (his horn / flash from
## behind: it makes room; driving at it in its lane: it honks, some flash). A contact (car_collision.gd) moves it by its
## impulse; a light hit (impulse >= HIT_J) shakes it: hazard lights, it slows and steers back into its lane; a
## crash-level hit (or one that pushes it off the road or spins it) makes it a wreck: its crash body (crash_body.gd)
## moves it until it rests, then it stands with its hazard lights.
##
## Per tick: main.gd (and the checks) call tick() after the racers' ticks, then the collisions with collide_cars() in
## the list, then after_collisions() with the events. Racers see traffic in their racecraft as hard cars
## (AiTactics.Kind.TRAFFIC, ai_view). With both densities 0 nothing of this runs.
class_name Traffic
extends Node3D

# --- window and spawning ---
const DENSITY_OWN_DEFAULT := 3.0   # cars per km in the player's direction (race setup, panel, --traffic-own=; 0 = none)
const DENSITY_ONC_DEFAULT := 1.5   # cars per km oncoming (--traffic-oncoming=); both 0 = off. 2:1 for the player's
                                   # direction: a car coming at him is met at the sum of the speeds, one of his direction
                                   # only at the difference, so equal densities feel like mostly oncoming traffic
const DENSITY_MAX := 20.0
const WINDOW_AHEAD := 1600.0       # m of road ahead of every racer that holds traffic (each racer its own window) ...
const WINDOW_BEHIND := 1100.0      # ... and behind it
const JUMP := 300.0                # m: a racer moving more than this in a tick was put back elsewhere (its window filled)
const CLEAR_AHEAD := 250.0         # m: a window fill (not the race start's) puts no car this far ahead of a racer ...
const CLEAR_BEHIND := 60.0         # ... nor this far behind it (any lane)
const VIEW_DIST := 1000.0          # m: closer than this, a place the player has a line of sight to is "in view"
const MIN_HEADWAY := 40.0          # m: least gap (centre to centre) of a free car of the stream (the exponential's floor)
# mixed headways (Cowan M3 style, _gap): BUNCH_SHARE of the cars come bunched behind the car before them in the stream at
# a time gap uniform in BUNCH_T_MIN ... BUNCH_T_MAX s (bumper to bumper, at the local limit; at least SPAWN_CLEAR), in its
# lane at its speed; the rest free with the exponential gap whose mean keeps the density exact. On a dense road (the
# bunched spacing not much shorter than the mean) the share is lowered so that the free gaps stay positive.
const BUNCH_SHARE := 0.4
const BUNCH_T_MIN := 1.2
const BUNCH_T_MAX := 2.5
const FILL_LEAD := 3000.0          # m: a window fill starts the stream this far before the window (_fill)
const CAR_LEN := 4.6               # m: a car's length in the bunched spacing (centre to centre = this + the gap)
const SPAWN_CLEAR := 30.0          # m clear (bumper to bumper) to any car in the lane where a car spawns
const END_MARGIN := 60.0           # m: cars leave at this distance from the ends of the road data
const START_AHEAD := 40.0          # m: a race start fills the player's direction from this far ahead of the front row on
const START_ONC_T := 10.0          # s: ... and the oncoming lanes from where a car needs this long to the front row (the
                                   # 5 s countdown + 5 s for the field to get going: nothing comes at the grid's cars)
const GRID_NODES := [18, 32]       # the grid's nodes (TrackRoad.grid_node: 8 racers 32 - 2 x slot, a duel 20 ... 32)
const EDGE_SLIP := 50.0            # m: a late spawn at a window end moves at most this far inwards (keeps the gaps)
# the eyes "in view" is tested from (besides main.gd's drawn camera, cam_eye): (m up, m back) of the driver's eye and the
# two chase cameras (main.gd GAME_CAMS modes 2 and 3: 1.7 / 4.0, 2.8 / 6.2; a little higher here): from behind and
# above, a chase camera sees into a dip beyond a crest the driver cannot
const EYES := [Vector2(1.1, 0.0), Vector2(1.9, 4.0), Vector2(3.0, 6.2)]
# --- speeds ---
const SPEED_SPREAD := 0.15         # desired speed = limit x a random factor in [1 - this, 1 + this] (the spread makes overtakes)
const LAT_COMFORT := 2.5           # m/s^2: the lateral acceleration of the limit in bends (comfortable, not racing grip)
const MPH := 0.44704               # speed units (m/s on the speedometer) per mph
const CRUISE_MPH := {"AL": 50.0, "CL": 50.0, "CY": 65.0}   # the posted limit per track family: its speed-limit signs, one value
                                   # per track (German signs 80 / 100 km/h)
const CRUISE_DEFAULT := 50.0 * MPH # speed units: the limit on any other track
const LIMIT_MIN := 8.0             # speed units: least limit (hairpins)
const ANT_DECEL := 1.2             # m/s^2: braking towards a lower limit ahead (anticipation)
# --- car following (IDM) ---
const IDM_A := 1.4                 # m/s^2 acceleration
const IDM_B := 2.0                 # m/s^2 comfortable braking
const IDM_T := 1.3                 # s time headway
const IDM_S0 := 2.5                # m standing gap
const B_MAX := 9.0                 # m/s^2: the hardest braking (emergency)
const S0_STATIC := 7.0             # m: standing gap in front of a car it will go round (room to pull out)
const GO_S0 := 0.5                 # m / s: gap and headway to that car while it steers round it
const GO_T := 0.4
const LAT_MARGIN := 0.3            # m between the sides for a car to count as being in its way
const LOOK := 250.0                # m ahead a car looks for its leader
# --- lateral motion ---
const LAT_V := 1.6                 # m/s: fastest lateral move (a lane change of 5 m in about 4 s)
const LAT_ACC := 1.0               # m/s^2: lateral acceleration of a move
const STEER_TAN := 0.6             # lateral speed at most this x the forward speed (no sideways move while standing)
const SIGNAL_T := 1.2              # s the indicator shows before a lane change starts (0.6 s before a pass)
# --- lane changes (MOBIL) ---
const DECIDE_T := 0.5              # s between a car's decisions (lanes, passes)
const POLITE := 0.2                # politeness: share of the followers' gain / loss counted
const LC_THRESH := 0.25            # m/s^2 of advantage a lane change needs
const KEEP_RIGHT := 0.25           # m/s^2 bias towards the right lane (keep right except to pass)
const B_SAFE := 3.5                # m/s^2: a lane change never makes the new follower brake harder (racers: kinematic)
const LANE_END_D := 300.0          # m: a lane ending within this is left (mandatory) and not changed into
# --- passing on the oncoming lane ---
const PASS_DV := 9.0               # m/s: pass speed above the passed car's (world) ...
const PASS_OVER := 1.25            # ... at most this x the local limit
const PASS_MIN_DV := 2.0           # m/s: it passes only a car this much slower than it wants to go
const PASS_GAP := 70.0             # m: only a leader closer than this (bumper) is passed
const RETURN_GAP := 6.0            # m behind the passed car's front it returns (+ 0.2 s at its speed)
const PASS_SAFE := 40.0            # m spare to an oncoming car when the pass is done (and to the end of the sight)
const BLIND_TURN := 0.9            # rad: the road turning more than this within the pass is taken as a blind bend
const GO_V := 9.0                  # m/s (world): speed going round a standing car
const BLOCK_T := 2.0               # s: a racer standing this long counts as a blocker (gone round)
# --- reactions, horn and lights ---
const SIGNAL_RANGE := 150.0        # m: the player's horn / flash from behind reaches the car ahead of him in his lane
const YIELD_T := 8.0               # s it keeps making room after that
const YIELD_SLOW := 0.85           # x its desired speed while it makes room on a road without a lane to its right
const YIELD_SHIFT := 1.0           # m it moves towards the right edge of its lane then (at most the room there)
const EVADE_TTC := 4.0             # s: a car coming at it in its lane closer than this: it moves right (EVADE_SHIFT)
const EVADE_SHIFT := 1.5
const FLASH_RANGE := 150.0         # m: oncoming traffic flashes at the player driving at it in its lane ...
const FLASH_SHARE := 1.0 / 3.0     # ... this share of the cars (by their spawn number), once (FLASH_T) per encounter;
const FLASH_T := 2.0               # s
const FLASH_END := 50.0            # m beyond FLASH_RANGE the player must be for the encounter to be over (or behind it)
const HONK_RANGE := 120.0          # ... and honks when he is this close
const HONK_LEN := 0.7              # s of a honk
const HONK_COOL := 4.0             # s before the same car honks again
const HONK_WAIT := 1.5             # s standing behind a standing racer before it honks
const TAILGATE_GAP := 0.5          # s: the player closer behind than this (time gap) ...
const TAILGATE_T := 2.0            # ... for this long: it honks
const NEAR_MISS := 0.5             # m: a racer passing closer than this at NEAR_MISS_DV or more: it honks
const NEAR_MISS_DV := 10.0
const CUT_DECEL := 3.0             # m/s^2: a racer cutting in that makes it brake this hard: it honks
const STAND_V := 0.5               # m/s: standing
# --- hits (after_collisions): every contact moves a driving traffic car by its impulse (speed, lateral slide, heading);
# a crash-level one (car_collision.gd's crash, CarCollision.CRASH_IMPULSE) makes it a wreck, a lighter one from HIT_J on
# shakes it. A shaken car becomes a wreck after all when it is pushed off the road (its centre past the road's edge), spun
# (heading off by more than SHAKE_YAW_MAX) or hit again and again (its impulses since the first hit add up to the crash
# level) ---
const HIT_J := 0.4                 # impulse from which a contact shakes a traffic car (below: only the impulse's motion)
const SHAKE_T := 4.0               # s after its last hit: hazard lights, slowing to SHAKE_SLOW x its desired speed ...
const SHAKE_SLOW := 0.6
const SHAKE_DECEL := 2.5           # ... braking at this (m/s^2; moderate: below B_SAFE); no lane change, no pass meanwhile
const SHAKE_GRIP := 7.0            # m/s^2: the lateral speed a hit gives it fades at this (its tyres sliding: the push)
const SHAKE_YAW_W := 3.0           # 1/s: a hit's heading disturbance springs back (the driver correcting; critically damped)
const SHAKE_YAW_MAX := 0.6         # rad: a heading disturbance beyond this spins it: a wreck
# --- wrecks ---
const WRECK_REST_T := 0.5          # s: a wreck slower than STAND_V on the road and turning less than WRECK_REST_W
const WRECK_REST_W := 0.3          # rad/s for this long is at rest (frozen, its velocity exactly 0) until a hit moves it
const WRECK_LIFE := 60.0           # s: a wreck is removed after this, and only out of view (or when it leaves the window)
# --- CPU ---
const FAR_DIST := 400.0            # m from every racer: such cars look at their leader every FAR_EVERY ticks
const FAR_EVERY := 3
const HORN_VOICES := 4             # honks played at once (the nearest)

## Traffic models (cars/model/<NAME>): the game's 12 (toolkit docs/EXE.md "Car slots": 7 of 12 per race); not the
## police car COPMUST, not the bonus car TRAFFC / WARRIOR (WARIOR).
const MODELS := ["AXXESS", "BMW", "CRX", "JEEP", "JETTA", "LEMANS", "PICKUP", "PROBE", "RODEO", "SUNBIRD", "VANDURA", "WAGON"]
## The horn as the game plays a traffic honk (0x80a60 / 0x80974, toolkit docs/EXE.md "Horn player"): slot 63 of the
## race's collision bank (SoundLogic.COLL_BANK, COLLSWMT on TR7; a 0.18 s sample with a loop, held for the honk), at
## the pitch of the model's .PDN horn kind (+0x1c8) from table 0x7faa8 (64 = unity, range 12), linear from full
## volume at the listener to 0 at HORN_RANGE (127 x (32 m - d) / 32 m); Doppler is Godot's, like the opponents'.
const HORN_SLOT := 63
const HORN_RANGE := 32.0           # m
const HORN_PITCH := [64, 64, 100, 90, 80, 70, 60, 50, 45, 40]   # by horn kind
const HORN_KIND := {"AXXESS": 6, "BMW": 3, "CRX": 2, "JEEP": 6, "JETTA": 3, "LEMANS": 6, "PICKUP": 5, "PROBE": 5,
	"RODEO": 8, "SUNBIRD": 4, "VANDURA": 8, "WAGON": 4}   # model -> its .PDN horn kind
## Mass and inertia of each model's crash body, 16.16 raw as the game reads them from SIMDATA/CARFAMS/<NAME>.PDN
## (Huffman packed; +0x10 mass, +0x0c inertia, toolkit docs/EXE.md), in the units crash_body.gd setup() takes. The
## PDN's half extents are 0 for every traffic model: the box stays the 3D model's.
const PDN_BODY := {   # model -> [mass, inertia] x 65536
	"AXXESS": [56216, 102635], "BMW": [65536, 91750], "CRX": [32768, 102635], "JEEP": [65536, 91750],
	"JETTA": [65536, 91750], "LEMANS": [98304, 102635], "PICKUP": [65536, 102635], "PROBE": [78643, 91750],
	"RODEO": [73872, 91750], "SUNBIRD": [65536, 111411], "VANDURA": [73872, 91750], "WAGON": [52428, 102635]}
## --- engine sound (Reloaded's own, docs/TRAFFIC.md "Engine sound"; every value here is tuned by ear) ---
## The engine loop of an opponent bank O<car>MB (slot 67, 12 semitones range; 69 is the same sample) on one 3D voice per
## car, only for the ENGINE_VOICES nearest driving cars within ENGINE_RANGE of the listener (wrecks are silent). Pitch
## from a virtual gearbox (traffic has no drivetrain): rpm = speed x the gear's ENGINE_GEARS value (rpm per m/s), at
## least ENGINE_IDLE_RPM; up a gear above ENGINE_UP_RPM, down below ENGINE_DOWN_RPM; the voice's rate is
## ENGINE_RATE_IDLE at idle and ENGINE_RATE_UP at ENGINE_UP_RPM (linear in rpm), x the model group's ENGINE_PITCH_*.
## Level: the opponents' distance law (CarSound.opponent_db, view_db, field_db) at ENGINE_DB, plus the rpm and load terms.
const ENGINE_SLOT := 67
const ENGINE_BANK_VIPER := "OVIPMB"   # the Viper's engine: the pickup and the green camper van ...
const ENGINE_VIPER_MODELS := ["PICKUP", "VANDURA"]
const ENGINE_BANK_VETTE := "OZR1MB"   # ... every other model the Corvette's (smoother)
const ENGINE_PITCH_VIPER := 0.8       # rate factor of the Viper-bank vehicles (lower: a big, slow engine)
const ENGINE_PITCH_VETTE := 1.0       # rate factor of the Corvette-bank vehicles
const ENGINE_VOICES := 4              # engine voices at once (the nearest cars); the horns have their own HORN_VOICES
const ENGINE_RANGE := 60.0            # m from the listener: farther cars have no engine voice ...
const ENGINE_FADE := 15.0             # ... and the last this many metres of the range fade it out (no audible cut)
const ENGINE_KEEP := 8.0              # m: a car with a voice keeps it until another one is this much nearer (no swapping)
const ENGINE_DB := -6.0               # dB against an opponent's engine voice at the same distance (quieter than racers)
const ENGINE_IDLE_DB := -6.0          # dB at idle against ENGINE_UP_RPM (linear in rpm in between)
const ENGINE_COAST_DB := -5.0         # dB off the throttle (braking) against accelerating; cruising half of it
const ENGINE_LOAD_ACC := 1.0          # m/s^2 of acceleration that counts as full throttle (as much braking: closed)
const ENGINE_LOAD_RATE := 3.0         # 1/s: how fast the load follows (0 ... 1)
const ENGINE_GEARS := [330.0, 200.0, 140.0, 105.0, 85.0]   # rpm per m/s in gears 1 ... 5
const ENGINE_IDLE_RPM := 800.0
const ENGINE_UP_RPM := 3200.0         # shifts up above this (not in the top gear) ...
const ENGINE_DOWN_RPM := 1400.0       # ... and down below this (not in first)
const ENGINE_MAX_RPM := 4500.0        # the top gear's rpm stops rising here
const ENGINE_RPM_RATE := 6000.0       # rpm/s: how fast the rpm follows (a shift takes about 0.2 s)
const ENGINE_RATE_IDLE := 0.6         # the sample's rate at idle ...
const ENGINE_RATE_UP := 1.25          # ... and at ENGINE_UP_RPM (before the ENGINE_PITCH_* factor)
const ENGINE_Y := 0.6                 # m: the voice above the car's base
const POS := CarModel.POS_SCALE

var road: TrackRoad = null
var density_own := DENSITY_OWN_DEFAULT   # cars per km and direction: the player's (towards higher nodes) ...
var density_onc := DENSITY_ONC_DEFAULT   # ... and the oncoming one
## Both directions' density at once (--traffic=<n>); reads their mean.
var density: float:
	get: return 0.5 * (density_own + density_onc)
	set(v): density_own = v; density_onc = v
var cam_eye := Vector3(NAN, NAN, NAN)    # main.gd per frame: the drawn camera's place (one more eye of "in view"; NAN: none)
var scripted := false              # checks: active without spawning (cars placed by spawn_at)
var draw := true                   # models and horns (false in the headless checks)
var rng := RandomNumberGenerator.new()
var seed_ := 0x7af1c               # --trafficseed=; the race's seed (reset_window: rng = seed_ ^ the track's hash)
var random_seed := false           # main.gd's windowed game without --trafficseed: every race start a new seed_ (reset_window)
var has_onc := false               # the road has oncoming lanes somewhere (not on the one-way CY freeways)
var cars: Array = []               # TrafficCar, active
var limit := PackedFloat32Array()  # per node: speed limit (speed units, as the speedometer); rebuild_limits after a change
var cruise := CRUISE_DEFAULT       # this track's posted limit (speed units)
var focus: CarModel = null         # the player's car: the window's centre and the eye of "in view"
# road tables
var cs := PackedFloat64Array()     # m along the node line at node n
var slen := PackedFloat32Array()   # m from node n to n + 1
var kr := PackedFloat32Array()     # curvature of the node line (1/m, + = left)
var nl := PackedInt32Array()       # lanes at node n
var ll := PackedInt32Array()       # lanes left of the node line
var lo := PackedInt32Array()       # oncoming lanes (index < lo; 0 where the node has no left lanes: one-way)
var lw := PackedFloat32Array()     # lane width right of the node line (whole metres of verge_r / lanes_r) ...
var lwl := PackedFloat32Array()    # ... and left of it (verge_l / lanes_l): each side's lanes fill that side's verge
var ant_f := PackedFloat32Array()  # anticipated limit (world m/s) for the player's direction / oncoming
var ant_b := PackedFloat32Array()
var run_f: Array = []              # per lane j: m from node n ahead while j is a lane of the player's direction
var run_b: Array = []              # ... behind while j is an oncoming lane
var x_min := 0.0                   # cars live between these (the road's ends less END_MARGIN)
var x_max := 0.0
# per tick
var objs: Array = []               # TrafficCar: the traffic and the racers' proxies, sorted by x
var proxies := {}                  # CarModel -> TrafficCar (racers)
var me: TrafficCar = null          # the focus car's proxy
var _pool: Array = []              # TrafficCar, free
var _racers: Array = []            # TrafficCar: the racers' proxies in the order of the racers (the windows' owners)
var _edge_init: Array = []         # reset_window's stream gaps for the focus car's window ends (per direction and end)
var _serial := 0                   # TrafficCar.serial of the next spawn
var _ticks := 0
var player_horn := false           # main.gd per frame: the player's horn held / flash pressed (one tick)
var player_flash := false
# statistics (checks, the F3 text)
var stats := {}
var usec := 0.0                    # mean time of tick() (us, smoothed)
var usec_max := 0
# drawing
var _templates := {}               # model -> CarMesh (not in the tree; its `high` duplicated per car)
var _free_nodes := {}              # model -> Array of Node3D
var lights := TrafficLights.new()  # the cars' lamps (traffic_lights.gd; main.gd _car_lights steps it)
var _horn_slots := {}              # slot -> {stream, meta} of the collision bank _horn_bank
var _horn_bank := ""
var _voices: Array = []            # AudioStreamPlayer3D
var _voice_car: Array = []         # TrafficCar per voice
var eng_car: Array = []            # TrafficCar (or null) per engine voice (engine_pick; headless too)
var _eng_players: Array = []       # AudioStreamPlayer3D per engine voice (not headless)
var _eng_slots := {}               # bank -> {stream, meta} of its ENGINE_SLOT (empty: the export is missing)
var _eng_loaded := false
var _pick_c: Array = []            # engine_pick's nearest cars (fixed size, no allocation per frame) ...
var _pick_d := PackedFloat32Array()   # ... and their scores (m)
var _held := false                 # the game's pause (set_paused): no voice starts

func _init() -> void:
	reset_stats()
	lights.name = "lights"; add_child(lights)
	eng_car.resize(ENGINE_VOICES); _pick_c.resize(ENGINE_VOICES); _pick_d.resize(ENGINE_VOICES)

func reset_stats() -> void:
	stats = {spawns = 0, despawns = 0, spawn_in_view = 0, despawn_in_view = 0, end_removed = 0, end_in_view = 0,
		start_fill = 0, cover_fill = 0, covers = 0, windows_max = 0, lane_changes = 0, overtakes = 0, passes = 0, passes_11 = 0, aborts = 0, go_arounds = 0, horns = 0,
		flashes = 0, yields = 0, stops = 0, wrecks = 0, wrecks_removed = 0, shaken = 0, wrecks_off = 0, wrecks_spun = 0, wrecks_pushed = 0, max_cars = 0,
		pass_tries = 0, pass_no_lane = 0, pass_no_gap = 0, pass_no_sight = 0}

var active: bool:
	get: return road != null and not road.closed and (density_own > 0.0 or (density_onc > 0.0 and has_onc) or scripted)

## Cars per km of direction dir's stream (0 for oncoming on a one-way road).
func _density(dir: int) -> float:
	return density_own if dir > 0 else (density_onc if has_onc else 0.0)

# --- road ---

## A new road (null: none). Builds the tables and the limits; no cars until reset_window.
func set_road(r: TrackRoad) -> void:
	clear()
	road = r
	proxies.clear(); objs.clear(); me = null
	has_onc = false
	if r == null or r.closed: return
	var n := r.count
	cs.resize(n); slen.resize(n); kr.resize(n); nl.resize(n); ll.resize(n); lo.resize(n); lw.resize(n); lwl.resize(n)
	var acc := 0.0
	for i in n:
		cs[i] = acc
		var a := r.pos[i]; var b := r.pos[mini(i + 1, n - 1)]
		var l := Vector2(b.x - a.x, b.z - a.z).length() if i < n - 1 else 6.0
		slen[i] = maxf(l, 0.1); acc += slen[i]
		kr[i] = r.heading_step(i) / slen[i] if i < n - 1 else 0.0
		var lr := r.lanes_r[i]; var lft := r.lanes_l[i]
		nl[i] = lr + lft; ll[i] = lft
		lo[i] = lft                   # no left lanes (CY): one-way, every lane the player's direction
		if lft > 0: has_onc = true
		# lane widths per side: the game derives one width from the right side (table 0x7d15c, its planner's lane bins on
		# both sides); with the left side's own verge and lanes the oncoming lane stays in its half where the right side
		# differs (a lane added on the right: the right verge 5 m for 2 lanes put the oncoming centre at -1.25 m)
		var wr := floorf(r.verge_r[i]) / lr if lr > 0 else 0.0
		var wl := floorf(r.verge_l[i]) / lft if lft > 0 else 0.0
		lw[i] = wr if lr > 0 else (wl if lft > 0 else 4.0)
		lwl[i] = wl if lft > 0 else lw[i]
	x_min = END_MARGIN; x_max = cs[n - 1] - END_MARGIN
	# lane runs: for the player's direction from node n ahead, for the oncoming behind
	run_f.clear(); run_b.clear()
	for j in 4:
		var f := PackedFloat32Array(); f.resize(n); var bk := PackedFloat32Array(); bk.resize(n)
		f[n - 1] = 1e6 if _kind(j, n - 1) == 1 else 0.0
		for i in range(n - 2, -1, -1): f[i] = (slen[i] + f[i + 1]) if _kind(j, i) == 1 else 0.0
		bk[0] = 1e6 if _kind(j, 0) == -1 else 0.0
		for i in range(1, n): bk[i] = (slen[i - 1] + bk[i - 1]) if _kind(j, i) == -1 else 0.0
		run_f.append(f); run_b.append(bk)
	# the limits: the track's posted limit, lower in bends
	var fam := r.track_name.left(2)
	cruise = CRUISE_MPH[fam] * MPH if CRUISE_MPH.has(fam) else CRUISE_DEFAULT
	limit.resize(n)
	for i in n:
		var k := 0.0
		for m in range(-2, 3): k += absf(kr[clampi(i + m, 0, n - 1)])
		k /= 5.0
		var vc := sqrt(LAT_COMFORT / k) / POS if k > 1e-6 else INF
		limit[i] = clampf(minf(cruise, vc), LIMIT_MIN, maxf(cruise, LIMIT_MIN))
	rebuild_limits()

## After `limit` changed: the anticipation arrays (each direction brakes at ANT_DECEL towards
## a lower limit ahead).
func rebuild_limits() -> void:
	var n := limit.size()
	ant_f.resize(n); ant_b.resize(n)
	ant_f[n - 1] = limit[n - 1] * POS
	for i in range(n - 2, -1, -1): ant_f[i] = minf(limit[i] * POS, sqrt(ant_f[i + 1] * ant_f[i + 1] + 2.0 * ANT_DECEL * slen[i]))
	ant_b[0] = limit[0] * POS
	for i in range(1, n): ant_b[i] = minf(limit[i] * POS, sqrt(ant_b[i - 1] * ant_b[i - 1] + 2.0 * ANT_DECEL * slen[i - 1]))

## Lane j at node n: 1 = a lane of the player's direction, -1 = oncoming, 0 = none.
func _kind(j: int, n: int) -> int:
	if j < 0 or j >= nl[n]: return 0
	return -1 if j < lo[n] else 1

## Node of x (cs[i] <= x < cs[i + 1]), searched from `i`.
func _seg_from(i: int, x: float) -> int:
	var n := cs.size()
	i = clampi(i, 0, n - 2)
	while i < n - 2 and cs[i + 1] <= x: i += 1
	while i > 0 and cs[i] > x: i -= 1
	return i

func _seg_of(x: float) -> int:
	var i := cs.bsearch(x, true) - 1
	return clampi(i, 0, cs.size() - 2)

## Lateral of lane j's centre at x (node i), between the nodes interpolated per lane.
func _lane_d(j: int, i: int, x: float) -> float:
	var u := clampf((x - cs[i]) / slen[i], 0.0, 1.0)
	var a := _centre(j, i)
	var i1 := mini(i + 1, cs.size() - 1)
	var b := _centre(j, i1) if j < nl[i1] else a
	return lerpf(a, b, u)

## Lateral of lane j's centre at node i: a lane left of the node line in the left side's width, else the right side's.
func _centre(j: int, i: int) -> float:
	return (float(j - ll[i]) + 0.5) * (lwl[i] if j < ll[i] else lw[i])

## Metres lane j stays a lane of direction `dir` from x on (in that direction).
func _run(j: int, dir: int, i: int, x: float) -> float:
	if j < 0 or j > 3: return 0.0
	if dir > 0:
		var f: PackedFloat32Array = run_f[j]
		return f[i] - (x - cs[i]) if f[i] > 0.0 else 0.0
	var b: PackedFloat32Array = run_b[j]
	var i1 := mini(i + 1, cs.size() - 1)
	return b[i1] - (cs[i1] - x) if b[i1] > 0.0 else 0.0

## The desired speed (world) of car c at its place: factor x the anticipated limit of its direction.
func _v0(c: TrafficCar) -> float:
	var i := c.seg; var u := clampf((c.x - cs[i]) / slen[i], 0.0, 1.0)
	var a := ant_f if c.dir > 0 else ant_b
	return c.factor * lerpf(a[i], a[mini(i + 1, a.size() - 1)], u)

## The limit (world m/s) at x.
func limit_w(x: float) -> float:
	var i := _seg_of(x)
	return limit[i] * POS

## World point (x, z) of road place (x, d).
func world(x: float, d: float, i := -1) -> Vector2:
	if i < 0: i = _seg_of(x)
	var u := clampf((x - cs[i]) / slen[i], 0.0, 1.0)
	var a := road.pos[i]; var b := road.pos[road.node(i + 1)]
	var h := lerp_angle(road.heading[i], road.heading[road.node(i + 1)], u)
	return Vector2(lerpf(a.x, b.x, u), lerpf(a.z, b.z, u)) + Vector2(-cos(h), sin(h)) * d

# --- cars in and out ---

## Every car removed (a new road, density 0). The racers' proxies stay (sorted in with the cars every tick).
func clear() -> void:
	for c: TrafficCar in cars.duplicate(): _remove(c, false)
	cars.clear(); objs.clear(); lights.clear()
	for p: TrafficCar in proxies.values(): objs.append(p)

## The race start / a new road / a new density: the window around the focus car filled anew (a race start: the start
## area too, only the grid and the road ahead of it that its cars need are kept free, _fill).
## `racers` (optional): the other racers' cars, whose windows are filled with it (else they are filled when a tick first
## sees them, where no window was).
func reset_window(f: CarModel, race_start := true, racers: Array = []) -> void:
	clear()
	focus = f
	if race_start and random_seed: seed_ = randi()   # the game: every race its own traffic (logged, --trafficseed=)
	rng.seed = seed_ ^ (road.track_name.hash() if road != null else 0)
	_edge_init.clear()
	for di in 2:
		for e in 2:
			var dir := 1 if di == 0 else -1
			_edge_init.append(_gap(dir, cs[0] if road != null and not road.closed else 0.0))
	if active and draw:
		for m: String in MODELS: _template(m)        # built now (about 15 ms each with the wheels), not at a model's first car
	if not active or scripted or f == null: return
	var all: Array = [f]
	for rc: CarModel in racers:
		if rc != f: all.append(rc)
	_update_racers(all)
	for p: TrafficCar in _racers:
		_edges_new(p)
		p.fresh = false; p.last_x = p.x
	var spans := _spans(_racers)
	_fill(race_start, false, spans, _racers)
	stats.windows_max = maxi(stats.windows_max, spans.size())

## The focus car jumped (left the road and was put back): the hidden cars outside every window go, its window is filled
## where the player cannot see (and no other window was).
func focus_jumped(update := true) -> void:
	if not active or scripted or focus == null: return
	if update:
		var rs: Array = [focus]
		for p: TrafficCar in _racers:
			if p.shell != focus: rs.append(p.shell)
		_update_racers(rs)
	if me != null: _cover([me])

## The stream state of a racer's window ends: reset_window's gaps for the focus car, else new ones.
func _edges_new(p: TrafficCar) -> void:
	for di in 2:
		for e in 2:
			var g: Vector2 = _edge_init[di * 2 + e] if p == me and _edge_init.size() == 4 else _gap(1 if di == 0 else -1, p.x)
			p.edge_acc[di][e] = 0.0; p.edge_gap[di][e] = g.x; p.edge_bunch[di][e] = g.y > 0.0; p.edge_ref[di][e] = null
			p.edge_ser[di][e] = -1
	if p == me: _edge_init.clear()

## Racers that joined or were put back elsewhere (`list`): the hidden cars outside every window go, then each one's window
## is filled where no other racer's window was (out of the player's view, clear of every racer's nose).
func _cover(list: Array) -> void:
	for c: TrafficCar in cars.duplicate():
		if not _in_windows(c.x) and not _in_view(c.x, c.d): _remove(c, true)
	var others: Array = []
	for p: TrafficCar in _racers:
		if not list.has(p): others.append(p)
	var covered := _spans(others)
	var spans: Array = []
	for p: TrafficCar in list:
		var lo := maxf(p.x - WINDOW_BEHIND, x_min); var hi := minf(p.x + WINDOW_AHEAD, x_max)
		for s: Vector2 in _minus(Vector2(lo, hi), covered): spans.append(s)
		covered = _merge(covered + [Vector2(lo, hi)])
	stats.covers += 1
	_fill(false, true, _merge(spans), list)

## The windows of `list` (racers' proxies) on the road, merged where they overlap: sorted Vector2(lo, hi).
func _spans(list: Array) -> Array:
	var out: Array = []
	for p: TrafficCar in list:
		var lo := maxf(p.x - WINDOW_BEHIND, x_min); var hi := minf(p.x + WINDOW_AHEAD, x_max)
		if hi > lo: out.append(Vector2(lo, hi))
	return _merge(out)

static func _merge(a: Array) -> Array:
	a = a.duplicate()
	a.sort_custom(func(p: Vector2, q: Vector2) -> bool: return p.x < q.x)
	var out: Array = []
	for s: Vector2 in a:
		if not out.is_empty() and s.x <= (out[-1] as Vector2).y: out[-1] = Vector2((out[-1] as Vector2).x, maxf((out[-1] as Vector2).y, s.y))
		else: out.append(s)
	return out

## Span s less the sorted, merged spans `cut`.
static func _minus(s: Vector2, cut: Array) -> Array:
	var out: Array = []
	var x := s.x
	for c: Vector2 in cut:
		if c.y <= x or c.x >= s.y: continue
		if c.x > x: out.append(Vector2(x, c.x))
		x = maxf(x, c.y)
	if x < s.y: out.append(Vector2(x, s.y))
	return out

## Is x inside a racer's window?
func _in_windows(x: float) -> bool:
	for p: TrafficCar in _racers:
		if x >= p.x - WINDOW_BEHIND and x <= p.x + WINDOW_AHEAD: return true
	return false

## Is x too close in front of (or behind) a racer for a window fill (CLEAR_AHEAD / CLEAR_BEHIND, in its direction of travel)?
func _near_racer(x: float) -> bool:
	for p: TrafficCar in _racers:
		var a := (x - p.x) * float(p.dir)
		if a > -CLEAR_BEHIND and a < CLEAR_AHEAD: return true
	return false

## A random gap (centre to centre, m) of direction dir's stream at x: (gap, 1 = bunched / 0 = free). Mixed headways
## (Cowan M3 style): with probability `share` bunched, CAR_LEN + max(t x v, SPAWN_CLEAR) with t uniform in BUNCH_T_MIN ...
## BUNCH_T_MAX and v the local limit; else free, MIN_HEADWAY + exponential with the mean m_f that makes the mean gap
## 1000 / density: share x E[bunched] + (1 - share) x (MIN_HEADWAY + m_f) = 1000 / density.
func _gap(dir: int, x: float) -> Vector2:
	var mean := 1000.0 / maxf(density_own if dir > 0 else density_onc, 0.01)
	var v := limit_w(x) if limit.size() > 0 else CRUISE_DEFAULT * POS
	# E[max(t v, C)] for t uniform in [a, b]
	var a := BUNCH_T_MIN; var b := BUNCH_T_MAX; var tc := SPAWN_CLEAR / v
	var eb := 0.5 * v * (a + b)
	if tc >= b: eb = SPAWN_CLEAR
	elif tc > a: eb = (SPAWN_CLEAR * (tc - a) + 0.5 * v * (b * b - tc * tc)) / (b - a)
	eb += CAR_LEN
	var share := BUNCH_SHARE
	if eb > MIN_HEADWAY: share = clampf(0.9 * (mean - MIN_HEADWAY) / (eb - MIN_HEADWAY), 0.0, BUNCH_SHARE)
	if share > 0.0 and rng.randf() < share:
		return Vector2(CAR_LEN + maxf(rng.randf_range(a, b) * v, SPAWN_CLEAR), 1.0)
	var mf := (mean - share * eb) / (1.0 - share) - MIN_HEADWAY
	return Vector2(MIN_HEADWAY + (-log(1.0 - rng.randf() * 0.999)) * maxf(mf, 1.0), 0.0)

## A car of the stream at x next to `ref` (the car before it in the stream, null: none): bunched = in ref's lane (if that
## is a lane of its direction here, not ending) at ref's speed, its own desired speed from the usual spread (a faster one
## wants to pass, a slower one opens the gap); else a random lane at its desired speed.
func _spawn_stream(x: float, dir: int, ref: TrafficCar, bunched: bool, fill: bool) -> TrafficCar:
	var lane := -1; var v := -1.0
	var mdl: String = MODELS[rng.randi_range(0, MODELS.size() - 1)]
	if bunched and ref != null and cars.has(ref) and ref.state == TrafficCar.State.DRIVE and ref.dir == dir:
		# at least SPAWN_CLEAR bumper to bumper for these two models (a long van behind a pickup)
		var need := ref.hl + CarMesh.box_size(mdl).z * 0.5 + SPAWN_CLEAR + 0.2
		if absf(x - ref.x) < need: x = ref.x + (need if x >= ref.x else -need)
		if x >= x_min and x <= x_max:
			var i := _seg_of(x)
			if _kind(ref.lane, i) == dir and _run(ref.lane, dir, i, x) > LANE_END_D: lane = ref.lane
		if ref.v > STAND_V: v = ref.v
	return _spawn(x, dir, lane, v, mdl, fill)

## The window filled per direction with the stream's gaps; `hidden`: only out of view. `start` (a race start): the start
## area is filled too, except what the grid needs: nothing behind its front row (a car there would run into the grid, an
## oncoming one would leave at the road's end in view), the player's direction from START_AHEAD m ahead of the front
## row on (those cars drive away during the countdown), the oncoming lanes only where a car needs START_ONC_T s or more
## to the front row (nothing comes at the cars standing in those lanes before the field is under way).
## `spans`: the road to fill (sorted Vector2(lo, hi)); `owners`: the racers whose window ends continue the stream from the
## outermost cars of their windows. Outside a race start no car comes within CLEAR_AHEAD / CLEAR_BEHIND of a racer.
func _fill(start: bool, hidden: bool, spans: Array, owners: Array) -> void:
	var front := cs[mini(GRID_NODES[1], cs.size() - 1)] + 3.0
	for dir in [1, -1]:
		if _density(dir) <= 0.0: continue
		var di := 0 if dir > 0 else 1
		for sp: Vector2 in spans:
			var lo_x := sp.x; var hi_x := sp.y
			# the stream starts FILL_LEAD m before the window, so that its phase at the window's start is the stationary one
			# (a uniform part of one gap undercounts the long free gaps and puts too many cars in, with bunching about 20 %)
			var x := lo_x - FILL_LEAD + rng.randf() * _gap(dir, lo_x).x
			var g := Vector2.ZERO; var prev: TrafficCar = null
			while x < hi_x:
				if x < lo_x:
					g = _gap(dir, lo_x); x += g.x
					continue
				var ok := not (hidden and _in_view(x, 0.0))
				if ok and start:
					if dir > 0: ok = x > front + START_AHEAD
					else: ok = x - front > START_ONC_T * limit_w(x) * (1.0 + SPEED_SPREAD)
				elif ok: ok = not _near_racer(x)
				var c: TrafficCar = _spawn_stream(x, dir, prev, g.y > 0.0, true) if ok else null
				if c != null:
					if start: stats.start_fill += 1
					elif hidden: stats.cover_fill += 1
				prev = c
				g = _gap(dir, x)
				x += g.x
		# the window's ends continue the stream from its outermost cars
		for p: TrafficCar in owners:
			var lo_c: TrafficCar = null; var hi_c: TrafficCar = null
			for c: TrafficCar in cars:
				if c.dir != dir or c.x < p.x - WINDOW_BEHIND or c.x > p.x + WINDOW_AHEAD: continue
				if lo_c == null or c.x < lo_c.x: lo_c = c
				if hi_c == null or c.x > hi_c.x: hi_c = c
			p.edge_ref[di][0] = hi_c; p.edge_ref[di][1] = lo_c
			p.edge_ser[di][0] = hi_c.serial if hi_c != null else -1; p.edge_ser[di][1] = lo_c.serial if lo_c != null else -1

## A new car at x in direction dir: lane -1 = a random lane of that direction (right ones more often), speed v < 0 = its
## desired speed (less when the car ahead is close). Returns null when the place is not free.
func _spawn(x: float, dir: int, lane: int, v: float, mdl: String, fill := false, clear := SPAWN_CLEAR) -> TrafficCar:
	if x < x_min or x > x_max: return null
	var i := _seg_of(x)
	if lane < 0:
		var opts: Array = []
		for j in nl[i]:
			if _kind(j, i) == dir and _run(j, dir, i, x) > LANE_END_D: opts.append(j)
		if opts.is_empty(): return null
		# the rightmost lane (in its direction) twice as likely as each other
		var right: int = opts.max() if dir > 0 else opts.min()
		var pick := rng.randi_range(0, opts.size())
		lane = right if pick >= opts.size() else int(opts[pick])
	var d := _lane_d(lane, i, x)
	if mdl == "": mdl = MODELS[rng.randi_range(0, MODELS.size() - 1)]
	var box := CarMesh.box_size(mdl)
	if box == Vector3.ZERO: box = Vector3(1.8, 1.4, 4.5)
	if not _free(x, d, box.x * 0.5, box.z * 0.5, clear): return null
	var c: TrafficCar = _pool.pop_back() if not _pool.is_empty() else TrafficCar.new()
	c.reset_state()
	c.model = mdl; c.dir = dir; c.x = x; c.seg = i; c.lane = lane; c.d = d; c.tgt_d = d
	c.hw = box.x * 0.5; c.hl = box.z * 0.5
	c.factor = 1.0 + SPEED_SPREAD * (2.0 * rng.randf() - 1.0)
	c.horn_kind = HORN_KIND.get(mdl, 0)
	c.phase = rng.randi_range(0, FAR_EVERY - 1)
	c.decide_t = rng.randf() * DECIDE_T
	c.serial = _serial; _serial += 1
	var s := c.shell
	s.pbs = {"_name": mdl, "length": box.z, "width": box.x}
	s.car_name = mdl; s.model_box = box
	# mass and inertia from the model's PDN (its half extents are 0: the box stays the model's); the racers' AI judges
	# a contact with the box estimate (crash_body.gd ai_inv_m), whatever the PDN says: a crash is a crash
	var est := box_mass(box)
	var pdn: Array = PDN_BODY[mdl]
	s.crash.setup(Vector3(box.x, box.y, box.z) * 0.5, pdn[0] / 65536.0, pdn[1] / 65536.0)
	s.crash.ai_inv_m = 1.0 / est[0]; s.crash.ai_inv_i = 1.0 / est[1]
	if s.track != road: s.set_track(road)
	s.segment = i
	var v0 := _v0(c)
	c.v = v0 if v < 0.0 else v
	# not faster than the car ahead allows (no hard braking right after the spawn)
	var ld := _leader_at(c, c.d)
	if ld[0] != null:
		var o: TrafficCar = ld[0]
		var ss := IDM_S0 + c.v * IDM_T
		if float(ld[1]) < ss: c.v = minf(c.v, maxf(o.vx * dir, 0.0))
	c.vx = c.v * dir
	cars.append(c); objs.append(c)
	_place(c, true)
	if draw and is_inside_tree() and (me == null or (x >= me.x - WINDOW_BEHIND and x <= me.x + WINDOW_AHEAD)): _attach_node(c)
	stats.spawns += 1
	if not fill and focus != null and _in_view(x, d): stats.spawn_in_view += 1
	stats.max_cars = maxi(stats.max_cars, cars.size())
	return c

## The estimate from the model's box: (mass, inertia) in PDN units, mass = box area / 8.4 within 0.8 ... 1.6 (the
## Viper's box 8.7 m^2 gives its 1.04), inertia m x (L^2 + W^2) / 12: the mass the racers' AI judges every contact
## with a traffic car by (not the PDN's: the AI does not tell obstacles by mass).
static func box_mass(box: Vector3) -> PackedFloat64Array:
	var m := clampf(box.x * box.z / 8.4, 0.8, 1.6)
	return PackedFloat64Array([m, m * (box.z * box.z + box.x * box.x) / 12.0])

## Checks and scripted scenes: a car at x, lane, direction, speed (world), model ("" random), speed factor (< 0 random),
## the clearance to other cars (default SPAWN_CLEAR).
func spawn_at(x: float, lane: int, dir: int, v: float, mdl := "", fac := -1.0, clear := SPAWN_CLEAR) -> TrafficCar:
	var c := _spawn(x, dir, lane, v, mdl, true, clear)
	if c != null and fac > 0.0: c.factor = fac
	return c

## Is (x, d) free for a car of half width hw / half length hl: SPAWN_CLEAR to every car whose side overlaps.
func _free(x: float, d: float, hw: float, hl: float, clear := SPAWN_CLEAR) -> bool:
	for o: TrafficCar in objs:
		if absf(o.d - d) < o.hw + hw + 1.0 and absf(o.x - x) < o.hl + hl + clear: return false
	return true

## Can the player see the place (x, d)? Within VIEW_DIST and a clear line to the top of a car there from one of the
## EYES (the driver's, the chase cameras': they see over crests the driver does not) or the drawn camera (cam_eye: the
## start camera, a crash camera ...).
func _in_view(x: float, d: float) -> bool:
	if focus == null or me == null: return false
	if absf(x - me.x) > VIEW_DIST: return false
	var i := _seg_of(x)
	var p := world(x, d, i)
	var top := Vector3(p.x, road.height(i, p) + 1.3, p.y)
	var fp := CarCollision._pos(focus)
	var y := focus.crash_pos.y if focus.crashed else focus.height
	var sg := focus.segment
	var fw := Vector2(sin(focus.heading), cos(focus.heading))
	for e: Vector2 in EYES:
		var ce := fp - fw * e.y
		if road.sight_clear(road.track_segment(sg, ce) if e.y > 0.0 else sg, Vector3(ce.x, y + e.x, ce.y), i, top): return true
	if not is_nan(cam_eye.x):
		var ck := Vector2(cam_eye.x, cam_eye.z)
		if ck.distance_to(fp) < 200.0 and road.sight_clear(road.track_segment(sg, ck), cam_eye, i, top): return true
	return false

func _remove(c: TrafficCar, count := true) -> void:
	cars.erase(c); objs.erase(c)
	_release_node(c)
	c.shell.track = null                     # no longer on any road: the AIs and the collisions skip it
	c.shell.crashed = false
	c.pass_tgt = null; c.ovt_tgt = null; c.lead = null
	for o: TrafficCar in cars:
		if o.pass_tgt == c: o.pass_tgt = null
		if o.ovt_tgt == c: o.ovt_tgt = null
		if o.lead == c: o.lead = null
	_pool.append(c)
	if count: stats.despawns += 1

## Its drawn model back to the pool (hidden), its honk stopped.
func _release_node(c: TrafficCar) -> void:
	if c.node != null:
		c.node.visible = false
		(_free_nodes.get_or_add(c.model, []) as Array).append(c.node)
		c.node = null
	for k in _voice_car.size():
		if _voice_car[k] == c: _voice_car[k] = null; (_voices[k] as AudioStreamPlayer3D).stop()
	_engine_release(c)

# --- per tick ---

## One physics tick, after the racers' ticks: `f` the player's car (the window's centre), `racers` every racer's car.
func tick(f: CarModel, racers: Array) -> void:
	if not active: return
	var t0 := Time.get_ticks_usec()
	focus = f
	_ticks += 1
	var dt := 1.0 / CarModel.TICK
	_update_racers(racers)
	# racers that joined (their window is new) or were put back elsewhere: their windows filled where no window was
	var moved: Array = []
	for p: TrafficCar in _racers:
		if p.fresh:
			if (p == me and _edge_init.size() == 4) or not scripted: _edges_new(p)
			if not scripted: moved.append(p)
		elif not is_nan(p.last_x) and absf(p.x - p.last_x) > JUMP: moved.append(p)
		p.fresh = false; p.last_x = p.x
	if not moved.is_empty() and not scripted: _cover(moved)
	objs.sort_custom(func(a: TrafficCar, b: TrafficCar) -> bool: return a.x < b.x)
	for k in objs.size(): (objs[k] as TrafficCar).idx = k
	_player_signals()
	for c: TrafficCar in cars.duplicate():
		if c.state == TrafficCar.State.WRECK: _wreck_tick(c, dt)
		else: _drive(c, dt)
		TrafficWheels.tick(c, dt)
	_window(dt)
	engine_tick(dt)
	player_flash = false
	var us := Time.get_ticks_usec() - t0
	usec = lerpf(usec, float(us), 0.05) if usec > 0.0 else float(us)
	usec_max = maxi(usec_max, us)

## The racers' proxies: place, speed, size in road coordinates (their CarModels after their ticks).
func _update_racers(racers: Array) -> void:
	var seen := {}
	_racers.clear()
	for rc: CarModel in racers:
		if rc == null or rc.track != road: continue
		var p: TrafficCar = proxies.get(rc)
		if p == null:
			p = TrafficCar.new(); p.racer = true; p.shell = rc; proxies[rc] = p
		if not objs.has(p): objs.append(p)       # (also after clear(): a race start keeps the proxies)
		seen[rc] = true
		_racers.append(p)
		var pos := CarCollision._pos(rc)
		var i := clampi(road.node(rc.segment), 0, cs.size() - 2)
		p.seg = i
		p.x = cs[i] + road.along(i, pos); p.d = road.lateral(i, pos)
		p.seg = _seg_from(i, p.x)
		var h := road.heading[i]
		var vel := CarCollision._vel(rc) * POS
		p.vx = vel.dot(Vector2(sin(h), cos(h))); p.vd = vel.dot(Vector2(-cos(h), sin(h)))
		p.dir = 1 if p.vx >= -STAND_V else -1
		p.v = absf(p.vx)
		var hh := AiTactics._half(rc, road)
		p.hw = hh.x; p.hl = hh.y
		p.stat_t = p.stat_t + 1.0 / CarModel.TICK if p.v < STAND_V else 0.0
		if rc == focus or (me == null and racers.size() > 0 and rc == racers[0]): me = p
	for rc in proxies.keys():
		if not seen.has(rc):
			objs.erase(proxies[rc]); proxies.erase(rc)
	if focus != null and proxies.has(focus): me = proxies[focus]

## The first car ahead of c (in its direction) whose side overlaps lateral `y` (c's width + LAT_MARGIN); [car, gap m].
## With `y2`: the whole band c sweeps on its way from `y` to `y2` (a lane change: a car standing between the two lanes,
## in neither lane's band, is in its way all the same).
func _leader_at(c: TrafficCar, y: float, skip: TrafficCar = null, look := LOOK, y2 := NAN) -> Array:
	var lo_d := y; var hi_d := y
	if not is_nan(y2): lo_d = minf(y, y2); hi_d = maxf(y, y2)
	var k := c.idx + c.dir
	if c.idx < 0 or c.idx >= objs.size() or objs[c.idx] != c:      # (a new car: not sorted in yet)
		var best: TrafficCar = null; var bg := INF
		for o: TrafficCar in objs:
			if o == c or o == skip: continue
			var a := (o.x - c.x) * c.dir
			if a <= 0.0 or _band_off(o.d, lo_d, hi_d) >= o.hw + c.hw + LAT_MARGIN: continue
			var g := a - c.hl - o.hl
			if g < bg: bg = g; best = o
		return [best, bg]
	while k >= 0 and k < objs.size():
		var o: TrafficCar = objs[k]
		k += c.dir
		if o == c or o == skip: continue
		var a := (o.x - c.x) * c.dir
		var g := a - c.hl - o.hl
		if g > look: break
		if a <= 0.0: continue
		if _band_off(o.d, lo_d, hi_d) < o.hw + c.hw + LAT_MARGIN: return [o, g]
	return [null, INF]

## The first car ahead of c in the band it sweeps from lateral `y` to `y2` that is not in its band at `y` (those it
## follows already: its own leader); [car, gap m].
func _leader_between(c: TrafficCar, y: float, y2: float, look := LOOK) -> Array:
	var lo_d := minf(y, y2); var hi_d := maxf(y, y2)
	var k := c.idx + c.dir
	if c.idx < 0 or c.idx >= objs.size() or objs[c.idx] != c: return [null, INF]
	while k >= 0 and k < objs.size():
		var o: TrafficCar = objs[k]
		k += c.dir
		if o == c: continue
		var a := (o.x - c.x) * c.dir
		var g := a - c.hl - o.hl
		if g > look: break
		if a <= 0.0: continue
		var m := o.hw + c.hw + LAT_MARGIN
		if _band_off(o.d, lo_d, hi_d) < m and absf(o.d - y) >= m: return [o, g]
	return [null, INF]

## Lateral distance of d from the band lo ... hi (0 inside).
static func _band_off(d: float, lo_d: float, hi_d: float) -> float:
	return lo_d - d if d < lo_d else (d - hi_d if d > hi_d else 0.0)

## The first car behind c (against its direction) whose side overlaps `y`; [car, gap m (its front to c's rear)].
func _follower_at(c: TrafficCar, y: float, look := LOOK) -> Array:
	var k := c.idx - c.dir
	while k >= 0 and k < objs.size():
		var o: TrafficCar = objs[k]
		k -= c.dir
		if o == c: continue
		var a := (c.x - o.x) * c.dir
		var g := a - c.hl - o.hl
		if g > look: break
		if a <= 0.0: continue
		if absf(o.d - y) < o.hw + c.hw + LAT_MARGIN: return [o, g]
	return [null, INF]

## IDM: acceleration at speed v towards v0 behind a car `gap` m ahead at speed vl (its speed in this car's direction).
static func idm(v: float, v0: float, gap: float, vl: float, s0 := IDM_S0, t := IDM_T) -> float:
	var free := 1.0 - pow(v / maxf(v0, 0.1), 4.0)
	if gap >= INF: return clampf(IDM_A * free, -B_MAX, IDM_A)
	var ss := s0 + maxf(0.0, v * t + v * (v - vl) / (2.0 * sqrt(IDM_A * IDM_B)))
	var g := maxf(gap, 0.05)
	return clampf(IDM_A * (free - (ss / g) * (ss / g)), -B_MAX, IDM_A)

## The IDM acceleration of c behind leader o at gap g (s0 and headway by the kind of leader: a standing car it will go
## round leaves room to pull out, and while c steers away from it the gap may close).
func _follow(c: TrafficCar, v0: float, o: TrafficCar, g: float) -> float:
	if o == null: return idm(c.v, v0, INF, 0.0)
	var vl := o.vx * c.dir
	if o.is_static() or (o.racer and o.v < STAND_V):
		if absf(o.d - c.tgt_d) >= o.hw + c.hw + LAT_MARGIN: return idm(c.v, v0, g, vl, GO_S0, GO_T)
		return idm(c.v, v0, g, vl, S0_STATIC)
	return idm(c.v, v0, g, vl)

## The IDM acceleration of c behind o at gap g where it cannot go round o on the way (a car between two lanes in the
## band of a lane change): a standing one is stopped for at S0_STATIC.
func _follow_strict(c: TrafficCar, v0: float, o: TrafficCar, g: float) -> float:
	if o.is_static() or (o.racer and o.v < STAND_V): return idm(c.v, v0, g, o.vx * c.dir, S0_STATIC)
	return idm(c.v, v0, g, o.vx * c.dir)

## One tick of a driving car: perception and speed (far cars every FAR_EVERY ticks), decisions every DECIDE_T, the
## lateral move, the new place.
func _drive(c: TrafficCar, dt: float) -> void:
	var near := false
	for p: TrafficCar in proxies.values():
		if absf(p.x - c.x) < FAR_DIST: near = true; break
	c.flash = false
	c.horn_t = maxf(c.horn_t - dt, 0.0); c.horn_cool = maxf(c.horn_cool - dt, 0.0)
	c.yield_t = maxf(c.yield_t - dt, 0.0); c.pass_cool = maxf(c.pass_cool - dt, 0.0)
	if c.shaken_t > 0.0:
		c.shaken_t = maxf(c.shaken_t - dt, 0.0)
		if c.shaken_t == 0.0: c.shake_j = 0.0
	if c.flash_done and _flash_over(c): c.flash_done = false
	if c.flash_t > 0.0:
		c.flash_t -= dt
		c.flash = fmod(c.flash_t, 0.5) > 0.25
	if near or (_ticks + c.phase) % FAR_EVERY == 0:
		_perceive(c, dt * (1.0 if near else float(FAR_EVERY)))
	c.decide_t -= dt
	if c.decide_t <= 0.0:
		c.decide_t = DECIDE_T
		_decide(c)
	if c.state == TrafficCar.State.PASS: _pass_tick(c)
	_lane_tick(c)
	# lateral: towards tgt_d, at most LAT_V and STEER_TAN x the speed, LAT_ACC
	var err := c.tgt_d - c.d
	var vmax := minf(LAT_V, c.v * STEER_TAN)
	var want := signf(err) * minf(vmax, sqrt(2.0 * LAT_ACC * absf(err)))
	c.vd = clampf(move_toward(c.vd, want, LAT_ACC * dt), -vmax, vmax)
	c.d += (c.vd + c.slide) * dt
	# a hit's lateral slide fades at SHAKE_GRIP (once it has, a shaken car takes the nearest lane of its direction), its
	# heading disturbance springs back (critically damped at SHAKE_YAW_W)
	if c.slide != 0.0:
		c.slide = move_toward(c.slide, 0.0, SHAKE_GRIP * dt)
		if c.slide == 0.0 and c.shaken_t > 0.0: _settle(c)
	if c.yaw_off != 0.0 or c.yaw_w != 0.0:
		c.yaw_w += (-SHAKE_YAW_W * SHAKE_YAW_W * c.yaw_off - 2.0 * SHAKE_YAW_W * c.yaw_w) * dt
		c.yaw_off += c.yaw_w * dt
		if absf(c.yaw_off) < 1e-3 and absf(c.yaw_w) < 1e-2: c.yaw_off = 0.0; c.yaw_w = 0.0
	# longitudinal
	c.v = maxf(c.v + c.acc * dt, 0.0)
	if c.v < STAND_V and c.acc <= 0.0: c.v = 0.0      # stopped: exactly 0 (no creeping around 0) until it pulls away
	c.vx = c.v * c.dir
	c.x += c.vx * dt / maxf(1.0 + kr[c.seg] * c.d, 0.5)
	c.seg = _seg_from(c.seg, c.x)
	c.brake = c.acc < -0.6 or c.v < STAND_V
	if c.v < STAND_V:
		if c.stand_t == 0.0 and c.blocked: stats.stops += 1
		c.stand_t += dt
	else: c.stand_t = 0.0
	# hazard lights: shaken by a hit, stopped by a blocker, or the last car of a standing queue
	if c.shaken_t > 0.0 or (c.v < 2.0 and (c.blocked or (c.lead != null and c.lead.v < 2.0 and c.lead_gap < 15.0 \
			and _follower_at(c, c.d, 30.0)[0] == null))):
		c.hazard = true
	elif c.v > 5.0: c.hazard = false
	_place(c)
	if c.shaken_t > 0.0:
		if _off_road(c): make_wreck(c, "off")
		elif absf(c.yaw_off) > SHAKE_YAW_MAX: make_wreck(c, "spun")

## Whether a car is one of those that flash at the player driving at them (FLASH_SHARE; by its spawn number, not from
## `rng`: the traffic drives the same whatever the share).
static func flashes(serial: int) -> bool:
	return fposmod(serial * 0.618034, 1.0) < FLASH_SHARE

## Whether c's encounter with the player is over: he is behind it, or farther ahead than FLASH_RANGE + FLASH_END (a
## moment out of its lane does not end it).
func _flash_over(c: TrafficCar) -> bool:
	if me == null: return true
	var a := (me.x - c.x) * c.dir
	return a < 0.0 or a > FLASH_RANGE + FLASH_END

## Leader, speed, the reactions that need it (horn, flash, evading).
func _perceive(c: TrafficCar, dt: float) -> void:
	var v0 := _v0(c)
	if c.yield_t > 0.0 and _right_lane(c) < 0: v0 *= YIELD_SLOW
	if c.state == TrafficCar.State.PASS and not c.pass_back: v0 = c.pass_v
	# leaders: in its own band, and in the band it moves to
	if c.state == TrafficCar.State.PASS and c.pass_abort and c.pass_tgt != null:
		v0 = minf(v0, maxf(c.pass_tgt.vx * c.dir - 3.0, 0.0))     # aborted: drop back behind the passed car
	var l1 := _leader_at(c, c.d)
	var o: TrafficCar = l1[0]; var g: float = l1[1]
	var passing := c.state == TrafficCar.State.PASS and c.sig_wait <= 0.0 and not c.pass_abort
	if passing:
		# on the way out and along: the cars of its own direction in the pass lane only (the passed platoon only when it
		# comes within 10 m before the car is out); the oncoming ones do not brake it, the pass logic decides (abort or
		# go on, _pass_tick); while it returns, the oncoming car it leaves the lane to does not either
		if o != null and (g > 10.0 or o.vx * c.dir < -0.5) and not o.is_static(): o = null; g = INF
		if not c.pass_back:
			var l3 := _leader_at(c, c.tgt_d)
			if l3[0] != null and ((l3[0] as TrafficCar).vx * c.dir > -0.5 or (l3[0] as TrafficCar).is_static()) and float(l3[1]) < g:
				o = l3[0]; g = l3[1]
	if absf(c.tgt_d - c.d) > 0.3 and not (passing and not c.pass_back):
		var l2 := _leader_at(c, c.d, null, LOOK, c.tgt_d)          # the band it sweeps on the way
		if l2[0] != null and float(l2[1]) < g: o = l2[0]; g = l2[1]
	# shaken: a car alongside (its bumper level with this one's: the hit's other car) is no leader to brake hard for; the
	# collision keeps them apart, and braking with a racer braking beside it kept the two together
	if c.shaken_t > 0.0 and o != null and g < 0.0: o = null; g = INF
	# a car coming at it: braked for only when it is still in its path where they meet (its lateral then, no margin);
	# one passing beside it in its own lane is only evaded (below), a hard stop there would surprise the racers
	var head_on := o != null and o.vx * c.dir < -1.0 and not o.is_static()
	var ttc_h := 0.0
	if head_on:
		ttc_h = g / maxf(c.v - o.vx * c.dir, 0.1)
		var meet := o.d + o.vd * minf(ttc_h, 2.0)
		if absf(meet - c.d) >= o.hw + c.hw: o = null; g = INF
	# shaken: it slows to SHAKE_SLOW x its desired speed at SHAKE_DECEL (below); the car following takes at least its own
	# speed as the desired one (a hit from behind that pushed it faster than it wants is no reason for hard braking)
	var shaken := c.shaken_t > 0.0
	var v0f := maxf(v0, c.v) if shaken else v0
	var a := _follow(c, v0f, o, g)
	# a lane that ends ahead: a standing obstacle at its end (it merges before, or stops there)
	var lane := c.lane if c.lane_to < 0 else c.lane_to
	var run := _run(lane, c.dir, c.seg, c.x) if c.state != TrafficCar.State.PASS else INF
	if run < LOOK:
		var ge := run - c.hl
		var ae := idm(c.v, v0f, maxf(ge, 0.05), 0.0, S0_STATIC)
		if ae < a: a = ae
	if shaken:
		var vs := SHAKE_SLOW * v0
		a = minf(a, -SHAKE_DECEL if c.v > vs else idm(c.v, vs, INF, 0.0))
	var was := c.lead
	c.lead = o; c.lead_gap = g
	c.blocked = o != null and o.is_static() and g < 40.0
	# a racer cutting in: it brakes hard -> a honk
	if o != null and o.racer and o != was and a < -CUT_DECEL: _honk(c)
	# standing behind a standing racer: a honk
	if o != null and o.racer and c.v < STAND_V and c.stand_t > HONK_WAIT and g < 25.0: _honk(c)
	# something comes at it in its lane: it moves right (and brakes if it is in its path, above); oncoming traffic honks
	# at the player, some of it flashes (once per encounter). Only at a player who comes at it himself: what comes at it
	# may be another car in the band it moves to (l2) while the player drives ahead of it, hence his own gap and path too
	if head_on:
		var oh: TrafficCar = l1[0] if l1[0] != null else o
		if ttc_h < EVADE_TTC: c.offset = _room_right(c, EVADE_SHIFT)
		if oh == me and me.vx * c.dir < -1.0:
			var gm: float = l1[1] if l1[0] != null else g
			var ttc_m := gm / maxf(c.v - me.vx * c.dir, 0.1)
			if absf(me.d + me.vd * minf(ttc_m, 2.0) - c.d) >= me.hw + c.hw: gm = INF      # he passes beside it
			if gm < FLASH_RANGE and not c.flash_done and flashes(c.serial):
				c.flash_t = FLASH_T; c.flash_done = true; stats.flashes += 1
			if gm < HONK_RANGE or ttc_m < 4.0: _honk(c)
	# near miss: a racer passing close and fast
	for p: TrafficCar in proxies.values():
		if absf(p.x - c.x) < p.hl + c.hl and absf(p.vx - c.vx) > NEAR_MISS_DV:
			var cl := absf(p.d - c.d) - p.hw - c.hw
			if cl > 0.0 and cl < NEAR_MISS: _honk(c)
	c.acc = a

## The player's horn (held) or a flash from behind: the car ahead of him in his lane makes room (YIELD_T).
func _player_signals() -> void:
	if me == null: return
	# tailgating: the car ahead of the player in his lane, the player closer than TAILGATE_GAP
	var ahead := _leader_at(me, me.d, null, SIGNAL_RANGE)
	var o: TrafficCar = ahead[0]
	if o != null and o.racer: o = null
	for c: TrafficCar in cars:
		if c != o: c.tail_t = maxf(c.tail_t - 2.0 / CarModel.TICK, 0.0)
	if o == null or o.state == TrafficCar.State.WRECK or o.dir != me.dir: return
	var gap: float = ahead[1]
	if me.v > 8.0 and gap < TAILGATE_GAP * me.v:
		o.tail_t += 1.0 / CarModel.TICK
		if o.tail_t > TAILGATE_T: _honk(o); o.tail_t = 0.0
	if (player_horn or player_flash) and me.v > 1.0:
		if o.yield_t <= 0.0: stats.yields += 1
		o.yield_t = YIELD_T

func _honk(c: TrafficCar) -> void:
	if c.horn_cool > 0.0 or c.state == TrafficCar.State.WRECK: return
	c.horn_t = HONK_LEN; c.horn_cool = HONK_COOL
	stats.horns += 1

## Lateral offset towards c's right (in its direction), at most `want` m and what the road leaves beside its lane.
func _room_right(c: TrafficCar, want: float) -> float:
	var i := c.seg
	var centre := _lane_d(c.lane, i, c.x)
	if c.dir > 0:
		return clampf(road.verge_r[i] - c.hw - 0.3 - centre, 0.0, want)
	return -clampf(centre - (-road.verge_l[i]) - c.hw - 0.3, 0.0, want)

## Its lane on the right (in its direction) if that is a lane of its direction here, else -1.
func _right_lane(c: TrafficCar) -> int:
	var j := c.lane + c.dir
	return j if _kind(j, c.seg) == c.dir else -1

# --- decisions ---

func _decide(c: TrafficCar) -> void:
	# an overtake after a lane change: it got ahead of the car it was behind
	if c.ovt_tgt != null:
		var t := c.ovt_tgt
		if t.shell.track != road or t.dir != c.dir: c.ovt_tgt = null
		elif (c.x - t.x) * c.dir > c.hl + t.hl: stats.overtakes += 1; c.ovt_tgt = null
	if c.yield_t <= 0.0 and c.state == TrafficCar.State.DRIVE and absf(c.offset) > 0.0:
		var l := c.lead
		if l == null or not (l.vx * c.dir < -1.0): c.offset = 0.0     # back to the lane centre
	if c.state != TrafficCar.State.DRIVE or c.lane_to >= 0 or c.shaken_t > 0.0: return   # (shaken: back into its lane first)
	var j := _mobil(c)
	if j >= 0:
		c.lane_to = j
		c.indicator = -1 if (j - c.lane) * c.dir < 0 else 1
		var mandatory := _run(c.lane, c.dir, c.seg, c.x) < LANE_END_D
		c.sig_wait = SIGNAL_T * (0.5 if mandatory else 1.0)
		if c.indicator < 0 and c.lead != null and not c.lead.racer and c.lead.dir == c.dir: c.ovt_tgt = c.lead
		return
	if c.yield_t > 0.0 and _right_lane(c) < 0: c.offset = _room_right(c, YIELD_SHIFT)
	if c.pass_cool <= 0.0: _try_pass(c)

## MOBIL: the best adjacent lane of its direction (or -1). Incentive: its own gain + POLITE x the new and old followers'
## change + KEEP_RIGHT towards the right (+ the player's request); safety: the new follower brakes at most B_SAFE.
func _mobil(c: TrafficCar) -> int:
	var i := c.seg
	var v0 := _v0(c)
	var own := _leader_at(c, _lane_d(c.lane, i, c.x))
	var a_cur := _follow(c, v0, own[0], own[1])
	var run := _run(c.lane, c.dir, i, c.x)
	var ending := run < LANE_END_D
	if run < LOOK: a_cur = minf(a_cur, idm(c.v, v0, maxf(run - c.hl, 0.05), 0.0, S0_STATIC))
	# the old follower's gain when it leaves
	var of := _follower_at(c, c.d)
	var a_of_old := 0.0; var a_of_new := 0.0
	if of[0] != null and not (of[0] as TrafficCar).racer:
		var f: TrafficCar = of[0]
		var fv0 := _v0(f)
		a_of_old = idm(f.v, fv0, of[1], c.v)
		a_of_new = idm(f.v, fv0, float(of[1]) + 2.0 * c.hl + float(own[1]), (own[0] as TrafficCar).vx * f.dir if own[0] != null else 0.0) \
			if own[0] != null else idm(f.v, fv0, INF, 0.0)
	var best := -1; var best_inc := LC_THRESH
	for j in [c.lane - 1, c.lane + 1]:
		if _kind(j, i) != c.dir: continue
		if _run(j, c.dir, i, c.x) < (LANE_END_D if not ending else 60.0): continue
		var dj := _lane_d(j, i, c.x)
		var ld := _leader_at(c, dj)
		var gf: float = ld[1]
		if gf < IDM_S0 + 1.0: continue
		var a_new := _follow(c, v0, ld[0], gf)
		# what stands or drives between the two lanes (in neither lane's band, in the band it sweeps): followed as well
		var lb := _leader_between(c, c.d, dj)
		if lb[0] != null and lb[0] != ld[0]: a_new = minf(a_new, _follow_strict(c, v0, lb[0], lb[1]))
		var fl := _follower_at(c, dj)
		var a_f_old := 0.0; var a_f_new := 0.0
		if fl[0] != null:
			var f: TrafficCar = fl[0]
			var gb: float = fl[1]
			var vf := f.vx * c.dir                    # its speed in c's direction
			if gb < IDM_S0 + 1.0 or vf < -1.0: continue
			# the follower's braking to stay behind c: kinematic for racers, IDM for traffic
			var need := maxf(vf - c.v, 0.0) * maxf(vf - c.v, 0.0) / (2.0 * maxf(gb - IDM_S0, 0.5))
			if need > B_SAFE or gb < IDM_S0 + vf * 0.5: continue
			if not f.racer:
				var fv0 := _v0(f)
				a_f_new = idm(f.v, fv0, gb, c.v)
				if a_f_new < -B_SAFE: continue
				a_f_old = idm(f.v, fv0, gb + 2.0 * c.hl + gf, (ld[0] as TrafficCar).vx * c.dir if ld[0] != null else 0.0) \
					if ld[0] != null else idm(f.v, fv0, INF, 0.0)
		var right: bool = (j - c.lane) * c.dir > 0
		var inc := a_new - a_cur + POLITE * (a_f_new - a_f_old + a_of_new - a_of_old) + (KEEP_RIGHT if right else -KEEP_RIGHT)
		if ending: inc += 2.0
		if c.yield_t > 0.0 and right: inc += 1.0
		if inc > best_inc: best_inc = inc; best = j
	return best

## A lane change in progress: the indicator first, then the move; done when it is in the new lane.
func _lane_tick(c: TrafficCar) -> void:
	if c.state == TrafficCar.State.PASS: return
	var i := c.seg
	if c.lane_to >= 0:
		if c.sig_wait > 0.0:
			c.sig_wait -= 1.0 / CarModel.TICK
			# still safe? (re-checked before the move starts)
			var fl := _follower_at(c, _lane_d(c.lane_to, i, c.x))
			if fl[0] != null:
				var f: TrafficCar = fl[0]
				var vf := f.vx * c.dir
				var need := maxf(vf - c.v, 0.0) * maxf(vf - c.v, 0.0) / (2.0 * maxf(float(fl[1]) - IDM_S0, 0.5))
				if need > B_SAFE: c.lane_to = -1; c.indicator = 0; c.ovt_tgt = null
			# ... and nothing between the lanes that it could not stop for
			if c.lane_to >= 0:
				var lb := _leader_between(c, c.d, _lane_d(c.lane_to, i, c.x))
				if lb[0] != null and _follow_strict(c, _v0(c), lb[0], lb[1]) < -B_SAFE:
					c.lane_to = -1; c.indicator = 0; c.ovt_tgt = null
			c.tgt_d = _lane_d(c.lane, i, c.x) + c.offset
			return
		if _kind(c.lane_to, i) != c.dir: c.lane_to = -1; c.indicator = 0; c.tgt_d = _lane_d(c.lane, i, c.x); return
		c.tgt_d = _lane_d(c.lane_to, i, c.x)
		if absf(c.d - c.tgt_d) < 0.15:
			c.lane = c.lane_to; c.lane_to = -1; c.indicator = 0
			stats.lane_changes += 1
		return
	c.tgt_d = _lane_d(c.lane, i, c.x) + c.offset

## A pass on the oncoming lane: the car ahead (and the cars right in front of it, up to 3) is slower than this car
## wants to go, or stands (a wreck, a standing racer: going round it at GO_V). Needs: the lane on its left is an
## oncoming lane all the way, the sight along it (TrackRoad.sight_clear, no bend of more than BLIND_TURN) and the
## oncoming car nearest in it far enough for the whole pass + PASS_SAFE, nobody coming up behind in that lane.
func _try_pass(c: TrafficCar) -> void:
	var o := c.lead
	if o == null or c.lead_gap > PASS_GAP or o.dir != c.dir and not o.is_static(): return
	var i := c.seg
	var home := c.lane; var pl := c.lane - c.dir
	if _kind(home, i) != c.dir or _kind(pl, i) != -c.dir: return
	var stat := o.is_static()
	var vt := maxf(o.vx * c.dir, 0.0)
	if not stat and (_v0(c) < vt + PASS_MIN_DV or o.state == TrafficCar.State.PASS or o.lane_to >= 0): return
	if not stat and c.stand_t > 0.0: return                 # queueing (the car ahead waits too)
	if stat and (c.v > 3.0 or c.lead_gap > S0_STATIC + 6.0): return   # going round: from standing behind it
	# the platoon in front of it
	var tgt := o
	for _k in 2:
		var nx := _leader_at(tgt, tgt.d, c)
		if nx[0] == null or float(nx[1]) > RETURN_GAP + 25.0: break
		var n2: TrafficCar = nx[0]
		if n2.dir != c.dir and not n2.is_static(): break
		tgt = n2
	var vp := GO_V if stat else minf(maxf(_v0(c), vt + PASS_DV), PASS_OVER * limit_w(c.x))
	if vp < vt + 1.0: return
	var rel := (tgt.x - c.x) * c.dir + c.hl + tgt.hl + RETURN_GAP + 0.2 * vt
	# the time to gain `rel` on the passed car: accelerating at IDM_A from its speed to vp, then at vp; + 2 s for the
	# lateral moves. It covers the passed car's way plus rel meanwhile.
	var dv0 := c.v - vt
	var t_acc := maxf(vp - c.v, 0.0) / IDM_A
	var gain := dv0 * t_acc + 0.5 * IDM_A * t_acc * t_acc
	var tp := (-dv0 + sqrt(maxf(dv0 * dv0 + 2.0 * IDM_A * rel, 0.0))) / IDM_A if gain >= rel else t_acc + (rel - gain) / maxf(vp - vt, 1.0)
	var tt := 2.0 + tp
	var dist := vt * tt + rel
	var need := dist + limit_w(c.x) * tt + PASS_SAFE
	stats.pass_tries += 1
	if not _pass_lane_ok(c, pl, home, dist): stats.pass_no_lane += 1; return
	if not _pass_clear(c, pl, dist, tt, need): stats.pass_no_gap += 1; return
	if not _sight(c, pl, minf(need, 900.0)): stats.pass_no_sight += 1; return
	c.state = TrafficCar.State.PASS
	c.pass_tgt = tgt; c.pass_lane = pl; c.pass_home = home; c.pass_v = vp
	c.pass_back = false; c.pass_abort = false; c.go_around = stat
	c.pass_11 = nl[i] == 2
	c.indicator = -1; c.sig_wait = SIGNAL_T * 0.5
	c.offset = 0.0
	if stat: stats.go_arounds += 1

## The pass lane is a lane of the other direction and the home lane one of its own for `dist` m (+ 20) ahead of c.
func _pass_lane_ok(c: TrafficCar, pl: int, home: int, dist: float) -> bool:
	if _run(home, c.dir, c.seg, c.x) < dist + 20.0: return false
	var k := c.seg
	while k >= 0 and k < cs.size() - 1 and absf(cs[k] - c.x) < dist + 20.0:
		if _kind(pl, k) != -c.dir: return false
		k += c.dir
	return k >= 0 and k < cs.size() - 1

## Nothing in the pass lane: no oncoming car within `need` m, no car of its direction ahead within `dist`, nobody behind
## closing in that lane, and no traffic car of its direction behind or beside it already passing or moving into it (a
## car further back that started to pass the same queue: bunched traffic queues behind slow cars and wrecks).
func _pass_clear(c: TrafficCar, pl: int, dist: float, tt: float, need: float) -> bool:
	var dp := _lane_d(pl, c.seg, c.x)
	var band := c.hw + LAT_MARGIN + 0.5
	var k := c.idx + c.dir
	while k >= 0 and k < objs.size():
		var o: TrafficCar = objs[k]
		k += c.dir
		var a := (o.x - c.x) * c.dir
		if a > need + 50.0: break
		var into := not o.racer and o.dir == c.dir and absf(o.tgt_d - dp) < o.hw + band
		if absf(o.d - dp) >= o.hw + band and not into: continue
		var vo := o.vx * c.dir
		if vo < -0.5:                                       # oncoming: where it meets the pass's end
			if a - c.hl - o.hl < dist - vo * tt + PASS_SAFE: return false
		elif a < dist + 20.0: return false                  # a car of its direction (or standing) in that lane
	var fl := _follower_at(c, dp, 120.0)
	if fl[0] != null:
		var f: TrafficCar = fl[0]
		if f.vx * c.dir > c.v - 1.0: return false
	k = c.idx - c.dir
	while k >= 0 and k < objs.size():
		var o: TrafficCar = objs[k]
		k -= c.dir
		if (c.x - o.x) * c.dir > 120.0: break
		if o.racer or o.dir != c.dir: continue
		if o.state == TrafficCar.State.PASS or absf(o.tgt_d - dp) < o.hw + band: return false
	return true

## Can c see `need` m along lane pl? Every SIGHT_STEP m the line from its eye to a car's top there is clear and the
## road has not turned by more than BLIND_TURN (a blind bend: what comes is not seen in time).
func _sight(c: TrafficCar, pl: int, need: float) -> bool:
	var p0 := world(c.x, c.d, c.seg)
	var eye := Vector3(p0.x, road.height(c.seg, p0) + 1.2, p0.y)
	var h0 := road.heading[c.seg]
	var s := 25.0
	while s <= need:
		var x := c.x + s * c.dir
		if x < 0.0 or x > cs[cs.size() - 1]: return false
		var i := _seg_of(x)
		if absf(wrapf(road.heading[i] - h0, -PI, PI)) > BLIND_TURN: return false
		var p := world(x, _lane_d(pl, i, x), i)
		var top := Vector3(p.x, road.height(i, p) + 1.2, p.y)
		if not road.sight_clear(c.seg, eye, i, top): return false
		s += 25.0
	return true

## A pass in progress: out after the indicator, along, back when the passed car is RETURN_GAP behind; aborted (back
## behind it) when an oncoming car comes too close while the car is not yet past the middle of the passed one.
func _pass_tick(c: TrafficCar) -> void:
	var i := c.seg
	var t := c.pass_tgt
	if t == null or t.shell.track != road and not t.racer:
		c.pass_back = true
	if _kind(c.pass_home, i) != c.dir:
		c.pass_back = true
	if c.sig_wait > 0.0:
		c.sig_wait -= 1.0 / CarModel.TICK
		c.tgt_d = _lane_d(c.pass_home, i, c.x)
		if t != null and t.is_static() == false and t.vx * c.dir > c.v + 2.0: _end_pass(c, false)
		return
	if not c.pass_back and t != null:
		var ahead_of := (c.x - t.x) * c.dir                 # + = c ahead of the passed car's centre
		var vt := maxf(t.vx * c.dir, 0.0)
		if ahead_of - c.hl - t.hl >= RETURN_GAP + 0.2 * vt:
			c.pass_back = true; c.indicator = 1
		else:
			# the nearest car coming the other way in the pass lane
			var dp := _lane_d(c.pass_lane, i, c.x)
			var rel := -ahead_of + c.hl + t.hl + RETURN_GAP + 0.2 * vt
			var tt := 1.5 + rel / maxf(c.v - vt, 0.5)
			var k := c.idx + c.dir
			while k >= 0 and k < objs.size():
				var o: TrafficCar = objs[k]
				k += c.dir
				var a := (o.x - c.x) * c.dir
				if a > 900.0: break
				if absf(o.d - dp) >= o.hw + c.hw + LAT_MARGIN or o.vx * c.dir >= -0.5: continue
				var g := a - c.hl - o.hl
				if g < c.v * tt - o.vx * c.dir * tt + PASS_SAFE * 0.3:
					if ahead_of < 0.0: c.pass_back = true; c.pass_abort = true; c.indicator = 1
					else: c.pass_v = maxf(c.pass_v, minf(c.v + 3.0, PASS_OVER * 1.2 * limit_w(c.x)))   # complete, faster
				break
	if c.pass_back:
		c.tgt_d = _lane_d(c.pass_home, i, c.x)
		if c.pass_abort and t != null:
			# back behind the car: drop back first (the IDM leader is the passed car in its lane)
			var behind := (t.x - c.x) * c.dir - c.hl - t.hl
			if behind < 2.0: c.tgt_d = _lane_d(c.pass_lane, i, c.x)
		if absf(c.d - _lane_d(c.pass_home, i, c.x)) < 0.2: _end_pass(c, not c.pass_abort)
	else:
		c.tgt_d = _lane_d(c.pass_lane, i, c.x)

func _end_pass(c: TrafficCar, done: bool) -> void:
	if done:
		stats.passes += 1
		if c.pass_11: stats.passes_11 += 1
	elif c.sig_wait <= 0.0: stats.aborts += 1
	c.state = TrafficCar.State.DRIVE
	c.lane = c.pass_home; c.lane_to = -1; c.indicator = 0; c.sig_wait = 0.0
	c.pass_tgt = null; c.pass_cool = 3.0 if done else 6.0

# --- the shell ---

## The shell (CarModel) on the car's road place: position, heading (road + the lateral move's angle), height, pitch and
## roll on the road plane, velocity (speed units: world / POS_SCALE), yaw rate, brake pedal for the brake lights.
func _place(c: TrafficCar, first := false) -> void:
	var s := c.shell
	if not first:
		s.prev_pos = s.pos; s.prev_heading = s.heading; s.prev_height = s.height; s.prev_road_height = s.road_height
		s.prev_pitch = s.pitch; s.prev_roll = s.roll
	var i := c.seg
	var u := clampf((c.x - cs[i]) / slen[i], 0.0, 1.0)
	var a := road.pos[i]; var b := road.pos[road.node(i + 1)]
	var h := lerp_angle(road.heading[i], road.heading[road.node(i + 1)], u)
	var p := Vector2(lerpf(a.x, b.x, u), lerpf(a.z, b.z, u)) + Vector2(-cos(h), sin(h)) * c.d
	var vv := maxf(c.v, 0.5)
	var th := (h - atan2(c.vd, vv) if c.dir > 0 else h + PI + atan2(c.vd, vv)) + c.yaw_off   # + a hit's heading disturbance (not its slide)
	if not first: th = s.prev_heading + wrapf(th - s.prev_heading, -PI, PI)
	s.pos = p; s.heading = th
	s.place_on_road()
	var wv := Vector2(sin(h), cos(h)) * c.vx + Vector2(-cos(h), sin(h)) * (c.vd + c.slide)
	s.vel = wv / POS
	s.v_long = s.vel.dot(Vector2(sin(th), cos(th))); s.v_lat = s.vel.dot(Vector2(cos(th), -sin(th)))
	s.yaw = 0.0 if first else clampf(rad_to_deg((th - s.prev_heading) * CarModel.TICK / POS) / CarModel.YAW_UNIT, -CarModel.YAW_MAX, CarModel.YAW_MAX)
	c.place_yaw = s.yaw
	s.brake_pos = 40 if c.brake else 0
	s.timer_ticks += 1
	if first:
		s.prev_pos = s.pos; s.prev_heading = s.heading; s.prev_height = s.height; s.prev_road_height = s.road_height
		s.prev_pitch = s.pitch; s.prev_roll = s.roll

## The plan a traffic car publishes for the racers' AI (docs/TRAFFIC.md "The published plan"; design
## docs/AI_RACECRAFT_DESIGN.md 14.14): its own driving model (_drive: _perceive, the offset reset of _decide, _pass_tick,
## _lane_tick, the lateral move, IDM) rolled ahead over the AI's horizon (AiTactics.STEPS x STEP_T, PLAN_SUB model steps
## each) from its state now, with its decisions frozen: no new lane change, pass or yield starts; one in progress goes
## on, and so does what it has decided on: braking for a car ahead or a racer coming at it, evading to its right,
## slowing while shaken, a pass and its return. Every other road user as it is now: a racer keeps its speed along the
## road, its lateral place and its lateral speed (traffic perceives it so each tick: where it is, plus that speed to
## where they meet); another traffic car keeps its speed and moves to the lateral it steers to. So the plan is "what
## this car will do if the racers go on as they are", not a guess of what they will do: a racer that changes its line
## changes the traffic's next plan (the AI plans from the traffic's plan, the traffic reacts to the AI's place).
## Rolled when an AI asks, once per tick and car (cached: plan_tick); false for a wreck (its body, not a plan).
const PLAN_SUB := 2                # model steps per AiTactics.STEP_T in the plan's roll (numerical)

func plan(c: TrafficCar) -> bool:
	if c.racer or c.state == TrafficCar.State.WRECK or road == null: return false
	if c.plan_tick == _ticks: return true
	var steps := AiTactics.STEPS
	var dt := AiTactics.STEP_T / float(PLAN_SUB)
	var hor := AiTactics.HORIZON_T
	# the others within reach of the horizon (in c's direction: ahead within LOOK at some time, or catching it up)
	var n_x := PackedFloat32Array(); var n_vx := PackedFloat32Array(); var n_d := PackedFloat32Array()
	var n_tg := PackedFloat32Array(); var n_vd := PackedFloat32Array(); var n_hw := PackedFloat32Array()
	var n_hl := PackedFloat32Array(); var n_st := PackedByteArray(); var n_is := PackedByteArray(); var n_rc := PackedByteArray()
	var vmine := maxf(c.v, c.pass_v) + IDM_A * hor
	for o: TrafficCar in objs:
		if o == c: continue
		var a := (o.x - c.x) * c.dir
		if a > LOOK + c.hl + o.hl + hor * (absf(o.vx) + vmine) or a < -c.hl - o.hl - hor * maxf(o.vx * c.dir, 0.0): continue
		n_x.append(o.x); n_vx.append(o.vx); n_d.append(o.d); n_vd.append(o.vd); n_hw.append(o.hw); n_hl.append(o.hl)
		n_tg.append(o.d if o.racer or o.state == TrafficCar.State.WRECK else o.tgt_d)
		n_st.append(1 if o.is_static() or (o.racer and o.v < STAND_V) else 0)
		n_is.append(1 if o.is_static() else 0)
		n_rc.append(1 if o.racer else 0)
	var nn := n_x.size()
	var ox := PackedFloat32Array(); ox.resize(nn)        # the others' places at the model's time
	var od := PackedFloat32Array(); od.resize(nn)
	# c's state (the fields _drive changes), copied
	var x := c.x; var d := c.d; var v := c.v; var vd := c.vd; var slide := c.slide; var seg := c.seg
	var lane := c.lane; var lane_to := c.lane_to; var sig_wait := c.sig_wait; var offset := c.offset; var tgt_d := c.tgt_d
	var shaken_t := c.shaken_t; var yield_t := c.yield_t; var decide_t := c.decide_t
	var passing_st := c.state == TrafficCar.State.PASS
	var pass_back := c.pass_back; var pass_abort := c.pass_abort; var pass_v := c.pass_v
	var pt := c.pass_tgt
	var lead_on := c.lead != null and c.lead.vx * c.dir < -1.0  # its leader comes at it (_decide's offset reset)
	c.plan_x.resize(steps + 1); c.plan_d.resize(steps + 1); c.plan_vx.resize(steps + 1)
	c.plan_x[0] = x; c.plan_d[0] = d; c.plan_vx[0] = v * c.dir
	var t := 0.0
	for k in range(1, steps * PLAN_SUB + 1):
		for j in nn:
			ox[j] = n_x[j] + n_vx[j] * t
			od[j] = n_d[j] if n_rc[j] == 1 else move_toward(n_d[j], n_tg[j], LAT_V * t)
		var ptx := (pt.x + pt.vx * t) if pt != null else 0.0
		yield_t = maxf(yield_t - dt, 0.0)
		if shaken_t > 0.0: shaken_t = maxf(shaken_t - dt, 0.0)
		# _perceive
		var v0 := c.factor * _ant_at(c.dir, seg, x)
		if yield_t > 0.0 and _kind(lane + c.dir, seg) != c.dir: v0 *= YIELD_SLOW
		if passing_st and not pass_back: v0 = pass_v
		if passing_st and pass_abort and pt != null: v0 = minf(v0, maxf(pt.vx * c.dir - 3.0, 0.0))
		var l1 := _plan_lead(c, x, d, d, ox, od, n_hw, n_hl)
		var o := int(l1.x); var g := l1.y
		var passing := passing_st and sig_wait <= 0.0 and not pass_abort
		if passing:
			if o >= 0 and (g > 10.0 or n_vx[o] * c.dir < -0.5) and n_is[o] == 0: o = -1; g = INF
			if not pass_back:
				var l3 := _plan_lead(c, x, tgt_d, tgt_d, ox, od, n_hw, n_hl)
				var o3 := int(l3.x)
				if o3 >= 0 and (n_vx[o3] * c.dir > -0.5 or n_is[o3] == 1) and l3.y < g: o = o3; g = l3.y
		if absf(tgt_d - d) > 0.3 and not (passing and not pass_back):
			var l2 := _plan_lead(c, x, d, tgt_d, ox, od, n_hw, n_hl)
			if l2.x >= 0.0 and l2.y < g: o = int(l2.x); g = l2.y
		if shaken_t > 0.0 and o >= 0 and g < 0.0: o = -1; g = INF
		var head_on := o >= 0 and n_vx[o] * c.dir < -1.0 and n_is[o] == 0
		var ttc_h := 0.0
		if head_on:
			ttc_h = g / maxf(v - n_vx[o] * c.dir, 0.1)
			var meet := od[o] + n_vd[o] * minf(ttc_h, 2.0)
			if absf(meet - d) >= n_hw[o] + c.hw: o = -1; g = INF
		var shaken := shaken_t > 0.0
		var v0f := maxf(v0, v) if shaken else v0
		var a := idm(v, v0f, INF, 0.0)
		if o >= 0:
			var vl := n_vx[o] * c.dir
			if n_st[o] == 1:
				a = idm(v, v0f, g, vl, GO_S0, GO_T) if absf(od[o] - tgt_d) >= n_hw[o] + c.hw + LAT_MARGIN else idm(v, v0f, g, vl, S0_STATIC)
			else: a = idm(v, v0f, g, vl)
		var ln := lane if lane_to < 0 else lane_to
		var run := _run(ln, c.dir, seg, x) if not passing_st else INF
		if run < LOOK: a = minf(a, idm(v, v0f, maxf(run - c.hl, 0.05), 0.0, S0_STATIC))
		if shaken:
			var vs := SHAKE_SLOW * v0
			a = minf(a, -SHAKE_DECEL if v > vs else idm(v, vs, INF, 0.0))
		lead_on = o >= 0 and n_vx[o] * c.dir < -1.0
		if head_on and ttc_h < EVADE_TTC: offset = _room_right_at(c, lane, seg, x, EVADE_SHIFT)
		# _decide: only what keeps a decision going (back to the lane centre once nothing comes at it; yielding)
		decide_t -= dt
		if decide_t <= 0.0:
			decide_t = DECIDE_T
			if yield_t <= 0.0 and not passing_st and absf(offset) > 0.0 and not lead_on: offset = 0.0
			if not passing_st and lane_to < 0 and not shaken and yield_t > 0.0 and _kind(lane + c.dir, seg) != c.dir:
				offset = _room_right_at(c, lane, seg, x, YIELD_SHIFT)
		# _pass_tick
		if passing_st:
			if pt == null or (pt.shell.track != road and not pt.racer) or _kind(c.pass_home, seg) != c.dir: pass_back = true
			if sig_wait > 0.0:
				sig_wait -= dt
				tgt_d = _lane_d(c.pass_home, seg, x)
				if pt != null and not pt.is_static() and pt.vx * c.dir > v + 2.0:
					passing_st = false; lane = c.pass_home; lane_to = -1; sig_wait = 0.0; pt = null
			else:
				if not pass_back and pt != null:
					var ahead_of := (x - ptx) * c.dir
					var vt := maxf(pt.vx * c.dir, 0.0)
					if ahead_of - c.hl - pt.hl >= RETURN_GAP + 0.2 * vt: pass_back = true
					else:
						var dp := _lane_d(c.pass_lane, seg, x)
						var rel := -ahead_of + c.hl + pt.hl + RETURN_GAP + 0.2 * vt
						var tt := 1.5 + rel / maxf(v - vt, 0.5)
						var best := INF; var bo := -1
						for j in nn:
							var aj := (ox[j] - x) * c.dir
							if aj <= 0.0 or aj > 900.0 or aj >= best: continue
							if absf(od[j] - dp) >= n_hw[j] + c.hw + LAT_MARGIN or n_vx[j] * c.dir >= -0.5: continue
							best = aj; bo = j
						if bo >= 0 and best - c.hl - n_hl[bo] < v * tt - n_vx[bo] * c.dir * tt + PASS_SAFE * 0.3:
							if ahead_of < 0.0: pass_back = true; pass_abort = true
							else: pass_v = maxf(pass_v, minf(v + 3.0, PASS_OVER * 1.2 * limit_w(x)))
				if pass_back:
					tgt_d = _lane_d(c.pass_home, seg, x)
					if pass_abort and pt != null and (ptx - x) * c.dir - c.hl - pt.hl < 2.0: tgt_d = _lane_d(c.pass_lane, seg, x)
					if absf(d - _lane_d(c.pass_home, seg, x)) < 0.2:
						passing_st = false; lane = c.pass_home; lane_to = -1; sig_wait = 0.0; pt = null
				else: tgt_d = _lane_d(c.pass_lane, seg, x)
		# _lane_tick
		if not passing_st:
			if lane_to >= 0:
				if sig_wait > 0.0:
					sig_wait -= dt
					tgt_d = _lane_d(lane, seg, x) + offset
				elif _kind(lane_to, seg) != c.dir: lane_to = -1; tgt_d = _lane_d(lane, seg, x)
				else:
					tgt_d = _lane_d(lane_to, seg, x)
					if absf(d - tgt_d) < 0.15: lane = lane_to; lane_to = -1
			else: tgt_d = _lane_d(lane, seg, x) + offset
		# the lateral move, the slide of a hit, the speed and the place (as _drive)
		var err := tgt_d - d
		var vmax := minf(LAT_V, v * STEER_TAN)
		var want := signf(err) * minf(vmax, sqrt(2.0 * LAT_ACC * absf(err)))
		vd = clampf(move_toward(vd, want, LAT_ACC * dt), -vmax, vmax)
		d += (vd + slide) * dt
		if slide != 0.0:
			slide = move_toward(slide, 0.0, SHAKE_GRIP * dt)
			if slide == 0.0 and shaken_t > 0.0 and not passing_st:
				var bd := INF
				for j in nl[seg]:
					if _kind(j, seg) != c.dir: continue
					var dd := absf(_lane_d(j, seg, x) - d)
					if dd < bd: bd = dd; lane = j
				tgt_d = _lane_d(lane, seg, x)
		v = maxf(v + a * dt, 0.0)
		if v < STAND_V and a <= 0.0: v = 0.0
		x += v * c.dir * dt / maxf(1.0 + kr[seg] * d, 0.5)
		seg = _seg_from(seg, x)
		t += dt
		if k % PLAN_SUB == 0:
			@warning_ignore("integer_division")
			var s := k / PLAN_SUB
			c.plan_x[s] = x; c.plan_d[s] = d; c.plan_vx[s] = v * c.dir
	c.plan_tick = _ticks
	return true

## The anticipated limit (world m/s) of direction `dir` at x (node i): _v0 without the car's factor.
func _ant_at(dir: int, i: int, x: float) -> float:
	var u := clampf((x - cs[i]) / slen[i], 0.0, 1.0)
	var a := ant_f if dir > 0 else ant_b
	return lerpf(a[i], a[mini(i + 1, a.size() - 1)], u)

## _room_right for car c in lane `lane` at x (node i).
func _room_right_at(c: TrafficCar, lane: int, i: int, x: float, want: float) -> float:
	var centre := _lane_d(lane, i, x)
	if c.dir > 0: return clampf(road.verge_r[i] - c.hw - 0.3 - centre, 0.0, want)
	return -clampf(centre - (-road.verge_l[i]) - c.hw - 0.3, 0.0, want)

## _leader_at in the plan's roll: the nearest of the others (their places ox / od at the model's time) ahead of c at x
## whose side overlaps the band y ... y2; Vector2(index or -1, gap).
func _plan_lead(c: TrafficCar, x: float, y: float, y2: float, ox: PackedFloat32Array, od: PackedFloat32Array,
		hw: PackedFloat32Array, hl: PackedFloat32Array) -> Vector2:
	var lo_d := minf(y, y2); var hi_d := maxf(y, y2)
	var best := -1; var bg := INF
	for j in ox.size():
		var a := (ox[j] - x) * c.dir
		if a <= 0.0: continue
		var g := a - c.hl - hl[j]
		if g > LOOK or g >= bg: continue
		if _band_off(od[j], lo_d, hi_d) < hw[j] + c.hw + LAT_MARGIN: best = j; bg = g
	return Vector2(best, bg)

## Racecraft's view (ai_tactics.gd): `base` (the race's other cars) plus the traffic within `behind` ... `ahead` nodes of
## node `seg`, the traffic marked as such (hard cars; AiTactics.Kind.TRAFFIC) and the TrafficCar behind each shell with
## this manager (`tcars`, `traffic`: the AI predicts a traffic car from its plan, plan()). Without active traffic: `base`
## alone.
func ai_view(rc: AiTactics, base: Array, seg: int, behind := 16, ahead := 110) -> void:
	if not active or cars.is_empty():
		rc.others = base
		if not rc.kinds.is_empty(): rc.kinds = {}; rc.tcars = {}
		return
	var out := base.duplicate()
	var k := {}; var tc := {}
	for c: TrafficCar in cars:
		var ds := c.shell.segment - seg
		if ds >= -behind and ds <= ahead:
			out.append(c.shell); k[c.shell] = AiTactics.Kind.TRAFFIC; tc[c.shell] = c
	rc.others = out; rc.kinds = k; rc.tcars = tc; rc.traffic = self

## The traffic shells car_collision.gd checks this tick: those within 4 nodes of a racer (traffic among itself does not
## touch: it keeps its gaps), every wreck near a racer too.
func collide_cars(racers: Array) -> Array:
	var out: Array = []
	if not active: return out
	for c: TrafficCar in cars:
		for p: TrafficCar in proxies.values():
			if absi(c.shell.segment - p.shell.segment) <= 4: out.append(c.shell); break
	return out

## After the collisions of a tick: a driving traffic car in a crash-level contact (car_collision.gd's `crash`: its crash
## kick) becomes a wreck; any other contact moves it by what the collision did to its shell (_take_hit), from HIT_J on it
## is shaken (or a wreck after all, see there). All of a car's contacts of the tick at once (the shell holds their sum).
func after_collisions(events: Array) -> void:
	if not active or events.is_empty(): return
	var hit := {}                      # TrafficCar -> [impulse of the tick, crash]
	for e: Dictionary in events:
		for s: CarModel in [e.a, e.b]:
			for c: TrafficCar in cars:
				if c.shell != s: continue
				if c.state == TrafficCar.State.WRECK:
					# a frozen wreck touched too lightly to move it stays at exactly zero velocity (as its next tick would make it)
					if c.frozen and s.crash.vel.length_squared() < 0.04 and s.crash.w.length_squared() < 0.04: _freeze(c)
				else:
					var h: Array = hit.get_or_add(c, [0.0, false])
					h[0] = float(h[0]) + float(e.j); h[1] = bool(h[1]) or bool(e.crash)
				break
	for c: TrafficCar in hit:
		if bool(hit[c][1]): make_wreck(c)
		else: _take_hit(c, float(hit[c][0]))

## A contact below the crash level: the car takes what car_collision.gd did to its shell (the position correction, the
## impulse's velocity and yaw change) into its road state: its speed along its direction (not below 0), a lateral slide
## (fading at SHAKE_GRIP) and a heading disturbance (springing back at SHAKE_YAW_W); never ignored (that made it a wall
## of infinite mass for the racer). From HIT_J on it is shaken (SHAKE_T after the last such hit: hazard lights, slowing,
## no lane change or pass; a lane change is called off, a pass aborted, its lane = the nearest one of its direction), and
## a wreck after all when pushed off the road or when its impulses since the first hit add up to the crash level (a
## racer pushing it on and on).
func _take_hit(c: TrafficCar, j: float) -> void:
	var s := c.shell
	var i := c.seg
	var u := clampf((c.x - cs[i]) / slen[i], 0.0, 1.0)
	var h := lerp_angle(road.heading[i], road.heading[road.node(i + 1)], u)
	var fw := Vector2(sin(h), cos(h)); var rt := Vector2(-cos(h), sin(h))
	var dp := s.pos - world(c.x, c.d, i)
	c.x += dp.dot(fw) / maxf(1.0 + kr[i] * c.d, 0.5)
	c.d += dp.dot(rt)
	c.seg = _seg_from(i, c.x)
	var wv := s.vel * POS
	c.v = maxf(wv.dot(fw) * float(c.dir), 0.0); c.vx = c.v * c.dir
	c.slide = wv.dot(rt) - c.vd
	c.yaw_w += deg_to_rad((s.yaw - c.place_yaw) * CarModel.YAW_UNIT) * POS
	if j < HIT_J and c.shaken_t <= 0.0: return
	c.shake_j += j
	if j >= HIT_J:
		if c.shaken_t <= 0.0: stats.shaken += 1
		c.shaken_t = SHAKE_T
		if c.state == TrafficCar.State.PASS:
			if c.sig_wait > 0.0: _end_pass(c, false)
			elif not c.pass_back: c.pass_back = true; c.pass_abort = true; c.indicator = 1
		if c.lane_to >= 0: c.lane_to = -1; c.indicator = 0; c.ovt_tgt = null
		c.offset = 0.0; c.yield_t = 0.0
		_settle(c)
	if _off_road(c): make_wreck(c, "off")
	elif c.shake_j > CarCollision.CRASH_IMPULSE: make_wreck(c, "pushed")

## A shaken car's lane: the nearest lane of its direction to where it is (not while it returns from a pass: that is the
## pass's own lane logic).
func _settle(c: TrafficCar) -> void:
	if c.state != TrafficCar.State.DRIVE: return
	var best := -1; var bd := INF
	for j in nl[c.seg]:
		if _kind(j, c.seg) != c.dir: continue
		var dd := absf(_lane_d(j, c.seg, c.x) - c.d)
		if dd < bd: bd = dd; best = j
	if best >= 0: c.lane = best
	c.tgt_d = _lane_d(c.lane, c.seg, c.x)

## Its centre past the road's edge (the verge) at its node.
func _off_road(c: TrafficCar) -> bool:
	return c.d > road.verge_r[c.seg] or c.d < -road.verge_l[c.seg]

## A traffic car becomes a wreck: from now on its crash body moves it (until it rests); hazard lights on. `why` (counted
## in stats): "" a crash-level hit (or a check's scene), "off" a shaken car pushed off the road, "spun", "pushed" (hit on
## and on).
func make_wreck(c: TrafficCar, why := "") -> void:
	var s := c.shell
	if c.state == TrafficCar.State.PASS: c.pass_tgt = null
	c.state = TrafficCar.State.WRECK
	c.hazard = true; c.indicator = 0; c.brake = false; c.horn_t = 0.0; c.lane_to = -1
	_engine_release(c)                       # a wreck is silent
	c.wreck_t = 0.0; c.frozen = false; c.rest_ticks = 0
	c.shaken_t = 0.0; c.slide = 0.0; c.yaw_off = 0.0; c.yaw_w = 0.0
	if not s.crashed:
		s._crash_body()
		s._crash_begin()
	stats.wrecks += 1
	if why != "": stats["wrecks_" + why] += 1

## One tick of a wreck: the crash body on the road plane and the crash walls (as the player's crash mode, car_model.gd
## _crash_tick, without its end: no driving on, no reset), at rest it is frozen until a hit moves it again.
func _wreck_tick(c: TrafficCar, dt: float) -> void:
	var s := c.shell
	c.wreck_t += dt
	c.v = 0.0; c.vx = 0.0; c.acc = 0.0
	s.prev_pos = s.pos; s.prev_heading = s.heading; s.prev_height = s.height; s.prev_pitch = s.pitch; s.prev_roll = s.roll
	s.prev_crash_basis = s.crash_basis; s.prev_crash_pos = s.crash_pos
	var cb := s.crash
	if c.frozen:
		if cb.vel.length_squared() < 0.04 and cb.w.length_squared() < 0.04:
			_freeze(c); _wreck_road(c); return
		c.frozen = false; c.rest_ticks = 0
	s.timer_ticks += 1
	var sg := road.track_segment(s.segment, s.pos)
	s.segment = sg; s.crash_seg = sg
	var f: Dictionary = s._crash_frame()
	var pt: Vector3 = f.pf; var rt: Vector3 = f.rf; var up: Vector3 = f.uf
	var ns := road.node(sg)
	cb.integrate()
	if (cb.pos - pt).dot(rt) > 0.0:
		var ex := CrashBody.WALL_EXTRA if road.fence_r[ns] == 0 or road.mode[ns] == 5 else CrashBody.WALL_EXTRA_FENCE
		cb.plane(-rt, CrashBody.wall_point(f, (roundi(road.barrier_r[ns] * 8.0) << 13) + roundi(ex * 65536.0)))
	else:
		var ex := CrashBody.WALL_EXTRA if road.fence_l[ns] == 0 or road.mode[ns] == 5 else CrashBody.WALL_EXTRA_FENCE
		cb.plane(rt, CrashBody.wall_point(f, -(roundi(road.barrier_l[ns] * 8.0) << 13) - roundi(ex * 65536.0)))
	if road.mode[ns] == 4: cb.plane(-up, pt + up * CrashBody.CEILING)
	cb.plane(up, pt)
	s._crash_angles()
	if absf(cb.vel.x) < CrashBody.REST_V and absf(cb.vel.y) < CrashBody.REST_V and absf(cb.vel.z) < CrashBody.REST_V \
			and absf(cb.w.x) < CrashBody.REST_W and absf(cb.w.y) < CrashBody.REST_W and absf(cb.w.z) < CrashBody.REST_W \
			and cb.dist < 0.2:
		cb.vel *= 0.5; cb.w *= 0.5
	var cp := CrashBody.from_body(cb.pos - cb.m1 * cb.half.y)
	s.pos = Vector2(cp.x, cp.z); s.height = cp.y
	var cv := CrashBody.from_body(cb.vel)
	s.vel = Vector2(cv.x, cv.z); s.vy = cv.y
	if (s.timer_ticks & 3) == 2: cb.orthonormalize()
	s.crash_basis = cb.reloaded_basis(); s.crash_pos = Vector3(s.pos.x, s.height, s.pos.y)
	# at rest: its speed on the road below STAND_V and hardly turning (the body keeps bouncing on the road plane by a few
	# cm/s and rocking, which never settles by itself: the reported velocity jittered around 0 with sign flips, and the
	# racers' AI took the wreck for oncoming one tick and not the next) -> frozen, velocity exactly 0
	if Vector2(cv.x, cv.z).length() * POS < STAND_V and cb.w.length() < WRECK_REST_W: c.rest_ticks += 1
	else: c.rest_ticks = 0
	if c.rest_ticks >= WRECK_REST_T * CarModel.TICK: _freeze(c)
	_wreck_road(c)

## A wreck comes to rest: its body and its shell report exactly zero velocity until a hit moves it again.
func _freeze(c: TrafficCar) -> void:
	var s := c.shell
	c.frozen = true; c.v = 0.0; c.vx = 0.0; c.vd = 0.0
	s.crash.vel = Vector3.ZERO; s.crash.w = Vector3.ZERO
	s.vel = Vector2.ZERO; s.vy = 0.0; s.v_long = 0.0; s.v_lat = 0.0; s.yaw = 0.0

## A wreck's road place and size from its body (other traffic goes round it).
func _wreck_road(c: TrafficCar) -> void:
	var s := c.shell
	var i := clampi(road.node(s.segment), 0, cs.size() - 2)
	c.x = cs[i] + road.along(i, s.pos); c.d = road.lateral(i, s.pos)
	c.seg = _seg_from(i, c.x)
	var hh := AiTactics._half(s, road)
	c.hw = hh.x; c.hl = hh.y

## The windows follow their racers: cars outside every window (or beyond the road's ends) leave where the player cannot see
## them, wrecks after WRECK_LIFE out of view; new cars flow in at the windows' open ends (an end inside another racer's
## window is closed: the road there is already populated).
func _window(dt: float) -> void:
	if me == null: return
	stats.windows_max = maxi(stats.windows_max, _spans(_racers).size())
	for c: TrafficCar in cars.duplicate():
		var out := not _in_windows(c.x)
		var end := c.x < x_min - 1.0 or c.x > x_max + 1.0
		if end and c.state != TrafficCar.State.WRECK:
			if _in_view(c.x, c.d): stats.end_in_view += 1
			stats.end_removed += 1
			_remove(c)
		elif (out or (c.state == TrafficCar.State.WRECK and c.wreck_t > WRECK_LIFE)) and not _in_view(c.x, c.d):
			if c.state == TrafficCar.State.WRECK: stats.wrecks_removed += 1
			_remove(c)
	if scripted: return
	# the streams flowing in at each racer's open window ends: relative to the window moving at its racer's speed
	for k in _racers.size():
		var p: TrafficCar = _racers[k]
		var open := [_edge_open(k, 0, p.x + WINDOW_AHEAD), _edge_open(k, 1, p.x - WINDOW_BEHIND)]
		for di in 2:
			var dir := 1 if di == 0 else -1
			if _density(dir) <= 0.0: continue
			for e in 2:
				var raw := p.x + WINDOW_AHEAD if e == 0 else p.x - WINDOW_BEHIND
				if not open[e]:
					p.edge_acc[di][e] = 0.0; p.edge_ref[di][e] = null
					continue
				var ex := clampf(raw, x_min, x_max)
				var vflow := limit_w(ex)
				var rate := (p.vx - dir * vflow) if e == 0 else (dir * vflow - p.vx)
				if rate <= 0.0: continue
				p.edge_acc[di][e] += rate * dt
				if p.edge_acc[di][e] >= p.edge_gap[di][e]:
					# a late spawn (the place was taken or in view) a little inwards, to keep the stream's gaps; not where the
					# window's end lies beyond the road's end (the road's end is no stream: a car comes in right there)
					var slip := minf(float(p.edge_acc[di][e]) - float(p.edge_gap[di][e]), EDGE_SLIP) if ex == raw else 0.0
					var x := ex - signf(ex - p.x) * slip
					if _in_view(x, 0.0): x = ex
					var c: TrafficCar = null
					var ref: TrafficCar = p.edge_ref[di][e]
					if ref != null and ref.serial != p.edge_ser[di][e]: ref = null
					if not _in_view(x, 0.0): c = _spawn_stream(x, dir, ref, p.edge_bunch[di][e], false)
					if c != null or p.edge_acc[di][e] > p.edge_gap[di][e] + 200.0:
						var g := _gap(dir, ex)
						p.edge_acc[di][e] = 0.0; p.edge_gap[di][e] = g.x; p.edge_bunch[di][e] = g.y > 0.0
						p.edge_ref[di][e] = c; p.edge_ser[di][e] = c.serial if c != null else -1

## Is end e (0 ahead, 1 behind) at x of racer k's window open, i.e. not inside another racer's window? (Two ends at the
## same place: the earlier racer's is open.)
func _edge_open(k: int, e: int, x: float) -> bool:
	for j in _racers.size():
		if j == k: continue
		var q: TrafficCar = _racers[j]
		var lo := q.x - WINDOW_BEHIND; var hi := q.x + WINDOW_AHEAD
		if e == 0:
			if lo <= x and (hi > x or (hi == x and j < k)): return false
		elif hi >= x and (lo < x or (lo == x and j < k)): return false
	return true

# --- drawing and sound (main.gd per drawn frame) ---

func _template(mdl: String) -> CarMesh:
	if not _templates.has(mdl):
		var t := CarMesh.create(mdl)
		if t != null: t.use_lamp_map(CarLights.traffic_data().get(mdl, {}))
		_templates[mdl] = t
	return _templates[mdl]

func _attach_node(c: TrafficCar) -> void:
	var pool: Array = _free_nodes.get(c.model, [])
	var n: Node3D = pool.pop_back() if not pool.is_empty() else null
	if n == null:
		var t := _template(c.model)
		n = Node3D.new(); n.name = "traffic_" + c.model
		if t != null:
			n.add_child(t.high.duplicate())
		else:
			var box := MeshInstance3D.new(); var bm := BoxMesh.new(); bm.size = Vector3(c.hw * 2.0, 1.4, c.hl * 2.0)
			box.mesh = bm; box.position.y = 0.7; n.add_child(box)
		add_child(n)
		if t != null:
			lights.make_rig(n, c.model, t)
			var wm := n.find_child("wheels_mesh", true, false)
			if wm != null: n.set_meta("wheels", wm)
	n.visible = true
	c.node = n
	c.wheel_st = Vector4(-1, 0, 0, 0)          # (not as the node's last car left it: set by the next draw)

## Places every drawn car (interpolated between ticks with `k_acc`, the player's tick accumulator) and plays the honks.
## Cars outside the player's window are not drawn (their models go back to the pool). `dt` the drawn frame's s.
func place(k_acc: float, dt := 1.0 / 60.0) -> void:
	if not active: return
	for c: TrafficCar in cars:
		var s := c.shell
		s._acc = k_acc
		if me != null and (c.x < me.x - WINDOW_BEHIND or c.x > me.x + WINDOW_AHEAD):
			if c.node != null: _release_node(c)
			continue
		if c.node == null:
			if draw: _attach_node(c)
			else: continue
		var rp := s.render_pos()
		c.node.position = Vector3(rp.x, s.render_height(), rp.y)
		c.node.basis = s.render_basis(s.render_heading())
		TrafficWheels.draw(c, s.render_k(), dt, cam_eye)
	_horns()
	_engines()

func _horns() -> void:
	if DisplayServer.get_name() == "headless": return
	if _voices.is_empty():
		for k in HORN_VOICES:
			# Godot fades by (1 - d / max_distance) itself with the attenuation off: the game's linear 32 m law
			var p := AudioStreamPlayer3D.new(); p.bus = SoundBuses.OPPONENT_FX
			p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
			p.max_distance = HORN_RANGE; p.max_db = CarSound.OPP_MAX_DB
			p.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_IDLE_STEP if CarSound.DOPPLER \
					else AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED
			add_child(p); _voices.append(p); _voice_car.append(null)
	var bank := SoundLogic.COLL_BANK_TR7 if road != null and CarModel.track_number_of(road.track_name) == SoundLogic.TRACK_TR7 \
			else SoundLogic.COLL_BANK
	if bank != _horn_bank:
		for k in _voices.size(): (_voices[k] as AudioStreamPlayer3D).stop(); _voice_car[k] = null
		_horn_bank = bank; _horn_slots = {}
		if SoundLogic.read_bank(bank, _horn_slots) != "" or not _horn_slots.has(HORN_SLOT): _horn_slots = {}
	if _horn_slots.is_empty(): return
	var e: Variant = CarSound.ear(self)
	if e == null: return
	var ear: Vector3 = e
	var want: Array = []
	for c: TrafficCar in cars:
		if c.horn_t > 0.0 and c.node != null and c.node.global_position.distance_to(ear) < HORN_RANGE: want.append(c)
	want.sort_custom(func(a: TrafficCar, b: TrafficCar) -> bool:
		return a.node.global_position.distance_squared_to(ear) < b.node.global_position.distance_squared_to(ear))
	if want.size() > HORN_VOICES: want.resize(HORN_VOICES)
	for k in _voices.size():
		var c: TrafficCar = _voice_car[k]
		if c != null and not want.has(c): (_voices[k] as AudioStreamPlayer3D).stop(); _voice_car[k] = null
	for c: TrafficCar in want:
		var k := _voice_car.find(c)
		if k < 0:
			k = _voice_car.find(null)
			if k < 0: continue
			var sl: Dictionary = _horn_slots[HORN_SLOT]
			var p: AudioStreamPlayer3D = _voices[k]
			p.stream = sl.stream
			p.pitch_scale = SoundLogic.pitch_scale(HORN_PITCH[c.horn_kind], int(sl.meta.get("pitch_range", 0)),
					float(sl.meta.get("detune", 0)))
			var ldb := linear_to_db(float(sl.meta.get("volume", 127)) / 127.0)
			p.volume_db = maxf(ldb - SoundBuses.PAN_LAW_DB, -80.0)   # the pan law undone, as on every opponent voice
			p.play(); _voice_car[k] = c
		var pl: AudioStreamPlayer3D = _voices[k]
		pl.global_position = c.node.global_position + Vector3.UP * 0.8

## The game's pause (main.gd set_paused): every honk held where it is, resumed on `on` = false.
func set_paused(on: bool) -> void:
	_held = on
	for p: AudioStreamPlayer3D in _voices: p.stream_paused = on
	for p: AudioStreamPlayer3D in _eng_players: p.stream_paused = on

# --- engine sound (ENGINE_*; docs/TRAFFIC.md "Engine sound") ---

## The engine voices' cars anew for a listener at `ear` (world): the ENGINE_VOICES nearest driving cars within
## ENGINE_RANGE (a car that has a voice counts ENGINE_KEEP m nearer, so two cars at about the same distance do not swap
## it back and forth). A car that drops out loses its voice; a new one gets a free voice and its gear from its speed.
## Allocates nothing (fixed-size lists). Runs headless too (the checks); the voices themselves are _engines()'.
## Returns how many cars have a voice.
func engine_pick(ear: Vector3) -> int:
	_pick_c.fill(null); _pick_d.fill(INF)
	var last := ENGINE_VOICES - 1
	for c: TrafficCar in cars:
		if c.state == TrafficCar.State.WRECK or (draw and c.node == null): continue
		var dd := _engine_pos(c).distance_to(ear)
		if dd >= ENGINE_RANGE: continue
		var sc := dd - (ENGINE_KEEP if c.eng_voice >= 0 else 0.0)
		if sc >= _pick_d[last]: continue
		var k := last
		while k > 0 and _pick_d[k - 1] > sc:
			_pick_d[k] = _pick_d[k - 1]; _pick_c[k] = _pick_c[k - 1]; k -= 1
		_pick_d[k] = sc; _pick_c[k] = c
	for k in ENGINE_VOICES:
		var o: TrafficCar = eng_car[k]
		if o != null and not _pick_c.has(o): _engine_release(o)
	var n := 0
	for c: TrafficCar in _pick_c:
		if c == null: continue
		n += 1
		if c.eng_voice >= 0: continue
		var k := eng_car.find(null)
		if k < 0: continue
		eng_car[k] = c; c.eng_voice = k
		c.eng_gear = engine_gear(c.v); c.eng_rpm = engine_rpm(c.v, c.eng_gear); c.eng_load = 0.5
	return n

## One tick of the voiced cars' virtual drivetrain: gear (engine_shift), rpm eased towards the gear's at ENGINE_RPM_RATE,
## load (0 braking, 0.5 cruising, 1 accelerating: from its acceleration) eased at ENGINE_LOAD_RATE.
func engine_tick(dt: float) -> void:
	for c: TrafficCar in eng_car:
		if c == null: continue
		c.eng_gear = engine_shift(c.v, c.eng_gear)
		c.eng_rpm = move_toward(c.eng_rpm, engine_rpm(c.v, c.eng_gear), ENGINE_RPM_RATE * dt)
		c.eng_load = move_toward(c.eng_load, clampf(0.5 + 0.5 * c.acc / ENGINE_LOAD_ACC, 0.0, 1.0), ENGINE_LOAD_RATE * dt)

## Its engine voice freed (out of range, a wreck, out of the window, despawned).
func _engine_release(c: TrafficCar) -> void:
	var k := c.eng_voice
	if k < 0: return
	c.eng_voice = -1
	if eng_car[k] == c: eng_car[k] = null
	if k < _eng_players.size(): (_eng_players[k] as AudioStreamPlayer3D).stop()

## Where a car is (world): its drawn model, else (headless checks) its shell's drawn place.
func _engine_pos(c: TrafficCar) -> Vector3:
	if c.node != null and c.node.is_inside_tree(): return c.node.global_position
	var rp := c.shell.render_pos()
	return Vector3(rp.x, c.shell.render_height(), rp.y)

## The virtual gear at speed `v` (m/s) without a history: the lowest whose rpm is not above ENGINE_UP_RPM.
static func engine_gear(v: float) -> int:
	for g in ENGINE_GEARS.size():
		if v * float(ENGINE_GEARS[g]) <= ENGINE_UP_RPM: return g
	return ENGINE_GEARS.size() - 1

## The gear after gear `g` at speed `v`: up above ENGINE_UP_RPM, down below ENGINE_DOWN_RPM (ENGINE_UP_RPM x the next
## gear's / this gear's ENGINE_GEARS value must stay above ENGINE_DOWN_RPM, else it hunts between two gears).
static func engine_shift(v: float, g: int) -> int:
	var rpm := v * float(ENGINE_GEARS[g])
	if g < ENGINE_GEARS.size() - 1 and rpm > ENGINE_UP_RPM: return g + 1
	if g > 0 and rpm < ENGINE_DOWN_RPM: return g - 1
	return g

## The rpm in gear `g` at speed `v` (m/s): idle at least, ENGINE_MAX_RPM at most.
static func engine_rpm(v: float, g: int) -> float:
	return clampf(v * float(ENGINE_GEARS[g]), ENGINE_IDLE_RPM, ENGINE_MAX_RPM)

## The voice's rate at `rpm` for model `mdl` (ENGINE_RATE_IDLE ... ENGINE_RATE_UP x its group's ENGINE_PITCH_*).
static func engine_rate(rpm: float, mdl: String) -> float:
	var r := lerpf(ENGINE_RATE_IDLE, ENGINE_RATE_UP, (rpm - ENGINE_IDLE_RPM) / (ENGINE_UP_RPM - ENGINE_IDLE_RPM))
	return r * (ENGINE_PITCH_VIPER if ENGINE_VIPER_MODELS.has(mdl) else ENGINE_PITCH_VETTE)

## The engine bank of model `mdl`.
static func engine_bank(mdl: String) -> String:
	return ENGINE_BANK_VIPER if ENGINE_VIPER_MODELS.has(mdl) else ENGINE_BANK_VETTE

## The voice's level before the distance law (dB): ENGINE_DB, the rpm term (ENGINE_IDLE_DB at idle) and the load term.
static func engine_db(rpm: float, load: float) -> float:
	var f := clampf((rpm - ENGINE_IDLE_RPM) / (ENGINE_UP_RPM - ENGINE_IDLE_RPM), 0.0, 1.0)
	return ENGINE_DB + (1.0 - f) * ENGINE_IDLE_DB + (1.0 - load) * ENGINE_COAST_DB

## Per drawn frame: the engine voices (not headless, not while the game is paused). One AudioStreamPlayer3D per voice
## on the Opponent Engine bus (its slider and the cabin filter), the opponents' distance law and high shelf (CarSound),
## Doppler like the horns.
func _engines() -> void:
	if DisplayServer.get_name() == "headless" or _held: return
	if not _eng_loaded:
		_eng_loaded = true
		for b: String in [ENGINE_BANK_VIPER, ENGINE_BANK_VETTE]:
			var sl := {}
			if SoundLogic.read_bank(b, sl) == "" and sl.has(ENGINE_SLOT): _eng_slots[b] = sl[ENGINE_SLOT]
	if _eng_slots.is_empty(): return
	if _eng_players.is_empty():
		for k in ENGINE_VOICES:
			var p := AudioStreamPlayer3D.new(); p.bus = SoundBuses.OPPONENT_ENGINE
			p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED     # the law is CarSound.opponent_db
			p.max_distance = CarSound.OPP_MAX_DISTANCE; p.max_db = CarSound.OPP_MAX_DB
			p.attenuation_filter_cutoff_hz = CarSound.FILTER_CUTOFF_HZ
			add_child(p); _eng_players.append(p)
	var e: Variant = CarSound.ear(self)
	if e == null: return
	var ear: Vector3 = e
	engine_pick(ear)
	for k in ENGINE_VOICES:
		var c: TrafficCar = eng_car[k]
		if c == null: continue
		var b := engine_bank(c.model)
		if not _eng_slots.has(b): continue
		var sl: Dictionary = _eng_slots[b]
		var m: Dictionary = sl.meta
		var p: AudioStreamPlayer3D = _eng_players[k]
		p.global_position = _engine_pos(c) + Vector3.UP * ENGINE_Y
		if not p.playing or p.stream != sl.stream:
			p.stream = sl.stream
			# set anew: resets Godot's velocity tracker, so the jump from the voice's last car is no Doppler sweep
			p.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_IDLE_STEP if CarSound.DOPPLER \
					else AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED
			# a random place in the loop: two cars of a group never play in phase
			p.play(randf() * float(m.get("samples", 0)) / float(m.get("rate", 16000)))
		p.pitch_scale = engine_rate(c.eng_rpm, c.model) * SoundLogic.pitch_scale(64, int(m.get("pitch_range", 0)),
				float(m.get("detune", 0)))
		var d := p.global_position.distance_to(ear)
		var fade := clampf((ENGINE_RANGE - d) / ENGINE_FADE, 0.0, 1.0)
		var ldb := linear_to_db(float(m.get("volume", 127)) / 127.0) + engine_db(c.eng_rpm, c.eng_load)
		p.volume_db = maxf(CarSound.opponent_db(ldb, d) + CarSound.view_db + CarSound.field_db
				+ linear_to_db(maxf(fade, 1e-4)), -80.0)
		# the high shelf by distance alone, as CarSound._out
		var g := CarSound.opponent_distance_gain(d)
		var mm := minf(1.0, db_to_linear(p.volume_db) * maxf(0.0, 1.0 - d / p.max_distance))
		p.attenuation_filter_db = clampf(CarSound.OPP_FILTER_DB * (1.0 - g) / (1.0 - mm), -80.0, 0.0) if mm < 0.9999 else 0.0

## Debug map entries (debug_map.gd kind "traffic").
func map_entries() -> Array:
	var out: Array = []
	for c: TrafficCar in cars: out.append({"car": c.shell, "kind": "traffic"})
	return out

## The F3 text's line.
func text() -> String:
	if not active: return "Traffic: off"
	return "Traffic %.1f + %.1f oncoming per km: %d cars in %d windows, %.2f ms per tick (max %.2f); lane changes %d, overtakes %d, passes %d (aborted %d), go-arounds %d, honks %d, shaken %d, wrecks %d; %s" % [
		density_own, _density(-1), cars.size(), _spans(_racers).size(), usec / 1000.0, usec_max / 1000.0, stats.lane_changes, stats.overtakes, stats.passes,
		stats.aborts, stats.go_arounds, stats.horns, stats.shaken, stats.wrecks, lights.text()]

## Car materials and the coat's sun (main.gd forwards the scene's changes to the shared templates).
func apply_sky() -> void:
	for t: CarMesh in _templates.values():
		if t != null: t.apply_sky()

func set_daylight(dl: float) -> void:
	for t: CarMesh in _templates.values():
		if t != null: t.set_daylight(dl)

func _exit_tree() -> void:
	for t: CarMesh in _templates.values():
		if t != null: t.free()                    # the templates are not in the tree
	_templates.clear()

## The racers' window ends hold traffic cars and the cars their leaders (racers' proxies too): the cycles cut when the
## manager goes, else the RefCounted cars would leak.
func _notification(what: int) -> void:
	if what != NOTIFICATION_PREDELETE: return
	for p: TrafficCar in proxies.values():
		p.edge_ref = [[null, null], [null, null]]; p.lead = null
	for c: TrafficCar in cars + _pool:
		c.lead = null; c.pass_tgt = null; c.ovt_tgt = null
