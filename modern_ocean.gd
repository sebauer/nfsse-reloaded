## Modern look, the sea (Reloaded only, EXPERIMENTAL, follows ModernMaterial.enabled: --modern; docs/GRAPHICS.md
## "Modern look"): the game paints the sea into one terrain strip of a track (CL1: the outermost strip on the right,
## texture 8/C000: sand, shore rocks, then blue water with painted waves) and the world ends there. With the table
## entry "ocean" of modern/<T>.json
##   - that strip gets WATER_SHADER (variant SHORE): its sand and rocks stay the game's picture, the water part of
##     it becomes real water (moving wave normals, the sky mirrored by Fresnel, a foam fringe at the rocks);
##   - one big level plane with the same shader lies at the strip's height and reaches 3.2 km beyond the track on
##     every side, further than the camera sees (far plane 3000 m). Towards the horizon the water fades into the
##     sky's own colour at the horizon there, so the two meet without a line.
## The plane must not show inland (through the open edges of the world, under the track): a mask bitmap of the
## track's surroundings (20 m per texel) says where the sea is, and the plane is cut away everywhere else. The mask
## is flood-filled from a point on the sea side of the strip, stopped by the strip's centre line and by its straight
## continuation beyond both ends of the track. So the plane ends inside the strip (in its water part), where the
## strip itself draws the same water at the same height: no edge and nothing to fight over, both give the same
## colour for a point (the shader works in world space).
##
## With the distant landscape (modern_horizon.gd) the camera sees 20 km and more: extend() then adds a second plane
## around the first, out to the landscape's reach, cut by a coarse mask of the same coast (FAR_TEXEL m per texel).
## That mask and the coast line (the strip's centre line and its straight continuations) are also what the
## landscape goes by: land only where the mask has none.
##
## main.gd keeps one instance (`modern_ocean`): apply() after ModernMaterial.apply_to, set_sky() after apply_sky.
class_name ModernOcean
extends RefCounted

const REACH := 3200.0           # m the plane and its mask reach beyond the track's sea strip (camera far plane: 3000)
const MASK_TEXEL := 20.0        # m per mask texel (the strip is some 56 m wide: the cut stays inside it)
const FAR_TEXEL := 128.0        # m per texel of the far plane's mask (extend(); its coast lies under the landscape's beach)
const FADE := Vector2(1100.0, 2700.0)   # m: over this distance the water turns into the horizon's sky colour
const DEEP := Color(0.03, 0.15, 0.24)   # water colour looking down (sRGB)
const SHALLOW := Color(0.10, 0.40, 0.42)   # ... near the shore
const WAVE := 0.5               # wave steepness near the camera (0 = a mirror)
const ROUGH := 0.07             # roughness of the water surface (the sun's glitter, how sharp the sky's picture is)
const FOAM := 0.7               # strength of the foam fringe along the shore rocks

## Placeholders: 1 = #defines (MASK: the plane, cut by the mask; SHORE: the track's strip, shore from the game's
## texture by its v). The mirror picture of the sky and the sun's glitter are Godot's own (SPECULAR, low ROUGHNESS:
## Fresnel by the engine); the far fade writes the horizon's sky colour as emission instead.
const WATER_SHADER := """
shader_type spatial;
render_mode cull_disabled;
%s
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D mask_tex : filter_linear, repeat_disable;
uniform vec4 mask_rect = vec4(0.0, 0.0, 1.0, 1.0);     // world x, z of the mask's corner; 1 / its size
uniform sampler2D pano : filter_linear, repeat_enable;
uniform float yaw = 0.0;
uniform float exposure = 1.0;
uniform float knee = 0.7;
uniform bool has_sky = false;
uniform vec3 horizon_col : source_color = vec3(0.6, 0.65, 0.72);
uniform vec3 deep : source_color;
uniform vec3 shallow : source_color;
uniform float wave = 0.5;
uniform float rough = 0.07;
uniform float foam = 0.7;
uniform vec2 fade = vec2(1100.0, 2700.0);
uniform vec2 shore = vec2(0.47, 0.6);                   // v of the game texture: water before, shore picture after
varying vec3 world_p;
void vertex() { world_p = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
float waves(vec2 p, float t) {
	return texture(noise_tex, p / 41.0 + t * vec2(0.011, 0.006)).r
		+ 0.5 * texture(noise_tex, p / 13.0 + t * vec2(-0.021, 0.015)).r
		+ 0.25 * texture(noise_tex, p / 4.3 + t * vec2(0.03, -0.041)).r;
}
void fragment() {
#ifdef MASK
	if (texture(mask_tex, (world_p.xz - mask_rect.xy) * mask_rect.zw).r < 0.5) discard;
#endif
	vec3 to_cam = CAMERA_POSITION_WORLD - world_p;
	float dist = length(to_cam);
	vec2 p = world_p.xz;
	float e = 0.35;
	float k = wave * 4.0 / (1.0 + dist / 250.0);          // far water is flatter (and does not flicker)
	vec3 n = normalize(vec3(-(waves(p + vec2(e, 0.0), TIME) - waves(p - vec2(e, 0.0), TIME)) * k, 1.0,
		-(waves(p + vec2(0.0, e), TIME) - waves(p - vec2(0.0, e), TIME)) * k));
	vec3 col = deep;
	float spec = 0.5;
	float r = mix(rough, rough * 3.0, smoothstep(200.0, 1500.0, dist));
	float dry = 0.0;                                      // the strip's shore picture (sand, rocks, a cliff's face)
#ifdef SHORE
	{
		vec4 g = texture(albedo_tex, UV);
		float edge = UV.y + (texture(noise_tex, p / 9.0).r - 0.5) * 0.08 + 0.012 * sin(TIME * 0.7 + p.x * 0.05 + p.y * 0.07);
		float land = smoothstep(shore.x, shore.y, edge);
		col = mix(deep, shallow, smoothstep(shore.x - 0.4, shore.x, edge));
		float fringe = smoothstep(shore.x - 0.09, shore.x + 0.02, edge) * (1.0 - smoothstep(shore.x + 0.02, shore.y, edge));
		fringe *= 0.55 + 0.45 * texture(noise_tex, p / 2.1 + TIME * vec2(0.02, 0.013)).r;
		col = mix(col, vec3(0.85, 0.88, 0.88), clamp(fringe * foam, 0.0, 1.0));
		col = mix(col, g.rgb, land);
		spec *= (1.0 - land) * (1.0 - fringe * foam); r = mix(r, 1.0, max(land, fringe * foam));
		n = normalize(mix(n, vec3(0.0, 1.0, 0.0), land));
		dry = land;
	}
#endif
	// towards the horizon: the sky's colour there (the sky shader's own mapping, just above the horizon); only the
	// water: the strip's land stays land (a cliff's face seen from across the bay, with the distant landscape)
	float far = smoothstep(fade.x, fade.y, dist) * (1.0 - dry);
	vec3 hz = horizon_col;
	if (has_sky) {
		vec3 d = normalize(vec3(-to_cam.x, 0.012 * length(to_cam.xz), -to_cam.z));
		vec3 c = textureLod(pano, vec2(atan(d.x, -d.z) / TAU + 0.5 + yaw, acos(clamp(d.y, -1.0, 1.0)) / PI), 0.0).rgb * exposure;
		float m = max(c.r, max(c.g, c.b));
		if (m > knee) c *= (knee + (1.0 - knee) * (1.0 - exp(-(m - knee) / (1.0 - knee)))) / m;
		hz = c;
	}
	ALBEDO = col * (1.0 - far);
	SPECULAR = spec * (1.0 - far); ROUGHNESS = r; METALLIC = 0.0;
	EMISSION = hz * far;
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
}
"""

static var _masks := {}          # track (far plane: "<track>/far/<reach>") -> _build_mask's result
var active := false
var strips: Array[MeshInstance3D] = []   # the current track's sea strips
var level := 0.0                # the sea's height (m)
var coast := PackedVector2Array()   # the coast line (world x, z): the strips' centre line, node by node
var far_plane: MeshInstance3D   # extend()
var rect := Rect2()             # world x, z the plane (and its fine mask) covers
var mats: Array[ShaderMaterial] = []   # the plane's and the strip's water materials of the current track
var plane: MeshInstance3D

## Puts the water on the strip named by modern/<track>.json "ocean" ({"material": glb material name, "shore": [v0,
## v1]}) and adds the plane under `parent`. Nothing while the look is off or the track has no entry.
func apply(modern: ModernMaterial, model: Node3D, track: String, parent: Node3D) -> void:
	mats.clear(); plane = null; active = false; far_plane = null; strips = []; coast = PackedVector2Array()
	var e: Dictionary = ModernMaterial.load_table(track).get("ocean", {}) if modern.enabled else {}
	if e.is_empty(): return
	var want := str(e.get("material", ""))
	var stack: Array[Node] = [model]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		stack.append_array(n.get_children())
		var mi := n as MeshInstance3D
		if mi == null or mi.mesh == null or not str(mi.name).begins_with("terrain_chunk_"): continue
		var m := mi.mesh.surface_get_material(0)
		if m != null and m.resource_name == want: strips.append(mi)
	if strips.is_empty(): return
	var sh: Array = e.get("shore", [0.47, 0.6])
	var strip_mat: ShaderMaterial = null
	for mi in strips:
		var tm := mi.mesh.surface_get_material(0) as ShaderMaterial
		if tm == null: continue
		if not tm.has_meta("modern_water"):
			var wm := _material(modern, "#define SHORE\n")
			wm.resource_name = tm.resource_name
			wm.set_shader_parameter("albedo_tex", tm.get_shader_parameter("albedo_tex"))
			wm.set_shader_parameter("shore", Vector2(sh[0], sh[1]))
			tm.set_meta("modern_water", wm)
		strip_mat = tm.get_meta("modern_water")
		mi.mesh.surface_set_material(0, strip_mat)
	if strip_mat != null and not strip_mat in mats: mats.append(strip_mat)
	if not _masks.has(track): _masks[track] = _build_mask(strips, model)
	var mk: Array = _masks[track]
	if mk.is_empty(): return
	rect = mk[1]; level = mk[2]; coast = mk[6]
	var pm := _material(modern, "#define MASK\n")
	pm.set_shader_parameter("mask_tex", mk[0])
	pm.set_shader_parameter("mask_rect", Vector4(rect.position.x, rect.position.y, 1.0 / rect.size.x, 1.0 / rect.size.y))
	mats.append(pm)
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var c := [rect.position, Vector2(rect.end.x, rect.position.y), rect.end, rect.position, rect.end, Vector2(rect.position.x, rect.end.y)]
	for q: Vector2 in c:
		st.set_normal(Vector3.UP); st.add_vertex(Vector3(q.x, level, q.y))
	plane = MeshInstance3D.new(); plane.name = "modern_ocean"; plane.add_to_group("modern_ocean"); plane.mesh = st.commit(); plane.material_override = pm
	plane.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	plane.extra_cull_margin = 100.0
	parent.add_child(plane)
	active = true

func _material(modern: ModernMaterial, defs: String) -> ShaderMaterial:
	var s := Shader.new(); s.code = WATER_SHADER % defs
	var m := ShaderMaterial.new(); m.shader = s
	m.set_shader_parameter("noise_tex", modern.noise())
	m.set_shader_parameter("deep", DEEP); m.set_shader_parameter("shallow", SHALLOW)
	m.set_shader_parameter("wave", WAVE); m.set_shader_parameter("rough", ROUGH); m.set_shader_parameter("foam", FOAM)
	m.set_shader_parameter("fade", FADE)
	return m

## The far sea for the distant landscape: a second plane from the first one's edge out to `reach` m beyond the
## track's sea strip, cut by a mask of FAR_TEXEL m per texel. Returns that mask for the landscape:
## {"grid": bytes (255 = sea), "w", "h", "rect": Rect2 (world x, z)}, {} without a sea.
func extend(modern: ModernMaterial, track: String, parent: Node3D, reach: float) -> Dictionary:
	if not active or plane == null or strips.is_empty(): return {}
	var key := "%s/far/%d" % [track, int(reach)]
	if not _masks.has(key): _masks[key] = _build_mask(strips, null, reach, FAR_TEXEL)
	var mk: Array = _masks[key]
	if mk.is_empty(): return {}
	var far: Rect2 = mk[1]; var near := rect
	var pm := _material(modern, "#define MASK\n")
	pm.set_shader_parameter("mask_tex", mk[0])
	pm.set_shader_parameter("mask_rect", Vector4(far.position.x, far.position.y, 1.0 / far.size.x, 1.0 / far.size.y))
	mats.append(pm)
	# a frame of four quads around the near plane
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var a := far.position; var b := far.end; var c := near.position; var d := near.end
	for q: Rect2 in [Rect2(a.x, a.y, b.x - a.x, c.y - a.y), Rect2(a.x, d.y, b.x - a.x, b.y - d.y),
			Rect2(a.x, c.y, c.x - a.x, d.y - c.y), Rect2(d.x, c.y, b.x - d.x, d.y - c.y)]:
		for k: Vector2 in [q.position, Vector2(q.end.x, q.position.y), q.end, q.position, q.end, Vector2(q.position.x, q.end.y)]:
			st.set_normal(Vector3.UP); st.add_vertex(Vector3(k.x, level, k.y))
	far_plane = MeshInstance3D.new(); far_plane.name = "modern_ocean"; far_plane.add_to_group("modern_ocean"); far_plane.mesh = st.commit(); far_plane.material_override = pm
	far_plane.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(far_plane)
	return {"grid": mk[3], "w": mk[4], "h": mk[5], "rect": far}

## The sky's picture and turn for the far fade (after ModernMaterial.apply_sky and whenever the sun moves); without
## the HDRI sky the scene's haze colour.
func set_sky(modern: ModernMaterial, sl: SceneLight) -> void:
	if mats.is_empty(): return
	var sm := modern.sky.sky_material as ShaderMaterial if modern.sky != null and sl.env != null and sl.env.sky == modern.sky else null
	for m in mats:
		m.set_shader_parameter("has_sky", sm != null)
		m.set_shader_parameter("horizon_col", sl.haze_auto_color)
		if sm == null: continue
		for p in ["pano", "yaw", "exposure", "knee"]: m.set_shader_parameter(p, sm.get_shader_parameter(p))

## The sea mask of a track from its sea strips (see the header), reaching `reach` m beyond them at `texel` m per
## texel: [texture, world rect, sea level, the grid's bytes (255 = sea), its width, height, the coast line], [] on
## failure.
static func _build_mask(strips: Array[MeshInstance3D], _model: Node3D, reach := REACH, texel := MASK_TEXEL) -> Array:
	# the strip's centre line in track order: per mesh the outer (v 0) and inner (v 1) edge, paired along u (the
	# glb's rows run against the track within a chunk, u 0 = the next chunk's first node: track_glb.py)
	var rows := []
	var seen := {}
	for mi in strips:
		var arr := mi.mesh.surface_get_arrays(0)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]; var uv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
		var g := mi.global_transform
		var outer := {}; var inner := {}
		for i in v.size():
			var key := snappedf(uv[i].x, 0.01)
			if uv[i].y < 0.5: outer[key] = g * v[i]
			else: inner[key] = g * v[i]
		var chunk := int(str(mi.name).get_slice("_", 2))
		var us := outer.keys(); us.sort()
		var last: float = us[us.size() - 1] if not us.is_empty() else 0.0
		for u: float in us:
			var node := chunk * 4 + roundi((last - u) * 2.0)
			if inner.has(u) and not seen.has(node):
				seen[node] = true; rows.append([node, outer[u], inner[u]])
	if rows.size() < 4: return []
	rows.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var line := PackedVector2Array(); var level := -INF
	var lo := Vector2(INF, INF); var hi := Vector2(-INF, -INF)
	for r: Array in rows:
		var o: Vector3 = r[1]; var n: Vector3 = r[2]
		var mid := (o + n) * 0.5
		line.append(Vector2(mid.x, mid.z)); level = maxf(level, o.y)
		lo = lo.min(Vector2(o.x, o.z)); hi = hi.max(Vector2(o.x, o.z))
	var rect := Rect2(lo - Vector2.ONE * reach, hi - lo + Vector2.ONE * reach * 2.0)
	var w := int(ceil(rect.size.x / texel)); var h := int(ceil(rect.size.y / texel))
	rect.size = Vector2(w, h) * texel
	var grid := PackedByteArray(); grid.resize(w * h)        # 0 = unknown / land, 1 = barrier, 2 = sea
	var mark := func(a: Vector2, b: Vector2) -> void:
		var steps := int(a.distance_to(b) / (texel * 0.4)) + 1
		for k in steps + 1:
			var q := (a.lerp(b, float(k) / steps) - rect.position) / texel
			var x := int(q.x); var y := int(q.y)
			if x >= 0 and y >= 0 and x < w and y < h: grid[y * w + x] = 1
	for i in line.size() - 1: mark.call(line[i], line[i + 1])
	# beyond both ends of the track the coast goes straight on, out of the mask
	var far := rect.size.length()
	mark.call(line[0], line[0] + (line[0] - line[mini(8, line.size() - 1)]).normalized() * far)
	var last := line.size() - 1
	mark.call(line[last], line[last] + (line[last] - line[maxi(last - 8, 0)]).normalized() * far)
	# the seed: off the middle of the strip, on its outer side
	var mr: Array = rows[rows.size() / 2]
	var out := Vector2((mr[1] as Vector3).x - (mr[2] as Vector3).x, (mr[1] as Vector3).z - (mr[2] as Vector3).z).normalized()
	var seed := ((Vector2((mr[1] as Vector3).x, (mr[1] as Vector3).z) + out * maxf(150.0, texel * 3.0)) - rect.position) / texel
	var stack := PackedInt32Array([int(seed.y) * w + int(seed.x)])
	while not stack.is_empty():
		var i := stack[stack.size() - 1]; stack.remove_at(stack.size() - 1)
		if grid[i] != 0: continue
		grid[i] = 2
		var x := i % w
		if x > 0 and grid[i - 1] == 0: stack.append(i - 1)
		if x < w - 1 and grid[i + 1] == 0: stack.append(i + 1)
		if i >= w and grid[i - w] == 0: stack.append(i - w)
		if i < w * (h - 1) and grid[i + w] == 0: stack.append(i + w)
	for i in grid.size(): grid[i] = 255 if grid[i] == 2 else 0
	var img := Image.create_from_data(w, h, false, Image.FORMAT_R8, grid)
	return [ImageTexture.create_from_image(img), rect, level, grid, w, h, line]
