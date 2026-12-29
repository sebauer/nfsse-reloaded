## Cars drawn from own glTF models instead of the game's (docs/GRAPHICS.md "Own car models (GLB)"): every car (the player
## and the opponents) with a <CAR>.glb or <CAR>/<CAR>.glb (CAR = the model folder's name: CZR1, DVIPER, ...) in
## GamePaths.CAR_GLBS (the road traffic's in its subfolder TrafficGlb.DIR, traffic_glb.gd: other parts of the game's model, one
## mesh for many cars); the others, and all without that folder, are the game's models. `--carglb=<absolute directory>` =
## that directory instead, `--carglb=off` or the panel's "New car models" off = the game's models. Godot running a script
## (-s: the checks in verify/) leaves the folder alone, so they measure the game's models whatever is installed.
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
## Paint takes only SOLID there (cls_paint__body__solid).
class_name CarGlb
extends RefCounted

const OPTION := "--carglb"
const PREFIX := "cls_"
const WHEELS := ["fl", "fr", "rl", "rr"]
## Optional nodes caliper_fl ... (origin = the wheel's centre): what steers and springs with the wheel but does not roll.
const CALIPER := "caliper_"
## Lamps: cls_light__<name> by the start of <name>; every other lamp (marker, turn signals, ...) never glows.
## The car fill light (CarMesh.CAR_FILL) on these models' bodies: it is strongest on down-facing faces because the original
## cars' textures are painted darker there; a model without painted shade looked lit from below. x = its strength, y = what is
## left of it on faces that point down, z ... w = the normal's world y over which it falls to that.
## The strength was 0.8 until 2026-12-28: with it the side turned from the sun was as bright as the sunlit deck, and a silver car
## seen from behind was one grey block.
const FILL := Vector4(0.25, 0.35, 0.15, -0.5)
## The surroundings the metallic base coat sees (CarMesh.metal_env) are nearly even all round, the original cars' textures bring
## their own shading. On these models they are × y (surfaces that see the sky) ... x (that see the road), over the world y
## z ... w of the lobe's direction. Not in tunnels, there the paint takes the tunnel's ambient.
const SHAPE := Vector4(0.35, 1.45, -0.45, 0.45)
## Dark colours keep most of the even light, or a dark green flank in the shade turned black-brown (only the road's reflection was
## left): from the colour's largest channel (linear) x ... y the cut grows from z of it to all of it; w = FILL's strength without it.
const SHAPE_DARK := Vector4(0.02, 0.12, 0.2, 0.8)
## The number plate (cls_light__plate...): matt sheet metal, not a lens. Nearly white and square to a low sun behind the car, it jumped by
## 40 % for a frame or two whenever the shadow of a tree or a sign swept over it (evening tracks). x = its brightness, y = how much
## of the direct lights it takes, z = the ambient it gets instead (outside tunnels), w = roughness.
const PLATE := Vector4(0.7, 0.4, 0.55, 0.7)
const PLATE_SPECULAR := 0.2
enum Rim { NONE, FADING, BLURRED, SOLID }     # a wheel's rim as usual, while it is blended out, the blended and the opaque part of its blurred stand-in (RimBlur)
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
## Without a third part the class's values stay. Paint (but for SOLID), glass and light have no surfaces: they are tuned centrally.
const SURFACES := {
	"plastic_matt": Vector3(0.75, 0.3, 0.0),
	"plastic_satin": Vector3(0.45, 0.4, 0.0),
	"rubber_seal": Vector3(0.8, 0.2, 0.0),
	"opening": Vector3(0.95, 0.1, 0.0),            # grilles, gaps, vents: a dark hole
	"alloy_painted": Vector3(0.4, 0.5, 0.8),
	"alloy_lacquer": Vector3(0.4, 0.5, 0.8),       # LACQUER on the wheels
	"alloy_polished": Vector3(0.15, 0.5, 0.85),
	"steel": Vector3(0.25, 0.5, 0.9),
	"brake_disc": Vector3(0.35, 0.5, 0.8),         # on the wheels: the common brake disc (DISC), its bare steel
	"brake_disc_drilled": Vector3(0.35, 0.5, 0.8), # the same with drilled holes
	"mirror": Vector3(0.03, 0.5, 1.0),
}
const SURFACE_CLASSES := ["trim", "chrome", "rubber"]
## The third part of a paint without metallic flakes (cls_paint__body__solid). Only the flakes go (CarMesh.FLAKES_DEFAULT), the metallic
## base coat stays. Without it a paint is metallic.
const SOLID := "solid"
## The surface alloy_lacquer of the wheels (most alloy rims are painted silver under a clear coat): drawn as the car's paint (its
## metallic base coat and coat, without the flakes), only toned down, or a rim in the shade shone like in the sun: x = the car
## fill light, y = the coat, z = the surroundings of the metallic base (SHAPE's place on the body). On the body it is alloy_painted.
## The coat mirrors the probe, which knows nothing of the wheel around a surface: walls of the windows between the spokes and dark
## corners mirrored green grass. So it fades with the normal's share along the axle (LACQUER_WALL: none ... all) and the baked shade.
const LACQUER := "alloy_lacquer"
const LACQUER_LOOK := Vector3(0.25, 0.6, 0.7)
const LACQUER_WALL := Vector2(0.45, 0.8)
## The tyres of all models: the wheels' rubber without a named surface (_is_tyre). Its own colour and texture are not used;
## the shader (TYRE_FRAG_GLSL) lays the pictures of assets/tyre/ (tools/tyre_texture.py) on it by the place on the wheel, so
## a tyre needs no UVs. Albedo: linear, neutral, × the picture's brightness. bump: × the pictures' slopes (1 = as drawn, in
## metres). fill: × the car fill light, in place of RUBBER_FILL (0.15: a tyre in the shade was a black hole).
## The lamp reflections and the tunnel look keep the rubber's values (wheel_values).
const TYRE := {
	"side_albedo": 0.025, "side_roughness": 0.6, "side_specular": 0.3,
	"tread_albedo": 0.02, "tread_roughness": 0.85, "tread_specular": 0.2,
	"bump": 1.0, "fill": 0.8,
}
const TYRE_PICTURES := ["side", "side_blur", "tread", "tread_blur"]
## The brake discs of all models: the wheels' materials with a surface of DISC_PICTURES (_is_disc). As with the tyres their own
## colour and texture are not used; the shader (DISC_FRAG_GLSL) lays the picture of assets/disc/ (tools/disc_texture.py) on them
## by the place on the wheel. Bare steel has the surface's SURFACES values, rust those of `rust` (roughness, specular, metallic).
## bump: × the picture's slopes (1 = as drawn, in metres). The turning marks run around the disc, so a light is mirrored as a bright
## fan along the radius, not as a round spot: `sun` = the highlight's GGX alpha around the disc (small: a narrow fan) and along
## the radius; `fan` = the same for the sky, × the mirrored surroundings: beside the fan, in its middle (the radius that points
## up or down), its sharpness (a power: higher = narrower).
const DISC := {
	"bump": 1.0, "rust": Vector3(0.9, 0.2, 0.0),
	"sun": Vector2(0.14, 0.55), "fan": Vector3(0.7, 1.6, 6.0),
}
const DISC_PICTURES := {"brake_disc": ["plain", 1.0], "brake_disc_drilled": ["drilled", 12.0]}     # the picture, its repeats around

## "New car models"; read by the next load (begin_load), so all cars of a race are of one kind.
static var enabled := _option() != "off"
static var _dir: Variant = null         # where the cars of this load come from ("" = the game's models), null = not decided yet
static var _states := {}                # car -> its parsed GLTFState (every instance is generated from it), null = unusable

static func _option() -> String:
	var v := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with(OPTION + "="): v = a.substr(OPTION.length() + 1)
	return v

## A track loads: decides anew where the cars come from. True if the cars already built have to be built again.
static func begin_load() -> bool:
	var old: Variant = _dir
	_dir = _choose()
	return old != null and _dir != old

## The directory of this load's models, "" = the game's models.
static func directory() -> String:
	if _dir == null: _dir = _choose()
	return _dir

## No folder is the normal case and silent; a missing directory of the option is reported (once: by the first decision).
static func _choose() -> String:
	if not enabled: return ""
	var o := _option()
	if o == "" or o == "off":            # (off: the panel's switch was turned on since)
		var args := OS.get_cmdline_args()
		if "-s" in args or "--script" in args: return ""
		return GamePaths.CAR_GLBS if DirAccess.dir_exists_absolute(GamePaths.CAR_GLBS) else ""
	if DirAccess.dir_exists_absolute(o): return o
	if _dir == null: push_error("%s: no directory %s" % [OPTION, o])
	return ""

## The model file of `car` in directory(), "" if there is none.
static func _file(car: String) -> String:
	var dir := directory().path_join(TrafficGlb.DIR) if TrafficGlb.is_traffic(car) else directory()
	for f: String in [car + ".glb", car + "/" + car + ".glb"]:
		if FileAccess.file_exists(dir.path_join(f)): return dir.path_join(f)
	return ""

## Draws `m` with its GLB if there is one. On any failure the error is reported once per car and `m` stays as it is.
static func apply(m: CarMesh) -> void:
	if directory() == "": return
	var path := _file(m.car_name)
	if path == "": return
	if TrafficGlb.is_traffic(m.car_name):
		var why := TrafficGlb.apply(m, path)
		if why != "": push_error("%s: %s: %s; the original model stays" % [OPTION, path, why])
		return
	if not _states.has(m.car_name): _states[m.car_name] = _load(path)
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
		hub[k] = _to_root(n, scene).origin; parts[k] = []; parts[CALIPER + k] = []
	for nd: Node in [scene] + scene.find_children("*", "Node3D", true, false):
		var mesh: Mesh = null
		if nd is ImporterMeshInstance3D and nd.mesh != null: mesh = nd.mesh.get_mesh()
		elif nd is MeshInstance3D: mesh = nd.mesh
		if mesh == null: continue
		var key := ""
		var p := nd
		while p != null and key == "":
			for k: String in WHEELS:
				if p.name == "wheel_" + k: key = k
				elif p.name == CALIPER + k: key = CALIPER + k
			p = p.get_parent()
		parts[key].append([mesh, _to_root(nd as Node3D, scene), str(nd.name)])
	for k: String in parts: if parts[k].is_empty() and not k.begins_with(CALIPER): return "no mesh in " + ("the body" if k == "" else "wheel_" + k)
	# along the car: the axles' midpoint on the game model's
	var dz := 0.0
	for k: String in WHEELS: dz += (float(m.wheels[k].centre.z) - float(hub[k].z)) / WHEELS.size()
	var shift := Vector3(0, 0, dz)

	# the blurred rims' meshes before the first material: uploading a mesh waits for the pipelines that are being compiled then
	# (with a cold shader cache up to 0.4 s per wheel)
	var blurred := {}                # wheel mesh -> RimBlur.shape
	if RimBlur.on:
		for k: String in WHEELS:
			for q: Array in parts[k]:
				var at: Transform3D = q[1]
				blurred[q[0]] = RimBlur.shape(m.car_name, q[0], Transform3D(at.basis, at.origin - hub[k]), signf((hub[k] as Vector3).x), _rim_kind, LACQUER_WALL)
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
		var dim := _tyre_dim(parts[k], hub[k], sx)
		for q: Array in parts[CALIPER + k]:
			var cx: Transform3D = q[1]
			(w.pivot as Node3D).add_child(_instance(m, q, Transform3D(cx.basis, cx.origin - hub[k] + off), true, mats))
		w.glb_tyres = []                 # update() sets their tyre_blur
		w.glb_rims = []                  # ... and these (RimBlur.update)
		for q: Array in parts[k]:
			var xf: Transform3D = q[1]
			var at := Transform3D(xf.basis, xf.origin - hub[k])
			var blur: Array = blurred.get(q[0], [])
			at.origin += off
			var mi := _instance(m, q if blur.is_empty() else [blur[0], q[1], q[2]], at, true, mats)
			(w.spin as Node3D).add_child(mi)
			if not blur.is_empty(): _add_rim(m, w, blur, at, off, mats)
			var hub_m: Vector3 = xf.affine_inverse() * (hub[k] as Vector3)
			var disc := _disc_dim(mi.mesh, hub_m)
			if disc.y > 0.0:
				mi.set_instance_shader_parameter("disc_hub", hub_m)
				mi.set_instance_shader_parameter("disc_dim", disc)
			if not range(mi.mesh.get_surface_count()).any(func(i: int) -> bool: return _is_tyre(mi.mesh.surface_get_material(i))): continue
			mi.set_instance_shader_parameter("tyre_hub", hub_m)
			mi.set_instance_shader_parameter("tyre_dim", dim)
			w.glb_tyres.append(mi)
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

## Whether a wheel's material is the tyre (TYRE): rubber without a surface of its own.
static func _is_tyre(src: Material) -> bool:
	return _class_of(src) == "rubber" and not SURFACES.has(src.resource_name.get_slice("__", 2))

## A tyre's measures about the wheel's centre for the shader: the radius of the rim's edge (the innermost sidewall vertex on
## the outer side `sx`; the ring's lip behind it faces the axle), the tyre's radius, the tread's middle along the axle and
## its width (the outer half's vertices that do not face fully sideways: where TYRE_FRAG_GLSL draws the tread at all).
static func _tyre_dim(wheel: Array, hub: Vector3, sx: float) -> Vector4:
	var pts: Array[Vector3] = []         # x along the axle, radius, the normal's x
	for q: Array in wheel:
		var mesh: Mesh = q[0]; var xf: Transform3D = q[1]
		for i in mesh.get_surface_count():
			if not _is_tyre(mesh.surface_get_material(i)): continue
			var arr := mesh.surface_get_arrays(i)
			var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]; var n: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
			for j in v.size():
				var p := xf * v[j] - hub
				pts.append(Vector3(p.x, Vector2(p.y, p.z).length(), (xf.basis * n[j]).normalized().x))
	var r1 := 0.0; var r0 := INF
	for p in pts:
		r1 = maxf(r1, p.y)
		if p.z * sx > 0.5: r0 = minf(r0, p.y)
	if r0 >= r1: r0 = r1 * 0.7
	var lo := INF; var hi := -INF
	for p in pts:
		if absf(p.z) < 0.65 and p.y > (r0 + r1) * 0.5: lo = minf(lo, p.x); hi = maxf(hi, p.x)
	return Vector4(r0, r1, (lo + hi) * 0.5, hi - lo) if hi > lo else Vector4(r0, maxf(r1, 0.01), 0.0, 0.2)

## Whether a wheel's material is a brake disc (DISC). On the body the same surfaces are plain SURFACES values.
static func _is_disc(src: Material) -> bool:
	return _class_of(src) in SURFACE_CLASSES and DISC_PICTURES.has(src.resource_name.get_slice("__", 2))

## The inner and outer radius of a mesh's brake disc about the wheel's centre `hub` (both in the mesh's space, whose x is the
## axle), zero without a disc.
static func _disc_dim(mesh: Mesh, hub: Vector3) -> Vector2:
	var r0 := INF; var r1 := 0.0
	for i in mesh.get_surface_count():
		if not _is_disc(mesh.surface_get_material(i)): continue
		for v: Vector3 in mesh.surface_get_arrays(i)[Mesh.ARRAY_VERTEX]:
			var r := Vector2(v.y - hub.y, v.z - hub.z).length()
			r0 = minf(r0, r); r1 = maxf(r1, r)
	return Vector2(minf(r0, r1 - 0.001), r1) if r1 > 0.0 else Vector2.ZERO

## What a wheel's material is to RimBlur: all but tyre, brake disc and dark openings is the rim (also lip, nuts, cap).
static func _rim_kind(src: Material) -> RimBlur.Kind:
	if _is_tyre(src): return RimBlur.Kind.TYRE
	if _is_disc(src): return RimBlur.Kind.DISC
	return RimBlur.Kind.OPENING if src != null and src.resource_name.get_slice("__", 2) == "opening" else RimBlur.Kind.RIM

## A wheel's rim as a mesh of its own and as the one that fades, and under the pivot, so that they do not turn, its blurred lathe mesh
## and the shadow of its blended part (RimBlur.shape).
static func _add_rim(m: CarMesh, w: Dictionary, shape: Array, at: Transform3D, off: Vector3, mats: Dictionary) -> void:
	var rim := _instance(m, [shape[1], at, "rim"], at, true, mats)
	var fading := _instance(m, [shape[2], at, "rim_fading"], at, true, mats, Rim.FADING, shape)
	fading.set_instance_shader_parameter("rim_hub", at.affine_inverse() * Vector3.ZERO)
	var here := Transform3D(Basis.IDENTITY, off)
	var blurred := _instance(m, [shape[3], here, "rim_blurred"], here, true, mats, Rim.BLURRED)
	var solid := _instance(m, [shape[4], here, "rim_blurred_solid"], here, true, mats, Rim.SOLID)
	var shadow := MeshInstance3D.new()
	shadow.name = "rim_shadow"; shadow.mesh = shape[3]; shadow.transform = here; shadow.layers = CarMesh.CAR_LAYER
	shadow.material_override = RimBlur.shadow_material()
	shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	for mi: MeshInstance3D in [fading, blurred]: mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	solid.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
	for mi: MeshInstance3D in [rim, fading]: (w.spin as Node3D).add_child(mi)
	for mi: MeshInstance3D in [blurred, shadow, solid]: (w.pivot as Node3D).add_child(mi)
	for mi: MeshInstance3D in [fading, blurred, shadow, solid]: mi.visible = false
	w.glb_rims.append([rim, fading, blurred, shadow, solid, 0.0])

static func _instance(m: CarMesh, part: Array, xf: Transform3D, wheel: bool, mats: Dictionary, rim := Rim.NONE, shape := []) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = part[2]; mi.mesh = part[0]; mi.transform = xf; mi.layers = CarMesh.CAR_LAYER
	for i in mi.mesh.get_surface_count():
		var src := mi.mesh.surface_get_material(i) as BaseMaterial3D
		if CarMesh.MAT_CLASSES.find(_class_of(src)) < 0:
			if src != null and src.resource_name.begins_with(PREFIX):
				push_warning("%s: unknown class in material %s" % [OPTION, src.resource_name])
			continue
		var tangents: bool = ((mi.mesh as ArrayMesh).surface_get_format(i) & Mesh.ARRAY_FORMAT_TANGENT) != 0
		var key := [src, wheel, tangents, rim, shape[5] if rim == Rim.FADING else null]   # one material per GLB material and use
		if not mats.has(key):
			mats[key] = _material(src, wheel, tangents, m, rim)
			if rim == Rim.FADING:
				mats[key].set_shader_parameter("rim_cover", shape[5]); mats[key].set_shader_parameter("rim_solid", RimBlur.SOLID); mats[key].set_shader_parameter("rim_r", shape[6])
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
## an unknown surface or a class that takes none. A solid paint (_is_solid) has no values of its own.
static func _surface_of(src: Material) -> Vector4:
	if src.resource_name.get_slice_count("__") < 3 or _is_solid(src): return Vector4.ZERO      # get_slice returns the whole name without a "__"
	var nm := src.resource_name.get_slice("__", 2)
	if not SURFACES.has(nm) or not _class_of(src) in SURFACE_CLASSES:
		push_warning("%s: %s in material %s" % [OPTION, "class without surfaces" if SURFACES.has(nm) else "unknown surface",
			src.resource_name])
		return Vector4.ZERO
	var v: Vector3 = SURFACES[nm]
	return Vector4(v.x, v.y, v.z, 1.0)

static func _is_solid(src: Material) -> bool:
	return _class_of(src) == "paint" and src.resource_name.get_slice_count("__") >= 3 and src.resource_name.get_slice("__", 2) == SOLID

static func _is_plate(src: Material) -> bool:
	return _class_of(src) == "light" and src.resource_name.get_slice("__", 1).to_lower().begins_with("plate")

## Whether a wheel's material is a lacquered rim (LACQUER).
static func _is_lacquer(src: Material) -> bool:
	return _class_of(src) in SURFACE_CLASSES and src.resource_name.get_slice_count("__") > 2 and src.resource_name.get_slice("__", 2) == LACQUER

## The car material of one GLB material on one car (each car has its own daylight, lights and glow values).
static func _material(src: BaseMaterial3D, wheel: bool, tangents: bool, m: CarMesh, rim := Rim.NONE) -> ShaderMaterial:
	var tyre := wheel and _is_tyre(src)
	var disc := wheel and _is_disc(src)
	var bumpy := src.normal_enabled and src.normal_texture != null and tangents and not tyre and not disc and rim < Rim.BLURRED     # (Godot gives the lathe mesh tangents by itself)
	var sm := ShaderMaterial.new()
	sm.shader = CarMesh._shader(_shader_code(src.cull_mode == BaseMaterial3D.CULL_DISABLED and rim < Rim.BLURRED, bumpy, tyre, disc, rim))
	if rim == Rim.FADING or rim == Rim.BLURRED: sm.render_priority = -3 + rim       # before smoke and the other blended things: they are in front of a wheel or hidden by it
	var v := _values(src, wheel)
	for k: String in v: sm.set_shader_parameter(k, v[k])
	sm.set_shader_parameter("glb_wheel", wheel)
	sm.set_shader_parameter("glb_cut", src.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR)
	_set_look(sm)
	if _lamp_of(src) != Lamp.NONE:
		sm.set_shader_parameter("lamp_shade", Vector3(LAMP_FLOOR, LAMP_CONTRAST, _peak(src.albedo_texture)))
	sm.set_shader_parameter("uv_xf", Vector4(src.uv1_scale.x, src.uv1_scale.y, src.uv1_offset.x, src.uv1_offset.y))
	if src.albedo_texture != null: sm.set_shader_parameter("albedo_tex", src.albedo_texture)
	if bumpy:
		sm.set_shader_parameter("normal_tex", src.normal_texture)
		sm.set_shader_parameter("normal_k", src.normal_scale)
	if tyre: _set_tyre(sm)
	if disc:
		var pic: Array = DISC_PICTURES[src.resource_name.get_slice("__", 2)]
		for p: String in ["col", "dat"]: sm.set_shader_parameter("disc_" + p, load("%s/%s_%s.png" % [GamePaths.DISC, pic[0], p]))
		sm.set_shader_parameter("disc_k", Vector2(DISC.bump, pic[1]))
		sm.set_shader_parameter("disc_rust", DISC.rust)
		sm.set_shader_parameter("disc_sun_a", DISC.sun)
		sm.set_shader_parameter("disc_fan", DISC.fan)
	m.look.append([sm, sm.shader, sm.shader])         # "Car materials" off: there is no unlit version
	return sm

## The uniforms of a GLB material that follow from its name and colour.
static func _values(src: BaseMaterial3D, wheel: bool) -> Dictionary:
	var lacquer := wheel and _is_lacquer(src); var plate := _is_plate(src)
	return {
		"glb_cls": CarMesh.MAT_CLASSES.find("paint" if lacquer else ("trim" if plate else _class_of(src))),
		"glb_plate": PLATE if plate else Vector4.ZERO,
		"glb_lamp": _lamp_of(src),
		# nothing on the wheels has flakes: glitter on a turning lacquered rim (LACQUER) would only flicker
		"flake_on": 0.0 if wheel or _is_solid(src) else 1.0,
		"glb_surf": Vector4.ZERO if lacquer else (Vector4(PLATE.w, PLATE_SPECULAR, 0.0, 1.0) if plate else _surface_of(src)),
		"albedo_col": src.albedo_color,
	}

## The uniforms all GLB materials share (the constants above).
static func _set_look(sm: ShaderMaterial) -> void:
	sm.set_shader_parameter("glb_lacquer", LACQUER_LOOK)
	sm.set_shader_parameter("glb_lacquer_wall", LACQUER_WALL)
	sm.set_shader_parameter("glb_fill", FILL)
	sm.set_shader_parameter("glb_shape", SHAPE)
	sm.set_shader_parameter("glb_dark", SHAPE_DARK)

static func _set_tyre(sm: ShaderMaterial) -> void:
	for p: String in TYRE_PICTURES: sm.set_shader_parameter("tyre_" + p, load("%s/%s.png" % [GamePaths.TYRE, p]))
	sm.set_shader_parameter("tyre_side_look", Vector3(TYRE.side_albedo, TYRE.side_roughness, TYRE.side_specular))
	sm.set_shader_parameter("tyre_tread_look", Vector3(TYRE.tread_albedo, TYRE.tread_roughness, TYRE.tread_specular))
	sm.set_shader_parameter("tyre_k", Vector2(TYRE.bump, TYRE.fill))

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
## lamp's name instead of the tail mask and the lamp radius. No wheel wells are cut out (`wells` stays 0). `tyre`: the
## variant for the tyres (TYRE), the only one with its pictures and instance uniforms. `disc`: the same for the brake discs
## (DISC), which also have a sun highlight of their own and the sky's fan. `rim`: a rim that is blended out, or a part of its blurred lathe mesh.
static func _shader_code(double_sided: bool, normal_map: bool, tyre: bool, disc: bool, rim := Rim.NONE) -> String:
	var s := CarMesh.BODY_LIT_SHADER
	var swaps := [
		["uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;", GLB_GLSL + (TYRE_GLSL if tyre else "") + (DISC_GLSL if disc else "")],
		["void fragment() {\n", GLB_FUNC_GLSL + (DISC_FUNC_GLSL if disc else "") + "void fragment() {\n"],
		["	vec2 msz = vec2(textureSize(mat_tex, 0));\n", ""],
		["	float mlod = log2(max(max(length(dFdx(UV * msz)), length(dFdy(UV * msz))), 1e-6));\n", ""],
		["vec4 c = texture(albedo_tex, UV);", "vec2 guv = UV * uv_xf.xy + uv_xf.zw;\n"
			+ "	vec4 c = texture(albedo_tex, guv) * albedo_col;\n	if (!glb_cut) c.a = 1.0;"
			+ (NORMAL_GLSL if normal_map else "") + (TYRE_FRAG_GLSL if tyre else "") + (DISC_FRAG_GLSL if disc else "")],
		["cls_fetch(UV, mlod, ids, cw);", "ids = ivec4(glb_cls); cw = vec4(1.0, 0.0, 0.0, 0.0);"],
		["a.x = cls_a[id].x; e.x = cls_e[id].x;", "if (glb_wheel) wheel_values(c.rgb, a, e);\n" + ("	c.rgb = t_col; e = t_look;\n" if tyre else "")
			+ "	if (glb_surf.w > 0.0) surface_values(a, e);\n	if (glb_wheel && glb_cls == 0) a.w *= glb_lacquer.y * lacquer_open(c.rgb, NORMAL, VIEW_MATRIX, MODEL_NORMAL_MATRIX);" + ("\n	c.rgb = d_col; disc_values(d_steel, a, e);" if disc else "")],
		["lamp_glow(c.rgb, id, mpos, UV)", "glb_glow(c.rgb)"],
		["float fw = smoothstep(fill_shape.x, fill_shape.y, fn_w.y) * (1.0 - smoothstep(0.0, fill_shape.z, dot(fn_w, sun_dir)));",
			"float fw = smoothstep(fill_shape.x, fill_shape.y, fn_w.y) * (1.0 - smoothstep(0.0, fill_shape.z, dot(fn_w, sun_dir)));\n"
			+ "			if (glb_wheel && glb_cls == 0) fw *= glb_lacquer.x;\n"
			+ "			if (!glb_wheel) fw *= mix(glb_dark.w, glb_fill.x, glb_cutk(c.rgb)) * mix(1.0, glb_fill.y, smoothstep(glb_fill.z, glb_fill.w, fn_w.y));"],
		["		ground_dim(gp, NORMAL, VIEW, ROUGHNESS, ALBEDO, METALLIC, SPECULAR);\n", "		ground_dim(gp, NORMAL, VIEW, ROUGHNESS, ALBEDO, METALLIC, SPECULAR);\n"
			+ "		if (glb_plate.x > 0.0) { ALBEDO *= glb_plate.x; metal_d = vec3(glb_plate.y); EMISSION = EMISSION * glb_plate.x + ALBEDO * metal_amb * glb_plate.z * (1.0 - tunnel); }\n"],
		["metal_env(md) * mf;", "metal_env(md) * mf * mix(1.0, mix(glb_shape.x, glb_shape.y, smoothstep(glb_shape.z, glb_shape.w, md.y)), glb_cutk(c.rgb)) * (glb_wheel ? glb_lacquer.z : 1.0);"],
		["fill_amb * fw;", "fill_amb * fw * " + ("tyre_k.y;" if tyre else "(glb_wheel && glb_cls == 4 ? rubber_tone.z : 1.0);")]]
	if tyre: swaps.append(["	mpos = VERTEX;\n", "	mpos = VERTEX;\n	tyre_n = NORMAL;\n"])
	if disc:
		swaps.append(["	mpos = VERTEX;\n", "	mpos = VERTEX;\n	disc_n = NORMAL;\n"])
		swaps.append(["sun_hl += refl_k * sun_specular(NORMAL, VIEW, INV_VIEW_MATRIX, f0, ROUGHNESS);\n		}\n", DISC_SPEC_GLSL])
	if rim == Rim.FADING:
		swaps.append(["	if (c.a < 0.5) discard;\n", "	if (c.a < 0.5) discard;\n" + RIM_FADING_FRAG_GLSL])
		swaps.append(["render_mode cull_back,", "render_mode %s, blend_mix, depth_draw_always," % ("cull_disabled" if double_sided else "cull_back")])
	if rim != Rim.NONE: swaps.append(["uniform sampler2D normal_tex :", RIM_FADING_GLSL if rim == Rim.FADING else RIM_BLUR_GLSL])
	if rim >= Rim.BLURRED:
		var blend := rim == Rim.BLURRED
		swaps.append(["	mpos = VERTEX;\n", "	mpos = VERTEX;\n	rim_col = CUSTOM0.rgb;\n	rim_at = vec3(UV, CUSTOM0.a);\n" + RIM_BLUR_VERTEX_GLSL % ("UV2.x + 0.001" if blend else "rim_fade < 1.0 ? -UV2.y - 0.001 : 0.0")])
		swaps.append(["vec4 c = texture(albedo_tex, guv) * albedo_col;", "vec4 c = vec4(max(rim_col, vec3(0.0)), 1.0);"
				+ ("\n	ALPHA = clamp(rim_at.x, 0.0, 1.0) * rim_fade;" if blend else "")])
		# max: at an edge MSAA extrapolates what the vertices carry, below 0 too
		swaps.append(["a.w *= glb_lacquer.y * lacquer_open(c.rgb, NORMAL, VIEW_MATRIX, MODEL_NORMAL_MATRIX);", "a.w *= glb_lacquer.y * rim_at.y;\n	vec2 ra = vec2(a.x, e.x);\n	ra = pow(min(ra * ra * ra * ra + max(rim_at.z, 0.0), vec2(1.0)), vec2(0.25));\n	a.x = ra.x; e.x = ra.y;"])
		if blend: swaps.append(["render_mode cull_back,", "render_mode cull_back, blend_mix, depth_draw_never,"])
	if double_sided and rim == Rim.NONE: swaps.append(["render_mode cull_back,", "render_mode cull_disabled,"])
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
uniform vec4 glb_shape = vec4(1.0, 1.0, -1.0, 1.0);  // CarGlb.SHAPE
uniform vec3 glb_lacquer = vec3(1.0);                // CarGlb.LACQUER_LOOK: fill, coat, surroundings of a lacquered rim
uniform vec2 glb_lacquer_wall = vec2(0.45, 0.8);     // CarGlb.LACQUER_WALL
uniform vec4 glb_plate = vec4(0.0);                   // CarGlb.PLATE, 0: not the plate
uniform vec4 glb_dark = vec4(0.02, 0.12, 0.2, 0.8);   // CarGlb.SHAPE_DARK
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
// how open a lacquered rim's surface lies (LACQUER_WALL): 0 on the walls of the windows, x the baked shade
float lacquer_open(vec3 col, vec3 n, mat4 view, mat3 model) {
	vec3 ax = normalize(mat3(view) * (model * vec3(1.0, 0.0, 0.0)));
	vec3 t = col / max(albedo_col.rgb, vec3(1e-3));
	return smoothstep(glb_lacquer_wall.x, glb_lacquer_wall.y, abs(dot(n, ax))) * clamp(t.g, 0.0, 1.0);
}
// how much of the even light FILL and SHAPE take away from this colour (SHAPE_DARK)
float glb_cutk(vec3 col) { return mix(glb_dark.z, 1.0, smoothstep(glb_dark.x, glb_dark.y, max(col.r, max(col.g, col.b)))); }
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
## A wheel's rim while its blurred stand-in takes over (RimBlur): blended out by the coverage of the ring a pixel lies in.
const RIM_FADING_GLSL := """instance uniform float rim_fade = 0.0;
instance uniform vec3 rim_hub = vec3(0.0);           // the wheel's centre
uniform float rim_cover[%d];                         // RimBlur.RINGS: the rings' coverage
uniform float rim_solid = 0.97;                      // RimBlur.SOLID
uniform float rim_r = 0.25;                          // the rim's radius
uniform sampler2D normal_tex :""" % RimBlur.RINGS
const RIM_FADING_FRAG_GLSL := """	float rc = rim_cover[clamp(int(length((mpos - rim_hub).yz) / rim_r * float(rim_cover.length())), 0, rim_cover.length() - 1)];
	ALPHA = (1.0 - rim_fade) / (rc > rim_solid ? 1.0 : max(1.0 - rim_fade * rc, 1e-4));
"""
## The blurred one: colour, coverage, open share (lacquer_open) and the normals' spread (added to alpha²) of the rings from the mesh. In depth its blended part lies where the
## rim's highest part does and its opaque part, while the rim is blended out on top of it, where the lowest does; on the screen both stay
## where they are. The %s is the shift towards the eye, m.
const RIM_BLUR_GLSL := """instance uniform float rim_fade = 0.0;
varying vec3 rim_col;
varying vec3 rim_at;
uniform sampler2D normal_tex :"""
const RIM_BLUR_VERTEX_GLSL := """	vec4 rv = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	vec4 rc = PROJECTION_MATRIX * rv;
	float rs = %s;
	vec4 rf = PROJECTION_MATRIX * vec4(rv.xyz * (1.0 - min(rs / max(length(rv.xyz), 1e-3), 0.5)), 1.0);
	POSITION = vec4(rc.xy, rf.z / rf.w * rc.w, rc.w);
"""
## The normal map goes into NORMAL itself (not NORMAL_MAP): the coat, glint and lamp terms in fragment() read NORMAL.
const NORMAL_GLSL := """
	vec3 nt = vec3((texture(normal_tex, guv).rg * 2.0 - 1.0) * normal_k, 0.0);
	nt.z = sqrt(max(1.0 - dot(nt.xy, nt.xy), 0.0));
	NORMAL = normalize(TANGENT * nt.x + BINORMAL * nt.y + NORMAL * nt.z);"""
## The tyre variant's uniforms. mpos and tyre_n are in the mesh's own space, whose x is the wheel's axle.
const TYRE_GLSL := """
uniform sampler2D tyre_side : filter_linear_mipmap_anisotropic, repeat_enable;     // assets/tyre/, linear values
uniform sampler2D tyre_side_blur : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tyre_tread : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tyre_tread_blur : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 tyre_side_look = vec3(0.025, 0.6, 0.3);     // CarGlb.TYRE: albedo, roughness, specular
uniform vec3 tyre_tread_look = vec3(0.02, 0.85, 0.2);
uniform vec2 tyre_k = vec2(1.0, 0.8);                    // bump, fill
instance uniform vec3 tyre_hub = vec3(0.0);              // the wheel's centre
instance uniform vec4 tyre_dim = vec4(0.25, 0.35, 0.0, 0.25);   // CarGlb._tyre_dim: rim radius, tyre radius, tread middle, width
instance uniform float tyre_blur = 0.0;                  // 1: a fast wheel, the pictures averaged around the tyre
varying vec3 tyre_n;"""
## The tyre's colour, values (t_col, t_look) and bent normal from the place on the wheel. The angle runs clockwise from the
## top as seen from outside the wheel, on both sides, so the lettering is never mirrored. The pictures are read with
## gradients worked out from the position: atan's own would jump at the seam. As NORMAL_GLSL the bump goes into NORMAL itself.
const TYRE_FRAG_GLSL := """
	vec3 t_p = mpos - tyre_hub;
	vec3 t_dx = dFdx(mpos);
	vec3 t_dy = dFdy(mpos);
	vec3 t_n = normalize(tyre_n);
	float t_r = max(length(t_p.yz), 1e-4);
	vec3 t_er = vec3(0.0, t_p.yz / t_r);
	// the sidewall's share: by the normal, but not within the tread (walls of modelled grooves face sideways too), and all of
	// it on the tyre's inner half (the ring's lip, seen between the rim and the tyre, faces the axle like a tread)
	float t_across = (t_p.x - tyre_dim.z) / tyre_dim.w;
	float t_w = smoothstep(0.35, 0.65, abs(t_n.x)) * smoothstep(0.25, 0.35, abs(t_across));
	t_w = max(t_w, 1.0 - smoothstep(0.3, 0.5, (t_r - tyre_dim.x) / (tyre_dim.y - tyre_dim.x)));
	vec3 t_grad = vec3(0.0);     // the height's slope, in the mesh's space
	float t_side = 0.0;          // the pictures' brightness
	float t_tread = 0.0;
	if (t_w > 0.0) {
		float s = t_n.x < 0.0 ? -1.0 : 1.0;
		float h = tyre_dim.y - tyre_dim.x;
		vec3 et = vec3(0.0, s * t_p.z, -s * t_p.y) / t_r;     // d position / d angle, per metre
		vec2 uv = vec2(atan(-s * t_p.z, t_p.y) / TAU, clamp(1.0 - (t_r - tyre_dim.x) / h, 0.002, 0.998));
		vec2 gx = vec2(dot(et, t_dx) / (t_r * TAU), -dot(t_er, t_dx) / h);
		vec2 gy = vec2(dot(et, t_dy) / (t_r * TAU), -dot(t_er, t_dy) / h);
		vec3 t = mix(textureGrad(tyre_side, uv, gx, gy).rgb, textureGrad(tyre_side_blur, uv, gx, gy).rgb, tyre_blur);
		t_grad += t_w * ((t.r * 2.0 - 1.0) * et + (t.g * 2.0 - 1.0) * t_er);
		t_side = t.b;
	}
	if (t_w < 1.0) {
		const float N_U = 36.0;                               // TILES in tools/tyre_texture.py
		vec3 et = vec3(0.0, t_p.z, -t_p.y) / t_r;
		vec2 uv = vec2(atan(-t_p.z, t_p.y) / TAU * N_U, clamp(t_across + 0.5, 0.001, 0.999));
		vec2 gx = vec2(dot(et, t_dx) / (t_r * TAU) * N_U, t_dx.x / tyre_dim.w);
		vec2 gy = vec2(dot(et, t_dy) / (t_r * TAU) * N_U, t_dy.x / tyre_dim.w);
		vec3 t = mix(textureGrad(tyre_tread, uv, gx, gy).rgb, textureGrad(tyre_tread_blur, uv, gx, gy).rgb, tyre_blur);
		t_grad += (1.0 - t_w) * ((t.r * 2.0 - 1.0) * et + (t.g * 2.0 - 1.0) * vec3(1.0, 0.0, 0.0));
		t_tread = t.b;
	}
	vec3 t_col = vec3(mix(tyre_tread_look.x * t_tread, tyre_side_look.x * t_side, t_w));
	vec3 t_look = vec3(mix(tyre_tread_look.yz, tyre_side_look.yz, t_w), 1.0);
	NORMAL = normalize(NORMAL - tyre_k.x * (VIEW_MATRIX * vec4(MODEL_NORMAL_MATRIX * t_grad, 0.0)).xyz);"""
## The disc variant's uniforms; mpos and disc_n in the mesh's space as for the tyre. A wheel's mesh can hold tyre and disc: the
## engine gives a mesh one set of instance uniform slots for all its materials, so these are numbered behind the tyre's three.
const DISC_GLSL := """
uniform sampler2D disc_col : source_color, filter_linear_mipmap_anisotropic, repeat_enable;     // assets/disc/
uniform sampler2D disc_dat : filter_linear_mipmap_anisotropic, repeat_enable;     // slopes (outwards, along u), bare steel; linear
uniform vec2 disc_k = vec2(1.0, 1.0);                    // CarGlb.DISC bump; the picture's repeats around
uniform vec3 disc_rust = vec3(0.9, 0.2, 0.0);            // CarGlb.DISC: roughness, specular, metallic
uniform vec2 disc_sun_a = vec2(0.14, 0.55);              // alpha around the disc, along the radius
uniform vec3 disc_fan = vec3(0.7, 1.6, 6.0);             // beside the fan, in its middle, sharpness
instance uniform vec3 disc_hub : instance_index(3) = vec3(0.0);            // the wheel's centre
instance uniform vec2 disc_dim : instance_index(4) = vec2(0.08, 0.15);     // CarGlb._disc_dim: inner, outer radius
varying vec3 disc_n;"""
const DISC_FUNC_GLSL := """// from the steel's values (surface_values) to the rust's, st = 1: bare steel. a: the lamp reflections and the tunnel look
void disc_values(float st, inout vec4 a, inout vec3 e) {
	e.xy = mix(disc_rust.xy, e.xy, st);
	a = vec4(max(e.x, 0.3), e.y, mix(disc_rust.z, a.z, st), 0.0);
}
// sun_specular for turned steel: GGX with one alpha around the disc and one along the radius er (world space), with Smith's
// visibility for the same two; the sun's brightness, knee and colour as there. The highlight lies where the half vector has
// no part around the disc: along a radius that depends on sun and view only, so it stands still while the wheel turns
vec3 disc_sun(vec3 n, vec3 v, vec3 er, vec3 f0) {
	float nl = dot(n, sun_dir);
	if (nl <= 0.0) return vec3(0.0);
	float nv = clamp(dot(n, v), 0.001, 1.0);
	vec3 t = normalize(cross(n, er));
	vec3 b = cross(t, n);
	vec3 h = normalize(sun_dir + v);
	vec2 al = max(disc_sun_a, vec2(sun_min_a));
	float dd = dot(vec3(dot(h, t) / al.x, dot(h, b) / al.y, dot(h, n)), vec3(dot(h, t) / al.x, dot(h, b) / al.y, dot(h, n)));
	float dn = 1.0 / (PI * al.x * al.y * dd * dd);
	float vis = 0.5 / (nl * length(vec3(al.x * dot(v, t), al.y * dot(v, b), nv))
			+ nv * length(vec3(al.x * dot(sun_dir, t), al.y * dot(sun_dir, b), nl)));
	vec3 f = f0 + (1.0 - f0) * pow(1.0 - clamp(dot(v, h), 0.0, 1.0), 5.0);
	vec3 sp = f * (dn * vis * nl);
	float m = max(max(sp.r, sp.g), sp.b);
	if (m <= 0.0) return vec3(0.0);
	return sun_spec.w * sun_knee(m * sun_bright()) * (sp / m) * sun_hue();
}
"""
## The disc's colour (d_col), bare steel (d_steel), the radius outwards (d_er) and the bent normal from the place on the wheel,
## as TYRE_FRAG_GLSL does it for the sidewall. A modelled edge or hat, facing away from the axle, gets the picture's outermost
## row, plain rust.
const DISC_FRAG_GLSL := """
	vec3 d_p = mpos - disc_hub;
	float d_r = max(length(d_p.yz), 1e-4);
	vec3 d_er = vec3(0.0, d_p.yz / d_r);
	vec3 d_axis = normalize(disc_n);
	float d_face = step(0.5, abs(d_axis.x));
	vec3 d_dx = dFdx(mpos) * d_face;
	vec3 d_dy = dFdy(mpos) * d_face;
	float d_s = d_axis.x < 0.0 ? -1.0 : 1.0;
	float d_h = disc_dim.y - disc_dim.x;
	vec3 d_et = vec3(0.0, d_s * d_p.z, -d_s * d_p.y) / d_r;     // d position / d angle, per metre
	vec2 d_uv = vec2(atan(-d_s * d_p.z, d_p.y) / TAU * disc_k.y, clamp(1.0 - (d_r - disc_dim.x) / d_h, 0.002, 0.998) * d_face);
	d_uv.y = max(d_uv.y, 0.002);
	vec2 d_gx = vec2(dot(d_et, d_dx) / (d_r * TAU) * disc_k.y, -dot(d_er, d_dx) / d_h);
	vec2 d_gy = vec2(dot(d_et, d_dy) / (d_r * TAU) * disc_k.y, -dot(d_er, d_dy) / d_h);
	vec3 d_col = textureGrad(disc_col, d_uv, d_gx, d_gy).rgb;
	vec3 d_dat = textureGrad(disc_dat, d_uv, d_gx, d_gy).rgb;
	float d_steel = d_dat.b * d_face;
	vec3 d_grad = d_face * ((d_dat.r * 2.0 - 1.0) * d_er + (d_dat.g * 2.0 - 1.0) * d_et);     // the height's slope, in the mesh's space
	NORMAL = normalize(NORMAL - disc_k.x * (VIEW_MATRIX * vec4(MODEL_NORMAL_MATRIX * d_grad, 0.0)).xyz);"""
## In place of the body shader's sun highlight, and after it the sky's fan: the radius that points up (or down) on the disc mirrors
## the bright sky, the ones beside it the dark road and scenery. Godot's path mirrors one even mean of them at this roughness, so
## that mean is × disc_fan by the radius' angle to the world's up. ALBEDO and METALLIC that make the metal's mirrored share × f and
## keep the diffuse one. Not in tunnels: there is no sky above.
const DISC_SPEC_GLSL := """vec3 dw_er = normalize(MODEL_NORMAL_MATRIX * d_er);
			sun_hl += refl_k * d_steel * disc_sun(normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz),
					normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz), dw_er, f0);
		}
		{
			vec3 ax = normalize(MODEL_NORMAL_MATRIX * vec3(1.0, 0.0, 0.0));
			vec3 up = vec3(0.0, 1.0, 0.0) - ax * ax.y;
			float al = abs(dot(normalize(MODEL_NORMAL_MATRIX * d_er), up)) / max(length(up), 1e-3);
			float f = mix(1.0, mix(disc_fan.x, disc_fan.y, pow(al, disc_fan.z)), d_steel * (1.0 - tunnel));
			float k = 1.0 - METALLIC + METALLIC * f;
			ALBEDO *= k;
			METALLIC *= f / k;
		}
"""
