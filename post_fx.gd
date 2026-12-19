## Post and scene rendering extras (Reloaded only, the game has none of them): anti-aliasing (MSAA of the 3D
## viewports, alpha to coverage on the alpha-cut sprites, optional SMAA; or temporal: TAA / FSR 2), screen-space ambient occlusion, the eye
## adaptation at tunnel portals (a road-driven exposure curve), a colour grade per track (LIGHT_SCENE "grade"), and
## the CompositorEffects on the main camera: the road reflections (road_reflections.gd, owned here, driven by
## TrackMaterial's "Road gloss"), the speed blur (speed_blur.gd, our own depth-aware view blur, on by default), the sun
## glare (sun_glare.gd) and the vignette (vignette.gd).
## Every knob: docs/LIGHTING.md section 1.11; the panel rows and the command line: docs/SETUP.md.
##
## main.gd keeps one instance (`post`): build() with the world's Environment, add_viewport() for every 3D viewport
## that shows the scene (the main window, the rear-view mirror), apply() after SceneLight.apply() on a track or variant
## change, update_exposure() every drawn frame from _tunnel_light (the camera's place), sync_mirror() so the mirror's
## own environments (SceneLight.mirror_env / mirror_open_env) show the same post as the main view; attach_camera()
## for the main camera (reflections, speed blur, sun glare, vignette), camera_cut() on a view change or reset,
## set_speed_blur_view() per drawn frame (the car's speed, which view, the drawn car's box).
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
## Temporal modes (2026-12-17, docs/GRAPHICS.md "Anti-aliasing modes"): "TAA" = Godot's temporal anti-aliasing,
## "FSR 2" = AMD FidelityFX Super Resolution 2.2 as the 3D scaler at the panel's render scale (1 = native: pure
## anti-aliasing). Both jitter the picture by a part of a pixel every frame and add the frames up along the motion
## vectors: every edge is smoothed, also the alpha-cut leaves (which MSAA only reaches through alpha to coverage) and
## what is smaller than a pixel; the price is a softer picture and ghosting behind what moves fast or has no motion
## vectors (blended surfaces: smoke, glass, skid marks). No MSAA with them (alpha to coverage then does nothing: the
## plain cut, resolved over time) and no SMAA. The rear-view mirror gets TAA in both (a second FSR 2 context for a few
## thousand pixels is not worth its memory). While one is on, the plants' dissolve pattern moves every frame
## (the global shader uniform `temporal_dither`, project.godot [shader_globals]), so the pattern adds up to an even
## cross-fade; with the other modes it is 0 and the pattern stands, as before.
const AA_MODES := [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X, Viewport.MSAA_8X, Viewport.MSAA_DISABLED, Viewport.MSAA_DISABLED]
const AA_NAMES := ["Off", "MSAA 2x", "MSAA 4x", "MSAA 8x", "TAA", "FSR 2"]
const AA_KEYS := ["off", "msaa2", "msaa4", "msaa8", "taa", "fsr2"]    # --aa=<key>
const AA_DEFAULT := 5          # index into AA_MODES: FSR 2 (native, as AA; MSAA 4x until 2026-12-17)
const AA_TAA := 4
const AA_FSR2 := 5
const ALPHA_EDGE := 0.0        # Godot's ALPHA_ANTIALIASING_EDGE
## FSR 2's own sharpening pass (RCAS) after the temporal resolve: Godot's fsr_sharpness, 0 = sharpest ... 2 = none.
## Godot's default 0.2 is meant for upscaling; at native resolution it rings on leaves and road lines. 1.5 since the
## flicker round (1 before): the sharpening amplifies FSR 2's flicker on foliage about as much as it sharpens (1.5:
## flicker -8 %, the road texture's fine contrast -9 %; none: -22 % / -25 %; docs/GRAPHICS.md "Flicker of a still picture").
const FSR_SHARPNESS := 1.5
const FSR_SHARPNESS_MAX := 2.0
## The plants' far cards (impostors, forest, far woods) read their picture this many mip levels coarser while FSR 2
## is on (global shader uniform `card_bias`, ModernProps.CARD_TEXEL; 0 in the other modes): FSR 2 at native size
## does not settle on cut-out detail smaller than a pixel, it flickers in a still picture. 1 halves the cards'
## flicker and keeps the leafy outline; 2 and more are calmer still but turn the crowns into blobs.
const CARD_BIAS := 1.0
const DITHER_STEP := 5.588238  # px the dissolve pattern moves per frame in the temporal modes (a 64 frame cycle)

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
## "green_sat", "green_hue" (2026-12-18, the modern look's postcard grade): the saturation (x) of the yellows and
## greens (hue 50 ... 150 degrees, soft edges) and a hue shift of the greens (degrees, negative = towards gold; full
## from 75 to 140 degrees, none below 50 and above 165). With either set the curve and both go into one 3D lookup
## table instead of the 1D curve.
const GRADE_NEUTRAL := {"brightness": 1.0, "contrast": 1.0, "saturation": 1.0,
	"gain": Color(1, 1, 1), "lift": Color(0, 0, 0), "green_sat": 1.0, "green_hue": 0.0}
const LUT_N := 24
const GRADE_K_MAX := 2.0

## Look (2026-12-16, docs/LIGHTING.md 1.11.7): "Classic" = the calibration up to then, unchanged (linear tonemapper,
## exposure 1, the track's grade alone, no vignette); "Modern" (default) = a film curve and a base grade under the
## track's: Godot's AgX tonemapper (white LOOK_AGX_WHITE, contrast LOOK_AGX_CONTRAST) at exposure LOOK_EXPOSURE (× the
## eye adaptation), then the base contrast / saturation (× the track grade's: Godot has one set of adjustments, and
## contrast and saturation around fixed pivots compose exactly as products) and the vignette (vignette.gd).
## Calibration (2026-12-16, a model of Godot 4.6's AgX shader over the horizon pictures and track textures): a level
## sunlit surface (L 1) keeps its mean brightness (sRGB luminance -0.1 / 255), the painted sky gets +4 / 255, the
## colours about 10 ... 25 % more chroma (sRGB max - min), shadows (L 0.4) 10 % more spread, and what clipped above 1
## (steep sunlit faces, the coat's glint, lamps, neon) rolls off instead. AgX white 3: Godot's default 16.3 greys the
## whole picture (1.0 -> 203 / 255 at exposure 1). AgX contrast 1.25 (Godot's default): higher crushes the darks of
## the night tracks (1.4: a 0.01 grey drops from 25 to 3 / 255).
## Bloom: Godot's glow sees the exposed picture, so its threshold is GLOW_HDR_THRESHOLD × LOOK_EXPOSURE in Modern (the
## same pixels bloom as in Classic). Eye adaptation: the glare driving out may reach LOOK_EXP_MAX instead of EXP_MAX
## (the curve rolls it off where the linear tonemapper clipped the sky white at once).
const LOOK_NAMES := ["Classic", "Modern"]
const LOOK_DEFAULT := 1
const LOOK_AGX_WHITE := 3.0
const LOOK_AGX_WHITE_MIN := 2.0       # Godot's minimum
const LOOK_AGX_WHITE_MAX := 16.0
const LOOK_AGX_CONTRAST := 1.25
const LOOK_AGX_CONTRAST_MIN := 1.0
const LOOK_AGX_CONTRAST_MAX := 2.0
const LOOK_EXPOSURE := 1.25
const LOOK_EXPOSURE_MIN := 0.5
const LOOK_EXPOSURE_MAX := 2.0
const LOOK_CONTRAST := 1.08
const LOOK_CONTRAST_MIN := 0.8
const LOOK_CONTRAST_MAX := 1.3
const LOOK_SATURATION := 1.2
const LOOK_SATURATION_MAX := 1.6
const LOOK_VIGNETTE := 0.3
const LOOK_VIGNETTE_MAX := 1.0
const LOOK_EXP_MAX := 1.5

## Cuts: for CUT_FRAMES drawn frames after a view change, a reset (camera_cut) or a camera jump over CUT_JUMP_M in one
## frame there is no speed blur and the sun glare's visibility snaps instead of easing (nothing dragged over the jump);
## the speed blur fades out while the camera turns faster than CUT_TURN_LO ... CUT_TURN_HI °/s (the look-back turn, the
## crash camera's spins).
const CUT_FRAMES := 2
const CUT_JUMP_M := 10.0
const CUT_TURN_LO := 120.0
const CUT_TURN_HI := 300.0

## Speed blur (speed_blur.gd, docs/LIGHTING.md 1.11.6): the racing games' view blur. Streaks along the lines from the
## focus of expansion (where the camera moves: its own travel direction, eased over SB_DIR_TAU and held within
## SB_DIR_MAX_DEG of straight ahead), length = SB_AMOUNT × the speed weight × the pixel's offset from that point × the
## depth share (full up to `sb_near` m, ∝ 1 / depth beyond, at least `sb_far`), capped at SB_MAX_LEN of the picture
## height; none inside the clear ellipse (radius `sb_centre`, picture edge = 1), full `sb_soft` further out. Speed
## weight = k × smoothstep(start, full) of the player car's speed, eased over SB_TAU s (no pop; 0 at once on a cut, then
## back over SB_TAU). Off for the cuts above, while looking back (B), in the crash's road camera; fades in fast turns
## (CUT_TURN_LO / HI). The own car (chase views) stays sharp: no blur where the pixel's point (from the depth) lies
## inside its box (+ SB_CAR_PAD, SB_CAR_DROP down; full blur SB_CAR_FADE_M outside), taps on it do not count.
const SB_AMOUNT := 0.2                 # at k 1 and depth share 1: 20 % of the offset (the near road at the bottom edge: 10 % of the height)
const SB_K := 1.0
const SB_K_MAX := 3.0
const SB_START_KMH := 50.0
const SB_FULL_KMH := 300.0
const SB_SPEED_MAX := 400.0            # slider range of start / full
const SB_NEAR_M := 12.0
const SB_NEAR_MIN := 3.0
const SB_NEAR_MAX := 60.0
const SB_FAR := 0.1
const SB_CENTRE := 0.15
const SB_CENTRE_MAX := 0.8
const SB_SOFT := 0.5
const SB_SOFT_MIN := 0.1
const SB_SOFT_MAX := 1.0
const SB_SAMPLES := 16
const SB_SAMPLES_MIN := 4
const SB_SAMPLES_MAX := 32
const SB_MAX_LEN := 0.25               # longest streak, share of the picture height
const SB_TAU := 0.25                   # s
const SB_DIR_TAU := 0.15               # s: easing of the travel direction
const SB_DIR_MAX_DEG := 30.0           # the focus of expansion at most this far off straight ahead
const SB_DIR_MIN_MS := 3.0             # m/s: slower camera travel: straight ahead
const SB_CAR_PAD := 0.12               # m around the car's body box
const SB_CAR_DROP := 0.4               # m: the box reaches this far further down (the wheels)
const SB_CAR_FADE_M := 0.25            # m outside the box: full blur

## Sun glare (sun_glare.gd, docs/LIGHTING.md 1.11.9): a soft glare around the sun and faint lens ghosts when the camera
## looks towards it. Strength = glare_k × the scene's LIGHT_SCENE "glare" (0 in dark scenes but the evening ones) ×
## the screen-edge fade (full from GL_EDGE_IN inside the picture's edge, none GL_EDGE_OUT beyond it) × (1 - the tunnel
## darkness at the camera) × the sun's visibility (depth taps around it, eased on the GPU over GL_TAU). The sun's place:
## the light's direction as the horizon picture would paint it in the current view (sun_view_dir): the scene suns sit
## on the painted sun in the chase view (fov 96), and the picture's rows follow the view's fov (main.gd
## _set_horizon_scale), so in the cockpit (85) the glare goes down with the painted disc.
const GL_K := 1.0
const GL_K_MAX := 2.0
const GL_SIZE := 1.0
const GL_SIZE_MIN := 0.5
const GL_SIZE_MAX := 2.0
const GL_GHOSTS := 1.0
const GL_GHOSTS_MAX := 2.0
const GL_EDGE_IN := 0.06               # picture share inside the edge: full glare from here
const GL_EDGE_OUT := 0.04              # picture share beyond the edge: none from here
const GL_TAU := 0.08                   # s: easing of the visibility (occlusion)

var env: Environment                   # the world's environment (main.gd)
var scene_light: SceneLight            # LIGHT_SCENE of the loaded track, the mirror's environments
var viewports: Array[Viewport] = []    # add_viewport: MSAA / SMAA go to each
var aa_index := AA_DEFAULT             # panel "Anti-aliasing" (--aa=off|msaa2|msaa4|msaa8|taa|fsr2; --msaa=0|2|4|8, --nomsaa)
var card_bias := CARD_BIAS             # --cardbias=<mip levels> (FSR 2 only; 0 = the cards as in the other modes)
var fsr_sharpness := FSR_SHARPNESS     # panel "FSR 2 sharpening" (--fsrsharp=<0..2>, 0 = sharpest)
var fsr_label: Label
var mv_view := false                   # --mvview: the main view shows the motion vectors (Godot's debug draw; TAA / FSR 2)
var dither_hold := false               # the dissolve pattern stands also in the temporal modes (FlickerProbe "dither")
var smaa := false                      # panel "SMAA" (--smaa)
var ao_k := 1.0                        # panel "Ambient occlusion" (--ssao=<k>, --nossao)
var exp_k := 1.0                       # panel "Eye adaptation" (--exposure=<k>, --noexposure)
var grade_k := 1.0                     # panel "Colour grade" (--grade=<k>, --nograde)
var look := LOOK_DEFAULT               # panel "Look" (--look=classic|modern): 0 Classic, 1 Modern
var agx_white := LOOK_AGX_WHITE        # panel "Film curve white" (--agxwhite=<x>)
var agx_contrast := LOOK_AGX_CONTRAST  # panel "Film curve contrast" (--agxcontrast=<x>)
var look_exposure := LOOK_EXPOSURE     # panel "Look exposure" (--lookexposure=<x>)
var look_contrast := LOOK_CONTRAST     # panel "Base contrast" (--basecontrast=<x>)
var look_saturation := LOOK_SATURATION # panel "Base saturation" (--basesat=<x>)
var vignette_k := LOOK_VIGNETTE        # panel "Vignette" (--vignette=<k>)
var vignette := Vignette.new()         # the vignette effect (vignette.gd); strength set in apply_look
var look_labels: Array[Label] = []
## The film curve of the modern look's look variant (ModernMaterial.begin_track; {} = the panel's values), Look
## "Modern" only: "mapper" (TONE_MAPPERS, default agx), "white" and "agx_contrast" (instead of the panel's "Film curve
## white" / "Film curve contrast"; white is also the other mappers' white point), "exposure" (x "Look exposure").
var tone := {}
var _lut: ImageTexture3D
var _lut_key := ""
const TONE_MAPPERS := {"agx": Environment.TONE_MAPPER_AGX, "aces": Environment.TONE_MAPPER_ACES,
	"filmic": Environment.TONE_MAPPER_FILMIC, "reinhard": Environment.TONE_MAPPER_REINHARDT, "linear": Environment.TONE_MAPPER_LINEAR}
var exposure := 1.0                    # the eye adaptation's exposure (update_exposure; × look_exposure in Modern)
var adapted := NAN                     # log of the eye's adapted luminance (NAN: snaps to the scene on the next frame)
var scene_lum := 1.0                   # the scene luminance of the last frame (for tuning)
var speed := SpeedBlur.new()           # the speed blur effect (speed_blur.gd); fields set in _pre_draw
var road_refl := RoadReflections.new() # the road's reflections (road_reflections.gd); TrackMaterial sets its fields ("Road gloss")
var sb_k := SB_K                       # panel "Speed blur" (--speedblur=<k>, --nospeedblur)
var sb_start := SB_START_KMH           # panel "Speed blur from" (--sbstart=<km/h>)
var sb_full := SB_FULL_KMH             # panel "Speed blur full at" (--sbfull=<km/h>)
var sb_near := SB_NEAR_M               # panel "Speed blur near range" (--sbnear=<m>)
var sb_far := SB_FAR                   # panel "Speed blur far share" (--sbfar=<f>)
var sb_centre := SB_CENTRE             # panel "Clear centre" (--sbcenter=<r>)
var sb_soft := SB_SOFT                 # panel "Edge softness" (--sbsoft=<r>)
var sb_samples := SB_SAMPLES           # panel "Speed blur quality" (--sbsamples=<n>)
var sb_kmh := 0.0                      # set_speed_blur_view: the player car's speed
var sb_view := 0.0                     # 1: the view may blur (not looking back, not the crash's road camera)
var sb_car_x := Transform3D.IDENTITY  # the drawn car's model frame (world) ...
var sb_car_box := AABB()               # ... and its box in it (size 0: the car is not drawn)
var _sb_w := 0.0                       # the eased speed weight
var _sb_dir := Vector3.ZERO            # the eased travel direction of the camera (world; 0: none yet)
var sb_label: Label
var sb_start_label: Label
var sb_full_label: Label
var sb_near_label: Label
var sb_far_label: Label
var sb_centre_label: Label
var sb_soft_label: Label
var sb_samples_label: Label
var glare := SunGlare.new()            # the sun glare effect (sun_glare.gd); fields set in _pre_draw
var gl_k := GL_K                       # panel "Sun glare" (--sunglare=<k>, --nosunglare)
var gl_size := GL_SIZE                 # panel "Sun glare size" (--glaresize=<k>)
var gl_ghosts := GL_GHOSTS             # panel "Lens ghosts" (--glareghosts=<k>)
var gl_scene := 1.0                    # LIGHT_SCENE "glare" of the loaded track and variant (apply)
var gl_vis := 0.0                      # the CPU part of the last frame's strength (for tuning; 0 = off)
var _gl_on := false
var gl_label: Label
var gl_size_label: Label
var gl_ghosts_label: Label
var cam: Camera3D                      # attach_camera: the main camera (the cut detection reads it)
var _cut_frames := 0                   # > 0: a cut (a view change, reset, jump): no speed blur; counted down per drawn frame
var _last_cam := Transform3D()
var _have_last_cam := false
var _last_draw_us := 0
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
		if a.begins_with("--aa=") and a.substr(5) in AA_KEYS: aa_index = AA_KEYS.find(a.substr(5))
		if a.begins_with("--fsrsharp="): fsr_sharpness = clampf(float(a.substr(11)), 0.0, FSR_SHARPNESS_MAX)
		if a.begins_with("--cardbias="): card_bias = clampf(float(a.substr(11)), 0.0, 4.0)
		if a == "--mvview": mv_view = true
		if a.begins_with("--ssao="): ao_k = clampf(float(a.substr(7)), 0.0, AO_K_MAX)
		if a.begins_with("--exposure="): exp_k = clampf(float(a.substr(11)), 0.0, EXP_K_MAX)
		if a.begins_with("--grade="): grade_k = clampf(float(a.substr(8)), 0.0, GRADE_K_MAX)
	if "--nomsaa" in args: aa_index = 0
	if "--smaa" in args: smaa = true
	if "--nossao" in args: ao_k = 0.0
	if "--noexposure" in args: exp_k = 0.0
	if "--nograde" in args: grade_k = 0.0
	for a in args:
		if a.begins_with("--speedblur="): sb_k = clampf(float(a.substr(12)), 0.0, SB_K_MAX)
		if a.begins_with("--sbstart="): sb_start = clampf(float(a.substr(10)), 0.0, SB_SPEED_MAX)
		if a.begins_with("--sbfull="): sb_full = clampf(float(a.substr(9)), 0.0, SB_SPEED_MAX)
		if a.begins_with("--sbnear="): sb_near = clampf(float(a.substr(9)), SB_NEAR_MIN, SB_NEAR_MAX)
		if a.begins_with("--sbfar="): sb_far = clampf(float(a.substr(8)), 0.0, 1.0)
		if a.begins_with("--sbcenter="): sb_centre = clampf(float(a.substr(11)), 0.0, SB_CENTRE_MAX)
		if a.begins_with("--sbsoft="): sb_soft = clampf(float(a.substr(9)), SB_SOFT_MIN, SB_SOFT_MAX)
		if a.begins_with("--sbsamples="): sb_samples = clampi(int(a.substr(12)), SB_SAMPLES_MIN, SB_SAMPLES_MAX)
	if "--nospeedblur" in args: sb_k = 0.0
	for a in args:
		if a.begins_with("--sunglare="): gl_k = clampf(float(a.substr(11)), 0.0, GL_K_MAX)
		if a.begins_with("--glaresize="): gl_size = clampf(float(a.substr(12)), GL_SIZE_MIN, GL_SIZE_MAX)
		if a.begins_with("--glareghosts="): gl_ghosts = clampf(float(a.substr(14)), 0.0, GL_GHOSTS_MAX)
	if "--nosunglare" in args: gl_k = 0.0
	for a in args:
		if a == "--look=classic": look = 0
		if a == "--look=modern": look = 1
		if a.begins_with("--agxwhite="): agx_white = clampf(float(a.substr(11)), LOOK_AGX_WHITE_MIN, LOOK_AGX_WHITE_MAX)
		if a.begins_with("--agxcontrast="): agx_contrast = clampf(float(a.substr(14)), LOOK_AGX_CONTRAST_MIN, LOOK_AGX_CONTRAST_MAX)
		if a.begins_with("--lookexposure="): look_exposure = clampf(float(a.substr(15)), LOOK_EXPOSURE_MIN, LOOK_EXPOSURE_MAX)
		if a.begins_with("--basecontrast="): look_contrast = clampf(float(a.substr(15)), LOOK_CONTRAST_MIN, LOOK_CONTRAST_MAX)
		if a.begins_with("--basesat="): look_saturation = clampf(float(a.substr(10)), 0.0, LOOK_SATURATION_MAX)
		if a.begins_with("--vignette="): vignette_k = clampf(float(a.substr(11)), 0.0, LOOK_VIGNETTE_MAX)

## The world's environment: the fixed SSAO values (strength and on / off follow apply_ao).
func build(e: Environment) -> void:
	env = e
	e.ssao_radius = AO_RADIUS; e.ssao_power = AO_POWER; e.ssao_detail = AO_DETAIL
	e.ssao_horizon = AO_HORIZON; e.ssao_sharpness = AO_SHARPNESS; e.ssao_light_affect = AO_LIGHT_AFFECT
	apply_ao(); apply_look()

## The main camera gets the road reflections, the speed blur, the sun glare and the vignette (only it: the mirror's
## camera has no compositor, its picture stays sharp and its road shows the gloss's sheen without reflections,
## docs/LIGHTING.md 1.11.8). The reflections first (so they blur with the picture), then the speed blur, the sun glare
## (sharp, not blurred), the vignette last (all after the transparent pass, in this order).
func attach_camera(c: Camera3D) -> void:
	cam = c
	var comp := Compositor.new(); comp.compositor_effects = [road_refl, speed, glare, vignette]
	c.compositor = comp
	if not RenderingServer.frame_pre_draw.is_connected(_pre_draw): RenderingServer.frame_pre_draw.connect(_pre_draw)

## A view change, a reset, a teleport: no speed blur over the jump, the sun glare snaps to the new view.
func camera_cut() -> void:
	_cut_frames = CUT_FRAMES

## Per drawn frame from main.gd (after the camera): the player car's speed (km/h), whether the view may show the
## speed blur (0 looking back or in the crash's road camera, 1 else) and the drawn car's model frame (world) and box
## in it (an empty box: the car is hidden, the views from the seat).
func set_speed_blur_view(kmh: float, view: float, car_x: Transform3D, car_box: AABB) -> void:
	sb_kmh = kmh; sb_view = view; sb_car_x = car_x; sb_car_box = car_box

## Right before each drawn frame (after every _process, so the camera stands where it is drawn): the cut detection
## and this frame's time for the speed blur and the sun glare.
func _pre_draw() -> void:
	RenderingServer.global_shader_parameter_set("temporal_dither",
		DITHER_STEP * float(Engine.get_frames_drawn() % 64) if temporal() and not dither_hold else 0.0)
	if cam == null or not is_instance_valid(cam): return
	var now := Time.get_ticks_usec()
	var dt := clampf((now - _last_draw_us) * 1e-6, 1.0 / 240.0, 1.0 / 20.0) if _last_draw_us > 0 else 1.0 / 60.0
	_last_draw_us = now
	var x := cam.get_camera_transform()
	var fade := 1.0
	var travel := Vector3.ZERO
	if _have_last_cam:
		travel = (x.origin - _last_cam.origin) / dt
		if x.origin.distance_to(_last_cam.origin) > CUT_JUMP_M: _cut_frames = maxi(_cut_frames, CUT_FRAMES)
		var turn := rad_to_deg((_last_cam.basis.orthonormalized().inverse() * x.basis.orthonormalized()).get_rotation_quaternion().get_angle())
		fade = 1.0 - smoothstep(CUT_TURN_LO, CUT_TURN_HI, turn / dt)
	_last_cam = x; _have_last_cam = true
	var cut := _cut_frames > 0
	if _cut_frames > 0: _cut_frames -= 1
	# the speed blur: target weight from the speed and the view, eased; 0 at once on a cut
	var target := sb_k * smoothstep(sb_start, maxf(sb_full, sb_start + 1.0), sb_kmh) * sb_view * fade
	if cut: _sb_w = 0.0
	else: _sb_w += (target - _sb_w) * (1.0 - exp(-dt / SB_TAU))
	if target <= 0.0 and _sb_w < 0.005: _sb_w = 0.0
	speed.enabled = sb_k > 0.0 and _sb_w > 0.0
	speed.amount = SB_AMOUNT * _sb_w
	var vs := cam.get_viewport().get_visible_rect().size
	var ahead := cam.unproject_position(x.origin - x.basis.z * 100.0) / vs
	speed.centre = _sb_focus(x, travel, dt, cut, vs, ahead)
	speed.clear = sb_centre; speed.soft = sb_soft; speed.samples = sb_samples
	speed.near_m = sb_near; speed.far = sb_far; speed.max_len = SB_MAX_LEN
	_sb_car(x, vs)
	_pre_draw_glare(x, vs, dt, cut)

## The speed blur's focus of expansion (picture coordinates): where the camera travels (`travel`, m/s, world), eased
## over SB_DIR_TAU and held within SB_DIR_MAX_DEG of straight ahead; straight ahead (`ahead`) when slow, on a cut, or
## when that point is behind the camera.
func _sb_focus(x: Transform3D, travel: Vector3, dt: float, cut: bool, vs: Vector2, ahead: Vector2) -> Vector2:
	var fwd := -x.basis.z.normalized()
	if cut or travel.length() < SB_DIR_MIN_MS: _sb_dir = fwd if cut or _sb_dir == Vector3.ZERO else _sb_dir
	else:
		var t := travel.normalized()
		if _sb_dir == Vector3.ZERO: _sb_dir = t
		else: _sb_dir = _sb_dir.lerp(t, 1.0 - exp(-dt / SB_DIR_TAU)).normalized()
	var d := _sb_dir if _sb_dir != Vector3.ZERO else fwd
	var ang := fwd.angle_to(d)
	var lim := deg_to_rad(SB_DIR_MAX_DEG)
	if ang > lim:
		var axis := fwd.cross(d)
		d = fwd.rotated(axis.normalized(), lim) if axis.length() > 1e-6 else fwd
	var p := x.origin + d * 100.0
	if cam.is_position_behind(p): return ahead
	return cam.unproject_position(p) / vs

## The own car's box for the speed blur's depth test (speed_blur.gd car_*): the box (+ SB_CAR_PAD, down to
## SB_CAR_DROP m below it: the wheels) in its own frame, the camera's view rays at the picture's corners (a ray is
## linear in the picture coordinates) and the view-to-car transform folded into four vectors. None when the car is
## hidden (the views from the seat: nothing to protect).
func _sb_car(x: Transform3D, vs: Vector2) -> void:
	speed.car_half = Vector3.ZERO
	if sb_car_box.size == Vector3.ZERO: return
	var b := sb_car_box.grow(SB_CAR_PAD)
	b.position.y -= SB_CAR_DROP; b.size.y += SB_CAR_DROP
	var r0 := cam.project_local_ray_normal(Vector2.ZERO); r0 /= -r0.z
	var r1 := cam.project_local_ray_normal(vs); r1 /= -r1.z
	var m := sb_car_x.affine_inverse() * x                # view -> car frame
	speed.car_c0 = m.basis * Vector3(r0.x, r0.y, -1.0)
	speed.car_c1 = m.basis * Vector3(r1.x - r0.x, 0.0, 0.0)
	speed.car_c2 = m.basis * Vector3(0.0, r1.y - r0.y, 0.0)
	speed.car_t = m.origin - b.get_center()
	speed.car_half = b.size * 0.5
	speed.car_fade = SB_CAR_FADE_M

## The sun glare's fields for this frame (camera transform x, picture size vs): where the sun is on the picture, the
## strength from the knob, the scene, the screen edge and the tunnel; off (no cost) when nothing of it can show.
func _pre_draw_glare(x: Transform3D, vs: Vector2, dt: float, cut: bool) -> void:
	var target := gl_k * gl_scene
	var sun: DirectionalLight3D = scene_light.sun if scene_light != null else null
	if target > 0.0 and sun != null and sun.is_inside_tree():
		var d := sun_view_dir(sun.global_transform.basis.z.normalized(), CarMesh.sky_material)
		var p := x.origin + d * 1000.0
		if cam.is_position_behind(p): target = 0.0
		else:
			var uv := cam.unproject_position(p) / vs
			var e := minf(minf(uv.x, 1.0 - uv.x), minf(uv.y, 1.0 - uv.y))
			target *= smoothstep(-GL_EDGE_OUT, GL_EDGE_IN, e) * (1.0 - scene_light.tunnel_dark)
			glare.sun_uv = uv
	else: target = 0.0
	gl_vis = target
	var on := target > 0.001
	glare.enabled = on
	glare.strength = target if on else 0.0
	glare.rate = 1.0 if (cut or not _gl_on) else 1.0 - exp(-dt / GL_TAU)
	_gl_on = on
	glare.centre = cam.unproject_position(x.origin - x.basis.z * 100.0) / vs   # the projection centre
	glare.size = gl_size; glare.ghosts = gl_ghosts
	var c: Color = scene_light.sun.light_color if sun != null else Color.WHITE
	var mx := maxf(c.r, maxf(c.g, c.b))
	glare.color = Color(c.r / mx, c.g / mx, c.b / mx) if mx > 0.0 else Color.WHITE

## Direction towards the sun `d` (unit) as the horizon picture paints it in the current view: the picture's rows map to
## tan(elevation) × rows_per_tan, and rows_per_tan follows the view's fov (main.gd _set_horizon_scale), while the scene
## suns are placed on the painted sun with the chase view's value (the material's meta "rows_per_tan_ref"). So
## tan(elevation) × ref / rows_per_tan, the heading kept: unchanged in the chase views, lower in the cockpit (85°:
## × 0.825). Without a horizon picture (test ground) `d` itself.
static func sun_view_dir(d: Vector3, sky: ShaderMaterial) -> Vector3:
	if sky == null or not sky.has_meta("rows_per_tan_ref"): return d
	var k := float(sky.get_meta("rows_per_tan_ref")) / maxf(float(sky.get_shader_parameter("rows_per_tan")), 1e-3)
	var h := Vector2(d.x, d.z)
	if is_equal_approx(k, 1.0) or h.length() < 1e-5: return d
	return Vector3(h.x, d.y * k, h.y).normalized()

## The speed blur's panel labels (its fields go into the effect per drawn frame in _pre_draw).
func _apply_sb() -> void:
	if sb_label == null: return
	sb_label.text = "Speed blur × %.2f%s" % [sb_k, " (off)" if sb_k <= 0.0 else ""]
	sb_start_label.text = "Speed blur from %d km/h" % roundi(sb_start)
	sb_full_label.text = "Speed blur full at %d km/h" % roundi(sb_full)
	sb_near_label.text = "Speed blur near range %d m" % roundi(sb_near)
	sb_far_label.text = "Speed blur far share %.2f" % sb_far
	sb_centre_label.text = "Speed blur clear centre %.2f" % sb_centre
	sb_soft_label.text = "Speed blur edge softness %.2f" % sb_soft
	sb_samples_label.text = "Speed blur quality up to %d samples" % sb_samples

## The sun glare's panel labels (its fields go into the effect per drawn frame in _pre_draw_glare).
func _apply_gl() -> void:
	if gl_label == null: return
	gl_label.text = "Sun glare × %.2f%s" % [gl_k, " (off)" if gl_k <= 0.0 else
		(" (track × %.2f)" % gl_scene if gl_scene != 1.0 else "")]
	gl_size_label.text = "Sun glare size × %.2f" % gl_size
	gl_ghosts_label.text = "Lens ghosts × %.2f%s" % [gl_ghosts, " (off)" if gl_ghosts <= 0.0 else ""]

## A 3D viewport showing the scene (the main window, the mirror): it gets the anti-aliasing.
func add_viewport(vp: Viewport) -> void:
	viewports.append(vp); apply_aa()

## True while a temporal mode (TAA, FSR 2) is on.
func temporal() -> bool:
	return aa_index == AA_TAA or aa_index == AA_FSR2

## The mode into every viewport. The main window: MSAA, TAA or FSR 2 (the 3D scaler; bilinear otherwise, so the
## panel's render scale works with every mode); any other (the mirror): MSAA, or TAA in both temporal modes.
func apply_aa() -> void:
	for vp in viewports:
		var fsr := aa_index == AA_FSR2 and vp is Window
		vp.msaa_3d = AA_MODES[aa_index]
		# TAA off before the scaler changes, on after it: Godot warns ("FSR 2 ... is not compatible with TAA") when
		# both are on for a moment, e.g. switching from FSR 2 to TAA in the panel.
		vp.use_taa = false
		vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR2 if fsr else Viewport.SCALING_3D_MODE_BILINEAR
		vp.use_taa = temporal() and not fsr
		vp.fsr_sharpness = fsr_sharpness
		vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_SMAA if smaa and not temporal() else Viewport.SCREEN_SPACE_AA_DISABLED
		if mv_view and vp is Window: vp.debug_draw = Viewport.DEBUG_DRAW_MOTION_VECTORS
	RenderingServer.global_shader_parameter_set("card_bias", card_bias if aa_index == AA_FSR2 else 0.0)
	if fsr_label != null:
		fsr_label.text = "FSR 2 sharpening %.2f%s" % [2.0 - fsr_sharpness, "" if aa_index == AA_FSR2 else " (FSR 2 only)"]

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
	apply_look()                      # (a look variant's film curve; the grade with it)
	var ls := scene_light.light_scene(scene_light.track_name, scene_light.variant) if scene_light.track_name != "" else {}
	gl_scene = float(ls.get("glare", 0.0 if ls.get("dark", false) else 1.0))
	_apply_gl()

## The colour grade of the loaded track and variant × grade_k into the environment (and the mirror's copies).
func apply_grade() -> void:
	var g := grade_values(scene_light.light_scene(scene_light.track_name, scene_light.variant) if scene_light.track_name != "" else {}, grade_k)
	var neutral := g == GRADE_NEUTRAL and look == 0
	env.adjustment_enabled = not neutral
	env.adjustment_brightness = g.brightness; env.adjustment_contrast = g.contrast; env.adjustment_saturation = g.saturation
	if look == 1:   # Modern: the base grade under the track's (products: exact for pivot-based contrast / saturation)
		env.adjustment_contrast = g.contrast * look_contrast
		env.adjustment_saturation = g.saturation * look_saturation
	if not is_equal_approx(g.green_sat, 1.0) or not is_zero_approx(g.green_hue):
		env.adjustment_color_correction = _grade_lut(g)
	elif g.gain == GRADE_NEUTRAL.gain and g.lift == GRADE_NEUTRAL.lift:
		env.adjustment_color_correction = null
	else:
		_grad.offsets = PackedFloat32Array([0.0, 1.0])
		_grad.colors = PackedColorArray([g.lift, g.gain])
		env.adjustment_color_correction = _grad_tex
	if grade_label != null:
		var ls := scene_light.light_scene(scene_light.track_name, scene_light.variant)
		grade_label.text = "Colour grade × %.2f (%s)" % [grade_k, "track's" if ls.has("grade") else "track neutral"]
	sync_mirror()

## The grade's curve (lift, gain) with "green_sat" and "green_hue" as a 3D lookup table (LUT_N per side; kept
## while the values stay the same).
func _grade_lut(g: Dictionary) -> ImageTexture3D:
	var key := str([g.lift, g.gain, g.green_sat, g.green_hue])
	if key == _lut_key and _lut != null: return _lut
	var n := LUT_N
	var lift: Color = g.lift; var gain: Color = g.gain
	var imgs: Array[Image] = []
	for b in n:
		var px := PackedFloat32Array(); px.resize(n * n * 3)
		for gi in n:
			for r in n:
				var c := Vector3(lift.r + r / float(n - 1) * (gain.r - lift.r), lift.g + gi / float(n - 1) * (gain.g - lift.g),
					lift.b + b / float(n - 1) * (gain.b - lift.b))
				var l := c.dot(Vector3(0.2126, 0.7152, 0.0722))
				var mx := maxf(c.x, maxf(c.y, c.z)); var mn := minf(c.x, minf(c.y, c.z))
				if mx - mn > 1e-5:
					var h := 0.0
					if mx == c.x: h = fposmod((c.y - c.z) / (mx - mn), 6.0)
					elif mx == c.y: h = (c.z - c.x) / (mx - mn) + 2.0
					else: h = (c.x - c.y) / (mx - mn) + 4.0
					h *= 60.0
					var gh := float(g.green_hue) * smoothstep(50.0, 75.0, h) * (1.0 - smoothstep(140.0, 165.0, h))
					if gh != 0.0:      # turn the hue, keeping value (max) and saturation
						var cc := Color(c.x, c.y, c.z); var hh := fposmod(h + gh, 360.0) / 360.0
						cc = Color.from_hsv(hh, cc.s, cc.v); c = Vector3(cc.r, cc.g, cc.b)
						l = c.dot(Vector3(0.2126, 0.7152, 0.0722))
					var k := lerpf(1.0, float(g.green_sat), smoothstep(35.0, 60.0, h) * (1.0 - smoothstep(140.0, 170.0, h)))
					c = Vector3(l, l, l).lerp(c, k)
				var i := (gi * n + r) * 3
				px[i] = c.x; px[i + 1] = c.y; px[i + 2] = c.z
		imgs.append(Image.create_from_data(n, n, false, Image.FORMAT_RGBF, px.to_byte_array()))
	_lut = ImageTexture3D.new(); _lut.create(Image.FORMAT_RGBF, n, n, n, false, imgs)
	_lut_key = key
	return _lut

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
	var e := clampf(exp(EXP_STRENGTH * exp_k * (l - adapted)), EXP_MIN if exp_k > 0.0 else 1.0, exp_max() if exp_k > 0.0 else 1.0)
	var te := e * look_base_exposure()
	if e != exposure or env.tonemap_exposure != te:
		exposure = e; env.tonemap_exposure = te
		for me in _mirror_envs(): me.tonemap_exposure = te
	return e

## The eye adaptation's upper clamp: EXP_MAX (Classic), LOOK_EXP_MAX (Modern: the film curve rolls the glare off).
func exp_max() -> float:
	return LOOK_EXP_MAX if look == 1 else EXP_MAX

## The look's base exposure under the eye adaptation: 1 in Classic, look_exposure in Modern.
func look_base_exposure() -> float:
	return look_exposure * float(tone.get("exposure", 1.0)) if look == 1 else 1.0

## The look (LOOK_*) into the environment, the vignette and the mirror's environments: tonemapper and its parameters,
## the exposure, the bloom threshold (× the base exposure: the glow sees the exposed picture), the grade.
func apply_look() -> void:
	if env == null: return
	var m := look == 1
	env.tonemap_mode = TONE_MAPPERS.get(str(tone.get("mapper", "agx")), Environment.TONE_MAPPER_AGX) if m else Environment.TONE_MAPPER_LINEAR
	env.tonemap_agx_white = float(tone.get("white", agx_white)); env.tonemap_agx_contrast = float(tone.get("agx_contrast", agx_contrast))
	env.tonemap_white = float(tone.get("white", 1.0)) if m else 1.0
	env.tonemap_exposure = exposure * look_base_exposure()
	env.glow_hdr_threshold = SceneLight.GLOW_HDR_THRESHOLD * look_base_exposure()
	vignette.strength = vignette_k if m else 0.0
	vignette.enabled = vignette.strength > 0.0
	_update_look_labels()
	apply_grade()   # also sync_mirror

## The mirror's own environments (SceneLight; copies of the world's made at some earlier moment) get the same post.
func sync_mirror() -> void:
	for me in _mirror_envs():
		for p in ["ssao_enabled", "ssao_intensity", "adjustment_enabled", "adjustment_brightness",
				"adjustment_contrast", "adjustment_saturation", "adjustment_color_correction", "tonemap_exposure",
				"tonemap_mode", "tonemap_agx_white", "tonemap_agx_contrast", "tonemap_white", "glow_hdr_threshold"]:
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

## Graphics tab: "Anti-aliasing" Off / MSAA 2x / 4x / 8x / TAA / FSR 2, "SMAA" and "FSR 2 sharpening".
func add_aa_controls(box: VBoxContainer) -> void:
	var l := _gold_label("MSAA: smooths the polygon edges and the edges of the cut-out sprites (trees, fences: alpha to coverage).\nTAA / FSR 2: temporal, smooth everything incl. leaves and far foliage; softer, may ghost at speed.\n--aa=off|msaa2|msaa4|msaa8|taa|fsr2 (--msaa=0|2|4|8, --nomsaa)")
	l.text = "Anti-aliasing"
	var ob := OptionButton.new(); ob.focus_mode = Control.FOCUS_NONE; ob.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for t in AA_NAMES: ob.add_item(t)
	ob.select(aa_index); ob.tooltip_text = l.tooltip_text
	ob.item_selected.connect(func(i: int) -> void: aa_index = i; apply_aa())
	var sm := CheckBox.new(); sm.text = "SMAA"; sm.focus_mode = Control.FOCUS_NONE; sm.button_pressed = smaa
	sm.tooltip_text = "A screen-space edge filter on top (off by default: it also softens the textures; not with TAA / FSR 2). --smaa"
	sm.toggled.connect(func(on: bool) -> void: smaa = on; apply_aa())
	var row := HBoxContainer.new(); box.add_child(row)
	for w: Control in [l, ob, sm]: row.add_child(w)
	fsr_label = _gold_label("Sharpening after FSR 2's temporal resolve (0 = none, 2 = Godot's strongest; rings on leaves and lines when high).\n--fsrsharp=<x> (Godot's fsr_sharpness: 0 = sharpest ... 2 = none)")
	_slider_row(box, fsr_label, FSR_SHARPNESS_MAX, 2.0 - fsr_sharpness, func(v: float) -> void: fsr_sharpness = 2.0 - v; apply_aa())
	apply_aa()

## Graphics tab: "Ambient occlusion".
func add_ao_control(box: VBoxContainer) -> void:
	ao_label = _gold_label("Contact shading under the cars, at wall feet and in corners (SSAO); 0 = off. --ssao=<k>, --nossao")
	_slider_row(box, ao_label, AO_K_MAX, ao_k, func(v: float) -> void: ao_k = v; apply_ao())
	apply_ao()

## Post FX tab: "Colour grade".
func add_grade_control(box: VBoxContainer) -> void:
	grade_label = _gold_label("The track's colour grade (LIGHT_SCENE \"grade\") × k; 0 = neutral. --grade=<k>, --nograde")
	_slider_row(box, grade_label, GRADE_K_MAX, grade_k, func(v: float) -> void: grade_k = v; apply_grade())
	apply_grade()

## Post FX tab: the speed blur's strength, start and full speed into `box`, its five shape and quality rows (tuning)
## into `adv`.
func add_speed_blur_controls(box: VBoxContainer, adv: VBoxContainer) -> void:
	sb_label = _gold_label("Speed blur: the scenery streaks along its motion, from the point the car drives towards, growing with\nthe speed; the near road and roadside streak, the far view ahead stays sharp (the own car, dashboard, HUD and mirror too).\n0 = off. --speedblur=<k>, --nospeedblur")
	_slider_row(box, sb_label, SB_K_MAX, sb_k, func(v: float) -> void: sb_k = v; _apply_sb())
	sb_start_label = _gold_label("Below this speed no speed blur. --sbstart=<km/h>")
	_slider_row(box, sb_start_label, SB_SPEED_MAX, sb_start, func(v: float) -> void: sb_start = v; _apply_sb(), 0.0, 10.0)
	sb_full_label = _gold_label("From this speed the full speed blur (eased in between). --sbfull=<km/h>")
	_slider_row(box, sb_full_label, SB_SPEED_MAX, sb_full, func(v: float) -> void: sb_full = v; _apply_sb(), 0.0, 10.0)
	sb_near_label = _gold_label("Scenery up to this distance streaks fully, farther less (∝ 1 / distance): larger = the far\nscenery streaks more. --sbnear=<m>")
	_slider_row(adv, sb_near_label, SB_NEAR_MAX, sb_near, func(v: float) -> void: sb_near = v; _apply_sb(), SB_NEAR_MIN, 1.0)
	sb_far_label = _gold_label("The least blur of the far scenery and the sky, share of the full (1 = no depth falloff, the old\nradial blur). --sbfar=<f>")
	_slider_row(adv, sb_far_label, 1.0, sb_far, func(v: float) -> void: sb_far = v; _apply_sb())
	sb_centre_label = _gold_label("Radius of the sharp ellipse around the view's centre (1 = the picture's edge). --sbcenter=<r>")
	_slider_row(adv, sb_centre_label, SB_CENTRE_MAX, sb_centre, func(v: float) -> void: sb_centre = v; _apply_sb())
	sb_soft_label = _gold_label("Width of the fade from the sharp centre to the full blur (1 = the picture's edge). --sbsoft=<r>")
	_slider_row(adv, sb_soft_label, SB_SOFT_MAX, sb_soft, func(v: float) -> void: sb_soft = v; _apply_sb(), SB_SOFT_MIN)
	sb_samples_label = _gold_label("Most samples along a streak (short streaks use fewer): more = smoother long streaks, a little\nmore GPU time. --sbsamples=<n>")
	_slider_row(adv, sb_samples_label, SB_SAMPLES_MAX, sb_samples, func(v: float) -> void: sb_samples = int(v); _apply_sb(), SB_SAMPLES_MIN, 1.0)
	_apply_sb()

## Post FX tab: the sun glare's three rows.
func add_sun_glare_controls(box: VBoxContainer) -> void:
	gl_label = _gold_label("Sun glare: a soft glare around the sun when looking towards it (hidden by hills, trees, cars;\noff in tunnels and on the night tracks). 0 = off. --sunglare=<k>, --nosunglare")
	_slider_row(box, gl_label, GL_K_MAX, gl_k, func(v: float) -> void: gl_k = v; _apply_gl())
	gl_size_label = _gold_label("Size of the sun glare (core, halo and ghosts). --glaresize=<k>")
	_slider_row(box, gl_size_label, GL_SIZE_MAX, gl_size, func(v: float) -> void: gl_size = v; _apply_gl(), GL_SIZE_MIN)
	gl_ghosts_label = _gold_label("Faint lens ghosts on the line from the sun through the picture's centre. 0 = off. --glareghosts=<k>")
	_slider_row(box, gl_ghosts_label, GL_GHOSTS_MAX, gl_ghosts, func(v: float) -> void: gl_ghosts = v; _apply_gl())
	_apply_gl()

## Post FX tab: "Look" Classic / Modern and "Vignette" into `box`, the Modern look's five grading sliders (tuning) into
## `adv` (all six: no effect in Classic).
func add_look_controls(box: VBoxContainer, adv: VBoxContainer) -> void:
	var l := _gold_label("Classic = the old calibration (linear, unchanged); Modern = film curve (AgX), base grade and vignette.\n--look=classic|modern")
	l.text = "Look"
	var ob := OptionButton.new(); ob.focus_mode = Control.FOCUS_NONE; ob.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for t in LOOK_NAMES: ob.add_item(t)
	ob.select(look); ob.tooltip_text = l.tooltip_text
	ob.item_selected.connect(func(i: int) -> void: look = i; apply_look())
	var row := HBoxContainer.new(); box.add_child(row); row.add_child(l); row.add_child(ob)
	look_labels.clear()
	var rows := [
		["Film curve white: the scene value shown as white (AgX); lower = brighter highlights, less roll-off. --agxwhite=<x>",
			LOOK_AGX_WHITE_MIN, LOOK_AGX_WHITE_MAX, agx_white, func(v: float) -> void: agx_white = v; apply_look()],
		["Film curve contrast (AgX): steeper mid-tones, deeper darks. --agxcontrast=<x>",
			LOOK_AGX_CONTRAST_MIN, LOOK_AGX_CONTRAST_MAX, agx_contrast, func(v: float) -> void: agx_contrast = v; apply_look()],
		["Exposure of the Modern look (× the eye adaptation; the bloom threshold follows). --lookexposure=<x>",
			LOOK_EXPOSURE_MIN, LOOK_EXPOSURE_MAX, look_exposure, func(v: float) -> void: look_exposure = v; apply_look()],
		["Base contrast under the track's grade (1 = none). --basecontrast=<x>",
			LOOK_CONTRAST_MIN, LOOK_CONTRAST_MAX, look_contrast, func(v: float) -> void: look_contrast = v; apply_look()],
		["Base saturation under the track's grade (1 = none). --basesat=<x>",
			0.0, LOOK_SATURATION_MAX, look_saturation, func(v: float) -> void: look_saturation = v; apply_look()],
		["Vignette: darkening in the picture's corners (3D picture only; 0 = off). --vignette=<k>",
			0.0, LOOK_VIGNETTE_MAX, vignette_k, func(v: float) -> void: vignette_k = v; apply_look()],
	]
	for i in rows.size():
		var r: Array = rows[i]
		var lab := _gold_label(r[0]); look_labels.append(lab)
		_slider_row(box if i == 5 else adv, lab, r[2], r[3], r[4], r[1], 0.01)   # the vignette with the look
	_update_look_labels()

func _update_look_labels() -> void:
	if look_labels.size() < 6: return
	var tag := "" if look == 1 else " (Modern only)"
	look_labels[0].text = "Film curve white %.2f%s" % [agx_white, tag]
	look_labels[1].text = "Film curve contrast %.2f%s" % [agx_contrast, tag]
	look_labels[2].text = "Look exposure %.2f%s" % [look_exposure, tag]
	look_labels[3].text = "Base contrast %.2f%s" % [look_contrast, tag]
	look_labels[4].text = "Base saturation %.2f%s" % [look_saturation, tag]
	look_labels[5].text = "Vignette %.2f%s" % [vignette_k, tag]

## Post FX tab: "Eye adaptation".
func add_exposure_control(box: VBoxContainer) -> void:
	exp_label = _gold_label("Short glare driving out of a long tunnel, mild dimming driving in; settled, the exposure is 1.\n0 = off. --exposure=<k>, --noexposure")
	_slider_row(box, exp_label, EXP_K_MAX, exp_k, func(v: float) -> void:
		exp_k = v; exp_label.text = "Eye adaptation × %.2f%s" % [v, " (off)" if v <= 0.0 else ""])
	exp_label.text = "Eye adaptation × %.2f%s" % [exp_k, " (off)" if exp_k <= 0.0 else ""]
