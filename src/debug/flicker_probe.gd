## Flicker probe (Reloaded only, a measuring tool: docs/GRAPHICS.md "Anti-aliasing modes" - "Flicker"). main.gd makes
## one with `--flicker` and calls place() / step() every frame. The car is held at --seg (no physics, the camera
## stands), the HUD and panels are hidden; per state the probe lets the picture settle, then grabs FRAMES consecutive
## frames of the window (grey: the mean of R, G, B) and hands them to src/debug/flicker.py, which measures how much
## each pixel changes from one frame to the next (temporal instability: what the eye sees as flicker or shimmer in a
## still picture) and writes a heat map. States: "base" (nothing changed) and one suspect switched off / changed at a
## time (SUSPECTS), each after a fresh base; "base" again at the end. Needs a renderer: run it windowed through the
## workspace's bg_godot.ps1 (never two at once), e.g.
##   Godot --path . -- --track=CL1 --remastered --seg=8 --stand --nopanel --nodebug --nodebugmap --flicker --flickersize=2560x1440
##   --flicker            every suspect of SUSPECTS in turn
##   --flicker=a,b,...    only these (names of SUSPECTS, "_" for a space: sun_shadows); --flicker=base: one
##                        measurement of the picture as it is
##                        also states of knobs, e.g. --flicker=sharp=1,card_bias=0/0&wind=0 (see _set_values)
##   --flickersize=WxH    the window's size in pixels (borderless), e.g. 2560x1440
##   --flickerframes=<n>  frames grabbed per state (default 32: 4 cycles of FSR 2's 8 jitter phases at native size)
##   --flickersettle=<n>  frames after a switch before grabbing (default 90: the temporal history refills)
##   --flickerout=<dir>   heat maps (<tag>_<state>.png) and the table (<tag>.tsv); default user://flicker
##   --flickertag=<s>     the run's name in file names and the table (default "flicker")
##   --flickerpy=<exe>    Python with numpy and Pillow (default: python)
##   --flickershot=<png>  also saves the first grabbed picture of the first state (a still at the window's size)
##   --flickershots       ... of every state, as <tag>_<nn>_c.png in the output folder
## flicker.py prints per state: mean |change| per pixel and frame in grey levels (0 ... 255), the share of pixel
## changes above 8 and above 24 levels, and the mean change in each ninth of the picture (3 x 3, top row first).
class_name FlickerProbe
extends RefCounted

const WARM := 150                # frames before the first state (shader compiles, chunks, grass, the history)
## name -> what it changes (_off)
const SUSPECTS := ["grass", "wind", "dither", "cards", "plants", "scatter", "forest", "props", "horizon trees",
	"horizon", "ocean", "rails", "glare", "ssao", "road reflections", "bloom", "volumetric fog", "sun shadows",
	"particles", "car", "car probe", "sharpen off", "mip bias", "mip bias half", "msaa4", "taa",
	"all remastered objects"]

var main: Node
var seg := 0
var frames := 32
var settle := 90
var out_dir := "user://flicker"
var tag := "flicker"
var py := "python"
var shot := ""
var shots := false
var states: Array[String] = []
var _i := -1
var _f := 0
var _undo: Array[Callable] = []
var _hide: Array[String] = []
var _raw := ""
var _held := false

func _init(m: Node) -> void:
	main = m
	var only := PackedStringArray()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--flicker="): only = a.substr(10).replace("_", " ").split(",", false)   # (_ for a space)
		if a.begins_with("--flickerframes="): frames = maxi(int(a.substr(16)), 2)
		if a.begins_with("--flickersettle="): settle = maxi(int(a.substr(16)), 0)
		if a.begins_with("--flickerout="): out_dir = a.substr(13)
		if a.begins_with("--flickertag="): tag = a.substr(13)
		if a.begins_with("--flickerpy="): py = a.substr(12)
		if a.begins_with("--flickershot="): shot = a.substr(14)
		if a == "--flickershots": shots = true
		if a.begins_with("--flickersize="):
			var wh := a.substr(14).split("x")
			var w := main.get_window()
			w.mode = Window.MODE_WINDOWED; w.borderless = true
			w.size = Vector2i(int(wh[0]), int(wh[1])); w.position = Vector2i.ZERO
	for p: String in SUSPECTS:
		if only.is_empty() or p in only: states.append("base"); states.append(p)
	for p: String in only:
		if "=" in p: states.append("base"); states.append(p)
	states.append("base")
	out_dir = ProjectSettings.globalize_path(out_dir)
	_raw = out_dir.path_join("raw_" + tag)
	DirAccess.make_dir_recursive_absolute(_raw)

## Before the frame's simulation: holds the car at the start of `seg` (right lane, as main.gd _start_at), speed 0.
func place() -> bool:
	if main.road == null: return false
	var road: TrackRoad = main.road
	var car: CarModel = main.car
	var n := road.node(seg)
	var a: Dictionary = road.start(n, road.verge_r[n] * 0.5)
	car.pos = a.pos; car.heading = a.heading; car.segment = n
	car.place_on_road(); car.set_speed(0.0)
	car.prev_pos = car.pos; car.prev_heading = car.heading; car.prev_height = car.height
	car.prev_pitch = car.pitch; car.prev_roll = car.roll
	return true

## After the frame was set up (end of main.gd _process).
func step() -> void:
	_f += 1
	if _i < 0:
		if _f == 2:
			var vs: Vector2i = main.get_viewport().size
			print("FLICKER window %d x %d, AA %s, segment %d, %d frames per state after %d" % [vs.x, vs.y,
				PostFx.AA_NAMES[(main.post as PostFx).aa_index], seg, frames, settle])
		if _f >= WARM: _next()
		return
	_keep_hidden()
	if _f <= settle: return
	# the window's last drawn picture (the 2D UI is hidden): grey, raw bytes
	var img: Image = main.get_viewport().get_texture().get_image()
	var k := _f - settle - 1
	if k == 0:
		img.save_png(_raw.path_join("colour.png"))
		if _i == 0 and shot != "": img.save_png(shot)
		if shots: img.save_png(out_dir.path_join("%s_%02d_c.png" % [tag, _i]))
	img.convert(Image.FORMAT_L8)
	var fa := FileAccess.open(_raw.path_join("f%03d.raw" % k), FileAccess.WRITE)
	fa.store_buffer(img.get_data()); fa.close()
	if k == frames - 1:
		var out := []
		var name := "%02d_%s" % [_i, states[_i].replace(" ", "_").replace("/", "-").replace("&", "+").replace("=", "_")]
		OS.execute(py, [ProjectSettings.globalize_path("res://src/debug/flicker.py"), _raw, str(img.get_width()),
			str(img.get_height()), str(frames), out_dir.path_join(tag + "_" + name + ".png"),
			out_dir.path_join(tag + ".tsv"), tag, states[_i]], out, true)
		for s: String in out: print(s.strip_edges())
		_next()

func _next() -> void:
	for u in _undo: u.call()
	_undo.clear(); _hide.clear()
	_i += 1; _f = 0
	if _i >= states.size(): main.get_tree().quit(); return
	if not _held: _hold_ui()
	if states[_i] != "base": _off(states[_i])

## The HUD, panels and overlays off: only the 3D picture is measured.
func _hold_ui() -> void:
	_held = true
	for n: Node in main.get_tree().root.find_children("*", "CanvasLayer", true, false): (n as CanvasLayer).visible = false
	for n: Node in main.get_children():
		if n is Control: (n as Control).visible = false

# --- the switches (as perf_probe.gd's, plus the flicker suspects) ---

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

## RemasteredProps' plant models and their cards (a prop whose parent holds a card "remastered_far").
func _plant_props() -> Array[Node3D]:
	return _nodes(["remastered_prop", "remastered_far"], func(n: Node3D) -> bool: return n.get_parent().has_node("remastered_far"))

func _hide_nodes(list: Array[Node3D]) -> void:
	var was: Array[Node3D] = []
	for n in list:
		if n.visible: n.visible = false; was.append(n)
	_undo.append(func() -> void:
		for n in was:
			if is_instance_valid(n): n.visible = true)

func _hide_dyn(group: String) -> void:
	_hide.append(group)
	_undo.append(_show.bind(group))

func _horizon(kind: int) -> Array[Node3D]:        # 0 all, 2 trees
	var out: Array[Node3D] = []
	for n: Node3D in main.remastered_horizon.nodes:
		if not is_instance_valid(n): continue
		var mm := n as MultiMeshInstance3D
		var town := mm != null and mm.multimesh.use_custom_data
		if kind == 0 or (kind == 2 and mm != null and not town): out.append(n)
	return out

## Sets `obj.prop` to `v` and undoes it after the state.
func _put(obj: Object, prop: String, v: Variant) -> void:
	var was: Variant = obj.get(prop)
	obj.set(prop, v)
	_undo.append(func() -> void:
		if is_instance_valid(obj): obj.set(prop, was))

## The ShaderMaterials a node draws with (override, mesh surfaces, a MultiMesh's mesh).
func _materials(n: Node3D) -> Array[ShaderMaterial]:
	var out: Array[ShaderMaterial] = []
	var g := n as GeometryInstance3D
	if g == null: return out
	var mesh: Mesh = null
	if g is MeshInstance3D: mesh = (g as MeshInstance3D).mesh
	elif g is MultiMeshInstance3D and (g as MultiMeshInstance3D).multimesh != null: mesh = (g as MultiMeshInstance3D).multimesh.mesh
	if g.material_override is ShaderMaterial: out.append(g.material_override)
	if mesh != null:
		for s in mesh.get_surface_count():
			var m := mesh.surface_get_material(s) as ShaderMaterial
			if m != null and not m in out: out.append(m)
			if g is MeshInstance3D:
				var o := (g as MeshInstance3D).get_surface_override_material(s) as ShaderMaterial
				if o != null and not o in out: out.append(o)
	return out

## Every plant (props, scatter, forest) drawn as its card at every distance: the models' and cards' dissolve `fade`
## set to end before the camera (models: every pixel left out; cards: none).
func _cards_only() -> void:
	var list := _plant_props()
	for g: String in ["remastered_scatter", "remastered_scatter_far", "remastered_forest", "remastered_forest_far"]: list.append_array(_group(g))
	var seen := {}
	var was := []
	for n in list:
		for m in _materials(n):
			if seen.has(m): continue
			seen[m] = true
			if m.shader == null or not "uniform vec2 fade" in m.shader.code: continue
			was.append([m, m.get_shader_parameter("fade")])
			m.set_shader_parameter("fade", Vector2(-2.0, -1.0))
	print("FLICKER cards: %d materials" % was.size())
	_undo.append(func() -> void:
		for w: Array in was: (w[0] as ShaderMaterial).set_shader_parameter("fade", w[1]))

## A state of knobs, "<knob>=<value>" joined by "&" (values of several numbers: a/b/c), undone after the state:
##   sharp=<x>            FSR 2 sharpening (Godot's fsr_sharpness, 0 = sharpest ... 2 = none)
##   wind=<x>             the grass' wind speed (0: the blades stand)
##   cards=1, hide=grass  as the suspects "cards" and "grass", to combine with other knobs
##   card_bias=<a>/<c>    a global shader uniform (project.godot [shader_globals]) by its name
##   g.<uniform>=...      a uniform of the grass material (RemasteredGrass.SHADER), e.g. g.min_px=0
##   pm.<uniform>=...     a uniform of every plant model material (RemasteredProps.PLANT_SHADER), e.g. pm.specular=0
func _set_values(part: String) -> void:
	for kv: String in part.split("&", false):
		var k := kv.get_slice("=", 0).replace(" ", "_")
		var f := kv.get_slice("=", 1).split_floats("/")
		var v: Variant = f[0] if f.size() == 1 else (Vector2(f[0], f[1]) if f.size() == 2 else Vector3(f[0], f[1], f[2]))
		var mats: Array[ShaderMaterial] = []
		if k == "cards": _cards_only()
		elif k == "hide": _hide_dyn("remastered_" + kv.get_slice("=", 1))
		elif k == "sharp": _put(main.get_viewport(), "fsr_sharpness", f[0])
		elif k == "wind": k = "g.wind_speed"
		if k.begins_with("g.") and main.remastered_grass._mat != null: mats.append(main.remastered_grass._mat)
		elif k.begins_with("pm."):
			for key: String in main.remastered_props._plant_mats: mats.append_array(main.remastered_props._plant_mats[key])
		elif not k in ["cards", "hide", "sharp"]:
			RenderingServer.global_shader_parameter_set(k, v)
			_undo.append((main.post as PostFx).apply_aa)          # (PostFx sets the globals it owns)
		var name := k.get_slice(".", 1)
		for m in mats:
			var was: Variant = m.get_shader_parameter(name)
			m.set_shader_parameter(name, v)
			_undo.append(func() -> void: m.set_shader_parameter(name, was))

func _off(part: String) -> void:
	var post: PostFx = main.post
	var env: Environment = main.env
	var vp: Viewport = main.get_viewport()
	if "=" in part: _set_values(part); return
	match part:
		"grass": _hide_dyn("remastered_grass")
		"wind":
			var gm: ShaderMaterial = main.remastered_grass._mat
			if gm != null:
				gm.set_shader_parameter("wind_speed", 0.0)
				_undo.append(func() -> void: gm.set_shader_parameter("wind_speed", RemasteredGrass.WIND))
		"dither": _put(post, "dither_hold", true)
		"cards": _cards_only()
		"plants":
			_hide_dyn("remastered_scatter"); _hide_dyn("remastered_scatter_far")
			_hide_nodes(_group("remastered_forest")); _hide_nodes(_group("remastered_forest_far")); _hide_nodes(_plant_props())
		"scatter": _hide_dyn("remastered_scatter"); _hide_dyn("remastered_scatter_far")
		"forest": _hide_nodes(_group("remastered_forest")); _hide_nodes(_group("remastered_forest_far"))
		"props": _hide_nodes(_nodes(["remastered_prop", "remastered_far"]))
		"horizon trees": _hide_nodes(_horizon(2))
		"horizon": _hide_nodes(_horizon(0))
		"ocean": _hide_nodes(_group("remastered_ocean"))
		"rails": _hide_nodes(_group("remastered_rail"))
		"glare": _put(post, "gl_k", 0.0)
		"ssao": _put(env, "ssao_enabled", false)
		"road reflections": _put(post.road_refl, "enabled", false)
		"bloom": _put(env, "glow_enabled", false)
		"volumetric fog": _put(env, "volumetric_fog_enabled", false)
		"sun shadows":
			var sun: DirectionalLight3D = main.scene_light.sun
			if sun != null: _put(sun, "shadow_enabled", false)
		"particles":
			if main.fx != null: _put(main.fx, "visible", false)
		"car":
			if main.car_mesh != null: _put(main.car_mesh, "visible", false)
		"car probe":
			var cm: CarMesh = main.car_mesh
			if cm != null and cm.probe != null:
				cm._set_probe(false)
				_undo.append(func() -> void:
					if is_instance_valid(cm): cm._set_probe(true))
		"sharpen off":            # FSR 2's sharpening pass at its weakest (Godot's fsr_sharpness 2 = none)
			_put(vp, "fsr_sharpness", PostFx.FSR_SHARPNESS_MAX)
		"mip bias", "mip bias half":   # textures one (half a) mip level blurrier: FSR 2 sharpens them by -1 at native size
			_put(vp, "texture_mipmap_bias", vp.texture_mipmap_bias + (1.0 if part == "mip bias" else 0.5))
		"msaa4", "taa":           # another anti-aliasing mode (PostFx.apply_aa: also the dither's movement)
			var was := post.aa_index
			post.aa_index = 2 if part == "msaa4" else PostFx.AA_TAA
			post.apply_aa()
			_undo.append(func() -> void: post.aa_index = was; post.apply_aa())
		"all remastered objects":
			_hide_dyn("remastered_grass"); _hide_dyn("remastered_scatter"); _hide_dyn("remastered_scatter_far")
			_hide_nodes(_group("remastered_forest")); _hide_nodes(_group("remastered_forest_far"))
			_hide_nodes(_nodes(["remastered_prop", "remastered_far"])); _hide_nodes(_group("remastered_rail"))
			_hide_nodes(_group("remastered_ocean")); _hide_nodes(_horizon(0))
		_: print("FLICKER unknown state ", part)
