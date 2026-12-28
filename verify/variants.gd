extends SceneTree
# Texture variants (main.gd _apply_variant, Variant selector; gamedata/tracks/<T>/var/<V>/ from build_assets.py, step variants).
# Loads the track standard, then each variant it has, then standard again (and once more after the last variant),
# and checks per glb material name on the loaded model (track surfaces: the ShaderMaterial's albedo_tex; roadside
# props: the material's albedo texture):
#   - in a variant every material listed in var/<V>/map.json shows exactly that variant texture (the ImageTexture
#     main.gd loaded from the PNG, same size as the PNG), every other one its standard (001) texture;
#   - back on standard every material shows the same picture as on the first standard load (image data hash), the
#     same number of materials with alpha scissor and of emissive materials;
#   - the horizon picture is the variant's (its width / height), the sun direction is the SceneLight.LIGHT_SCENE value of
#     "<T>/<V>" (else the default), and standard restores SUN_ROTATION_DEG;
#   - TR6 T: the tunnel lamps take the group's variant_rgb.
#   Godot --headless --path . -s res://verify/variants.gd -- --track=TR6
var main: Node
var f := 0
var plan: Array[String] = []      # variant codes in order
var step := -1
var first := {}                   # material name -> image hash on the first standard load
var first_cut := 0
var first_emit := 0
var fails := 0
var checks := 0

func _initialize() -> void:
	var sc: PackedScene = load(ProjectSettings.get_setting("application/run/main_scene"))
	main = sc.instantiate()
	root.add_child(main)

func _expect(ok: bool, msg: String) -> void:
	checks += 1
	if not ok:
		fails += 1; print("FAIL ", msg)

## glb material name -> [texture, material] on the loaded model (first surface using the name)
func _mats() -> Dictionary:
	var out := {}
	var tr: Node = main.get("track_root")
	if tr == null: return out
	for n in tr.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.mesh == null or mi.name == "sun_shadow": continue
		for s in mi.mesh.get_surface_count():
			var m := mi.mesh.surface_get_material(s)
			if m == null or out.has(m.resource_name): continue
			var t: Texture2D = null
			if m is ShaderMaterial: t = (m as ShaderMaterial).get_shader_parameter("albedo_tex")
			elif m is BaseMaterial3D: t = (m as BaseMaterial3D).albedo_texture
			if t != null: out[m.resource_name] = [t, m]
	return out

static func _hash(t: Texture2D) -> int:
	var img := t.get_image()
	if img.is_compressed(): img = img.duplicate(); img.decompress()
	return hash(img.get_data())

func _counts(ms: Dictionary) -> Vector2i:
	var cut := 0
	for k in ms:
		var m: Material = ms[k][1]
		if m is BaseMaterial3D and (m as BaseMaterial3D).transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR: cut += 1
		if m is ShaderMaterial and "ALPHA_SCISSOR" in (m as ShaderMaterial).shader.code: cut += 1
	return Vector2i(cut, (main.get("track_mat").emissive_mats as Array).size())

func _select(v: String) -> void:
	var codes: Array = main.get("variant_codes")
	main.call("_on_variant_selected", codes.find(v))

func _check(v: String) -> void:
	var road: TrackRoad = main.get("road")
	var t := road.track_name
	var ms := _mats()
	var c := _counts(ms)
	_expect(main.get("variant") == v, "%s: variant %s, wanted %s" % [t, main.get("variant"), v])
	_expect(not ms.is_empty(), "%s %s: no textured materials" % [t, v])
	var sunrot: Vector3 = (main.get("sun") as DirectionalLight3D).rotation_degrees
	var want_rot: Vector3 = SceneLight.light_scene(t, v).get("sun_rot", SceneLight.SUN_ROTATION_DEG)
	_expect(sunrot.is_equal_approx(want_rot), "%s %s: sun %s, wanted %s" % [t, v, sunrot, want_rot])
	var sky: Sky = main.get("sky_horizon")
	var hz: Texture2D = (sky.sky_material as ShaderMaterial).get_shader_parameter("horizon")
	var hbase := "%s/%s/%s%s_horizon.png" % [GamePaths.TRACKS, t, "var/%s/" % v if v != "" else "", t]
	var himg := Image.load_from_file(ProjectSettings.globalize_path(hbase))
	_expect(hz != null and himg != null and hz.get_size() == Vector2(himg.get_size()), "%s %s: horizon %s, wanted %s"
		% [t, v, hz.get_size() if hz else null, himg.get_size() if himg else null])
	if v == "":
		if first.is_empty():
			for k in ms: first[k] = _hash(ms[k][0])
			first_cut = c.x; first_emit = c.y
			print("%s standard: %d materials, %d alpha scissor, %d emissive" % [t, ms.size(), c.x, c.y])
			return
		var diff := 0
		for k in first:
			if not ms.has(k) or _hash(ms[k][0]) != first[k]: diff += 1; if diff <= 3: print("  not restored: ", k)
		_expect(diff == 0 and ms.size() == first.size(), "%s standard again: %d of %d materials differ" % [t, diff, first.size()])
		_expect(c == Vector2i(first_cut, first_emit), "%s standard again: scissor / emissive %s, first %s" % [t, c, Vector2i(first_cut, first_emit)])
		print("%s standard again: %d materials restored, scissor %d, emissive %d" % [t, ms.size() - diff, c.x, c.y])
		return
	var vt: Dictionary = (main.get("variant_tex") as Dictionary).get(t + "/" + v, {})
	var js: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(GamePaths.variant_dir(t, v) + "/map.json"))
	var listed := 0; var kept := 0; var wrong := 0
	for k in ms:
		var tex: Texture2D = ms[k][0]
		if js.textures.has(k):
			listed += 1
			var ok: bool = vt.has(k) and tex == vt[k] and Vector2i(tex.get_size()) == Vector2i(js.textures[k].size[0], js.textures[k].size[1])
			if not ok: wrong += 1; if wrong <= 3: print("  wrong variant texture: ", k)
		else:
			kept += 1
			if first.has(k) and _hash(tex) != first[k]: wrong += 1; print("  not the standard texture: ", k)
	_expect(wrong == 0 and listed > 0, "%s %s: %d wrong of %d (%d variant textures)" % [t, v, wrong, ms.size(), listed])
	print("%s %s: %d materials with the variant texture, %d standard (not in the variant), scissor %d, emissive %d, sun %s"
		% [t, v, listed, kept, c.x, c.y, sunrot])
	if t == "TR6" and v == "T":
		var tl: Node = main.get("track_lights")
		var col: Color = (tl.get("lamp_color") as PackedColorArray)[0]
		_expect(col == Color8(200, 245, 255), "TR6 T: lamp colour %s" % col)

func _process(_d: float) -> bool:
	f += 1
	if f == 3:
		if main.get("road") == null:
			print("no track loaded: run with -- --track=<T>"); return true
		var codes: Array = main.get("variant_codes")
		if codes.size() < 2:
			print("%s has no variants in gamedata/tracks/<T>/var/ (build_assets.py --only variants)" % (main.get("road") as TrackRoad).track_name)
			return true
		_select("")
		for v: String in codes:
			if v != "": plan.append(v); plan.append("")
		step = 0
		return false
	if f > 3 and (f - 3) % 3 == 0:
		_check("" if step == 0 else plan[step - 1])
		if step >= plan.size():
			print("variants: %s (%d checks)" % ["PASS" if fails == 0 else "FAIL", checks])
			return true
		_select(plan[step]); step += 1
	return false
