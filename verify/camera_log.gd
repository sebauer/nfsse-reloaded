extends SceneTree
# AL1 drive (4 minutes) with the full_drive.gd driver (lateral target switching onto the shoulder), logs the cockpit camera offsets
# as main.gd computes them (degrees), with statistics per situation: road / shoulder / wall / landing.
# The formula is a copy of main.gd (cockpit lean + shake): keep it in step when main.gd changes.
func _init() -> void:
	var car := CarModel.new()
	car.auto_reverse = false; car.steer_input = false
	car.load_pbs(JSON.parse_string(FileAccess.get_file_as_string("res://cars/DVIPER.json")))
	var road := TrackRoad.load_json("res://tracks/AL1/AL1_road.json")
	car.set_track(road)
	var st := {}
	var u := CarModel.ANGLE_UNIT
	for t in 30 * 120:
		var lat_t := 12.5 if (t / 300) % 2 == 1 else 2.0
		var look := 3 + int(car.v_long / 4.0)
		var ori := -road.heading[road.node(mini(car.segment + look, road.count - 1))]
		var he := wrapf((ori + car.heading) * 256.0 / TAU, -128.0, 128.0)
		var lat := road.lateral(car.segment, car.pos) - lat_t
		car.steer = -clampf(he - lat * 1.5, -27.0, 27.0)
		car._tick(1.0, 0.0, 0.0)
		var shake := 0.0
		if car.land_shake > 1: shake = -0.5
		elif car.surf_flag != 0 and absf(car.v_long) > 1.0: shake = (randi_range(0, 127) * 256 - 64) / 65536.0
		var dp := rad_to_deg(-(car.lean_pitch / 65536.0 + shake) * u - car.shake_pitch)
		var dr := rad_to_deg(-(car.lean_roll / 131072.0) * u - car.shake_roll)
		var k := "landing" if car.land_shake > 1 else ("wall" if car.shake_roll_n > 0 and car.wall_hits > 0 and absf(car.shake_roll) > 0.0 else ("shoulder" if car.surf_flag != 0 else "road"))
		if not st.has(k): st[k] = [0, 0.0, 0.0, 0.0, 0.0, 1e9, -1e9]
		var a: Array = st[k]
		a[0] += 1; a[1] += absf(dp); a[2] += absf(dr); a[3] = maxf(a[3], absf(dp)); a[4] = maxf(a[4], absf(dr))
		a[5] = minf(a[5], dp); a[6] = maxf(a[6], dp)
		if t % 150 == 0 or k == "landing":
			print("t %4d seg %4d v %5.1f %-8s lean p %+.3f r %+.3f u  shake %+.3f u  body shake p %+.3f r %+.3f deg  -> cam dp %+.3f dr %+.3f deg" % [t, car.segment, car.v_long * 3.6, k, car.lean_pitch / 65536.0, car.lean_roll / 65536.0, shake, rad_to_deg(car.shake_pitch), rad_to_deg(car.shake_roll), dp, dr])
		if car.segment >= road.count - 3: break
	for k in st:
		var a: Array = st[k]
		print("%-8s ticks %5d  mean |dp| %.3f deg  max |dp| %.3f  dp range %+.3f..%+.3f  mean |dr| %.3f  max |dr| %.3f" % [k, a[0], a[1] / a[0], a[3], a[5], a[6], a[2] / a[0], a[4]])
	quit()
