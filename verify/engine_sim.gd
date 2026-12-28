## Live engine simulation (native/engine_sim, docs/SOUND.md "Live engine"), headless:
##   godot --headless --path . -s res://verify/engine_sim.gd -- --check
## Without the build: no class, no error, the player's Viper on its sample loops. With it: the output is finite and
## not silent, the firing orders 2.5 and 5 lie where the rpm puts them, a change of the microphone does not click,
## closed throttle is quieter than full throttle, the thread ends with the stream.
extends SceneTree

var bad := 0

func _ok(what: String, ok: bool, info := "") -> void:
	print("  %s %s%s" % ["ok  " if ok else "FAIL", what, "  (%s)" % info if info != "" else ""])
	if not ok: bad += 1

func _init() -> void:
	_ok("a missing extension is refused quietly", not EngineSim.load_from("res://native/none/none.gdextension"))
	_fallback()
	if EngineSim.available(): _sim()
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
	var s := EngineSim.create()
	s.call("drive", 1500.0, 1.0, 0.0, 0.0, 0.0); s.call("view", 0.0, 0.0); s.call("gains", 1.0, 1.0)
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
	s.call("view", 1.0, SoundBuses.CABIN_FADE_S)
	var change := _step(_pull(p, 60))
	_ok("no click when the microphone changes", change < 1.5 * steady, "largest step %.4f, before %.4f" % [change, steady])
	load_rms = _rms(_pull(p, 100))                       # the same microphone as the closed throttle after it
	s.call("drive", 3000.0, 0.0, 0.0, 0.05, 0.0); _pull(p, 100)
	var coast := _rms(_pull(p, 100))
	_ok("closed throttle is quieter", coast > 1e-4 and coast < 0.7 * load_rms, "%.1f dB, full %.1f dB" % [linear_to_db(coast), linear_to_db(load_rms)])
	p.stop(); p = null
	t = Time.get_ticks_msec(); s = null
	_ok("the thread ends with the stream", Time.get_ticks_msec() - t < 500)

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
