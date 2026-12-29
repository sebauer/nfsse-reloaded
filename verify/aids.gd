extends SceneTree
# Driving aids / handbrake run for emu/aids.py: --in=JSON {car, auto, rally, abs, tc, sched: [[ticks, throttle 0/1,
# brake 0/1 or 0..1 (analog), steering key (1 = right as in the game, -1 = left, 0 = none), handbrake 0/1, shift key
# 0 / 1 down / 2 up: levels, events through ShiftKeys], ...]} -> --out=TXT, one line per tick in the game's sign convention:
# v_long v_lat yaw rpm gear pedal brake slide_f slide_r front_flags rear_flags handbrake abs tc.
# Start in gear (as the emulator harness), flat ground, keyboard steering, pedals with the game's rates (analog values:
# the game's analog axis, CarModel.exe_analog_pedals, not Reloaded's direct analog input).
func _init() -> void:
	var src := ""; var dst := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--in="): src = a.substr(5)
		if a.begins_with("--out="): dst = a.substr(6)
	var cfg: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(src))
	var car := CarModel.new()
	car.start_in_gear = true
	car.auto_shift = cfg.auto
	car.mode_m = cfg.get("rally", false)
	car.abs_option = cfg.get("abs", false)
	car.tc_option = cfg.get("tc", false)
	car.load_pbs(JSON.parse_string(FileAccess.get_file_as_string(GamePaths.car_json(cfg.car))))
	car.steer_input = true; car.steer_analog = false
	car.exe_analog_pedals = true    # TEST ONLY: analog brake values take the game's analog axis 0x48a80 as in the EXE
	var keys := ShiftKeys.new()
	var out := ""
	for seg in cfg.sched:
		for i in int(seg[0]):
			car.handbrake = int(seg[4]) != 0
			car._tick(float(seg[1]), float(seg[2]), -float(seg[3]), keys.tick(int(seg[5]), car))   # Reloaded: positive = left
			out += "%.5f %.5f %.5f %d %d %d %d %.3f %.3f %d %d %d %d %d\n" % [car.v_long, car.v_lat, -car.yaw, car.rpm,
				car.gear, car.pedal_pos, car.brake_pos, car.slide_f, car.slide_r, car.front_flags, car.rear_flags,
				int(car.handbrake_on), int(car.abs_on), int(car.tc_on)]
	FileAccess.open(dst, FileAccess.WRITE).store_string(out)
	quit()
