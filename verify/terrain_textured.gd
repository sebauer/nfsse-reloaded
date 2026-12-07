extends SceneTree
# Every terrain strip and fence of every track glb has a textured material (the strips the game does not draw are
# left out by toolkit track_glb.py; before, the converter's glb drew them white), and the strips of
# tracks/<T>/<T>_intrusions.json exist and are hidden at the far road they cover (TrackIntrusions; CL3: shown at
# node 1455, hidden at 1320 for the chunks 362-365, and the other way round for 324-336).
#   Godot --headless --path . -s res://verify/terrain_textured.gd
const TRACKS := ["AL1", "AL2", "AL22", "AL3", "CL1", "CL2", "CL3", "CY1", "CY2", "CY3",
	"TR1", "TR2", "TR3", "TR4", "TR5", "TR6", "TR7"]

func _initialize() -> void:
	var ok := true
	var tracks := 0
	for t: String in TRACKS:
		var path := "res://tracks/%s/%s.glb" % [t, t]
		if not ResourceLoader.exists(path): continue
		tracks += 1
		var model := (load(path) as PackedScene).instantiate()
		var n := 0; var bad: Array[String] = []
		for mi: MeshInstance3D in model.find_children("terrain_chunk_*", "MeshInstance3D", true, false):
			n += 1
			for s in mi.mesh.get_surface_count():
				var m := mi.mesh.surface_get_material(s) as BaseMaterial3D
				if m == null or m.albedo_texture == null: bad.append(str(mi.name))
		var line := "%-4s %5d terrain meshes, untextured %d %s" % [t, n, bad.size(), bad.slice(0, 3)]
		ok = ok and bad.is_empty() and n > 0
		var ip := "res://tracks/%s/%s_intrusions.json" % [t, t]
		if FileAccess.file_exists(ip):
			var road := TrackRoad.load_json("res://tracks/%s/%s_road.json" % [t, t])
			var ti := TrackIntrusions.new()
			ti.load_track(model, road, ip)
			var js: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ip))
			var listed: int = (js["strips"] as Array).size()
			var hidden_at_hits := true
			for e: Dictionary in js["strips"]:
				for seg: int in [int(e["nodes"][0]), int(e["nodes"][1])]:
					ti.last_seg = -1; ti.update(seg)
					for mi: Node3D in model.find_children("terrain_chunk_%d_%d_*" % [int(e["chunk"]), int(e["strip"])], "Node3D", true, false):
						if mi.visible: hidden_at_hits = false
			ti.last_seg = -1; ti.update(4 * int((js["strips"] as Array)[0]["chunk"]) if listed else 0)
			var own_ok := listed == 0 or ti.visible_count() > 0
			line += ", intrusions %d listed, %d found, hidden over their far road %s, shown at their chunk %s" % [
				listed, ti.strips.size(), hidden_at_hits, own_ok]
			ok = ok and ti.strips.size() == listed and hidden_at_hits and own_ok
			if t == "CL3":
				ti.last_seg = -1; ti.update(1455); var at1455 := ti.visible_count()
				ti.last_seg = -1; ti.update(1320); var at1320 := ti.visible_count()
				line += "; CL3 visible at node 1455: %d, at 1320: %d" % [at1455, at1320]
				ok = ok and listed == 16 and at1455 == 4 and at1320 == 12
		print(line)
		model.free()
	print("terrain_textured: %s (%d tracks)" % ["PASS" if ok and tracks > 0 else "FAIL", tracks])
	quit(0 if ok and tracks > 0 else 1)
