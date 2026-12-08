extends SceneTree
# Headless check of the AI driver's rubber band (ai_driver.gd, AiDriver.rubber, docs/AI_DRIVER.md "Rubber band").
# A simulated player: a scripted place along the road, the opponent's own run without the rubber band shifted by
# RB_OFFSET m ahead or behind (so without the rubber band the gap stays exactly RB_OFFSET; a constant pace from a
# standing start would pass the launching opponent first), or standing still RB_OFFSET m ahead. Per track (default AL1 and the circuit TR1, if exported) and case the opponent drives SECONDS from its
# grid place with the rubber band on; the gap is compared with the run without it.
# The opponent drives at AiDriver.STRENGTH_DEFAULT with the rubber band's default knobs (AiDriver.rb_reset()).
# PASS per case: factors act in the right direction (player ahead of the AI = AI behind: k > 0, the strength stays,
# grip > 1, power > 1, no speed cap; player behind: k < 0, strength below the base, speed cap < 1, no extra grip or
# power), the gap after SECONDS is smaller than without the rubber band, no wall ticks, no NaN, no recovery; where the
# AI gains or loses (_split: the time per node against the run without, split into corners and straights by the base
# profile, CORNER_SHARE): behind it gains per second in corners at least BEHIND_CORNER_MIN of what it gains on straights (the grip boost: the corners are no longer the weak part), ahead it loses
# on straights at least STRAIGHT_LOSS_MIN of what it loses per second in corners (the cap tightens the straights);
# with the player standing still RB_OFFSET m ahead the rubber band stays neutral the whole time (k = 0, grip and power
# 1) and the run is identical to the one without it; with the rubber band off (player 300 m ahead fed in anyway) the
# run is identical to the one without. With the default car on AL1 also the mismatched cars (_mismatch): AI Diablo vs
# a player RX-7 (the Diablo's lead stays within MISMATCH_GAP_MAX) and AI RX-7 vs a player Diablo (closer than without).
#   Godot --headless --path . -s res://verify/rubber_band.gd -- [--track=<T>] [--car=<CAR>] [--check]
const RB_OFFSET := 300.0           # m between the simulated player and the opponent at the start
const MISMATCH_SECONDS := 150.0   # s of the mismatched-car cases (AL1; the RX-7 needs about 170 s to the finish)
const MISMATCH_SETTLE := 40.0      # s: from here on the Diablo's lead must stay within MISMATCH_GAP_MAX
const MISMATCH_GAP_MAX := 400.0    # m
const SECONDS := 60.0              # s of driving per case (circuits: at most 40, within the first lap)
const CORNER_SHARE := 0.98         # a node is a corner (or its braking) where the base profile is below this x top speed
const STRAIGHT_LOSS_MIN := 0.5     # ahead: loss per second on straights >= this x the loss per second in corners
const BEHIND_CORNER_MIN := 0.8     # behind: gain per second in corners >= this x the gain on straights (the owner's knobs, grip and power both +12 %, help about evenly, like the original's single factor; TR1 at 0.95: +3.1 % vs +3.3 %)

func _init() -> void:
	var tracks: Array[String] = ["AL1", "TR1"]; var car_id := "DVIPER"
	var args := OS.get_cmdline_user_args()
	for a in args:
		if a.begins_with("--track="): tracks = [a.substr(8)]
		if a.begins_with("--car="): car_id = a.substr(6).to_upper()
	var pbs: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://cars/%s.json" % car_id))
	AiDriver.rb_reset()
	var ok := true
	for track in tracks:
		var road := TrackRoad.load_json("res://tracks/%s/%s_road.json" % [track, track])
		if road == null:
			print("%s: not exported, skipped" % track)
			ok = ok and track != "AL1"
			continue
		ok = _track(road, pbs) and ok
		if track == "AL1" and car_id == "DVIPER": ok = _mismatch(road) and ok
	print("rubber_band: %s (expect the factors in the right direction, the gap smaller than without the rubber band, behind: gains in corners too, ahead: loses on straights too, no wall ticks / NaN / recovery, neutral with the player standing, off = without)" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)

func _track(road: TrackRoad, pbs: Dictionary) -> bool:
	var secs := SECONDS if not road.closed else 40.0
	var ticks := int(secs * AiDriver.TICK)
	var off := _drive(road, pbs, false, 0.0, 0.0, ticks, PackedFloat32Array(), pbs)
	var pace: float = (off.prog - off.prog0) / secs            # nodes per second
	_ghost = off.trace
	print("%s %s: %.0f s per case, the AI's mean pace %.1f m/s, rubber band profiles built in %.0f ms (once per track, car, strength)" % [
		road.track_name, pbs.get("_name", "?"), secs, pace * AiDriver.RB_NODE_LEN, off.rb_ms])
	var ok := true
	var nodes := RB_OFFSET / AiDriver.RB_NODE_LEN
	var s0 := AiDriver.STRENGTH_DEFAULT
	for c in [["player ahead (AI behind)", nodes, 1.0, true], ["player behind (AI ahead)", -nodes, 1.0, true],
			["player standing ahead", nodes, 0.0, true], ["rubber band off, player ahead", nodes, 1.0, false]]:
		var on := _drive(road, pbs, c[3], c[1], c[2], ticks, _ghost, pbs, true)
		var gap_off: float = -c[1] * AiDriver.RB_NODE_LEN if c[2] > 0.0 else (off.prog - off.prog0 - c[1]) * AiDriver.RB_NODE_LEN
		var gaps := []
		for g in on.gaps: gaps.append("%+.0f" % g)
		var good: bool = on.walls == 0 and not on.nan and on.rec == 0
		var what := ""
		var same: bool = on.trace == off.trace
		if not c[3]:
			good = good and same and on.p_max == 1.0 and on.g_max == 1.0
			what = "run %s the one without (place and speed every tick), grip max %.3f, power max %.3f" % [
				"identical to" if same else "DIFFERENT from", on.g_max, on.p_max]
		elif c[2] == 0.0:
			good = good and on.k_max == 0.0 and on.k_min == 0.0 and on.p_max == 1.0 and on.g_max == 1.0 and same
			what = "neutral: k %+.2f ... %+.2f, grip max %.3f, power max %.3f, run %s the one without" % [on.k_min, on.k_max,
				on.g_max, on.p_max, "identical to" if same else "DIFFERENT from"]
		else:
			var sp := _split(road, on, off)
			var rate_c: float = sp[0] / maxf(sp[2], 0.1); var rate_s: float = sp[1] / maxf(sp[3], 0.1)
			if c[1] > 0.0:
				good = good and on.k_max > 0.5 and on.k_min >= 0.0 and on.s_min == s0 and on.s_max == s0 and on.sf_min == 1.0
				good = good and on.g_max > 1.0 + 0.5 * AiDriver.RB_GRIP_BEHIND and on.p_max > 1.02 and rate_c >= BEHIND_CORNER_MIN * rate_s and sp[0] > 0.0
			else:
				good = good and on.k_min < -0.5 and on.k_max <= 0.0 and on.s_min < s0 - 0.03 and on.sf_min < 0.9 and on.p_max == 1.0
				good = good and on.g_max == 1.0 and sp[1] < 0.0 and rate_s <= STRAIGHT_LOSS_MIN * rate_c
			good = good and absf(on.gap) < absf(gap_off) - 20.0
			what = "gap %+.0f m after %.0f s (without the rubber band %+.0f m); k %+.2f ... %+.2f, strength %.2f ... %.2f, grip x%.3f max, speed x%.3f min, power x%.3f max; %s" % [
				on.gap, secs, gap_off, on.k_min, on.k_max, on.s_min, on.s_max, on.g_max, on.sf_min, on.p_max, _split_text(sp)]
		print("  %s: %s; gap every 10 s %s m; wall ticks %d, NaN %s, recoveries %d: %s" % [c[0], what, " ".join(gaps), on.walls, on.nan, on.rec,
			"ok" if good else "FAIL"])
		ok = ok and good
	return ok

## Mismatched cars on AL1 (both from the same grid place, the player simulated by the other car's AI run without the
## rubber band, same strength): the AI Diablo (LDIABL) against a player RX-7 (MRX7): without the rubber band the
## Diablo pulls away; with it the gap must stay within MISMATCH_GAP_MAX after the first MISMATCH_SETTLE s. And the AI
## RX-7 against a player Diablo: the rubber band must bring the RX-7 closer than without (reported).
func _mismatch(road: TrackRoad) -> bool:
	if not FileAccess.file_exists("res://cars/LDIABL.json") or not FileAccess.file_exists("res://cars/MRX7.json"): return true
	var dia: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://cars/LDIABL.json"))
	var rx7: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://cars/MRX7.json"))
	var ticks := int(MISMATCH_SECONDS * AiDriver.TICK)
	var ok := true
	for c in [[dia, rx7, "AI Diablo vs player RX-7"], [rx7, dia, "AI RX-7 vs player Diablo"]]:
		var ghost: PackedFloat32Array = _drive(road, c[1], false, 0.0, 0.0, ticks, PackedFloat32Array(), c[1]).trace
		var off := _drive(road, c[0], false, 0.0, 0.0, ticks, ghost, c[1])
		var on := _drive(road, c[0], true, 0.0, 1.0, ticks, ghost, c[1])
		var g_off := []; var g_on := []
		for g in off.gaps: g_off.append("%+.0f" % g)
		var worst := 0.0
		for i in on.gaps.size():
			g_on.append("%+.0f" % on.gaps[i])
			if (i + 1) * 10.0 >= MISMATCH_SETTLE: worst = maxf(worst, on.gaps[i])
		var good: bool = on.walls == 0 and not on.nan and on.rec == 0
		var what := ""
		if c[0] == dia:
			good = good and worst <= MISMATCH_GAP_MAX
			what = "largest gap from %.0f s on %+.0f m (<= %.0f), slowest cap %.1f m/s" % [MISMATCH_SETTLE, worst, MISMATCH_GAP_MAX, on.sf_min_v]
		else:
			good = good and on.gaps[-1] > off.gaps[-1]
			what = "gap at %.0f s %+.0f m (without %+.0f m), power x%.3f max" % [MISMATCH_SECONDS, on.gaps[-1], off.gaps[-1], on.p_max]
		print("  %s (AL1, %.0f s): gap every 10 s without the rubber band %s m; with it %s m; %s; wall ticks %d, NaN %s, recoveries %d: %s" % [
			c[2], MISMATCH_SECONDS, " ".join(g_off), " ".join(g_on), what, on.walls, on.nan, on.rec, "ok" if good else "FAIL"])
		ok = ok and good
	return ok

var _ghost := PackedFloat32Array()   # the run without the rubber band: progress and speed per tick

## The opponent from its grid place for `ticks`; rubber band on with the simulated player `start` nodes ahead of the
## opponent's start: moving = the run without the rubber band (_ghost) shifted by `start`, else standing there.
## feed: the player's place goes to the driver even with the rubber band off (the off case: must change nothing).
func _drive(road: TrackRoad, pbs: Dictionary, rubber: bool, start: float, moving: float, ticks: int,
		ghost: PackedFloat32Array, player_pbs: Dictionary, feed := false) -> Dictionary:
	var car := CarModel.new()
	car.load_pbs(pbs); car.set_track(road); Opponent.grid(car, road, 0.5)
	var ai := AiDriver.new()
	ai.rubber = rubber
	ai.setup(car, road)
	if rubber or feed: ai.set_player_car(player_pbs)
	var t0 := Time.get_ticks_usec()
	ai.start_here()
	var r := {"prog0": ai.progress, "walls": 0, "nan": false, "k_min": 0.0, "k_max": 0.0, "s_min": 1.0, "s_max": 0.0,
		"sf_min": 1.0, "sf_min_v": INF, "p_max": 1.0, "g_max": 1.0, "gaps": [], "trace": PackedFloat32Array(), "rb_ms": ai.rb_build_ms if ai.rb_build_ms > 0.0 else (Time.get_ticks_usec() - t0) / 1000.0}
	var p0: float = r.prog0 + start
	for t in ticks:
		if rubber or feed:
			var g := mini(t, ghost.size() / 2 - 1)
			var pf := p0 if moving == 0.0 else ghost[2 * g] + start
			ai.set_player(pf if not road.closed else fposmod(pf, road.count), ghost[2 * g + 1] * moving)
		r.trace.append(ai.progress); r.trace.append(car.v_long)
		ai.tick()
		if car.wall_side != 0: r.walls += 1
		if is_nan(car.pos.x) or is_nan(car.v_long) or is_nan(car.heading): r.nan = true; break
		r.k_min = minf(r.k_min, ai.rb_k); r.k_max = maxf(r.k_max, ai.rb_k)
		r.s_min = minf(r.s_min, ai.strength_eff()); r.s_max = maxf(r.s_max, ai.strength_eff())
		r.sf_min = minf(r.sf_min, ai.speed_factor()); r.p_max = maxf(r.p_max, car.power_scale)
		r.g_max = maxf(r.g_max, car.grip_scale)
		if (t + 1) % (10 * int(AiDriver.TICK)) == 0:
			if rubber: r.gaps.append(ai.rb_gap)
			elif ghost.size() > 0: r.gaps.append((ai.progress - ghost[2 * mini(t + 1, ghost.size() / 2 - 1)]) * AiDriver.RB_NODE_LEN)
		if rubber: r.sf_min_v = minf(r.sf_min_v, ai.speed_factor() * ai.cap_ref())
	r.prog = ai.progress; r.gap = ai.rb_gap; r.rec = ai.recoveries
	# corner = the base profile below CORNER_SHARE x the top speed (a corner or the braking for it), else straight
	var corner := PackedByteArray(); corner.resize(road.count)
	for i in road.count: corner[i] = 1 if ai.vmax[i] < CORNER_SHARE * float(ai.cal.vtop) else 0
	r.corner = corner
	return r

## Time gained by run `on` against run `off` (both from the same place), split by the stretch class of each node passed
## by both: [s gained in corners, s on straights, s spent in corners by `off`, s on straights] (gained > 0 = `on` faster).
func _split(road: TrackRoad, on: Dictionary, off: Dictionary) -> Array:
	var t_on := _node_ticks(on.trace); var t_off := _node_ticks(off.trace)
	var g := [0.0, 0.0, 0.0, 0.0]
	var n0 := int(floorf(off.prog0)) + 1
	for n in range(n0, n0 + mini(t_on.size(), t_off.size()) - 1):
		var k := n - n0
		if k + 1 >= t_on.size() or k + 1 >= t_off.size(): break
		var d_off := float(t_off[k + 1] - t_off[k]) / AiDriver.TICK
		var d_on := float(t_on[k + 1] - t_on[k]) / AiDriver.TICK
		var c: int = 0 if off.corner[road.node(n)] != 0 else 1
		g[c] += d_off - d_on; g[c + 2] += d_off
	return g

## Tick at which the run first reached each whole node from its start (progress per tick in trace[2 t]).
func _node_ticks(trace: PackedFloat32Array) -> PackedInt32Array:
	var out := PackedInt32Array()
	var next := int(floorf(trace[0])) + 1
	for t in trace.size() / 2:
		while trace[2 * t] >= float(next): out.append(t); next += 1
	return out

func _split_text(g: Array) -> String:
	return "AI gains %+.2f s in corners (%.0f s there, %+.1f %%), %+.2f s on straights (%.0f s, %+.1f %%)" % [
		g[0], g[2], 100.0 * g[0] / maxf(g[2], 0.1), g[1], g[3], 100.0 * g[1] / maxf(g[3], 0.1)]
