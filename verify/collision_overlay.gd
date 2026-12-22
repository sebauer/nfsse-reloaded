extends SceneTree
# Overlay check of toolkit/nfsse/collision_glb.py: loads the converter's track glb and gamedata/analysis/<T>_collision.glb the same
# way (no extra transform: both are in the converter's frame), puts a camera above a segment and saves a
# screenshot. Windowed (needs a renderer):
#   Godot --path . -s res://verify/collision_overlay.gd -- --track=TR4 --seg=713 [--height=60] [--out=gamedata/analysis/x.png]
func _init() -> void:
	var t := "TR4"; var seg := 713; var hgt := 60.0; var out := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--track="): t = a.substr(8)
		if a.begins_with("--seg="): seg = int(a.substr(6))
		if a.begins_with("--height="): hgt = float(a.substr(9))
		if a.begins_with("--out="): out = a.substr(6)
	if out == "": out = GamePaths.ANALYSIS + "/%s_%d_overlay.png" % [t, seg]
	var root3 := Node3D.new(); root.add_child(root3)
	for path in [GamePaths.track_glb(t), ProjectSettings.globalize_path(GamePaths.ANALYSIS + "/%s_collision.glb" % t)]:
		var doc := GLTFDocument.new(); var st := GLTFState.new()
		if doc.append_from_file(path, st) != OK: print("cannot load ", path); quit(1); return
		root3.add_child(doc.generate_scene(st))
	var road := TrackRoad.load_json(GamePaths.road_json(t))
	# Reloaded (x, y, z) = (-TRI x, y, TRI z); the glb frame is (-TRI z, y, -TRI x) = (-z, y, x) of Reloaded
	var p := road.pos[road.node(seg)]
	var target := Vector3(-p.z, p.y, p.x)
	var cam := Camera3D.new(); root3.add_child(cam)
	var eye := target + Vector3(0, hgt, 0.01)
	cam.transform = Transform3D(Basis.looking_at(target - eye, Vector3.FORWARD), eye)
	cam.current = true; cam.far = 4000.0
	var sun := DirectionalLight3D.new(); sun.rotation_degrees = Vector3(-60, 30, 0); root3.add_child(sun)
	var env := WorldEnvironment.new(); env.environment = Environment.new()
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.7, 0.7, 0.7); root3.add_child(env)
	for i in 8: await process_frame
	var img := root.get_texture().get_image()
	img.save_png(out)
	print("saved ", ProjectSettings.globalize_path(out))
	quit()
