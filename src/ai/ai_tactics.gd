## AI tactics: the rebuilt racecraft (docs/AI_RACECRAFT_DESIGN.md, stages 1 + 2: follow, right of way, passing).
## One decision instead of many rules: every DECIDE_TICKS the AI lists the ways through the cars around it (its own
## path, and one path through each gap beside the cars it would reach), drives each ahead for HORIZON_T in a simple
## model with the other cars predicted, and takes the one that gets furthest along the road; it changes only for
## SWITCH_GAIN. Every tick, outside the comparison: the follow speed (never run into the car ahead) and the right of
## way (owner's rule 1: a car whose front is behind the other's centre has no claim). The follow speed is the only
## cap the tactics put on the driver.
##
## One per driver (AiDriver.rc); nothing of it runs while `others` is empty, so an AI driving alone is untouched. The
## old rule-based racecraft (ai_racecraft.gd) it replaced was deleted on 2026-12-10; the
## driver-facing interface, the horn, the geometry helpers and the follow constants came over from it unchanged. It
## reacts only to cars it can see (_see, sees, _recall). Deferred by the owner: blocked road (the AI follows a standing
## car down and waits; the driver's stuck timer resets it). Not yet in: defending (`defend` is stored, not used yet).
##
## Traffic (docs/AI_RACECRAFT_DESIGN.md 5, docs/TRAFFIC.md; traffic.gd puts its cars in `others` and marks them in
## `kinds`): a TRAFFIC car is hard. It is predicted from the plan it publishes (Traffic.plan, design 14.14, since
## 2026-12-14: its own model rolled ahead with what it has decided on, braking and evading included, given the racers as
## they are now; _from_traffic, and in _live), as another AI from its plan; without one (a wreck, a car out of sight) it
## keeps its lane (its road lateral, its lateral speed fading, its speed held; an oncoming car is just a car with negative
## speed). Since 2026-12-13 (design section 14, stage B2a; owner: a
## gap is stabbed through at full speed, braking only when no line allows an attempt): a hard car is tested where the
## model run meets it (_roll); a path that clears it, by however little, is driven flat out (a tight line only costs a
## tie-break in the score); a path that lies in it stays behind it (a car driving the AI's way) or ends there at a price
## (an oncoming one; update then brakes: _hit_stop); a hard car with room on one side only bounds every candidate
## (_forced) and its bound holds early (_cand); the follow speed applies only behind a hard car the taken candidate's
## own run stays behind (_live, _held_hard), never to an oncoming one. Without traffic `kinds` is empty and nothing
## changes.
##
## Several AIs (docs/AI_RACECRAFT_DESIGN.md 5, the full field since 2026-12-11): each decides on its own tick phase
## (`phase`: main.gd gives the k-th opponent k mod DECIDE_TICKS, so 7 AIs split 3 / 2 / 2 over the ticks) and publishes
## the path and speeds of the candidate it took (`pub_*`, _publish). Another AI in sight is then predicted by that plan
## (`peers`, _predict: its published places and speeds, shifted to where it is seen now, the difference across the road
## fading out within PRED_LAT_T) instead of "speed plus acceleration beside the racing line"; a plan older than
## PUB_MAX_AGE, a crashed or spinning AI, or a car out of sight: the usual prediction. With one AI nothing changes
## (no peers, phase 0).
##
## Horn (as the game's 0x79d0a, checked every HORN_CHECK ticks with the planner): behind a player's car by whole nodes
## g >= 1, in the same lane (the cars' widths overlap across the road), and |speed| > HORN_V_PER_NODE x g m/s (gap
## below 0.3 s at 6 m per node). One honk at a time, HORN_LEN + random(HORN_RAND) ticks (0x80a60); the next one only
## after it ended (while blocked: a series of short honks with gaps of 0 ... 3 ticks, as in the game). Reloaded limit
## (the owner's, 2026-12-08; the game honks without end behind a slow player): a series lasts at most HORN_BURST s (the
## running honk is cut there) and ends HORN_END s after its last honk started; then HORN_COOLDOWN s without a honk,
## whatever happens. `honking` per tick; the sound is the opponent's CarSound (Opponent.sound_tick: the opponent
## bank's slot 65, 0x80974).
##
## Coordinates of a decision: x = metres along the road's node line from node i0 (the node behind the car), d = metres
## right of the node line. Speeds are the car's (m/s); places advance CarModel.POS_SCALE x speed.
class_name AiTactics
extends RefCounted

# --- the driver-facing interface and the shared pieces (from the old racecraft, unchanged) ---
const LOOK_BEHIND := 80.0          # m behind the AI (centre to centre) in which other cars count
const MOVE_ACCEL := 3.0            # m/s^2: lateral acceleration budget of the merge back when a path ends (rejoin: 2) ...
const MOVE_GRIP := 0.9             # ... a move up to this share of the grip left (strength x lateral limit - the line's curve)
const HELD_DV := 0.3               # m/s: the follow cap within this of the AI's speed holds it back behind that car
const HELD_CLEAR := 0.5            # s: held back (held_back(): the driver's long stuck limit) until this long after the last such tick
const LAT_JUMP := 1.0              # m: a car's lateral place changing more than this in one tick (a reset, a recovery) is no
                                   # move: its lateral speed then from its velocity
const FOLLOW_GAP := 1.0            # m: bumper margin the closing must be stopped short of (following: no other gap kept)
const FOLLOW_REACT := 0.2          # s: reaction time before the planned braking acts (closing x this on top)
const FOLLOW_BRAKE := 0.6          # share of the calibrated braking deceleration x strength the closing is planned with
const FOLLOW_IN := 2.0             # 1/s: closer than FOLLOW_GAP the cap drops below the leader's speed by this x the metres inside
const DEFEND_DEFAULT := true       # defending on by default (main.gd --nodefend, race setup "Opponent defends"; not used yet)
const HORN_CHECK := 4              # ticks between checks (the planner 0x7a040 runs every 4 ticks)
const HORN_V_PER_NODE := 20.0      # m/s per node of gap (|speed| > 20 x gap: < 0.3 s at 6 m per node)
const HORN_LEN := 5                # ticks of a honk ...
const HORN_RAND := 15              # ... + random(15) ([0xdf48], [0xdf4c])
const HORN_BURST := 2.5            # s: Reloaded: a series of honks lasts at most this (from its first honk) ...
const HORN_END := 1.0              # s: ... and ends this long after its last honk started (no longer close) ...
const HORN_COOLDOWN := 6.0         # s: ... then no honk for this long

## What the driver does: its own reference (NONE), a path beside cars (PASS) or one that only keeps room (SIDE).
enum Plan { NONE, PASS, SIDE }
## What another car is; a car not in `kinds` is a RACER.
enum Kind { RACER, TRAFFIC }

var others: Array = []             # CarModel: every other car on the road (the AI's own car is skipped)
var players: Array = []            # CarModel: the cars the horn reacts to (humans)
var kinds := {}                    # CarModel -> Kind; a car not in it is a RACER (traffic.gd ai_view marks the traffic)
var tcars := {}                    # CarModel -> TrafficCar: the traffic car behind a TRAFFIC shell (ai_view) ...
var traffic: Traffic = null        # ... and its manager, whose plan() the prediction reads (_from_traffic)
var peers := {}                    # CarModel -> AiTactics: the other AIs of the race, whose published plans are read (main.gd)
var phase := 0                     # decision tick offset (0 ... DECIDE_TICKS - 1; main.gd: the opponent's index)
# --- the published plan (the candidate taken at the last decision; read by the other AIs' _predict) ---
var pub_f := PackedFloat32Array()  # per model step: fractional node (unwrapped, from the frame's node i0)
var pub_d := PackedFloat32Array()  # ... the car centre's lateral (m right of the node line)
var pub_v := PackedFloat32Array()  # ... its speed (m/s)
var pub_tick := -1                 # its car's timer_ticks when published (-1: none valid)
var fin_side := 0                  # past the finish line: the side its driver stops on (AiDriver._finish_side; read by the others)
var defend := DEFEND_DEFAULT       # (race setup; not used yet)
var plan := Plan.NONE
var plan_t := 0.0                  # the path's lateral at the car (m right of the node line; log and display)
var plan_car: CarModel = null      # the car the path passes (log and display)
var cap := INF                     # target speed cap this tick (m/s; INF = none), AiDriver.inputs
var cap_dec := 0.0                 # deceleration that goes with it (m/s^2, feed-forward of the brake pedal)
var follow_cap := INF              # debug (main.gd drive log): this tick's follow cap (_live)
var why := ""                      # what the cap is for (debug text)
var honk_ticks := 0                # ticks left of the running honk (0x17778)
var honking := false               # the horn sounds this tick (after_tick)
var _burst0 := -1                  # tick the running series of honks started (-1: none)
var _burst_last := 0               # tick its last honk started
var _horn_cool := 0                # no honk before this tick (HORN_COOLDOWN after a series)
var moves := 0                     # statistics: path changes (start, other sides, end), passes, honks
var passes := 0
var honks := 0
var obs: Array = []                # this tick's perception (_see)
var rng := RandomNumberGenerator.new()   # the horn's (its state is in the drive log's start event: verify/replay_log.gd)
var _ticks := 0
var _hw := 0.96                    # own half width across / half length along the road (this tick)
var _hl := 2.26
var _my_lat := 0.0                 # own lateral (m right of the node line)
var _my_vlat := 0.0                # own speed across the road (+ = right; positions advance 1.25 x this)
var _f := 0.0                      # own fractional node
var _car_fs := 0.0                 # the car in the planner's frame (along_f, lateral along the interpolated normal; _pf) ...
var _car_lat := 0.0
var _car_slope := 0.0              # ... and its lateral slope there (m across per m along the node line, + = to the right)
var _look := 8.0                   # the driver's look-ahead at the decision's speed (AiDriver.look_at): the error's decay (lag)
var _held_car: CarModel = null     # the car whose follow cap held the AI back (cap < v + HELD_DV), and the tick
var _held_tick := -10
var _lat_seen := {}                # CarModel -> Vector2(tick, its lateral place then): its lateral speed from the change
var _acc_seen := {}                # CarModel -> Vector3(tick, its speed then, its acceleration filtered (PRED_FILTER))

var active: bool:
	get: return plan != Plan.NONE

func _init() -> void:
	rng.seed = 0x79d0a


const HORIZON_T := 5.0             # s the candidates are driven ahead
const STEP_T := 0.2                # s: step of that model (numerical)
const DECIDE_TICKS := 3            # ticks between decisions (CPU only)
const PUB_MAX_AGE := 15            # ticks (0.5 s): an older published plan is not used (the usual prediction instead)
const SWITCH_GAIN := 2.0           # m: another candidate must get this much further than the running one
const COST_OFFLINE := 0.1          # m of score per m moved across the road (a tie-break: equal progress, smaller move)
const CLEAR_SIDE := 0.5            # m between the sides a path keeps beside a car where there is room
const CLEAR_TRAFFIC := 1.2         # m ... beside a TRAFFIC car (path bounds only; design 14.18)
const TIE_OVERLAP := 3.5           # m a path lies inside a car beside it at which the contact would tie the AI to that car's speed
                                   # fully (two real cars at CarCollision.FRICTION 0.1, verify/ai_tactics.gd --case=tie:
                                   # touching costs nothing, 0.3 m inside 8 % of the speed surplus, 1.0 m 28 %)
const PRED_LAT_T := 1.0            # s over which another car's lateral speed fades out in the prediction
const PRED_FILTER := 0.1           # per tick: filter of another car's measured acceleration
const MAX_SIDES := 3               # cars a candidate chooses a side of (the nearest; CPU only)
const PATH_BRAKE := 0.8            # share of the braking a path's curve limit is braked down to with (in the model, _cand)
const STEPS := 25                  # HORIZON_T / STEP_T
const PATH_MIN := 40               # nodes of a path at least (AiLines draws 150 m)
const PATH_MAX := 110

# --- the running path (road lateral per node from p_i0), valid while plan != NONE ---
var p_i0 := 0
var p_d := PackedFloat32Array()    # m right of the node line at node p_i0 + k
var p_k := PackedFloat32Array()    # its curvature there (1/m, + = left)
var run_sides := {}                # CarModel -> +1 (the AI right of it) / -1: the running candidate; empty = base
# --- the last decision, for the log and the screen (read only) ---
var cands: Array = []              # {id, sides, score, prog, move, note, bad, way, d: PackedFloat32Array, i0}
var cand_run := ""                 # id of the candidate kept or taken
var cand_best := ""                # id of the best-scoring one
var cand_margin := 0.0             # m: best other candidate's score - the running one's (before the decision)
var cand_serial := 0               # counts decisions (main.gd logs a '#cand' line per new one)
var in_way: CarModel = null        # the car of this tick's follow speed (null: none)
var decide_usec := 0               # time of the last decision (CPU check)
var decide_max_usec := 0
var decisions := 0
var decide_sum_usec := 0
var known := {}                    # CarModel -> its obs entry when last in sight (driven on while it is out of sight, _recall)
var sight_hidden := 0              # ticks x cars in reach but not in sight (checks) ...
var sight_recalled := 0            # ... of them still known from memory
var sight_dropped := 0             # remembered cars forgotten because the place they should be at came into sight (checks)
var sight_off := 0                 # ticks a remembered car is held more than 10 m from the real one (checks only: the AI never reads it)
var sight_checks := 0              # sight checks (cars x ticks)
var sight_usec := 0                # ... and their time (with `stats`)

# --- the frame of a decision ---
var g_n := 0
var g_seg := PackedFloat32Array()  # m from node i0 + k to the next
var g_cs := PackedFloat32Array()   # m from node i0 to node i0 + k
var g_line := PackedFloat32Array() # the racing line (+ offset) there
var g_lo := PackedFloat32Array()   # the tarmac for the car's centre
var g_hi := PackedFloat32Array()
var g_kr := PackedFloat32Array()   # the road's own curvature (1/m, + = left)
var g_prof := PackedFloat32Array() # the driver's target speed there (profile, rubber band)
var g_rj := PackedFloat32Array()   # the driver's running merge on top of the path there (m; AiDriver rejoin)
var g_pos := PackedVector2Array()
var g_right := PackedVector2Array()
var g_xm := 0.0                    # the AI's x
var g_lat0 := 0.0                  # the real car's lateral there (planner's frame, _see), the model run's start (_roll)
var g_v := 0.0
var g_a := 2.0                     # lateral budget of a move (m/s^2)
var g_vp := 25.0                   # m of road per s the lateral moves are planned for
var g_need := 0                    # node index from which the path must be the line (the lazy line's need node)
var g_acc := Vector2.ZERO          # full-throttle model: [the car's power factor, its top speed now]
var g_cal_acc: Array = []
var g_brk := 6.0                   # braking the model drives with
var _xf := PackedFloat32Array()    # the AI's free schedule (x per step, no cars)
var _vf := PackedFloat32Array()    # its speed
var _lo := PackedFloat32Array()
var _hi := PackedFloat32Array()
var _tg := PackedFloat32Array()
var _vc := PackedFloat32Array()
var _ob := PackedFloat32Array()
var _plo := PackedFloat32Array()   # per candidate: the path's bounds without the cars (beside the line), made reachable
var _phi := PackedFloat32Array()
var _clo := PackedFloat32Array()   # per candidate: the cars' bounds at node k, from the left (the path stays right of it) ...
var _chi := PackedFloat32Array()   # ... and from the right
var g_kcap := PackedFloat32Array() # the curvature the car holds at the free run's speed at node k (1/m)
var g_hard := PackedFloat32Array() # the bend a path can have there if the car brakes for it (1/m)
var g_left := PackedFloat32Array() # the curvature the line leaves there (1/m; see _frame)
var g_least := PackedFloat32Array() # the least bend of a move there
var g_lcv := PackedFloat32Array()  # |the racing line's curvature| there
var _elo := PackedFloat32Array()
var _xlo := PackedFloat32Array()
var _xhi := PackedFloat32Array()
var _ehi := PackedFloat32Array()
var _bh := PackedFloat32Array()     # per candidate: half the bend budget per node (1/m)
var _bneg := PackedFloat32Array()   # ... for a bend of the path to the left of the line's own / to the right (= _bh; one-sided
var _bpos := PackedFloat32Array()   # for a candidate bound by hard cars: turning less than the line takes no grip, _cand)
var _fr := PackedByteArray()       # per candidate: 1 where its bend budget is the grip left (no corner takes it)
var g_vfree := PackedFloat32Array() # the speed of the AI's free run at node k (beyond its reach: the profile)

func reset() -> void:
	plan = Plan.NONE; plan_car = null; cap = INF; cap_dec = 0.0; honk_ticks = 0; honking = false
	_burst0 = -1; _burst_last = 0; _horn_cool = 0
	moves = 0; passes = 0; honks = 0; why = ""; obs.clear()
	_ticks = 0; _held_car = null; _held_tick = -10
	_lat_seen.clear(); _acc_seen.clear()
	_drop(); known.clear()
	cands.clear(); cand_run = ""; cand_best = ""; cand_margin = 0.0; in_way = null
	pub_tick = -1; fin_side = 0

## The driver put the car somewhere else (AiDriver.recover): the path and the car that held it are dropped, and what
## the AI remembers of cars out of sight. What was measured about the other cars (_lat_seen, _acc_seen), the horn and
## the statistics stay.
func placed() -> void:
	plan = Plan.NONE; plan_car = null; _held_car = null; _held_tick = -10
	_drop(); known.clear()
	pub_tick = -1

## Held behind a car (the follow cap within the last HELD_CLEAR s): no progress is not "stuck" yet (AiDriver._watch:
## the long limit STUCK_BLOCKED instead of STUCK_TIME; owner 2026-12-09: the reset only when a long, absolute
## standstill threatens).
func held_back() -> bool:
	return _held_car != null and _ticks - _held_tick <= roundi(HELD_CLEAR * CarModel.TICK)

## After the car's tick: the honk timer (0x80974: plays while it runs, counted down per tick).
func after_tick() -> void:
	honking = honk_ticks > 0
	if honking: honk_ticks -= 1

func _drop() -> void:
	p_d = PackedFloat32Array(); p_k = PackedFloat32Array(); run_sides.clear(); _hit_stop = false; _held_hard = []

# --- per tick ---

func update(ai: AiDriver) -> void:
	cap = INF; cap_dec = 0.0; why = ""; follow_cap = INF
	in_way = null
	var car := ai.car
	_ticks += 1
	_f = ai.car_f()
	if ai.hold: pub_tick = -1; return                      # the countdown: nothing
	if car.crashed or ai.spin != AiDriver.Spin.NONE:
		# the car is wherever the crash or the spin leaves it: the path ends, the driver's rejoin takes over from there
		pub_tick = -1
		if plan != Plan.NONE: _let_go(ai)
		return
	if not car.on_ground: return                           # in the air: no decision, no cap; the path stays as it is
	_see(ai)
	if ai.fin_side != 0:
		# past the finish line (the driver pulls over, AiDriver._finish_side): no plans, only the follow speed
		in_way = _live(ai, car.v_long); _last_way = in_way
		return
	var v := car.v_long
	var w := _live(ai, v)                                  # the follow speed on the real places
	if (_ticks + phase) % DECIDE_TICKS == 0 or (w != null and w != _last_way) or cands.is_empty():
		var t0 := Time.get_ticks_usec()
		_decide(ai)
		decide_usec = Time.get_ticks_usec() - t0
		decide_max_usec = maxi(decide_max_usec, decide_usec); decide_sum_usec += decide_usec; decisions += 1
		# the path may have changed: the live check again on the new one
		cap = INF; cap_dec = 0.0; why = ""; follow_cap = INF; in_way = null
		w = _live(ai, v)
	_last_way = w
	if _hit_stop and cap > 0.0:
		# the taken candidate ends in a car coming at the AI (no path avoids it): lose speed before the hit
		cap = 0.0; cap_dec = 12.0; why = "hit"
	if trace and _ticks % 3 == 0:
		var t := "#tac %d f %.1f lat %+.2f ref %+.2f v %.1f cap %s %s |" % [_ticks, _f, _my_lat, ai.ref_lateral_at(_f), v,
			("%.1f" % cap) if cap < INF else "-", why]
		for o: Dictionary in obs: t += " [d %+.1f lat %+.2f v %.1f]" % [o.d, o.lat, o.v]
		print(t + " | " + cand_line())
	_horn(v)

var _last_way: CarModel = null
var _held_hard: Array = []         # the hard cars the taken candidate's model run stays behind (the follow speed is theirs only)
var _hit_stop := false             # the taken candidate's model run ends in an oncoming hard car (update: full braking)
var _forced: Array = []            # this decision: {o, s}: hard cars with room on one side only, a bound on every candidate
var _hlo := PackedFloat32Array()   # per candidate: the hard cars' bounds at node k (as _clo / _chi; they win over those)
var _hhi := PackedFloat32Array()
var force := ""                    # test hook (verify/ai_tactics.gd): the candidate with this id is taken whenever it exists
static var see_all := OS.get_cmdline_user_args().has("--tac-seeall")  # comparison runs: every car in reach is seen (as before the sight check)
static var no_end := OS.get_cmdline_user_args().has("--tac-noend")  # comparison runs: the score without the end speed's value
## m between the sides a path keeps beside a TRAFFIC car where there is room: CLEAR_TRAFFIC; the path bounds only
## (_cand, _wall_bound); the crossing test, the tie-break price and the follow speed keep CLEAR_SIDE (design 14.18).
## Comparison runs: --tac-clear-traffic=<m> (0.5 = as before 14.18).
static var clear_traffic := _arg_f("--tac-clear-traffic=", CLEAR_TRAFFIC)
static func _arg_f(key: String, def: float) -> float:
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with(key): return a.substr(key.length()).to_float()
	return def
## The side gap a path's bound keeps beside car o: clear_traffic beside a traffic car, CLEAR_SIDE beside a racer.
static func _clear(o: Dictionary) -> float:
	return clear_traffic if int(o.kind) == Kind.TRAFFIC else CLEAR_SIDE
static var stats := false          # verify runs: count the decisions whose path breaks the invariant (see _cand)
static var inv_dec := 0            # decisions counted
static var inv_run := 0            # ... whose taken candidate's own bend limits the speed below the free run's
static var inv_any := 0            # ... with any candidate doing so
static var inv_max := 0.0          # m/s below, at most (taken candidates)
static var inv_paid := 0           # decisions whose taken candidate bends in a corner that leaves no grip (it pays in its score)
static var inv_paid_max := 0.0
static var inv_off := 0            # decisions whose taken path leaves the tarmac by more than 0.1 m (beyond where it starts)
static var inv_off_max := 0.0
static var dbg_live := OS.get_cmdline_user_args().has("--dbg-live")   # a line per car ahead every tick (verify runs)
static var trace := OS.get_cmdline_user_args().has("--tac-trace")   # a line every 3 ticks (verify runs)
static var whynot := OS.get_cmdline_user_args().has("--whynot")   # diagnosis (verify/full_field.gd --whynot): _wn_decide
static var wn_now := 0             # --whynot: the race's tick (set by the check)

## Perception: every other car in reach that the AI can see (sees: a clear line from its eye to that car; owner
## 2026-12-10 "no magic sight"), as the old racecraft measured it (places from TrackRoad.along_f, the lateral speed
## from the change of the lateral place, the acceleration filtered). A car that went out of sight stays known where it
## would be by now (_recall) until that place is in sight or out of reach. Everything else here works on `obs` only.
func _see(ai: AiDriver) -> void:
	obs.clear()
	var car := ai.car; var road := ai.road
	var me := View.of(car, road)                             # (not crashed here, update: its place is car.pos)
	_hw = me.half.x; _hl = me.half.y
	_my_lat = me.lat; _my_vlat = me.vlat
	var fme := me.f
	if not kinds.is_empty():
		# (hard cars only, _room) where the car is in the frame its paths and its reference are in, and how it moves across
		# it (its move of one tick: the rate the error to the reference starts its decay with, lag)
		var q0 := _pf(road, car.segment, car.pos)
		var q1 := _pf(road, car.segment, car.pos + CarCollision._vel(car) * (CarModel.POS_SCALE / CarModel.TICK))
		var adv := (q1.x - q0.x) * _seg_len(road, int(floorf(q0.x)))
		_car_fs = q0.x; _car_lat = q0.y; _car_slope = (q1.y - q0.y) / adv if adv > 0.05 else 0.0
	var reach := CarModel.POS_SCALE * maxf(ai.vtop_eff(), 30.0) * HORIZON_T + 30.0
	var past := ai.stop_node < 0 or ai.road.closed or ai._past_line()   # circuits: below
	# circuits with the race's laps (RaceOrder): on its last lap the cars that finished and stand past the line ahead
	# (nodes ahead >= the nodes to the line at node 0) are no obstacle; on an earlier lap it sees them all (it laps them)
	var to_line := -1
	if ai.road.closed and ai.race != null and not ai._past_line() and ai.race.on_last_lap(car): to_line = road.count - car.segment
	for c: CarModel in others:
		if c == null or c == car or c.track != road: continue
		# Finish (owner 2026-12-11): before its own line a car past the finish line is no obstacle (finished cars stand
		# 100 ... 220 m past it; the field queued up behind them): not seen, not remembered. Past the line all count.
		if not past and c.segment >= ai.stop_node and not kinds.has(c): known.erase(c); continue   # (traffic is real there)
		if to_line > 0 and ai.race.finished(c) and posmod(c.segment - car.segment, road.count) >= to_line:
			known.erase(c); continue
		var w := View.of(c, road)
		var fa := w.f
		var d := _dist(ai, fme, fa)
		var in_reach := d <= reach and d >= -LOOK_BEHIND
		var in_sight := false
		if in_reach:
			var t0 := Time.get_ticks_usec() if stats else 0
			in_sight = see_all or sees(ai, c)
			if stats: sight_usec += Time.get_ticks_usec() - t0
			sight_checks += 1
		if not in_sight:
			if in_reach: sight_hidden += 1
			if see_all: known.erase(c)
			else: _recall(ai, c, fme, reach, in_reach)
			continue
		var vo := w.vo; var ho := w.half; var lat := w.lat; var vlat := w.vlat
		var seen: Vector2 = _lat_seen.get(c, Vector2(-10.0, 0.0))
		if int(seen.x) == _ticks - 1 and absf(lat - seen.y) < LAT_JUMP: vlat = (lat - seen.y) * CarModel.TICK / CarModel.POS_SCALE
		_lat_seen[c] = Vector2(_ticks, lat)
		var sa: Vector3 = _acc_seen.get(c, Vector3(-10.0, vo, 0.0))
		var acc := sa.z
		if int(sa.x) == _ticks - 1: acc = lerpf(sa.z, (vo - sa.y) * CarModel.TICK, PRED_FILTER)
		_acc_seen[c] = Vector3(_ticks, vo, acc)
		# its lateral speed against the racing line's own sweep there (the prediction: it keeps its place beside the line)
		var fo := ai.node_f(c)
		var l0 := _line_at(ai, fo)
		var slope := (_line_at(ai, fo + 0.5) - l0) / maxf(0.5 * ai.slen[road.node(int(floorf(fo)))], 0.1)
		var df := fa - fme
		if road.closed: df = wrapf(df, -road.count * 0.5, road.count * 0.5)
		var o := {car = c, f = fo, df = df, d = d, lat = lat, v = vo, vlat = vlat, vrel = vlat - slope * vo, line0 = l0, acc = acc, hw = ho.x, hl = ho.y,
			gap = absf(d) - _hl - ho.y, kind = kinds.get(c, Kind.RACER),
			seen = _ticks, fa = fa, v0 = vo, pace = vo / maxf(ai.target_at(fo), 1.0), fade = absf(vlat - slope * vo) / (PRED_LAT_T * CarModel.TICK)}
		if o.kind == Kind.TRAFFIC:
			# traffic keeps its lane (its road lateral), not a place beside the racing line; its speed is held
			o.keep = true; o.vrel = vlat; o.acc = 0.0; o.fade = absf(vlat) / (PRED_LAT_T * CarModel.TICK)
		known[c] = o
		obs.append(o)
	_fme = fme

## A car's place and speed on the road as _see takes them, the same for every AI: kept with the car (CarModel.ai_view)
## and measured again when anything they come from has changed (every car moves once per tick, up to 7 AIs look at it).
class View extends RefCounted:
	var f := 0.0                       # TrackRoad.along_f
	var lat := 0.0                     # m right of the node line
	var vo := 0.0                      # its speed along the road ...
	var vlat := 0.0                    # ... and across it (+ = right)
	var half := Vector2.ZERO           # _half
	var _road: TrackRoad = null        # what they were measured from
	var _seg := 0
	var _pos := Vector2.ZERO
	var _vel := Vector2.ZERO
	var _heading := 0.0
	var _box := Vector3.ZERO

	static func of(c: CarModel, road: TrackRoad) -> View:
		var w: View = c.ai_view
		var p := CarCollision._pos(c); var vel := CarCollision._vel(c)
		if w == null: w = View.new(); c.ai_view = w
		elif w._road == road and w._seg == c.segment and w._pos == p and w._vel == vel and w._heading == c.heading \
				and w._box == c.crash.half: return w
		w._road = road; w._seg = c.segment; w._pos = p; w._vel = vel; w._heading = c.heading; w._box = c.crash.half
		var h := road.heading[road.node(c.segment)]
		w.f = road.along_f(c.segment, p); w.lat = road.lateral(c.segment, p)
		w.vo = vel.dot(Vector2(sin(h), cos(h))); w.vlat = vel.dot(Vector2(-cos(h), sin(h)))
		w.half = AiTactics._half(c, road)
		return w

## Line of sight: from the AI's eye (its car's eye height, PBS 0x36c) to the top of the other car's body, its middle or
## either side, clear of the road and of the hard walls beside it (TrackRoad.sight_clear). The same in every direction
## (mirrors); a car beside the AI has nothing between.
static func sees(ai: AiDriver, c: CarModel) -> bool:
	var pc := CarCollision._pos(c)                          # (CarModel.height: the car's own height, on the road's plane when it drives)
	var top := Vector3(pc.x, (c.crash_pos.y if c.crashed else c.height) + 2.0 * c.crash.half.y, pc.y)
	return _sees_at(ai, c.segment, top, Vector3(-cos(c.heading), 0.0, sin(c.heading)) * c.crash.half.x)

## The same test aimed at a place: the top of a car's body at `top` (near segment `seg`), its middle or either side.
static func _sees_at(ai: AiDriver, seg: int, top: Vector3, side: Vector3) -> bool:
	var r := ai.road; var me := ai.car
	var pm := CarCollision._pos(me)
	var eye := Vector3(pm.x, (me.crash_pos.y if me.crashed else me.height) + float(me.pbs.get("menu_36c", 0.9)), pm.y)
	return r.sight_clear(me.segment, eye, seg, top) or r.sight_clear(me.segment, eye, seg, top + side) \
		or r.sight_clear(me.segment, eye, seg, top - side)

## Would the AI see a car at a remembered entry's place now (the road at its fractional node `fa`, `lat` m right of the
## node line, the car's own body height above the road there, `c`'s size)?
static func _sees_place(ai: AiDriver, c: CarModel, fa: float, lat: float) -> bool:
	var r := ai.road
	var i := int(floorf(fa)); var u := fa - floorf(fa)
	var n0 := r.node(i); var n1 := r.node(i + 1)
	var p := r.pos[n0].lerp(r.pos[n1], u)
	var rt := Vector2(-cos(r.heading[n0]), sin(r.heading[n0])).lerp(Vector2(-cos(r.heading[n1]), sin(r.heading[n1])), u).normalized()
	var q := Vector2(p.x, p.z) + rt * lat
	var top := Vector3(q.x, r.height(n0, q) + 2.0 * c.crash.half.y, q.y)
	return _sees_at(ai, n0, top, Vector3(rt.x, 0.0, rt.y) * c.crash.half.x)

## A car out of sight (or out of reach): known where it would be by now: its entry of when it was last seen driven on a
## tick as the prediction drives a car (pred_speed along the road; beside the racing line, its lateral speed against
## the line fading within PRED_LAT_T). The AI's own memory of what it saw, nothing about what the car did. Forgotten
## (owner 2026-12-10) when the AI sees that place and the car is not there (the place in sight by the same test as a
## car, while the car itself is not), or when the place leaves the reach of the planning (ahead beyond `reach`, behind
## beyond LOOK_BEHIND): a remembered car that went on faster, or one the AI has left behind out of sight, drops out by
## itself; no timer. Seen again anywhere, the car is the seen one (_see) and this entry is replaced.
func _recall(ai: AiDriver, c: CarModel, fme: float, reach: float, counted: bool) -> void:
	if not known.has(c): return
	var o: Dictionary = known[c]
	var road := ai.road
	var v: float = o.v
	var keep: bool = o.get("keep", false)
	if v >= 0.0 and not keep: v = pred_speed(v, o.acc, 1.0 / CarModel.TICK, o.v0, o.pace, ai.target_at(o.f))
	var m := CarModel.POS_SCALE * v / CarModel.TICK
	var fa: float = _f_ahead(ai, o.fa, m) if m >= 0.0 else float(o.fa) + m / maxf(ai.slen[road.node(int(floorf(o.fa)))], 0.1)
	var u: float = float(o.lat) - float(o.line0) + CarModel.POS_SCALE * float(o.vrel) / CarModel.TICK
	var l0 := _line_at(ai, fa)
	var slope := (_line_at(ai, fa + 0.5) - l0) / maxf(0.5 * ai.slen[road.node(int(floorf(fa)))], 0.1)
	var df := fa - fme
	if road.closed: df = wrapf(df, -road.count * 0.5, road.count * 0.5)
	o.v = v; o.fa = fa; o.f = fa; o.df = df; o.d = _dist(ai, fme, fa); o.gap = absf(float(o.d)) - _hl - float(o.hl)
	if keep:
		o.lat = float(o.lat) + CarModel.POS_SCALE * float(o.vrel) / CarModel.TICK
		o.vrel = move_toward(o.vrel, 0.0, o.fade); o.line0 = l0; o.vlat = o.vrel
	else:
		o.vrel = move_toward(o.vrel, 0.0, o.fade); o.line0 = l0; o.lat = l0 + u; o.vlat = float(o.vrel) + slope * v
	if float(o.d) > reach or float(o.d) < -LOOK_BEHIND: known.erase(c); return
	var t0 := Time.get_ticks_usec() if stats else 0
	var gone := _sees_place(ai, c, fa, float(o.lat))
	if stats: sight_usec += Time.get_ticks_usec() - t0
	if gone: known.erase(c); sight_dropped += 1; return
	if counted: sight_recalled += 1
	if stats and absf(_dist(ai, road.along_f(c.segment, CarCollision._pos(c)), fa)) > 10.0: sight_off += 1
	obs.append(o)

## A predicted car's speed a time dt on: its speed plus its measured acceleration, between what the road asks of a car
## at its pace (`prof`: the AI's own target there; `pace`: that car's speed against it when seen, v0): it brakes for a
## corner, it does not out-accelerate the road.
static func pred_speed(v: float, acc: float, dt: float, v0: float, pace: float, prof: float) -> float:
	return clampf(v + acc * dt, minf(v0, minf(pace, 1.0) * prof), maxf(pace, 1.0) * prof)

var _fme := 0.0
var _p_now := 0.0                 # the running reference at the car (a wall never pushes the path away from it)

## Another car's lateral place t seconds from now, where the racing line (+ offset) is at `line`: it keeps its place
## beside the racing line (a car that races follows the line across the road; measured on AL2: with "keeps its road
## lateral" the paths beside a car lay 0.34 m inside it on average), and its lateral speed against the line fades
## out within PRED_LAT_T.
static func lat_pred(o: Dictionary, t: float, line: float) -> float:
	var tt := minf(t, PRED_LAT_T)
	var move := CarModel.POS_SCALE * float(o.vrel) * (tt - tt * tt / (2.0 * PRED_LAT_T))
	if o.get("keep", false): return float(o.lat) + move          # traffic: its road lateral (it keeps its lane)
	return float(o.lat) + line - float(o.line0) + move

## Where the real car is against its reference s m further on (design 14.17): the error e0 to it now and its slope ep
## (m across per m along) decay as the driver's steering law pulls the car back (AiDriver.look_at: with the feed-forward
## exact, e'' = -2 e / L^2 - 2 e' / L over the distance travelled, L the look-ahead): e(s) = exp(-s/L) (e0 cos(s/L) +
## (e0 + ep L) sin(s/L)). No constant of its own; measured against the cars' real errors (design 14.17) it predicts them
## as well as the best linear fit of the error and its rate. The reference itself is the path (+ merge) the driver
## steers to: the plan does not yield to the error, only what the tactics expect of the car does.
static func lag(e0: float, ep: float, s: float, l: float) -> float:
	if s <= 0.0: return e0
	var q := s / l
	if q > 12.0: return 0.0
	return exp(-q) * (e0 * cos(q) + (e0 + ep * l) * sin(q))

## The room from p (a traffic car's lateral) to the AI, the AI's place taken as the range between its two views (design
## 14.17): a and b, where it is on its reference and where the real car is expected (lag). Outside the range: the
## nearer view, so the tracking error can only take room away, never add it. Inside (the views pass on different sides
## of p): 0, no side of the car is sure. Used against traffic (hard) cars only: against racers it cost the passing
## (14.17: +4.6 % race time in the overtake test), so racers among themselves keep the reference's view alone (owner
## 2026-12-14: racer vs racer unchanged).
static func _room(p: float, a: float, b: float) -> float:
	return maxf(maxf(minf(a, b) - p, p - maxf(a, b)), 0.0)

## A place in the planner's frame: [fractional node by TrackRoad.along_f (normals interpolated between the node headings),
## lateral along that interpolated normal from the interpolated node line] (the frame of the paths and the reference).
static func _pf(road: TrackRoad, seg: int, p: Vector2) -> Vector2:
	var fs := road.along_f(seg, p)
	var i := int(floorf(fs)); var u := fs - floorf(fs)
	var a := road.pos[road.node(i)]; var b := road.pos[road.node(i + 1)]
	var h0 := road.heading[road.node(i)]; var h1 := road.heading[road.node(i + 1)]
	var nrm := Vector2(-cos(h0), sin(h0)).lerp(Vector2(-cos(h1), sin(h1)), u).normalized()
	return Vector2(fs, (p - Vector2(lerpf(a.x, b.x, u), lerpf(a.z, b.z, u))).dot(nrm))

## Metres of the node line from node i to i + 1 (as _frame's g_seg).
static func _seg_len(road: TrackRoad, i: int) -> float:
	var a := road.pos[road.node(i)]; var b := road.pos[road.node(i + 1)]
	return maxf(Vector2(a.x, a.z).distance_to(Vector2(b.x, b.z)), 0.1)

## The follow speed (docs: every tick, and in the model): the closing speed that can still be braked away within the
## bumper gap less FOLLOW_GAP after FOLLOW_REACT with braking `a`, on top of the leader's speed `vo`; the leader's own
## braking `dl` counted. Not below the leader's own speed unless closer than FOLLOW_GAP.
static func follow_speed(vo: float, gap: float, a: float, dl := 0.0) -> float:
	var room := maxf(gap - FOLLOW_GAP, 0.0)
	var ar := maxf(a - dl, 0.5); var tr := FOLLOW_REACT
	return vo + sqrt(ar * (tr * tr * (dl + ar) + 2.0 * room / CarModel.POS_SCALE)) - tr * (dl + ar) \
		- FOLLOW_IN * maxf(FOLLOW_GAP - gap, 0.0)          # closer than FOLLOW_GAP: below the leader's speed, back out

## Reaching a car from behind, every tick on the real places and in the model: the speed with `c` m between the sides
## where the AI's front meets the car's rear (both taken at the car's rear). Touching or inside: the follow speed
## (follow_speed's arguments). From CLEAR_SIDE clear on: no limit. Between them the closer to touching, the more of the
## follow speed, up from the speed `free` the AI would have otherwise (no on / off on a clearance that is a prediction).
static func reach_speed(c: float, vo: float, gap: float, a: float, dl: float, free: float) -> float:
	if c >= CLEAR_SIDE: return INF
	var fs := follow_speed(vo, gap, a, dl)
	return lerpf(fs, maxf(fs, free), c / CLEAR_SIDE) if c > 0.0 else fs

## Every tick, on the real places: the car in the AI's way on the reference it steers to (ahead of it: its rear ahead
## of the AI's front; the sides overlapping where the two meet) caps the speed at the follow speed. Nothing else slows
## the AI: beside a car (bumpers overlapping) it holds, whoever is ahead (owner 2026-12-09: no lift, no brake, no
## giving way for a car that moves over). Returns the car in the way.
func _live(ai: AiDriver, v: float) -> CarModel:
	var a := maxf(FOLLOW_BRAKE * ai.brake_eff(maxf(v, 1.0)), 1.0)
	var step := CarModel.POS_SCALE * maxf(v, 0.0) / CarModel.TICK      # the others have moved this tick, the AI not yet
	var way: CarModel = null
	var ref0 := NAN; var free := 0.0                         # the reference at the car and its target there (once, when needed)
	# against a traffic (hard) car, where the car will be (design 14.17, one statement with the model run's): the view
	# below, and the real car's: on its reference plus its error to it now decaying as the driver pulls it back (lag)
	# over the way to the meeting. The room is the lesser of the two (_room). Racers: the view below alone (_room's note)
	var look := 0.0; var e0 := 0.0; var ep := 0.0
	if not kinds.is_empty():
		look = AiDriver.look_at(v)
		var rf0 := ai.ref_lateral_at(_car_fs)
		e0 = _car_lat - rf0
		ep = _car_slope - (ai.ref_lateral_at(_car_fs + 0.5) - rf0) / (0.5 * _seg_len(ai.road, int(floorf(_car_fs))))
	for o: Dictionary in obs:
		var rel: float = o.d - step
		var l: float = _hl + o.hl
		var hard := int(o.kind) == Kind.TRAFFIC
		# a hard car that comes at the AI is never followed (design 14.4 R2): braking does not open that gap. It is the
		# path's business; a hit no path avoids brakes through the taken candidate (_hit_stop)
		if hard and float(o.v) < -Traffic.STAND_V: continue        # (a standing car's speed may jitter around 0: not oncoming)
		if rel >= l:
			var gap := rel - l
			var tm := minf(gap / (CarModel.POS_SCALE * maxf(v - o.v, 1.0)), HORIZON_T)
			var fq := _f_ahead(ai, _f, maxf(gap + CarModel.POS_SCALE * maxf(o.v, 0.0) * tm, 0.0))
			# the AI's place there: where it is now plus the move its reference makes until then
			# (the two corners that meet: the AI's front and the car's rear, both at the car's rear then, each car along
			# its own way: the AI's front where its reference is there, the car's rear beside the line there)
			var fr := _f_ahead(ai, fq, _hl)
			var way_m := gap + CarModel.POS_SCALE * maxf(o.v, 0.0) * tm
			if is_nan(ref0): ref0 = ai.ref_lateral_at(_f); free = ai.target_at(_f)
			var mine := _my_lat + ai.ref_lateral_at(fr) - ref0
			if hard:
				# (14.4 R6) on its reference there, plus what it is off it now less what the driver's merge takes back on
				# the way (the length of a merge of that size, AiDriver._capture's formula); not "as far off as now, for good"
				var off := _my_lat - ref0
				var ml := clampf(maxf(v, AiDriver.REJOIN_V_MIN) * sqrt(AiDriver.REJOIN_K * absf(off) / AiDriver.REJOIN_ACCEL),
					AiDriver.REJOIN_LEN_MIN, AiDriver.REJOIN_LEN_MAX)
				mine = ai.ref_lateral_at(fr) + off * maxf(1.0 - way_m / ml, 0.0)
			# (14.17) a hard car: also the real car's view, its reference there plus its error decaying on the way (lag)
			var mine_c := ai.ref_lateral_at(fr) + lag(e0, ep, step + way_m, look) if hard else mine
			var his := lat_pred(o, tm, _line_at(ai, fr))
			var dlp := clampf(-o.acc, 0.0, a - 1.0)
			if hard:
				# (14.14) where the traffic car's own plan has it then, and the braking it has decided on until then
				var tp: Variant = _traffic_at(o, tm)
				if tp != null:
					his = float(o.lat) + (tp as Vector3).y
					dlp = clampf((float(o.v) - (tp as Vector3).z) / maxf(tm, STEP_T), 0.0, a - 1.0)
			var c: float = (_room(his, mine, mine_c) if hard else absf(his - mine)) - _hw - float(o.hw)
			if c >= CLEAR_SIDE and not dbg_live: continue        # (reach_speed, or passed flat out: no limit)
			if dbg_live: print("      live: gap %.2f tm %.2f, at node %.1f: car there %+.2f (now %+.2f, vrel %+.2f), mine %+.2f / car %+.2f (now %+.2f, reference %+.2f -> %+.2f), c %+.2f, run %s" % [gap, tm, fr, his, o.lat, o.vrel, mine, mine_c, _my_lat, ai.ref_lateral_at(_f), ai.ref_lateral_at(fr), c, cand_run])
			var fs := reach_speed(c, o.v, gap, a, clampf(-o.acc, 0.0, a - 1.0), free)
			# a hard car is passed flat out wherever the plan has a line past it (owner 2026-12-13: a gap is stabbed through
			# at full speed, a crash there is the accepted risk); the follow speed only behind a car the taken candidate's
			# own run stays behind (14.4 R7), and there where the reference lies in it; past the finish line (no plans) every
			# car the reference lies in
			if hard: fs = follow_speed(o.v, gap, a, dlp) if c < 0.0 and (_held_hard.has(o.car) or ai.fin_side != 0) else INF
			if fs < follow_cap:
				follow_cap = fs
				var dec := 0.0
				if v > o.v and v >= fs - 0.5:
					dec = minf(CarModel.POS_SCALE * (v - o.v) * (v - o.v) / (2.0 * maxf(gap - FOLLOW_GAP, 0.5)), 12.0)
				if fs < cap: cap = fs; cap_dec = dec; why = "follow %.1f m" % gap; way = o.car
				if fs < v + HELD_DV: _held_car = o.car; _held_tick = _ticks
		elif int(o.kind) == Kind.TRAFFIC and rel > 0.0 and absf(float(o.lat) - _my_lat) < _hw + float(o.hw):
			# a hard car the AI's nose already touches (it pushes a wreck): the follow speed at that (negative) gap
			var fs2 := follow_speed(o.v, rel - l, a)
			if fs2 < follow_cap: follow_cap = fs2
			if fs2 < cap: cap = fs2; cap_dec = 0.0; why = "touch %.1f m" % (rel - l); way = o.car
	in_way = way
	return way

# --- the decision ---

func _decide(ai: AiDriver) -> void:
	_frame(ai)
	_predict(ai)
	var active := plan != Plan.NONE and p_d.size() > 1
	# where the path starts: the running path at the car, else what the driver steers to alone (line or lazy side)
	var p0: float; var m0: float
	if active:
		p0 = _path_lat(_f); m0 = (_path_lat(_f + 0.5) - p0) / maxf(0.5 * g_seg[0], 0.1)
	else:
		p0 = ai._ref_base(_f); m0 = (ai._ref_base(_f + 0.5) - p0) / maxf(0.5 * g_seg[0], 0.1)
	_need(ai, active, p0)
	# a path's first point is the frame's first node, behind the car: the running path (or the driver's reference)
	# THERE, not at the car (the same lateral a part of a node further back shifted every new path along the road:
	# where the reference sweeps across, it jumped by slope x that part at every decision, up to 0.45 m)
	_p_now = p0
	var fi := float(p_i0_new)
	if active:
		p0 = _path_lat(fi); m0 = (_path_lat(fi + 0.5) - p0) / maxf(0.5 * g_seg[0], 0.1)
	else:
		p0 = ai._ref_base(fi); m0 = (ai._ref_base(fi + 0.5) - p0) / maxf(0.5 * g_seg[0], 0.1)
	var gen := _gen(ai, p0, m0, active)
	var list: Array = gen.list
	var walls: Array = gen.walls
	var hard_near: bool = gen.hard_near
	# choose: the running one unless another is better by SWITCH_GAIN; never an impossible one (impossible: only the
	# driver's own line through a wall or a forced bound; a path that meets a hard car is an outcome of its run, _roll)
	var cont: Dictionary = {}
	for c: Dictionary in list:
		if c.bad: continue
		if _same(c) and (cont.is_empty() or float(c.score) > float(cont.score)): cont = c
	var best: Dictionary = {}
	for c: Dictionary in list:
		if c.bad: continue
		if best.is_empty() or float(c.score) > float(best.score): best = c
	var take := cont
	if best.is_empty():
		take = list[0]                                        # nothing possible (cannot happen: base is never bad)
	elif cont.is_empty() or float(best.score) > float(cont.score) + SWITCH_GAIN:
		take = best
	if force != "":
		for c: Dictionary in list:
			if not c.bad and (str(c.id) == force or (force == "base" and str(c.id) == "solo")): take = c; break
	var other := -INF
	for c: Dictionary in list:
		if not c.bad and not is_same(c, cont): other = maxf(other, float(c.score))
	cand_margin = other - float(cont.score) if not cont.is_empty() and other > -INF else 0.0
	if stats:
		inv_dec += 1
		var ti := float(take.get("inv", 0.0))
		if ti > 0.0: inv_run += 1; inv_max = maxf(inv_max, ti)
		var tp := float(take.get("paid", 0.0))
		if tp > 0.0: inv_paid += 1; inv_paid_max = maxf(inv_paid_max, tp)
		var to := float(take.get("off", 0.0))
		if to > 0.1: inv_off += 1; inv_off_max = maxf(inv_off_max, to)
		for c: Dictionary in list:
			if float(c.get("inv", 0.0)) > 0.0: inv_any += 1; break
	if whynot: _wn_decide(ai, list, take, walls, p0, m0, active)   # diagnosis only (read only; before _adopt moves the reference)
	cands = list; cand_run = str(take.id); cand_best = str(best.get("id", "")); cand_serial += 1
	_hit_stop = bool(take.get("hit", false))
	_held_hard = take.get("held", [])
	# The base is handed back to the driver (_let_go) only when no wall shapes it; for hard cars also not while one is
	# beside the AI or still ahead of it in reach (design 14.13, owner 2026-12-13; between racers as before): the merge
	# back to the line would swing the reference towards a car the next decision goes round again
	_adopt(ai, take, active, not walls.is_empty() or hard_near)
	_publish(ai, take)

## The candidates of a decision (after _frame and _predict) from the cars in `obs`: {list, walls, hard_near}. Sets
## _forced and the cars' encounter fields (enc, ka, kb, xa, xb, dmin, dmax).
func _gen(ai: AiDriver, p0: float, m0: float, active: bool) -> Dictionary:
	# the cars: alongside (walls or nothing, by the right of way) and ahead within the free schedule's reach (a side each)
	var walls: Array = []; var ahead: Array = []
	var hard_near := false                                   # a hard car beside the AI or ahead of it within the free run's reach
	for o: Dictionary in obs:
		var l: float = _hl + o.hl
		var px: PackedFloat32Array = o.px; var pd: PackedFloat32Array = o.pd
		var rel0 := px[0] - g_xm
		o.enc = false
		if rel0 <= -l: continue                              # behind: not the AI's business in this stage
		if int(o.kind) == Kind.TRAFFIC and rel0 < l: hard_near = true
		if rel0 < l:
			var kb := STEPS
			for k in range(1, STEPS + 1):
				if absf(px[k] - _xf[k]) >= l: kb = k; break
			var s := 1.0 if _my_lat >= o.lat else -1.0
			var lim := _extreme(pd, 0, kb, s)
			walls.append({o = o, s = s, xa = g_xm, xb = (g_cs[g_n - 1] if kb == STEPS else maxf(_xf[kb], px[kb] + l)), lim = lim})
			continue
		var ka := -1
		for k in range(0, STEPS + 1):
			if px[k] - _xf[k] < l + FOLLOW_GAP: ka = k; break
		if ka < 0: continue
		var kb2 := STEPS
		for k in range(ka + 1, STEPS + 1):
			if _xf[k] - px[k] > l: kb2 = k; break
		o.enc = true; o.ka = ka; o.kb = kb2
		if int(o.kind) == Kind.TRAFFIC: hard_near = true
		# From where the path must be beside the car: where the AI is at the first step with its nose within FOLLOW_GAP
		# of the car's rear. That step is late by up to STEP_T of closing. Closing by FOLLOW_GAP per step or less, the nose
		# is still behind the rear there: nothing to do. Closing faster (above FOLLOW_GAP / (POS_SCALE x STEP_T) = 4 m/s:
		# a clearly slower car) it can be past it, 12 m at 48 m/s: the path was beside a much slower car only after its
		# rear. Then the place between the two steps where the nose is FOLLOW_GAP behind the rear.
		o.xa = _xf[ka]
		if ka > 0:
			var g0 := px[ka - 1] - _xf[ka - 1] - l - FOLLOW_GAP
			var g1 := px[ka] - _xf[ka] - l - FOLLOW_GAP
			if g0 - g1 > FOLLOW_GAP: o.xa = lerpf(_xf[ka - 1], _xf[ka], g0 / (g0 - g1))
		o.xb = g_cs[g_n - 1] if kb2 == STEPS else maxf(_xf[kb2], px[kb2] + l)
		o.dmin = _extreme(pd, ka, kb2, -1.0); o.dmax = _extreme(pd, ka, kb2, 1.0)
		ahead.append(o)
	# Hard cars (design 14.4 R4, R5): a side without room is no candidate. A hard car with room on one side only (the
	# path's centre touching it would be outside the tarmac range on the other) puts its bound on every candidate and
	# takes none of the MAX_SIDES; sides are chosen only where both exist. Their bounds hold early (_cand).
	_forced.clear()
	if not kinds.is_empty():
		var rest: Array = []
		for o: Dictionary in ahead:
			if int(o.kind) != Kind.TRAFFIC: rest.append(o); continue
			var room_r := INF; var room_l := INF
			for k in range(_k_of(o.xa), _k_of(o.xb) + 1):
				room_r = minf(room_r, g_hi[k] - (float(o.dmax) + _hw + float(o.hw)))
				room_l = minf(room_l, float(o.dmin) - _hw - float(o.hw) - g_lo[k])
			if room_r >= 0.0 and room_l >= 0.0: rest.append(o)
			else: _forced.append({o = o, s = 1.0 if room_r >= room_l else -1.0})
		ahead = rest
	ahead.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return int(x.ka) < int(y.ka))
	if ahead.size() > MAX_SIDES: ahead.resize(MAX_SIDES)
	ahead.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return float(x.dmin + x.dmax) < float(y.dmin + y.dmax))
	# candidates
	var list: Array = []
	if not active:
		var solo := _cand_solo(ai, walls)
		list.append(solo)
	if active or not walls.is_empty() or bool(list[0].bad) or not _forced.is_empty():
		list.append(_cand(ai, "base", {}, [], walls, p0, m0))
	for g in ahead.size() + 1:
		var sides := {}; var cons: Array = []; var id := ""
		for j in ahead.size():
			var o: Dictionary = ahead[j]
			var s := 1.0 if j < g else -1.0                    # the cars left of the gap: the AI right of them
			sides[o.car] = s; cons.append({o = o, s = s})
			id += "R" if s > 0.0 else "L"
		if ahead.is_empty(): break
		list.append(_cand(ai, id, sides, cons, walls, p0, m0))
	return {list = list, walls = walls, hard_near = hard_near}

## The plan the other AIs read (docs/AI_RACECRAFT_DESIGN.md 4.1 step 2, 5): candidate c's model steps (_roll: place,
## lateral, speed) as fractional nodes, stamped with the car's tick counter.
func _publish(ai: AiDriver, c: Dictionary) -> void:
	var xs: PackedFloat32Array = c.get("xs", PackedFloat32Array())
	if xs.size() != STEPS + 1: pub_tick = -1; return
	pub_f.resize(STEPS + 1)
	for k in STEPS + 1:
		var x := xs[k]
		var kk := _k_of(x)
		pub_f[k] = float(p_i0_new + kk) + (x - g_cs[kk]) / g_seg[kk]
	pub_d = c.ds; pub_v = c.vs
	pub_tick = ai.car.timer_ticks

# --- the diagnosis (verify/full_field.gd --whynot): why no clean line was left. Read only: it runs after the choice and
# before _adopt, on copies (the candidates re-rolled, the cars' dictionaries duplicated), and restores obs and _forced;
# Traffic.plan is not asked for a car it was not asked for already. Without --whynot none of it runs. ---
const WN_KEEP := 240               # ticks of decision records kept (wn_log)
var wn_log: Array = []             # per decision with traffic in obs: {t, v, lat, off, cands, clean, pass, nr, keep, tr, room, near, walls}

## Full braking from now (g_brk, the model's) against car o's prediction: the least gap (m) between the AI's front and
## its rear over the horizon (< 0: even a full stop does not stay short of it).
func _wn_gap(o: Dictionary) -> float:
	var px: PackedFloat32Array = o.px
	var l: float = _hl + float(o.hl)
	var x := g_xm; var v := g_v; var g := INF
	for k in STEPS + 1:
		if k > 0:
			v = maxf(v - g_brk * STEP_T, 0.0)
			x += CarModel.POS_SCALE * v * STEP_T
		g = minf(g, px[k] - x - l)
	return g

## A candidate's outcome against the traffic its run meets: [] contact-free, else [code, car]: "bad" (impossible: through
## a wall or a forced bound), "hit" (its path lies in a car coming at the AI), "late" (it comes up behind a car it cannot
## stop short of with full braking from now, `gaps`), "tie" (beside a car, its path moves into it); the first by step.
func _wn_fail(c: Dictionary, gaps: Dictionary) -> Array:
	if bool(c.bad): return ["bad", null]
	var out: Array = []; var bst := 1 << 20
	var ev: Dictionary = c.get("wn_t", {})
	for car: CarModel in ev:
		var e: Array = ev[car]
		var r := str(e[0])
		if r == "clear" or (r == "follow" and float(gaps.get(car, 0.0)) >= 0.0): continue
		if int(e[1]) < bst: bst = int(e[1]); out = ["late" if r == "follow" else r, car]
	return out

func _wn_serial(car: CarModel) -> int:
	var tc: TrafficCar = tcars.get(car)
	return tc.serial if tc != null else -1

## Clean (contact-free) candidates of a list, and of them the ones that follow no traffic car (a pass or no meeting).
func _wn_count(list: Array, gaps: Dictionary) -> Vector2i:
	var n := Vector2i.ZERO
	for c: Dictionary in list:
		if not _wn_fail(c, gaps).is_empty(): continue
		n.x += 1
		var fol := false
		for car: CarModel in c.get("wn_t", {}):
			if str(c.wn_t[car][0]) == "follow": fol = true
		if not fol: n.y += 1
	return n

## A traffic car predicted as before 14.14 (keeps its lane and its speed), on a copy of its entry: the counterfactual
## "without the manoeuvre its plan holds".
func _wn_keep(o: Dictionary) -> Dictionary:
	var q := o.duplicate()
	var px := PackedFloat32Array(); var pd := PackedFloat32Array(); var pv := PackedFloat32Array()
	px.resize(STEPS + 1); pd.resize(STEPS + 1); pv.resize(STEPS + 1)
	var x := _x_of(float(q.df)); var v: float = q.v
	px[0] = x; pd[0] = q.lat; pv[0] = v
	for k in range(1, STEPS + 1):
		x += CarModel.POS_SCALE * v * STEP_T
		px[k] = x; pv[k] = v
		var kk := _k_of(x)
		pd[k] = clampf(lat_pred(q, k * STEP_T, g_line[kk]), g_lo[kk] - 1.0, g_hi[kk] + 1.0)
	q.px = px; q.pd = pd; q.pv = pv
	return q

func _wn_decide(ai: AiDriver, list: Array, take: Dictionary, walls: Array, p0: float, m0: float, active: bool) -> void:
	var tr_obs: Array = []
	for o: Dictionary in obs:
		if int(o.kind) == Kind.TRAFFIC: tr_obs.append(o)
	if tr_obs.is_empty(): return
	var obs0 := obs; var forced0 := _forced
	var gaps := {}
	for o: Dictionary in tr_obs: gaps[o.car] = _wn_gap(o)
	var walls_t: Array = []; var walls_r: Array = []
	for w: Dictionary in walls:
		if int((w.o as Dictionary).kind) == Kind.TRAFFIC: walls_t.append(w)
		else: walls_r.append("%s%+d" % [((w.o as Dictionary).car as CarModel).car_name, int(w.s)])
	var rec := {t = wn_now, v = g_v, lat = _my_lat, off = _my_lat - ai.ref_lateral_at(_f), walls = walls_r}
	var cs: Array = []; var blockers: Array = []
	var cnt := _wn_count(list, gaps)
	for c: Dictionary in list:
		var f := _wn_fail(c, gaps)
		var ev := {}
		for car: CarModel in c.get("wn_t", {}):
			var e: Array = c.wn_t[car]
			ev[_wn_serial(car)] = [str(e[0]), float(e[3]), float(e[2]), int(e[1])]
		var rr: Array = []
		for car: CarModel in c.get("wn_r", {}): rr.append("%s:%s" % [car.car_name, str(c.wn_r[car])])
		var sr: Array = []
		for car: CarModel in (c.sides as Dictionary):
			if not kinds.has(car): sr.append("%s%+d" % [car.car_name, int(c.sides[car])])
		var e2 := {id = str(c.id), taken = is_same(c, take), f = "" if f.is_empty() else str(f[0]), b = -1, ev = ev, r = rr, sr = sr, nr = -1, nt = -1, note = str(c.note)}
		if not f.is_empty():
			if f[1] != null:
				e2.b = _wn_serial(f[1])
				if not blockers.has(f[1]): blockers.append(f[1])
			# the same candidate without the racers: its path rebuilt with the traffic's sides and walls only, rolled
			# among the traffic only
			var objs_t: Array = tr_obs
			obs = objs_t
			var c2: Dictionary
			if str(c.id) == "solo":
				c2 = _cand_solo(ai, walls_t)
			else:
				var sides_t := {}; var cons_t: Array = []
				for o: Dictionary in tr_obs:
					if (c.sides as Dictionary).has(o.car):
						sides_t[o.car] = c.sides[o.car]; cons_t.append({o = o, s = float(c.sides[o.car])})
				c2 = _cand(ai, str(c.id), sides_t, cons_t, walls_t, p0, m0)
			e2.nr = 1 if _wn_fail(c2, gaps).is_empty() else 0
			# the same path rolled without the car it fails on
			if f[1] != null:
				var objs_n: Array = []
				for o: Dictionary in obs0:
					if o.car != f[1]: objs_n.append(o)
				obs = objs_n
				var c3 := c.duplicate()
				c3.erase("wn_t")
				_roll(c3)
				e2.nt = 1 if _wn_fail(c3, gaps).is_empty() else 0
			obs = obs0
		cs.append(e2)
	rec.cands = cs; rec.clean = cnt.x; rec.pass = cnt.y
	rec.nr = -1; rec.keep = {}
	if cnt.x == 0:
		# the whole decision again: without the racers (their walls, sides and places gone) ...
		var objs: Array = []
		for o: Dictionary in tr_obs: objs.append(o.duplicate())
		obs = objs
		var g1 := _gen(ai, p0, m0, active)
		var n1 := _wn_count(g1.list, gaps)
		rec.nr = n1.x
		# ... and with each blocking traffic car predicted as keeping its lane and speed (its plan's manoeuvre gone)
		for bc: CarModel in blockers.slice(0, 2):
			var objs2: Array = []; var gaps2 := gaps.duplicate()
			for o: Dictionary in obs0:
				if o.car == bc:
					var q := _wn_keep(o); objs2.append(q); gaps2[bc] = _wn_gap(q)
				else: objs2.append(o.duplicate())
			obs = objs2
			var g2 := _gen(ai, p0, m0, active)
			rec.keep[_wn_serial(bc)] = _wn_count(g2.list, gaps2).x
		obs = obs0; _forced = forced0
	# the traffic in sight: [dir, speed, lateral, m ahead, braking gap]; the room beside it where the runs meet it
	var trs := {}; var room := {}
	for o: Dictionary in tr_obs:
		var tc: TrafficCar = tcars.get(o.car)
		var sn := _wn_serial(o.car)
		trs[sn] = [tc.dir if tc != null else 0, float(o.v), float(o.lat), float(o.d), float(gaps[o.car])]
		for c: Dictionary in list:
			var e = c.get("wn_t", {}).get(o.car)
			if e == null: continue
			var st := int(e[1])
			var px: PackedFloat32Array = o.px; var pd: PackedFloat32Array = o.pd
			var k := _k_of(px[st - 1])
			room[sn] = [pd[st - 1] - _hw - float(o.hw) - g_lo[k], g_hi[k] - (pd[st - 1] + _hw + float(o.hw))]
			break
	rec.tr = trs; rec.room = room
	var near: Array = []
	for o: Dictionary in obs:
		if int(o.kind) != Kind.TRAFFIC and absf(float(o.d)) < 30.0:
			near.append("%s %+.0f %+.1f %.0f" % [(o.car as CarModel).car_name, float(o.d), float(o.lat) - _my_lat, float(o.v)])
	rec.near = near
	wn_log.append(rec)
	while not wn_log.is_empty() and int(wn_log[0].t) < wn_now - WN_KEEP: wn_log.pop_front()

## The largest (s > 0) or smallest lateral of a predicted car over steps ka ... kb.
static func _extreme(pd: PackedFloat32Array, ka: int, kb: int, s: float) -> float:
	var x := pd[ka]
	for k in range(ka + 1, kb + 1): x = maxf(x, pd[k]) if s > 0.0 else minf(x, pd[k])
	return x

## Is candidate c the running one? Base against base; a gap candidate when it takes the same side of every car the
## running one has a side of and that is still ahead.
func _same(c: Dictionary) -> bool:
	var sides: Dictionary = c.sides
	if str(c.id) == "solo": return plan == Plan.NONE
	if plan == Plan.NONE: return false
	var shared := 0
	for car: CarModel in sides:
		if run_sides.has(car):
			if run_sides[car] != sides[car]: return false
			shared += 1
	if sides.is_empty(): return _run_gone()
	return shared > 0

## None of the running candidate's cars is still ahead in reach (they are passed, or gone): it is the base now.
func _run_gone() -> bool:
	for o: Dictionary in obs:
		if o.get("enc", false) and run_sides.has(o.car): return false
	return true

## Takes candidate c: the path, the plan's kind for the driver and the display, the hand-over at the start and end.
func _adopt(ai: AiDriver, c: Dictionary, active: bool, walled: bool) -> void:
	var id := str(c.id)
	if id == "solo": return                                  # the driver alone, as before
	var sides: Dictionary = c.sides
	if active and sides.is_empty() and not walled:
		_let_go(ai)                                           # nothing shapes the path any more: back to the driver
		return
	var was_sides := run_sides
	run_sides = sides.duplicate()
	p_i0 = int(c.i0); p_d = c.d; p_k = c.k
	var kind := Plan.PASS if not sides.is_empty() else Plan.SIDE
	if not active or kind != plan or was_sides != run_sides:
		moves += 1
		if kind == Plan.PASS and was_sides != run_sides: passes += 1
	if not active: ai.lz_on = false                           # the lazy line gives way; the path starts where it was
	plan = kind
	plan_car = null
	for car: CarModel in sides: plan_car = car
	plan_t = _path_lat(_f)

## The driver passed the finish line (AiDriver._finish_side): the plan ends without a merge of its own (the driver
## merges to its finish side from the reference it had), nothing decided from here on.
func finish() -> void:
	plan = Plan.NONE; plan_t = 0.0; plan_car = null; pub_tick = -1
	_drop()

## Ends the path: the driver's own reference again (the lazy line keeps the side where the stretch allows it, else
## the rejoin merges to the line), exactly as the old racecraft ended a plan.
func _let_go(ai: AiDriver) -> void:
	var old := ai.base_shift(_f)
	var was := ai._ref_base(_f) if plan != Plan.NONE else NAN      # the path's lateral at the car
	plan = Plan.NONE; plan_t = 0.0; plan_car = null
	if not is_nan(was): ai.lazy_resume(_f, was)           # the lazy line keeps that side where the stretch allows it
	var nw := ai.base_shift(_f)
	ai.rc_jump(_f, old.x - nw.x, old.y - nw.y, MOVE_ACCEL, true)
	moves += 1
	_drop()

# --- the frame ---

func _frame(ai: AiDriver) -> void:
	var r := ai.road; var car := ai.car
	var v := maxf(car.v_long, 0.0)
	g_v = v
	var i0 := int(floorf(_fme))
	p_i0_new = i0
	var reach := CarModel.POS_SCALE * maxf(v + 10.0, 30.0) * HORIZON_T
	var n := clampi(int(reach / 6.0) + 8, PATH_MIN, PATH_MAX)
	g_n = n
	# the nodes' own values from the tables (AiDriver.RoadTab, line_tab, targets): copies, a decision's own
	var tab := ai.road_tab()
	var j0 := i0 + AiDriver.TAB_PAD; var j1 := j0 + n
	g_seg = tab.seg.slice(j0, j1); g_kr = tab.kr.slice(j0, j1)
	g_lo = tab.lo.slice(j0, j1); g_hi = tab.hi.slice(j0, j1)
	g_pos = tab.pos.slice(j0, j1); g_right = tab.right.slice(j0, j1)
	g_line = ai.line_tab().slice(j0, j1)
	g_prof = ai.targets(i0, n)
	for a: PackedFloat32Array in [g_cs, g_rj, _lo, _hi, _tg, _vc]: a.resize(n)
	var seg64 := tab.seg64
	var cs := 0.0
	for k in n: g_cs[k] = cs; cs += seg64[j0 + k]
	if ai.rj_len > 0.0:
		for k in n: g_rj[k] = ai._rejoin_at(float(i0 + k)).x
	else: g_rj.fill(0.0)
	# the others have moved this tick, the AI not yet (lockstep): its place after its own step, to compare like with like
	g_xm = (_fme - float(i0)) * g_seg[0] + CarModel.POS_SCALE * v / CarModel.TICK
	# the real car there (design 14.17): its lateral after its own step, and the driver's look-ahead its error decays with
	g_lat0 = _car_lat + _car_slope * CarModel.POS_SCALE * v / CarModel.TICK
	_look = AiDriver.look_at(v)
	g_acc = Vector2(ai.car.power_scale, ai.vtop_eff()); g_cal_acc = ai.cal.acc
	g_brk = maxf(ai.brake_eff(maxf(v, 1.0)), 2.0)
	g_vp = CarModel.POS_SCALE * maxf(v, AiDriver.REJOIN_V_MIN)
	# lateral budget of a move: MOVE_GRIP of the grip the line's curve leaves over the next 2 s, at least the rejoin's
	var km := 0.0
	for k in mini(n, int(2.0 * g_vp / 6.0) + 2): km = maxf(km, absf(ai.curv[r.node(i0 + k)]))
	g_a = maxf(MOVE_GRIP * (ai.lat_eff(v) - km * v * v), AiDriver.REJOIN_ACCEL)
	# the AI's free schedule: at full throttle under its own profile, no cars
	_xf.resize(STEPS + 1); _vf.resize(STEPS + 1); _vf[0] = v
	var x := g_xm; var vv := v
	_xf[0] = x
	var ki := 0
	for k in range(1, STEPS + 1):
		while ki < n - 2 and g_cs[ki + 1] <= x: ki += 1
		var vmax := g_prof[ki]
		vv = minf(vv + _accel(vv) * STEP_T, vmax) if vmax >= vv else maxf(vmax, vv - g_brk * STEP_T)
		x += CarModel.POS_SCALE * vv * STEP_T
		_xf[k] = x; _vf[k] = vv
	_bends_ok = false

var _bends_ok := false             # _bends ran for this decision's frame

## The rest of the frame, only for a decision that builds a path (_cand; the driver alone needs none of it): the speed
## of the free run and what a path may bend at every node.
func _bends(ai: AiDriver) -> void:
	_bends_ok = true
	var r := ai.road; var n := g_n; var i0 := p_i0_new; var v := g_v
	var grip := ai.road_tab().grip
	g_vfree.resize(n)
	var sk := 0
	for k2 in n:
		while sk < STEPS and _xf[sk + 1] <= g_cs[k2]: sk += 1
		g_vfree[k2] = _vf[sk] if sk < STEPS else minf(g_prof[k2], maxf(_vf[STEPS], g_prof[k2]))
	# what a path's bend is measured against (see _cand): the curvature the speed profile lets the car hold at the
	# speed of the free run there (AiDriver.v_for_curv's limit), the least bend a move always has (the driver's own
	# merge, REJOIN_ACCEL)
	g_kcap.resize(n); g_least.resize(n); g_lcv.resize(n)
	var vl := NAN; var ll := 0.0                               # ll = lat_eff(vl) / vl^2: the speed is often the last node's
	for k2 in n:
		var vk := maxf(g_vfree[k2], AiDriver.REJOIN_V_MIN)
		var nk := r.node(i0 + k2)
		if vk != vl: vl = vk; ll = ai.lat_eff(vk) / (vk * vk)
		g_kcap[k2] = ll + ai.strength * grip[nk] / vk
		var vpk := CarModel.POS_SCALE * vk
		g_least[k2] = AiDriver.REJOIN_ACCEL / (vpk * vpk)
		g_lcv[k2] = absf(ai.curv[nk])
	# the curvature the line leaves at node k: the least of the nodes the path's curvature there is averaged over
	g_left.resize(n)
	var wn := AiDriver.CURV_SMOOTH + 1
	var rest := PackedFloat64Array(); rest.resize(n)
	for k2 in n: rest[k2] = g_kcap[k2] - g_lcv[k2]
	for k2 in n:
		var lf := INF
		for j2 in range(maxi(k2 - wn, 0), mini(k2 + wn + 1, n)): lf = minf(lf, rest[j2])
		g_left[k2] = lf
	# ... and the most a path can bend there if the car brakes for it from now on: the same at the speed a full
	# braking reaches by that node. Only the tarmac's edge may ask for that (see _cand).
	g_hard.resize(n)
	for k2 in n:
		var vb := sqrt(maxf(v * v - 2.0 * PATH_BRAKE * g_brk * g_cs[k2] / CarModel.POS_SCALE, 0.0))
		vb = maxf(minf(vb, g_vfree[k2]), AiDriver.REJOIN_V_MIN)
		var nk := r.node(i0 + k2)
		if vb != vl: vl = vb; ll = ai.lat_eff(vb) / (vb * vb)
		g_hard[k2] = maxf(MOVE_GRIP * (ll + ai.strength * grip[nk] / vb - g_lcv[k2]), 2.0 * g_least[k2])

var p_i0_new := 0

## The car's full-throttle acceleration at speed v: the calibration's measured table (AiDriver.calibrate, cal.acc) x
## the car's power factor; nothing from the top speed on (rubber band included).
func _accel(v: float) -> float:
	if v >= g_acc.y: return 0.0
	return AiDriver._interp(g_cal_acc, v) * g_acc.x

## x (m from node i0) of a place `df` fractional nodes from the AI's.
func _x_of(df: float) -> float:
	var fr := _fme - float(p_i0_new) + df
	if fr <= 0.0: return fr * g_seg[0]
	var k := int(floorf(fr))
	if k >= g_n - 1: return g_cs[g_n - 1] + (fr - float(g_n - 1)) * g_seg[g_n - 1]
	return g_cs[k] + (fr - float(k)) * g_seg[k]

## Node index (0 ... g_n - 1) of x.
func _k_of(x: float) -> int:
	var k := clampi(int(x / 6.0), 0, g_n - 1)
	while k < g_n - 1 and g_cs[k + 1] <= x: k += 1
	while k > 0 and g_cs[k] > x: k -= 1
	return k

## The prediction of every seen car over the horizon (o.px, o.pd, o.pv per step): its speed now plus its measured
## acceleration, between what the road ahead asks of a car at its pace (the AI's own target there x the pace it shows
## now: it brakes for a corner, it does not out-accelerate the road) ; across the road its place beside the racing
## line (lat_pred). An oncoming or reversing car keeps its speed.
func _predict(ai: AiDriver) -> void:
	for o: Dictionary in obs:
		var px := PackedFloat32Array(); var pd := PackedFloat32Array(); var pv := PackedFloat32Array()
		px.resize(STEPS + 1); pd.resize(STEPS + 1); pv.resize(STEPS + 1)
		if not peers.is_empty() and int(o.seen) == _ticks and _from_plan(ai, o, px, pd, pv):
			o.px = px; o.pd = pd; o.pv = pv
			continue
		if int(o.kind) == Kind.TRAFFIC and int(o.seen) == _ticks and _from_traffic(o, px, pd, pv):
			o.px = px; o.pd = pd; o.pv = pv
			continue
		var x := _x_of(o.df)
		var v: float = o.v
		var pace := v / maxf(g_prof[_k_of(x)], 1.0)
		px[0] = x; pd[0] = o.lat; pv[0] = v
		var keep: bool = o.get("keep", false)
		for k in range(1, STEPS + 1):
			if v >= 0.0 and not keep:
				var p := g_prof[_k_of(x)]
				v = pred_speed(v, o.acc, STEP_T, o.v, pace, p)
			x += CarModel.POS_SCALE * v * STEP_T
			px[k] = x; pv[k] = v
			var kk := _k_of(x)
			pd[k] = clampf(lat_pred(o, k * STEP_T, g_line[kk]), g_lo[kk] - 1.0, g_hi[kk] + 1.0)
		o.px = px; o.pd = pd; o.pv = pv

## Another AI's prediction from its published plan (peers): its plan's places and speeds from the plan's age on, the
## places moved by the difference between where the plan has it now and where it is seen (along the road: kept; across:
## fading out within PRED_LAT_T). False (the usual prediction) without a valid plan younger than PUB_MAX_AGE ticks.
func _from_plan(ai: AiDriver, o: Dictionary, px: PackedFloat32Array, pd: PackedFloat32Array, pv: PackedFloat32Array) -> bool:
	var p: AiTactics = peers.get(o.car)
	if p == null or p.pub_tick < 0 or p.pub_f.size() != STEPS + 1: return false
	var age: int = (o.car as CarModel).timer_ticks - p.pub_tick
	if age < 0 or age > PUB_MAX_AGE: return false
	var cnt := float(ai.road.count)
	var x0 := 0.0; var d0 := 0.0
	var qv := p.pub_v; var qf := p.pub_f; var qd := p.pub_d; var closed := ai.road.closed
	for k in STEPS + 1:
		var u := (float(k) * STEP_T + float(age) / CarModel.TICK) / STEP_T
		var j := mini(int(floorf(u)), STEPS - 1); var w := u - float(j)
		var w1 := minf(w, 1.0)
		var v := lerpf(qv[j], qv[j + 1], w1)
		var f := lerpf(qf[j], qf[j + 1], w1)
		var d := lerpf(qd[j], qd[j + 1], w1)
		if w > 1.0:                                           # past the plan's end: on at its last speed
			v = qv[STEPS]
			f = qf[STEPS] + (w - 1.0) * (qf[STEPS] - qf[STEPS - 1])
		var df := f - _fme
		if closed: df = wrapf(df, -cnt * 0.5, cnt * 0.5)
		var x := _x_of(df)
		if k == 0:
			x0 = _x_of(float(o.df)) - x; d0 = float(o.lat) - d
		var kk := _k_of(x + x0)
		px[k] = x + x0; pv[k] = v
		pd[k] = clampf(d + d0 * maxf(1.0 - float(k) * STEP_T / PRED_LAT_T, 0.0), g_lo[kk] - 1.0, g_hi[kk] + 1.0)
	return true

## A traffic car's prediction from the plan it publishes (Traffic.plan, design 14.14): its own model rolled ahead with
## the braking and evading it has decided on, given the racers as they are now; its places moved by the difference to
## where it is seen (along and across, both measured the same way). False (keep lane and speed) without a plan (a wreck).
func _from_traffic(o: Dictionary, px: PackedFloat32Array, pd: PackedFloat32Array, pv: PackedFloat32Array) -> bool:
	var tc: TrafficCar = tcars.get(o.car)
	if tc == null or traffic == null or not traffic.plan(tc): return false
	var x0 := _x_of(float(o.df)); var d0 := float(o.lat)
	var x00 := tc.plan_x[0]; var d00 := tc.plan_d[0]
	for k in STEPS + 1:
		var x := x0 + tc.plan_x[k] - x00
		var kk := _k_of(x)
		px[k] = x; pv[k] = tc.plan_vx[k] / CarModel.POS_SCALE
		pd[k] = clampf(d0 + tc.plan_d[k] - d00, g_lo[kk] - 1.0, g_hi[kk] + 1.0)
	return true

## A traffic car's plan at time t (s from now, between its steps): Vector3(m along the road from where it is now, m
## across from where it is now, its speed along the road in the AI's units); null without a plan.
func _traffic_at(o: Dictionary, t: float) -> Variant:
	var tc: TrafficCar = tcars.get(o.car)
	if tc == null or traffic == null or not traffic.plan(tc): return null
	var u := clampf(t / STEP_T, 0.0, float(STEPS))
	var j := mini(int(floorf(u)), STEPS - 1); var w := u - float(j)
	return Vector3(lerpf(tc.plan_x[j], tc.plan_x[j + 1], w) - tc.plan_x[0], lerpf(tc.plan_d[j], tc.plan_d[j + 1], w) - tc.plan_d[0],
		lerpf(tc.plan_vx[j], tc.plan_vx[j + 1], w) / CarModel.POS_SCALE)

## From which node the path must be the racing line: the lazy line's rule (AiDriver._lazy_need: the first node whose
## speed, flight or range needs the line for the lateral held now). Lazy line off: everywhere.
func _need(ai: AiDriver, active: bool, p0: float) -> void:
	g_need = 0
	if not ai.lazy or ai._past_line(): return
	var nd := -1.0
	if not active:
		if not ai.lz_on: return                                 # the driver is on (or merging to) the line
		nd = ai.lz_need
	else:
		ai.lz_t = p0; ai._lz_k.clear()                         # (the lazy line is off while a path runs: its fields are free)
		var r := ai._lazy_need(_f, ai.car.v_long)
		nd = r.y if r.x < INF else -1.0
	if nd < 0.0: g_need = g_n; return
	var k := int(nd) - p_i0_new
	if ai.road.closed: k = posmod(k + ai.road.count / 2, ai.road.count) - ai.road.count / 2
	g_need = clampi(k, 0, g_n)

# --- candidates ---

## What the driver does alone (line or lazy side), sampled; impossible when it runs into a wall.
func _cand_solo(ai: AiDriver, walls: Array) -> Dictionary:
	var d := ai.ref_base_nodes(p_i0_new, g_n)
	var bad := false
	for w: Dictionary in walls:
		var b := _wall_bound(w, ai._ref_base(_f))
		for k in range(_k_of(w.xa), _k_of(w.xb) + 1):
			if (d[k] + g_rj[k] - b) * float(w.s) < -0.05: bad = true; break
	for fc: Dictionary in _forced:
		var fo: Dictionary = fc.o
		var bt: float = (float(fo.dmax) if float(fc.s) > 0.0 else float(fo.dmin)) + float(fc.s) * (_hw + float(fo.hw))
		for k in range(_k_of(fo.xa), _k_of(fo.xb) + 1):
			if (d[k] + g_rj[k] - bt) * float(fc.s) < 0.0: bad = true; break
	_vc = g_prof.duplicate()
	var c := {id = "solo", sides = {}, d = d, k = PackedFloat32Array(), i0 = p_i0_new, bad = bad, note = "wall" if bad else ""}
	_roll(c)
	return c

## The lateral a wall holds the path at (on side s of its car): room for the car where it owns the road (his); side by
## side only "not closer": never further than the path is now (the AI holds its place, it is not herded).
func _wall_bound(w: Dictionary, p0: float) -> float:
	var o: Dictionary = w.o
	var b: float = float(w.lim) + float(w.s) * (_hw + float(o.hw) + _clear(o))
	# never into the car: touching at most
	var zero: float = float(w.lim) + float(w.s) * (_hw + float(o.hw))
	b = maxf(minf(b, p0), zero) if float(w.s) > 0.0 else minf(maxf(b, p0), zero)
	return b

## A candidate: the base (hold where the line is not needed, the line from the need node on) pushed beside the walls and
## beside the cars of `cons` on their side, made drivable from (p0, m0), with its speed limit, driven ahead and scored.
func _cand(ai: AiDriver, id: String, sides: Dictionary, cons: Array, walls: Array, p0: float, m0: float) -> Dictionary:
	if not _bends_ok: _bends(ai)
	var n := g_n
	for k in n:
		if k >= g_need:
			var l := clampf(g_line[k], g_lo[k], g_hi[k]); _lo[k] = l; _hi[k] = l
		else:
			_lo[k] = g_lo[k]; _hi[k] = g_hi[k]
	# the cars' bounds: the tightest from each side; where two cars leave less than the AI's place between them, the
	# middle of what they leave (before, the car pushed last won and the path lay in the other by all that is missing)
	_clo.resize(n); _chi.resize(n); _clo.fill(-INF); _chi.fill(INF)
	_plo.resize(n); _phi.resize(n)
	for w: Dictionary in walls:
		_push(_k_of(w.xa), _k_of(w.xb), _wall_bound(w, _p_now), w.s)
	var hard_n := 0
	for c: Dictionary in cons:
		var o: Dictionary = c.o
		var s: float = c.s
		var b: float = (float(o.dmax) if s > 0.0 else float(o.dmin)) + s * (_hw + float(o.hw) + CLEAR_SIDE)
		if int(o.kind) == Kind.TRAFFIC: hard_n += 1; continue           # (below)
		_push(_k_of(o.xa), _k_of(o.xb), b, s)
	if hard_n > 0 or not _forced.is_empty():
		# Hard cars (14.4 R5): certain cars early. The bound holds from the start of the last stretch before the meeting
		# that leaves the grip for a move (back to the AI's place on a straight; never through a corner that takes the
		# grip), and one look-ahead of the driver beyond where the two have passed (the driver turns back that much before
		# the path does). Only where an earlier hard car on the other side leaves no way between the two (their bounds
		# cross) and is passed before this one is met, it starts where that car's bound ends.
		var hs: Array = []
		for c: Dictionary in cons:
			if int((c.o as Dictionary).kind) == Kind.TRAFFIC: hs.append(c)
		hs.append_array(_forced)
		var lead := CarModel.POS_SCALE * g_v * AiDriver.LOOK_TIME
		_hlo.resize(n); _hhi.resize(n); _hlo.fill(-INF); _hhi.fill(INF)
		for c: Dictionary in hs:
			var o: Dictionary = c.o
			var s: float = c.s
			var b: float = (float(o.dmax) if s > 0.0 else float(o.dmin)) + s * (_hw + float(o.hw) + _clear(o))
			var bc: float = b - s * (_clear(o) - CLEAR_SIDE)       # (the crossing test below: the cars' room at CLEAR_SIDE)
			var ka := _k_of(o.xa)
			var k0 := ka
			while k0 > 0 and MOVE_GRIP * g_left[k0 - 1] >= g_least[k0 - 1]: k0 -= 1
			for c2: Dictionary in hs:
				var o2: Dictionary = c2.o
				if c2 == c or float(c2.s) == s or float(o2.xb) > float(o.xa): continue
				var b2: float = (float(o2.dmax) if float(c2.s) > 0.0 else float(o2.dmin)) + float(c2.s) * (_hw + float(o2.hw) + CLEAR_SIDE)
				if (bc - b2) * s > 0.0: k0 = maxi(k0, mini(_k_of(float(o2.xb) + lead), ka))
			var kb := _k_of(float(o.xb) + lead)
			for k in range(k0, kb + 1):
				if s > 0.0: _hlo[k] = maxf(_hlo[k], b)
				else: _hhi[k] = minf(_hhi[k], b)
	for k in n:
		var cl := _clo[k]; var ch := _chi[k]
		if cl > ch: cl = (cl + ch) * 0.5; ch = cl
		if hard_n > 0 or not _forced.is_empty():
			# a hard car's bound wins over a racer's (two hard ones in conflict: the middle of what they leave)
			var hl := _hlo[k]; var hh := _hhi[k]
			if hl > hh: hl = (hl + hh) * 0.5; hh = hl
			cl = clampf(maxf(cl, hl), hl, hh); ch = clampf(minf(ch, hh), hl, hh)
		# a car's bound wins over the line's; the tarmac's edge at most
		_plo[k] = _lo[k] - g_line[k]; _phi[k] = _hi[k] - g_line[k]   # (the bounds without the cars, see below)
		if cl > -INF: _lo[k] = maxf(_lo[k], minf(cl, g_hi[k]))
		if ch < INF: _hi[k] = minf(_hi[k], maxf(ch, g_lo[k]))
	# The path is built beside the racing line (u = its lateral less the line's): the line is the smooth shape of this
	# road at speed (a held road lateral repeats every kink of the node line, CY1's banked corners). The target: hold
	# u, pushed by the bounds (the tarmac, the line where it is needed, the cars). The path follows it from (p0, m0)
	# with a bounded slope (the stopping parabola) and a bounded bend: MOVE_GRIP of the curvature the line leaves at the
	# speed of the free run there. So a path's own bend cannot ask for less speed than the free run has (the
	# invariant): a step of the target (a car's bound appearing, ending or pushed across, the car itself pushed off its
	# place) is never followed by a kink, the path arrives later instead. Where a corner takes the grip the bend is at
	# least the driver's own merge (REJOIN_ACCEL): there a move costs speed, and the candidate pays in its score.
	# The bounds move against the line (it crosses the road in a corner; a car's bound begins): half of the budget is
	# for the shape of the bounds, half for moving to them. _envelope makes each bound reachable (from the far end
	# backwards: where a bound closes in, the path is asked for it early enough), so the target bends by half the
	# budget at most, except where the tarmac's edge itself bends more (the edge comes first; the path's curve limit
	# says what that costs).
	var d := PackedFloat32Array(); d.resize(n)
	_bh.resize(n); _fr.resize(n); _fr[0] = 1; _elo.resize(n); _ehi.resize(n); _xlo.resize(n); _xhi.resize(n)
	# One-sided for a candidate bound by hard cars (design 14.11, owner 2026-12-13; not between racers): bending the path
	# towards the inside of the corner beyond the line is limited by the grip the line leaves, as above; bending it the
	# other way (turning less than the line, down to straight and on) only by what the car can steer at all: MOVE_GRIP
	# of the curvature it holds there plus the line's own, which that bend gives back. So a bound in the line's sweep
	# into a corner is held: the car does not turn in, and what it cannot do afterwards is make the corner from there.
	var one_sided := hard_n > 0 or not _forced.is_empty()
	_bneg.resize(n); _bpos.resize(n)
	for k in n:
		var left := MOVE_GRIP * g_left[k]
		_bh[k] = 0.5 * maxf(left, g_least[k])
		_bneg[k] = _bh[k]; _bpos[k] = _bh[k]
		if one_sided:
			var away := maxf(_bh[k], 0.5 * (left + (1.0 + MOVE_GRIP) * g_lcv[k]))
			# (the path's curvature = the line's - the bend of u; + = left: in a left-hander a bend of u to the right unwinds)
			if ai.curv[ai.road.node(p_i0_new + k)] > 0.0: _bpos[k] = away
			else: _bneg[k] = away
		_fr[k] = 1 if left >= g_least[k] else 0
		_lo[k] -= g_line[k]; _hi[k] -= g_line[k]
		_elo[k] = g_lo[k] - g_line[k]; _ehi[k] = g_hi[k] - g_line[k]
	var off0 := maxf(maxf(p0 - g_hi[0], g_lo[0] - p0), 0.0)   # the path starts this far outside the tarmac (pushed there)
	for k in n: _xlo[k] = _elo[k] - off0; _xhi[k] = _ehi[k] + off0
	_envelope(_lo, 1.0, _bneg); _envelope(_hi, -1.0, _bpos)       # (a rising bound is met with a bend back down, and the reverse)
	# A car's bound wins over the line's, with the run-in it needs. Where the path must be the line (_lo = _hi = the
	# line) a car's bound from one side, made reachable, crosses the line's from the other: the car's wins there (the
	# bound that the cars moved is the one that differs from the bounds without the cars, _plo / _phi). Before, the
	# line's won on the way in and out and the middle of the two was taken: the path came to a car half as far across
	# as it had to and lay in it (a standing car on the line, AL1 1588: 1.1 m inside it, so no path past it ever ran;
	# any car: the path reached its place beside it late). Both bounds moved by cars: the middle, below, as before.
	_envelope(_plo, 1.0, _bh); _envelope(_phi, -1.0, _bh)
	for k in n:
		if _lo[k] <= _hi[k]: continue
		var by_lo := _lo[k] > _plo[k] + 1e-4; var by_hi := _hi[k] < _phi[k] - 1e-4
		if by_lo and not by_hi: _hi[k] = _lo[k]
		elif by_hi and not by_lo: _lo[k] = _hi[k]
	_envelope(_elo, 1.0, _bh); _envelope(_ehi, -1.0, _bh)    # the tarmac's edges alone: they come first
	_envelope(_xlo, 1.0, g_hard); _envelope(_xhi, -1.0, g_hard)  # ... and what keeping to them takes at most (braking)
	var t := p0 - g_line[0]
	for k in n:
		if _elo[k] > _ehi[k]: var em := (_elo[k] + _ehi[k]) * 0.5; _elo[k] = em; _ehi[k] = em
		_lo[k] = clampf(_lo[k], _elo[k], _ehi[k]); _hi[k] = clampf(_hi[k], _elo[k], _ehi[k])
		if _lo[k] > _hi[k]: var mid := (_lo[k] + _hi[k]) * 0.5; _lo[k] = mid; _hi[k] = mid
		t = clampf(t, _lo[k], _hi[k]); _tg[k] = t
	var u := p0 - g_line[0]
	var m := m0 - (g_line[1] - g_line[0]) / g_seg[0]
	d[0] = p0
	_ob.resize(n); _ob[0] = 0.0
	var off := 0.0                                            # (stats: how far the path leaves the tarmac, beyond where it starts)
	var ff := 0.0
	for k in range(1, n):
		var dx := g_seg[k - 1]
		var bn := _bneg[k]; var bp := _bpos[k]                     # (both _bh[k] unless the candidate is bound by hard cars)
		# the target's own slope is fed forward (it is reachable), as far as it changes within its half of the budget
		# (a step of the target, two bounds in conflict, is not a slope)
		var ffn := clampf((_tg[k] - _tg[k - 1]) / dx, ff - bn * dx, ff + bp * dx)
		var e := _tg[k - 1] - u
		var want := ffn + signf(e) * minf(absf(e) / dx, sqrt((bn if e > 0.0 else bp) * absf(e)))
		var mn := clampf(want, m - (bn * dx + absf(ffn - ff)), m + (bp * dx + absf(ffn - ff)))
		# the tarmac's edge comes first: a path running out of it (further than it starts) bends as much as the car
		# can when it brakes for it, and its curve limit says what that costs. On a stretch that leaves grip the
		# budget above has kept it inside already.
		var hd := g_hard[k]
		var m_lo := (_xlo[k] - _xlo[k - 1]) / dx - sqrt(hd * maxf(u - _xlo[k - 1], 0.0))
		var m_hi := (_xhi[k] - _xhi[k - 1]) / dx + sqrt(hd * maxf(_xhi[k - 1] - u, 0.0))
		if mn < m_lo: mn = minf(m_lo, m + maxf(hd * dx, bp * dx + absf(ffn - ff))); _fr[k] = 0
		elif mn > m_hi: mn = maxf(m_hi, m - maxf(hd * dx, bn * dx + absf(ffn - ff))); _fr[k] = 0
		_ob[k] = absf(mn - m) / dx
		m = mn; ff = ffn
		u += m * dx
		d[k] = g_line[k] + u
		var ok := maxf(d[k] - g_hi[k], g_lo[k] - d[k]) - off0
		off = maxf(off, ok)
	# its curvature (as k_lat: three points, averaged) where it is off the line, else the line's own
	var kp := PackedFloat32Array(); kp.resize(n)
	var r := ai.road
	var raw := _tg                                             # reuse as scratch
	raw[0] = NAN; raw[n - 1] = NAN
	# (as AiDriver._set_line's raw curvature, point by point: each piece between two of them, direction and length, serves
	# both its ends)
	var pa := g_pos[0] + g_right[0] * d[0]; var pp := g_pos[1] + g_right[1] * d[1]
	var dir := atan2(pp.x - pa.x, pp.y - pa.y); var ln := (pp - pa).length()
	for k in range(1, n - 1):
		var pb := g_pos[k + 1] + g_right[k + 1] * d[k + 1]
		var dir1 := atan2(pb.x - pp.x, pb.y - pp.y); var ln1 := (pb - pp).length()
		raw[k] = wrapf(dir1 - dir, -PI, PI) / maxf((ln + ln1) * 0.5, 0.1)
		dir = dir1; ln = ln1; pp = pb
	var off_k := -4                                            # the last node up to k + 3 where the path is off the line
	for k in mini(3, n):
		if absf(d[k] - g_line[k]) > 0.02: off_k = k
	for k in n:
		if k + 3 < n and absf(d[k + 3] - g_line[k + 3]) > 0.02: off_k = k + 3
		var nn := r.node(p_i0_new + k)
		if off_k < k - 3: kp[k] = ai.curv[nn]; continue        # on the line from k - 3 to k + 3
		var sum := 0.0; var cnt := 0.0
		for j in range(maxi(k - AiDriver.CURV_SMOOTH, 1), mini(k + AiDriver.CURV_SMOOTH + 1, n - 1)):
			sum += raw[j]; cnt += 1.0
		kp[k] = sum / cnt if cnt > 0.0 else ai.curv[nn]
	# its speed limit in the model: the driver's target, the path's own curve limit where it is tighter than the line's,
	# the braking run-up. It prices the candidate only (a path that bends in a corner gets less far): nothing caps the
	# real car for the path's curve. Until 2026-12-10 the old racecraft's _path_cap did, every tick, with the same
	# limit: it protected nothing that was measured (shoulder, understeer, spins, contacts the same without it) and
	# braked the car behind and beside the one it was passing. The path is built to be driven at the free run's speed
	# (the bend budget above), and the driver's own understeer response is there when it is not.
	var ab := maxf(PATH_BRAKE * ai.brake_eff(maxf(g_v, 1.0)), 2.0)
	var inv := 0.0; var paid := 0.0
	for k in range(n - 1, -1, -1):
		var nn := r.node(p_i0_new + k)
		var vl := g_prof[k]
		if absf(kp[k]) > absf(ai.curv[nn]) + 2e-4:
			var vk := ai.v_curv_eff(kp[k], nn)
			vl = minf(vl, vk)
			# the invariant (checked per decision): a bend the path adds itself (not the corner's own geometry on another
			# lateral) never puts the limit below the speed of the AI's free run there
			if stats and vk < g_vfree[k] - 0.5:
				var own := false; var free := true
				for j in range(maxi(k - AiDriver.CURV_SMOOTH - 1, 1), mini(k + AiDriver.CURV_SMOOTH + 2, n)):
					if _ob[j] > 1e-5: own = true
					if _fr[j] == 0: free = false
				if own:
					if free: inv = maxf(inv, g_vfree[k] - vk)
					else: paid = maxf(paid, g_vfree[k] - vk)
		if k < n - 1: vl = minf(vl, sqrt(_vc[k + 1] * _vc[k + 1] + 2.0 * ab * g_seg[k] / CarModel.POS_SCALE))
		_vc[k] = vl
	var c := {id = id, sides = sides, d = d, k = kp, i0 = p_i0_new, bad = false, note = "", inv = inv, paid = paid, off = off}
	_roll(c)
	return c

## Makes bound `b` (u per node; sg > 0: a lower bound, the path stays above; sg < 0: an upper one) reachable: from the
## far end backwards, the least curve on the bound's free side that comes down to the bound with the bend budget
## `bud` and lands on it without a kink. Where the bound itself rises towards the AI (it opens ahead) nothing is asked.
func _envelope(b: PackedFloat32Array, sg: float, bud: PackedFloat32Array) -> void:
	var n := g_n
	var f := b[n - 1]; var sl := 0.0                          # sl: how fast the envelope comes off the bound, forwards
	for j in range(n - 2, -1, -1):
		var dx := g_seg[j]
		var e := (f - b[j]) * sg                               # the envelope ahead is this far on the free side of the bound here
		if e <= 0.0:
			f = b[j]; sl = 0.0; continue
		var s2 := minf(minf(sl + bud[j] * dx, sqrt(bud[j] * e)), e / dx)
		f -= sg * s2 * dx; sl = s2
		b[j] = f

## A car's bound `b` over nodes ka ... kb: the path stays above it (s > 0) or below it. Collected per side (_clo, _chi);
## _cand puts them on the path's bounds.
func _push(ka: int, kb: int, b: float, s: float) -> void:
	for k in range(ka, kb + 1):
		if s > 0.0: _clo[k] = maxf(_clo[k], b)
		else: _chi[k] = minf(_chi[k], b)

## Drives candidate c ahead: the AI a point on its path (c.d) under the speed limit _vc and the follow speed behind a
## car in its way; beside a car it holds (a path lying in that car is tied to its speed); the others as predicted.
## Sets prog, move, score, way.
func _roll(c: Dictionary) -> void:
	var d: PackedFloat32Array = c.d
	var x := g_xm; var v := g_v
	var k := 0
	var move := 0.0; var way := ""; var touch := 0.0
	var a := maxf(FOLLOW_BRAKE * g_brk, 1.0)
	var dprev := d[0]
	# Two views of where the AI is (design 14.17): on the path (dm, what the driver steers to, what the move costs and
	# what is published), and the real car (dc): its error to this path at its place and the error's slope, decaying as
	# the driver pulls the car onto the path (lag). The test against a traffic (hard) car takes the lesser room of the
	# two (_room: the error only takes room away); racers are tested against dm alone (_room's note)
	var hard := PackedByteArray()                                # per car: 1 = a traffic (hard) car
	for o: Dictionary in obs: hard.append(1 if int(o.kind) == Kind.TRAFFIC else 0)
	var any_hard := hard.has(1)
	var e0 := 0.0; var ep := 0.0
	if any_hard:
		var k0 := _k_of(g_xm); var k01 := mini(k0 + 1, g_n - 1)
		var r0 := d[k0] + g_rj[k0]; var r1 := d[k01] + g_rj[k01]
		e0 = g_lat0 - lerpf(r0, r1, clampf((g_xm - g_cs[k0]) / g_seg[k0], 0.0, 1.0))
		ep = _car_slope - (r1 - r0) / g_seg[k0]
	var dcprev := g_lat0
	var beside := PackedByteArray(); beside.resize(obs.size())   # per car: the AI's nose is past its rear
	var relp := PackedFloat32Array(); relp.resize(obs.size()); relp.fill(INF)   # traffic: its place at the last step
	var hit := false; var hitp := 0.0; var tight := 0.0; var held: Array = []
	var wn_t := {}; var wn_r := {}                                # --whynot: what the run met (traffic car -> [res, step, cc, side]; racers)
	var xs := PackedFloat32Array(); var ds := PackedFloat32Array(); var vs := PackedFloat32Array()   # the plan (_publish)
	xs.resize(STEPS + 1); ds.resize(STEPS + 1); vs.resize(STEPS + 1)
	xs[0] = x; vs[0] = v
	# the cars' predictions and sizes out of their entries once (25 steps x cars)
	var pxs: Array[PackedFloat32Array] = []; var pds: Array[PackedFloat32Array] = []; var pvs: Array[PackedFloat32Array] = []
	var hls := PackedFloat64Array(); var hws := PackedFloat64Array()
	for o: Dictionary in obs: pxs.append(o.px); pds.append(o.pd); pvs.append(o.pv); hls.append(o.hl); hws.append(o.hw)
	var no := obs.size()
	for st in range(1, STEPS + 1):
		while k < g_n - 2 and g_cs[k + 1] <= x: k += 1
		var u := clampf((x - g_cs[k]) / g_seg[k], 0.0, 1.0)
		var k1 := mini(k + 1, g_n - 1)
		var dm := lerpf(d[k] + g_rj[k], d[k1] + g_rj[k1], u)
		var dc := dm + lag(e0, ep, x - g_xm, _look) if any_hard else dm
		ds[st - 1] = dm
		var vmax := lerpf(_vc[k], _vc[mini(k + 1, g_n - 1)], u)
		var tie := 0.0; var tie_v := INF
		for oi in no:
			var rel := pxs[oi][st - 1] - x
			var l := _hl + hls[oi]
			if hard[oi] == 1:
				# A hard car (design 14.4 R1 ... R3) is tested when the run reaches it: the step in which the bumpers come
				# to overlap (an oncoming car closes 16 m and more per step, a standing one up to 18 m: often from ahead
				# to behind without a step beside it), the two laterals taken between the two steps; not "where its rear
				# is now" on every step before. cc = the room between the sides there.
				var rp := relp[oi]; relp[oi] = rel
				if hit or rel >= l or (rel <= -l and not (st > 1 and rp >= l)): continue
				var hdn := pds[oi][st - 1]; var hvn := pvs[oi][st - 1]; var car: CarModel = obs[oi].car
				var first := st > 1 and rp >= l
				var cc: float = (_room((hdn + pds[oi][st - 2]) * 0.5, (dm + dprev) * 0.5, (dc + dcprev) * 0.5) if first
					else _room(hdn, dm, dc)) - _hw - hws[oi]
				if whynot:
					var res := "clear" if cc >= 0.0 else ("hit" if hvn < -Traffic.STAND_V else ("follow" if beside[oi] == 0 else "tie"))
					if not wn_t.has(car) or str(wn_t[car][0]) == "clear":
						wn_t[car] = [res, st, cc, 1.0 if dm >= hdn else -1.0]
				if cc >= 0.0:
					# clear, by however little: flat out (owner 2026-12-13). A tight line costs a tie-break only
					beside[oi] = 1
					if cc < CLEAR_SIDE: tight = maxf(tight, 1.0 - cc / CLEAR_SIDE)
				elif hvn < -Traffic.STAND_V:
					# the path lies in a car that comes at the AI: the run ends here; what getting back to speed from the
					# hit costs (the end speed's formula with the closing speed)
					var dvh := v - hvn
					hit = true; hitp = CarModel.POS_SCALE * dvh * dvh / (2.0 * maxf(_accel(0.0), maxf(dvh / HORIZON_T, 0.01)))
					v = 0.0
					if way == "": way = "hit"
				elif beside[oi] == 0:
					# it came up behind a car in its path: it stays behind it, at its speed (a car is not driven through)
					x = minf(x, pxs[oi][st - 1] - l)
					v = minf(v, maxf(hvn, 0.0)); vmax = minf(vmax, follow_speed(hvn, 0.0, a))
					if way == "": way = "follow"
					if not held.has(car): held.append(car)
				else:
					# beside it already and the path moves into it: held at its speed
					tie = 1.0; tie_v = minf(tie_v, hvn)
				continue
			if rel <= -l: continue                               # behind
			var hw := hws[oi]; var pdn := pds[oi][st - 1]; var pvn := pvs[oi][st - 1]    # its place across and speed now
			if rel >= l:
				beside[oi] = 0
				# the corners that meet: the AI's front and the car's rear, both where the car's rear is (its rear beside
				# the line as its middle is: it follows the line across the road)
				var kq := _k_of(x + rel - hls[oi])
				var cl: float = absf(pdn + g_line[kq] - g_line[_k_of(x + rel)] - d[kq] - g_rj[kq]) - _hw - hw
				if cl >= CLEAR_SIDE: continue                    # (reach_speed: no limit)
				var fs := reach_speed(cl, pvn, rel - l, a, 0.0, vmax)
				if fs < vmax:
					vmax = fs
					if way == "": way = "follow"
					if whynot and not wn_r.has(obs[oi].car): wn_r[obs[oi].car] = "f"
			else:
				var over: float = _hw + hw - absf(pdn - dm)
				if st > 1 and beside[oi] == 0 and over > 0.0:
					# it came up behind that car and the path lies in it here: its nose does not get past the car's rear
					# (a car is not driven through). It stays behind it, at that car's speed. Before, the step that put
					# the nose a hand's width past the rear made the car "beside" and the path through it merely tied:
					# with the bumpers 0.2 ... 0.5 m apart the same path was free at one decision and following at the
					# next, 5 ... 9 m of score apart (owner's log, CY1 1443 ... 1461)
					x = minf(x, pxs[oi][st - 1] - l)
					v = minf(v, pvn); vmax = minf(vmax, follow_speed(pvn, 0.0, a))
					if way == "": way = "follow"
					if whynot: wn_r[obs[oi].car] = "b"
					continue
				beside[oi] = 1
				if over <= 0.0: continue
				# beside: hold. A path into the car costs what the contact costs: its friction ties the AI to that car's
				# speed, the more the deeper the path lies in it; as long as the path stays there the AI does not get by
				touch = maxf(touch, over)
				if whynot and over > 0.2 and str(wn_r.get(obs[oi].car, "")) != "b": wn_r[obs[oi].car] = "t"
				tie = maxf(tie, minf(over / TIE_OVERLAP, 1.0)); tie_v = minf(tie_v, pvn)
		v = minf(v + _accel(v) * STEP_T, vmax) if vmax >= v else maxf(maxf(vmax, v - g_brk * STEP_T), 0.0)
		if hit: v = 0.0
		if tie > 0.0 and v > tie_v:
			v = lerpf(v, tie_v, tie)
			if way == "": way = "tied"
		x += CarModel.POS_SCALE * v * STEP_T / (1.0 + g_kr[k] * dm)
		move += absf(dm - dprev); dprev = dm; dcprev = dc
		xs[st] = x; vs[st] = v
	# the value of the speed at the horizon's end: what is missing against the speed the AI would have there alone
	# costs the metres it takes to win it back at the car's own acceleration there (dv^2 / 2a, positions x POS_SCALE),
	# at most as if it took another horizon (near the top speed the acceleration goes to 0)
	var dv := maxf(_vf[STEPS] - v, 0.0)
	var late := CarModel.POS_SCALE * dv * dv / (2.0 * maxf(_accel(v), maxf(dv / HORIZON_T, 0.01)))
	if no_end: late = 0.0
	c.prog = x - g_xm; c.move = move; c.way = way; c.touch = touch; c.v_end = v; c.late = late
	ds[STEPS] = ds[STEPS - 1]
	c.xs = xs; c.ds = ds; c.vs = vs
	c.score = float(c.prog) - COST_OFFLINE * move - late
	if not held.is_empty(): c.held = held
	if whynot: c.wn_t = wn_t; c.wn_r = wn_r
	if hit or tight > 0.0:
		# (hard cars) a hit's price; a tight line's tie-break (SWITCH_GAIN x the share of CLEAR_SIDE that is missing):
		# it chooses between lines and never reaches the pedals
		c.hit = hit; c.tight = tight
		c.score = float(c.score) - hitp - SWITCH_GAIN * tight

# --- the driver's side ---

## The path's lateral at fractional node f (m right of the node line); its ends held.
func _path_lat(f: float) -> float:
	var rel := _rel(f)
	var k := clampi(int(floorf(rel)), 0, p_d.size() - 2)
	return lerpf(p_d[k], p_d[k + 1], clampf(rel - float(k), 0.0, 1.0))

func _rel(f: float) -> float:
	var rel := f - float(p_i0)
	if _road_count > 0: rel = wrapf(rel, -_road_count * 0.5, _road_count * 0.5)
	return rel

var _road_count := 0               # nodes of a closed road (0: open), for the path's index

## The reference shift from the racing line (+ offset) to the path at fractional node f: [m right, slope per m of line,
## curvature difference line - path].
func shift_at(ai: AiDriver, f: float) -> Vector3:
	if plan == Plan.NONE or p_d.size() < 2: return Vector3.ZERO
	_road_count = ai.road.count if ai.road.closed else 0
	var rel := _rel(f)
	var k := clampi(int(floorf(rel)), 0, p_d.size() - 2)
	var u := clampf(rel - float(k), 0.0, 1.0)
	var na := ai.road.node(p_i0 + k); var nb := ai.road.node(p_i0 + k + 1)
	var sa := p_d[k] - ai.line_off[na] - ai.offset
	var sb := p_d[k + 1] - ai.line_off[nb] - ai.offset
	var kp := lerpf(p_k[k], p_k[k + 1], u)
	return Vector3(lerpf(sa, sb, u), (sb - sa) / maxf(ai.slen[na], 0.1), ai._curv_at(f) - kp)

## One line for the HUD, and the candidates of the last decision under it.
func text() -> String:
	var s := "Opponent tactics: %s   cap %s%s   moves %d  passes %d  honks %d%s" % [
		"-" if plan == Plan.NONE else cand_run, ("%.0f m/s" % cap) if cap < INF else "-", (" (%s)" % why) if why != "" else "",
		moves, passes, honks, "   HONK" if honking else ""]
	for c: Dictionary in cands:
		s += "\n   %s %-5s %s" % [">" if str(c.id) == cand_run else " ", str(c.id),
			("impossible (%s)" % c.note) if c.bad else "%6.1f m  (progress %.1f, end speed -%.1f, across %.1f%s)" % [c.score, c.prog, c.late, c.move,
			(", " + str(c.way)) if str(c.way) != "" else ""]]
	return s

## The last decision as a log line (main.gd '#cand').
func cand_line() -> String:
	var s := "run=%s best=%s margin=%.2f" % [cand_run, cand_best, cand_margin]
	for c: Dictionary in cands:
		s += " | %s " % str(c.id)
		s += ("impossible=%s" % c.note) if c.bad else "score=%.2f progress=%.2f across=%.2f v_end=%.1f end=-%.2f%s%s" % [c.score, c.prog,
			c.move, c.v_end, c.late, (" way=" + str(c.way)) if str(c.way) != "" else "", (" overlap=%.2f" % c.touch) if float(c.touch) > 0.0 else ""]
	return s

## Test hook (verify/tactics_log.gd, open loop): the car was put somewhere; the path continues from road lateral `lat`
## at the car (a running path moved across, else a path holding `lat`), no merge on top.
func rebase(ai: AiDriver, lat: float) -> void:
	ai.rj_len = 0.0
	_f = ai.car_f()
	if plan != Plan.NONE and p_d.size() > 1:
		var dl := lat - _path_lat(_f)
		for k in p_d.size(): p_d[k] += dl
		return
	p_i0 = int(floorf(_f)); p_d.resize(PATH_MIN); p_k.resize(PATH_MIN)
	for k in PATH_MIN: p_d[k] = lat; p_k[k] = ai.curv[ai.road.node(p_i0 + k)]
	run_sides.clear(); plan = Plan.SIDE; ai.lz_on = false


# --- the horn and the geometry helpers (from the old racecraft, unchanged; also the driver's, main.gd's and the checks') ---

## Horn check (0x79d0a), every HORN_CHECK ticks: see the class description.
func _horn(v: float) -> void:
	if _burst0 >= 0 and (_ticks - _burst0 >= roundi(HORN_BURST * CarModel.TICK) \
			or _ticks - _burst_last >= roundi(HORN_END * CarModel.TICK)):
		honk_ticks = 0; _burst0 = -1                     # the series is over: cut the honk, cool down
		_horn_cool = _ticks + roundi(HORN_COOLDOWN * CarModel.TICK)
	if _ticks < _horn_cool or _ticks % HORN_CHECK != 0 or honk_ticks > 0: return
	for o: Dictionary in obs:
		if not players.has(o.car): continue
		var g := int(floorf(o.f)) - int(floorf(_f))
		var tr: TrackRoad = o.car.track
		@warning_ignore("integer_division")
		if tr.closed and absi(g) > tr.count / 2: g -= signi(g) * tr.count
		if g < 1 or absf(o.lat - _my_lat) >= _hw + o.hw: continue
		if absf(v) > HORN_V_PER_NODE * g:
			honk_ticks = HORN_LEN + rng.randi_range(0, HORN_RAND - 1)
			honks += 1
			if _burst0 < 0: _burst0 = _ticks
			_burst_last = _ticks
			return

## d line_off / d line length at node i (central difference).
func _line_slope(ai: AiDriver, i: int) -> float:
	var r := ai.road
	if not r.closed and (i <= 0 or i >= r.count - 1): return 0.0
	var a := r.node(i - 1); var b := r.node(i + 1)
	return (ai.line_off[b] - ai.line_off[a]) / maxf(ai.slen[a] + ai.slen[r.node(i)], 0.1)

## Curvature (1/m, + = left) at node i of the path at a constant lateral `t` (m right of the node line), computed like
## AiDriver._set_line does for the racing line (three points, averaged over +- CURV_SMOOTH nodes).
func k_lat(ai: AiDriver, i: int, t: float) -> float:
	var r := ai.road; var tab := ai.road_tab()
	var c := r.node(i)
	var ja := c - AiDriver.CURV_SMOOTH; var jb := c + AiDriver.CURV_SMOOTH
	if not r.closed: ja = maxi(i - AiDriver.CURV_SMOOTH, 1); jb = mini(i + AiDriver.CURV_SMOOTH, r.count - 2)
	if jb < ja: return 0.0
	# the points in turn: each piece between two of them (direction, length) serves both nodes at its ends
	var s := 0.0; var w := 0.0
	var q := AiDriver.TAB_PAD + ja
	var p := tab.pos[q] + tab.right[q] * t
	var a := tab.pos[q - 1] + tab.right[q - 1] * t
	var dir := atan2(p.x - a.x, p.y - a.y); var ln := (p - a).length()      # (the direction from 64-bit differences: not of p - a)
	for j in range(q + 1, AiDriver.TAB_PAD + jb + 2):
		var b := tab.pos[j] + tab.right[j] * t
		var dir1 := atan2(b.x - p.x, b.y - p.y); var ln1 := (b - p).length()
		s += wrapf(dir1 - dir, -PI, PI) / maxf((ln + ln1) * 0.5, 0.1); w += 1.0
		dir = dir1; ln = ln1; p = b
	return s / w if w > 0.0 else 0.0

## Half width across and half length along the road of a car's crash box, turned by its heading against the road.
static func _half(c: CarModel, road: TrackRoad) -> Vector2:
	var a := wrapf(c.heading - road.heading[road.node(c.segment)], -PI, PI)
	var hx := c.crash.half.x; var hz := c.crash.half.z
	return Vector2(absf(hx * cos(a)) + absf(hz * sin(a)), absf(hz * cos(a)) + absf(hx * sin(a)))

## Line length from fractional node a to b (m, + = b ahead; circuits wrapped to +- half a lap).
static func _dist(ai: AiDriver, a: float, b: float) -> float:
	var d := ai._line_dist(b) - ai._line_dist(a)
	if ai.road.closed:
		var total := ai.cum[ai.road.count - 1] + ai.slen[ai.road.count - 1]
		d = wrapf(d, -total * 0.5, total * 0.5)
	return d

static func _line_at(ai: AiDriver, f: float) -> float:
	var i := int(floorf(f))
	return lerpf(ai.line_off[ai.road.node(i)], ai.line_off[ai.road.node(i + 1)], f - floorf(f))

## The fractional node `m` metres of line ahead of fractional node f.
static func _f_ahead(ai: AiDriver, f: float, m: float) -> float:
	var r := ai.road
	var i := int(floorf(f)); var u := f - floorf(f)
	var s: float = maxf(ai.slen[r.node(i)], 0.1)
	if m <= (1.0 - u) * s: return f + m / s
	m -= (1.0 - u) * s; i += 1
	# the node by search instead of node by node: taking the nodes' lengths off m one after the other has no rounding error
	# (they are 32-bit values, m only gets smaller), so off at once is the same number
	var cum := ai._t_cum
	var j := r.node(i)
	if i >= 0 and cum.size() > j + 1:
		var c0 := cum[j]
		var last := cum.size() - 2 if r.closed else r.count - 1      # the search's end: two laps, the last node
		var e := clampi(cum.bsearch(c0 + m) - 1, j, last)            # cum[e] < c0 + m <= cum[e + 1], but for c0 + m's rounding:
		while e > j and cum[e] - c0 >= m: e -= 1
		while e < last and cum[e + 1] - c0 < m: e += 1
		i += e - j; m -= cum[e] - c0
	while true:
		if not r.closed and i >= r.count - 1: return float(i)
		s = maxf(ai.slen[r.node(i)], 0.1)
		if m <= s: return float(i) + m / s
		m -= s; i += 1
	return f
