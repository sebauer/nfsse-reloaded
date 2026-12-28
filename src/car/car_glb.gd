## Cars drawn from own glTF models instead of the game's (experimental, docs/GRAPHICS.md "Own car models (GLB)"):
## `--carglb=<absolute directory>` draws every car whose <directory>/<CAR>.glb exists (CAR = the model folder's name:
## CZR1, DVIPER, ...; the player and the opponents) with that file. Without the option nothing here runs.
## CarMesh builds the game's model as always and stays in charge of everything that moves or glows; apply() only hides
## its meshes (body, well liners, 3D tyres) and hangs the GLB's into the same nodes: the body under `sprung` (pitch,
## roll, heave), the wheels under the wheels' spin nodes (steering, rolling, droop). The travel limits, the model box
## and the lamps' places (data/lights/cars.json) stay the game's; the wheels' centre, radius and width (rolling speed,
## skid marks, smoke) and body_box (the head beams start in front of it) become the GLB's.
## Frame: +y up, +z = the nose, +x = the car's left, metres, the road at y = 0, the centre line at x = 0. Along the car
## the GLB is moved so that its axles' midpoint lies on the game model's.
## Materials named cls_<class>__<name> get _shader_code(), the car shader with the class as a constant, and are listed in
## CarMesh.look, so every setting, light, tunnel, sky and glow value reaches them; others are drawn as imported. A third
## part, cls_<class>__<name>__<surface>, takes roughness, specular and metallic from SURFACES instead of the class.
class_name CarGlb
extends RefCounted

const OPTION := "--carglb"
const PREFIX := "cls_"
const WHEELS := ["fl", "fr", "rl", "rr"]
## Lamps: cls_light__<name> by the start of <name>; every other lamp (marker, turn signals, ...) never glows.
## The car fill light (CarMesh.CAR_FILL) on these models' bodies: it is strongest on down-facing faces because the original
## cars' textures are painted darker there; a model without painted shade looked lit from below. x = its strength, y = what is
## left of it on faces that point down, z ... w = the normal's world y over which it falls to that.
const FILL := Vector4(0.8, 0.35, 0.15, -0.5)
enum Lamp { NONE, TAIL, BRAKE, HEAD }
const LAMP_NAMES := {"tail": Lamp.TAIL, "brake3": Lamp.BRAKE, "head": Lamp.HEAD}
## The glow follows the lamp's own picture so the lens structure stays readable while lit: × (the texel's brightest
## channel / LAMP_PEAK percentile of it over the texture) ^ LAMP_CONTRAST, at least LAMP_FLOOR, at most 1. The bright ribs
## (and a lamp in one plain colour) glow like the original's 254 texels, which are one flat colour; followed only
## linearly, the film curve took the whole lens to one pale red.
const LAMP_PEAK := 0.95
const LAMP_CONTRAST := 1.4
const LAMP_FLOOR := 0.03
## Surfaces a material of SURFACE_CLASSES can name as the third part of its name (cls_chrome__lock__steel): roughness,
## specular, metallic in place of its class's values, on the body and on the wheels (there the colour stays wheel_values').
## Without a third part the class's values stay. Paint, glass and light have no surfaces: they are tuned centrally.
const SURFACES := {
	"plastic_matt": Vector3(0.75, 0.3, 0.0),
	"plastic_satin": Vector3(0.45, 0.4, 0.0),
	"rubber_seal": Vector3(0.8, 0.2, 0.0),
	"opening": Vector3(0.95, 0.1, 0.0),            # grilles, gaps, vents: a dark hole
	"alloy_painted": Vector3(0.4, 0.5, 0.8),
	"alloy_polished": Vector3(0.15, 0.5, 0.85),
	"steel": Vector3(0.25, 0.5, 0.9),
	"brake_disc": Vector3(0.35, 0.5, 0.8),
	"mirror": Vector3(0.03, 0.5, 1.0),
}
const SURFACE_CLASSES := ["trim", "chrome", "rubber"]

static var _dir: Variant = null         # the option's value ("" = off), read once
static var _states := {}                # car -> its parsed GLTFState (every instance is generated from it), null = unusable

## The option's directory, "" without it. A directory that does not exist is reported once.
static func directory() -> String:
	if _dir == null:
		_dir = ""
		for a in OS.get_cmdline_user_args():
			if a.begins_with(OPTION + "="): _dir = a.substr(OPTION.length() + 1)
		if _dir != "" and not DirAccess.dir_exists_absolute(_dir):
			push_error("%s: no directory %s" % [OPTION, _dir]); _dir = ""
	return _dir

## Draws `m` with its GLB if there is one. On any failure the error is reported once per car and `m` stays as it is.
static func apply(m: CarMesh) -> void:
	if directory() == "": return
	var path := directory().path_join(m.car_name + ".glb")
	if not _states.has(m.car_name):
		if not FileAccess.file_exists(path): return
		_states[m.car_name] = _load(path)
	if _states[m.car_name] == null: return
	var scene := GLTFDocument.new().generate_scene(_states[m.car_name])
	var err := "no scene in it" if scene == null else _fit(m, scene)
	if scene != null: scene.free()
	if err != "":
		_states[m.car_name] = null
		push_error("%s: %s: %s; the original model stays" % [OPTION, path, err])

static func _load(path: String) -> GLTFState:
	var st := GLTFState.new()
	var err := GLTFDocument.new().append_from_file(path, st)
	if err != OK:
		push_error("%s: cannot load %s (%s); the original model stays" % [OPTION, path, error_string(err)]); return null
	# textures without mipmaps (they would shimmer) get them
	var done := {}
	for mat: Material in st.get_materials():
		var bm := mat as BaseMaterial3D
		if bm == null: continue
		for slot: BaseMaterial3D.TextureParam in [BaseMaterial3D.TEXTURE_ALBEDO, BaseMaterial3D.TEXTURE_NORMAL]:
			var t := bm.get_texture(slot)
			if t == null: continue
			if not done.has(t): done[t] = _with_mipmaps(t, slot == BaseMaterial3D.TEXTURE_NORMAL)
			bm.set_texture(slot, done[t])
	return st

static func _with_mipmaps(t: Texture2D, normal: bool) -> Texture2D:
	var img := t.get_image()
	if img == null or img.has_mipmaps() or img.is_compressed(): return t
	return ImageTexture.create_from_image(img) if img.generate_mipmaps(normal) == OK else t

## Takes the meshes of `scene` over into `m`. Returns "" or why not; then `m` is unchanged.
static func _fit(m: CarMesh, scene: Node) -> String:
	if m.wheels.size() != WHEELS.size(): return "the game's model has no four wheels"
	# every mesh with its transform in the model frame, per wheel ("" = body)
	var parts := {"": []}
	var hub := {}                    # wheel -> its node's origin
	for k: String in WHEELS:
		var n := scene.find_child("wheel_" + k, true, false) as Node3D
		if n == null: return "no node wheel_" + k
		hub[k] = _to_root(n, scene).origin; parts[k] = []
	for nd: Node in [scene] + scene.find_children("*", "Node3D", true, false):
		var mesh: Mesh = null
		if nd is ImporterMeshInstance3D and nd.mesh != null: mesh = nd.mesh.get_mesh()
		elif nd is MeshInstance3D: mesh = nd.mesh
		if mesh == null: continue
		var key := ""
		var p := nd
		while p != null and key == "":
			for k: String in WHEELS: if p.name == "wheel_" + k: key = k
			p = p.get_parent()
		parts[key].append([mesh, _to_root(nd as Node3D, scene), str(nd.name)])
	for k: String in parts: if parts[k].is_empty(): return "no mesh in " + ("the body" if k == "" else "wheel_" + k)
	# along the car: the axles' midpoint on the game model's
	var dz := 0.0
	for k: String in WHEELS: dz += (float(m.wheels[k].centre.z) - float(hub[k].z)) / WHEELS.size()
	var shift := Vector3(0, 0, dz)

	for mi: MeshInstance3D in m.high.find_children("*", "MeshInstance3D", true, false): mi.visible = false
	var mats := {}
	var root := Node3D.new(); root.name = "glb_body"
	root.position = shift - Vector3(0, CarMesh.RIDE_LIFT, 0)      # `sprung` rests RIDE_LIFT up: at rest as modelled
	m.sprung.add_child(root)
	var box := AABB()
	for q: Array in parts[""]:
		root.add_child(_instance(m, q, q[1], false, mats))
		var b: AABB = (q[1] as Transform3D) * (q[0] as Mesh).get_aabb()
		box = b if box.size == Vector3.ZERO else box.merge(b)
	m.body_box = AABB(box.position + root.position, box.size)
	m.lamp_pos = _lamp_centres(parts[""], shift)
	for k: String in WHEELS:
		var w: Dictionary = m.wheels[k]
		var c: Vector3 = hub[k] + shift
		var sx := signf(c.x) if c.x != 0.0 else 1.0
		var tyre := _tyre_box(parts[k], hub[k])
		w.radius = tyre.size.y * 0.5; w.width = tyre.size.x
		w.centre = Vector3(tyre.end.x if sx > 0.0 else tyre.position.x, 0, 0) + c      # the tyre's outer face
		(w.pivot as Node3D).position = w.centre - Vector3(sx * (CarMesh.STEER_PIVOT * float(w.width) if w.front else 0.0), 0, 0)
		var off: Vector3 = c - (w.pivot as Node3D).position
		for q: Array in parts[k]:
			var xf: Transform3D = q[1]
			(w.spin as Node3D).add_child(_instance(m, q, Transform3D(xf.basis, xf.origin - hub[k] + off), true, mats))
	m.apply_look()                   # the settings and lights as they are now on the new materials
	return ""

static func _to_root(n: Node3D, root: Node) -> Transform3D:
	var xf := n.transform
	var p := n.get_parent()
	while p != null and n != root:
		if p is Node3D: xf = (p as Node3D).transform * xf
		if p == root: break
		p = p.get_parent()
	return xf

## The left lamp's centre (model frame, area-weighted) of the head and tail lamps: {"front", "tail"}, a kind without a
## lamp left out. Per kind the surface furthest out along the car counts (not the reflectors of closed pop-up lamps).
static func _lamp_centres(body: Array, shift: Vector3) -> Dictionary:
	var out := {}
	for q: Array in body:
		var mesh: Mesh = q[0]; var xf: Transform3D = q[1]
		for i in mesh.get_surface_count():
			var l := _lamp_of(mesh.surface_get_material(i))
			if l != Lamp.HEAD and l != Lamp.TAIL: continue
			var arr := mesh.surface_get_arrays(i)
			var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array(range(v.size()))
			var sum := Vector3.ZERO; var area := 0.0
			for t in range(0, idx.size() - 2, 3):
				var a := xf * v[idx[t]]; var b := xf * v[idx[t + 1]]; var c := xf * v[idx[t + 2]]
				var mid := (a + b + c) / 3.0
				if mid.x <= 0.0: continue
				var w := (b - a).cross(c - a).length()
				sum += mid * w; area += w
			if area <= 0.0: continue
			var key := "front" if l == Lamp.HEAD else "tail"
			var at := sum / area + shift
			if not out.has(key) or absf(at.z) > absf((out[key] as Vector3).z): out[key] = at
	return out

## The bounds of a wheel's rubber (the whole wheel if it has none) about its centre.
static func _tyre_box(wheel: Array, hub: Vector3) -> AABB:
	for rubber_only: bool in [true, false]:
		var lo := Vector3(INF, INF, INF); var hi := -lo
		for q: Array in wheel:
			var mesh: Mesh = q[0]; var xf: Transform3D = q[1]
			for i in mesh.get_surface_count():
				if rubber_only and _class_of(mesh.surface_get_material(i)) != "rubber": continue
				for v: Vector3 in mesh.surface_get_arrays(i)[Mesh.ARRAY_VERTEX]:
					var p := xf * v - hub
					lo = lo.min(p); hi = hi.max(p)
		if lo.x < INF: return AABB(lo, hi - lo)
	return AABB()

static func _instance(m: CarMesh, part: Array, xf: Transform3D, wheel: bool, mats: Dictionary) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = part[2]; mi.mesh = part[0]; mi.transform = xf; mi.layers = CarMesh.CAR_LAYER
	for i in mi.mesh.get_surface_count():
		var src := mi.mesh.surface_get_material(i) as BaseMaterial3D
		if CarMesh.MAT_CLASSES.find(_class_of(src)) < 0:
			if src != null and src.resource_name.begins_with(PREFIX):
				push_warning("%s: unknown class in material %s" % [OPTION, src.resource_name])
			continue
		var tangents: bool = ((mi.mesh as ArrayMesh).surface_get_format(i) & Mesh.ARRAY_FORMAT_TANGENT) != 0
		var key := [src, wheel, tangents]        # one material per GLB material and use
		if not mats.has(key): mats[key] = _material(src, wheel, tangents, m)
		mi.set_surface_override_material(i, mats[key])
	return mi

## The class of a material name ("" = not a cls_ name).
static func _class_of(src: Material) -> String:
	if src == null or not src.resource_name.begins_with(PREFIX): return ""
	return src.resource_name.substr(PREFIX.length()).get_slice("__", 0)

static func _lamp_of(src: Material) -> Lamp:
	if _class_of(src) != "light": return Lamp.NONE
	var nm := src.resource_name.get_slice("__", 1).to_lower()
	for k: String in LAMP_NAMES: if nm.begins_with(k): return LAMP_NAMES[k]
	return Lamp.NONE

## The glb_surf value of a material name: its SURFACES entry with w = 1, zero without a third part or (with a warning) for
## an unknown surface or a class that takes none.
static func _surface_of(src: Material) -> Vector4:
	if src.resource_name.get_slice_count("__") < 3: return Vector4.ZERO      # get_slice returns the whole name without a "__"
	var nm := src.resource_name.get_slice("__", 2)
	if not SURFACES.has(nm) or not _class_of(src) in SURFACE_CLASSES:
		push_warning("%s: %s in material %s" % [OPTION, "class without surfaces" if SURFACES.has(nm) else "unknown surface",
			src.resource_name])
		return Vector4.ZERO
	var v: Vector3 = SURFACES[nm]
	return Vector4(v.x, v.y, v.z, 1.0)

## The car material of one GLB material on one car (each car has its own daylight, lights and glow values).
static func _material(src: BaseMaterial3D, wheel: bool, tangents: bool, m: CarMesh) -> ShaderMaterial:
	var bumpy := src.normal_enabled and src.normal_texture != null and tangents
	var sm := ShaderMaterial.new()
	sm.shader = CarMesh._shader(_shader_code(src.cull_mode == BaseMaterial3D.CULL_DISABLED, bumpy))
	sm.set_shader_parameter("glb_cls", CarMesh.MAT_CLASSES.find(_class_of(src)))
	sm.set_shader_parameter("glb_wheel", wheel)
	sm.set_shader_parameter("glb_cut", src.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR)
	sm.set_shader_parameter("glb_lamp", _lamp_of(src))
	sm.set_shader_parameter("glb_surf", _surface_of(src))
	sm.set_shader_parameter("glb_fill", FILL)
	if _lamp_of(src) != Lamp.NONE:
		sm.set_shader_parameter("lamp_shade", Vector3(LAMP_FLOOR, LAMP_CONTRAST, _peak(src.albedo_texture)))
	sm.set_shader_parameter("albedo_col", src.albedo_color)
	sm.set_shader_parameter("uv_xf", Vector4(src.uv1_scale.x, src.uv1_scale.y, src.uv1_offset.x, src.uv1_offset.y))
	if src.albedo_texture != null: sm.set_shader_parameter("albedo_tex", src.albedo_texture)
	if bumpy:
		sm.set_shader_parameter("normal_tex", src.normal_texture)
		sm.set_shader_parameter("normal_k", src.normal_scale)
	m.look.append([sm, sm.shader, sm.shader])         # "Car materials" off: there is no unlit version
	return sm

## The LAMP_PEAK percentile of the texels' brightest channel (linear), 1 without a texture.
static func _peak(t: Texture2D) -> float:
	var img := t.get_image() if t != null else null
	if img == null or img.is_empty(): return 1.0
	if img.is_compressed(): img.decompress()
	img.clear_mipmaps(); img.resize(mini(img.get_width(), 64), mini(img.get_height(), 64), Image.INTERPOLATE_BILINEAR)
	var v := PackedFloat32Array()
	for y in img.get_height():
		for x in img.get_width():
			var c := img.get_pixel(x, y).srgb_to_linear()
			v.append(maxf(c.r, maxf(c.g, c.b)))
	v.sort()
	return maxf(v[int((v.size() - 1) * LAMP_PEAK)], 0.001)

## BODY_LIT_SHADER for a GLB material. Changed: the class is a constant (no class map); albedo = the GLB's colour ×
## texture, repeated, drawn opaque unless the material is cut out by alpha; its normal map; on the wheels the values of
## TYRE_LIT_SHADER (near-black rubber, neutral metal rims); the named surface's values (SURFACES); the glow by the
## lamp's name instead of the tail mask and the lamp radius. No wheel wells are cut out (`wells` stays 0).
static func _shader_code(double_sided: bool, normal_map: bool) -> String:
	var s := CarMesh.BODY_LIT_SHADER
	var swaps := [
		["uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;", GLB_GLSL],
		["void fragment() {\n", GLB_FUNC_GLSL + "void fragment() {\n"],
		["	vec2 msz = vec2(textureSize(mat_tex, 0));\n", ""],
		["	float mlod = log2(max(max(length(dFdx(UV * msz)), length(dFdy(UV * msz))), 1e-6));\n", ""],
		["vec4 c = texture(albedo_tex, UV);", "vec2 guv = UV * uv_xf.xy + uv_xf.zw;\n"
			+ "	vec4 c = texture(albedo_tex, guv) * albedo_col;\n	if (!glb_cut) c.a = 1.0;"
			+ (NORMAL_GLSL if normal_map else "")],
		["cls_fetch(UV, mlod, ids, cw);", "ids = ivec4(glb_cls); cw = vec4(1.0, 0.0, 0.0, 0.0);"],
		["a.x = cls_a[id].x; e.x = cls_e[id].x;", "if (glb_wheel) wheel_values(c.rgb, a, e);\n	if (glb_surf.w > 0.0) surface_values(a, e);"],
		["lamp_glow(c.rgb, id, mpos, UV)", "glb_glow(c.rgb)"],
		["float fw = smoothstep(fill_shape.x, fill_shape.y, fn_w.y) * (1.0 - smoothstep(0.0, fill_shape.z, dot(fn_w, sun_dir)));",
			"float fw = smoothstep(fill_shape.x, fill_shape.y, fn_w.y) * (1.0 - smoothstep(0.0, fill_shape.z, dot(fn_w, sun_dir)));\n"
			+ "			if (!glb_wheel) fw *= glb_fill.x * mix(1.0, glb_fill.y, smoothstep(glb_fill.z, glb_fill.w, fn_w.y));"],
		["fill_amb * fw;", "fill_amb * fw * (glb_wheel && glb_cls == 4 ? rubber_tone.z : 1.0);"]]
	if double_sided: swaps.append(["render_mode cull_back,", "render_mode cull_disabled,"])
	for r: Array in swaps:
		if s.count(r[0]) != 1: push_error("%s: BODY_LIT_SHADER changed, not found once: %s" % [OPTION, r[0]])
		s = s.replace(r[0], r[1])
	return s

const GLB_GLSL := """uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 albedo_col : source_color = vec4(1.0);
uniform vec4 uv_xf = vec4(1.0, 1.0, 0.0, 0.0);       // the texture's scale, offset
uniform sampler2D normal_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform float normal_k = 1.0;
uniform int glb_cls = 0;                             // MAT_CLASSES index
uniform bool glb_wheel = false;
uniform bool glb_cut = false;                        // alpha cut-out
uniform int glb_lamp = 0;                            // CarGlb.Lamp
uniform vec4 glb_surf = vec4(0.0);                   // CarGlb.SURFACES: roughness, specular, metallic; w = 1 when set
uniform vec4 glb_fill = vec4(1.0);                   // CarGlb.FILL
uniform vec3 lamp_shade = vec3(0.03, 1.4, 1.0);     // LAMP_FLOOR, LAMP_CONTRAST, the texture's peak (_peak)
uniform vec4 wheel_look = vec4(0.0, 1.0, 0.25, 0.6);   // as TYRE_LIT_SHADER: (unused), RIM_DESAT, RIM_ROUGHNESS, RIM_METALLIC
uniform vec3 rubber_tone = vec3(0.02, 0.035, 0.15);    // RUBBER_ALBEDO, RUBBER_FILL
uniform vec2 rubber_look = vec2(0.7, 0.35);            // RUBBER_ROUGHNESS, RUBBER_SPECULAR"""
const GLB_FUNC_GLSL := """// the wheel's rubber and rim: colour, class values (cls_a, cls_e) as TYRE_LIT_SHADER has them
void wheel_values(inout vec3 col, inout vec4 a, inout vec3 e) {
	float l = dot(col, vec3(0.2126, 0.7152, 0.0722));
	if (glb_cls == 4) {
		a = vec4(0.95, 0.2, 0.0, 0.0); e = vec3(rubber_look, 1.0);
		col = vec3(clamp(l, rubber_tone.x, rubber_tone.y));
	} else if (glb_cls == 3) {
		a = vec4(0.35, 0.5, wheel_look.w, 0.0); e = vec3(wheel_look.z, 0.5, 1.0);
		col = mix(col, vec3(l), wheel_look.y);
	}
}
// the values of a named surface (SURFACES) in place of the class's
void surface_values(inout vec4 a, inout vec3 e) {
	e = vec3(glb_surf.x, glb_surf.y, 1.0);
	a = vec4(max(glb_surf.x, 0.3), glb_surf.y, glb_surf.z, 0.0);   // max: a glossy surface must not raise the headlight / lamp reflections
}
// lamp_glow for a lamp told by its material (Lamp: 1 tail, 2 brake only, 3 head), the same glow values and colours,
// × the lamp's picture (LAMP_CONTRAST)
vec3 glb_glow(vec3 col) {
	if (glb_lamp == 0) return vec3(0.0);
	vec3 g = glb_lamp == 1 ? tail_rgb * tail_glow : (glb_lamp == 2 ? tail_rgb * max(tail_glow - tail_only, 0.0)
			: head_rgb * head_glow);
	vec3 t = col / max(albedo_col.rgb, vec3(1e-3));
	float k = clamp(max(t.r, max(t.g, t.b)) / lamp_shade.z, 0.0, 1.0);
	return g * max(pow(k, lamp_shade.y), lamp_shade.x);
}
"""
## The normal map goes into NORMAL itself (not NORMAL_MAP): the coat, glint and lamp terms in fragment() read NORMAL.
const NORMAL_GLSL := """
	vec3 nt = vec3((texture(normal_tex, guv).rg * 2.0 - 1.0) * normal_k, 0.0);
	nt.z = sqrt(max(1.0 - dot(nt.xy, nt.xy), 0.0));
	NORMAL = normalize(TANGENT * nt.x + BINORMAL * nt.y + NORMAL * nt.z);"""
