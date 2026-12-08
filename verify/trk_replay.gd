extends SceneTree
# Track replay for emu/cmp_trk.py: start state and per-tick steering / throttle of an EXE run from --in=JSON;
# writes one line per tick to --out=TXT (columns: see emu/cmp_trk.py). With "closed": true Reloaded runs the
# same driver as emu/drive.py on its own state instead of replaying the EXE's steering.
func _init() -> void:
	var src := ""; var dst := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--in="): src = a.substr(5)
		if a.begins_with("--out="): dst = a.substr(6)
	var cfg: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(src))
	var car := CarModel.new()
	car.auto_shift = true; car.ramp_pedals = false; car.steer_input = false
	car.start_in_gear = true
	car.load_pbs(JSON.parse_string(FileAccess.get_file_as_string("res://cars/%s.json" % cfg.get("car", "DVIPER"))))
	var road := TrackRoad.load_json("res://tracks/%s/%s_road.json" % [cfg.track, cfg.track])
	car.set_track(road)
	# start: TRI x -> Reloaded -x, orientation -> -heading
	car.pos = Vector2(-float(cfg.x), float(cfg.z)); car.heading = -float(cfg.head) * TAU / 256.0
	car.segment = int(cfg.seg)
	if float(cfg.v) != 0.0: car.set_speed(float(cfg.v))
	car.place_on_road()
	car.pitch_g = 0.0; car.roll_g = 0.0
	var out := ""
	var steer: Array = cfg.steer; var th: Array = cfg.th
	var closed_loop: bool = cfg.get("closed", false)
	var lane: float = cfg.get("lane", 2.0)
	for i in steer.size():
		if closed_loop:
			# the same driver as drive.py, on Reloaded's own state (game units: positive = right)
			var look := 3 + int(car.v_long / 4.0)
			var ori := -road.heading[road.node(mini(car.segment + look, road.count - 1))]
			var he := wrapf((ori - (-car.heading)) * 256.0 / TAU, -128.0, 128.0)
			var lat := road.lateral(car.segment, car.pos) - lane
			car.steer = -clampf(he * 1.0 - lat * 1.5, -27.0, 27.0)
			car.steer = -float(int(-car.steer * 65536.0)) / 65536.0
		else:
			car.steer = -float(steer[i])
		car._tick(float(th[i]) / 255.0, 0.0, 0.0)
		var tp := TrackRoad.tri_pos(car.pos)
		out += "%.5f %.5f %.5f %.5f %.5f %.5f %.5f %.5f %d %.5f %d %d %d %.5f %.5f %d %.5f %d %.5f\n" % [car.v_long, car.v_lat, tp.x, tp.y, car.height, car.vy,
			car.pitch_g, car.roll_g, car.segment, car.slope_acc, car.gear, car.rpm, car.air_ticks, -car.heading * 256.0 / TAU, car.road_height,
			1 if car.landed else 0, car.landing, car.surface, car.road_offset]
	FileAccess.open(dst, FileAccess.WRITE).store_string(out)
	quit()
