## Live engine simulation (native/engine_sim, docs/SOUND.md "Live engine"), headless:
##   godot --headless --path . -s res://verify/engine_sim.gd -- --check
## Without the build: no class, no error, the player's Viper on its sample loops. With it: the output is finite and
## not silent, the firing orders 2.5 and 5 lie where the rpm puts them, a change of the microphone does not click,
## closed throttle is quieter than full throttle, the thread ends with the stream; every variant builds and is audible;
## idling at 700 rpm it is heard above 100 Hz; CarSound never lets the sample engine be heard while the simulation is
## wanted (start, load, silence, a change of the variant), brings it back when it is switched off, and leaves no threads.
## The sound lab (EngineLab, EngineParams): every variant untouched is to the bit the build of 818109a (HASHES: recorded with
## ziglang 0.17.1; another compiler may round differently: compare the two builds then), no parameter at its end makes the
## simulation run away, the sources add up to the whole, a rebuild and a runaway leave one thread, text / preset / undo give
## the same state back, no control takes the keyboard. The rpm limit with the clutch open (CarModel.rev_fall_max): off =
## the game, on = in neutral and in the air, never at a gear change.
extends SceneTree

## check(0): 32-bit hash of a fixed run per variant (native/engine_sim/selftest.h).
const HASHES: Array[int] = [363669324, 932797048, 1509957816, 935379871, 2718973785]

var bad := 0

func _ok(what: String, ok: bool, info := "") -> void:
	print("  %s %s%s" % ["ok  " if ok else "FAIL", what, "  (%s)" % info if info != "" else ""])
	if not ok: bad += 1

func _init() -> void:
	_ok("a missing extension is refused quietly", not EngineSim.load_from("res://native/none/none.gdextension"))
	_fallback(); _rev_fall(); _pedal()
	if EngineSim.available():
		_sim(); _variants(); _tune(); _states(); _lab(); process_frame.connect(_window, CONNECT_ONE_SHOT); return          # the window needs the tree
	else: print("  SKIP the simulation: not built (native/engine_sim/build.py)")
	_end()

func _end() -> void:
	print("engine simulation: %s" % ("PASS" if bad == 0 else "FAIL"))
	quit(0 if bad == 0 else 1)

## The player's Viper with nothing to play the simulation on (headless: no mixer): the sample loops, no live voice.
func _fallback() -> void:
	var car := CarModel.new()
	car.load_pbs(JSON.parse_string(FileAccess.get_file_as_string(GamePaths.car_json("DVIPER"))))
	var snd := CarSound.new(); snd.car = car
	var err := snd.load_car("DVIPER")
	for k in 5: snd.tick()
	_ok("without it the engine plays the samples", err == "" and snd.live == null and snd.engine_on.slot == 1 and snd.engine_off.slot == 2
		and snd.engine_on.fade_db == 0.0, err)
	snd.free()

func _sim() -> void:
	var s := EngineSim.create(4)                         # the build these limits were measured with
	s.call("drive", 1500.0, 1.0, 0.0, 0.0, 0.0); s.call("view", 0.0, 0.0, 1.0); s.call("gains", 1.0, 1.0)
	var t := Time.get_ticks_msec()
	while float(s.call("stat", 0.0)) < 1.0 and Time.get_ticks_msec() - t < 10000: OS.delay_msec(2)
	_ok("ready", float(s.call("stat", 0.0)) > 0.0, "%d ms" % (Time.get_ticks_msec() - t))
	var p := s.instantiate_playback(); p.start(0.0)
	_pull(p, 100)
	var load_rms := 0.0
	for rpm: float in [1500.0, 3000.0]:
		s.call("drive", rpm, 1.0, 0.0, 0.05, 0.0); _pull(p, 60)
		var b := _pull(p, 100)
		var on := _line(b, rpm / 60.0 * 2.5) + _line(b, rpm / 60.0 * 5.0)
		var off := (_line(b, rpm / 60.0 * 2.5 * 1.13) + _line(b, rpm / 60.0 * 5.0 * 1.13) + _line(b, rpm / 60.0 * 2.5 * 0.87)
			+ _line(b, rpm / 60.0 * 5.0 * 0.87)) / 2.0
		load_rms = _rms(b)
		_ok("%d rpm: finite, audible, the firing orders at the rpm" % int(rpm), is_finite(load_rms) and load_rms > 0.01 and on > 6.0 * off
			and absf(float(s.call("stat", 1.0)) - rpm) < 1.0, "%.1f dB, orders %.0f x their surroundings" % [linear_to_db(load_rms), on / off])
	var steady := _step(_pull(p, 60))
	s.call("view", 1.0, SoundBuses.CABIN_FADE_S, 1.0)
	var change := _step(_pull(p, 60))
	_ok("no click when the microphone changes", change < 1.5 * steady, "largest step %.4f, before %.4f" % [change, steady])
	load_rms = _rms(_pull(p, 100))                       # the same microphone as the closed throttle after it
	s.call("drive", 3000.0, 0.0, 0.0, 0.05, 0.0); _pull(p, 100)
	var coast := _rms(_pull(p, 100))
	_ok("closed throttle is quieter", coast > 1e-4 and coast < 0.7 * load_rms, "%.1f dB, full %.1f dB" % [linear_to_db(coast), linear_to_db(load_rms)])
	p.stop(); p = null
	t = Time.get_ticks_msec(); s = null
	_ok("the thread ends with the stream", Time.get_ticks_msec() - t < 500)

func _variants() -> void:
	var info := PackedStringArray(); var ok := true
	for k in EngineSim.VARIANTS.size():
		var s := EngineSim.create(k + 1); s.call("gains", 1.0, 1.0); s.call("drive", 700.0, 0.0, 0.0, 0.0, 1.0)
		var t := Time.get_ticks_msec()
		while float(s.call("stat", 0.0)) < 1.0 and Time.get_ticks_msec() - t < 10000: OS.delay_msec(2)
		var p := s.instantiate_playback(); p.start(0.0); _pull(p, 100)
		var idle := _rms(_above(_pull(p, 100), 100.0))
		s.call("drive", 3000.0, 1.0, 0.0, 0.05, 0.0); _pull(p, 60)
		var full := _rms(_pull(p, 60)); p.stop()
		ok = ok and is_finite(full) and full > 0.05 and is_finite(idle) and idle > 0.02
		info.append("%d: %.0f / %.0f" % [k + 1, linear_to_db(idle), linear_to_db(full)])
	_ok("every variant audible, idling at 700 rpm (above 100 Hz) / full throttle", ok, "dB " + ", ".join(info))

## Idle: tone, not hiss (above 2 kHz at least 30 dB below the whole); the sliders act, 0 % is off.
func _tune() -> void:
	var s := EngineSim.create(5); s.call("gains", 1.0, 1.0); s.call("drive", 700.0, 0.0, 0.0, 0.0, 1.0)
	var t := Time.get_ticks_msec()
	while float(s.call("stat", 0.0)) < 1.0 and Time.get_ticks_msec() - t < 10000: OS.delay_msec(2)
	var p := s.instantiate_playback(); p.start(0.0); _pull(p, 200)
	var idle := _pull(p, 100); var hiss := linear_to_db(_rms(_above(_above(idle, 2000.0), 2000.0)) / _rms(idle))
	_ok("idle: next to no hiss", hiss < -30.0, "above 2 kHz %.0f dB" % hiss)
	EngineLab.ready()
	var put := func(n: String, v: float) -> void: s.call("param", float(EngineLab.index[n]), v)
	put.call("idleVolume", 0.0); _pull(p, 60)
	_ok("Idle volume 0: silent", _rms(_pull(p, 40)) < 0.001 * _rms(idle))
	put.call("idleVolume", NAN); s.call("drive", 4000.0, 1.0, 0.0, 0.05, 0.0); _pull(p, 120)
	var high := func() -> float: var b := _pull(p, 60); return linear_to_db(_rms(_above(_above(b, 1000.0), 1000.0)) / _rms(b))
	var lit: float = high.call()
	put.call("bright", 0.0); _pull(p, 120)                    # stays off below: the rasp alone
	var dull: float = high.call()
	_ok("Outside brightness: brighter than without", lit > dull + 3.0, "above 1 kHz %.0f / %.0f dB" % [lit, dull])
	var bright := PackedFloat64Array()
	for hz: float in [150.0, 450.0, 20000.0]:
		put.call("raspHz", hz); _pull(p, 120); bright.append(high.call())
	_ok("Rasp: silencer from 150 / 450 / 20000 Hz, brighter each time", bright[1] > bright[0] + 3.0 and bright[2] > bright[1] + 3.0, "above 1 kHz %.0f / %.0f / %.0f dB" % [bright[0], bright[1], bright[2]])
	# the silencer stays open here: behind it hardly anything is left above 1 kHz for the cabin to muffle
	s.call("view", 1.0, 0.0, 1.0); bright.clear(); var level := PackedFloat64Array()
	for d: float in [1.0, 0.75, 0.0]:
		s.call("view", 1.0, 0.0, d); _pull(p, 120)
		var b := _pull(p, 60); bright.append(linear_to_db(_rms(_above(_above(b, 1000.0), 1000.0)) / _rms(b))); level.append(linear_to_db(_rms(b)))
	_ok("Cabin damping: 100 / 75 / 0 % opens the cabin, about the same level", bright[1] > bright[0] + 2.0 and bright[2] > bright[1] + 1.0 and absf(level[2] - level[0]) < 2.0,
		"above 1 kHz %.0f / %.0f / %.0f dB, level %.1f / %.1f / %.1f dB" % [bright[0], bright[1], bright[2], level[0], level[1], level[2]])
	put.call("raspHz", NAN); p.stop()

## CarSound's crossfades without a mixer (live_headless).
func _states() -> void:
	CarSound.live_headless = true
	var car := CarModel.new()
	car.load_pbs(JSON.parse_string(FileAccess.get_file_as_string(GamePaths.car_json("DVIPER"))))
	var snd := CarSound.new(); snd.car = car
	snd.load_car("DVIPER")
	var made := snd.live
	_ok("the simulation is made while loading, the samples silent before it is ready", made != null and snd.engine_on.fade_db <= -80.0)
	_ok("the rest of the mix makes room", is_equal_approx(SoundBuses.live_share, 1.0) and absf(AudioServer.get_bus_volume_db(AudioServer.get_bus_index(SoundBuses.SFX))
		- linear_to_db(SoundBuses.master_fx / 127.0) - SoundBuses.MIX_TRIM_DB - SoundBuses.LIVE_REST_DB) < 0.01)
	_ok("... and until it plays", _until(snd, func() -> bool: return snd.live.mix >= 1.0) <= -80.0 and snd.engine_on.slot == 1)
	snd.reset(); snd.silence(); snd.load_car("DVIPER")
	_ok("reset, silence, the same car again: no samples, the same engine", _until(snd, func() -> bool: return snd.live.mix >= 1.0) <= -80.0
		and snd.live == made)
	var loudest := -80.0
	for k in EngineSim.VARIANTS.size():
		CarSound.live_variant = k + 1
		loudest = maxf(loudest, _until(snd, func() -> bool: return snd.live.variant == k + 1 and snd.live_next == null))
	var threads := int(snd.live.player.stream.call("stat", 8.0))
	_ok("through every variant: no samples, one thread left", loudest <= -80.0 and threads == 1, "%d" % threads)
	CarSound.live_on = false
	_until(snd, func() -> bool: return snd.classic_mix >= 1.0 and snd.live.mix <= 0.0)
	_ok("switched off: the samples back, the mix too, the simulation stopped", SoundBuses.live_share == 0.0 and snd.engine_on.fade_db == 0.0 and snd.live.slot < 0)
	CarSound.live_on = true
	_until(snd, func() -> bool: return snd.live.mix >= 1.0)
	_ok("switched on: the samples out again", snd.classic_mix == 0.0)
	var s := snd.live.player.stream
	snd.load_car("CZR1")
	_ok("another car: the samples, no simulation", snd.live == null and snd.classic_mix == 1.0 and snd.engine_on.fade_db == 0.0)
	_ok("only the engine still held here is left", int(s.call("stat", 8.0)) == 1); s = null
	snd.free(); CarSound.live_headless = false

## The sound lab behind its window, and what the extension checks by itself.
func _lab() -> void:
	var s := EngineSim.bare(); var same := true; var got := PackedStringArray()
	for v in HASHES.size():
		var h := int(s.call("check", 0.0, v + 1.0)); got.append(str(h)); same = same and h == HASHES[v]
	_ok("with the room of then and unsmoothed revs, every variant is the build of 818109a to the bit", same, "" if same else ", ".join(got))
	var n := int(s.call("check", 1.0, 5.0)); var first := int(s.call("check", 2.0, 5.0))
	_ok("every parameter at both ends: finite", n == 0, "%d parameters" % EngineLab.names.size() if n == 0 else "%d ran away, first %s" % [n, EngineLab.names[first / 2]])
	var sum := float(s.call("check", 3.0, 5.0))
	_ok("each source muted + the same alone = the whole; all muted = silence", sum < -100.0, "off by %.0f dB" % sum)
	var rows := {}; var stray := PackedStringArray()
	for g: Array in EngineParams.GROUPS:
		for d: Array in g[2]: rows[d[0]] = true
	for q in EngineLab.names:
		if not rows.has(q) and not (q.substr(0, q.length() - 3) in EngineParams.SOURCES): stray.append(q)
	for q: String in rows:
		if not EngineLab.index.has(q) and not EngineLab.MIX.has(q): stray.append(q)
	for q: String in EngineLab.MIX:
		if not is_equal_approx(EngineLab.value(q), EngineLab.default_of(q)): stray.append(q + " default")
	_ok("every parameter has its row", stray.is_empty(), ", ".join(stray))
	# the state there and back
	var plain := EngineLab.state()
	EngineLab.remember(); EngineLab.set_value("p1len", 0.123456789); EngineLab.set_value("deep", 2.345); EngineLab.set_value("liveDb", 3.3); EngineLab.set_value("popsCab", 0.0)
	EngineLab.set_flag("exAir", "mute", true); EngineLab.set_flag("knock", "solo", true); EngineLab.set_value("revFall", 3500.0)
	var full := EngineLab.state(); var text := EngineLab.to_text()
	EngineLab.reset_all(); var cleared := EngineLab.state() == plain and not EngineLab.any_changed()
	EngineLab.set_state(EngineLab.from_text("bla\n> " + text + "\nbla")); var pasted := EngineLab.state() == full
	EngineLab.reset_all(); EngineLab.set_state(JSON.parse_string(JSON.stringify(full, "", true, true))); var loaded := EngineLab.state() == full
	EngineLab.remember(); EngineLab.set_value("deep", 1.0); EngineLab.undo(); var undone := EngineLab.state() == full; EngineLab.undo()
	_ok("copy / paste, preset, reset, undo: the same state back", cleared and pasted and loaded and undone and EngineLab.state() == plain, "%s %s %s %s; %s" % [cleared, pasted, loaded, undone, text])
	_ok("solo: only that source goes in; mute wins", _solo())
	# rebuilds and a runaway in the running engine
	CarSound.live_headless = true
	var car := CarModel.new(); car.load_pbs(JSON.parse_string(FileAccess.get_file_as_string(GamePaths.car_json("DVIPER"))))
	var snd := CarSound.new(); snd.car = car; snd.load_car("DVIPER")
	_until(snd, func() -> bool: return snd.live.mix >= 1.0)
	var loudest := -80.0; var t := Time.get_ticks_msec()
	for k in 6:
		var old := snd.live
		EngineLab.set_value("hdrLen", 0.3 + 0.1 * k); EngineLab._build_at = Time.get_ticks_msec()
		loudest = maxf(loudest, _until(snd, func() -> bool: return snd.live != old and snd.live_next == null and snd.live.mix >= 1.0))
	t = Time.get_ticks_msec() - t
	var st := snd.live.player.stream; var p := st.instantiate_playback(); p.start(0.0)
	_ok("six rebuilds: no samples in between, one thread left", loudest <= -80.0 and int(st.call("stat", 8.0)) == 1, "%d ms each with the crossfade" % (t / 6))
	EngineLab.undo_stack.clear(); EngineLab.remember(); EngineLab.set_value("deep", 4.0); snd.tick(); _pull(p, 40)
	st.call("stat", -2.0); var after := _pull(p, 150); snd.tick()
	_ok("a runaway: made anew, the last change taken back, sound again", int(st.call("stat", 9.0)) == 1 and is_finite(_rms(after)) and not EngineLab.moved.has("deep")
		and _rms(_pull(p, 40)) > 0.01)
	p.stop(); p = null; st = null; snd.free(); CarSound.live_headless = false
	EngineLab.set_state(plain); EngineLab.undo_stack.clear(); EngineLab.message = ""

func _solo() -> bool:
	EngineLab.set_flag("knock", "solo", true); EngineLab.set_flag("valves", "solo", true); EngineLab.set_flag("valves", "mute", true)
	var ok := true
	for q in EngineParams.SOURCES:
		for m in ["Out", "Cab"]:
			var v := EngineLab.value_for(EngineLab.index[q + m]); ok = ok and (is_nan(v) if q == "knock" else v == 0.0)
	for f in ["mute", "solo"]:
		for q in ["knock", "valves"]: EngineLab.set_flag(q, f, false)
	return ok and is_nan(EngineLab.value_for(EngineLab.index["exPulseOut"]))

## The window itself: built, a slider clicked with the mouse moves its value, nothing holds the keyboard.
func _window() -> void:
	var w := EngineLabWindow.new(); root.add_child(w); w.toggle(); w.only_changed.button_pressed = false; w._process(0.0)
	var takes := PackedStringArray()
	for c in w.find_children("*", "Control", true, false):
		if (c as Control).focus_mode != Control.FOCUS_NONE and c != w.preset_name and c.get_viewport() == root: takes.append(c.get_class())
	for r in w.rows:                                       # every slider shows its value
		if absf(w._from_slider(r, r.slider.value) - EngineLab.value(r.name)) > 0.004 * (EngineLab.hi(r.name) - EngineLab.lo(r.name)): takes.append(r.name)
	var row: EngineLabWindow.Row = w.rows[1]; row.slider.drag_started.emit(); row.slider.value = 0.9; w._process(0.0)
	var moved := EngineLab.is_changed("exAir") and "changed" in w.folds[0].title and root.gui_get_focus_owner() == null
	w._reset_row(row); w._process(0.0)
	_ok("the window: %d rows, sliders act, no control takes the keyboard" % w.rows.size(), takes.is_empty() and moved and not EngineLab.any_changed(), ", ".join(takes))
	w.free(); EngineLab.undo_stack.clear(); _end()

## CarModel.pedal_from_idle / idle_rpm (the player's car): in neutral every pedal position is a higher rpm than the one
## before, from the idle speed to the game's own top; off = the game; a drive through the gears is the same but for the
## clutch-open ticks.
func _pedal() -> void:
	var mk := func(on: bool) -> CarModel:
		var c := CarModel.new(); c.load_pbs(JSON.parse_string(FileAccess.get_file_as_string(GamePaths.car_json("DVIPER"))))
		c.pedal_from_idle = on; c.idle_rpm = 700 if on else 0
		return c
	var hold := func(c: CarModel, pedal: int) -> int:
		for k in 120: c._rpm_update(pedal)
		return c.rpm
	var on: CarModel = mk.call(true); var off: CarModel = mk.call(false); var up := true; var last := 0
	for pedal in 256:
		var r: int = hold.call(on, pedal); up = up and r > last; last = r
	var one: int = hold.call(on, 3); var none: int = hold.call(on, 0)
	_ok("pedal from idle: each of the 256 steps is higher, 700 rpm without gas, full gas as the game", up and none == 700 and last == hold.call(off, 255),
		"1 %% gas %d rpm, full %d" % [one, last])
	_ok("... off = the game", hold.call(off, 0) == 500 and hold.call(off, 13) == 304 and hold.call(off, 128) == 3000)
	var v := []
	for c: CarModel in [mk.call(true), mk.call(false)]:
		c.set_automatic(true); c.set_selector(3); var a := PackedFloat64Array()
		for k in 600: c.step(1.0 / 30.0, 1.0 if k < 300 else (0.4 if k < 450 else 0.0), 0.0, 0.0); a.append(c.v_long)
		v.append(a)
	_ok("... driving in gear and changing gears unchanged", v[0] == v[1], "%.2f m/s after 10 s" % v[0][299])

## CarModel.rev_fall_max: full gas let go in neutral, in the air in gear, and a gear change.
func _rev_fall() -> void:
	var run := func(limit: float, what: String) -> PackedInt32Array:
		var c := CarModel.new(); c.load_pbs(JSON.parse_string(FileAccess.get_file_as_string(GamePaths.car_json("DVIPER")))); c.rev_fall_max = limit
		var out := PackedInt32Array()
		if what == "neutral":
			for k in 90: c.step(1.0 / 30.0, 1.0, 0.0, 0.0)
			for k in 90: c.step(1.0 / 30.0, 0.0, 0.0, 0.0); out.append(c.rpm)
			return out
		c.set_automatic(false)
		for k in 6: c.step(1.0 / 30.0, 1.0, 0.0, 0.0, 2 if k < 2 else 0)
		for k in 60: c.step(1.0 / 30.0, 1.0, 0.0, 0.0)
		if what == "air":
			c.clutch = false; c.on_ground = false; c.gear = maxi(c.gear, 0); c.rpm = 5500; c.pedal_pos = 0
			for k in 20: c._rpm_update(0); out.append(c.rpm)
		else:
			for k in 30: c.step(1.0 / 30.0, 1.0, 0.0, 0.0, 2 if k < 2 else 0); out.append(c.rpm)
		return out
	var steepest := func(a: PackedInt32Array) -> int:
		var d := 0
		for k in range(1, a.size()): d = maxi(d, a[k - 1] - a[k])
		return d * 30
	var n0: int = steepest.call(run.call(0.0, "neutral")); var n1: int = steepest.call(run.call(3500.0, "neutral"))
	var a0: int = steepest.call(run.call(0.0, "air")); var a1: int = steepest.call(run.call(3500.0, "air"))
	_ok("revs with the clutch open: off = the game, on = at most 3500 rpm/s, idle is reached", n0 > 9000 and a0 >= 9000 and n1 <= 3500 and a1 <= 3500 and n1 > 3000
		and (run.call(3500.0, "neutral") as PackedInt32Array)[-1] == 500, "neutral %d -> %d, air %d -> %d rpm/s" % [n0, n1, a0, a1])
	var g0: PackedInt32Array = run.call(0.0, "shift"); _ok("... and a gear change is as before", g0 == run.call(3500.0, "shift") and steepest.call(g0) > 3500, "%d rpm/s" % steepest.call(g0))

## Ticks and frames until `done` (at most 5 s); returns the loudest crossfade level of the sample engine on the way (dB).
func _until(snd: CarSound, done: Callable) -> float:
	var top := -80.0; var t := Time.get_ticks_msec(); var k := 0
	while not done.call() and Time.get_ticks_msec() - t < 5000:
		if k % 2 == 0: snd.tick()
		snd._live_frame(1.0 / 60.0); top = maxf(top, maxf(snd.engine_on.fade_db, snd.engine_off.fade_db))
		OS.delay_msec(4); k += 1
	return top if done.call() else 99.0

## `n` pieces of 256 frames, given time to be simulated.
func _pull(p: AudioStreamPlayback, n: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	for k in n:
		out.append_array(p.mix_audio(1.0, 256)); OS.delay_msec(2)
	return out

static func _rms(b: PackedVector2Array) -> float:
	var e := 0.0
	for v in b: e += v.length_squared() / 2.0
	return sqrt(e / b.size())

## `b` through two first-order high-passes at `hz`.
static func _above(b: PackedVector2Array, hz: float) -> PackedVector2Array:
	var a := 1.0 - exp(-TAU * hz / AudioServer.get_mix_rate()); var o := PackedVector2Array(b)
	for pass_ in 2:
		var z := Vector2.ZERO
		for k in o.size():
			z += (o[k] - z) * a; o[k] -= z
	return o

static func _step(b: PackedVector2Array) -> float:
	var m := 0.0
	for k in range(1, b.size()): m = maxf(m, absf(b[k].x - b[k - 1].x))
	return m

## Amplitude of the frequency `hz` (Goertzel by a direct sum, Hann window).
static func _line(b: PackedVector2Array, hz: float) -> float:
	var w := TAU * hz / AudioServer.get_mix_rate(); var c := 0.0; var s := 0.0
	for k in b.size():
		var h := 0.5 - 0.5 * cos(TAU * k / b.size()); var x := (b[k].x + b[k].y) * h
		c += x * cos(w * k); s += x * sin(w * k)
	return sqrt(c * c + s * s) / b.size()
