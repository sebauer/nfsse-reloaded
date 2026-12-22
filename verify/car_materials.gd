extends SceneTree
# Car material maps (data/materials/<CAR>.json, car_mesh.gd "Car materials"): for every car in gamedata/cars/ with an exported
# model the map must exist and be valid (CarMesh.check_material_map), have an entry with the right size for every
# body texture of the high-poly model (the only one drawn; the key is the PNG's name, see toolkit/nfsse/car_materials.py), and the
# built CarMesh must give every body material a class-id texture of its texture's size with ids 0 ... 5; switching
# "Car materials" off must put the unlit shaders back; set_daylight 0 / 1 must switch the tunnel look fully on / exactly off;
# set_lights must hand the lit shaders the reflected track lights (LIGHT_GLSL) and 0 lights must switch them off again.
# Fine class maps (data/materials/fine/<CAR>.json, CarMesh.FINE_DIR): every texture entry of more than one class has one,
# made from the map as it is (its "src" = the MD5 of the entry's raster; after an edit with tools/material_editor run
# `python toolkit/nfsse/car_materials.py fine --no-low gamedata/cars/model/<CAR> data/materials/<CAR>.json data/materials/fine/<CAR>.json`),
# with ids 0 ... 5, and the built car uses it (its class texture is the fine map's size, a whole multiple of the picture).
# Prints the class shares per car (at the class textures' resolution), the textures with a fine map and the map's source.
#   Godot --headless --path . -s res://verify/car_materials.gd -- --check
func _initialize() -> void:
	var ok := true; var n := 0
	var cars := DirAccess.get_files_at(GamePaths.CARS)
	for f in cars:
		if not f.ends_with(".json"): continue
		var car := f.get_basename()
		var js := CarMesh._load_json(car)
		if js.is_empty(): continue
		n += 1
		var errs := PackedStringArray()
		var path := "%s/%s.json" % [CarMesh.MAT_DIR, car]
		var map := CarMesh.load_material_map(car)
		if not FileAccess.file_exists(path): errs.append("no map")
		elif map.is_empty(): errs.append("map not valid")
		var tx: Dictionary = map.get("textures", {})
		# every body texture of the high-poly model has an entry of its size
		var mdl: Dictionary = js.models.high
		var files: Dictionary = mdl.get("texture_files", {})
		for s: Dictionary in mdl.submeshes:
			var t: Variant = s.texture
			if t == null or str(s.part).begins_with("wheel_") or str(t).begins_with("tyr") or str(t).begins_with("!"): continue
			var key := str(t) if str(t).begins_with("@") else str(files.get(t, {}).get("file", "")).get_basename()
			if key == "" or str(t) in ["@frntires", "@rertires"]: continue
			if not tx.has(key): errs.append("%s: no entry" % key); continue
			var e: Dictionary = tx[key]
			if files.has(t) and e.has("size") and Vector2i(e.size[0], e.size[1]) != Vector2i(files[t].size[0], files[t].size[1]):
				errs.append("%s: size %s, texture %s" % [key, e.size, files[t].size])
		# fine class maps: one per texture of more than one class, made from this map
		var fine: Dictionary = CarMesh.load_fine_map(car).get("textures", {})
		var want_fine := {}             # key -> the fine map's scale
		for s: Dictionary in mdl.submeshes:
			var t: Variant = s.texture
			if t == null or str(t).begins_with("@") or not files.has(t): continue
			var key := str(files[t].get("file", "")).get_basename()
			if not tx.has(key) or want_fine.has(key): continue
			var size := Vector2i(files[t].size[0], files[t].size[1])
			var raster := CarMesh.class_image(tx[key], size).get_data()
			var one := true
			for b in raster:
				if b != raster[0]: one = false; break
			if one: continue
			if not fine.has(key): errs.append("%s: no fine class map" % key); continue
			var fi := CarMesh.fine_image(tx[key], size, fine[key])
			if fi == null: errs.append("%s: fine class map stale or broken (run car_materials.py fine)" % key); continue
			for b in fi.get_data():
				if b >= CarMesh.MAT_CLASSES.size(): errs.append("%s: fine class id %d" % [key, b]); break
			want_fine[key] = fi.get_width() / size.x
		# the built model: class-id textures and the switch
		CarMesh.materials_on = true
		var m := CarMesh.create(car)
		for key in want_fine:
			if int(m.mat_fine.get(key, 1)) != int(want_fine[key]): errs.append("%s: fine class map not used" % key)
		var share := PackedInt32Array(); share.resize(CarMesh.MAT_CLASSES.size())
		var body := 0
		for l: Array in m.look:
			var sm := l[0] as ShaderMaterial
			if sm.shader != l[1]: errs.append("lit shader not set")
			var mt: Variant = sm.get_shader_parameter("mat_tex")
			if mt == null: continue          # a tyre material
			body += 1
			var img := (mt as Texture2D).get_image()
			img.clear_mipmaps()
			var at: Texture2D = sm.get_shader_parameter("albedo_tex")
			var k := img.get_width() / maxi(int(at.get_width()), 1)
			if k < 1 or Vector2(img.get_size()) != at.get_size() * k: errs.append("class texture %s, albedo %s" % [img.get_size(), at.get_size()])
			var d := img.get_data()
			for b in d:
				if b >= CarMesh.MAT_CLASSES.size(): errs.append("class id %d" % b); break
				share[b] += 1
		if body == 0: errs.append("no body materials")
		# tunnel look: deep in a tunnel no sky reflection, the tunnel look on; outside exactly off again
		m.set_daylight(0.0)
		for l: Array in m.look:
			var sm := l[0] as ShaderMaterial
			if sm.get_shader_parameter("tunnel") != 1.0 or sm.get_shader_parameter("refl_k") != 0.0: errs.append("tunnel look not on"); break
		m.set_daylight(0.999); m.set_daylight(1.0)
		for l: Array in m.look:
			var sm := l[0] as ShaderMaterial
			if sm.get_shader_parameter("tunnel") != 0.0 or sm.get_shader_parameter("refl_k") != CarMesh.reflect_strength: errs.append("tunnel look not off outside"); break
		# light reflections: one light on, then none again
		m.set_lights(PackedVector4Array([Vector4(0, 5, 0, 0.6)]), PackedVector4Array([Vector4(8, 8, 8, 0)]), 1)
		for l: Array in m.look:
			var sm := l[0] as ShaderMaterial
			var ps: PackedVector4Array = sm.get_shader_parameter("lr_ps")
			if sm.get_shader_parameter("lr_n") != 1 or ps.size() != CarMesh.LIGHT_MAX or ps[0] != Vector4(0, 5, 0, 0.6):
				errs.append("light reflection not set"); break
		m.set_lights(PackedVector4Array(), PackedVector4Array(), 0)
		for l: Array in m.look:
			if (l[0] as ShaderMaterial).get_shader_parameter("lr_n") != 0: errs.append("light reflection not off"); break
		CarMesh.materials_on = false; m.apply_look()
		for l: Array in m.look:
			if (l[0] as ShaderMaterial).shader != l[2]: errs.append("unlit shader not restored"); break
		CarMesh.materials_on = true
		m.free()
		var tot := 0
		for v in share: tot += v
		var parts := PackedStringArray()
		for i in share.size():
			if share[i] > 0: parts.append("%s %.0f%%" % [CarMesh.MAT_CLASSES[i], 100.0 * share[i] / maxi(tot, 1)])
		print("%-7s %s  %s  fine: %s  [%s]" % [car, "ok" if errs.is_empty() else "FAIL " + "; ".join(errs), ", ".join(parts),
				", ".join(want_fine.keys()) if not want_fine.is_empty() else "none", map.get("source", "no map")])
		ok = ok and errs.is_empty()
	ok = ok and n > 0
	print("car_materials: %s (%d cars)" % ["PASS" if ok else "FAIL", n])
	quit(0 if ok else 1)
