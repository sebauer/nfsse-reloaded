extends SceneTree
# The horizon of every track in tracks/ that has <T>_horizon.png: main.gd's _set_horizon must set the horizon sky,
# and the picture must straddle the horizon line with a visible part above it (TR6/TR7 had horizon_row 0, the
# whole picture below the horizon and hidden by the ground; TR1 ... TR5 reached 300 ... 444 rows of 480 above it,
# TR3 visibly too high: the circuits ignored the 3D ring's placement). Per track it prints the image
# row on the horizon, screen rows per image row and how many screen rows of 480 the picture reaches above and
# below the horizon line (the game: open roads 2 rows per image row around the shape's centre row; circuits a
# 3D ring from the line − (hi − lo) to + (hi + lo), main.gd HORIZON_RING_LO). The texture variants' pictures
# (tracks/<T>/var/<V>/<T>_horizon.png, main.gd _apply_variant) as well, with the standard picture as fallback for a
# centre row 0 (CL3 T).
#   Godot --headless --path . -s res://verify/horizon.gd -- --check
const MIN_ABOVE := 16.0     # screen rows of 480 the picture must reach above the horizon line
const MAX_ABOVE := 240.0    # ... and at most (game: open roads up to 208 on AL2, circuits up to 2 hi = 224 on TR4)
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
	var names := DirAccess.get_directories_at(tdir)
	names.sort()
	var ok := true; var n := 0
	var bases: Array = []      # [label, picture base, standard base]
	for t in names:
		var std := "%s/%s/%s_horizon" % [tdir, t, t]
		bases.append([t, std, ""])
		for v in ["T", "R"]:
			bases.append(["%s/%s" % [t, v], "%s/%s/var/%s/%s_horizon" % [tdir, t, v, t], std])
	for e: Array in bases:
		var t: String = e[0]; var base: String = e[1]
		if not FileAccess.file_exists(base + ".png"): continue
		n += 1
		var env: Environment = main.get("env")
		env.sky = null
		var set_ok: bool = main.call("_set_horizon", base, e[2])
		var sky: Sky = main.get("sky_horizon")
		var m := sky.sky_material as ShaderMaterial
		var row: float = m.get_shader_parameter("horizon_row")
		var h: float = m.get_shader_parameter("height")
		var rs: float = main.get("horizon_row_scale")
		var above := row * rs; var below := (h - row) * rs
		var good := set_ok and env.sky == sky and row > 0.5 and row < h - 0.5 and above >= MIN_ABOVE \
				and above <= MAX_ABOVE
		ok = ok and good
		print("%-6s %s  row %6.1f of %3d  %.2f rows/row  above %5.1f  below %5.1f  %s" % [t,
			"set" if env.sky == sky else "NOT SET", row, int(h), rs, above, below, "ok" if good else "BAD"])
	ok = ok and n > 0
	print("horizon: %s (%d tracks with a horizon picture)" % ["PASS" if ok else "FAIL", n])
	return true
