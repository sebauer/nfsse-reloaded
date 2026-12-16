## Road reflections (Reloaded only): screen-space reflections on the road surface alone (the strips TrackSurfaces
## road_strips finds; their track material writes the roughness tag ROAD_TAG into Godot's normal-roughness buffer,
## TrackMaterial ROAD_*). A CompositorEffect on the main camera (plain RenderingDevice, two compute passes), after the
## transparent pass (HDR, before the motion / speed blur, vignette, glow and tonemapper). TrackMaterial owns the
## strength and roughness (panel "Road gloss"), PostFx puts it first in the camera's compositor. Every knob:
## docs/LIGHTING.md 1.11.8.
##
## Why not Godot's own SSR (Environment.ssr_enabled): it works on every surface whose roughness is below 0.6, so it
## also replaced the car paint's clear coat and the glass (they ride on Godot's specular path, part B of 2026-12-16)
## by its own 4 % Fresnel reflection (CL1 field start: the rear panel darker, up to 123 / 255), and its strength
## cannot be set (fixed F0 0.04, only the roughness fades it). This one touches the road only, its strength is a
## knob, the lamps in it go through a soft knee and it costs one trace at half resolution.
##
## Pass 1 (trace, half resolution): per road pixel the view-space position (depth) and normal (normal-roughness
## buffer), the reflected ray marched in screen space (perspective-correct depth, `steps` steps jittered per pixel,
## 4 bisection steps on a hit) up to `reach` m; a hit is where the ray passes behind the depth buffer by less than
## THICK_M + THICK_K × distance (thin enough not to smear across occluders). The hit colour (the picture so far, HDR)
## goes through a soft knee (`white`: lamps and neon stay faint, no glaring blobs), × the Fresnel of a rough
## dielectric (Karis' analytic environment BRDF, F0 0.04, the road's `roughness`) × `strength`, × fades: the hit near
## the picture's edge (EDGE_FADE), the end of the reach, rays turned towards the camera. Misses (the sky, off screen)
## reflect nothing. Alpha = 1 on road pixels (the blur's mask).
## Pass 2 (composite, full resolution, in place): on road pixels the reflection, blurred along the picture's vertical
## (a rough road smears reflections into vertical streaks) over road samples only, is added to the picture.
class_name RoadReflections
extends CompositorEffect

## The roughness the road material writes into the normal-roughness buffer (TrackMaterial: ROUGHNESS of the road
## strips). Godot stores roughness × 127 / 255 in 8 bits (screen_space_reflection.glsl), so 0.99 lands on 126, every
## other surface of the game on 127 (roughness 1: track, props, particles, marks) or below 122 (the cars: at most 0.95).
const ROAD_TAG := 0.99
const ROAD_TAG_8 := 126.0
const THICK_M := 0.25          # m: a hit's depth tolerance at the camera ...
const THICK_K := 0.02          # ... plus this share of the ray's distance (far surfaces are coarse in depth)
const EDGE_FADE := 0.08        # share of the picture width / height over which hits fade out towards its edge
const MIN_TRAVEL_M := 0.3      # hits nearer to the start are the road itself (self-intersection), ignored

var strength := 0.0            # × the reflection (TrackMaterial: "Road gloss"; 0 = off, no cost)
var roughness := 0.55          # the road's roughness for the Fresnel and the blur (TrackMaterial.road_roughness)
var steps := 24                # march steps per ray ("Road reflection steps")
var reach := 100.0             # m, the longest ray ("Road reflection reach")
var white := 1.0               # soft knee of the reflected colour: at most about this (linear HDR)
var debug_view := false       # --ssrview: on the road the reflection alone × 4 (dark magenta: road, nothing reflected)
var blur := 6.0                # vertical blur radius, in half-resolution texels, at roughness 0.5 (× roughness / 0.5)

const TRACE_SHADER := """
#version 450
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
layout(set = 0, binding = 0) uniform sampler2D color_tex;
layout(set = 0, binding = 1) uniform sampler2D depth_tex;
layout(set = 0, binding = 2) uniform sampler2D nr_tex;
layout(rgba16f, set = 0, binding = 3) uniform restrict writeonly image2D refl_img;
layout(push_constant, std430) uniform Params {
	vec4 proj0;    // a b c d: x' = a x + c z, y' = b y + d z (the renderer's projection, Y flipped)
	vec4 proj1;    // e f (z' = e z + f, w' = -z), full width, height
	vec4 p0;       // strength, reach, steps, thick_m
	vec4 p1;       // thick_k, edge fade, white, roughness
	vec4 p2;       // frame jitter, tag (8 bit), min travel, near
} p;

float scene_z(vec2 uv) {      // view-space z (negative) of the depth buffer; the sky (depth 0) far away
	float d = textureLod(depth_tex, uv, 0.0).r;
	return d <= 0.0 ? -1e9 : -p.proj1.y / (d + p.proj1.x);
}
vec2 project(vec3 v) {
	return vec2((p.proj0.x * v.x + p.proj0.z * v.z) / -v.z, (p.proj0.y * v.y + p.proj0.w * v.z) / -v.z) * 0.5 + 0.5;
}
bool is_road(vec4 nr) {
	float w = nr.a > 0.5 ? 1.0 - nr.a : nr.a;    // dynamic objects store 1 - value
	return abs(w * 255.0 - p.p2.y) < 0.5;
}
vec3 env_brdf(float f0, float r, float nv) {     // Karis, analytic environment BRDF (mobile)
	vec4 rr = r * vec4(-1.0, -0.0275, -0.572, 0.022) + vec4(1.0, 0.0425, 1.04, -0.04);
	float a004 = min(rr.x * rr.x, exp2(-9.28 * nv)) * rr.x + rr.y;
	vec2 ab = vec2(-1.04, 1.04) * a004 + rr.zw;
	return vec3(f0 * ab.x + ab.y);
}

void main() {
	ivec2 px = ivec2(gl_GlobalInvocationID.xy);
	ivec2 osz = imageSize(refl_img);
	if (px.x >= osz.x || px.y >= osz.y) return;
	vec2 uv = (vec2(px) + 0.5) / vec2(osz);
	vec4 nr = textureLod(nr_tex, uv, 0.0);
	if (!is_road(nr)) { imageStore(refl_img, px, vec4(0.0)); return; }
	float d = textureLod(depth_tex, uv, 0.0).r;
	if (d <= 0.0) { imageStore(refl_img, px, vec4(0.0)); return; }
	float z = -p.proj1.y / (d + p.proj1.x);
	vec2 ndc = uv * 2.0 - 1.0;
	vec3 P = vec3(-z * (ndc.x + p.proj0.z) / p.proj0.x, -z * (ndc.y + p.proj0.w) / p.proj0.y, z);
	vec3 N = normalize(nr.xyz * 2.0 - 1.0);
	vec3 V = normalize(P);
	if (dot(N, V) > 0.0) N = -N;
	vec3 R = reflect(V, N);
	float len = p.p0.y;
	if (R.z > 0.0) len = min(len, (-p.p2.w * 1.5 - P.z) / R.z);   // keep the end in front of the near plane
	if (len <= MIN_LEN) { imageStore(refl_img, px, vec4(0.0, 0.0, 0.0, 1.0)); return; }
	vec3 Q = P + R * len;
	vec2 s0 = project(P), s1 = project(Q);
	float k0 = 1.0 / P.z, k1 = 1.0 / Q.z;
	int n = int(p.p0.z);
	float j = fract(52.9829189 * fract(dot(vec2(px) + p.p2.x, vec2(0.06711056, 0.00583715))));
	float t_prev = 0.0, t_hit = -1.0, zr_prev = P.z;
	for (int i = 0; i < n; i++) {
		float t = (float(i) + j) / float(n);
		t *= t;                                   // denser near the start: near reflections are the large ones
		vec2 su = mix(s0, s1, t);
		if (any(lessThan(su, vec2(0.0))) || any(greaterThan(su, vec2(1.0)))) break;
		float zr = 1.0 / mix(k0, k1, t);
		float zs = scene_z(su);
		float behind = zs - zr;                   // > 0: the ray is behind the surface there
		// a hit: the ray went behind the surface within this step (the step's own depth span counts, so coarse far
		// steps do not jump over a ceiling or a car) or by less than the thickness
		if (behind > 0.0 && t * len > p.p2.z && behind < p.p0.w + p.p1.x * -zr + abs(zr - zr_prev)) { t_hit = t; break; }
		t_prev = t; zr_prev = zr;
	}
	if (t_hit < 0.0) { imageStore(refl_img, px, vec4(0.0, 0.0, 0.0, 1.0)); return; }
	float a = t_prev, b = t_hit;                  // bisection between the last step in front and the hit
	for (int i = 0; i < 4; i++) {
		float m = 0.5 * (a + b);
		vec2 su = mix(s0, s1, m);
		if (scene_z(su) - 1.0 / mix(k0, k1, m) > 0.0) b = m; else a = m;
	}
	vec2 hu = mix(s0, s1, b);
	vec3 c = textureLod(color_tex, hu, 0.0).rgb;
	float l = max(max(c.r, c.g), c.b);
	if (l > 1e-5) c *= p.p1.z * (1.0 - exp(-l / p.p1.z)) / l;   // soft knee: lamps stay faint
	vec2 e = min(hu, 1.0 - hu) / p.p1.y;
	float fade = smoothstep(0.0, 1.0, min(e.x, e.y));
	fade *= 1.0 - smoothstep(0.6, 1.0, b);                       // towards the end of the reach
	fade *= 1.0 - smoothstep(0.0, 0.6, R.z);                     // rays turned towards the camera
	float nv = clamp(dot(N, -V), 0.0, 1.0);
	vec3 f = env_brdf(0.04, p.p1.w, nv) * p.p0.x;
	imageStore(refl_img, px, vec4(c * f * fade, 1.0));
}
"""

const COMPOSITE_SHADER := """
#version 450
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
layout(set = 0, binding = 0) uniform sampler2D refl_tex;
layout(set = 0, binding = 1) uniform sampler2D nr_tex;
layout(rgba16f, set = 0, binding = 2) uniform restrict image2D color_img;
layout(push_constant, std430) uniform Params {
	vec4 p0;       // full width, height, blur radius (half-res texels), tag (8 bit)
	vec4 p1;       // debug view (1: the reflection alone × 4, magenta where the road has none), 0, 0, 0
} p;
void main() {
	ivec2 px = ivec2(gl_GlobalInvocationID.xy);
	if (px.x >= int(p.p0.x) || px.y >= int(p.p0.y)) return;
	vec2 uv = (vec2(px) + 0.5) / p.p0.xy;
	vec4 nr = textureLod(nr_tex, uv, 0.0);
	float w = nr.a > 0.5 ? 1.0 - nr.a : nr.a;
	if (abs(w * 255.0 - p.p0.w) >= 0.5) return;
	if (p.p1.x > 0.5) imageStore(color_img, px, vec4(0.15, 0.0, 0.15, 1.0));
	vec2 ts = 2.0 / p.p0.xy;                      // one half-resolution texel
	vec3 acc = vec3(0.0); float ws = 0.0;
	for (int y = -3; y <= 3; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 o = vec2(float(x) * 0.75, float(y) * p.p0.z / 3.0) * ts;
			vec4 r = textureLod(refl_tex, uv + o, 0.0);
			float g = exp(-0.5 * (float(y * y) / 4.0 + float(x * x))) * r.a;
			acc += r.rgb * g; ws += g;
		}
	}
	if (ws <= 1e-4) return;
	vec4 c = imageLoad(color_img, px);
	if (p.p1.x > 0.5) { imageStore(color_img, px, vec4(acc / ws * 4.0, 1.0)); return; }
	imageStore(color_img, px, vec4(c.rgb + acc / ws, c.a));
}
"""

const MIN_LEN := 0.5

var _rd: RenderingDevice
var _trace := RID()
var _trace_pipe := RID()
var _comp := RID()
var _comp_pipe := RID()
var _lin := RID()
var _near := RID()
var _frame := 0
var _warned := false

func _init() -> void:
	effect_callback_type = EFFECT_CALLBACK_TYPE_POST_TRANSPARENT
	access_resolved_color = true; access_resolved_depth = true   # MSAA: the resolved buffers
	needs_normal_roughness = true
	enabled = false
	_rd = RenderingServer.get_rendering_device()
	if _rd == null: return
	RenderingServer.call_on_render_thread(_init_rd)

func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _rd != null:
		for rid: RID in [_trace_pipe, _trace, _comp_pipe, _comp, _lin, _near]:
			if rid.is_valid(): _rd.free_rid(rid)

func _compile(src: String) -> RID:
	var s := RDShaderSource.new(); s.language = RenderingDevice.SHADER_LANGUAGE_GLSL
	s.source_compute = src.replace("MIN_LEN", "%.3f" % MIN_LEN)
	var spirv := _rd.shader_compile_spirv_from_source(s)
	if spirv.compile_error_compute != "":
		push_error("RoadReflections: " + spirv.compile_error_compute); return RID()
	return _rd.shader_create_from_spirv(spirv)

func _init_rd() -> void:
	_trace = _compile(TRACE_SHADER)
	_comp = _compile(COMPOSITE_SHADER)
	if not _trace.is_valid() or not _comp.is_valid(): return
	_trace_pipe = _rd.compute_pipeline_create(_trace)
	_comp_pipe = _rd.compute_pipeline_create(_comp)
	var ss := RDSamplerState.new()
	ss.min_filter = RenderingDevice.SAMPLER_FILTER_LINEAR; ss.mag_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	ss.repeat_u = RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE; ss.repeat_v = RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE
	_lin = _rd.sampler_create(ss)
	var sn := RDSamplerState.new()
	sn.repeat_u = RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE; sn.repeat_v = RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE
	_near = _rd.sampler_create(sn)

static func _uniform(type: RenderingDevice.UniformType, binding: int, ids: Array[RID]) -> RDUniform:
	var u := RDUniform.new(); u.uniform_type = type; u.binding = binding
	for id in ids: u.add_id(id)
	return u

func _render_callback(type: int, render_data: RenderData) -> void:
	if type != EFFECT_CALLBACK_TYPE_POST_TRANSPARENT or strength <= 0.0 or steps <= 0 or not _trace_pipe.is_valid(): return
	var rsb := render_data.get_render_scene_buffers() as RenderSceneBuffersRD
	if rsb == null: return
	var size := rsb.get_internal_size()
	if size.x == 0 or size.y == 0: return
	if not rsb.has_texture("forward_clustered", "normal_roughness"):
		if not _warned: push_warning("RoadReflections: no normal-roughness buffer, skipped"); _warned = true
		return
	var proj := render_data.get_render_scene_data().get_cam_projection()
	@warning_ignore("integer_division")
	var hs := Vector2i(maxi((size.x + 1) / 2, 1), maxi((size.y + 1) / 2, 1))
	_frame = (_frame + 1) % 64
	for view in rsb.get_view_count():
		var color := rsb.get_color_layer(view)
		var depth := rsb.get_depth_layer(view)
		var nr := rsb.get_texture_slice("forward_clustered", "normal_roughness", view, 0, 1, 1)
		if _rd.texture_get_format(color).format != RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT:
			if not _warned: push_warning("RoadReflections: colour buffer is not RGBA16F, skipped"); _warned = true
			return
		if not rsb.has_texture("road_refl", "refl"):
			rsb.create_texture("road_refl", "refl", RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT,
					RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_STORAGE_BIT,
					RenderingDevice.TEXTURE_SAMPLES_1, hs, 1, 1, true, false)
		var refl := rsb.get_texture_slice("road_refl", "refl", 0, 0, 1, 1)
		# pass 1: the trace at half resolution
		var tset := UniformSetCacheRD.get_cache(_trace, 0, [
			_uniform(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 0, [_lin, color]),
			_uniform(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 1, [_near, depth]),
			_uniform(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 2, [_near, nr]),
			_uniform(RenderingDevice.UNIFORM_TYPE_IMAGE, 3, [refl])])
		var near := proj.w.z / (1.0 + proj.z.z) if absf(1.0 + proj.z.z) > 1e-6 else 0.05   # depth 1 = the near plane
		var pc := PackedFloat32Array([proj.x.x, proj.y.y, proj.z.x, proj.z.y,
				proj.z.z, proj.w.z, size.x, size.y,
				strength, reach, float(steps), THICK_M,
				THICK_K, EDGE_FADE, white, roughness,
				float(_frame) * 7.0, ROAD_TAG_8, MIN_TRAVEL_M, absf(near)])
		var cl := _rd.compute_list_begin()
		_rd.compute_list_bind_compute_pipeline(cl, _trace_pipe)
		_rd.compute_list_bind_uniform_set(cl, tset, 0)
		_rd.compute_list_set_push_constant(cl, pc.to_byte_array(), pc.size() * 4)
		@warning_ignore("integer_division")
		_rd.compute_list_dispatch(cl, (hs.x - 1) / 8 + 1, (hs.y - 1) / 8 + 1, 1)
		_rd.compute_list_end()
		# pass 2: blurred into the picture on the road pixels
		var cset := UniformSetCacheRD.get_cache(_comp, 0, [
			_uniform(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 0, [_lin, refl]),
			_uniform(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 1, [_near, nr]),
			_uniform(RenderingDevice.UNIFORM_TYPE_IMAGE, 2, [color])])
		var cp := PackedFloat32Array([size.x, size.y, blur * roughness / 0.5, ROAD_TAG_8, 1.0 if debug_view else 0.0, 0.0, 0.0, 0.0])
		cl = _rd.compute_list_begin()
		_rd.compute_list_bind_compute_pipeline(cl, _comp_pipe)
		_rd.compute_list_bind_uniform_set(cl, cset, 0)
		_rd.compute_list_set_push_constant(cl, cp.to_byte_array(), cp.size() * 4)
		@warning_ignore("integer_division")
		_rd.compute_list_dispatch(cl, (size.x - 1) / 8 + 1, (size.y - 1) / 8 + 1, 1)
		_rd.compute_list_end()
