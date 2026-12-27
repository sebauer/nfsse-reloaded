shader_type sky;
// Rebuilt: a clear day. Three colours by elevation, a soft glow and disc of the sun, a few flat fair-weather clouds.
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform vec3 zenith : source_color;
uniform vec3 mid : source_color;
uniform vec3 horizon : source_color;
uniform float clouds = 0.4;
uniform vec3 sun_dir = vec3(0.0, 1.0, 0.0);
void sky() {
	vec3 e = EYEDIR; float y = max(e.y, 0.0);
	vec3 c = mix(horizon, mid, 1.0 - exp(-y * 7.0));
	c = mix(c, zenith, smoothstep(0.08, 0.75, y));
	float s = max(dot(e, sun_dir), 0.0);
	c += vec3(1.0, 0.86, 0.62) * (0.20 * pow(s, 24.0) + 0.10 * pow(s, 5.0) * (1.0 - y));
	if (e.y > 0.015 && clouds > 0.0) {
		vec2 p = e.xz / (e.y + 0.09);                        // a layer that bends down to the horizon
		vec3 a = textureLod(noise_tex, p * 0.045 + vec2(0.31, 0.12), 0.0).rgb; vec3 b = textureLod(noise_tex, p * 0.16, 0.0).rgb;
		float d = a.r * 0.62 + b.g * 0.30 + textureLod(noise_tex, p * 0.52, 0.0).b * 0.10;
		float cover = smoothstep(0.66 - 0.16 * clouds, 0.80 - 0.10 * clouds, d) * smoothstep(0.015, 0.10, e.y);
		float lit = 0.90 + 0.30 * pow(s, 3.0) - 0.22 * smoothstep(0.62, 0.9, d);
		c = mix(c, vec3(1.0, 0.99, 0.97) * lit, cover * 0.85);
	}
	c += vec3(1.0, 0.95, 0.85) * 6.0 * smoothstep(0.99985, 0.99995, s);
	COLOR = c;
}
