extends SceneTree
# Shoulder test (AL1 node 208): car placed on node SEG at an offset (positive right) with speed v0, gear warmed up, straight ahead.
# Prints (second, km/h, surface, lateral m, gear) per second; compare with emu/shoulder.py (the EXE).
func scen(car: CarModel, road: TrackRoad, v0: float, thr: float, off: float, seg: int) -> String:
	car.reset()
	var s := road.start(seg, off)
	var fwd := Vector2(sin(s.heading), cos(s.heading))
	for w in 91:
		car.heading = s.heading; car.segment = s.segment; car.pos = s.pos + fwd * 3.0
		car.place_on_road(); car.vel = fwd * v0 / 3.6; car.yaw = 0.0; car.steer = 0.0
		car.surface = 0
		if w < 90: car._tick(thr, 0.0, 0.0)
	var out := ""
	for i in 151:
		if i % 30 == 0: out += "(%d, %.1f, %d, %.2f, %d) " % [i / 30, car.v_long * 3.6, car.surface, road.lateral(car.segment, car.pos), car.gear]
		car._tick(thr, 0.0, 0.0)
	return out
func _init() -> void:
	var car := CarModel.new()
	car.auto_reverse = false; car.steer_input = false; car.ramp_pedals = false
	car.load_pbs(JSON.parse_string(FileAccess.get_file_as_string("res://cars/DVIPER.json")))
	var road := TrackRoad.load_json("res://tracks/AL1/AL1_road.json")
	car.set_track(road)
	for v0 in [100.0, 180.0]:
		for thr in [0.0, 1.0]:
			for o in [[3.0, "road"], [12.5, "shoulder"]]:
				print(v0, " thr ", thr, " ", o[1], " ", scen(car, road, v0, thr, o[0], 208))
	quit()
