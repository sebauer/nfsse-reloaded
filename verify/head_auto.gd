extends SceneTree
# Headlights Auto in a day scene (car_lights.gd auto_step / auto_update: like a real car's light sensor). Headless, cheap:
#   Godot --headless --path . -s res://verify/head_auto.gd
#     1. Timeline (auto_step, 30 Hz ticks; phases relative to the delays): open 1 s, tunnel 0.6 × ON (stays off),
#        open 1 s, tunnel ON + 0.5 s (on at the on delay), open 0.6 × OFF (stays on), tunnel 0.6 × ON (stays on, the
#        off timer starts again), open OFF + 1 s (off at the off delay); ON / OFF = CarLights.head_on_delay /
#        head_off_delay, set to their defaults HEAD_AUTO_ON_S / _OFF_S at the start; switches within one tick of their time, the amount fully there HEAD_AUTO_FADE_S later and
#        ramping (no step above one tick's share of the fade). A start on a tunnel node: on at once; on an open one: off.
#     2. CY2 road (auto_update with the car's segment and tick count): a drive at 100 km/h from node 330 to 380: fully on
#        in tunnel 1 (336-347, 73 m) and in tunnel 2 (364-371, 50 m); then a teleport to node 1230 (more than
#        HEAD_AUTO_JUMP nodes: reset) and a drive at 200 km/h through the 24 m underpass 1244-1247: stays off.
#     3. CL3 road: a drive at 100 km/h from node 400 to 680 through the forest roof (mode 8, nodes 428-635, 1241 m):
#        off before it, fully on from node 440 to 635, off again (amount 0) from node 650 on.
#     Prints PASS / FAIL, exits 1 on a FAIL.
const TICK := 1.0 / CarModel.TICK
var fails := 0

func _expect(ok: bool, msg: String) -> void:
	print(("  ok    " if ok else "  FAIL  ") + msg)
	if not ok: fails += 1

func _initialize() -> void:
	CarLights.head_on_delay = CarLights.HEAD_AUTO_ON_S; CarLights.head_off_delay = CarLights.HEAD_AUTO_OFF_S   # defaults
	_timeline()
	_cy2()
	_cl3()
	print("head_auto: " + ("PASS" if fails == 0 else "FAIL"))
	quit(0 if fails == 0 else 1)

## --- 1. timeline ------------------------------------------------------------------------------------------------

func _timeline() -> void:
	var cl := CarLights.new()
	var on_s := CarLights.head_on_delay; var off_s := CarLights.head_off_delay
	var plan := [[false, 1.0], [true, 0.6 * on_s], [false, 1.0], [true, on_s + 0.5], [false, 0.6 * off_s],
			[true, 0.6 * on_s], [false, off_s + 1.0]]
	cl.auto_reset()
	var t := 0.0; var prev := cl.auto_step(0.0, false)
	_expect(prev == 0.0 and not cl.auto_on, "start on an open node: off")
	var flips: Array = []                    # [time, on]
	var full_at: Array = []                  # [time, amount] when the amount reaches 0 / 1 after a flip
	var max_step := 0.0
	var on_in_short := false                 # on during the 0.5 s tunnel after open road
	var starts: Array[float] = []
	for ph: Array in plan:
		starts.append(t)
		var n := int(round(float(ph[1]) / TICK))
		for k in n:
			var was := cl.auto_on
			var a := cl.auto_step(TICK, ph[0])
			t += TICK
			if cl.auto_on != was: flips.append([t, cl.auto_on])
			if (a == 1.0 and prev < 1.0) or (a == 0.0 and prev > 0.0): full_at.append([t, a])
			max_step = maxf(max_step, absf(a - prev)); prev = a
			if starts.size() == 2 and a > 0.0: on_in_short = true
	var tol := TICK * 1.01
	_expect(not on_in_short, "%.2f s tunnel after open road: stays off" % (0.6 * on_s))
	_expect(flips.size() == 2, "two switches (on, off), got %s" % [flips])
	if flips.size() == 2:
		var t_on: float = flips[0][0] - starts[3]; var t_off: float = flips[1][0] - starts[6]
		_expect(flips[0][1] == true and absf(t_on - on_s) <= tol,
				"on %.3f s into the long tunnel (head_on_delay %.2f)" % [t_on, on_s])
		_expect(flips[1][1] == false and absf(t_off - off_s) <= tol,
				"off %.3f s into the last open stretch (head_off_delay %.2f; the short open gap and the short tunnel kept it on)" % [
				t_off, off_s])
		_expect(full_at.size() == 2 and absf(float(full_at[0][0]) - float(flips[0][0]) - CarLights.HEAD_AUTO_FADE_S) <= tol
				and absf(float(full_at[1][0]) - float(flips[1][0]) - CarLights.HEAD_AUTO_FADE_S) <= tol,
				"fades over HEAD_AUTO_FADE_S %.1f s (full / dark at %s)" % [CarLights.HEAD_AUTO_FADE_S, full_at])
	_expect(max_step <= TICK / CarLights.HEAD_AUTO_FADE_S + 1e-4, "no step above a tick's share of the fade (largest %.3f)" % max_step)
	cl.auto_reset()
	_expect(cl.auto_step(TICK, true) == 1.0 and cl.auto_on, "start on a tunnel node: on at once")
	cl.free()

## --- 2. CY2 -----------------------------------------------------------------------------------------------------

## Drives from node `a` to node `b` at `kmh` along the node line (auto_update per 30 Hz tick, the car's tick count
## `ticks` on). Returns [max amount per tunnel run [from, to] in `runs`, ticks, log of switches].
func _drive(cl: CarLights, road: TrackRoad, a: int, b: int, kmh: float, ticks: int, runs: Array) -> Array:
	var v := kmh / 3.6 * TICK               # m per tick
	var mx: Array[float] = []; mx.resize(runs.size()); mx.fill(-1.0)
	var seg := a; var along := 0.0; var log: Array = []
	var was := cl.auto_on
	while seg < b:
		var amt := cl.auto_update(road, seg, ticks)
		if cl.auto_on != was: log.append("%s at node %d" % ["on" if cl.auto_on else "off", seg]); was = cl.auto_on
		for r in runs.size():
			if seg >= int(runs[r][0]) and seg <= int(runs[r][1]): mx[r] = maxf(mx[r], amt)
		ticks += 1; along += v
		while seg < b and along >= road.pos[seg].distance_to(road.pos[seg + 1]):
			along -= road.pos[seg].distance_to(road.pos[seg + 1]); seg += 1
	return [mx, ticks, log]

func _cy2() -> void:
	var road := TrackRoad.load_json("res://tracks/CY2/CY2_road.json")
	if road == null: _expect(false, "no CY2 road (tracks/CY2/CY2_road.json)"); return
	var cl := CarLights.new()
	cl.auto_reset()
	var r := _drive(cl, road, 330, 380, 100.0, 1000, [[336, 347], [364, 371]])
	var mx: Array[float] = r[0]
	print("  CY2 330 ... 380 at 100 km/h: %s" % [r[2]])
	_expect(mx[0] >= 0.999, "CY2 tunnel 1 (336-347, 73 m) at 100 km/h: lights fully on (max %.2f)" % mx[0])
	_expect(mx[1] >= 0.999, "CY2 tunnel 2 (364-371, 50 m) at 100 km/h: lights fully on (max %.2f)" % mx[1])
	# teleport: no reset call, the jump of the segment resets it (open node: off at once)
	r = _drive(cl, road, 1230, 1260, 200.0, int(r[1]), [[1244, 1247], [1230, 1260]])
	mx = r[0]
	print("  CY2 1230 ... 1260 at 200 km/h: %s" % [r[2]])
	_expect(mx[1] == 0.0, "CY2 underpass 1244-1247 (24 m) at 200 km/h: lights stay off (max %.2f; teleport from node 380 reset them)" % mx[1])
	cl.free()

## --- 3. CL3 forest ----------------------------------------------------------------------------------------------

func _cl3() -> void:
	var road := TrackRoad.load_json("res://tracks/CL3/CL3_road.json")
	if road == null: _expect(false, "no CL3 road (tracks/CL3/CL3_road.json)"); return
	var cl := CarLights.new()
	cl.auto_reset()
	var v := 100.0 / 3.6 * TICK              # m per tick
	var seg := 400; var along := 0.0; var ticks := 1000; var log: Array = []; var was := cl.auto_on
	var before := 0.0; var inside := 1.0; var after := 0.0
	while seg < 680:
		var amt := cl.auto_update(road, seg, ticks)
		if cl.auto_on != was: log.append("%s at node %d" % ["on" if cl.auto_on else "off", seg]); was = cl.auto_on
		if seg < 428: before = maxf(before, amt)
		elif seg >= 440 and seg <= 635: inside = minf(inside, amt)
		elif seg >= 650: after = maxf(after, amt)
		ticks += 1; along += v
		while seg < 680 and along >= road.pos[seg].distance_to(road.pos[seg + 1]):
			along -= road.pos[seg].distance_to(road.pos[seg + 1]); seg += 1
	print("  CL3 400 ... 680 at 100 km/h: %s" % [log])
	_expect(before == 0.0, "CL3 before the forest (400-427): off (max %.2f)" % before)
	_expect(inside >= 0.999, "CL3 forest roof (mode 8) 440-635: lights fully on (min %.2f)" % inside)
	_expect(after == 0.0, "CL3 after the forest (650-680): off again (max %.2f)" % after)
	cl.free()
