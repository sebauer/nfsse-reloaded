// Reimagined: things that change into a simpler version of themselves, or end, at a distance dissolve pixel by pixel, each by its
// own distance (as Remastered's, docs/REMASTERED.md section 5). `fade`: this version comes in between x and y m, exactly in
// the pixels the finer one leaves out, and goes between z and w m. The pattern moves with every frame under FSR 2 / TAA
// (temporal_dither) and adds up to an even cross-fade. `shade`: the same for the shadow it throws (the sun's shadow map has no eye of
// its own: rb_eye, reimagined_world.gd). reimagined_world.gd compiles the shaders of shapes with a distance with FADED.
global uniform float temporal_dither;
global uniform vec3 rb_eye;
uniform vec4 fade = vec4(-2.0, -1.0, 1.0e8, 2.0e8);
uniform vec4 shade = vec4(-2.0, -1.0, 1.0e8, 2.0e8);
varying flat vec2 share;                   // how much of this version is left, how much the finer one still shows

// For share. x = 0 or y = 1: nothing of it is drawn (the caller folds the thing up).
vec2 share_at(vec3 origin, vec3 eye, float ortho) {
	float d = distance(origin, ortho > 0.5 ? rb_eye : eye); vec4 f = ortho > 0.5 ? shade : fade;
	return vec2(1.0 - smoothstep(f.z, f.w, d), 1.0 - smoothstep(f.x, f.y, d));
}
float dither(vec2 px) { return max(fract(52.9829189 * fract(dot(px + temporal_dither, vec2(0.06711056, 0.00583715)))), 0.001); }
bool faded_out(vec2 px, vec2 sh) { float ign = dither(px); return sh.x < ign || sh.y >= ign; }
