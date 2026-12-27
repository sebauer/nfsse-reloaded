// Rebuilt: things that change into a simpler version of themselves, or end, at a distance dissolve pixel by pixel, each by its
// own distance (as Reimagined's, docs/REIMAGINED.md section 5). `fade`: this version comes in between x and y m, exactly in
// the pixels the finer one leaves out, and goes between z and w m. The pattern moves with every frame under FSR 2 / TAA
// (temporal_dither) and adds up to an even cross-fade. rebuilt_world.gd compiles the shaders of shapes with a distance with FADED.
global uniform float temporal_dither;
uniform vec4 fade = vec4(-2.0, -1.0, 1.0e8, 2.0e8);
varying flat vec2 share;                   // how much of this version is left, how much the finer one still shows

// For share. x = 0 or y = 1: nothing of it is drawn (the caller folds the thing up). The sun's shadow map has no eye to measure from: whole.
vec2 share_at(vec3 origin, vec3 eye, float ortho) {
	float d = distance(origin, eye);
	return ortho > 0.5 ? vec2(1.0, 0.0) : vec2(1.0 - smoothstep(fade.z, fade.w, d), 1.0 - smoothstep(fade.x, fade.y, d));
}
float dither(vec2 px) { return max(fract(52.9829189 * fract(dot(px + temporal_dither, vec2(0.06711056, 0.00583715)))), 0.001); }
bool faded_out(vec2 px, vec2 sh) { float ign = dither(px); return sh.x < ign || sh.y >= ign; }
