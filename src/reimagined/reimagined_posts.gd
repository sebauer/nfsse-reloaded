## Reimagined (docs/GRAPHICS.md "Delineator posts"): white roadside delineator posts with reflectors along the road's
## edges, as on the real Highway 1. Near-field framing and speed sensation: the review found the shoulders long and
## empty where every current racing game has posts, signs and rocks every few metres. Visual only: no collision (a
## car on the shoulder drives through them), not in the game's data, nothing changes with the look off.
##
## Table "posts" of data/reimagined/<T>.json (none: no posts): on each side (`sides`), one post every `spacing` m of road,
## closer in bends (the bend's radius × `curve_k`, at least `min_spacing` m), `offset` m beyond the road's edge
## (TrackRoad verge_l / verge_r), standing on the terrain there (ReimaginedProps.terrain_at) and only where that is level
## ground of one of the classes `on` (CL1: the gravel shoulder and grass; not the promenade's concrete, the beach,
## rock faces), within 1.5 m of the road's height, not beyond the road's invisible wall less `wall_clear` m, at least
## `clear` m from a roadside prop (TrackRoad.prop_pos: signs, lamps, plants) and `rail_clear` m from a built guard
## rail or fence (ReimaginedRails.feet). A post faces along the road, its reflector to the traffic on its own side.
## Drawn as MultiMeshes, one per BLOCK nodes of road (culling), within RANGE m.
class_name ReimaginedPosts
extends RefCounted

const BLOCK := 40                 # road nodes per MultiMesh (some 240 m)
const RANGE := 450.0              # m: the posts are drawn within this distance (a 1.2 m post is 3 px tall there at 1440 rows)
const HEIGHT := 1.15              # m above the ground
const WIDTH := 0.10               # m across the road's direction (the face the drivers see)
const DEPTH := 0.06               # m along it
const REFLECTOR := Vector2(0.075, 0.16)   # m: the reflector's width and height, its top 0.06 m under the post's top
const DEFAULTS := {"spacing": 24.0, "min_spacing": 12.0, "curve_k": 0.1, "offset": 2.6, "on": ["gravel", "grass"],
	"clear": 2.0, "rail_clear": 4.0, "wall_clear": 0.3, "sides": ["left", "right"]}

var count := 0                    # posts placed on the current track
var places := PackedVector3Array()   # their feet (verify scripts)
static var _mesh: ArrayMesh

func apply(reimagined: ReimaginedMaterial, props: ReimaginedProps, rails: ReimaginedRails, road: TrackRoad, track: String, parent: Node3D) -> void:
	count = 0; places = PackedVector3Array()
	var t: Dictionary = ReimaginedMaterial.load_table(track).get("posts", {}) if reimagined.enabled else {}
	if t.is_empty() or road == null or road.count < 4: return
	var e: Dictionary = DEFAULTS.duplicate(); e.merge(t, true)
	var on: Array = e.on
	var avoid := _grid(road.prop_pos, 8.0)
	var rail := _grid(rails.feet if rails != null else PackedVector3Array(), 8.0)
	var xs := {}                  # block -> PackedFloat32Array of instance transforms
	var last := n_count(road)
	for side: String in e.sides:
		var sgn := 1.0 if side == "right" else -1.0
		var run := 0.0            # m of road since the last post on this side
		for i in last:
			var nd := road.node(i)
			var nx := road.node(i + 1)
			var step := Vector2(road.pos[nx].x - road.pos[nd].x, road.pos[nx].z - road.pos[nd].z).length()
			var bend := absf(wrapf(road.heading[nx] - road.heading[nd], -PI, PI)) / maxf(step, 0.1)
			var want := clampf(float(e.curve_k) / maxf(bend, 1e-4), float(e.min_spacing), float(e.spacing))
			run += step
			if run < want: continue
			var r := road.right[nd]; r.y = 0.0; r = r.normalized() * sgn
			var verge := road.verge_r[nd] if sgn > 0.0 else road.verge_l[nd]
			var wall := road.barrier_r[nd] if sgn > 0.0 else road.barrier_l[nd]
			var lat := minf(verge + float(e.offset), wall - float(e.wall_clear))
			if lat < verge + 0.8: continue
			var foot := road.pos[nd] + r * lat
			var g := props.terrain_at(i, foot)
			if not bool(g[0]) or bool(g[1]) and str(g[4]) != "gravel": continue      # (hard ground: only the gravel shoulder)
			if not str(g[4]) in on or float(g[3]) < 0.85 or absf(float(g[2]) - road.pos[nd].y) > 1.5: continue
			foot.y = float(g[2])
			if _near(avoid, foot, float(e.clear)) or _near(rail, foot, float(e.rail_clear)): continue
			run = 0.0
			# the post faces along the road (its broad face to the traffic), turned a little at random
			var fwd := Vector3(road.pos[nx].x - road.pos[nd].x, 0.0, road.pos[nx].z - road.pos[nd].z).normalized() * sgn
			var b := Basis(Vector3.UP.cross(fwd).normalized(), Vector3.UP, fwd).rotated(Vector3.UP, (_hash(foot) - 0.5) * 0.12)
			b = b.rotated(b.x, (_hash(foot + Vector3.ONE) - 0.5) * 0.05)      # not all perfectly upright
			var k := i / BLOCK
			if not xs.has(k): xs[k] = PackedFloat32Array()
			var buf: PackedFloat32Array = xs[k]
			buf.append_array(PackedFloat32Array([b.x.x, b.y.x, b.z.x, foot.x, b.x.y, b.y.y, b.z.y, foot.y - 0.05, b.x.z, b.y.z, b.z.z, foot.z]))
			xs[k] = buf
			places.append(foot); count += 1
	var mesh := post_mesh()
	for k: int in xs:
		var buf: PackedFloat32Array = xs[k]
		var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D; mm.mesh = mesh
		mm.instance_count = buf.size() / 12; mm.buffer = buf
		var mi := MultiMeshInstance3D.new(); mi.name = "reimagined_posts_%d" % k; mi.multimesh = mm
		mi.visibility_range_end = RANGE; mi.visibility_range_end_margin = 20.0
		mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		mi.layers = 1 | CarLights.HEAD_SHADOW_LAYER
		parent.add_child(mi)

static func n_count(road: TrackRoad) -> int:
	return road.count if road.closed else road.count - 1

## Points into cells of `cell` m (plan view) for _near.
static func _grid(pts: PackedVector3Array, cell: float) -> Dictionary:
	var g := {"cell": cell}
	for p in pts:
		var key := Vector2i(floori(p.x / cell), floori(p.z / cell))
		if not g.has(key): g[key] = PackedVector3Array()
		var a: PackedVector3Array = g[key]; a.append(p); g[key] = a
	return g

static func _near(g: Dictionary, p: Vector3, r: float) -> bool:
	var cell: float = g.cell
	var c := Vector2i(floori(p.x / cell), floori(p.z / cell))
	for dx in range(-1, 2):
		for dz in range(-1, 2):
			for q: Vector3 in g.get(c + Vector2i(dx, dz), PackedVector3Array()):
				if Vector2(q.x - p.x, q.z - p.z).length() < r: return true
	return false

static func _hash(p: Vector3) -> float:
	return fposmod(sin(p.x * 12.9898 + p.z * 78.233) * 43758.5453, 1.0)

## The post: a white plastic post (slightly tapered, a slanted top) with a reflector on each broad face, the face
## towards the post's own traffic (-z: the drivers coming towards it on its side) silver-white, the back one smaller.
## Two surfaces: post, reflectors. Its foot at the origin, the broad faces along z.
static func post_mesh() -> ArrayMesh:
	if _mesh != null: return _mesh
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var w0 := WIDTH * 0.5; var d0 := DEPTH * 0.5
	var w1 := w0 * 0.85; var d1 := d0 * 0.85
	var h := HEIGHT; var h2 := HEIGHT - 0.035
	# corners at the foot and the top (the top slants down towards +x, the road's far side)
	var lo := [Vector3(-w0, 0, -d0), Vector3(w0, 0, -d0), Vector3(w0, 0, d0), Vector3(-w0, 0, d0)]
	var hi := [Vector3(-w1, h, -d1), Vector3(w1, h2, -d1), Vector3(w1, h2, d1), Vector3(-w1, h, d1)]
	for f in 4:
		var a: Vector3 = lo[f]; var b: Vector3 = lo[(f + 1) % 4]; var c: Vector3 = hi[(f + 1) % 4]; var d: Vector3 = hi[f]
		var n := (b - a).cross(d - a).normalized() * -1.0
		_quad(st, a, b, c, d, n)
	_quad(st, hi[0], hi[1], hi[2], hi[3], (hi[0] - hi[1]).cross(hi[2] - hi[1]).normalized())
	st.generate_tangents()
	var mesh := st.commit()
	var pm := StandardMaterial3D.new(); pm.albedo_color = Color(0.9, 0.9, 0.87); pm.roughness = 0.55
	pm.resource_name = "delineator_post"; pm.cull_mode = BaseMaterial3D.CULL_DISABLED
	mesh.surface_set_material(0, pm)
	var sr := SurfaceTool.new(); sr.begin(Mesh.PRIMITIVE_TRIANGLES)
	var top := h - 0.06; var bot := top - REFLECTOR.y; var rw := REFLECTOR.x * 0.5
	var zf := -(d0 - (d0 - d1) * top / h) - 0.003; var zb := -zf
	_quad(sr, Vector3(rw, bot, zf), Vector3(-rw, bot, zf), Vector3(-rw, top, zf), Vector3(rw, top, zf), Vector3(0, 0, -1))
	_quad(sr, Vector3(-rw * 0.7, bot + 0.06, zb), Vector3(rw * 0.7, bot + 0.06, zb), Vector3(rw * 0.7, top, zb), Vector3(-rw * 0.7, top, zb), Vector3(0, 0, 1))
	sr.generate_tangents()
	sr.commit(mesh)
	var rm := StandardMaterial3D.new(); rm.albedo_color = Color(0.82, 0.84, 0.86); rm.metallic = 0.7; rm.roughness = 0.25
	rm.resource_name = "delineator_reflector"; rm.cull_mode = BaseMaterial3D.CULL_DISABLED
	mesh.surface_set_material(1, rm)
	_mesh = mesh
	return mesh

static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3) -> void:
	for p: Vector3 in [a, b, c, a, c, d]:
		st.set_normal(n); st.set_uv(Vector2(p.x, p.y)); st.add_vertex(p)
