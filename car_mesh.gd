## The game's 3D car model, read from the export of nfsse/cfm.py (res://cars/model/<CAR>/<CAR>.json and the
## texture PNGs; EA data, git-ignored). Format: docs/FORMATS.md "Car models", the game's use: docs/EXE.md "Car model".
## Both ORIPs are built into ArrayMeshes at run time: model units × 1/128 m, game axes (x right, y up,
## z forward) with x negated into the sandbox frame (x left), origin = the car's origin on the road (the tyres
## reach 3 units = 2.3 cm below it). The high-poly model's four wheels are separate nodes pivoting at the tyre
## quad's centre: the front ones steer like the game's morph, all of them roll (visual only, see update()).
## The low-poly model is shown from LOD_DEPTH on, as in the game.
class_name CarMesh
extends Node3D

const MODEL_DIR := "res://cars/model"

## Rolling wheels (sandbox, not in the game: the game swaps tyre pictures, 0x66148: 'tire1' standing below
## 0.1 m/s or with the axle flag bit 0, 'tire2'/'tire3' alternated per frame while rolling, 'tire4' above 30 m/s
## or with flag bit 1, wheelspin). Here the standing picture turns for real, angle += v / r × dt, r = the drawn
## tyre's radius (half the tyre quad's height, Viper 45 units = 0.35 m; the physics keeps PBS 0x60, 0.28 m), and
## fades into the 'tire4' blur picture while the turn per drawn frame crosses WHEEL_BLUR_FROM_DEG ...
## WHEEL_BLUR_FULL_DEG. A rim with n spokes aliases (wagon-wheel effect) from 180 / n degrees per frame: 60 for
## the Viper's three spokes, 36 for five. At 60 fps and r = 0.35 m: from 27 km/h, all blur at 53 km/h.
const WHEEL_BLUR_FROM_DEG := 20.0
const WHEEL_BLUR_FULL_DEG := 40.0

## Low-poly model (0x66d08 sets car +0x78e, 0x66880 then draws the ORIP +0x666 instead of +0x52e): when the car
## origin lies more than 0x1900 units of 1/128 m (50 m) in front of the camera (camera space depth +0x399), except
## for car slot 2 (the police car). The game does not draw the car at all nearer than 0x20 (0.25 m) or beyond
## 0x5a00 (180 m) or outside 2 × depth < |x| (not ported: Godot culls by the frustum).
const LOD_DEPTH := 0x1900 / 128.0

## Front wheel turn (0x6634c, player car only): the morphs 'left_tur' / 'right_tu' (the left / right front wheel
## turned left) at amount -(steering +0x18 >> 5), i.e. full at 32/256 circle; only the wheel on the camera's side,
## and none while the camera looks along the car within 10/256 circle (14°) from behind or ahead (0x662e0: bearing
## of the car seen from the camera relative to its heading, both wheels zeroed outside 0x0a0000 ... 0x760000).
## The sandbox turns the wheel node about the tyre quad's centre by amount × the morph's turn (Viper 26.6° / 29.1°;
## the game blends the vertices linearly, which shrinks the disc by < 1 %).
const STEER_SIDE_MIN_DEG := 10.0 * 360.0 / 256.0
const STEER_SIDE_MAX_DEG := 118.0 * 360.0 / 256.0

## The game draws the tyre quads last (render group 'outside'), so they always cover the body; the turned tyre's
## inner half would otherwise vanish behind the flat side panel with the wheel arch painted dark (the "black
## block"), and the Warrior's tyres sit 8 units inside its sides. The tyre shader pulls each tyre vertex towards the
## camera along its view ray (same pixel, smaller depth) by the distance from the tyre to the body side along that
## ray: (body gap + r × |sin turn|) / cos(angle between ray and axle) + TYRE_PULL_MARGIN, the cosine at least
## TYRE_PULL_MIN_COS.
const TYRE_PULL_MARGIN := 0.02
const TYRE_PULL_MIN_COS := 0.2

const TYRE_SHADER := """
shader_type spatial;
render_mode unshaded, cull_back;
uniform sampler2D tyre_still : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D tyre_blur : source_color, filter_linear_mipmap_anisotropic;
uniform float blur = 0.0;
uniform float pull = 0.0;
uniform float min_cos = 0.2;
void vertex() {
	vec3 v = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 axle = normalize((MODELVIEW_MATRIX * vec4(1.0, 0.0, 0.0, 0.0)).xyz);
	float d = length(v);
	float c = max(abs(dot(v / d, axle)), min_cos);
	POSITION = PROJECTION_MATRIX * vec4(v * (max(d - pull / c, 0.05) / d), 1.0);
}
void fragment() {
	vec4 c = mix(texture(tyre_still, UV), texture(tyre_blur, UV), blur);
	ALBEDO = c.rgb;
	ALPHA = c.a;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
}
"""

var car_name := ""
var unit := 1.0 / 128.0
var bbox_size := Vector3.ZERO           # the game's model box in metres (x width, y height, z length)
var wheels := {}                        # "fl" -> {pivot, spin, front, angle, mat, radius, gap, steer_full}
var tail := []                          # [material, off texture, on texture] of textures with index 254
var tail_pedal := 10                    # brake lights on while the brake pedal +0x3b9 > this (0x66921)
var brake_lit := false
var high: Node3D                        # the high-poly model (ORIP +0x52e)
var low: Node3D                         # the low-poly model (ORIP +0x666), null if the export has none
var low_poly := false                   # car +0x78e
var police := false                     # car slot 2: never low-poly (the sandbox has no police)

## The model of `car` or null if it has not been exported.
static func create(car: String) -> CarMesh:
	var js := _load_json(car)
	if js.is_empty(): return null
	var m := CarMesh.new()
	m.name = "car_mesh"
	m._build(js, "%s/%s" % [MODEL_DIR, car])
	return m

## The game's model box of `car` in metres (x width, y height, z length; EXE 0x65160 -> +0x64e, +0x652,
## +0x64a), Vector3.ZERO if the model has not been exported.
static func box_size(car: String) -> Vector3:
	var js := _load_json(car)
	if js.is_empty(): return Vector3.ZERO
	var sz: Array = js.models.high.get("bbox", {}).get("size_m", [0, 0, 0])
	return Vector3(sz[0], sz[1], sz[2])

static func _load_json(car: String) -> Dictionary:
	var path := "%s/%s/%s.json" % [MODEL_DIR, car, car]
	if not FileAccess.file_exists(path): return {}
	var js: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(js) != TYPE_DICTIONARY or not (js as Dictionary).get("models", {}).has("high"): return {}
	return js

func _build(js: Dictionary, dir: String) -> void:
	car_name = js.get("car", "")
	unit = float(js.get("scale", unit))
	var pal: Dictionary = js.get("palette", {})
	tail_pedal = int(pal.get("brake_pedal_above", tail_pedal))
	var off := _rgb(pal.get("tail_off_rgb", [61, 12, 12])); var on := _rgb(pal.get("tail_on_rgb", [251, 20, 20]))
	var mdl: Dictionary = js.models.high
	var sz: Array = mdl.get("bbox", {}).get("size_m", [0, 0, 0])
	bbox_size = Vector3(sz[0], sz[1], sz[2])
	high = Node3D.new(); high.name = "high"; add_child(high)
	_build_model(mdl, dir, off, on, high, true)
	if js.models.has("low"):
		low = Node3D.new(); low.name = "low"; low.visible = false; add_child(low)
		_build_model(js.models.low, dir, off, on, low, false)

## One ORIP into `root`; with `with_wheels` the wheel parts become pivot / spin nodes.
func _build_model(mdl: Dictionary, dir: String, off: Color, on: Color, root: Node3D, with_wheels: bool) -> void:
	# textures
	var texs := {}      # shape name -> {tex, alpha, on}
	var files: Dictionary = mdl.get("texture_files", {})
	for n in files:
		var f: Dictionary = files[n]
		var img := Image.load_from_file(ProjectSettings.globalize_path(dir + "/" + str(f.file)))
		if img == null or img.is_empty(): continue
		var on_img: Image = null
		if f.get("tail_mask") != null:
			var mask := Image.load_from_file(ProjectSettings.globalize_path(dir + "/" + str(f.tail_mask)))
			if mask != null and not mask.is_empty():
				on_img = img.duplicate() as Image
				for y in img.get_height():
					for x in img.get_width():
						if mask.get_pixel(x, y).r > 0.5: on_img.set_pixel(x, y, Color(on, 1.0))
				on_img.generate_mipmaps()
		img.generate_mipmaps()
		texs[n] = {"tex": ImageTexture.create_from_image(img), "alpha": bool(f.get("transparent", false)),
				"on": ImageTexture.create_from_image(on_img) if on_img else null}
	var tyres: Dictionary = mdl.get("tyre_textures", {})
	# wheel pivots at the tyre quad's centre (the game's morph turns the tyre and the inner disc about it)
	var wheel_info: Dictionary = mdl.get("wheels", {}) if with_wheels else {}
	for k in wheel_info:
		var wi: Dictionary = wheel_info[k]
		var c: Array = wi.centre
		var centre := Vector3(-float(c[0]), c[1], c[2]) * unit
		var pivot := Node3D.new(); pivot.name = "wheel_" + k; pivot.position = centre; root.add_child(pivot)
		var spin := Node3D.new(); spin.name = "spin"; pivot.add_child(spin)
		var sm := ShaderMaterial.new(); var sh := Shader.new(); sh.code = TYRE_SHADER; sm.shader = sh
		var still: Variant = texs.get(str(tyres.get("tire1", "")), {}).get("tex")
		var blur: Variant = texs.get(str(tyres.get("tire4", "")), {}).get("tex")
		if still: sm.set_shader_parameter("tyre_still", still)
		sm.set_shader_parameter("tyre_blur", blur if blur else still)
		sm.set_shader_parameter("min_cos", TYRE_PULL_MIN_COS)
		var r := float(wi.get("roll_radius", wi.get("radius", 40.0))) * unit
		wheels[k] = {"pivot": pivot, "spin": spin, "front": k.begins_with("f"), "angle": 0.0, "mat": sm,
				"centre": centre, "radius": r, "gap": float(wi.get("body_gap", 0.0)) * unit,
				"steer_full": deg_to_rad(float(wi.get("steer_full_deg", 0.0)))}
	# submeshes: one ArrayMesh per part, a surface per texture
	var meshes := {}    # part -> ArrayMesh
	for s: Dictionary in mdl.submeshes:
		var part: String = s.part
		var tn: Variant = s.texture
		if tn == null: continue
		var mat: Material = null
		var t := str(tn)
		var wk := part.substr(6) if part.begins_with("wheel_") and wheels.has(part.substr(6)) and with_wheels else ""
		if t == "@frntires" or t == "@rertires":
			if wk != "": mat = wheels[wk].mat
		elif t.begins_with("@"):
			# a texture entry without a shape (F512TR 'red' at the tail): ASSUMED flat tail light colour
			var fm := StandardMaterial3D.new(); fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			fm.albedo_color = Color(off, 1.0); mat = fm
		elif texs.has(t):
			var ti: Dictionary = texs[t]
			var bm := StandardMaterial3D.new()
			bm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED   # the textures carry their own shading, as in the game
			bm.albedo_texture = ti.tex
			bm.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
			if ti.alpha:
				bm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR; bm.alpha_scissor_threshold = 0.5
			if ti.on != null: tail.append([bm, ti.tex, ti.on])
			mat = bm
		if mat == null: continue
		var origin: Vector3 = wheels[wk].centre if wk != "" else Vector3.ZERO
		var key := part if wk != "" else "body"
		var verts := PackedVector3Array(); var uvs := PackedVector2Array(); var idx := PackedInt32Array()
		for p: Array in s.positions: verts.append(Vector3(-float(p[0]), p[1], p[2]) * unit - origin)
		for u: Array in s.uvs: uvs.append(Vector2(u[0], u[1]))
		for i in s.triangles: idx.append(int(i))
		# the JSON's order has the right-handed normal (game axes) on the visible side; negating x mirrors it, so in
		# the sandbox frame the visible side sees the triangle clockwise, Godot's front face
		var arr := []; arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = verts; arr[Mesh.ARRAY_TEX_UV] = uvs; arr[Mesh.ARRAY_INDEX] = idx
		if not meshes.has(key): meshes[key] = ArrayMesh.new()
		var am: ArrayMesh = meshes[key]
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		am.surface_set_material(am.get_surface_count() - 1, mat)
	for key: String in meshes:
		var mi := MeshInstance3D.new(); mi.mesh = meshes[key]; mi.name = key + "_mesh"
		if key.begins_with("wheel_"): wheels[key.substr(6)].spin.add_child(mi)
		else: root.add_child(mi)

static func _rgb(a: Array) -> Color:
	return Color8(int(a[0]), int(a[1]), int(a[2]))

## Per drawn frame: body lean, low-poly switch, steering, wheel roll and brake lights from the car's state and
## the camera. Wheel speed: the road speed (+0x68) for free wheels, the engine's road speed (+0x6c, above it while
## the wheels spin) for the driven axle, 0 while the axle is locked (0x3f56c). In the air the wheels keep that speed.
func update(car: CarModel, dt: float, cam: Camera3D) -> void:
	# body lean (0x66dd9): the whole model, wheels included, is drawn with pitch + lean +0x369 and roll + 3/4 of
	# lean +0x365 (and the body shake, already in the parent's basis). Game angles are the negated sandbox ones.
	var u := CarModel.ANGLE_UNIT
	@warning_ignore("integer_division")
	var roll_lean := car.lean_roll - car.lean_roll / 4
	basis = Basis(Vector3.RIGHT, car.lean_pitch / 65536.0 * u) * Basis(Vector3.BACK, -roll_lean / 65536.0 * u)
	var lp := (cam.global_transform.affine_inverse() * global_position) if cam else Vector3.ZERO
	low_poly = low != null and not police and -lp.z > LOD_DEPTH
	high.visible = not low_poly
	if low != null: low.visible = low_poly
	var lit := car.brake_pos > tail_pedal
	if lit != brake_lit:
		brake_lit = lit
		for t: Array in tail: (t[0] as StandardMaterial3D).albedo_texture = t[2] if lit else t[1]
	if low_poly: return                  # the game skips the tyre pictures and morphs too (0x668c8)
	# the camera's side of the car (0x662e0), in the model's frame: x left, z forward
	var lc := to_local(cam.global_position) if cam else Vector3(0, 0, -1)
	var bearing := rad_to_deg(absf(atan2(lc.x, -lc.z)))     # 0 = camera straight behind
	var side_ok := bearing >= STEER_SIDE_MIN_DEG and bearing <= STEER_SIDE_MAX_DEG
	var amount := car.steer / 32.0
	var fd := float(car.p.get("front_drive", 0.0))
	for k in wheels:
		var w: Dictionary = wheels[k]
		var front: bool = w.front
		var driven := fd > 0.0 if front else fd < 1.0
		var locked := car.on_ground and (car.locked_f if front else car.locked_r)
		var v := 0.0 if locked else (car.v_engine if driven else car.v_long)
		var da := v / float(w.radius) * dt
		w.angle = fposmod(float(w.angle) + da, TAU)
		(w.spin as Node3D).rotation.x = w.angle          # +x = left: positive turns the top forward
		var deg := rad_to_deg(absf(da))
		var mat := w.mat as ShaderMaterial
		mat.set_shader_parameter("blur", smoothstep(WHEEL_BLUR_FROM_DEG, WHEEL_BLUR_FULL_DEG, deg))
		var turn := 0.0
		if front and side_ok and (lc.x > 0.0) == (k == "fl"):
			turn = amount * float(w.steer_full)           # positive = left, as car.steer
		(w.pivot as Node3D).rotation.y = turn
		mat.set_shader_parameter("pull", float(w.gap) + float(w.radius) * absf(sin(turn)) + TYRE_PULL_MARGIN)
