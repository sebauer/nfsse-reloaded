extends SceneTree
# Sound run for emu/sound.py: --in=JSON {rpm0, sched: [[ticks, throttle 0..255, brake 0..255, steer in game
# units (positive = right)], ...]} -> --out=TXT, one JSON object per tick: rpm, gear, pedal (+0x3b1 as the tick
# leaves it), sf / sr (slide amounts), ev ([slot, channel] of the one-shots 32..37 started this tick),
# ch ({channel: [slot, vol, pitch, pan]} of the active channels). Cockpit view, effects volume 127.
var car: CarModel
var snd: CarSound
func _initialize() -> void:
	var src := ""; var dst := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--in="): src = a.substr(5)
		if a.begins_with("--out="): dst = a.substr(6)
	var cfg: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(src))
	car = CarModel.new()
	car.load_pbs(JSON.parse_string(FileAccess.get_file_as_string("res://cars/DVIPER.json")))
	car.steer_input = false; car.auto_reverse = false; car.ramp_pedals = false
	snd = CarSound.new()
	root.add_child(snd)
	snd.attach(car)
	var err := snd.load_car("DVIPER")
	if err != "":
		print("ERROR: ", err)
		quit(1)
		return
	snd.in_car = true; snd.fx_volume = 127
	if int(cfg.rpm0) > 0: car.rpm = int(cfg.rpm0)
	var re := RegEx.create_from_string("^slot (\\d+) ch (\\d+)")
	var out := ""
	for seg in cfg.sched:
		for i in int(seg[0]):
			car.steer = -float(seg[3])
			car._tick(seg[1] / 255.0, seg[2] / 255.0, 0.0)      # emits `ticked`: one sound pass
			var ev := []
			for e in snd.last_events:
				var m := re.search(e)
				if m != null and int(m.get_string(1)) >= 0x20 and int(m.get_string(1)) < 0x26:
					ev.append([int(m.get_string(1)), int(m.get_string(2))])
			var ch := {}
			for k: int in snd.channels:
				var c: CarSound.Channel = snd.channels[k]
				if c.active(): ch[str(k)] = [c.slot, c.vol, c.pitch, c.pan]
			out += JSON.stringify({"rpm": car.rpm, "gear": car.gear, "pedal": car.sound_pedal, "sf": car.slide_f,
				"sr": car.slide_r, "ev": ev, "ch": ch}) + "\n"
	FileAccess.open(dst, FileAccess.WRITE).store_string(out)
	quit()
