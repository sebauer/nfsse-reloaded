extends SceneTree
## The new day light (scene_light.gd DAY_SCENE, "New day light" / --olddaylight, docs/LIGHTING.md 1.1.3), with the switch:
##   1. on and off give the same light (every value of SceneLight.apply, the haze along the road, glare, grade, lamp
##      gain, cockpit factor and reference) on the test ground, every T variant, TR3, TR7 and CL1 with each Reimagined
##      look variant, "current" included;
##   2. off gives the LIGHT_SCENE entries (day_fields nowhere merged), on changes every track in DAY_SCENE, its R alike;
##   3. on, a level sunlit surface has the luminance "lit", the ambient's stays above 0.15, the sun glare is 0 but on TR5.
## Run: Godot --headless --path . -s res://verify/day_light.gd

const TRACKS := ["", "AL1", "AL2", "AL22", "AL3", "CL1", "CL2", "CL3", "CY1", "CY2", "CY3", "TR1", "TR2", "TR3", "TR4", "TR5", "TR6", "TR7"]
var checks := 0
var failed := 0
var sl: SceneLight
var env: Environment
var post: PostFx
var re: ReimaginedMaterial

func _expect(ok: bool, msg: String) -> void:
	checks += 1
	if not ok: failed += 1; print("FAIL ", msg)

## Everything the scene's light comes to, for a look variant of Reimagined ("-" = off).
func _snap(t: String, v: String, look: String) -> Array:
	re.enabled = look != "-"; re.look_var = look if look != "-" else ""
	re.begin_track(t, v, null)
	sl.start_track(t, v)
	var out := []
	for s: float in [0.0, 300.0, 500.0, 870.0, 1000.0, 1380.0]:
		sl.fog_s = NAN; sl.apply(); sl.set_fog_pos(s, 1840, t.begins_with("TR")); post.apply()
		out.append([env.ambient_light_color, env.ambient_light_energy, sl.sun.light_color, sl.sun.light_energy, sl.sun.rotation_degrees,
			env.fog_enabled, env.fog_density, env.fog_light_color, sl.dark, sl.tunnel_amb_min, post.gl_scene, sl.sun.shadow_normal_bias,
			env.adjustment_contrast, env.adjustment_saturation, TrackLights.scene_gain, TrackLights.scene_reach])
	out.append([SceneLight.light_scene(t, v), Cockpit.scene_factor(t, v), Cockpit.probe_ref(t, Vector3(0.2, 0.9, 0.35).normalized(), v)])
	return out

func _process(_dt: float) -> bool:             # not _initialize: the sun's global transform needs the tree
	_run()
	return true

func _run() -> void:
	sl = SceneLight.new(); root.add_child(sl); env = Environment.new(); sl.build(env)
	post = PostFx.new(); root.add_child(post); post.scene_light = sl; post.build(env)
	re = ReimaginedMaterial.new(); sl.haze_auto_color = Color(0.5, 0.4, 0.3)
	var looks: Dictionary = (ReimaginedMaterial.load_table("CL1").get("look", {}) as Dictionary).get("variants", {})
	_expect(looks.has("current"), "CL1 has no look variant 'current'")
	for t: String in TRACKS:
		for v: String in ["", "T", "R"]:
			for look: String in ["-"] + (looks.keys() if t == "CL1" else []):
				var nm := "%s/%s look %s" % [t, v, look]
				SceneLight.day_light = false; var off := _snap(t, v, look)
				SceneLight.day_light = true; var on := _snap(t, v, look)
				var same: bool = v == "T" or t in ["", "TR3", "TR7"] or look != "-"
				_expect((on == off) == same, "%s: the switch %s the light" % [nm, "changes" if same else "does not change"])
				if look == "-" and v != "T":
					_expect(off[-1][0] == SceneLight.LIGHT_SCENE.get(t, {}), "%s: off is not the LIGHT_SCENE entry" % nm)
				if same or t == "TR4": continue
				var a := (sl.sun.global_transform.basis.z.normalized().y * sl.sun.light_energy * sl.sun.light_color.srgb_to_linear().get_luminance())
				var amb := env.ambient_light_color.srgb_to_linear().get_luminance() * sl.ambient_base
				var lit := float((SceneLight.DAY_SCENE[t] as Dictionary).get("lit", SceneLight.DAY_PRESET.lit))
				_expect(absf(a / sl.light_zone_now + amb - lit) < 1e-3, "%s: level ground %.4f, want %.4f" % [nm, a / sl.light_zone_now + amb, lit])
				_expect(amb > 0.15, "%s: ambient luminance %.3f" % [nm, amb])
				_expect((post.gl_scene > 0.0) == (t == "TR5"), "%s: sun glare %.2f" % [nm, post.gl_scene])
				if v == "": print("%-4s sun %.3f at %s, ambient %.3f (luminance %.3f), level ground %.3f, haze %.4f" % [
					t, sl.sun_base, SceneLight.sun_elev_heading(sl.sun.rotation_degrees), sl.ambient_base, amb, lit, float(SceneLight.light_scene(t).get("haze", SceneLight.HAZE_DEFAULT))])
	print("day_light: %d checks, %d failed -> %s" % [checks, failed, "PASS" if failed == 0 else "FAIL"])
	quit(1 if failed > 0 else 0)
