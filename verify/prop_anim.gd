extends SceneTree
# Animated roadside props (main.gd _collect_prop_anim, the game's rule 0x595f6: slot = texture + (clock / delay) %
# frames, 60 Hz race clock; verify/emu/prop_anim.py checks the EXE side). For every track in tracks/ with a glb and
# <T>_anim.json (toolkit/nfsse/fam.py anim) it loads the track in main.gd and lists the animated descriptions; checks:
# every placed animated description is animated (all frames loaded, the frame size = the glb texture's, frame 0 =
# the glb's texture within MAX_DIFF per channel), every prop plane and its sun_shadow copy carry the description's
# material, the shown texture follows prop_anim_frame over two cycles of the race clock and changes, and
# "Animated props" off removes the overrides (the glb's material, as before).
#   Godot --headless --path . -s res://verify/prop_anim.gd -- --check
const MAX_DIFF := 6.0 / 255.0     # the glb's palette conversion vs fam.py's (63 -> 255 scaling): up to 3 levels
var main: Node
var f := 0
func _initialize() -> void:
	var sc: PackedScene = load(ProjectSettings.get_setting("application/run/main_scene"))
	main = sc.instantiate()
	root.add_child(main)

func _process(_d: float) -> bool:
	f += 1
	if f < 3: return false
	var tdir: String = main.get("TRACK_DIR")
	var names: Array[String] = main.get("track_names")
	var ok := true; var tracks := 0; var total := 0
	for ti in names.size():
		var t := names[ti]
		if not FileAccess.file_exists("%s/%s/%s_anim.json" % [tdir, t, t]): continue
		if not FileAccess.file_exists("%s/%s/%s.glb" % [tdir, t, t]): continue
		main.call("_on_track_selected", ti + 1)
		tracks += 1
		var js: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("%s/%s/%s_anim.json" % [tdir, t, t]))
		var anim: Array = main.get("prop_anim")
		var meshes: Dictionary = main.get("prop_meshes")
		var placed := 0
		for a: Dictionary in js["anim"]:
			var has := false
			for p in a["props"]: has = has or meshes.has(int(p))
			if has: placed += 1
		var good := anim.size() == placed
		var line := "%-4s %d animated descriptions placed, %d animated:" % [t, placed, anim.size()]
		var rs: RaceStart = main.get("race_start")
		for e: Dictionary in anim:
			var frames: Array[Texture2D] = e["frames"]; var mat: BaseMaterial3D = e["material"]
			var nodes: Array[MeshInstance3D] = e["nodes"]
			var e_ok := frames.size() >= 2
			# frame 0 against the glb's own texture of the first plane
			var orig := nodes[0].mesh.surface_get_material(0) as BaseMaterial3D
			var diff := _diff(orig.albedo_texture, frames[0]) if orig and orig.albedo_texture else 1.0
			e_ok = e_ok and diff <= MAX_DIFF
			for fr in frames: e_ok = e_ok and fr.get_size() == frames[0].get_size()
			var shadows := 0
			for mi in nodes:
				e_ok = e_ok and mi.get_surface_override_material(0) == mat
				var sh := mi.get_node_or_null("sun_shadow") as MeshInstance3D
				if sh: shadows += 1; e_ok = e_ok and sh.get_surface_override_material(0) == mat
			# the clock: two full cycles, 2 per tick as in the game
			var seen := {}
			var cyc: int = int(e["delay"]) * frames.size() * 2
			for c in range(0, cyc + 2, 2):
				rs.clock = c; main.call("_animate_props")
				var want: int = main.call("prop_anim_frame", c, e["delay"], frames.size())
				e_ok = e_ok and mat.albedo_texture == frames[want] and want == (c / int(e["delay"])) % frames.size()
				seen[want] = true
			e_ok = e_ok and seen.size() == frames.size()
			good = good and e_ok; total += 1
			line += "\n     descr %2d: %d frames %dx%d, %2d ticks, %3d planes (%d shadow copies), frame 0 vs glb %.3f, %d frames shown %s" % [
				e["descr"], frames.size(), frames[0].get_width(), frames[0].get_height(), e["delay"], nodes.size(), shadows,
				diff, seen.size(), "ok" if e_ok else "BAD"]
		# off: the glb's own material again, on: the override back
		main.call("set_animated_props", false)
		for e: Dictionary in anim:
			for mi: MeshInstance3D in e["nodes"]: good = good and mi.get_surface_override_material(0) == null
		main.call("set_animated_props", true)
		for e: Dictionary in anim:
			for mi: MeshInstance3D in e["nodes"]: good = good and mi.get_surface_override_material(0) == e["material"]
		ok = ok and good
		print(line, "\n     ", "ok" if good else "BAD")
	ok = ok and tracks > 0
	print("prop animation: %s (%d tracks, %d animated descriptions)" % ["PASS" if ok else "FAIL", tracks, total])
	return true

## Largest channel difference over the opaque pixels of two textures of the same size (1.0 if they differ in size).
func _diff(a: Texture2D, b: Texture2D) -> float:
	var ia := a.get_image(); var ib := b.get_image()
	if ia.is_compressed(): ia = ia.duplicate() as Image; ia.decompress()
	if ia.get_size() != ib.get_size(): return 1.0
	ia = ia.duplicate() as Image; ib = ib.duplicate() as Image
	ia.convert(Image.FORMAT_RGBA8); ib.convert(Image.FORMAT_RGBA8)
	var m := 0.0
	for y in ia.get_height():
		for x in ia.get_width():
			var ca := ia.get_pixel(x, y); var cb := ib.get_pixel(x, y)
			if (ca.a > 0.5) != (cb.a > 0.5): return 1.0
			if cb.a < 0.5: continue
			m = maxf(m, maxf(absf(ca.r - cb.r), maxf(absf(ca.g - cb.g), absf(ca.b - cb.b))))
	return m
