extends SceneTree
# Chase camera between physics ticks (main.gd chase_pose, called directly, so the check cannot drift from main.gd):
# AL1 with the full_drive.gd driver, drawn at a simulated 144 fps (car.step per frame), chase far (mode 3).
#  a) view pitch smooth: mean |second difference| per frame below PITCH_D2_MAX (tick values gave 0.069°,
#     interpolated ~0.003°; the tick-value formula is printed for comparison, not checked).
#  b) game formula: with look back 0 and pan 0 chase_pose equals the EXE formula (inline copy below, interpolated
#     inputs) to 1e-5.
#  c) look back fully on: the camera is rigid in the car frame (pitch / roll interpolated, no body shake): offset's
#     height above the car (2.8 m) ± 1 cm and the view's angle to the car < 0.01° over the whole drive; printed at
#     the steepest uphill and downhill nodes. Before the wall clamp (main.gd only moves it across the road).
# --check: PASS / FAIL, exit 1 on a FAIL. --fps=N (default 144).
const Main = preload("res://src/main.gd")
const PITCH_D2_MAX := 0.01      # degrees per frame
func _init() -> void:
	var fps := 144.0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--fps="): fps = float(a.substr(6))
	var car := CarModel.new()
	car.steer_input = false
	car.start_in_gear = true
	car.load_pbs(JSON.parse_string(FileAccess.get_file_as_string("res://cars/DVIPER.json")))
	var road := TrackRoad.load_json("res://tracks/AL1/AL1_road.json")
	car.set_track(road)
	var off: Vector3 = Main.GAME_CAMS[3][1]
	var dt := 1.0 / fps
	var cam_heading := car.heading
	var vp: Array[float] = []; var vp_tick: Array[float] = []
	var exe_err := 0.0
	var h_min := 1e9; var h_max := -1e9; var ang_max := 0.0; var d_err := 0.0; var h_body_min := 1e9
	var up_best := [-1e9, 0.0, 0]; var dn_best := [1e9, 0.0, 0]     # [road slope, height above car, segment]
	var frames := 0
	for f in int(fps * 400):
		var look := 3 + int(car.v_long / 4.0)
		var ori := -road.heading[road.node(mini(car.segment + look, road.count - 1))]
		var he := wrapf((ori + car.heading) * 256.0 / TAU, -128.0, 128.0)
		var lat := road.lateral(car.segment, car.pos) - 2.0
		car.steer = -clampf(he - lat * 1.5, -27.0, 27.0)
		car.step(dt, 1.0, 0.0, 0.0)
		frames += 1
		var rp := car.render_pos(); var rh := car.render_heading()
		var origin := Vector3(rp.x, car.render_height(), rp.y)
		cam_heading = lerp_angle(cam_heading, rh, 1.0 - pow(1.0 - Main.GAME_CAM_EASE, dt * Main.GAME_CAM_RATE))
		var fwd := Main.chase_pose(car, road, origin, off, cam_heading, rh, 0.0, 0.0)
		vp.append(asin(clampf(-fwd.basis.z.normalized().y, -1.0, 1.0)))
		# the game formula with interpolated inputs (copy of the EXE reading; reference for b)
		var cp := 0.0 if car.crashed else car.render_pitch()
		var tilt := Basis(Vector3(0, 0, 1), 0.0 if car.crashed else car.render_roll())
		var yaw := Basis(Vector3.UP, cam_heading)
		var p := origin + yaw * Basis(Vector3.RIGHT, -cp) * tilt * off
		var sg := car.segment
		if road.along(sg, rp) < 0.0 and sg > 0: sg -= 1
		var n0 := road.node(sg); var n1 := road.node(sg + 1)
		var len := maxf(Vector2(road.pos[n1].x - road.pos[n0].x, road.pos[n1].z - road.pos[n0].z).length(), 0.01)
		var sl := lerpf(road.slope[n0], road.slope[n1], clampf(road.along(sg, rp) / len, 0.0, 1.0))
		p.y += 0.5 * sin(sl * (0.75 if sl > 0.0 else 1.5)) * off.z
		var vb := yaw * Basis(Vector3.RIGHT, -cp * Main.GAME_CAM_PITCH_SCALE) * tilt * Basis(Vector3.UP, PI)
		exe_err = maxf(exe_err, maxf((p - fwd.origin).length(), (vb.z - fwd.basis.z).length() + (vb.y - fwd.basis.y).length()))
		# the old main.gd: tick pitch (view pitch only, for the printout)
		vp_tick.append(asin(clampf(-(yaw * Basis(Vector3.RIGHT, -(0.0 if car.crashed else car.pitch) * Main.GAME_CAM_PITCH_SCALE) \
				* Basis(Vector3(0, 0, 1), 0.0 if car.crashed else car.roll) * Basis(Vector3.UP, PI)).z.y, -1.0, 1.0)))
		# look back fully on: rigid in the car frame
		var bk := Main.chase_pose(car, road, origin, off, cam_heading, rh, 0.0, 1.0)
		var frame := Basis(Vector3.UP, rh) * Basis(Vector3.RIGHT, -cp) * tilt
		var rel := frame.inverse() * (bk.origin - origin)
		h_min = minf(h_min, rel.y); h_max = maxf(h_max, rel.y)
		d_err = maxf(d_err, (rel - Vector3(-off.x, off.y, -off.z)).length())
		var q := (frame.inverse() * bk.basis).get_rotation_quaternion()
		ang_max = maxf(ang_max, rad_to_deg(Quaternion.IDENTITY.angle_to(q)))
		h_body_min = minf(h_body_min, (car.render_basis(rh).inverse() * (bk.origin - origin)).y)
		var ns: float = road.slope[road.node(car.segment)]
		if ns > up_best[0]: up_best = [ns, rel.y, car.segment]
		if ns < dn_best[0]: dn_best = [ns, rel.y, car.segment]
		if car.segment >= road.count - 3: break
	var d2 := func(a: Array[float]) -> float:
		var s := 0.0
		for i in range(1, a.size() - 1): s += absf(a[i + 1] - 2.0 * a[i] + a[i - 1])
		return rad_to_deg(s / maxf(a.size() - 2, 1))
	var jit: float = d2.call(vp); var jit_tick: float = d2.call(vp_tick)
	print("camera_jitter: %d frames at %d fps, segment %d/%d" % [frames, int(fps), car.segment, road.count - 1])
	print("  view pitch mean |d2| %.4f deg/frame (tick values, the old formula: %.4f)" % [jit, jit_tick])
	print("  look back 0, pan 0 vs the game formula: max difference %.7f" % exe_err)
	print("  look back: height above the car %.4f ... %.4f m (offset %.2f), position error %.6f m, view angle to the car max %.6f deg; above the drawn body (with shake) min %.3f m" % [h_min, h_max, off.y, d_err, ang_max, h_body_min])
	print("  steepest uphill node: slope %+.3f rad, seg %d, height %.4f m; steepest downhill: slope %+.3f rad, seg %d, height %.4f m" % [up_best[0], up_best[2], up_best[1], dn_best[0], dn_best[2], dn_best[1]])
	if OS.get_cmdline_user_args().has("--check"):
		var ok_a := jit < PITCH_D2_MAX
		var ok_b := exe_err < 1e-5
		var ok_c := h_min >= off.y - 0.01 and h_max <= off.y + 0.01 and d_err < 0.01 and ang_max < 0.01
		var ok := ok_a and ok_b and ok_c and car.segment >= road.count - 3
		print("camera_jitter: %s (pitch d2 %s, game formula %s, look back rigid %s)" % ["PASS" if ok else "FAIL",
				"ok" if ok_a else "FAIL", "ok" if ok_b else "FAIL", "ok" if ok_c else "FAIL"])
		quit(0 if ok else 1)
		return
	quit()
