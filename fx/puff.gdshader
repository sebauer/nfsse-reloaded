// Drawing of particles.gd's puffs: a camera-facing quad (turned by CUSTOM.x) showing a frame-blended flipbook of a
// baked smoke simulation (tools/bake_smoke.py) with SIX-WAY LIGHTING: sixway_a = light from the right, top, behind +
// alpha, sixway_b = from the left, bottom, front (the quad's frame; light values gamma 2 encoded).
// UNSHADED, lit here (Godot's per-pixel light loop and shadow lookup cost about 85 % of the smoke's GPU time, measured
// 2026-12-13): the sun (sun_dir, sun_light, set by particles.gd every frame from the scene's DirectionalLight3D) is
// mixed from the three maps facing it (weights = the squared components of its direction in the quad frame, once per
// quad in vertex()), times the puff's sun visibility (COLOR.r: 0 in a tunnel, set per car at the emission; no shadow
// map); the sky ambient (ambient, the environment's colour x energy) from the maps facing world up (sky.y) and down
// (sky.x). Point and spot lights are ignored (they added only 3 % before). On top: the erosion over the life (the
// noise eats the puff from its thin parts inwards: alpha where density x noise is above a threshold rising with the
// age), a fade in at birth and out at the end, soft against the scene (depth fade), faded near the camera (per quad;
// a quad nearer than near_fade.x is collapsed, no pixels; near_size moves the fade out by that share of the quad side,
// so a big puff is gone before it wraps the camera). Fogged by Godot.
// Per material (particles.gd FX): aspect stretches the quad across / along the screen after its turn (dust: a flat,
// wide veil; 1, 1 = round), contrast mixes the six-way light with a flat level (flat_light; 1 = as baked, 0 = the same
// light from every side: fine dust scatters light and has almost no dark side), sky the ambient on the side facing
// down / up.
// SOFT MODE (soft_mode, dust): instead of the flipbook a soft round body (no hard rim) x soft_tex, a high-resolution,
// low-frequency seamless noise (particles.gd _dust_texture; large soft shapes, no billows), scrolled per puff, with a
// touch of fine grain from noise_tex's detail channel; eroded the same way with a wide edge (soft_edge_w); lit flat
// (no six-way maps) with a gentle shading along world up (soft_shade).
// tint: the effect's colour (per material). COLOR: r sun visibility, a peak opacity. CUSTOM: x angle, y age 0 ... 1,
// z seed. docs/GRAPHICS.md "Particle effects".
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded;

uniform sampler2D sixway_a : filter_linear_mipmap, repeat_disable;
uniform sampler2D sixway_b : filter_linear_mipmap, repeat_disable;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
uniform vec3 tint = vec3(0.8);     // linear albedo of the effect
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
uniform float near_size = 0.0;     // the camera fade starts this x the quad side further out (big dust puffs)
uniform float sun_gain = 1.0;
uniform vec2 sky = vec2(0.45, 1.0);
uniform vec2 aspect = vec2(1.0, 1.0);    // quad width, height x this (after the turn, screen aligned)
uniform float contrast = 1.0;           // six-way light: 1 as baked, 0 flat_light from every side
uniform float flat_light = 0.6;         // the flat level (light per unit of coverage, as the maps)
uniform float vary = 0.06;
uniform vec3 sun_dir = vec3(0.0, 1.0, 0.0);   // world, towards the sun
uniform vec3 sun_light = vec3(1.0);           // linear colour x energy
uniform vec3 ambient = vec3(0.3);             // linear colour x energy
uniform bool soft_mode = false;               // dust: the soft noise body instead of the flipbook
uniform sampler2D soft_tex : filter_linear_mipmap, repeat_enable;
uniform float soft_scale = 0.45;              // soft_tex repeats per quad side
uniform vec2 soft_mod = vec2(0.35, 1.45);     // body x mix(x, y, noise)
uniform float soft_edge_w = 0.35;             // width of the eroded edge in soft mode
uniform float soft_fine = 0.12;               // fine grain (x 1 +- this)
uniform float soft_shade = 0.12;              // light x 1 +- this from the bottom to the top of the puff

varying float v_life;
varying float v_seed;
varying float v_near;
varying vec3 v_sun;      // the sun's direction in the quad frame (x right, y up, z towards the camera)
varying vec3 v_up;       // world up in the quad frame

void vertex() {
	mat4 w = mat4(normalize(INV_VIEW_MATRIX[0]), normalize(INV_VIEW_MATRIX[1]), normalize(INV_VIEW_MATRIX[2]), MODEL_MATRIX[3]);
	float an = INSTANCE_CUSTOM.x;
	w = w * mat4(vec4(aspect.x, 0.0, 0.0, 0.0), vec4(0.0, aspect.y, 0.0, 0.0), vec4(0.0, 0.0, 1.0, 0.0), vec4(0.0, 0.0, 0.0, 1.0))
			* mat4(vec4(cos(an), -sin(an), 0.0, 0.0), vec4(sin(an), cos(an), 0.0, 0.0), vec4(0.0, 0.0, 1.0, 0.0), vec4(0.0, 0.0, 0.0, 1.0));
	float sc = length(MODEL_MATRIX[0].xyz);
	// the quad lies parallel to the view plane: every pixel has the depth of its centre
	float dist = -(VIEW_MATRIX * vec4(MODEL_MATRIX[3].xyz, 1.0)).z;
	v_near = smoothstep(near_fade.x, near_fade.y, dist - near_size * sc);
	if (v_near <= 0.0) {
		sc = 0.0;      // fully faded: no pixels
	}
	MODELVIEW_MATRIX = VIEW_MATRIX * w * mat4(vec4(sc, 0.0, 0.0, 0.0), vec4(0.0, sc, 0.0, 0.0), vec4(0.0, 0.0, sc, 0.0), vec4(0.0, 0.0, 0.0, 1.0));
	MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
	v_life = clamp(INSTANCE_CUSTOM.y, 0.0, 1.0);
	v_seed = INSTANCE_CUSTOM.z;
	vec3 qx = normalize((VIEW_MATRIX * w * vec4(1.0, 0.0, 0.0, 0.0)).xyz);
	vec3 qy = normalize((VIEW_MATRIX * w * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
	vec3 l = (VIEW_MATRIX * vec4(sun_dir, 0.0)).xyz;
	v_sun = vec3(dot(l, qx), dot(l, qy), l.z);
	vec3 u = (VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz;
	v_up = vec3(dot(u, qx), dot(u, qy), u.z);
}

vec2 cell_uv(float f, vec2 uv) {
	vec2 c = vec2(mod(f, flip_grid.x), floor(f / flip_grid.x));
	return (c + clamp(uv, vec2(0.002), vec2(0.998))) / flip_grid;
}

// light from direction d (quad frame: x right, y up, z towards the camera) through the six maps (squared: gamma 2)
float sixway(vec3 d, vec3 pos, vec3 neg) {
	vec3 q = d * d;
	return q.x * (d.x > 0.0 ? pos.x : neg.x) + q.y * (d.y > 0.0 ? pos.y : neg.y)
			+ q.z * (d.z > 0.0 ? neg.z : pos.z);
}

// Soft mode: [density 0 ... 1 with the erosion applied (alpha before the fades), shading factor].
vec2 soft_puff(vec2 uv) {
	vec2 c = uv - 0.5;
	float r2 = dot(c, c) * 4.0;                      // 0 at the centre, 1 at the inscribed circle
	float body = pow(clamp(1.0 - r2, 0.0, 1.0), 1.6);  // round, falls softly to 0 at the edge
	vec2 o = vec2(v_seed * 13.7, v_seed * 5.3);
	float t = v_life * swirl;
	float n = texture(soft_tex, uv * soft_scale + o + vec2(t, -0.6 * t)).r;
	float fine = texture(noise_tex, uv * 2.2 + o.yx * 1.9 + vec2(-0.8 * t, 0.5 * t)).g;
	float dens = body * mix(soft_mod.x, soft_mod.y, n) * (1.0 + soft_fine * (2.0 * fine - 1.0));
	float thr = mix(erode.x, erode.y, pow(v_life, erode_pow));
	float al = smoothstep(thr, thr + soft_edge_w, dens) * clamp(body * 2.0, 0.0, 1.0);
	// up in the quad's frame (v_up.xy); uv.y runs downwards
	vec2 up2 = v_up.xy / max(length(v_up.xy), 1e-4);
	float h = clamp(dot(vec2(c.x, -c.y), up2) * 2.0, -1.0, 1.0);
	return vec2(al, 1.0 + soft_shade * h);
}

void fragment() {
	vec2 uv = UV;
	float dz = textureLod(depth_tex, SCREEN_UV, 0.0).r;
	vec4 vp = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, dz, 1.0);
	vp.xyz /= vp.w;
	float scene = clamp(1.0 - smoothstep(vp.z + soft_edge, vp.z, VERTEX.z), 0.0, 1.0) * v_near;
	float vb = 1.0 + vary * (2.0 * fract(v_seed * 31.7) - 1.0);
	vec3 alb = clamp(tint * vb, vec3(0.0), vec3(1.0));
	float life_fade = smoothstep(0.0, fade_in, v_life) * (1.0 - smoothstep(1.0 - fade_out, 1.0, v_life));
	if (soft_mode) {
		vec2 sp = soft_puff(uv);
		ALPHA = clamp(sp.x * life_fade * scene * COLOR.a, 0.0, 1.0);
		vec3 lit = sun_light * (flat_light * sun_gain * COLOR.r) + ambient * clamp(mix(sky.x, sky.y, flat_light), 0.0, 1.0);
		ALBEDO = alb * lit * sp.y;
	} else {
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
		al *= life_fade;
		// soft against the scene, faded near the camera
		al *= scene;
		ALPHA = clamp(al * COLOR.a, 0.0, 1.0);
		vec3 pos = a.rgb * a.rgb;
		vec3 neg = b.rgb * b.rgb;
		vec3 light = sun_light * (mix(flat_light, sixway(v_sun, pos, neg), contrast) * sun_gain * COLOR.r)
				+ ambient * clamp(mix(sky.x, sky.y, mix(flat_light, sixway(v_up, pos, neg), contrast)), 0.0, 1.0);
		ALBEDO = alb * light;
	}
}
