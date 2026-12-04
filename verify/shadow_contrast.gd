extends SceneTree
# Shadow contrast (main.gd SHADOW_CONTRAST_MAX_REDUCTION, scene_light, contrast_light, _apply_light_scene): a level,
# sunlit surface keeps its brightness L = sun × sin(elevation) + ambient for every contrast c.
#   Godot --headless --path . -s res://verify/shadow_contrast.gd [-- --track=TR4]
#     1. the formulas for the test ground and every LIGHT_SCENE track (TR1, TR3, TR4), "Ambient" 0.5 / 1 / 1.5,
#        c 0 ... 1, sun elevation 15 ... 85°: L within 0.5 % of c = 0, ambient' = ambient × (1 - MAX × c),
#        c = 0 unchanged exactly.
#     2. main.gd live on the loaded track (test ground or --track=): slider value + _apply_light_scene at several
#        sun elevations: environment, sun, mirror environment and the coat's sun glint (CarMesh.sky) take the
#        final values, L constant; the default elevation and c = 0 restore the start values exactly.
# Prints PASS / FAIL, exits 1 on a FAIL.
const MainScript := preload("res://main.gd")
var main: Node
var f := 0
var fails := 0
var checks := 0

func _initialize() -> void:
	_check_formulas()
	var sc: PackedScene = load(ProjectSettings.get_setting("application/run/main_scene"))
	main = sc.instantiate()
	root.add_child(main)

func _expect(ok: bool, msg: String) -> void:
	checks += 1
	if not ok:
		fails += 1; print("FAIL ", msg)

func _check_formulas() -> void:
	var tracks := [""]
	for t in MainScript.LIGHT_SCENE: tracks.append(t)
	if not "TR1" in tracks: tracks.append("TR1")
	for t: String in tracks:
		for ak: float in [0.5, 1.0, 1.5]:
			var base: Vector2 = MainScript.scene_light(t, ak)
			for el: float in [15.0, 30.0, 50.0, 70.0, 85.0]:
				var s := sin(deg_to_rad(el))
				var l0 := base.y * s + base.x
				_expect(MainScript.contrast_light(base, s, 0.0) == base, "%s c=0 not unchanged" % t)
				for c: float in [0.25, 0.5, 0.75, 1.0]:
					var r: Vector2 = MainScript.contrast_light(base, s, c)
					var l1 := r.y * s + r.x
					_expect(absf(l1 - l0) <= 0.005 * l0, "%s ak %.2f el %.0f c %.2f: L %.4f vs %.4f" % [t, ak, el, c, l1, l0])
					_expect(is_equal_approx(r.x, base.x * (1.0 - MainScript.SHADOW_CONTRAST_MAX_REDUCTION * c)),
						"%s c %.2f: ambient %.4f" % [t, c, r.x])
					_expect(r.y >= base.y, "%s c %.2f: sun %.4f below %.4f" % [t, c, r.y, base.y])
	var d: Vector2 = MainScript.contrast_light(MainScript.scene_light("", 1.0), sin(deg_to_rad(50.0)), 1.0)
	print("default scene, 50°, c = 1: ambient %.3f sun %.3f" % [d.x, d.y])
	var t4: Vector2 = MainScript.contrast_light(MainScript.scene_light("TR4", 1.0), sin(deg_to_rad(50.0)), 1.0)
	print("TR4, 50°, c = 1: ambient %.3f sun %.3f" % [t4.x, t4.y])

func _lit(env: Environment, sun: DirectionalLight3D) -> float:
	return sun.light_energy * sun.global_transform.basis.z.normalized().y + env.ambient_light_energy

func _process(_dt: float) -> bool:
	f += 1
	if f < 5: return false
	var env: Environment = main.get("env"); var sun: DirectionalLight3D = main.get("sun")
	var road: TrackRoad = main.get("road")
	var tname := road.track_name if road != null else "(test ground)"
	var rot0 := sun.rotation_degrees
	var e0 := Vector2(env.ambient_light_energy, sun.light_energy)
	if main.get("mirror_env") == null: main.set("mirror_env", env.duplicate())   # as in a tunnel
	for el: float in [20.0, 50.0, 80.0]:
		sun.rotation_degrees = Vector3(-el, rot0.y, rot0.z)
		main.set("shadow_contrast", 0.0); main.call("_apply_light_scene")
		var l0 := _lit(env, sun); var amb0 := env.ambient_light_energy
		for c: float in [0.3, 0.6, 1.0]:
			main.set("shadow_contrast", c); main.call("_apply_light_scene")
			var l1 := _lit(env, sun)
			_expect(absf(l1 - l0) <= 0.005 * l0, "%s live el %.0f c %.2f: L %.4f vs %.4f" % [tname, el, c, l1, l0])
			_expect(is_equal_approx(env.ambient_light_energy, amb0 * (1.0 - main.get("SHADOW_CONTRAST_MAX_REDUCTION") * c)),
				"%s live el %.0f c %.2f: ambient %.4f" % [tname, el, c, env.ambient_light_energy])
			var me: Environment = main.get("mirror_env")
			_expect(me.ambient_light_energy == env.ambient_light_energy, "mirror ambient %.4f" % me.ambient_light_energy)
			var sc: Vector3 = CarMesh.sky.sun_col
			_expect(sc.is_equal_approx(Vector3(sun.light_color.r, sun.light_color.g, sun.light_color.b) * sun.light_energy),
				"coat sun_col %s vs sun %.4f" % [sc, sun.light_energy])
			print("%s el %.0f c %.2f: ambient %.3f sun %.3f L %.4f (c = 0: %.4f)" % [tname, el, c, env.ambient_light_energy, sun.light_energy, l1, l0])
	sun.rotation_degrees = rot0
	main.set("shadow_contrast", 0.0); main.call("_apply_light_scene")
	_expect(Vector2(env.ambient_light_energy, sun.light_energy) == e0, "start values not restored: %s vs %s" % [
		Vector2(env.ambient_light_energy, sun.light_energy), e0])
	print("%s %d checks, %d failed" % ["PASS" if fails == 0 else "FAIL", checks, fails])
	quit(1 if fails > 0 else 0)
	return true
