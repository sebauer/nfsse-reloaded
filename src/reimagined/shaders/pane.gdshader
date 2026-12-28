shader_type spatial;
// Reimagined: the glass of railings and wind screens: see-through, with the sky in it at a slant.
render_mode cull_disabled, depth_draw_never, shadows_disabled;
#ifdef FADED
#include "res://src/reimagined/shaders/fade.gdshaderinc"
#endif
void vertex() {
#ifdef FADED
	share = share_at(MODEL_MATRIX[3].xyz, CAMERA_POSITION_WORLD, PROJECTION_MATRIX[3][3]); if (share.x <= 0.0 || share.y >= 1.0) VERTEX = vec3(0.0);
#endif
}
void fragment() {
#ifdef FADED
	if (faded_out(FRAGCOORD.xy, share)) discard;
#endif
	float f = pow(1.0 - clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0), 4.0);
	ALBEDO = COLOR.rgb * 0.35; ALPHA = mix(0.20, 0.75, f); ROUGHNESS = 0.05; SPECULAR = 0.9;
}
