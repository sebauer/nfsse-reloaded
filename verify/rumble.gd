extends SceneTree
# Gamepad rumble strengths (rumble.gd, pure computation, no pad needed). --check: PASS / FAIL.
func _init() -> void:
	var car := CarModel.new()
	car.load_pbs(JSON.parse_string(FileAccess.get_file_as_string("res://cars/DVIPER.json")))
	var r := Rumble.new()
	var red := float(car.p.redline)
	car.rpm = 3000; car.surface = 0
	var calm: bool = r.compute(car, 0.033) == Vector2.ZERO
	car.rpm = int(red) - 700
	var below: bool = r.compute(car, 0.033) == Vector2.ZERO
	car.rpm = int(red) - 150
	var mid := r.compute(car, 0.033).x
	car.rpm = int(red)
	var top := r.compute(car, 0.033).x
	var limiter: bool = mid > 0.0 and top > mid and top <= Rumble.LIMITER_MAX + 1e-6
	car.rpm = 3000
	# gravel: irregular stones, mean level rising with the speed, bounded, silent at a standstill and on grass
	car.surface = 1; car.surf_shoulder = {"grip": 0.5, "drag": 1.0, "roll": 0.1, "spin": true}
	var gs := func(v: float) -> Array:
		car.v_long = v
		var lo := 9.0; var hi := 0.0; var sum := 0.0; var st := 0.0
		for n in 60:
			var o := r.compute(car, 1.0 / 60.0)
			lo = minf(lo, o.x); hi = maxf(hi, o.x); sum += o.x; st = maxf(st, o.y)
		return [sum / 60.0, lo, hi, st]
	var g_fast: Array = gs.call(30.0)
	var g_slow: Array = gs.call(8.0)
	car.v_long = 0.0
	var gravel_stop := r.compute(car, 0.033).x
	car.surf_shoulder = {"grip": 0.5, "drag": 1.0, "roll": 0.1, "spin": false}
	car.v_long = 30.0
	var grass_quiet := r.compute(car, 0.033).x
	var gravel: bool = g_fast[0] > g_slow[0] and g_slow[0] > 0.0 and gravel_stop == 0.0 and grass_quiet == 0.0 \
		and g_fast[2] - g_fast[1] > 0.1 and g_fast[2] <= Rumble.GRAVEL_MAX * 1.25 and g_fast[3] > 0.0 and g_fast[3] < 0.15
	# priority: a wall hit ducks the gravel
	car.surf_shoulder = {"grip": 0.5, "drag": 1.0, "roll": 0.1, "spin": true}
	r.clear(); r.compute(car, 0.02); var g_alone := r.last_gravel.x
	r.clear(); r.hit_wall(15.0); r.compute(car, 0.02); var g_ducked := r.last_gravel.x
	var duck: bool = g_alone > 0.0 and g_ducked < g_alone * 0.5
	car.surface = 0; car.v_long = 0.0; r.clear()
	# wall kick: instant, exponential decay, gone
	r.hit_wall(15.0)
	var k0 := r.compute(car, 0.1).y
	var k1 := r.compute(car, 0.1).y
	var k_end := 0.0
	for i in 20: k_end = r.compute(car, 0.1).y
	var kick: bool = k0 == 1.0 and k1 < k0 * 0.5 and k1 > 0.0 and k_end == 0.0
	# rebound: a hard hit comes back after REBOUND_DELAY, a light one not
	r.clear(); r.hit_wall(15.0)
	var reb := []
	for n in 12: reb.append(r.compute(car, 0.02).y)
	var rebound: bool = maxf(reb[6], reb[7]) > reb[5]       # t = 0.12 / 0.14 s: up again after 0.10 s
	r.clear(); r.hit_cars(0.5)
	var light := r.compute(car, 0.0).y
	var soft: bool = light >= Rumble.KICK_MIN and light < 0.6
	# car-to-car longer than a wall, at the same start
	r.clear(); r.hit_wall(7.5); r.compute(car, 0.2); var w_t := r.compute(car, 0.0).y
	r.clear(); r.hit_cars(3.0); r.compute(car, 0.2); var c_t := r.compute(car, 0.0).y
	var shapes: bool = c_t > w_t
	r.clear()
	r.hit_prop(25.0)
	var prop: bool = absf(r.compute(car, 0.0).y - lerpf(Rumble.KICK_MIN, 1.0, 0.8)) < 1e-6
	r.clear()
	r.hit_prop(1.0)
	prop = prop and r.compute(car, 0.0).y == 0.0
	# landing by its speed
	r.clear(); r.land(3.0); var l_soft := r.compute(car, 0.0).y
	r.clear(); r.land(8.0); var l_hard := r.compute(car, 0.0).y
	r.clear(); r.land(0.2); var l_none := r.compute(car, 0.0).y
	var landing: bool = l_hard > l_soft and l_soft > 0.0 and l_none == 0.0
	# shift tick: weak only, short, stronger at full throttle
	r.clear(); r.shift(0.0)
	var s0 := r.compute(car, 0.033)
	var s1 := r.compute(car, 0.033)
	var s2 := r.compute(car, 0.033)
	r.clear(); r.shift(1.0); var s_full := r.compute(car, 0.033).x
	var shift: bool = s0.x > 0.0 and s0.y == 0.0 and s1.x > 0.0 and s2.x == 0.0 and s_full > s0.x
	# tyres: squeal while moving, silent at a standstill, locked coarser
	r.clear(); car.squeal = true; car.v_long = 20.0
	var sq := r.compute(car, 0.033)
	car.v_long = 0.0
	var sq_stop := r.compute(car, 0.033)
	car.squeal = false; car.locked_f = true; car.v_long = 20.0
	var lk := r.compute(car, 0.033)
	car.locked_f = false; car.v_long = 0.0
	var tyres: bool = sq.x > 0.0 and sq.y == 0.0 and sq_stop == Vector2.ZERO and lk.x > sq.x and lk.y > 0.0
	# crash: a strong rumble-out at its start, decaying to 0 while crashed
	r.clear(); car.crashed = true
	var c0 := r.compute(car, 0.05).y
	var c_half := 0.0
	for n in 10: c_half = r.compute(car, 0.05).y
	var c_end := 0.0
	for n in 30: c_end = r.compute(car, 0.05).y
	car.crashed = false
	var crash: bool = c0 >= 0.9 and c_half < c0 and c_half > 0.0 and c_end == 0.0
	# strength: 0 = silence, 0.5 halves
	r.clear(); r.hit_cars(3.0); var full := r.compute(car, 0.0)
	r.clear(); r.strength = 0.5; r.hit_cars(3.0); var half := r.compute(car, 0.0)
	r.clear(); r.strength = 0.0; r.hit_cars(3.0); var none := r.compute(car, 0.0)
	r.strength = 1.0
	var scale: bool = full.y > 0.0 and absf(half.y - full.y * 0.5) < 1e-6 and absf(half.x - full.x * 0.5) < 1e-6 and none == Vector2.ZERO
	var ok := prop and calm and below and limiter and gravel and kick and soft and duck and rebound and shapes and landing \
		and shift and tyres and crash and scale
	print("rumble: %s (calm %s, below band %s, limiter %s %.2f -> %.2f, gravel %s mean %.2f / %.2f range %.2f..%.2f strong %.2f, duck %s %.2f -> %.2f, kick %s %.2f -> %.2f, rebound %s, light hit %s %.2f, car longer than wall %s %.2f / %.2f, prop %s, landing %s %.2f / %.2f, shift %s %.2f / %.2f, tyres %s squeal %.2f locked %.2f+%.2f, crash %s %.2f -> %.2f -> %.2f, strength %s)" % [
		"PASS" if ok else "FAIL", calm, below, limiter, mid, top, gravel, g_fast[0], g_slow[0], g_fast[1], g_fast[2], g_fast[3],
		duck, g_alone, g_ducked, kick, k0, k1, rebound, soft, light, shapes, c_t, w_t, prop, landing, l_soft, l_hard,
		shift, s0.x, s_full, tyres, sq.x, lk.x, lk.y, crash, c0, c_half, c_end, scale])
	quit(0 if ok else 1)
