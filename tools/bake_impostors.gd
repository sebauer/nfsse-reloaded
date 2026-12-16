extends SceneTree
# Bakes the far pictures of the modern look's plant models (modern_props.gd IMPOSTOR_SHADER, docs/GRAPHICS.md "Modern
# look"): every model of modern/sets.json "models" seen from the front, 512 x 512 with alpha, into
# <model file>_impostor.png beside the model. Needs a window (it renders):
#   Godot --path . -s res://tools/bake_impostors.gd
# The picture is a square of ModernProps.IMPOSTOR_K x the model's biggest extent, centred on the point the model
# stands on, its lower edge at the ground. Soft light from the front and above, so the card can be lit like any
# other surface in the game. Run it again after changing a model, its tint or its "centre" / "sink".
const SIZE := 512
var modern := ModernMaterial.new()
var props := ModernProps.new()
var names: Array = []
var at := -1
var wait := 0
var vp: SubViewport
var holder: Node3D
var cam: Camera3D

func _initialize() -> void:
	for k: String in (modern.sets().get("models", {}) as Dictionary):
		if not k.begins_with("_"): names.append(k)
	vp = SubViewport.new(); vp.size = Vector2i(SIZE, SIZE); vp.transparent_bg = true; vp.own_world_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS; vp.msaa_3d = Viewport.MSAA_8X
	root.add_child(vp)
	var env := Environment.new(); env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR; env.ambient_light_color = Color.WHITE
	env.ambient_light_energy = 0.75; env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	var we := WorldEnvironment.new(); we.environment = env; vp.add_child(we)
	var sun := DirectionalLight3D.new(); sun.rotation_degrees = Vector3(-55, 20, 0); sun.light_energy = 0.55
	sun.shadow_enabled = true; vp.add_child(sun)
	cam = Camera3D.new(); cam.projection = Camera3D.PROJECTION_ORTHOGONAL; vp.add_child(cam)
	holder = Node3D.new(); vp.add_child(holder)

func _process(_d: float) -> bool:
	wait -= 1
	if wait > 0: return false
	if at >= 0:
		var img := vp.get_texture().get_image()
		var info: Dictionary = modern.sets().models[names[at]]
		var path := "%s/%s" % [ModernMaterial.ASSET_DIR, str(info.file).get_basename() + "_impostor.png"]
		img.save_png(ProjectSettings.globalize_path(path))
		print("baked ", path)
	at += 1
	if at >= names.size(): return true
	for c in holder.get_children(): c.queue_free()
	var m := props.model_mesh(modern, names[at])
	if m.is_empty(): return false
	var box: AABB = m[1]; var info: Dictionary = m[2]
	var mi := MeshInstance3D.new(); mi.mesh = m[0]; holder.add_child(mi)
	var centre := Vector3(box.get_center().x, 0.0, box.get_center().z) * float(info.get("centre", 0.0))
	mi.position = -centre - Vector3(0, float(info.get("sink", 0.0)), 0)
	var l := ModernProps.IMPOSTOR_K * maxf(box.size.x, maxf(box.size.z, box.end.y))
	cam.size = l; cam.position = Vector3(0, l * 0.5, l * 2.0); cam.near = 0.1; cam.far = l * 5.0
	wait = 6
	return false
