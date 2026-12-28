// Reimagined: what a window mirrors. No reflection probe stands in the streets, so the other side is made up here: the pavement, the sea wall and palms as a
// dark band with an uneven upper edge, the sky above. `r` = the mirrored direction in the world.
vec3 street(vec3 r, sampler2D noise) {
	float turn = atan(r.x, r.z);
	float skyline = 0.10 + 0.16 * (texture(noise, vec2(turn * 1.7, 0.31)).r - 0.3) + 0.45 * smoothstep(0.60, 0.72, texture(noise, vec2(turn * 6.0, 0.77)).g);
	vec3 sky = mix(vec3(0.62, 0.70, 0.78), vec3(0.20, 0.36, 0.62), smoothstep(0.05, 0.7, r.y)), ground = vec3(0.13, 0.12, 0.11), band = vec3(0.045, 0.052, 0.040);
	return mix(ground, mix(band, sky, smoothstep(skyline - 0.02, skyline + 0.03, r.y)), smoothstep(-0.10, 0.0, r.y));
}
