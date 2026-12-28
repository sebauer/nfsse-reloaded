## Road reflections (Reloaded only): screen-space reflections on the road surface alone (the strips TrackSurfaces
## road_strips finds; their track material writes a roughness tag, ROAD_TAG_8, into Godot's normal-roughness buffer,
## TrackMaterial ROAD_*). A CompositorEffect on the main camera (plain RenderingDevice, three compute passes), after the
## transparent pass (HDR, before the sun glare, vignette, glow and tonemapper). TrackMaterial owns the
## strength (panel "Road gloss"), PostFx puts it first in the camera's compositor. Every knob:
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
## 6 bisection steps on a hit) up to `reach` m; a hit is where the ray passes behind the depth buffer by less than
## THICK_M + THICK_K × distance (thin enough not to smear across occluders). The hit colour (the picture so far, HDR)
## goes through a soft knee (WHITE: on a rough road lamps and neon stay faint). A ray without a hit reflects what its
## vanishing point in the picture shows (`sky`): the sky (bake_sky, blurred for the roughness) or what keeps it out; a hit
## near the picture's edge (EDGE_FADE) or the end of the reach fades into that. Alpha > 0 on road pixels = how far
## behind the road the reflected thing is (0 ... 1), for the blur.
## Pass 2 (blur, half resolution) and 3 (composite, full resolution, in place): the reflection smeared along the
## picture's vertical (a rough road smears reflections into vertical streaks) over road samples only, × the Fresnel of a
## rough dielectric (Karis' analytic environment BRDF, F0 0.04, the pixel's own roughness out of the tag) × `strength`.
class_name RoadReflections
extends CompositorEffect

## The road's tag in the normal-roughness buffer. Godot stores roughness × 127 / 255 in 8 bits; the road strips
## (TrackMaterial road_code) write one of the values 126 ... 122 (roughness 0.992 ... 0.961), which nothing else on the
## track uses: every other surface has 127 (roughness 1: track, props, particles, marks) or at most 121 (0.95: the cars,
## Reimagined's ground, held there). The five values are the road's own roughness at that pixel: TAG_ROUGH.x at 126, .y at
## 122, dithered in between by the material, averaged over the neighbours here. A surface that is not level
## (LEVEL_MIN) is no road whatever it wrote (a prop's roughness texture).
const ROAD_TAG_8 := 126.0
const TAG_STEPS := 4.0
const TAG_ROUGH := Vector2(0.55, 0.10)
const LEVEL_MIN := 0.7         # cos of the steepest road (TR4's hills: 0.82)
const THICK_M := 0.25          # m: a hit's depth tolerance at the camera ...
const THICK_K := 0.02          # ... plus this share of the ray's distance (far surfaces are coarse in depth)
const EDGE_FADE := 0.08        # share of the picture width / height over which hits fade out towards its edge
const MIN_TRAVEL_M := 0.3      # hits nearer to the start are the road itself (self-intersection), ignored
const WHITE := Vector2(1.0, 12.0)  # soft knee of a reflected colour (at most about this, linear HDR): dry road, damp road
const LAMP_GAIN := 4.0         # on a damp road what is brighter than white (the painted lamps) counts more: 1 + this × (brightness - 1)
const DAMP := Vector2(0.33, 0.22)  # roughness: dry ... damp (strength -> strength_damp, WHITE, LAMP_GAIN)
const BLUR := Vector2(0.004, 0.30) # vertical blur radius, share of the picture's height: x + y × roughness² (× how far the reflected thing is behind the road)
const SUN_GAIN := 1.0          # the sun's path on a damp road (sun_path): x its highlight ...
const SUN_WHITE := 2.0         # ... its soft knee (the reflected radiance, before the Fresnel term) ...
const SUN_GRAZE := 0.05        # ... and the least cosine of the sun on the road: a 2 degree sun only grazes it, there each node's slope would switch the path on and off
const SKY_SIZE := Vector2i(128, 32)    # the baked sky: headings × elevations 0 ... 90°
const SKY_WAIT := 6            # frames from a new sky to its read-back (its radiance map must have been drawn), and between the tries
const SKY_TRIES := 10
const SKY_CALM := 0.85         # how far a sky colour bluer than the ambient goes to the ambient's hue (as SDFGI's sky tint)

var strength := 0.0            # × the reflection on dry road (TrackMaterial: "Road gloss"; 0 = off, no cost) ...
var strength_damp := 0.0       # ... and on damp road
var sky := 0.0                 # × what a ray without a hit reflects: the sky, or what stands before it ("Road sky reflection")
var steps := 24                # march steps per ray ("Road reflection steps")
var reach := 100.0             # m, the longest ray ("Road reflection reach")
var haze := 0.0                # per m: the depth fog over the road weakens the reflection too (update)
var sun_dir := Vector3.UP      # towards the sun as drawn (world) and its light (linear colour x energy, held at 2): update
var sun_col := Vector3.ZERO
var debug_view := 0            # --ssrview: 1 = on the road the reflection alone × 4 (dark magenta: nothing reflected), 2 (--ssrview=rough) = its roughness

const PARAMS := """
layout(set = 0, binding = 0, std140) uniform Params {
	vec4 proj0;    // a b c d: x' = a x + c z, y' = b y + d z (the renderer's projection, Y flipped)
	vec4 proj1;    // e f (z' = e z + f, w' = -z), full width, height
	vec4 p0;       // strength, reach, steps, thick_m
	vec4 p1;       // thick_k, edge fade, sky, haze
	vec4 p2;       // frame jitter, min travel, near, debug view
	vec4 white;    // WHITE, BLUR
	vec4 tag;      // ROAD_TAG_8, TAG_STEPS, TAG_ROUGH
	vec4 damp;     // DAMP, LAMP_GAIN, strength_damp
	vec4 sun;      // view space, towards the sun; SUN_GAIN
	vec4 sun_col;  // SUN_WHITE
	mat4 to_world; // view -> world directions
} p;

bool is_road(vec4 nr, out float rough) {
	float w = (nr.a > 0.5 ? 1.0 - nr.a : nr.a) * 255.0;    // dynamic objects store 1 - value
	float l = p.tag.x - floor(w + 0.5);
	rough = mix(p.tag.z, p.tag.w, clamp(l / p.tag.y, 0.0, 1.0));
	return l > -0.5 && l < p.tag.y + 0.5 && abs(dot((p.to_world * vec4(normalize(nr.xyz * 2.0 - 1.0), 0.0)).xyz, vec3(0.0, 1.0, 0.0))) > LEVEL_MIN;
}
// the dithered tag averaged over the n road pixels around px (its own roughness: r0)
float mean_rough(sampler2D nr_tex, ivec2 px, float r0, out float n) {
	n = 1.0;
	for (int i = 0; i < 8; i++) {
		int k = i + (i >= 4 ? 1 : 0);
		float r;
		if (is_road(texelFetch(nr_tex, clamp(px + ivec2(k % 3 - 1, k / 3 - 1), ivec2(0), ivec2(p.proj1.zw) - 1), 0), r)) { r0 += r; n += 1.0; }
	}
	return r0 / n;
}
float damp_at(float rough) { return 1.0 - smoothstep(p.damp.y, p.damp.x, rough); }
// blur radius in half-resolution texels; s = the share of the way eye -> road -> reflected thing behind the road
float blur_radius(float rough, float s) {
	return 0.5 * p.proj1.w * (p.white.z + p.white.w * rough * rough) * s;
}
"""

const TRACE_SHADER := """
#version 450
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
PARAMS
layout(set = 0, binding = 1) uniform sampler2D color_tex;
layout(set = 0, binding = 2) uniform sampler2D depth_tex;
layout(set = 0, binding = 3) uniform sampler2D nr_tex;
layout(set = 0, binding = 4) uniform sampler2D sky_tex;
layout(rgba16f, set = 0, binding = 5) uniform restrict writeonly image2D refl_img;

const float PI = 3.14159265;

float scene_z(vec2 uv) {      // view-space z (negative) of the depth buffer; the sky (depth 0) far away
	float d = textureLod(depth_tex, uv, 0.0).r;
	return d <= 0.0 ? -1e9 : -p.proj1.y / (d + p.proj1.x);
}
vec2 project(vec3 v) {
	return vec2((p.proj0.x * v.x + p.proj0.z * v.z) / -v.z, (p.proj0.y * v.y + p.proj0.w * v.z) / -v.z) * 0.5 + 0.5;
}
vec3 knee(vec3 c, float damp) {                  // lamps stay faint on a dry road
	float white = mix(p.white.x, p.white.y, damp);
	c *= 1.0 + p.damp.z * damp * max(max(max(c.r, c.g), c.b) - 1.0, 0.0);
	float l = max(max(c.r, c.g), c.b);
	return l > 1e-5 ? c * (white * (1.0 - exp(-l / white)) / l) : c;
}
// the baked sky in world direction d, blurred for the roughness: the wide lobe of a rough road reaches further up
vec3 sky_colour(vec3 d, float rough) {
	float a = rough * rough;
	float el = asin(clamp(d.y, 0.0, 1.0));
	float u = atan(d.x, d.z) / (2.0 * PI);
	vec3 c = vec3(0.0);
	for (int i = 0; i < 3; i++)
		c += textureLod(sky_tex, vec2(u, 1.0 - (el + a * 0.9 * float(i)) / (0.5 * PI)), 1.0 + 6.0 * a).rgb * (0.5 - 0.1667 * float(i));
	return c;
}

// how much of the sun the picture shows (0 ... 1), at its place there, held at the picture's edge
float sun_seen() {
	vec2 c = vec2((p.proj0.x * p.sun.x + p.proj0.z * p.sun.z) / -p.sun.z, (p.proj0.y * p.sun.y + p.proj0.w * p.sun.z) / -p.sun.z) * 0.5 + 0.5;
	float r = 0.012 * p.proj1.w / p.proj1.z;     // some degree wide: a branch or a sign does not switch the path
	c = clamp(c, vec2(0.004), vec2(0.996));
	float o = 0.0;
	for (int i = 0; i < 5; i++) {
		vec2 q = c + vec2(float(i - 2) * r, i % 2 == 0 ? 0.0 : -0.012);
		if (textureLod(depth_tex, clamp(q, vec2(0.004), vec2(0.996)), 0.0).r <= 0.0) o += 0.2;
	}
	return smoothstep(0.0, 0.8, o);
}
// the road's normal around P averaged along the view direction, 12 m each way: the road is flat between its nodes and the
// buffer's normals come in steps of 0.45 degrees, both of which showed as cross lines in a damp road's reflections
vec3 smooth_normal(vec3 P, vec3 N, vec3 V) {
	vec3 F = normalize(V - N * dot(V, N)), sum = N;
	for (int i = -4; i <= 4; i++) {
		vec3 Q = P + F * (3.0 * float(i));
		if (i == 0 || Q.z > -1.0) continue;
		vec2 q = project(Q);
		if (any(lessThan(q, vec2(0.0))) || any(greaterThan(q, vec2(1.0)))) continue;
		vec4 t = textureLod(nr_tex, q, 0.0);
		float r;
		if (is_road(t, r)) { vec3 n = normalize(t.xyz * 2.0 - 1.0); sum += dot(n, N) < 0.0 ? -n : n; }
	}
	return normalize(sum);
}
float sun_ggx(vec3 N, vec3 V, float rough) {
	vec3 H = normalize(p.sun.xyz - V);
	float a = rough * rough, a2 = a * a, nh = clamp(dot(N, H), 0.0, 1.0);
	float d = nh * nh * (a2 - 1.0) + 1.0;
	float nl = max(dot(N, p.sun.xyz), SUN_GRAZE), nv = max(dot(N, -V), 1e-3), k = 0.5 * a;
	return p.sun.w * a2 / (d * d) * 0.25 * nl / ((nl * (1.0 - k) + k) * (nv * (1.0 - k) + k));
}
// the sun's path on a damp road: the GGX highlight of light(), without its shadow
vec3 sun_path(vec3 N, vec3 V, float rough) {
	float g = sun_ggx(N, V, rough);
	if (g < 0.01) return vec3(0.0);
	vec3 c = p.sun_col.rgb * g;
	float l = max(max(c.r, c.g), c.b);
	return c * (p.sun_col.w * (1.0 - exp(-l / p.sun_col.w)) / max(l, 1e-5)) * sun_seen();
}

void main() {
	ivec2 px = ivec2(gl_GlobalInvocationID.xy);
	ivec2 osz = imageSize(refl_img);
	if (px.x >= osz.x || px.y >= osz.y) return;
	vec2 uv = (vec2(px) + 0.5) / vec2(osz);
	vec4 nr = textureLod(nr_tex, uv, 0.0);
	float rough;
	float d = textureLod(depth_tex, uv, 0.0).r;
	if (d <= 0.0 || !is_road(nr, rough)) { imageStore(refl_img, px, vec4(0.0)); return; }
	float n9;
	rough = mean_rough(nr_tex, ivec2(uv * p.proj1.zw), rough, n9);
	float z = -p.proj1.y / (d + p.proj1.x);
	vec2 ndc = uv * 2.0 - 1.0;
	vec3 P = vec3(-z * (ndc.x + p.proj0.z) / p.proj0.x, -z * (ndc.y + p.proj0.w) / p.proj0.y, z);
	vec3 N = normalize(nr.xyz * 2.0 - 1.0);
	vec3 V = normalize(P);
	if (dot(N, V) > 0.0) N = -N;
	float damp = damp_at(rough);
	if (damp > 0.0) N = normalize(mix(N, smooth_normal(P, N, V), damp));
	vec3 R = reflect(V, N);
	float toward = 1.0 - smoothstep(0.0, 0.6, R.z);              // rays turned towards the camera
	float len = p.p0.y;
	if (R.z > 0.0) len = min(len, (-p.p2.z * 1.5 - P.z) / R.z);   // keep the end in front of the near plane
	if (len <= MIN_LEN) { imageStore(refl_img, px, vec4(0.0, 0.0, 0.0, 1.0)); return; }

	// what the ray meets behind everything: its vanishing point in the picture, held at the picture's edge when it
	// lies outside. Where the picture shows the sky there, the ray sees it (sky_colour, in the ray's true direction);
	// where it shows something (far hills, a canyon's wall, a street front, a tunnel's roof running out of the picture),
	// that keeps the sky out and is what is reflected. So the sky fades out in a tunnel pixel by pixel, and nothing
	// jumps where the ray leaves the picture.
	vec2 s0 = project(P);
	vec3 miss = vec3(0.0);
	if (p.p1.z > 0.0 && R.z < -0.02) {
		vec2 si = vec2((p.proj0.x * R.x + p.proj0.z * R.z) / -R.z, (p.proj0.y * R.y + p.proj0.w * R.z) / -R.z) * 0.5 + 0.5;
		vec2 dir = si - s0, lo = vec2(0.004), hi = vec2(0.996);
		float tc = 1.0;
		if (dir.x > 0.0) tc = min(tc, (hi.x - s0.x) / dir.x); else if (dir.x < 0.0) tc = min(tc, (lo.x - s0.x) / dir.x);
		if (dir.y > 0.0) tc = min(tc, (hi.y - s0.y) / dir.y); else if (dir.y < 0.0) tc = min(tc, (lo.y - s0.y) / dir.y);
		vec2 c0 = s0 + dir * max(tc, 0.0);
		float open = 0.0; vec3 thing = vec3(0.0); float w = 1e-4;
		for (int i = -2; i <= 2; i++) {
			vec2 q = clamp(c0 + vec2(float(i) * 0.012, 0.0), lo, hi);
			if (textureLod(depth_tex, q, 0.0).r <= 0.0) open += 0.2;
			else { thing += knee(textureLod(color_tex, q, 0.0).rgb, damp); w += 1.0; }
		}
		miss = mix(thing / w, sky_colour(normalize((p.to_world * vec4(R, 0.0)).xyz), rough), open) * p.p1.z;
	}
	vec3 sun = damp > 0.0 && p.sun.z < -0.02 ? sun_path(N, V, rough) * (damp * p.p1.z) : vec3(0.0);

	vec3 Q = P + R * len;
	vec2 s1 = project(Q);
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
		if (behind > 0.0 && t * len > p.p2.y && behind < p.p0.w + p.p1.x * -zr + abs(zr - zr_prev)) {
			// on a damp road not the road itself: at a break of its slope the flat rays graze it, a dark line across
			float r;
			if (damp <= 0.0 || !is_road(textureLod(nr_tex, su, 0.0), r)) { t_hit = t; break; }
		}
		t_prev = t; zr_prev = zr;
	}
	if (t_hit < 0.0) { imageStore(refl_img, px, vec4((miss + sun) * toward, 1.0)); return; }
	float a = t_prev, b = t_hit;                  // bisection between the last step in front and the hit
	for (int i = 0; i < 6; i++) {
		float m = 0.5 * (a + b);
		vec2 su = mix(s0, s1, m);
		if (scene_z(su) - 1.0 / mix(k0, k1, m) > 0.0) b = m; else a = m;
	}
	vec2 hu = mix(s0, s1, b);
	vec3 c = knee(textureLod(color_tex, hu, 0.0).rgb, damp);
	vec2 e = min(hu, 1.0 - hu) / p.p1.y;
	float fade = smoothstep(0.0, 1.0, min(e.x, e.y));
	fade *= 1.0 - smoothstep(0.6, 1.0, b);                       // towards the end of the reach
	float zh = 1.0 / mix(k0, k1, b);
	float h = length(vec3(-zh * (hu.x * 2.0 - 1.0 + p.proj0.z) / p.proj0.x, -zh * (hu.y * 2.0 - 1.0 + p.proj0.w) / p.proj0.y, zh) - P);
	float s = clamp(h / (h + length(P)), 0.02, 1.0);             // near things (the car's tail) stay sharper than far ones
	sun *= mix(1.0, smoothstep(0.4, 0.6, s), fade);              // a car close by hides the sun's path, a far guard rail does not
	imageStore(refl_img, px, vec4((mix(miss, c, fade) + sun) * toward, mix(1.0, s, fade)));
}
"""

## Half resolution, vertical: fills the gaps between the composite's widely spaced samples.
const BLUR_SHADER := """
#version 450
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
PARAMS
layout(set = 0, binding = 1) uniform sampler2D refl_tex;
layout(set = 0, binding = 2) uniform sampler2D nr_tex;
layout(rgba16f, set = 0, binding = 3) uniform restrict writeonly image2D out_img;
void main() {
	ivec2 px = ivec2(gl_GlobalInvocationID.xy);
	ivec2 sz = imageSize(out_img);
	if (px.x >= sz.x || px.y >= sz.y) return;
	vec4 c = texelFetch(refl_tex, px, 0);
	float rough;
	if (c.a <= 0.01 || !is_road(textureLod(nr_tex, (vec2(px) + 0.5) / vec2(sz), 0.0), rough)) { imageStore(out_img, px, vec4(0.0)); return; }
	float st = blur_radius(rough, c.a) / 3.0 / 7.0;     // seven taps over one of the composite's steps
	vec4 acc = c; float ws = 1.0;
	for (int i = -3; i <= 3; i++) {
		int o = int(round(float(i) * st));
		if (o == 0) continue;
		vec4 r = texelFetch(refl_tex, clamp(px + ivec2(0, o), ivec2(0), sz - 1), 0);
		if (r.a > 0.01) { acc += r; ws += 1.0; }
	}
	imageStore(out_img, px, acc / ws);
}
"""

const COMPOSITE_SHADER := """
#version 450
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
PARAMS
layout(set = 0, binding = 1) uniform sampler2D refl_tex;
layout(set = 0, binding = 2) uniform sampler2D nr_tex;
layout(set = 0, binding = 3) uniform sampler2D depth_tex;
layout(rgba16f, set = 0, binding = 4) uniform restrict image2D color_img;

float env_brdf(float f0, float r, float nv) {    // Karis, analytic environment BRDF (mobile)
	vec4 rr = r * vec4(-1.0, -0.0275, -0.572, 0.022) + vec4(1.0, 0.0425, 1.04, -0.04);
	float a004 = min(rr.x * rr.x, exp2(-9.28 * nv)) * rr.x + rr.y;
	vec2 ab = vec2(-1.04, 1.04) * a004 + rr.zw;
	return f0 * ab.x + ab.y;
}

void main() {
	ivec2 px = ivec2(gl_GlobalInvocationID.xy);
	ivec2 sz = ivec2(p.proj1.zw);
	if (px.x >= sz.x || px.y >= sz.y) return;
	vec4 nr = texelFetch(nr_tex, px, 0);
	float d = texelFetch(depth_tex, px, 0).r;
	float rough;
	if (d <= 0.0 || !is_road(nr, rough)) return;
	float n9;
	rough = mean_rough(nr_tex, px, rough, n9);
	if (n9 < 2.5) return;                         // a stray texel of a prop's roughness texture
	if (p.p2.w > 1.5) { imageStore(color_img, px, vec4(vec3(rough), 1.0)); return; }
	vec2 uv = (vec2(px) + 0.5) / vec2(sz), ts = 2.0 / vec2(sz);     // ts: one half-resolution texel
	float s = 0.0, sw = 0.0;
	for (int i = 0; i < 4; i++) {
		float a = textureLod(refl_tex, uv + (vec2(i % 2, i / 2) - 0.5) * ts, 0.0).a;
		if (a > 0.01) { s += a; sw += 1.0; }
	}
	float rad = blur_radius(rough, sw > 0.0 ? s / sw : 0.0) / 3.0;
	vec3 acc = vec3(0.0); float ws = 0.0;
	for (int y = -3; y <= 3; y++) {
		for (int x = -1; x <= 1; x++) {
			vec4 r = textureLod(refl_tex, uv + vec2(float(x) * max(0.75, 0.3 * rad), float(y) * rad) * ts, 0.0);
			float g = exp(-0.5 * (float(y * y) / 4.0 + float(x * x))) * min(r.a * 50.0, 1.0);
			acc += r.rgb * g; ws += g;
		}
	}
	if (ws <= 1e-4) return;
	float z = -p.proj1.y / (d + p.proj1.x);
	vec2 ndc = uv * 2.0 - 1.0;
	vec3 P = vec3(-z * (ndc.x + p.proj0.z) / p.proj0.x, -z * (ndc.y + p.proj0.w) / p.proj0.y, z);
	float nv = clamp(abs(dot(normalize(nr.xyz * 2.0 - 1.0), normalize(P))), 0.0, 1.0);
	vec3 add = acc / ws * env_brdf(0.04, rough, nv) * mix(p.p0.x, p.damp.w, damp_at(rough)) * exp(-p.p1.w * length(P));
	if (p.p2.w > 0.5) { imageStore(color_img, px, vec4(max(add * 4.0, vec3(0.01, 0.0, 0.01)), 1.0)); return; }
	vec4 c = imageLoad(color_img, px);
	imageStore(color_img, px, vec4(c.rgb + add, c.a));
}
"""

const MIN_LEN := 0.5

var _rd: RenderingDevice
var _shaders: Array[RID] = []          # trace, blur, composite
var _pipes: Array[RID] = []
var _ubo := RID()
var _lin := RID()
var _near := RID()
var _sky_smp := RID()                  # repeats around the horizon, blends the mip levels
var _frame := 0
var _warned := false
var _sky_tex: ImageTexture             # the baked sky (null: not known yet, nothing of it is reflected)
var _sky_key := []
var _sky_wait := -1
var _sky_tries := 0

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
		for rid: RID in _pipes + _shaders + [_ubo, _lin, _near, _sky_smp]:
			if rid.is_valid(): _rd.free_rid(rid)

func _compile(src: String) -> RID:
	var s := RDShaderSource.new(); s.language = RenderingDevice.SHADER_LANGUAGE_GLSL
	s.source_compute = src.strip_edges().replace("PARAMS", PARAMS).replace("MIN_LEN", "%.3f" % MIN_LEN).replace("LEVEL_MIN", "%.3f" % LEVEL_MIN).replace("SUN_GRAZE", "%.3f" % SUN_GRAZE)
	var spirv := _rd.shader_compile_spirv_from_source(s)
	if spirv.compile_error_compute != "":
		push_error("RoadReflections: " + spirv.compile_error_compute); return RID()
	return _rd.shader_create_from_spirv(spirv)

func _init_rd() -> void:
	for src: String in [TRACE_SHADER, BLUR_SHADER, COMPOSITE_SHADER]:
		var sh := _compile(src)
		if not sh.is_valid(): return
		_shaders.append(sh); _pipes.append(_rd.compute_pipeline_create(sh))
	var ss := RDSamplerState.new()
	ss.min_filter = RenderingDevice.SAMPLER_FILTER_LINEAR; ss.mag_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	ss.repeat_u = RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE; ss.repeat_v = RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE
	_lin = _rd.sampler_create(ss)
	ss.repeat_u = RenderingDevice.SAMPLER_REPEAT_MODE_REPEAT; ss.mip_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	_sky_smp = _rd.sampler_create(ss)
	var sn := RDSamplerState.new()
	sn.repeat_u = RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE; sn.repeat_v = RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE
	_near = _rd.sampler_create(sn)

## Every drawn frame (PostFx._pre_draw): the haze over the road, and a new sky (another track, variant, look; the sun
## slider turns Reimagined's) read back from its radiance map, once.
func update(env: Environment, sun: DirectionalLight3D) -> void:
	if sun != null and sun.is_inside_tree():
		sun_dir = PostFx.sun_view_dir(sun.global_transform.basis.z.normalized(), CarMesh.sky_material)
		var sc := sun.light_color.srgb_to_linear() * minf(sun.light_energy, 2.0)
		sun_col = Vector3(sc.r, sc.g, sc.b)
	haze = env.fog_density if env.fog_enabled and sky > 0.0 else 0.0
	var m := env.sky.sky_material as ShaderMaterial if env.sky != null else null
	var key := [env.sky]
	if m != null:
		for n in ["horizon", "mirror", "pano", "yaw", "exposure", "gamma", "grade"]: key.append(m.get_shader_parameter(n))
	if key != _sky_key: _sky_key = key; _sky_wait = SKY_WAIT; _sky_tries = 0
	if _sky_wait < 0 or sky <= 0.0: return
	_sky_wait -= 1
	if _sky_wait >= 0: return
	_sky_tex = bake_sky(env)
	_sky_tries += 1
	if _sky_tex == null and _sky_tries < SKY_TRIES: _sky_wait = SKY_WAIT

## The upper half of the sky as the radiance map holds it (both sky shaders, their own orientation), SKY_SIZE, with
## mipmaps for the blur. The painted day skies are far more saturated than a real sky: unchecked they turn the road blue.
## So a colour bluer than that (blue / red) goes SKY_CALM of the way to the ambient's hue (half its saturation) at the same
## luminance, a warmer one (sunsets, clouds) stays: the rule of SDFGI's sky tint (sdfgi.gd _apply_tint), per texel.
static func bake_sky(env: Environment) -> ImageTexture:
	if env.sky == null: return null
	var src := RenderingServer.sky_bake_panorama(env.sky.get_rid(), env.background_energy_multiplier, false, Vector2i(SKY_SIZE.x, SKY_SIZE.y * 2))
	if src == null or src.is_empty(): return null            # not drawn yet, or headless
	var img := Image.create(SKY_SIZE.x, SKY_SIZE.y, false, Image.FORMAT_RGBAH)
	var f := env.ambient_light_color.srgb_to_linear()
	var a := Vector3(f.r, f.g, f.b).maxf(1e-4) / maxf(f.get_luminance(), 1e-4)
	a = Vector3(sqrt(a.x), sqrt(a.y), sqrt(a.z))      # half its saturation: the day's ambient is bluish itself
	var sum := 0.0
	for y in SKY_SIZE.y:
		for x in SKY_SIZE.x:
			var c := src.get_pixel(x, y)
			var l := c.get_luminance(); sum += l
			var s := Vector3(c.r, c.g, c.b).maxf(1e-4) / maxf(l, 1e-4)
			var k := SKY_CALM * smoothstep(0.0, 0.5, log(s.z / s.x / (a.z / a.x)) / log(2.0))
			var t := Color(s.x * pow(a.x / s.x, k), s.y * pow(a.y / s.y, k), s.z * pow(a.z / s.z, k))
			var tl := l / maxf(t.get_luminance(), 1e-4)
			# the bake's azimuth: x = -sin, z = -cos of 2 pi u, stored for u = atan(x, z) / 2 pi: half a turn on
			img.set_pixel((x + SKY_SIZE.x / 2) % SKY_SIZE.x, y, Color(t.r * tl, t.g * tl, t.b * tl))
	if sum <= 0.0: return null
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

static func _uniform(type: RenderingDevice.UniformType, binding: int, ids: Array[RID]) -> RDUniform:
	var u := RDUniform.new(); u.uniform_type = type; u.binding = binding
	for id in ids: u.add_id(id)
	return u

func _pass(i: int, inputs: Array, out: RID, size: Vector2i) -> void:
	var us: Array[RDUniform] = [_uniform(RenderingDevice.UNIFORM_TYPE_UNIFORM_BUFFER, 0, [_ubo])]
	for t: Array in inputs: us.append(_uniform(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, us.size(), [t[0], t[1]]))
	us.append(_uniform(RenderingDevice.UNIFORM_TYPE_IMAGE, us.size(), [out]))
	var cl := _rd.compute_list_begin()
	_rd.compute_list_bind_compute_pipeline(cl, _pipes[i])
	_rd.compute_list_bind_uniform_set(cl, UniformSetCacheRD.get_cache(_shaders[i], 0, us), 0)
	@warning_ignore("integer_division")
	_rd.compute_list_dispatch(cl, (size.x - 1) / 8 + 1, (size.y - 1) / 8 + 1, 1)
	_rd.compute_list_end()

func _render_callback(type: int, render_data: RenderData) -> void:
	if type != EFFECT_CALLBACK_TYPE_POST_TRANSPARENT or strength <= 0.0 or steps <= 0 or _pipes.size() < 3: return
	var rsb := render_data.get_render_scene_buffers() as RenderSceneBuffersRD
	if rsb == null: return
	var size := rsb.get_internal_size()
	if size.x == 0 or size.y == 0: return
	if not rsb.has_texture("forward_clustered", "normal_roughness"):
		if not _warned: push_warning("RoadReflections: no normal-roughness buffer, skipped"); _warned = true
		return
	var proj := render_data.get_render_scene_data().get_cam_projection()
	var b := render_data.get_render_scene_data().get_cam_transform().basis
	var sv := sun_dir * b                # into view space (b is orthonormal)
	var sky_t := _sky_tex
	var sky_rd := RenderingServer.texture_get_rd_texture(sky_t.get_rid()) if sky_t != null else RID()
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
		for n: String in ["refl", "blur"]:
			if not rsb.has_texture("road_refl", n):
				rsb.create_texture("road_refl", n, RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT,
						RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_STORAGE_BIT,
						RenderingDevice.TEXTURE_SAMPLES_1, hs, 1, 1, true, false)
		var refl := rsb.get_texture_slice("road_refl", "refl", 0, 0, 1, 1)
		var blurred := rsb.get_texture_slice("road_refl", "blur", 0, 0, 1, 1)
		var near := proj.w.z / (1.0 + proj.z.z) if absf(1.0 + proj.z.z) > 1e-6 else 0.05   # depth 1 = the near plane
		var pc := PackedFloat32Array([proj.x.x, proj.y.y, proj.z.x, proj.z.y,
				proj.z.z, proj.w.z, size.x, size.y,
				strength, reach, float(steps), THICK_M,
				THICK_K, EDGE_FADE, sky if sky_rd.is_valid() else 0.0, haze,
				float(_frame) * 7.0, MIN_TRAVEL_M, absf(near), float(debug_view),
				WHITE.x, WHITE.y, BLUR.x, BLUR.y,
				ROAD_TAG_8, TAG_STEPS, TAG_ROUGH.x, TAG_ROUGH.y,
				DAMP.x, DAMP.y, LAMP_GAIN, strength_damp,
				sv.x, sv.y, sv.z, SUN_GAIN, sun_col.x, sun_col.y, sun_col.z, SUN_WHITE,
				b.x.x, b.x.y, b.x.z, 0.0, b.y.x, b.y.y, b.y.z, 0.0, b.z.x, b.z.y, b.z.z, 0.0, 0.0, 0.0, 0.0, 1.0]).to_byte_array()
		if not _ubo.is_valid(): _ubo = _rd.uniform_buffer_create(pc.size(), pc)
		else: _rd.buffer_update(_ubo, 0, pc.size(), pc)
		_pass(0, [[_lin, color], [_near, depth], [_near, nr], [_sky_smp, sky_rd if sky_rd.is_valid() else color]], refl, hs)
		_pass(1, [[_near, refl], [_near, nr]], blurred, hs)
		_pass(2, [[_lin, blurred], [_near, nr], [_near, depth]], color, size)
