extends SceneTree
# Sun shadows of the one-plane roadside bitmaps (TRI type 4; main.gd _add_sun_facing_shadow, _turn_sun_shadows, classes in
# data/lights/prop_shadows.json: "turn" = the copy faces the sun, "fixed" = it stays in the prop's plane, with a body of the
# listed depth, src/track/prop_shadow_body.gd).
#   Godot --headless --path . -s res://verify/prop_shadows.gd
#     1. every track in gamedata/tracks/: each type-4 material of the glb is listed exactly once (turn or fixed), and no
#        entry names a material the track does not use; each fixed one has a depth >= 0. For every depth > 0 the shadow
#        mesh is built: it holds the plane, and a body that is not empty, exactly as deep as listed (half to each side), whose
#        boxes cover only opaque texels of the picture and at least MIN_COVER of them, UVs on an opaque texel. Prints
#        the triangles all shadow copies of the track add.
#     2. CY1 loaded in main.gd, at the scene's sun and after two moves of the "Sun elevation" / "Sun heading" sliders
#        and their reset: every type-4 prop has its copy; a fixed one lies exactly on the prop, a turned one stands
#        upright about the prop's centre line, its plane square to the sun's horizontal direction.
# Prints PASS / FAIL, exits 1 on a FAIL.
const TRACK := "CY1"
const MIN_COVER := 0.7
var main: Node
var f := 0
var ok := true

func _initialize() -> void:
	main = (load(ProjectSettings.get_setting("application/run/main_scene")) as PackedScene).instantiate()
	root.add_child(main)

func _process(_d: float) -> bool:
	f += 1
	if f < 3: return false
	var names: Array[String] = main.get("track_names")
	for t in names: _classes(t)
	var js: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(GamePaths.PROP_SHADOWS))
	for t: String in js.tracks:
		if not t in names: print("%-4s in the table, not in gamedata/tracks/ (not checked)" % t)
	if names.find(TRACK) < 0: ok = false; print("no track ", TRACK)
	else:
		main.call("_on_track_selected", names.find(TRACK) + 1)
		var sl: SceneLight = main.get("scene_light")
		_copies(sl, "scene sun")
		for p: Vector2 in [Vector2(20, 40), Vector2(55, 200)]:
			sl.sun_elev_slider.value = p.x; sl.sun_heading_slider.value = p.y      # as the user drags them
			_copies(sl, "sun %.0f / %.0f" % [p.x, p.y])
		sl.reset_sun(); sl.apply()
		_copies(sl, "reset")
	print("prop_shadows: ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)
	return true

func _classes(t: String) -> void:
	var road := TrackRoad.load_json(GamePaths.road_json(t))
	var glb: Node = (load(GamePaths.track_glb(t)) as PackedScene).instantiate()
	var used := {}      # material -> [a prop of each size]
	var place := {}; var tris := 0; var worst := 1.0; var bodies := 0; var bad_body := []
	var depths := SceneLight.prop_shadow_depths(t); var maker := PropShadowBody.new()
	root.add_child(glb)
	var re := RegEx.create_from_string("^prop_(\\d+)$")
	for nd: MeshInstance3D in glb.find_children("prop_*", "MeshInstance3D", true, false):
		var m := re.search(str(nd.name))
		if m == null or int(m.get_string(1)) >= road.prop_type.size() or road.prop_type[int(m.get_string(1))] != 4: continue
		var name: String = nd.mesh.surface_get_material(0).resource_name
		used[name] = true
		if float(depths.get(name, 0.0)) <= 0.0: tris += 2; continue
		var b := maker.build(nd, float(depths[name]))
		if b.is_empty(): bad_body.append(name + " none"); continue
		var mesh: Mesh = b[0]
		if not place.has(mesh):
			place[mesh] = mesh.surface_get_array_index_len(0) / 3; bodies += 1
			var c := _body(nd, mesh, b[1], float(depths[name]))
			if c < MIN_COVER: bad_body.append("%s %.2f" % [name, c])
			worst = minf(worst, c)
		tris += place[mesh]
	glb.free()
	var e := SceneLight.prop_shadow_classes(t)
	var listed := {}
	for k in ["turn", "fixed"]:
		for m in e.get(k, []): listed[m] = int(listed.get(m, 0)) + 1
	var missing := used.keys().filter(func(m: String) -> bool: return not listed.has(m))
	var unused := listed.keys().filter(func(m: String) -> bool: return not used.has(m))
	var twice := listed.keys().filter(func(m: String) -> bool: return listed[m] > 1)
	for m in depths:
		if not (depths[m] is float or depths[m] is int) or float(depths[m]) < 0.0: bad_body.append(m + " depth")
	var good := bad_body.is_empty() and not used.is_empty() and missing.is_empty() and unused.is_empty() and twice.is_empty()
	ok = ok and good
	print("%-4s %2d materials: %2d turn, %2d fixed; %2d bodies cover >= %.2f, %6d triangles in the fixed copies %s" % [t, used.size(),
		e.get("turn", []).size(), depths.size(), bodies, worst, tris,
		"ok" if good else "BAD missing %s unused %s twice %s bodies %s" % [missing, unused, twice, bad_body]])

## Share of the picture's opaque texels the body's boxes cover, -1 if the mesh breaks a rule (see the header).
func _body(mi: MeshInstance3D, mesh: Mesh, x: Transform3D, depth: float) -> float:
	var arr := mesh.surface_get_arrays(0)
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]; var uv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
	var pv: PackedVector3Array = mi.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	for p in pv:                                                   # the plane: its corners are the mesh's first quad
		var hit := false
		for k in 4: hit = hit or (x * v[k]).distance_to(mi.global_transform * p) < 0.005
		if not hit: return -1.0
	var bm := mi.mesh.surface_get_material(0) as BaseMaterial3D
	var img := bm.albedo_texture.get_image().duplicate() as Image
	if img.is_compressed(): img.decompress()
	var iw := img.get_width(); var ih := img.get_height()
	var w := v[1].x; var h := -v[2].y
	if v.size() <= 4 or (v.size() - 4) % 24 != 0: return -1.0
	var covered := {}
	for b in range(4, v.size(), 24):
		var lo := v[b]; var hi := v[b]
		for k in range(b, b + 24):
			lo = lo.min(v[k]); hi = hi.max(v[k])
			if img.get_pixelv(Vector2i(uv[k] * Vector2(iw, ih))).a <= 0.5: return -1.0
		if absf(lo.z + depth / 2.0) > 1e-4 or absf(hi.z - depth / 2.0) > 1e-4: return -1.0
		for px in range(floori(lo.x / w * iw + 0.01), ceili(hi.x / w * iw - 0.01)):
			for py in range(floori(-hi.y / h * ih + 0.01), ceili(-lo.y / h * ih - 0.01)):
				if px < 0 or py < 0 or px >= iw or py >= ih or img.get_pixel(px, py).a <= 0.5: return -1.0
				covered[py * iw + px] = true
	var full := 0
	for py in ih:
		for px in iw: full += int(img.get_pixel(px, py).a > 0.5)
	return float(covered.size()) / full

func _copies(sl: SceneLight, what: String) -> void:
	var road: TrackRoad = main.get("road")
	var meshes: Dictionary = main.get("prop_meshes"); var turned: Dictionary = SceneLight.turned_prop_shadows(TRACK)
	var l := sl.sun.global_transform.basis.z; l.y = 0.0; l = l.normalized()
	var n := {"turn": 0, "fixed": 0}; var bad := 0
	for i: int in meshes:
		if road.prop_type[i] != 4: continue
		for mi: MeshInstance3D in meshes[i]:
			var c := mi.get_node_or_null("sun_shadow") as MeshInstance3D
			if c == null: bad += 1; continue
			var g := c.global_transform; var r := mi.global_transform
			var v: PackedVector3Array = mi.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
			if turned.has(mi.mesh.surface_get_material(0).resource_name):
				n.turn += 1
				var shift := Vector3.ZERO; var out := 0.0; var up := 0.0
				for a in v:
					shift += (g * a - r * a) / v.size()
					up = maxf(up, absf((g * a).y - (r * a).y))              # upright: every corner keeps its height
					out = maxf(out, absf((g * a - g * v[0]).dot(l)))        # no extent along the sun's direction
				if shift.length() > 0.01 or up > 0.01 or out > 0.01: bad += 1
			else:
				n.fixed += 1
				var s: PackedVector3Array = c.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]    # its first quad = the plane
				for a in v:
					var hit := false
					for k in 4: hit = hit or (g * s[k]).distance_to(r * a) < 0.005
					if not hit: bad += 1; break
	var good: bool = bad == 0 and n.turn > 0 and n.fixed > 0
	ok = ok and good
	print("%s %s: %d turned copies face the sun, %d fixed on their prop, %d wrong %s" % [TRACK, what, n.turn, n.fixed, bad, "ok" if good else "BAD"])
