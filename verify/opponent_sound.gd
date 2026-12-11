extends SceneTree
# The opponent's 3D engine / wind / tyre / crash sounds (opponent_sound.gd), headless (no mixer: values only, nothing heard).
# 1. Every racer car (CarSound.AI_HORN_BANK) loads its bank and the collision bank (engine slots 1 / 2, wind 41, tyres
#    38 / 40 / 42 / 43) and, driven on AL1 (full throttle, lift, hard steering at 60 game units), plays both engine loops with the
#    crossfade (on louder on throttle, off louder lifted) and squeals at least once.
#    Then the crash sounds and the squeal level (_crash, 3. below).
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
	ok = _crash() and ok
	if "--opponent=" in " ".join(OS.get_cmdline_user_args()):
		var sc: PackedScene = load(ProjectSettings.get_setting("application/run/main_scene"))
		main = sc.instantiate()
		root.add_child(main)
	else:
		_end()

## 3. Crash sounds and squeal level (DVIPER on AL1, the flags set by hand on a standing car, no car tick): each flag
##    starts its slot once (wall 35, prop 33, landing 37, crash mode type 2 with impact 5 -> 36, type 4 -> 37), none
##    with the flags clear; four hits at once fill the 4 voices, a fifth cuts the oldest; a front squeal is SQUEAL_DB below
##    the same level without it.
func _crash() -> bool:
	var car := CarModel.new()
	car.load_pbs(JSON.parse_string(FileAccess.get_file_as_string("res://cars/DVIPER.json")))
	car.set_track(TrackRoad.load_json("res://tracks/AL1/AL1_road.json"))
	var s := OpponentSound.new(); root.add_child(s); s.car = car
	var err := s.load_car("DVIPER")
	var res := []
	var clear := func() -> void:
		car.wall_crash = 0.0; car.prop_hit = -1; car.landed = false; car.landing = 0.0
		car.crash_sound = 0; car.crash_impact = 0.0
	var cases := [["wall", 35], ["prop", 33], ["land", 37], ["crash2", 36], ["crash4", 37]]
	var good := err == ""
	for c: Array in cases:
		clear.call()
		match c[0]:
			"wall": car.wall_crash = 10.0; car.wall_crash_side = 1
			"prop": car.prop_hit = 3
			"land": car.landed = true; car.landing = 5.0
			"crash2": car.crash_sound = 2; car.crash_impact = 5.0
			"crash4": car.crash_sound = 4; car.crash_impact = 5.0
		s.tick(127)
		var got := s.last_crash.duplicate()
		clear.call(); s.tick(127)
		var after := s.last_crash.duplicate()
		res.append("%s %s/%s" % [c[0], got, after])
		good = good and got == [c[1]] and after.is_empty()
	# four hits at once fill the 4 voices, the next one cuts the oldest (the first wall hit)
	s.reset()
	car.wall_crash = 10.0; car.prop_hit = 3; car.landed = true; car.crash_sound = 2; car.crash_impact = 5.0
	s.tick(127)
	car.prop_hit = -1; car.landed = false; car.crash_sound = 0
	s.tick(127)
	var st: Dictionary = s.state()
	var pool: Array = st.get("crash", [])
	var slots_now := pool.map(func(d: Dictionary) -> int: return d.slot)
	var pool_ok := s.last_crash == [35] and slots_now == [35, 33, 37, 36] and s.crash[0].started > s.crash[3].started
	clear.call()
	# squeal level: front slide 1.0 with and without SQUEAL_DB on the same voice
	s.reset(); car.slide_f = 1.0; car.slide_r = 0.0
	s.tick(127)
	var db_sq: float = s.front.player.volume_db
	s._play(s.front, s.front.slot, s.front.vol, s.front.pitch)
	var db_plain: float = s.front.player.volume_db
	var sq_ok := s.front.slot > 0 and absf(db_plain - db_sq + OpponentSound.SQUEAL_DB) < 0.01
	good = good and pool_ok and sq_ok
	print("%s crash sounds: load '%s', %s, pool %s %s, squeal %.1f dB vs %.1f dB" % ["PASS" if good else "FAIL", err,
		", ".join(res), slots_now, pool_ok, db_sq, db_plain])
	s.queue_free()
	return good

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
