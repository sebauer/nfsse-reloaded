shader_type spatial;
// Reimagined: the road from wall to wall. UV = metres right of the node line, metres along the course; UV2 = the asphalt's
// right and left edge; COLOR.rgb = the ground beside the road (linear), COLOR.a x 3 = what lies between the asphalt and
// the wall: 0 pavement (gutter, flush kerb, slabs), 1 gravel running into the ground, 2 sand, 3 needles and grass.
// The asphalt takes the sheen, the tag and the headlights of every road (TrackMaterial.with_road defines ROAD_LIT).
uniform sampler2D noise_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D road_diff : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D road_nor : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D road_arm : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D slab_diff : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D slab_nor : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D sand_diff : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D sand_nor : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grit_diff : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grit_nor : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D mat_diff : source_color, filter_linear_mipmap_anisotropic, repeat_enable;         // dry grass from above, its alpha = how closed it is
uniform sampler2D mat_nor : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D conc_diff : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D lid_diff : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D grate_diff : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec3 gi_rest = vec3(0.0);       // SDFGI only (sdfgi.gd _apply_rest): the weak light the surface gives off in its voxels, never drawn
uniform vec3 road_mean;
uniform vec3 slab_mean;
uniform vec3 sand_mean;
uniform vec3 grit_mean;
uniform vec3 conc_mean;
uniform vec3 mat_mean;
uniform vec3 asphalt = vec3(0.138, 0.135, 0.131);       // linear
uniform vec3 paint = vec3(0.66, 0.65, 0.61);
uniform vec3 yellow = vec3(0.62, 0.36, 0.045);
uniform vec3 slab = vec3(0.325, 0.305, 0.268);
uniform vec3 kerb = vec3(0.34, 0.33, 0.305);
uniform vec3 sand = vec3(0.60, 0.46, 0.29);
uniform vec3 needles = vec3(0.115, 0.085, 0.052);
uniform float crossings[8];                                // zebra crossings (m along the course; < -1e5 = none)
uniform float mouths[8];                                   // side streets that open into the road on its left (the same)

varying flat vec2 next;                                    // the crossing and the mouth nearest to this piece (m along)
void vertex() {
	next = vec2(-1e6);
	for (int i = 0; i < 8; i++) {
		if (abs(UV.y - crossings[i]) < abs(UV.y - next.x)) next.x = crossings[i];
		if (abs(UV.y - mouths[i]) < abs(UV.y - next.y)) next.y = mouths[i];
	}
}

float band(float x, float c, float half_w, float w) { return clamp((half_w - abs(x - c)) / w + 0.5, 0.0, 1.0) * clamp(2.0 * half_w / w, 0.0, 1.0); }
float hash(vec2 p) { return fract(sin(dot(p, vec2(41.3, 289.1))) * 17351.7); }

void fragment() {
	float x = UV.x, s = UV.y, vr = UV2.x, vl = UV2.y; vec2 p = vec2(x, s);
	float wx = max(fwidth(x), 1e-3), ws = max(fwidth(s), 1e-3);
	vec3 n = texture(noise_tex, p / 3.1).rgb, m = texture(noise_tex, p / 37.0).rgb, f = texture(noise_tex, p / 0.83).rgb, l = texture(noise_tex, vec2(x / 2.3, s / 61.0)).rgb;
	float kind = COLOR.a * 3.0;
	float pave = 1.0 - smoothstep(0.3, 0.7, kind);
	float is_sand = smoothstep(1.3, 1.7, kind) * (1.0 - smoothstep(2.3, 2.7, kind)), is_wood = smoothstep(2.3, 2.7, kind);
	float d = x > 0.0 ? x - vr : -x - vl;                       // m beyond the asphalt's edge (negative: on it)
	vec3 bump = vec3(0.0, 0.0, 1.0); float rough = 0.95, spec = 0.2;
	vec3 side, side_b = vec3(0.0, 0.0, 1.0);
	// --- beside the asphalt ---
	if (pave < 0.999) {
		// decomposed granite: two lays, tyres have pressed a darker track, loose stones lie at the asphalt; from the middle on dry grass creeps in
		float two = smoothstep(0.40, 0.60, n.g * 0.6 + m.r * 0.4);
		vec3 gt = mix(texture(grit_diff, p / 1.9).rgb, texture(grit_diff, vec2(s, -x) / 2.7 + 0.4).rgb, two) / grit_mean, st = texture(sand_diff, p / 2.7).rgb / sand_mean;
		vec3 dust = mix(vec3(0.235, 0.195, 0.150), COLOR.rgb * 0.62, 0.35);
		side = dust * gt * (0.70 + 0.30 * n.r + 0.30 * m.g);
		side *= 1.0 - 0.26 * smoothstep(0.45, 0.75, l.r * 0.7 + 0.3 * n.b) * smoothstep(0.1, 0.6, d) * (1.0 - smoothstep(1.6, 2.6, d));                  // where cars pull over
		side = mix(side, vec3(0.20, 0.185, 0.165) * mix(vec3(1.0), gt, 0.9) * (0.8 + 0.5 * f.g), 0.75 * (1.0 - smoothstep(0.0, 0.75, d + (f.b - 0.5) * 0.9 + (n.b - 0.5) * 0.6)));       // crumbs of the asphalt
		vec4 mt = mix(texture(mat_diff, p / 2.4), texture(mat_diff, vec2(-s, x) / 3.1 + 0.3), two);
		float turf = smoothstep(0.42, 0.66, mt.a * 0.35 + 0.42 * smoothstep(1.0, 3.6, d) + (n.b - 0.5) * 0.55 + (m.b - 0.5) * 0.5 + 0.10) * (1.0 - is_sand) * (1.0 - is_wood);
		vec3 g = COLOR.rgb * mt.rgb / mat_mean * (0.50 + 0.28 * n.r + 0.26 * m.g); side = mix(side, g, turf);
		side = mix(side, mix(sand * st * (0.9 + 0.2 * n.g), g, smoothstep(1.2, 3.0, d)), is_sand);
		side = mix(side, mix(needles * gt * (0.7 + 0.6 * n.g), g, smoothstep(0.8, 2.6, d + (n.b - 0.5) * 2.0)), is_wood);
		side_b = mix(mix(texture(grit_nor, p / 1.9).xyz, texture(mat_nor, p / 2.4).xyz, turf), texture(sand_nor, p / 2.7).xyz, is_sand) * 2.0 - 1.0;
	}
	if (pave > 0.001) {
		vec2 q = p / 2.4; vec3 sl = texture(slab_diff, q).rgb / slab_mean; vec2 cell = floor(q * 4.0);
		vec3 pv = slab * mix(vec3(dot(sl, vec3(0.33))), sl, 0.45) * (0.90 + 0.18 * hash(cell)) * (0.86 + 0.24 * m.r);
		pv *= 1.0 - 0.22 * smoothstep(0.55, 0.8, n.g * 0.5 + m.g * 0.5);                                         // trodden dirt
		vec3 co = texture(conc_diff, p / 1.7).rgb / conc_mean; co = mix(vec3(dot(co, vec3(0.33))), co, 0.4);
		vec3 ks = kerb * co * (1.0 - 0.45 * band(mod(s, 1.0), 0.0, 0.006, ws) - 0.45 * band(mod(s, 1.0), 1.0, 0.006, ws)) * (0.93 + 0.14 * hash(vec2(floor(s), sign(x))));
		vec3 gu = kerb * 0.62 * co * (1.0 - 0.3 * band(mod(s, 3.0), 0.0, 0.007, ws)) * (0.72 + 0.4 * l.r);              // the gutter: washed and stained
		pv = mix(pv, ks, band(d, 0.52, 0.15, wx)); pv *= 1.0 - 0.55 * band(d, 0.675, 0.008, wx);
		pv = mix(pv, gu, 1.0 - smoothstep(-wx, wx, d - 0.36)); pv *= 1.0 - 0.6 * band(d, 0.362, 0.010, wx);               // the shadow line at the kerb
		pv = mix(pv, vec3(0.34, 0.28, 0.19) * (0.8 + 0.4 * f.r), 0.55 * smoothstep(0.52, 0.72, l.g + 0.18 * (f.g - 0.5)) * band(d, 0.28, 0.16, 0.12));      // blown sand in the gutter
		vec3 sb = texture(slab_nor, q).xyz * 2.0 - 1.0; sb.xy *= smoothstep(0.66, 0.70, d);
		{                                                                    // drains
			vec2 g2 = vec2(d - 0.17, mod(s, 23.0) - 11.0) / vec2(0.42, 0.62) + 0.5;
			if (all(greaterThan(g2, vec2(0.0))) && all(lessThan(g2, vec2(1.0)))) { vec4 gr = texture(grate_diff, 0.16 + 0.68 * g2); pv = mix(pv, gr.rgb * 0.55, gr.a); }
		}
		side = mix(side, pv, pave); side_b = mix(side_b, sb, pave);
	}
	// the mouth of a side street: asphalt with rounded corners through the pavement
	float mouth = 0.0;
	if (x < 0.0 && abs(s - next.y) < 8.0) { float q = 1.0 - clamp(d / 3.2, 0.0, 1.0); mouth = clamp((3.9 + 3.2 * (1.0 - sqrt(max(1.0 - q * q, 0.0))) - abs(s - next.y)) / ws + 0.5, 0.0, 1.0); }
	// --- the asphalt ---
	float town = smoothstep(7.5, 9.5, vr);
	vec3 t1 = texture(road_diff, p / 2.1).rgb, t2 = texture(road_diff, vec2(s, -x) / 7.9 + 0.31).rgb;
	float grain = dot(t1, vec3(0.333)) / dot(road_mean, vec3(0.333)); float grain2 = dot(t2, vec3(0.333)) / dot(road_mean, vec3(0.333));
	float lw = mix(3.6, vr * 0.5, step(7.0, vr)); float lane = x < 0.0 ? min(-x, 99.0) : mod(x, lw); float lm = x < 0.0 ? vl * 0.5 : lw * 0.5;       // m into the lane, its middle
	float tracks = exp(-pow((abs(lane - lm) - 0.80) / 0.34, 2.0)), oil = exp(-pow((lane - lm) / 0.42, 2.0));
	vec3 col = asphalt * mix(1.0, grain, 0.85) * mix(1.0, grain2, 0.35) * (0.80 + 0.22 * n.r + 0.26 * m.b);
	col *= 1.0 - 0.24 * tracks * (0.4 + l.b) - 0.16 * oil * (0.35 + 0.9 * l.g);
	rough = 0.88 - 0.10 * tracks * (0.4 + l.b) - 0.06 * oil; spec = 0.38;
	bump = texture(road_nor, p / 2.1).xyz * 2.0 - 1.0; bump.xy *= 1.0 - 0.45 * tracks;
	// repairs: rectangles of younger asphalt, their edges sealed
	vec2 c = vec2(floor(x / lw), floor(s / 29.0)); float h1 = hash(c), h2 = hash(c + 7.7), h3 = hash(c + 3.3);
	if (h1 < mix(0.10, 0.34, town)) {
		vec2 half_p = vec2(mix(0.35, 0.5, h2) * lw * 0.92, mix(1.2, 7.0, h3)), o = vec2((c.x + 0.5) * lw, (c.y + 0.5) * 29.0 + (h2 - 0.5) * 12.0);
		vec2 e = abs(p - o) - half_p + (n.rg - 0.5) * 0.05; float in_p = clamp(-max(e.x / wx, e.y / ws) + 0.5, 0.0, 1.0);
		float rim = clamp(1.0 - abs(max(e.x, e.y)) / 0.03, 0.0, 1.0) * clamp(0.05 / max(wx, ws * 0.3), 0.0, 1.0);
		col = mix(col, col * mix(0.72, 0.86, h3) * vec3(0.98, 0.99, 1.02), in_p); col = mix(col, vec3(0.030), rim * 0.8); rough = mix(rough, 0.55, rim * 0.6);
	}
	// joints between the lanes of the paver, sealed cracks that wander
	float seam = band(lane + (l.r - 0.5) * 0.06, 0.02, 0.012, wx) * step(-vl + 0.4, x) * step(x, vr - 0.5); col = mix(col, vec3(0.035), seam * 0.75);
	float cr = abs(texture(noise_tex, p / vec2(19.0, 27.0) + 0.17).g - 0.5), cw = max(fwidth(cr), 1e-4);
	float crack = clamp((0.0016 - cr) / cw + 0.5, 0.0, 1.0) * clamp(0.0032 / cw, 0.0, 1.0) * smoothstep(0.50, 0.60, m.r); col = mix(col, vec3(0.028), crack * 0.85); rough = mix(rough, 0.45, crack * 0.6);
	col = mix(col, vec3(0.26, 0.225, 0.165), 0.42 * smoothstep(1.1, 0.1, -d + (n.b - 0.5) * 0.8) * (0.4 + l.g) * (1.0 - mouth));                     // dust along the edge
	// manhole lids
	vec2 mc = vec2(step(0.0, x), floor(s / 53.0)); float h4 = hash(mc + 11.0); vec2 ml = vec2(x - (mc.x > 0.5 ? mix(2.2, vr - 2.4, h4) : -vl * 0.55), mod(s, 53.0) - 20.0 - 14.0 * h4) / 0.86 + 0.5;
	if (town > 0.5 && h4 > 0.25 && all(greaterThan(ml, vec2(0.0))) && all(lessThan(ml, vec2(1.0)))) {
		vec4 lid = texture(lid_diff, ml); col = mix(col, lid.rgb * vec3(0.42, 0.43, 0.46), lid.a); rough = mix(rough, 0.55, lid.a); bump.xy *= 1.0 - lid.a;
	}
	// markings: thick paint that has gone from the tops of the stones
	float dash = band(mod(s, 9.0), 1.6, 1.6, ws), long_dash = band(mod(s + 4.0, 12.0), 2.0, 2.0, ws);
	float stay = smoothstep(0.10, 0.50, n.b * 0.55 + m.g * 0.30 + 0.30 * f.g + 0.10 - 0.22 * (grain - 1.0) - 0.10 * tracks);
	float centre = mix(band(x, 0.0, 0.07, wx) * dash, band(abs(x), 0.15, 0.06, wx), town);
	float white = max(band(x, vr * 0.5, 0.065, wx) * long_dash * town, band(d, -0.42, 0.07, wx) * (1.0 - mouth));
	{
		float q = s - next.x;
		if (abs(q) < 8.0) {
			float on = 1.0 - smoothstep(-ws, ws, abs(q) - 1.9); float stop = max(band(q, -4.6, 0.22, ws) * step(0.0, x), band(q, 4.6, 0.22, ws) * step(x, 0.0)) * step(-vl + 0.7, x) * step(x, vr - 0.7);
			white = max(white * step(4.4, abs(q)), max(band(mod(x + 40.0, 1.0), 0.5, 0.26, wx) * on * step(d, -0.55), stop)); centre *= step(4.4, abs(q));
		}
	}
	col = mix(col, yellow * (0.80 + 0.25 * grain), centre * stay * 0.92); col = mix(col, paint * (0.76 + 0.22 * grain) * (0.9 + 0.12 * n.g), white * stay * 0.94);
	float pt = max(centre, white) * stay; rough = mix(rough, 0.62, pt); bump.xy *= 1.0 - 0.6 * pt;
	if (PROJECTION_MATRIX[3][3] > 0.5) EMISSION = gi_rest;
	// --- together ---
	float ragged = ((n.g - 0.5) * 0.22 + (f.g - 0.5) * 0.14 + (texture(noise_tex, p / 0.23).r - 0.5) * 0.07) * (1.0 - pave) + (f.r - 0.5) * 0.03;
	float on = clamp((-d + ragged) / max(wx, 0.03) + 0.5, 0.0, 1.0); on = max(on, mouth);
	ALBEDO = mix(side, col, on); ROUGHNESS = mix(0.92, rough, on); SPECULAR = mix(0.22, spec, on);
#ifdef ROAD_LIT
	{
		// the shared road (TrackMaterial ROAD_*): its grain is the asphalt's own roughness map; what is smoother in the old numbers (wheel tracks, seals, paint, lids) is a little smoother here
		plain = vec2(SPECULAR, ROUGHNESS); float other = min(ROUGHNESS, 0.95); vec3 world_p = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
		rough = texture(road_arm, p / 2.1).g - 0.10 * (0.86 - rough);
ROAD_OWN
		road_s *= on; if (on < 0.5) ROUGHNESS = other; SPECULAR *= 1.0 - road_s;           // (the sky lies on the asphalt by the reflection pass)
	}
#endif
	vec3 b = mix(side_b, bump, on); float far = clamp(1.0 - max(wx, ws * 0.25) * 6.0, 0.0, 1.0);
	vec3 dp1 = dFdx(VERTEX), dp2 = dFdy(VERTEX); vec2 du1 = dFdx(UV), du2 = dFdy(UV);
	vec3 p2 = cross(dp2, NORMAL), p1 = cross(NORMAL, dp1); float sg = sign(dot(NORMAL, cross(dp1, dp2)));
	vec3 T = p2 * du1.x + p1 * du2.x, B = p2 * du1.y + p1 * du2.y; float inv = sg / sqrt(max(max(dot(T, T), dot(B, B)), 1e-20));
	NORMAL = normalize(NORMAL * max(b.z, 0.2) + (T * b.x - B * b.y) * inv * 0.9 * far);
}
