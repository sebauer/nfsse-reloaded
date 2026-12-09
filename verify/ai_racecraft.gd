extends SceneTree
# Headless check of the AI's racecraft (ai_racecraft.gd, docs/AI_DRIVER.md "Racecraft"): the AI (Viper, strength 0.85)
# with scripted other cars on AL1. A scripted car is a CarModel moved kinematically along the road (fractional node,
# lateral m right of the node line, speed; the position advances 1.25 x v like every car, 0x41241), so the AI and the
# collisions see it like any car. Ticks as main.gd's lockstep: the scripted cars, the AI, then CarCollision.step (the
# AI's contact() for its contacts). The AI first drives SETTLE_TICKS alone from its place on the line, then the
# scripted cars appear relative to it.
#   a  straight   a car on the AI's line at 30 m/s ahead on the straight (nodes 230 ...): the AI passes, 0 contacts
#   b  corner     a car on the AI's line at 30 m/s just before the right-hander at node 1055: passes or waits, 0 contacts
#   c  narrow     two cars side by side at 25 m/s on the 10 m road (nodes 390 ...), no room beside them: the AI follows
#                 tight (bumper gap at the end FOLLOW_GAP_MIN ... FOLLOW_GAP_MAX m; before 2026-12-08 it kept 4 m + 0.5 s
#                 = 16.5 m), no full stop, 0 contacts
#   d  alongside  a car held beside the AI (right of it, 0.9 m between the sides) where the line swings to the right
#                 (nodes 20 ... 80): the AI does not steer into it (gap between the sides >= SIDE_GAP_MIN), 0 contacts
#   e  horn       the player's car (and a car beside it, both HORN_LAT from the middle: no room) 2 m in front of the AI, both slowing from its speed to
#                 70 % of it, from HORN_PULL_T s on pulling away at HORN_PULL_A: the AI honks while close (honk lengths
#                 5 ... 19 ticks, a new one only when the last has ended, checks every 4 ticks; the last honk of a series
#                 may be cut), series of at most HORN_BURST s with at least HORN_COOLDOWN s between them (two series:
#                 close for longer than burst + cooldown), none once the gap is open (last HORN_QUIET s); the same with a
#                 car that is not a player: no honk
#   f  defend     a faster car 15 m behind before the right-hander at node 1055 (it follows the AI's line, brakes for the
#                 AI): defend on: the AI moves to the inside once (one defend, inside shift >= DEF_SHIFT_MIN m, at most
#                 DEF_REVERSALS direction changes of the steering reference against the line (REV_HYST) up to DEF_END), 0 contacts; defend off: no
#                 move, the same path as without the other car (OFF_SAME)
#   w  wiring     an Opponent set up as main.gd does (race_cars, humans, prepare()): rc.others = the player's car,
#                 rc.players = the human (the earlier bug: only this check filled rc.others, the game's AI ignored the player)
#   g  straight   a car 50 m ahead on the AI's racing line (nodes 229 ...) brakes from the AI's speed at STOP_DECEL
#                 towards a standstill where the line crosses the middle of the road (about node 316): the AI passes,
#                 its speed stays above STOP_VMIN of its start speed (before: stale pass target, followed to a stop)
#   h  standing   a car standing in the middle of the road (node 512) 275 m ahead, the AI at 63 m/s: passes, no braking
#   i  corner     as g from node 1029, just before the corners at 1055 ... 1090 (reference speed: the lower of the
#                 start speed and the AI's own minimum there without the other car)
#   Every car of g / h / i: passed, 0 contacts; i (the car swerves into the AI's side as the AI passes it, owner's
#   squeeze rules 2026-12-08): light contacts allowed (impulse below AiDriver.CONTACT_LIGHT_J, no crash) and no squeeze
#   lift / brake while the AI is ahead (its front bumper ahead of the car's centre).
#   j  cut-in     the AI passes a slower car (36 m/s, on the AI's line, AL1 straight from node 220); when the AI would
#                 reach it within dt + the move time, the car moves into the AI's pass target (smoothstep, at most
#                 CUT_ACCEL across, at least CUT_T) and is there dt = 1.0 / 0.6 / 0.3 s before the AI reaches it: the AI
#                 takes another gap, passed, 0 contacts; for dt > CUT_HARD its speed from the cut on stays above CUT_VMIN
#                 of its speed at the cut (or its own minimum without the car over the same ticks)
#   k  cut-in     the same before the right-hander at node 1055 (car at 42 m/s from node 1020, at most CUT_SHARE of the
#                 AI's profile, so it slows for the corners too)
#   l  squeeze    a car beside on the right (0.9 m between the sides, AL1 straight from node 214, the AI's line at the
#                 left edge of the usable range) moves slowly across (SQ_VLAT) until it takes SQ_OVER m of the AI's place at
#                 the edge of the tarmac (AiDriver.EDGE_MARGIN from the verge) and stays level (its speed the AI's, at least
#                 the start speed): level = the AI ahead (its front ahead of the car's centre): it holds its track at the
#                 edge on the throttle (light contacts allowed: owner's rules), no lift, no brake, keeps its speed (v min
#                 >= SQ_VKEEP of the start), never on the shoulder, no crash
#   m  cut-in     a car beside on the right, its centre SQM_AHEAD m ahead (the AI behind), cuts across fast (smoothstep
#                 over SQM_T s, peak about 4 m/s) until it takes SQM_OVER m of the AI's place at the edge: strong, the AI
#                 lifts and at most the minimal impulse (brake pedal <= AiRacecraft.SQUEEZE_BRAKE, v min >= start -
#                 SQUEEZE_LOSS), light contacts allowed, never on the shoulder, no crash. Mirrored: the car level
#                 (SQM_BEHIND, the AI ahead), the same fast move but taking only SQ_OVER (a scripted car cannot be pushed
#                 back): the AI holds the throttle as in l
#   n  cut-in     a car beside the AI's line, its rear N_GAP m ahead of the AI's front, cuts across in N_T s until it
#                 overlaps the AI's lane by N_OVER m (AL1 straight from node 220), N_DV faster than the AI: the AI never
#                 brakes and the follow cap never asks for less than its speed (owner 2026-12-08: no braking without a
#                 collision threat); N_DV slower: the AI, held up behind it after the cut, passes it (2026-12-08: held up
#                 = a gap every tick, no PASS_DV; from d48d608 until then it followed to the end); 0 contacts
#   o  pulls away a car on the AI's line PULL_GAP m ahead on the AL1 straight (from node 220), always at least PULL_DV0
#                 m/s faster than the AI, its speed rising by PULL_A m/s^2 (the AI's profile there is its top speed, so the
#                 car is "slower than the profile" all the time): the AI plans no pass (2026-12-08: a pass needs closing),
#                 stays within PULL_LAT m of its path (the line, or the side the lazy line holds), never brakes, 0 contacts
#   p  defend     CZR1 (default strength) on AL1 from node P_NODE; a car follows P_GAP m behind (centre to centre) at
#                 the AI's speed in the AI's lane (it counts as an attacker: DEF_GAP_T) through the right-hander at 630
#                 and the left crest corner at 654 ... 662 (until P_END). Owner's rule (2026-12-08): defending such a
#                 follower costs nothing: the AI's speed at 630 and at P_END within P_DV of its run alone, its brake at
#                 the crest corner (P_CREST) no more than alone (+ P_BRK), no racecraft speed cap from a plan's path
#                 there, at most one defend move per corner (until 2026-12-08: 36 vs 46.8 m/s at 630, brake 29 at the
#                 crest, 6 moves, one to +8.4 m); and (since the defence is the racing line shifted to the inside,
#                 2026-12-08) at least one defend move: a small door-closing offset that costs nothing; 0 contacts,
#                 walls / shoulder no more than alone (CZR1 alone touches the verge at the crest corner: 1 wall tick,
#                 28 shoulder ticks); no racecraft speed cap while defending (owner 2026-12-08: a defence costs speed
#                 only through harder steering, never by the pedals). Fast attacker: from P_ATT_NODE a car P_ATT_GAP m
#                 (bumper) behind, P_ATT_DV faster (as f: 8 m behind in the AI's lane it drops back, beside it keeps
#                 clear) before the right-hander at 1060: the AI defends it (one move per corner, the grip use within
#                 the budget, which is above the strength), no racecraft cap while defending, the brake where it defends
#                 no more than alone (+ P_BRK; it brakes there alone too), the speed loss there against its run alone
#                 printed; 0 contacts. Until 2026-12-08 (bfc0576) the scenario started at 1062 before the left-hander at
#                 1089: no offset there fits the grip budget (the line trail-brakes into it at u ~0.9), so no defence.
#                 Both print the decisions per corner (apex: offset, or cost / inside / nose).
#   q  AL2 mid    CZR1 (default strength) on AL2 (10 m road, many corners); a car holds the middle of the road (variant:
#                 Q_LAT_OFF m right of it) from node Q_NODE, Q_DV below the AI's profile at its place (2026-12-08, owner: the
#                 AI stayed behind him in the middle of AL2 although it could squeeze by; the pass target was a constant
#                 lateral, its path cap dropped the AI to the car's speed in the corners and it switched sides 3 times).
#                 Expect: passed within Q_PASS_T s of the car's appearance, at most Q_SWITCH side changes, no racecraft path
#                 cap below the car's speed + Q_CAP_DV while near it, 0 contacts, no shoulder / wall / recovery. From node
#                 300 again since the margin rule adds the AI's expected tracking error (AiRacecraft.ERR_GRIP, 2026-12-08);
#                 at 320 the pass through the S-bend 384 ... 393 still touches the car (known limit). --qnode= / --qlat=:
#                 another start node / only this lateral (exploration)
#   r  gap opens  two cars abreast (as c: no room beside them) R_GAP m ahead on the AL1 10 m road (from node R_NODE),
#                 at the AI's start speed R_V (not PASS_DV slower than the AI: only being held up behind them triggers
#                 the pass); after R_T0 s they drift R_SHIFT m across together within R_DRIFT s, which opens a tight gap
#                 on the other side (owner 2026-12-08: always look for a gap when held up, react at once). Expect: the
#                 pass starts at most R_REACT s after the gap is open (the AI's place beside the near car within the
#                 usable range, PASS_MARGIN to it), the AI past that car within R_PAST s, 0 contacts
#   s  inside     a car appears S_AHEAD m ahead of the AI before the left-hander at AL1 655 ... 679 (15 m road, 145 m long:
#                 longer than LONG_CORNER, so the outside is the preferred side) on the inside line (the AI's line S_IN m
#                 to the left, at most to the usable range's edge), S_DV below the AI's profile (the AI a bit faster), out
#                 of the corner speeding up at S_ACC at most, from the corner's end holding its lateral (owner 2026-12-08:
#                 the AI planned its pass around the outside, longer and slower). Expect: no pass plan on the outside
#                 before the corner's end whose path speed (the profile and its curve limit) is below the car's (the
#                 profile - S_DV) anywhere in the corner, no racecraft path cap below the AI's speed in the corner, passed
#                 (10 m ahead) after the corner and before node S_PASS_NODE, 0 contacts, no shoulder / wall / recovery
#   Options for j / k (exploration): --vp= car speed, --at= its start (node), --beside= m beside the AI's line instead of
#   on it (it cuts into the AI's line), --cutt= / --cuta= move time / lateral acceleration limit.
# Scripted cars head along their own path (a lateral move shows in their velocity, as a driven car's would).
# Everywhere: no NaN, no wall ticks, no recovery, never on the shoulder; 0 contacts except i / l / m (light ones). --check: PASS / FAIL with the values.
#   Godot --headless --path . -s res://verify/ai_racecraft.gd -- [--check] [--trace] [--case=a|b|c|d|e|f|w|g|h|i|j|k|l|m|n|o|p|q|r|s]
const SETTLE_TICKS := 60
const FOLLOW_GAP_MIN := 0.2
const FOLLOW_GAP_MAX := 3.0
const SIDE_GAP_MIN := 0.3
const HORN_QUIET := 2.0
const HORN_PULL_T := 9.5           # e: s: the cars ahead pull away from here on ...
const HORN_PULL_A := 8.0           # ... at this many m/s^2 (kinematic)
const HORN_LAT := 1.8              # e: m from the middle of the road of the two cars abreast (as c: no room beside them)
const DEF_SHIFT_MIN := 1.0
const DEF_REVERSALS := 2
const REV_HYST := 0.5              # m: a lateral move against the line counts from this size on
const DEF_END := 1075              # f runs until the AI reaches this node (past the apex, about 1060)
const OFF_SAME := 0.01
const STOP_DECEL := 3.0            # m/s^2: g / i: the car ahead brakes to a standstill with this
const STOP_VMIN := 0.6             # g / h / i: the AI's speed stays above this share of its speed at the start ...
const CUT_DT := [1.0, 0.6, 0.3]    # j / k: the car is in the AI's pass lane this many s before the AI reaches it ...
const CUT_T := 1.0                 # ... after a move over at least this many s (smoothstep; peak 6 x move / time^2 m/s^2) ...
const CUT_ACCEL := 15.0            # ... but at most this lateral acceleration (m/s^2, smoothstep peak; a car at its grip)
const CUT_BESIDE := 0.0            # ... from this many m beside the AI's line (its path clear until then)
const CUT_SHARE := 0.9             # j / k: the car drives at most this share of the AI's speed profile (slower in corners)
const CUT_VMIN := 0.9              # j / k: the AI's speed stays above this share of its speed at the cut (1.0 / 0.6 s)
const CUT_HARD := 0.5              # s: a cut this close or closer (dt) only needs 0 contacts (the speed may be lost)
const SQ_VLAT := 0.5               # l: m/s across the slow squeeze
const SQ_OVER := 0.2               # l: m of the AI's place at the tarmac's edge it takes in the end
const SQ_VKEEP := 0.97             # l: the AI's speed stays above this share of its start speed (no dropping back)
const SQM_AHEAD := 4.0             # m: m's car this far ahead (centre to centre; 0.5 m of the cars' lengths overlap): the
                                   # AI's front (half length 2.26 m) behind its centre
const SQM_BEHIND := 0.0            # m: the mirrored m: level (the AI's front ahead of the car's centre)
const SQM_T := 0.8                 # s: m's move across ...
const SQM_OVER := 1.0              # ... until it takes this many m of the AI's place at the tarmac's edge
const N_GAP := 2.0                 # n: m bumper gap ahead of the AI when the car starts its move across ...
const N_T := 1.0                   # ... over this many s (smoothstep) ...
const N_OVER := 0.4                # ... until it overlaps the AI's lane (its line) by this many m
const N_DV := 3.0                  # n: m/s faster (slower) than the AI at the start, constant
const PULL_GAP := 15.0             # o: m bumper gap ahead at the start (within the pass trigger) ...
const PULL_DV0 := 2.0              # ... the car at least this many m/s faster than the AI ...
const PULL_A := 1.0                # ... its speed rising by this many m/s^2
const PULL_LAT := 0.3              # o: m the AI may be off its path
const PULL_SECONDS := 10.0
const P_NODE := 520                # p: the AI's start (node; at its profile speed, settled alone)
const P_GAP := 10.0                # p: the follower this many m behind (centre to centre), at the AI's speed and lateral
const P_END := 690                 # p: until the AI reaches this node
const P_AT := 630                  # p: the right-hander's apex region: speed compared here ...
const P_DV := 0.5                  # ... and at P_END: at most this much below the AI's run alone
const P_CREST := [636, 666]        # p: the crest corner: the brake pedal no more than alone + P_BRK
const P_BRK := 5
const P_RECOMMIT := 3.0            # p: a defend move starting less than this many nodes past the last one's apex: a re-commit
const P_ATT_NODE := 990            # p: fast attacker: the AI's start ...
const P_ATT_GAP := 28.0            # ... the attacker this many m behind (bumper gap) ...
const P_ATT_DV := 4.0              # ... and this many m/s faster
const P_ATT_END := 1075
const Q_NODE := 300                # q: AL2, the car appears here (the AI Q_BEHIND nodes behind it; the owner's scenario;
                                   # 320 from e03b5bb until the margin rule's ERR_GRIP, 2026-12-08) ...
const Q_BEHIND := 12               # (driven from the grid alone, about 30 m behind the car when it appears) ...
const Q_LAT := 0.0                 # ... at this lateral from the middle of the 10 m road ...
const Q_LAT_OFF := 1.0             # ... (variant: slightly off-centre)
const Q_DV := 3.0                  # ... this many m/s below the AI's speed profile at its place (at most the AI's speed - this)
const Q_PASS_T := 12.5             # s: passed (10 m behind the AI) within this from the car's appearance (from node 300 with
                                   # ERR_GRIP, 2026-12-08: 11.5 / 12.0 s; from 320: before the pass path 12.1 / 13.6 s, then 11.3 / 11.0)
const Q_SWITCH := 1                # at most this many changes of the pass's side
const Q_CAP_DV := 1.0              # a racecraft path cap below the car's speed + this while near it: capped down to its speed
const S_FROM := 590                # s: the AI's start (AL1, at its profile speed, settled alone) ...
const S_NODE := 642                # ... the car appears here (just before the left-hander at 655 ... 679, 15 m road), ...
const S_AHEAD := 12.0              # ... this many m ahead of the AI (centre to centre) ...
const S_IN := 1.0                  # ... on the inside line: the AI's line this many m towards the corner's inside (left),
                                   # at most to the usable range's edge ...
const S_DV := 2.0                  # ... this many m/s below the AI's profile at its place (the AI a bit faster) ...
const S_ACC := 0.5                 # ... speeding up at most this many m/s^2 (out of the corner the AI is clearly faster);
                                   # from the corner's end on it holds its lateral
const S_C0 := 645                  # s: the corner (from its braking zone) ...
const S_C1 := 679                  # ... to its end
const S_PASS_NODE := 740           # s: passed (10 m ahead) before the AI reaches this node (the exit straight 672 ... 730)
const R_NODE := 380                # r: the AI's start (AL1 10 m road; at R_V0, settled alone) ...
const R_V0 := 40.0
const R_GAP := 10.0                # ... two cars abreast this far ahead (bumper gap) ...
const R_LAT := 1.8                 # ... at +- this from the middle of the road (as c: no room beside them) ...
const R_V := 40.0                  # ... at this speed (the AI's start speed: no PASS_DV slower), constant
const R_T0 := 4.0                  # s: then they drift together ...
const R_SHIFT := 1.25              # ... this many m across (+ = right: the gap opens on the left, the far side from the AI's line) ...
const R_DRIFT := 1.0               # ... over this many s (smoothstep), opening a tight gap on the other side
const R_REACT := 0.5               # s: the pass must start at most this long after the gap is open
const R_PAST := 8.0                # s: past the near car (its centre behind the AI's) within this after the gap is open

var pbs: Dictionary
var road: TrackRoad
var trace := false
var cut_vp := 0.0                  # --vp=: j / k with this speed of the car instead (exploration)
var cut_t := CUT_T                 # --cutt=: j / k with this move time instead
var cut_at := 0.0                  # --at=: j / k with the car starting here instead
var cut_accel := CUT_ACCEL         # --cuta=: j / k with this lateral acceleration limit of the car's move instead
var cut_beside := CUT_BESIDE       # --beside=: j / k with the car this far beside the AI's line (0: on it)
var q_node := Q_NODE               # --qnode=: q with the car appearing at this node instead (exploration)
var q_lats: Array = [Q_LAT, Q_LAT_OFF]   # --qlat=: q with only this lateral from the middle

## A scripted car: kinematic along the road.
class Puppet:
	var car := CarModel.new()
	var road: TrackRoad
	var f := 0.0                   # fractional node (node + along / node spacing)
	var lat := 0.0                 # m right of the node line
	var v := 0.0                   # m/s
	var p_last := Vector2.ZERO     # its own scripted place on the last tick (a contact's push on car.pos is not its move)
	func _init(pbs: Dictionary, r: TrackRoad, f0: float, lat0: float, v0: float) -> void:
		road = r; f = f0; lat = lat0; v = v0
		car.load_pbs(pbs); car.set_track(r); car.driver = true
		place(true)
	func place(first := false) -> void:
		var i := int(floorf(f)); var u := f - floorf(f)
		var a := road.pos[road.node(i)]; var b := road.pos[road.node(i + 1)]
		var h0 := road.heading[road.node(i)]
		var h := h0 + wrapf(road.heading[road.node(i + 1)] - h0, -PI, PI) * u
		var p := Vector2(lerpf(a.x, b.x, u), lerpf(a.z, b.z, u)) + Vector2(-cos(h), sin(h)) * lat
		# heading along its own path (a lateral move shows in its velocity, as a driven car's would)
		if not first and p.distance_to(p_last) > 0.01: h = atan2(p.x - p_last.x, p.y - p_last.y)
		p_last = p
		car.prev_pos = car.pos; car.prev_heading = car.heading; car.prev_height = car.height
		car.pos = p; car.heading = h
		car.segment = road.nearest_segment(p) if first else car.segment
		car.place_on_road()
		car.set_speed(v)
		if first: car.prev_pos = car.pos; car.prev_heading = car.heading; car.prev_height = car.height
	func step() -> void:
		var i := int(floorf(f))
		var seg := road.pos[road.node(i)].distance_to(road.pos[road.node(i + 1)])
		f += 1.25 * v / CarModel.TICK / maxf(seg, 0.1)
		place()

func _init() -> void:
	pbs = JSON.parse_string(FileAccess.get_file_as_string("res://cars/DVIPER.json"))
	road = TrackRoad.load_json("res://tracks/AL1/AL1_road.json")
	var args := OS.get_cmdline_user_args()
	trace = args.has("--trace")
	var ok := road != null
	var only := ""
	for a in args:
		if a.begins_with("--case="): only = a.substr(7)
		if a.begins_with("--vp="): cut_vp = float(a.substr(5))
		if a.begins_with("--cutt="): cut_t = float(a.substr(7))
		if a.begins_with("--at="): cut_at = float(a.substr(5))
		if a.begins_with("--beside="): cut_beside = float(a.substr(9))
		if a.begins_with("--cuta="): cut_accel = float(a.substr(7))
		if a.begins_with("--qnode="): q_node = int(a.substr(8))
		if a.begins_with("--qlat="): q_lats = [float(a.substr(7))]
	if not ok: print("ai_racecraft: tracks/AL1 missing")
	else:
		if only in ["", "a"]: ok = _straight() and ok
		if only in ["", "b"]: ok = _corner() and ok
		if only in ["", "c"]: ok = _narrow() and ok
		if only in ["", "d"]: ok = _alongside() and ok
		if only in ["", "e"]: ok = _horn(true) and ok
		if only in ["", "e"]: ok = _horn(false) and ok
		if only in ["", "f"]: ok = _defend(true) and ok
		if only in ["", "f"]: ok = _defend(false) and ok
		if only in ["", "w"]: ok = _wiring() and ok
		if only in ["", "g"]: ok = _stop_ahead("g straight", 200, 50.0, 50.0, STOP_DECEL, true) and ok
		if only in ["", "h"]: ok = _stop_ahead("h standing", 440, 60.0, 275.0, -1.0, false) and ok
		if only in ["", "i"]: ok = _stop_ahead("i corner", 1000, 50.0, 50.0, STOP_DECEL, true, true) and ok
		for dt in CUT_DT:
			if only in ["", "j"]: ok = _cut_in("j straight", 220, 45.0, -60.0, 36.0, cut_beside, dt) and ok
		for dt in CUT_DT:
			if only in ["", "k"]: ok = _cut_in("k corner", 985, 65.0, 1020.0, 42.0, cut_beside, dt) and ok
		if only in ["", "l"]: ok = _squeeze(false) and ok
		if only in ["", "m"]: ok = _squeeze(true) and ok
		if only in ["", "m"]: ok = _squeeze(true, SQM_BEHIND) and ok
		if only in ["", "n"]: ok = _cut_front(N_DV) and ok
		if only in ["", "n"]: ok = _cut_front(-N_DV) and ok
		if only in ["", "o"]: ok = _pull_away() and ok
		if only in ["", "p"]: ok = _crest_follow() and ok
		if only in ["", "p"]: ok = _crest_attack() and ok
		for ql in q_lats:
			if only in ["", "q"]: ok = _al2_mid(ql) and ok
		if only in ["", "r"]: ok = _gap_opens() and ok
		if only in ["", "s"]: ok = _inside_corner() and ok
	if args.has("--check"):
		print("ai_racecraft: %s (expect a: pass on the straight, b: pass or wait before a corner, c: follow two cars abreast tight, no stop, d: no steering into a car alongside, e: honk behind the player only, lengths 5..19 ticks, one at a time, series <= 2.5 s at least 6 s apart, quiet once they pull away, f: defend once to the inside, no weaving, off = on the line, w: Opponent.prepare gives the AI the player's car, g / h / i: around a braking / standing car, speed kept above 60 %%, j / k: a car moving into the pass lane 1.0 / 0.6 / 0.3 s before: another gap, speed kept above 90 %% (1.0 / 0.6 s), i: light contacts allowed, no squeeze lift / brake while ahead, l: squeezed slowly against the verge, level (ahead): holds the edge on the throttle, light contacts only, speed kept, m: a fast cut-in beside, the AI behind: lift and at most the minimal impulse, speed lost <= SQUEEZE_LOSS; ahead: throttle held, n: a car cutting in just ahead: faster: no braking, slower: passed, o: behind a car pulling away: no pass, on its path, p: a follower gets a defence that costs nothing (at least one move, speed as alone, no racecraft braking, at most one move per corner), a fast attacker is defended within the grip budget; no racecraft cap while defending, brake as alone, q: a car in the middle of AL2 passed within Q_PASS_T s, at most one side change, no path cap below its speed, r: held behind two cars abreast, a gap opens: the pass starts within R_REACT s, past without contact, s: a car on the inside of a corner, the AI a bit faster: no outside pass that loses speed there, no path cap, passed on the exit; 0 contacts (i / l / m: light ones allowed, no crash), never on the shoulder, no NaN, no walls, no recovery)" % ("PASS" if ok else "FAIL"))
		quit(0 if ok else 1)
		return
	quit()

## The AI on its line at `node` with speed v0, driven SETTLE_TICKS alone.
func _ai(node: int, v0: float, defend := true, car_pbs := {}, strength := 0.85) -> AiDriver:
	var car := CarModel.new()
	car.load_pbs(pbs if car_pbs.is_empty() else car_pbs); car.set_track(road)
	Opponent.grid(car, road, 0.5)
	var ai := AiDriver.new()
	ai.setup(car, road, strength)
	ai.start_here()
	car.start_in_gear = true; car.reset(); car.start_in_gear = false
	var s := road.start(node, ai.line_off[node])
	car.heading = s.heading; car.segment = s.segment; car.pos = s.pos
	car.place_on_road()
	car.prev_pos = car.pos; car.prev_heading = car.heading; car.prev_height = car.height
	car.set_speed(v0)
	ai.restart()
	ai.rc.defend = defend
	for _t in SETTLE_TICKS: ai.tick()
	return ai

class Run:
	var ticks := 0
	var contacts := 0
	var walls := 0
	var nan := false
	var vmin := INF
	var side_gap := INF            # smallest gap between the sides while the bumpers overlap
	var bump_gap := INF            # smallest bumper gap to a car ahead in the AI's lane
	var shoulder := 0              # ticks with the AI on the shoulder (CarModel.surface != 0)
	var crashes := 0               # crash-mode hits (CarCollision.CRASH_IMPULSE)
	var j_max := 0.0               # largest contact impulse on the AI
	var brk_max := 0               # largest brake pedal of the AI
	var sq_ahead := 0              # ticks the squeeze lifted / braked while the AI's front was ahead of every car beside's centre

## One tick of everything; `script` (Callable(t)) sets the scripted cars' speed / lateral before they move.
func _tick(ai: AiDriver, pups: Array, col: CarCollision, run: Run) -> void:
	for p: Puppet in pups: p.step()
	ai.tick()
	var cars: Array = [ai.car]
	for p: Puppet in pups: cars.append(p.car)
	var before := col.contacts
	col.step(cars)
	for e: Dictionary in col.last_events:
		if e.a == ai.car or e.b == ai.car: ai.contact(e.j)
	run.contacts += col.contacts - before
	for e: Dictionary in col.last_events:
		if e.a == ai.car or e.b == ai.car:
			run.j_max = maxf(run.j_max, e.j)
			if e.crash: run.crashes += 1
	run.ticks += 1
	var c := ai.car
	if c.wall_side != 0: run.walls += 1
	if c.surface != 0: run.shoulder += 1
	run.brk_max = maxi(run.brk_max, c.brake_pos)
	for x: float in [c.pos.x, c.pos.y, c.v_long, c.heading, c.height, c.steer]:
		if not is_finite(x): run.nan = true
	if c.on_ground: run.vmin = minf(run.vmin, c.v_long)
	var my := road.lateral(c.segment, c.pos)
	# owner's rule (2026-12-08): ahead (the AI's front bumper ahead of the other car's centre) no lift, no brake
	if ai.rc.why.begins_with("squeezed: lift") or ai.rc.why.begins_with("squeezed: brake"):
		var ahead := true
		for p: Puppet in pups:
			var dp := _d(ai, p)
			if absf(dp) < c.crash.half.z + p.car.crash.half.z + AiRacecraft.SIDE_LONG and dp >= ai.rc._hl: ahead = false
		if ahead: run.sq_ahead += 1
	for p: Puppet in pups:
		var d := AiRacecraft._dist(ai, ai.car_f(), ai.node_f(p.car))
		var hl := c.crash.half.z + p.car.crash.half.z
		var lg := absf(my - road.lateral(p.car.segment, p.car.pos)) - c.crash.half.x - p.car.crash.half.x
		if absf(d) < hl: run.side_gap = minf(run.side_gap, lg)
		elif d > 0.0 and lg < 0.0: run.bump_gap = minf(run.bump_gap, d - hl)
	if trace and (run.ticks % 5 == 0 or c.brake_pos > 0):
		var ps := ""
		for p: Puppet in pups: ps += " | d %5.1f lat %5.2f v %4.1f" % [AiRacecraft._dist(ai, ai.car_f(), ai.node_f(p.car)), road.lateral(p.car.segment, p.car.pos), p.v]
		print("    t %5.1f seg %4d v %5.1f brk %3d lat %5.2f line %5.2f err %+5.2f kff %+.4f c %d%s  %s" % [run.ticks / 30.0, c.segment, c.v_long, c.brake_pos, my,
			AiRacecraft._line_at(ai, ai.car_f()), float(ai.dbg.get("err", 0.0)), float(ai.dbg.get("kff", 0.0)), run.contacts, ps, ai.rc.text()])

func _common(ai: AiDriver, run: Run) -> bool:
	return run.contacts == 0 and _common_light(ai, run)

## As _common, but light contacts allowed (impulse below AiDriver.CONTACT_LIGHT_J, no crash), and no squeeze lift / brake
## while the AI is ahead.
func _common_light(ai: AiDriver, run: Run) -> bool:
	return run.j_max < AiDriver.CONTACT_LIGHT_J and run.crashes == 0 and run.sq_ahead == 0 and not run.nan \
		and run.walls == 0 and ai.recoveries == 0 and run.shoulder == 0

func _flags(ai: AiDriver, run: Run) -> String:
	return "contacts %d, wall ticks %d, shoulder ticks %d, recoveries %d, NaN %s" % [run.contacts, run.walls, run.shoulder,
		ai.recoveries, run.nan]

## d (m, + = puppet ahead) of a puppet from the AI.
func _d(ai: AiDriver, p: Puppet) -> float:
	return AiRacecraft._dist(ai, ai.car_f(), ai.node_f(p.car))

func _start(ai: AiDriver, pups: Array) -> void:
	for p: Puppet in pups: ai.rc.others.append(p.car)

## a: a slower car on the AI's line ahead on the straight.
func _straight() -> bool:
	var ai := _ai(220, 45.0)
	var f0 := ai.car_f() + 60.0 / 6.0
	var p := Puppet.new(pbs, road, f0, AiRacecraft._line_at(ai, f0), 30.0)
	_start(ai, [p])
	var col := CarCollision.new(); var run := Run.new()
	var t_pass := -1.0; var lat_max := 0.0
	while run.ticks < 30 * 25:
		p.lat = AiRacecraft._line_at(ai, p.f)
		_tick(ai, [p], col, run)
		lat_max = maxf(lat_max, absf(road.lateral(ai.car.segment, ai.car.pos) - ai.line_off[road.node(ai.car.segment)]))
		if t_pass < 0.0 and _d(ai, p) < -10.0: t_pass = run.ticks / 30.0
		if t_pass > 0.0 and run.ticks / 30.0 > t_pass + 4.0: break
	var ok := t_pass > 0.0 and _common(ai, run)
	print("a straight AL1 (car 60 m ahead at 30 m/s on the AI's line): passed after %.1f s, side gap min %.2f m, AI v min %.1f m/s, off the line max %.1f m, passes %d, moves %d, %s: %s" % [
		t_pass, run.side_gap, run.vmin, lat_max, ai.rc.passes, ai.rc.moves, _flags(ai, run), "ok" if ok else "FAIL"])
	return ok

## b: a slower car on the AI's line just before the right-hander at node 1055 (10 m road).
func _corner() -> bool:
	var ai := _ai(985, 65.0)
	var f0 := 1030.0
	var p := Puppet.new(pbs, road, f0, AiRacecraft._line_at(ai, f0), 30.0)
	_start(ai, [p])
	var col := CarCollision.new(); var run := Run.new()
	var t_pass := -1.0; var n_pass := -1
	while run.ticks < 30 * 20 and ai.car.segment < 1180:
		p.lat = AiRacecraft._line_at(ai, p.f)
		_tick(ai, [p], col, run)
		if t_pass < 0.0 and _d(ai, p) < -10.0: t_pass = run.ticks / 30.0; n_pass = ai.car.segment
	var what := ("passed after %.1f s (10 m ahead at node %d)" % [t_pass, n_pass]) if t_pass > 0.0 else "waited behind"
	var ok := _common(ai, run) and (t_pass > 0.0 or run.bump_gap > 0.0)
	print("b corner AL1 1055 (car at 30 m/s on the AI's line from node 1030): %s, bumper gap min %.1f m, side gap min %.2f m, AI v min %.1f m/s, passes %d, %s: %s" % [
		what, run.bump_gap, run.side_gap, run.vmin, ai.rc.passes, _flags(ai, run), "ok" if ok else "FAIL"])
	return ok

## c: two cars side by side, no room to pass on the 10 m road.
func _narrow() -> bool:
	var ai := _ai(380, 40.0)
	var f0 := ai.car_f() + 70.0 / 6.0
	var p1 := Puppet.new(pbs, road, f0, -1.8, 25.0)
	var p2 := Puppet.new(pbs, road, f0, 1.8, 25.0)
	_start(ai, [p1, p2])
	var col := CarCollision.new(); var run := Run.new()
	var passed := false; var v_late := INF
	while run.ticks < 30 * 15:
		_tick(ai, [p1, p2], col, run)
		if _d(ai, p1) < 0.0 or _d(ai, p2) < 0.0: passed = true
		if run.ticks > 30 * 8: v_late = minf(v_late, ai.car.v_long)
	var gap_end := minf(_d(ai, p1), _d(ai, p2)) - ai.car.crash.half.z - p1.car.crash.half.z
	var ok := _common(ai, run) and not passed and run.vmin > 12.5 and gap_end >= FOLLOW_GAP_MIN and gap_end <= FOLLOW_GAP_MAX
	print("c narrow AL1 390 (two cars abreast at 25 m/s, lateral -1.8 / +1.8 m): passed %s, bumper gap at 15 s %.1f m (%.0f ... %.0f), min %.1f m, AI v min %.1f m/s (after 8 s %.1f), %s: %s" % [
		passed, gap_end, FOLLOW_GAP_MIN, FOLLOW_GAP_MAX, run.bump_gap, run.vmin, v_late, _flags(ai, run), "ok" if ok else "FAIL"])
	return ok

## d: a car held beside the AI where the AI's line swings over to its side.
func _alongside() -> bool:
	var ai := _ai(8, 30.0)
	var my := road.lateral(ai.car.segment, ai.car.pos)
	var lat := my + ai.car.crash.half.x * 2.0 + 0.9
	var p := Puppet.new(pbs, road, ai.node_f(ai.car), lat, ai.car.v_long)
	_start(ai, [p])
	var col := CarCollision.new(); var run := Run.new()
	var line_max := -INF
	while run.ticks < 30 * 6:
		p.v = ai.car.v_long
		p.f = ai.node_f(ai.car) - 1.25 * p.v / CarModel.TICK / 6.0    # step() moves it level with the AI again
		_tick(ai, [p], col, run)
		line_max = maxf(line_max, ai.line_off[road.node(ai.car.segment)])
	var ok := _common(ai, run) and run.side_gap >= SIDE_GAP_MIN
	print("d alongside AL1 20 ... (car held beside on the right at lateral %.1f m, the AI's line goes to %+.1f m): gap between the sides min %.2f m (>= %.1f), AI at node %d, %s: %s" % [
		lat, line_max, run.side_gap, SIDE_GAP_MIN, ai.car.segment, _flags(ai, run), "ok" if ok else "FAIL"])
	return ok

## e: the player's car close in front (with a car beside it: no room), both slowing down.
func _horn(player: bool) -> bool:
	var ai := _ai(385, 30.0)
	var v0 := ai.car.v_long
	# the two cars abreast as in c (HORN_LAT from the middle: no room on either side), the player on the AI's side (in
	# its lane). Until 2026-12-08 the player was at the AI's lateral and the other car 2.5 m beside it towards the middle:
	# that left room on the far side of the other car, which the AI, held up, now takes (crossing behind it)
	var f0 := ai.car_f() + (ai.car.crash.half.z * 2.0 + 2.0) / 6.0
	var sd := 1.0 if road.lateral(ai.car.segment, ai.car.pos) >= _mid(f0) else -1.0
	var p1 := Puppet.new(pbs, road, f0, _mid(f0) + sd * HORN_LAT, v0)
	var p2 := Puppet.new(pbs, road, f0, _mid(f0) - sd * HORN_LAT, v0)
	_start(ai, [p1, p2])
	if player: ai.rc.players = [p1.car]
	var col := CarCollision.new(); var run := Run.new()
	var on := PackedByteArray(); var late := 0; var hs: Array[int] = []
	var n := 30 * 14
	while run.ticks < n:
		var t := run.ticks / 30.0
		var vp := maxf(v0 - 3.0 * t, 0.7 * v0)
		if t > HORN_PULL_T: vp = 0.7 * v0 + HORN_PULL_A * (t - HORN_PULL_T)
		p1.v = vp; p2.v = vp
		var h0 := ai.rc.honks
		_tick(ai, [p1, p2], col, run)
		on.append(1 if ai.rc.honking else 0)
		if ai.rc.honks > h0: hs.append(run.ticks - 1)
		if ai.rc.honking and run.ticks > n - 30 * HORN_QUIET: late += 1
	# honks: from each start (the honk counter went up) the ticks with the horn on, up to the next start (a follower
	# close behind honks one after the other with gaps of 0 ... 3 ticks, so runs of the horn can join)
	var lens: Array[int] = []; var starts: Array[int] = []
	for i in hs.size():
		var k := hs[i]; var e := hs[i + 1] if i + 1 < hs.size() else on.size()
		while k < e and on[k] == 1: k += 1
		lens.append(k - hs[i]); starts.append(hs[i])
		if k < e and on.slice(k, e).has(1): lens[i] = 99      # the horn on again without a new honk: not one at a time
	# series: honks whose starts are less than HORN_COOLDOWN s apart; their span (first start to the horn's last tick)
	var bursts: Array = []             # [first start, last horn tick]
	for i in starts.size():
		var last := starts[i] + lens[i] - 1
		if bursts.is_empty() or starts[i] - bursts[-1][1] > 30 * AiRacecraft.HORN_COOLDOWN * 0.5: bursts.append([starts[i], last])
		else: bursts[-1][1] = last
	var spans: Array[float] = []; var gaps: Array[float] = []
	var burst_ok := true
	for b in bursts.size():
		spans.append((bursts[b][1] - bursts[b][0] + 1) / 30.0)
		if spans[b] > AiRacecraft.HORN_BURST + 0.05: burst_ok = false
		if b > 0:
			gaps.append((bursts[b][0] - bursts[b - 1][1] - 1) / 30.0)
			if gaps[-1] < AiRacecraft.HORN_COOLDOWN - 0.05: burst_ok = false
	var len_ok := true; var res_ok := true
	for i in lens.size():
		# a honk that runs into the next one would show as one run longer than 19 ticks; starts follow 4-tick checks
		# (within a series; the last honk of a series may be cut by HORN_BURST)
		var cut := i + 1 == lens.size() or starts[i + 1] - starts[i] > 30 * AiRacecraft.HORN_COOLDOWN * 0.5
		if (lens[i] < AiRacecraft.HORN_LEN and not cut) or lens[i] > AiRacecraft.HORN_LEN + AiRacecraft.HORN_RAND - 1: len_ok = false
		if i > 0 and not (starts[i] - starts[i - 1] > 30 * AiRacecraft.HORN_COOLDOWN * 0.5) and (starts[i] - starts[i - 1]) % AiRacecraft.HORN_CHECK != 0: res_ok = false
	var good := _common(ai, run) and late == 0 and len_ok and res_ok and burst_ok
	if player: good = good and bursts.size() == 2 and ai.rc.honks == lens.size()
	else: good = good and ai.rc.honks == 0
	print("e horn (%s 2 m ahead, both slowing from %.0f to %.0f m/s, pulling away from %.1f s, no room beside): honks %d, lengths %s ticks, series %s s apart %s s, starts on the 4-tick checks %s, honk ticks in the last %.0f s %d, bumper gap min %.1f m, AI v min %.1f m/s, %s: %s" % [
		"the player's car" if player else "a car that is not a player", v0, 0.7 * v0, HORN_PULL_T, ai.rc.honks, str(lens), str(spans), str(gaps), res_ok, HORN_QUIET, late,
		run.bump_gap, run.vmin, _flags(ai, run), "ok" if good else "FAIL"])
	return good

## f: a faster car close behind before the right-hander at node 1055. Defend off: compared with the AI's own run
## without the other car (the same ticks, every position within OFF_SAME m).
func _defend(on: bool) -> bool:
	var r := _defend_run(on, true)
	var good: bool = r.ok
	var same := ""
	if on: good = good and r.defends == 1 and r.shift_max >= DEF_SHIFT_MIN and r.rev <= DEF_REVERSALS
	else:
		var alone := _defend_run(false, false)
		var dmax := 0.0
		for i in mini(r.pos.size(), alone.pos.size()): dmax = maxf(dmax, (r.pos[i] - alone.pos[i]).length())
		good = good and r.defends == 0 and r.moves == 0 and dmax <= OFF_SAME
		same = ", largest distance from its run without the other car %.3f m (<= %.2f)" % [dmax, OFF_SAME]
	print("f defend %s (car 15 m behind, 3 m/s faster, right-hander at node 1055): defends %d (committed at node %d), moves %d, inside of the line max %.1f m, direction changes of the steering reference against the line %d (<= %d)%s, AI at node %d, v min %.1f m/s, %s: %s" % [
		"on " if on else "off", r.defends, r.commit, r.moves, r.shift_max, r.rev, DEF_REVERSALS, same, r.seg, r.run.vmin,
		_flags(r.ai, r.run), "ok" if good else "FAIL"])
	return good

func _defend_run(on: bool, attacker: bool) -> Dictionary:
	var ai := _ai(935, 68.0, on)
	var f0 := ai.car_f() - (ai.car.crash.half.z * 2.0 + 15.0) / 6.0
	var p := Puppet.new(pbs, road, f0, AiRacecraft._line_at(ai, f0), ai.car.v_long + 3.0)
	var pups: Array = [p] if attacker else []
	_start(ai, pups)
	var col := CarCollision.new(); var run := Run.new()
	var shift_max := 0.0; var rev := 0; var dir := 0; var ext := 0.0; var commit_seg := -1
	var pos := PackedVector2Array()
	while run.ticks < 30 * 15 and ai.car.segment < DEF_END:
		# the attacker: on the AI's line, 3 m/s faster; behind the AI in its lane it keeps 8 m, beside it keeps 0.6 m
		# between the sides (a scripted car that never steers into the AI)
		var my := road.lateral(ai.car.segment, ai.car.pos)
		p.lat = AiRacecraft._line_at(ai, p.f)
		var d := _d(ai, p)
		var hl := ai.car.crash.half.z + p.car.crash.half.z
		var clear := ai.car.crash.half.x + p.car.crash.half.x + 0.6
		if absf(d) < hl + 3.0:
			var pl := road.lateral(p.car.segment, p.car.pos)
			p.lat = minf(p.lat, my - clear) if pl < my else maxf(p.lat, my + clear)
		var same := absf(p.lat - my) < clear
		p.v = ai.car.v_long + 3.0 if (not same or -d - hl > 8.0) else ai.car.v_long - 1.0
		_tick(ai, pups, col, run)
		pos.append(ai.car.pos)
		if commit_seg < 0 and ai.rc.plan == AiRacecraft.Plan.DEFEND: commit_seg = ai.car.segment
		# the AI's lateral against its line, + = towards the inside (right)
		shift_max = maxf(shift_max, road.lateral(ai.car.segment, ai.car.pos) - AiRacecraft._line_at(ai, ai.car_f()))
		# direction changes of the reference the AI steers to, against its line (plan + merge at the car)
		var x: float = ai.dbg.get("rc", 0.0) + ai.dbg.get("rejoin", 0.0)
		if dir >= 0 and x < ext - REV_HYST:
			if dir > 0: rev += 1
			dir = -1; ext = x
		elif dir <= 0 and x > ext + REV_HYST:
			if dir < 0: rev += 1
			dir = 1; ext = x
		elif (dir > 0 and x > ext) or (dir < 0 and x < ext): ext = x
	return {ok = _common(ai, run), ai = ai, run = run, defends = ai.rc.defends, moves = ai.rc.moves, commit = commit_seg,
		shift_max = shift_max, rev = rev, seg = ai.car.segment, pos = pos}

## g / h / i: a car `gap` m ahead (bumper to bumper) of the AI (on its line at `node`, v0, settled), braking from the
## AI's speed to a standstill with `decel` (m/s^2; < 0: standing from the start). `on_line`: it drives the AI's racing
## line while it brakes (as a player would; g would stand where the line crosses the middle of the road, about node 316),
## else it holds the middle of the road. The AI goes around it: passed, 0 contacts, its speed above STOP_VMIN of its
## speed at the scenario's start (of the lower of that and its own minimum over the same ticks without the other car:
## i brakes for the corners at 1055 ... 1090 anyway).
## `light`: light contacts allowed (i: the car swerves into the AI as it passes; owner 2026-12-08: the AI ahead holds
## its place, the contact is accepted): impulse below AiDriver.CONTACT_LIGHT_J, no crash, no squeeze lift / brake ahead.
func _stop_ahead(name: String, node: int, v0: float, gap: float, decel: float, on_line: bool, light := false) -> bool:
	var r := _stop_run(node, v0, gap, decel, true, on_line)
	var alone := _stop_run(node, v0, gap, decel, false, on_line)
	var ref: float = minf(r.v_start, alone.run.vmin)
	var base: bool = r.ok
	if light: base = _common_light(r.ai, r.run)
	var ok: bool = base and r.t_pass > 0.0 and r.run.vmin >= STOP_VMIN * ref
	print("%s AL1 (car %s %.0f m ahead at node %d, %s): passed after %.1f s, side gap min %.2f m, bumper gap min %.1f m, AI v at the start %.1f m/s, min %.1f m/s (%.0f %% of %.1f; alone %.1f), passes %d, moves %d, %s: %s" % [
		name, "on the AI's line" if on_line else "in the middle", gap, r.node_p, ("braking from %.0f m/s at %.0f m/s^2, stands at node %s" % [r.v_start, decel, str(r.stop) if r.stop >= 0 else "- (passed before)"]) if decel > 0.0 else "standing",
		r.t_pass, r.run.side_gap, r.run.bump_gap, r.v_start, r.run.vmin, 100.0 * r.run.vmin / ref, ref, alone.run.vmin,
		r.ai.rc.passes, r.ai.rc.moves, _flags(r.ai, r.run) + (", contact impulse max %.2f, crashes %d, squeeze lift / brake ticks while ahead %d" % [r.run.j_max, r.run.crashes, r.run.sq_ahead] if light else ""), "ok" if ok else "FAIL"])
	return ok

func _stop_run(node: int, v0: float, gap: float, decel: float, other: bool, on_line := false) -> Dictionary:
	# on_line: the car drives on the AI's racing line (its lateral follows the line) instead of holding the middle
	var ai := _ai(node, v0)
	var v_start := ai.car.v_long
	var f0 := ai.car_f() + (gap + 2.0 * ai.car.crash.half.z) / 6.0
	var p := Puppet.new(pbs, road, f0, AiRacecraft._line_at(ai, f0) if on_line else _mid(f0), v_start if decel > 0.0 else 0.0)
	var pups: Array = [p] if other else []
	_start(ai, pups)
	var col := CarCollision.new(); var run := Run.new()
	var t_pass := -1.0; var n := 30 * 25; var stop := -1
	while run.ticks < n:
		if decel > 0.0: p.v = maxf(p.v - decel / 30.0, 0.0)
		if stop < 0 and p.v <= 0.0: stop = int(p.f)
		if on_line and p.v > 0.0: p.lat = AiRacecraft._line_at(ai, p.f)
		if other: _tick(ai, pups, col, run)
		else:
			p.step(); _tick(ai, [], col, run)
		if t_pass < 0.0 and _d(ai, p) < -10.0:
			t_pass = run.ticks / 30.0; n = mini(n, run.ticks + 30 * 3)
	return {ok = _common(ai, run), ai = ai, run = run, t_pass = t_pass, v_start = v_start, node_p = int(f0), stop = stop}

## j / k: a slower car ahead (`at` > 0: at that node, < 0: -at m ahead of the AI); `beside` 0: on the AI's line (the
## AI plans its pass), else this many m beside it, towards the middle of the road (the AI's path is clear). When the AI
## would reach it (bumper gap / closing speed now) within dt + cut_t, it moves into the AI's path (the pass target, or
## the AI's line where it is; smoothstep over cut_t) and holds it there: it is in the AI's path dt before the AI
## reaches it. Expect: the AI takes another gap, passed, 0 contacts, and (dt > CUT_HARD) its speed from the cut on
## stays above CUT_VMIN of the lower of its speed at the cut and its own minimum over the same ticks without the car.
func _cut_in(name: String, node: int, v0: float, at: float, vp: float, beside: float, dt: float) -> bool:
	if cut_vp > 0.0: vp = cut_vp
	if cut_at != 0.0: at = cut_at
	var r := _cut_run(node, v0, at, vp, beside, dt, true)
	var alone := _cut_run(node, v0, at, vp, beside, dt, false)
	var c0: int = r.cut_tick
	var va := INF
	if c0 >= 0:
		for i in range(c0, mini(r.end_tick, alone.vs.size())): va = minf(va, alone.vs[i])
	var ref: float = minf(r.v_cut, va)
	var vmin := INF
	if c0 >= 0:
		for i in range(c0, r.vs.size()): vmin = minf(vmin, r.vs[i])
	var ok: bool = r.ok and r.t_pass > 0.0 and c0 >= 0
	if dt > CUT_HARD: ok = ok and vmin >= CUT_VMIN * ref
	print("%s cut-in %.1f s (car at %.0f m/s from node %d, %s, moves %+.1f -> %+.1f m in %.1f s, into the AI's %s, AI at node %d): passed after %.1f s on the %s, AI v at the cut %.1f m/s, min %.1f m/s (%.0f %% of %.1f; alone %.1f), brake max %d, side gap min %.2f m, bumper gap min %.1f m, passes %d, moves %d, %s: %s" % [
		name, dt, vp, r.node_p, ("%.1f m beside the AI's line" % beside) if beside != 0.0 else "on the AI's line", r.lat0, r.lat1, r.cut_len,
		"line" if r.into_line else "pass target", r.cut_node, r.t_pass, r.side, r.v_cut, vmin, 100.0 * vmin / maxf(ref, 0.1), ref, va,
		r.brk, r.run.side_gap, r.run.bump_gap, r.ai.rc.passes, r.ai.rc.moves, _flags(r.ai, r.run), "ok" if ok else "FAIL"])
	return ok

func _cut_run(node: int, v0: float, at: float, vp: float, beside: float, dt: float, other: bool) -> Dictionary:
	var ai := _ai(node, v0)
	var f0 := at if at > 0.0 else ai.car_f() - at / 6.0
	var off := 0.0
	if beside != 0.0: off = beside * (-1.0 if AiRacecraft._line_at(ai, f0) > _mid(f0) else 1.0)
	var p := Puppet.new(pbs, road, f0, AiRacecraft._line_at(ai, f0) + off, vp)
	var pups: Array = [p] if other else []
	_start(ai, pups)
	var col := CarCollision.new(); var run := Run.new()
	var t_pass := -1.0; var n := 30 * 20; var cut := -1; var lat0 := 0.0; var lat1 := 0.0; var into_line := false
	var v_cut := 0.0; var cut_node := -1; var side := "-"; var brk := 0; var cut_len := cut_t
	var vs := PackedFloat32Array()
	while run.ticks < n:
		p.v = minf(vp, CUT_SHARE * ai.profile_at(p.f))      # slower than the AI, also in the corners
		var d := _d(ai, p)
		var gap := d - ai.car.crash.half.z - p.car.crash.half.z
		if cut < 0:
			p.lat = AiRacecraft._line_at(ai, p.f) + off
			var rc := ai.rc
			var ready: bool = (rc.plan == AiRacecraft.Plan.PASS and rc.plan_car == p.car) or beside != 0.0
			var to: float = rc.plan_t if rc.plan != AiRacecraft.Plan.NONE else AiRacecraft._line_at(ai, p.f)
			var tt := maxf(cut_t, sqrt(6.0 * absf(to - p.lat) / cut_accel))
			if other and ready and gap > 0.0 and gap / (1.25 * maxf(ai.car.v_long - p.v, 0.1)) <= dt + tt:
				cut = run.ticks; lat0 = p.lat; v_cut = ai.car.v_long; cut_node = ai.car.segment
				into_line = rc.plan == AiRacecraft.Plan.NONE
				lat1 = to; cut_len = tt
		if cut >= 0:
			if into_line: lat1 = AiRacecraft._line_at(ai, p.f)
			p.lat = lerpf(lat0, lat1, smoothstep(0.0, 1.0, (run.ticks - cut) / (30.0 * cut_len)))
		if other: _tick(ai, pups, col, run)
		else:
			p.step(); _tick(ai, [], col, run)
		vs.append(ai.car.v_long)
		if trace and other and cut >= 0 and t_pass < 0.0:
			var ob := ai.rc._obs_of(p.car)
			print("    t %5.2f v %5.1f brk %3d lat %5.2f | p d %5.1f gap %5.1f lat %5.2f lp %5.2f | %s ev %s" % [(run.ticks - cut) / 30.0, ai.car.v_long,
				ai.car.brake_pos, road.lateral(ai.car.segment, ai.car.pos), d, gap, p.lat, ob.get("lp", 0.0), ("G" if ai.car.on_ground else "A") + ("C" if ai.car.crashed else "") + ai.rc.text().substr(19), str(ai.rc._ev) + " bl %s m %.1f pl %.2f" % [str(not ai.rc._blocker(ai).is_empty()), ai.rc._meet(ai, ob) if not ob.is_empty() else 0.0, ai.rc._plan_lat(ai, ai.rc._f_ahead(ai, ai.rc._f, ai.rc._meet(ai, ob) if not ob.is_empty() else 0.0))]])
		if cut >= 0 and t_pass < 0.0: brk = maxi(brk, ai.car.brake_pos)
		if other and t_pass < 0.0 and _d(ai, p) < -10.0:
			t_pass = (run.ticks - cut) / 30.0 if cut >= 0 else -2.0; n = mini(n, run.ticks + 30 * 2)
			side = "left" if road.lateral(ai.car.segment, ai.car.pos) < road.lateral(p.car.segment, p.car.pos) else "right"
	if not other: return {vs = vs}
	return {ok = _common(ai, run), ai = ai, run = run, t_pass = t_pass, cut_tick = cut, end_tick = run.ticks, v_cut = v_cut,
		node_p = int(f0), lat0 = lat0, lat1 = lat1, cut_node = cut_node, side = side, brk = brk, vs = vs, into_line = into_line,
		cut_len = cut_len}

## l / m: a car beside the AI on the right (0.9 m between the sides; m: SQM_AHEAD m ahead) moves across towards the AI
## until it takes SQ_OVER / SQM_OVER m of the AI's place at the edge of the tarmac (AiDriver.EDGE_MARGIN from the left
## verge); l slowly (SQ_VLAT), m fast (smoothstep over SQM_T). Its speed: the AI's, at least the start speed (the AI can
## only drop back by lifting or braking). AL1 straight from node 214 (the AI's line 1.3 m from the left verge).
func _squeeze(fast: bool, ahead := SQM_AHEAD) -> bool:
	var ai := _ai(214, 45.0)
	var c := ai.car
	var v0 := c.v_long
	var my := road.lateral(c.segment, c.pos)
	var hw := c.crash.half.x
	var lat0 := my + 2.0 * hw + 0.9
	var f0 := ai.node_f(c) + (ahead / 6.0 if fast else 0.0)
	var p := Puppet.new(pbs, road, f0, lat0, v0)
	_start(ai, [p])
	var col := CarCollision.new(); var run := Run.new()
	var edge := -road.verge_l[road.node(c.segment)] + AiDriver.EDGE_MARGIN
	# the scripted car cannot be pushed back: the mirrored m (the AI ahead, holding the edge) takes only SQ_OVER, else
	# it would shove the AI onto the shoulder whatever it does
	var behind := fast and ahead >= c.crash.half.z
	var lat1 := edge + hw - (SQM_OVER if behind else SQ_OVER) + p.car.crash.half.x
	var lat_min := INF; var d_end := 0.0
	while run.ticks < 30 * 8:
		var t := run.ticks / 30.0
		if fast: p.lat = lerpf(lat0, lat1, smoothstep(0.0, SQM_T, t))
		else: p.lat = maxf(lat0 - SQ_VLAT * t, lat1)
		p.v = maxf(c.v_long, v0)
		_tick(ai, [p], col, run)
		lat_min = minf(lat_min, road.lateral(c.segment, c.pos))
		d_end = _d(ai, p)
		if trace and run.ticks % 3 == 0:
			print("    t %4.2f lat %+5.2f v %4.1f steer %+5.1f thr %3d brk %3d rj %+5.2f rc %+5.2f err %+5.2f exit %s edge %s us %.2f | p lat %+5.2f d %+4.1f | %s" % [
				t, road.lateral(c.segment, c.pos), c.v_long, c.steer, c.pedal_pos, c.brake_pos, ai.dbg.rejoin, ai.dbg.rc, ai.dbg.err,
				ai.dbg.exit, ai.dbg.edge, ai.dbg.us, p.lat, _d(ai, p), ai.rc.why])
	var rc := ai.rc
	var ok := _common_light(ai, run)
	if behind:
		# the AI behind: it gives way with a lift and at most the minimal impulse, the speed lost within SQUEEZE_LOSS
		ok = ok and rc.sq_lifts + rc.sq_brakes > 0 and run.brk_max <= ceili(AiRacecraft.SQUEEZE_BRAKE * 255.0) \
			and run.vmin >= v0 - AiRacecraft.SQUEEZE_LOSS
	else:
		# the AI ahead (l: level, m: the car's centre behind the AI's front): on the throttle, no lift, no brake
		ok = ok and run.brk_max == 0 and rc.sq_lifts + rc.sq_brakes == 0 and run.vmin >= SQ_VKEEP * v0
	print("%s (car beside on the right moves %s from %+.1f to %+.1f m, the tarmac's edge for the AI's centre %+.1f m, verge %+.1f m): AI lateral min %+.2f m, v at the start %.1f m/s, min %.1f m/s, brake max %d, squeezed ticks %d (hold %s, lift %s, brake %s), the other car %+.1f m ahead at the end, contact impulse max %.2f, crashes %d, %s: %s" % [
		("m cut-in, AI %s, car centre %+.1f m ahead," % ["behind" if behind else "ahead", ahead]) if fast else "l squeeze", ("fast (%.1f s)" % SQM_T) if fast else ("slowly (%.1f m/s)" % SQ_VLAT), lat0, lat1, edge,
		-road.verge_l[road.node(c.segment)], lat_min, v0, run.vmin, run.brk_max, rc.squeezed, rc.get("sq_holds"), rc.get("sq_lifts"), rc.get("sq_brakes"),
		d_end, run.j_max, run.crashes, _flags(ai, run), "ok" if ok else "FAIL"])
	return ok

## n: a car beside the AI's line just ahead (rear N_GAP m ahead of the AI's front) cuts across until it overlaps the
## AI's lane by N_OVER m, `dv` m/s faster (or slower) than the AI, its speed constant. AL1 straight from node 220.
func _cut_front(dv: float) -> bool:
	var ai := _ai(220, 45.0)
	var c := ai.car
	var v0 := c.v_long
	var hw := c.crash.half.x
	var f0 := ai.car_f() + (2.0 * c.crash.half.z + N_GAP) / 6.0
	var line0 := AiRacecraft._line_at(ai, f0)
	var side := -1.0 if line0 > _mid(f0) else 1.0                       # beside the line towards the middle of the road
	var off0 := side * (2.0 * hw + 0.6)
	var off1 := side * (2.0 * hw - N_OVER)
	var p := Puppet.new(pbs, road, f0, line0 + off0, v0 + dv)
	_start(ai, [p])
	var col := CarCollision.new(); var run := Run.new()
	var below := 0; var below_max := 0.0; var passed := false; var gaps := PackedFloat32Array(); var caught := false
	while run.ticks < 30 * 8:
		var t := run.ticks / 30.0
		p.lat = AiRacecraft._line_at(ai, p.f) + lerpf(off0, off1, smoothstep(0.0, N_T, t))
		_tick(ai, [p], col, run)
		# the follow cap below the AI's speed (it would lift or brake for the car) until the AI first reaches the car's
		# speed (from then on it is a slower car: the AI, below its profile, follows it tight and passes it; since
		# 2026-12-08 a pass starts only when the AI is really closing, no longer behind the faster car at the cut)
		caught = caught or c.v_long >= p.v
		if ai.rc.why.begins_with("follow") and ai.rc.cap < c.v_long - 0.01 and not (dv > 0.0 and caught):
			below += 1; below_max = maxf(below_max, c.v_long - ai.rc.cap)
		if _d(ai, p) < 0.0: passed = true
		if run.ticks > 30 * 5: gaps.append(_d(ai, p) - c.crash.half.z - p.car.crash.half.z)
	var g_end := gaps[gaps.size() - 1]
	var ok := _common(ai, run)
	if dv > 0.0: ok = ok and run.brk_max == 0 and below == 0 and run.vmin >= v0 - 0.1
	else: ok = ok and passed
	print("n cut-in %s (car %+.0f m/s, rear %.0f m ahead, cuts across in %.1f s to %.1f m into the AI's lane): AI v at the start %.1f m/s, min %.1f m/s, brake max %d, follow cap below the AI's speed %d ticks (max %.1f m/s), passed %s, bumper gap min %.1f m, at the end %.1f m, passes %d, %s: %s" % [
		"faster" if dv > 0.0 else "slower", dv, N_GAP, N_T, N_OVER, v0, run.vmin, run.brk_max, below, below_max, passed,
		run.bump_gap, g_end, ai.rc.passes, _flags(ai, run), "ok" if ok else "FAIL"])
	return ok

## o: a car on the AI's line just ahead that pulls away (faster than the AI and accelerating harder): no pass plan,
## the AI stays on its line and does not brake.
func _pull_away() -> bool:
	var ai := _ai(220, 45.0)
	var c := ai.car
	var f0 := ai.car_f() + (2.0 * c.crash.half.z + PULL_GAP) / 6.0
	var p := Puppet.new(pbs, road, f0, AiRacecraft._line_at(ai, f0), c.v_long + PULL_DV0)
	_start(ai, [p])
	var col := CarCollision.new(); var run := Run.new()
	var pass_ticks := 0; var off_max := 0.0
	while run.ticks < int(30 * PULL_SECONDS):
		p.lat = AiRacecraft._line_at(ai, p.f)
		p.v = maxf(p.v, c.v_long + PULL_DV0) + PULL_A / 30.0
		_tick(ai, [p], col, run)
		if ai.rc.plan == AiRacecraft.Plan.PASS: pass_ticks += 1
		# off its own path: the line, or the side the lazy line holds there (AiDriver "Lazy line"; no plan runs)
		off_max = maxf(off_max, absf(road.lateral(c.segment, c.pos) - ai._ref_base(ai.car_f())))
	var gap_end := _d(ai, p) - c.crash.half.z - p.car.crash.half.z
	var ok := _common(ai, run) and ai.rc.passes == 0 and pass_ticks == 0 and off_max <= PULL_LAT and run.brk_max == 0
	print("o pulls away AL1 220 (car on the AI's line %.0f m ahead, at least %.0f m/s faster than the AI, speeding up at %.0f m/s^2): passes %d, pass ticks %d, off its path (line / lazy side) max %.2f m (<= %.1f), brake max %d, AI v %.1f -> %.1f m/s, gap at the end %.0f m, %s: %s" % [
		PULL_GAP, PULL_DV0, PULL_A, ai.rc.passes, pass_ticks, off_max, PULL_LAT, run.brk_max, run.vmin, c.v_long, gap_end,
		_flags(ai, run), "ok" if ok else "FAIL"])
	return ok

## p (follower): the AI's run with the follower (or alone): {v630, vend, brk (max over P_CREST), path (ticks with a
## racecraft path cap from P_CREST[0] on), moves (defend moves per corner: apex -> count), run, ai}.
func _crest_run(follower: bool) -> Dictionary:
	var czr: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://cars/CZR1.json"))
	var ai := _ai(P_NODE, 0.0, true, czr, AiDriver.STRENGTH_DEFAULT)
	ai.car.set_speed(ai.profile_at(ai.car_f()))
	var p := Puppet.new(pbs, road, ai.car_f() - P_GAP / AiDriver.RB_NODE_LEN, road.lateral(ai.car.segment, ai.car.pos), ai.car.v_long)
	var pups: Array = [p] if follower else []
	_start(ai, pups)
	var col := CarCollision.new(); var run := Run.new()
	var v630 := -1.0; var brk := 0; var path := 0; var moves := {}; var was := false; var last_end := -INF; var again := 0
	var capped := 0
	while run.ticks < 30 * 20 and ai.car.segment < P_END:
		p.f = ai.car_f() - P_GAP / AiDriver.RB_NODE_LEN; p.lat = road.lateral(ai.car.segment, ai.car.pos); p.v = ai.car.v_long
		p.f -= 1.25 * p.v / CarModel.TICK / 6.0                       # step() moves it on by one tick
		_tick(ai, pups, col, run)
		var sg := ai.car.segment
		if v630 < 0.0 and sg >= P_AT: v630 = ai.car.v_long
		if sg >= P_CREST[0] and sg <= P_CREST[1]: brk = maxi(brk, ai.car.brake_pos)
		if sg >= P_CREST[0] and ai.rc.why == "path": path += 1
		var d := ai.rc.plan == AiRacecraft.Plan.DEFEND
		if d and ai.rc.cap < INF: capped += 1                               # the owner's rule: no racecraft cap from a defence
		if d and not was:
			moves[ai.rc.plan_end] = int(moves.get(ai.rc.plan_end, 0)) + 1
			if ai.car_f() < last_end + P_RECOMMIT: again += 1
			last_end = ai.rc.plan_end
		was = d
	return {v630 = v630, vend = ai.car.v_long, brk = brk, path = path, moves = moves, again = again, run = run, ai = ai,
		capped = capped}

## p: a follower right behind (DEF_GAP_T) is defended only where that costs nothing.
func _crest_follow() -> bool:
	var r := _crest_run(true)
	var alone := _crest_run(false)
	var once: bool = r.again == 0
	for k in r.moves: once = once and int(r.moves[k]) <= 1
	var ok: bool = r.v630 >= alone.v630 - P_DV and r.vend >= alone.vend - P_DV and r.brk <= alone.brk + P_BRK \
		and r.path == 0 and r.capped == 0 and once and r.ai.rc.defends >= 1 and r.run.contacts == 0 and not r.run.nan and r.ai.recoveries == 0 \
		and r.run.walls <= alone.run.walls and r.run.shoulder <= alone.run.shoulder    # CZR1 alone brushes the verge there
	print("p defend follower (CZR1 on AL1 %d ... %d, a car %.0f m behind at its speed in its lane): v at %d %.1f m/s (alone %.1f), at %d %.1f (alone %.1f), brake max at the crest corner %d (alone %d), path cap ticks there %d, racecraft cap ticks while defending %d, defends %d, moves per corner (apex: n) %s, re-commits in a corner's rest %d, decisions %s, %s: %s" % [
		P_NODE, P_END, P_GAP, P_AT, r.v630, alone.v630, P_END, r.vend, alone.vend, r.brk, alone.brk, r.path, r.capped,
		r.ai.rc.defends, r.moves, r.again, r.ai.rc.def_corners, _flags(r.ai, r.run) + " (alone: " + _flags(alone.ai, alone.run) + ")", "ok" if ok else "FAIL"])
	return ok

## p: a fast attacker before the right-hander at 1060 is defended within the grip budget, by steering only: no
## racecraft cap while defending, the brake no more than alone (+ P_BRK) where it defends.
func _crest_attack() -> bool:
	var r := _attack_run(true)
	var alone := _attack_run(false)
	var once: bool = r.again == 0
	for k in r.moves: once = once and int(r.moves[k]) <= 1
	# over the defended stretch (the nodes the AI drove with the plan): brake and speed against its run alone
	var brk := 0; var brk_alone := 0; var loss := 0.0
	for sg: int in r.def_segs:
		brk = maxi(brk, int(r.brk.get(sg, 0))); brk_alone = maxi(brk_alone, int(alone.brk.get(sg, 0)))
	for sg: int in r.v:
		if alone.v.has(sg) and r.def_segs.size() > 0 and sg >= r.def_segs.min() and sg <= r.def_segs.max() + 15:
			loss = maxf(loss, float(alone.v[sg]) - float(r.v[sg]))
	var ai: AiDriver = r.ai
	var ok: bool = ai.rc.defends >= 1 and once and r.cost > 0.0 and r.cost <= r.allow + AiRacecraft.DEF_GRIP_TOL \
		and r.allow > ai.strength + 0.01 and r.capped == 0 and brk <= brk_alone + P_BRK and _common(ai, r.run)
	print("p defend fast attacker (CZR1 from AL1 %d, a car %.0f m behind, %.0f m/s faster, right-hander at 1060): defends %d (the first at node %d: offset %.2f m, grip use %.3f, budget %.3f, strength %.2f), racecraft cap ticks while defending %d, brake max where defending %d (alone %d), speed below alone there at most %.2f m/s, moves per corner (apex: n) %s, re-commits in a corner's rest %d, decisions %s, AI v min %.1f m/s, %s: %s" % [
		P_ATT_NODE, P_ATT_GAP, P_ATT_DV, ai.rc.defends, r.seg, r.off, r.cost, r.allow, ai.strength, r.capped, brk, brk_alone, loss,
		r.moves, r.again, ai.rc.def_corners, r.run.vmin, _flags(ai, r.run), "ok" if ok else "FAIL"])
	return ok

func _attack_run(other: bool) -> Dictionary:
	var czr: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://cars/CZR1.json"))
	var ai := _ai(P_ATT_NODE, 0.0, true, czr, AiDriver.STRENGTH_DEFAULT)
	ai.car.set_speed(ai.profile_at(ai.car_f()))
	var f0 := ai.car_f() - (ai.car.crash.half.z * 2.0 + P_ATT_GAP) / 6.0
	var p := Puppet.new(pbs, road, f0, AiRacecraft._line_at(ai, f0), ai.car.v_long + P_ATT_DV)
	var pups: Array = [p] if other else []
	_start(ai, pups)
	var col := CarCollision.new(); var run := Run.new()
	var moves := {}; var was := false; var cost := -1.0; var allow := -1.0; var seg := -1; var last_end := -INF; var again := 0
	var capped := 0; var def_segs: Array[int] = []; var brk := {}; var vs := {}; var off := 0.0
	while run.ticks < 30 * 15 and ai.car.segment < P_ATT_END:
		var my := road.lateral(ai.car.segment, ai.car.pos)
		p.lat = AiRacecraft._line_at(ai, p.f)
		var d := _d(ai, p)
		var hl := ai.car.crash.half.z + p.car.crash.half.z
		var clear := ai.car.crash.half.x + p.car.crash.half.x + 0.6
		if absf(d) < hl + 3.0:
			var pl := road.lateral(p.car.segment, p.car.pos)
			p.lat = minf(p.lat, my - clear) if pl < my else maxf(p.lat, my + clear)
		var same := absf(p.lat - my) < clear
		p.v = ai.car.v_long + P_ATT_DV if (not same or -d - hl > 8.0) else ai.car.v_long - 1.0
		_tick(ai, pups, col, run)
		var sg := ai.car.segment
		brk[sg] = maxi(int(brk.get(sg, 0)), ai.car.brake_pos)
		if not vs.has(sg): vs[sg] = ai.car.v_long
		var dd := ai.rc.plan == AiRacecraft.Plan.DEFEND
		if dd:
			if not def_segs.has(sg): def_segs.append(sg)
			if ai.rc.cap < INF: capped += 1                               # the owner's rule: no racecraft cap from a defence
		if dd and not was:
			moves[ai.rc.plan_end] = int(moves.get(ai.rc.plan_end, 0)) + 1
			if seg < 0: cost = ai.rc.def_cost; allow = ai.rc.def_allow; seg = sg; off = ai.rc.def_d
			if ai.car_f() < last_end + P_RECOMMIT: again += 1
			last_end = ai.rc.plan_end
		was = dd
	return {ai = ai, run = run, moves = moves, cost = cost, allow = allow, seg = seg, again = again, capped = capped,
		def_segs = def_segs, brk = brk, v = vs, off = off}

## q: a car in the middle of AL2 (`lat` m right of it), Q_DV below the AI's profile: passed soon, one side, not capped.
func _al2_mid(lat: float) -> bool:
	var al1 := road
	road = TrackRoad.load_json("res://tracks/AL2/AL2_road.json")
	var czr: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://cars/CZR1.json"))
	var ai := _ai(0, 0.0, true, czr, AiDriver.STRENGTH_DEFAULT)
	Opponent.grid(ai.car, road, 0.5); ai.restart()         # from the grid, alone, to Q_BEHIND nodes before the car
	while ai.car.segment < q_node - Q_BEHIND: ai.tick()
	var p := Puppet.new(pbs, road, float(q_node), _mid(float(q_node)) + lat, maxf(ai.car.v_long - Q_DV, 10.0))
	_start(ai, [p])
	var col := CarCollision.new(); var run := Run.new()
	var t_pass := -1.0; var d0 := _d(ai, p); var side := 0.0; var switches := 0; var capped := 0; var vmin := INF
	var plans := 0; var was := false
	while run.ticks < 30 * 25:
		p.v = minf(p.v, ai.profile_at(p.f) - Q_DV)
		p.lat = _mid(p.f) + lat
		_tick(ai, [p], col, run)
		var rc := ai.rc
		var passing := rc.plan == AiRacecraft.Plan.PASS and rc.plan_car == p.car
		if passing:
			var sd := signf(rc.plan_t - road.lateral(p.car.segment, p.car.pos))
			if side != 0.0 and sd != side: switches += 1
			side = sd
			if not was: plans += 1
		was = passing
		if t_pass < 0.0 and _d(ai, p) < 30.0:
			vmin = minf(vmin, ai.car.v_long - p.v)
			if rc.why == "path" and rc.cap < p.v + Q_CAP_DV: capped += 1
		if t_pass < 0.0 and _d(ai, p) < -10.0: t_pass = run.ticks / 30.0
		if t_pass > 0.0 and run.ticks / 30.0 > t_pass + 2.0: break
	road = al1
	var ok := _common(ai, run) and t_pass > 0.0 and t_pass <= Q_PASS_T and switches <= Q_SWITCH and capped == 0
	print("q AL2 mid (CZR1, a car %+.1f m from the middle of the road %.0f m ahead from node %d, %.0f m/s below the AI's profile): passed after %.1f s (<= %.1f), pass plans %d, side changes %d (<= %d), path cap below the car's speed + %.0f m/s %d ticks, AI speed - the car's speed while near min %+.1f m/s, side gap min %.2f m, AI v min %.1f m/s, %s: %s" % [
		lat, d0, q_node, Q_DV, t_pass, Q_PASS_T, plans, switches, Q_SWITCH, Q_CAP_DV, capped, vmin, run.side_gap, run.vmin,
		_flags(ai, run), "ok" if ok else "FAIL"])
	return ok

## r: two cars abreast ahead (no room), at the AI's speed; they drift across together and open a tight gap on the other
## side: the AI, held up behind them, starts its pass at once and gets past without contact.
func _gap_opens() -> bool:
	var ai := _ai(R_NODE, R_V0)
	var c := ai.car
	var f0 := ai.car_f() + (2.0 * c.crash.half.z + R_GAP) / 6.0
	var p1 := Puppet.new(pbs, road, f0, _mid(f0) - R_LAT, R_V)
	var p2 := Puppet.new(pbs, road, f0, _mid(f0) + R_LAT, R_V)
	var pups: Array = [p1, p2]
	_start(ai, pups)
	# the car beside the gap (a drift to the right opens it on the left, beside the left car)
	var near: Puppet = p2 if R_SHIFT < 0.0 else p1
	var col := CarCollision.new(); var run := Run.new()
	var t_open := -1.0; var t_start := -1.0; var t_past := -1.0; var gap0 := INF; var pass_early := 0
	var brk := 0
	while run.ticks < 30 * 20:
		var t := run.ticks / 30.0
		var sh := R_SHIFT * smoothstep(0.0, 1.0, (t - R_T0) / R_DRIFT) if t >= R_T0 else 0.0
		p1.lat = _mid(p1.f) - R_LAT + sh; p2.lat = _mid(p2.f) + R_LAT + sh
		_tick(ai, pups, col, run)
		var rc := ai.rc
		var passing := rc.plan == AiRacecraft.Plan.PASS and (rc.plan_car == p1.car or rc.plan_car == p2.car)
		if t < R_T0:
			gap0 = minf(_d(ai, p1), _d(ai, p2)) - c.crash.half.z - p1.car.crash.half.z
			if passing: pass_early += 1
		else:
			# the gap is open: the AI's centre fits PASS_MARGIN beside the near car within the usable range over the next 30 m
			var room := AiRacecraft._room(ai, near.f, 30.0)
			var nl := road.lateral(near.car.segment, near.car.pos)
			var need := c.crash.half.x + near.car.crash.half.x + AiRacecraft.PASS_MARGIN
			var open := (nl + need <= room.y) if R_SHIFT < 0.0 else (nl - need >= room.x)
			if t_open < 0.0 and open: t_open = t
			if t_start < 0.0 and passing: t_start = t
			if t_start >= 0.0 and t_past < 0.0: brk = maxi(brk, c.brake_pos)
			if t_past < 0.0 and _d(ai, near) < 0.0: t_past = t
		if t_past > 0.0 and t > t_past + 2.0: break
	var react := t_start - t_open if t_open >= 0.0 and t_start >= 0.0 else INF
	var ok := _common(ai, run) and pass_early == 0 and react <= R_REACT and t_past > 0.0 and t_past - t_open <= R_PAST
	print("r gap opens AL1 %d (two cars abreast %.0f m ahead at %.0f m/s, +-%.1f m from the middle, from %.1f s drifting %+.2f m in %.1f s): bumper gap before the drift %.1f m, pass ticks before %d, gap open at %.2f s, pass started at %.2f s (%+.2f s, <= %.1f), past the near car at %.2f s (%.1f s after the gap opened, <= %.0f), brake max from the start %d, side gap min %.2f m, AI v min %.1f m/s, passes %d, moves %d, %s: %s" % [
		R_NODE, R_GAP, R_V, R_LAT, R_T0, R_SHIFT, R_DRIFT, gap0, pass_early, t_open, t_start, react, R_REACT, t_past,
		t_past - t_open, R_PAST, brk, run.side_gap, run.vmin, ai.rc.passes, ai.rc.moves, _flags(ai, run), "ok" if ok else "FAIL"])
	return ok

## s: a car on the inside of a left-hander, a bit slower than the AI's profile, the AI close behind: no pass planned
## around the outside that loses speed there, no racecraft path cap in the corner, passed on the exit.
func _inside_corner() -> bool:
	var ai := _ai(S_FROM, 55.0)
	while ai.car.segment < S_NODE - 3: ai.tick()
	var f0 := ai.car_f() + S_AHEAD / 6.0
	var lat0 := maxf(AiRacecraft._line_at(ai, f0) - S_IN, ai.lat_lo[road.node(int(f0))])
	var p := Puppet.new(pbs, road, f0, lat0, minf(ai.car.v_long, ai.profile_at(f0) - S_DV))
	_start(ai, [p])
	var col := CarCollision.new(); var run := Run.new()
	var t_pass := -1.0; var n_pass := -1; var bad := 0; var plans := 0; var capped := 0; var cap_dv := 0.0
	var side := 0.0; var was := false; var v_c := INF; var v_alone := INF
	while run.ticks < 30 * 20:
		p.v = minf(ai.profile_at(p.f) - S_DV, p.v + S_ACC / 30.0)
		if p.f < S_C1: p.lat = maxf(AiRacecraft._line_at(ai, p.f) - S_IN, ai.lat_lo[road.node(int(p.f))])
		_tick(ai, [p], col, run)
		var rc := ai.rc
		var seg := ai.car.segment
		var passing := rc.plan == AiRacecraft.Plan.PASS and rc.plan_car == p.car
		var sd := signf(rc.plan_t - road.lateral(p.car.segment, p.car.pos)) if passing else 0.0
		if passing and (not was or sd != side) and t_pass < 0.0:
			plans += 1
			# on the outside (right of the car, a left-hander) before the corner's end: its path speed against the car's
			if sd > 0.0 and seg < S_C1 and not rc._pp.is_empty():
				var dk: Dictionary = rc._pp.dk
				for i in range(maxi(seg, S_C0), S_C1 + 1):
					var kt: float = ai.curv[i] + float(dk.get(i, 0.0))
					var vp := minf(ai.profile_at(float(i)), ai.v_for_curv(kt, i)) if absf(kt) > absf(ai.curv[i]) + 2e-4 else ai.profile_at(float(i))
					if vp < ai.profile_at(float(i)) - S_DV: bad += 1; break
		was = passing; side = sd
		if seg >= S_C0 - 15 and seg <= S_C1 and rc.why == "path" and rc.cap < ai.car.v_long:
			capped += 1; cap_dv = maxf(cap_dv, ai.car.v_long - rc.cap)
		if seg >= S_C0 and seg <= S_C1: v_c = minf(v_c, ai.car.v_long)
		if t_pass < 0.0 and _d(ai, p) < -10.0: t_pass = run.ticks / 30.0; n_pass = seg
		if t_pass > 0.0 and run.ticks / 30.0 > t_pass + 2.0: break
	var ok := _common(ai, run) and bad == 0 and capped == 0 and t_pass > 0.0 and n_pass > S_C1 and n_pass <= S_PASS_NODE
	print("s inside AL1 %d ... %d (car %.0f m ahead on the inside line from node %d, %.1f m/s below the AI's profile, +%.1f m/s^2 at most): outside pass plans losing speed in the corner %d (of %d plans), path cap below the AI's speed in the corner %d ticks (max %.1f m/s), AI v min in the corner %.1f m/s, passed after %.1f s at node %d (%d ... %d), no-gain rejections %d, side gap min %.2f m, %s: %s" % [
		S_C0, S_C1, S_AHEAD, S_NODE, S_DV, S_ACC, bad, plans, capped, cap_dv, v_c, t_pass, n_pass, S_C1 + 1, S_PASS_NODE,
		ai.rc.nogain, run.side_gap, _flags(ai, run), "ok" if ok else "FAIL"])
	return ok

## The middle of the road at fractional node f (m right of the node line).
func _mid(f: float) -> float:
	var n := road.node(int(floorf(f)))
	return (road.verge_r[n] - road.verge_l[n]) * 0.5

## w: the game's wiring (the earlier bug: rc.others was only filled by this check, so in the game the AI ignored the
## player). An Opponent set up as main.gd does (player, set_road, per frame race_cars = main.gd _race_cars(): the
## player's car and every opponent's, humans = [the player's car]), then prepare() and one lockstep tick with the
## player's car ahead: the AI's rc.others holds the player's car (not its own), rc.players the human, its perception
## sees the player.
func _wiring() -> bool:
	var player := CarModel.new()
	player.load_pbs(pbs); player.set_track(road)
	var o := Opponent.new()
	o.car.load_pbs(pbs)
	o.player = player
	o.set_road(road)
	var s := road.start(40, 0.0)
	player.heading = s.heading; player.segment = s.segment; player.pos = s.pos; player.place_on_road()
	player.prev_pos = player.pos; player.prev_heading = player.heading; player.prev_height = player.height
	var cars: Array = [player]
	for c in [o.car]: cars.append(c)                     # main.gd _race_cars(): the player, then every opponent
	o.race_cars = cars; o.humans = [player]
	o.prepare()
	o.ai.tick()
	var rc := o.ai.rc
	var seen := false
	for ob: Dictionary in rc.obs: seen = seen or ob.car == player
	var ok: bool = rc.others.size() == 1 and rc.others[0] == player and rc.players == [player] and seen
	print("w wiring (Opponent.prepare with race_cars / humans as main.gd sets them): rc.others %d car(s), the player's %s, its own %s, rc.players the player %s, perception sees the player %s: %s" % [
		rc.others.size(), rc.others.has(player), rc.others.has(o.car), rc.players == [player], seen, "ok" if ok else "FAIL"])
	o.free()
	return ok
