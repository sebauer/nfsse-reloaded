extends SceneTree
# Body lean for emu/lean.py: --in=JSON [[ticks, throttle 0..255, brake 0..255, steer in game units (positive =
# right)], ...] -> --out=TXT, per tick: v_long v_lat lean_roll lean_pitch (units 1/256 circle) accel_lat accel_long.
func _init() -> void:
	var src := ""; var dst := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--in="): src = a.substr(5)
		if a.begins_with("--out="): dst = a.substr(6)
	var sched: Array = JSON.parse_string(FileAccess.get_file_as_string(src))
	var car := CarModel.new()
	car.steer_input = false; car.ramp_pedals = false
	car.start_in_gear = true
	car.load_pbs(JSON.parse_string(FileAccess.get_file_as_string(GamePaths.car_json("DVIPER"))))
	var out := ""
	for seg in sched:
		for i in int(seg[0]):
			car.steer = -float(seg[3])          # Reloaded's positive steering angle is left
			car._tick(seg[1] / 255.0, seg[2] / 255.0, 0.0)
			out += "%.4f %.4f %.4f %.4f %.4f %.4f\n" % [car.v_long, car.v_lat, car.lean_roll / 65536.0, car.lean_pitch / 65536.0, car.accel_lat, car.accel_long]
	FileAccess.open(dst, FileAccess.WRITE).store_string(out)
	quit()
