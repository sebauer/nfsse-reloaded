shader_type spatial;
// Rebuilt: the land. COLOR.rgb = ground colour (linear), COLOR.a = how much of it is bare rock; UV = how much is sand, how
// wet it is. The colour comes from the design table, the texture sets bring the detail (their mean colour divided out).
uniform sampler2D noise_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass_diff : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass_nor : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D dry_diff : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D sand_diff : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D sand_nor : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D wet_diff : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D wet_nor : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_diff : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_nor : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 grass_mean;
uniform vec3 dry_mean;
uniform vec3 sand_mean;
uniform vec3 wet_mean;
uniform vec3 rock_mean;
uniform float scrub = 1.0;
varying vec3 wp;
varying vec3 wn;
void vertex() { wp = VERTEX; wn = NORMAL; }
vec3 lum(vec3 c, float k) { return mix(vec3(dot(c, vec3(0.3, 0.5, 0.2))), c, k); }
void fragment() {
	float rock = smoothstep(0.30, 0.70, COLOR.a), sandy = smoothstep(0.35, 0.65, UV.x), wet = UV.y; vec2 p = wp.xz;
	vec3 a = texture(noise_tex, p / 9.0).rgb, b = texture(noise_tex, p / 71.0).rgb, c3 = texture(noise_tex, p / 2.7).rgb;
	vec3 base = COLOR.rgb, c = vec3(0.0), nw = vec3(0.0); float r = 0.95;
	if (rock < 0.995 && sandy < 0.995) {                     // grass and dry growth
		vec3 g = texture(grass_diff, p / 2.3).rgb / grass_mean, g2 = texture(grass_diff, p.yx / 17.0).rgb / grass_mean, q = texture(dry_diff, p / 3.4).rgb / dry_mean;
		float dry = smoothstep(0.42, 0.62, a.g * 0.45 + b.b * 0.55);
		vec3 gc = base * mix(lum(g, 0.6) * mix(vec3(1.0), lum(g2, 0.4), 0.5), lum(q, 0.7), dry * 0.7) * (0.78 + 0.24 * a.r + 0.22 * b.g);
		gc = mix(gc, gc * vec3(0.70, 0.82, 0.62), smoothstep(0.52, 0.66, a.g * 0.5 + b.b * 0.5) * 0.6);
		// from afar: scrub and little woods the scattered plants cannot fill in
		float away = smoothstep(220.0, 700.0, length(VERTEX)) * scrub;
		if (away > 0.0) {
		float m = smoothstep(0.42, 0.58, texture(noise_tex, p / 57.0).g * 0.40 + texture(noise_tex, p / 19.0).r * 0.30 + texture(noise_tex, p / 230.0).b * 0.30);
		gc = mix(gc, vec3(dot(gc, vec3(0.3, 0.55, 0.15))) * vec3(1.12, 1.0, 0.70), 0.55 * away); gc = mix(gc, vec3(0.045, 0.052, 0.026) * (0.7 + 0.7 * a.g), m * 0.85 * away);
		}
		c += gc * (1.0 - sandy); nw += (texture(grass_nor, p / 2.3).xzy * 2.0 - 1.0) * vec3(1.0, 0.0, -1.0) * (1.0 - sandy);
	}
	if (rock < 0.995 && sandy > 0.005) {                     // sand: trodden above, combed and damp towards the water
		vec3 s1 = texture(sand_diff, p / 3.1).rgb / sand_mean, s2 = texture(sand_diff, p.yx / 13.0).rgb / sand_mean, w1 = texture(wet_diff, p / 4.0).rgb / wet_mean;
		vec3 sc = base * lum(s1, 0.5) * mix(vec3(1.0), lum(s2, 0.3), 0.6) * (0.90 + 0.14 * a.r + 0.10 * b.g);
		sc *= 1.0 - 0.20 * smoothstep(0.50, 0.75, c3.g * 0.6 + a.b * 0.4) * (1.0 - wet);                                    // hollows of footprints
		float w = smoothstep(0.25, 0.75, wet + (a.g - 0.5) * 0.35);
		sc = mix(sc, base * vec3(0.52, 0.47, 0.42) * lum(w1, 0.4), w);
		c += sc * sandy; r = mix(r, mix(0.92, 0.28, w), sandy);
		vec3 sn = mix((texture(sand_nor, p / 3.1).xzy * 2.0 - 1.0) * 1.3 + (texture(sand_nor, p.yx / 13.0).zxy * 2.0 - 1.0).yxz * vec3(0.6, 0.0, 0.6), (texture(wet_nor, p / 4.0).xzy * 2.0 - 1.0) * 0.35, w);
		nw += vec3(sn.x, 0.0, -sn.z) * sandy;
	}
	vec3 vn = NORMAL; vec3 up_n = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vn = normalize((VIEW_MATRIX * vec4(normalize(up_n + nw * 0.7), 0.0)).xyz);
	if (rock > 0.005) {
		// rock: two upright lays by the direction of the wall, layers that run level through the whole landscape
		vec2 side = abs(wn.x) > abs(wn.z) ? wp.zy : wp.xy; side.y = -side.y;
		// two lays of the same picture, turned, mirrored and of different size, take turns by a slow noise: no wallpaper on a long wall
		vec3 turn = texture(noise_tex, side / 37.0 + 0.21).rgb; float lay = smoothstep(0.44, 0.56, turn.g * 0.7 + turn.b * 0.3); vec2 s1 = side / 9.0, s2 = mat2(vec2(0.94, 0.34), vec2(-0.34, 0.94)) * vec2(-side.x, side.y) / 12.7 + 0.43;
		vec3 q = mix(texture(rock_diff, s1).rgb, texture(rock_diff, s2).rgb, lay) / rock_mean, q2 = texture(rock_diff, side.yx / 41.0 + 0.3).rgb / rock_mean, big = texture(noise_tex, side / vec2(90.0, 31.0)).rgb;
		float w = fwidth(wp.y), y = wp.y + (big.r - 0.5) * 4.0, layer = smoothstep(-0.35, 0.35, sin(y * 0.95)); layer = mix(layer, 0.5, smoothstep(0.8, 3.0, w));
		q = mix(q, vec3(1.0), 0.85 * smoothstep(250.0, 1100.0, length(VERTEX)));                       // (no tiles to be seen from afar)
		vec3 rc = base * lum(q, 0.6) * mix(vec3(1.0), lum(q2, 0.4), 0.7) * mix(0.82, 1.10, layer);
		vec3 rn = mix(texture(rock_nor, s1).xyz * 2.0 - 1.0, (texture(rock_nor, s2).xyz * 2.0 - 1.0) * vec3(-1.0, 1.0, 1.0), lay); vec3 t = abs(wn.x) > abs(wn.z) ? vec3(0.0, 0.0, 1.0) : vec3(1.0, 0.0, 0.0);
		vec3 w_n = normalize(up_n + (t * rn.x + vec3(0.0, 1.0, 0.0) * rn.y) * 1.1);
		c = mix(c, rc, rock); vn = normalize(mix(vn, (VIEW_MATRIX * vec4(w_n, 0.0)).xyz, rock)); r = mix(r, 0.9, rock);
	}
	NORMAL = vn; ALBEDO = clamp(c, 0.0, 0.9); ROUGHNESS = r; SPECULAR = mix(0.15, 0.5, sandy * smoothstep(0.4, 0.8, wet));
}
