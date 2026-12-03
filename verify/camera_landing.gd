extends SceneTree
# The big AL1 jump (node 340, 67 m/s): per airborne / landing tick the cockpit camera offsets as main.gd computes
# them (landing shake -0.5 units while land_shake > 1). Formula copied from main.gd.
func _init() -> void:
	var car := CarModel.new()
	car.auto_reverse = false; car.steer_input = false; car.ramp_pedals = false
	car.load_pbs(JSON.parse_string(FileAccess.get_file_as_string("res://cars/DVIPER.json")))
	var road := TrackRoad.load_json("res://tracks/AL1/AL1_road.json")
	car.set_track(road)
	var s := road.start(340, 3.0)
	var fwd := Vector2(sin(s.heading), cos(s.heading))
	for w in 61:
		car.heading = s.heading; car.segment = s.segment; car.pos = s.pos + fwd * 3.0
		car.place_on_road(); car.vel = fwd * 67.0; car.yaw = 0.0; car.steer = 0.0; car.surface = 0
		if w < 60: car._tick(1.0, 0.0, 0.0)
	var u := CarModel.ANGLE_UNIT
	for t in 90:
		var look := 3 + int(car.v_long / 4.0)
		var ori := -road.heading[road.node(car.segment + look)]
		var he := wrapf((ori + car.heading) * 256.0 / TAU, -128.0, 128.0)
		car.steer = -clampf(he - (road.lateral(car.segment, car.pos) - 3.0) * 1.5, -27.0, 27.0)
		car._tick(1.0, 0.0, 0.0)
		var shake := 0.0
		if car.land_shake > 1: shake = -0.5
		elif car.surf_flag != 0 and absf(car.v_long) > 1.0: shake = (randi_range(0, 127) * 256 - 64) / 65536.0
		var dp := rad_to_deg(-(car.lean_pitch / 65536.0 + shake) * u - car.shake_pitch)
		var dr := rad_to_deg(-(car.lean_roll / 131072.0) * u - car.shake_roll)
		if car.air_ticks != 0 or car.land_shake > 0 or car.shake_pitch_n > 0:
			print("t %2d air %3d land %d shake %+.2f u  body pitch shake %+.3f deg  lean p %+.3f u -> cam dp %+.3f dr %+.3f deg" % [t, car.air_ticks, car.land_shake, shake, rad_to_deg(car.shake_pitch), car.lean_pitch / 65536.0, dp, dr])
	quit()
