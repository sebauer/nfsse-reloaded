## Modern look, scattered plants and rocks on the slopes (Reloaded only, EXPERIMENTAL, follows
## ModernMaterial.enabled: --modern; docs/GRAPHICS.md "Modern look"): single bushes and rocks standing on the terrain
## away from the road, so that a slope is not a flat picture. Table "scatter" of modern/<T>.json: per kind
##   {"models": [names of modern/sets.json "models"], "per_m2": density, "size": [from, to] (m: a bush's height, a
##    rock's width), "on": [material classes it may stand on: "grass", "rock"], "min_up": how level the ground must be}.
## Where: on the terrain triangles of materials the track's table gives one of those classes ("grass": class grass,
## or another ground with a grass layer; "rock": rock with a grass layer: the bare cliffs and the bare sand of the
## beach stay bare), level enough, and BEYOND the
## road's invisible walls (TrackRoad.barrier_l / barrier_r + CLEAR m): where no car can get. So they need no
## collision and have none: they are scenery. Never on sand, the sea, the road or its verges.
## The same every load: the places come from a random generator seeded per track chunk and kind.
## Drawing: per track chunk and model one MultiMesh of the model (within the model's "near" distance of the chunk) and,
## for models with a baked picture (ModernProps.impostor), one MultiMesh of far cards beyond it, up to FAR m.
##
## Scattered per track chunk around the camera (update(): AROUND chunks each way, AT_LOAD of them when the track
## loads, then two per frame; far ones freed), like the grass: loading does not wait for the whole track.
##
## main.gd keeps one instance (`modern_scatter`): apply() after ModernProps.apply, update() every frame.
class_name ModernScatter
extends RefCounted

const CLEAR := 1.5               # m beyond the road's barrier that stay free
const FAR := 700.0               # m up to which the far cards and the rocks are drawn
const ROCK_NEAR := 260.0         # m up to which rocks are drawn (they have no far picture)
const CHUNK_R := 45.0            # m: a chunk's instances lie about this far around its road nodes (visibility ranges)

const AROUND := 30               # chunks (24 m each) kept scattered before and behind the camera's (720 m)
const AT_LOAD := 8               # ... of them at once when a track is loaded; the rest two per frame

var count := {}                  # kind -> instances scattered right now
var samples := PackedVector3Array()   # their places (verify scripts)
var _by_chunk := {}              # chunk -> [[MeshInstance3D, class]]
var _ks := []                    # the kinds: [name, models [[name, mesh, box, info]], classes, size, per m², min up]
var _done := {}                  # chunk -> [nodes, places, counts per kind]
var _road: TrackRoad
var _parent: Node3D
var _props: ModernProps
var _last := -1

## Scatters `track`; nothing while the look is off or the table has no "scatter".
func apply(modern: ModernMaterial, props: ModernProps, model: Node3D, track: String, road: TrackRoad, parent: Node3D, seg := 0) -> void:
	count = {}; samples = PackedVector3Array()
	_by_chunk = {}; _ks = []; _done = {}; _road = road; _parent = parent; _props = props; _last = -1
	var tab := ModernMaterial.load_table(track) if modern.enabled else {}
	var kinds: Dictionary = tab.get("scatter", {})
	var mats: Dictionary = tab.get("materials", {})
	if kinds.is_empty() or road == null: return
	var cls := {}                # material name -> class the scatter goes by
	for name: String in mats:
		var e: Dictionary = mats[name]
		var c := str(e.get("class", ""))
		if c == "grass": cls[name] = c
		elif str(e.get("b", "")) == "grass": cls[name] = "rock" if c == "rock" else "grass"    # (sand running into grass: a hillside)
	var by_chunk := _by_chunk
	var stack: Array[Node] = [model]
	while not stack.is_empty():
		var nd: Node = stack.pop_back()
		stack.append_array(nd.get_children())
		var mi := nd as MeshInstance3D
		if mi == null or mi.mesh == null or not str(mi.name).begins_with("terrain_chunk_"): continue
		var m := mi.mesh.surface_get_material(0)
		if m == null or not cls.has(m.resource_name): continue
		var c := int(str(mi.name).get_slice("_", 2))
		if not by_chunk.has(c): by_chunk[c] = []
		(by_chunk[c] as Array).append([mi, cls[m.resource_name]])
	# the kinds, each with its models
	var ks := _ks
	for kind: String in kinds:
		if kind.begins_with("_"): continue
		var k: Dictionary = kinds[kind]
		var meshes := []
		for n: String in k.get("models", []):
			var mm := props.model_mesh(modern, n)
			if not mm.is_empty(): meshes.append([n, mm[0], mm[1], mm[2]])
		if not meshes.is_empty():
			ks.append([kind, meshes, k.get("on", ["grass"]), k.get("size", [1.0, 2.0]), float(k.get("per_m2", 0.003)), float(k.get("min_up", 0.6))])
	update(seg, AT_LOAD)

## Keeps the chunks within AROUND of the camera's node `seg` scattered: up to `budget` new ones per call, nearest
## first; chunks further than AROUND + 4 are freed. (A chunk's scatter is always the same: seeded by its number.)
func update(seg: int, budget := 2) -> void:
	if _ks.is_empty() or _road == null: return
	var c := seg >> 2
	if c == _last and _settled: return
	_last = c
	var changed := false
	for k: int in _done.keys():
		if absi(k - c) > AROUND + 4:
			for n: Node in _done[k][0]: n.queue_free()
			_done.erase(k); changed = true
	var missing := false
	for d in AROUND + 1:
		for sg: int in ([0] if d == 0 else [1, -1]):
			var k := c + d * sg
			if _done.has(k) or not _by_chunk.has(k): continue
			if budget <= 0: missing = true; break
			_done[k] = _plant(k); budget -= 1; changed = true
		if missing: break
	_settled = not missing
	if changed:
		count = {}; samples = PackedVector3Array()
		for kk: Array in _ks: count[kk[0]] = 0
		for k: int in _done:
			samples.append_array(_done[k][1])
			for ki in _ks.size(): count[_ks[ki][0]] = int(count[_ks[ki][0]]) + int(_done[k][2][ki])

var _settled := false

func _plant(c: int) -> Array:
	var road := _road; var ks := _ks; var by_chunk := _by_chunk; var props := _props; var parent := _parent
	var nodes: Array[Node] = []; var places := PackedVector3Array(); var counts := []
	for _k in ks: counts.append(0)
	if true:
		var centre := road.pos[road.node(c * 4 + 2)]
		var rngs := []; var bufs := []; var cards := []
		for ki in ks.size():
			var rng := RandomNumberGenerator.new(); rng.seed = 7001 * (ki + 1) + c * 104729
			rngs.append(rng)
			var b := []; var cd := []
			for _m in (ks[ki][1] as Array): b.append(PackedFloat32Array()); cd.append(PackedFloat32Array())
			bufs.append(b); cards.append(cd)
		for it: Array in by_chunk[c]:
			var mi: MeshInstance3D = it[0]
			var arr := mi.mesh.surface_get_arrays(0)
			var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array(range(v.size()))
			var g := mi.global_transform
			for t in range(0, idx.size() - 2, 3):
				var a := g * v[idx[t]]; var b := g * v[idx[t + 1]]; var e := g * v[idx[t + 2]]
				var nrm := (b - a).cross(e - a)
				var area := nrm.length() * 0.5
				if area < 0.05: continue
				var up := absf(nrm.y) / (area * 2.0)
				for ki in ks.size():
					var k: Array = ks[ki]
					if up < float(k[5]) or not str(it[1]) in (k[2] as Array): continue
					var rng: RandomNumberGenerator = rngs[ki]
					var meshes: Array = k[1]; var size: Array = k[3]
					var want := area * float(k[4])
					var n := int(want) + (1 if rng.randf() < want - int(want) else 0)
					for _k in n:
						var r1 := sqrt(rng.randf()); var r2 := rng.randf()
						var p := a * (1.0 - r1) + b * (r1 * (1.0 - r2)) + e * (r1 * r2)
						var which := rng.randi_range(0, meshes.size() - 1)
						var s_want := rng.randf_range(float(size[0]), float(size[1])); var yaw := rng.randf() * TAU
						var seg := road.track_segment(c * 4 + 2, Vector2(p.x, p.z))
						var lat := road.lateral(seg, Vector2(p.x, p.z)); var nn := road.node(seg)
						if lat > -(road.barrier_l[nn] + CLEAR) and lat < road.barrier_r[nn] + CLEAR: continue
						var box: AABB = meshes[which][2]; var info: Dictionary = meshes[which][3]
						# a bush by its height, a rock by its width
						var s := s_want / maxf(box.end.y if info.has("near") else maxf(box.size.x, box.size.z), 0.01)
						var bs := Basis(Vector3.UP, yaw).scaled(Vector3.ONE * s)
						var mc := Vector3(box.get_center().x, 0.0, box.get_center().z) * float(info.get("centre", 0.0))
						var o := p - centre - bs * mc - Vector3(0, float(info.get("sink", 0.0)) * s, 0)
						var mb: PackedFloat32Array = bufs[ki][which]          # (a packed array in an Array is a copy: put it back)
						mb.append_array(PackedFloat32Array([bs.x.x, bs.y.x, bs.z.x, o.x,
							bs.x.y, bs.y.y, bs.z.y, o.y, bs.x.z, bs.y.z, bs.z.z, o.z]))
						bufs[ki][which] = mb
						var f := p - centre
						var cb: PackedFloat32Array = cards[ki][which]
						cb.append_array(PackedFloat32Array([s, 0, 0, f.x, 0, s, 0, f.y, 0, 0, s, f.z]))
						cards[ki][which] = cb
						places.append(p); counts[ki] = int(counts[ki]) + 1
		for ki in ks.size():
			var meshes: Array = ks[ki][1]
			for w in meshes.size():
				var buf: PackedFloat32Array = bufs[ki][w]
				if buf.is_empty(): continue
				var info: Dictionary = meshes[w][3]; var box: AABB = meshes[w][2]
				var card := props.impostor(str(meshes[w][0]), box, info)
				var near := float(info.get("near", ModernProps.NEAR_DEFAULT)) if card != null else ROCK_NEAR
				var near_i := _mmi(meshes[w][1], buf, centre, parent); nodes.append(near_i)
				near_i.visibility_range_end = near + CHUNK_R; near_i.visibility_range_end_margin = ModernProps.RANGE_MARGIN
				if card == null: continue
				var q := QuadMesh.new(); q.size = Vector2.ONE; q.material = card
				var far_i := _mmi(q, cards[ki][w], centre, parent); nodes.append(far_i)
				far_i.add_to_group("modern_scatter_far")
				far_i.visibility_range_begin = near + CHUNK_R; far_i.visibility_range_begin_margin = ModernProps.RANGE_MARGIN
				far_i.visibility_range_end = FAR
				far_i.custom_aabb = AABB(Vector3(-CHUNK_R * 3.0, -60.0, -CHUNK_R * 3.0), Vector3(CHUNK_R * 6.0, 160.0, CHUNK_R * 6.0))
	return [nodes, places, counts]

func _mmi(mesh: Mesh, buf: PackedFloat32Array, centre: Vector3, parent: Node3D) -> MultiMeshInstance3D:
	var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh; mm.instance_count = buf.size() / 12; mm.buffer = buf
	var mi := MultiMeshInstance3D.new(); mi.name = "modern_scatter"; mi.multimesh = mm; mi.add_to_group("modern_scatter")
	parent.add_child(mi)
	mi.global_position = centre
	return mi
