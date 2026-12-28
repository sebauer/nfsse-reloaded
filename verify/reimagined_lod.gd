extends SceneTree
# Reimagined: nothing pops and nothing is culled while it is on screen (docs/GRAPHICS.md "Reimagined", "Stable
# levels of detail"). The levels of a plant, of the scatter and of the grass hand over to each other by rules that
# must fit together; a mismatch shows as plants that vanish for a moment or jump. Checked on the loaded track:
#   Godot --headless --path . -s res://verify/reimagined_lod.gd -- --track=CL1 --reimagined
#   1. roadside plants (ReimaginedProps): model, coarser model and card dissolve into each other with the SAME distances
#      (the card's / coarser model's `fade_in` or `fade` = the finer level's `fade`), each node is drawn wherever one
#      of its pixels can show (its range covers the dissolve plus its own size), and the card's box holds the model
#      (the card turns in the shader: a box too small is culled at the picture's edge); a view atlas card
#      (ReimaginedProps.OCTA_SHADER) stands in the model's own frame, has its three maps and a threshold per mip level,
#      and the model's crown normals are at their far blend (what the atlas holds) where the dissolve starts;
#   2. scatter (ReimaginedScatter): every model square and card chunk has a box that holds all its instances at their
#      size, the models' range covers "near" from anywhere in the box, the cards reach FAR;
#   3. grass (ReimaginedGrass): every cell's versions share one box that holds all its patches with the blades' reach,
#      their ranges follow each other without gap or overlap from 0 to beyond RANGE, and at every distance the
#      version drawn holds every blade that stands anywhere in the cell (keep() at the cell's nearest point).
#   4. forest (ReimaginedForest): every node's box holds all its plants, a model node is drawn up to its plants' "near"
#      from anywhere in the box, the cards as far as the track's own meshes; model and card of a species dissolve
#      at the same distance and share the forest's shading (the same tint, both matte: the shaders' own lines).
# Prints PASS / FAIL.
var main: Node
var f := 0

func _initialize() -> void:
	var sc: PackedScene = load(ProjectSettings.get_setting("application/run/main_scene"))
	main = sc.instantiate()
	root.add_child(main)

func _radius(box: AABB) -> float:
	return box.size.length() * 0.5

func _world_box(gi: GeometryInstance3D) -> AABB:
	var local := gi.custom_aabb if gi.custom_aabb.size != Vector3.ZERO else gi.get_aabb()
	return gi.global_transform * local

func _process(_d: float) -> bool:
	f += 1
	if f < 20: return false
	var ok := true
	var road: TrackRoad = main.get("road")
	if road == null or not (main.get("reimagined") as ReimaginedMaterial).enabled:
		print("FAIL: needs -- --track=<T> --reimagined"); return true
	# 1. roadside plants
	var plants := 0; var bad_fade := 0; var bad_range := 0; var bad_box := 0; var with_lod := 0
	var atlas := 0; var bad_atlas := 0
	var stack: Array[Node] = [main.get("track_root")]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		stack.append_array(n.get_children())
		var far := n.get_node_or_null("reimagined_far") as MeshInstance3D
		var model := n.get_node_or_null("reimagined_prop") as MeshInstance3D
		if far == null or model == null: continue
		plants += 1
		var lod := n.get_node_or_null("reimagined_prop_lod") as MeshInstance3D
		var cf: Vector2 = (far.material_override as ShaderMaterial).get_shader_parameter("fade")
		var mf: Vector2 = (model.mesh.surface_get_material(0) as ShaderMaterial).get_shader_parameter("fade")
		var mbox := _world_box(model); var cbox := _world_box(far)
		if lod != null:
			with_lod += 1
			var lm := lod.mesh.surface_get_material(0) as ShaderMaterial
			if lm.get_shader_parameter("fade_in") != mf or lm.get_shader_parameter("fade") != cf: bad_fade += 1
			var lbox := _world_box(lod)
			if lod.visibility_range_end < cf.y + _radius(lbox) or lod.visibility_range_begin > maxf(mf.x - _radius(lbox), 0.0): bad_range += 1
		elif mf != cf: bad_fade += 1
		for s in model.mesh.get_surface_count():       # every surface of a model dissolves at the same distances
			if (model.mesh.surface_get_material(s) as ShaderMaterial).get_shader_parameter("fade") != mf: bad_fade += 1
		if model.visibility_range_end < mf.y + _radius(mbox): bad_range += 1
		if far.visibility_range_begin > maxf(cf.x - _radius(cbox), 0.0): bad_range += 1
		if not cbox.grow(0.01).encloses(mbox): bad_box += 1
		var cm := far.material_override as ShaderMaterial
		if "uniform sampler2D tex_n" in cm.shader.code:
			atlas += 1
			var lv: Variant = cm.get_shader_parameter("alpha_mip")
			var good := far.global_transform.is_equal_approx(model.global_transform) and lv is PackedFloat32Array and (lv as PackedFloat32Array).size() == 8
			for t in ["tex_a", "tex_n", "tex_m"]: good = good and cm.get_shader_parameter(t) is Texture2D
			if good:
				for x: float in lv: good = good and x > 0.0 and x < 1.0
			for s in model.mesh.get_surface_count():
				var pm := model.mesh.surface_get_material(s) as ShaderMaterial
				var ck: Variant = pm.get_shader_parameter("crown"); var cd: Variant = pm.get_shader_parameter("crown_dist")
				if ck is Vector2 and (ck as Vector2).y > 0.0 and (not cd is Vector2 or (cd as Vector2).y > cf.x + 0.01): good = false
			if not good: bad_atlas += 1
	print("  plants %d (%d with a coarser model, %d with a view atlas card): dissolve distances that do not match %d, ranges too short %d, card boxes too small %d, view atlas cards that do not fit their model %d" % [
		plants, with_lod, atlas, bad_fade, bad_range, bad_box, bad_atlas])
	ok = ok and plants > 0 and bad_fade == 0 and bad_range == 0 and bad_box == 0 and bad_atlas == 0
	# 2. scatter
	var sc_nodes := 0; var sc_out := 0; var sc_range := 0; var sc_inst := 0
	for n: Node in get_nodes_in_group("reimagined_scatter"):
		var mi := n as MultiMeshInstance3D
		var places: PackedVector3Array = mi.get_meta("places", PackedVector3Array())
		var box := mi.global_transform * mi.custom_aabb
		sc_nodes += 1; sc_inst += places.size()
		for p in places:
			if not box.has_point(p): sc_out += 1
		if mi.is_in_group("reimagined_scatter_far"):
			if mi.visibility_range_end < ReimaginedScatter.FAR + _radius(box) - 0.01 or mi.visibility_range_begin > 0.0: sc_range += 1
		elif mi.visibility_range_end < float(mi.get_meta("near", 0.0)) + _radius(box): sc_range += 1
	print("  scatter: %d nodes, %d instances, %d outside their node's box, %d ranges too short" % [sc_nodes, sc_inst, sc_out, sc_range])
	ok = ok and sc_nodes > 0 and sc_inst > 0 and sc_out == 0 and sc_range == 0
	# 3. grass
	var mg: ReimaginedGrass = main.get("reimagined_grass")
	var g_cells := 0; var g_box := 0; var g_out := 0; var g_gap := 0; var g_short := 0
	for cell: Array in mg.cell_list():
		var nodes: Array = cell[0]; var places: PackedVector3Array = cell[1]
		g_cells += 1
		var first := nodes[0] as MultiMeshInstance3D
		var box := first.global_transform * first.custom_aabb
		var centre := box.get_center()
		var reach := 0.0
		for p in places:
			# a blade's root lies within PATCH_R of its patch, its tip at most BLADE_H.y above the root (bent: sideways)
			var side := ReimaginedGrass.PATCH_R + ReimaginedGrass.BLADE_H.y - 0.001
			if p.x - side < box.position.x or p.x + side > box.end.x or p.z - side < box.position.z or p.z + side > box.end.z \
					or p.y - ReimaginedGrass.PATCH_R * 0.5 < box.position.y or p.y + ReimaginedGrass.BLADE_H.y > box.end.y: g_out += 1
			reach = maxf(reach, p.distance_to(centre) + ReimaginedGrass.PATCH_R)
		var at := 0.0
		for k in nodes.size():
			var mi := nodes[k] as MultiMeshInstance3D
			if mi.custom_aabb != first.custom_aabb or mi.global_transform != first.global_transform: g_box += 1
			if absf(mi.visibility_range_begin - at) > 1e-4: g_gap += 1
			at = mi.visibility_range_end
			# the version drawn from here on must hold every blade standing anywhere in the cell
			if ReimaginedGrass.keep(maxf(mi.visibility_range_begin - reach, 0.0)) > float(ReimaginedGrass.LODS[k][0]) + 1e-6 and k > 0: g_short += 1
		if at < ReimaginedGrass.RANGE + reach: g_gap += 1
	print("  grass: %d cells (%d patches): versions with different boxes %d, patches outside the box %d, gaps or overlaps of the ranges %d, versions drawn too near %d" % [
		g_cells, mg.patches, g_box, g_out, g_gap, g_short])
	ok = ok and g_cells > 0 and g_box == 0 and g_out == 0 and g_gap == 0 and g_short == 0
	# 4. forest
	var f_nodes := 0; var f_inst := 0; var f_out := 0; var f_range := 0
	for n: Node in get_nodes_in_group("reimagined_forest"):
		var mi := n as MultiMeshInstance3D
		var places: PackedVector3Array = mi.get_meta("places", PackedVector3Array())
		var box := mi.global_transform * mi.custom_aabb
		f_nodes += 1; f_inst += places.size()
		if places.size() != mi.multimesh.instance_count: f_out += 1
		for p in places:
			if not box.grow(0.01).has_point(p): f_out += 1
		if mi.is_in_group("reimagined_forest_far"):
			if mi.visibility_range_end < ReimaginedHorizon.TRACK_FAR + _radius(box) - 0.01 or mi.visibility_range_begin > 0.0: f_range += 1
		elif mi.visibility_range_end < float(mi.get_meta("near", 0.0)) + _radius(box) or mi.visibility_range_begin > 0.0: f_range += 1
	var mf: ReimaginedForest = main.get("reimagined_forest")
	var f_mat := 0; var f_pairs := 0
	for key: String in mf._mats:
		if not key.ends_with(" card"): continue
		var card: ShaderMaterial = mf._mats[key]
		var mesh: Mesh = mf._meshes.get(key.trim_suffix(" card"))
		if mesh == null: continue
		f_pairs += 1
		for s in mesh.get_surface_count():
			var m := mesh.surface_get_material(s) as ShaderMaterial
			if m.get_shader_parameter("fade") != card.get_shader_parameter("fade") or m.get_shader_parameter("tint") != card.get_shader_parameter("tint"): f_mat += 1
			for line: String in ["ROUGHNESS = 1.0; SPECULAR = 0.0", "shadows_disabled", "plant_normal("]:
				if not line in m.shader.code or not line in card.shader.code: f_mat += 1
	print("  forest: %d nodes, %d plants in them, %d outside their node's box, %d ranges too short; %d species as model and card, %d differences in dissolve or shading" % [
		f_nodes, f_inst, f_out, f_range, f_pairs, f_mat])
	ok = ok and f_nodes > 0 and f_inst > 0 and f_out == 0 and f_range == 0 and f_pairs > 0 and f_mat == 0
	print("PASS" if ok else "FAIL")
	return true
