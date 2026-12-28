## The data side of the material map editor (tools/material_editor.gd): one car's material map
## (data/materials/<CAR>.json, toolkit/docs/FORMATS.md "Car material maps") as one class id per texel per body texture,
## exactly as CarMesh.class_image rasterises it, and the save that bakes edited textures back into the JSON.
## Save: every texture whose ids differ from the last saved state is written as one full-resolution `grid` at the
## texture's size (no `regions`; `default` = its most frequent class; a texture of one class only keeps just
## `default`); every other texture's entry and the top-level keys stay byte for byte (the file's text is spliced, not
## re-serialised), and " + editor" is appended to `source` once. The result is checked (CarMesh.check_material_map
## and class_image of every entry = the editor's ids) before it is written. No UI here: verify/material_editor.gd
## runs it headless.
class_name MaterialMapEdit
extends RefCounted

const LETTERS := "pgtcrl"                # CarMesh.class_image's grid letters, MAT_CLASSES order
const SOURCE_TAG := " + editor"

var car := ""
var path := ""                           # res://data/materials/<CAR>.json
var text := ""                           # the file's text as last loaded / saved ("" = no map yet)
var js := {}                             # its parsed content ({} = no map)
var keys: Array[String] = []             # the editable textures: the map's keys, then the model's body textures
var sizes := {}                          # key -> Vector2i (the picture's size; '@' slots 1 × 1, as car_mesh.gd)
var images := {}                         # key -> Image (RGBA8) of the picture; '@' slots: 1 × 1 tail-off colour
var ids := {}                            # key -> PackedByteArray, w × h class ids (row major)
var saved := {}                          # key -> PackedByteArray, the ids as last loaded / saved
var backed_up := false                   # the .bak copy has been made in this session

## The cars with an exported model (gamedata/cars/model/<CAR>/<CAR>.json with a high-poly model), sorted.
static func list_cars() -> PackedStringArray:
	var out := PackedStringArray()
	for d in DirAccess.get_directories_at(CarMesh.MODEL_DIR):
		if not CarMesh._load_json(d).is_empty(): out.append(d)
	out.sort()
	return out

## The editable state of `car`'s map, null if the car has no exported model.
static func open(car_id: String) -> MaterialMapEdit:
	var mdl_js := CarMesh._load_json(car_id)
	if mdl_js.is_empty(): return null
	var e := MaterialMapEdit.new()
	e.car = car_id
	e.path = "%s/%s.json" % [CarMesh.MAT_DIR, car_id]
	if FileAccess.file_exists(e.path):
		e.text = FileAccess.get_file_as_string(e.path)
		e.js = CarMesh.load_material_map(car_id)     # {} if not valid (then saving would replace the file: refuse)
	e._collect(mdl_js)
	return e

func _collect(mdl_js: Dictionary) -> void:
	var dir := "%s/%s" % [CarMesh.MODEL_DIR, car]
	var mdl: Dictionary = mdl_js.models.high
	var files: Dictionary = mdl.get("texture_files", {})
	var pal: Dictionary = mdl_js.get("palette", {})
	var tx: Dictionary = js.get("textures", {})
	var order: Array[String] = []
	for k in tx: order.append(str(k))
	# the model's body textures (as verify/car_materials.gd): not the wheels' parts, tyres or '!' pictures
	for s: Dictionary in mdl.submeshes:
		var t: Variant = s.texture
		if t == null or str(s.part).begins_with("wheel_") or str(t).begins_with("tyr") or str(t).begins_with("!"): continue
		if str(t) in ["@frntires", "@rertires"]: continue
		var k := str(t) if str(t).begins_with("@") else str(files.get(t, {}).get("file", "")).get_basename()
		if k != "" and not k in order: order.append(k)
	var file_of := {}                    # key -> PNG file name
	for n in files: file_of[str(files[n].file).get_basename()] = str(files[n].file)
	for k in order:
		if k.begins_with("low_"): continue
		var img: Image = null
		if k.begins_with("@"):
			var off: Array = pal.get("tail_off_rgb", [61, 12, 12])
			img = Image.create(1, 1, false, Image.FORMAT_RGBA8)
			img.fill(Color8(int(off[0]), int(off[1]), int(off[2])))
		elif file_of.has(k):
			img = Image.load_from_file(ProjectSettings.globalize_path(dir + "/" + str(file_of[k])))
			if img != null and not img.is_empty(): img.convert(Image.FORMAT_RGBA8)
			else: img = null
		var size := Vector2i(1, 1)
		if img != null: size = img.get_size()
		elif tx.has(k) and (tx[k] as Dictionary).has("size"): size = Vector2i(int(tx[k].size[0]), int(tx[k].size[1]))
		if img == null:
			img = Image.create(size.x, size.y, false, Image.FORMAT_RGBA8); img.fill(Color(0.5, 0.5, 0.5))
		keys.append(k)
		sizes[k] = size
		images[k] = img
		ids[k] = raster(k, js)
		saved[k] = (ids[k] as PackedByteArray).duplicate()

## The class ids of texture `key` as CarMesh.class_image gives them for map `m` (whole file dictionary).
func raster(key: String, m: Dictionary) -> PackedByteArray:
	return CarMesh.class_image(m.get("textures", {}).get(key, {}), sizes[key]).get_data()

## Textures whose ids differ from the last saved state.
func changed_keys() -> Array[String]:
	var out: Array[String] = []
	for k in keys:
		if ids[k] != saved[k]: out.append(k)
	return out

func is_dirty() -> bool:
	return not changed_keys().is_empty()

## The most frequent class id of `key`.
func most_frequent(key: String) -> int:
	var n := PackedInt32Array(); n.resize(LETTERS.length())
	for b in ids[key]: n[b] += 1
	var best := 0
	for i in n.size():
		if n[i] > n[best]: best = i
	return best

## The JSON text of texture `key`'s entry (2-space indented key level, as the existing files): size, default and,
## unless the texture is one class only, the full-resolution grid. Other fields of the old entry (not size,
## default, grid, regions) are kept, one line each.
func entry_text(key: String) -> String:
	var size: Vector2i = sizes[key]
	var d := most_frequent(key)
	var old: Dictionary = js.get("textures", {}).get(key, {})
	var lines := PackedStringArray()
	if not (key.begins_with("@") and not old.has("size")) : lines.append('   "size": [%d, %d]' % [size.x, size.y])
	lines.append('   "default": "%s"' % CarMesh.MAT_CLASSES[d])
	var a: PackedByteArray = ids[key]
	var uniform := true
	for b in a:
		if b != d: uniform = false; break
	if not uniform:
		var rows := PackedStringArray()
		for y in size.y:
			var r := PackedByteArray(); r.resize(size.x)
			for x in size.x: r[x] = LETTERS.unicode_at(a[y * size.x + x])
			rows.append('    "%s"' % r.get_string_from_ascii())
		lines.append('   "grid": [\n%s\n   ]' % ",\n".join(rows))
	for f in old:
		if not str(f) in ["size", "default", "grid", "regions"]: lines.append('   %s: %s' % [JSON.stringify(str(f)), JSON.stringify(old[f])])
	return "{\n%s\n  }" % ",\n".join(lines)

## The file's text with the textures `bake` written from the ids (entry_text), everything else unchanged.
func build_text(bake: Array) -> String:
	if text == "":
		var ents := PackedStringArray()
		for k in keys:
			var et := entry_text(k)
			ents.append('  %s: %s' % [JSON.stringify(k), et])
		return '{\n "format": "nfsse-car-materials/1",\n "car": %s,\n "source": "editor",\n "textures": {\n%s\n }\n}\n' \
				% [JSON.stringify(car), ",\n".join(ents)]
	if bake.is_empty(): return text
	var root := _members(text, text.find("{"))
	var reps := []                       # [start, end, new text]
	var tex_m: Array = []
	for m: Array in root:
		if m[0] == "source":
			var src: String = js.get("source", "")
			if not src.contains(SOURCE_TAG): reps.append([m[2], m[3], JSON.stringify(src + SOURCE_TAG)])
		if m[0] == "textures": tex_m = m
	var have := {}
	var members := _members(text, int(tex_m[2]))
	for m: Array in members:
		have[m[0]] = true
		if m[0] in bake: reps.append([m[2], m[3], entry_text(m[0])])
	var add := ""
	for k: String in bake:
		if not have.has(k): add += ',\n  %s: %s' % [JSON.stringify(k), entry_text(k)]
	if add != "": reps.append([members[-1][3], members[-1][3], add])
	if root.filter(func(m: Array) -> bool: return m[0] == "source").is_empty():
		reps.append([tex_m[1], tex_m[1], '"source": "editor",\n '])
	reps.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	var out := text
	for r: Array in reps: out = out.substr(0, r[0]) + r[2] + out.substr(r[1])
	return out

## Problems of map text `t` against the editor's ids (empty = it rasterises to exactly the ids of every texture).
func check_text(t: String) -> PackedStringArray:
	var m: Variant = JSON.parse_string(t)
	var err := CarMesh.check_material_map(m)
	if not err.is_empty(): return err
	for k in keys:
		if raster(k, m) != ids[k]: err.append("%s: does not rasterise to the edited classes" % k)
	return err

## Saves the changed textures (build_text) to `to` (default: the map's own path; then the old file is copied to
## <path>.bak before the first save of the session). Returns "" or the error. Nothing changed: nothing written.
func save(to := "") -> String:
	if text != "" and js.is_empty(): return "%s is not a valid map; not overwritten" % path
	var bake := changed_keys()
	if bake.is_empty() and text != "": return ""
	var out := build_text(bake)
	var err := check_text(out)
	if not err.is_empty(): return "not saved: " + "; ".join(err)
	var dest := path if to == "" else to
	if to == "" and not backed_up and FileAccess.file_exists(path):
		var e := DirAccess.copy_absolute(ProjectSettings.globalize_path(path), ProjectSettings.globalize_path(path + ".bak"))
		if e != OK: return "not saved: backup %s.bak failed (%s)" % [path, error_string(e)]
		backed_up = true
	var f := FileAccess.open(dest, FileAccess.WRITE)
	if f == null: return "not saved: %s (%s)" % [dest, error_string(FileAccess.get_open_error())]
	f.store_string(out); f.close()
	if to == "":
		text = out; js = JSON.parse_string(out)
		for k in keys: saved[k] = (ids[k] as PackedByteArray).duplicate()
		# the fine class maps (CarMesh.FINE_DIR) of the edited textures no longer match: they fall back to this raster
		print("%s saved; make its fine class map again: python toolkit/nfsse/car_materials.py fine --no-low gamedata/cars/model/%s %s %s/%s.json"
				% [path, car, path.trim_prefix("res://"), CarMesh.FINE_DIR.trim_prefix("res://"), car])
	return ""

# --- a minimal JSON scanner: positions of an object's members in the text (for splicing) ---

## The members of the JSON object whose '{' is at `open`: [key, key start, value start, value end] each.
static func _members(s: String, open: int) -> Array:
	var out := []
	var i := _ws(s, open + 1)
	while i < s.length() and s[i] != "}":
		var ks := i
		var ke := _skip_string(s, i)
		var k: String = JSON.parse_string(s.substr(ks, ke - ks))
		i = _ws(s, ke) + 1                     # the ':'
		var vs := _ws(s, i)
		var ve := _skip_value(s, vs)
		out.append([k, ks, vs, ve])
		i = _ws(s, ve)
		if i < s.length() and s[i] == ",": i = _ws(s, i + 1)
	return out

static func _ws(s: String, i: int) -> int:
	while i < s.length() and s[i] in " \t\r\n": i += 1
	return i

static func _skip_string(s: String, i: int) -> int:
	i += 1
	while i < s.length():
		if s[i] == "\\": i += 2; continue
		if s[i] == "\"": return i + 1
		i += 1
	return i

static func _skip_value(s: String, i: int) -> int:
	var c := s[i]
	if c == "\"": return _skip_string(s, i)
	if c == "{" or c == "[":
		var close := "}" if c == "{" else "]"
		i = _ws(s, i + 1)
		while i < s.length() and s[i] != close:
			if c == "{": i = _ws(s, _skip_string(s, i)) + 1
			i = _skip_value(s, _ws(s, i))
			i = _ws(s, i)
			if i < s.length() and s[i] == ",": i = _ws(s, i + 1)
		return i + 1
	while i < s.length() and not s[i] in ",}] \t\r\n": i += 1
	return i
