extends SceneTree
# The horizon of every track in gamedata/tracks/ that has <T>_horizon.png: main.gd's _set_horizon must set the horizon sky,
# and the picture must straddle the horizon line with a visible part above it (TR6/TR7 had horizon_row 0, the
# whole picture below the horizon and hidden by the ground; TR1 ... TR5 reached 300 ... 444 rows of 480 above it,
# TR3 visibly too high: the circuits ignored the 3D ring's placement). Per track it prints the image
# row on the horizon, screen rows per image row and how many screen rows of 480 the picture reaches above and
# below the horizon line (the game: open roads 2 rows per image row around the shape's centre row; circuits a
# 3D ring from the line − (hi − lo) to + (hi + lo), main.gd HORIZON_RING_LO). The texture variants' pictures
# (gamedata/tracks/<T>/var/<V>/<T>_horizon.png, main.gd _apply_variant) as well, with the standard picture as fallback for a
# centre row 0 (CL3 T). Mirror: main.gd horizon_mirror resolves the HORIZON_MIRROR overrides (CL3/T, TR1/T, TR2/T,
# TR6/T mirrored; CL3 and TR1 standard, CL3/R not; TR3 by its JSON flag) and the forced modes on / off; with the pictures
# present, _set_horizon's shader flag follows them and the panel's mode switch re-applies it live.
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
	var tdir: String = GamePaths.TRACKS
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
	ok = _check_mirror(tdir) and ok
	print("horizon: %s (%d tracks with a horizon picture)" % ["PASS" if ok else "FAIL", n])
	return true

func _check_mirror(tdir: String) -> bool:
	var ok := true
	# [key, JSON flag, expected auto]
	for c: Array in [["CL3/T", false, true], ["TR1/T", false, true], ["TR2/T", false, true], ["TR6/T", false, true], ["TR6", false, false],
			["CL3", false, false],
			["CL3/R", false, false], ["TR1", false, false], ["TR3", true, true], ["AL1/T", false, false]]:
		var auto: bool = main.call("horizon_mirror", c[0], c[1], "auto")
		var on: bool = main.call("horizon_mirror", c[0], c[1], "on")
		var off: bool = main.call("horizon_mirror", c[0], c[1], "off")
		var good: bool = auto == c[2] and on and not off
		ok = ok and good
		print("mirror %-6s json %-5s  auto %-5s on %-5s off %-5s  %s" % [c[0], c[1], auto, on, off, "ok" if good else "BAD"])
	# live: the shader flag of the picture shown, per mode
	for c: Array in [["CL3/T", "%s/CL3/var/T/CL3_horizon" % tdir, true], ["CL3", "%s/CL3/CL3_horizon" % tdir, false]]:
		if not FileAccess.file_exists(c[1] + ".png"): continue
		var got := []
		for mode in ["auto", "on", "off"]:
			main.call("_set_horizon_mirror_mode", "auto")
			main.call("_set_horizon", c[1], "%s/CL3/CL3_horizon" % tdir)
			main.call("_set_horizon_mirror_mode", mode)      # live switch after the picture is set
			var m := (main.get("sky_horizon") as Sky).sky_material as ShaderMaterial
			got.append(bool(m.get_shader_parameter("mirror")))
		main.call("_set_horizon_mirror_mode", "auto")
		var good: bool = got == [c[2], true, false] and main.get("horizon_key") == c[0]
		ok = ok and good
		print("mirror shader %-6s key %-6s auto/on/off %s  %s" % [c[0], main.get("horizon_key"), got, "ok" if good else "BAD"])
	return ok
