## The other cars in the paint and glass of the player's car (docs/GRAPHICS.md "Other cars in the reflections"). The player's
## "Reflect scenery" probe (CarMesh.probe) leaves out every real car; for each car that joined (join(): opponents, road traffic) and is
## near, it sees a stand-in instead: one cheap mesh on a render layer of its own (STAND_IN_LAYER), lit without any gloss.
##
## Place: a probe's picture is taken from one point, the middle of the player's car, but the paint that mirrors a car lies up to 2.3 m
## nearer to it. So a stand-in stands where its car is minus d, d = from the probe to the point of the player's body box nearest to
## that car: seen from the probe it has the direction and size it has from that point. The nearest point of a box moves without jumps.
##
## The other cars mirror a probe of their own (`others`), the same without the stand-ins, or they would mirror themselves. It exists only
## while a car is near its box, and never renders in the same frame as the player's (CarMesh._update_probe).
##
## The stand-in's mesh (_build), once per model at load: the own models (GLB) as one surface of about TRIS triangles with the materials'
## colours in the vertices; the original cars as they are, with their textures.
class_name CarReflections
extends Node

const STAND_IN_LAYER := 1 << 24    # above the cameras' 20 layers: seen by the player's probe only
const RANGE := 60.0                # m: farther cars are a few pixels in the probe's picture
const MAX_CARS := 6                # the nearest ones
const FADE_S := 0.25               # s a stand-in takes to come and go
const CLEAR := 0.25                # m a stand-in keeps from the probe (cars that touch)
const OTHERS_AT := Vector2(1.25, 1.5)     # × the probe box: the others' probe comes with a car within x, goes with none within y
const OTHERS_HZ := 15.0             # the others' probe: half the player's rate (CarMesh.PROBE_HZ), its picture is seen from farther away
const TRIS := 6000
const TEX := 256                   # px: the largest picture the vertex colours are read from
## The most a stand-in's lamps glow (the real ones: up to 5, which bloom). A mirrored lamp must not outshine the paint.
const LAMP_MAX := 0.8

class Car extends RefCounted:
	var node: Node3D               # where it is drawn (hidden: not mirrored)
	var mesh: CarMesh              # its model (traffic: the template all cars of a model share)
	var stand_in: MeshInstance3D
	var fade := 0.0

static var _cars: Array[Car] = []
static var _shapes := {}           # model -> its stand-in mesh

var others: ReflectionProbe        # the other cars' probe, null while none is near
var others_wait := 0.0             # s until its next render
var _player: CarMesh
var _due := false                  # the player's probe renders this frame
var _dt := 0.0                     # s since the stand-ins were last placed
var _sun := -1.0                   # the sun's share as on the materials

## Lets the car drawn at `node` with the model `mesh` be mirrored, until `node` is freed. Never the player's own car.
static func join(node: Node3D, mesh: CarMesh) -> void:
	var c := Car.new(); c.node = node; c.mesh = mesh
	_cars.append(c)
	prepare(mesh)

## Builds the stand-in of `mesh` now, not when such a car first comes near (join() does; for models loaded before their first car).
static func prepare(mesh: CarMesh) -> void:
	if CarMesh.scenery and CarMesh.materials_on: _shape(mesh)

static func _valid() -> Array[Car]:
	for c: Car in _cars.duplicate():
		if is_instance_valid(c.node) and is_instance_valid(c.mesh): continue
		if is_instance_valid(c.stand_in): c.stand_in.queue_free()
		_cars.erase(c)
	return _cars

func _init(player: CarMesh) -> void:
	_player = player; name = "reflections"
	process_priority = 100         # after main.gd has placed every car

func _exit_tree() -> void:
	for c in _cars:                # the stand-ins are this node's children (another player's car may have its own already)
		if _mine(c): c.fade = 0.0; c.stand_in = null

func _mine(c: Car) -> bool:
	return is_instance_valid(c.stand_in) and c.stand_in.get_parent() == self

## Per drawn frame (CarMesh._update_probe), with the player at `at`: whether the others' probe is needed.
func step(dt: float, at: Vector3) -> void:
	var near := INF
	for c in _valid():
		if not c.node.is_visible_in_tree(): continue
		var d := (c.node.global_position - at).abs() / (CarMesh.PROBE_SIZE * 0.5)
		near = minf(near, maxf(d.x, d.z))
	others_wait -= dt
	if others == null and near < OTHERS_AT.x:
		others = _player.make_probe("others_probe", CarMesh.MIRROR_OTHERS); others_wait = 0.0
		add_child(others); others.global_position = at
	elif others != null and near > OTHERS_AT.y:
		others.queue_free(); others = null

## The player's probe renders this frame: the stand-ins are placed once all cars are (_process).
func due() -> void:
	_due = true

func _process(dt: float) -> void:
	_dt += dt
	if not _due: return
	_due = false
	_place(_dt); _dt = 0.0

func _place(dt: float) -> void:
	if _player.probe == null or DisplayServer.get_name() == "headless": return
	var eye := _player.probe.global_position
	var me := _player.global_transform.orthonormalized(); var inv := me.affine_inverse()
	var box := _player.body_box
	var all: Array[Car] = _valid().duplicate()
	var dist := {}
	for c in all: dist[c] = c.node.global_position.distance_to(eye) if c.node.is_visible_in_tree() else INF
	all.sort_custom(func(a: Car, b: Car) -> bool: return dist[a] < dist[b])
	var sun := _player.sun_share if _player.shade_on() else 1.0
	for i in all.size():
		var c := all[i]
		var to := 1.0 if i < MAX_CARS and dist[c] < RANGE else 0.0
		c.fade = move_toward(c.fade, to, dt / FADE_S) if dist[c] < INF else 0.0
		if c.fade <= 0.0:
			if _mine(c): c.stand_in.visible = false
			continue
		if not _mine(c): c.stand_in = _new(c); add_child(c.stand_in)
		var xf := c.node.global_transform
		var body := c.mesh.body_box
		var mid := inv * (xf * body.get_center())
		var near := mid.clamp(box.position, box.end)
		var shift := eye - me * near
		# how far the probe is outside the shifted car
		var q := xf.affine_inverse() * (eye - shift)
		var gap := q.distance_to(q.clamp(body.position, body.end))
		if gap < CLEAR and mid != near: shift += (me.basis * (mid - near)).normalized() * (CLEAR - gap)
		c.stand_in.visible = true
		c.stand_in.global_transform = Transform3D(xf.basis, xf.origin + shift)
		c.stand_in.set_instance_shader_parameter("fade", c.fade)
		_set_lamps(c)
	if sun != _sun:
		_sun = sun
		for m: Mesh in _shapes.values():
			for i in m.get_surface_count(): (m.surface_get_material(i) as ShaderMaterial).set_shader_parameter("sun_k", sun)

func _new(c: Car) -> MeshInstance3D:
	var mi := MeshInstance3D.new(); mi.name = "stand_in"; mi.mesh = _shape(c.mesh)
	mi.layers = STAND_IN_LAYER; mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED; mi.ignore_occlusion_culling = true
	_sun = -1.0
	return mi

## The lamps as the real car shows them, at most LAMP_MAX: head, tail + brake, left / right indicators; third brake light.
static func _set_lamps(c: Car) -> void:
	var e := Vector4(c.mesh.glow.x, c.mesh.glow.y, 0.0, 0.0); var b := c.mesh.glow.y - c.mesh.tail_only
	if c.node.has_meta("rig"):
		var r: TrafficLights.Rig = c.node.get_meta("rig")
		e = r.e; b = r.b
	c.stand_in.set_instance_shader_parameter("lamp_e", e.clampf(0.0, LAMP_MAX))
	c.stand_in.set_instance_shader_parameter("lamp_b", clampf(b, 0.0, LAMP_MAX))

# --- the stand-ins' meshes ---

static func _shape(m: CarMesh) -> ArrayMesh:
	if DisplayServer.get_name() == "headless": return null         # (no textures to read)
	var key := m.car_name + "|" + CarGlb.directory()
	if not _shapes.has(key): _shapes[key] = _build(m)
	return _shapes[key]

static func _build(m: CarMesh) -> ArrayMesh:
	var out := ArrayMesh.new()
	var pos := PackedVector3Array(); var nor := PackedVector3Array(); var col := PackedColorArray(); var idx := PackedInt32Array()
	var uv := PackedVector2Array()             # the material's number (keeps _reduce from joining two), the lamp kind
	var pics := {}; var glb: ShaderMaterial = null; var first_id := 0
	for mi: MeshInstance3D in m.high.find_children("*", "MeshInstance3D", true, false):
		if not mi.visible or mi.mesh == null or mi.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY: continue
		var xf := CarGlb._to_root(mi, m.high)
		for i in mi.mesh.get_surface_count():
			var mat := mi.get_active_material(i); var sm := mat as ShaderMaterial
			var a := mi.mesh.surface_get_arrays(i)
			a[Mesh.ARRAY_VERTEX] = xf * (a[Mesh.ARRAY_VERTEX] as PackedVector3Array)
			var count := (a[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
			if a[Mesh.ARRAY_NORMAL] == null:                        # the original cars' wells
				var up := PackedVector3Array(); up.resize(count); up.fill(Vector3.UP); a[Mesh.ARRAY_NORMAL] = up
			else: a[Mesh.ARRAY_NORMAL] = Transform3D(xf.basis.orthonormalized(), Vector3.ZERO) * (a[Mesh.ARRAY_NORMAL] as PackedVector3Array)
			if sm != null and sm.get_shader_parameter("glb_wheel") == null:
				_add_textured(out, a, xf.origin, sm); continue
			if sm != null: glb = sm
			var o := pos.size()
			pos.append_array(a[Mesh.ARRAY_VERTEX]); nor.append_array(a[Mesh.ARRAY_NORMAL])
			_colours(sm, mat, a, first_id, pics, col, uv); first_id += TrafficGlb.MAX_MATS
			if a[Mesh.ARRAY_INDEX] == null: idx.append_array(PackedInt32Array(range(o, o + count)))
			else: for k: int in a[Mesh.ARRAY_INDEX]: idx.append(o + k)
	if not idx.is_empty():
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _reduce(pos, nor, col, uv, idx))
		out.surface_set_material(out.get_surface_count() - 1, _material(BAKED_GLSL, glb))
	return out

## An original car's surface as it is, with its texture. `at`: where the mesh's own frame lies (the arches' cut-outs are in it).
static func _add_textured(out: ArrayMesh, a: Array, at: Vector3, sm: ShaderMaterial) -> void:
	var b := []; b.resize(Mesh.ARRAY_MAX)
	for k in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_COLOR, Mesh.ARRAY_INDEX]: b[k] = a[k]
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, b)
	var code := TYRE_GLSL if sm.get_shader_parameter("tyre_still") != null else BODY_GLSL
	if code == BODY_GLSL:
		if sm.get_shader_parameter("lamp_n") == null:
			code = code.replace("//LAMPS", LAMP_NAMES_GLSL + _without(CarMesh.LAMP_GLSL, ["uniform float tail_glow", "uniform float tail_only", "uniform float head_glow"]))
		else: code = code.replace("//LAMPS", _without(CarMesh.LAMP_MAP_GLSL, ["instance uniform vec4 lamp_e", "instance uniform float lamp_b"]))
	var to := _material(code, sm); to.set_shader_parameter("mesh_at", at)
	out.surface_set_material(out.get_surface_count() - 1, to)

static func _without(code: String, lines: Array) -> String:
	return "\n".join(Array(code.split("\n")).filter(func(l: String) -> bool: return not lines.any(func(s: String) -> bool: return l.begins_with(s))))

## The shader with everything `from`, the real car's material, has a value for.
static func _material(code: String, from: ShaderMaterial) -> ShaderMaterial:
	var to := ShaderMaterial.new(); to.shader = CarMesh._shader(HEAD_GLSL + code + LIGHT_GLSL)
	if from == null: return to
	for u: Dictionary in to.shader.get_shader_uniform_list():
		var v: Variant = from.get_shader_parameter(u.name)
		if v != null: to.set_shader_parameter(u.name, v)
	return to

## The colours (sRGB) and `uv` of one surface's vertices: its material's colour × its picture.
static func _colours(sm: ShaderMaterial, mat: Material, a: Array, first_id: int, pics: Dictionary, col: PackedColorArray, uv: PackedVector2Array) -> void:
	var n := (a[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	var own := PackedColorArray(); own.resize(n)
	var to := PackedVector2Array(); to.resize(n)
	var fixed: Variant = null                        # one colour for all of it, linear
	if sm == null: fixed = (mat as BaseMaterial3D).albedo_color.srgb_to_linear() if mat is BaseMaterial3D else Color.BLACK
	elif sm.get_shader_parameter("tyre_side") != null: fixed = Color(CarGlb.TYRE.side_albedo, CarGlb.TYRE.side_albedo, CarGlb.TYRE.side_albedo)
	elif sm.get_shader_parameter("disc_col") != null: fixed = DISC
	var t: Variant = a[Mesh.ARRAY_TEX_UV]
	if fixed != null:
		own.fill((fixed as Color).linear_to_srgb()); to.fill(Vector2(first_id, 0))
	elif sm.get_shader_parameter("gm_cls") != null:      # traffic: many materials in one surface, the vertices know theirs
		var ids: PackedVector2Array = a[Mesh.ARRAY_TEX_UV2]
		var cols: PackedVector4Array = sm.get_shader_parameter("gm_col"); var pic: PackedInt32Array = sm.get_shader_parameter("gm_pic")
		var wheel: bool = sm.get_shader_parameter("glb_wheel")
		for i in n:
			var id := int(ids[i].x + 0.5)
			var c := Color(cols[id].x, cols[id].y, cols[id].z)
			if pic[id] >= 0: c *= _texel(sm.get_shader_parameter("gm_tex%d" % pic[id]), t[i], pics)
			own[i] = c.linear_to_srgb(); to[i] = Vector2(first_id + id, 0.0 if wheel else ids[i].y)
	else:
		var c: Color = (sm.get_shader_parameter("albedo_col") as Color).srgb_to_linear()
		var tex: Variant = sm.get_shader_parameter("albedo_tex"); var at: Vector4 = sm.get_shader_parameter("uv_xf")
		own.fill(c.linear_to_srgb()); to.fill(Vector2(first_id, int(sm.get_shader_parameter("glb_lamp"))))
		if tex != null and t != null:
			for i in n: own[i] = (c * _texel(tex, Vector2(t[i].x * at.x + at.z, t[i].y * at.y + at.w), pics)).linear_to_srgb()
	col.append_array(own); uv.append_array(to)

## The picture `tex` at `uv`, linear.
static func _texel(tex: Texture2D, uv: Vector2, pics: Dictionary) -> Color:
	if not pics.has(tex):
		var img := tex.get_image()
		if img != null and not img.is_empty():
			if img.is_compressed(): img.decompress()
			img.clear_mipmaps()
			if maxi(img.get_width(), img.get_height()) > TEX: img.resize(mini(img.get_width(), TEX), mini(img.get_height(), TEX), Image.INTERPOLATE_BILINEAR)
		pics[tex] = img
	var p: Image = pics[tex]
	if p == null or p.is_empty(): return Color.WHITE
	return p.get_pixel(int(fposmod(uv.x, 1.0) * p.get_width()) % p.get_width(), int(fposmod(uv.y, 1.0) * p.get_height()) % p.get_height()).srgb_to_linear()

## The surface's arrays with about TRIS triangles, only the vertices these use.
static func _reduce(pos: PackedVector3Array, nor: PackedVector3Array, col: PackedColorArray, uv: PackedVector2Array, idx: PackedInt32Array) -> Array:
	var a := []; a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = pos; a[Mesh.ARRAY_NORMAL] = nor; a[Mesh.ARRAY_COLOR] = col; a[Mesh.ARRAY_TEX_UV] = uv; a[Mesh.ARRAY_INDEX] = idx
	if idx.size() > TRIS * 3:
		var im := ImporterMesh.new(); im.add_surface(Mesh.PRIMITIVE_TRIANGLES, a)
		im.generate_lods(60.0, 25.0, [])
		a = im.get_surface_arrays(0)
		for l in im.get_surface_lod_count(0):
			a[Mesh.ARRAY_INDEX] = im.get_surface_lod_indices(0, l)
			if (a[Mesh.ARRAY_INDEX] as PackedInt32Array).size() <= TRIS * 3: break
	var b := []; b.resize(Mesh.ARRAY_MAX)
	pos = a[Mesh.ARRAY_VERTEX]; nor = a[Mesh.ARRAY_NORMAL]; col = a[Mesh.ARRAY_COLOR]; uv = a[Mesh.ARRAY_TEX_UV]
	var p := PackedVector3Array(); var n := PackedVector3Array(); var c := PackedColorArray(); var u := PackedVector2Array(); var ix := PackedInt32Array()
	var seen := {}
	for k: int in a[Mesh.ARRAY_INDEX]:
		if not seen.has(k): seen[k] = p.size(); p.append(pos[k]); n.append(nor[k]); c.append(col[k]); u.append(uv[k])
		ix.append(seen[k])
	b[Mesh.ARRAY_VERTEX] = p; b[Mesh.ARRAY_NORMAL] = n; b[Mesh.ARRAY_COLOR] = c; b[Mesh.ARRAY_TEX_UV] = u; b[Mesh.ARRAY_INDEX] = ix
	return b

# --- the stand-ins' shaders ---

const DISC := Color(0.25, 0.25, 0.25)       # a brake disc, linear
## Diffuse only: no gloss, no reflection. Two-sided (the reduced mesh has gaps); the normal is turned towards the eye by hand, a probe's
## pass turns that of two-sided surfaces the wrong way (GRAPHICS.md "Track surfaces in the probe"). `fade`: a fine screen pattern.
const HEAD_GLSL := """
shader_type spatial;
render_mode cull_disabled, specular_disabled;
instance uniform vec4 lamp_e = vec4(0.0);     // head, tail + brake, left / right indicators
instance uniform float lamp_b = 0.0;          // third brake light
instance uniform float fade = 1.0;
uniform float sun_k = 1.0;                    // the sun's share where the player is (CarShade)
uniform vec3 mesh_at = vec3(0.0);
varying vec3 world_n;
varying vec3 mpos;
void vertex() {
	world_n = MODEL_NORMAL_MATRIX * NORMAL;
	mpos = VERTEX - mesh_at;
}
"""
const LIGHT_GLSL := """
	vec3 n = normalize((VIEW_MATRIX * vec4(world_n, 0.0)).xyz);
	NORMAL = dot(n, VIEW) < 0.0 ? -n : n;
	ROUGHNESS = 1.0; SPECULAR = 0.0; METALLIC = 0.0;
	if (fade < 1.0 && fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715)))) >= fade) discard;
}
void light() {
	DIFFUSE_LIGHT += LIGHT_COLOR * (max(dot(NORMAL, LIGHT), 0.0) / PI * ATTENUATION * (LIGHT_IS_DIRECTIONAL ? sun_k : 1.0));
}
"""
## The own models: colours in the vertices, UV.y the lamp kind (CarGlb.Lamp, TrafficGlb.IND).
const BAKED_GLSL := """
uniform vec3 tail_rgb = vec3(0.96, 0.007, 0.007);
uniform vec3 head_rgb = vec3(1.0, 0.9, 0.7);
uniform vec3 ind_rgb = vec3(1.0, 0.25, 0.0);
void fragment() {
	vec3 c = COLOR.rgb;
	ALBEDO = mix(pow((c + 0.055) / 1.055, vec3(2.4)), c / 12.92, lessThan(c, vec3(0.04045)));
	int k = int(UV.y + 0.5);
	EMISSION = k == 1 ? tail_rgb * lamp_e.y : (k == 2 ? tail_rgb * lamp_b : (k == 3 ? head_rgb * lamp_e.x
			: (k == 4 ? ind_rgb * (mpos.x > 0.0 ? lamp_e.z : lamp_e.w) : vec3(0.0))));
"""
const LAMP_NAMES_GLSL := """
#define tail_glow lamp_e.y
#define tail_only (lamp_e.y - lamp_b)
#define head_glow lamp_e.x
"""
## The original cars' body: CarMesh.BODY_SHADER's picture, arch cut-outs and lamps.
const BODY_GLSL := """
const int N = 24;              // CarMesh.ARCH_SAMPLES
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_disable;
uniform int wells = 0;
uniform vec4 well_a[4];
uniform float well_top[96];
uniform sampler2D mat_tex : filter_nearest, repeat_disable;
//LAMPS
void fragment() {
	vec4 c = texture(albedo_tex, UV);
	for (int i = 0; i < wells; i++) {
		vec4 a = well_a[i];
		float dz = mpos.z - a.z;
		if (mpos.x * a.x > a.y && abs(dz) < a.w) {
			float t = (dz / a.w * 0.5 + 0.5) * float(N - 1);
			int k = clamp(int(t), 0, N - 2);
			if (mpos.y < mix(well_top[i * N + k], well_top[i * N + k + 1], t - float(k))) discard;
		}
	}
	if (c.a < 0.5) discard;
	ALBEDO = c.rgb;
	if (lamps_on()) EMISSION = lamp_glow(c.rgb, int(texture(mat_tex, UV).r * 255.0 + 0.5), mpos, UV);
"""
const TYRE_GLSL := """
uniform sampler2D tyre_still : source_color, filter_linear_mipmap;
uniform vec3 rubber = vec3(0.08);
void fragment() {
	vec4 c = texture(tyre_still, UV);
	ALBEDO = COLOR.r > 0.75 ? rubber : mix(rubber, c.rgb, step(0.5, c.a)) * (COLOR.r > 0.25 ? 0.45 : 1.0);
"""
