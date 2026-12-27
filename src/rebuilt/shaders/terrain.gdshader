shader_type spatial;
// Rebuilt: the land. COLOR.rgb = ground colour (linear), COLOR.a = how much of it is bare rock.
uniform sampler2D noise_tex : filter_linear_mipmap_anisotropic, repeat_enable;
varying vec3 wp;
varying vec3 wn;
void vertex() { wp = VERTEX; wn = NORMAL; }
void fragment() {
	float rock = smoothstep(0.30, 0.70, COLOR.a);
	vec3 a = texture(noise_tex, wp.xz / 9.0).rgb, b = texture(noise_tex, wp.xz / 71.0).rgb;
	vec3 c = COLOR.rgb * (0.80 + 0.22 * a.r + 0.20 * b.g);
	c = mix(c, c * vec3(0.74, 0.84, 0.66), smoothstep(0.52, 0.66, a.g * 0.5 + b.b * 0.5) * 0.7);          // darker, greener patches
	if (rock > 0.01) {
		// rock: the flat facets of the mesh, and layers that run level through the whole landscape
		vec3 fn = normalize(cross(dFdy(VERTEX), dFdx(VERTEX)));
		if (dot(fn, VIEW) < 0.0) fn = -fn;
		vec2 side = abs(wn.x) > abs(wn.z) ? wp.zy : wp.xy;
		vec3 q = texture(noise_tex, side / vec2(13.0, 5.0)).rgb, big = texture(noise_tex, side / vec2(90.0, 31.0)).rgb;
		float w = fwidth(wp.y);
		float y = wp.y + (big.r - 0.5) * 4.0;
		float layer = smoothstep(-0.35, 0.35, sin(y * 0.95)), fine = smoothstep(0.55, 0.9, sin(y * 3.1 + q.b * 1.4));
		layer = mix(layer, 0.5, smoothstep(0.8, 3.0, w)); fine = mix(fine, 0.2, smoothstep(0.2, 0.8, w));
		vec3 r = COLOR.rgb * mix(0.80, 1.12, layer) * (1.0 - 0.30 * fine) * (0.72 + 0.55 * q.r);
		c = mix(c, r, rock);
		NORMAL = normalize(mix(NORMAL, fn, rock * 0.8));
	}
	ALBEDO = c; ROUGHNESS = 0.95; SPECULAR = 0.15;
}
