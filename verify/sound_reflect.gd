extends SceneTree
# The own engine's and road noise's echoes from the reflection table (engine_echoes.gd, docs/SOUND.md "Reflections:
# engine echoes").
# Headless; part 1 values only, part 2 a real mix through Godot's dummy driver (about 10 s).
# 1. AL1 with the cockpit's geometry (engine 1.3 m ahead and 0.5 m up, the camera 0.4 m left and 1.0 m up of the car's
#    road point), after 1 s of updates:
#    - the first tunnel (nodes 1596-1607: walls 10 m both sides, ceiling 8 m): all three echoes active, the sides'
#      delays 2 x 10 m / 343 m/s = 58.3 ms (+-3 ms: the engine and the ear are not on the wall's normal), the
#      ceiling's (8 m: image 15.5 m up, ear 1.0 m) 42.5 ms; the portal node 1596 has its walls at 7.7 / 8.1 m in the
#      table: the sides there at 2 x the table's distance / 343 m/s (+-3), the delays of the active lines at their targets,
#      every level between -30 dB and ECHO_MAX_DB relative to the engine's logic level;
#    - the open valley (464-476): every echo silent;
#    - the right fence (81-115): the right echo active (quieter than a tunnel wall: its height 1.0 m), the left one as
#      the table (none there: silent);
#    - AL1's finish banner (node 1901, a bitmap 1.5 m "ceiling"): no ceiling echo;
#    - TR3's grid sprites reaching into the road (nodes 24, 29: bitmap closer than the verge): no right echo;
#    - Reflections off (EngineEchoes.enabled false) in the tunnel: every echo silent after 1 s;
#    - CarSound forwards the engine voices' and the wind / road-noise voice's logic level and pitch to the echoes (a few
#      ticks of a DVIPER at speed);
#    - the road-noise copies: the same echo at ECHO_ROAD_LEVEL_DB - ECHO_LEVEL_DB against the engine's, the Road Noise
#      group slider on them (its default 70 %), not the Player Engine one; the ceiling's copies centred (panning 0), the
#      sides' at the stereo width.
# 2. Click test: a 220 Hz sine as the engine and as the road noise (both sources) through the right echo, captured after
#    the Reflections bus (AudioEffectCapture), while the wall's distance sweeps 2 -> 30 m and back (4 s each way) and
#    then jumps (30 -> 6 m, wall gone, 12 m). A step in the signal (a delay tap moved under signal) shows as a second
#    difference far above the sine's own (A (2 pi f / fs)^2); PASS when the largest one is below 10 x that bound of the
#    peak amplitude, i.e. no step above 1 % of the echo's peak (a delay tap moved under signal measured about 1000 x on
#    2026-12-16; a low-pass cutoff moved under signal 2 ... 10 x, until 2026-12-28; the level ramps and crossfades leave
#    about 1 ... 2.5 x, more when the dummy driver's blocks bunch several frames). The tone is not looped: a WAV's loop point clicks.
# 3. Cost: microseconds per EngineEchoes.update() (18 echo voices: 3 sources x 2 lines x 3 sides; 6 delay buses).
#   Godot --headless --path . -s res://verify/sound_reflect.gd
var ok := true
var refl: TrackReflect
var road: TrackRoad
var ech: EngineEchoes
var cap: AudioEffectCapture
var data := PackedVector2Array()
var t := 0.0
var phase := 0
var peak := 0.0
var update_us := 0.0
var updates := 0
var costs: Array = []

func _check(name: String, good: bool, info := "") -> void:
	print("%s %s%s" % ["PASS" if good else "FAIL", name, "  " + info if info != "" else ""])
	ok = ok and good

## The echoes' targets at node `f` (centre line) with the cockpit's geometry.
func _targets(f: float) -> Array:
	var i := floori(f)
	var r := road.right[road.node(i)]
	var n := road.plane(i).normal
	var a := road.pos[road.node(i)]
	var fwd := (road.pos[road.node(i + 1)] - a).normalized()
	var eng := a + n * CarSound.ENGINE_Y + fwd * CarSound.ENGINE_Z_DEFAULT
	var cam := a + n * 1.0 - r * 0.4
	return EngineEchoes.targets(refl.at(f, 0.0), 0.0, Vector2(road.verge_l[i], road.verge_r[i]), eng, cam, a, r, n)

## 1 s of updates at 60 Hz at node `f`; the echoes' state.
func _settle(f: float) -> Array:
	var tg := _targets(f)
	for k in 60: ech.update(1.0 / 60.0, tg)
	return ech.state()

func _initialize() -> void:
	road = TrackRoad.load_json(GamePaths.road_json("AL1"))
	refl = TrackReflect.load_track(GamePaths.TRACKS, "AL1")
	ech = EngineEchoes.new(); root.add_child(ech)
	ech.src_db[0] = 0.0
	var tun_ok := true; var tun := []
	for node in range(1596, 1608):
		var st := _settle(float(node))
		var good := true
		for s: Dictionary in st:
			good = good and s.active and s.db <= EngineEchoes.ECHO_MAX_DB + 0.01 and s.db >= -30.0 \
					and absf(s.ms - s.target_ms) <= EngineEchoes.ECHO_DELAY_STEP_MS + 0.01
		# the sides at 2 x the table's distance / 343 m/s (10 m: 58.3 ms; the portal node 1596 7.7 ... 8.1 m)
		good = good and absf(st[0].ms - 2000.0 * refl.left_d[node] / 343.0) < 3.0 \
				and absf(st[1].ms - 2000.0 * refl.right_d[node] / 343.0) < 3.0 and absf(st[2].ms - 42.5) < 3.0
		tun_ok = tun_ok and good
		if node == 1596 or node == 1601 or node == 1607 or not good:
			tun.append("%d: %s" % [node, _fmt(st)])
	_check("tunnel", tun_ok, "; ".join(tun))
	var open_ok := true
	for node in range(464, 477):
		for s: Dictionary in _settle(float(node)): open_ok = open_ok and not s.active and s.db <= -80.0
	_check("open road", open_ok, "nodes 464-476: %s" % _fmt(ech.state()))
	var fence_ok := true; var fence := []
	for node in range(81, 116):
		var st := _settle(float(node))
		var left_table := refl.left_d[node] >= 0.0
		fence_ok = fence_ok and st[1].active and st[1].db < st[0].db + 100.0 and st[0].active == left_table
		if node == 81 or node == 100 or node == 115: fence.append("%d: %s" % [node, _fmt(st)])
	_check("fence", fence_ok, "; ".join(fence))
	var banner := _settle(1901.0)
	_check("finish banner", not banner[2].active and refl.up_d[1901] > 0.0 and refl.up_d[1901] < EngineEchoes.ECHO_MIN_CEILING_M,
			"table ceiling %.1f m kind %d -> %s" % [refl.up_d[1901], refl.up_k[1901], _fmt(banner)])
	# TR3's grid: two sprites reach into the road (right side, nodes 24 and 29, inside the verge): no echo from them
	var al1 := [road, refl]
	road = TrackRoad.load_json(GamePaths.road_json("TR3")); refl = TrackReflect.load_track(GamePaths.TRACKS, "TR3")
	var spr := [_settle(24.0), _settle(29.0)]
	var spr_ok: bool = not spr[0][1].active and not spr[1][1].active and refl.right_k[24] == 4 and refl.right_d[24] < road.verge_r[24]
	_check("sprites in the road", spr_ok, "TR3 24: table right %.1f m kind %d (verge %.1f m) -> %s; 29: %.1f m -> %s" % [
			refl.right_d[24], refl.right_k[24], road.verge_r[24], _fmt(spr[0]), refl.right_d[29], _fmt(spr[1])])
	road = al1[0]; refl = al1[1]
	EngineEchoes.enabled = false
	var off := _settle(1600.0)
	EngineEchoes.enabled = true
	var off_ok := true
	for s: Dictionary in off: off_ok = off_ok and not s.active
	_check("off", off_ok, "tunnel with Reflections off: %s" % _fmt(off))
	# CarSound forwards the engine voices
	var car := CarModel.new(); car.start_in_gear = true
	car.load_pbs(JSON.parse_string(FileAccess.get_file_as_string(GamePaths.car_json("DVIPER"))))
	car.set_track(road)
	var me := CarSound.new(); root.add_child(me); me.car = car; me.load_car("DVIPER")
	var e2 := EngineEchoes.new(); root.add_child(e2); me.echoes = e2
	car.set_speed(54.0); car.speed_est = 54.0
	for k in 3: me.tick()
	var r := EngineEchoes.SRC_ROAD
	_check("forwarded", absf(e2.src_db[0] - me.engine_on.logic_db) < 0.001 and absf(e2.src_db[1] - me.engine_off.logic_db) < 0.001 \
			and is_equal_approx(e2.src_pitch[0], me.engine_on.player.pitch_scale) and me.engine_off.logic_db > -80.0 \
			and absf(e2.src_db[r] - me.wind.logic_db) < 0.001 and is_equal_approx(e2.src_pitch[r], me.wind.player.pitch_scale) \
			and me.wind.logic_db > -80.0 and e2.src_stream[r] == me.wind.player.stream,
			"engine on %.1f / %.1f dB, off %.1f / %.1f dB, pitch %.3f / %.3f; wind %.1f / %.1f dB, pitch %.3f / %.3f" % [
			me.engine_on.logic_db, e2.src_db[0], me.engine_off.logic_db, e2.src_db[1], me.engine_on.player.pitch_scale,
			e2.src_pitch[0], me.wind.logic_db, e2.src_db[r], me.wind.player.pitch_scale, e2.src_pitch[r]])
	# the road copies: level offset, Road Noise slider, ceiling centred
	e2.src_db[0] = 0.0; e2.src_db[r] = 0.0
	var tg := _targets(1601.0)
	for k in 60: e2.update(1.0 / 60.0, tg)
	var road_ok := true; var road_info := []
	var off_db := EngineEchoes.ECHO_ROAD_LEVEL_DB - EngineEchoes.ECHO_LEVEL_DB
	for j in 3:
		var ln: EngineEchoes.Line = e2.echoes[j].lines[e2.echoes[j].active]
		var pe: AudioStreamPlayer3D = ln.players[0]; var pr: AudioStreamPlayer3D = ln.players[r]
		var want := off_db + linear_to_db(SoundBuses.group(SoundBuses.ROAD_NOISE) / SoundBuses.group(SoundBuses.PLAYER_ENGINE))
		var ps_want := 0.0 if j == 2 else CarSound.stereo_width / CarSound.global_panning()
		road_ok = road_ok and absf(pr.volume_db - pe.volume_db - want) < 0.01 and pe.volume_db > -40.0 \
				and is_equal_approx(pr.panning_strength, ps_want) and is_equal_approx(pe.panning_strength, ps_want)
		road_info.append("%s engine %.1f road %.1f dB (panning %.2f)" % [EngineEchoes.SIDES[j], pe.volume_db, pr.volume_db,
				pr.panning_strength * CarSound.global_panning()])
	SoundBuses.set_group(SoundBuses.ROAD_NOISE, 0.0)
	e2.update(1.0 / 60.0, tg)
	var muted := (e2.echoes[0].lines[e2.echoes[0].active].players[r] as AudioStreamPlayer3D).volume_db <= -80.0
	SoundBuses.reset_groups()
	_check("road copies", road_ok and muted, "tunnel node 1601, both logic 0 dB: %s; Road Noise 0 %%: silent %s" % [
			", ".join(road_info), muted])
	me.queue_free(); e2.queue_free()
	_click_setup()

## 2. The click test: a fresh EngineEchoes fed by a 220 Hz sine, the right echo only, captured after Reflections.
func _click_setup() -> void:
	ech.queue_free()
	Engine.max_fps = 60
	# 14 s, not looped (a loop point of the WAV clicks by itself)
	var rate := 44100; var n := rate * 14
	var b := PackedByteArray(); b.resize(n * 2)
	for i in n: b.encode_s16(i * 2, int(16000.0 * sin(TAU * 220.0 * i / rate)))
	var w := AudioStreamWAV.new(); w.format = AudioStreamWAV.FORMAT_16_BITS; w.mix_rate = rate; w.data = b
	var bi := AudioServer.get_bus_index(SoundBuses.REFLECTIONS)
	cap = AudioEffectCapture.new(); cap.buffer_length = 2.0
	AudioServer.add_bus_effect(bi, cap, AudioServer.get_bus_effect_count(bi))
	var cam := Camera3D.new(); root.add_child(cam); cam.current = true
	EngineEchoes.force_play = true
	ech = EngineEchoes.new(); root.add_child(ech)
	ech.set_meta("tone", w)

## The wall's distance (m, -1 = none) at time `s` of the click test.
func _wall(s: float) -> float:
	if s < 4.0: return lerpf(2.0, 30.0, s / 4.0)
	if s < 8.0: return lerpf(30.0, 2.0, (s - 4.0) / 4.0)
	if s < 9.0: return 30.0
	if s < 10.0: return 6.0
	if s < 10.5: return -1.0
	return 12.0

func _process(dt: float) -> bool:
	if phase == 0:
		phase = 1
		ech.start(0, ech.get_meta("tone")); ech.follow(0, 1.0, 0.0)
		ech.start(EngineEchoes.SRC_ROAD, ech.get_meta("tone")); ech.follow(EngineEchoes.SRC_ROAD, 1.0, -6.0)
		return false
	t += dt
	var d := _wall(t)
	var s := {"left": -1.0, "right": d, "right_h": 8.0, "right_a": 90.0, "right_k": 1, "up": -1.0}
	var tg := EngineEchoes.targets(s, 0.0, Vector2(5, 5), Vector3(0, 0.5, -1.3), Vector3.ZERO, Vector3(0, -1, 0),
			Vector3(1, 0, 0), Vector3(0, 1, 0))
	var t0 := Time.get_ticks_usec()
	ech.update(dt, tg)
	var us := Time.get_ticks_usec() - t0
	update_us += us; updates += 1; costs.append(us)
	var a := cap.get_frames_available()
	if a > 0: data.append_array(cap.get_buffer(a))
	if t < 12.0: return false
	var fs := AudioServer.get_mix_rate()
	var k := pow(TAU * 220.0 / fs, 2.0)
	var worst := 0.0; var at := 0
	for i in data.size(): peak = maxf(peak, maxf(absf(data[i].x), absf(data[i].y)))
	for i in range(1, data.size() - 1):
		for c in 2:
			var dd := absf(data[i + 1][c] - 2.0 * data[i][c] + data[i - 1][c])
			if dd > worst: worst = dd; at = i
	var bound := peak * k

	var ratio := worst / maxf(bound, 1e-9)
	_check("clicks", data.size() > int(fs * 10.0) and peak > 0.01 and ratio < 10.0,
			"%.1f s captured, peak %.3f (%.1f dBFS), largest second difference %.6f = %.2f x the sine's own bound %.6f (at %.2f s)" % [
			data.size() / fs, peak, linear_to_db(peak), worst, ratio, bound, at / fs])
	costs.sort()
	print("INFO cost: EngineEchoes.update() median %d us, mean %.1f us, max %d us over %d frames (18 echo voices, 6 delay buses)" % [
			costs[costs.size() / 2], update_us / updates, costs[-1], updates])
	EngineEchoes.force_play = false
	ech.queue_free()
	print("sound_reflect: PASS" if ok else "sound_reflect: FAIL")
	quit(0 if ok else 1)
	return true

func _fmt(st: Array) -> String:
	var p := []
	for s: Dictionary in st:
		p.append("%s %s" % [s.side, "%.1f ms %.1f dB" % [s.ms, s.db] if s.active else "-"])
	return ", ".join(p)
