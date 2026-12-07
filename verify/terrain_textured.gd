extends SceneTree
# Every terrain strip and fence of every track glb has a textured material (the strips the game does not draw are
# left out by toolkit track_glb.py; before, the converter's glb drew them white), and the meshes of
# tracks/<T>/<T>_intrusions.json (terrain pieces, fences and props over the terrain of a far road part) exist, each
# is shown at its own chunk and hidden at its partners' chunks, and two listed meshes that are each other's partners
# are never shown together at any camera node (TrackIntrusions; CL3 and AL2 have lists, the expected counts below).
#   Godot --headless --path . -s res://verify/terrain_textured.gd
const TRACKS := ["AL1", "AL2", "AL22", "AL3", "CL1", "CL2", "CL3", "CY1", "CY2", "CY3",
	"TR1", "TR2", "TR3", "TR4", "TR5", "TR6", "TR7"]
# listed meshes per track; CL3: visible listed meshes with the camera at node 1320 / 1455 (the two hairpin legs)
const LISTED := {"AL2": 56, "AL22": 56, "CL3": 449}
const CL3_AT := {1320: 170, 1455: 279}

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
		var listed := 0
		if FileAccess.file_exists(ip):
			var road := TrackRoad.load_json("res://tracks/%s/%s_road.json" % [t, t])
			var ti := TrackIntrusions.new()
			ti.load_track(model, road, ip)
			listed = (JSON.parse_string(FileAccess.get_file_as_string(ip))["meshes"] as Array).size()
			var own_ok := true
			for e: Dictionary in ti.entries:
				ti.last_seg = -1; ti.update(e["lo"])
				if not (e["meshes"][0] as Node3D).visible: own_ok = false
				for p: Array in e["partners"]:
					ti.last_seg = -1; ti.update(int(p[0]))
					if (e["meshes"][0] as Node3D).visible: own_ok = false
			# pairs of listed meshes that are each other's partners: never both visible
			var by_lo := {}
			for e: Dictionary in ti.entries: by_lo.get_or_add(e["lo"], []).append(e)
			var both := 0
			for seg in road.count:
				ti.last_seg = -1; ti.update(seg)
				for e: Dictionary in ti.entries:
					if not (e["meshes"][0] as Node3D).visible: continue
					for p: Array in e["partners"]:
						for f: Dictionary in by_lo.get(int(p[0]), []):
							if (f["meshes"][0] as Node3D).visible and f["partners"].has([e["lo"], e["hi"]]): both += 1
			line += ", listed %d, found %d, shown at own / hidden at partner chunks %s, partner pairs shown together %d" % [
				listed, ti.entries.size(), own_ok, both]
			ok = ok and ti.entries.size() == listed and own_ok and both == 0
			if t == "CL3":
				for seg: int in CL3_AT:
					ti.last_seg = -1; ti.update(seg)
					line += "; at node %d %d visible" % [seg, ti.visible_count()]
					ok = ok and ti.visible_count() == CL3_AT[seg]
		ok = ok and listed == int(LISTED.get(t, 0))
		print(line)
		model.free()
	print("terrain_textured: %s (%d tracks)" % ["PASS" if ok and tracks > 0 else "FAIL", tracks])
	quit(0 if ok and tracks > 0 else 1)
