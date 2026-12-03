extends SceneTree
# Converter glb sprite vs. the EXE's sprite axes; and the knocked-over pose as main.gd draws it.
func _initialize() -> void:
	var road := TrackRoad.load_json("res://tracks/AL1/AL1_road.json")
	var sc: PackedScene = load("res://tracks/AL1/AL1.glb")
	var model := sc.instantiate() as Node3D
	model.rotation.y = PI / 2.0
	root.add_child(model)
	var re := RegEx.create_from_string("^prop_(\\d+)$")
	var stack: Array[Node] = [model]; var n := 0; var worst_dir := 0.0; var worst_pos := 0.0; var worst_flat := 0.0
	while not stack.is_empty():
		var nd: Node = stack.pop_back()
		stack.append_array(nd.get_children())
		var m := re.search(str(nd.name))
		if m == null or not (nd is MeshInstance3D): continue
		var i := int(m.get_string(1))
		if road.prop_type[i] == 1: continue
		var mi := nd as MeshInstance3D
		var arr: Array = mi.mesh.surface_get_arrays(0)
		var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var g := _glob(mi)
		var w: Array[Vector3] = []
		for v in vs: w.append(g * v)
		w.sort_custom(func(a: Vector3, b: Vector3) -> bool: return a.y < b.y)
		var foot := (w[0] + w[1]) / 2.0
		var edge := (w[1] - w[0]).normalized()
		var nn := road.node(road.prop_node[i])
		var a := -road.prop_rotation[i] * TAU / 256.0 + road.heading[nn]
		var W := Vector3(-cos(a), 0, sin(a))
		var p := road.prop_pos[i]
		worst_dir = maxf(worst_dir, 1.0 - absf(edge.dot(W)))
		worst_pos = maxf(worst_pos, foot.distance_to(p))
		# knocked pose
		var r := -road.prop_rotation[i]
		if r < -64: r += 128
		var b := (r + 64) * TAU / 256.0 + road.heading[nn]
		var fall := Vector3(-cos(b), 0.0, sin(b))
		var rot := Basis(Vector3.UP.cross(fall).normalized(), PI / 2.0)
		var k := Transform3D(rot, p - rot * p) * g
		for v in vs: worst_flat = maxf(worst_flat, absf((k * v).y - p.y))
		n += 1
		if n <= 3: print("prop %d foot %s p %s edge %s W %s fall %s" % [i, foot, p, edge, W, fall])
	print("bitmap props %d: worst 1-|edge.W| %.4f, worst foot-p %.3f m, worst flat |dy| %.3f m" % [n, worst_dir, worst_pos, worst_flat])
	quit()

func _glob(n: Node3D) -> Transform3D:
	var t := n.transform
	var q := n.get_parent()
	while q != null and q is Node3D:
		t = (q as Node3D).transform * t
		q = q.get_parent()
	return t
