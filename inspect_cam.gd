class_name InspectCam extends Node
## Inspection camera (Reloaded only; docs/SETUP.md "Inspection camera"): a free-fly camera for looking at the car
## (and anything else) from up close.
## - In game: `I` (gamepad: Back / View) toggles it. The game pauses while it is on (as `P`, without the pause box)
##   and resumes on leaving unless it was paused before. Starts where the current view is, with its field of view. WASD or arrows move,
##   E / Q (or Page Up / Page Down) up / down, the right mouse button held turns the view (mouse look), the wheel
##   zooms (field of view), Shift = FAST × faster, Ctrl = SLOW × slower; gamepad: left stick moves, right stick
##   turns, RT / LT up / down, LB / RB zoom. The near plane is NEAR (1 cm), so the camera can stop a few
##   centimetres from the paint without cutting into the body. The debug text (F3) shows the pose as a command
##   line option (--inspectpose=...) that puts the camera there again relative to the car.
## - Command line (screenshots; the camera follows the car, the game is not paused, works with --shot / --seg /
##   --stand): `--inspect=<dist m>,<yaw deg>,<pitch deg>[,<fov deg>]` = the camera `dist` from the look-at point,
##   yaw 0 = behind the car, 90 = its right side, 180 = in front, 270 = left; pitch > 0 = from above; looking at
##   `--inspectat=<name>|<right>,<up>,<forward>` (default centre): centre, bonnet, roof, door (right), rear (boot),
##   front (bumper), wheel (front right), or metres from the centre of the car's model box. `--inspectpose=<right>,
##   <up>,<forward>,<yaw>,<pitch>[,<fov>]` = the camera at that point of the car's frame (m from the box centre),
##   looking yaw degrees to the right of the car's heading, pitch up. fov = vertical field of view (FOV_DEFAULT).
## Camera cuts (toggle, a new placement) are reported to the post effects (main.gd post.camera_cut: the sun glare
## snaps), and there is no speed blur in this camera (main.gd set_speed_blur_view); TAA / FSR 2
## follow the jump through the motion vectors like any other camera cut of the game (C, the reset).

const NEAR := 0.01                 # m: near plane while on (the game's views: Camera3D's default 0.05)
const SPEED := 2.0                 # m/s
const FAST := 6.0                  # × SPEED with Shift
const SLOW := 0.15                 # × SPEED with Ctrl
const MOUSE_DEG_PER_PX := 0.12
const PAD_DEG_PER_S := 110.0
const FOV_DEFAULT := 40.0          # vertical field of view, degrees
const FOV_RANGE := Vector2(5.0, 110.0)
const PITCH_MAX := 89.0
## Look-at points on the car's model box (x right, y up, z forward as fractions of the box from its centre; the
## box from the car's meshes, see car_box).
const TARGETS := {
	"centre": Vector3(0.0, 0.0, 0.0),
	"bonnet": Vector3(0.0, 0.22, 0.28),
	"roof": Vector3(0.0, 0.47, -0.05),
	"door": Vector3(0.5, -0.05, 0.0),
	"rear": Vector3(0.0, 0.2, -0.4),
	"front": Vector3(0.0, -0.1, 0.5),
	"wheel": Vector3(0.5, -0.32, 0.32),
}

var active := false                # the free-fly camera (I)
var fixed := false                 # --inspect / --inspectpose: placed relative to the car every frame
var was_paused := false            # the game's pause before I
var pos := Vector3.ZERO            # free: world position, yaw (rad, 0 = looking along -z), pitch (rad)
var yaw := 0.0
var pitch := 0.0
var fov := FOV_DEFAULT
var place := Vector3(5.0, 30.0, 15.0)   # --inspect: distance, yaw, pitch (deg)
var target := "centre"                   # --inspectat: a TARGETS name or "x,y,z" metres
var pose := []                           # --inspectpose: [Vector3 pos, yaw deg, pitch deg]
var _toggle := false
var _look := false                 # right mouse button held
var _box := AABB()                 # the car's box in its body frame (car_box), cached per mesh
var _box_of: Node = null
var _saved_near := 0.05

func parse_args(args: PackedStringArray) -> void:
	for a in args:
		if a.begins_with("--inspect="):
			var v := a.substr(10).split(",")
			if v.size() >= 3:
				place = Vector3(float(v[0]), float(v[1]), float(v[2])); fixed = true
				if v.size() >= 4: fov = clampf(float(v[3]), FOV_RANGE.x, FOV_RANGE.y)
		if a.begins_with("--inspectat="): target = a.substr(12).to_lower()
		if a.begins_with("--inspectpose="):
			var v := a.substr(14).split(",")
			if v.size() >= 5:
				pose = [Vector3(float(v[0]), float(v[1]), float(v[2])), float(v[3]), float(v[4])]; fixed = true
				if v.size() >= 6: fov = clampf(float(v[5]), FOV_RANGE.x, FOV_RANGE.y)

## True once per press of the toggle (main.gd calls set_active).
func take_toggle() -> bool:
	var t := _toggle; _toggle = false
	return t

func _input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k != null and k.pressed and not k.echo and k.physical_keycode == KEY_I: _toggle = true
	var jb := event as InputEventJoypadButton
	if jb != null and jb.pressed and jb.button_index == JOY_BUTTON_BACK: _toggle = true
	if not active: return
	var mm := event as InputEventMouseMotion
	if mm != null and _look:
		yaw -= deg_to_rad(mm.relative.x * MOUSE_DEG_PER_PX)
		pitch = clampf(pitch - deg_to_rad(mm.relative.y * MOUSE_DEG_PER_PX), deg_to_rad(-PITCH_MAX), deg_to_rad(PITCH_MAX))

func _unhandled_input(event: InputEvent) -> void:
	if not active: return
	var mb := event as InputEventMouseButton
	if mb == null: return
	if mb.button_index == MOUSE_BUTTON_RIGHT:
		_look = mb.pressed
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if _look else Input.MOUSE_MODE_VISIBLE
	elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP: fov = maxf(fov / 1.1, FOV_RANGE.x)
	elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN: fov = minf(fov * 1.1, FOV_RANGE.y)

## On: from the camera's current pose; off: the game's near plane back, the mouse released.
func set_active(on: bool, cam: Camera3D) -> void:
	if on == active: return
	active = on
	if on:
		pos = cam.global_position
		var f := -cam.global_transform.basis.z.normalized()
		yaw = atan2(-f.x, -f.z); pitch = asin(clampf(f.y, -1.0, 1.0))
		# the view's own field of view (the game's views are off-centre frustums: their height at the near plane)
		var v := cam.fov if cam.projection == Camera3D.PROJECTION_PERSPECTIVE else rad_to_deg(2.0 * atan(cam.size * 0.5 / cam.near))
		fov = clampf(v, FOV_RANGE.x, FOV_RANGE.y)
	else:
		_look = false; Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		cam.near = _saved_near

## Places `cam` (each drawn frame while active or fixed): free flight from the keys / pad, or the command line's
## placement relative to `body`. `meshes` = the car's model (for the box).
func place_camera(cam: Camera3D, body: Node3D, meshes: Node, dt: float) -> void:
	if cam.near != NEAR: _saved_near = cam.near
	cam.projection = Camera3D.PROJECTION_PERSPECTIVE; cam.keep_aspect = Camera3D.KEEP_HEIGHT
	cam.near = NEAR; cam.fov = fov
	var bt := body.global_transform
	if active:
		_fly(dt)
		cam.global_transform = Transform3D(Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch), pos)
		return
	var box := car_box(body, meshes)
	var c := box.get_center()
	if not pose.is_empty():
		var p: Vector3 = pose[0]
		var lp := c + Vector3(-p.x, p.y, p.z)          # right = -x in the body frame (+z forward)
		var d := Basis(Vector3.UP, deg_to_rad(-float(pose[1]))) * Basis(Vector3.RIGHT, deg_to_rad(-float(pose[2]))) * Vector3(0, 0, 1)
		var from := bt * lp
		var dir := (bt.basis * d).normalized()
		cam.global_transform = Transform3D(Basis.looking_at(dir, Vector3.UP), from)
		return
	var t := target_point(box)
	var y := deg_to_rad(place.y); var pt := deg_to_rad(clampf(place.z, -PITCH_MAX, PITCH_MAX))
	var hor := Basis(Vector3.UP, y) * Vector3(0, 0, -1)           # yaw 0 = behind, 90 = right side (-x)
	var off := (hor * cos(pt) + Vector3.UP * sin(pt)) * place.x
	var at := bt * t
	var from := bt * (t + off)
	cam.global_transform = Transform3D(Basis.looking_at(at - from, Vector3.UP), from)

## The look-at point of --inspectat in the body frame.
func target_point(box: AABB) -> Vector3:
	var c := box.get_center()
	if TARGETS.has(target):
		var f: Vector3 = TARGETS[target]
		return c + Vector3(-f.x * box.size.x, f.y * box.size.y, f.z * box.size.z)
	var v := target.split(",")
	if v.size() >= 3: return c + Vector3(-float(v[0]), float(v[1]), float(v[2]))
	return c

## The car's box in its body frame: all its meshes (wheels included), cached until the model changes.
func car_box(body: Node3D, meshes: Node) -> AABB:
	if meshes == _box_of and _box_of != null and is_instance_valid(_box_of): return _box
	_box_of = meshes
	var inv := body.global_transform.affine_inverse()
	var first := true
	for n in (meshes if meshes != null else body).find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.mesh == null or not mi.visible: continue
		var b := (inv * mi.global_transform) * mi.get_aabb()
		_box = b if first else _box.merge(b); first = false
	if first: _box = AABB(Vector3(-0.9, 0.0, -2.2), Vector3(1.8, 1.2, 4.4))
	return _box

## Moves the free camera by the keys and the pad.
func _fly(dt: float) -> void:
	var mv := Vector3.ZERO      # x right, y up, z forward
	if Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP): mv.z += 1.0
	if Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN): mv.z -= 1.0
	if Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT): mv.x += 1.0
	if Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT): mv.x -= 1.0
	if Input.is_physical_key_pressed(KEY_E) or Input.is_physical_key_pressed(KEY_PAGEUP): mv.y += 1.0
	if Input.is_physical_key_pressed(KEY_Q) or Input.is_physical_key_pressed(KEY_PAGEDOWN): mv.y -= 1.0
	if Input.get_connected_joypads().size() > 0:
		var j := Input.get_connected_joypads()[0]
		var lx := Input.get_joy_axis(j, JOY_AXIS_LEFT_X); var ly := Input.get_joy_axis(j, JOY_AXIS_LEFT_Y)
		var rx := Input.get_joy_axis(j, JOY_AXIS_RIGHT_X); var ry := Input.get_joy_axis(j, JOY_AXIS_RIGHT_Y)
		if absf(lx) > 0.12: mv.x += lx
		if absf(ly) > 0.12: mv.z -= ly
		mv.y += Input.get_joy_axis(j, JOY_AXIS_TRIGGER_RIGHT) - Input.get_joy_axis(j, JOY_AXIS_TRIGGER_LEFT)
		if absf(rx) > 0.12: yaw -= deg_to_rad(rx * PAD_DEG_PER_S * dt)
		if absf(ry) > 0.12: pitch = clampf(pitch - deg_to_rad(ry * PAD_DEG_PER_S * dt), deg_to_rad(-PITCH_MAX), deg_to_rad(PITCH_MAX))
		if Input.is_joy_button_pressed(j, JOY_BUTTON_LEFT_SHOULDER): fov = minf(fov * (1.0 + dt), FOV_RANGE.y)
		if Input.is_joy_button_pressed(j, JOY_BUTTON_RIGHT_SHOULDER): fov = maxf(fov / (1.0 + dt), FOV_RANGE.x)
	var sp := SPEED
	if Input.is_physical_key_pressed(KEY_SHIFT): sp *= FAST
	if Input.is_physical_key_pressed(KEY_CTRL): sp *= SLOW
	var b := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch)
	pos += (b.x * mv.x + Vector3.UP * mv.y - b.z * mv.z) * sp * dt

## The free camera's pose relative to the car, as the option that puts it there again (debug text, F3).
func pose_text(cam: Camera3D, body: Node3D, meshes: Node) -> String:
	var c := car_box(body, meshes).get_center()
	var inv := body.global_transform.affine_inverse()
	var lp := inv * cam.global_position - c
	var d := (inv.basis * -cam.global_transform.basis.z).normalized()
	return "--inspectpose=%.2f,%.2f,%.2f,%.1f,%.1f,%.0f" % [-lp.x, lp.y, lp.z, rad_to_deg(atan2(-d.x, d.z)),
			rad_to_deg(asin(clampf(d.y, -1.0, 1.0))), fov]

## The game's horizontal field of view over a 4:3 frame for this vertical one (main.gd _set_horizon_scale).
func hfov_43() -> float:
	return rad_to_deg(2.0 * atan(tan(deg_to_rad(fov) * 0.5) * 4.0 / 3.0))
