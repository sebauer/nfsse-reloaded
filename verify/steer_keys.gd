extends SceneTree
# Keyboard steering run for emu/drive_keys.py: --in=JSON {sched: [[throttle 0..255, brake 0..255, key], ...]}
# (key 1 = right, -1 = left, 0 = none, as in the game) -> --out=TXT, one line per tick in the game's sign
# convention: v_long v_lat yaw steer slide_f slide_r front_flags rear_flags.
# Pedals without ramp, as the emulator writes +0x3b1 / +0x3b9 directly. Optional: "car" (default DVIPER); a fourth
# row value sets the steering angle +0x18 directly (game units, positive = right) instead of the key (emu/grip.py).
func _init() -> void:
	var src := ""; var dst := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--in="): src = a.substr(5)
		if a.begins_with("--out="): dst = a.substr(6)
	var cfg: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(src))
	var car := CarModel.new()
	car.start_in_gear = true
	car.load_pbs(JSON.parse_string(FileAccess.get_file_as_string("res://cars/%s.json" % cfg.get("car", "DVIPER"))))
	car.ramp_pedals = false; car.steer_input = true; car.steer_analog = false
	var out := ""
	for row in cfg.sched:
		car.steer_input = row.size() < 4
		if row.size() >= 4: car.steer = -float(row[3])
		car._tick(float(row[0]) / 255.0, float(row[1]) / 255.0, -float(row[2]))   # Reloaded: positive = left
		out += "%.5f %.5f %.5f %.5f %.5f %.5f %d %d\n" % [car.v_long, car.v_lat, -car.yaw, -car.steer, car.slide_f, car.slide_r, car.front_flags, car.rear_flags]
	FileAccess.open(dst, FileAccess.WRITE).store_string(out)
	quit()
