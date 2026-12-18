## Speed blur (Reloaded only): the "view blur" of modern racing games (Forza Horizon, Gran Turismo): the scenery
## streaks along its motion on the screen while the view ahead stays sharp. Built like a camera-translation motion blur
## with a stylised strength: the streaks run along the lines from the focus of expansion (the point the camera moves
## towards, so they converge where the car is going), their length grows with the distance from that point and falls
## with the pixel's depth (screen motion of a static point ∝ offset / depth when driving forward), so the near road and
## the roadside streak while the far centre and the sky stay sharp. Not a per-pixel motion blur (that one, the addon,
## was removed 2026-12-17): the length is stylised (a speed curve, a cap), not the true shutter. A CompositorEffect on the main
## camera (plain RenderingDevice, one compute shader), after the transparent pass (HDR, before glow and tonemapper).
## PostFx (post_fx.gd) owns it and sets its fields per drawn frame. Every knob: docs/LIGHTING.md 1.11.6.
##
## Per pixel: d = its offset from the centre (uv), r = |2 d| (the picture's edge at 1 in both axes), the clear-centre
## mask smoothstep(clear, clear + soft, r), the depth share f = max(min(1, near_m / z), far) (full up to near_m, then
## ∝ 1 / z, never below `far`; the sky has z = ∞: `far`), length = d × amount × mask × f, capped at `max_len` of the
## picture height. Taps centred on the pixel (a shutter: half before, half after), their number follows the length
## (about one per TAP_PX pixels, at most `samples`), jittered per pixel by interleaved gradient noise (no steps). The
## own car (chase views): pixels whose point (from the depth) lies inside the car's box are the car: not blurred, and
## taps that land on them do not count (no smear of the car into the scenery); the road around it blurs as everywhere.
class_name SpeedBlur
extends CompositorEffect

const TAP_PX := 3.0        # aim: one tap per this many pixels of blur length

var amount := 0.0          # blur length as a share of the pixel's offset from the centre at depth share 1 (0 = off)
var centre := Vector2(0.5, 0.5)   # the focus of expansion in picture coordinates (0 ... 1, y down)
var clear := 0.15          # radius of the clear centre (picture edge = 1)
var soft := 0.5            # width of the falloff from the clear centre to full blur
var samples := 16          # most taps per pixel
var near_m := 12.0         # m: full length up to this depth, ∝ 1 / depth beyond
var far := 0.1             # the least depth share (far scenery, sky)
var max_len := 0.25        # longest blur, share of the picture height
## The own car's box for the depth test: a pixel's point in the box's frame = depth × (car_c0 + car_c1 × u +
## car_c2 × v) + car_t (PostFx._sb_car folds the camera's rays and the view-to-car transform into these), inside if
## every |axis| < car_half; the blur fades in over car_fade m outside it. car_half 0: no car drawn.
var car_c0 := Vector3.ZERO
var car_c1 := Vector3.ZERO
var car_c2 := Vector3.ZERO
var car_t := Vector3.ZERO
var car_half := Vector3.ZERO
var car_fade := 0.2

const SHADER := """
#version 450
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
layout(set = 0, binding = 0) uniform sampler2D src_tex;
layout(set = 0, binding = 1) uniform sampler2D depth_tex;
layout(rgba16f, set = 0, binding = 2) uniform restrict writeonly image2D dst_img;
layout(push_constant, std430) uniform Params {
	vec2 centre; vec2 size;
	float amount; float clear; float soft; float samples;
	float near_m; float far_share; float pzz; float pwz;
	float max_len; float tap_px; float car_fade; float pad0;
	vec4 c0; vec4 c1; vec4 c2; vec4 ct;    // the car box mapping (xyz), its half size in c0.w, c1.w, c2.w
} p;

// view distance from the depth buffer (Godot's reverse Z: 0 at the far plane; the sky stays at 0): the projection's
// z row gives depth = -pzz + pwz / distance
float lin_depth(vec2 uv) {
	float d = textureLod(depth_tex, uv, 0.0).r;
	return d <= 0.0 ? 1e9 : p.pwz / max(d + p.pzz, 1e-9);
}

// 0 on the own car (the pixel's point inside its box), 1 from car_fade m outside it
float not_car(vec2 uv, float z) {
	vec3 q = abs(z * (p.c0.xyz + p.c1.xyz * uv.x + p.c2.xyz * uv.y) + p.ct.xyz) - vec3(p.c0.w, p.c1.w, p.c2.w);
	return smoothstep(0.0, p.car_fade, max(q.x, max(q.y, q.z)));
}

void main() {
	ivec2 px = ivec2(gl_GlobalInvocationID.xy);
	if (px.x >= int(p.size.x) || px.y >= int(p.size.y)) return;
	vec2 uv = (vec2(px) + 0.5) / p.size;
	vec4 base = textureLod(src_tex, uv, 0.0);
	vec2 d = uv - p.centre;
	float w = smoothstep(p.clear, p.clear + p.soft, length(d * 2.0));
	if (w > 0.0) {
		float z = lin_depth(uv);
		w *= max(min(1.0, p.near_m / z), p.far_share) * (p.c0.w > 0.0 ? not_car(uv, z) : 1.0);
	}
	vec2 v = d * (p.amount * w);                  // the whole streak (uv), centred on the pixel
	float len_px = length(v * p.size);
	float cap = p.max_len * p.size.y;
	if (len_px > cap) { v *= cap / len_px; len_px = cap; }
	if (len_px < 1.0) { imageStore(dst_img, px, base); return; }
	int n = int(clamp(ceil(len_px / p.tap_px), 2.0, p.samples));
	float j = fract(52.9829189 * fract(dot(vec2(px), vec2(0.06711056, 0.00583715))));   // interleaved gradient noise
	vec3 acc = base.rgb; float wsum = 1.0;
	for (int i = 0; i < n; i++) {
		vec2 suv = uv + v * ((float(i) + j) / float(n) - 0.5);
		float tw = p.c0.w > 0.0 ? not_car(suv, lin_depth(suv)) : 1.0;
		acc += textureLod(src_tex, suv, 0.0).rgb * tw; wsum += tw;
	}
	imageStore(dst_img, px, vec4(acc / wsum, base.a));
}
"""

const COPY_SHADER := """
#version 450
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
layout(rgba16f, set = 0, binding = 0) uniform restrict readonly image2D src_img;
layout(rgba16f, set = 0, binding = 1) uniform restrict writeonly image2D dst_img;
void main() {
	ivec2 px = ivec2(gl_GlobalInvocationID.xy);
	if (any(greaterThanEqual(px, imageSize(src_img)))) return;
	imageStore(dst_img, px, imageLoad(src_img, px));
}
"""

var _rd: RenderingDevice
var _shader := RID()
var _pipeline := RID()
var _copy_shader := RID()
var _copy_pipeline := RID()
var _sampler := RID()
var _warned := false

func _init() -> void:
	effect_callback_type = EFFECT_CALLBACK_TYPE_POST_TRANSPARENT
	access_resolved_color = true; access_resolved_depth = true   # MSAA: the resolved buffers
	enabled = false
	_rd = RenderingServer.get_rendering_device()
	if _rd == null: return
	RenderingServer.call_on_render_thread(_init_rd)

func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _rd != null:
		for rid: RID in [_pipeline, _shader, _copy_pipeline, _copy_shader, _sampler]:
			if rid.is_valid(): _rd.free_rid(rid)

func _compile(src: String) -> RID:
	var s := RDShaderSource.new(); s.language = RenderingDevice.SHADER_LANGUAGE_GLSL; s.source_compute = src
	var spirv := _rd.shader_compile_spirv_from_source(s)
	if spirv.compile_error_compute != "":
		push_error("SpeedBlur: " + spirv.compile_error_compute); return RID()
	return _rd.shader_create_from_spirv(spirv)

func _init_rd() -> void:
	_shader = _compile(SHADER)
	_copy_shader = _compile(COPY_SHADER)
	if not _shader.is_valid() or not _copy_shader.is_valid(): return
	_pipeline = _rd.compute_pipeline_create(_shader)
	_copy_pipeline = _rd.compute_pipeline_create(_copy_shader)
	var ss := RDSamplerState.new()
	ss.min_filter = RenderingDevice.SAMPLER_FILTER_LINEAR; ss.mag_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	ss.repeat_u = RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE; ss.repeat_v = RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE
	_sampler = _rd.sampler_create(ss)

static func _uniform(type: RenderingDevice.UniformType, binding: int, ids: Array[RID]) -> RDUniform:
	var u := RDUniform.new(); u.uniform_type = type; u.binding = binding
	for id in ids: u.add_id(id)
	return u

func _render_callback(type: int, render_data: RenderData) -> void:
	if type != EFFECT_CALLBACK_TYPE_POST_TRANSPARENT or amount <= 0.0 or not _pipeline.is_valid(): return
	var rsb := render_data.get_render_scene_buffers() as RenderSceneBuffersRD
	if rsb == null: return
	var size := rsb.get_internal_size()
	if size.x == 0 or size.y == 0: return
	# the camera's projection as the renderer uses it (Y flipped, reverse Z): its z row turns depth into distance
	var proj := render_data.get_render_scene_data().get_cam_projection()
	@warning_ignore("integer_division")
	var gx := (size.x - 1) / 8 + 1
	@warning_ignore("integer_division")
	var gy := (size.y - 1) / 8 + 1
	for view in rsb.get_view_count():
		var color := rsb.get_color_layer(view)
		var depth := rsb.get_depth_layer(view)
		if _rd.texture_get_format(color).format != RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT:
			if not _warned: push_warning("SpeedBlur: colour buffer is not RGBA16F, skipped"); _warned = true
			return
		if not rsb.has_texture("speed_blur", "src"):
			rsb.create_texture("speed_blur", "src", RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT,
					RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_STORAGE_BIT,
					RenderingDevice.TEXTURE_SAMPLES_1, size, 1, 1, true, false)
		var src := rsb.get_texture_slice("speed_blur", "src", 0, 0, 1, 1)
		# pass 1: the picture into the copy
		var cset := UniformSetCacheRD.get_cache(_copy_shader, 0, [
			_uniform(RenderingDevice.UNIFORM_TYPE_IMAGE, 0, [color]),
			_uniform(RenderingDevice.UNIFORM_TYPE_IMAGE, 1, [src])])
		var cl := _rd.compute_list_begin()
		_rd.compute_list_bind_compute_pipeline(cl, _copy_pipeline)
		_rd.compute_list_bind_uniform_set(cl, cset, 0)
		_rd.compute_list_dispatch(cl, gx, gy, 1)
		_rd.compute_list_end()
		# pass 2: the blur from the copy back into the picture
		var bset := UniformSetCacheRD.get_cache(_shader, 0, [
			_uniform(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 0, [_sampler, src]),
			_uniform(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 1, [_sampler, depth]),
			_uniform(RenderingDevice.UNIFORM_TYPE_IMAGE, 2, [color])])
		var pc := PackedFloat32Array([centre.x, centre.y, size.x, size.y, amount, clear, soft, float(samples),
				near_m, far, proj.z.z, proj.w.z, max_len, TAP_PX, car_fade, 0.0,
				car_c0.x, car_c0.y, car_c0.z, car_half.x, car_c1.x, car_c1.y, car_c1.z, car_half.y,
				car_c2.x, car_c2.y, car_c2.z, car_half.z, car_t.x, car_t.y, car_t.z, 0.0])
		cl = _rd.compute_list_begin()
		_rd.compute_list_bind_compute_pipeline(cl, _pipeline)
		_rd.compute_list_bind_uniform_set(cl, bset, 0)
		_rd.compute_list_set_push_constant(cl, pc.to_byte_array(), pc.size() * 4)
		_rd.compute_list_dispatch(cl, gx, gy, 1)
		_rd.compute_list_end()
