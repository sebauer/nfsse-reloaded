extends SceneTree
# Sun shadows of the one-plane roadside bitmaps (TRI type 4; main.gd _add_sun_facing_shadow, _turn_sun_shadows, classes in
# data/lights/prop_shadows.json: "turn" = the copy faces the sun, "fixed" = it stays in the prop's plane).
#   Godot --headless --path . -s res://verify/prop_shadows.gd
#     1. every track in gamedata/tracks/: each type-4 material of the glb is listed exactly once (turn or fixed), and no
#        entry names a material the track does not use; no entry for an unknown track.
#     2. CY1 loaded in main.gd, at the scene's sun and after two moves of the "Sun elevation" / "Sun heading" sliders
#        and their reset: every type-4 prop has its copy; a fixed one lies exactly on the prop, a turned one stands
#        upright about the prop's centre line, its plane square to the sun's horizontal direction.
# Prints PASS / FAIL, exits 1 on a FAIL.
const TRACK := "CY1"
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
	var used := {}
	var re := RegEx.create_from_string("^prop_(\\d+)$")
	for nd: MeshInstance3D in glb.find_children("prop_*", "MeshInstance3D", true, false):
		var m := re.search(str(nd.name))
		if m == null or int(m.get_string(1)) >= road.prop_type.size() or road.prop_type[int(m.get_string(1))] != 4: continue
		used[nd.mesh.surface_get_material(0).resource_name] = true
	glb.free()
	var e := SceneLight.prop_shadow_classes(t)
	var listed := {}
	for k in ["turn", "fixed"]:
		for m in e.get(k, []): listed[m] = int(listed.get(m, 0)) + 1
	var missing := used.keys().filter(func(m: String) -> bool: return not listed.has(m))
	var unused := listed.keys().filter(func(m: String) -> bool: return not used.has(m))
	var twice := listed.keys().filter(func(m: String) -> bool: return listed[m] > 1)
	var good := not used.is_empty() and missing.is_empty() and unused.is_empty() and twice.is_empty()
	ok = ok and good
	print("%-4s %2d materials: %2d turn, %2d fixed %s" % [t, used.size(), e.get("turn", []).size(), e.get("fixed", []).size(),
		"ok" if good else "BAD missing %s unused %s twice %s" % [missing, unused, twice]])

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
				for a in v:
					if (g * a).distance_to(r * a) > 0.001: bad += 1; break
	var good: bool = bad == 0 and n.turn > 0 and n.fixed > 0
	ok = ok and good
	print("%s %s: %d turned copies face the sun, %d fixed on their prop, %d wrong %s" % [TRACK, what, n.turn, n.fixed, bad, "ok" if good else "BAD"])
