extends SceneTree
# Flat-ground scenario for emu/scen.py: --in=JSON {auto, rally, rpm0, sched: [[ticks, throttle 0..255, brake 0..255,
# steer in game units (positive = right)], ...]} -> --out=TXT, one line per tick (columns: see emu/scen.py).
# Pedals without ramp and the steering angle set from outside, as the emulator writes +0x3b1 / +0x3b9 / +0x18.
func _init() -> void:
	var src := ""; var dst := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--in="): src = a.substr(5)
		if a.begins_with("--out="): dst = a.substr(6)
	var cfg: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(src))
	var car := CarModel.new()
	car.auto_shift = cfg.auto; car.mode_m = cfg.rally
	car.start_in_gear = true
	car.load_pbs(JSON.parse_string(FileAccess.get_file_as_string(GamePaths.car_json("DVIPER"))))
	car.steer_input = false; car.ramp_pedals = false
	if int(cfg.rpm0) > 0: car.rpm = int(cfg.rpm0)
	var out := ""
	for seg in cfg.sched:
		for i in int(seg[0]):
			car.steer = -float(seg[3])          # Reloaded's positive steering angle is left
			car._tick(seg[1] / 255.0, seg[2] / 255.0, 0.0)
			out += "%.5f %.5f %.5f %d %d %.5f %.5f %.5f %.5f %.5f %.5f\n" % [car.v_long, car.v_lat, car.yaw, car.rpm, car.gear, car.dbg.drive, car.accel_long, car.v_engine, car.lim_rear, car.lim_front, car.heading * 256.0 / TAU]
	FileAccess.open(dst, FileAccess.WRITE).store_string(out)
	quit()
