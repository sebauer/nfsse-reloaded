extends SceneTree
# Tunnel sound fade (Reloaded only, sound_logic.gd smooth_tunnel) and the tunnel reverb (sound_buses.gd). The car is moved one segment per tick through the
# first tunnel of a track at a fixed speed, one sound pass per tick, with the fade off (the game) and on.
# 1. Wind (slot 41) on --track (default AL3): off = the game's hard switch in one tick at each portal; on = volume
#    and pitch ramp over the fade time, equal to the game's values outside the ramps.
# 2. TR6 tunnel one-shot (slot 80, rand() fed so that it starts on the first and on the last tunnel tick): off = full
#    volume at once, the late one plays on after the exit; on = the first ramps up with the fade, the late one fades
#    out after the exit and is stopped when the fade is over.
# 3. The tunnel reverb on the SFX bus (headless: the effect's values): dry (disabled) on the open road before the
#    tunnel, rising at the entrance, the full wet level REVERB_WET from REVERB_FADE into the tunnel on, falling after the exit.
# --track=AL3 --speed=30 (m/s, car +0x70) --fade=0.25 --check (expects tunnels longer than the fade, as AL3's first
# one, 24 segments, and TR6's)
func _initialize() -> void:
	var track := "AL3"; var speed := 30.0; var fade := 0.25; var check := false
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--track="): track = a.substr(8)
		if a.begins_with("--speed="): speed = float(a.substr(8))
		if a.begins_with("--fade="): fade = float(a.substr(7))
		if a == "--check": check = true
	var fade_ticks := ceili(fade * CarModel.TICK) - 1      # ticks strictly between the two values of a ramp
	var pad := fade_ticks + 4                               # ticks of open road before and after
	var ok := _wind(track, speed, fade, fade_ticks, pad)
	ok = _tr6_shot(speed, fade, fade_ticks, pad) and ok
	if check: print("tunnel_fade: ", "PASS" if ok else "FAIL")
	quit()

## First tunnel of a road: [first, last] segment, or [] without one.
func _tunnel(road: TrackRoad) -> Array:
	var first := -1; var last := -1
	for s in road.count:
		if TrackModes.is_tunnel(TrackModes.mode_at(road, s)):
			if first < 0: first = s
			last = s
		elif first >= 0: break
	return [] if first < 0 else [first, last]

func _wind(track: String, speed: float, fade: float, fade_ticks: int, pad: int) -> bool:
	var road := TrackRoad.load_json("res://tracks/%s/%s_road.json" % [track, track])
	var tn := _tunnel(road)
	if tn.is_empty():
		print("ERROR: no tunnel on ", track); return false
	var segs := range(maxi(tn[0] - pad, 0), mini(tn[1] + 1 + pad, road.count))
	print("wind, %s: tunnel segments %d..%d, speed %.0f m/s, fade %.2f s" % [track, tn[0], tn[1], speed, fade])
	var off := _run(road, segs, speed, false, fade, [])
	var on := _run(road, segs, speed, true, fade, [])
	var jumps_off := 0; var ramp_in := 0; var ramp_out := 0; var max_step_on := 0
	var line := ""
	for i in segs.size():
		var tun := TrackModes.is_tunnel(TrackModes.mode_at(road, segs[i]))
		if i > 0:
			if absi(off[i][0].x - off[i - 1][0].x) > 10: jumps_off += 1
			max_step_on = maxi(max_step_on, absi(on[i][0].x - on[i - 1][0].x))
		var mid: bool = on[i][0] != off[i][0]
		if mid and tun: ramp_in += 1
		if mid and not tun: ramp_out += 1
		if segs[i] <= tn[0] + pad or segs[i] >= tn[1] - 2:
			line += "seg %d %s  off vol %3d pitch %3d | on vol %3d pitch %3d\n" % [segs[i], "T" if tun else ".",
					off[i][0].x, off[i][0].y, on[i][0].x, on[i][0].y]
	print(line.strip_edges())
	print("off: %d hard steps; on: %d ticks fading in, %d fading out (expected %d each), largest step %d" %
			[jumps_off, ramp_in, ramp_out, fade_ticks, max_step_on])
	# the reverb: index of the first tunnel tick, of the first tick after it
	var t0 := segs.find(tn[0]); var t1 := segs.find(tn[1] + 1)
	var full := ceili(CarSound.REVERB_FADE * CarModel.TICK)
	var rev_ok: bool = on[0][2] == 0.0 and t1 - t0 > full
	for i in range(t0, t0 + full): rev_ok = rev_ok and on[i][2] > 0.0 and on[i][2] <= on[i + 1][2]
	for i in range(t0 + full, t1): rev_ok = rev_ok and is_equal_approx(on[i][2], SoundBuses.REVERB_WET)
	for i in range(t1, segs.size()): rev_ok = rev_ok and on[i][2] < on[i - 1][2]
	print("reverb wet: open road %.2f, entrance tick %.3f, deep %.2f (REVERB_WET %.2f), exit +1 tick %.3f, last %.3f: %s" % [
		on[0][2], on[t0][2], on[t0 + full][2], SoundBuses.REVERB_WET, on[t1][2], on[segs.size() - 1][2], "ok" if rev_ok else "NO"])
	return jumps_off == 2 and ramp_in == fade_ticks and ramp_out == fade_ticks and max_step_on < 10 and rev_ok

func _tr6_shot(speed: float, fade: float, fade_ticks: int, pad: int) -> bool:
	var road := TrackRoad.load_json("res://tracks/TR6/TR6_road.json")
	var tn := _tunnel(road)
	if tn.is_empty():
		print("ERROR: no tunnel on TR6"); return false
	var segs := range(maxi(tn[0] - pad, 0), mini(tn[1] + 1 + pad, road.count))
	var shots := [tn[0], tn[1]]                             # slot 80 starts on these segments
	print("slot 80, TR6: tunnel segments %d..%d, shots on %d and %d" % [tn[0], tn[1], tn[0], tn[1]])
	var off := _run(road, segs, speed, false, fade, shots)
	var on := _run(road, segs, speed, true, fade, shots)
	var line := ""
	var in_off: Array[int] = []; var in_on: Array[int] = []; var out_off: Array[int] = []; var out_on: Array[int] = []
	for i in segs.size():
		var s: int = segs[i]
		if s >= tn[0] and s <= tn[0] + fade_ticks + 1:
			in_off.append(off[i][1]); in_on.append(on[i][1])
		if s >= tn[1] and s <= tn[1] + fade_ticks + 2:
			out_off.append(off[i][1]); out_on.append(on[i][1])
		if (s >= tn[0] - 1 and s <= tn[0] + fade_ticks + 1) or (s >= tn[1] - 1 and s <= tn[1] + fade_ticks + 2):
			line += "seg %d %s  slot 80 vol off %3d | on %3d\n" % [s, "T" if TrackModes.is_tunnel(TrackModes.mode_at(road, s))
					else ".", off[i][1], on[i][1]]
	print(line.strip_edges() + "   (-1 = not playing)")
	var full := in_off[0]
	var ok := full > 0 and in_off.all(func(v: int) -> bool: return v == full)          # off: full at once
	ok = ok and out_off.all(func(v: int) -> bool: return v == full)                  # off: plays on after the exit
	ok = ok and in_on[0] > 0 and in_on[0] < full / 4 and in_on[fade_ticks + 1] == full   # on: ramps up
	for k in range(1, in_on.size()): ok = ok and in_on[k] >= in_on[k - 1]
	ok = ok and out_on[0] == full and out_on[fade_ticks + 1] == -1                   # on: the late one starts full ...
	for k in range(1, fade_ticks + 1): ok = ok and out_on[k] > 0 and out_on[k] < out_on[k - 1]   # ... fades, stops
	print("off: full volume %d at once, plays on after the exit; on: ramps in, fades out and stops: %s" %
			[full, "yes" if ok else "NO"])
	return ok

## Per tick [wind [volume, pitch], slot 80 volume or -1, reverb wet], the car on segment segs[i] in tick i. shots: segments on
## which rand() is fed so that the TR6 tunnel one-shot starts (volume 126, centred), else so that it does not.
func _run(road: TrackRoad, segs: Array, speed: float, smooth: bool, fade: float, shots: Array) -> Array:
	var car := CarModel.new()
	car.load_pbs(JSON.parse_string(FileAccess.get_file_as_string("res://cars/DVIPER.json")))
	car.set_track(road)
	var snd := CarSound.new()
	root.add_child(snd)
	snd.car = car
	var err := snd.load_car("DVIPER")
	if err != "": print("ERROR: ", err); quit(1)
	for k: int in snd.slots: snd.slots[k].meta["detune_random"] = 0      # fixed one-shot length
	snd.in_car = true
	snd.logic.smooth_tunnel = smooth; snd.logic.tunnel_fade = fade
	var out := []
	for s: int in segs:
		car.segment = s; car.speed_est = speed; car.surface = 0
		snd.logic.rand_feed = [0xffff, 0x8000, 0 if s in shots else 0xffff]
		snd.tick()
		var shot := snd.tunnel_shot.vol if snd.tunnel_shot.slot == SoundLogic.SLOT_TUNNEL_TR6 else -1
		out.append([Vector2i(snd.wind.vol, snd.wind.pitch), shot, SoundBuses.reverb_wet_now()])
	snd.queue_free()
	return out
