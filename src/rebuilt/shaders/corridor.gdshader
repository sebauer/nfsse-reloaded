shader_type spatial;
// Rebuilt: the road from wall to wall. UV = metres right of the node line, metres along the course; UV2 = the asphalt's
// right and left edge; COLOR.rgb = the ground beside the road (linear), COLOR.a x 3 = what lies between the asphalt and
// the wall: 0 pavement, 1 gravel running into the ground, 2 sand, 3 needles and grass.
uniform sampler2D noise_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 asphalt : source_color = vec3(0.36, 0.365, 0.38);
uniform vec3 paint : source_color = vec3(0.93, 0.92, 0.88);
uniform vec3 yellow : source_color = vec3(0.95, 0.72, 0.18);
uniform vec3 gravel : source_color = vec3(0.70, 0.62, 0.50);
uniform vec3 paver : source_color = vec3(0.80, 0.73, 0.61);
uniform vec3 kerb : source_color = vec3(0.92, 0.90, 0.85);
uniform vec3 sand : source_color = vec3(0.92, 0.82, 0.63);
uniform vec3 needles : source_color = vec3(0.43, 0.36, 0.25);
float band(float x, float c, float half_w, float w) { return clamp((half_w - abs(x - c)) / w + 0.5, 0.0, 1.0) * clamp(2.0 * half_w / w, 0.0, 1.0); }
void fragment() {
	float x = UV.x, s = UV.y, vr = UV2.x, vl = UV2.y;
	float wx = max(fwidth(x), 1e-4), ws = max(fwidth(s), 1e-4);
	vec3 n = texture(noise_tex, vec2(x, s) / 3.1).rgb, m = texture(noise_tex, vec2(x, s) / 37.0).rgb;
	float kind = COLOR.a * 3.0;
	float pave = 1.0 - smoothstep(0.3, 0.7, kind);
	float is_sand = smoothstep(1.3, 1.7, kind) * (1.0 - smoothstep(2.3, 2.7, kind)), is_wood = smoothstep(2.3, 2.7, kind);
	float d = x > 0.0 ? x - vr : -x - vl;                       // m beyond the asphalt's edge (negative: on it)
	// the ground beside the asphalt
	vec3 g = COLOR.rgb * (0.80 + 0.22 * n.r + 0.20 * m.g);
	vec3 soft = mix(gravel * (0.78 + 0.44 * n.g), g, smoothstep(0.35, 1.9, d + (n.b - 0.5) * 1.6));
	soft = mix(soft, mix(sand * (0.88 + 0.2 * n.g), g, smoothstep(1.2, 3.0, d)), is_sand);
	soft = mix(soft, mix(needles * (0.7 + 0.6 * n.g), g, smoothstep(0.8, 2.6, d + (n.b - 0.5) * 2.0)), is_wood);
	float joint = max(band(fract(d / 0.9) * 0.9, 0.0, 0.02, wx) , band(fract(s / 1.8) * 1.8, 0.0, 0.02, ws));
	vec3 pv = paver * (0.90 + 0.18 * m.r) * (1.0 - 0.25 * joint);
	pv = mix(pv, kerb, band(d, 0.17, 0.17, wx));
	vec3 side = mix(soft, pv, pave);
	// the asphalt, a little worn where the wheels run
	float lane = x < 0.0 ? -x : (vr > 7.0 ? mod(x, vr * 0.5) : x);
	float track = exp(-pow((abs(lane - 2.5) - 0.8) / 0.35, 2.0));
	vec3 col = asphalt * (0.86 + 0.20 * n.r + 0.14 * m.b) * (1.0 - 0.07 * track);
	float wear = 0.80 + 0.35 * smoothstep(0.25, 0.6, n.b);
	float dash = band(mod(s, 9.0), 1.6, 1.6, ws), long_dash = band(mod(s + 4.0, 12.0), 2.0, 2.0, ws);
	float town = smoothstep(7.5, 9.5, vr);
	float centre = mix(band(x, 0.0, 0.07, wx) * dash, band(abs(x), 0.14, 0.055, wx), max(town, 0.0));
	col = mix(col, yellow, centre * wear);
	col = mix(col, paint, band(x, vr * 0.5, 0.06, wx) * long_dash * town * wear);
	col = mix(col, paint, band(d, -0.42, 0.07, wx) * wear);
	float ragged = (n.g - 0.5) * 0.35 * (1.0 - pave);
	float on = clamp((-d + ragged) / max(wx, 0.05) + 0.5, 0.0, 1.0);
	ALBEDO = mix(side, col, on);
	ROUGHNESS = mix(0.95, 0.82, on); SPECULAR = mix(0.15, 0.35, on);
}
