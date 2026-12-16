## Post and scene rendering extras (Reloaded only, the game has none of them): anti-aliasing (MSAA of the 3D
## viewports, alpha to coverage on the alpha-cut sprites, optional SMAA), screen-space ambient occlusion, the eye
## adaptation at tunnel portals (a road-driven exposure curve), a colour grade per track (LIGHT_SCENE "grade") and
## the per-pixel motion blur (motion_blur.gd, a CompositorEffect on the main camera).
## Every knob: docs/LIGHTING.md section 1.11; the panel rows and the command line: docs/SETUP.md.
##
## main.gd keeps one instance (`post`): build() with the world's Environment, add_viewport() for every 3D viewport
## that shows the scene (the main window, the rear-view mirror), apply() after SceneLight.apply() on a track or variant
## change, update_exposure() every drawn frame from _tunnel_light (the camera's place), sync_mirror() so the mirror's
## own environments (SceneLight.mirror_env / mirror_open_env) show the same post as the main view; attach_camera()
## for the main camera (the motion blur), camera_cut() on a view change or reset.
class_name PostFx
extends Node

## Anti-aliasing. MSAA smooths the polygon edges of the 3D scene (the track's low-poly silhouettes, the cars, the
## walls against the sky); the alpha-cut surfaces of the track model (the tree lines, fences and signs drawn with the
## track shader: alpha scissor 0.5) get alpha to coverage on top (with MSAA off it has no effect, the cut stays as
## before). ALPHA_EDGE 0: Godot adds it to ALPHA_SCISSOR_THRESHOLD (0.5), so 0 keeps the cut at 0.5; 0.5 made it 1.0 and
## near tree walls / fences vanished (AL1 seg 810). An edge of 0.3 showed dark fringe texels as dots
## in the sky. The roadside props (StandardMaterial3D sprites) keep the plain cut: Godot's alpha to coverage made the
## near trees half transparent there (2026-12-15, likely the same added edge; not retried, docs/LIGHTING.md 1.11.1).
## SMAA (a screen-space filter over the finished picture) is off by default: on top of MSAA it hardly finds an edge
## left, and it also softens the painted textures' own pixel steps (lettering, road lines), docs/LIGHTING.md 1.11.1.
const AA_MODES := [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X, Viewport.MSAA_8X]
const AA_NAMES := ["Off", "MSAA 2x", "MSAA 4x", "MSAA 8x"]
const AA_DEFAULT := 2          # index into AA_MODES: MSAA 4x
const ALPHA_EDGE := 0.0        # Godot's ALPHA_ANTIALIASING_EDGE

## Ambient occlusion (Godot's SSAO). Subtle contact shading: under the cars, at the feet of walls and barriers, in the
## corners of tunnel portals and buildings. It darkens the ambient part of the light (AO_LIGHT_AFFECT also a little of
## the sun's, so the contact shade shows in sunlight too, where the ambient is only about 0.4 of the light). The sky
## (the painted horizon) has no depth and is never touched. Intensity × the panel's "Ambient occlusion" (0 = off).
const AO_RADIUS := 1.2         # m: reach of the occlusion (a car's sill height; larger rings the low-poly hills)
const AO_INTENSITY := 1.6
const AO_POWER := 1.6          # > 1 keeps the open, almost flat ground clean (only real creases darken)
const AO_DETAIL := 0.3         # the small-scale pass (Godot 0 ... 5): low, the textures carry the detail
const AO_HORIZON := 0.08       # ignores occluders flatter than this (kills the faint shading on gentle slopes)
const AO_SHARPNESS := 0.98
const AO_LIGHT_AFFECT := 0.2   # share of the direct light (sun, lamps) the occlusion darkens too
const AO_K_MAX := 2.0
## Screen-space indirect light (SSIL) was tried and left out: on CY1 it changed the picture by 0.17 of 255 on average
## (docs/LIGHTING.md 1.11.2); the textures are painted with their bounce light already.

## Eye adaptation (exposure). Not Godot's auto exposure: that measures the picture and drives every scene to the
## same mean brightness, so it would lift the deliberately dark (painted) tunnels and shift the painted sky for good.
## Here the road says what the eye sees: a scene luminance from the camera's depth into a long tunnel
## (TrackModes.tunnel_depth; runs shorter than EXP_RUN_MIN_M, bridges and arches, count nothing, full from
## EXP_RUN_FULL_M), 1 outside, EXP_TUNNEL_LUM deep inside. The eye's adapted level follows it in log space (faster to
## brightness, EXP_TAU_BRIGHT; slower to the dark, EXP_TAU_DARK); exposure = (scene / adapted)^EXP_STRENGTH, clamped
## to EXP_MIN ... EXP_MAX. Settled, scene = adapted and the exposure is exactly 1: the tunnels keep their darkness, the
## sky its colours; only the change is seen (a short glare driving out, a mild dimming driving in). One value for
## the whole frame, also the rear-view mirror (the same eye), so nothing pumps on its own. × the panel's
## "Eye adaptation" (0 = off: exposure 1 always).
const EXP_TUNNEL_LUM := 0.35
const EXP_DEPTH_RAMP_M := 15.0
const EXP_RUN_MIN_M := 50.0
const EXP_RUN_FULL_M := 70.0
const EXP_TAU_BRIGHT := 0.7    # s
const EXP_TAU_DARK := 1.0      # s
const EXP_STRENGTH := 0.5
const EXP_MIN := 0.85
const EXP_MAX := 1.35
const EXP_K_MAX := 2.0

## Colour grade (LIGHT_SCENE "grade" of the track / variant, field by field over GRADE_NEUTRAL; none = neutral):
## brightness, contrast, saturation (Godot's adjustments, after the tonemapper) and a per-channel curve
## out = lift + in × (gain - lift) (a GradientTexture1D as the colour correction): gain tints the highlights, lift the
## shadows. The whole frame including the painted sky. × the panel's "Colour grade" (0 = neutral, 1 = as listed).
const GRADE_NEUTRAL := {"brightness": 1.0, "contrast": 1.0, "saturation": 1.0,
	"gain": Color(1, 1, 1), "lift": Color(0, 0, 0)}
const GRADE_K_MAX := 2.0

var env: Environment                   # the world's environment (main.gd)
var scene_light: SceneLight            # LIGHT_SCENE of the loaded track, the mirror's environments
var viewports: Array[Viewport] = []    # add_viewport: MSAA / SMAA go to each
var aa_index := AA_DEFAULT             # panel "Anti-aliasing" (--msaa=0|2|4|8, --nomsaa)
var smaa := false                      # panel "SMAA" (--smaa)
var ao_k := 1.0                        # panel "Ambient occlusion" (--ssao=<k>, --nossao)
var exp_k := 1.0                       # panel "Eye adaptation" (--exposure=<k>, --noexposure)
var grade_k := 1.0                     # panel "Colour grade" (--grade=<k>, --nograde)
var exposure := 1.0                    # the exposure in use (update_exposure)
var adapted := NAN                     # log of the eye's adapted luminance (NAN: snaps to the scene on the next frame)
var scene_lum := 1.0                   # the scene luminance of the last frame (for tuning)
var motion := MotionBlur.new()        # panel "Motion blur" (--motionblur=<k>, --nomotionblur)
var grade_label: Label
var mb_label: Label
var ao_label: Label
var exp_label: Label
var _grad := Gradient.new()
var _grad_tex := GradientTexture1D.new()

func _init() -> void:
	_grad_tex.gradient = _grad; _grad_tex.use_hdr = true; _grad_tex.width = 256
	var args := OS.get_cmdline_user_args()
	for a in args:
		if a.begins_with("--msaa="): aa_index = maxi([0, 2, 4, 8].find(int(a.substr(7))), 0)
		if a.begins_with("--ssao="): ao_k = clampf(float(a.substr(7)), 0.0, AO_K_MAX)
		if a.begins_with("--exposure="): exp_k = clampf(float(a.substr(11)), 0.0, EXP_K_MAX)
		if a.begins_with("--grade="): grade_k = clampf(float(a.substr(8)), 0.0, GRADE_K_MAX)
		if a.begins_with("--motionblur="): motion.k = clampf(float(a.substr(13)), 0.0, MotionBlur.K_MAX)
		if a.begins_with("--mbdebug="): motion.debug = int(a.substr(10))
	if "--nomsaa" in args: aa_index = 0
	if "--smaa" in args: smaa = true
	if "--nossao" in args: ao_k = 0.0
	if "--noexposure" in args: exp_k = 0.0
	if "--nograde" in args: grade_k = 0.0
	if "--nomotionblur" in args: motion.k = 0.0
	motion.enabled = motion.k > 0.0 or motion.debug != 0

## The world's environment: the fixed SSAO values (strength and on / off follow apply_ao).
func build(e: Environment) -> void:
	env = e
	e.ssao_radius = AO_RADIUS; e.ssao_power = AO_POWER; e.ssao_detail = AO_DETAIL
	e.ssao_horizon = AO_HORIZON; e.ssao_sharpness = AO_SHARPNESS; e.ssao_light_affect = AO_LIGHT_AFFECT
	apply_ao()

## The main camera gets the motion blur (only it: the mirror's picture stays sharp, see motion_blur.gd).
func attach_camera(c: Camera3D) -> void:
	var comp := Compositor.new(); comp.compositor_effects = [motion]
	c.compositor = comp

## A view change, a reset, a teleport: no motion blur over the jump.
func camera_cut() -> void:
	motion.cut()

## Per drawn frame (also paused: the picture stands, the motion vectors are 0): the frame time the motion vectors span.
func _process(dt: float) -> void:
	motion.frame_dt = dt; motion.serial += 1

func set_motion_blur(v: float) -> void:
	motion.k = v; motion.enabled = v > 0.0 or motion.debug != 0
	if mb_label != null: mb_label.text = "Motion blur × %.2f%s" % [v, " (off)" if v <= 0.0 else ""]

## A 3D viewport showing the scene (the main window, the mirror): it gets the anti-aliasing.
func add_viewport(vp: Viewport) -> void:
	viewports.append(vp); apply_aa()

func apply_aa() -> void:
	for vp in viewports:
		vp.msaa_3d = AA_MODES[aa_index]
		vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_SMAA if smaa else Viewport.SCREEN_SPACE_AA_DISABLED

func apply_ao() -> void:
	env.ssao_enabled = ao_k > 0.0; env.ssao_intensity = AO_INTENSITY * ao_k
	if ao_label != null: ao_label.text = "Ambient occlusion × %.2f%s" % [ao_k, " (off)" if ao_k <= 0.0 else ""]
	sync_mirror()

## The shader lines for alpha to coverage in a spatial shader with alpha scissor (track_material.gd TRACK_SHADER):
## the render mode and the fragment lines (`tex` = the albedo sampler, the UV in texels for the coverage ramp).
const A2C_RENDER_MODE := ", alpha_to_coverage_and_one"
static func a2c_fragment(tex: String) -> String:
	return "ALPHA_ANTIALIASING_EDGE = %.3f; ALPHA_TEXTURE_COORDINATE = UV * vec2(textureSize(%s, 0));" % [ALPHA_EDGE, tex]

## On a track or variant change (after SceneLight.apply): the track's grade, the adaptation snaps to the new place.
func apply() -> void:
	adapted = NAN
	apply_grade()

## The colour grade of the loaded track and variant × grade_k into the environment (and the mirror's copies).
func apply_grade() -> void:
	var g := grade_values(scene_light.light_scene(scene_light.track_name, scene_light.variant) if scene_light.track_name != "" else {}, grade_k)
	var neutral := g == GRADE_NEUTRAL
	env.adjustment_enabled = not neutral
	env.adjustment_brightness = g.brightness; env.adjustment_contrast = g.contrast; env.adjustment_saturation = g.saturation
	if g.gain == GRADE_NEUTRAL.gain and g.lift == GRADE_NEUTRAL.lift:
		env.adjustment_color_correction = null
	else:
		_grad.offsets = PackedFloat32Array([0.0, 1.0])
		_grad.colors = PackedColorArray([g.lift, g.gain])
		env.adjustment_color_correction = _grad_tex
	if grade_label != null:
		var ls := scene_light.light_scene(scene_light.track_name, scene_light.variant)
		grade_label.text = "Colour grade × %.2f (%s)" % [grade_k, "track's" if ls.has("grade") else "track neutral"]
	sync_mirror()

## LIGHT_SCENE entry `ls`'s "grade" over GRADE_NEUTRAL, moved k of the way from neutral (k 0 = neutral, 1 = as listed).
static func grade_values(ls: Dictionary, k: float) -> Dictionary:
	var g: Dictionary = GRADE_NEUTRAL.duplicate()
	g.merge(ls.get("grade", {}), true)
	if k == 1.0: return g
	var out := {}
	for f in GRADE_NEUTRAL:
		var n = GRADE_NEUTRAL[f]
		if n is Color: out[f] = (n as Color).lerp(g[f], k)
		else: out[f] = lerpf(n, g[f], k)
	return out

## The eye's view of the scene at the camera (segment `seg`, plan position p): 1 outside, down to EXP_TUNNEL_LUM
## deep in a long tunnel (see EXP_* above).
static func scene_luminance(road: TrackRoad, seg: int, p: Vector2) -> float:
	if road == null or road.mode.is_empty(): return 1.0
	var runs := TrackModes.tunnel_runs(road)
	var i := road.node(seg)
	var run_w := smoothstep(EXP_RUN_MIN_M, EXP_RUN_FULL_M, float(runs.len[i]))
	if run_w <= 0.0: return 1.0
	var w := run_w * smoothstep(0.0, EXP_DEPTH_RAMP_M, TrackModes.tunnel_depth(road, seg, p))
	return lerpf(1.0, EXP_TUNNEL_LUM, w)

## One step of the eye adaptation (`dt` s, scene luminance `lum`): the adapted level towards it, the exposure from the
## two. Returns the exposure (also in `exposure`) and puts it into the environment and the mirror's copies.
func update_exposure(dt: float, lum: float) -> float:
	scene_lum = lum
	var l := log(maxf(lum, 1e-3))
	if is_nan(adapted) or exp_k <= 0.0: adapted = l
	elif dt > 0.0:
		var tau := EXP_TAU_BRIGHT if l > adapted else EXP_TAU_DARK
		adapted += (l - adapted) * (1.0 - exp(-dt / tau))
	var e := clampf(exp(EXP_STRENGTH * exp_k * (l - adapted)), EXP_MIN if exp_k > 0.0 else 1.0, EXP_MAX if exp_k > 0.0 else 1.0)
	if e != exposure or env.tonemap_exposure != e:
		exposure = e; env.tonemap_exposure = e
		for me in _mirror_envs(): me.tonemap_exposure = e
	return e

## The mirror's own environments (SceneLight; copies of the world's made at some earlier moment) get the same post.
func sync_mirror() -> void:
	for me in _mirror_envs():
		for p in ["ssao_enabled", "ssao_intensity", "adjustment_enabled", "adjustment_brightness",
				"adjustment_contrast", "adjustment_saturation", "adjustment_color_correction", "tonemap_exposure"]:
			me.set(p, env.get(p))

func _mirror_envs() -> Array[Environment]:
	var out: Array[Environment] = []
	if scene_light == null: return out
	for me: Environment in [scene_light.mirror_env, scene_light.mirror_open_env]:
		if me != null: out.append(me)
	return out

## ---- Game panel rows ----

static func _gold_label(tip: String) -> Label:
	var l := Label.new(); l.add_theme_font_size_override("font_size", 13)
	l.add_theme_color_override("font_color", Color(1, 0.85, 0.3))
	l.tooltip_text = tip; l.mouse_filter = Control.MOUSE_FILTER_PASS
	return l

static func _slider_row(box: VBoxContainer, l: Label, hi: float, v: float, on_change: Callable) -> void:
	var sl := HSlider.new(); sl.min_value = 0.0; sl.max_value = hi; sl.step = 0.05; sl.value = v
	sl.focus_mode = Control.FOCUS_NONE; sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sl.size_flags_vertical = Control.SIZE_SHRINK_CENTER; sl.tooltip_text = l.tooltip_text
	sl.value_changed.connect(on_change)
	var row := HBoxContainer.new(); box.add_child(row); row.add_child(l); row.add_child(sl)

## Section "Scenery & rendering": "Anti-aliasing" Off / MSAA 2x / 4x / 8x and "SMAA".
func add_aa_controls(box: VBoxContainer) -> void:
	var l := _gold_label("Smooths the polygon edges (MSAA) and, with MSAA on, the edges of the cut-out sprites\n(trees, fences: alpha to coverage). --msaa=0|2|4|8, --nomsaa")
	l.text = "Anti-aliasing"
	var ob := OptionButton.new(); ob.focus_mode = Control.FOCUS_NONE; ob.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for t in AA_NAMES: ob.add_item(t)
	ob.select(aa_index); ob.tooltip_text = l.tooltip_text
	ob.item_selected.connect(func(i: int) -> void: aa_index = i; apply_aa())
	var sm := CheckBox.new(); sm.text = "SMAA"; sm.focus_mode = Control.FOCUS_NONE; sm.button_pressed = smaa
	sm.tooltip_text = "A screen-space edge filter on top (off by default: it also softens the textures). --smaa"
	sm.toggled.connect(func(on: bool) -> void: smaa = on; apply_aa())
	var row := HBoxContainer.new(); box.add_child(row)
	for w: Control in [l, ob, sm]: row.add_child(w)

## Section "Lights, glow & post": "Ambient occlusion", "Colour grade", "Motion blur".
func add_post_controls(box: VBoxContainer) -> void:
	ao_label = _gold_label("Contact shading under the cars, at wall feet and in corners (SSAO); 0 = off. --ssao=<k>, --nossao")
	_slider_row(box, ao_label, AO_K_MAX, ao_k, func(v: float) -> void: ao_k = v; apply_ao())
	grade_label = _gold_label("The track's colour grade (LIGHT_SCENE \"grade\") × k; 0 = neutral. --grade=<k>, --nograde")
	_slider_row(box, grade_label, GRADE_K_MAX, grade_k, func(v: float) -> void: grade_k = v; apply_grade())
	mb_label = _gold_label("Soft blur of what moves fast across the picture (the scenery at speed, other cars); the own car,\ndashboard and HUD stay sharp, slow = none. 0 = off. --motionblur=<k>, --nomotionblur")
	_slider_row(box, mb_label, MotionBlur.K_MAX, motion.k, set_motion_blur)
	apply_ao(); apply_grade(); set_motion_blur(motion.k)

## Section "Sun, shadows & exposure": "Eye adaptation".
func add_exposure_control(box: VBoxContainer) -> void:
	exp_label = _gold_label("Short glare driving out of a long tunnel, mild dimming driving in; settled, the exposure is 1.\n0 = off. --exposure=<k>, --noexposure")
	_slider_row(box, exp_label, EXP_K_MAX, exp_k, func(v: float) -> void:
		exp_k = v; exp_label.text = "Eye adaptation × %.2f%s" % [v, " (off)" if v <= 0.0 else ""])
	exp_label.text = "Eye adaptation × %.2f%s" % [exp_k, " (off)" if exp_k <= 0.0 else ""]
