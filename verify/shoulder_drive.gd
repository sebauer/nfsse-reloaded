extends SceneTree
# AL1 from node 150 at 3 m right; from node 210 on the driver steers onto the shoulder (12.5 m right).
# 100 / 180 km/h, throttle 0 / 128 / 255; prints (second, km/h, surface, lateral m, gear) per second.
# Same scenario as emu/shoulder.py --drive (the EXE).
func drive(car: CarModel, road: TrackRoad, v0: float, thr: float, lat_t: float, seg0: int, sw: int) -> String:
	car.reset()
	var s := road.start(seg0, 3.0)
	var fwd := Vector2(sin(s.heading), cos(s.heading))
	for w in 91:
		car.heading = s.heading; car.segment = s.segment; car.pos = s.pos + fwd * 3.0
		car.place_on_road(); car.vel = fwd * v0 / 3.6; car.yaw = 0.0; car.steer = 0.0; car.surface = 0
		if w < 90: car._tick(thr, 0.0, 0.0)
	var out := ""
	for i in 301:
		var look := 3 + int(car.v_long / 4.0)
		var ori := -road.heading[road.node(car.segment + look)]
		var he := wrapf((ori + car.heading) * 256.0 / TAU, -128.0, 128.0)
		var lt := lat_t if car.segment >= sw else 3.0
		var l := road.lateral(car.segment, car.pos) - lt
		car.steer = -clampf(he - l * 1.5, -27.0, 27.0)
		if i % 30 == 0: out += "(%d, %.1f, %d, %.2f, %d) " % [i / 30, car.v_long * 3.6, car.surface, road.lateral(car.segment, car.pos), car.gear]
		car._tick(thr, 0.0, 0.0)
	return out
func _init() -> void:
	var car := CarModel.new()
	car.steer_input = false; car.ramp_pedals = false
	car.start_in_gear = true
	car.load_pbs(JSON.parse_string(FileAccess.get_file_as_string("res://cars/DVIPER.json")))
	var road := TrackRoad.load_json("res://tracks/AL1/AL1_road.json")
	car.set_track(road)
	for v0 in [100.0, 180.0]:
		for thr in [0, 128, 255]:
			print(v0, " ", thr, " ", drive(car, road, v0, thr / 255.0, 12.5, 150, 210))
	quit()
