shader_type spatial;
// Rebuilt: the painted cloth banners at the start and the finish (tools/rebuilt/banner.py). COLOR.a = how freely this point moves in the wind.
render_mode cull_disabled;
#ifdef FADED
#include "res://src/rebuilt/shaders/fade.gdshaderinc"
#endif
uniform sampler2D diff : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform float gust = 1.0;
void vertex() {
	float x = UV.x * 9.0, t = TIME; vec3 n = normalize(vec3(NORMAL.x, 0.0, NORMAL.z) + vec3(1e-5));       // level only: it never hangs lower than the mesh does
	VERTEX += n * gust * COLOR.a * (0.09 * sin(t * 1.25 - x * 0.7) + 0.035 * sin(t * 3.4 - x * 2.1 + UV.y * 3.0) + 0.015 * sin(t * 6.1 - x * 4.7));
#ifdef FADED
	share = share_at(MODEL_MATRIX[3].xyz, CAMERA_POSITION_WORLD, PROJECTION_MATRIX[3][3]); if (share.x <= 0.0 || share.y >= 1.0) VERTEX = vec3(0.0);
#endif
}
void fragment() {
#ifdef FADED
	if (faded_out(FRAGCOORD.xy, share)) discard;
#endif
	vec4 d = texture(diff, UV); if (d.a < 0.5) discard;
	vec3 c = FRONT_FACING ? d.rgb : mix(d.rgb, textureLod(diff, UV, 7.0).rgb, 0.45) * 0.9;                 // from behind the letters only show through
	ALBEDO = c; ROUGHNESS = 0.95; SPECULAR = 0.1; BACKLIGHT = c * 0.35;
}
