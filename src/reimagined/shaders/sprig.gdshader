shader_type spatial;
// Reimagined: cards with sprigs of photoscanned shrubs (tools/reimagined/sprigs.py): hundreds of small real leaves each. COLOR.rgb x 2 = factor on
// the picture, COLOR.a = how much of the sky the rest of the crown hides from this card.
render_mode cull_disabled;
#include "res://src/reimagined/shaders/fade.gdshaderinc"
uniform sampler2D diff : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D nor : filter_linear_mipmap_anisotropic, repeat_disable;
uniform float cut = 0.42;
uniform float through = 0.55;
uniform float gust = 1.0;
uniform vec3 gi_rest = vec3(0.0);      // SDFGI only (sdfgi.gd _apply_rest)
varying float hue;
varying float lone;
void vertex() {
	vec3 o = MODEL_MATRIX[3].xyz; hue = fract(sin(dot(o.xz, vec2(12.99, 78.23))) * 437.5); lone = fract(hue * 57.3);
	float h = clamp(VERTEX.y * 0.10, 0.0, 1.0); float ph = o.x * 0.11 + o.z * 0.07;
	vec3 w = vec3(sin(TIME * 0.9 + ph) + 0.35 * sin(TIME * 2.6 + ph * 3.1 + VERTEX.x * 1.7 + VERTEX.y), 0.22 * sin(TIME * 1.9 + VERTEX.z * 1.3 + ph), cos(TIME * 0.7 + ph * 1.3) + 0.35 * sin(TIME * 2.3 + VERTEX.z * 1.5));
	VERTEX += w * h * 0.05 * gust;
#ifdef FADED
	share = share_at(MODEL_MATRIX[3].xyz, CAMERA_POSITION_WORLD, PROJECTION_MATRIX[3][3]); if (share.x <= 0.0 || share.y >= 1.0) VERTEX = vec3(0.0);
#endif
}
void fragment() {
#ifdef FADED
	if (faded_out(FRAGCOORD.xy, share)) discard;
#endif
	vec4 d = texture(diff, UV);
	vec2 px = vec2(textureSize(diff, 0)); vec2 gx = dFdx(UV) * px, gy = dFdy(UV) * px;
	float lod = max(0.5 * log2(max(dot(gx, gx), dot(gy, gy))), 0.0);
	vec3 dp1 = dFdx(VERTEX), dp2 = dFdy(VERTEX), face = normalize(cross(dp1, dp2) + vec3(0.0, 0.0, 1e-9));
	float flat_on = abs(dot(face, normalize(VERTEX)));                        // a card seen from its edge gives itself away as one: it thins out
	float al = d.a * (PROJECTION_MATRIX[3][3] > 0.5 ? 1.0 : smoothstep(0.02, 0.30, flat_on) * 0.6 + 0.4);
	// near: cut out sharply; the smaller the picture, the more its half-covered points become a fine dither (FSR 2 evens it out): gaps stay gaps
	float soft = PROJECTION_MATRIX[3][3] > 0.5 ? 0.0 : smoothstep(0.8, 2.6, lod);
	if (al < mix(cut, 0.10 + 0.62 * dither(FRAGCOORD.yx + 17.0), soft)) discard;
	vec3 t = texture(nor, UV).xyz * 2.0 - 1.0;                               // as seen from the front of the card
	vec3 N = normalize(FRONT_FACING ? NORMAL : -NORMAL); vec2 du1 = dFdx(UV), du2 = dFdy(UV);
	vec3 p2 = cross(dp2, N), p1 = cross(N, dp1); float s = sign(dot(N, cross(dp1, dp2)));
	vec3 T = p2 * du1.x + p1 * du2.x, B = p2 * du1.y + p1 * du2.y; float inv = s / sqrt(max(max(dot(T, T), dot(B, B)), 1e-20));
	NORMAL = normalize(N * max(t.z, 0.25) + (T * t.x - B * t.y) * inv * 1.15 / (1.0 + 0.25 * lod));
	float occ = COLOR.a;
	vec3 col = d.rgb * COLOR.rgb * 2.0 * mix(vec3(0.90, 0.95, 0.88), vec3(1.12, 1.05, 1.04), hue) * (0.84 + 0.32 * lone);
	ALBEDO = min(col * (1.0 - 0.50 * occ), vec3(0.9)); ROUGHNESS = min(0.62 + 0.04 * lod, 0.95); SPECULAR = 0.10 * (1.0 - occ);                 // (more than that lies like frost on crowns seen against the light)
	AO = 1.0 - 0.88 * occ; AO_LIGHT_AFFECT = 0.45;
	BACKLIGHT = col * vec3(1.05, 1.05, 0.55) * through * (1.0 - 0.8 * occ);
	if (PROJECTION_MATRIX[3][3] > 0.5) EMISSION = gi_rest * 2.0;
}
