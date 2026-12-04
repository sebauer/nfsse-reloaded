extends SceneTree
# Wall hit at an angle: across speed, crash trigger, shake values, heading snap.
func _init() -> void:
	var car := CarModel.new()
	car.steer_input = false
	car.start_in_gear = true
	car.load_pbs(JSON.parse_string(FileAccess.get_file_as_string("res://cars/DVIPER.json")))
	var road := TrackRoad.load_json("res://tracks/AL1/AL1_road.json")
	car.set_track(road)
	for cfg in [[50.0, 40.0], [30.0, 15.0], [20.0, 30.0]]:
		car.reset()
		var deg: float = cfg[1]
		car.heading = road.heading[road.node(car.segment)] - deg_to_rad(deg)    # towards the right
		car.set_speed(cfg[0])
		var first := true
		for t in 90:
			car._tick(1.0, 0.0, 0.0)
			if car.wall_side != 0 and first:
				first = false
				print("v %.0f angle %.0f: tick %d crash %s spins %d shake roll %.1f pitch %.1f n %d/%d drawn %.2f/%.2f deg wall_crash %.1f" % [cfg[0], deg, t, car.wall_spin, car.wall_spins, car.shake_roll_amp, car.shake_pitch_amp, car.shake_roll_n, car.shake_pitch_n, rad_to_deg(car.shake_roll), rad_to_deg(car.shake_pitch), car.wall_crash])
		print("  after 3 s: spins %d hits %d v %.1f shake n %d/%d" % [car.wall_spins, car.wall_hits, car.v_long, car.shake_roll_n, car.shake_pitch_n])
	quit()
