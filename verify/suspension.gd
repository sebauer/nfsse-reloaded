extends SceneTree
# Suspension pseudo-sim of car_mesh.gd (visual only): per car a scripted drive (accelerate, brake, release, left turn,
# straight) at 60 drawn frames/s; every 10th frame "target pitch/drawn pitch|target roll/drawn roll" in degrees
# (drawn = spring output after the travel limit). Prints only, no PASS / FAIL.
func _init() -> void:
	for cn in ["DVIPER", "P911", "LDIABL"]:
		var car := CarModel.new()
		car.start_in_gear = true
		car.load_pbs(JSON.parse_string(FileAccess.get_file_as_string("res://cars/%s.json" % cn)))
		var m := CarMesh.create(cn)
		var dt := 1.0 / 60.0
		var s := ""
		var phases := [[180, 1.0, 0.0, 0.0, "acc"], [90, 0.0, 1.0, 0.0, "brake"], [60, 0.0, 0.0, 0.0, "release"], [120, 0.6, 0.0, 1.0, "corner"], [60, 0.6, 0.0, 0.0, "straight"]]
		for ph in phases:
			s = cn + " " + str(ph[4]) + ":"
			for i in int(ph[0]):
				car.step(dt, ph[1], ph[2], ph[3])
				m.update(car, dt, null)
				if i % 10 == 9:
					var t := Vector2(car.lean_pitch / 65536.0 * CarModel.ANGLE_UNIT, -(car.lean_roll - car.lean_roll / 4) / 65536.0 * CarModel.ANGLE_UNIT)
					s += " %.2f/%.2f|%.2f/%.2f" % [rad_to_deg(t.x), rad_to_deg(m.spring[0].x), rad_to_deg(t.y), rad_to_deg(m.spring[0].y)]
			print(s)
		m.free()
	quit()
