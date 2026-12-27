shader_type spatial;
// Rebuilt: a shaft of light between the trees. The mesh is only its axis: UV.x = -1 / 1 across, UV.y = 0 at the foot ... 1
// at the top; here it is laid along the sun's rays and turned towards the eye. COLOR.rgb = tint, faint and soft all round.
render_mode blend_add, unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
uniform vec3 sun_dir = vec3(0.0, 1.0, 0.0);
varying float fade;
void vertex() {
	vec3 o = MODEL_MATRIX[3].xyz; float L = length(MODEL_MATRIX[1].xyz), w = length(MODEL_MATRIX[0].xyz);
	vec3 p = o + sun_dir * UV.y * L, v = CAMERA_POSITION_WORLD - p; vec3 s = normalize(cross(sun_dir, v));
	p += s * UV.x * w * (0.7 + 0.5 * UV.y);
	float d = length(CAMERA_POSITION_WORLD - (o + sun_dir * 0.4 * L)); fade = smoothstep(16.0, 45.0, d) * (1.0 - smoothstep(150.0, 250.0, d)) * smoothstep(0.15, 0.55, length(cross(sun_dir, normalize(v))));
	VERTEX = (inverse(MODEL_MATRIX) * vec4(p, 1.0)).xyz;
}
void fragment() {
	float x = 1.0 - abs(UV.x); float a = x * x * (3.0 - 2.0 * x) * smoothstep(0.0, 0.25, UV.y) * smoothstep(1.0, 0.55, UV.y);
	ALBEDO = COLOR.rgb * a * fade * 0.085; ALPHA = 1.0;
}
