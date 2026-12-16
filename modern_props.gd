## Modern look, roadside props (Reloaded only, EXPERIMENTAL, follows ModernMaterial.enabled: --modern; docs/GRAPHICS.md
## "Modern look"): the game's bitmap props (flat sprites) of a track drawn as 3D objects, by the table "props" of
## modern/<T>.json (glb material name of the sprite -> replacement; only CL1 so far):
##   {"model": <name>}   a plant model of modern/sets.json "models" (assets/modern/props/, ASSETS.md), scaled to the
##                       sprite's height, its foot at the sprite's foot, turned by a fixed random angle per prop;
##   {"lamp": {...}}, {"pole": {...}}, {"parasol": {...}}   objects built here from the sprite's own measures
##                       (build_lamp, build_pole, build_parasol): tubes and boxes where the picture has them, the
##                       picture itself only for what is art (a lamp's banner, a pole's notice board);
##   {"sign": "diamond" | "rect"}   a road sign built here (build_sign): a metal plate with the picture's outline,
##                       the game's own sign graphic on its front, a bare back with brackets, a post with clamps.
## The game's artwork that stays (sign faces, lamp banners) is taken upscaled from tracks/<T>/upscale/ when
## build_assets.py --only upscale made it ("art" in its map.json), else from the sprite's texture as it is.
## Only the drawing changes. The prop's node (prop_<i>) stays what main.gd, CarLights and the game logic know: the new
## parts are its children, so knocking a prop over (main.gd _draw_props turns the node) lays the model down with it,
## and collisions (TrackRoad's prop data) never see any of this. Props not in the table, animated props and glowing
## sprites (lights/emissive_<T>.json, the street lamps' lenses) keep the game's sprite.
## Far away: built objects and signs are drawn within their "range", the game's sprite (and its sun-facing shadow
## copy) beyond it. A plant model is drawn within its "near" distance; beyond that a card with a picture of the
## model itself stands in (IMPOSTOR_SHADER, baked by tools/bake_impostors.gd): thousands of leaf triangles smaller
## than a pixel flicker without anti-aliasing, a filtered picture does not.
##
## main.gd keeps one instance (`modern_props`): apply() after _collect_props and _collect_prop_anim.
class_name ModernProps
extends RefCounted

const RANGE_DEFAULT := 300.0     # m: within this distance of the camera the model is drawn, beyond it the sprite
const RANGE_MARGIN := 15.0       # m of hysteresis around the range
const POST_COLOR := Color(0.56, 0.57, 0.58)    # galvanised steel of the sign posts and the boards' backs
const POST_SIDES := 10

## The far stand-in of a plant model: a picture of the model (square, `tex`) on a card that turns about the prop's own
## upright axis to face the view (in the shadow pass: the sun, so it casts the right shadow). Cut-out by alpha test
## (no blending: it sorts and shadows like solid geometry), with alpha to coverage on the cut as the game's sprites
## (PostFx: smooth edges under MSAA, no effect without). The smaller mip levels average the leaves' alpha down, so
## a fixed threshold would thin the crown out with distance: the threshold drops with the mip level instead (0.5 at
## full size ... ALPHA_FAR), which keeps the covered area about the same.
const ALPHA_FAR := 0.2
const IMPOSTOR_SHADER := """
shader_type spatial;
render_mode cull_disabled, world_vertex_coords%s;
uniform sampler2D tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform float size = 10.0;
uniform float alpha_far = 0.2;
varying vec3 n_world;
void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	vec3 up = MODEL_MATRIX[1].xyz;
	float s = length(up); up /= s;
	vec3 right = normalize(cross(up, INV_VIEW_MATRIX[2].xyz));
	VERTEX = origin + (right * (UV.x - 0.5) + up * (1.0 - UV.y)) * size * s;
	n_world = normalize(up * 0.8 + cross(right, up) * 0.6);
	NORMAL = n_world;
}
void fragment() {
	vec4 c = texture(tex, UV);
	vec2 ts = vec2(textureSize(tex, 0));
	vec2 dx = dFdx(UV) * ts, dy = dFdy(UV) * ts;
	float lod = 0.5 * log2(max(max(dot(dx, dx), dot(dy, dy)), 1e-8));
	ALBEDO = c.rgb;
	ALPHA = c.a; ALPHA_SCISSOR_THRESHOLD = mix(0.5, alpha_far, clamp(lod / 4.0, 0.0, 1.0));
	ALPHA_ANTIALIASING_EDGE = %.3f;             // added to the threshold (PostFx.ALPHA_EDGE)
	ROUGHNESS = 0.7; SPECULAR = 0.2;
	BACKLIGHT = vec3(0.2, 0.25, 0.09);          // as the model's leaves: light through the crown
	NORMAL = normalize((VIEW_MATRIX * vec4(n_world, 0.0)).xyz);
}
"""
const NEAR_DEFAULT := 140.0      # m: a plant model within, its impostor card beyond (modern/sets.json "near")
const IMPOSTOR_K := 1.05         # the impostor picture covers this × the model's biggest extent (bake_impostors.gd)
const METAL := Color(0.62, 0.63, 0.64)   # galvanised steel (sRGB): sign backs, posts, brackets

var models := 0                 # props drawn as a model on the current track
var signs := 0                  # props drawn as a 3D sign
var built := 0                  # props drawn as a built object (lamp, pole, parasol)
var _built := {}                # "<kind> <material> <size>" -> Mesh
var _mesh := {}                 # model name -> [Mesh, AABB] (null: not readable)
var _sign := {}                 # Texture2D -> uv box [u0, v0, u1, v1] of a sign picture's board, [] (none found)
var _art := {}                  # the current track's upscaled artwork: glb material name -> {"tex", "box"}
var _impostor := {}             # model name -> ShaderMaterial of its card (null: no picture baked)
var _card: QuadMesh
var _road_dir := Vector3.FORWARD   # the road's direction at the prop being replaced (apply)

## The mesh of model `name` (modern/sets.json "models": {"file": path below assets/modern/}), read once.
func model_mesh(modern: ModernMaterial, name: String) -> Array:
	if _mesh.has(name): return _mesh[name]
	var out := []
	var info: Dictionary = (modern.sets().get("models", {}) as Dictionary).get(name, {})
	var path := "%s/%s" % [ModernMaterial.ASSET_DIR, info.get("file", "")]
	var scene: Node = null
	if not info.is_empty() and ResourceLoader.exists(path):
		var ps := load(path) as PackedScene
		if ps != null: scene = ps.instantiate()
	if scene != null:
		var stack: Array[Node] = [scene]
		while not stack.is_empty():
			var n: Node = stack.pop_back()
			stack.append_array(n.get_children())
			var mi := n as MeshInstance3D
			if mi != null and mi.mesh != null and out.is_empty():
				out = [mi.mesh, mi.mesh.get_aabb(), info]
				for s in mi.mesh.get_surface_count():      # leaves lit from behind a little; no specular glare on bark
					var bm := mi.mesh.surface_get_material(s) as BaseMaterial3D
					if bm == null: continue
					# The model's own maps do the work (the glTF import sets colour, normal and AO / roughness maps).
					# Leaves: lit from behind (light through the leaf: Godot's backlight, one term per light), a
					# soft sheen; bark and wood: no back light, hardly any specular.
					var leaf := "leaves" in bm.resource_name or "fronds" in bm.resource_name or "twigs" in bm.resource_name
					bm.metallic_specular = 0.35 if leaf else 0.2
					if leaf:
						bm.backlight_enabled = true; bm.backlight = Color(0.32, 0.4, 0.14)
						if bm.roughness_texture == null: bm.roughness = 0.5
					if bm.albedo_texture == null: bm.vertex_color_use_as_albedo = true
					_a2c(bm)
					var tints: Dictionary = info.get("tint", {})      # material name part -> rgb factor (darker leaves)
					for k: String in tints:
						if k in bm.resource_name: bm.albedo_color = Color(tints[k][0], tints[k][1], tints[k][2])
		scene.free()
	if out.is_empty(): push_warning("modern look: no model " + name)
	_mesh[name] = out
	return out

## Replaces the drawing of the props in `prop_meshes` (main.gd: prop index -> its prop_<i> nodes) by the table of
## `track`; nothing while the look is off or the track has no "props" table. `skip`: nodes main.gd animates.
func apply(modern: ModernMaterial, track: String, variant: String, road: TrackRoad, prop_meshes: Dictionary, skip: Dictionary) -> void:
	models = 0; signs = 0; built = 0
	if modern.enabled: setup_materials(modern)
	var lamps_on := TrackLights.street_on(track, variant)
	_art = (modern.upscale_textures(track).get("art", {}) as Dictionary) if modern.upscaled and variant == "" else {}
	var table: Dictionary = ModernMaterial.load_table(track).get("props", {}) if modern.enabled else {}
	if table.is_empty() or road == null: return
	for i: int in prop_meshes:
		for nd: Node in prop_meshes[i]:
			var mi := nd as MeshInstance3D
			if mi == null or mi.mesh == null or mi.mesh.get_surface_count() != 1 or skip.has(mi): continue
			var bm := mi.mesh.surface_get_material(0) as BaseMaterial3D
			if bm == null or not table.has(bm.resource_name) or bm.emission_enabled: continue
			var e: Dictionary = table[bm.resource_name]
			var node := road.node(road.prop_node[i]) if i < road.prop_node.size() else 0
			_road_dir = road.pos[road.node(node + 1)] - road.pos[node]
			if e.has("model"): models += int(_model(modern, mi, e, i))
			elif e.has("sign"): signs += int(_built_prop(mi, bm, "sign", e, e, lamps_on))
			else:
				for kind in ["lamp", "pole", "parasol"]:
					if e.has(kind): built += int(_built_prop(mi, bm, kind, e[kind], e, lamps_on))

## The sprite's quad in world space: [foot (bottom centre), height, width, right (unit, along its u), up (unit)].
static func quad_frame(mi: MeshInstance3D) -> Array:
	var arr := mi.mesh.surface_get_arrays(0)
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var uv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
	if v.size() < 3 or uv.size() != v.size(): return []
	var g := mi.global_transform
	# the uv gradient over the quad: world position as an affine function of (u, v), from three corners
	var p0 := g * v[0]; var best := -1; var k1 := -1
	for a in range(1, v.size()):
		for b in range(a + 1, v.size()):
			var det := absf((uv[a].x - uv[0].x) * (uv[b].y - uv[0].y) - (uv[b].x - uv[0].x) * (uv[a].y - uv[0].y))
			if det > 1e-6 and best < 0: best = a; k1 = b
	if best < 0: return []
	var du1 := uv[best] - uv[0]; var du2 := uv[k1] - uv[0]
	var e1 := g * v[best] - p0; var e2 := g * v[k1] - p0
	var det := du1.x * du2.y - du2.x * du1.y
	var pu := (e1 * du2.y - e2 * du1.y) / det          # world vector per unit u
	var pv := (e2 * du1.x - e1 * du2.x) / det          # world vector per unit v (down the picture)
	var origin := p0 - pu * uv[0].x - pv * uv[0].y    # world position of uv (0, 0)
	return [origin, pu, pv]

func _model(modern: ModernMaterial, mi: MeshInstance3D, e: Dictionary, index: int) -> bool:
	var m := model_mesh(modern, str(e.model))
	var q := quad_frame(mi)
	if m.is_empty() or q.is_empty(): return false
	var box: AABB = m[1]
	var info: Dictionary = m[2]
	var origin: Vector3 = q[0]; var pu: Vector3 = q[1]; var pv: Vector3 = q[2]
	var foot := origin + pu * 0.5 + pv                 # bottom centre of the picture
	var height := pv.length() * float(e.get("height_k", 1.0))
	var s := height / maxf(box.end.y, 0.01)
	# a fixed "random" turn per prop (the same on every load), the model's own centre over the foot
	var yaw := fposmod(float(index) * 2.399963, TAU)
	var c := MeshInstance3D.new(); c.name = "modern_prop"; c.mesh = m[0]
	mi.add_child(c)
	var b := Basis(Vector3.UP, yaw).scaled(Vector3.ONE * s)
	var centre := Vector3(box.get_center().x, 0.0, box.get_center().z) * float(info.get("centre", 0.0))
	c.global_transform = Transform3D(b, foot - b * centre - Vector3(0, float(info.get("sink", 0.0)) * s, 0))
	c.layers = 1 | CarLights.HEAD_SHADOW_LAYER         # casts into the headlights as it is (no lamp-facing copy)
	var card := impostor(str(e.model), box, info)
	if card == null:                                   # no picture baked: the game's sprite is the far stand-in
		var r := float(e.get("range", RANGE_DEFAULT))
		c.visibility_range_end = r + RANGE_MARGIN; c.visibility_range_end_margin = RANGE_MARGIN
		_far_sprite(mi, r)
		return true
	var near := float(info.get("near", NEAR_DEFAULT))
	c.visibility_range_end = near + RANGE_MARGIN; c.visibility_range_end_margin = RANGE_MARGIN
	if _card == null: _card = QuadMesh.new(); _card.size = Vector2.ONE
	var f := MeshInstance3D.new(); f.name = "modern_far"; f.mesh = _card; f.material_override = card
	mi.add_child(f)
	f.global_transform = Transform3D(Basis.from_scale(Vector3.ONE * s), foot)
	var reach := IMPOSTOR_K * maxf(box.size.x, maxf(box.size.z, box.end.y)) * s
	f.custom_aabb = AABB(Vector3(-reach, -reach, -reach) / s, Vector3.ONE * 2.0 * reach / s)   # it turns: any side
	f.visibility_range_begin = near; f.visibility_range_begin_margin = RANGE_MARGIN
	_far_sprite(mi, 1.0e6)                             # the game's sprite: never (the card is the far picture)
	return true

## The card material of model `name` (null without a baked picture <model file>_impostor.png beside the model).
## The picture is read here (alpha edges filled, mipmaps) and covers IMPOSTOR_K × the model's biggest extent.
func impostor(name: String, box: AABB, info: Dictionary) -> ShaderMaterial:
	if _impostor.has(name): return _impostor[name]
	var m: ShaderMaterial = null
	var path := "%s/%s" % [ModernMaterial.ASSET_DIR, str(info.get("file", "")).get_basename() + "_impostor.png"]
	if FileAccess.file_exists(path):
		var img := Image.load_from_file(ProjectSettings.globalize_path(path))
		if img != null and not img.is_empty():
			img.fix_alpha_edges(); img.generate_mipmaps()
			var sh := Shader.new(); sh.code = IMPOSTOR_SHADER % [PostFx.A2C_RENDER_MODE, PostFx.ALPHA_EDGE]
			m = ShaderMaterial.new(); m.shader = sh
			m.set_shader_parameter("tex", ImageTexture.create_from_image(img))
			m.set_shader_parameter("size", IMPOSTOR_K * maxf(box.size.x, maxf(box.size.z, box.end.y)))
			m.set_shader_parameter("alpha_far", ALPHA_FAR)
	_impostor[name] = m
	return m

## The sprite `mi` (and its sun-facing shadow copy) is drawn only beyond `r` m: the far level of detail of its 3D
## replacement. Marked for CarLights.update_prop_shadows (no lamp-facing sprite copy: the replacement casts itself).
func _far_sprite(mi: MeshInstance3D, r: float) -> void:
	for far: GeometryInstance3D in [mi, mi.get_node_or_null("sun_shadow") as GeometryInstance3D]:
		if far == null: continue
		far.visibility_range_begin = r; far.visibility_range_begin_margin = RANGE_MARGIN
	mi.set_meta("modern_prop", true)

## A built object (lamp, pole, parasol) in place of sprite `mi`: one mesh per kind, picture and size (shared by all
## its props), made in the sprite's own frame (x along the picture's u, y up, z out of the picture; origin = the
## picture's bottom left corner, metres), so every part stands exactly where the picture had it.
func _built_prop(mi: MeshInstance3D, bm: BaseMaterial3D, kind: String, par: Dictionary, e: Dictionary, lamps_on: bool) -> bool:
	var q := quad_frame(mi)
	if q.is_empty(): return false
	var origin: Vector3 = q[0]; var pu: Vector3 = q[1]; var pv: Vector3 = q[2]
	var w := pu.length(); var h := pv.length()
	# A sign faces the traffic it is for: the plate's front is turned against the road's direction at the prop's node
	# (towards the drivers), or with it where the sprite shows a sign from behind ("back_view": a sign for the other
	# direction). The sprite is a two-sided picture, so drivers on its far side saw it mirrored, and the game's
	# placement counts on that (a curve arrow, a chevron pointing the right way): a turned sign gets the mirrored graphic.
	var xa := pu / w; var ya := -pv / h
	var turn := kind == "sign" and (xa.cross(ya).dot(_road_dir) > 0.0) != bool(par.get("back_view", false))
	var key := "%s %s %.1f %.1f %s %s %s" % [kind, bm.resource_name, w, h, lamps_on, not _art.is_empty(), turn]
	if not _built.has(key):
		match kind:
			"sign":
				var face: Dictionary = art_of(str(par.get("face", bm.resource_name)), bm.albedo_texture, [])
				if face.is_empty(): return false
				_built[key] = build_sign(w, h, face, str(par.sign) == "rect", art_of(bm.resource_name, bm.albedo_texture, []).get("box", face.box),
					turn and not par.get("back_view", false))
			"lamp": _built[key] = build_lamp(bm.albedo_texture, w, h, par, lamps_on, art_of(bm.resource_name, bm.albedo_texture, par.get("banner", [])))
			"pole": _built[key] = build_pole(bm.albedo_texture, w, h, par)
			_: _built[key] = build_parasol(w, h, par)
	var c := MeshInstance3D.new(); c.name = "modern_prop"; c.mesh = _built[key]
	mi.add_child(c)
	var x := pu / w; var y := -pv / h
	c.global_transform = Transform3D(Basis(x, y, x.cross(y)), origin + pv)
	if turn:                                                # about its post
		var bx: Array = art_of(bm.resource_name, bm.albedo_texture, []).get("box", [0.0, 0.0, 1.0, 1.0])
		var cx := (float(bx[0]) + float(bx[2])) * 0.5 * w
		c.global_transform = c.global_transform * Transform3D(Basis(Vector3.UP, PI), Vector3(2.0 * cx, 0, 0))
	c.layers = 1 | CarLights.HEAD_SHADOW_LAYER
	var r := float(e.get("range", RANGE_DEFAULT))
	c.visibility_range_end = r + RANGE_MARGIN; c.visibility_range_end_margin = RANGE_MARGIN
	_far_sprite(mi, r)
	return true

# --- mesh building (SurfaceTool; colours as vertex colours, sRGB) ---

## Steel of the built objects (lamp masts, sign backs and posts, clamps, rails, fence posts): ambientCG Metal009
## (colour, normal, roughness maps; assets/modern/steel) projected from three sides, the parts' vertex colours on
## top (a lamp's dark paint, bare zinc). `matte`: weathered galvanised steel (guard rails): darker, rougher, less
## metallic. Made once (setup_materials, before anything is built).
static var mat_steel: StandardMaterial3D
static var mat_steel_matte: StandardMaterial3D
## Weathered timber (guard rail posts): Poly Haven weathered_brown_planks, by the parts' own uv (grain upright).
static var mat_wood: StandardMaterial3D

static func setup_materials(modern: ModernMaterial) -> void:
	if mat_steel != null: return
	var base := ModernMaterial.ASSET_DIR + "/steel/steel_"
	for matte: bool in [false, true]:
		var m := StandardMaterial3D.new()
		m.albedo_texture = modern.texture(base + "diff_1k.jpg")
		m.albedo_color = Color(1.0, 1.0, 1.0) * (1.05 if matte else 1.6)     # (the map's mean is 0.58)
		m.vertex_color_use_as_albedo = true; m.vertex_color_is_srgb = true
		m.normal_enabled = true; m.normal_texture = modern.texture(base + "nor_gl_1k.jpg"); m.normal_scale = 0.8
		m.roughness_texture = modern.texture(base + "rough_1k.jpg"); m.roughness = 1.0 if not matte else 1.6   # 0.47 / 0.75
		m.metallic = 0.3 if matte else 0.25; m.metallic_specular = 0.5
		m.uv1_triplanar = true; m.uv1_scale = Vector3.ONE * 1.3; m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		if matte: mat_steel_matte = m
		else: mat_steel = m
	var wb := ModernMaterial.ASSET_DIR + "/weathered_brown_planks/weathered_brown_planks_"
	mat_wood = StandardMaterial3D.new()
	mat_wood.albedo_texture = modern.texture(wb + "diff_1k.jpg"); mat_wood.albedo_color = Color(0.8, 0.78, 0.74)
	mat_wood.normal_enabled = true; mat_wood.normal_texture = modern.texture(wb + "nor_gl_1k.jpg")
	var arm := modern.texture(wb + "arm_1k.jpg")
	mat_wood.ao_enabled = true; mat_wood.ao_texture = arm; mat_wood.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	mat_wood.roughness_texture = arm; mat_wood.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	mat_wood.metallic_specular = 0.25; mat_wood.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat_wood.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC

## The steel material, or plain paint while the maps are missing.
static func _steel() -> StandardMaterial3D:
	return mat_steel if mat_steel != null else _paint_mat(0.42)

static func _paint_mat(rough: float, emission := Color(0, 0, 0)) -> StandardMaterial3D:
	var m := StandardMaterial3D.new(); m.vertex_color_use_as_albedo = true; m.vertex_color_is_srgb = true
	m.roughness = rough; m.metallic_specular = 0.4; m.cull_mode = BaseMaterial3D.CULL_DISABLED
	if emission != Color(0, 0, 0): m.emission_enabled = true; m.emission = emission; m.emission_energy_multiplier = 3.0
	return m

## The sprite's own picture on built parts (a banner, a notice board, a pole's bark): cut-out, seen from both sides.
static func _picture_mat(tex: Texture2D) -> StandardMaterial3D:
	var m := StandardMaterial3D.new(); m.albedo_texture = tex
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR; m.alpha_scissor_threshold = 0.5
	m.cull_mode = BaseMaterial3D.CULL_DISABLED; m.roughness = 0.8; m.metallic_specular = 0.2
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_a2c(m)
	return m

## Alpha to coverage on a cut-out material (leaves, fronds, banners), as main.gd _fix_alpha_materials gives the game's
## sprites: under MSAA the cut's edge is smoothed, without MSAA nothing changes (the cut stays at its threshold).
static func _a2c(m: BaseMaterial3D) -> void:
	if m.transparency != BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR: return
	m.alpha_antialiasing_mode = BaseMaterial3D.ALPHA_ANTIALIASING_ALPHA_TO_COVERAGE_AND_TO_ONE
	m.alpha_antialiasing_edge = PostFx.ALPHA_EDGE

## A tube from a to b (radii ra, rb). With `uv`: (u0, u1, v at a, v at b) of a picture, u running to and fro around.
static func _tube(st: SurfaceTool, a: Vector3, b: Vector3, ra: float, rb: float, col: Color, sides := 10, uv := Vector4(0, 0, 0, 0)) -> void:
	var d := (b - a).normalized()
	var s := d.cross(Vector3.UP if absf(d.y) < 0.95 else Vector3.RIGHT).normalized()
	var t := s.cross(d)
	for i in sides:
		var a0 := TAU * i / sides; var a1 := TAU * (i + 1) / sides
		var n0 := s * cos(a0) + t * sin(a0); var n1 := s * cos(a1) + t * sin(a1)
		var u0 := lerpf(uv.x, uv.y, absf(2.0 * i / sides - 1.0)); var u1 := lerpf(uv.x, uv.y, absf(2.0 * (i + 1) / sides - 1.0))
		var pts := [[a + n0 * ra, n0, Vector2(u0, uv.z)], [b + n0 * rb, n0, Vector2(u0, uv.w)], [b + n1 * rb, n1, Vector2(u1, uv.w)],
			[a + n0 * ra, n0, Vector2(u0, uv.z)], [b + n1 * rb, n1, Vector2(u1, uv.w)], [a + n1 * ra, n1, Vector2(u1, uv.z)]]
		for p: Array in pts:
			st.set_color(col); st.set_normal(p[1]); st.set_uv(p[2]); st.add_vertex(p[0])

## A round tube along `path` with a radius per point: one skin with smooth normals (rings share their corners;
## the cross-section's frame is carried along the path, so bends do not twist or kink).
static func _sweep(st: SurfaceTool, path: Array, radii: Array, col: Color, sides := 16) -> void:
	var rings := []
	var prev_s := Vector3.ZERO
	for i in path.size():
		var d: Vector3 = ((path[mini(i + 1, path.size() - 1)] as Vector3) - (path[maxi(i - 1, 0)] as Vector3)).normalized()
		var s := prev_s - d * prev_s.dot(d)
		if s.length() < 1e-4: s = d.cross(Vector3.FORWARD if absf(d.z) < 0.9 else Vector3.RIGHT)
		s = s.normalized(); prev_s = s
		var t := d.cross(s)
		var ring := []
		for k in sides + 1:
			var a := TAU * k / sides
			var n := s * cos(a) + t * sin(a)
			ring.append([(path[i] as Vector3) + n * float(radii[i]), n])
		rings.append(ring)
	for i in rings.size() - 1:
		for k in sides:
			var q := [rings[i][k], rings[i + 1][k], rings[i + 1][k + 1], rings[i][k + 1]]
			for j: int in [0, 1, 2, 0, 2, 3]:
				st.set_color(col); st.set_normal(q[j][1]); st.set_uv(Vector2.ZERO); st.add_vertex(q[j][0])

## An ellipsoid (smooth). half: 0 = whole, -1 = only its lower half (a bowl), 1 = only its upper half.
static func _ellipsoid(st: SurfaceTool, c: Vector3, rad: Vector3, col: Color, segs := 24, rings := 12, half := 0) -> void:
	var lat0 := -PI / 2.0 if half <= 0 else 0.0; var lat1 := PI / 2.0 if half >= 0 else 0.0
	var pt := func(i: int, j: int) -> Array:
		var lat := lerpf(lat0, lat1, float(j) / rings); var lon := TAU * i / segs
		var u := Vector3(cos(lat) * cos(lon), sin(lat), cos(lat) * sin(lon))
		return [c + u * rad, (u / rad).normalized()]
	for j in rings:
		for i in segs:
			var q := [pt.call(i, j), pt.call(i + 1, j), pt.call(i + 1, j + 1), pt.call(i, j + 1)]
			for k: int in [0, 1, 2, 0, 2, 3]:
				st.set_color(col); st.set_normal(q[k][1]); st.set_uv(Vector2.ZERO); st.add_vertex(q[k][0])

static func _box(st: SurfaceTool, lo: Vector3, hi: Vector3, col: Color) -> void:
	var c := (lo + hi) * 0.5; var e := (hi - lo) * 0.5
	for ax in 3:
		for sg: float in [-1.0, 1.0]:
			var n := Vector3.ZERO; n[ax] = sg
			var u := Vector3.ZERO; u[(ax + 1) % 3] = 1.0
			var v := Vector3.ZERO; v[(ax + 2) % 3] = 1.0
			var o := c + n * e
			var k := [o - u * e - v * e, o + u * e - v * e, o + u * e + v * e, o - u * e - v * e, o + u * e + v * e, o - u * e + v * e]
			for p: Vector3 in k:
				st.set_color(col); st.set_normal(n); st.set_uv(Vector2.ZERO); st.add_vertex(p)

## A flat cut-out of the picture: its uv box (u0, v0, u1, v1) at depth z, in the sprite's frame.
static func _picture_quad(st: SurfaceTool, w: float, h: float, box: Array, z: float) -> void:
	var c := [Vector2(box[0], box[3]), Vector2(box[2], box[3]), Vector2(box[2], box[1]), Vector2(box[0], box[3]), Vector2(box[2], box[1]), Vector2(box[0], box[1])]
	for uv: Vector2 in c:
		st.set_color(Color.WHITE); st.set_normal(Vector3(0, 0, 1)); st.set_uv(uv); st.add_vertex(Vector3(uv.x * w, (1.0 - uv.y) * h, z))

## The surfaces as one mesh. Every triangle is wound so that its front (Godot: clockwise) is the side its vertex
## normals point to: the materials are two-sided, and Godot turns the normal on back faces.
static func _commit(parts: Array) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	for p: Array in parts:
		var arr := (p[0] as SurfaceTool).commit_to_arrays()
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]; var n: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		var uv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]; var col: PackedColorArray = arr[Mesh.ARRAY_COLOR]
		for i in range(0, v.size() - 2, 3):
			if (v[i + 2] - v[i]).cross(v[i + 1] - v[i]).dot(n[i] + n[i + 1] + n[i + 2]) >= 0.0: continue
			var a := v[i + 1]; v[i + 1] = v[i + 2]; v[i + 2] = a
			var b := n[i + 1]; n[i + 1] = n[i + 2]; n[i + 2] = b
			if uv.size() == v.size(): var c := uv[i + 1]; uv[i + 1] = uv[i + 2]; uv[i + 2] = c
			if col.size() == v.size(): var d := col[i + 1]; col[i + 1] = col[i + 2]; col[i + 2] = d
		arr[Mesh.ARRAY_VERTEX] = v; arr[Mesh.ARRAY_NORMAL] = n
		if uv.size() == v.size(): arr[Mesh.ARRAY_TEX_UV] = uv
		if col.size() == v.size(): arr[Mesh.ARRAY_COLOR] = col
		arr[Mesh.ARRAY_INDEX] = null
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		mesh.surface_set_material(mesh.get_surface_count() - 1, p[1])
	return mesh

## The artwork of sprite material `name`: {"tex", "box" (uv box of the artwork in the SPRITE's picture), "own"
## (true: tex is the cut-out artwork itself, upscaled; false: tex is the whole sprite texture)}. `box`: the uv box
## when no upscaled artwork exists ([]: a sign, its board is looked for in the picture, sign_box).
func art_of(name: String, tex: Texture2D, box: Array) -> Dictionary:
	if _art.has(name): return {"tex": _art[name].tex, "box": _art[name].box, "own": true}
	if box.is_empty(): box = sign_box(tex)
	if box.is_empty(): return {}
	return {"tex": tex, "box": box, "own": false}

## uv of a point of the sprite's picture (u, v) in artwork `art`.
static func _art_uv(art: Dictionary, u: float, v: float) -> Vector2:
	if not art.own: return Vector2(u, v)
	var b: Array = art.box
	return Vector2((u - float(b[0])) / (float(b[2]) - float(b[0])), (v - float(b[1])) / (float(b[3]) - float(b[1])))

## A material showing artwork (opaque: the object's own outline cuts it).
static func _art_mat(tex: Texture2D, rough: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new(); m.albedo_texture = tex; m.roughness = rough; m.metallic_specular = 0.4
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m

## Road sign in the sprite's frame: a plate SIGN_THICK thick with the outline of the picture's board (`box`, uv;
## a diamond standing on its corner or a rectangle, corners rounded), the graphic `face` on its front (+z, the side
## the picture reads from; `mirror`: the graphic mirrored), a bare metal back with two bracket rails, and a round post behind it held by two clamps.
const SIGN_THICK := 0.006
const SIGN_POST_R := 0.035
static func build_sign(w: float, h: float, face: Dictionary, rect: bool, box: Array, mirror := false) -> ArrayMesh:
	var x0 := float(box[0]) * w; var x1 := float(box[2]) * w
	var y1 := (1.0 - float(box[1])) * h; var y0 := (1.0 - float(box[3])) * h
	var cx := (x0 + x1) * 0.5; var cy := (y0 + y1) * 0.5
	var corners := PackedVector2Array([Vector2(cx, y1), Vector2(x1, cy), Vector2(cx, y0), Vector2(x0, cy)])
	if rect: corners = PackedVector2Array([Vector2(x0, y1), Vector2(x1, y1), Vector2(x1, y0), Vector2(x0, y0)])
	var rr := 0.035 if rect else 0.06
	var outline := PackedVector2Array()
	for i in 4:                                            # every corner rounded (a quadratic arc of 5 points)
		var p := corners[i]; var a := corners[(i + 3) % 4]; var b := corners[(i + 1) % 4]
		var pa := p + (a - p).normalized() * rr; var pb := p + (b - p).normalized() * rr
		for k in 5:
			var t := k / 4.0
			outline.append(pa.lerp(p, t).lerp(p.lerp(pb, t), t))
	var fb: Array = face.box                               # the graphic maps over the board's box, whatever picture it is from
	var fuv := func(q: Vector2) -> Vector2:
		var u := (q.x - x0) / (x1 - x0); var v := (y1 - q.y) / (y1 - y0)
		if mirror: u = 1.0 - u
		return Vector2(u, v) if face.own else Vector2(lerpf(fb[0], fb[2], u), lerpf(fb[1], fb[3], v))
	var front := SurfaceTool.new(); front.begin(Mesh.PRIMITIVE_TRIANGLES)
	var metal := SurfaceTool.new(); metal.begin(Mesh.PRIMITIVE_TRIANGLES)
	var t := SIGN_THICK * 0.5
	var n := outline.size()
	var c2 := Vector2(cx, cy)
	for i in n:
		var a := outline[i]; var b := outline[(i + 1) % n]
		for q: Vector2 in [c2, a, b]:
			front.set_normal(Vector3(0, 0, 1)); front.set_uv(fuv.call(q)); front.set_color(Color.WHITE); front.add_vertex(Vector3(q.x, q.y, t))
		for q: Vector2 in [c2, a, b]:
			metal.set_normal(Vector3(0, 0, -1)); metal.set_uv(Vector2.ZERO); metal.set_color(METAL); metal.add_vertex(Vector3(q.x, q.y, -t))
		var en := Vector3(b.y - a.y, a.x - b.x, 0).normalized()
		if en.dot(Vector3(a.x - cx, a.y - cy, 0)) < 0.0: en = -en
		for q: Array in [[a, t], [b, t], [b, -t], [a, t], [b, -t], [a, -t]]:                  # the rim
			metal.set_normal(en); metal.set_uv(Vector2.ZERO); metal.set_color(METAL.lightened(0.15)); metal.add_vertex(Vector3((q[0] as Vector2).x, (q[0] as Vector2).y, q[1]))
	# back: two bracket rails, the post behind them, a clamp around the post at each rail, a cap
	var pr := SIGN_POST_R
	var pz := -(t + 0.03 + pr)
	var bh := y1 - y0
	for ry: float in [cy + bh * 0.2, cy - bh * 0.2]:
		var half := (x1 - x0) * (0.3 if not rect else 0.42)
		_box(metal, Vector3(cx - half, ry - 0.02, -t - 0.03), Vector3(cx + half, ry + 0.02, -t), METAL.darkened(0.12))
		_box(metal, Vector3(cx - pr - 0.012, ry - 0.03, pz - pr - 0.012), Vector3(cx + pr + 0.012, ry + 0.03, -t - 0.03), METAL.darkened(0.25))
	_tube(metal, Vector3(cx, 0, pz), Vector3(cx, cy + bh * 0.33, pz), pr, pr, METAL, 12)
	_box(metal, Vector3(cx - pr, cy + bh * 0.33 - 0.002, pz - pr), Vector3(cx + pr, cy + bh * 0.33 + 0.012, pz + pr), METAL.darkened(0.2))
	return _commit([[front, _art_mat(face.tex, 0.5)], [metal, _steel()]])

## uv box [u0, v0, u1, v1] of a sign picture's board: everything above its post, the post being the rows whose opaque
## run is narrow (at most a fifth of the widest row), above an optional wider foot (as build_assets.py
## sign_board_box). [] if the picture has no such post, or no pixels can be read (headless).
func sign_box(tex: Texture2D) -> Array:
	if _sign.has(tex): return _sign[tex]
	var out := []
	var img := tex.get_image()
	if img != null and not img.is_empty():
		if img.is_compressed(): img = img.duplicate(); img.decompress()
		var w := img.get_width(); var h := img.get_height()
		var x0 := PackedInt32Array(); var x1 := PackedInt32Array(); var widest := 0
		for y in h:
			var a := -1; var b := -1
			for x in w:
				if img.get_pixel(x, y).a > 0.5:
					if a < 0: a = x
					b = x
			x0.append(a); x1.append(b); widest = maxi(widest, b - a + 1 if a >= 0 else 0)
		var narrow := maxi(widest / 5, 2)
		var bottom := h - 1
		while bottom >= 0 and (x0[bottom] < 0 or x1[bottom] - x0[bottom] + 1 > narrow): bottom -= 1
		var top := bottom
		while top >= 0 and x0[top] >= 0 and x1[top] - x0[top] + 1 <= narrow: top -= 1
		if bottom - top >= 4 and top > 2 and widest >= 8:
			var bx0 := w; var bx1 := 0; var by0 := top
			for y in range(top + 1):
				if x0[y] < 0: continue
				bx0 = mini(bx0, x0[y]); bx1 = maxi(bx1, x1[y] + 1); by0 = mini(by0, y)
			out = [float(bx0) / w, float(by0) / h, float(bx1) / w, float(top + 1) / h]
	_sign[tex] = out
	return out

static func _col(a: Array) -> Color:
	return Color(a[0], a[1], a[2])

## Street lamp: `pole_u` = the pole's place in the picture, `arm_v` = the arm's row, `head` = uv box of the lamp
## head, `lens` = uv of the lens (lights/street_<T>.json "uv": the light stands there, so the head must too),
## `banner` = uv box of the banner, kept as the picture. The lens glows when the track's street lamps burn.
static func build_lamp(tex: Texture2D, w: float, h: float, par: Dictionary, lamps_on: bool, art: Dictionary = {}) -> ArrayMesh:
	var steel := _col(par.get("color", [0.45, 0.45, 0.47]))
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var px := float(par.pole_u) * w; var ay := (1.0 - float(par.arm_v)) * h
	var hb: Array = par.head
	var r := float(par.get("radius", 0.09))
	var lu: Array = par.lens
	var lc := Vector3(float(lu[0]) * w, (1.0 - float(lu[1])) * h, 0)        # the lens: where track_lights.gd has the light
	# foot: a base plate with four bolts, a conical shoe, a collar
	_box(st, Vector3(px - 0.2, 0.0, -0.2), Vector3(px + 0.2, 0.03, 0.2), steel.darkened(0.15))
	for bx: float in [-0.15, 0.15]:
		for bz: float in [-0.15, 0.15]:
			_tube(st, Vector3(px + bx, 0.03, bz), Vector3(px + bx, 0.07, bz), 0.018, 0.018, steel.darkened(0.3), 8)
	_sweep(st, [Vector3(px, 0.03, 0), Vector3(px, 0.10, 0), Vector3(px, 0.55, 0), Vector3(px, 0.62, 0)], [r * 1.9, r * 1.9, r * 1.45, r * 1.3], steel, 24)
	# the mast: one conical tube from the shoe up, bent in a smooth quarter circle into the arm, on to the head
	var bend := 0.75
	var path: Array = [Vector3(px, 0.62, 0), Vector3(px, 1.2, 0), Vector3(px, 1.26, 0), Vector3(px, 1.32, 0), Vector3(px, ay - bend, 0)]
	var radii: Array = [r * 1.25, r * 1.2, r * 1.32, r * 1.18, r * 0.95]                 # (a collar at 1.26 m)
	for i in range(1, 19):
		var a := PI / 2.0 * i / 18.0
		path.append(Vector3(px + bend * (1.0 - cos(a)), ay - bend + bend * sin(a), 0)); radii.append(r * lerpf(0.95, 0.8, i / 18.0))
	var neck := Vector3(lc.x - 0.42, ay, 0)
	path.append(neck); radii.append(r * 0.7)
	_sweep(st, path, radii, steel, 20)
	_sweep(st, [neck - Vector3(0.1, 0, 0), neck - Vector3(0.08, 0, 0), neck + Vector3(0.05, 0, 0)], [r * 0.7, r * 0.95, r * 0.95], steel.darkened(0.2), 16)   # the head's socket
	# the luminaire: a cobra head (a flattened shell over the lens), and under it the glass bowl at the lens
	var head_c := Vector3(lc.x + 0.02, lc.y + 0.075, 0)
	_ellipsoid(st, head_c, Vector3(0.47, 0.115, 0.2), steel.darkened(0.3), 28, 14, 0)
	var lens := SurfaceTool.new(); lens.begin(Mesh.PRIMITIVE_TRIANGLES)
	_ellipsoid(lens, lc + Vector3(0.03, 0.045, 0), Vector3(0.3, 0.12, 0.145), _col(par.get("lens_color", [1.0, 0.84, 0.3])) if lamps_on else Color(0.82, 0.84, 0.8), 24, 10, -1)
	var glass := _paint_mat(0.12, _col(par.get("lens_color", [1.0, 0.84, 0.3])) if lamps_on else Color(0, 0, 0))
	glass.metallic_specular = 0.9
	var parts := [[st, _steel()], [lens, glass]]
	if par.has("banner") and not art.is_empty():
		# two banners of cloth, one on each side of the pole, each hung between an upper and a lower bracket arm and
		# bellied a little by the wind; the game's banner artwork on them (both faces)
		var bn: Array = par.banner
		var b := SurfaceTool.new(); b.begin(Mesh.PRIMITIVE_TRIANGLES)
		var yt := (1.0 - float(bn[1])) * h - 0.04; var yb := (1.0 - float(bn[3])) * h + 0.04
		var gap := (r + 0.05) / w
		for arm_y: float in [yt, yb]:
			_tube(st, Vector3(float(bn[0]) * w, arm_y, 0), Vector3(float(bn[2]) * w, arm_y, 0), 0.018, 0.018, steel, 12)
			_sweep(st, [Vector3(px, arm_y - 0.05, 0), Vector3(px, arm_y - 0.03, 0), Vector3(px, arm_y + 0.03, 0), Vector3(px, arm_y + 0.05, 0)], [r * 1.0, r * 1.2, r * 1.2, r * 1.0], steel.darkened(0.15), 20)   # a clamp
		for side: Array in [[float(bn[0]) + 0.01, float(par.pole_u) - gap, 1.0], [float(par.pole_u) + gap, float(bn[2]) - 0.01, -1.0]]:
			var rows := 8; var cols := 3
			var grid := []
			for j in rows + 1:
				for i in cols + 1:
					var tu := float(i) / cols; var tv := float(j) / rows
					var u := lerpf(side[0], side[1], tu)
					var y := lerpf(yt - 0.02, yb + 0.02, tv)
					var free := tu if side[2] > 0.0 else 1.0 - tu            # 0 at the outer edge ... 1 at the pole
					var z := 0.07 * sin(PI * tv) * (0.45 + 0.55 * sin(PI * free)) + 0.012 * sin(tv * 9.0 + tu * 3.0)
					grid.append([Vector3(u * w, y, z), _art_uv(art, u, 1.0 - y / h)])
			for j in rows:
				for i in cols:
					var q := [grid[j * (cols + 1) + i], grid[j * (cols + 1) + i + 1], grid[(j + 1) * (cols + 1) + i + 1], grid[(j + 1) * (cols + 1) + i]]
					var nrm := ((q[1][0] as Vector3) - (q[0][0] as Vector3)).cross((q[3][0] as Vector3) - (q[0][0] as Vector3)).normalized()
					if nrm.z < 0.0: nrm = -nrm
					for k: int in [0, 1, 2, 0, 2, 3]:
						b.set_color(Color.WHITE); b.set_normal(nrm); b.set_uv(q[k][1]); b.add_vertex(q[k][0])
		parts.append([b, _art_mat(art.tex, 0.85) if art.own else _picture_mat(tex)])
	return _commit(parts)

## Pole: a round post carrying the picture's own column `u` (u0, u1) as its bark, radius from that width; `board`
## = a uv box of the picture kept flat in front of it (a notice board).
static func build_pole(tex: Texture2D, w: float, h: float, par: Dictionary) -> ArrayMesh:
	var u: Array = par.u
	var r := (float(u[1]) - float(u[0])) * w * 0.5
	var cx := (float(u[0]) + float(u[1])) * 0.5 * w
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var v0 := float(par.get("top_v", 0.0))
	_tube(st, Vector3(cx, 0, 0), Vector3(cx, (1.0 - v0) * h, 0), r, r * 0.9, Color.WHITE, 10, Vector4(u[0], u[1], 1.0, v0))
	if par.has("board"): _picture_quad(st, w, h, par.board, r + 0.03)
	return _commit([[st, _picture_mat(tex)]])

## Beach parasol: a tilted pole from `foot` to `hub` (uv in the picture) and a shallow cone of coloured panels
## (`colors`, sRGB) of `radius` m around the hub, its axis leaning as in the picture (`lean`: along u, up, out).
static func build_parasol(w: float, h: float, par: Dictionary) -> ArrayMesh:
	var f: Array = par.foot; var hb: Array = par.hub
	var foot := Vector3(float(f[0]) * w, (1.0 - float(f[1])) * h, 0); var hub := Vector3(float(hb[0]) * w, (1.0 - float(hb[1])) * h, 0)
	var ln: Array = par.get("lean", [-0.45, 0.8, 0.35])
	var axis := Vector3(ln[0], ln[1], ln[2]).normalized()
	var radius := float(par.get("radius", 1.3))
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_tube(st, foot, hub, 0.02, 0.02, Color(0.85, 0.85, 0.85), 6)
	var apex := hub + axis * radius * 0.38
	var s := axis.cross(Vector3.FORWARD).normalized(); var t := s.cross(axis)
	var cols: Array = par.colors
	var n := cols.size()
	for i in n:
		var a0 := TAU * i / n; var a1 := TAU * (i + 1) / n
		var p0 := hub + (s * cos(a0) + t * sin(a0)) * radius; var p1 := hub + (s * cos(a1) + t * sin(a1)) * radius
		var nrm := (p0 - apex).cross(p1 - apex).normalized()
		if nrm.dot(axis) < 0.0: nrm = -nrm
		for p: Vector3 in [apex, p0, p1]:
			st.set_color(_col(cols[i])); st.set_normal(nrm); st.set_uv(Vector2.ZERO); st.add_vertex(p)
		_tube(st, hub + axis * 0.03, (p0 + axis * 0.0), 0.006, 0.006, Color(0.8, 0.8, 0.8), 3)     # a rib
	return _commit([[st, _paint_mat(0.75)]])
