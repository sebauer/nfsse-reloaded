extends SceneTree
# The buses and mixer sliders (sound_buses.gd, docs/SOUND.md section 2), headless: values only, nothing is heard.
# 1. Layout: SFX sends to Master, every group to SFX; the voices of the player's and an opponent's CarSound sit on
#    their groups' buses.
# 2. A group at 0 % is muted (silent), 50 / 100 / 200 % = -6 / 0 / +6 dB; the effects volume 0 mutes SFX, 127 = 0 dB.
# 3. The cabin low-pass on the opponent groups follows the player's cockpit view; the tunnel reverb is on with the full
#    wet level after REVERB_FADE in AL1's tunnel and off again on the open road.
# 4. main.gd's Sound section: one slider per group drives its bus live, "Reset mixer" puts them back to 100 %, and the
#    command line default (run with -- --vol-ambient=50) is applied.
#   Godot --headless --path . -s res://verify/sound_mixer.gd -- --vol-ambient=50
var main: Node
var f := 0
var ok := true

func _check(name: String, good: bool, info := "") -> void:
	print("%s %s%s" % ["PASS" if good else "FAIL", name, "  " + info if info != "" else ""])
	ok = ok and good

func _db(b: StringName) -> float:
	return AudioServer.get_bus_volume_db(AudioServer.get_bus_index(b))

func _muted(b: StringName) -> bool:
	return AudioServer.is_bus_mute(AudioServer.get_bus_index(b))

func _initialize() -> void:
	SoundBuses.ensure()
	var layout := AudioServer.get_bus_send(AudioServer.get_bus_index(SoundBuses.SFX)) == &"Master"
	for g: Array in SoundBuses.GROUPS:
		layout = layout and AudioServer.get_bus_send(AudioServer.get_bus_index(g[0])) == SoundBuses.SFX
	var car := CarModel.new(); car.start_in_gear = true
	car.load_pbs(JSON.parse_string(FileAccess.get_file_as_string("res://cars/DVIPER.json")))
	var road := TrackRoad.load_json("res://tracks/AL1/AL1_road.json")
	car.set_track(road)
	var me := CarSound.new(); root.add_child(me); me.car = car; me.load_car("DVIPER")
	var opp := CarSound.new(false); root.add_child(opp); opp.car = car; opp.load_car("DVIPER")
	var buses_ok := me.engine_on.player.bus == SoundBuses.PLAYER_ENGINE and me.front.player.bus == SoundBuses.PLAYER_TYRES \
			and me.pool[0].player.bus == SoundBuses.PLAYER_FX and me.wind.player.bus == SoundBuses.AMBIENT \
			and me.roadside.player.bus == SoundBuses.AMBIENT and opp.engine_off.player.bus == SoundBuses.OPPONENT_ENGINE \
			and opp.rear.player.bus == SoundBuses.OPPONENT_TYRES and opp.pool[0].player.bus == SoundBuses.OPPONENT_FX \
			and opp.wind.player.bus == SoundBuses.AMBIENT
	_check("layout", layout and buses_ok, "%d buses" % AudioServer.bus_count)
	# 2. levels
	var g := SoundBuses.PLAYER_TYRES
	SoundBuses.set_group(g, 0.0); var zero := _muted(g)
	SoundBuses.set_group(g, 50.0); var half := _db(g)
	SoundBuses.set_group(g, 200.0); var dbl := _db(g)
	SoundBuses.reset_groups()
	var levels := zero and absf(half + 6.02) < 0.01 and absf(dbl - 6.02) < 0.01 and _db(g) == 0.0 and not _muted(g)
	SoundBuses.set_master(0); var m0 := _muted(SoundBuses.SFX)
	SoundBuses.set_master(127); var m127 := _db(SoundBuses.SFX)
	_check("levels", levels and m0 and absf(m127) < 0.001,
			"0 %% muted %s, 50 %% %.2f dB, 200 %% %.2f dB, effects volume 0 muted %s, 127 %.2f dB" % [zero, half, dbl, m0, m127])
	# 3. cabin and reverb
	var lp := func() -> bool:
		return AudioServer.is_bus_effect_enabled(AudioServer.get_bus_index(SoundBuses.OPPONENT_ENGINE), 0)
	me.in_car = true; me.tick(); var cab_in: bool = lp.call()
	me.in_car = false; me.tick(); var cab_out: bool = lp.call()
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
	_check("cabin / reverb", cab_in and not cab_out and dry == 0.0 and is_equal_approx(wet, SoundBuses.REVERB_WET) and after == 0.0,
			"cabin low-pass cockpit %s outside %s; reverb wet before the AL1 tunnel (seg %d) %.2f, %d ticks in %.2f, back out %.2f" % [
			cab_in, cab_out, tunnel, dry, n, wet, after])
	me.queue_free(); opp.queue_free()
	var sc: PackedScene = load(ProjectSettings.get_setting("application/run/main_scene"))
	main = sc.instantiate()
	root.add_child(main)

func _process(_d: float) -> bool:
	if main == null: return false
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
			follow = follow and _db(g[0]) == 0.0 and not _muted(g[0]) and (sliders[g[0]] as HSlider).value == 100.0
	_check("panel", follow and cli, "%d group sliders, reset button %s, --vol-ambient=50 applied %s" % [sliders.size(), reset != null, cli])
	print("sound_mixer: PASS" if ok else "sound_mixer: FAIL")
	quit(0 if ok else 1)
	return true
