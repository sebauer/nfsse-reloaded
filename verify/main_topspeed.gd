extends SceneTree
# main.gd (main.tscn) as the player drives it: full throttle by the throttle action (keyboard path), steering by
# the left / right actions from a simple lane controller, manual shifting by the shift_up action at shift_rpm
# (or --auto). Prints speed / gear / rpm every second and the top speed per segment range. Run:
#   Godot --headless --fixed-fps 60 --path . -s res://verify/main_topspeed.gd -- --track=CY1 --car=F512TR [--auto] [--secs=60]
# A test drive log against the AI (docs/AI_DRIVER.md "Drive log"): add --opponent=<CAR> --race --drivelog=<csv>
# --markat=<s> (a marker, main.gd drivelog_mark, at that second); with the race simulation A is pressed afresh until D.
# --armat=<s> presses W (the drive log armed on / off) at that second (instead of --drivelog, which arms at the start;
# --logpath=<csv>: its file, main.gd drivelog_target), --resetat=<s> presses R at that second.
var main: Node
var f := 0
var secs := 60
var vmax := 0.0
var shift_hold := 0
var mark_at := -1
var arm_at := -1
var reset_at := -1
func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--secs="): secs = int(a.substr(7))
		if a.begins_with("--markat="): mark_at = roundi(float(a.substr(9)) * 60.0)
		if a.begins_with("--armat="): arm_at = roundi(float(a.substr(8)) * 60.0)
		if a.begins_with("--resetat="): reset_at = roundi(float(a.substr(10)) * 60.0)
	var sc: PackedScene = load(ProjectSettings.get_setting("application/run/main_scene"))
	main = sc.instantiate()
	root.add_child(main)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--logpath="): main.set("drivelog_target", a.substr(10))
func _process(_d: float) -> bool:
	f += 1
	var car: CarModel = main.get("car")
	var road: TrackRoad = main.get("road")
	Input.action_press("throttle")
	# W / R as keys: an action event pressed on that frame, released on the next (main.gd takes one-off presses in
	# _unhandled_input; the event reaches it on the next frame)
	for k in [["drivelog", arm_at], ["reset", reset_at]]:
		if f == k[1] or f == k[1] + 1:
			var e := InputEventAction.new(); e.action = k[0]; e.pressed = f == k[1]
			Input.parse_input_event(e)
	# lane controller on the keys: aim 2 m right of the centre line
	Input.action_release("left"); Input.action_release("right")
	if road != null:
		var look := 3 + int(car.v_long / 4.0)
		var ori := -road.heading[road.node(mini(car.segment + look, road.count - 1))]
		var he := wrapf((ori + car.heading) * 256.0 / TAU, -128.0, 128.0)
		var lat := road.lateral(car.segment, car.pos) - 2.0
		var want := -clampf(he - lat * 1.5, -27.0, 27.0)       # positive = left (car.steer's sign)
		if want > car.steer + 1.0: Input.action_press("left")
		elif want < car.steer - 1.0: Input.action_press("right")
	# automatic: A once to select D (the car starts in N); manual gearbox: tap A at the shift rpm
	if car.auto_shift:
		if f == 2: Input.action_press("shift_up")
		if f == 6: Input.action_release("shift_up")
		# race simulation: the shift keys count from the green light on; a fresh press every 8 frames until D
		var rs: RaceStart = main.get("race_start")
		if rs.enabled and f > 6 and car.selector != 3:
			if f % 8 == 0: Input.action_press("shift_up")
			elif f % 8 == 4: Input.action_release("shift_up")
		elif f > 6: Input.action_release("shift_up")
	if f == mark_at: main.call("drivelog_mark")
	else:
		if shift_hold > 0: shift_hold -= 1
		if shift_hold == 0: Input.action_release("shift_up")
		if car.gear < 5 and car.rpm >= int(car.pbs.shift_rpm[0]) and shift_hold == 0 and car.clutch_ticks < 0:
			Input.action_press("shift_up"); shift_hold = 4
	vmax = maxf(vmax, car.v_long)
	if f % 60 == 0:
		print("t %3d s  seg %4d  lat %6.2f  %6.1f mph  gear %s  rpm %5d  pedal %3d  steer %6.2f  vmax %.1f mph" % [
			f / 60, car.segment, road.lateral(car.segment, car.pos) if road != null else 0.0, car.v_long * 2.23694,
			car.gear_name(), car.rpm, car.pedal_pos, car.steer, vmax * 2.23694])
	return f >= secs * 60
