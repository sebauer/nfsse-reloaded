extends SceneTree
# Shadow contrast and brightness (main.gd SHADOW_CONTRAST_MAX_REDUCTION, SHADOW_FLATTEN_MAX, scene_light,
# scene_brightness, scene_contrast, contrast_light, _apply_light_scene): a level, sunlit surface keeps its brightness
# L = sun × sin(elevation) + ambient for every contrast c in -1 ... 1, and the brightness k scales L by k.
#   Godot --headless --path . -s res://verify/shadow_contrast.gd [-- --track=TR4]
#     1. the formulas for the test ground and every LIGHT_SCENE track (TR1, TR3, TR4), "Ambient" 0.5 / 1 / 1.5,
#        brightness 0.3 ... 1.5, c -1 ... 1, sun elevation 15 ... 85°: L within 0.5 % of k × (L at k = 1, c = 0);
#        c > 0: ambient' = ambient × (1 - MAX × c); c < 0: ambient' = ambient + FLATTEN × |c| × (L - ambient),
#        sun' >= 0, ambient' <= L; c = 0 and k = 1 unchanged exactly.
#     2. main.gd live on the loaded track (test ground or --track=): slider values + _apply_light_scene at several
#        sun elevations, brightness and contrast (both signs): environment, sun, mirror environment and the coat's
#        sun glint (CarMesh.sky) take the final values, L = k × L0; the default elevation, k = 1 and c = 0 restore
#        the start values exactly.
#     3. the "Sun elevation" / "Sun heading" sliders (main.gd _add_sun_controls, sun_rot_with, _reset_sun): untouched
#        they show the scene's sun_rot and the sun has it; set to (elevation, heading) the sun, the
#        environment, the mirror environment and the coat's glint equal the formulas with that sun_rot (as if it were
#        in LIGHT_SCENE), the props' sun-facing shadow copies are turned to it (on a track with props); _reset_sun
#        (track / variant change) restores the start values bit-exactly.
#     4. low sun (shadow_floor, sun_bias_for): the floor keeps L, gives the sun at least d of L, leaves every
#        non-variant track's own light bit-exact; the depth bias is the old one from SUN_BIAS_REF_ELEV up and grows with
#        cot(elevation) below; the live sun bias follows the "Sun elevation" slider (section 3).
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
	for key: String in tracks:
		var t := key.get_slice("/", 0); var v := key.get_slice("/", 1) if "/" in key else ""   # "<T>/<V>": a variant
		var ls: Dictionary = MainScript.light_scene(t, v)
		_expect(MainScript.scene_brightness(t, 1.0, v) == 1.0 or ls.has("brightness"),
			"%s brightness at k = 1 not 1" % key)
		_expect(MainScript.scene_contrast(t, 0.0, v) == 0.0 or ls.has("contrast"),
			"%s contrast at c = 0 not 0" % key)
		for ak: float in [0.5, 1.0, 1.5]:
			var base0: Vector2 = MainScript.scene_light(t, ak, v)
			_expect(base0 * 1.0 == base0, "%s k = 1 not bit-exact" % t)
			for k: float in [0.3, 0.6, 1.0, 1.5]:
				var base: Vector2 = base0 * k
				for el: float in [15.0, 30.0, 50.0, 70.0, 85.0]:
					var s := sin(deg_to_rad(el))
					var lu := base0.y * s + base0.x          # unscaled L (k = 1, c = 0)
					var l0 := base.y * s + base.x
					_expect(absf(l0 - k * lu) <= 0.005 * k * lu, "%s ak %.2f k %.2f el %.0f: L %.4f vs k × %.4f" % [t, ak, k, el, l0, lu])
					_expect(MainScript.contrast_light(base, s, 0.0) == base, "%s c=0 not unchanged" % t)
					for c: float in [-1.0, -0.75, -0.5, -0.25, 0.25, 0.5, 0.75, 1.0]:
						var r: Vector2 = MainScript.contrast_light(base, s, c)
						var l1 := r.y * s + r.x
						_expect(absf(l1 - k * lu) <= 0.005 * k * lu, "%s ak %.2f k %.2f el %.0f c %.2f: L %.4f vs %.4f" % [t, ak, k, el, c, l1, k * lu])
						if c > 0.0:
							_expect(is_equal_approx(r.x, base.x * (1.0 - MainScript.SHADOW_CONTRAST_MAX_REDUCTION * c)),
								"%s c %.2f: ambient %.4f" % [t, c, r.x])
							_expect(r.y >= base.y, "%s c %.2f: sun %.4f below %.4f" % [t, c, r.y, base.y])
						else:
							_expect(is_equal_approx(r.x, base.x + MainScript.SHADOW_FLATTEN_MAX * -c * (l0 - base.x)),
								"%s c %.2f: ambient %.4f" % [t, c, r.x])
							_expect(r.y >= 0.0 and r.y <= base.y, "%s c %.2f: sun %.4f (base %.4f)" % [t, c, r.y, base.y])
							_expect(r.x <= l0 * (1.0 + 1e-6) and r.x >= base.x, "%s c %.2f: ambient %.4f outside %.4f ... L %.4f" % [t, c, r.x, base.x, l0])
	_check_low_sun()
	var d: Vector2 = MainScript.contrast_light(MainScript.scene_light("", 1.0), sin(deg_to_rad(50.0)), 1.0)
	print("default scene, 50°, c = 1: ambient %.3f sun %.3f" % [d.x, d.y])
	var t4: Vector2 = MainScript.contrast_light(MainScript.scene_light("TR4", 1.0), sin(deg_to_rad(50.0)), 1.0)
	print("TR4, 50°, c = 1: ambient %.3f sun %.3f" % [t4.x, t4.y])
	var m3: Vector2 = MainScript.contrast_light(MainScript.scene_light("TR3", 1.0) * 0.6, sin(deg_to_rad(50.0)), -0.5)
	print("TR3, 50°, brightness 0.6, c = -0.5: ambient %.3f sun %.3f" % [m3.x, m3.y])
	var dm: Vector2 = MainScript.contrast_light(MainScript.scene_light("", 1.0), sin(deg_to_rad(50.0)), -1.0)
	print("default scene, 50°, c = -1: ambient %.3f sun %.3f" % [dm.x, dm.y])

## Low sun (main.gd shadow_floor, SHADOW_MIN_DEFAULT; sun_bias_for, SUN_BIAS_REF_ELEV): the floor keeps L, gives the sun
## at least d of L on level ground and leaves a light that already has it bit-exact (all scenes at 50°); the depth
## bias is the old one from SUN_BIAS_REF_ELEV up and × cot(el) / cot(ref) below.
func _check_low_sun() -> void:
	var dm: float = MainScript.SHADOW_MIN_DEFAULT
	for key: String in [""] + MainScript.LIGHT_SCENE.keys():
		var t := key.get_slice("/", 0); var v := key.get_slice("/", 1) if "/" in key else ""
		var base: Vector2 = MainScript.scene_light(t, 1.0, v) * MainScript.scene_brightness(t, 1.0, v)
		if not "/" in key:   # every track's own light (not the variants: overcast has a weak sun at any elevation)
			_expect(MainScript.shadow_floor(base, sin(deg_to_rad(50.0)), dm) == base, "%s floor changes the 50° light" % key)
			var sr: Vector3 = MainScript.light_scene(t, v).get("sun_rot", MainScript.SUN_ROTATION_DEG)
			_expect(MainScript.shadow_floor(base, sin(deg_to_rad(-sr.x)), dm) == base, "%s floor changes the scene's light" % key)
		for el: float in [2.0, 6.0, 12.0, 20.0, 35.0, 50.0, 85.0]:
			var s := sin(deg_to_rad(el))
			for d: float in [0.0, 0.25, dm, 0.8]:
				var r: Vector2 = MainScript.shadow_floor(base, s, d)
				var l0 := base.y * s + base.x; var l1 := r.y * s + r.x
				_expect(absf(l1 - l0) <= 1e-5 * l0, "%s el %.0f d %.2f: floor L %.5f vs %.5f" % [key, el, d, l1, l0])
				_expect(r.y * s >= d * l0 - 1e-5, "%s el %.0f d %.2f: sun part %.4f below %.4f" % [key, el, d, r.y * s, d * l0])
				_expect(r.x <= base.x and r.x >= 0.0, "%s el %.0f d %.2f: ambient %.4f (base %.4f)" % [key, el, d, r.x, base.x])
				if base.y * s >= d * l0 or d == 0.0: _expect(r == base, "%s el %.0f d %.2f: floor not bit-exact" % [key, el, d])
	for key: String in ["TR1/T", "CL3/T", "TR3/T"]:
		var t := key.get_slice("/", 0); var v := key.get_slice("/", 1)
		var ls: Dictionary = MainScript.light_scene(t, v)
		var s := sin(deg_to_rad(-(ls.sun_rot as Vector3).x))
		var base: Vector2 = MainScript.scene_light(t, 1.0, v) * MainScript.scene_brightness(t, 1.0, v)
		var c: float = MainScript.scene_contrast(t, 0.0, v)
		var old: Vector2 = MainScript.contrast_light(base, s, c)
		var now: Vector2 = MainScript.contrast_light(MainScript.shadow_floor(base, s, dm), s, c)
		print("%s low sun: L %.3f, ambient %.3f -> %.3f, sun %.3f -> %.3f, level shadow %.0f %% -> %.0f %% darker" % [key,
			old.y * s + old.x, old.x, now.x, old.y, now.y, 100.0 * (1.0 - old.x / (old.y * s + old.x)),
			100.0 * (1.0 - now.x / (now.y * s + now.x))])
	var b0: float = MainScript.SUN_SHADOW_BIAS
	for blur: float in [0.05, 0.5, 2.25]:
		var hb: float = b0 * maxf(blur, MainScript.SUN_SHADOW_BLUR) / blur
		for el: float in [50.0, 60.0, 85.0]:
			_expect(is_equal_approx(MainScript.sun_bias_for(blur, sin(deg_to_rad(el))), hb), "bias at %.0f° blur %.2f not the old one" % [el, blur])
		for el: float in [2.0, 6.0, 12.0, 30.0]:
			var want := hb * tan(deg_to_rad(MainScript.SUN_BIAS_REF_ELEV)) / tan(deg_to_rad(el))
			_expect(absf(MainScript.sun_bias_for(blur, sin(deg_to_rad(el))) - want) <= 1e-4 * want, "bias at %.0f° blur %.2f" % [el, blur])
	print("sun bias (blur 2.25): 50° %.3f, 12° %.3f, 6° %.3f" % [MainScript.sun_bias_for(2.25, sin(deg_to_rad(50.0))),
		MainScript.sun_bias_for(2.25, sin(deg_to_rad(12.0))), MainScript.sun_bias_for(2.25, sin(deg_to_rad(6.0)))])

func _lit(env: Environment, sun: DirectionalLight3D) -> float:
	return sun.light_energy * sun.global_transform.basis.z.normalized().y + env.ambient_light_energy

func _process(_dt: float) -> bool:
	f += 1
	if f < 5: return false
	var env: Environment = main.get("env"); var sun: DirectionalLight3D = main.get("sun")
	var road: TrackRoad = main.get("road")
	var tname := road.track_name if road != null else "(test ground)"
	var t := road.track_name if road != null else ""; var v: String = main.get("variant")
	var rot0 := sun.rotation_degrees
	var e0 := Vector2(env.ambient_light_energy, sun.light_energy)
	if main.get("mirror_env") == null: main.set("mirror_env", env.duplicate())   # as in a tunnel
	var k0: float = main.get("brightness_k"); var c0: float = main.get("shadow_contrast")
	print("%s start: brightness %.2f contrast %+.2f -> ambient %.3f sun %.3f" % [tname, k0, c0, e0.x, e0.y])
	for el: float in [20.0, 50.0, 80.0]:
		main.set("sun_elev_set", el)    # the "Sun elevation" slider (_apply_light_scene sets the sun's direction itself)
		main.set("brightness_k", 1.0); main.set("shadow_contrast", 0.0); main.call("_apply_light_scene")
		var lu := _lit(env, sun)
		for k: float in [0.3, 0.6, 1.0, 1.5]:
			main.set("brightness_k", k); main.set("shadow_contrast", 0.0); main.call("_apply_light_scene")
			var l0 := _lit(env, sun); var amb0 := env.ambient_light_energy
			_expect(absf(l0 - k * lu) <= 0.005 * k * lu, "%s live el %.0f k %.2f: L %.4f vs k × %.4f" % [tname, el, k, l0, lu])
			for c: float in [-1.0, -0.5, 0.3, 0.6, 1.0]:
				main.set("shadow_contrast", c); main.call("_apply_light_scene")
				var l1 := _lit(env, sun)
				_expect(absf(l1 - l0) <= 0.005 * l0, "%s live el %.0f k %.2f c %.2f: L %.4f vs %.4f" % [tname, el, k, c, l1, l0])
				var ce: float = MainScript.scene_contrast(t, c, v)   # + the track's own contrast (overcast: -0.3)
				var ab: float = MainScript.shadow_floor(MainScript.scene_light(t, main.get("ambient_k"), v) * MainScript.scene_brightness(t, k, v),
					sun.global_transform.basis.z.normalized().y, main.get("shadow_min") * float(MainScript.light_scene(t, v).get("shadow_min", 1.0))).x   # the low-sun floor first
				var want: float = ab * (1.0 - main.get("SHADOW_CONTRAST_MAX_REDUCTION") * ce) if ce > 0.0 \
					else ab + main.get("SHADOW_FLATTEN_MAX") * -ce * (l0 - ab)
				_expect(is_equal_approx(env.ambient_light_energy, want),
					"%s live el %.0f k %.2f c %.2f: ambient %.4f vs %.4f" % [tname, el, k, c, env.ambient_light_energy, want])
				_expect(sun.light_energy >= 0.0 and env.ambient_light_energy <= l1 * (1.0 + 1e-6),
					"%s live el %.0f k %.2f c %.2f: sun %.4f ambient %.4f" % [tname, el, k, c, sun.light_energy, env.ambient_light_energy])
				var me: Environment = main.get("mirror_env")
				_expect(me.ambient_light_energy == env.ambient_light_energy, "mirror ambient %.4f" % me.ambient_light_energy)
				var sc: Vector3 = CarMesh.sky.sun_col
				_expect(sc.is_equal_approx(Vector3(sun.light_color.r, sun.light_color.g, sun.light_color.b) * sun.light_energy),
					"coat sun_col %s vs sun %.4f" % [sc, sun.light_energy])
				if k == 1.0 or k == 0.6:
					print("%s el %.0f k %.2f c %+.2f: ambient %.3f sun %.3f L %.4f (c = 0: %.4f)" % [tname, el, k, c, env.ambient_light_energy, sun.light_energy, l1, l0])
	main.call("_reset_sun")
	main.set("brightness_k", k0); main.set("shadow_contrast", c0); main.call("_apply_light_scene")
	_expect(Vector2(env.ambient_light_energy, sun.light_energy) == e0, "start values not restored: %s vs %s" % [
		Vector2(env.ambient_light_energy, sun.light_energy), e0])
	_check_sun_sliders(env, sun, tname, rot0, e0)
	print("%s %d checks, %d failed" % ["PASS" if fails == 0 else "FAIL", checks, fails])
	quit(1 if fails > 0 else 0)
	return true

## Section 3: the sun sliders against the same sun_rot computed from the scene formulas.
func _check_sun_sliders(env: Environment, sun: DirectionalLight3D, tname: String, rot0: Vector3, e0: Vector2) -> void:
	var road: TrackRoad = main.get("road")
	var t := road.track_name if road != null else ""
	var v: String = main.get("variant")
	var es: HSlider = main.get("sun_elev_slider"); var hs: HSlider = main.get("sun_heading_slider")
	var eh0: Vector2 = MainScript.sun_elev_heading(rot0)
	var cli := is_nan(main.get("sun_elev_cli")) and is_nan(main.get("sun_heading_cli"))
	if cli:
		_expect(sun.rotation_degrees.is_equal_approx(MainScript.light_scene(t, v).get("sun_rot", MainScript.SUN_ROTATION_DEG)),
			"%s untouched sun %s not the scene's" % [tname, sun.rotation_degrees])
	_expect(is_equal_approx(es.value, roundf(eh0.x)) and is_equal_approx(hs.value, roundf(eh0.y)),
		"%s sliders %.0f / %.0f vs scene %.1f / %.1f" % [tname, es.value, hs.value, eh0.x, eh0.y])
	var copies: Array[MeshInstance3D] = []
	for arr: Array in (main.get("prop_meshes") as Dictionary).values():
		for nd: Node in arr:
			var c := nd.get_node_or_null("sun_shadow") as MeshInstance3D
			if c != null: copies.append(c)
	var ak: float = main.get("ambient_k"); var bk: float = main.get("brightness_k"); var sc0: float = main.get("shadow_contrast")
	for p: Vector2 in [Vector2(10, 0), Vector2(30, 90), Vector2(60, 200), Vector2(85, 359), Vector2(2, 45)]:
		es.value = p.x; hs.value = p.y                     # as the user drags them (value_changed)
		var want_rot := Vector3(-p.x, -p.y, rot0.z)
		var b := Basis.from_euler(want_rot * PI / 180.0)
		_expect(sun.global_transform.basis.is_equal_approx(b), "%s sun %s vs sun_rot %s" % [tname, sun.rotation_degrees, want_rot])
		var s := sin(deg_to_rad(p.x))
		var want: Vector2 = MainScript.contrast_light(MainScript.shadow_floor(MainScript.scene_light(t, ak, v)
			* MainScript.scene_brightness(t, bk, v), s, main.get("shadow_min") * float(MainScript.light_scene(t, v).get("shadow_min", 1.0))), s, MainScript.scene_contrast(t, sc0, v))
		_expect(is_equal_approx(sun.shadow_bias, MainScript.sun_bias_for(sun.shadow_blur, s)),
			"%s el %.0f: sun bias %.4f vs %.4f" % [tname, p.x, sun.shadow_bias, MainScript.sun_bias_for(sun.shadow_blur, s)])
		_expect(absf(env.ambient_light_energy - want.x) < 1e-5 and absf(sun.light_energy - want.y) < 1e-4,
			"%s el %.0f h %.0f: ambient %.4f sun %.4f vs %.4f %.4f" % [tname, p.x, p.y, env.ambient_light_energy, sun.light_energy, want.x, want.y])
		var me: Environment = main.get("mirror_env")
		_expect(me.ambient_light_energy == env.ambient_light_energy, "%s mirror ambient after sun slider" % tname)
		_expect((CarMesh.sky.sun_dir as Vector3).is_equal_approx(b.z.normalized()), "%s coat sun_dir %s" % [tname, CarMesh.sky.sun_dir])
		var sl: Vector3 = CarMesh.sky.sun_col
		_expect(sl.is_equal_approx(Vector3(sun.light_color.r, sun.light_color.g, sun.light_color.b) * sun.light_energy), "%s coat sun_col" % tname)
		var turned := 0
		for c in copies:
			var nd := c.get_parent() as MeshInstance3D
			var x: Variant = main.call("_sun_shadow_xform", nd, (main.get("prop_rest") as Dictionary)[nd])
			if x != null and c.global_transform.is_equal_approx(x as Transform3D): turned += 1
		_expect(turned == copies.size(), "%s el %.0f h %.0f: %d of %d prop shadow copies turned" % [tname, p.x, p.y, turned, copies.size()])
		print("%s sun slider el %.0f h %.0f: ambient %.3f sun %.3f, %d prop shadows turned" % [tname, p.x, p.y,
			env.ambient_light_energy, sun.light_energy, turned])
	main.call("_reset_sun"); main.call("_apply_light_scene")
	_expect(sun.rotation_degrees == rot0, "%s reset: sun %s vs %s" % [tname, sun.rotation_degrees, rot0])
	_expect(Vector2(env.ambient_light_energy, sun.light_energy) == e0, "%s reset: %s vs %s" % [tname,
		Vector2(env.ambient_light_energy, sun.light_energy), e0])
	_expect(is_equal_approx(es.value, roundf(eh0.x)) and is_equal_approx(hs.value, roundf(eh0.y)), "%s reset: sliders" % tname)
	var back := 0
	for c in copies:
		var nd := c.get_parent() as MeshInstance3D
		var x: Variant = main.call("_sun_shadow_xform", nd, (main.get("prop_rest") as Dictionary)[nd])
		if x != null and c.global_transform.is_equal_approx(x as Transform3D): back += 1
	_expect(back == copies.size(), "%s reset: %d of %d prop shadow copies back" % [tname, back, copies.size()])
