extends SceneTree
# Heave of car_mesh.gd (visual only) around the AL1 jumps: the Viper at full throttle with full_drive.gd's driver,
# 60 drawn frames/s, the first 40 s. Per jump one line in the air (every 4th frame "clearance/h/wheel drop" in cm)
# and one after the touchdown (landing speed, then every 3rd frame for 1 s "h/pitch spring°"); h + = body up
# relative to the wheels. Prints only, no PASS / FAIL.  --car=DVIPER --track=AL1 --secs=40
func _init() -> void:
	var cn := "DVIPER"; var track := "AL1"; var secs := 40.0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--car="): cn = a.substr(6)
		if a.begins_with("--track="): track = a.substr(8)
		if a.begins_with("--secs="): secs = float(a.substr(7))
	var car := CarModel.new()
	car.steer_input = false
	car.start_in_gear = true
	car.load_pbs(JSON.parse_string(FileAccess.get_file_as_string("res://cars/%s.json" % cn)))
	var road := TrackRoad.load_json("res://tracks/%s/%s_road.json" % [track, track])
	car.set_track(road)
	var m := CarMesh.create(cn)
	var dt := 1.0 / 60.0
	var air_s := ""; var land_s := ""; var after := -1; var was_air := false; var n := 0
	for f in int(secs * 60.0):
		var look := 3 + int(car.v_long / 4.0)
		var ori := -road.heading[road.node(mini(car.segment + look, road.count - 1))]
		var he := wrapf((ori + car.heading) * 256.0 / TAU, -128.0, 128.0)
		var lat := road.lateral(car.segment, car.pos) - 2.0
		car.steer = -clampf(he - lat * 1.5, -27.0, 27.0)
		car.step(dt, 1.0, 0.0, 0.0)
		m.update(car, dt, null)
		var cl := car.render_clearance()
		var air := cl > CarMesh.AIR_EPS
		if air and not was_air: air_s = ""; n = 0
		if air:
			if n % 4 == 0: air_s += " %.1f/%.1f/%.1f" % [cl * 100.0, m.heave.x * 100.0, m.wheel_drop * 100.0]
			n += 1
		if was_air and not air:
			if n >= 6:
				print("%.2f s air %d frames:%s" % [f / 60.0, n, air_s])
				land_s = "  landing %.1f m/s:" % m.land_speed; after = 0
		was_air = air
		if after >= 0:
			if after % 3 == 0: land_s += " %.1f/%.2f" % [m.heave.x * 100.0, rad_to_deg(m.spring[0].x)]
			after += 1
			if after == 60 or (air and after > 1): print(land_s); after = -1
	m.free()
	quit()
