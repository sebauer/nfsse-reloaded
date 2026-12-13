// Drawing of particles.gd's puffs: a camera-facing quad (turned by CUSTOM.x) showing a frame-blended flipbook of a
// baked smoke simulation (tools/bake_smoke.py) with SIX-WAY LIGHTING: sixway_a = light from the right, top, behind +
// alpha, sixway_b = from the left, bottom, front (the quad's frame; light values gamma 2 encoded). The sun is mixed
// from the three maps facing it (weights = the squared components of its direction in the quad frame); the sky
// ambient from the maps facing world up (sky.y) and down (sky.x), through AO. Point and spot lights add only
// point_gain of that (brake lights must not tint the smoke). On top: the erosion over the life (the noise eats the
// puff from its thin parts inwards: alpha where density x noise is above a threshold rising with the age), a fade in
// at birth and out at the end, soft against the scene (depth fade), faded near the camera (cockpit). Fogged by Godot.
// COLOR: rgb tint, a = peak opacity. CUSTOM: x angle, y age 0 ... 1, z seed. docs/GRAPHICS.md "Particle effects".
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, specular_disabled;

uniform sampler2D sixway_a : filter_linear_mipmap, repeat_disable;
uniform sampler2D sixway_b : filter_linear_mipmap, repeat_disable;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
uniform vec2 flip_grid = vec2(8.0, 8.0);
uniform vec2 flip_first = vec2(14.0, 22.0);  // random first frame in this range; then played to the last over the life
uniform float flip_end = 63.0;
uniform float fade_in = 0.04;      // share of the life
uniform float fade_out = 0.25;     // last share of the life: fades to 0
uniform vec2 erode = vec2(0.06, 0.62);
uniform float erode_pow = 1.4;
uniform float edge_soft = 0.2;
uniform vec2 noise_mod = vec2(0.55, 1.35);  // density x mix(x, y, noise) before the threshold
uniform float noise_scale = 0.75;
uniform float swirl = 0.25;        // noise scroll over a life
uniform float soft_edge = 0.4;
uniform vec2 near_fade = vec2(0.4, 2.5);
uniform float sun_gain = 1.0;
uniform float point_gain = 0.08;
uniform vec2 sky = vec2(0.45, 1.0);
uniform float vary = 0.06;

varying float v_life;
varying float v_seed;
varying vec3 v_qx;
varying vec3 v_qy;
varying vec3 v_pos;
varying vec3 v_neg;

void vertex() {
	mat4 w = mat4(normalize(INV_VIEW_MATRIX[0]), normalize(INV_VIEW_MATRIX[1]), normalize(INV_VIEW_MATRIX[2]), MODEL_MATRIX[3]);
	float an = INSTANCE_CUSTOM.x;
	w = w * mat4(vec4(cos(an), -sin(an), 0.0, 0.0), vec4(sin(an), cos(an), 0.0, 0.0), vec4(0.0, 0.0, 1.0, 0.0), vec4(0.0, 0.0, 0.0, 1.0));
	float sc = length(MODEL_MATRIX[0].xyz);
	MODELVIEW_MATRIX = VIEW_MATRIX * w * mat4(vec4(sc, 0.0, 0.0, 0.0), vec4(0.0, sc, 0.0, 0.0), vec4(0.0, 0.0, sc, 0.0), vec4(0.0, 0.0, 0.0, 1.0));
	MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
	v_life = clamp(INSTANCE_CUSTOM.y, 0.0, 1.0);
	v_seed = INSTANCE_CUSTOM.z;
	v_qx = normalize((MODELVIEW_MATRIX * vec4(1.0, 0.0, 0.0, 0.0)).xyz);
	v_qy = normalize((MODELVIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
}

vec2 cell_uv(float f, vec2 uv) {
	vec2 c = vec2(mod(f, flip_grid.x), floor(f / flip_grid.x));
	return (c + clamp(uv, vec2(0.002), vec2(0.998))) / flip_grid;
}

// light from direction d (quad frame: x right, y up, z towards the camera) through the six maps
float sixway(vec3 d) {
	vec3 q = d * d;
	return q.x * (d.x > 0.0 ? v_pos.x : v_neg.x) + q.y * (d.y > 0.0 ? v_pos.y : v_neg.y)
			+ q.z * (d.z > 0.0 ? v_neg.z : v_pos.z);
}

void fragment() {
	// UV.y runs down the quad; the flipbook frames are stored upright
	vec2 uv = vec2(UV.x, UV.y);
	float f0s = floor(mix(flip_first.x, flip_first.y + 0.999, v_seed));
	float f = f0s + v_life * (flip_end - f0s);
	float f0 = min(floor(f), flip_end);
	float f1 = min(f0 + 1.0, flip_end);
	float k = f - floor(f);
	vec4 a = mix(texture(sixway_a, cell_uv(f0, uv)), texture(sixway_a, cell_uv(f1, uv)), k);
	vec4 b = mix(texture(sixway_b, cell_uv(f0, uv)), texture(sixway_b, cell_uv(f1, uv)), k);
	// erosion (the noise eats the puff away over its life)
	vec2 o = vec2(v_seed * 13.7, v_seed * 5.3);
	float t = v_life * swirl;
	float n1 = texture(noise_tex, uv * noise_scale + o + vec2(t, -0.5 * t)).r;
	float n2 = texture(noise_tex, uv * noise_scale * 2.4 + o.yx * 1.7 + vec2(-1.2 * t, 0.8 * t)).g;
	float n = clamp(n1 * 0.68 + n2 * 0.32, 0.0, 1.0);
	float dens = a.a * mix(noise_mod.x, noise_mod.y, n);
	float thr = mix(erode.x, erode.y, pow(v_life, erode_pow));
	float al = smoothstep(thr, thr + edge_soft, dens) * clamp(a.a * 1.5, 0.0, 1.0);
	al *= smoothstep(0.0, fade_in, v_life) * (1.0 - smoothstep(1.0 - fade_out, 1.0, v_life));
	// soft against the scene, faded near the camera
	float dz = textureLod(depth_tex, SCREEN_UV, 0.0).r;
	vec4 vp = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, dz, 1.0);
	vp.xyz /= vp.w;
	al *= clamp(1.0 - smoothstep(vp.z + soft_edge, vp.z, VERTEX.z), 0.0, 1.0);
	al *= smoothstep(near_fade.x, near_fade.y, -VERTEX.z);
	ALPHA = clamp(al * COLOR.a, 0.0, 1.0);
	v_pos = a.rgb * a.rgb;
	v_neg = b.rgb * b.rgb;
	float vb = 1.0 + vary * (2.0 * fract(v_seed * 31.7) - 1.0);
	ALBEDO = clamp(COLOR.rgb * vb, vec3(0.0), vec3(1.0));
	NORMAL = vec3(0.0, 0.0, 1.0);
	ROUGHNESS = 1.0;
	// sky ambient: the maps lit from world up, darker from below
	vec3 u = (VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz;
	vec3 uq = vec3(dot(u, v_qx), dot(u, v_qy), u.z);
	AO = clamp(mix(sky.x, sky.y, sixway(uq)), 0.0, 1.0);
	AO_LIGHT_AFFECT = 0.0;
}

void light() {
	vec3 l = vec3(dot(LIGHT, v_qx), dot(LIGHT, v_qy), LIGHT.z);
	float g = LIGHT_IS_DIRECTIONAL ? sun_gain : point_gain;
	DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * (sixway(l) * g / PI);
}
