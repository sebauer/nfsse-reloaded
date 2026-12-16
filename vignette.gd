## Vignette (Reloaded only, part of the "modern" look, post_fx.gd LOOK_*): the picture darkens gently towards its
## corners. A CompositorEffect on the main camera (plain RenderingDevice, one compute shader, in place), after the
## transparent pass (HDR, before glow and tonemapper), after the speed blur. Only the 3D picture of the main camera:
## the rear-view mirror, the dashboard (2D) and the HUD are not darkened. PostFx (post_fx.gd) owns it and sets
## `strength`. Every knob: docs/LIGHTING.md 1.11.7.
##
## Per pixel: r = the distance from the picture centre, scaled so the corners are at 1 (the edge midpoints at
## width / diagonal and height / diagonal); factor = 1 - strength × smoothstep(INNER, 1, r)^2 (no darkening inside
## INNER, the corners get `strength`).
class_name Vignette
extends CompositorEffect

const INNER := 0.3          # share of the half diagonal without darkening

var strength := 0.0         # darkening in the corners (linear HDR, before the tonemapper; 0 = off)

const SHADER := """
#version 450
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
layout(rgba16f, set = 0, binding = 0) uniform restrict image2D img;
layout(push_constant, std430) uniform Params {
	vec2 size; float strength; float inner;
} p;
void main() {
	ivec2 px = ivec2(gl_GlobalInvocationID.xy);
	if (px.x >= int(p.size.x) || px.y >= int(p.size.y)) return;
	vec2 d = (vec2(px) + 0.5) - 0.5 * p.size;
	float r = length(d) / (0.5 * length(p.size));
	float s = smoothstep(p.inner, 1.0, r);
	vec4 c = imageLoad(img, px);
	imageStore(img, px, vec4(c.rgb * (1.0 - p.strength * s * s), c.a));
}
"""

var _rd: RenderingDevice
var _shader := RID()
var _pipeline := RID()
var _warned := false

func _init() -> void:
	effect_callback_type = EFFECT_CALLBACK_TYPE_POST_TRANSPARENT
	access_resolved_color = true   # MSAA: the resolved buffer
	enabled = false
	_rd = RenderingServer.get_rendering_device()
	if _rd == null: return
	RenderingServer.call_on_render_thread(_init_rd)

func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _rd != null:
		for rid: RID in [_pipeline, _shader]:
			if rid.is_valid(): _rd.free_rid(rid)

func _init_rd() -> void:
	var s := RDShaderSource.new(); s.language = RenderingDevice.SHADER_LANGUAGE_GLSL; s.source_compute = SHADER
	var spirv := _rd.shader_compile_spirv_from_source(s)
	if spirv.compile_error_compute != "":
		push_error("Vignette: " + spirv.compile_error_compute); return
	_shader = _rd.shader_create_from_spirv(spirv)
	if _shader.is_valid(): _pipeline = _rd.compute_pipeline_create(_shader)

func _render_callback(type: int, render_data: RenderData) -> void:
	if type != EFFECT_CALLBACK_TYPE_POST_TRANSPARENT or strength <= 0.0 or not _pipeline.is_valid(): return
	var rsb := render_data.get_render_scene_buffers() as RenderSceneBuffersRD
	if rsb == null: return
	var size := rsb.get_internal_size()
	if size.x == 0 or size.y == 0: return
	@warning_ignore("integer_division")
	var gx := (size.x - 1) / 8 + 1
	@warning_ignore("integer_division")
	var gy := (size.y - 1) / 8 + 1
	for view in rsb.get_view_count():
		var color := rsb.get_color_layer(view)
		if _rd.texture_get_format(color).format != RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT:
			if not _warned: push_warning("Vignette: colour buffer is not RGBA16F, skipped"); _warned = true
			return
		var u := RDUniform.new(); u.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE; u.binding = 0; u.add_id(color)
		var uset := UniformSetCacheRD.get_cache(_shader, 0, [u])
		var pc := PackedFloat32Array([size.x, size.y, strength, INNER])
		var cl := _rd.compute_list_begin()
		_rd.compute_list_bind_compute_pipeline(cl, _pipeline)
		_rd.compute_list_bind_uniform_set(cl, uset, 0)
		_rd.compute_list_set_push_constant(cl, pc.to_byte_array(), pc.size() * 4)
		_rd.compute_list_dispatch(cl, gx, gy, 1)
		_rd.compute_list_end()
