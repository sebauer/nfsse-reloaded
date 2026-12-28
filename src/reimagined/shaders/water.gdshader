shader_type spatial;
// Reimagined: the sea, a level mesh cut from the terrain's own triangles. COLOR.r = sqrt(depth / 16 m), COLOR.g = distance
// from the shore / 80 m, COLOR.b = how near the ground is to the surface (the shore itself).
uniform sampler2D noise_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 deep : source_color;
uniform vec3 mid : source_color;
uniform vec3 shallow : source_color;
uniform vec3 horizon : source_color;
uniform float foam = 0.8;
uniform vec3 sun_dir = vec3(0.0, 1.0, 0.0);
varying vec3 wp;
void vertex() { wp = VERTEX; }
vec2 slope(vec2 p, float size, vec2 flow, float e) {         // the slope of a moving height field
	vec2 q = p / size + flow * TIME; float h = texture(noise_tex, q).r;
	return vec2(texture(noise_tex, q + vec2(e, 0.0)).r - h, texture(noise_tex, q + vec2(0.0, e)).r - h) / e / size;
}
void fragment() {
	float dist = length(VERTEX); vec2 p = wp.xz;
	vec3 a = texture(noise_tex, p / 13.0 + vec2(0.024, 0.015) * TIME).rgb, b = texture(noise_tex, p / 47.0 - vec2(0.008, 0.012) * TIME).rgb, c = texture(noise_tex, p / 330.0 + vec2(0.0012, 0.0007) * TIME).rgb;
	float depth = COLOR.r * COLOR.r * 16.0, d = COLOR.g * 80.0;
	// colour: sand shining through at the edge, then green-blue, then the deep's blue; weed and sand bars break it up
	float dd = depth + (c.r - 0.5) * 2.4 + (b.g - 0.5) * 0.8;
	vec3 col = mix(shallow, mid, 1.0 - exp(-max(dd, 0.0) * 0.55)); col = mix(col, deep, smoothstep(2.5, 11.0, dd + (c.g - 0.5) * 6.0));
	col = mix(vec3(0.42, 0.34, 0.22), col, smoothstep(0.0, 0.55, depth)); col *= 0.88 + 0.36 * c.b * b.r;
	// breakers: lines that run in, crisp in front, dissolving into lace behind
	float ph = d * 0.30 + TIME * 0.42 + (b.g - 0.5) * 5.5 + (c.b - 0.5) * 9.0; float w = fract(ph / TAU);
	float lace = smoothstep(0.46, 0.60, a.g * 0.6 + b.b * 0.4), zone = smoothstep(34.0, 14.0, d) * smoothstep(0.0, 1.2, d);
	float crest = smoothstep(0.80, 0.90, w) * (1.0 - smoothstep(0.985, 1.0, w)); float tail = smoothstep(0.35, 0.86, w) * lace * 0.75;
	float surf = max(crest, tail) * zone * smoothstep(0.30, 0.52, b.r + 0.12);
	float run = 0.5 + 0.5 * sin(TIME * 0.42 + (c.r - 0.5) * 12.0); float edge = smoothstep(0.62 - 0.18 * run, 0.80 - 0.10 * run, COLOR.b + (a.r - 0.5) * 0.30) * mix(0.55, 1.0, lace);
	float caps = smoothstep(0.66, 0.74, a.b * 0.55 + b.r * 0.45) * smoothstep(0.55, 0.70, c.b) * smoothstep(0.6, 1.0, COLOR.g) * (1.0 - smoothstep(600.0, 2200.0, dist));
	float f = clamp(max(max(surf, edge) * foam, caps * 0.5), 0.0, 1.0);
	col = mix(col, vec3(0.80, 0.83, 0.82), f);
	// waves: three moving layers; far away their slopes become roughness
	float near = 1.0 - smoothstep(60.0, 700.0, dist);
	vec2 sl = slope(p, 61.0, vec2(0.006, 0.004), 0.012) * 3.6 + slope(p, 17.0, vec2(-0.021, 0.017), 0.02) * 1.0 * mix(0.35, 1.0, near) + slope(p, 4.3, vec2(0.06, 0.05), 0.03) * 0.30 * near;
	sl *= smoothstep(0.05, 0.9, depth) * 0.75 + 0.25;
	vec3 nw = normalize(vec3(-sl.x, 1.0, -sl.y));
	vec3 V = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz); nw = normalize(nw + V * max(0.03 - dot(nw, V), 0.0));       // no slope that turns away from the eye
	NORMAL = normalize((VIEW_MATRIX * vec4(nw, 0.0)).xyz);
	ALBEDO = col * 0.9; ROUGHNESS = mix(mix(0.07, 0.26, smoothstep(80.0, 2500.0, dist)), 0.85, f); SPECULAR = 0.5 * (1.0 - f);
	// light through the crests, and the sky's colour towards the horizon
	float h = smoothstep(4500.0, 13500.0, dist) * 0.92;
	EMISSION = horizon * h; ALBEDO *= 1.0 - h; SPECULAR *= 1.0 - h;
}
