extends SceneTree
## Reimagined: a plant's simpler versions must look like its full one where they take its place, else the change shows (docs/REIMAGINED.md "Things and distance").
## Draws every plant of the library with a far version: full | middle (if it has one) | far, each alone before nothing, same place, same turn, same camera, at the
## distance the change happens, under the track's own sun and sky light, each shadowed by what shadows it in the game. Needs a window (it renders):
##
##   Godot --path . -s res://verify/reimagined_parity.gd -- --track=CL1 [--only=oak_0,scrub_1] [--out=<folder: pictures>] [--json=<file: the numbers>]
##
## From SUNS directions of the sun (0 = behind the viewer, 90 / 270 = from the side, 180 = against the light) and TURNS turns of the plant. Per plant, the largest
## difference over the directions: brightness (mean of the plant's points, sRGB), colour (red and blue against the mean: average / worst direction), cover (how much of the picture
## it fills), and how much of it is dark (under half the full version's mean) and light (over 1.5 times). PASS: brightness and colour within TOL on the
## average over the directions, within TOL_ONE from each side of the sun (average of the turns). Last column: the shadow on level ground, seen from above (area x darkness; how far its middle moves).
const SUNS := [0.0, 90.0, 180.0, 270.0]
const TURNS := [0.7, 2.9]
const SIZE := 320
const TOL := 0.05
const TOL_ONE := 0.08
var w := ReimaginedWorld.new()
var lib := {}
var jobs := []                   # [shape, version, distance]
var kinds := {}                  # shape -> its versions
var vps: Array[SubViewport] = []
var suns: Array[DirectionalLight3D] = []
var cams: Array[Camera3D] = []
var holds: Array[Node3D] = []
var at := -1
var dir_i := 0
var wait := 0
var grounds: Array[MeshInstance3D] = []
var on_ground := {}               # shape -> version -> [darkness summed (m2), its middle x, z]
var out := ""
var json := ""
var names: Array = []
var res := {}                    # shape -> version -> [per direction: [r, g, b, cover, dark, light, contrast]]
var pics := {}

func _initialize() -> void:
	var only := PackedStringArray(); var track := "CL1"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--track="): track = a.substr(8)
		if a.begins_with("--only="): only = a.substr(7).split(",", false)
		if a.begins_with("--out="): out = a.substr(6)
		if a.begins_with("--json="): json = a.substr(7)
		if a.begins_with("--fit="): w._fit = ReimaginedWorld._json(a.substr(6))          # (tools/reimagined/fit_far.py tries values)
	if out != "": DirAccess.make_dir_recursive_absolute(out)
	w.table = ReimaginedWorld._json(GamePaths.reimagined_json(track)); lib = w.library(track)
	for k: String in lib:
		if k.contains("__") or not lib.has(k + "__far") or not ReimaginedWorld._starts(k, ReimaginedWorld.PLANTS) or not (only.is_empty() or k in only): continue
		names.append(k)
	var look: Dictionary = w.table.look; var l: Dictionary = look.light
	for i in 3:
		var v := SubViewport.new(); v.size = Vector2i(SIZE, SIZE); v.transparent_bg = true; v.own_world_3d = true; v.render_target_update_mode = SubViewport.UPDATE_ALWAYS; root.add_child(v)
		var env := Environment.new(); env.background_mode = Environment.BG_CLEAR_COLOR; env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR; env.ambient_light_color = Color(l.ambient_color[0], l.ambient_color[1], l.ambient_color[2]); env.ambient_light_energy = l.ambient; env.tonemap_mode = Environment.TONE_MAPPER_LINEAR; env.tonemap_exposure = 1.4
		var we := WorldEnvironment.new(); we.environment = env; v.add_child(we)
		var s := DirectionalLight3D.new(); s.light_energy = l.sun; s.light_color = Color(l.sun_color[0], l.sun_color[1], l.sun_color[2]); s.shadow_enabled = true; s.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL; s.shadow_bias = 0.02; s.shadow_normal_bias = 1.5; s.shadow_blur = 1.0; v.add_child(s)
		var c := Camera3D.new(); c.keep_aspect = Camera3D.KEEP_HEIGHT; v.add_child(c); var h := Node3D.new(); v.add_child(h)
		var g := MeshInstance3D.new(); var pm := PlaneMesh.new(); pm.size = Vector2.ONE * 400.0; var gm := StandardMaterial3D.new(); gm.albedo_color = Color(0.35, 0.35, 0.35); gm.roughness = 1.0; g.mesh = pm; g.material_override = gm; g.visible = false; v.add_child(g); grounds.append(g)
		vps.append(v); suns.append(s); cams.append(c); holds.append(h)

func _process(_d: float) -> bool:
	wait -= 1
	if wait > 0: return false
	if at >= 0:
		if dir_i == SUNS.size() * TURNS.size(): _measure_ground()
		else: _measure()
	if at >= 0 and dir_i == SUNS.size() * TURNS.size(): _look_down(); wait = 6; return false
	if at < 0 or dir_i > SUNS.size() * TURNS.size():
		at += 1; dir_i = 0
		if at >= names.size(): _report(); return true
		_setup()
	var yaw := deg_to_rad(SUNS[dir_i % SUNS.size()]); var turn: float = TURNS[dir_i / SUNS.size()]; var d := Vector3.ZERO
	for s in suns: s.rotation = Vector3(deg_to_rad(-float(w.table.look.sun_elev)), yaw, 0.0); d = s.transform.basis.z
	w.set_sun_dir(d)
	for h in holds:
		for c: Node3D in h.get_children(): c.rotation.y = turn
	wait = 9 if dir_i == 0 else 5
	return false

func _setup() -> void:
	var k: String = names[at]; var v := ["near", "mid", "far"] if lib.has(k + "__mid") else ["near", "far"]; kinds[k] = v
	var b: AABB = (lib[k] as Mesh).get_aabb(); var size := maxf(b.size.y, maxf(b.size.x, b.size.z)) * 1.12; var mid := Vector3(0, b.position.y + b.size.y * 0.5, 0)
	for i in 3:
		for c in holds[i].get_children(): holds[i].remove_child(c); c.queue_free()
		vps[i].render_target_update_mode = SubViewport.UPDATE_ALWAYS if i < v.size() else SubViewport.UPDATE_DISABLED
		if i >= v.size(): continue
		var dist: float = w.change(k).y
		if i == 0: RenderingServer.global_shader_parameter_set("rb_eye", Vector3(0, 0, dist))
		for p: Array in w.parts(lib, k, v[i]):
			var mi := MeshInstance3D.new(); mi.mesh = p[0]; mi.cast_shadow = p[1]; mi.custom_aabb = b.grow(b.get_longest_axis_size() * 1.5); holds[i].add_child(mi)
			for s in mi.mesh.get_surface_count(): (mi.mesh.surface_get_material(s) as ShaderMaterial).set_shader_parameter("fade", Vector4(-2.0, -1.0, 1.0e8, 2.0e8)); (mi.mesh.surface_get_material(s) as ShaderMaterial).set_shader_parameter("shade", Vector4(-2.0, -1.0, 1.0e8, 2.0e8))
		cams[i].fov = maxf(rad_to_deg(2.0 * atan(size * 0.5 / dist)), 1.0); cams[i].look_at_from_position(Vector3(0, mid.y - b.size.y * 0.3, dist), mid); cams[i].near = dist * 0.3; cams[i].far = dist + size * 3.0; suns[i].directional_shadow_max_distance = dist + size * 2.0

func _look_down() -> void:
	var b: AABB = (lib[names[at]] as Mesh).get_aabb(); var size := b.get_longest_axis_size() * 4.0
	for i in kinds[names[at]].size():
		for c: MeshInstance3D in holds[i].get_children():                    # only their shadows
			if c.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF: c.visible = false
			else: c.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		grounds[i].visible = true; cams[i].projection = Camera3D.PROJECTION_ORTHOGONAL; cams[i].size = size; cams[i].look_at_from_position(Vector3(0, size, 0), Vector3.ZERO, Vector3.FORWARD); cams[i].near = 0.1; cams[i].far = size * 1.5; suns[i].directional_shadow_max_distance = size * 1.5

func _measure_ground() -> void:
	var k: String = names[at]; on_ground[k] = {}
	for i in kinds[k].size():
		var img := vps[i].get_texture().get_image(); img.convert(Image.FORMAT_RGBA8); var d := img.get_data(); var open := float(d[1]); var sum := 0.0; var m := Vector2.ZERO; var per := cams[i].size / SIZE
		for y in SIZE:
			for x in SIZE:
				var q := clampf((open - d[(y * SIZE + x) * 4 + 1]) / maxf(open, 1.0), 0.0, 1.0)
				if q > 0.03: sum += q; m += Vector2(x, y) * q
		on_ground[k][kinds[k][i]] = [sum * per * per, m.x / maxf(sum, 1e-3) * per, m.y / maxf(sum, 1e-3) * per]; if out != "": img.save_png("%s/%s_ground_%s.png" % [out, k, kinds[k][i]])
		grounds[i].visible = false; cams[i].projection = Camera3D.PROJECTION_PERSPECTIVE
	dir_i += 1

func _measure() -> void:
	var k: String = names[at]; var v: Array = kinds[k]
	if not res.has(k): res[k] = {}; pics[k] = []
	var mean := 0.0
	for i in v.size():
		var img := vps[i].get_texture().get_image(); img.convert(Image.FORMAT_RGBA8); var d := img.get_data(); var sum := Vector3.ZERO; var n := 0; var lum := PackedFloat32Array()
		for j in range(0, d.size(), 4):
			if d[j + 3] < 128: continue
			var c := Vector3(d[j], d[j + 1], d[j + 2]); sum += c; n += 1; lum.append((c.x + c.y + c.z) / 3.0)
		var m := sum / maxf(n, 1); var l := (m.x + m.y + m.z) / 3.0
		if i == 0: mean = l
		var dark := 0; var light := 0; var dev := 0.0
		for q in lum:
			if q < mean * 0.5: dark += 1
			if q > mean * 1.5: light += 1
			dev += (q - l) * (q - l)
		if not res[k].has(v[i]): res[k][v[i]] = []
		res[k][v[i]].append([m.x, m.y, m.z, float(n) / (SIZE * SIZE), float(dark) / maxf(n, 1), float(light) / maxf(n, 1), sqrt(dev / maxf(n, 1)) / maxf(l, 1.0)])
		if out != "": pics[k].append(img)
	dir_i += 1

func _report() -> void:
	var ok := not names.is_empty()
	print("plant          version  brightness: mean / each direction          colour          cover    dark full->it   light full->it   contrast full->it   shadow")
	for k: String in names:
		for v: String in (kinds[k] as Array).slice(1):
			var a: Array = res[k].near; var b: Array = res[k][v]; var each := []; var sums := [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]; var col := 0.0; var cm := 0.0; var n := a.size(); var one := 0.0
			for i in n:
				var la: float = (a[i][0] + a[i][1] + a[i][2]) / 3.0; var lb: float = (b[i][0] + b[i][1] + b[i][2]) / 3.0; each.append(lb / la - 1.0); sums[0] += (lb / la - 1.0) / n; sums[1] += (b[i][3] / a[i][3] - 1.0) / n
				for q in 3: sums[2 + q] += a[i][4 + q] / n; sums[5 + q] += b[i][4 + q] / n
				var c := maxf(absf(b[i][0] / lb / (a[i][0] / la) - 1.0), absf(b[i][2] / lb / (a[i][2] / la) - 1.0)); col = maxf(col, c); cm += c / n
			var t := ""
			for i in SUNS.size():
				var m := 0.0
				for j in TURNS.size(): m += each[i + j * SUNS.size()] / TURNS.size()
				t += " %+4.0f" % (m * 100.0); one = maxf(one, absf(m))
			var good: bool = absf(sums[0]) <= TOL and one <= TOL_ONE and cm <= TOL; ok = ok and good
			print("%-14s %-6s  %+5.1f %% /%s   %4.1f /%5.1f %%  %+5.1f %%   %3.0f -> %3.0f %%   %3.0f -> %3.0f %%   %.2f -> %.2f" % [k, v, sums[0] * 100.0, t, cm * 100.0, col * 100.0, sums[1] * 100.0, sums[2] * 100.0, sums[5] * 100.0, sums[3] * 100.0, sums[6] * 100.0, sums[4], sums[7]] + "   %+3.0f %%, %.1f m" % [(on_ground[k][v][0] / maxf(on_ground[k].near[0], 0.01) - 1.0) * 100.0, Vector2(on_ground[k][v][1] - on_ground[k].near[1], on_ground[k][v][2] - on_ground[k].near[2]).length()] + ("" if good else "   <--"))
		if out != "":
			var nv: int = kinds[k].size(); var nd := SUNS.size(); var sheet := Image.create(SIZE * nd, SIZE * nv, false, Image.FORMAT_RGBA8); sheet.fill(Color(0.55, 0.66, 0.80))
			for i in nd:
				for j in nv: sheet.blend_rect(pics[k][i * nv + j], Rect2i(0, 0, SIZE, SIZE), Vector2i(SIZE * i, SIZE * j))
			sheet.save_png("%s/%s.png" % [out, k])
	if json != "": FileAccess.open(json, FileAccess.WRITE).store_string(JSON.stringify(res))
	print("ALL PASS" if ok else "FAIL")
