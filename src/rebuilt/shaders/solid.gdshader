shader_type spatial;
// Rebuilt: buildings, rails, rocks, signs. COLOR.rgb = albedo (linear), COLOR.a = gloss (0 matt ... 1 glass).
render_mode cull_disabled;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
varying vec3 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	float n = texture(noise_tex, (wp.xz + wp.yy * vec2(0.7, 1.3)) / 23.0).r;
	ALBEDO = COLOR.rgb * (0.93 + 0.14 * n);
	ROUGHNESS = mix(0.88, 0.12, COLOR.a);
	SPECULAR = mix(0.25, 0.6, COLOR.a);
}
