## The Rebuilt look (Reloaded only, EXPERIMENTAL, docs/REBUILT.md): a third look of a track beside the classic one and
## Reimagined. A completely new world, made in Blender by tools/rebuilt/build_world.py from the course and the design
## table data/rebuilt/<T>.json, stands around the unchanged road. The original model stays loaded for everything that
## reads it (surfaces, particles, props of the race), but is not drawn. Physics, AI and sound know nothing of this.
## `--rebuilt` or the panel's "Rebuilt track"; excludes Reimagined. Standard textures only (the variants T / R and tracks
## without a rebuilt world stay as they are).
##
## main.gd keeps one instance (`rebuilt`): begin_track() before SceneLight.start_track, apply() after the props are
## collected, apply_sky() after the horizon picture.
class_name RebuiltWorld
extends RefCounted

## GLTFDocument import flag FORCE_DISABLE_MESH_COMPRESSION: the 16-bit positions Godot packs a mesh into are 4 mm apart in a
## piece of 290 m; the road and the land beside it would show cracks, and the road would leave the segment planes.
const NO_COMPRESSION := 64
const SHADERS := "res://src/rebuilt/shaders/"
## Texture sets of the shaders that are not a plain surface: shader -> name in the shader -> set.
const SHADER_SETS := {"flora": {}, "corridor": {"road": "asphalt", "slab": "slabs", "sand": "sand", "grit": "dry_ground_rocks", "conc": "concrete_wall_008", "lid": "manhole", "grate": "grate"},
	"terrain": {"grass": "lawn", "sand": "sand", "wet": "sand_wet", "rock": "marble_cliff_03", "dry": "ground037"}}
const LOD_NEAR := 330.0          # m from which a shape with a "__far" version is drawn as that
const LOD := {"oak": 130.0, "scrub": 60.0, "street_": 110.0, "sycamore": 130.0, "pepper": 120.0, "pine": 150.0, "cypress": 150.0, "gum": 170.0, "redwood": 75.0, "palm_": 150.0,
	"bung_": 170.0, "ding_": 200.0, "flat_": 200.0, "shop_": 170.0, "span_": 200.0, "villa_": 260.0, "coast_": 220.0}         # ... of some sooner
## Trees whose shadow is thrown by their far picture (4 triangles instead of a thousand leaf cards).
const CARD_SHADOW := ["oak", "street_", "sycamore", "pepper", "pine", "cypress", "gum", "redwood", "palm_"]
## What the car's paint does not need to reflect (ReimaginedMaterial.DETAIL_LAYER: its probe leaves that layer out).
const NOT_MIRRORED := ["scrub", "bed_", "hedge_", "straw_", "ice_", "fern", "dune_grass", "grass_edge", "agave", "shaft", "oak_far", "pine_far", "scrub_far"]
const SHADE := 200.0             # m up to which trees throw shadows (the sun's shadow map ends at 100)
## How far instanced shapes are drawn (m; by the start of their name, everything else: always).
const REACH := {"shaft": 260.0, "fern": 90.0, "straw_": 80.0, "dune_grass": 260.0, "ice_": 160.0, "agave": 200.0, "bench": 300.0, "post": 300.0, "rock_": 1800.0, "lamp": 700.0, "pole": 900.0, "guard_tower": 1400.0, "grass_edge": 60.0, "hedge_": 500.0,
	"bed_": 260.0, "planter": 600.0, "path_lamp": 450.0, "bin": 200.0, "bollard": 200.0, "beach_set": 900.0, "parasol_": 900.0, "towel_": 300.0, "table": 250.0, "crossing_sign": 400.0, "shelter": 600.0, "volleyball": 500.0, "flag_": 700.0,
	"hydrant": 200.0, "meter": 160.0, "news_": 200.0, "board_": 300.0, "picnic": 300.0, "scrub_": 900.0}
const NO_SHADOW := ["straw_", "grass_edge", "bed_", "fern", "ice_", "agave", "bin", "bollard", "crossing_sign", "volleyball", "sail_out", "oak_far", "pine_far", "scrub_far", "redwood_far", "shaft", "meter", "news_", "hydrant", "towel_", "dune_grass"]
const ALIAS := {"twigs": "flora", "far": "flora"}          # materials that share a shader

var enabled := false             # --rebuilt / the panel's "Rebuilt track"
var active := false              # the world of the current track is shown
var table := {}                  # data/rebuilt/<T>.json of the current track
var root: Node3D                 # everything drawn, under main's track_root
var counts := {"pieces": 0, "instances": 0, "triangles": 0}
var sky: Sky
var hdri_sun := 0.0              # where the sun stands in the sky's picture (turns from its middle)
var _mats := {}
var _noise: ImageTexture
var _surfaces := {}             # data/rebuilt/surfaces.json
var _means := {}                # mean colours of the texture sets
var _check: CheckBox

func _init() -> void:
	enabled = "--rebuilt" in OS.get_cmdline_user_args()

static func available(track: String) -> bool:
	return track != "" and FileAccess.file_exists(GamePaths.rebuilt_json(track)) and FileAccess.file_exists(GamePaths.rebuilt_dir(track) + "/world.json")

static func _json(path: String) -> Dictionary:
	var v: Variant = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null
	return v if v is Dictionary else {}

## Light, grade and film curve of the track's table over the track's own (SceneLight.look_scene, PostFx.tone).
func begin_track(track: String, variant: String, post: PostFx) -> void:
	active = enabled and variant == "" and available(track)
	root = null; table = {}
	if enabled and track != "" and not active and variant == "": print("Rebuilt: no rebuilt world for ", track, " (docs/REBUILT.md)")
	if not active: return
	table = _json(GamePaths.rebuilt_json(track))
	var look: Dictionary = table.get("look", {})
	var light: Dictionary = (look.get("light", {}) as Dictionary).duplicate()
	light["sun_elev"] = look.get("sun_elev", 40.0); light["sun_heading"] = look.get("sun_heading", 180.0)
	var f := ReimaginedMaterial.scene_fields(track, {"light": light, "grade": look.get("grade", {})})
	f["fog_zones"] = []
	SceneLight.look_scene[track] = f
	if post != null: post.tone = look.get("tone", {})

## Puts the world into `track_root`, hides `model`, and hands the replacements of the hittable signs over to main's
## `prop_meshes` / `prop_rest` (main lays them down when the car has hit them, as the original's).
func apply(track: String, road: TrackRoad, model: Node3D, track_root: Node3D, prop_meshes: Dictionary, prop_rest: Dictionary, prop_anim: Array) -> void:
	if not active: return
	var t0 := Time.get_ticks_msec()
	var dir := GamePaths.rebuilt_dir(track); var world := _json(dir + "/world.json")
	root = Node3D.new(); root.name = "rebuilt"; track_root.add_child(root)
	for k: String in ["crossings", "mouths"]:
		var at := PackedFloat32Array(); var l: Array = world.get(k, [])
		for i in 8: at.append(float(l[i]) if i < l.size() else -1e6)
		material("rb_corridor").set_shader_parameter(k, at)
	counts = {"pieces": 0, "instances": 0, "triangles": 0}
	model.visible = false
	prop_meshes.clear(); prop_rest.clear(); prop_anim.clear()
	var lib := {}
	var props := _glb(dir + "/props.glb")
	if props != null:
		for mi in props.find_children("*", "MeshInstance3D", true, false):
			var m := (mi as MeshInstance3D).mesh; _set_materials(m); lib[str(mi.name)] = m
		props.free()
	for z: String in (world.get("zones", []) as Array) + [str(world.get("far", ""))]:
		var g := _glb("%s/%s.glb" % [dir, z]) if z != "" else null
		if g == null: continue
		g.name = z; root.add_child(g)
		for mi: MeshInstance3D in g.find_children("*", "MeshInstance3D", true, false):
			_set_materials(mi.mesh); counts.pieces += 1; counts.triangles += _tris(mi.mesh)
			if str(mi.name).contains("water") or z == str(world.get("far", "")): mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.add_to_group("rebuilt")
		_instances(g, _json("%s/%s.json" % [dir, z]), lib)
	for h: Dictionary in world.get("hittables", []):
		var i := int(h.prop)
		if i >= road.prop_pos.size() or not lib.has(h.shape): continue
		var mi := MeshInstance3D.new(); mi.name = "hit_%d" % i; mi.mesh = lib[h.shape]
		mi.set_meta("reimagined_prop", true)          # drawn as a 3D model: no lamp-facing copy (car_lights.gd)
		root.add_child(mi); mi.global_transform = Transform3D(Basis(Vector3.UP, float(h.yaw)), road.prop_pos[i])
		prop_meshes[i] = [mi]; prop_rest[mi] = mi.global_transform
	print("Rebuilt: %s, %d meshes, %d triangles, %d instances, %d ms" % [track, counts.pieces, counts.triangles, counts.instances, Time.get_ticks_msec() - t0])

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
			var reach := 0.0; var lod := LOD_NEAR; var two := lib.has(shape + "__far")
			for p: String in REACH:
				if shape.begins_with(p) and not shape.contains("_far"): reach = REACH[p]
			var by_cell := false
			for p: String in LOD:
				if shape.begins_with(p): lod = LOD[p]; by_cell = two
			if reach > 0.0 and reach < 420.0: by_cell = true
			var cell := clampf((lod if two else reach) * 0.75, 50.0, 180.0); var small := (reach > 0.0 and reach < 420.0) or _starts(shape, NOT_MIRRORED); var card := two and _starts(shape, CARD_SHADOW)
			var cells := {}
			for r: Array in all:
				var c := Vector2i(floori(float(r[0]) / cell), floori(float(r[2]) / cell)) if by_cell else Vector2i.ZERO
				if not cells.has(c): cells[c] = []
				cells[c].append(r)
			for rows: Array in cells.values():
				var centre := Vector3.ZERO
				for r: Array in rows: centre += Vector3(r[0], r[1], r[2]) / rows.size()
				var near := _place(parent, _multimesh(lib[shape], rows, centre), centre, "%s_%s_%s" % [parent.name, k, shape])
				if card or _starts(shape, NO_SHADOW): near.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				near.visibility_range_end = lod if two else reach
				if small: near.layers = ReimaginedMaterial.DETAIL_LAYER
				if two:
					var far := _place(parent, _multimesh(lib[shape + "__far"], rows, centre), centre, near.name + "_far"); far.visibility_range_begin = lod; far.visibility_range_end = reach
					far.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					if small: far.layers = ReimaginedMaterial.DETAIL_LAYER
					if card:
						var shade := _place(parent, far.multimesh, centre, near.name + "_shade"); shade.visibility_range_end = SHADE; shade.layers = ReimaginedMaterial.DETAIL_LAYER
						shade.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY

func _place(parent: Node3D, mm: MultiMesh, at: Vector3, n: String) -> MultiMeshInstance3D:
	var mi := MultiMeshInstance3D.new(); mi.multimesh = mm; mi.name = n; mi.position = at; parent.add_child(mi); mi.add_to_group("rebuilt_inst")
	return mi

static func _multimesh(m: Mesh, rows: Array, centre: Vector3) -> MultiMesh:
	var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D; mm.use_colors = true; mm.mesh = m; mm.instance_count = rows.size()
	for i in rows.size():
		var r: Array = rows[i]
		mm.set_instance_transform(i, Transform3D(Basis(Vector3.UP, r[3]).scaled_local(Vector3(r[4], r[5], r[4])), Vector3(r[0], r[1], r[2]) - centre))
		mm.set_instance_color(i, Color(r[6], r[7], r[8]))
	return mm

# --- materials ---
func _set_materials(m: Mesh) -> void:
	for s in m.get_surface_count():
		var o := m.surface_get_material(s)
		var n := o.resource_name.get_slice(".", 0) if o != null else "rb_solid"
		m.surface_set_material(s, material(n))

## A material by its name in the GLB: one of data/rebuilt/surfaces.json, else the shader of that name.
func material(n: String) -> ShaderMaterial:
	if not _mats.has(n):
		if _surfaces.is_empty(): _surfaces = _json(GamePaths.REBUILT + "/surfaces.json"); _means = _json(GamePaths.REBUILT_ASSETS + "/sets.json")
		var key := n.trim_prefix("rb_"); var q: Dictionary = _surfaces.get(key, {})
		var m := ShaderMaterial.new(); m.shader = load(SHADERS + ("surface" if not q.is_empty() else str(ALIAS.get(key, key))) + ".gdshader"); m.resource_name = n
		m.set_shader_parameter("noise_tex", noise()); _mats[n] = m
		if key == "flora": for k in ["diff", "nor"]: m.set_shader_parameter(k, _texture("flora", k))
		if key == "twigs": m.set_shader_parameter("diff", _texture("trees", "diff")); m.set_shader_parameter("cover", 0.20); m.set_shader_parameter("melt", 0.0); m.set_shader_parameter("shine", 0.12); m.set_shader_parameter("through", 0.60)
		if key == "far": m.set_shader_parameter("diff", _texture("far", "diff")); m.set_shader_parameter("cover", 0.10); m.set_shader_parameter("melt", 0.0); m.set_shader_parameter("gust", 0.0); m.set_shader_parameter("shine", 0.05); m.set_shader_parameter("through", 0.15)
		if not q.is_empty():
			_set_textures(m, "", str(q.set))
			for k in ["spots", "size", "tinted", "bump", "dirt", "rough", "spec", "through", "twice", "ao_map"]: if q.has(k): m.set_shader_parameter(k, float(q[k]))
			m.set_shader_parameter("mix_big", float(q.get("mix", 0.0)))
			if q.has("joints"): m.set_shader_parameter("joints", Vector2(q.joints[0], q.joints[1]))
		for k: String in SHADER_SETS.get(key, {}): _set_textures(m, k + "_", SHADER_SETS[key][k])
	return _mats[n]

## The maps and the mean colour of a texture set as <prefix>diff / nor / arm / mean.
func _set_textures(m: ShaderMaterial, prefix: String, set_name: String) -> void:
	for k in ["diff", "nor", "arm"]: m.set_shader_parameter(prefix + k, _texture(set_name, k))
	var c: Array = _means.get(set_name, [0.5, 0.5, 0.5]); m.set_shader_parameter(prefix + "mean", Vector3(c[0], c[1], c[2]))

static func _texture(set_name: String, kind: String) -> Texture2D:
	var own := "%s/%s/%s_%s" % [GamePaths.REBUILT_ASSETS, set_name, set_name, kind]
	var dir := GamePaths.REIMAGINED_ASSETS + ("/props/palm/textures/" if set_name == "palm_tree_bark" else "/" + set_name + "/")
	var there: Dictionary = {"diff": ["_diff_1k"], "nor": ["_nor_gl_1k"], "arm": ["_arm_1k", "_rough_1k"]}
	for p: String in [own + ".jpg", own + ".webp"] + (there[kind] as Array).map(func(t: String) -> String: return dir + set_name + t + ".jpg"):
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
	var pano := "%s/sky/%s" % [GamePaths.REIMAGINED_ASSETS, q.get("hdri", "")]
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
	for n in ["rb_sky", "rb_water", "rb_shaft"]: material(n).set_shader_parameter("sun_dir", d)
	material("rb_sky").set_shader_parameter("yaw", hdri_sun - atan2(d.x, -d.z) / TAU)

func far_plane(other: float) -> float:
	return float(table.get("far_plane", other)) if active and root != null else other

# --- panel ---
## Panel tab "Reimagined", group "Rebuilt track": the switch (default off, --rebuilt); reloads the track.
func add_control(box: VBoxContainer, reload: Callable) -> void:
	_check = CheckBox.new(); _check.text = "Rebuilt track (CL1, work in progress)"; _check.focus_mode = Control.FOCUS_NONE
	for k in ["font_color", "font_pressed_color", "font_hover_color", "font_hover_pressed_color"]: _check.add_theme_color_override(k, Color(1, 0.85, 0.3))
	_check.button_pressed = enabled
	_check.tooltip_text = "A completely new world around the same road (docs/REBUILT.md), instead of the original scenery or the Reimagined look.\nNeeds the world built by tools/rebuilt/build_world.py. Reloads the track. --rebuilt"
	_check.toggled.connect(func(on: bool) -> void:
		enabled = on
		reload.call())
	box.add_child(_check)

## Off without a reload (the other look has just been switched on).
func switch_off() -> void:
	enabled = false
	if _check != null: _check.set_pressed_no_signal(false)
