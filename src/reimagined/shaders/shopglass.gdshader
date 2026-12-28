shader_type spatial;
// Reimagined: a shop window with a real room behind it: dark, dusty glass that mirrors the street the more the flatter it is seen. What stands
// opposite is not in any reflection probe, so it is made up here: the pavement, the sea wall and palms as a dark band, the sky above.
render_mode cull_disabled, depth_draw_never, shadows_disabled;
#ifdef FADED
#include "res://src/reimagined/shaders/fade.gdshaderinc"
#endif
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
#include "res://src/reimagined/shaders/street.gdshaderinc"
varying vec3 wp;
void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
#ifdef FADED
	share = share_at(MODEL_MATRIX[3].xyz, CAMERA_POSITION_WORLD, PROJECTION_MATRIX[3][3]); if (share.x <= 0.0 || share.y >= 1.0) VERTEX = vec3(0.0);
#endif
}
void fragment() {
#ifdef FADED
	if (faded_out(FRAGCOORD.xy, share)) discard;
#endif
	vec3 bow = texture(noise_tex, vec2(wp.x + wp.z, wp.y) / 9.0).rgb - 0.5; vec3 N = normalize(NORMAL + (INV_VIEW_MATRIX * vec4(bow * 0.05, 0.0)).xyz);
	float f = 0.05 + 0.95 * pow(1.0 - clamp(abs(dot(N, VIEW)), 0.0, 1.0), 4.0);
	vec3 seen = street(normalize((INV_VIEW_MATRIX * vec4(reflect(-VIEW, N), 0.0)).xyz), noise_tex);
	float dust = 0.015 + 0.05 * smoothstep(0.4, 0.8, texture(noise_tex, vec2(wp.x + wp.z, wp.y) / 1.7).g);
	ALBEDO = vec3(0.05, 0.047, 0.043); EMISSION = seen * f / max(f + dust, 1e-3); ALPHA = clamp(f + dust + 0.05, 0.0, 0.95); ROUGHNESS = 0.08; SPECULAR = 0.5; METALLIC = 0.0;
}
