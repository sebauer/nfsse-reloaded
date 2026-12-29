extends SceneTree
# Nitro scenario for emu/nitro.py: --in=JSON {auto, cheat, sched: [[ticks, throttle 0/1, brake 0/1, shift key 0 / 1 down /
# 2 up (levels, events through ShiftKeys), N + Shift held 0/1, B + R + W held 0/1], ...]} -> --out=TXT, one line per tick:
# v_long rpm gear clutch pedal v_engine slide_r rear_flags nitro. Race start (N, clutch open), flat ground, straight.
func _init() -> void:
	var src := ""; var dst := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--in="): src = a.substr(5)
		if a.begins_with("--out="): dst = a.substr(6)
	var cfg: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(src))
	var car := CarModel.new()
	car.auto_shift = cfg.auto
	car.nitro_cheat = cfg.cheat
	car.load_pbs(JSON.parse_string(FileAccess.get_file_as_string(GamePaths.car_json("DVIPER"))))
	car.steer_input = false
	var keys := ShiftKeys.new()
	var out := ""
	for seg in cfg.sched:
		for i in int(seg[0]):
			car.nitro_keys = int(seg[4]) != 0
			car.nitro_combo = int(seg[5]) != 0
			car._tick(float(seg[1]), float(seg[2]), 0.0, keys.tick(int(seg[3]), car))
			out += "%.5f %d %d %d %d %.5f %.3f %d %d\n" % [car.v_long, car.rpm, car.gear, int(car.clutch), car.pedal_pos,
				car.v_engine, car.slide_r, car.rear_flags, int(car.nitro)]
	FileAccess.open(dst, FileAccess.WRITE).store_string(out)
	quit()
