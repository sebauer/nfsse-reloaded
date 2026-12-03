extends SceneTree
# Body pose vs road: wheel contact points (body frame x ±0.95, z ±1.3, y 0) against the road height under them,
# over a full AL1 drive. --fp / --fr flip the pitch / roll sign (to see that the signs are right: the error grows).
# --check: rms <= 0.03 m, deepest >= -0.40 m, highest <= 0.40 m (2026-12-03, a06d820: 0.024, -0.300, 0.359).
func _init() -> void:
	var car := CarModel.new()
	car.auto_reverse = false; car.steer_input = false
	car.load_pbs(JSON.parse_string(FileAccess.get_file_as_string("res://cars/DVIPER.json")))
	var road := TrackRoad.load_json("res://tracks/AL1/AL1_road.json")
	car.set_track(road)
	var sp := 1.0; var sr := 1.0
	for a in OS.get_cmdline_user_args():
		if a == "--fp": sp = -1.0
		if a == "--fr": sr = -1.0
	var sum := 0.0; var n := 0
	var worst_in := 0.0; var worst_out := 0.0; var wseg := 0; var oseg := 0
	for t in 30 * 900:
		var look := 3 + int(car.v_long / 4.0)
		var ori := -road.heading[road.node(mini(car.segment + look, road.count - 1))]
		var he := wrapf((ori + car.heading) * 256.0 / TAU, -128.0, 128.0)
		var lat := road.lateral(car.segment, car.pos) - 2.0
		car.steer = -clampf(he - lat * 1.5, -27.0, 27.0)
		car._tick(1.0, 0.0, 0.0)
		if car.air_ticks != 0 or car.height - car.road_height > 0.01: continue
		var b := Basis(Vector3.UP, car.heading) * Basis(Vector3.RIGHT, -sp * car.pitch) * Basis(Vector3.BACK, sr * car.roll)
		var o := Vector3(car.pos.x, car.height, car.pos.y)
		for z in [1.3, -1.3]:
			for x in [0.95, -0.95]:
				var w := o + b * Vector3(x, 0, z)
				var pl = road.plane(road.track_segment(car.segment, Vector2(w.x, w.z)))
				var rh: float = (pl.d - pl.normal.x * w.x - pl.normal.z * w.z) / pl.normal.y
				var e := w.y - rh
				sum += e * e; n += 1
				if e < worst_in: worst_in = e; wseg = car.segment
				if e > worst_out: worst_out = e; oseg = car.segment
		if car.segment >= road.count - 3: break
	print("rms %.3f " % sqrt(sum / n), "wheel contact vs road on the ground: deepest %.3f m (seg %d), highest %.3f m (seg %d)" % [worst_in, wseg, worst_out, oseg])
	if OS.get_cmdline_user_args().has("--check"):
		var ok := sqrt(sum / n) <= 0.03 and worst_in >= -0.40 and worst_out <= 0.40
		print("pose: %s (expect rms <= 0.03, deepest >= -0.40, highest <= 0.40)" % ("PASS" if ok else "FAIL"))
		quit(0 if ok else 1)
		return
	quit()
