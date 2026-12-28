extends SceneTree
# Reimagined world (docs/REIMAGINED.md): the corridor between the invisible walls. The drawn road lies on the game's segment
# planes and reaches both walls; nothing solid stands between the walls or hangs lower than 5.5 m over them, except the
# replacements of the original's hittable signs; every hittable sign has one; the sea is below the road.
# Needs the built world (tools/reimagined/build_world.py), no window:
#   Godot --headless --path . -s res://verify/reimagined_world.gd -- --track=CL1
const CLEAR := 5.5          # m of free height over the road
const FLOOR := 0.03         # m: lower than this over the plane is the ground itself
const CELL := 16.0
var road: TrackRoad
var grid := {}              # cell -> segments near it
var wide := {}              # the same with cells of 64 m
var failed := 0
var low := {}               # what hangs or stands over the corridor: name -> [height over the plane, node]

func _initialize() -> void:
	var track := "CL1"
	for a in OS.get_cmdline_user_args(): if a.begins_with("--track="): track = a.substr(8)
	if not ReimaginedWorld.available(track): print("FAIL no reimagined world for ", track); quit(1); return
	road = TrackRoad.load_json(GamePaths.road_json(track))
	for s in road.count - 1:
		var m := (road.pos[s] + road.pos[s + 1]) * 0.5
		for g: Array in [[grid, CELL], [wide, 64.0]]:
			var c := Vector2i(floori(m.x / g[1]), floori(m.z / g[1]))
			for i in range(-1, 2): for j in range(-1, 2):
				var k := c + Vector2i(i, j)
				if not g[0].has(k): g[0][k] = PackedInt32Array()
				g[0][k].append(s)
	var dir := GamePaths.reimagined_dir(track); var world := ReimaginedWorld._json(dir + "/world.json")
	var lib := {}
	var props := ReimaginedWorld._glb(dir + "/props.glb")
	for mi: MeshInstance3D in props.find_children("*", "MeshInstance3D", true, false): lib[str(mi.name)] = mi.mesh.get_faces()
	props.free()
	var off_mid := 0.0; var off_joint := 0.0; var area := PackedFloat32Array(); area.resize(road.count); var tris := 0
	for z: String in world.zones:
		var glb := ReimaginedWorld._glb("%s/%s.glb" % [dir, z])
		for mi: MeshInstance3D in glb.find_children("*", "MeshInstance3D", true, false):
			var f := mi.mesh.get_faces(); var n := str(mi.name)
			if n.contains("water"): continue
			if not n.contains("corridor"):
				for i in range(0, f.size(), 3): _clip(f[i], f[i + 1], f[i + 2], n)
				tris += f.size() / 3
				continue
			for i in range(0, f.size(), 3):
				var c := (f[i] + f[i + 1] + f[i + 2]) / 3.0; var su := _between(c); var s := int(su.x); var u := su.y
				if s < 0: continue                                   # the straight pieces beyond both ends
				area[s] += absf((Vector2(f[i + 1].x - f[i].x, f[i + 1].z - f[i].z)).cross(Vector2(f[i + 2].x - f[i].x, f[i + 2].z - f[i].z))) * 0.5
				for p: Vector3 in [f[i], f[i + 1], f[i + 2], c]:
					var e := absf(p.y - road.height(s, Vector2(p.x, p.z)))
					if absf(u - 0.5) < 0.3: off_mid = maxf(off_mid, e)
					else: off_joint = maxf(off_joint, e)
		glb.free()
		var q := ReimaginedWorld._json("%s/%s.json" % [dir, z])
		for k: String in q.pieces:
			for shape: String in q.pieces[k]:
				var f: PackedVector3Array = lib[shape]; var r := 0.0
				for p in f: r = maxf(r, Vector2(p.x, p.z).length())
				for row: Array in q.pieces[k][shape]:
					var at := Vector3(row[0], row[1], row[2])
					if not _near(at, r * float(row[4])): continue
					var t := Transform3D(Basis(Vector3.UP, row[3]).scaled_local(Vector3(row[4], row[5], row[4])), at)
					for i in range(0, f.size(), 3): _clip(t * f[i], t * f[i + 1], t * f[i + 2], shape)
					tris += f.size() / 3
	_say(off_mid < 0.003, "road on the segment planes: off by %.1f mm at most inside a segment" % (off_mid * 1000.0))
	_say(off_joint < 0.07, "... %.0f mm at most at the nodes, where two planes meet at different heights (midway between them)" % (off_joint * 1000.0))
	var thin := INF; var sea := float(world.sea_level); var dry := INF
	for s in road.count - 1:
		var w := (road.barrier_l[s] + road.barrier_l[s + 1] + road.barrier_r[s] + road.barrier_r[s + 1]) * 0.5
		thin = minf(thin, area[s] / (w * Vector2(road.pos[s + 1].x - road.pos[s].x, road.pos[s + 1].z - road.pos[s].z).length()))
		for l: float in [-road.barrier_l[s], road.barrier_r[s]]: dry = minf(dry, (road.pos[s] + road.right[s] * l).y - sea)
	_say(thin > 0.97, "road from wall to wall: at least %.0f %% of the area between the walls in every segment" % (thin * 100.0))
	var names := low.keys(); names.sort_custom(func(a: String, b: String) -> bool: return low[a][0] < low[b][0])
	var worst: float = low[names[0]][0] if not names.is_empty() else INF
	_say(worst >= CLEAR, "nothing between the walls below %.1f m (%d triangles looked at); lowest: %s" % [CLEAR, tris, ", ".join(names.slice(0, 6).map(func(n: String) -> String: return "%s %.2f m at node %d" % [n, low[n][0], low[n][1]]))])
	var want := {}; var have := {}
	for i in road.prop_node.size():
		var n := road.prop_node[i]; var d := road.prop_pos[i] - road.pos[n]; var l := d.dot(Vector3(road.right[n].x, 0, road.right[n].z).normalized())
		if l > -road.barrier_l[n] - 0.5 and l < road.barrier_r[n] + 0.5: want[i] = true
	var banner := INF
	for h: Dictionary in world.hittables:
		if lib.has(h.shape): have[int(h.prop)] = true
		if h.shape == "banner": for p: Vector3 in lib[h.shape]: banner = minf(banner, p.y)
	_say(want.size() == have.size() and want.keys().all(func(i: int) -> bool: return have.has(i)), "hittable signs replaced: %d of %d; the banner over the road hangs at %.2f m" % [have.size(), want.size(), banner])
	_say(banner >= CLEAR, "... and that is high enough")
	_say(dry > 0.5, "sea below the road: %.2f m at the lowest place" % dry)
	var code := ReimaginedWorld.new().material("rb_corridor").shader.code          # its asphalt takes the shared road (docs/LIGHTING.md 1.11.8)
	_say(code.contains("ROUGHNESS = road_tag(") and code.contains("HEAD_MARK") and not code.contains("ROAD_OWN") and code.contains("#define ROAD_LIT"), "the asphalt has the shared road's tag, sheen and headlights")
	print("ALL PASS" if failed == 0 else "%d FAILED" % failed)
	quit(0 if failed == 0 else 1)

func _say(ok: bool, t: String) -> void:
	if not ok: failed += 1
	print("PASS " if ok else "FAIL ", t)

## The segment nearest to p among those in its neighbourhood, -1 if there is none.
func _seg(p: Vector3) -> int:
	var best := INF; var s := -1
	for k: int in wide.get(Vector2i(floori(p.x / 64.0), floori(p.z / 64.0)), PackedInt32Array()):
		var d := road._mid_dist2(k, Vector2(p.x, p.z))
		if d < best: best = d; s = k
	return s

## The segment whose two nodes' cross lines p lies between, and how far along it is (0 ... 1); (-1, 0) if there is none.
func _between(p: Vector3) -> Vector2:
	for s: int in grid.get(Vector2i(floori(p.x / CELL), floori(p.z / CELL)), PackedInt32Array()):
		var r0 := road.right[s]; var r1 := road.right[s + 1] if s + 2 < road.count else r0
		var d := road.pos[s + 1] - road.pos[s]; var t0 := Vector2(-r0.z, r0.x).normalized(); var t1 := Vector2(-r1.z, r1.x).normalized()
		if t0.dot(Vector2(d.x, d.z)) < 0.0: t0 = -t0; t1 = -t1
		var a := t0.dot(Vector2(p.x - road.pos[s].x, p.z - road.pos[s].z)); var b := t1.dot(Vector2(road.pos[s + 1].x - p.x, road.pos[s + 1].z - p.z))
		if a >= 0.0 and b >= 0.0 and absf(road.lateral(s, Vector2(p.x, p.z))) < 20.0: return Vector2(s, a / maxf(a + b, 1e-6))
	return Vector2(-1, 0)

func _near(p: Vector3, r: float) -> bool:
	var s := _seg(p)
	if s < 0: return false
	var a := road.pos[s]; var b := road.pos[mini(s + 1, road.count - 1)]
	return Geometry2D.get_closest_point_to_segment(Vector2(p.x, p.z), Vector2(a.x, a.z), Vector2(b.x, b.z)).distance_to(Vector2(p.x, p.z)) < 15.5 + r

## Cuts the triangle with the space over every segment it may touch (from node to node, wall to wall, up from FLOOR over
## the segment's plane) and keeps the lowest height of what is left.
func _clip(a: Vector3, b: Vector3, c: Vector3, what: String) -> void:
	var lo := a.min(b).min(c); var hi := a.max(b).max(c); var segs := {}
	if maxf(hi.x - lo.x, hi.z - lo.z) > 200.0: return                             # (far land: the grid would be all of the track)
	for i in range(floori(lo.x / CELL), floori(hi.x / CELL) + 1):
		for j in range(floori(lo.z / CELL), floori(hi.z / CELL) + 1):
			for s: int in grid.get(Vector2i(i, j), PackedInt32Array()): segs[s] = true
	for s: int in segs:
		var p := road.pos[s]; var q := road.pos[s + 1]; var pl := road.plane(s); var n := pl.normal if pl.normal.y > 0.0 else -pl.normal
		if hi.y < minf(p.y, q.y) - 3.0: continue
		var r0 := Vector3(road.right[s].x, 0, road.right[s].z).normalized(); var r1 := Vector3(road.right[s + 1].x, 0, road.right[s + 1].z).normalized()
		if s + 1 == road.count - 1: r1 = r0
		var wl := maxf(road.barrier_l[s], road.barrier_l[s + 1]); var wr := maxf(road.barrier_r[s], road.barrier_r[s + 1])
		var poly := PackedVector3Array([a, b, c])
		var cuts := [Plane(-Vector3.UP.cross(r0), p), Plane(Vector3.UP.cross(r1), q)]          # behind this node, beyond the next
		if (cuts[0] as Plane).distance_to(q) > 0.0: cuts = [Plane(Vector3.UP.cross(r0), p), Plane(-Vector3.UP.cross(r1), q)]
		var dl := ((q - r1 * wl) - (p - r0 * wl)); var dr := ((q + r1 * wr) - (p + r0 * wr))
		var nl := Vector3(dl.z, 0, -dl.x).normalized(); var nr := Vector3(dr.z, 0, -dr.x).normalized()
		cuts.append(Plane(nl if nl.dot(r0) < 0.0 else -nl, p - r0 * wl)); cuts.append(Plane(nr if nr.dot(r0) > 0.0 else -nr, p + r0 * wr))
		cuts.append(Plane(-n, p + Vector3(0, FLOOR, 0)))
		for k: Plane in cuts:
			poly = _cut(poly, k)
			if poly.is_empty(): break
		for v in poly:
			var h := v.y - road.height(s, Vector2(v.x, v.z))
			if not low.has(what) or h < low[what][0]: low[what] = [h, s]

static func _cut(poly: PackedVector3Array, k: Plane) -> PackedVector3Array:
	var out := PackedVector3Array()
	for i in poly.size():
		var a := poly[i]; var b := poly[(i + 1) % poly.size()]; var da := k.distance_to(a); var db := k.distance_to(b)
		if da <= 0.0: out.append(a)
		if (da < 0.0 and db > 0.0) or (da > 0.0 and db < 0.0): out.append(a.lerp(b, da / (da - db)))
	return out
