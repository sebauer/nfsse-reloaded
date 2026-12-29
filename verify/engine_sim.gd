## Live engine simulation (native/engine_sim, docs/SOUND.md "Live engine"), headless:
##   godot --headless --path . -s res://verify/engine_sim.gd -- --check
## Without the build: no class, no error, the player's Viper on its sample loops. With it: the output is finite and
## not silent, the firing orders 2.5 and 5 lie where the rpm puts them, a change of the microphone does not click,
## closed throttle is quieter than full throttle, the thread ends with the stream; every variant builds and is audible;
## idling at 500 rpm it is heard above 100 Hz; CarSound never lets the sample engine be heard while the simulation is
## wanted (start, load, silence, a change of the variant), brings it back when it is switched off, and leaves no threads.
extends SceneTree

var bad := 0

func _ok(what: String, ok: bool, info := "") -> void:
	print("  %s %s%s" % ["ok  " if ok else "FAIL", what, "  (%s)" % info if info != "" else ""])
	if not ok: bad += 1

func _init() -> void:
	_ok("a missing extension is refused quietly", not EngineSim.load_from("res://native/none/none.gdextension"))
	_fallback()
	if EngineSim.available():
		_sim(); _variants(); _tune(); _states()
	else: print("  SKIP the simulation: not built (native/engine_sim/build.py)")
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
		var s := EngineSim.create(k + 1); s.call("gains", 1.0, 1.0); s.call("drive", 500.0, 0.0, 0.0, 0.0, 1.0)
		var t := Time.get_ticks_msec()
		while float(s.call("stat", 0.0)) < 1.0 and Time.get_ticks_msec() - t < 10000: OS.delay_msec(2)
		var p := s.instantiate_playback(); p.start(0.0); _pull(p, 100)
		var idle := _rms(_above(_pull(p, 100), 100.0))
		s.call("drive", 3000.0, 1.0, 0.0, 0.05, 0.0); _pull(p, 60)
		var full := _rms(_pull(p, 60)); p.stop()
		ok = ok and is_finite(full) and full > 0.05 and is_finite(idle) and idle > 0.02
		info.append("%d: %.0f / %.0f" % [k + 1, linear_to_db(idle), linear_to_db(full)])
	_ok("every variant audible, idling at 500 rpm (above 100 Hz) / full throttle", ok, "dB " + ", ".join(info))

## Idle: tone, not hiss (above 2 kHz at least 30 dB below the whole); the sliders act, 0 % is off.
func _tune() -> void:
	var s := EngineSim.create(5); s.call("gains", 1.0, 1.0); s.call("drive", 500.0, 0.0, 0.0, 0.0, 1.0)
	var t := Time.get_ticks_msec()
	while float(s.call("stat", 0.0)) < 1.0 and Time.get_ticks_msec() - t < 10000: OS.delay_msec(2)
	var p := s.instantiate_playback(); p.start(0.0); _pull(p, 200)
	var idle := _pull(p, 100); var hiss := linear_to_db(_rms(_above(_above(idle, 2000.0), 2000.0)) / _rms(idle))
	_ok("idle: next to no hiss", hiss < -30.0, "above 2 kHz %.0f dB" % hiss)
	s.call("tune", 2.0, 0.0); _pull(p, 60)
	_ok("Idle volume 0 %: silent", _rms(_pull(p, 40)) < 0.001 * _rms(idle))
	s.call("tune", 2.0, 1.0); s.call("drive", 4500.0, 1.0, 0.0, 0.05, 0.0); s.call("tune", 0.0, 2.0); _pull(p, 150)
	var more := _above(_pull(p, 100), 1.0)
	s.call("tune", 0.0, 0.0); s.call("tune", 1.0, 0.0); s.call("tune", 4.0, 0.0); _pull(p, 150)
	var none := _above(_pull(p, 100), 1.0)
	_ok("Intake, Air noise, Bass act at full throttle", absf(linear_to_db(_rms(more) / _rms(none))) > 0.3 and is_finite(_rms(none)) and _rms(none) > 0.05,
		"%.1f / %.1f dB" % [linear_to_db(_rms(more)), linear_to_db(_rms(none))])
	for k in EngineSim.TUNE.size(): s.call("tune", float(k), 1.0)
	s.call("drive", 4000.0, 1.0, 0.0, 0.05, 0.0); _pull(p, 120)
	var high := func() -> float: var b := _pull(p, 60); return linear_to_db(_rms(_above(_above(b, 1000.0), 1000.0)) / _rms(b))
	var lit: float = high.call()
	s.call("tune", 7.0, 0.0); _pull(p, 120)                    # stays off below: the rasp alone
	var dull: float = high.call()
	_ok("Outside brightness: 100 % brighter than 0", lit > dull + 3.0, "above 1 kHz %.0f / %.0f dB" % [lit, dull])
	var bright := PackedFloat64Array()
	for r: float in [0.0, 1.0, 2.0]:
		s.call("tune", 5.0, r); _pull(p, 120)
		var b := _pull(p, 60); bright.append(linear_to_db(_rms(_above(_above(b, 1000.0), 1000.0)) / _rms(b)))
	_ok("Rasp: 0 / 100 / 200 % brighter each time", bright[1] > bright[0] + 3.0 and bright[2] > bright[1] + 3.0, "above 1 kHz %.0f / %.0f / %.0f dB" % [bright[0], bright[1], bright[2]])
	s.call("view", 1.0, 0.0, 1.0); bright.clear(); var level := PackedFloat64Array()
	for d: float in [1.0, 0.75, 0.0]:
		s.call("view", 1.0, 0.0, d); _pull(p, 120)
		var b := _pull(p, 60); bright.append(linear_to_db(_rms(_above(_above(b, 1000.0), 1000.0)) / _rms(b))); level.append(linear_to_db(_rms(b)))
	_ok("Cabin damping: 100 / 75 / 0 % opens the cabin, about the same level", bright[1] > bright[0] + 2.0 and bright[2] > bright[1] + 1.0 and absf(level[2] - level[0]) < 2.0,
		"above 1 kHz %.0f / %.0f / %.0f dB, level %.1f / %.1f / %.1f dB" % [bright[0], bright[1], bright[2], level[0], level[1], level[2]])
	p.stop()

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
