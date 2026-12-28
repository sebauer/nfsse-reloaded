## Remastered, grass (Reloaded only, EXPERIMENTAL, follows RemasteredMaterial.enabled: --remastered; docs/GRAPHICS.md
## "Remastered"): a dense meadow of single blades on the terrain's grass, shaped, bent and moved by the wind in the
## vertex shader.
##
## The blade shader is adapted from GodotGrass by Ethan Truong (2Retr0), https://github.com/2Retr0/GodotGrass, MIT
## licence (data/remastered/LICENSE-GodotGrass.txt): its blade shaping (per-blade hashes, clump noise for height, turn and
## bend), its wind (two scrolling noise fields: direction and strength, so gusts travel across the field as waves,
## with the turbulence running up the blade) and its view-space thickening of blades seen edge-on. Ours: the
## placement on the track's terrain, the level of detail and the lighting.
##
## Dense where it counts (since the stabilisation round, 2026-12-16; before: 57 blades per m², thinned by a random
## number per blade in the shader, every blade's vertices processed at every distance): how closed a meadow looks
## goes by blades x width x height per m² seen at the view's angle, so right before the camera (looking down) it
## takes some 300 thin blades per m², at 30 m a tenth of that, wider. So:
##   - a PATCH (one MultiMesh instance) is BLADES blade roots on a disc, in random order, each with its rank
##     (0 ... 1); `keep(distance)` = (KEEP.x / distance) ^ KEEP.y, at least KEEP.z, says which share of the blades
##     stands at a distance: a blade stands while keep > its rank and GROWS out of the ground over the last bit
##     (no blade ever appears or vanishes at full size: nothing pops), the others get wider as blades go;
##   - the patch mesh exists in LODS.size() versions: all the blades with 5 triangles, the first 40 % with 3,
##     the first 15 % and 5 % as one triangle. Patches are sorted into CELL m squares of ground; a cell draws the
##     smallest version that still holds every blade standing anywhere in it (by its distance: _make_cell),
##     so blades that do not stand cost nothing, and the change of version is invisible (it only drops blades that
##     are in the ground).
## Lighting and colour: a blade is lit with the TERRAIN's normal, not its own, and coloured with the ground's own
## colour there (the game texel, as the Remastered terrain shows it), darker at the root, a little light through the
## tip; over BLEND m the blade's own colour and sheen give way to the ground's, towards RANGE the blades sink into the
## ground: no edge. A blade is never narrower than MIN_PX pixels at its root: thinner ones flicker under FSR 2
## (docs/GRAPHICS.md "Flicker of a still picture").
##
## Where: as the terrain's table says (data/remastered/<T>.json "materials"): class "grass", and the grass part of a
## two-layer material ("b": "grass": where the game texture's mask says grass, as the terrain shader blends it).
## Never on asphalt, gravel, rock, sand or the sea, never inside the road's verges (+ ROAD_CLEAR), not on faces
## steeper than MIN_UP, up to REACH from the centre line.
## Planted per track chunk (24 m of road) for the chunks within AROUND of the camera's: at load all at once, while
## driving in a worker thread (the patches are worked out there from the triangles read at load, the MultiMeshes
## made a few per frame when it is done), so a new chunk costs no frame; chunks further than AROUND + 2 are freed.
##
## main.gd keeps one instance (`remastered_grass`): apply() after RemasteredMaterial.apply_to, update() every frame.
class_name RemasteredGrass
extends RefCounted

const DENSITY := 1.5             # patches per m² of grass ground at "Grass density" 1 (x BLADES blades each: 336 / m²)
const BLADES := 224              # blades per patch
const PATCH_R := 0.8             # m radius of a patch (the blades' roots)
const LODS := [[1.0, 3], [0.4, 2], [0.15, 1], [0.05, 1]]   # versions of the patch: [share of the blades, segments per blade]
const KEEP := Vector3(9.0, 1.25, 0.035)   # all blades within x m, then x (x / distance) ^ y, never below z
const CELL := 12.0               # m: the squares of ground the patches are drawn by (one version of the patch each)
const REACH := 95.0              # m from the road's centre line up to which grass is planted (all the terrain there is)
const SPARSE := Vector3(25.0, 70.0, 0.5)  # from x to y m off the centre line the planting thins out to this fraction
const ROAD_CLEAR := 0.5          # m beyond the road's verge that stay free
const MIN_UP := 0.55             # the ground's normal must point up at least this much (no grass on walls)
const AROUND := 6                # chunks (24 m each) planted before and behind the camera's
const RANGE := 125.0             # m from the camera at which the blades have sunk into the ground (from 0.7 x on)
const BLADE_W := 0.02            # m width of a blade at its root (x up to WIDEN where few blades stand)
const WIDEN := Vector2(0.55, 4.5)   # a blade's width x (1 / keep) ^ x, at most y
const BLADE_H := Vector2(0.2, 0.62)   # m blade height from ... to (clump noise)
const MIN_PX := 1.5              # a blade is never narrower than this many pixels at its root (far blades: thinner ones flicker)
const BLEND := Vector2(30.0, 90.0)   # m from the camera over which a blade's own colour and sheen give way to the ground's
const WIND := 1.0                # wind speed (0 = still)
const DENSITY_MAX := 2.0         # the panel's "Grass density" 0 ... this
const JOBS := 2                  # chunks planted at a time in worker threads
const PER_FRAME := 3             # cells of a finished chunk made per frame

const SHADER := """
// Grass blades. Adapted from GodotGrass (c) 2024 Ethan Truong, MIT licence (data/remastered/LICENSE-GodotGrass.txt),
// https://github.com/2Retr0/GodotGrass assets/shaders/spatial/grass.gdshader: see remastered_grass.gd.
shader_type spatial;
render_mode cull_disabled, world_vertex_coords;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;   // clumps and wind
uniform float wind_speed = 1.0;
uniform float range = 125.0;
uniform vec3 keep_par = vec3(9.0, 1.25, 0.035);
uniform vec2 widen = vec2(0.55, 4.5);
uniform float blade_w = 0.02;
uniform vec2 blade_h = vec2(0.2, 0.62);
uniform float min_px = 1.5;            // a blade is at least this many pixels wide at its root
uniform vec2 blend = vec2(30.0, 90.0); // m: the blade's own colour and sheen give way to the ground's from x to y
uniform sampler2D macro_tex : filter_linear_mipmap, repeat_enable;   // RemasteredMaterial.noise(): the ground's macro colour
uniform vec3 macro_dry = vec3(1.0);    // as the grass ground's (RemasteredMaterial.SHADER macro_dry / macro_lush)
uniform vec3 macro_lush = vec3(1.0);
uniform float macro_m = 420.0;
uniform vec3 ground_mul = vec3(1.0);   // look variant: x the ground's colour (RemasteredMaterial.class_mul("grass"))
uniform vec3 fresh_k = vec3(0.8, 1.1, 0.66);   // x the ground's colour: fresh blades (look variant "grass": "fresh")
uniform vec3 dry_k = vec3(1.2, 1.1, 0.72);     // ... dry blades ("dry")
uniform vec3 blade_back = vec3(0.16, 0.2, 0.06);   // light through a blade's tip ("back")
varying vec3 ground;        // the ground's colour (linear)
varying vec3 n_ground;      // the terrain's normal (world)
varying float dryness;
varying float away;         // 0 near ... 1 at the range: the blade's own colour gives way to the ground's
varying float shade;        // how deep the blade's foot stands among its neighbours (0 none ... 1 dense)

mat3 rotate_x(float angle) {
	float s = sin(angle), c = cos(angle);
	return mat3(vec3(1, 0, 0), vec3(0, c, s), vec3(0, -s, c));
}
mat3 rotate_y(float angle) {
	float s = sin(angle), c = cos(angle);
	return mat3(vec3(c, 0, -s), vec3(0, 1, 0), vec3(s, 0, c));
}
""" + RemasteredMaterial.MACRO_CODE + """
float ease_in_quartic(float x) { float a = x * x; return a * a; }

void vertex() {
	// VERTEX = the blade's root (world); UV = across the blade, 1 - height; UV2 = the blade's rank in its patch
	// (0 ... 1: which blades stand at which distance) and a random number; INSTANCE_CUSTOM.rgb = the ground's
	// colour (sRGB)
	vec3 root = VERTEX;
	float height_factor = 1.0 - UV.y;
	float rank = UV2.x;
	float hash0 = fract(sin(dot(root.xz, vec2(12.9898, 78.233))) * 43758.5453);
	float hash1 = UV2.y;
	float clump0 = texture(noise_tex, root.zx * 0.075).x;
	float clump2 = texture(noise_tex, -root.zx * 0.035).x;
	ground = pow(INSTANCE_CUSTOM.rgb, vec3(2.2)) * ground_mul * mix(macro_lush, macro_dry, macro_patch(macro_tex, root.xz, macro_m));
	n_ground = normalize(MODEL_MATRIX[1].xyz);
	// dry and fresh in patches of some metres, each blade a little on its own
	dryness = clamp(mix(texture(noise_tex, root.xz * 0.011 + 0.37).x, hash1, 0.35), 0.0, 1.0);

	vec3 camera_offset = root - CAMERA_POSITION_WORLD;
	float dist = length(camera_offset);
	// level of detail per blade: the share `keep` of the blades stands at this distance (those of the lowest rank),
	// each growing out of the ground as its turn comes; the fewer stand, the wider they are
	float keep = clamp(pow(keep_par.x / max(dist, 0.01), keep_par.y), keep_par.z, 1.0);
	float fade = 1.0 - smoothstep(range * 0.7, range, dist);
	float grown = smoothstep(rank, rank * 1.35 + 0.012, keep) * fade;
	away = smoothstep(blend.x, blend.y, dist);
	shade = keep;
	if (grown <= 0.0) { VERTEX = root; NORMAL = n_ground; } else {
		float h = mix(blade_h.x, blade_h.y, mix(hash0, clump0, 0.65)) * grown;
		float w = blade_w * mix(0.6, 1.0, hash1) * min(pow(1.0 / keep, widen.x), widen.y) * sqrt(grown);
		float px_m = 2.0 * dist / (PROJECTION_MATRIX[0][0] * VIEWPORT_SIZE.x);    // m per pixel at the blade
		if (PROJECTION_MATRIX[3][3] > 0.5) px_m = 0.0;                            // (an orthogonal pass, the sun's shadows: no floor)
		w = max(w, min_px * px_m * sqrt(grown));
		// the blade in its own frame: x across (tapering to the tip), y up
		vec3 blade = vec3((UV.x - 0.5) * w * (1.0 - height_factor * height_factor * 0.92), height_factor * h, 0.0);
		vec3 blade_model = blade;
		// wind: direction and strength from two scrolling noise fields (waves over the field)
		float turn_angle_base = (mix(-0.5, 0.5, hash1) + clump2 * 0.5) * TAU;
		float ws = max(wind_speed, 1e-3);
		float wind_direction = texture(noise_tex, root.zx * 0.005 / ws + TIME * 0.005 * ws).x * TAU;
		float wind_strength = mix(0.25, 1.0, texture(noise_tex, root.xz * 0.025 / ws + TIME * 0.05).x);
		wind_strength *= wind_strength;
		wind_strength *= mix(0.6, 0.7, hash1) * wind_speed;
		mat3 grass_rotate = rotate_y(mix(turn_angle_base, wind_direction, min(wind_strength, 1.0) * 0.8));
		float bend_angle_base = mix(0.1, 0.3, fract(hash1 * 7.31) + h * 0.1) * PI * height_factor;
		// the same strength a moment later the higher up: the blade shakes
		float turbulence = mix(0.25, 1.0, texture(noise_tex, root.xz * 0.025 / ws + (TIME + height_factor * height_factor * 0.25) * 0.05).x);
		turbulence *= turbulence;
		turbulence *= mix(0.16, 0.25 * hash0, clump0) * PI * min(wind_speed, 1.0);
		mat3 grass_bend = rotate_x(bend_angle_base + turbulence);
		mat3 rot = grass_rotate * grass_bend;
		vec3 world = root + rot * blade;
		// blades seen edge-on are widened in view space
		vec3 blade_n = rot * vec3(0.0, 0.0, 1.0);
		float dot_nv = dot(blade_n, normalize(camera_offset));
		float dir = sign(round((grass_rotate * blade_model).x * 1e6));
		vec3 view_right = INV_VIEW_MATRIX[0].xyz;
		world += view_right * ease_in_quartic(1.0 - abs(dot_nv)) * abs(blade_model.x) * dir;
		VERTEX = world;
		NORMAL = n_ground;
	}
}

void fragment() {
	float height_factor = 1.0 - UV.y;
	// the ground's colour carries the blade: fresh ones a little greener, dry ones towards straw, the foot in the
	// shade of its neighbours (the deeper the denser they stand), the tip catching light; far away nothing but
	// the ground's colour
	vec3 fresh = ground * fresh_k;
	vec3 dry = ground * dry_k;
	vec3 col = mix(fresh, dry, smoothstep(0.5, 0.85, dryness) * 0.8);
	col *= mix(mix(0.8, 0.42, shade), 1.2, height_factor * height_factor * 0.5 + height_factor * 0.5);
	ALBEDO = mix(col, ground, away);
	ROUGHNESS = min(mix(1.0, 0.5, height_factor * (1.0 - away)), 0.95);   // (above: the road's tag, RoadReflections)
	SPECULAR = 0.3 * height_factor * (1.0 - away);
	BACKLIGHT = blade_back * height_factor * (1.0 - away);
	NORMAL = normalize((VIEW_MATRIX * vec4(n_ground, 0.0)).xyz);
}
"""

## The ground's colour factors the blades share with the Remastered terrain: the look variant's tint of the class
## "grass" and the class' macro colour (data/remastered/sets.json "macro"; RemasteredMaterial.MACRO_CODE).
func _set_ground(remastered: RemasteredMaterial) -> void:
	_mat.set_shader_parameter("ground_mul", remastered.class_mul("grass"))
	var gv: Dictionary = remastered.look_now.get("grass", {})     # the look variant's blade colours (SHADER fresh_k, dry_k, blade_back)
	for f: Array in [["fresh", "fresh_k", [0.8, 1.1, 0.66]], ["dry", "dry_k", [1.2, 1.1, 0.72]], ["back", "blade_back", [0.16, 0.2, 0.06]]]:
		var v: Array = gv.get(f[0], f[2])
		_mat.set_shader_parameter(f[1], Vector3(v[0], v[1], v[2]))
	var mc: Dictionary = ((remastered.sets().get("classes", {}) as Dictionary).get("grass", {}) as Dictionary).get("macro", {})
	var dry: Array = mc.get("dry", [1.0, 1.0, 1.0]); var lush: Array = mc.get("lush", [1.0, 1.0, 1.0])
	_mat.set_shader_parameter("macro_tex", remastered.noise()); _mat.set_shader_parameter("macro_m", RemasteredMaterial.MACRO_M)
	_mat.set_shader_parameter("macro_dry", Vector3(dry[0], dry[1], dry[2])); _mat.set_shader_parameter("macro_lush", Vector3(lush[0], lush[1], lush[2]))

var density_k := 1.0             # the panel's "Grass density" (--grass=<k>, 0 ... DENSITY_MAX; 0 = no grass)
var patches := 0                 # patches planted right now
var blades := 0                  # ... x BLADES
var samples := PackedVector3Array()   # the planted patches' places (verify scripts)
var cells := 0                   # cells planted right now
var _road: TrackRoad
var _parent: Node3D
var _by_chunk := {}              # chunk -> [[MeshInstance3D, mask, Image or null, uv scale]] of the grass ground
var _planted := {}               # chunk -> [[its MultiMeshInstance3Ds (one per version of the patch), places]] (empty: nothing grows there)
var _jobs := {}                  # chunk -> {"task": WorkerThreadPool task, "out": {}} being planted
var _inputs := {}                # chunk -> its grass triangles (_read), all read at apply()
var _pending := []               # [chunk, [buffer, places]] of finished chunks: cells still to be made
var _meshes: Array[ArrayMesh] = []
var _mat: ShaderMaterial
var _remastered: RemasteredMaterial
var _label: Label

func _init() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--grass="): density_k = clampf(float(a.substr(8)), 0.0, DENSITY_MAX)

## Share of a patch's blades that stands `d` m from the camera (the shader's `keep`).
static func keep(d: float) -> float:
	return clampf(pow(KEEP.x / maxf(d, 0.01), KEEP.y), KEEP.z, 1.0)

## Notes where grass may grow on `track` and plants the chunks around node `seg`; nothing while the look is off or
## the table names no grass.
func apply(remastered: RemasteredMaterial, model: Node3D, track: String, road: TrackRoad, parent: Node3D, seg := 0) -> void:
	_wait_jobs()
	_by_chunk.clear(); _planted.clear(); _pending.clear(); _inputs.clear(); patches = 0; blades = 0; cells = 0; samples = PackedVector3Array()
	_road = road; _parent = parent; _remastered = remastered
	if _mat != null: _set_ground(remastered)
	var table: Dictionary = RemasteredMaterial.load_table(track).get("materials", {}) if remastered.enabled else {}
	var want := {}               # material name -> the mask [mode, lo, hi] of a "b" grass layer, or [] (all grass)
	for name: String in table:
		var e: Dictionary = table[name]
		if str(e.get("class", "")) == "grass": want[name] = []
		elif str(e.get("b", "")) == "grass": want[name] = e.get("mask", ["sat", 0.25, 0.45])
	if want.is_empty() or road == null: return
	var images := {}
	var stack: Array[Node] = [model]
	while not stack.is_empty():
		var nd: Node = stack.pop_back()
		stack.append_array(nd.get_children())
		var mi := nd as MeshInstance3D
		if mi == null or mi.mesh == null or not str(mi.name).begins_with("terrain_chunk_"): continue
		var m := mi.mesh.surface_get_material(0) as ShaderMaterial
		if m == null or not want.has(m.resource_name): continue
		if not images.has(m):
			var img: Image = null
			var t: Variant = m.get_shader_parameter("albedo_tex")
			if t is Texture2D:
				img = (t as Texture2D).get_image()
				if img != null and not img.is_empty():
					if img.is_compressed(): img = img.duplicate(); img.decompress()
					if img.has_mipmaps(): img = img.duplicate(); img.clear_mipmaps()
				else: img = null
			images[m] = img
		var mask: Array = want[m.resource_name]
		if images[m] == null and not mask.is_empty(): continue       # the grass part cannot be told without pixels
		var c := int(str(mi.name).get_slice("_", 2))
		if not _by_chunk.has(c): _by_chunk[c] = []
		var us: Variant = m.get_shader_parameter("uv_scale")
		var un: Variant = m.get_shader_parameter("unify") if mask.is_empty() else null     # the ground's colour map (RemasteredMaterial._unify)
		var um: Variant = m.get_shader_parameter("unify_m")
		(_by_chunk[c] as Array).append([mi, mask, images[m], us if us is Vector3 else Vector3.ONE, [un if un is Vector4 else Vector4.ZERO, um if um is Vector3 else Vector3.ONE]])
	# every chunk's triangles now: reading a mesh back while frames are drawn waits for the graphics card (10 ms a chunk)
	var t0 := Time.get_ticks_msec()
	for k: int in _by_chunk: _inputs[k] = _read(k)
	var t1 := Time.get_ticks_msec()
	update(seg, true)
	if OS.is_stdout_verbose() or "--perf" in OS.get_cmdline_user_args(): print("grass: triangles of %d chunks read in %d ms, %d patches in %d cells planted in %d ms" % [_inputs.size(), t1 - t0, patches, cells, Time.get_ticks_msec() - t1])

## Keeps the chunks around the camera's node `seg` planted. `all` (after a load, a knob): everything at once, in
## this call; else new chunks are worked out in worker threads, nearest first.
func update(seg: int, all := false) -> void:
	if _by_chunk.is_empty() or _road == null or density_k <= 0.0: return
	var c := seg >> 2
	var changed := false
	for k: int in _planted.keys():
		if absi(k - c) > AROUND + 2:
			for cell: Array in _planted[k]:
				for n: Node in cell[0]: n.queue_free()
			_planted.erase(k); changed = true
	for k: int in _jobs.keys():              # planted in a thread: make its cells
		var job: Dictionary = _jobs[k]
		if not all and not WorkerThreadPool.is_task_completed(job.task): continue
		WorkerThreadPool.wait_for_task_completion(job.task)
		_jobs.erase(k)
		if absi(k - c) <= AROUND + 2 and not _planted.has(k):
			_planted[k] = []
			for key: Vector2i in job.out: _pending.append([k, job.out[key]])
	# a finished chunk's cells are made a few per frame (each is LODS.size() MultiMeshes: a chunk at once is a hitch)
	var budget := 1 << 30 if all else PER_FRAME
	while budget > 0 and not _pending.is_empty():
		var pc: Array = _pending.pop_front()
		if not _planted.has(pc[0]): continue
		(_planted[pc[0]] as Array).append(_make_cell(pc[1][0], pc[1][1])); changed = true; budget -= 1
	for d in AROUND + 1:
		for sg: int in ([0] if d == 0 else [1, -1]):
			var k := c + d * sg
			if _planted.has(k) or _jobs.has(k) or not _by_chunk.has(k): continue
			if all:
				var cells_ := []
				var planted: Dictionary = _plant(_inputs[k])
				for key: Vector2i in planted: cells_.append(_make_cell(planted[key][0], planted[key][1]))
				_planted[k] = cells_; changed = true
			elif _jobs.size() < JOBS:
				var job := {"out": {}}
				var input: Dictionary = _inputs[k]
				job["task"] = WorkerThreadPool.add_task(func() -> void: job["out"] = _plant(input))
				_jobs[k] = job
	if changed: _count()

func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:                   # (a thread must not outlive what it reads)
		for k: int in _jobs: WorkerThreadPool.wait_for_task_completion(_jobs[k].task)

func _wait_jobs() -> void:
	for k: int in _jobs: WorkerThreadPool.wait_for_task_completion(_jobs[k].task)
	_jobs.clear()

func _count() -> void:
	patches = 0; cells = 0; samples = PackedVector3Array()
	for k: int in _planted:
		for cell: Array in _planted[k]:
			patches += (cell[1] as PackedVector3Array).size(); cells += 1
			samples.append_array(cell[1])
	blades = patches * BLADES
	if _label != null: _label.text = "Grass density × %.2f (%d blades planted)" % [density_k, blades]

## The patch in its versions: the first LODS[k][0] of BLADES blades, each LODS[k][1] segments high (the last one the
## tip: 2 corners per level, 1 at the tip). VERTEX = the blade's root in the patch, UV = across and 1 - height,
## UV2 = (rank, random): the shader makes the blade.
func _build_mesh() -> void:
	var rng := RandomNumberGenerator.new(); rng.seed = 7
	var roots := PackedVector3Array(); var rnd := PackedFloat32Array()
	for b in BLADES:
		var r := sqrt(rng.randf()) * PATCH_R; var a := rng.randf() * TAU
		roots.append(Vector3(cos(a) * r, 0.0, sin(a) * r)); rnd.append(rng.randf())
	var sh := Shader.new(); sh.code = SHADER
	_mat = ShaderMaterial.new(); _mat.shader = sh
	_mat.set_shader_parameter("noise_tex", _remastered.noise())
	_mat.set_shader_parameter("wind_speed", WIND); _mat.set_shader_parameter("range", RANGE)
	_mat.set_shader_parameter("keep_par", KEEP); _mat.set_shader_parameter("widen", WIDEN)
	_mat.set_shader_parameter("blade_w", BLADE_W); _mat.set_shader_parameter("blade_h", BLADE_H)
	_mat.set_shader_parameter("min_px", MIN_PX); _mat.set_shader_parameter("blend", BLEND)
	_set_ground(_remastered)
	_meshes.clear()
	for lod: Array in LODS:
		var count := int(ceil(BLADES * float(lod[0]))); var segs := int(lod[1])
		var vx := PackedVector3Array(); var uv := PackedVector2Array(); var uv2 := PackedVector2Array()
		var nm := PackedVector3Array(); var idx := PackedInt32Array()
		for b in count:
			var base := vx.size()
			for l in segs:                     # levels below the tip: left and right
				for x in 2:
					vx.append(roots[b]); nm.append(Vector3.UP); uv.append(Vector2(x, 1.0 - float(l) / segs))
					uv2.append(Vector2((b + 0.5) / BLADES, rnd[b]))
			vx.append(roots[b]); nm.append(Vector3.UP); uv.append(Vector2(0.5, 0.0)); uv2.append(Vector2((b + 0.5) / BLADES, rnd[b]))
			for l in segs - 1:
				var q := base + l * 2
				idx.append_array(PackedInt32Array([q, q + 1, q + 3, q, q + 3, q + 2]))
			var top := base + (segs - 1) * 2
			idx.append_array(PackedInt32Array([top, top + 1, top + 2]))
		var arr := []; arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = vx; arr[Mesh.ARRAY_NORMAL] = nm; arr[Mesh.ARRAY_TEX_UV] = uv
		arr[Mesh.ARRAY_TEX_UV2] = uv2; arr[Mesh.ARRAY_INDEX] = idx
		var am := ArrayMesh.new(); am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		am.custom_aabb = AABB(Vector3(-PATCH_R - 0.8, -0.3, -PATCH_R - 0.8), Vector3(2.0 * PATCH_R + 1.6, 1.6, 2.0 * PATCH_R + 1.6))
		am.surface_set_material(0, _mat)
		_meshes.append(am)

## Chunk `c`'s grass triangles, read on the main thread for _plant(): {"c", "items": [[corners (world),
## uvs, normals (world), indices, mask, Image, uv scale]]}.
func _read(c: int) -> Dictionary:
	var items := []
	for it: Array in _by_chunk[c]:
		var mi: MeshInstance3D = it[0]
		var arr := mi.mesh.surface_get_arrays(0)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]; var vn: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		var g := mi.global_transform
		var vw := PackedVector3Array(); vw.resize(v.size()); var nw := PackedVector3Array(); nw.resize(v.size())
		for i in v.size(): vw[i] = g * v[i]; nw[i] = g.basis * vn[i]
		var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array(range(v.size()))
		items.append([vw, arr[Mesh.ARRAY_TEX_UV], nw, idx, it[1], it[2], it[3], it[4]])
	return {"c": c, "items": items}

## Works out chunk `c`'s patches (thread-safe: reads the road and the textures' pixels only): random points on its
## grass triangles (area x density), kept where the ground is grass there. Cell (Vector2i) -> [MultiMesh buffer
## (relative to the cell's first patch), places].
func _plant(input: Dictionary) -> Dictionary:
	var c: int = input.c
	var rng := RandomNumberGenerator.new(); rng.seed = 1996 + c * 7919
	var road := _road
	var out := {}
	var density := DENSITY * density_k
	for it: Array in input.items:
		var v: PackedVector3Array = it[0]; var uv: PackedVector2Array = it[1]; var vn: PackedVector3Array = it[2]
		var idx: PackedInt32Array = it[3]; var mask: Array = it[4]; var img: Image = it[5]; var us: Vector3 = it[6]; var un: Vector4 = it[7][0]; var um: Vector3 = it[7][1]
		for t in range(0, idx.size() - 2, 3):
			var a := v[idx[t]]; var b := v[idx[t + 1]]; var e := v[idx[t + 2]]
			var face := (b - a).cross(e - a)
			var area := face.length() * 0.5
			if area < 0.01: continue
			face /= area * 2.0
			if face.y < 0.0: face = -face
			if face.y < MIN_UP: continue
			# the normal the terrain is lit with: the mesh's own vertex normals (flat, or smoothed by RemasteredSmooth)
			var n0 := vn[idx[t]]; var n1 := vn[idx[t + 1]]; var n2 := vn[idx[t + 2]]
			var mid := (a + b + e) / 3.0
			var seg := road.track_segment(c * 4 + 2, Vector2(mid.x, mid.z))
			var mid_lat := absf(road.lateral(seg, Vector2(mid.x, mid.z)))
			if mid_lat > REACH + 12.0: continue
			var nn := road.node(seg)
			var want_n := area * density * lerpf(1.0, SPARSE.z, smoothstep(SPARSE.x, SPARSE.y, mid_lat))
			var n := int(want_n) + (1 if rng.randf() < want_n - int(want_n) else 0)
			for k in n:
				var r1 := sqrt(rng.randf()); var r2 := rng.randf()
				var w0 := 1.0 - r1; var w1 := r1 * (1.0 - r2); var w2 := r1 * r2
				var p := a * w0 + b * w1 + e * w2
				var nrm := (n0 * w0 + n1 * w1 + n2 * w2).normalized()
				if nrm.dot(face) < 0.0: nrm = -nrm
				var lat := road.lateral(seg, Vector2(p.x, p.z))
				if lat > -(road.verge_l[nn] + ROAD_CLEAR + PATCH_R) and lat < road.verge_r[nn] + ROAD_CLEAR + PATCH_R: continue
				if absf(lat) > REACH: continue
				var col := Color(0.42, 0.45, 0.2)
				if img != null:
					var q := uv[idx[t]] * w0 + uv[idx[t + 1]] * w1 + uv[idx[t + 2]] * w2
					q = Vector2(fposmod(q.x * us.x, 1.0), fposmod(q.y * us.y, 1.0))
					col = img.get_pixel(mini(int(q.x * img.get_width()), img.get_width() - 1), mini(int(q.y * img.get_height()), img.get_height() - 1))
					if not mask.is_empty():
						var lin := col.srgb_to_linear()                     # the terrain shader's mask works on linear texels
						var lm := maxf(lin.r, maxf(lin.g, lin.b))
						var val := (lm - minf(lin.r, minf(lin.g, lin.b))) / maxf(lm, 1e-4) if str(mask[0]) != "green" else (lin.g - lin.r) / maxf(lm, 1e-4)
						if val < float(mask[2]) or lm < 0.005: continue
					elif un.w > 0.0:
						var lin := col.srgb_to_linear()
						var u := RemasteredMaterial.unify_apply(Vector3(lin.r, lin.g, lin.b), un, um)
						col = Color(u.x, u.y, u.z).linear_to_srgb()
				# the patch lies on the ground: y along the terrain's normal, turned at random about it
				var yaw := rng.randf() * TAU
				var x := Vector3(cos(yaw), 0, sin(yaw))
				x = (x - nrm * x.dot(nrm)).normalized()
				var z := x.cross(nrm)
				var key := Vector2i(floori(p.x / CELL), floori(p.z / CELL))
				if not out.has(key): out[key] = [PackedFloat32Array(), PackedVector3Array()]
				var cell: Array = out[key]
				var places: PackedVector3Array = cell[1]
				var o := p - (places[0] if not places.is_empty() else p)
				var buf: PackedFloat32Array = cell[0]
				buf.append_array(PackedFloat32Array([x.x, nrm.x, z.x, o.x, x.y, nrm.y, z.y, o.y, x.z, nrm.z, z.z, o.z,
					col.r, col.g, col.b, rng.randf()]))
				places.append(p)
				cell[0] = buf; cell[1] = places
	return out

## Distance (m, of a cell's centre from the camera) from which version `lod` of the patch holds every blade that
## stands anywhere in the cell: keep(distance - the cell's reach) <= LODS[lod][0].
static func lod_from(lod: int) -> float:
	if lod <= 0: return 0.0
	if lod >= LODS.size(): return RANGE + CELL * 0.7072 + PATCH_R + 1.0
	return CELL * 0.7072 + PATCH_R + 1.0 + KEEP.x * pow(float(LODS[lod][0]), -1.0 / KEEP.y)

## A cell of a planted chunk: one MultiMesh for each version of the patch (the same patches), each drawn in its
## own range of distances (visibility ranges with the same box, so the same centre: exactly one of them at a
## time; nothing to do per frame). The blades are made in the shader: the box must hold them wherever the wind
## bends them. [nodes, places].
func _make_cell(buf: PackedFloat32Array, places: PackedVector3Array) -> Array:
	if _meshes.is_empty(): _build_mesh()
	var lo := places[0]; var hi := places[0]
	for p in places: lo = lo.min(p); hi = hi.max(p)
	var pad := Vector3(PATCH_R + 0.8, 0.0, PATCH_R + 0.8)
	var box := AABB(lo - places[0] - pad - Vector3(0, 0.8, 0), hi - lo + pad * 2.0 + Vector3(0, 2.4, 0))
	var nodes: Array[Node] = []
	for lod in LODS.size():
		var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D; mm.use_custom_data = true
		mm.mesh = _meshes[lod]; mm.instance_count = places.size(); mm.buffer = buf
		var mi := MultiMeshInstance3D.new(); mi.name = "remastered_grass"; mi.multimesh = mm; mi.add_to_group("remastered_grass")
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.layers = RemasteredMaterial.DETAIL_LAYER
		mi.custom_aabb = box
		mi.visibility_range_begin = lod_from(lod); mi.visibility_range_end = lod_from(lod + 1)
		_parent.add_child(mi)
		mi.global_position = places[0]
		nodes.append(mi)
	return [nodes, places]

## The planted cells: [[its nodes (one per version of the patch), the patches' places]] (verify/remastered_lod.gd).
func cell_list() -> Array:
	var out := []
	for k: int in _planted: out.append_array(_planted[k])
	return out

func _clear() -> void:
	_wait_jobs()
	for k: int in _planted:
		for cell: Array in _planted[k]:
			for n: Node in cell[0]: n.queue_free()
	_planted.clear(); _pending.clear(); patches = 0; blades = 0; cells = 0

## Game panel, below Remastered's rows: "Grass density" 0 ... DENSITY_MAX (default 1, --grass=<k>): x the
## patches per m²; 0 = no grass. Replants the chunks around the camera.
func add_control(box: VBoxContainer, seg: Callable) -> void:
	_label = Label.new(); _label.add_theme_font_size_override("font_size", 13)
	_label.add_theme_color_override("font_color", Color(1, 0.85, 0.3))
	var sl := HSlider.new(); sl.min_value = 0.0; sl.max_value = DENSITY_MAX; sl.step = 0.1; sl.value = density_k
	sl.focus_mode = Control.FOCUS_NONE; sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sl.tooltip_text = "Remastered: how densely the grass stands (1 = default, 0 = none).\nLower it on a weaker graphics card."
	_label.tooltip_text = sl.tooltip_text; _label.mouse_filter = Control.MOUSE_FILTER_PASS
	_label.text = "Grass density × %.2f" % density_k
	sl.value_changed.connect(func(v: float) -> void:
		density_k = v
		_clear()
		_label.text = "Grass density × %.2f" % v
		update(int(seg.call()), true))
	var row := HBoxContainer.new(); box.add_child(row); row.add_child(_label); row.add_child(sl)
