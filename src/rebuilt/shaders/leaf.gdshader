shader_type spatial;
// Rebuilt: plants. COLOR.rgb = albedo (linear) x the instance's tint; light shines through the leaves a little.
render_mode cull_disabled;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
varying vec3 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	vec3 n = texture(noise_tex, (wp.xz + wp.yy * vec2(0.83, -0.61)) / 5.0).rgb;
	ALBEDO = COLOR.rgb * (0.70 + 0.60 * n.r);
	ROUGHNESS = 0.9; SPECULAR = 0.15;
	BACKLIGHT = COLOR.rgb * 0.28;
}
