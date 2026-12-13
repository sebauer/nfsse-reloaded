extends SceneTree
# The buses and mixer sliders (sound_buses.gd, docs/SOUND.md section 2), headless: values only, nothing is heard.
# 1. Layout: SFX sends to Master, every group (9: Road Noise next to Ambient, the Opponents master last) to SFX, except
#    the three opponent groups: to Opponents (its compressor, COMP_*, and the opponents' master slider), which sends to
#    SFX (created once); the hard limiter is the last effect on Master; the voices of the player's and an
#    opponent's CarSound sit on their groups' buses (wind on Road Noise, roadside on Ambient). Defaults: every group
#    100 % = 0 dB except Road Noise 70 % = -3.10 dB; --vol-road-noise= and --vol-opponents=<percent> are parsed
#    (apply_cmdline).
# 2. A group at 0 % is muted (silent), 50 / 100 / 200 % = -6 / 0 / +6 dB; the effects volume 0 mutes SFX, 127 = the
#    fixed mix trim MIX_TRIM_DB (-6 dB).
# 3. The cabin low-pass on the opponent groups follows the player's cockpit view: the player car's first tick sets it at
#    once (on, at CABIN_CUTOFF_HZ); a switch out sets the target and fades (half way: the cutoff at the logarithmic
#    middle, still on), at the fade's end it is off; back in it is on at once at the open end and reaches
#    CABIN_CUTOFF_HZ after CABIN_FADE_S. The tunnel reverb is on with the full wet level after REVERB_FADE in AL1's
#    tunnel and off again on the open road.
# 3b. Output stage calibration (docs/SOUND.md section 3, "Output stage"): the voices use CarSound's distance law, not
#    Godot's (ATTENUATION_DISABLED, max_db 0); a voice within REF_DISTANCE (3 m) of the camera plays at exactly the
#    logic's level (the cockpit voices: no near boost, no clamp) and next to no distance shelf, one at 2 x REF_DISTANCE
#    at -6.02 dB, one at 4 x REF_DISTANCE at -12.04 dB, with Godot's shelf at (1 - filter_gain) x FILTER_DB (the shelf's
#    own reference FILTER_REF_DISTANCE 6 m: -0.5 dB at 6 m, -12.5 dB at 12 m); SFX carries the +3.01 dB pan-law
#    amplifier; seat_x moves the voice set sideways.
# 3c. Every voice position of the player's car (engine of every car incl. the P911 at -1.7 m, wind, axles incl. the
#    cockpit front squeal's side, horn, shift, wall sides, prop, crash, bridge, roadside loop, tunnel shot to either
#    side) is within REF_DISTANCE of the ear in the views from the seat (the eye 0.9 ... 1.1 m up, centred by seat_x):
#    the cockpit distance gain is 0 dB for every one. Doppler: the player's voices tracking DISABLED, an opponent's
#    IDLE_STEP.
# 4. main.gd's Sound section: one slider per group (the Opponents master included) drives its bus live, "Reset mixer"
#    puts them back to their defaults (100 %, Road Noise 70 %), and the
#    command line default (run with -- --vol-ambient=50) is applied.
#   Godot --headless --path . -s res://verify/sound_mixer.gd -- --vol-ambient=50
var main: Node
var f := 0
var ok := true
var _me: CarSound

func _check(name: String, good: bool, info := "") -> void:
	print("%s %s%s" % ["PASS" if good else "FAIL", name, "  " + info if info != "" else ""])
	ok = ok and good

func _db(b: StringName) -> float:
	return AudioServer.get_bus_volume_db(AudioServer.get_bus_index(b))

func _muted(b: StringName) -> bool:
	return AudioServer.is_bus_mute(AudioServer.get_bus_index(b))

func _initialize() -> void:
	SoundBuses.ensure()
	var layout := AudioServer.get_bus_send(AudioServer.get_bus_index(SoundBuses.SFX)) == &"Master" \
			and SoundBuses.GROUPS.size() == 9 and SoundBuses.GROUPS[6][0] == SoundBuses.AMBIENT \
			and SoundBuses.GROUPS[7][0] == SoundBuses.ROAD_NOISE and SoundBuses.GROUPS[8][0] == SoundBuses.OPPONENTS
	var defaults := true
	# the opponent groups into Opponents (its compressor), that and the rest into SFX; the hard limiter last on Master
	var opp_i := AudioServer.get_bus_index(SoundBuses.OPPONENTS)
	var comp := AudioServer.get_bus_effect(opp_i, 0) as AudioEffectCompressor if opp_i >= 0 else null
	var mi := AudioServer.get_bus_index(&"Master")
	var lim := AudioServer.get_bus_effect(mi, AudioServer.get_bus_effect_count(mi) - 1) as AudioEffectHardLimiter
	layout = layout and opp_i >= 0 and AudioServer.get_bus_send(opp_i) == SoundBuses.SFX and comp != null \
			and AudioServer.is_bus_effect_enabled(opp_i, 0) and is_equal_approx(comp.threshold, SoundBuses.COMP_THRESHOLD_DB) \
			and is_equal_approx(comp.ratio, SoundBuses.COMP_RATIO) and lim != null \
			and absf(lim.ceiling_db - SoundBuses.LIMITER_CEILING_DB) < 0.001 \
			and lim.ceiling_db < 0.0
	for g: Array in SoundBuses.GROUPS:
		var to := SoundBuses.OPPONENTS if g[0] in SoundBuses.OUTSIDE_GROUPS else SoundBuses.SFX
		layout = layout and AudioServer.get_bus_send(AudioServer.get_bus_index(g[0])) == to
		var want := 70.0 if g[0] == SoundBuses.ROAD_NOISE else 100.0
		defaults = defaults and SoundBuses.group(g[0]) == want and absf(_db(g[0]) - linear_to_db(want / 100.0)) < 0.001 \
				and not _muted(g[0])
	var road_db := _db(SoundBuses.ROAD_NOISE)
	SoundBuses.apply_cmdline(PackedStringArray(["--vol-road-noise=40"]))
	var road_cli := is_equal_approx(SoundBuses.group(SoundBuses.ROAD_NOISE), 40.0)
	SoundBuses.apply_cmdline(PackedStringArray(["--vol-opponents=50"]))
	var opp_cli := is_equal_approx(SoundBuses.group(SoundBuses.OPPONENTS), 50.0) and absf(_db(SoundBuses.OPPONENTS) + 6.02) < 0.01
	SoundBuses.reset_groups()
	var buses_once := 0
	for k in AudioServer.bus_count: if AudioServer.get_bus_name(k) == SoundBuses.OPPONENTS: buses_once += 1
	defaults = defaults and absf(road_db + 3.098) < 0.01 and road_cli and SoundBuses.group(SoundBuses.ROAD_NOISE) == 70.0 \
			and opp_cli and absf(_db(SoundBuses.OPPONENTS)) < 0.001 and buses_once == 1
	_check("defaults", defaults, "Road Noise default %.2f dB (70 %%), others 0 dB; --vol-road-noise=40 parsed %s, --vol-opponents=50 %s, reset to 70 / 100 %%; Opponents bus %d x" % [
			road_db, road_cli, opp_cli, buses_once])
	var car := CarModel.new(); car.start_in_gear = true
	car.load_pbs(JSON.parse_string(FileAccess.get_file_as_string("res://cars/DVIPER.json")))
	var road := TrackRoad.load_json("res://tracks/AL1/AL1_road.json")
	car.set_track(road)
	var me := CarSound.new(); root.add_child(me); me.car = car; me.load_car("DVIPER")
	var opp := CarSound.new(false); root.add_child(opp); opp.car = car; opp.load_car("DVIPER")
	var buses_ok := me.engine_on.player.bus == SoundBuses.PLAYER_ENGINE and me.front.player.bus == SoundBuses.PLAYER_TYRES \
			and me.pool[0].player.bus == SoundBuses.PLAYER_FX and me.wind.player.bus == SoundBuses.ROAD_NOISE \
			and me.roadside.player.bus == SoundBuses.AMBIENT and opp.engine_off.player.bus == SoundBuses.OPPONENT_ENGINE \
			and opp.rear.player.bus == SoundBuses.OPPONENT_TYRES and opp.pool[0].player.bus == SoundBuses.OPPONENT_FX \
			and opp.wind.player.bus == SoundBuses.ROAD_NOISE
	_check("layout", layout and buses_ok, "%d buses" % AudioServer.bus_count)
	# 2. levels
	var g := SoundBuses.PLAYER_TYRES
	SoundBuses.set_group(g, 0.0); var zero := _muted(g)
	SoundBuses.set_group(g, 50.0); var half := _db(g)
	SoundBuses.set_group(g, 200.0); var dbl := _db(g)
	SoundBuses.reset_groups()
	var levels := zero and absf(half + 6.02) < 0.01 and absf(dbl - 6.02) < 0.01 and _db(g) == 0.0 and not _muted(g) \
			and absf(_db(SoundBuses.ROAD_NOISE) - linear_to_db(0.7)) < 0.001
	SoundBuses.set_master(0); var m0 := _muted(SoundBuses.SFX)
	SoundBuses.set_master(127); var m127 := _db(SoundBuses.SFX)
	SoundBuses.set_master(100); var m100 := _db(SoundBuses.SFX); SoundBuses.set_master(127)
	_check("levels", levels and m0 and absf(m127 - SoundBuses.MIX_TRIM_DB) < 0.001 \
			and absf(m100 - linear_to_db(100.0 / 127.0) - SoundBuses.MIX_TRIM_DB) < 0.001,
			"0 %% muted %s, 50 %% %.2f dB, 200 %% %.2f dB, effects volume 0 muted %s, 127 %.2f dB, 100 %.2f dB (trim %.1f dB)" % [
			zero, half, dbl, m0, m127, m100, SoundBuses.MIX_TRIM_DB])
	# 3. cabin and reverb
	var lp := func() -> bool:
		return AudioServer.is_bus_effect_enabled(AudioServer.get_bus_index(SoundBuses.OPPONENT_ENGINE), 0)
	var hz := func() -> float:
		return (AudioServer.get_bus_effect(AudioServer.get_bus_index(SoundBuses.OPPONENT_TYRES), 0) as AudioEffectLowPassFilter).cutoff_hz
	me.in_car = true; me.tick()                                   # first tick: at once
	var cab_in: bool = lp.call() and absf(hz.call() - SoundBuses.CABIN_CUTOFF_HZ) < 1.0
	me.in_car = false; me.tick()                                  # a switch out: the target at once, the filter fades
	var out_target: bool = not SoundBuses.cabin and lp.call()
	SoundBuses.update_cabin(SoundBuses.CABIN_FADE_S / 2.0)
	var mid_hz: float = hz.call(); var mid_on: bool = lp.call()
	SoundBuses.update_cabin(SoundBuses.CABIN_FADE_S)
	var cab_out: bool = not lp.call() and SoundBuses.cabin_mix == 0.0
	me.in_car = true; me.tick()                                   # back in: on at once at the open end
	var back_on: bool = lp.call() and absf(hz.call() - SoundBuses.CABIN_OPEN_HZ) < 1.0
	SoundBuses.update_cabin(SoundBuses.CABIN_FADE_S)
	var back_end: bool = lp.call() and absf(hz.call() - SoundBuses.CABIN_CUTOFF_HZ) < 1.0
	me.in_car = false; me.tick(); SoundBuses.update_cabin(SoundBuses.CABIN_FADE_S)
	var fade_ok: bool = out_target and mid_on and absf(mid_hz - sqrt(SoundBuses.CABIN_OPEN_HZ * SoundBuses.CABIN_CUTOFF_HZ)) < 1.0 \
			and back_on and back_end and not lp.call()
	var tunnel := -1
	for s in road.count:
		if TrackModes.is_tunnel(TrackModes.mode_at(road, s)): tunnel = s; break
	car.speed_est = 30.0
	var n := ceili(CarSound.REVERB_FADE * CarModel.TICK)
	car.segment = tunnel - 1; me.tick(); var dry := SoundBuses.reverb_wet_now()
	for k in n: car.segment = tunnel + k; me.tick()
	var wet := SoundBuses.reverb_wet_now()
	for k in n: car.segment = tunnel - 20; me.tick()
	var after := SoundBuses.reverb_wet_now()
	_check("cabin / reverb", cab_in and cab_out and fade_ok and dry == 0.0 and is_equal_approx(wet, SoundBuses.REVERB_WET) and after == 0.0,
			"cabin low-pass cockpit on at once %s, out: target %s, half way %.0f Hz on %s, end off %s, back in at %.0f Hz %s and %.0f Hz after %.2f s %s; reverb wet before the AL1 tunnel (seg %d) %.2f, %d ticks in %.2f, back out %.2f" % [
			cab_in, out_target, mid_hz, mid_on, cab_out, SoundBuses.CABIN_OPEN_HZ, back_on, SoundBuses.CABIN_CUTOFF_HZ,
			SoundBuses.CABIN_FADE_S, back_end, tunnel, dry, n, wet, after])
	# 3c. cockpit distance of every player voice; Doppler tracking player / opponent
	var pos: Array = [CarSound.WIND_POS, CarSound.FRONT_POS, CarSound.REAR_POS, CarSound.HORN_POS, CarSound.SHIFT_POS,
		CarSound.PROP_POS, CarSound.CRASH_POS, CarSound.BRIDGE_POS,
		CarSound.FRONT_POS + Vector3(CarSound.FRONT_SIDE_M, 0, 0), CarSound.FRONT_POS - Vector3(CarSound.FRONT_SIDE_M, 0, 0),
		Vector3(CarSound.WALL_SIDE_M, 0.5, 0.0), Vector3(-CarSound.WALL_SIDE_M, 0.5, 0.0),
		Vector3(CarSound.ROADSIDE_SIDE_M, CarSound.ROADSIDE_Y, 0.0), Vector3(-CarSound.ROADSIDE_SIDE_M, CarSound.ROADSIDE_Y, 0.0),
		Vector3(CarSound.TUNNEL_SHOT_SIDE_M, CarSound.TUNNEL_SHOT_Y, 0.0), Vector3(-CarSound.TUNNEL_SHOT_SIDE_M, CarSound.TUNNEL_SHOT_Y, 0.0)]
	for z: float in CarSound.ENGINE_Z.values() + [CarSound.ENGINE_Z_DEFAULT]: pos.append(Vector3(0.0, CarSound.ENGINE_Y, z))
	var far_d := 0.0; var far_gain := 0.0
	for eye_y: float in [0.9, 1.1]:
		for p: Vector3 in pos:
			var d := p.distance_to(Vector3(0.0, eye_y, 0.0))
			far_d = maxf(far_d, d); far_gain = minf(far_gain, linear_to_db(minf(1.0, CarSound.REF_DISTANCE / d)))
	var dop := true
	for v: CarSound.Voice in me._voices(): dop = dop and v.player.doppler_tracking == AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED
	for v: CarSound.Voice in opp._voices(): dop = dop and v.player.doppler_tracking == AudioStreamPlayer3D.DOPPLER_TRACKING_IDLE_STEP
	_check("cockpit distance / Doppler", far_gain == 0.0 and far_d <= CarSound.REF_DISTANCE and dop,
			"%d player voice positions, the farthest %.2f m from the ear (REF_DISTANCE %.1f m): cockpit distance gain %+.2f dB; Doppler off on the player's %d voices, on on the opponent's %d: %s" % [
			pos.size(), far_d, CarSound.REF_DISTANCE, far_gain, me._voices().size(), opp._voices().size(), dop])
	opp.queue_free()
	_me = me      # 3b runs in the first frame: the nodes are only inside the tree there

## 3b. Output stage (first frame), then main.gd for 4.
func _output_stage() -> void:
	var me := _me
	var cam := Camera3D.new(); root.add_child(cam); cam.current = true
	var v := me.engine_on
	v.player.position = Vector3(0.0, -0.5, 1.4)        # about the cockpit engine (1.47 m)
	me._level(v, 100, 64)
	var near_db := v.player.volume_db - v.logic_db
	var near_shelf := (1.0 - db_to_linear(v.player.volume_db) * (1.0 - v.dist / CarSound.MAX_DISTANCE)) * v.player.attenuation_filter_db
	var far := {}                                     # 2 x and 4 x REF_DISTANCE: level and Godot's shelf
	for k: float in [2.0, 4.0]:
		v.player.position = Vector3(0.0, 0.0, k * CarSound.REF_DISTANCE)
		me._level(v, 100, 64)
		var m := db_to_linear(v.player.volume_db) * (1.0 - v.dist / CarSound.MAX_DISTANCE)
		far[k] = [v.player.volume_db - v.logic_db, (1.0 - m) * v.player.attenuation_filter_db,      # what Godot applies
			(1.0 - CarSound.filter_gain(v.dist)) * CarSound.FILTER_DB]                              # what is wanted
	var far_ok := absf(far[2.0][0] + 6.0206) < 0.001 and absf(far[4.0][0] + 12.0412) < 0.001
	for k: float in far: far_ok = far_ok and absf(far[k][1] - far[k][2]) < 0.01
	var sfx := AudioServer.get_bus_index(SoundBuses.SFX)
	var amp := AudioServer.get_bus_effect(sfx, 1) as AudioEffectAmplify
	me.seat_x = 0.4; var seat := me.position.x; me.seat_x = 0.0
	var out_ok := v.player.attenuation_model == AudioStreamPlayer3D.ATTENUATION_DISABLED and v.player.max_db == 0.0 \
			and absf(near_db) < 0.001 and absf(near_shelf) < 0.2 and far_ok and absf(far[4.0][1] + 12.5) < 0.1 \
			and amp != null \
			and AudioServer.is_bus_effect_enabled(sfx, 1) and absf(amp.volume_db - 3.0103) < 0.001 and absf(seat - 0.4) < 0.001
	_check("output stage", out_ok, "near %+.2f dB shelf %.1f, %.0f m %+.2f dB shelf %.1f dB, %.0f m %+.2f dB shelf %.1f dB, pan law %+.2f dB, seat_x %.1f" % [
			near_db, near_shelf, 2.0 * CarSound.REF_DISTANCE, far[2.0][0], far[2.0][1], 4.0 * CarSound.REF_DISTANCE,
			far[4.0][0], far[4.0][1], amp.volume_db if amp != null else 0.0, seat])
	cam.queue_free(); me.queue_free()
	var sc: PackedScene = load(ProjectSettings.get_setting("application/run/main_scene"))
	main = sc.instantiate()
	root.add_child(main)

func _process(_d: float) -> bool:
	if main == null:
		_output_stage()
		return false
	f += 1
	if f < 10: return false
	var sliders := {}
	var reset: Button = null
	for n: Node in main.find_children("*", "HSlider", true, false):
		for g: Array in SoundBuses.GROUPS:
			if (n as HSlider).tooltip_text.ends_with("bus \"%s\"" % g[0]): sliders[g[0]] = n
	for n: Node in main.find_children("*", "Button", true, false):
		if (n as Button).text.begins_with("Reset mixer"): reset = n
	var cli := is_equal_approx(SoundBuses.group(SoundBuses.AMBIENT), 50.0) and sliders.has(SoundBuses.AMBIENT) \
			and is_equal_approx((sliders[SoundBuses.AMBIENT] as HSlider).value, 50.0)
	var follow := sliders.size() == SoundBuses.GROUPS.size() and reset != null
	if follow:
		for g: Array in SoundBuses.GROUPS:
			(sliders[g[0]] as HSlider).value = 25.0
			follow = follow and absf(_db(g[0]) - linear_to_db(0.25)) < 0.01
			(sliders[g[0]] as HSlider).value = 0.0
			follow = follow and _muted(g[0])
		reset.pressed.emit()
		for g: Array in SoundBuses.GROUPS:
			follow = follow and absf(_db(g[0]) - linear_to_db(g[3] / 100.0)) < 0.001 and not _muted(g[0]) \
					and (sliders[g[0]] as HSlider).value == g[3]
	_check("panel", follow and cli, "%d group sliders, reset button %s, --vol-ambient=50 applied %s" % [sliders.size(), reset != null, cli])
	print("sound_mixer: PASS" if ok else "sound_mixer: FAIL")
	quit(0 if ok else 1)
	return true
