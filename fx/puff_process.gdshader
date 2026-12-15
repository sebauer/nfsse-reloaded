// Particle motion of particles.gd's puffs (tyre smoke, dust, snow, crash smoke). Every puff is emitted by the CPU
// (GPUParticles3D.emit_particle: position, velocity, colour, custom), so start() sets nothing; this shader only ages,
// slows, turns and grows it. CUSTOM: x = angle (rad), y = age (0 ... 1 of the puff's life), z = seed (0 ... 1),
// w = size factor (tyre smoke by its strength; 0 = 1).
// Velocity: relaxes towards the drift (the shared wind plus the puff's rise) with the rate `drag` (1/s): the push of the
// emission is gone after about 1 / drag s. Size (quad side, m): size.x at birth to size.y at the end, along
// age^grow_pow (< 1: fast at first, then slowly). docs/GRAPHICS.md "Particle effects".
shader_type particles;
render_mode disable_force;

uniform float life = 4.0;          // s (x 1 +- life_vary per puff)
uniform float life_vary = 0.2;
uniform vec2 size = vec2(1.0, 5.0);
uniform float grow_pow = 0.5;
uniform float size_vary = 0.15;
uniform float drag = 4.0;
uniform vec3 wind = vec3(0.5, 0.0, 0.25);  // m/s, shared by every puff
uniform float rise = 0.15;         // m/s upwards (x 1 +- rise_vary per puff)
uniform float rise_vary = 0.7;
uniform float spin = 0.3;          // rad/s at most (random per puff, either way)

void start() {
}

void process() {
	float seed = CUSTOM.z;
	float l = life * (1.0 + life_vary * (2.0 * fract(seed * 7.13) - 1.0));
	CUSTOM.y += DELTA / max(l, 0.01);
	if (CUSTOM.y >= 1.0) {
		ACTIVE = false;
	}
	vec3 drift = wind + vec3(0.0, rise * (1.0 + rise_vary * (2.0 * fract(seed * 9.71) - 1.0)), 0.0);
	VELOCITY = drift + (VELOCITY - drift) * exp(-drag * DELTA);
	CUSTOM.x += spin * (2.0 * fract(seed * 3.71) - 1.0) * DELTA;
	float t = clamp(CUSTOM.y, 0.0, 1.0);
	float s = mix(size.x, size.y, pow(t, grow_pow)) * (1.0 + size_vary * (2.0 * fract(seed * 5.31) - 1.0))
			* (CUSTOM.w > 0.0 ? CUSTOM.w : 1.0);
	TRANSFORM[0].xyz = vec3(s, 0.0, 0.0);
	TRANSFORM[1].xyz = vec3(0.0, s, 0.0);
	TRANSFORM[2].xyz = vec3(0.0, 0.0, s);
}
