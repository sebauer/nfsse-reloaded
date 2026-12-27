## Render cost probe (Reloaded only, a measuring tool: docs/GRAPHICS.md "Reimagined" - "Cost"). main.gd makes one
## with `--perf` and calls step() every drawn frame; it switches parts of the picture off one at a time, measures
## each state over the same frames and prints a table, then quits. (The forest alone: compare a run with
## --noforest; the part "forest" hides its plants but the painted walls stay away.)
##   Godot --path . --resolution 5120x1440 -- --track=CL1 --reimagined --seg=12 --stand --nopanel --nodebug --nodebugmap --perf
##   --perf            the sweep: every part of PARTS off in turn ("base" = nothing off)
##   --perf=a,b,...    only these parts (names of PARTS); --perf=base: nothing switched, one measurement
##   --perfsize=WxH    the window's size in pixels (borderless), e.g. 5120x1440; the size really drawn is printed
##   --perfframes=<n>  frames measured per state (default 100), after SETTLE frames that are not counted
##   --stand           the camera stands at --seg; without it the car is MOVED along the road at --speed=<km/h>
##                     (default 150), the same stretch for every state: a fixed step per frame (speed / 60), no
##                     physics, no steering (so every state draws exactly the same pictures)
## Per state: mean and worst frame time (vsync off: the whole frame, CPU and GPU, incl. the car's reflection probe),
## the main viewport's render time on the GPU and on the CPU (RenderingServer.viewport_get_measured_render_time_*),
## draw calls, primitives and objects of the frame (RenderingServer.get_rendering_info); for the base also the time
## of all scripts' _process (Performance.TIME_PROCESS).
## A part's cost = base - (the state without it), the base measured right before it; medians over the frames. Parts overlap (shadows of the props are in "props" and in
## "sun shadows"), so the costs do not add up to the whole.
class_name PerfProbe
extends RefCounted

const SETTLE := 30               # frames after a switch that are not counted
const WARM := 90                 # frames before the first state (shader compiles, the scatter's chunks)
## name -> what it switches off
const PARTS := ["grass", "scatter", "scatter far cards", "props", "props far cards", "rails", "ocean", "horizon",
	"horizon land", "horizon trees", "horizon town", "forest", "forest far cards", "all reimagined objects", "sun shadows",
	"shadows of props", "shadows of scatter", "shadows of forest", "msaa", "ssao", "sdfgi", "road reflections", "sun glare", "bloom", "car probe", "own reflections",
	"track shading"]

var main: Node
var frames := 100
var driving := false
var speed := 150.0 / 3.6
var seg := 0
var states: Array[String] = []
var rows := []                   # [name, mean frame ms, max frame ms, gpu ms, cpu ms, draw calls, primitives, objects]
var _i := -1                     # state being measured (-1: warming up)
var _f := 0                      # frame within the state
var _acc := []
var _undo: Array[Callable] = []
var _own: Array[Vector2] = []    # per frame: CarEnv's viewport, GPU and CPU ms (0: no face drawn)
var _own_drawn := 0
var _t_last := 0
var _s := 0.0                    # m driven in this state
var _flat: StandardMaterial3D

func _init(m: Node) -> void:
	main = m
	var only := PackedStringArray()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--perf="): only = a.substr(7).split(",", false)
		if a.begins_with("--perfframes="): frames = maxi(int(a.substr(13)), 1)
		if a.begins_with("--perfsize="):
			var wh := a.substr(11).split("x")
			var w := main.get_window()
			w.mode = Window.MODE_WINDOWED; w.borderless = true
			w.size = Vector2i(int(wh[0]), int(wh[1])); w.position = Vector2i.ZERO
	for p: String in PARTS:
		if only.is_empty() or p in only: states.append("base"); states.append(p)
	if states.is_empty(): states.append("base")
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	RenderingServer.viewport_set_measure_render_time(main.get_viewport().get_viewport_rid(), true)

## Before the frame's simulation: true = the probe has placed the car itself (main.gd skips its physics).
func place() -> bool:
	if not driving or main.road == null: return false
	var road: TrackRoad = main.road
	_s += speed / 60.0
	var car: CarModel = main.car
	# along the road's nodes from `seg`, in the right lane (as main.gd _start_at)
	var left := _s; var n := road.node(seg)
	while true:
		var d := road.pos[n].distance_to(road.pos[road.node(n + 1)])
		if left < d or d <= 0.0 or road.node(n + 1) == n:
			var t := clampf(left / maxf(d, 1e-3), 0.0, 1.0)
			var a: Dictionary = road.start(n, road.verge_r[n] * 0.5)
			var b: Dictionary = road.start(road.node(n + 1), road.verge_r[road.node(n + 1)] * 0.5)
			car.pos = (a.pos as Vector2).lerp(b.pos, t); car.heading = lerp_angle(a.heading, b.heading, t)
			break
		left -= d; n = road.node(n + 1)
	car.segment = n
	car.place_on_road(); car.set_speed(speed)
	car.prev_pos = car.pos; car.prev_heading = car.heading; car.prev_height = car.height
	car.prev_pitch = car.pitch; car.prev_roll = car.roll
	return true

## After the frame was set up (end of main.gd _process).
func step(_dt: float) -> void:
	_f += 1
	# the real time between two frames: Godot smooths the frame time it hands out to steps of the screen's refresh rate
	var now := Time.get_ticks_usec(); var dt := (now - _t_last) * 1e-6; _t_last = now
	if _i < 0:
		if _f == 2:
			var vs: Vector2i = main.get_viewport().size
			print("PERF window %d x %d, 3D scale %.2f, %s, segment %d, %d frames per state" % [vs.x, vs.y,
				main.get_viewport().scaling_3d_scale, "driving %.0f km/h" % (speed * 3.6) if driving else "standing", seg, frames])
		if _f >= WARM:
			print("PERF grass blades %d, scatter %s" % [main.reimagined_grass.blades, main.reimagined_scatter.count])
			_next()
		return
	_keep_hidden()
	if _f <= SETTLE: return
	var vp: RID = main.get_viewport().get_viewport_rid()
	# "Own reflections" (CarEnv) has its own viewport, whose time counts with the main one's in the frames that draw a face
	var ev: SubViewport = main.car_env.vp
	var own := Vector2.ZERO
	if ev != null:
		RenderingServer.viewport_set_measure_render_time(ev.get_viewport_rid(), true)
		if main.car_env.drawn != _own_drawn:
			own = Vector2(RenderingServer.viewport_get_measured_render_time_gpu(ev.get_viewport_rid()),
					RenderingServer.viewport_get_measured_render_time_cpu(ev.get_viewport_rid()))
		_own_drawn = main.car_env.drawn
	_own.append(own)
	_acc.append([dt * 1000.0, RenderingServer.viewport_get_measured_render_time_gpu(vp) + own.x,
		RenderingServer.viewport_get_measured_render_time_cpu(vp) + own.y,
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME),
		Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0])
	if _f >= SETTLE + frames:
		var m := [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]; var worst := 0.0
		for k in 7:                                  # medians: another program on the GPU must not count
			var col := []
			for r: Array in _acc: col.append(float(r[k]))
			col.sort(); m[k] = col[col.size() / 2]
			if k == 0: worst = col[-1]
		var os := Vector2.ZERO; var od := 0
		for q in _own: os += q; od += 1 if q != Vector2.ZERO else 0
		if od > 0: print("PERF %s: own reflections drew %d faces in %d frames, mean per frame gpu %.3f cpu %.3f, per face gpu %.3f cpu %.3f ms" % [states[_i], od,
			_own.size(), os.x / _own.size(), os.y / _own.size(), os.x / od, os.y / od])
		_own.clear()
		rows.append([states[_i], m[0], worst, m[1], m[2], m[3], m[4], m[5], m[6]])
		_next()

func _next() -> void:
	for u in _undo: u.call()
	_undo.clear(); _hide.clear(); _acc.clear()
	_i += 1; _f = 0; _s = 0.0
	if _i >= states.size(): _report(); main.get_tree().quit(); return
	if states[_i] != "base": _off(states[_i])

## Every part is measured right after a "base" of its own (rows: base, part, base, part, ...): the machine's state
## drifts (other programs, the GPU's clock), a base measured minutes earlier is no reference.
func _report() -> void:
	var bases := []
	for r: Array in rows:
		if r[0] == "base": bases.append(r)
	var lo := 1.0e9; var hi := 0.0; var mid := []
	for r: Array in bases: lo = minf(lo, r[1]); hi = maxf(hi, r[1]); mid.append(r[1])
	mid.sort()
	var b0: Array = bases[0]
	for r: Array in bases:
		if r[1] == mid[mid.size() / 2]: b0 = r
	print("PERF %-20s %8s %8s %8s %8s %7s %9s %7s" % ["state", "frame ms", "worst", "gpu ms", "cpu ms", "draws", "prims", "objects"])
	print("PERF %-20s %8.2f %8.2f %8.2f %8.2f %7d %9d %7d   (%.1f FPS; the %d bases: %.2f ... %.2f ms; scripts %.2f ms)" % ["base", b0[1], b0[2], b0[3], b0[4],
		int(b0[5]), int(b0[6]), int(b0[7]), 1000.0 / b0[1], bases.size(), lo, hi, b0[8]])
	print("PERF %-20s %8s %8s %8s %8s %7s %9s %7s" % ["cost of (base - off)", "frame ms", "", "gpu ms", "cpu ms", "draws", "prims", "objects"])
	for i in range(1, rows.size(), 2):
		var b: Array = rows[i - 1]; var r: Array = rows[i]
		print("PERF %-20s %8.2f %8s %8.2f %8.2f %7d %9d %7d" % [r[0], b[1] - r[1], "", b[3] - r[3], b[4] - r[4],
			int(b[5] - r[5]), int(b[6] - r[6]), int(b[7] - r[7])])

# --- the switches ---

var _hide: Array[String] = []    # groups kept hidden (their nodes come and go: grass, scatter)

func _keep_hidden() -> void:
	for g in _hide:
		for n: Node in main.get_tree().get_nodes_in_group(g):
			if (n as Node3D).visible: (n as Node3D).visible = false
func _show(group: String) -> void:
	for n: Node in main.get_tree().get_nodes_in_group(group): (n as Node3D).visible = true
func _group(g: String) -> Array[Node3D]:
	var out: Array[Node3D] = []
	for n: Node in main.get_tree().get_nodes_in_group(g): out.append(n as Node3D)
	return out

## Every node below the track whose name starts with one of `names` (and passes `ok`).
func _nodes(names: Array, ok := Callable()) -> Array[Node3D]:
	var out: Array[Node3D] = []
	if main.track_root == null: return out
	var stack: Array[Node] = [main.track_root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		stack.append_array(n.get_children())
		var n3 := n as Node3D
		if n3 == null: continue
		for p: String in names:
			if str(n.name).begins_with(p) and (not ok.is_valid() or ok.call(n3)): out.append(n3); break
	return out

func _hide_nodes(list: Array[Node3D]) -> void:
	var was: Array[Node3D] = []
	for n in list:
		if n.visible: n.visible = false; was.append(n)
	_undo.append(func() -> void:
		for n in was:
			if is_instance_valid(n): n.visible = true)

func _no_shadow(list: Array[Node3D]) -> void:
	var was := []
	for n in list:
		var g := n as GeometryInstance3D
		if g != null and g.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
			was.append([g, g.cast_shadow]); g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_undo.append(func() -> void:
		for w: Array in was:
			if is_instance_valid(w[0]): (w[0] as GeometryInstance3D).cast_shadow = w[1])

func _hide_dyn(prefix: String) -> void:
	_hide.append(prefix)
	_undo.append(_show.bind(prefix))

func _horizon(kind: int) -> Array[Node3D]:        # 0 all, 1 land, 2 trees, 3 town
	var out: Array[Node3D] = []
	for n: Node3D in main.reimagined_horizon.nodes:
		if not is_instance_valid(n): continue
		var mm := n as MultiMeshInstance3D
		var town := mm != null and mm.multimesh.use_custom_data
		if kind == 0 or (kind == 1 and mm == null) or (kind == 2 and mm != null and not town) or (kind == 3 and town): out.append(n)
	return out

func _off(part: String) -> void:
	var post: PostFx = main.post
	var env: Environment = main.env
	var vp: Viewport = main.get_viewport()
	match part:
		"grass": _hide_dyn("reimagined_grass")
		"scatter": _hide_dyn("reimagined_scatter"); _hide_dyn("reimagined_scatter_far")
		"scatter far cards": _hide_dyn("reimagined_scatter_far")
		"props": _hide_nodes(_nodes(["reimagined_prop", "reimagined_far"]))
		"props far cards": _hide_nodes(_nodes(["reimagined_far"]))
		"rails": _hide_nodes(_group("reimagined_rail"))
		"ocean": _hide_nodes(_group("reimagined_ocean"))
		"horizon": _hide_nodes(_horizon(0))
		"horizon land": _hide_nodes(_horizon(1))
		"horizon trees": _hide_nodes(_horizon(2))
		"horizon town": _hide_nodes(_horizon(3))
		"forest": _hide_nodes(_group("reimagined_forest"))
		"forest far cards": _hide_nodes(_group("reimagined_forest_far"))
		"all reimagined objects":
			_hide_dyn("reimagined_grass"); _hide_dyn("reimagined_scatter"); _hide_dyn("reimagined_scatter_far"); _hide_nodes(_group("reimagined_forest"))
			_hide_nodes(_nodes(["reimagined_prop", "reimagined_far"])); _hide_nodes(_group("reimagined_rail")); _hide_nodes(_group("reimagined_ocean")); _hide_nodes(_horizon(0))
		"sun shadows":
			var sun: DirectionalLight3D = main.scene_light.sun
			if sun != null and sun.shadow_enabled:
				sun.shadow_enabled = false
				_undo.append(func() -> void: sun.shadow_enabled = true)
		"shadows of props": _no_shadow(_nodes(["reimagined_prop", "reimagined_far"])); _no_shadow(_group("reimagined_rail"))
		"shadows of scatter":
			_no_shadow(_group("reimagined_scatter")); _no_shadow(_group("reimagined_scatter_far"))
		"shadows of forest": _no_shadow(_group("reimagined_forest"))
		"msaa":
			var was := vp.msaa_3d
			vp.msaa_3d = Viewport.MSAA_DISABLED
			_undo.append(func() -> void: vp.msaa_3d = was)
		"ssao":
			var was := env.ssao_enabled
			env.ssao_enabled = false
			_undo.append(func() -> void: env.ssao_enabled = was)
		"road reflections":
			var was := post.road_refl.enabled
			post.road_refl.enabled = false
			_undo.append(func() -> void: post.road_refl.enabled = was)
		"sun glare":
			var was := post.gl_k
			post.gl_k = 0.0
			_undo.append(func() -> void: post.gl_k = was)
		"bloom":
			var was := env.glow_enabled
			env.glow_enabled = false
			_undo.append(func() -> void: env.glow_enabled = was)
		"car probe":
			var cm: CarMesh = main.car_mesh
			if cm != null and cm.probe != null:
				cm._set_probe(false)
				_undo.append(func() -> void:
					if is_instance_valid(cm): cm._set_probe(true))
		"own reflections":
			if CarMesh.own_reflect:
				CarMesh.own_reflect = false
				_undo.append(func() -> void: CarMesh.own_reflect = true)
		"sdfgi":                     # (nothing with --nosdfgi) back on, it needs about 30 frames to settle = SETTLE
			if env.sdfgi_enabled:
				env.sdfgi_enabled = false
				_undo.append(func() -> void: env.sdfgi_enabled = true)
		"track shading":             # every mesh of the track's model drawn with one plain material
			if _flat == null:
				_flat = StandardMaterial3D.new(); _flat.albedo_color = Color(0.4, 0.4, 0.4); _flat.roughness = 1.0
			var was := []
			for n in _nodes(["terrain_chunk_", "road_chunk_", "chunk_"]):
				var mi := n as MeshInstance3D
				if mi != null and mi.material_override == null: mi.material_override = _flat; was.append(mi)
			_undo.append(func() -> void:
				for mi: MeshInstance3D in was:
					if is_instance_valid(mi): mi.material_override = null)
