## Skid marks under the condition of 0x671dc (car_model.gd: skid_f / skid_r per axle), drawn under the drawn
## tyres (Reloaded drawing): one ring buffer of strip pieces (unit quads, stretched per instance) shared by every car
## of the race; the live strips are per car and wheel (`car` key + wheel key, e.g. "player/fl", "opp<id>/rr").
## Per wheel a strip from the contact patch's centre (wheel centre x, z of the car model, moved inboard by half the
## tyre width; without a model the old box's axles) on the drawn (interpolated) body, so the mark ends exactly
## under the tyre and never ahead of it. The live piece of each wheel stretches from its start to the tyre every
## frame and is closed after PIECE_LEN (the next starts there): a continuous strip. The steered front wheels keep
## the contact at the wheel centre (the patch does not move with the steer).
## Pieces of PIECE_LEN m in a ring buffer of PIECES (4 wheels skidding at 50 m/s: 40 s of marks), LIFT m above the
## road against z-fighting. A wheel moving more than PIECE_MAX in one frame (reset, teleport) starts a new strip.
class_name SkidMarks
extends MultiMeshInstance3D

const PIECE_LEN := 0.4
const PIECE_MAX := 5.0
const PIECES := 20000
const LIFT := 0.02
const BOX_X := 0.95
const BOX_Z := 1.3

var next_i := 0
var live := {}          # car key + "/" + wheel key -> [instance index, start point]: the strip that follows the drawn tyre

func _init() -> void:
	var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D
	var q := QuadMesh.new(); q.size = Vector2(1, 1); q.orientation = PlaneMesh.FACE_Y
	mm.mesh = q; mm.instance_count = PIECES; mm.visible_instance_count = 0
	multimesh = mm
	var sm := StandardMaterial3D.new(); sm.albedo_color = Color(0.05, 0.05, 0.05, 0.7)
	sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA; sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm.render_priority = -1        # on the road: drawn before every other transparent thing (tyre smoke above it)
	material_override = sm

## Every mark gone (a new road).
func clear() -> void:
	multimesh.visible_instance_count = 0; next_i = 0; live.clear()

## Ends the live strips of car `car_key` (its reset or restart, a new body): the marks stay, the next skid starts a
## new strip.
func end(car_key: String) -> void:
	for k in live.keys():
		if (k as String).begins_with(car_key + "/"): live.erase(k)

## The marks of one car this frame: `t` its drawn body's transform, `mesh` its CarMesh (null: the box's axles),
## `skid_f` / `skid_r` the axles skidding (CarModel). Called after the body is placed.
func draw(car_key: String, t: Transform3D, mesh: CarMesh, skid_f: bool, skid_r: bool) -> void:
	var mm := multimesh
	var n := t.basis.y.normalized()
	for w in wheels(mesh):
		var key: String = car_key + "/" + w[0]
		if not (skid_f if w[1] else skid_r):
			live.erase(key); continue
		var p: Vector3 = t * (w[2] as Vector3) + n * LIFT
		var lv: Array = live.get(key, [])
		if lv.is_empty() or (lv[1] as Vector3).distance_to(p) > PIECE_MAX:   # new strip (or a jump)
			lv = _piece(key, p)
		var a: Vector3 = lv[1]
		var d := p - a; d -= n * d.dot(n)
		var l := d.length()
		var dir := d / l if l > 1e-4 else t.basis.z.normalized()
		mm.set_instance_transform(lv[0], Transform3D(Basis(n.cross(dir).normalized() * float(w[3]), n, dir * l),
				(a + p) * 0.5))
		if l >= PIECE_LEN: _piece(key, p)       # closed; the next piece starts at the tyre

## Starts a new live piece of wheel `key` at `p` (zero length until the next frame stretches it).
func _piece(key: String, p: Vector3) -> Array:
	var mm := multimesh
	var lv := [next_i, p]; live[key] = lv
	mm.set_instance_transform(next_i, Transform3D(Basis.from_scale(Vector3.ZERO), p))
	next_i = (next_i + 1) % mm.instance_count
	mm.visible_instance_count = mm.instance_count if next_i == 0 else maxi(mm.visible_instance_count, next_i)
	return lv

## The wheels for the skid marks: [key, front, contact point in the body frame (on the road), tyre width].
static func wheels(mesh: CarMesh) -> Array:
	var r := []
	if mesh != null and not mesh.wheels.is_empty():
		for k in mesh.wheels:
			var w: Dictionary = mesh.wheels[k]
			var c: Vector3 = w.centre; var wd := float(w.width)
			var sx := signf(c.x) if c.x != 0.0 else 1.0
			r.append([k, bool(w.front), Vector3(c.x - sx * wd / 2.0, 0, c.z), wd])
		return r
	for k in ["fl", "fr", "rl", "rr"]:
		r.append([k, k[0] == "f", Vector3(BOX_X * (1.0 if k[1] == "l" else -1.0), 0,
				BOX_Z * (1.0 if k[0] == "f" else -1.0)), CarMesh.TYRE_WIDTH_DEFAULT])
	return r
