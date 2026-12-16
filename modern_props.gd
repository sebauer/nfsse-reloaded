## Modern look, roadside props (Reloaded only, EXPERIMENTAL, follows ModernMaterial.enabled: --modern; docs/GRAPHICS.md
## "Modern look"): the game's bitmap props (flat sprites) of a track drawn as 3D objects, by the table "props" of
## modern/<T>.json (glb material name of the sprite -> replacement; only CL1 so far):
##   {"model": <name>}   a plant model of modern/sets.json "models" (assets/modern/props/, ASSETS.md), scaled to the
##                       sprite's height, its foot at the sprite's foot, turned by a fixed random angle per prop;
##   {"lamp": {...}}, {"pole": {...}}, {"parasol": {...}}   objects built here from the sprite's own measures
##                       (build_lamp, build_pole, build_parasol): tubes and boxes where the picture has them, the
##                       picture itself only for what is art (a lamp's banner, a pole's notice board);
##   {"sign": true}      a road sign: the sprite's own picture stays (it is the game's sign), but only its board is
##                       drawn from the picture, with a plain grey back, on a round 3D post.
## Only the drawing changes. The prop's node (prop_<i>) stays what main.gd, CarLights and the game logic know: the new
## parts are its children, so knocking a prop over (main.gd _draw_props turns the node) lays the model down with it,
## and collisions (TrackRoad's prop data) never see any of this. Props not in the table, animated props and glowing
## sprites (lights/emissive_<T>.json, the street lamps' lenses) keep the game's sprite.
## Far away a model is not drawn at all: beyond its "range" the game's sprite (and its sun-facing shadow copy) is
## shown instead, the model only within (visibility ranges with a margin): the sprite is the far level of detail.
##
## main.gd keeps one instance (`modern_props`): apply() after _collect_props and _collect_prop_anim.
class_name ModernProps
extends RefCounted

const RANGE_DEFAULT := 300.0     # m: within this distance of the camera the model is drawn, beyond it the sprite
const RANGE_MARGIN := 15.0       # m of hysteresis around the range
const POST_COLOR := Color(0.56, 0.57, 0.58)    # galvanised steel of the sign posts and the boards' backs
const POST_SIDES := 10

## The board of a sign: the sprite's picture inside `box` (uv; the post below it is not drawn, the 3D post stands
## there), seen from behind a plain grey plate with the same outline. Which side is the front is read from the
## picture itself (its uv runs mirrored on screen from behind). No shadows on it, as on the sprite (its sun-facing
## shadow copy would cross it).
const SIGN_SHADER := """
shader_type spatial;
render_mode cull_disabled, shadows_disabled;
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec4 box = vec4(0.0, 0.0, 1.0, 1.0);
uniform vec3 back_col : source_color = vec3(0.56, 0.57, 0.58);
uniform float flip = 1.0;
void fragment() {
	vec4 c = texture(albedo_tex, UV);
	if (UV.x < box.x || UV.x > box.z || UV.y < box.y || UV.y > box.w) c.a = 0.0;
	float hand = (dFdx(UV.x) * dFdy(UV.y) - dFdx(UV.y) * dFdy(UV.x)) * flip;
	ALBEDO = hand > 0.0 ? c.rgb : back_col;
	ALPHA = c.a; ALPHA_SCISSOR_THRESHOLD = 0.5;
	ROUGHNESS = 0.55; SPECULAR = 0.3; METALLIC = 0.0;
}
"""

var models := 0                 # props drawn as a model on the current track
var signs := 0                  # props drawn as a 3D sign
var built := 0                  # props drawn as a built object (lamp, pole, parasol)
var _built := {}                # "<kind> <material> <size>" -> Mesh
var _mesh := {}                 # model name -> [Mesh, AABB] (null: not readable)
var _sign := {}                 # Texture2D -> {"box": Vector4, "post": Vector4 (u0, u1, v0, v1)} or {} (no post found)
var _sign_shader: Shader
var _post_mat: StandardMaterial3D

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
					bm.metallic_specular = 0.25
					if bm.cull_mode == BaseMaterial3D.CULL_DISABLED:
						bm.backlight_enabled = true; bm.backlight = Color(0.25, 0.3, 0.12)
					if bm.albedo_texture == null: bm.vertex_color_use_as_albedo = true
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
	var lamps_on := TrackLights.street_on(track, variant)
	var table: Dictionary = ModernMaterial.load_table(track).get("props", {}) if modern.enabled else {}
	if table.is_empty() or road == null: return
	for i: int in prop_meshes:
		for nd: Node in prop_meshes[i]:
			var mi := nd as MeshInstance3D
			if mi == null or mi.mesh == null or mi.mesh.get_surface_count() != 1 or skip.has(mi): continue
			var bm := mi.mesh.surface_get_material(0) as BaseMaterial3D
			if bm == null or not table.has(bm.resource_name) or bm.emission_enabled: continue
			var e: Dictionary = table[bm.resource_name]
			if e.has("model"): models += int(_model(modern, mi, e, i))
			elif e.get("sign", false): signs += int(_sign_3d(mi, bm))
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
	var r := float(e.get("range", RANGE_DEFAULT))
	c.visibility_range_end = r + RANGE_MARGIN; c.visibility_range_end_margin = RANGE_MARGIN
	_far_sprite(mi, r)
	return true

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
	var key := "%s %s %.1f %.1f %s" % [kind, bm.resource_name, w, h, lamps_on]
	if not _built.has(key):
		match kind:
			"lamp": _built[key] = build_lamp(bm.albedo_texture, w, h, par, lamps_on)
			"pole": _built[key] = build_pole(bm.albedo_texture, w, h, par)
			_: _built[key] = build_parasol(w, h, par)
	var c := MeshInstance3D.new(); c.name = "modern_prop"; c.mesh = _built[key]
	mi.add_child(c)
	var x := pu / w; var y := -pv / h
	c.global_transform = Transform3D(Basis(x, y, x.cross(y)), origin + pv)
	c.layers = 1 | CarLights.HEAD_SHADOW_LAYER
	var r := float(e.get("range", RANGE_DEFAULT))
	c.visibility_range_end = r + RANGE_MARGIN; c.visibility_range_end_margin = RANGE_MARGIN
	_far_sprite(mi, r)
	return true

# --- mesh building (SurfaceTool; colours as vertex colours, sRGB) ---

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
	return m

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

static func _commit(parts: Array) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	for p: Array in parts:
		(p[0] as SurfaceTool).set_material(p[1]); (p[0] as SurfaceTool).commit(mesh)
	return mesh

static func _col(a: Array) -> Color:
	return Color(a[0], a[1], a[2])

## Street lamp: `pole_u` = the pole's place in the picture, `arm_v` = the arm's row, `head` = uv box of the lamp
## head, `lens` = uv of the lens (lights/street_<T>.json "uv": the light stands there, so the head must too),
## `banner` = uv box of the banner, kept as the picture. The lens glows when the track's street lamps burn.
static func build_lamp(tex: Texture2D, w: float, h: float, par: Dictionary, lamps_on: bool) -> ArrayMesh:
	var steel := _col(par.get("color", [0.45, 0.45, 0.47]))
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var px := float(par.pole_u) * w; var ay := (1.0 - float(par.arm_v)) * h
	var hb: Array = par.head
	var r := float(par.get("radius", 0.09))
	_tube(st, Vector3(px, 0, 0), Vector3(px, 0.9, 0), r * 1.6, r * 1.6, steel)                 # the foot
	_tube(st, Vector3(px, 0.9, 0), Vector3(px, ay - 0.35, 0), r, r * 0.8, steel)
	var bend := 6                                                                                 # a quarter bend into the arm
	var prev := Vector3(px, ay - 0.35, 0)
	for i in range(1, bend + 1):
		var a := PI / 2.0 * i / bend
		var p := Vector3(px + 0.35 * (1.0 - cos(a)), ay - 0.35 + 0.35 * sin(a), 0)
		_tube(st, prev, p, r * 0.8, r * 0.8, steel, 8); prev = p
	_tube(st, prev, Vector3(float(hb[0]) * w + 0.05, ay, 0), r * 0.8, r * 0.7, steel, 8)
	var h0 := Vector3(float(hb[0]) * w, (1.0 - float(hb[3])) * h, -0.22); var h1 := Vector3(float(hb[2]) * w, (1.0 - float(hb[1])) * h, 0.22)
	_box(st, h0, h1, steel.darkened(0.25))
	var lens := SurfaceTool.new(); lens.begin(Mesh.PRIMITIVE_TRIANGLES)
	var lu: Array = par.lens
	var lc := Vector3(float(lu[0]) * w, (1.0 - float(lu[1])) * h, 0)
	_box(lens, lc - Vector3(0.38, 0.07, 0.15), lc + Vector3(0.38, 0.03, 0.15), _col(par.get("lens_color", [1.0, 0.84, 0.3])))
	var parts := [[st, _paint_mat(0.45)], [lens, _paint_mat(0.3, _col(par.get("lens_color", [1.0, 0.84, 0.3])) if lamps_on else Color(0, 0, 0))]]
	if par.has("banner"):
		var b := SurfaceTool.new(); b.begin(Mesh.PRIMITIVE_TRIANGLES)
		_picture_quad(b, w, h, par.banner, r + 0.02)
		parts.append([b, _picture_mat(tex)])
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

## Board and post of a sign picture: the post = the bottom rows whose opaque run is narrow (at most a fifth of the
## widest row) up to the first wide row; the board = everything above. {} if the picture has no such post.
func sign_parts(tex: Texture2D) -> Dictionary:
	if _sign.has(tex): return _sign[tex]
	var out := {}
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
		var bottom := h - 1
		while bottom >= 0 and x0[bottom] < 0: bottom -= 1
		var top := bottom
		while top >= 0 and x0[top] >= 0 and x1[top] - x0[top] + 1 <= maxi(widest / 5, 2): top -= 1
		if bottom - top >= 4 and top > 2 and widest >= 8:
			var px0 := w; var px1 := 0
			for y in range(top + 1, bottom + 1): px0 = mini(px0, x0[y]); px1 = maxi(px1, x1[y] + 1)
			out = {"box": Vector4(0.0, 0.0, 1.0, float(top + 1) / h),
				"post": Vector4(float(px0) / w, float(px1) / w, float(top + 1) / h, float(bottom + 1) / h)}
	_sign[tex] = out
	return out

func _sign_3d(mi: MeshInstance3D, bm: BaseMaterial3D) -> bool:
	var parts := sign_parts(bm.albedo_texture)
	var q := quad_frame(mi)
	if parts.is_empty() or q.is_empty(): return false
	if _sign_shader == null:
		_sign_shader = Shader.new(); _sign_shader.code = SIGN_SHADER
		_post_mat = StandardMaterial3D.new(); _post_mat.albedo_color = POST_COLOR
		_post_mat.roughness = 0.45; _post_mat.metallic = 0.0; _post_mat.metallic_specular = 0.6
	var key := "modern_sign"
	if not bm.has_meta(key):
		var sm := ShaderMaterial.new(); sm.shader = _sign_shader; sm.resource_name = bm.resource_name
		sm.set_shader_parameter("albedo_tex", bm.albedo_texture); sm.set_shader_parameter("box", parts.box)
		sm.set_shader_parameter("back_col", POST_COLOR)
		bm.set_meta(key, sm)
	mi.set_surface_override_material(0, bm.get_meta(key))
	# the post: a round tube where the picture has it, from the ground up into the board (it ends behind the plate)
	var origin: Vector3 = q[0]; var pu: Vector3 = q[1]; var pv: Vector3 = q[2]
	var p: Vector4 = parts.post
	var radius := maxf((p.y - p.x) * pu.length() * 0.5, 0.025)
	var foot := origin + pu * (p.x + p.y) * 0.5 + pv * p.w
	var top := origin + pu * (p.x + p.y) * 0.5 + pv * maxf(p.z - 0.25 * (p.w - p.z), p.z * 0.5)
	var normal := pu.cross(pv).normalized()
	var cyl := CylinderMesh.new(); cyl.top_radius = radius; cyl.bottom_radius = radius
	cyl.height = foot.distance_to(top); cyl.radial_segments = POST_SIDES; cyl.rings = 1
	var c := MeshInstance3D.new(); c.name = "modern_post"; c.mesh = cyl; c.material_override = _post_mat
	c.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF      # the sprite's shadow copy has the post already
	mi.add_child(c)
	var up := (top - foot).normalized()
	var side := up.cross(normal).normalized()
	# just behind the plate (seen from the picture's readable side the plate hides the post's top)
	c.global_transform = Transform3D(Basis(side, up, side.cross(up)), (foot + top) * 0.5 - normal * (radius + 0.01) * _front_sign(pu, pv))
	c.visibility_range_end = RANGE_DEFAULT
	return true

## +1 if the picture reads right seen against pu × pv, else -1 (uv right-handed on the quad: u right, v down).
static func _front_sign(_pu: Vector3, _pv: Vector3) -> float:
	return 1.0
