## Modern look, grass on the verges (Reloaded only, EXPERIMENTAL, follows ModernMaterial.enabled: --modern;
## docs/GRAPHICS.md "Modern look"): tufts of grass standing on the terrain beside the road, where the track's table
## (modern/<T>.json "materials") makes the ground grass: materials of class "grass", and the grass part of a
## two-layer material ("b": "grass": only where the game texture's own mask says grass, as the shader blends it).
## Never on asphalt, gravel, rock, sand or the sea (those materials get none), never inside the road's verges
## (TrackRoad.verge_l / verge_r + ROAD_CLEAR), not on steep faces. Every tuft stands on a point of a terrain triangle
## (no floating) and takes the ground's own colour there (the game texel), so it matches the verge it grows from.
## Tufts = three crossed cards with one of four pictures (assets/modern/grass/grass_tufts.png, made from ambientCG
## Foliage001 by tools/make_modern_props.py grass: two green, a tall one, a dry one), one MultiMesh per track chunk
## (24 m of road, both sides), drawn within RANGE m of the camera; towards RANGE the tufts shrink into the ground
## (no pop, no blending). A little wind moves the tips.
##
## main.gd keeps one instance (`modern_grass`): apply() after ModernMaterial.apply_to.
class_name ModernGrass
extends RefCounted

const DENSITY := 1.3             # tufts per m² of grass ground (no panel knob: change here)
const REACH := 20.0              # m from the road's centre line up to which tufts are planted
const ROAD_CLEAR := 0.6          # m beyond the road's verge that stay free
const RANGE := 85.0              # m from the camera at which the tufts have shrunk away (drawn up to RANGE + chunk size)
const MIN_UP := 0.55             # the ground's normal must point up at least this much (no tufts on walls)
const TUFT_W := 0.6              # m width of a card
const TUFT_H := 0.36             # m height of a card (x 0.7 ... 1.3 per tuft; the tall picture x 1.3)
const WIND := 0.05               # m the tips sway
const MAX_TUFTS := 400000        # a track is not planted beyond this many (the density is scaled down)

## Placeholders: none. Per instance: COLOR = the ground's colour, INSTANCE_CUSTOM.x = picture 0 ... 3 / 4, .y = phase.
## Lit like the ground it stands on (normal up), alpha test with a threshold that drops with the mip level (the
## blades thin out in the smaller mips), darker at the foot.
const SHADER := """
shader_type spatial;
render_mode cull_disabled;
uniform sampler2D tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform float range = 85.0;
uniform float wind = 0.05;
varying vec3 ground;
varying float tip;
void vertex() {
	tip = 1.0 - UV.y;
	UV.x = (UV.x + floor(INSTANCE_CUSTOM.x * 4.0 + 0.5)) * 0.25;
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float shrink = 1.0 - smoothstep(range * 0.6, range, distance(wp, CAMERA_POSITION_WORLD));
	VERTEX.y *= shrink;
	float ph = INSTANCE_CUSTOM.y * 6.2832 + wp.x * 0.35 + wp.z * 0.27;
	VERTEX.x += (sin(TIME * 1.6 + ph) + 0.5 * sin(TIME * 3.7 + ph * 1.7)) * wind * tip * tip;
	VERTEX.z += cos(TIME * 1.3 + ph) * wind * 0.6 * tip * tip;
	NORMAL = vec3(0.0, 1.0, 0.0);
	ground = COLOR.rgb;
}
void fragment() {
	vec4 c = texture(tex, UV);
	vec2 ts = vec2(textureSize(tex, 0));
	vec2 dx = dFdx(UV) * ts, dy = dFdy(UV) * ts;
	float lod = 0.5 * log2(max(max(dot(dx, dx), dot(dy, dy)), 1e-8));
	ALPHA = c.a; ALPHA_SCISSOR_THRESHOLD = mix(0.45, 0.18, clamp(lod / 3.0, 0.0, 1.0));
	// the ground's colour carries the tuft; the picture gives the blades' light and dark and a little of its green
	float l = dot(c.rgb, vec3(0.3, 0.6, 0.1));
	vec3 col = mix(ground * (0.4 + 1.25 * l), c.rgb * 0.8, 0.25);
	ALBEDO = col * mix(0.55, 1.0, smoothstep(0.0, 0.6, tip));
	ROUGHNESS = 0.75; SPECULAR = 0.25;
	BACKLIGHT = vec3(0.08, 0.1, 0.04);
	NORMAL = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
}
"""

static var _cache := {}          # "<track>/<variant>" -> {chunk: [transforms PackedFloat32Array (12 + 4 + 4 per tuft), count]}
var tufts := 0                   # tufts planted on the current track
var chunks := 0                  # MultiMeshes of the current track
var samples := PackedVector3Array()   # every 16th tuft's place (verify scripts)
var _mesh: ArrayMesh
var _mat: ShaderMaterial

## Plants the track; nothing while the look is off or the table names no grass.
func apply(modern: ModernMaterial, model: Node3D, track: String, variant: String, road: TrackRoad, parent: Node3D) -> void:
	tufts = 0; chunks = 0; samples = PackedVector3Array()
	var table: Dictionary = ModernMaterial.load_table(track).get("materials", {}) if modern.enabled else {}
	var want := {}               # material name -> the mask [mode, lo, hi] of a "b" grass layer, or [] (all grass)
	for name: String in table:
		var e: Dictionary = table[name]
		if str(e.get("class", "")) == "grass": want[name] = []
		elif str(e.get("b", "")) == "grass": want[name] = e.get("mask", ["sat", 0.25, 0.45])
	if want.is_empty() or road == null: return
	var key := track + "/" + variant
	if not _cache.has(key): _cache[key] = _plant(model, road, want)
	var planted: Dictionary = _cache[key]
	if _mesh == null: _build_mesh(modern)
	for c: int in planted:
		var buf: PackedFloat32Array = planted[c][0]; var n: int = planted[c][1]
		var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true; mm.use_custom_data = true
		mm.mesh = _mesh; mm.instance_count = n; mm.buffer = buf
		var mi := MultiMeshInstance3D.new(); mi.name = "modern_grass"; mi.multimesh = mm
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visibility_range_end = RANGE + 30.0
		parent.add_child(mi)
		# the chunk's instances lie around its road nodes: the node's own origin stays at 0 (transforms are global),
		# so the visibility range needs the instances' centre
		var centre := road.pos[road.node(c * 4 + 2)]
		mi.global_position = centre
		tufts += n; chunks += 1
		for k in range(0, n, 16): samples.append(Vector3(buf[k * 20 + 3], buf[k * 20 + 7], buf[k * 20 + 11]) + centre)

func _build_mesh(modern: ModernMaterial) -> void:
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in 3:
		var a := PI * k / 3.0 + 0.3
		var d := Vector3(cos(a), 0, sin(a)) * TUFT_W * 0.5
		var q := [[-d, Vector2(0, 1)], [d, Vector2(1, 1)], [d + Vector3.UP * TUFT_H, Vector2(1, 0)], [-d + Vector3.UP * TUFT_H, Vector2(0, 0)]]
		for i: int in [0, 1, 2, 0, 2, 3]:
			st.set_normal(Vector3.UP); st.set_uv(q[i][1]); st.add_vertex(q[i][0])
	_mesh = st.commit()
	var sh := Shader.new(); sh.code = SHADER
	_mat = ShaderMaterial.new(); _mat.shader = sh
	_mat.set_shader_parameter("tex", modern.texture(ModernMaterial.ASSET_DIR + "/grass/grass_tufts.png"))
	_mat.set_shader_parameter("range", RANGE); _mat.set_shader_parameter("wind", WIND)
	_mesh.surface_set_material(0, _mat)
	_mesh.custom_aabb = AABB(Vector3(-1, -0.2, -1), Vector3(2, 1.5, 2))

## The tufts of a track: {chunk: [MultiMesh buffer relative to the chunk's centre node, count]}. Random points on
## the wanted materials' terrain triangles (area x DENSITY), kept where the ground is grass there.
func _plant(model: Node3D, road: TrackRoad, want: Dictionary) -> Dictionary:
	var rng := RandomNumberGenerator.new(); rng.seed = 1996
	var images := {}             # Material -> Image of the game texture (null: no pixels, e.g. headless)
	var out := {}
	var total := 0
	var density := DENSITY
	var stack: Array[Node] = [model]
	var meshes: Array[MeshInstance3D] = []
	while not stack.is_empty():
		var nd: Node = stack.pop_back()
		stack.append_array(nd.get_children())
		var mi := nd as MeshInstance3D
		if mi == null or mi.mesh == null or not str(mi.name).begins_with("terrain_chunk_"): continue
		var m := mi.mesh.surface_get_material(0)
		if m != null and want.has(m.resource_name): meshes.append(mi)
	for mi in meshes:
		var m := mi.mesh.surface_get_material(0)
		var mask: Array = want[m.resource_name]
		if not images.has(m):
			var img: Image = null
			var t: Variant = (m as ShaderMaterial).get_shader_parameter("albedo_tex") if m is ShaderMaterial else null
			if t is Texture2D:
				img = (t as Texture2D).get_image()
				if img != null and not img.is_empty():
					if img.is_compressed(): img = img.duplicate(); img.decompress()
					if img.has_mipmaps(): img = img.duplicate(); img.clear_mipmaps()
				else: img = null
			images[m] = img
		var img: Image = images[m]
		if img == null and not mask.is_empty(): continue      # the grass part cannot be told without pixels
		var c := int(str(mi.name).get_slice("_", 2))
		var centre := road.pos[road.node(c * 4 + 2)]
		var arr := mi.mesh.surface_get_arrays(0)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]; var uv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
		var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array(range(v.size()))
		var g := mi.global_transform
		var us: Vector3 = (m as ShaderMaterial).get_shader_parameter("uv_scale") if m is ShaderMaterial else Vector3.ONE
		for t in range(0, idx.size() - 2, 3):
			var a := g * v[idx[t]]; var b := g * v[idx[t + 1]]; var e := g * v[idx[t + 2]]
			var nrm := (b - a).cross(e - a)
			var area := nrm.length() * 0.5
			if area < 0.01: continue
			nrm /= area * 2.0
			if absf(nrm.y) < MIN_UP: continue
			# one look at the road per triangle: its segment, and whether it lies within reach at all
			var mid := (a + b + e) / 3.0
			var seg := road.track_segment(c * 4 + 2, Vector2(mid.x, mid.z))
			if absf(road.lateral(seg, Vector2(mid.x, mid.z))) > REACH + 12.0: continue
			var nn := road.node(seg)
			var want_n := area * density
			var n := int(want_n) + (1 if rng.randf() < want_n - int(want_n) else 0)
			for k in n:
				var r1 := sqrt(rng.randf()); var r2 := rng.randf()
				var w0 := 1.0 - r1; var w1 := r1 * (1.0 - r2); var w2 := r1 * r2
				var p := a * w0 + b * w1 + e * w2
				var lat := road.lateral(seg, Vector2(p.x, p.z))
				if lat > -(road.verge_l[nn] + ROAD_CLEAR) and lat < road.verge_r[nn] + ROAD_CLEAR: continue
				if absf(lat) > REACH: continue
				var col := Color(0.42, 0.45, 0.2)
				if img != null:
					var q := uv[idx[t]] * w0 + uv[idx[t + 1]] * w1 + uv[idx[t + 2]] * w2
					q = Vector2(fposmod(q.x * us.x, 1.0), fposmod(q.y * us.y, 1.0))
					col = img.get_pixel(mini(int(q.x * img.get_width()), img.get_width() - 1), mini(int(q.y * img.get_height()), img.get_height() - 1))
					if not mask.is_empty():
						var mx := maxf(col.r, maxf(col.g, col.b))
						var lin := col.srgb_to_linear()                     # the shader's mask works on linear texels
						var lm := maxf(lin.r, maxf(lin.g, lin.b))
						var val := (lm - minf(lin.r, minf(lin.g, lin.b))) / maxf(lm, 1e-4) if str(mask[0]) != "green" else (lin.g - lin.r) / maxf(lm, 1e-4)
						if val < float(mask[2]) or mx < 0.08: continue
				if not out.has(c): out[c] = [PackedFloat32Array(), 0]
				var kind := rng.randi_range(0, 3) if rng.randf() < 0.45 else rng.randi_range(0, 1)   # mostly the two green ones
				var s := rng.randf_range(0.7, 1.3) * (1.3 if kind == 2 else 1.0)
				var yaw := rng.randf() * TAU
				var bx := Vector3(cos(yaw), 0, -sin(yaw)) * s; var bz := Vector3(sin(yaw), 0, cos(yaw)) * s
				var o := p - centre - Vector3(0, 0.03, 0)
				var buf: PackedFloat32Array = out[c][0]
				buf.append_array(PackedFloat32Array([bx.x, 0.0, bz.x, o.x, 0.0, s, 0.0, o.y, bx.z, 0.0, bz.z, o.z,
					col.r, col.g, col.b, 1.0, kind / 4.0, rng.randf(), 0.0, 0.0]))
				out[c][0] = buf; out[c][1] = int(out[c][1]) + 1
				total += 1
		if total > MAX_TUFTS: density = 0.0
	return out
