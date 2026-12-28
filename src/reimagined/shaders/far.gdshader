shader_type spatial;
// Reimagined: the far picture of a tree (tools/reimagined/bake_far.py): an upright card that turns towards the eye and shows the one of
// eight pictures that was drawn from that side. It is lit as the tree it stands for: the picture knows how far every leaf stands towards
// the eye, so the light's way through the crown is walked (light_through). The real shadow map is only asked about other things: the card
// takes its shadow from a plane between the sun and its own stand-in there (sunshade.gdshader), which would else cut it in half.
render_mode cull_disabled;
#include "res://src/reimagined/shaders/fade.gdshaderinc"
uniform sampler2D diff : source_color, filter_linear_mipmap_anisotropic, repeat_disable;       // 2 x 4 fields, one per side; UV = the first
uniform sampler2D geo : filter_linear_mipmap, repeat_disable;                                  // the same places: rg = the leaves' normal (x right, y up), b = depth, a = shut in
uniform vec3 sun_dir = vec3(0.4, 0.64, 0.65);              // towards the sun (world)
uniform vec4 size = vec4(6.0, 0.0, 7.0, 3.0);              // half width, lowest, highest point (m); how far the stand-in stands towards the sun (sunshade.gdshader: off)
uniform vec4 fit = vec4(1.0, 1.0, 1.0, 1.0);               // sky light, sunlight, light from behind, density (far_fit.json: tools/reimagined/fit_far.py)
uniform float cut = 1.0;                                   // how thin the picture is where it is only half covered
uniform vec3 hue = vec3(1.0);
varying flat float side;
varying flat vec3 to_eye;
varying vec2 place;                                        // m on the card (of a tree of scale 1)
varying float sunlit;
varying flat float grown;
void vertex() {
	vec3 o = MODEL_MATRIX[3].xyz; float ortho = PROJECTION_MATRIX[3][3], sx = length(MODEL_MATRIX[0].xyz), sy = length(MODEL_MATRIX[1].xyz);
	vec3 to = ortho > 0.5 ? INV_VIEW_MATRIX[2].xyz : CAMERA_POSITION_WORLD - o; to.y = 0.0; to = normalize(to + vec3(1e-5, 0.0, 0.0));
	side = atan(dot(to, MODEL_MATRIX[0].xyz), dot(to, MODEL_MATRIX[2].xyz)) / TAU * 8.0; place = VERTEX.xy; to_eye = to; grown = sx;
	vec3 right = vec3(to.z, 0.0, -to.x);
	share = share_at(o, CAMERA_POSITION_WORLD, ortho);
	VERTEX = share.x > 0.0 && share.y < 1.0 ? (inverse(MODEL_MATRIX) * vec4(o + right * VERTEX.x * sx + vec3(0.0, VERTEX.y * sy, 0.0), 1.0)).xyz : vec3(0.0);
	NORMAL = vec3(0.0, 1.0, 0.0);
}
// The share of the sunlight that reaches the leaf at `z` (m towards the eye) over the point `at` of the picture: five steps towards the sun (s, in the card's
// frame) through a crown as thick behind the card as before it.
float light_through(vec2 at, float z, vec3 s, vec2 per_m, float lod) {
	float dark = 0.0, last = 0.01; const float STEP[5] = float[](0.045, 0.12, 0.26, 0.50, 0.90);
	for (int i = lod > 3.2 ? 1 : 0; i < 5; i += lod > 3.2 ? 2 : 1) {                  // (a few pixels: two steps do)
		float t = STEP[i] * size.x; vec3 q = vec3(s.x * t, s.y * t, z + s.z * t); vec2 u = at + vec2(q.x, -q.y) * per_m;
		float thick = (textureLod(geo, u, lod).b * 2.0 - 1.0) * size.x, a = textureLod(diff, u, lod + 0.5).a;
		dark += a * smoothstep(-0.02, 0.06, thick / size.x - abs(q.z) / size.x + 0.02) * (STEP[i] - last); last = STEP[i];
	}
	return exp(-fit.w * (lod > 3.2 ? 4.9 : 6.0) * dark);
}
void fragment() {
	if (faded_out(FRAGCOORD.xy, share)) discard;
	float d1 = dither(FRAGCOORD.xy), k = mod(floor(side + 0.5 + (fract(d1 * 7.31) - 0.5) * 0.5) + 8.0, 8.0);        // from one side to the next: dissolved too
	vec2 px = vec2(textureSize(diff, 0)), gx = dFdx(UV), gy = dFdy(UV); float lod = max(0.5 * log2(max(max(dot(gx * px, gx * px), dot(gy * px, gy * px)), 1e-8)), 0.0);
	vec2 at = UV + vec2(mod(k, 2.0) * 0.5, floor(k * 0.5) * 0.25); vec4 d = textureGrad(diff, at, gx, gy); if (d.a < cut * (0.10 + 0.62 * dither(FRAGCOORD.yx + 17.0))) discard;      // gaps stay gaps: half-covered points become a fine dither
	vec4 g = textureGrad(geo, at, gx, gy); vec2 nxy = g.rg * 2.0 - 1.0; vec3 n = vec3(nxy, sqrt(max(1.0 - dot(nxy, nxy), 0.02))), right = vec3(to_eye.z, 0.0, -to_eye.x);
	vec2 per_m = vec2(dFdx(at.x), dFdy(at.y)) / vec2(dFdx(place.x), dFdy(place.y)); per_m = abs(per_m); vec3 s = vec3(dot(sun_dir, right), sun_dir.y, dot(sun_dir, to_eye));
	sunlit = light_through(at, (g.b * 2.0 - 1.0) * size.x, s, per_m, lod) * (1.0 - 0.38 * g.a);
	vec3 col = d.rgb * COLOR.rgb * 2.0 * hue; NORMAL = normalize((VIEW_MATRIX * vec4(right * n.x + vec3(0.0, n.y, 0.0) + to_eye * n.z, 0.0)).xyz);
	ALBEDO = col; ROUGHNESS = 0.9; SPECULAR = 0.0; BACKLIGHT = vec3(1.03, 1.02, 0.86) * fit.z; AO = clamp(fit.x * (1.0 - 0.88 * g.a), 0.0, 1.0); AO_LIGHT_AFFECT = 0.0;
	// where the shadow map is asked: towards the sun, just out of the crown and past the stand-in; no further, or the neighbours' shadows are missed
	vec3 sun_v = (VIEW_MATRIX * vec4(sun_dir, 0.0)).xyz; float mid = (size.y + size.z) * 0.5; LIGHT_VERTEX = VERTEX + sun_v * grown * max(size.x / max(length(s.xz), 0.2) + 0.3, size.w + 0.6 - dot(vec2(place.x, place.y - mid), s.xy));
}
void light() {
	float f = max(dot(NORMAL, LIGHT), 0.0), way = LIGHT_IS_DIRECTIONAL ? sunlit : 1.0;
	DIFFUSE_LIGHT += ATTENUATION * LIGHT_COLOR / PI * way * (f * fit.y + (1.0 - f) * BACKLIGHT);
}
