## Particle RENDERER of every car's smoke sources (Reloaded only; NFS SE draws only the view car's crash smoke): tyre
## smoke and dust clouds from the wheels, crash smoke from the CFM point `smok`, small stones on a gravel shoulder,
## fine snow grains on a snow shoulder (thrown like the stones, crumbling on landing; packed snow makes no dust, an optional faint
## powder veil, SNOW_POWDER, is off by default). What smokes, where and how strongly comes from SmokeSource (smoke_source.gd, pure, reads the car); this
## node only turns it into particles. docs/GRAPHICS.md "Particle effects".
## Emission by SLIP DISTANCE, not by time: per wheel and effect the distance the tyre surface slid over the road
## (|slip| x dt; dust, powder and snow grains: the ground speed x dt) is summed, and one puff is emitted every SPACING m of it, at
## the exact place along the contact point's path of this frame (and pre-aged by the part of the frame it is
## older), with GPUParticles3D.emit_particle (Forward+ / Mobile). So the plume has no gaps at any speed, and a standing
## burnout piles up a dense cloud. Crash smoke is emitted by time (CRASH_RATE per s).
## A puff starts with a small share of the contact point's velocity (INHERIT) plus a push along the slip (PUSH) and
## relaxes to the shared drift (WIND + its rise) within about 1 / drag s (assets/fx/puff_process.gdshader); it is drawn by
## assets/fx/puff.gdshader (a six-way lit flipbook baked by tools/bake_smoke.py, eroded over the life, unshaded: lit there
## by the sun and the sky from uniforms set here every frame, soft, faded near the camera). One GPUParticles3D per
## effect for all cars (POOL particles each, sorted by depth) with its own draw material (colour, erosion).
## BUDGET: every car may emit at most CAR_RATE puffs per second x its LOD (by the distance to the camera, almost
## nothing behind it), and all cars together share BUDGET_RATE (the smoke pool over its life), handed out every frame
## by the same priority (the near cars first); above its share a car's spacing grows and its puffs get a little
## larger and more opaque (LOD_SIZE_MAX, ALPHA_COMP), so a thinned plume keeps its look.
## Tyre smoke: its strength (SmokeSource: friction power x tyre heat; the heat state per car is kept here, HEATS) sets
## the emission (spacing / SMOKE_RATE), the opacity (SMOKE_ALPHA) and the size (SMOKE_SIZE) of every puff.
## Dust by its strength (SmokeSource: over-proportional in the speed, x the track's dryness) sets the emission
## (DUST_RATE) and opacity (DUST_ALPHA): almost nothing when slow, a big airy cloud when fast (rally): few large, very
## transparent puffs from just behind the rear wheel, with half the car's speed or so (FX inherit), thrown OUTWARD
## (away from the car's centre line, FX out) and up, growing from 1 m to about 10 m, rising and hanging for about 5 s;
## young puffs small and faded in (FX fade_in), so the car itself is never veiled; drawn with their own soft noise
## texture (_dust_texture, FX soft_tex) instead of the smoke flipbook, lit flat (DUST_LIGHTEN); faded early near the
## camera (FX near_size).
## The stones are thrown by time per wheel from their own GPUParticles3D (ParticleProcessMaterial), as before.
## Snow grains: one shared GPUParticles3D of many tiny 3D crumbs (1 ... 3 cm, own low-poly mesh, lit), emitted by
## ground distance like the puffs in small bursts (GRAIN_SPACING / strength per burst of GRAIN_BURST: the count per
## second grows with the speed squared), thrown backwards and up like the stones, falling with gravity and crumbling
## on the ground (assets/fx/grain_process.gdshader): the drawn terrain at the burst's OWN predicted landing point
## (_grain_ground: its flight solved on the CPU at the emission, TrackSurfaces.lookup there).
class_name CarParticles
extends Node3D

const EFFECTS := ["smoke", "dust", "powder", "crash"]   # puffs (assets/fx/puff*.gdshader)
const PUFF_SOURCE := {"smoke": "smoke", "dust": "dust", "powder": "snow"}   # wheel effect -> its source strength
# per effect: spacing (m of slip / ground distance per puff), life (s), size (quad side at birth / end, m), grow_pow,
# drag (1/s), rise (m/s), inherit (share of the contact point's velocity), push (smoke: share of the slip velocity;
# dust, powder: share of the ground speed thrown backwards; m/s at most push_max), up (m/s upwards at the start),
# spread (m/s, random sideways start speed; default 0.1), alpha (peak opacity of one puff), lift (m above the source's
# base: the contact point, on a shoulder the drawn terrain under the wheel, SmokeSource), back (m behind it), jitter
# (m, random offset of the start), erode (erosion threshold at birth / at the end), colour, pool (particles of the
# shared emitter); optional for the look (assets/fx/puff.gdshader): aspect (quad width, height x this; default 1, 1),
# contrast (six-way light, 1 = as baked, 0 = flat; default 1), flat (the flat light level), sky (ambient down / up;
# default SKY), soft (m, depth fade against the scene; default SOFT_EDGE), near_size (the camera fade starts this x the
# quad side further out: a big puff fades before it wraps the camera; default 0), fade_in (s; default FADE.x), out (m/s,
# dust: thrown OUTWARD from the car, away from its centre line, x 0.5 ... 1.5 per puff; default 0) and out_off (m, the
# start moved outward by this), soft_tex (dust: the own soft noise texture instead of the smoke flipbook; default off)
const FX := {
	"smoke": {"spacing": 0.07, "life": 4.2, "size": Vector2(1.1, 5.5), "grow_pow": 0.5, "drag": 4.0, "rise": 0.15,
		"inherit": 0.15, "push": 0.12, "push_max": 2.0, "up": 0.2, "alpha": 0.22, "lift": 0.15, "back": 0.0,
		"jitter": 0.12, "erode": Vector2(0.08, 0.66), "color": Color(0.80, 0.82, 0.86), "pool": 8192},
	"dust": {"spacing": 0.8, "life": 5.0, "size": Vector2(1.0, 10.0), "grow_pow": 0.6, "drag": 0.45, "rise": 0.25,
		"inherit": 0.65, "push": 0.0, "push_max": 1.0, "up": 3.0, "spread": 0.6, "out": 2.5, "out_off": 0.6,
		"alpha": 0.025, "lift": 0.3, "back": 0.7, "jitter": 0.3, "erode": Vector2(0.04, 0.5),
		"color": Color(0.74, 0.72, 0.68), "pool": 2048, "aspect": Vector2(1.2, 0.9), "contrast": 0.0, "flat": 0.95,
		"sky": Vector2(0.9, 1.0), "soft": 0.8, "near_size": 0.15, "fade_in": 0.15, "soft_tex": true},
	"powder": {"spacing": 0.5, "life": 0.45, "size": Vector2(0.35, 1.3), "grow_pow": 0.5, "drag": 5.0, "rise": 0.0,
		"inherit": 0.3, "push": 0.05, "push_max": 1.5, "up": 0.3, "alpha": 0.06, "lift": 0.08, "back": 0.25,
		"jitter": 0.08, "erode": Vector2(0.15, 0.85), "color": Color(0.95, 0.97, 1.0), "pool": 512,
		"aspect": Vector2(1.3, 0.6), "contrast": 0.25, "flat": 0.9, "sky": Vector2(0.85, 1.0)},
	"crash": {"spacing": 0.0, "life": 4.5, "size": Vector2(1.2, 6.0), "grow_pow": 0.6, "drag": 1.5, "rise": 1.3,
		"inherit": 0.0, "push": 0.0, "push_max": 0.0, "up": 0.8, "alpha": 0.45, "lift": 0.0, "back": 0.0,
		"jitter": 0.15, "erode": Vector2(0.06, 0.62), "color": Color(0.30, 0.29, 0.28), "pool": 1024},
}
const CRASH_RATE := 22.0         # crash smoke puffs per second
const WIND := Vector3(0.5, 0.0, 0.25)   # m/s, the shared gentle wind every puff drifts with
const SPIN := 0.3                # rad/s at most, the slow turn of a puff
const SIZE_VARY := 0.3           # size x 1 +- this per puff
const RISE_VARY := 0.7           # rise x 1 +- this per puff (an uneven top instead of a tube)
# budget and LOD
const CAR_RATE := 600.0          # puffs per second per car at most (all its wheels and effects; spacing grows above)
const BUDGET_RATE := 8192.0 / 4.2   # puffs per second of all cars together (the smoke pool over its life)
const LOD_NEAR := 15.0           # m from the camera: full rate up to here ...
const LOD_DIST := 30.0           # ... then x 1 / (1 + (d - LOD_NEAR) / this) (45 m: 1/2, 75 m: 1/3)
const LOD_BEHIND := 0.08         # x this for a car behind the camera (more than LOD_BEHIND_M behind its plane)
const LOD_BEHIND_M := 4.0
const LOD_SIZE_MAX := 1.35       # a thinned plume's puffs: size x sqrt(thin), at most this ...
const ALPHA_COMP := 2.0          # ... opacity x thin / size^2, at most this
# tyre smoke by its strength s (0 ... 1, SmokeSource.smoke_strength): lerp(x, y, s)
const SMOKE_RATE := Vector2(0.6, 1.0)    # emission share (the spacing is divided by it; not far below 1: gaps)
const SMOKE_ALPHA := Vector2(0.15, 1.0)  # x the peak opacity (weak smoke: a thin haze)
const SMOKE_SIZE := Vector2(0.8, 1.15)   # x the size (birth and end)
const SMOKE_EPS := 0.01           # tyre smoke weaker than this emits nothing (puffs that would not show)
# dust by its strength s (SmokeSource: (speed share)^DUST_POW + slide): lerp(x, y, s)
const DUST_RATE := Vector2(0.15, 1.0)    # emission share (the spacing is divided by it)
const DUST_EPS := 0.02           # dust weaker than this emits nothing (big puffs that would not show; slow driving)
const DUST_ALPHA := Vector2(0.25, 1.0)    # x the peak opacity
const DUST_LIGHTEN := 0.45       # dust tint = the track's dust colour towards white by this (fine dust looks light)
# snow: fine grains (crumbs of packed snow, thrown like the stones); the powder veil only with SNOW_POWDER (default
# off) above POWDER_V
const SNOW_POWDER := false       # a very faint, very short powder veil at the tyre at high speed (FX.powder)
const POWDER_V := 25.0           # m/s ground speed from which the powder veil is emitted (with SNOW_POWDER)
const GRAIN_SPACING := 0.12      # m of ground distance per burst and rear wheel at full strength (/ strength / LOD)
const GRAIN_BURST := 6           # grains per burst: they share the burst's landing plane (one solve per burst)
const GRAIN_POOL := 8192
const GRAIN_LIFE := 1.6          # s at most (in the air); crumbled within GRAIN_CRUMBLE after the landing
const GRAIN_CRUMBLE := 0.12
const GRAIN_SIZE := Vector2(0.01, 0.03)  # m, size (diameter) range, x lerp(0.8, 1, strength)
const GRAIN_SPEED := Vector2(3.5, 8.0)   # m/s thrown backwards and up (relative to the wheel), x lerp(0.6, 1, strength)
const GRAIN_ELEV := Vector2(15.0, 55.0)  # deg above the ground, random per burst
const GRAIN_SPREAD := 1.5        # m/s, random sideways per burst
const GRAIN_JITTER := 0.5        # m/s, random per grain and axis around its burst's velocity (a spray, not a line)
const GRAIN_INHERIT := 0.7       # share of the contact point's velocity
const GRAIN_LIFT := 0.12         # m above the base (the drawn terrain under the wheel)
const GRAIN_BACK := 0.35         # m behind it
const GRAIN_DRAG := 0.4          # 1/s air drag
const GRAIN_TUMBLE := Vector2(3.0, 12.0) # rad/s
const GRAIN_COLOR := Color(0.86, 0.89, 0.95)  # matte, slightly blue-grey
const GRAIN_BUMP := 0.3          # the crumb's radius x 1 +- this by noise
const GRAIN_LAND_ITER := 2       # landing point solved this many times against the terrain (_grain_ground)
const JUMP := 5.0                # m: a car moved further in one frame (reset, teleport) emits nothing that frame
const SUN_VIS_TIME := 0.3        # s: a car's new puffs go from sunlit to unlit (tunnel, covered node) over this
# look (assets/fx/puff.gdshader)
const SIXWAY_A := GamePaths.FX + "/smoke_sixway_a.png"
const SIXWAY_B := GamePaths.FX + "/smoke_sixway_b.png"
const FLIP_FIRST := Vector2(14.0, 22.0)  # random first flipbook frame (the early frames show the round source of the
                                         # simulation), then played to the last frame over the life
const FADE := Vector2(0.06, 0.25)   # fade in over x s, fade out over the last y share of the life
const ERODE_POW := 1.4           # erosion threshold (FX erode) along age^this (late)
const EDGE_SOFT := 0.2           # width of the eroded edge
const NOISE_MOD := Vector2(0.55, 1.35)   # density x mix(x, y, noise) before the threshold
const SUN_GAIN := 1.0            # sun light through the six-way maps
const SKY := Vector2(0.45, 1.0)  # sky ambient on the side facing down / up
const NEAR_FADE := Vector2(0.4, 2.5)     # m from the camera: invisible (not drawn) at x, full at y (cockpit)
const SOFT_EDGE := 0.4           # m, depth fade where a puff meets the road, the terrain or a car
const NOISE_SIZE := 256          # px, the erosion noise (R fbm body, G finer detail)
# dust's own texture (FX soft_tex; assets/fx/puff.gdshader soft_mode): a soft round body x a high-resolution, low-frequency
# seamless noise (no billows), mipmapped and linearly filtered, so a 10 m quad never looks lumpy or pixelated
const DUST_TEX_SIZE := 512       # px, seamless
const DUST_TEX_FREQ := 0.006     # FastNoiseLite frequency (per px: about 3 shapes across the texture) ...
const DUST_TEX_OCT := 4          # ... fbm octaves, each x DUST_TEX_GAIN in amplitude (low: soft, little grain)
const DUST_TEX_GAIN := 0.42
const DUST_SCALE := 0.45         # texture repeats per quad side (< 1: only large, slow shapes on one puff)
const DUST_MOD := Vector2(0.35, 1.45)    # body x mix(x, y, noise) before the erosion
const DUST_EDGE := 0.35          # width of the eroded edge (wide: a soft dissolve, no hard rims)
const DUST_FINE := 0.12          # fine grain from the erosion noise's detail channel (x 1 +- this)
const DUST_SHADE := 0.12         # top of a puff x 1 + this, bottom x 1 - this (in world up)
# stones (per rear wheel on a gravel shoulder; thrown by time, ParticleProcessMaterial)
const GRIT_AMOUNT := 20
const GRIT_LIFE := 0.9
const GRIT_SIZE := 0.07          # m
const GRIT_SPEED := Vector2(4.0, 9.0)
const GRIT_DARK := 0.45          # stone colour = dust colour x this
const GRIT_LIFT := 0.1           # m above the base (the drawn terrain under the wheel)
const GRIT_BACK := 0.3
const _FLAGS := GPUParticles3D.EMIT_FLAG_POSITION | GPUParticles3D.EMIT_FLAG_VELOCITY | GPUParticles3D.EMIT_FLAG_COLOR \
		| GPUParticles3D.EMIT_FLAG_CUSTOM

var enabled := true
var dust_color := SmokeSource.DUST_DEFAULT
var surfaces: TrackSurfaces = null   # the track's drawn terrain strips (height and class under a wheel; null: no glb)
var cars := {}                   # car key -> {"node", "grit": {wheel: GPUParticles3D}, "pos", "w": {wheel: {"p", "b", "acc"}},
                                 #             "crash_acc", "emitted": {effect: n}, "vis", "lod", "demand", "allow"}
var last := {}                   # car key -> {"smoke", "dust", "grit", "snow", "crash"}: summed strengths of the last frame
var emitters := {}               # effect -> GPUParticles3D (shared by every car)
var grains: GPUParticles3D       # the snow grains (shared by every car)
var snow_powder := SNOW_POWDER   # the powder veil on / off
var materials := {}              # effect -> its draw ShaderMaterial (assets/fx/puff.gdshader)
var heats := {}                  # car key -> SmokeSource.Heat (tyre heat; kept also while nothing smokes)
var sun: DirectionalLight3D      # the scene's sun and environment (main.gd); null: a white sun from above, grey sky
var env: Environment
var stat_usec := 0               # benchmark (main.gd --fxbench): CPU time in step() since the last stat_take() ...
var stat_puffs := 0              # ... and puffs emitted
var log_grains := false          # verify: every grain's start and ground plane into grain_log
var grain_log := []              # [{"p", "v", "size", "plane": [height at x = z = 0, dy/dx, dy/dz], "base": the same of the
                                 #   plane through the base (before 2026-12-13: what every grain landed on)}]

var _grit_proc: ParticleProcessMaterial
var _grit_draw: QuadMesh
var _warm_grit: GPUParticles3D    # warm_up: a stone emitter that emits nothing
var _rng := RandomNumberGenerator.new()
var _smoking := 0                # cars that emitted puffs in the last frame ...
var _smoking_now := 0            # ... counted in this one

func _init() -> void:
	_rng.seed = 1234
	var noise := _noise_texture()
	for k in EFFECTS:
		var e := GPUParticles3D.new(); e.name = k
		var fx: Dictionary = FX[k]
		e.amount = fx.pool
		e.lifetime = float(fx.life) * 1.3
		e.local_coords = false
		e.emitting = false           # puffs only by emit_particle (an emitting node would clear them)
		e.fixed_fps = 0
		e.draw_order = GPUParticles3D.DRAW_ORDER_VIEW_DEPTH
		e.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		e.visibility_aabb = AABB(Vector3(-20000, -2000, -20000), Vector3(40000, 4000, 40000))   # world space, everywhere
		e.process_material = _process_material(fx)
		var draw := _draw_material(fx, noise)
		var quad := QuadMesh.new(); quad.size = Vector2.ONE; quad.material = draw
		e.draw_pass_1 = quad
		emitters[k] = e; materials[k] = draw; add_child(e)
	_grit_proc = _stone_process()
	_grit_draw = _stone_quad()
	grains = _grain_emitter(); grains.name = "grains"; add_child(grains)
	_set_dust(SmokeSource.DUST_DEFAULT)

## A new road: every car's state dropped (puffs in the air fade out), the track's dust colour and its drawn terrain
## (TrackSurfaces, shared with the skid marks; cached per track, read from the glb on first use; null road = none).
func load_track(road: TrackRoad) -> void:
	clear()
	var name_ := road.track_name.to_upper() if road != null else ""
	_set_dust(SmokeSource.dust_for(name_))
	surfaces = TrackSurfaces.for_road(road)

## Every car's state gone (a new road).
func clear() -> void:
	for k in cars.keys(): end(k)
	last.clear()

## Car `car_key` gone (removed opponent): its state and stone emitters freed.
func end(car_key: String) -> void:
	if cars.has(car_key):
		(cars[car_key].node as Node).queue_free(); cars.erase(car_key)
	last.erase(car_key); heats.erase(car_key)

## Turns the effects on / off (panel, --noparticles): off emits nothing (the puffs in the air fade out).
func set_enabled(on: bool) -> void:
	enabled = on
	if not on:
		for k in cars:
			for e in cars[k].grit.values(): (e as GPUParticles3D).emitting = false

## Every effect drawn once ahead of its first use (main.gd _warm_up; `on` for a few drawn frames, then off): its pipelines and
## buffers cost up to 90 ms in one frame of the race otherwise (the stones). Nothing to see: one puff and one grain that are
## at the end of their life already (the puff with opacity 0, the grain with size 0), the stones with amount_ratio 0. No car's
## state and no random number is touched.
func warm_up(on: bool) -> void:
	if _warm_grit != null: _warm_grit.queue_free(); _warm_grit = null
	if not on or not enabled or not is_inside_tree(): return
	var cam := get_viewport().get_camera_3d()
	var at := Transform3D(Basis(), cam.global_position if cam != null else Vector3.ZERO)
	for k in EFFECTS:
		(emitters[k] as GPUParticles3D).emit_particle(at, Vector3.ZERO, Color(0, 0, 0, 0), Color(0, 1, 0, 1), _FLAGS)
	grains.emit_particle(at, Vector3.ZERO, Color(0, 0, 0, 1), Color(at.origin.y, GRAIN_LIFE, 0, -1), _FLAGS)
	_warm_grit = _grit_emitter(); _warm_grit.name = "grit_warm"; _warm_grit.transform = at; _warm_grit.amount_ratio = 0.0
	add_child(_warm_grit); _warm_grit.emitting = true

## Dust colour of a track (SmokeSource.dust_for; kept for callers).
static func dust_for(track: String) -> Color:
	return SmokeSource.dust_for(track)

## The particles of one car this frame (after its body is placed; as SkidMarks.draw).
func draw(car_key: String, t: Transform3D, mesh: CarMesh, car: CarModel, road: TrackRoad) -> void:
	step(car_key, t, mesh, car, road, get_process_delta_time())

## The game's pause (main.gd set_paused): every GPU particle system stands (speed_scale 0), the puffs and stones in
## the air included; draw() is not called meanwhile, so nothing is emitted.
func set_frozen(on: bool) -> void:
	for e: GPUParticles3D in find_children("*", "GPUParticles3D", true, false): e.speed_scale = 0.0 if on else 1.0

## draw() with an explicit frame time (verify).
func step(car_key: String, t: Transform3D, mesh: CarMesh, car: CarModel, road: TrackRoad, dt: float) -> void:
	var t0 := Time.get_ticks_usec()
	_step(car_key, t, mesh, car, road, dt)
	stat_usec += Time.get_ticks_usec() - t0

## [CPU usec, puffs] since the last call (benchmark).
func stat_take() -> Vector2i:
	var r := Vector2i(stat_usec, stat_puffs)
	stat_usec = 0; stat_puffs = 0
	return r

## LOD of a car at `p` (0 ... 1, x CAR_RATE): 1 up to LOD_NEAR m from the camera, then falling with the distance;
## x LOD_BEHIND behind the camera. 1 without a camera (verify).
func lod(p: Vector3) -> float:
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	if cam == null: return 1.0
	var cp := cam.global_position
	var k := 1.0 / (1.0 + maxf(p.distance_to(cp) - LOD_NEAR, 0.0) / LOD_DIST)
	if (p - cp).dot(-cam.global_basis.z) < -LOD_BEHIND_M: k *= LOD_BEHIND
	return k

func _step(car_key: String, t: Transform3D, mesh: CarMesh, car: CarModel, road: TrackRoad, dt: float) -> void:
	var heat: SmokeSource.Heat = heats.get(car_key)
	if heat == null:
		heat = SmokeSource.Heat.new(); heats[car_key] = heat
	if cars.has(car_key) and (cars[car_key].pos as Vector3).distance_to(t.origin) > JUMP: heat.reset()
	heat.step(car, dt)
	var src := SmokeSource.wheel_sources(car, road, t, mesh, surfaces, heat)
	var crash := SmokeSource.crash_rate(car)
	var sums := {"smoke": 0.0, "dust": 0.0, "grit": 0.0, "snow": 0.0, "crash": crash}
	for r in src:
		sums.smoke += float(r.smoke); sums.dust += float(r.dust); sums.grit += float(r.grit); sums.snow += float(r.snow)
	last[car_key] = sums
	if not cars.has(car_key):
		if not enabled or (sums.smoke + sums.dust + sums.grit + sums.snow + crash) <= 0.0: return   # built on first use
		var node := Node3D.new(); node.name = "fx_" + car_key.validate_node_name(); add_child(node)
		cars[car_key] = {"node": node, "grit": {}, "pos": t.origin, "w": {}, "crash_acc": 1.0,
				"emitted": {"smoke": 0, "dust": 0, "powder": 0, "crash": 0, "grains": 0}, "vis": -1.0, "lod": 1.0, "demand": 0.0,
				"allow": CAR_RATE}
	var c: Dictionary = cars[car_key]
	var jump: bool = (c.pos as Vector3).distance_to(t.origin) > JUMP or dt <= 0.0
	c.pos = t.origin
	var on := enabled and not jump
	# the sun's visibility of this car's new puffs: none in a tunnel or on a covered node
	var m := TrackModes.mode_at(road, car.segment) if road != null else 3
	var vis_to := 0.0 if TrackModes.is_tunnel(m) or m in TrackModes.COVERED_EXTRA else 1.0
	c.vis = vis_to if float(c.vis) < 0.0 or jump else move_toward(float(c.vis), vis_to, dt / SUN_VIS_TIME)
	# the distances of this frame, the planned puffs and the budget
	var plan := []                   # [wheel source, effect, distance, spacing]
	var n_plan := 0.0
	for r in src:
		var ws: Dictionary = c.w.get(r.key, {})
		if ws.is_empty():
			ws = {"p": r.pos, "b": r.base, "acc": {}}; c.w[r.key] = ws
		for k in PUFF_SOURCE:
			var s: float = r[PUFF_SOURCE[k]]
			if k == "powder" and (not snow_powder or float(r.ground) < POWDER_V): s = 0.0
			if s <= (SMOKE_EPS if k == "smoke" else DUST_EPS if k == "dust" else 0.0) or not on:
				ws.acc[k] = 1.0          # the next start emits at once
				continue
			var d: float = ((r.slip as Vector3).length() if k == "smoke" else float(r.ground)) * dt
			if d <= 0.0: continue
			var sp: float = FX[k].spacing
			if k == "smoke": sp /= lerpf(SMOKE_RATE.x, SMOKE_RATE.y, s)
			elif k == "dust": sp /= lerpf(DUST_RATE.x, DUST_RATE.y, s)
			plan.append([r, k, d, sp])
			n_plan += d / sp
	var crash_n := 0.0
	if crash > 0.0 and on:
		c.crash_acc = float(c.crash_acc) + CRASH_RATE * dt
		crash_n = floorf(c.crash_acc)
	else:
		c.crash_acc = 1.0
	c.lod = lod(t.origin)
	c.demand = (n_plan + crash_n) / dt if dt > 0.0 else 0.0
	var cap := minf(float(c.allow), CAR_RATE * float(c.lod)) * dt
	var thin := maxf(1.0, (n_plan + crash_n) / maxf(cap, 1.0))
	var size_k := minf(sqrt(thin), LOD_SIZE_MAX)
	var alpha_k := minf(thin / (size_k * size_k), ALPHA_COMP)
	var emitted := 0
	for pl in plan:
		emitted += _emit_path(c, pl[0], pl[1], pl[2], pl[3] * thin, alpha_k, size_k, dt)
	if crash_n > 0.0:
		var p := t * SmokeSource.smoke_point(mesh, car)
		var n := int(crash_n / thin) if thin > 1.0 else int(crash_n)
		c.crash_acc = float(c.crash_acc) - crash_n
		for i in n:
			_puff("crash", c, p, Vector3.ZERO, Vector3.ZERO, Vector3.UP, alpha_k, dt * float(i) / maxf(n, 1), size_k)
		emitted += n
	for r in src:
		emitted += _emit_grains(c, r, dt, on, car.segment)
	for r in src:
		(c.w[r.key] as Dictionary).p = r.pos; (c.w[r.key] as Dictionary).b = r.base
	if emitted > 0: _smoking_now += 1
	# stones: per rear wheel, by time
	var b := t.basis.orthonormalized()
	for r in src:
		var rate: float = r.grit if on else 0.0
		var e: GPUParticles3D = c.grit.get(r.key)
		if e == null and rate <= 0.0: continue
		var xf := Transform3D(b, (r.base as Vector3) - b.z * GRIT_BACK + b.y * GRIT_LIFT)
		if e == null:
			e = _grit_emitter(); e.name = "grit_" + str(r.key); e.transform = xf
			c.grit[r.key] = e; (c.node as Node3D).add_child(e)
		e.global_transform = xf          # moved also while idle (the inherited velocity comes from its motion)
		if rate > 0.0: e.amount_ratio = rate
		if e.emitting != (rate > 0.0): e.emitting = rate > 0.0

## Once per frame after every car's draw (main.gd draws them in its own _process, before its children's): the next
## frame's budget and the light uniforms from the scene.
func _process(_dt: float) -> void:
	_smoking = _smoking_now; _smoking_now = 0
	share_budget()
	_light()

## The shared budget (BUDGET_RATE puffs per second) handed out by this frame's demands and LODs: every car gets at most
## its demand and CAR_RATE x its LOD; first a share of what is left in proportion to the LOD, what the satisfied cars
## leave goes to the others (a few passes). Sets every car's "allow" (puffs per second) for its next step.
func share_budget() -> void:
	var want := {}
	for k in cars:
		var c: Dictionary = cars[k]
		var lim := CAR_RATE * float(c.lod)
		c.allow = lim
		if float(c.demand) > 0.0: want[k] = minf(float(c.demand), lim)
	var left := BUDGET_RATE
	for _pass in 4:
		if want.is_empty(): break
		var wsum := 0.0
		for k in want: wsum += float(cars[k].lod)
		var done := []
		for k in want:
			var share := left * float(cars[k].lod) / maxf(wsum, 1e-6)
			if float(want[k]) <= share: done.append(k)
			else: cars[k].allow = share
		if done.is_empty(): break
		for k in done:
			left -= float(want[k]); cars[k].allow = maxf(float(cars[k].allow), float(want[k])); want.erase(k)

## The light uniforms of every draw material from the scene: the sun's direction and colour x energy, the ambient.
func _light() -> void:
	var sd := Vector3(0.3, 0.9, 0.3).normalized(); var sl := Vector3.ONE; var am := Vector3(0.3, 0.3, 0.3)
	if sun != null:
		sd = sun.global_basis.z.normalized()
		var lc := sun.light_color.srgb_to_linear() * (sun.light_energy if sun.is_visible_in_tree() else 0.0)
		sl = Vector3(lc.r, lc.g, lc.b)
	if env != null:
		var ac := env.ambient_light_color.srgb_to_linear() * env.ambient_light_energy
		am = Vector3(ac.r, ac.g, ac.b)
	for k in materials:
		var m: ShaderMaterial = materials[k]
		m.set_shader_parameter("sun_dir", sd); m.set_shader_parameter("sun_light", sl); m.set_shader_parameter("ambient", am)

## Emits the puffs of one wheel and effect along the base's path of this frame (SmokeSource: the contact point, on a
## shoulder the drawn ground under it): one every `sp` m of the distance `d`, carried over between frames. Returns how
## many.
func _emit_path(c: Dictionary, r: Dictionary, k: String, d: float, sp: float, alpha_k: float, size_k: float,
		dt: float) -> int:
	var ws: Dictionary = c.w[r.key]
	var vc := ((r.pos as Vector3) - (ws.p as Vector3)) / dt   # the contact point's velocity
	var p0: Vector3 = ws.b                            # the puffs start along the base's path (on the drawn ground)
	var p1: Vector3 = r.base
	var acc: float = float(ws.acc.get(k, 1.0)) * sp + d   # distance since the last puff (stored in spacings)
	var n := 0
	var fx: Dictionary = FX[k]
	var strength: float = r[PUFF_SOURCE[k]]
	# smoke: pushed along the slip (the tyre surface drags it); dust, powder: thrown backwards by the ground speed
	var push: Vector3 = (r.slip as Vector3) * float(fx.push) if k == "smoke" \
			else -(r.fwd as Vector3) * float(r.ground) * float(fx.push)
	if push.length() > float(fx.push_max): push = push.normalized() * float(fx.push_max)
	var v0 := vc * float(fx.inherit) + push
	var ak := alpha_k * (lerpf(SMOKE_ALPHA.x, SMOKE_ALPHA.y, strength) if k == "smoke"
			else lerpf(DUST_ALPHA.x, DUST_ALPHA.y, strength) if k == "dust" else lerpf(0.6, 1.0, strength))
	var sk := size_k * (lerpf(SMOKE_SIZE.x, SMOKE_SIZE.y, strength) if k == "smoke" else 1.0)
	var fwd: Vector3 = r.fwd
	var up: Vector3 = r.up
	# outward: across the car, away from its centre line on this wheel's side (dust billows out beside the car)
	var out := Vector3.ZERO
	if float(fx.get("out", 0.0)) > 0.0:
		var side := up.cross(fwd).normalized()
		out = side if side.dot((r.pos as Vector3) - (c.pos as Vector3)) >= 0.0 else -side
	while acc >= sp and n < 64:
		acc -= sp
		var f := clampf(1.0 - acc / d, 0.0, 1.0)         # where along this frame's path the puff is due
		_puff(k, c, p0.lerp(p1, f), v0, fwd, up, ak, (1.0 - f) * dt, sk, out)
		n += 1
	ws.acc[k] = acc / sp
	return n

## One puff of effect `k` at `pos` (a wheel source's base or `smok`) with velocity `vel` (+ the effect's start upwards),
## `age` s old already, `size_k` x the effect's size.
func _puff(k: String, c: Dictionary, pos: Vector3, vel: Vector3, fwd: Vector3, up: Vector3, alpha_k: float, age: float,
		size_k := 1.0, out := Vector3.ZERO) -> void:
	var fx: Dictionary = FX[k]
	var jit: float = fx.jitter
	var j := Vector3(_rng.randf_range(-jit, jit), _rng.randf_range(-0.3 * jit, 0.3 * jit), _rng.randf_range(-jit, jit))
	var sp: float = fx.get("spread", 0.1)
	var v := vel + up * float(fx.up) + Vector3(_rng.randf_range(-sp, sp), 0, _rng.randf_range(-sp, sp))
	if out != Vector3.ZERO: v += out * float(fx.get("out", 0.0)) * _rng.randf_range(0.5, 1.5)
	var p := pos + up * float(fx.lift) - fwd * float(fx.back) + out * float(fx.get("out_off", 0.0)) + j + v * age
	var col := Color(float(c.vis), 0.0, 0.0, clampf(float(fx.alpha) * alpha_k, 0.0, 1.0))
	var custom := Color(_rng.randf() * TAU, age / float(fx.life), _rng.randf(), size_k)
	(emitters[k] as GPUParticles3D).emit_particle(Transform3D(Basis(), p), v, col, custom, _FLAGS)
	c.emitted[k] = int(c.emitted[k]) + 1
	stat_puffs += 1

## Puffs emitted so far by a car, per effect (verify, debug).
func emitted(car_key: String) -> Dictionary:
	return (cars[car_key].emitted as Dictionary).duplicate() if cars.has(car_key) \
			else {"smoke": 0, "dust": 0, "powder": 0, "crash": 0, "grains": 0}

## Emits the snow grains of one wheel along the base's path of this frame: a burst of GRAIN_BURST every GRAIN_SPACING
## / strength / LOD m of the ground distance (carried over between frames), thrown backwards and up from the wheel
## (GRAIN_SPEED, GRAIN_ELEV, GRAIN_SPREAD; each grain +- GRAIN_JITTER around its burst) plus GRAIN_INHERIT of the
## contact point's velocity. Each burst carries its own ground plane (_grain_ground: the drawn terrain where it will
## land, solved for the burst's velocity; assets/fx/grain_process.gdshader lands every grain there). Returns how many grains.
func _emit_grains(c: Dictionary, r: Dictionary, dt: float, on: bool, seg: int) -> int:
	var ws: Dictionary = c.w[r.key]
	var s: float = r.snow
	if s <= 0.0 or not on or dt <= 0.0:
		ws.acc["grains"] = _rng.randf()   # the next start emits after a random share of the spacing
		return 0
	var d: float = float(r.ground) * dt
	if d <= 0.0: return 0
	var sp := GRAIN_SPACING / (s * maxf(float(c.lod), 0.05))
	var acc: float = float(ws.acc.get("grains", 0.0)) * sp + d
	var vc := ((r.pos as Vector3) - (ws.p as Vector3)) / dt
	var p0: Vector3 = ws.b
	var p1: Vector3 = r.base
	var fwd: Vector3 = r.fwd
	var up: Vector3 = r.up
	var side := up.cross(fwd).normalized()
	var n_up := up if up.y > 0.2 else Vector3.UP
	var gx := -n_up.x / n_up.y
	var gz := -n_up.z / n_up.y
	var n := 0
	var bursts := 0
	while acc >= sp and bursts < 32:
		acc -= sp
		bursts += 1
		var f := clampf(1.0 - acc / d, 0.0, 1.0)
		var age := (1.0 - f) * dt
		var b := p0.lerp(p1, f)
		var el := deg_to_rad(_rng.randf_range(GRAIN_ELEV.x, GRAIN_ELEV.y))
		var spd := _rng.randf_range(GRAIN_SPEED.x, GRAIN_SPEED.y) * lerpf(0.6, 1.0, s)
		var v := vc * GRAIN_INHERIT - fwd * spd * cos(el) + up * spd * sin(el) \
				+ side * _rng.randf_range(-GRAIN_SPREAD, GRAIN_SPREAD)
		var p := b + up * GRAIN_LIFT - fwd * GRAIN_BACK + side * _rng.randf_range(-0.1, 0.1)
		var base := [b.y - gx * b.x - gz * b.z, gx, gz]   # the plane through the base, tilted like the car
		var pl := _grain_ground(seg, p + v * age, v, 0.25 * GRAIN_SIZE.y, base)
		for j in GRAIN_BURST:
			var vj := v + Vector3(_rng.randf_range(-1.0, 1.0), _rng.randf_range(-1.0, 1.0),
					_rng.randf_range(-1.0, 1.0)) * GRAIN_JITTER
			var pj := p + side * _rng.randf_range(-0.08, 0.08) + vj * age
			var size := _rng.randf_range(GRAIN_SIZE.x, GRAIN_SIZE.y) * lerpf(0.8, 1.0, s)
			var col := Color(pl[1], pl[2], size, 1.0)
			var custom := Color(pl[0], age, _rng.randf(), -1.0)
			grains.emit_particle(Transform3D(Basis(), pj), vj, col, custom, _FLAGS)
			if log_grains: grain_log.append({"p": pj, "v": vj, "size": size, "plane": pl, "base": base, "seg": seg})
			n += 1
	ws.acc["grains"] = acc / sp
	c.emitted.grains = int(c.emitted.grains) + n
	return n

## Height at time t (s) of a grain thrown from height y with vertical speed vy, under gravity with the linear air drag
## GRAIN_DRAG (as assets/fx/grain_process.gdshader), and the share of the horizontal start speed travelled: [y(t), x(t) / vx].
static func _grain_fly(y: float, vy: float, t: float) -> Vector2:
	var k := GRAIN_DRAG
	var g := 9.8
	var e := (1.0 - exp(-k * t)) / k
	return Vector2(y + (vy + g / k) * e - g * t / k, e)

## The GROUND PLANE a grain lands on: [height at x = z = 0, dy/dx, dy/dz]. Its flight from `p` with `v` (gravity, drag)
## is solved for the time it reaches the plane (`rest` m above it; Newton steps on the analytic flight), the drawn
## terrain looked up where it comes down (TrackSurfaces.lookup: the strip's height and the triangle's normal there),
## and solved again against that plane (GRAIN_LAND_ITER times). Without a terrain strip there: `fallback` (the plane
## through the wheel's base). CPU, once per burst at the emission (about two lookups).
func _grain_ground(seg: int, p: Vector3, v: Vector3, rest: float, fallback: Array) -> Array:
	var pl := fallback
	if surfaces == null: return pl
	for it in GRAIN_LAND_ITER:
		# time of the landing on pl: the downward root of y(t) = plane(x(t), z(t)) + rest
		var h0 := p.y - (float(pl[0]) + float(pl[1]) * p.x + float(pl[2]) * p.z + rest)
		var t := (v.y + sqrt(maxf(v.y * v.y + 2.0 * 9.8 * h0, 0.0))) / 9.8   # without drag and slope: the start
		for i in 4:
			var fy := _grain_fly(p.y, v.y, t)
			var gy: float = float(pl[0]) + float(pl[1]) * (p.x + v.x * fy.y) + float(pl[2]) * (p.z + v.z * fy.y) + rest
			var h := fy.x - gy
			var dvy := (v.y + 9.8 / GRAIN_DRAG) * exp(-GRAIN_DRAG * t) - 9.8 / GRAIN_DRAG   # dy/dt
			var dg := (float(pl[1]) * v.x + float(pl[2]) * v.z) * exp(-GRAIN_DRAG * t)       # d(ground)/dt
			var dd := dvy - dg
			if dd > -0.1: dd = -0.1                    # always step towards the later, downward crossing
			t = clampf(t - h / dd, 0.02, GRAIN_LIFE)
		var e := _grain_fly(p.y, v.y, t).y
		var q := Vector3(p.x + v.x * e, 0.0, p.z + v.z * e)
		q.y = float(pl[0]) + float(pl[1]) * q.x + float(pl[2]) * q.z
		var k := surfaces.lookup(seg, q)
		if k < 0 or k == TrackSurfaces.CLEAR: return pl
		var nn := surfaces.hit_n if surfaces.hit_n.y > 0.2 else Vector3.UP
		var sx := -nn.x / nn.y
		var sz := -nn.z / nn.y
		pl = [surfaces.hit_y - sx * q.x - sz * q.z, sx, sz]
	return pl

## Number of stone emitters emitting now (verify, debug).
func grit_emitting(car_key: String) -> int:
	var n := 0
	if not cars.has(car_key): return 0
	for e in cars[car_key].grit.values():
		if (e as GPUParticles3D).emitting: n += 1
	return n

func _set_dust(col: Color) -> void:
	dust_color = col
	(materials.dust as ShaderMaterial).set_shader_parameter("tint", col.lerp(Color.WHITE, DUST_LIGHTEN))
	_grit_proc.color = Color(col.r * GRIT_DARK, col.g * GRIT_DARK, col.b * GRIT_DARK)

static func _process_material(fx: Dictionary) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load(GamePaths.FX + "/puff_process.gdshader")
	m.set_shader_parameter("life", fx.life)
	m.set_shader_parameter("size", fx.size)
	m.set_shader_parameter("grow_pow", fx.grow_pow)
	m.set_shader_parameter("drag", fx.drag)
	m.set_shader_parameter("wind", WIND)
	m.set_shader_parameter("rise", fx.rise)
	m.set_shader_parameter("spin", SPIN)
	m.set_shader_parameter("size_vary", SIZE_VARY)
	m.set_shader_parameter("rise_vary", RISE_VARY)
	return m

## The draw material of one effect (assets/fx/puff.gdshader): its colour, erosion and fade in; the light uniforms follow
## every frame (_light).
static func _draw_material(fx: Dictionary, noise: Texture2D) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load(GamePaths.FX + "/puff.gdshader")
	m.set_shader_parameter("sixway_a", load(SIXWAY_A))
	m.set_shader_parameter("sixway_b", load(SIXWAY_B))
	m.set_shader_parameter("noise_tex", noise)
	m.set_shader_parameter("tint", fx.color)
	m.set_shader_parameter("flip_first", FLIP_FIRST)
	m.set_shader_parameter("fade_in", float(fx.get("fade_in", FADE.x)) / float(fx.life))
	m.set_shader_parameter("fade_out", FADE.y)
	m.set_shader_parameter("erode", fx.erode)
	m.set_shader_parameter("erode_pow", ERODE_POW)
	m.set_shader_parameter("edge_soft", EDGE_SOFT)
	m.set_shader_parameter("noise_mod", NOISE_MOD)
	m.set_shader_parameter("sun_gain", SUN_GAIN)
	m.set_shader_parameter("sky", fx.get("sky", SKY))
	m.set_shader_parameter("aspect", fx.get("aspect", Vector2.ONE))
	m.set_shader_parameter("contrast", fx.get("contrast", 1.0))
	m.set_shader_parameter("flat_light", fx.get("flat", 0.6))
	m.set_shader_parameter("near_fade", NEAR_FADE)
	m.set_shader_parameter("soft_edge", fx.get("soft", SOFT_EDGE))
	m.set_shader_parameter("near_size", fx.get("near_size", 0.0))
	if fx.get("soft_tex", false):
		m.set_shader_parameter("soft_mode", true)
		m.set_shader_parameter("soft_tex", _dust_texture())
		m.set_shader_parameter("soft_scale", DUST_SCALE)
		m.set_shader_parameter("soft_mod", DUST_MOD)
		m.set_shader_parameter("soft_edge_w", DUST_EDGE)
		m.set_shader_parameter("soft_fine", DUST_FINE)
		m.set_shader_parameter("soft_shade", DUST_SHADE)
	return m

## Dust's own texture (DUST_TEX_SIZE px, seamless, one channel): a low-frequency fbm simplex noise with few, weak
## octaves (large soft shapes, a little grain, no billows), normalised to 0 ... 1, mipmapped (linear filtering in the
## shader). Built once.
static var _dust_tex: ImageTexture
static func _dust_texture() -> ImageTexture:
	if _dust_tex != null: return _dust_tex
	var n := FastNoiseLite.new(); n.seed = 23; n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.frequency = DUST_TEX_FREQ; n.fractal_type = FastNoiseLite.FRACTAL_FBM; n.fractal_octaves = DUST_TEX_OCT
	n.fractal_gain = DUST_TEX_GAIN
	var img := n.get_seamless_image(DUST_TEX_SIZE, DUST_TEX_SIZE, false, false, 0.1, true)
	img.generate_mipmaps()
	_dust_tex = ImageTexture.create_from_image(img)
	return _dust_tex

## Own seamless erosion noise (NOISE_SIZE px): R fbm simplex (5 octaves, the body), G finer fbm (detail).
static func _noise_texture() -> ImageTexture:
	var s := NOISE_SIZE
	var a := FastNoiseLite.new(); a.seed = 7; a.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	a.frequency = 0.022; a.fractal_type = FastNoiseLite.FRACTAL_FBM; a.fractal_octaves = 5
	var b := FastNoiseLite.new(); b.seed = 41; b.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	b.frequency = 0.06; b.fractal_type = FastNoiseLite.FRACTAL_FBM; b.fractal_octaves = 3
	var ia := a.get_seamless_image(s, s, false, false, 0.1, true)
	var ib := b.get_seamless_image(s, s, false, false, 0.1, true)
	var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
	for y in s:
		for x in s:
			img.set_pixel(x, y, Color(ia.get_pixel(x, y).r, ib.get_pixel(x, y).r, 0.0, 1.0))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

func _grit_emitter() -> GPUParticles3D:
	var e := GPUParticles3D.new()
	e.local_coords = false
	e.amount = GRIT_AMOUNT
	e.lifetime = GRIT_LIFE
	e.randomness = 0.5
	e.fixed_fps = 0
	e.process_material = _grit_proc
	e.draw_pass_1 = _grit_draw
	e.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	e.visibility_aabb = AABB(Vector3(-120, -20, -120), Vector3(240, 60, 240))
	e.emitting = false
	return e

## The stones' process material (as before the smoke rework): thrown along (0, 0.7, -1) of the emitter frame within
## 25 deg at GRIT_SPEED, gravity, 0.8 of the emitter's velocity, fade in within 3 % of the life, out from 40 %.
static func _stone_process() -> ParticleProcessMaterial:
	var m := ParticleProcessMaterial.new()
	m.direction = Vector3(0, 0.7, -1).normalized(); m.spread = 25.0
	m.initial_velocity_min = GRIT_SPEED.x; m.initial_velocity_max = GRIT_SPEED.y
	m.gravity = Vector3(0, -9.8, 0)
	m.damping_min = 0.0; m.damping_max = 0.0
	m.inherit_velocity_ratio = 0.8
	m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE; m.emission_sphere_radius = 0.05
	m.angle_min = 0.0; m.angle_max = 360.0
	m.angular_velocity_min = -40.0; m.angular_velocity_max = 40.0
	m.scale_min = 0.7; m.scale_max = 1.2
	var sc := Curve.new(); sc.add_point(Vector2(0, 1.0)); sc.add_point(Vector2(1, 1.0))
	var sct := CurveTexture.new(); sct.curve = sc; m.scale_curve = sct
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 0)); g.set_color(1, Color(1, 1, 1, 0))
	g.add_point(0.03, Color(1, 1, 1, 1.0)); g.add_point(0.4, Color(1, 1, 1, 0.7))
	var gt := GradientTexture1D.new(); gt.gradient = g; m.color_ramp = gt
	return m

## Billboard quad of GRIT_SIZE m with an own 16 px stone (an irregular blob, lighter on top), alpha scissor, lit.
static func _stone_quad() -> QuadMesh:
	var s := 16
	var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
	var noise := FastNoiseLite.new(); noise.seed = 3; noise.frequency = 0.35
	for y in s:
		for x in s:
			var d := Vector2(x + 0.5 - s / 2.0, y + 0.5 - s / 2.0).length() / (s / 2.0)
			var edge := 0.75 + 0.25 * noise.get_noise_2d(x, y)
			var l := clampf(1.0 - 0.5 * float(y) / s + 0.2 * noise.get_noise_2d(x + 50, y), 0.3, 1.0)
			img.set_pixel(x, y, Color(l, l, l, 1.0 if d < edge else 0.0))
	img.generate_mipmaps()
	var q := QuadMesh.new(); q.size = Vector2(GRIT_SIZE, GRIT_SIZE)
	var sm := StandardMaterial3D.new()
	sm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	sm.billboard_keep_scale = true
	sm.vertex_color_use_as_albedo = true
	sm.albedo_texture = ImageTexture.create_from_image(img)
	sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR; sm.alpha_scissor_threshold = 0.5
	sm.roughness = 1.0
	sm.disable_receive_shadows = true
	q.material = sm
	return q

## The shared snow grain emitter: GRAIN_POOL crumbs, moved by assets/fx/grain_process.gdshader, drawn as an irregular
## low-poly crumb (_grain_mesh), lit, opaque, no shadow.
func _grain_emitter() -> GPUParticles3D:
	var e := GPUParticles3D.new()
	e.amount = GRAIN_POOL
	e.lifetime = GRAIN_LIFE * 1.1
	e.local_coords = false
	e.emitting = false
	e.fixed_fps = 0
	e.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	e.visibility_aabb = AABB(Vector3(-20000, -2000, -20000), Vector3(40000, 4000, 40000))
	var m := ShaderMaterial.new()
	m.shader = load(GamePaths.FX + "/grain_process.gdshader")
	m.set_shader_parameter("life", GRAIN_LIFE)
	m.set_shader_parameter("crumble", GRAIN_CRUMBLE)
	m.set_shader_parameter("drag", GRAIN_DRAG)
	m.set_shader_parameter("tumble", GRAIN_TUMBLE)
	e.process_material = m
	e.draw_pass_1 = _grain_mesh()
	return e

## A small irregular crumb of about diameter 1 (an icosahedron, 20 faces, its vertices pushed in and out by noise,
## GRAIN_BUMP), smooth normals (averaged per vertex),
## a matte blue-grey snow colour (GRAIN_COLOR, roughness 1; no vertex colour: the particle COLOR carries the ground
## plane and would tint it): packed snow, not a stone. Lit by the scene.
static func _grain_mesh() -> ArrayMesh:
	var t := (1.0 + sqrt(5.0)) / 2.0
	var vs: Array[Vector3] = [Vector3(-1, t, 0), Vector3(1, t, 0), Vector3(-1, -t, 0), Vector3(1, -t, 0),
		Vector3(0, -1, t), Vector3(0, 1, t), Vector3(0, -1, -t), Vector3(0, 1, -t),
		Vector3(t, 0, -1), Vector3(t, 0, 1), Vector3(-t, 0, -1), Vector3(-t, 0, 1)]
	var fs := [[0, 11, 5], [0, 5, 1], [0, 1, 7], [0, 7, 10], [0, 10, 11], [1, 5, 9], [5, 11, 4], [11, 10, 2],
		[10, 7, 6], [7, 1, 8], [3, 9, 4], [3, 4, 2], [3, 2, 6], [3, 6, 8], [3, 8, 9], [4, 9, 5], [2, 4, 11],
		[6, 2, 10], [8, 6, 7], [9, 8, 1]]
	var faces := fs                                # 20 faces: a crumb of 1 ... 3 cm needs no more
	var noise := FastNoiseLite.new(); noise.seed = 11; noise.frequency = 1.6
	for i in vs.size():
		var u := vs[i].normalized()
		var bump := noise.get_noise_3dv(u)
		vs[i] = u * 0.5 * (1.0 + GRAIN_BUMP * bump)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in vs.size():
		st.add_vertex(vs[i])
	for f in faces:
		for i in [0, 2, 1]: st.add_index(f[i])     # counter-clockwise seen from outside (Godot: clockwise front)
	st.generate_normals()                          # indexed: averaged over the shared vertices (smooth)
	var mesh := st.commit()
	var sm := StandardMaterial3D.new()
	sm.albedo_color = GRAIN_COLOR
	sm.roughness = 1.0
	sm.disable_receive_shadows = true
	mesh.surface_set_material(0, sm)
	return mesh
