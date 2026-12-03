## The game's 3D car model, read from the export of nfsse/cfm.py (res://cars/model/<CAR>/<CAR>.json and the
## texture PNGs; EA data, git-ignored). Format: docs/FORMATS.md "Car models".
## The high-poly ORIP is built into ArrayMeshes at run time: model units × 1/128 m, game axes (x right, y up,
## z forward) with x negated into the sandbox frame (x left), origin = the car's origin on the road (the tyres
## reach 3 units = 2.3 cm below it). The four wheels are separate nodes pivoting at their own centre: the front
## ones steer, all of them roll (visual only, see update()).
class_name CarMesh
extends Node3D

const MODEL_DIR := "res://cars/model"

## Rolling wheels (sandbox, not in the game: the game swaps tyre pictures, 0x66148: 'tire1' standing below
## 0.1 m/s or with the axle flag bit 0, 'tire2'/'tire3' alternated per frame while rolling, 'tire4' above 30 m/s
## or with flag bit 1, wheelspin). Here the standing picture turns for real, angle += v / r × dt, r = PBS 0x60,
## and fades into the 'tire4' blur picture while the turn per drawn frame crosses WHEEL_BLUR_FROM_DEG ...
## WHEEL_BLUR_FULL_DEG. A rim with n spokes aliases (wagon-wheel effect) from 180 / n degrees per frame: 60 for
## the Viper's three spokes, 36 for five. At 60 fps and r = 0.28 m: from 21 km/h, all blur at 42 km/h.
const WHEEL_BLUR_FROM_DEG := 20.0
const WHEEL_BLUR_FULL_DEG := 40.0

const TYRE_SHADER := """
shader_type spatial;
render_mode unshaded, cull_back;
uniform sampler2D tyre_still : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D tyre_blur : source_color, filter_linear_mipmap_anisotropic;
uniform float blur = 0.0;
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
var wheels := {}                        # "fl" -> {pivot, spin, front, angle, mat}
var tail := []                          # [material, off texture, on texture] of textures with index 254
var tail_pedal := 10                    # brake lights on while the brake pedal +0x3b9 > this (0x66921)
var brake_lit := false

## The model of `car` or null if it has not been exported.
static func create(car: String) -> CarMesh:
	var path := "%s/%s/%s.json" % [MODEL_DIR, car, car]
	if not FileAccess.file_exists(path): return null
	var js: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(js) != TYPE_DICTIONARY or not (js as Dictionary).get("models", {}).has("high"): return null
	var m := CarMesh.new()
	m.name = "car_mesh"
	m._build(js, "%s/%s" % [MODEL_DIR, car])
	return m

func _build(js: Dictionary, dir: String) -> void:
	car_name = js.get("car", "")
	unit = float(js.get("scale", unit))
	var pal: Dictionary = js.get("palette", {})
	tail_pedal = int(pal.get("brake_pedal_above", tail_pedal))
	var off := _rgb(pal.get("tail_off_rgb", [61, 12, 12])); var on := _rgb(pal.get("tail_on_rgb", [251, 20, 20]))
	var mdl: Dictionary = js.models.high
	var bb: Dictionary = mdl.get("bbox", {})
	var sz: Array = bb.get("size_m", [0, 0, 0])
	bbox_size = Vector3(sz[0], sz[1], sz[2])
	# textures
	var texs := {}      # shape name -> {tex, alpha}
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
	# wheel pivots: y/z of the tyre quad's centre, x half way between the tyre and the inner disc
	var wheel_info: Dictionary = mdl.get("wheels", {})
	var wx := {}        # wheel -> [min x, max x] of its polygons (game units)
	for s: Dictionary in mdl.submeshes:
		var part: String = s.part
		if not part.begins_with("wheel_"): continue
		var k := part.substr(6)
		for p: Array in s.positions:
			var r: Array = wx.get(k, [INF, -INF]); wx[k] = [minf(r[0], p[0]), maxf(r[1], p[0])]
	for k in wheel_info:
		var c: Array = wheel_info[k].centre
		var xr: Array = wx.get(k, [c[0], c[0]])
		var centre := Vector3(-(float(xr[0]) + float(xr[1])) * 0.5, c[1], c[2]) * unit
		var pivot := Node3D.new(); pivot.name = "wheel_" + k; pivot.position = centre; add_child(pivot)
		var spin := Node3D.new(); spin.name = "spin"; pivot.add_child(spin)
		var sm := ShaderMaterial.new(); var sh := Shader.new(); sh.code = TYRE_SHADER; sm.shader = sh
		var still: Variant = texs.get(str(tyres.get("tire1", "")), {}).get("tex")
		var blur: Variant = texs.get(str(tyres.get("tire4", "")), {}).get("tex")
		if still: sm.set_shader_parameter("tyre_still", still)
		sm.set_shader_parameter("tyre_blur", blur if blur else still)
		wheels[k] = {"pivot": pivot, "spin": spin, "front": k.begins_with("f"), "angle": 0.0, "mat": sm, "centre": centre}
	# submeshes: one ArrayMesh per part, a surface per texture
	var meshes := {}    # part -> ArrayMesh
	for s: Dictionary in mdl.submeshes:
		var part: String = s.part
		var tn: Variant = s.texture
		if tn == null: continue
		var mat: Material = null
		var t := str(tn)
		if t == "@frntires" or t == "@rertires":
			var k := part.substr(6) if part.begins_with("wheel_") else ""
			if wheels.has(k): mat = wheels[k].mat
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
		var origin := Vector3.ZERO
		if part.begins_with("wheel_") and wheels.has(part.substr(6)): origin = wheels[part.substr(6)].centre
		var verts := PackedVector3Array(); var uvs := PackedVector2Array(); var idx := PackedInt32Array()
		for p: Array in s.positions: verts.append(Vector3(-float(p[0]), p[1], p[2]) * unit - origin)
		for u: Array in s.uvs: uvs.append(Vector2(u[0], u[1]))
		for i in s.triangles: idx.append(int(i))
		# the JSON's order has the right-handed normal (game axes) on the visible side; negating x mirrors it, so in
		# the sandbox frame the visible side sees the triangle clockwise, Godot's front face
		var arr := []; arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = verts; arr[Mesh.ARRAY_TEX_UV] = uvs; arr[Mesh.ARRAY_INDEX] = idx
		if not meshes.has(part): meshes[part] = ArrayMesh.new()
		var am: ArrayMesh = meshes[part]
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		am.surface_set_material(am.get_surface_count() - 1, mat)
	for part in meshes:
		var mi := MeshInstance3D.new(); mi.mesh = meshes[part]; mi.name = part + "_mesh"
		var k := str(part).substr(6)
		if str(part).begins_with("wheel_") and wheels.has(k): wheels[k].spin.add_child(mi)
		else: add_child(mi)

static func _rgb(a: Array) -> Color:
	return Color8(int(a[0]), int(a[1]), int(a[2]))

## Per drawn frame: steering, wheel roll and brake lights from the car's state. Wheel speed: the road speed
## (+0x68) for free wheels, the engine's road speed (+0x6c, above it while the wheels spin) for the driven axle,
## 0 while the axle is locked (0x3f56c). In the air the wheels keep that speed.
func update(car: CarModel, dt: float) -> void:
	var r := maxf(float(car.p.get("wheel_radius", 0.3)), 0.05)
	var fd := float(car.p.get("front_drive", 0.0))
	var steer := deg_to_rad(car.steer_eff * 360.0 / 256.0)
	for k in wheels:
		var w: Dictionary = wheels[k]
		var front: bool = w.front
		var driven := fd > 0.0 if front else fd < 1.0
		var locked := car.on_ground and (car.locked_f if front else car.locked_r)
		var v := 0.0 if locked else (car.v_engine if driven else car.v_long)
		var da := v / r * dt
		w.angle = fposmod(float(w.angle) + da, TAU)
		(w.spin as Node3D).rotation.x = w.angle          # +x = left: positive turns the top forward
		var deg := rad_to_deg(absf(da))
		(w.mat as ShaderMaterial).set_shader_parameter("blur",
				smoothstep(WHEEL_BLUR_FROM_DEG, WHEEL_BLUR_FULL_DEG, deg))
		if front: (w.pivot as Node3D).rotation.y = steer
	var lit := car.brake_pos > tail_pedal
	if lit != brake_lit:
		brake_lit = lit
		for t: Array in tail: (t[0] as StandardMaterial3D).albedo_texture = t[2] if lit else t[1]
