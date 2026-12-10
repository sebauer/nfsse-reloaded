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
	car.rpm = int(red) - 300
	var mid := r.compute(car, 0.033).x
	car.rpm = int(red)
	var top := r.compute(car, 0.033).x
	var limiter: bool = mid > 0.0 and top > mid and top <= Rumble.LIMITER_MAX + 1e-6
	car.rpm = 3000
	car.surface = 1; car.surf_shoulder = {"grip": 0.5, "drag": 1.0, "roll": 0.1, "spin": true}
	car.v_long = 30.0
	var gravel_fast := r.compute(car, 0.033).x
	car.v_long = 8.0
	var gravel_slow := r.compute(car, 0.033).x
	car.v_long = 0.0
	var gravel_stop := r.compute(car, 0.033).x
	car.surf_shoulder = {"grip": 0.5, "drag": 1.0, "roll": 0.1, "spin": false}
	car.v_long = 30.0
	var grass_quiet := r.compute(car, 0.033).x
	var gravel: bool = gravel_fast > gravel_slow and gravel_slow > 0.0 and gravel_stop == 0.0 and grass_quiet == 0.0
	car.surface = 0
	r.hit_wall(15.0)
	var k0 := r.compute(car, 0.1).y
	var k1 := r.compute(car, 0.1).y
	var k_end := 0.0
	for i in 20: k_end = r.compute(car, 0.1).y
	var kick: bool = k0 == 1.0 and k1 < k0 and k1 > 0.0 and k_end == 0.0
	r.hit_cars(0.5)
	var light := r.compute(car, 0.0).y
	var soft: bool = light >= Rumble.KICK_MIN and light < 0.6
	r.kick = 0.0
	r.hit_prop(25.0)
	var prop: bool = absf(r.compute(car, 0.0).y - lerpf(Rumble.KICK_MIN, 1.0, 0.8)) < 1e-6
	r.kick = 0.0
	r.hit_prop(1.0)
	prop = prop and r.compute(car, 0.0).y == 0.0
	var ok := prop and calm and below and limiter and gravel and kick and soft
	print("rumble: %s (calm %s, below band %s, limiter %s %.2f -> %.2f, gravel %s %.2f / %.2f, kick %s %.2f -> %.2f, light hit %s %.2f, prop %s)" % [
		"PASS" if ok else "FAIL", calm, below, limiter, mid, top, gravel, gravel_fast, gravel_slow, kick, k0, k1, soft, light, prop])
	quit(0 if ok else 1)
