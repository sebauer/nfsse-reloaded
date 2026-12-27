## EXPERIMENTAL, off by default (`--sdfgi`, panel Graphics -> "Quality & performance"): Godot's own dynamic global
## illumination, SDFGI, in place of the flat ambient light. Reloaded only; docs/LIGHTING.md 1.11.10. While it is
## off nothing here touches the scene. main.gd makes one, calls load_track() at the end of every track load and asks
## mirror_env() for the rear-view mirror.
##
## How Godot (4.7) combines it with our light: inside the cascades SDFGI REPLACES the flat ambient and the sky's
## reflection (scene_forward_clustered.glsl: mix by the buffer's alpha), nothing is added twice. Over the outer part
## of the last cascade it fades back to the flat ambient: no edge, but a drift if the two levels differ. So its
## energy is set to put open ground under the plain sky at the brightness of the flat ambient (_level).
## In tunnels it replaces the dimmed ambient (SceneLight.set_tunnel_dark) too: there the SDF's walls keep the sky out.
##
## What is voxelised: every GeometryInstance3D with gi_mode STATIC, Godot's default, so by default the cars, wheels
## and particles as well (they would leave trails of light: a region is only voxelised again when its cascade
## scrolls), and every LOD of a model at once (visibility ranges are ignored). Hence the other way round: while
## SDFGI is on everything is DISABLED (it still receives the light), except what _tag() lets in: the track's own
## surfaces without the water (its shader puts the sky's reflection and the sun's glitter into EMISSION, which would
## be stored as light), the near distant landscape, the large 3D models and buildings beside the road.
class_name Sdfgi
extends Node

const CELL := 0.4                      # m, a voxel of the first cascade; the next one is twice as coarse each
const CASCADES := 5                    # 0.4 m x 64 x 2^4 = 410 m around the camera; fades out from about 280 m on
const BOUNCE := 0.5                    # share of the light fed back per bounce (Godot's default; towards 1 it can run away)
const OCCLUSION := false               # Godot's extra test against light leaking through thin walls: blotches outdoors
const K_MAX := 3.0
const PROP_MIN := 6.0                  # m, longest side: smaller props are not voxelised
const LEVEL_MIN := 0.2                 # limits of _level
const LEVEL_MAX := 4.0
const START_FRAME := 3                 # frames after a load until it is switched on (a new one is built: no old voxels)
const SKY_FRAME := 10                  # ... until the sky's light is read back (its radiance must have been drawn)
const SKY_TRIES := 10                  # ... and again every SKY_FRAME frames, this many times

var on := false                        # panel "SDFGI (experimental)" (--sdfgi)
var energy_k := 1.0                    # panel "SDFGI energy" (--sdfgienergy=<x>)
var main: Node
var label: Label
var sky_lum := 0.0                     # luminance of the light the sky sends straight down (0 = not known yet)
var _frame := 0
var _level := 1.0                      # flat ambient / sky light
var _mirror: Environment

func _init(m: Node) -> void:
	main = m; name = "sdfgi"
	process_mode = Node.PROCESS_MODE_ALWAYS
	for a in OS.get_cmdline_user_args():
		if a == "--sdfgi": on = true
		if a.begins_with("--sdfgienergy="): energy_k = clampf(float(a.substr(14)), 0.0, K_MAX)

func _ready() -> void:
	set_process(false)

## End of a track load (main.gd _load_track): the new geometry's modes, then a new SDFGI and the new sky's level.
func load_track() -> void:
	if on: _start()

func set_on(v: bool) -> void:
	if on == v: return
	on = v
	if on: _start()
	else: _stop()

func _start() -> void:
	var env: Environment = main.env
	env.sdfgi_enabled = false          # two frames without it: the old voxels are thrown away
	env.sdfgi_cascades = CASCADES; env.sdfgi_min_cell_size = CELL
	env.sdfgi_y_scale = Environment.SDFGI_Y_SCALE_75_PERCENT
	env.sdfgi_bounce_feedback = BOUNCE; env.sdfgi_use_occlusion = OCCLUSION; env.sdfgi_read_sky_light = true
	if not get_tree().node_added.is_connected(_node_added): get_tree().node_added.connect(_node_added)
	_tag()
	_frame = 0; sky_lum = 0.0
	set_process(true)

## Off: the picture without it. (The gi_modes stay: without GI they do nothing.)
func _stop() -> void:
	set_process(false)
	if get_tree().node_added.is_connected(_node_added): get_tree().node_added.disconnect(_node_added)
	(main.env as Environment).sdfgi_enabled = false
	(main.scene_light as SceneLight).sun.light_indirect_energy = 1.0
	if _mirror != null and main.scene_light.mirror_open_env == _mirror: main.scene_light.mirror_open_env = null
	_mirror = null
	_label()

func _process(_dt: float) -> void:
	_frame += 1
	if _frame == START_FRAME: (main.env as Environment).sdfgi_enabled = true
	if sky_lum <= 0.0 and _frame % SKY_FRAME == 0 and _frame <= SKY_FRAME * SKY_TRIES: _read_sky()
	_apply_energy()                    # every frame: the flat ambient follows sliders and light zones

## The light of the sky from straight above, as Godot's own radiance map holds it at its roughest level (what SDFGI's
## rays read). Reads a small picture back from the GPU: once per load.
func _read_sky() -> void:
	var env: Environment = main.env
	if env.sky == null: return
	var img := RenderingServer.sky_bake_panorama(env.sky.get_rid(), env.background_energy_multiplier, true, Vector2i(16, 8))
	if img == null or img.is_empty(): return            # not drawn yet, or headless
	var c := Color()
	for x in 16: c += img.get_pixel(x, 0) / 16.0
	sky_lum = c.get_luminance()

## The energy that puts open ground at the flat ambient's level, x the slider. SDFGI's result as a whole is scaled by
## it, so the sun's share is divided by it again: the bounced sunlight keeps its true relation to the sun. The tunnel
## darkness is left out (ambient_track, not ambient_light_energy): the walls already keep the sky's light out.
func _apply_energy() -> void:
	var env: Environment = main.env; var sl: SceneLight = main.scene_light
	var flat := env.ambient_light_color.srgb_to_linear().get_luminance() * sl.ambient_track
	_level = clampf(flat / sky_lum, LEVEL_MIN, LEVEL_MAX) if sky_lum > 0.0 else 1.0
	if not is_equal_approx(env.sdfgi_energy, _level * energy_k):
		env.sdfgi_energy = _level * energy_k
		sl.sun.light_indirect_energy = 1.0 / _level
		_label()

## The rear-view mirror's environment outside tunnels while no other copy is needed: the world's without SDFGI (each
## viewport would build its own). null while SDFGI is off.
func mirror_env() -> Environment:
	if not on: return null
	_mirror = (main.env as Environment).duplicate(); _mirror.sdfgi_enabled = false
	return _mirror

# --- what is voxelised ---

func _node_added(n: Node) -> void:
	if n is GeometryInstance3D: (n as GeometryInstance3D).gi_mode = GeometryInstance3D.GI_MODE_DISABLED

func _tag() -> void:
	var stack: Array[Node] = [main]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		stack.append_array(n.get_children()); _node_added(n)
	for g: Node in (main.flat_root as Node3D).get_children(): _static(g)       # the test ground (its cones and ribbons stand still)
	if main.track_root == null: return
	var water := main.reimagined_ocean.strips as Array
	var prop := RegEx.create_from_string("^prop_(\\d+)(_2)?$")
	stack = [main.track_root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		var id := str(n.name)
		var m := prop.search(id)
		if m != null:
			# 3D models and two-sided bitmaps (buildings, hotels); the one-plane bitmaps are trees and signs
			var i := int(m.get_string(1)); var types: PackedInt32Array = main.road.prop_type
			if i < types.size() and types[i] in [1, 6]: _large(n)
			continue
		stack.append_array(n.get_children())
		var mi := n as MeshInstance3D
		if mi == null or mi.mesh == null: continue
		if (id.begins_with("terrain_chunk_") or id.begins_with("road_chunk_") or id.begins_with("chunk_")) and not "fence" in id:
			if not mi in water and not mi.mesh.surface_get_material(0) in main.track_water.mats: _static(mi)
	for h: Node in main.reimagined_horizon.nodes:              # the land; not its stand-in for the far track, trees, town
		var land := h as MeshInstance3D if is_instance_valid(h) else null
		if land != null and land.visibility_range_begin == 0.0: _static(land)

func _static(n: Node) -> void:
	if n is GeometryInstance3D: (n as GeometryInstance3D).gi_mode = GeometryInstance3D.GI_MODE_STATIC

func _large(n: Node) -> void:
	for c in n.get_children(): _large(c)
	var mi := n as MeshInstance3D
	if mi == null or mi.mesh == null or mi.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY: return
	if (mi.global_transform * mi.mesh.get_aabb()).get_longest_axis_size() >= PROP_MIN: _static(mi)

# --- panel ---

## Graphics tab: "SDFGI (experimental)" and "SDFGI energy".
func add_controls(box: VBoxContainer) -> void:
	var cb := CheckBox.new(); cb.text = "SDFGI (experimental)"; cb.focus_mode = Control.FOCUS_NONE; cb.button_pressed = on
	cb.tooltip_text = "Godot's dynamic global illumination instead of the flat ambient light: sky light with shading,\nsunlight bounced off the ground and walls. Costs GPU time; the first switch-on may stutter. --sdfgi"
	cb.toggled.connect(set_on)
	box.add_child(cb)
	label = PostFx._gold_label("Strength of SDFGI's light; 1 = open ground as bright as with the flat ambient. --sdfgienergy=<x>")
	PostFx._slider_row(box, label, K_MAX, energy_k, func(v: float) -> void:
		energy_k = v; _label()
		if on: _apply_energy())
	_label()

func _label() -> void:
	if label != null: label.text = "SDFGI energy × %.2f%s" % [energy_k, " (%.2f)" % (_level * energy_k) if on else ""]
