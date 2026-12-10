## AI tactics: the rebuilt racecraft (docs/AI_RACECRAFT_DESIGN.md, stages 1 + 2: follow, right of way, passing).
## One decision instead of many rules: every DECIDE_TICKS the AI lists the ways through the cars around it (its own
## path, and one path through each gap beside the cars it would reach), drives each ahead for HORIZON_T in a simple
## model with the other cars predicted, and takes the one that gets furthest along the road; it changes only for
## SWITCH_GAIN. Every tick, outside the comparison: the follow speed (never run into the car ahead) and the right of
## way (owner's rule 1: a car whose front is behind the other's centre has no claim).
##
## It extends AiRacecraft only as scaffolding while both exist (AiDriver.rc_new, --rc=new|old): the driver-facing
## interface (others, cap, cap_dec, active through `plan`, shift_at, the horn, the log's fields), the geometry helpers
## and the follow constants are inherited; none of the old rules run (update() is replaced). Not yet in: blocked road
## (the AI follows a standing car down and waits; the driver's stuck timer resets it), defending, published plans
## between AIs, traffic kinds.
##
## Coordinates of a decision: x = metres along the road's node line from node i0 (the node behind the car), d = metres
## right of the node line. Speeds are the car's (m/s); places advance CarModel.POS_SCALE x speed.
class_name AiTactics
extends AiRacecraft

const HORIZON_T := 5.0             # s the candidates are driven ahead
const STEP_T := 0.2                # s: step of that model (numerical)
const DECIDE_TICKS := 3            # ticks between decisions (CPU only)
const SWITCH_GAIN := 2.0           # m: another candidate must get this much further than the running one
const COST_OFFLINE := 0.1          # m of score per m moved across the road (a tie-break: equal progress, smaller move)
const CLEAR_SIDE := 0.5            # m between the sides a path keeps beside a car where there is room
const COST_CONTACT := 40.0          # m of score per m a path overlaps a car beside it (a path that needs a real hit loses)
const YIELD_DV := 1.0              # m/s below the other's speed while the AI must drop back from beside it
const PRED_LAT_T := 1.0            # s over which another car's lateral speed fades out in the prediction
const PRED_FILTER := 0.1           # per tick: filter of another car's measured acceleration
const MAX_SIDES := 3               # cars a candidate chooses a side of (the nearest; CPU only)
# inherited and used: FOLLOW_GAP, FOLLOW_REACT, FOLLOW_BRAKE (the follow speed), MOVE_GRIP (lateral budget of a move),
# LOOK_BEHIND, LAT_JUMP (a reset is no lateral speed)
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
var yielding := false              # this tick the AI drops back from beside a car that owns the road
var decide_usec := 0               # time of the last decision (CPU check)
var decide_max_usec := 0
var decisions := 0
var decide_sum_usec := 0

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
var g_v := 0.0
var g_a := 2.0                     # lateral budget of a move (m/s^2)
var g_vp := 25.0                   # m of road per s the lateral moves are planned for
var g_need := 0                    # node index from which the path must be the line (the lazy line's need node)
var g_acc := Vector2.ZERO          # full-throttle model [a0, vtop]
var g_brk := 6.0                   # braking the model drives with
var _xf := PackedFloat32Array()    # the AI's free schedule (x per step, no cars)
var _vf := PackedFloat32Array()    # its speed
var _back := PackedFloat32Array()  # per seen car: m it has dropped back in a candidate's model (a car the AI owns the road against)
var _lo := PackedFloat32Array()
var _hi := PackedFloat32Array()
var _tg := PackedFloat32Array()
var _vc := PackedFloat32Array()

func reset() -> void:
	super.reset()
	_drop()
	cands.clear(); cand_run = ""; cand_best = ""; cand_margin = 0.0; in_way = null; yielding = false

func placed() -> void:
	super.placed()
	_drop()

func _drop() -> void:
	p_d = PackedFloat32Array(); p_k = PackedFloat32Array(); run_sides.clear(); _pp = {}

# --- per tick ---

func update(ai: AiDriver) -> void:
	cap = INF; cap_dec = 0.0; why = ""; cap_brake = INF; follow_cap = INF; path_cap = INF; cap_add = 0.0
	in_way = null; yielding = false
	var car := ai.car
	_ticks += 1
	_f = ai.car_f()
	if ai.hold: return                                     # the countdown: nothing
	if car.crashed or ai.spin != AiDriver.Spin.NONE:
		# the car is wherever the crash or the spin leaves it: the path ends, the driver's rejoin takes over from there
		if plan != Plan.NONE: _let_go(ai)
		return
	if not car.on_ground: return                           # in the air: no decision, no cap; the path stays as it is
	_see(ai)
	var v := car.v_long
	var w := _live(ai, v)                                  # the follow speed and the yield on the real places
	if _ticks % DECIDE_TICKS == 0 or (w != null and w != _last_way) or cands.is_empty():
		var t0 := Time.get_ticks_usec()
		_decide(ai)
		decide_usec = Time.get_ticks_usec() - t0
		decide_max_usec = maxi(decide_max_usec, decide_usec); decide_sum_usec += decide_usec; decisions += 1
		# the path may have changed: the live check again on the new one
		cap = INF; cap_dec = 0.0; why = ""; follow_cap = INF; in_way = null; yielding = false
		w = _live(ai, v)
	_last_way = w
	if trace and _ticks % 3 == 0:
		var t := "#tac %d f %.1f lat %+.2f ref %+.2f v %.1f cap %s %s |" % [_ticks, _f, _my_lat, ai.ref_lateral_at(_f), v,
			("%.1f" % cap) if cap < INF else "-", why]
		for o: Dictionary in obs: t += " [d %+.1f lat %+.2f v %.1f]" % [o.d, o.lat, o.v]
		print(t + " | " + cand_line())
	_path_cap(ai, v)                                       # the path's own curve limits (inherited: from _pp.dk; a merge's)
	_horn(v)

var _last_way: CarModel = null
static var trace := OS.get_cmdline_user_args().has("--tac-trace")   # a line every 3 ticks (verify runs)

## Perception: every other car in reach, as the old racecraft measured it (places from TrackRoad.along_f, the lateral
## speed from the change of the lateral place, the acceleration filtered).
func _see(ai: AiDriver) -> void:
	obs.clear()
	var car := ai.car; var road := ai.road
	var me := _half(car, road)
	_hw = me.x; _hl = me.y
	_my_lat = road.lateral(car.segment, car.pos)
	var hm := road.heading[road.node(car.segment)]
	_my_vlat = CarCollision._vel(car).dot(Vector2(-cos(hm), sin(hm)))
	var fme := road.along_f(car.segment, car.pos)
	var reach := CarModel.POS_SCALE * maxf(ai.vtop_eff(), 30.0) * HORIZON_T + 30.0
	for c: CarModel in others:
		if c == null or c == car or c.track != road: continue
		var p := CarCollision._pos(c)
		var fa := road.along_f(c.segment, p)
		var d := _dist(ai, fme, fa)
		if d > reach or d < -LOOK_BEHIND: continue
		var h := road.heading[road.node(c.segment)]
		var vel := CarCollision._vel(c)
		var vo := vel.dot(Vector2(sin(h), cos(h)))
		var ho := _half(c, road)
		var lat := road.lateral(c.segment, p)
		var vlat := vel.dot(Vector2(-cos(h), sin(h)))
		var seen: Vector2 = _lat_seen.get(c, Vector2(-10.0, 0.0))
		if int(seen.x) == _ticks - 1 and absf(lat - seen.y) < LAT_JUMP: vlat = (lat - seen.y) * CarModel.TICK / CarModel.POS_SCALE
		_lat_seen[c] = Vector2(_ticks, lat)
		var sa: Vector3 = _acc_seen.get(c, Vector3(-10.0, vo, 0.0))
		var acc := sa.z
		if int(sa.x) == _ticks - 1: acc = lerpf(sa.z, (vo - sa.y) * CarModel.TICK, PRED_FILTER)
		_acc_seen[c] = Vector3(_ticks, vo, acc)
		var df := fa - fme
		if road.closed: df = wrapf(df, -road.count * 0.5, road.count * 0.5)
		obs.append({car = c, f = ai.node_f(c), df = df, d = d, lat = lat, v = vo, vlat = vlat, acc = acc, hw = ho.x, hl = ho.y,
			gap = absf(d) - _hl - ho.y, kind = kinds.get(c, Kind.RACER)})
	_fme = fme

var _fme := 0.0

## Another car's lateral place t seconds from now: its place, its lateral speed fading out within PRED_LAT_T.
static func lat_pred(o: Dictionary, t: float) -> float:
	var tt := minf(t, PRED_LAT_T)
	return float(o.lat) + CarModel.POS_SCALE * float(o.vlat) * (tt - tt * tt / (2.0 * PRED_LAT_T))

## The follow speed (docs: every tick, and in the model): the closing speed that can still be braked away within the
## bumper gap less FOLLOW_GAP after FOLLOW_REACT with braking `a`, on top of the leader's speed `vo`; the leader's own
## braking `dl` counted. Not below the leader's own speed unless closer than FOLLOW_GAP.
static func follow_speed(vo: float, gap: float, a: float, dl := 0.0) -> float:
	var room := maxf(gap - FOLLOW_GAP, 0.0)
	var ar := maxf(a - dl, 0.5); var tr := FOLLOW_REACT
	return vo + sqrt(ar * (tr * tr * (dl + ar) + 2.0 * room / CarModel.POS_SCALE)) - tr * (dl + ar) \
		- FOLLOW_IN * maxf(FOLLOW_GAP - gap, 0.0)          # closer than FOLLOW_GAP: below the leader's speed, back out

## Every tick, on the real places: the car in the AI's way on the reference it steers to (ahead of it, the sides
## overlapping where the two meet) caps the speed at the follow speed; a car that owns the road beside the AI (the AI's
## front behind its centre) and is about to touch it makes it drop back (yield): as late as the drop-back still works.
## Returns the car in the way.
func _live(ai: AiDriver, v: float) -> CarModel:
	var a := maxf(FOLLOW_BRAKE * ai.brake_eff(maxf(v, 1.0)), 1.0)
	var step := CarModel.POS_SCALE * maxf(v, 0.0) / CarModel.TICK      # the others have moved this tick, the AI not yet
	var way: CarModel = null
	for o: Dictionary in obs:
		var rel: float = o.d - step
		var l: float = _hl + o.hl
		if rel >= l:
			var gap := rel - l
			var tm := minf(gap / (CarModel.POS_SCALE * maxf(v - o.v, 1.0)), HORIZON_T)
			var fq := _f_ahead(ai, _f, maxf(gap + CarModel.POS_SCALE * maxf(o.v, 0.0) * tm, 0.0))
			# the AI's place there: where it is now plus the move its reference makes until then
			var mine := _my_lat + ai.ref_lateral_at(fq) - ai.ref_lateral_at(_f)
			var c: float = absf(lat_pred(o, tm) - mine) - _hw - float(o.hw)
			if c >= 0.0: continue
			var dl := clampf(-o.acc, 0.0, a - 1.0)
			var fs := follow_speed(o.v, gap, a, dl)
			if fs < follow_cap:
				follow_cap = fs
				var dec := 0.0
				if v > o.v and v >= fs - 0.5:
					dec = minf(CarModel.POS_SCALE * (v - o.v) * (v - o.v) / (2.0 * maxf(gap - FOLLOW_GAP, 0.5)), 12.0)
				if fs < cap: cap = fs; cap_dec = dec; why = "follow %.1f m" % gap; way = o.car
				if fs < v + HELD_DV: _held_car = o.car; _held_tick = _ticks
		elif rel > -l and rel > _hl:
			# bumpers overlap and the AI's front is behind its centre: it owns the road
			var dlat: float = o.lat - _my_lat
			var side_gap: float = absf(dlat) - _hw - float(o.hw)
			var closing: float = -signf(dlat) * (float(o.vlat) - _my_vlat) * CarModel.POS_SCALE
			var need := sqrt(2.0 * (l - rel) / (a * CarModel.POS_SCALE)) + FOLLOW_REACT
			if side_gap <= 0.0 or (closing > 0.0 and side_gap / closing < need):
				var c: float = float(o.v) - YIELD_DV
				if c < cap: cap = c; cap_dec = a; why = "yield"; way = o.car; yielding = true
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
	# the cars: alongside (walls or nothing, by the right of way) and ahead within the free schedule's reach (a side each)
	var walls: Array = []; var ahead: Array = []
	for o: Dictionary in obs:
		var l: float = _hl + o.hl
		var px: PackedFloat32Array = o.px; var pd: PackedFloat32Array = o.pd
		var rel0 := px[0] - g_xm
		o.enc = false
		if rel0 <= -l: continue                              # behind: not the AI's business in this stage
		if rel0 < l:
			# its front behind the AI's centre: the AI owns the road, the car is expected to drop back (at YIELD_DV at
			# least); until it can have done so it is beside the AI like any other
			var mine: bool = px[0] + o.hl < g_xm
			var pv0: PackedFloat32Array = o.pv
			var kb := STEPS; var drop := 0.0
			for k in range(1, STEPS + 1):
				if mine: drop += CarModel.POS_SCALE * maxf(pv0[k] - _vf[k] + YIELD_DV, 0.0) * STEP_T
				if absf(px[k] - drop - _xf[k]) >= l: kb = k; break
			var s := 1.0 if _my_lat >= o.lat else -1.0
			var his := g_xm + _hl < px[0]                     # the AI's front behind its centre: its road
			var lim := _extreme(pd, 0, kb, s)
			walls.append({o = o, s = s, his = his, xa = g_xm, xb = (g_cs[g_n - 1] if kb == STEPS else maxf(_xf[kb], px[kb] + l)), lim = lim})
			continue
		var ka := -1
		for k in range(0, STEPS + 1):
			if px[k] - _xf[k] < l + FOLLOW_GAP: ka = k; break
		if ka < 0: continue
		var kb2 := STEPS
		for k in range(ka + 1, STEPS + 1):
			if _xf[k] - px[k] > l: kb2 = k; break
		o.enc = true; o.ka = ka; o.kb = kb2
		o.xa = _xf[ka]; o.xb = g_cs[g_n - 1] if kb2 == STEPS else maxf(_xf[kb2], px[kb2] + l)
		o.dmin = _extreme(pd, ka, kb2, -1.0); o.dmax = _extreme(pd, ka, kb2, 1.0)
		ahead.append(o)
	ahead.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return int(x.ka) < int(y.ka))
	if ahead.size() > MAX_SIDES: ahead.resize(MAX_SIDES)
	ahead.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return float(x.dmin + x.dmax) < float(y.dmin + y.dmax))
	# candidates
	var list: Array = []
	if not active:
		var solo := _cand_solo(ai, walls)
		list.append(solo)
	if active or not walls.is_empty() or bool(list[0].bad):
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
	# choose: the running one unless another is better by SWITCH_GAIN; never an impossible one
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
	var other := -INF
	for c: Dictionary in list:
		if not c.bad and not is_same(c, cont): other = maxf(other, float(c.score))
	cand_margin = other - float(cont.score) if not cont.is_empty() and other > -INF else 0.0
	cands = list; cand_run = str(take.id); cand_best = str(best.get("id", "")); cand_serial += 1
	_adopt(ai, take, active, not walls.is_empty())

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
	var dk := {}
	for k in p_d.size():
		var n := ai.road.node(p_i0 + k)
		if absf(p_k[k] - ai.curv[n]) > 1e-6: dk[n] = p_k[k] - ai.curv[n]
	_pp = {"dk": dk}
	var kind := Plan.PASS if not sides.is_empty() else Plan.SIDE
	if not active or kind != plan or was_sides != run_sides:
		moves += 1
		if kind == Plan.PASS and was_sides != run_sides: passes += 1
	if not active: ai.lz_on = false                           # the lazy line gives way; the path starts where it was
	plan = kind
	plan_car = null
	for car: CarModel in sides: plan_car = car
	plan_t = _path_lat(_f)

## Ends the path: the driver's own reference again (the lazy line keeps the side where the stretch allows it, else
## the rejoin merges to the line), exactly as the old racecraft ended a plan.
func _let_go(ai: AiDriver) -> void:
	_set_plan(ai, Plan.NONE, 0.0, null, MOVE_ACCEL)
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
	for a: PackedFloat32Array in [g_seg, g_cs, g_line, g_lo, g_hi, g_kr, g_prof, g_rj, _lo, _hi, _tg, _vc]: a.resize(n)
	g_pos.resize(n); g_right.resize(n)
	var cs := 0.0
	for k in n:
		var a := r.node(i0 + k); var b := r.node(i0 + k + 1)
		var pa := Vector2(r.pos[a].x, r.pos[a].z)
		var seg := maxf(pa.distance_to(Vector2(r.pos[b].x, r.pos[b].z)), 0.1)
		g_seg[k] = seg; g_cs[k] = cs; cs += seg
		g_line[k] = ai.line_off[a] + ai.offset
		g_lo[k] = -r.verge_l[a] + AiDriver.EDGE_MARGIN
		g_hi[k] = r.verge_r[a] - AiDriver.EDGE_MARGIN
		if g_lo[k] > g_hi[k]: g_lo[k] = (g_lo[k] + g_hi[k]) * 0.5; g_hi[k] = g_lo[k]
		g_kr[k] = wrapf(r.heading[b] - r.heading[a], -PI, PI) / seg
		g_prof[k] = ai.target_at(float(i0 + k))
		g_rj[k] = ai._rejoin_at(float(i0 + k)).x if ai.rj_len > 0.0 else 0.0
		g_pos[k] = pa
		var h := r.heading[a]
		g_right[k] = Vector2(-cos(h), sin(h))
	# the others have moved this tick, the AI not yet (lockstep): its place after its own step, to compare like with like
	g_xm = (_fme - float(i0)) * g_seg[0] + CarModel.POS_SCALE * v / CarModel.TICK
	g_acc = _full_acc(ai)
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

var p_i0_new := 0

func _accel(v: float) -> float:
	return g_acc.x * maxf(1.0 - v * v / maxf(g_acc.y * g_acc.y, 1.0), 0.0)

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
## now: it brakes for a corner, it does not out-accelerate the road) ; across the road its place, the lateral speed
## fading out (lat_pred). An oncoming or reversing car keeps its speed.
func _predict(_ai: AiDriver) -> void:
	for o: Dictionary in obs:
		var px := PackedFloat32Array(); var pd := PackedFloat32Array(); var pv := PackedFloat32Array()
		px.resize(STEPS + 1); pd.resize(STEPS + 1); pv.resize(STEPS + 1)
		var x := _x_of(o.df)
		var v: float = o.v
		var pace := v / maxf(g_prof[_k_of(x)], 1.0)
		px[0] = x; pd[0] = o.lat; pv[0] = v
		for k in range(1, STEPS + 1):
			if v >= 0.0:
				var p := g_prof[_k_of(x)]
				v = clampf(v + float(o.acc) * STEP_T, minf(float(o.v), minf(pace, 1.0) * p), maxf(pace, 1.0) * p)
			x += CarModel.POS_SCALE * v * STEP_T
			px[k] = x; pv[k] = v
			var kk := _k_of(x)
			pd[k] = clampf(lat_pred(o, k * STEP_T), g_lo[kk] - 1.0, g_hi[kk] + 1.0)
		o.px = px; o.pd = pd; o.pv = pv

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
	var d := PackedFloat32Array(); d.resize(g_n)
	for k in g_n: d[k] = ai._ref_base(float(p_i0_new + k))
	var bad := false
	for w: Dictionary in walls:
		var b := _wall_bound(w, ai._ref_base(_f))
		for k in range(_k_of(w.xa), _k_of(w.xb) + 1):
			if (d[k] + g_rj[k] - b) * float(w.s) < -0.05: bad = true; break
	for k in g_n: _vc[k] = g_prof[k]
	var c := {id = "solo", sides = {}, d = d, k = PackedFloat32Array(), i0 = p_i0_new, bad = bad, note = "wall" if bad else ""}
	_roll(c)
	return c

## The lateral a wall holds the path at (on side s of its car): room for the car where it owns the road (his); side by
## side only "not closer": never further than the path is now (the AI holds its place, it is not herded).
func _wall_bound(w: Dictionary, p0: float) -> float:
	var o: Dictionary = w.o
	var b: float = float(w.lim) + float(w.s) * (_hw + float(o.hw) + CLEAR_SIDE)
	if not w.his:
		# ... but never into the car: touching at most
		var zero: float = float(w.lim) + float(w.s) * (_hw + float(o.hw))
		b = maxf(minf(b, p0), zero) if float(w.s) > 0.0 else minf(maxf(b, p0), zero)
	return b

## A candidate: the base (hold where the line is not needed, the line from the need node on) pushed beside the walls and
## beside the cars of `cons` on their side, made drivable from (p0, m0), with its speed limit, driven ahead and scored.
func _cand(ai: AiDriver, id: String, sides: Dictionary, cons: Array, walls: Array, p0: float, m0: float) -> Dictionary:
	var n := g_n
	for k in n:
		if k >= g_need:
			var l := clampf(g_line[k], g_lo[k], g_hi[k]); _lo[k] = l; _hi[k] = l
		else:
			_lo[k] = g_lo[k]; _hi[k] = g_hi[k]
	# the line region reaches back into the free one by the move's parabola
	if g_need > 0 and g_need < n: _spread(g_need, _lo[g_need], 1.0, true); _spread(g_need, _hi[g_need], -1.0, true)
	for w: Dictionary in walls:
		_push(_k_of(w.xa), _k_of(w.xb), _wall_bound(w, p0), w.s, false)
	for c: Dictionary in cons:
		var o: Dictionary = c.o
		var s: float = c.s
		var b: float = (float(o.dmax) if s > 0.0 else float(o.dmin)) + s * (_hw + float(o.hw) + CLEAR_SIDE)
		_push(_k_of(o.xa), _k_of(o.xb), b, s, true)
	# the target: hold, pushed by the bounds; then the path follows it within the lateral budget
	var d := PackedFloat32Array(); d.resize(n)
	var t := p0
	for k in n:
		if _lo[k] > _hi[k]: var mid := (_lo[k] + _hi[k]) * 0.5; _lo[k] = mid; _hi[k] = mid
		t = clampf(t, _lo[k], _hi[k]); _tg[k] = t
	var x := p0; var m := m0
	d[0] = p0
	var tm_prev := (_tg[1] - _tg[0]) / g_seg[0] if n > 1 else 0.0
	for k in range(1, n):
		var dx := g_seg[k - 1]
		var tm := (_tg[k] - _tg[k - 1]) / dx
		var e := _tg[k - 1] - x
		var want := tm + signf(e) * minf(absf(e) / dx, sqrt(0.5 * g_a * absf(e)) / g_vp)
		var beta := maxf(g_a * dx / (g_vp * g_vp), absf(tm - tm_prev))
		m = clampf(want, m - beta, m + beta)
		x = clampf(x + m * dx, g_lo[k], g_hi[k])
		d[k] = x; tm_prev = tm
	# its curvature (as AiRacecraft.k_lat: three points, averaged) where it is off the line, else the line's own
	var kp := PackedFloat32Array(); kp.resize(n)
	var r := ai.road
	var raw := _tg                                             # reuse as scratch
	for k in n:
		if k == 0 or k == n - 1: raw[k] = NAN; continue
		raw[k] = _k3(g_pos[k - 1] + g_right[k - 1] * d[k - 1], g_pos[k] + g_right[k] * d[k], g_pos[k + 1] + g_right[k + 1] * d[k + 1])
	for k in n:
		var on_line := true
		for j in range(maxi(k - 3, 0), mini(k + 4, n)):
			if absf(d[j] - g_line[j]) > 0.02: on_line = false; break
		var nn := r.node(p_i0_new + k)
		if on_line: kp[k] = ai.curv[nn]; continue
		var sum := 0.0; var cnt := 0.0
		for j in range(maxi(k - AiDriver.CURV_SMOOTH, 1), mini(k + AiDriver.CURV_SMOOTH + 1, n - 1)):
			sum += raw[j]; cnt += 1.0
		kp[k] = sum / cnt if cnt > 0.0 else ai.curv[nn]
	# its speed limit: the driver's target, the path's own curve limit where it is tighter than the line's, the braking
	# run-up (as AiRacecraft._path_cap)
	var ab := maxf(0.8 * ai.brake_eff(maxf(g_v, 1.0)), 2.0)
	for k in range(n - 1, -1, -1):
		var nn := r.node(p_i0_new + k)
		var vl := g_prof[k]
		if absf(kp[k]) > absf(ai.curv[nn]) + 2e-4: vl = minf(vl, ai.v_curv_eff(kp[k], nn))
		if k < n - 1: vl = minf(vl, sqrt(_vc[k + 1] * _vc[k + 1] + 2.0 * ab * g_seg[k] / CarModel.POS_SCALE))
		_vc[k] = vl
	var c := {id = id, sides = sides, d = d, k = kp, i0 = p_i0_new, bad = false, note = ""}
	_roll(c)
	return c

## Raises (s > 0) or lowers the bounds to `b` over nodes ka ... kb, the tarmac's edge at most, and lets the move start
## early enough (the parabola backwards). A car's bound wins over the line's.
func _push(ka: int, kb: int, b: float, s: float, early: bool) -> void:
	for k in range(ka, kb + 1):
		if s > 0.0:
			_lo[k] = maxf(_lo[k], minf(b, g_hi[k])); _hi[k] = maxf(_hi[k], _lo[k])
		else:
			_hi[k] = minf(_hi[k], maxf(b, g_lo[k])); _lo[k] = minf(_lo[k], _hi[k])
	if early and ka > 0: _spread(ka, _lo[ka] if s > 0.0 else _hi[ka], s, false)

## Backwards from node ka: the bound `b` less the lateral way a move within the budget covers in the distance
## (a / 4 x t^2: arriving without lateral speed), until it no longer binds. `both`: only where the path is free (the
## line's region reaching back).
func _spread(ka: int, b: float, s: float, _both: bool) -> void:
	for j in range(ka - 1, -1, -1):
		var t := (g_cs[ka] - g_cs[j]) / g_vp
		var val := b - s * 0.25 * g_a * t * t
		if s > 0.0:
			if val <= _lo[j]: break
			_lo[j] = minf(val, g_hi[j]); _hi[j] = maxf(_hi[j], _lo[j])
		else:
			if val >= _hi[j]: break
			_hi[j] = maxf(val, g_lo[j]); _lo[j] = minf(_lo[j], _hi[j])

## Drives candidate c ahead: the AI a point on its path (c.d) under the speed limit _vc, the follow speed behind a car
## in its way and the yield beside one that owns the road; the others as predicted. Sets prog, move, score, way.
func _roll(c: Dictionary) -> void:
	var d: PackedFloat32Array = c.d
	var x := g_xm; var v := g_v
	var k := 0
	var move := 0.0; var way := ""; var touch := 0.0
	var a := maxf(FOLLOW_BRAKE * g_brk, 1.0)
	var dprev := d[0]
	_back.resize(obs.size()); _back.fill(0.0)
	for st in range(1, STEPS + 1):
		while k < g_n - 2 and g_cs[k + 1] <= x: k += 1
		var u := clampf((x - g_cs[k]) / g_seg[k], 0.0, 1.0)
		var k1 := mini(k + 1, g_n - 1)
		var dm := lerpf(d[k] + g_rj[k], d[k1] + g_rj[k1], u)
		var vmax := lerpf(_vc[k], _vc[mini(k + 1, g_n - 1)], u)
		for oi in obs.size():
			var o: Dictionary = obs[oi]
			var px: PackedFloat32Array = o.px
			var pv: PackedFloat32Array = o.pv
			var rel := px[st - 1] - _back[oi] - x
			var l: float = _hl + o.hl
			if rel <= -l: continue                               # behind
			var pd: PackedFloat32Array = o.pd
			if rel + o.hl < 0.0:
				# the AI owns the road: the car drops back (as the AI would: below its speed by YIELD_DV); while it is still
				# beside, a path across it is a hit
				_back[oi] += CarModel.POS_SCALE * maxf(pv[st - 1] - v + YIELD_DV, 0.0) * STEP_T
				touch = maxf(touch, _hw + float(o.hw) - absf(pd[st - 1] - dm))
				continue
			if rel >= l:
				var kq := _k_of(x + rel - l)
				if absf(pd[st - 1] - d[kq] - g_rj[kq]) - _hw - o.hw >= 0.0: continue
				var fs := follow_speed(pv[st - 1], rel - l, a)
				if fs < vmax:
					vmax = fs
					if way == "": way = "follow"
			else:
				var over: float = _hw + float(o.hw) - absf(pd[st - 1] - dm)
				if over <= 0.0: continue
				if _hl < rel:
					vmax = minf(vmax, pv[st - 1] - YIELD_DV)       # its road: drop back
					if way == "": way = "yield"
				else: touch = maxf(touch, over)                    # side by side: hold; the overlap is the path's price
		v = minf(v + _accel(v) * STEP_T, vmax) if vmax >= v else maxf(maxf(vmax, v - g_brk * STEP_T), 0.0)
		x += CarModel.POS_SCALE * v * STEP_T / (1.0 + g_kr[k] * dm)
		move += absf(dm - dprev); dprev = dm
	c.prog = x - g_xm; c.move = move; c.way = way; c.touch = touch; c.v_end = v
	c.score = float(c.prog) - COST_OFFLINE * move - COST_CONTACT * touch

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
## curvature difference line - path], as AiRacecraft.shift_at.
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
			("impossible (%s)" % c.note) if c.bad else "%6.1f m  (progress %.1f, across %.1f%s)" % [c.score, c.prog, c.move,
			(", " + str(c.way)) if str(c.way) != "" else ""]]
	return s

## The last decision as a log line (main.gd '#cand').
func cand_line() -> String:
	var s := "run=%s best=%s margin=%.2f" % [cand_run, cand_best, cand_margin]
	for c: Dictionary in cands:
		s += " | %s " % str(c.id)
		s += ("impossible=%s" % c.note) if c.bad else "score=%.2f progress=%.2f across=%.2f v_end=%.1f%s%s" % [c.score, c.prog,
			c.move, c.v_end, (" way=" + str(c.way)) if str(c.way) != "" else "", (" overlap=%.2f" % c.touch) if float(c.touch) > 0.0 else ""]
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
	_pp = {"dk": {}}; run_sides.clear(); plan = Plan.SIDE; ai.lz_on = false
