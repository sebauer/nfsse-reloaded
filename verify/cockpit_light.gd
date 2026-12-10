extends SceneTree
# Cockpit light (cockpit.gd, docs/LIGHTING.md 1.9).
#   Godot --headless --path . -s res://verify/cockpit_light.gd
#     Step response of the lamp light's asymmetric low-pass (Cockpit.lamp_smooth) at 60 fps: a lamp switched on
#     reaches 63 % after COCKPIT_LAMP_ATTACK, switched off falls to 37 % after COCKPIT_LAMP_RELEASE (one frame).
#   Godot --headless --path . -s res://verify/cockpit_light.gd -- --track=TR4 --cam=0 --drive [--seg=<n>] [--v=<m/s>]
#     Drive log: the car put on segment n (default 1008) at v m/s (default 40), per frame the raw and the smoothed
#     lamp light at the eye and the full light (luminance), for tuning.
var main: Node
var f := 0
var drive := false
var seg := 1008
var v := 40.0
var t := 0.0

func _initialize() -> void:
	for x in OS.get_cmdline_user_args():
		if x == "--drive": drive = true
		if x.begins_with("--seg="): seg = int(x.substr(6))
		if x.begins_with("--v="): v = float(x.substr(4))
	if not drive:
		_step(); return
	var sc: PackedScene = load(ProjectSettings.get_setting("application/run/main_scene"))
	main = sc.instantiate()
	root.add_child(main)

func _step() -> void:
	var dt := 1.0 / 60.0
	var fails := 0
	var c := Color.BLACK
	var t_on := -1.0
	for i in 60:
		c = Cockpit.lamp_smooth(c, Color.WHITE, dt)
		if t_on < 0.0 and c.r >= 1.0 - exp(-1.0): t_on = (i + 1) * dt
	var t_off := -1.0
	for i in 60:
		c = Cockpit.lamp_smooth(c, Color.BLACK, dt)
		if t_off < 0.0 and c.r <= exp(-1.0): t_off = (i + 1) * dt
	print("attack 63 %% after %.3f s (COCKPIT_LAMP_ATTACK %.3f), release 37 %% after %.3f s (COCKPIT_LAMP_RELEASE %.3f)"
		% [t_on, Cockpit.COCKPIT_LAMP_ATTACK, t_off, Cockpit.COCKPIT_LAMP_RELEASE])
	if absf(t_on - Cockpit.COCKPIT_LAMP_ATTACK) > dt: fails += 1; print("FAIL attack")
	if absf(t_off - Cockpit.COCKPIT_LAMP_RELEASE) > dt: fails += 1; print("FAIL release")
	print("cockpit_light: " + ("PASS" if fails == 0 else "FAIL"))
	quit(1 if fails > 0 else 0)

func _process(dt: float) -> bool:
	if not drive: return true
	f += 1
	if f < 5: return false
	if f == 5:
		main.call("_start_at", seg); main.get("car").set_speed(v)
		return false
	var ck: Cockpit = main.get("cockpit")
	if ck == null or not ck.loaded(): print("no cockpit (give --cam=0)"); return true
	t += dt
	main.get("car").set_speed(v)
	print("t %.3f seg %d raw %.3f lamp %.3f light %.3f" % [t, main.get("car").segment, Cockpit._lum(ck.lamp_raw),
		Cockpit._lum(ck._lamp), Cockpit._lum(ck.light_now)])
	return t > 6.0
