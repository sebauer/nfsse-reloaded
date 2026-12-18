## Post and scene rendering extras (Reloaded only, the game has none of them): anti-aliasing (MSAA of the 3D
## viewports, alpha to coverage on the alpha-cut sprites, optional SMAA; or temporal: TAA / FSR 2), screen-space ambient occlusion, the eye
## adaptation at tunnel portals (a road-driven exposure curve), a colour grade per track (LIGHT_SCENE "grade") and
## the speed blur (speed_blur.gd, our own radial blur towards the projection centre, on by default) and the per-pixel
## motion blur (sphynx-owner's Godot Motion Blur addon in addons/, off by default); both CompositorEffects on the main camera,
## after the road reflections (road_reflections.gd, owned here, driven by TrackMaterial's "Road gloss"), and the sun
## glare (sun_glare.gd) before the vignette.
## Every knob: docs/LIGHTING.md section 1.11; the panel rows and the command line: docs/SETUP.md.
##
## main.gd keeps one instance (`post`): build() with the world's Environment, add_viewport() for every 3D viewport
## that shows the scene (the main window, the rear-view mirror), apply() after SceneLight.apply() on a track or variant
## change, update_exposure() every drawn frame from _tunnel_light (the camera's place), sync_mirror() so the mirror's
## own environments (SceneLight.mirror_env / mirror_open_env) show the same post as the main view; attach_camera()
## for the main camera (speed and motion blur), camera_cut() on a view change or reset, set_speed_blur_view() per drawn
## frame (the car's speed, which view).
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
## "shadow_sat", "green_sat" (2026-12-18, the photographic look variants): the saturation of the darkest tones (x; 1
## at SHADOW_SAT_TO of the display range and above) and of the yellows and greens (hue 50 ... 150 degrees, soft
## edges). With either below or above 1 the curve and both go into one 3D lookup table instead of the 1D curve.
const GRADE_NEUTRAL := {"brightness": 1.0, "contrast": 1.0, "saturation": 1.0,
	"gain": Color(1, 1, 1), "lift": Color(0, 0, 0), "shadow_sat": 1.0, "green_sat": 1.0}
const SHADOW_SAT_TO := 0.4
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

## Motion blur (OFF by default since the speed blur, 2026-12-15: driving straight it hardly shows; kept for the
## owner's comparison speed blur alone vs. both): the "Godot Motion Blur" addon by sphynx-owner (v1.1.2, github.com/sphynx-owner/Godot-Motion-Blur-Addon,
## MIT; on his Easy Compositor addon v1.0.6): a CompositorEffect after the transparent pass. Guertin et al.'s tile-based
## reconstruction ("A Fast and Stable Feature-Aware Motion Blur Filter", 2014) with the author's blending heuristics,
## the camera's turn, travel and the objects' own motion separated per pixel (the turn kept low), an activation
## threshold (slow = sharp) and a cap of twice the tile size. Main camera only: the mirror stays sharp, the HUD and the
## dashboard are 2D on top. docs/LIGHTING.md 1.11.5, table 2.8.
## Shutter: the blur covers what moves in MB_SHUTTER / 60 s (0.5 = a 180° shutter at 60 fps), the same at every frame
## rate: the addon's intensity is set per drawn frame to k × (1/60) / frame time (its own frame-rate handling off, the
## threshold's normalisation off, so the threshold also sees the motion per 1/60 s).
const MB_SHUTTER := 0.5               # the slider's sensible setting when switched on
const MB_DEFAULT := 0.0               # off by default (see above)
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

## Speed blur (speed_blur.gd, docs/LIGHTING.md 1.11.6): a radial blur towards the projection centre, strength
## smoothstep(start, full) of the player car's speed × "Speed blur" k, eased over SB_TAU s (no pop; 0 at once on a cut,
## then back over SB_TAU). Length = SB_AMOUNT × k × the pixel's distance from the centre (a share of it: the same at
## every resolution); none inside the clear ellipse (radius `sb_centre`, picture edge = 1), full `sb_soft` further
## out. Off for the cuts above, while looking back (B), in the crash's road camera; fades in fast turns like the
## motion blur. The own car (chase views) stays sharp: no blur nearer than the car's far end (SB_CAR_M behind the car's
## distance from the camera, full SB_CAR_FADE_M further), taps on it do not count. The sky gets SB_SKY of the blur.
const SB_AMOUNT := 0.03                # at k 1: 3 % of the distance from the centre (≈ 2.7 % of the height at a 16:9 edge)
const SB_K := 1.0
const SB_K_MAX := 2.0
const SB_START_KMH := 100.0
const SB_FULL_KMH := 260.0
const SB_SPEED_MAX := 400.0            # slider range of start / full
const SB_CENTRE := 0.35
const SB_CENTRE_MAX := 0.8
const SB_SOFT := 0.6
const SB_SOFT_MIN := 0.1
const SB_SOFT_MAX := 1.0
const SB_SAMPLES := 8
const SB_SAMPLES_MIN := 4
const SB_SAMPLES_MAX := 16
const SB_TAU := 0.25                   # s
const SB_CAR_M := 2.5                  # m beyond the camera-car distance: the car's front end
const SB_CAR_FADE_M := 3.0
const SB_SKY := 0.3

## Sun glare (sun_glare.gd, docs/LIGHTING.md 1.11.9): a soft glare around the sun and faint lens ghosts when the camera
## looks towards it. Strength = glare_k × the scene's LIGHT_SCENE "glare" (0 in dark scenes but the evening ones) ×
## the screen-edge fade (full from GL_EDGE_IN inside the picture's edge, none GL_EDGE_OUT beyond it) × (1 - the tunnel
## darkness at the camera) × the sun's visibility (depth taps around it, eased on the GPU over GL_TAU). The sun's place:
## the light's direction, or the painted sun's row (LIGHT_SCENE "glare_row") at the light's heading while the sun
## sliders are at the scene's values.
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
## A look variant's "post" (ModernMaterial.begin_track): "ssil" (x Godot's screen-space indirect light: sunlit
## surfaces light what is near them, 0 / none = off), "ssil_radius" (m, default SSIL_RADIUS).
var look_post := {}
const SSIL_RADIUS := 6.0
var _lut: ImageTexture3D
var _lut_key := ""
const TONE_MAPPERS := {"agx": Environment.TONE_MAPPER_AGX, "aces": Environment.TONE_MAPPER_ACES,
	"filmic": Environment.TONE_MAPPER_FILMIC, "reinhard": Environment.TONE_MAPPER_REINHARDT, "linear": Environment.TONE_MAPPER_LINEAR}
var exposure := 1.0                    # the eye adaptation's exposure (update_exposure; × look_exposure in Modern)
var adapted := NAN                     # log of the eye's adapted luminance (NAN: snaps to the scene on the next frame)
var scene_lum := 1.0                   # the scene luminance of the last frame (for tuning)
var motion := GuertinSphynxMotionBlur.new()   # the addon's effect; its fields are set from the mb_* knobs below
var mb_k := MB_DEFAULT                 # panel "Motion blur" (--motionblur=<k>, --nomotionblur)
var mb_length := MB_LENGTH_PX          # panel "Blur length" (--mblength=<px>)
var mb_samples := MB_SAMPLES           # panel "Blur quality" (--mbsamples=<n>)
var mb_threshold := MB_THRESHOLD       # panel "Blur threshold" (--mbthreshold=<%>)
var mb_turn := MB_TURN                 # panel "Blur from turning" (--mbturn=<k>)
var speed := SpeedBlur.new()           # the speed blur effect (speed_blur.gd); fields set in _pre_draw
var road_refl := RoadReflections.new() # the road's reflections (road_reflections.gd); TrackMaterial sets its fields ("Road gloss")
var sb_k := SB_K                       # panel "Speed blur" (--speedblur=<k>, --nospeedblur)
var sb_start := SB_START_KMH           # panel "Speed blur from" (--sbstart=<km/h>)
var sb_full := SB_FULL_KMH             # panel "Speed blur full at" (--sbfull=<km/h>)
var sb_centre := SB_CENTRE             # panel "Clear centre" (--sbcenter=<r>)
var sb_soft := SB_SOFT                 # panel "Edge softness" (--sbsoft=<r>)
var sb_samples := SB_SAMPLES           # panel "Speed blur quality" (--sbsamples=<n>)
var sb_kmh := 0.0                      # set_speed_blur_view: the player car's speed
var sb_view := 0.0                     # 1: the view may blur (not looking back, not the crash's road camera)
var sb_car_m := 0.0                    # the camera's distance to the car (0: the car is not drawn)
var _sb_w := 0.0                       # the eased speed weight
var sb_label: Label
var sb_start_label: Label
var sb_full_label: Label
var sb_centre_label: Label
var sb_soft_label: Label
var sb_samples_label: Label
var glare := SunGlare.new()            # the sun glare effect (sun_glare.gd); fields set in _pre_draw
var gl_k := GL_K                       # panel "Sun glare" (--sunglare=<k>, --nosunglare)
var gl_size := GL_SIZE                 # panel "Sun glare size" (--glaresize=<k>)
var gl_ghosts := GL_GHOSTS             # panel "Lens ghosts" (--glareghosts=<k>)
var gl_scene := 1.0                    # LIGHT_SCENE "glare" of the loaded track and variant (apply)
var gl_row := NAN                      # LIGHT_SCENE "glare_row" (NAN: none)
var gl_vis := 0.0                      # the CPU part of the last frame's strength (for tuning; 0 = off)
var _gl_on := false
var gl_label: Label
var gl_size_label: Label
var gl_ghosts_label: Label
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
		if a.begins_with("--aa=") and a.substr(5) in AA_KEYS: aa_index = AA_KEYS.find(a.substr(5))
		if a.begins_with("--fsrsharp="): fsr_sharpness = clampf(float(a.substr(11)), 0.0, FSR_SHARPNESS_MAX)
		if a.begins_with("--cardbias="): card_bias = clampf(float(a.substr(11)), 0.0, 4.0)
		if a == "--mvview": mv_view = true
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
	for a in args:
		if a.begins_with("--speedblur="): sb_k = clampf(float(a.substr(12)), 0.0, SB_K_MAX)
		if a.begins_with("--sbstart="): sb_start = clampf(float(a.substr(10)), 0.0, SB_SPEED_MAX)
		if a.begins_with("--sbfull="): sb_full = clampf(float(a.substr(9)), 0.0, SB_SPEED_MAX)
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
	apply_ao(); apply_look()

## The main camera gets the road reflections, the speed and motion blur (only it: the mirror's camera has no
## compositor, its picture stays sharp and its road shows the gloss's sheen without reflections, docs/LIGHTING.md
## 1.11.8). The reflections first (so they blur with the picture), the speed blur after the motion blur, then the sun
## glare (sharp, not blurred), the vignette last (all after the transparent pass, in this order).
func attach_camera(c: Camera3D) -> void:
	cam = c
	var comp := Compositor.new(); comp.compositor_effects = [road_refl, motion, speed, glare, vignette]
	c.compositor = comp
	if not RenderingServer.frame_pre_draw.is_connected(_pre_draw): RenderingServer.frame_pre_draw.connect(_pre_draw)

## A view change, a reset, a teleport: no motion blur over the jump.
func camera_cut() -> void:
	_cut_frames = CUT_FRAMES

## Per drawn frame from main.gd (after the camera): the player car's speed (km/h), whether the view may show the
## speed blur (0 looking back or in the crash's road camera, 1 else) and the camera's distance to the drawn car
## (0: the car is hidden, the views from the seat).
func set_speed_blur_view(kmh: float, view: float, car_m: float) -> void:
	sb_kmh = kmh; sb_view = view; sb_car_m = car_m

## Right before each drawn frame (after every _process, so the camera stands where it is drawn): the cut detection
## and the shutter for this frame's time (also paused: the picture stands, the motion vectors are 0).
func _pre_draw() -> void:
	RenderingServer.global_shader_parameter_set("temporal_dither",
		DITHER_STEP * float(Engine.get_frames_drawn() % 64) if temporal() and not dither_hold else 0.0)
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
	var cut := _cut_frames > 0
	var on := mb_k > 0.0 and not cut and fade > 0.0
	if _cut_frames > 0: _cut_frames -= 1
	motion.enabled = on
	motion.intensity = mb_k * fade * (1.0 / 60.0) / _mb_dt
	# the speed blur: target weight from the speed and the view, eased; 0 at once on a cut
	var target := sb_k * smoothstep(sb_start, maxf(sb_full, sb_start + 1.0), sb_kmh) * sb_view * fade
	if cut: _sb_w = 0.0
	else: _sb_w += (target - _sb_w) * (1.0 - exp(-dt / SB_TAU))
	if target <= 0.0 and _sb_w < 0.005: _sb_w = 0.0
	speed.enabled = sb_k > 0.0 and _sb_w > 0.0
	speed.amount = SB_AMOUNT * _sb_w
	var vs := cam.get_viewport().get_visible_rect().size
	speed.centre = cam.unproject_position(x.origin - x.basis.z * 100.0) / vs
	speed.clear = sb_centre; speed.soft = sb_soft; speed.samples = sb_samples
	speed.near_lo = sb_car_m + SB_CAR_M if sb_car_m > 0.0 else 0.0
	speed.near_hi = speed.near_lo + SB_CAR_FADE_M if sb_car_m > 0.0 else 0.0
	speed.sky = SB_SKY
	_pre_draw_glare(x, vs, dt, cut)

## The sun glare's fields for this frame (camera transform x, picture size vs): where the sun is on the picture, the
## strength from the knob, the scene, the screen edge and the tunnel; off (no cost) when nothing of it can show.
func _pre_draw_glare(x: Transform3D, vs: Vector2, dt: float, cut: bool) -> void:
	var target := gl_k * gl_scene
	var sun: DirectionalLight3D = scene_light.sun if scene_light != null else null
	if target > 0.0 and sun != null and sun.is_inside_tree():
		var d := sun.global_transform.basis.z.normalized()      # towards the sun
		if not is_nan(gl_row) and is_nan(scene_light.sun_elev_set) and is_nan(scene_light.sun_heading_set) \
				and CarMesh.sky_material != null:
			var m := CarMesh.sky_material
			var rpt: float = m.get_shader_parameter("rows_per_tan")
			var row: float = m.get_shader_parameter("horizon_row")
			var el := atan((row - gl_row) / maxf(rpt, 1.0))
			var hd := Vector2(d.x, d.z).normalized()
			d = Vector3(hd.x * cos(el), sin(el), hd.y * cos(el))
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
	glare.centre = speed.centre
	glare.size = gl_size; glare.ghosts = gl_ghosts
	var c: Color = scene_light.sun.light_color if sun != null else Color.WHITE
	var mx := maxf(c.r, maxf(c.g, c.b))
	glare.color = Color(c.r / mx, c.g / mx, c.b / mx) if mx > 0.0 else Color.WHITE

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

## The speed blur's panel labels (its fields go into the effect per drawn frame in _pre_draw).
func _apply_sb() -> void:
	if sb_label == null: return
	sb_label.text = "Speed blur × %.2f%s" % [sb_k, " (off)" if sb_k <= 0.0 else ""]
	sb_start_label.text = "Speed blur from %d km/h" % roundi(sb_start)
	sb_full_label.text = "Speed blur full at %d km/h" % roundi(sb_full)
	sb_centre_label.text = "Speed blur clear centre %.2f" % sb_centre
	sb_soft_label.text = "Speed blur edge softness %.2f" % sb_soft
	sb_samples_label.text = "Speed blur quality %d samples" % sb_samples

## The sun glare's panel labels (its fields go into the effect per drawn frame in _pre_draw_glare).
func _apply_gl() -> void:
	if gl_label == null: return
	gl_label.text = "Sun glare × %.2f%s" % [gl_k, " (off)" if gl_k <= 0.0 else
		(" (track × %.2f)" % gl_scene if gl_scene != 1.0 else "")]
	gl_size_label.text = "Sun glare size × %.2f" % gl_size
	gl_ghosts_label.text = "Lens ghosts × %.2f%s" % [gl_ghosts, " (off)" if gl_ghosts <= 0.0 else ""]

func set_motion_blur(v: float) -> void:
	mb_k = v; _apply_mb()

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
	gl_row = float(ls.get("glare_row", NAN))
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
	if not is_equal_approx(g.shadow_sat, 1.0) or not is_equal_approx(g.green_sat, 1.0):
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

## The grade's curve (lift, gain) with "shadow_sat" and "green_sat" as a 3D lookup table (LUT_N per side; kept
## while the values stay the same).
func _grade_lut(g: Dictionary) -> ImageTexture3D:
	var key := str([g.lift, g.gain, g.shadow_sat, g.green_sat])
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
				var k := lerpf(float(g.shadow_sat), 1.0, smoothstep(0.0, SHADOW_SAT_TO, l))
				var mx := maxf(c.x, maxf(c.y, c.z)); var mn := minf(c.x, minf(c.y, c.z))
				if mx - mn > 1e-5:
					var h := 0.0
					if mx == c.x: h = fposmod((c.y - c.z) / (mx - mn), 6.0)
					elif mx == c.y: h = (c.z - c.x) / (mx - mn) + 2.0
					else: h = (c.x - c.y) / (mx - mn) + 4.0
					h *= 60.0
					k *= lerpf(1.0, float(g.green_sat), smoothstep(35.0, 60.0, h) * (1.0 - smoothstep(140.0, 170.0, h)))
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
	var il := float(look_post.get("ssil", 0.0)) if m else 0.0
	env.ssil_enabled = il > 0.0; env.ssil_intensity = il; env.ssil_radius = float(look_post.get("ssil_radius", SSIL_RADIUS))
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

## Section "Scenery & rendering": "Anti-aliasing" Off / MSAA 2x / 4x / 8x / TAA / FSR 2, "SMAA" and "FSR 2 sharpening".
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

## Section "Lights, glow & post": "Ambient occlusion", "Colour grade", the speed blur's six rows, the sun glare's three,
## the motion blur's five.
func add_post_controls(box: VBoxContainer) -> void:
	ao_label = _gold_label("Contact shading under the cars, at wall feet and in corners (SSAO); 0 = off. --ssao=<k>, --nossao")
	_slider_row(box, ao_label, AO_K_MAX, ao_k, func(v: float) -> void: ao_k = v; apply_ao())
	grade_label = _gold_label("The track's colour grade (LIGHT_SCENE \"grade\") × k; 0 = neutral. --grade=<k>, --nograde")
	_slider_row(box, grade_label, GRADE_K_MAX, grade_k, func(v: float) -> void: grade_k = v; apply_grade())
	sb_label = _gold_label("Speed blur: a radial blur towards the view's centre that grows with the speed (the screen edges\nblur, the view ahead stays sharp; the own car, dashboard, HUD and mirror too). 0 = off. --speedblur=<k>, --nospeedblur")
	_slider_row(box, sb_label, SB_K_MAX, sb_k, func(v: float) -> void: sb_k = v; _apply_sb())
	sb_start_label = _gold_label("Below this speed no speed blur. --sbstart=<km/h>")
	_slider_row(box, sb_start_label, SB_SPEED_MAX, sb_start, func(v: float) -> void: sb_start = v; _apply_sb(), 0.0, 10.0)
	sb_full_label = _gold_label("From this speed the full speed blur (eased in between). --sbfull=<km/h>")
	_slider_row(box, sb_full_label, SB_SPEED_MAX, sb_full, func(v: float) -> void: sb_full = v; _apply_sb(), 0.0, 10.0)
	sb_centre_label = _gold_label("Radius of the sharp ellipse around the view's centre (1 = the picture's edge). --sbcenter=<r>")
	_slider_row(box, sb_centre_label, SB_CENTRE_MAX, sb_centre, func(v: float) -> void: sb_centre = v; _apply_sb())
	sb_soft_label = _gold_label("Width of the fade from the sharp centre to the full blur (1 = the picture's edge). --sbsoft=<r>")
	_slider_row(box, sb_soft_label, SB_SOFT_MAX, sb_soft, func(v: float) -> void: sb_soft = v; _apply_sb(), SB_SOFT_MIN)
	sb_samples_label = _gold_label("Samples along the blur: more = smoother, a little more GPU time. --sbsamples=<n>")
	_slider_row(box, sb_samples_label, SB_SAMPLES_MAX, sb_samples, func(v: float) -> void: sb_samples = int(v); _apply_sb(), SB_SAMPLES_MIN, 1.0)
	gl_label = _gold_label("Sun glare: a soft glare around the sun when looking towards it (hidden by hills, trees, cars;\noff in tunnels and on the night tracks). 0 = off. --sunglare=<k>, --nosunglare")
	_slider_row(box, gl_label, GL_K_MAX, gl_k, func(v: float) -> void: gl_k = v; _apply_gl())
	gl_size_label = _gold_label("Size of the sun glare (core, halo and ghosts). --glaresize=<k>")
	_slider_row(box, gl_size_label, GL_SIZE_MAX, gl_size, func(v: float) -> void: gl_size = v; _apply_gl(), GL_SIZE_MIN)
	gl_ghosts_label = _gold_label("Faint lens ghosts on the line from the sun through the picture's centre. 0 = off. --glareghosts=<k>")
	_slider_row(box, gl_ghosts_label, GL_GHOSTS_MAX, gl_ghosts, func(v: float) -> void: gl_ghosts = v; _apply_gl())
	mb_label = _gold_label("Motion blur (off by default, compare with the speed blur): the shutter in 1/60 s (0.5 = 1/120 s); the blur covers what moves in that time.\nThe own car, dashboard, HUD and mirror stay sharp. 0 = off. --motionblur=<k>, --nomotionblur")
	_slider_row(box, mb_label, MB_SHUTTER_MAX, mb_k, set_motion_blur)
	mb_len_label = _gold_label("Longest smear in pixels of the 3D picture (the road right next to the car at speed). --mblength=<px>")
	_slider_row(box, mb_len_label, MB_LENGTH_MAX, mb_length, func(v: float) -> void: mb_length = int(v); _apply_mb(), MB_LENGTH_MIN, 2)
	mb_samples_label = _gold_label("Samples along the smear: more = smoother long smears, a little more GPU time. --mbsamples=<n>")
	_slider_row(box, mb_samples_label, MB_SAMPLES_MAX, mb_samples, func(v: float) -> void: mb_samples = int(v); _apply_mb(), MB_SAMPLES_MIN, 1)
	mb_thr_label = _gold_label("Smears shorter than this (% of the picture height) are left out, longer ones fade in over the next\n1.25 %: slow motion (the far scenery, what the eye follows) stays sharp. 0 = all blur. --mbthreshold=<%>")
	_slider_row(box, mb_thr_label, MB_THRESHOLD_MAX, mb_threshold, func(v: float) -> void: mb_threshold = v; _apply_mb())
	mb_turn_label = _gold_label("Share of the camera's own turn that blurs (steering, the chase camera swinging); 0 = only\nthe travel and other cars blur. --mbturn=<k>")
	_slider_row(box, mb_turn_label, MB_TURN_MAX, mb_turn, func(v: float) -> void: mb_turn = v; _apply_mb(), 0.0, 0.01)
	apply_ao(); apply_grade(); _apply_mb(); _apply_sb(); _apply_gl()

## Section "Lights, glow & post": "Look" Classic / Modern and the Modern look's six sliders (no effect in Classic).
func add_look_controls(box: VBoxContainer) -> void:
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
	for r in rows:
		var lab := _gold_label(r[0]); look_labels.append(lab)
		_slider_row(box, lab, r[2], r[3], r[4], r[1], 0.01)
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

## Section "Sun, shadows & exposure": "Eye adaptation".
func add_exposure_control(box: VBoxContainer) -> void:
	exp_label = _gold_label("Short glare driving out of a long tunnel, mild dimming driving in; settled, the exposure is 1.\n0 = off. --exposure=<k>, --noexposure")
	_slider_row(box, exp_label, EXP_K_MAX, exp_k, func(v: float) -> void:
		exp_k = v; exp_label.text = "Eye adaptation × %.2f%s" % [v, " (off)" if v <= 0.0 else ""])
	exp_label.text = "Eye adaptation × %.2f%s" % [exp_k, " (off)" if exp_k <= 0.0 else ""]
