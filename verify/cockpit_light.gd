extends SceneTree
# Cockpit light probe (cockpit.gd, docs/LIGHTING.md 1.9). Needs a renderer for the measurement: run it windowed through
# the workspace's bg_godot.sh (no focus steal); --headless shows the fallback only (probe "-", no crash expected).
#   Godot --path <abs> -s res://verify/cockpit_light.gd -- --track=AL1 --cam=0 [--seg=<n>] [--v=<m/s>] [--time=<s>]
#         [--png=<file>] [--perf] [--check-sun] [--quiet]
# Per frame: time, segment, whether the probe measured ("M") or the fallback ran ("-"), the probe's sun / ambient part
# and lamp part (both / the daylight reference), the full light (luminance, before "Cockpit light range" and "Cockpit
# light"), "dash": the luminance of dash_mod (what the dashboard art is multiplied with) and "open": the
# luminance the unshadowed probe would get in the current scene light (probe_light / ref; = sun in open sun).
# --seg puts the car on segment n (default: the start) at v m/s (default 0: standing), --time (default 1 s) then quits;
# --stop-below=<f>: the car stops where the sun part first drops below f (a shadow) and the run ends 1 s later.
# --check-sun: the last frame must have measured and sun within 0.03 of open (the probe's calibration: Godot's
# Lambert gives exactly what probe_light assumes; run it on a sunlit spot). --perf: mean GPU / CPU render time of the
# probe viewport and of the main viewport (Metal reports no GPU time: 0), the mean frame time with vsync off, the mean
# get_image time (Compatibility renderer only) and the async read lag; compare with --cockpitprobe=0 (probe off). --png: screenshot of the window at the end.
var main: Node
var f := 0
var seg := -1
var v := 0.0
var t := 0.0
var dur := 1.0
var png := ""
var perf := false
var check_sun := false
var quiet := false
var acc := {}
var stop_below := -1.0
var stopped := -1.0

func _initialize() -> void:
	for x in OS.get_cmdline_user_args():
		if x.begins_with("--seg="): seg = int(x.substr(6))
		if x.begins_with("--v="): v = float(x.substr(4))
		if x.begins_with("--time="): dur = float(x.substr(7))
		if x.begins_with("--png="): png = x.substr(6)
		if x == "--perf": perf = true
		if x == "--check-sun": check_sun = true
		if x == "--quiet": quiet = true
		if x.begins_with("--stop-below="): stop_below = float(x.substr(13))
	var sc: PackedScene = load(ProjectSettings.get_setting("application/run/main_scene"))
	main = sc.instantiate()
	root.add_child(main)

func _add(k: String, x: float) -> void:
	acc[k] = (acc.get(k, 0.0) as float) + x

func _process(dt: float) -> bool:
	f += 1
	if f < 5: return false
	var car: CarModel = main.get("car")
	if f == 5:
		if seg >= 0: main.call("_start_at", seg)
		car.set_speed(v)
		if perf: DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)   # frame times not capped
		if perf and (main.get("cockpit") as Cockpit).probe_vp != null:
			var ck0: Cockpit = main.get("cockpit")
			RenderingServer.viewport_set_measure_render_time(ck0.probe_vp.get_viewport_rid(), true)
			RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
		return false
	var ck: Cockpit = main.get("cockpit")
	if ck == null or not ck.loaded(): print("no cockpit (give --cam=0)"); quit(1); return true
	t += dt
	# --stop-below=<f>: once the measured sun part drops below f (a shadow), stop there, quit 1 s later
	if stop_below > 0.0 and stopped < 0.0 and ck.probe_ok and Cockpit._lum(ck.probe_sun) < stop_below:
		stopped = t; v = 0.0; dur = t + 1.0
		print("stopped in shadow at t %.3f seg %d" % [t, car.segment])
	car.set_speed(v)
	var sl: SceneLight = main.get("scene_light")
	var n := ck.probe_root.global_transform.basis.z.normalized() if ck.probe_root != null else Cockpit.probe_normal(main.get("cam"))
	var ref := Cockpit.probe_ref(sl.track_name, n, sl.variant)
	# the reference counts sRGB colours, on a scene with SceneLight.DAY_SCENE linear ones (as Cockpit.probe_ref)
	var ac := sl.env.ambient_light_color; var sc := sl.sun.light_color
	if SceneLight.day_on(sl.track_name, sl.variant): ac = ac.srgb_to_linear(); sc = sc.srgb_to_linear()
	var open := Cockpit._lum(Cockpit.probe_light(n, ac * sl.env.ambient_light_energy,
			sc * sl.sun.light_energy, sl.sun.global_transform.basis.z.normalized())) / ref
	# "pool": the pool lights' light at the probe as Godot's omni formula gives it (energy × falloff × N·L, white),
	# / ref: what the "lamps" column should show (2 frames later: probe_lag) if the probe sees the lamps right
	var pool := 0.0
	var tl: TrackLights = main.get("track_lights")
	if ck.probe_root != null and tl != null:
		var pp := ck.probe_root.global_position
		for i in TrackLights.POOL_SIZE:
			var l := tl.pool[i]
			if tl.pool_lamp[i] < 0 or not l.visible or l.light_energy <= 0.0: continue
			var to := l.global_position - pp
			pool += l.light_energy * TrackLights.omni_falloff(to.length(), l.omni_range, l.omni_attenuation) \
					* maxf(n.dot(to.normalized()), 0.0) * Cockpit._lum(l.light_color.srgb_to_linear())
		pool /= ref
	if not quiet:
		print("t %.3f seg %d %s sun %.3f lamps %.3f light %.3f dash %.3f open %.3f pool %.3f" % [t, car.segment, "M" if ck.probe_ok else "-",
			Cockpit._lum(ck.probe_sun), Cockpit._lum(ck.probe_lamps), Cockpit._lum(ck.light_now), Cockpit._lum(ck.dash_mod), open, pool])
	if perf and t > 0.5 and ck.probe_vp != null:
		_add("n", 1.0); _add("dt", dt); _add("read", ck.probe_read_us)
		_add("pg", RenderingServer.viewport_get_measured_render_time_gpu(ck.probe_vp.get_viewport_rid()))
		_add("pc", RenderingServer.viewport_get_measured_render_time_cpu(ck.probe_vp.get_viewport_rid()))
		_add("mg", RenderingServer.viewport_get_measured_render_time_gpu(root.get_viewport_rid()))
		_add("mc", RenderingServer.viewport_get_measured_render_time_cpu(root.get_viewport_rid()))
	if t <= dur: return false
	if perf and acc.get("n", 0.0) > 0.0:
		var k: float = acc["n"]
		print("perf frames %d  frame %.2f ms  probe gpu %.3f cpu %.3f ms  main gpu %.3f cpu %.3f ms  get_image %.0f µs  lag %d frames" % [
			int(k), 1000.0 * acc["dt"] / k, acc["pg"] / k, acc["pc"] / k, acc["mg"] / k, acc["mc"] / k, acc["read"] / k, ck.probe_lag])
	var fails := 0
	if check_sun:
		if not ck.probe_ok: fails += 1; print("FAIL no measurement")
		elif absf(Cockpit._lum(ck.probe_sun) - open) > 0.03:
			fails += 1; print("FAIL sun %.3f vs open %.3f" % [Cockpit._lum(ck.probe_sun), open])
		print("cockpit_light: " + ("PASS" if fails == 0 else "FAIL"))
	if png != "": root.get_texture().get_image().save_png(png)
	quit(1 if fails > 0 else 0)
	return true
