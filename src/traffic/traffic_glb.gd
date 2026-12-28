## The road traffic's cars drawn from own glTF models (docs/TRAFFIC.md "Own models"; the race cars': car_glb.gd, which finds
## the files and calls apply()): <CAR>.glb or <CAR>/<CAR>.glb in the subfolder DIR of the car models' directory.
##
## Many cars share one model, so it is not hung in part by part as a race car's: all materials of the body become one
## surface, the four wheels two (rims, tyres), in the same nodes as the original's ("body_mesh", "wheels_mesh"), so
## pool, lamps (traffic_lights.gd) and rolling (traffic_wheels.gd) treat both kinds alike. A vertex carries the number
## of its material (UV2.x); what differs between materials are uniform arrays and up to MAX_TEX pictures in CarGlb's
## shader (_shader_code). Pictures with the same content are one texture for all models. Every mesh gets its levels of detail
## at load (_surface): Godot draws the coarser ones farther away, in the shadow maps too.
##
## Lamps: the materials' names as in the race cars (tail, brake3, head), and the indicators: every marker_amber lens within
## LAMP_END m of the car's front or rear end, and marker_red at the front (the deep orange texels of the same lens).
## Left or right is the side they sit on. Other markers, reversing lights and roof lights stay dark.
## Collision box, mass, driving: the original's, untouched. The models are as long as the original's box and lie with
## their middle on the car's origin, as the collision box does (the original pictures sit up to 0.4 m off it).
class_name TrafficGlb
extends RefCounted

const DIR := "traffic"
const POLICE := ["COPMUST"]        # not in Traffic.MODELS (no police yet), but its model can be drawn
const MAX_MATS := 20               # materials of a mesh / pictures of a body: array sizes in GLSL
const MAX_TEX := 6
const IND := 4                     # the lamp kind after CarGlb.Lamp: an indicator
const LAMP_END := 0.6
const LAMP_PX := 1.2               # a lit lamp is drawn at least this many pixels wide and high (it neither flickers nor fades far away)
## m: the error each level of detail stands for; Godot takes the level once that is smaller than a pixel. (Its own numbers
## count the bent normals in: from 1 m on the coarser levels would never be drawn.)
const LOD_ERR := [0.03, 0.08, 0.2]

static var _pics := {}             # hash of a picture -> its texture with mipmaps, for all models

static func is_traffic(car: String) -> bool:
	return Traffic.MODELS.has(car) or POLICE.has(car)

## The models are given up (another directory, "New car models" off).
static func clear() -> void:
	_pics.clear(); TrafficWheels.own.clear()

## Triangles of one surface.
class Part extends RefCounted:
	var pos := PackedVector3Array()
	var nor := PackedVector3Array()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()          # x the material, y the lamp kind (body) / the wheel (wheels)
	var cus := PackedFloat32Array()          # CUSTOM0: a lamp's centre and w = 1 (body) / the wheel's centre and w = 1 front (wheels)
	var idx := PackedInt32Array()
	var lamps := PackedInt32Array()          # the lamps' triangles: the same in every level of detail

	## Surface arrays `a` placed by `xf`; returns the first vertex.
	func add(a: Array, xf: Transform3D, id: Vector2, c: Vector4) -> int:
		var o := pos.size()
		var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		pos.append_array(xf * v)
		nor.append_array(Transform3D(xf.basis.orthonormalized(), Vector3.ZERO) * (a[Mesh.ARRAY_NORMAL] as PackedVector3Array))
		if a[Mesh.ARRAY_TEX_UV] != null: uv.append_array(a[Mesh.ARRAY_TEX_UV])
		uv.resize(pos.size())
		var u := PackedVector2Array(); u.resize(v.size()); u.fill(id); uv2.append_array(u)
		for i in v.size(): cus.append_array([c.x, c.y, c.z, c.w])
		return o

## The materials of a mesh as uniform arrays.
class Mats extends RefCounted:
	var ids := {}                            # material -> its number
	var vals: Array[Dictionary] = []
	var tex: Array[Texture2D] = []
	var pic := PackedInt32Array()            # per material: its picture (-1: none)
	var two_sided := false

	func id(src: BaseMaterial3D, wheel: bool) -> int:
		if ids.has(src): return ids[src]
		ids[src] = vals.size()
		vals.append(CarGlb._values(src, wheel))
		two_sided = two_sided or src.cull_mode == BaseMaterial3D.CULL_DISABLED
		var k := -1
		if src.albedo_texture != null:
			var t := TrafficGlb._shared(src.albedo_texture)
			k = tex.find(t)
			if k < 0: k = tex.size(); tex.append(t)
		pic.append(k)
		return ids[src]

## Draws `m` with the model of `path`. Returns "" or why not; then `m` is unchanged.
static func apply(m: CarMesh, path: String) -> String:
	var st := GLTFState.new(); var doc := GLTFDocument.new()
	var err := doc.append_from_file(path, st)
	if err != OK: return error_string(err)
	var scene := doc.generate_scene(st)
	if scene == null: return "no scene in it"
	var why := _fit(m, scene)
	scene.free()
	return why

static func _fit(m: CarMesh, scene: Node) -> String:
	var hub: Array[Vector3] = []
	for k: String in CarGlb.WHEELS:
		var n := scene.find_child("wheel_" + k, true, false) as Node3D
		if n == null: return "no node wheel_" + k
		hub.append(CarGlb._to_root(n, scene).origin)
	var body := []; var wheels := [[], [], [], []]          # [surface arrays, material, transform]
	for nd: Node in [scene] + scene.find_children("*", "Node3D", true, false):
		var mesh: Mesh = null
		if nd is ImporterMeshInstance3D and nd.mesh != null: mesh = nd.mesh.get_mesh()
		elif nd is MeshInstance3D: mesh = nd.mesh
		if mesh == null: continue
		var to := body
		var p := nd
		while p != null:
			for w in 4: if p.name == "wheel_" + CarGlb.WHEELS[w]: to = wheels[w]
			p = p.get_parent()
		for i in mesh.get_surface_count():
			var src := mesh.surface_get_material(i) as BaseMaterial3D
			if CarMesh.MAT_CLASSES.find(CarGlb._class_of(src)) < 0: return "material without a class: %s" % (src.resource_name if src != null else "none")
			var a := mesh.surface_get_arrays(i)
			if a[Mesh.ARRAY_INDEX] == null: a[Mesh.ARRAY_INDEX] = PackedInt32Array(range((a[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()))
			to.append([a, src, CarGlb._to_root(nd as Node3D, scene)])
	if body.is_empty() or wheels.any(func(w: Array) -> bool: return w.is_empty()): return "no mesh in the body or a wheel"

	# the body: one surface
	var box := AABB(); var first := true
	for q: Array in body:
		for v: Vector3 in q[2] * (q[0][Mesh.ARRAY_VERTEX] as PackedVector3Array):
			if first: box = AABB(v, Vector3.ZERO); first = false
			box = box.expand(v)
	# along the car: its middle on the origin
	var shift := Vector3(0, 0, -box.get_center().z)
	box.position += shift
	for w in 4: hub[w] += shift
	for q: Array in body + wheels[0] + wheels[1] + wheels[2] + wheels[3]: q[2] = Transform3D(Basis(), shift) * (q[2] as Transform3D)
	var bp := Part.new(); var bm := Mats.new(); var lamps := {}
	for q: Array in body: _add_body(bp, bm, q, box, lamps)
	if bm.vals.size() > MAX_MATS or bm.tex.size() > MAX_TEX: return "more than %d materials or %d pictures" % [MAX_MATS, MAX_TEX]
	# the wheels: rims and tyres, standing on the road (SINK in it, as the original's)
	var rim := Part.new(); var tyre := Part.new(); var rm := Mats.new(); var tm := Mats.new()
	var dims := PackedVector4Array(); var hubs := PackedVector3Array(); var own := PackedFloat32Array([0, 0, 0, 0])
	var steer := {}
	for w in 4:
		var parts: Array = wheels[w].map(func(q: Array) -> Array: return [_mesh_of(q), q[2]])
		var tb := CarGlb._tyre_box(parts, hub[w])
		var c := Vector3(hub[w].x, -tb.position.y - TrafficWheels.SINK * m.unit, hub[w].z)
		var front := w < 2
		for q: Array in wheels[w]:
			var is_tyre := CarGlb._is_tyre(q[1])
			var to := tyre if is_tyre else rim
			var o := to.add(q[0], Transform3D(Basis(), c - hub[w]) * (q[2] as Transform3D), Vector2((tm if is_tyre else rm).id(q[1], true), w),
					Vector4(c.x, c.y, c.z, 1.0 if front else 0.0))
			for i: int in q[0][Mesh.ARRAY_INDEX]: to.idx.append(o + i)
		hubs.append(c); dims.append(CarGlb._tyre_dim(parts, hub[w], signf(c.x)))
		own[0 if front else 2] = c.z; own[1 if front else 3] = tb.size.y * 0.5
		steer[CarGlb.WHEELS[w]] = {"front": front, "angle": 0.0, "centre": c + Vector3(signf(c.x) * tb.size.x * 0.5, 0, 0),
				"radius": tb.size.y * 0.5, "width": tb.size.x}
	if rm.vals.size() > MAX_MATS or rm.tex.size() > 1: return "more than one picture on the wheels"

	# from here on nothing fails: the original's meshes go
	for mi: MeshInstance3D in m.high.find_children("*", "MeshInstance3D", true, false): mi.get_parent().remove_child(mi); mi.free()
	m.look.clear(); m.tail.clear(); m.mat_keys.clear()
	var b := ArrayMesh.new()
	_surface(b, bp, _material(m, bm, false, false))
	_node(m, "body_mesh", b)
	var wh := ArrayMesh.new()
	if not rim.idx.is_empty(): _surface(wh, rim, _material(m, rm, true, false))
	if not tyre.idx.is_empty():
		var sm := _material(m, tm, true, true)
		sm.set_shader_parameter("gm_hub", hubs); sm.set_shader_parameter("gm_dim", dims)
		_surface(wh, tyre, sm)
	_node(m, "wheels_mesh", wh)
	m.body_box = box
	m.wheels = steer
	m.traffic_lamps = _lamp_places(lamps)
	TrafficWheels.own[m.car_name] = own
	m.apply_look()
	return ""

static func _mesh_of(q: Array) -> ArrayMesh:
	var am := ArrayMesh.new(); am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, q[0]); am.surface_set_material(0, q[1])
	return am

static func _node(m: CarMesh, nm: String, mesh: ArrayMesh) -> void:
	var mi := MeshInstance3D.new(); mi.name = nm; mi.mesh = mesh; mi.layers = CarMesh.CAR_LAYER
	m.high.add_child(mi)

## The lamp kind of a body material's faces at the car's front / rear end (0: none).
static func _lamp_kind(src: Material, front: bool) -> int:
	var l := int(CarGlb._lamp_of(src))
	if l != CarGlb.Lamp.NONE or CarGlb._class_of(src) != "light": return l
	var nm := src.resource_name.get_slice("__", 1).to_lower()
	return IND if nm.begins_with("marker_amber") or (front and nm.begins_with("marker_red")) else 0

## One material's faces `q` of the body into `to`; its lamps per side into `lamps`: [kind, front, left] -> Array of
## {area, centre, half} (area = what looks along the car).
static func _add_body(to: Part, mats: Mats, q: Array, box: AABB, lamps: Dictionary) -> void:
	var src: BaseMaterial3D = q[1]
	var id := mats.id(src, false)
	var o := to.add(q[0], q[2], Vector2(id, 0), Vector4.ZERO)
	var ix: PackedInt32Array = q[0][Mesh.ARRAY_INDEX]
	if CarGlb._class_of(src) != "light":
		for i in ix: to.idx.append(o + i)
		return
	var here := {}; var smp: Array[Vector2] = []
	for t in range(0, ix.size() - 2, 3):
		var v := [o + ix[t], o + ix[t + 1], o + ix[t + 2]]
		var a := to.pos[v[0]]; var b := to.pos[v[1]]; var c := to.pos[v[2]]
		var mid := (a + b + c) / 3.0
		var front := mid.z > box.get_center().z
		var kind := _lamp_kind(src, front)
		if kind == IND and minf(box.end.z - mid.z, mid.z - box.position.z) > LAMP_END: kind = 0
		if kind == 0: to.idx.append_array(v); continue
		to.lamps.append_array(v)
		var key := [kind, front, mid.x > 0.0]
		var n := (b - a).cross(c - a) * 0.5
		var l: Dictionary = here.get_or_add(key, {"w": 0.0, "sum": Vector3.ZERO, "area": 0.0, "lo": a, "hi": a, "v": {}})
		l.w += n.length(); l.sum += mid * n.length(); l.area += absf(n.z)
		for k: int in v: l.v[k] = true; l.lo = (l.lo as Vector3).min(to.pos[k]); l.hi = (l.hi as Vector3).max(to.pos[k])
		smp.append((to.uv[v[0]] + to.uv[v[1]] + to.uv[v[2]]) / 3.0)
		for k: int in v: smp.append(to.uv[k].lerp(smp[-1], 0.3))
	for key: Array in here:
		var l: Dictionary = here[key]
		if l.w <= 0.0: continue
		var at: Vector3 = l.sum / l.w
		for k: int in l.v:
			to.uv2[k].y = key[0]
			to.cus[k * 4] = at.x; to.cus[k * 4 + 1] = at.y; to.cus[k * 4 + 2] = at.z; to.cus[k * 4 + 3] = maxf((l.hi.y - l.lo.y) * 0.5, 0.005)
		(lamps.get_or_add(key, []) as Array).append({"area": l.area, "at": at, "half": (l.hi.x - l.lo.x) * 0.5})
	if not smp.is_empty(): mats.vals[id]["lamp_shade"] = Vector3(CarGlb.LAMP_FLOOR, CarGlb.LAMP_CONTRAST, _peak(src.albedo_texture, smp))

## CarGlb._peak of the texels the lamp uses (these models' lamps share one picture with white reflectors).
static func _peak(t: Texture2D, uv: Array[Vector2]) -> float:
	var img := t.get_image() if t != null else null
	if img == null or img.is_empty(): return 1.0
	var v := PackedFloat32Array()
	for p in uv:
		var c := img.get_pixel(int(fposmod(p.x, 1.0) * img.get_width()) % img.get_width(), int(fposmod(p.y, 1.0) * img.get_height()) % img.get_height()).srgb_to_linear()
		v.append(maxf(c.r, maxf(c.g, c.b)))
	v.sort()
	return maxf(v[int((v.size() - 1) * CarGlb.LAMP_PEAK)], 0.001)

## The lamps' places for beams and glare (TrafficLights.make_rig), in the form of data/lights/cars.json "traffic": per kind and
## side the lens that looks along the car most. A model without front indicators shows them at the headlamps' outer edges.
static func _lamp_places(lamps: Dictionary) -> Dictionary:
	var out := {}
	for k: Array in [["head", CarGlb.Lamp.HEAD, true], ["tail", CarGlb.Lamp.TAIL, false], ["ind_f", IND, true], ["ind_r", IND, false]]:
		var e := {}
		for left: bool in [true, false]:
			var best := {}
			for l: Dictionary in lamps.get([k[1], k[2], left], []): if best.is_empty() or l.area > best.area: best = l
			if best.is_empty() and k[1] == IND:
				for l: Dictionary in lamps.get([CarGlb.Lamp.HEAD if k[2] else CarGlb.Lamp.TAIL, k[2], left], []):
					if best.is_empty() or l.area > best.area: best = {"area": l.area, "at": l.at + Vector3((1.0 if left else -1.0) * float(l.half), 0, 0)}
			if best.is_empty(): return {}
			e["l" if left else "r"] = [best.at.x, best.at.y, best.at.z]
		out[k[0]] = e
	return out

## `p` as a surface of `mesh` with its levels of detail. The lamps are left out of the simplification: they stay whole.
static func _surface(mesh: ArrayMesh, p: Part, mat: Material) -> void:
	var a := []; a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = p.pos; a[Mesh.ARRAY_NORMAL] = p.nor; a[Mesh.ARRAY_TEX_UV] = p.uv; a[Mesh.ARRAY_TEX_UV2] = p.uv2
	a[Mesh.ARRAY_INDEX] = p.idx
	var im := ImporterMesh.new(); im.add_surface(Mesh.PRIMITIVE_TRIANGLES, a)
	im.generate_lods(60.0, 25.0, [])
	var lods := {}
	if (im.get_surface_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() == p.pos.size():
		for l in mini(im.get_surface_lod_count(0), LOD_ERR.size()):
			lods[LOD_ERR[l]] = im.get_surface_lod_indices(0, l) + p.lamps
	a[Mesh.ARRAY_CUSTOM0] = p.cus; a[Mesh.ARRAY_INDEX] = p.idx + p.lamps
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a, [], lods, Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
	mesh.surface_set_material(mesh.get_surface_count() - 1, mat)

## The picture `t` with mipmaps, one texture per content.
static func _shared(t: Texture2D) -> Texture2D:
	var img := t.get_image()
	if img == null or img.is_empty(): return t
	var h := hash(img.get_data())
	if not _pics.has(h):
		if not img.has_mipmaps() and not img.is_compressed(): img.generate_mipmaps()
		_pics[h] = ImageTexture.create_from_image(img)
	return _pics[h]

static func _material(m: CarMesh, mats: Mats, wheel: bool, tyre: bool) -> ShaderMaterial:
	var sm := ShaderMaterial.new()
	sm.shader = CarMesh._shader(_shader_code(mats.two_sided, wheel, tyre))
	CarGlb._set_look(sm)
	if tyre: CarGlb._set_tyre(sm)
	sm.set_shader_parameter("glb_wheel", wheel)
	sm.set_shader_parameter("gm_lamp_px", LAMP_PX)
	var ic := TrafficLights.IND_COLOR.srgb_to_linear()
	sm.set_shader_parameter("ind_rgb", Vector3(ic.r, ic.g, ic.b))
	var cls := PackedInt32Array(); var flake := PackedFloat32Array(); var shade := PackedVector3Array()
	var plate := PackedVector4Array(); var surf := PackedVector4Array(); var col := PackedVector4Array()
	for v: Dictionary in mats.vals:
		var c: Color = (v.albedo_col as Color).srgb_to_linear()
		cls.append(v.glb_cls); flake.append(v.flake_on); plate.append(v.glb_plate); surf.append(v.glb_surf)
		col.append(Vector4(c.r, c.g, c.b, 1.0)); shade.append(v.get("lamp_shade", Vector3(CarGlb.LAMP_FLOOR, CarGlb.LAMP_CONTRAST, 1.0)))
	var pic := mats.pic.duplicate()
	for a: Variant in [cls, flake, shade, plate, surf, col, pic]: a.resize(MAX_MATS)
	for k: Array in [["gm_cls", cls], ["gm_flake", flake], ["gm_shade", shade], ["gm_plate", plate], ["gm_surf", surf], ["gm_col", col], ["gm_pic", pic]]:
		sm.set_shader_parameter(k[0], k[1])
	for i in mats.tex.size(): sm.set_shader_parameter("gm_tex%d" % i, mats.tex[i])
	m.look.append([sm, sm.shader, sm.shader])         # "Car materials" off: there is no unlit version, as the race cars' (CarGlb)
	return sm

# --- the shader ---

## CarGlb's shader for a mesh of many materials: the uniforms of one material become entries of arrays (MATS_GLSL), the lamps
## take their levels per car (as CarMesh.LAMP_MAP_GLSL), the wheels turn in the vertex shader (TrafficWheels.ROLL_GLSL). Nothing is cut
## out, so no fragment is discarded and the depth and shadow passes run without a fragment shader.
static func _shader_code(two_sided: bool, wheel: bool, tyre: bool) -> String:
	var s := CarGlb._shader_code(two_sided, false, tyre, false)
	for u: String in ["uniform sampler2D albedo_tex", "uniform vec4 albedo_col", "uniform int glb_cls", "uniform int glb_lamp", "uniform vec4 glb_surf",
			"uniform vec4 glb_plate", "uniform vec3 lamp_shade", "uniform float flake_on"]: s = _cut(s, u, "\n")
	s = _cut(s, "	for (int i = 0; i < wells; i++) {", "\n	}\n")
	var swaps := [
		[CarMesh.LAMP_GLSL, LAMP_GLSL + MATS_GLSL + (TrafficWheels.ROLL_GLSL if wheel else "")],
		["	if (c.a < 0.5) discard;\n", ""],
		["texture(albedo_tex, guv)", "vec4(gm_picture(guv, dFdx(guv), dFdy(guv)), 1.0)"],
		["vec3 g = glb_lamp == 1 ? tail_rgb * tail_glow : (glb_lamp == 2 ? tail_rgb * max(tail_glow - tail_only, 0.0)\n			: head_rgb * head_glow);", GLOW_GLSL],
		["return g * max(pow(k, lamp_shade.y), lamp_shade.x);", "return g * mix(max(pow(k, lamp_shade.y), lamp_shade.x), 1.0, gm_far);"],
	]
	if not wheel: swaps.append(["	mpos = VERTEX;\n", "	mpos = VERTEX;\n" + LAMP_VERTEX_GLSL])
	elif not tyre: swaps.append(["	mpos = VERTEX;\n", "	mpos = VERTEX;\n" + ROLL_VERTEX_GLSL])
	else:
		for u: String in ["instance uniform vec3 tyre_hub", "instance uniform vec4 tyre_dim", "instance uniform float tyre_blur"]: s = _cut(s, u, "\n")
		swaps.append(["	tyre_n = NORMAL;\n", "	tyre_n = NORMAL;\n	gm_wheel = int(UV2.y + 0.5);\n" + ROLL_VERTEX_GLSL])
		swaps.append(["varying vec3 tyre_n;", TYRE_GLSL])
		# the slopes are in the standing wheel's space
		swaps.append(["	NORMAL = normalize(NORMAL - tyre_k.x", "	vec3 t_o = vec3(0.0);\n	roll_wheel(t_o, t_grad, vec4(0.0, 0.0, 0.0, gm_wheel < 2 ? 1.0 : 0.0));\n	NORMAL = normalize(NORMAL - tyre_k.x"])
	for r: Array in swaps:
		if s.count(r[0]) != 1: push_error("TrafficGlb: CarGlb's shader changed, not found once: %s" % r[0])
		s = s.replace(r[0], r[1])
	return s

## `s` without the text from `from` up to and with the next `to`.
static func _cut(s: String, from: String, to: String) -> String:
	var i := s.find(from); var j := s.find(to, i)
	if i < 0 or j < 0 or s.count(from) != 1: push_error("TrafficGlb: CarGlb's shader changed, not found once: %s" % from); return s
	return s.substr(0, i) + s.substr(j + to.length())

const LAMP_GLSL := """
uniform vec3 tail_rgb = vec3(0.96, 0.007, 0.007);
uniform vec3 head_rgb = vec3(1.0, 0.9, 0.7);
uniform vec3 ind_rgb = vec3(1.0, 0.25, 0.0);
instance uniform vec4 lamp_e = vec4(0.0);     // as in CarMesh.LAMP_MAP_GLSL: head, tail + brake, left / right indicators
instance uniform float lamp_b = 0.0;          // third brake light
varying flat int glb_lamp;                    // CarGlb.Lamp, 4 = TrafficGlb.IND
uniform float gm_lamp_px = 1.0;                // LAMP_PX
varying flat float gm_far;                    // 0 ... 1: the lamp is smaller than a pixel and drawn larger; its picture is gone
bool lamps_on() { return lamp_e.x + lamp_e.y + lamp_e.z + lamp_e.w + lamp_b > 0.0; }
"""
const GLOW_GLSL := """vec3 g = glb_lamp == 1 ? tail_rgb * lamp_e.y : (glb_lamp == 2 ? tail_rgb * lamp_b : (glb_lamp == 3 ? head_rgb * lamp_e.x
			: ind_rgb * (mpos.x > 0.0 ? lamp_e.z : lamp_e.w)));"""
## A mesh's materials; the names CarGlb's shader uses read the entry of the vertex's material.
const MATS_GLSL := """
varying flat int gm_id;
uniform int gm_cls[20];                       // MAX_MATS; the entries: CarGlb._values
uniform float gm_flake[20];
uniform vec3 gm_shade[20];
uniform vec4 gm_plate[20];
uniform vec4 gm_surf[20];
uniform vec4 gm_col[20];                      // linear
uniform int gm_pic[20];                       // -1: no picture
uniform sampler2D gm_tex0 : source_color, filter_linear_mipmap_anisotropic, repeat_enable;     // MAX_TEX
uniform sampler2D gm_tex1 : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D gm_tex2 : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D gm_tex3 : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D gm_tex4 : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D gm_tex5 : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
#define glb_cls gm_cls[gm_id]
#define flake_on gm_flake[gm_id]
#define lamp_shade gm_shade[gm_id]
#define glb_plate gm_plate[gm_id]
#define glb_surf gm_surf[gm_id]
#define albedo_col gm_col[gm_id]
vec3 gm_picture(vec2 uv, vec2 dx, vec2 dy) {
	int p = gm_pic[gm_id];
	if (p == 0) return textureGrad(gm_tex0, uv, dx, dy).rgb;
	if (p == 1) return textureGrad(gm_tex1, uv, dx, dy).rgb;
	if (p == 2) return textureGrad(gm_tex2, uv, dx, dy).rgb;
	if (p == 3) return textureGrad(gm_tex3, uv, dx, dy).rgb;
	if (p == 4) return textureGrad(gm_tex4, uv, dx, dy).rgb;
	if (p == 5) return textureGrad(gm_tex5, uv, dx, dy).rgb;
	return vec3(1.0);
}
"""
## A lens lies one pixel in front of the body (whose coarser levels may cover it), a lit one is at least LAMP_PX pixels high and wide.
const LAMP_VERTEX_GLSL := """	gm_id = int(UV2.x + 0.5);
	glb_lamp = int(UV2.y + 0.5);
	gm_far = 0.0;
	if (glb_lamp > 0 && PROJECTION_MATRIX[3][3] == 0.0) {
		vec3 lc = CUSTOM0.xyz;
		float px = max(-(MODELVIEW_MATRIX * vec4(lc, 1.0)).z, 0.0) * 2.0 / (abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y);
		VERTEX.z += sign(lc.z) * px;
		float on = glb_lamp == 1 ? lamp_e.y : (glb_lamp == 2 ? lamp_b : (glb_lamp == 3 ? lamp_e.x : (lc.x > 0.0 ? lamp_e.z : lamp_e.w)));
		float grow = max(px * gm_lamp_px / (2.0 * CUSTOM0.w), 1.0);
		if (on > 0.0 && grow > 1.0) {
			VERTEX.y = lc.y + (VERTEX.y - lc.y) * grow;
			VERTEX.x = lc.x + (VERTEX.x - lc.x) * max(grow * 0.5, 1.0);
			gm_far = min(grow - 1.0, 1.0);
		}
	}
"""
const ROLL_VERTEX_GLSL := """	gm_id = int(UV2.x + 0.5);
	glb_lamp = 0;
	gm_far = 0.0;
	blur = wheel_st.w;
	roll_wheel(VERTEX, NORMAL, CUSTOM0);
"""
const TYRE_GLSL := """varying vec3 tyre_n;
varying flat int gm_wheel;
uniform vec3 gm_hub[4];
uniform vec4 gm_dim[4];                       // CarGlb._tyre_dim
#define tyre_hub gm_hub[gm_wheel]
#define tyre_dim gm_dim[gm_wheel]
#define tyre_blur wheel_st.w"""
