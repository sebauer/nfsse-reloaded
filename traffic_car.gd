## One road user as the traffic manager (traffic.gd) sees it: a traffic car (its own state, driven kinematically
## along the lanes) or a proxy of a racer (the player, an opponent: only its place and speed in road coordinates, filled
## from its CarModel every tick). docs/TRAFFIC.md.
##
## Road coordinates: x = metres along the road's node line from node 0 (Traffic.cs), d = metres right of the node
## line. Speeds are world speeds (m/s of real motion; a car's speed value, CarModel.v_long, moves it POS_SCALE = 1.25
## times as far, so the speedometer shows world speed / 1.25). A traffic car's `shell` is a CarModel that never runs
## its physics: Traffic writes its place, heading and velocity every tick, so car_collision.gd, the racers' AI and the
## drawing see it like any car. A contact moves it by its impulse; a light hit shakes it (it slows, hazard lights,
## back into its lane), a crash-level one turns it into a wreck: the shell's crash body (crash_body.gd) moves it from
## then on, and it stays where it comes to rest.
class_name TrafficCar
extends RefCounted

enum State { DRIVE, PASS, WRECK }

var shell := CarModel.new()        # the car the rest of the game sees (collisions, AI, drawing)
var racer := false                 # a proxy of a racer (player / opponent): `shell` is that racer's own CarModel
var model := ""                    # traffic model name (cars/model/<NAME>)
var horn_kind := 0                 # its model's .PDN horn kind (Traffic.HORN_KIND): the honk's pitch (Traffic.HORN_PITCH)
var state := State.DRIVE
var dir := 1                       # +1: drives towards higher nodes (the player's direction), -1: oncoming
var x := 0.0                       # m along the node line
var d := 0.0                       # m right of the node line
var v := 0.0                       # world speed along its direction (>= 0; racers: |speed along the road|)
var vx := 0.0                      # signed world speed along +x (dir x v for traffic)
var vd := 0.0                      # lateral speed (m/s, + = right)
var acc := 0.0                     # longitudinal acceleration of the last update (m/s^2, world)
var hw := 0.95                     # half width across / half length along the road (m)
var hl := 2.2
var seg := 0                       # node index of x (cs[seg] <= x < cs[seg + 1])
var idx := 0                       # place in the manager's list sorted by x (this tick)
var serial := 0                    # spawn number (the manager counts; a pooled TrafficCar gets a new one per spawn)
var factor := 1.0                  # its desired speed = factor x the local limit (Traffic.SPEED_SPREAD)
var lane := 0                      # home lane (index from the left edge, Traffic._lane_d)
var lane_to := -1                  # lane it changes to (-1: none)
var offset := 0.0                  # extra lateral offset within the lane (yielding, evading; m, + = right)
var tgt_d := 0.0                   # the lateral it steers to (lane centre + offset)
var sig_wait := 0.0                # s the indicator shows before the lateral move starts
var decide_t := 0.0                # s to the next lane / pass decision
var phase := 0                     # far cars: the tick phase of their slow updates
# pass on the oncoming lane (State.PASS)
var pass_tgt: TrafficCar = null    # the car (front of the platoon) it passes
var pass_lane := -1
var pass_home := -1
var pass_v := 0.0                  # its speed while passing (world)
var pass_back := false             # returning (done or aborted)
var pass_abort := false
var pass_cool := 0.0               # s before it considers another pass
var pass_11 := false               # the pass started on a road with one lane per direction
var go_around := false             # this pass goes round a standing car (slow, GO_V)
var ovt_tgt: TrafficCar = null     # after a lane change to the left: the car it was behind (an overtake if it gets ahead)
# what it shows (drawn by traffic_lights.gd) and what it says
var indicator := 0                 # -1 left, +1 right (in its own direction), 0 off
var hazard := false
var brake := false
var flash := false                 # headlight flash on this tick
var flash_t := 0.0                 # s of flashing left
var flash_done := false            # it has flashed at the player in this encounter (Traffic._flash_over ends it)
var horn_t := 0.0                  # s of the running honk
var horn_cool := 0.0               # s before the next honk
var yield_t := 0.0                 # s it keeps making room after the player's horn / flash from behind
var stand_t := 0.0                 # s standing (v < STAND_V)
var tail_t := 0.0                  # s the player has been tailgating it
var blocked := false               # standing for a blocker (a wreck, a standing racer) ahead in its lane
var lead: TrafficCar = null        # this tick's leader in its lane (null: none)
var lead_gap := INF
# racer proxies
var stat_t := 0.0                  # s the racer has stood (a standing racer counts as a blocker after Traffic.BLOCK_T)
# ... and the two ends of its traffic window (Traffic._window): per direction (0: +1, 1: -1) and end (0 ahead, 1 behind)
var edge_acc := [[0.0, 0.0], [0.0, 0.0]]          # length of the stream flowed in since the last car
var edge_gap := [[0.0, 0.0], [0.0, 0.0]]          # the gap to the next car
var edge_bunch := [[false, false], [false, false]]   # whether that car comes bunched (behind / ahead of edge_ref)
var edge_ref := [[null, null], [null, null]]      # the car that entered last there (TrafficCar or null)
var edge_ser := [[-1, -1], [-1, -1]]              # its serial (a pooled car that came back is another car)
var last_x := NAN                  # x of the last tick (a jump: the racer was put back elsewhere)
var fresh := true                  # not seen by a tick yet (its window is filled where nothing was)
# a hit below the crash level (Traffic._take_hit)
var shaken_t := 0.0                # s it stays shaken (hazard lights, slowing, no lane change / pass; Traffic.SHAKE_T)
var shake_j := 0.0                 # impulses since the first hit of this shaking (the crash level: a wreck)
var slide := 0.0                   # m/s lateral (+ = right) a hit gave it, on top of its own lateral move (fades)
var yaw_off := 0.0                 # rad its heading is off the road's (+ = left) after a hit ...
var yaw_w := 0.0                   # ... and its rate (rad/s; springs back)
var place_yaw := 0.0               # the shell's yaw as Traffic._place wrote it (a hit's yaw change: the shell's after it - this)
# wreck
var wreck_t := 0.0                 # s since the hit
var frozen := false                # at rest: the body is not integrated until a hit moves it again
var rest_ticks := 0
var node: Node3D = null            # its drawn model (Traffic: from the model's pool)
# its lamps as drawn (TrafficLights.step_car, per drawn frame): 0 ... 1, faded
var lamp_fresh := true             # the next step takes the states at once (a new car)
var lamp_head := 0.0               # headlights (and tail lights)
var lamp_brake := 0.0
var lamp_ind := Vector2.ZERO       # the indicators: x left, y right (blinking; both: hazard)
var lamp_flash := 0.0              # headlight flash
var lamp_sig := 0                  # the running signal: -1, +1, 2 (hazard), 0
var blink_t := 0.0                 # s since that signal started
var brake_t := 0.0                 # s the brake lamps stay on after the brake
var tunnel_on := false             # headlights on by the tunnel switch (CarLights' Auto) ...
var tunnel_t := 0.0                # ... and s on the other kind of node
# its wheels (TrafficWheels.tick, per tick; drawn between the last two)
var roll := 0.0                    # m rolled since its spawn (world)
var roll_prev := 0.0
var steer := 0.0                   # rad the front wheels are turned (+ = left)
var steer_prev := 0.0
var wheel_st := Vector4.ZERO       # as drawn (TrafficWheels.draw)
# engine sound (Traffic.engine_pick: only the few nearest cars have a voice)
var eng_voice := -1                # its engine voice (index into Traffic's voices; -1: none)
var eng_gear := 0                  # its virtual gear (Traffic.ENGINE_GEARS)
var eng_rpm := 0.0                 # its virtual rpm (eased towards the gear's)
var eng_load := 0.5                # 0 braking ... 0.5 cruising ... 1 accelerating (eased)
# the published plan (Traffic.plan: its own model rolled ahead over the racers' AI horizon; read by ai_tactics.gd)
var plan_tick := -1                # the manager's tick it was rolled from (-1: none)
var plan_x := PackedFloat32Array() # per AiTactics step: x (m along the node line) ...
var plan_d := PackedFloat32Array() # ... lateral (m right of the node line) ...
var plan_vx := PackedFloat32Array() # ... signed world speed along +x

## A traffic car standing for good (a wreck), or a racer standing for BLOCK_T: other traffic goes round it.
func is_static() -> bool:
	return state == State.WRECK or (racer and stat_t >= Traffic.BLOCK_T)

func reset_state() -> void:
	state = State.DRIVE; lane_to = -1; offset = 0.0; sig_wait = 0.0; decide_t = 0.0
	pass_tgt = null; pass_lane = -1; pass_home = -1; pass_back = false; pass_abort = false; pass_cool = 0.0
	pass_11 = false; go_around = false; ovt_tgt = null
	indicator = 0; hazard = false; brake = false; flash = false; flash_t = 0.0; flash_done = false; horn_t = 0.0; horn_cool = 0.0
	yield_t = 0.0; stand_t = 0.0; tail_t = 0.0; blocked = false; lead = null; lead_gap = INF
	wreck_t = 0.0; frozen = false; rest_ticks = 0; vd = 0.0; acc = 0.0
	shaken_t = 0.0; shake_j = 0.0; slide = 0.0; yaw_off = 0.0; yaw_w = 0.0; place_yaw = 0.0
	plan_tick = -1
	lamp_fresh = true
	roll = 0.0; roll_prev = 0.0; steer = 0.0; steer_prev = 0.0
	shell.crashed = false
