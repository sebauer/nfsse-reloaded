shader_type spatial;
// Reimagined: throws the shadow of a far tree. Only the sun's shadow map sees it: a card square to the light with the picture of the tree as the sun sees it
// (far_sun.webp, eight sides), a little towards the sun, so that no part of it sinks into the ground. VERTEX.xy = place on the card, z = height of its middle.
render_mode cull_disabled;
#include "res://src/reimagined/shaders/fade.gdshaderinc"
uniform sampler2D diff : filter_linear_mipmap, repeat_disable;
uniform float off = 3.0;                                   // m towards the sun
varying flat float side;
void vertex() {
	vec3 o = MODEL_MATRIX[3].xyz, d = INV_VIEW_MATRIX[2].xyz; float sx = length(MODEL_MATRIX[0].xyz), sy = length(MODEL_MATRIX[1].xyz);
	vec3 flat_d = normalize(vec3(d.x, 0.0, d.z) + vec3(1e-5, 0.0, 0.0)), right = vec3(flat_d.z, 0.0, -flat_d.x), up = cross(d, right);
	side = atan(dot(flat_d, MODEL_MATRIX[0].xyz), dot(flat_d, MODEL_MATRIX[2].xyz)) / TAU * 8.0;
	share = share_at(o, CAMERA_POSITION_WORLD, PROJECTION_MATRIX[3][3]);
	VERTEX = share.x > 0.0 && share.y < 1.0 && PROJECTION_MATRIX[3][3] > 0.5 ? (inverse(MODEL_MATRIX) * vec4(o + vec3(0.0, VERTEX.z * sy, 0.0) + (right * VERTEX.x + up * VERTEX.y) * sx + d * off * sx, 1.0)).xyz : vec3(0.0);
}
void fragment() {
	if (faded_out(FRAGCOORD.xy, share)) discard;
	float k = mod(floor(side + 0.5) + 8.0, 8.0), n = 0.0625;      // the sides lie side by side, 16 to a row
	if (texture(diff, vec2(UV.x + k * n, UV.y)).r < 0.52) discard;
}
