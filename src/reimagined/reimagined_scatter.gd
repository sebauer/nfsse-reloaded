## Reimagined, scattered plants and rocks on the slopes (Reloaded only, EXPERIMENTAL, follows
## ReimaginedMaterial.enabled: --reimagined; docs/GRAPHICS.md "Reimagined"): single bushes and rocks standing on the terrain
## away from the road, so that a slope is not a flat picture. Table "scatter" of data/reimagined/<T>.json: per kind
##   {"models": [names of data/reimagined/sets.json "models"], "per_m2": density, "size": [from, to] (m: a bush's height, a
##    rock's width), "on": [material classes it may stand on: "grass", "rock"], "min_up": how level the ground must be, "size_by": "height" | "width" (default: "width" for the kind "rock")}.
## Where: on the terrain triangles of materials the track's table gives one of those classes ("grass": class grass,
## or another ground with a grass layer; "rock": rock with a grass layer: the bare cliffs and the bare sand of the
## beach stay bare), level enough, and BEYOND the
## road's invisible walls (TrackRoad.barrier_l / barrier_r + CLEAR m): where no car can get. So they need no
## collision and have none: they are scenery. Never on sand, the sea, the road or its verges.
## The same every load: the places come from a random generator seeded per track chunk and kind.
## Drawing: MultiMeshes of the model per CELL m square of ground and, per track chunk, one of far cards with the
## model's baked pictures (ReimaginedProps.octa, else ReimaginedProps.impostor) up to FAR m. Every instance is a model within its model's "near"
## distance of the camera and a card beyond, dissolving from one into the other at its own distance (no switch of
## a whole chunk: until the stabilisation round a chunk changed over at once, by its centre, and the two
## MultiMeshes' centres differed, so for some metres neither was drawn).
##
## Scattered per track chunk around the camera (update(): AROUND chunks each way, AT_LOAD of them when the track
## loads, then two per frame; far ones freed), like the grass: loading does not wait for the whole track.
##
## main.gd keeps one instance (`reimagined_scatter`): apply() after ReimaginedProps.apply, update() every frame.
class_name ReimaginedScatter
extends RefCounted

const CLEAR := 1.5               # m beyond the road's barrier that stay free
const FAR := 700.0               # m up to which the far cards are drawn
const FAR_FADE := 580.0          # m from which they dissolve
const CELL := 16.0               # m: the squares of ground the models are drawn by (the cards: by track chunk)

const AROUND := 30               # chunks (24 m each) kept scattered before and behind the camera's (720 m)
const AT_LOAD := 8               # ... of them at once when a track is loaded; the rest two per frame

var count := {}                  # kind -> instances scattered right now
var samples := PackedVector3Array()   # their places (verify scripts)
var _by_chunk := {}              # chunk -> [[corners (world), class, indices]] of the ground it may stand on
var _ks := []                    # the kinds: [name, models [[name, mesh, box, info]], classes, size, per m², min up]
var _done := {}                  # chunk -> [nodes, places, counts per kind]
var _road: TrackRoad
var _parent: Node3D
var _props: ReimaginedProps
var _reimagined: ReimaginedMaterial
var _last := -1
var _cards := {}                 # model name -> the far card's material (_card)

## Scatters `track`; nothing while the look is off or the table has no "scatter".
func apply(reimagined: ReimaginedMaterial, props: ReimaginedProps, model: Node3D, track: String, road: TrackRoad, parent: Node3D, seg := 0) -> void:
	count = {}; samples = PackedVector3Array()
	_by_chunk = {}; _ks = []; _done = {}; _road = road; _parent = parent; _props = props; _reimagined = reimagined; _last = -1; _cards = {}
	var tab := ReimaginedMaterial.load_table(track) if reimagined.enabled else {}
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
		# the triangles now (world space): reading a mesh back while frames are drawn waits for the graphics card
		var arr := mi.mesh.surface_get_arrays(0)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var g := mi.global_transform
		for i in v.size(): v[i] = g * v[i]
		var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array(range(v.size()))
		(by_chunk[c] as Array).append([v, cls[m.resource_name], idx])
	# the kinds, each with its models
	var ks := _ks
	for kind: String in kinds:
		if kind.begins_with("_"): continue
		var k: Dictionary = kinds[kind]
		var meshes := []
		for n: String in k.get("models", []):
			var mm := props.model_mesh(reimagined, n)
			if not mm.is_empty(): meshes.append([n, mm[0], mm[1], mm[2], props.octa(reimagined, n) != null])
		if not meshes.is_empty():
			ks.append([kind, meshes, k.get("on", ["grass"]), k.get("size", [1.0, 2.0]), float(k.get("per_m2", 0.003)), float(k.get("min_up", 0.6)),
				str(k.get("size_by", "width" if kind == "rock" else "height")) == "width"])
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
	var centre := road.pos[road.node(c * 4 + 2)]
	var rngs := []
	var models := {}             # [kind, model, cell x, cell z] -> [MultiMesh buffer, lowest corner, highest corner]
	var cards := {}              # [kind, model] -> the same for the far cards (the whole chunk)
	for ki in ks.size():
		var rng := RandomNumberGenerator.new(); rng.seed = 7001 * (ki + 1) + c * 104729
		rngs.append(rng)
	for it: Array in by_chunk[c]:
		var v: PackedVector3Array = it[0]; var idx: PackedInt32Array = it[2]
		for t in range(0, idx.size() - 2, 3):
			var a := v[idx[t]]; var b := v[idx[t + 1]]; var e := v[idx[t + 2]]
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
					var s := s_want / maxf(maxf(box.size.x, box.size.z) if bool(k[6]) else box.end.y, 0.01)
					var bs := Basis(Vector3.UP, yaw).scaled(Vector3.ONE * s)
					var mc := Vector3(box.get_center().x, 0.0, box.get_center().z) * float(info.get("centre", 0.0))
					var o := p - centre - bs * mc - Vector3(0, float(info.get("sink", 0.0)) * s, 0)
					var reach := Vector3.ONE * ReimaginedProps.IMPOSTOR_K * maxf(box.size.x, maxf(box.size.z, box.end.y)) * s
					var f := p - centre
					for card: bool in [false, true]:
						var key := [ki, which, 0, 0] if card else [ki, which, floori(p.x / CELL), floori(p.z / CELL)]
						var into := cards if card else models
						if not into.has(key): into[key] = [PackedFloat32Array(), f - reach, f + reach, PackedVector3Array()]
						var e3: Array = into[key]
						var pl: PackedVector3Array = e3[3]; pl.append(p); e3[3] = pl
						var buf: PackedFloat32Array = e3[0]          # (a packed array in an Array is a copy: put it back)
						# (a view atlas card stands in the model's own frame, a front picture upright on the foot)
						if card and not bool(meshes[which][4]): buf.append_array(PackedFloat32Array([s, 0, 0, f.x, 0, s, 0, f.y, 0, 0, s, f.z]))
						else: buf.append_array(PackedFloat32Array([bs.x.x, bs.y.x, bs.z.x, o.x,
							bs.x.y, bs.y.y, bs.z.y, o.y, bs.x.z, bs.y.z, bs.z.z, o.z]))
						e3[0] = buf; e3[1] = (e3[1] as Vector3).min(f - reach); e3[2] = (e3[2] as Vector3).max(f + reach)
					places.append(p); counts[ki] = int(counts[ki]) + 1
	# The models, per CELL m square: each instance dissolves into its card at its own distance (ReimaginedProps
	# IMPOSTOR_SHADER / PLANT_SHADER `fade`); the node's range only stops drawing squares where no model can show.
	# The models cast no sun shadow: the cards do, at every distance (2 triangles each, facing the sun).
	for key: Array in models:
		var meshes: Array = ks[key[0]][1]; var e3: Array = models[key]
		var info: Dictionary = meshes[key[1]][3]
		var near_i := _mmi(meshes[key[1]][1], e3[0], centre, parent); nodes.append(near_i)
		var lo: Vector3 = e3[1]; var hi: Vector3 = e3[2]
		near_i.custom_aabb = AABB(lo, hi - lo)
		near_i.set_meta("places", e3[3]); near_i.set_meta("near", ReimaginedProps.near_of(info))    # (verify/reimagined_lod.gd)
		near_i.visibility_range_end = ReimaginedProps.near_of(info) + (hi - lo).length() * 0.5 + 2.0
		near_i.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		near_i.layers = ReimaginedMaterial.DETAIL_LAYER
	for key: Array in cards:
		var meshes: Array = ks[key[0]][1]; var e3: Array = cards[key]
		var w: int = key[1]
		var card := _card(str(meshes[w][0]), meshes[w][2], meshes[w][3])
		if card == null: continue
		var q := QuadMesh.new(); q.size = Vector2.ONE; q.material = card
		var far_i := _mmi(q, e3[0], centre, parent); nodes.append(far_i)
		far_i.add_to_group("reimagined_scatter_far")
		var lo: Vector3 = e3[1]; var hi: Vector3 = e3[2]
		far_i.custom_aabb = AABB(lo, hi - lo)
		far_i.set_meta("places", e3[3])
		far_i.visibility_range_end = FAR + (hi - lo).length() * 0.5
	return [nodes, places, counts]

## The far card's material of a model: ReimaginedProps' card (dissolving into the model near the camera), with the
## scatter's own end: gone from FAR_FADE to FAR m.
func _card(name: String, box: AABB, info: Dictionary) -> ShaderMaterial:
	if _cards.has(name): return _cards[name]
	var m := _props.octa(_reimagined, name)
	if m == null: m = _props.impostor(name, box, info)
	if m != null:
		m = m.duplicate() as ShaderMaterial
		m.set_shader_parameter("far", Vector2(FAR_FADE, FAR))
	_cards[name] = m
	return m

func _mmi(mesh: Mesh, buf: PackedFloat32Array, centre: Vector3, parent: Node3D) -> MultiMeshInstance3D:
	var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh; mm.instance_count = buf.size() / 12; mm.buffer = buf
	var mi := MultiMeshInstance3D.new(); mi.name = "reimagined_scatter"; mi.multimesh = mm; mi.add_to_group("reimagined_scatter")
	parent.add_child(mi)
	mi.global_position = centre
	return mi
