extends SceneTree
# The buses and mixer sliders (sound_buses.gd, docs/SOUND.md section 2), headless: values only, nothing is heard.
# 1. Layout: SFX sends to Master, every group (9: Road Noise next to Ambient, the Opponents master last) to SFX, except
#    the three opponent groups: to Opponents (its compressor, COMP_*, and the opponents' master slider), which sends to
#    SFX (created once), and Player Engine / Tyres / FX and Road Noise: to Cabin (low-pass, low shelf, small-room
#    reverb), which sends to SFX; the hard limiter is the last effect on Master; the voices of the player's and an
#    opponent's CarSound sit on their groups' buses (wind on Road Noise, roadside on Ambient). Defaults: every group
#    100 % = 0 dB except Road Noise 70 % = -3.10 dB; --vol-road-noise= and --vol-opponents=<percent> are parsed
#    (apply_cmdline).
# 2. A group at 0 % is muted (silent), 50 / 100 / 200 % = -6 / 0 / +6 dB; the effects volume 0 mutes SFX, 127 = the
#    fixed mix trim MIX_TRIM_DB (-6 dB).
# 3. The closed-cabin stage follows CarSound.closed_cabin, not in_car (in_car alone, the bumper camera: off): the player
#    car's first tick sets it at once (the low-pass on the opponent groups and Ambient at CABIN_OUTSIDE_CUTOFF_HZ, the
#    Cabin low-pass at CABIN_OWN_CUTOFF_HZ, its low shelf at CABIN_LOW_SHELF_DB, the small room at CABIN_ROOM_WET, the
#    Player FX impact shelf at CABIN_IMPACT_DB); both low-passes first order: their poles recovered from Godot's
#    cutoff / resonance (RBJ biquad, FILTER_6DB = one stage), the response computed from the same coefficients: no
#    peak, 6 dB/octave (2 -> 4 kHz), -3 / -6 / -11 / -14 dB (+-2.5) at 0.5 / 1 / 2 / 4 kHz on the own car; a switch out
#    sets the target and fades (half way: the outside pole at the logarithmic middle, still on), at the fade's end
#    everything is off; back in it is on at once at the neutral end (open cutoff, 0 dB, wet 0), half way at half the
#    dB / wet, and at the constants after CABIN_FADE_S. Cabin damping: 0 % = neutral and off, 50 % = half, 100 % = the
#    constants, 200 % = both cutoffs further down (log, floor CABIN_CUTOFF_MIN_HZ) with the bass shelves and the room
#    still at their 100 % values; --cabin=<percent> parsed.
#    The tunnel reverb is on with the full wet level after REVERB_FADE in AL1's
#    tunnel and off again on the open road.
# 3b. Output stage calibration (docs/SOUND.md section 3, "Output stage"): the voices use CarSound's distance law, not
#    Godot's (ATTENUATION_DISABLED, max_db 0); a voice within REF_DISTANCE (3 m) of the camera plays at exactly the
#    logic's level (the cockpit voices: no near boost, no clamp) and next to no distance shelf, one at 2 x REF_DISTANCE
#    at -6.02 dB, one at 4 x REF_DISTANCE at -12.04 dB, with the real shelf (Godot's x GODOT_SHELF_SCALE) at
#    (1 - filter_gain) x FILTER_DB x distance_damping (the shelf's own reference FILTER_REF_DISTANCE 6 m: -0.5 dB at 6 m,
#    -12.5 dB at 12 m; since 2026-12-15 real dB, before Godot's units = -25 dB real); SFX carries the +3.01 dB pan-law
#    amplifier; seat_x moves the voice set sideways.
#    Stereo width and rear shading (2026-12-15, car_sound.gd STEREO_WIDTH / REAR_*): every voice's effective panning
#    strength (panning_strength x the global 3d_panning_strength) is CarSound.stereo_width (default 0.75), Godot's law
#    then gives >= 12 dB between the channels at 90 degrees and 0 / 0 dB centred (CarSound.pan_db; the law itself was
#    measured once with a headless capture, docs/SOUND.md); an opponent voice 10 m ahead and beside: no rear shading
#    (cutoff FILTER_CUTOFF_HZ, the level as the distance law); 10 m behind: REAR_LEVEL_DB quieter, Godot's shelf deeper by
#    godot_shelf_db(REAR_SHADE_DB) (its units) at a cutoff between REAR_CUTOFF_HZ and FILTER_CUTOFF_HZ; with rear_shading off as
#    ahead; the player's own voice behind the camera: none.
# 3c. Every voice position of the player's car (engine of every car incl. the P911 at -1.7 m, wind, axles incl. the
#    cockpit front squeal's side, horn, shift, wall sides, prop, crash, bridge, roadside loop, tunnel shot to either
#    side) is within REF_DISTANCE of the ear in the views from the seat (the eye 0.9 ... 1.1 m up, centred by seat_x):
#    the cockpit distance gain is 0 dB for every one. Doppler: the player's voices tracking DISABLED, an opponent's
#    IDLE_STEP.
# 4. main.gd's Sound section: one slider per group (the Opponents master included) drives its bus live, "Reset mixer"
#    puts them back to their defaults (100 %, Road Noise 70 %), and the
#    command line default (run with -- --vol-ambient=50) is applied; the "Cabin damping" slider drives cabin_damping,
#    the "Stereo width" slider CarSound.stereo_width, the "Rear shading" checkbox CarSound.rear_shading, the "Distance
#    damping" slider (percent) CarSound.distance_damping, the "Reflections" checkbox EngineEchoes.enabled and the
#    "Reflections level" slider EngineEchoes.level (not touched by "Reset mixer").
#    Layout also: the Reflections bus (cabin low-pass, effect 0) into SFX, the six echo lines "Echo <side> A / B" (delay,
#    dry 0, then a low-pass) into Reflections; the closed cabin switches Reflections' low-pass with the outside ones.
# 5. main.gd's views: the closed cabin is on in the cockpit view (mode 0 with the dashboard), off in the bumper camera
#    (mode 1), the look-back bumper view from the cockpit and the chase view (mode 2); in_car stays on in 0 / 1.
# 6. Centred voices from the seat (2026-12-16, car_sound.gd CENTRED_SHOTS): in modes 0 and 1 at about 125 mph, a slight
#    left and a slight right curve (steering 1.5 / -1.5 units, the cockpit camera's lean roll settled), the voices the
#    game centres (engine on / off, wind, rear squeal, horn) have left / right levels within 0.5 dB by Godot's law
#    (CarSound.pan_db with the voice's effective panning strength) and the wind's unpinned level difference (at the
#    stereo width) is shown for comparison (before the fix: 12 dB, the side of the curve); the deliberately panned
#    voices still pan: the cockpit front squeal on its side (FRONT_SIDE_M), the roadside loop beside the car. In the
#    chase view (mode 2) the wind keeps the stereo width.
# 7. Cockpit squeal side (2026-12-28, car_sound.gd FRONT_SIDE_TIME_S): flat ground, mode 0 at about 125 mph, the steering
#    flipped between +WEAVE_STEER and -WEAVE_STEER every WEAVE_HALF ticks for WEAVE_TICKS ticks (a hard weave: the
#    front squeal plays nearly throughout, and at every reversal the lateral acceleration passes 10.7 m/s^2, where the
#    game's pan law puts the squeal hard to the outside for a tick before it returns to the centre at the 21.5 m/s^2
#    cap): the squeal plays, its side (the voice's x) eases (per tick at most (FRONT_SIDE_M + |x|) x (1 - exp(-1 /
#    (FRONT_SIDE_TIME_S x 30))), from the centre after silence) and stays within 2 x FRONT_SIDE_M x that factor of the
#    centre. Before the fix: steps of 0.80 m per tick, the side out to 0.79 m, alternating at every reversal.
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
	var cab_i := AudioServer.get_bus_index(SoundBuses.CABIN)
	layout = layout and cab_i >= 0 and AudioServer.get_bus_send(cab_i) == SoundBuses.SFX \
			and AudioServer.get_bus_effect(cab_i, 0) is AudioEffectLowPassFilter \
			and AudioServer.get_bus_effect(cab_i, 1) is AudioEffectLowShelfFilter \
			and AudioServer.get_bus_effect(cab_i, 2) is AudioEffectReverb \
			and AudioServer.get_bus_effect(AudioServer.get_bus_index(SoundBuses.PLAYER_FX), 0) is AudioEffectLowShelfFilter \
			and AudioServer.get_bus_effect(AudioServer.get_bus_index(SoundBuses.AMBIENT), 0) is AudioEffectLowPassFilter
	# the own engine's echoes (engine_echoes.gd): Reflections (cabin low-pass) into SFX, its six delay lines into it
	var refl_i := AudioServer.get_bus_index(SoundBuses.REFLECTIONS)
	layout = layout and refl_i >= 0 and AudioServer.get_bus_send(refl_i) == SoundBuses.SFX \
			and AudioServer.get_bus_effect(refl_i, 0) is AudioEffectLowPassFilter
	for side in 3:
		for line in 2:
			var ei := AudioServer.get_bus_index(SoundBuses.echo_bus(side, line))
			layout = layout and ei >= 0 and AudioServer.get_bus_send(ei) == SoundBuses.REFLECTIONS \
					and AudioServer.get_bus_effect(ei, 0) is AudioEffectDelay and AudioServer.get_bus_effect(ei, 1) is AudioEffectLowPassFilter \
					and (AudioServer.get_bus_effect(ei, 0) as AudioEffectDelay).dry == 0.0
	for g: Array in SoundBuses.GROUPS:
		var to := SoundBuses.OPPONENTS if g[0] in SoundBuses.OUTSIDE_GROUPS \
				else (SoundBuses.CABIN if g[0] in SoundBuses.CABIN_GROUPS else SoundBuses.SFX)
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
	car.load_pbs(JSON.parse_string(FileAccess.get_file_as_string(GamePaths.car_json("DVIPER"))))
	var road := TrackRoad.load_json(GamePaths.road_json("AL1"))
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
	# 3. closed cabin and reverb
	var lp := func() -> bool:
		return AudioServer.is_bus_effect_enabled(AudioServer.get_bus_index(SoundBuses.OPPONENT_ENGINE), 0)
	var hz := func() -> float:
		return _pole_hz(AudioServer.get_bus_effect(AudioServer.get_bus_index(SoundBuses.OPPONENT_TYRES), 0) as AudioEffectLowPassFilter)
	cab_i = AudioServer.get_bus_index(SoundBuses.CABIN)
	var fx_i := AudioServer.get_bus_index(SoundBuses.PLAYER_FX)
	var amb_i := AudioServer.get_bus_index(SoundBuses.AMBIENT)
	var rfl_i := AudioServer.get_bus_index(SoundBuses.REFLECTIONS)
	# the stage's state: [all on, all off, outside pole Hz (Ambient), own pole Hz (Cabin), low shelf dB, impact dB,
	# room wet, both low-passes FILTER_6DB, [outside cutoff, Q, own cutoff, Q] as set on Godot's filters]
	var st := func() -> Array:
		var on: bool = AudioServer.is_bus_effect_enabled(amb_i, 0) and AudioServer.is_bus_effect_enabled(fx_i, 0) and lp.call() \
				and AudioServer.is_bus_effect_enabled(rfl_i, 0)
		var off: bool = not AudioServer.is_bus_effect_enabled(amb_i, 0) and not AudioServer.is_bus_effect_enabled(fx_i, 0) and not lp.call() \
				and not AudioServer.is_bus_effect_enabled(rfl_i, 0)
		for k in 3:
			on = on and AudioServer.is_bus_effect_enabled(cab_i, k); off = off and not AudioServer.is_bus_effect_enabled(cab_i, k)
		var olp := AudioServer.get_bus_effect(amb_i, 0) as AudioEffectLowPassFilter
		var clp := AudioServer.get_bus_effect(cab_i, 0) as AudioEffectLowPassFilter
		return [on, off, _pole_hz(olp), _pole_hz(clp),
			2.0 * linear_to_db((AudioServer.get_bus_effect(cab_i, 1) as AudioEffectLowShelfFilter).gain),
			2.0 * linear_to_db((AudioServer.get_bus_effect(fx_i, 0) as AudioEffectLowShelfFilter).gain),
			(AudioServer.get_bus_effect(cab_i, 2) as AudioEffectReverb).wet,
			olp.db == AudioEffectFilter.FILTER_6DB and clp.db == AudioEffectFilter.FILTER_6DB,
			[olp.cutoff_hz, olp.resonance, clp.cutoff_hz, clp.resonance]]
	# the stage at strength k (1 = the constants): poles by the log law with their floor (0.5 % tolerance), the bass
	# shelves and the room at min(k, 1); at the neutral end (k 0, two equal poles: the recovery is ill-conditioned there)
	# Godot's cutoff at CABIN_OPEN_HZ and Q 0.5 directly
	var want := func(full_hz: float, k: float) -> float:
		return maxf(exp(lerpf(log(SoundBuses.CABIN_OPEN_HZ), log(full_hz), k)), SoundBuses.CABIN_CUTOFF_MIN_HZ)
	var near := func(got: float, w: float) -> bool: return absf(got / w - 1.0) < 0.005
	var at := func(a: Array, k: float) -> bool:
		var kb := minf(k, 1.0)
		var wo: float = want.call(SoundBuses.CABIN_OUTSIDE_CUTOFF_HZ, k)
		var raw: Array = a[8]
		var poles: bool = absf(raw[0] - SoundBuses.CABIN_OPEN_HZ) < 1.0 and absf(raw[1] - 0.5) < 0.001 \
				and absf(raw[2] - SoundBuses.CABIN_OPEN_HZ) < 1.0 and absf(raw[3] - 0.5) < 0.001 if k == 0.0 \
				else near.call(a[2], wo) and near.call(a[3], want.call(SoundBuses.CABIN_OWN_CUTOFF_HZ, k)) and near.call(hz.call(), wo)
		return a[7] and poles \
				and absf(a[4] - kb * SoundBuses.CABIN_LOW_SHELF_DB) < 0.01 and absf(a[5] - kb * SoundBuses.CABIN_IMPACT_DB) < 0.01 \
				and absf(a[6] - kb * SoundBuses.CABIN_ROOM_WET) < 0.001
	var dflt: bool = SoundBuses.cabin_damping == SoundBuses.CABIN_DAMPING_DEFAULT
	SoundBuses.set_cabin_damping(100.0)                           # the checks below at the constants (100 %)
	me.in_car = true; me.closed_cabin = true; me.tick()           # first tick: at once
	var s0: Array = st.call(); var cab_in: bool = s0[0] and at.call(s0, 1.0)
	# the responses at 100 %: [500, 1k, 2k, 4k] dB of both low-passes, their maximum over 20 Hz ... 18 kHz
	var probe := [500.0, 1000.0, 2000.0, 4000.0]
	var own_lp := AudioServer.get_bus_effect(cab_i, 0) as AudioEffectLowPassFilter
	var out_lp := AudioServer.get_bus_effect(amb_i, 0) as AudioEffectLowPassFilter
	var own_db: Array = probe.map(func(q: float) -> float: return _lp_db(own_lp, q))
	var out_db: Array = probe.map(func(q: float) -> float: return _lp_db(out_lp, q))
	var peak := -100.0
	var fq := 20.0
	while fq < 18000.0:
		peak = maxf(peak, maxf(_lp_db(own_lp, fq), _lp_db(out_lp, fq))); fq *= 1.05
	var aim := [-3.0, -6.0, -11.0, -14.0]
	var resp_ok := peak < 0.01
	for j in 4: resp_ok = resp_ok and absf(own_db[j] - aim[j]) <= 2.5
	for d: Array in [own_db, out_db]: resp_ok = resp_ok and absf(d[2] - d[3] - 6.0) < 0.5   # 6 dB/octave
	me.closed_cabin = false; me.tick()                            # a switch out (in_car stays: the bumper camera)
	var out_target: bool = not SoundBuses.cabin and lp.call()
	SoundBuses.update_cabin(SoundBuses.CABIN_FADE_S / 2.0)
	var mid_hz: float = hz.call(); var mid_on: bool = (st.call() as Array)[0]
	SoundBuses.update_cabin(SoundBuses.CABIN_FADE_S)
	var s1: Array = st.call(); var cab_out: bool = s1[1] and SoundBuses.cabin_mix == 0.0 and at.call(s1, 0.0)
	me.closed_cabin = true; me.tick()                             # back in: on at once at the neutral end
	var s2: Array = st.call(); var back_on: bool = s2[0] and at.call(s2, 0.0)
	SoundBuses.update_cabin(SoundBuses.CABIN_FADE_S / 2.0)
	var s3: Array = st.call(); var back_mid: bool = s3[0] and at.call(s3, 0.5)
	SoundBuses.update_cabin(SoundBuses.CABIN_FADE_S)
	var s4: Array = st.call(); var back_end: bool = s4[0] and at.call(s4, 1.0)
	SoundBuses.set_cabin_damping(0.0); var s5: Array = st.call(); var d0: bool = s5[1] and at.call(s5, 0.0)
	SoundBuses.set_cabin_damping(200.0); var s6: Array = st.call(); var d200: bool = s6[0] and at.call(s6, 2.0)
	SoundBuses.apply_cmdline(PackedStringArray(["--cabin=50"])); var s7: Array = st.call()
	var d50: bool = SoundBuses.cabin_damping == 50.0 and at.call(s7, 0.5)
	SoundBuses.set_cabin_damping(100.0); var d100: bool = at.call(st.call(), 1.0)
	me.closed_cabin = false; me.tick(); SoundBuses.update_cabin(SoundBuses.CABIN_FADE_S)
	var fade_ok: bool = out_target and mid_on and near.call(mid_hz, sqrt(SoundBuses.CABIN_OPEN_HZ * SoundBuses.CABIN_OUTSIDE_CUTOFF_HZ)) \
			and back_on and back_mid and back_end and (st.call() as Array)[1]
	SoundBuses.set_cabin_damping(SoundBuses.CABIN_DAMPING_DEFAULT)
	_check("closed cabin", dflt and cab_in and resp_ok and cab_out and fade_ok and d0 and d100 and d200 and d50,
			"first tick on at the constants %s (outside %.0f Hz, own %.0f Hz, low shelf %+.1f dB, impact %+.1f dB, room wet %.2f); response %s: own %s dB, outside %s dB at 0.5/1/2/4 kHz, peak %+.3f dB; out with in_car on: target %s, half way %.0f Hz on %s, end off and neutral %s; back in at the neutral end %s, half way %s (%+.2f dB), %.2f s later at the constants %s; damping 0 %% off %s, 100 %% %s, 200 %% %s (%.0f / %.0f Hz, %+.1f dB, wet %.2f), --cabin=50 %s (%.0f / %.0f Hz)" % [
			cab_in, s0[2], s0[3], s0[4], s0[5], s0[6], resp_ok, _fmt(own_db), _fmt(out_db), peak, out_target, mid_hz,
			mid_on, cab_out, back_on, back_mid, s3[4], SoundBuses.CABIN_FADE_S, back_end, d0, d100, d200, s6[2], s6[3],
			s6[4], s6[6], d50, s7[2], s7[3]])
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
	_check("tunnel reverb", dry == 0.0 and is_equal_approx(wet, SoundBuses.REVERB_WET) and after == 0.0,
			"wet before the AL1 tunnel (seg %d) %.2f, %d ticks in %.2f, back out %.2f" % [tunnel, dry, n, wet, after])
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

## 3b. Stereo width and rear shading: an opponent voice ahead / beside / behind the camera (at the origin, -z ahead).
func _space(me: CarSound) -> void:
	var opp := CarSound.new(false); root.add_child(opp)
	var v := opp.engine_on
	var at := {}
	for k: String in ["ahead", "side", "behind", "behind_off"]:
		CarSound.rear_shading = k != "behind_off"
		v.player.position = {"ahead": Vector3(0, 0, -10), "side": Vector3(-10, 0, 0)}.get(k, Vector3(0, 0, 10))
		opp._level(v, 100, 64)
		var m := db_to_linear(v.player.volume_db) * (1.0 - v.dist / v.player.max_distance)
		at[k] = [v.player.volume_db, (1.0 - m) * v.player.attenuation_filter_db, v.player.attenuation_filter_cutoff_hz, v.rear]
	CarSound.rear_shading = true
	var eff := v.player.panning_strength * CarSound.global_panning()
	var side := CarSound.pan_db(Vector3(-1, 0, 0)); var centre := CarSound.pan_db(Vector3(0, 0, -1))
	var width_ok := absf(eff - CarSound.STEREO_WIDTH) < 1e-4 and side.x - side.y >= 12.0 and centre.length() < 1e-4 \
			and absf(CarSound.pan_db(Vector3(-1, 0, 0), CarSound.STEREO_WIDTH_OLD).x - 2.04) < 0.01   # the old law: +2.04 dB
	var want := CarSound.opponent_db(v.logic_db, 10.0) + CarSound.view_db + CarSound.field_db
	var front_ok: bool = absf(at.ahead[0] - want) < 0.001 and at.ahead[2] == CarSound.FILTER_CUTOFF_HZ and at.ahead[3] == 0.0 \
			and absf(at.side[0] - want) < 0.001 and at.side[2] == CarSound.FILTER_CUTOFF_HZ
	var rear_ok: bool = absf(at.behind[3] - 1.0) < 1e-4 and absf(at.behind[0] - (want + CarSound.REAR_LEVEL_DB)) < 0.001 \
			and absf(at.behind[1] - (at.ahead[1] + CarSound.godot_shelf_db(CarSound.REAR_SHADE_DB))) < 0.01 \
			and at.behind[2] >= CarSound.REAR_CUTOFF_HZ and at.behind[2] < CarSound.FILTER_CUTOFF_HZ \
			and absf(at.behind_off[0] - want) < 0.001 and at.behind_off[2] == CarSound.FILTER_CUTOFF_HZ
	var own := me.engine_on
	own.player.position = Vector3(0, 0, 2.0); me._level(own, 100, 64)
	var own_ok := own.rear == 0.0 and own.player.attenuation_filter_cutoff_hz == CarSound.FILTER_CUTOFF_HZ
	_check("stereo width / rear shading", width_ok and front_ok and rear_ok and own_ok,
			"effective panning %.2f, at 90 degrees %+.2f / %+.2f dB (%.1f apart), centred %+.2f / %+.2f; opponent at 10 m ahead %.2f dB shelf %.2f at %.0f Hz, beside %.2f dB, behind %.2f dB shelf %.2f at %.0f Hz, behind with shading off %.2f dB; own voice behind: rear %.1f" % [
			eff, side.x, side.y, side.x - side.y, centre.x, centre.y, at.ahead[0], at.ahead[1], at.ahead[2], at.side[0],
			at.behind[0], at.behind[1], at.behind[2], at.behind_off[0], own.rear])
	opp.queue_free()

## 3b. Output stage (first frame), then main.gd for 4.
func _output_stage() -> void:
	var me := _me
	var cam := Camera3D.new(); root.add_child(cam); cam.current = true
	var v := me.engine_on
	v.player.position = Vector3(0.0, -0.5, 1.4)        # about the cockpit engine (1.47 m)
	me._level(v, 100, 64)
	var near_db := v.player.volume_db - v.logic_db
	var near_shelf := (1.0 - db_to_linear(v.player.volume_db) * (1.0 - v.dist / CarSound.MAX_DISTANCE)) * v.player.attenuation_filter_db \
			* CarSound.GODOT_SHELF_SCALE
	var far := {}                                     # 2 x and 4 x REF_DISTANCE: level and Godot's shelf
	for k: float in [2.0, 4.0]:
		v.player.position = Vector3(0.0, 0.0, k * CarSound.REF_DISTANCE)
		me._level(v, 100, 64)
		var m := db_to_linear(v.player.volume_db) * (1.0 - v.dist / CarSound.MAX_DISTANCE)
		far[k] = [v.player.volume_db - v.logic_db,
			(1.0 - m) * v.player.attenuation_filter_db * CarSound.GODOT_SHELF_SCALE,     # what Godot applies (real dB)
			(1.0 - CarSound.filter_gain(v.dist)) * CarSound.FILTER_DB * CarSound.distance_damping]   # what is wanted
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
	_space(me)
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
	if _view >= 0: return _views()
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
	var cab_sl: HSlider = null
	for n: Node in main.find_children("*", "HSlider", true, false):
		if (n as HSlider).tooltip_text.ends_with("--cabin=<percent>"): cab_sl = n
	var cab_ok := cab_sl != null and cab_sl.value == SoundBuses.CABIN_DAMPING_DEFAULT
	if cab_sl != null:
		cab_sl.value = 30.0; cab_ok = cab_ok and SoundBuses.cabin_damping == 30.0
		cab_sl.value = SoundBuses.CABIN_DAMPING_DEFAULT; cab_ok = cab_ok and SoundBuses.cabin_damping == SoundBuses.CABIN_DAMPING_DEFAULT
	var sw_sl: HSlider = null; var rear_cb: CheckBox = null; var dd_sl: HSlider = null
	for n: Node in main.find_children("*", "HSlider", true, false):
		if (n as HSlider).tooltip_text.ends_with("; stereo width"): sw_sl = n
		if (n as HSlider).tooltip_text.ends_with("; distance damping"): dd_sl = n
	for n: Node in main.find_children("*", "CheckBox", true, false):
		if (n as CheckBox).text == "Rear shading": rear_cb = n
	var space_ok := sw_sl != null and rear_cb != null and sw_sl.value == CarSound.STEREO_WIDTH and rear_cb.button_pressed
	if space_ok:
		sw_sl.value = CarSound.STEREO_WIDTH_OLD; space_ok = CarSound.stereo_width == CarSound.STEREO_WIDTH_OLD
		sw_sl.value = CarSound.STEREO_WIDTH; space_ok = space_ok and CarSound.stereo_width == CarSound.STEREO_WIDTH
		rear_cb.button_pressed = false; space_ok = space_ok and not CarSound.rear_shading
		rear_cb.button_pressed = true; space_ok = space_ok and CarSound.rear_shading
	var dd_ok := dd_sl != null and dd_sl.value == 100.0 and CarSound.distance_damping == 1.0
	if dd_ok:
		dd_sl.value = 200.0; dd_ok = CarSound.distance_damping == 2.0
		dd_sl.value = 100.0; dd_ok = dd_ok and CarSound.distance_damping == 1.0
	var rf_cb: CheckBox = null; var rf_sl: HSlider = null
	for n: Node in main.find_children("*", "CheckBox", true, false):
		if (n as CheckBox).text == "Reflections": rf_cb = n
	for n: Node in main.find_children("*", "HSlider", true, false):
		if (n as HSlider).tooltip_text.ends_with("; reflections level"): rf_sl = n
	var rf_ok := rf_cb != null and rf_sl != null and rf_cb.button_pressed and EngineEchoes.enabled and rf_sl.value == 100.0 \
			and EngineEchoes.level == 1.0
	if rf_ok:
		rf_sl.value = 50.0; rf_ok = EngineEchoes.level == 0.5
		reset.pressed.emit(); rf_ok = rf_ok and EngineEchoes.level == 0.5     # not part of "Reset mixer"
		rf_sl.value = 100.0; rf_ok = rf_ok and EngineEchoes.level == 1.0
		rf_cb.button_pressed = false; rf_ok = rf_ok and not EngineEchoes.enabled
		rf_cb.button_pressed = true; rf_ok = rf_ok and EngineEchoes.enabled
	_check("panel", follow and cli and cab_ok and space_ok and dd_ok and rf_ok, "%d group sliders, reset button %s, --vol-ambient=50 applied %s, Cabin damping slider %s, Stereo width / Rear shading %s, Distance damping %s, Reflections / level %s" % [
			sliders.size(), reset != null, cli, cab_ok, space_ok, dd_ok, rf_ok])
	return _views()

## 5. The views: [cam mode, look back held, closed cabin wanted, in_car wanted, name], 11 frames each (the cabin
## target is set on the physics tick).
const VIEWS := [[0, false, true, true, "cockpit"], [1, false, false, true, "bumper"], [0, true, false, true, "look-back"],
	[2, false, false, false, "chase"]]
var _view := -1
var _view_f := 0
var _view_res := []
func _views() -> bool:
	if _view < 0:
		var rs: RaceStart = main.get("race_start")
		if rs.intro: rs.end_intro()
		_view = 0; _view_f = 0
	if _view < VIEWS.size():
		var v: Array = VIEWS[_view]
		if _view_f == 0:
			main.set("cam_mode", v[0]); main.get("crash_cam").choose(main.get("car"), main.get("road"), v[0])
			main.set("look_back_hold", v[1])
		_view_f += 1
		if _view_f < 12: return false
		var snd: CarSound = main.get("snd")
		var cp: Node = main.get("cockpit")
		_view_res.append([v[4], SoundBuses.cabin == v[2] and snd.closed_cabin == v[2] and snd.in_car == v[3], SoundBuses.cabin,
				snd.in_car, cp.visible])
		_view += 1; _view_f = 0
		return false
	if _crun >= 0: return _centred()
	var good := _view_res.size() == VIEWS.size()
	var info := []
	for r: Array in _view_res:
		good = good and r[1]
		info.append("%s: cabin %s in_car %s dashboard %s" % [r[0], r[2], r[3], r[4]])
	_check("views", good, ", ".join(info))
	return _centred()

## 6. [cam mode, steering]: 45 frames each (speed set at the start, the lean settles within about 10 ticks).
const CENTRED_RUNS := [[0, 1.5], [0, -1.5], [1, 1.5], [1, -1.5], [2, 1.5]]
var _crun := -1
var _crun_f := 0
var _cres := []
func _centred() -> bool:
	if _wv_ticks >= 0: return _weave()
	var car: CarModel = main.get("car")
	var snd: CarSound = main.get("snd")
	if _crun < 0:
		main.set("look_back_hold", false)
		car.steer_input = false
		_crun = 0; _crun_f = 0
	if _crun < CENTRED_RUNS.size():
		var r: Array = CENTRED_RUNS[_crun]
		if _crun_f == 0:
			main.set("cam_mode", r[0]); main.get("crash_cam").choose(car, main.get("road"), r[0])
			car.set_speed(56.0)
		car.steer = r[1]
		_crun_f += 1
		if _crun_f < 45: return false
		var lt: Transform3D = CarSound.ear_xform(snd)
		var gp := CarSound.global_panning()
		var worst := 0.0; var names := []
		for v: CarSound.Voice in [snd.engine_on, snd.engine_off, snd.wind, snd.rear, snd.horn_voice]:
			snd._out(v)
			var d := CarSound.pan_db(lt.affine_inverse() * v.player.global_position, v.player.panning_strength * gp)
			worst = maxf(worst, absf(d.y - d.x))
		var wl := lt.affine_inverse() * snd.wind.player.global_position
		var raw := CarSound.pan_db(wl)
		# the panned voices: the cockpit front squeal fully to the left, the roadside loop on the right
		var fx := snd.front.player.position.x; var rp := snd.roadside.player.position
		snd.front.player.position.x = CarSound.FRONT_SIDE_M; snd._out(snd.front)
		snd.roadside.player.position = Vector3(-CarSound.ROADSIDE_SIDE_M, CarSound.ROADSIDE_Y, 0.0); snd._out(snd.roadside)
		var fd := CarSound.pan_db(lt.affine_inverse() * snd.front.player.global_position, snd.front.player.panning_strength * gp)
		var rd := CarSound.pan_db(lt.affine_inverse() * snd.roadside.player.global_position, snd.roadside.player.panning_strength * gp)
		snd.front.player.position.x = fx; snd.roadside.player.position = rp
		var wind_ps := snd.wind.player.panning_strength * gp
		_cres.append([r[0], r[1], worst, raw.y - raw.x, fd.y - fd.x, rd.y - rd.x, wind_ps, car.v_long * 2.23694, car.lean_roll / 65536.0])
		_crun += 1; _crun_f = 0
		return false
	car.steer_input = true
	var good := _cres.size() == CENTRED_RUNS.size()
	var info := []
	for c: Array in _cres:
		if c[0] < 2:
			good = good and c[2] <= 0.5 and c[4] < -3.0 and c[5] > 9.0
		else:
			good = good and absf(c[6] - CarSound.stereo_width) < 1e-4
		info.append("mode %d steer %+.1f (%.0f mph, lean %+.2f): centred worst R-L %.2f dB (wind unpinned %+.1f), front squeal left %+.1f, roadside right %+.1f, wind panning %.2f" % [
				c[0], c[1], c[7], c[8], c[2], c[3], c[4], c[5], c[6]])
	_check("centred from the seat", good, "; ".join(info))
	return _weave()

## 7. The cockpit squeal's side during a hard weave (per physics tick, after CarSound's tick).
const WEAVE_STEER := 20.0
const WEAVE_HALF := 10
const WEAVE_TICKS := 120
var _wv_ticks := -1
var _wv := {"on": 0, "bursts": 0, "max_step": 0.0, "excess": -1.0, "max_x": 0.0, "prev": 0.0, "playing": false, "sides": []}
func _weave() -> bool:
	var car: CarModel = main.get("car")
	var snd: CarSound = main.get("snd")
	if _wv_ticks < 0:
		main.set("cam_mode", 0); main.get("crash_cam").choose(car, main.get("road"), 0)
		car.steer_input = false
		car.set_speed(56.0)
		_wv_ticks = 0
		car.ticked.connect(_weave_tick.bind(car, snd))
	if _wv_ticks < WEAVE_TICKS: return false
	car.ticked.disconnect(_weave_tick)
	car.steer_input = true
	var bound := CarSound.FRONT_SIDE_M * (1.0 - exp(-1.0 / (maxf(CarSound.FRONT_SIDE_TIME_S, 1e-6) * CarModel.TICK)))
	_check("cockpit squeal side", _wv.on > 0 and _wv.excess <= 1e-4 and _wv.max_x <= 2.0 * bound,
			"%d ticks of %d with the front squeal in %d bursts (sides %s), largest step of its side %.3f m per tick (%.3f m from the centre), furthest %.2f m (<= %.2f m: the one-tick side spikes at each reversal stay near the centre)" % [
			_wv.on, WEAVE_TICKS, _wv.bursts, "".join(_wv.sides), _wv.max_step, bound, _wv.max_x, 2.0 * bound])
	print("sound_mixer: PASS" if ok else "sound_mixer: FAIL")
	quit(0 if ok else 1)
	return true

func _weave_tick(car: CarModel, snd: CarSound) -> void:
	_wv_ticks += 1
	car.steer = WEAVE_STEER * (1.0 if (_wv_ticks / WEAVE_HALF) % 2 == 0 else -1.0)
	if snd.front.slot < 0:
		_wv.playing = false
		return
	var x := snd.front.player.position.x
	var prev: float = _wv.prev if _wv.playing else 0.0       # a new squeal starts from the centre
	if not _wv.playing:
		_wv.bursts += 1
	# eased: at most (FRONT_SIDE_M + |prev|) x k per tick (the target is at most FRONT_SIDE_M from the centre)
	var k := 1.0 - exp(-1.0 / (maxf(CarSound.FRONT_SIDE_TIME_S, 1e-6) * CarModel.TICK))
	_wv.max_step = maxf(_wv.max_step, absf(x - prev))
	_wv.excess = maxf(_wv.excess, absf(x - prev) - (CarSound.FRONT_SIDE_M + absf(prev)) * k)
	_wv.max_x = maxf(_wv.max_x, absf(x))
	var side := "L" if x > 0.05 else ("R" if x < -0.05 else "c")
	if _wv.sides.is_empty() or _wv.sides[-1] != side: _wv.sides.append(side)
	_wv.on += 1; _wv.prev = x; _wv.playing = true

## The real pole (Hz) of a first-order low-pass made by SoundBuses.set_first_order_lowpass, recovered from Godot's
## cutoff (w0) and resonance (Q): the lower root of Omega^2 - (w0 / Q) Omega + w0^2, un-warped.
func _pole_hz(lp: AudioEffectLowPassFilter) -> float:
	var fs := AudioServer.get_mix_rate()
	var w0 := tan(PI * lp.cutoff_hz / fs)
	var sum := w0 / lp.resonance
	return atan((sum - sqrt(maxf(sum * sum - 4.0 * w0 * w0, 0.0))) / 2.0) * fs / PI

## The low-pass's level (dB) at `hz` Hz: Godot's AudioFilterSW LOWPASS coefficients (RBJ cookbook), one stage per
## FILTER_6DB step (only FILTER_6DB is used here).
func _lp_db(lp: AudioEffectLowPassFilter, hz: float) -> float:
	var fs := AudioServer.get_mix_rate()
	var w := TAU * lp.cutoff_hz / fs
	var c := cos(w); var alpha := sin(w) / (2.0 * maxf(lp.resonance, 0.0001))
	var b := [(1.0 - c) / 2.0, 1.0 - c, (1.0 - c) / 2.0]
	var a := [1.0 + alpha, -2.0 * c, 1.0 - alpha]
	var ph := TAU * hz / fs
	var num := Vector2(b[0] + b[1] * cos(ph) + b[2] * cos(2.0 * ph), -b[1] * sin(ph) - b[2] * sin(2.0 * ph))
	var den := Vector2(a[0] + a[1] * cos(ph) + a[2] * cos(2.0 * ph), -a[1] * sin(ph) - a[2] * sin(2.0 * ph))
	return linear_to_db(num.length() / den.length()) * (int(lp.db) + 1)

func _fmt(d: Array) -> String:
	return "/".join(d.map(func(x: float) -> String: return "%.1f" % x))
