extends SceneTree
# Output levels of the full field (docs/SOUND.md "Listener" and "Headroom"), headless. Headless Godot has no mixer
# (CarSound does not even start its players there), so no bus peak can be read: the levels below are COMPUTED from the
# voices' volume_db, the Godot max_distance fade, the sample peaks, the bus gains and the static curve of the
# opponents' compressor, per stereo channel (a centred voice at unity after the pan-law amplifier, a voice to the side
# up to +1.9 dB on the near ear: measured, SOUND.md section 3). Nothing is heard; the mix is tuned by ear.
# 1. Listener: in the chase view it sits on the player's car (the driver's head, main.listener_head()) with the camera's
#    orientation (in the views from the seat: the camera); the player's own voices are heard exactly as from the camera
#    (engine volume_db = the logic dB plus the distance law at the camera distance, what main's code before the listener
#    change did). 1b: every opponent voice is
#    quieter by CarSound.view_db = the own engine's level in this view minus in the cockpit (0 in the views from the seat).
# 2. Behind vs beside: an opponent engine 5 m behind the listener is not louder than the same engine 5 m beside it.
# 3. Headroom: from the grid through the start (the player at full throttle from the green light, the 7 opponents
#    around it) the estimated peak at the Master bus, before the limiter (coherent sum = every sample peak in phase, the
#    worst case; power sum = uncorrelated, typical), and the hard limiter on Master (last effect, ceiling < 0 dBFS),
#    so no output peak above 0 dBFS.
#   Godot --headless --path . -s res://verify/sound_levels.gd -- --track=AL1 --field --race --cam=3
var main: Node
var f := 0
var ok := true
var ticks := 0
var go_tick := -1
var peak_cache := {}
var worst := {}               # the frame with the highest coherent Master estimate
var max_power := -80.0
var max_opp_in := -80.0
var max_gr := 0.0
var max_grc := 0.0
var max_one := -80.0
var max_opp_pw := -80.0
var listener_res := ""
var prev_view_db := 99.0
const RUN_TICKS := 420        # about 3 s of countdown, then 11 s of race

func _initialize() -> void:
	var sc: PackedScene = load(ProjectSettings.get_setting("application/run/main_scene"))
	main = sc.instantiate()
	root.add_child(main)

func _process(_d: float) -> bool:
	f += 1
	if f == 2: (main.get("car") as CarModel).ticked.connect(func() -> void: ticks += 1)
	if f < 30: return false
	var rs: RaceStart = main.get("race_start")
	if rs.intro: rs.end_intro()                       # the chase view, not the start camera
	if f < 40: return false
	var vd: float = CarSound.view_db
	if listener_res == "" and absf(vd - prev_view_db) > 1e-5 and f < 600:   # the view attenuation eased in
		prev_view_db = vd; return false
	if listener_res == "":
		_listener_checks()
		_behind_beside()
	if go_tick < 0 and not rs.counting():
		go_tick = ticks; Input.action_press("throttle")
	_headroom()
	if ticks < RUN_TICKS: return false
	Input.action_release("throttle")
	_report()
	return true

func _listener_pos() -> Vector3:
	var l := root.get_audio_listener_3d()
	return l.global_position if l != null else root.get_camera_3d().global_position

## 1. Where the listener is and the own engine's level against the camera distance law.
func _listener_checks() -> void:
	var cam: Camera3D = main.get("cam")
	var snd: CarSound = main.get("snd")
	var l := root.get_audio_listener_3d()
	var shift: Vector3 = snd.get("listen_shift") if snd.get("listen_shift") != null else Vector3.ZERO
	var v := snd.engine_on if snd.engine_on.logic_db >= snd.engine_off.logic_db else snd.engine_off   # the louder loop
	var real_pos := v.player.global_position - shift              # where the engine is on the drawn car
	var d_cam := real_pos.distance_to(cam.global_position)
	var want := maxf(v.logic_db + linear_to_db(minf(1.0, CarSound.REF_DISTANCE / d_cam)), -80.0)
	var own_ok := absf(v.player.volume_db - want) < 0.05 and absf(v.dist - d_cam) < 0.01
	var head_ok := false
	var where := "camera (no AudioListener3D)"
	if l != null:
		var head: Vector3 = (main.get("body") as Node3D).global_transform * main.call("listener_head")
		if main.get("listen_at_cam"): head = cam.global_position     # views from the seat: the camera
		head_ok = l.global_position.distance_to(head) < 0.01 and l.global_basis.is_equal_approx(cam.global_basis) \
				and l.doppler_tracking == AudioListener3D.DOPPLER_TRACKING_IDLE_STEP and l.is_current()
		where = "%s %s (camera %.1f m away), doppler %d" % ["camera" if main.get("listen_at_cam") else "player's head", head_ok, l.global_position.distance_to(cam.global_position),
				l.doppler_tracking]
	listener_res = "cam mode %d, listener at %s; own %s %.2f dB (logic %.2f dB, %.2f m to the camera, the camera law %.2f dB) %s" % [
		main.get("cam_mode"), where, v.name, v.player.volume_db, v.logic_db, d_cam, want, own_ok]
	var good := own_ok and head_ok and not (main.get("mirror_vp") as SubViewport).audio_listener_enable_3d
	print("%s listener: %s" % ["PASS" if good else "FAIL", listener_res])
	ok = good and ok
	# 1b. the outside views quieter for every car: the own engine's level here minus in the cockpit (the player's law
	#     incl. Godot's max_distance fade, at the engine-to-camera vs engine-to-head distance) = the opponents' view_db
	var hd: Vector3 = (main.get("body") as Node3D).global_transform * main.call("listener_head")
	var d_seat := real_pos.distance_to(hd)
	var own_diff := v.player.volume_db + linear_to_db(1.0 - d_cam / CarSound.MAX_DISTANCE) \
			- (v.logic_db + linear_to_db(minf(1.0, CarSound.REF_DISTANCE / d_seat)) + linear_to_db(1.0 - d_seat / CarSound.MAX_DISTANCE))
	if main.get("listen_at_cam"): own_diff = 0.0                 # views from the seat: the cockpit's own mix
	var opp_res := "no opponent voice playing"; var opp_ok := true
	for o: Opponent in main.get("opponents"):
		var ov := o.sound.engine_on if o.sound != null else null
		if ov != null and ov.slot >= 0 and ov.logic_db > -80.0:
			var att := ov.player.volume_db - CarSound.opponent_db(ov.logic_db, ov.dist)
			opp_ok = absf(att - own_diff) < 0.1
			opp_res = "%s engine %+.2f dB below its distance law" % [o.car_id, att]
			break
	var view_ok := opp_ok and absf(CarSound.view_db - own_diff) < 0.1
	print("%s view attenuation: cam mode %d, own engine here vs cockpit %+.2f dB (%.2f m to the camera, %.2f m to the head), view_db %+.2f dB, %s" % [
		"PASS" if view_ok else "FAIL", main.get("cam_mode"), own_diff, d_cam, d_seat, CarSound.view_db, opp_res])
	ok = view_ok and ok

## 2. A DVIPER engine (opponent voice set) at 5 m behind and 5 m beside the listener: volume_db by the distance law,
##    plus the stereo side gain on the near ear (+1.9 dB fully to one side, 0 dB centred).
func _behind_beside() -> void:
	var l := root.get_audio_listener_3d()
	var lb: Basis = l.global_basis if l != null else root.get_camera_3d().global_basis
	var lp := _listener_pos()
	var s := CarSound.new(false); main.add_child(s); s.car = main.get("car"); s.load_car("DVIPER")
	var res := {}
	for k: String in ["behind", "beside", "ahead"]:
		var dir: Vector3 = {"behind": lb.z, "beside": lb.x, "ahead": -lb.z}[k]
		s.global_position = lp + dir.normalized() * 5.0 - s.global_basis * s.engine_on.player.position
		s._loop(s.engine_on, SoundLogic.SLOT_ENGINE_ON, 100, 64)
		res[k] = s.engine_on.player.volume_db + _side_db(s.engine_on.player.global_position)
	var cam_d: float = (_listener_pos() + lb.z * 5.0).distance_to((main.get("cam") as Camera3D).global_position)
	var good: bool = res.behind <= res.beside + 0.01 and absf(res.behind - res.ahead) < 0.01
	print("%s behind vs beside: engine at 5 m behind %.2f dB, beside %.2f dB (near ear), ahead %.2f dB; with the camera as the listener the one behind would be %.1f m away (%.2f dB)" % [
		"PASS" if good else "FAIL", res.behind, res.beside, res.ahead, cam_d,
		CarSound.opponent_db(s.engine_on.logic_db, cam_d)])
	ok = good and ok
	# 2b. the opponents' distance law (main's 5e7c3de tuning) at 16 / 50 / 150 m ahead, full throttle (logic 127): the
	#     per-channel level of a centred voice (volume_db - view_db + the max_distance fade; the pan-law amplifier undoes Godot's
	#     centre loss) against main before the merge (old OpponentSound: Godot's inverse model, unit_size 16, volume
	#     -3 dB, max_db +1, max_distance 400, the centre loss uncompensated) and against the shared law it replaces
	var rows := []; var law_ok := true
	for d: float in [16.0, 50.0, 150.0]:
		s.global_position = lp - lb.z * d - s.global_basis * s.engine_on.player.position
		s._loop(s.engine_on, SoundLogic.SLOT_ENGINE_ON, 127, 64)
		var vd := s.engine_on.dist
		var now := s.engine_on.player.volume_db - CarSound.view_db + linear_to_db(maxf(1.0 - vd / s.engine_on.player.max_distance, 1e-6))
		var lg := s.engine_on.logic_db
		var old_main := minf(lg - 3.0 + linear_to_db(16.0 / vd), 1.0) + linear_to_db(1.0 - vd / 400.0) - 3.0103
		var shared := lg + linear_to_db(minf(1.0, CarSound.REF_DISTANCE / vd)) + linear_to_db(1.0 - vd / CarSound.MAX_DISTANCE)
		rows.append("%d m %.2f dB (main before the merge %.2f, shared law %.2f; shelf %.1f dB)" % [d, now, old_main, shared,
			s.engine_on.player.attenuation_filter_db * (1.0 - minf(1.0, db_to_linear(s.engine_on.player.volume_db) * (1.0 - vd / 400.0)))])
		law_ok = law_ok and absf(now - old_main) < 0.5
	print("%s opponents' distance law: %s" % ["PASS" if law_ok else "FAIL", ", ".join(rows)])
	ok = law_ok and ok
	s.silence(); s.queue_free()

## Near-ear gain of a voice at `p` (dB): 0 centred (after the pan-law amplifier), +1.9 dB fully to one side (measured).
func _side_db(p: Vector3) -> float:
	var l := root.get_audio_listener_3d()
	var t: Transform3D = l.global_transform if l != null else root.get_camera_3d().global_transform
	var d := t.affine_inverse() * p
	if d.length() < 0.001: return 0.0
	return 1.9 * absf(d.x) / d.length()

## Linear gain of a bus's own volume (0 if muted).
func _bus_gain(b: StringName) -> float:
	var i := AudioServer.get_bus_index(b)
	if i < 0: return 1.0
	return 0.0 if AudioServer.is_bus_mute(i) else db_to_linear(AudioServer.get_bus_volume_db(i))

## Peak of a sample (0..1).
func _peak(st: AudioStreamWAV) -> float:
	if peak_cache.has(st): return peak_cache[st]
	var d := st.data; var p := 0
	if st.format == AudioStreamWAV.FORMAT_8_BITS:
		for k in d.size(): p = maxi(p, absi(d.decode_s8(k)))
		peak_cache[st] = p / 128.0
	else:
		for k in range(0, d.size() - 1, 2): p = maxi(p, absi(d.decode_s16(k)))
		peak_cache[st] = p / 32768.0
	return peak_cache[st]

## The opponents' compressor, static curve (no attack / release): gain in dB for an input level in dB.
func _comp_db(in_db: float) -> float:
	var i := AudioServer.get_bus_index(&"Opponents")
	if i < 0: return 0.0
	var c := AudioServer.get_bus_effect(i, 0) as AudioEffectCompressor
	if c == null or not AudioServer.is_bus_effect_enabled(i, 0): return 0.0
	var red := 0.0
	if in_db > c.threshold: red = (in_db - c.threshold) * (1.0 - 1.0 / c.ratio)
	return c.gain - red

## 3. One frame's estimate per channel (every voice on its louder ear): at the group buses a centred voice is at
##    -3.01 dB (Godot's pan law), one fully to the side at -1.1 dB. The opponent groups sum into Opponents (compressor,
##    its static curve on that sum), then everything into SFX ("Sound effects volume", the +3.01 dB pan-law amplifier)
##    and Master. Coherent = every sample peak in phase (the bound), power = uncorrelated (typical); each gets the
##    compressor gain of its own level.
func _headroom() -> void:
	var sounds: Array = [main.get("snd")]
	for o: Opponent in main.get("opponents"): if o.sound != null: sounds.append(o.sound)
	var opp := Vector2.ZERO; var rest := Vector2.ZERO  # x = coherent amplitude, y = power
	var one := 0.0                                     # the loudest single opponent (coherent)
	for s: CarSound in sounds:
		var own := 0.0
		for v: CarSound.Voice in s._voices():
			if v.slot < 0 or v.player.stream == null: continue
			var p := v.player
			var a := db_to_linear(p.volume_db) * maxf(0.0, 1.0 - v.dist / p.max_distance) * _peak(p.stream) \
					* db_to_linear(_side_db(p.global_position) - 3.0103) * _bus_gain(p.bus)
			if p.bus in SoundBuses.OUTSIDE_GROUPS: opp += Vector2(a, a * a); own += a
			else: rest += Vector2(a, a * a)
		one = maxf(one, own)
	var opp_in := _db(opp.x); var opp_pw := _db(sqrt(opp.y))
	var gc := _comp_db(opp_in); var gp := _comp_db(opp_pw)
	var out := _bus_gain(SoundBuses.SFX) * db_to_linear(SoundBuses.PAN_LAW_DB)
	var coh := _db((opp.x * db_to_linear(gc) + rest.x) * out)
	var pw := _db(sqrt(opp.y * db_to_linear(2.0 * gp) + rest.y) * out)
	max_power = maxf(max_power, pw); max_opp_in = maxf(max_opp_in, opp_in); max_gr = minf(max_gr, gp)
	max_one = maxf(max_one, _db(one)); max_opp_pw = maxf(max_opp_pw, opp_pw); max_grc = minf(max_grc, gc)
	if worst.is_empty() or coh > worst.coh:
		worst = {"coh": coh, "power": pw, "opp_in": opp_in, "opp_pw": opp_pw, "gc": gc, "gp": gp,
			"rest": _db(rest.x * out), "tick": ticks, "go": go_tick}

func _db(a: float) -> float:
	return linear_to_db(a) if a > 0.0 else -80.0

func _report() -> void:
	var i := AudioServer.get_bus_index(&"Master")
	var n := AudioServer.get_bus_effect_count(i)
	var lim := AudioServer.get_bus_effect(i, n - 1) as AudioEffectHardLimiter if n > 0 else null
	var lim_ok := lim != null and AudioServer.is_bus_effect_enabled(i, n - 1) and lim.ceiling_db < 0.0 and lim.pre_gain_db == 0.0
	print("  worst frame (tick %d, green at %d): Opponents bus in %.1f dB coherent / %.1f dB power (compressor %+.1f / %+.1f dB), the rest at Master %.1f dB; Master before the limiter: coherent %.1f dBFS, power %.1f dBFS" % [
		worst.tick, worst.go, worst.opp_in, worst.opp_pw, worst.gc, worst.gp, worst.rest, worst.coh, worst.power])
	print("  over the run: Opponents bus in max %.1f dB coherent / %.1f dB power, the loudest single opponent %.1f dB; compressor max %+.1f dB (coherent) / %+.1f dB (power); Master power max %.1f dBFS" % [
		max_opp_in, max_opp_pw, max_one, max_grc, max_gr, max_power])
	var good := lim_ok and go_tick >= 0 and (main.get("opponents") as Array).size() >= 1
	print("%s headroom: hard limiter last on Master %s (ceiling %.1f dBFS): no output peak above 0 dBFS; %d opponents" % [
		"PASS" if good else "FAIL", lim_ok, lim.ceiling_db if lim != null else 0.0, (main.get("opponents") as Array).size()])
	ok = good and ok
	print("sound_levels: PASS" if ok else "sound_levels: FAIL")
	quit(0 if ok else 1)
