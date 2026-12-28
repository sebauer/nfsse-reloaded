shader_type spatial;
// Reimagined: a window with a room behind it that is only worked out here (a ray into a box: "interior mapping"). UV = rooms:
// whole numbers count the rooms, the fraction is the place in the room (v down). COLOR.rgb = tint, COLOR.a = 1: lobby / shop, 0.5: coated glass that
// mirrors more than it shows.
render_mode cull_disabled;
#ifdef FADED
#include "res://src/reimagined/shaders/fade.gdshaderinc"
#endif
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform float inside = 0.55;            // how light the rooms are
#include "res://src/reimagined/shaders/street.gdshaderinc"
varying vec3 wo;
void vertex() {
	wo = MODEL_MATRIX[3].xyz;
#ifdef FADED
	share = share_at(MODEL_MATRIX[3].xyz, CAMERA_POSITION_WORLD, PROJECTION_MATRIX[3][3]); if (share.x <= 0.0 || share.y >= 1.0) VERTEX = vec3(0.0);
#endif
}
float hash(vec3 p) { p = fract(p * vec3(0.1031, 0.1130, 0.0973)); p += dot(p, p.yzx + 33.33); return fract((p.x + p.y) * p.z); }
void fragment() {
#ifdef FADED
	if (faded_out(FRAGCOORD.xy, share)) discard;
#endif
	vec2 id = floor(UV), q = fract(UV); vec3 k = vec3(id, floor(wo.x + wo.z));
	float r1 = hash(k + 1.7), r2 = hash(k + 5.1), r3 = hash(k + 9.4); float shop = step(0.75, COLOR.a), coat = step(0.25, COLOR.a) - shop;
	// the view ray in the frame of the window: x along u, y along v (both in rooms), z into the room (in room widths)
	vec3 dp1 = dFdx(VERTEX), dp2 = dFdy(VERTEX); vec2 du1 = dFdx(UV), du2 = dFdy(UV);
	vec3 p2 = cross(dp2, NORMAL), p1 = cross(NORMAL, dp1); float s = sign(dot(NORMAL, cross(dp1, dp2)));
	vec3 T = (p2 * du1.x + p1 * du2.x) * s, B = (p2 * du1.y + p1 * du2.y) * s; float det = max(abs(dot(dp1, p2)), 1e-12);
	T /= det; B /= det;                                      // rooms per metre along x and y of the view space
	vec3 ray = -VIEW; vec3 l = vec3(dot(ray, T), dot(ray, B), dot(ray, -NORMAL)); l.z = max(l.z, 1e-3); l.z *= length(T);
	float depth = mix(1.35, 2.6, shop);
	vec3 far = vec3((step(0.0, l.x) - q.x) / (abs(l.x) < 1e-5 ? 1e-5 : l.x), (step(0.0, l.y) - q.y) / (abs(l.y) < 1e-5 ? 1e-5 : l.y), depth / l.z);
	float tt = min(far.x, min(far.y, far.z)); vec3 h = vec3(q, 0.0) + l * tt; float dz = h.z / depth;
	vec3 wall = mix(vec3(0.62, 0.57, 0.50), vec3(0.50, 0.52, 0.52), r1) * (0.75 + 0.5 * r2);
	vec3 c;
	if (tt == far.y) c = l.y > 0.0 ? mix(vec3(0.22, 0.15, 0.10), vec3(0.34, 0.31, 0.27), r3) : vec3(0.66, 0.65, 0.62);      // floor, ceiling
	else if (tt == far.x) c = wall * 0.8;
	else {
		c = wall * 0.7;
		if (h.y > 0.52 && h.y < 0.86 && h.x > 0.15 + 0.2 * r2 && h.x < 0.75) c = mix(vec3(0.65, 0.62, 0.57), vec3(0.16, 0.12, 0.10), step(0.5, r3));                    // a bed's head, a sofa
		if (abs(h.x - 0.5 * r1 - 0.25) < 0.09 && abs(h.y - 0.40) < 0.08) c = mix(vec3(0.25, 0.32, 0.36), vec3(0.45, 0.30, 0.18), r2);                                    // a picture
		if (shop > 0.5) { float sh = step(0.5, fract(h.y * 4.0)) * 0.4 + 0.6; c = mix(c, vec3(0.45, 0.36, 0.26) * sh, step(0.35, fract(h.x * 3.0 + r2))); }
	}
	vec3 day = mix(0.60, mix(0.10, 0.20, shop), smoothstep(0.0, 1.0, dz)) * inside * mix(vec3(1.0), vec3(1.12, 0.96, 0.78), shop);                                                          // daylight falls off into the room
	c *= day; c += vec3(1.0, 0.72, 0.42) * 0.9 * shop * smoothstep(0.30, 0.0, abs(h.y - 0.12)) * (0.4 + 0.6 * r1);
	// curtains: sheer ones drawn to different widths, heavy ones at the sides
	float open = mix(0.10, 0.95, r1 * r1 + 0.2), w = abs(q.x - 0.5) * 2.0; float fold = 0.80 + 0.20 * sin(q.x * 85.0 + 3.0 * sin(q.x * 13.0 + r2 * 6.0));
	float px = fwidth(q.x) * 85.0; fold = mix(fold, 0.80, clamp(px * 0.4, 0.0, 1.0));
	float sheer = (1.0 - shop) * smoothstep(open - 0.01, open + 0.01, w) * step(r2, 0.72);
	c = mix(c, mix(vec3(0.80, 0.78, 0.73), vec3(0.60, 0.53, 0.44), step(0.75, r3)) * fold * 0.42 * inside, sheer * 0.88);
	// every pane leans a hair: the reflections break from window to window
	vec3 N = normalize(NORMAL + (vec3(r1, r2, r3) - 0.5) * 0.03); float f = 0.05 + 0.95 * pow(1.0 - clamp(abs(dot(N, VIEW)), 0.0, 1.0), 4.0);
	vec3 seen = street(normalize((INV_VIEW_MATRIX * vec4(reflect(-VIEW, N), 0.0)).xyz), noise_tex); f = mix(f, 0.38 + 0.62 * f, coat);
	ALBEDO = vec3(0.02); EMISSION = c * COLOR.rgb * mix(0.55, 0.30, coat) * (1.0 - f) + seen * mix(vec3(1.0), vec3(0.72, 0.88, 0.95), coat) * f; SPECULAR = 0.35; ROUGHNESS = 0.06; NORMAL = N;
}
