// Motion of particles.gd's SNOW GRAINS: tiny 3D crumbs of packed snow thrown up behind a rear wheel on a snow
// shoulder. Every grain is emitted by the CPU (GPUParticles3D.emit_particle), so start() sets nothing.
// CUSTOM: x = the ground plane's height at world x = z = 0, y = age (s), z = seed (0 ... 1), w = time since the
// landing (s; < 0 in the air). COLOR: r, g = the ground plane's slope dy/dx, dy/dz, b = the grain's size (m), a unused.
// The ground plane is the grain's burst's OWN: the drawn terrain triangle where its flight comes down, solved on the CPU at
// the emission (particles.gd _grain_ground; without terrain there the plane through the wheel's base, tilted like
// the car).
// In the air: gravity and a little air drag, tumbling about a random axis. When its lower side reaches the ground
// plane it LANDS: it stops (a short slide), stops turning and crumbles within `crumble` s (squashed flat, spread a
// little, then gone) instead of lying around. docs/GRAPHICS.md "Particle effects".
shader_type particles;
render_mode disable_force;

uniform float gravity = 9.8;       // m/s^2
uniform float drag = 0.4;          // 1/s, air drag
uniform float life = 2.0;          // s at most (a grain that never lands, e.g. over a drop)
uniform float crumble = 0.25;      // s from the landing to gone
uniform vec2 tumble = vec2(3.0, 12.0);   // rad/s, random per grain
uniform float land_slide = 0.15;   // share of the horizontal speed kept at the landing (then stopped within 0.15 s)
uniform vec3 shape_vary = vec3(0.25, 0.3, 0.25);   // size x 1 +- this per axis (irregular lumps) ...
uniform float flat_y = 0.85;       // ... and x this along one axis (flattish chunks)

void start() {
}

mat3 axis_angle(vec3 a, float an) {
	float c = cos(an);
	float s = sin(an);
	float t = 1.0 - c;
	return mat3(vec3(t * a.x * a.x + c, t * a.x * a.y + s * a.z, t * a.x * a.z - s * a.y),
			vec3(t * a.x * a.y - s * a.z, t * a.y * a.y + c, t * a.y * a.z + s * a.x),
			vec3(t * a.x * a.z + s * a.y, t * a.y * a.z - s * a.x, t * a.z * a.z + c));
}

void process() {
	float seed = CUSTOM.z;
	float d = COLOR.b;
	CUSTOM.y += DELTA;
	vec3 p = TRANSFORM[3].xyz;
	float ground = CUSTOM.x + COLOR.r * p.x + COLOR.g * p.z;
	float rest = 0.25 * d;                     // centre above the ground when landed (a lump sunk in a little)
	if (CUSTOM.w < 0.0) {
		VELOCITY.y -= gravity * DELTA;
		VELOCITY *= exp(-drag * DELTA);
		if (p.y < ground + rest && VELOCITY.y < 0.0) {
			CUSTOM.w = 0.0;
			VELOCITY = vec3(VELOCITY.x, 0.0, VELOCITY.z) * land_slide;
			TRANSFORM[3].y = ground + rest;
		}
	} else {
		CUSTOM.w += DELTA;
		VELOCITY *= exp(-20.0 * DELTA);
	}
	if (CUSTOM.y > life || CUSTOM.w > crumble) {
		ACTIVE = false;
	}
	// tumbling (in the air only), irregular size per axis, crumbling after the landing
	vec3 ax = normalize(vec3(fract(seed * 7.31), fract(seed * 3.17), fract(seed * 5.93)) - 0.5 + vec3(0.0, 0.0, 0.01));
	float flight = CUSTOM.w < 0.0 ? CUSTOM.y : CUSTOM.y - CUSTOM.w;
	float rate = mix(tumble.x, tumble.y, fract(seed * 11.7)) * (fract(seed * 13.3) > 0.5 ? 1.0 : -1.0);
	mat3 r = axis_angle(ax, seed * 6.2832 + rate * flight);
	vec3 sc = d * (1.0 + shape_vary * (2.0 * vec3(fract(seed * 3.1), fract(seed * 5.7), fract(seed * 9.1)) - 1.0))
			* vec3(1.0, flat_y, 1.0);
	float k = CUSTOM.w < 0.0 ? 0.0 : clamp(CUSTOM.w / crumble, 0.0, 1.0);
	vec3 sq = vec3(1.0 + 0.6 * k, pow(1.0 - k, 2.0), 1.0 + 0.6 * k) * (1.0 - k * k);   // world: flat, wider, gone
	mat3 b = mat3(vec3(sq.x, 0.0, 0.0), vec3(0.0, sq.y, 0.0), vec3(0.0, 0.0, sq.z)) * r
			* mat3(vec3(sc.x, 0.0, 0.0), vec3(0.0, sc.y, 0.0), vec3(0.0, 0.0, sc.z));
	TRANSFORM[0].xyz = b[0];
	TRANSFORM[1].xyz = b[1];
	TRANSFORM[2].xyz = b[2];
}
