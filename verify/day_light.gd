extends SceneTree
## The day light (scene_light.gd DAY_SCENE, docs/LIGHTING.md 1.1.3):
##   1. it reaches no T variant, TR3, TR7, the test ground nor CL1 with a Remastered look variant ("current" included):
##      their scene is LIGHT_SCENE, the look and the variant's preset and entry alone, TrackLights' scene gain 1;
##   2. every other standard scene is LIGHT_SCENE with day_fields over it, R the same;
##   3. there a level sunlit surface has the luminance "lit", the ambient's stays above 0.15, the sun glare is 0 but on
##      TR5 (all three not on TR4, the night track).
## Run: Godot --headless --path . -s res://verify/day_light.gd

const TRACKS := ["", "AL1", "AL2", "AL22", "AL3", "CL1", "CL2", "CL3", "CY1", "CY2", "CY3", "TR1", "TR2", "TR3", "TR4", "TR5", "TR6", "TR7"]
var checks := 0
var failed := 0
var sl: SceneLight
var env: Environment
var post: PostFx
var re: RemasteredMaterial

func _expect(ok: bool, msg: String) -> void:
	checks += 1
	if not ok: failed += 1; print("FAIL ", msg)

## The scene without DAY_SCENE, put together here from the tables (look_scene: Remastered's look, standard textures only).
func _plain(t: String, v: String) -> Dictionary:
	var out: Dictionary = (SceneLight.LIGHT_SCENE.get(t, {}) as Dictionary).duplicate()
	if v == "": out.merge(SceneLight.look_scene.get(t, {}), true)
	var ve: Dictionary = SceneLight.LIGHT_SCENE.get(t + "/" + v, {}) if v != "" else {}
	if ve.has("preset"): out.merge(SceneLight.LIGHT_PRESETS[ve.preset], true)
	out.merge(ve, true)
	return out

func _process(_dt: float) -> bool:             # not _initialize: the sun's global transform needs the tree
	_run()
	return true

func _run() -> void:
	sl = SceneLight.new(); root.add_child(sl); env = Environment.new(); sl.build(env)
	post = PostFx.new(); root.add_child(post); post.scene_light = sl; post.build(env)
	re = RemasteredMaterial.new(); sl.haze_auto_color = Color(0.5, 0.4, 0.3)
	var looks: Dictionary = (RemasteredMaterial.load_table("CL1").get("look", {}) as Dictionary).get("variants", {})
	_expect(looks.has("current"), "CL1 has no look variant 'current'")
	for t: String in TRACKS:
		for v: String in ["", "T", "R"]:
			for look: String in ["-"] + (looks.keys() if t == "CL1" else []):
				var nm := "%s/%s look %s" % [t, v, look]
				re.enabled = look != "-"; re.look_var = look if look != "-" else ""
				re.begin_track(t, v, null); sl.start_track(t, v); sl.apply(); post.apply()
				var ls := SceneLight.light_scene(t, v)
				if v == "T" or t in ["", "TR3", "TR7"] or look != "-":
					_expect(ls == _plain(t, v), "%s: the day light reaches it" % nm)
					_expect(TrackLights.scene_gain == 1.0 and TrackLights.scene_reach == 1.0, "%s: scene lamp gain" % nm)
					continue
				_expect(SceneLight.DAY_SCENE.has(t), "%s: not in DAY_SCENE" % nm)
				var want := _plain(t, ""); want.merge(SceneLight.day_fields(t), true)
				_expect(ls == want and ls != _plain(t, ""), "%s: not LIGHT_SCENE with day_fields over it" % nm)
				if t == "TR4": continue
				var a := (sl.sun.global_transform.basis.z.normalized().y * sl.sun.light_energy * sl.sun.light_color.srgb_to_linear().get_luminance())
				var amb := env.ambient_light_color.srgb_to_linear().get_luminance() * sl.ambient_base
				var lit := float((SceneLight.DAY_SCENE[t] as Dictionary).get("lit", SceneLight.DAY_PRESET.lit))
				_expect(absf(a / sl.light_zone_now + amb - lit) < 1e-3, "%s: level ground %.4f, want %.4f" % [nm, a / sl.light_zone_now + amb, lit])
				_expect(amb > 0.15, "%s: ambient luminance %.3f" % [nm, amb])
				_expect((post.gl_scene > 0.0) == (t == "TR5"), "%s: sun glare %.2f" % [nm, post.gl_scene])
				if v == "": print("%-4s sun %.3f at %s, ambient %.3f (luminance %.3f), level ground %.3f, haze %.4f" % [
					t, sl.sun_base, SceneLight.sun_elev_heading(sl.sun.rotation_degrees), sl.ambient_base, amb, lit, float(ls.get("haze", SceneLight.HAZE_DEFAULT))])
	print("day_light: %d checks, %d failed -> %s" % [checks, failed, "PASS" if failed == 0 else "FAIL"])
	quit(1 if failed > 0 else 0)
