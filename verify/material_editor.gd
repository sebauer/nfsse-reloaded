extends SceneTree
# Material map editor round trip (tools/material_map_edit.gd, the data side of tools/material_editor.gd): for every
# car with a map in data/materials/, load it into the editor's class arrays, then
# - unchanged: the text to save is the file byte for byte;
# - every texture baked (the editor's grid at the texture's size, no regions) and saved to a temp file (user://, never
#   over data/materials/): the saved map is valid (CarMesh.check_material_map) and class_image of every saved entry equals
#   class_image of the original entry, for every texture; " + editor" is appended to the source once;
# - one texel of one texture changed: only that entry's text differs from the file, all others stay byte for byte.
#   Godot --headless --path . -s res://verify/material_editor.gd -- --check
func _initialize() -> void:
	var ok := true; var n := 0
	var tmp := "user://material_editor_check.json"
	for f in DirAccess.get_files_at(CarMesh.MAT_DIR):
		if not f.ends_with(".json"): continue
		var car := f.get_basename()
		var e := MaterialMapEdit.open(car)
		if e == null: continue
		n += 1
		var errs := PackedStringArray()
		var orig: Dictionary = e.js
		if orig.is_empty(): errs.append("map not valid")
		if e.build_text([]) != e.text: errs.append("unchanged text differs")
		# bake everything, save to the temp file, compare the rasters with the original entries
		var all: Array[String] = e.keys.duplicate()
		var out := e.build_text(all)
		var ce := e.check_text(out)
		if not ce.is_empty(): errs.append("baked: " + "; ".join(ce))
		e.ids[all[0]][0] = (int(e.ids[all[0]][0]) + 1) % CarMesh.MAT_CLASSES.size()     # dirty one texel so save() writes
		var se := e.save(tmp)
		if se != "": errs.append("save: " + se)
		var m: Variant = JSON.parse_string(FileAccess.get_file_as_string(tmp))
		if not CarMesh.check_material_map(m).is_empty(): errs.append("saved map not valid")
		else:
			for k in e.keys:
				var a := e.raster(k, m); var b := e.raster(k, orig)
				if k == all[0]: b[0] = e.ids[k][0]
				if a != b: errs.append("%s: classes differ after save" % k)
			var src := str(m.get("source", ""))
			if not src.ends_with(MaterialMapEdit.SOURCE_TAG) or src.count(MaterialMapEdit.SOURCE_TAG) != 1:
				errs.append("source not tagged once: %s" % src)
		e.ids[all[0]][0] = e.saved[all[0]][0]
		if e.is_dirty(): errs.append("dirty after reverting the texel")
		# one texel of the largest texture: only its entry changes
		var big := all[0]
		for k in all:
			if e.sizes[k].x * e.sizes[k].y > e.sizes[big].x * e.sizes[big].y: big = k
		e.ids[big][0] = (int(e.ids[big][0]) + 1) % CarMesh.MAT_CLASSES.size()
		var one := e.build_text(e.changed_keys())
		var old_m := _entries(e.text); var new_m := _entries(one)
		for k in old_m:
			if k != big and old_m[k] != new_m.get(k, ""): errs.append("%s: untouched entry changed" % k)
		if old_m.get(big, "") == new_m.get(big, ""): errs.append("%s: edited entry not rewritten" % big)
		if not e.check_text(one).is_empty(): errs.append("one-texel save not valid")
		print("%-7s %s  (%d textures)" % [car, "ok" if errs.is_empty() else "FAIL " + "; ".join(errs), e.keys.size()])
		ok = ok and errs.is_empty()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp))
	ok = ok and n > 0
	print("material_editor: %s (%d cars)" % ["PASS" if ok else "FAIL", n])
	quit(0 if ok else 1)

## key -> the text of its entry in the textures object of map text `t`.
func _entries(t: String) -> Dictionary:
	var out := {}
	for m: Array in MaterialMapEdit._members(t, t.find("{")):
		if m[0] != "textures": continue
		for x: Array in MaterialMapEdit._members(t, int(m[2])): out[x[0]] = t.substr(x[2], x[3] - x[2])
	return out
