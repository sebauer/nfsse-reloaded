extends SceneTree
# Car placed on every 4th AL1 node: steepest downhill / uphill pitch (sign check of pitch; seg 334 printed).
func _init() -> void:
	var car := CarModel.new()
	car.start_in_gear = true
	car.load_pbs(JSON.parse_string(FileAccess.get_file_as_string("res://cars/DVIPER.json")))
	var road := TrackRoad.load_json("res://tracks/AL1/AL1_road.json")
	car.set_track(road)
	var lo := 0.0; var ls := 0; var hi := 0.0; var hs := 0
	for seg in range(0, road.count - 1, 4):
		var n := road.node(seg); var s := road.start(n, road.verge_r[n] * 0.5)
		car.heading = s.heading; car.segment = n; car.pos = s.pos; car.place_on_road()
		if seg == 334: print("334 pitch deg ", rad_to_deg(car.pitch), " roll ", rad_to_deg(car.roll))
		if car.pitch < lo: lo = car.pitch; ls = seg
		if car.pitch > hi: hi = car.pitch; hs = seg
	print("most downhill seg %d %.1f deg, uphill seg %d %.1f deg" % [ls, rad_to_deg(lo), hs, rad_to_deg(hi)])
	quit()
