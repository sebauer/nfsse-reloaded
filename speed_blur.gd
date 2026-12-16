## Speed blur (Reloaded only): a stylised radial blur towards the projection centre that grows with the player car's
## speed, as racing games use it for the sense of speed (subtle, Forza Horizon 5 style). Not a motion blur: the length
## does not follow each pixel's motion, it grows with the distance from the centre, so the screen edges blur and the
## view ahead stays sharp. A CompositorEffect on the main camera (plain RenderingDevice, one compute shader), after the
## transparent pass (HDR, before glow and tonemapper). PostFx (post_fx.gd) owns it and sets its fields per drawn frame.
## Every knob: docs/LIGHTING.md 1.11.6.
##
## Per pixel: the offset from the centre in picture coordinates (the screen edge at 1 in both axes, so the clear centre
## is an ellipse shaped like the picture), a mask smoothstep(clear, clear + soft, r), the length
## `amount` × mask × the pixel's distance from the centre (a share of the distance, the same at every resolution).
## `samples` taps along the line towards the centre, jittered per pixel by interleaved gradient noise (no steps),
## weighted lighter towards the far end. Depth: pixels nearer than near_lo ... near_hi (the own car in the chase views)
## are not blurred and taps that land on them do not count (no smear of the car into the scenery); the sky
## (depth at the far plane) gets `sky` × the blur.
class_name SpeedBlur
extends CompositorEffect

var amount := 0.0          # blur length as a share of the pixel's distance from the centre (0 = off)
var centre := Vector2(0.5, 0.5)   # the projection centre in picture coordinates (0 ... 1, y down)
var clear := 0.35          # radius of the clear centre (picture edge = 1)
var soft := 0.6            # width of the falloff from the clear centre to full blur
var samples := 8           # taps per pixel
var near_lo := 0.0         # m: nearer than this no blur (the own car)
var near_hi := 0.0         # m: full blur from here
var sky := 0.3             # share of the blur on the sky

const SHADER := """
#version 450
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
layout(set = 0, binding = 0) uniform sampler2D src_tex;
layout(set = 0, binding = 1) uniform sampler2D depth_tex;
layout(rgba16f, set = 0, binding = 2) uniform restrict writeonly image2D dst_img;
layout(push_constant, std430) uniform Params {
	vec2 centre; vec2 size;
	float amount; float clear; float soft; float samples;
	float near_lo; float near_hi; float pzz; float pwz;
	float sky; float pad0; float pad1; float pad2;
} p;

// view distance from the depth buffer (Godot's reverse Z: 0 at the far plane; the sky stays at 0): the projection's
// z row gives depth = -pzz + pwz / distance
float lin_depth(vec2 uv) {
	float d = textureLod(depth_tex, uv, 0.0).r;
	return d <= 0.0 ? 1e9 : p.pwz / max(d + p.pzz, 1e-9);
}

// 1 where the pixel may blur / count: 0 nearer than near_lo (the own car), 1 from near_hi
float far_enough(float z) {
	return p.near_hi > p.near_lo ? smoothstep(p.near_lo, p.near_hi, z) : 1.0;
}

void main() {
	ivec2 px = ivec2(gl_GlobalInvocationID.xy);
	if (px.x >= int(p.size.x) || px.y >= int(p.size.y)) return;
	vec2 uv = (vec2(px) + 0.5) / p.size;
	vec4 base = textureLod(src_tex, uv, 0.0);
	float r = length((uv - p.centre) * 2.0);
	float w = smoothstep(p.clear, p.clear + p.soft, r);
	if (w > 0.0) {
		float z = lin_depth(uv);
		w *= far_enough(z) * (z >= 1e9 ? p.sky : 1.0);
	}
	vec2 v = (uv - p.centre) * (p.amount * w);    // the whole line, towards the centre
	if (dot(v * p.size, v * p.size) < 0.25) { imageStore(dst_img, px, base); return; }   // under half a pixel
	int n = int(p.samples);
	float j = fract(52.9829189 * fract(dot(vec2(px), vec2(0.06711056, 0.00583715))));   // interleaved gradient noise
	vec3 acc = base.rgb; float wsum = 1.0;
	for (int i = 0; i < n; i++) {
		float t = (float(i) + j) / float(n);
		vec2 suv = uv - v * t;
		float tw = (1.0 - 0.5 * t) * far_enough(lin_depth(suv));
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
				near_lo, near_hi, proj.z.z, proj.w.z, sky, 0.0, 0.0, 0.0])
		cl = _rd.compute_list_begin()
		_rd.compute_list_bind_compute_pipeline(cl, _pipeline)
		_rd.compute_list_bind_uniform_set(cl, bset, 0)
		_rd.compute_list_set_push_constant(cl, pc.to_byte_array(), pc.size() * 4)
		_rd.compute_list_dispatch(cl, gx, gy, 1)
		_rd.compute_list_end()
