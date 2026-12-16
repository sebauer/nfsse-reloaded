#[versions]

prep = "#define PASS_PREP";
tile = "#define PASS_TILE";
neighbour = "#define PASS_NEIGHBOUR";
gather = "#define PASS_GATHER";

#[compute]

#version 450

#VERSION_DEFINES

// Per-pixel motion blur of the 3D picture (motion_blur.gd, a CompositorEffect after the transparent pass, before the
// glow and the tonemapper). The reconstruction filter of McGuire, Hennessy, Bukowski, Osman: "A Reconstruction Filter
// for Plausible Motion Blur" (I3D 2012): every pixel's blur vector from Godot's motion vectors, the largest one per
// tile and its 3x3 tile neighbourhood, then a depth-aware gather along the neighbourhood's vector (scatter as gather:
// a fast pixel smears over a slow one only where it is in front, a slow one in front stays sharp). Own code.
// Four passes (the versions above), all in pixels of the internal 3D size:
//   prep      per pixel: the blur vector (exposure, camera rotation share, dead zone, cap) and the linear depth into
//             `vel`; a copy of the colour into `src` (the gather reads it while it writes the colour)
//   tile      per tile of `tile` px: the longest blur vector
//   neighbour per tile: the longest of the 3x3 tiles around it
//   gather    per pixel whose neighbourhood moves: the filtered colour into the colour buffer

layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;

// std140, filled by motion_blur.gd _render_callback. Matrices as Godot's RenderSceneData gives them: NDC y up (the
// picture's rows run down: the y flips), z = the reversed depth buffer's value (1 near, 0 far: the sky is cleared to 0).
layout(set = 0, binding = 0, std140) uniform Params {
	mat4 inv_proj;      // this frame's projection, inverted: NDC -> view space
	mat4 reproj;        // view space -> last frame's clip space (the whole camera move: position and turn)
	mat4 reproj_rot;    // view space -> last frame's clip space with the camera's turn only (its position kept)
	vec4 a;             // x: exposure scale (shutter time / frame time), y: cap (px, the whole blur length),
	                    // z: dead zone (px), w: share of the camera's rotation blur kept
	vec4 b;             // x: soft depth (m), y: soft depth per m of distance, z: debug (--mbdebug, 0 off), w: unused
	ivec4 c;            // x, y: size (px), z: tile size (px), w: frame number (the sample jitter)
} p;

#ifdef PASS_PREP
layout(set = 0, binding = 1) uniform sampler2D velocity_tex;   // Godot's motion vectors: last - this position, in UV
layout(set = 0, binding = 2) uniform sampler2D depth_tex;
layout(set = 0, binding = 3, rgba16f) uniform restrict image2D color_img;
layout(set = 0, binding = 4, rgba16f) uniform restrict writeonly image2D src_img;
layout(set = 0, binding = 5, rgba16f) uniform restrict writeonly image2D vel_img;

// The screen move (px) of view-space point `v` from last frame to this one under `m` (a reprojection above):
// pointing to where it was, like Godot's motion vectors.
vec2 moved(mat4 m, vec4 v, vec2 ndc, vec2 size) {
	vec4 c = m * v;
	if (c.w < 1e-4) return vec2(0.0);   // behind last frame's camera (only in a cut, which the CPU skips)
	return (c.xy / c.w - ndc) * vec2(0.5, -0.5) * size;
}

void main() {
	ivec2 px = ivec2(gl_GlobalInvocationID.xy);
	vec2 size = vec2(p.c.xy);
	if (any(greaterThanEqual(px, p.c.xy))) return;
	vec4 col = imageLoad(color_img, px);
	imageStore(src_img, px, col);
	vec2 uv = (vec2(px) + 0.5) / size;
	vec2 ndc = vec2(uv.x * 2.0 - 1.0, 1.0 - uv.y * 2.0);
	float d = texelFetch(depth_tex, px, 0).r;
	bool sky = d <= 0.0;
	vec4 vp = p.inv_proj * vec4(ndc, d, 1.0);
	vec3 view = vp.xyz / vp.w;
	float dist = sky ? 1e4 : -view.z;
	// the camera's turn alone (a direction: no depth needed) and the whole camera move of a static point
	vec2 v_rot = moved(p.reproj_rot, vec4(view, 0.0), ndc, size);
	vec2 v_cam = sky ? v_rot : moved(p.reproj, vec4(view, 1.0), ndc, size);
	// the sky writes no motion vectors: it is infinitely far, only the camera's turn moves it
	vec2 v_buf = sky ? v_rot : texelFetch(velocity_tex, px, 0).xy * size;
	// Take most of the camera's turn out (steering, the chase camera's easing, the cockpit shake), but only from the
	// static world: a pixel that moves unlike the static world under this camera move rides with the camera (the
	// own car in the chase view) or drives (other cars); its motion stays as measured.
	float moving = length(v_buf - v_cam) / max(length(v_cam), 2.0);
	float w_static = 1.0 - smoothstep(0.15, 0.35, moving);
	vec2 v = (v_buf - (1.0 - p.a.w) * w_static * v_rot) * p.a.x;
	// dead zone (slow = sharp, and no step where the blur starts) and the cap
	float len = length(v);
	float l2 = min(max(len - p.a.z, 0.0), p.a.y);
	v = len > 1e-4 ? v * (l2 / len) : vec2(0.0);
	// debug 1 (--mbdebug=1): Godot's motion and the static world's under this camera move, read back and printed
	// by motion_blur.gd (they agree on the static world when the matrices are right); 2: the blur length / cap as grey
	imageStore(vel_img, px, p.b.z == 1.0 ? vec4(v_buf, v_cam) : vec4(v * 0.5, dist, 0.0));   // the half vector: the blur reaches +- this
	if (p.b.z == 2.0) imageStore(color_img, px, vec4(vec3(l2 / max(p.a.y, 1.0)), 1.0));
}
#endif

#ifdef PASS_TILE
layout(set = 0, binding = 1, rgba16f) uniform restrict readonly image2D vel_img;
layout(set = 0, binding = 2, rgba16f) uniform restrict writeonly image2D tile_img;

void main() {
	ivec2 t = ivec2(gl_GlobalInvocationID.xy);
	int k = p.c.z;
	ivec2 tiles = (p.c.xy + k - 1) / k;
	if (any(greaterThanEqual(t, tiles))) return;
	vec2 best = vec2(0.0);
	float bl = 0.0;
	ivec2 o = t * k;
	ivec2 e = min(o + k, p.c.xy);
	for (int y = o.y; y < e.y; y++) {
		for (int x = o.x; x < e.x; x++) {
			vec2 v = imageLoad(vel_img, ivec2(x, y)).xy;
			float l = dot(v, v);
			if (l > bl) { bl = l; best = v; }
		}
	}
	imageStore(tile_img, t, vec4(best, 0.0, 0.0));
}
#endif

#ifdef PASS_NEIGHBOUR
layout(set = 0, binding = 1, rgba16f) uniform restrict readonly image2D tile_img;
layout(set = 0, binding = 2, rgba16f) uniform restrict writeonly image2D near_img;

void main() {
	ivec2 t = ivec2(gl_GlobalInvocationID.xy);
	int k = p.c.z;
	ivec2 tiles = (p.c.xy + k - 1) / k;
	if (any(greaterThanEqual(t, tiles))) return;
	vec2 best = vec2(0.0);
	float bl = 0.0;
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			ivec2 q = t + ivec2(x, y);
			if (any(lessThan(q, ivec2(0))) || any(greaterThanEqual(q, tiles))) continue;
			vec2 v = imageLoad(tile_img, q).xy;
			float l = dot(v, v);
			if (l > bl) { bl = l; best = v; }
		}
	}
	imageStore(near_img, t, vec4(best, 0.0, 0.0));
}
#endif

#ifdef PASS_GATHER
layout(set = 0, binding = 1, rgba16f) uniform restrict readonly image2D vel_img;
layout(set = 0, binding = 2, rgba16f) uniform restrict readonly image2D near_img;
layout(set = 0, binding = 3, rgba16f) uniform restrict readonly image2D src_img;
layout(set = 0, binding = 4, rgba16f) uniform restrict writeonly image2D color_img;

const int SAMPLES = 12;

// 1 where a (m away) is in front of b or level with it, fading to 0 within the soft depth behind it
float closer(float a, float b) {
	return clamp(1.0 - (a - b) / (p.b.x + p.b.y * min(a, b)), 0.0, 1.0);
}
float cone(float dist, float r) { return clamp(1.0 - dist / r, 0.0, 1.0); }
float cylinder(float dist, float r) { return 1.0 - smoothstep(0.95 * r, 1.05 * r, dist); }

void main() {
	ivec2 px = ivec2(gl_GlobalInvocationID.xy);
	if (any(greaterThanEqual(px, p.c.xy))) return;
	vec2 vn = imageLoad(near_img, px / p.c.z).xy;
	if (dot(vn, vn) < 0.25) return;   // nothing around moves by half a pixel: the colour stays as it is
	vec4 cx = imageLoad(src_img, px);
	vec4 vx = imageLoad(vel_img, px);
	float rx = max(length(vx.xy), 0.5);
	float w = 1.0 / rx;
	vec3 sum = cx.rgb * w;
	// interleaved gradient noise (Jimenez 2014) per pixel and frame: the samples' offset along the vector, so the
	// steps between them turn into fine noise instead of copies of the picture
	vec2 f = vec2(px) + 5.588238 * float(p.c.w & 63);
	float j = fract(52.9829189 * fract(dot(f, vec2(0.06711056, 0.00583715)))) - 0.5;
	ivec2 hi = p.c.xy - 1;
	for (int i = 0; i < SAMPLES; i++) {
		float t = mix(-1.0, 1.0, (float(i) + j + 1.0) / float(SAMPLES + 1));
		vec2 off = vn * t;
		ivec2 q = clamp(ivec2(floor(vec2(px) + 0.5 + off)), ivec2(0), hi);
		float dist = length(off);
		vec4 vy = imageLoad(vel_img, q);
		float ry = max(length(vy.xy), 0.5);
		float fy = closer(vy.z, vx.z);   // the sample in front of this pixel: it smears over it if it moves
		float by = closer(vx.z, vy.z);   // the sample behind: seen through this pixel's own blur
		float a = fy * cone(dist, ry) + by * cone(dist, rx) + cylinder(dist, ry) * cylinder(dist, rx) * 2.0;
		sum += imageLoad(src_img, q).rgb * a;
		w += a;
	}
	imageStore(color_img, px, vec4(sum / w, cx.a));
}
#endif
