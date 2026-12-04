extends SceneTree
# Tunnel look of the car (main.gd _tunnel_light, TrackModes.tunnel_amount / tunnel_weights); the scene light is
# not changed in tunnels.
#   Godot --headless --path . -s res://verify/tunnel_light.gd -- --track=TR1 --check
#     1. TrackModes on the road JSONs: TR1's arches (gantries 18 m, rock arches 42 m) and TR7's 54 m arches give
#        no tunnel look anywhere; TR7's 835 m tunnel full inside and 0 again past it; TR4's tunnel over the
#        wrap of the closed track (16 + 8 nodes, 150 m) counts as one run; AL1's 72 m tunnels partly.
#     2. main.gd on TR1 (needs -- --track=TR1): the car put on every segment from before to after each arch;
#        ambient and sun energy must stay exactly at their open-road values before, in and after it.
#   Windowed, for pictures:  Godot --path . -s res://verify/tunnel_light.gd -- --track=TR1 --nopanel --shots=<dir>
#     [--a=48 --b=68] [--cam=0]: picture on segment b, then a drive from a through the arch to b, picture again
#     (<dir>/tunnel_<b>_before.png, _after.png), plus one picture every 4 frames on the way (_seq_<frame>.png).
var main: Node
var f := 0
var a := 48
var b := 68
var shots := ""
var check := false
var phase := 0
var wait := 0
var fails := 0
var arches := [[350, 378], [396, 420], [45, 70], [488, 508]]   # TR1: [from, to] around each tunnel run
var arch_i := 0
var seg := 0
var ref := Vector2(-1, -1)

func _initialize() -> void:
	for x in OS.get_cmdline_user_args():
		if x.begins_with("--a="): a = int(x.substr(4))
		if x.begins_with("--b="): b = int(x.substr(4))
		if x.begins_with("--shots="): shots = x.substr(8)
		if x == "--check": check = true
	if check: _check_roads()
	var sc: PackedScene = load(ProjectSettings.get_setting("application/run/main_scene"))
	main = sc.instantiate()
	root.add_child(main)

func _road(t: String) -> TrackRoad:
	return TrackRoad.load_json("res://tracks/%s/%s_road.json" % [t, t])

func _expect(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	if not ok: fails += 1

## Highest tunnel_amount over segments [s0, s1), sampled at 4 places per segment on the road centre line.
func _max_amount(r: TrackRoad, s0: int, s1: int) -> float:
	var m := 0.0
	for s in range(s0, s1):
		var n0 := r.pos[r.node(s)]; var n1 := r.pos[r.node(s + 1)]
		for q in 4:
			var p3 := n0.lerp(n1, q / 4.0)
			m = maxf(m, TrackModes.tunnel_amount(r, r.node(s), Vector2(p3.x, p3.z)))
	return m

func _check_roads() -> void:
	var tr1 := _road("TR1")
	if tr1 == null: _expect(false, "tracks/TR1 missing"); return
	_expect(_max_amount(tr1, 0, tr1.count) == 0.0, "TR1: no tunnel light on the whole lap (arches 18 / 42 m)")
	var tr7 := _road("TR7")
	if tr7 != null:
		_expect(_max_amount(tr7, 878, 960) == 0.0, "TR7: 54 m arches (883, 948) no tunnel light")
		_expect(_max_amount(tr7, 530, 531) == 1.0, "TR7: 835 m tunnel (471 ... 609) full inside")
		_expect(_max_amount(tr7, 612, 680) == 0.0, "TR7: 0 again past the tunnel")
	var tr4 := _road("TR4")
	if tr4 != null:
		var w := TrackModes.tunnel_weights(tr4)
		_expect(w[1020] == w[5] and w[5] > 0.9, "TR4: tunnel over the wrap (1016 ... 15) one run, weight %.2f" % w[5])
		_expect(w[88] == 0.0, "TR4: 24 m arch (88) no tunnel light")
	var al1 := _road("AL1")
	if al1 != null:
		var w := TrackModes.tunnel_weights(al1)
		_expect(w[1600] > 0.0 and w[1600] < 0.3, "AL1: 72 m tunnel (1596) partly, weight %.2f" % w[1600])

func _light() -> Vector2:
	var env: Environment = main.get("env"); var sun: DirectionalLight3D = main.get("sun")
	return Vector2(env.ambient_light_energy, sun.light_energy)

func _process(_d: float) -> bool:
	f += 1
	if f < 5: return false
	if check: return _process_check()
	return _process_shots()

func _process_check() -> bool:
	var road: TrackRoad = main.get("road")
	if road == null or road.track_name != "TR1":
		_expect(false, "main has no TR1 loaded: run with -- --track=TR1")
		print("tunnel_light: FAIL"); return true
	# every other frame: put the car on the next segment, then read the light of the frame after it
	if f % 2 == 1:
		if seg == 0: seg = arches[arch_i][0]
		main.call("_start_at", seg)
		return false
	var l := _light()
	if ref.x < 0.0: ref = l
	if l != ref:
		_expect(false, "TR1 segment %d: ambient %f sun %f, open road %f / %f" % [seg, l.x, l.y, ref.x, ref.y])
	seg += 1
	if seg > arches[arch_i][1]:
		print("TR1 %d ... %d: light %s" % [arches[arch_i][0], arches[arch_i][1], "unchanged" if fails == 0 else "CHANGED"])
		arch_i += 1; seg = 0
		if arch_i >= arches.size():
			_expect(ref == Vector2(main.get("AMBIENT_ENERGY"), main.get("SUN_ENERGY")), "open-road values = AMBIENT_ENERGY / SUN_ENERGY")
			print("tunnel_light: " + ("PASS" if fails == 0 else "FAIL"))
			return true
	return false

func _shot(name: String) -> void:
	var l := _light()
	print("%s segment %d ambient %f sun %f" % [name, main.get("car").segment, l.x, l.y])
	root.get_viewport().get_texture().get_image().save_png("%s/tunnel_%s.png" % [shots, name])

func _process_shots() -> bool:
	if shots == "": print("give --check or --shots=<dir>"); return true
	if phase == 0:
		main.call("_start_at", b); wait += 1
		if wait == 30: _shot("%d_before" % b); phase = 1; wait = 0; main.call("_start_at", a); main.get("car").set_speed(20.0)
	elif phase == 1:
		if f % 4 == 0: _shot("seq_%04d" % f)
		if main.get("car").segment >= b - 2: phase = 2
	else:
		main.call("_start_at", b); wait += 1
		if wait == 30: _shot("%d_after" % b); return true
	return false
