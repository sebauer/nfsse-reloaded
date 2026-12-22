## Reimagined, guard rails and fences (Reloaded only, EXPERIMENTAL, follows ReimaginedMaterial.enabled: --reimagined;
## docs/GRAPHICS.md "Reimagined"): the game draws a guard rail or a chain-link fence as a row of upright polygons with
## a picture of it. With the table "rails" of data/reimagined/<T>.json (glb material name -> {"kind": "guardrail" | "fence"})
## those polygons are not drawn (their nodes stay, only their render layers go) and a real object is built along the
## same line:
##   guardrail  a W-beam rail (its true profile swept along the line) of weathered galvanised steel on square timber
##              posts with timber blocks, one every 4 m, and at every end of a run the rail turned down into the
##              ground;
##   fence      round steel posts every 3 m, a top rail, and chain-link mesh between them (LINK_SHADER: a
##              photographed mesh, cut out; far away thinned by a fixed dither instead).
## The line: the lower edge of the game's polygons, chunk after chunk (a run ends where the next chunk has none),
## smoothed by a Catmull-Rom curve THROUGH their corner points (SUBDIV steps per 6 m polygon): the rail passes every
## original corner, so it cannot drift off the game's line or into the road, it only loses the kinks. Heights are the
## polygons' own. Collisions come from the road data (TrackRoad) and never see any of this.
##
## main.gd keeps one instance (`reimagined_rails`): apply() after ReimaginedMaterial.apply_to.
class_name ReimaginedRails
extends RefCounted

const SUBDIV := 3                 # curve steps per polygon of the game (6 m): 2 m
const RAIL_HEIGHT := 0.60         # m, the W-beam's centre above the line (top edge 0.76 m)
const RAIL_POST_EVERY := 2        # a post every this many curve steps (4 m)
const RAIL_STANDOFF := 0.13       # m the beam stands in front of the posts' centre line (post + spacer block)
const RAIL_END := 3.0             # m over which a run's end is turned down into the ground
const FENCE_POST_EVERY := 3.0     # m
const FENCE_TILE := 1.1           # m one repeat of the chain-link texture covers (8 meshes: bigger than a real
                                  # fence's 5 cm, as the game's own picture is, so the mesh reads from the road)
const STEEL := Color(0.5, 0.51, 0.52)       # weathered galvanised steel (sRGB): the rail's vertex colour
## The W-beam's profile: [height, depth towards the road] in m, top to bottom (312 mm high, 83 mm deep).
const W_PROFILE := [[0.156, 0.0], [0.140, 0.028], [0.105, 0.083], [0.052, 0.083], [0.018, 0.028], [0.0, 0.018],
	[-0.018, 0.028], [-0.052, 0.083], [-0.105, 0.083], [-0.140, 0.028], [-0.156, 0.0]]

var runs := 0                     # runs built on the current track
var hidden := 0                   # game polygons (meshes) not drawn any more
var feet := PackedVector3Array()  # the built lines' points (2 m apart): ReimaginedPosts keeps its posts clear of them
var _link: ShaderMaterial        # the chain-link mesh's material

## Builds the rails and fences of `track` under `parent` and stops drawing the game's polygons for them. Nothing
## while the look is off or the track has no "rails" table.
func apply(reimagined: ReimaginedMaterial, model: Node3D, track: String, road: TrackRoad, parent: Node3D) -> void:
	runs = 0; hidden = 0; feet = PackedVector3Array()
	var table: Dictionary = ReimaginedMaterial.load_table(track).get("rails", {}) if reimagined.enabled else {}
	if table.is_empty() or road == null: return
	var found := {}               # material name -> {chunk: MeshInstance3D}
	var stack: Array[Node] = [model]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		stack.append_array(n.get_children())
		var mi := n as MeshInstance3D
		if mi == null or mi.mesh == null or not str(mi.name).begins_with("terrain_chunk_"): continue
		var m := mi.mesh.surface_get_material(0)
		if m == null or not table.has(m.resource_name): continue
		if not found.has(m.resource_name): found[m.resource_name] = {}
		found[m.resource_name][int(str(mi.name).get_slice("_", 2))] = mi
	for name: String in found:
		var by: Dictionary = found[name]
		var chunks := by.keys(); chunks.sort()
		var run: Array = []
		for k in chunks.size():
			run.append(by[chunks[k]])
			(by[chunks[k]] as MeshInstance3D).layers = 0          # the game's polygons: not drawn, not casting
			hidden += 1
			if k == chunks.size() - 1 or chunks[k + 1] != chunks[k] + 1:
				var line := _line(run, road, chunks[k] - run.size() + 1)
				for q: Array in line: feet.append(q[0])
				if line.size() >= 2:
					var mi := MeshInstance3D.new(); mi.name = "reimagined_rail"; mi.add_to_group("reimagined_rail")
					mi.mesh = build_guardrail(line, reimagined) if str(table[name].get("kind", "")) == "guardrail" else build_fence(line, reimagined)
					mi.layers = 1 | CarLights.HEAD_SHADOW_LAYER
					parent.add_child(mi)
					runs += 1
				run = []

## The line of a run of polygon meshes: [[foot, height, towards the road (unit, level)]] per curve step, in world
## space. Per mesh the lower (v 1) and upper (v 0) corners paired along u, the meshes chained end to end.
func _line(run: Array, road: TrackRoad, first_chunk: int) -> Array:
	var pts := []                 # [bottom, top, chunk]
	var per := []
	for i in run.size():
		var mi: MeshInstance3D = run[i]
		var arr := mi.mesh.surface_get_arrays(0)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]; var uv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
		var g := mi.global_transform
		var lo := {}; var hi := {}
		for k in v.size():
			var key := snappedf(uv[k].x, 0.01)
			if uv[k].y > 0.5: lo[key] = g * v[k]
			else: hi[key] = g * v[k]
		var us := lo.keys(); us.sort()
		var l := []
		for u: float in us:
			if hi.has(u): l.append([lo[u], hi[u], first_chunk + i])
		per.append(l)
	for i in per.size():
		var l: Array = per[i]
		if l.is_empty(): continue
		if pts.is_empty():        # the first mesh: the end nearer to the next mesh comes last
			if i + 1 < per.size() and not (per[i + 1] as Array).is_empty():
				var nx: Array = per[i + 1]
				var d_first := minf((l[0][0] as Vector3).distance_to(nx[0][0]), (l[0][0] as Vector3).distance_to(nx[nx.size() - 1][0]))
				var d_last := minf((l[l.size() - 1][0] as Vector3).distance_to(nx[0][0]), (l[l.size() - 1][0] as Vector3).distance_to(nx[nx.size() - 1][0]))
				if d_first < d_last: l.reverse()
		elif (pts[pts.size() - 1][0] as Vector3).distance_to(l[0][0]) > (pts[pts.size() - 1][0] as Vector3).distance_to(l[l.size() - 1][0]):
			l.reverse()
		for q: Array in l:
			if pts.is_empty() or (pts[pts.size() - 1][0] as Vector3).distance_to(q[0]) > 0.05: pts.append(q)
	var out := []
	for i in pts.size() - 1:      # Catmull-Rom through the corners
		var a: Array = pts[maxi(i - 1, 0)]; var b: Array = pts[i]; var c: Array = pts[i + 1]; var d: Array = pts[mini(i + 2, pts.size() - 1)]
		for s in SUBDIV + (1 if i == pts.size() - 2 else 0):
			var t := float(s) / SUBDIV
			var foot := (b[0] as Vector3).cubic_interpolate(c[0], a[0], d[0], t)
			var top := (b[1] as Vector3).cubic_interpolate(c[1], a[1], d[1], t)
			var node := road.node(int(b[2]) * 4 + 2)
			out.append([foot, maxf(top.y - foot.y, 0.1), road.pos[node] - foot])
	for i in out.size():          # the level direction across the line, on the road's side
		var tan: Vector3 = (out[mini(i + 1, out.size() - 1)][0] as Vector3) - (out[maxi(i - 1, 0)][0] as Vector3)
		var side := Vector3.UP.cross(Vector3(tan.x, 0, tan.z)).normalized()
		if side.dot(out[i][2]) < 0.0: side = -side
		out[i][2] = side
	return out

## The chain-link mesh. tex = colour + cut-out (assets/reimagined/chain_link, from ambientCG Fence003), nor = its normal
## map (the wire's roundness; applied with a frame from screen derivatives, the mesh has no tangents). Near: alpha
## test. A wire thinner than a pixel cannot be cut out: the smaller mip levels hold the mesh's mean coverage (about
## 0.28) everywhere, and any threshold makes that all or nothing. So from mip level LOD_DITHER on the threshold
## turns into a fixed 4 x 4 dither pattern of the screen: the fence lets through as much as it covers, a steady
## veil without blending (it still writes depth and sorts like solid geometry). The cut itself is an alpha scissor
## with alpha to coverage (PostFx: under MSAA the near wires' edges are smoothed; without MSAA it is the plain cut).
## The far veil stays the screen dither also under MSAA. Tried 2026-12-16: coverage from the mip alpha instead (a
## global uniform with the sample count, depth_prepass_alpha): an even veil without the dots, but of another
## strength than the dither's and without depth; left out until someone calibrates it.
const LINK_SHADER := """
shader_type spatial;
render_mode cull_disabled%s;
uniform sampler2D tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D nor : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec2 lod_dither = vec2(1.2, 2.6);
uniform vec3 tint : source_color = vec3(0.8);
const float BAYER[16] = float[](0.0, 8.0, 2.0, 10.0, 12.0, 4.0, 14.0, 6.0, 3.0, 11.0, 1.0, 9.0, 15.0, 7.0, 13.0, 5.0);
void fragment() {
	vec4 c = texture(tex, UV);
	vec2 ts = vec2(textureSize(tex, 0));
	vec2 dx = dFdx(UV) * ts, dy = dFdy(UV) * ts;
	float lod = 0.5 * log2(max(max(dot(dx, dx), dot(dy, dy)), 1e-8));
	ivec2 q = ivec2(FRAGCOORD.xy) & ivec2(3);
	float dith = (BAYER[q.y * 4 + q.x] + 0.5) / 16.0;
	ALPHA = c.a; ALPHA_SCISSOR_THRESHOLD = mix(0.42, dith, smoothstep(lod_dither.x, lod_dither.y, lod));
	ALPHA_ANTIALIASING_EDGE = %.3f;             // added to the threshold (PostFx.ALPHA_EDGE)
	ALBEDO = c.rgb * tint;
	METALLIC = 0.7; ROUGHNESS = 0.42; SPECULAR = 0.6;
	// the normal map without tangents: a frame from the screen derivatives of position and uv
	vec3 nm = vec3(texture(nor, UV).rg * 2.0 - 1.0, 0.0);
	nm.z = sqrt(max(1.0 - dot(nm.xy, nm.xy), 0.0));       // (the import keeps only x and y)
	vec3 n = normalize(NORMAL);
	vec3 dp1 = dFdx(VERTEX), dp2 = dFdy(VERTEX);
	vec2 du1 = dFdx(UV), du2 = dFdy(UV);
	vec3 p2 = cross(dp2, n), p1 = cross(n, dp1);
	vec3 t = p2 * du1.x + p1 * du2.x, b = p2 * du1.y + p1 * du2.y;
	float inv = inversesqrt(max(max(dot(t, t), dot(b, b)), 1e-12));
	NORMAL = normalize(t * inv * nm.x - b * inv * nm.y + n * max(nm.z, 0.2));
}
"""

## A box with half-extent vectors x, y, z about centre c. uv for timber: the grain runs along y (the texture's
## planks lie across its v), one repeat per 0.9 m, shifted per box by `seed` so no two posts look alike.
static func _obox(st: SurfaceTool, c: Vector3, x: Vector3, y: Vector3, z: Vector3, col: Color, seed := 0.0) -> void:
	var up := y.normalized()
	for f: Array in [[x, y, z], [-x, y, z], [y, z, x], [-y, z, x], [z, x, y], [-z, x, y]]:
		var n: Vector3 = f[0]; var u: Vector3 = f[1]; var v: Vector3 = f[2]
		var across := up.cross(n.normalized())
		if across.length() < 0.1: across = x.normalized()             # the end grain (top and bottom)
		for p: Vector3 in [c + n - u - v, c + n + u - v, c + n + u + v, c + n - u - v, c + n + u + v, c + n - u + v]:
			st.set_color(col); st.set_normal(n.normalized())
			st.set_uv(Vector2((p - c).dot(up) / 0.9 + seed * 0.37, (p - c).dot(across.normalized()) / 0.9 + seed * 0.61))
			st.add_vertex(p)

## Guard rail along `line` (_line): the W profile swept with smooth normals, posts with spacer blocks, the ends
## turned down into the ground over RAIL_END m (the game's line continued straight).
func build_guardrail(line: Array, reimagined: ReimaginedMaterial) -> ArrayMesh:
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rings := []               # [centre, up, towards the road, profile scale]
	var n := line.size()
	var ends := 4
	var first_dir := ((line[0][0] as Vector3) - (line[1][0] as Vector3)).normalized()
	var last_dir := ((line[n - 1][0] as Vector3) - (line[n - 2][0] as Vector3)).normalized()
	for k in range(ends, 0, -1):
		var t := float(k) / ends
		rings.append([(line[0][0] as Vector3) + first_dir * RAIL_END * t + Vector3.UP * lerpf(RAIL_HEIGHT, 0.03, t * t), line[0][2], 1.0 - 0.45 * t])
	for i in n: rings.append([(line[i][0] as Vector3) + Vector3.UP * RAIL_HEIGHT, line[i][2], 1.0])
	for k in range(1, ends + 1):
		var t := float(k) / ends
		rings.append([(line[n - 1][0] as Vector3) + last_dir * RAIL_END * t + Vector3.UP * lerpf(RAIL_HEIGHT, 0.03, t * t), line[n - 1][2], 1.0 - 0.45 * t])
	var pn := W_PROFILE.size()
	var prof := func(r: Array, j: int) -> Array:        # position and normal of profile point j on ring r
		var side: Vector3 = r[1]; var sc: float = r[2]
		var a: Array = W_PROFILE[maxi(j - 1, 0)]; var b: Array = W_PROFILE[mini(j + 1, pn - 1)]
		var dy: float = float(b[0]) - float(a[0]); var dd: float = float(b[1]) - float(a[1])
		var nrm := (side * -dy + Vector3.UP * dd).normalized()        # across the profile, towards the road
		if nrm.dot(side) < 0.0: nrm = -nrm
		return [(r[0] as Vector3) + Vector3.UP * float(W_PROFILE[j][0]) * sc + side * (RAIL_STANDOFF + float(W_PROFILE[j][1])) * sc, nrm]
	for i in rings.size() - 1:
		for j in pn - 1:
			var q := [prof.call(rings[i], j), prof.call(rings[i + 1], j), prof.call(rings[i + 1], j + 1), prof.call(rings[i], j + 1)]
			for k: int in [0, 1, 2, 0, 2, 3]:
				st.set_color(STEEL); st.set_normal(q[k][1]); st.set_uv(Vector2.ZERO); st.add_vertex(q[k][0])
	var wood := SurfaceTool.new(); wood.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(0, n, RAIL_POST_EVERY):               # timber posts 15 x 20 cm with a timber block behind the beam
		var foot: Vector3 = line[i][0]; var side: Vector3 = line[i][2]
		var along := Vector3.UP.cross(side).normalized()
		_obox(wood, foot + Vector3.UP * 0.32 - side * 0.03, along * 0.075, Vector3.UP * 0.5, side * 0.1, Color.WHITE, float(i))
		_obox(wood, foot + Vector3.UP * RAIL_HEIGHT + side * 0.1, along * 0.075, Vector3.UP * 0.18, side * 0.03, Color(0.9, 0.9, 0.9), float(i) + 0.5)
		# the bolt through beam, block and post
		ReimaginedProps._tube(st, foot + Vector3.UP * RAIL_HEIGHT + side * (RAIL_STANDOFF + 0.012), foot + Vector3.UP * RAIL_HEIGHT + side * (RAIL_STANDOFF + 0.03), 0.018, 0.018, Color(0.75, 0.75, 0.75), 8)
	ReimaginedProps.setup_materials(reimagined)
	return ReimaginedProps._commit([[st, ReimaginedProps.mat_steel_matte], [wood, ReimaginedProps.mat_wood]])

## Chain-link fence along `line`: posts, a top rail, mesh panels (chain_link texture).
func build_fence(line: Array, reimagined: ReimaginedMaterial) -> ArrayMesh:
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var mesh := SurfaceTool.new(); mesh.begin(Mesh.PRIMITIVE_TRIANGLES)
	var run := 0.0; var next_post := 0.0
	for i in line.size():
		var foot: Vector3 = line[i][0]; var hgt: float = line[i][1]
		if run >= next_post - 0.01 or i == line.size() - 1:
			ReimaginedProps._sweep(st, [foot - Vector3.UP * 0.1, foot + Vector3.UP * (hgt + 0.03), foot + Vector3.UP * (hgt + 0.045), foot + Vector3.UP * (hgt + 0.06)], [0.032, 0.032, 0.036, 0.02], Color(0.62, 0.63, 0.64), 12)
			next_post = run + FENCE_POST_EVERY
		if i == line.size() - 1: break
		var nf: Vector3 = line[i + 1][0]; var nh: float = line[i + 1][1]
		var step := foot.distance_to(nf)
		ReimaginedProps._tube(st, foot + Vector3.UP * hgt, nf + Vector3.UP * nh, 0.021, 0.021, Color(0.62, 0.63, 0.64), 10)      # the top rail
		var side: Vector3 = line[i][2]
		var q := [[foot + Vector3.UP * 0.04, Vector2(run, 0.0)], [nf + Vector3.UP * 0.04, Vector2(run + step, 0.0)],
			[nf + Vector3.UP * nh, Vector2(run + step, nh)], [foot + Vector3.UP * hgt, Vector2(run, hgt)]]
		for k: int in [0, 1, 2, 0, 2, 3]:
			mesh.set_color(Color.WHITE); mesh.set_normal(side); mesh.set_uv((q[k][1] as Vector2) / FENCE_TILE); mesh.add_vertex(q[k][0])
		run += step
	ReimaginedProps.setup_materials(reimagined)
	if _link == null:
		var sh := Shader.new(); sh.code = LINK_SHADER % [PostFx.A2C_RENDER_MODE, PostFx.ALPHA_EDGE]
		_link = ShaderMaterial.new(); _link.shader = sh
		_link.set_shader_parameter("tex", reimagined.texture(ReimaginedMaterial.ASSET_DIR + "/chain_link/chain_link.png"))
		_link.set_shader_parameter("nor", reimagined.texture(ReimaginedMaterial.ASSET_DIR + "/chain_link/chain_link_nor.jpg"))
	return ReimaginedProps._commit([[st, ReimaginedProps.mat_steel], [mesh, _link]])
