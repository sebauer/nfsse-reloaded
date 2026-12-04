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
var timer := 0                       # +0x80
var dist := 0.0                      # [0xa670]: signed distance of the deepest corner of the last plane test
var impulse := 0.0                   # [0xa66c]: normal impulse of the last plane test, 0 = none
var contact_vel := Vector3.ZERO      # [0x4b4c4]: velocity of the contact point after the last impulse

static func to_body(v: Vector3) -> Vector3:
	return Vector3(-v.x, v.y, -v.z)

static func from_body(v: Vector3) -> Vector3:
	return Vector3(-v.x, v.y, -v.z)

## PDN values (SIMDATA/CARFAMS/<car>.PDN, decoded: +0x00..+0x08 half extents, +0x0c inertia, +0x10 mass).
func setup(half_extents: Vector3, mass_raw: float, inertia_raw: float) -> void:
	half = half_extents; mass = mass_raw
	inv_m = 1.0 / mass_raw; inv_i = 1.0 / inertia_raw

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

## 0x2a334: collision with the plane through p with normal n (pointing to the free side). The deepest
## corner of the box: if it is behind the plane, the body moves out by half the depth along n; if the
## corner still moves into the plane, an impulse (0x2a918). A push with an upward part takes vertical
## speed off as if the body had climbed it against gravity. Returns the normal impulse (0 = none).
func plane(n: Vector3, p: Vector3) -> float:
	impulse = 0.0
	var p0 := m0.dot(n) * half.x; var p1 := m1.dot(n) * half.y; var p2 := m2.dot(n) * half.z
	var s0 := 1.0 if p0 < 0.0 else -1.0
	var s1 := 1.0 if p1 < 0.0 else -1.0
	var s2 := 1.0 if p2 < 0.0 else -1.0
	dist = n.dot(pos - p) + p0 * s0 + p1 * s1 + p2 * s2
	if dist >= 0.0: return 0.0
	var corner := pos + m0 * (half.x * s0) + m1 * (half.y * s1) + m2 * (half.z * s2)
	var push := n * (-dist / 2.0)
	pos += push
	var r := corner - pos
	var vc := vel + w.cross(r)
	if vc.dot(n) < 0.0:
		_impulse(corner, vc, n)
		contact_vel = vel + w.cross(r)
	if push.y > 0.0:
		var b := 2.0 * G * push.y
		var v2 := vel.y * vel.y
		if b > v2: vel.y = 0.0
		else: vel.y = sqrt(v2 - b) * (1.0 if vel.y > 0.0 else -1.0)
	return impulse

## 0x2a918: impulse at the contact point c with its velocity vc. Normal part j with restitution 0.45 over
## (1/m + |r x n|^2 / I) / 2; friction 0.8 j against the sliding direction, cut so it does not reverse the
## sliding speed. That cut uses t . ((t x r) x r) = -|t x r|^2 (the game's sign; the textbook term is +).
func _impulse(c: Vector3, vc: Vector3, n: Vector3) -> void:
	var r := c - pos
	var rn := r.cross(n)
	var k := (inv_m + inv_i * rn.length_squared()) / 2.0
	var j := -(vel.dot(n) + w.dot(rn)) / k * RESTITUTION
	var t := Vector3.ZERO
	var vt_len := 0.0
	if vc != Vector3.ZERO:
		var vt := vc - n * vc.dot(n)
		vt_len = vt.length()
		if vt_len > 0.0: t = -vt / vt_len
	var f := FRICTION * j
	var dv := t * inv_m + t.cross(r).cross(r) * inv_i
	var kt := f * dv.dot(t)
	var fr := t * f
	if kt > vt_len and kt != 0.0: fr = t * (f * vt_len / kt)
	if j <= 0.0: return
	impulse = j
	var pj := n * j + fr
	vel += pj * inv_m
	w += r.cross(pj) * inv_i
