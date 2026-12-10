extends SceneTree
# The opponent's 3D engine / wind / tyre sounds (opponent_sound.gd), headless (no mixer: values only, nothing heard).
# 1. Every racer car (CarSound.AI_HORN_BANK) loads its bank and the collision bank (engine slots 1 / 2, wind 41, tyres
#    38 / 40 / 42 / 43) and, driven on AL1 (full throttle, lift, hard steering at 60 game units), plays both engine loops with the
#    crossfade (on louder on throttle, off louder lifted) and squeals at least once.
# 2. With main.gd args (`-- --track=AL1 --opponent=DVIPER [--cam=0]`): after 90 drawn frames the opponent's engine
#    voices run (without a track: silent, the opponent stands hidden), and the root viewport's listener is main.gd's camera with Doppler tracking (the mirror's SubViewport
#    is no listener).
#   Godot --headless --path . -s res://verify/opponent_sound.gd -- --track=AL1 --opponent=DVIPER --cam=0
var main: Node
var f := 0
var ok := true

func _initialize() -> void:
	for id: String in CarSound.AI_HORN_BANK:
		ok = _car(id) and ok
	if "--opponent=" in " ".join(OS.get_cmdline_user_args()):
		var sc: PackedScene = load(ProjectSettings.get_setting("application/run/main_scene"))
		main = sc.instantiate()
		root.add_child(main)
	else:
		_end()

func _car(id: String) -> bool:
	var car := CarModel.new(); car.start_in_gear = true; car.steer_input = false
	car.load_pbs(JSON.parse_string(FileAccess.get_file_as_string("res://cars/%s.json" % id)))
	var road := TrackRoad.load_json("res://tracks/AL1/AL1_road.json")
	car.set_track(road)
	var s := OpponentSound.new(); root.add_child(s); s.car = car
	var err := s.load_car(id)
	var miss := []
	for k in [1, 2, 38, 40, 41, 42, 43]:
		if not s.slots.has(k): miss.append(k)
	var on_thr := false; var off_lift := false; var squeal := false; var pmax := 0
	for t in 600:
		var thr := 1.0 if t < 300 or t >= 360 else 0.0
		var steer := 0.0
		if t >= 450:
			steer = 60.0
		else:
			var look := 3 + int(car.v_long / 4.0)
			var ori := -road.heading[road.node(mini(car.segment + look, road.count - 1))]
			var he := wrapf((ori + car.heading) * 256.0 / TAU, -128.0, 128.0)
			steer = -clampf(he - (road.lateral(car.segment, car.pos) - 2.0) * 1.5, -27.0, 27.0)
		car.steer = steer
		car._tick(thr, 0.0, 0.0)
		s.tick(127)
		pmax = maxi(pmax, s.engine_on.pitch)
		if t == 290: on_thr = s.engine_on.vol > s.engine_off.vol and s.engine_on.slot == 1 and s.engine_off.slot == 2
		if t == 350: off_lift = s.engine_off.vol > s.engine_on.vol
		if s.front.slot > 0 or s.rear.slot > 0: squeal = true
	var good := err == "" and miss.is_empty() and on_thr and off_lift and squeal and pmax > 40
	print("%s %s: load '%s' missing %s, throttle on>off %s, lifted off>on %s, squeal %s, max pitch %d" % [
		"PASS" if good else "FAIL", id, err, miss, on_thr, off_lift, squeal, pmax])
	s.queue_free()
	return good

func _process(_d: float) -> bool:
	if main == null: return false
	f += 1
	if f < 90: return false
	var op: Opponent = main.get("opponent")
	var cam: Camera3D = main.get("cam")
	var mvp: SubViewport = main.get("mirror_vp")
	var st := op.sound.state() if op != null and op.sound != null else {}
	# on the test ground (no --track) the opponent is hidden and stands: silent
	var sounding: bool = st.has("engine_on") and st.has("engine_off") if op != null and op.road != null else st.is_empty()
	var good: bool = op != null and sounding \
			and root.get_camera_3d() == cam and cam.doppler_tracking == Camera3D.DOPPLER_TRACKING_IDLE_STEP \
			and not mvp.audio_listener_enable_3d and root.is_audio_listener_3d()
	print("%s main: road %s, cam mode %d, opponent sound %s, listener = cam %s, doppler %d, mirror listener %s" % [
		"PASS" if good else "FAIL", op != null and op.road != null, main.get("cam_mode"), st, root.get_camera_3d() == cam, cam.doppler_tracking,
		mvp.audio_listener_enable_3d])
	ok = good and ok
	_end()
	return true

func _end() -> void:
	print("opponent_sound: PASS" if ok else "opponent_sound: FAIL")
	quit(0 if ok else 1)
