## Reimagined, the forest (Reloaded only, EXPERIMENTAL, follows ReimaginedMaterial.enabled: --reimagined; needs the distant
## landscape; --noforest: off; docs/GRAPHICS.md "Reimagined"): some tracks end at the side in a painted tree wall,
## an upright strip of polygons with a picture of a thicket (CL1: 2.8 km of them, 15 ... 23 m high). With the table
## "forest" of data/reimagined/<T>.json those polygons are not drawn (their nodes stay, only their render layers go, as the
## guard rails' and fences') and a forest stands where they stood:
##   - the ground is the distant landscape's: ReimaginedHorizon starts its land at the foot of these walls
##     (ReimaginedHorizon._track_edges, `forest_mats`) and gives the vertices of that ground (skirt_vertices,
##     forest_quads), so every plant stands exactly on it;
##   - rows of plants along the wall's foot line: two rows of undergrowth right at the edge (so nobody sees in
##     under the crowns), then rows of trees every `rows` m, a tree every `spacing` m, each row shifted against
##     the one before, every plant moved a little out of its place. The trees at the edge are lower (a forest's
##     edge rises), and the canopy is as high as the game's wall was there (within "height"), so the forest ends
##     where the wall tapered off;
##   - up to `depth` m from the edge the rows stand at full density, further in they thin out to `thin` of it at
##     the landscape's far woods (ReimaginedHorizon._trees), which go on from there;
##   - several species (the table's lists), not shuffled evenly: which one stands where follows a noise over the
##     ground (MIX_M m wide), so there are stands of firs, of oaks, mixed in between; and no two plants alike: each
##     has its own size, turn, brightness and a little hue (warmer or cooler green, in patches too).
## Drawing. The forest stands beyond the road's walls, 35 m and more away: it needs no fine model and no fine
## light, and a change of either while one drives up to it shows on a whole hillside at once. So:
##   - ONE shading at every distance (MODEL_SHADER / CARD_SHADER): matte (roughness 1, no specular, no light
##     through the leaves, no normal maps), and one normal for the whole plant, the same on the model and on its
##     card (up and towards the camera's place), and no shadows received (a card that turns to the camera lies
##     half in its own sun-facing shadow, a model does not): a tree is lit the same whether it is a model or a
##     picture, under any sun;
##   - never the full model: the models are the coarse ones (5 000 ... 8 000 triangles; data/reimagined/sets.json, made by
##     tools/make_reimagined_props.py for this), the cards pictures of exactly those;
##   - the trees and bushes of the first `model_depth` m are models within their "near" (x the panel's "Plant
##     detail distance"), MultiMeshes per CELL m square, dissolving per pixel into their cards beyond, as
##     ReimaginedProps' plants do; the undergrowth already at BUSH_NEAR of that distance. Everything further in is
##     a card only (hidden behind the first rows from the road, seen over them on a slope), per BLOCK m square.
##     The edge's cards cast the shadows.
## The same every load: the places come from a random generator seeded per stretch of wall. Visual only: the
## road's walls (TrackRoad) are where they were, no car gets here.
##
## main.gd keeps one instance (`reimagined_forest`): apply() after ReimaginedHorizon.apply.
class_name ReimaginedForest
extends RefCounted

## What both shaders share. INSTANCE_CUSTOM of a plant: r = how much darker it is, g = its dissolve comes nearer
## (it is a card from "near" / (1 + g) on), b = its hue, -1 (cooler) ... 1 (warmer, yellower).
const COMMON := ReimaginedProps.CARD_TEXEL + ReimaginedProps.ALPHA_MIP + """
global uniform float temporal_dither;         // PostFx: the pattern moves per frame with TAA / FSR 2 (0 otherwise)
uniform vec2 fade = vec2(-2.0, -1.0);         // the model is whole up to x m, gone at y; the card shows in the pixels it leaves
uniform vec3 tint = vec3(1.0);
varying vec3 n_world;
varying flat float ortho;
varying flat vec3 inst_col;
varying flat float near_k;
vec3 plant_normal(vec3 up, vec3 to_view) {       // one for the whole plant: up, and towards the camera's place
	vec3 right = normalize(cross(up, to_view));
	return normalize(up * 0.8 + cross(right, up) * 0.6);
}
vec3 plant_colour(vec4 custom) {
	return (1.0 - custom.r) * mix(mix(vec3(1.0), vec3(0.84, 0.95, 1.06), clamp(-custom.b, 0.0, 1.0)), vec3(1.16, 1.02, 0.76), clamp(custom.b, 0.0, 1.0));
}
bool model_here(float d, vec2 frag) {      // true where the model is drawn, false where the card: a screen pattern in between
	float ign = max(fract(52.9829189 * fract(dot(frag + temporal_dither, vec2(0.06711056, 0.00583715)))), 0.001);
	return (1.0 - smoothstep(fade.x, fade.y, d)) >= ign;
}
"""
## A plant's model: its colour map, cut out; `shade` darkens the inside and the underside of the crown (what the
## card's picture has baked in), by the vertex's place in the model's box.
const MODEL_SHADER := """
shader_type spatial;
render_mode shadows_disabled, %s%s;
uniform sampler2D albedo_tex : source_color, hint_default_white, filter_linear_mipmap, repeat_enable;
uniform vec4 albedo : source_color = vec4(1.0);
uniform float scissor = 0.33;
uniform float gain = 1.0;
uniform vec3 box_mid = vec3(0.0, 5.0, 0.0);
uniform vec3 box_half = vec3(5.0);
%s
varying float shade;
void vertex() {
	vec3 q = (VERTEX - box_mid) / box_half;
	shade = mix(0.6, 1.0, smoothstep(0.15, 0.85, length(q))) * mix(0.82, 1.06, clamp(q.y * 0.5 + 0.5, 0.0, 1.0));
	ortho = PROJECTION_MATRIX[3][3];
	n_world = plant_normal(normalize(MODEL_MATRIX[1].xyz), ortho > 0.5 ? INV_VIEW_MATRIX[2].xyz : CAMERA_POSITION_WORLD - MODEL_MATRIX[3].xyz);
	inst_col = plant_colour(INSTANCE_CUSTOM); near_k = 1.0 + INSTANCE_CUSTOM.g;
}
void fragment() {
	if (ortho < 0.5 && !model_here(length(VERTEX) * near_k, FRAGCOORD.xy)) discard;
	float lod;
	vec4 c = leaf_texel(albedo_tex, UV, lod) * albedo;
	ALBEDO = c.rgb * tint * inst_col * shade * gain;
%s
	ROUGHNESS = 1.0; SPECULAR = 0.0; METALLIC = 0.0;
	NORMAL = normalize((VIEW_MATRIX * vec4(n_world, 0.0)).xyz);
}
"""
## A plant's card: ReimaginedProps' IMPOSTOR_SHADER (the picture, the threshold falling with the mip level, turning to
## the camera's place, to the sun in its shadow pass) with the forest's shading.
const CARD_SHADER := """
shader_type spatial;
render_mode shadows_disabled, cull_disabled, world_vertex_coords%s;
uniform sampler2D tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform float size = 10.0;
uniform float alpha_far = 0.2;
%s
void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	vec3 up = MODEL_MATRIX[1].xyz;
	float s = length(up); up /= s;
	ortho = PROJECTION_MATRIX[3][3];
	vec3 to_view = ortho > 0.5 ? INV_VIEW_MATRIX[2].xyz : CAMERA_POSITION_WORLD - origin;
	vec3 right = normalize(cross(up, to_view));
	n_world = plant_normal(up, to_view);
	inst_col = plant_colour(INSTANCE_CUSTOM); near_k = 1.0 + INSTANCE_CUSTOM.g;
	VERTEX = origin + (right * (UV.x - 0.5) + up * (1.0 - UV.y)) * size * s;
	NORMAL = n_world;
}
void fragment() {
	if (ortho < 0.5 && model_here(length(VERTEX) * near_k, FRAGCOORD.xy)) discard;
	float lod;
	vec4 c = card_texel(tex, UV, ortho > 0.5 ? 0.0 : card_bias, lod);
	ALBEDO = c.rgb * tint * inst_col;
	ALPHA = c.a; ALPHA_SCISSOR_THRESHOLD = mix(0.5, alpha_far, clamp(lod / 4.0, 0.0, 1.0));
	ALPHA_ANTIALIASING_EDGE = %.3f;
	ROUGHNESS = 1.0; SPECULAR = 0.0; METALLIC = 0.0;
	NORMAL = normalize((VIEW_MATRIX * vec4(n_world, 0.0)).xyz);
}
"""

const CELL := 24.0               # m: the squares of ground the models are drawn by
const BLOCK := 240.0             # m: ... and the cards (2 triangles each: few draw calls count more than culling)
const SPACING := 7.0             # m between two trees of a row (table "trees": "spacing")
const ROWS := 6.0                # m between two rows of trees (table "trees": "rows")
const FIRST := 3.0               # m from the wall's foot to the first row of trees (table "trees": "first")
const HEIGHT := [9.0, 24.0]      # m: the canopy's height, the wall's own x CANOPY within these (table "trees": "height")
const CANOPY := 1.15             # x the wall's height (table "trees": "canopy"; the trees' tops are uneven: most end lower)
const EDGE_RISE := 8.0           # m from the first row over which the trees reach the canopy's height
const EDGE_LOW := 0.8            # x the canopy's height in the first row
const MODEL_DEPTH := 7.0         # m from the foot up to which trees are models (table "model_depth")
const DEPTH := 45.0              # m of full density (table "depth")
const THIN := 0.2                # share of the density left where the rows end (table "thin")
const THIN_END := 170.0          # m from the foot where the density has come down to THIN
const BUSH_ROWS := [1.0, 3.4]    # m from the foot: the rows of undergrowth (table "bushes": "rows")
const BUSH_SPACING := 2.6        # m between two of them (table "bushes": "spacing")
const BUSH_SIZE := [2.2, 4.2]    # m: their height (table "bushes": "size")
const BUSH_NEAR := 0.3           # x their model's "near": cards beyond (table "bushes": "near")
const JITTER := 0.32             # a plant stands up to this x the spacing / row distance out of its place
const SHADE := 0.3               # a plant is up to this much darker than the next
const SHADE_DEEP := 0.22         # ... and this much darker deep in the forest (from 4 to 30 m)
const HUE := 0.85                # how far a plant's green goes to the warm or the cool side (0 = all alike)
const MIX_M := 55.0              # m: the size of the stands of one species (and of the hue's patches)
const MIX_LOOSE := 0.4           # how much of the choice is chance per plant (0: pure stands, 1: an even mix)
const GAIN := 1.0                # x the models' colour, to the brightness of their cards' pictures
const BRIGHT := 1.15             # x the forest's colour, models and cards (table "brightness"): no light comes through
                                 # these leaves and none is mirrored, so the colour itself carries it

static var enabled := not "--noforest" in OS.get_cmdline_user_args()

var hidden := 0                  # game polygons (meshes) of tree walls not drawn any more
var count := {}                  # "tree", "bush": models (with a card); "back": cards only
var nodes: Array[Node3D] = []    # what was added to the scene
var samples := PackedVector3Array()   # every plant's place (verify scripts)

## The table "forest" of a track's table `tab`, {} while the forest is off or the track has none (it needs the
## table "horizon": the forest stands on the distant landscape's ground).
static func table(tab: Dictionary) -> Dictionary:
	var e: Dictionary = tab.get("forest", {})
	return e if enabled and tab.has("horizon") else {}

## The materials of the tree walls the forest replaces.
static func walls(tab: Dictionary) -> Array:
	return table(tab).get("walls", [])

## Stops drawing the tree walls of `track` and plants the forest under `parent`; nothing while the look, the
## forest or the distant landscape is off or the track's table has no "forest".
func apply(reimagined: ReimaginedMaterial, props: ReimaginedProps, horizon: ReimaginedHorizon, model: Node3D, track: String, parent: Node3D) -> void:
	hidden = 0; count = {"tree": 0, "bush": 0, "back": 0}; nodes.clear(); samples = PackedVector3Array()
	var e := table(ReimaginedMaterial.load_table(track)) if reimagined.enabled else {}
	if e.is_empty() or not horizon.active or horizon.forest_quads.is_empty() or model == null: return
	var wall_mats: Array = e.get("walls", [])
	var stack: Array[Node] = [model]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		stack.append_array(n.get_children())
		var mi := n as MeshInstance3D
		if mi == null or mi.mesh == null or not str(mi.name).begins_with("terrain_chunk_"): continue
		var m := mi.mesh.surface_get_material(0)
		if m == null or not m.resource_name in wall_mats: continue
		mi.layers = 0; hidden += 1                         # the game's polygons: not drawn, not casting
	_tint = Vector3(0.8, 0.9, 0.75)                    # the far woods' (table "horizon": "trees": "tint"): one forest
	var tt: Array = ((ReimaginedMaterial.load_table(track).get("horizon", {}) as Dictionary).get("trees", {}) as Dictionary).get("tint", [])
	if tt.size() == 3: _tint = Vector3(tt[0], tt[1], tt[2])
	_tint *= float(e.get("brightness", BRIGHT))
	_mats = {}; _meshes = {}
	_plant(reimagined, props, horizon, e, parent)
	props.refresh_fades(reimagined)

var _tint := Vector3.ONE
var _mats := {}                  # "<model> card" / "<model> back" -> the card's material; "<model> model" -> [materials]
var _meshes := {}                # model name -> its mesh with the forest's materials
var _noise := FastNoiseLite.new()
var _noise_hue := FastNoiseLite.new()
static var _shaders := {}        # code -> Shader

static func _shader(code: String) -> Shader:
	if not _shaders.has(code):
		var sh := Shader.new(); sh.code = code
		_shaders[code] = sh
	return _shaders[code]

## The card of model `mdl` (_models) in the forest's shading. `solid`: without the dissolve near the camera (the
## trees further in, which are never models).
func _card(mdl: Array, solid: bool) -> ShaderMaterial:
	var key := "%s %s" % [mdl[0], "back" if solid else "card"]
	if _mats.has(key): return _mats[key]
	var src: ShaderMaterial = mdl[4]
	var m := ShaderMaterial.new(); m.shader = _shader(CARD_SHADER % [PostFx.A2C_RENDER_MODE, COMMON, PostFx.ALPHA_EDGE])
	for p in ["tex", "size", "alpha_far"]: m.set_shader_parameter(p, src.get_shader_parameter(p))
	m.set_shader_parameter("tint", _tint)
	m.set_shader_parameter("fade", Vector2(-2.0, -1.0) if solid else ReimaginedProps.fade_of(mdl[3]))
	_mats[key] = m
	return m

## The mesh of model `mdl` with the forest's materials: a copy (the model's own materials are ReimaginedProps').
func _mesh(mdl: Array) -> Mesh:
	if _meshes.has(mdl[0]): return _meshes[mdl[0]]
	var src: Mesh = mdl[1]; var box: AABB = mdl[2]
	var am := ArrayMesh.new()
	for s in src.get_surface_count():
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, src.surface_get_arrays(s))
		var pm := src.surface_get_material(s) as ShaderMaterial
		var code := pm.shader.code if pm != null else ""
		var cut := "ALPHA_SCISSOR_THRESHOLD" in code
		var m := ShaderMaterial.new()
		m.shader = _shader((MODEL_SHADER % ["cull_disabled" if "cull_disabled" in code or pm == null else "cull_back", PostFx.A2C_RENDER_MODE if cut else "", COMMON,
			("\tALPHA = c.a; ALPHA_SCISSOR_THRESHOLD = alpha_at(lod);\n\tALPHA_ANTIALIASING_EDGE = %.3f;" % PostFx.ALPHA_EDGE) if cut else ""])
			.replace("filter_linear_mipmap,", "filter_linear_mipmap," if ReimaginedProps.leaf_mips else "filter_linear,"))
		if pm != null:
			for p in ["albedo_tex", "albedo", "scissor", "alpha_mip", "mip_max"]: m.set_shader_parameter(p, pm.get_shader_parameter(p))
		m.set_shader_parameter("tint", _tint); m.set_shader_parameter("gain", GAIN)
		m.set_shader_parameter("fade", ReimaginedProps.fade_of(mdl[3]))
		m.set_shader_parameter("box_mid", box.get_center()); m.set_shader_parameter("box_half", box.size * 0.5)
		am.surface_set_material(s, m)
	_meshes[mdl[0]] = am
	return am

## Which of `list` (_models) stands at `p`: by the noise over the ground, loosened by chance.
func _pick(list: Array, p: Vector3, rng: RandomNumberGenerator) -> Array:
	var v := (0.5 + 0.5 * _noise.get_noise_2d(p.x, p.z)) * 1.6 + rng.randf() * MIX_LOOSE
	return list[int(fposmod(v, 1.0) * list.size()) % list.size()]

## The models of a table list (entries: a name of data/reimagined/sets.json "models", or {"model": name, "n": how many
## parts of the mix (default 1), "k": x the height (default 1)}): [[name, mesh, box, info, card material, k], ...],
## an entry `n` times (those that can be read; `cards`: only those with a baked picture).
func _models(reimagined: ReimaginedMaterial, props: ReimaginedProps, list: Array, cards: bool) -> Array:
	var out := []
	for it: Variant in list:
		var d: Dictionary = it if it is Dictionary else {"model": it}
		var name := str(d.get("model", ""))
		var mm := props.model_mesh(reimagined, name)
		if mm.is_empty(): continue
		var card := props.impostor(name, mm[1], mm[2])
		if card == null and cards: continue
		for _i in maxi(int(d.get("n", 1)), 1): out.append([name, mm[0], mm[1], mm[2], card, float(d.get("k", 1.0))])
	return out

func _plant(reimagined: ReimaginedMaterial, props: ReimaginedProps, horizon: ReimaginedHorizon, e: Dictionary, parent: Node3D) -> void:
	var t: Dictionary = e.get("trees", {}); var b: Dictionary = e.get("bushes", {})
	var trees := _models(reimagined, props, t.get("models", []), false)
	var back := _models(reimagined, props, (e.get("back", {}) as Dictionary).get("models", t.get("models", [])), true)
	var bushes := _models(reimagined, props, b.get("models", []), false)
	if trees.is_empty() and back.is_empty() and bushes.is_empty(): return
	var k := 1.0 / sqrt(clampf(float(e.get("density", 1.0)), 0.05, 8.0))     # x every spacing
	var sp := float(t.get("spacing", SPACING)) * k; var gap := float(t.get("rows", ROWS)) * k
	var first := float(t.get("first", FIRST))
	var hgt: Array = t.get("height", HEIGHT); var canopy_k := float(t.get("canopy", CANOPY))
	var model_depth := float(e.get("model_depth", MODEL_DEPTH))
	var depth := float(e.get("depth", DEPTH)); var thin := clampf(float(e.get("thin", THIN)), 0.01, 1.0)
	var bush_rows: Array = b.get("rows", BUSH_ROWS); var bush_sp := float(b.get("spacing", BUSH_SPACING)) * k
	var bush_size: Array = b.get("size", BUSH_SIZE)
	var bush_near := clampf(float(b.get("near", BUSH_NEAR)), 0.05, 1.0)
	_noise.seed = 31; _noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH; _noise.frequency = 1.0 / (MIX_M * 2.0)
	_noise_hue.seed = 32; _noise_hue.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH; _noise_hue.frequency = 1.0 / (MIX_M * 1.3)
	var rows := ReimaginedHorizon.SKIRT_ROWS.size()
	var vx := horizon.skirt_vertices; var quads := horizon.forest_quads; var rise := horizon.forest_rise
	# what is drawn together: [kind, model, square x, z] -> [buffer, lowest corner, highest corner, places]
	var into := {}
	var q0 := 0
	while q0 < quads.size():
		# a stretch of wall: quads that follow each other along the chain
		var q1 := q0 + 2
		while q1 < quads.size() and quads[q1] == quads[q1 - 1]: q1 += 2
		var rng := RandomNumberGenerator.new(); rng.seed = 5501 + quads[q0] * 7919
		var deepest := 0.0
		for q in range(q0, q1, 2):
			for c: int in [quads[q], quads[q + 1]]: deepest = maxf(deepest, _depth(vx, c, rows, rows - 1))
		# the rows: [m from the foot, spacing along it, how far a plant may stand off the row, kind (0 bush, 1 tree)]
		var lines := []
		if not bushes.is_empty():
			for d: float in bush_rows: lines.append([d, bush_sp, 0.8, 0])
		if not trees.is_empty() or not back.is_empty():
			var d := first
			while d < deepest:
				var g := 1.0 / sqrt(lerpf(1.0, thin, smoothstep(depth, THIN_END, d)))
				lines.append([d, sp * g, gap * g * JITTER, 1])
				d += gap * g
		for li in lines.size():
			var ln: Array = lines[li]
			var d0: float = ln[0]; var step: float = ln[1]
			var acc := rng.randf() if li % 2 == 0 else 0.5 + rng.randf() * 0.2       # (rows shifted against each other)
			for q in range(q0, q1, 2):
				var ca := quads[q]; var cb := quads[q + 1]
				if d0 > minf(_depth(vx, ca, rows, rows - 1), _depth(vx, cb, rows, rows - 1)) * 0.97: continue
				var w := _at(vx, ca, cb, rows, 0.0, d0).distance_to(_at(vx, ca, cb, rows, 1.0, d0))
				if w < 0.05: continue
				var next := acc + w / step
				for j in range(int(floor(acc)) + 1, int(floor(next)) + 1):
					var u := clampf((float(j) - acc) * step / w + rng.randf_range(-JITTER, JITTER) * step / w, 0.0, 1.0)
					var d := maxf(d0 + rng.randf_range(-1.0, 1.0) * float(ln[2]), 0.4)
					var p := _at(vx, ca, cb, rows, u, d)
					var canopy := clampf(lerpf(rise[ca], rise[cb], u) * canopy_k, float(hgt[0]), float(hgt[1]))
					var shade := rng.randf() * SHADE
					var hue := clampf(_noise_hue.get_noise_2d(p.x, p.z) * 1.2 + rng.randf_range(-0.6, 0.6), -1.0, 1.0) * HUE
					if int(ln[3]) == 0:
						var mdl := _pick(bushes, p, rng)
						var h := minf(rng.randf_range(float(bush_size[0]), float(bush_size[1])) * float(mdl[5]), canopy * 0.6)
						_add(into, "bush", mdl, p, h, rng.randf() * TAU, Vector2(shade, hue), true, bush_near)
					else:
						var near := d <= model_depth and not trees.is_empty()
						if not near and back.is_empty(): continue
						var mdl := _pick(trees if near else back, p, rng)
						var h := canopy * float(mdl[5]) * rng.randf_range(0.7, 1.12) * lerpf(EDGE_LOW, 1.0, smoothstep(first, first + EDGE_RISE, d))
						shade += SHADE_DEEP * smoothstep(4.0, 30.0, d)
						_add(into, "tree" if near else "back", mdl, p, h, rng.randf() * TAU, Vector2(shade, hue), near)
				acc = next
		q0 = q1
	_build(into, parent)

## How far row `r` of chain vertex `c` lies from the wall's foot (m, over the ground's plan).
func _depth(vx: PackedVector3Array, c: int, rows: int, r: int) -> float:
	var a := vx[c * rows]; var p := vx[c * rows + r]
	return Vector2(p.x - a.x, p.z - a.z).length()

## The point of the ground between the rays of chain vertices `ca` and `cb`, `u` (0 ... 1) of the way from the one
## to the other and `d` m from the foot: on the skirt's own triangles.
func _at(vx: PackedVector3Array, ca: int, cb: int, rows: int, u: float, d: float) -> Vector3:
	var r := 0
	var lo := 0.0; var hi := 0.0
	while r < rows - 1:
		hi = lerpf(_depth(vx, ca, rows, r + 1), _depth(vx, cb, rows, r + 1), u)
		if d <= hi or r == rows - 2: break
		lo = hi; r += 1
	var t := clampf((d - lo) / maxf(hi - lo, 0.001), 0.0, 1.0)
	var a := vx[ca * rows + r]; var b := vx[cb * rows + r]; var c := vx[ca * rows + r + 1]; var e := vx[cb * rows + r + 1]
	if u + t <= 1.0: return a + (b - a) * u + (c - a) * t
	return e + (c - e) * (1.0 - u) + (b - e) * (1.0 - t)

## One plant: model `mdl` (_models) `h` m high at `p`. `model`: drawn as a model near the camera (else a card only),
## within `near` x its model's distances.
func _add(into: Dictionary, kind: String, mdl: Array, p: Vector3, h: float, yaw: float, look: Vector2, model: bool, near := 1.0) -> void:
	var box: AABB = mdl[2]; var info: Dictionary = mdl[3]
	var s := h / maxf(box.end.y, 0.01)
	var reach := Vector3.ONE * ReimaginedProps.IMPOSTOR_K * maxf(box.size.x, maxf(box.size.z, box.end.y)) * s
	count[kind] = int(count[kind]) + 1
	samples.append(p)
	for card: bool in ([false, true] if model else [true]):
		if card and mdl[4] == null: continue
		var size := BLOCK if card else CELL
		var key := [("card" if model else "back") if card else "model", mdl[0], floori(p.x / size), floori(p.z / size), near]
		if not into.has(key): into[key] = [PackedFloat32Array(), p - reach, p + reach, PackedVector3Array(), mdl, Vector3((key[2] + 0.5) * size, p.y, (key[3] + 0.5) * size)]
		var nk := 1.0 / near - 1.0                       # (the shaders' near_k - 1)
		var it: Array = into[key]
		var f: Vector3 = p - (it[5] as Vector3)
		var buf: PackedFloat32Array = it[0]              # (a packed array in an Array is a copy: put it back)
		if card: buf.append_array(PackedFloat32Array([s, 0, 0, f.x, 0, s, 0, f.y, 0, 0, s, f.z, look.x, nk, look.y, 0]))
		else:
			var bs := Basis(Vector3.UP, yaw).scaled(Vector3.ONE * s)
			var mc := Vector3(box.get_center().x, 0.0, box.get_center().z) * float(info.get("centre", 0.0))
			var o := f - bs * mc - Vector3(0, float(info.get("sink", 0.0)) * s, 0)
			buf.append_array(PackedFloat32Array([bs.x.x, bs.y.x, bs.z.x, o.x, bs.x.y, bs.y.y, bs.z.y, o.y, bs.x.z, bs.y.z, bs.z.z, o.z, look.x, nk, look.y, 0]))
		var pl: PackedVector3Array = it[3]; pl.append(p)
		it[0] = buf; it[1] = (it[1] as Vector3).min(p - reach); it[2] = (it[2] as Vector3).max(p + reach); it[3] = pl

## The MultiMeshes. Models: the coarse model up to "near" (dissolving into its card in the shaders; the node's
## range only stops drawing squares where no model can show), no sun shadow of their own. Cards: of the model
## plants showing where the model ends (they cast those plants' shadows), of the others always.
func _build(into: Dictionary, parent: Node3D) -> void:
	for key: Array in into:
		var it: Array = into[key]; var mdl: Array = it[4]
		var info: Dictionary = mdl[3]
		var lo: Vector3 = it[1]; var hi: Vector3 = it[2]; var centre: Vector3 = it[5]
		var box := AABB(lo - centre, hi - lo)
		var r := (hi - lo).length() * 0.5
		if str(key[0]) == "model":
			var near := ReimaginedProps.near_of(info) * float(key[4])     # (the bushes: nearer; the shaders' near_k)
			var mi := _mmi(_mesh(mdl), it[0], centre, box, it[3], parent)
			mi.visibility_range_end = near + r + 2.0
			mi.set_meta("near", near)                                 # (verify/reimagined_lod.gd)
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.layers = ReimaginedMaterial.DETAIL_LAYER
		else:
			var q := QuadMesh.new(); q.size = Vector2.ONE; q.material = _card(mdl, str(key[0]) == "back")
			var mi := _mmi(q, it[0], centre, box, it[3], parent)
			mi.add_to_group("reimagined_forest_far")
			mi.visibility_range_end = ReimaginedHorizon.TRACK_FAR + r
			# the shadows: of the edge's plants only (onto the verge); deeper in nobody sees the forest's floor
			if str(key[0]) == "back": mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func _mmi(mesh: Mesh, buf: PackedFloat32Array, centre: Vector3, box: AABB, places: PackedVector3Array, parent: Node3D) -> MultiMeshInstance3D:
	var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D; mm.use_custom_data = true
	mm.mesh = mesh; mm.instance_count = buf.size() / 16; mm.buffer = buf
	var mi := MultiMeshInstance3D.new(); mi.name = "reimagined_forest"; mi.multimesh = mm; mi.add_to_group("reimagined_forest")
	mi.custom_aabb = box
	mi.set_meta("places", places)
	parent.add_child(mi)
	mi.global_position = centre
	nodes.append(mi)
	return mi
