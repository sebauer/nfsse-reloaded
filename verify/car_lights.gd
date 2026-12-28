extends SceneTree
# Car lights (car_lights.gd, data/lights/cars.json, scene_light.gd LIGHT_SCENE "dark", car_mesh.gd LAMP_GLSL). Headless:
#   Godot --headless --path . -s res://verify/car_lights.gd [-- --track=TR4]
#   Godot --headless --path . -s res://verify/car_lights.gd -- --write     (re-measures data/lights/cars.json, see below)
#     1. Lamps: for every car of gamedata/cars/ with an exported model, data/lights/cars.json has an entry and it is our measurement
#        (measure(): the left / right centroids of the front lens texels and of the tail mask texels (palette index
#        254) of the high model, sampled over its triangles; front lens = the entry's rule: class "light" (auto) or
#        another class, both within FRONT_ZONE m of the body's front end, optionally only the texels of one "texture"
#        (key, e.g. "frnt") and of a "rect" [x0, y0, x1, y1] in it (texels, inclusive, as brake_only), or a texel "uv"
#        of a texture (the lamp painted there, front-most hit on the left)): stored position = measured within 1 cm, the right lamp the left
#        one mirrored within SYM m; front lamps in the front quarter of the body, tail lamps in the rear quarter, both
#        inside the body's width and height, the two lamps at least 0.4 m apart.
#     2. When: every T variant (gamedata/tracks/<T>/var/T) and TR3, TR4, TR7 are LIGHT_SCENE "dark", every other standard track
#        not; LIGHT_SCENE "head" (headlight factor) 0.5 on every T variant, 1 on every standard track (TR3, TR4, TR7
#        included); CarLights.target: On 1, Off 0, Auto 1 when dark, else Auto's tunnel switch (CarLights.auto_step,
#        checked by verify/head_auto.gd).
#     3. States (a CarMesh + CarLights, DVIPER): lights off and no brake: no glow, headlights and red road light dark;
#        brake by day: tail emission (lit tail colour × glow, max channel) > GLOW_HDR_THRESHOLD, the road light at
#        REAR_BRAKE; lights on without brake: tail emission > threshold but below the brake's, lens glow > threshold,
#        headlights shining with shadows (caster mask = car layer | HEAD_SHADOW_LAYER), road light weaker than braking;
#        the fades are smooth (one short step lands between the states); the beams sit in front of the body's front
#        end (the own car never in a beam) and the road light behind its rear end; every material has the glow;
#        the beam profile lights the road (10, 15, 25 m) with HEAD_ROAD × ROAD(d) at the track shader's incidence
#        max(h / d, HEAD_K) (10 %), the knee of both lamps (2 × HEAD_WHITE) is below the bloom threshold and only the
#        headlights carry the track shader's mark HEAD_SPECULAR; scene_head 0.5 halves beams and lens glow, not the tail.
#     4. With --track=<T>: main.gd live: headlights on / off by the scene (and --headlights), the sun ignores
#        HEAD_SHADOW_LAYER; the car parked where one-plane bitmaps stand within 40 m ahead (TR4): lamp-facing shadow copies placed (shadows only, layer
#        HEAD_SHADOW_LAYER only, within range ahead, turned to face the lamps), 3D / two-sided props on the layer.
#     3b. Third brake lights (data/lights/cars.json "brake_only", car_mesh.gd brake_mask): the listed cars have brake-only
#        texels (tail mask green, inside the 254 mask), the others none; lights on without brake: those texels dark
#        (tail_glow - tail_only = 0), braking: lit above the bloom threshold.
#     3c. Glare and fog cones (DVIPER): one glare quad and one fog cone per head lamp (at the lamp, mirrored; layer
#        CarLights.GLARE_LAYER, no shadows); lights off: none shown; lights on: both (haze 0.004); "Headlight glare" 0:
#        no glare and no lens glow; "Beam in fog" 0 or haze 0: no cone (the glare stays); the cone grows with the haze
#        density (0.0006 < 0.0025 < 0.010); the lens glow does not change with "Headlight strength".
#     1b. Traffic lamps: every model of Traffic.MODELS has an entry in data/lights/cars.json "traffic": head, tail, front and
#        rear indicators, their stored centres (l, r) = measured from the texel rects within 1 cm, left x > 0 > right, the
#        front lamps in the front quarter of the model, the rear ones in the rear quarter.
#     --write: re-measures every car by its rule (the traffic models' lamp centres by their rects too) (keeps rules, brake_only and notes) and writes data/lights/cars.json.
#     Prints PASS / FAIL, exits 1 on a FAIL.
const FRONT_ZONE := 0.6       # m from the body's front / rear end: where the lens / tail texels are taken
const SYM := 0.03             # m: left and right lamp measured separately, mirrored
var fails := 0
var checks := 0
var main: Node
var f := 0
var track := ""

func _initialize() -> void:
	CarLights.head_strength = 1.0   # the checks' expected values are for strength 1 (the game default is 0.35)
	var args := OS.get_cmdline_user_args()
	for a in args:
		if a.begins_with("--track="): track = a.substr(8)
	if "--write" in args:
		_write(); quit(); return
	_check_lamps()
	_check_traffic_lamps()
	_check_when()
	_check_states()
	_check_brake_only()
	_check_glare()
	if track == "":
		_finish(); return
	var sc: PackedScene = load(ProjectSettings.get_setting("application/run/main_scene"))
	main = sc.instantiate()
	root.add_child(main)

func _expect(ok: bool, msg: String) -> void:
	checks += 1
	if not ok:
		fails += 1; print("FAIL ", msg)

func _finish() -> void:
	print("%s car_lights: %d checks, %d failed" % ["PASS" if fails == 0 else "FAIL", checks, fails])
	quit(1 if fails > 0 else 0)

## --- 1. lamps -------------------------------------------------------------------------------------------------

## The cars with an exported model.
func _cars() -> Array[String]:
	var out: Array[String] = []
	for fn in DirAccess.get_files_at(GamePaths.CARS):
		if fn.ends_with(".json") and not CarMesh._load_json(fn.get_basename()).is_empty(): out.append(fn.get_basename())
	return out

## Samples of the high model's body: positions (model frame, m), weights (m²), class ids, tail mask flags,
## texture keys and texels (tex, px, py); the triangles with their texture keys and uvs; plus the body's box. Each triangle gets about 9 samples per texel it covers (at least 3).
func _samples(car: String) -> Dictionary:
	var js := CarMesh._load_json(car)
	var mm := CarMesh.load_material_map(car)
	var tx: Dictionary = mm.get("textures", {})
	var mdl: Dictionary = js.models.high
	var unit := float(js.get("scale", 1.0 / 128.0))
	var files: Dictionary = mdl.texture_files
	var dir := "%s/%s" % [CarMesh.MODEL_DIR, car]
	var cls_img := {}; var tail_img := {}
	var o := {"pos": PackedVector3Array(), "w": PackedFloat32Array(), "id": PackedByteArray(), "tail": PackedByteArray(),
			"tex": PackedStringArray(), "px": PackedInt32Array(), "py": PackedInt32Array(), "tris": [], "box": AABB()}
	var first := true
	for s: Dictionary in mdl.submeshes:
		if str(s.part).begins_with("wheel_") or s.texture == null: continue
		var t := str(s.texture)
		if not files.has(t) or t == "shad": continue
		var fe: Dictionary = files[t]
		var key := str(fe.file).get_basename()
		var size := Vector2i(fe.size[0], fe.size[1])
		if not cls_img.has(t):
			cls_img[t] = CarMesh.class_image(tx.get(key, {}), size)
			tail_img[t] = null
			if fe.get("tail_mask") != null:
				tail_img[t] = Image.load_from_file(ProjectSettings.globalize_path(dir + "/" + str(fe.tail_mask)))
		var ci: Image = cls_img[t]; var ti: Variant = tail_img[t]
		var tr: Array = s.triangles
		@warning_ignore("integer_division")
		for k in tr.size() / 3:
			var P: Array[Vector3] = []; var U: Array[Vector2] = []
			for j in 3:
				var p: Array = s.positions[int(tr[k * 3 + j])]; var u: Array = s.uvs[int(tr[k * 3 + j])]
				P.append(Vector3(-float(p[0]), float(p[1]), float(p[2])) * unit); U.append(Vector2(u[0], u[1]))
				if first: o.box = AABB(P[j], Vector3.ZERO); first = false
				o.box = (o.box as AABB).expand(P[j])
			o.tris.append([key, P, U, ci, size])
			var area := (P[1] - P[0]).cross(P[2] - P[0]).length() * 0.5
			var uva := absf((U[1] - U[0]).cross(U[2] - U[0])) * 0.5 * size.x * size.y
			var m := clampi(int(ceil(sqrt(uva) * 3.0)), 2, 80)
			var smp: Array[Vector2] = []
			for i in m + 1:
				for j in m + 1 - i:
					var a := (i + 0.33) / (m + 1.0); var b := (j + 0.33) / (m + 1.0)
					if a + b <= 1.0: smp.append(Vector2(a, b))
			var w := area / maxf(smp.size(), 1)
			for q in smp:
				var uv := U[0] * (1.0 - q.x - q.y) + U[1] * q.x + U[2] * q.y
				var px := Vector2i(clampi(int(fposmod(uv.x, 1.0) * size.x), 0, size.x - 1), clampi(int(fposmod(uv.y, 1.0) * size.y), 0, size.y - 1))
				o.pos.append(P[0] * (1.0 - q.x - q.y) + P[1] * q.x + P[2] * q.y)
				o.w.append(w)
				o.id.append(int(ci.get_pixel(px.x, px.y).r * 255.0 + 0.5))
				o.tail.append(1 if ti != null and (ti as Image).get_pixel(px.x, px.y).r > 0.5 else 0)
				o.tex.append(key); o.px.append(px.x); o.py.append(px.y)
	return o

## Left / right centroid and radius of the samples passing `take` (index -> bool), x > 0 = left.
func _centroids(o: Dictionary, take: Callable) -> Dictionary:
	var acc := [[Vector3.ZERO, 0.0], [Vector3.ZERO, 0.0]]
	var idx := [[], []]
	for i in (o.pos as PackedVector3Array).size():
		if not take.call(i): continue
		var side := 0 if o.pos[i].x > 0.0 else 1
		acc[side][0] += o.pos[i] * o.w[i]; acc[side][1] += o.w[i]; idx[side].append(i)
	if acc[0][1] <= 0.0 or acc[1][1] <= 0.0: return {}
	var l: Vector3 = acc[0][0] / acc[0][1]; var r: Vector3 = acc[1][0] / acc[1][1]
	var ms := 0.0
	for i: int in idx[0]: ms += (o.pos[i] - l).length_squared() * o.w[i]
	return {"l": l, "r": r, "rad": clampf(2.0 * sqrt(ms / acc[0][1]), 0.05, 0.3), "area": acc[0][1]}

## The 3D point (left side, front-most) of texel `uv` of texture `key`; Vector3.INF if no triangle holds it.
func _uv_point(o: Dictionary, key: String, uv: Vector2) -> Array:
	var best := Vector3.INF; var cls := -1
	for t: Array in o.tris:
		if t[0] != key: continue
		var U: Array[Vector2] = t[2]; var P: Array[Vector3] = t[1]
		var d := (U[1] - U[0]).cross(U[2] - U[0])
		if absf(d) < 1e-12: continue
		var a := (uv - U[0]).cross(U[2] - U[0]) / d
		var b := (U[1] - U[0]).cross(uv - U[0]) / d
		if a < -1e-6 or b < -1e-6 or a + b > 1.0 + 1e-6: continue
		var p := P[0] * (1.0 - a - b) + P[1] * a + P[2] * b
		if p.x > 0.0 and (best == Vector3.INF or p.z > best.z):
			best = p
			var sz: Vector2i = t[4]
			cls = int((t[3] as Image).get_pixel(clampi(int(uv.x * sz.x), 0, sz.x - 1), clampi(int(uv.y * sz.y), 0, sz.y - 1)).r * 255.0 + 0.5)
	return [best, cls]

## The measurement of one car by its rules: {"front": {l, r, rad, cls}, "tail": {l, r}}, a part {} if nothing found.
func measure(car: String, front_rule: Dictionary) -> Dictionary:
	var o := _samples(car)
	var box: AABB = o.box
	var out := {"box": box}
	if front_rule.has("uv"):
		var u: Array = front_rule.uv
		var hit := _uv_point(o, str(u[0]), Vector2(u[1], u[2]))
		var p: Vector3 = hit[0]
		out.front = {} if p == Vector3.INF else {"l": p, "r": Vector3(-p.x, p.y, p.z), "rad": float(front_rule.get("r", 0.08)),
				"cls": CarMesh.MAT_CLASSES[maxi(hit[1], 0)], "area": 0.0}     # right = the left mirrored (one texel)
	else:
		var cname := str(front_rule.get("class", "light"))
		var cid := CarMesh.MAT_CLASSES.find(cname)
		var tex := str(front_rule.get("texture", ""))                 # optional: only texels of this texture
		var rc: Array = front_rule.get("rect", [])                       # optional: texel box [x0, y0, x1, y1] (inclusive) of it
		var c := _centroids(o, func(i: int) -> bool:
			if o.id[i] != cid or o.pos[i].z <= box.end.z - FRONT_ZONE: return false
			if tex != "" and o.tex[i] != tex: return false
			return rc.is_empty() or (o.px[i] >= int(rc[0]) and o.py[i] >= int(rc[1]) and o.px[i] <= int(rc[2]) and o.py[i] <= int(rc[3])))
		if not c.is_empty(): c.cls = cname
		out.front = c
	out.tail = _centroids(o, func(i: int) -> bool: return o.tail[i] == 1 and o.pos[i].z < box.position.z + FRONT_ZONE)
	return out

func _r3(v: Vector3) -> Array: return [snappedf(v.x, 0.001), snappedf(v.y, 0.001), snappedf(v.z, 0.001)]

## `v` as JSON on one line (", " and ": " separators, whole numbers as integers): the texel rects (brake_only, rule rect).
func _one_line(v: Variant) -> String:
	if v is Dictionary:
		var parts: PackedStringArray = []
		for k in v: parts.append("%s: %s" % [JSON.stringify(str(k)), _one_line(v[k])])
		return "{" + ", ".join(parts) + "}"
	if v is Array:
		var parts: PackedStringArray = []
		for x in v: parts.append(_one_line(x))
		return "[" + ", ".join(parts) + "]"
	if v is float and v == floorf(v) and absf(v) < 1e9: return str(int(v))
	return JSON.stringify(v)

func _check_lamps() -> void:
	var cars := CarLights.data()
	_expect(not cars.is_empty(), "data/lights/cars.json missing or empty")
	for car in _cars():
		var e: Dictionary = cars.get(car, {})
		_expect(not e.is_empty(), "%s: no entry in data/lights/cars.json" % car)
		if e.is_empty(): continue
		var fr: Dictionary = e.get("front", {}); var tl: Dictionary = e.get("tail", {})
		var m := measure(car, fr.get("rule", {}))
		var box: AABB = m.box
		for part in ["front", "tail"]:
			var me: Dictionary = m[part]; var fe: Dictionary = e.get(part, {})
			_expect(not me.is_empty(), "%s %s: nothing measured" % [car, part])
			if me.is_empty(): continue
			var p := CarLights.vec(fe.get("pos"), Vector3.INF)
			var ok := p != Vector3.INF and p.distance_to(me.l) < 0.01
			_expect(ok, "%s %s: stored %s, measured %s" % [car, part, p, me.l])
			var mr: Vector3 = me.r
			_expect(Vector3(-mr.x, mr.y, mr.z).distance_to(me.l) < SYM, "%s %s: left %s / right %s not symmetric" % [car, part, me.l, mr])
			var len := box.size.z
			if part == "front": _expect(p.z > box.end.z - 0.25 * len, "%s front lamp z %.2f not in the front quarter (%.2f)" % [car, p.z, box.end.z])
			else: _expect(p.z < box.position.z + 0.25 * len, "%s tail lamp z %.2f not in the rear quarter (%.2f)" % [car, p.z, box.position.z])
			_expect(p.x >= 0.2 and p.x <= box.end.x + 0.02, "%s %s: x %.2f outside 0.2 ... half width" % [car, part, p.x])
			_expect(p.y > box.position.y and p.y < box.end.y, "%s %s: y %.2f outside the body" % [car, part, p.y])
			if part == "front":
				_expect(str(fe.get("cls", "")) == str(me.cls) and absf(float(fe.get("r", 0.0)) - float(me.rad)) < 0.01,
						"%s front: cls / r %s %s, measured %s %s" % [car, fe.get("cls"), fe.get("r"), me.cls, me.rad])
		print("  %-7s front %s (%s, %s) tail %s" % [car, fr.get("pos"), fr.get("how", "?"), fr.get("cls", "?"), tl.get("pos")])

## --- 1b. traffic lamps --------------------------------------------------------------------------------------------

## The lamp kinds of a traffic entry: [key, at the front].
const TRAFFIC_LAMPS := [["head", true], ["ind_f", true], ["tail", false], ["ind_r", false]]

## Left / right centroid (_centroids) of the texels inside `rects` ([texture, x0, y0, x1, y1]).
func _rect_centroids(o: Dictionary, rects: Array) -> Dictionary:
	return _centroids(o, func(i: int) -> bool:
		for a: Array in rects:
			if o.tex[i] == str(a[0]) and o.px[i] >= int(a[1]) and o.py[i] >= int(a[2]) and o.px[i] <= int(a[3]) \
					and o.py[i] <= int(a[4]): return true
		return false)

func _check_traffic_lamps() -> void:
	var data := CarLights.traffic_data()
	for mdl: String in Traffic.MODELS:
		if CarMesh._load_json(mdl).is_empty(): print("  SKIP %s (model missing)" % mdl); continue
		var e: Dictionary = data.get(mdl, {})
		_expect(not e.is_empty(), "%s: no traffic entry in data/lights/cars.json" % mdl)
		var o := _samples(mdl); var box: AABB = o.box
		for k: Array in TRAFFIC_LAMPS:
			var le: Dictionary = e.get(k[0], {})
			var m := _rect_centroids(o, le.get("rects", []))
			_expect(not m.is_empty(), "%s %s: no texels on both sides" % [mdl, k[0]])
			if m.is_empty(): continue
			for s in ["l", "r"]:
				var p := CarLights.vec(le.get(s), Vector3.INF); var q: Vector3 = m[s]
				_expect(p != Vector3.INF and p.distance_to(q) < 0.01, "%s %s %s: stored %s, measured %s" % [mdl, k[0], s, p, q])
				_expect(absf(q.x) > 0.2 and (q.x > 0.0) == (s == "l"), "%s %s %s: x %.2f" % [mdl, k[0], s, q.x])
				_expect(q.z > box.end.z - 0.25 * box.size.z if k[1] else q.z < box.position.z + 0.25 * box.size.z,
						"%s %s %s: z %.2f (box %.2f ... %.2f)" % [mdl, k[0], s, q.z, box.position.z, box.end.z])

## The traffic entries with their lamp centres measured anew.
func _measure_traffic() -> Dictionary:
	var out := {}
	var data := CarLights.traffic_data()
	for mdl: String in data:
		var e: Dictionary = (data[mdl] as Dictionary).duplicate(true)
		if not CarMesh._load_json(mdl).is_empty():
			var o := _samples(mdl)
			for k: Array in TRAFFIC_LAMPS:
				var m := _rect_centroids(o, (e.get(k[0], {}) as Dictionary).get("rects", []))
				if m.is_empty(): print("%s %s: nothing measured" % [mdl, k[0]]); continue
				e[k[0]].l = _r3(m.l); e[k[0]].r = _r3(m.r)
				print("%s %s %s %s" % [mdl, k[0], e[k[0]].l, e[k[0]].r])
		out[mdl] = e
	return out

func _write() -> void:
	var old := CarLights.data()
	var cars := {}
	for car in _cars():
		var e: Dictionary = old.get(car, {})
		var fr: Dictionary = (e.get("front", {}) as Dictionary).duplicate()
		var rule: Dictionary = fr.get("rule", {"class": "light"})
		var m := measure(car, rule)
		var mf: Dictionary = m.front
		if mf.is_empty():
			print("%s: no front lamp found by %s" % [car, rule]); continue
		fr.rule = rule
		fr.how = "auto" if rule == {"class": "light"} else "override"
		fr.pos = _r3(mf.l); fr.r = snappedf(mf.rad, 0.001); fr.cls = mf.cls
		var tl: Dictionary = (e.get("tail", {}) as Dictionary).duplicate()
		tl.rule = {"tail_mask": true}; tl.how = "auto"
		if not (m.tail as Dictionary).is_empty(): tl.pos = _r3(m.tail.l)
		cars[car] = {"front": fr, "tail": tl}
		if e.has("brake_only"): cars[car].brake_only = e.brake_only     # hand-made (third brake lights), kept
		if e.has("note"): cars[car].note = e.note
		print("%s front %s %s r %.3f tail %s" % [car, fr.pos, fr.cls, fr.r, tl.get("pos")])
	# texel rects (brake_only, a rule with a rect) are written on one line: placeholders, replaced after the formatting
	var flat := {}
	for car: String in cars:
		var c: Dictionary = cars[car]
		if c.has("brake_only"):
			flat["@flat%d" % flat.size()] = c.brake_only; c.brake_only = flat.keys()[flat.size() - 1]
		if (c.front.rule as Dictionary).has("rect"):
			flat["@flat%d" % flat.size()] = c.front.rule; c.front.rule = flat.keys()[flat.size() - 1]
	var js: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(CarLights.DATA)) if FileAccess.file_exists(CarLights.DATA) else {}
	js.format = "nfsse-car-lights/1"
	js.cars = cars
	var tr := _measure_traffic()
	js.traffic = {}
	for mdl: String in tr:
		flat["@flat%d" % flat.size()] = tr[mdl]; js.traffic[mdl] = flat.keys()[flat.size() - 1]
	var fa := FileAccess.open(CarLights.DATA, FileAccess.WRITE)
	# short arrays and rules on one line
	var txt := JSON.stringify(js, " ", false)
	var re := RegEx.create_from_string("(\\[|\\{)\\s*([^\\[\\]{}]*?)\\s*(\\]|\\})")
	var ws := RegEx.create_from_string("\\s*\\n\\s*")
	var out := ""; var at := 0
	for mt in re.search_all(txt):
		out += txt.substr(at, mt.get_start() - at) + mt.get_string(1) + ws.sub(mt.get_string(2), " ", true) + mt.get_string(3)
		at = mt.get_end()
	out += txt.substr(at)
	for k: String in flat: out = out.replace(JSON.stringify(k), _one_line(flat[k]))
	for mdl: String in tr: out = out.replace('"%s": {"head"' % mdl, '\n  "%s": {"head"' % mdl)   # one line per traffic model
	out = out.replace(", \n", ",\n")
	fa.store_string(out + "\n")
	fa.close()

## --- 2. when ---------------------------------------------------------------------------------------------------

func _check_when() -> void:
	for t in DirAccess.get_directories_at(GamePaths.TRACKS):
		var std_dark: bool = SceneLight.light_scene(t, "").get("dark", false)
		_expect(std_dark == (t in ["TR3", "TR4", "TR7"]), "%s: dark %s" % [t, std_dark])
		_expect(float(SceneLight.light_scene(t, "").get("head", 1.0)) == 1.0, "%s: headlight factor not 1" % t)
		if DirAccess.dir_exists_absolute(GamePaths.variant_dir(t, "T")):
			_expect(SceneLight.light_scene(t, "T").get("dark", false) == true, "%s T: not dark" % t)
			_expect(float(SceneLight.light_scene(t, "T").get("head", 1.0)) == 0.5, "%s T: headlight factor not 0.5" % t)
		if DirAccess.dir_exists_absolute(GamePaths.variant_dir(t, "R")):
			_expect(SceneLight.light_scene(t, "R").get("dark", false) == std_dark, "%s R: dark differs from the standard" % t)
	var m0 := CarLights.mode
	CarLights.mode = CarLights.ON; _expect(CarLights.target(false, 0.0) == 1.0, "On: target not 1")
	CarLights.mode = CarLights.OFF; _expect(CarLights.target(true, 1.0) == 0.0, "Off: target not 0")
	CarLights.mode = CarLights.AUTO
	_expect(CarLights.target(true, 0.0) == 1.0 and CarLights.target(false, 0.0) == 0.0 and CarLights.target(false, 0.4) == 0.4,
			"Auto: dark / tunnel targets")
	CarLights.mode = m0

## --- 3. states -------------------------------------------------------------------------------------------------

func _emis(m: ShaderMaterial, which: String) -> float:
	var g: float = m.get_shader_parameter(which + "_glow")
	var c: Vector3 = m.get_shader_parameter(which + "_rgb")
	return g * maxf(c.x, maxf(c.y, c.z))

## --- 3b. third brake lights -------------------------------------------------------------------------------------

## The cars with "brake_only" in data/lights/cars.json (DVIPER, ANSX, MRX7, TSUPRA): the tail mask has brake-only texels
## (green), each a whole 254 component inside a listed rect, the others none; with the tail lights on and no brake
## they get no glow (tail_glow - tail_only = 0), braking they glow like the rest (tail_only 0).
func _check_brake_only() -> void:
	var th: float = SceneLight.GLOW_HDR_THRESHOLD
	for car in _cars():
		var listed: bool = CarLights.data().get(car, {}).has("brake_only")
		var mesh := CarMesh.create(car)
		if mesh == null: continue
		var holder := Node3D.new(); root.add_child(holder); holder.add_child(mesh)
		var cl := CarLights.new(); root.add_child(cl); cl.setup(mesh, false)
		var only := 0; var all := 0
		for l: Array in mesh.look:
			var t: Texture2D = (l[0] as ShaderMaterial).get_shader_parameter("tail_tex")
			if t == null: continue
			var img := t.get_image()
			for y in img.get_height():
				for x in img.get_width():
					var c := img.get_pixel(x, y)
					if c.r > 0.5: all += 1
					if c.g > 0.5: only += 1; if c.r < 0.5: _expect(false, "%s: brake-only texel outside the 254 mask" % car)
		if listed: _expect(only > 0 and only < all, "%s: brake-only texels %d of %d" % [car, only, all])
		else: _expect(only == 0, "%s: %d brake-only texels without an entry" % [car, only])
		if listed:
			mesh.brake_lit = false
			for i in 30: cl.step(1.0 / 60.0, 1.0)
			var m := mesh.look[0][0] as ShaderMaterial
			var tg: float = m.get_shader_parameter("tail_glow"); var to: float = m.get_shader_parameter("tail_only")
			_expect(tg > th and absf(tg - to) < 1e-5, "%s lights on: tail glow %.2f, brake-only texels %.2f" % [car, tg, tg - to])
			mesh.brake_lit = true
			for i in 30: cl.step(1.0 / 60.0, 1.0)
			tg = m.get_shader_parameter("tail_glow"); to = m.get_shader_parameter("tail_only")
			_expect(to == 0.0 and tg > th, "%s braking: brake-only texels %.2f" % [car, tg - to])
			print("  %s: %d of %d tail mask texels brake only" % [car, only, all])
		cl.queue_free(); holder.queue_free()

func _check_states() -> void:
	var th: float = SceneLight.GLOW_HDR_THRESHOLD
	var mesh := CarMesh.create("DVIPER")
	if mesh == null: print("  (no DVIPER model: states skipped)"); return
	var holder := Node3D.new(); root.add_child(holder); holder.add_child(mesh)
	var cl := CarLights.new(); root.add_child(cl); cl.setup(mesh, true)
	var mat := mesh.look[mesh.look.size() - 1][0] as ShaderMaterial
	for l: Array in mesh.look:
		if (l[0] as ShaderMaterial).get_shader_parameter("mat_tex") != null: mat = l[0]; break
	var run := func(tgt: float, brake: bool) -> void:
		mesh.brake_lit = brake
		for i in 30: cl.step(1.0 / 60.0, tgt)
	# off, no brake
	run.call(0.0, false)
	_expect(_emis(mat, "tail") == 0.0 and _emis(mat, "head") == 0.0, "off: glow %.2f / %.2f" % [_emis(mat, "tail"), _emis(mat, "head")])
	_expect(not cl.head[0].visible and not cl.head[1].visible and not cl.rear.visible, "off: a light still on")
	# brake by day
	run.call(0.0, true)
	var brake_e := _emis(mat, "tail")
	_expect(brake_e > th, "brake by day: tail emission %.2f not above %.2f" % [brake_e, th])
	_expect(cl.rear.visible and is_equal_approx(cl.rear.light_energy, CarLights.REAR_BRAKE * CarLights.brake_strength), "brake: road light %.2f" % cl.rear.light_energy)
	_expect(not cl.head[0].visible, "brake by day: headlights on")
	# lights on, no brake
	run.call(1.0, false)
	var tail_e := _emis(mat, "tail")
	_expect(tail_e > th and tail_e < brake_e, "lights on: tail emission %.2f not in %.2f ... %.2f" % [tail_e, th, brake_e])
	_expect(_emis(mat, "head") > th, "lights on: lens emission %.2f" % _emis(mat, "head"))
	_expect(cl.rear.visible and cl.rear.light_energy > 0.0 and cl.rear.light_energy < CarLights.REAR_BRAKE * CarLights.brake_strength,
			"lights on: road light %.2f" % cl.rear.light_energy)
	for s in cl.head:
		_expect(s.visible and s.light_energy > 0.0 and s.shadow_enabled and s.shadow_caster_mask == CarMesh.CAR_LAYER | CarLights.HEAD_SHADOW_LAYER,
				"lights on: %s energy %.1f shadow %s mask %d" % [s.name, s.light_energy, s.shadow_enabled, s.shadow_caster_mask])
		_expect(s.position.z > mesh.body_box.end.z and s.light_projector != null, "%s at z %.2f, body front %.2f" % [s.name, s.position.z, mesh.body_box.end.z])
		_expect(s.basis.z.dot(Vector3(0, 0, -1)) > 0.99, "%s not aimed forward" % s.name)
	_expect(cl.rear.position.z < mesh.body_box.position.z, "road light at z %.2f, body rear %.2f" % [cl.rear.position.z, mesh.body_box.position.z])
	_expect(-cl.rear.basis.z.z < -0.5 and -cl.rear.basis.z.y < 0.0, "road light not aimed back and down")
	# smooth: one short step lands between the states
	mesh.brake_lit = true; cl.step(1.0 / 60.0, 1.0)
	var mid := _emis(mat, "tail")
	_expect(mid > tail_e and mid < brake_e, "brake fade: %.2f not between %.2f and %.2f" % [mid, tail_e, brake_e])
	var e0 := cl.head[0].light_energy
	# the scene's headlight factor (LIGHT_SCENE "head"): × beams and lens glow, not the tail / brake glow
	cl.step(0.0, 1.0)                                       # dt 0: the fades stay where they are
	var lens0 := cl.lens_glow; var tail0 := cl.tail_glow
	cl.scene_head = 0.5; cl.step(0.0, 1.0)
	_expect(is_equal_approx(cl.head[0].light_energy, 0.5 * e0) and is_equal_approx(cl.lens_glow, 0.5 * lens0)
			and is_equal_approx(cl.tail_glow, tail0), "scene factor 0.5: beam %.1f / %.1f, lens %.2f / %.2f, tail %.2f / %.2f" % [
			cl.head[0].light_energy, e0, cl.lens_glow, lens0, cl.tail_glow, tail0])
	cl.scene_head = 1.0; cl.step(0.0, 1.0)
	mesh.brake_lit = false; cl.step(1.0 / 60.0, 0.0)
	_expect(cl.head[0].light_energy > 0.0 and cl.head[0].light_energy < e0, "headlight fade: %.2f after %.2f" % [cl.head[0].light_energy, e0])
	# every material carries the glow
	run.call(1.0, true)
	for l: Array in mesh.look:
		var m := l[0] as ShaderMaterial
		if m.get_shader_parameter("mat_tex") == null: continue
		_expect(is_equal_approx(m.get_shader_parameter("tail_glow"), cl.tail_glow) and is_equal_approx(m.get_shader_parameter("head_glow"), cl.lens_glow), "a material without the glow")
	# the beam on the track (track_material.gd TRACK_SHADER light()): the projector gives the road HEAD_ROAD × ROAD(d) at the
	# shader's incidence max(h / d, HEAD_K); both lamps' knee stays below the bloom threshold; only the headlights
	# carry the track shader's mark (light_specular = HEAD_SPECULAR; the pool lights have 0.5)
	_expect(2.0 * CarLights.HEAD_WHITE < th, "knee: two lamps add up to %.2f, threshold %.2f" % [2.0 * CarLights.HEAD_WHITE, th])
	_expect(is_equal_approx(cl.head[0].light_specular, CarLights.HEAD_SPECULAR) and absf(cl.rear.light_specular - CarLights.HEAD_SPECULAR) > 0.01
			and absf(CarLights.HEAD_SPECULAR - 0.5) > 0.01, "headlight mark: specular %.2f, rear %.2f" % [cl.head[0].light_specular, cl.rear.light_specular])
	var img := cl.profile.get_image(); img.clear_mipmaps()
	var hl := cl.head[0].position.y
	var ta := tan(deg_to_rad(CarLights.HEAD_ANGLE))
	for d: float in [10.0, 15.0, 25.0]:
		var y := clampi(roundi((hl / d / ta + 1.0) * CarLights.PROFILE_H / 2.0 - 0.5), 0, CarLights.PROFILE_H - 1)
		var i := img.get_pixel(CarLights.PROFILE_W / 2, y).srgb_to_linear().r
		var rd := 1.0 - (1.0 - CarLights.FAR_K) * (d - CarLights.NEAR) / (CarLights.FAR - CarLights.NEAR)
		var irr := e0 * i * maxf(hl / d, CarLights.HEAD_K) / pow(d, CarLights.HEAD_DECAY)
		var want := CarLights.HEAD_ROAD * rd * exp(-pow(rad_to_deg(atan(0.5 / CarLights.PROFILE_W * 2.0 * ta)) / CarLights.SPREAD_DEG, 2.0))
		_expect(absf(irr / want - 1.0) < 0.1, "beam on the road at %.0f m: %.2f, wanted %.2f" % [d, irr, want])
	print("  DVIPER: brake emission %.2f, tail %.2f, lens %.2f (threshold %.1f); beam energy %.0f; road light tail %.2f / brake %.2f" % [
			brake_e, tail_e, _emis(mat, "head"), th, e0, CarLights.REAR_TAIL, CarLights.REAR_BRAKE])
	cl.queue_free(); holder.queue_free()

## --- 3c. glare and fog cones ------------------------------------------------------------------------------------

func _check_glare() -> void:
	var mesh := CarMesh.create("DVIPER")
	if mesh == null: print("  (no DVIPER model: glare skipped)"); return
	var holder := Node3D.new(); root.add_child(holder); holder.add_child(mesh)
	var cl := CarLights.new(); root.add_child(cl); cl.setup(mesh, true)
	var keep := [CarLights.haze, CarLights.head_glare, CarLights.beam_fog, CarLights.head_strength]
	var run := func(tgt: float) -> void:
		for i in 30: cl.step(1.0 / 60.0, tgt)
	_expect(cl.glare.size() == 2 and cl.cone.size() == 2, "glare / cones: %d / %d nodes" % [cl.glare.size(), cl.cone.size()])
	if cl.glare.size() == 2 and cl.cone.size() == 2:
		var fp := CarLights.vec(CarLights.data().get("DVIPER", {}).get("front", {}).get("pos"))
		for k in 2:
			var want := Vector3(fp.x * (1.0 if k == 0 else -1.0), fp.y, fp.z)
			for n: MeshInstance3D in [cl.glare[k], cl.cone[k]]:
				_expect(n.position.distance_to(want) < 0.1 and n.layers == CarLights.GLARE_LAYER
						and n.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "%s at %s, lamp %s, layers %d" % [n.name, n.position, want, n.layers])
		var shown := func(a: Array) -> bool: return a[0].visible and a[1].visible
		CarLights.haze = 0.004; CarLights.head_glare = 1.0; CarLights.beam_fog = 1.0
		run.call(0.0)
		_expect(not cl.glare[0].visible and not cl.glare[1].visible and not cl.cone[0].visible and not cl.cone[1].visible, "lights off: glare / cone shown")
		run.call(1.0)
		_expect(shown.call(cl.glare) and shown.call(cl.cone) and cl.glare_e > 0.0 and cl.cone_e > 0.0, "lights on: glare %.2f / cone %.3f not shown" % [cl.glare_e, cl.cone_e])
		CarLights.head_glare = 0.0; run.call(1.0)
		_expect(not cl.glare[0].visible and cl.lens_glow == 0.0 and shown.call(cl.cone), "glare 0: glare shown or lens glow %.2f" % cl.lens_glow)
		CarLights.head_glare = 1.0; CarLights.beam_fog = 0.0; run.call(1.0)
		_expect(not cl.cone[0].visible and shown.call(cl.glare), "beam in fog 0: cone shown")
		CarLights.beam_fog = 1.0; CarLights.haze = 0.0; run.call(1.0)
		_expect(not cl.cone[0].visible and cl.cone_e == 0.0 and shown.call(cl.glare), "haze 0: cone %.3f" % cl.cone_e)
		var es: Array[float] = []
		for d: float in [0.0006, 0.0025, 0.010]:
			CarLights.haze = d; run.call(1.0); es.append(cl.cone_e)
		_expect(es[0] > 0.0 and es[0] < es[1] and es[1] < es[2], "cone by haze 0.0006 / 0.0025 / 0.010: %s" % [es])
		CarLights.head_strength = 0.15; run.call(1.0); var l0 := cl.lens_glow
		CarLights.head_strength = 2.0; run.call(1.0)
		_expect(l0 > 0.0 and cl.lens_glow == l0, "lens glow %.2f at strength 0.15, %.2f at 2" % [l0, cl.lens_glow])
		print("  DVIPER glare: lens %.2f, cone by haze 0.0006 / 0.0025 / 0.010: %.3f / %.3f / %.3f" % [l0, es[0], es[1], es[2]])
	CarLights.haze = keep[0]; CarLights.head_glare = keep[1]; CarLights.beam_fog = keep[2]; CarLights.head_strength = keep[3]
	cl.queue_free(); holder.queue_free()

## --- 4. main live ----------------------------------------------------------------------------------------------

func _process(_dt: float) -> bool:
	if main == null: return false
	f += 1
	if f == 60 and main.road != null:
		# park the car where one-plane bitmaps stand within 40 m ahead (the start may have none)
		var r: TrackRoad = main.road
		for s in r.count:
			var near := 0
			for k in range(1, 8):
				for i: int in r.props_at.get(r.node(s + k), []):
					if r.prop_type[i] == 4 and main.prop_meshes.has(i) and r.prop_pos[i].distance_to(r.pos[r.node(s)]) < 40.0: near += 1
			if near >= 3: main._start_at(s); break
	if f < 90: return false
	var cl: CarLights = main.car_lights
	var dark: bool = main.scene_light.dark
	var on: bool = CarLights.mode == CarLights.ON or (CarLights.mode == CarLights.AUTO and (dark or main.car_light_target() > 0.0))
	_expect(cl.head.size() == 2 and cl.head[0].visible == on, "%s: headlights %s, expected %s" % [track, cl.head[0].visible if cl.head.size() > 0 else null, on])
	_expect(main.sun.shadow_caster_mask & CarLights.HEAD_SHADOW_LAYER == 0, "the sun casts the lamp-facing copies")
	var want_head := float(SceneLight.light_scene(track, main.variant).get("head", 1.0))
	_expect(cl.scene_head == want_head, "%s: scene headlight factor %.2f, expected %.2f" % [track, cl.scene_head, want_head])
	if on and main.road != null:
		var used := cl.prop_used
		var lp: Vector3 = (cl.head[0].global_position + cl.head[1].global_position) * 0.5
		var bad := 0
		for i in used:
			var c := cl.prop_pool[i]
			if not c.visible or c.layers != CarLights.HEAD_SHADOW_LAYER or c.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY: bad += 1
			var cc := c.global_transform * c.mesh.get_aabb().get_center()
			var fw: Vector3 = cl.global_transform.basis.z
			if cc.distance_to(lp) > CarLights.head_range + 10.0 or (cc - lp).dot(fw) < -2.0: bad += 1
			# turned to face the lamps: the plane's horizontal extent across the direction to them
			var ext := c.global_transform.basis * (c.mesh.get_aabb().size * Vector3(1, 0, 1))
			var l := cc - lp; l.y = 0.0
			if c.mesh.get_aabb().size.y > 0.0 and absf(ext.normalized().dot(l.normalized())) > 0.2: bad += 1
		_expect(bad == 0, "%s: %d lamp-facing copies wrong" % [track, bad])
		var layered := 0
		for i in main.road.prop_type.size():
			if main.road.prop_type[i] == 4: continue
			var n: Node = main.track_root.find_child("prop_%d" % i, true, false)
			if n == null: continue
			var gi := n as GeometryInstance3D
			if gi == null and n.get_child_count() > 0: gi = n.get_child(0) as GeometryInstance3D
			if gi != null and gi.layers & CarLights.HEAD_SHADOW_LAYER: layered += 1
		print("  %s segment %d: lamp-facing copies %d, 3D / two-sided props on the layer %d" % [track, main.car.segment, used, layered])
		if track == "TR4": _expect(used > 0, "TR4: no lamp-facing copies ahead")
	_finish()
	return true
