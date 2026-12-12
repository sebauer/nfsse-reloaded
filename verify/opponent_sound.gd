extends SceneTree
# The opponent's 3D engine / wind / tyre / crash / horn sounds (car_sound.gd as an opponent), headless (no mixer: values only,
# nothing heard).
# 1. Every racer car (SoundLogic.AI_HORN_BANK) loads its bank and the collision bank (engine slots 1 / 2, wind 41, tyres
#    38 / 40 / 42 / 43) and, driven on AL1 (full throttle, lift, hard steering at 60 game units), plays both engine loops with the
#    crossfade (on louder on throttle, off louder lifted) and squeals at least once.
#    Then the crash sounds, the pool, the squeal level and the horn (_crash, 3. below).
# 2. With main.gd args (`-- --track=AL1 --opponent=DVIPER [--cam=0]`): after 90 drawn frames the opponent's engine
#    voices run on the Opponent buses, the player's on the Player buses under the car body (without a track: the
#    opponent silent, it stands hidden), and the root viewport's listener is main.gd's AudioListener3D with Doppler
#    tracking (docs/SOUND.md "Listener"; the mirror's SubViewport is no listener).
# 4. With `--field` (a single race, 7 opponents; not in run_all.sh, the field's AI load takes long the first time):
#    every opponent has its own CarSound (a child of it, engine voices running on the Opponent buses, its horn voice its
#    own), then Cancel Race (main.set_opponent("")) silences them and frees them with the opponents.
#   Godot --headless --path . -s res://verify/opponent_sound.gd -- --track=AL1 --opponent=DVIPER --cam=0
#   Godot --headless --path . -s res://verify/opponent_sound.gd -- --track=AL1 --field --cam=0
var main: Node
var f := 0
var ok := true
var field_sounds: Array = []       # 4.: the field's CarSounds before Cancel Race

func _initialize() -> void:
	for id: String in SoundLogic.AI_HORN_BANK:
		ok = _car(id) and ok
	ok = _crash() and ok
	var args := " ".join(OS.get_cmdline_user_args())
	if "--opponent=" in args or "--field" in args:
		var sc: PackedScene = load(ProjectSettings.get_setting("application/run/main_scene"))
		main = sc.instantiate()
		root.add_child(main)
	else:
		_end()

## 3. Crash sounds and squeal level (DVIPER on AL1, the flags set by hand on a standing car, no car tick): each flag
##    starts its slot once (wall 35, prop 33, landing 37, crash mode type 2 with impact 5 -> 36, type 4 -> 37), none
##    with the flags clear; two ticks of four hits fill the pool (ONE_SHOT_VOICES) and cut the oldest; a front squeal is
##    OPPONENT_SQUEAL_DB below the same level without it (logic level, before the distance law); the horn (AI honking)
##    plays slot 65 of its O<car>MB bank.
func _crash() -> bool:
	var car := CarModel.new()
	car.load_pbs(JSON.parse_string(FileAccess.get_file_as_string("res://cars/DVIPER.json")))
	car.set_track(TrackRoad.load_json("res://tracks/AL1/AL1_road.json"))
	var s := CarSound.new(false); root.add_child(s); s.car = car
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
		s.tick()
		var got := s.last_shots.map(func(x: Array) -> int: return x[0])
		clear.call(); s.tick()
		var after := s.last_shots.map(func(x: Array) -> int: return x[0])
		res.append("%s %s/%s" % [c[0], got, after])
		good = good and got == [c[1]] and after.is_empty()
	# two ticks of four hits: the pool's free voices first, then the oldest are cut (the first tick's wall and prop)
	s.reset()
	for k in 2:
		car.wall_crash = 10.0; car.prop_hit = 3; car.landed = true; car.crash_sound = 2; car.crash_impact = 5.0
		s.tick()
	var slots_now := s.pool.map(func(v: CarSound.Voice) -> int: return v.slot)
	var n := CarSound.ONE_SHOT_VOICES
	var expect: Array = []; var age: Array = []; var c := 0      # free voices first, then the oldest
	for k in 2:
		for sl: int in [35, 33, 37, 36]:
			c += 1
			if expect.size() < n:
				expect.append(sl); age.append(c)
			else:
				var o := age.find(age.min()); expect[o] = sl; age[o] = c
	var pool_ok := s.last_shots.size() == 4 and slots_now == expect
	clear.call()
	# squeal level: front slide 1.0 with and without SQUEAL_DB on the same voice
	s.reset(); car.slide_f = 1.0; car.slide_r = 0.0
	s.tick()
	var db_sq: float = s.front.logic_db      # the logic level: the output caps near voices (CarSound.OPP_MAX_DB)
	s._loop(s.front, s.front.slot, s.front.vol, s.front.pitch)
	var db_plain: float = s.front.logic_db
	var sq_ok := s.front.slot > 0 and absf(db_plain - db_sq + CarSound.OPPONENT_SQUEAL_DB) < 0.01 \
			and s.front.player.bus == SoundBuses.OPPONENT_TYRES
	# the horn: slot 65 of ODIAMB... here OVIPMB while honking, stopped after
	car.slide_f = 0.0
	s.horn = true; s.tick()
	var horn_on: Dictionary = s.state().get("horn", {})
	s.horn = false; s.tick()
	var horn_ok: bool = horn_on.get("slot", -1) == SoundLogic.SLOT_AI_HORN and not s.state().has("horn") \
			and s.horn_voice.player.bus == SoundBuses.OPPONENT_FX
	good = good and pool_ok and sq_ok and horn_ok
	print("%s crash sounds: load '%s', %s, pool %s %s, squeal %.1f dB vs %.1f dB, horn %s" % ["PASS" if good else "FAIL", err,
		", ".join(res), slots_now, pool_ok, db_sq, db_plain, horn_on])
	s.queue_free()
	return good

func _car(id: String) -> bool:
	var car := CarModel.new(); car.start_in_gear = true; car.steer_input = false
	car.load_pbs(JSON.parse_string(FileAccess.get_file_as_string("res://cars/%s.json" % id)))
	var road := TrackRoad.load_json("res://tracks/AL1/AL1_road.json")
	car.set_track(road)
	var s := CarSound.new(false); root.add_child(s); s.car = car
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
		s.tick()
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
	if not field_sounds.is_empty():
		if f < 3: return false
		var freed := field_sounds.all(func(x: Variant) -> bool: return not is_instance_valid(x))
		var good: bool = freed and (main.get("opponents") as Array).is_empty()
		print("%s field: after Cancel Race the %d opponents' CarSounds freed %s" % ["PASS" if good else "FAIL", field_sounds.size(), freed])
		ok = good and ok
		_end()
		return true
	if f < 90: return false
	var ops: Array = main.get("opponents")
	if ops.size() > 1:
		_field(ops)
		return false
	var op: Opponent = main.get("opponent")
	var cam: Camera3D = main.get("cam")
	var mvp: SubViewport = main.get("mirror_vp")
	var st := op.sound.state() if op != null and op.sound != null else {}
	# on the test ground (no --track) the opponent is hidden and stands: silent
	var sounding: bool = st.has("engine_on") and st.has("engine_off") if op != null and op.road != null else st.is_empty()
	var snd: CarSound = main.get("snd")
	var body: Node3D = main.get("body")
	var own_ok: bool = snd.get_parent() == body and snd.state().has("engine_on") \
			and snd.engine_on.player.bus == SoundBuses.PLAYER_ENGINE and op.sound.engine_on.player.bus == SoundBuses.OPPONENT_ENGINE
	var lis: AudioListener3D = main.get("listener")
	var good: bool = op != null and sounding and own_ok \
			and root.get_camera_3d() == cam and root.get_audio_listener_3d() == lis and lis.is_current() \
			and lis.doppler_tracking == AudioListener3D.DOPPLER_TRACKING_IDLE_STEP \
			and not mvp.audio_listener_enable_3d and root.is_audio_listener_3d()
	print("%s main: road %s, cam mode %d, opponent sound %s, own sound under the body on its buses %s, listener = main's AudioListener3D %s, doppler %d, mirror listener %s" % [
		"PASS" if good else "FAIL", op != null and op.road != null, main.get("cam_mode"), st, own_ok, root.get_audio_listener_3d() == lis,
		lis.doppler_tracking, mvp.audio_listener_enable_3d])
	ok = good and ok
	_end()
	return true

## 4. The full field: one CarSound per opponent, then Cancel Race.
func _field(ops: Array) -> void:
	var seen := {}
	var good := ops.size() == 7
	for o: Opponent in ops:
		var s := o.sound
		var st := s.state() if s != null else {}
		var one: bool = s != null and s.get_parent() == o and not seen.has(s) and not seen.has(s.horn_voice) \
				and st.has("engine_on") and st.has("engine_off") and s.engine_on.player.bus == SoundBuses.OPPONENT_ENGINE \
				and s.horn_voice.player.bus == SoundBuses.OPPONENT_FX and not s.is_player
		if s != null: seen[s] = true; seen[s.horn_voice] = true
		print("  %s %s: own CarSound %s, voices %s" % ["ok" if one else "BAD", o.car_id, s != null, st.keys()])
		good = good and one
	print("%s field: %d opponents, each its own CarSound with its engine running on the Opponent buses" % [
		"PASS" if good else "FAIL", ops.size()])
	ok = good and ok
	for o: Opponent in ops: field_sounds.append(o.sound)
	main.call("set_opponent", "", 0.0)        # Cancel Race (race_setup.gd end_race)
	var quiet := field_sounds.all(func(x: Variant) -> bool: return (x as CarSound).state().is_empty())
	print("%s field: Cancel Race silences every opponent's voices at once %s" % ["PASS" if quiet else "FAIL", quiet])
	ok = quiet and ok
	f = 0

func _end() -> void:
	print("opponent_sound: PASS" if ok else "opponent_sound: FAIL")
	quit(0 if ok else 1)
