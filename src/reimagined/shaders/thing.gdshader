shader_type spatial;
// Reimagined: photoscanned stones and technical things (tools/reimagined/pack_things.py) with their own pictures. COLOR.rgb = factor, COLOR.a = occlusion.
#ifdef FADED
#include "res://src/reimagined/shaders/fade.gdshaderinc"
#endif
uniform sampler2D diff : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D nor : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D arm : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 gi_rest = vec3(0.0);
void vertex() {
#ifdef FADED
	share = share_at(MODEL_MATRIX[3].xyz, CAMERA_POSITION_WORLD, PROJECTION_MATRIX[3][3]); if (share.x <= 0.0 || share.y >= 1.0) VERTEX = vec3(0.0);
#endif
}
void fragment() {
#ifdef FADED
	if (faded_out(FRAGCOORD.xy, share)) discard;
#endif
	vec3 d = texture(diff, UV).rgb * COLOR.rgb, a = texture(arm, UV).rgb, t = texture(nor, UV).xyz * 2.0 - 1.0;
	vec3 dp1 = dFdx(VERTEX), dp2 = dFdy(VERTEX); vec2 du1 = dFdx(UV), du2 = dFdy(UV);
	vec3 p2 = cross(dp2, NORMAL), p1 = cross(NORMAL, dp1); float s = sign(dot(NORMAL, cross(dp1, dp2)));
	vec3 T = p2 * du1.x + p1 * du2.x, B = p2 * du1.y + p1 * du2.y; float inv = s / sqrt(max(max(dot(T, T), dot(B, B)), 1e-20));
	NORMAL = normalize(NORMAL * max(t.z, 0.2) + (T * t.x - B * t.y) * inv);
	ALBEDO = d * (1.0 - 0.4 * COLOR.a); ROUGHNESS = min(a.g, 0.95); METALLIC = a.b * 0.7; SPECULAR = 0.4; AO = a.r * (1.0 - 0.75 * COLOR.a); AO_LIGHT_AFFECT = 0.25;
	if (PROJECTION_MATRIX[3][3] > 0.5) EMISSION = gi_rest;
}
