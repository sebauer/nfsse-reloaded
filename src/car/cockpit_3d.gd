## The cockpit view with a modelled car interior instead of the game's dashboard picture (cockpit.gd). Reloaded only; docs/GRAPHICS.md
## "3D cockpit". For a car with a GamePaths.cockpit_glb whose own model (CarGlb) is drawn; otherwise, and with the switch off
## (panel "3D cockpit", --cockpit3d=off), the 2D cockpit as ever.
## GLB: the frame of the car's own model (+y up, +z the nose, +x the car's left, metres). Nodes: cockpit_static; steering_wheel (turns
## about its z, + = left); needle_speed, needle_rpm (about their z, - = clockwise, 0 = 12 o'clock); mirror_glass (UV 0 ... 1: u from the driver's
## left to the right, v down); eye. The needles' glTF extras: speed_deg (degrees per 10 mph), rpm_deg (per dial step). Vertex colours:
## ambient occlusion, baked, for the ambient light only. Materials' extras: grain (the picture grain_<name>: normal, height), tile (metres), bump, shade.
## The interior and the car's body hang under the car's `sprung` node, but while this view is shown both are placed against the camera
## (place), not by the suspension: the driver sits in the car, so nothing in the cabin moves in the picture, as in the game.
class_name Cockpit3D
extends RefCounted

const OPTION := "--cockpit3d"
## Render layer 15: the interior and, in this view, the own car. The mirror and the car's reflection probe leave it out; the sun and
## the lamps take it as a shadow caster like CarMesh.CAR_LAYER.
const LAYER := 1 << 14
## Tuning. WHEEL_RATIO: degrees the wheel turns per unit of car.steer (1/256 circle, at most 30): the art's 22 degrees at 19 units.
const WHEEL_RATIO := 22.0 / 19.0
const AMBIENT := 2.0                   # x the scene's ambient light in the cabin (before the baked occlusion)
const AMBIENT_DAY := SceneLight.AMBIENT_ENERGY    # a normal day's ambient; below it (tunnel, night) the cabin
const AMBIENT_DARK := 2.0              # gets darker by this power of the ratio: only what comes through the windows lights it
const AMBIENT_HUE := 0.2               # share of the ambient light's colour kept (0 = grey: a cabin under a blue sky is not blue)
const AMBIENT_UP := 0.3                # more ambient on faces that look up, less on those that look down
const AO_FLOOR := 0.35                 # what is left of the ambient where the bake says none
const LIFT := 0.004                    # + albedo (linear): the darkest plastics are no hole in the picture
const SHEEN := 1.0                     # x the reflection of the light from the windscreen: a soft gradient, no picture of the sky
const SPECULAR := 0.8                  # x the materials' specular (sun, sheen)
const GRAIN := 1.0                     # x the depth of the leather's and the cloth's grain
const FACE_GLOW := 0.12                # the gauges' own light, x their picture
const NEEDLE_GLOW := 0.5               # the needles', x their colour
## The mirror's picture: its width in pixels follows the glass on the screen, within these limits; the glass is W x H.
const MIRROR_PX := Vector2(192, 1024)
const MIRROR_ASPECT := 191.8 / 51.9
## Parts of the car's own model that stand where the interior is: not drawn in this view and without a shadow (the panes would keep the
## sun out; the roof and the interior itself cast).
const SHADOW_NODES := ["body_hardtop"]     # not drawn, but they keep the sun out
const HIDDEN_NODES := ["body_hardtop_liner", "body_hardtop_seal", "body_glass", "body_window_l", "body_window_r"]
const HIDDEN_SURFACES := {"body_trim": ["cls_trim__dark__opening", "cls_trim__black_matt__plastic_matt", "cls_trim__seal__rubber_seal"]}

## Everything in the cabin. The place in the view comes from `at_view`, constant per part, and only the rotation from the model-view
## matrix: from world coordinates of some thousand metres in 32 bits the wheel, 35 cm from the eye, would tremble by about a pixel.
const SHADER := """
shader_type spatial;
render_mode skip_vertex_transform;
uniform vec4 albedo : source_color = vec4(1.0);
uniform sampler2D albedo_tex : source_color, hint_default_white, filter_linear_mipmap_anisotropic;
uniform sampler2D grain_tex : hint_default_black, filter_linear_mipmap_anisotropic, repeat_enable;     // normal x, y, height
uniform vec3 grain = vec3(0.0);        // tiles per metre, depth, share in the colour; 0 = smooth
uniform float rough = 0.7;
uniform float spec = 0.4;
uniform float metal = 0.0;
uniform float glow = 0.0;
uniform float ao_floor = 0.1;
uniform float ambient_up = 0.3;
uniform float sheen = 1.0;
instance uniform vec3 at_view;
instance uniform vec3 ambient = vec3(0.4);     // linear, with AMBIENT
varying vec3 o_pos;
varying vec3 o_nrm;
void vertex() {
	o_pos = VERTEX; o_nrm = NORMAL;
	NORMAL = normalize(mat3(MODELVIEW_MATRIX) * NORMAL);
	VERTEX = IN_SHADOW_PASS ? (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz : mat3(MODELVIEW_MATRIX) * VERTEX + at_view;
}
void fragment() {
	vec3 n = normalize(NORMAL);
	ALBEDO = albedo.rgb * texture(albedo_tex, UV).rgb;
	if (grain.x > 0.0) {               // from three sides, in the part's own frame: no seams, no texture coordinates
		vec3 on = normalize(o_nrm); vec3 w = pow(abs(on), vec3(6.0)); w /= w.x + w.y + w.z;
		vec3 p = o_pos * grain.x;
		vec3 gx = texture(grain_tex, p.zy).xyz; vec3 gy = texture(grain_tex, p.xz).xyz; vec3 gz = texture(grain_tex, p.xy).xyz;
		vec2 dx = gx.xy * 2.0 - 1.0; vec2 dy = gy.xy * 2.0 - 1.0; vec2 dz = gz.xy * 2.0 - 1.0;
		vec3 d = w.x * vec3(0.0, dx.y, dx.x) + w.y * vec3(dy.x, 0.0, dy.y) + w.z * vec3(dz.x, dz.y, 0.0);
		n = normalize(n + mat3(VIEW_MATRIX) * mat3(MODEL_MATRIX) * (d - on * dot(d, on)) * grain.y);
		ALBEDO *= 1.0 + grain.z * (w.x * gx.z + w.y * gy.z + w.z * gz.z - 0.5) * 2.0;
	}
	NORMAL = n;
	float ao = mix(ao_floor, 1.0, COLOR.r);
	ROUGHNESS = rough; SPECULAR = spec; METALLIC = metal;
	// the ambient as emission: neutral, with the baked occlusion and without the screen's; what glossy parts mirror is
	// the windscreen's light, brighter from the front and above, dark from the seats
	vec3 r = reflect(-VIEW, n);
	RADIANCE = vec4(ambient * ao * sheen * mix(0.12, 2.2, smoothstep(-0.35, 0.95, 0.75 * r.y - 0.65 * r.z)), 1.0);
	IRRADIANCE = vec4(0.0, 0.0, 0.0, 1.0);
	EMISSION = ALBEDO * (1.0 - metal) * ambient * ao * (1.0 + ambient_up * n.y) + ALBEDO * glow;
}
"""

static var enabled := not (OPTION + "=off") in OS.get_cmdline_user_args()    # panel "3D cockpit"
static var _states := {}                # file -> its GLTFState, null = unusable (reported once)
static var _shader: Shader

var on := false                         # shown in this frame's view (show)
var eye := Vector3.ZERO                 # the driver's eye in the car body's frame (as GAME_CAMS mode 0's offset)
var glass := PackedVector2Array()       # the mirror glass on the screen (window pixels), empty = not completely in the window
var glass_uv := PackedVector2Array()
var glass_idx := PackedInt32Array()
var cockpit: Cockpit                    # the 2D cockpit: its dash JSON (rpm step) and its overlay, which draws the mirror
var car: CarModel
var mesh: CarMesh
var root: Node3D                        # the interior, null = this car has none
var body: Node3D                        # the car's own model (CarGlb's glb_body)
var _body_rest: Transform3D             # its place under `sprung`
var _eye_glb := Vector3.ZERO
var _wheel: Node3D
var _needles := {}                      # "speed" / "rpm" -> [node, rest basis, degrees per step]
var _wheel_rest: Basis
var _outer: Array = []                  # [node of the car's own model, whether this view shows it]
var _roof: Array = []                   # SHADOW_NODES: only their shadow in this view
var _amb := Vector3(-1, 0, 0)           # the ambient light the parts have
var _glass_pts := PackedVector3Array()  # the glass in the camera's frame
var _glass_key := []
var _now := Vector3.ZERO                # steering, rpm, speed (m/s) of the last tick ...
var _prev := Vector3.ZERO               # ... and of the one before

## A new car body `m` (null: the box placeholder): its interior, if there is one.
func attach(m: CarMesh, c: CarModel) -> void:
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
	_eye_glb = CarGlb._to_root(n["eye"], scene).origin
	eye = _eye_glb + _body_rest.origin + Vector3(0, CarMesh.RIDE_LIFT, 0)     # `sprung` at rest is RIDE_LIFT up
	root = Node3D.new(); root.name = "glb_cockpit"; root.transform = _body_rest; root.visible = false
	var mats := {}; var grain := _grain(st)
	for k: String in ["cockpit_static", "steering_wheel", "needle_speed", "needle_rpm", "mirror_glass"]:
		var mi := MeshInstance3D.new(); mi.name = k
		mi.mesh = _mesh_of(n[k]); mi.transform = CarGlb._to_root(n[k], scene); mi.layers = LAYER
		mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED     # only the sides the driver sees are modelled
		for i in mi.mesh.get_surface_count():
			var src := mi.mesh.surface_get_material(i) as BaseMaterial3D
			if not mats.has(src): mats[src] = _material(src, grain)
			mi.set_surface_override_material(i, mats[src])
		mi.set_instance_shader_parameter("at_view", _to_view(mi.transform.origin))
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
		for p in v: _glass_pts.append(_to_view(gl.transform * p))
		for uv: Vector2 in a[Mesh.ARRAY_TEX_UV]: glass_uv.append(Vector2(1.0 - uv.x, uv.y))      # the camera looks back: left and right swapped
	_split_body()
	mesh.sprung.add_child(root)
	return ""

static func _mesh_of(n: Node) -> Mesh:
	if n is ImporterMeshInstance3D: return n.mesh.get_mesh() if n.mesh != null else null
	return (n as MeshInstance3D).mesh if n is MeshInstance3D else null

## A point of the GLB's frame in the camera's (x right, y up, -z forward).
func _to_view(p: Vector3) -> Vector3:
	var d := p - _eye_glb
	return Vector3(-d.x, d.y, -d.z)

## Material name -> [its extras, the grain's picture].
static func _grain(st: GLTFState) -> Dictionary:
	var pics := {}; var r := {}
	var imgs: Array = st.json.get("images", []); var tex := st.get_images()
	for i in mini(imgs.size(), tex.size()):
		var k := str((imgs[i] as Dictionary).get("name", ""))
		if k.begins_with("grain_") and tex[i] != null: pics[k.substr(6)] = CarGlb._with_mipmaps(tex[i], false)
	for m: Dictionary in st.json.get("materials", []):
		var ex: Dictionary = m.get("extras", {})
		if pics.has(ex.get("grain", "")): r[m.get("name", "")] = [ex, pics[ex["grain"]]]
	return r

static func _material(src: BaseMaterial3D, grain: Dictionary) -> ShaderMaterial:
	if _shader == null: _shader = Shader.new(); _shader.code = SHADER
	var m := ShaderMaterial.new(); m.shader = _shader
	if src == null: return m
	var gauge := src.resource_name.contains("__gauge")
	var c := src.albedo_color.srgb_to_linear()
	if src.albedo_texture == null: c += Color(LIFT, LIFT, LIFT)
	c.a = 1.0
	m.set_shader_parameter("albedo", c.linear_to_srgb())
	if src.albedo_texture != null: m.set_shader_parameter("albedo_tex", CarGlb._with_mipmaps(src.albedo_texture, false))
	if src.resource_name.ends_with("__mirror"): m.set_shader_parameter("albedo", Color.BLACK)      # the overlay draws the picture on it
	m.set_shader_parameter("rough", src.roughness)
	m.set_shader_parameter("spec", src.metallic_specular * SPECULAR)
	m.set_shader_parameter("metal", src.metallic * 0.85)
	m.set_shader_parameter("ao_floor", AO_FLOOR); m.set_shader_parameter("ambient_up", AMBIENT_UP); m.set_shader_parameter("sheen", SHEEN)
	if grain.has(src.resource_name):
		var g: Array = grain[src.resource_name]; var ex: Dictionary = g[0]
		m.set_shader_parameter("grain_tex", g[1])
		m.set_shader_parameter("grain", Vector3(1.0 / float(ex["tile"]), float(ex["bump"]) * GRAIN, float(ex["shade"])))
	m.set_shader_parameter("glow", FACE_GLOW if gauge else (NEEDLE_GLOW if src.resource_name.ends_with("__needle") else 0.0))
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
	var from := CarMesh.CAR_LAYER if on else LAYER
	for mi: MeshInstance3D in mesh.find_children("*", "MeshInstance3D", true, false):
		if mi.layers == from and not root.is_ancestor_of(mi): mi.layers = LAYER if on else CarMesh.CAR_LAYER
	if not on: body.transform = _body_rest; glass.clear(); _glass_key = []
	cockpit.view_3d = self if on else null
	return on

func _tick() -> void:
	_prev = _now
	_now = Vector3(car.steer, car.rpm, car.v_long)

## Per drawn frame, after the car mesh's update: the cabin around the camera `cam`, wheel and needles between the 30 Hz ticks.
func place(cam: Transform3D) -> void:
	if not on: return
	var b := cam.basis.orthonormalized() * Basis(Vector3.UP, PI)
	var cabin := Transform3D(b, cam.origin - b * _eye_glb)
	root.global_transform = cabin; body.global_transform = cabin
	_light()
	var v := _prev.lerp(_now, car.render_k())
	_wheel.basis = _wheel_rest * Basis(Vector3.BACK, deg_to_rad(clampf(v.x, -30.0, 30.0) * WHEEL_RATIO))
	# the values and limits of the 2D needles (Cockpit._tach, _speedo)
	var t: Dictionary = cockpit.info["tach"]
	var rpm := minf(v.y, float(car.p.get("redline", 6000.0)) + float(t["rpm_over_redline"]))
	_point("rpm", rpm / float(t["rpm_step"]))
	_point("speed", absf(v.z) * Cockpit.MPH_PER_MPS / 10.0)

## The scene's ambient light (SceneLight: track, tunnel darkness) for the cabin, mostly without its colour.
func _light() -> void:
	var env := mesh.get_world_3d().environment
	if env == null: return
	var c := env.ambient_light_color.srgb_to_linear()
	var y := c.get_luminance()
	var a := Vector3(y, y, y).lerp(Vector3(c.r, c.g, c.b), AMBIENT_HUE) * env.ambient_light_energy * AMBIENT \
			* pow(minf(env.ambient_light_energy * y / AMBIENT_DAY, 1.0), AMBIENT_DARK - 1.0)
	if a.is_equal_approx(_amb): return
	_amb = a
	for mi: MeshInstance3D in root.get_children(): mi.set_instance_shader_parameter("ambient", a)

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
		for p in _glass_pts:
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
