## Modern look, guard rails and fences (Reloaded only, EXPERIMENTAL, follows ModernMaterial.enabled: --modern;
## docs/GRAPHICS.md "Modern look"): the game draws a guard rail or a chain-link fence as a row of upright polygons with
## a picture of it. With the table "rails" of modern/<T>.json (glb material name -> {"kind": "guardrail" | "fence"})
## those polygons are not drawn (their nodes stay, only their render layers go) and a real object is built along the
## same line:
##   guardrail  a W-beam rail (its true profile swept along the line), a post with a spacer block every 4 m, and at
##              every end of a run the rail turned down into the ground;
##   fence      round posts every 3 m, a top rail, and chain-link mesh between them (a generated tiling texture,
##              alpha-blended: a mesh of thin wires has no clean cut-out at a distance, blending with mip levels
##              gives the even grey veil a real fence has).
## The line: the lower edge of the game's polygons, chunk after chunk (a run ends where the next chunk has none),
## smoothed by a Catmull-Rom curve THROUGH their corner points (SUBDIV steps per 6 m polygon): the rail passes every
## original corner, so it cannot drift off the game's line or into the road, it only loses the kinks. Heights are the
## polygons' own. Collisions come from the road data (TrackRoad) and never see any of this.
##
## main.gd keeps one instance (`modern_rails`): apply() after ModernMaterial.apply_to.
class_name ModernRails
extends RefCounted

const SUBDIV := 3                 # curve steps per polygon of the game (6 m): 2 m
const RAIL_HEIGHT := 0.60         # m, the W-beam's centre above the line (top edge 0.76 m)
const RAIL_POST_EVERY := 2        # a post every this many curve steps (4 m)
const RAIL_STANDOFF := 0.13       # m the beam stands in front of the posts' centre line (post + spacer block)
const RAIL_END := 3.0             # m over which a run's end is turned down into the ground
const FENCE_POST_EVERY := 3.0     # m
const FENCE_TILE := 0.5           # m one repeat of the chain-link texture covers (8 meshes)
const STEEL := Color(0.5, 0.51, 0.52)       # weathered galvanised steel (sRGB)
## The W-beam's profile: [height, depth towards the road] in m, top to bottom (312 mm high, 83 mm deep).
const W_PROFILE := [[0.156, 0.0], [0.140, 0.028], [0.105, 0.083], [0.052, 0.083], [0.018, 0.028], [0.0, 0.018],
	[-0.018, 0.028], [-0.052, 0.083], [-0.105, 0.083], [-0.140, 0.028], [-0.156, 0.0]]

var runs := 0                     # runs built on the current track
var hidden := 0                   # game polygons (meshes) not drawn any more
var _link: ImageTexture

## Builds the rails and fences of `track` under `parent` and stops drawing the game's polygons for them. Nothing
## while the look is off or the track has no "rails" table.
func apply(modern: ModernMaterial, model: Node3D, track: String, road: TrackRoad, parent: Node3D) -> void:
	runs = 0; hidden = 0
	var table: Dictionary = ModernMaterial.load_table(track).get("rails", {}) if modern.enabled else {}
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
				if line.size() >= 2:
					var mi := MeshInstance3D.new(); mi.name = "modern_rail"
					mi.mesh = build_guardrail(line, modern) if str(table[name].get("kind", "")) == "guardrail" else build_fence(line, modern)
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

static func _steel(modern: ModernMaterial) -> StandardMaterial3D:
	var m := StandardMaterial3D.new(); m.albedo_color = STEEL; m.vertex_color_use_as_albedo = true
	m.metallic = 0.55; m.roughness = 0.95; m.roughness_texture = modern.noise()      # patchy, weathered zinc: 0.4 ... 0.7
	m.uv1_triplanar = true; m.uv1_scale = Vector3.ONE * 0.9; m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m

## A box with half-extent vectors x, y, z about centre c.
static func _obox(st: SurfaceTool, c: Vector3, x: Vector3, y: Vector3, z: Vector3, col: Color) -> void:
	for f: Array in [[x, y, z], [-x, y, z], [y, z, x], [-y, z, x], [z, x, y], [-z, x, y]]:
		var n: Vector3 = f[0]; var u: Vector3 = f[1]; var v: Vector3 = f[2]
		for p: Vector3 in [c + n - u - v, c + n + u - v, c + n + u + v, c + n - u - v, c + n + u + v, c + n - u + v]:
			st.set_color(col); st.set_normal(n.normalized()); st.set_uv(Vector2.ZERO); st.add_vertex(p)

## Guard rail along `line` (_line): the W profile swept with smooth normals, posts with spacer blocks, the ends
## turned down into the ground over RAIL_END m (the game's line continued straight).
func build_guardrail(line: Array, modern: ModernMaterial) -> ArrayMesh:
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
				st.set_color(Color.WHITE); st.set_normal(q[k][1]); st.set_uv(Vector2.ZERO); st.add_vertex(q[k][0])
	for i in range(0, n, RAIL_POST_EVERY):               # posts (a C section as a box), spacer blocks behind the beam
		var foot: Vector3 = line[i][0]; var side: Vector3 = line[i][2]
		var along := Vector3.UP.cross(side).normalized()
		_obox(st, foot + Vector3.UP * 0.33, along * 0.04, Vector3.UP * 0.47, side * 0.06, Color(0.9, 0.9, 0.9))
		_obox(st, foot + Vector3.UP * RAIL_HEIGHT + side * 0.095, along * 0.05, Vector3.UP * 0.1, side * 0.035, Color(0.82, 0.82, 0.82))
	return ModernProps._commit([[st, _steel(modern)]])

## Chain-link fence along `line`: posts, a top rail, mesh panels (chain_link texture).
func build_fence(line: Array, modern: ModernMaterial) -> ArrayMesh:
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var mesh := SurfaceTool.new(); mesh.begin(Mesh.PRIMITIVE_TRIANGLES)
	var run := 0.0; var next_post := 0.0
	for i in line.size():
		var foot: Vector3 = line[i][0]; var hgt: float = line[i][1]
		if run >= next_post - 0.01 or i == line.size() - 1:
			ModernProps._tube(st, foot - Vector3.UP * 0.1, foot + Vector3.UP * (hgt + 0.04), 0.032, 0.032, Color.WHITE, 10)
			next_post = run + FENCE_POST_EVERY
		if i == line.size() - 1: break
		var nf: Vector3 = line[i + 1][0]; var nh: float = line[i + 1][1]
		var step := foot.distance_to(nf)
		ModernProps._tube(st, foot + Vector3.UP * hgt, nf + Vector3.UP * nh, 0.021, 0.021, Color.WHITE, 8)      # the top rail
		var side: Vector3 = line[i][2]
		var q := [[foot + Vector3.UP * 0.04, Vector2(run, 0.0)], [nf + Vector3.UP * 0.04, Vector2(run + step, 0.0)],
			[nf + Vector3.UP * nh, Vector2(run + step, nh)], [foot + Vector3.UP * hgt, Vector2(run, hgt)]]
		for k: int in [0, 1, 2, 0, 2, 3]:
			mesh.set_color(Color.WHITE); mesh.set_normal(side); mesh.set_uv((q[k][1] as Vector2) / FENCE_TILE); mesh.add_vertex(q[k][0])
		run += step
	var lm := StandardMaterial3D.new(); lm.albedo_texture = chain_link()
	lm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA; lm.cull_mode = BaseMaterial3D.CULL_DISABLED
	lm.roughness = 0.5; lm.metallic = 0.4; lm.metallic_specular = 0.5
	lm.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return ModernProps._commit([[st, _steel(modern)], [mesh, lm]])

## The chain-link texture: 8 x 8 diamond meshes of galvanised wire on a transparent ground, tiling, with mipmaps
## (made here: no asset). The wire is drawn with soft edges and a little light and dark along its weave.
func chain_link() -> ImageTexture:
	if _link != null: return _link
	var size := 256; var cell := 32.0
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	for y in size:
		for x in size:
			var a := fposmod(float(x + y), cell); var b := fposmod(float(x - y), cell)
			var da := minf(a, cell - a) * 0.7071; var db := minf(b, cell - b) * 0.7071
			var d := minf(da, db)
			var alpha := clampf(1.9 - d / 0.95, 0.0, 1.0)
			var shade := 0.62 + 0.2 * (1.0 if da < db else 0.0) + 0.12 * sin((x + y) * TAU / cell)
			img.set_pixel(x, y, Color(shade, shade, shade * 1.02, alpha))
	img.fix_alpha_edges(); img.generate_mipmaps()
	_link = ImageTexture.create_from_image(img)
	return _link
