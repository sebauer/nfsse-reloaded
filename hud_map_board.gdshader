// The board of the HUD's map outside the cockpit view (hud.gd): Reloaded's own smooth rendering in the style of the
// game's dithered bitmap 'mpbd'. A slate blue plate, darker towards the left, the top and (slightly) the right, nearly
// black in the top left corner, with a soft olive light patch and two faint ones. Parameters set by hand after the
// blurred original; units: map pixels of the 640x480 screen, 8-bit RGB.
shader_type canvas_item;
render_mode unshaded;

uniform vec2 buffer_size = vec2(116.0, 142.0);   // hud.gd MAP_BUF_SIZE (the whole rect)
uniform vec2 origin = vec2(2.0, 2.0);            // hud.gd MAP_ORIGIN (the board's top left)

const vec3 DARK = vec3(17.0, 22.0, 21.0);
const vec3 BLUE = vec3(39.0, 56.0, 72.0);
const vec3 PATCH = vec3(28.0, 21.0, 9.0);        // added in the middle of the light patch
const vec3 FAINT = vec3(6.0, 4.0, 2.0);

float spot(vec2 d, vec2 s) {
	d /= s;
	return exp(-0.5 * dot(d, d));
}

void fragment() {
	vec2 p = UV * buffer_size - origin;
	float right = clamp((p.x - 76.0) / 36.0, 0.0, 1.0);
	float bottom = clamp((p.y - 123.0) / 15.0, 0.0, 1.0);
	float t = smoothstep(-16.0, 46.0, p.x) * smoothstep(-11.0, 27.0, p.y) * (1.0 - 0.22 * right * right - 0.05 * bottom * bottom);
	vec3 c = mix(DARK, BLUE, t) * mix(0.6, 1.0, smoothstep(0.0, 26.0, length(p)));
	vec2 d = p - vec2(63.0, 100.0);
	c += PATCH * spot(vec2(d.x + d.y, d.x - d.y) * 0.7071, vec2(16.0, 12.5));      // longer towards the bottom right
	c += FAINT * (spot(p - vec2(65.0, 23.0), vec2(9.0, 7.0)) + spot(p - vec2(50.0, 53.0), vec2(7.0)));
	// half a step of noise against banding
	float n = fract(52.9829189 * fract(dot(floor(FRAGCOORD.xy), vec2(0.06711056, 0.00583715)))) - 0.5;
	COLOR = vec4((c + n) / 255.0, 1.0);
}
