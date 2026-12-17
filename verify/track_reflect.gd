extends SceneTree
## The reflection table (track_reflect.gd, tools/track_reflect.py) on AL1 against what is known to be there:
##   tunnel  - every node of the first tunnel run (node mode 4/7/9/12/13: 1596-1607) has a wall within TUNNEL_NEAR m on
##             both sides and a ceiling within TUNNEL_NEAR m
##   open    - nodes 464-476 (open valley floor): nothing within the table's range on either side, no ceiling
##   fence   - nodes 81-115 (the 2 m fence of chunks 20-28 on the right): the table's right wall is a fence at the
##             distance of the glb's fence mesh at that node (measured here from the mesh as Godot loads it, so the
##             axis turns of the Python builder are checked too), within FENCE_TOL m
## Needs tracks/AL1/AL1_reflect.json (python tools/track_reflect.py tracks AL1) and the imported AL1.glb.
##   "$GODOT" --headless --path . --script res://verify/track_reflect.gd
## Prints the values and PASS / FAIL; exit code 0 / 1.

const TUNNEL_NEAR := 15.0
const OPEN := Vector2i(464, 476)
const FENCE := Vector2i(81, 115)
const FENCE_TOL := 1.0

func _initialize() -> void:
	var road := TrackRoad.load_json("res://tracks/AL1/AL1_road.json")
	var tab := TrackReflect.load_track("res://tracks", "AL1")
	if road == null or tab == null:
		print("FAIL: AL1 road or reflect table missing"); quit(1); return
	var ok := true
	# tunnel
	var t0 := -1; var t1 := -1
	for i in road.count:
		if TrackModes.is_tunnel(road.mode[i]):
			if t0 < 0: t0 = i
			t1 = i
		elif t0 >= 0: break
	var worst := Vector3.ZERO      # largest left, right, up in the run (none = INF)
	for i in range(t0, t1 + 1):
		var l := tab.left_d[i] if tab.left_d[i] >= 0.0 else INF
		var r := tab.right_d[i] if tab.right_d[i] >= 0.0 else INF
		var u := tab.up_d[i] if tab.up_d[i] >= 0.0 else INF
		worst = Vector3(maxf(worst.x, l), maxf(worst.y, r), maxf(worst.z, u))
	var s := tab.at(float(t0 + t1) / 2.0)
	var tun_ok := t0 >= 0 and worst.x <= TUNNEL_NEAR and worst.y <= TUNNEL_NEAR and worst.z <= TUNNEL_NEAR
	print("tunnel nodes %d-%d: farthest L %.1f R %.1f up %.1f m (limit %.0f); middle: %s  %s" % [
		t0, t1, worst.x, worst.y, worst.z, TUNNEL_NEAR, TrackReflect.text(s), "ok" if tun_ok else "FAIL"])
	ok = ok and tun_ok
	# open
	var hits := 0
	for i in range(OPEN.x, OPEN.y + 1):
		if tab.left_d[i] >= 0.0 or tab.right_d[i] >= 0.0 or tab.up_d[i] >= 0.0: hits += 1
	s = tab.at(float(OPEN.x + OPEN.y) / 2.0)
	print("open nodes %d-%d: %d nodes with a surface within %.0f m; middle: %s  %s" % [
		OPEN.x, OPEN.y, hits, tab.max_side, TrackReflect.text(s), "ok" if hits == 0 else "FAIL"])
	ok = ok and hits == 0
	# fence
	var sc: PackedScene = load("res://tracks/AL1/AL1.glb")
	var model := sc.instantiate() as Node3D
	model.rotation.y = PI / 2.0                     # as main.gd
	root.add_child(model)
	var err := 0.0; var n := 0; var bad := 0
	for i in range(FENCE.x, FENCE.y + 1):
		@warning_ignore("integer_division")
		var c := i / 4
		var ms := model.find_children("terrain_chunk_%d_rightfence_*" % c, "MeshInstance3D", true, false)
		if ms.is_empty(): print("  node %d: no right fence mesh in chunk %d" % [i, c]); bad += 1; continue
		var a := road.pos[i]; var nrm := road.plane(i).normal
		var r := (road.right[i] - nrm * road.right[i].dot(nrm)).normalized()
		var fwd := r.cross(nrm)
		var sum := 0.0; var k := 0
		for mi: MeshInstance3D in ms:
			var g := _glob(mi)
			for v: Vector3 in mi.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
				var w := g * v
				if absf((w - a).dot(fwd)) < 0.5: sum += (w - a).dot(r); k += 1
		if k == 0: continue
		var want := sum / k
		var got := tab.right_d[i]
		var e := absf(got - want) if got >= 0.0 else INF
		if tab.right_k[i] != 2 or e > FENCE_TOL:
			bad += 1; print("  node %d: fence mesh at %.2f m, table %.1f m (%s)" % [i, want, got, TrackReflect.KIND_NAMES[tab.right_k[i]]])
		else: err = maxf(err, e)
		n += 1
		if i % 8 == 1: print("  node %d: fence mesh at %.2f m, table right %.1f m %s, %.1f m high" % [
			i, want, got, TrackReflect.KIND_NAMES[tab.right_k[i]], tab.right_h[i]])
	var f_ok := n > 0 and bad == 0
	print("fence nodes %d-%d: %d measured, %d off, largest error %.2f m (limit %.1f)  %s" % [
		FENCE.x, FENCE.y, n, bad, err, FENCE_TOL, "ok" if f_ok else "FAIL"])
	ok = ok and f_ok
	print("PASS" if ok else "FAIL")
	quit(0 if ok else 1)

## Global transform without the scene tree (the script runs in _initialize, before the tree is up).
func _glob(n: Node3D) -> Transform3D:
	var t := n.transform
	var q := n.get_parent()
	while q != null and q is Node3D:
		t = (q as Node3D).transform * t
		q = q.get_parent()
	return t
