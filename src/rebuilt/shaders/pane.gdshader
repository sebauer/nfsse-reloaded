shader_type spatial;
// Rebuilt: the glass of railings and wind screens: see-through, with the sky in it at a slant.
render_mode cull_disabled, depth_draw_never, shadows_disabled;
void fragment() {
	float f = pow(1.0 - clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0), 4.0);
	ALBEDO = COLOR.rgb * 0.35; ALPHA = mix(0.20, 0.75, f); ROUGHNESS = 0.05; SPECULAR = 0.9;
}
