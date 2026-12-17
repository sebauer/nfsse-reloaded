## Modern look, grass on the verges (Reloaded only, EXPERIMENTAL, follows ModernMaterial.enabled: --modern;
## docs/GRAPHICS.md "Modern look"): single blades of grass on the terrain beside the road, shaped, bent and moved by
## the wind in the vertex shader.
##
## The blade shader is adapted from GodotGrass by Ethan Truong (2Retr0), https://github.com/2Retr0/GodotGrass, MIT
## licence (modern/LICENSE-GodotGrass.txt): its blade shaping (per-blade hashes, clump noise for height, turn and
## bend), its wind (two scrolling noise fields: direction and strength, so gusts travel across the field as waves,
## with the turbulence running up the blade), its view-space thickening of blades seen edge-on and its widening
## with distance. Changed for this game: no height map (the blades stand on the track's terrain triangles), level of
## detail per blade instead of per tile (THIN), and the lighting: a blade is lit with the TERRAIN's normal, not its
## own, and coloured with the ground's own colour there (the game texel, as the modern terrain shows it), darker
## at the root, a little light through the tip. So grass and ground have the same brightness and colour and the
## grass can fade into the ground (blades shrink to nothing towards RANGE) without an edge.
##
## Where: as the terrain's table says (modern/<T>.json "materials"): class "grass", and the grass part of a
## two-layer material ("b": "grass": where the game texture's mask says grass, as the terrain shader blends it).
## Never on asphalt, gravel, rock, sand or the sea, never inside the road's verges (+ ROAD_CLEAR), not on faces
## steeper than MIN_UP. On all such ground up to REACH from the centre line, planted thinner far from the road (SPARSE).
## How: a MultiMesh instance is a PATCH: one mesh of BLADES blades scattered over a disc (their roots; the blade's
## shape comes from the shader), laid on the terrain at a random point, its y axis along the terrain's normal.
## Patches are planted per track chunk (24 m of road), only for the chunks around the camera (update(): AROUND
## chunks each way, one new chunk per frame while driving, the far ones freed): nothing is planted for the whole
## track, so loading does not wait for it.
##
## main.gd keeps one instance (`modern_grass`): apply() after ModernMaterial.apply_to, update() every frame.
class_name ModernGrass
extends RefCounted

const DENSITY := 2.2             # patches per m² of grass ground at "Grass density" 1 (x BLADES blades each)
const BLADES := 26               # blades per patch
const PATCH_R := 0.55            # m radius of a patch (the blades' roots)
const REACH := 95.0              # m from the road's centre line up to which grass is planted (all the terrain there is)
const SPARSE := Vector3(12.0, 50.0, 0.25)  # from x to y m off the centre line the planting thins out to this fraction
const ROAD_CLEAR := 0.6          # m beyond the road's verge that stay free
const MIN_UP := 0.55             # the ground's normal must point up at least this much (no grass on walls)
const AROUND := 4                # chunks (24 m each) planted before and behind the camera's
const RANGE := 82.0              # m from the camera at which the blades have shrunk into the ground (the terrain's
                                 # texture takes over from about 60 m)
const THIN := Vector3(10.0, 60.0, 0.12)   # from x to y m ever fewer blades are drawn, down to this fraction (wider ones)
const BLADE_W := 0.035           # m width of a blade at its root (wide for real grass: thin blades flicker)
const BLADE_H := Vector2(0.16, 0.48)   # m blade height from ... to (clump noise)
const WIND := 1.0                # wind speed (0 = still)
const DENSITY_MAX := 2.0         # the panel's "Grass density" 0 ... this

const SHADER := """
// Grass blades. Adapted from GodotGrass (c) 2024 Ethan Truong, MIT licence (modern/LICENSE-GodotGrass.txt),
// https://github.com/2Retr0/GodotGrass assets/shaders/spatial/grass.gdshader: see modern_grass.gd.
shader_type spatial;
render_mode cull_disabled, world_vertex_coords;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;   // clumps and wind
uniform float wind_speed = 1.0;
uniform float range = 82.0;
uniform vec3 thin = vec3(10.0, 60.0, 0.12);
uniform float blade_w = 0.035;
uniform vec2 blade_h = vec2(0.16, 0.48);
varying vec3 ground;        // the ground's colour (linear)
varying vec3 n_ground;      // the terrain's normal (world)
varying float dryness;
varying float away;         // 0 near ... 1 at the range: the blade's own colour gives way to the ground's

mat3 rotate_x(float angle) {
	float s = sin(angle), c = cos(angle);
	return mat3(vec3(1, 0, 0), vec3(0, c, s), vec3(0, -s, c));
}
mat3 rotate_y(float angle) {
	float s = sin(angle), c = cos(angle);
	return mat3(vec3(c, 0, -s), vec3(0, 1, 0), vec3(s, 0, c));
}
float ease_in_quartic(float x) { float a = x * x; return a * a; }

void vertex() {
	// VERTEX = the blade's root (world); UV = across the blade, 1 - height; COLOR (mesh) = the blade's random numbers,
	// taken before the instance's colour is multiplied in (INSTANCE_CUSTOM.rgb = the ground's colour, sRGB)
	vec3 root = VERTEX;
	float height_factor = 1.0 - UV.y;
	float hash0 = fract(sin(dot(root.xz, vec2(12.9898, 78.233))) * 43758.5453);
	float hash1 = fract(sin(dot(root.zx, vec2(39.3468, 11.135))) * 24634.6345);
	float clump0 = texture(noise_tex, root.zx * 0.075).x;
	float clump1 = texture(noise_tex, root.xz * 0.5).x;
	float clump2 = texture(noise_tex, -root.zx * 0.035).x;
	ground = pow(INSTANCE_CUSTOM.rgb, vec3(2.2));
	n_ground = normalize(MODEL_MATRIX[1].xyz);
	dryness = hash1;

	vec3 camera_offset = root - CAMERA_POSITION_WORLD;
	float dist = length(camera_offset);
	// level of detail per blade: with distance ever fewer blades stay (by their own random number), the rest wider
	float keep = mix(1.0, thin.z, smoothstep(thin.x, thin.y, dist));
	float fade = 1.0 - smoothstep(range * 0.72, range, dist);
	away = 1.0 - fade;
	if (hash0 > keep || fade <= 0.0) { VERTEX = root; NORMAL = n_ground; } else {
		float h = mix(blade_h.x, blade_h.y, mix(hash0 / max(keep, 1e-3), clump0, 0.75)) * fade;
		float w = blade_w * mix(0.6, 1.0, hash1) * min(pow(1.0 / keep, 0.6), 4.0) * (1.0 + min(ease_in_quartic(0.02 * dist), 3.0));
		// the blade in its own frame: x across (tapering to the tip), y up
		vec3 blade = vec3((UV.x - 0.5) * w * (1.0 - height_factor * height_factor * 0.92), height_factor * h, 0.0);
		vec3 blade_model = blade;
		// wind: direction and strength from two scrolling noise fields (waves over the field)
		float turn_angle_base = (mix(-0.15, 0.15, hash0) + clump2 * 0.5) * TAU;
		float ws = max(wind_speed, 1e-3);
		float wind_direction = texture(noise_tex, root.zx * 0.005 / ws + TIME * 0.005 * ws).x * TAU;
		float wind_strength = mix(0.25, 1.0, texture(noise_tex, root.xz * 0.025 / ws + TIME * 0.05).x);
		wind_strength *= wind_strength;
		wind_strength *= mix(0.6, 0.7, hash1) * wind_speed;
		mat3 grass_rotate = rotate_y(mix(turn_angle_base, wind_direction, min(wind_strength, 1.0)));
		float bend_angle_base = mix(0.12, 0.25, hash1 + h * 0.1) * PI * height_factor;
		// the same strength a moment later the higher up: the blade shakes
		float turbulence = mix(0.25, 1.0, texture(noise_tex, root.xz * 0.025 / ws + (TIME + height_factor * height_factor * 0.25) * 0.05).x);
		turbulence *= turbulence;
		turbulence *= mix(0.16, 0.25 * hash0, clump1) * PI * min(wind_speed, 1.0);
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
	// the ground's colour carries the blade: fresh ones a little greener, dry ones towards straw, the root in the
	// shade of its neighbours, the tip catching light; far away nothing but the ground's colour
	vec3 fresh = ground * vec3(0.82, 1.08, 0.72);
	vec3 dry = ground * vec3(1.22, 1.1, 0.7);
	vec3 col = mix(fresh, dry, smoothstep(0.55, 1.0, dryness) * 0.8);
	col *= mix(0.5, 1.18, height_factor * height_factor * 0.6 + height_factor * 0.4);
	ALBEDO = mix(col, ground, away);
	ROUGHNESS = mix(1.0, 0.55, height_factor);
	SPECULAR = 0.25 * height_factor * (1.0 - away);
	BACKLIGHT = vec3(0.16, 0.2, 0.06) * height_factor * (1.0 - away);
	NORMAL = normalize((VIEW_MATRIX * vec4(n_ground, 0.0)).xyz);
}
"""

var density_k := 1.0             # the panel's "Grass density" (--grass=<k>, 0 ... DENSITY_MAX; 0 = no grass)
var patches := 0                 # patches planted right now
var blades := 0                  # ... x BLADES
var samples := PackedVector3Array()   # the planted patches' places (verify scripts)
var _road: TrackRoad
var _parent: Node3D
var _by_chunk := {}              # chunk -> [[MeshInstance3D, mask, Image or null, uv scale]] of the grass ground
var _planted := {}               # chunk -> MultiMeshInstance3D (null: nothing grows there)
var _last := -1
var _mesh: ArrayMesh
var _mat: ShaderMaterial
var _modern: ModernMaterial
var _label: Label

func _init() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--grass="): density_k = clampf(float(a.substr(8)), 0.0, DENSITY_MAX)

## Notes where grass may grow on `track` and plants the chunks around node `seg`; nothing while the look is off or
## the table names no grass.
func apply(modern: ModernMaterial, model: Node3D, track: String, road: TrackRoad, parent: Node3D, seg := 0) -> void:
	_by_chunk.clear(); _planted.clear(); _last = -1; patches = 0; blades = 0; samples = PackedVector3Array()
	_road = road; _parent = parent; _modern = modern
	var table: Dictionary = ModernMaterial.load_table(track).get("materials", {}) if modern.enabled else {}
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
		(_by_chunk[c] as Array).append([mi, mask, images[m], us if us is Vector3 else Vector3.ONE])
	update(seg, true)

## Keeps the chunks around the camera's node `seg` planted: all at once (`all`: after a load, a knob), else one new
## chunk per call, nearest first; chunks further than AROUND + 2 are freed.
func update(seg: int, all := false) -> void:
	if _by_chunk.is_empty() or _road == null or density_k <= 0.0: return
	var c := seg >> 2
	if c == _last and not all and _planted.size() >= 2 * AROUND + 1: return
	_last = c
	for k: int in _planted.keys():
		if absi(k - c) > AROUND + 2:
			if _planted[k] != null: (_planted[k] as Node).queue_free()
			_planted.erase(k)
	var changed := false
	for d in AROUND + 1:
		for sg: int in ([0] if d == 0 else [1, -1]):
			var k := c + d * sg
			if _planted.has(k) or not _by_chunk.has(k): continue
			_planted[k] = _plant(k)
			changed = true
			if not all: break
		if changed and not all: break
	if changed or all: _count()

func _count() -> void:
	patches = 0; samples = PackedVector3Array()
	for k: int in _planted:
		var mi := _planted[k] as MultiMeshInstance3D
		if mi == null: continue
		patches += mi.multimesh.instance_count
		samples.append_array(mi.get_meta("places"))
	blades = patches * BLADES
	if _label != null: _label.text = "Grass density × %.2f (%d blades)" % [density_k, blades]

## One patch: BLADES blades, each 5 corners (root left / right, middle left / right, tip). VERTEX = the blade's root in
## the patch, UV = across and 1 - height: the shader makes the blade.
func _build_mesh() -> void:
	var rng := RandomNumberGenerator.new(); rng.seed = 7
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for b in BLADES:
		var r := sqrt(rng.randf()) * PATCH_R; var a := rng.randf() * TAU
		var root := Vector3(cos(a) * r, 0.0, sin(a) * r)
		var uvs := [Vector2(0, 1), Vector2(1, 1), Vector2(1, 0.5), Vector2(0, 1), Vector2(1, 0.5), Vector2(0, 0.5),
			Vector2(0, 0.5), Vector2(1, 0.5), Vector2(0.5, 0)]
		for uv: Vector2 in uvs:
			st.set_normal(Vector3.UP); st.set_uv(uv); st.add_vertex(root)
	_mesh = st.commit()
	_mesh.custom_aabb = AABB(Vector3(-PATCH_R - 0.6, -0.3, -PATCH_R - 0.6), Vector3(2.0 * PATCH_R + 1.2, 1.4, 2.0 * PATCH_R + 1.2))
	var sh := Shader.new(); sh.code = SHADER
	_mat = ShaderMaterial.new(); _mat.shader = sh
	_mat.set_shader_parameter("noise_tex", _modern.noise())
	_mat.set_shader_parameter("wind_speed", WIND); _mat.set_shader_parameter("range", RANGE)
	_mat.set_shader_parameter("thin", THIN); _mat.set_shader_parameter("blade_w", BLADE_W)
	_mat.set_shader_parameter("blade_h", BLADE_H)
	_mesh.surface_set_material(0, _mat)

## Plants chunk `c`: random points on its grass triangles (area x DENSITY x "Grass density"), kept where the ground
## is grass there; null if none.
func _plant(c: int) -> MultiMeshInstance3D:
	if _mesh == null: _build_mesh()
	var rng := RandomNumberGenerator.new(); rng.seed = 1996 + c * 7919
	var road := _road
	var centre := road.pos[road.node(c * 4 + 2)]
	var buf := PackedFloat32Array(); var places := PackedVector3Array()
	var density := DENSITY * density_k
	for it: Array in _by_chunk[c]:
		var mi: MeshInstance3D = it[0]; var mask: Array = it[1]; var img: Image = it[2]; var us: Vector3 = it[3]
		var arr := mi.mesh.surface_get_arrays(0)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]; var uv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
		var vn: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array(range(v.size()))
		var g := mi.global_transform
		for t in range(0, idx.size() - 2, 3):
			var a := g * v[idx[t]]; var b := g * v[idx[t + 1]]; var e := g * v[idx[t + 2]]
			var face := (b - a).cross(e - a)
			var area := face.length() * 0.5
			if area < 0.01: continue
			face /= area * 2.0
			if face.y < 0.0: face = -face
			if face.y < MIN_UP: continue
			# the normal the terrain is lit with: the mesh's own vertex normals (flat, or smoothed by ModernSmooth)
			var n0 := g.basis * vn[idx[t]]; var n1 := g.basis * vn[idx[t + 1]]; var n2 := g.basis * vn[idx[t + 2]]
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
				# the patch lies on the ground: y along the terrain's normal, turned at random about it
				var yaw := rng.randf() * TAU
				var x := Vector3(cos(yaw), 0, sin(yaw))
				x = (x - nrm * x.dot(nrm)).normalized()
				var z := x.cross(nrm)
				var o := p - centre
				buf.append_array(PackedFloat32Array([x.x, nrm.x, z.x, o.x, x.y, nrm.y, z.y, o.y, x.z, nrm.z, z.z, o.z,
					col.r, col.g, col.b, rng.randf()]))
				places.append(p)
	if places.is_empty(): return null
	var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D; mm.use_custom_data = true
	mm.mesh = _mesh; mm.instance_count = places.size(); mm.buffer = buf
	var mi := MultiMeshInstance3D.new(); mi.name = "modern_grass"; mi.multimesh = mm; mi.add_to_group("modern_grass")
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.set_meta("places", places)
	_parent.add_child(mi)
	mi.global_position = centre
	return mi

## Game panel, below the modern look's rows: "Grass density" 0 ... DENSITY_MAX (default 1, --grass=<k>): x the
## patches per m²; 0 = no grass. Replants the chunks around the camera.
func add_control(box: VBoxContainer, seg: Callable) -> void:
	_label = Label.new(); _label.add_theme_font_size_override("font_size", 13)
	_label.add_theme_color_override("font_color", Color(1, 0.85, 0.3))
	var sl := HSlider.new(); sl.min_value = 0.0; sl.max_value = DENSITY_MAX; sl.step = 0.1; sl.value = density_k
	sl.focus_mode = Control.FOCUS_NONE; sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sl.tooltip_text = "Modern look: how densely the grass blades stand on the verges (1 = default, 0 = none).\nLower it on a weaker graphics card."
	_label.tooltip_text = sl.tooltip_text; _label.mouse_filter = Control.MOUSE_FILTER_PASS
	_label.text = "Grass density × %.2f" % density_k
	sl.value_changed.connect(func(v: float) -> void:
		density_k = v
		for k: int in _planted.keys():
			if _planted[k] != null: (_planted[k] as Node).queue_free()
		_planted.clear(); _last = -1; patches = 0; blades = 0
		_label.text = "Grass density × %.2f" % v
		update(int(seg.call()), true))
	var row := HBoxContainer.new(); box.add_child(row); row.add_child(_label); row.add_child(sl)
