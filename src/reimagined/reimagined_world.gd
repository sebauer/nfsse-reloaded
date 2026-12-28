## The Reimagined look (Reloaded only, EXPERIMENTAL, docs/REIMAGINED.md): a third look of a track beside the classic one and
## Remastered. A completely new world, made in Blender by tools/reimagined/build_world.py from the course and the design
## table data/reimagined/<T>.json, stands around the unchanged road. The original model stays loaded for everything that
## reads it (surfaces, particles, props of the race), but is not drawn. Physics, AI and sound know nothing of this.
## `--reimagined` or the panel's "Reimagined track"; excludes Remastered. Standard textures only (the variants T / R and tracks
## without a reimagined world stay as they are).
##
## main.gd keeps one instance (`reimagined`): begin_track() before SceneLight.start_track, apply() after the props are
## collected, apply_sky() after the horizon picture.
class_name ReimaginedWorld
extends RefCounted

## GLTFDocument import flag FORCE_DISABLE_MESH_COMPRESSION: the 16-bit positions Godot packs a mesh into are 4 mm apart in a
## piece of 290 m; the road and the land beside it would show cracks, and the road would leave the segment planes.
const NO_COMPRESSION := 64
const SHADERS := "res://src/reimagined/shaders/"
## Texture sets of the shaders that are not a plain surface: shader -> name in the shader -> set.
const SHADER_SETS := {"flora": {}, "corridor": {"road": "asphalt", "slab": "slabs", "sand": "sand", "grit": "gravel", "mat": "straw_mat", "conc": "concrete_wall_008", "lid": "manhole", "grate": "grate"},
	"terrain": {"sand": "sand", "wet": "sand_wet", "rock": "marble_cliff_03", "soil": "dry_ground_rocks", "mat": "straw_mat"}}
const ASPHALT_ROUGH := 0.524      # mean roughness of the road (asphalt_arm.jpg 0.528, less where it is worn, sealed or painted)
const LOD_NEAR := 330.0          # m from which a shape with a "__far" version is drawn as that
const LOD := {"oak": 250.0, "scrub": 140.0, "street_": 200.0, "sycamore": 220.0, "pepper": 190.0, "pine": 220.0, "cypress": 220.0, "gum": 240.0, "redwood": 170.0, "palm_": 250.0,
	"bung_": 170.0, "ding_": 200.0, "flat_": 200.0, "shop_": 170.0, "span_": 200.0, "villa_": 260.0, "coast_": 220.0}         # ... of some sooner
## m from which one with a "__mid" version (the same cards, flat) is drawn as that, until LOD. That version throws the shadow at all distances up to LOD.
const FINE := {"oak": 55.0, "scrub": 34.0, "street_": 55.0, "palm_": 65.0}
## The plants with far pictures: beyond LOD a card square to the sun throws their shadow ("__sun", sunshade.gdshader), up to SHADE.
const PLANTS := ["oak_", "scrub_", "street_", "sycamore", "pepper", "pine", "cypress_", "gum_", "redwood_", "palm_"]
## What the car's paint does not need to reflect (RemasteredMaterial.DETAIL_LAYER: its probe leaves that layer out).
const NOT_MIRRORED := ["turf_", "cobbles_", "branch_", "stone", "scrub", "meadow_", "bed_", "hedge_", "straw_", "ice_", "fern", "dune_grass", "grass_edge", "agave", "oak_far", "pine_far", "scrub_far"]
const SHADE := 520.0             # m up to which trees throw shadows (the sun's shadow map ends at 500)
## How far instanced shapes are drawn (m; by the start of their name, everything else: always).
const REACH := {"fern": 90.0, "straw_": 85.0, "meadow_": 190.0, "dune_grass": 260.0, "ice_": 160.0, "agave": 200.0, "bench": 300.0, "post": 300.0, "rock_": 1800.0, "lamp": 700.0, "pole": 900.0, "guard_tower": 1400.0, "grass_edge": 60.0, "turf_": 48.0, "hedge_": 500.0,
	"bed_": 260.0, "planter": 600.0, "path_lamp": 450.0, "bin": 200.0, "bollard": 200.0, "beach_set": 900.0, "parasol_": 900.0, "towel_": 300.0, "table": 250.0, "crossing_sign": 400.0, "shelter": 600.0, "volleyball": 500.0, "flag_": 700.0,
	"cobbles_": 110.0, "stone": 260.0, "branch_": 90.0, "hydrant": 200.0, "meter": 160.0, "news_": 200.0, "board_": 300.0, "picnic": 300.0, "scrub_": 900.0}
const NO_SHADOW := ["turf_", "cobbles_", "straw_", "meadow_", "grass_edge", "bed_", "fern", "ice_", "agave", "bin", "bollard", "crossing_sign", "volleyball", "sail_out", "oak_far", "pine_far", "scrub_far", "redwood_far", "meter", "news_", "hydrant", "towel_", "dune_grass"]
const ALIAS := {"twigs": "flora"}          # materials that share a shader

var enabled := false             # --reimagined / the panel's "Reimagined track"
var active := false              # the world of the current track is shown
var table := {}                  # data/reimagined/<T>.json of the current track
var root: Node3D                 # everything drawn, under main's track_root
var counts := {"pieces": 0, "instances": 0, "triangles": 0}
var sky: Sky
var far_zone := ""               # the name of the zone that holds the land in the distance
var hdri_sun := 0.0              # where the sun stands in the sky's picture (turns from its middle)
var _mats := {}                 # name -> material, "name*shape" -> its variant for a shape of the library
var _faded := {}                # name -> shader of these variants
var _far := {}                  # measures of the far pictures
var _fit := {}                  # ... and how they are lit
var pictures := {}              # shape -> the tree whose far picture it shows
var _noise: ImageTexture
var _surfaces := {}             # data/reimagined/surfaces.json
var _means := {}                # mean colours of the texture sets
var _check: CheckBox

func _init() -> void:
	var args := OS.get_cmdline_user_args(); enabled = "--reimagined" in args or "--rebuilt" in args          # --rebuilt: its name until 2026-12-28, still accepted

static func available(track: String) -> bool:
	return track != "" and FileAccess.file_exists(GamePaths.reimagined_json(track)) and FileAccess.file_exists(GamePaths.reimagined_dir(track) + "/world.json")

static func _json(path: String) -> Dictionary:
	var v: Variant = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null
	return v if v is Dictionary else {}

## Light, grade and film curve of the track's table over the track's own (SceneLight.look_scene, PostFx.tone).
func begin_track(track: String, variant: String, post: PostFx) -> void:
	active = enabled and variant == "" and available(track)
	root = null; table = {}
	if enabled and track != "" and not active and variant == "": print("Reimagined: no reimagined world for ", track, " (docs/REIMAGINED.md)")
	if not active: return
	table = _json(GamePaths.reimagined_json(track))
	var look: Dictionary = table.get("look", {})
	var light: Dictionary = (look.get("light", {}) as Dictionary).duplicate()
	light["sun_elev"] = look.get("sun_elev", 40.0); light["sun_heading"] = look.get("sun_heading", 180.0)
	var f := RemasteredMaterial.scene_fields(track, {"light": light, "grade": look.get("grade", {})})
	f["fog_zones"] = []
	SceneLight.look_scene[track] = f
	if post != null: post.tone = look.get("tone", {})

## Puts the world into `track_root`, hides `model`, and hands the replacements of the hittable signs over to main's
## `prop_meshes` / `prop_rest` (main lays them down when the car has hit them, as the original's).
func apply(track: String, road: TrackRoad, model: Node3D, track_root: Node3D, prop_meshes: Dictionary, prop_rest: Dictionary, prop_anim: Array, tmat: TrackMaterial = null) -> void:
	if not active: return
	var t0 := Time.get_ticks_msec()
	var dir := GamePaths.reimagined_dir(track); var world := _json(dir + "/world.json")
	root = Node3D.new(); root.name = "reimagined"; track_root.add_child(root)
	if not RenderingServer.frame_pre_draw.is_connected(_eye): RenderingServer.frame_pre_draw.connect(_eye)
	for k: String in ["crossings", "mouths"]:
		var at := PackedFloat32Array(); var l: Array = world.get(k, [])
		for i in 8: at.append(float(l[i]) if i < l.size() else -1e6)
		material("rb_corridor").set_shader_parameter(k, at)
	counts = {"pieces": 0, "instances": 0, "triangles": 0}
	model.visible = false
	prop_meshes.clear(); prop_rest.clear(); prop_anim.clear()
	var lib := library(track)
	far_zone = str(world.get("far", ""))
	for z: String in (world.get("zones", []) as Array) + [far_zone]:
		var g := _glb("%s/%s.glb" % [dir, z]) if z != "" else null
		if g == null: continue
		g.name = z; root.add_child(g)
		for mi: MeshInstance3D in g.find_children("*", "MeshInstance3D", true, false):
			_set_materials(mi.mesh); counts.pieces += 1; counts.triangles += _tris(mi.mesh)
			if str(mi.name).contains("water") or z == far_zone: mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.add_to_group("reimagined")
		_instances(g, _json("%s/%s.json" % [dir, z]), lib)
	for h: Dictionary in world.get("hittables", []):
		var i := int(h.prop)
		if i >= road.prop_pos.size() or not lib.has(h.shape): continue
		var mi := MeshInstance3D.new(); mi.name = "hit_%d" % i; mi.mesh = lib[h.shape]
		mi.set_meta("remastered_prop", true)          # drawn as a 3D model: no lamp-facing copy (car_lights.gd)
		root.add_child(mi); mi.global_transform = Transform3D(Basis(Vector3.UP, float(h.yaw)), road.prop_pos[i])
		prop_meshes[i] = [mi]; prop_rest[mi] = mi.global_transform
	if tmat != null: tmat.road_extra.append(material("rb_corridor")); tmat.set_road_gloss(tmat.road_gloss)          # the panel's road knobs reach it
	print("Reimagined: %s, %d meshes, %d triangles, %d instances, %d ms" % [track, counts.pieces, counts.triangles, counts.instances, Time.get_ticks_msec() - t0])

## Where the camera is, for the shadows' dissolves (shaders/fade.gdshaderinc).
func _eye() -> void:
	var c := root.get_viewport().get_camera_3d() if active and is_instance_valid(root) and root.is_inside_tree() else null
	if c != null: RenderingServer.global_shader_parameter_set("rb_eye", c.global_position)

## The shapes of the library with their materials: name -> Mesh.
func library(track: String) -> Dictionary:
	pictures = _json(GamePaths.reimagined_dir(track) + "/world.json").get("pictures", {}); var lib := {}; var props := _glb(GamePaths.reimagined_dir(track) + "/props.glb")
	if props != null:
		for mi in props.find_children("*", "MeshInstance3D", true, false):
			var m := (mi as MeshInstance3D).mesh; _set_materials(m, str(mi.name)); lib[str(mi.name)] = m
		props.free()
	return lib


static func _tris(m: Mesh) -> int:
	var n := 0
	for s in m.get_surface_count(): n += (m as ArrayMesh).surface_get_array_index_len(s) / 3
	return n

static func _starts(n: String, list: Array) -> bool:
	return list.any(func(p: String) -> bool: return n.begins_with(p))

static func _glb(path: String) -> Node3D:
	if not FileAccess.file_exists(path): return null
	var doc := GLTFDocument.new(); var st := GLTFState.new()
	if doc.append_from_file(ProjectSettings.globalize_path(path), st, NO_COMPRESSION) != OK: return null
	return doc.generate_scene(st) as Node3D

## Plants, houses, lamps ... of one zone: a MultiMesh per piece and shape; shapes that get simpler
## early (LOD) or end soon (REACH) in cells (three quarters of that range wide), so that the change comes where it should (Godot measures from a MultiMesh's middle).
func _instances(parent: Node3D, zone: Dictionary, lib: Dictionary) -> void:
	for k: String in zone.get("pieces", {}):
		for shape: String in zone.pieces[k]:
			if not lib.has(shape): continue
			var all: Array = zone.pieces[k][shape]; counts.instances += all.size()
			var reach := 0.0; var two := lib.has(shape + "__far"); var c := change(shape); var plant := two and _starts(shape, PLANTS)
			for p: String in REACH:
				if shape.begins_with(p) and not shape.contains("_far"): reach = REACH[p]
			var by_cell := (two and c.y < LOD_NEAR) or (reach > 0.0 and reach < 420.0)
			var small := (reach > 0.0 and reach < 420.0) or _starts(shape, NOT_MIRRORED); var name := "%s_%s_%s" % [parent.name, k, shape]
			# in between, near and far dissolve into each other by every plant's own distance; the nodes' ranges only keep what
			# cannot be seen from being drawn: from the middle of the cell's box, wide enough never to cut into a dissolve
			var last := Vector2(1.0e8, 2.0e8) if reach <= 0.0 else Vector2(reach * 0.80, reach); var out := _span(c.y) if two else last; var begin := Vector2(-2.0, -1.0); var fine := lib.has(shape + "__mid")
			var cell := func(d: float) -> float: return clampf(d * 0.75, 50.0, 180.0) if by_cell else 0.0
			var add := func(mesh: String, tag: String, size: float, from: Vector2, to: Vector2, shadow: int) -> void:
				for q: Array in _cells(all, size):
					var n := _place(parent, _multimesh(lib[mesh], q[1], q[0]), q[0], name + tag); n.set_meta("version", tag); n.cast_shadow = shadow; _range(n, lib[mesh], from, to)
					if tag == "": n.set_meta("shape", shape)
					if small or shadow == SHADOW_ONLY: n.layers = RemasteredMaterial.DETAIL_LAYER
			var own := SHADOW_OFF if fine or _starts(shape, NO_SHADOW) else SHADOW_ON
			add.call(shape, "", cell.call(c.x if fine else (c.y if two else reach)), begin, _span(c.x) if fine else out, own)
			if fine:
				add.call(shape + "__mid", "_mid", cell.call(c.y), _span(c.x), out, SHADOW_OFF)
				add.call(shape + "__mid", "_shade", cell.call(c.y), begin, out, SHADOW_ONLY)
			if two: add.call(shape + "__far", "_far", cell.call(c.y), out, last, SHADOW_OFF)
			if plant: add.call(shape + "__sun", "_sun", cell.call(c.y), out, Vector2(SHADE - 20.0, SHADE), SHADOW_ONLY)
			if shape.begins_with("redwood_") and two:                    # what SDFGI sees of the grove (never drawn): whole, whatever the distance
				for q: Array in _cells(all, 180.0):
					var g := _place(parent, _multimesh(_gi_mesh(lib, shape), q[1], q[0]), q[0], name + "_gi"); g.set_meta("version", "_gi"); g.cast_shadow = SHADOW_OFF; g.visibility_range_begin = 1.0e6

const SHADOW_ON := GeometryInstance3D.SHADOW_CASTING_SETTING_ON
const SHADOW_OFF := GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
const SHADOW_ONLY := GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY

## A shape's distances: where it changes to "__mid" and where to "__far".
func change(shape: String) -> Vector2:
	var d := Vector2(0.0, LOD_NEAR)
	for p: String in LOD: if shape.begins_with(p): d.y = LOD[p]
	for p: String in FINE: if shape.begins_with(p): d.x = FINE[p]
	return d

static func _span(d: float) -> Vector2: return Vector2(d * 0.78, d * 1.06)

## The rows by cells of `size` m (0: all in one): [[their middle, rows], ...].
static func _cells(all: Array, size: float) -> Array:
	var cells := {}
	for r: Array in all:
		var c := Vector2i(floori(float(r[0]) / size), floori(float(r[2]) / size)) if size > 0.0 else Vector2i.ZERO
		if not cells.has(c): cells[c] = []
		cells[c].append(r)
	return cells.values().map(func(rows: Array) -> Array:
		var centre := Vector3.ZERO
		for r: Array in rows: centre += Vector3(r[0], r[1], r[2]) / rows.size()
		return [centre, rows])

func _gi_mesh(lib: Dictionary, shape: String) -> Mesh:
	if not lib.has(shape + "__gi"):
		var m: ArrayMesh = (lib[shape] as Mesh).duplicate()
		for s in m.get_surface_count(): m.surface_set_material(s, material((m.surface_get_material(s) as ShaderMaterial).resource_name))
		lib[shape + "__gi"] = m
	return lib[shape + "__gi"]

## What is drawn of a shape in one of its versions ("near", "mid", "far"): [[mesh, how it throws shadows], ...] (verify/reimagined_parity.gd).
func parts(lib: Dictionary, shape: String, v: String) -> Array:
	if v == "far": return [[lib[shape + "__far"], SHADOW_OFF], [lib[shape + "__sun"], SHADOW_ONLY]]
	if not lib.has(shape + "__mid"): return [[lib[shape], SHADOW_ON]]
	return [[lib[shape if v == "near" else shape + "__mid"], SHADOW_OFF], [lib[shape + "__mid"], SHADOW_ONLY]]

## The dissolves of a node (comes in between from.x and from.y m, goes between to.x and to.y) and the range it is drawn in.
func _range(n: MultiMeshInstance3D, m: Mesh, from: Vector2, to: Vector2) -> void:
	for s in m.get_surface_count(): (m.surface_get_material(s) as ShaderMaterial).set_shader_parameter("shade" if n.cast_shadow == SHADOW_ONLY else "fade", Vector4(from.x, from.y, to.x, to.y))
	if n.cast_shadow == SHADOW_ON:
		for s in m.get_surface_count(): (m.surface_get_material(s) as ShaderMaterial).set_shader_parameter("shade", Vector4(from.x, from.y, to.x, to.y))
	var mm := n.multimesh; var box := AABB(); var b := m.get_aabb()
	if str(n.name).contains("_sun"): b = AABB(Vector3(-b.size.x, 0.0, -b.size.x) * 0.5 - Vector3.ONE, Vector3(b.size.x, b.size.y * 1.4, b.size.x) + Vector3.ONE * 2.0)        # (its mesh lies in the card's frame)
	for i in mm.instance_count: var a := mm.get_instance_transform(i) * b; box = a if i == 0 else box.merge(a)
	# (cards turn towards the eye: they leave the box of their mesh)
	var turns := str(n.name).contains("_far") or str(n.name).contains("_sun"); n.custom_aabb = box.grow(b.get_longest_axis_size() * 1.3 if turns else 0.5)
	var r := 0.0
	for i in mm.instance_count: r = maxf(r, mm.get_instance_transform(i).origin.distance_to(box.get_center()))
	r += 2.0
	if from.x > 0.0: n.visibility_range_begin = maxf(from.x - r, 0.0)
	if to.y < 1.0e6: n.visibility_range_end = to.y + r

## Everything in its full version at any distance (verify/film.gd --filmfull: the picture the distance versions are held against).
func no_distance() -> void:
	for k: String in _mats: if k.contains("*"):
		for p in ["fade", "shade"]: (_mats[k] as ShaderMaterial).set_shader_parameter(p, Vector4(-2.0, -1.0, 1.0e8, 2.0e8))
	for n: Node in root.get_tree().get_nodes_in_group("reimagined_inst"):
		var g := n as MultiMeshInstance3D; var v: String = g.get_meta("version", "")
		if v in ["_far", "_sun", "_mid"]: g.visible = false
		elif v != "_gi": g.visibility_range_end = 0.0

func _place(parent: Node3D, mm: MultiMesh, at: Vector3, n: String) -> MultiMeshInstance3D:
	var mi := MultiMeshInstance3D.new(); mi.multimesh = mm; mi.name = n; mi.position = at; parent.add_child(mi); mi.add_to_group("reimagined_inst")
	return mi

static func _multimesh(m: Mesh, rows: Array, centre: Vector3) -> MultiMesh:
	var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D; mm.use_colors = true; mm.mesh = m; mm.instance_count = rows.size()
	for i in rows.size():
		var r: Array = rows[i]
		mm.set_instance_transform(i, Transform3D(Basis(Vector3.UP, r[3]).scaled_local(Vector3(r[4], r[5], r[4])), Vector3(r[0], r[1], r[2]) - centre))
		mm.set_instance_color(i, Color(r[6], r[7], r[8]))
	return mm

## What bounces light and keeps the sky out (Sdfgi._tag): land, road and one-off buildings but not the water and the far land,
## and the instanced houses and trunks in their near version.
const SOLID_INST := ["bung_", "ding_", "flat_", "shop_", "span_", "villa_", "coast_"]
func solid_nodes() -> Array[Node]:
	var out: Array[Node] = []
	if root == null: return out
	for n in root.find_children("*", "GeometryInstance3D", true, false):
		if n.is_in_group("reimagined"):
			if not str(n.name).contains("water") and str(n.get_parent().name) != far_zone: out.append(n)
		elif n.is_in_group("reimagined_inst") and (n.get_meta("version", "") == "_gi" or _starts(str(n.get_meta("shape", "")), SOLID_INST)): out.append(n)
	return out

## Their materials that give a weak light back in the voxels (gi_rest, Sdfgi._apply_rest): the shade of a grove or a lane is
## not black, although what surrounds it is dark.
func solid_materials() -> Array[Material]:
	var out: Array[Material] = []
	for k: String in _mats:
		if "gi_rest" in (_mats[k] as ShaderMaterial).shader.code: out.append(_mats[k])
	return out

# --- materials ---
## `shape`: a shape of the library gets materials of its own that dissolve with the distance (shaders/fade.gdshaderinc).
func _set_materials(m: Mesh, shape := "") -> void:
	for s in m.get_surface_count():
		var o := m.surface_get_material(s)
		var n := o.resource_name.get_slice(".", 0) if o != null else "rb_solid"
		m.surface_set_material(s, material(n, shape))

## A material by its name in the GLB: one of data/reimagined/surfaces.json, else the shader of that name.
func material(n: String, shape := "") -> ShaderMaterial:
	if shape != "":
		var key := n + "*" + shape
		if not _mats.has(key):
			var f: ShaderMaterial = material(n).duplicate(); f.resource_name = n; _mats[key] = f
			if not _faded.has(n): var sh := Shader.new(); sh.code = material(n).shader.code.replace("shader_type spatial;", "shader_type spatial;\n#define FADED"); _faded[n] = sh
			f.shader = _faded[n]; if n in ["rb_far", "rb_sunshade"]: _measure(f, shape)
		return _mats[key]
	if not _mats.has(n):
		if _surfaces.is_empty(): _surfaces = _json(GamePaths.REIMAGINED + "/surfaces.json"); _means = _json(GamePaths.REIMAGINED_ASSETS + "/sets.json")
		var key := n.trim_prefix("rb_"); var q: Dictionary = _surfaces.get(key, {}); var thing := key.begins_with("thing_")
		var m := ShaderMaterial.new(); m.shader = load(SHADERS + ("surface" if not q.is_empty() else ("thing" if thing else str(ALIAS.get(key, key)))) + ".gdshader"); m.resource_name = n
		if key == "corridor": var lit := Shader.new(); lit.code = TrackMaterial.with_road(m.shader.code, ASPHALT_ROUGH); m.shader = lit
		m.set_shader_parameter("noise_tex", noise()); _mats[n] = m
		if key == "flora": for k in ["diff", "nor"]: m.set_shader_parameter(k, _texture("flora", k))
		if key == "twigs": m.set_shader_parameter("diff", _texture("trees", "diff")); m.set_shader_parameter("cover", 0.20); m.set_shader_parameter("melt", 0.0); m.set_shader_parameter("shine", 0.12); m.set_shader_parameter("through", 0.60)
		if thing: _set_textures(m, "", key.trim_prefix("thing_"))
		if key == "print": m.set_shader_parameter("diff", _texture("prints", "diff"))
		if key == "cloth": m.set_shader_parameter("diff", _texture("banners", "diff"))
		if key == "sprig": for k in ["diff", "nor"]: m.set_shader_parameter(k, _texture("sprigs", k))
		if key == "far": for k in ["diff", "geo"]: m.set_shader_parameter(k, _texture("far", k))
		if key == "sunshade": m.set_shader_parameter("diff", _texture("far", "sun"))
		if not q.is_empty():
			_set_textures(m, "", str(q.set)); m.set_shader_parameter("grime_diff", _texture("grime", "diff"))
			for k in ["spots", "size", "tinted", "bump", "dirt", "rough", "spec", "through", "twice", "ao_map"]: if q.has(k): m.set_shader_parameter(k, float(q[k]))
			m.set_shader_parameter("mix_big", float(q.get("mix", 0.0)))
			if q.has("joints"): m.set_shader_parameter("joints", Vector2(q.joints[0], q.joints[1]))
		for k: String in SHADER_SETS.get(key, {}): _set_textures(m, k + "_", SHADER_SETS[key][k])
	return _mats[n]

## A far picture's measures and how it is lit (assets/reimagined/far: far.json, far_fit.json), into its material.
func _measure(m: ShaderMaterial, shape: String) -> void:
	if _far.is_empty(): _far = _json(GamePaths.REIMAGINED_ASSETS + "/far/far.json"); if _fit.is_empty(): _fit = _json(GamePaths.REIMAGINED_ASSETS + "/far/far_fit.json")
	var k: String = pictures.get(shape, shape.get_slice("__", 0)); var q: Dictionary = _far.get(k, {}); if q.is_empty(): return
	var e := deg_to_rad(float((table.get("look", {}) as Dictionary).get("sun_elev", 40.0))); var off := maxf(float(q.half) * cos(e) - float(q.sun[0]) * sin(e), 0.0) + 0.4       # so far towards the sun no part of the shadow's card sinks into the ground
	m.set_shader_parameter("off", off); m.set_shader_parameter("size", Vector4(q.half, maxf(q.low, 0.0), q.high, off)); var f: Array = _fit.get(k, [0.8, 0.8, 0.1, 0.6]); m.set_shader_parameter("fit", Vector4(f[0], f[1], f[2], f[3])); m.set_shader_parameter("cut", float(f[4]) if f.size() > 4 else 1.0)
	if f.size() > 6: m.set_shader_parameter("hue", Vector3(f[5], 1.0, f[6]))

## Towards the sun: the far pictures work out their light with it.
func set_sun_dir(d: Vector3) -> void:
	for k: String in _mats: if k.begins_with("rb_far"): (_mats[k] as ShaderMaterial).set_shader_parameter("sun_dir", d)

## The maps and the mean colour of a texture set as <prefix>diff / nor / arm / mean.
func _set_textures(m: ShaderMaterial, prefix: String, set_name: String) -> void:
	for k in ["diff", "nor", "arm"]: m.set_shader_parameter(prefix + k, _texture(set_name, k))
	var c: Array = _means.get(set_name, [0.5, 0.5, 0.5]); m.set_shader_parameter(prefix + "mean", Vector3(c[0], c[1], c[2]))

static func _texture(set_name: String, kind: String) -> Texture2D:
	var own := "%s/%s/%s_%s" % [GamePaths.REIMAGINED_ASSETS, set_name, set_name, kind]
	var dir := GamePaths.REMASTERED_ASSETS + "/" + set_name + "/"
	var there: Dictionary = {"diff": ["_diff_1k"], "nor": ["_nor_gl_1k"], "arm": ["_arm_1k", "_rough_1k"]}
	for p: String in [own + ".jpg", own + ".webp"] + (there.get(kind, []) as Array).map(func(t: String) -> String: return dir + set_name + t + ".jpg"):
		if ResourceLoader.exists(p): return load(p)
	return null

## Seamless noise, 256 texels: r, g, b = three independent fields (0 ... 1).
func noise() -> ImageTexture:
	if _noise == null:
		var im := Image.create_empty(256, 256, false, Image.FORMAT_RGB8); var ch: Array[Image] = []
		for k in 3:
			var f := FastNoiseLite.new(); f.seed = 11 + k; f.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH; f.frequency = 1.0 / 42.0; f.fractal_octaves = 5
			ch.append(f.get_seamless_image(256, 256))
		for y in 256:
			for x in 256: im.set_pixel(x, y, Color(ch[0].get_pixel(x, y).r, ch[1].get_pixel(x, y).r, ch[2].get_pixel(x, y).r))
		im.generate_mipmaps(); _noise = ImageTexture.create_from_image(im)
	return _noise

# --- sky and water ---
## The table's sky into the environment (false: nothing changed); the haze and the car's coat take its colours.
func apply_sky(env: Environment, sl: SceneLight) -> bool:
	if not active or root == null: return false
	var look: Dictionary = table.get("look", {}); var q: Dictionary = look.get("sky", {})
	var m := material("rb_sky")
	m.set_shader_parameter("horizon", Color(str(q.get("horizon", "#ccddee"))))
	for k in ["exposure", "saturation", "contrast", "haze", "deepen"]: if q.has(k): m.set_shader_parameter(k, float(q[k]))
	var pano := "%s/sky/%s" % [GamePaths.REMASTERED_ASSETS, q.get("hdri", "")]
	if ResourceLoader.exists(pano): m.set_shader_parameter("pano", load(pano))
	hdri_sun = (float(q.get("sun_u", 0.5)) - 0.5)
	if sky == null: sky = Sky.new(); sky.sky_material = m
	env.sky = sky
	var w: Dictionary = look.get("water", {}); var wm := material("rb_water")
	for k in ["deep", "mid", "shallow"]: wm.set_shader_parameter(k, Color(str(w.get(k, "#226688"))))
	wm.set_shader_parameter("foam", float(w.get("foam", 0.8))); wm.set_shader_parameter("horizon", Color(str(q.get("horizon", "#ccddee"))))
	sl.haze_auto_color = Color(str(q.get("horizon", "#ccddee")))
	CarMesh.sky_material = null; CarMesh.sky_top = Color(str(q.get("zenith", "#3366aa"))); CarMesh.sky_horizon = sl.haze_auto_color
	update_sun(sl)
	return true

## The sun's direction into the sky and the water (SceneLight.coat_sun_changed: also when its sliders move).
func update_sun(sl: SceneLight) -> void:
	if not active or sl == null or sl.sun == null: return
	var d := sl.sun.global_transform.basis.z.normalized()
	for n in ["rb_sky", "rb_water"]: material(n).set_shader_parameter("sun_dir", d)
	set_sun_dir(d)
	material("rb_sky").set_shader_parameter("yaw", hdri_sun - atan2(d.x, -d.z) / TAU)

func far_plane(other: float) -> float:
	return float(table.get("far_plane", other)) if active and root != null else other

# --- panel ---
## Panel tab "Track look", group "Reimagined track": the switch (default off, --reimagined); reloads the track.
func add_control(box: VBoxContainer, reload: Callable) -> void:
	_check = CheckBox.new(); _check.text = "Reimagined track (CL1, work in progress)"; _check.focus_mode = Control.FOCUS_NONE
	for k in ["font_color", "font_pressed_color", "font_hover_color", "font_hover_pressed_color"]: _check.add_theme_color_override(k, Color(1, 0.85, 0.3))
	_check.button_pressed = enabled
	_check.tooltip_text = "A completely new world around the same road (docs/REIMAGINED.md), instead of the original scenery or the Remastered look.\nNeeds the world built by tools/reimagined/build_world.py. Reloads the track. --reimagined"
	_check.toggled.connect(func(on: bool) -> void:
		enabled = on
		reload.call())
	box.add_child(_check)

## Off without a reload (the other look has just been switched on).
func switch_off() -> void:
	enabled = false
	if _check != null: _check.set_pressed_no_signal(false)
