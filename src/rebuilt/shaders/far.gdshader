shader_type spatial;
// Rebuilt: the far picture of a tree (tools/rebuilt/bake_far.py): an upright card that turns towards the eye and shows the one of
// eight pictures that was drawn from that side. In the sun's shadow map it faces the sun: the same card throws the tree's shadow.
render_mode cull_disabled;
#include "res://src/rebuilt/shaders/fade.gdshaderinc"
uniform sampler2D diff : source_color, filter_linear_mipmap_anisotropic, repeat_disable;       // 2 x 4 fields, one per side; UV = the first
varying flat float side;
varying vec3 n_world;
void vertex() {
	vec3 o = MODEL_MATRIX[3].xyz; float ortho = PROJECTION_MATRIX[3][3], sx = length(MODEL_MATRIX[0].xyz), sy = length(MODEL_MATRIX[1].xyz);
	vec3 to = ortho > 0.5 ? INV_VIEW_MATRIX[2].xyz : CAMERA_POSITION_WORLD - o; to.y = 0.0; to = normalize(to + vec3(1e-5, 0.0, 0.0));
	side = atan(dot(to, MODEL_MATRIX[0].xyz), dot(to, MODEL_MATRIX[2].xyz)) / TAU * 8.0;
	vec3 right = vec3(to.z, 0.0, -to.x); vec2 at = NORMAL.xy / max(NORMAL.z, 0.2);          // the normal carries the place on the card, -1 ... 1
	n_world = normalize(right * at.x + vec3(0.0, at.y * 0.7 + 0.75, 0.0) + to * 0.35);
	share = share_at(o, CAMERA_POSITION_WORLD, ortho);
	VERTEX = share.x > 0.0 && share.y < 1.0 ? (inverse(MODEL_MATRIX) * vec4(o + right * VERTEX.x * sx + vec3(0.0, VERTEX.y * sy, 0.0), 1.0)).xyz : vec3(0.0);
	NORMAL = vec3(0.0, 1.0, 0.0);
}
void fragment() {
	if (faded_out(FRAGCOORD.xy, share)) discard;
	float k = mod(floor(side + 0.5 + (fract(dither(FRAGCOORD.xy) * 7.31) - 0.5) * 0.5) + 8.0, 8.0);        // from one side to the next: dissolved too
	vec2 px = vec2(textureSize(diff, 0)), gx = dFdx(UV), gy = dFdy(UV); float lod = max(0.5 * log2(max(max(dot(gx * px, gx * px), dot(gy * px, gy * px)), 1e-8)), 0.0);
	vec4 d = textureGrad(diff, UV + vec2(mod(k, 2.0) * 0.5, floor(k * 0.5) * 0.25), gx, gy); if (d.a * (1.0 + 0.10 * lod) < 0.34) discard;
	vec3 col = d.rgb * COLOR.rgb * 2.0 * 0.9; NORMAL = normalize((VIEW_MATRIX * vec4(n_world, 0.0)).xyz);
	ALBEDO = col; ROUGHNESS = 0.85; SPECULAR = 0.05; BACKLIGHT = col * 0.25;
}
