## Sun glare (Reloaded only, "Mehr Lametta" part D): a soft glare around the sun when the camera looks towards it, and
## a few faint lens ghosts along the line from the sun through the picture's centre. A CompositorEffect on the main
## camera (plain RenderingDevice, two compute passes), after the transparent pass (HDR, before glow and tonemapper),
## after the road reflections and before the vignette: the glare is added in linear HDR, so Godot's glow blooms its core and
## the film curve (AgX in the Modern look) rolls it off instead of clipping it flat. Only the 3D picture of the main
## camera: the rear-view mirror, the 2D dashboard and the HUD get none. PostFx (post_fx.gd) owns it and sets its fields
## per drawn frame (where the sun is on the screen, the strength from the knob, the scene, the screen edge and the
## tunnel). Every knob: docs/LIGHTING.md 1.11.9.
##
## Pass 1 (occlusion, one work group): OCC_TAPS depth taps in a disc of `occ_radius` px around the sun (a Vogel
## spiral; taps off the picture are clamped to its edge); the share that sees the sky (depth at the far plane) is the
## sun's visibility. Eased on the GPU (no read-back): a one-float storage buffer keeps the last value, each frame moves
## it `rate` of the way to the new share (rate 1 on the first frame and after a cut), so a tree passing in front of the
## sun dims the glare over a few frames instead of popping.
## Pass 2 (glare, full resolution, in place): s = strength × visibility; per pixel, r = the distance to the sun in
## picture heights, glare = s × colour × (CORE × exp(-(r / core r)^2) + HALO / (1 + (r / halo r)^2)^1.5 + VEIL ×
## exp(-r / veil r)) (the core whiter than the sun's colour, and only on sky pixels: it is the sun itself), plus `ghosts` × s × GHOSTS: soft discs at fixed fractions
## of the way from the sun through the projection centre, each faintly tinted. The radii × `size`.
class_name SunGlare
extends CompositorEffect

const OCC_TAPS := 64
const CORE := 3.0             # HDR peak of the core (linear, before exposure)
const CORE_R := 0.008         # core radius (picture heights)
const HALO := 0.45            # HDR peak of the halo
const HALO_R := 0.045
const VEIL := 0.06            # the wide veil (contrast lost around the sun)
const VEIL_R := 0.35
## Ghosts: [t along sun -> centre (1 = the centre, 2 = the mirror point), radius (picture heights), intensity, tint]
const GHOSTS := [
	[0.55, 0.018, 0.07, Color(1.0, 0.75, 0.45)],
	[1.35, 0.030, 0.045, Color(0.55, 1.0, 0.75)],
	[1.75, 0.060, 0.035, Color(0.55, 0.7, 1.0)],
	[2.25, 0.110, 0.025, Color(0.9, 0.65, 1.0)],
]

var sun_uv := Vector2(0.5, 0.5)   # the sun in picture coordinates (0 ... 1, y down; may lie off the picture)
var centre := Vector2(0.5, 0.5)   # the projection centre (the ghosts' axis)
var strength := 0.0               # × the glare (knob × scene × screen edge × tunnel; 0 = off, no cost)
var size := 1.0                   # × every radius
var ghosts := 1.0                 # × the ghosts (0 = none)
var color := Color(1, 1, 1)       # the sun's colour (normalised to its largest channel)
var occ_radius := 0.012           # occlusion disc radius (picture heights, × size)
var rate := 1.0                   # share of the way the eased visibility moves this frame (1 = jump)

const OCC_SHADER := """
#version 450
layout(local_size_x = 64, local_size_y = 1, local_size_z = 1) in;
layout(set = 0, binding = 0) uniform sampler2D depth_tex;
layout(set = 0, binding = 1, std430) restrict buffer Vis { float v; float pad[3]; } vis;
layout(push_constant, std430) uniform Params {
	vec2 sun; vec2 size; float radius; float rate; float pad0; float pad1;
} p;
shared float sky[64];
void main() {
	uint i = gl_LocalInvocationID.x;
	float r = p.radius * sqrt((float(i) + 0.5) / 64.0);
	float a = float(i) * 2.39996323;
	ivec2 q = ivec2(clamp(p.sun + r * vec2(cos(a), sin(a)), vec2(0.0), p.size - 1.0));
	sky[i] = texelFetch(depth_tex, q, 0).r <= 0.0 ? 1.0 : 0.0;
	barrier();
	for (uint s = 32u; s > 0u; s >>= 1u) {
		if (i < s) sky[i] += sky[i + s];
		barrier();
	}
	if (i == 0u) vis.v = mix(vis.v, sky[0] / 64.0, p.rate);
}
"""

const GLARE_SHADER := """
#version 450
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
layout(rgba16f, set = 0, binding = 0) uniform restrict image2D img;
layout(set = 0, binding = 1, std430) restrict readonly buffer Vis { float v; float pad[3]; } vis;
layout(set = 0, binding = 2) uniform sampler2D depth_tex;
layout(push_constant, std430) uniform Params {
	vec2 sun; vec2 size;          // px
	vec2 centre; float strength; float ghosts;
	vec4 color;                   // rgb, size (× every radius)
} p;
const float CORE = %f, CORE_R = %f, HALO = %f, HALO_R = %f, VEIL = %f, VEIL_R = %f;
const vec4 G[4] = vec4[4](%s);   // t, radius, intensity
const vec3 T[4] = vec3[4](%s);   // tints

vec3 ghost(vec2 px, int i) {
	vec2 c = p.sun + (p.centre - p.sun) * G[i].x;
	float d = length(px - c) / (G[i].y * p.size.y * p.color.a);
	return T[i] * (G[i].z * smoothstep(1.0, 0.55, d) * (0.75 + 0.25 * smoothstep(0.3, 0.95, d)));
}

void main() {
	ivec2 q = ivec2(gl_GlobalInvocationID.xy);
	if (q.x >= int(p.size.x) || q.y >= int(p.size.y)) return;
	float s = p.strength * vis.v;
	if (s < 1e-4) return;
	vec2 px = vec2(q) + 0.5;
	float r = length(px - p.sun) / (p.size.y * p.color.a);
	// the core is the sun itself: only on the sky (a branch or a roof edge in front of it stays dark)
	float core = CORE * exp(-pow(r / CORE_R, 2.0));
	if (core > 1e-3 && texelFetch(depth_tex, q, 0).r > 0.0) core = 0.0;
	float halo = HALO * pow(1.0 + pow(r / HALO_R, 2.0), -1.5);
	float veil = VEIL * exp(-r / VEIL_R);
	vec3 add = mix(p.color.rgb, vec3(1.0), 0.6) * core + p.color.rgb * (halo + veil);
	if (p.ghosts > 0.0)
		add += p.color.rgb * p.ghosts * (ghost(px, 0) + ghost(px, 1) + ghost(px, 2) + ghost(px, 3));
	vec4 c = imageLoad(img, q);
	imageStore(img, q, vec4(c.rgb + add * s, c.a));
}
"""

## GLARE_SHADER with the shape constants and the ghost table filled in.
static func glare_source() -> String:
	var g := PackedStringArray(); var t := PackedStringArray()
	for e in GHOSTS:
		g.append("vec4(%f, %f, %f, 0.0)" % [e[0], e[1], e[2]])
		t.append("vec3(%f, %f, %f)" % [e[3].r, e[3].g, e[3].b])
	return GLARE_SHADER % [CORE, CORE_R, HALO, HALO_R, VEIL, VEIL_R, ", ".join(g), ", ".join(t)]

var _rd: RenderingDevice
var _occ_shader := RID()
var _occ_pipeline := RID()
var _glare_shader := RID()
var _glare_pipeline := RID()
var _vis := RID()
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
		for rid: RID in [_occ_pipeline, _occ_shader, _glare_pipeline, _glare_shader, _vis, _sampler]:
			if rid.is_valid(): _rd.free_rid(rid)

func _compile(src: String) -> RID:
	var s := RDShaderSource.new(); s.language = RenderingDevice.SHADER_LANGUAGE_GLSL; s.source_compute = src
	var spirv := _rd.shader_compile_spirv_from_source(s)
	if spirv.compile_error_compute != "":
		push_error("SunGlare: " + spirv.compile_error_compute); return RID()
	return _rd.shader_create_from_spirv(spirv)

func _init_rd() -> void:
	_occ_shader = _compile(OCC_SHADER)
	_glare_shader = _compile(glare_source())
	if not _occ_shader.is_valid() or not _glare_shader.is_valid(): return
	_occ_pipeline = _rd.compute_pipeline_create(_occ_shader)
	_glare_pipeline = _rd.compute_pipeline_create(_glare_shader)
	var zero := PackedByteArray(); zero.resize(16)
	_vis = _rd.storage_buffer_create(16, zero)

static func _uniform(type: RenderingDevice.UniformType, binding: int, ids: Array[RID]) -> RDUniform:
	var u := RDUniform.new(); u.uniform_type = type; u.binding = binding
	for id in ids: u.add_id(id)
	return u

func _render_callback(type: int, render_data: RenderData) -> void:
	if type != EFFECT_CALLBACK_TYPE_POST_TRANSPARENT or strength <= 0.0 or not _glare_pipeline.is_valid(): return
	var rsb := render_data.get_render_scene_buffers() as RenderSceneBuffersRD
	if rsb == null: return
	var sz := rsb.get_internal_size()
	if sz.x == 0 or sz.y == 0: return
	if not _sampler.is_valid():
		var ss := RDSamplerState.new()
		ss.min_filter = RenderingDevice.SAMPLER_FILTER_NEAREST; ss.mag_filter = RenderingDevice.SAMPLER_FILTER_NEAREST
		_sampler = _rd.sampler_create(ss)
	var sun_px := sun_uv * Vector2(sz)
	@warning_ignore("integer_division")
	var gx := (sz.x - 1) / 8 + 1
	@warning_ignore("integer_division")
	var gy := (sz.y - 1) / 8 + 1
	for view in rsb.get_view_count():
		var col := rsb.get_color_layer(view)
		var depth := rsb.get_depth_layer(view)
		if _rd.texture_get_format(col).format != RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT:
			if not _warned: push_warning("SunGlare: colour buffer is not RGBA16F, skipped"); _warned = true
			return
		# pass 1: the sun's visibility (depth taps), eased in the storage buffer
		var oset := UniformSetCacheRD.get_cache(_occ_shader, 0, [
			_uniform(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 0, [_sampler, depth]),
			_uniform(RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER, 1, [_vis])])
		var opc := PackedFloat32Array([sun_px.x, sun_px.y, sz.x, sz.y, occ_radius * size * sz.y, rate, 0.0, 0.0])
		var cl := _rd.compute_list_begin()
		_rd.compute_list_bind_compute_pipeline(cl, _occ_pipeline)
		_rd.compute_list_bind_uniform_set(cl, oset, 0)
		_rd.compute_list_set_push_constant(cl, opc.to_byte_array(), opc.size() * 4)
		_rd.compute_list_dispatch(cl, 1, 1, 1)
		_rd.compute_list_end()
		# pass 2: the glare and the ghosts into the picture
		var gset := UniformSetCacheRD.get_cache(_glare_shader, 0, [
			_uniform(RenderingDevice.UNIFORM_TYPE_IMAGE, 0, [col]),
			_uniform(RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER, 1, [_vis]),
			_uniform(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 2, [_sampler, depth])])
		var c := centre * Vector2(sz)
		var pc := PackedFloat32Array([sun_px.x, sun_px.y, sz.x, sz.y, c.x, c.y, strength, ghosts,
				color.r, color.g, color.b, size])
		cl = _rd.compute_list_begin()
		_rd.compute_list_bind_compute_pipeline(cl, _glare_pipeline)
		_rd.compute_list_bind_uniform_set(cl, gset, 0)
		_rd.compute_list_set_push_constant(cl, pc.to_byte_array(), pc.size() * 4)
		_rd.compute_list_dispatch(cl, gx, gy, 1)
		_rd.compute_list_end()
