shader_type spatial;
// Reimagined: leaves cut from the plant atlas (tools/reimagined/flora.py). COLOR.rgb x 2 = tint, COLOR.a = occlusion towards the
// inside of the crown; the normals of the cards already follow the crown.
render_mode cull_disabled;
#ifdef FADED
#include "res://src/reimagined/shaders/fade.gdshaderinc"
#endif
uniform sampler2D diff : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D nor : hint_normal, filter_linear_mipmap_anisotropic, repeat_disable;
uniform float cut = 0.48;
uniform float cover = 0.13;            // how much generouser the edge gets per halving of the picture
uniform float melt = 1.0;
uniform float through = 0.75;
uniform float gust = 1.0;
uniform float shine = 0.12;
uniform vec3 gi_rest = vec3(0.0);       // SDFGI only (sdfgi.gd _apply_rest): crowns let light through, the grove below is not black
varying float hue;
void vertex() {
	vec3 o = MODEL_MATRIX[3].xyz; hue = fract(sin(dot(o.xz, vec2(12.99, 78.23))) * 437.5);
	// a light sea breeze: high parts sway together, cards tremble a little
	float h = clamp(VERTEX.y * 0.09, 0.0, 1.3); float ph = o.x * 0.11 + o.z * 0.07;
	vec3 w = vec3(sin(TIME * 0.9 + ph) + 0.4 * sin(TIME * 2.3 + ph * 3.1 + VERTEX.x * 0.8), 0.25 * sin(TIME * 1.7 + VERTEX.z + ph), cos(TIME * 0.7 + ph * 1.3) + 0.4 * sin(TIME * 2.1 + VERTEX.z * 0.7));
	VERTEX += w * h * 0.035 * gust * min(length(VERTEX.xz) * 0.35 + 0.2, 1.2);
#ifdef FADED
	share = share_at(MODEL_MATRIX[3].xyz, CAMERA_POSITION_WORLD, PROJECTION_MATRIX[3][3]); if (share.x <= 0.0 || share.y >= 1.0) VERTEX = vec3(0.0);
#endif
}
void fragment() {
#ifdef FADED
	if (faded_out(FRAGCOORD.xy, share)) discard;
#endif
	vec4 d = texture(diff, UV);
	// coverage kept in the distance: the smaller the picture, the more generous the edge
	vec2 px = vec2(textureSize(diff, 0)); vec2 gx = dFdx(UV) * px, gy = dFdy(UV) * px;
	float lod = max(0.5 * log2(max(dot(gx, gx), dot(gy, gy))), 0.0);
	float al = d.a * (1.0 + cover * lod);
	if (al < cut) discard;
	d.rgb = mix(d.rgb, textureLod(diff, UV, 5.0).rgb, clamp(0.35 + 0.15 * lod, 0.0, 0.70) * melt);      // from afar the leaves of a twig melt into one tone
	vec3 t = texture(nor, UV).xyz * 2.0 - 1.0;
	vec3 dp1 = dFdx(VERTEX), dp2 = dFdy(VERTEX); vec2 du1 = dFdx(UV), du2 = dFdy(UV);
	vec3 N = FRONT_FACING ? NORMAL : -NORMAL;               // the crown's normal, whichever side of the card is seen
	vec3 p2 = cross(dp2, N), p1 = cross(N, dp1); float s = sign(dot(N, cross(dp1, dp2)));
	vec3 T = p2 * du1.x + p1 * du2.x, B = p2 * du1.y + p1 * du2.y; float inv = s / sqrt(max(max(dot(T, T), dot(B, B)), 1e-20));
	NORMAL = normalize(N * max(t.z, 0.3) + (T * t.x - B * t.y) * inv * 0.8 / (1.0 + 0.5 * lod));
	float occ = COLOR.a;
	vec3 col = d.rgb * COLOR.rgb * 2.0 * mix(vec3(0.93, 0.95, 0.90), vec3(1.07, 1.03, 1.0), hue);
	ALBEDO = col * (1.0 - 0.45 * occ); ROUGHNESS = min(0.62 + 0.03 * lod, 0.95); SPECULAR = shine * (1.0 - occ);
	AO = 1.0 - 0.8 * occ; AO_LIGHT_AFFECT = 0.35;
	BACKLIGHT = col * vec3(1.0, 1.05, 0.5) * through * (1.0 - 0.7 * occ);
	if (PROJECTION_MATRIX[3][3] > 0.5) EMISSION = gi_rest * 6.0;
}
