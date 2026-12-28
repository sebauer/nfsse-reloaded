shader_type spatial;
// Reimagined: buildings, rails, rocks, signs. COLOR.rgb = albedo (linear), COLOR.a = gloss (0 matt ... 1 glass).
render_mode cull_disabled;
#ifdef FADED
#include "res://src/reimagined/shaders/fade.gdshaderinc"
#endif
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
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
	float n = texture(noise_tex, (wp.xz + wp.yy * vec2(0.7, 1.3)) / 23.0).r;
	ALBEDO = COLOR.rgb * (0.93 + 0.14 * n);
	ROUGHNESS = mix(0.88, 0.12, COLOR.a);
	SPECULAR = mix(0.25, 0.6, COLOR.a);
}
