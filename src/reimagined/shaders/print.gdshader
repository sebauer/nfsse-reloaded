shader_type spatial;
// Reimagined: printed and painted things, and what stands in the shops (tools/reimagined/make_prints.py, storefront.py). COLOR.rgb = factor, COLOR.a = how
// far inside a room it is: a room's own light instead of the sky's.
render_mode cull_disabled;
#ifdef FADED
#include "res://src/reimagined/shaders/fade.gdshaderinc"
#endif
uniform sampler2D diff : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform float lit = 0.16;              // light of the rooms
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
	vec3 c = texture(diff, UV).rgb * COLOR.rgb; float room = COLOR.a;
	ALBEDO = c; ROUGHNESS = 0.8; SPECULAR = 0.25; EMISSION = c * vec3(1.08, 0.98, 0.84) * lit * room; AO = 1.0 - 0.5 * room;
	if (PROJECTION_MATRIX[3][3] > 0.5) EMISSION += gi_rest * (1.0 - room);
}
