extends SceneTree
# Standing start at full throttle on flat ground: 0-60 / 0-100 mph, quarter mile, top speed.
# --car=NAME --manual --rally --raw (pedals without ramp) --trace=FILE --ticks=N (default 1500) --throttle=0..1 (analog pedal, default 1); --check: compare with the
# reference values of the Viper (automatic), print PASS / FAIL and exit 1 on a failure.
# Automatic: the game's start, in N, shift-up key (D) pressed together with the throttle on the first tick;
# --ingear starts in D with the clutch engaged instead (the emulator harness's state, emu/harness.py).
# --manual: in 1st with the clutch engaged, no shifting.
func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var name := "DVIPER"; var auto := true; var rally := false; var trace := ""; var raw := false; var ticks := 1500; var thr := 1.0
	for a in args:
		if a.begins_with("--car="): name = a.substr(6)
		if a == "--manual": auto = false
		if a == "--rally": rally = true
		if a == "--raw": raw = true
		if a.begins_with("--trace="): trace = a.substr(8)
		if a.begins_with("--ticks="): ticks = int(a.substr(8))
		if a.begins_with("--throttle="): thr = float(a.substr(11))
	var ingear := args.has("--ingear") or not auto
	var check := args.has("--check")
	var car := CarModel.new()
	car.auto_shift = auto; car.mode_m = rally
	var data = JSON.parse_string(FileAccess.get_file_as_string(GamePaths.car_json(name)))
	car.start_in_gear = ingear
	car.load_pbs(data)
	car.ramp_pedals = not raw
	var MPH := 2.24
	var t60 := -1.0; var t100 := -1.0; var qm := -1.0; var qmv := 0.0; var dist := 0.0; var qz := -1.0; var qzv := 0.0
	var out := ""; var t0 := -1.0
	var keys := ShiftKeys.new()                     # the shift-up key held from the first tick (0x48714: one press)
	for i in ticks:
		car._tick(thr, 0.0, 0.0, keys.tick(0 if ingear else 2, car))
		var t := (i + 1) / 30.0
		dist += car.v_long / 30.0
		if t0 < 0 and car.v_long >= 0.2: t0 = t - 1.0 / 30.0
		if t0 >= 0: t -= t0
		if t60 < 0 and car.v_long * 2.24 >= 60: t60 = t
		if t100 < 0 and car.v_long * 2.24 >= 100: t100 = t
		if qm < 0 and dist >= 402.336: qm = t; qmv = car.v_long * MPH
		if qz < 0 and car.pos.length() >= 402.336: qz = t; qzv = car.v_long * MPH
		if trace != "": out += "%d %.4f %d %d %d %.4f %.4f\n" % [i + 1, car.v_long, car.rpm, car.rpm_road, car.gear, car.dbg.drive, car.pos.y]
	if trace != "": FileAccess.open(trace, FileAccess.WRITE).store_string(out)
	# times count from the first motion (>= 0.2 m/s); "first motion" = ticks from the first tick to it
	print("%s auto=%s rally=%s: first motion %.2f s  0-60 %.2f  0-100 %.2f  1/4mi(v-dist) %.2f @ %.1f  1/4mi(world) %.2f @ %.1f  vmax %.1f km/h" % [name, auto, rally, t0, t60, t100, qm, qmv, qz, qzv, car.v_long * 3.6])
	if check:
		# reference: Viper, automatic, pedal ramp (Reloaded values of 2026-12-03)
		var ok := absf(t60 - 4.93) < 0.005 and absf(t100 - 10.80) < 0.005 and absf(qm - 13.37) < 0.005 and absf(qmv - 113.8) < 0.05
		print("accel: %s (expect 0-60 4.93, 0-100 10.80, 1/4 mi 13.37 @ 113.8)" % ("PASS" if ok else "FAIL"))
		quit(0 if ok else 1)
		return
	quit()
