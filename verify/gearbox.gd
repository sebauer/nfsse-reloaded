extends SceneTree
# Gearbox scenario for emu/gearbox.py: --in=JSON {auto, sched: [[ticks, throttle 0/1, brake 0/1, shift key 0 none /
# 1 down / 2 up], ...]} -> --out=TXT, one line per tick: v_long rpm gear clutch pedal. The car starts like a race
# (N, clutch open), pedals with the game's key rates, steering held straight. The key levels reach the car as events
# through the game's rule (ShiftKeys, 0x48714).
func _init() -> void:
	var src := ""; var dst := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--in="): src = a.substr(5)
		if a.begins_with("--out="): dst = a.substr(6)
	var cfg: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(src))
	var car := CarModel.new()
	car.auto_shift = cfg.auto
	car.load_pbs(JSON.parse_string(FileAccess.get_file_as_string(GamePaths.car_json("DVIPER"))))
	car.steer_input = false
	var keys := ShiftKeys.new()
	var out := ""
	for seg in cfg.sched:
		for i in int(seg[0]):
			car._tick(float(seg[1]), float(seg[2]), 0.0, keys.tick(int(seg[3]), car))
			out += "%.5f %d %d %d %d\n" % [car.v_long, car.rpm, car.gear, int(car.clutch), car.pedal_pos]
	FileAccess.open(dst, FileAccess.WRITE).store_string(out)
	quit()
