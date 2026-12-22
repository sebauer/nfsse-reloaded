class_name Lighthouse
extends Node3D
## Rotating lighthouse beam (Reloaded only; the game's lighthouse is a static model without a beam). Built by main.gd
## for a track whose LIGHT_SCENE entry has "lighthouse" (SceneLight.light_scene, a variant inherits it), else no node.
## Two beams back to back turn about the tower's vertical axis: a visible additive cone each (BEAM_SHADER), a weak
## SpotLight3D each that sweeps the ground, and a flash at the lantern while a beam faces the viewing camera
## (FLASH_SHADER, per view: the mirror sees its own flash). The lantern's place comes from the prop model: the point
## the texture's lantern windows (LIGHT_SCENE "window", the UV box of data/lights/emissive_<T>.json) are painted on.
## docs/LIGHTING.md 1.10 "Lighthouse beam".

## LIGHT_SCENE "lighthouse" keys and defaults: period s per turn, color (linear), length m, radius m at the far end,
## energy (beam brightness), spot_energy (the SpotLight3Ds, 0 = none), flash (lantern flash brightness),
## flash_deg (half width of the flash), fog_fade (× the haze density: the beam's and flash's fade with distance),
## material (the prop's glb material), window (lantern windows, UV box u0 v0 u1 v1), spot_range m, spot_angle deg,
## spot_tilt deg (down from the horizontal), flash_size m.
const DEFAULTS := {
	"period": 8.0, "color": Color(1.0, 0.95, 0.8), "length": 600.0, "radius": 30.0, "energy": 0.3,
	"spot_energy": 2.0, "flash": 3.0, "flash_deg": 15.0, "fog_fade": 0.35,
	"material": "props/0/0/assets/fron", "window": [0.27, 0.09, 0.68, 0.19],
	"spot_range": 150.0, "spot_angle": 12.0, "spot_tilt": 22.0, "flash_size": 14.0,
}
const BEAM_SEGMENTS := 24    # around the cone
const BEAM_RINGS := 12       # along it (the falloff is per vertex-interpolated UV, rings keep it smooth)
const BEAM_R0 := 1.8         # radius at the lantern, m

const BEAM_SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
uniform vec3 color : source_color;
uniform float energy = 0.3;
uniform float fog_k = 0.0;          // haze density × fog_fade: exp(-fog_k × distance to the camera)
uniform vec3 axis_o;                // the lantern (world)
uniform vec3 axis_d = vec3(1.0, 0.0, 0.0);   // the beams' axis (world, unit)
uniform float beam_len = 600.0;
uniform float r0 = 1.8;
uniform float r1 = 30.0;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
void fragment() {
	// radial profile from the view ray's closest approach to the axis, as a fraction of the cone's radius there: the
	// same on the front and the back face of a ray (each adds half), soft to the edge from any side or end-on
	vec3 ro = INV_VIEW_MATRIX[3].xyz;
	vec3 rd = normalize((INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz - ro);
	vec3 w0 = ro - axis_o;
	float b = dot(rd, axis_d); float dd = dot(rd, w0); float e = dot(axis_d, w0);
	float den = max(1.0 - b * b, 1e-5);
	float tr = max((b * e - dd) / den, 0.0);
	float sa = e + b * tr;              // axial place of the ray's closest point (clamped to in front of the camera)
	float along = clamp(abs(sa) / beam_len, 0.0, 1.0);
	float dist_ax = length(ro + rd * tr - (axis_o + axis_d * sa));
	float q = dist_ax / mix(r0, r1, along);
	float radial = max(1.0 - q * q, 0.0);                               // ∝ the chord through the cone, 0 at its rim
	float lon = (1.0 - along) * (1.0 - along) * smoothstep(0.0, 0.03, along);
	float dist = length(VERTEX);
	float d = texture(depth_tex, SCREEN_UV).r;
	vec4 v = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, d, 1.0);
	float scene = d <= 1e-7 ? 1e6 : -v.z / v.w;                         // reversed z: 0 = the sky
	float soft = clamp((scene + VERTEX.z) / 8.0, 0.0, 1.0);             // fades into the ground and hills
	float near = smoothstep(3.0, 25.0, dist);                           // camera inside the beam: no blown-out wall
	ALBEDO = color * energy * 0.5 * radial * lon * exp(-fog_k * dist) * soft * near;
}
"""

const FLASH_SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled, skip_vertex_transform;
uniform vec3 color : source_color;
uniform vec3 lantern;
uniform vec2 beam_dir = vec2(0.0, 1.0);   // xz of beam 0; beam 1 is the opposite
uniform float flash = 3.0;
uniform float cos_w = 0.966;
uniform float size = 14.0;
uniform float fog_k = 0.0;
varying float w;
void vertex() {
	vec3 c = (VIEW_MATRIX * vec4(lantern, 1.0)).xyz;
	c += normalize(-c) * 4.0;                                           // in front of the lantern's panes
	VERTEX = c + vec3(VERTEX.xy * size, 0.0);
	vec2 tc = (INV_VIEW_MATRIX[3].xyz - lantern).xz;
	float a = dot(normalize(tc + vec2(1e-5)), beam_dir);
	w = smoothstep(cos_w, 1.0, abs(a)) * exp(-fog_k * length(c));
}
void fragment() {
	float r = length(UV - 0.5) * 2.0;
	ALBEDO = color * flash * w * exp(-r * r * 9.0);
}
"""

var params := {}
var lantern := Vector3.ZERO
var angle := 0.0            # beam 0 heading, radians: 0 = +z, growing towards -x (the horizon's heading)
var fixed_angle := NAN      # --beamangle (degrees): the beam stays there
var time := 0.0
var enabled := true
var beam: MeshInstance3D
var flash_quad: MeshInstance3D
var spots: Array[SpotLight3D] = []
var beam_mat: ShaderMaterial
var flash_mat: ShaderMaterial

## The LIGHT_SCENE entry merged with DEFAULTS, or {} without one.
static func settings(ls: Dictionary) -> Dictionary:
	if not ls.has("lighthouse"): return {}
	var p := DEFAULTS.duplicate()
	p.merge(ls.lighthouse, true)
	return p

## Beam 0's heading at time t: 360 degrees per period, phase 0 at t = 0.
static func beam_angle(t: float, period: float) -> float:
	return fposmod(TAU * t / maxf(period, 0.1), TAU)

## Unit xz direction of heading a.
static func heading_dir(a: float) -> Vector3:
	return Vector3(-sin(a), 0.0, cos(a))

## The world point of the prop painted with the centre of the UV box `window`: barycentric in the UV triangles that
## contain it (averaged over the faces that do), with the tower axis' x / z from all vertices of those faces' level.
## Searches `root` for the MeshInstance3D with material `mat_name`. Returns [ok, position, mesh].
static func find_lantern(root: Node, mat_name: String, window: Array) -> Array:
	var target := Vector2((float(window[0]) + float(window[2])) * 0.5, (float(window[1]) + float(window[3])) * 0.5)
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children(): stack.append(c)
		var mi := n as MeshInstance3D
		if mi == null or mi.mesh == null: continue
		for s in mi.mesh.get_surface_count():
			var m := mi.mesh.surface_get_material(s)
			if m == null or m.resource_name != mat_name: continue
			var a := mi.mesh.surface_get_arrays(s)
			var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]; var uv: PackedVector2Array = a[Mesh.ARRAY_TEX_UV]
			var idx: PackedInt32Array = a[Mesh.ARRAY_INDEX]
			if idx.is_empty():
				idx.resize(v.size())
				for i in v.size(): idx[i] = i
			var xf := world_xf(mi)
			var hit := Vector3.ZERO; var hits := 0
			var ring := Vector3.ZERO; var ring_n := 0
			for t in range(0, idx.size() - 2, 3):
				var i0 := idx[t]; var i1 := idx[t + 1]; var i2 := idx[t + 2]
				var vmin := minf(uv[i0].y, minf(uv[i1].y, uv[i2].y)); var vmax := maxf(uv[i0].y, maxf(uv[i1].y, uv[i2].y))
				if target.y < vmin or target.y > vmax: continue
				for i in [i0, i1, i2]: ring += xf * v[i]; ring_n += 1
				var b := Geometry2D.point_is_inside_triangle(target, uv[i0], uv[i1], uv[i2])
				if not b: continue
				var bc := _bary(target, uv[i0], uv[i1], uv[i2])
				hit += xf * (v[i0] * bc.x + v[i1] * bc.y + v[i2] * bc.z); hits += 1
			if hits == 0 or ring_n == 0: continue
			hit /= hits; ring /= ring_n
			return [true, Vector3(ring.x, hit.y, ring.z), mi]
	return [false, Vector3.ZERO, null]

## The node's transform up its Node3D parents (= global_transform inside the tree; also works outside it).
static func world_xf(n: Node3D) -> Transform3D:
	var xf := n.transform
	var p := n.get_parent() as Node3D
	while p != null:
		xf = p.transform * xf; p = p.get_parent() as Node3D
	return xf

static func _bary(p: Vector2, a: Vector2, b: Vector2, c: Vector2) -> Vector3:
	var v0 := b - a; var v1 := c - a; var v2 := p - a
	var d := v0.x * v1.y - v1.x * v0.y
	if absf(d) < 1e-12: return Vector3(1, 0, 0)
	var y := (v2.x * v1.y - v1.x * v2.y) / d
	var z := (v0.x * v2.y - v2.x * v0.y) / d
	return Vector3(1.0 - y - z, y, z)

## Builds the beams, spots and flash at `pos` (the lantern) with settings `p` (Lighthouse.settings).
func setup(p: Dictionary, pos: Vector3) -> void:
	params = p; lantern = pos; name = "lighthouse"
	var col: Color = p.color
	beam_mat = ShaderMaterial.new(); beam_mat.shader = Shader.new(); beam_mat.shader.code = BEAM_SHADER
	beam_mat.set_shader_parameter("color", col); beam_mat.set_shader_parameter("energy", float(p.energy))
	beam_mat.set_shader_parameter("axis_o", pos); beam_mat.set_shader_parameter("beam_len", float(p.length))
	beam_mat.set_shader_parameter("r0", BEAM_R0 * 0.999); beam_mat.set_shader_parameter("r1", float(p.radius) * 0.999)
	beam = MeshInstance3D.new(); beam.name = "beam"; beam.mesh = _beam_mesh(float(p.length), float(p.radius))
	beam.material_override = beam_mat; beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	beam.position = pos; add_child(beam)
	flash_mat = ShaderMaterial.new(); flash_mat.shader = Shader.new(); flash_mat.shader.code = FLASH_SHADER
	flash_mat.set_shader_parameter("color", col); flash_mat.set_shader_parameter("lantern", pos)
	flash_mat.set_shader_parameter("flash", float(p.flash)); flash_mat.set_shader_parameter("size", float(p.flash_size))
	flash_mat.set_shader_parameter("cos_w", cos(deg_to_rad(float(p.flash_deg))))
	flash_quad = MeshInstance3D.new(); flash_quad.name = "flash"
	var q := QuadMesh.new(); q.size = Vector2(1, 1); flash_quad.mesh = q
	flash_quad.material_override = flash_mat; flash_quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	flash_quad.extra_cull_margin = 16384.0          # placed in the vertex shader
	flash_quad.position = pos; add_child(flash_quad)
	spots.clear()
	if float(p.spot_energy) > 0.0:
		for i in 2:
			var s := SpotLight3D.new(); s.name = "spot_%d" % i
			s.light_color = col; s.light_energy = float(p.spot_energy); s.shadow_enabled = false
			s.light_volumetric_fog_energy = 0.0; s.light_specular = 0.0
			s.spot_range = float(p.spot_range); s.spot_angle = float(p.spot_angle); s.spot_attenuation = 1.0
			s.position = pos; add_child(s); spots.append(s)
	update(0.0, 0.0)

## Two cones along +x and -x (local), UV.x = distance along / length.
static func _beam_mesh(length: float, radius: float) -> ArrayMesh:
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for side: float in [1.0, -1.0]:
		for r in BEAM_RINGS:
			for k in BEAM_SEGMENTS:
				var quad: Array[Vector3] = []; var uvs: Array[Vector2] = []; var nrm: Array[Vector3] = []
				for c: Vector2i in [Vector2i(r, k), Vector2i(r + 1, k), Vector2i(r + 1, k + 1), Vector2i(r, k + 1)]:
					var u := float(c.x) / BEAM_RINGS
					var a := TAU * float(c.y) / BEAM_SEGMENTS
					var rad := lerpf(BEAM_R0, radius, u)
					quad.append(Vector3(side * u * length, cos(a) * rad, sin(a) * rad))
					uvs.append(Vector2(u, float(c.y) / BEAM_SEGMENTS))
					nrm.append(Vector3(-side * (radius - BEAM_R0) / length, cos(a), sin(a)).normalized())
				for i in [0, 1, 2, 0, 2, 3]:
					st.set_normal(nrm[i]); st.set_uv(uvs[i]); st.add_vertex(quad[i])
	return st.commit()

## Advances the clock by dt and turns the beams; `haze` = the current haze density (SceneLight.haze_now).
func update(dt: float, haze: float) -> void:
	time += dt
	angle = deg_to_rad(fixed_angle) if not is_nan(fixed_angle) else beam_angle(time, float(params.get("period", 8.0)))
	var d := heading_dir(angle)
	# the cone mesh runs along local +x: turn +x onto d
	if beam != null: beam.basis = Basis(Vector3.UP, atan2(-d.z, d.x))
	if beam_mat != null: beam_mat.set_shader_parameter("axis_d", d)
	if flash_mat != null:
		flash_mat.set_shader_parameter("beam_dir", Vector2(d.x, d.z))
	var fk := haze * float(params.get("fog_fade", 0.5))
	if beam_mat != null: beam_mat.set_shader_parameter("fog_k", fk)
	if flash_mat != null: flash_mat.set_shader_parameter("fog_k", fk)
	var tilt := deg_to_rad(float(params.get("spot_tilt", 22.0)))
	for i in spots.size():
		var sd := d * (1.0 if i == 0 else -1.0)
		var aim := (sd * cos(tilt) + Vector3.DOWN * sin(tilt)).normalized()
		spots[i].look_at_from_position(lantern, lantern + aim, Vector3.UP)

## The panel switch / --nobeam: beams, spots and flash on or off at once.
func set_enabled(on: bool) -> void:
	enabled = on; visible = on
	for s in spots: s.visible = on
