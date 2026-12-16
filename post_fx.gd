## Post and scene rendering extras (Reloaded only, the game has none of them): anti-aliasing (MSAA of the 3D
## viewports, alpha to coverage on the alpha-cut sprites, optional SMAA), screen-space ambient occlusion, the eye
## adaptation at tunnel portals (a road-driven exposure curve), a colour grade per track (LIGHT_SCENE "grade") and
## the per-pixel motion blur (sphynx-owner's Godot Motion Blur addon in addons/, a CompositorEffect on the main camera).
## Every knob: docs/LIGHTING.md section 1.11; the panel rows and the command line: docs/SETUP.md.
##
## main.gd keeps one instance (`post`): build() with the world's Environment, add_viewport() for every 3D viewport
## that shows the scene (the main window, the rear-view mirror), apply() after SceneLight.apply() on a track or variant
## change, update_exposure() every drawn frame from _tunnel_light (the camera's place), sync_mirror() so the mirror's
## own environments (SceneLight.mirror_env / mirror_open_env) show the same post as the main view; attach_camera()
## for the main camera (the motion blur), camera_cut() on a view change or reset.
##
## Third-party code: addons/godot-motion-blur (GuertinSphynxMotionBlur) and addons/easy-compositor, both MIT,
## (c) sphynx-owner; unmodified, see their LICENSE files and README.md "Licence".
class_name PostFx
extends Node

## Anti-aliasing. MSAA smooths the polygon edges of the 3D scene (the track's low-poly silhouettes, the cars, the
## walls against the sky); the alpha-cut surfaces of the track model (the tree lines, fences and signs drawn with the
## track shader: alpha scissor 0.5) get alpha to coverage on top (with MSAA off it has no effect, the cut stays as
## before). ALPHA_EDGE 0: Godot adds it to ALPHA_SCISSOR_THRESHOLD (0.5), so 0 keeps the cut at 0.5; 0.5 made it 1.0 and
## near tree walls / fences vanished (AL1 seg 810). An edge of 0.3 showed dark fringe texels as dots
## in the sky. The roadside props (main.gd _fix_alpha_materials) get the same with edge 0 (Godot's default 0.3 made them
## half transparent).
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

## Motion blur: the "Godot Motion Blur" addon by sphynx-owner (v1.1.2, github.com/sphynx-owner/Godot-Motion-Blur-Addon,
## MIT; on his Easy Compositor addon v1.0.6): a CompositorEffect after the transparent pass. Guertin et al.'s tile-based
## reconstruction ("A Fast and Stable Feature-Aware Motion Blur Filter", 2014) with the author's blending heuristics,
## the camera's turn, travel and the objects' own motion separated per pixel (the turn kept low), an activation
## threshold (slow = sharp) and a cap of twice the tile size. Main camera only: the mirror stays sharp, the HUD and the
## dashboard are 2D on top. docs/LIGHTING.md 1.11.5, table 2.8.
## Shutter: the blur covers what moves in MB_SHUTTER / 60 s (0.5 = a 180° shutter at 60 fps), the same at every frame
## rate: the addon's intensity is set per drawn frame to k × (1/60) / frame time (its own frame-rate handling off, the
## threshold's normalisation off, so the threshold also sees the motion per 1/60 s).
const MB_SHUTTER := 0.5
const MB_SHUTTER_MAX := 1.0            # 1/60 s; above it the smear of the road near the car gets long
const MB_LENGTH_PX := 96               # longest smear (px of the 3D picture) = 2 × the addon's tile size
const MB_LENGTH_MIN := 32              # tile 16, the addon's smallest
const MB_LENGTH_MAX := 120             # tile 60: the tile textures are 8-bit signed (±127 px)
const MB_SAMPLES := 4                  # samples per direction (the addon gathers 4 taps per sample)
const MB_SAMPLES_MIN := 2
const MB_SAMPLES_MAX := 8
const MB_THRESHOLD := 1.0              # % of the picture height: shorter smears are left out (slow = sharp)
const MB_THRESHOLD_MAX := 4.0
const MB_SMOOTHING := 1.25             # % above the threshold over which the smear grows to full (the addon's default)
const MB_TURN := 0.1                   # share of the camera's own turn that blurs (the addon's default)
const MB_TURN_MAX := 0.5
const MB_OBJECTS := 1.0                # share of the objects' own motion (other cars) and of the travel
## Cuts: no blur for CUT_FRAMES drawn frames after a view change, a reset (camera_cut), a camera jump over CUT_JUMP_M
## in one frame; the blur fades out while the camera turns faster than CUT_TURN_LO ... CUT_TURN_HI °/s (the look-back
## turn, the crash camera's spins).
const CUT_FRAMES := 2
const CUT_JUMP_M := 10.0
const CUT_TURN_LO := 120.0
const CUT_TURN_HI := 300.0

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
var motion := GuertinSphynxMotionBlur.new()   # the addon's effect; its fields are set from the mb_* knobs below
var mb_k := MB_SHUTTER                 # panel "Motion blur" (--motionblur=<k>, --nomotionblur)
var mb_length := MB_LENGTH_PX          # panel "Blur length" (--mblength=<px>)
var mb_samples := MB_SAMPLES           # panel "Blur quality" (--mbsamples=<n>)
var mb_threshold := MB_THRESHOLD       # panel "Blur threshold" (--mbthreshold=<%>)
var mb_turn := MB_TURN                 # panel "Blur from turning" (--mbturn=<k>)
var cam: Camera3D                      # attach_camera: the main camera (the cut detection reads it)
var _cut_frames := 0                   # > 0: no blur (a view change, reset, jump); counted down per drawn frame
var _last_cam := Transform3D()
var _have_last_cam := false
var _mb_dt := 1.0 / 60.0               # smoothed frame time (s) for the shutter
var _last_draw_us := 0
var mb_label: Label
var mb_len_label: Label
var mb_samples_label: Label
var mb_thr_label: Label
var mb_turn_label: Label
var grade_label: Label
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
		if a.begins_with("--motionblur="): mb_k = clampf(float(a.substr(13)), 0.0, MB_SHUTTER_MAX)
		if a.begins_with("--mblength="): mb_length = clampi(int(a.substr(11)), MB_LENGTH_MIN, MB_LENGTH_MAX)
		if a.begins_with("--mbsamples="): mb_samples = clampi(int(a.substr(12)), MB_SAMPLES_MIN, MB_SAMPLES_MAX)
		if a.begins_with("--mbthreshold="): mb_threshold = clampf(float(a.substr(14)), 0.0, MB_THRESHOLD_MAX)
		if a.begins_with("--mbturn="): mb_turn = clampf(float(a.substr(9)), 0.0, MB_TURN_MAX)
	if "--nomsaa" in args: aa_index = 0
	if "--smaa" in args: smaa = true
	if "--nossao" in args: ao_k = 0.0
	if "--noexposure" in args: exp_k = 0.0
	if "--nograde" in args: grade_k = 0.0
	if "--nomotionblur" in args: mb_k = 0.0
	# the addon's effect: fixed settings (see MB_* above); MSAA: the depth and colour resolved before it runs
	motion.access_resolved_depth = true; motion.access_resolved_color = true
	motion.framerate_independent = false; motion.uncapped_independence = false
	motion.disable_activation_normalization = true
	motion.multiplier_camera_movement = MB_OBJECTS; motion.multiplier_object_movement = MB_OBJECTS
	motion.activation_smoothing = MB_SMOOTHING
	_apply_mb()

## The world's environment: the fixed SSAO values (strength and on / off follow apply_ao).
func build(e: Environment) -> void:
	env = e
	e.ssao_radius = AO_RADIUS; e.ssao_power = AO_POWER; e.ssao_detail = AO_DETAIL
	e.ssao_horizon = AO_HORIZON; e.ssao_sharpness = AO_SHARPNESS; e.ssao_light_affect = AO_LIGHT_AFFECT
	apply_ao()

## The main camera gets the motion blur (only it: the mirror's camera has no compositor, its picture stays sharp).
func attach_camera(c: Camera3D) -> void:
	cam = c
	var comp := Compositor.new(); comp.compositor_effects = [motion]
	c.compositor = comp
	if not RenderingServer.frame_pre_draw.is_connected(_pre_draw): RenderingServer.frame_pre_draw.connect(_pre_draw)

## A view change, a reset, a teleport: no motion blur over the jump.
func camera_cut() -> void:
	_cut_frames = CUT_FRAMES

## Right before each drawn frame (after every _process, so the camera stands where it is drawn): the cut detection
## and the shutter for this frame's time (also paused: the picture stands, the motion vectors are 0).
func _pre_draw() -> void:
	if cam == null or not is_instance_valid(cam): return
	var now := Time.get_ticks_usec()
	var dt := clampf((now - _last_draw_us) * 1e-6, 1.0 / 240.0, 1.0 / 20.0) if _last_draw_us > 0 else 1.0 / 60.0
	_last_draw_us = now
	_mb_dt += (dt - _mb_dt) * 0.2          # a few frames' mean: the shutter does not flicker with the frame pacing
	var x := cam.get_camera_transform()
	var fade := 1.0
	if _have_last_cam:
		if x.origin.distance_to(_last_cam.origin) > CUT_JUMP_M: _cut_frames = maxi(_cut_frames, CUT_FRAMES)
		var turn := rad_to_deg((_last_cam.basis.orthonormalized().inverse() * x.basis.orthonormalized()).get_rotation_quaternion().get_angle())
		fade = 1.0 - smoothstep(CUT_TURN_LO, CUT_TURN_HI, turn / dt)
	_last_cam = x; _have_last_cam = true
	var on := mb_k > 0.0 and _cut_frames == 0 and fade > 0.0
	if _cut_frames > 0: _cut_frames -= 1
	motion.enabled = on
	motion.intensity = mb_k * fade * (1.0 / 60.0) / _mb_dt

## The knobs into the addon's effect.
func _apply_mb() -> void:
	motion.enabled = mb_k > 0.0
	motion.intensity = mb_k
	@warning_ignore("integer_division")
	motion.tile_size = mb_length / 2
	motion.samples = mb_samples
	motion.activation_threshold = mb_threshold
	motion.multiplier_camera_rotation = mb_turn
	if mb_label == null: return
	mb_label.text = "Motion blur %.2f%s" % [mb_k, " (off)" if mb_k <= 0.0 else " (shutter 1/%d s)" % roundi(60.0 / mb_k)]
	mb_len_label.text = "Blur max length %d px" % mb_length
	mb_samples_label.text = "Blur quality %d samples" % mb_samples
	mb_thr_label.text = "Blur threshold %.2f %%" % mb_threshold
	mb_turn_label.text = "Blur from turning × %.2f" % mb_turn

func set_motion_blur(v: float) -> void:
	mb_k = v; _apply_mb()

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

static func _slider_row(box: VBoxContainer, l: Label, hi: float, v: float, on_change: Callable, lo := 0.0, step := 0.05) -> void:
	var sl := HSlider.new(); sl.min_value = lo; sl.max_value = hi; sl.step = step; sl.value = v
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

## Section "Lights, glow & post": "Ambient occlusion", "Colour grade", the motion blur's five rows.
func add_post_controls(box: VBoxContainer) -> void:
	ao_label = _gold_label("Contact shading under the cars, at wall feet and in corners (SSAO); 0 = off. --ssao=<k>, --nossao")
	_slider_row(box, ao_label, AO_K_MAX, ao_k, func(v: float) -> void: ao_k = v; apply_ao())
	grade_label = _gold_label("The track's colour grade (LIGHT_SCENE \"grade\") × k; 0 = neutral. --grade=<k>, --nograde")
	_slider_row(box, grade_label, GRADE_K_MAX, grade_k, func(v: float) -> void: grade_k = v; apply_grade())
	mb_label = _gold_label("Motion blur: the shutter in 1/60 s (0.5 = 1/120 s); the blur covers what moves in that time.\nThe own car, dashboard, HUD and mirror stay sharp. 0 = off. --motionblur=<k>, --nomotionblur")
	_slider_row(box, mb_label, MB_SHUTTER_MAX, mb_k, set_motion_blur)
	mb_len_label = _gold_label("Longest smear in pixels of the 3D picture (the road right next to the car at speed). --mblength=<px>")
	_slider_row(box, mb_len_label, MB_LENGTH_MAX, mb_length, func(v: float) -> void: mb_length = int(v); _apply_mb(), MB_LENGTH_MIN, 2)
	mb_samples_label = _gold_label("Samples along the smear: more = smoother long smears, a little more GPU time. --mbsamples=<n>")
	_slider_row(box, mb_samples_label, MB_SAMPLES_MAX, mb_samples, func(v: float) -> void: mb_samples = int(v); _apply_mb(), MB_SAMPLES_MIN, 1)
	mb_thr_label = _gold_label("Smears shorter than this (% of the picture height) are left out, longer ones fade in over the next\n1.25 %: slow motion (the far scenery, what the eye follows) stays sharp. 0 = all blur. --mbthreshold=<%>")
	_slider_row(box, mb_thr_label, MB_THRESHOLD_MAX, mb_threshold, func(v: float) -> void: mb_threshold = v; _apply_mb())
	mb_turn_label = _gold_label("Share of the camera's own turn that blurs (steering, the chase camera swinging); 0 = only\nthe travel and other cars blur. --mbturn=<k>")
	_slider_row(box, mb_turn_label, MB_TURN_MAX, mb_turn, func(v: float) -> void: mb_turn = v; _apply_mb(), 0.0, 0.01)
	apply_ao(); apply_grade(); _apply_mb()

## Section "Sun, shadows & exposure": "Eye adaptation".
func add_exposure_control(box: VBoxContainer) -> void:
	exp_label = _gold_label("Short glare driving out of a long tunnel, mild dimming driving in; settled, the exposure is 1.\n0 = off. --exposure=<k>, --noexposure")
	_slider_row(box, exp_label, EXP_K_MAX, exp_k, func(v: float) -> void:
		exp_k = v; exp_label.text = "Eye adaptation × %.2f%s" % [v, " (off)" if v <= 0.0 else ""])
	exp_label.text = "Eye adaptation × %.2f%s" % [exp_k, " (off)" if exp_k <= 0.0 else ""]
