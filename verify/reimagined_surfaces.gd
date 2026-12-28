extends SceneTree
# Reimagined (reimagined_material.gd): the switch changes only the drawn materials.
#   Godot --headless --path . -s res://verify/reimagined_surfaces.gd -- --track=CL1
# Loads the track with the look off, then on (the panel's switch: the same reload), and compares
#   1. the visible surface class (TrackSurfaces.lookup: skid marks, dust, snow) every segment at 9 offsets from 16 m left
#      to 16 m right of the road, with the class table re-read from the glb for the second pass,
#   2. the game's shoulder surface per node (TrackRoad.surface_l / surface_r) and the track's shoulder table entry
#      (CarModel.shoulder_surface: grip, drag),
#   3. the material name on every surface of the track model (what lighthouse.gd and the emissive lists go by).
# Also: with the look on the track must have reimagined materials, and each must carry its glb material's name; the
# 3D props (ReimaginedProps), the sea (ReimaginedOcean), the rails and fences (ReimaginedRails) and the grass (ReimaginedGrass: no patch inside the road's
# verges) and the smooth terrain normals (ReimaginedSmooth: no vertex moves)
# are there only with the look on, as added children (the props' own nodes and materials stay). The distant landscape
# (ReimaginedHorizon) too: off, nothing of it and the cameras' far plane at the game's 3000 m; on, its meshes are there and
# none of its land stands above the water further into the sea mask than its beach reaches, and behind a wall (an
# outermost strip standing near vertical that is no painted tree wall: CL1's promenade fence) no landscape vertex
# within WALL_R m of the wall's top (less than the next node) reaches above half the wall's height (the land starts at the wall's foot).
# The forest (ReimaginedForest): off, every painted tree wall of the table "forest" is drawn and no forest stands; on,
# none of them is drawn, the forest stands (trees, undergrowth, cards further in), no plant inside the road's
# invisible walls, and the land behind those walls starts at their foot too (they count as walls above).
# Sand only at the sea: every terrain material the table calls "sand" reaches down to within SAND_LOW m of the sea level
# (a beach; the hilltops' dry crackle once was "sand" and drew a pale beach on the hills).
# Prints PASS / FAIL; needs a track with a table in data/reimagined/ (CL1).
var main: Node
var f := 0
var off := {}

func _initialize() -> void:
	var sc: PackedScene = load(ProjectSettings.get_setting("application/run/main_scene"))
	main = sc.instantiate()
	root.add_child(main)

func snapshot() -> Dictionary:
	var road: TrackRoad = main.get("road")
	TrackSurfaces._cache.clear()
	var surf := TrackSurfaces.for_road(road)
	var kinds := PackedByteArray()
	for i in road.count:
		for o in [-16.0, -12.0, -8.0, -4.0, 0.0, 4.0, 8.0, 12.0, 16.0]:
			kinds.append(surf.lookup(i, road.pos[i] + road.right[i] * o) + 1)
	var names := PackedStringArray()
	var stack: Array[Node] = [main.get("track_root")]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children(): stack.append(c)
		var mi := n as MeshInstance3D
		if mi == null or mi.mesh == null or str(mi.name).begins_with("@"): continue    # (generated helpers: debug lines)
		if str(mi.name) in ["reimagined_prop", "reimagined_prop_lod", "reimagined_prop_head", "reimagined_far", "reimagined_ocean", "track_water", "reimagined_rail", "reimagined_grass", "reimagined_scatter", "reimagined_horizon"]: continue      # ReimaginedProps' / ReimaginedOcean's added drawing; TrackWater's planes (the classic look's sea)
		for s in mi.mesh.get_surface_count():
			var m := mi.mesh.surface_get_material(s)
			names.append("%s/%d=%s" % [mi.name, s, m.resource_name if m != null else ""])
	names.sort()
	return {"kinds": kinds, "strips": surf.kinds.duplicate(), "names": names,
		"road": [road.surface_l.duplicate(), road.surface_r.duplicate()], "shoulder": CarModel.shoulder_surface(road.track_name)}

## node name -> the vertex positions of every terrain mesh of the loaded track.
func _positions() -> Dictionary:
	var out := {}
	var stack: Array[Node] = [main.get("track_root")]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children(): stack.append(c)
		var mi := n as MeshInstance3D
		if mi == null or mi.mesh == null or not str(mi.name).begins_with("terrain_chunk_"): continue
		out[str(mi.name)] = mi.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	return out

## How many nodes under the track have `name` in their name.
func _named(name: String) -> int:
	var n := 0
	var stack: Array[Node] = [main.get("track_root")]
	while not stack.is_empty():
		var nd: Node = stack.pop_back()
		for c in nd.get_children(): stack.append(c)
		if str(nd.name).contains(name): n += 1
	return n

const WALL_R := 4.0
const SAND_LOW := 3.0

## Terrain materials of class "sand" in the track's table whose lowest vertex lies more than SAND_LOW m above `sea`.
func _sand_above(table: Dictionary, sea: float) -> PackedStringArray:
	var low := {}
	var stack: Array[Node] = [main.get("track_root")]
	while not stack.is_empty():
		var nd: Node = stack.pop_back()
		for c in nd.get_children(): stack.append(c)
		var mi := nd as MeshInstance3D
		if mi == null or mi.mesh == null or not str(mi.name).begins_with("terrain_chunk_"): continue
		var mt := mi.mesh.surface_get_material(0)
		if mt == null or str((table.get(mt.resource_name, {}) as Dictionary).get("class", "")) != "sand": continue
		for v: Vector3 in mi.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
			low[mt.resource_name] = minf(float(low.get(mt.resource_name, 1.0e9)), (mi.global_transform * v).y - sea)
	var out := PackedStringArray()
	for k: String in low:
		if float(low[k]) > SAND_LOW: out.append("%s (%.1f m)" % [k, low[k]])
	return out

## Of the terrain meshes with one of the materials `mats`: [drawn (render layers set), not drawn].
func _wall_meshes(mats: Array) -> Array:
	var out := [0, 0]
	var stack: Array[Node] = [main.get("track_root")]
	while not stack.is_empty():
		var nd: Node = stack.pop_back()
		for c in nd.get_children(): stack.append(c)
		var mi := nd as MeshInstance3D
		if mi == null or mi.mesh == null or not str(mi.name).begins_with("terrain_chunk_"): continue
		var mt := mi.mesh.surface_get_material(0)
		if mt != null and mt.resource_name in mats: out[0 if mi.layers != 0 else 1] += 1
	return out

## Walls of the loaded track: [top, rise] of every outermost-strip node standing near vertical (as
## ReimaginedHorizon.WALL_STEEP), painted tree walls (table "woods_behind") left out.
func _walls(woods: Array) -> Array:
	var out := []
	var re := RegEx.create_from_string("^terrain_chunk_(\\d+)_(\\d)_")
	var stack: Array[Node] = [main.get("track_root")]
	while not stack.is_empty():
		var nd: Node = stack.pop_back()
		for c in nd.get_children(): stack.append(c)
		var mi := nd as MeshInstance3D
		if mi == null or mi.mesh == null: continue
		var m := re.search(str(mi.name))
		if m == null or not int(m.get_string(2)) in [0, 9]: continue
		var mt := mi.mesh.surface_get_material(0)
		if mt != null and mt.resource_name in woods: continue
		var arr := mi.mesh.surface_get_arrays(0)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]; var uv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
		var o := {}; var inn := {}
		for i in v.size():
			var key := roundi(uv[i].x * 2.0)
			if uv[i].y > 0.5: inn[key] = mi.global_transform * v[i]
			else: o[key] = mi.global_transform * v[i]
		for key: int in o:
			if not inn.has(key): continue
			var a: Vector3 = o[key]; var b: Vector3 = inn[key]
			var rise := a.y - b.y
			if rise > ReimaginedHorizon.WALL_RISE and Vector2(a.x - b.x, a.z - b.z).length() < ReimaginedHorizon.WALL_STEEP * rise: out.append([a, rise])
	return out

## How many of `walls` have a landscape vertex (of a drawn triangle) within WALL_R m (horizontally) of their top
## that stands higher than half the wall's height.
func _land_over_walls(walls: Array) -> int:
	var cells := {}
	for n in (main.get("reimagined_horizon") as ReimaginedHorizon).nodes:
		var mi := n as MeshInstance3D
		if mi == null or mi.mesh == null: continue
		var arr := mi.mesh.surface_get_arrays(0)
		var vx: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var used := {}                  # (the grids keep the vertices of their cut-away cells)
		for i: int in arr[Mesh.ARRAY_INDEX]: used[i] = true
		for i: int in used:
			var p := vx[i]
			var k := Vector2i(floori(p.x / WALL_R), floori(p.z / WALL_R))
			if not cells.has(k): cells[k] = []
			(cells[k] as Array).append(p)
	var bad := 0
	for w: Array in walls:
		var top: Vector3 = w[0]; var lim: float = top.y - float(w[1]) * 0.5
		var k0 := Vector2i(floori(top.x / WALL_R), floori(top.z / WALL_R))
		var hit := false
		for dz in range(-1, 2):
			for dx in range(-1, 2):
				for p: Vector3 in cells.get(k0 + Vector2i(dx, dz), []):
					if p.y > lim and Vector2(p.x - top.x, p.z - top.z).length() < WALL_R: hit = true
		if hit: bad += 1
	return bad

func _process(_d: float) -> bool:
	f += 1
	var reimagined: ReimaginedMaterial = main.get("reimagined")
	if f == 5:
		if main.get("road") == null:
			print("no track loaded: run with -- --track=CL1"); return true
		if reimagined.enabled: reimagined.enabled = false; main.call("_load_track", main.get("track_select").selected)
	if f == 8:
		print("off: reimagined materials ", reimagined.mats.size(), " active ", reimagined.active)
		off = snapshot()
		off["none"] = reimagined.mats.is_empty() and not reimagined.active
		off["prop_pos"] = (main.get("road") as TrackRoad).prop_pos.duplicate()
		off["props"] = (main.get("reimagined_props") as ReimaginedProps).models + (main.get("reimagined_props") as ReimaginedProps).signs + (main.get("reimagined_props") as ReimaginedProps).built
		off["ocean"] = (main.get("reimagined_ocean") as ReimaginedOcean).active
		off["water"] = (main.get("track_water") as TrackWater).active      # the classic look's sea (--nosea: off)
		off["scatter"] = (main.get("reimagined_scatter") as ReimaginedScatter).samples.size()
		off["smoothed"] = (main.get("reimagined_smooth") as ReimaginedSmooth).smoothed
		off["positions"] = _positions()
		off["grass"] = (main.get("reimagined_grass") as ReimaginedGrass).patches
		off["rails"] = (main.get("reimagined_rails") as ReimaginedRails).runs + (main.get("reimagined_rails") as ReimaginedRails).hidden
		off["forest"] = (main.get("reimagined_forest") as ReimaginedForest).samples.size() + (main.get("reimagined_forest") as ReimaginedForest).hidden + _named("reimagined_forest")
		off["tree_walls"] = _wall_meshes((ReimaginedMaterial.load_table((main.get("road") as TrackRoad).track_name).get("forest", {}) as Dictionary).get("walls", []))
		off["horizon"] = (main.get("reimagined_horizon") as ReimaginedHorizon).active or (main.get("reimagined_horizon") as ReimaginedHorizon).nodes.size() > 0 \
			or _named("reimagined_horizon") > 0 or (main.get("cam") as Camera3D).far != 3000.0
		reimagined.enabled = true
		main.call("_load_track", main.get("track_select").selected)
	if f == 11:
		var on := snapshot()
		var named := true
		for m in reimagined.mats: named = named and m.resource_name != ""
		print("on:  reimagined materials ", reimagined.mats.size(), " (upscaled textures: ", reimagined.up_count, ") active ", reimagined.active, " kept ", reimagined.kept,
			" sky ", (main.get("env") as Environment).sky == reimagined.sky)
		var ok := true
		for k in ["kinds", "strips", "names", "road", "shoulder"]:
			var same: bool = off[k] == on[k]
			print("  %s: %s" % [k, "same" if same else "DIFFERENT"])
			if not same and k == "names":
				for i in mini((off.names as PackedStringArray).size(), (on.names as PackedStringArray).size()):
					if off.names[i] != on.names[i]: print("    ", off.names[i], " | ", on.names[i]); break
			ok = ok and same
		print("  %d lookups, %d surfaces" % [(on.kinds as PackedByteArray).size(), (on.names as PackedStringArray).size()])
		var mp: ReimaginedProps = main.get("reimagined_props")
		var oc: ReimaginedOcean = main.get("reimagined_ocean")
		print("  props as models ", mp.models, ", built ", mp.built, ", as 3D signs ", mp.signs, " (off: ", off.props, "); ocean ", oc.active, " (off: ", off.ocean, ")")
		ok = ok and oc.active and not bool(off.ocean) and mp.built > 0
		# one sea at a time: the classic look's water (TrackWater) while the look is off, none of it under the Reimagined sea
		var tw_on: bool = (main.get("track_water") as TrackWater).active
		print("  classic sea (TrackWater) ", tw_on, " (off: ", off.water, ")")
		ok = ok and not tw_on and (bool(off.water) or "--nosea" in OS.get_cmdline_user_args())
		# plants moved off the shoulder's gravel (table "plant_ground"): the drawing only, within the table's reach
		var far_moved := 0; var most := 0.0; var where := ""
		for mv: Array in mp.moved:
			most = maxf(most, float(mv[1])); where += " %d@%d:%.1f" % [mv[0], (main.get("road") as TrackRoad).prop_node[mv[0]], mv[1]]
			if float(mv[1]) > float((ReimaginedMaterial.load_table((main.get("road") as TrackRoad).track_name).get("plant_ground", {}) as Dictionary).get("max", 10.0)): far_moved += 1
		print("  plants moved off hard ground ", mp.moved.size(), " (at most ", most, " m; prop@node:m", where, ")")
		ok = ok and far_moved == 0 and (main.get("road") as TrackRoad).prop_pos == off.prop_pos
		var mr: ReimaginedRails = main.get("reimagined_rails")
		print("  rail / fence runs ", mr.runs, ", game polygons not drawn ", mr.hidden, " (off: ", off.rails, ")")
		ok = ok and mr.runs > 0 and mr.hidden > 0 and int(off.rails) == 0
		# grass (planted around the camera only): there with the look on, no patch inside the road's verges
		var mg: ReimaginedGrass = main.get("reimagined_grass")
		var road: TrackRoad = main.get("road")
		var on_road := 0
		var seg := 0
		for p: Vector3 in mg.samples:
			seg = road.track_segment(seg, Vector2(p.x, p.z))
			var lat := road.lateral(seg, Vector2(p.x, p.z)); var nn := road.node(seg)
			if lat > -road.verge_l[nn] and lat < road.verge_r[nn]: on_road += 1
		print("  grass patches ", mg.patches, " (", mg.blades, " blades; off: ", off.grass, "), ", on_road, " of them on the road")
		ok = ok and mg.patches > 0 and int(off.grass) == 0 and on_road == 0
		# bushes and rocks on the slopes: only with the look on, every one beyond the road's invisible walls
		var ms: ReimaginedScatter = main.get("reimagined_scatter")
		var inside := 0
		seg = 0
		for p: Vector3 in ms.samples:
			seg = road.nearest_segment(Vector2(p.x, p.z))
			var lat := road.lateral(seg, Vector2(p.x, p.z)); var nn := road.node(seg)
			if lat > -road.barrier_l[nn] and lat < road.barrier_r[nn]: inside += 1
		print("  scattered ", ms.count, " (off: ", off.scatter, "), ", inside, " inside the road's walls")
		ok = ok and ms.samples.size() > 0 and int(off.scatter) == 0 and inside == 0
		# smooth terrain: normals only. Every terrain mesh has exactly the vertex positions it had with the look off
		var sm: ReimaginedSmooth = main.get("reimagined_smooth")
		var moved := 0
		var pos_on := _positions()
		for k: String in pos_on:
			if not (off.positions as Dictionary).has(k) or (off.positions as Dictionary)[k] != pos_on[k]: moved += 1
		print("  smooth terrain meshes ", sm.smoothed, " (off: ", off.smoothed, "), meshes with other vertex positions than off: ", moved, " of ", pos_on.size())
		ok = ok and sm.smoothed > 0 and int(off.smoothed) == 0 and moved == 0 and pos_on.size() == (off.positions as Dictionary).size()
		ok = ok and bool(off.none) and reimagined.active and not reimagined.mats.is_empty() and named
		# the distant landscape: only with the look on; land above the water only as far into the sea mask as the beach goes
		var mh: ReimaginedHorizon = main.get("reimagined_horizon")
		var wet := 0; var deepest := 0.0; var land := 0
		for p: Vector3 in mh.samples:
			if p.y <= 0.0: continue
			land += 1
			deepest = maxf(deepest, -p.z)
			if p.z < -(ReimaginedHorizon.BEACH_OUT_FAR + 30.0): wet += 1
		print("  distant landscape ", mh.active, " (off: ", off.horizon, "): ", mh.nodes.size(), " nodes, ", mh.stats.get("near_cells", 0), " + ", mh.stats.get("far_cells", 0),
			" cells, ", mh.stats.get("trees", 0), " trees, ", mh.stats.get("blocks", 0), " blocks; camera far ", (main.get("cam") as Camera3D).far,
			"; of ", land, " land samples ", wet, " over the sea (furthest into the sea mask: %.0f m)" % deepest)
		var forest_walls := ReimaginedForest.walls(ReimaginedMaterial.load_table(road.track_name))
		var woods := []                 # the tree walls still drawn: land may stand behind their top
		for w: String in (ReimaginedMaterial.load_table(road.track_name).get("horizon", {}) as Dictionary).get("woods_behind", []):
			if not w in forest_walls: woods.append(w)
		var walls := _walls(woods)
		var over := _land_over_walls(walls)
		print("  walls (outer strips standing near vertical, no tree walls still drawn) ", walls.size(), ", land standing over half their height behind ", over,
			" (land starts at a wall's foot at ", mh.stats.get("wall_nodes", []), " nodes)")
		ok = ok and over == 0
		var mf: ReimaginedForest = main.get("reimagined_forest")
		var tw := _wall_meshes(forest_walls)
		var f_inside := 0
		for p: Vector3 in mf.samples:
			seg = road.nearest_segment(Vector2(p.x, p.z))
			var lat := road.lateral(seg, Vector2(p.x, p.z)); var nn := road.node(seg)
			if lat > -road.barrier_l[nn] and lat < road.barrier_r[nn]: f_inside += 1
		print("  forest ", mf.count, " in ", mf.nodes.size(), " nodes (off: ", off.forest, "), ", f_inside, " inside the road's walls; painted tree walls drawn ", tw[0],
			", not drawn ", tw[1], " (off: ", off.tree_walls, ")")
		ok = ok and int(off.forest) == 0 and int(off.tree_walls[1]) == 0 and int(off.tree_walls[0]) > 0 and tw[0] == 0 and tw[1] == int(off.tree_walls[0]) \
			and mf.hidden == tw[1] and int(mf.count.get("tree", 0)) > 0 and int(mf.count.get("bush", 0)) > 0 and int(mf.count.get("back", 0)) > 0 and f_inside == 0
		var sand_hi := _sand_above(ReimaginedMaterial.load_table(road.track_name).get("materials", {}), (main.get("reimagined_ocean") as ReimaginedOcean).level) if oc.active else PackedStringArray()
		print("  sand-class terrain not reaching down to the sea: ", sand_hi.size(), " ", sand_hi)
		ok = ok and sand_hi.is_empty()
		ok = ok and mh.active and not bool(off.horizon) and mh.nodes.size() >= 3 and _named("reimagined_horizon") >= 1 and land > 1000 and wet == 0 \
			and (main.get("cam") as Camera3D).far > 3000.0

		ok = ok and int(off.props) == 0 and mp.models > 0 and (mp.signs > 0 or DisplayServer.get_name() == "headless")
		print("PASS" if ok else "FAIL")
		return true
	return false
