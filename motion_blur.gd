## Per-pixel motion blur (Reloaded only, the game has none): a CompositorEffect on the main camera after the
## transparent pass (before the glow and the tonemapper), compute shaders in fx/motion_blur.glsl. The filter is
## McGuire et al., "A Reconstruction Filter for Plausible Motion Blur" (I3D 2012): Godot's per-pixel motion vectors
## (needs_motion_vectors; with MSAA Godot resolves them like the depth), the longest blur vector per tile and per 3x3
## tiles, then a depth-aware gather along it with jittered samples. Own code; the Godot API usage follows the engine's
## compositor documentation. docs/LIGHTING.md section 1.11.5, every knob in table 2.8.
##
## Aimed at a subtle look (a short exposure, a modest cap, no blur when slow): at speed the scenery and the road
## near the screen edges get a soft, short smear, other cars a little; the own car in the chase view, the dashboard
## and the HUD stay sharp (the dashboard and HUD are 2D on top, this blurs the 3D picture only). The mirror's camera
## has no compositor: its picture stays sharp (small, and its view moves the other way).
##
## PostFx (post_fx.gd) owns the instance: strength (`k`), the frame time and the frame serial per drawn frame (main
## thread); cut() on view changes. Everything else runs on the render thread in _render_callback.
class_name MotionBlur
extends CompositorEffect

## Exposure: the blur covers what moves in SHUTTER_S (× k): a 180° shutter at 60 fps. Frame-rate independent: the
## motion vectors are per drawn frame, scaled by SHUTTER_S / frame time.
const SHUTTER_S := 1.0 / 120.0
## Longest blur (the whole smear, × k) as a share of the picture height: 2 % = 22 px at 1080 rows.
const CAP_FRAC := 0.02
## Dead zone: this much of the blur length (share of the height, × k) is cut off before the blur starts, so slow
## motion and standing stay sharp and the blur grows in without a step: 0.15 % = 1.6 px at 1080 rows.
const DEAD_FRAC := 0.0015
## Share of the camera's own turn that blurs the static world (steering, the chase camera's easing, the cockpit's
## pitch shake): low, only the travel smears the scenery much.
const ROT_KEEP := 0.25
## The blur fades out while the camera turns faster than this (deg/s): the look-back turn (180° in 0.1 s), spins.
const ROT_FADE_LO := 120.0
const ROT_FADE_HI := 300.0
## A camera jump larger than this in one frame (m) is a cut (reset, view change): no blur for CUT_FRAMES frames.
const CUT_JUMP_M := 10.0
const CUT_FRAMES := 2
## Soft depth of the gather (m, plus a share of the distance): a sample within it counts as level with the pixel.
const SOFT_Z_M := 0.5
const SOFT_Z_REL := 0.02
const TILE_MIN := 8                    # px: the tile textures are sized for the smallest tile
const K_MAX := 10.0

const CTX := &"motion_blur"

# --- main thread (PostFx) ---
var k := 1.0                           # panel "Motion blur" (--motionblur=<k>, --nomotionblur)
var frame_dt := 1.0 / 60.0             # the drawn frame's time (s)
var serial := 0                        # drawn frames (a gap: the effect was off, last frame's camera is stale)
var cut_frames := 0                    # > 0: no blur (a view change); counted down per rendered frame
var debug := 0                         # --mbdebug=1: motion vectors printed (MBDEBUG lines), 2: blur length as grey

# --- render thread ---
var _rd: RenderingDevice
var _file: RDShaderFile
var _shaders := {}
var _pipes := {}
var _sampler: RID
var _ubo: RID
var _prev_xform := Transform3D()
var _prev_proj := Projection()
var _prev_serial := -10
var _frame := 0

func _init() -> void:
	effect_callback_type = EFFECT_CALLBACK_TYPE_POST_TRANSPARENT
	needs_motion_vectors = true
	access_resolved_depth = true
	RenderingServer.call_on_render_thread(_init_rd)

func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _rd != null:
		for s: RID in _shaders.values(): if s.is_valid(): _rd.free_rid(s)   # frees its pipeline too
		if _sampler.is_valid(): _rd.free_rid(_sampler)
		if _ubo.is_valid(): _rd.free_rid(_ubo)

func _init_rd() -> void:
	_rd = RenderingServer.get_rendering_device()
	if _rd == null: return
	_file = load("res://fx/motion_blur.glsl")
	for v in ["prep", "tile", "neighbour", "gather"]:
		var spirv := _file.get_spirv(v)
		if spirv.compile_error_compute != "":
			push_error("motion_blur.glsl %s: %s" % [v, spirv.compile_error_compute]); return
		var s := _rd.shader_create_from_spirv(spirv, "motion_blur_" + v)
		_shaders[v] = s; _pipes[v] = _rd.compute_pipeline_create(s)
	var ss := RDSamplerState.new()
	ss.min_filter = RenderingDevice.SAMPLER_FILTER_NEAREST; ss.mag_filter = RenderingDevice.SAMPLER_FILTER_NEAREST
	_sampler = _rd.sampler_create(ss)
	_ubo = _rd.uniform_buffer_create(240)

## A view change, a reset: the next frames get no blur (their motion vectors span the jump).
func cut() -> void:
	cut_frames = CUT_FRAMES

static func _u(type: RenderingDevice.UniformType, binding: int, ids: Array) -> RDUniform:
	var u := RDUniform.new(); u.uniform_type = type; u.binding = binding
	for id: RID in ids: u.add_id(id)
	return u

## The textures of the context (recreated when the picture's size changes).
func _texture(rb: RenderSceneBuffersRD, tex_name: StringName, size: Vector2i, layers: int) -> RID:
	if rb.has_texture(CTX, tex_name):
		var f := rb.get_texture_format(CTX, tex_name)
		if f.width == size.x and f.height == size.y and f.array_layers == layers: return rb.get_texture(CTX, tex_name)
		rb.clear_context(CTX)
	return rb.create_texture(CTX, tex_name, RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT,
			RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT
			| RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT,
			RenderingDevice.TEXTURE_SAMPLES_1, size, layers, 1, true, false)

static func _mat(p: Projection) -> PackedFloat32Array:
	return PackedFloat32Array([p.x.x, p.x.y, p.x.z, p.x.w, p.y.x, p.y.y, p.y.z, p.y.w,
			p.z.x, p.z.y, p.z.z, p.z.w, p.w.x, p.w.y, p.w.z, p.w.w])

func _render_callback(cb_type: int, render_data: RenderData) -> void:
	if _rd == null or _pipes.size() < 4 or cb_type != EFFECT_CALLBACK_TYPE_POST_TRANSPARENT: return
	var rb := render_data.get_render_scene_buffers() as RenderSceneBuffersRD
	var sd := render_data.get_render_scene_data()
	if rb == null or sd == null: return
	var size := rb.get_internal_size()
	if size.x <= 0 or size.y <= 0: return
	var xform := sd.get_cam_transform()
	var proj := sd.get_cam_projection()
	# Is last frame's camera this one's predecessor, and no cut? Else no blur this frame (it starts on the next).
	var dt := maxf(frame_dt, 1e-3)
	var turn := rad_to_deg((_prev_xform.basis.orthonormalized().inverse() * xform.basis.orthonormalized()).get_rotation_quaternion().get_angle())
	var fade := 1.0 - smoothstep(ROT_FADE_LO, ROT_FADE_HI, turn / dt)
	var skip := serial != _prev_serial + 1 or cut_frames > 0 or proj != _prev_proj \
			or xform.origin.distance_to(_prev_xform.origin) > CUT_JUMP_M or fade <= 0.0 or k <= 0.0
	if cut_frames > 0: cut_frames -= 1
	var prev_xform := _prev_xform; var prev_proj := _prev_proj
	_prev_xform = xform; _prev_proj = proj; _prev_serial = serial
	_frame += 1
	if skip and debug == 0: return
	var ke := k * fade
	var h := float(size.y)
	var cap := CAP_FRAC * h * k
	var tile := maxi(TILE_MIN, ceili(cap * 0.5))
	var pf := PackedFloat32Array()
	pf.append_array(_mat(proj.inverse()))
	pf.append_array(_mat(prev_proj * Projection(prev_xform.affine_inverse() * xform)))
	pf.append_array(_mat(prev_proj * Projection(Transform3D(prev_xform.basis.inverse() * xform.basis, Vector3.ZERO))))
	pf.append_array([SHUTTER_S / dt * ke, cap, DEAD_FRAC * h * k, ROT_KEEP])
	pf.append_array([SOFT_Z_M, SOFT_Z_REL, float(debug), 0.0])
	var bytes := pf.to_byte_array()
	bytes.append_array(PackedInt32Array([size.x, size.y, tile, _frame]).to_byte_array())
	_rd.buffer_update(_ubo, 0, bytes.size(), bytes)
	var views := rb.get_view_count()
	var tiles := Vector2i(ceili(float(size.x) / TILE_MIN), ceili(float(size.y) / TILE_MIN))
	_texture(rb, &"src", size, views); _texture(rb, &"vel", size, views)
	_texture(rb, &"tile", tiles, views); _texture(rb, &"near", tiles, views)
	var px_groups := Vector2i(ceili(size.x / 8.0), ceili(size.y / 8.0))
	var used := Vector2i(ceili(float(size.x) / tile), ceili(float(size.y) / tile))
	var tile_groups := Vector2i(ceili(used.x / 8.0), ceili(used.y / 8.0))
	const IMG := RenderingDevice.UNIFORM_TYPE_IMAGE
	const SMP := RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
	var ubo := _u(RenderingDevice.UNIFORM_TYPE_UNIFORM_BUFFER, 0, [_ubo])
	for view in views:
		var color := rb.get_color_layer(view)
		var depth := rb.get_depth_layer(view)
		var velocity := rb.get_velocity_layer(view)
		var src := rb.get_texture_slice(CTX, &"src", view, 0, 1, 1)
		var vel := rb.get_texture_slice(CTX, &"vel", view, 0, 1, 1)
		var tl := rb.get_texture_slice(CTX, &"tile", view, 0, 1, 1)
		var nr := rb.get_texture_slice(CTX, &"near", view, 0, 1, 1)
		var passes := [
			["prep", [ubo, _u(SMP, 1, [_sampler, velocity]), _u(SMP, 2, [_sampler, depth]), _u(IMG, 3, [color]),
					_u(IMG, 4, [src]), _u(IMG, 5, [vel])], px_groups],
			["tile", [ubo, _u(IMG, 1, [vel]), _u(IMG, 2, [tl])], tile_groups],
			["neighbour", [ubo, _u(IMG, 1, [tl]), _u(IMG, 2, [nr])], tile_groups],
			["gather", [ubo, _u(IMG, 1, [vel]), _u(IMG, 2, [nr]), _u(IMG, 3, [src]), _u(IMG, 4, [color])], px_groups],
		]
		if debug != 0: passes = passes.slice(0, 1)   # the prep pass writes the debug picture itself
		var cl := _rd.compute_list_begin()
		for i in passes.size():
			var ps: Array = passes[i]
			if i > 0: _rd.compute_list_add_barrier(cl)
			_rd.compute_list_bind_compute_pipeline(cl, _pipes[ps[0]])
			_rd.compute_list_bind_uniform_set(cl, UniformSetCacheRD.get_cache(_shaders[ps[0]], 0, ps[1]), 0)
			var g: Vector2i = ps[2]
			_rd.compute_list_dispatch(cl, g.x, g.y, 1)
		_rd.compute_list_end()
		if debug == 1 and _frame % 20 == 0: _debug_print(rb, size)

func _debug_print(rb: RenderSceneBuffersRD, size: Vector2i) -> void:
	var data := _rd.texture_get_data(rb.get_texture(CTX, &"vel"), 0)
	# 8 spots (picture shares): Godot's motion vector, the static world's under this camera move (px per frame)
	var line := "MBDEBUG dt %.4f, at x,y: [motion vector] [static world]:" % frame_dt
	for f in [Vector2(0.5, 0.15), Vector2(0.5, 0.45), Vector2(0.25, 0.65), Vector2(0.5, 0.72), Vector2(0.8, 0.33), Vector2(0.5, 0.97), Vector2(0.05, 0.55), Vector2(0.95, 0.55)]:
		var q := Vector2i(int(f.x * size.x), int(f.y * size.y))
		var o := (q.y * size.x + q.x) * 8
		line += " %.2f,%.2f [%.1f %.1f] [%.1f %.1f]" % [f.x, f.y, data.decode_half(o), data.decode_half(o + 2), data.decode_half(o + 4), data.decode_half(o + 6)]
	print(line)
