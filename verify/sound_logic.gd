extends SceneTree
# Regression of the sound LOGIC (docs/SOUND.md section 5): the per-tick targets the game's sound logic computes
# (engine on / off volume + pitch, wind volume / pitch, squeal slot / volume / pitch per axle, roadside loop, horn, the
# TR6 tunnel one-shot's faded volume, one-shot slots), before any bus / dB / 3D stage, against
# verify/sound_logic_ref.txt, recorded 2026-12-09 from the old 16-channel mixer port (car_sound.gd / opponent_sound.gd
# of main e97f5aa, which verify/emu/sound.py had compared with the EXE). Headless, nothing is heard.
# Runs (all deterministic, the samples' random detune set to 0):
#   drive   DVIPER on AL1 from the grid, 3000 ticks: simple driver, full throttle, a lift (1200..1259), full brake
#           (1260..1289), hard right steering (1600..1610), horn (400..460); cockpit view up to tick 2399, then an
#           outside view (there only wind, roadside, TR6 shot and one-shot slots: the rest was camera distance)
#   TR6/TR7 one segment per tick at 30 m/s (shoulder on every 50th segment) through the segments within 8 of a
#           tunnel / bridge / roadside node, rand() fed from a fixed seed: tunnel wind, slot 80, bridge rattle
#           (slot 33 restarted), the roadside loop (TR7: slot 61 at pitch 0, the refused 62)
#   opp     an opponent LDIABL on AL1, 1500 ticks with the same driver (its own logic: outside-view wind)
# One line per tick: run tick | eng on,off,pitch | wind vol,pitch | front slot,vol,pitch | rear ... | road
# slot,vol,pitch,pan | horn vol | tshot vol | shots slot[:vol] ...   ("~" = not touched this tick, "-" = none).
#   Godot --headless --path . -s res://verify/sound_logic.gd [-- --write]   (--write: record the reference)
const REF := "res://verify/sound_logic_ref.txt"
var out := PackedStringArray()

func _initialize() -> void:
	_drive()
	_sweep("TR6")
	_sweep("TR7")
	_opponent()
	if "--write" in OS.get_cmdline_user_args():
		var f := FileAccess.open(REF, FileAccess.WRITE)
		f.store_string("\n".join(out) + "\n")
		print("sound_logic: wrote %d lines to %s" % [out.size(), ProjectSettings.globalize_path(REF)])
		quit(); return
	var ref := FileAccess.get_file_as_string(REF).strip_edges().split("\n")
	var bad := 0; var first := ""
	for i in maxi(ref.size(), out.size()):
		var a := ref[i] if i < ref.size() else "<none>"
		var b := out[i] if i < out.size() else "<none>"
		if a != b:
			bad += 1
			if bad <= 5: first += "\n  ref %s\n  now %s" % [a, b]
	print("sound_logic: %d lines, %d differ%s" % [out.size(), bad, first])
	print("sound_logic: ", "PASS" if bad == 0 and out.size() == ref.size() else "FAIL")
	quit(0 if bad == 0 else 1)

# --- the sound object under test (the only place that knows its API) ---
func _player(car: CarModel) -> Node:
	var snd := CarSound.new(); root.add_child(snd); snd.car = car
	var err := snd.load_car(car.car_name)
	if err != "": print("ERROR: ", err); quit(1)
	for k: int in snd.slots: snd.slots[k].meta["detune_random"] = 0
	snd.fx_volume = 127
	return snd

func _pass(snd: Node) -> void:
	# the old mixer's outside view took distance / angle from the camera: put one 6 m behind, 2 m up
	snd.listener_pos = Vector3.ZERO if snd.in_car else Vector3(0.0, 2.0, -6.0)
	snd._on_tick()

func _opp(car: CarModel) -> Node:
	var s := OpponentSound.new(); root.add_child(s); s.car = car
	var err := s.load_car(car.car_name)
	if err != "": print("ERROR: ", err); quit(1)
	for k: int in s.slots: s.slots[k].meta["detune_random"] = 0
	return s

func _opp_pass(s: Node) -> void:
	s.tick(127)

# --- formatting ---
func _f(d: Dictionary, k: String) -> String:
	if not d.has(k): return "~"
	var v: Variant = d[k]
	if v is Array:
		return "-" if (v as Array).is_empty() else ",".join((v as Array).map(func(x: Variant) -> String: return str(x)))
	return str(v)

func _line(tag: String, d: Dictionary, keys: Array, shot_vol: bool) -> String:
	var parts := [tag]
	for k: String in keys: parts.append(_f(d, k))
	var shots := []
	for s: Array in d.get("shots", []): shots.append("%d:%d" % [s[0], s[1]] if shot_vol else str(s[0]))
	parts.append(" ".join(shots) if not shots.is_empty() else "-")
	return "|".join(parts)

func _driver(car: CarModel, road: TrackRoad) -> float:
	var look := 3 + int(car.v_long / 4.0)
	var ori := -road.heading[road.node(mini(car.segment + look, road.count - 1))]
	var he := wrapf((ori + car.heading) * 256.0 / TAU, -128.0, 128.0)
	return -clampf(he - (road.lateral(car.segment, car.pos) - 2.0) * 1.5, -27.0, 27.0)

func _car(id: String, road: TrackRoad) -> CarModel:
	var car := CarModel.new(); car.start_in_gear = true; car.steer_input = false
	car.load_pbs(JSON.parse_string(FileAccess.get_file_as_string("res://cars/%s.json" % id)))
	if road != null: car.set_track(road)
	return car

func _drive() -> void:
	var road := TrackRoad.load_json("res://tracks/AL1/AL1_road.json")
	var car := _car("DVIPER", road)
	var snd := _player(car)
	for t in 3000:
		var thr := 0.0 if t >= 1200 and t < 1290 else 1.0
		var brk := 1.0 if t >= 1260 and t < 1290 else 0.0
		car.steer = 27.0 if t >= 1600 and t <= 1610 else _driver(car, road)
		car._tick(thr, brk, 0.0)
		var inside := t < 2400
		snd.in_car = inside
		snd.horn = t >= 400 and t <= 460
		_pass(snd)
		var d: Dictionary = snd.logic
		if inside: out.append(_line("drive %d" % t, d, ["eng", "wind", "front", "rear", "road", "horn", "tshot"], false))
		else: out.append(_line("drive %d out" % t, d, ["wind", "road", "tshot"], false))
	snd.queue_free()

func _sweep(track: String) -> void:
	var road := TrackRoad.load_json("res://tracks/%s/%s_road.json" % [track, track])
	var car := _car("DVIPER", road)
	var snd := _player(car)
	snd.in_car = true
	var rng := RandomNumberGenerator.new(); rng.seed = 12345
	var near := {}
	for s in road.count:
		if TrackModes.mode_at(road, s) != 3:
			for k in range(s - 8, s + 9): near[k] = true
	for s in road.count:
		if not near.has(s): continue
		car.segment = s; car.speed_est = 30.0; car.surface = 1 if s % 50 == 0 else 0
		snd.rand_feed = [rng.randi() & 0xffff, rng.randi() & 0xffff, rng.randi() & 0xffff]
		_pass(snd)
		out.append(_line("%s %d" % [track, s], snd.logic, ["wind", "road", "tshot"], true))
	snd.queue_free()

func _opponent() -> void:
	var road := TrackRoad.load_json("res://tracks/AL1/AL1_road.json")
	var car := _car("LDIABL", road)
	var s := _opp(car)
	for t in 1500:
		car.steer = 27.0 if t >= 900 and t <= 908 else _driver(car, road)
		car._tick(0.0 if t >= 600 and t < 660 else 1.0, 0.0, 0.0)
		_opp_pass(s)
		out.append(_line("opp %d" % t, s.logic, ["eng", "wind", "front", "rear"], true))
	s.queue_free()
