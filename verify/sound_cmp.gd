extends SceneTree
# Sound run for emu/sound.py: --in=JSON {rpm0, sched: [[ticks, throttle 0..255, brake 0..255, steer in game
# units (positive = right)], ...]} -> --out=TXT, one JSON object per tick: rpm, gear, pedal (+0x3b1 as the tick
# leaves it), sf / sr (slide amounts), ev ([slot, channel] of the one-shots 32..37 started this tick),
# ch ({channel: [slot, vol, pitch, pan]} of the active channels). Cockpit view, effects volume 127.
# With {oneshots: [{ev: wall / prop / land / crash, in_car, side, force (16.16), typ, car: [TRI x, y, z],
# cam: [TRI x, y, z], yaw (1/256 circle)}, ...]}: one sound pass per case with that event set on the car and the
# camera placed as given; one line per case: [slot, vol, pan] of the one-shot started, or [] (the one-shots
# 0x52d2c with voice -1, 0x7fb58).
# With {ambient: [{mode, v (16.16 m/s), surf, sf (16.16), in_car, dist, angle, rand: [3 values]}, ...], track}: the
# track-section sounds, one sound_pass per tick on a one-node road with that mode; one line per tick: ev ([slot,
# channel, vol, pan] of the one-shots), nrand (rand() values used), ch (as above).
var car: CarModel
var snd: CarSound
func _initialize() -> void:
	var src := ""; var dst := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--in="): src = a.substr(5)
		if a.begins_with("--out="): dst = a.substr(6)
	var cfg: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(src))
	car = CarModel.new()
	car.start_in_gear = true
	car.load_pbs(JSON.parse_string(FileAccess.get_file_as_string("res://cars/DVIPER.json")))
	car.steer_input = false; car.ramp_pedals = false
	snd = CarSound.new()
	root.add_child(snd)
	snd.attach(car)
	var err := snd.load_car("DVIPER")
	if err != "":
		print("ERROR: ", err)
		quit(1)
		return
	snd.in_car = true; snd.fx_volume = 127
	snd.smooth_tunnel = false       # Reloaded-only tunnel fade off: the EXE's values
	if cfg.has("ambient"):
		_ambient(cfg.ambient, int(cfg.track), dst)
		return
	if cfg.has("oneshots"):
		_oneshots(cfg.oneshots, dst)
		return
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

## Track-section sounds: a one-node closed road whose mode is set per tick, the track number for the bank and the
## track-5 / track-7 branches; speed, surface, front slide, view and the rand() values given per tick.
func _ambient(ticks: Array, track: int, dst: String) -> void:
	var road := TrackRoad.new()
	road.count = 1; road.closed = true; road.mode = PackedInt32Array([3])
	car.track = road; car.track_number = track
	var err := snd.load_car("DVIPER")              # the collision bank of this track (COLLSWMT on 7)
	if err != "":
		print("ERROR: ", err)
		quit(1)
		return
	# the emulator's mixer model has no detune: one-shots last exactly samples / rate
	for s: int in snd.slots: snd.slots[s].meta["detune_random"] = 0
	car.rpm = 4000; car.sound_pedal = 200; car.slide_r = 0.0; car.accel_lat = 0.0
	var re := RegEx.create_from_string("^slot (\\d+) ch (-?\\d+) vol (\\d+) pan (\\d+)")
	var out := ""
	for t: Dictionary in ticks:
		road.mode[0] = int(t.mode)
		car.speed_est = float(t.v) / 65536.0; car.surface = int(t.surf); car.slide_f = float(t.sf) / 65536.0
		snd.in_car = bool(t.in_car)
		snd.rand_feed = (t.rand as Array).duplicate()
		snd.last_events.clear()
		snd.sound_pass(Vector2i(int(t.dist), int(t.angle)))
		var ev := []
		for e in snd.last_events:
			var m := re.search(e)
			if m != null:
				ev.append([int(m.get_string(1)), int(m.get_string(2)), int(m.get_string(3)), int(m.get_string(4))])
		var ch := {}
		for k: int in snd.channels:
			var c: CarSound.Channel = snd.channels[k]
			if c.active(): ch[str(k)] = [c.slot, c.vol, c.pitch, c.pan]
		out += JSON.stringify({"ev": ev, "nrand": 3 - snd.rand_feed.size(), "ch": ch}) + "\n"
	FileAccess.open(dst, FileAccess.WRITE).store_string(out)
	quit()

func _oneshots(cases: Array, dst: String) -> void:
	var re := RegEx.create_from_string("^slot (\\d+) ch \\d+ vol (\\d+) pan (\\d+)")
	var out := ""
	for c: Dictionary in cases:
		snd.stop_all()
		snd.in_car = bool(c.in_car)
		var cp: Array = c.car; var mp: Array = c.cam
		var a := float(c.yaw) * TAU / 256.0
		var f := Vector3(-sin(a), 0.0, cos(a))              # camera forward, Reloaded axes (x = -TRI x)
		var cam_pos := Vector3(-float(mp[0]), float(mp[1]), float(mp[2]))
		snd.set_listener(Transform3D(Basis.looking_at(f, Vector3.UP), cam_pos), Vector3(-float(cp[0]), float(cp[1]), float(cp[2])))
		var yaw_rt := snd.listener_yaw                      # set_listener's value, checked against the game's
		if absf(wrapf(yaw_rt - float(c.yaw), -128.0, 128.0)) > 0.001: print("ERROR: yaw %f -> %f" % [c.yaw, yaw_rt])
		snd.listener_yaw = float(c.yaw)                     # exactly the game's value (no float round trip)
		var force := float(c.force) / 65536.0
		match String(c.ev):
			"wall": car.wall_crash = force; car.wall_crash_side = int(c.side)
			"prop": car.prop_hit = 0
			"land": car.landed = true; car.landing = force
			"crash": car.crash_sound = int(c.typ); car.crash_impact = force
		snd._on_tick()
		car.wall_crash = 0.0; car.prop_hit = -1; car.landed = false; car.landing = 0.0; car.crash_sound = 0
		var r := []
		for e in snd.last_events:
			var m := re.search(e)
			if m != null: r = [int(m.get_string(1)), int(m.get_string(2)), int(m.get_string(3))]
		out += JSON.stringify(r) + "\n"
	FileAccess.open(dst, FileAccess.WRITE).store_string(out)
	quit()
