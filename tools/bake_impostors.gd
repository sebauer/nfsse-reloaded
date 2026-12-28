extends SceneTree
# Bakes the far pictures of Reimagined's plant models (reimagined_props.gd, docs/GRAPHICS.md "Reimagined"). Needs a
# window (it renders); Python with numpy and Pillow for the atlases (tools/pack_impostors.py):
#   Godot --path . -s res://tools/bake_impostors.gd [-- --only=<model>,<model> --front | --octa --py=<python>]
# Two kinds, per model of data/reimagined/sets.json "models" (all of them, or --only; --front / --octa: one kind only):
#   1. the front card, <model file>_impostor.png: the model seen from the front, 512 x 512 with alpha, lit softly
#      from the front and above (IMPOSTOR_SHADER, and the forest's and the far woods' cards). The picture is a square
#      of ReimaginedProps.IMPOSTOR_K x the model's biggest extent, centred on the point the model stands on, its lower
#      edge at the ground.
#   2. the view atlas of a model with an "octa" entry ({"grid": views per side, "frame": pixels per view}), for
#      ReimaginedProps.OCTA_SHADER: grid x grid views from the upper half of the directions around the model (a
#      hemi-octahedral map: the atlas' border is the horizon, its centre the view from above), each a square of
#      IMPOSTOR_K x the model's bounding sphere, seen by a parallel camera. Not lit: per view the model's own
#      material is drawn three times, with what the light needs later:
#        colour  the albedo (maps x tint) and the cut-out's coverage as alpha;
#        normal  the normal the model's material lights with (crown normals at their far blend, normal maps), in
#                model space;
#        data    the depth (towards the camera, from the plane through the sphere's centre), leaf or wood (light
#                through the leaf, sheen), roughness.
#      tools/pack_impostors.py makes <model file>_octa_a.webp (colour + alpha), _octa_n.webp (normal + depth),
#      _octa_m.webp (leaf, roughness; half size) and _octa.json (the sphere, and the alpha threshold per mip level
#      that keeps the crown's coverage) from them.
# Run it again after changing a model, its textures, its tint, the crown normals' far blend or "centre" / "sink".
const SIZE := 512
# The atlas' views are drawn at their own size, without anti-aliasing: a texel is one leaf or one gap, with that
# leaf's colour and normal, as a pixel of the model is. (Drawn bigger and shrunk, 2 x with MSAA 8x, every texel
# was the mean of what lies in it: a soft alpha that the card's cut turned into closed patches, and one even
# colour and normal per patch; the crown lost its leaves' play of light and its holes. Tried first, 2026-12-18.)
# "super" in a model's "octa" entry: its views are drawn that many times bigger and shrunk (still no MSAA). For a
# plant of thin single parts before the sky (the palm's fronds: narrower than a texel), which single texels
# would turn into dotted lines.
const SUPER := 1
const OCTA_MSAA := Viewport.MSAA_DISABLED
var o_super := 1
const PASSES := ["a", "n", "d"]
var reimagined := ReimaginedMaterial.new()
var props := ReimaginedProps.new()
var names: Array = []
var at := -1
var wait := 0
var vp: SubViewport
var holder: Node3D
var cam: Camera3D
var front := true
var octa := true
var py := "python"
# the atlas bake
var ovp: Array[SubViewport] = []
var ocam: Array[Camera3D] = []
var ohold: Array[Node3D] = []
var view := -1                  # the view being drawn (-1: the front card's turn)
var o_grid := 0
var o_frame := 0
var o_centre := Vector3.ZERO
var o_radius := 1.0
var o_dir := ""

func _initialize() -> void:
	var only := PackedStringArray()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only="): only = a.substr(7).split(",", false)
		if a == "--front": octa = false
		if a == "--octa": front = false
		if a.begins_with("--py="): py = a.substr(5)
	for k: String in (reimagined.sets().get("models", {}) as Dictionary):
		if not k.begins_with("_") and (only.is_empty() or k in only): names.append(k)
	vp = _viewport(SIZE, 0.75, Viewport.MSAA_8X)
	var sun := DirectionalLight3D.new(); sun.rotation_degrees = Vector3(-55, 20, 0); sun.light_energy = 0.55
	sun.shadow_enabled = true; vp.add_child(sun)
	cam = Camera3D.new(); cam.projection = Camera3D.PROJECTION_ORTHOGONAL; vp.add_child(cam)
	holder = Node3D.new(); vp.add_child(holder)

func _viewport(size: int, ambient: float, msaa: Viewport.MSAA) -> SubViewport:
	var v := SubViewport.new(); v.size = Vector2i(size, size); v.transparent_bg = true; v.own_world_3d = true
	v.render_target_update_mode = SubViewport.UPDATE_ALWAYS; v.msaa_3d = msaa
	root.add_child(v)
	var env := Environment.new(); env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR; env.ambient_light_color = Color.WHITE
	env.ambient_light_energy = ambient; env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	var we := WorldEnvironment.new(); we.environment = env; v.add_child(we)
	return v

func _process(_d: float) -> bool:
	wait -= 1
	if wait > 0: return false
	if view >= 0: return _octa_step()
	if at >= 0 and front:
		var img := vp.get_texture().get_image()
		var info: Dictionary = reimagined.sets().models[names[at]]
		var path := "%s/%s" % [ReimaginedMaterial.ASSET_DIR, str(info.file).get_basename() + "_impostor.png"]
		img.save_png(ProjectSettings.globalize_path(path))
		print("baked ", path)
	if at >= 0 and octa and (reimagined.sets().models[names[at]] as Dictionary).has("octa"):
		_octa_start()
		return false
	return _next()

func _next() -> bool:
	at += 1
	if at >= names.size(): return true
	for c in holder.get_children(): c.queue_free()
	var m := props.model_mesh(reimagined, names[at])
	if m.is_empty(): return false
	var box: AABB = m[1]; var info: Dictionary = m[2]
	var mi := MeshInstance3D.new(); mi.mesh = m[0]; holder.add_child(mi)
	var centre := Vector3(box.get_center().x, 0.0, box.get_center().z) * float(info.get("centre", 0.0))
	mi.position = -centre - Vector3(0, float(info.get("sink", 0.0)), 0)
	var l := ReimaginedProps.IMPOSTOR_K * maxf(box.size.x, maxf(box.size.z, box.end.y))
	cam.size = l; cam.position = Vector3(0, l * 0.5, l * 2.0); cam.near = 0.1; cam.far = l * 5.0
	wait = 6
	return false

# --- the view atlas ---

## The model's material `pm` (ReimaginedProps.PLANT_SHADER) drawing one of PASSES instead of a lit surface.
func _pass_material(pm: ShaderMaterial, pass_name: String) -> ShaderMaterial:
	var code := pm.shader.code
	var end := "\tBACKLIGHT = backlight;\n}"
	assert(code.count(end) == 1, "PLANT_SHADER's last lines changed: fit tools/bake_impostors.gd")
	var head := "uniform float bake_d = 1.0;\nuniform float bake_r = 1.0;\nuniform float bake_leaf = 0.0;\nvoid fragment() {"
	code = code.replace("void fragment() {", head)
	match pass_name:
		"a": code = code.replace(end, "\tEMISSION = ALBEDO; ALBEDO = vec3(0.0); SPECULAR = 0.0; BACKLIGHT = vec3(0.0);\n}")
		"n": code = code.replace(end, "\tALBEDO = vec3(1.0); SPECULAR = 0.0; BACKLIGHT = vec3(0.0);\n}\n"
			+ "void light() {\n\tDIFFUSE_LIGHT = (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz * 0.5 + 0.5; SPECULAR_LIGHT = vec3(0.0);\n}")
		_: code = code.replace(end, "\tEMISSION = vec3(0.5 + 0.5 * (VERTEX.z + bake_d) / bake_r, bake_leaf, ROUGHNESS);\n"
			+ "\tALBEDO = vec3(0.0); SPECULAR = 0.0; BACKLIGHT = vec3(0.0);\n}")
	var sh := Shader.new(); sh.code = code
	var m := pm.duplicate() as ShaderMaterial
	m.shader = sh
	var bl: Variant = pm.get_shader_parameter("backlight")
	m.set_shader_parameter("bake_leaf", 1.0 if bl is Vector3 and (bl as Vector3).length() > 0.0 else 0.0)
	return m

func _octa_start() -> void:
	var name: String = names[at]
	var m := props.model_mesh(reimagined, name)
	var info: Dictionary = m[2]
	var o: Dictionary = info.octa
	o_grid = int(o.get("grid", 8)); o_frame = int(o.get("frame", 256)); o_super = int(o.get("super", SUPER))
	var mesh: Mesh = m[0]
	var box: AABB = m[1]
	o_centre = box.get_center()
	o_radius = 0.0
	for s in mesh.get_surface_count():
		for v: Vector3 in (mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX] as PackedVector3Array):
			o_radius = maxf(o_radius, v.distance_to(o_centre))
	if ovp.is_empty():
		for i in PASSES.size():
			var v := _viewport(1, 0.0, OCTA_MSAA)
			v.use_hdr_2d = true                       # linear numbers out (no sRGB curve on normals and depth)
			if PASSES[i] == "n":
				var sun := DirectionalLight3D.new(); sun.light_energy = 1.0; v.add_child(sun)
			var c := Camera3D.new(); c.projection = Camera3D.PROJECTION_ORTHOGONAL; v.add_child(c)
			var h := Node3D.new(); v.add_child(h)
			ovp.append(v); ocam.append(c); ohold.append(h)
	var side := ReimaginedProps.IMPOSTOR_K * o_radius
	for i in PASSES.size():
		ovp[i].size = Vector2i(o_frame * o_super, o_frame * o_super)
		for c in ohold[i].get_children(): c.queue_free()
		var mi := MeshInstance3D.new(); mi.mesh = mesh; ohold[i].add_child(mi)
		for s in mesh.get_surface_count():
			var pm := _pass_material(mesh.surface_get_material(s) as ShaderMaterial, PASSES[i])
			pm.set_shader_parameter("bake_d", 3.0 * o_radius); pm.set_shader_parameter("bake_r", side)
			mi.set_surface_override_material(s, pm)
		ocam[i].size = 2.0 * side; ocam[i].near = 0.05; ocam[i].far = 6.0 * o_radius
	o_dir = ProjectSettings.globalize_path("user://impostor_bake/" + name)
	DirAccess.make_dir_recursive_absolute(o_dir)
	view = 0
	_octa_aim()
	wait = 12

## The direction of view `i` (ReimaginedProps.OCTA_SHADER's `octa_dir`: the same map) and the camera on it.
func _octa_aim() -> void:
	var e := Vector2(view % o_grid, view / o_grid) / float(o_grid - 1)
	var d := ReimaginedProps.octa_dir(e)
	var right := Vector3.RIGHT if absf(d.y) > 0.999 else Vector3.UP.cross(d).normalized()
	var up := d.cross(right)
	for c in ocam: c.global_transform = Transform3D(Basis(right, up, d), o_centre + d * 3.0 * o_radius)

func _octa_step() -> bool:
	for i in PASSES.size():
		var img := ovp[i].get_texture().get_image()
		img.convert(Image.FORMAT_RGBAH)
		var fa := FileAccess.open("%s/%s_%03d.raw" % [o_dir, PASSES[i], view], FileAccess.WRITE)
		fa.store_buffer(img.get_data()); fa.close()
	view += 1
	if view < o_grid * o_grid:
		_octa_aim(); wait = 3
		return false
	view = -1
	var info: Dictionary = reimagined.sets().models[names[at]]
	var base := ProjectSettings.globalize_path("%s/%s" % [ReimaginedMaterial.ASSET_DIR, str(info.file).get_basename() + "_octa"])
	var meta := {"grid": o_grid, "frame": o_frame, "super": o_super, "plain": OCTA_MSAA == Viewport.MSAA_DISABLED, "centre": [o_centre.x, o_centre.y, o_centre.z],
		"radius": o_radius, "k": ReimaginedProps.IMPOSTOR_K, "out": base}
	var fm := FileAccess.open(o_dir + "/meta.json", FileAccess.WRITE); fm.store_string(JSON.stringify(meta)); fm.close()
	var out := []
	var code := OS.execute(py, [ProjectSettings.globalize_path("res://tools/pack_impostors.py"), o_dir], out, true)
	for s: String in out: print(s.strip_edges())
	print("baked %s_*.webp (%d)" % [base, code])
	return _next()
