## Modern look, roadside props (Reloaded only, EXPERIMENTAL, follows ModernMaterial.enabled: --modern; docs/GRAPHICS.md
## "Modern look"): the game's bitmap props (flat sprites) of a track drawn as 3D objects, by the table "props" of
## modern/<T>.json (glb material name of the sprite -> replacement; only CL1 so far):
##   {"model": <name>}   a plant model of modern/sets.json "models" (assets/modern/props/, ASSETS.md), scaled to the
##                       sprite's height, its foot at the sprite's foot, turned by a fixed random angle per prop;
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
		scene.free()
	if out.is_empty(): push_warning("modern look: no model " + name)
	_mesh[name] = out
	return out

## Replaces the drawing of the props in `prop_meshes` (main.gd: prop index -> its prop_<i> nodes) by the table of
## `track`; nothing while the look is off or the track has no "props" table. `skip`: nodes main.gd animates.
func apply(modern: ModernMaterial, track: String, road: TrackRoad, prop_meshes: Dictionary, skip: Dictionary) -> void:
	models = 0; signs = 0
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
	# the sprite (and its sun-facing shadow copy) only beyond the range
	for far: GeometryInstance3D in [mi, mi.get_node_or_null("sun_shadow") as GeometryInstance3D]:
		if far == null: continue
		far.visibility_range_begin = r; far.visibility_range_begin_margin = RANGE_MARGIN
	mi.set_meta("modern_prop", true)                   # CarLights.update_prop_shadows: no lamp-facing sprite copy
	return true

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
