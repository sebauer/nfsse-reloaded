## The rigid body of the game's crash mode (car mode 4; the body struct at car +0xc0), as a float port.
## Everything here is in the game's body space: (TRI x, y, -TRI z), right-handed. Reloaded's world is
## (-TRI x, y, TRI z), the same space turned by 180 degrees about y: to_body / from_body map positions,
## velocities and angular velocities alike ((x, y, z) -> (-x, y, -z)).
## Matrix rows (body +0x00 .. +0x20): m0 = the car's right, m1 = its up, m2 = its back, in world axes.
## The angular velocity w is in world axes too; the rows turn about it by the right-hand rule.
## See toolkit/docs/EXE.md "Crash mode" and car_model.gd (_crash_start, _crash_tick).
class_name CrashBody
extends RefCounted

const DT := 0x888 / 65536.0          # 1/30 s: no 1.25 factor in the body integrator (0x2c9c0)
const G_TICK := 0x53b6 / 65536.0     # gravity per tick 0.327 m/s (0x2ca41), the same as the car's 1 g step
const G := 0x9cf5c / 65536.0         # 9.81, vertical speed correction after a push (0x2a8b5)
const RESTITUTION := 0x7333 / 65536.0  # [0xa684] 0.45
const FRICTION := 0xcccc / 65536.0   # [0xa688] 0.8
const TIMER := 300                   # body +0x80 at the crash start (0x1cb8f)
const REST_V := 0xcccc / 65536.0     # [0xa5a4] 0.8 m/s: rest damping below this speed per axis
const REST_W := 0x13333 / 65536.0    # [0xa5a8] 1.2 rad/s
const REST_TILT := 0x8f5 / 65536.0   # [0xa5ac] 0.035
const SLOW := 1.5                    # 0x18000: the countdown runs faster below this per axis (0x1dc3d)
const UPRIGHT := 0xf70a / 65536.0    # 0.966: the up axis this close to the road's normal (0x1dd85)
const SIDE := 0x8f5 / 65536.0        # 0.035: or this close to the road plane (on its side)
const FACING := 0xb333 / 65536.0     # 0.7: drive on only when the car faces this much along the road (0x1ddb4)
const CEILING := 7.0                 # tunnel ceiling height above the node, mode 4 nodes (0x1d364)
const WALL_EXTRA := 1.0              # [0xa5c8]: crash walls this far beyond the barrier distance ...
const WALL_EXTRA_FENCE := 3.25       # [0xa5cc]: ... or this far where the side has a fence type (not mode 5)

var m0 := Vector3.RIGHT              # right
var m1 := Vector3.UP                 # up
var m2 := Vector3.BACK               # back
var pos := Vector3.ZERO              # centre of mass (+0x24)
var vel := Vector3.ZERO              # +0x30, m/s
var w := Vector3.ZERO                # +0x3c, rad/s
var half := Vector3(0.962, 0.574, 2.2617)   # half extents x width, y height, z length (+0x74, PDN +0x00)
var inv_m := 1.0 / 1.0395            # +0x68, 1 / PDN +0x10
var inv_i := 1.0 / 2.0345            # +0x6c, 1 / PDN +0x0c (one scalar inertia for all axes)
var mass := 1.0395                   # +0x60 (the impact sound needs it below 8)
var ai_inv_m := 1.0 / 1.0395         # 1 / mass and 1 / inertia the racers' AI judges a contact by (car_collision.gd
var ai_inv_i := 1.0 / 2.0345         # j_ai): inv_m / inv_i, a traffic car's box estimate instead of its PDN values
var timer := 0                       # +0x80
var dist := 0.0                      # [0xa670]: signed distance of the deepest corner of the last plane test
var impulse := 0.0                   # [0xa66c]: normal impulse of the last plane test, 0 = none
var contact_vel := Vector3.ZERO      # [0x4b4c4]: velocity of the contact point after the last impulse

static func to_body(v: Vector3) -> Vector3:
	return Vector3(-v.x, v.y, -v.z)

static func from_body(v: Vector3) -> Vector3:
	return Vector3(-v.x, v.y, -v.z)

## --- the road frame in 16.16 fixed point, as the game computes it (its truncations move the road plane by
## a few mm and shorten up / forward by about 2 %, which the end checks of the crash see) ---

## 16.16 division as the game's idiv pair: (a << 16) / b, truncated towards zero.
static func fx_div(a: int, b: int) -> int:
	@warning_ignore("integer_division")
	return (a * 65536) / b

## 0x3e784 with edx = 8: Newton iteration from x until a step changes the root by less than 256 (1/256).
static func fx_sqrt(x: int) -> int:
	if x == 0: return 0
	var s := x
	while true:
		var old := s
		s = ((s + fx_div(x, s)) & 0xffffffff) >> 1
		if (((old - s) & 0xffffffff) >> 8) == 0: break
	return s

static func _fx(v: Vector3) -> Vector3i:
	return Vector3i(roundi(v.x * 65536.0), roundi(v.y * 65536.0), roundi(v.z * 65536.0))

static func _fl(v: Vector3i) -> Vector3:
	return Vector3(v.x, v.y, v.z) / 65536.0

## Road frame of node a (0x7dbd8), from TRI-space values: point a, right vector (node +0x1c words x 2),
## forward = (b - a) x (1/|b - a| >> 8) (0x2c25c), up = forward x right; all products of two 16.16 values
## as (x >> 8) x (y >> 8). Returned in body space (z negated): {p, right, up, fwd} as Vector3i (16.16) and
## {pf, rf, uf, ff} as floats.
static func road_frame(a: Vector3, b: Vector3, right: Vector3) -> Dictionary:
	var p := _fx(a)
	var r := Vector3i(roundi(right.x * 32768.0) * 2, roundi(right.y * 32768.0) * 2, roundi(right.z * 32768.0) * 2)
	var d := _fx(b) - p
	var dx := d.x >> 8; var dy := d.y >> 8; var dz := d.z >> 8
	var l := fx_sqrt(dx * dx + dy * dy + dz * dz)
	var f := d
	if l != 0:
		var k := fx_div(0x10000, l) >> 8
		f = Vector3i(dx * k, dy * k, dz * k)
	var u := Vector3i((f.y >> 8) * (r.z >> 8) - (r.y >> 8) * (f.z >> 8),
		(f.z >> 8) * (r.x >> 8) - (r.z >> 8) * (f.x >> 8),
		(f.x >> 8) * (r.y >> 8) - (f.y >> 8) * (r.x >> 8))
	p.z = -p.z; r.z = -r.z; f.z = -f.z; u.z = -u.z
	return {p = p, right = r, up = u, fwd = f, pf = _fl(p), rf = _fl(r), uf = _fl(u), ff = _fl(f)}

## Point of a crash wall (0x1d1ad / 0x1d2cf): node point + right x dist, dist in 16.16, (dist >> 8) x (right >> 8).
static func wall_point(fr: Dictionary, dist: int) -> Vector3:
	var p: Vector3i = fr.p; var r: Vector3i = fr.right
	var k := dist >> 8
	return _fl(p + Vector3i(k * (r.x >> 8), k * (r.y >> 8), k * (r.z >> 8)))

## PDN values (SIMDATA/CARFAMS/<car>.PDN, decoded: +0x00..+0x08 half extents, +0x0c inertia, +0x10 mass).
func setup(half_extents: Vector3, mass_raw: float, inertia_raw: float) -> void:
	half = half_extents; mass = mass_raw
	inv_m = 1.0 / mass_raw; inv_i = 1.0 / inertia_raw
	ai_inv_m = inv_m; ai_inv_i = inv_i

## Car basis in Reloaded axes (columns: x left, y up, z forward) from the rows and back.
func reloaded_basis() -> Basis:
	return Basis(-from_body(m0), from_body(m1), -from_body(m2))

func set_reloaded_basis(b: Basis) -> void:
	m0 = to_body(-b.x); m1 = to_body(b.y); m2 = to_body(-b.z)

## 0x2c9c0: position with the old velocity, velocity -1/64 and gravity, rows turned by |w| dt about w.
func integrate() -> void:
	pos += vel * DT
	vel -= vel / 64.0
	vel.y -= G_TICK
	var a := w.length()
	if a > 0.0:
		var ax := w / a
		m0 = m0.rotated(ax, a * DT); m1 = m1.rotated(ax, a * DT); m2 = m2.rotated(ax, a * DT)

## 0x2c584: row 0 normalised (one Newton step: x 2 / (|r|^2 + 1)), row 2 = row 0 x row 1 normalised the
## same way, row 1 = row 2 x row 0.
func orthonormalize() -> void:
	m0 *= 2.0 / (m0.length_squared() + 1.0)
	var r2 := m0.cross(m1)
	m2 = r2 * (2.0 / (r2.length_squared() + 1.0))
	m1 = m2.cross(m0)

## The game multiplies most 16.16 values as (a >> 8) x (b >> 8): both operands cut to 1/256 (towards minus
## infinity). q8 does that cut; the collision code below keeps every one of them (they move a box corner by
## several mm, the penetration by a few percent), the rest stays in floats.
static func q8(x: float) -> float:
	return floorf(x * 256.0) / 256.0

static func q8v(v: Vector3) -> Vector3:
	return Vector3(q8(v.x), q8(v.y), q8(v.z))

## Dot product of two vectors cut to 1/256 each.
static func dot8(a: Vector3, b: Vector3) -> float:
	return q8v(a).dot(q8v(b))

## Cross product of two vectors cut to 1/256 each.
static func cross8(a: Vector3, b: Vector3) -> Vector3:
	return q8v(a).cross(q8v(b))

## 0x2a334: collision with the plane through p with normal n (pointing to the free side). The deepest
## corner of the box: if it is behind the plane, the body moves out by half the depth along n; if the
## corner still moves into the plane, an impulse (0x2a918). A push with an upward part takes vertical
## speed off as if the body had climbed it against gravity. Returns the normal impulse (0 = none).
func plane(n: Vector3, p: Vector3) -> float:
	impulse = 0.0
	var h := q8v(half)
	var p0 := q8(dot8(m0, n)) * h.x; var p1 := q8(dot8(m1, n)) * h.y; var p2 := q8(dot8(m2, n)) * h.z
	var s0 := 1.0 if p0 < 0.0 else -1.0
	var s1 := 1.0 if p1 < 0.0 else -1.0
	var s2 := 1.0 if p2 < 0.0 else -1.0
	dist = dot8(n, pos - p) + p0 * s0 + p1 * s1 + p2 * s2
	if dist >= 0.0: return 0.0
	var corner := pos + q8v(m0) * (h.x * s0) + q8v(m1) * (h.y * s1) + q8v(m2) * (h.z * s2)
	var push := n * (-dist / 2.0)
	pos += push
	var r := corner - pos
	var vc := vel + cross8(w, r)
	if dot8(vc, n) < 0.0:
		_impulse(corner, vc, n)
		contact_vel = vel + cross8(w, r)
	if push.y > 0.0:
		var b := 2.0 * G * push.y
		var v2 := vel.y * vel.y
		if b > v2: vel.y = 0.0
		else: vel.y = sqrt(v2 - b) * (1.0 if vel.y > 0.0 else -1.0)
	return impulse

## 0x2a918: impulse at the contact point c with its velocity vc. Normal part j with restitution 0.45 over
## (1/m + |r x n|^2 / I) / 2; friction 0.8 j against the sliding direction, cut so it does not reverse the
## sliding speed. That cut uses (t x r) x r (the textbook term is (r x t) x r), and the game computes that
## second cross product in place, so its y and z come out wrong; kept as in the game.
func _impulse(c: Vector3, vc: Vector3, n: Vector3) -> void:
	var r := c - pos
	var rq := q8v(r)
	var rn := rq.cross(q8v(n))
	var k := inv_m / 2.0 + inv_i * rn.length_squared() / 2.0
	var j := -(dot8(vel, n) + dot8(rn, w)) / k * RESTITUTION
	var t := Vector3.ZERO
	var vt_len := 0.0
	if vc != Vector3.ZERO:
		var vt := vc - q8v(n) * q8(dot8(vc, n))
		vt_len = sqrt(q8v(vt).length_squared())
		if vt_len > 0.0: t = -vt / vt_len
	var f := FRICTION * j
	# (t x r) x r, the second product in place (0x2acae): y and z use the x / y already overwritten
	var tq := q8v(t)
	var u := tq.cross(rq)
	var ux := q8(u.y) * rq.z - q8(u.z) * rq.y
	var uy := q8(u.z) * rq.x - q8(ux) * rq.z
	var uz := q8(ux) * rq.y - q8(uy) * rq.x
	var dv := t * (f * inv_m) + Vector3(ux, uy, uz) * (f * inv_i)
	var kt := q8v(dv).dot(tq)
	var fr := t * f
	if kt > vt_len: fr = t * (vt_len / kt * f)
	if j <= 0.0: return
	impulse = j
	var pj := n * j + fr
	vel += pj * inv_m
	w += rq.cross(q8v(pj)) * inv_i
