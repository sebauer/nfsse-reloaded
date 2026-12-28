## AI driver, stage 2 (Reloaded's own, not a port of the game's opponents): drives one CarModel along a TrackRoad
## through CarModel's driver interface only (drive_tick: steering angle +0x18, throttle and brake pedal 0..255;
## set_selector: the automatic's selector), decoupled from every player input path (keys, gamepad, stick table, shift
## keys); everything downstream of those quantities is the player's physics. No teleporting, no speed or heading
## writes while driving; the only exception is the recovery (a timed reset onto the road, see recover()).
##
## How it works (docs/AI_DRIVER.md has the details and the numbers):
## - Calibration (calibrate(), once per car, cached): headless test drives of the car on flat ground measure what
##   this physics actually allows: the usable lateral acceleration v x yaw rate per speed (steering ramp at held
##   speed, until the car slides), the braking deceleration per speed (brake pedal BRAKE_MAX) and the steering
##   gain (path curvature per radian of effective steering angle, at 1.6 units or more) per speed, plus the gain at
##   walking pace (gain_lo, for the geometric steering below CAL_SPEEDS[0]).
## - Line: a racing line over the usable road width (both directions; the verges less LINE_MARGIN), the minimum
##   curvature path within those bounds (_relax: multi-level Gauss-Seidel on the squared second differences of the
##   line points), held straight over flights and just after the landings. The usable range is per node (lat_lo /
##   lat_hi; keep_lane restricts it to the right-hand lane of open roads, for later stages with traffic), plus
##   `offset` (metres, + = right) on top for later stages (lane changes, overtaking; changes merge like a rejoin).
## - Speed profile per node: from the curvature of that line and the calibrated lateral limit x `strength` (plus the
##   road's grip change of CarModel._track_bonus: crests less, dips and banks more), capped at crests where a flight
##   (simulated like CarModel._vertical) would leave the line or land too fast, then a backward pass with the
##   calibrated braking deceleration (x strength, less what the curve takes of the grip, less the downhill slope
##   force, none in the air) so every curve is reached slow enough. Open roads: the profile ends at the finish line
##   (nothing past it limits the speed before it: no stop, no curve, crest or flight caps there), so the car crosses
##   the line flat out if the road before it allows (cars already past the line are no obstacle, AiTactics._see); past
##   the line (_past_line) it pulls over to one side (_finish_side) and brakes to a stop, with much more grip
##   (CarModel.grip_scale = FINISH_GRIP, a Reloaded addition: AL1 Viper stops in about 215 m), with other cars at its
##   parking place (fin_stop); no recovery there. Circuits: the same once its last lap is done (`race`, RaceOrder: the
##   race's laps; race_done); the profile there keeps the lap's corners.
## - Recovery (recover(), _watch): reset onto the road only as the player is (owner 2026-12-09): off the road data
##   (RaceEnd.left_road); a crash ends in CarModel as the player's does (drives on, or put back on the road when its
##   countdown runs out); never because it spun or points the wrong way. The stuck timer stays the last resort
##   (STUCK_TIME without progress; held behind a car by the tactics: STUCK_BLOCKED; spun, turning round or just after
##   a slide: TURN_STUCK); never onto another car; past the finish line none (finished).
## - Spin and turn-around (Reloaded's own, 2026-12-09): a slide is caught (counter-steering towards the velocity above
##   CATCH_SLIP_LO, off the pedals); spun or driving the wrong way (more than SPIN_DEG off the road while moving): wheels
##   straight, brake to a stop; standing more than TURN_DEG off it: the turn-around at full lock and TURN_SPEED, forward
##   and reverse legs on the tarmac (a three-point turn), waiting for a car arriving from behind; within TURN_DONE_DEG
##   normal driving, merging onto the line. Racecraft (the tactics) plans nothing meanwhile.
## - Rejoin (Reloaded's own): the steering follows a reference = line + offset + a lateral shift that starts at the
##   car's place and heading and merges smoothly back to 0 (quintic, length from the speed and a lateral acceleration
##   budget REJOIN_ACCEL). Captured only on real disturbances: the start and a recovery, during and after car-to-car
##   contacts (contact()), after a flight (what the flight moved the car) or a crash more than REJOIN_TRIGGER off, and
##   when `offset` changes (racecraft too). The car's own drift is never captured. Speed before the exact line: the
##   profile stays the line's, merging never brakes or lifts. A light car-to-car contact (CONTACT_LIGHT_J) captures
##   nothing: the car holds its track. Racecraft's merges (rc_jump, 2026-12-09) are bounded (_rejoin_at): they never
##   leave the tarmac (_edges) unless they start off it, and a plan's end (merge back) is monotone towards the line in
##   road lateral: never beyond the lateral it started at (+ the quintic's own small overshoot); where the line sweeps
##   away it holds that lateral until the line comes back. The driver's own captures are unchanged.
## - Lazy line (Reloaded's own, `lazy`, 2026-12-08): where the profile leaves the car at full throttle the reference's base
##   is the side the car is on (the grid place, a pass's lane, the line where it runs along the road), not the line; a
##   window before the first node that needs the line (a corner or its braking at the speed the car will have there, a
##   flight, the road's curve at that side, the usable range) blends it onto the line with the rejoin's quintic and
##   budget, ending at that node. The profile stays the line's.
## - Gravel exit (Reloaded's own): a merge that starts off the road (EDGE_MARGIN inside the verges; e.g. from a car
##   pushed onto the shoulder; the driver's own captures also when their path runs off it further on) is planned in
##   two stages: off the shoulder to the edge of the usable range with a large
##   share of the grip there (EXIT_GRIP of the shoulder's), then the soft merge to the line. The reference is clamped
##   to the road every tick except during that first stage; on the shoulder the throttle is lifted only as far as the
##   lateral grip needs it (EXIT_U_LIFT).
## - Steering: the reference's curvature a little ahead (feed-forward) plus a pure pursuit of the car's distance and
##   heading error against it (look-ahead grows with speed), less the bank's roll pull; the needed curvature
##   turned into an effective front axle angle with the calibrated gain (geometric with the walking-pace gain at low
##   speed; plus a correction integrated from the measured yaw rate), then into the steering angle +0x18 by inverting
##   the game's speed term (0x40e05, its 32-bit wrap included; in a gap of the wrap the side the steering is on is
##   kept), set directly. The line's direction at the car is interpolated between the nodes' tangents (the chord's
##   direction stepped at every node and flipped the steering every tick). In the air the steering holds the road's
##   curve (no wind-up); during the countdown (hold) only the reference's own curve (no pursuit at a standstill).
##   The pursuit takes the car's course (velocity), the gain the grip the tyres have now (banks, crests, the rubber
##   band's boost: calibrated tables per grip factor), the steering stops at the front's peak angle (EFF_CAP_K).
## - Understeer (_understeer): the car turning clearly less than asked with the steering at its limit, or drifting
##   out of a corner: off the throttle and a light brake until the front grips again (not while the tail comes round).
## - Pedals: target speed from the profile a short lead ahead; throttle = a learned holding pedal (integral) plus a
##   proportional part; brake = the deceleration the profile asks for (feed-forward) less a proportional part
##   (at most BRAKE_MAX = pedal 200: above it the game halves the steering, 0x40e05; eased while the front slides).
## - Gearbox: the automatic; the selector is set to D (CarModel.set_selector) once the car may start.
## - Rubber band (Reloaded's own, optional: `rubber`, needs the player's place through set_player each frame): the
##   gap along the road to the player, outside a dead zone, blends the profile towards one built for a lower strength
##   (ahead: plus a cap on the target speed on the straights, stronger and down to the player car's top speed when the
##   opponent's car outperforms the player's: rb_strong) or for more grip (behind: CarModel.grip_scale up to
##   1 + rb_grip_behind, the profile built for that grip: faster corners and later braking; plus a little engine power
##   on straights, CarModel.power_scale). Neutral before the start, past the finish line and while the player stands
##   or crashes. The knobs are the static rb_* variables (defaults RB_* below; main.gd's panel, Driving → "Advanced: rubber band"
##   changes them live) and `strength` (docs/AI_DRIVER.md "Rubber band").
## - Start: revs in N during the countdown (and without one where it pays), then D at full throttle (_launch_cal);
##   only the line's own corners (steer_corner), not merging, end the launch or cap the throttle in first gear.
class_name AiDriver
extends RefCounted

const TICK := CarModel.TICK
const BRAKE_MAX := 200.0 / 255.0   # brake pedal 200 (physics: above 200 the game halves the steering, 0x40e05)
const THROTTLE_TURN := 245.0 / 255.0   # throttle pedal 245 while steering in first gear: no launch wheelspin (pedal > 250, 0x3f05b)
const CAL_SPEEDS := [6.0, 10.0, 15.0, 20.0, 25.0, 30.0, 35.0, 40.0, 45.0, 50.0, 55.0, 60.0, 65.0, 70.0, 75.0, 80.0, 85.0, 90.0]
const LAT_SPIKE := 1.05            # calibration: a lateral limit above this x its larger neighbour is a transient (cut)
const CAL_SLIP_DEG := 6.0          # calibration: the car slides once the body slip angle passes this
const TRIM_GAIN := 0.05           # per tick: share of the curvature error added to the steering correction
const TRIM_MAX := 0.3             # radians: limit of that correction where it adds steering (braking changes the gain up to 3x)
const GAIN_GRIPS := [0.5, 1.0, 2.0, 4.0]   # grip factors of the gain tables (cal.gain_g; 1.0 = cal.gain)
const GRIP_F_RATE := 0.05          # per tick: the grip factor of the gain follows the car's (about 0.7 s)
const TRIM_LESS := 0.6            # radians: its limit where it takes steering away (banks: TR4 needs about 0.45)
const LINE_MARGIN := 1.3           # m between the car's centre on the line and the verge (half a car width + 0.3)
const LINE_LEVELS := [32, 16, 8, 4, 2, 1]   # _relax: node spacing of the levels, coarse to fine
const LINE_ITERS := 40             # _relax: Gauss-Seidel sweeps per level
const AIR_STIFF := 40.0            # _relax: weight of the line's bending over a flight (and LAND_NODES after it)
const LAND_NODES := 4
const CURV_SMOOTH := 2             # nodes each side over which the line's curvature is averaged
const PEDAL_LEAD := 0.2            # s of travel ahead at which the pedals take the profile speed (+ 2 m)
const COURSE_V := 5.0              # m/s: above this the pursuit takes the car's course (velocity), below its heading
const LOOK_TIME := 0.5            # s of travel: look-ahead of the pursuit of the error to the line (+ 5 m, 8 ... 55 m)
const BRAKE_GAIN := 0.4            # brake pedal per m/s of speed error (- = the car is slower than the profile)
const STEER_LEAD := 0.15           # s of travel ahead at which the steering takes the line's curvature
const STUCK_TIME := 4.0            # s without 2 m of progress (not holding, not finished): recover ...
const STUCK_BLOCKED := 10.0        # ... this long while the tactics hold it behind a car (AiTactics.held_back)
const RECOVER_GAP := 4.0           # m bumper gap to every other car (RECOVER_SIDE beside one) at the recovery's place ...
const RECOVER_SIDE := 0.6          # (m between the sides)
const RECOVER_SCAN := 100          # ... looked for over this many nodes ahead
# spin and turn-around (Reloaded's own, owner 2026-12-09: the AI is reset only as the player is, never because it spun or
# points the wrong way; it catches a slide, and turns round by itself; docs/AI_DRIVER.md "Spin and turn-around")
const CATCH_SLIP_LO := 10.0        # deg body slip (course against heading) from which the driver counter-steers (the front
                                   # wheels towards the velocity) ...
const CATCH_SLIP_HI := 25.0        # ... fully from here (normal driving at the limit: up to about CAL_SLIP_DEG 6)
const CATCH_V := 8.0               # m/s: only above this speed (walking pace: the geometric steering)
const SPIN_DEG := 100.0            # deg heading off the road while moving: spun (or driving the wrong way): wheels straight,
                                   # off the throttle, brake to a stop, then the turn-around
const TURN_DEG := 60.0             # deg heading off the road while standing (below TURN_V): the turn-around
const TURN_V := 1.0                # m/s: standing for the turn-around
const TURN_DONE_DEG := 25.0        # deg: the turn-around ends here (normal driving, merging back onto the line)
const TURN_SPEED := 2.5            # m/s: creep speed of the turn-around's legs (forward and reverse at full lock)
const TURN_THR := 0.3              # throttle pedal (0 ... 1) that holds about TURN_SPEED ...
const TURN_THR_GAIN := 0.15        # ... + this per m/s below it
const TURN_EDGE := 0.5             # m: the bumper's corners kept this far inside the verges (the car on the tarmac) ...
const TURN_WALL := 0.5             # ... or inside the walls' limits when the car stands off the tarmac
const TURN_LOOK := 1.0             # m: a leg ends this far (+ the stopping distance) before that limit
const TURN_YIELD_T := 3.0          # s: a car arriving from behind within this time: wait (stand) instead of turning across it
const TURN_YIELD_V := 3.0          # m/s: ... a car slower than this along the road does not count
const TURN_STUCK := 20.0           # s: stuck limit while spun or turning round (and SLIP_HOLD after a slide): the turn first
const SLIP_HOLD := 3.0             # s after the last tick with a slide (body slip above CATCH_SLIP_LO) or the turn-around
const LAUNCH_V := 27.78            # m/s (100 km/h): the launch calibration's target
const LAUNCH_PEDALS := [0, 96, 112, 128, 144, 160, 176, 192, 208, 224, 240, 255]   # revving pedals tried
const LAUNCH_RPM_TOL := 50         # rpm under the revving limit that counts as reached
const LAUNCH_END_V := 15.0         # m/s: the launch (no THROTTLE_TURN cap) ends here, at the first upshift or a wide steer
const LAUNCH_STEER_MAX := 8.0      # units: the line's corner asking for more steering ends the launch (the cap applies again)
const LOW_V := 3.0                 # m/s: below this the steering is geometric (_eff_for_curv), blended up to CAL_SPEEDS[0]
const GAIN_LO_V := 2.0             # m/s: speed of the walking-pace gain calibration (cal.gain_lo)
const EFF_LOCK := 45.0 * TAU / 256.0   # radians: the largest effective front axle angle (lock 30 units x 1.5, 0x40e05)
const EFF_CAP_K := 1.3             # the steering's effective angle at most this x the angle of the calibrated lateral limit ...
const EFF_CAP_V0 := 15.0           # ... from EFF_CAP_V1 m/s on, blended in from here (below: the lock, hairpins)
const EFF_CAP_V1 := 20.0
# understeer (docs/AI_DRIVER.md "Understeer"): lift and brake lightly while the front does not turn the car
const US_RATIO := 0.8              # the car turns less than this share of the wanted yaw curvature ...
const US_RANGE := 0.3              # ... full effect this much lower
const US_K_MIN := 0.002            # 1/m: only in real corners (wanted curvature, line curvature for the error rule)
const US_LOCK := 27.0              # units: the steering this near the lock (30) counts as at its limit
const US_ERR := 1.0                # m outside the reference in a corner and still moving out ...
const US_ERR_RANGE := 1.5          # ... full effect this much further out
const US_BRAKE := 0.2              # brake pedal (x 255) at full effect: light (front_flags 4 caps the brake at 0.3 anyway)
const US_OVER := 1.3               # the car turns more than this x the wanted yaw curvature: no understeer response
const US_DECAY := 0.9              # per tick: the effect fades (about 0.3 s) once the front grips again
const US_T := 1.0                  # s: the yaw-ratio rule predicts the outward drift over this time ...
const US_HALF_W := 0.95            # ... of the car's side (half a car width, m) towards the outside verge ...
const US_SPARE_FULL := 0.3         # ... and acts fully when the room left after the drift is below this (m) ...
const US_SPARE_NONE := 1.5         # ... not at all above this (m; smooth between)
const CREST_LOSS_FREE := 0.05      # per m/s: this much of a crest's grip loss (grip_c < 0) the curve limits ignore (the
                                   # game's slope step of 2 units, 0.049: AL1 nodes 650 ... 668) ...
const CREST_LOSS_SHARE := 1.0      # ... and this share of the rest they count (0: a take-off crest like TR7 node 956 went
                                   # 42 instead of 34 m/s, the car landed in the next corner and spun; see docs)
# throttle friction circle (docs/AI_DRIVER.md "Throttle in corners"): the throttle's weight transfer takes grip off the
# front axle (0x40f80); near the lateral limit the car lifts instead of accelerating
const THR_U0 := 0.95               # the steering asks for more than this share of the lateral grip there now: less throttle ...
const THR_U1 := 1.1                # ... none at all from this share on (a lift: the load moves to the front)
# rejoin (docs/AI_DRIVER.md "Rejoin"): the merge back onto the line
const REJOIN_ACCEL := 2.0          # m/s^2: lateral acceleration budget of the merge (at the planned speed)
const REJOIN_K := 5.77             # max |d2/dt2| of the quintic's value basis (1 - 10 t^3 + 15 t^4 - 6 t^5)
const REJOIN_V_MIN := 20.0         # m/s: the merge is planned for at least this speed (a standing start speeds up in it)
const REJOIN_LEN_MIN := 30.0       # m
const REJOIN_LEN_MAX := 400.0      # m
const REJOIN_TRIGGER := 1.0        # m off the reference after a real flight or a crash: capture there
const REJOIN_AIR_TICKS := 4        # ticks in the air that count as a real flight (= AIR_MIN_TICKS; shorter hops: no capture)
const REJOIN_CONTACT_TICKS := 3    # ticks after the last car-to-car contact (contact()) during which the reference follows the car
const REJOIN_MIN := 0.05           # m: smaller shifts start no merge
# gravel exit (docs/AI_DRIVER.md "Gravel exit"): off the shoulder by the shortest way, then the soft merge
const EDGE_MARGIN := 1.0           # m: the reference's centre at least this far inside the verges (the car's side at the
                                   # verge line; the physics puts the car on the shoulder when its centre passes the verge)
const EXIT_GRIP := 0.85            # an exit may use this share of the grip on the car's surface (strength x the calibrated
                                   # lateral limit x the shoulder's grip, less the line's curve) ...
const EXIT_LEN_MIN := 10.0         # m: ... its length at least this
const EXIT_CURVE_T := 1.0          # s of travel: the line's curve over this stretch takes its share of that grip
const EXIT_U_LIFT := 0.8           # on the shoulder: full throttle while the steering asks for less than this share of the
                                   # shoulder's lateral grip, none at all of it (only as much lift as the exit needs)
# lazy line (docs/AI_DRIVER.md "Lazy line"): on full-throttle stretches the car keeps its side, merges to the line only
# in a window before the next stretch that needs it
const LAZY_DV := 2.0               # m/s: a node needs the line when its profile is below the speed the car would reach
                                   # there at full throttle + this ...
const LAZY_TOP := 0.5              # ... and below the top speed less this (a profile at the top speed limits nothing)
const LAZY_U := 0.5                # ... or when the held lateral's own curve there takes more than this share of the grip
const LAZY_SCAN := 600.0           # m of line looked ahead for such a node (REJOIN_LEN_MAX + the shortest hold)
const LAZY_HOLD_T := 2.0           # s of travel: the side is taken only when the window starts at least this far ahead ...
const LAZY_HOLD_MIN := 30.0        # ... and at least this many m
const LAZY_RUN := 2.0              # m: taken from the line only where the reference's run-out across (its slope against the
                                   # road at REJOIN_ACCEL) is at most this (not in the middle of the line's sweep across)
const LAZY_AIR_NODES := 6         # nodes before a flight (at the profile speed) from which the car's own speed is checked
const LAZY_CHECK := 6              # ticks between the checks whether the side can be taken (from the line)
const CONTACT_LIGHT_J := 4.0       # normal impulse (car_collision.gd, ~ m/s x mass 1) below which a contact is light: the
                                   # reference does not follow the car (it holds its track); CRASH_IMPULSE is 20
const PERF_V := 44.44              # m/s (160 km/h): acceleration time of the performance comparison (calibrate)
const FINISH_GRIP := 2.0          # open roads past the finish line: CarModel.grip_scale (owner: 2.0; AL1 Viper stops in ~215 m, not 440)
const FINISH_SIDE_IN := 0.5        # m: past the line the reference runs this far inside _edges on its side (the car's
                                   # centre EDGE_MARGIN + this from the verge: its side about 0.5 m from it)
const FINISH_PARK_FIRST := 255.0   # m past the line (along the node line): the first car on a side stops here (with other cars) ...
const FINISH_PARK_GAP := 10.0      # ... every later car on that side this much shorter (4 per side: 255 ... 225 m; the
                                   # longest stop at full braking is about 215 m, AL1 Viper), so it stops behind, never passes
const FINISH_PARK_ROOM := 40.0     # m kept before the end of the road data
const FINISH_PARK_DEC := 6.0       # m/s^2 the speed to the parking place is planned with (full braking: about 12)
const FINISH_PARK_GAIN := 0.1      # brake pedal (0 ... 1) per m/s above that speed
const FINISH_PARK_CREEP := 4.0     # m/s: below this (and the planned speed) it creeps on with a little throttle
const FINISH_LINE_CLEAR := 3.5     # circuits: m a parking side keeps from the racing line (car centres: about 1.5 m between
                                   # the bodies); a side closer than that is not used while the other one is clearer

# --- rubber band (Reloaded's own; docs/AI_DRIVER.md "Rubber band"). Gap = opponent's distance along the road ahead of
# the player (m, + = opponent ahead). The effect k (-1 ... +1, + = catch up) is 0 within RB_DEAD, rises smoothly
# (smoothstep) to full at RB_FULL and follows that target with a first-order lag of RB_TAU seconds.
# The defaults of the static rb_* variables below (the live knobs; rb_reset() restores these).
const RB_DEAD := 15.0              # m: dead zone either side, no effect (the owner's tuning, 2026-12-11, was 20)
const RB_FULL := 250.0             # m: full effect from this gap on (the owner's tuning, 2026-12-08, was 180)
const RB_TAU := 0.5                # s: time constant of the filter on k (no steps, no oscillation; the owner's tuning, 2026-12-08, was 1.0)
const RB_STRENGTH_AHEAD := 0.20    # ahead (the owner's tuning, 2026-12-11, was 0.19, 0.18, 0.15, 0.12): strength lowered by up to this (absolute; at least 0.3): corners and braking
const RB_SPEED_AHEAD := 0.12       # ahead (the owner's tuning, 2026-12-08, was 0.18): target speed capped at (1 - this) x cap_ref() at full effect (straights)
const RB_GRIP_BEHIND := 0.13       # behind (the owner's tuning, 2026-12-08, was 0.12): CarModel.grip_scale up to 1 + this; the behind profile is built for it
const RB_POWER_BEHIND := 0.12      # behind: engine power + up to this (CarModel.power_scale), on straights
const RB_POWER_LAT := [0.3, 0.6]   # power: full while the curve ahead uses less than [0] of the lateral limit, none above [1]
const RB_PLAYER_STAND := 2.0       # m/s: the player slower than this counts as standing: neutral
# ahead, scaled by how much the opponent's car outperforms the player's (rb_strong 0 ... 1, set_player_car):
const RB_SPEED_STRONG := 0.08      # ahead, rb_strong 1: the target speed cap at full effect rb_speed_ahead + this
const RB_FAR := 800.0              # m: from RB_FULL to here the cap drops further (smoothstep) ...
const RB_SPEED_FAR := 0.15         # ... by up to this x rb_strong (rb_strong 1: 0.80 at 250 m, 0.65 from 800 m)
const RB_PERF_FULL := 0.15         # performance advantage of the opponent's car (fraction) for rb_strong = 1
# (the cap's reference speed also moves from the opponent's top speed towards the player car's, by rb_strong)
const RB_NODE_LEN := 6.0           # m per road node (the gap is counted in nodes)
const STRENGTH_DEFAULT := 0.92     # the opponent's strength (race setup, --strength=): the owner's choice (2026-12-11 with the full field, was 0.95; 2026-12-08: 0.93, 0.92, 0.95), margin under 0.98, the highest with 0 wall ticks in all 128 runs, also with the rubber band's behind boost (docs/AI_DRIVER.md)

# The rubber band's live knobs (shared by every driver; main.gd's "Rubber band" section). rb_strength_ahead,
# rb_grip_behind and rb_power_behind shape the two extra profiles and are taken over only when they are built
# (strength_lo, grip_hi, power_hi; the car always gets the grip and power its profile was planned for): after a change
# call rebuild_profiles(). rb_dead, rb_full, rb_tau and rb_speed_ahead act at once.
static var rb_dead := RB_DEAD
static var rb_full := RB_FULL
static var rb_tau := RB_TAU
static var rb_strength_ahead := RB_STRENGTH_AHEAD
static var rb_speed_ahead := RB_SPEED_AHEAD
static var rb_grip_behind := RB_GRIP_BEHIND
static var rb_power_behind := RB_POWER_BEHIND

## The rubber band's knobs back to their defaults (the RB_* constants).
static func rb_reset() -> void:
	rb_dead = RB_DEAD; rb_full = RB_FULL; rb_tau = RB_TAU; rb_strength_ahead = RB_STRENGTH_AHEAD
	rb_speed_ahead = RB_SPEED_AHEAD; rb_grip_behind = RB_GRIP_BEHIND; rb_power_behind = RB_POWER_BEHIND

# The static caches below are also kept on disk (ai_cache.gd: user://cache/ai, read before computing, written after)
static var _cal_cache := {}        # car name -> calibration
static var _base_cache := {}       # track|car|nodes|strength|keep_lane -> racing line and profile
static var _relax_cache := {}      # track|nodes|keep_lane -> the minimum curvature line before the flights (no car in it:
                                   # every car of a field shares it; about 150 ms on AL1)

var car: CarModel
var road: TrackRoad
var strength := STRENGTH_DEFAULT   # fraction of the calibrated lateral / braking limit used (0.3 ... 1)
var offset := 0.0                  # extra line offset (m, + = right), on top of the racing line (not in the profile)
var keep_lane := false             # usable range = the right-hand lane only (open roads; for later stages with traffic)
var hold := false                  # stand (the start countdown): no throttle, selector stays in N
var rubber := false                # rubber band on (main.gd's opponent with a player); off: not a single value changes
var cal := {}

var lat_lo := PackedFloat32Array() # usable range of the line per node (m from the node, + = right): car centre
var lat_hi := PackedFloat32Array()
var line_off := PackedFloat32Array()   # line offset from each node (m, + = right of the node)
var base_off := PackedFloat32Array()   # the racing line (cached)
var pts := PackedVector2Array()    # the line's point at each node (x, z)
var slen := PackedFloat32Array()   # line length from node i to i + 1
var cum := PackedFloat32Array()    # line length from node 0 to node i
var curv := PackedFloat32Array()   # signed curvature of the line at the node (1/m, + = left)
var vlim := PackedFloat32Array()   # local limit before the backward pass (curve, crest, stop)
var vmax := PackedFloat32Array()   # speed profile (v_long, m/s)
var air := PackedByteArray()      # 1 = the car flies over this node at the profile speed
var stop_node := -1                # open roads: first node past the finish line, brake to a stop from here (-1: circuit)

# state
var thr_hold := 0.6                # learned throttle that holds the speed (integral part of the pedal control)
var steer_trim := 0.0              # slow yaw correction (radians of effective steering angle)
var grip_f := 1.0                  # the tyres' grip now against flat ground (_grip_factor), for gain()
var _eff_capped := false           # the steering stands at the front's peak angle this tick (EFF_CAP_K x eff_peak)
var us_level := 0.0                # understeer response 0 ... 1 (_understeer, filtered): lift, light brake
var _us_out_prev := 0.0
var progress := 0.0                # nodes driven (unwrapped on circuits)
var best_progress := 0.0
var stuck_t := 0.0
var recoveries := 0
enum Spin { NONE, STOP, TURN }
var spin := Spin.NONE              # spun / pointing the wrong way: STOP (brake to a stop), TURN (the turn-around's legs)
var turn_dir := 0.0                # the turn-around rotates the car: +1 left, -1 right (fixed for the manoeuvre)
var turn_leg := 1                  # +1 forward (D, lock towards turn_dir), -1 reverse (R, the opposite lock)
var turn_wait := false             # this tick: waiting for a car arriving from behind
var turn_legs := 0                 # legs of the running turn-around (statistics)
var spins := 0                     # statistics: spins (STOP / TURN entered) and turn-arounds finished since restart
var turns := 0
var catch_w := 0.0                 # this tick: share of the counter-steering (catching a slide, 0 ... 1)
var _slip_t := 0.0                 # s since the last slide or the turn-around (stuck limit TURN_STUCK while < SLIP_HOLD)
var laps := 0
var lap_ticks := PackedInt32Array()
var _lap_start := 0
var ticks := 0
var launching := false             # standing start: in N revving (launch pedal) until it may go and the rpm is up
var launch_run := false            # after the clutch engaged at the start: no THROTTLE_TURN cap (see LAUNCH_END_V)
var steer_corner := 0.0            # units: the steering the line's corners alone ask for (last inputs())
# rejoin state (_capture)
var rj_amp := 0.0                  # shift at the capture (m right of the line + offset)
var rj_slope := 0.0                # its slope there (m per m of line, + = moving right)
var rj_f0 := 0.0                   # capture place (fractional node)
var rj_len := 0.0                  # merge length (m); 0 = no merge running
var rj_end := 0.0                  # shift at the end of the merge (m; 0 = the line; else a gravel exit's first stage
                                   # ends here at the usable range's edge, then the soft merge from there)
var rj_exit := false               # a gravel exit's first stage runs (starts off the road: not clamped to the edges)
var rj_rc := false                 # a racecraft merge (rc_jump): kept on the tarmac (_rejoin_at) unless it starts off it
var rj_x0 := NAN                   # a merge back (a plan's end): the road lateral (m right of the node line) it never goes
                                   # beyond, away from its base: where it started + the quintic's own overshoot (NAN: none)
var rj_side := 0.0                 # the side of the base it started on (-1 left, +1 right)
var _ref_clamped := false          # the reference stood at an edge this tick (EDGE_MARGIN)
var _touch := 0                    # ticks left after any car-to-car contact (contact()): the yaw trim does not integrate
var rejoins := 0                   # captures since restart (the start, pushes off the line, offset changes)
# racecraft (ai_tactics.gd, Reloaded's own): the other cars. Nothing of it runs while rc.others is empty.
var rc := AiTactics.new()
static var lazy_default := true    # main.gd --nolazy: new drivers without the lazy line (comparison in the game)
var lazy := lazy_default           # lazy line on (off: the reference is the line on straights too, as before 2026-12-08)
var lz_on := false                 # the lazy base runs: the reference holds road lateral lz_t, then the window to the line
var lz_t := 0.0                    # the held lateral (m right of the node line)
var lz_f0 := 0.0                   # the window to the line: its start (fractional node) ...
var lz_len := INF                  # ... and length (m); predicted every tick until the car reaches it (lz_fixed)
var lz_fixed := false
var lz_need := -1.0                # the node that needs the line (window end); -1 none within LAZY_SCAN
var _lz_k := {}                    # node -> curvature of the path at lz_t (AiTactics.k_lat), for the current lz_t
var _lz_check := 0
var _tko := {}                     # node x 256 + speed -> the car flies there (_flies, lazy line)
var _rj_pending := false           # capture at the next inputs() (restart, recover)
var _rj_contact := 0               # ticks left of following the car after a contact (contact())
var _rj_was_off := false           # a real disturbance (a flight of REJOIN_AIR_TICKS or more, a crash) before this ground tick
var _rj_air := 0                   # ticks of the flight running now
var _rj_crash := false             # a crash before this ground tick (the capture takes the whole error)
var _rj_pre := 0.0                 # the car's error to the reference on the last ground tick (m right)
var _offset_prev := 0.0
var _held := false                 # a countdown (hold) came before the launch: rev with launch_hold, else launch_free
var finished := false              # past the finish line and standing (or stuck there); circuits only with `race` (laps)
var crossed := false               # the car has been past the finish line (stays set)
var race: RaceOrder = null         # the race's standings (main.gd, verify scripts): circuits finish after race.laps laps
var race_done := false             # circuits: RaceOrder.update found this car finished (its last lap done); open roads unused
var traffic_on := false            # road traffic on this road (Opponent.prepare; the checks): past the line every car parks on
                                   # the right, off the tarmac (docs/AI_RACECRAFT_DESIGN.md 14.5); false: as before
var fin_side := 0                  # past the line: the side it pulls over to (+1 right, -1 left; 0 = not yet, _finish_side)
var fin_stop := -1.0               # past the line with other cars: the fractional node it stops at (-1: full braking, alone)
var dbg := {}
# rubber band state
var player_prog := NAN             # the player's place in nodes (unwrapped like progress on circuits); NAN = none
var player_neutral := true         # the player stands, crashed or finished: no rubber band
var rb_gap := 0.0                  # m, + = this car ahead of the player
var rb_k := 0.0                    # filtered effect: -1 = full hold back (far ahead) ... +1 = full catch up (far behind)
var rb_far := 0.0                  # filtered: 0 ... 1 from RB_FULL to RB_FAR ahead (the strong cap's second step)
var rb_strong := 0.0               # 0 ... 1: the opponent's car outperforms the player's (perf_adv / RB_PERF_FULL)
var perf_adv := 0.0                # performance advantage of the opponent's car over the player's (fraction, - = slower)
var player_car := ""               # the player's car name perf_adv was computed for
var player_vtop := 0.0             # its calibrated top speed (0 = unknown)
var vmax_lo := PackedFloat32Array()   # rubber band: profile at strength_lo (ahead) and for grip_hi + more power (behind)
var vmax_hi := PackedFloat32Array()
var strength_lo := STRENGTH_DEFAULT
var grip_hi := 1.0                 # grip_scale the behind profile is built for (1 + rb_grip_behind): the car's at k = 1
var power_hi := 1.0                # power_scale on straights at k = 1 (1 + rb_power_behind when the profiles were built)
var vtop_hi := 0.0                 # top speed with power_scale power_hi
var _vtop_ov := 0.0                # > 0: the profile's top speed while building the behind profile
var _lim := {}                     # the lateral / braking tables the profile uses (cal, or cal_grip's while building the behind one)
var _lim_hi := {}                  # cal_grip's tables for grip_hi (set with vmax_hi: _alt_profiles)
var _alt_lo := {}
var _alt_hi := {}
var _fl_air := 0                  # the last _flight_ok: ticks in the air, take-off and landing node
var _fl_from := 0
var _fl_land := 0

# --- setup ---

## Drive `c` (loaded, on track `r`) with `strength_` (0.3 ... 1). Calibrates the car (cached). Then put the car on
## its start place and call start_here().
func setup(c: CarModel, r: TrackRoad, strength_ := STRENGTH_DEFAULT) -> void:
	car = c; road = r; strength = clampf(strength_, 0.3, 1.0)
	_tko = {}; _lz_k = {}
	car.driver = true                  # CarModel's driver interface (drive_tick): no player input path
	if not car.auto_shift: car.set_automatic(true)
	cal = calibrate(car.pbs); _lim = cal
	_kcap = PackedFloat32Array()         # v_for_curv's table belongs to the car

## Line and speed profile, and the driver's state reset for a start from the car's current place: the car merges
## from wherever it stands onto the racing line through the rejoin (_capture, "Rejoin" below), not through a change of
## the line, so the line and the profile are the cached ones (_base_cache, once per track, car, strength and keep_lane:
## line relaxation and crest check cost a few hundred ms on an open road).
func start_here() -> void:
	_load_profiles()
	restart()

## The line and the profiles (cached, see start_here) without touching the car or the driver's state: start_here, and
## rebuild_profiles() after a live change of `strength` or the rubber band's profile knobs.
func _load_profiles() -> void:
	var key := _profile_key()
	_bounds()
	_build_base(key)
	var base: Dictionary = _base_cache[key]
	base_off = base.off
	build_ms = base.ms
	if rubber: _build_alt(key)
	_set_line(base_off)
	vlim = (base.vlim as PackedFloat32Array).duplicate(); air = (base.air as PackedByteArray).duplicate()
	stop_node = base.stop
	vmax.resize(road.count)
	_backward(vlim, vmax)
	if rubber: _alt_profiles()
	_tables()

# --- tables (pure speed: the tactics and the lazy line read the same values for 40 ... 110 nodes at every decision) ---
# Nothing here changes a result: every entry is computed by the expression it replaces, in the precision that had
# (PackedFloat64Array where the value went on as a 64-bit variable). Checked by verify/field_trace.gd.

## What the AI needs of the road's nodes, the same for every driver on it (road.ai_tab; the road data does not change
## after the load). Arrays "per place" are indexed by the unwrapped node i + TAB_PAD, i = -TAB_PAD ... count + PATH_MAX +
## TAB_PAD, so that a stretch of them is one slice() on circuits and past the ends of open roads too.
class RoadTab extends RefCounted:
	var seg := PackedFloat32Array()    # per place: m to the next node (at least 0.1) ...
	var seg64 := PackedFloat64Array()  # ... unrounded
	var lo := PackedFloat32Array()     # per place: the tarmac for a car's centre (EDGE_MARGIN inside the verges)
	var hi := PackedFloat32Array()
	var kr := PackedFloat32Array()     # per place: the road's own curvature (1/m, + = left)
	var pos := PackedVector2Array()    # per place: the node (x, z) and the unit vector to its right
	var right := PackedVector2Array()
	var grip := PackedFloat64Array()   # per node: grip_c

const TAB_PAD := 8                 # nodes a car's place may lie outside 0 ... count - 1 (TrackRoad.along_f: at most 4)

var t_vmax := PackedFloat32Array() # per place: vmax, vmax_hi, vmax_lo (empty without rubber band)
var t_vhi := PackedFloat32Array()
var t_vlo := PackedFloat32Array()
var _t_air := PackedByteArray()    # per node: _air_near
var _t_cum := PackedFloat64Array()    # the line's length up to node i, exact (AiTactics._f_ahead); circuits: two laps
var _t_line := PackedFloat32Array()   # per place: line_off + offset, for _t_offset (line_tab)
var _t_offset := NAN

func road_tab() -> RoadTab:
	if road.ai_tab == null: road.ai_tab = _build_road_tab()
	return road.ai_tab

func _build_road_tab() -> RoadTab:
	var t := RoadTab.new(); var r := road
	for i in range(-TAB_PAD, r.count + AiTactics.PATH_MAX + TAB_PAD + 1):
		var a := r.node(i); var b := r.node(i + 1)
		var pa := Vector2(r.pos[a].x, r.pos[a].z)
		var s := maxf(pa.distance_to(Vector2(r.pos[b].x, r.pos[b].z)), 0.1)
		t.seg64.append(s); t.seg.append(s)
		t.lo.append(-r.verge_l[a] + EDGE_MARGIN); t.hi.append(r.verge_r[a] - EDGE_MARGIN)
		var k := t.lo.size() - 1
		if t.lo[k] > t.hi[k]: t.lo[k] = (t.lo[k] + t.hi[k]) * 0.5; t.hi[k] = t.lo[k]
		t.kr.append(wrapf(r.heading[b] - r.heading[a], -PI, PI) / s)
		t.pos.append(pa); t.right.append(Vector2(-cos(r.heading[a]), sin(r.heading[a])))
	for i in r.count: t.grip.append(_grip_c_at(i))
	return t

## The driver's own tables, at the end of _load_profiles (the only place that sets the line and the profiles it drives).
func _tables() -> void:
	t_vmax = _per_place(vmax); t_vhi = _per_place(vmax_hi); t_vlo = _per_place(vmax_lo)
	_t_offset = NAN
	_t_air.resize(road.count)
	for i in road.count: _t_air[i] = int(_air_near(i))
	# the sums of the 32-bit lengths `slen` (0.1 ... some m: at most 27 bits after the point, together under 2^17 m) have no
	# rounding error in 64 bits
	_t_cum.clear(); _t_cum.append(0.0)
	for i in road.count * (2 if road.closed else 1): _t_cum.append(_t_cum[i] + slen[i % road.count])

## A per-node array as one "per place" (RoadTab).
func _per_place(x: PackedFloat32Array) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	if x.size() != road.count: return out
	for i in range(-TAB_PAD, road.count + AiTactics.PATH_MAX + TAB_PAD + 1): out.append(x[road.node(i)])
	return out

## Per place: the racing line + offset (the checks move `offset` while it drives).
func line_tab() -> PackedFloat32Array:
	if _t_offset != offset:
		_t_line = _per_place(line_off)
		for j in _t_line.size(): _t_line[j] = _t_line[j] + offset
		_t_offset = offset
	return _t_line

## target_at of the nodes i0 ... i0 + n - 1.
func targets(i0: int, n: int) -> PackedFloat32Array:
	var j0 := i0 + TAB_PAD
	var out := t_vmax.slice(j0, j0 + n)
	if rb_k == 0.0: return out                                 # (no blend, no cap)
	var vcap := rb_cap()
	if vmax_hi.size() != vmax.size():                          # (profile_at: no blend)
		for k in n: out[k] = minf(out[k], vcap)
		return out
	var alt := t_vhi if rb_k > 0.0 else t_vlo
	var w := absf(rb_k)
	for k in n: out[k] = minf(lerpf(out[k], alt[j0 + k], w), vcap)
	return out

## The key of the line and profile in _base_cache (track, car, nodes, strength, keep_lane).
func _profile_key() -> String:
	return "%s|%s|%d|%.3f|%s" % [road.track_name, car.car_name, road.count, strength, keep_lane]

## The racing line and the speed profile into _base_cache[key] unless they are there (after _bounds()): the minimum
## curvature line (_relax_cache, per track), held straight over the flights, and its profile.
func _build_base(key: String) -> void:
	if _base_has(key): return
	var t0 := Time.get_ticks_usec()
	# the profile's first backward pass reads the flights (`air`) left by the last profile built: start from none, as a
	# fresh driver does, so the entry does not depend on what was built before it (the disk cache keeps it)
	air = PackedByteArray()
	var rk := "%s|%d|%s" % [road.track_name, road.count, keep_lane]
	if not _relax_cache.has(rk):
		var rp := [AiCache.road_hash(road), keep_lane] if AiCache.active() else []
		var od: Variant = AiCache.fetch("relax", rp, TYPE_PACKED_FLOAT32_ARRAY) if not rp.is_empty() else null
		if od != null: _relax_cache[rk] = od
		else:
			var o0 := _initial_line()
			_relax(o0, PackedFloat32Array(), LINE_LEVELS)
			_relax_cache[rk] = o0
			if not rp.is_empty(): AiCache.store("relax", rp, o0)
	var o: PackedFloat32Array = (_relax_cache[rk] as PackedFloat32Array).duplicate()
	_set_line(o)
	_profile()
	# hold the line straight over the flights at the profile speed and just after them, then the profile again
	if air.count(1) > 0:
		var w := PackedFloat32Array(); w.resize(road.count); w.fill(1.0)
		for i in road.count:
			if air[i] != 0:
				for k in LAND_NODES + 2: w[road.node(i - 1 + k)] = AIR_STIFF
		var o0 := o.duplicate()
		var free := PackedByteArray(); free.resize(road.count)
		for i in road.count:
			if w[i] > 1.0:
				for k in range(-30, 31): free[road.node(i + k)] = 1
		_relax(o, w, [4, 2, 1], free)
		# check again only the crests whose flights (up to 40 nodes) cross a part of the line that moved
		var redo := PackedByteArray(); redo.resize(road.count)
		for i in road.count:
			if absf(o[i] - o0[i]) > 0.05:
				for k in 41: redo[road.node(i - k)] = 1
		_set_line(o)
		_profile(redo)
	_base_cache[key] = {"off": o, "vlim": vlim.duplicate(), "air": air.duplicate(), "stop": stop_node,
		"ms": (Time.get_ticks_usec() - t0) / 1000.0}
	if AiCache.active(): AiCache.store("base", _disk_parts(), _base_cache[key])

# --- disk cache (ai_cache.gd): every static cache entry is read from disk before it is computed and written after ---

## The inputs of this driver's line and profile for the disk key: the road data, the car's PBS, strength and keep_lane
## (exact values; the in-memory keys round them).
func _disk_parts() -> Array:
	return [AiCache.road_hash(road), AiCache.pbs_hash(car.pbs), strength, keep_lane]

## The line and profile `key` (_profile_key) is in _base_cache, from disk if it was not.
func _base_has(key: String) -> bool:
	if _base_cache.has(key): return true
	if not AiCache.active(): return false
	var v: Variant = AiCache.fetch("base", _disk_parts(), TYPE_DICTIONARY)
	if v == null: return false
	_base_cache[key] = v
	return true

## The rubber band profile `k2` (_build_alt_one: strength s, top speed vt, grip g) is in _base_cache, from disk if not.
func _rb_has(k2: String, s: float, vt: float, g: float) -> bool:
	if _base_cache.has(k2): return true
	if not AiCache.active(): return false
	var v: Variant = AiCache.fetch("rb", _disk_parts() + [s, vt, g], TYPE_DICTIONARY)
	if v == null: return false
	_base_cache[k2] = v
	return true

## _cal_cache[key] (calibration `kind` of the car `pbs` with the values `params`), from disk if it was not there;
## null if neither has it.
static func _cal_get(key: String, kind: String, pbs: Dictionary, params: Array, type: int) -> Variant:
	if _cal_cache.has(key): return _cal_cache[key]
	if not AiCache.active(): return null
	var v: Variant = AiCache.fetch(kind, [AiCache.pbs_hash(pbs)] + params, type)
	if v != null: _cal_cache[key] = v
	return v

## The in-memory caches emptied (main.gd's "Clear AI cache", with AiCache.clear()): the next load computes or reads
## again. Running drivers keep what they hold.
static func clear_caches() -> void:
	_cal_cache = {}; _base_cache = {}; _relax_cache = {}

## Live change of `strength` or of rb_strength_ahead / rb_grip_behind / rb_power_behind (main.gd's panel): the profiles
## again for the new values (cached per value: the first time costs what a load does, AL1 about 1 ... 2 s), the car
## drives on from where it is (the line does not change with them). Returns the build time in ms (0 = cached).
func rebuild_profiles() -> float:
	if road == null: return 0.0
	var t0 := Time.get_ticks_usec()
	_kcap = PackedFloat32Array()
	_load_profiles()
	return (Time.get_ticks_usec() - t0) / 1000.0

## Rubber band: the local limits (curve, finish, crest caps, flights) on the cached racing line for ahead (strength
## less rb_strength_ahead) and behind (the same strength of the lateral and braking limits measured with grip_scale
## grip_hi, cal_grip, and the top speed with more engine power); cached like the base (the crest check is most of the
## cost). Leaves vlim / vmax / air / stop_node for start_here to set.
func _build_alt(key: String) -> void:
	_alt_setup()
	var line_set := false
	for hi in [false, true]: line_set = _build_alt_one(key, hi, line_set)
	rb_build_ms = float(_alt_lo.ms) + float(_alt_hi.ms)

## The rubber band profiles' settings: strength_lo, grip_hi, power_hi and vtop_hi (top_speed: a test drive, cached).
func _alt_setup() -> void:
	strength_lo = maxf(strength - rb_strength_ahead, 0.3)
	grip_hi = 1.0 + rb_grip_behind; power_hi = 1.0 + rb_power_behind
	vtop_hi = top_speed(car.pbs, power_hi)

## One of the two rubber band profiles (`hi`: behind, else ahead) into _base_cache and _alt_hi / _alt_lo (after
## _alt_setup). `line_set`: the racing line is set already (else _set_line(base_off) first); returns it for the next.
func _build_alt_one(key: String, hi: bool, line_set: bool) -> bool:
	var s := strength if hi else strength_lo
	var vt := vtop_hi if hi else 0.0
	var g := grip_hi if hi else 1.0
	var k2 := "%s|rb|%.3f|%.2f|%.3f" % [key, s, vt, g]
	if not _rb_has(k2, s, vt, g):
		if not line_set: _set_line(base_off); line_set = true
		var t0 := Time.get_ticks_usec()
		var s0 := strength
		strength = s; _vtop_ov = vt; _lim = cal_grip(car.pbs, g)
		# the flights left by the profile built just before it in a cold load (ahead: the base's, behind: the ahead
		# one's; _profile's first backward pass reads them), also when that one came from a cache: the same values
		air = ((_alt_lo if hi else _base_cache[key]) as Dictionary).air.duplicate()
		_profile()
		strength = s0; _vtop_ov = 0.0; _lim = cal
		_base_cache[k2] = {"vlim": vlim.duplicate(), "air": air.duplicate(), "ms": (Time.get_ticks_usec() - t0) / 1000.0}
		if AiCache.active(): AiCache.store("rb", _disk_parts() + [s, vt, g], _base_cache[k2])
	if hi: _alt_hi = _base_cache[k2]
	else: _alt_lo = _base_cache[k2]
	return line_set

# --- loading in steps (main.gd's loading overlay, loading.gd) ---

## The parts warm() builds, as the overlay names them, and their cost when not cached (s, AL1, about: the bar's weights).
const WARM_PARTS := ["calibration", "racing line", "rubber band profile 1/2", "rubber band profile 2/2"]
const WARM_COST := [0.4, 1.3, 0.9, 0.9]

var _warm_line_set := false

## A scratch driver for a stepped load: builds the cached parts of setup() + start_here() of car `pbs` on `r` with
## `strength_` and the rubber band `rubber_` ahead, one part per warm() call (main.gd draws a frame between them); the
## real driver's setup / start_here then finds every part in the static caches. The same code on the same inputs in
## the same order as a cold start_here (nothing random), so the same values (verify/race_setup.gd compares them).
static func warmer(pbs: Dictionary, r: TrackRoad, strength_: float, rubber_: bool) -> AiDriver:
	var w := AiDriver.new()
	var c := CarModel.new(); c.load_pbs(pbs)
	w.car = c; w.road = r; w.strength = clampf(strength_, 0.3, 1.0); w.rubber = rubber_
	return w

## The parts of this load: calibration and line, with the rubber band its two profiles.
func warm_count() -> int:
	return 4 if rubber else 2

## Part `part` is in the caches already (warm() costs nothing).
func warm_cached(part: int) -> bool:
	var nm := str(car.pbs.get("_name", "car"))
	match part:
		0: return calibrated(car.pbs)
		1: return _base_has(_profile_key())
		2:
			var s_lo := maxf(strength - rb_strength_ahead, 0.3)
			return _vtop_cached(car.pbs, 1.0 + rb_power_behind) \
				and _rb_has("%s|rb|%.3f|%.2f|%.3f" % [_profile_key(), s_lo, 0.0, 1.0], s_lo, 0.0, 1.0)
		3:
			var ps := 1.0 + rb_power_behind; var g := 1.0 + rb_grip_behind
			var vk := "%s|vtop|%.3f" % [nm, ps]
			if not _vtop_cached(car.pbs, ps) or not calibrated(car.pbs) or _cal_get("%s|grip|%.3f" % [nm, g], "grip", car.pbs, [g], TYPE_DICTIONARY) == null: return false
			var vt := float(_cal_cache[vk])
			return _rb_has("%s|rb|%.3f|%.2f|%.3f" % [_profile_key(), strength, vt, g], strength, vt, g)
	return true

## Builds part `part` (in order 0 ... warm_count() - 1): 0 = setup()'s calibration, 1 = _load_profiles' line and
## profile, 2 / 3 = _build_alt's ahead / behind profile (with their test drives: top speed, grip).
func warm(part: int) -> void:
	match part:
		0: setup(car, road, strength)
		1:
			var key := _profile_key()
			_bounds(); _build_base(key)
			base_off = (_base_cache[key] as Dictionary).off
		2: _alt_setup(); _warm_line_set = _build_alt_one(_profile_key(), false, false)
		3: _build_alt_one(_profile_key(), true, _warm_line_set)

## The car `pbs` is calibrated (calibrate() costs nothing).
static func calibrated(pbs: Dictionary) -> bool:
	return _cal_get(str(pbs.get("_name", "car")), "cal", pbs, [], TYPE_DICTIONARY) != null

## The top speed with power_scale ps is cached (memory or disk).
static func _vtop_cached(pbs: Dictionary, ps: float) -> bool:
	return _cal_get("%s|vtop|%.3f" % [str(pbs.get("_name", "car")), ps], "vtop", pbs, [ps], TYPE_FLOAT) != null

var rb_build_ms := 0.0             # time the two rubber band profiles took when built (ms, cached afterwards)

## Rubber band: vmax_lo / vmax_hi on the racing line, backward pass at their strengths / grip with their flights.
func _alt_profiles() -> void:
	var s0 := strength; var a0 := air
	for hi in [false, true]:
		var alt: Dictionary = _alt_hi if hi else _alt_lo
		strength = s0 if hi else strength_lo
		_vtop_ov = vtop_hi if hi else 0.0
		_lim = cal_grip(car.pbs, grip_hi) if hi else cal
		if hi: _lim_hi = _lim
		air = alt.air
		var lim := (alt.vlim as PackedFloat32Array).duplicate()
		var out := PackedFloat32Array(); out.resize(road.count)
		_backward(lim, out)
		if hi: vmax_hi = out
		else: vmax_lo = out
	strength = s0; air = a0; _vtop_ov = 0.0; _lim = cal

## The lateral and braking limits (as calibrate's lat / brake) with CarModel.grip_scale = g, cached per car and g:
## measured like calibrate's, each value taken as the calibrated one x the measured ratio clamped to 1 ... g (the
## grip scales the axle, braking and lateral caps, so the ratio is about g; where the steering lock limits, at low
## speed, it stays 1; the clamp keeps the measuring noise of single speeds out). g = 1: the calibration itself.
static func cal_grip(pbs: Dictionary, g: float) -> Dictionary:
	var base := calibrate(pbs)
	if g == 1.0: return base
	var key := "%s|grip|%.3f" % [str(pbs.get("_name", "car")), g]
	var hit: Variant = _cal_get(key, "grip", pbs, [g], TYPE_DICTIONARY)
	if hit != null: return hit
	var c := _test_car(pbs, g)
	var vtop := 0.0; var same := 0
	for _t in 30 * 90:
		c.drive_tick(0.0, 255, 0)
		if c.v_long > vtop + 0.02: vtop = c.v_long; same = 0
		else: same += 1
		if same > 60: break
	var brake := _brake_run(c)
	var lat: Array = []; var br: Array = []
	var lo := minf(g, 1.0); var hi := maxf(g, 1.0)
	for i in CAL_SPEEDS.size():
		var v0: float = minf(CAL_SPEEDS[i], float(base.vtop) - 1.0)
		var b0 := _lat_test(pbs, v0)
		var r := _lat_test(pbs, v0, g) / b0 if b0 > 0.1 else 1.0
		lat.append(float(base.lat[i]) * clampf(r, lo, hi))
		var rb: float = brake[i] / float(base.brake[i]) if float(base.brake[i]) > 0.1 else 1.0
		br.append(float(base.brake[i]) * clampf(rb, lo, hi))
	var out := {"lat": lat, "brake": br}
	_cal_cache[key] = out
	AiCache.store("grip", [AiCache.pbs_hash(pbs), g], out)
	return out

## Top speed on the flat with CarModel.power_scale = ps (cached per car).
static func top_speed(pbs: Dictionary, ps: float) -> float:
	var key := "%s|vtop|%.3f" % [str(pbs.get("_name", "car")), ps]
	var hit: Variant = _cal_get(key, "vtop", pbs, [ps], TYPE_FLOAT)
	if hit != null: return hit
	var c := _test_car(pbs)
	c.power_scale = ps
	var vtop := 0.0; var same := 0
	for _t in 30 * 90:
		c.drive_tick(0.0, 255, 0)
		if c.v_long > vtop + 0.02: vtop = c.v_long; same = 0
		else: same += 1
		if same > 60: break
	_cal_cache[key] = vtop
	AiCache.store("vtop", [AiCache.pbs_hash(pbs), ps], vtop)
	return vtop

var build_ms := 0.0                # time the cached line + profile took (ms; 0 = this driver did not build them)

func restart() -> void:
	steer_trim = 0.0; grip_f = 1.0; us_level = 0.0; _us_out_prev = 0.0; stuck_t = 0.0; thr_hold = 0.6
	spin = Spin.NONE; turn_wait = false; turn_legs = 0; spins = 0; turns = 0; catch_w = 0.0; _slip_t = SLIP_HOLD
	progress = float(car.segment); best_progress = progress
	laps = 0; lap_ticks = PackedInt32Array(); _lap_start = 0; ticks = 0; finished = false; crossed = false; fin_side = 0
	fin_stop = -1.0; race_done = false
	car.grip_scale = 1.0
	launching = car.selector != 3 and absf(car.v_long) < 0.5; launch_run = false; _held = false; steer_corner = 0.0
	rj_len = 0.0; rj_end = 0.0; rj_exit = false; _touch = 0; rejoins = 0; _rj_pending = true; _offset_prev = offset; _rj_contact = 0; _rj_was_off = false; _rj_air = 0; _rj_crash = false; _rj_pre = 0.0
	rb_k = 0.0; rb_far = 0.0; rb_gap = 0.0; player_prog = NAN; player_neutral = true
	if rubber: car.power_scale = 1.0
	rc.reset()
	lz_on = false; lz_fixed = false; lz_need = -1.0; _lz_check = 0

## The usable range of the line per node (car centre, m from the node, + = right): the verges less LINE_MARGIN; with
## keep_lane on an open road the right-hand outer lane only. Later stages (traffic) can narrow lat_lo / lat_hi further
## before the line is built (not part of the cache key yet).
func _bounds() -> void:
	var n := road.count
	lat_lo.resize(n); lat_hi.resize(n)
	for i in n:
		var lo := -road.verge_l[i] + LINE_MARGIN
		var hi := road.verge_r[i] - LINE_MARGIN
		if keep_lane and not road.closed:
			var w := road.verge_r[i] / maxi(road.lanes_r[i], 1)
			lo = maxf(lo, road.verge_r[i] - w + 0.5)
			hi = minf(hi, road.verge_r[i] - 0.5)
		if lo > hi: lo = (lo + hi) * 0.5; hi = lo
		lat_lo[i] = lo; lat_hi[i] = hi

func _initial_line() -> PackedFloat32Array:
	var o := PackedFloat32Array(); o.resize(road.count)
	for i in road.count: o[i] = (lat_lo[i] + lat_hi[i]) * 0.5
	return o

## Minimum curvature line within [lat_lo, lat_hi]: minimises sum w_j |P(j-1) - 2 P(j) + P(j+1)|^2 over the line points
## P(j) = node + right x o(j) by Gauss-Seidel sweeps (over-relaxed, clamped to the range), coarse to fine: at level k
## only every k-th node moves (its range the narrowest within +-k/2, its weight the largest), the nodes between are
## interpolated. Circuits wrap; open roads have free ends. w empty = all 1; free (not empty): only the nodes marked
## there move.
func _relax(o: PackedFloat32Array, w: PackedFloat32Array, levels: Array, free := PackedByteArray()) -> void:
	var all_free := free.size() != road.count
	var n := road.count
	for k: int in levels:
		var idx := PackedInt32Array()
		if road.closed:
			var m_count := maxi(int(roundf(float(n) / k)), 8)
			for m in m_count: idx.append(int(roundf(float(m) * n / m_count)) % n)
		else:
			var i := 0
			while i < n - 1: idx.append(i); i += k
			idx.append(n - 1)
		var mc := idx.size()
		var bx := PackedFloat32Array(); var bz := PackedFloat32Array()
		var rx := PackedFloat32Array(); var rz := PackedFloat32Array()
		var lo := PackedFloat32Array(); var hi := PackedFloat32Array(); var cw := PackedFloat32Array()
		var co := PackedFloat32Array()
		bx.resize(mc); bz.resize(mc); rx.resize(mc); rz.resize(mc)
		lo.resize(mc); hi.resize(mc); cw.resize(mc); co.resize(mc)
		for m in mc:
			var i := idx[m]
			var h := road.heading[i]
			bx[m] = road.pos[i].x; bz[m] = road.pos[i].z
			rx[m] = -cos(h); rz[m] = sin(h)
			var l := -INF; var u := INF; var ww := 0.0
			for d in range(-(k / 2), k / 2 + 1):
				var j := i + d
				if not road.closed and (j < 0 or j >= n): continue
				j = road.node(j)
				l = maxf(l, lat_lo[j]); u = minf(u, lat_hi[j])
				ww = maxf(ww, w[j] if w.size() == n else 1.0)
			if l > u: l = (l + u) * 0.5; u = l
			lo[m] = l; hi[m] = u; cw[m] = ww
			co[m] = clampf(o[i], l, u)
		var closed := road.closed
		for _it in LINE_ITERS:
			for m in mc:
				if not all_free and free[idx[m]] == 0: continue
				# terms j = m-1 (coef 1), m (-2), m+1 (1), each the second difference at j without m's own offset
				var num := 0.0; var den := 0.0
				for t in 3:
					var j := m - 1 + t
					var coef := -2.0 if t == 1 else 1.0
					if not closed and (j < 1 or j > mc - 2): continue
					var j0 := posmod(j - 1, mc); var j1 := posmod(j, mc); var j2 := posmod(j + 1, mc)
					var dx := bx[j0] + rx[j0] * co[j0] - 2.0 * (bx[j1] + rx[j1] * co[j1]) + bx[j2] + rx[j2] * co[j2]
					var dz := bz[j0] + rz[j0] * co[j0] - 2.0 * (bz[j1] + rz[j1] * co[j1]) + bz[j2] + rz[j2] * co[j2]
					dx -= coef * rx[m] * co[m]; dz -= coef * rz[m] * co[m]
					var cwj := cw[j1]
					num += cwj * coef * (rx[m] * dx + rz[m] * dz); den += cwj * coef * coef
				if den <= 0.0: continue
				var target := -num / den
				co[m] = clampf(co[m] + 1.6 * (target - co[m]), lo[m], hi[m])
		# back to all nodes: the moved ones, linear in between
		for m in mc:
			var i0 := idx[m]
			if all_free or free[i0] != 0: o[i0] = co[m]
			if not closed and m == mc - 1: break
			var m1 := (m + 1) % mc
			var i1 := idx[m1]
			var gap := posmod(i1 - i0, n) if closed else i1 - i0
			for d in range(1, gap):
				var j := road.node(i0 + d)
				if not all_free and free[j] == 0: continue
				o[j] = clampf(lerpf(co[m], co[m1], float(d) / gap), lat_lo[j], lat_hi[j])

## Line points, lengths (and the length up to each node) and curvature from the offsets `o`.
func _set_line(o: PackedFloat32Array) -> void:
	var n := road.count
	line_off = o.duplicate()
	pts.resize(n); slen.resize(n); curv.resize(n); cum.resize(n)
	for i in n:
		var h := road.heading[i]
		var p := road.pos[i]
		pts[i] = Vector2(p.x, p.z) + Vector2(-cos(h), sin(h)) * line_off[i]
	for i in n:
		slen[i] = maxf(pts[i].distance_to(pts[road.node(i + 1)]), 0.1) if (road.closed or i < n - 1) else 6.0
	for i in n: cum[i] = 0.0 if i == 0 else cum[i - 1] + slen[i - 1]
	var raw_k := PackedFloat32Array(); raw_k.resize(n)
	for i in n:
		if not road.closed and (i == 0 or i >= n - 1): raw_k[i] = 0.0; continue
		var a := pts[road.node(i)] - pts[road.node(i - 1)]
		var b := pts[road.node(i + 1)] - pts[road.node(i)]
		var da := wrapf(atan2(b.x, b.y) - atan2(a.x, a.y), -PI, PI)      # + = left (heading positive = left)
		raw_k[i] = da / maxf((a.length() + b.length()) * 0.5, 0.1)
	for i in n:
		var s := 0.0; var w := 0.0
		for k in range(-CURV_SMOOTH, CURV_SMOOTH + 1):
			var j := i + k
			if not road.closed and (j < 0 or j >= n): continue
			s += raw_k[road.node(j)]; w += 1.0
		curv[i] = s / w

# --- speed profile ---

## Highest speed whose calibrated lateral limit x strength holds curvature k; at node i (>= 0) with the road's grip
## change there (grip_c).
func v_for_curv(k: float, i := -1) -> float:
	k = absf(k)
	var vtop := _vtop()
	if k < 1e-5: return vtop
	if _kcap_strength != strength or _kcap_vtop != vtop or not is_same(_kcap_lim, _lim) or _kcap.is_empty():
		# the curvature each speed vtop, vtop - 0.5, ... holds (the lateral limit is not monotonic in v: scanned)
		_kcap_strength = strength; _kcap_vtop = vtop; _kcap_lim = _lim; _kcap = PackedFloat32Array()
		var v := vtop
		while v > 3.0:
			_kcap.append(strength * lat_limit(v) / (v * v)); v -= 0.5
		_kcap_top = _block_tops(_kcap)
	var c := strength * grip_c(i) if i >= 0 else 0.0
	return _search_speed(_kcap, _kcap_top, c, vtop, k)

const KCAP_BLOCK := 16

## The largest entry of every KCAP_BLOCK entries of a v_for_curv table.
static func _block_tops(tab: PackedFloat32Array) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for m in tab.size():
		if m % KCAP_BLOCK == 0: out.append(tab[m])
		elif tab[m] > out[out.size() - 1]: out[out.size() - 1] = tab[m]
	return out

## v_for_curv's search: the first entry m of `tab` (speed vt - m / 2) with tab[m] + c / speed >= k, as a speed; 3 without
## one. A block none of whose entries can reach k (its largest entry `tops`, c at the block's best speed) is passed over.
static func _search_speed(tab: PackedFloat32Array, tops: PackedFloat32Array, c: float, vt: float, k: float) -> float:
	var n := tab.size()
	for b in tops.size():
		var m0 := b * KCAP_BLOCK; var m1 := mini(m0 + KCAP_BLOCK, n)
		if tops[b] + c / (vt - 0.5 * (m1 - 1 if c > 0.0 else m0)) < k: continue
		for m in range(m0, m1):
			if tab[m] + c / (vt - 0.5 * m) >= k: return vt - 0.5 * m
	return 3.0

## The road's change of the grip at node i per m/s of speed (CarModel._track_bonus, 0x4071c: added to the lateral cap
## and the axle limits): vertical curvature x 4 (x 1.5 when compressed), plus |roll| / 64 (the road's bank stands in
## for the car's roll). Losses over a crest count fully, gains (dips, banks) half. The bonus acts per tick, so the
## vertical curvature is taken over 5 nodes, of the slope with single-node glitches taken out (median of 3; TR4 node
## 436 has one).
func grip_c(i: int) -> float:
	return road_tab().grip[i]

func _grip_c_at(i: int) -> float:
	var a := i - 2; var b := i + 3
	if not road.closed: a = maxi(a, 1); b = mini(b, road.count - 2)
	var c := 0.0
	if b > a:
		var step := (_slope_med(b) - _slope_med(a)) / float(b - a)
		c = sin(floorf(roundf(step * 16384.0 / TAU) / 16.0) * TAU / 1024.0) * 4.0
	if c > 0.0: c *= 1.5 * 0.5
	else: c = minf(c + CREST_LOSS_FREE, 0.0) * CREST_LOSS_SHARE
	var bank := absf(asin(clampf(road.right[i].y, -1.0, 1.0)))
	return c + bank / CarModel.ANGLE_UNIT / 64.0 * 0.5

## The road's grip bonus (m/s^2) the car gets at speed v (CarModel._track_bonus, 0x4071c) on its node and the next, the
## lower of the two (the physics uses the previous tick's: one tick late for a crest's step): vertical part per node
## as the game quantises it, plus the roll part with the car's roll now.
func _bonus_ahead(v: float) -> float:
	var b := INF
	for d in 2:
		var q := floorf(roundf(road.slope_step(road.node(car.segment + d)) * 16384.0 / TAU) / 16.0)
		var x := sin(q * TAU / 1024.0) * absf(v) * 4.0
		if x > 0.0: x *= 1.5
		b = minf(b, x)
	return b + absf(car.roll) / CarModel.ANGLE_UNIT * absf(v) / 64.0

func _slope_med(i: int) -> float:
	var x := road.slope[road.node(i - 1)]; var y := road.slope[road.node(i)]; var z := road.slope[road.node(i + 1)]
	return maxf(minf(x, y), minf(maxf(x, y), z))

var _kcap := PackedFloat32Array()
var _kcap_top := PackedFloat32Array()   # its _block_tops
var _kcap_strength := -1.0
var _kcap_lim := {}
var _kcap_vtop := -1.0

## The profile's top speed: the calibrated one (or the rubber band's with more power while building that profile).
func _vtop() -> float:
	return _vtop_ov if _vtop_ov > 0.0 else float(cal.vtop)

## The calibrated limits (the behind profile's boosted ones while it is built: _lim).
func lat_limit(v: float) -> float:
	return _interp(_lim.lat if not _lim.is_empty() else cal.lat, v)

func brake_decel(v: float) -> float:
	return _interp(_lim.brake if not _lim.is_empty() else cal.brake, v)

static func _interp(tab: Array, v: float) -> float:
	# the first entry i with v <= CAL_SPEEDS[i], without a search: from 10 on (i = 1) every 5 m/s
	if v <= CAL_SPEEDS[0]: return tab[0]
	if not v <= CAL_SPEEDS[CAL_SPEEDS.size() - 1]: return tab[tab.size() - 1]
	var i := maxi(int(ceilf(v / 5.0)) - 1, 1)
	if v > CAL_SPEEDS[i]: i += 1                               # (the division rounded down onto the entry)
	var a: float = CAL_SPEEDS[i - 1]; var b: float = CAL_SPEEDS[i]
	return lerpf(tab[i - 1], tab[i], (v - a) / (b - a))

func _profile(redo := PackedByteArray()) -> void:
	var n := road.count
	vlim.resize(n); vmax.resize(n)
	for i in n: vlim[i] = v_for_curv(curv[i], i)
	if not road.closed:
		# past the finish line nothing limits the profile before it (the driver brakes to a stop there, _past_line)
		stop_node = clampi(RaceEnd.finish_segment(road) + 1, 20, n - 10)
		for i in range(stop_node, n): vlim[i] = _vtop()
	else:
		stop_node = -1
	_backward(vlim, vmax)
	# crests: where the car would fly (ballistic, as CarModel._vertical), the line must stay within AIR_DEV of the
	# straight flight path and the landing must be slow enough for the profile there (no braking in the air);
	# else the crest is capped at the fastest safe speed (the speed may also be low enough not to take off at all)
	# two rounds: the second sees the flights of the first (no braking in the air, see _backward)
	# redo (not empty): only the crests marked there are checked again, the others keep the last call's result
	# (_crest: per round and node the cap, take-off and landing node)
	var reuse := redo.size() == n and _crest.size() == 2 * n * 3
	if not reuse: _crest.resize(2 * n * 3)
	air.resize(n)
	for rnd in 2:
		air.fill(0)
		for i in n:
			if not road.closed and (i >= n - 3 or i >= stop_node): break      # no crest caps past the finish line
			if road.slope_step(i) >= -0.002 and road.slope_step(road.node(i - 1)) >= -0.002: continue
			var r := (rnd * n + i) * 3
			if not reuse or redo[i] != 0:
				# the flight is not monotonic in the speed (kinks of the road): the cap is just below the slowest unsafe speed;
				# below _takeoff_speed there is no take-off at all (the same steps of 1 m/s from 14 on)
				var v := 14.0 + maxf(floorf(_takeoff_speed(i) - 15.0), 0.0)
				while v < vmax[i] and _flight_ok(i, v + 1.0): v += 1.0
				_crest[r] = v if v < vmax[i] else INF
				# the flight that remains at the profile speed
				_flight_ok(i, minf(v, vmax[i]))
				_crest[r + 1] = _fl_from; _crest[r + 2] = _fl_land if _fl_air >= AIR_MIN_TICKS else _fl_from
			vlim[i] = minf(vlim[i], _crest[r])
			var j := int(_crest[r + 1])
			while j != int(_crest[r + 2]) and j - int(_crest[r + 1]) < n:
				air[road.node(j)] = 1; j += 1
		_backward(vlim, vmax)

var _crest := PackedFloat32Array()

## Speed below which the car cannot take off near node i (saves most of the crest check's time). The car leaves the
## road when the road drops 0.25 m (AIR_HEIGHT) below its parabola (1.245 x 1.5 g = 18.3 m/s^2 down, 1.25 v ahead);
## with the slope falling by at most D within the next 16 nodes the road drops at most D x below the take-off tangent,
## which beats the parabola by at most (1.25 v D)^2 / 36.6: no take-off while that stays below 0.25 (here 0.12, margin).
func _takeoff_speed(i: int) -> float:
	var hi := -INF; var lo := INF
	for k in range(-1, 17):
		var j := i + k
		if not road.closed and (j < 0 or j >= road.count): continue
		var sl := road.slope[road.node(j)]
		hi = maxf(hi, sl); lo = minf(lo, sl)
	if hi - lo < 1e-4: return INF
	return sqrt(0.12 * 36.6) / (1.25 * (hi - lo))

## Backward pass: v_i^2 <= v_(i+1)^2 + 2 a ds / 1.25 (the position advances 1.25 x v x dt, 0x41241), a = the
## calibrated braking deceleration x strength, less what the curve's lateral acceleration takes of the grip (friction
## circle) and the downhill slope force (+0x3e1).
func _backward(lim: PackedFloat32Array, out: PackedFloat32Array) -> void:
	var n := road.count
	for i in n: out[i] = lim[i]
	var rounds := 2 if road.closed else 1
	for _r in rounds:
		var i := n - 2 if not road.closed else n - 1
		while i >= 0:
			var vn := out[road.node(i + 1)]
			# the tyres share their grip: braking in a curve leaves sqrt(1 - (lateral / limit)^2) of the deceleration
			var u := absf(curv[i]) * vn * vn / maxf(lat_limit(vn), 1.0)
			var a := strength * brake_decel(vn) * sqrt(maxf(1.0 - u * u, 0.1))
			var sl := road.slope[i]
			if sl < 0.0: a -= CarModel.G * sin(-sl)
			a = maxf(a, 2.0)
			# in the air: no braking, and the nose-down pitch speeds the car up on a downhill
			if air.size() == n and air[i] != 0: a = 0.3 - CarModel.G * maxf(sin(-sl), 0.0)
			out[i] = minf(lim[i], sqrt(maxf(vn * vn + 2.0 * a * slen[i] / CarModel.POS_SCALE, 1.0)))
			i -= 1

const AIR_DEV := 1.5               # m the line may leave the straight flight path of a jump
const AIR_MIN_TICKS := 4           # shorter hops do not count as flights

## Is a take-off at node i with speed v safe? Flight as CarModel._vertical: vy from the road slope, 1.5 g per tick,
## height + 1.245 x vy per s, airborne while more than AIR_HEIGHT above the road; the road ahead along the line.
func _flight_ok(i: int, v: float) -> bool:
	_fl_air = 0
	var vy := v * sin(road.slope[i])
	var y := 0.0
	var gt := CarModel.G_TICK * 1.5
	var dir := (pts[road.node(i + 1)] - pts[i]).normalized()
	var j := i; var u := 0.0                         # position on the line: node j + u metres
	var step := 1.25 * v / TICK
	var at := 0; var land := -1; var dev := 0.0; var i0 := i; var bounced := false
	for t in 90:
		vy -= gt
		y += 1.245 * vy / TICK
		u += step
		while u > slen[road.node(j)]:
			u -= slen[road.node(j)]; j += 1
			if not road.closed and j >= road.count - 1: return true
		var a := road.pos[road.node(j)]; var b := road.pos[road.node(j + 1)]
		var ry := lerpf(a.y, b.y, u / slen[road.node(j)]) - road.pos[i].y
		if y <= ry:
			if at > 20 and not bounced:
				# the bounce after a long jump (CarModel._vertical: vy + air_ticks / 4 x G_TICK)
				bounced = true; y = ry
				vy = v * sin(road.slope[road.node(j)]) + floorf(at / 4.0) * CarModel.G_TICK
				continue
			if at > 0: land = j; break
			if t > 12: return true                       # no take-off near this node
			y = ry; vy = v * sin(road.slope[road.node(j)])
			continue
		if y - ry < CarModel.AIR_HEIGHT and at == 0: continue
		if y - ry < CarModel.AIR_HEIGHT and bounced and y > ry: continue
		if at == 0: dir = (pts[road.node(j + 1)] - pts[road.node(j)]).normalized(); i0 = j
		at += 1
		var lp := pts[road.node(j)].lerp(pts[road.node(j + 1)], u / slen[road.node(j)])
		var rel := lp - pts[i0]
		dev = maxf(dev, absf(rel.x * dir.y - rel.y * dir.x))
	_fl_air = at; _fl_from = i0; _fl_land = land if land >= 0 else j
	if at < AIR_MIN_TICKS: return true
	if land < 0 or dev > AIR_DEV: return false
	return v <= vmax[road.node(land)] + 0.5

## The grip factor the car has this tick from the rubber band (1 without it; past the finish line 1: the stop brakes
## with the full pedal there anyway). Scales the calibrated braking deceleration of the brake pedal's feed-forward.
func _grip_now() -> float:
	return car.grip_scale if rubber and rb_k > 0.0 else 1.0

## Profile speed at fractional node f.
## With the rubber band acting (rb_k != 0) the blend towards the ahead or behind profile.
func profile_at(f: float) -> float:
	var i := int(floorf(f))
	var a := road.node(i); var b := road.node(i + 1)
	var v := lerpf(vmax[a], vmax[b], f - floorf(f))
	if rb_k == 0.0 or vmax_hi.size() != vmax.size(): return v
	var alt := vmax_hi if rb_k > 0.0 else vmax_lo
	return lerpf(v, lerpf(alt[a], alt[b], f - floorf(f)), absf(rb_k))

## The rubber band's ahead cap on the target speed (speed_factor x cap_ref; inputs()); INF behind, neutral or off.
func rb_cap() -> float:
	return speed_factor() * cap_ref() if rb_k < 0.0 else INF

## The speed the driver really drives unhindered at fractional node f: the profile (profile_at, the rubber band's
## blend) under the rubber band's ahead cap (rb_cap), as inputs() targets it. Racecraft's own speed (held up, pass
## trigger, meeting place, gain check).
func target_at(f: float) -> float:
	return minf(profile_at(f), rb_cap())

## Racecraft's limits: what the profile the driver follows uses at this moment. profile_at blends the base profile
## towards the ahead one (strength_lo, i.e. strength_eff()) or the behind one (strength x the limits measured with
## grip_hi, cal_grip) by |rb_k|; these blend the same limits the same way. Without the rubber band acting (rb_k 0):
## strength x the calibrated limit, exactly as before. Lateral limit (m/s^2) at speed v:
func lat_eff(v: float) -> float:
	var l := strength * lat_limit(v)
	if rb_k == 0.0 or vmax_hi.size() != vmax.size(): return l
	if rb_k < 0.0: return lerpf(l, strength_lo * lat_limit(v), -rb_k)
	return lerpf(l, strength * _interp(_lim_hi.lat, v), rb_k)

## ... the braking deceleration (m/s^2) at speed v, the same way.
func brake_eff(v: float) -> float:
	var l := strength * brake_decel(v)
	if rb_k == 0.0 or vmax_hi.size() != vmax.size(): return l
	if rb_k < 0.0: return lerpf(l, strength_lo * brake_decel(v), -rb_k)
	return lerpf(l, strength * _interp(_lim_hi.brake, v), rb_k)

## ... the top speed of the full-throttle estimates (_lazy_need, racecraft's gain check) the same way: behind, the
## base one blended towards vtop_hi (the behind profile's, with the more power of power_hi) by rb_k; else the base one.
func vtop_eff() -> float:
	var vt := float(cal.vtop)
	if rubber and rb_k > 0.0 and vtop_hi > 0.0: vt = lerpf(vt, vtop_hi, rb_k)
	return vt

## ... and the curve limit (v_for_curv) the same way: the base one blended by |rb_k| with the one at the ahead profile's
## strength or the behind profile's grip_hi limits and top speed (as _build_alt builds them).
func v_curv_eff(k: float, i := -1) -> float:
	var v := v_for_curv(k, i)
	if rb_k == 0.0 or vmax_hi.size() != vmax.size(): return v
	var hi := rb_k > 0.0
	var lim: Dictionary = _lim_hi if hi else cal
	var va := _curv_speed(absf(k), i, strength if hi else strength_lo, lim, vtop_hi if hi else float(cal.vtop),
			_kcap_hi if hi else _kcap_lo)
	return lerpf(v, va, absf(rb_k))

var _kcap_lo := {}                 # v_curv_eff's tables for the ahead / behind limits (as _kcap)
var _kcap_hi := {}

## v_for_curv's search with explicit strength s, limits lim and top speed vt (table cached in `cache`).
func _curv_speed(k: float, i: int, s: float, lim: Dictionary, vt: float, cache: Dictionary) -> float:
	if k < 1e-5: return vt
	if cache.get("s", -1.0) != s or cache.get("vt", -1.0) != vt or not is_same(cache.get("lim"), lim):
		var t := PackedFloat32Array(); var v := vt
		while v > 3.0:
			t.append(s * _interp(lim.lat, v) / (v * v)); v -= 0.5
		cache.s = s; cache.vt = vt; cache.lim = lim; cache.t = t; cache.b = _block_tops(t)
	return _search_speed(cache.t, cache.b, s * grip_c(i) if i >= 0 else 0.0, vt, k)

# --- driving ---

## Fractional node of the car on the line: segment + distance along / segment length.
func car_f() -> float:
	return node_f(car)

## The same for any car on this road (the player for the rubber band).
func node_f(c: CarModel) -> float:
	var s := c.segment
	var u := road.along(s, c.pos) / maxf(slen[road.node(s)], 0.1)
	return float(s) + clampf(u, -0.5, 1.5)

## The pursuit's look-ahead at speed v (m along the road; LOOK_TIME of travel + 5 m, 8 ... 55 m). With the feed-forward
## exact, the steering law below makes the error e to the reference obey e'' = -2 e / L^2 - 2 e' / L over the distance
## travelled (' = d/dm): a damped return (damping 1/sqrt 2) that the tactics' model run uses (AiTactics.lag).
static func look_at(v: float) -> float:
	return clampf(5.0 + LOOK_TIME * 1.25 * absf(v), 8.0, 55.0)

## Control quantities for the next tick: [steering angle +0x18 (units, + = left), throttle pedal 0..255, brake pedal
## 0..255] (CarModel.drive_tick). The pedal logic below works in 0..1 and is scaled at the end.
func inputs() -> Array:
	var v := car.v_long
	var f := car_f()
	# --- pedals: the profile a short lead ahead (PEDAL_LEAD s + 2 m; the profile already brakes in time) ---
	var lead := 1.25 * maxf(v, 0.0) * PEDAL_LEAD + 2.0
	var vt := INF
	var k := 0.0
	while true:
		vt = minf(vt, profile_at(f + minf(k, lead) / 6.0))
		if k >= lead: break
		k += 3.0
	# the profile's own deceleration there (m/s^2, from v^2 over the next node)
	var fa := f + lead / 6.0
	var ds := slen[road.node(int(floorf(fa)))] / CarModel.POS_SCALE
	var v1 := profile_at(fa + 1.0)
	# rubber band ahead: the target capped below the top speed (straights; racecraft plans with it too: target_at)
	var vcap := rb_cap()
	if vt > vcap: vt = vcap; v1 = minf(v1, vcap)
	# racecraft (other cars): following: the target capped, with the deceleration it needs as the brake's
	# feed-forward (rc.cap is INF without other cars)
	var rc_dec := 0.0
	if rc.cap < vt: vt = rc.cap; v1 = minf(v1, rc.cap); rc_dec = rc.cap_dec
	var dec := maxf((vt * vt - v1 * v1) / (2.0 * ds), 0.0) if v1 < vt else 0.0
	if rc_dec > dec: dec = rc_dec
	var thr := 0.0; var brk := 0.0
	var e := vt - v
	if dec > 1.2 or e < -1.0:
		# brake pedal: the profile's deceleration (calibrated at BRAKE_MAX; about 1 m/s^2 comes from coasting) less the
		# speed error, continuous into the throttle when the car is slower than the profile (dead band: no flicker)
		var x := BRAKE_MAX * maxf(dec - 1.0, 0.0) / maxf(brake_decel(v) * _grip_now(), 1.0) - BRAKE_GAIN * e
		if x > 0.02: brk = minf(x, BRAKE_MAX)
		elif x < -0.02: thr = clampf(-x * 2.0, 0.0, clampf(thr_hold + 0.3 * e, 0.0, 1.0))
	elif e < -0.3:
		thr = clampf(thr_hold * (1.0 + e) / 0.7, 0.0, 1.0)   # lift
	else:
		# throttle: learned holding pedal + proportional part; the holding pedal adapts while the car is near its target
		if e < 3.0: thr_hold = clampf(thr_hold + 0.004 * e, 0.3, 1.0)
		thr = clampf(thr_hold + 0.3 * e, 0.0, 1.0)
	# open roads past the finish line: much more grip (CarModel.grip_scale, a Reloaded addition: axle limits, lateral
	# and braking caps) and brake to a stop (eased while the front slides and within the boosted friction circle,
	# below); standing: hold it with half the pedal. The steering follows the finish side (_finish_side).
	if _past_line():
		car.grip_scale = FINISH_GRIP
		thr = 0.0; brk = BRAKE_MAX if absf(v) >= 3.0 else 0.5
		# with other cars: to its parking place (_finish_side): under the speed that stops it there at FINISH_PARK_DEC
		# (positions advance POS_SCALE x speed): the deceleration that needs as the profile's brake pedal plus the speed
		# error; slower than that it rolls, below FINISH_PARK_CREEP it creeps on; at the place (or past it) it holds
		if fin_stop >= 0.0:
			var dist := AiTactics._dist(self, f, fin_stop)
			if dist > 0.5:
				var vp := sqrt(2.0 * FINISH_PARK_DEC * dist / CarModel.POS_SCALE)
				var need := CarModel.POS_SCALE * v * v / (2.0 * dist)
				brk = 0.0
				if v > vp - 1.0:
					brk = clampf(BRAKE_MAX * (need - 1.0) / maxf(brake_decel(maxf(v, 1.0)) * _grip_now(), 1.0)
						+ FINISH_PARK_GAIN * (v - vp), 0.0, BRAKE_MAX)
				elif v < minf(vp, FINISH_PARK_CREEP): thr = 0.15
			elif absf(v) >= 3.0: brk = BRAKE_MAX
	# rubber band behind: more grip (CarModel.grip_scale; the behind profile is built for it: faster corners, later
	# braking) and a little more engine power on straights (CarModel.power_scale); untouched with the rubber band off.
	# Past the finish line rb_k is 0 and FINISH_GRIP above stays.
	if rubber:
		if not _past_line(): car.grip_scale = lerpf(1.0, grip_hi, maxf(rb_k, 0.0))
		var ul := absf(_curv_at(f + 1.25 * absf(v) * STEER_LEAD / 6.0)) * v * v / maxf(lat_limit(absf(v)), 1.0)
		var straight := clampf((RB_POWER_LAT[1] - ul) / (RB_POWER_LAT[1] - RB_POWER_LAT[0]), 0.0, 1.0)
		car.power_scale = lerpf(1.0, power_hi, maxf(rb_k, 0.0) * straight)
	# front axle sliding (CarModel front_flags 4) while braking: ease off so the front tyres grip and steer again
	if brk > 0.3 and car.front_flags & 4 != 0: brk = 0.3
	# --- steering: feed-forward of the reference's curvature a little ahead + pure pursuit of the error to it. The
	# reference is the line + offset + the rejoin shift (the merge back onto the line, _rejoin_update) ---
	var look := look_at(v)
	var f_ff := f + 1.25 * absf(v) * STEER_LEAD / 6.0
	var s := car.segment
	var a := pts[road.node(s)]; var b := pts[road.node(s + 1)]
	# the line's direction at the car: the tangents at both nodes interpolated along the segment (the chord's own
	# direction steps by the curvature x 6 m at every node; x the look-ahead that flipped the steering every tick)
	var u := clampf(f - float(s), 0.0, 1.0)
	var dir := _tangent(s).lerp(_tangent(s + 1), u).normalized()
	var rgt := Vector2(-dir.y, dir.x)
	var err0 := (car.pos - a.lerp(b, u)).dot(rgt) - offset        # car right of the (offset) line, m
	# the car's course (its velocity's direction) left of the line's direction; standing or slow: its heading. The
	# heading alone made a sliding car look as if it pointed back to the line (AL3 911: nose in, sliding out 8 m)
	var course := car.heading
	if car.vel.length() > COURSE_V: course = atan2(car.vel.x, car.vel.y)
	var psi0 := wrapf(course - atan2(dir.x, dir.y), -PI, PI)
	# the reference's base: a racecraft path's lateral (ai_tactics.gd), the lazy line's held side and its window
	# (_lazy_update), else the line; the rejoin works on top
	_lazy_update(f, err0, v)
	var rcs := base_shift(f)
	if rc.active or lz_on or fin_side != 0:
		err0 -= rcs.x; psi0 = wrapf(psi0 + atan(rcs.y), -PI, PI)
	var rj := _rejoin_update(f, err0, psi0, v)
	# the reference never lies off the road (EDGE_MARGIN inside the verges), except a gravel exit's first stage, which
	# starts at the car's place on the shoulder and leaves it by the shortest way
	var edge := _clamp_ref(f, rj) if not rj_exit else NAN
	_ref_clamped = not is_nan(edge)
	if _ref_clamped: rj = _edge_shift(f, edge)
	var err_r := err0 - rj.x                                       # car right of the reference
	var psi := psi0 + atan(rj.y)                                   # car heading left of the reference's direction
	var kline := _curv_at(f_ff)                                    # the line's own curvature (its corners)
	var kff := kline - _rejoin_at(f_ff).z
	if rc.active or lz_on or fin_side != 0: kff -= base_shift(f_ff).z
	if _ref_clamped: kff = rc.k_lat(self, road.node(int(floorf(f_ff))), edge)   # along the edge: its own curve
	# wanted curvature, + = left; during the countdown only the reference's own curve (no pursuit: the wheel stands
	# still, a pursuit at a standstill only turned it)
	var kd := kff if hold else kff + 2.0 * (err_r - look * sin(psi)) / (look * look)
	var alpha := atan2(err_r - look * sin(psi), look)
	# wanted effective front axle angle: curvature / calibrated gain (_eff_for_curv, geometric at walking pace), plus a
	# correction integrated from the measured path curvature (yaw rate / v) against the wanted one
	# on a banked road the heading is also pulled by the roll (CarModel._roll_pull, 0x41565): that share of the path
	# curvature needs no steering
	var kroll := _roll_pull_curv()
	var kyaw := kd - kroll
	# filtered (GRIP_F_RATE per tick): the axle limits move every tick with the load transfer and the vertical curvature,
	# and a gain that follows them flipped the steering (reversals 120 -> 190 per run)
	if car.on_ground: grip_f += (_grip_factor() - grip_f) * GRIP_F_RATE
	var g := gain(absf(v))
	var eff := _eff_for_curv(kyaw, v)
	var us := 0.0
	if _touch > 0: _touch -= 1
	if v > 8.0 and car.on_ground and car.air_ticks == 0 and not car.crashed:
		var kact := deg_to_rad(car.yaw * CarModel.YAW_UNIT) / v
		# the limit is wider where the trim takes steering away (TRIM_LESS: on banks the car turns in up to 5 x more
		# than the flat-ground gain says, TR4 300 ... 335) than where it adds steering (TRIM_MAX: a front at its limit
		# does not turn more with more lock; that is the understeer rule's)
		# not while touching another car: its push turns the car (CarCollision's yaw), not the tyres; integrated, the trim
		# held the steering against the push and turned the car off the road when the contact ended
		var tr := steer_trim + ((kyaw - kact) / g * TRIM_GAIN if _touch == 0 else 0.0)
		var less := tr * kyaw < 0.0
		steer_trim = clampf(tr, -TRIM_LESS if less else -TRIM_MAX, TRIM_MAX if not less else TRIM_LESS) if kyaw != 0.0 \
			else clampf(tr, -TRIM_MAX, TRIM_MAX)
		us = _understeer(kyaw, kact, kline, err_r, psi, v)
	else:
		steer_trim *= 0.9
	us_level = 0.0 if us < 0.0 else maxf(us, us_level * US_DECAY)
	eff += steer_trim
	# not past the front's peak: more lock than about the angle of the calibrated lateral limit (eff_peak) only makes
	# the front slide (AL3 911 at 60 m/s went to the lock 30 and turned less than at 15); the trim does not wind up there
	_eff_capped = false
	if absf(v) > EFF_CAP_V0 and car.on_ground:
		var cap := lerpf(EFF_LOCK, EFF_CAP_K * float(cal.get("eff_peak", EFF_LOCK)), smoothstep(EFF_CAP_V0, EFF_CAP_V1, absf(v)))
		if absf(eff) > cap:
			if steer_trim * eff > 0.0: steer_trim -= signf(steer_trim) * minf(absf(eff) - cap, absf(steer_trim))
			eff = signf(eff) * cap; _eff_capped = true
	# catching a slide (2026-12-09): with the body slipping more than CATCH_SLIP_LO (a hit, a spin starting) the front wheels
	# turn towards the velocity (counter-steering: eff = the slip angle, at most the lock), fully from CATCH_SLIP_HI, and
	# the pedals come off. The pursuit takes the car's course, so it never saw the nose swinging round and steered with the
	# rotation (the owner's AL2 log: +16 units into a yaw of 125 deg/s). Sliding backwards (slip beyond 90 deg): straight.
	catch_w = 0.0
	var beta := 0.0
	if car.on_ground and not car.crashed and car.vel.length() > CATCH_V:
		beta = wrapf(atan2(car.vel.x, car.vel.y) - car.heading, -PI, PI)
		catch_w = smoothstep(deg_to_rad(CATCH_SLIP_LO), deg_to_rad(CATCH_SLIP_HI), absf(beta))
		if catch_w > 0.0:
			var aim := clampf(beta, -EFF_LOCK, EFF_LOCK) if absf(beta) < PI * 0.5 else 0.0
			eff = lerpf(eff, aim, catch_w)
			steer_trim *= 1.0 - catch_w
			thr *= 1.0 - catch_w; brk *= 1.0 - catch_w
	if not car.on_ground: eff = curv[road.node(car.segment)] / g     # in the air: hold the road's curve, no wind-up
	# the tyres share their grip (friction circle, as in the backward pass): the brake pedal at most what the lateral
	# acceleration the steering asks for leaves (the direct brake on a hop's landing slid a Viper on AL3 into the wall)
	var sg := _surface_grip()
	if brk > 0.0:
		var ul := absf(kyaw) * v * v / maxf(lat_limit(absf(v)) * car.grip_scale * sg, 1.0)
		brk = minf(brk, BRAKE_MAX * sqrt(maxf(1.0 - ul * ul, 0.0)))
	# the throttle's friction circle: accelerating moves load off the front axle (0x40f80: Viper at 39 m/s, full throttle
	# halves its limit, 13.5 -> 6.4 m/s^2), and a crest takes grip away on top (0x4071c). The calibrated lateral limit
	# was measured holding the speed, so where the steering asks for more than THR_U0 of it (less the road's grip loss
	# at the car's node and the next) the throttle comes down, to a lift at THR_U1 (AL2 nodes 349 ... 352: brake off,
	# full throttle over a crest at the apex, the front slid and the car ran 3 m wide). From EFF_CAP_V0 on (blended in
	# up to EFF_CAP_V1; below, the calibrated limit is a slip criterion, not the grip: hairpins)
	if thr > 0.0 and car.on_ground and not launch_run and not _past_line():
		var lav := lat_limit(absf(v)) * car.grip_scale + _bonus_ahead(v)
		var ul_t := absf(kyaw) * v * v / maxf(lav, 1.0) * smoothstep(EFF_CAP_V0, EFF_CAP_V1, absf(v))
		thr = minf(thr, 1.0 - smoothstep(THR_U0, THR_U1, ul_t))
	# on the shoulder (gravel exit): the throttle only as far as the lateral grip there leaves room for it; full while
	# the steering asks for less than EXIT_U_LIFT of it (the shoulder's drag costs speed enough)
	if car.surface != 0 and thr > 0.0:
		var us_sh := absf(kyaw) * v * v / maxf(lat_limit(absf(v)) * car.grip_scale * sg, 1.0)
		thr = minf(thr, clampf((1.0 - us_sh) / (1.0 - EXIT_U_LIFT), 0.0, 1.0))
	# understeer (_understeer): off the throttle and a light brake (the load moves to the front axle, 0x40f80, and the
	# speed comes down) until the front grips again; the line's profile is not worth the wall
	if us_level > 0.0 and not _past_line() and not hold:
		thr *= 1.0 - us_level
		brk = maxf(brk, US_BRAKE * us_level)
	var units := steer_for_eff(rad_to_deg(eff) * 256.0 / 360.0, _pedal(brk))
	# the steering the line's corners alone ask for (no pursuit, no merge): what ends the launch (tick) and caps the
	# throttle in first gear; merging onto the line never cuts the throttle (a wide steer for any reason still does)
	steer_corner = rad_to_deg(_eff_for_curv(kline - kroll, v)) * 256.0 / 360.0
	if absf(car.vel.x) + absf(car.vel.y) < 12.0: steer_corner /= 1.5      # steer_for_eff's x 1.5 below 12 m/s
	if car.gear == 0 and not launch_run and (absf(steer_corner) > 3.0 or absf(units) > LAUNCH_STEER_MAX):
		thr = minf(thr, THROTTLE_TURN)
	if hold: thr = 0.0; brk = 0.0
	dbg = {"vt": vt, "e": e, "dec": dec, "alpha": alpha, "err": err_r, "psi": psi, "kff": kff, "kd": kd, "units": units,
		"trim": steer_trim, "f": f, "eff": eff, "rejoin": rj.x, "corner": steer_corner, "rc": rcs.x, "us": us_level,
		"exit": rj_exit, "edge": _ref_clamped, "lazy": lz_on, "catch": catch_w, "beta": beta}
	return [units, _pedal(thr), _pedal(brk)]

## Understeer this tick (0 ... 1): the car turns clearly less than the steering asks for (yaw rate / v below US_RATIO
## of the wanted yaw curvature) while the steering is at its limit (front axle sliding, front_flags 4; the yaw trim at
## TRIM_MAX; the steering near the lock), weighted by how near that brings the car to the outside verge (_us_danger);
## or, in a corner of the line, the car is more than US_ERR outside the reference and still moving out (not weighted:
## it measures a real deviation, and weighted the shoulder ticks of the 128 runs doubled, 16 -> 32).
func _understeer(kyaw: float, kact: float, kline: float, err_r: float, psi: float, v: float) -> float:
	var u := 0.0
	var at_limit := car.front_flags & 4 != 0 or absf(car.steer) >= US_LOCK or _eff_capped \
		or (absf(steer_trim) >= TRIM_MAX * 0.95 and signf(steer_trim) == signf(kyaw))
	if absf(kyaw) > US_K_MIN and at_limit:
		var ratio := kact * signf(kyaw) / absf(kyaw)
		u = clampf((US_RATIO - ratio) / US_RANGE, 0.0, 1.0)
		# only when the shortfall would carry the car near the outside verge (_us_danger): a front at its limit with room
		# to spare costs nothing (2026-12-08)
		if u > 0.0: u *= _us_danger(kyaw, kact, psi, v)
	var outward := err_r * signf(kline)            # + = outside the reference (left corner: right of it)
	# the car turning less into the corner than wanted (not when it already turns more: the tail is coming round)
	var turns_in := kact * signf(kline)
	var under := turns_in < maxf(kyaw * signf(kline), 0.0)
	if absf(kline) > US_K_MIN and outward > US_ERR and outward > _us_out_prev and under:
		u = maxf(u, clampf((outward - US_ERR) / US_ERR_RANGE, 0.0, 1.0))
	_us_out_prev = outward
	# oversteer (the car turns clearly more than wanted, e.g. after the lift: 911 on AL3): the response ends at once
	if absf(kyaw) > US_K_MIN and kact * signf(kyaw) > US_OVER * absf(kyaw): u = -1.0
	return u

## How near the understeer brings the car to the outside verge (0 ... 1, the yaw-ratio rule's weight): the outward drift
## over US_T predicted from the curvature shortfall (kyaw - kact, 0.5 dk v^2 T^2) and the car's outward course against
## the reference (v sin psi x T), against the room from the car's side to the outside verge (the narrowest over that
## travel). Full when the room left is below US_SPARE_FULL, none above US_SPARE_NONE.
func _us_danger(kyaw: float, kact: float, psi: float, v: float) -> float:
	var side := signf(kyaw)                         # + = left turn: the outside is the right verge
	var dk := maxf((kyaw - kact) * side, 0.0)
	var drift := 0.5 * dk * v * v * US_T * US_T - side * v * sin(psi) * US_T
	var lat := road.lateral(car.segment, car.pos)   # m right of the node line
	var room := INF
	for k in int(ceilf(v * US_T / 6.0)) + 1:
		var n := road.node(car.segment + k)
		room = minf(room, road.verge_r[n] - lat if side > 0.0 else road.verge_l[n] + lat)
	var spare := room - US_HALF_W - maxf(drift, 0.0)
	return clampf((US_SPARE_NONE - spare) / (US_SPARE_NONE - US_SPARE_FULL), 0.0, 1.0)

static func _pedal(x: float) -> int:
	return int(round(clampf(x, 0.0, 1.0) * 255.0))

## Effective front axle angle (radians, + = left) for path curvature k at speed v: k / the calibrated gain. At walking
## pace geometric: k / the walking-pace gain (cal.gain_lo, measured at GAIN_LO_V like the others; in this physics
## about 1 / (2 x wheelbase), the curvature a front axle angle gives without slip), clamped to the lock, blended
## (smoothstep) into the calibrated table from LOW_V up to its first speed CAL_SPEEDS[0].
func _eff_for_curv(k: float, v: float) -> float:
	var av := absf(v)
	var e := k / gain(av)
	if av < CAL_SPEEDS[0]:
		var eg := clampf(k / maxf(float(cal.get("gain_lo", cal.gain[0])), 0.002), -EFF_LOCK, EFF_LOCK)
		e = lerpf(eg, e, smoothstep(LOW_V, CAL_SPEEDS[0], av))
	return e

# --- rejoin (Reloaded's own; docs/AI_DRIVER.md "Rejoin") ---
# The reference the steering follows is the line + `offset` + a lateral shift r(d) (m, + = right) over the line length
# d since a capture: r starts at the car's own place and heading and goes smoothly to 0 (quintic Hermite: value and
# slope at the capture, zero value, slope and curvature at the end; curvature 0 at the capture, so no steering step at
# either end). The merge length grows with the speed and the size of the shift, limited by the lateral acceleration
# budget REJOIN_ACCEL. Captures only on real disturbances (the car's own drift, understeer or a bank's pull, is never
# captured: following it, the old far-off capture REJOIN_FAR 3 m, took the car into the wall on TR4 / AL3 / CL3):
# - the start and a recovery (restart / recover, _rj_pending),
# - car-to-car contacts (contact(), from main.gd's collision step): while in contact and REJOIN_CONTACT_TICKS after,
#   the reference follows the car (it does not steer against the push), then merges back from where it was put,
# - the first tick on the ground after a flight of REJOIN_AIR_TICKS or more (only what the flight moved the car; its
#   error at the take-off stays to be pulled back) or a crash (all of it), when that is more than REJOIN_TRIGGER,
# - a change of `offset` (and racecraft's plans, rc_jump): the reference stays where it is and merges to the new one.
# The speed profile stays the line's: merging never brakes or lifts.

## Racecraft (ai_tactics.gd) changed its plan: the reference at fractional node f jumped by -da (m) and its slope by
## -dm; the rejoin takes the car from where the reference was onto the new one, within the lateral budget `accel`.
## `back`: a plan's end (the merge back to the line or the lazy side): it also holds the lateral it starts at where its
## base sweeps away (_rejoin_at).
func rc_jump(f: float, da: float, dm: float, accel: float, back := false) -> void:
	var rj := _rejoin_at(f, da, dm)               # the running merge's shift against the old base (its bound)
	_capture(f, rj.x + da, rj.y + dm, car.v_long, false, accel, true, back)

## A car-to-car contact this tick (main.gd after CarCollision.step, `j` = its normal impulse, the event's j): the
## reference follows the car for a few ticks. A light one (j below CONTACT_LIGHT_J: a brush at the side, a touch) does
## not move the reference: the car holds its track (racecraft's "hold the edge": a light contact before the gravel).
func contact(j := INF) -> void:
	_touch = REJOIN_CONTACT_TICKS + 1
	if j < CONTACT_LIGHT_J and _rj_contact == 0: return
	if _rj_contact == 0: rejoins += 1       # one count per contact
	_rj_contact = REJOIN_CONTACT_TICKS + 1

## The rejoin shift at the car this tick: captures as above, then [r, dr/dd, d2r/dd2] at fractional node f.
## err0 / psi0: the car's error to the line + offset (m right) and heading (rad left of the line).
func _rejoin_update(f: float, err0: float, psi0: float, v: float) -> Vector3:
	var rj := _rejoin_at(f)
	if offset != _offset_prev and lz_on and not rc.active:
		_offset_prev = offset            # the held side does not move with the offset (the window ends on the new one)
	if offset != _offset_prev:
		_capture(f, rj.x + _offset_prev - offset, rj.y, v)
		_offset_prev = offset
		rj = _rejoin_at(f)
	var ground := car.on_ground and car.air_ticks == 0 and not car.crashed
	var cap := _rj_pending or _rj_contact > 0
	# real disturbances only: a flight of REJOIN_AIR_TICKS or more, a crash. The car's own drift (understeer, a bank's
	# pull, the limit, and a wall it drifted into) is never captured: the reference stays and the car keeps pulling back.
	# After a flight only what the flight moved the car is taken over (its error to the reference at the take-off stays
	# to be pulled back); after a crash all of it.
	_rj_air = 0 if ground else _rj_air + 1
	if car.crashed: _rj_crash = true
	if car.crashed or _rj_air >= REJOIN_AIR_TICKS: _rj_was_off = true
	var keep := 0.0                    # the car's error to the new reference
	if ground and _rj_was_off:
		if not _rj_crash: keep = _rj_pre
		if absf(err0 - rj.x - keep) > REJOIN_TRIGGER: cap = true
		_rj_was_off = false; _rj_crash = false
	if ground: _rj_pre = err0 - rj.x
	if cap:
		_capture(f, err0 - keep, -tan(clampf(psi0, -1.0, 1.0)), v, _rj_contact == 0)
		_rj_pending = false; _rj_contact = maxi(_rj_contact - 1, 0)
		rj = _rejoin_at(f)
	if rj_len > 0.0 and _rj_dist(f) >= rj_len:
		if rj_end != 0.0:
			# a gravel exit's first stage is done (at the usable range's edge): the soft merge on from there
			_capture(f, rj_end, 0.0, v, false)
			rj = _rejoin_at(f)
		else:
			rj_len = 0.0; rj_exit = false                               # merged
	return rj

## A new merge from shift `a` (m right of the line + offset) with slope `m` (m per m) at node f, speed v: length
## max(v, REJOIN_V_MIN) x sqrt(REJOIN_K |a| / REJOIN_ACCEL) within REJOIN_LEN_MIN ... REJOIN_LEN_MAX; the slope taken
## towards the line up to 2 |a| / length (no overshoot past it), away from it up to 0.5 |a| / length (about 4 % of |a|
## past the capture place). No merge below REJOIN_MIN.
## If that merge would run off the road (the reference closer than EDGE_MARGIN to a verge or beyond it, e.g. a car put
## onto the shoulder by a contact, a landing, a crash), it is a gravel exit instead (_exit).
func _capture(f: float, a: float, m: float, v: float, count := true, accel := REJOIN_ACCEL, racecraft := false,
		back := false) -> void:
	rj_end = 0.0; rj_exit = false; rj_rc = false; rj_x0 = NAN; rj_side = 0.0
	if absf(a) < REJOIN_MIN and _off_road(f, a) == 0: rj_len = 0.0; return
	var len := clampf(maxf(absf(v), REJOIN_V_MIN) * sqrt(REJOIN_K * absf(a) / accel), REJOIN_LEN_MIN, REJOIN_LEN_MAX)
	var mmax := (2.0 if m * a < 0.0 else 0.5) * absf(a) / len
	rj_amp = a; rj_slope = clampf(m, -mmax, mmax); rj_f0 = f; rj_len = len
	if count: rejoins += 1
	# the driver's own captures (start, recovery, contact, landing, crash, `offset`): a gravel exit when the merge runs off
	# the road anywhere (in practice: it starts off it), else the plain quintic (the inputs clamp it to the road)
	if not racecraft:
		var off := _path_off_road(f)
		if off != 0: _exit(f, a, m, v, off)
		return
	# racecraft's plan changes (rc_jump; owner 2026-12-09: never the gravel, also for a merge back): a gravel exit only
	# when the reference starts off the road (a car already on the shoulder); a merge that starts on the tarmac stays on
	# it (_rejoin_at). Before, its path leaving the road further on made it an exit, whose first stage is not clamped:
	# AL2 389, a merge back from 3.6 m left of the line while the line swept 6.6 m to the left ran to 7.5 m left, 2.5 m
	# onto the gravel (owner's log)
	var side := _off_road(f, a)
	if side != 0: _exit(f, a, m, v, side); return
	rj_rc = true
	# a merge back (`back`) never moves away from its base beyond where it started (+ the quintic's own overshoot, a
	# slope away from the base: at most about 4 % of |a|)
	if not back: return
	rj_side = signf(a)
	var over := 0.0
	for k in range(1, 17):
		over = maxf(over, rj_side * _quintic(len * k / 16.0).x - absf(a))
	rj_x0 = _ref_base(f) + a + rj_side * over

## The gravel exit (docs/AI_DRIVER.md "Gravel exit"): from shift `a` (slope `m`) at node f to the near edge of the
## usable range (lat_lo / lat_hi: the verges less LINE_MARGIN; `side` -1 = off on the left, +1 right) with the exit
## budget (_exit_accel: EXIT_GRIP of the grip on the surface the car is on), the same quintic; then (_rejoin_update) the
## soft merge from there to the line. Where the line itself is at that edge, the exit goes straight to it.
func _exit(f: float, a: float, m: float, v: float, side: int) -> void:
	var acc := _exit_accel(v)
	var vv := maxf(absf(v), REJOIN_V_MIN)
	# the end shift: the edge where the exit ends (its length from the amplitude to the edge here, then once again)
	var end := 0.0; var len := EXIT_LEN_MIN
	for _k in 2:
		var fe := AiTactics._f_ahead(self, f, len)
		var n := road.node(int(floorf(fe)))
		var t := lat_lo[n] if side < 0 else lat_hi[n]
		var base := _ref_base(fe)
		end = minf(t - base, 0.0) if side < 0 else maxf(t - base, 0.0)
		len = clampf(vv * sqrt(REJOIN_K * absf(a - end) / acc), EXIT_LEN_MIN, REJOIN_LEN_MAX)
	if absf(end) < REJOIN_MIN: end = 0.0
	var amp := a - end
	var mmax := (2.0 if m * amp < 0.0 else 0.5) * absf(amp) / len
	rj_amp = a; rj_end = end; rj_slope = clampf(m, -mmax, mmax); rj_f0 = f; rj_len = len; rj_exit = true; rj_x0 = NAN
	rj_rc = false

## Lateral budget of a gravel exit at speed v (m/s^2): EXIT_GRIP x (strength x the calibrated lateral limit x the grip
## of the surface the car is on x CarModel.grip_scale - the line's largest curve over the next EXIT_CURVE_T x v^2), at least
## REJOIN_ACCEL.
func _exit_accel(v: float) -> float:
	var km := 0.0; var f := car_f(); var s := 0.0
	var i := int(floorf(f))
	while s <= EXIT_CURVE_T * 1.25 * absf(v) + 10.0:
		var n := road.node(i)
		km = maxf(km, absf(curv[n]))
		if not road.closed and i >= road.count - 1: break
		s += slen[n]; i += 1
	var grip := strength * lat_limit(absf(v)) * _surface_grip() * car.grip_scale
	return maxf(EXIT_GRIP * (grip - km * v * v), REJOIN_ACCEL)

## The grip factor of the surface the car is on (CarModel's surface table: the shoulder's, at most 1; the road 1).
func _surface_grip() -> float:
	if car.surface == 0: return 1.0
	return minf(float(car.surf_shoulder.grip), 1.0)

## The reference's base at fractional node f (m right of the node line): racecraft's plan path (rc.shift_at: a pass /
## alongside plan's constant lateral, a defence's shifted line), else the line + `offset`. The rejoin shift is added.
func _ref_base(f: float) -> float:
	if fin_side != 0: return _fin_lat(f)
	var i := int(floorf(f))
	var line := lerpf(line_off[road.node(i)], line_off[road.node(i + 1)], f - floorf(f)) + offset
	if rc.active: return line + rc.shift_at(self, f).x
	if lz_on: return line + (lz_t - line) * (1.0 - _lz_q(f).x)
	return line

## _ref_base of the nodes i0 ... i0 + n - 1 (without a plan: the tactics' "solo").
func ref_base_nodes(i0: int, n: int) -> PackedFloat32Array:
	if fin_side == 0 and not rc.active:
		var out := line_tab().slice(i0 + TAB_PAD, i0 + TAB_PAD + n)
		if not lz_on: return out
		for k in n:
			var line := line_off[road.node(i0 + k)] + offset
			out[k] = line + (lz_t - line) * (1.0 - (_lz_q(float(i0 + k)).x if lz_len != INF else 0.0))
		return out
	var o := PackedFloat32Array(); o.resize(n)
	for k in n: o[k] = _ref_base(float(i0 + k))
	return o

## The reference's allowed range at fractional node f (m right of the node line): EDGE_MARGIN inside the verges.
func _edges(f: float) -> Vector2:
	var i := int(floorf(f)); var u := f - floorf(f)
	var a := road.node(i); var b := road.node(i + 1)
	var lo := -lerpf(road.verge_l[a], road.verge_l[b], u) + EDGE_MARGIN
	var hi := lerpf(road.verge_r[a], road.verge_r[b], u) - EDGE_MARGIN
	if lo > hi: lo = (lo + hi) * 0.5; hi = lo
	if fin_side > 0 and traffic_on and not road.closed:
		# parked beside the traffic's lanes: the car's inner side FINISH_SIDE_IN outside the tarmac's edge, at most as far as
		# leaves the same to the wall
		var hw := car.crash.half.x
		var vr := lerpf(road.verge_r[a], road.verge_r[b], u)
		hi = maxf(hi, minf(vr + FINISH_SIDE_IN + hw, lerpf(road.barrier_r[a], road.barrier_r[b], u) - hw - FINISH_SIDE_IN))
	return Vector2(lo, hi)

## Is shift r at node f off the road (outside _edges, 2 cm tolerance)? -1 left, +1 right, 0 no.
func _off_road(f: float, r: float) -> int:
	var e := _edges(f)
	var x := _ref_base(f) + r
	if x < e.x - 0.02: return -1
	if x > e.y + 0.02: return 1
	return 0

## Does the running merge (from its capture place, every 3 m) leave the road? The side of the first place off it.
func _path_off_road(f: float) -> int:
	var d := 0.0
	while d <= rj_len:
		var fd := AiTactics._f_ahead(self, f, d)
		var s := _off_road(fd, _rejoin_at(fd).x)
		if s != 0: return s
		if not road.closed and fd >= road.count - 2: break
		d += 3.0
	return 0

## The reference at the car clamped to the road (_edges); NAN when it is on it, else the edge's lateral.
func _clamp_ref(f: float, rj: Vector3) -> float:
	var e := _edges(f)
	var x := _ref_base(f) + rj.x
	if x < e.x: return e.x
	if x > e.y: return e.y
	return NAN

## Read-only (debug drawing, ai_lines.gd): the reference's lateral at fractional node f (m right of the node line) as
## inputs() builds it from the current state: base (_ref_base: plan, lazy line or line + offset) + the merge's shift
## (_rejoin_at), clamped to the road (_edges, as _clamp_ref / _edge_shift) unless a gravel exit's first stage runs.
func ref_lateral_at(f: float) -> float:
	var x := _ref_base(f) + _rejoin_at(f).x
	if rj_exit: return x
	var e := _edges(f)
	return clampf(x, e.x, e.y)

## The rejoin shift [r, dr/dd, d2r/dd2] that puts the reference at road lateral `t` at node f and along the road there
## (its slope against the base; the curvature goes to the feed-forward separately, k_lat).
func _edge_shift(f: float, t: float) -> Vector3:
	var f1 := AiTactics._f_ahead(self, f, 3.0)
	var e0 := _edges(f); var e1 := _edges(f1)
	var t1 := e1.x if t <= e0.x + 1e-4 else e1.y
	var r0 := t - _ref_base(f); var r1 := t1 - _ref_base(f1)
	return Vector3(r0, (r1 - r0) / 3.0, 0.0)

## [r, dr/dd, d2r/dd2] of the running merge at fractional node f (zero when none runs or it is done), bounded
## (owner 2026-12-09, a merge back after a plan ran the AI onto the gravel: the merge's shift decays slowly while the
## base sweeps away from the car's side, so line + shift went further out than the car was). Racecraft's merges only
## (rj_rc; the driver's own captures: the plain quintic, a path off the road is a gravel exit as before):
## - a merge back (rj_x0 set, a plan's end) monotone towards the base in road lateral: never beyond rj_x0 (where it started + the quintic's own overshoot)
##   on its side; where the base itself comes over to that side and further, the base (the line arrives);
## - on the tarmac: within _edges, unless the base itself lies beyond (an `offset`; the inputs' clamp handles that),
##   except a gravel exit's first stage (starts off the road).
## Where a bound holds, the shift puts the reference at that road lateral (its slope from 3 m ahead) and its curvature
## term makes the feed-forward the curve of a path at that lateral (AiTactics.k_lat), as the edge clamp in inputs().
## `db` / `dm`: the base the bound is taken against is the current one + db (+ dm per m of line ahead): rc_jump's old
## base (racecraft changes the plan before it hands over the jump).
func _rejoin_at(f: float, db := 0.0, dm := 0.0) -> Vector3:
	if rj_len <= 0.0: return Vector3.ZERO
	var d := _rj_dist(f)
	if d >= rj_len: return Vector3(rj_end, 0.0, 0.0)
	var q := _quintic(d)
	if rj_exit or not rj_rc: return q
	var base := _ref_base(f) + db
	var lh := _merge_bounds(f, base)
	var x := base + q.x
	var side := 0.0
	if x < lh.x: side = -1.0
	elif x > lh.y: side = 1.0
	else: return q
	var t := lh.x if side < 0.0 else lh.y
	if t == base: return Vector3.ZERO                          # the base came over to the merge's side: on it
	var f1 := AiTactics._f_ahead(self, f, 3.0)
	var b1 := _ref_base(f1) + db + 3.0 * dm
	var lh1 := _merge_bounds(f1, b1)
	var r0 := t - base
	var r1 := (lh1.x if side < 0.0 else lh1.y) - b1
	return Vector3(r0, (r1 - r0) / 3.0, _curv_at(f) - base_shift(f).z - rc.k_lat(self, road.node(int(floorf(f))), t))

## The bounded merge's range [lo, hi] (road lateral, m right of the node line) at fractional node f with the base
## `base` there: the tarmac (_edges, or the base where that lies beyond them) and the merge's own bound (rj_x0 on the
## side it started on, or the base where that is further over).
func _merge_bounds(f: float, base: float) -> Vector2:
	var e := _edges(f)
	var lo := minf(e.x, base); var hi := maxf(e.y, base)
	if not is_nan(rj_x0):
		if rj_side < 0.0: lo = maxf(lo, minf(rj_x0, base))
		elif rj_side > 0.0: hi = minf(hi, maxf(rj_x0, base))
	return Vector2(lo, hi)

## The merge's quintic itself at line distance d from the capture place: [r, dr/dd, d2r/dd2].
func _quintic(d: float) -> Vector3:
	var l := rj_len
	var t := clampf(d / l, 0.0, 1.0)
	var t2 := t * t; var t3 := t2 * t; var t4 := t3 * t; var t5 := t4 * t
	var ml := rj_slope * l
	var a := rj_amp - rj_end                                   # a gravel exit's first stage ends at rj_end, not 0
	var r := rj_end + a * (1.0 - 10.0 * t3 + 15.0 * t4 - 6.0 * t5) + ml * (t - 6.0 * t3 + 8.0 * t4 - 3.0 * t5)
	var r1 := a * (-30.0 * t2 + 60.0 * t3 - 30.0 * t4) + ml * (1.0 - 18.0 * t2 + 32.0 * t3 - 15.0 * t4)
	var r2 := a * (-60.0 * t + 180.0 * t2 - 120.0 * t3) + ml * (-36.0 * t + 96.0 * t2 - 60.0 * t3)
	return Vector3(r, r1 / l, r2 / (l * l))

## Line length (m) from the capture place to fractional node f (circuits: wrapped to +- half a lap).
func _rj_dist(f: float) -> float:
	var d := _line_dist(f) - _line_dist(rj_f0)
	if road.closed:
		var total := cum[road.count - 1] + slen[road.count - 1]
		d = wrapf(d, -total * 0.5, total * 0.5)
	return d

func _line_dist(f: float) -> float:
	var i := road.node(int(floorf(f)))
	return cum[i] + (f - floorf(f)) * slen[i]

# --- lazy line (Reloaded's own; docs/AI_DRIVER.md "Lazy line") ---
# Where the car is at full throttle anyway, the line's place across the road buys nothing: the line sweeps from one
# corner's exit side to the next one's entry side, and a car on another place (the grid, after a pass) pulled onto it
# for nothing. On such a stretch the reference's base is the side the car is on (lz_t, a constant road lateral, like a
# racecraft plan's), clamped by the usable range; a window before the first node that needs the line blends it onto the
# line (the rejoin's quintic, its length from REJOIN_ACCEL at the speed the car will have there), ending exactly at that
# node. A node needs the line when its profile is clearly below the top speed and within LAZY_DV of the speed the car
# would reach there at full throttle (a corner or its braking: the profile is the line's), when the held lateral leaves
# the usable range there, when the car flies there (at the profile speed and at the speed it will have: the line is
# straight over flights), or when the road's own curve at the held lateral would take more than LAZY_U of the grip.
# The side is taken at the start and after a recovery (the grid place), when a racecraft plan ends (its lateral) and from
# the line where its sweep across is slow (LAZY_RUN), each only when the window starts LAZY_HOLD_T ahead or more.
# The rejoin works on top of it as on the line (contacts, flights, gravel exits); the speed profile stays the line's.

## The reference's base shift from the line + offset at fractional node f: [r (m, + = right), dr / d line length,
## curvature difference line - base path (1/m)]: racecraft's plan, the lazy line, else zero.
func base_shift(f: float) -> Vector3:
	if fin_side != 0: return _fin_shift(f)
	if rc.active: return rc.shift_at(self, f)
	if lz_on: return _lazy_shift(f)
	return Vector3.ZERO

## The lazy base: lz_t blended onto the line + offset by the window's quintic q (_lz_q): r = (lz_t - L) (1 - q).
## Its curvature: q x the line's + (1 - q) x the held lateral's (AiTactics.k_lat) - 2 L' q' + (lz_t - L) q''.
func _lazy_shift(f: float) -> Vector3:
	var q := _lz_q(f)
	var w := 1.0 - q.x
	if w <= 0.0: return Vector3.ZERO
	var i := int(floorf(f)); var u := f - floorf(f)
	var line := lerpf(line_off[road.node(i)], line_off[road.node(i + 1)], u)
	var d1 := lerpf(rc._line_slope(self, i), rc._line_slope(self, i + 1), u)
	var x0 := lz_t - line - offset
	var kh := lerpf(_lz_k_at(i), _lz_k_at(i + 1), u)
	var l := lz_len
	if l == INF: return Vector3(x0, -d1, _curv_at(f) - kh)
	return Vector3(x0 * w, -d1 * w - x0 * q.y / l, w * (_curv_at(f) - kh) + 2.0 * d1 * q.y / l - x0 * q.z / (l * l))

## The window's blend at fractional node f: [q, dq/dt, d2q/dt2] of 10 t^3 - 15 t^4 + 6 t^5 (0 = the held side, 1 = the
## line), t = line metres from lz_f0 / lz_len; zero before the window and without one.
func _lz_q(f: float) -> Vector3:
	if lz_len == INF: return Vector3.ZERO
	var t := clampf(AiTactics._dist(self, lz_f0, f) / lz_len, 0.0, 1.0)
	var t2 := t * t; var t3 := t2 * t
	return Vector3(t3 * (10.0 - 15.0 * t + 6.0 * t2), 30.0 * t2 * (1.0 - t) * (1.0 - t), 60.0 * t * (1.0 - t) * (1.0 - 2.0 * t))

## Curvature of the path at the held lateral at node i (cached per lz_t).
func _lz_k_at(i: int) -> float:
	var n := road.node(i)
	if not _lz_k.has(n): _lz_k[n] = rc.k_lat(self, i, lz_t)
	return _lz_k[n]

## Per tick before the reference (inputs): the window planned (fixed once the car reaches it) and ended at its node;
## the side taken at the start / a recovery (the car's place) or from the line (every LAZY_CHECK ticks, no merge running).
## err0: the car's error to the line + offset (m right).
func _lazy_update(f: float, err0: float, v: float) -> void:
	if lz_on:
		if not lazy or _past_line() or rc.active: _lazy_end(f, v); return
		if not lz_fixed: _lazy_plan(f, v)
		if lz_fixed and AiTactics._dist(self, lz_f0, f) >= lz_len: lz_on = false     # on the line: the blend ends there
		return
	if not lazy or rc.active or _past_line() or not car.on_ground or car.crashed or _rj_contact > 0 or rj_exit: return
	var i := int(floorf(f)); var u := f - floorf(f)
	var n := road.node(i)
	var line := lerpf(line_off[n], line_off[road.node(i + 1)], u) + offset
	if _rj_pending:
		_lazy_take(f, clampf(line + err0, lat_lo[n], lat_hi[n]), v)    # the start, a recovery: the side it stands on
		return
	if rj_len > 0.0: return
	_lz_check += 1
	if _lz_check < LAZY_CHECK: return
	_lz_check = 0
	# from the line: the side where the reference runs out across at REJOIN_ACCEL (its slope against the road taken over
	# by the merge below: no step in its direction)
	var s := lerpf(rc._line_slope(self, i), rc._line_slope(self, i + 1), u)
	var vv := maxf(absf(v), REJOIN_V_MIN)
	var run := signf(s) * REJOIN_K * (s * vv) * (s * vv) / (4.0 * REJOIN_ACCEL)
	if absf(run) > LAZY_RUN or line + run < lat_lo[n] or line + run > lat_hi[n]: return
	if not _lazy_take(f, line + run, v): return
	var nw := _lazy_shift(f)
	_capture(f, -nw.x, -nw.y, v, false)

## A racecraft path ended at lateral h (AiTactics._let_go): keep that side if the stretch allows it.
func lazy_resume(f: float, h: float) -> void:
	if not lazy or _past_line() or car.crashed: return
	var n := road.node(int(floorf(f)))
	if h < lat_lo[n] or h > lat_hi[n]: return
	_lazy_take(f, h, car.v_long)

## Takes side h if the window to the line starts LAZY_HOLD_T (at least LAZY_HOLD_MIN) ahead or more.
func _lazy_take(f: float, h: float, v: float) -> bool:
	lz_t = h; _lz_k.clear(); lz_fixed = false
	if not _lazy_plan(f, v, true): return false
	lz_on = true
	return true

## The window: the first node ahead that needs the line (_lazy_need), the blend's length for the move from lz_t to the
## line there (REJOIN_ACCEL at the speed the car will have there); predicted until the car reaches its start, then
## fixed from there to that node. `first`: is there room to take the side (see _lazy_take)?
func _lazy_plan(f: float, v: float, first := false) -> bool:
	var nd := _lazy_need(f, v)
	lz_need = nd.y
	if nd.x == INF: lz_len = INF; return true
	var j := int(nd.y)
	var a := lz_t - (line_off[road.node(j)] + offset)
	var lm := clampf(maxf(nd.z, REJOIN_V_MIN) * sqrt(REJOIN_K * absf(a) / REJOIN_ACCEL), REJOIN_LEN_MIN, REJOIN_LEN_MAX)
	var ahead := nd.x - lm                                      # m from the car to the window's start
	if first: lz_f0 = AiTactics._f_ahead(self, f, maxf(ahead, 0.0)); lz_len = lm
	if first: return ahead >= maxf(LAZY_HOLD_T * CarModel.POS_SCALE * absf(v), LAZY_HOLD_MIN)
	if ahead <= CarModel.POS_SCALE * absf(v) / TICK:
		lz_fixed = true; lz_f0 = f; lz_len = maxf(nd.x, REJOIN_LEN_MIN)
	else:
		lz_f0 = AiTactics._f_ahead(self, f, ahead); lz_len = lm
	return true

## The first node from f on (LAZY_SCAN m) that needs the line for the held lateral lz_t: [line metres to it (INF: none),
## the node, the speed the car would have there]. That speed: from v at full throttle, a(v) = a0 (1 - v^2 / vtop^2) x the
## power factor (a0 from the calibrated time to PERF_V), never above the profile (it brakes there).
func _lazy_need(f: float, v: float) -> Vector3:
	var vt := vtop_eff()
	var x := minf(PERF_V / float(cal.vtop), 0.99)
	var a0 := float(cal.vtop) * 0.5 * log((1.0 + x) / (1.0 - x)) / maxf(float(cal.get("t_acc", 10.0)), 1.0) * car.power_scale
	var grip := strength * car.grip_scale
	var vp2 := maxf(v, 0.0) * maxf(v, 0.0)
	var i := int(floorf(f))
	var d := -(f - floorf(f)) * slen[road.node(i)]
	# (profile_at of a whole node, _lz_k_at and lat_limit at an unchanged speed in place: some 100 nodes per tick)
	var closed := road.closed; var last := road.count - 1
	var prof := vmax; var alt := vmax_hi if rb_k > 0.0 else vmax_lo
	var blend := rb_k != 0.0 and vmax_hi.size() == vmax.size(); var w := absf(rb_k)
	var ugrip := LAZY_U * grip; var vl := NAN; var ul := 0.0      # ul = ugrip x lat_limit(vl)
	while d <= LAZY_SCAN:
		if not closed and i >= last: break
		var n := i if i >= 0 and i <= last else road.node(i)
		var p: float = lerpf(prof[n], alt[n], w) if blend else prof[n]
		var vp := minf(sqrt(vp2), minf(vt, p))
		if p < vt - LAZY_TOP and p < vp + LAZY_DV: return Vector3(maxf(d, 0.0), float(i), vp)
		if lz_t < lat_lo[n] - 0.02 or lz_t > lat_hi[n] + 0.02: return Vector3(maxf(d, 0.0), float(i), vp)
		# a flight (at the profile speed, and at the speed the car will have: _flies; slower it takes off a little earlier,
		# so from LAZY_AIR_NODES before): the line is straight over it (the road may turn below the car: AL1 1428 and 1461
		# landed on the wall)
		if (_t_air[n] != 0 if closed or i >= 0 else _air_near(i)) and _flies(n, vp): return Vector3(maxf(d, 0.0), float(i), vp)
		var kh: Variant = _lz_k.get(n)
		if kh == null: kh = _lz_k_at(i)
		if vp != vl: vl = vp; ul = ugrip * lat_limit(vp)
		if vp * vp * absf(kh) > ul: return Vector3(maxf(d, 0.0), float(i), vp)
		var ds := slen[n]
		vp2 = minf(vp2, p * p)
		vp2 += 2.0 * a0 * maxf(1.0 - vp2 / (vt * vt), 0.0) * ds / CarModel.POS_SCALE
		d += ds; i += 1
	return Vector3(INF, -1.0, 0.0)

## A flight at the profile speed within LAZY_AIR_NODES from node i on?
func _air_near(i: int) -> bool:
	for k in LAZY_AIR_NODES + 1:
		if not road.closed and i + k >= road.count: return false
		if air[road.node(i + k)] != 0: return true
	return false

## Does the car take off near node n at speed v (rounded up to 1 m/s) for AIR_MIN_TICKS or more (_flight_ok's flight;
## cached per node and speed)?
func _flies(n: int, v: float) -> bool:
	var vi := int(ceilf(v))
	var key := n * 256 + vi
	if not _tko.has(key):
		var fa := _fl_air; var ff := _fl_from; var fl := _fl_land
		_tko[key] = float(vi) >= _takeoff_speed(n) and (_flight_ok(n, float(vi)) or true) and _fl_air >= AIR_MIN_TICKS
		_fl_air = fa; _fl_from = ff; _fl_land = fl
	return _tko[key]

## The lazy base ends off its window (lazy switched off, past the finish line): the rejoin takes the reference from where
## it was onto the line (no step).
func _lazy_end(f: float, v: float) -> void:
	var old := _lazy_shift(f)
	lz_on = false
	var rj := _rejoin_at(f)
	_capture(f, rj.x + old.x, rj.y + old.y, v, false)

# --- past the finish line: pull over (owner 2026-12-11, as the EXE's opponents: "pulls to one side and stops a few
# segments after the line", toolkit docs/EXE.md "Opponent AI"; docs/AI_DRIVER.md "Finish (open roads)") ---

## Once, on the first tick past the line: the side to stop on and, with other cars, where. Side: the one with fewer
## cars of the race already past the line (rc.others, the player counted; an AI's side from its tactics' fin_side,
## another car's from its lateral), a tie: by their number, even -> right, odd -> left (1st right, 2nd left ...): the
## middle stays free. Place (with other cars only; alone: full braking from the line, as before): FINISH_PARK_FIRST
## m past the line less FINISH_PARK_GAP per car already on that side, so a later car stops behind the earlier ones
## (all cars stop within about 215 m at full braking: the earlier ones roll further), at least FINISH_PARK_ROOM before
## the road data ends. A running plan and the lazy line end without their own merges; the reference merges from where it
## is onto the side's lateral (_fin_lat) within REJOIN_ACCEL at the stop's mean speed, as a plan change does (rc_jump).
## Circuits (after the race's last lap, race_done; owner 2026-12-11: as on open roads): the same from the line at node
## 0, "past the line" = the cars that finished (an AI's fin_side, RaceOrder.finished); the lap has no end of data.
func _finish_side() -> void:
	var f := car_f()
	var old := _ref_base(f)
	var old1 := _ref_base(AiTactics._f_ahead(self, f, 3.0))
	var right := 0; var left := 0
	for c: CarModel in rc.others:
		if c == null or c == car or c.track != road: continue
		if rc.kinds.has(c): continue                      # traffic (traffic.gd) does not park past the line
		var p: AiTactics = rc.peers.get(c)
		# past the line: open roads by the segment; circuits the cars that finished (an AI's finish side, the race)
		if not road.closed and c.segment < stop_node: continue
		if road.closed and not ((p != null and p.fin_side != 0) or (race != null and race.finished(c))): continue
		var sd := p.fin_side if p != null else 0
		if sd == 0:
			var n := road.node(c.segment)
			sd = 1 if road.lateral(c.segment, c.pos) >= (road.verge_r[n] - road.verge_l[n]) * 0.5 else -1
		if sd > 0: right += 1
		else: left += 1
	rc.finish()
	lz_on = false
	fin_side = (1 if (right + left) % 2 == 0 else -1) if right == left else (1 if right < left else -1)
	if road.closed and not rc.others.is_empty():
		# circuits: the cars still racing come by the parking places every lap. A side whose places the racing line comes
		# within FINISH_LINE_CLEAR of is not used while the other side is clearer: all park on that one
		var cr := _park_clear(1); var cl := _park_clear(-1)
		if cr < FINISH_LINE_CLEAR or cl < FINISH_LINE_CLEAR: fin_side = 1 if cr >= cl else -1
	# with road traffic: every car on the right, off the tarmac (nobody crosses the oncoming lane to park); one row, so
	# its first place is four cars further out
	var one_row := traffic_on and not road.closed
	if one_row: fin_side = 1
	rc.fin_side = fin_side
	fin_stop = -1.0
	if not rc.others.is_empty():
		var want := FINISH_PARK_FIRST - FINISH_PARK_GAP * float(right if fin_side > 0 else left)
		if one_row: want = FINISH_PARK_FIRST + FINISH_PARK_GAP * float(4 - right - left)
		if road.closed:
			# circuits: from the line (node 0) along the lap; no end of the road data
			var j := 0; var dc := 0.0
			while dc < want and j < road.count - 1:
				dc += slen[road.node(j)]; j += 1
			fin_stop = float(j)
		else:
			var i := stop_node - 1; var d := 0.0
			while d < want and i < road.count - 2 and d + slen[road.node(i)] < _road_left(stop_node - 1) - FINISH_PARK_ROOM:
				d += slen[road.node(i)]; i += 1
			fin_stop = float(i)
	var nw := _fin_lat(f)
	var nw1 := _fin_lat(AiTactics._f_ahead(self, f, 3.0))
	# as rc_jump, but planned for the mean speed of the stop (half the speed now): planned for the speed now the merge
	# (REJOIN_ACCEL) is longer than the stop (AL1 at 70 m/s: 280 m against about 200 m) and the car stood half way over
	var da := old - nw; var dm := ((old1 - old) - (nw1 - nw)) / 3.0
	var rj := _rejoin_at(f, da, dm)
	_capture(f, rj.x + da, rj.y + dm, 0.5 * car.v_long, false, REJOIN_ACCEL, true)

## m of road (node line) from node i to the end of the road data.
func _road_left(i: int) -> float:
	var d := 0.0
	for k in range(i, road.count - 1): d += slen[road.node(k)]
	return d

## The finish side's road lateral at fractional node f: FINISH_SIDE_IN inside the reference's range (_edges).
func _fin_lat(f: float) -> float:
	return _side_lat(f, fin_side)

func _side_lat(f: float, side: int) -> float:
	var e := _edges(f)
	var t := e.y - FINISH_SIDE_IN if side > 0 else e.x + FINISH_SIDE_IN
	if side > 0 and fin_side > 0 and traffic_on and not road.closed: t = e.y     # (off the tarmac: _edges)
	return clampf(t, e.x, e.y)

## Circuits: the least distance (m) between side `side`'s parking lateral and the racing line over the stretch the
## parking places can take (FINISH_PARK_FIRST less the gaps of the other 7 cars of a full field, minus 10 m, to
## FINISH_PARK_FIRST + 10 m past the line at node 0).
func _park_clear(side: int) -> float:
	var lo := FINISH_PARK_FIRST - FINISH_PARK_GAP * 8.0; var hi := FINISH_PARK_FIRST + 10.0
	var d := 0.0; var best := INF; var i := 0
	while d <= hi and i < road.count:
		if d >= lo: best = minf(best, absf(_side_lat(float(i), side) - line_off[road.node(i)]))
		d += slen[road.node(i)]; i += 1
	return best

## The finish side against the line + offset at f, as rc.shift_at: [m right, slope per m, curvature line - path].
func _fin_shift(f: float) -> Vector3:
	var i := int(floorf(f))
	var line := lerpf(line_off[road.node(i)], line_off[road.node(i + 1)], f - floorf(f)) + offset
	var f1 := AiTactics._f_ahead(self, f, 3.0)
	var i1 := int(floorf(f1))
	var line1 := lerpf(line_off[road.node(i1)], line_off[road.node(i1 + 1)], f1 - floorf(f1)) + offset
	var t := _fin_lat(f)
	var r0 := t - line; var r1 := _fin_lat(f1) - line1
	return Vector3(r0, (r1 - r0) / 3.0, _curv_at(f) - rc.k_lat(self, road.node(i), t))

## Path curvature (1/m, + = left) the roll pull of CarModel._roll_pull adds this tick: heading -= sin(roll) x v x
## (next node's heading - this one's) / 128 per tick, over the 1.25 x v / TICK metres of the tick.
func _roll_pull_curv() -> float:
	if absf(car.roll_g) <= 3.0: return 0.0
	var d := road.heading_step(car.segment)
	return -sin(floorf(car.roll_g * 4.0) * TAU / 1024.0) * d / 128.0 * TICK / CarModel.POS_SCALE

## The line's direction at node i: the chord from the node before to the node after (the end chord at open road ends).
func _tangent(i: int) -> Vector2:
	var i0 := i - 1; var i1 := i + 1
	if not road.closed:
		i0 = clampi(i0, 0, road.count - 2); i1 = clampi(i1, i0 + 1, road.count - 1)
	return (pts[road.node(i1)] - pts[road.node(i0)]).normalized()

## The line's curvature at fractional node f (interpolated).
func _curv_at(f: float) -> float:
	var i := int(floorf(f))
	return lerpf(curv[road.node(i)], curv[road.node(i + 1)], f - floorf(f))

## Steering angle +0x18 (units) that gives the effective front axle angle `eff` (units) in this tick's 0x40e05:
## x 1.5 below 12 m/s (brake pedal < 10), x 0.5 with the brake pedal over 200, else steer - (steer x v) / 128 with the
## game's 32-bit wrap (CarModel.fix_steer_overflow off): monotonic with gaps, solved by bisection.
## Speed, speed_est and brake pedal as the coming tick sees them (CarModel.v_long / speed_est are the last tick's: with
## them the steering often landed on the wrong side of a wrap gap and the front axle angle jumped 2 units).
func steer_for_eff(eff: float, brake_pedal := -1) -> float:
	var h := car.heading
	var v := car.vel.dot(Vector2(sin(h), cos(h)))                       # v_long of the coming tick (0x40d60)
	var se := maxf(absf(car.vel.x), absf(car.vel.y)) + minf(absf(car.vel.x), absf(car.vel.y)) / 4.0   # 0x40908
	var bp := car.brake_pos if brake_pedal < 0 else brake_pedal
	if se < 12.0:
		return clampf(eff / 1.5 if bp < 10 else eff, -30.0, 30.0)
	if bp > 200: return clampf(eff * 2.0, -30.0, 30.0)
	var lo := -30.0; var hi := 30.0
	if _eff_of(hi, v) <= eff: return hi
	if _eff_of(lo, v) >= eff: return lo
	for _i in 24:
		var m := (lo + hi) * 0.5
		if _eff_of(m, v) < eff: lo = m
		else: hi = m
	# in a gap of the wrap (the wanted angle is unreachable): stay on the side the steering is on now (hysteresis over the
	# whole gap; taking the nearer side each tick made the front axle angle flip by 2 units every few ticks)
	if _eff_of(hi, v) - _eff_of(lo, v) > 0.1:
		# 0.02 units off the edge, a margin for the speed's quantisation
		return hi + 0.02 if car.steer >= (lo + hi) * 0.5 else lo - 0.02
	return (lo + hi) * 0.5

func _eff_of(steer: float, v: float) -> float:
	var prod := int(steer * 65536.0) * int(floorf(v * 256.0))
	if not car.fix_steer_overflow: prod = wrapi(prod, -0x80000000, 0x80000000)
	return steer - float(prod / 32768) / 65536.0

## Path curvature per radian of effective steering angle at speed v (calibrated; 1 / wheelbase at walking pace), for the
## grip factor `grip_f` the car has now (_grip_factor; the calibrated tables at GAIN_GRIPS, interpolated in log grip).
func gain(v: float) -> float:
	if grip_f == 1.0 or not cal.has("gain_g"): return maxf(_interp(cal.gain, v), 0.002)
	var gs: Array = GAIN_GRIPS
	var x := clampf(grip_f, gs[0], gs[gs.size() - 1])
	var j := 0
	while j < gs.size() - 2 and x > gs[j + 1]: j += 1
	var t := log(x / gs[j]) / log(gs[j + 1] / gs[j])
	return maxf(lerpf(_interp(cal.gain_g[j], v), _interp(cal.gain_g[j + 1], v), t), 0.002)

## The grip the car's tyres have now against flat ground (for the steering gain): CarModel.grip_scale x the road's
## grip bonus over the front axle's limit without it (banks and dips more, crests less: CarModel._track_bonus).
func _grip_factor() -> float:
	var lf := car.lim_front
	var base := lf - car.grip_bonus
	if base < 1.0 or lf <= 0.0: return car.grip_scale
	return clampf(car.grip_scale * lf / base, GAIN_GRIPS[0], GAIN_GRIPS[GAIN_GRIPS.size() - 1])

## One physics tick: the inputs, the car's tick, then progress and recovery.
func tick() -> void:
	# standing start: rev in N (during the countdown, and without one as long as it pays, calibrate's launch_free) then
	# D at full throttle: the clutch engages at high revs (the first gear's launch term, see _launch_cal)
	var rev := -1
	if launching:
		if hold: _held = true
		var p: int = cal.get("launch_hold" if _held else "launch_free", 0)
		if not hold and (p == 0 or car.rpm >= launch_rpm(car.pbs, p) - LAUNCH_RPM_TOL):
			launching = false; launch_run = true
		else:
			rev = p
	# spun or pointing the wrong way: brake to a stop, then the turn-around (_spin_update; its inputs replace the driver's)
	_spin_update()
	# gearbox: the automatic, the selector set to D directly once the car may start (the turn-around's reverse legs:
	# R instead)
	var sel := 1 if spin == Spin.TURN and turn_leg < 0 else 3
	if not hold and not launching and car.selector != sel: car.set_selector(sel)
	if launch_run and (car.gear != 0 or car.v_long > LAUNCH_END_V or absf(steer_corner) > LAUNCH_STEER_MAX):
		launch_run = false
	if rubber: _rubber()
	if fin_side == 0 and _past_line() and (not road.closed or race_done): _finish_side()
	var racing := not rc.others.is_empty()
	if racing: rc.update(self)            # the other cars: path, speed cap, horn (ai_tactics.gd)
	var i := inputs()
	if spin != Spin.NONE: i = _spin_inputs()
	if rev >= 0: i[1] = rev; i[2] = 0
	car.drive_tick(i[0], i[1], i[2])
	if racing or rc.honk_ticks > 0: rc.after_tick()
	ticks += 1
	_watch()

func _watch() -> void:
	var dt := 1.0 / TICK
	# progress in nodes, unwrapped on circuits
	var f := car_f()
	var n := float(road.count)
	if road.closed:
		var base := floorf(progress / n) * n
		var cand := base + fposmod(f, n)
		if cand < progress - n * 0.5: cand += n
		elif cand > progress + n * 0.5: cand -= n
		progress = cand
		var lap := int(floorf((progress - float(CarModel.START_NODE)) / n))
		if lap > laps:
			laps = lap; lap_ticks.append(ticks - _lap_start); _lap_start = ticks
	else:
		progress = f
	if progress > best_progress + 2.0 / 6.0:
		best_progress = progress; stuck_t = 0.0
	elif not hold and not finished and not car.crashed:
		# not while crashed: the crash mode ends as the player's does (CarModel: drives on, or is put back on the road when
		# its countdown runs out)
		stuck_t += dt
	# held behind a car by the tactics' follow cap (owner 2026-12-09: the reset only when a long, absolute standstill
	# threatens): the long limit. (The same morning's rule let the timer stand while it waited: behind a standing car it
	# then waited for ever.)
	var stuck_max := STUCK_BLOCKED if not rc.others.is_empty() and rc.held_back() else STUCK_TIME
	# spun, turning round, or just after a slide: the turn-around gets its time first (TURN_STUCK)
	if spin != Spin.NONE or _slip_t < SLIP_HOLD: stuck_max = maxf(stuck_max, TURN_STUCK)
	_slip_t = 0.0 if spin != Spin.NONE or catch_w > 0.0 else _slip_t + dt
	if car.crash_end != 0: stuck_t = 0.0; best_progress = progress     # a crash ended: a new start from where it is
	crossed = crossed or _past_line()
	if crossed and absf(car.v_long) < 0.5: finished = true
	# the recovery as the player's reset (owner 2026-12-09): off the road data (RaceEnd.left_road, as the player); the
	# crash mode ends in CarModel as the player's does (no timer here). Never because it spun or points the wrong way
	# (_spin_update turns it round). The stuck timer stays the last resort.
	if RaceEnd.left_road(car) or stuck_t > stuck_max:
		# past the finish line no recovery: stuck or turned round there (a run-off wall), or off the end of the road
		# data, it is simply finished
		if crossed: finished = true
		else: recover()

# --- spin and turn-around (Reloaded's own, owner 2026-12-09; docs/AI_DRIVER.md "Spin and turn-around") ---

## The car's heading off the road direction at its node (rad, + = the road points left of the car).
func _road_err() -> float:
	return wrapf(road.heading[road.node(car.segment)] - car.heading, -PI, PI)

## Per tick before the inputs: enter / leave the spun states. Moving and pointing more than SPIN_DEG off the road (spun,
## or driving the wrong way): STOP. Standing (below TURN_V) more than TURN_DEG off it: TURN, the turn-around. It ends
## within TURN_DONE_DEG: normal driving from where the car stands (a new capture: it merges onto the line), the stuck
## timer from there. Not at the start, crashed (the crash mode ends as the player's), past the finish line.
func _spin_update() -> void:
	turn_wait = false
	if hold or launching or car.crashed or _past_line() or finished:
		if spin != Spin.NONE: _spin_end(false)
		return
	var off := absf(_road_err())
	var v := car.vel.length()
	if spin == Spin.NONE:
		if not car.on_ground: return
		if (v >= TURN_V and off > deg_to_rad(SPIN_DEG)) or (v < TURN_V and off > deg_to_rad(TURN_DEG)):
			spin = Spin.STOP; spins += 1; turn_legs = 0     # racecraft: no plans while spun (AiTactics.update)
	if spin != Spin.NONE and off < deg_to_rad(TURN_DONE_DEG):
		_spin_end(true); return
	if spin == Spin.STOP and v < TURN_V:
		spin = Spin.TURN
		turn_dir = _turn_choose()
		turn_leg = 1 if _leg_ok(1, true) or not _leg_ok(-1, true) else -1

## The turn-around (or the spin) is over: normal driving from here. `done`: it ended facing the road.
func _spin_end(done: bool) -> void:
	spin = Spin.NONE; turn_wait = false
	if not done: return
	turns += 1
	stuck_t = 0.0; best_progress = progress
	steer_trim = 0.0; us_level = 0.0; _us_out_prev = 0.0; thr_hold = 0.6
	rj_len = 0.0; rj_end = 0.0; rj_exit = false; _rj_pending = true       # merge onto the line from where it stands
	lz_on = false; lz_fixed = false

## Which way to turn round: the shorter rotation, or (more than 150 deg off) the side with more room for the forward
## leg (a forward leg with the lock to the car's left sweeps it to its left).
func _turn_choose() -> float:
	var e := _road_err()
	if absf(e) < deg_to_rad(150.0): return signf(e) if e != 0.0 else 1.0
	var lft := Vector2(cos(car.heading), -sin(car.heading))
	var lat := road.lateral(car.segment, car.pos)
	var n := road.node(car.segment)
	var h := road.heading[n]
	var rgt := Vector2(-cos(h), sin(h))
	var room_r := road.verge_r[n] - lat; var room_l := road.verge_l[n] + lat
	return 1.0 if (room_r if lft.dot(rgt) > 0.0 else room_l) >= (room_l if lft.dot(rgt) > 0.0 else room_r) else -1.0

## Can a leg (`dir` +1 forward, -1 reverse) go on: the two corners of the bumper in that direction, TURN_LOOK + the
## stopping distance further on, inside the tarmac less TURN_EDGE (the walls' limits less TURN_WALL when the car's
## centre is off the tarmac). `start`: from a standstill (no stopping distance).
func _leg_ok(dir: int, start := false) -> bool:
	var h := car.heading
	var fwd := Vector2(sin(h), cos(h)); var lft := Vector2(cos(h), -sin(h))
	var half := car.crash.half
	var v := 0.0 if start else car.vel.length()
	var look := TURN_LOOK + v * v / 6.0
	var n0 := road.node(car.segment)
	var lat0 := road.lateral(car.segment, car.pos)
	var wide := lat0 < -road.verge_l[n0] or lat0 > road.verge_r[n0]
	for side: float in [-1.0, 1.0]:
		var p := car.pos + fwd * float(dir) * (half.z + look) + lft * side * half.x
		var sg := road.track_segment(car.segment, p)
		var n := road.node(sg)
		var lat := road.lateral(sg, p)
		if wide:
			if lat < -road.barrier_l[n] + TURN_WALL or lat > road.barrier_r[n] - TURN_WALL: return false
		elif lat < -road.verge_l[n] + TURN_EDGE or lat > road.verge_r[n] - TURN_EDGE: return false
	return true

## A car arriving from behind (racecraft's cars on this road) that would be here within TURN_YIELD_T: wait. Only a car
## the AI can see (AiTactics.sees: no magic sight).
func _turn_yield() -> bool:
	var f := car_f()
	var h := road.heading[road.node(car.segment)]
	var fw := Vector2(sin(h), cos(h))
	for c: CarModel in rc.others:
		if c == null or c == car or c.track != road: continue
		var d := AiTactics._dist(self, f, node_f(c))              # + = the other car ahead
		if d >= 0.0: continue
		var vc := CarCollision._vel(c).dot(fw)
		if vc < TURN_YIELD_V: continue
		if not AiTactics.sees(self, c): continue
		var gap := -d - car.crash.half.z - c.crash.half.z
		if gap / vc < TURN_YIELD_T: return true
	return false

## The inputs while spun: STOP: wheels straight, brake (BRAKE_MAX) to a stop. TURN: legs at full lock and TURN_SPEED,
## forward (D) with the lock towards turn_dir, reverse (R) with the opposite lock, each until its end of the car comes
## within TURN_LOOK of the tarmac's edge (_leg_ok), then a stop and the other leg (a three-point turn; on a wide road
## one forward leg). A car arriving from behind (_turn_yield): stand and wait.
func _spin_inputs() -> Array:
	var v := car.v_long
	if spin == Spin.STOP:
		return [0.0, 0, _pedal(BRAKE_MAX)]
	turn_wait = _turn_yield()
	var steer := 30.0 * turn_dir * float(turn_leg)
	if turn_wait:
		return [steer, 0, _pedal(BRAKE_MAX)]
	# moving against the leg's direction (the last leg's roll, or the gear not yet engaged): brake first
	if v * float(turn_leg) < -0.3:
		return [steer, 0, _pedal(BRAKE_MAX)]
	if not _leg_ok(turn_leg):
		if absf(v) > 0.3: return [steer, 0, _pedal(BRAKE_MAX)]
		turn_leg = -turn_leg; turn_legs += 1
		return [30.0 * turn_dir * float(turn_leg), 0, _pedal(BRAKE_MAX)]
	var sp := absf(v)
	var thr := clampf(TURN_THR + TURN_THR_GAIN * (TURN_SPEED - sp), 0.0, 1.0)
	if sp > TURN_SPEED + 1.0: return [steer, 0, _pedal(0.3)]
	return [steer, _pedal(thr), 0]

## The player's place for the rubber band (once per drawn frame is enough): fractional node `f` (node_f), speed `v`
## (m/s), `neutral` = crashed or finished (standing below RB_PLAYER_STAND counts too).
func set_player(f: float, v: float, neutral := false) -> void:
	player_neutral = neutral or absf(v) < RB_PLAYER_STAND
	if road.closed:
		var n := float(road.count)
		var ref := player_prog if not is_nan(player_prog) else progress
		var cand := floorf(ref / n) * n + fposmod(f, n)
		if cand < ref - n * 0.5: cand += n
		elif cand > ref + n * 0.5: cand -= n
		player_prog = cand
	else:
		player_prog = f

## Rubber band, per tick: the gap, the target effect from it (0 in the dead zone and while neutral) and the filter.
func _rubber() -> void:
	if is_nan(player_prog): rb_k = 0.0; return
	rb_gap = (progress - player_prog) * RB_NODE_LEN
	var target := 0.0; var far := 0.0
	if not (player_neutral or hold or _past_line()):
		target = -signf(rb_gap) * smoothstep(rb_dead, maxf(rb_full, rb_dead + 1.0), absf(rb_gap))
		if rb_gap > 0.0: far = smoothstep(maxf(rb_full, rb_dead + 1.0), maxf(RB_FAR, rb_full + 1.0), rb_gap)
	var a := minf(1.0 / (TICK * maxf(rb_tau, 0.05)), 1.0)
	rb_k += (target - rb_k) * a
	rb_far += (far - rb_far) * a
	if _past_line() or (absf(rb_k) < 1e-4 and target == 0.0): rb_k = 0.0
	if _past_line() or (rb_far < 1e-4 and far == 0.0): rb_far = 0.0

## The player's car for the rubber band's performance comparison (cached calibration of both cars): perf_adv = the
## geometric mean of the ratios opponent / player of the top speed, the acceleration (1 / time 0 ... PERF_V) and the
## mean lateral limit over 20 ... 60 m/s, less 1; rb_strong = clamp(perf_adv / RB_PERF_FULL, 0, 1).
func set_player_car(pbs: Dictionary) -> void:
	var pc := calibrate(pbs)
	player_car = str(pbs.get("_name", "car"))
	player_vtop = float(pc.vtop)
	var r_top := float(cal.vtop) / maxf(float(pc.vtop), 1.0)
	var r_acc := float(pc.t_acc) / maxf(float(cal.t_acc), 0.1)
	var r_lat := _lat_mean(cal) / maxf(_lat_mean(pc), 1.0)
	perf_adv = pow(r_top * r_acc * r_lat, 1.0 / 3.0) - 1.0
	rb_strong = clampf(perf_adv / RB_PERF_FULL, 0.0, 1.0)

static func _lat_mean(c: Dictionary) -> float:
	var s := 0.0; var n := 0
	for i in CAL_SPEEDS.size():
		if CAL_SPEEDS[i] >= 20.0 and CAL_SPEEDS[i] <= 60.0: s += float(c.lat[i]); n += 1
	return s / maxf(n, 1)

## Rubber band factors now: effective strength (ahead; behind the strength stays and the grip rises:
## CarModel.grip_scale), target speed cap (x top speed), engine power (CarModel.power_scale).
func strength_eff() -> float:
	return lerpf(strength, strength_lo, -rb_k) if rb_k < 0.0 else strength

## Ahead: (1 - rb_speed_ahead (+ RB_SPEED_STRONG by rb_strong)) x |k|, less RB_SPEED_FAR x rb_strong x rb_far.
func speed_factor() -> float:
	if rb_k >= 0.0: return 1.0
	return 1.0 - (rb_speed_ahead + RB_SPEED_STRONG * rb_strong) * -rb_k - RB_SPEED_FAR * rb_strong * rb_far

## Reference of the ahead cap: the opponent's top speed, moved towards the player car's lower one by rb_strong.
func cap_ref() -> float:
	var vt := float(cal.vtop)
	if player_vtop <= 0.0: return vt
	return lerpf(vt, minf(vt, player_vtop), rb_strong)

## Very short form for the debug map's opponent label (debug_map.gd): k, effective strength, grip and power factor,
## ahead the speed cap (m/s); "RB neutral" while it does not act, "" without rubber band.
func rubber_short() -> String:
	if not rubber: return ""
	if player_neutral or hold or _past_line(): return "RB neutral"
	var t := "k%+.2f S%.2f G×%.2f P×%.2f" % [rb_k, strength_eff(), car.grip_scale, car.power_scale]
	if rb_k < 0.0: t += " cap %.0f m/s" % (speed_factor() * cap_ref())
	return t

## One line for main.gd's debug text (F3).
func rubber_text() -> String:
	if not rubber: return "Opponent rubber band off"
	return "Opponent rubber band: gap %+6.0f m%s   k %+5.2f   strength %.2f   grip x%.3f   speed x%.3f (cap %.0f m/s)   power x%.3f   car %+.0f%% vs %s (strong %.2f)" % [
		rb_gap, " (neutral)" if player_neutral or hold or _past_line() else "", rb_k, strength_eff(), car.grip_scale,
		speed_factor(), speed_factor() * cap_ref() if rb_k < 0.0 else INF, car.power_scale, perf_adv * 100.0, player_car,
		rb_strong]

## The car is past the finish line (or has been: crossed). Open roads: from stop_node on; circuits: once the race's
## standings found it finished (race_done, after race.laps laps; without a race the circuits never end).
func _past_line() -> bool:
	return crossed or (stop_node >= 0 and not road.closed and car.segment >= stop_node) or (race_done and road.closed)

## Recovery (the only place that moves the car directly): stand on the line two nodes ahead of the furthest point
## reached, heading along the road, in D, speed 0; if another car (rc.others) is there, at the first free place ahead
## (_place_free). Props knocked over stay knocked over. What the driver and racecraft kept about the situation before
## (contact, understeer response, plan, the car followed, its own track) is dropped: a new start from where it stands.
func recover() -> void:
	var seg := road.node(int(floorf(best_progress)) + 2)
	var k := 0
	while k < RECOVER_SCAN and not _place_free(seg) and (road.closed or seg < road.count - 3):
		seg = road.node(seg + 1); k += 1
	var knocked := road.knocked.duplicate()
	var sig := car.start_in_gear
	car.start_in_gear = true
	car.reset()
	car.start_in_gear = sig
	road.knocked = knocked
	var h := road.heading[seg]
	car.heading = h; car.segment = seg; car.pos = pts[seg]
	car.place_on_road()
	car.prev_pos = car.pos; car.prev_heading = car.heading; car.prev_height = car.height
	car.prev_pitch = car.pitch; car.prev_roll = car.roll
	stuck_t = 0.0; steer_trim = 0.0
	spin = Spin.NONE; turn_wait = false; turn_legs = 0; catch_w = 0.0; _slip_t = SLIP_HOLD
	rj_len = 0.0; rj_end = 0.0; rj_exit = false; _rj_pending = true      # on the line: no merge unless an offset is set
	lz_on = false; lz_fixed = false                                      # (or on its side again: _lazy_update)
	# nothing of the contact, flight or crash before reaches the new place (the capture above is the only one), no
	# understeer response and the holding pedal as at a start
	_touch = 0; _rj_contact = 0; _rj_was_off = false; _rj_air = 0; _rj_crash = false; _rj_pre = 0.0
	us_level = 0.0; _us_out_prev = 0.0; thr_hold = 0.6
	rc.placed()
	car.grip_scale = 1.0                 # car.reset() did it too; past the line inputs() sets it again
	recoveries += 1

## Is the line at node `seg` free for the recovery: every other car racecraft knows (rc.others, on this road) at least
## RECOVER_GAP away between the bumpers or RECOVER_SIDE between the sides (the car standing along the road)?
func _place_free(seg: int) -> bool:
	for c: CarModel in rc.others:
		if c == null or c == car or c.track != road: continue
		var ho := AiTactics._half(c, road)
		var d := absf(AiTactics._dist(self, float(seg), node_f(c)))
		var l := absf(road.lateral(c.segment, CarCollision._pos(c)) - line_off[seg])
		if d < car.crash.half.z + ho.y + RECOVER_GAP and l < car.crash.half.x + ho.x + RECOVER_SIDE: return false
	return true

# --- calibration ---

## What the car can do in this physics, measured by short headless drives on flat ground (cached per car):
## lat[i] = usable lateral acceleration v x yaw rate (m/s^2) at CAL_SPEEDS[i], brake[i] = deceleration with the
## brake pedal BRAKE_MAX, vtop = top speed reached on the flat.
static func calibrate(pbs: Dictionary) -> Dictionary:
	var key: String = str(pbs.get("_name", "car"))
	var hit: Variant = _cal_get(key, "cal", pbs, [], TYPE_DICTIONARY)
	if hit != null: return hit
	var c := _test_car(pbs)
	# acceleration run to the top speed (time to PERF_V: the rubber band's performance comparison), then the brake run
	var vtop := 0.0; var same := 0; var t_acc := -1.0
	var vs := PackedFloat32Array()
	for t in 30 * 90:
		c.drive_tick(0.0, 255, 0)
		vs.append(c.v_long)
		if t_acc < 0.0 and c.v_long >= PERF_V: t_acc = (t + 1) / TICK
		if c.v_long > vtop + 0.02: vtop = c.v_long; same = 0
		else: same += 1
		if same > 60: break
	if t_acc < 0.0: t_acc = 60.0
	# the full-throttle acceleration at each speed (m/s^2, over the second around it: the gear changes averaged; 0
	# where the car does not get there), for models that drive the car ahead (AiTactics)
	var acc: Array = []
	for v0: float in CAL_SPEEDS:
		var ti := 0
		while ti < vs.size() and vs[ti] < v0: ti += 1
		if ti >= vs.size(): acc.append(0.0); continue
		var ta := maxi(ti - 15, 0); var tb := mini(ti + 15, vs.size() - 1)
		acc.append(maxf((vs[tb] - vs[ta]) * TICK / maxf(tb - ta, 1), 0.0))
	var brake := _brake_run(c)
	# lateral: per speed, hold the speed and ramp the steering until the car slides
	var lat: Array = []; var eff_lat: Array = []
	for v0: float in CAL_SPEEDS:
		lat.append(_lat_test(pbs, minf(v0, vtop - 1.0)))
		eff_lat.append(_lat_eff)
	# single-speed outliers out (from 20 m/s on): at most LAT_SPIKE x the larger neighbour. The ramp test now and then
	# catches a transient: 911 at 65 m/s measured 23.6 m/s^2 between 16.4 and 16.7, and its profile took AL3 1430 ...
	# 1460 at 65 m/s, 3 m/s too fast (the car slid 7 m wide)
	for i in range(3, lat.size()):
		var nb: float = lat[i - 1] if i == lat.size() - 1 else maxf(lat[i - 1], lat[i + 1])
		lat[i] = minf(lat[i], nb * LAT_SPIKE)
	# the front's peak angle: median of the angles at the lateral limit from 20 m/s on (single speeds scatter: wrap gaps)
	var ep: Array = []
	for i in CAL_SPEEDS.size():
		if CAL_SPEEDS[i] >= 20.0 and eff_lat[i] > 0.0: ep.append(eff_lat[i])
	ep.sort()
	var gn: Array = []
	for v0: float in CAL_SPEEDS:
		gn.append(_gain_test(pbs, minf(v0, vtop - 1.0)))
	# the gain with more or less grip (CarModel.grip_scale): the road's grip bonus (banks, dips; crests take grip away,
	# 0x4071c) and the rubber band's boost change it as much (TR4's bank: axle limits x 3.5, gain x 3 at 78 m/s)
	var gg: Array = []
	for gs: float in GAIN_GRIPS:
		var row: Array = []
		for i in CAL_SPEEDS.size():
			row.append(gn[i] if gs == 1.0 else _gain_test(pbs, minf(CAL_SPEEDS[i], vtop - 1.0), gs))
		gg.append(row)
	var r := {"lat": lat, "brake": brake, "vtop": vtop, "gain": gn, "gain_g": gg, "eff_lat": eff_lat,
		"eff_peak": ep[ep.size() / 2] if not ep.is_empty() else EFF_LOCK, "t_acc": t_acc, "acc": acc,
		"gain_lo": _gain_test(pbs, GAIN_LO_V)}
	_launch_cal(pbs, r)
	_cal_cache[key] = r
	AiCache.store("cal", [AiCache.pbs_hash(pbs)], r)
	return r

## The launch through the driver interface (stand in N with the throttle pedal p, set_selector(3), throttle 255): the
## pedal with the shortest time to LAUNCH_V, once with unlimited revving (a countdown: `launch_hold`, its time
## `t_launch_hold`) and once with the revving counted (no countdown: `launch_free`, `t_launch_free`); pedal 0 = no
## revving, straight into D. Revving in N is what the player can do in the countdown too: with the clutch engaging at
## high revs, the first gear's launch term (0x3f05b: force from the engine / road speed difference, throttle > 250)
## gives wheelspin and the full grip instead of the torque table at idle (Diablo 7.0 -> 5.7 s to 100 km/h).
## The brake run from the car's speed (BRAKE_MAX) down to 2 m/s: mean deceleration per CAL_SPEEDS bin.
static func _brake_run(c: CarModel) -> Array:
	var brake: Array = []; brake.resize(CAL_SPEEDS.size()); brake.fill(0.0)
	var cnt: Array = []; cnt.resize(CAL_SPEEDS.size()); cnt.fill(0)
	var prev := c.v_long
	for _t in 30 * 30:
		c.drive_tick(0.0, 0, _pedal(BRAKE_MAX))
		var a := (prev - c.v_long) * TICK; prev = c.v_long
		if c.v_long < 2.0: break
		var b := _bin(c.v_long)
		brake[b] += a; cnt[b] += 1
	for i in brake.size():
		brake[i] = brake[i] / cnt[i] if cnt[i] > 0 else -1.0
	_fill(brake)
	return brake

static func _launch_cal(pbs: Dictionary, r: Dictionary) -> void:
	for free in [false, true]:
		var best := INF; var bp := 0
		for p in LAUNCH_PEDALS:
			var t := _launch_test(pbs, p, free)
			if t < best - 0.01: best = t; bp = p
		r["launch_free" if free else "launch_hold"] = bp
		r["t_launch_free" if free else "t_launch_hold"] = best

## Ticks to LAUNCH_V (in s): rev in N with pedal p (until the rpm stands at its limit), D, throttle 255. free: the
## revving counts.
static func _launch_test(pbs: Dictionary, p: int, free: bool) -> float:
	var c := CarModel.new()
	c.load_pbs(pbs); c.driver = true
	var n := 0
	if p > 0:
		var lim := launch_rpm(pbs, p)
		while n < 90 and c.rpm < lim - LAUNCH_RPM_TOL:
			c.drive_tick(0.0, p, 0); n += 1
		if not free: n = 0
	c.set_selector(3)
	for t in 30 * 15:
		c.drive_tick(0.0, 255, 0)
		if c.v_long >= LAUNCH_V: return (n + t + 1) / TICK
	return INF

## The rpm the engine stands at in N with throttle pedal p (0x3ea98: the limit redline x pedal / 256).
static func launch_rpm(pbs: Dictionary, p: int) -> int:
	return (int(pbs.get("redline", 6000)) * p) >> 8

static func _bin(v: float) -> int:
	var best := 0
	for i in CAL_SPEEDS.size():
		if absf(CAL_SPEEDS[i] - v) < absf(CAL_SPEEDS[best] - v): best = i
	return best

## Gaps (-1) take the neighbour's value.
static func _fill(t: Array) -> void:
	for i in t.size():
		if t[i] < 0.0:
			var j := i
			while j < t.size() and t[j] < 0.0: j += 1
			t[i] = t[j] if j < t.size() else (t[i - 1] if i > 0 else 5.0)

static func _test_car(pbs: Dictionary, grip := 1.0) -> CarModel:
	var c := CarModel.new()
	c.start_in_gear = true
	c.load_pbs(pbs)
	c.driver = true
	c.grip_scale = grip
	return c

static func _lat_test(pbs: Dictionary, v0: float, grip := 1.0) -> float:
	_lat_eff = 0.0
	var c := _test_car(pbs, grip)
	c.set_speed(v0)
	# settle the automatic's gear on a straight
	for _t in 45:
		c.drive_tick(0.0, _pedal(0.4 + (v0 - c.v_long) * 0.5), 0)
	c.set_speed(v0)
	var best := 0.0; var bad := 0
	for t in 150:
		var units := 30.0 * t / 150.0
		c.drive_tick(units, _pedal(minf(0.4 + (v0 - c.v_long) * 0.5, THROTTLE_TURN)), 0)
		var v := c.v_long
		if v < 2.0: break
		var slip := rad_to_deg(atan2(absf(c.v_lat), v))
		var al := v * deg_to_rad(c.yaw * CarModel.YAW_UNIT)
		if slip > CAL_SLIP_DEG or v < v0 * 0.8:
			bad += 1
			if bad > 3: break
		else:
			bad = 0
			if al > best: best = al; _lat_eff = deg_to_rad(absf(c.steer_eff) * 360.0 / 256.0)
	return best

static var _lat_eff := 0.0         # _lat_test: the effective front axle angle (rad) at the best lateral acceleration

## Steady path curvature per radian of effective steering angle (+0x18 set directly, the input path off) at a small
## angle (about 6 m/s^2 of the kinematic lateral acceleration), speed held.
static func _gain_test(pbs: Dictionary, v0: float, grip := 1.0) -> float:
	var c := _test_car(pbs, grip)
	c.set_speed(v0)
	for _t in 45:
		c.drive_tick(0.0, _pedal(0.4 + (v0 - c.v_long) * 0.5), 0)
	c.set_speed(v0)
	var wb: float = c.p.wheelbase
	var want := clampf(6.0 * wb / (v0 * v0), 0.04, 0.06)            # radians of steer_eff (>= 1.6 units: below, a dead zone)
	var drv := AiDriver.new(); drv.car = c
	var sk := 0.0; var se := 0.0
	for t in 60:
		c.drive_tick(drv.steer_for_eff(rad_to_deg(want) * 256.0 / 360.0, 0),
			_pedal(minf(0.4 + (v0 - c.v_long) * 0.5, THROTTLE_TURN)), 0)
		if t >= 40:
			sk += deg_to_rad(c.yaw * CarModel.YAW_UNIT) / maxf(c.v_long, 1.0)
			se += deg_to_rad(c.steer_eff * 360.0 / 256.0)
	return sk / se if absf(se) > 1e-6 else 1.0 / wb
