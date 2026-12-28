## On by default since 2026-12-27 (`--nosdfgi`, panel Graphics -> "Quality & performance"): Godot's own dynamic global
## illumination, SDFGI, in place of the flat ambient light. Reloaded only; docs/LIGHTING.md 1.11.10. While it is
## off nothing here touches the scene. main.gd makes one, calls load_track() at the end of every track load and asks
## mirror_env() for the rear-view mirror.
##
## How Godot (4.7) combines it with our light: inside the cascades SDFGI REPLACES the flat ambient and the sky's
## reflection (scene_forward_clustered.glsl: mix by the buffer's alpha), nothing is added twice. Over the outer part
## of the last cascade it fades back to the flat ambient: no edge, but a drift if the two levels differ. So its
## energy is set to put open ground under the plain sky at the brightness of the flat ambient (_level).
## In tunnels it replaces the dimmed ambient (SceneLight.set_tunnel_dark) too: there the walls keep the sky out, and what
## is left is the lamps' bounce and a weak light of the walls (_tunnel_copy). The sky's light gets a calmer hue than the
## painted sky by day (_apply_tint).
## Outdoors, in the shade of canyon walls, the same as in the tunnels: the terrain gives a weak light back (_apply_rest).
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
const CHUNK_NODES := 4                 # road nodes per terrain chunk of the track's model
const PROP_MIN := 6.0                  # m, longest side: smaller props are not voxelised
const LEVEL_MIN := 0.2                 # limits of _level
const LEVEL_MAX := 16.0
const SKY_FRAME := 5                   # frames after a load until the sky's light is read back (its radiance must have been drawn)
const SKY_TRIES := 6                   # ... and again every SKY_FRAME frames, this many times (none in a headless run)
const OFF_FRAMES := 3                  # ... then this many until SDFGI is switched on (a new one is built: no old voxels)
## The sky's hue (_apply_tint). COOL_FULL: how many stops bluer (blue / red) than the ambient colour the sky's light must
## be for the full tint; a sky as warm as the ambient or warmer (the evenings) keeps its colour.
const TINT_DEFAULT := 0.8
const COOL_FULL := 0.5
## Tunnels (_tunnel_copy). WALL_ALBEDO: the brightness GI takes for their surfaces, whose textures have the darkness
## painted in (1 ... 2 %: a voxel stores 5 bits per channel, most of it became exactly 0 and bounced nothing).
const TUNNEL_DEFAULT := 0.5
const WALL_ALBEDO := 0.3
## Outdoors (_apply_rest). SHADE_DEFAULT: the light the terrain gives back to a ray that
## meets it instead of the sky, as a share of the flat ambient. The tracks' rock is painted so dark that nearly nothing
## came back: AL3's canyon road, which sees a quarter of the sky, was left with a quarter of the light, its rock black.
## LOW_MAX: the most light from below the horizon, × the sky's from above. Below the picture the sky shader repeats its
## last pixel (AL3: white snow, 13 × the sky); the terrain is an open shell, so that shone in under the walls' feet.
const SHADE_DEFAULT := 0.75
const SHADE_MAX := 1.5
const LOW_MAX := 1.0
const VOXEL_MARK := "	// end of fragment() (sdfgi.gd VOXEL_CODE goes here in the copies for SDFGI)\n"
const VOXEL_CODE := """
	float gi_mean = dot(textureLod(albedo_tex, vec2(0.5), 20.0).rgb * albedo_col.rgb, vec3(0.2126, 0.7152, 0.0722));
	ALBEDO = min(ALBEDO * max(gi_albedo / max(gi_mean, 0.001), 1.0), vec3(0.8));
"""
const VOXEL_UNIFORMS := "uniform float gi_albedo = 0.3;\n"

var on := true                         # panel "SDFGI" (--sdfgi, --nosdfgi)
var energy_k := 1.0                    # panel "SDFGI energy" (--sdfgienergy=<x>)
var tint_k := TINT_DEFAULT             # panel "SDFGI sky tint" (--sdfgitint=<x>)
var tunnel_k := TUNNEL_DEFAULT         # panel "SDFGI tunnel light" (--sdfgitunnel=<x>)
var shade_k := SHADE_DEFAULT           # panel "SDFGI shade light" (--sdfgishade=<x>)
var main: Node
var label: Label
var tint_label: Label
var tunnel_label: Label
var shade_label: Label
var sky_col := Color.BLACK             # the light the sky sends straight down, as drawn (linear)
var tint_now := 0.0                    # the tint in use: tint_k x how much too blue the sky is
var sky_lum := 0.0                     # luminance of the light the sky sends straight down (0 = not known yet)
var _frame := 0
var _level := 1.0                      # flat ambient / sky light
var _mirror: Environment
var _wait := -1                        # frames until SDFGI is switched on, -1 = not waiting
var _terrain := {}                     # the materials of the terrain's strips in the voxels (not the tunnels')
var _copies: Array[MeshInstance3D] = []    # the tunnels' stand-ins for the voxels
var _copy_mats := {}                   # track material -> theirs
var _copy_shaders := {}                # shader -> theirs

func _init(m: Node) -> void:
	main = m; name = "sdfgi"
	process_mode = Node.PROCESS_MODE_ALWAYS
	for a in OS.get_cmdline_user_args():
		if a == "--sdfgi": on = true
		if a == "--nosdfgi": on = false
		if a.begins_with("--sdfgienergy="): energy_k = clampf(float(a.substr(14)), 0.0, K_MAX)
		if a.begins_with("--sdfgitint="): tint_k = clampf(float(a.substr(12)), 0.0, 1.0)
		if a.begins_with("--sdfgitunnel="): tunnel_k = clampf(float(a.substr(14)), 0.0, 1.0)
		if a.begins_with("--sdfgishade="): shade_k = clampf(float(a.substr(13)), 0.0, SHADE_MAX)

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
	env.sdfgi_enabled = false          # some frames without it: the old voxels are thrown away
	env.sdfgi_cascades = CASCADES; env.sdfgi_min_cell_size = CELL
	env.sdfgi_y_scale = Environment.SDFGI_Y_SCALE_75_PERCENT
	env.sdfgi_bounce_feedback = BOUNCE; env.sdfgi_use_occlusion = OCCLUSION; env.sdfgi_read_sky_light = true
	if not get_tree().node_added.is_connected(_node_added): get_tree().node_added.connect(_node_added)
	_tag()
	_set_tint(Color.WHITE, 0.0)        # the sky as drawn, to be measured
	_frame = 0; sky_lum = 0.0; _wait = -1
	set_process(true)

## Off: the picture without it. (The gi_modes stay: without GI they do nothing.)
func _stop() -> void:
	set_process(false)
	if get_tree().node_added.is_connected(_node_added): get_tree().node_added.disconnect(_node_added)
	(main.env as Environment).sdfgi_enabled = false
	_set_indirect(1.0); _set_tint(Color.WHITE, 0.0); _drop_copies()
	if _mirror != null and main.scene_light.mirror_open_env == _mirror: main.scene_light.mirror_open_env = null
	_mirror = null
	_label()

func _process(_dt: float) -> void:
	_frame += 1
	if sky_lum <= 0.0 and _frame % SKY_FRAME == 0 and _frame <= SKY_FRAME * SKY_TRIES:
		_read_sky()
		if sky_lum > 0.0 or _frame == SKY_FRAME * SKY_TRIES: _apply_tint(); _wait = OFF_FRAMES
	_apply_energy()                    # every frame: the flat ambient follows sliders and light zones
	if _wait >= 0:
		_wait -= 1
		if _wait < 0: _apply_rest(); (main.env as Environment).sdfgi_enabled = true

## The light of the sky from straight above, as Godot's own radiance map holds it at its roughest level (what SDFGI's
## rays read). Reads a small picture back from the GPU: once per load.
func _read_sky() -> void:
	var env: Environment = main.env
	if env.sky == null: return
	var img := RenderingServer.sky_bake_panorama(env.sky.get_rid(), env.background_energy_multiplier, true, Vector2i(16, 8))
	if img == null or img.is_empty(): return            # not drawn yet, or headless
	var c := Color()
	for x in 16: c += img.get_pixel(x, 0) / 16.0
	sky_col = c; sky_lum = c.get_luminance()

## The hue of the sky's light. The painted skies are far more saturated than the light of a real one (AL1: hardly any
## red), and the tracks' light was tuned with the flat ambient's colour. So the light, not the visible sky, is moved
## towards that colour by tint_k (1 = all the way, in stops per channel), at the same luminance; but only as far as the
## sky is bluer than the ambient (blue / red, COOL_FULL): a warmer one (sunsets) is what the ambient lacks and stays.
## The sky shaders do it in the pass for the radiance map (AT_CUBEMAP_PASS), which SDFGI's rays read; there too the
## limit below the horizon (LOW_MAX).
func _apply_tint() -> void:
	tint_now = 0.0
	if sky_lum <= 0.0: _tint_text(); return
	var f := (main.env as Environment).ambient_light_color.srgb_to_linear()
	var s := Vector3(sky_col.r, sky_col.g, sky_col.b).maxf(1e-4) / sky_lum
	var a := Vector3(f.r, f.g, f.b).maxf(1e-4) / maxf(f.get_luminance(), 1e-4)
	var cool := log(s.z / s.x / (a.z / a.x)) / log(2.0)
	tint_now = tint_k * smoothstep(0.0, COOL_FULL, cool)
	var t := Color(s.x * pow(a.x / s.x, tint_now), s.y * pow(a.y / s.y, tint_now), s.z * pow(a.z / s.z, tint_now))
	var l := t.get_luminance()
	_set_tint(Color(t.r / l, t.g / l, t.b / l), smoothstep(0.0, 0.25, tint_now), LOW_MAX * sky_lum)
	_tint_text()

func _set_tint(c: Color, amount: float, low := 1.0e6) -> void:
	var sky := (main.env as Environment).sky
	var m := sky.sky_material as ShaderMaterial if sky != null else null
	if m != null: m.set_shader_parameter("gi_tint", Vector4(c.r, c.g, c.b, amount)); m.set_shader_parameter("gi_low", low)

## The energy that puts open ground at the flat ambient's level, x the slider. SDFGI's result as a whole is scaled by
## it, so the sun's share is divided by it again: the bounced sunlight keeps its true relation to the sun. The tunnel
## darkness is left out (ambient_track, not ambient_light_energy): the walls already keep the sky's light out.
func _apply_energy() -> void:
	var env: Environment = main.env; var sl: SceneLight = main.scene_light
	var flat := env.ambient_light_color.srgb_to_linear().get_luminance() * sl.ambient_track
	_level = clampf(flat / sky_lum, LEVEL_MIN, LEVEL_MAX) if sky_lum > 0.0 else 1.0
	if not is_equal_approx(env.sdfgi_energy, _level * energy_k):
		env.sdfgi_energy = _level * energy_k
		_set_indirect(1.0 / _level)
		_label()

## The sun's and the track lamps' share in the GI (the lamps' light reaches the voxels by itself: dynamic lights).
func _set_indirect(e: float) -> void:
	(main.scene_light as SceneLight).sun.light_indirect_energy = e
	for l in (main.track_lights as TrackLights).pool: l.light_indirect_energy = e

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
	_drop_copies()
	var stack: Array[Node] = [main]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		stack.append_array(n.get_children()); _node_added(n)
	for g: Node in (main.flat_root as Node3D).get_children(): _static(g)       # the test ground (its cones and ribbons stand still)
	if main.track_root == null: return
	if main.reimagined.active:                                    # Reimagined: its land, road and buildings (the original model is not drawn)
		for n: Node in main.reimagined.solid_nodes(): _static(n)
		for m: Material in main.reimagined.solid_materials(): _terrain[m] = true
		return
	var water := main.remastered_ocean.strips as Array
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
			if not mi in water and not mi.mesh.surface_get_material(0) in main.track_water.mats:
				if _tunnel_copy(mi): continue
				_static(mi)
				for i in mi.mesh.get_surface_count(): _terrain[mi.get_active_material(i)] = true
	for h: Node in main.remastered_horizon.nodes:              # the land; not its stand-in for the far track, trees, town
		var land := h as MeshInstance3D if is_instance_valid(h) else null
		if land != null and land.visibility_range_begin == 0.0: _static(land)

func _static(n: Node) -> void:
	if n is GeometryInstance3D: (n as GeometryInstance3D).gi_mode = GeometryInstance3D.GI_MODE_STATIC

## A strip of a tunnel (terrain_chunk_<chunk>_...: 4 nodes per chunk) goes into the voxels as a copy with another
## material, never drawn (its visibility range begins beyond everything; the voxel pass ignores that) and without a
## shadow. The copy's shader is the strip's own with VOXEL_CODE at the end: the painted darkness taken out of the
## colour (WALL_ALBEDO), so the lamps' light bounces, and a weak light of its own (_apply_rest). Whatever ray of the
## GI meets a tunnel wall brings that light back: inside the tunnel nearly all do, outdoors hardly any.
func _tunnel_copy(mi: MeshInstance3D) -> bool:
	if not str(mi.name).begins_with("terrain_chunk_") or mi.mesh.get_surface_count() != 1: return false
	var road: TrackRoad = main.road
	var first := int(str(mi.name).get_slice("_", 2)) * CHUNK_NODES; var inside := false
	for k in CHUNK_NODES: inside = inside or TrackModes.is_tunnel(TrackModes.mode_at(road, first + k))
	var m := mi.get_active_material(0) as ShaderMaterial
	if not inside or m == null or m.shader == null or not VOXEL_MARK in m.shader.code: return false
	if not _copy_mats.has(m):
		if not _copy_shaders.has(m.shader):
			var sh := Shader.new()
			sh.code = m.shader.code.replace(VOXEL_MARK, VOXEL_CODE).replace("uniform sampler2D albedo_tex", VOXEL_UNIFORMS + "uniform sampler2D albedo_tex")
			_copy_shaders[m.shader] = sh
		var cm := m.duplicate() as ShaderMaterial; cm.shader = _copy_shaders[m.shader]
		cm.set_shader_parameter("gi_albedo", WALL_ALBEDO)
		_copy_mats[m] = cm
	var c := MeshInstance3D.new(); c.name = "sdfgi_tunnel"; c.mesh = mi.mesh; c.material_override = _copy_mats[m]
	c.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; c.visibility_range_begin = 1.0e6
	(main.track_root as Node3D).add_child(c); c.global_transform = mi.global_transform
	_static(c); _copies.append(c)
	return true

func _drop_copies() -> void:
	for c in _copies:
		if is_instance_valid(c): c.queue_free()
	_terrain.clear(); _copies.clear(); _copy_mats.clear(); _copy_shaders.clear()

## The light the tunnels' walls give off in the voxels: tunnel_k x the flat ambient there (with the track's
## "tunnel_ambient"), so 1 = about today's light deep inside. The other terrain's: shade_k x the flat ambient; a spot
## gets as much of it as the terrain hides of the sky. Stored in the voxels: a change needs new ones (_renew).
func _apply_rest() -> void:
	var sl: SceneLight = main.scene_light
	var c := (main.env as Environment).ambient_light_color.srgb_to_linear() * (sl.ambient_track / _level)
	var f := Vector3(c.r, c.g, c.b)
	for m: Material in _terrain:
		if m is ShaderMaterial: (m as ShaderMaterial).set_shader_parameter("gi_rest", f * shade_k)
	for m: ShaderMaterial in _copy_mats.values(): m.set_shader_parameter("gi_rest", f * (tunnel_k * sl.tunnel_amb_min))
	_tint_text()

func _renew() -> void:
	if on and _wait < 0 and sky_lum > 0.0: (main.env as Environment).sdfgi_enabled = false; _wait = OFF_FRAMES

func _large(n: Node) -> void:
	for c in n.get_children(): _large(c)
	var mi := n as MeshInstance3D
	if mi == null or mi.mesh == null or mi.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY: return
	if (mi.global_transform * mi.mesh.get_aabb()).get_longest_axis_size() >= PROP_MIN: _static(mi)

# --- panel ---

## Graphics tab: "SDFGI" and "SDFGI energy".
func add_controls(box: VBoxContainer) -> void:
	var cb := CheckBox.new(); cb.text = "SDFGI"; cb.focus_mode = Control.FOCUS_NONE; cb.button_pressed = on
	cb.tooltip_text = "Godot's dynamic global illumination instead of the flat ambient light: sky light with shading,\nsunlight bounced off the ground and walls. Costs GPU time; the first switch-on may stutter. --nosdfgi"
	cb.toggled.connect(set_on)
	box.add_child(cb)
	label = PostFx._gold_label("Strength of SDFGI's light; 1 = open ground as bright as with the flat ambient. --sdfgienergy=<x>")
	PostFx._slider_row(box, label, K_MAX, energy_k, func(v: float) -> void:
		energy_k = v; _label()
		if on: _apply_energy())
	tint_label = PostFx._gold_label("How far the colour of SDFGI's sky light goes from the painted sky's to the track's ambient colour\n(only where the sky is bluer; sunsets keep theirs). 0 = as painted. --sdfgitint=<x>")
	PostFx._slider_row(box, tint_label, 1.0, tint_k, func(v: float) -> void:
		tint_k = v; _tint_text()
		if on: _apply_tint())
	tunnel_label = PostFx._gold_label("Light left in tunnels with SDFGI, as a share of the flat ambient; the lamps' bounced light comes on top. --sdfgitunnel=<x>")
	PostFx._slider_row(box, tunnel_label, 1.0, tunnel_k, func(v: float) -> void:
		tunnel_k = v; _tint_text(); _renew())
	shade_label = PostFx._gold_label("Light the terrain gives back where it hides the sky (canyons, cuttings), as a share of the flat ambient.\n0 = only the sky's and the sun's. --sdfgishade=<x>")
	PostFx._slider_row(box, shade_label, SHADE_MAX, shade_k, func(v: float) -> void:
		shade_k = v; _tint_text(); _renew())
	_label(); _tint_text()

func _label() -> void:
	if label != null: label.text = "SDFGI energy × %.2f%s" % [energy_k, " (%.2f)" % (_level * energy_k) if on else ""]

func _tint_text() -> void:
	if tint_label != null: tint_label.text = "SDFGI sky tint × %.2f%s" % [tint_k, " (%.2f)" % tint_now if on else ""]
	if tunnel_label != null: tunnel_label.text = "SDFGI tunnel light × %.2f" % tunnel_k
	if shade_label != null: shade_label.text = "SDFGI shade light × %.2f" % shade_k
