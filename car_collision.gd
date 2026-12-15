## Car-to-car collisions (Reloaded's own, "option 2"; the game's version is in toolkit/docs/EXE.md "Car-to-car
## collisions"). Called once per physics tick after all car ticks (main.gd; only with two or more cars on a road).
## Pairs as in the game: cars within PAIR_NODES road nodes (circuits wrap), broad phase on the sum of the bounding
## radii (|half extents| of the .PDN crash box, CarModel.crash). Narrow phase: the two crash boxes as yaw-rotated
## rectangles in the top view (separating axis test) plus a height overlap test. Response: a two-body impulse at the
## contact point with both masses and yaw inertias (restitution RESTITUTION) and Coulomb friction (FRICTION), which
## changes only the velocity (so the longitudinal and lateral speed) and the yaw rate of each car (x its yaw gain:
## yaw_gain, by where the contact is on the car and how fast it closes); the tyre model then decides whether a car
## spins. Penetration is removed by a split positional correction (a share of it per tick, above a small slop), never
## by a velocity shove. Only very hard hits (normal impulse above CRASH_IMPULSE)
## put the cars into the crash mode, with the kick from the hit (CarModel.crash_hit). Sound (slot by the impulse,
## the game's gate) and body shake (the game's +-min(j, 10)) as in the EXE. Every constant is described in
## docs/PORT_STATUS.md "Car-to-car collisions".
## Coordinates: Reloaded (x, z) as Vector2 (CarModel.pos), forward = (sin h, cos h), left = (cos h, -sin h); a
## positive yaw rate turns left, so a point r off the centre moves with w x perp(r), perp(r) = (r.y, -r.x).
class_name CarCollision
extends RefCounted

const PAIR_NODES := 2              # partners within this many road nodes (the game's pair walk 0x1c878)
const RESTITUTION := 0.1           # bounce of the normal impulse (the game: x 0.55 = (1 + 0.1) / 2, 0x2afb8)
const BOUNCE_MIN_V := 1.0          # m/s closing speed below which there is no bounce at all (resting contact)
const YAW_GAIN := 1.5              # x the yaw rate change a driving car (not a crash body) gets from an impulse on its side
const YAW_GAIN_FRONT := 0.5        # ... on its side ahead of the centre (blended over +-SIDE_Z m along the car)
const SIDE_Z := 0.5                # m
const YAW_GAIN_END := 0.15         # ... on its front / rear face (a bump from behind) at a closing speed up to END_V_LO
                                   # (was 0.25 until 2026-12-09, see yaw_gain "Softer face contacts")
const END_V_LO := 6.0              # m/s closing speed up to which a face contact turns the car by YAW_GAIN_END only ... (was 3.0)
const END_V_HI := 13.0             # ... rising to YAW_GAIN here (a hard hit from behind may spin the car) (was 10.0)
                                   # The three above hold for a REAR face (the car that is hit). A FRONT face (the hitter):
const YAW_GAIN_END_FRONT := 0.2    # ... on its front face up to END_V_LO_FRONT closing speed (higher: the hitter turns more)
const END_V_LO_FRONT := 4.5        # m/s closing speed from which the front face's gain rises (lower: medium hits turn the hitter sooner)
const END_V_HI_FRONT := 11.5       # ... to YAW_GAIN here
const HIT_LOSS := 0.5              # the hitter's extra speed loss per m/s of closing speed above HIT_V (higher: hitting costs more)
const HIT_V := 4.0                 # m/s closing speed up to which a hit costs the hitter nothing extra (lower: lighter bumps cost too)
const HIT_SLOW_LO := 5.0           # m/s the hit car's speed along the hitter's axis below which the hitter pays nothing (the crash punishes)
const HIT_SLOW_HI := 12.0          # ... from which it pays all (extra loss and front-face yaw gain); lower: slower hit cars cost too
const REST_V_LO := 0.5             # m/s closing speed below which a contact is resting: REST_SHARE of the yaw gain ...
const REST_V_HI := 2.0             # ... rising to the full gain here (a real hit)
const REST_SHARE := 0.2             # (see yaw_gain)
const END_COS_LO := 0.6            # |cos| of the normal's angle to the car's axis: below this a side contact ...
const END_COS_HI := 0.85           # ... above this a face contact (blended between)
const FRICTION := 0.1              # Coulomb mu in the contact: tangential impulse <= FRICTION x normal impulse. Was 0.4
                                   # (owner 2026-12-10, "friction is not a collision": at 0.4 a car pressed 1 m into another's
                                   # side lost 12 of its 14 m lead in 5 s; at 0.1 4 m; the game's 0x2afb8 has none)
const SLOP := 0.02                 # m of penetration left alone (no correction below it: no jitter)
const CORRECT := 0.4               # share of the penetration above SLOP removed per tick, split by inverse mass
const CORRECT_MAX := 0.3           # m per tick at most (a deep head-on overlap is not pushed apart at once)
const CRASH_IMPULSE := 20.0        # normal impulse above which both cars go into the crash mode (game: 13 / 16)
const KICK_W := 3.85               # crash kick: rad/s about up x n (the game's side term [0xa5bc], direction from the hit)
const KICK_KEEP_W := 0.35          # crash kick: share of the angular velocity kept ([0xa5b8])
const KICK_UP := 5.7               # crash kick: m/s up ([0xa5c4])
const SOUND_GATE := 0.4            # [0xa5d4]: a contact sound needs an impulse of at least this ...
const SOUND_GATE_ADD := 0.5        # ... after a sound the impulse + this ...
const SOUND_GATE_TICKS := 10       # ... for this many ticks ([0xa5d0])
const SHAKE_MAX := 10.0            # body shake amplitude min(j, this) in game angle units (+0x429 / +0x42d)
const SHAKE_TICKS := 0x1c          # shake counters +0x427 / +0x428

var gate := SOUND_GATE             # [0xa5d4]
var gate_wait := 0                 # [0xa5d0]
var rng := RandomNumberGenerator.new()    # signs of the body shake (0x52580(10) > 5), seeded: reproducible
var contacts := 0                  # statistics: contact ticks, impulses, crashes since the start
var hits := 0
var crashes := 0
var max_impulse := 0.0
var last_events: Array = []        # this tick: {pos: Vector3, j: float, a: CarModel, b: CarModel, sound: bool, crash: bool,
                                   # for checks: jt (friction impulse), n (A -> B), pen, corr (m), vn (closing, m/s, < 0),
                                   # dyaw_a / dyaw_b (yaw change, CarModel.YAW_UNIT)}

func _init() -> void:
	rng.seed = 0x1c6a4

func reset() -> void:
	gate = SOUND_GATE; gate_wait = 0; contacts = 0; hits = 0; crashes = 0; max_impulse = 0.0
	last_events.clear()

## One tick: every pair of `cars` (CarModel, on the same road) that touches is resolved at once and written back,
## in the order of their road nodes (a car in several pairs sees the earlier results, as in the game).
func step(cars: Array) -> void:
	last_events.clear()
	if gate_wait > 0: gate_wait -= 1
	else: gate = SOUND_GATE
	if cars.size() < 2: return
	var list := cars.duplicate()
	list.sort_custom(func(x: CarModel, y: CarModel) -> bool: return x.segment < y.segment)
	for i in list.size():
		for k in range(i + 1, list.size()):
			var a: CarModel = list[i]; var b: CarModel = list[k]
			if a.track != b.track: continue
			if a.track != null and _node_gap(a, b) > PAIR_NODES: continue     # flat ground (tests): no nodes
			var r := a.crash.half.length() + b.crash.half.length()
			var d := _pos(b) - _pos(a)
			if absf(d.x) >= r or absf(d.y) >= r: continue
			_pair(a, b)

static func _node_gap(a: CarModel, b: CarModel) -> int:
	var g := absi(b.segment - a.segment)
	if a.track.closed: g = mini(g, a.track.count - g)
	return g

# --- the car state the collision sees (a crashing car: its body) ---

static func _pos(c: CarModel) -> Vector2:
	if c.crashed: return Vector2(c.crash_pos.x, c.crash_pos.z)
	return c.pos

static func _prev_pos(c: CarModel) -> Vector2:
	if c.crashed: return Vector2(c.prev_crash_pos.x, c.prev_crash_pos.z)
	return c.prev_pos

static func _bottom(c: CarModel) -> float:
	return c.crash_pos.y if c.crashed else c.height

## The bottom of a car's box carried along its road plane to the point p (between the two cars): on a slope the
## centres of two cars nose to tail differ by more than the box height (AL1 node 1200: 1.2 ... 1.7 m over 4 ... 6 m),
## and the plain heights let them overlap 0.9 m in the top view before they touched. Flat ground (tests): the height.
static func _bottom_at(c: CarModel, p: Vector2) -> float:
	var y := _bottom(c)
	if c.track == null: return y
	var q := _pos(c)
	return y + c.track.height(c.segment, p) - c.track.height(c.segment, q)

static func _vel(c: CarModel) -> Vector2:
	if c.crashed:
		var v := CrashBody.from_body(c.crash.vel)
		return Vector2(v.x, v.z)
	return c.vel

## Yaw rate in rad/s, positive = left (the body: w.y, the same axis in both spaces).
static func _omega(c: CarModel) -> float:
	if c.crashed: return c.crash.w.y
	return c.yaw * CarModel.YAW_UNIT * PI / 180.0

static func _perp(r: Vector2) -> Vector2:
	return Vector2(r.y, -r.x)

## How much of the rigid yaw change a driving car takes from this contact (its yaw gain; r = contact point - centre,
## n the normal, closing = closing speed of the contact points, m/s):
## - on its side (normal across the car) behind the centre (a push on the rear quarter, PIT-like): the full YAW_GAIN;
##   ahead of the centre (the nose of a car coming alongside, the hitter's front corner) YAW_GAIN_FRONT, blended over
##   +-SIDE_Z m along the car;
## - on its front or rear face (normal along the car: a bump from behind, the bumper of the car in front):
##   on the rear face YAW_GAIN_END, rising to YAW_GAIN with the closing speed from END_V_LO to END_V_HI (a hard hit
##   from behind may still turn the car round); on the front face YAW_GAIN_END_FRONT and END_V_LO_FRONT ...
##   END_V_HI_FRONT (the hitter turns sooner than the car it hits), blended over +-SIDE_Z m along the car;
## blended over the normal's angle to the car's axis (END_COS_LO ... END_COS_HI = |cos| of it): a corner sits between.
## A resting contact (closing speed below REST_V_LO: cars pressed together, every tick a small impulse) takes only
## REST_SHARE of that, rising to all of it at REST_V_HI: its push still moves the car sideways (the tyres react), but
## its small yaw kicks no longer add up tick by tick into a spin (with REST_SHARE 1, two cars side by side in a corner
## leaning on each other: one turned by 26 ... 51 deg, AL1 node 1192).
## Why: the impulse is rigid, the tyres have no say during it; a light bump (1 ... 3 m/s) on a bumper 2 m from the
## centre, through its friction and a small side offset, gave both cars +-70 deg/s at once (x 1.5), which the tyre model
## and the driver's counter-steering turned into a spin (AL1 node 1200, measured 2026-12-08).
## The values of this paragraph hold for the REAR face (the car that is hit) since 2026-12-10; the FRONT face (the
## hitter) has its own, half way back: YAW_GAIN_END_FRONT 0.2, END_V_LO_FRONT / END_V_HI_FRONT 4.5 / 11.5 (see hitter),
## scaled by `pay` (hit_scale: 0 = the rear-face values on the front face too, as before 2026-12-10).
## Softer face contacts (owner 2026-12-09: such bumps happen quickly, a collision like this should not spin a car so
## easily, even if it is physically right): the owner's drive log (AL2 node 1386, TSUPRA into the F512TR's rear corner,
## 6.75 m/s closing, 1.2 m off its axis, in a corner at about 97 % of the AI's profile, j = 3) spun the AI about 340 deg.
## The tyres there were at their limit and held the yaw the hit gave (no damping until counter-steered), so only a
## smaller kick helps: YAW_GAIN_END 0.25 -> 0.1 and the ramp END_V_LO / END_V_HI 3 ... 10 -> 7.5 ... 15 m/s. Rebuilt
## from the log's states: the AI's extra rotation within 3 s 128 -> 15 deg (controls held) and 86 -> 26 deg (AI driving).
## From 15 m/s closing on the gain is the full one as before (hard hits from behind spin as they did); side contacts
## (rubbing, a push on the rear quarter) are untouched. The tables before / after: docs/PORT_STATUS.md.
static func yaw_gain(c: CarModel, n: Vector2, r: Vector2, closing: float, pay := 1.0) -> float:
	var fwd := Vector2(sin(c.heading), cos(c.heading))
	var end := smoothstep(END_COS_LO, END_COS_HI, absf(n.dot(fwd)))
	var z := r.dot(fwd)
	var rest := lerpf(REST_SHARE, 1.0, smoothstep(REST_V_LO, REST_V_HI, closing))
	var g_side := lerpf(YAW_GAIN, YAW_GAIN_FRONT, smoothstep(-SIDE_Z, SIDE_Z, z)) * rest
	var g_rear := lerpf(YAW_GAIN_END, YAW_GAIN, smoothstep(END_V_LO, END_V_HI, closing))
	var g_front := lerpf(YAW_GAIN_END_FRONT, YAW_GAIN, smoothstep(END_V_LO_FRONT, END_V_HI_FRONT, closing))
	if pay < 1.0: g_front = lerpf(g_rear, g_front, pay)
	var g_end := lerpf(g_rear, g_front, smoothstep(-SIDE_Z, SIDE_Z, z)) * rest
	return lerpf(g_side, g_end, end)

## How much of a hitter car `c` is in this contact, 0 ... 1 (owner 2026-12-10: another car must not pay as a brake, the
## risk of running into a car belongs to the one that does it). The product of
## - the contact is on its FRONT face: the normal along the car (END_COS_LO ... END_COS_HI, as yaw_gain: a front
##   corner against a side sits between, no jump) and the contact point ahead of its centre (+-SIDE_Z);
## - it closes: the share of the closing speed that is its own contact point moving towards the other car (`own`,
##   m/s along the normal towards the other; 0 ... 1). A car hit by one that reverses or slides backwards into its
##   front does not close (0); from behind the hitter closes all of it (the car in front moves away: 1); head-on
##   each car has its share (two equal speeds: half each).
## A crash body is never a hitter (it has no driving speed to lose); a driving car that runs into a wreck or into a
## car pinned at a wall is.
static func hitter(c: CarModel, n: Vector2, r: Vector2, own: float, closing: float) -> float:
	if c.crashed or closing <= 0.0: return 0.0
	var fwd := Vector2(sin(c.heading), cos(c.heading))
	var face := smoothstep(END_COS_LO, END_COS_HI, absf(n.dot(fwd))) * smoothstep(-SIDE_Z, SIDE_Z, r.dot(fwd))
	return face * clampf(own / closing, 0.0, 1.0)

## How much of the hitter's penalty (extra loss, front-face yaw gain) car `c` pays against `other`, 0 ... 1: by the
## other car's speed along c's own axis, nothing below HIT_SLOW_LO, all from HIT_SLOW_HI (owner 2026-12-10: fast action
## racing; running at full speed into a standing car gives a crash, and that is legitimate: there the crash physics
## punishes, not the penalty; the penalty is only against using a moving car as a brake). Head-on there is no car that
## is hit: the other car's speed along c's axis is negative (it comes towards c), so c pays nothing either.
static func hit_scale(c: CarModel, other: CarModel) -> float:
	var fwd := Vector2(sin(c.heading), cos(c.heading))
	return smoothstep(HIT_SLOW_LO, HIT_SLOW_HI, _vel(other).dot(fwd))

## The hitter's extra speed loss (m/s, along its own axis): HIT_LOSS x (closing - HIT_V) x its hitter share, at most
## the forward speed it has left (its speed is never turned round). Only this car pays: the other car gets the
## impulse and nothing else. A resting contact closes far below HIT_V, so the loss is taken on the hit, not again on
## the ticks the cars stay together.
static func _hit_loss(c: CarModel, share: float, closing: float) -> float:
	if share <= 0.0 or closing <= HIT_V: return 0.0
	var fwd := Vector2(sin(c.heading), cos(c.heading))
	var dv := minf(HIT_LOSS * (closing - HIT_V) * share, maxf(_vel(c).dot(fwd), 0.0))
	if dv > 0.0: _apply(c, -fwd * dv, 0.0)
	return dv

## Velocity change dv (world x, z) and yaw rate change dw (rad/s, the yaw gain already in it) on one car.
static func _apply(c: CarModel, dv: Vector2, dw: float) -> void:
	if c.crashed:
		c.crash.vel += CrashBody.to_body(Vector3(dv.x, 0.0, dv.y))
		c.crash.w.y += dw
		return
	c.vel += dv
	var fwd := Vector2(sin(c.heading), cos(c.heading)); var lft := Vector2(cos(c.heading), -sin(c.heading))
	c.v_long = c.vel.dot(fwd); c.v_lat = c.vel.dot(lft)
	c.yaw = clampf(c.yaw + dw * 180.0 / PI / CarModel.YAW_UNIT, -CarModel.YAW_MAX, CarModel.YAW_MAX)

static func _move(c: CarModel, d: Vector2) -> void:
	c.pos += d
	if c.crashed:
		c.crash.pos += CrashBody.to_body(Vector3(d.x, 0.0, d.y))
		c.crash_pos += Vector3(d.x, 0.0, d.y)

## Corners of a car's box in the top view (counter-clockwise or clockwise, consistent).
static func corners(p: Vector2, h: float, half: Vector3) -> PackedVector2Array:
	var f := Vector2(sin(h), cos(h)) * half.z; var l := Vector2(cos(h), -sin(h)) * half.x
	return PackedVector2Array([p + f + l, p + f - l, p - f - l, p - f + l])

## Separating axis test of two rectangles: per axis (A forward, A left, B forward, B left) the overlap of the
## projections (<= 0: separated) and the signed centre distance along it (B - A).
static func sat(pa: Vector2, ha: float, sa: Vector3, pb: Vector2, hb: float, sb: Vector3) -> Dictionary:
	var fa := Vector2(sin(ha), cos(ha)); var la := Vector2(cos(ha), -sin(ha))
	var fb := Vector2(sin(hb), cos(hb)); var lb := Vector2(cos(hb), -sin(hb))
	var axes := [fa, la, fb, lb]
	var over := PackedFloat32Array(); var dist := PackedFloat32Array()
	var d := pb - pa
	for u: Vector2 in axes:
		var ra := sa.z * absf(fa.dot(u)) + sa.x * absf(la.dot(u))
		var rb := sb.z * absf(fb.dot(u)) + sb.x * absf(lb.dot(u))
		var du := d.dot(u)
		over.append(ra + rb - absf(du)); dist.append(du)
	return {axes = axes, over = over, dist = dist}

## Overlap polygon of two convex polygons (Sutherland-Hodgman, clip `subject` by every edge of `clip`).
static func clip_polygon(subject: PackedVector2Array, clip: PackedVector2Array) -> PackedVector2Array:
	var out := subject
	# orientation of the clip polygon: inside = the side of its centre
	var centre := Vector2.ZERO
	for q in clip: centre += q
	centre /= clip.size()
	for i in clip.size():
		if out.is_empty(): break
		var e0 := clip[i]; var e1 := clip[(i + 1) % clip.size()]
		var en := _perp(e1 - e0)
		if en.dot(centre - e0) < 0.0: en = -en
		var inp := out; out = PackedVector2Array()
		for k in inp.size():
			var p0 := inp[k]; var p1 := inp[(k + 1) % inp.size()]
			var d0 := en.dot(p0 - e0); var d1 := en.dot(p1 - e0)
			if d0 >= 0.0: out.append(p0)
			if (d0 >= 0.0) != (d1 >= 0.0):
				out.append(p0 + (p1 - p0) * (d0 / (d0 - d1)))
	return out

## Area centroid of a polygon (vertex mean when it is degenerate).
## Relative to the first vertex: Vector2 is 32-bit, and with world coordinates of a few km the cross products (~1e7)
## lost the whole area of a light contact (~0.01 m^2): the "centroid" landed km away, its lever arm turned a tiny
## impulse into a full yaw kick (measured on AL1 node 1200: contact point 2 km off, yaw +100 deg/s from j = 1.1).
static func centroid(poly: PackedVector2Array) -> Vector2:
	if poly.is_empty(): return Vector2.ZERO
	var o := poly[0]
	var a := 0.0; var c := Vector2.ZERO; var m := Vector2.ZERO
	for i in poly.size():
		var p0 := poly[i] - o; var p1 := poly[(i + 1) % poly.size()] - o
		var cr := p0.cross(p1)
		a += cr; c += (p0 + p1) * cr; m += p0
	if absf(a) < 1e-6: return o + m / poly.size()
	return o + c / (3.0 * a)

## Contact of two cars: null when they do not touch, else {n (unit, A -> B), pen (m), point}.
static func contact(a: CarModel, b: CarModel) -> Variant:
	var sa := a.crash.half; var sb := b.crash.half
	# height: a car in the air above the other does not touch it (boxes from the bottom up, 2 x half height)
	var pa := _pos(a); var pb := _pos(b)
	var mid := (pa + pb) * 0.5
	var ya := _bottom_at(a, mid); var yb := _bottom_at(b, mid)
	if ya + 2.0 * sa.y <= yb or yb + 2.0 * sb.y <= ya: return null
	var cur := sat(pa, a.heading, sa, pb, b.heading, sb)
	var over: PackedFloat32Array = cur.over
	for o in over:
		if o <= 0.0: return null
	# normal: the axis of first contact, i.e. one that still separated the boxes on the last tick (a deep head-on
	# overlap must not pick the side axis); among those, and else among all, the one with the least overlap
	var prev := sat(_prev_pos(a), a.prev_heading, sa, _prev_pos(b), b.prev_heading, sb)
	var po: PackedFloat32Array = prev.over
	var best := -1
	for i in 4:
		if po[i] <= 0.0 and (best < 0 or over[i] < over[best]): best = i
	if best < 0:
		for i in 4:
			if best < 0 or over[i] < over[best]: best = i
	var u: Vector2 = cur.axes[best]
	var n := u if cur.dist[best] >= 0.0 else -u
	var poly := clip_polygon(corners(pa, a.heading, sa), corners(pb, b.heading, sb))
	var point := (pa + pb) * 0.5 if poly.is_empty() else centroid(poly)
	return {n = n, pen = over[best], point = point}

## Resolves one pair.
func _pair(a: CarModel, b: CarModel) -> void:
	var c: Variant = contact(a, b)
	if c == null: return
	contacts += 1
	var n: Vector2 = c.n; var pt: Vector2 = c.point
	var ra := pt - _pos(a); var rb := pt - _pos(b)
	var ima := a.crash.inv_m; var imb := b.crash.inv_m
	# normal impulse (B gets +j n, A -j n) when the contact points close
	var vrel := (_vel(b) + _perp(rb) * _omega(b)) - (_vel(a) + _perp(ra) * _omega(a))
	var vn := vrel.dot(n)
	# each driving car turns by its yaw gain x the rigid yaw change (yaw_gain): the impulse is computed with that
	# response (inverse yaw inertia x gain), so it stops the closing exactly instead of leaving a rest that comes back
	# as a new impulse next tick (a crash body: its own inertia)
	var pay_a := hit_scale(a, b); var pay_b := hit_scale(b, a)
	var ga := 1.0 if a.crashed else yaw_gain(a, n, ra, -vn, pay_a)
	var gb := 1.0 if b.crashed else yaw_gain(b, n, rb, -vn, pay_b)
	var iia := a.crash.inv_i * ga; var iib := b.crash.inv_i * gb
	var j := 0.0; var jt := 0.0; var loss_a := 0.0; var loss_b := 0.0; var j_ai := 0.0
	var ya0 := a.yaw; var yb0 := b.yaw
	if vn < 0.0:
		var e := RESTITUTION if -vn > BOUNCE_MIN_V else 0.0
		var k := ima + imb + pow(_perp(ra).dot(n), 2) * iia + pow(_perp(rb).dot(n), 2) * iib
		j = -(1.0 + e) * vn / k
		# the impulse the racers' AI judges the contact by (AiDriver.contact): with the masses it assumes (a traffic
		# car's box estimate, not its PDN values: the AI does not tell obstacles by mass); for racers the same j
		j_ai = j
		if a.crash.ai_inv_m != ima or b.crash.ai_inv_m != imb or a.crash.ai_inv_i != a.crash.inv_i or b.crash.ai_inv_i != b.crash.inv_i:
			var k_ai := a.crash.ai_inv_m + b.crash.ai_inv_m + pow(_perp(ra).dot(n), 2) * a.crash.ai_inv_i * ga \
				+ pow(_perp(rb).dot(n), 2) * b.crash.ai_inv_i * gb
			j_ai = -(1.0 + e) * vn / k_ai
		# friction against the sliding of the contact points before the hit (as the crash body's impulse
		# 0x2a918 takes it), at most FRICTION x j and never more than stops that sliding
		var vt := vrel - n * vn
		var vtl := vt.length()
		var t := Vector2.ZERO
		if vtl > 1e-4:
			t = vt / vtl
			var kt := ima + imb + pow(_perp(ra).dot(t), 2) * iia + pow(_perp(rb).dot(t), 2) * iib
			jt = minf(vtl / kt, FRICTION * j)
		# B gets p = j n - jt t, A gets -p
		# who runs into whom, from the speeds before the impulse
		var ha := hitter(a, n, ra, (_vel(a) + _perp(ra) * _omega(a)).dot(n), -vn) * pay_a
		var hb := hitter(b, n, rb, -(_vel(b) + _perp(rb) * _omega(b)).dot(n), -vn) * pay_b
		var pv := n * j - t * jt
		_apply(a, -pv * ima, -_perp(ra).dot(pv) * iia)
		_apply(b, pv * imb, _perp(rb).dot(pv) * iib)
		loss_a = _hit_loss(a, ha, -vn); loss_b = _hit_loss(b, hb, -vn)
	# positional correction, split by inverse mass
	var corr := minf(maxf(float(c.pen) - SLOP, 0.0) * CORRECT, CORRECT_MAX)
	if corr > 0.0:
		_move(a, -n * corr * ima / (ima + imb))
		_move(b, n * corr * imb / (ima + imb))
	if j <= 0.0: return
	hits += 1; max_impulse = maxf(max_impulse, j)
	var ev := {pos = Vector3(pt.x, (_bottom(a) + _bottom(b)) * 0.5 + 0.5, pt.y), j = j, j_ai = j_ai, a = a, b = b,
		sound = false, crash = false, jt = jt, n = n, pen = float(c.pen), corr = corr, vn = vn,
		dyaw_a = a.yaw - ya0, dyaw_b = b.yaw - yb0, loss_a = loss_a, loss_b = loss_b}
	# sound and body shake (0x1c6a4): only above the gate, shared by all pairs
	if j >= gate:
		ev.sound = true
		gate = j + SOUND_GATE_ADD; gate_wait = SOUND_GATE_TICKS
		var amp := minf(j, SHAKE_MAX)
		var roll := amp if rng.randi_range(0, 9) > 5 else -amp
		var pitch := amp if rng.randi_range(0, 9) > 5 else -amp
		for car: CarModel in [a, b]:
			if car.crashed: continue
			car.shake_roll_amp = roll if car == a else -roll
			car.shake_pitch_amp = pitch
			car.shake_roll_n = SHAKE_TICKS; car.shake_pitch_n = SHAKE_TICKS
	# a very hard hit: both cars into the crash mode, each kicked away along the impulse it got
	if j > CRASH_IMPULSE:
		ev.crash = true; crashes += 1
		a.crash_hit(-n)
		b.crash_hit(n)
	last_events.append(ev)
