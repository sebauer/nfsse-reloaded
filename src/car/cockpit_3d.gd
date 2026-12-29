## The cockpit view with a modelled car interior instead of the game's dashboard picture (cockpit.gd). Reloaded only; docs/GRAPHICS.md
## "3D cockpit". For a car with a GamePaths.cockpit_glb whose own model (CarGlb) is drawn; otherwise, and with the switch off
## (panel "3D cockpit", --cockpit3d=off), the 2D cockpit as ever.
## GLB: the frame of the car's own model (+y up, +z the nose, +x the car's left, metres). Nodes: cockpit_static; steering_wheel (turns
## about its z, + = left); needle_speed, needle_rpm (about their z, - = clockwise, 0 = 12 o'clock); mirror_glass (UV 0 ... 1: u from the driver's
## left to the right, v down); eye. The needles' glTF extras: speed_deg (degrees per 10 mph), rpm_deg (per dial step).
## Light: pictures lm_static, lm_wheel (second UV set) and cabin of the GLB, see SHADER. Vertex colours: red = worn edges, green = polished.
## Materials' extras: det (the picture det_<name>: scanned grain; red, green = normal, blue = roughness, alpha = brightness), tile (metres),
## bump, rough_var, shade; light = the four terms of a part without a baked light.
## The interior and the car's body hang under the car's `sprung` node, but while this view is shown both are placed against the camera
## (place), not by the suspension: the driver sits in the car, so nothing in the cabin moves in the picture, as in the game.
class_name Cockpit3D
extends RefCounted

const OPTION := "--cockpit3d"
## Render layer 15: in this view the own car. The mirror and the car's reflection probe leave it and the interior out; the sun and
## the lamps take both as shadow casters like CarMesh.CAR_LAYER.
const BODY_LAYER := 1 << 14
## Render layer 14: the interior alone. No reflection probe reaches it: the car's would lay the blue sky on every part in the cabin.
const INNER_LAYER := 1 << 13
const LAYER := BODY_LAYER | INNER_LAYER
## Tuning. WHEEL_RATIO: degrees the wheel turns per unit of car.steer (1/256 circle, at most 30): the art's 22 degrees at 19 units.
const WHEEL_RATIO := 22.0 / 19.0
const AMBIENT := 4.8                   # what comes in through the windows, x the scene's ambient light
const AMBIENT_DAY := SceneLight.AMBIENT_ENERGY    # a normal day's ambient; below it (tunnel, night) the cabin
const AMBIENT_DARK := 1.8              # gets darker by this power of the ratio
const TUNNEL := 0.42                   # and in a tunnel, where the scene keeps its ambient light: walls instead of a sky (CarMesh.daylight)
const AMBIENT_HUE := 0.0               # share of the ambient light's colour kept (0 = grey: a cabin under a blue sky is not blue)
const SUN_SIDE := 0.45                 # the windows towards the sun are brighter by this share, those away from it darker
const GROUND := 0.6                    # the road's light against the sky's
const WARM := Vector3(1.01, 1.0, 0.99)  # what the cabin throws back is a little warmer than the sky
const FILL := 0.045                    # light the bake does not know (rear window), x a white surrounding's
const RELIEF := 0.9                    # how much the grain shows in the light from the windows
const LAMP_OPEN := 3.5                 # lamps (tunnel, street): x how open the baked light says a spot is towards them, at most 1
const REFLECT := 1.0                   # x what the parts mirror of the cabin and the windows
const SPECULAR := 1.0                  # x the materials' specular
const GRAIN := 1.0                     # x the depth of the grain
const FACE_LIGHT := 1.5                # the gauges' faces: x the light from the windows (they are read, not only seen)
const FACE_GLOW := 0.045               # their own light, x their picture
const NEEDLE_GLOW := 0.35              # the needles', x their colour
const GLASS := 1.0                     # x the reflection in the gauges' glass
const CABIN_SHADOW := 2.6              # m: the sun shadow's first range while this view is shown: under 1 mm per texel in the cabin
## "Seat height" (panel, --seat=<cm>): cm above the GLB's eye.
const SEAT_OPTION := "--seat="
const SEAT_MIN := -8.0
const SEAT_MAX := 4.0
## The mirror's picture: its width in pixels follows the glass on the screen, within these limits; the glass is W x H.
const MIRROR_PX := Vector2(192, 1024)
const MIRROR_ASPECT := 191.8 / 51.9
## Parts of the car's own model that stand where the interior is: not drawn in this view and without a shadow (the panes would keep the
## sun out; the roof and the interior itself cast).
const SHADOW_NODES := ["body_hardtop"]     # not drawn, but they keep the sun out
const HIDDEN_NODES := ["body_hardtop_liner", "body_hardtop_seal", "body_glass", "body_window_l", "body_window_r"]
const HIDDEN_SURFACES := {"body_trim": ["cls_trim__dark__opening", "cls_trim__black_matt__plastic_matt", "cls_trim__seal__rubber_seal"]}

## Everything in the cabin. The camera looks straight along the car, so view space is the cabin's frame (x right, y up, -z ahead).
## The place in the view comes from `at_view`, constant per part, and only the rotation from the model-view
## matrix: from world coordinates of some thousand metres in 32 bits the wheel, 35 cm from the eye, would tremble by about a pixel.
## Light of the surroundings: baked in four terms (interior/bake.py), the light of a white sky ahead, on the car's left, on its right and of a white ground,
## with what the cabin throws back (lm: square root of it; `cabin`: the same four terms as a panorama above the dashboard, five blurs one below the
## other). `sides` weights them, `ambient` is the scene's light. The sun comes with its shadow map; lamps have no shadow of the
## roof: the baked terms say how open a spot is towards them.
const SHADER_HEAD := """
shader_type spatial;
render_mode skip_vertex_transform, ambient_light_disabled%s;
uniform sampler2D cabin : hint_default_black, filter_linear, repeat_disable;
uniform float reflect_k = 1.0;
instance uniform vec3 at_view;
instance uniform vec3 ambient = vec3(0.4);     // linear, with AMBIENT
instance uniform vec4 sides = vec4(1.0);       // ahead, left, right, ground
varying vec3 o_pos;
varying vec3 o_nrm;
void vertex() {
	o_pos = VERTEX; o_nrm = NORMAL;
	NORMAL = normalize(mat3(MODELVIEW_MATRIX) * NORMAL);
	VERTEX = IN_SHADOW_PASS ? (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz : mat3(MODELVIEW_MATRIX) * VERTEX + at_view;
}
const float BLUR[5] = float[](0.12, 0.28, 0.45, 0.65, 0.9);
vec3 cabin_row(vec2 uv, int i) {
	vec4 t = texture(cabin, vec2(uv.x, (float(i) + clamp(uv.y, 0.008, 0.992)) / 5.0));
	return vec3(dot(t * t, sides));
}
vec3 mirrored(vec3 r, float rgh) {           // what the cabin shows in this direction, x the scene's light
	vec2 uv = vec2(atan(r.x, -r.z) / TAU + 0.5, acos(clamp(r.y, -1.0, 1.0)) / PI);
	int i = 0;
	while (i < 3 && rgh > BLUR[i + 1]) i++;
	return mix(cabin_row(uv, i), cabin_row(uv, i + 1), clamp((rgh - BLUR[i]) / (BLUR[i + 1] - BLUR[i]), 0.0, 1.0)) * ambient;
}
"""
const SHADER := """
uniform vec4 albedo : source_color = vec4(1.0);
uniform sampler2D albedo_tex : source_color, hint_default_white, filter_linear_mipmap_anisotropic;
uniform sampler2D det_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 det = vec4(0.0);          // tiles per metre (0 = none), depth, share in the roughness, in the brightness
uniform sampler2D lm : hint_default_black, filter_linear_mipmap, repeat_disable;
uniform vec4 lm_flat = vec4(-1.0);     // >= 0: these terms instead of the picture
uniform float rough = 0.7;
uniform float spec = 0.5;
uniform float metal = 0.0;
uniform float glow = 0.0;
uniform float light_k = 1.0;
uniform float fill = 0.012;
uniform float relief = 0.9;
uniform float lamp_open = 2.6;
varying vec4 lit;                      // the four terms here
void fragment() {
	vec3 ng = normalize(NORMAL); vec3 n = ng;
	vec3 c = albedo.rgb * texture(albedo_tex, UV).rgb;
	float ro = rough;
	if (det.x > 0.0) {                 // from three sides, in the part's own frame, at its real size
		vec3 on = normalize(o_nrm); vec3 w = pow(abs(on), vec3(6.0)); w /= w.x + w.y + w.z;
		vec3 p = o_pos * det.x;
		vec4 gx = texture(det_tex, p.zy); vec4 gy = texture(det_tex, p.xz); vec4 gz = texture(det_tex, p.xy);
		vec2 dx = gx.xy * 2.0 - 1.0; vec2 dy = gy.xy * 2.0 - 1.0; vec2 dz = gz.xy * 2.0 - 1.0;
		vec3 d = w.x * vec3(0.0, dx.y, dx.x) + w.y * vec3(dy.x, 0.0, dy.y) + w.z * vec3(dz.xy, 0.0);
		n = normalize(ng + mat3(VIEW_MATRIX) * mat3(MODEL_MATRIX) * (d - on * dot(d, on)) * det.y);
		vec4 g = gx * w.x + gy * w.y + gz * w.z;
		vec2 far = (w.x * texture(det_tex, p.zy * 0.137 + 0.31).ba + w.y * texture(det_tex, p.xz * 0.137 + 0.31).ba + w.z * texture(det_tex, p.xy * 0.137 + 0.31).ba) - 0.5;
		c *= 1.0 + det.w * 2.0 * (g.a - 0.5 + 0.35 * far.y);
		ro += det.z * 2.0 * (g.b - 0.5 + 0.5 * far.x);
	}
	c *= 1.0 + 0.30 * COLOR.r * float(lm_flat.x < 0.0);
	ro -= 0.10 * COLOR.g * float(lm_flat.x < 0.0);
	vec4 t = texture(lm, UV2); t = lm_flat.x < 0.0 ? t * t : lm_flat;
	lit = t;
	vec3 e = n - ng;                   // the grain in the light from the windows
	vec4 k = 1.0 + relief * vec4(dot(e, vec3(0.0, 0.35, -0.94)), dot(e, vec3(-0.94, 0.35, 0.0)), dot(e, vec3(0.94, 0.35, 0.0)), -e.y);
	float open = (dot(t * k, sides) + fill) * light_k;
	ALBEDO = c; NORMAL = n; ROUGHNESS = clamp(ro, 0.05, 1.0); SPECULAR = spec; METALLIC = metal;
	// in dark corners the panorama's windows are not to be seen
	float seen = smoothstep(0.0, 0.25, dot(t, vec4(1.0)));
	float nv = max(dot(n, VIEW), 1e-3);  // the reflection's share by roughness and angle (Karis' fit)
	vec4 q = ROUGHNESS * vec4(-1.0, -0.0275, -0.572, 0.022) + vec4(1.0, 0.0425, 1.04, -0.04);
	vec2 ab = vec2(-1.04, 1.04) * (min(q.x * q.x, exp2(-9.28 * nv)) * q.x + q.y) + q.zw;
	vec3 shine = mirrored(reflect(-VIEW, n), ROUGHNESS) * (mix(vec3(0.08 * spec), c, metal) * ab.x + ab.y) * reflect_k * mix(0.05, 1.0, seen);
	// nothing of the engine's ambient light (ambient_light_disabled): RADIANCE and IRRADIANCE let its sky through
	EMISSION = c * (1.0 - metal) * ambient * open + shine + c * glow;
}
void light() {
	float nl = clamp(dot(NORMAL, LIGHT), 0.0, 1.0);
	float a = ATTENUATION;
	if (!LIGHT_IS_DIRECTIONAL) {
		vec3 l = LIGHT; float h = max(l.x * l.x + l.z * l.z, 1e-5);
		vec4 b = vec4(max(-l.z, 0.0) * max(-l.z, 0.0), max(-l.x, 0.0) * max(-l.x, 0.0), max(l.x, 0.0) * max(l.x, 0.0), 0.0) / h;
		b = mix(b, vec4(0.0, 0.0, 0.0, 1.0), smoothstep(0.05, -0.10, l.y));
		a *= clamp(dot(b, lit) * lamp_open, 0.0, 1.0) * (1.0 - 0.8 * smoothstep(0.55, 0.95, l.y));
	}
	DIFFUSE_LIGHT += LIGHT_COLOR * nl / PI * a;
	vec3 hv = normalize(LIGHT + VIEW); float nh = clamp(dot(NORMAL, hv), 0.0, 1.0); float nv = max(dot(NORMAL, VIEW), 1e-3); float vh = clamp(dot(VIEW, hv), 0.0, 1.0);
	float al = max(ROUGHNESS * ROUGHNESS, 0.02); float a2 = al * al; float q = nh * nh * (a2 - 1.0) + 1.0;
	float vis = 0.5 / max(nl * sqrt(nv * nv * (1.0 - a2) + a2) + nv * sqrt(nl * nl * (1.0 - a2) + a2), 1e-4);
	vec3 f0 = mix(vec3(0.04), ALBEDO, METALLIC);
	SPECULAR_LIGHT += LIGHT_COLOR * nl * a * min(a2 / (PI * q * q) * vis, 8.0) * (f0 + (1.0 - f0) * pow(1.0 - vh, 5.0));
}
"""
## The gauges' glass: only what it mirrors is added, so it can darken or veil nothing; a pane is slightly domed.
const GLASS_SHADER := """
void fragment() {
	vec3 n = normalize(NORMAL + vec3(UV.x - 0.5, 0.5 - UV.y, 0.0) * 0.55);
	float f = 0.05 + 0.95 * pow(1.0 - clamp(dot(n, VIEW), 0.0, 1.0), 5.0);
	// and a faint slanted band of the side window over the upper left
	float d = dot(UV - 0.5, vec2(-0.55, -0.84));
	ALBEDO = (mirrored(reflect(-VIEW, n), 0.12) * f + ambient * sides.y * 0.022 * smoothstep(0.02, 0.10, d) * (1.0 - 0.75 * smoothstep(0.10, 0.45, d))) * reflect_k;
}
"""

static var enabled := not (OPTION + "=off") in OS.get_cmdline_user_args()    # panel "3D cockpit"
static var _states := {}                # file -> its GLTFState, null = unusable (reported once)
static var seat := 0.0                  # "Seat height", cm
static var _shaders: Array[Shader] = [] # parts, glass

var on := false                         # shown in this frame's view (show)
var eye := Vector3.ZERO                 # the driver's eye in the car body's frame (as GAME_CAMS mode 0's offset)
var glass := PackedVector2Array()       # the mirror glass on the screen (window pixels), empty = not completely in the window
var glass_uv := PackedVector2Array()
var glass_idx := PackedInt32Array()
var light: SceneLight                    # the sun and its shadow's ranges
var cockpit: Cockpit                    # the 2D cockpit: its dash JSON (rpm step) and its overlay, which draws the mirror
var car: CarModel
var mesh: CarMesh
var root: Node3D                        # the interior, null = this car has none
var body: Node3D                        # the car's own model (CarGlb's glb_body)
var _body_rest: Transform3D             # its place under `sprung`
var _eye_glb := Vector3.ZERO            # with the seat's height
var _eye_node := Vector3.ZERO           # as in the GLB
var _seat := 0.0                        # the seat _eye_glb has
var _wheel: Node3D
var _needles := {}                      # "speed" / "rpm" -> [node, rest basis, degrees per step]
var _wheel_rest: Basis
var _outer: Array = []                  # [node of the car's own model, whether this view shows it]
var _roof: Array = []                   # SHADOW_NODES: only their shadow in this view
var _amb := Vector3(-1, 0, 0)           # the ambient light the parts have
var _glass_pts := PackedVector3Array()  # the glass in the GLB's frame
var _glass_key := []
var _now := Vector3.ZERO                # steering, rpm, speed (m/s) of the last tick ...
var _prev := Vector3.ZERO               # ... and of the one before

## A new car body `m` (null: the box placeholder): its interior, if there is one.
func attach(m: CarMesh, c: CarModel) -> void:
	if on and light != null: light.set_shadow_distance(light.sun.directional_shadow_max_distance)     # the scene's ranges again, as in show
	on = false; root = null; body = null; mesh = m; _needles = {}; _outer = []; _roof = []; _amb.x = -1.0; glass.clear(); _glass_key = []
	if cockpit != null: cockpit.view_3d = null
	if car != c:
		car = c; car.ticked.connect(_tick)
	_tick(); _tick()
	if m == null or m.sprung == null: return
	body = m.sprung.get_node_or_null("glb_body")
	if body == null: return
	var path := GamePaths.cockpit_glb(CarGlb.directory(), m.car_name)
	if not FileAccess.file_exists(path): return
	if not _states.has(path): _states[path] = _load(path)
	if _states[path] == null: return
	var scene := GLTFDocument.new().generate_scene(_states[path])
	var err := "no scene in it" if scene == null else _build(scene, _states[path])
	if scene != null: scene.free()
	if err != "":
		_states[path] = null
		push_error("3D cockpit: %s: %s; the 2D cockpit stays" % [path, err])

static func _load(path: String) -> GLTFState:
	var st := GLTFState.new()
	var err := GLTFDocument.new().append_from_file(path, st)
	if err == OK: return st
	push_error("3D cockpit: cannot load %s (%s); the 2D cockpit stays" % [path, error_string(err)])
	return null

## The interior out of `scene`. Returns "" or why not; then nothing is changed.
func _build(scene: Node, st: GLTFState) -> String:
	var n := {}
	for k: String in ["cockpit_static", "steering_wheel", "needle_speed", "needle_rpm", "mirror_glass", "eye"]:
		n[k] = scene.find_child(k, true, false) as Node3D
		if n[k] == null: return "no node " + k
		if k != "eye" and _mesh_of(n[k]) == null: return "no mesh in " + k
	var tables := {}
	for nd: Dictionary in st.json.get("nodes", []):
		var ex: Dictionary = nd.get("extras", {})
		if nd.get("name") == "needle_speed": tables["speed"] = ex.get("speed_deg", [])
		if nd.get("name") == "needle_rpm": tables["rpm"] = ex.get("rpm_deg", [])
	for k: String in ["speed", "rpm"]: if (tables.get(k, []) as Array).size() < 2: return "no table for needle_" + k
	_body_rest = body.transform
	_eye_node = CarGlb._to_root(n["eye"], scene).origin
	root = Node3D.new(); root.name = "glb_cockpit"; root.transform = _body_rest; root.visible = false
	var mats := {}; var pics := _pictures(st); var ex := _extras(st)
	for k: String in ["cockpit_static", "steering_wheel", "needle_speed", "needle_rpm", "mirror_glass"]:
		var mi := MeshInstance3D.new(); mi.name = k
		mi.mesh = _mesh_of(n[k]); mi.transform = CarGlb._to_root(n[k], scene); mi.layers = INNER_LAYER
		mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED     # only the sides the driver sees are modelled
		for i in mi.mesh.get_surface_count():
			var src := mi.mesh.surface_get_material(i) as BaseMaterial3D
			if not mats.has(src): mats[src] = _material(src, ex.get(src.resource_name if src != null else "", {}), pics, k)
			mi.set_surface_override_material(i, mats[src])
		root.add_child(mi)
		if k == "steering_wheel": _wheel = mi; _wheel_rest = mi.basis
		elif k.begins_with("needle_"): _needles[k.substr(7)] = [mi, mi.basis, tables[k.substr(7)]]
	var gl := root.get_node("mirror_glass") as MeshInstance3D
	_glass_pts.clear(); glass_uv.clear(); glass_idx.clear()
	for i in gl.mesh.get_surface_count():
		var a := gl.mesh.surface_get_arrays(i)
		var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var idx: PackedInt32Array = a[Mesh.ARRAY_INDEX] if a[Mesh.ARRAY_INDEX] != null else PackedInt32Array(range(v.size()))
		for j in idx: glass_idx.append(j + _glass_pts.size())
		for p in v: _glass_pts.append(gl.transform * p)
		for uv: Vector2 in a[Mesh.ARRAY_TEX_UV]: glass_uv.append(Vector2(1.0 - uv.x, uv.y))      # the camera looks back: left and right swapped
	_split_body()
	mesh.sprung.add_child(root)
	_sit()
	return ""

## The eye at the seat's height; everything that hangs on it.
func _sit() -> void:
	_seat = seat
	_eye_glb = _eye_node + Vector3(0, seat * 0.01, 0)
	eye = _eye_glb + _body_rest.origin + Vector3(0, CarMesh.RIDE_LIFT, 0)     # `sprung` at rest is RIDE_LIFT up
	for mi: MeshInstance3D in root.get_children(): mi.set_instance_shader_parameter("at_view", _to_view(mi.transform.origin))
	_glass_key = []

static func _mesh_of(n: Node) -> Mesh:
	if n is ImporterMeshInstance3D: return n.mesh.get_mesh() if n.mesh != null else null
	return (n as MeshInstance3D).mesh if n is MeshInstance3D else null

## A point of the GLB's frame in the camera's (x right, y up, -z forward).
func _to_view(p: Vector3) -> Vector3:
	var d := p - _eye_glb
	return Vector3(-d.x, d.y, -d.z)

## The GLB's own pictures by name: lm_*, cabin, det_*.
static func _pictures(st: GLTFState) -> Dictionary:
	var r := {}
	var imgs: Array = st.json.get("images", []); var tex := st.get_images()
	for i in mini(imgs.size(), tex.size()):
		var k := str((imgs[i] as Dictionary).get("name", ""))
		if tex[i] != null and (k == "cabin" or k.begins_with("lm_") or k.begins_with("det_")): r[k] = tex[i] if k == "cabin" else CarGlb._with_mipmaps(tex[i], false)
	return r

## Material name -> its extras.
static func _extras(st: GLTFState) -> Dictionary:
	var r := {}
	for m: Dictionary in st.json.get("materials", []): r[m.get("name", "")] = m.get("extras", {})
	return r

static func _material(src: BaseMaterial3D, ex: Dictionary, pics: Dictionary, node: String) -> ShaderMaterial:
	if _shaders.is_empty():
		for c: Array in [["", SHADER], [", unshaded, blend_add, shadows_disabled, depth_draw_never", GLASS_SHADER]]:
			var sh := Shader.new(); sh.code = SHADER_HEAD % c[0] + c[1]; _shaders.append(sh)
	var m := ShaderMaterial.new(); m.shader = _shaders[0]
	if src == null: return m
	var kind := src.resource_name
	m.set_shader_parameter("cabin", pics.get("cabin"))
	if kind.begins_with("cls_glass"): m.shader = _shaders[1]; m.set_shader_parameter("reflect_k", GLASS); return m
	var gauge := kind.contains("__gauge")
	m.set_shader_parameter("albedo", Color(src.albedo_color, 1.0))
	if src.albedo_texture != null: m.set_shader_parameter("albedo_tex", CarGlb._with_mipmaps(src.albedo_texture, false))
	m.set_shader_parameter("rough", src.roughness)
	m.set_shader_parameter("spec", 0.5 * SPECULAR)
	m.set_shader_parameter("metal", src.metallic * 0.9)
	m.set_shader_parameter("reflect_k", REFLECT); m.set_shader_parameter("relief", RELIEF); m.set_shader_parameter("fill", FILL); m.set_shader_parameter("lamp_open", LAMP_OPEN)
	m.set_shader_parameter("lm", pics.get("lm_wheel" if node == "steering_wheel" else "lm_static"))
	if ex.has("light"): var l: Array = ex["light"]; m.set_shader_parameter("lm_flat", Vector4(l[0], l[1], l[2], l[3]))
	if pics.has("det_" + str(ex.get("det", ""))):
		m.set_shader_parameter("det_tex", pics["det_" + str(ex["det"])])
		m.set_shader_parameter("det", Vector4(1.0 / float(ex["tile"]), float(ex["bump"]) * GRAIN, float(ex["rough_var"]), float(ex["shade"])))
	m.set_shader_parameter("light_k", FACE_LIGHT if gauge or kind.ends_with("__needle") else 1.0)
	m.set_shader_parameter("glow", FACE_GLOW if gauge else (NEEDLE_GLOW if kind.ends_with("__needle") else 0.0))
	if kind.ends_with("__mirror"): m.set_shader_parameter("albedo", Color.BLACK); m.set_shader_parameter("reflect_k", 0.0)      # the overlay draws the picture on it
	return m

## What of the car's own model this view shows: whole nodes, and for a mesh with some hidden surfaces a copy without them.
func _split_body() -> void:
	for mi: MeshInstance3D in body.find_children("*", "MeshInstance3D", false, false):
		if str(mi.name) in SHADOW_NODES: _roof.append(mi); continue
		if str(mi.name) in HIDDEN_NODES: _outer.append([mi, false]); continue
		if not HIDDEN_SURFACES.has(str(mi.name)): continue
		var am := ArrayMesh.new(); var over: Array[Material] = []
		for i in mi.mesh.get_surface_count():
			var src := mi.mesh.surface_get_material(i)
			if src != null and src.resource_name in HIDDEN_SURFACES[str(mi.name)]: continue
			am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, mi.mesh.surface_get_arrays(i))
			over.append(mi.get_surface_override_material(i))
		var twin := MeshInstance3D.new(); twin.name = str(mi.name) + "_open"; twin.mesh = am; twin.transform = mi.transform
		twin.layers = mi.layers; twin.gi_mode = mi.gi_mode; twin.visible = false
		for i in over.size(): twin.set_surface_override_material(i, over[i])
		body.add_child(twin)
		_outer.append([mi, false]); _outer.append([twin, true])

## Whether the view is this one: `want` = the cockpit view is drawn. Off: the car as it was, nothing of the interior.
func show(want: bool) -> bool:
	want = want and enabled and root != null
	if want == on: return on
	on = want
	root.visible = on
	for o: Array in _outer: (o[0] as Node3D).visible = o[1] == on
	for mi: MeshInstance3D in _roof: mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY if on else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	var from := CarMesh.CAR_LAYER if on else BODY_LAYER
	for mi: MeshInstance3D in mesh.find_children("*", "MeshInstance3D", true, false):
		if mi.layers == from and not root.is_ancestor_of(mi): mi.layers = BODY_LAYER if on else CarMesh.CAR_LAYER
	if not on:
		body.transform = _body_rest; glass.clear(); _glass_key = []
		if light != null: light.set_shadow_distance(light.sun.directional_shadow_max_distance)
	cockpit.view_3d = self if on else null
	return on

func _tick() -> void:
	_prev = _now
	_now = Vector3(car.steer, car.rpm, car.v_long)

## Per drawn frame, after the car mesh's update: the cabin around the camera `cam`, wheel and needles between the 30 Hz ticks.
func place(cam: Transform3D) -> void:
	if not on: return
	if _seat != seat: _sit()
	var b := cam.basis.orthonormalized() * Basis(Vector3.UP, PI)
	var cabin := Transform3D(b, cam.origin - b * _eye_glb)
	root.global_transform = cabin; body.global_transform = cabin
	_light(b)
	var v := _prev.lerp(_now, car.render_k())
	_wheel.basis = _wheel_rest * Basis(Vector3.BACK, deg_to_rad(clampf(v.x, -30.0, 30.0) * WHEEL_RATIO))
	# the values and limits of the 2D needles (Cockpit._tach, _speedo)
	var t: Dictionary = cockpit.info["tach"]
	var rpm := minf(v.y, float(car.p.get("redline", 6000.0)) + float(t["rpm_over_redline"]))
	_point("rpm", rpm / float(t["rpm_step"]))
	_point("speed", absf(v.z) * Cockpit.MPH_PER_MPS / 10.0)

## The light that comes in through the windows: the scene's ambient light (SceneLight: track, tunnel darkness), mostly without its colour, by the
## side the sun stands on. `b` = the cabin's axes. And the sun shadow's ranges: the first one only for the cabin.
func _light(b: Basis) -> void:
	var env := mesh.get_world_3d().environment
	if env == null: return
	var c := env.ambient_light_color.srgb_to_linear()
	var y := c.get_luminance()
	var day := minf(env.ambient_light_energy * y / AMBIENT_DAY, 1.0)
	var a := Vector3(y, y, y).lerp(Vector3(c.r, c.g, c.b), AMBIENT_HUE) * WARM * env.ambient_light_energy * AMBIENT * pow(day, AMBIENT_DARK - 1.0) * lerpf(TUNNEL, 1.0, mesh.daylight)
	var w := Vector4(1.0, 1.0, 1.0, GROUND)
	if light != null and light.sun != null:
		var d := light.sun.global_basis.z * b                  # to the sun; x = the car's left, z = its nose
		var k := SUN_SIDE * day * mesh.daylight * minf(light.sun.light_energy / SceneLight.SUN_ENERGY, 1.0)
		w = Vector4(1.0 + k * d.z, 1.0 + k * d.x, 1.0 - k * d.x, GROUND)
		var far := light.sun.directional_shadow_max_distance
		if absf(light.sun.directional_shadow_split_1 * far - CABIN_SHADOW) > 0.01:      # as set by the scene: moved up by one, the third range goes
			light.sun.directional_shadow_split_3 = light.sun.directional_shadow_split_2
			light.sun.directional_shadow_split_2 = light.sun.directional_shadow_split_1
			light.sun.directional_shadow_split_1 = CABIN_SHADOW / far
	for mi: MeshInstance3D in root.get_children():
		if a != _amb: mi.set_instance_shader_parameter("ambient", a)
		mi.set_instance_shader_parameter("sides", w)
	_amb = a

func _point(k: String, value: float) -> void:
	(_needles[k][0] as Node3D).basis = (_needles[k][1] as Basis) * Basis(Vector3.BACK, -deg_to_rad(table_at(_needles[k][2], value)))

## A dial's angle (degrees clockwise from 12 o'clock) at `value` steps, held at the table's end like Cockpit._needle_tip.
static func table_at(t: Array, value: float) -> float:
	var i := clampi(int(floorf(value)), 0, t.size() - 1)
	return lerpf(float(t[i]), float(t[mini(i + 1, t.size() - 1)]), clampf(value - float(i), 0.0, 1.0))

## The mirror glass on the screen for the camera's projection as set now; returns the mirror picture's size, zero while the glass is not
## completely in the window (the 2D cockpit then draws the picture as an inset at the game's place).
func fit_mirror(cam: Camera3D) -> Vector2:
	var vs := cam.get_viewport().get_visible_rect().size
	var key := [vs, cam.size, cam.frustum_offset, cam.near]
	if key != _glass_key:
		_glass_key = key; glass.clear()
		var pr := cam.get_camera_projection()
		for g in _glass_pts:
			var p := _to_view(g)
			var c := pr * Vector4(p.x, p.y, p.z, 1.0)
			if c.w <= 0.0: glass.clear(); break
			glass.append(Vector2(0.5 + 0.5 * c.x / c.w, 0.5 - 0.5 * c.y / c.w) * vs)
			if not Rect2(Vector2.ZERO, vs).has_point(glass[-1]): glass.clear(); break
	if glass.is_empty(): return Vector2.ZERO
	var lo := glass[0].x; var hi := lo
	for p in glass: lo = minf(lo, p.x); hi = maxf(hi, p.x)
	var w := clampf(hi - lo, MIRROR_PX.x, MIRROR_PX.y)
	return Vector2(w, w / MIRROR_ASPECT)

## Game panel, Lighting -> "Cockpit": "3D cockpit" (--cockpit3d=off).
static func add_control(box: VBoxContainer) -> void:
	var cb := CheckBox.new(); cb.text = "3D cockpit"; cb.button_pressed = enabled; cb.focus_mode = Control.FOCUS_NONE
	cb.tooltip_text = "Cockpit view: a modelled interior for cars that have one installed (gamedata/cars/reloaded/cockpit/), with \"New car models\" on.\nOff = the game's dashboard. --cockpit3d=off"
	cb.toggled.connect(func(v: bool) -> void: enabled = v)
	box.add_child(cb)
	for a in OS.get_cmdline_user_args():
		if a.begins_with(SEAT_OPTION): seat = clampf(float(a.substr(SEAT_OPTION.length())), SEAT_MIN, SEAT_MAX)
	var l := Label.new(); l.add_theme_font_size_override("font_size", 13); l.add_theme_color_override("font_color", Color(1, 0.85, 0.3))
	var s := HSlider.new(); s.min_value = SEAT_MIN; s.max_value = SEAT_MAX; s.step = 0.5; s.value = seat; s.focus_mode = Control.FOCUS_NONE
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL; s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	s.tooltip_text = "3D cockpit: the driver's eye higher or lower (the 2D cockpit keeps the game's). --seat=<cm>"
	l.tooltip_text = s.tooltip_text; l.mouse_filter = Control.MOUSE_FILTER_PASS
	var set_seat := func(v: float) -> void: seat = v; l.text = "Seat height %+.1f cm" % v
	s.value_changed.connect(set_seat); set_seat.call(s.value)
	var row := HBoxContainer.new(); box.add_child(row); row.add_child(l); row.add_child(s)
