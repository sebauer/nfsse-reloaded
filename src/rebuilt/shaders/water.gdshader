shader_type spatial;
// Rebuilt: the sea, a level mesh cut from the terrain's own triangles. COLOR.r = sqrt(depth / 16 m), COLOR.g = distance
// from the shore / 80 m, COLOR.b = how near the ground is to the surface (the shore itself).
render_mode specular_schlick_ggx;
uniform sampler2D noise_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 deep : source_color;
uniform vec3 mid : source_color;
uniform vec3 shallow : source_color;
uniform vec3 horizon : source_color;
uniform float foam = 0.8;
uniform vec3 sun_dir = vec3(0.0, 1.0, 0.0);
varying vec3 wp;
void vertex() { wp = VERTEX; }
void fragment() {
	float dist = length(VERTEX);
	vec2 p = wp.xz;
	vec3 a = texture(noise_tex, p / 17.0 + vec2(0.021, 0.013) * TIME).rgb, b = texture(noise_tex, p / 41.0 - vec2(0.009, 0.014) * TIME).rgb;
	vec3 c = texture(noise_tex, p / 330.0 + vec2(0.0012, 0.0007) * TIME).rgb;
	float depth = COLOR.r * COLOR.r * 16.0;
	vec3 col = mix(shallow, mid, smoothstep(0.3, 4.5, depth + (c.r - 0.5) * 2.0));
	col = mix(col, deep, smoothstep(4.0, 13.0, depth + (c.g - 0.5) * 7.0) * smoothstep(0.2, 1.0, COLOR.g + (c.r - 0.5) * 0.4));
	// surf: lines that run towards the shore, a white edge at the rocks
	float d = COLOR.g * 80.0;
	float run = sin(d * 0.42 + TIME * 0.55 + b.g * 5.0 + c.b * 5.0);
	float surf = smoothstep(0.80, 0.98, run) * smoothstep(26.0, 6.0, d) * smoothstep(0.35, 0.65, a.g);
	float edge = smoothstep(0.30, 0.55, COLOR.b + (a.r - 0.5) * 0.35);
	float caps = smoothstep(0.70, 0.78, a.b * 0.55 + b.r * 0.45) * smoothstep(0.62, 0.72, c.b) * smoothstep(0.6, 1.0, COLOR.g) * (1.0 - smoothstep(500.0, 1500.0, dist));
	float f = clamp(max(max(surf, edge) * foam, caps * 0.6), 0.0, 1.0);
	col = mix(col, vec3(0.93, 0.96, 0.95), f);
	float k = 0.55 * (1.0 - 0.8 * smoothstep(150.0, 2500.0, dist));
	vec3 nw = normalize(vec3((a.r - 0.5) * k + (b.r - 0.5) * k, 1.0, (a.g - 0.5) * k + (b.b - 0.5) * k));
	NORMAL = normalize((VIEW_MATRIX * vec4(nw, 0.0)).xyz);
	ALBEDO = col; ROUGHNESS = mix(mix(0.16, 0.34, smoothstep(200.0, 3000.0, dist)), 0.9, f); SPECULAR = 0.5 * (1.0 - f);
	// towards the horizon the sea takes the sky's colour there
	float h = smoothstep(4500.0, 13500.0, dist) * 0.92;
	EMISSION = horizon * h; ALBEDO *= 1.0 - h; SPECULAR *= 1.0 - h;
}
