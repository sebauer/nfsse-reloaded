## Car-to-car collisions (Reloaded's own, "option 2"; the game's version is in toolkit/docs/EXE.md "Car-to-car
## collisions"). Called once per physics tick after all car ticks (main.gd; only with two or more cars on a road).
## Pairs as in the game: cars within PAIR_NODES road nodes (circuits wrap), broad phase on the sum of the bounding
## radii (|half extents| of the .PDN crash box, CarModel.crash). Narrow phase: the two crash boxes as yaw-rotated
## rectangles in the top view (separating axis test) plus a height overlap test. Response: a two-body impulse at the
## contact point with both masses and yaw inertias (restitution RESTITUTION) and Coulomb friction (FRICTION), which
## changes only the velocity (so the longitudinal and lateral speed) and the yaw rate of each car; the tyre model
## then decides whether a car spins. Penetration is removed by a split positional correction (a share of it per
## tick, above a small slop), never by a velocity shove. Only very hard hits (normal impulse above CRASH_IMPULSE)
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
const YAW_GAIN := 1.5            # x the yaw rate change a driving car (not a crash body) gets from an impulse
const FRICTION := 0.4              # Coulomb mu in the contact: tangential impulse <= FRICTION x normal impulse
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
var last_events: Array = []        # this tick: {pos: Vector3, j: float, a: CarModel, b: CarModel, sound: bool, crash: bool}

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

## Velocity change dv (world x, z) and yaw rate change dw (rad/s) on one car.
static func _apply(c: CarModel, dv: Vector2, dw: float) -> void:
	if c.crashed:
		c.crash.vel += CrashBody.to_body(Vector3(dv.x, 0.0, dv.y))
		c.crash.w.y += dw
		return
	c.vel += dv
	var fwd := Vector2(sin(c.heading), cos(c.heading)); var lft := Vector2(cos(c.heading), -sin(c.heading))
	c.v_long = c.vel.dot(fwd); c.v_lat = c.vel.dot(lft)
	c.yaw = clampf(c.yaw + dw * YAW_GAIN * 180.0 / PI / CarModel.YAW_UNIT, -CarModel.YAW_MAX, CarModel.YAW_MAX)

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
static func centroid(poly: PackedVector2Array) -> Vector2:
	var a := 0.0; var c := Vector2.ZERO; var m := Vector2.ZERO
	for i in poly.size():
		var p0 := poly[i]; var p1 := poly[(i + 1) % poly.size()]
		var cr := p0.cross(p1)
		a += cr; c += (p0 + p1) * cr; m += p0
	if absf(a) < 1e-6: return m / maxf(poly.size(), 1)
	return c / (3.0 * a)

## Contact of two cars: null when they do not touch, else {n (unit, A -> B), pen (m), point}.
static func contact(a: CarModel, b: CarModel) -> Variant:
	var sa := a.crash.half; var sb := b.crash.half
	# height: a car in the air above the other does not touch it (boxes from the bottom up, 2 x half height)
	var ya := _bottom(a); var yb := _bottom(b)
	if ya + 2.0 * sa.y <= yb or yb + 2.0 * sb.y <= ya: return null
	var pa := _pos(a); var pb := _pos(b)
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
	var iia := a.crash.inv_i; var iib := b.crash.inv_i
	# normal impulse (B gets +j n, A -j n) when the contact points close
	var vrel := (_vel(b) + _perp(rb) * _omega(b)) - (_vel(a) + _perp(ra) * _omega(a))
	var vn := vrel.dot(n)
	var j := 0.0
	if vn < 0.0:
		var e := RESTITUTION if -vn > BOUNCE_MIN_V else 0.0
		var k := ima + imb + pow(_perp(ra).dot(n), 2) * iia + pow(_perp(rb).dot(n), 2) * iib
		j = -(1.0 + e) * vn / k
		# friction against the sliding of the contact points before the hit (as the crash body's impulse
		# 0x2a918 takes it), at most FRICTION x j and never more than stops that sliding
		var vt := vrel - n * vn
		var vtl := vt.length()
		var t := Vector2.ZERO; var jt := 0.0
		if vtl > 1e-4:
			t = vt / vtl
			var kt := ima + imb + pow(_perp(ra).dot(t), 2) * iia + pow(_perp(rb).dot(t), 2) * iib
			jt = minf(vtl / kt, FRICTION * j)
		# B gets p = j n - jt t, A gets -p
		var pv := n * j - t * jt
		_apply(a, -pv * ima, -_perp(ra).dot(pv) * iia)
		_apply(b, pv * imb, _perp(rb).dot(pv) * iib)
	# positional correction, split by inverse mass
	var corr := minf(maxf(float(c.pen) - SLOP, 0.0) * CORRECT, CORRECT_MAX)
	if corr > 0.0:
		_move(a, -n * corr * ima / (ima + imb))
		_move(b, n * corr * imb / (ima + imb))
	if j <= 0.0: return
	hits += 1; max_impulse = maxf(max_impulse, j)
	var ev := {pos = Vector3(pt.x, (_bottom(a) + _bottom(b)) * 0.5 + 0.5, pt.y), j = j, a = a, b = b,
		sound = false, crash = false}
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
