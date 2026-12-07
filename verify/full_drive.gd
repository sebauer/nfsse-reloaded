extends SceneTree
# Headless drive over a whole track with a simple driver: progress, jumps, no NaN, never below the road.
# --track=AL1 --throttle=1.0 --lat=2.0 (target lane offset, m right); --check: AL1 reference values
# (2026-12-07, start on the EXE's grid place, node 20: 221.2 s, segment 2077/2079, 10 jumps, max air 42 ticks, wall
# ticks 54, no NaN; before, from node 18 + 3 m: 227.9 s, 9 jumps, wall ticks 63).
func _init() -> void:
	var track := "AL1"; var thr := 1.0; var lat_t := 2.0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--track="): track = a.substr(8)
		if a.begins_with("--throttle="): thr = float(a.substr(11))
		if a.begins_with("--lat="): lat_t = float(a.substr(6))
	var car := CarModel.new()
	car.steer_input = false
	car.start_in_gear = true
	car.load_pbs(JSON.parse_string(FileAccess.get_file_as_string("res://cars/DVIPER.json")))
	var road := TrackRoad.load_json("res://tracks/%s/%s_road.json" % [track, track])
	car.set_track(road)
	var jumps := 0; var max_air := 0; var max_h := 0.0; var below := 0.0; var walls := 0; var nan := false
	var t := 0; var best := car.segment; var stuck := 0; var vmax := 0.0; var crash := 0
	var lands := []; var wall_snd := 0              # sound one-shots: landing after > 10 air ticks (slot 37), wall crash (35)
	while t < 30 * 900:
		var look := 3 + int(car.v_long / 4.0)
		var ori := -road.heading[road.node(mini(car.segment + look, road.count - 1))]
		var he := wrapf((ori + car.heading) * 256.0 / TAU, -128.0, 128.0)
		var lat := road.lateral(car.segment, car.pos) - lat_t
		car.steer = -clampf(he - lat * 1.5, -27.0, 27.0)
		var was_air := car.air_ticks
		car._tick(thr, 0.0, 0.0)
		t += 1
		if was_air <= 0 and car.air_ticks > 0: jumps += 1
		max_air = maxi(max_air, car.air_ticks)
		max_h = maxf(max_h, car.height - car.road_height)
		below = minf(below, car.height - car.road_height)
		if car.wall_side != 0: walls += 1
		if car.landed: lands.append("%d (seg %d)" % [t, car.segment])
		if car.wall_crash > 0.0: wall_snd += 1
		vmax = maxf(vmax, car.v_long)
		if is_nan(car.pos.x) or is_nan(car.height) or is_nan(car.v_long) or is_nan(car.pitch) or is_nan(car.heading):
			nan = true; break
		if car.segment > best: best = car.segment; stuck = 0
		else: stuck += 1
		if stuck > 30 * 20: break
		if car.segment >= road.count - 3: break
	print("%s: %d ticks (%.1f s), segment %d/%d, vmax %.1f km/h, jumps %d, max air %d ticks, max height %.2f m, min height-road %.3f m, wall ticks %d, NaN %s, props hit %d, game crashes %d" % [
		track, t, t / 30.0, best, road.count - 1, vmax * 3.6, jumps, max_air, max_h, below, walls, nan, car.prop_hits, car.wall_spins])
	print("sound one-shots: %d landings after more than 10 ticks in the air (slot 37) at tick %s; %d wall crashes (slot 35)" % [
		lands.size(), ", ".join(lands), wall_snd])
	if OS.get_cmdline_user_args().has("--check"):
		var ok := best >= road.count - 3 and jumps == 10 and max_air == 42 and not nan and below >= -0.001
		print("full_drive: %s (expect segment %d/%d, 10 jumps, max air 42 ticks, no NaN, never below the road)" % ["PASS" if ok else "FAIL", road.count - 3, road.count - 1])
		quit(0 if ok else 1)
		return
	quit()
