shader_type sky;
// Reimagined: a photographed sky (HDRI) turned so that its sun stands where the scene's does; the blue a little deeper towards
// the zenith, haze at the horizon, what lies below it a plain sea-side ground (only reflections see it).
uniform sampler2D pano : filter_linear, repeat_enable;
uniform float yaw = 0.0;               // turns
uniform float exposure = 1.0;
uniform float saturation = 1.0;
uniform float contrast = 1.0;
uniform vec3 horizon : source_color;
uniform float haze = 0.6;
uniform float deepen = 0.25;
uniform float sun_v = 0.83;            // elevation of the sun in the picture (rad)
uniform vec3 sun_dir = vec3(0.0, 1.0, 0.0);
uniform vec4 gi_tint = vec4(1.0, 1.0, 1.0, 0.0);   // SDFGI only (sdfgi.gd): colour of the sky's light in the radiance map, a = 0: as drawn
uniform float gi_low = 1.0e6;                      // ... and the most luminance it has below the horizon there
void sky() {
	vec3 e = EYEDIR; float y = max(e.y, 0.004); vec3 q = normalize(vec3(e.x, y, e.z));
	vec2 uv = vec2(atan(q.x, -q.z) / TAU + 0.5 + yaw, 0.0);
	float el = asin(q.y), sv = asin(clamp(sun_dir.y, 0.1, 0.99)); el = el < sv ? el * sun_v / sv : sun_v + (el - sv) * (0.5 * PI - sun_v) / (0.5 * PI - sv);      // the picture stretched so that its sun is as high as the scene's
	uv.y = 0.5 - el / PI;
	vec3 c = min(textureLod(pano, uv, 0.0).rgb, vec3(6.0)) * exposure;
	c = mix(vec3(dot(c, vec3(0.2126, 0.7152, 0.0722))), c, saturation); c = pow(max(c, vec3(0.0)), vec3(contrast));
	float blue = smoothstep(0.10, 0.45, (c.b - c.r) / max(c.b, 1e-3));
	c *= mix(vec3(1.0), vec3(0.62, 0.80, 0.98), blue * deepen * smoothstep(0.05, 0.7, y));
	c = mix(c, horizon, haze * exp(-y * 16.0));
	float m = max(c.r, max(c.g, c.b)); c *= mix(1.0, (0.85 + 0.6 * (1.0 - exp(-(m - 0.85) / 0.6))) / max(m, 1e-4), step(0.85, m));      // soft roll-off: the clouds keep their shape
	float s = dot(e, sun_dir); c += vec3(1.0, 0.95, 0.85) * 6.0 * smoothstep(0.99988, 0.99996, s);
	c = mix(c, vec3(0.20, 0.19, 0.17), smoothstep(0.0, -0.06, e.y));
	if (AT_CUBEMAP_PASS && e.y < 0.0) c *= min(1.0, gi_low / max(dot(c, vec3(0.2126, 0.7152, 0.0722)), 1e-5));
	if (AT_CUBEMAP_PASS) c = mix(c, gi_tint.rgb * dot(c, vec3(0.2126, 0.7152, 0.0722)), gi_tint.a);
	COLOR = c;
}
