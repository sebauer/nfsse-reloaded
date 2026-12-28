shader_type spatial;
// Reimagined: everything built that has a material (data/reimagined/surfaces.json). UV = metres on the surface, COLOR.rgb = colour
// (linear), COLOR.a = occlusion (0 open ... 1 shut in). The mesh has no tangents: the normal map's frame comes from the uv.
render_mode cull_disabled;
#ifdef FADED
#include "res://src/reimagined/shaders/fade.gdshaderinc"
#endif
uniform sampler2D diff : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D nor : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D arm : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D noise_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 mean = vec3(0.5);
uniform float size = 2.0;
uniform float tinted = 1.0;
uniform float bump = 1.0;
uniform float dirt = 0.4;
uniform sampler2D grime_diff : source_color, filter_linear_mipmap_anisotropic, repeat_enable;     // stained concrete: the pattern of the dirt
uniform float mix_big = 0.0;
uniform float rough = 1.0;
uniform float spec = 0.4;
uniform float through = 0.0;
uniform float ao_map = 1.0;
uniform float spots = 0.0;             // stains and old chewing gum on pavements
uniform float twice = 0.0;             // the colour is a factor stored at half its value (plants' bark)
uniform vec3 gi_rest = vec3(0.0);       // SDFGI only (sdfgi.gd _apply_rest): the weak light the surface gives off in its voxels, never drawn
uniform vec2 joints = vec2(0.0);       // m between joints cut into the surface along u and v (0 = none)
varying vec3 wp;
varying vec3 wn;
void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; wn = normalize(mat3(MODEL_MATRIX) * NORMAL);
#ifdef FADED
	share = share_at(MODEL_MATRIX[3].xyz, CAMERA_POSITION_WORLD, PROJECTION_MATRIX[3][3]); if (share.x <= 0.0 || share.y >= 1.0) VERTEX = vec3(0.0);
#endif
}

float line(float x, float every, float w) {               // 1 in a joint of 9 mm, fading out where it gets too fine
	float d = abs(fract(x / every + 0.5) - 0.5) * every;
	return clamp((0.0045 + w * 0.5 - d) / w, 0.0, 1.0) * clamp(0.009 / w, 0.0, 1.0);
}
void fragment() {
#ifdef FADED
	if (faded_out(FRAGCOORD.xy, share)) discard;
#endif
	vec2 uv = UV / size;
	vec3 d = texture(diff, uv).rgb, a = texture(arm, uv).rgb, t = texture(nor, uv).xyz * 2.0 - 1.0;
	if (mix_big > 0.0) {                                    // a second lay, turned and larger: no visible repetition
		vec3 e = texture(diff, vec2(uv.y, -uv.x) * 0.237 + vec2(0.37, 0.11)).rgb;
		d *= mix(vec3(1.0), clamp(e / mean, 0.4, 1.8), mix_big);
	}
	vec3 own = COLOR.rgb * (1.0 + twice);
	vec3 col = mix(d, d / mean, tinted) * own;
	vec3 n1 = vec3(0.5), n2 = vec3(0.5); float blotch = 0.0;
	if (dirt > 0.0) {
	n1 = texture(noise_tex, (wp.xz + wp.yy * vec2(0.37, 0.61)) / 5.3).rgb; n2 = texture(noise_tex, (wp.xz + wp.yy * vec2(-0.5, 0.31)) / 31.0).rgb;
	// age: large soft blotches; on walls also streaks that ran down
	float up = abs(wn.y);
	blotch = smoothstep(0.40, 0.72, n1.r * 0.55 + n2.g * 0.45);
	float run = dot(wp.xz, normalize(vec2(-wn.z, wn.x) + 1e-4));
	float streak = smoothstep(0.52, 0.80, texture(noise_tex, vec2(run / 2.1, wp.y / 34.0)).b) * (1.0 - smoothstep(0.3, 0.6, up)) * smoothstep(0.35, 0.6, n2.r);
	col *= mix(vec3(1.0), vec3(0.70, 0.67, 0.62), dirt * clamp(blotch * 0.55 + streak * 0.55, 0.0, 1.0));
	col *= 1.0 + 0.10 * dirt * (n2.b - 0.5);
	// what rain and hands leave: stains of a real wall, thickest where the mesh says so (COLOR.a: foot, corners, under copings)
	vec2 gp = up > 0.6 ? wp.xz : vec2(run, -wp.y); vec3 gr = mix(texture(grime_diff, gp / 3.7).rgb, texture(grime_diff, gp.yx / vec2(-5.3, 5.3) + 0.4).rgb, smoothstep(0.42, 0.58, n1.b));
	float st = clamp(dot(gr, vec3(0.333)) / 0.23, 0.0, 1.35), wall = 1.0 - smoothstep(0.3, 0.6, up); float shut = clamp(COLOR.a, 0.0, 1.0);
	col *= mix(1.0, 0.45 + 0.55 * st, dirt * (0.55 + 0.45 * wall)); col = mix(col, col * vec3(0.52, 0.47, 0.41), clamp(shut * 1.3 - 0.25 * st + 0.10, 0.0, 1.0) * step(0.02, shut) * wall * min(dirt * 1.5, 1.0));
	}
	if (spots > 0.0) {
		vec3 n3 = texture(noise_tex, wp.xz / 1.35).rgb; col *= 1.0 - spots * (0.30 * smoothstep(0.66, 0.72, n3.g) + 0.22 * smoothstep(0.60, 0.80, n3.r * 0.5 + n1.b * 0.5) + 0.18 * smoothstep(0.55, 0.75, n2.r));
	}
	float j = 0.0;
	if (joints.x > 0.0) j = line(UV.x + (joints.y > 0.0 ? 0.5 * joints.x * mod(floor(UV.y / joints.y + 0.5), 2.0) : 0.0), joints.x, max(fwidth(UV.x), 0.004));
	if (joints.y > 0.0) j = max(j, line(UV.y, joints.y, max(fwidth(UV.y), 0.004)));
	col *= 1.0 - 0.45 * j;
	// the normal map in the frame of the uv
	vec3 dp1 = dFdx(VERTEX), dp2 = dFdy(VERTEX); vec2 du1 = dFdx(UV), du2 = dFdy(UV);
	vec3 p2 = cross(dp2, NORMAL), p1 = cross(NORMAL, dp1); float s = sign(dot(NORMAL, cross(dp1, dp2)));
	vec3 T = p2 * du1.x + p1 * du2.x, B = p2 * du1.y + p1 * du2.y;
	float inv = s / sqrt(max(max(dot(T, T), dot(B, B)), 1e-20));
	NORMAL = normalize(NORMAL * max(t.z, 0.2) + (T * t.x - B * t.y) * inv * bump);
	float occ = clamp(COLOR.a, 0.0, 1.0);
	ALBEDO = clamp(col, 0.0, 0.92) * (1.0 - 0.35 * occ);
	ROUGHNESS = clamp(a.g * rough + 0.08 * blotch * dirt, 0.05, 0.95); SPECULAR = spec * (1.0 - 0.6 * occ);
	AO = mix(1.0, a.r, ao_map) * (1.0 - 0.75 * occ); AO_LIGHT_AFFECT = 0.25;
	BACKLIGHT = col * through;
	if (PROJECTION_MATRIX[3][3] > 0.5) EMISSION = gi_rest;
}
