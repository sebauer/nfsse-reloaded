extends SceneTree
# Reimagined: a plant's view atlas card (ReimaginedProps.OCTA_SHADER, docs/GRAPHICS.md "Octahedral impostors") must look
# like the plant's model under the same light: else the change from model to card shows. Needs a window (it renders;
# through the workspace's hidden-desktop runner, never two at once):
#   Godot --path . -s res://verify/impostor_parity.gd [-- --only=<model>,<model> --out=<folder> --dist=<x radius> --lookvar=<CL1 look variant>]
# Per model with an "octa" entry in data/reimagined/sets.json: the model and its card, each alone before a transparent
# background, same place, same turn, same camera (DIST x the bounding sphere's radius away, a little above the
# ground), same sun (34 degrees up, from SUNS directions around the plant) and sky light, both shadowed by the card
# facing the sun (what the game does: the model casts no sun shadow of its own). Measured per direction: the mean
# colour of the plant's pixels (sRGB, 0 ... 255) and how much of the picture it covers. PASS while the card's
# brightness is within TOL_LUM of the model's (mean of R, G, B) and its coverage within TOL_COVER (relative).
# --out: also saves <model>_<direction>.png, the model left, the card right.
var SIZE := 384                 # --size=<px>: the pictures' side
const SUNS := [0.0, 90.0, 180.0, 270.0]   # degrees: 0 = behind the camera, 180 = against the light
const DIST := 12.0
const TOL_LUM := 0.12
const TOL_COVER := 0.25
var reimagined := ReimaginedMaterial.new()
var props := ReimaginedProps.new()
var names: Array = []
var vps: Array[SubViewport] = []
var suns: Array[DirectionalLight3D] = []
var cams: Array[Camera3D] = []
var holds: Array[Node3D] = []
var at := -1
var sun_i := 0
var wait := 0
var out_dir := ""
var dist := DIST
var look := ""                  # --lookvar=<name>: with the crown settings of that look variant of CL1
var ok := true
var sun_k := 1.0                # --sun=<x>, --ambient=<x>: x the sun's / the sky light's energy (which light differs)
var ambient_k := 1.0
var msaa := 0                   # --msaa=<0..3>: Viewport.MSAA (0: none, as under FSR 2 / TAA, the game's default)
var shadows := true             # --noshadows: the sun casts none (to tell a shadow difference from a light difference)

func _initialize() -> void:
	var only := PackedStringArray()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only="): only = a.substr(7).split(",", false)
		if a.begins_with("--out="): out_dir = a.substr(6)
		if a.begins_with("--dist="): dist = float(a.substr(7))
		if a.begins_with("--lookvar="): look = a.substr(10)
		if a == "--noshadows": shadows = false
		if a.begins_with("--msaa="): msaa = int(a.substr(7))
		if a.begins_with("--size="): SIZE = int(a.substr(7))
		if a.begins_with("--sun="): sun_k = float(a.substr(6))
		if a.begins_with("--ambient="): ambient_k = float(a.substr(10))
	var models: Dictionary = reimagined.sets().get("models", {})
	for k: String in models:
		if not k.begins_with("_") and (models[k] as Dictionary).has("octa") and (only.is_empty() or k in only): names.append(k)
	for i in 2:
		var v := SubViewport.new(); v.size = Vector2i(SIZE, SIZE); v.transparent_bg = true; v.own_world_3d = true
		v.render_target_update_mode = SubViewport.UPDATE_ALWAYS; v.msaa_3d = msaa as Viewport.MSAA
		root.add_child(v)
		var env := Environment.new(); env.background_mode = Environment.BG_CLEAR_COLOR
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR; env.ambient_light_color = Color(0.85, 0.92, 1.0)
		env.ambient_light_energy = 0.28 * ambient_k; env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
		var we := WorldEnvironment.new(); we.environment = env; v.add_child(we)
		var sun := DirectionalLight3D.new(); sun.light_energy = 1.1 * sun_k; sun.shadow_enabled = shadows
		sun.directional_shadow_max_distance = 400.0; v.add_child(sun)
		var cam := Camera3D.new(); cam.fov = 12.0; v.add_child(cam)
		var h := Node3D.new(); v.add_child(h)
		vps.append(v); suns.append(sun); cams.append(cam); holds.append(h)

func _process(_d: float) -> bool:
	wait -= 1
	if wait > 0: return false
	if at >= 0: _measure()
	if at < 0 or sun_i >= SUNS.size():
		at += 1; sun_i = 0
		if at >= names.size():
			print("PASS" if ok and not names.is_empty() else "FAIL")
			return true
		_setup()
	var yaw := deg_to_rad(SUNS[sun_i])
	for s in suns: s.rotation = Vector3(deg_to_rad(-34.0), yaw, 0.0)     # (yaw 0: it shines along -z, from the camera's side)
	wait = 8 if sun_i == 0 else 4
	return false

func _setup() -> void:
	var name: String = names[at]
	var m := props.model_mesh(reimagined, name)
	var card := props.octa(reimagined, name)
	if m.is_empty() or card == null:
		print("  %s: no model or no baked view atlas" % name); ok = false; sun_i = SUNS.size(); return
	if look != "":       # a look variant's crowns (inner shadow, clump, rim: ReimaginedProps.CROWN_CODE), on model and card
		reimagined.look_now = ((ReimaginedMaterial.load_table("CL1").get("look", {}) as Dictionary).get("variants", {}) as Dictionary).get(look, {})
		props.refresh_fades(reimagined)
	card = card.duplicate() as ShaderMaterial
	card.set_shader_parameter("fade", Vector2(-2.0, -1.0))
	var mesh: Mesh = m[0]
	for s in mesh.get_surface_count():      # the whole model, in its far look (the crown normals' far blend: where it hands over)
		var pm := mesh.surface_get_material(s) as ShaderMaterial
		pm.set_shader_parameter("fade", Vector2(1.0e8, 2.0e8)); pm.set_shader_parameter("crown_dist", Vector2(0.0, 0.01))
	var centre: Vector3 = card.get_shader_parameter("centre"); var r: float = card.get_shader_parameter("radius")
	var turn := Transform3D(Basis(Vector3.UP, 0.7), Vector3.ZERO)
	for i in 2:
		for c in holds[i].get_children(): c.queue_free()
		var q := QuadMesh.new(); q.size = Vector2.ONE
		var f := MeshInstance3D.new(); f.mesh = q; f.material_override = card; f.transform = turn
		f.custom_aabb = AABB(centre - Vector3.ONE * r, Vector3.ONE * 2.0 * r)
		holds[i].add_child(f)
		if i == 0:
			f.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
			var mi := MeshInstance3D.new(); mi.mesh = mesh; mi.transform = turn
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			holds[i].add_child(mi)
		var c := turn * centre
		cams[i].fov = rad_to_deg(2.0 * atan(1.15 / dist))
		cams[i].look_at_from_position(Vector3(c.x, 1.5, c.z + dist * r), c)
		cams[i].near = 0.5; cams[i].far = (dist + 4.0) * r

func _measure() -> void:
	var px := []
	var imgs: Array[Image] = []
	for i in 2:
		var img := vps[i].get_texture().get_image(); img.convert(Image.FORMAT_RGBA8); imgs.append(img)
		var d := img.get_data()
		var sum := Vector3.ZERO; var a := 0.0
		for k in range(0, d.size(), 4):       # (the viewport's colours come with the coverage multiplied in)
			sum += Vector3(d[k], d[k + 1], d[k + 2]); a += d[k + 3] / 255.0
		px.append([sum / maxf(a, 1.0), a / (SIZE * SIZE)])
	var mc: Vector3 = px[0][0]; var cc: Vector3 = px[1][0]
	var ml := (mc.x + mc.y + mc.z) / 3.0; var cl := (cc.x + cc.y + cc.z) / 3.0
	var dl := (cl - ml) / maxf(ml, 1.0); var dc := (float(px[1][1]) - float(px[0][1])) / maxf(float(px[0][1]), 1.0e-4)
	var good := absf(dl) <= TOL_LUM and absf(dc) <= TOL_COVER
	ok = ok and good
	print("  %-20s sun %3d: model %5.1f %5.1f %5.1f cover %.3f | card %5.1f %5.1f %5.1f cover %.3f | brightness %+.1f %%, cover %+.1f %%%s" % [
		names[at], int(SUNS[sun_i]), mc.x, mc.y, mc.z, px[0][1], cc.x, cc.y, cc.z, px[1][1], dl * 100.0, dc * 100.0, "" if good else "  <-- differs"])
	if out_dir != "":
		var both := Image.create(SIZE * 2, SIZE, false, Image.FORMAT_RGBA8); both.fill(Color(0.45, 0.62, 0.85))
		for i in 2: both.blend_rect(imgs[i], Rect2i(0, 0, SIZE, SIZE), Vector2i(SIZE * i, 0))
		DirAccess.make_dir_recursive_absolute(out_dir)
		both.save_png("%s/%s_%03d.png" % [out_dir, names[at], int(SUNS[sun_i])])
	sun_i += 1
