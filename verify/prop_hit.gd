extends SceneTree
# Prop hit: which AL1 props lie inside the barriers, and does a car placed on each one knock it over?
func _init() -> void:
	var car := CarModel.new()
	car.steer_input = false
	car.start_in_gear = true
	car.load_pbs(JSON.parse_string(FileAccess.get_file_as_string("res://cars/DVIPER.json")))
	var road := TrackRoad.load_json("res://tracks/AL1/AL1_road.json")
	car.set_track(road)
	var inside := 0; var hit := 0; var types := {}; var gate_off := 0
	for i in road.prop_node.size():
		var n := road.prop_node[i]
		var p := road.prop_pos[i]
		var lat := road.lateral(n, Vector2(p.x, p.z))
		var ok := lat > -road.barrier_l[n] and lat < road.barrier_r[n]
		if not ok: continue
		inside += 1
		car.reset()
		car.segment = n; car.pos = Vector2(p.x, p.z); car.heading = road.heading[n]; car.place_on_road()
		car.vel = Vector2.ZERO
		var before := car.prop_hits
		car._props()
		if car.prop_hits > before: hit += 1
		elif not car._outside_lanes(): gate_off += 1
		types[road.prop_type[i]] = types.get(road.prop_type[i], 0) + 1
		if inside <= 8: print("prop %d node %d type %d lat %.2f size %s verge %.1f/%.1f barrier %.1f/%.1f lanes %d/%d hit %s" % [i, n, road.prop_type[i], lat, road.prop_size[i], road.verge_l[n], road.verge_r[n], road.barrier_l[n], road.barrier_r[n], road.lanes_l[n], road.lanes_r[n], car.prop_hits > before])
	print("props %d, inside barriers %d (types %s), hit when placed %d, gate closed %d" % [road.prop_node.size(), inside, types, hit, gate_off])
	quit()
