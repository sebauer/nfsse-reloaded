extends SceneTree
# "Light in the shade" (src/car/car_shade.gd, CarMesh.shade_gain; docs/GRAPHICS.md "Car materials").
# Always: the table's mean (a flat table, a shadow's edge, both sides of the road), the gain's ends (sun, "Light in the
# shade" 1 and "Metallic base" 0 give exactly 1), no double darkening on the way into a tunnel; the same for the factor on
# the mirrored ground (CarMesh.ground_gain).
# With a renderer (windowed through the workspace's bg_godot.ps1; --headless skips it): the table measured from the
# drawn sun shadows on AL1: every window arrives, node 925 lies in the shade, node 960, where the car stands, in the sun.
#   Godot --headless --path <abs> -s res://verify/car_shade.gd -- --track=AL1 --nopanel
# --pass=<km/h>: then the car is moved along nodes 900 ... 970 at that speed, 60 steps a second, and every frame's value is printed.
# --png=<file>: a picture from straight above node 932; the table's values and their pixels go to stdout.
class Mover extends PerfProbe:       # moves the car along the road (PerfProbe.place), measures nothing
	func step(_dt: float) -> void: pass

var main: Node
var f := 0
var fails := 0
var log_pass := 0.0
var png := ""
var state := 0
var cam: Camera3D
var vals := []

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--pass="): log_pass = float(a.substr(7))
		if a.begins_with("--png="): png = a.substr(6)
	main = (load(ProjectSettings.get_setting("application/run/main_scene")) as PackedScene).instantiate()
	root.add_child(main)

func _check(ok: bool, what: String) -> void:
	print(("ok    " if ok else "FAIL  ") + what)
	if not ok: fails += 1

func _maths() -> void:
	var s := CarShade.new(); s.road = main.road
	s.table.resize(s.road.count * CarShade.ROWS * CarShade.COLS); s.table.fill(1.0)
	_check(is_equal_approx(s.around(500.3, 2.0, 1.0), 1.0), "all sun = 1")
	for i in s.table.size():
		@warning_ignore("integer_division")
		if i / CarShade.COLS >= 500 * CarShade.ROWS: s.table[i] = 0.0
	_check(absf(s.around(500.0, 0.0, 1.0) - 0.5) < 0.02 and s.around(495.0, 0.0, 1.0) > 0.99 and s.around(505.0, 0.0, 1.0) < 0.01,
			"a shadow's edge at node 500: half at the edge, sun before, shade behind")
	for i in s.table.size(): s.table[i] = 1.0 if i % CarShade.COLS * 2 >= CarShade.COLS else 0.0
	_check(s.around(500.0, 6.0, 1.0) > 0.8 and s.around(500.0, -6.0, 1.0) < 0.2, "sun on the right half only")
	s.free()
	var m: CarMesh = main.car_mesh
	var was := [CarMesh.metal_base, CarMesh.car_shade, m.sun_share, m.daylight]
	CarMesh.metal_base = 1.0; CarMesh.car_shade = 0.4; m.daylight = 1.0
	m.sun_share = 1.0; _check(m.shade_gain() == 1.0, "sun: gain exactly 1")
	m.sun_share = 0.0; _check(is_equal_approx(m.shade_gain(), 0.4), "shade: gain = the row's value")
	var ok := true; var prev := m.shade_gain() * m.boost_weight()
	for i in 101:
		m.daylight = 1.0 - i / 100.0
		var x := m.shade_gain() * m.boost_weight()
		if absf(x - minf(0.4, m.boost_weight())) > 1e-5 or x > prev + 1e-6: ok = false
		prev = x
	_check(ok, "into a tunnel: the smaller of shade and tunnel fade, never both")
	m.daylight = 1.0; CarMesh.metal_base = 0.0; _check(m.shade_gain() == 1.0, "metallic base 0: gain exactly 1")
	CarMesh.metal_base = 1.0; CarMesh.car_shade = 1.0; _check(m.shade_gain() == 1.0, "light in the shade 1: gain exactly 1")
	_ground(m)
	CarMesh.metal_base = was[0]; CarMesh.car_shade = was[1]; m.sun_share = was[2]; m.daylight = was[3]

## The mirrored ground (CarMesh.ground_gain).
func _ground(m: CarMesh) -> void:
	CarMesh.car_shade = CarMesh.CAR_SHADE; m.daylight = 1.0
	var k := CarMesh.ground_in_shade()
	print("mirrored ground in the shade: k = %.3f" % k)
	m.sun_share = 1.0; m.set_shade(); _check(m.ground_gain() == 1.0 and m.ground_set == 1.0, "mirrored ground, sun: exactly 1")
	m.sun_share = 0.0; m.set_shade()
	var on: float = (m.look[0][0] as ShaderMaterial).get_shader_parameter("ground_shade")
	_check(k > 0.0 and k < 1.0 and is_equal_approx(m.ground_gain(), k) and is_equal_approx(on, k), "mirrored ground, shade: k, also on the materials")
	m.daylight = 0.0; _check(m.ground_gain() == 1.0, "mirrored ground, tunnel: exactly 1")
	var ok := true; var full := CarMesh.coat_gain_at(1.0)
	for i in 101:
		m.daylight = 1.0 - i / 100.0
		var fade := m.coat_gain() / full
		if absf(m.ground_gain() * fade - minf(k, fade)) > 1e-5: ok = false
	_check(ok, "mirrored ground, into a tunnel: the smaller of shade and the coat's fade, never both")
	m.daylight = 1.0; CarMesh.sky.dark = true; _check(m.ground_gain() == 1.0, "mirrored ground, dark scene: exactly 1")
	CarMesh.sky.dark = false; CarMesh.car_shade = 1.0; _check(m.ground_gain() == 1.0, "mirrored ground, light in the shade 1: exactly 1")
	m.sun_share = 1.0; m.set_shade()

func _end() -> bool:
	print("car_shade: " + ("PASS" if fails == 0 else "FAIL")); quit(1 if fails > 0 else 0); return true

func _process(_dt: float) -> bool:
	f += 1
	if main.road == null: return _end() if f > 300 and _none() else false
	var cs: CarShade = main.car_shade
	if state == 0:
		if f < 5: return false
		_maths()
		if DisplayServer.get_name() == "headless": print("no renderer: the measured table is not checked"); return _end()
		main.call("_start_at", 960)     # its own shadow must not count
		CarMesh.car_shade = minf(CarMesh.car_shade, 0.9)
		state = 1; f = 0
	elif state == 1:
		if not cs.done() and f < 1200: return false
		_check(cs.done() and cs.fails == 0, "table measured after %d frames, %d bad pictures" % [f, cs.fails])
		var mean := 0.0
		for x in cs.table: mean += x / cs.table.size()
		var at := func(n: float) -> float: return cs.around(n, 2.5, CarShade.SPREAD / 6.0)
		print("sun on the road, mean %.3f; node 925 %.3f, node 960 %.3f" % [mean, at.call(925.0), at.call(960.0)])
		if main.road.track_name == "AL1":
			_check(at.call(925.0) < 0.2 and at.call(960.0) > 0.8, "AL1: node 925 in the shade, 960 in the sun")
		state = 2; f = 0
		if png != "": _above()
	elif state == 2:
		if png != "" and f < 30: return false
		if png != "": root.get_texture().get_image().save_png(png); _dump(cs); cam.queue_free(); main.cam.make_current()
		if log_pass <= 0.0: return _end()
		var mv := Mover.new(main); mv.driving = true; mv.speed = log_pass / 3.6; mv.seg = 895
		main.perf = mv; Engine.max_fps = 60
		state = 3; f = 0
	elif state == 3:
		var m: CarMesh = main.car_mesh
		var c: CarModel = main.car
		if c.segment >= 900:
			var point := cs.around(main.road.along_f(c.segment, c.pos), main.road.lateral(c.segment, c.pos), 0.17)
			print("pass seg %6.2f  strip here %.3f  value %.3f  gain %.3f" % [main.road.along_f(c.segment, c.pos), point, m.sun_share, m.shade_gain()])
			vals.append(m.sun_share)
		if c.segment < 970 and f < 3000: return false
		var worst := 0.0; var back := 0; var up := true; var top: float = vals[0]     # back: turned and went back by over 0.05
		for k in range(1, vals.size()):
			worst = maxf(worst, absf(vals[k] - vals[k - 1]))
			if (vals[k] - top) * (1.0 if up else -1.0) > 0.0: top = vals[k]
			elif absf(vals[k] - top) > 0.05: back += 1; up = not up; top = vals[k]
		print("pass at %.0f km/h: %d frames, largest change of the value per frame %.4f, went back by over 0.05: %d times" % [log_pass, vals.size(), worst, back])
		return _end()
	return false

func _none() -> bool: fails += 1; print("FAIL  no track (give --track=AL1)"); return true

## An own camera straight above node 932.
func _above() -> void:
	var r: TrackRoad = main.road
	cam = Camera3D.new(); root.add_child(cam); cam.cull_mask = main.cam.cull_mask; cam.make_current()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL; cam.size = 240.0; cam.far = 200.0
	cam.global_transform = Transform3D(Basis(Vector3.RIGHT, Vector3.FORWARD, Vector3.UP), r.pos[932] + Vector3.UP * 60.0)

## Table values with their places on the picture: node, m right, x, y, value.
func _dump(cs: CarShade) -> void:
	var r: TrackRoad = main.road
	for i in range(900, 965):
		for c in CarShade.COLS:
			var lat := CarShade._col_lat(c)
			var p := r.pos[i].lerp(r.pos[i + 1], 0.25) + r.right[i] * lat
			var q: Vector2 = cam.unproject_position(p)
			print("spot %d %.0f %.1f %.1f %.3f" % [i, lat, q.x, q.y, cs.table[i * CarShade.ROWS * CarShade.COLS + c]])
